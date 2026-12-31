const std = @import("std");
const assert = std.debug.assert;
const PRNG = @import("../../testing/prng.zig");
const StaticAllocator = @import("../static_allocator.zig");

pub const StringContext = struct {
    pub const default: StringContext = .{};

    pub fn equal(context: StringContext, left: []const u8, right: []const u8) bool {
        _ = context;
        assert(left.len <= std.math.maxInt(u32));
        assert(right.len <= std.math.maxInt(u32));

        return std.mem.eql(u8, left, right);
    }

    pub fn hash(context: StringContext, key: []const u8) u32 {
        _ = context;
        assert(key.len <= std.math.maxInt(u32));

        return std.hash.Fnv1a_32.hash(key);
    }
};

pub fn FixedMapType(comptime Value: type, comptime Context: type) type {
    comptime assert(@hasDecl(Context, "equal"));
    comptime assert(@hasDecl(Context, "hash"));

    return struct {
        context: Context,
        slots: []?Entry,
        entry_count: u32,
        entry_count_max: u32,

        const Entry = struct {
            hash: u32,
            key: []const u8,
            value: Value,
        };

        const FixedMap = @This();
        pub const CapacityError = error{Overflow};
        pub const Error = CapacityError || InputError;
        pub const InputError = error{Duplicate};

        pub fn init(
            gpa: std.mem.Allocator,
            context: Context,
            entry_count_max: u32,
        ) std.mem.Allocator.Error!FixedMap {
            assert(context.equal("a", "a"));
            assert(entry_count_max > 0);
            assert(entry_count_max <= @divFloor(std.math.maxInt(u32), 2));

            const slot_count = std.math.ceilPowerOfTwoAssert(u32, entry_count_max * 2);
            const slots = try gpa.alloc(?Entry, slot_count);

            @memset(slots, null);

            assert(slots.len >= entry_count_max * 2);
            assert(std.math.isPowerOfTwo(slots.len));

            return .{
                .context = context,
                .entry_count = 0,
                .entry_count_max = entry_count_max,
                .slots = slots,
            };
        }

        pub fn deinit(map: *FixedMap, gpa: std.mem.Allocator) void {
            assert(map.entry_count <= map.entry_count_max);
            assert(std.math.isPowerOfTwo(map.slots.len));

            gpa.free(map.slots);
            map.* = undefined;
        }

        pub fn clear(map: *FixedMap) void {
            assert(map.entry_count <= map.entry_count_max);

            @memset(map.slots, null);
            map.entry_count = 0;

            assert(map.count() == 0);
        }

        pub fn count(map: *const FixedMap) u32 {
            assert(map.entry_count <= map.entry_count_max);
            assert(map.entry_count_max * 2 <= map.slots.len);

            return map.entry_count;
        }

        pub fn get(map: *const FixedMap, key: []const u8) ?Value {
            assert(key.len > 0);
            assert(map.entry_count < map.slots.len);

            const hash = map.context.hash(key);
            var index = map.index_of(hash);

            for (0..map.slots.len) |_| {
                const entry = map.slots[index] orelse return null;
                if (map.holds(&entry, key, hash)) return entry.value;

                index = map.index_next(index);
            }

            unreachable;
        }

        pub fn insert(map: *FixedMap, key: []const u8, value: Value) Error!void {
            assert(key.len > 0);
            assert(map.entry_count < map.slots.len);

            if (map.entry_count == map.entry_count_max) return error.Overflow;

            const hash = map.context.hash(key);
            var index = map.index_of(hash);

            for (0..map.slots.len) |_| {
                const held = map.slots[index] orelse {
                    map.slots[index] = .{ .hash = hash, .key = key, .value = value };
                    map.entry_count += 1;

                    assert(map.entry_count <= map.entry_count_max);

                    return;
                };

                if (map.holds(&held, key, hash)) return error.Duplicate;

                index = map.index_next(index);
            }

            unreachable;
        }

        fn holds(map: *const FixedMap, entry: *const Entry, key: []const u8, hash: u32) bool {
            assert(key.len > 0);
            assert(entry.key.len > 0);

            if (entry.hash != hash) return false;
            return map.context.equal(entry.key, key);
        }

        fn index_next(map: *const FixedMap, index: usize) usize {
            assert(index < map.slots.len);
            assert(std.math.isPowerOfTwo(map.slots.len));

            const successor = (index + 1) & (map.slots.len - 1);

            assert(successor < map.slots.len);

            return successor;
        }

        fn index_of(map: *const FixedMap, hash: u32) usize {
            assert(map.entry_count_max > 0);
            assert(std.math.isPowerOfTwo(map.slots.len));

            const index = hash & (map.slots.len - 1);

            assert(index < map.slots.len);

            return index;
        }
    };
}

test "lookup finds each registered key" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    const gpa = static_allocator.allocator();
    var map: FixedMapType(u32, StringContext) = try .init(gpa, .default, 4);
    defer map.deinit(gpa);

    try map.insert("rs", 0);
    try map.insert("zig", 1);
    try map.insert("py", 2);

    static_allocator.transition_from_init_to_static();
    defer static_allocator.transition_from_static_to_deinit();

    try std.testing.expectEqual(0, map.get("rs"));
    try std.testing.expectEqual(1, map.get("zig"));
    try std.testing.expectEqual(2, map.get("py"));
    try std.testing.expectEqual(null, map.get("go"));
    try std.testing.expectEqual(3, map.count());
}

test "insert refuses a duplicate key" {
    var map: FixedMapType(u32, StringContext) = try .init(std.testing.allocator, .default, 4);
    defer map.deinit(std.testing.allocator);

    try map.insert("rs", 0);

    const inserted = map.insert("rs", 1);

    try std.testing.expectError(error.Duplicate, inserted);
    try std.testing.expectEqual(0, map.get("rs"));
    try std.testing.expectEqual(1, map.count());
}

const FoldedContext = struct {
    const default: FoldedContext = .{};

    pub fn equal(context: FoldedContext, left: []const u8, right: []const u8) bool {
        _ = context;
        assert(left.len > 0);
        assert(right.len > 0);

        return std.ascii.eqlIgnoreCase(left, right);
    }

    pub fn hash(context: FoldedContext, key: []const u8) u32 {
        _ = context;
        assert(key.len > 0);

        return std.ascii.toLower(key[0]);
    }
};

test "a context decides which keys are one" {
    var map: FixedMapType(u32, FoldedContext) = try .init(std.testing.allocator, .default, 4);
    defer map.deinit(std.testing.allocator);

    try map.insert("Rust", 0);
    try map.insert("ruby", 1);

    const inserted = map.insert("RUST", 2);

    try std.testing.expectError(error.Duplicate, inserted);
    try std.testing.expectEqual(0, map.get("rust"));
    try std.testing.expectEqual(1, map.get("Ruby"));
    try std.testing.expectEqual(null, map.get("rs"));
    try std.testing.expectEqual(2, map.count());
}

test "insert refuses past the registered count" {
    var map: FixedMapType(u32, StringContext) = try .init(std.testing.allocator, .default, 2);
    defer map.deinit(std.testing.allocator);

    try map.insert("rs", 0);
    try map.insert("zig", 1);

    const inserted = map.insert("py", 2);

    try std.testing.expectError(error.Overflow, inserted);
    try std.testing.expectEqual(2, map.count());
}

test "collisions resolve by probing" {
    const keys = [_][]const u8{
        "alpha",
        "beta",
        "gamma",
        "delta",
        "epsilon",
        "zeta",
        "eta",
        "theta",
    };

    var map: FixedMapType(u32, StringContext) = try .init(std.testing.allocator, .default, 8);
    defer map.deinit(std.testing.allocator);

    for (keys, 0..) |key, value| {
        try map.insert(key, @intCast(value));
    }

    var prng: PRNG = .init(0x9E37_79B9_7F4A_7C15);

    for (0..1_024) |_| {
        const index = prng.index(keys.len);

        try std.testing.expectEqual(@as(u32, @intCast(index)), map.get(keys[index]).?);
    }
}

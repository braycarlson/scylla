const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Span = @import("../../stdx.zig").bounded.Span;
const name_hash = @import("semantic.zig").name_hash;
const names_equal = @import("semantic.zig").names_equal;
const none = @import("../semantic.zig").none;

pub const NamespaceTable = struct {
    heads: ArrayType(u32),
    rows: ArrayType(Row),

    pub const Key = struct {
        name: Span,
        owner: u32,
        role: Role,

        fn hash(key: *const Key, source: []const u8) u32 {
            assert(key.name.length > 0);
            assert(key.name.end() <= source.len);

            const owned = (key.owner *% owner_factor) +% @backingInt(key.role);

            return name_hash(key.name.text(source)) ^ owned;
        }
    };

    pub const Role = enum(u32) {
        scope,
        statement,
    };

    const Row = struct {
        hash: u32,
        key: Key,
        next: u32,
        value: u32,
    };

    const owner_factor: u32 = 2_654_435_761;

    pub fn init(
        table: *NamespaceTable,
        gpa: std.mem.Allocator,
        row_count_max: u32,
    ) std.mem.Allocator.Error!void {
        assert(row_count_max > 0);
        assert(row_count_max <= 1 << 31);

        table.heads = try .init(gpa, std.math.ceilPowerOfTwoAssert(u32, row_count_max));
        errdefer table.heads.deinit(gpa);

        table.rows = try .init(gpa, row_count_max);
        errdefer table.rows.deinit(gpa);

        table.heads.fill(none);

        assert(table.heads.full());
        assert(table.rows.empty());
    }

    pub fn deinit(table: *NamespaceTable, gpa: std.mem.Allocator) void {
        assert(table.heads.full());
        assert(std.math.isPowerOfTwo(table.heads.count()));

        table.rows.deinit(gpa);
        table.heads.deinit(gpa);
        table.* = undefined;
    }

    pub fn clear(table: *NamespaceTable) void {
        assert(table.heads.full());

        if (!table.rows.empty()) {
            table.heads.clear();
            table.heads.fill(none);
            table.rows.clear();
        }

        assert(table.heads.full());
        assert(table.rows.empty());
    }

    pub fn put(
        table: *NamespaceTable,
        source: []const u8,
        key: *const Key,
        value: u32,
    ) error{Full}!void {
        assert(value < none);
        assert(key.name.end() <= source.len);

        if (table.row_of(source, key)) |index| {
            table.rows.slice()[index].value = value;

            return;
        }

        if (table.rows.full()) return error.Full;

        const hash = key.hash(source);
        const head = &table.heads.slice()[table.bucket_of(hash)];

        table.rows.push(.{ .hash = hash, .key = key.*, .next = head.*, .value = value });
        head.* = table.rows.count() - 1;

        assert(table.value_of(source, key).? == value);
    }

    pub fn value_of(table: *const NamespaceTable, source: []const u8, key: *const Key) ?u32 {
        assert(key.name.length > 0);
        assert(key.name.end() <= source.len);

        const index = table.row_of(source, key) orelse return null;

        return table.rows.get(index).value;
    }

    fn bucket_of(table: *const NamespaceTable, hash: u32) u32 {
        const bucket_count = table.heads.count();

        assert(std.math.isPowerOfTwo(bucket_count));

        const mixed = hash ^ (hash >> 16);
        const bucket = mixed & (bucket_count - 1);

        assert(bucket < bucket_count);

        return bucket;
    }

    fn row_of(table: *const NamespaceTable, source: []const u8, key: *const Key) ?u32 {
        assert(key.name.length > 0);
        assert(key.name.end() <= source.len);

        const hash = key.hash(source);
        const name = key.name.text(source);
        const rows = table.rows.const_slice();
        var index = table.heads.get(table.bucket_of(hash));

        for (0..rows.len) |_| {
            if (index == none) return null;

            const row = &rows[index];

            assert(row.next == none or row.next < index);

            if (row.hash == hash) {
                const alike = row.key.owner == key.owner and row.key.role == key.role;

                if (alike) {
                    const spelled = row.key.name.text(source);
                    if (names_equal(&.{ .left = spelled, .right = name })) return index;
                }
            }

            index = row.next;
        }

        assert(index == none);

        return null;
    }
};

const owner_count: u32 = 5;

test "a namespace table returns the value last put under a key" {
    const source = "Ant Bee Cat Ant \\u0041nt 'Bee' Dog";
    const words = [_]Span{
        .{ .length = 3, .offset = 0 },
        .{ .length = 3, .offset = 4 },
        .{ .length = 3, .offset = 8 },
        .{ .length = 3, .offset = 12 },
        .{ .length = 8, .offset = 16 },
        .{ .length = 5, .offset = 25 },
        .{ .length = 3, .offset = 31 },
    };

    const meanings = [words.len]u32{ 0, 1, 2, 0, 0, 1, 3 };
    const gpa = std.testing.allocator;
    var prng: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const random = prng.random();
    var table: NamespaceTable = undefined;

    try table.init(gpa, words.len * owner_count * 2);
    defer table.deinit(gpa);

    for (0..64) |_| {
        var held: [4][owner_count][2]?u32 = @splat(@splat(@splat(null)));

        table.clear();

        for (0..128) |_| {
            const word = random.uintLessThan(u32, words.len);
            const owner = random.uintLessThan(u32, owner_count);
            const role = random.enumValue(NamespaceTable.Role);
            const key: NamespaceTable.Key = .{ .name = words[word], .owner = owner, .role = role };
            const expected = &held[meanings[word]][owner][@backingInt(role)];

            try std.testing.expectEqual(expected.*, table.value_of(source, &key));

            if (random.boolean()) {
                expected.* = random.uintLessThan(u32, 1 << 20);

                try table.put(source, &key, expected.*.?);
            }
        }
    }
}

test "a full namespace table refuses a new key and keeps the held ones" {
    const source = "Ant Bee Cat";
    const ant: NamespaceTable.Key = .{
        .name = .{ .length = 3, .offset = 0 },
        .owner = 1,
        .role = .scope,
    };

    var bee = ant;
    var cat = ant;

    bee.name.offset = 4;
    cat.name.offset = 8;

    const gpa = std.testing.allocator;
    var table: NamespaceTable = undefined;

    try table.init(gpa, 2);
    defer table.deinit(gpa);

    try table.put(source, &ant, 7);
    try table.put(source, &bee, 8);

    const refused = table.put(source, &cat, 9);

    try std.testing.expectError(error.Full, refused);
    try table.put(source, &ant, 10);
    try std.testing.expectEqual(10, table.value_of(source, &ant));
    try std.testing.expectEqual(8, table.value_of(source, &bee));
    try std.testing.expectEqual(null, table.value_of(source, &cat));
}

const std = @import("std");
const assert = std.debug.assert;
const Scratch = @import("scratch.zig");
const offset_none = Scratch.offset_none;

pub fn TrieType(comptime Value: type) type {
    return struct {
        root: u32,

        const Trie = @This();

        pub const Entry = struct {
            children: [2]u32,
            hash: u32,
            next: u32,
            value: Value,
        };

        pub const Matches = struct {
            offset: u32,

            pub fn advance(matches: *Matches, scratch: *Scratch) ?*Value {
                assert(is_held(scratch, matches.offset));

                if (matches.offset == offset_none) return null;

                const entry = scratch.at(Entry, matches.offset);

                assert(entry.next != matches.offset);

                matches.offset = entry.next;

                return &entry.value;
            }
        };

        pub const empty: Trie = .{ .root = offset_none };

        pub fn find(trie: *const Trie, scratch: *Scratch, hash: u32) Matches {
            assert(is_held(scratch, trie.root));
            assert(side_of(hash, 0) == @as(u1, @truncate(hash)));

            var offset = trie.root;

            for (0..hash_bits + 1) |level| {
                if (offset == offset_none) return .{ .offset = offset_none };

                const entry = scratch.at(Entry, offset);
                if (entry.hash == hash) return .{ .offset = offset };

                assert(level < hash_bits);

                offset = entry.children[side_of(hash, @intCast(level))];
            }

            unreachable;
        }

        pub fn first(trie: *const Trie, scratch: *Scratch, hash: u32) ?*Value {
            assert(side_of(hash, 0) == @as(u1, @truncate(hash)));

            var matches = trie.find(scratch, hash);
            const result = matches.advance(scratch) orelse return null;

            assert(scratch.offset_of(result) > 0);

            return result;
        }

        pub fn insert(trie: *Trie, scratch: *Scratch, hash: u32, value: Value) ?*Value {
            assert(is_held(scratch, trie.root));
            assert(side_of(hash, 0) == @as(u1, @truncate(hash)));

            const offset = scratch.create(Entry, .{
                .children = @splat(offset_none),
                .hash = hash,
                .next = offset_none,
                .value = value,
            }) orelse return null;

            return trie.link(scratch, offset);
        }

        pub fn insert_kept(trie: *Trie, scratch: *Scratch, hash: u32, value: Value) ?*Value {
            assert(is_held(scratch, trie.root));
            assert(side_of(hash, 0) == @as(u1, @truncate(hash)));

            const offset = scratch.create_kept(Entry, .{
                .children = @splat(offset_none),
                .hash = hash,
                .next = offset_none,
                .value = value,
            }) orelse return null;

            return trie.link(scratch, offset);
        }

        fn is_held(scratch: *const Scratch, offset: u32) bool {
            assert(scratch.used <= scratch.bytes.len);

            if (offset == offset_none) return true;

            return scratch.holds(.{ .offset = offset, .size = @sizeOf(Entry) });
        }

        fn link(trie: *Trie, scratch: *Scratch, offset: u32) *Value {
            assert(is_held(scratch, trie.root));
            assert(trie.root != offset);

            const created = scratch.at(Entry, offset);
            const hash = created.hash;
            var slot = &trie.root;

            for (0..hash_bits + 1) |level| {
                if (slot.* == offset_none) {
                    slot.* = offset;

                    return &created.value;
                }

                const entry = scratch.at(Entry, slot.*);

                if (entry.hash == hash) {
                    created.next = entry.next;
                    entry.next = offset;

                    return &created.value;
                }

                assert(level < hash_bits);

                slot = &entry.children[side_of(hash, @intCast(level))];
            }

            unreachable;
        }
    };
}

const hash_bits: u32 = @bitSizeOf(u32);

fn side_of(hash: u32, level: u5) u1 {
    assert(level < hash_bits);

    return @truncate(hash >> level);
}

test "a trie returns every value of a hash and nothing else" {
    const Trie = TrieType(u32);
    const count: u32 = 512;
    var bytes: [count * 32]u8 align(Scratch.alignment) = undefined;
    var scratch: Scratch = .init(&bytes);
    var trie: Trie = .empty;
    var prng: std.Random.DefaultPrng = .init(0x5c11a);
    const random = prng.random();
    var hashes: [count]u32 = undefined;

    for (&hashes, 0..) |*hash, index| {
        hash.* = random.uintLessThan(u32, 256) << 24 | random.uintLessThan(u32, 2);

        _ = trie.insert(&scratch, hash.*, @intCast(index)).?;
    }

    for (hashes) |hash| {
        var expected: u32 = 0;
        var actual: u32 = 0;
        var matches = trie.find(&scratch, hash);

        for (hashes) |other| {
            if (other == hash) expected += 1;
        }

        for (0..count) |_| {
            const value = matches.advance(&scratch) orelse break;

            try std.testing.expectEqual(hash, hashes[value.*]);

            actual += 1;
        }

        try std.testing.expectEqual(expected, actual);
    }

    var missing = trie.find(&scratch, 0x00ff_0000);
    const absent = missing.advance(&scratch);

    try std.testing.expectEqual(null, absent);
}

test "a trie reports a full scratch" {
    var bytes: [24]u8 align(Scratch.alignment) = undefined;
    var scratch: Scratch = .init(&bytes);
    var trie: TrieType(u32) = .empty;
    const first = trie.insert(&scratch, 7, 1).?;
    const second = trie.insert(&scratch, 7, 2);
    var matches = trie.find(&scratch, 7);
    const found = matches.advance(&scratch).?;
    const absent = matches.advance(&scratch);

    try std.testing.expectEqual(1, first.*);
    try std.testing.expectEqual(null, second);
    try std.testing.expectEqual(1, found.*);
    try std.testing.expectEqual(null, absent);
}

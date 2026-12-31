const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Language = @import("../language.zig").Language;
const name_hash = @import("../front.zig").name_hash;

pub const Members = struct {
    buckets: ArrayType(Bucket),
    entries: ArrayType(Entry),

    const Bucket = struct {
        first: u32,
        last: u32,

        const empty: Bucket = .{ .first = none, .last = none };
    };

    const Entry = struct {
        hash: u32,
        next: u32,
        row: u32,
    };

    pub const Key = struct {
        hash: u32,

        pub fn at_container(offset: u32) Key {
            assert(offset < none);

            const hash = std.hash.int(offset);

            return .{ .hash = hash };
        }

        pub fn held_by(member: Member, held: []const u8) Key {
            assert(held.len > 0);
            assert(member.name.len > 0);

            const owner = name_hash(member.language, held);

            return .mix(member, .{ .hash = owner, .role = .named });
        }

        pub fn named(member: Member) Key {
            assert(member.name.len > 0);
            assert(role_stride % 2 == 1);

            return .{ .hash = name_hash(member.language, member.name) };
        }

        pub fn within(member: Member, node: u32) Key {
            assert(member.name.len > 0);
            assert(node < none);

            return .mix(member, .{ .hash = node, .role = .node });
        }

        pub fn within_span(member: Member, offset: u32) Key {
            assert(member.name.len > 0);
            assert(offset < none);

            return .mix(member, .{ .hash = offset, .role = .offset });
        }

        fn mix(member: Member, owner: Owner) Key {
            assert(member.name.len > 0);
            if (owner.role != .named) assert(owner.hash < none);

            const role = @backingInt(owner.role);
            const held = std.hash.int(owner.hash +% role *% role_stride);

            assert(role_stride % 2 == 1);

            return .{ .hash = std.hash.int(name_hash(member.language, member.name) ^ held) };
        }
    };

    pub const Member = struct {
        language: Language,
        name: []const u8,
    };

    const Owner = struct {
        hash: u32,
        role: enum(u32) { named, node, offset },
    };

    pub const Rows = struct {
        entries: []const Entry,
        index: u32,
        key: Key,

        pub fn next(rows: *Rows) ?u32 {
            assert(rows.entries.len < none);
            assert(rows.index == none or rows.index < rows.entries.len);

            for (0..rows.entries.len + 1) |_| {
                if (rows.index == none) return null;

                const entry = rows.entries[rows.index];

                assert(entry.next == none or entry.next > rows.index);

                rows.index = entry.next;

                if (entry.hash == rows.key.hash) return entry.row;
            }

            return null;
        }
    };

    pub fn init(gpa: std.mem.Allocator, entry_count_max: u32) std.mem.Allocator.Error!Members {
        assert(entry_count_max > 0);
        assert(entry_count_max <= 1 << 31);

        const bucket_count = std.math.ceilPowerOfTwoAssert(u32, entry_count_max);
        var buckets: ArrayType(Bucket) = try .init(gpa, bucket_count);
        errdefer buckets.deinit(gpa);

        buckets.fill(.empty);

        return .{ .buckets = buckets, .entries = try .init(gpa, entry_count_max) };
    }

    pub fn deinit(members: *Members, gpa: std.mem.Allocator) void {
        assert(members.buckets.full());
        assert(members.entries.count() <= members.entries.capacity());

        members.entries.deinit(gpa);
        members.buckets.deinit(gpa);
        members.* = undefined;
    }

    pub fn clear(members: *Members) void {
        assert(members.buckets.full());

        const buckets = members.buckets.slice();

        for (members.entries.const_slice()) |entry| {
            buckets[members.bucket_of(entry.hash)] = .empty;
        }

        members.entries.clear();

        assert(members.entries.empty());
    }

    pub fn push(members: *Members, key: Key, row: u32) void {
        assert(row < none);
        assert(!members.entries.full());

        const index = members.entries.count();
        const bucket = &members.buckets.slice()[members.bucket_of(key.hash)];

        members.entries.push(.{ .hash = key.hash, .next = none, .row = row });

        if (bucket.last == none) {
            assert(bucket.first == none);

            bucket.first = index;
        } else {
            members.entries.slice()[bucket.last].next = index;
        }

        bucket.last = index;

        assert(bucket.first <= bucket.last);
    }

    pub fn rows_of(members: *const Members, key: Key) Rows {
        assert(members.buckets.full());

        const bucket = &members.buckets.const_slice()[members.bucket_of(key.hash)];

        assert((bucket.first == none) == (bucket.last == none));

        return .{
            .entries = members.entries.const_slice(),
            .index = bucket.first,
            .key = key,
        };
    }

    fn bucket_of(members: *const Members, hash: u32) u32 {
        const bucket_count = members.buckets.count();

        assert(std.math.isPowerOfTwo(bucket_count));

        const bucket = hash & (bucket_count - 1);

        assert(bucket < bucket_count);

        return bucket;
    }
};

const none: u32 = std.math.maxInt(u32);
const role_stride: u32 = 0x9e37_79b1;
const owners_test = [_][]const u8{ "Ant", "Bee", "Cat", "Dog", "Elk" };
const push_count_test: u32 = 256;

const spelled_test = [_]Spelled{
    .{ .language = .go, .names = .{ .{ "a", "a" }, .{ "b", "b" }, .{ "ab", "ab" } } },
    .{ .language = .javascript, .names = .{ .{ "1", "0x1" }, .{ "b", "'b'" }, .{ "c", "\"c\"" } } },
    .{ .language = .python, .names = .{ .{ "a", "a" }, .{ "b", "b" }, .{ "ab", "ab" } } },
    .{ .language = .rust, .names = .{ .{ "a", "r#a" }, .{ "r#in", "in" }, .{ "c", "c" } } },
    .{ .language = .typescript, .names = .{ .{ "a", "\\u0061" }, .{ "b", "`b`" }, .{ "c", "c" } } },
    .{
        .language = .zig,
        .names = .{
            .{ "a", "@\"a\"" },
            .{ "@\"b c\"", "@\"b\\x20c\"" },
            .{ "c", "c" },
        },
    },
};

test "a member lookup returns the rows added under its key in their order" {
    const gpa = std.testing.allocator;
    var random_held: std.Random.DefaultPrng = .init(std.testing.random_seed);
    const random = random_held.random();
    var members: Members = try .init(gpa, push_count_test);
    defer members.deinit(gpa);

    for (&spelled_test) |*spelled| {
        var added: [push_count_test]Added = undefined;
        const count = random.intRangeAtMost(u32, 1, push_count_test);

        for (added[0..count], 0..) |*row, index| {
            row.* = .{
                .held = random.uintLessThan(u32, 4),
                .kind = random.enumValue(@FieldType(Added, "kind")),
                .name = random.uintLessThan(u32, spelled.names.len),
            };

            members.push(key_of(spelled, row, false), @intCast(index));
        }

        for (added[0..count]) |*asked| {
            var rows = members.rows_of(key_of(spelled, asked, true));

            for (added[0..count], 0..) |*row, index| {
                const is_container = asked.kind == .container;
                const same_held = asked.kind == .alone or row.held == asked.held;
                const same_name = is_container or row.name == asked.name;
                if (row.kind != asked.kind) continue;
                if (!same_held) continue;
                if (!same_name) continue;

                const listed = rows.next();

                try std.testing.expectEqual(@as(?u32, @intCast(index)), listed);
            }

            const rest = rows.next();

            try std.testing.expectEqual(null, rest);
        }

        const absent: Added = .{ .held = 4, .kind = .node, .name = 0 };
        var rows_absent = members.rows_of(key_of(spelled, &absent, false));
        const absent_first = rows_absent.next();

        try std.testing.expectEqual(null, absent_first);

        members.clear();

        for (added[0..count]) |*asked| {
            var rows = members.rows_of(key_of(spelled, asked, false));
            const rest = rows.next();

            try std.testing.expectEqual(null, rest);
        }
    }
}

const Added = struct {
    held: u32,
    kind: enum { alone, container, named, node, span },
    name: u32,
};

const Spelled = struct {
    language: Language,
    names: [3][2][]const u8,
};

fn key_of(spelled: *const Spelled, added: *const Added, is_respelled: bool) Members.Key {
    assert(added.held < owners_test.len);
    assert(added.name < spelled.names.len);

    const member: Members.Member = .{
        .language = spelled.language,
        .name = spelled.names[added.name][@intFromBool(is_respelled)],
    };

    return switch (added.kind) {
        .alone => .named(member),
        .container => .at_container(added.held),
        .named => .held_by(member, owners_test[added.held]),
        .node => .within(member, added.held),
        .span => .within_span(member, added.held),
    };
}

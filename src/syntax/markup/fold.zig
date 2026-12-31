const std = @import("std");
const assert = std.debug.assert;
const Blocks = @import("blocks.zig").Blocks;
const Document = @import("document.zig").Document;
const block_depth_max = @import("blocks.zig").block_depth_max;
const django = @import("django.zig");

pub fn FoldType(comptime Value: type) type {
    comptime assert(@hasDecl(Value, "add"));
    comptime assert(@hasDecl(Value, "closed"));
    comptime assert(@hasDecl(Value, "join"));
    comptime assert(@hasDecl(Value, "none"));

    return struct {
        depth: u32,
        levels: [block_depth_max]Level,
        map: *const Blocks,
        root: Value,

        const Fold = @This();

        const Level = struct {
            best: Value,
            block: u32,
            part: u32,
            sum: Value,
        };

        pub fn init(fold: *Fold, map: *const Blocks) void {
            assert(map.branch_slice().len <= map.tag_slice().len);

            fold.* = .{
                .depth = 0,
                .levels = undefined,
                .map = map,
                .root = .none,
            };
        }

        pub fn clear(fold: *Fold) void {
            assert(fold.depth <= block_depth_max);

            fold.depth = 0;
            fold.root = .none;
        }

        pub fn enter(fold: *Fold, place: Blocks.Place) ?*Value {
            assert(fold.depth <= block_depth_max);
            assert(place.rank() <= fold.map.block_slice().len);

            const count = fold.leave_around(place);

            assert(count <= fold.map.block_slice().len);

            if (count > block_depth_max - fold.depth) return null;

            const depth = fold.depth + count;
            var held = place;

            for (0..count) |index| {
                const block = held.block orelse unreachable;

                fold.levels[depth - 1 - index] = .{
                    .best = .none,
                    .block = block,
                    .part = held.part,
                    .sum = .none,
                };

                held = fold.map.place_around(block);
            }

            fold.depth = depth;

            return fold.innermost();
        }

        pub fn finish(fold: *Fold) *const Value {
            for (0..block_depth_max) |_| {
                if (fold.depth == 0) break;

                fold.leave();
            }

            assert(fold.depth == 0);

            return &fold.root;
        }

        pub fn level_slice(fold: *const Fold) []const Level {
            assert(fold.depth <= block_depth_max);

            return fold.levels[0..fold.depth];
        }

        fn innermost(fold: *Fold) *Value {
            assert(fold.depth <= block_depth_max);

            if (fold.depth == 0) return &fold.root;
            return &fold.levels[fold.depth - 1].sum;
        }

        fn join(fold: *Fold) void {
            assert(fold.depth > 0);

            const level = &fold.levels[fold.depth - 1];
            const block = &fold.map.block_slice()[level.block];

            assert(block.is_branching());
            assert(level.part <= block.intermediate_count);

            level.best.join(&level.sum, block, level.part);
            level.sum = .none;
        }

        fn leave(fold: *Fold) void {
            assert(fold.depth > 0);

            fold.join();

            const level = &fold.levels[fold.depth - 1];
            const closed = level.best.closed(&fold.map.block_slice()[level.block]);

            fold.depth -= 1;
            fold.innermost().add(&closed);
        }

        fn leave_around(fold: *Fold, place: Blocks.Place) u32 {
            assert(place.rank() <= fold.map.block_slice().len);

            const block_count = fold.map.block_slice().len;
            var count: u32 = 0;
            var held = place;

            for (0..2 * block_count + 1) |_| {
                const open = fold.opened();

                if (open.block == held.block) {
                    if (open.part == held.part) return count;

                    fold.join();
                    fold.levels[fold.depth - 1].part = held.part;

                    return count;
                }

                if (open.rank() > held.rank()) {
                    fold.leave();
                } else {
                    held = fold.map.place_around(held.block.?);
                    count += 1;
                }
            }

            unreachable;
        }

        fn opened(fold: *const Fold) Blocks.Place {
            assert(fold.depth <= block_depth_max);

            if (fold.depth == 0) return .{ .block = null, .part = 0 };

            const level = &fold.levels[fold.depth - 1];

            return .{ .block = level.block, .part = level.part };
        }
    };
}

const Most = struct {
    count: u32,

    pub const none: Most = .{ .count = 0 };

    pub fn add(most: *Most, other: *const Most) void {
        assert(other.count < std.math.maxInt(u32));

        most.count += other.count;
    }

    pub fn closed(most: *const Most, block: *const Blocks.Block) Most {
        assert(block.is_branching());

        return most.*;
    }

    pub fn join(most: *Most, part: *const Most, block: *const Blocks.Block, number: u32) void {
        assert(number <= block.intermediate_count);

        most.count = @max(most.count, part.count);
    }
};

const Sample = struct {
    count: u32,
    source: []const u8,
};

const capacity: Document.Capacity = .{
    .diagnostic_count_max = 1 << 4,
    .node_count_max = 1 << 10,
    .tag_count_max = 1 << 9,
    .token_count_max = 1 << 12,
};

const samples = [_]Sample{
    .{ .count = 2, .source = "<i/>{% if a %}<i/>{% endif %}" },
    .{ .count = 1, .source = "{% if a %}<i/>{% else %}<i/>{% endif %}" },
    .{ .count = 2, .source = "{% if a %}<i/><i/>{% else %}<i/>{% endif %}" },
    .{ .count = 3, .source = "{% if a %}<i/>{% elif b %}<i/><i/>{% else %}{% endif %}<i/>" },
    .{ .count = 2, .source = "{% if a %}{% if b %}<i/>{% endif %}<i/>{% else %}<i/>{% endif %}" },
    .{ .count = 2, .source = "{% if a %}<i/>{% endif %}{% if b %}<i/>{% else %}<i/>{% endif %}" },
    .{ .count = 1, .source = "{% if a %}{% else %}{% if b %}{% else %}<i/>{% endif %}{% endif %}" },
    .{ .count = 1, .source = "{% with a=b %}{% if a %}<i/>{% endif %}{% endwith %}" },
};

test "places folded in either direction give the most one rendering holds" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    for (samples) |sample| {
        try document.parse(sample.source, &django.vocabulary);

        var places: [4]Blocks.Place = undefined;
        var count: u32 = 0;
        var position: u32 = 0;

        for (0..places.len + 1) |_| {
            const found = std.mem.findPos(u8, sample.source, position, "<i/>") orelse break;

            places[count] = document.blocks().place_at(@intCast(found));
            count += 1;
            position = @intCast(found + 1);
        }

        const held = places[0..count];

        try std.testing.expectEqual(sample.count, most_of(document.blocks(), held));

        std.mem.reverse(Blocks.Place, held);

        try std.testing.expectEqual(sample.count, most_of(document.blocks(), held));
    }
}

test "a place nested past the block depth is refused and the places around it are kept" {
    const gpa = std.testing.allocator;
    const open = "{% a %}";
    const close = "{% else %}{% enda %}";
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    for ([_]u32{ block_depth_max, block_depth_max + 1 }) |depth| {
        var source: std.ArrayList(u8) = .empty;
        defer source.deinit(gpa);

        for (0..depth) |_| try source.appendSlice(gpa, open);
        for (0..depth) |_| try source.appendSlice(gpa, close);

        try document.parse(source.items, &django.vocabulary);

        const map = document.blocks();
        var fold: FoldType(Most) = undefined;

        fold.init(map);

        const outer = fold.enter(map.place_at(0)) orelse return error.TestUnexpectedResult;

        outer.count += 1;

        const inner = fold.enter(map.place_at(@intCast(depth * open.len - 1)));

        try std.testing.expectEqual(depth <= block_depth_max, inner != null);

        if (inner) |sum| sum.count += 1;

        const wanted: u32 = if (depth <= block_depth_max) 2 else 1;
        const count = fold.finish().count;

        try std.testing.expectEqual(wanted, count);
    }
}

fn most_of(map: *const Blocks, places: []const Blocks.Place) u32 {
    assert(places.len > 0);
    assert(map.branch_slice().len > 0);

    var fold: FoldType(Most) = undefined;

    fold.init(map);

    for (places) |place| {
        const sum = fold.enter(place) orelse unreachable;

        sum.count += 1;
    }

    return fold.finish().count;
}

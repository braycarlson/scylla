const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Front = @import("../front.zig").Front;
const inheritance_depth_max = javascript.inheritance_depth_max;
const javascript = @import("javascript.zig");
const sort = @import("../../stdx.zig").sort;

pub const ClassHierarchy = struct {
    descendants: ArrayType(u32),
    links_base: ArrayType(Link),
    links_child: ArrayType(Link),

    const Link = struct {
        base: u32,
        child: u32,

        fn before(_: void, left: Link, right: Link) bool {
            if (left.base != right.base) return left.base < right.base;
            return left.child < right.child;
        }

        fn order_base(base: u32, link: Link) std.math.Order {
            return std.math.order(base, link.base);
        }

        fn order_child(child: u32, link: Link) std.math.Order {
            return std.math.order(child, link.child);
        }
    };

    pub fn init(
        gpa: std.mem.Allocator,
        node_count_max: u32,
    ) std.mem.Allocator.Error!ClassHierarchy {
        assert(node_count_max > 0);
        assert(nodes_per_link > 0);

        const count_max = @divFloor(node_count_max, nodes_per_link) + 1;
        var descendants: ArrayType(u32) = try .init(gpa, count_max + 1);
        errdefer descendants.deinit(gpa);

        var links_base: ArrayType(Link) = try .init(gpa, count_max);
        errdefer links_base.deinit(gpa);

        return .{
            .descendants = descendants,
            .links_base = links_base,
            .links_child = try .init(gpa, count_max),
        };
    }

    pub fn deinit(hierarchy: *ClassHierarchy, gpa: std.mem.Allocator) void {
        assert(hierarchy.links_base.capacity() == hierarchy.links_child.capacity());
        assert(hierarchy.descendants.capacity() > hierarchy.links_child.capacity());

        hierarchy.links_child.deinit(gpa);
        hierarchy.links_base.deinit(gpa);
        hierarchy.descendants.deinit(gpa);
        hierarchy.* = undefined;
    }

    pub fn build(hierarchy: *ClassHierarchy, front: *const Front) void {
        assert(javascript.is_script(front.language));
        assert(hierarchy.links_child.empty());

        for (front.nodes_of(.@"struct")) |position| {
            const class_node = front.view(position) orelse continue;
            if (!javascript.is_class_kind(class_node.javascript.kind())) continue;
            if (!javascript.has_extends_clause(class_node)) continue;

            const base = javascript.direct_base_class_of(front, class_node) orelse continue;

            hierarchy.links_child.push(.{ .base = base, .child = position });
        }

        for (hierarchy.links_child.const_slice()) |link| hierarchy.links_base.push(link);

        sort.unstable(Link, hierarchy.links_base.slice(), void, {}, Link.before);

        assert(hierarchy.links_base.count() == hierarchy.links_child.count());
    }

    pub fn clear(hierarchy: *ClassHierarchy) void {
        hierarchy.descendants.clear();
        hierarchy.links_base.clear();
        hierarchy.links_child.clear();

        assert(hierarchy.links_base.empty());
        assert(hierarchy.links_child.empty());
    }

    pub fn descendants_of(
        hierarchy: *ClassHierarchy,
        options: struct { base: u32, count_max: u32 },
    ) ?[]const u32 {
        assert(options.base < std.math.maxInt(u32));
        assert(hierarchy.links_base.count() == hierarchy.links_child.count());

        const found = &hierarchy.descendants;
        var start: u32 = 0;

        found.clear();
        found.push(options.base);

        for (0..inheritance_depth_max) |_| {
            const end = found.count();
            if (start == end) break;

            for (start..end) |index| {
                for (hierarchy.links_on(found.get(@intCast(index)))) |link| {
                    if (link.child == options.base) continue;
                    if (found.count() > options.count_max) return null;

                    found.push(link.child);
                }
            }

            start = end;
        }

        assert(found.count() <= hierarchy.links_child.count() + 1);

        return found.const_slice()[1..];
    }

    pub fn has_subclass(hierarchy: *const ClassHierarchy, base: u32) bool {
        assert(base < std.math.maxInt(u32));

        return hierarchy.links_on(base).len > 0;
    }

    pub fn is_descendant(
        hierarchy: *const ClassHierarchy,
        options: struct { ancestor: u32, child: u32 },
    ) bool {
        assert(options.child != options.ancestor);

        const links = hierarchy.links_child.const_slice();
        var current = options.child;

        for (0..inheritance_depth_max) |_| {
            const found = std.sort.binarySearch(Link, links, current, Link.order_child) orelse
                return false;

            current = links[found].base;

            if (current == options.ancestor) return true;
        }

        return false;
    }

    fn links_on(hierarchy: *const ClassHierarchy, base: u32) []const Link {
        assert(base < std.math.maxInt(u32));

        const links = hierarchy.links_base.const_slice();
        const first, const end = std.sort.equalRange(Link, links, base, Link.order_base);

        assert(first <= end);

        return links[first..end];
    }
};

const nodes_per_link: u32 = 3;

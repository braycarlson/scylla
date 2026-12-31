const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Front = @import("../front.zig").Front;
const Language = @import("../language.zig").Language;
const View = @import("../view.zig").View;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const javascript = @import("javascript.zig");
const sort = @import("../../stdx.zig").sort;

pub const MemberChains = struct {
    rows: ArrayType(Row),
    state: State,

    pub const Hash = struct {
        value: u32,

        pub const exported: Hash = .{ .value = std.hash.int(exported_seed) };

        pub fn at(base_node: u32) Hash {
            assert(base_node < none);

            return .{ .value = std.hash.int(base_node) };
        }

        pub fn extend(hash: *Hash, name: []const u8) void {
            assert(name.len > 0);
            assert(name.len <= std.math.maxInt(u32));

            hash.value = std.hash.int(hash.value +% std.hash.Fnv1a_32.hash(name));
        }
    };

    pub const Role = enum(u8) {
        assigned,
        exported,
        member,
    };

    pub const Row = struct {
        hash: u32,
        node: u32,
        role: Role,

        fn before(_: void, left: *const Row, right: *const Row) bool {
            assert(left.node < none);
            assert(right.node < none);

            if (left.hash != right.hash) return left.hash < right.hash;

            const left_role = @backingInt(left.role);
            const right_role = @backingInt(right.role);

            if (left_role != right_role) return left_role < right_role;
            return left.node < right.node;
        }

        fn follows(hash: u32, row: Row) bool {
            assert(row.node < none);

            return row.hash < hash;
        }
    };

    const State = enum {
        cleared,
        complete,
        truncated,
    };

    pub fn init(gpa: std.mem.Allocator, count_max: u32) std.mem.Allocator.Error!MemberChains {
        assert(count_max > 0);

        return .{ .rows = try .init(gpa, count_max), .state = .cleared };
    }

    pub fn deinit(chains: *MemberChains, gpa: std.mem.Allocator) void {
        assert(chains.rows.capacity() > 0);
        if (chains.state != .complete) assert(chains.rows.empty());

        chains.rows.deinit(gpa);
        chains.* = undefined;
    }

    pub fn build(chains: *MemberChains, front: *const Front) void {
        assert(javascript.is_script(front.language));
        assert(front.outcome.? == .complete);

        chains.clear();

        var truncated = false;

        for (front.nodes_of(.expression)) |position| {
            const node = front.view(position) orelse continue;

            const collected = switch (node.javascript.kind()) {
                .member_expression => chains.chain_collect(front, node),
                .object => chains.object_collect(front, node),
                else => continue,
            };

            collected catch |failure| switch (failure) {
                error.Truncated => truncated = true,
            };

            if (truncated) break;
        }

        if (truncated) {
            chains.rows.clear();
            chains.state = .truncated;

            return;
        }

        sort.unstable(Row, chains.rows.slice(), void, {}, Row.before);
        chains.state = .complete;

        assert(chains.rows.count() <= chains.rows.capacity());
    }

    pub fn clear(chains: *MemberChains) void {
        chains.rows.clear();
        chains.state = .cleared;

        assert(chains.rows.empty());
    }

    pub fn count_max_of(capacity: *const Front.Capacity, language: Language) ?u32 {
        const semantic = capacity.semantic orelse return null;

        assert(semantic.reference_count_max > 0);

        return if (javascript.is_script(language)) semantic.reference_count_max else null;
    }

    pub fn rows_of(chains: *const MemberChains, hash: Hash) ?[]const Row {
        if (chains.state != .complete) return null;

        const rows = chains.rows.const_slice();
        const first = std.sort.partitionPoint(Row, rows, hash.value, Row.follows);
        var end = first;

        for (rows[first..]) |*row| {
            if (row.hash != hash.value) break;

            end += 1;
        }

        assert(first <= end);

        return rows[first..end];
    }

    fn chain_collect(
        chains: *MemberChains,
        front: *const Front,
        start: View,
    ) error{Truncated}!void {
        assert(start.javascript.kind() == .member_expression);
        assert(start.index() < front.node_count());

        const base = javascript.chain_base_of(front, start) orelse return;
        var current = start;
        var hash: Hash = .at(base);

        for (0..frame_depth_max) |_| {
            hash.extend(javascript.chain_property_of(front, current) orelse return);

            try chains.push(.{ .hash = hash.value, .node = current.index(), .role = .member });

            const outer = javascript.unwrap_value_up(current);
            const parent = outer.parent() orelse return;

            switch (parent.javascript.kind()) {
                .assignment_expression => {
                    if (!javascript.assigns_a_container(&.{ .assign = parent, .target = outer })) {
                        return;
                    }

                    return chains.push(.{
                        .hash = hash.value,
                        .node = parent.index(),
                        .role = .assigned,
                    });
                },
                .member_expression => {
                    const member = parent.javascript.as_member() orelse return;
                    const object = member.object() orelse return;
                    if (object.node != outer.index()) return;

                    current = parent;
                },
                else => return,
            }
        }
    }

    fn object_collect(
        chains: *MemberChains,
        front: *const Front,
        object: View,
    ) error{Truncated}!void {
        assert(object.javascript.kind() == .object);
        assert(object.index() < front.node_count());

        if (!javascript.is_exported_object(front, object)) return;

        try chains.push(.{
            .hash = Hash.exported.value,
            .node = object.index(),
            .role = .exported,
        });
    }

    fn push(chains: *MemberChains, row: Row) error{Truncated}!void {
        assert(row.node < none);
        assert(chains.state == .cleared);

        if (chains.rows.full()) return error.Truncated;

        chains.rows.push(row);
    }
};

const exported_seed: u32 = 0x5be0_cd19;
const none: u32 = std.math.maxInt(u32);

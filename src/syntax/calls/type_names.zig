const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Front = @import("../front.zig").Front;
const Language = @import("../language.zig").Language;
const NameContext = @import("../binding.zig").NameContext;
const Span = @import("../../stdx.zig").bounded.Span;
const View = @import("../view.zig").View;
const container_name_of = @import("../calls.zig").container_name_of;
const javascript = @import("javascript.zig");
const namespaces = @import("namespaces.zig");
const python_scope_of = @import("../front.zig").python_scope_of;
const sort = @import("../../stdx.zig").sort;

pub const TypeNames = struct {
    rows: ArrayType(Row),
    settled: u32,
    truncated: bool,

    pub const Key = struct {
        hash: u32,
        role: Role,
        scope: ?u32,

        fn follows(key: Key, row: Row) bool {
            assert(row.name.length > 0);

            const start = key.scope orelse 0;

            if (row.hash != key.hash) return row.hash < key.hash;
            if (row.role != key.role) return @backingInt(row.role) < @backingInt(key.role);
            return row.scope < start;
        }

        pub fn holds(key: Key, row: *const Row) bool {
            assert(row.name.length > 0);

            if (row.hash != key.hash) return false;
            if (row.role != key.role) return false;
            if (key.scope) |scope| return row.scope == scope;
            return true;
        }
    };

    pub const Matches = struct {
        context: NameContext,
        key: Key,
        name: []const u8,
        rows: []const Row,
        source: []const u8,

        pub fn is_empty(matches: *const Matches) bool {
            assert(matches.name.len > 0);

            var held = matches.*;

            return held.next() == null;
        }

        pub fn next(matches: *Matches) ?Row {
            assert(matches.name.len > 0);
            assert(matches.source.len <= std.math.maxInt(u32));

            const rows = matches.rows;

            for (rows, 1..) |row, seen| {
                if (!matches.key.holds(&row)) break;
                if (!matches.context.equal(row.name.text(matches.source), matches.name)) continue;

                matches.rows = rows[seen..];

                return row;
            }

            matches.rows = &.{};

            return null;
        }

        pub fn sole(matches: *const Matches) ?Row {
            assert(matches.name.len > 0);

            var held = matches.*;
            const row = held.next() orelse return null;

            return if (held.next() == null) row else null;
        }
    };

    pub const Query = struct {
        name: []const u8,
        role: Role,
        scope: ?u32 = null,
    };

    pub const Role = enum(u8) {
        alias,
        class,
        container,
        interface,
        member,
        member_alias,
        namespace,
    };

    pub const Row = struct {
        hash: u32,
        name: Span,
        node: u32,
        role: Role,
        scope: u32,

        fn repeats(row: Row, kept: *const Row) bool {
            assert(row.name.length > 0);
            assert(kept.hash <= row.hash);

            const key: Key = .{ .hash = kept.hash, .role = kept.role, .scope = kept.scope };

            return key.holds(&row) and row.node == kept.node;
        }

        fn before(_: void, left: *const Row, right: *const Row) bool {
            assert(left.name.length > 0);
            assert(right.name.length > 0);

            if (left.hash != right.hash) return left.hash < right.hash;

            const left_role = @backingInt(left.role);
            const right_role = @backingInt(right.role);

            if (left_role != right_role) return left_role < right_role;
            if (left.scope != right.scope) return left.scope < right.scope;
            if (left.node != right.node) return left.node < right.node;
            return left.name.offset < right.name.offset;
        }
    };

    pub fn init(gpa: std.mem.Allocator, count_max: u32) std.mem.Allocator.Error!TypeNames {
        assert(count_max > 0);

        return .{ .rows = try .init(gpa, count_max), .settled = 0, .truncated = false };
    }

    pub fn count_max_of(capacity: *const Front.Capacity, language: Language) ?u32 {
        const semantic = capacity.semantic orelse return null;

        assert(semantic.binding_count_max > 0);

        if (!is_tracked(language)) return null;

        const count_max = semantic.binding_count_max *| rows_per_binding_max;

        assert(count_max >= semantic.binding_count_max);

        return count_max;
    }

    pub fn deinit(names: *TypeNames, gpa: std.mem.Allocator) void {
        assert(names.rows.capacity() > 0);
        assert(names.settled <= names.rows.count());

        names.rows.deinit(gpa);
        names.* = undefined;
    }

    pub fn build(names: *TypeNames, front: *const Front) void {
        assert(is_tracked(front.language));
        assert(front.outcome.? == .complete);

        names.clear();

        switch (front.language) {
            .css, .go, .markup, .odin, .rust => unreachable,
            .javascript => names.script_collect(front),
            .python, .zig => names.containers_collect(front),
            .typescript => {
                names.script_collect(front);
                names.aliases_collect(front);
                names.namespaces_collect(front);
            },
        }

        if (names.truncated) names.rows.clear();

        names.settle();

        assert(names.settled == names.rows.count());
    }

    pub fn clear(names: *TypeNames) void {
        names.rows.clear();
        names.settled = 0;
        names.truncated = false;

        assert(names.rows.empty());
    }

    pub fn rows_from(names: *const TypeNames, key: Key) []const Row {
        assert(names.settled <= names.rows.count());

        const held = names.rows.const_slice()[0..names.settled];
        const first = std.sort.partitionPoint(Row, held, key, Key.follows);

        assert(first <= held.len);

        return held[first..];
    }

    fn aliases_collect(names: *TypeNames, front: *const Front) void {
        assert(front.language == .typescript);
        assert(names.settled <= names.rows.count());

        for (front.nodes_of(.declaration)) |position| {
            const node = front.view(position) orelse continue;
            const name = javascript.type_alias_name_of(front, node) orelse continue;

            names.push(front, .{ .name = name, .node = position, .role = .alias });

            const owner = namespaces.owner_of(front, node) orelse continue;

            names.push(front, .{
                .name = name,
                .node = position,
                .role = .member_alias,
                .scope = owner,
            });
        }
    }

    fn containers_collect(names: *TypeNames, front: *const Front) void {
        assert(front.language == .python or front.language == .zig);
        assert(names.rows.empty());

        for (front.nodes_of(.@"struct")) |position| {
            const node = front.view(position) orelse continue;
            if (node.as_container() == null) continue;

            const name = container_name_of(front, node) orelse continue;
            const around = if (front.language == .python) python_scope_of(node) else null;

            names.push(front, .{
                .name = name,
                .node = position,
                .role = .container,
                .scope = if (around) |scope| scope.index() else none,
            });
        }
    }

    fn namespaces_collect(names: *TypeNames, front: *const Front) void {
        assert(front.language == .typescript);
        assert(names.settled <= names.rows.count());

        for (front.nodes_of(.block)) |position| {
            const node = front.view(position) orelse continue;
            if (!javascript.is_namespace_kind(node.javascript.kind())) continue;

            var parts = namespaces.Parts.of(front, node) orelse continue;

            for (0..namespaces.segment_count_max) |_| {
                const part = parts.next() orelse break;
                const named: Named = .{ .name = part.name, .node = part.node, .role = .namespace };

                if (part.is_last) names.push(front, named);

                const owner = part.owner orelse continue;

                names.push(front, .{
                    .name = part.name,
                    .node = part.node,
                    .role = .member,
                    .scope = owner,
                });
            }
        }
    }

    fn script_collect(names: *TypeNames, front: *const Front) void {
        assert(javascript.is_script(front.language));
        assert(names.settled == names.rows.count());

        for (front.nodes_of(.@"struct")) |position| {
            const node = front.view(position) orelse continue;
            const kind = node.javascript.kind();
            const is_class = javascript.is_class_kind(kind);
            const is_named = is_class or kind == .interface_declaration;
            if (!is_named) continue;

            const name = (if (is_class)
                javascript.class_outer_name_of(front, node)
            else
                javascript.interface_name_of(front, node)) orelse continue;

            names.push(front, .{
                .name = name,
                .node = position,
                .role = if (is_class) .class else .interface,
            });

            const owner = namespaces.owner_of(front, node) orelse continue;

            names.push(front, .{
                .name = name,
                .node = position,
                .role = .member,
                .scope = owner,
            });
        }
    }

    fn push(names: *TypeNames, front: *const Front, named: Named) void {
        assert(named.name.length > 0);
        assert(named.node < front.node_count());

        const context: NameContext = .{ .language = front.language };

        names.push_row(.{
            .hash = context.hash(named.name.text(front.source)),
            .name = named.name,
            .node = named.node,
            .role = named.role,
            .scope = named.scope,
        });
    }

    fn push_row(names: *TypeNames, row: Row) void {
        assert(row.name.length > 0);
        assert(names.settled <= names.rows.count());

        if (names.rows.full()) {
            names.truncated = true;

            return;
        }

        names.rows.push(row);
    }

    fn settle(names: *TypeNames) void {
        assert(names.settled <= names.rows.count());

        sort.unstable(Row, names.rows.slice(), void, {}, Row.before);

        const rows = names.rows.slice();
        var kept: u32 = 0;

        for (rows) |row| {
            if (kept > 0) {
                if (row.repeats(&rows[kept - 1])) continue;
            }

            rows[kept] = row;
            kept += 1;
        }

        names.rows.truncate(kept);
        names.settled = kept;

        assert(names.settled <= names.rows.capacity());
    }
};

const Named = struct {
    name: Span,
    node: u32,
    role: TypeNames.Role,
    scope: u32 = none,
};

pub const none: u32 = std.math.maxInt(u32);
const rows_per_binding_max: u32 = 3;

fn is_tracked(language: Language) bool {
    return switch (language) {
        .css, .go, .markup, .odin, .rust => false,
        .javascript, .python, .typescript, .zig => true,
    };
}

pub fn types_named(front: *const Front, query: *const TypeNames.Query) TypeNames.Matches {
    assert(query.name.len > 0);
    assert(front.source.len <= std.math.maxInt(u32));

    const context: NameContext = .{ .language = front.language };

    var matches: TypeNames.Matches = .{
        .context = context,
        .key = .{ .hash = context.hash(query.name), .role = query.role, .scope = query.scope },
        .name = query.name,
        .rows = &.{},
        .source = front.source,
    };

    if (front.type_names) |*names| matches.rows = names.rows_from(matches.key);

    return matches;
}

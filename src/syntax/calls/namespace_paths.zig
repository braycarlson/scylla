const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Front = @import("../front.zig").Front;
const Language = @import("../language.zig").Language;
const Span = @import("../../stdx.zig").bounded.Span;
const View = @import("../view.zig").View;
const is_namespace_kind = @import("javascript.zig").is_namespace_kind;
const namespaces = @import("namespaces.zig");
const sort = @import("../../stdx.zig").sort;

pub const NamespacePaths = struct {
    bodies: ArrayType(u32),
    named: ArrayType(u32),
    parts: ArrayType(Part),
    root: u32,
    state: State,

    const Child = struct {
        hash: u32,
        name: []const u8,
        owner: u32,

        fn of(owner: u32, name: []const u8) Child {
            assert(name.len > 0);
            assert(owner < none);

            return .{ .hash = std.hash.Fnv1a_32.hash(name), .name = name, .owner = owner };
        }
    };

    const Level = struct {
        node: u32,
        segment: u32,

        fn is_inside(level: *const Level, outer: Level) bool {
            assert(level.node < none);
            assert(outer.node < none);

            if (level.node != outer.node) return level.node > outer.node;
            return level.segment > outer.segment;
        }
    };

    const Part = struct {
        canonical: u32 = none,
        children: [2]u32 = @splat(none),
        name: Span,
        name_hash: u32,
        node: u32,
        owner: u32 = none,
        same: u32 = none,

        fn hash(part: *const Part) u32 {
            assert(part.name.length > 0);
            assert(part.node < none);

            return hash_of(.{ .name = part.name_hash, .owner = part.owner });
        }
    };

    pub const Sought = struct {
        parts: []const u32,
        path: []const Span,
        segment: u32,
    };

    const State = enum {
        cleared,
        complete,
        truncated,
    };

    pub fn init(gpa: std.mem.Allocator, count_max: u32) std.mem.Allocator.Error!NamespacePaths {
        assert(count_max > 0);

        var bodies: ArrayType(u32) = try .init(gpa, count_max);
        errdefer bodies.deinit(gpa);

        var named: ArrayType(u32) = try .init(gpa, count_max);
        errdefer named.deinit(gpa);

        return .{
            .bodies = bodies,
            .named = named,
            .parts = try .init(gpa, count_max),
            .root = none,
            .state = .cleared,
        };
    }

    pub fn count_max_of(capacity: *const Front.Capacity, language: Language) ?u32 {
        const semantic = capacity.semantic orelse return null;

        assert(semantic.binding_count_max > 0);

        return if (language == .typescript) semantic.binding_count_max else null;
    }

    pub fn deinit(paths: *NamespacePaths, gpa: std.mem.Allocator) void {
        assert(paths.bodies.capacity() == paths.parts.capacity());
        assert(paths.named.capacity() == paths.parts.capacity());

        paths.parts.deinit(gpa);
        paths.named.deinit(gpa);
        paths.bodies.deinit(gpa);
        paths.* = undefined;
    }

    pub fn build(paths: *NamespacePaths, front: *const Front) void {
        assert(front.language == .typescript);
        assert(front.outcome.? == .complete);

        paths.clear();

        for (front.nodes_of(.block)) |position| {
            const node = front.view(position) orelse continue;
            if (is_namespace_kind(node.javascript.kind())) paths.collect(front, node);
            if (paths.state == .truncated) return paths.empty();
        }

        const parts = paths.parts.const_slice();

        for (parts, 0..) |*part, index| {
            paths.bodies.push(@intCast(index));

            if (part.canonical == part.node) paths.named.push(@intCast(index));
        }

        sort.unstable(u32, paths.bodies.slice(), []const Part, parts, body_before);
        sort.unstable(u32, paths.named.slice(), []const Part, parts, named_before);

        paths.state = .complete;

        assert(paths.bodies.count() == paths.parts.count());
        assert(paths.named.count() <= paths.parts.count());
    }

    pub fn clear(paths: *NamespacePaths) void {
        paths.empty();
        paths.state = .cleared;

        assert(paths.bodies.empty());
        assert(paths.named.empty());
    }

    pub fn canonical_of(paths: *const NamespacePaths, node: u32) ?u32 {
        assert(node < none);

        const index = paths.index_of(node) orelse return null;
        const part = &paths.parts.const_slice()[index];

        assert(part.node == node);
        assert(part.canonical < none);

        return part.canonical;
    }

    pub fn canonical_beside(
        paths: *const NamespacePaths,
        options: struct { dropped: u32, namespace: u32 },
    ) ?u32 {
        assert(options.dropped < namespaces.segment_count_max);
        assert(options.namespace < none);

        const index = paths.index_of(options.namespace) orelse return null;

        return paths.parts.const_slice()[index + options.dropped].canonical;
    }

    pub fn owner_of_path(
        paths: *const NamespacePaths,
        front: *const Front,
        options: *const struct { path: []const Span, scope: u32 },
    ) ?u32 {
        assert(options.path.len > 0);
        assert(options.path.len <= namespaces.segment_count_max);

        var owner = options.scope;

        for (options.path) |*name| {
            const wanted: Child = .of(owner, name.text(front.source));
            const index = paths.find(front, &wanted) orelse return null;

            owner = paths.parts.const_slice()[index].node;
        }

        return owner;
    }

    pub fn owner_around(
        paths: *const NamespacePaths,
        front: *const Front,
        sought: *const Sought,
        scope: View,
    ) ?u32 {
        assert(scope.index() < front.node_count());
        assert(sought.parts.len > 0);

        var nearest: ?Level = null;
        var owner: ?u32 = null;

        for (sought.parts) |index| {
            const start = paths.start_of(front, sought, index) orelse continue;
            const level = paths.level_of(front, start, scope) orelse continue;

            if (nearest) |*held| {
                if (!level.is_inside(held.*)) continue;
            }

            const found = paths.owner_of_path(front, &.{
                .path = sought.path,
                .scope = start,
            }) orelse continue;

            nearest = level;
            owner = found;
        }

        return owner;
    }

    pub fn sought_of(
        paths: *const NamespacePaths,
        front: *const Front,
        path: []const Span,
    ) ?Sought {
        assert(path.len > 0);
        assert(path.len <= namespaces.segment_count_max);

        var rarest: ?Sought = null;

        for (path, 0..) |*name, segment| {
            const parts = paths.parts_named(name.text(front.source));
            if (parts.len == 0) return null;

            if (rarest) |*held| {
                if (held.parts.len <= parts.len) continue;
            }

            rarest = .{ .parts = parts, .path = path, .segment = @intCast(segment) };
        }

        return rarest;
    }

    fn collect(paths: *NamespacePaths, front: *const Front, namespace: View) void {
        assert(is_namespace_kind(namespace.javascript.kind()));
        assert(paths.state == .cleared);

        const header = namespaces.header_of(front, namespace) orelse return;
        const base = paths.parts.count();

        assert(header.count > 0);

        if (paths.parts.capacity() - base < header.count) {
            paths.state = .truncated;

            return;
        }

        for (0..header.count) |dropped| {
            const node = namespaces.part_of(namespace, @intCast(dropped)).?;
            const name = header.items[header.count - 1 - dropped];

            assert(base == 0 or node.index() > paths.parts.const_slice()[base - 1].node);

            paths.parts.push(.{
                .name = name,
                .name_hash = std.hash.Fnv1a_32.hash(name.text(front.source)),
                .node = node.index(),
            });
        }

        var owner = paths.owner_of_namespace(front, namespace);

        for (0..header.count) |segment| {
            const index = base + header.count - 1 - @as(u32, @intCast(segment));

            owner = paths.link(front, .{ .index = index, .owner = owner });
        }
    }

    fn empty(paths: *NamespacePaths) void {
        paths.bodies.clear();
        paths.named.clear();
        paths.parts.clear();
        paths.root = none;

        assert(paths.parts.empty());
        assert(paths.index_of(0) == null);
    }

    fn find(paths: *const NamespacePaths, front: *const Front, wanted: *const Child) ?u32 {
        const hash = hash_of(.{ .name = wanted.hash, .owner = wanted.owner });
        const parts = paths.parts.const_slice();

        assert(wanted.name.len > 0);

        var index = paths.root;

        for (0..hash_bits + 1) |level| {
            if (index == none) return null;

            const part = &parts[index];
            if (part.hash() == hash) break;

            assert(level < hash_bits);

            index = part.children[side_of(hash, @intCast(level))];
        } else unreachable;

        for (0..parts.len + 1) |_| {
            if (index == none) return null;

            const part = &parts[index];

            if (part.owner == wanted.owner) {
                if (std.mem.eql(u8, part.name.text(front.source), wanted.name)) return index;
            }

            index = part.same;
        }

        unreachable;
    }

    fn index_of(paths: *const NamespacePaths, node: u32) ?u32 {
        assert(node < none);
        assert(paths.parts.count() <= paths.parts.capacity());

        const parts = paths.parts.const_slice();
        const index = std.sort.partitionPoint(Part, parts, node, node_precedes);

        if (index == parts.len) return null;
        if (parts[index].node != node) return null;

        assert(index < parts.len);

        return @intCast(index);
    }

    fn level_of(
        paths: *const NamespacePaths,
        front: *const Front,
        owner: u32,
        scope: View,
    ) ?Level {
        assert(owner < none);
        assert(paths.state == .complete);
        assert(scope.index() < front.node_count());

        const view = front.view(owner) orelse return null;
        const position = scope.span().offset;

        if (namespaces.is_scope(view)) {
            if (owner > scope.index()) return null;
            return if (view.span().contains(position)) .{ .node = owner, .segment = 0 } else null;
        }

        const parts = paths.parts.const_slice();
        const bodies = paths.bodies.const_slice();
        const wanted: Body = .{ .owner = owner, .parts = parts, .until = scope.index() };
        const count = std.sort.partitionPoint(u32, bodies, wanted, Body.follows);
        if (count == 0) return null;

        const part = &parts[bodies[count - 1]];
        if (part.canonical != owner) return null;

        const namespace = namespaces.namespace_named_by(front.view(part.node).?).?;
        if (!namespace.span().contains(position)) return null;

        return .{ .node = namespace.index(), .segment = part.name.offset };
    }

    fn link(
        paths: *NamespacePaths,
        front: *const Front,
        options: struct { index: u32, owner: u32 },
    ) u32 {
        assert(options.index < paths.parts.count());
        assert(options.owner < none);

        const parts = paths.parts.slice();
        const part = &parts[options.index];

        assert(part.canonical == none);

        const wanted: Child = .of(options.owner, part.name.text(front.source));

        part.owner = options.owner;

        if (paths.find(front, &wanted)) |first| {
            assert(parts[first].node < part.node);

            part.canonical = parts[first].node;
        } else {
            paths.insert(options.index);

            part.canonical = part.node;
        }

        return part.canonical;
    }

    fn insert(paths: *NamespacePaths, created: u32) void {
        assert(created < paths.parts.count());

        const parts = paths.parts.slice();
        const hash = parts[created].hash();
        var slot = &paths.root;

        assert(parts[created].same == none);

        for (0..hash_bits + 1) |level| {
            if (slot.* == none) {
                slot.* = created;

                return;
            }

            const part = &parts[slot.*];

            if (part.hash() == hash) {
                parts[created].same = part.same;
                part.same = created;

                return;
            }

            assert(level < hash_bits);

            slot = &part.children[side_of(hash, @intCast(level))];
        }

        unreachable;
    }

    fn owner_of_namespace(paths: *const NamespacePaths, front: *const Front, namespace: View) u32 {
        assert(is_namespace_kind(namespace.javascript.kind()));
        assert(namespace.index() < front.node_count());

        const scope = namespaces.scope_parent_of(namespace).?;

        if (namespaces.namespace_filled_by(scope)) |outer| {
            if (paths.canonical_of(outer.index())) |owner| return owner;
        }

        return scope.index();
    }

    fn parts_named(paths: *const NamespacePaths, name: []const u8) []const u32 {
        assert(name.len > 0);
        assert(paths.named.count() <= paths.parts.count());

        const parts = paths.parts.const_slice();
        const named = paths.named.const_slice();
        const wanted: Named = .{ .hash = std.hash.Fnv1a_32.hash(name), .parts = parts };
        const start = std.sort.partitionPoint(u32, named, wanted, Named.follows);
        const count = std.sort.partitionPoint(u32, named[start..], wanted, Named.holds);

        return named[start..][0..count];
    }

    fn start_of(
        paths: *const NamespacePaths,
        front: *const Front,
        sought: *const Sought,
        index: u32,
    ) ?u32 {
        assert(index < paths.parts.count());
        assert(sought.segment < sought.path.len);

        const parts = paths.parts.const_slice();
        var part = &parts[index];

        for (0..sought.segment + 1) |climbed| {
            const name = sought.path[sought.segment - climbed].text(front.source);
            if (!std.mem.eql(u8, part.name.text(front.source), name)) return null;
            if (climbed == sought.segment) return part.owner;

            part = &parts[paths.index_of(part.owner) orelse return null];
        }

        unreachable;
    }
};

const Body = struct {
    owner: u32,
    parts: []const NamespacePaths.Part,
    until: u32,

    fn follows(body: Body, index: u32) bool {
        assert(body.owner < none);
        assert(index < body.parts.len);

        const part = &body.parts[index];

        if (part.canonical != body.owner) return part.canonical < body.owner;
        return part.node <= body.until;
    }
};

const Named = struct {
    hash: u32,
    parts: []const NamespacePaths.Part,

    fn follows(named: Named, index: u32) bool {
        assert(index < named.parts.len);
        assert(named.parts[index].name.length > 0);

        return named.parts[index].name_hash < named.hash;
    }

    fn holds(named: Named, index: u32) bool {
        assert(index < named.parts.len);
        assert(named.parts[index].name_hash >= named.hash);

        return named.parts[index].name_hash == named.hash;
    }
};

const hash_bits: u32 = @bitSizeOf(u32);
const none = @import("type_names.zig").none;

fn body_before(parts: []const NamespacePaths.Part, left: u32, right: u32) bool {
    assert(left < parts.len);
    assert(right < parts.len);

    if (parts[left].canonical != parts[right].canonical) {
        return parts[left].canonical < parts[right].canonical;
    }

    return left < right;
}

fn hash_of(options: struct { name: u32, owner: u32 }) u32 {
    assert(options.owner < none);

    return std.hash.int(std.hash.int(options.owner) ^ options.name);
}

fn named_before(parts: []const NamespacePaths.Part, left: u32, right: u32) bool {
    assert(left < parts.len);
    assert(right < parts.len);

    if (parts[left].name_hash != parts[right].name_hash) {
        return parts[left].name_hash < parts[right].name_hash;
    }

    return left < right;
}

fn node_precedes(node: u32, part: NamespacePaths.Part) bool {
    assert(node < none);
    assert(part.node < none);

    return part.node < node;
}

fn side_of(hash: u32, level: u5) u1 {
    assert(level < hash_bits);

    return @truncate(hash >> level);
}

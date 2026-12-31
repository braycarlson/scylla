const std = @import("std");
const assert = std.debug.assert;
const Front = @import("../front.zig").Front;
const NamespacePaths = @import("namespace_paths.zig").NamespacePaths;
const View = @import("../view.zig").View;
const is_namespace_kind = @import("javascript.zig").is_namespace_kind;
const namespaces = @import("namespaces.zig");
const types_named = @import("type_names.zig").types_named;

const Body = struct {
    parts: Range,
    path: Range,
    root: u32,
};

const Joined = struct {
    head: []const []const u8,
    tail: []const []const u8,

    fn equal(joined: *const Joined, names: []const []const u8) bool {
        assert(joined.tail.len > 0);
        assert(names.len > 0);

        const split = joined.head.len;
        if (names.len != split + joined.tail.len) return false;
        if (!names_equal(&.{ .held = names[0..split], .wanted = joined.head })) return false;

        return names_equal(&.{ .held = names[split..], .wanted = joined.tail });
    }
};

const Names = struct {
    held: []const []const u8,
    wanted: []const []const u8,
};

const Part = struct {
    node: u32,
    path: Range,
    root: u32,
};

const Range = struct {
    count: u32,
    start: u32,
};

const Walk = struct {
    bodies: std.AutoHashMapUnmanaged(u32, Body) = .empty,
    gpa: std.mem.Allocator,
    names: std.ArrayList([]const u8) = .empty,
    parts: std.ArrayList(Part) = .empty,

    fn deinit(walk: *Walk) void {
        walk.parts.deinit(walk.gpa);
        walk.names.deinit(walk.gpa);
        walk.bodies.deinit(walk.gpa);
        walk.* = undefined;
    }

    fn canonical_of(walk: *const Walk, root: u32, path: *const Joined) ?u32 {
        assert(path.tail.len > 0);
        assert(walk.parts.items.len > 0);

        for (walk.parts.items) |*part| {
            if (part.root != root) continue;
            if (path.equal(walk.names_of(part.path))) return part.node;
        }

        return null;
    }

    fn collect(walk: *Walk, front: *const Front) !void {
        assert(front.language == .typescript);
        assert(walk.parts.items.len == 0);

        for (0..front.node_count()) |position| {
            const node = front.view(@intCast(position)) orelse continue;
            if (!is_namespace_kind(node.javascript.kind())) continue;

            const first = node.child_first().?;
            if (first.javascript.kind() == .string_node) continue;

            try walk.namespace_add(front, node, first.span().text(front.source));
        }
    }

    fn names_of(walk: *const Walk, range: Range) []const []const u8 {
        assert(range.start + range.count <= walk.names.items.len);

        return walk.names.items[range.start..][0..range.count];
    }

    fn namespace_add(walk: *Walk, front: *const Front, node: View, header: []const u8) !void {
        assert(header.len > 0);
        assert(node.index() < front.node_count());

        const around = scope_around(node.parent().?);
        const start: u32 = @intCast(walk.names.items.len);
        var root = around.index();
        var outer: u32 = 0;

        if (walk.bodies.get(around.index())) |body| {
            root = body.root;
            outer = body.path.count;

            for (0..outer) |index| {
                const name = walk.names.items[body.path.start + index];

                try walk.names.append(walk.gpa, name);
            }
        }

        var segments = std.mem.splitScalar(u8, header, '.');

        for (0..header.len) |_| {
            try walk.names.append(walk.gpa, segments.next() orelse break);
        }

        const count: u32 = @intCast(walk.names.items.len - start);
        const parts_start: u32 = @intCast(walk.parts.items.len);
        var part = node;
        var spelled = node.child_first().?;

        for (0..count - outer) |dropped| {
            if (dropped > 0) {
                spelled = spelled.child_first().?;
                part = spelled;
            }

            try walk.parts.append(walk.gpa, .{
                .node = part.index(),
                .path = .{ .count = count - @as(u32, @intCast(dropped)), .start = start },
                .root = root,
            });
        }

        const block = node.children().last().?;

        assert(block.javascript.kind() == .statement_block);

        try walk.bodies.put(walk.gpa, block.index(), .{
            .parts = .{ .count = count - outer, .start = parts_start },
            .path = .{ .count = count, .start = start },
            .root = root,
        });
    }

    fn owner_of(walk: *const Walk, from: View, path: []const []const u8) ?u32 {
        assert(from.index() < from.node_count());
        assert(path.len > 0);

        var current: ?View = scope_around(from);

        for (0..from.node_count()) |_| {
            const scope = current orelse return null;

            if (walk.bodies.get(scope.index())) |body| {
                for (0..body.parts.count) |dropped| {
                    const around = walk.parts.items[body.parts.start + dropped].path;

                    const node = walk.canonical_of(body.root, &.{
                        .head = walk.names_of(around),
                        .tail = path,
                    });

                    if (node) |found| return found;
                }
            } else {
                const node = walk.canonical_of(scope.index(), &.{ .head = &.{}, .tail = path });

                if (node) |found| return found;
            }

            current = if (scope.parent()) |parent| scope_around(parent) else null;
        }

        unreachable;
    }
};

const Writer = struct {
    depth: u32 = 0,
    gpa: std.mem.Allocator,
    names: []const []const u8,
    out: std.ArrayList(u8) = .empty,
    random: std.Random,

    fn block_write(writer: *Writer, opened_max: u32) !void {
        assert(writer.depth == 0);
        assert(opened_max > 0);

        for (0..opened_max * 2) |_| {
            if (writer.random.uintLessThan(u32, 3) == 0) {
                if (writer.depth == 0) continue;

                try writer.write("}\n");

                writer.depth -= 1;
            } else {
                try writer.write(openers[writer.random.uintLessThan(u32, openers.len)]);

                writer.depth += 1;
            }

            try writer.write(leaves[writer.random.uintLessThan(u32, leaves.len)]);
        }

        for (0..writer.depth) |_| {
            try writer.write("}\n");
            try writer.write(leaves[writer.random.uintLessThan(u32, leaves.len)]);
        }

        writer.depth = 0;
    }

    fn write(writer: *Writer, text: []const u8) !void {
        assert(text.len > 0);
        assert(writer.names.len > 0);

        for (text) |byte| {
            if (byte == '#') {
                const chosen = writer.random.uintLessThan(u32, @intCast(writer.names.len));

                try writer.out.appendSlice(writer.gpa, writer.names[chosen]);
            } else {
                try writer.out.append(writer.gpa, byte);
            }
        }
    }
};

const capacity: Front.Capacity = .{
    .diagnostic_count_max = 1 << 10,
    .event_count_max = 1 << 16,
    .node_count_max = 1 << 14,
    .semantic = .{
        .binding_count_max = 1 << 12,
        .fact_count_max = 1 << 10,
        .reference_count_max = 1 << 12,
        .scope_count_max = 1 << 12,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 14,
};

const leaves = [_][]const u8{
    "export class Held { size() { return 1; } }\n",
    "export type Kept = 1;\n",
    "let a: #.Held;\n",
    "let b: #.Kept;\n",
    "let c: #.#.Held;\n",
    "let d: #.#.Kept;\n",
    "let e: #.#.#.Held;\n",
};

const names_few = [_][]const u8{ "Ant", "Bee", "Cat" };
const names_many = [_][]const u8{ "Ant", "Bee", "Cat", "Dog", "Elk", "Fox", "Gnu", "Hen", "Ibis" };

const openers = [_][]const u8{
    "namespace # {\n",
    "namespace # {\n",
    "export namespace # {\n",
    "namespace #.# {\n",
    "namespace #.#.# {\n",
    "declare module # {\n",
    "declare module \"#\" {\n",
    "function run() {\n",
    "{\n",
};

const options: Front.Options = .{
    .globals = &.{},
    .python_version = .py310,
    .vocabulary = .empty,
};

const round_count: u32 = 24;

test "a qualified name finds the namespace that a walk over every scope finds" {
    const gpa = std.testing.allocator;
    var random: std.Random.DefaultPrng = .init(std.testing.random_seed);
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.typescript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .typescript);
    defer front.deinit(gpa);

    var found: u32 = 0;

    for (0..round_count) |round| {
        var writer: Writer = .{
            .gpa = gpa,
            .names = if (round % 2 == 0) &names_few else &names_many,
            .random = random.random(),
        };

        defer writer.out.deinit(gpa);

        for ([_]u32{ 4, 12, 120 }) |opened_max| try writer.block_write(opened_max);

        errdefer std.debug.print("{s}\n", .{writer.out.items});

        try front.parse(&scratch, .of(.typescript), writer.out.items, &options);

        found += try walk_agrees(&front);
    }

    try std.testing.expect(found >= round_count * 8);
}

test "a table that cannot hold every namespace holds none" {
    const gpa = std.testing.allocator;
    const source = "namespace Ant.Bee {}\nnamespace Cat { namespace Dog {} }\n";
    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.typescript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .typescript);
    defer front.deinit(gpa);

    try front.parse(&scratch, .of(.typescript), source, &options);

    for ([_]u32{ 1, 2, 3, 4 }) |count_max| {
        var held: NamespacePaths = try .init(gpa, count_max);
        defer held.deinit(gpa);

        held.build(&front);

        const expected: u32 = if (count_max == 4) 4 else 0;

        try std.testing.expectEqual(expected, held.parts.count());
        try std.testing.expectEqual(expected, held.named.count());
        try std.testing.expectEqual(count_max == 4, held.state == .complete);
    }
}

fn names_equal(names: *const Names) bool {
    assert(names.held.len == names.wanted.len);
    assert(names.held.len <= std.math.maxInt(u32));

    for (names.held, names.wanted) |held, wanted| {
        if (!std.mem.eql(u8, held, wanted)) return false;
    }

    return true;
}

fn scope_around(from: View) View {
    assert(from.index() < from.node_count());

    var current = from;

    for (0..from.node_count()) |_| {
        switch (current.javascript.kind()) {
            .program, .statement_block => return current,
            else => current = current.parent().?,
        }
    }

    unreachable;
}

fn walk_agrees(front: *const Front) !u32 {
    assert(front.outcome.? == .complete);
    assert(front.language == .typescript);

    var walk: Walk = .{ .gpa = std.testing.allocator };
    defer walk.deinit();

    try walk.collect(front);

    for (walk.parts.items) |*part| {
        const expected = walk.canonical_of(part.root, &.{
            .head = &.{},
            .tail = walk.names_of(part.path),
        });
        const node = front.view(part.node).?;

        try std.testing.expectEqual(expected, namespaces.canonical_node_of(front, node));
    }

    var found: u32 = 0;

    for (0..front.node_count()) |position| {
        const node = front.view(@intCast(position)) orelse continue;
        if (node.javascript.kind() != .nested_type_identifier) continue;

        found += try name_agrees(&walk, front, node);
    }

    assert(found <= front.node_count());

    return found;
}

fn name_agrees(walk: *const Walk, front: *const Front, node: View) !u32 {
    assert(node.index() < front.node_count());
    assert(walk.parts.items.len <= front.node_count());

    const span = node.span();
    var path: [namespaces.segment_count_max][]const u8 = undefined;
    var count: u32 = 0;
    var segments = std.mem.splitScalar(u8, span.text(front.source), '.');

    for (&path) |*segment| {
        segment.* = segments.next() orelse break;
        count += 1;
    }

    assert(count > 1);

    const owner = walk.owner_of(node, path[0 .. count - 1]);
    const container = namespaces.resolve_qualified_container(front, span);
    const alias = namespaces.resolve_qualified_type_alias(front, span);

    errdefer std.debug.print("{s} at {d}\n", .{ span.text(front.source), span.offset });

    const held = owner orelse {
        try std.testing.expectEqual(null, container);
        try std.testing.expectEqual(null, alias);

        return 0;
    };

    var members = types_named(front, &.{ .name = path[count - 1], .role = .member, .scope = held });
    const member: ?u32 = if (members.next()) |row| row.node else null;
    const resolved: ?u32 = if (container) |*answer| answer.node else null;

    try std.testing.expectEqual(member, resolved);

    var aliases = types_named(front, &.{
        .name = path[count - 1],
        .role = .member_alias,
        .scope = held,
    });

    const aliased = aliases.next();

    try std.testing.expectEqual(aliased == null, alias == null);

    if (alias != null) return 1;
    return if (member == null) 0 else 1;
}

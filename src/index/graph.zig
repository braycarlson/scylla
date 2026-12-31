const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Fact = @import("../syntax.zig").fact.Fact;
const FileID = @import("../stdx.zig").file_id.FileID;
const Store = @import("store.zig");
const generic = @import("../stdx.zig").graph;
const identifier = @import("../syntax.zig").python.identifier;
const hash_of = std.hash.Fnv1a_64.hash;
const Language = @import("../syntax.zig").language.Language;
const SourceType = @import("../syntax.zig").language.SourceType;
const Graph = @This();

counts: []u32,
cycle_members: ArrayType(FileID),
edges: ArrayType(Edge),
file_count_max: u32,
generations: []?u32,
lengths: ArrayType(u32),
moves: ?u64,
order_held: ArrayType(FileID),
scratch: generic.Scratch,
starts: []u32,

pub const Capacity = struct {
    edge_count_max: u32,
    file_count_max: u32,
};

pub const Edge = struct {
    eager: bool,
    fact: u32,
    from: FileID,
    role: Role,
    to: ?u32,

    pub const Role = union(enum) {
        binding,
        package: u32,
        submodule,
    };

    pub fn resolved(edge: *const Edge) bool {
        if (edge.to) |target| assert(target != std.math.maxInt(u32));

        return edge.to != null;
    }
};

pub const Cycles = struct {
    cursor: u32,
    graph: *const Graph,
    offset: u32,

    pub fn next(iterator: *Cycles) ?[]const FileID {
        const lengths = iterator.graph.lengths.const_slice();

        assert(iterator.cursor <= lengths.len);

        if (iterator.cursor == lengths.len) return null;

        const start = iterator.offset;
        const end = start + lengths[iterator.cursor];

        assert(end <= iterator.graph.cycle_members.count());

        iterator.cursor += 1;
        iterator.offset = end;

        return iterator.graph.cycle_members.const_slice()[start..end];
    }
};

pub const Dependents = struct {
    cursor: u32,
    graph: *const Graph,
    target: u32,

    pub fn next(dependents: *Dependents) ?FileID {
        const edges = dependents.graph.edges.const_slice();

        assert(dependents.cursor <= edges.len);

        for (0..edges.len) |_| {
            if (dependents.cursor >= edges.len) return null;

            const position = dependents.cursor;
            const edge = edges[position];

            dependents.cursor += 1;

            if (edge.to != dependents.target) continue;
            if (dependents.repeated(position, &edge)) continue;
            return edge.from;
        }

        return null;
    }

    fn repeated(dependents: *const Dependents, position: u32, edge: *const Edge) bool {
        assert(edge.from.index() < dependents.graph.starts.len);

        const graph = dependents.graph;
        const start = graph.starts[edge.from.index()];

        assert(start <= position);

        for (graph.edges.const_slice()[start..position]) |held| {
            if (held.to != dependents.target) continue;
            if (held.from == edge.from) return true;
        }

        return false;
    }
};

const Ordering = struct {
    cycle_members: *ArrayType(FileID),
    lengths: *ArrayType(u32),
    order: *ArrayType(FileID),

    pub fn component(
        ordering: *Ordering,
        members: []const u32,
        looping: bool,
    ) error{Truncated}!void {
        assert(members.len > 0);

        const first = ordering.order.count();

        if (ordering.order.unused_capacity() < members.len) return error.Truncated;

        for (0..members.len) |offset| {
            ordering.order.push(.of(members[members.len - 1 - offset]));
        }

        std.mem.sortUnstable(FileID, ordering.order.slice()[first..], {}, file_less);

        if (!looping) return;
        if (ordering.cycle_members.unused_capacity() < members.len) return error.Truncated;
        if (ordering.lengths.full()) return error.Truncated;

        ordering.cycle_members.push_slice(ordering.order.const_slice()[first..]);
        ordering.lengths.push(@intCast(members.len));
    }
};

const Topology = struct {
    counts: []const u32,
    edges: []const Edge,
    starts: []const u32,
    store: *const Store,

    pub fn edge_count_of(topology: *const Topology, node: u32) u32 {
        assert(node < topology.counts.len);
        assert(topology.counts.len == topology.starts.len);

        return topology.counts[node];
    }

    pub fn edge_target_of(topology: *const Topology, slot: generic.EdgeSlot) ?u32 {
        assert(slot.ordinal < topology.counts[slot.node]);

        const edge = topology.edges[topology.starts[slot.node] + slot.ordinal];

        assert(edge.from.index() == slot.node);

        if (!edge.eager) return null;
        return edge.to;
    }

    pub fn holds(topology: *const Topology, node: u32) bool {
        assert(node < topology.counts.len);

        return topology.store.resident(.of(node));
    }
};

const SourceTest = struct {
    name: []const u8,
    source: []const u8,
};

const FindResolver = struct {
    pub fn resolve(
        resolver: *const FindResolver,
        specifier: []const u8,
        from: FileID,
        store: *const Store,
    ) ?u32 {
        _ = resolver;
        _ = from;
        assert(specifier.len <= std.math.maxInt(u32));

        return store.find(hash_of(specifier));
    }
};

pub const depth_max: u32 = 1 << 16;
const specifier_bytes_max: u32 = 1 << 10;
const trivia = " \t\x0c\\\r\n";

pub fn init(gpa: std.mem.Allocator, capacity: Capacity) error{OutOfMemory}!Graph {
    assert(capacity.edge_count_max > 0);
    assert(capacity.file_count_max > 0);
    assert(capacity.file_count_max <= depth_max);

    const file_count_max = capacity.file_count_max;
    const counts = try gpa.alloc(u32, file_count_max);
    errdefer gpa.free(counts);

    const generations = try gpa.alloc(?u32, file_count_max);
    errdefer gpa.free(generations);

    const starts = try gpa.alloc(u32, file_count_max);
    errdefer gpa.free(starts);

    var cycle_members: ArrayType(FileID) = try .init(gpa, file_count_max);
    errdefer cycle_members.deinit(gpa);

    var edges: ArrayType(Edge) = try .init(gpa, capacity.edge_count_max);
    errdefer edges.deinit(gpa);

    var lengths: ArrayType(u32) = try .init(gpa, file_count_max);
    errdefer lengths.deinit(gpa);

    var order_held: ArrayType(FileID) = try .init(gpa, file_count_max);
    errdefer order_held.deinit(gpa);

    var graph: Graph = .{
        .counts = counts,
        .cycle_members = cycle_members,
        .edges = edges,
        .file_count_max = file_count_max,
        .generations = generations,
        .lengths = lengths,
        .moves = null,
        .order_held = order_held,
        .scratch = try .init(gpa, file_count_max),
        .starts = starts,
    };

    graph.clear();

    assert(graph.counts.len == file_count_max);
    assert(graph.starts.len == file_count_max);

    return graph;
}

pub fn deinit(graph: *Graph, gpa: std.mem.Allocator) void {
    assert(graph.counts.len == graph.file_count_max);

    graph.scratch.deinit(gpa);
    graph.order_held.deinit(gpa);
    graph.lengths.deinit(gpa);
    graph.edges.deinit(gpa);
    graph.cycle_members.deinit(gpa);
    gpa.free(graph.starts);
    gpa.free(graph.generations);
    gpa.free(graph.counts);
    graph.* = undefined;
}

pub fn build(
    graph: *Graph,
    store: *const Store,
    comptime Resolver: type,
    resolver: *const Resolver,
) error{Truncated}!void {
    comptime assert(@hasDecl(Resolver, "resolve"));

    graph.clear();
    graph.moves = store.moves_count();

    var files = store.files();

    for (0..graph.file_count_max) |_| {
        const file = files.next() orelse break;

        graph.generations[file.index()] = store.generation_of(file);

        graph.edges_read(store, file, Resolver, resolver) catch |err| {
            graph.clear();

            return err;
        };
    }

    graph.order_read(store) catch |err| {
        graph.clear();

        return err;
    };

    assert(graph.order_held.count() <= graph.file_count_max);
}

pub fn clear(graph: *Graph) void {
    graph.moves = null;

    graph.cycle_members.clear();
    graph.edges.clear();
    graph.lengths.clear();
    graph.order_held.clear();

    @memset(graph.counts, 0);
    @memset(graph.generations, null);
    @memset(graph.starts, 0);

    assert(graph.edges.count() == 0);
    assert(graph.order_held.count() == 0);
}

pub fn count(graph: *const Graph) u32 {
    assert(graph.edges.count() <= graph.edges.capacity());

    return graph.edges.count();
}

pub fn current(graph: *const Graph, store: *const Store) bool {
    if (graph.moves == store.moves_count()) return true;

    for (graph.generations, 0..) |generation, index| {
        const held = generation orelse continue;
        const file: FileID = .of(@intCast(index));
        if (!store.resident(file)) return false;
        if (store.generation_of(file) != held) return false;
    }

    return true;
}

pub fn cycles(graph: *const Graph) Cycles {
    assert(graph.lengths.count() <= graph.cycle_members.count());

    return .{ .cursor = 0, .graph = graph, .offset = 0 };
}

pub fn dependents_of(graph: *const Graph, file: FileID) Dependents {
    assert(file.index() < graph.file_count_max);

    return .{ .cursor = 0, .graph = graph, .target = file.index() };
}

pub fn edges_of(graph: *const Graph, file: FileID) []const Edge {
    assert(@backingInt(file) != std.math.maxInt(u32));

    const index = file.index();

    assert(index < graph.file_count_max);

    const start = graph.starts[index];
    const end = start + graph.counts[index];

    assert(end <= graph.edges.count());

    return graph.edges.const_slice()[start..end];
}

pub fn generation_of(graph: *const Graph, file: FileID) ?u32 {
    assert(@backingInt(file) != std.math.maxInt(u32));

    const index = file.index();

    assert(index < graph.file_count_max);

    return graph.generations[index];
}

pub fn order(graph: *const Graph) []const FileID {
    assert(graph.order_held.count() <= graph.file_count_max);

    return graph.order_held.const_slice();
}

fn edges_read(
    graph: *Graph,
    store: *const Store,
    file: FileID,
    comptime Resolver: type,
    resolver: *const Resolver,
) error{Truncated}!void {
    assert(@backingInt(file) != std.math.maxInt(u32));

    const index = file.index();
    const front = store.front_of(file);
    const start = graph.edges.count();
    var buffer: [specifier_bytes_max]u8 = undefined;

    graph.starts[index] = start;

    const python = store.language_of(file) == .python;

    for (store.facts_of(file), 0..) |fact, position| {
        const ordinal: u32 = @intCast(position);

        if (python) try graph.packages_read(store, file, ordinal, Resolver, resolver);

        const target: ?u32 = if (front.specifier_of(fact, &buffer)) |specifier|
            target_read(store, file, specifier, Resolver, resolver)
        else
            null;

        const submodule = if (python) submodule_of(store, file, fact, Resolver, resolver) else null;
        const superseded = target == file.index() and submodule != null;

        try graph.edge_push(store, file, ordinal, .binding, target, superseded);

        if (submodule) |found| try graph.edge_push(store, file, ordinal, .submodule, found, false);
    }

    graph.counts[index] = graph.edges.count() - start;

    assert(graph.starts[index] + graph.counts[index] == graph.edges.count());
}

fn edge_push(
    graph: *Graph,
    store: *const Store,
    file: FileID,
    fact: u32,
    role: Edge.Role,
    target: ?u32,
    implied: bool,
) error{Truncated}!void {
    assert(fact < store.facts_of(file).len);
    if (target) |found| assert(found != std.math.maxInt(u32));
    if (implied) assert(target == file.index());

    const held = store.facts_of(file)[fact];

    if (graph.edges.full()) return error.Truncated;

    graph.edges.push(.{
        .eager = held.placement != .function_body and !implied,
        .fact = fact,
        .from = file,
        .role = role,
        .to = target,
    });
}

fn packages_read(
    graph: *Graph,
    store: *const Store,
    file: FileID,
    fact: u32,
    comptime Resolver: type,
    resolver: *const Resolver,
) error{Truncated}!void {
    assert(@backingInt(file) != std.math.maxInt(u32));
    assert(fact < store.facts_of(file).len);

    const held = store.facts_of(file)[fact];
    const specifier = held.specifier_span() orelse return;
    const text = specifier.text(store.source_of(file));
    const dots = std.mem.findNone(u8, text, "." ++ trivia) orelse text.len;

    assert(text.len > 0);
    assert(dots <= text.len);

    if (dots == text.len) return;
    if (dots > 0) try graph.package_read(store, file, fact, text[0..dots], Resolver, resolver);

    for (dots + 1..text.len) |cut| {
        if (text[cut] != '.') continue;

        try graph.package_read(store, file, fact, text[0..cut], Resolver, resolver);
    }
}

fn package_read(
    graph: *Graph,
    store: *const Store,
    file: FileID,
    fact: u32,
    prefix: []const u8,
    comptime Resolver: type,
    resolver: *const Resolver,
) error{Truncated}!void {
    assert(prefix.len > 0);
    assert(prefix.len < std.math.maxInt(u32));
    assert(@backingInt(file) != std.math.maxInt(u32));
    assert(fact < store.facts_of(file).len);

    const package = std.mem.trimEnd(u8, prefix, trivia);
    const target = target_read(store, file, package, Resolver, resolver) orelse return;
    const implied = target == file.index();
    const role: Edge.Role = .{ .package = @intCast(package.len) };

    assert(package.len > 0);

    try graph.edge_push(store, file, fact, role, target, implied);
}

fn submodule_of(
    store: *const Store,
    file: FileID,
    fact: Fact,
    comptime Resolver: type,
    resolver: *const Resolver,
) ?u32 {
    assert(@backingInt(file) != std.math.maxInt(u32));
    assert(fact.specifier.end() <= store.source_of(file).len);

    const source = store.source_of(file);
    const specifier = fact.specifier_span() orelse return null;
    const remote = fact.remote_span() orelse return null;

    if (fact.kind != .import_named) return null;
    if (remote.offset == specifier.offset) return null;

    const package = specifier.text(source);
    const member = remote.text(source);
    const separator: []const u8 = if (std.mem.endsWith(u8, package, ".")) "" else ".";
    const length = package.len + separator.len + member.len;
    var buffer: [specifier_bytes_max]u8 = undefined;

    assert(package.len > 0);
    assert(member.len > 0);

    if (length > buffer.len) return null;

    @memcpy(buffer[0..package.len], package);
    @memcpy(buffer[package.len..][0..separator.len], separator);
    @memcpy(buffer[package.len + separator.len ..][0..member.len], member);

    return target_read(store, file, buffer[0..length], Resolver, resolver);
}

fn target_read(
    store: *const Store,
    file: FileID,
    specifier: []const u8,
    comptime Resolver: type,
    resolver: *const Resolver,
) ?u32 {
    assert(specifier.len > 0);
    assert(@backingInt(file) != std.math.maxInt(u32));

    if (store.language_of(file) != .python) return resolver.resolve(specifier, file, store);
    if (is_normal(specifier)) return resolver.resolve(specifier, file, store);

    var buffer: [specifier_bytes_max]u8 = undefined;
    const normal = normal_of(specifier, &buffer) orelse return null;

    return resolver.resolve(normal, file, store);
}

fn is_normal(module: []const u8) bool {
    assert(module.len > 0);
    assert(module.len <= std.math.maxInt(u32));

    for (module) |byte| {
        if (byte >= 0x80) return false;
        if (std.mem.findScalar(u8, trivia, byte) != null) return false;
    }

    return true;
}

fn normal_of(module: []const u8, buffer: *[specifier_bytes_max]u8) ?[]const u8 {
    assert(module.len > 0);
    assert(module.len <= std.math.maxInt(u32));

    var piece_buffer: [identifier.bytes_max]u8 = undefined;
    var pieces = std.mem.tokenizeAny(u8, module, trivia);
    var length: usize = 0;

    for (0..module.len) |_| {
        const piece = pieces.next() orelse break;
        const normal = identifier.normalized(piece, &piece_buffer);
        if (normal.len > buffer.len - length) return null;

        @memcpy(buffer[length..][0..normal.len], normal);
        length += normal.len;
    }

    assert(length <= buffer.len);

    return buffer[0..length];
}

fn order_read(graph: *Graph, store: *const Store) error{Truncated}!void {
    const topology: Topology = .{
        .counts = graph.counts,
        .edges = graph.edges.const_slice(),
        .starts = graph.starts,
        .store = store,
    };

    var ordering: Ordering = .{
        .cycle_members = &graph.cycle_members,
        .lengths = &graph.lengths,
        .order = &graph.order_held,
    };

    try generic.components(
        Topology,
        Ordering,
        graph.file_count_max,
        &graph.scratch,
        &topology,
        &ordering,
    );
}

fn file_less(context: void, left: FileID, right: FileID) bool {
    _ = context;

    assert(@backingInt(left) != std.math.maxInt(u32));
    assert(@backingInt(right) != std.math.maxInt(u32));

    return left.index() < right.index();
}

fn limits_test(file_count_max: u32) Store.Limits {
    assert(file_count_max < std.math.maxInt(u32));

    return limits_test_language(file_count_max, .python);
}

fn limits_test_language(file_count_max: u32, language: Language) Store.Limits {
    assert(file_count_max < std.math.maxInt(u32));

    var slots: [Language.count][Store.class_count]u32 = @splat(@splat(0));

    slots[@backingInt(language)][Store.Limits.class_of(1_024)] = file_count_max;

    return .{
        .file_count_max = file_count_max,
        .front = .{
            .diagnostic_count_max = 32,
            .event_count_max = 2_048,
            .node_count_max = 1_024,
            .semantic = .{
                .binding_count_max = 128,
                .fact_count_max = 128,
                .reference_count_max = 128,
                .scope_count_max = 32,
            },
            .tag_count_max = 128,
            .token_count_max = 512,
        },
        .line_count_max = 128,
        .slots = slots,
        .source_bytes_max = 1_024,
    };
}

fn store_test(store: *Store, gpa: std.mem.Allocator, sources: []const SourceTest) !void {
    assert(sources.len <= std.math.maxInt(u32));

    return store_test_type(store, gpa, sources, .of(.python));
}

fn store_test_type(
    store: *Store,
    gpa: std.mem.Allocator,
    sources: []const SourceTest,
    source_type: SourceType,
) !void {
    assert(sources.len <= std.math.maxInt(u32));

    const limits = limits_test_language(@intCast(sources.len), source_type.language);

    try store.init(gpa, &limits, .reject);
    errdefer store.deinit(gpa);

    for (sources) |held| _ = try store.insert(hash_of(held.name), source_type, held.source);
}

fn count_test(iterator: anytype) u32 {
    comptime assert(@typeInfo(@TypeOf(iterator)) == .pointer);

    var total: u32 = 0;

    for (0..depth_max) |_| {
        _ = iterator.next() orelse break;

        total += 1;
    }

    assert(total <= depth_max);

    return total;
}

test "a linear chain orders dependencies first" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try store_test(&store, gpa, &.{
        .{ .name = "a", .source = "import b\n" },
        .{ .name = "b", .source = "import c\n" },
        .{ .name = "c", .source = "x = 1\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 3 });
    defer graph.deinit(gpa);

    try graph.build(&store, FindResolver, &.{});
    try std.testing.expectEqual(2, graph.count());

    const found = graph.order();

    try std.testing.expectEqual(3, found.len);
    try std.testing.expectEqualStrings("x = 1\n", store.source_of(found[0]));
    try std.testing.expectEqualStrings("import c\n", store.source_of(found[1]));
    try std.testing.expectEqualStrings("import b\n", store.source_of(found[2]));

    var cycles_found = graph.cycles();

    try std.testing.expectEqual(0, count_test(&cycles_found));
}

test "a diamond orders the shared dependency first" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try store_test(&store, gpa, &.{
        .{ .name = "a", .source = "import b\nimport c\n" },
        .{ .name = "b", .source = "import d\n" },
        .{ .name = "c", .source = "import d\n" },
        .{ .name = "d", .source = "x = 1\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 4 });
    defer graph.deinit(gpa);

    try graph.build(&store, FindResolver, &.{});
    try std.testing.expectEqual(4, graph.count());

    const found = graph.order();

    try std.testing.expectEqual(4, found.len);
    try std.testing.expectEqualStrings("x = 1\n", store.source_of(found[0]));
    try std.testing.expectEqualStrings("import b\nimport c\n", store.source_of(found[3]));

    var cycles_found = graph.cycles();
    var shared = graph.dependents_of(.of(3));
    var head = graph.dependents_of(.of(0));

    try std.testing.expectEqual(0, count_test(&cycles_found));
    try std.testing.expectEqual(2, count_test(&shared));
    try std.testing.expectEqual(0, count_test(&head));
}

test "a two file cycle is one component" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try store_test(&store, gpa, &.{
        .{ .name = "a", .source = "import b\n" },
        .{ .name = "b", .source = "import a\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 2 });
    defer graph.deinit(gpa);

    try graph.build(&store, FindResolver, &.{});

    var cycles_found = graph.cycles();
    const cycle = cycles_found.next().?;
    const extra = cycles_found.next();

    try std.testing.expectEqual(null, extra);
    try std.testing.expectEqualSlices(FileID, &.{ .of(0), .of(1) }, cycle);
    try std.testing.expectEqual(2, graph.order().len);
}

test "a self import is a cycle of one" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try store_test(&store, gpa, &.{
        .{ .name = "a", .source = "import a\n" },
        .{ .name = "b", .source = "x = 1\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 2 });
    defer graph.deinit(gpa);

    try graph.build(&store, FindResolver, &.{});

    var cycles_found = graph.cycles();
    const cycle = cycles_found.next().?;
    const extra = cycles_found.next();

    try std.testing.expectEqual(null, extra);
    try std.testing.expectEqualSlices(FileID, &.{.of(0)}, cycle);
}

test "an unresolved specifier keeps its edge" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try store_test(&store, gpa, &.{.{ .name = "a", .source = "import missing\n" }});
    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 1 });
    defer graph.deinit(gpa);

    try graph.build(&store, FindResolver, &.{});

    const edges = graph.edges_of(.of(0));

    try std.testing.expectEqual(1, edges.len);
    try std.testing.expect(!edges[0].resolved());
    try std.testing.expectEqual(null, edges[0].to);
    try std.testing.expectEqual(FileID.of(0), edges[0].from);
    try std.testing.expectEqual(1, graph.order().len);
}

test "a spaced relative import resolves by the module name it spells" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try store_test(&store, gpa, &.{
        .{ .name = "a", .source = "from . . \u{FB01}le import thing\n" },
        .{ .name = "..", .source = "x = 1\n" },
        .{ .name = "..file", .source = "thing = 1\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 3 });
    defer graph.deinit(gpa);

    try graph.build(&store, FindResolver, &.{});

    const edges = graph.edges_of(.of(0));

    try std.testing.expectEqual(2, edges.len);
    try std.testing.expectEqual(1, edges[0].to);
    try std.testing.expectEqual(2, edges[1].to);
    try std.testing.expectEqual(Edge.Role.binding, edges[1].role);
}

test "a python module name drops its trivia and takes its normal form" {
    const long: [specifier_bytes_max + 1]u8 = @splat('a');
    var buffer: [specifier_bytes_max]u8 = undefined;

    try std.testing.expectEqualStrings("pkg.file", normal_of("pkg . \u{FB01}le", &buffer).?);
    try std.testing.expectEqualStrings("pkg.file", normal_of("pkg.\\\r\n\tfile", &buffer).?);
    try std.testing.expectEqualStrings("..file", normal_of(". . file", &buffer).?);
    try std.testing.expectEqualStrings(long[1..], normal_of(long[1..], &buffer).?);
    try std.testing.expectEqual(null, normal_of(&long, &buffer));
    try std.testing.expect(is_normal("pkg.file"));
    try std.testing.expect(!is_normal("pkg .file"));
    try std.testing.expect(!is_normal("pkg.\u{FB01}le"));
}

const CountingResolver = struct {
    asked: *u32,

    pub fn resolve(
        resolver: *const CountingResolver,
        specifier: []const u8,
        from: FileID,
        store: *const Store,
    ) ?u32 {
        _ = from;

        resolver.asked.* += 1;

        assert(specifier.len > 0);

        return store.find(hash_of(specifier));
    }
};

test "an empty specifier is an unresolved edge that is not resolved" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try store_test(&store, gpa, &.{
        .{ .name = "a", .source = "__all__ = [\"x\"]\nimport b\n" },
        .{ .name = "b", .source = "y = 1\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 2 });
    defer graph.deinit(gpa);

    var asked: u32 = 0;

    try graph.build(&store, CountingResolver, &.{ .asked = &asked });
    try std.testing.expectEqual(1, asked);

    const edges = graph.edges_of(.of(0));

    try std.testing.expectEqual(2, edges.len);
    try std.testing.expectEqual(0, edges[0].fact);
    try std.testing.expect(!edges[0].resolved());
    try std.testing.expectEqual(null, edges[0].to);
    try std.testing.expect(edges[1].resolved());
    try std.testing.expectEqual(1, edges[1].to.?);

    var dependents = graph.dependents_of(.of(1));
    var cycles_found = graph.cycles();

    try std.testing.expectEqual(1, count_test(&dependents));
    try std.testing.expectEqualSlices(FileID, &.{ .of(1), .of(0) }, graph.order());
    try std.testing.expectEqual(0, count_test(&cycles_found));
}

test "a file nobody imports still reaches the order" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try store_test(&store, gpa, &.{
        .{ .name = "a", .source = "import b\n" },
        .{ .name = "b", .source = "x = 1\n" },
        .{ .name = "c", .source = "y = 2\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 3 });
    defer graph.deinit(gpa);

    try graph.build(&store, FindResolver, &.{});

    var dependents = graph.dependents_of(.of(2));

    try std.testing.expectEqual(3, graph.order().len);
    try std.testing.expectEqual(0, graph.edges_of(.of(2)).len);
    try std.testing.expectEqual(0, count_test(&dependents));
}

test "an overflowing edge table clears the graph" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try store_test(&store, gpa, &.{
        .{ .name = "a", .source = "import b\nimport c\n" },
        .{ .name = "b", .source = "x = 1\n" },
        .{ .name = "c", .source = "y = 2\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 1, .file_count_max = 3 });
    defer graph.deinit(gpa);

    try std.testing.expectError(error.Truncated, graph.build(&store, FindResolver, &.{}));
    try std.testing.expectEqual(0, graph.count());
    try std.testing.expectEqual(0, graph.order().len);

    var cycles_found = graph.cycles();

    try std.testing.expectEqual(0, count_test(&cycles_found));
    try std.testing.expectEqual(0, graph.edges_of(.of(0)).len);
}

const NamedResolver = struct {
    names: []const SourceIndexTest,

    pub fn resolve(
        resolver: *const NamedResolver,
        specifier: []const u8,
        from: FileID,
        store: *const Store,
    ) ?u32 {
        _ = from;
        _ = store;
        assert(specifier.len <= std.math.maxInt(u32));

        for (resolver.names) |held| {
            if (std.mem.eql(u8, held.name, specifier)) return held.index;
        }

        return null;
    }
};

const SourceIndexTest = struct {
    index: u32,
    name: []const u8,
};

test "a resolver that captures a name table outside the store resolves" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try store_test(&store, gpa, &.{
        .{ .name = "a", .source = "import base\n" },
        .{ .name = "b", .source = "import shared\n" },
        .{ .name = "c", .source = "x = 1\n" },
    });

    defer store.deinit(gpa);

    const names = [_]SourceIndexTest{
        .{ .index = 2, .name = "base" },
        .{ .index = 2, .name = "shared" },
    };

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 3 });
    defer graph.deinit(gpa);

    try graph.build(&store, NamedResolver, &.{ .names = &names });
    try std.testing.expectEqual(2, graph.count());
    try std.testing.expect(graph.edges_of(.of(0))[0].resolved());
    try std.testing.expectEqual(2, graph.edges_of(.of(0))[0].to.?);
    try std.testing.expectEqual(2, graph.edges_of(.of(1))[0].to.?);

    var dependents = graph.dependents_of(.of(2));

    try std.testing.expectEqual(2, count_test(&dependents));
    try std.testing.expectEqual(2, names.len);
}

test "javascript dynamic imports build edges and ignore non literal specifiers" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;
    const module_js: SourceType = .{ .flavor = .module, .language = .javascript };

    try store_test_type(
        &store,
        gpa,
        &.{
            .{
                .name = "entry",
                .source = "const { join } = await import(\"path\");\n" ++
                    "import(dynamic_name);\n" ++
                    "async function lazy() { return import(\"lazy\"); }\n",
            },
            .{ .name = "path", .source = "export function join() {}\n" },
            .{ .name = "lazy", .source = "import \"entry\";\n" },
        },
        module_js,
    );

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 3 });
    defer graph.deinit(gpa);

    try graph.build(&store, FindResolver, &.{});

    const entry_edges = graph.edges_of(.of(0));

    try std.testing.expectEqual(2, entry_edges.len);
    try std.testing.expect(entry_edges[0].resolved());
    try std.testing.expect(entry_edges[0].eager);
    try std.testing.expectEqual(1, entry_edges[0].to.?);
    try std.testing.expect(entry_edges[1].resolved());
    try std.testing.expect(!entry_edges[1].eager);
    try std.testing.expectEqual(2, entry_edges[1].to.?);

    var path_dependents = graph.dependents_of(.of(1));

    try std.testing.expectEqual(1, count_test(&path_dependents));

    var lazy_dependents = graph.dependents_of(.of(2));

    try std.testing.expectEqual(1, count_test(&lazy_dependents));

    var cycles_found = graph.cycles();

    try std.testing.expectEqual(0, count_test(&cycles_found));
}

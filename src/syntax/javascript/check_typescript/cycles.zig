const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Scratch = @import("../scratch.zig");
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const TrieType = @import("../trie.zig").TrieType;
const entities = @import("entities.zig");
const globals = @import("globals.zig");
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;
const offset_none = Scratch.offset_none;

const Relation = enum(u32) {
    annotation,
    base,
    constraint,
    definition,
    import,
};

const Vertex = struct {
    cursor: u32 = offset_none,
    edge_first: u32 = offset_none,
    index: u32 = 0,
    low: u32 = 0,
    open: bool align(4) = false,
    parent: u32 = offset_none,
    relation: Relation,
    stacked: u32 = offset_none,
    symbol: u32,
    vertex_next: u32,
};

const Edge = struct {
    edge_next: u32,
    origin: u32,
    target: u32,
};

const Entry = struct {
    vertex: u32,
};

const Kept = struct {
    holds: bool align(4),
    node: u32,
};

const Owner = struct {
    node: u32,
    origin: u32,
    relation: Relation,
};

const KeptOwner = struct {
    held: Owner,
    inner: u32,
    is_owned: bool align(4),
    state: u32,

    fn owner(kept: *const KeptOwner) ?Owner {
        assert(kept.state < climb_state_count);
        assert(kept.is_owned or kept.held.node == 0);

        return if (kept.is_owned) kept.held else null;
    }
};

const Pair = struct {
    conditional: u32,
    sides: [2]u32,
};

const Reference = struct {
    relation: Relation,
    symbol: u32,
};

const Verdict = struct {
    holds: bool,
    steps: u32,
};

const Graph = struct {
    context: *const Context,
    count: u32 = 0,
    entries: TrieType(Entry) = .empty,
    exhausted: bool = false,
    first: u32 = offset_none,
    kept: TrieType(Kept) = .empty,
    owners: TrieType(KeptOwner) = .empty,
    stack: u32 = offset_none,
    table: *const Table,
    tree: *const Tree,

    const Application = struct {
        symbol: u32,
        with_arguments: bool,
    };

    const Entered = struct {
        index: u32,
        parent: u32,
    };

    const Cycle = struct {
        edge: *const Edge,
        vertex: *const Vertex,
    };

    fn vertex_at(graph: *const Graph, offset: u32) *Vertex {
        assert(offset != offset_none);

        const vertex = graph.context.scratch.at(Vertex, offset);

        assert(vertex.low <= vertex.index);

        return vertex;
    }

    fn edge_at(graph: *const Graph, offset: u32) *Edge {
        assert(offset != offset_none);

        const edge = graph.context.scratch.at(Edge, offset);

        assert(edge.origin < graph.context.tokens.len);

        return edge;
    }

    fn vertex_of(graph: *Graph, reference: Reference) ?u32 {
        const scratch = graph.context.scratch;

        assert(reference.symbol < scratch.used);
        assert(!graph.exhausted);

        const hash = hash_of(.{
            .salt = @backingInt(reference.relation),
            .value = reference.symbol,
        });

        var matches = graph.entries.find(scratch, hash);

        for (0..graph.count + 1) |_| {
            const entry = matches.advance(scratch) orelse break;
            const vertex = graph.vertex_at(entry.vertex);
            if (vertex.symbol != reference.symbol) continue;
            if (vertex.relation == reference.relation) return entry.vertex;
        }

        const offset = scratch.create(Vertex, .{
            .relation = reference.relation,
            .symbol = reference.symbol,
            .vertex_next = graph.first,
        }) orelse return graph.exhaust();

        graph.first = offset;
        graph.count += 1;

        _ = graph.entries.insert(scratch, hash, .{ .vertex = offset }) orelse
            return graph.exhaust();

        return offset;
    }

    fn exhaust(graph: *Graph) ?u32 {
        assert(!graph.exhausted);
        assert(graph.context.scratch.used <= graph.context.scratch.bytes.len);

        graph.exhausted = true;

        return null;
    }

    fn connect(graph: *Graph, owner: Owner, target: Reference) void {
        assert(target.symbol < graph.context.scratch.used);
        assert(owner.node < graph.tree.count());
        assert(owner.origin < graph.context.tokens.len);

        if (graph.exhausted) return;

        const symbol = graph.table.symbol_of(owner.node) orelse return;

        if (owner.relation == .annotation) {
            const declaration = graph.table.declaration_of(.{
                .flags = flag.variable,
                .symbol = symbol,
            }) orelse return;

            if (declaration.node != owner.node) return;
        }

        const reference: Reference = .{ .relation = owner.relation, .symbol = symbol };
        const from = graph.vertex_of(reference) orelse return;
        const to = graph.vertex_of(target) orelse return;
        const vertex = graph.vertex_at(from);

        vertex.edge_first = graph.context.scratch.create(Edge, .{
            .edge_next = vertex.edge_first,
            .origin = owner.origin,
            .target = to,
        }) orelse {
            graph.exhausted = true;

            return;
        };
    }

    fn collect(graph: *Graph, node: u32) void {
        const tree = graph.tree;

        assert(node < tree.count());
        assert(!graph.exhausted);

        switch (tree.kind_at(node)) {
            .export_statement => graph.collect_export(node),
            .extends_type_clause => graph.collect_heritage(node),
            .identifier_node => graph.collect_class(node),
            .import_alias => graph.collect_import(node),
            .import_require_clause => graph.collect_require(node),
            .nested_type_identifier, .type_identifier => graph.collect_type(node),
            .type_alias_declaration => graph.collect_alias(node),
            .type_query => graph.collect_query(node),
            else => {},
        }
    }

    fn collect_alias(graph: *Graph, node: u32) void {
        const tree = graph.tree;

        assert(tree.kind_at(node) == .type_alias_declaration);
        assert(!graph.exhausted);

        const body = scan.child_last(tree, node) orelse return;
        const base = graph.base_of(scan.unwrap_type_parens(tree, body)) orelse return;

        graph.connect(
            .{ .node = node, .origin = tree.at(node).token_start, .relation = .base },
            base,
        );
    }

    fn collect_class(graph: *Graph, node: u32) void {
        const table = graph.table;
        const tree = graph.tree;

        assert(tree.kind_at(node) == .identifier_node);
        assert(!graph.exhausted);

        const class = class_extending(tree, node) orelse return;
        const name = nodes.class_name_node(tree, class) orelse return;

        const found = switch (resolve.resolve(table, .{ .meaning = flag.value, .node = node })) {
            .found => |held| held.symbol,
            .none, .refused, .reserved => return,
        };

        const wanted = flag.module | flag.value;
        var symbol = entities.follow(table, .{ .meaning = wanted, .symbol = found }) orelse return;
        var inner = node;

        for (0..tree.count()) |_| {
            if (table.symbol_at(symbol).flags & flag.module == 0) break;

            const parent = tree.parent_of(inner).?;
            if (tree.kind_at(parent) != .member_expression) break;
            if (tree.child_first_of(parent) != inner) break;

            const property = nodes.child_last_of(tree, parent).?;
            const held = names.member_name(graph.context, tree, property) orelse return;
            const member = table.lookup(table.exports_of(symbol), held, wanted) orelse return;

            symbol = entities.follow(table, .{ .meaning = wanted, .symbol = member }) orelse return;
            inner = parent;
        }

        if (table.symbol_at(symbol).flags & flag.class == 0) return;

        graph.connect(
            .{ .node = class, .origin = tree.at(name).token_start, .relation = .base },
            .{ .relation = .base, .symbol = symbol },
        );
    }

    fn collect_export(graph: *Graph, node: u32) void {
        const table = graph.table;
        const tree = graph.tree;

        assert(tree.kind_at(node) == .export_statement);
        assert(!graph.exhausted);

        const block = tree.parent_of(node) orelse return;
        const module = tree.parent_of(block) orelse return;
        if (tree.kind_at(module) != .module) return;
        if (!scan.is_export_assignment(graph.context, tree, node)) return;

        const name = scan.child_last(tree, node) orelse return;
        if (tree.kind_at(name) != .identifier_node) return;

        const body = table.body_of(block) orelse return;
        if (body.owner.kind != .exports) return;

        const found = switch (resolve.resolve(table, .{ .meaning = flag.alias, .node = name })) {
            .found => |held| held.symbol,
            .none, .refused, .reserved => return,
        };

        const from = graph.vertex_of(.{
            .relation = .import,
            .symbol = body.owner.owner,
        }) orelse return;

        const to = graph.vertex_of(.{ .relation = .import, .symbol = found }) orelse return;
        const vertex = graph.vertex_at(from);

        vertex.edge_first = graph.context.scratch.create(Edge, .{
            .edge_next = vertex.edge_first,
            .origin = tree.at(node).token_start,
            .target = to,
        }) orelse {
            graph.exhausted = true;

            return;
        };
    }

    fn collect_heritage(graph: *Graph, clause: u32) void {
        const tree = graph.tree;

        assert(tree.kind_at(clause) == .extends_type_clause);
        assert(!graph.exhausted);

        const node = tree.parent_of(clause) orelse return;
        const name = scan.child_of_kind(tree, node, .type_identifier) orelse return;
        var child = tree.child_first_of(clause);

        for (0..tree.count()) |_| {
            const held = child orelse return;

            child = tree.sibling_next_of(held);

            if (graph.exhausted) return;

            const base = graph.base_of(held) orelse continue;

            graph.connect(
                .{ .node = node, .origin = tree.at(name).token_start, .relation = .base },
                base,
            );
        }
    }

    fn collect_import(graph: *Graph, node: u32) void {
        const table = graph.table;
        const tree = graph.tree;

        assert(tree.kind_at(node) == .import_alias);
        assert(!graph.exhausted);

        const name = tree.child_first_of(node) orelse return;
        const root = tree.sibling_next_of(name) orelse return;
        const wanted = flag.alias | flag.namespace | flag.types | flag.value;
        const owner: Owner = .{
            .node = node,
            .origin = statement_start(tree, node),
            .relation = .import,
        };

        var path = entities.path_start(tree, root);

        var symbol = switch (resolve.resolve(table, .{ .meaning = wanted, .node = path })) {
            .found => |held| held.symbol,
            .none, .refused, .reserved => return,
        };

        for (0..tree.count()) |_| {
            if (table.symbol_at(symbol).flags == flag.alias) {
                graph.connect(owner, .{ .relation = .import, .symbol = symbol });
            }

            if (path == root) return;

            path = tree.parent_of(path).?;

            const property = nodes.child_last_of(tree, path) orelse return;
            const held = names.symbol_name(graph.context, tree, property) orelse return;

            const space = entities.follow(table, .{
                .meaning = flag.namespace,
                .symbol = symbol,
            }) orelse return;

            symbol = table.lookup(table.exports_of(space), held, wanted) orelse return;
        }

        unreachable;
    }

    fn collect_require(graph: *Graph, node: u32) void {
        const table = graph.table;
        const tree = graph.tree;

        assert(tree.kind_at(node) == .import_require_clause);
        assert(!graph.exhausted);

        const path = scan.child_of_kind(tree, node, .string_node) orelse return;
        const name = names.symbol_name(graph.context, tree, path) orelse return;
        const module = table.find(.{ .kind = .modules, .owner = 0 }, name) orelse return;
        const symbol = table.symbol_of(node) orelse return;
        if (table.symbol_at(symbol).flags != flag.alias) return;

        graph.connect(
            .{ .node = node, .origin = statement_start(tree, node), .relation = .import },
            .{ .relation = .import, .symbol = module },
        );
    }

    fn collect_query(graph: *Graph, node: u32) void {
        const table = graph.table;
        const tree = graph.tree;

        assert(tree.kind_at(node) == .type_query);
        assert(!graph.exhausted);

        const path = tree.child_first_of(node) orelse return;
        const root = entities.path_start(tree, path);
        if (tree.kind_at(root) != .identifier_node) return;

        const owner = graph.owner_of(node, false) orelse return;

        const found = switch (resolve.resolve(table, .{ .meaning = flag.value, .node = root })) {
            .found => |held| held.symbol,
            .none, .refused, .reserved => return,
        };

        const declaration = table.declaration_of(.{
            .flags = flag.variable,
            .symbol = found,
        }) orelse return;

        if (annotation_of(tree, declaration.node) == null) return;

        graph.connect(owner, .{ .relation = .annotation, .symbol = found });
    }

    fn collect_type(graph: *Graph, node: u32) void {
        const table = graph.table;
        const tree = graph.tree;

        assert(node < tree.count());
        assert(!graph.exhausted);

        const parent = tree.parent_of(node) orelse return;
        if (tree.kind_at(parent) == .nested_type_identifier) return;

        const first = tree.child_first_of(parent) == node;
        const generic = tree.kind_at(parent) == .generic_type and first;
        const start = if (generic) parent else node;

        if (graph.owner_of(start, false)) |owner| {
            const symbol = entities.find(table, .{
                .meaning = flag.types,
                .root = node,
            }) orelse return;

            if (table.symbol_at(symbol).flags & flag.type_alias != 0) {
                graph.connect(owner, .{ .relation = .definition, .symbol = symbol });
            }
        }

        if (graph.exhausted) return;

        if (graph.owner_of(start, true)) |owner| {
            const symbol = entities.find(table, .{
                .meaning = flag.type_parameter,
                .root = node,
            }) orelse return;

            graph.connect(owner, .{ .relation = .constraint, .symbol = symbol });
        }
    }

    fn names_property(graph: *const Graph, options: struct { property: u32, shape: u32 }) bool {
        const tree = graph.tree;

        assert(tree.kind_at(options.shape) == .object_type);
        assert(tree.kind_at(options.property) == .property_signature);

        var inner = options.shape;

        for (0..tree.count()) |_| {
            const parent = tree.parent_of(inner) orelse return false;
            if (tree.kind_at(parent) != .parenthesized_type) break;

            inner = parent;
        }

        const lookup = tree.parent_of(inner) orelse return false;
        if (tree.kind_at(lookup) != .lookup_type) return false;
        if (tree.child_first_of(lookup) != inner) return false;

        const index = nodes.child_last_of(tree, lookup) orelse return false;
        if (tree.kind_at(index) != .literal_type) return false;

        const literal = tree.child_first_of(index) orelse return false;
        const key = tree.child_first_of(options.property) orelse return false;

        return names.symbols_equal(graph.context, tree, .{ literal, key });
    }

    fn base_of(graph: *const Graph, node: u32) ?Reference {
        const table = graph.table;
        const tree = graph.tree;

        assert(node < tree.count());
        assert(!table.exhausted);

        const name = if (tree.kind_at(node) == .generic_type)
            tree.child_first_of(node) orelse return null
        else
            node;

        switch (tree.kind_at(name)) {
            .nested_type_identifier, .type_identifier => {},
            else => return null,
        }

        const symbol = entities.find(table, .{
            .meaning = flag.types,
            .root = name,
        }) orelse return null;

        const shapes = flag.class | flag.interface | flag.type_alias;
        if (table.symbol_at(symbol).flags & shapes == 0) return null;
        if (!graph.applies(.{ .symbol = symbol, .with_arguments = name != node })) return null;

        return .{ .relation = .base, .symbol = symbol };
    }

    fn applies(graph: *const Graph, application: Application) bool {
        const table = graph.table;
        const tree = graph.tree;

        assert(application.symbol < graph.context.scratch.used);
        assert(!graph.exhausted);

        const shapes = flag.class | flag.interface;

        const held = table.declaration_of(.{
            .flags = shapes,
            .symbol = application.symbol,
        }) orelse return true;

        const parameters = scan.child_of_kind(tree, held.node, .type_parameters) orelse
            return !application.with_arguments;

        if (application.with_arguments) return true;

        const first = tree.child_first_of(parameters) orelse return true;

        return scan.has_child_kind(tree, first, .default_type);
    }

    fn keep(graph: *Graph, kept: Kept) void {
        const scratch = graph.context.scratch;

        assert(kept.node < graph.tree.count());
        assert(!graph.exhausted);

        _ = graph.kept.insert(scratch, hash_of(.{ .salt = 0, .value = kept.node }), kept);
    }

    fn kept_at(graph: *const Graph, node: u32) ?bool {
        const scratch = graph.context.scratch;

        assert(node < graph.tree.count());

        var matches = graph.kept.find(scratch, hash_of(.{ .salt = 0, .value = node }));
        const held = matches.advance(scratch) orelse return null;

        assert(held.node == node);

        return held.holds;
    }

    fn matches_tuples(graph: *Graph, pair: Pair) bool {
        assert(pair.conditional < pair.sides[0]);
        assert(graph.tree.kind_at(pair.conditional) == .conditional_type);

        if (graph.kept_at(pair.conditional)) |held| return held;

        const verdict = tuples_match(graph.tree, pair.sides);

        if (verdict.steps >= steps_kept_min) {
            graph.keep(.{ .holds = verdict.holds, .node = pair.conditional });
        }

        return verdict.holds;
    }

    fn spreads(graph: *Graph, tuple: u32) bool {
        assert(tuple < graph.tree.count());
        assert(graph.tree.kind_at(tuple) == .tuple_type);

        if (graph.kept_at(tuple)) |held| return held;

        const verdict = tuple_spreads(graph.tree, tuple);

        if (verdict.steps >= steps_kept_min) {
            graph.keep(.{ .holds = verdict.holds, .node = tuple });
        }

        return verdict.holds;
    }

    fn owner_of(graph: *Graph, node: u32, constrains: bool) ?Owner {
        assert(node < graph.tree.count());
        assert(!graph.exhausted);

        const start: Climb = .{
            .constrains = constrains,
            .graph = graph,
            .inner = graph.tree.rise_of(node).top,
        };

        var climb = start;
        var steps: u32 = 0;

        const owner = for (0..graph.tree.count()) |_| {
            if (graph.owner_kept(&climb)) |kept| break kept.owner();

            switch (climb.advance() orelse break null) {
                .ascend => steps += 1,
                .owner => |owner| break owner,
                .stop => break null,
            }
        } else unreachable;

        if (steps < steps_kept_min) return owner;

        climb = start;

        for (0..steps) |_| {
            graph.keep_owner(&climb, owner);

            const step = climb.advance().?;

            assert(step == .ascend);
        }

        return owner;
    }

    fn owner_kept(graph: *const Graph, climb: *const Climb) ?*const KeptOwner {
        const scratch = graph.context.scratch;
        const state = climb.state();

        assert(climb.inner < graph.tree.count());
        assert(state < climb_state_count);

        if (graph.owners.root == offset_none) return null;

        var matches = graph.owners.find(scratch, hash_of(.{ .salt = state, .value = climb.inner }));

        for (0..climb_state_count * graph.tree.count()) |_| {
            const kept = matches.advance(scratch) orelse return null;
            if (kept.inner != climb.inner) continue;
            if (kept.state == state) return kept;
        }

        unreachable;
    }

    fn keep_owner(graph: *Graph, climb: *const Climb, owner: ?Owner) void {
        const state = climb.state();

        assert(climb.inner < graph.tree.count());
        assert(state < climb_state_count);

        const hash = hash_of(.{ .salt = state, .value = climb.inner });

        _ = graph.owners.insert(graph.context.scratch, hash, .{
            .held = owner orelse .{ .node = 0, .origin = 0, .relation = .base },
            .inner = climb.inner,
            .is_owned = owner != null,
            .state = state,
        });
    }

    fn search(graph: *Graph) void {
        assert(!graph.exhausted);
        assert(graph.stack == offset_none);

        var root = graph.first;
        var index: u32 = 0;

        for (0..graph.count + 1) |_| {
            if (root == offset_none) return;

            const vertex = graph.vertex_at(root);

            if (vertex.index == 0) {
                index = graph.search_from(.{ .index_start = index, .root = root });
            }

            root = vertex.vertex_next;
        }

        unreachable;
    }

    fn search_from(graph: *Graph, options: struct { index_start: u32, root: u32 }) u32 {
        const steps = graph.context.scratch.used;

        assert(graph.vertex_at(options.root).index == 0);
        assert(options.index_start <= graph.count);

        var index = options.index_start + 1;
        var current = options.root;

        graph.enter(options.root, .{ .index = index, .parent = offset_none });

        for (0..steps) |_| {
            const vertex = graph.vertex_at(current);

            if (vertex.cursor != offset_none) {
                const edge = graph.edge_at(vertex.cursor);
                const target = graph.vertex_at(edge.target);

                vertex.cursor = edge.edge_next;

                if (target.index == 0) {
                    index += 1;
                    graph.enter(edge.target, .{ .index = index, .parent = current });
                    current = edge.target;
                } else if (target.open) {
                    vertex.low = @min(vertex.low, target.index);
                } else {}

                continue;
            }

            if (vertex.low == vertex.index) graph.close(current);

            if (vertex.parent == offset_none) {
                assert(index <= steps);

                return index;
            }

            const parent = graph.vertex_at(vertex.parent);

            if (vertex.open) parent.low = @min(parent.low, vertex.low);

            current = vertex.parent;
        }

        unreachable;
    }

    fn enter(graph: *Graph, offset: u32, entered: Entered) void {
        assert(offset != offset_none);

        const vertex = graph.vertex_at(offset);

        assert(vertex.index == 0);
        assert(entered.index > 0);

        vertex.cursor = vertex.edge_first;
        vertex.index = entered.index;
        vertex.low = entered.index;
        vertex.open = true;
        vertex.parent = entered.parent;
        vertex.stacked = graph.stack;
        graph.stack = offset;
    }

    fn close(graph: *Graph, root: u32) void {
        assert(root != offset_none);

        const low = graph.vertex_at(root).low;

        assert(graph.vertex_at(root).open);
        assert(low == graph.vertex_at(root).index);

        for (0..graph.count) |_| {
            const offset = graph.stack;
            const vertex = graph.vertex_at(offset);

            assert(vertex.open);

            graph.stack = vertex.stacked;
            vertex.low = low;
            vertex.open = false;

            if (offset == root) return;
        }

        unreachable;
    }

    fn report(graph: *const Graph, tree: *Tree, outcome: *Structure) void {
        assert(!graph.exhausted);
        assert(graph.stack == offset_none);

        var offset = graph.first;

        for (0..graph.count + 1) |_| {
            if (offset == offset_none) return;

            const vertex = graph.vertex_at(offset);
            var held = vertex.edge_first;

            for (0..graph.context.scratch.used) |_| {
                if (held == offset_none) break;

                const edge = graph.edge_at(held);

                held = edge.edge_next;

                if (graph.vertex_at(edge.target).low != vertex.low) continue;

                graph.report_edge(tree, outcome, .{ .edge = edge, .vertex = vertex });
            }

            offset = vertex.vertex_next;
        }

        unreachable;
    }

    fn report_edge(graph: *const Graph, tree: *Tree, outcome: *Structure, cycle: Cycle) void {
        const flags = graph.table.symbol_at(cycle.vertex.symbol).flags;

        assert(flags != 0);
        assert(cycle.vertex.index > 0);

        switch (cycle.vertex.relation) {
            .annotation, .constraint, .definition => {},
            .base => if (flags & (flag.class | flag.interface) == 0) return,
            .import => {
                if (flags & flag.alias == 0) return;

                return scan.record_semantic(
                    graph.context,
                    tree,
                    outcome,
                    .invalid_import,
                    cycle.edge.origin,
                );
            },
        }

        scan.record_semantic(graph.context, tree, outcome, .invalid_type, cycle.edge.origin);
    }
};

const Step = union(enum) {
    ascend,
    owner: Owner,
    stop,
};

const Climb = struct {
    constrains: bool,
    expansions: u32 = 0,
    graph: *Graph,
    inner: u32,
    lists: u32 = 0,

    fn advance(climb: *Climb) ?Step {
        const tree = climb.graph.tree;

        assert(climb.inner < tree.count());
        assert(!climb.graph.exhausted);

        const parent = tree.parent_of(climb.inner) orelse return null;
        const result = climb.step(parent);

        if (result == .ascend) climb.inner = tree.rise_of(@min(climb.inner, parent)).top;

        return result;
    }

    fn state(climb: *const Climb) u32 {
        assert(climb.inner < climb.graph.tree.count());

        const result = if (climb.constrains) climb_state_count - 1 else @min(climb.lists, 2);

        assert(result < climb_state_count);

        return result;
    }

    fn step(climb: *Climb, parent: u32) Step {
        const tree = climb.graph.tree;

        assert(parent < climb.inner);
        assert(parent < tree.count());

        return if (climb.constrains) climb.step_constraint(parent) else climb.step_eager(parent);
    }

    fn step_constraint(climb: *const Climb, parent: u32) Step {
        const tree = climb.graph.tree;

        assert(climb.constrains);
        assert(parent < climb.inner);

        const first = tree.child_first_of(parent) == climb.inner;

        return switch (tree.kind_at(parent)) {
            .conditional_type => if (first) .ascend else .stop,
            .constraint,
            .intersection_type,
            .lookup_type,
            .parenthesized_type,
            .template_literal_type,
            .template_type,
            .union_type,
            => .ascend,
            .infer_type, .mapped_type_clause => {
                if (scan.child_at(tree, .{ .node = parent, .target = 1 }) != climb.inner) {
                    return .stop;
                }

                return climb.owned(parent, .constraint);
            },
            .type_parameter => {
                if (tree.kind_at(climb.inner) != .constraint) return .stop;

                return climb.owned(parent, .constraint);
            },
            else => .stop,
        };
    }

    fn step_eager(climb: *Climb, parent: u32) Step {
        const tree = climb.graph.tree;

        assert(!climb.constrains);
        assert(parent < climb.inner);

        const first = tree.child_first_of(parent) == climb.inner;

        switch (tree.kind_at(parent)) {
            .array_type => climb.lists += 1,
            .conditional_type => return climb.step_conditional(parent),
            .generic_type,
            .index_signature,
            .index_type_query,
            .intersection_type,
            .optional_type,
            .parenthesized_type,
            .readonly_type,
            .rest_type,
            .template_literal_type,
            .template_type,
            .union_type,
            => {},
            .lookup_type => {
                if (first) climb.step_lookup();
            },
            .mapped_type_clause => {
                if (scan.child_at(tree, .{ .node = parent, .target = 1 }) != climb.inner) {
                    return .stop;
                }
            },
            .object_type => {
                if (tree.kind_at(climb.inner) != .index_signature) return .stop;
            },
            .tuple_type => if (!climb.graph.spreads(parent)) {
                climb.lists += 1;
            },
            .type_alias_declaration => {
                if (first) return .stop;
                if (climb.lists > 0) return .stop;

                return climb.owned(parent, .definition);
            },
            .type_annotation => return climb.step_annotation(parent),
            .type_arguments => return climb.step_arguments(parent),
            else => return .stop,
        }

        return .ascend;
    }

    fn lists_directly(climb: *const Climb) bool {
        const tree = climb.graph.tree;
        const held = scan.unwrap_type_parens(tree, climb.inner);

        assert(climb.inner < tree.count());
        assert(held < tree.count());

        return switch (tree.kind_at(held)) {
            .array_type, .tuple_type => true,
            else => false,
        };
    }

    fn owned(climb: *const Climb, node: u32, relation: Relation) Step {
        const tree = climb.graph.tree;

        assert(node < climb.inner);
        assert(node < tree.count());

        const origin = switch (relation) {
            .annotation => tree.at(node).token_start,
            .base, .import => unreachable,
            .constraint => blk: {
                const bound = if (tree.kind_at(climb.inner) == .constraint)
                    tree.child_first_of(climb.inner).?
                else
                    climb.inner;

                break :blk tree.at(bound).token_start;
            },
            .definition => tree.at(tree.child_first_of(node).?).token_start,
        };

        return .{ .owner = .{ .node = node, .origin = origin, .relation = relation } };
    }

    fn step_annotation(climb: *Climb, annotation: u32) Step {
        const graph = climb.graph;
        const tree = graph.tree;

        assert(tree.kind_at(annotation) == .type_annotation);
        assert(annotation < climb.inner);

        const holder = tree.parent_of(annotation) orelse return .stop;

        switch (tree.kind_at(holder)) {
            .optional_parameter, .required_parameter => {
                const list = tree.parent_of(holder) orelse return .stop;

                if (tree.kind_at(list) == .tuple_type) {
                    climb.inner = holder;

                    return .ascend;
                }
            },
            .property_signature => {
                const shape = tree.parent_of(holder) orelse return .stop;
                if (tree.kind_at(shape) != .object_type) return .stop;
                if (!graph.names_property(.{ .property = holder, .shape = shape })) return .stop;

                climb.inner = shape;

                return .ascend;
            },
            .variable_declarator => {},
            else => return .stop,
        }

        if (annotation_of(tree, holder) != annotation) return .stop;

        return climb.owned(holder, .annotation);
    }

    fn expands(climb: *Climb, options: struct { arguments: u32, name: u32 }) bool {
        assert(options.arguments < climb.inner);
        assert(options.name < options.arguments);

        const graph = climb.graph;
        if (graph.kept_at(options.arguments)) |held| return held;

        const expanded = names_an_alias(graph, options.name);

        climb.expansions += 1;

        if (climb.expansions >= expansions_kept_min) {
            graph.keep(.{ .holds = expanded, .node = options.arguments });
        }

        return expanded;
    }

    fn step_arguments(climb: *Climb, arguments: u32) Step {
        const tree = climb.graph.tree;

        assert(tree.kind_at(arguments) == .type_arguments);
        assert(arguments < climb.inner);

        const generic = tree.parent_of(arguments) orelse return .stop;
        if (tree.kind_at(generic) != .generic_type) return .stop;

        const name = tree.child_first_of(generic).?;

        switch (tree.kind_at(name)) {
            .nested_type_identifier, .type_identifier => {},
            else => return .stop,
        }

        if (!climb.expands(.{ .arguments = arguments, .name = name })) climb.lists += 1;

        return .ascend;
    }

    fn step_lookup(climb: *Climb) void {
        assert(climb.inner < climb.graph.tree.count());
        assert(!climb.graph.exhausted);

        if (climb.lists != 1) return;
        if (climb.lists_directly()) climb.lists = 0;
    }

    fn step_conditional(climb: *Climb, conditional: u32) Step {
        const graph = climb.graph;
        const tree = graph.tree;

        assert(tree.kind_at(conditional) == .conditional_type);
        assert(conditional < climb.inner);

        const checked = scan.child_at(tree, .{
            .node = conditional,
            .target = 0,
        }) orelse return .stop;

        const extended = scan.child_at(tree, .{
            .node = conditional,
            .target = 1,
        }) orelse return .stop;

        const compared = climb.inner == checked or climb.inner == extended;

        if (compared) {
            if (climb.lists == 1) {
                const pair: Pair = .{
                    .conditional = conditional,
                    .sides = .{ checked, extended },
                };

                if (graph.matches_tuples(pair)) climb.lists = 0;
            }

            return .ascend;
        }

        if (scan.child_at(tree, .{ .node = conditional, .target = 2 }) != climb.inner) return .stop;
        if (tree.kind_at(checked) != .literal_type) return .stop;
        if (tree.kind_at(extended) != .literal_type) return .stop;

        const first = graph.context.node_text(tree, checked);
        const second = graph.context.node_text(tree, extended);

        return if (std.mem.eql(u8, first, second)) .ascend else .stop;
    }
};

comptime {
    for (relating_kinds) |kind| assert(kind.is_boundary());
    for (wrapping_kinds) |kind| assert(!kind.is_boundary());
}

const climb_state_count: u32 = 4;
const expansions_kept_min: u32 = 2;
const steps_kept_min: u32 = 8;

const relating_kinds = [_]Kind{
    .array_type,
    .conditional_type,
    .constraint,
    .extends_clause,
    .generic_type,
    .index_signature,
    .index_type_query,
    .infer_type,
    .lookup_type,
    .mapped_type_clause,
    .object_type,
    .optional_type,
    .readonly_type,
    .rest_type,
    .tuple_type,
    .type_alias_declaration,
    .type_annotation,
    .type_arguments,
    .type_parameter,
};

const wrapping_kinds = [_]Kind{
    .arguments,
    .as_expression,
    .call_expression,
    .instantiation_expression,
    .member_expression,
    .non_null_expression,
    .parenthesized_expression,
    .satisfies_expression,
    .type_assertion,
};

fn hash_of(options: struct { salt: u32, value: u32 }) u32 {
    const mixed = options.value *% 0x9e37_79b1 +% options.salt;

    return mixed ^ mixed >> 15;
}

fn names_an_alias(graph: *const Graph, name: u32) bool {
    const table = graph.table;
    const tree = graph.tree;

    assert(name < tree.count());
    assert(!table.exhausted);

    if (entities.find(table, .{ .meaning = flag.types, .root = name })) |symbol| {
        return table.symbol_at(symbol).flags & flag.type_alias != 0;
    }

    if (tree.kind_at(name) != .type_identifier) return false;
    if (!globals.is_type_alias(graph.context.node_text(tree, name))) return false;
    return resolve.resolve(table, .{ .meaning = flag.alias | flag.types, .node = name }) == .none;
}

fn tuples_match(tree: *const Tree, sides: [2]u32) Verdict {
    assert(sides[0] < sides[1]);
    assert(sides[1] < tree.count());

    var children: [2]?u32 = @splat(null);

    for (sides, &children) |side, *child| {
        if (tree.kind_at(side) != .tuple_type) return .{ .holds = false, .steps = 0 };

        child.* = tree.child_first_of(side);
    }

    for (0..tree.count()) |position| {
        const steps: u32 = @intCast(position);
        const first = children[0] orelse return .{ .holds = children[1] == null, .steps = steps };
        const second = children[1] orelse return .{ .holds = false, .steps = steps };

        for (&children, [2]u32{ first, second }) |*child, held| {
            switch (tree.kind_at(held)) {
                .optional_parameter,
                .optional_type,
                .required_parameter,
                .rest_type,
                => return .{ .holds = false, .steps = steps },
                else => child.* = tree.sibling_next_of(held),
            }
        }
    }

    unreachable;
}

fn tuple_spreads(tree: *const Tree, tuple: u32) Verdict {
    assert(tuple < tree.count());
    assert(tree.kind_at(tuple) == .tuple_type);

    var child = tree.child_first_of(tuple);

    for (0..tree.count()) |position| {
        const steps: u32 = @intCast(position);
        const element = child orelse return .{ .holds = false, .steps = steps };

        child = tree.sibling_next_of(element);

        if (tree.kind_at(element) != .rest_type) continue;

        const inner = tree.child_first_of(element) orelse continue;
        if (tree.kind_at(inner) != .array_type) return .{ .holds = true, .steps = steps };
    }

    unreachable;
}

fn annotation_of(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    const pattern = switch (tree.kind_at(node)) {
        .optional_parameter,
        .required_parameter,
        => nodes.parameter_pattern_node(tree, node) orelse return null,
        .variable_declarator => tree.child_first_of(node) orelse return null,
        else => return null,
    };

    const name = if (tree.kind_at(pattern) == .rest_pattern)
        tree.child_first_of(pattern) orelse return null
    else
        pattern;

    if (tree.kind_at(name) != .identifier_node) return null;

    return scan.child_of_kind(tree, node, .type_annotation);
}

fn class_extending(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());

    const clause = tree.parent_of(tree.rise_of(node).top) orelse return null;
    if (tree.kind_at(clause) != .extends_clause) return null;

    var inner = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return null;
        const first = tree.child_first_of(parent) == inner;

        switch (tree.kind_at(parent)) {
            .arguments,
            .call_expression,
            .non_null_expression,
            .parenthesized_expression,
            => {},
            .as_expression,
            .instantiation_expression,
            .member_expression,
            .satisfies_expression,
            => if (!first) return null,
            .extends_clause => {
                if (!first) return null;

                return tree.parent_of(tree.parent_of(parent) orelse return null);
            },
            .type_assertion => if (first) return null,
            else => return null,
        }

        inner = parent;
    }

    unreachable;
}

fn statement_start(tree: *const Tree, node: u32) u32 {
    assert(node < tree.count());

    var held = node;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(held) orelse break;

        switch (tree.kind_at(parent)) {
            .ambient_declaration, .export_statement, .import_statement => held = parent,
            else => break,
        }
    }

    return tree.at(held).token_start;
}

pub fn check(table: *const Table, tree: *Tree, outcome: *Structure) void {
    const scratch = table.context.scratch;
    const used = scratch.used;

    assert(table.context.dialect.typed());
    assert(tree.count() > 0);

    if (table.exhausted) return;

    var graph: Graph = .{ .context = table.context, .table = table, .tree = tree };

    defer scratch.release(used);

    for (0..tree.count()) |position| {
        if (graph.exhausted) return;

        graph.collect(@intCast(position));
    }

    if (graph.exhausted) return;

    graph.search();
    graph.report(tree, outcome);
}

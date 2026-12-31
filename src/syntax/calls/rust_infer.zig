const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Block = rust_member.Block;
const Calls = @import("../calls.zig").Calls;
const Fragments = rust_fragment.Fragments;
const Front = @import("../front.zig").Front;
const Goal = rust_builtin.Goal;
const Job = rust_lower.Job;
const Kind = @import("../rust.zig").Kind;
const Member = rust_member.Member;
const Obligation = rust_solve.Obligation;
const Pair = rust_type.Pair;
const Predicate = rust_predicate.Predicate;
const Projection = rust_lower.Projection;
const Rebound = @import("rust_rebound.zig").Rebound;
const Region = rust_fragment.Region;
const RustView = @import("../rust.zig").View;
const Scope = rust_lower.Scope;
const Type = rust_type.Type;
const Types = rust_type.Types;
const View = @import("../view.zig").View;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const rust = @import("rust.zig");
const rust_builtin = @import("rust_builtin.zig");
const rust_fragment = @import("rust_fragment.zig");
const rust_library = @import("rust_library.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_predicate = @import("rust_predicate.zig");
const rust_select = @import("rust_select.zig");
const rust_solve = @import("rust_solve.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");
const rust_value = @import("rust_value.zig");
const rust_walk = @import("rust_walk.zig");
pub const Imported = std.bit_set.IntegerBitSet(rust_library.traits.len);

pub const Inference = struct {
    depth: u32 = 0,
    front: *const Front,
    implemented: u32 = 0,
    output: Type = .unknown,
    phase: Phase = .patient,
    root: u32 = 0,
    storage: *Storage,
    tree: Tree,
    view: RustView,
    work: u32 = 0,

    const Tree = @FieldType(RustView, "tree");

    pub fn of(storage: *Storage, front: *const Front) ?Inference {
        assert(front.language == .rust);
        assert(storage.slots.capacity() > 0);

        const view = storage.fragments.view(front) orelse return null;
        if (view.tree.count() > storage.slots.capacity()) return null;
        return .{ .front = front, .storage = storage, .tree = view.tree, .view = view };
    }

    pub fn assign(inference: *Inference, node: u32, held: Type) void {
        assert(node < inference.tree.count());
        assert(@backingInt(held) < inference.types().terms.count());

        const slot = inference.slot_at(node);

        if (slot.held == .unknown) {
            slot.held = if (held == .unknown) .hidden else held;
            return;
        }

        const mark_before = inference.mark();
        const pair: Pair = .{ .from = slot.held, .to = held };
        if (!rust_unify.unify(inference, pair)) inference.rewind(&mark_before);
    }

    pub fn bind(inference: *Inference, pair: Pair) void {
        assert(inference.holds(pair.from));
        assert(inference.holds(pair.to));

        const held = inference.types();
        const from = held.resolve(pair.from);
        const to = held.resolve(pair.to);

        if (from == to) return;
        if (from == .unknown) return;
        if (held.at(from).kind == .variable) held.link(.{ .from = from, .to = to });
    }

    pub fn demand(inference: *Inference, obligation: Obligation) void {
        assert(obligation.node > 0);
        assert(obligation.node < inference.tree.count());

        if (rust_solve.is_solved(inference, &obligation)) return;

        inference.obligation_push(obligation);
    }

    pub fn expect(inference: *Inference, node: u32, held: Type) void {
        assert(node < inference.tree.count());
        assert(@backingInt(held) < inference.types().terms.count());

        const slot = inference.slot_at(node);

        slot.expected = if (held == .unknown) .hidden else held;
    }

    pub fn expected_at(inference: *Inference, node: u32) ?Type {
        assert(node < inference.tree.count());

        const held = inference.slot_at(node).expected;

        if (held == .unknown) return null;
        return inference.types().resolve(held);
    }

    pub fn fresh(inference: *Inference) Type {
        assert(inference.types().terms.count() > 0);
        assert(inference.tree.count() > 0);

        return inference.types().make(&.{ .kind = .variable }, &.{});
    }

    pub fn held_at(inference: *Inference, node: u32) Type {
        assert(node < inference.tree.count());

        const slot = inference.slot_at(node);

        if (slot.held == .unknown) slot.held = inference.fresh();
        if (slot.held == .unknown) return .unknown;
        return inference.types().resolve(slot.held);
    }

    pub fn holds(inference: *const Inference, held: Type) bool {
        assert(inference.root < inference.tree.count());
        assert(inference.storage.slots.count() <= inference.tree.count());

        return inference.storage.types.holds(held);
    }

    pub fn mark(inference: *const Inference) Mark {
        const storage = inference.storage;

        assert(storage.scopes.count() > 0);
        assert(storage.jobs.empty());

        return .{
            .projection_count = storage.projections.count(),
            .scope_count = storage.scopes.count(),
            .types = storage.types.mark(),
        };
    }

    pub fn obligation_push(inference: *Inference, obligation: Obligation) void {
        const obligations = &inference.storage.obligations;

        assert(obligation.node > 0);
        assert(obligations.count() <= obligations.capacity());

        if (obligations.full()) {
            inference.types().truncated = true;
            return;
        }

        obligations.push(obligation);
    }

    pub fn project(
        inference: *Inference,
        projection: Projection,
        node: u32,
        parts: []const Type,
    ) Type {
        const queue = &inference.storage.projections;

        assert(inference.depth <= depth_max);
        assert(parts.len > 0);
        assert(node < inference.tree.count());

        if (inference.depth == depth_max) return .unknown;

        if (queue.full()) {
            inference.types().truncated = true;
            return .unknown;
        }

        const held = inference.types().make(
            &.{ .datum = @backingInt(projection), .kind = .projection, .node = node },
            parts,
        );

        if (held != .unknown) queue.push(.{ .depth = inference.depth, .held = held });

        return held;
    }

    pub fn record(inference: *Inference, node: u32, target: Target) void {
        assert(node > inference.root);
        assert(target.function < inference.tree.count());

        const slot = inference.slot_at(inference.call_of(node) orelse node);

        slot.function = target.function;
        slot.is_guess = target.is_guess;
        slot.is_outside = target.function == 0 and !target.is_guess;
    }

    pub fn rewind(inference: *Inference, held: *const Mark) void {
        const storage = inference.storage;

        assert(held.projection_count <= storage.projections.count());
        assert(held.scope_count <= storage.scopes.count());

        storage.projections.truncate(held.projection_count);
        storage.scopes.truncate(held.scope_count);
        storage.types.rewind(&held.types);
    }

    pub fn slot_at(inference: *Inference, node: u32) *Slot {
        assert(node < inference.storage.slots.count());
        assert(inference.storage.slots.count() <= inference.storage.slots.capacity());

        return &inference.storage.slots.slice()[node];
    }

    pub fn types(inference: *const Inference) *Types {
        const held = &inference.storage.types;

        assert(held.terms.count() > @backingInt(Type.hidden));
        assert(held.terms.count() <= held.terms.capacity());

        return held;
    }

    pub fn view_at(inference: *const Inference, node: u32) RustView {
        assert(node < inference.tree.count());

        const view = inference.view.at(node);

        assert(view.index() == node);

        return view;
    }

    fn call_of(inference: *Inference, node: u32) ?u32 {
        assert(node > inference.root);
        assert(node < inference.tree.count());

        if (inference.view_at(node).kind() == .expr_method_call) return node;

        var held = node;

        for (0..frame_depth_max) |_| {
            const above = inference.tree.parent_of(held) orelse return null;

            switch (inference.tree.kind_at(above)) {
                .expr_call => return if (inference.slot_at(held).is_head) above else null,
                .expr_group, .expr_paren => held = above,
                else => return null,
            }
        }

        return null;
    }
};

pub const Mark = struct {
    projection_count: u32,
    scope_count: u32,
    types: rust_type.Mark,
};

pub const Open = struct {
    call: u32,
    fallback: ?u32 = null,
    root: u32 = 0,

    fn before(_: void, left: Open, right: Open) bool {
        assert(left.call > 0);
        assert(right.call > 0);

        if (left.root != right.root) return left.root < right.root;
        return left.call < right.call;
    }
};

pub const Pending = struct {
    depth: u32,
    held: Type,
};

pub const Phase = enum {
    patient,
    sole,
    forced,
};

pub const Slot = struct {
    expected: Type = .unknown,
    function: u32 = 0,
    held: Type = .unknown,
    is_guess: bool = false,
    is_head: bool = false,
    is_outside: bool = false,
};

pub const Storage = struct {
    blocks: ArrayType(Block),
    fragments: Fragments,
    goals: ArrayType(Goal),
    has_globs: bool = false,
    has_macros: bool = false,
    identities: [rust_library.traits.len]u32,
    is_indexed: bool = false,
    is_partial: bool = false,
    is_rebound: ?bool = null,
    is_renamed: bool = false,
    jobs: ArrayType(Job),
    members: ArrayType(Member),
    obligations: ArrayType(Obligation),
    open: ArrayType(Open),
    predicates: ArrayType(Predicate),
    projections: ArrayType(Pending),
    rebound: Rebound,
    renamed: ArrayType(u32),
    scopes: ArrayType(Scope),
    slots: ArrayType(Slot),
    traits: Imported,
    types: Types,

    pub fn init(gpa: std.mem.Allocator, capacity: Calls.Capacity) std.mem.Allocator.Error!Storage {
        assert(capacity.function_count_max > 0);
        assert(capacity.node_count_max > 0);

        const functions = capacity.function_count_max;
        const terms = @max(256, @min(terms_max, capacity.node_count_max * 2));
        var blocks: ArrayType(Block) = try .init(gpa, functions);
        errdefer blocks.deinit(gpa);

        var fragments: Fragments = try .init(gpa, capacity);
        errdefer fragments.deinit(gpa);

        var goals: ArrayType(Goal) = try .init(gpa, rust_select.goals_max);
        errdefer goals.deinit(gpa);

        var jobs: ArrayType(Job) = try .init(gpa, rust_lower.jobs_max);
        errdefer jobs.deinit(gpa);

        var members: ArrayType(Member) = try .init(gpa, functions * members_per_function);
        errdefer members.deinit(gpa);

        var obligations: ArrayType(Obligation) = try .init(gpa, terms);
        errdefer obligations.deinit(gpa);

        var open: ArrayType(Open) = try .init(gpa, functions * members_per_function);
        errdefer open.deinit(gpa);

        var predicates: ArrayType(Predicate) = try .init(gpa, rust_predicate.predicates_max);
        errdefer predicates.deinit(gpa);

        var projections: ArrayType(Pending) = try .init(gpa, terms);
        errdefer projections.deinit(gpa);

        var rebound: Rebound = try .init(gpa);
        errdefer rebound.deinit(gpa);

        var renamed: ArrayType(u32) = try .init(gpa, functions);
        errdefer renamed.deinit(gpa);

        var scopes: ArrayType(Scope) = try .init(gpa, terms);
        errdefer scopes.deinit(gpa);

        var slots: ArrayType(Slot) = try .init(gpa, capacity.node_count_max);
        errdefer slots.deinit(gpa);

        const types: Types = try .init(gpa, terms);

        assert(types.terms.capacity() == terms);

        return .{
            .blocks = blocks,
            .fragments = fragments,
            .goals = goals,
            .identities = @splat(0),
            .jobs = jobs,
            .members = members,
            .obligations = obligations,
            .open = open,
            .predicates = predicates,
            .projections = projections,
            .rebound = rebound,
            .renamed = renamed,
            .scopes = scopes,
            .slots = slots,
            .traits = .empty,
            .types = types,
        };
    }

    pub fn deinit(storage: *Storage, gpa: std.mem.Allocator) void {
        assert(storage.slots.capacity() > 0);
        assert(storage.types.terms.capacity() > 0);

        storage.types.deinit(gpa);
        storage.slots.deinit(gpa);
        storage.scopes.deinit(gpa);
        storage.renamed.deinit(gpa);
        storage.rebound.deinit(gpa);
        storage.projections.deinit(gpa);
        storage.predicates.deinit(gpa);
        storage.open.deinit(gpa);
        storage.obligations.deinit(gpa);
        storage.members.deinit(gpa);
        storage.jobs.deinit(gpa);
        storage.goals.deinit(gpa);
        storage.fragments.deinit(gpa);
        storage.blocks.deinit(gpa);
        storage.* = undefined;
    }

    pub fn clear(storage: *Storage) void {
        storage.blocks.clear();
        storage.fragments.clear();
        storage.has_globs = false;
        storage.has_macros = false;
        storage.is_indexed = false;
        storage.is_partial = false;
        storage.is_rebound = null;
        storage.is_renamed = false;
        storage.members.clear();
        storage.open.clear();
        storage.rebound.clear();
        storage.renamed.clear();
        storage.slots.clear();
        storage.traits = .empty;

        assert(storage.blocks.empty());
        assert(storage.open.empty());
    }

    pub fn names(storage: *Storage, front: *const Front, name: u32) bool {
        assert(front.language == .rust);
        assert(name > 0);

        if (!storage.is_renamed) renamed_collect(storage, front);

        const held = storage.renamed.const_slice();

        return std.sort.binarySearch(u32, held, name, hash_order) != null;
    }

    fn open_push(storage: *Storage, open: *const Open) bool {
        assert(open.call > 0);
        assert(open.root > 0);
        assert(open.fallback == null or open.fallback.? < storage.blocks.capacity());

        if (storage.open.full()) return false;

        storage.open.push(open.*);

        return true;
    }

    pub fn reset(storage: *Storage) void {
        storage.goals.clear();
        storage.jobs.clear();
        storage.obligations.clear();
        storage.predicates.clear();
        storage.projections.clear();
        storage.rebound.is_met = false;
        storage.scopes.clear();
        storage.types.clear();
        storage.scopes.push(.{ .node = 0, .outer = 0 });

        assert(storage.scopes.count() == 1);
        assert(storage.obligations.empty());
    }
};

pub const Target = struct {
    function: u32 = 0,
    is_guess: bool = false,
};

pub const work_per_node: u32 = 8;
const depth_max: u32 = 16;
const members_per_function: u32 = 4;
const terms_max: u32 = 1 << 17;
const work_base: u32 = 4096;

pub fn edges_collect(calls: *Calls, front: *const Front) void {
    const storage = &calls.rust.inferred;

    assert(front.language == .rust);
    assert(!storage.is_indexed);

    if (front.node_count() == 0) return;

    storage.fragments.collect(front);

    const view = storage.fragments.view(front) orelse return;
    if (!storage.fragments.regions.empty()) calls.enclosures.extend(RustView, &view);

    fragments_push(calls, front);
    solve(storage, front);

    for (storage.open.const_slice()) |held| {
        const node: View = .{ .rust = view.at(held.call) };
        const origin: View = .{ .rust = view.at(storage.fragments.origin_at(front, held.call)) };
        const row = row_of(calls, front, &held) orelse continue;

        calls.edges_push(origin, node.span(), row) catch |err| switch (err) {
            error.Truncated => {
                calls.truncated.edges = true;
                return;
            },
        };
    }
}

pub fn is_deferred(calls: *Calls, front: *const Front, call: u32, target: ?u32) bool {
    if (target) |row| assert(row < calls.functions().len);
    assert(front.language == .rust);
    assert(call < front.node_count());

    const is_known = target == null and is_bound(calls, front, call);
    if (is_known) return false;

    const view = front.view(call) orelse return false;
    const root = root_of(view.rust) orelse return false;
    return calls.rust.inferred.open_push(&.{ .call = call, .fallback = target, .root = root });
}

pub fn renamed_push(calls: *Calls, front: *const Front, call: u32, name: []const u8) void {
    assert(call < front.node_count());
    assert(front.language == .rust);
    assert(name.len > 0);

    const storage = &calls.rust.inferred;
    const view = (front.view(call) orelse return).rust;

    const is_named = storage.names(front, rust_name.hash_of(name, false)) or
        rust_value.called_by(storage, front, view) != null;

    if (!is_named) return;
    if (is_bound(calls, front, call)) return;

    const root = root_of(view) orelse return;

    _ = storage.open_push(&.{ .call = call, .root = root });
}

fn bound_row_of(calls: *const Calls, front: *const Front, call: RustView) ?u32 {
    assert(front.language == .rust);
    assert(call.index() >= front.node_count());

    if (call.kind() != .expr_call) return null;

    const callee = rust_walk.operand_of(call) orelse return null;
    if (callee.kind() != .expr_path) return null;

    var children = callee.children();
    const path = children.next() orelse return null;
    if (path.kind() != .path) return null;

    const binding = rust_name.binding_of(front, path) orelse return null;
    return calls.row_of_binding(binding);
}

fn fragments_push(calls: *Calls, front: *const Front) void {
    const storage = &calls.rust.inferred;

    assert(front.language == .rust);
    assert(!storage.is_indexed);

    for (storage.fragments.regions.const_slice()) |*region| {
        region_push(calls, front, region) catch |err| switch (err) {
            error.Truncated => {
                calls.truncated.edges = true;
                return;
            },
        };
    }
}

fn hash_order(wanted: u32, held: u32) std.math.Order {
    comptime assert(@bitSizeOf(u32) == 32);

    return std.math.order(wanted, held);
}

fn implemented_around(inference: *const Inference) u32 {
    assert(inference.root > 0);
    assert(inference.storage.is_indexed);

    const above = rust_member.block_around(inference, inference.root) orelse return 0;
    if (above.kind() != .item_impl) return 0;
    return rust_member.trait_of_block(inference, above) orelse 0;
}

fn is_bound(calls: *const Calls, front: *const Front, call: u32) bool {
    assert(front.language == .rust);
    assert(call < front.node_count());

    const held = (front.view(call) orelse return false).as_call() orelse return false;
    const position = held.name_token() orelse return false;
    const bindings = front.bindings();
    const name = front.tokens()[position].span();
    const written = bindings.reference_declared_named(name) orelse return false;
    const binding = bindings.reference_at(written).declared() orelse return false;

    return calls.row_of_binding(binding) != null;
}

fn region_push(
    calls: *Calls,
    front: *const Front,
    region: *const Region,
) error{Truncated}!void {
    const storage = &calls.rust.inferred;

    assert(region.origin < front.node_count());
    assert(region.start < region.end);

    const view = storage.fragments.view(front) orelse return;
    const origin: View = .{ .rust = view.at(region.origin) };
    const root = root_of(origin.rust);

    for (region.start..region.end) |index| {
        const held = view.at(@intCast(index));

        switch (held.kind()) {
            .expr_call, .expr_method_call => {},
            else => continue,
        }

        if (bound_row_of(calls, front, held)) |row| {
            const node: View = .{ .rust = held };

            try calls.edges_push(origin, node.span(), row);

            continue;
        }

        const call = held.as_call() orelse continue;
        const position = call.name_token() orelse continue;
        const name = held.tokens[position].text(front.source);

        const is_named = calls.function_of(name) != null or
            storage.names(front, rust_name.hash_of(name, false)) or
            rust_value.called_by(storage, front, held) != null;
        const is_open = is_named and root != null;

        if (is_open) _ = storage.open_push(&.{ .call = @intCast(index), .root = root.? });
    }
}

fn renamed_collect(storage: *Storage, front: *const Front) void {
    assert(front.language == .rust);
    assert(!storage.is_renamed);

    storage.is_renamed = true;

    for (front.nodes_of(.import)) |node| {
        const view = (front.view(node) orelse continue).rust;
        if (view.kind() != .use_rename) continue;
        if (storage.renamed.full()) break;

        var names = view.children_of(.ident);

        for ([_]bool{ true, false }) |is_source| {
            const text = (names.next() orelse break).text(front.source);
            const is_over = text.len == 0 or storage.renamed.full();
            if (is_over) break;

            storage.renamed.push(rust_name.hash_of(text, is_source));
        }
    }

    std.sort.pdq(u32, storage.renamed.slice(), {}, std.sort.asc(u32));
}

fn root_of(call: RustView) ?u32 {
    comptime assert(Kind.impl_item_fn.is_boundary());
    comptime assert(Kind.item_fn.is_boundary());
    comptime assert(Kind.trait_item_fn.is_boundary());

    assert(call.index() > 0);
    assert(call.index() < call.tree.count());

    var current = call;

    for (0..frame_depth_max) |_| {
        switch (current.kind()) {
            .impl_item_fn, .item_fn, .trait_item_fn => return current.index(),
            else => {},
        }

        current = current.at(current.tree.rise_of(current.index()).top).parent() orelse
            return null;
    }

    return null;
}

fn row_of(calls: *const Calls, front: *const Front, open: *const Open) ?u32 {
    const slots = &calls.rust.inferred.slots;

    assert(front.language == .rust);
    assert(open.call > 0);

    if (slots.empty()) return open.fallback;

    const slot = slots.get(open.call);
    if (slot.is_outside) return null;
    if (slot.function == 0) return open.fallback;

    const row = calls.row_of_node(slot.function) orelse return open.fallback;
    if (!slot.is_guess) return row;

    const view = calls.rust.inferred.fragments.view(front) orelse return open.fallback;
    const node: View = .{ .rust = view.at(open.call) };
    const call = node.as_call() orelse return open.fallback;
    const is_delegated = rust.is_delegated(calls, front, call, row);

    return if (is_delegated) open.fallback else row;
}

fn solve(storage: *Storage, front: *const Front) void {
    assert(front.language == .rust);
    assert(!storage.is_indexed);

    if (storage.open.empty()) return;

    var inference = Inference.of(storage, front) orelse return;

    std.sort.pdq(Open, storage.open.slice(), {}, Open.before);
    storage.slots.clear();

    for (0..inference.tree.count()) |_| storage.slots.push(.{ .function = 0 });

    storage.reset();
    rust_member.index_build(&inference);

    if (storage.is_partial) return;

    var root: u32 = 0;

    for (storage.open.const_slice(), 0..) |held, first| {
        if (held.root == root) continue;

        assert(held.root > root);

        root = held.root;

        storage.reset();

        const count = rust_lower.subtree_end(&inference, root) - root;

        inference.output = .unknown;
        inference.phase = .patient;
        inference.root = root;
        inference.implemented = implemented_around(&inference);
        inference.work = work_base + count * work_per_node;

        rust_walk.function_walk(&inference);
        rust_solve.settle_all(&inference);

        const is_exceeded = inference.types().truncated or inference.work == 0;

        for (storage.open.const_slice()[first..]) |*open| {
            if (open.root != root) break;

            const slot = inference.slot_at(open.call);

            if (is_exceeded) {
                slot.function = 0;
                slot.is_outside = false;
            } else {
                rust_value.take(&inference, open.call);
            }

            if (!storage.rebound.is_met) continue;

            slot.is_outside = slot.function == 0;
        }
    }
}

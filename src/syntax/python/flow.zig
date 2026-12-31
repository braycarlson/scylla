const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Kind = @import("kind.zig").Kind;
const Semantic = @import("semantic.zig").Semantic;
const Tree = @import("../tree.zig").TreeType(Kind);
const View = @import("ast.zig").View;
const assignment_collect = @import("flow_assign.zig").collect;
const none = @import("../semantic.zig").none;
const sort = @import("../../stdx.zig").sort;
const walk = @import("flow_walk.zig").walk;

pub const Assignment = struct {
    is_direct: bool,
    target: u32,
    value: u32,
};

pub const Flow = struct {
    arrivals: ArrayType(Arrival),
    assignments: ArrayType(Assignment),
    changes: ArrayType(Change),
    frames: ArrayType(Frame),
    is_truncated: bool,
    loads: ArrayType(Load),
    observations: ArrayType(Observation),
    phis: ArrayType(Phi),
    reads: ArrayType(Value),
    sites: ArrayType(Site),
    tasks: ArrayType(Task),
    variables: ArrayType(Variable),
    variables_of: ArrayType(u32),

    pub fn init(
        flow: *Flow,
        gpa: std.mem.Allocator,
        limits: Limits,
    ) std.mem.Allocator.Error!void {
        assert(limits.binding_count_max > 0);

        const site_count_max = limits.binding_count_max + limits.reference_count_max;
        const step_count_max = limits.binding_count_max *| steps_per_binding;

        assert(limits.reference_count_max > 0);

        flow.arrivals = try .init(gpa, step_count_max);
        errdefer flow.arrivals.deinit(gpa);

        flow.assignments = try .init(gpa, site_count_max);
        errdefer flow.assignments.deinit(gpa);

        flow.changes = try .init(gpa, step_count_max);
        errdefer flow.changes.deinit(gpa);

        flow.frames = try .init(gpa, frame_count_max);
        errdefer flow.frames.deinit(gpa);

        flow.loads = try .init(gpa, limits.reference_count_max);
        errdefer flow.loads.deinit(gpa);

        flow.observations = try .init(gpa, step_count_max);
        errdefer flow.observations.deinit(gpa);

        flow.phis = try .init(gpa, step_count_max);
        errdefer flow.phis.deinit(gpa);

        flow.reads = try .init(gpa, limits.reference_count_max);
        errdefer flow.reads.deinit(gpa);

        flow.sites = try .init(gpa, site_count_max);
        errdefer flow.sites.deinit(gpa);

        flow.tasks = try .init(gpa, task_count_max);
        errdefer flow.tasks.deinit(gpa);

        flow.variables = try .init(gpa, limits.binding_count_max);
        errdefer flow.variables.deinit(gpa);

        flow.variables_of = try .init(gpa, limits.binding_count_max);
        flow.is_truncated = false;

        assert(flow.phis.empty());
        assert(flow.reads.empty());
    }

    pub fn deinit(flow: *Flow, gpa: std.mem.Allocator) void {
        assert(flow.reads.count() <= flow.reads.capacity());
        assert(flow.sites.count() <= flow.sites.capacity());

        flow.variables_of.deinit(gpa);
        flow.variables.deinit(gpa);
        flow.tasks.deinit(gpa);
        flow.sites.deinit(gpa);
        flow.reads.deinit(gpa);
        flow.phis.deinit(gpa);
        flow.observations.deinit(gpa);
        flow.loads.deinit(gpa);
        flow.frames.deinit(gpa);
        flow.changes.deinit(gpa);
        flow.assignments.deinit(gpa);
        flow.arrivals.deinit(gpa);
        flow.* = undefined;
    }

    pub fn clear(flow: *Flow) void {
        flow.arrivals.clear();
        flow.assignments.clear();
        flow.changes.clear();
        flow.frames.clear();
        flow.loads.clear();
        flow.observations.clear();
        flow.phis.clear();
        flow.reads.clear();
        flow.sites.clear();
        flow.tasks.clear();
        flow.variables.clear();
        flow.variables_of.clear();
        flow.is_truncated = false;

        assert(flow.assignments.empty());
        assert(flow.reads.empty());
    }

    pub fn build(flow: *Flow, input: *const Input) void {
        const semantic = input.semantic;

        assert(input.source.len <= std.math.maxInt(u32));
        assert(input.view.node == 0);

        flow.clear();

        assignment_collect(flow, input.view);

        flow.variables_collect(semantic, input.view.tree);
        flow.sites_collect(semantic, input.view.tree);

        if (!flow.variables_track(semantic, input.view.tree)) return;

        for (0..semantic.reference_count()) |_| flow.reads.push(.unseen);

        flow.loads_collect(semantic, input.view.tree);

        walk(flow, input) catch |err| switch (err) {
            error.Overflow => {
                flow.is_truncated = true;
            },
        };

        assert(flow.reads.count() == semantic.reference_count());
        assert(flow.variables_of.count() == semantic.count());
    }

    pub fn assignments_of(flow: *const Flow, target: u32) []const Assignment {
        assert(target < none);

        const held = flow.assignments.const_slice();
        const first = std.sort.partitionPoint(Assignment, held, target, assignment_precedes);
        var end = first;

        assert(first <= held.len);

        for (held[first..]) |assignment| {
            if (assignment.target != target) break;

            end += 1;
        }

        return held[first..end];
    }

    pub fn is_aliased(flow: *const Flow, binding: u32) bool {
        assert(binding < flow.variables_of.count());

        var current = flow.variables.get(flow.variables_of.get(binding)).site_last;

        for (0..flow.sites.count() + 1) |_| {
            if (current == none) return false;

            const site = flow.sites.get(current);

            assert(site.previous == none or site.previous < current);

            if (flow.assignments_of(site.node).len > 0) return true;

            current = site.previous;
        }

        unreachable;
    }

    pub fn is_deferred(flow: *const Flow, semantic: *const Semantic, reference: u32) bool {
        assert(reference < semantic.reference_count());
        assert(flow.variables_of.count() == semantic.count());

        return flow.reader_of(semantic, reference) != none;
    }

    pub fn sites_at_exit(flow: *const Flow, binding: u32, out: []u32) []const u32 {
        assert(binding < flow.variables_of.count());
        assert(out.len > 0);

        const index = flow.variables_of.get(binding);
        const is_followed = flow.variables.get(index).is_tracked and !flow.is_truncated;
        var search: Search = .{ .flow = flow, .out = out };

        search.push(.of(if (is_followed) .deferred else .variable, index));

        const found = search.run();

        assert(found.len <= out.len);

        return found;
    }

    pub fn sites_reaching(
        flow: *const Flow,
        semantic: *const Semantic,
        reference: u32,
        out: []u32,
    ) []const u32 {
        assert(out.len > 0);
        assert(reference < semantic.reference_count());

        const binding = switch (semantic.reference_at(reference).resolution) {
            .bound => |held| held,
            .builtin, .external, .maybe, .unresolved => return out[0..0],
        };

        if (binding >= flow.variables_of.count()) return out[0..0];

        const index = flow.variables_of.get(binding);
        const is_followed = flow.variables.get(index).is_tracked and !flow.is_truncated;
        const read: Value = if (is_followed) flow.reads.get(reference) else .unseen;
        var search: Search = .{
            .flow = flow,
            .out = out,
            .reader = if (is_followed) flow.reader_of(semantic, reference) else none,
        };

        search.push(if (read == Value.unseen) .of(.variable, index) else read);

        const found = search.run();

        assert(found.len <= out.len);

        return found;
    }

    fn reader_of(flow: *const Flow, semantic: *const Semantic, reference: u32) u32 {
        assert(reference < semantic.reference_count());

        const loads = flow.loads.const_slice();
        const start: Load = .{
            .node = semantic.reference_at(reference).node,
            .reader = none,
            .reference = reference,
            .variable = none,
        };
        const first = std.sort.partitionPoint(Load, loads, start, load_ordered);
        if (first == loads.len) return none;

        const load = loads[first];

        assert(load.node >= start.node);

        return if (load.reference == reference) load.reader else none;
    }

    pub fn definition_of(flow: *const Flow, tree: *const Tree, site: u32) ?u32 {
        assert(site < flow.sites.count());

        const node = flow.sites.get(site).node;

        assert(node < tree.count());

        return switch (tree.kind_at(node)) {
            .async_function_def, .function_def => node,
            else => null,
        };
    }

    fn variables_collect(flow: *Flow, semantic: *const Semantic, tree: *const Tree) void {
        assert(flow.variables.empty());
        assert(flow.variables_of.empty());

        for (semantic.binding_slice(), 0..) |held, index| {
            const previous = held.name_previous;

            if (previous < index) {
                flow.variables_of.push(flow.variables_of.get(previous));

                continue;
            }

            flow.variables_of.push(flow.variables.count());
            flow.variables.push(.{ .activation = scope_activation(semantic, tree, held.scope) });
        }

        assert(flow.variables_of.count() == semantic.count());
        assert(flow.variables.count() <= semantic.count());
    }

    fn sites_collect(flow: *Flow, semantic: *const Semantic, tree: *const Tree) void {
        assert(flow.sites.empty());
        assert(flow.variables_of.count() == semantic.count());

        for (semantic.binding_slice(), 0..) |held, index| {
            const is_parameter = held.kind.class_of() == .parameter;
            const removes = held.kind == .deletion;
            const is_site = held.kind.binds() or removes;
            if (!is_site) continue;
            if (held.node >= tree.count()) continue;

            if (removes) {
                if (tree.kind_at(held.node) != .name_node) continue;
            }

            flow.sites.push(.{
                .activation = if (is_parameter)
                    scope_activation(semantic, tree, held.scope)
                else
                    activation_of(tree, held.node),
                .is_parameter = is_parameter,
                .is_removal = removes,
                .node = held.node,
                .variable = flow.variables_of.get(@intCast(index)),
            });
        }

        for (semantic.reference_slice()) |*held| {
            if (held.context != .store) continue;
            if (held.resolution != .bound) continue;
            if (held.node >= tree.count()) continue;

            flow.sites.push(.{
                .activation = activation_of(tree, held.node),
                .node = held.node,
                .variable = flow.variables_of.get(held.resolution.bound),
            });
        }

        sort.unstable(Site, flow.sites.slice(), void, {}, site_before);
    }

    fn variables_track(flow: *Flow, semantic: *const Semantic, tree: *const Tree) bool {
        const variables = flow.variables.slice();
        var is_tracking = false;

        assert(flow.assignments.count() <= flow.assignments.capacity());
        assert(variables.len <= flow.variables_of.count());

        for (flow.sites.slice(), 0..) |*site, index| {
            const variable = &variables[site.variable];

            if (site.is_removal) continue;

            site.previous = variable.site_last;
            variable.site_last = @intCast(index);
            variable.site_count += 1;

            if (site.is_parameter) variable.parameter = @intCast(index);
            if (site.activation != variable.activation) variable.is_foreign = true;
        }

        flow.variables_precede(semantic, tree);

        for (variables) |*variable| {
            variable.is_tracked = variable.is_read_early or variable.site_count > 1;

            if (variable.is_tracked) is_tracking = true;
        }

        return is_tracking;
    }

    fn variables_precede(flow: *Flow, semantic: *const Semantic, tree: *const Tree) void {
        const variables = flow.variables.slice();

        assert(flow.variables_of.count() == semantic.count());
        assert(variables.len <= semantic.count());

        for (semantic.reference_slice()) |*held| {
            if (held.context != .load) continue;
            if (held.resolution != .bound) continue;
            if (held.node >= tree.count()) continue;

            const variable = &variables[flow.variables_of.get(held.resolution.bound)];
            if (variable.is_read_early) continue;
            if (variable.is_foreign) continue;
            if (variable.site_count != 1) continue;
            if (held.node > flow.sites.get(variable.site_last).node) continue;

            variable.is_read_early = activation_of(tree, held.node) == variable.activation;
        }
    }

    fn loads_collect(flow: *Flow, semantic: *const Semantic, tree: *const Tree) void {
        assert(flow.loads.empty());
        assert(flow.variables_of.count() == semantic.count());

        for (semantic.reference_slice(), 0..) |*held, index| {
            if (held.context != .load) continue;
            if (held.resolution != .bound) continue;
            if (held.node >= tree.count()) continue;

            const variable = flow.variables_of.get(held.resolution.bound);
            if (!flow.variables.get(variable).is_tracked) continue;

            flow.loads.push(.{
                .node = held.node,
                .reader = reader_start(tree, .{
                    .child = held.node,
                    .parent = flow.variables.get(variable).activation,
                }),
                .reference = @intCast(index),
                .variable = variable,
            });
        }

        sort.unstable(Load, flow.loads.slice(), void, {}, load_before);
    }
};

pub const Input = struct {
    semantic: *const Semantic,
    source: []const u8,
    view: View,
};

pub const Arrival = struct {
    next: u32,
    value: Value,
    variable: u32,
};

pub const Call = struct {
    clock: u32 = 0,
    node: u32 = none,
};

pub const Change = struct {
    clock: u32,
    epoch: u32,
    value: Value,
    variable: u32,
};

pub const Frame = struct {
    activation: u32,
    call: Call = .{},
    clock: u32,
    is_final: bool = false,
    is_open: bool = true,
    is_reachable: bool,
    joins: [join_count]Join = @splat(.{}),
    kind: FrameKind,
    mark: u32,
    middle: u32 = 0,
    node: u32,
    phi_first: u32 = 0,
    raise_clock: u32 = 0,
    region: Region = .closed,
    start: u32,
    takes_all: bool = false,
};

pub const FrameKind = enum {
    activation,
    attempt,
    branch,
    loop,
};

pub const Join = struct {
    arrival_first: u32 = none,
    edge_count: u32 = 0,
};

pub const JoinKind = enum {
    abrupt,
    after,
    broken,
    continued,
    effect,
    next,
    raised,
    returned,
};

pub const Limits = struct {
    binding_count_max: u32,
    reference_count_max: u32,
};

pub const Load = struct {
    node: u32,
    reader: u32,
    reference: u32,
    variable: u32,
};

pub const Observation = struct {
    call: u32,
    previous: u32,
    value: Value,
};

pub const Phi = struct {
    left: Value,
    right: Value,
};

pub const Region = enum {
    abrupt,
    closed,
    raised,
};

pub const Site = struct {
    activation: u32,
    is_parameter: bool = false,
    is_removal: bool = false,
    node: u32,
    previous: u32 = none,
    variable: u32,
};

pub const Task = struct {
    kind: TaskKind,
    node: u32,
};

pub const TaskKind = enum {
    activation_close,
    activation_open,
    attempt_close,
    attempt_else_close,
    attempt_handlers,
    attempt_open,
    attempt_raised,
    branch_arm,
    branch_close,
    branch_exit,
    branch_open,
    case_close,
    case_guard,
    case_open,
    cases,
    children,
    finally_close,
    finally_open,
    handler_close,
    handlers,
    jump,
    loop_back,
    loop_close,
    loop_else,
    loop_open,
    loop_test,
    operands,
    raise,
    site,
    stop,
    targets,
    visit,
    with_close,
};

pub const Value = packed struct(u32) {
    index: u29,
    kind: ValueKind,

    pub const unbound: Value = .{ .index = 0, .kind = .unbound };
    pub const unseen: Value = .{ .index = 0, .kind = .unseen };

    pub fn of(kind: ValueKind, index: u32) Value {
        assert(index <= std.math.maxInt(u29));
        assert(kind != .unseen);

        return .{ .index = @intCast(index), .kind = kind };
    }
};

pub const ValueKind = enum(u3) {
    deferred,
    foreign,
    phi,
    site,
    unbound,
    unseen,
    variable,
};

pub const Variable = struct {
    activation: u32,
    clock: u32 = 0,
    count: u32 = 0,
    entry_clock: u32 = 0,
    entry_epoch: u32 = none,
    epoch: u32 = none,
    exit: Value = .unseen,
    foreign: Value = .unbound,
    is_foreign: bool = false,
    is_read_early: bool = false,
    is_tracked: bool = false,
    merged: Value = .unbound,
    observation_last: u32 = none,
    parameter: u32 = none,
    site_count: u32 = 0,
    site_last: u32 = none,
    stamp: u32 = 0,
    value: Value = .unbound,
};

const Search = struct {
    flow: *const Flow,
    found_count: u32 = 0,
    out: []u32,
    pending: [search_count_max]Value = undefined,
    pending_count: u32 = 0,
    reader: u32 = none,
    seen: [search_count_max]Value = undefined,
    seen_count: u32 = 0,

    fn push(search: *Search, value: Value) void {
        assert(search.pending_count <= search_count_max);
        assert(search.seen_count <= search_count_max);

        for (search.seen[0..search.seen_count]) |held| {
            if (held == value) return;
        }

        if (search.seen_count == search_count_max) return;

        search.seen[search.seen_count] = value;
        search.seen_count += 1;
        search.pending[search.pending_count] = value;
        search.pending_count += 1;
    }

    fn run(search: *Search) []const u32 {
        assert(search.pending_count == 1);
        assert(search.found_count == 0);

        for (0..search_count_max) |_| {
            if (search.pending_count == 0) break;

            search.pending_count -= 1;

            const value = search.pending[search.pending_count];
            const index: u32 = value.index;

            switch (value.kind) {
                .deferred => search.deferred_push(index),
                .foreign => search.push(search.flow.variables.get(index).foreign),
                .phi => {
                    const phi = search.flow.phis.get(index);

                    search.push(phi.left);
                    search.push(phi.right);
                },
                .site => search.site_keep(index),
                .unbound => {},
                .unseen => unreachable,
                .variable => search.sites_keep(index),
            }
        }

        return search.out[0..search.found_count];
    }

    fn deferred_push(search: *Search, index: u32) void {
        assert(index < search.flow.variables.count());

        const variable = search.flow.variables.get(index);

        assert(variable.is_tracked);

        if (variable.exit == Value.unseen) {
            search.push(.of(.variable, index));

            return;
        }

        search.observations_push(variable.observation_last);

        if (variable.is_foreign) search.push(.of(.foreign, index));

        search.push(variable.exit);
    }

    fn observations_push(search: *Search, start: u32) void {
        assert(start == none or start < search.flow.observations.count());
        assert(search.pending_count <= search_count_max);

        if (search.reader == none) return;

        var current = start;

        for (0..search_count_max) |_| {
            if (current == none) return;

            const observation = search.flow.observations.get(current);

            if (observation.call >= search.reader) search.push(observation.value);

            current = observation.previous;
        }
    }

    fn site_keep(search: *Search, site: u32) void {
        assert(site < search.flow.sites.count());
        assert(search.found_count <= search.out.len);

        for (search.out[0..search.found_count]) |held| {
            if (held == site) return;
        }

        if (search.found_count == search.out.len) return;

        search.out[search.found_count] = site;
        search.found_count += 1;
    }

    fn sites_keep(search: *Search, index: u32) void {
        assert(index < search.flow.variables.count());

        var current = search.flow.variables.get(index).site_last;

        for (0..search_count_max) |_| {
            if (current == none) return;

            const site = search.flow.sites.get(current);

            assert(site.variable == index);

            search.site_keep(current);

            current = site.previous;
        }
    }
};

pub const Edge = struct {
    child: u32,
    parent: u32,
};

pub const frame_count_max: u32 = 4_096;
pub const join_count = @typeInfo(JoinKind).@"enum".field_names.len;
const search_count_max: u32 = 256;
const steps_per_binding: u32 = 4;
const task_count_max: u32 = 1 << 17;

pub fn activation_of(tree: *const Tree, start: u32) u32 {
    assert(start < tree.count());

    var child = tree.rise_of(start).top;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child) orelse return 0;

        assert(parent < child);

        if (runs_later(tree, .{ .child = child, .parent = parent })) return parent;

        child = tree.rise_of(parent).top;
    }

    unreachable;
}

pub fn runs_later(tree: *const Tree, edge: Edge) bool {
    assert(edge.child > edge.parent);
    assert(tree.parent_of(edge.child) == edge.parent);

    return switch (tree.kind_at(edge.parent)) {
        .async_function_def, .function_def => tree.kind_at(edge.child) == .block,
        .lambda => tree.sibling_next_of(edge.child) == null,
        else => false,
    };
}

fn reader_start(tree: *const Tree, edge: Edge) u32 {
    assert(edge.child < tree.count());
    assert(edge.parent < tree.count());

    var child = tree.rise_of(edge.child).top;
    var start: u32 = none;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child) orelse return start;

        assert(parent < child);

        if (runs_later(tree, .{ .child = child, .parent = parent })) {
            if (parent == edge.parent) return start;

            start = parent;
        } else {
            const is_wider = start != none and runs_around(tree.kind_at(parent));

            if (is_wider) start = parent;
        }

        const rise = tree.rise_of(parent);

        if (start != none) {
            if (rise.call != none) start = rise.call;
        }

        child = rise.top;
    }

    unreachable;
}

fn runs_around(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .async_for,
        .call,
        .dict_comp,
        .@"for",
        .generator_exp,
        .list_comp,
        .set_comp,
        .@"while",
        => true,
        else => false,
    };

    if (result) assert(kind != .name_node);

    return result;
}

fn assignment_precedes(target: u32, held: Assignment) bool {
    assert(target < none);
    assert(held.value > held.target);

    return held.target < target;
}

fn load_before(_: void, left: *const Load, right: *const Load) bool {
    assert(left.node < none);
    assert(right.node < none);

    if (left.node != right.node) return left.node < right.node;

    return left.reference < right.reference;
}

fn load_ordered(start: Load, held: Load) bool {
    assert(start.node < none);
    assert(held.node < none);

    return load_before({}, &held, &start);
}

fn scope_activation(semantic: *const Semantic, tree: *const Tree, start: u32) u32 {
    assert(start < semantic.scope_count());

    const scope = semantic.scope_at(start);

    assert(scope.node < tree.count());

    return switch (tree.kind_at(scope.node)) {
        .async_function_def, .function_def, .lambda => scope.node,
        .module => 0,
        else => activation_of(tree, scope.node),
    };
}

fn site_before(_: void, left: *const Site, right: *const Site) bool {
    assert(left.node < none);
    assert(right.node < none);

    if (left.node != right.node) return left.node < right.node;
    if (left.variable != right.variable) return left.variable < right.variable;

    return !left.is_removal and right.is_removal;
}

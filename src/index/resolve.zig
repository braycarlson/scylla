const std = @import("std");
const assert = std.debug.assert;
const Fact = @import("../syntax.zig").fact.Fact;
const FileID = @import("../stdx.zig").file_id.FileID;
const Graph = @import("graph.zig");
const Language = @import("../syntax.zig").language.Language;
const Node = @import("view.zig").Node;
const SourceType = @import("../syntax.zig").language.SourceType;
const Span = @import("../stdx.zig").bounded.Span;
const Store = @import("store.zig");
const front_module = @import("../syntax.zig").front;
const identifier = @import("../syntax.zig").python.identifier;
const python_semantic = @import("../syntax.zig").python.semantic;
const zig_ast = @import("../syntax.zig").zig.ast;

pub const Target = union(enum) {
    binding: Node,
    maybe,
    missing,
    module: FileID,
    unresolved,
};

const Forward = struct {
    fact: Fact,
    position: u32,
};

const Hop = struct {
    file: FileID,
    name: []const u8,
};

const Step = union(enum) {
    done: Target,
    hop: Hop,
};

const Provision = union(enum) {
    no,
    unknown,
    yes: FileID,
};

const PythonDeclaration = struct {
    node: u32,
    offset: u32,
};

const PythonForward = struct {
    forward: Forward,
    offset: u32,
};

const PythonExplicit = union(enum) {
    declaration: PythonDeclaration,
    deleted: u32,
    forward: PythonForward,
    none,
};

const StarGate = enum {
    no,
    scan,
    unknown,
    yes,
};

const StarOutcome = enum {
    no,
    unknown,
    yes,
};

const StarFrame = struct {
    explicit_bound: bool,
    file: FileID,
    offset_min: ?u32,
    position: u32,
};

const StarState = struct {
    done_count: u32 = 0,
    done_files: [star_visited_max]FileID = undefined,
    frames: [chain_max]StarFrame = undefined,
    stack_count: u32 = 0,

    fn is_done(state: *const StarState, file: FileID) bool {
        assert(state.done_count <= star_visited_max);
        assert(@backingInt(file) != std.math.maxInt(u32));

        for (state.done_files[0..state.done_count]) |held| {
            if (held == file) return true;
        }

        return false;
    }

    fn mark_done(state: *StarState, file: FileID) bool {
        assert(state.done_count <= star_visited_max);
        assert(@backingInt(file) != std.math.maxInt(u32));

        if (state.done_count >= star_visited_max) return false;

        state.done_files[state.done_count] = file;
        state.done_count += 1;

        return true;
    }

    fn on_stack(state: *const StarState, file: FileID) bool {
        assert(state.stack_count <= chain_max);
        assert(@backingInt(file) != std.math.maxInt(u32));

        for (state.frames[0..state.stack_count]) |frame| {
            if (frame.file == file) return true;
        }

        return false;
    }
};

const ZigState = struct {
    anchor: ?Node = null,
    container: ?u32 = null,
    crossed_import: bool = false,
    declaration_initial: ?Node = null,
    file: FileID,
    resolved_member: bool = false,
    segment_count: u32 = 0,
    segments: [chain_max][]const u8 = undefined,

    fn pop(state: *ZigState) ?[]const u8 {
        assert(state.segment_count <= chain_max);

        if (state.segment_count == 0) return null;

        state.segment_count -= 1;

        const name = state.segments[state.segment_count];

        assert(name.len > 0);

        return name;
    }

    fn push(state: *ZigState, name: []const u8) bool {
        assert(name.len > 0);
        assert(state.segment_count <= chain_max);

        if (state.segment_count >= chain_max) return false;

        state.segments[state.segment_count] = name;
        state.segment_count += 1;

        return true;
    }
};

const SourceTest = struct {
    name: []const u8,
    source: []const u8,
};

const PathResolver = struct {
    pub fn resolve(
        resolver: *const PathResolver,
        specifier: []const u8,
        from: FileID,
        store: *const Store,
    ) ?u32 {
        _ = resolver;
        _ = from;
        assert(specifier.len <= std.math.maxInt(u32));

        return store.find(std.hash.Fnv1a_64.hash(specifier));
    }
};

const star_visited_max: u32 = 64;
pub const chain_max: u32 = 16;

pub fn target_of(store: *const Store, graph: *const Graph, file: FileID, name: []const u8) Target {
    assert(name.len > 0);
    assert(@backingInt(file) != std.math.maxInt(u32));

    if (store.language_of(file) == .zig) return target_zig(store, graph, file, name);

    var hop: Hop = .{ .file = file, .name = name };

    for (0..chain_max + 1) |_| {
        switch (step_of(store, graph, hop)) {
            .done => |target| return target,
            .hop => |next| hop = next,
        }
    }

    assert(hop.name.len > 0);

    return .maybe;
}

fn target_zig(store: *const Store, graph: *const Graph, file: FileID, name: []const u8) Target {
    assert(name.len > 0);
    assert(store.language_of(file) == .zig);

    var state: ZigState = .{ .file = file };
    const pushed = state.push(name);

    assert(pushed);

    for (0..chain_max + 1) |_| {
        if (zig_step(store, graph, &state)) |target| return target;
    }

    assert(state.segment_count <= chain_max);

    return .maybe;
}

fn zig_step(store: *const Store, graph: *const Graph, state: *ZigState) ?Target {
    assert(state.segment_count > 0);
    assert(store.language_of(state.file) == .zig);

    const member = state.pop().?;

    if (state.container) |container_node| {
        if (!zig_complete(store, state.file)) return zig_miss(state, .unresolved);

        const front = store.front_of(state.file);
        const found = zig_container_member(front, container_node, member) orelse {
            return zig_miss(state, .missing);
        };

        return zig_declaration_step(store, graph, state, found);
    }

    if (forward_of(store, state.file, member)) |forward| {
        return zig_forward_step(store, graph, state, forward);
    }

    const declaration_node = store.declaration_of(state.file, member) orelse {
        return zig_miss(state, .missing);
    };

    return zig_declaration_step(store, graph, state, declaration_node);
}

fn zig_forward_step(
    store: *const Store,
    graph: *const Graph,
    state: *ZigState,
    forward: Forward,
) ?Target {
    assert(forward.fact.local_span() != null);
    assert(forward.fact.specifier_span() != null);

    state.crossed_import = true;
    state.anchor = null;

    const edge = edge_of(graph, state.file, forward.position, .binding) orelse return .unresolved;
    const target_id = edge.to orelse return .unresolved;
    const target_file: FileID = .of(target_id);

    if (module_span_of(forward.fact) != null) {
        if (state.segment_count == 0) return .{ .module = target_file };

        state.file = target_file;
        state.container = null;

        return null;
    }

    if (!zig_push_fact_members(store, state, forward.fact)) return .maybe;

    state.file = target_file;
    state.container = null;

    return null;
}

fn zig_push_fact_members(store: *const Store, state: *ZigState, fact: Fact) bool {
    assert(fact.local_span() != null);
    assert(fact.specifier_span() != null);

    const source = store.source_of(state.file);

    if (zig_fact_field_access(store, state.file, fact)) |value| {
        return zig_push_field_chain(state, source, value) != null;
    }

    const remote = fact.remote_span() orelse return false;
    return state.push(remote.text(source));
}

fn zig_fact_field_access(store: *const Store, file: FileID, fact: Fact) ?zig_ast.View {
    assert(store.language_of(file) == .zig);
    assert(fact.specifier_span() != null);

    if (!zig_complete(store, file)) return null;

    const front = store.front_of(file);
    const binding_index = fact.binding.unwrap() orelse return null;
    const bindings = store.bindings_of(file);
    if (binding_index >= bindings.count()) return null;

    const declaration_node = bindings.at(binding_index).node;
    const view = front.view_as(zig_ast.View, declaration_node);
    if (view.kind() != .var_decl) return null;

    const value = view.as_declaration().?.value() orelse return null;
    if (value.kind() != .field_access) return null;
    return value;
}

fn zig_declaration_step(
    store: *const Store,
    graph: *const Graph,
    state: *ZigState,
    declaration_node: u32,
) ?Target {
    assert(store.language_of(state.file) == .zig);
    assert(declaration_node < std.math.maxInt(u32));

    if (state.declaration_initial == null) {
        if (!state.crossed_import) state.declaration_initial = .init(state.file, declaration_node);
    }

    if (!zig_complete(store, state.file)) return zig_terminal(state, declaration_node);

    const front = store.front_of(state.file);
    const view = front.view_as(zig_ast.View, declaration_node);
    if (view.kind() != .var_decl) return zig_terminal(state, declaration_node);

    const declaration = view.as_declaration().?;
    if (declaration.is_mutable()) return zig_terminal(state, declaration_node);

    const value = declaration.value() orelse return zig_terminal(state, declaration_node);
    return zig_variable_step(store, graph, state, declaration_node, value);
}

fn zig_variable_step(
    store: *const Store,
    graph: *const Graph,
    state: *ZigState,
    declaration_node: u32,
    value: zig_ast.View,
) ?Target {
    assert(store.language_of(state.file) == .zig);
    assert(declaration_node < value.tree.count());

    if (value.as_container() != null) {
        if (state.segment_count == 0) return zig_terminal(state, declaration_node);

        state.anchor = null;
        state.container = value.node;
        state.resolved_member = true;

        return null;
    }

    if (state.container != null) {
        if (zig_import_fact_of(store, state.file, declaration_node)) |forward| {
            return zig_forward_step(store, graph, state, forward);
        }
    }

    const front = store.front_of(state.file);
    const source = store.source_of(state.file);

    if (value.kind() == .field_access) {
        return zig_field_step(front, state, declaration_node, value);
    }

    if (value.kind() == .identifier_node) {
        const token = value.token_first(.identifier) orelse return zig_terminal(
            state,
            declaration_node,
        );

        const text = value.token_at(token).text(source);
        const scope = zig_scope_container_of(front, declaration_node, text);

        if (!zig_target_exists(store, state.file, scope, text)) {
            return zig_terminal(state, declaration_node);
        }

        if (state.segment_count == 0) {
            if (state.anchor == null) state.anchor = .init(state.file, declaration_node);
        }

        if (!state.push(text)) return .maybe;

        state.container = scope;

        return null;
    }

    return zig_terminal(state, declaration_node);
}

fn zig_field_step(
    front: *const front_module.Front,
    state: *ZigState,
    declaration_node: u32,
    value: zig_ast.View,
) ?Target {
    assert(front.language == .zig);
    assert(declaration_node < value.tree.count());
    assert(value.kind() == .field_access);

    const base = zig_chain_base(value);
    if (base.kind() != .identifier_node) return zig_terminal(state, declaration_node);

    const base_token = base.token_first(.identifier) orelse return zig_terminal(
        state,
        declaration_node,
    );

    const base_text = base.token_at(base_token).text(front.source);
    if (zig_push_field_chain(state, front.source, value) == null) return .maybe;
    if (!state.push(base_text)) return .maybe;

    state.anchor = null;
    state.container = zig_scope_container_of(front, declaration_node, base_text);

    return null;
}

fn zig_target_exists(
    store: *const Store,
    file: FileID,
    container: ?u32,
    name: []const u8,
) bool {
    assert(store.language_of(file) == .zig);
    assert(name.len > 0);
    if (container) |held| assert(held < std.math.maxInt(u32));

    if (container) |container_node| {
        if (!zig_complete(store, file)) return false;

        const front = store.front_of(file);
        return zig_container_member(front, container_node, name) != null;
    }

    if (store.forward_of(file, name) != null) return true;
    return store.declaration_of(file, name) != null;
}

fn zig_chain_base(value: zig_ast.View) zig_ast.View {
    assert(value.kind() == .field_access);
    assert(value.node < value.tree.count());

    var current = value;

    for (0..value.tree.count()) |_| {
        if (current.kind() != .field_access) break;

        current = current.child_first() orelse break;
    }

    return current;
}

fn zig_push_field_chain(
    state: *ZigState,
    source: []const u8,
    value: zig_ast.View,
) ?zig_ast.View {
    assert(value.kind() == .field_access);
    assert(source.len <= std.math.maxInt(u32));

    var current = value;

    for (0..value.tree.count()) |_| {
        if (current.kind() != .field_access) return current;

        const field_token = current.positions_of(.identifier).last() orelse return null;
        const field_text = current.token_at(field_token).text(source);
        if (!state.push(field_text)) return null;

        current = current.child_first() orelse return null;
    }

    return null;
}

fn zig_import_fact_of(store: *const Store, file: FileID, declaration_node: u32) ?Forward {
    assert(store.language_of(file) == .zig);
    assert(declaration_node < std.math.maxInt(u32));

    const facts = store.facts_of(file);
    const bindings = store.bindings_of(file);

    for (facts, 0..) |fact, index| {
        if (fact.specifier_span() == null) continue;
        if (fact.local_span() == null) continue;

        const binding = fact.binding.unwrap() orelse continue;
        if (binding >= bindings.count()) continue;
        if (bindings.at(binding).node != declaration_node) continue;

        return .{ .fact = fact, .position = @intCast(index) };
    }

    return null;
}

fn zig_container_member(
    front: *const front_module.Front,
    container_node: u32,
    name: []const u8,
) ?u32 {
    assert(front.language == .zig);
    assert(container_node < front.node_count());
    assert(name.len > 0);

    const container = front.view_as(zig_ast.View, container_node);
    const tokens = front.tokens();
    var children = container.children();

    for (0..container.tree.count()) |_| {
        const member = children.next() orelse return null;
        const token = zig_member_name_token(member) orelse continue;
        const text = tokens[token].text(front.source);

        if (front_module.names_equal(.zig, &.{ .first = text, .second = name })) {
            return member.node;
        }
    }

    return null;
}

fn zig_member_name_token(member: zig_ast.View) ?u32 {
    assert(member.node < member.tree.count());
    assert(member.tree.count() > 0);

    if (member.as_declaration()) |declaration| return declaration.name_token();
    if (member.as_function()) |function| return function.name_token();
    if (member.as_field()) |field| return field.name_token();
    return null;
}

fn zig_scope_container_of(
    front: *const front_module.Front,
    declaration_node: u32,
    name: []const u8,
) ?u32 {
    assert(front.language == .zig);
    assert(declaration_node < std.math.maxInt(u32));
    assert(name.len > 0);

    const start = front.view(declaration_node) orelse return null;
    var current = start.parent();

    for (0..front.node_count()) |_| {
        const held = current orelse return null;

        if (held.as_container() != null) {
            if (zig_container_member(front, held.index(), name) != null) {
                return held.index();
            }
        }

        current = held.parent();
    }

    return null;
}

fn zig_terminal(state: *const ZigState, declaration_node: u32) Target {
    assert(state.segment_count <= chain_max);
    assert(declaration_node < std.math.maxInt(u32));

    if (state.segment_count > 0) return zig_miss(state, .missing);
    if (state.anchor) |held| return .{ .binding = held };
    if (state.crossed_import) return .{ .binding = .init(state.file, declaration_node) };
    if (state.resolved_member) return .{ .binding = .init(state.file, declaration_node) };
    if (state.declaration_initial) |held| return .{ .binding = held };
    return .{ .binding = .init(state.file, declaration_node) };
}

fn zig_complete(store: *const Store, file: FileID) bool {
    assert(store.language_of(file) == .zig);
    assert(@backingInt(file) != std.math.maxInt(u32));

    const outcome = store.structure_of(file) orelse return false;
    return outcome == .complete;
}

fn zig_miss(state: *const ZigState, fallback: Target) Target {
    assert(state.segment_count <= chain_max);
    assert(fallback == .missing or fallback == .unresolved);

    if (!state.crossed_import) {
        if (state.declaration_initial) |held| return .{ .binding = held };
    }

    return fallback;
}

fn step_of(store: *const Store, graph: *const Graph, hop: Hop) Step {
    assert(hop.name.len > 0);
    assert(@backingInt(hop.file) != std.math.maxInt(u32));

    if (store.language_of(hop.file) == .python) return step_python(store, graph, hop);

    const forward = forward_of(store, hop.file, hop.name) orelse {
        return landing_of(store, graph, hop);
    };

    return step_forward(store, graph, hop, forward);
}

fn step_forward(store: *const Store, graph: *const Graph, hop: Hop, forward: Forward) Step {
    assert(hop.name.len > 0);
    assert(forward.fact.local_span() != null);

    if (module_span_of(forward.fact)) |module| {
        return .{ .done = module_of(graph, hop.file, forward, module) };
    }

    return named_of(store, graph, hop, forward);
}

fn step_python(store: *const Store, graph: *const Graph, hop: Hop) Step {
    assert(hop.name.len > 0);
    assert(store.language_of(hop.file) == .python);

    const explicit = python_explicit_of(store, hop.file, hop.name);
    const offset_min = explicit_offset(explicit);
    const facts = store.facts_of(hop.file);

    assert(facts.len <= std.math.maxInt(u32));

    for (0..facts.len) |step| {
        const position: u32 = @intCast(facts.len - 1 - step);
        const fact = facts[position];
        if (!is_star(fact)) continue;
        if (fact.placement != .module) continue;
        if (!star_after(fact, offset_min)) continue;

        switch (provision_of(store, graph, hop, position)) {
            .no => continue,
            .unknown => return .{ .done = .maybe },
            .yes => |owner| return .{ .hop = .{ .file = owner, .name = hop.name } },
        }
    }

    return switch (explicit) {
        .declaration => |held| .{ .done = .{ .binding = .init(hop.file, held.node) } },
        .deleted, .none => .{ .done = .missing },
        .forward => |held| step_forward(store, graph, hop, held.forward),
    };
}

fn explicit_offset(explicit: PythonExplicit) ?u32 {
    return switch (explicit) {
        .declaration => |held| held.offset,
        .deleted => |offset| offset,
        .forward => |held| held.offset,
        .none => null,
    };
}

fn star_after(fact: Fact, offset_min: ?u32) bool {
    assert(is_star(fact));

    const threshold = offset_min orelse return true;
    const specifier = fact.specifier_span() orelse return false;

    return specifier.offset > threshold;
}

fn python_explicit_of(store: *const Store, file: FileID, name: []const u8) PythonExplicit {
    assert(name.len > 0);
    assert(@backingInt(file) != std.math.maxInt(u32));
    assert(store.language_of(file) == .python);

    const forward = forward_of(store, file, name);
    const semantic = store.python_semantic(file) orelse {
        const held = forward orelse return .none;

        return .{ .forward = .{ .forward = held, .offset = held.fact.local.offset } };
    };

    const index = semantic.binding_newest(0, &.{
        .name = name,
        .source = store.source_of(file),
    }) orelse {
        const held = forward orelse return .none;

        return .{ .forward = .{ .forward = held, .offset = held.fact.local.offset } };
    };

    const binding = semantic.at(index);

    if (binding.kind == .deletion) {
        if (forward) |held| {
            if (held.fact.local.offset > binding.name.offset) {
                return .{ .forward = .{ .forward = held, .offset = held.fact.local.offset } };
            }
        }

        return .{ .deleted = binding.name.offset };
    }

    if (forward) |held| {
        const offset = @max(binding.name.offset, held.fact.local.offset);

        return .{ .forward = .{ .forward = held, .offset = offset } };
    }

    return .{ .declaration = .{ .node = binding.node, .offset = binding.name.offset } };
}

fn forward_of(store: *const Store, file: FileID, name: []const u8) ?Forward {
    assert(name.len > 0);
    assert(@backingInt(file) != std.math.maxInt(u32));

    const position = store.forward_of(file, name) orelse return null;
    const fact = store.facts_of(file)[position];

    assert(fact.specifier_span() != null);
    assert(fact.local_span() != null);

    return .{ .fact = fact, .position = position };
}

fn module_span_of(fact: Fact) ?Span {
    assert(fact.local_span() != null);

    const specifier = fact.specifier_span() orelse return null;

    switch (fact.kind) {
        .export_all, .import_namespace => if (fact.remote_span() == null) return specifier,
        else => {},
    }

    const remote = fact.remote_span() orelse return null;
    if (remote.offset != specifier.offset) return null;
    if (remote.length > specifier.length) return null;

    assert(remote.end() <= specifier.end());

    return remote;
}

fn module_of(graph: *const Graph, file: FileID, forward: Forward, module: Span) Target {
    assert(@backingInt(file) != std.math.maxInt(u32));
    assert(forward.fact.specifier_span() != null);

    const specifier = forward.fact.specifier_span().?;

    assert(module.offset == specifier.offset);
    assert(module.length <= specifier.length);

    const role: Graph.Edge.Role = if (module.length == specifier.length)
        .binding
    else
        .{ .package = module.length };

    const edge = edge_of(graph, file, forward.position, role) orelse return .unresolved;
    const target = edge.to orelse return .unresolved;

    return .{ .module = .of(target) };
}

fn named_of(store: *const Store, graph: *const Graph, hop: Hop, forward: Forward) Step {
    assert(hop.name.len > 0);
    assert(forward.fact.local_span() != null);

    const binding = edge_of(graph, hop.file, forward.position, .binding);
    const owner: ?u32 = if (binding) |held| held.to else null;
    const wanted = renamed_of(store, hop.file, forward.fact, hop.name);

    const submodule = edge_of(graph, hop.file, forward.position, .submodule) orelse {
        const target = owner orelse return .{ .done = .unresolved };
        return .{ .hop = .{ .file = .of(target), .name = wanted } };
    };

    const module: Target = .{ .module = .of(submodule.to.?) };
    const target = owner orelse return .{ .done = module };

    if (target == hop.file.index()) return .{ .done = module };
    if (!binds(store, .of(target), wanted)) return .{ .done = module };
    return .{ .hop = .{ .file = .of(target), .name = wanted } };
}

fn renamed_of(store: *const Store, file: FileID, fact: Fact, wanted: []const u8) []const u8 {
    assert(wanted.len > 0);
    assert(@backingInt(file) != std.math.maxInt(u32));
    assert(fact.local.length <= std.math.maxInt(u32) - fact.local.offset);

    const remote = fact.remote_span() orelse return wanted;
    const renamed = remote.text(store.source_of(file));

    assert(renamed.len > 0);

    return renamed;
}

fn edge_of(graph: *const Graph, file: FileID, fact: u32, role: Graph.Edge.Role) ?Graph.Edge {
    assert(@backingInt(file) != std.math.maxInt(u32));
    if (role == .package) assert(role.package > 0);

    const edges = graph.edges_of(file);

    assert(edges.len <= graph.count());

    for (edges) |edge| {
        if (edge.fact != fact) continue;
        if (!std.meta.eql(edge.role, role)) continue;

        assert(edge.from == file);

        return edge;
    }

    return null;
}

fn binds(store: *const Store, file: FileID, name: []const u8) bool {
    assert(name.len > 0);
    assert(@backingInt(file) != std.math.maxInt(u32));

    if (store.language_of(file) == .python) {
        return switch (python_explicit_of(store, file, name)) {
            .declaration, .forward => true,
            .deleted, .none => false,
        };
    }

    if (store.declaration_of(file, name) != null) return true;
    return store.forward_of(file, name) != null;
}

fn landing_of(store: *const Store, graph: *const Graph, hop: Hop) Step {
    assert(hop.name.len > 0);
    assert(@backingInt(hop.file) != std.math.maxInt(u32));
    assert(store.language_of(hop.file) != .python);

    _ = graph;

    if (store.declaration_of(hop.file, hop.name)) |node| {
        return .{ .done = .{ .binding = .init(hop.file, node) } };
    }

    const facts = store.facts_of(hop.file);

    assert(facts.len <= std.math.maxInt(u32));

    for (0..facts.len) |step| {
        const position: u32 = @intCast(facts.len - 1 - step);
        if (!is_star(facts[position])) continue;

        return .{ .done = .maybe };
    }

    return .{ .done = .missing };
}

fn is_star(fact: Fact) bool {
    if (fact.local_span() != null) return false;

    return switch (fact.kind) {
        .export_all, .import_namespace => true,
        else => false,
    };
}

fn provision_of(store: *const Store, graph: *const Graph, hop: Hop, star: u32) Provision {
    assert(hop.name.len > 0);
    assert(is_star(store.facts_of(hop.file)[star]));

    const edge = edge_of(graph, hop.file, star, .binding) orelse return .unknown;
    const owner: FileID = .of(edge.to orelse return .unknown);

    return switch (star_provides(store, graph, owner, hop.name)) {
        .no => .no,
        .unknown => .unknown,
        .yes => .{ .yes = owner },
    };
}

fn star_provides(
    store: *const Store,
    graph: *const Graph,
    root: FileID,
    name: []const u8,
) StarOutcome {
    assert(name.len > 0);
    assert(@backingInt(root) != std.math.maxInt(u32));

    switch (star_gate(store, root, name)) {
        .no => return .no,
        .unknown => return .unknown,
        .yes => return .yes,
        .scan => {},
    }

    var state: StarState = .{};

    state.frames[0] = star_frame_open(store, root, name);
    state.stack_count = 1;

    for (0..2 * star_visited_max + 2) |_| {
        if (state.stack_count == 0) return .no;

        const frame = &state.frames[state.stack_count - 1];

        if (star_next_of(store, frame)) |star_index| {
            if (star_descend(store, graph, &state, frame.file, star_index, name)) |outcome| {
                return outcome;
            }

            continue;
        }

        if (frame.explicit_bound) return .yes;

        const finished = frame.file;

        state.stack_count -= 1;

        if (!state.mark_done(finished)) return .unknown;
    }

    return .unknown;
}

fn star_descend(
    store: *const Store,
    graph: *const Graph,
    state: *StarState,
    file: FileID,
    star_index: u32,
    name: []const u8,
) ?StarOutcome {
    assert(name.len > 0);
    assert(is_star(store.facts_of(file)[star_index]));

    const edge = edge_of(graph, file, star_index, .binding) orelse return .unknown;
    const owner: FileID = .of(edge.to orelse return .unknown);

    if (state.is_done(owner)) return null;
    if (state.on_stack(owner)) return .unknown;

    switch (star_gate(store, owner, name)) {
        .no => {
            if (!state.mark_done(owner)) return .unknown;
            return null;
        },
        .unknown => return .unknown,
        .yes => return .yes,
        .scan => {
            if (state.stack_count >= chain_max) return .unknown;

            state.frames[state.stack_count] = star_frame_open(store, owner, name);
            state.stack_count += 1;

            return null;
        },
    }
}

fn star_gate(store: *const Store, owner: FileID, name: []const u8) StarGate {
    assert(name.len > 0);
    assert(@backingInt(owner) != std.math.maxInt(u32));

    if (store.language_of(owner) != .python) return .unknown;

    const semantic = store.python_semantic(owner) orelse return .unknown;
    const explicit = python_explicit_of(store, owner, "__all__");
    const inexact = explicit == .declaration and !python_semantic.exports_exact(semantic);
    if (inexact) return .unknown;

    switch (explicit) {
        .forward => return .unknown,
        .declaration => return if (exports(store, owner, name)) .yes else .no,
        .deleted, .none => {},
    }

    if (name[0] == '_') return .no;
    return .scan;
}

fn star_frame_open(store: *const Store, owner: FileID, name: []const u8) StarFrame {
    assert(name.len > 0);
    assert(store.language_of(owner) == .python);

    const explicit = python_explicit_of(store, owner, name);
    const facts = store.facts_of(owner);
    const bound = explicit == .declaration or explicit == .forward;

    assert(facts.len <= std.math.maxInt(u32));

    return .{
        .explicit_bound = bound,
        .file = owner,
        .offset_min = explicit_offset(explicit),
        .position = @intCast(facts.len),
    };
}

fn star_next_of(store: *const Store, frame: *StarFrame) ?u32 {
    assert(store.language_of(frame.file) == .python);

    const facts = store.facts_of(frame.file);

    assert(frame.position <= facts.len);

    while (frame.position > 0) {
        frame.position -= 1;

        const fact = facts[frame.position];
        if (!is_star(fact)) continue;
        if (fact.placement != .module) continue;
        if (!star_after(fact, frame.offset_min)) continue;

        return frame.position;
    }

    return null;
}

fn exports(store: *const Store, file: FileID, name: []const u8) bool {
    assert(name.len > 0);
    assert(@backingInt(file) != std.math.maxInt(u32));

    const source = store.source_of(file);

    for (store.facts_of(file)) |fact| {
        if (fact.kind != .export_named) continue;

        const local = fact.local_span() orelse continue;
        if (identifier.normalizes(&.{ .name = name, .text = local.text(source) })) return true;
    }

    return false;
}

fn zig_store_test(store: *Store, gpa: std.mem.Allocator, sources: []const SourceTest) !void {
    assert(sources.len > 0);
    assert(sources.len < 64);

    var slots: [Language.count][Store.class_count]u32 = @splat(@splat(0));

    slots[@backingInt(Language.zig)][Store.Limits.class_of(1_024)] = @intCast(sources.len);

    const limits: Store.Limits = .{
        .file_count_max = @intCast(sources.len),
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

    try store.init(gpa, &limits, .reject);
    errdefer store.deinit(gpa);

    for (sources) |held| {
        const source_type = SourceType.of_path(held.name).?;

        _ = try store.insert(std.hash.Fnv1a_64.hash(held.name), source_type, held.source);
    }
}

test "a zig import of a declaration follows the file it names" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try zig_store_test(&store, gpa, &.{
        .{ .name = "main.zig", .source = "const Widget = @import(\"lib.zig\").Widget;\n" },
        .{ .name = "lib.zig", .source = "pub const Widget = @import(\"widget.zig\").Widget;\n" },
        .{ .name = "widget.zig", .source = "pub const Widget = struct {};\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 3 });
    defer graph.deinit(gpa);

    try graph.build(&store, PathResolver, &.{});

    const main: FileID = .of(store.find(std.hash.Fnv1a_64.hash("main.zig")).?);
    const widget: FileID = .of(store.find(std.hash.Fnv1a_64.hash("widget.zig")).?);
    const declaration = store.declaration_of(widget, "Widget").?;
    const expected: Target = .{ .binding = .init(widget, declaration) };

    try std.testing.expectEqual(expected, target_of(&store, &graph, main, "Widget"));
}

test "a zig alias through an import binding or nested member resolves to its target" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try zig_store_test(&store, gpa, &.{
        .{
            .name = "main.zig",
            .source = "const w_before = a.y;\n" ++
                "const a = @import(\"a.zig\");\n" ++
                "const w = a.y;\n" ++
                "const a2 = a;\n" ++
                "const w2 = a2.y;\n" ++
                "const deep = @import(\"a.zig\").Inner.deep;\n" ++
                "const deep2 = a.Inner.deep;\n" ++
                "const inner = a.Inner;\n" ++
                "const deep3 = inner.deep;\n" ++
                "const inner_fn = a.Inner.helper;\n" ++
                "const red = a.Color.red;\n" ++
                "const assert = a.debug.assert;\n" ++
                "const byte_alias = a.Byte;\n" ++
                "const nope = a.nope;\n" ++
                "const missing_mod = @import(\"missing.zig\");\n" ++
                "const bad = missing_mod.x;\n" ++
                "const computed = make();\n" ++
                "const local_field = computed.y;\n" ++
                "var mutable = a.y;\n" ++
                "const cycle_a = cycle_b;\n" ++
                "const cycle_b = cycle_a;\n",
        },
        .{
            .name = "a.zig",
            .source = "pub const y = 1;\n" ++
                "pub const Byte = u8;\n" ++
                "pub const debug = @import(\"debug.zig\");\n" ++
                "pub const Inner = struct {\n" ++
                "    pub const deep = 2;\n" ++
                "    pub const sub = @import(\"debug.zig\");\n" ++
                "    pub fn helper() void {}\n" ++
                "};\n" ++
                "pub const Color = enum {\n" ++
                "    red,\n" ++
                "};\n",
        },
        .{
            .name = "debug.zig",
            .source = "pub fn assert(ok: bool) void {\n    _ = ok;\n}\n",
        },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 32, .file_count_max = 3 });
    defer graph.deinit(gpa);

    try graph.build(&store, PathResolver, &.{});

    const main = file_test(&store, "main.zig");
    const a_file = file_test(&store, "a.zig");
    const a_y: Target = .{ .binding = .init(a_file, store.declaration_of(a_file, "y").?) };
    const a_inner_node = store.declaration_of(a_file, "Inner").?;

    try std.testing.expectEqual(Target{ .module = a_file }, target_of(&store, &graph, main, "a"));
    try std.testing.expectEqual(Target{ .module = a_file }, target_of(&store, &graph, main, "a2"));
    try std.testing.expectEqual(a_y, target_of(&store, &graph, main, "w_before"));
    try std.testing.expectEqual(a_y, target_of(&store, &graph, main, "w"));
    try std.testing.expectEqual(a_y, target_of(&store, &graph, main, "w2"));

    const a_inner: Target = .{ .binding = .init(a_file, a_inner_node) };

    try std.testing.expectEqual(a_inner, target_of(&store, &graph, main, "inner"));

    const a_front = store.front_of(a_file);
    const inner_view = a_front.view_as(zig_ast.View, a_inner_node).as_declaration().?.value().?;

    const a_deep: Target = .{
        .binding = .init(a_file, zig_container_member(a_front, inner_view.node, "deep").?),
    };

    try std.testing.expectEqual(a_deep, target_of(&store, &graph, main, "deep"));
    try std.testing.expectEqual(a_deep, target_of(&store, &graph, main, "deep2"));
    try std.testing.expectEqual(a_deep, target_of(&store, &graph, main, "deep3"));

    const a_helper: Target = .{
        .binding = .init(a_file, zig_container_member(a_front, inner_view.node, "helper").?),
    };

    try std.testing.expectEqual(a_helper, target_of(&store, &graph, main, "inner_fn"));

    const color_node = store.declaration_of(a_file, "Color").?;
    const color_view = a_front.view_as(zig_ast.View, color_node).as_declaration().?.value().?;

    const a_red: Target = .{
        .binding = .init(a_file, zig_container_member(a_front, color_view.node, "red").?),
    };

    try std.testing.expectEqual(a_red, target_of(&store, &graph, main, "red"));

    const debug_file = file_test(&store, "debug.zig");

    const debug_assert: Target = .{
        .binding = .init(debug_file, store.declaration_of(debug_file, "assert").?),
    };

    try std.testing.expectEqual(debug_assert, target_of(&store, &graph, main, "assert"));

    const a_byte: Target = .{ .binding = .init(a_file, store.declaration_of(a_file, "Byte").?) };

    try std.testing.expectEqual(a_byte, target_of(&store, &graph, main, "byte_alias"));
    try std.testing.expectEqual(Target.missing, target_of(&store, &graph, main, "nope"));
    try std.testing.expectEqual(Target.unresolved, target_of(&store, &graph, main, "bad"));

    const local_field: Target = .{
        .binding = .init(main, store.declaration_of(main, "local_field").?),
    };
    const mutable: Target = .{
        .binding = .init(main, store.declaration_of(main, "mutable").?),
    };

    try std.testing.expectEqual(local_field, target_of(&store, &graph, main, "local_field"));
    try std.testing.expectEqual(mutable, target_of(&store, &graph, main, "mutable"));
    try std.testing.expectEqual(Target.maybe, target_of(&store, &graph, main, "cycle_a"));
    try std.testing.expect(store.forward_of(main, "deep") != null);
    try std.testing.expectEqual(null, store.forward_of(a_file, "sub"));
}

test "a zig import inside a test or comptime block is an edge" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try zig_store_test(&store, gpa, &.{
        .{
            .name = "cyc_a.zig",
            .source = "const b = @import(\"cyc_b.zig\").value;\npub const value = 1;\n",
        },
        .{
            .name = "cyc_b.zig",
            .source = "const a = @import(\"cyc_a.zig\").value;\npub const value = 2;\n",
        },
        .{ .name = "main.zig", .source = "test {\n    _ = @import(\"t.zig\");\n}\n" },
        .{ .name = "t.zig", .source = "comptime {\n    _ = @import(\"f.zig\");\n}\n" },
        .{ .name = "f.zig", .source = "pub const f = 1;\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 5 });
    defer graph.deinit(gpa);

    try graph.build(&store, PathResolver, &.{});

    var cycles = graph.cycles();
    const cycle = cycles.next().?;
    const rest = cycles.next();

    try std.testing.expectEqual(2, cycle.len);
    try std.testing.expectEqual(null, rest);

    const main: FileID = .of(store.find(std.hash.Fnv1a_64.hash("main.zig")).?);
    const tested: FileID = .of(store.find(std.hash.Fnv1a_64.hash("t.zig")).?);
    const folded: u32 = store.find(std.hash.Fnv1a_64.hash("f.zig")).?;

    try std.testing.expectEqual(1, graph.edges_of(main).len);
    try std.testing.expectEqual(tested.index(), graph.edges_of(main)[0].to.?);
    try std.testing.expectEqual(1, graph.edges_of(tested).len);
    try std.testing.expectEqual(folded, graph.edges_of(tested)[0].to.?);
}

test "a zig import of a zon file resolves to the zon file" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try zig_store_test(&store, gpa, &.{
        .{ .name = "main.zig", .source = "const config = @import(\"config.zon\");\n" },
        .{ .name = "config.zon", .source = ".{ .x = 1 }\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 2 });
    defer graph.deinit(gpa);

    try graph.build(&store, PathResolver, &.{});

    const main: FileID = .of(store.find(std.hash.Fnv1a_64.hash("main.zig")).?);
    const config: FileID = .of(store.find(std.hash.Fnv1a_64.hash("config.zon")).?);

    try std.testing.expectEqual(1, graph.edges_of(main).len);
    try std.testing.expectEqual(config.index(), graph.edges_of(main)[0].to.?);
    try std.testing.expectEqual(.complete, store.structure_of(config).?);
    try std.testing.expectEqual(0, store.diagnostics_of(config).len);
    try std.testing.expectEqual(Language.zig, store.language_of(config));
}

const PythonResolver = struct {
    pub fn resolve(
        resolver: *const PythonResolver,
        specifier: []const u8,
        from: FileID,
        store: *const Store,
    ) ?u32 {
        _ = resolver;
        _ = from;
        assert(specifier.len <= 64);

        var buffer: [72]u8 = undefined;
        const name = std.mem.print(&buffer, "{s}.py", .{specifier}) catch unreachable;

        return store.find(std.hash.Fnv1a_64.hash(name));
    }
};

fn python_store_test(store: *Store, gpa: std.mem.Allocator, sources: []const SourceTest) !void {
    assert(sources.len > 0);
    assert(sources.len < 64);

    var slots: [Language.count][Store.class_count]u32 = @splat(@splat(0));

    slots[@backingInt(Language.python)][Store.Limits.class_of(1_024)] = @intCast(sources.len);

    const limits: Store.Limits = .{
        .file_count_max = @intCast(sources.len),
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

    try store.init(gpa, &limits, .reject);
    errdefer store.deinit(gpa);

    for (sources) |held| {
        const source_type = SourceType.of_path(held.name).?;

        _ = try store.insert(std.hash.Fnv1a_64.hash(held.name), source_type, held.source);
    }
}

fn file_test(store: *const Store, name: []const u8) FileID {
    assert(name.len > 0);
    assert(name.len <= 64);

    return .of(store.find(std.hash.Fnv1a_64.hash(name)).?);
}

test "a python star import rebinds an earlier binding or import" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try python_store_test(&store, gpa, &.{
        .{ .name = "other.py", .source = "x = 2\n" },
        .{ .name = "third.py", .source = "x = 3\n" },
        .{ .name = "rebind_local.py", .source = "x = 1\nfrom other import *\n" },
        .{ .name = "rebind_import.py", .source = "from third import x\nfrom other import *\n" },
        .{ .name = "fallback_local.py", .source = "y = 1\nfrom other import *\n" },
        .{ .name = "local_after.py", .source = "from other import *\nx = 1\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 32, .file_count_max = 6 });
    defer graph.deinit(gpa);

    try graph.build(&store, PythonResolver, &.{});

    const other = file_test(&store, "other.py");
    const other_x: Target = .{ .binding = .init(other, store.declaration_of(other, "x").?) };
    const rebind_local = file_test(&store, "rebind_local.py");
    const rebind_import = file_test(&store, "rebind_import.py");
    const fallback = file_test(&store, "fallback_local.py");
    const local_after = file_test(&store, "local_after.py");

    try std.testing.expectEqual(other_x, target_of(&store, &graph, rebind_local, "x"));
    try std.testing.expectEqual(other_x, target_of(&store, &graph, rebind_import, "x"));

    const fallback_y: Target = .{
        .binding = .init(fallback, store.declaration_of(fallback, "y").?),
    };
    const after_x: Target = .{
        .binding = .init(local_after, store.declaration_of(local_after, "x").?),
    };

    try std.testing.expectEqual(fallback_y, target_of(&store, &graph, fallback, "y"));
    try std.testing.expectEqual(after_x, target_of(&store, &graph, local_after, "x"));
}

test "a python deleted module name resolves to missing" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try python_store_test(&store, gpa, &.{
        .{ .name = "other.py", .source = "x = 9\n" },
        .{ .name = "deleted.py", .source = "x = 1\ndel x\n" },
        .{ .name = "rebound.py", .source = "del x\nx = 2\n" },
        .{ .name = "del_import.py", .source = "from other import x\ndel x\n" },
        .{ .name = "del_star.py", .source = "from other import *\ndel x\n" },
        .{ .name = "star_after_del.py", .source = "del x\nfrom other import *\n" },
        .{ .name = "main_del.py", .source = "from deleted import x\n" },
        .{ .name = "main_reb.py", .source = "from rebound import x\n" },
        .{ .name = "main_imp.py", .source = "from del_import import x\n" },
        .{ .name = "main_star.py", .source = "from del_star import x\n" },
        .{ .name = "main_after.py", .source = "from star_after_del import x\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 32, .file_count_max = 11 });
    defer graph.deinit(gpa);

    try graph.build(&store, PythonResolver, &.{});

    const other = file_test(&store, "other.py");
    const deleted = file_test(&store, "deleted.py");
    const rebound = file_test(&store, "rebound.py");
    const rebound_x: Target = .{ .binding = .init(rebound, store.declaration_of(rebound, "x").?) };

    try std.testing.expectEqual(null, store.declaration_of(deleted, "x"));

    const main_del = file_test(&store, "main_del.py");
    const main_reb = file_test(&store, "main_reb.py");
    const main_imp = file_test(&store, "main_imp.py");
    const main_star = file_test(&store, "main_star.py");
    const main_after = file_test(&store, "main_after.py");

    try std.testing.expectEqual(Target.missing, target_of(&store, &graph, main_del, "x"));
    try std.testing.expectEqual(rebound_x, target_of(&store, &graph, main_reb, "x"));
    try std.testing.expectEqual(Target.missing, target_of(&store, &graph, main_imp, "x"));
    try std.testing.expectEqual(Target.missing, target_of(&store, &graph, main_star, "x"));

    const other_x: Target = .{ .binding = .init(other, store.declaration_of(other, "x").?) };

    try std.testing.expectEqual(other_x, target_of(&store, &graph, main_after, "x"));
}

test "a python star import follows a transitive star import chain" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try python_store_test(&store, gpa, &.{
        .{ .name = "other.py", .source = "x = 1\n_secret = 2\n" },
        .{ .name = "narrow.py", .source = "__all__ = ['pub']\npub = 1\nhidden = 2\n" },
        .{ .name = "mid.py", .source = "from other import *\n" },
        .{ .name = "mid_all.py", .source = "from narrow import *\n" },
        .{ .name = "m.py", .source = "from mid import *\n" },
        .{ .name = "m_fall.py", .source = "z = 7\nfrom mid import *\n" },
        .{ .name = "m_all.py", .source = "from mid_all import *\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 32, .file_count_max = 7 });
    defer graph.deinit(gpa);

    try graph.build(&store, PythonResolver, &.{});

    const other = file_test(&store, "other.py");
    const narrow = file_test(&store, "narrow.py");
    const file_module = file_test(&store, "m.py");
    const m_fall = file_test(&store, "m_fall.py");
    const m_all = file_test(&store, "m_all.py");
    const other_x: Target = .{ .binding = .init(other, store.declaration_of(other, "x").?) };
    const narrow_pub: Target = .{ .binding = .init(narrow, store.declaration_of(narrow, "pub").?) };
    const fall_z: Target = .{ .binding = .init(m_fall, store.declaration_of(m_fall, "z").?) };

    try std.testing.expectEqual(other_x, target_of(&store, &graph, file_module, "x"));
    try std.testing.expectEqual(Target.missing, target_of(&store, &graph, file_module, "_secret"));
    try std.testing.expectEqual(Target.missing, target_of(&store, &graph, file_module, "absent"));
    try std.testing.expectEqual(fall_z, target_of(&store, &graph, m_fall, "z"));
    try std.testing.expectEqual(narrow_pub, target_of(&store, &graph, m_all, "pub"));
    try std.testing.expectEqual(Target.missing, target_of(&store, &graph, m_all, "hidden"));
}

test "a python star import cycle answers maybe" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try python_store_test(&store, gpa, &.{
        .{ .name = "a.py", .source = "from b import *\n" },
        .{ .name = "b.py", .source = "from a import *\n" },
        .{ .name = "m.py", .source = "from a import *\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 16, .file_count_max = 3 });
    defer graph.deinit(gpa);

    try graph.build(&store, PythonResolver, &.{});

    const file_module = file_test(&store, "m.py");

    try std.testing.expectEqual(Target.maybe, target_of(&store, &graph, file_module, "x"));
}

test "a python star import from a module with mutated __all__ answers maybe" {
    const gpa = std.testing.allocator;
    var store: Store = undefined;

    try python_store_test(&store, gpa, &.{
        .{
            .name = "sub.py",
            .source = "x = 1\ny = 2\n__all__ = ['x']\n__all__[0] = 'y'\n",
        },
        .{
            .name = "iadd.py",
            .source = "x = 1\ny = 2\n__all__ = ['x']\n__all__.__iadd__(['y'])\n",
        },
        .{
            .name = "glob.py",
            .source = "x = 1\ny = 2\n__all__ = ['x']\n" ++
                "def f():\n    global __all__\n    __all__ = ['y']\n",
        },
        .{ .name = "unpack.py", .source = "x = 1\ny = 2\n__all__, z = ['y'], 0\n" },
        .{ .name = "del_idx.py", .source = "x = 1\ny = 2\n__all__ = ['x', 'y']\ndel __all__[0]\n" },
        .{
            .name = "cond_rm.py",
            .source = "x = 1\ny = 2\n__all__ = ['x', 'y']\nif False:\n    __all__.remove('y')\n",
        },
        .{ .name = "m_sub.py", .source = "from sub import *\n" },
        .{ .name = "m_iadd.py", .source = "from iadd import *\n" },
        .{ .name = "m_glob.py", .source = "from glob import *\n" },
        .{ .name = "m_unpack.py", .source = "from unpack import *\n" },
        .{ .name = "m_del.py", .source = "from del_idx import *\n" },
        .{ .name = "m_cond.py", .source = "from cond_rm import *\n" },
    });

    defer store.deinit(gpa);

    var graph: Graph = try .init(gpa, .{ .edge_count_max = 32, .file_count_max = 12 });
    defer graph.deinit(gpa);

    try graph.build(&store, PythonResolver, &.{});

    const files = [_][]const u8{
        "m_sub.py",
        "m_iadd.py",
        "m_glob.py",
        "m_unpack.py",
        "m_del.py",
        "m_cond.py",
    };

    for (files) |name| {
        const file = file_test(&store, name);

        try std.testing.expectEqual(Target.maybe, target_of(&store, &graph, file, "y"));
    }
}

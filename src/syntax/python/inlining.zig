const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const ClassCell = @import("outer.zig").ClassCell;
const Kind = @import("kind.zig").Kind;
const NameQuery = @import("outer.zig").NameQuery;
const Rules = @import("semantic.zig").Rules;
const ScopeKind = @import("semantic.zig").ScopeKind;
const Semantic = @import("semantic.zig").Semantic;
const SemanticInput = @import("semantic.zig").SemanticInput;
const Separators = @import("visit_order.zig").Separators;
const Tree = @import("../tree.zig").TreeType(Kind);
const View = @import("ast.zig").View;
const VisitOrder = @import("visit_order.zig").VisitOrder;
const chain_note = @import("semantic.zig").chain_note;
const identifier = @import("identifier.zig");
const is_augmented_target = @import("semantic_support.zig").is_augmented_target;
const none = @import("../semantic.zig").none;
const outer = @import("outer.zig");
const scope_depth_max = @import("semantic.zig").scope_depth_max;
const sort = @import("../../stdx.zig").sort;
const spelling_of = @import("semantic.zig").spelling_of;
const Binding = Semantic.Binding;
const Reference = Semantic.Reference;

pub const Inlining = struct {
    blocks: ArrayType(Block),
    comprehensions: ArrayType(Comprehension),
    names: ArrayType(Name),
    roots: ArrayType(u32),
    touched: ArrayType(u32),

    pub fn init(
        inlining: *Inlining,
        gpa: std.mem.Allocator,
        limits: *const Semantic.Limits,
    ) std.mem.Allocator.Error!void {
        assert(limits.binding_count_max > 0);
        assert(limits.binding_count_max < capture_free_missing);
        assert(limits.scope_count_max > 0);
        assert(limits.scope_count_max <= scope_count_limit);

        const block_count_max = limits.scope_count_max * blocks_per_scope;

        inlining.blocks = try .init(gpa, block_count_max);
        errdefer inlining.blocks.deinit(gpa);

        inlining.comprehensions = try .init(gpa, limits.scope_count_max);
        errdefer inlining.comprehensions.deinit(gpa);

        inlining.names = try .init(gpa, limits.binding_count_max + class_cell_count);
        errdefer inlining.names.deinit(gpa);

        inlining.roots = try .init(gpa, limits.scope_count_max);
        errdefer inlining.roots.deinit(gpa);

        inlining.touched = try .init(gpa, block_count_max);

        assert(inlining.blocks.capacity() == inlining.touched.capacity());
        assert(inlining.names.empty());
    }

    pub fn deinit(inlining: *Inlining, gpa: std.mem.Allocator) void {
        assert(inlining.blocks.capacity() == inlining.touched.capacity());
        assert(inlining.touched.empty());

        inlining.touched.deinit(gpa);
        inlining.roots.deinit(gpa);
        inlining.names.deinit(gpa);
        inlining.comprehensions.deinit(gpa);
        inlining.blocks.deinit(gpa);
        inlining.* = undefined;
    }

    pub fn clear(inlining: *Inlining) void {
        assert(inlining.touched.empty());

        inlining.blocks.clear();
        inlining.comprehensions.clear();
        inlining.names.clear();
        inlining.roots.clear();

        assert(inlining.blocks.empty());
        assert(inlining.names.empty());
    }
};

const Annex = union(enum) {
    none,
    root: u32,
    unevaluated,
    variable,
};

const Arrival = struct {
    capture: u32,
    class: u32,
    is_direct: bool,
    is_hosted: bool,
};

const Block = struct {
    container: u32,
    is_inlined: bool,
    state: State,
};

const ClassPosition = struct {
    class: u32,
    position: u32,
};

const ClassRule = packed struct(u8) {
    is_dropped: bool = false,
    is_filled: bool = false,
    is_kept_below: bool = false,
    is_masked: bool = true,
    is_owned: bool = false,
    padding: u3 = 0,
};

const Comprehension = struct {
    node: u32,
    scope: u32,

    fn opens_ahead(node: u32, held: Comprehension) bool {
        assert(node < none);
        assert(held.scope > 0);

        return held.node < node;
    }
};

const Name = struct {
    binding: u32,
    cell: ?ClassCell,
    hash: u32,
    reference: u32,

    fn is_hashed_below(hash: u32, name: Name) bool {
        assert(name.binding != none or name.cell != null);

        return name.hash < hash;
    }

    fn precedes(context: void, left: Name, right: Name) bool {
        _ = context;
        assert(left.binding != none or left.cell != null);
        assert(right.binding != none or right.cell != null);

        if (left.hash != right.hash) return left.hash < right.hash;
        return left.binding < right.binding;
    }
};

const Own = enum {
    absent,
    free,
    global,
    local,
    read,
};

const Place = struct {
    annex: Annex,
    class: u32,
};

const Present = struct {
    type_parameters: bool,
    walruses: bool,

    fn of(bindings: []const Binding) Present {
        assert(bindings.len <= std.math.maxInt(u32));

        var present: Present = .{ .type_parameters = false, .walruses = false };

        for (bindings) |*held| {
            assert(held.name.length > 0);

            present.type_parameters = present.type_parameters or held.kind == .type_parameter;
            present.walruses = present.walruses or held.kind == .named;
        }

        return present;
    }
};

const Site = struct {
    block: u32,
    class: u32,
    container: u32,
    position: u32,
};

const State = struct {
    cell_supplier: u32 = none,
    entry_first: u32 = none,
    is_bound: bool = false,
    is_cell_needed: bool = false,
    is_free: bool = false,
    is_free_in_child: bool = false,
    is_rest_free: bool = false,
    is_rest_free_in_child: bool = false,
    is_touched: bool = false,
    own: Own = .absent,
    rule: ClassRule = .{},
    supplier: u32 = none,
    symbol: Symbol = .absent,
    visible_first: u32 = none,

    fn entry_merge(state: *State, entry: *const State) void {
        assert(state.symbol == .absent);
        assert(entry.symbol != .absent);

        if (state.own != .absent) return state.rest_note(entry);

        const is_dropped = state.rule.is_dropped and entry.symbol == .free;

        state.is_free = state.is_free or entry.is_free_above(state.rule);
        state.supplier = entry.supplier;
        state.symbol = if (is_dropped) .global else entry.symbol;

        assert(state.is_variable() == (state.supplier != none));
    }

    fn is_free_above(entry: *const State, rule: ClassRule) bool {
        assert(entry.is_touched);
        assert(entry.symbol != .absent);

        if (!entry.is_free) return false;
        if (!rule.is_dropped) return true;
        if (entry.symbol != .free) return true;
        return rule.is_kept_below and entry.is_free_in_child;
    }

    fn free_note(state: *State) void {
        assert(state.is_touched);
        assert(state.own != .global);

        state.is_free = true;
        state.is_free_in_child = true;
    }

    fn visible_settle(state: *State) void {
        assert(state.is_touched);
        assert(state.visible_first != none);

        if (state.rule.is_owned) {
            state.is_cell_needed = true;
        } else {
            state.free_note();
        }
    }

    fn rest_note(state: *State, entry: *const State) void {
        assert(entry.is_touched);
        assert(entry.symbol != .absent);

        if (!entry.is_free_above(state.rule)) return;

        state.is_rest_free = true;
        state.is_rest_free_in_child = state.is_rest_free_in_child or entry.is_free_in_child;
    }

    fn cell_settle(state: *State) void {
        assert(state.rule.is_owned);
        assert(state.is_touched);

        state.is_cell_needed = state.is_cell_needed or state.is_free or state.is_rest_free;
        state.is_free = false;
        state.is_rest_free = false;
    }

    fn own_settle(state: *State) void {
        assert(state.is_touched);
        if (state.own != .absent) assert(state.symbol == .absent);

        switch (state.own) {
            .absent => {},
            .free => {
                state.is_free = true;
                state.symbol = .free;
            },
            .global => state.symbol = .global,
            .local => state.symbol = .local,
            .read => {
                state.is_free = state.is_free or state.is_bound;
                state.symbol = if (state.is_bound) .free else .global;
            },
        }
    }

    fn free_settle(state: *State, kind: ScopeKind) void {
        const is_absorbed = state.is_variable() and kind != .class;

        const is_rest_free = if (is_absorbed)
            state.is_rest_free_in_child
        else
            state.is_rest_free;

        assert(state.is_touched);
        if (state.own != .absent) assert(state.symbol != .absent);

        state.is_free = state.is_free or is_rest_free;

        if (state.symbol == .absent) {
            if (state.is_free) state.symbol = .free;

            return;
        }

        if (state.symbol != .local) return;
        if (kind == .class) return;

        const is_cell = state.is_free or state.cell_supplier != none;
        if (is_cell) state.symbol = .cell;

        state.is_free = false;
    }

    fn entry_capture(state: *const State) ?u32 {
        assert(state.is_touched);
        assert(state.rule.is_dropped);

        const is_filled = state.rule.is_filled and state.is_cell_needed;

        return switch (state.symbol) {
            .absent => unreachable,
            .cell => if (is_filled) capture_cell else state.supplier,
            .free => null,
            .global, .local => capture_global,
        };
    }

    fn is_variable(state: *const State) bool {
        const result = state.symbol == .cell or state.symbol == .local;

        if (result) assert(state.own == .absent or state.own == .local);
        if (state.own == .local) assert(result or state.symbol == .absent);

        return result;
    }
};

const Symbol = enum {
    absent,
    cell,
    free,
    global,
    local,
};

pub const capture_cell: u32 = none - 1;
pub const capture_class: u32 = none - 2;
pub const capture_global: u32 = none - 3;
const capture_cell_missing: u32 = none - 4;
const capture_free_missing: u32 = none - 5;
const block_depth_max: u32 = (scope_depth_max + 1) * blocks_per_scope;
const blocks_per_scope: u32 = 2;
const class_cell_count: u32 = @typeInfo(ClassCell).@"enum".field_names.len;
const scope_count_limit: u32 = 1 << 24;

comptime {
    assert(scope_count_limit <= @divFloor(std.math.maxInt(u32), blocks_per_scope * 2));
    assert(@sizeOf(Block) <= 36);
    assert(@sizeOf(Name) == 16);
}

pub fn captures_find(semantic: *Semantic, input: *const SemanticInput) error{Truncated}!void {
    assert(input.scoping == .block);
    assert(semantic.reference_first.empty());
    assert(semantic.reference_next.empty());

    if (input.stub) return;
    if (!input.tree.diagnostics.empty()) return;

    const inlining = &semantic.extension.inlining;
    var separators: Separators = .{};

    const pass: Pass = .{
        .inlining = inlining,
        .is_inlining = input.version.at_least(.py312),
        .is_lazy = input.version.at_least(.py314),
        .is_postponed = semantic.extension.has_future_annotations,
        .order = .{
            .raw = input.raw,
            .separators = &separators,
            .source = input.source,
            .stage = .symtable,
            .tokens = input.tokens,
            .tree = input.tree,
            .version = input.version,
        },
        .semantic = semantic,
        .source = input.source,
        .tree = input.tree,
    };

    pass.names_gather();

    if (inlining.names.empty()) return;

    pass.blocks_gather();

    pass.bindings_link();
    defer semantic.reference_first.clear();

    pass.references_link();

    for (inlining.names.const_slice()) |*name| pass.name_resolve(name);

    try pass.walruses_move();
}

const Pass = struct {
    inlining: *Inlining,
    is_inlining: bool,
    is_lazy: bool,
    is_postponed: bool,
    order: VisitOrder,
    semantic: *Semantic,
    source: []const u8,
    tree: *const Tree,

    fn names_gather(pass: *const Pass) void {
        const bindings = pass.semantic.binding_slice();
        const names = &pass.inlining.names;

        assert(names.empty());

        const present: Present = .of(bindings);

        for (bindings, 0..) |*held, index| {
            const is_named = switch (held.kind) {
                .comprehension_variable => pass.is_candidate(held, present),
                .type_parameter => pass.is_class_shared(held),
                else => false,
            };

            if (!is_named) continue;

            names.push(.{
                .binding = @intCast(index),
                .cell = null,
                .hash = held.name_hash,
                .reference = none,
            });
        }

        if (pass.is_inlining) pass.class_cells_gather();

        sort.unstable(Name, names.slice(), void, {}, Name.precedes);
        pass.names_unite();

        assert(names.count() <= bindings.len + class_cell_count);
    }

    fn is_candidate(pass: *const Pass, held: *const Binding, present: Present) bool {
        assert(held.kind == .comprehension_variable);

        const query: NameQuery = .{ .name = pass.spelling(held), .source = pass.source };

        if (present.walruses) {
            if (pass.is_nameable_by_walrus(&query, held.scope)) return true;
        }

        if (!pass.is_inlining) return false;
        if (ClassCell.of(query.name) != null) return true;
        return pass.is_mergeable(&query, held.scope, present);
    }

    fn is_class_shared(pass: *const Pass, held: *const Binding) bool {
        assert(held.kind == .type_parameter);
        assert(pass.semantic.scope_at(held.scope).kind == .type);

        if (!pass.is_inlining) return false;

        const class = outer.enclosing_class_of(pass.semantic, held.scope) orelse return false;
        const query: NameQuery = .{ .name = pass.spelling(held), .source = pass.source };

        return pass.own_in(&query, class) == .local;
    }

    fn is_nameable_by_walrus(pass: *const Pass, query: *const NameQuery, start: u32) bool {
        assert(start < pass.semantic.scope_count());
        assert(query.name.len > 0);
        assert(pass.semantic.scope_at(start).kind == .comprehension);

        var scope = start;

        for (0..scope_depth_max + 1) |_| {
            const held = pass.semantic.scope_at(scope);

            switch (held.kind) {
                .class, .type, .type_alias => return false,
                .comprehension => {},
                .function, .lambda, .module => return switch (pass.own_in(query, scope)) {
                    .absent => false,
                    .free, .global, .local => true,
                    .read => unreachable,
                },
            }

            scope = held.parent;
        }

        return false;
    }

    fn is_mergeable(
        pass: *const Pass,
        query: *const NameQuery,
        start: u32,
        present: Present,
    ) bool {
        assert(start < pass.semantic.scope_count());
        assert(pass.is_inlining);

        const comprehension = pass.semantic.scope_at(start);

        assert(comprehension.kind == .comprehension);

        if (pass.tree.kind_at(comprehension.node) == .generator_exp) return false;

        if (pass.own_in(query, comprehension.parent) != .absent) {
            const annex = pass.annex_of(.{
                .node = comprehension.node,
                .scope = comprehension.parent,
            });

            if (annex == .none) return false;
        }

        var scope = comprehension.parent;

        for (0..scope_depth_max + 1) |_| {
            const enclosing = pass.semantic.scope_at(scope);

            switch (enclosing.kind) {
                .class => if (present.type_parameters) return true,
                .comprehension, .function, .lambda, .type, .type_alias => {
                    switch (pass.own_in(query, scope)) {
                        .absent, .free => {},
                        .global => return false,
                        .local => return true,
                        .read => unreachable,
                    }
                },
                .module => return false,
            }

            scope = enclosing.parent;
        }

        return false;
    }

    fn class_cells_gather(pass: *const Pass) void {
        const names = &pass.inlining.names;
        var cells: std.EnumSet(ClassCell) = .empty;

        assert(pass.is_inlining);

        if (pass.is_class_dictionary_bound()) cells.insert(.classdict);

        pass.class_cells_note(&cells);

        for (std.enums.values(ClassCell)) |cell| {
            if (!cells.contains(cell)) continue;

            names.push(.{
                .binding = none,
                .cell = cell,
                .hash = identifier.hash(cell.text()),
                .reference = none,
            });
        }

        assert(names.count() >= cells.count());
    }

    fn class_cells_note(pass: *const Pass, cells: *std.EnumSet(ClassCell)) void {
        assert(pass.is_inlining);
        assert(cells.count() <= 1);

        const is_hosted = for (pass.semantic.scope_slice()) |*scope| {
            if (scope.kind != .class) continue;
            if (scope.extension.has_inlined) break true;
        } else false;

        if (!is_hosted) return;

        for (pass.semantic.reference_slice()) |*reference| {
            if (reference.context != .load) continue;
            if (!pass.is_class_hosted(reference.scope)) continue;

            const cell = if (pass.is_super_use(reference))
                ClassCell.class
            else
                ClassCell.of(pass.spelling(reference)) orelse continue;

            cells.insert(cell);
        }
    }

    fn is_class_dictionary_bound(pass: *const Pass) bool {
        const cell: ClassCell = .classdict;
        const hash = identifier.hash(cell.text());

        assert(pass.is_inlining);

        if (!cell.is_masked(pass.order.version)) return false;

        return for (pass.semantic.binding_slice()) |*held| {
            if (held.name_hash != hash) continue;
            if (pass.semantic.scope_at(held.scope).kind != .class) continue;
            if (ClassCell.of(pass.spelling(held)) == cell) break true;
        } else false;
    }

    fn is_class_hosted(pass: *const Pass, start: u32) bool {
        assert(start < pass.semantic.scope_count());

        var scope = start;

        for (0..scope_depth_max + 1) |_| {
            const held = pass.semantic.scope_at(scope);

            switch (held.kind) {
                .class, .function, .module, .type, .type_alias => return false,
                .comprehension, .lambda => {},
            }

            assert(held.parent < scope);

            if (pass.semantic.scope_at(held.parent).kind == .class) {
                return held.extension.inlined_host != none;
            }

            scope = held.parent;
        }

        return false;
    }

    fn is_super_use(pass: *const Pass, reference: *const Reference) bool {
        assert(reference.node < pass.tree.count());
        assert(reference.scope < pass.semantic.scope_count());

        if (reference.context != .load) return false;
        if (!identifier.equal(pass.spelling(reference), "super")) return false;
        if (pass.semantic.scope_at(reference.scope).kind == .class) return false;
        return !is_augmented_target(pass.tree, reference.node);
    }

    fn names_unite(pass: *const Pass) void {
        const names = &pass.inlining.names;
        const held = names.slice();
        var kept: u32 = 0;

        for (0..held.len) |position| {
            const name = held[position];
            if (pass.is_known(held[0..kept], &name)) continue;

            held[kept] = name;
            kept += 1;
        }

        assert(kept <= held.len);

        names.truncate(kept);

        assert(names.count() == kept);
    }

    fn is_known(pass: *const Pass, names: []const Name, name: *const Name) bool {
        assert(names.len < pass.inlining.names.count());

        const text = pass.query_of(name).name;
        var position = names.len;

        assert(text.len > 0);

        for (0..names.len) |_| {
            position -= 1;

            const other = &names[position];

            assert(other.hash <= name.hash);

            if (other.hash != name.hash) return false;
            if (identifier.equal(pass.query_of(other).name, text)) return true;
        }

        return false;
    }

    fn blocks_gather(pass: *const Pass) void {
        const blocks = &pass.inlining.blocks;
        const comprehensions = &pass.inlining.comprehensions;
        const scopes = pass.semantic.scope_slice();

        assert(blocks.empty());
        assert(comprehensions.empty());

        for (scopes) |*scope| {
            blocks.push(.{ .container = scope.parent, .is_inlined = false, .state = .{} });
        }

        for (scopes, 0..) |*scope, position| {
            const index: u32 = @intCast(position);

            switch (scope.kind) {
                .class, .function, .module, .type, .type_alias => {},
                .comprehension => {
                    comprehensions.push(.{ .node = scope.node, .scope = index });
                    pass.block_place(index);
                },
                .lambda => pass.block_place(index),
            }
        }

        assert(blocks.count() == scopes.len + pass.inlining.roots.count());
    }

    fn block_place(pass: *const Pass, scope: u32) void {
        assert(scope < pass.semantic.scope_count());

        const held = pass.semantic.scope_at(scope);
        const parent = pass.semantic.scope_at(held.parent);
        const is_inside = parent.kind == .comprehension or parent.kind == .lambda;
        const is_listed = pass.tree.kind_at(held.node) != .generator_exp;
        const is_inlinable = pass.is_inlining and is_listed and held.kind == .comprehension;

        assert(held.kind == .comprehension or held.kind == .lambda);
        assert(held.parent < scope);

        if (is_inside) {
            const is_evaluated = pass.block_at(held.parent).container != none;
            const block = pass.block_at(scope);

            block.container = if (is_evaluated) held.parent else none;
            block.is_inlined = is_evaluated and is_inlinable;

            return;
        }

        const place = pass.place_of(.{ .node = held.node, .scope = held.parent });

        const container = switch (place.annex) {
            .none, .variable => held.parent,
            .root => |root| if (place.class == none)
                pass.root_note(.{ .container = pass.root_container_of(held.parent), .root = root })
            else
                pass.root_container_of(held.parent),
            .unevaluated => none,
        };

        const is_merged = container != none and place.class == none;
        const block = pass.block_at(scope);

        block.container = container;
        block.is_inlined = is_merged and is_inlinable;
    }

    fn place_of(pass: *const Pass, options: struct { node: u32, scope: u32 }) Place {
        assert(options.node < pass.tree.count());
        assert(options.scope < pass.semantic.scope_count());

        const scope = options.scope;
        const annex = pass.annex_of(.{ .node = options.node, .scope = scope });

        const class = switch (pass.semantic.scope_at(scope).kind) {
            .class => if (annex == .none) none else scope,
            .comprehension, .function, .lambda, .module => none,
            .type, .type_alias => outer.enclosing_class_of(pass.semantic, scope) orelse none,
        };

        assert(class == none or class <= scope);
        if (annex == .variable) assert(class == scope or scope == 0);

        return .{ .annex = annex, .class = class };
    }

    fn annex_of(pass: *const Pass, options: struct { node: u32, scope: u32 }) Annex {
        assert(options.node < pass.tree.count());
        assert(options.scope < pass.semantic.scope_count());

        const kind = pass.semantic.scope_at(options.scope).kind;

        switch (kind) {
            .class, .function, .module, .type, .type_alias => {},
            .comprehension, .lambda => return .none,
        }

        var held = pass.tree.rise_of(options.node).top;

        for (0..pass.tree.count()) |_| {
            const parent = pass.tree.parent_of(held) orelse return .none;

            switch (pass.tree.kind_at(parent)) {
                .ann_assign => return pass.annex_of_variable(held, kind),
                .arg => return pass.annex_of_function(pass.tree.parent_of(parent)),
                .async_function_def, .function_def => {
                    if (pass.tree.kind_at(held) == .block) return .none;

                    const arguments = pass.view_of(parent).child_first_of(.arguments);

                    return pass.annex_of_function(if (arguments) |view| view.index() else null);
                },
                .comprehension,
                .dict_comp,
                .generator_exp,
                .lambda,
                .list_comp,
                .set_comp,
                => held = pass.tree.rise_of(parent).top,
                .param_spec, .type_var, .type_var_tuple => return .{ .root = held },
                else => return .none,
            }
        }

        return .none;
    }

    fn annex_of_variable(pass: *const Pass, child: u32, kind: ScopeKind) Annex {
        assert(child < pass.tree.count());

        const statement = pass.tree.parent_of(child).?;

        assert(pass.tree.kind_at(statement) == .ann_assign);
        assert(kind != .comprehension);

        if (pass.annotation_of(statement) != child) return .none;
        if (pass.is_postponed) return .unevaluated;
        if (!pass.is_lazy) return .none;
        return if (kind == .function) .unevaluated else .variable;
    }

    fn annex_of_function(pass: *const Pass, arguments: ?u32) Annex {
        const root = arguments orelse return .none;

        assert(root < pass.tree.count());

        if (pass.tree.kind_at(root) != .arguments) return .none;
        if (pass.is_postponed) return .unevaluated;
        if (!pass.is_lazy) return .none;
        return .{ .root = root };
    }

    fn annotation_of(pass: *const Pass, statement: u32) ?u32 {
        assert(pass.tree.kind_at(statement) == .ann_assign);

        const target = pass.tree.child_first_of(statement) orelse return null;

        assert(target > statement);

        return pass.tree.sibling_next_of(target);
    }

    fn root_note(pass: *const Pass, options: struct { container: u32, root: u32 }) u32 {
        const roots = &pass.inlining.roots;
        const scope_count = pass.semantic.scope_count();

        assert(options.container < scope_count);
        assert(options.root < pass.tree.count());

        const last = if (roots.empty()) null else roots.get(roots.count() - 1);

        if (last != options.root) {
            if (last) |root| assert(root < options.root);

            roots.push(options.root);

            pass.inlining.blocks.push(.{
                .container = options.container,
                .is_inlined = false,
                .state = .{},
            });
        }

        const block = scope_count + roots.count() - 1;

        assert(pass.block_at(block).container == options.container);

        return block;
    }

    fn root_container_of(pass: *const Pass, scope: u32) u32 {
        assert(scope < pass.semantic.scope_count());

        const held = pass.semantic.scope_at(scope);

        assert(held.kind != .comprehension);
        assert(held.kind != .lambda);

        if (held.kind != .type_alias) return scope;

        assert(pass.semantic.scope_at(held.parent).kind == .type);

        return held.parent;
    }

    fn root_block_of(pass: *const Pass, root: u32) u32 {
        const roots = pass.inlining.roots.const_slice();

        assert(root < pass.tree.count());

        const index = std.sort.partitionPoint(u32, roots, root, is_below);

        assert(index <= roots.len);

        if (index == roots.len) return none;
        if (roots[index] != root) return none;

        const block = pass.semantic.scope_count() + @as(u32, @intCast(index));

        assert(block < pass.inlining.blocks.count());

        return block;
    }

    fn bindings_link(pass: *const Pass) void {
        const bindings = pass.semantic.binding_slice();
        const links = &pass.semantic.reference_first;

        assert(links.empty());

        for (bindings) |_| links.push(none);

        const held_links = links.slice();

        for (bindings, 0..) |*held, index| {
            switch (held.kind) {
                .comprehension_variable, .named, .nonlocal => {},
                else => continue,
            }

            const name = pass.name_of(held) orelse continue;
            if (name.binding == none) name.binding = @intCast(index);
            if (name.binding == index) continue;

            held_links[index] = held_links[name.binding];
            held_links[name.binding] = @intCast(index);
        }

        assert(links.count() == bindings.len);
    }

    fn references_link(pass: *const Pass) void {
        const links = &pass.semantic.reference_next;
        const references = pass.semantic.reference_slice();

        assert(links.empty());

        for (references, 0..) |*reference, index| {
            const name = pass.name_of(reference) orelse {
                links.push(none);

                continue;
            };

            links.push(name.reference);
            name.reference = @intCast(index);
        }

        assert(links.count() == references.len);
    }

    fn name_of(pass: *const Pass, held: anytype) ?*Name {
        const names = pass.inlining.names.slice();

        assert(held.name.length > 0);

        const start = std.sort.partitionPoint(Name, names, held.name_hash, Name.is_hashed_below);

        assert(start <= names.len);

        for (names[start..]) |*name| {
            if (name.hash != held.name_hash) return null;
            if (identifier.equal(pass.query_of(name).name, pass.spelling(held))) return name;
        }

        return null;
    }

    fn query_of(pass: *const Pass, name: *const Name) NameQuery {
        if (name.cell) |cell| return .{ .name = cell.text(), .source = pass.source };

        const held = pass.semantic.at(name.binding);

        assert(held.name_hash == name.hash);
        assert(held.kind == .comprehension_variable or held.kind == .type_parameter);

        return .{ .name = pass.spelling(&held), .source = pass.source };
    }

    fn spelling(pass: *const Pass, held: anytype) []const u8 {
        assert(held.name.length > 0);

        const text = spelling_of(pass.semantic, pass.source, held);

        assert(text.len > 0);
        assert(text.len <= std.math.maxInt(u32));

        return text;
    }

    fn name_resolve(pass: *const Pass, name: *const Name) void {
        const query = pass.query_of(name);
        const cell = if (pass.is_inlining) ClassCell.of(query.name) else null;
        const touched = &pass.inlining.touched;

        assert(touched.empty());

        pass.bindings_note(&query, name.binding);
        pass.references_note(&query, name.reference);

        if (cell) |held| {
            switch (held) {
                .class => pass.supers_note(&query),
                .classdict => {
                    pass.annotations_note(&query);
                    pass.type_scopes_note(&query);
                },
                .conditional_annotations => pass.conditional_annotations_note(&query),
            }
        }

        sort.unstable(u32, touched.slice(), *const Pass, pass, is_settled_ahead);

        for (touched.const_slice()) |block| pass.block_settle(block);

        pass.references_capture(&query, name.reference);
        pass.walruses_capture(name.binding);

        if (cell == .class) pass.supers_capture(&query);
        if (cell == .classdict) pass.type_scopes_settle();

        for (touched.const_slice()) |block| pass.block_at(block).state = .{};

        touched.clear();
    }

    fn is_settled_ahead(pass: *const Pass, left: u32, right: u32) bool {
        assert(left < pass.inlining.blocks.count());
        assert(right < pass.inlining.blocks.count());

        return pass.depth_key_of(left) > pass.depth_key_of(right);
    }

    fn depth_key_of(pass: *const Pass, block: u32) u32 {
        const scope_count = pass.semantic.scope_count();

        assert(block < pass.inlining.blocks.count());

        const is_scope = block < scope_count;
        const scope = if (is_scope) block else pass.block_at(block).container;

        assert(scope < scope_count);

        return scope * 2 + @intFromBool(!is_scope);
    }

    fn bindings_note(pass: *const Pass, query: *const NameQuery, first: u32) void {
        const links = pass.semantic.reference_first.const_slice();

        if (first != none) assert(first < links.len);

        var index = first;

        for (0..links.len) |_| {
            if (index == none) break;

            const held = pass.semantic.at(index);

            switch (held.kind) {
                .comprehension_variable => pass.variable_note(query, .{
                    .binding = index,
                    .scope = held.scope,
                }),
                .named => pass.walrus_note(query, held.node),
                .nonlocal => pass.nonlocal_note(query, held.scope),
                .type_parameter => {},
                else => unreachable,
            }

            index = links[index];
        }

        assert(index == none);
    }

    fn variable_note(
        pass: *const Pass,
        query: *const NameQuery,
        variable: struct { binding: u32, scope: u32 },
    ) void {
        assert(variable.binding < pass.semantic.count());
        assert(variable.scope < pass.semantic.scope_count());

        const state = pass.block_touch(query, variable.scope);

        assert(state.own == .local);

        state.supplier = @min(state.supplier, variable.binding);

        var block = variable.scope;

        for (0..block_depth_max) |_| {
            const held = pass.block_at(block);
            if (!held.is_inlined) break;

            block = held.container;
            _ = pass.block_touch(query, block);
        }

        assert(!pass.block_at(block).is_inlined);
    }

    fn nonlocal_note(pass: *const Pass, query: *const NameQuery, scope: u32) void {
        assert(scope < pass.semantic.scope_count());
        assert(query.name.len > 0);

        const container = pass.block_at(scope).container;

        if (container == none) return;

        assert(container < scope);

        _ = pass.block_touch(query, scope);
        _ = pass.is_owned_above(query, container);
    }

    fn walrus_note(pass: *const Pass, query: *const NameQuery, node: u32) void {
        assert(node < pass.tree.count());

        const comprehension = pass.comprehension_of(node) orelse return;
        const state = pass.block_touch(query, comprehension);
        if (state.own != .absent) return;

        var block = comprehension;

        for (0..block_depth_max) |_| {
            if (pass.kind_of(block) != .comprehension) break;

            const container = pass.block_at(block).container;
            if (container == none) return;

            block = container;
            _ = pass.block_touch(query, block);
        }

        assert(block != comprehension);
        assert(pass.kind_of(block) != .comprehension);

        const is_global = block == 0 or pass.block_at(block).state.own == .global;

        state.own = if (is_global) .global else .free;
    }

    fn comprehension_of(pass: *const Pass, node: u32) ?u32 {
        assert(node < pass.tree.count());

        var held = pass.tree.rise_of(node).top;

        for (0..pass.tree.count()) |_| {
            const parent = pass.tree.parent_of(held) orelse return null;

            switch (pass.tree.kind_at(parent)) {
                .comprehension => return pass.comprehension_at(pass.tree.parent_of(parent).?),
                .dict_comp,
                .generator_exp,
                .list_comp,
                .set_comp,
                => return pass.comprehension_at(parent),
                .lambda => {
                    if (pass.tree.sibling_next_of(held) == null) return null;

                    held = pass.tree.rise_of(parent).top;
                },
                else => return null,
            }
        }

        return null;
    }

    fn comprehension_at(pass: *const Pass, node: u32) u32 {
        const held = pass.inlining.comprehensions.const_slice();
        const index = std.sort.partitionPoint(Comprehension, held, node, Comprehension.opens_ahead);

        assert(index < held.len);
        assert(held[index].node == node);

        return held[index].scope;
    }

    fn references_note(pass: *const Pass, query: *const NameQuery, first: u32) void {
        const links = pass.semantic.reference_next.const_slice();
        const references = pass.semantic.reference_slice();

        assert(links.len == references.len);
        if (first != none) assert(first < links.len);

        var index = first;

        for (0..links.len) |_| {
            if (index == none) break;

            pass.reference_note(query, &references[index]);
            index = links[index];
        }

        assert(index == none);
    }

    fn supers_note(pass: *const Pass, query: *const NameQuery) void {
        assert(query.name.len > 0);
        assert(ClassCell.of(query.name) == .class);

        for (pass.semantic.reference_slice()) |*reference| {
            if (pass.is_super_use(reference)) pass.reference_note(query, reference);
        }
    }

    fn supers_capture(pass: *const Pass, query: *const NameQuery) void {
        assert(query.name.len > 0);
        assert(ClassCell.of(query.name) == .class);

        for (pass.semantic.references.slice()) |*reference| {
            if (!pass.is_super_use(reference)) continue;

            const found = pass.capture_of(query, reference);

            reference.extension.flags.cell_missing = found == capture_cell_missing;
            reference.extension.flags.free_missing = found == capture_free_missing;
        }
    }

    fn annotations_note(pass: *const Pass, query: *const NameQuery) void {
        const scopes = pass.semantic.scope_slice();

        assert(scopes.len > 0);
        assert(ClassCell.of(query.name) == .classdict);

        if (!pass.is_lazy) return;
        if (pass.is_postponed) return;

        for (scopes, 0..) |*scope, position| {
            const class: u32 = switch (scope.kind) {
                .class => if (scope.extension.annotation_first == none)
                    continue
                else
                    @intCast(position),
                .comprehension, .lambda, .module, .type, .type_alias => continue,
                .function => if (pass.kind_of(scope.parent) == .class) scope.parent else continue,
            };

            pass.block_touch(query, class).is_cell_needed = true;
        }
    }

    fn conditional_annotations_note(pass: *const Pass, query: *const NameQuery) void {
        const scopes = pass.semantic.scope_slice();

        assert(scopes.len > 0);
        assert(ClassCell.of(query.name) == .conditional_annotations);

        if (!pass.is_lazy) return;

        for (scopes, 0..) |*scope, position| {
            if (scope.extension.annotation_conditional_first == none) continue;

            assert(scope.kind == .class);

            pass.site_note(query, &.{
                .block = @intCast(position),
                .class = none,
                .container = scope.parent,
                .position = scope.node,
            });
        }
    }

    fn type_scopes_note(pass: *const Pass, query: *const NameQuery) void {
        const scopes = pass.semantic.scope_slice();

        assert(scopes.len > 0);
        assert(ClassCell.of(query.name) == .classdict);

        for (scopes, 0..) |*scope, position| {
            if (!Rules.types(scope.kind)) continue;

            const block: u32 = @intCast(position);
            const class = outer.enclosing_class_of(pass.semantic, block) orelse continue;

            pass.site_note(query, &.{
                .block = block,
                .class = class,
                .container = scope.parent,
                .position = scope.node,
            });
        }
    }

    fn type_scopes_settle(pass: *const Pass) void {
        const scopes = pass.semantic.scopes.slice();

        assert(scopes.len > 0);
        assert(pass.is_inlining);

        for (scopes, 0..) |*scope, position| {
            if (!Rules.types(scope.kind)) continue;

            const block: u32 = @intCast(position);
            const class = outer.enclosing_class_of(pass.semantic, block) orelse continue;
            if (!pass.is_covered(.{ .class = class, .position = scope.node })) continue;
            if (pass.is_cell_free(block)) continue;

            scope.extension.class_lookup = if (pass.is_supplier(class)) .hidden else .missing;
        }
    }

    fn is_cell_free(pass: *const Pass, scope: u32) bool {
        assert(scope < pass.semantic.scope_count());

        const held = pass.block_at(scope);

        assert(held.state.is_touched);
        assert(Rules.types(pass.kind_of(scope)));

        if (held.state.is_free) return true;
        if (!Rules.types(pass.kind_of(held.container))) return false;
        return pass.block_at(held.container).state.is_free;
    }

    fn reference_note(
        pass: *const Pass,
        query: *const NameQuery,
        reference: *const Reference,
    ) void {
        assert(reference.name.length > 0);
        assert(reference.scope < pass.semantic.scope_count());

        const site = pass.site_of(reference) orelse return;

        pass.site_note(query, &site);
    }

    fn site_note(pass: *const Pass, query: *const NameQuery, site: *const Site) void {
        assert(site.container != none);

        const is_bound = pass.is_owned_above(query, site.container);
        const is_visible = is_bound and site.class != none;
        if (is_visible) pass.visible_note(query, site);

        if (site.block == none) {
            const is_free = is_bound and site.class == none;
            if (is_free) pass.block_touch(query, site.container).free_note();

            return;
        }

        const state = pass.block_touch(query, site.block);
        if (site.class != none) return;

        switch (state.own) {
            .absent => state.own = .read,
            .free, .read => {},
            .global, .local => return,
        }

        state.is_bound = state.is_bound or is_bound;

        assert(state.own != .absent);
    }

    fn visible_note(pass: *const Pass, query: *const NameQuery, site: *const Site) void {
        const state = pass.block_touch(query, site.class);
        var block = if (site.block == none) site.container else site.block;

        assert(pass.kind_of(site.class) == .class);

        for (0..block_depth_max) |_| {
            if (block == site.class) break;

            switch (pass.block_touch(query, block).own) {
                .absent, .free, .read => {},
                .global, .local => return,
            }

            block = pass.block_at(block).container;
        }

        assert(block == site.class);

        if (state.visible_first == site.position) return;

        const is_ahead = state.visible_first == none or pass.order.opens_before(.{
            .current = site.position,
            .previous = state.visible_first,
        });

        if (is_ahead) state.visible_first = site.position;
    }

    fn is_owned_above(pass: *const Pass, query: *const NameQuery, start: u32) bool {
        assert(start < pass.inlining.blocks.count());

        var block = start;
        var is_owned = false;

        for (0..block_depth_max) |_| {
            if (block == none) return is_owned;

            const state = pass.block_touch(query, block);

            switch (pass.kind_of(block)) {
                .class => if (state.rule.is_owned) {
                    if (!state.rule.is_dropped) {
                        _ = pass.block_touch(query, pass.block_at(block).container);
                    }

                    if (state.own != .free) return true;

                    is_owned = true;
                },
                .comprehension, .function, .lambda, .type, .type_alias => switch (state.own) {
                    .absent, .free, .read => {},
                    .global => return is_owned,
                    .local => return true,
                },
                .module => return is_owned,
            }

            block = pass.block_at(block).container;
        }

        unreachable;
    }

    fn site_of(pass: *const Pass, reference: *const Reference) ?Site {
        const scope = reference.scope;

        assert(scope < pass.semantic.scope_count());

        if (scope == 0) return null;
        if (reference.extension.flags.forward) return null;

        const container = pass.block_at(scope).container;
        if (container == none) return null;

        const place: Place = if (reference.context == .store)
            .{ .annex = .none, .class = none }
        else
            pass.place_of(.{ .node = reference.node, .scope = scope });

        return switch (place.annex) {
            .none => .{
                .block = scope,
                .class = place.class,
                .container = container,
                .position = pass.semantic.scope_at(scope).node,
            },
            .root => |root| .{
                .block = if (place.class == none) pass.root_block_of(root) else none,
                .class = place.class,
                .container = pass.root_container_of(scope),
                .position = root,
            },
            .unevaluated => null,
            .variable => .{
                .block = none,
                .class = place.class,
                .container = scope,
                .position = pass.annotation_first_of(place.class),
            },
        };
    }

    fn annotation_first_of(pass: *const Pass, class: u32) u32 {
        assert(class < pass.semantic.scope_count());

        const scope = pass.semantic.scope_at(class);

        assert(scope.kind == .class);
        assert(scope.extension.annotation_first != none);

        return pass.annotation_of(scope.extension.annotation_first).?;
    }

    fn block_touch(pass: *const Pass, query: *const NameQuery, block: u32) *State {
        assert(block < pass.inlining.blocks.count());

        const state = &pass.block_at(block).state;

        assert(state.symbol == .absent);

        if (state.is_touched) return state;

        state.is_touched = true;

        if (block < pass.semantic.scope_count()) {
            state.own = pass.own_in(query, block);
            state.rule = pass.rule_in(query, block);
        }

        pass.inlining.touched.push(block);

        assert(state.own != .read);

        return state;
    }

    fn rule_in(pass: *const Pass, query: *const NameQuery, scope: u32) ClassRule {
        const version = pass.order.version;

        assert(scope < pass.semantic.scope_count());
        assert(query.name.len > 0);

        if (pass.semantic.scope_at(scope).kind != .class) return .{};

        const cell = ClassCell.of(query.name) orelse return .{};

        return .{
            .is_dropped = cell.is_dropped(version),
            .is_filled = cell.is_filled(),
            .is_kept_below = pass.is_lazy,
            .is_masked = cell.is_masked(version),
            .is_owned = cell.is_owned(version),
        };
    }

    fn own_in(pass: *const Pass, query: *const NameQuery, scope: u32) Own {
        assert(scope < pass.semantic.scope_count());
        assert(query.name.len > 0);

        const newest = pass.semantic.binding_newest(scope, &.{
            .name = query.name,
            .source = query.source,
        }) orelse return .absent;

        const declared = pass.semantic.at(newest).extension.declared orelse return .local;

        assert(declared == .global or declared == .nonlocal);

        return if (declared == .global) .global else .free;
    }

    fn block_settle(pass: *const Pass, block: u32) void {
        assert(block < pass.inlining.blocks.count());

        const held = pass.block_at(block);
        const state = &held.state;

        assert(state.is_touched);
        assert(state.symbol == .absent);

        if (state.entry_first != none) {
            state.entry_merge(&pass.block_at(state.entry_first).state);
        }

        if (state.rule.is_owned) state.cell_settle();

        state.own_settle();

        if (state.visible_first != none) {
            const position: ClassPosition = .{ .class = block, .position = state.visible_first };
            if (!pass.is_covered(position)) state.visible_settle();
        }

        state.free_settle(pass.kind_of(block));

        if (held.container != none) pass.container_note(block);
    }

    fn container_note(pass: *const Pass, block: u32) void {
        assert(block < pass.inlining.blocks.count());

        const held = pass.block_at(block);
        const state = &held.state;
        const above = &pass.block_at(held.container).state;

        assert(state.is_touched);
        assert(above.symbol == .absent);

        if (!above.is_touched) {
            assert(!held.is_inlined);

            return;
        }

        if (!held.is_inlined) {
            above.is_free = above.is_free or state.is_free;
            above.is_free_in_child = above.is_free_in_child or state.symbol == .free;

            return;
        }

        if (state.symbol == .absent) return;

        const cell_supplier = if (state.symbol == .cell) state.supplier else state.cell_supplier;

        above.cell_supplier = @min(above.cell_supplier, cell_supplier);
        above.is_free_in_child = above.is_free_in_child or state.is_free_in_child;

        pass.entry_note(above, block);
    }

    fn entry_note(pass: *const Pass, above: *State, block: u32) void {
        assert(block < pass.semantic.scope_count());

        const entry = &pass.block_at(block).state;

        assert(above.is_touched);
        assert(entry.symbol != .absent);

        if (above.entry_first == none) {
            above.entry_first = block;

            return;
        }

        const is_ahead = above.own == .absent and pass.order.opens_before(.{
            .current = pass.semantic.scope_at(block).node,
            .previous = pass.semantic.scope_at(above.entry_first).node,
        });

        if (is_ahead) {
            above.rest_note(&pass.block_at(above.entry_first).state);
            above.entry_first = block;
        } else {
            above.rest_note(entry);
        }
    }

    fn references_capture(pass: *const Pass, query: *const NameQuery, first: u32) void {
        const bindings = pass.semantic.bindings.slice();
        const links = pass.semantic.reference_next.slice();
        const references = pass.semantic.references.slice();

        assert(links.len == references.len);
        if (first != none) assert(first < links.len);

        var index = first;

        for (0..links.len) |_| {
            if (index == none) break;

            const next = links[index];
            const reference = &references[index];
            const found = pass.capture_of(query, reference);
            const is_missing = found == capture_cell_missing or found == capture_free_missing;
            const capture = if (is_missing) none else found;

            if (reference.context == .store) {
                assert(!is_missing);

                if (capture != none) bindings[capture].extension.flags.stored_outside = true;
            }

            reference.extension.flags.cell_missing = found == capture_cell_missing;
            reference.extension.flags.free_missing = found == capture_free_missing;
            links[index] = capture;
            index = next;
        }

        assert(index == none);
    }

    fn capture_of(pass: *const Pass, query: *const NameQuery, reference: *const Reference) u32 {
        const site = pass.site_of(reference) orelse return none;

        assert(site.container != none);

        if (site.block != none) {
            const state = &pass.block_at(site.block).state;

            assert(state.is_touched);

            switch (state.own) {
                .absent => assert(site.class != none),
                .free => {},
                .global => return pass.capture_unbound(site.block),
                .local => {
                    if (site.class == none) return none;
                    if (!pass.is_inlining) return none;
                    return if (state.symbol == .cell) capture_class else none;
                },
                .read => if (!state.is_bound) return pass.capture_unbound(site.container),
            }
        }

        if (site.class != none) {
            assert(reference.context == .load);

            switch (pass.own_in(query, site.class)) {
                .absent, .free => {},
                .global, .local => return none,
                .read => unreachable,
            }

            const position: ClassPosition = .{ .class = site.class, .position = site.position };
            if (pass.is_hidden(position)) return pass.capture_above(&site, capture_global);
        }

        return pass.capture_above(&site, none);
    }

    fn is_covered(pass: *const Pass, held: ClassPosition) bool {
        assert(held.class < pass.semantic.scope_count());
        assert(held.position < pass.tree.count());

        const state = &pass.block_at(held.class).state;

        assert(pass.kind_of(held.class) == .class);

        if (!state.rule.is_masked) return false;

        return switch (state.own) {
            .absent => pass.is_hidden(held),
            .free, .read => false,
            .global, .local => true,
        };
    }

    fn is_hidden(pass: *const Pass, held: ClassPosition) bool {
        assert(held.class < pass.semantic.scope_count());
        assert(held.position < pass.tree.count());

        const state = &pass.block_at(held.class).state;
        if (state.own != .absent) return false;
        if (!state.is_variable()) return false;
        if (!state.rule.is_masked) return false;

        assert(state.is_touched);

        return pass.order.opens_before(.{
            .current = pass.semantic.scope_at(state.entry_first).node,
            .previous = held.position,
        });
    }

    fn capture_above(pass: *const Pass, site: *const Site, capture: u32) u32 {
        var below = site.block;
        var block = site.container;
        var held = capture;
        var is_direct = below != none and pass.block_at(below).is_inlined;

        assert(block < pass.inlining.blocks.count());
        assert(held == none or held == capture_global);

        for (0..block_depth_max) |_| {
            if (block == none) return none;

            const state = &pass.block_at(block).state;
            const is_supplier_first = held == none and state.is_variable();

            assert(state.is_touched);

            switch (pass.kind_of(block)) {
                .class => {
                    const found = pass.capture_in_class(&.{
                        .capture = held,
                        .class = block,
                        .is_direct = is_direct,
                        .is_hosted = below != none and pass.block_at(below).is_inlined,
                    });

                    if (found) |result| return result;
                },
                .comprehension => switch (state.own) {
                    .absent => {
                        const merged = pass.capture_merged(&.{
                            .block = block,
                            .capture = held,
                            .is_direct = is_direct,
                        });

                        if (merged) |result| return result;
                        if (is_supplier_first) held = state.supplier;
                    },
                    .free, .read => {},
                    .global => return capture_global,
                    .local => return held,
                },
                .function, .lambda, .type, .type_alias => switch (state.own) {
                    .absent => if (is_supplier_first) {
                        held = state.supplier;
                    },
                    .free, .read => {},
                    .global => return none,
                    .local => return held,
                },
                .module => return none,
            }

            is_direct = is_direct and pass.block_at(block).is_inlined;
            below = block;
            block = pass.block_at(block).container;
        }

        unreachable;
    }

    fn capture_merged(
        pass: *const Pass,
        passage: *const struct { block: u32, capture: u32, is_direct: bool },
    ) ?u32 {
        const state = &pass.block_at(passage.block).state;

        assert(state.is_touched);
        assert(pass.kind_of(passage.block) == .comprehension);

        if (passage.capture != none) return null;
        if (state.symbol != .global) return null;
        if (passage.is_direct) return capture_global;

        return if (pass.is_free_in_code(passage.block)) null else capture_free_missing;
    }

    fn is_free_in_code(pass: *const Pass, start: u32) bool {
        assert(start < pass.inlining.blocks.count());
        assert(pass.kind_of(start) == .comprehension);

        var block = start;

        for (0..block_depth_max) |_| {
            const held = pass.block_at(block);

            assert(held.state.is_touched);

            if (!held.is_inlined) return held.state.symbol == .free;

            block = held.container;
        }

        unreachable;
    }

    fn capture_unbound(pass: *const Pass, start: u32) u32 {
        assert(start < pass.inlining.blocks.count());

        var block = start;

        for (0..block_depth_max) |_| {
            if (block == none) return none;

            const held = pass.block_at(block);

            assert(held.state.is_touched);

            switch (pass.kind_of(block)) {
                .class, .function, .module, .type, .type_alias => return none,
                .comprehension => if (held.state.own == .global) return capture_global,
                .lambda => {},
            }

            block = held.container;
        }

        unreachable;
    }

    fn capture_in_class(pass: *const Pass, arrival: *const Arrival) ?u32 {
        const held = pass.block_at(arrival.class);
        const state = &held.state;
        const rule = state.rule;
        const is_dropped = arrival.is_direct and rule.is_dropped;

        assert(pass.kind_of(arrival.class) == .class);
        if (arrival.is_direct) assert(arrival.is_hosted);

        if (arrival.capture != none) return if (rule.is_owned) arrival.capture else null;
        if (is_dropped) return state.entry_capture();

        const is_missing = arrival.is_hosted and !pass.is_supplied(arrival);
        if (is_missing) return capture_cell_missing;

        if (rule.is_owned) {
            if (arrival.is_direct) return pass.capture_outside(held.container);

            assert(pass.is_supplier(arrival.class));

            return if (state.is_cell_needed) none else state.cell_supplier;
        }

        if (!arrival.is_hosted) return null;
        if (!rule.is_dropped) return null;
        return if (state.symbol == .cell) state.supplier else null;
    }

    fn capture_outside(pass: *const Pass, block: u32) ?u32 {
        assert(block < pass.inlining.blocks.count());

        const state = &pass.block_at(block).state;

        assert(state.is_touched);
        assert(pass.is_supplier(block));

        if (pass.kind_of(block) == .class) return null;
        if (state.own != .absent) return null;
        return if (state.symbol == .cell) state.supplier else null;
    }

    fn is_supplied(pass: *const Pass, arrival: *const Arrival) bool {
        const held = pass.block_at(arrival.class);
        const state = &held.state;

        assert(arrival.is_hosted);
        assert(state.is_touched);

        if (state.rule.is_dropped) return pass.is_supplier(arrival.class);
        if (!state.rule.is_owned) return true;
        if (state.symbol != .free) return !arrival.is_direct;
        return pass.is_supplier(held.container);
    }

    fn is_supplier(pass: *const Pass, block: u32) bool {
        assert(block < pass.inlining.blocks.count());

        const state = &pass.block_at(block).state;

        assert(state.is_touched);

        switch (pass.kind_of(block)) {
            .class => {
                if (!state.rule.is_owned) return state.symbol == .cell or state.is_free;
                return state.is_cell_needed or state.cell_supplier != none;
            },
            .comprehension, .function, .lambda => {},
            .module => return false,
            .type, .type_alias => if (state.symbol == .absent) return pass.is_class_read(block),
        }

        return state.symbol == .cell or state.symbol == .free;
    }

    fn is_class_read(pass: *const Pass, scope: u32) bool {
        assert(Rules.types(pass.kind_of(scope)));

        const class = outer.enclosing_class_of(pass.semantic, scope) orelse return false;

        assert(class < scope);

        return !pass.is_covered(.{
            .class = class,
            .position = pass.semantic.scope_at(scope).node,
        });
    }

    fn walruses_capture(pass: *const Pass, first: u32) void {
        const bindings = pass.semantic.bindings.slice();
        const links = pass.semantic.reference_first.slice();

        assert(links.len == bindings.len);
        if (first != none) assert(first < links.len);

        var index = first;

        for (0..links.len) |_| {
            if (index == none) break;

            const held = &bindings[index];
            const next = links[index];
            const block = if (held.kind == .named) pass.walrus_block_of(held.node) else none;

            links[index] = if (block == none)
                none
            else
                pass.walrus_capture(.{ .block = block, .walrus = index });

            index = next;
        }

        assert(index == none);
    }

    fn walrus_block_of(pass: *const Pass, node: u32) u32 {
        assert(node < pass.tree.count());

        const comprehension = pass.comprehension_of(node) orelse return none;
        const held = pass.block_at(comprehension);

        assert(held.state.is_touched);

        if (held.state.own != .free) return none;

        var block = held.container;

        for (0..block_depth_max) |_| {
            if (block == none) return none;
            if (pass.kind_of(block) != .comprehension) return none;

            const state = &pass.block_at(block).state;

            assert(state.is_touched);

            if (state.is_variable()) return block;

            block = pass.block_at(block).container;
        }

        unreachable;
    }

    fn walrus_capture(pass: *const Pass, options: struct { block: u32, walrus: u32 }) u32 {
        const bindings = pass.semantic.bindings.slice();

        assert(options.block < pass.semantic.scope_count());
        assert(options.walrus < bindings.len);

        const state = &pass.block_at(options.block).state;

        assert(state.is_variable());
        assert(bindings[options.walrus].kind == .named);
        assert(bindings[state.supplier].kind == .comprehension_variable);

        if (state.own == .absent) {
            bindings[options.walrus].from = none;
            bindings[state.supplier].extension.flags.stored_outside = true;
        }

        return state.supplier;
    }

    fn walruses_move(pass: *const Pass) error{Truncated}!void {
        const bindings = pass.semantic.bindings.slice();
        const marks = pass.semantic.reference_first.slice();
        var is_moved = false;

        assert(marks.len == bindings.len);

        for (bindings, marks) |*held, *mark| {
            if (mark.* == none) {
                mark.* = held.scope;

                continue;
            }

            assert(held.kind == .named);
            assert(bindings[mark.*].kind == .comprehension_variable);

            held.extension.flags.redirected = false;
            is_moved = true;
            mark.* = bindings[mark.*].scope;
        }

        if (!is_moved) return;

        outer.bindings_rebuild(pass.semantic, pass.source);

        assert(pass.semantic.count() == marks.len);

        for (0..marks.len) |position| {
            const held = pass.semantic.at(@intCast(position));
            if (held.kind != .named) continue;
            if (pass.semantic.scope_at(held.scope).kind != .comprehension) continue;

            try pass.walrus_declare(&held);
        }
    }

    fn walrus_declare(pass: *const Pass, walrus: *const Binding) error{Truncated}!void {
        const query: NameQuery = .{ .name = pass.spelling(walrus), .source = pass.source };
        var extension = walrus.extension;
        var scope = walrus.scope;

        assert(walrus.kind == .named);
        assert(extension.declared == null);

        for (0..scope_depth_max + 1) |_| {
            const held = pass.semantic.scope_at(scope);
            if (held.kind != .comprehension) break;

            scope = held.parent;
        }

        assert(scope < walrus.scope);

        if (pass.own_in(&query, scope) != .absent) return;

        extension.flags.deleted = false;
        extension.flags.shadowed = false;

        const index = try pass.semantic.declare(pass.source, scope, &.{
            .dead_zone_end = none,
            .extension = extension,
            .from = none,
            .kind = .annotation,
            .name = walrus.name,
            .node = walrus.node,
        });

        chain_note(pass.semantic, index);
    }

    fn kind_of(pass: *const Pass, block: u32) ScopeKind {
        assert(block < pass.inlining.blocks.count());

        if (block < pass.semantic.scope_count()) return pass.semantic.scope_at(block).kind;
        return .function;
    }

    fn block_at(pass: *const Pass, block: u32) *Block {
        assert(block < pass.inlining.blocks.count());
        assert(pass.inlining.blocks.count() >= pass.semantic.scope_count());

        return &pass.inlining.blocks.slice()[block];
    }

    fn view_of(pass: *const Pass, node: u32) View {
        assert(node < pass.tree.count());
        assert(pass.order.tokens.len == pass.order.raw.len);

        return .init(pass.tree, pass.order.tokens, pass.order.raw, node);
    }
};

fn is_below(limit: u32, held: u32) bool {
    assert(limit < none);
    assert(held < none);

    return held < limit;
}

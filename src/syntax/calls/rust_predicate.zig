const std = @import("std");
const assert = std.debug.assert;
const Collected = rust_lower.Collected;
const Goal = @import("rust_builtin.zig").Goal;
const Inference = @import("rust_infer.zig").Inference;
const Parameters = rust_lower.Parameters;
const RustView = @import("../rust.zig").View;
const Type = rust_type.Type;
const child_count_max = @import("../view.zig").child_count_max;
const rust_bound = @import("rust_bound.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");
const scan = @import("../../text.zig").scan;

pub const Predicate = struct {
    bound: u32 = 0,
    held: Type,
    scope: u32 = 0,
    trait: u32,
};

pub const Predicates = struct {
    count: u32 = 0,
    list: [held_max]Predicate = undefined,

    pub fn of(inference: *Inference, held: Type) Predicates {
        assert(inference.holds(held));

        const types = inference.types();
        const term = types.at(held);

        assert(term.link == .unknown);

        var predicates: Predicates = .{};

        for (inference.storage.predicates.const_slice()) |predicate| {
            const pair: rust_type.Pair = .{ .from = predicate.held, .to = held };
            if (types.is_same(pair)) predicates.push(predicate);
        }

        const start = predicates.count;

        switch (term.kind) {
            .associated => if (term.node > 0) {
                const holder = inference.view_at(term.node);
                const trait = holder.parent() orelse return predicates;

                const scope = rust_lower.scope_open(inference, &.{
                    .itself = types.part_at(held, 0),
                    .node = trait.index(),
                });

                predicates.push_bounds(inference, &.{
                    .held = held,
                    .holder = term.node,
                    .scope = scope,
                });
            },
            .bounded => if (term.node == 0) {
                predicates.push(.{ .held = held, .trait = term.datum });
            } else {
                predicates.push_bounds(inference, &.{
                    .held = held,
                    .holder = term.node,
                    .scope = term.start,
                });
            },
            else => {},
        }

        predicates.close(inference, start);

        return predicates;
    }

    pub fn has_outside(predicates: *const Predicates, inference: *const Inference) bool {
        assert(predicates.count <= held_max);
        assert(inference.storage.is_indexed);

        for (predicates.slice()) |*predicate| {
            if (predicate.trait < inference.tree.count()) continue;
            if (rust_member.library_row_of(inference, predicate.trait) == null) return true;
        }

        return false;
    }

    pub fn holds(predicates: *const Predicates, trait: u32) bool {
        assert(trait > 0);
        assert(predicates.count <= held_max);

        for (predicates.slice()) |*predicate| {
            if (predicate.trait == trait) return true;
        }

        return false;
    }

    pub fn is_met(
        predicates: *const Predicates,
        inference: *Inference,
        goal: *const Goal,
    ) bool {
        assert(goal.trait > 0);
        assert(predicates.count <= held_max);

        const mark = inference.mark();
        var count: u32 = 0;
        var met: ?rust_type.Pair = null;

        for (predicates.slice()) |*predicate| {
            if (predicate.trait != goal.trait) continue;
            if (goal.arguments == .unknown) return true;

            const held = arguments_of(inference, predicate);
            if (held == .unknown) return true;

            const pair: rust_type.Pair = .{ .from = held, .to = goal.arguments };
            const tried = inference.mark();
            const fits = rust_unify.unify(inference, pair);

            inference.rewind(&tried);

            if (fits) {
                count += 1;
                met = pair;
            }
        }

        const pair = met orelse {
            inference.rewind(&mark);
            return false;
        };

        if (count > 1) return true;
        return rust_unify.unify(inference, pair);
    }

    pub fn slice(predicates: *const Predicates) []const Predicate {
        assert(predicates.count <= held_max);
        assert(predicates.list.len == held_max);

        return predicates.list[0..predicates.count];
    }

    fn close(predicates: *Predicates, inference: *Inference, start: u32) void {
        assert(start <= predicates.count);
        assert(predicates.count <= held_max);

        for (start..held_max) |index| {
            if (index >= predicates.count) return;

            const predicate = predicates.list[index];

            if (predicate.trait < inference.tree.count()) {
                const trait = inference.view_at(predicate.trait);
                const is_plain = trait.child_first_of(.trait_bound) == null and
                    trait.child_first_of(.where_clause) == null;
                if (is_plain) continue;

                const source: Source = .{
                    .held = predicate.held,
                    .holder = predicate.trait,
                    .scope = trait_open(inference, &predicate),
                };

                predicates.push_bounds(inference, &source);
                predicates.push_itself(inference, &source);
                continue;
            }

            const row = rust_member.library_row_of(inference, predicate.trait) orelse continue;

            for (row.supertraits) |name| {
                predicates.push(.{
                    .held = predicate.held,
                    .trait = rust_member.library_trait(name),
                });
            }
        }
    }

    fn push(predicates: *Predicates, predicate: Predicate) void {
        assert(predicate.trait > 0);
        assert(predicates.count <= held_max);

        if (predicates.count == held_max) return;

        for (predicates.slice()) |*held| {
            const is_known = held.trait == predicate.trait and held.bound == predicate.bound;
            if (is_known) return;
        }

        predicates.list[predicates.count] = predicate;
        predicates.count += 1;
    }

    fn push_bounds(
        predicates: *Predicates,
        inference: *const Inference,
        source: *const Source,
    ) void {
        assert(source.holder > 0);
        assert(predicates.count <= held_max);

        var bounds = inference.view_at(source.holder).children_of(.trait_bound);

        for (0..child_count_max) |_| {
            const bound = bounds.next() orelse return;
            if (is_relaxed(bound)) continue;

            const path = bound.child_first_of(.path) orelse continue;
            const trait = rust_member.trait_identity_of(inference, path) orelse continue;

            predicates.push(.{
                .bound = bound.index(),
                .held = source.held,
                .scope = source.scope,
                .trait = trait,
            });
        }
    }

    fn push_itself(
        predicates: *Predicates,
        inference: *const Inference,
        source: *const Source,
    ) void {
        assert(source.holder > 0);
        assert(predicates.count <= held_max);

        const trait = inference.view_at(source.holder);
        const clause = trait.child_first_of(.where_clause) orelse return;
        var held = clause.children_of(.predicate_type);

        for (0..child_count_max) |_| {
            const predicate = held.next() orelse return;
            const spelled = rust_lower.type_child_of(predicate) orelse continue;
            const text = spelled.text(inference.front.source);
            if (!std.mem.eql(u8, text, "Self")) continue;

            predicates.push_bounds(inference, &.{
                .held = source.held,
                .holder = predicate.index(),
                .scope = source.scope,
            });
        }
    }
};

const Source = struct {
    held: Type,
    holder: u32,
    scope: u32 = 0,
};

const Sources = struct {
    count: u32 = 0,
    list: [sources_max]Source = undefined,

    fn pop(sources: *Sources) ?Source {
        assert(sources.count <= sources_max);
        assert(sources.list.len == sources_max);

        if (sources.count == 0) return null;

        sources.count -= 1;

        return sources.list[sources.count];
    }

    fn push(sources: *Sources, source: Source) void {
        assert(source.holder > 0);
        assert(sources.count <= sources_max);

        if (sources.count == sources_max) return;

        sources.list[sources.count] = source;
        sources.count += 1;
    }
};

pub const predicates_max: u32 = 256;
const held_max: u32 = 32;
const sources_max: u32 = 16;

const itself_traits = [_][]const u8{
    "Add",
    "AddAssign",
    "BitAnd",
    "BitAndAssign",
    "BitOr",
    "BitOrAssign",
    "BitXor",
    "BitXorAssign",
    "Div",
    "DivAssign",
    "Mul",
    "MulAssign",
    "PartialEq",
    "PartialOrd",
    "Product",
    "Rem",
    "RemAssign",
    "Shl",
    "ShlAssign",
    "Shr",
    "ShrAssign",
    "Sub",
    "SubAssign",
    "Sum",
};

pub fn arguments_of(inference: *Inference, predicate: *const Predicate) Type {
    assert(inference.holds(predicate.held));
    assert(predicate.trait > 0);

    if (predicate.bound == 0) {
        const is_declared = predicate.trait < inference.tree.count();
        return if (is_declared) parameters_held(inference, predicate.trait) else .unknown;
    }

    const holder = inference.view_at(predicate.bound);

    if (holder.kind() == .trait_bound) {
        const is_closure = rust_lower.is_closure_bound(inference, holder);

        if (is_closure) return rust_lower.lowered(inference, .{
            .node = holder.index(),
            .scope = predicate.scope,
        });
    }

    const path = holder.child_first_of(.path) orelse return .unknown;
    const given = arguments_given(inference, path, predicate.scope);

    if (predicate.trait < inference.tree.count()) {
        const scope = defaults_open(inference, predicate, &given);

        return inference.storage.scopes.get(scope).arguments;
    }

    if (given.count > 0) return inference.types().make(&.{ .kind = .tuple }, given.slice());

    const last = path.children_of(.path_segment).last() orelse return .unknown;
    const name = rust_name.name_of(last, .ident) orelse return .unknown;
    const is_defaulted = scan.word_in(&itself_traits, name.text(inference.front.source));
    if (is_defaulted) return inference.types().single(&.{ .kind = .tuple }, predicate.held);

    const is_known = rust_member.library_row_of(inference, predicate.trait) != null;

    return if (is_known) inference.types().make(&.{ .kind = .tuple }, &.{}) else .unknown;
}

pub fn environment_open(inference: *Inference) void {
    const function = inference.view_at(inference.root);

    assert(inference.root > 0);
    assert(inference.storage.predicates.empty());

    if (function.child_first_of(.signature)) |signature| owner_take(inference, signature);

    const above = rust_member.block_around(inference, inference.root) orelse return;

    if (above.kind() == .item_trait) {
        const itself = inference.types().resolve(rust_lower.itself_of(inference, 0));
        if (itself != .unknown) {
            var predicates: Predicates = .{};

            predicates.push(.{ .held = itself, .trait = above.index() });
            predicates.close(inference, 0);
            environment_push(inference, &predicates);
        }
    }

    owner_take(inference, above);
}

pub fn is_operator(trait: u32) bool {
    assert(trait > 0);
    comptime assert(itself_traits.len > 0);

    for (itself_traits) |name| {
        if (rust_member.library_trait(name) == trait) return true;
    }

    return false;
}

pub fn is_relaxed(bound: RustView) bool {
    assert(bound.kind() == .trait_bound);
    assert(bound.token_end() <= bound.raw.len);

    const start = bound.token_start();

    return start < bound.token_end() and bound.raw[start] == .question;
}

fn arguments_given(inference: *Inference, path: RustView, scope: u32) Collected {
    assert(path.kind() == .path);
    assert(scope < inference.storage.scopes.count());

    var given: Collected = .{};
    const segment = path.children_of(.path_segment).last() orelse return given;
    var children = segment.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;
        if (!rust_lower.is_argument(child.kind())) continue;

        given.push(rust_lower.lowered(inference, .{ .node = child.index(), .scope = scope }));
    }

    return given;
}

fn bounds_take(inference: *Inference, first: Source) void {
    assert(first.holder > 0);
    assert(inference.holds(first.held));

    var sources: Sources = .{};

    sources.push(first);

    for (0..sources_max) |_| {
        const source = sources.pop() orelse return;
        var predicates: Predicates = .{};

        predicates.push_bounds(inference, &source);
        predicates.close(inference, 0);
        environment_push(inference, &predicates);

        for (predicates.slice()) |*predicate| {
            if (predicate.bound > 0) constraints_push(inference, &sources, predicate);
        }
    }
}

fn constraints_push(inference: *Inference, sources: *Sources, predicate: *const Predicate) void {
    assert(predicate.bound > 0);
    assert(inference.holds(predicate.held));

    const bound = inference.view_at(predicate.bound);
    const path = bound.child_first_of(.path) orelse return;
    const segment = path.children_of(.path_segment).last() orelse return;
    var constraints = segment.children_of(.constraint);

    for (0..child_count_max) |_| {
        const constraint = constraints.next() orelse return;
        const name = rust_name.name_of(constraint, .ident) orelse continue;
        const base = inference.types().resolve(predicate.held);
        if (!inference.types().at(base).kind.has_bounds()) continue;

        const held = inference.types().resolve(rust_bound.bound_assigned(inference, base, &.{
            .name = rust_name.bare_of(name.text(inference.front.source)),
            .trait = predicate.trait,
        }));
        if (held == .unknown) continue;

        sources.push(.{ .held = held, .holder = constraint.index(), .scope = predicate.scope });
    }
}

fn defaults_open(inference: *Inference, predicate: *const Predicate, given: *const Collected) u32 {
    assert(predicate.trait > 0);
    assert(predicate.trait < inference.tree.count());

    const scope = rust_lower.scope_open(inference, &.{
        .arguments = given.slice(),
        .itself = predicate.held,
        .node = predicate.trait,
    });

    const generics = rust_lower.parameters_of(inference.view_at(predicate.trait)) orelse {
        return scope;
    };

    const arguments = inference.storage.scopes.get(scope).arguments;
    var parameters: Parameters = .of(generics);

    for (0..rust_lower.collected_max) |index| {
        const parameter = parameters.next() orelse break;
        if (index < given.count) continue;

        const spelled = rust_lower.default_of(parameter) orelse continue;
        const start = inference.storage.projections.count();

        inference.bind(.{
            .from = inference.types().part_at(arguments, @intCast(index)),
            .to = rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = scope }),
        });

        inference.storage.projections.truncate(start);
    }

    return scope;
}

fn environment_push(inference: *Inference, predicates: *const Predicates) void {
    const environment = &inference.storage.predicates;

    assert(environment.capacity() == predicates_max);
    assert(predicates.count <= held_max);

    for (predicates.slice()) |predicate| {
        if (environment.full()) return;

        environment.push(predicate);
    }
}

fn owner_take(inference: *Inference, owner: RustView) void {
    assert(owner.index() > 0);
    assert(inference.root > 0);

    if (owner.child_first_of(.generics)) |generics| {
        var parameters = generics.children_of(.type_param);

        for (0..child_count_max) |_| {
            const parameter = parameters.next() orelse break;
            const lowered = rust_lower.parameter_of(inference, parameter, 0);
            const held = inference.types().resolve(lowered);
            if (held == .unknown) continue;

            bounds_take(inference, .{ .held = held, .holder = parameter.index() });
        }
    }

    const clause = owner.child_first_of(.where_clause) orelse return;
    var predicates = clause.children_of(.predicate_type);

    for (0..child_count_max) |_| {
        const predicate = predicates.next() orelse return;
        const spelled = rust_lower.type_child_of(predicate) orelse continue;
        const start = inference.storage.projections.count();
        const lowered = rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = 0 });

        _ = rust_unify.settle(inference, start);

        const held = inference.types().resolve(lowered);
        if (held == .unknown) continue;

        bounds_take(inference, .{ .held = held, .holder = predicate.index() });
    }
}

fn parameters_held(inference: *Inference, trait: u32) Type {
    assert(trait > 0);
    assert(trait < inference.tree.count());

    var held: Collected = .{};

    if (rust_lower.parameters_of(inference.view_at(trait))) |generics| {
        var parameters: Parameters = .of(generics);

        for (0..rust_lower.collected_max) |_| {
            const parameter = parameters.next() orelse break;

            held.push(rust_lower.parameter_of(inference, parameter, 0));
        }
    }

    return inference.types().make(&.{ .kind = .tuple }, held.slice());
}

fn trait_open(inference: *Inference, predicate: *const Predicate) u32 {
    assert(predicate.trait > 0);
    assert(predicate.trait < inference.tree.count());

    if (predicate.bound == 0) return 0;

    const path = inference.view_at(predicate.bound).child_first_of(.path) orelse return 0;
    const given = arguments_given(inference, path, predicate.scope);

    return defaults_open(inference, predicate, &given);
}

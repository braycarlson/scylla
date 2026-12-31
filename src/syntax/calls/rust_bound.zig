const std = @import("std");
const assert = std.debug.assert;
const Collected = rust_lower.Collected;
const Implemented = rust_select.Implemented;
const Inference = @import("rust_infer.zig").Inference;
const Key = rust_member.Key;
const Pair = rust_type.Pair;
const Predicates = rust_predicate.Predicates;
const Projection = rust_lower.Projection;
const RustView = @import("../rust.zig").View;
const Segments = rust_name.Segments;
const Type = rust_type.Type;
const child_count_max = @import("../view.zig").child_count_max;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const rust_fragment = @import("rust_fragment.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_predicate = @import("rust_predicate.zig");
const rust_select = @import("rust_select.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");

const Asked = struct {
    arguments: Collected,
    base: Type,
    name: []const u8,
    node: u32,
    trait: u32,

    fn of(inference: *const Inference, projected: Type) Asked {
        assert(inference.holds(projected));

        const types = inference.types();
        const term = types.at(projected);

        assert(term.kind == .projection);
        assert(term.node > 0);

        var arguments: Collected = .{};

        for (types.parts_of(projected), 0..) |part, index| {
            if (index > 0) arguments.push(part);
        }

        const name = inference.view_at(term.node);

        return .{
            .arguments = arguments,
            .base = types.resolve(types.part_at(projected, 0)),
            .name = rust_name.bare_of(name.text(inference.front.source)),
            .node = term.node,
            .trait = trait_of_name(inference, term.node) orelse 0,
        };
    }

    fn wanted(asked: *const Asked) Wanted {
        assert(asked.name.len > 0);
        assert(asked.node > 0);

        return .{
            .arguments = asked.arguments.slice(),
            .name = asked.name,
            .spelled = asked.node,
            .trait = asked.trait,
        };
    }
};

pub const Bounds = struct {
    count: u32 = 0,
    list: [bounds_max]u32 = undefined,

    pub fn of(inference: *const Inference, node: u32) Bounds {
        assert(node > 0);
        assert(bounds_max < child_count_max);

        const view = inference.view_at(node);
        var bounds: Bounds = .{};

        bounds.push_children(view);

        if (view.kind() != .type_param) return bounds;

        const name = rust_name.name_of(view, .ident) orelse return bounds;
        const text = name.text(inference.front.source);
        const generics = view.parent() orelse return bounds;
        const owner = generics.parent() orelse return bounds;

        bounds.push_clause(inference, owner, text);

        const is_outer = owner.kind() != .signature and inference.root > 0;
        if (!is_outer) return bounds;

        const function = inference.view_at(inference.root);
        const signature = function.child_first_of(.signature) orelse return bounds;

        bounds.push_clause(inference, signature, text);

        return bounds;
    }

    pub fn slice(bounds: *const Bounds) []const u32 {
        assert(bounds.count <= bounds_max);
        assert(bounds.list.len == bounds_max);

        return bounds.list[0..bounds.count];
    }

    fn push_children(bounds: *Bounds, view: RustView) void {
        assert(bounds.count <= bounds_max);
        assert(view.index() < view.tree.count());

        var held = view.children_of(.trait_bound);

        for (0..bounds_max) |_| {
            const bound = held.next() orelse return;
            if (bounds.count == bounds_max) return;

            bounds.list[bounds.count] = bound.index();
            bounds.count += 1;
        }
    }

    fn push_clause(
        bounds: *Bounds,
        inference: *const Inference,
        owner: RustView,
        name: []const u8,
    ) void {
        assert(name.len > 0);
        assert(owner.index() < owner.tree.count());

        const clause = owner.child_first_of(.where_clause) orelse return;
        var predicates = clause.children_of(.predicate_type);

        for (0..child_count_max) |_| {
            const predicate = predicates.next() orelse return;
            const spelled = rust_lower.type_child_of(predicate) orelse continue;
            if (spelled.kind() != .type_path) continue;
            if (spelled.token_end() != spelled.token_start() + 1) continue;

            if (std.mem.eql(u8, spelled.text(inference.front.source), name)) {
                bounds.push_children(predicate);
            }
        }
    }
};

const Traits = struct {
    count: u32 = 0,
    list: [traits_max]u32 = undefined,

    fn push(traits: *Traits, trait: u32) void {
        assert(trait > 0);
        assert(traits.count <= traits_max);

        if (traits.count == traits_max) return;
        if (std.mem.findScalar(u32, traits.list[0..traits.count], trait) != null) return;

        traits.list[traits.count] = trait;
        traits.count += 1;
    }

    fn push_bounds(traits: *Traits, inference: *const Inference, bounds: []const u32) bool {
        assert(bounds.len <= bounds_max);
        assert(traits.count <= traits_max);

        var is_whole = true;

        for (bounds) |bound| {
            const path = inference.view_at(bound).child_first_of(.path) orelse continue;

            if (rust_member.trait_identity_of(inference, path)) |trait| {
                traits.push(trait);
            } else {
                is_whole = false;
            }
        }

        return is_whole;
    }
};

pub const Wanted = struct {
    arguments: []const Type = &.{},
    name: []const u8,
    spelled: u32 = 0,
    trait: u32 = 0,

    pub fn is_inside(wanted: *const Wanted, inference: *const Inference, item: u32) bool {
        assert(item > 0);
        assert(wanted.name.len > 0);

        if (wanted.spelled <= item) return false;

        const view = inference.view_at(wanted.spelled);
        const spelled = rust_fragment.origin_of(inference.front, view).index();

        return item < spelled and spelled < rust_lower.subtree_end(inference, item);
    }
};

const blocks_tried_max: u32 = 64;
const bounds_max: u32 = 32;
const traits_max: u32 = 32;

pub fn assigned_type_of(
    inference: *Inference,
    held: *const Implemented,
    wanted: []const u8,
) ?Type {
    assert(inference.tree.kind_at(held.block) == .item_impl);
    assert(held.scope < inference.storage.scopes.count());
    assert(wanted.len > 0);

    const itself = inference.storage.scopes.get(held.scope).itself;
    const key = if (held.is_blanket) 0 else rust_member.key_of(inference, itself);
    const name = rust_name.hash_of(wanted, false);

    for (rust_member.members_inside(inference, key, .{
        .block = held.block,
        .name = name,
    })) |member| {
        const item = inference.view_at(member.node);
        if (item.kind() != .impl_item_type) continue;

        const spelled = rust_lower.type_last_of(item) orelse return null;

        return rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = held.scope });
    }

    return null;
}

pub fn associated_of(inference: *Inference, projected: Type) ?Type {
    const types = inference.types();

    assert(types.at(projected).kind == .projection);
    assert(types.at(projected).datum == @backingInt(Projection.named));

    const asked: Asked = .of(inference, projected);
    const kind = types.at(asked.base).kind;
    if (kind == .unknown) return .unknown;
    if (itself_assigned(inference, &asked)) |held| return held;

    const wanted = asked.wanted();
    if (kind.has_bounds()) return bound_assigned(inference, asked.base, &wanted);

    switch (rust_select.assigned_of(inference, asked.base, &wanted)) {
        .held => |held| return held,
        .missing => {},
        .waiting => return null,
    }

    const name = wanted.name;
    if (std.mem.eql(u8, name, "Item")) return inference.project(.each, 0, &.{asked.base});
    if (std.mem.eql(u8, name, "Target")) return rust_unify.target_of(inference, asked.base);
    return .unknown;
}

pub fn block_open(inference: *Inference, block: u32) u32 {
    assert(block > 0);

    const view = inference.view_at(block);

    assert(view.kind() == .item_impl);

    const scope = rust_lower.scope_open(inference, &.{ .node = block });
    const spelled = rust_lower.type_child_of(view) orelse return scope;
    const itself = rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = scope });

    if (scope > 0) inference.storage.scopes.slice()[scope].itself = itself;

    return scope;
}

pub fn bound_assigned(inference: *Inference, base: Type, wanted: *const Wanted) Type {
    const types = inference.types();

    assert(wanted.name.len > 0);
    assert(types.at(base).link == .unknown);

    const predicates: Predicates = .of(inference, base);
    const hash = rust_name.hash_of(wanted.name, false);
    var declared: u32 = 0;

    for (predicates.slice()) |*predicate| {
        const is_other = wanted.trait > 0 and predicate.trait != wanted.trait;
        const own = item_type_of(inference, .{ .name = hash, .trait = predicate.trait });
        const is_inherited = predicate.trait < inference.tree.count() and own == 0;
        const is_refused = is_other and !is_inherited;
        if (is_refused) continue;

        if (assigned_in(inference, predicate.bound, wanted.name)) |spelled| {
            return rust_lower.lowered(inference, .{
                .node = spelled.index(),
                .scope = predicate.scope,
            });
        }

        if (declared == 0) declared = own;
    }

    const is_outside = declared == 0 and wanted.trait > 0;
    if (is_outside) declared = item_type_of(inference, .{ .name = hash, .trait = wanted.trait });

    return types.single(&.{ .datum = hash, .kind = .associated, .node = declared }, base);
}

pub fn has_block(inference: *Inference, trait: u32, held: Type) bool {
    assert(trait > 0);
    assert(inference.types().at(held).link == .unknown);

    const key = rust_member.key_of(inference, held);
    const has_own = key != 0 and rust_member.blocks_of(inference, trait, key).len > 0;

    return has_own or rust_member.blocks_of(inference, trait, 0).len > 0;
}

pub fn shallow_of(inference: *Inference, held: Type) Type {
    assert(inference.holds(held));

    const types = inference.types();
    const projected = types.resolve(held);
    const term = types.at(projected);
    const is_named = term.kind == .projection and term.datum == @backingInt(Projection.named);
    if (!is_named) return projected;

    const base = types.resolve(types.part_at(projected, 0));
    if (types.at(base).kind.is_open()) return projected;
    if (declared_of(inference, projected)) |found| return types.resolve(found);

    const name = inference.view_at(term.node).text(inference.front.source);
    const is_item = std.mem.eql(u8, name, "Item") and
        rust_unify.family_of(inference, base) != null;
    if (!is_item) return projected;

    return types.resolve(rust_unify.each_in_family(inference, base, .value));
}

fn assigned_from(inference: *Inference, item: u32, base: Type, wanted: *const Wanted) ?Type {
    assert(inference.holds(base));
    assert(item > 0);

    const view = inference.view_at(item);
    if (view.kind() != .impl_item_type) return null;
    if (wanted.is_inside(inference, item)) return null;

    const block = view.parent() orelse return null;

    if (wanted.trait > 0) {
        const trait = rust_member.trait_of_block(inference, block) orelse return null;
        if (trait != wanted.trait) return null;
    }

    const mark = inference.mark();
    const scope = block_open(inference, block.index());
    const itself = inference.storage.scopes.get(scope).itself;
    const has_arguments = wanted.arguments.len > 0;
    var fits = rust_unify.unify(inference, .{ .from = itself, .to = base });
    const is_compared = fits and has_arguments;

    if (is_compared) {
        const given = rust_predicate.arguments_of(inference, &.{
            .bound = block.index(),
            .held = base,
            .scope = scope,
            .trait = wanted.trait,
        });

        const arguments = inference.types().make(&.{ .kind = .tuple }, wanted.arguments);

        fits = rust_unify.unify(inference, .{ .from = given, .to = arguments });
    }

    const is_refused = !fits or inference.types().links_older(&mark.types);

    if (is_refused) {
        inference.rewind(&mark);
        return null;
    }

    const spelled = rust_lower.type_last_of(view) orelse return .unknown;

    return rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = scope });
}

fn assigned_in(inference: *const Inference, bound: u32, name: []const u8) ?RustView {
    assert(bound < inference.tree.count());
    assert(name.len > 0);

    if (bound == 0) return null;

    const view = inference.view_at(bound);
    if (view.kind() != .trait_bound) return null;

    const path = view.child_first_of(.path) orelse return null;
    const segment = path.children_of(.path_segment).last() orelse return null;
    const held = rust_lower.assigned_of(inference, segment, name) orelse return null;

    return rust_lower.type_last_of(held);
}

fn block_of_itself(inference: *const Inference, name: u32) ?u32 {
    assert(name > 0);
    assert(name < inference.tree.count());

    const item = item_of_itself(inference, name) orelse return null;

    return if (item.kind() == .item_impl) item.index() else null;
}

fn declared_of(inference: *Inference, projected: Type) ?Type {
    assert(inference.holds(projected));

    const asked: Asked = .of(inference, projected);
    const kind = inference.types().at(asked.base).kind;
    if (kind == .unknown) return .unknown;
    if (itself_assigned(inference, &asked)) |held| return held;

    const wanted = asked.wanted();
    if (kind.has_bounds()) return bound_assigned(inference, asked.base, &wanted);

    const hash = rust_name.hash_of(wanted.name, false);
    const own = rust_member.key_of(inference, asked.base);

    for ([_]u64{ own, 0 }, 0..) |key, position| {
        const is_repeated = position == 0 and key == 0;
        if (is_repeated) continue;

        for (rust_member.members_of(inference, hash, key), 0..) |member, tried| {
            if (tried == blocks_tried_max) break;

            const held = assigned_from(inference, member.node, asked.base, &wanted);
            if (held) |found| return found;
        }
    }

    return null;
}

fn item_of_itself(inference: *const Inference, name: u32) ?RustView {
    assert(name > 0);

    const view = inference.view_at(name);

    assert(view.kind() == .ident);

    const segment = view.parent() orelse return null;
    const path = segment.parent() orelse return null;
    if (path.kind() != .path) return null;

    const segments = Segments.of(path) orelse return null;
    const first = segments.name_at(0) orelse return null;
    const is_itself = segments.count == 2 and
        std.mem.eql(u8, first.text(inference.front.source), "Self");
    if (!is_itself) return null;

    var current = path;

    for (0..frame_depth_max) |_| {
        current = current.parent() orelse return null;

        switch (current.kind()) {
            .item_impl, .item_trait => return current,
            else => {},
        }
    }

    return null;
}

fn item_type_of(inference: *const Inference, options: struct { name: u32, trait: u32 }) u32 {
    assert(options.trait > 0);
    assert(options.name > 0);

    if (options.trait >= inference.tree.count()) return 0;

    for (rust_member.members_of(inference, options.name, Key.trait.with(options.trait))) |member| {
        if (inference.tree.kind_at(member.node) == .trait_item_type) return member.node;
    }

    return 0;
}

fn itself_assigned(inference: *Inference, asked: *const Asked) ?Type {
    assert(inference.holds(asked.base));
    assert(asked.name.len > 0);

    const block = block_of_itself(inference, asked.node) orelse return null;
    const hash = rust_name.hash_of(asked.name, false);
    const wanted = asked.wanted();

    for ([_]u64{ rust_member.key_of(inference, asked.base), 0 }) |key| {
        for (rust_member.members_inside(inference, key, .{
            .block = block,
            .name = hash,
        })) |member| {
            const held = assigned_from(inference, member.node, asked.base, &wanted);
            if (held) |found| return found;
        }
    }

    return null;
}

fn trait_of_name(inference: *const Inference, name: u32) ?u32 {
    assert(name > 0);

    const view = inference.view_at(name);

    assert(view.kind() == .ident);

    const above = view.parent() orelse return null;

    if (above.kind() == .assoc_type) {
        const segment = above.parent() orelse return null;
        const path = segment.parent() orelse return null;
        if (path.kind() != .path) return null;
        return rust_member.trait_identity_of(inference, path);
    }

    const path = above.parent() orelse return null;
    if (path.kind() != .path) return null;

    const holder = path.parent() orelse return null;
    const is_qualified = rust_lower.type_child_of(holder) != null;
    if (is_qualified) return rust_member.trait_before(inference, path);

    const text = rust_name.bare_of(view.text(inference.front.source));

    const item = item_of_itself(inference, name) orelse {
        return trait_of_parameter(inference, path, text);
    };

    if (item.kind() != .item_trait) return null;

    const declared = item_type_of(inference, .{
        .name = rust_name.hash_of(text, false),
        .trait = item.index(),
    });

    return if (declared > 0) item.index() else null;
}

fn trait_of_parameter(inference: *const Inference, path: RustView, name: []const u8) ?u32 {
    assert(path.kind() == .path);
    assert(name.len > 0);

    const segments = Segments.of(path) orelse return null;
    if (segments.count != 2) return null;

    const parameter = switch (rust_name.found_of(inference.front, path, .type).item) {
        .declared => |node| inference.view_at(node),
        else => return null,
    };

    if (parameter.kind() != .type_param) return null;

    const hash = rust_name.hash_of(name, false);
    const spelled: Bounds = .of(inference, parameter.index());
    var outside: ?u32 = null;
    var traits: Traits = .{};
    var is_whole = traits.push_bounds(inference, spelled.slice());

    for (0..traits_max) |index| {
        if (index == traits.count) break;

        const trait = traits.list[index];

        if (trait < inference.tree.count()) {
            if (item_type_of(inference, .{ .name = hash, .trait = trait }) > 0) return trait;

            const above: Bounds = .of(inference, trait);

            is_whole = traits.push_bounds(inference, above.slice()) and is_whole;
        } else if (rust_member.library_row_of(inference, trait)) |row| {
            for (row.types) |held| {
                if (std.mem.eql(u8, held, name)) return trait;
            }

            for (row.supertraits) |above| traits.push(rust_member.library_trait(above));
        } else {
            if (outside != null) is_whole = false;

            outside = trait;
        }
    }

    return if (is_whole) outside else null;
}

const std = @import("std");
const assert = std.debug.assert;
const Collected = rust_lower.Collected;
const Goal = @import("rust_builtin.zig").Goal;
const Inference = @import("rust_infer.zig").Inference;
const Key = rust_member.Key;
const Letters = rust_lower.Letters;
const Obligation = @import("rust_solve.zig").Obligation;
const Parameters = rust_lower.Parameters;
const Pick = rust_probe.Pick;
const Query = rust_probe.Query;
const RustView = @import("../rust.zig").View;
const Segments = rust_name.Segments;
const Type = rust_type.Type;
const child_count_max = @import("../view.zig").child_count_max;
const rust_library = @import("rust_library.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_probe = @import("rust_probe.zig");
const rust_rebound = @import("rust_rebound.zig");
const rust_select = @import("rust_select.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");

const Called = struct {
    arguments: Collected,
    itself: Type,
    segment: RustView,
};

pub const Head = union(enum) {
    constructor: *const rust_library.Constructor,
    declared: Declared,
    unknown,

    pub const Declared = struct {
        arguments: Collected = .{},
        holder: u32,
        owner: u32,
    };
};

const Holder = struct {
    held: Type,
    holder: RustView,
    scope: u32,
};

const Member = struct {
    arguments: Type = .unknown,
    base: Type,
    segment: RustView,
    trait: u32 = 0,
};

const blocks_tried_max: u32 = 64;
const scopes_climbed_max: u32 = 4;

pub fn arguments_in(inference: *Inference, holder: RustView) Collected {
    assert(holder.index() > 0);
    assert(holder.index() < inference.tree.count());

    var arguments: Collected = .{};
    const name = rust_name.name_of(holder, .ident) orelse return arguments;
    const end = argument_end_of(holder);
    var held = holder.children();

    for (0..child_count_max) |_| {
        const child = held.next() orelse break;
        const is_given = child.index() > name.index() and child.token_start() < end;
        if (!is_given) continue;
        if (!rust_lower.is_argument(child.kind())) continue;

        arguments.push(rust_lower.lowered(inference, .{ .node = child.index(), .scope = 0 }));
    }

    return arguments;
}

pub fn built_of(inference: *Inference, head: *const Head.Declared) Type {
    assert(head.holder > 0);
    assert(head.owner > 0);

    const types = inference.types();
    const count = rust_lower.parameter_count_of(inference.view_at(head.owner));
    var parts: Collected = .{};

    for (0..@min(count, rust_lower.collected_max)) |index| {
        const is_given = index < head.arguments.count;

        parts.push(if (is_given) head.arguments.list[index] else inference.fresh());
    }

    return types.make(&.{ .datum = head.owner, .kind = .nominal }, parts.slice());
}

pub fn constructed_of(inference: *Inference, head: *const Head.Declared) Type {
    const built = built_of(inference, head);

    assert(head.holder > 0);
    assert(head.owner > 0);

    if (built == .unknown) return .unknown;

    const scope = rust_lower.scope_open(inference, &.{
        .arguments = inference.types().parts_of(built),
        .itself = built,
        .node = head.owner,
    });

    return rust_lower.constructor_of(inference, .{ .node = head.holder, .scope = scope });
}

pub fn head_of(inference: *Inference, path: RustView, wanted: rust_name.Wanted) Head {
    assert(path.kind() == .path);
    assert(path.index() > 0);

    const segments = Segments.of(path) orelse return .unknown;
    const found = rust_name.found_of(inference.front, path, wanted);

    const arguments = if (found.segment) |held|
        arguments_in(inference, segments.list[held])
    else
        Collected{};

    switch (found.item) {
        .declared => |node| switch (inference.view_at(node).kind()) {
            .item_struct, .item_union => {
                if (found.tail != null) return .unknown;

                return .{ .declared = .{
                    .arguments = arguments,
                    .holder = node,
                    .owner = node,
                } };
            },
            .variant => {
                const owner = inference.tree.parent_of(node) orelse return .unknown;
                return .{ .declared = .{ .holder = node, .owner = owner } };
            },
            .item_enum, .item_type => {},
            else => return .unknown,
        },
        .itself => {},
        .library => |library| {
            const tail = if (found.tail) |held| segments.list[held] else null;
            return constructor_head(inference, library, tail);
        },
        .foreign, .primitive, .unknown => return .unknown,
    }

    const base = inference.types().resolve(rust_lower.named(inference, &found, &arguments));

    return nominal_head(inference, base, if (found.tail) |tail| segments.list[tail] else null);
}

pub fn implementation_solved(inference: *Inference, obligation: *const Obligation) bool {
    const node = obligation.node;

    assert(obligation.kind == .implementation);
    assert(node > inference.root);
    assert(obligation.trait > 0);

    const goal: Goal = .{
        .arguments = obligation.from,
        .held = obligation.to,
        .trait = obligation.trait,
    };

    switch (rust_select.selected_of(inference, &goal)) {
        .ambiguous => {},
        .missing => {
            const coerced = rust_probe.coerced_of(inference, obligation);
            const types = inference.types();
            const is_told = types.is_told(goal.held) and types.is_told(goal.arguments);
            const is_known = coerced != null or is_told;

            if (is_known) inference.record(node, .{
                .function = coerced orelse 0,
                .is_guess = coerced != null,
            });
        },
        .block => |held| {
            const found = rust_select.function_of(inference, &goal, &held, obligation.name);
            const function = found orelse obligation.function;
            const is_guess = held.answer != .yes;
            const is_refused = is_guess and held.is_blanket and function == inference.root;
            if (is_refused) return true;

            inference.record(node, .{ .function = function, .is_guess = is_guess });
        },
        .declared => |answer| {
            const is_outside = obligation.function == 0;
            const covering = if (is_outside)
                rust_select.covering_of(inference, &goal, obligation.name)
            else
                null;

            const is_certain = answer == .yes or is_outside;
            const function = covering orelse obligation.function;
            if (is_certain) inference.record(node, .{ .function = function });
        },
        .outside => inference.record(node, .{ .function = 0 }),
        .waiting => return false,
    }

    return true;
}

pub fn is_solved(inference: *Inference, node: u32) bool {
    assert(node > inference.root);

    const view = inference.view_at(node);

    assert(view.kind() == .expr_path);

    const path = view.child_first_of(.path) orelse return finished(inference, node, .unknown);
    const segments = Segments.of(path) orelse return finished(inference, node, .unknown);
    const is_receiver = segments.count == 1 and path.raw[path.token_start()] == .self_lower;

    if (is_receiver) return finished(inference, node, receiver_held(inference));

    if (rust_lower.type_child_of(view)) |qualified| {
        return is_qualified_solved(inference, node, &.{ .path = path, .qualified = qualified });
    }

    const found = rust_name.found_of(inference.front, path, .value);

    const arguments = if (found.segment) |held|
        arguments_in(inference, segments.list[held])
    else
        Collected{};

    const tail = found.tail orelse {
        return finished(inference, node, value_of(inference, node, &found, &arguments));
    };

    const called: Called = .{
        .arguments = arguments,
        .itself = inference.fresh(),
        .segment = segments.list[tail],
    };

    const is_last = tail + 1 == segments.count;
    const special = if (is_last) special_solved(inference, node, found.item, &called) else null;
    if (special) |is_done| return is_done;

    const start = inference.storage.projections.count();
    var base = rust_lower.named(inference, &found, &arguments);

    for (tail..segments.count - 1) |index| {
        const name = rust_name.name_of(segments.list[index], .ident) orelse {
            return finished(inference, node, .unknown);
        };

        base = inference.project(.named, name.index(), &.{base});
    }

    _ = rust_unify.settle(inference, start);

    return is_member_solved(inference, node, &.{
        .base = base,
        .segment = segments.list[segments.count - 1],
    });
}

pub fn outside_type_of(inference: *Inference, path: RustView) Type {
    assert(path.kind() == .path);
    assert(path.index() > inference.root);

    const segments = Segments.of(path) orelse return .unknown;
    const found = rust_name.found_of(inference.front, path, .type);

    const is_outside = switch (found.item) {
        .foreign, .library => true,
        else => false,
    };

    if (!is_outside) return .unknown;

    const arguments = if (found.segment) |held|
        arguments_in(inference, segments.list[held])
    else
        Collected{};

    return rust_lower.named(inference, &found, &arguments);
}

pub fn pick_take(inference: *Inference, query: *const Query, pick: *const Pick) void {
    assert(inference.holds(pick.callable));
    assert(query.node > inference.root);

    if (pick.scope > 0) bounds_demand(inference, .{ .node = query.node, .scope = pick.scope });

    if (pick.waiting) |goal| {
        inference.obligation_push(.{
            .from = goal.arguments,
            .function = pick.provided,
            .kind = .implementation,
            .name = rust_name.hash_of(query.name, false),
            .node = query.node,
            .to = goal.held,
            .trait = goal.trait,
        });

        return;
    }

    const is_refused = pick.is_weak and pick.function == inference.root;
    if (is_refused) return;

    assert(pick.function > 0 or pick.provided == 0 or pick.answer == .maybe);
    assert(pick.function == 0 or !pick.is_outside);

    const is_doubtful = pick.answer != .yes or (pick.function == 0 and pick.is_weak);

    inference.record(query.node, .{
        .function = pick.function,
        .is_guess = is_doubtful and !pick.is_outside,
    });
}

fn argument_end_of(holder: RustView) u32 {
    assert(holder.index() > 0);
    assert(holder.token_start() < holder.token_end());

    if (holder.kind() != .expr_method_call) return holder.token_end();
    return holder.token_first(.paren_open) orelse holder.token_end();
}

fn bare_of(inference: *Inference, callable: Type) Type {
    assert(inference.holds(callable));

    const types = inference.types();
    const term = types.at(callable);
    const is_unit = term.kind == .callable and term.count == 1;

    return if (is_unit) types.part_at(callable, 0) else callable;
}

fn bounds_demand(inference: *Inference, options: struct { node: u32, scope: u32 }) void {
    const scopes = &inference.storage.scopes;

    assert(options.node > inference.root);
    assert(options.scope < scopes.count());

    var current = options.scope;

    for (0..scopes_climbed_max) |_| {
        if (current == 0) return;

        const row = scopes.get(current);

        if (rust_lower.parameters_of(inference.view_at(row.node))) |generics| {
            var parameters: Parameters = .of(generics);

            for (0..rust_lower.collected_max) |ordinal| {
                const parameter = parameters.next() orelse break;

                holder_demand(inference, options.node, &.{
                    .held = inference.types().part_at(row.arguments, @intCast(ordinal)),
                    .holder = parameter,
                    .scope = current,
                });
            }
        }

        if (rust_lower.clause_of(inference.view_at(row.node))) |clause| {
            var predicates = clause.children_of(.predicate_type);

            for (0..child_count_max) |_| {
                const predicate = predicates.next() orelse break;
                const spelled = rust_lower.type_child_of(predicate) orelse continue;

                holder_demand(inference, options.node, &.{
                    .held = rust_lower.lowered(inference, .{
                        .node = spelled.index(),
                        .scope = current,
                    }),
                    .holder = predicate,
                    .scope = current,
                });
            }
        }

        current = row.outer;
    }
}

fn constructor_head(
    inference: *const Inference,
    library: rust_name.Library,
    tail: ?RustView,
) Head {
    if (tail) |segment| assert(segment.kind() == .path_segment);
    assert(library.name.len > 0);

    if (tail) |segment| {
        const held = constructor_in(inference, library.name, segment) orelse return .unknown;
        return .{ .constructor = held };
    }

    const held = constructor_named(library.name) orelse return .unknown;

    return .{ .constructor = held };
}

fn constructor_in(
    inference: *const Inference,
    family: []const u8,
    segment: RustView,
) ?*const rust_library.Constructor {
    assert(family.len > 0);
    assert(segment.kind() == .path_segment);

    const name = rust_name.name_of(segment, .ident) orelse return null;
    const text = name.text(inference.front.source);

    for (&rust_library.constructors) |*constructor| {
        if (!std.mem.eql(u8, constructor.name, text)) continue;
        if (std.mem.eql(u8, constructor.family, family)) return constructor;
        if (std.mem.endsWith(u8, constructor.family, family)) return constructor;
    }

    return null;
}

fn constructor_named(name: []const u8) ?*const rust_library.Constructor {
    assert(name.len > 0);
    assert(rust_library.constructors.len > 0);

    for (&rust_library.constructors) |*constructor| {
        if (std.mem.eql(u8, constructor.name, name)) return constructor;
    }

    return null;
}

fn constructor_type_of(
    inference: *Inference,
    constructor: *const rust_library.Constructor,
    arguments: *const Collected,
) Type {
    assert(constructor.family.len > 0);
    assert(constructor.signature.len > 0);

    const family = rust_lower.family_index(constructor.family) orelse return .unknown;
    const parameters = rust_library.families[family].parameters;
    var letters = rust_lower.letters_given(parameters, arguments);
    const held = rust_lower.signature_instance(inference, constructor.signature, &letters);

    return bare_of(inference, held);
}

fn declared_value_of(
    inference: *Inference,
    options: struct { declared: u32, node: u32 },
    arguments: *const Collected,
) Type {
    assert(options.declared > 0);
    assert(options.node > 0);

    const declared = options.declared;
    const view = inference.view_at(declared);

    switch (view.kind()) {
        .foreign_item_fn, .item_fn => {
            return function_value_of(
                inference,
                .{ .function = declared, .node = options.node },
                arguments.slice(),
            );
        },
        .const_param, .foreign_item_static, .item_const, .item_static => {
            const spelled = rust_lower.type_child_of(view) orelse return .unknown;
            return rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = 0 });
        },
        .item_struct => return bare_of(
            inference,
            constructed_of(inference, &.{
                .arguments = arguments.*,
                .holder = declared,
                .owner = declared,
            }),
        ),
        .variant => {
            const owner = inference.tree.parent_of(declared) orelse return .unknown;

            return bare_of(
                inference,
                constructed_of(inference, &.{ .holder = declared, .owner = owner }),
            );
        },
        .field_pat, .pat_ident => {
            if (declared <= inference.root) return .unknown;

            const is_rebound = rust_rebound.is_rebound(inference, &.{
                .declared = declared,
                .node = options.node,
            });

            return if (is_rebound) .unknown else inference.held_at(declared);
        },
        else => return .unknown,
    }
}

fn finished(inference: *Inference, node: u32, held: Type) bool {
    assert(node > 0);
    assert(@backingInt(held) < inference.types().terms.count());

    inference.assign(node, held);

    return true;
}

fn function_value_of(
    inference: *Inference,
    options: struct { function: u32, node: u32 },
    arguments: []const Type,
) Type {
    assert(options.node > 0);
    assert(options.function > 0);

    inference.record(options.node, .{ .function = options.function });

    const scope = rust_lower.scope_open(inference, &.{
        .arguments = if (arguments.len > 0) arguments else null,
        .node = options.function,
    });

    bounds_demand(inference, .{ .node = options.node, .scope = scope });

    return rust_lower.signature_of(inference, .{ .function = options.function, .scope = scope });
}

fn holder_demand(inference: *Inference, node: u32, holder: *const Holder) void {
    assert(inference.holds(holder.held));
    assert(node > inference.root);

    var bounds = holder.holder.children_of(.trait_bound);

    for (0..child_count_max) |_| {
        const bound = bounds.next() orelse return;
        if (!rust_lower.is_special(inference, bound)) continue;

        inference.obligation_push(.{
            .from = holder.held,
            .kind = .bounded,
            .node = node,
            .to = rust_lower.lowered(inference, .{ .node = bound.index(), .scope = holder.scope }),
        });
    }
}

fn implementation_demand(inference: *Inference, obligation: *const Obligation) void {
    assert(obligation.kind == .implementation);
    assert(obligation.trait > 0);

    if (implementation_solved(inference, obligation)) return;

    inference.obligation_push(obligation.*);
}

fn is_library_trait_solved(
    inference: *Inference,
    node: u32,
    trait: *const rust_library.Trait,
    called: *const Called,
) bool {
    assert(node > inference.root);
    assert(called.segment.kind() == .path_segment);
    assert(trait.name.len > 0);

    const name = rust_name.name_of(called.segment, .ident) orelse {
        return finished(inference, node, .unknown);
    };

    const text = rust_name.bare_of(name.text(inference.front.source));

    const method = for (trait.methods) |*method| {
        if (std.mem.eql(u8, method.name, text)) break method;
    } else return finished(inference, node, .unknown);

    var letters: Letters = .{ .itself = called.itself };

    for (trait.parameters, 0..) |letter, index| {
        if (index < called.arguments.count) letters.set(letter, called.arguments.list[index]);
    }

    if (rust_probe.is_iterating(trait)) {
        letters.set('T', inference.project(.each, 0, &.{called.itself}));
    }

    const given = arguments_in(inference, called.segment);

    rust_lower.generics_open(inference, method.generics, given.slice(), &letters);

    const held = rust_lower.signature_instance(inference, method.signature, &letters);

    implementation_demand(inference, &.{
        .from = rust_probe.arguments_of(inference, trait, &letters),
        .kind = .implementation,
        .name = rust_name.hash_of(text, false),
        .node = node,
        .to = called.itself,
        .trait = rust_member.library_trait(trait.name),
    });

    return finished(inference, node, held);
}

fn is_member_solved(inference: *Inference, node: u32, member: *const Member) bool {
    const segment = member.segment;

    assert(inference.holds(member.base));
    assert(segment.kind() == .path_segment);
    assert(node > inference.root);

    const types = inference.types();
    const held = types.resolve(member.base);

    const name = rust_name.name_of(segment, .ident) orelse {
        return finished(inference, node, .unknown);
    };

    const text = rust_name.bare_of(name.text(inference.front.source));
    const has_variants = types.at(held).kind == .nominal and member.trait == 0;

    if (has_variants) {
        if (variant_of(inference, types.at(held).datum, text)) |variant| {
            const head: Head.Declared = .{
                .arguments = parts_collected(inference, held),
                .holder = variant,
                .owner = types.at(held).datum,
            };

            return finished(inference, node, constructed_of(inference, &head));
        }
    }

    const arguments = arguments_in(inference, segment);

    const query: Query = .{
        .arguments = if (arguments.count > 0) arguments.slice() else null,
        .given = member.arguments,
        .is_path = true,
        .name = text,
        .node = node,
        .receiver = held,
        .trait = member.trait,
    };

    switch (rust_probe.probe(inference, &query)) {
        .missing => return finished(inference, node, .unknown),
        .picked => |pick| {
            pick_take(inference, &query, &pick);

            return finished(inference, node, pick.callable);
        },
        .waiting => return false,
    }
}

fn is_provided_solved(
    inference: *Inference,
    options: struct { node: u32, trait: u32 },
    called: *const Called,
) bool {
    assert(options.node > inference.root);
    assert(called.segment.kind() == .path_segment);
    assert(options.trait > 0);

    const name = rust_name.name_of(called.segment, .ident) orelse {
        return finished(inference, options.node, .unknown);
    };

    const text = rust_name.bare_of(name.text(inference.front.source));

    const function = trait_function_of(inference, options.trait, text) orelse {
        return is_member_solved(inference, options.node, &.{
            .base = called.itself,
            .segment = called.segment,
            .trait = options.trait,
        });
    };

    const scope = rust_lower.scope_open(inference, &.{
        .arguments = if (called.arguments.count > 0) called.arguments.slice() else null,
        .itself = called.itself,
        .node = options.trait,
    });

    const arguments = arguments_in(inference, called.segment);

    const inner = rust_lower.scope_open(inference, &.{
        .arguments = if (arguments.count > 0) arguments.slice() else null,
        .node = function,
        .outer = scope,
    });

    const held = rust_lower.signature_of(inference, .{ .function = function, .scope = inner });

    bounds_demand(inference, .{ .node = options.node, .scope = inner });

    implementation_demand(inference, &.{
        .from = inference.storage.scopes.get(scope).arguments,
        .function = function,
        .kind = .implementation,
        .name = rust_name.hash_of(text, false),
        .node = options.node,
        .to = called.itself,
        .trait = options.trait,
    });

    return finished(inference, options.node, held);
}

fn is_qualified_solved(
    inference: *Inference,
    node: u32,
    options: *const struct { path: RustView, qualified: RustView },
) bool {
    assert(options.qualified.kind().is_type());
    assert(node > inference.root);
    assert(options.path.kind() == .path);

    const segments = Segments.of(options.path) orelse return finished(inference, node, .unknown);
    const base = rust_lower.lowered(inference, .{ .node = options.qualified.index(), .scope = 0 });
    const last = segments.list[segments.count - 1];

    if (segments.count == 1) {
        return is_member_solved(inference, node, &.{ .base = base, .segment = last });
    }

    const trait = rust_member.trait_before(inference, options.path) orelse {
        return finished(inference, node, .unknown);
    };

    const arguments = arguments_in(inference, segments.list[segments.count - 2]);

    if (trait < inference.tree.count()) {
        return is_provided_solved(
            inference,
            .{ .node = node, .trait = trait },
            &.{ .arguments = arguments, .itself = base, .segment = last },
        );
    }

    const given: Type = if (arguments.count > 0)
        inference.types().make(&.{ .kind = .tuple }, arguments.slice())
    else
        .unknown;

    return is_member_solved(inference, node, &.{
        .arguments = given,
        .base = base,
        .segment = last,
        .trait = trait,
    });
}

fn library_function_of(library: rust_name.Library) ?*const rust_library.Function {
    assert(library.name.len > 0);
    assert(rust_library.functions.len > 0);

    for (&rust_library.functions) |*function| {
        if (!std.mem.eql(u8, function.name, library.name)) continue;
        if (std.mem.eql(u8, function.module, library.module)) return function;
    }

    return null;
}

fn nominal_head(inference: *Inference, base: Type, segment: ?RustView) Head {
    const types = inference.types();

    assert(@backingInt(base) < types.terms.count());
    if (segment) |held| assert(held.kind() == .path_segment);

    if (types.at(base).kind != .nominal) return .unknown;

    const owner = types.at(base).datum;
    const arguments = parts_collected(inference, base);

    const last = segment orelse {
        return .{ .declared = .{ .arguments = arguments, .holder = owner, .owner = owner } };
    };

    const name = rust_name.name_of(last, .ident) orelse return .unknown;
    const text = name.text(inference.front.source);
    const variant = variant_of(inference, owner, text) orelse return .unknown;

    return .{ .declared = .{ .arguments = arguments, .holder = variant, .owner = owner } };
}

fn outside_function_of(
    inference: *const Inference,
    options: struct { name: u32, trait: u32 },
) ?RustView {
    assert(options.trait > 0);
    assert(options.name > 0);

    for (rust_member.blocks_of_trait(inference, options.trait), 0..) |block, tried| {
        if (tried == blocks_tried_max) return null;

        for (rust_member.members_inside(inference, block.key, .{
            .block = block.node,
            .name = options.name,
        })) |member| {
            const view = inference.view_at(member.node);
            if (view.kind() == .impl_item_fn) return view;
        }
    }

    return null;
}

fn outside_function_solved(
    inference: *Inference,
    options: struct { node: u32, trait: u32 },
    called: *const Called,
) ?Type {
    assert(called.segment.kind() == .path_segment);
    assert(options.node > inference.root);
    assert(options.trait > 0);

    const types = inference.types();
    const ident = rust_name.name_of(called.segment, .ident) orelse return null;
    const text = rust_name.bare_of(ident.text(inference.front.source));
    const name = rust_name.hash_of(text, false);

    const function = outside_function_of(inference, .{
        .name = name,
        .trait = options.trait,
    }) orelse return null;

    const signature = function.child_first_of(.signature) orelse return null;
    const receiver = signature.child_first_of(.receiver) orelse return null;
    const spelled = rust_lower.type_last_of(receiver) orelse return null;

    const scope = rust_lower.scope_open(inference, &.{
        .itself = called.itself,
        .node = function.index(),
    });

    var inputs: Collected = .{};

    inputs.push(rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = scope }));

    for (0..signature.children_of(.pat_type).count() + 1) |_| inputs.push(.unknown);

    const given = called.arguments.slice();

    implementation_demand(inference, &.{
        .from = if (given.len > 0) types.make(&.{ .kind = .tuple }, given) else .unknown,
        .kind = .implementation,
        .name = name,
        .node = options.node,
        .to = called.itself,
        .trait = options.trait,
    });

    return types.make(&.{ .kind = .callable }, inputs.slice());
}

fn parts_collected(inference: *const Inference, held: Type) Collected {
    const types = inference.types();

    assert(@backingInt(held) < types.terms.count());
    assert(types.at(held).link == .unknown);

    var collected: Collected = .{};

    for (types.parts_of(held)) |part| collected.push(part);

    return collected;
}

fn receiver_held(inference: *Inference) Type {
    const view = inference.view_at(inference.root);

    assert(inference.root > 0);
    assert(view.index() == inference.root);

    const signature = view.child_first_of(.signature) orelse return .unknown;
    const receiver = signature.child_first_of(.receiver) orelse return .unknown;

    return inference.held_at(receiver.index());
}

fn special_solved(
    inference: *Inference,
    node: u32,
    item: rust_name.Named,
    called: *const Called,
) ?bool {
    assert(called.segment.kind() == .path_segment);
    assert(node > inference.root);

    switch (item) {
        .declared => |declared| {
            if (inference.view_at(declared).kind() != .item_trait) return null;
            return is_provided_solved(inference, .{ .node = node, .trait = declared }, called);
        },
        .foreign => |hash| {
            const trait = rust_member.outside_trait(hash);

            const held = outside_function_solved(
                inference,
                .{ .node = node, .trait = trait },
                called,
            ) orelse {
                return null;
            };

            return finished(inference, node, held);
        },
        .library => |library| {
            if (constructor_in(inference, library.name, called.segment)) |constructor| {
                const arguments = if (called.arguments.count > 0)
                    called.arguments
                else
                    arguments_in(inference, called.segment);

                return finished(
                    inference,
                    node,
                    constructor_type_of(inference, constructor, &arguments),
                );
            }

            const trait = library.trait() orelse return null;

            return is_library_trait_solved(inference, node, trait, called);
        },
        else => return null,
    }
}

fn trait_function_of(inference: *const Inference, trait: u32, name: []const u8) ?u32 {
    assert(trait > 0);
    assert(name.len > 0);

    const hash = rust_name.hash_of(name, false);

    for (rust_member.members_of(inference, hash, Key.trait.with(trait))) |member| {
        if (inference.tree.kind_at(member.node) == .trait_item_fn) return member.node;
    }

    return null;
}

fn value_of(
    inference: *Inference,
    node: u32,
    found: *const rust_name.Found,
    arguments: *const Collected,
) Type {
    assert(node > 0);
    assert(found.tail == null);

    switch (found.item) {
        .declared => |declared| {
            return declared_value_of(inference, .{ .declared = declared, .node = node }, arguments);
        },
        .itself => {
            const itself = inference.types().resolve(rust_lower.itself_of(inference, 0));
            if (inference.types().at(itself).kind != .nominal) return .unknown;

            const owner = inference.types().at(itself).datum;

            return bare_of(
                inference,
                constructed_of(inference, &.{
                    .arguments = parts_collected(inference, itself),
                    .holder = owner,
                    .owner = owner,
                }),
            );
        },
        .library => |library| {
            if (library_function_of(library)) |function| {
                var letters: Letters = .{};
                const given = arguments.slice();

                rust_lower.generics_open(inference, function.generics, given, &letters);

                return rust_lower.signature_instance(inference, function.signature, &letters);
            }

            const constructor = constructor_named(library.name) orelse return .unknown;

            return constructor_type_of(inference, constructor, arguments);
        },
        .foreign, .primitive, .unknown => return .unknown,
    }
}

fn variant_of(inference: *const Inference, owner: u32, name: []const u8) ?u32 {
    assert(owner > 0);
    assert(name.len > 0);

    const hash = rust_name.hash_of(name, false);

    for (rust_member.members_of(inference, hash, Key.field.with(owner))) |member| {
        if (inference.tree.kind_at(member.node) == .variant) return member.node;
    }

    return null;
}

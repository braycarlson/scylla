const std = @import("std");
const assert = std.debug.assert;
const Answer = rust_builtin.Answer;
const Goal = rust_builtin.Goal;
const Inference = @import("rust_infer.zig").Inference;
const Key = rust_member.Key;
const Letters = rust_lower.Letters;
const Obligation = @import("rust_solve.zig").Obligation;
const Pair = rust_type.Pair;
const Predicate = rust_predicate.Predicate;
const Predicates = rust_predicate.Predicates;
const RustView = @import("../rust.zig").View;
const Type = rust_type.Type;
const child_count_max = @import("../view.zig").child_count_max;
const rust = @import("rust.zig");
const rust_bound = @import("rust_bound.zig");
const rust_builtin = @import("rust_builtin.zig");
const rust_fragment = @import("rust_fragment.zig");
const rust_library = @import("rust_library.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_predicate = @import("rust_predicate.zig");
const rust_select = @import("rust_select.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");
const scan = @import("../../text.zig").scan;

const Adjustment = enum {
    exclusive,
    shared,
    value,
};

const Agreed = struct {
    fits: Fits = .{},
    is_untold: bool = false,
    proven: Fits = .{},
};

const Agreement = enum {
    agreed,
    coerced,
    contradicted,
    untold,
};

const Candidate = union(enum) {
    block: u32,
    family: Inherent,
    library: Provided,
    outside: Required,
    trait: Required,

    const Inherent = struct {
        held: Type,
        method: *const rust_library.Method,
    };

    const Provided = struct {
        arguments: Type = .unknown,
        held: Type = .unknown,
        is_hidden: bool = false,
        method: *const rust_library.Method,
        trait: *const rust_library.Trait,
    };

    const Required = struct {
        arguments: Type = .unknown,
        function: u32,
        held: Type = .unknown,
    };

    fn is_formed(candidate: *const Candidate) bool {
        assert(@typeInfo(Candidate).@"union".field_names.len == 5);

        return switch (candidate.*) {
            .block => |node| node > 0,
            .family => |held| held.method.signature.len > 0,
            .library => |held| held.method.signature.len > 0,
            .outside, .trait => |held| held.function > 0,
        };
    }

    fn is_same_block(candidate: *const Candidate, node: u32) bool {
        assert(node > 0);
        assert(@typeInfo(Candidate).@"union".field_names.len == 5);

        return switch (candidate.*) {
            .block => |held| held == node,
            else => false,
        };
    }
};

const Candidates = struct {
    count: u32 = 0,
    extension_start: u32 = 0,
    list: [candidates_max]Candidate = undefined,

    fn holds_block(candidates: *const Candidates, node: u32) bool {
        assert(node > 0);
        assert(candidates.count <= candidates_max);

        for (candidates.list[0..candidates.count]) |candidate| {
            if (candidate.is_same_block(node)) return true;
        }

        return false;
    }

    fn part(candidates: *const Candidates, is_inherent: bool) []const Candidate {
        assert(candidates.extension_start <= candidates.count);
        assert(candidates.count <= candidates_max);

        if (is_inherent) return candidates.list[0..candidates.extension_start];
        return candidates.list[candidates.extension_start..candidates.count];
    }

    fn push(candidates: *Candidates, candidate: *const Candidate) void {
        assert(candidates.count <= candidates_max);
        assert(candidates.list.len == candidates_max);

        if (candidates.count == candidates_max) return;

        candidates.list[candidates.count] = candidate.*;
        candidates.count += 1;
    }
};

const Extent = enum {
    direct,
    parts,
    same,
    whole,
};

const Fits = struct {
    count: u32 = 0,
    list: [fits_max]Candidate = undefined,

    fn push(fits: *Fits, candidate: *const Candidate) void {
        assert(fits.count <= fits_max);
        assert(fits.list.len == fits_max);

        if (fits.count == fits_max) return;

        fits.list[fits.count] = candidate.*;
        fits.count += 1;
    }

    fn slice(fits: *const Fits) []const Candidate {
        assert(fits.count <= fits_max);
        assert(fits.list.len == fits_max);

        return fits.list[0..fits.count];
    }
};

const Opened = struct {
    scope: u32,
    wanted: Type,
};

pub const Outcome = union(enum) {
    missing,
    picked: Pick,
    waiting,
};

pub const Pick = struct {
    answer: Answer = .yes,
    callable: Type,
    function: u32 = 0,
    is_argued: bool = false,
    is_bound: bool = false,
    is_outside: bool = false,
    is_rivaled: bool = false,
    is_told: bool = false,
    is_weak: bool = false,
    provided: u32 = 0,
    scope: u32 = 0,
    waiting: ?Goal = null,
};

const Probe = struct {
    has_weak: bool = false,
    is_weak: bool = false,
    query: *const Query,
};

pub const Query = struct {
    arguments: ?[]const Type = null,
    given: Type = .unknown,
    is_path: bool = false,
    name: []const u8,
    node: u32,
    receiver: Type,
    trait: u32 = 0,
};

pub const Steps = struct {
    count: u32 = 0,
    is_open: bool = false,
    list: [steps_max]Type = undefined,

    pub fn of(inference: *Inference, base: Type) Steps {
        const types = inference.types();

        assert(@backingInt(base) < types.terms.count());
        assert(steps_max > 1);

        var steps: Steps = .{};
        var current = types.resolve(base);

        for (0..steps_max - 1) |_| {
            const kind = types.at(current).kind;

            if (kind.is_unsolved()) {
                steps.is_open = true;
                return steps;
            }

            if (kind == .unknown) return steps;

            steps.push(current);

            if (kind == .array) {
                steps.push(types.single(&.{ .kind = .slice }, types.part_at(current, 0)));
                return steps;
            }

            if (kind == .pointer) return steps;

            const start = inference.storage.projections.count();
            const next = rust_unify.target_of(inference, current);

            _ = rust_unify.settle(inference, start);

            current = types.resolve(next);
        }

        return steps;
    }

    pub fn slice(steps: *const Steps) []const Type {
        assert(steps.count <= steps_max);
        assert(steps.list.len == steps_max);

        return steps.list[0..steps.count];
    }

    fn push(steps: *Steps, held: Type) void {
        assert(steps.count < steps_max);
        assert(steps.list.len == steps_max);

        if (held == .unknown) return;

        steps.list[steps.count] = held;
        steps.count += 1;
    }
};

const blocks_tried_max: u32 = 64;
const candidates_max: u32 = 128;
const fits_max: u32 = 16;
const steps_max: u32 = 16;

const iterator_traits = [_][]const u8{
    "DoubleEndedIterator",
    "ExactSizeIterator",
    "Iterator",
};

pub fn arguments_of(
    inference: *Inference,
    trait: *const rust_library.Trait,
    letters: *Letters,
) Type {
    assert(trait.name.len > 0);
    assert(trait.parameters.len < rust_lower.collected_max);

    if (trait.parameters.len == 0) return .unknown;

    var arguments: rust_lower.Collected = .{};

    for (trait.parameters) |letter| arguments.push(letters.at(inference, letter));

    return inference.types().make(&.{ .kind = .tuple }, arguments.slice());
}

pub fn coerced_of(inference: *Inference, obligation: *const Obligation) ?u32 {
    assert(obligation.kind == .implementation);
    assert(obligation.trait > 0);

    if (is_reflexive(inference, obligation.trait)) return null;
    if (rust.spans_files(inference.front)) return null;

    const goal: Goal = .{ .held = obligation.to, .trait = obligation.trait };
    const mark = inference.mark();
    defer inference.rewind(&mark);

    const implemented = switch (rust_select.selected_of(inference, &goal)) {
        .block => |held| held,
        else => return null,
    };

    const given = arguments_given(inference, &goal, &implemented);
    const pair: Pair = .{ .from = obligation.from, .to = given };
    if (!rust_unify.coerces_in_parts(inference, pair)) return null;

    const member = rust_select.function_of(inference, &goal, &implemented, obligation.name);
    const function = member orelse obligation.function;
    if (function == 0) return null;

    const outer = if (member == null)
        trait_open(inference, &goal, &implemented)
    else
        implemented.scope;

    const scope = rust_lower.scope_open(inference, &.{ .node = function, .outer = outer });
    const callable = item_type_of(inference, .{ .item = function, .scope = scope });
    const mark_opened = inference.mark();
    const agreement_plain = agreement_of(inference, obligation.node, callable, .same);
    if (agreement_plain != .contradicted) return null;

    inference.rewind(&mark_opened);

    const agreement = agreement_of(inference, obligation.node, callable, .parts);
    return if (agreement == .contradicted) null else function;
}

pub fn is_iterating(trait: *const rust_library.Trait) bool {
    assert(trait.name.len > 0);
    assert(iterator_traits.len > 0);

    return scan.word_in(&iterator_traits, trait.name);
}

pub fn probe(inference: *Inference, query: *const Query) Outcome {
    const types = inference.types();

    assert(query.name.len > 0);
    assert(query.node < inference.tree.count());

    const steps: Steps = if (query.is_path)
        path_steps_of(inference, query.receiver)
    else
        .of(inference, query.receiver);

    if (steps.count == 0) return if (steps.is_open) .waiting else .missing;

    if (inference.phase != .forced) {
        const last = types.at(steps.list[steps.count - 1]).kind;
        const is_early = steps.is_open or last == .float or last == .integer;
        if (is_early) return .waiting;
    }

    const candidates = candidates_of(inference, query, &steps);
    var held: Probe = .{ .query = query };

    switch (steps_probed(inference, &held, &steps, &candidates)) {
        .missing => {},
        else => |outcome| return outcome,
    }

    if (held.has_weak) {
        held.is_weak = true;

        switch (steps_probed(inference, &held, &steps, &candidates)) {
            .missing => {},
            else => |outcome| return outcome,
        }
    }

    return if (steps.is_open) .waiting else .missing;
}

pub fn receiver_of(inference: *Inference, function: RustView, scope: u32) ?Type {
    assert(function.index() > 0);
    assert(scope < inference.storage.scopes.count());

    const signature = function.child_first_of(.signature) orelse return null;
    const receiver = signature.child_first_of(.receiver) orelse return null;
    const spelled = rust_lower.type_last_of(receiver) orelse return null;

    return rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = scope });
}

fn adjusted_of(inference: *Inference, step: Type, adjustment: Adjustment) Type {
    assert(step != .unknown);
    assert(@backingInt(step) < inference.types().terms.count());

    return switch (adjustment) {
        .exclusive => inference.types().single(&.{ .datum = 1, .kind = .reference }, step),
        .shared => inference.types().single(&.{ .kind = .reference }, step),
        .value => step,
    };
}

fn agreed_of(
    inference: *Inference,
    query: *const Query,
    fits: *const Fits,
    adjusted: Type,
) Agreed {
    assert(fits.count > 1);
    assert(adjusted != .unknown);

    var agreed: Agreed = .{};

    for (fits.slice()) |candidate| {
        const mark = inference.mark();
        const tried = applied(inference, query, &candidate, adjusted);
        const agreement: Agreement = if (tried) |pick|
            agreement_of(inference, query.node, pick.callable, .whole)
        else
            .contradicted;

        inference.rewind(&mark);

        const pick = tried orelse continue;
        if (agreement == .contradicted) continue;

        const is_proven = pick.answer == .yes or pick.is_argued;

        agreed.fits.push(&candidate);

        if (is_proven) agreed.proven.push(&candidate);
        if (agreement == .untold) agreed.is_untold = true;
    }

    return agreed;
}

fn agreement_at(
    inference: *Inference,
    query: *const Query,
    candidate: *const Candidate,
    callable: Type,
) Agreement {
    assert(candidate.is_formed());
    assert(inference.holds(callable));

    const item = switch (candidate.*) {
        .block => |held| held,
        else => return .agreed,
    };

    const block = inference.view_at(item).parent() orelse return .agreed;
    if (block.child_first_of(.path) == null) return .agreed;

    const mark = inference.mark();
    const agreement = agreement_of(inference, query.node, callable, .parts);

    inference.rewind(&mark);

    const argument = argument_of(block);
    const is_open = argument != null;
    const is_moot = agreement == .untold and !is_open;
    if (is_moot) return .agreed;

    const is_divided = is_open and agreement == .agreed and rust.spans_files(inference.front);
    if (!is_divided) return agreement;

    const extent: Extent = if (argument.?.kind() == .type_ptr) .same else .direct;
    const exact = agreement_of(inference, query.node, callable, extent);

    inference.rewind(&mark);

    return if (exact == .contradicted) .coerced else agreement;
}

fn agreement_of(inference: *Inference, node: u32, callable: Type, extent: Extent) Agreement {
    assert(inference.holds(callable));
    assert(node > 0);

    const types = inference.types();
    const view = inference.view_at(node);
    const is_path = view.kind() == .expr_path;

    if (types.at(callable).kind != .callable) return .agreed;

    const caller = if (is_path) view.parent() orelse return .agreed else view;
    const call = caller.as_call() orelse return .agreed;
    var arguments = call.arguments();
    var index: u32 = if (is_path) 0 else 1;
    var agreement: Agreement = .agreed;

    for (0..child_count_max) |_| {
        const argument = arguments.next() orelse return agreement;
        const wanted = types.part_at(callable, index);

        index += 1;

        if (index >= types.at(callable).count) return .contradicted;

        const slot = types.resolve(inference.slot_at(argument.index()).held);
        const kind = types.at(slot).kind;
        const is_untold = kind == .unknown or kind.is_unsolved();

        if (is_untold) agreement = .untold;
        if (kind == .unknown) continue;

        const pair: Pair = .{ .from = slot, .to = wanted };

        const is_taken = switch (extent) {
            .direct => types.at(types.resolve(wanted)).kind == .bounded or
                is_pointed_at(inference, pair) or rust_unify.unify(inference, pair),
            .parts => rust_unify.coerces_in_parts(inference, pair),
            .same => rust_unify.unify(inference, pair),
            .whole => rust_unify.coerces(inference, pair),
        };

        if (!is_taken) return .contradicted;
    }

    return agreement;
}

fn applied(
    inference: *Inference,
    query: *const Query,
    candidate: *const Candidate,
    adjusted: Type,
) ?Pick {
    assert(candidate.is_formed());
    assert(adjusted != .unknown);
    assert(query.name.len > 0);

    const start = inference.storage.projections.count();

    const pick = switch (candidate.*) {
        .block => |function| block_applied(inference, query, function, adjusted),
        .family => |held| family_applied(inference, query, &held, adjusted),
        .library => |held| library_applied(inference, query, &held, adjusted),
        .outside => |held| outside_applied(inference, query, &held, adjusted),
        .trait => |held| trait_applied(inference, query, &held, adjusted),
    };

    _ = rust_unify.settle(inference, start);

    var held = pick orelse return null;

    held.callable = inference.types().resolve(held.callable);

    return if (has_arity(inference, query, held.callable)) held else null;
}

fn argument_of(block: RustView) ?RustView {
    assert(block.kind() == .item_impl);
    assert(block.index() > 0);

    const path = block.child_first_of(.path) orelse return null;
    const segment = path.children_of(.path_segment).last() orelse return null;

    return rust_lower.type_child_of(segment);
}

fn arguments_given(
    inference: *Inference,
    goal: *const Goal,
    implemented: *const rust_select.Implemented,
) Type {
    assert(goal.trait > 0);
    assert(implemented.block > 0);

    return rust_predicate.arguments_of(inference, &.{
        .bound = implemented.block,
        .held = goal.held,
        .scope = implemented.scope,
        .trait = goal.trait,
    });
}

fn block_applied(
    inference: *Inference,
    query: *const Query,
    item: u32,
    adjusted: Type,
) ?Pick {
    assert(item > 0);
    assert(adjusted != .unknown);

    const types = inference.types();
    const view = inference.view_at(item);
    const block = view.parent() orelse return null;
    const scope = rust_bound.block_open(inference, block.index());
    const itself = types.resolve(inference.storage.scopes.get(scope).itself);
    const is_blanket = types.at(itself).kind == .variable;
    const opened = item_opened(inference, query, item, .{ .scope = scope, .wanted = itself }) orelse
        return null;

    types.is_vague = false;

    if (!rust_unify.unify(inference, .{ .from = opened.wanted, .to = adjusted })) return null;

    const is_vague = types.is_vague;
    const is_reference = types.at(itself).kind == .reference;
    const forwarded = types.at(types.resolve(types.peeled(itself)));
    const is_untold = is_vague and is_reference and forwarded.kind == .variable;
    if (is_untold) return null;

    const bound = trait_bounding(inference, block, types.resolve(itself));
    const is_declared = if (bound) |trait| trait < inference.tree.count() else false;
    if (is_declared) return null;

    const held = rust_select.conditions_answer(inference, .{
        .block = block.index(),
        .scope = scope,
    });

    const is_uncovered = bound != null and (is_vague or held != .yes);
    if (is_uncovered) return null;

    const is_generic = argument_of(block) != null;
    const is_argued = is_generic and !is_vague and held == .yes;
    const is_doubtful = is_vague or is_generic;
    const answer: Answer = if (is_doubtful) held.least(.maybe) else held;
    if (answer == .no) return null;

    const callable = item_type_of(inference, .{ .item = item, .scope = opened.scope });
    const trait = rust_member.trait_of_block(inference, block) orelse 0;
    const is_operator = trait > 0 and rust_predicate.is_operator(trait);

    return .{
        .answer = answer,
        .callable = callable,
        .function = item,
        .is_argued = is_argued,
        .is_bound = bound != null,
        .is_rivaled = is_operator and
            rust_unify.family_of(inference, types.peeled(itself)) != null,
        .is_told = is_argued and is_told_by(inference, item, callable, &.{
            .bound = block.index(),
            .held = itself,
            .scope = scope,
            .trait = trait,
        }),
        .is_weak = is_blanket and answer == .maybe,
        .scope = opened.scope,
    };
}

fn blocks_push(
    inference: *Inference,
    query: *const Query,
    candidates: *Candidates,
    key: u64,
    is_inherent: bool,
) void {
    assert(candidates.count <= candidates_max);
    assert(key >> 32 <= @backingInt(Key.tuple));
    assert(inference.storage.is_indexed);

    const is_refused = is_inherent and (key == 0 or query.trait > 0);
    if (is_refused) return;

    const hash = rust_name.hash_of(query.name, false);
    var asked: u32 = 0;
    var is_taken = is_inherent;

    for (rust_member.members_of(inference, hash, key)) |member| {
        if (candidates.count == candidates_max) break;

        const is_plain = member.trait == 0;
        if (is_plain != is_inherent) continue;

        const is_item = switch (inference.tree.kind_at(member.node)) {
            .impl_item_const => query.is_path,
            .impl_item_fn => true,
            else => false,
        };

        if (!is_item) continue;

        if (member.trait != asked) {
            asked = member.trait;
            is_taken = is_outside(inference, query, member.trait);
        }

        if (!is_taken) continue;
        if (candidates.holds_block(member.node)) continue;

        candidates.push(&.{ .block = member.node });
    }
}

fn candidates_of(inference: *Inference, query: *const Query, steps: *const Steps) Candidates {
    assert(steps.count > 0);
    assert(query.name.len > 0);

    var candidates: Candidates = .{};

    for (steps.slice()) |step| inherent_push(inference, query, &candidates, step);

    candidates.extension_start = candidates.count;

    for (steps.slice()) |step| {
        const is_skipped = inference.types().at(step).kind == .reference and !query.is_path;
        if (is_skipped) continue;

        const key = rust_member.key_of(inference, step);

        blocks_push(inference, query, &candidates, key, false);
    }

    blocks_push(inference, query, &candidates, 0, false);

    const hash = rust_name.hash_of(query.name, false);

    for (rust_member.members_of_traits(inference, hash)) |member| {
        if (candidates.count == candidates_max) break;
        if (!is_provided(inference, query, member.node)) continue;
        if (!is_present(inference, query, member.node)) continue;

        candidates.push(&.{ .trait = .{ .function = member.node } });
    }

    for (&rust_library.traits, 0..) |*trait, index| {
        const identity = inference.storage.identities[index];
        const is_refused = query.trait > 0 and query.trait != identity;
        if (is_refused) continue;

        const is_visible = trait.is_prelude or
            inference.storage.traits.isSet(index) or
            query.trait == identity or
            inference.implemented == identity;
        const is_reachable = is_visible or inference.storage.has_globs;
        if (!is_reachable) continue;

        for (methods_named(trait.methods, query.name)) |*method| {
            candidates.push(&.{ .library = .{
                .is_hidden = !is_visible,
                .method = method,
                .trait = trait,
            } });
        }
    }

    return candidates;
}

fn family_applied(
    inference: *Inference,
    query: *const Query,
    candidate: *const Candidate.Inherent,
    adjusted: Type,
) ?Pick {
    const family = rust_unify.family_of(inference, candidate.held) orelse return null;
    const method = candidate.method;

    assert(method.signature.len > 0);
    assert(adjusted != .unknown);

    var letters: Letters = .of(inference, candidate.held, family.parameters);

    rust_lower.generics_open(inference, method.generics, query.arguments orelse &.{}, &letters);

    const callable = rust_lower.signature_instance(inference, method.signature, &letters);

    if (!query.is_path) {
        const receiver = inference.types().part_at(callable, 0);
        if (!rust_unify.unify(inference, .{ .from = receiver, .to = adjusted })) return null;
    }

    return .{ .callable = callable };
}

fn has_arity(inference: *Inference, query: *const Query, callable: Type) bool {
    assert(inference.holds(callable));

    const types = inference.types();
    const view = inference.view_at(query.node);
    const term = types.at(callable);

    assert(query.node > 0);
    assert(term.link == .unknown);

    if (term.kind != .callable) return true;

    const caller = if (query.is_path) view.parent() orelse return true else view;
    const is_caller = !query.is_path or
        (caller.kind() == .expr_call and inference.slot_at(query.node).is_head);
    if (!is_caller) return true;

    const call = caller.as_call() orelse return true;
    const arguments = call.arguments();
    const given = arguments.count() + @intFromBool(!query.is_path);

    return given + 1 == term.count;
}

fn inherent_push(
    inference: *Inference,
    query: *const Query,
    candidates: *Candidates,
    step: Type,
) void {
    assert(inference.holds(step));
    assert(query.name.len > 0);

    const kind = inference.types().at(step).kind;

    if (kind.has_bounds()) {
        const predicates: Predicates = .of(inference, step);

        for (predicates.slice()) |*predicate| {
            required_push(inference, query, candidates, predicate);
        }
    }

    if (kind == .reference) return;

    const start = candidates.count;

    blocks_push(inference, query, candidates, rust_member.key_of(inference, step), true);

    const is_declared = candidates.count > start;
    if (is_declared) return;
    if (query.trait > 0) return;

    const family = rust_unify.family_of(inference, step) orelse return;

    for (methods_named(family.methods, query.name)) |*method| {
        const lacks_receiver = !query.is_path and !takes_itself(method.signature);
        if (lacks_receiver) continue;

        candidates.push(&.{ .family = .{ .held = step, .method = method } });
    }
}

fn is_foreign_step(inference: *Inference, step: Type) bool {
    const types = inference.types();

    assert(inference.holds(step));
    assert(types.at(step).link == .unknown);

    var current = step;

    for (0..rust_type.references_max) |_| {
        const term = types.at(current);
        if (term.kind == .foreign) return true;

        if (term.kind.has_bounds()) {
            const predicates: Predicates = .of(inference, current);
            return predicates.has_outside(inference);
        }

        if (term.kind != .reference) return false;

        current = types.resolve(types.part_at(current, 0));
    }

    return false;
}

fn is_generated(inference: *Inference, query: *const Query, step: Type) bool {
    assert(inference.holds(step));
    assert(query.name.len > 0);

    const term = inference.types().at(step);
    const hash = rust_name.hash_of(query.name, false);
    if (term.kind != .nominal) return false;
    if (rust_member.members_of(inference, hash, Key.field.with(term.datum)).len == 0) return false;

    for (rust_member.members_of(inference, hash, rust_member.key_of(inference, step))) |member| {
        const block = inference.tree.parent_of(member.node) orelse continue;
        if (inference.view_at(block).child_first_of(.path) == null) return false;
    }

    return rust.is_transformed(inference.front, .{ .rust = inference.view_at(term.datum) });
}

fn is_listed(inference: *const Inference, held: Type) bool {
    const types = inference.types();

    assert(inference.holds(held));
    assert(rust_library.families.len > 0);

    return switch (types.at(types.resolve(held)).kind) {
        .array, .library, .pointer, .primitive, .slice, .tuple => true,
        else => false,
    };
}

fn is_object_of(inference: *const Inference, predicate: *const Predicate) bool {
    assert(predicate.trait > 0);
    assert(inference.holds(predicate.held));

    const term = inference.storage.types.at(predicate.held);
    if (term.kind != .bounded) return false;
    if (term.node == 0) return true;

    const above = inference.tree.parent_of(predicate.bound) orelse return false;

    return above == term.node and inference.tree.kind_at(above) == .type_trait_object;
}

fn is_outside(inference: *const Inference, query: *const Query, trait: u32) bool {
    assert(trait > 0);
    assert(query.name.len > 0);

    if (trait < inference.tree.count()) return false;

    const is_other = query.trait > 0 and query.trait != trait;
    if (is_other) return false;

    const row = rust_member.library_row_of(inference, trait) orelse return true;

    return methods_named(row.methods, query.name).len == 0;
}

fn is_pointed_at(inference: *Inference, pair: Pair) bool {
    assert(inference.holds(pair.from));
    assert(inference.holds(pair.to));

    const types = inference.types();
    const from = types.at(types.resolve(pair.from)).kind;
    const to = types.at(types.resolve(pair.to)).kind;

    return from == .reference and to == .pointer;
}

fn is_present(inference: *const Inference, query: *const Query, item: u32) bool {
    assert(item > 0);
    assert(query.node > 0);

    const trait = inference.tree.parent_of(item) orelse return false;
    const is_given = query.trait == trait or inference.implemented == trait;
    if (is_given) return true;

    const front = inference.front;
    const name = (rust_name.name_of(inference.view_at(trait), .ident) orelse return true).span();
    const origin = rust_fragment.origin_of(front, inference.view_at(query.node));
    const presence = rust.presence_of(front, &.{ .name = name, .node = origin.index() });
    if (presence != .absent) return true;
    return inference.storage.names(front, rust_name.hash_of(name.text(front.source), true));
}

fn is_provided(inference: *const Inference, query: *const Query, node: u32) bool {
    assert(node > 0);
    assert(node < inference.tree.count());

    if (query.trait > 0) {
        const trait = inference.tree.parent_of(node) orelse return false;
        if (trait != query.trait) return false;
    }

    return switch (inference.tree.kind_at(node)) {
        .trait_item_const => query.is_path,
        .trait_item_fn => true,
        else => false,
    };
}

fn is_reflexive(inference: *const Inference, trait: u32) bool {
    assert(trait > 0);
    assert(inference.storage.is_indexed);

    if (trait < inference.tree.count()) return false;

    const row = rust_member.library_row_of(inference, trait) orelse return false;

    return rust_builtin.is_conversion(row.name);
}

fn is_told_by(
    inference: *Inference,
    item: u32,
    callable: Type,
    predicate: *const Predicate,
) bool {
    assert(inference.holds(callable));
    assert(item > predicate.bound);

    const types = inference.types();
    const is_open = predicate.trait == 0 or types.at(callable).kind != .callable;
    if (is_open) return false;

    const given = types.resolve(rust_predicate.arguments_of(inference, predicate));
    const count = types.at(given).count;
    const is_empty = types.at(given).kind != .tuple or count == 0;
    if (is_empty) return false;

    const signature = inference.view_at(item).child_first_of(.signature) orelse return false;
    const start: u32 = if (signature.child_first_of(.receiver) == null) 0 else 1;

    for (0..count) |place| {
        const argument = types.part_at(given, @intCast(place));

        const is_taken = for (start..types.at(callable).count - 1) |index| {
            const input = types.part_at(callable, @intCast(index));
            if (types.is_same(.{ .from = argument, .to = input })) break true;
        } else false;

        if (!is_taken) return false;
    }

    return true;
}

fn item_opened(
    inference: *Inference,
    query: *const Query,
    item: u32,
    above: Opened,
) ?Opened {
    assert(item > 0);
    assert(above.scope < inference.storage.scopes.count());

    const view = inference.view_at(item);

    switch (view.kind()) {
        .impl_item_const, .trait_item_const => return above,
        else => {},
    }

    const scope = rust_lower.scope_open(inference, &.{
        .arguments = query.arguments,
        .node = item,
        .outer = above.scope,
    });

    if (query.is_path) return .{ .scope = scope, .wanted = above.wanted };

    const receiver = receiver_of(inference, view, scope) orelse return null;

    return .{ .scope = scope, .wanted = receiver };
}

fn item_type_of(inference: *Inference, options: struct { item: u32, scope: u32 }) Type {
    assert(options.item > 0);
    assert(options.scope < inference.storage.scopes.count());

    const view = inference.view_at(options.item);

    switch (view.kind()) {
        .impl_item_const, .trait_item_const => {
            const spelled = rust_lower.type_child_of(view) orelse return .unknown;

            return rust_lower.lowered(inference, .{
                .node = spelled.index(),
                .scope = options.scope,
            });
        },
        else => return rust_lower.signature_of(inference, .{
            .function = options.item,
            .scope = options.scope,
        }),
    }
}

fn library_applied(
    inference: *Inference,
    query: *const Query,
    candidate: *const Candidate.Provided,
    adjusted: Type,
) ?Pick {
    const method = candidate.method;
    const trait = candidate.trait;

    assert(method.signature.len > 0);
    assert(adjusted != .unknown);

    const lacks_receiver = !query.is_path and !takes_itself(method.signature);
    if (lacks_receiver) return null;

    const itself = if (query.is_path) adjusted else inference.fresh();
    var letters: Letters = .{ .itself = itself };

    if (is_iterating(trait)) letters.set('T', inference.project(.each, 0, &.{itself}));

    rust_lower.generics_open(inference, method.generics, query.arguments orelse &.{}, &letters);

    const callable = rust_lower.signature_instance(inference, method.signature, &letters);

    if (!query.is_path) {
        const types = inference.types();
        const receiver = types.part_at(callable, 0);
        const is_narrowed = std.mem.startsWith(u8, method.signature, "self: Iter<");

        if (is_narrowed) {
            const each = types.part_at(receiver, 0);
            const item = letters.at(inference, 'T');
            if (!rust_unify.unify(inference, .{ .from = itself, .to = adjusted })) return null;
            _ = rust_unify.unify(inference, .{ .from = each, .to = item });
        } else {
            const fits = rust_unify.unify(inference, .{ .from = receiver, .to = adjusted });
            if (!fits) return null;
        }
    }

    const arguments = arguments_of(inference, trait, &letters);

    const pick: Pick = .{
        .callable = callable,
        .is_bound = candidate.held != .unknown,
        .is_weak = candidate.is_hidden,
    };

    for ([_]Type{ candidate.arguments, query.given }) |given| {
        const is_compared = given != .unknown and arguments != .unknown;
        if (!is_compared) continue;
        if (!rust_unify.unify(inference, .{ .from = arguments, .to = given })) return null;
    }

    if (candidate.held != .unknown) return pick;

    const goal: Goal = .{
        .arguments = arguments,
        .held = itself,
        .trait = rust_member.library_trait(trait.name),
    };

    return library_selected(inference, query, &goal, &pick, is_iterating(trait));
}

fn library_selected(
    inference: *Inference,
    query: *const Query,
    goal: *const Goal,
    pick: *const Pick,
    is_known_only: bool,
) ?Pick {
    assert(goal.trait > 0);
    assert(pick.function == 0);

    var held = pick.*;

    switch (rust_select.selected_of(inference, goal)) {
        .ambiguous => held.answer = .maybe,
        .block => |implemented| {
            const name = rust_name.hash_of(query.name, false);
            const function = rust_select.function_of(inference, goal, &implemented, name);

            held.answer = implemented.answer;
            held.function = function orelse 0;
            held.is_weak = held.is_weak or
                (implemented.is_blanket and implemented.answer == .maybe);

            const is_typed = held.function > 0 and !held.is_weak;

            if (is_typed) {
                held.scope = rust_lower.scope_open(inference, &.{
                    .arguments = query.arguments,
                    .node = held.function,
                    .outer = implemented.scope,
                });

                held.callable = item_type_of(inference, .{
                    .item = held.function,
                    .scope = held.scope,
                });
            }
        },
        .declared => |answer| {
            const is_refused = is_known_only and answer == .maybe;
            if (is_refused) return null;

            held.answer = answer;
        },
        .missing => return null,
        .outside => {
            held.answer = .maybe;
            held.is_outside = true;
        },
        .waiting => {
            held.answer = .maybe;
            held.waiting = goal.*;
        },
    }

    return held;
}

fn method_order(name: []const u8, method: rust_library.Method) std.math.Order {
    assert(name.len > 0);
    assert(method.name.len > 0);

    return std.mem.order(u8, name, method.name);
}

fn methods_named(
    methods: []const rust_library.Method,
    name: []const u8,
) []const rust_library.Method {
    assert(name.len > 0);
    assert(methods.len <= std.math.maxInt(u16));

    const start, const stop = std.sort.equalRange(
        rust_library.Method,
        methods,
        name,
        method_order,
    );

    assert(start <= stop);

    return methods[start..stop];
}

fn outside_applied(
    inference: *Inference,
    query: *const Query,
    candidate: *const Candidate.Required,
    adjusted: Type,
) ?Pick {
    assert(candidate.function > 0);
    assert(inference.holds(candidate.held));

    const block = inference.view_at(candidate.function).parent() orelse return null;

    const scope = rust_lower.scope_open(inference, &.{
        .itself = candidate.held,
        .node = block.index(),
    });

    const above: Opened = .{ .scope = scope, .wanted = candidate.held };
    const opened = item_opened(inference, query, candidate.function, above) orelse return null;
    if (!rust_unify.unify(inference, .{ .from = opened.wanted, .to = adjusted })) return null;

    return .{ .callable = .unknown, .is_bound = true };
}

fn outside_push(
    inference: *Inference,
    query: *const Query,
    candidates: *Candidates,
    predicate: *const Predicate,
) void {
    assert(predicate.trait >= inference.tree.count());
    assert(inference.holds(predicate.held));

    const hash = rust_name.hash_of(query.name, false);

    const goal: Goal = .{
        .arguments = rust_predicate.arguments_of(inference, predicate),
        .held = predicate.held,
        .trait = predicate.trait,
    };

    if (rust_select.covering_of(inference, &goal, hash)) |function| {
        return candidates.push(&.{ .block = function });
    }

    for (rust_member.blocks_of_trait(inference, predicate.trait), 0..) |block, count| {
        if (count == blocks_tried_max) return;

        const members = rust_member.members_inside(inference, block.key, .{
            .block = block.node,
            .name = hash,
        });

        if (members.len == 0) continue;

        return candidates.push(&.{ .outside = .{
            .function = members[0].node,
            .held = predicate.held,
        } });
    }
}

fn path_steps_of(inference: *Inference, base: Type) Steps {
    assert(inference.holds(base));

    const types = inference.types();
    const held = types.resolve(base);
    const kind = types.at(held).kind;
    const is_open = kind.is_unsolved();
    var steps: Steps = .{ .is_open = is_open };

    if (!is_open) steps.push(held);

    return steps;
}

fn picked_in(
    inference: *Inference,
    held: *Probe,
    candidates: *const Candidates,
    adjusted: Type,
) Outcome {
    assert(inference.holds(adjusted));
    assert(candidates.count <= candidates_max);

    for ([_]bool{ true, false }) |is_inherent| {
        const outcome = picked_of(inference, held, candidates.part(is_inherent), adjusted);
        if (outcome != .missing) return outcome;
    }

    return .missing;
}

fn picked_of(
    inference: *Inference,
    held: *Probe,
    candidates: []const Candidate,
    adjusted: Type,
) Outcome {
    assert(candidates.len <= candidates_max);
    assert(inference.holds(adjusted));

    if (adjusted == .unknown) return .missing;

    const query = held.query;
    var fits: Fits = .{};

    for (candidates) |candidate| {
        const mark = inference.mark();
        const tried = applied(inference, query, &candidate, adjusted);

        inference.rewind(&mark);

        const pick = tried orelse continue;
        const is_refused = pick.is_weak and !held.is_weak;

        if (is_refused) {
            held.has_weak = true;
            continue;
        }

        fits.push(&candidate);
    }

    if (fits.count == 0) return .missing;

    if (fits.count > 1) {
        const agreed = agreed_of(inference, query, &fits, adjusted);
        const is_early = agreed.is_untold and inference.phase == .patient;
        if (agreed.fits.count == 0) return refused_of(inference, fits.slice());
        if (is_early) return .waiting;

        fits = if (agreed.proven.count == 1) agreed.proven else agreed.fits;

        if (fits.count > 1) {
            if (inference.phase != .forced) return .waiting;

            const twin = twin_of(inference, fits.slice()) orelse return .missing;

            fits = .{};
            fits.push(&twin);
        }
    }

    return settled_of(inference, query, &fits.list[0], adjusted);
}

fn refused_of(inference: *const Inference, candidates: []const Candidate) Outcome {
    assert(candidates.len > 0);
    assert(candidates.len <= candidates_max);

    for (candidates) |candidate| {
        const item = switch (candidate) {
            .block => |held| held,
            else => return .missing,
        };

        const block = inference.view_at(item).parent() orelse return .missing;
        if (argument_of(block) == null) return .missing;
    }

    return .{ .picked = .{ .answer = .maybe, .callable = .unknown, .is_outside = true } };
}

fn required_push(
    inference: *Inference,
    query: *const Query,
    candidates: *Candidates,
    predicate: *const Predicate,
) void {
    assert(predicate.trait > 0);
    assert(inference.holds(predicate.held));

    const is_other = query.trait > 0 and query.trait != predicate.trait;
    if (is_other) return;

    if (predicate.trait >= inference.tree.count()) {
        const row = rust_member.library_row_of(inference, predicate.trait) orelse {
            return outside_push(inference, query, candidates, predicate);
        };

        const is_object = is_object_of(inference, predicate);
        const objects: []const rust_library.Method = if (is_object) row.object_methods else &.{};

        for ([_][]const rust_library.Method{ row.methods, objects }) |methods| {
            for (methods_named(methods, query.name)) |*method| {
                candidates.push(&.{ .library = .{
                    .arguments = rust_predicate.arguments_of(inference, predicate),
                    .held = predicate.held,
                    .method = method,
                    .trait = row,
                } });
            }
        }

        return;
    }

    const hash = rust_name.hash_of(query.name, false);
    const key = Key.trait.with(predicate.trait);

    for (rust_member.members_of(inference, hash, key)) |member| {
        if (!is_provided(inference, query, member.node)) continue;

        candidates.push(&.{ .trait = .{
            .arguments = rust_predicate.arguments_of(inference, predicate),
            .function = member.node,
            .held = predicate.held,
        } });
    }
}

fn settled_of(
    inference: *Inference,
    query: *const Query,
    candidate: *const Candidate,
    adjusted: Type,
) Outcome {
    assert(candidate.is_formed());
    assert(adjusted != .unknown);

    const mark = inference.mark();
    var pick = applied(inference, query, candidate, adjusted) orelse return .missing;
    const agreement = agreement_at(inference, query, candidate, pick.callable);

    if (agreement == .contradicted) {
        inference.rewind(&mark);

        return refused_of(inference, &.{candidate.*});
    }

    if (agreement == .coerced) return .{ .picked = .{
        .answer = .maybe,
        .callable = .unknown,
        .is_outside = true,
    } };

    if (agreement == .untold) {
        const is_waiting = switch (inference.phase) {
            .forced => false,
            .patient => true,
            .sole => pick.is_rivaled,
        };

        if (is_waiting) {
            inference.rewind(&mark);

            return .waiting;
        }

        if (pick.is_rivaled) return .{ .picked = .{
            .answer = .maybe,
            .callable = .unknown,
            .is_outside = true,
        } };
    }

    const is_settled = pick.is_told and agreement == .agreed;
    if (is_settled) pick.answer = .yes;

    return .{ .picked = pick };
}

fn steps_probed(
    inference: *Inference,
    held: *Probe,
    steps: *const Steps,
    candidates: *const Candidates,
) Outcome {
    assert(steps.count > 0);
    assert(candidates.count <= candidates_max);

    var is_foreign = false;

    for (steps.slice()) |step| {
        if (is_generated(inference, held.query, step)) return .missing;
        if (!is_foreign) is_foreign = is_foreign_step(inference, step);

        for ([_]Adjustment{ .value, .shared, .exclusive }) |adjustment| {
            const is_over = held.query.is_path and adjustment != .value;
            if (is_over) break;

            const adjusted = adjusted_of(inference, step, adjustment);
            if (adjusted == .unknown) return .missing;

            switch (picked_in(inference, held, candidates, adjusted)) {
                .missing => {},
                .picked => |pick| {
                    var given = pick;
                    const is_doubtful = is_foreign and !pick.is_bound;

                    if (is_doubtful) given.answer = given.answer.least(.maybe);
                    return .{ .picked = given };
                },
                .waiting => return .waiting,
            }
        }
    }

    return .missing;
}

fn takes_itself(signature: []const u8) bool {
    assert(signature.len > 0);
    assert(signature.len <= std.math.maxInt(u16));

    const bare = std.mem.cutPrefix(u8, signature, "&mut ") orelse
        std.mem.cutPrefix(u8, signature, "&") orelse signature;
    const rest = std.mem.cutPrefix(u8, bare, "self") orelse return false;

    return rest.len == 0 or !std.ascii.isAlphanumeric(rest[0]);
}

fn trait_applied(
    inference: *Inference,
    query: *const Query,
    candidate: *const Candidate.Required,
    adjusted: Type,
) ?Pick {
    const view = inference.view_at(candidate.function);

    assert(candidate.function > 0);
    assert(adjusted != .unknown);

    const trait = view.parent() orelse return null;
    const is_held = candidate.held != .unknown;
    const itself = if (is_held) candidate.held else inference.fresh();
    const scope = rust_lower.scope_open(inference, &.{ .itself = itself, .node = trait.index() });
    const arguments = inference.storage.scopes.get(scope).arguments;

    for ([_]Type{ candidate.arguments, query.given }) |given| {
        if (given == .unknown) continue;
        if (!rust_unify.unify(inference, .{ .from = arguments, .to = given })) return null;
    }

    const above: Opened = .{ .scope = scope, .wanted = itself };
    const opened = item_opened(inference, query, candidate.function, above) orelse return null;
    if (!rust_unify.unify(inference, .{ .from = opened.wanted, .to = adjusted })) return null;

    const pick: Pick = .{
        .callable = item_type_of(inference, .{ .item = candidate.function, .scope = opened.scope }),
        .function = candidate.function,
        .is_bound = is_held,
        .provided = candidate.function,
        .scope = opened.scope,
    };

    if (is_held) return pick;

    const goal: Goal = .{ .arguments = arguments, .held = itself, .trait = trait.index() };

    return trait_selected(inference, query, &goal, &pick);
}

fn trait_bounding(inference: *Inference, block: RustView, itself: Type) ?u32 {
    assert(block.kind() == .item_impl);
    assert(inference.holds(itself));

    const has_bounds = inference.types().at(itself).kind.has_bounds();
    if (!has_bounds) return null;

    const trait = rust_member.trait_of_block(inference, block) orelse return null;
    if (trait == 0) return null;

    const predicates: Predicates = .of(inference, itself);

    return if (predicates.holds(trait)) trait else null;
}

fn trait_open(
    inference: *Inference,
    goal: *const Goal,
    implemented: *const rust_select.Implemented,
) u32 {
    assert(goal.trait < inference.tree.count());
    assert(implemented.block > 0);

    const given = arguments_given(inference, goal, implemented);

    return rust_lower.scope_open(inference, &.{
        .arguments = inference.types().parts_of(given),
        .itself = goal.held,
        .node = goal.trait,
    });
}

fn trait_selected(
    inference: *Inference,
    query: *const Query,
    goal: *const Goal,
    pick: *const Pick,
) ?Pick {
    assert(goal.trait > 0);
    assert(pick.provided > 0);

    var held = pick.*;

    switch (rust_select.selected_of(inference, goal)) {
        .ambiguous, .outside => {
            held.answer = .maybe;
            held.function = 0;
        },
        .block => |implemented| {
            const name = rust_name.hash_of(query.name, false);
            const function = rust_select.function_of(inference, goal, &implemented, name);

            held.answer = implemented.answer;
            held.function = function orelse pick.provided;
            held.is_weak = implemented.is_blanket and implemented.answer == .maybe;
        },
        .declared => |answer| if (answer != .yes) {
            if (!is_listed(inference, goal.held)) return null;

            held.answer = .maybe;
            held.is_weak = true;
        },
        .missing => return null,
        .waiting => {
            held.answer = .maybe;
            held.function = 0;
            held.waiting = goal.*;
        },
    }

    return held;
}

fn twin_of(inference: *const Inference, candidates: []const Candidate) ?Candidate {
    assert(candidates.len > 1);
    assert(candidates.len <= fits_max);

    var is_conditional = false;
    var chosen = candidates[0];

    for (candidates) |candidate| {
        const function = switch (candidate) {
            .block => |held| held,
            else => return null,
        };

        const block = inference.tree.parent_of(function) orelse return null;

        if (function == inference.root) chosen = candidate;
        if (rust_member.is_configured(inference, function)) is_conditional = true;
        if (rust_member.is_configured(inference, block)) is_conditional = true;
    }

    return if (is_conditional) chosen else null;
}

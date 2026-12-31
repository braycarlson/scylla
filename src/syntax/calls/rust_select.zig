const std = @import("std");
const assert = std.debug.assert;
const Answer = rust_builtin.Answer;
const Block = rust_member.Block;
const Direct = rust_builtin.Direct;
const Goal = rust_builtin.Goal;
const Inference = rust_infer.Inference;
const Parameters = rust_lower.Parameters;
const RustView = @import("../rust.zig").View;
const Type = rust_type.Type;
const Wanted = rust_bound.Wanted;
const child_count_max = @import("../view.zig").child_count_max;
const rust_bound = @import("rust_bound.zig");
const rust_builtin = @import("rust_builtin.zig");
const rust_infer = @import("rust_infer.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_predicate = @import("rust_predicate.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");

pub const Assigned = union(enum) {
    held: Type,
    missing,
    waiting,
};

const Blocks = struct {
    blanket: []const Block,
    own: []const Block,

    const none: Blocks = .{ .blanket = &.{}, .own = &.{} };

    fn at(blocks: *const Blocks, index: u32) ?u32 {
        assert(blocks.blanket.len <= std.math.maxInt(u32));
        assert(blocks.own.len <= std.math.maxInt(u32));

        if (index >= blocks_tried_max) return null;
        if (index < blocks.own.len) return blocks.own[index].node;

        const rest = index - blocks.own.len;

        return if (rest < blocks.blanket.len) blocks.blanket[rest].node else null;
    }

    fn is_empty(blocks: *const Blocks) bool {
        assert(blocks.blanket.len <= std.math.maxInt(u32));
        assert(blocks.own.len <= std.math.maxInt(u32));

        return blocks.blanket.len + blocks.own.len == 0;
    }

    fn of(inference: *Inference, goal: *const Goal) Blocks {
        assert(inference.holds(goal.held));
        assert(inference.storage.is_indexed);

        const types = inference.types();
        const kind = types.at(types.resolve(goal.held)).kind;
        const is_unknown = goal.trait == 0 or kind == .unknown or kind.is_unsolved();
        if (is_unknown) return .none;

        const key = rust_member.key_of(inference, goal.held);

        return .{
            .blanket = rust_member.blocks_of(inference, goal.trait, 0),
            .own = if (key == 0) &.{} else rust_member.blocks_of(inference, goal.trait, key),
        };
    }
};

const Choice = struct {
    blanket: Slot = .{},
    own: Slot = .{},
    proven: Slot = .{},

    const Chosen = union(enum) {
        ambiguous,
        block: Slot,
        none,
        outside,
        waiting,
    };

    fn chosen_of(
        choice: *const Choice,
        inference: *const Inference,
        doubt: Doubt,
    ) Chosen {
        assert(choice.own.count <= blocks_tried_max);
        assert(choice.proven.count <= blocks_tried_max);
        assert(doubt.direct == .no or doubt.trait > 0);

        if (choice.proven.count == 1) return .{ .block = choice.proven };
        if (choice.proven.count > 1) return .ambiguous;

        const has_own = choice.own.count > 0;
        const slot = if (has_own) choice.own else choice.blanket;
        const is_binding = choice.own.is_binding or choice.blanket.is_binding;
        const types = &inference.storage.types;
        const is_decided = doubt.direct == .no or types.has_number(doubt.arguments);
        const is_sole = choice.own.count + choice.blanket.count == 1 and is_decided;

        const is_early = switch (inference.phase) {
            .forced => false,
            .patient => is_binding or doubt.is_rivaled,
            .sole => doubt.is_rivaled or (is_binding and !is_sole),
        };

        if (slot.count == 0) return .none;
        if (is_early) return .waiting;
        if (doubt.is_rivaled) return .outside;
        if (slot.count > 1) return .ambiguous;

        const is_named = !has_own and doubt.trait > 0;
        const is_doubtful = is_named and has_parameters(inference, doubt.trait);

        return if (is_doubtful) .ambiguous else .{ .block = slot };
    }

    fn take(choice: *Choice, inference: *const Inference, tried: *const Tried) void {
        assert(tried.answer != .no);
        assert(tried.block > 0);

        const is_proven = tried.answer == .yes and !tried.is_binding;

        if (is_proven) {
            choice.proven.take(inference, tried);
        } else if (tried.is_blanket) {
            choice.blanket.take(inference, tried);
        } else {
            choice.own.take(inference, tried);
        }
    }
};

const Doubt = struct {
    arguments: Type = .unknown,
    direct: Answer = .no,
    is_rivaled: bool = false,
    trait: u32 = 0,
};

const Frame = struct {
    answer: Answer,
    best: Answer = .no,
    direct: Direct = .no,
    goal: Goal = .{ .held = .unknown, .trait = 0 },
    mark: rust_infer.Mark,
    next: u32 = 0,
};

const Header = struct {
    answer: Answer,
    is_binding: bool,
    scope: u32,
};

pub const Implemented = struct {
    answer: Answer,
    block: u32,
    is_blanket: bool,
    scope: u32,
};

const Reply = struct {
    answer: Answer,
    is_binding: bool,
};

const Search = struct {
    count: u32 = 0,
    is_binding: bool = false,
    list: [frames_max]Frame = undefined,
    starts: [frames_max]u32 = undefined,

    fn close(search: *Search, inference: *Inference) void {
        assert(search.count > 1);
        assert(search.count <= frames_max);

        const best = search.top().best;

        search.count -= 1;

        const above = search.top();

        above.answer = above.answer.least(best);

        if (above.answer == .no) inference.storage.goals.truncate(search.start());
    }

    fn push(search: *Search, frame: Frame, begin: u32) void {
        assert(search.count < frames_max);
        assert(begin <= goals_max);
        assert(frame.next == 0);

        search.list[search.count] = frame;
        search.starts[search.count] = begin;
        search.count += 1;
    }

    fn start(search: *const Search) u32 {
        assert(search.count > 0);
        assert(search.count <= frames_max);

        return search.starts[search.count - 1];
    }

    fn top(search: *Search) *Frame {
        assert(search.count > 0);
        assert(search.count <= frames_max);

        return &search.list[search.count - 1];
    }
};

pub const Selected = union(enum) {
    ambiguous,
    block: Implemented,
    declared: Answer,
    missing,
    outside,
    waiting,
};

const Slot = struct {
    block: u32 = 0,
    count: u32 = 0,
    is_binding: bool = false,
    is_blanket: bool = false,

    fn take(slot: *Slot, inference: *const Inference, tried: *const Tried) void {
        assert(slot.count <= blocks_tried_max);
        assert(tried.block > 0);

        if (tried.is_binding) slot.is_binding = true;

        const is_twin = slot.count == 1 and
            are_twins(inference, .{ .one = slot.block, .other = tried.block });

        if (is_twin) {
            const above = inference.tree.parent_of(inference.root) orelse return;
            if (above == tried.block) slot.block = tried.block;
            return;
        }

        if (slot.count == 0) {
            slot.block = tried.block;
            slot.is_blanket = tried.is_blanket;
        }

        slot.count += 1;
    }
};

const Source = struct {
    held: Type,
    holder: u32,
    scope: u32,
};

const Tried = struct {
    answer: Answer,
    block: u32,
    is_binding: bool,
    is_blanket: bool,
    scope: u32,
};

pub const goals_max: u32 = 256;
const blocks_tried_max: u32 = 64;
const frames_max: u32 = 8;
const steps_max: u32 = 1024;

pub fn assigned_of(inference: *Inference, base: Type, wanted: *const Wanted) Assigned {
    assert(inference.holds(base));
    assert(wanted.name.len > 0);
    assert(inference.storage.goals.empty());

    const hash = rust_name.hash_of(wanted.name, false);
    const own = rust_member.key_of(inference, base);
    const mark = inference.mark();
    var choice: Choice = .{};

    for ([_]u64{ own, 0 }, 0..) |key, position| {
        const is_repeated = position == 0 and key == 0;
        if (is_repeated) continue;

        for (rust_member.members_of(inference, hash, key), 0..) |member, count| {
            if (count == blocks_tried_max) break;

            const block = inference.tree.parent_of(member.node) orelse continue;
            const goal = assigned_goal_of(inference, base, member.node, wanted) orelse continue;
            const tried = tried_of(inference, &goal, block, key == 0);

            inference.rewind(&mark);

            if (tried) |held| choice.take(inference, &held);
        }
    }

    const slot = switch (choice.chosen_of(inference, .{ .direct = .no })) {
        .ambiguous, .outside => return .{ .held = .unknown },
        .block => |slot| slot,
        .none => return .missing,
        .waiting => return .waiting,
    };

    const goal = block_goal_of(inference, base, slot.block, wanted) orelse return .missing;
    const held = tried_of(inference, &goal, slot.block, slot.is_blanket) orelse return .missing;

    const implemented: Implemented = .{
        .answer = held.answer,
        .block = slot.block,
        .is_blanket = slot.is_blanket,
        .scope = held.scope,
    };

    const assigned = rust_bound.assigned_type_of(inference, &implemented, wanted.name);

    return .{ .held = assigned orelse .unknown };
}

pub fn conditions_answer(inference: *Inference, options: struct { block: u32, scope: u32 }) Answer {
    assert(options.block > 0);
    assert(options.scope < inference.storage.scopes.count());
    assert(inference.storage.goals.empty());

    const pushed = conditions_push(inference, .{ .block = options.block, .scope = options.scope });

    return reply_of(inference).answer.least(pushed);
}

pub fn covering_of(inference: *Inference, goal: *const Goal, name: u32) ?u32 {
    assert(goal.trait > 0);
    assert(name > 0);

    const blocks: Blocks = .of(inference, goal);
    const mark = inference.mark();

    for (blocks.blanket, 0..) |block, count| {
        if (count == blocks_tried_max) return null;

        const held = tried_of(inference, goal, block.node, true);

        inference.rewind(&mark);

        const tried = held orelse continue;
        const is_covering = tried.answer == .yes and !tried.is_binding;
        if (!is_covering) continue;

        return function_of(
            inference,
            goal,
            &.{ .answer = .yes, .block = block.node, .is_blanket = true, .scope = 0 },
            name,
        );
    }

    return null;
}

pub fn function_of(
    inference: *Inference,
    goal: *const Goal,
    implemented: *const Implemented,
    name: u32,
) ?u32 {
    assert(implemented.block > 0);
    assert(name > 0);

    const key = if (implemented.is_blanket) 0 else rust_member.key_of(inference, goal.held);
    var found: ?u32 = null;

    for (rust_member.members_inside(inference, key, .{
        .block = implemented.block,
        .name = name,
    })) |member| {
        if (is_specialized(inference, member.node)) continue;
        if (member.node == inference.root) return member.node;
        if (found == null) found = member.node;
    }

    return found;
}

pub fn implemented_of(inference: *Inference, trait: u32, base: Type) ?Implemented {
    assert(trait > 0);
    assert(inference.holds(base));

    return switch (selected_of(inference, &.{ .held = base, .trait = trait })) {
        .block => |held| held,
        .ambiguous, .declared, .missing, .outside, .waiting => null,
    };
}

pub fn selected_of(inference: *Inference, goal: *const Goal) Selected {
    assert(goal.trait > 0);
    assert(inference.holds(goal.held));
    assert(inference.storage.goals.empty());

    const types = inference.types();
    const kind = types.at(types.resolve(goal.held)).kind;
    if (kind == .unknown) return .missing;

    const blocks: Blocks = .of(inference, goal);
    const mark = inference.mark();
    var direct = direct_answer(inference, goal);

    if (direct == .yes) {
        const is_certain = blocks.own.len == 0 or !inference.types().links_older(&mark.types);

        if (is_certain) {
            const implemented = written_of(inference, goal, blocks.own) orelse {
                return .{ .declared = .yes };
            };

            return .{ .block = implemented };
        }

        direct = .maybe;
    }

    inference.rewind(&mark);

    if (kind.is_open()) return if (inference.phase == .forced) .missing else .waiting;

    var choice: Choice = .{};

    for (0..blocks_tried_max) |index| {
        const block = blocks.at(@intCast(index)) orelse break;
        const tried = tried_of(inference, goal, block, index >= blocks.own.len);

        inference.rewind(&mark);

        if (tried) |held| choice.take(inference, &held);
    }

    const doubt: Doubt = .{
        .arguments = goal.arguments,
        .direct = direct,
        .is_rivaled = direct == .maybe and is_rivaled(inference, goal),
        .trait = goal.trait,
    };

    switch (choice.chosen_of(inference, doubt)) {
        .ambiguous => return .ambiguous,
        .block => |slot| {
            const held = tried_of(inference, goal, slot.block, slot.is_blanket) orelse {
                return .missing;
            };

            return .{ .block = .{
                .answer = held.answer,
                .block = slot.block,
                .is_blanket = slot.is_blanket,
                .scope = held.scope,
            } };
        },
        .none => return if (direct == .no) .missing else .{ .declared = .maybe },
        .outside => return .outside,
        .waiting => return .waiting,
    }
}

fn alternative_open(inference: *Inference, search: *Search) bool {
    const frame = search.top();
    const blocks: Blocks = .of(inference, &frame.goal);

    assert(frame.goal.trait > 0);
    assert(frame.next <= blocks_tried_max + 1);

    if (frame.next == 0) {
        frame.next = 1;

        if (frame.direct != .answer) {
            const is_whole = derived_push(inference, &frame.goal, &frame.direct);
            frame.answer = if (is_whole) .yes else .maybe;
            return true;
        }
    }

    for (0..blocks_tried_max) |_| {
        const block = blocks.at(frame.next - 1) orelse return false;

        frame.next += 1;

        if (header_taken(inference, block, &frame.goal)) |header| {
            frame.answer = header.answer;
            search.is_binding = search.is_binding or header.is_binding;
            return true;
        }

        inference.rewind(&frame.mark);
    }

    return false;
}

fn are_twins(inference: *const Inference, pair: struct { one: u32, other: u32 }) bool {
    assert(pair.one > 0);
    assert(pair.other > 0);

    const is_configured = rust_member.is_configured(inference, pair.one) or
        rust_member.is_configured(inference, pair.other);
    if (!is_configured) return false;

    const source = inference.front.source;
    const first = inference.view_at(pair.one);
    const second = inference.view_at(pair.other);
    const path = first.child_first_of(.path) orelse return false;
    const path_other = second.child_first_of(.path) orelse return false;
    const held = rust_lower.type_child_of(first) orelse return false;
    const held_other = rust_lower.type_child_of(second) orelse return false;
    const is_same_trait = std.mem.eql(u8, path.text(source), path_other.text(source));

    return is_same_trait and std.mem.eql(u8, held.text(source), held_other.text(source));
}

fn assigned_goal_of(
    inference: *Inference,
    base: Type,
    item: u32,
    wanted: *const Wanted,
) ?Goal {
    assert(inference.holds(base));
    assert(item > 0);
    assert(wanted.name.len > 0);

    if (inference.tree.kind_at(item) != .impl_item_type) return null;
    if (wanted.is_inside(inference, item)) return null;

    const block = inference.tree.parent_of(item) orelse return null;
    if (inference.tree.kind_at(block) != .item_impl) return null;
    return block_goal_of(inference, base, block, wanted);
}

fn assigned_push(inference: *Inference, path: RustView, source: *const Source) Answer {
    assert(path.kind() == .path);
    assert(inference.holds(source.held));

    const segment = path.children_of(.path_segment).last() orelse return .yes;
    var children = segment.children();
    var answer: Answer = .yes;

    for (0..child_count_max) |_| {
        const child = children.next() orelse return answer;

        switch (child.kind()) {
            .assoc_type => {
                const name = rust_name.name_of(child, .ident) orelse continue;
                const spelled = rust_lower.type_last_of(child) orelse continue;

                const wanted = rust_lower.lowered(inference, .{
                    .node = spelled.index(),
                    .scope = source.scope,
                });

                const held = inference.project(.named, name.index(), &.{source.held});
                if (held == .unknown) continue;

                _ = rust_unify.unify(inference, .{ .from = held, .to = wanted });
            },
            .constraint => answer = .maybe,
            else => {},
        }
    }

    return answer;
}

fn block_goal_of(
    inference: *Inference,
    base: Type,
    block: u32,
    wanted: *const Wanted,
) ?Goal {
    assert(block > 0);
    assert(inference.holds(base));
    assert(wanted.name.len > 0);

    const trait = rust_member.trait_of_block(inference, inference.view_at(block)) orelse {
        return null;
    };

    const is_other = wanted.trait > 0 and trait != wanted.trait;
    const is_refused = is_other or trait == 0;
    if (is_refused) return null;

    const given: Type = if (wanted.arguments.len > 0)
        inference.types().make(&.{ .kind = .tuple }, wanted.arguments)
    else
        .unknown;

    return .{ .arguments = given, .held = base, .trait = trait };
}

fn bounds_push(inference: *Inference, source: *const Source) Answer {
    const goals = &inference.storage.goals;

    assert(source.holder > 0);
    assert(source.scope < inference.storage.scopes.count());

    var answer: Answer = .yes;
    var bounds = inference.view_at(source.holder).children_of(.trait_bound);

    for (0..child_count_max) |_| {
        const bound = bounds.next() orelse return answer;
        if (rust_predicate.is_relaxed(bound)) continue;

        const path = bound.child_first_of(.path) orelse continue;

        const trait = rust_member.trait_identity_of(inference, path) orelse {
            answer = answer.least(.maybe);
            continue;
        };

        if (goals.full()) return answer.least(.maybe);

        goals.push(.{
            .arguments = rust_predicate.arguments_of(inference, &.{
                .bound = bound.index(),
                .held = source.held,
                .scope = source.scope,
                .trait = trait,
            }),
            .held = source.held,
            .trait = trait,
        });

        if (assigned_push(inference, path, source) == .maybe) answer = answer.least(.maybe);
    }

    return answer;
}

fn conditions_push(inference: *Inference, options: struct { block: u32, scope: u32 }) Answer {
    assert(options.block > 0);

    const goals = &inference.storage.goals;
    const start = goals.count();
    const view = inference.view_at(options.block);

    assert(view.kind() == .item_impl);
    assert(options.scope < inference.storage.scopes.count());

    var answer: Answer = .yes;

    if (view.child_first_of(.generics)) |generics| {
        const arguments = inference.storage.scopes.get(options.scope).arguments;
        var parameters: Parameters = .of(generics);

        for (0..rust_lower.collected_max) |ordinal| {
            const parameter = parameters.next() orelse break;
            if (parameter.kind() != .type_param) continue;

            const types = inference.types();
            const held = types.resolve(types.part_at(arguments, @intCast(ordinal)));

            const is_refused = rust_builtin.is_unsized(inference, held) and
                !is_relaxed_in(inference, &.{ .block = view, .parameter = parameter });
            if (is_refused) {
                goals.truncate(start);
                return .no;
            }

            answer = answer.least(bounds_push(inference, &.{
                .held = held,
                .holder = parameter.index(),
                .scope = options.scope,
            }));
        }
    }

    if (view.child_first_of(.where_clause)) |clause| {
        var predicates = clause.children_of(.predicate_type);

        for (0..child_count_max) |_| {
            const predicate = predicates.next() orelse break;
            const spelled = rust_lower.type_child_of(predicate) orelse continue;

            const held = rust_lower.lowered(inference, .{
                .node = spelled.index(),
                .scope = options.scope,
            });

            answer = answer.least(bounds_push(inference, &.{
                .held = rust_bound.shallow_of(inference, held),
                .holder = predicate.index(),
                .scope = options.scope,
            }));
        }
    }

    if (answer == .no) goals.truncate(start);

    std.mem.reverse(Goal, goals.slice()[start..]);

    return answer;
}

fn derived_push(inference: *Inference, goal: *const Goal, direct: *const Direct) bool {
    const goals = &inference.storage.goals;

    assert(goal.trait > 0);
    assert(goals.count() <= goals_max);

    switch (direct.*) {
        .answer => return true,
        .goal => |derived| {
            if (goals.full()) return false;

            goals.push(derived);

            return true;
        },
        .parts => |parts| {
            const types = inference.types();

            for (types.parts_of(types.resolve(goal.held)), 0..) |part, index| {
                if (index >= rust_builtin.parts_max) return false;
                if ((parts >> @intCast(index)) & 1 == 0) continue;
                if (goals.full()) return false;

                goals.push(.{ .held = part, .trait = goal.trait });
            }

            return true;
        },
    }
}

fn direct_answer(inference: *Inference, goal: *const Goal) Answer {
    assert(goal.trait > 0);
    assert(inference.storage.goals.empty());

    const direct = rust_builtin.direct_of(inference, goal);

    if (direct == .answer) return direct.answer;

    const is_whole = derived_push(inference, goal, &direct);
    const answer = reply_of(inference).answer;

    return if (is_whole) answer else answer.least(.maybe);
}

fn goal_taken(inference: *Inference, search: *Search, goal: *const Goal) void {
    const goals = &inference.storage.goals;
    const top = search.top();

    assert(goals.count() < goals_max);
    assert(search.count > 0);

    const direct = rust_builtin.direct_of(inference, goal);
    const is_answered = direct == .answer;
    const is_proven = is_answered and direct.answer == .yes;
    if (is_proven) return;

    const blocks: Blocks = .of(inference, goal);

    if (blocks.is_empty()) {
        const is_whole = is_answered or derived_push(inference, goal, &direct);
        const answer: Answer = if (is_answered) direct.answer else .yes;

        top.answer = top.answer.least(if (is_whole) answer else .maybe);

        return;
    }

    if (search.count == frames_max) {
        top.answer = top.answer.least(.maybe);
        return;
    }

    search.push(
        .{
            .answer = .no,
            .best = if (is_answered) direct.answer else .no,
            .direct = direct,
            .goal = goal.*,
            .mark = inference.mark(),
        },
        goals.count(),
    );
}

fn has_parameters(inference: *const Inference, trait: u32) bool {
    assert(trait > 0);
    assert(inference.storage.is_indexed);

    if (trait < inference.tree.count()) {
        return rust_lower.parameter_count_of(inference.view_at(trait)) > 0;
    }

    const row = rust_member.library_row_of(inference, trait) orelse return false;

    return row.parameters.len > 0;
}

fn header_taken(inference: *Inference, block: u32, goal: *const Goal) ?Header {
    const types = inference.types();
    const mark = inference.mark();

    assert(block > 0);
    assert(goal.trait > 0);

    const scope = rust_bound.block_open(inference, block);
    const itself = inference.storage.scopes.get(scope).itself;

    types.is_vague = false;

    if (!rust_unify.unify(inference, .{ .from = itself, .to = goal.held })) return null;

    if (goal.arguments != .unknown) {
        const given = rust_predicate.arguments_of(inference, &.{
            .bound = block,
            .held = goal.held,
            .scope = scope,
            .trait = goal.trait,
        });

        if (!rust_unify.unify(inference, .{ .from = given, .to = goal.arguments })) return null;
    }

    const is_binding = types.links_older(&mark.types);
    const is_doubtful = is_binding or types.is_vague;
    const pushed = conditions_push(inference, .{ .block = block, .scope = scope });

    if (pushed == .no) return null;

    return .{
        .answer = if (is_doubtful) .maybe else pushed,
        .is_binding = is_binding,
        .scope = scope,
    };
}

fn is_relaxed_by(holder: RustView) bool {
    assert(holder.index() > 0);
    assert(holder.kind() == .predicate_type or holder.kind() == .type_param);

    var bounds = holder.children_of(.trait_bound);

    for (0..child_count_max) |_| {
        const bound = bounds.next() orelse return false;
        if (rust_predicate.is_relaxed(bound)) return true;
    }

    return false;
}

fn is_relaxed_in(
    inference: *const Inference,
    options: *const struct { block: RustView, parameter: RustView },
) bool {
    assert(options.block.kind() == .item_impl);
    assert(options.parameter.kind() == .type_param);

    if (is_relaxed_by(options.parameter)) return true;

    const source = inference.front.source;
    const name = rust_name.name_of(options.parameter, .ident) orelse return false;
    const clause = options.block.child_first_of(.where_clause) orelse return false;
    var predicates = clause.children_of(.predicate_type);

    for (0..child_count_max) |_| {
        const predicate = predicates.next() orelse return false;
        const spelled = rust_lower.type_child_of(predicate) orelse continue;
        const is_named = std.mem.eql(u8, spelled.text(source), name.text(source));
        const is_relaxed = is_named and is_relaxed_by(predicate);
        if (is_relaxed) return true;
    }

    return false;
}

fn is_rivaled(inference: *Inference, goal: *const Goal) bool {
    assert(goal.trait > 0);
    assert(inference.holds(goal.held));

    if (goal.trait < inference.tree.count()) return false;

    const types = inference.types();
    const is_shared = rust_unify.family_of(inference, types.peeled(goal.held)) != null;

    const is_asked = is_shared and
        (rust_predicate.is_operator(goal.trait) or has_parameters(inference, goal.trait));
    if (!is_asked) return false;

    const arguments = types.resolve(goal.arguments);
    if (types.at(arguments).kind != .tuple) return true;

    for (types.parts_of(arguments)) |part| {
        const kind = types.at(types.peeled(part)).kind;
        const is_undecided = kind == .unknown or kind.is_unsolved();
        if (is_undecided) return true;
    }

    return false;
}

fn is_specialized(inference: *const Inference, function: u32) bool {
    assert(function > 0);
    assert(function < inference.tree.count());

    const view = inference.view_at(function);
    const signature = view.child_first_of(.signature) orelse return false;

    for (view.token_start()..signature.token_end()) |position| {
        const token = view.token_at(@intCast(position));
        const kind = view.raw[position];
        if (kind == .fn_keyword) return false;
        if (std.mem.eql(u8, token.text(inference.front.source), "default")) return true;
    }

    return false;
}

fn reply_of(inference: *Inference) Reply {
    const goals = &inference.storage.goals;

    assert(goals.count() <= goals_max);
    assert(goals.capacity() == goals_max);

    var search: Search = .{};

    search.push(.{ .answer = .yes, .mark = inference.mark() }, 0);

    for (0..steps_max) |_| {
        if (inference.work == 0) break;

        inference.work -= 1;

        const top = search.top();
        const start = search.start();

        if (goals.count() > start) {
            const goal = goals.pop() orelse unreachable;

            goal_taken(inference, &search, &goal);

            if (top.answer == .no) goals.truncate(start);
            continue;
        }

        if (search.count == 1) {
            return .{ .answer = top.answer, .is_binding = search.is_binding };
        }

        top.best = top.best.most(top.answer);

        inference.rewind(&top.mark);

        const is_over = top.best == .yes or !alternative_open(inference, &search);
        if (is_over) search.close(inference);
    }

    goals.clear();

    if (search.count > 1) inference.rewind(&search.list[1].mark);

    return .{ .answer = search.list[0].answer.least(.maybe), .is_binding = search.is_binding };
}

fn tried_of(inference: *Inference, goal: *const Goal, block: u32, is_blanket: bool) ?Tried {
    assert(block > 0);
    assert(inference.storage.goals.empty());

    const header = header_taken(inference, block, goal) orelse return null;
    const reply = reply_of(inference);
    const answer = reply.answer.least(header.answer);

    if (answer == .no) return null;

    return .{
        .answer = answer,
        .block = block,
        .is_binding = header.is_binding or (reply.answer == .maybe and reply.is_binding),
        .is_blanket = is_blanket,
        .scope = header.scope,
    };
}

fn written_of(inference: *Inference, goal: *const Goal, blocks: []const Block) ?Implemented {
    assert(blocks.len <= inference.storage.blocks.count());
    assert(goal.trait > 0);

    const goals = &inference.storage.goals;
    const mark = inference.mark();
    var slot: Slot = .{};

    assert(goals.empty());

    for (blocks, 0..) |block, count| {
        if (count == blocks_tried_max) return null;

        const header = header_taken(inference, block.node, goal);
        const is_vague = inference.types().is_vague;

        goals.clear();
        inference.rewind(&mark);

        const held = header orelse continue;
        const is_doubtful = held.is_binding or is_vague;
        if (is_doubtful) continue;

        slot.take(inference, &.{
            .answer = .yes,
            .block = block.node,
            .is_binding = false,
            .is_blanket = false,
            .scope = held.scope,
        });
    }

    if (slot.count != 1) return null;

    const header = header_taken(inference, slot.block, goal) orelse return null;

    goals.clear();

    return .{
        .answer = .yes,
        .block = slot.block,
        .is_blanket = false,
        .scope = header.scope,
    };
}

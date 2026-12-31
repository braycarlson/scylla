const std = @import("std");
const assert = std.debug.assert;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Structure = @import("../tree.zig").Structure;
const state_module = @import("parse_state.zig");
const Expression = state_module.Expression;
const Task = state_module.Task;
const position_none = state_module.position_none;

pub const Opening = struct {
    position: u32,
    strict: bool,
    task: Task,
};

pub const Trial = struct {
    diagnostic_count: u32,
    events: EventsType(Kind).Mark,
    frame: u32,
    held: Held,
    position: u32,
    strict_before: u32,
    task: Task,
    task_index: u32,
};

const Held = struct {
    arrow_awaits: bool,
    arrow_definite: bool,
    arrowed: u32,
    conditional_banned: bool,
    frame_count: u32,
    import_call: u32,
    nesting: u32,
    outcome: Structure,
    position: u32,
    postfixed: u32,
    reduced: u32,
    sealed: u32,
    significant_next: u32,
    value_count: u32,
};

pub const refused_slot_count: u32 = 1 << 14;
pub const trial_count_max: u32 = 64;
const rewinds_per_token: u32 = 4;

comptime {
    assert(std.math.isPowerOfTwo(refused_slot_count));
    assert(trial_count_max <= refused_slot_count);
}

pub fn attempt(parser: *Parser, opening: *const Opening) bool {
    assert(opening.position < parser.count());
    assert(parser.task_count > 0);
    assert(parser.trial_failed == position_none);

    if (refused(parser, opening.position)) return false;
    if (parser.trial_count == trial_count_max) return false;

    const index = parser.trial_count;

    parser.trials[index] = .{
        .diagnostic_count = parser.tree.diagnostics.count(),
        .events = parser.events.mark(),
        .frame = position_none,
        .held = hold(parser),
        .position = opening.position,
        .strict_before = parser.trial_strict,
        .task = opening.task,
        .task_index = parser.task_count - 1,
    };

    parser.trial_count += 1;

    if (opening.strict) parser.trial_strict = index;

    assert(parser.trial_count > index);

    return true;
}

pub fn attempt_operand(parser: *Parser, state: *const Expression, position: u32) bool {
    assert(state.stage != .start);
    assert(parser.tasks[parser.task_count - 1] == .expression);

    var owner = state.*;

    owner.pending = .none;
    owner.stage = .machine;

    return attempt(parser, &.{
        .position = position,
        .strict = true,
        .task = .{ .expression = owner },
    });
}

pub fn refused(parser: *const Parser, position: u32) bool {
    assert(position < position_none);
    assert(parser.refused.len == refused_slot_count);

    if (parser.trial_rewinds >= rewind_count_max(parser)) return true;
    return parser.refused[position % refused_slot_count] == position;
}

pub fn clear(parser: *Parser) void {
    assert(parser.position == 0);
    assert(parser.raw.len == parser.tokens.len);

    parser.refused = @splat(position_none);
    parser.trial_count = 0;
    parser.trial_failed = position_none;
    parser.trial_rewinds = 0;
    parser.trial_strict = position_none;
}

pub fn commit(parser: *Parser) void {
    assert(parser.trial_count > 0);
    assert(parser.trial_failed == position_none);

    parser.trial_count -= 1;
    parser.trial_strict = parser.trials[parser.trial_count].strict_before;

    if (parser.trial_strict != position_none) assert(parser.trial_strict < parser.trial_count);
}

pub fn extend(parser: *Parser) void {
    assert(parser.trial_count > 0);
    assert(parser.frame_count > 0);

    const top = &parser.trials[parser.trial_count - 1];

    assert(top.frame == position_none);

    top.frame = parser.frame_count;
    parser.trial_strict = top.strict_before;
}

pub fn fail(parser: *Parser) void {
    assert(parser.trial_count > 0);
    assert(parser.trial_count <= trial_count_max);

    parser.trial_failed = @min(parser.trial_failed, parser.trial_count - 1);
}

pub fn fault(parser: *Parser) bool {
    if (parser.trial_strict == position_none) return false;

    assert(parser.trial_strict < parser.trial_count);
    assert(parser.trial_count <= trial_count_max);

    parser.trial_failed = @min(parser.trial_failed, parser.trial_strict);

    return true;
}

pub fn failed(parser: *const Parser) bool {
    assert(parser.trial_count <= trial_count_max);

    if (parser.trial_failed == position_none) return false;

    assert(parser.trial_failed < parser.trial_count);

    return true;
}

pub fn extended_by(parser: *const Parser, state: *const Expression) ?u32 {
    assert(parser.task_count > 0);
    assert(parser.trial_count <= trial_count_max);

    if (parser.trial_count == 0) return null;

    const top = &parser.trials[parser.trial_count - 1];
    if (top.frame == position_none) return null;
    if (top.task_index + 1 != parser.task_count) return null;

    assert(top.frame > state.frames_base);

    return top.frame;
}

pub fn rewind(parser: *Parser) void {
    assert(failed(parser));
    assert(parser.trial_count > 0);

    const index = parser.trial_failed;
    const trial = &parser.trials[index];

    parser.events.rewind(&trial.events);
    parser.tree.diagnostics.truncate(@min(
        parser.tree.diagnostics.count(),
        trial.diagnostic_count,
    ));

    release(parser, &trial.held);

    parser.refused[trial.position % refused_slot_count] = trial.position;
    parser.tasks[trial.task_index] = trial.task;
    parser.task_count = trial.task_index + 1;
    parser.trial_count = index;
    parser.trial_failed = position_none;
    parser.trial_rewinds += 1;
    parser.trial_strict = trial.strict_before;

    assert(parser.trial_count < trial_count_max);
    assert(!failed(parser));
}

fn rewind_count_max(parser: *const Parser) u64 {
    const count = parser.count();

    assert(count <= position_none);

    const result = @as(u64, count) * rewinds_per_token + refused_slot_count;

    assert(result >= refused_slot_count);

    return result;
}

fn hold(parser: *const Parser) Held {
    assert(parser.position <= parser.count());
    assert(parser.task_count > 0);

    return .{
        .arrow_awaits = parser.arrow_awaits,
        .arrow_definite = parser.arrow_definite,
        .arrowed = parser.arrowed,
        .conditional_banned = parser.conditional_banned,
        .frame_count = parser.frame_count,
        .import_call = parser.import_call,
        .nesting = parser.nesting,
        .outcome = parser.outcome,
        .position = parser.position,
        .postfixed = parser.postfixed,
        .reduced = parser.reduced,
        .sealed = parser.sealed,
        .significant_next = parser.significant_next,
        .value_count = parser.value_count,
    };
}

fn release(parser: *Parser, held: *const Held) void {
    assert(held.position <= parser.position);
    assert(held.significant_next >= held.position);

    parser.arrow_awaits = held.arrow_awaits;
    parser.arrow_definite = held.arrow_definite;
    parser.arrowed = held.arrowed;
    parser.conditional_banned = held.conditional_banned;
    parser.frame_count = held.frame_count;
    parser.import_call = held.import_call;
    parser.nesting = held.nesting;
    parser.outcome = held.outcome;
    parser.position = held.position;
    parser.postfixed = held.postfixed;
    parser.reduced = held.reduced;
    parser.sealed = held.sealed;
    parser.significant_next = held.significant_next;
    parser.value_count = held.value_count;
}

const std = @import("std");
const assert = std.debug.assert;
const Decisions = decisions_module.Decisions;
const Diagnostic = @import("diagnostic.zig").Diagnostic;
const Guard = decisions_module.Guard;
const Span = @import("../../stdx.zig").bounded.Span;
const VariableSet = decisions_module.VariableSet;
const decisions_module = @import("decisions.zig");

pub const Failure = struct {
    diagnostic: Diagnostic,
    guard: Guard,
    next: u16,
    phase: Phase,

    pub const Phase = enum {
        construction,
        tokenizer,
    };
};

pub const Failures = struct {
    buckets: [bucket_count]u16,
    decisions: *Decisions,
    failure_count: u32,
    failures: [failure_count_max]Failure,
    pair_count: u32,
    truncated: bool,
    turn_buckets: [bucket_count]u16,
    turn_count: u32,
    turns: [turn_count_max]Turn,

    pub const Turn = struct {
        block: u32,
        missed: Guard,
        next: u16 = 0,
        part: u32,
        taken: Guard,
    };

    pub const Verdict = struct {
        varying: *const VariableSet,
        world: Guard,
    };

    pub fn reset(failures: *Failures, decisions: *Decisions) void {
        failures.buckets = @splat(0);
        failures.decisions = decisions;
        failures.failure_count = 1;
        failures.truncated = false;
        failures.pair_count = 0;
        failures.turn_buckets = @splat(0);
        failures.turn_count = 1;

        assert(failures.failure_count < failure_count_max);
        assert(failures.turn_count < turn_count_max);
    }

    pub fn record(
        failures: *Failures,
        phase: Failure.Phase,
        diagnostic: *const Diagnostic,
        guard: Guard,
    ) void {
        assert(failures.failure_count > 0);
        assert(guard.is_node());

        if (!guard.possible()) return;
        if (failures.decisions.exhausted) return;

        const offset = diagnostic.span.offset;
        const bucket = bucket_of(@as(u64, offset) << 8 | @backingInt(diagnostic.kind));
        var cursor = failures.buckets[bucket];

        for (0..failure_count_max) |_| {
            if (cursor == 0) break;

            const held = &failures.failures[cursor];
            const same = held.diagnostic.kind == diagnostic.kind and
                held.diagnostic.span.offset == offset;

            if (same) {
                const recovered = held.diagnostic.is_recovered and diagnostic.is_recovered;

                held.diagnostic.is_recovered = recovered;
                held.guard = failures.decisions.either(.{ held.guard, guard });

                return;
            }

            cursor = held.next;
        }

        if (failures.failure_count == failure_count_max) {
            failures.truncated = true;

            return;
        }

        const position: u16 = @intCast(failures.failure_count);

        failures.failures[position] = .{
            .diagnostic = diagnostic.*,
            .guard = guard,
            .next = failures.buckets[bucket],
            .phase = phase,
        };
        failures.buckets[bucket] = position;
        failures.failure_count += 1;
    }

    pub fn turn(failures: *Failures, event: *const Turn) void {
        assert(failures.turn_count > 0);

        if (failures.decisions.exhausted) return;

        const decisions = failures.decisions;
        const bucket = bucket_of(@as(u64, event.block) << 20 | event.part);
        var cursor = failures.turn_buckets[bucket];

        for (0..turn_count_max) |_| {
            if (cursor == 0) break;

            const held = &failures.turns[cursor];
            const same = held.block == event.block and held.part == event.part;

            if (same) {
                held.missed = decisions.either(.{ held.missed, event.missed });
                held.taken = decisions.either(.{ held.taken, event.taken });

                return;
            }

            cursor = held.next;
        }

        if (failures.turn_count == turn_count_max) {
            decisions.exhausted = true;

            return;
        }

        const position: u16 = @intCast(failures.turn_count);

        failures.turns[position] = event.*;
        failures.turns[position].next = failures.turn_buckets[bucket];
        failures.turn_buckets[bucket] = position;
        failures.turn_count += 1;
    }

    pub fn guards_forward(failures: *Failures) void {
        assert(failures.failure_count <= failure_count_max);
        assert(failures.turn_count <= turn_count_max);

        for (failures.failures[1..failures.failure_count]) |*failure| {
            failure.guard = failures.decisions.forward(failure.guard);
        }

        for (failures.turns[1..failures.turn_count]) |*held| {
            held.missed = failures.decisions.forward(held.missed);
            held.taken = failures.decisions.forward(held.taken);
        }
    }

    pub fn guards_mark(failures: *Failures) void {
        assert(failures.failure_count <= failure_count_max);
        assert(failures.turn_count <= turn_count_max);

        for (failures.failures[1..failures.failure_count]) |*failure| {
            failures.decisions.mark(failure.guard);
        }

        for (failures.turns[1..failures.turn_count]) |*held| {
            failures.decisions.mark(held.missed);
            failures.decisions.mark(held.taken);
        }
    }

    pub fn slice(failures: *const Failures) []const Failure {
        assert(failures.failure_count > 0);
        assert(failures.failure_count <= failure_count_max);

        return failures.failures[1..failures.failure_count];
    }

    pub fn is_reported(failures: *Failures, failure: *const Failure, verdict: *const Verdict) bool {
        const decisions = failures.decisions;
        const guard = decisions.both(.{ failure.guard, verdict.world });

        assert(!decisions.exhausted);

        if (!guard.possible()) return false;

        const support = decisions.support(guard);

        if (!intersects(.{ .left = &support, .right = verdict.varying })) return true;

        if (failures.is_settled(&.{ .guard = guard, .premise = verdict.world }, verdict)) {
            return true;
        }

        for (failures.turns[1..failures.turn_count]) |*held| {
            const reached = decisions.both(.{ held.taken, verdict.world });

            if (!failures.pair_spend()) return false;
            if (!intersects(.{ .left = &decisions.support(reached), .right = &support })) continue;
            if (failures.is_settled(&.{ .guard = guard, .premise = reached }, verdict)) return true;

            const turned = decisions.both(.{ reached, held.missed });

            if (failures.is_settled(&.{ .guard = guard, .premise = turned }, verdict)) return true;
        }

        return false;
    }

    fn pair_spend(failures: *Failures) bool {
        assert(failures.pair_count <= pair_count_max);

        if (failures.pair_count == pair_count_max) failures.decisions.exhausted = true;
        if (failures.decisions.exhausted) return false;

        failures.pair_count += 1;

        return true;
    }

    fn is_settled(
        failures: *Failures,
        options: *const struct { guard: Guard, premise: Guard },
        verdict: *const Verdict,
    ) bool {
        assert(options.guard.is_node());
        assert(options.premise.is_node());

        const decisions = failures.decisions;
        const failing = decisions.both(.{ options.guard, options.premise });

        if (!failing.possible()) return false;

        const passing = decisions.except(.{ .drop = options.guard, .of = options.premise });
        const some_failing = decisions.exists(failing, verdict.varying);
        const some_passing = decisions.exists(passing, verdict.varying);

        if (decisions.exhausted) return false;
        return !decisions.covers(.{ .drop = some_passing, .of = some_failing });
    }
};

const bucket_bits = 10;
const bucket_count: u32 = 1 << bucket_bits;
const failure_count_max: u32 = 1 << 12;
const pair_count_max: u32 = 1 << 16;
const turn_count_max: u32 = 1 << 12;

fn bucket_of(key: u64) u32 {
    assert(key < 1 << 60);

    const held: u32 = @intCast((key *% 0x9E37_79B9_7F4A_7C15) >> (64 - bucket_bits));

    assert(held < bucket_count);

    return held;
}

fn intersects(pair: struct { left: *const VariableSet, right: *const VariableSet }) bool {
    return pair.left.intersectWith(pair.right.*).findFirstSet() != null;
}

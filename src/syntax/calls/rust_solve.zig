const std = @import("std");
const assert = std.debug.assert;
const Goal = @import("rust_builtin.zig").Goal;
const Inference = @import("rust_infer.zig").Inference;
const Mode = rust_destructure.Mode;
const Predicates = @import("rust_predicate.zig").Predicates;
const Primitive = rust_name.Primitive;
const RustView = @import("../rust.zig").View;
const Steps = rust_probe.Steps;
const Type = rust_type.Type;
const child_count_max = @import("../view.zig").child_count_max;
const rust_bound = @import("rust_bound.zig");
const rust_destructure = @import("rust_destructure.zig");
const rust_library = @import("rust_library.zig");
const rust_lower = @import("rust_lower.zig");
const rust_member = @import("rust_member.zig");
const rust_name = @import("rust_name.zig");
const rust_path = @import("rust_path.zig");
const rust_probe = @import("rust_probe.zig");
const rust_select = @import("rust_select.zig");
const rust_type = @import("rust_type.zig");
const rust_unify = @import("rust_unify.zig");
const rust_walk = @import("rust_walk.zig");
const scan = @import("../../text.zig").scan;

pub const Obligation = struct {
    from: Type = .unknown,
    function: u32 = 0,
    kind: Kind,
    mode: Mode = .moved,
    name: u32 = 0,
    node: u32,
    to: Type = .unknown,
    trait: u32 = 0,

    pub const Kind = enum {
        argument,
        awaited,
        binary,
        bounded,
        call,
        coercion,
        dereferenced,
        field,
        implementation,
        index,
        method,
        negated,
        path,
        pattern,
        propagated,
    };
};

const passes_max: u32 = 64;

pub fn is_solved(inference: *Inference, obligation: *const Obligation) bool {
    const start = inference.storage.projections.count();
    const node = obligation.node;

    assert(node > 0);
    assert(node < inference.tree.count());

    const is_done = switch (obligation.kind) {
        .argument => argument_solved(inference, node),
        .awaited => awaited_solved(inference, node),
        .binary => binary_solved(inference, node),
        .bounded => bounded_solved(inference, .{ .from = obligation.from, .to = obligation.to }),
        .call => call_solved(inference, node),
        .coercion => coercion_solved(inference, .{
            .from = inference.held_at(node),
            .to = obligation.to,
        }),
        .dereferenced => dereferenced_solved(inference, node),
        .field => field_solved(inference, node),
        .implementation => rust_path.implementation_solved(inference, obligation),
        .index => index_solved(inference, node),
        .method => method_solved(inference, node),
        .negated => negated_solved(inference, node),
        .path => rust_path.is_solved(inference, node),
        .pattern => rust_destructure.is_taken(inference, &.{
            .held = obligation.from,
            .mode = obligation.mode,
            .node = node,
        }),
        .propagated => propagated_solved(inference, node),
    };

    _ = rust_unify.settle(inference, start);

    return is_done;
}

pub fn settle_all(inference: *Inference) void {
    const obligations = &inference.storage.obligations;

    assert(inference.phase == .patient);
    assert(inference.root > 0);

    var has_defaults = false;

    for (0..passes_max) |_| {
        if (inference.types().truncated) return;

        const is_settled = rust_unify.settle(inference, 0);
        const is_moved = pass(inference);
        if (obligations.empty()) return;

        const is_stuck = !is_settled and !is_moved;

        if (!is_stuck) {
            if (inference.phase == .sole) inference.phase = .patient;
            continue;
        }

        switch (inference.phase) {
            .patient => inference.phase = .sole,
            .sole => if (has_defaults) {
                inference.phase = .forced;
            } else {
                has_defaults = true;
                inference.phase = .patient;
                numbers_default(inference);
            },
            .forced => return,
        }
    }
}

fn argument_solved(inference: *Inference, node: u32) bool {
    assert(node > inference.root);
    assert(node < inference.tree.count());

    const wanted = inference.expected_at(node) orelse return false;

    return coercion_solved(inference, .{ .from = inference.held_at(node), .to = wanted });
}

fn arguments_take(
    inference: *Inference,
    callable: Type,
    options: struct { node: u32, skipped: u32 },
) void {
    assert(options.node > inference.root);
    assert(inference.holds(callable));
    assert(options.skipped <= 1);

    const types = inference.types();
    const view = inference.view_at(options.node);

    assert(types.at(callable).kind == .callable);

    const call = view.as_call() orelse return;
    const count = types.at(callable).count;
    var arguments = call.arguments();
    var index = options.skipped;

    for (0..child_count_max) |_| {
        const argument = arguments.next() orelse return;
        if (index + 1 >= count) return;

        const wanted = types.part_at(callable, index);

        index += 1;

        if (argument.kind() == .expr_closure) {
            inference.assign(argument.index(), wanted);
        } else {
            inference.expect(argument.index(), wanted);
        }
    }
}

fn awaited_solved(inference: *Inference, node: u32) bool {
    const types = inference.types();

    assert(node > inference.root);

    const operand = rust_walk.operand_of(inference.view_at(node)) orelse return true;
    const steps: Steps = .of(inference, inference.held_at(operand.index()));

    for (steps.slice()) |step| {
        if (types.at(step).kind == .future) {
            return finished(inference, node, types.part_at(step, 0));
        }

        for ([_][]const u8{ "Future", "IntoFuture" }) |name| {
            const trait = rust_member.library_trait(name);
            const block = rust_select.implemented_of(inference, trait, step) orelse continue;
            const output = rust_bound.assigned_type_of(inference, &block, "Output") orelse .unknown;
            return finished(inference, node, output);
        }
    }

    if (steps.is_open) return false;
    return finished(inference, node, .unknown);
}

fn binary_solved(inference: *Inference, node: u32) bool {
    assert(node > inference.root);

    const types = inference.types();
    const view = inference.view_at(node);

    assert(view.kind() == .expr_binary);

    const left = rust_walk.operand_of(view) orelse return finished(inference, node, .unknown);

    const right = rust_walk.operand_last_of(view) orelse {
        return finished(inference, node, .unknown);
    };

    const operator = rust_walk.operator_between(&.{ .left = left, .right = right });
    const one = types.resolve(inference.held_at(left.index()));
    const other = types.resolve(inference.held_at(right.index()));
    const kind = types.at(one).kind;
    if (kind.is_unsolved()) return false;

    const plain = types.peeled(one);

    if (is_scalar(inference, plain)) {
        const rest = types.peeled(other);

        if (is_scalar(inference, rest)) {
            if (!operator.is_shift()) {
                const mark = inference.mark();
                const pair: rust_type.Pair = .{ .from = plain, .to = rest };
                if (!rust_unify.unify(inference, pair)) inference.rewind(&mark);
            }

            return finished(inference, node, plain);
        }

        if (types.at(rest).kind.is_open()) return false;
    }

    if (types.at(one).kind == .library) {
        const family = rust_library.families[types.at(one).datum].name;
        const is_text = std.mem.eql(u8, family, "String") and operator.first == .plus;
        if (is_text) return finished(inference, node, one);
    }

    const name = operator_trait_of(operator) orelse return finished(inference, node, .unknown);
    const arguments = types.single(&.{ .kind = .tuple }, other);
    if (arguments == .unknown) return finished(inference, node, .unknown);

    const goal: Goal = .{
        .arguments = arguments,
        .held = one,
        .trait = rust_member.library_trait(name),
    };

    if (kind.is_open()) literal_take(inference, &goal);
    return is_operated(inference, node, &goal);
}

fn bounded_solved(inference: *Inference, pair: rust_type.Pair) bool {
    assert(inference.holds(pair.from));
    assert(inference.holds(pair.to));

    const types = inference.types();
    const from = types.resolve(pair.from);
    const is_closure = types.at(types.resolve(pair.to)).kind == .callable;
    if (types.at(from).kind.is_unsolved()) return inference.phase == .forced;

    if (!is_closure) {
        _ = rust_unify.coerces(inference, .{ .from = from, .to = pair.to });
        return true;
    }

    const steps: Steps = .of(inference, from);

    for (steps.slice()) |step| {
        if (types.at(step).kind != .callable) continue;

        _ = rust_unify.unify(inference, .{ .from = step, .to = pair.to });
        return true;
    }

    return !steps.is_open or inference.phase == .forced;
}

fn call_solved(inference: *Inference, node: u32) bool {
    const types = inference.types();

    assert(node > inference.root);

    const callee = rust_walk.operand_of(inference.view_at(node)) orelse return true;
    const steps: Steps = .of(inference, inference.held_at(callee.index()));

    for (steps.slice()) |step| {
        const term = types.at(step);
        if (term.kind != .callable) continue;

        arguments_take(inference, step, .{ .node = node, .skipped = 0 });

        return finished(inference, node, types.part_at(step, term.count - 1));
    }

    if (steps.is_open) return false;
    return finished(inference, node, .unknown);
}

fn coercion_solved(inference: *Inference, pair: rust_type.Pair) bool {
    assert(inference.holds(pair.from));
    assert(inference.holds(pair.to));

    const types = inference.types();
    const from = types.at(types.resolve(pair.from));

    if (from.kind.is_unsolved()) {
        const to = types.at(types.resolve(pair.to));

        const is_loose = switch (to.kind) {
            .bounded, .callable, .library, .pointer, .reference => true,
            else => false,
        };

        const is_waiting = is_loose and inference.phase != .forced;
        if (is_waiting) return false;
        if (rust_unify.is_iterator(to)) return true;
    }

    _ = rust_unify.coerces(inference, pair);

    return true;
}

fn dereferenced_solved(inference: *Inference, node: u32) bool {
    const types = inference.types();

    assert(node > inference.root);

    const operand = rust_walk.operand_of(inference.view_at(node)) orelse return true;
    const held = types.resolve(inference.held_at(operand.index()));
    const kind = types.at(held).kind;
    if (kind.is_unsolved()) return false;
    return finished(inference, node, rust_unify.target_of(inference, held));
}

fn field_solved(inference: *Inference, node: u32) bool {
    assert(node > inference.root);

    const view = inference.view_at(node);

    assert(view.kind() == .expr_field);

    const operand = rust_walk.operand_of(view) orelse return true;
    const steps: Steps = .of(inference, inference.held_at(operand.index()));
    const named = rust_name.name_of(view, .ident);
    const numbered = rust_name.name_of(view, .index);
    const member = named orelse numbered orelse return finished(inference, node, .unknown);
    const text = rust_name.bare_of(member.text(inference.front.source));

    for (steps.slice()) |step| {
        if (rust_destructure.member_type_of(inference, step, text)) |held| {
            return finished(inference, node, held);
        }
    }

    if (steps.is_open) return false;
    return finished(inference, node, .unknown);
}

fn finished(inference: *Inference, node: u32, held: Type) bool {
    assert(node > inference.root);
    assert(@backingInt(held) < inference.types().terms.count());

    inference.assign(node, held);

    return true;
}

fn index_solved(inference: *Inference, node: u32) bool {
    assert(node > inference.root);

    const view = inference.view_at(node);

    assert(view.kind() == .expr_index);

    const base = rust_walk.operand_of(view) orelse return true;
    const place = rust_walk.operand_last_of(view) orelse return true;
    const steps: Steps = .of(inference, inference.held_at(base.index()));

    for (steps.slice()) |step| {
        if (!is_indexed(inference, step)) continue;

        const parts = [_]Type{ inference.held_at(place.index()), step };
        return finished(inference, node, inference.project(.slot, 0, &parts));
    }

    if (steps.is_open) return false;
    return finished(inference, node, .unknown);
}

fn is_indexed(inference: *Inference, step: Type) bool {
    assert(inference.holds(step));

    const kind = inference.types().at(step).kind;
    const trait = rust_member.library_trait("Index");

    assert(!kind.is_unsolved());

    if (rust_unify.family_of(inference, step)) |family| return family.output.len > 0;

    if (kind.has_bounds()) {
        const predicates: Predicates = .of(inference, step);
        return predicates.holds(trait);
    }

    const is_named = kind == .foreign or kind == .nominal;

    return is_named and rust_bound.has_block(inference, trait, step);
}

fn is_operated(inference: *Inference, node: u32, goal: *const Goal) bool {
    assert(node > inference.root);
    assert(goal.trait > 0);

    switch (rust_select.selected_of(inference, goal)) {
        .ambiguous, .missing, .outside => return finished(inference, node, .unknown),
        .block => |implemented| {
            const output = rust_bound.assigned_type_of(inference, &implemented, "Output");
            return finished(inference, node, output orelse .unknown);
        },
        .declared => {
            const held = inference.types().resolve(goal.held);
            const predicates: Predicates = .of(inference, held);
            if (!predicates.holds(goal.trait)) return finished(inference, node, .unknown);

            const output = rust_bound.bound_assigned(inference, held, &.{
                .name = "Output",
                .trait = goal.trait,
            });

            return finished(inference, node, output);
        },
        .waiting => return false,
    }
}

fn is_readied(inference: *const Inference, node: u32) bool {
    assert(node > inference.root);
    assert(node < inference.tree.count());

    const view = inference.view_at(node);

    switch (view.kind()) {
        .expr_macro, .stmt_macro => {},
        else => return false,
    }

    const name = rust_walk.macro_name_of(inference, view) orelse return false;
    return std.mem.eql(u8, name, "ready");
}

fn is_scalar(inference: *const Inference, held: Type) bool {
    assert(@backingInt(held) < inference.types().terms.count());

    const term = inference.types().at(held);

    assert(term.link == .unknown);

    return switch (term.kind) {
        .float, .integer => true,
        .primitive => term.datum != @backingInt(Primitive.str),
        else => false,
    };
}

fn literal_take(inference: *Inference, goal: *const Goal) void {
    const types = inference.types();
    const is_float = types.at(goal.held).kind == .float;
    var chosen: Type = .unknown;

    assert(goal.arguments != .unknown);
    assert(types.at(goal.held).kind.is_open());

    for (std.enums.values(Primitive)) |primitive| {
        if (primitive.is_float() != is_float) continue;

        const is_other = !is_float and !std.mem.eql(u8, primitive.family(), "integer");
        if (is_other) continue;

        const held = types.make(&.{ .datum = @backingInt(primitive), .kind = .primitive }, &.{});
        if (held == .unknown) return;
        if (!rust_bound.has_block(inference, goal.trait, held)) continue;

        const mark = inference.mark();

        const selected = rust_select.selected_of(inference, &.{
            .arguments = goal.arguments,
            .held = held,
            .trait = goal.trait,
        });

        inference.rewind(&mark);

        if (selected != .block) continue;
        if (chosen != .unknown) return;

        chosen = held;
    }

    if (chosen != .unknown) types.link(.{ .from = goal.held, .to = chosen });
}

fn method_solved(inference: *Inference, node: u32) bool {
    assert(node > inference.root);

    const types = inference.types();
    const view = inference.view_at(node);

    assert(view.kind() == .expr_method_call);

    const receiver = rust_walk.operand_of(view) orelse return true;
    const name = rust_name.name_of(view, .ident) orelse return finished(inference, node, .unknown);
    const arguments = rust_path.arguments_in(inference, view);

    const query: rust_probe.Query = .{
        .arguments = if (arguments.count > 0) arguments.slice() else null,
        .name = rust_name.bare_of(name.text(inference.front.source)),
        .node = node,
        .receiver = inference.held_at(receiver.index()),
    };

    switch (rust_probe.probe(inference, &query)) {
        .missing => return finished(inference, node, .unknown),
        .picked => |pick| {
            const term = types.at(pick.callable);

            rust_path.pick_take(inference, &query, &pick);

            if (term.kind != .callable) return finished(inference, node, .unknown);

            arguments_take(inference, pick.callable, .{ .node = node, .skipped = 1 });

            return finished(inference, node, types.part_at(pick.callable, term.count - 1));
        },
        .waiting => return false,
    }
}

fn negated_solved(inference: *Inference, node: u32) bool {
    assert(node > inference.root);

    const types = inference.types();
    const view = inference.view_at(node);

    assert(view.kind() == .expr_unary);

    const operand = rust_walk.operand_of(view) orelse return true;
    const held = types.resolve(inference.held_at(operand.index()));
    const kind = types.at(held).kind;
    if (kind.is_unsolved()) return false;

    const plain = types.peeled(held);
    if (is_scalar(inference, plain)) return finished(inference, node, plain);

    const name = if (view.raw[view.token_start()] == .minus) "Neg" else "Not";

    return is_operated(inference, node, &.{
        .held = held,
        .trait = rust_member.library_trait(name),
    });
}

fn numbers_default(inference: *Inference) void {
    const types = inference.types();
    const count = types.terms.count();

    assert(count > 0);
    assert(count <= types.terms.capacity());

    var held: [2]Type = undefined;

    for (&held, [_]Primitive{ .i32, .f64 }) |*slot, primitive| {
        slot.* = types.make(&.{ .datum = @backingInt(primitive), .kind = .primitive }, &.{});
        if (slot.* == .unknown) return;
    }

    for (0..count) |index| {
        const from: Type = @fromBackingInt(@intCast(index));
        const term = types.at(from);
        if (term.link != .unknown) continue;

        switch (term.kind) {
            .float => types.link(.{ .from = from, .to = held[1] }),
            .integer => types.link(.{ .from = from, .to = held[0] }),
            else => {},
        }
    }
}

fn operator_trait_of(operator: rust_walk.Operator) ?[]const u8 {
    assert(operator.first.is_token());

    return switch (operator.first) {
        .ampersand => "BitAnd",
        .caret => "BitXor",
        .greater => "Shr",
        .less => "Shl",
        .minus => "Sub",
        .@"or" => "BitOr",
        .percent => "Rem",
        .plus => "Add",
        .slash => "Div",
        .star => "Mul",
        else => null,
    };
}

fn pass(inference: *Inference) bool {
    const obligations = &inference.storage.obligations;
    const count = obligations.count();

    assert(count <= obligations.capacity());
    assert(inference.root > 0);

    var kept: u32 = 0;
    var is_moved = false;

    for (0..count) |index| {
        const obligation = obligations.get(@intCast(index));

        if (is_solved(inference, &obligation)) {
            is_moved = true;
            continue;
        }

        obligations.slice()[kept] = obligation;
        kept += 1;
    }

    for (count..obligations.count()) |index| {
        obligations.slice()[kept] = obligations.get(@intCast(index));
        kept += 1;
    }

    obligations.truncate(kept);

    return is_moved;
}

fn propagated_solved(inference: *Inference, node: u32) bool {
    const types = inference.types();

    assert(node > inference.root);

    const operand = rust_walk.operand_of(inference.view_at(node)) orelse return true;
    const held = types.resolve(inference.held_at(operand.index()));
    const term = types.at(held);
    if (term.kind.is_unsolved()) return false;

    const is_ready = is_readied(inference, node);

    if (term.kind == .foreign) {
        const inner = if (is_ready) .unknown else types.part_at(held, 0);
        return finished(inference, node, inner);
    }

    if (term.kind != .library) return finished(inference, node, .unknown);

    const family = &rust_library.families[term.datum];

    const is_opened = if (is_ready)
        std.mem.eql(u8, family.name, "Poll")
    else
        scan.word_in(&.{ "Option", "Result" }, family.name);

    return finished(inference, node, if (is_opened) types.part_at(held, 0) else .unknown);
}

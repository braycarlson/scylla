const std = @import("std");
const assert = std.debug.assert;
const BindingClass = @import("../semantic.zig").BindingClass;
const Call = flow_module.Call;
const Flow = flow_module.Flow;
const Frame = flow_module.Frame;
const FrameKind = flow_module.FrameKind;
const Input = flow_module.Input;
const Join = flow_module.Join;
const JoinKind = flow_module.JoinKind;
const Kind = @import("kind.zig").Kind;
const Load = flow_module.Load;
const Semantic = @import("semantic.zig").Semantic;
const Site = flow_module.Site;
const Tree = @import("../tree.zig").TreeType(Kind);
const Value = flow_module.Value;
const View = @import("ast.zig").View;
const flow_module = @import("flow.zig");
const none = @import("../semantic.zig").none;
const Error = error{Overflow};

const Truth = enum {
    always,
    never,
    unknown,
};

const Walker = struct {
    activation: u32,
    call: Call = .{},
    clock: u32,
    flow: *Flow,
    is_reachable: bool,
    raise_clock: u32,
    semantic: *const Semantic,
    source: []const u8,
    stamp: u32,
    tree: *const Tree,
    view: View,

    fn run(walker: *Walker) Error!void {
        const flow = walker.flow;

        assert(flow.tasks.empty());
        assert(flow.frames.empty());

        try walker.push(.activation_close, 0);
        try walker.push(.children, walker.tree.child_first_of(0) orelse none);
        try walker.push(.activation_open, 0);

        const step_count_max = @as(u64, walker.tree.count()) * steps_per_node;

        for (0..step_count_max) |_| {
            const task = flow.tasks.pop() orelse break;

            try walker.step(task.kind, task.node);
        }

        assert(flow.tasks.empty());
        assert(flow.frames.empty());
    }

    fn push(walker: *Walker, kind: flow_module.TaskKind, node: u32) Error!void {
        assert(node == none or node < walker.tree.count());
        assert(walker.flow.tasks.count() <= walker.flow.tasks.capacity());

        if (node == none) return;

        try walker.flow.tasks.pushed(.{ .kind = kind, .node = node });
    }

    fn push_next(walker: *Walker, kind: flow_module.TaskKind, node: u32) Error!void {
        assert(node < walker.tree.count());
        assert(node > 0);

        if (walker.tree.sibling_next_of(node)) |next| try walker.push(kind, next);
    }

    fn step(walker: *Walker, kind: flow_module.TaskKind, node: u32) Error!void {
        assert(node < walker.tree.count());
        assert(walker.clock < std.math.maxInt(u32) / 2);

        switch (kind) {
            .activation_close => try walker.activation_close(),
            .activation_open => try walker.activation_open(node),
            .attempt_close => try walker.close(.after),
            .attempt_else_close => try walker.arm_close(),
            .attempt_handlers => try walker.attempt_handlers(),
            .attempt_open => try walker.attempt_open(node),
            .attempt_raised => try walker.attempt_raised(),
            .branch_arm => try walker.branch_arm(node),
            .branch_close => try walker.branch_close(),
            .branch_exit => try walker.deliver(walker.top(), .after),
            .branch_open => try walker.branch_open(node),
            .case_close => try walker.case_close(),
            .case_guard => try walker.deliver(walker.top(), .next),
            .case_open => try walker.case_open(node),
            .cases => try walker.cases(node),
            .children => {
                try walker.push_next(.children, node);
                try walker.visit(node);
            },
            .finally_close => try walker.finally_close(),
            .finally_open => try walker.finally_open(),
            .handler_close => try walker.handler_close(node),
            .handlers => try walker.handlers(node),
            .jump => try walker.jump(node),
            .loop_back => try walker.loop_back(),
            .loop_close => try walker.close(.broken),
            .loop_else => try walker.loop_else(),
            .loop_open => try walker.loop_open(node),
            .loop_test => try walker.loop_test(node),
            .operands => {
                try walker.push_next(.operands, node);
                try walker.push(.visit, node);
                try walker.push(.branch_exit, node);
            },
            .raise => {
                walker.raise();
                walker.call_run(node);
            },
            .site => try walker.sites_apply(node),
            .stop => walker.is_reachable = false,
            .targets => {
                if (walker.tree.sibling_next_of(node) == null) return;

                try walker.push_next(.targets, node);
                try walker.visit(node);
            },
            .visit => try walker.visit(node),
            .with_close => try walker.with_close(),
        }
    }

    fn visit(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const first = walker.tree.child_first_of(node) orelse none;

        assert(first > node);

        switch (walker.tree.kind_at(node)) {
            .alias, .match_as, .match_mapping, .match_star => {
                try walker.push(.site, node);
                try walker.push(.children, first);
            },
            .ann_assign, .assign, .aug_assign, .named_expr => try walker.visit_assignment(node),
            .assert => {
                if (walker.truth_of(first) == .never) try walker.push(.stop, node);

                try walker.push(.raise, node);
                try walker.push(.children, first);
            },
            .async_for, .@"for" => try walker.visit_for(node),
            .async_function_def, .function_def => try walker.visit_function(node),
            .async_with, .with => try walker.visit_with(node),
            .bool_op, .compare => try walker.visit_operands(node),
            .@"break", .@"continue", .@"return" => {
                try walker.push(.jump, node);
                try walker.push(.children, first);
            },
            .class_def => {
                try walker.push(.site, node);
                try walker.push(.raise, node);
                try walker.push(.children, first);
            },
            .dict_comp, .generator_exp, .list_comp, .set_comp => {
                try walker.visit_comprehension(node);
            },
            .@"if" => try walker.visit_if(node),
            .if_exp => try walker.visit_conditional(node),
            .import, .import_from => {
                try walker.push(.children, first);
                try walker.push(.raise, node);
            },
            .lambda => try walker.visit_lambda(node),
            .match => try walker.visit_match(node),
            .name_node => try walker.visit_name(node),
            .raise => {
                try walker.push(.stop, node);
                try walker.push(.raise, node);
                try walker.push(.children, first);
            },
            .@"try", .try_star => try walker.visit_try(node),
            .@"while" => try walker.visit_while(node),
            else => |kind| {
                if (may_raise(kind)) try walker.push(.raise, node);

                try walker.push(.children, first);
            },
        }
    }

    fn visit_assignment(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        const target = tree.child_first_of(node) orelse return;
        const second = tree.sibling_next_of(target) orelse none;

        assert(target > node);
        assert(second > target);

        switch (tree.kind_at(node)) {
            .ann_assign => {
                try walker.push(.visit, target);
                try walker.push(.visit, second);

                if (second != none) try walker.push_next(.visit, second);
            },
            .assign => {
                try walker.push(.targets, target);

                const value = walker.child_last_of(node);
                const unpacks = is_sequence(tree.kind_at(target)) and
                    !is_sequence(tree.kind_at(value));

                if (unpacks) try walker.push(.raise, node);

                try walker.push(.visit, value);
            },
            .aug_assign => {
                try walker.push(.visit, target);
                try walker.push(.raise, node);
                try walker.push(.visit, second);
            },
            .named_expr => {
                try walker.push(.visit, target);
                try walker.push(.visit, second);
            },
            else => unreachable,
        }
    }

    fn visit_comprehension(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        const first = tree.child_first_of(node) orelse return;
        const element = if (tree.kind_at(first) == .comprehension) none else first;
        var clause: u32 = none;
        var current = first;

        assert(first > node);

        for (0..comprehension_scan_max) |_| {
            if (tree.kind_at(current) == .comprehension) {
                clause = current;

                break;
            }

            current = tree.sibling_next_of(current) orelse break;
        }

        try walker.loop_leave(.{ .node = node, .otherwise = none });

        const second = if (element == none) none else tree.sibling_next_of(element) orelse none;

        if (second != clause) try walker.push(.visit, second);

        try walker.push(.visit, element);
        try walker.push(.children, clause);
        try walker.push(.loop_test, node);
        try walker.push(.loop_open, node);

        assert(clause == none or clause >= first);
    }

    fn visit_conditional(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        const body = tree.child_first_of(node) orelse return;
        const condition = tree.sibling_next_of(body) orelse return;

        assert(tree.kind_at(node) == .if_exp);
        assert(condition > body);

        try walker.push(.branch_close, node);
        try walker.push_next(.visit, condition);
        try walker.push(.branch_arm, condition);
        try walker.push(.visit, body);
        try walker.push(.branch_open, condition);
        try walker.push(.visit, condition);
    }

    fn visit_for(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        const target = tree.child_first_of(node) orelse return;
        const iterable = tree.sibling_next_of(target) orelse return;
        const body = tree.sibling_next_of(iterable) orelse return;

        assert(iterable > target);
        assert(body > iterable);

        try walker.loop_leave(.{
            .node = node,
            .otherwise = tree.sibling_next_of(body) orelse none,
        });

        try walker.push(.visit, body);
        try walker.push(.visit, target);
        try walker.push(.loop_test, node);
        try walker.push(.loop_open, node);
        try walker.push(.raise, node);
        try walker.push(.visit, iterable);
    }

    fn visit_function(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        var body: u32 = none;
        var child = tree.child_first_of(node);

        assert(node > 0);

        for (0..function_child_max) |_| {
            const held = child orelse break;

            if (tree.kind_at(held) == .block) body = held;

            child = tree.sibling_next_of(held);
        }

        if (body != none) {
            assert(body > node);

            try walker.push(.activation_close, node);
            try walker.push(.visit, body);
            try walker.push(.activation_open, node);
        }

        try walker.push(.site, node);

        if (walker.is_decorated(node)) try walker.push(.raise, node);

        const first = tree.child_first_of(node) orelse return;

        if (first == body) return;

        try walker.push(.targets, first);
    }

    fn visit_if(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        const condition = tree.child_first_of(node) orelse return;
        const body = tree.sibling_next_of(condition) orelse return;

        assert(tree.kind_at(node) == .@"if");
        assert(body > condition);

        try walker.push(.branch_close, node);
        try walker.push_next(.children, body);
        try walker.push(.branch_arm, condition);
        try walker.push(.visit, body);
        try walker.push(.branch_open, condition);
        try walker.push(.visit, condition);
    }

    fn visit_lambda(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const body = walker.child_last_of(node);

        assert(walker.tree.kind_at(node) == .lambda);

        if (body == none) return;

        assert(body > node);

        try walker.push(.activation_close, node);
        try walker.push(.visit, body);
        try walker.push(.activation_open, node);
        try walker.push(.targets, walker.tree.child_first_of(node).?);
    }

    fn visit_match(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const subject = walker.tree.child_first_of(node) orelse return;

        assert(walker.tree.kind_at(node) == .match);
        assert(subject > node);

        try walker.push(.branch_close, node);
        try walker.push_next(.cases, subject);
        try walker.push(.branch_open, subject);
        try walker.push(.raise, node);
        try walker.push(.visit, subject);
    }

    fn visit_name(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const flow = walker.flow;
        const loads = flow.loads.const_slice();
        const first = std.sort.partitionPoint(Load, loads, node, load_precedes);

        assert(walker.tree.kind_at(node) == .name_node);
        assert(first <= loads.len);

        for (loads[first..]) |load| {
            if (load.node != node) break;

            const variable = flow.variables.get(load.variable);
            const value = walker.value_of(load.variable);

            if (value == Value.unbound) walker.raise();

            const is_owner = variable.activation == walker.activation;
            const is_shared = is_owner and variable.is_foreign;

            flow.reads.slice()[load.reference] = if (is_shared)
                try walker.joined(&.{ .left = value, .right = .of(.foreign, load.variable) })
            else
                value;
        }

        if (walker.may_be_undefined(node)) walker.raise();

        try walker.sites_apply(node);
    }

    fn visit_operands(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        const first = tree.child_first_of(node) orelse return;
        const second = tree.sibling_next_of(first) orelse none;
        const compares = tree.kind_at(node) == .compare;

        assert(first > node);
        assert(second > first);

        if (compares) try walker.push(.raise, node);

        try walker.push(.branch_close, node);

        if (compares) {
            if (second != none) try walker.push_next(.operands, second);
        } else {
            try walker.push(.operands, second);
        }

        try walker.push(.branch_open, node);

        if (compares) try walker.push(.visit, second);

        try walker.push(.visit, first);
    }

    fn visit_try(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        const body = tree.child_first_of(node) orelse return;
        const parts = walker.attempt_parts_of(node);

        assert(body > node);

        if (parts.finally == none) {
            try walker.push(.attempt_close, node);
        } else {
            try walker.push(.finally_close, node);
            try walker.push(.children, tree.child_first_of(parts.finally) orelse none);
            try walker.push(.finally_open, node);
        }

        if (parts.handler != none) {
            try walker.push(.handlers, parts.handler);
            try walker.push(.attempt_handlers, node);
        }

        try walker.push(.attempt_else_close, node);
        try walker.push(.visit, parts.otherwise);
        try walker.push(.attempt_raised, node);
        try walker.push(.visit, body);
        try walker.push(.attempt_open, node);
    }

    fn visit_while(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        const condition = tree.child_first_of(node) orelse return;
        const body = tree.sibling_next_of(condition) orelse return;

        assert(tree.kind_at(node) == .@"while");
        assert(body > condition);

        try walker.loop_leave(.{
            .node = node,
            .otherwise = tree.sibling_next_of(body) orelse none,
        });

        try walker.push(.visit, body);
        try walker.push(.loop_test, node);
        try walker.push(.visit, condition);
        try walker.push(.loop_open, node);
    }

    fn visit_with(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const first = walker.tree.child_first_of(node) orelse return;
        const body = walker.child_last_of(node);

        assert(first > node);

        if (body == none) return;

        if (walker.may_suppress(node)) {
            try walker.push(.with_close, node);
            try walker.push(.visit, body);
            try walker.push(.attempt_open, node);
        } else {
            try walker.push(.visit, body);
        }

        try walker.push(.targets, first);
    }

    fn loop_leave(walker: *Walker, options: struct { node: u32, otherwise: u32 }) Error!void {
        assert(options.node < walker.tree.count());
        assert(options.otherwise > options.node);

        try walker.push(.loop_close, options.node);
        try walker.push(.visit, options.otherwise);
        try walker.push(.loop_else, options.node);
        try walker.push(.loop_back, options.node);
    }

    fn activation_open(walker: *Walker, node: u32) Error!void {
        assert(node == 0 or node > walker.activation);

        const frame = try walker.frame_push(.activation, node);

        frame.activation = walker.activation;
        walker.activation = node;
        walker.is_reachable = true;
        walker.call = .{};
        walker.raise_clock = 0;

        assert(walker.top().kind == .activation);
    }

    fn activation_close(walker: *Walker) Error!void {
        const frame = walker.top();

        assert(frame.kind == .activation);
        assert(frame.node == walker.activation);

        try walker.deliver(frame, .returned);
        try walker.region_close(frame, .raised);

        try walker.undo(frame.mark);

        try walker.settle(frame, .returned);
        try walker.exits_keep(frame);
        try walker.settle_union(frame, .raised);
        try walker.exits_keep(frame);

        walker.activation = frame.activation;
        walker.is_reachable = frame.is_reachable;
        walker.call = frame.call;
        walker.raise_clock = frame.raise_clock;
        walker.frame_pop();
    }

    fn exits_keep(walker: *Walker, frame: *const Frame) Error!void {
        const variables = walker.flow.variables.slice();

        assert(frame.kind == .activation);
        assert(frame.mark <= walker.flow.changes.count());

        for (walker.flow.changes.const_slice()[frame.mark..]) |change| {
            const variable = &variables[change.variable];

            assert(variable.epoch == walker.activation);

            if (variable.activation == walker.activation) {
                variable.exit = variable.value;
            } else {
                variable.foreign = try walker.joined(&.{
                    .left = variable.foreign,
                    .right = variable.value,
                });
            }
        }

        try walker.undo(frame.mark);
    }

    fn attempt_open(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const parts = walker.attempt_parts_of(node);

        assert(node > 0);

        const frame = try walker.frame_push(.attempt, node);
        const suppresses = switch (walker.tree.kind_at(node)) {
            .async_with, .with => true,
            else => false,
        };

        frame.is_final = parts.finally != none;
        frame.takes_all = parts.takes_all;

        const catches = suppresses or parts.handler != none;

        frame.region = if (catches) .raised else if (frame.is_final) .abrupt else .closed;

        assert(walker.top() == frame);
    }

    fn attempt_raised(walker: *Walker) Error!void {
        const frame = walker.top();

        assert(frame.kind == .attempt);
        assert(frame.is_open);

        if (frame.region != .raised) return;

        try walker.region_close(frame, .raised);

        if (walker.raise_clock > frame.clock) {
            frame.joins[@backingInt(JoinKind.raised)].edge_count = 1;
        }

        frame.region = if (frame.is_final) .abrupt else .closed;

        if (frame.takes_all) {
            walker.clock += 1;
            walker.raise_clock = frame.raise_clock;
            frame.clock = walker.clock;
        }
    }

    fn arm_close(walker: *Walker) Error!void {
        const frame = walker.top();

        assert(frame.kind == .attempt or frame.kind == .branch);
        assert(frame.is_open);

        try walker.deliver(frame, .after);
        try walker.undo(frame.mark);

        walker.is_reachable = frame.is_reachable;
    }

    fn attempt_handlers(walker: *Walker) Error!void {
        const frame = walker.top();

        assert(frame.kind == .attempt);
        assert(walker.flow.changes.count() == frame.mark);

        const is_raised = frame.joins[@backingInt(JoinKind.raised)].edge_count > 0;

        try walker.settle_union(frame, .raised);

        walker.is_reachable = is_raised;
        frame.middle = walker.flow.changes.count();
    }

    fn handlers(walker: *Walker, node: u32) Error!void {
        const tree = walker.tree;

        assert(node < tree.count());

        if (tree.kind_at(node) != .except_handler) {
            const frame = walker.top();

            assert(frame.kind == .attempt);

            try walker.undo(frame.mark);

            return;
        }

        const first = tree.child_first_of(node) orelse none;
        const next = tree.sibling_next_of(node) orelse none;

        if (next == none) {
            try walker.push(.attempt_else_close, node);
        } else {
            try walker.push(.handlers, next);
        }

        try walker.push(.handler_close, node);

        const is_typed = first != none and tree.kind_at(first) != .block;

        if (is_typed) {
            try walker.push_next(.visit, first);
            try walker.push(.site, node);
            try walker.push(.raise, node);
            try walker.push(.visit, first);
        } else {
            try walker.push(.visit, first);
        }
    }

    fn handler_close(walker: *Walker, node: u32) Error!void {
        const frame = walker.top();

        assert(frame.kind == .attempt);
        assert(walker.tree.kind_at(node) == .except_handler);

        for (walker.sites_at(node)) |site| {
            if (walker.is_tracked(site.variable)) {
                try walker.set(site.variable, .unbound);
            }
        }

        try walker.deliver(frame, .after);
        try walker.undo(frame.middle);

        walker.is_reachable = frame.joins[@backingInt(JoinKind.raised)].edge_count > 0;

        if (walker.tree.sibling_next_of(node) == null) walker.is_reachable = false;
    }

    fn finally_open(walker: *Walker) Error!void {
        const frame = walker.top();

        assert(frame.kind == .attempt);
        assert(frame.is_final);

        try walker.undo(frame.mark);

        if (frame.region != .closed) {
            try walker.region_close(frame, .abrupt);

            if (walker.raise_clock > frame.clock) {
                frame.joins[@backingInt(JoinKind.abrupt)].edge_count = 1;
            }
        }

        frame.region = .closed;
        frame.is_open = false;
        walker.raise_clock = frame.raise_clock;

        for (jump_kinds) |kind| {
            if (frame.joins[@backingInt(kind)].edge_count == 0) continue;

            try walker.settle(frame, kind);
            try walker.deliver(frame, .next);

            try walker.undo(frame.mark);
        }

        if (frame.joins[@backingInt(JoinKind.abrupt)].edge_count > 0) {
            walker.is_reachable = true;

            try walker.settle_union(frame, .abrupt);
            try walker.deliver(frame, .next);

            try walker.undo(frame.mark);
        }

        try walker.settle(frame, .next);

        frame.middle = walker.flow.changes.count();
    }

    fn finally_close(walker: *Walker) Error!void {
        const frame = walker.top();
        const completes = walker.is_reachable;

        assert(frame.kind == .attempt);
        assert(!frame.is_open);

        if (completes) try walker.effects_keep(frame);

        try walker.undo(frame.mark);

        if (completes) {
            for (jump_kinds) |kind| {
                if (kind == .after) continue;
                if (frame.joins[@backingInt(kind)].edge_count == 0) continue;

                try walker.settle(frame, kind);
                try walker.effects_apply(frame);
                try walker.jump_deliver(kind);

                try walker.undo(frame.mark);
            }

            if (frame.joins[@backingInt(JoinKind.abrupt)].edge_count > 0) {
                walker.is_reachable = true;

                try walker.settle_union(frame, .abrupt);
                try walker.effects_apply(frame);

                walker.raise();

                try walker.undo(frame.mark);
            }

            try walker.settle(frame, .after);

            if (walker.is_reachable) try walker.effects_apply(frame);
        }

        walker.frame_pop();
    }

    fn effects_keep(walker: *Walker, frame: *Frame) Error!void {
        const changes = walker.flow.changes.const_slice()[frame.middle..];

        assert(frame.is_final);
        assert(frame.joins[@backingInt(JoinKind.effect)].arrival_first == none);

        walker.stamp += 1;

        for (changes) |change| {
            const variable = &walker.flow.variables.slice()[change.variable];
            if (variable.stamp == walker.stamp) continue;

            variable.stamp = walker.stamp;

            try walker.arrive(frame, .effect, change.variable, variable.value);
        }
    }

    fn effects_apply(walker: *Walker, frame: *const Frame) Error!void {
        const arrivals = &walker.flow.arrivals;
        var current = frame.joins[@backingInt(JoinKind.effect)].arrival_first;

        assert(frame.is_final);

        for (0..arrivals.count()) |_| {
            if (current == none) break;

            const arrival = arrivals.get(current);

            try walker.set(arrival.variable, arrival.value);

            current = arrival.next;
        }

        assert(current == none);
    }

    fn with_close(walker: *Walker) Error!void {
        const frame = walker.top();

        assert(frame.kind == .attempt);
        assert(frame.region == .raised);

        try walker.region_close(frame, .raised);

        frame.region = .closed;

        try walker.deliver(frame, .after);
        try walker.undo(frame.mark);

        if (walker.raise_clock > frame.clock) {
            walker.is_reachable = true;

            try walker.settle_union(frame, .raised);
            try walker.deliver(frame, .after);

            try walker.undo(frame.mark);
        }

        try walker.close(.after);
    }

    fn branch_open(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const frame = try walker.frame_push(.branch, node);

        assert(frame.mark == walker.flow.changes.count());

        if (walker.is_condition(node)) {
            if (walker.truth_of(node) == .never) walker.is_reachable = false;
        }
    }

    fn branch_arm(walker: *Walker, node: u32) Error!void {
        assert(walker.top().kind == .branch);
        assert(walker.top().node == node);

        try walker.arm_close();

        if (walker.truth_of(node) == .always) walker.is_reachable = false;
    }

    fn branch_close(walker: *Walker) Error!void {
        const frame = walker.top();

        assert(frame.kind == .branch);
        assert(frame.mark <= walker.flow.changes.count());

        try walker.deliver(frame, .after);
        try walker.close(.after);
    }

    fn cases(walker: *Walker, node: u32) Error!void {
        const tree = walker.tree;

        assert(node < tree.count());
        assert(walker.top().kind == .branch);

        try walker.push_next(.cases, node);

        if (tree.kind_at(node) != .match_case) {
            try walker.push(.visit, node);

            return;
        }

        const pattern = tree.child_first_of(node) orelse return;
        const body = walker.child_last_of(node);
        const second = tree.sibling_next_of(pattern) orelse return;

        try walker.push(.case_close, node);
        try walker.push(.visit, body);

        if (second != body) {
            try walker.push(.case_guard, node);
            try walker.push(.visit, second);
        }

        try walker.push(.case_open, node);
        try walker.push(.visit, pattern);
    }

    fn case_open(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        const pattern = tree.child_first_of(node).?;
        const is_capture = tree.kind_at(pattern) == .match_as and
            tree.child_first_of(pattern) == null;

        assert(tree.kind_at(node) == .match_case);
        assert(walker.top().kind == .branch);

        if (is_capture) return;

        try walker.deliver(walker.top(), .next);
    }

    fn case_close(walker: *Walker) Error!void {
        const frame = walker.top();

        assert(frame.kind == .branch);
        assert(frame.is_open);

        try walker.deliver(frame, .after);
        try walker.undo(frame.mark);
        try walker.settle(frame, .next);

        frame.joins[@backingInt(JoinKind.next)] = .{};
    }

    fn loop_open(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const flow = walker.flow;
        const frame = try walker.frame_push(.loop, node);
        const sites = flow.sites.const_slice();
        const end = walker.subtree_end(node);
        const first = std.sort.partitionPoint(Site, sites, node, site_precedes);

        assert(frame.mark == flow.changes.count());
        assert(end > node);

        frame.phi_first = flow.phis.count();
        walker.stamp += 1;

        for (sites[first..]) |site| {
            if (site.node >= end) break;
            if (site.activation != walker.activation) continue;
            if (!walker.is_tracked(site.variable)) continue;

            const variable = &flow.variables.slice()[site.variable];
            if (variable.stamp == walker.stamp) continue;

            variable.stamp = walker.stamp;

            const value = walker.value_of(site.variable);
            const phi: Value = .of(.phi, flow.phis.count());

            try flow.phis.pushed(.{ .left = value, .right = value });
            try walker.set(site.variable, phi);
        }

        frame.mark = flow.changes.count();

        assert(frame.mark - frame.start == flow.phis.count() - frame.phi_first);
    }

    fn loop_test(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const frame = walker.top();
        const loops = walker.tree.kind_at(node) == .@"while";

        assert(frame.kind == .loop);
        assert(frame.node == node);

        const truth: Truth = if (loops)
            walker.truth_of(walker.tree.child_first_of(node).?)
        else
            .unknown;

        if (truth != .always) try walker.deliver(frame, .next);
        if (truth == .never) walker.is_reachable = false;
        if (!loops) walker.raise();
    }

    fn loop_back(walker: *Walker) Error!void {
        const flow = walker.flow;
        const frame = walker.top();

        assert(frame.kind == .loop);
        assert(frame.start <= frame.mark);

        try walker.deliver(frame, .continued);
        try walker.undo(frame.mark);
        try walker.settle(frame, .continued);

        if (walker.is_reachable) {
            for (flow.changes.const_slice()[frame.start..frame.mark], 0..) |change, index| {
                const phi = frame.phi_first + @as(u32, @intCast(index));

                flow.phis.slice()[phi].right = walker.value_of(change.variable);
            }
        }

        try walker.undo(frame.mark);
    }

    fn loop_else(walker: *Walker) Error!void {
        const frame = walker.top();

        assert(frame.kind == .loop);
        assert(walker.flow.changes.count() == frame.mark);

        try walker.settle(frame, .next);

        frame.is_open = false;
    }

    fn close(walker: *Walker, kind: JoinKind) Error!void {
        const frame = walker.top();

        assert(frame.kind != .activation);
        assert(kind == .after or kind == .broken);

        if (frame.kind == .loop) try walker.deliver(frame, kind);

        try walker.undo(frame.mark);
        try walker.settle(frame, kind);

        walker.frame_pop();
    }

    fn jump(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const kind: JoinKind = switch (walker.tree.kind_at(node)) {
            .@"break" => .broken,
            .@"continue" => .continued,
            .@"return" => .returned,
            else => unreachable,
        };

        assert(node > 0);

        try walker.jump_deliver(kind);

        assert(!walker.is_reachable);
    }

    fn jump_deliver(walker: *Walker, kind: JoinKind) Error!void {
        const frames = walker.flow.frames.slice();
        var index = frames.len;

        assert(kind == .broken or kind == .continued or kind == .returned);
        assert(index > 0);

        for (0..frames.len) |_| {
            index -= 1;

            const frame = &frames[index];
            const takes = switch (frame.kind) {
                .activation => true,
                .attempt => frame.is_final and frame.is_open,
                .branch => false,
                .loop => frame.is_open and kind != .returned,
            };

            if (takes) {
                const is_misplaced = frame.kind == .activation and kind != .returned;

                if (!is_misplaced) try walker.deliver(frame, kind);

                break;
            }
        }

        walker.is_reachable = false;
    }

    fn deliver(walker: *Walker, frame: *Frame, kind: JoinKind) Error!void {
        assert(frame.mark <= walker.flow.changes.count());
        assert(frame.kind != .activation or kind == .returned);

        if (!walker.is_reachable) return;

        frame.joins[@backingInt(kind)].edge_count += 1;
        walker.stamp += 1;

        const changes = walker.flow.changes.const_slice()[frame.mark..];
        const variables = walker.flow.variables.slice();

        for (changes) |change| {
            const variable = &variables[change.variable];
            if (variable.stamp == walker.stamp) continue;

            variable.stamp = walker.stamp;

            try walker.arrive(frame, kind, change.variable, variable.value);
        }
    }

    fn arrive(
        walker: *Walker,
        frame: *Frame,
        kind: JoinKind,
        variable: u32,
        value: Value,
    ) Error!void {
        const join = &frame.joins[@backingInt(kind)];
        const index = walker.flow.arrivals.count();

        assert(variable < walker.flow.variables.count());
        assert(value != Value.unseen);

        try walker.flow.arrivals.pushed(.{
            .next = join.arrival_first,
            .value = value,
            .variable = variable,
        });

        join.arrival_first = index;
    }

    fn settle(walker: *Walker, frame: *const Frame, kind: JoinKind) Error!void {
        const join = frame.joins[@backingInt(kind)];

        assert(frame.mark == walker.flow.changes.count());
        assert(kind != .raised);

        walker.is_reachable = join.edge_count > 0;

        try walker.merge(join);
    }

    fn settle_union(walker: *Walker, frame: *const Frame, kind: JoinKind) Error!void {
        var join = frame.joins[@backingInt(kind)];

        assert(frame.mark == walker.flow.changes.count());
        assert(kind == .abrupt or kind == .raised);

        join.edge_count = 0;

        try walker.merge(join);
    }

    fn merge(walker: *Walker, join: Join) Error!void {
        assert(join.arrival_first == none or join.arrival_first < walker.flow.arrivals.count());

        const arrivals = &walker.flow.arrivals;
        const variables = walker.flow.variables.slice();
        const arrival_count = arrivals.count();
        var current = join.arrival_first;

        assert(arrival_count <= arrivals.capacity());

        walker.stamp += 1;

        for (0..arrival_count) |_| {
            if (current == none) break;

            const arrival = arrivals.get(current);
            const variable = &variables[arrival.variable];

            if (variable.stamp == walker.stamp) {
                variable.merged = try walker.joined(&.{
                    .left = variable.merged,
                    .right = arrival.value,
                });

                variable.count += 1;
            } else {
                variable.stamp = walker.stamp;
                variable.merged = arrival.value;
                variable.count = 1;
            }

            current = arrival.next;
        }

        assert(current == none);

        walker.stamp += 1;
        current = join.arrival_first;

        for (0..arrival_count) |_| {
            if (current == none) break;

            const arrival = arrivals.get(current);
            const variable = &variables[arrival.variable];

            current = arrival.next;

            if (variable.stamp == walker.stamp) continue;

            variable.stamp = walker.stamp;

            const merged = if (variable.count < join.edge_count)
                try walker.joined(&.{
                    .left = variable.merged,
                    .right = walker.value_of(arrival.variable),
                })
            else
                variable.merged;

            try walker.set(arrival.variable, merged);
        }
    }

    fn joined(walker: *Walker, pair: *const struct { left: Value, right: Value }) Error!Value {
        const index = walker.flow.phis.count();

        assert(pair.left != Value.unseen);
        assert(pair.right != Value.unseen);

        if (pair.left == pair.right) return pair.left;

        try walker.flow.phis.pushed(.{ .left = pair.left, .right = pair.right });

        return .of(.phi, index);
    }

    fn raise(walker: *Walker) void {
        assert(walker.raise_clock <= walker.clock);
        assert(walker.flow.frames.count() > 0);

        if (!walker.is_reachable) return;

        walker.clock += 1;
        walker.raise_clock = walker.clock;
    }

    fn call_run(walker: *Walker, node: u32) void {
        assert(node < walker.tree.count());
        assert(walker.call.clock <= walker.clock);

        if (!walker.is_reachable) return;

        const enters = switch (walker.tree.kind_at(node)) {
            .async_function_def, .class_def, .function_def => walker.decorator_enters(node),
            .await, .yield, .yield_from => true,
            .call => walker.call_enters(node),
            else => false,
        };

        if (enters) walker.call = .{ .clock = walker.clock, .node = node };
    }

    fn decorator_enters(walker: *const Walker, node: u32) bool {
        assert(node < walker.tree.count());
        assert(node > 0);

        const view = walker.view_of(node);

        var decorators = if (view.as_function()) |function|
            function.decorators()
        else if (view.as_class()) |class|
            class.decorators()
        else
            return false;

        for (0..walker.tree.count()) |_| {
            const decorator = decorators.next() orelse return false;
            if (walker.callee_enters(decorator.node)) return true;
        }

        return false;
    }

    fn call_enters(walker: *const Walker, node: u32) bool {
        const tree = walker.tree;

        assert(tree.kind_at(node) == .call);

        const callee = tree.child_first_of(node) orelse return true;
        if (walker.callee_enters(callee)) return true;

        const start = tree.sibling_next_of(callee) orelse return false;
        const token_end = tree.at(node).token_end;

        for (0..call_scan_max) |distance| {
            const child = start + @as(u32, @intCast(distance));
            if (child >= tree.count()) return false;
            if (tree.at(child).token_start >= token_end) return false;

            switch (tree.kind_at(child)) {
                .lambda => return true,
                .name_node => switch (walker.name_class(child)) {
                    .function, .parameter, .type => return true,
                    else => {},
                },
                else => {},
            }
        }

        return true;
    }

    fn callee_enters(walker: *const Walker, start: u32) bool {
        assert(start < walker.tree.count());

        const tree = walker.tree;
        var node = start;
        var depth: u32 = 0;

        for (0..manager_depth_max) |_| {
            switch (tree.kind_at(node)) {
                .attribute => depth += 1,
                .call, .decorator, .parenthesized, .subscript => {},
                .lambda => return true,
                .name_node => return walker.name_enters(.{ .depth = depth, .node = node }),
                else => return false,
            }

            node = tree.child_first_of(node) orelse return false;
        }

        assert(node > start);

        return true;
    }

    fn name_enters(walker: *const Walker, options: struct { depth: u32, node: u32 }) bool {
        assert(walker.tree.kind_at(options.node) == .name_node);
        assert(options.depth <= manager_depth_max);

        return switch (walker.name_class(options.node)) {
            .function, .parameter => true,
            .local => walker.variable_enters(options.node),
            .type => options.depth <= 1,
            else => false,
        };
    }

    fn variable_enters(walker: *const Walker, node: u32) bool {
        const flow = walker.flow;
        const tree = walker.tree;

        assert(tree.kind_at(node) == .name_node);

        const reference = walker.semantic.reference_bound_named(walker.view_of(node).span()) orelse
            return false;
        const binding = walker.semantic.reference_at(reference).resolution.bound;
        var site = flow.variables.get(flow.variables_of.get(binding)).site_last;

        assert(binding < flow.variables_of.count());

        for (0..call_scan_max) |_| {
            if (site == none) return false;

            const held = flow.sites.get(site);

            for (flow.assignments_of(held.node)) |assignment| {
                switch (tree.kind_at(assignment.value)) {
                    .lambda, .name_node => return true,
                    .call => {
                        const callee = tree.child_first_of(assignment.value) orelse continue;
                        if (tree.kind_at(callee) != .name_node) continue;

                        switch (walker.name_class(callee)) {
                            .function, .type => return true,
                            else => {},
                        }
                    },
                    else => {},
                }
            }

            site = held.previous;
        }

        return true;
    }

    fn name_class(walker: *const Walker, node: u32) BindingClass {
        const semantic = walker.semantic;

        assert(walker.tree.kind_at(node) == .name_node);

        const span = walker.view_of(node).span();
        const reference = semantic.reference_bound_named(span) orelse return .other;
        const binding = semantic.reference_at(reference).resolution.bound;

        assert(binding < semantic.count());

        return semantic.at(binding).kind.class_of();
    }

    fn observe(walker: *Walker, index: u32) Error!void {
        assert(index < walker.flow.variables.count());

        const value = walker.value_of(index);
        const variable = &walker.flow.variables.slice()[index];

        assert(value != Value.unseen);

        if (walker.call.clock <= walker.clock_of(index)) return;
        if (value == Value.unbound) return;
        if (value == Value.of(.deferred, index)) return;

        const is_owner = variable.activation == walker.activation;
        const observation = walker.flow.observations.count();

        try walker.flow.observations.pushed(.{
            .call = if (is_owner) walker.call.node else none - 1,
            .previous = variable.observation_last,
            .value = value,
        });

        variable.observation_last = observation;
    }

    fn clock_restart(walker: *Walker, index: u32) void {
        assert(index < walker.flow.variables.count());

        const variable = &walker.flow.variables.slice()[index];

        assert(variable.is_tracked);

        if (variable.epoch == walker.activation) {
            variable.clock = walker.clock;
        } else {
            variable.entry_clock = walker.clock;
            variable.entry_epoch = walker.activation;
        }
    }

    fn region_close(walker: *Walker, frame: *Frame, kind: JoinKind) Error!void {
        const flow = walker.flow;
        const arrival_count = flow.arrivals.count();
        var current = frame.joins[@backingInt(kind)].arrival_first;

        assert(kind == .abrupt or kind == .raised);
        assert(frame.kind == .activation or frame.kind == .attempt);

        walker.stamp += 1;

        for (0..arrival_count) |_| {
            if (current == none) break;

            const arrival = flow.arrivals.get(current);

            current = arrival.next;

            try walker.region_keep(frame, kind, arrival.variable);
        }

        for (flow.changes.const_slice()[frame.mark..]) |change| {
            try walker.region_keep(frame, kind, change.variable);
        }
    }

    fn region_keep(walker: *Walker, frame: *Frame, kind: JoinKind, index: u32) Error!void {
        assert(index < walker.flow.variables.count());

        const variable = &walker.flow.variables.slice()[index];

        assert(kind == .abrupt or kind == .raised);

        if (variable.stamp == walker.stamp) return;

        variable.stamp = walker.stamp;

        if (frame.kind == .activation) {
            if (variable.activation == walker.activation) return;
        }

        const is_live = walker.raise_clock > walker.clock_of(index) and
            walker.raise_clock > frame.clock;

        if (is_live) try walker.arrive(frame, kind, index, walker.value_of(index));
    }

    fn release(walker: *Walker, index: u32) Error!void {
        assert(index < walker.flow.variables.count());

        const frames = walker.flow.frames.slice();
        const value = walker.value_of(index);
        var position = frames.len;

        assert(frames.len > 0);

        try walker.observe(index);

        const clock = walker.clock_of(index);
        var raise_clock = walker.raise_clock;

        for (0..frames.len) |_| {
            if (raise_clock <= clock) return;

            position -= 1;

            const frame = &frames[position];

            if (frame.kind == .activation) {
                const is_shared = walker.flow.variables.get(index).activation != frame.node;

                if (is_shared) try walker.arrive(frame, .raised, index, value);

                return;
            }

            if (frame.region == .closed) continue;
            if (raise_clock <= frame.clock) continue;

            const is_raised = frame.region == .raised;
            const is_taken = is_raised and frame.takes_all;

            if (is_raised) try walker.arrive(frame, .raised, index, value);

            if (is_taken) {
                raise_clock = frame.raise_clock;

                continue;
            }

            if (frame.is_final) {
                try walker.arrive(frame, .abrupt, index, value);

                raise_clock = frame.raise_clock;
            }
        }
    }

    fn set(walker: *Walker, index: u32, value: Value) Error!void {
        assert(index < walker.flow.variables.count());

        const variable = &walker.flow.variables.slice()[index];

        assert(value != Value.unseen);
        assert(variable.is_tracked);

        try walker.release(index);

        try walker.flow.changes.pushed(.{
            .clock = variable.clock,
            .epoch = variable.epoch,
            .value = variable.value,
            .variable = index,
        });

        walker.clock += 1;
        variable.clock = walker.clock;
        variable.epoch = walker.activation;
        variable.value = value;
    }

    fn undo(walker: *Walker, mark: u32) Error!void {
        const changes = &walker.flow.changes;
        const count = changes.count();

        assert(mark <= count);

        for (mark..count) |_| {
            const index = changes.get(changes.count() - 1).variable;

            try walker.release(index);

            walker.undo_last();
        }

        assert(changes.count() == mark);
    }

    fn undo_last(walker: *Walker) void {
        const change = walker.flow.changes.pop().?;
        const variable = &walker.flow.variables.slice()[change.variable];

        assert(variable.epoch == walker.activation);
        assert(variable.clock >= change.clock);

        variable.clock = change.clock;
        variable.epoch = change.epoch;
        variable.value = change.value;

        walker.clock_restart(change.variable);
    }

    fn value_of(walker: *const Walker, index: u32) Value {
        assert(index < walker.flow.variables.count());

        const variable = walker.flow.variables.get(index);

        assert(variable.is_tracked);

        if (variable.epoch == walker.activation) return variable.value;
        if (variable.activation != walker.activation) return .of(.deferred, index);
        if (variable.parameter != none) return .of(.site, variable.parameter);

        return .unbound;
    }

    fn clock_of(walker: *const Walker, index: u32) u32 {
        assert(index < walker.flow.variables.count());

        const variable = walker.flow.variables.get(index);

        assert(variable.clock <= walker.clock);

        if (variable.epoch == walker.activation) return variable.clock;
        if (variable.entry_epoch == walker.activation) return variable.entry_clock;

        return 0;
    }

    fn sites_apply(walker: *Walker, node: u32) Error!void {
        assert(node < walker.tree.count());

        const first = walker.sites_first(node);
        const sites = walker.flow.sites.const_slice();

        assert(first <= sites.len);

        for (sites[first..], first..) |site, index| {
            if (site.node != node) break;
            if (site.is_parameter) continue;
            if (!walker.is_tracked(site.variable)) continue;

            const value: Value = if (site.is_removal)
                .unbound
            else
                .of(.site, @intCast(index));

            try walker.set(site.variable, value);
        }
    }

    fn sites_at(walker: *const Walker, node: u32) []const Site {
        assert(node < walker.tree.count());

        const sites = walker.flow.sites.const_slice();
        const first = walker.sites_first(node);
        var end = first;

        assert(first <= sites.len);

        for (sites[first..]) |site| {
            if (site.node != node) break;

            end += 1;
        }

        assert(end <= sites.len);

        return sites[first..end];
    }

    fn sites_first(walker: *const Walker, node: u32) usize {
        assert(node < walker.tree.count());

        const sites = walker.flow.sites.const_slice();
        const first = std.sort.partitionPoint(Site, sites, node, site_precedes);

        assert(first <= sites.len);

        return first;
    }

    fn is_tracked(walker: *const Walker, variable: u32) bool {
        assert(variable < walker.flow.variables.count());
        assert(!walker.flow.is_truncated);

        return walker.flow.variables.get(variable).is_tracked;
    }

    fn frame_push(walker: *Walker, kind: FrameKind, node: u32) Error!*Frame {
        const flow = walker.flow;
        const mark = flow.changes.count();

        assert(node < walker.tree.count());

        walker.clock += 1;

        try flow.frames.pushed(.{
            .activation = walker.activation,
            .call = walker.call,
            .clock = walker.clock,
            .is_reachable = walker.is_reachable,
            .kind = kind,
            .mark = mark,
            .node = node,
            .raise_clock = walker.raise_clock,
            .start = mark,
        });

        const frame = walker.top();

        assert(frame.kind == kind);

        return frame;
    }

    fn frame_pop(walker: *Walker) void {
        const flow = walker.flow;
        const frame = flow.frames.pop().?;

        assert(frame.start <= flow.changes.count());
        assert(frame.start <= frame.mark);

        if (flow.frames.count() == 1) {
            if (!is_awaited(walker.top())) flow.arrivals.clear();
        }
    }

    fn top(walker: *const Walker) *Frame {
        const frames = walker.flow.frames.slice();

        assert(frames.len > 0);
        assert(frames.len <= flow_module.frame_count_max);

        return &frames[frames.len - 1];
    }

    fn attempt_parts_of(walker: *const Walker, node: u32) Parts {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        var parts: Parts = .{};
        var child = tree.child_first_of(node);

        assert(node < tree.count());

        for (0..tree.count()) |_| {
            const held = child orelse break;

            switch (tree.kind_at(held)) {
                .else_clause => parts.otherwise = held,
                .except_handler => {
                    if (parts.handler == none) parts.handler = held;
                    if (walker.handler_takes_all(held)) parts.takes_all = true;
                },
                .finally_clause => parts.finally = held,
                else => {},
            }

            child = tree.sibling_next_of(held);
        }

        assert(parts.handler == none or parts.handler > node);

        return parts;
    }

    fn handler_takes_all(walker: *const Walker, node: u32) bool {
        const tree = walker.tree;

        assert(tree.kind_at(node) == .except_handler);

        const first = tree.child_first_of(node) orelse return true;

        assert(first > node);

        return switch (tree.kind_at(first)) {
            .block => true,
            .name_node => std.mem.eql(u8, walker.text_of(first), "BaseException") or
                std.mem.eql(u8, walker.text_of(first), "Exception"),
            else => false,
        };
    }

    fn may_suppress(walker: *const Walker, node: u32) bool {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        var child = tree.child_first_of(node);

        assert(node < tree.count());

        for (0..tree.count()) |_| {
            const held = child orelse return false;

            if (tree.kind_at(held) == .with_item) {
                if (tree.child_first_of(held)) |manager| {
                    if (walker.manager_suppresses(manager)) return true;
                }
            }

            child = tree.sibling_next_of(held);
        }

        return false;
    }

    fn may_be_undefined(walker: *const Walker, node: u32) bool {
        assert(walker.tree.kind_at(node) == .name_node);
        assert(walker.flow.frames.count() > 0);

        if (walker.sites_at(node).len > 0) return false;

        return walker.semantic.reference_bound_named(walker.view_of(node).span()) == null;
    }

    fn manager_suppresses(walker: *const Walker, start: u32) bool {
        assert(start < walker.tree.count());

        const tree = walker.tree;
        var node = start;

        assert(start < tree.count());

        for (0..manager_depth_max) |_| {
            switch (tree.kind_at(node)) {
                .call, .parenthesized => node = tree.child_first_of(node) orelse return false,
                .attribute => {
                    const text = walker.text_of(node);
                    const dot = std.mem.findScalarLast(u8, text, '.') orelse return false;

                    return names_suppressor(std.mem.trim(u8, text[dot + 1 ..], " \t"));
                },
                .name_node => {
                    if (names_suppressor(walker.text_of(node))) return true;

                    return walker.is_local_manager(node);
                },
                else => return false,
            }
        }

        assert(node >= start);

        return false;
    }

    fn is_local_manager(walker: *const Walker, node: u32) bool {
        const semantic = walker.semantic;

        assert(walker.tree.kind_at(node) == .name_node);

        const span = walker.view_of(node).span();
        const reference = semantic.reference_bound_named(span) orelse return false;
        const binding = semantic.reference_at(reference).resolution.bound;

        assert(binding < semantic.count());

        return switch (semantic.at(binding).kind) {
            .class_definition, .function_definition => true,
            else => false,
        };
    }

    fn is_condition(walker: *const Walker, node: u32) bool {
        assert(node < walker.tree.count());

        const parent = walker.tree.parent_of(node) orelse return false;

        assert(parent < node);

        const kind = walker.tree.kind_at(parent);
        const result = kind == .@"if" or kind == .if_exp;

        if (result) assert(node > 0);

        return result;
    }

    fn truth_of(walker: *const Walker, node: u32) Truth {
        assert(node == none or node < walker.tree.count());
        assert(walker.flow.frames.count() > 0);

        if (node == none) return .unknown;

        if (walker.tree.kind_at(node) != .constant) return .unknown;

        const text = walker.text_of(node);

        if (std.mem.eql(u8, text, "True")) return .always;
        if (std.mem.eql(u8, text, "1")) return .always;
        if (std.mem.eql(u8, text, "False")) return .never;
        if (std.mem.eql(u8, text, "None")) return .never;
        if (std.mem.eql(u8, text, "0")) return .never;

        return .unknown;
    }

    fn is_decorated(walker: *const Walker, node: u32) bool {
        assert(node < walker.tree.count());

        const held = walker.view_of(node).as_function() orelse return false;
        var decorators = held.decorators();

        assert(held.view.node == node);

        return decorators.next() != null;
    }

    fn child_last_of(walker: *const Walker, node: u32) u32 {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        var last = tree.child_first_of(node) orelse return none;

        assert(last > node);

        for (0..tree.count()) |_| {
            last = tree.sibling_next_of(last) orelse break;
        }

        assert(tree.parent_of(last) == node);

        return last;
    }

    fn subtree_end(walker: *const Walker, node: u32) u32 {
        assert(node < walker.tree.count());

        const tree = walker.tree;
        var held = node;

        assert(node < tree.count());

        for (0..tree.count()) |_| {
            if (tree.sibling_next_of(held)) |next| {
                assert(next > node);

                return next;
            }

            held = tree.parent_of(held) orelse break;
        }

        return tree.count();
    }

    fn text_of(walker: *const Walker, node: u32) []const u8 {
        assert(node < walker.tree.count());

        const span = walker.view_of(node).span();

        assert(span.end() <= walker.source.len);

        return span.text(walker.source);
    }

    fn view_of(walker: *const Walker, node: u32) View {
        assert(node < walker.tree.count());
        assert(walker.view.tree == walker.tree);

        return .init(walker.tree, walker.view.tokens, walker.view.raw, node);
    }
};

const Parts = struct {
    finally: u32 = none,
    handler: u32 = none,
    otherwise: u32 = none,
    takes_all: bool = false,
};

const call_scan_max: u32 = 256;
const comprehension_scan_max: u32 = 3;
const function_child_max: u32 = 8;
const jump_kinds = [_]JoinKind{ .after, .broken, .continued, .returned };
const manager_depth_max: u32 = 16;
const steps_per_node: u32 = 16;

pub fn walk(flow: *Flow, input: *const Input) Error!void {
    var walker: Walker = .{
        .activation = 0,
        .clock = 1,
        .flow = flow,
        .is_reachable = true,
        .raise_clock = 0,
        .semantic = input.semantic,
        .source = input.source,
        .stamp = 0,
        .tree = input.view.tree,
        .view = input.view,
    };

    assert(flow.reads.count() == input.semantic.reference_count());
    assert(input.view.node == 0);

    try walker.run();
}

fn is_awaited(frame: *const Frame) bool {
    assert(frame.kind == .activation);
    assert(frame.start == frame.mark);

    for (frame.joins) |join| {
        if (join.arrival_first != none) return true;
    }

    return false;
}

fn is_sequence(kind: Kind) bool {
    assert(kind.is_node());

    const result = kind == .list or kind == .parenthesized or kind == .tuple;

    if (result) assert(kind != .name_node);

    return result;
}

fn load_precedes(node: u32, load: Load) bool {
    assert(node < none);
    assert(load.node < none);

    return load.node < node;
}

fn may_raise(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .attribute,
        .await,
        .bin_op,
        .call,
        .formatted_value,
        .starred,
        .subscript,
        .unary_op,
        .yield,
        .yield_from,
        => true,
        else => false,
    };

    if (result) assert(kind != .name_node);

    return result;
}

fn names_suppressor(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    const suppressors = [_][]const u8{
        "assertRaises",
        "assertRaisesRegex",
        "raises",
        "suppress",
    };

    for (suppressors) |held| {
        if (std.mem.eql(u8, name, held)) return true;
    }

    return false;
}

fn site_precedes(node: u32, site: Site) bool {
    assert(node < none);
    assert(site.node < none);

    return site.node < node;
}

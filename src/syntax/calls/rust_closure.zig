const std = @import("std");
const assert = std.debug.assert;
const Call = @import("../view.zig").View.Call;
const Calls = calls_module.Calls;
const Front = @import("../front.zig").Front;
const RustChildren = @import("../rust.zig").Children;
const RustView = @import("../rust.zig").View;
const Shape = calls_module.Shape;
const Span = @import("../../stdx.zig").bounded.Span;
const View = @import("../view.zig").View;
const calls_module = @import("../calls.zig");
const child_count_max = @import("../view.zig").child_count_max;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const group_close_of = @import("../front.zig").group_close_of;
const rust = @import("rust.zig");

pub const Handed = struct {
    call: u32,
    function: u32,
    input: u32,
    span: Span,

    fn opens_by(sought: Sought, handed: Handed) bool {
        assert(sought.call > 0);
        assert(handed.call > 0);

        if (handed.call == sought.call) return handed.span.offset <= sought.offset;
        return handed.call < sought.call;
    }
};

const Handing = struct {
    call: Call,
    function: View,
};

const Inputs = struct {
    close: u32,
    held: RustChildren,

    fn next(inputs: *Inputs) ?RustView {
        assert(inputs.close > 0);
        assert(inputs.held.tree.count() > 0);

        for (0..child_count_max) |_| {
            const child = inputs.held.next() orelse return null;
            if (child.token_start() > inputs.close) return null;
            if (child.kind() == .bare_fn_arg) return type_first_of(child);
            if (child.kind().is_type()) return child;
        }

        return null;
    }
};

const Settled = enum {
    itself,
    never,
    spelled,
};

const Sought = struct {
    call: u32,
    offset: u32,
};

const Taken = struct {
    call: Call,
    offset: u32,
};

pub fn bound_push(calls: *Calls, front: *const Front, call: Call) void {
    assert(call.view == .rust);
    assert(front.language == .rust);

    if (call.receiver() != null) return;
    if (!hands_closure(call)) return;

    const callee = call.callee() orelse return;
    if (callee.rust.kind() != .expr_path) return;

    const path = callee.rust.child_first_of(.path) orelse return;
    if (path.child_first_of(.path_segment) == null) return;

    const name = call.name_token() orelse return;
    if (path.token_start() != name) return;

    const bound = calls.function_bound_of(front, front.tokens()[name].span()) orelse return;
    const function = front.view(bound.node) orelse return;

    closures_push(calls, front, .{ .call = call, .function = function });
}

pub fn handed_push(calls: *Calls, front: *const Front, call: Call, target: u32) void {
    assert(call.view == .rust);
    assert(target < calls.functions().len);

    if (!hands_closure(call)) return;

    const function = front.view(calls.functions()[target].node) orelse return;

    closures_push(calls, front, .{ .call = call, .function = function });
}

pub fn input_shape_of(calls: *const Calls, front: *const Front, parameter: View) ?Shape {
    assert(parameter == .rust);
    assert(parameter.index() < front.node_count());

    const taken = taken_of(parameter) orelse return null;
    const handed = handed_of(calls, &taken) orelse return null;
    const function = front.view(handed.function) orelse return null;
    const input = front.view(handed.input) orelse return null;
    const span = input.span();

    switch (settled_of(front, taken.call, function, input.rust)) {
        .itself => {
            var shape = rust.self_shape_of(front, parameter.span()) orelse return null;

            shape.borrowed = rust.references_of(front, span);
            shape.shared = rust.is_shared_reference(front, span);

            return shape;
        },
        .never => return null,
        .spelled => return calls_module.rust_type_shape(front, span),
    }
}

fn argument_around(closure: View) View {
    assert(closure == .rust);
    assert(closure.rust.kind() == .expr_closure);

    var current = closure;

    for (0..frame_depth_max) |_| {
        const above = current.parent() orelse return current;
        if (!passes_through(above)) return current;

        assert(above.index() < current.index());

        current = above;
    }

    return current;
}

fn bounds_inputs_of(front: *const Front, holder: RustView) ?Inputs {
    assert(front.language == .rust);
    assert(holder.node < holder.tree.count());

    var bounds = holder.children_of(.trait_bound);

    for (0..child_count_max) |_| {
        const bound = bounds.next() orelse return null;
        const path = bound.child_first_of(.path) orelse continue;
        const segment = path.children_of(.path_segment).last() orelse continue;
        if (segment_inputs_of(front, segment)) |inputs| return inputs;
    }

    return null;
}

fn callable_inputs_of(front: *const Front, function: View, declared: RustView) ?Inputs {
    assert(function == .rust);
    assert(declared.kind().is_type());

    var current = declared;

    for (0..child_count_max) |_| {
        switch (current.kind()) {
            .type_bare_fn => return .{
                .close = current.token_end(),
                .held = current.children_of(.bare_fn_arg),
            },
            .type_impl_trait, .type_trait_object => return bounds_inputs_of(front, current),
            .type_paren, .type_reference => current = type_first_of(current) orelse return null,
            .type_path => return generic_inputs_of(front, function, current),
            else => return null,
        }
    }

    return null;
}

fn clause_inputs_of(front: *const Front, function: View, name: Span) ?Inputs {
    assert(function == .rust);
    assert(name.end() <= front.source.len);

    const bindings = front.bindings();
    const written = bindings.reference_declared_named(name) orelse return null;
    const binding = bindings.reference_at(written).declared() orelse return null;
    var references = bindings.references_of(binding);

    for (0..bindings.reference_count()) |_| {
        const reference = references.next() orelse return null;
        const subject = front.view(reference.node) orelse continue;
        const predicate = predicate_of(subject) orelse continue;
        if (!constrains(&.{ .function = function, .predicate = predicate })) continue;
        if (bounds_inputs_of(front, predicate.rust)) |inputs| return inputs;
    }

    return null;
}

fn closure_in(argument: View) ?View {
    assert(argument == .rust);
    assert(argument.index() > 0);

    var current = argument;

    for (0..frame_depth_max) |_| {
        if (current.rust.kind() == .expr_closure) return current;
        if (!passes_through(current)) return null;

        current = current.child_first() orelse return null;
    }

    return null;
}

fn closures_push(calls: *Calls, front: *const Front, handing: Handing) void {
    assert(handing.call.view == .rust);
    assert(handing.function == .rust);

    const callee = handing.function.as_function() orelse return;
    const before = calls.rust.handed.const_slice();

    if (before.len > 0) {
        const last = before[before.len - 1].call;
        if (last == handing.call.view.index()) return;

        assert(last < handing.call.view.index());
    }

    var arguments = handing.call.arguments();
    var parameters = callee.parameters();

    if (callee.receiver() != null) {
        _ = parameters.next() orelse return;

        if (handing.call.receiver() == null) _ = arguments.next() orelse return;
    }

    for (0..child_count_max) |_| {
        const argument = arguments.next() orelse return;
        const parameter = parameters.next() orelse return;
        const closure = closure_in(argument) orelse continue;
        const declared = parameter.type_of orelse continue;
        var inputs = callable_inputs_of(front, handing.function, declared.rust) orelse continue;

        inputs_push(calls, &handing, closure, &inputs);
    }
}

fn constrains(options: *const struct { function: View, predicate: View }) bool {
    assert(options.function == .rust);
    assert(options.predicate.rust.kind() == .predicate_type);

    const clause = options.predicate.parent() orelse return false;
    const holder = clause.parent() orelse return false;
    const around = options.function.parent() orelse return false;

    assert(clause.rust.kind() == .where_clause);

    if (holder.index() == around.index()) return true;
    if (holder.rust.kind() != .signature) return false;

    const signed = holder.parent() orelse return false;
    return signed.index() == options.function.index();
}

fn generic_inputs_of(front: *const Front, function: View, held: RustView) ?Inputs {
    assert(function == .rust);
    assert(held.kind() == .type_path);

    const name = calls_module.name_first_in(front, held.span()) orelse return null;
    if (!std.meta.eql(name, held.span())) return null;

    const bound = calls_module.declaring_view_of(front, name) orelse return null;
    const declaring = bound.declaring;
    if (declaring.rust.kind() != .type_param) return null;
    if (bounds_inputs_of(front, declaring.rust)) |found| return found;
    return clause_inputs_of(front, function, name);
}

fn handed_of(calls: *const Calls, taken: *const Taken) ?*const Handed {
    const handed = calls.rust.handed.const_slice();

    assert(taken.call.view == .rust);
    assert(handed.len <= std.math.maxInt(u32));

    const sought: Sought = .{ .call = taken.call.view.index(), .offset = taken.offset };
    const end = std.sort.partitionPoint(Handed, handed, sought, Handed.opens_by);
    if (end == 0) return null;

    const found = &handed[end - 1];
    if (found.call != sought.call) return null;
    if (!found.span.contains(sought.offset)) return null;
    return found;
}

fn hands_closure(call: Call) bool {
    assert(call.view == .rust);
    assert(call.view.index() < call.view.node_count());

    var arguments = call.arguments();

    for (0..child_count_max) |_| {
        const argument = arguments.next() orelse return false;
        if (closure_in(argument) != null) return true;
    }

    return false;
}

fn inputs_push(calls: *Calls, handing: *const Handing, closure: View, inputs: *Inputs) void {
    assert(closure.rust.kind() == .expr_closure);
    assert(closure.index() > handing.call.view.index());

    const function = closure.as_function() orelse return;
    var parameters = function.parameters();

    for (0..child_count_max) |_| {
        const parameter = parameters.next() orelse return;
        const input = inputs.next() orelse return;
        if (calls.rust.handed.full()) return;

        calls.rust.handed.push(.{
            .call = handing.call.view.index(),
            .function = handing.function.index(),
            .input = input.node,
            .span = parameter.span,
        });
    }
}

fn names_own(front: *const Front, function: View, input: RustView) bool {
    assert(front.language == .rust);
    assert(function == .rust);

    for (rust.tokens_in(front, input.span())) |token| {
        if (token.kind != .identifier) continue;

        const bound = calls_module.declaring_view_of(front, token.span()) orelse continue;
        if (bound.declaring.rust.kind() != .type_param) continue;
        if (function.span().contains(bound.name.offset)) return true;
    }

    return false;
}

fn passes_through(held: View) bool {
    assert(held == .rust);
    assert(held.index() < held.node_count());

    return switch (held.rust.kind()) {
        .expr_group, .expr_paren, .expr_reference => true,
        else => false,
    };
}

fn predicate_of(subject: View) ?View {
    assert(subject == .rust);
    assert(subject.index() < subject.node_count());

    var current = subject;

    for (0..frame_depth_max) |_| {
        const above = current.parent() orelse return null;

        if (above.rust.kind() == .predicate_type) {
            const first = type_first_of(above.rust) orelse return null;
            return if (first.node == current.index()) above else null;
        }

        if (!std.meta.eql(above.span(), subject.span())) return null;

        current = above;
    }

    return null;
}

fn receives_itself(front: *const Front, call: Call, function: View) bool {
    assert(call.view == .rust);
    assert(function == .rust);

    if (call.receiver()) |receiver| return rust.names_itself(front, receiver.span());

    const callee = function.as_function() orelse return false;
    if (callee.receiver() == null) return false;

    var arguments = call.arguments();
    const first = arguments.next() orelse return false;
    return rust.names_itself(front, first.span());
}

fn segment_inputs_of(front: *const Front, segment: RustView) ?Inputs {
    const tokens = front.tokens();

    assert(segment.kind() == .path_segment);
    assert(segment.token_end() <= tokens.len);

    const open = segment.token_start() + 1;
    if (open >= segment.token_end()) return null;
    if (!tokens[open].is_punctuation(.paren_open)) return null;

    const close = group_close_of(tokens, .{ .end = segment.span().end(), .start = open }) orelse
        return null;
    return .{ .close = close, .held = segment.children() };
}

fn settled_of(front: *const Front, call: Call, function: View, input: RustView) Settled {
    assert(call.view == .rust);
    assert(function == .rust);

    const block = function.parent() orelse return .never;
    const received = receives_itself(front, call, function);
    const around = calls_module.struct_enclosing(front, call.view.span().offset);
    const shared = received and around != null and around.?.index() == block.index();
    if (shared) return if (names_own(front, function, input)) .never else .spelled;

    const implements = block.rust.kind() == .item_impl;
    const opened = block.rust.kind() == .item_trait or
        (implements and rust.unnamed_type_of(front, function) != null);
    var itself = false;

    for (rust.tokens_in(front, input.span())) |token| {
        if (token.kind != .identifier) continue;

        if (std.mem.eql(u8, token.text(front.source), "Self")) {
            itself = true;
        } else if (rust.is_parameter(front, token.span())) {
            return .never;
        } else {}
    }

    if (!itself) return .spelled;
    if (!opened) return .spelled;
    if (!received) return .never;

    const spelled = calls_module.name_first_in(front, input.span()) orelse return .never;
    const alone = spelled.end() == input.span().end();
    return if (alone) .itself else .never;
}

fn taken_of(parameter: View) ?Taken {
    assert(parameter == .rust);
    assert(parameter.index() > 0);

    const closure = parameter.parent() orelse return null;
    if (closure.rust.kind() != .expr_closure) return null;

    const above = argument_around(closure).parent() orelse return null;
    const call = above.as_call() orelse return null;

    return .{ .call = call, .offset = parameter.span().offset };
}

fn type_first_of(held: RustView) ?RustView {
    assert(held.node < held.tree.count());

    var children = held.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;
        if (child.kind().is_type()) return child;
    }

    return null;
}

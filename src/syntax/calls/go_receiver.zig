const std = @import("std");
const assert = std.debug.assert;
const Bound = calls_module.Bound;
const Calls = calls_module.Calls;
const Front = @import("../front.zig").Front;
const GoView = @import("../go.zig").View;
const Shape = calls_module.Shape;
const View = @import("../view.zig").View;
const calls_module = @import("../calls.zig");
const go = @import("go.zig");
const none = @import("../semantic.zig").none;
const scan = @import("../../text.zig").scan;

const Frame = struct {
    name: u32,
    step: Step,
    top: u32,
};

const Known = struct {
    type: ?GoView,
};

const Lists = struct {
    parameters: ?GoView,
    results: ?GoView,
};

const Opened = union(enum) {
    held: ?GoView,
    hop: struct { step: Step, value: GoView },
    under: GoView,

    const unknown: Opened = .{ .held = null };
};

const Step = union(enum) {
    element,
    key,
    result: u32,
    same,
};

const Walk = struct {
    calls: *const Calls,
    frame_count: u32,
    frames: [frame_count_max]Frame,
    front: *const Front,

    fn type_of(walk: *Walk, expression: GoView) ?GoView {
        assert(walk.frame_count == 0);
        assert(expression.node < walk.front.node_count());

        const step_count_max: u64 = @as(u64, walk.front.node_count()) * (frame_count_max + 1);
        var current = expression;
        var top = expression.node;

        for (0..step_count_max) |_| {
            const held = if (walk.known_at(current)) |known|
                known.type
            else switch (walk.opened_of(current)) {
                .held => |held| held,
                .hop => |hop| hopped: {
                    if (walk.frame_count == frame_count_max) break :hopped null;

                    walk.frames[walk.frame_count] = .{
                        .name = current.node,
                        .step = hop.step,
                        .top = top,
                    };

                    walk.frame_count += 1;
                    current = hop.value;
                    top = hop.value.node;

                    continue;
                },
                .under => |child| {
                    assert(child.node > current.node);

                    current = child;

                    continue;
                },
            };

            return walk.climbed(.{ .from = current, .top = top }, held);
        }

        return null;
    }

    fn binary_opened(walk: *const Walk, node: GoView) Opened {
        assert(node.kind() == .binary_expr);
        assert(walk.frame_count <= frame_count_max);

        const first = node.child_first() orelse return .unknown;
        var positions = node.positions();

        for (0..node.raw.len) |_| {
            const position = positions.next() orelse return .unknown;

            switch (node.token_kind(position)) {
                .ampersand_ampersand,
                .bang_equal,
                .bar_bar,
                .equal_equal,
                .greater,
                .greater_equal,
                .less,
                .less_equal,
                => return .unknown,
                .comment, .newline => {},
                else => break,
            }
        }

        if (first.kind() != .basic_lit) return .{ .under = first };
        return .{ .under = node.children().last().? };
    }

    fn bound_opened(walk: *const Walk, name: GoView, bound: *const Bound) Opened {
        const front = walk.front;

        assert(name.kind() == .ident);
        assert(bound.binding < front.bindings().count());

        const declared = front.view_as(GoView, front.bindings().at(bound.binding).node);
        const declaring = bound.declaring.go;

        if (go.guards_a_switch(declaring)) {
            if (go.guarded_type_of(bound)) |spelled| return .{ .held = spelled };

            const assertion = declaring.children().last().?;
            const operand = assertion.child_first() orelse return .unknown;

            return .{ .hop = .{ .step = .same, .value = operand } };
        }

        const placed = go.place_of(front, bound.binding);
        if (placed.type_node != none) return .{ .held = declared.at(placed.type_node) };
        if (placed.value_node == none) return ranged_opened(declared);

        const value = declared.at(placed.value_node);
        if (placed.position == 0) return .{ .hop = .{ .step = .same, .value = value } };

        const call = value.unparenthesized().as_call() orelse return .unknown;
        const callee = call.callee() orelse return .unknown;

        return .{ .hop = .{ .step = .{ .result = placed.position }, .value = callee } };
    }

    fn called_opened(walk: *const Walk, node: GoView) Opened {
        assert(node.kind() == .call_expr);
        assert(node.node < walk.front.node_count());

        const call = node.as_call().?;
        const callee = call.callee() orelse return .unknown;
        const inner = callee.unparenthesized();

        if (inner.kind() == .ident) {
            const text = inner.text(walk.front.source);
            const is_named = scan.word_in(&.{ "append", "make", "max", "min", "new" }, text);
            const bindings = walk.front.bindings();

            const is_builtin = is_named and
                bindings.reference_declared_named(inner.span()) == null;

            if (is_builtin) {
                var arguments = call.arguments();
                const first = arguments.next() orelse return .unknown;
                if (std.mem.eql(u8, text, "make")) return .{ .held = first };
                if (!std.mem.eql(u8, text, "new")) return .{ .under = first };
                return if (walk.converts(first)) .{ .held = first } else .{ .under = first };
            }
        }

        return if (walk.converts(callee)) .{ .held = callee } else .{ .under = callee };
    }

    fn climbed(walk: *Walk, start: struct { from: GoView, top: u32 }, opened: ?GoView) ?GoView {
        assert(start.top <= start.from.node);
        assert(walk.frame_count <= frame_count_max);
        if (opened) |found| assert(found.node < walk.front.node_count());

        const step_count_max: u64 = @as(u64, walk.front.node_count()) * (frame_count_max + 1);
        var current = start.from;
        var held = opened;
        var top = start.top;

        for (0..step_count_max) |_| {
            walk.calls.results.value_put(.{
                .node = current.node,
                .value = if (held) |found| found.node else none,
            });

            if (current.node != top) {
                const above = current.parent().?;

                if (held) |found| {
                    held = walk.closed_of(.{ .above = above, .from = current }, found);
                }

                current = above;

                continue;
            }

            if (walk.frame_count == 0) return held;

            walk.frame_count -= 1;

            const frame = walk.frames[walk.frame_count];

            if (held) |found| held = walk.stepped(frame.step, found);

            current = current.at(frame.name);
            top = frame.top;
        }

        return null;
    }

    fn closed_of(
        walk: *const Walk,
        climb: struct { above: GoView, from: GoView },
        held: GoView,
    ) ?GoView {
        const above = climb.above;
        const from = climb.from;

        assert(above.node < from.node);
        assert(held.node < walk.front.node_count());

        return switch (above.kind()) {
            .binary_expr, .index_list_expr, .paren_expr, .slice_expr => held,
            .call_expr => if (above.child_first().?.node == from.node)
                walk.result_of(held, 0)
            else
                held,
            .index_expr => {
                const is_instance = held.kind() == .func_type or walk.names_a_type(from);

                return if (is_instance) held else walk.element_of(held);
            },
            .selector_expr => walk.member_of(.{
                .held = held,
                .name = above.children_of(.ident).last() orelse return null,
            }),
            .star_expr => walk.pointee_of(held),
            .unary_expr => if (above.holds(.arrow)) walk.element_of(held) else held,
            else => null,
        };
    }

    fn converts(walk: *const Walk, callee: GoView) bool {
        assert(callee.node < walk.front.node_count());
        assert(walk.frame_count <= frame_count_max);

        const inner = callee.unparenthesized();

        switch (inner.kind()) {
            .array_type,
            .chan_type,
            .func_type,
            .interface_type,
            .map_type,
            .struct_type,
            => return true,
            .ident, .index_expr, .index_list_expr, .star_expr => {},
            else => return false,
        }

        const name = go.type_name_of(inner) orelse return false;
        if (name.parent()) |above| {
            if (above.kind() == .selector_expr) return false;
        }

        return switch (go.named_type_of(walk.front, name)) {
            .declared, .elsewhere => true,
            .imported, .nameless => false,
        };
    }

    fn element_of(walk: *const Walk, held: GoView) ?GoView {
        assert(held.node < walk.front.node_count());
        assert(walk.frame_count <= frame_count_max);

        if (held.kind() == .ellipsis) return held.child_first();

        const shape = walk.underlying_of(held) orelse return null;

        return switch (shape.kind()) {
            .array_type, .chan_type, .map_type => shape.children().last(),
            .func_type => walk.yielded_of(shape, 1),
            .star_expr => {
                const inner = shape.child_first() orelse return null;
                const pointed = walk.underlying_of(inner) orelse return null;

                return if (pointed.kind() == .array_type) pointed.children().last() else null;
            },
            else => null,
        };
    }

    fn key_of(walk: *const Walk, held: GoView) ?GoView {
        assert(held.node < walk.front.node_count());
        assert(walk.frame_count <= frame_count_max);

        const shape = walk.underlying_of(held) orelse return null;

        return switch (shape.kind()) {
            .chan_type => shape.children().last(),
            .func_type => walk.yielded_of(shape, 0),
            .map_type => shape.child_first(),
            else => null,
        };
    }

    fn known_at(walk: *const Walk, node: GoView) ?Known {
        assert(node.node < walk.front.node_count());
        assert(walk.frame_count <= frame_count_max);

        const value = walk.calls.results.value_at(node.node) orelse return null;
        if (value == none) return .{ .type = null };

        assert(value < walk.front.node_count());

        return .{ .type = node.at(value) };
    }

    fn member_of(walk: *const Walk, sought: struct { held: GoView, name: GoView }) ?GoView {
        assert(sought.held.node < walk.front.node_count());
        assert(sought.name.kind() == .ident);

        const text = sought.name.text(walk.front.source);
        const holder = walk.pointee_of(sought.held) orelse return null;
        const found = go.member_found(walk.calls, walk.front, .{ .held = holder, .name = text });

        switch (found orelse return null) {
            .field => |field| return field.as_field().?.type_of(),
            .method => |row| {
                const node = walk.calls.rows.const_slice()[row].node;
                const function = walk.front.view_as(GoView, node).as_function() orelse return null;

                return function.signature();
            },
        }
    }

    fn named_opened(walk: *const Walk, name: GoView) Opened {
        const front = walk.front;

        assert(name.kind() == .ident);
        assert(name.node < front.node_count());

        const bound = calls_module.declaring_view_of(front, name.span()) orelse
            return .{ .held = name };
        const binding = go.semantic_of(front).at(bound.binding);

        return switch (binding.kind) {
            .import, .type => .{ .held = name },
            .function => .{ .held = name.at(binding.node).parent() },
            .field, .import_blank, .import_dot, .label, .method, .type_parameter => .unknown,
            .@"const", .parameter, .receiver, .result, .short, .variable => {
                return walk.bound_opened(name, &bound);
            },
        };
    }

    fn names_a_type(walk: *const Walk, node: GoView) bool {
        assert(node.node < walk.front.node_count());
        assert(walk.frame_count <= frame_count_max);

        if (node.kind() != .ident) return false;

        return switch (go.named_type_of(walk.front, node)) {
            .declared, .elsewhere => true,
            .imported, .nameless => false,
        };
    }

    fn opened_of(walk: *const Walk, node: GoView) Opened {
        assert(node.node < walk.front.node_count());
        assert(walk.frame_count <= frame_count_max);

        return switch (node.kind()) {
            .array_type,
            .chan_type,
            .func_type,
            .interface_type,
            .map_type,
            .struct_type,
            => .{ .held = node },
            .binary_expr => walk.binary_opened(node),
            .call_expr => walk.called_opened(node),
            .composite_lit => .{ .held = node.literal_type() },
            .func_lit => .{ .held = node.as_function().?.signature() },
            .ident => walk.named_opened(node),
            .index_expr,
            .index_list_expr,
            .paren_expr,
            .selector_expr,
            .slice_expr,
            .star_expr,
            .unary_expr,
            => .{ .under = node.child_first() orelse return .unknown },
            .type_assert_expr => if (node.children().count() == 2)
                .{ .held = node.children().last() }
            else
                .unknown,
            else => .unknown,
        };
    }

    fn pointee_of(walk: *const Walk, held: GoView) ?GoView {
        assert(held.node < walk.front.node_count());
        assert(walk.frame_count <= frame_count_max);

        const inner = held.unparenthesized();
        if (inner.kind() == .star_expr) return inner.child_first();

        const shape = walk.underlying_of(inner) orelse return inner;
        return if (shape.kind() == .star_expr) shape.child_first() else inner;
    }

    fn result_of(walk: *const Walk, held: GoView, position: u32) ?GoView {
        assert(held.node < walk.front.node_count());
        assert(position < none);

        const shape = walk.underlying_of(held) orelse return null;
        if (shape.kind() != .func_type) return null;

        const results = lists_of(shape).results orelse return null;

        return walk.type_listed(results, position);
    }

    fn stepped(walk: *const Walk, step: Step, held: GoView) ?GoView {
        assert(held.node < walk.front.node_count());
        assert(walk.frame_count < frame_count_max);
        if (step == .result) assert(step.result < none);

        return switch (step) {
            .element => walk.element_of(held),
            .key => walk.key_of(held),
            .result => |position| walk.result_of(held, position),
            .same => held,
        };
    }

    fn type_listed(walk: *const Walk, list: GoView, position: u32) ?GoView {
        assert(list.node < walk.front.node_count());
        assert(position < none);

        const found = walk.calls.results.type_at(.{ .go = list }, position) orelse return null;

        return found.go;
    }

    fn underlying_of(walk: *const Walk, held: GoView) ?GoView {
        assert(held.node < walk.front.node_count());
        assert(walk.frame_count <= frame_count_max);

        var current = held.unparenthesized();

        for (0..alias_count_max) |_| {
            switch (current.kind()) {
                .ident, .index_expr, .index_list_expr, .selector_expr => {},
                else => return current,
            }

            const specification = switch (go.spelled_type_of(walk.front, current)) {
                .declared => |declared| declared.as_specification().?,
                .elsewhere, .imported, .nameless => return null,
            };
            const spelled = specification.type_spelled() orelse return null;

            current = spelled.unparenthesized();
        }

        return null;
    }

    fn yielded_of(walk: *const Walk, iterator: GoView, position: u32) ?GoView {
        assert(iterator.kind() == .func_type);
        assert(position < 2);

        const parameters = lists_of(iterator).parameters orelse return null;
        const yield = walk.type_listed(parameters, 0) orelse return null;
        const shape = walk.underlying_of(yield) orelse return null;
        if (shape.kind() != .func_type) return null;

        const yielded = lists_of(shape).parameters orelse return null;

        return walk.type_listed(yielded, position);
    }
};

const alias_count_max: u32 = 32;
const frame_count_max: u32 = 64;

pub fn shape_of(calls: *const Calls, front: *const Front, receiver: View) ?Shape {
    assert(receiver == .go);
    assert(receiver.index() < front.node_count());

    var walk: Walk = .{ .calls = calls, .frame_count = 0, .frames = undefined, .front = front };
    const held = walk.type_of(receiver.go) orelse return null;
    const name = go.type_name_of(held) orelse return null;
    const above = name.parent() orelse return null;
    if (above.kind() != .selector_expr) return .plain(name.span());

    const qualifier = above.child_first() orelse return null;

    return .plain(qualifier.span());
}

fn lists_of(signature: GoView) Lists {
    assert(signature.kind() == .func_type);
    assert(signature.node < signature.tree.count());

    const last = signature.children().last() orelse return .{ .parameters = null, .results = null };

    if (signature.tree.sibling_previous_of(last.node)) |node| {
        const previous = signature.at(node);
        const listed = previous.kind() == .field_list and
            previous.token_kind(previous.token_start()) == .paren_open;
        if (listed) return .{ .parameters = previous, .results = last };
    }

    if (last.kind() != .field_list) return .{ .parameters = null, .results = null };
    return .{ .parameters = last, .results = null };
}

fn ranged_opened(name: GoView) Opened {
    assert(name.kind() == .ident);

    const statement = name.parent() orelse return .unknown;
    if (statement.kind() != .range_stmt) return .unknown;

    const keyword = statement.token_first(.range_keyword) orelse return .unknown;
    const is_key = statement.child_first().?.node == name.node;
    var children = statement.children();

    for (0..statement.tree.count()) |_| {
        const child = children.next() orelse return .unknown;
        if (child.token_start() < keyword) continue;
        return .{ .hop = .{ .step = if (is_key) .key else .element, .value = child } };
    }

    return .unknown;
}

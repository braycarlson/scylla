const std = @import("std");
const assert = std.debug.assert;
const Calls = calls_module.Calls;
const Front = @import("../front.zig").Front;
const Root = calls_module.Root;
const RustChildren = @import("../rust.zig").Children;
const RustView = @import("../rust.zig").View;
const Shape = calls_module.Shape;
const Span = @import("../../stdx.zig").bounded.Span;
const Spelled = rust_expansion.Spelled;
const TextPair = @import("../front.zig").TextPair;
const Token = @import("../token.zig");
const View = @import("../view.zig").View;
const calls_module = @import("../calls.zig");
const child_count_max = @import("../view.zig").child_count_max;
const names_equal = @import("../front.zig").names_equal;
const rust = @import("rust.zig");
const rust_closure = @import("rust_closure.zig");
const rust_expansion = @import("rust_expansion.zig");

const Frame = struct {
    count: u32,
    mode: Mode,
    root: ?Root,
    source: Source,
    steps: [steps_max]Step,

    fn of(front: *const Front, name: Span) ?Frame {
        assert(front.language == .rust);
        assert(name.end() <= front.source.len);

        const bound = calls_module.declaring_view_of(front, name) orelse return null;
        var child = binding_at(front, bound.name) orelse return null;
        var frame: Frame = .{
            .count = 0,
            .mode = .of(front, child),
            .root = null,
            .source = .unknown,
            .steps = undefined,
        };

        for (0..patterns_max) |_| {
            const above = child.parent() orelse return null;

            switch (above.rust.kind()) {
                .field_pat, .pat_ident, .pat_or, .pat_paren => {},
                .pat_reference, .pat_slice, .pat_struct, .pat_tuple, .pat_tuple_struct => {
                    if (frame.count == steps_max) return null;

                    frame.steps[frame.count] = .{ .child = child.index(), .pattern = above };
                    frame.count += 1;
                },
                else => {
                    const plain = frame.count == 0 and above.rust.kind() == .local;
                    if (plain) return null;

                    frame.source = .of(front, &.{ .holder = above, .pattern = child });
                    frame.narrow(front);

                    return frame;
                },
            }

            child = above;
        }

        return null;
    }

    fn base_of(frame: *Frame, calls: *const Calls, front: *const Front) ?Shape {
        assert(front.language == .rust);
        assert(frame.root == null);

        const expression = switch (frame.source) {
            .element, .value => |held| held,
            .input => |parameter| return rust_closure.input_shape_of(calls, front, parameter),
            .type => |span| return calls_module.rust_type_shape(front, span),
            .unknown => return null,
        };

        const root = Root.of(front, expression.span()) orelse return null;

        frame.root = root;

        return calls.root_shape_of(front, &root);
    }

    fn matched_of(frame: *Frame, calls: *const Calls, front: *const Front, base: Shape) ?Shape {
        assert(front.language == .rust);
        assert(base.spelled.end() <= front.source.len);

        const root = if (frame.root) |*held| held else return base;
        const shape = calls.rooted_shape_of(front, root, &.{ .shape = base }) orelse return null;
        if (frame.source != .element) return shape;
        if (shape.key == null) return calls.element_in(front, &shape, .element);
        if (frame.count == 0) return null;

        const position = frame.steps[frame.count - 1].position() orelse return null;

        frame.count -= 1;

        return calls.element_in(front, &shape, if (position.index == 0) .key else .value);
    }

    fn narrow(frame: *Frame, front: *const Front) void {
        assert(frame.root == null);
        assert(frame.count <= steps_max);

        for (0..steps_max) |_| {
            if (frame.source != .value) return;
            if (frame.count == 0) return;

            const step = &frame.steps[frame.count - 1];
            if (step.pattern.rust.kind() != .pat_tuple) return;

            const value = frame.source.value;
            if (value.rust.kind() != .expr_tuple) return;

            const position = step.position() orelse return;
            const element = position.child_in(value.rust.children()) orelse return;

            frame.source = .of_value(front, .{ .rust = element });
            frame.count -= 1;
        }
    }

    fn shape_of(frame: *Frame, calls: *const Calls, front: *const Front, base: ?Shape) ?Shape {
        assert(frame.count <= steps_max);
        assert(front.language == .rust);
        if (base) |held| assert(held.spelled.end() <= front.source.len);

        var place: Place = .{ .calls = calls, .front = front };

        if (base) |held| place.hold(frame.matched_of(calls, front, held));

        for (0..frame.count) |back| {
            place.descend(&frame.steps[frame.count - 1 - back]);
        }

        return place.bound_shape_of(frame.mode);
    }
};

const Members = struct {
    rest: []const Token,

    fn count(members: *const Members) ?u32 {
        assert(members.rest.len <= std.math.maxInt(u32));

        var held = members.*;

        for (0..positions_max) |index| {
            _ = held.next() orelse return @intCast(index);
        }

        return null;
    }

    fn next(members: *Members) ?Span {
        assert(members.rest.len <= std.math.maxInt(u32));

        const rest = members.rest;
        if (rest.len == 0) return null;

        var depth: calls_module.RustDepth = .{};
        var stop = rest.len;

        for (rest, 0..) |token, index| {
            const separates = depth.is_zero() and token.is_punctuation(.comma);

            if (separates) {
                stop = index;
                break;
            }

            depth.step(token);
        }

        members.rest = rest[@min(stop + 1, rest.len)..];

        if (stop == 0) return null;
        return .between(.{ .start = rest[0].offset, .stop = rest[stop - 1].end() });
    }
};

const Mode = enum {
    inherited,
    moved,
    shared,
    unique,

    fn of(front: *const Front, binding: View) Mode {
        assert(binding.rust.kind() == .pat_ident);
        assert(binding.token_start() < binding.token_end());

        const tokens = front.tokens()[binding.token_start()..binding.token_end()];
        const first = tokens[0].text(front.source);
        if (std.mem.eql(u8, first, "mut")) return .moved;
        if (!std.mem.eql(u8, first, "ref")) return .inherited;
        if (tokens.len == 1) return .shared;
        return if (std.mem.eql(u8, tokens[1].text(front.source), "mut")) .unique else .shared;
    }
};

const Payload = struct {
    holders: []const []const u8,
    position: u32,
    variant: []const u8,
};

const Place = struct {
    calls: *const Calls,
    front: *const Front,
    referenced: bool = false,
    shape: ?Shape = null,
    shared: bool = false,

    fn bound_shape_of(place: *const Place, mode: Mode) ?Shape {
        if (place.shared) assert(place.referenced);

        var held = place.shape orelse return null;

        assert(held.spelled.length > 0);

        const borrowed = switch (mode) {
            .inherited => place.referenced,
            .moved => false,
            .shared, .unique => true,
        };

        if (borrowed) {
            held.borrowed +|= 1;
            held.shared = if (mode == .inherited) place.shared else mode == .shared;
        }

        return held;
    }

    fn descend(place: *Place, step: *const Step) void {
        const front = place.front;

        assert(front.language == .rust);
        assert(step.child > step.pattern.index());

        const kind = step.pattern.rust.kind();

        if (kind == .pat_reference) {
            const held = place.shape orelse return;

            place.referenced = false;
            place.shared = false;
            place.hold(rust.referent_shape_of(front, held));

            return;
        }

        place.enter();
        place.hold(switch (kind) {
            .pat_slice => sliced_of(front, step, place.shape orelse return),
            .pat_struct => fielded_of(place.calls, front, step, place.shape),
            .pat_tuple => tupled_of(front, step, place.shape orelse return),
            .pat_tuple_struct => constructed_of(front, step, place.shape),
            else => null,
        });
    }

    fn enter(place: *Place) void {
        assert(place.front.language == .rust);
        if (place.shared) assert(place.referenced);

        for (0..patterns_max) |_| {
            const held = place.shape orelse return;
            const referent = rust.referent_shape_of(place.front, held) orelse return;

            place.referenced = true;
            place.shape = referent;
            place.shared = place.shared or rust.is_shared(place.front, held);
        }
    }

    fn hold(place: *Place, shape: ?Shape) void {
        assert(place.front.language == .rust);
        if (shape) |held| assert(held.spelled.end() <= place.front.source.len);

        place.shape = if (shape) |held| place.calls.normalized_of(place.front, &held) else null;

        if (place.shape) |held| assert(held.spelled.end() <= place.front.source.len);
    }
};

const Position = struct {
    from_end: bool,
    index: u32,

    fn child_in(position: Position, children: RustChildren) ?RustView {
        assert(position.index < positions_max);
        assert(children.tree.count() > 0);

        var held = children;
        const index = if (position.from_end)
            position.index_in(count_of(children) orelse return null) orelse return null
        else
            position.index;

        for (0..index) |_| {
            _ = held.next() orelse return null;
        }

        return held.next();
    }

    fn index_in(position: Position, count: u32) ?u32 {
        assert(position.from_end);
        assert(position.index < positions_max);

        if (position.index >= count) return null;

        const index = count - 1 - position.index;

        assert(index < count);

        return index;
    }

    fn numbered(text: []const u8) ?Position {
        assert(text.len > 0);

        const index = std.fmt.parseInt(u16, text, 10) catch |err| switch (err) {
            error.InvalidCharacter, error.Overflow => return null,
        };

        return if (index < positions_max) .{ .from_end = false, .index = index } else null;
    }
};

const Source = union(enum) {
    element: View,
    input: View,
    type: Span,
    unknown,
    value: View,

    fn of(front: *const Front, options: *const struct { holder: View, pattern: View }) Source {
        assert(options.holder == .rust);
        assert(options.holder.index() < options.pattern.index());

        switch (options.holder.rust.kind()) {
            .arm => {
                const match = options.holder.parent() orelse return .unknown;
                if (match.rust.kind() != .expr_match) return .unknown;
                return .of_value(front, match.child_first() orelse return .unknown);
            },
            .expr_closure => return .{ .input = options.pattern },
            .expr_for_loop => {
                const walked = calls_module.iterable_of(options.holder) orelse return .unknown;
                return .{ .element = calls_module.expression_unwrapped_of(front, walked) };
            },
            .expr_let => {
                const value = options.holder.rust.children().last() orelse return .unknown;
                if (value.node == options.pattern.index()) return .unknown;
                return .of_value(front, .{ .rust = value });
            },
            .local => {
                const declaration = options.holder.as_declaration() orelse return .unknown;
                return .of_value(front, declaration.value() orelse return .unknown);
            },
            .pat_type => {
                const written = options.holder.type_of() orelse return .unknown;
                return .{ .type = written.span() };
            },
            else => return .unknown,
        }
    }

    fn of_value(front: *const Front, expression: View) Source {
        assert(expression == .rust);
        assert(expression.index() < front.node_count());

        return .{ .value = calls_module.expression_unwrapped_of(front, expression) };
    }
};

const Step = struct {
    child: u32,
    pattern: View,

    fn position(step: *const Step) ?Position {
        assert(step.pattern == .rust);
        assert(step.child > step.pattern.index());

        var children = step.pattern.rust.children();
        var count: u32 = 0;
        var from_end = false;

        for (0..positions_max) |_| {
            const child = children.next() orelse return null;

            switch (child.kind()) {
                .attribute, .path => continue,
                .pat_rest => {
                    from_end = true;
                    break;
                },
                else => {},
            }

            if (child.node == step.child) return .{ .from_end = false, .index = count };

            count += 1;
        }

        if (!from_end) return null;

        for (0..positions_max) |_| {
            const child = children.next() orelse return null;
            if (child.node != step.child) continue;

            const index = count_of(children) orelse return null;
            return .{ .from_end = true, .index = index };
        }

        return null;
    }
};

const frames_max: u32 = 8;
const names_max: u32 = 4;
const patterns_max: u32 = 64;
const positions_max: u32 = 256;
const payloads = [_]Payload{
    .{ .holders = &.{"ControlFlow"}, .position = 0, .variant = "Break" },
    .{ .holders = &.{"ControlFlow"}, .position = 1, .variant = "Continue" },
    .{ .holders = &.{"Result"}, .position = 1, .variant = "Err" },
    .{ .holders = &.{"Bound"}, .position = 0, .variant = "Excluded" },
    .{ .holders = &.{"Bound"}, .position = 0, .variant = "Included" },
    .{ .holders = &.{ "Mutex", "Result", "RwLock" }, .position = 0, .variant = "Ok" },
    .{ .holders = &.{"Poll"}, .position = 0, .variant = "Ready" },
    .{ .holders = &.{"Option"}, .position = 0, .variant = "Some" },
};
const steps_max: u32 = 16;

pub fn applied_in(
    front: *const Front,
    options: *const struct { held: Shape, holder: Shape },
) Shape {
    assert(front.language == .rust);
    assert(options.held.spelled.end() <= front.source.len);
    assert(options.holder.spelled.end() <= front.source.len);

    const span = options.held.outer orelse return options.held;
    const argument = argument_of(front, options.holder, span) orelse return options.held;
    return shape_as(front, argument) orelse options.held;
}

pub fn numbered_in(
    calls: *const Calls,
    front: *const Front,
    held: Shape,
    number: []const u8,
) ?Shape {
    assert(front.language == .rust);
    assert(held.spelled.end() <= front.source.len);
    assert(number.len > 0);

    var parts = std.mem.splitScalar(u8, number, '.');
    var shape = calls.normalized_of(front, &held) orelse return null;

    for (0..number.len) |_| {
        const part = parts.next() orelse break;
        const position = Position.numbered(part) orelse return null;

        shape = numbered_at(front, shape, position) orelse return null;
    }

    return shape;
}

pub fn shape_as(front: *const Front, written: Spelled) ?Shape {
    assert(front.language == .rust);
    assert(written.span.end() <= front.source.len);

    var shape = calls_module.rust_type_shape(front, written.span) orelse return null;

    shape.applied = written.applied;

    const settled = rust_expansion.settled_of(front, .{
        .applied = written.applied,
        .span = shape.spelled,
    });
    if (settled.span.offset == shape.spelled.offset) return shape;

    const inner = calls_module.rust_type_shape(front, settled.span) orelse return shape;

    shape.spelled = inner.spelled;
    if (shape.indexed) return shape;
    if (shape.tuple != null) return shape;

    shape.element = inner.element;
    shape.index_depth = inner.index_depth;
    shape.indexed = inner.indexed;
    shape.key = inner.key;
    shape.tuple = inner.tuple;

    return shape;
}

pub fn shape_of(calls: *const Calls, front: *const Front, name: Span) ?Shape {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    var base: ?Shape = null;
    var count: u32 = 0;
    var current = name;
    var frames: [frames_max]Frame = undefined;

    for (&frames) |*frame| {
        frame.* = Frame.of(front, current) orelse break;
        count += 1;
        base = frame.base_of(calls, front);
        if (base != null) break;

        current = if (frame.root) |*root| root.name() else break;
    }

    for (0..count) |back| base = frames[count - 1 - back].shape_of(calls, front, base);

    return base;
}

pub fn written_in(front: *const Front, holder: Shape, span: Span) ?Shape {
    assert(front.language == .rust);
    assert(holder.spelled.end() <= front.source.len);
    assert(span.end() <= front.source.len);

    return shape_as(front, argument_of(front, holder, span) orelse return null);
}

fn argument_of(front: *const Front, holder: Shape, span: Span) ?Spelled {
    assert(front.language == .rust);
    assert(holder.spelled.end() <= front.source.len);
    assert(span.end() <= front.source.len);

    const base = rust.based_of(front, .{
        .applied = holder.applied,
        .span = holder.outer orelse holder.spelled,
    });
    const own = base.span;
    const applied = base.applied orelse own;
    const held = rust_expansion.argument_in(front, .{ .applied = applied, .span = span }) orelse
        return null;
    const entered = held.applied != null or held.span.offset != span.offset;
    const settled = entered or base.applied == null;
    if (settled) return held;

    const inner = rust_expansion.argument_in(front, .{ .applied = own, .span = span }) orelse
        return null;
    const passed = inner.applied == null and inner.span.offset != span.offset;
    if (!passed) return inner;
    return rust_expansion.argument_in(front, .{ .applied = applied, .span = inner.span });
}

fn binding_at(front: *const Front, name: Span) ?View {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    var current = front.view_at(.name, name.offset) orelse return null;

    for (0..names_max) |_| {
        if (current.rust.kind() == .pat_ident) return current;
        if (current.category() != .name) return null;

        current = current.parent() orelse return null;
    }

    return null;
}

fn constructed_of(front: *const Front, step: *const Step, held: ?Shape) ?Shape {
    assert(front.language == .rust);
    assert(step.pattern.rust.kind() == .pat_tuple_struct);
    if (held) |holder| assert(holder.spelled.end() <= front.source.len);

    const path = step.pattern.rust.child_first_of(.path) orelse return null;
    const position = step.position() orelse return null;
    const definition = constructor_of(front, path) orelse {
        if (position.index > 0) return null;
        return payload_of(front, path, held orelse return null);
    };
    const fields = definition.child_first_of(.fields_unnamed) orelse return null;
    return typed_by(front, position.child_in(fields.children()) orelse return null, held);
}

fn constructor_of(front: *const Front, path: RustView) ?RustView {
    assert(front.language == .rust);
    assert(path.kind() == .path);

    var name: ?Span = null;
    var owner: ?Span = null;
    var segments = path.children_of(.path_segment);

    for (0..child_count_max) |_| {
        const segment = segments.next() orelse break;

        owner = name;
        name = (segment.child_first_of(.ident) orelse return null).span();
    }

    const last = name orelse return null;

    if (calls_module.declaring_view_of(front, last)) |bound| {
        if (bound.declaring.rust.kind() == .variant) return bound.declaring.rust;
    }

    if (owner) |held| {
        if (type_named(front, held)) |definition| {
            if (definition.kind() == .item_enum) return variant_in(front, definition, last);
        }
    }

    const definition = type_named(front, last) orelse return null;
    return if (definition.kind() == .item_enum) null else definition;
}

fn count_of(children: RustChildren) ?u32 {
    assert(children.tree.count() > 0);

    var held = children;

    for (0..positions_max) |index| {
        _ = held.next() orelse return @intCast(index);
    }

    return null;
}

fn field_name_of(field: View) ?Span {
    assert(field == .rust);
    assert(field.rust.kind() == .field_pat);

    var children = field.rust.children();

    for (0..positions_max) |_| {
        const child = children.next() orelse return null;

        switch (child.kind()) {
            .attribute => {},
            .pat_ident => return (child.child_first_of(.ident) orelse return null).span(),
            else => return child.span(),
        }
    }

    return null;
}

fn field_named(front: *const Front, fields: RustView, name: Span) ?RustView {
    assert(fields.kind() == .fields_named);
    assert(name.end() <= front.source.len);

    var children = fields.children_of(.field);

    for (0..positions_max) |_| {
        const field = children.next() orelse return null;
        const declared = field.child_first_of(.ident) orelse return null;
        const pair: TextPair = .{
            .first = declared.span().text(front.source),
            .second = name.text(front.source),
        };
        if (names_equal(.rust, &pair)) return field;
    }

    return null;
}

fn fielded_of(
    calls: *const Calls,
    front: *const Front,
    step: *const Step,
    held: ?Shape,
) ?Shape {
    assert(front.language == .rust);
    assert(step.pattern.rust.kind() == .pat_struct);
    if (held) |holder| assert(holder.spelled.end() <= front.source.len);

    const path = step.pattern.rust.child_first_of(.path) orelse return null;
    const definition = constructor_of(front, path) orelse return null;
    const field = front.view(step.child) orelse return null;
    const name = field_name_of(field) orelse return null;

    if (definition.child_first_of(.fields_named)) |fields| {
        if (definition.kind() == .variant) {
            return typed_by(front, field_named(front, fields, name) orelse return null, held);
        }

        const owner = (definition.child_first_of(.ident) orelse return null).span();
        const shape = calls_module.bridge_lookup_field(calls, front, &.{
            .held = owner.text(front.source),
            .identity = .of(front, owner),
            .name = name.text(front.source),
        }) orelse return null;

        return if (held) |holder|
            applied_in(front, &.{ .held = shape, .holder = holder })
        else
            shape;
    }

    const fields = definition.child_first_of(.fields_unnamed) orelse return null;
    const position = Position.numbered(name.text(front.source)) orelse return null;
    return typed_by(front, position.child_in(fields.children()) orelse return null, held);
}

fn numbered_at(front: *const Front, held: Shape, position: Position) ?Shape {
    assert(front.language == .rust);
    assert(held.spelled.end() <= front.source.len);
    assert(position.index < positions_max);

    const shape = rust.resolved_of(front, held);
    if (shape.indexed) return null;

    if (shape.tuple) |tuple| {
        const span = tuple_element_of(front, tuple, position) orelse return null;
        return written_in(front, shape, span);
    }

    const definition = type_named(front, shape.spelled) orelse return null;
    if (definition.kind() == .item_enum) return null;

    const fields = definition.child_first_of(.fields_unnamed) orelse return null;
    return typed_by(front, position.child_in(fields.children()) orelse return null, shape);
}

fn payload_of(front: *const Front, path: RustView, held: Shape) ?Shape {
    assert(front.language == .rust);
    assert(held.spelled.end() <= front.source.len);
    assert(path.kind() == .path);

    const segment = path.children_of(.path_segment).last() orelse return null;
    const name = (segment.child_first_of(.ident) orelse return null).span().text(front.source);

    inline for (payloads) |payload| {
        if (std.mem.eql(u8, payload.variant, name)) {
            return calls_module.rust_argument_shape_of(front, &held, .{
                .names = payload.holders,
                .position = payload.position,
            });
        }
    }

    return null;
}

fn sliced_of(front: *const Front, step: *const Step, held: Shape) ?Shape {
    assert(front.language == .rust);
    assert(held.spelled.end() <= front.source.len);
    assert(step.pattern.rust.kind() == .pat_slice);

    const child = front.view(step.child) orelse return null;
    const shape = rust.resolved_of(front, held);
    if (!shape.indexed) return null;
    if (child.rust.child_first_of(.pat_rest) != null) return shape;
    return written_in(front, shape, shape.element orelse return null);
}

fn tuple_element_of(front: *const Front, tuple: Span, position: Position) ?Span {
    assert(front.language == .rust);
    assert(position.index < positions_max);
    assert(tuple.end() <= front.source.len);

    const tokens = rust.tokens_in(front, tuple);
    if (tokens.len < 2) return null;
    if (!tokens[0].is_punctuation(.paren_open)) return null;
    if (!tokens[tokens.len - 1].is_punctuation(.paren_close)) return null;

    var members: Members = .{ .rest = tokens[1 .. tokens.len - 1] };
    const index = if (position.from_end)
        position.index_in(members.count() orelse return null) orelse return null
    else
        position.index;

    for (0..index) |_| {
        _ = members.next() orelse return null;
    }

    return members.next();
}

fn tupled_of(front: *const Front, step: *const Step, held: Shape) ?Shape {
    assert(front.language == .rust);
    assert(held.spelled.end() <= front.source.len);
    assert(step.pattern.rust.kind() == .pat_tuple);

    const position = step.position() orelse return null;
    const shape = rust.resolved_of(front, held);
    if (shape.indexed) return null;

    const tuple = shape.tuple orelse return null;
    const span = tuple_element_of(front, tuple, position) orelse return null;
    return written_in(front, shape, span);
}

fn type_named(front: *const Front, name: Span) ?RustView {
    assert(front.language == .rust);
    assert(name.end() <= front.source.len);

    const itself = std.mem.eql(u8, name.text(front.source), "Self");
    const head = if (itself) rust.self_head_of(front, name) orelse return null else name;
    const definition = rust.declared_type_of(front, head) orelse return null;

    return switch (definition.rust.kind()) {
        .item_enum, .item_struct, .item_union => definition.rust,
        else => null,
    };
}

fn typed_by(front: *const Front, field: RustView, holder: ?Shape) ?Shape {
    assert(front.language == .rust);
    assert(field.kind() == .field);
    if (holder) |held| assert(held.spelled.end() <= front.source.len);

    const declared = field.as_field() orelse return null;
    const span = (declared.type_of() orelse return null).span();
    if (holder) |held| return written_in(front, held, span);
    return calls_module.rust_type_shape(front, span);
}

fn variant_in(front: *const Front, definition: RustView, name: Span) ?RustView {
    assert(definition.kind() == .item_enum);
    assert(name.end() <= front.source.len);

    const index = rust.item_in(front, .{
        .from = definition.node,
        .module = definition.node,
        .name = name.text(front.source),
        .wanted = .value,
    }) orelse return null;
    const declared = front.view(front.bindings().at(index).node) orelse return null;
    const variant = declared.declaring_of();
    return if (variant.rust.kind() == .variant) variant.rust else null;
}

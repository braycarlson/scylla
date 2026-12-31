const std = @import("std");
const assert = std.debug.assert;
const Front = @import("../front.zig").Front;
const Kind = @import("../zig.zig").Kind;
const Semantic = @import("../zig.zig").semantic.Semantic;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const View = @import("../zig.zig").ast.View;
const child_count_max = @import("../view.zig").child_count_max;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const is_zig_quoted = @import("../front.zig").is_zig_quoted;
const scan = @import("../../text.zig").scan;
const stream = @import("../stream.zig");

const Action = enum {
    done,
    moved,
    silent,
    stuck,
};

const Builtin = enum {
    @"@TypeOf",
    @"@This",
    @"@addrSpaceCast",
    @"@alignCast",
    @"@as",
    @"@call",
    @"@constCast",
    @"@field",
    @"@panic",
    @"@compileError",
    @"@trap",
    @"@unionInit",
    @"@volatileCast",
};

const Bound = struct {
    kind: BindingKind,
    name: Span,
    node: u32,
};

const Capture = struct {
    group_start: u32,
    ordinal: u32,
};

const Entry = struct {
    bound: bool,
    call: u32,
    function: u32,
    outer: u32,
    site: u32,
};

pub const Found = struct {
    head: ?Span,
    node: ?u32,
};

const Library = enum {
    entry,
    entry_iterator,
    key_iterator,
    list,
    map,
    none,
    segmented_list,
    slice,
    value_iterator,
};

const Member = struct {
    container: View,
    name: Span,
};

const Slot = struct {
    ordinal: u32,
    signature: View,
};

const State = struct {
    arm: u32,
    bound: bool,
    element: u32,
    fork_depth: u32,
    forks_types: bool,
    group: u32,
    head: u32,
    key: u32,
    library: Library,
    node: u32,
    overflowed: bool,
    scope: u32,
    spare: u32,
    steps: [step_count_max]Step,
    step_count: u32,

    fn at(node: u32) State {
        assert(node < none);

        return .{
            .arm = none,
            .bound = false,
            .element = none,
            .fork_depth = none,
            .forks_types = false,
            .group = none,
            .head = none,
            .key = none,
            .library = .none,
            .node = node,
            .overflowed = false,
            .scope = none,
            .spare = none,
            .step_count = 0,
            .steps = undefined,
        };
    }

    fn held_as(state: *State, node: u32) void {
        assert(state.library == .none);
        assert(node < none);

        state.push(.{ .first = 0, .kind = .instance, .second = 0 });
        state.node = node;
    }

    fn pop(state: *State) void {
        assert(state.step_count > 0);
        assert(state.step_count <= step_count_max);

        state.step_count -= 1;
    }

    fn push(state: *State, step: Step) void {
        assert(state.step_count <= step_count_max);

        if (state.step_count == step_count_max) {
            state.overflowed = true;
            return;
        }

        state.steps[state.step_count] = step;
        state.step_count += 1;
    }

    fn push_member(state: *State, name: Span) void {
        assert(state.step_count <= step_count_max);
        assert(name.length > 0);

        state.push(.member_of(name));
    }

    fn second(state: *const State) ?Step {
        assert(state.step_count <= step_count_max);
        assert(state.step_count > 0);

        if (state.step_count < 2) return null;
        return state.steps[state.step_count - 2];
    }

    fn second_drop(state: *State) void {
        assert(state.step_count <= step_count_max);
        assert(state.step_count >= 2);

        state.steps[state.step_count - 2] = state.steps[state.step_count - 1];
        state.step_count -= 1;
    }

    fn top(state: *const State) ?Step {
        assert(state.step_count <= step_count_max);

        if (state.step_count == 0) return null;
        return state.steps[state.step_count - 1];
    }

    fn top_is(state: *const State, kind: StepKind) bool {
        assert(state.step_count <= step_count_max);

        const held = state.top() orelse return false;

        return held.kind == kind;
    }
};

const Step = struct {
    first: u32,
    kind: StepKind,
    second: u32,

    fn member_of(spelled: Span) Step {
        assert(spelled.length > 0);

        return .{ .first = spelled.offset, .kind = .member, .second = spelled.length };
    }

    fn name(step: *const Step) Span {
        assert(step.kind == .member);
        assert(step.second > 0);

        return .{ .length = step.second, .offset = step.first };
    }
};

const StepKind = enum(u32) {
    call,
    deref,
    element,
    instance,
    member,
    ordinal,
    parameter,
    payload,
    strip,
    tag,
    type_of,
};

const Target = struct {
    head: u32,
    node: ?u32,
};

const BindingKind = @FieldType(Semantic.Binding, "kind");
const Namespace = @FieldType(Semantic.Binding, "namespace");

const Resolver = struct {
    entries: [entry_count_max]Entry,
    entry_count: u32,
    front: *const Front,
    semantic: *const Semantic,
    spare_count: u32,
    spares: [spare_count_max]State,
    work: [work_count_max]State,
    work_count: u32,

    fn init(resolver: *Resolver, front: *const Front) void {
        assert(front.language == .zig);

        resolver.entry_count = 0;
        resolver.front = front;
        resolver.semantic = front.bindings().zig;
        resolver.spare_count = 0;
        resolver.work_count = 0;

        assert(resolver.semantic.scope_count() > 0);
    }

    fn view(resolver: *const Resolver, node: u32) View {
        assert(resolver.front.language == .zig);
        assert(node < resolver.front.node_count());

        return resolver.front.view(node).?.zig;
    }

    fn text(resolver: *const Resolver, span: Span) []const u8 {
        assert(span.end() <= resolver.front.source.len);

        return span.text(resolver.front.source);
    }

    fn run(resolver: *Resolver, start: *const State) Target {
        assert(resolver.work_count == 0);
        assert(start.step_count <= step_count_max);

        resolver.work[0] = start.*;
        resolver.work_count = 1;

        var agreed: ?u32 = null;
        var arm: u32 = none;
        var forks_types = false;
        var group: u32 = none;
        var head: u32 = none;
        var missed = false;

        for (0..work_count_max) |index| {
            if (index >= resolver.work_count) break;

            var state = resolver.work[index];
            const action = resolver.drive(&state);
            if (head == none) head = state.head;
            if (action == .silent) continue;
            if (state.forks_types) forks_types = true;

            if (action != .done) {
                missed = true;
                continue;
            }

            if (agreed) |node| {
                if (node == state.node) continue;

                const grouped = group != none and group == state.group;
                const alternates = grouped and arm != state.arm;
                if (!alternates) return .{ .head = head, .node = null };
            } else {
                agreed = state.node;
                arm = state.arm;
                group = state.group;
            }
        }

        const partial = missed and forks_types;

        return .{ .head = head, .node = if (partial) null else agreed };
    }

    fn drive(resolver: *Resolver, state: *State) Action {
        assert(state.node < resolver.front.node_count());
        assert(resolver.work_count > 0);

        for (0..advance_count_max) |_| {
            const action = if (state.overflowed) .stuck else resolver.advance(state);
            if (action == .moved) continue;
            if (action != .stuck) return action;
            if (state.spare == none) return .stuck;

            assert(state.spare < resolver.spare_count);

            const head = state.head;

            state.* = resolver.spares[state.spare];
            if (state.head == none) state.head = head;
        }

        return .stuck;
    }

    fn advance(resolver: *Resolver, state: *State) Action {
        assert(state.node < resolver.front.node_count());
        assert(state.step_count <= step_count_max);

        if (state.library != .none) return resolver.library_advance(state);

        const node = resolver.view(state.node);

        resolver.head_mark(state, node);

        return switch (node.kind()) {
            .container_decl, .root, .tagged_union => resolver.container_advance(state, node),
            .array_type, .error_union, .optional_type, .ptr_type => constructor_advance(
                state,
                node,
            ),
            .fn_decl, .fn_proto => resolver.function_advance(state, node),
            .identifier_node => resolver.identifier_advance(state, node),
            .field_access => resolver.access_advance(state, node),
            .builtin_call => resolver.builtin_advance(state, node),
            .call => resolver.call_advance(state, node),
            .enum_literal => resolver.literal_advance(state, node),
            .array_init_dot, .struct_init_dot => resolver.fields_advance(state, node),
            .block, .@"catch", .@"for", .@"if" => resolver.branch_advance(state, node),
            .@"orelse", .@"switch", .@"while" => resolver.branch_advance(state, node),
            .array_init, .struct_init => value_step(state, node, .instance),
            .array_access => resolver.index_advance(state, node),
            .@"try", .unwrap_optional => value_step(state, node, .payload),
            .deref => value_step(state, node, .deref),
            .address_of, .array_cat, .@"comptime" => value_advance(state, node),
            .grouped_expression, .@"nosuspend", .slice => value_advance(state, node),
            else => .stuck,
        };
    }

    fn container_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(state.library == .none);
        assert(node.index() == state.node);

        if (state.fork_depth != none) {
            if (state.step_count <= state.fork_depth) state.forks_types = true;

            state.fork_depth = none;
        }

        const step = state.top() orelse return .done;

        switch (step.kind) {
            .strip => state.pop(),
            .member => return resolver.member_static(state, .{
                .container = node,
                .name = step.name(),
            }),
            .instance => {
                const next = state.second() orelse return .done;

                switch (next.kind) {
                    .deref, .payload => state.second_drop(),
                    .member => return resolver.member_held(state, .{
                        .container = node,
                        .name = next.name(),
                    }),
                    .ordinal => return ordinal_field(state, node, next.first),
                    .tag => return resolver.tag_advance(state, node),
                    .type_of => {
                        state.pop();
                        state.pop();
                    },
                    .call, .element, .instance, .parameter, .strip => return .stuck,
                }
            },
            .call, .deref, .element, .ordinal, .parameter, .payload, .tag, .type_of => {
                return .stuck;
            },
        }

        return .moved;
    }

    fn member_static(resolver: *Resolver, state: *State, member: Member) Action {
        assert(state.top_is(.member));
        assert(member.name.length > 0);

        if (resolver.member_find(member, .value)) |bound| {
            state.pop();

            if (bound.kind == .function) {
                state.node = bound.node;
                state.bound = false;
                return .moved;
            }

            return resolver.variable_advance(state, resolver.view(bound.node));
        }

        _ = resolver.member_find(member, .field) orelse return .stuck;

        const keyword = resolver.keyword_of(member.container) orelse return .stuck;
        const tagged = keyword == .enum_keyword or keyword == .union_keyword;
        if (!tagged) return .stuck;

        state.pop();
        state.push(.{ .first = 0, .kind = .instance, .second = 0 });
        return .moved;
    }

    fn member_held(resolver: *Resolver, state: *State, member: Member) Action {
        assert(state.top_is(.instance));
        assert(member.name.length > 0);

        if (resolver.member_find(member, .field)) |bound| {
            const field = resolver.view(bound.node).as_field() orelse return .stuck;

            const spelled = field.type_of() orelse {
                if (resolver.keyword_of(member.container) != .enum_keyword) return .stuck;

                state.second_drop();
                return .moved;
            };

            state.second_drop();
            state.node = spelled.index();
            return .moved;
        }

        if (resolver.member_find(member, .value)) |bound| {
            if (bound.kind != .function) return .stuck;

            state.pop();
            state.pop();
            state.node = bound.node;
            state.bound = true;
            return .moved;
        }

        const ordinal = tuple_ordinal(resolver.text(member.name)) orelse return .stuck;
        return ordinal_field(state, member.container, ordinal);
    }

    fn keyword_of(resolver: *const Resolver, container: View) ?Kind {
        assert(resolver.front.language == .zig);
        assert(container.index() < resolver.front.node_count());

        const held = container.as_container() orelse return null;

        return held.keyword();
    }

    fn member_find(resolver: *const Resolver, member: Member, namespace: Namespace) ?Bound {
        assert(namespace == .field or namespace == .value);
        assert(member.name.length > 0);
        assert(member.name.end() <= resolver.front.source.len);

        const scope = resolver.scope_of(member.container.index()) orelse return null;
        const index = resolver.semantic.binding_newest_in(scope, namespace, &.{
            .name = resolver.text(member.name),
            .source = resolver.front.source,
        }) orelse return null;

        const binding = resolver.semantic.at(index);

        assert(binding.scope == scope);

        return .{ .kind = binding.kind, .name = binding.name, .node = binding.node };
    }

    fn scope_of(resolver: *const Resolver, node: u32) ?u32 {
        assert(resolver.semantic.scope_count() > 0);
        assert(node < resolver.front.node_count());

        const scopes = resolver.semantic.scope_slice();
        const first = std.sort.partitionPoint(Semantic.Scope, scopes, node, scope_before);

        for (scopes[first..], first..) |*scope, index| {
            if (scope.node != node) return null;
            if (scope.kind == .container) return @intCast(index);
        }

        return null;
    }

    fn function_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(node.index() == state.node);
        assert(state.library == .none);

        var step = state.top() orelse return .done;

        state.fork_depth = none;

        if (step.kind == .instance) {
            step = state.second() orelse return .stuck;

            switch (step.kind) {
                .call, .parameter => {
                    state.pop();
                    state.bound = false;
                },
                .type_of => state.pop(),
                .deref, .element, .instance, .member, .ordinal, .payload, .strip, .tag => {},
            }
        }

        switch (step.kind) {
            .deref, .payload => {
                if (state.top_is(.instance)) state.second_drop() else state.pop();
            },
            .type_of => state.pop(),
            .call => return resolver.returned_advance(state, node),
            .parameter => return resolver.parameter_type_advance(state, node),
            .element, .instance, .member, .ordinal, .strip, .tag => return .stuck,
        }

        return .moved;
    }

    fn parameter_type_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(state.top_is(.parameter));
        assert(node.index() == state.node);

        const step = state.top().?;
        const signature = node.as_function().?.prototype() orelse return .stuck;
        const skipped = @intFromBool(state.bound);

        state.pop();
        resolver.entry_push(state, &.{
            .bound = state.bound,
            .call = step.first,
            .function = node.index(),
            .outer = state.scope,
            .site = state.scope,
        });
        state.bound = false;

        const spelled = parameter_type(.{
            .ordinal = step.second + skipped,
            .signature = signature,
        }) orelse return .stuck;

        state.node = spelled.index();
        return .moved;
    }

    fn returned_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(state.top_is(.call));
        assert(node.index() == state.node);

        const step = state.top().?;
        const function = node.as_function().?;

        state.pop();

        if (step.first != node.index()) {
            resolver.entry_push(state, &.{
                .bound = state.bound,
                .call = step.first,
                .function = node.index(),
                .outer = state.scope,
                .site = step.second,
            });
        }

        state.bound = false;

        const returns = function.returns() orelse return .stuck;
        const spelled = resolver.text(returns.span());
        if (std.mem.eql(u8, spelled, "noreturn")) return .silent;

        if (!std.mem.eql(u8, spelled, "type")) {
            state.held_as(returns.index());
            return .moved;
        }

        if (resolver.recurses(&step, node.index())) return .silent;

        return resolver.returns_fork(state, node);
    }

    fn recurses(resolver: *const Resolver, step: *const Step, function: u32) bool {
        assert(step.kind == .call);
        assert(function < resolver.front.node_count());

        const call = resolver.view(step.first);
        if (function_enclosing(call) != function) return false;
        if (container_enclosing(call) > function) return false;

        var current = step.second;

        for (0..entry_count_max) |_| {
            if (current == none) return false;
            if (resolver.entries[current].function == function) return true;

            current = resolver.entries[current].outer;
        }

        return false;
    }

    fn returns_fork(resolver: *Resolver, state: *State, node: View) Action {
        assert(node.index() == state.node);
        assert(state.library == .none);

        const returns = resolver.front.nodes_of(.@"return");
        const first = std.sort.partitionPoint(u32, returns, node.index(), index_before);
        const stop = std.sort.partitionPoint(u32, returns, resolver.end_of(node), index_before);
        const held = returns[first..stop];
        const work_count = resolver.work_count;
        const settled = state.group != none;

        if (!settled) state.group = node.index();

        for (0..held.len) |position| {
            const value = returned_value(&.{
                .function = node,
                .statement = resolver.view(held[held.len - 1 - position]),
            }) orelse
                continue;
            if (!is_container_spelling(value)) continue;
            if (!settled) state.arm = value.index();
            if (!resolver.fork(state, value.index())) return .stuck;
        }

        for (held) |index| {
            const value = returned_value(&.{
                .function = node,
                .statement = resolver.view(index),
            }) orelse continue;

            if (is_container_spelling(value)) continue;
            if (!settled) state.arm = value.index();
            if (!resolver.fork(state, value.index())) return .stuck;
        }

        if (resolver.work_count == work_count) return .stuck;
        return .silent;
    }

    fn end_of(resolver: *const Resolver, node: View) u32 {
        assert(node.index() < resolver.front.node_count());

        const count = resolver.front.node_count();
        const stop = node.token_end();
        var low = node.index() + 1;
        var high = count;

        for (0..33) |_| {
            if (low >= high) break;

            const middle = low + @divFloor(high - low, 2);

            if (resolver.view(middle).token_start() < stop) low = middle + 1 else high = middle;
        }

        assert(low == high);
        assert(low > node.index());

        return low;
    }

    fn entry_push(resolver: *Resolver, state: *State, entry: *const Entry) void {
        assert(entry.function < resolver.front.node_count());
        assert(entry.call < resolver.front.node_count());

        if (resolver.entry_count == entry_count_max) {
            state.overflowed = true;
            return;
        }

        resolver.entries[resolver.entry_count] = entry.*;
        state.scope = resolver.entry_count;
        resolver.entry_count += 1;
    }

    fn fork(resolver: *Resolver, state: *const State, node: u32) bool {
        assert(node < resolver.front.node_count());
        assert(resolver.work_count > 0);

        if (resolver.work_count == work_count_max) return false;

        const target = &resolver.work[resolver.work_count];

        target.* = state.*;
        target.node = node;
        resolver.work_count += 1;
        return true;
    }

    fn identifier_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(node.kind() == .identifier_node);
        assert(node.index() == state.node);

        const name = node.span();
        const index = resolver.semantic.reference_bound_named(name) orelse {
            const spelled = resolver.text(name);
            if (scan.word_in(&.{ "noreturn", "null", "undefined" }, spelled)) return .silent;
            return .stuck;
        };

        const reference = resolver.semantic.reference_at(index);
        const binding = resolver.semantic.at(reference.resolution.bound);
        const declaring = resolver.view(binding.node);
        const bound: Bound = .{ .kind = binding.kind, .name = binding.name, .node = binding.node };

        switch (binding.kind) {
            .function => {
                state.node = binding.node;
                state.bound = false;
                return .moved;
            },
            .@"const", .variable => return resolver.variable_advance(state, declaring),
            .parameter => return resolver.parameter_advance(state, &bound),
            .capture => return resolver.capture_advance(state, &bound),
            .field, .label => return .stuck,
        }
    }

    fn variable_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(node.index() < resolver.front.node_count());
        assert(state.library == .none);

        const declaration = node.as_declaration() orelse return .stuck;

        if (declaration.type_of()) |spelled| {
            if (!std.mem.eql(u8, resolver.text(spelled.span()), "type")) {
                state.held_as(spelled.index());
                return .moved;
            }
        }

        if (declaration.value()) |value| {
            state.node = value.index();
            return .moved;
        }

        const parent = node.parent() orelse return .stuck;
        if (parent.kind() != .assign_destructure) return .stuck;

        const value = parent.children().last() orelse return .stuck;
        const ordinal = child_ordinal(parent, node.index()) orelse return .stuck;
        if (value.index() == node.index()) return .stuck;

        state.push(.{ .first = ordinal, .kind = .ordinal, .second = 0 });
        state.node = value.index();
        return .moved;
    }

    fn head_mark(resolver: *const Resolver, state: *State, node: View) void {
        assert(node.index() == state.node);
        assert(state.library == .none);

        if (!state.top_is(.instance)) return;

        for (state.steps[0 .. state.step_count - 1]) |*step| {
            const lenient = step.kind == .deref or step.kind == .payload;
            if (!lenient) return;
        }

        const settled = state.head != none and node.kind() == .call;
        if (settled) return;
        if (resolver.head_of(node) == null) return;

        state.head = node.index();
    }

    fn head_of(resolver: *const Resolver, spelled: View) ?Span {
        assert(spelled.index() < resolver.front.node_count());

        var current = spelled;

        for (0..frame_depth_max) |_| {
            switch (current.kind()) {
                .identifier_node => return current.span(),
                .builtin_call => {
                    if (current.index() == spelled.index()) return null;

                    return current.token_at(current.token_start()).span();
                },
                .error_union, .optional_type, .ptr_type => {
                    if (is_sequence(current)) return null;

                    current = current.children().last() orelse return null;
                },
                .call, .field_access, .grouped_expression => {
                    current = current.child_first() orelse return null;
                },
                else => return null,
            }
        }

        return null;
    }

    fn head_settled(resolver: *const Resolver, spelled: View) ?Span {
        assert(spelled.index() < resolver.front.node_count());

        var head = resolver.head_of(spelled) orelse return null;

        for (0..alias_count_max) |_| {
            const index = resolver.semantic.reference_bound_named(head) orelse return head;
            const reference = resolver.semantic.reference_at(index);
            const binding = resolver.semantic.at(reference.resolution.bound);
            const declaration = resolver.view(binding.node).as_declaration() orelse return head;
            const value = declaration.value() orelse return head;

            switch (value.kind()) {
                .field_access, .identifier_node, .optional_type, .ptr_type => {},
                else => return head,
            }

            head = resolver.head_of(value) orelse return head;
        }

        return head;
    }

    fn parameter_advance(resolver: *Resolver, state: *State, bound: *const Bound) Action {
        assert(state.library == .none);
        assert(bound.kind == .parameter);

        const signature = resolver.view(bound.node);
        const position = resolver.token_at(bound.name.offset) orelse return .stuck;
        const slot = parameter_slot(signature, position);
        const spelled = parameter_type(slot);

        if (spelled) |found| {
            if (!std.mem.eql(u8, resolver.text(found.span()), "type")) {
                state.held_as(found.index());
                return .moved;
            }
        }

        const owner = signature.parent() orelse return .stuck;

        if (resolver.argument_of(state, .{
            .function = owner.index(),
            .ordinal = slot.ordinal,
        })) |argument| {
            state.node = argument.node;
            state.scope = argument.site;
            return .moved;
        }

        const typed = spelled orelse {
            if (slot.ordinal > 0) return .stuck;
            if (!std.mem.eql(u8, resolver.text(bound.name), "self")) return .stuck;

            state.push(.{ .first = 0, .kind = .instance, .second = 0 });
            state.node = container_enclosing(owner);
            return .moved;
        };

        state.held_as(typed.index());
        return .moved;
    }

    fn argument_of(
        resolver: *const Resolver,
        state: *const State,
        options: struct { function: u32, ordinal: u32 },
    ) ?struct { node: u32, site: u32 } {
        assert(options.function < resolver.front.node_count());
        assert(options.ordinal < none);

        var current = state.scope;

        for (0..entry_count_max) |_| {
            if (current == none) return null;

            const entry = resolver.entries[current];

            if (entry.function == options.function) {
                const skipped = @intFromBool(entry.bound);
                if (options.ordinal < skipped) return null;

                const call = resolver.view(entry.call);
                const argument = call_argument(call, options.ordinal - skipped) orelse return null;
                return .{ .node = argument.index(), .site = entry.site };
            }

            current = entry.outer;
        }

        return null;
    }

    fn token_at(resolver: *const Resolver, offset: u32) ?u32 {
        assert(resolver.front.language == .zig);
        assert(offset < resolver.front.source.len);

        const tokens = resolver.front.tokens();
        const position = stream.index_starting_from(Token, tokens, offset);

        if (position == tokens.len) return null;
        if (tokens[position].offset != offset) return null;
        return position;
    }

    fn capture_advance(resolver: *Resolver, state: *State, bound: *const Bound) Action {
        assert(state.library == .none);
        assert(bound.kind == .capture);

        const node = resolver.view(bound.node);
        const position = resolver.token_at(bound.name.offset) orelse return .stuck;
        const capture = capture_of(node, position) orelse return .stuck;

        switch (node.kind()) {
            .@"if", .@"while" => {
                if (capture.group_start > 0) {
                    const before = capture.group_start - 1;
                    if (node.token_kind(before) == .else_keyword) return .stuck;
                }

                const header = node.child_first() orelse return .stuck;

                state.push(.{ .first = 0, .kind = .payload, .second = 0 });
                state.node = header.index();
                return .moved;
            },
            .@"for" => {
                const input = child_at(node, capture.ordinal) orelse return .stuck;
                if (input.token_start() > position) return .stuck;

                state.push(.{ .first = 0, .kind = .element, .second = 0 });
                state.node = input.index();
                return .moved;
            },
            .switch_case => {
                if (capture.ordinal > 0) return .stuck;
                return prong_advance(state, node);
            },
            else => return .stuck,
        }
    }

    fn tag_advance(resolver: *Resolver, state: *State, container: View) Action {
        assert(container.index() == state.node);
        assert(state.top_is(.instance));
        assert(state.second().?.kind == .tag);

        const prong = resolver.view(state.second().?.first);
        const keyword = resolver.keyword_of(container) orelse return .stuck;

        if (keyword == .enum_keyword) {
            state.second_drop();
            return .moved;
        }

        const arrow = prong.token_first(.arrow).?;
        const inlined = prong.token_first(.inline_keyword) != null;
        const tag = &state.steps[state.step_count - 2];
        var items = prong.children();
        var named = false;

        for (0..child_count_max) |_| {
            const item = items.next() orelse break;
            if (item.token_start() > arrow) break;

            const name = tag_of(item) orelse return .stuck;

            if (named) {
                var other = state.*;

                state.forks_types = true;
                other.forks_types = true;
                other.steps[other.step_count - 2] = .member_of(name);
                if (!resolver.fork(&other, other.node)) return .stuck;
            } else {
                tag.* = .member_of(name);
                named = true;
            }

            if (!inlined) break;
        }

        return if (named) .moved else .stuck;
    }

    fn access_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(node.kind() == .field_access);
        assert(node.index() == state.node);

        if (state.top_is(.call)) {
            const library = resolver.library_of(node);
            if (library != .none) return resolver.library_enter(state, library);
        }

        const position = node.positions_of(.identifier).last() orelse return .stuck;
        const base = node.child_first() orelse return .stuck;

        state.push_member(node.token_at(position).span());
        state.node = base.index();
        return .moved;
    }

    fn index_advance(resolver: *const Resolver, state: *State, node: View) Action {
        assert(node.kind() == .array_access);
        assert(node.index() == state.node);

        const base = node.child_first() orelse return .stuck;
        const index = node.children().last() orelse return .stuck;

        const ordinal = if (index.kind() == .number_literal)
            tuple_ordinal(resolver.text(index.span()))
        else
            null;

        state.push(if (ordinal) |position|
            .{ .first = position, .kind = .ordinal, .second = 0 }
        else
            .{ .first = 0, .kind = .element, .second = 0 });

        state.node = base.index();
        return .moved;
    }

    fn call_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(node.kind() == .call);
        assert(node.index() == state.node);

        const callee = node.child_first() orelse return .stuck;

        resolver.allocated_spare(state, .{ .callee = callee, .call = node });
        state.push(.{ .first = node.index(), .kind = .call, .second = state.scope });

        if (callee.kind() == .identifier_node) {
            const library = resolver.library_of(callee);
            if (library != .none) return resolver.library_enter(state, library);
        }

        state.node = callee.index();
        return .moved;
    }

    fn allocated_spare(
        resolver: *Resolver,
        state: *State,
        pair: struct { call: View, callee: View },
    ) void {
        assert(state.library == .none);
        assert(pair.callee.index() > pair.call.index());

        if (pair.callee.kind() != .field_access) return;
        if (resolver.spare_count == spare_count_max) return;

        const position = pair.callee.positions_of(.identifier).last() orelse return;
        const name = resolver.text(pair.callee.token_at(position).span());
        const created = std.mem.eql(u8, name, "create");
        const sliced = scan.word_in(&.{ "alloc", "dupe", "dupeZ" }, name);
        const allocates = created or sliced;
        if (!allocates) return;

        const argument_count = pair.call.children().count() - 1;
        const wanted: u32 = if (created) 1 else 2;
        if (argument_count != wanted) return;

        const argument = call_argument(pair.call, 0) orelse return;
        if (!is_type_spelling(argument)) return;

        const spare = &resolver.spares[resolver.spare_count];

        spare.* = state.*;

        if (created) {
            spare.held_as(argument.index());
        } else {
            spare.library = .slice;
            spare.element = argument.index();
        }

        state.spare = resolver.spare_count;
        resolver.spare_count += 1;
    }

    fn builtin_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(node.kind() == .builtin_call);
        assert(node.index() == state.node);

        const name = resolver.text(node.token_at(node.token_start()).span());
        const builtin = std.meta.stringToEnum(Builtin, name) orelse return .stuck;

        switch (builtin) {
            .@"@This" => state.node = container_enclosing(node),
            .@"@panic", .@"@compileError", .@"@trap" => return .silent,
            .@"@as", .@"@unionInit" => {
                const spelled = child_at(node, 0) orelse return .stuck;

                state.held_as(spelled.index());
            },
            .@"@TypeOf" => {
                const value = child_at(node, 0) orelse return .stuck;

                state.push(.{ .first = 0, .kind = .type_of, .second = 0 });
                state.node = value.index();
            },
            .@"@addrSpaceCast", .@"@alignCast", .@"@constCast", .@"@volatileCast" => {
                const value = child_at(node, 0) orelse return .stuck;

                state.node = value.index();
            },
            .@"@call" => {
                const callee = child_at(node, 1) orelse return .stuck;

                state.push(.{ .first = node.index(), .kind = .call, .second = state.scope });
                state.node = callee.index();
            },
            .@"@field" => {
                const value = child_at(node, 0) orelse return .stuck;
                const named = child_at(node, 1) orelse return .stuck;
                if (named.kind() != .string_literal) return .stuck;

                const quoted = named.span();
                if (quoted.length <= 2) return .stuck;

                state.push_member(.{ .length = quoted.length - 2, .offset = quoted.offset + 1 });
                state.node = value.index();
            },
        }

        return .moved;
    }

    fn fields_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(node.kind() == .array_init_dot or node.kind() == .struct_init_dot);
        assert(node.index() == state.node);

        const step = state.top() orelse return .stuck;

        switch (step.kind) {
            .deref, .payload => {
                state.pop();
                return .moved;
            },
            .member => {
                const name = resolver.text(step.name());

                const value = if (node.kind() == .struct_init_dot)
                    resolver.init_value(node, name)
                else if (tuple_ordinal(name)) |ordinal|
                    child_at(node, ordinal)
                else
                    null;

                state.node = (value orelse return .stuck).index();
                state.pop();
                return .moved;
            },
            .element, .ordinal => {
                if (node.kind() != .array_init_dot) return .stuck;

                const ordinal = if (step.kind == .ordinal) step.first else 0;
                const value = child_at(node, ordinal) orelse return .stuck;

                state.node = value.index();
                state.pop();
                return .moved;
            },
            .call, .instance, .parameter, .strip, .tag, .type_of => return .stuck,
        }
    }

    fn init_value(resolver: *const Resolver, node: View, name: []const u8) ?View {
        assert(node.kind() == .struct_init_dot);
        assert(name.len > 0);

        var values = node.children();

        for (0..child_count_max) |_| {
            const value = values.next() orelse return null;
            const spelled = init_name_before(value) orelse continue;

            const same = Semantic.names_equal(&.{
                .left = resolver.text(spelled),
                .right = name,
            });

            if (same) return value;
        }

        return null;
    }

    fn literal_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(node.kind() == .enum_literal);
        assert(node.index() == state.node);

        const position = node.positions_of(.identifier).last() orelse return .stuck;

        state.push_member(node.token_at(position).span());
        state.push(.{ .first = 0, .kind = .strip, .second = 0 });

        const parent = node.parent() orelse return .stuck;
        const called = parent.kind() == .call and parent.child_first().?.index() == node.index();

        return resolver.context_advance(state, if (called) parent else node);
    }

    fn context_advance(resolver: *Resolver, state: *State, start: View) Action {
        assert(start.index() < resolver.front.node_count());
        assert(state.top_is(.strip));

        var current = start;

        for (0..frame_depth_max) |_| {
            const parent = current.parent() orelse return .stuck;

            switch (parent.kind()) {
                .array_init_dot, .struct_init_dot => {
                    if (!context_push(state, .{ .current = current, .parent = parent })) {
                        return .stuck;
                    }

                    current = parent;
                },
                .@"break" => current = resolver.view(
                    resolver.break_target(parent) orelse return .stuck,
                ),
                .address_of, .@"comptime", .grouped_expression, .@"nosuspend" => current = parent,
                .@"catch", .@"orelse", .@"try" => current = parent,
                .@"for", .@"if", .@"switch", .@"while" => {
                    if (parent.child_first().?.index() == current.index()) return .stuck;

                    current = parent;
                },
                .switch_case => {
                    const arrow = parent.token_first(.arrow) orelse return .stuck;
                    if (current.token_start() < arrow) return .stuck;

                    current = parent;
                },
                else => return resolver.context_source(state, .{
                    .current = current,
                    .parent = parent,
                }),
            }
        }

        return .stuck;
    }

    fn context_source(resolver: *Resolver, state: *State, pair: Pair) Action {
        assert(pair.current.index() > pair.parent.index());
        assert(state.library == .none);

        const parent = pair.parent;

        switch (parent.kind()) {
            .container_field, .var_decl => {
                const spelled = if (parent.as_field()) |field|
                    field.type_of()
                else
                    parent.as_declaration().?.type_of();

                const found = spelled orelse return .stuck;
                if (found.index() == pair.current.index()) return .stuck;

                state.node = found.index();
            },
            .assign => {
                const target = parent.child_first() orelse return .stuck;
                if (target.index() == pair.current.index()) return .stuck;

                state.push(.{ .first = 0, .kind = .type_of, .second = 0 });
                state.node = target.index();
            },
            .@"return" => {
                const owner = resolver.view(function_enclosing(parent) orelse return .stuck);
                const returns = owner.as_function().?.returns() orelse return .stuck;

                state.node = returns.index();
            },
            .array_init, .struct_init => {
                const spelled = parent.child_first() orelse return .stuck;
                if (spelled.index() == pair.current.index()) return .stuck;
                if (!context_push(state, pair)) return .stuck;

                state.node = spelled.index();
            },
            .call => {
                const callee = parent.child_first() orelse return .stuck;
                if (callee.index() == pair.current.index()) return .stuck;

                const ordinal = child_ordinal(parent, pair.current.index()) orelse return .stuck;

                assert(ordinal > 0);

                state.push(.{
                    .first = parent.index(),
                    .kind = .parameter,
                    .second = ordinal - 1,
                });
                state.node = callee.index();
            },
            .builtin_call => {
                const name = resolver.text(parent.token_at(parent.token_start()).span());
                if (!std.mem.eql(u8, name, "@as")) return .stuck;

                const spelled = parent.child_first() orelse return .stuck;
                if (spelled.index() == pair.current.index()) return .stuck;

                state.node = spelled.index();
            },
            else => return .stuck,
        }

        return .moved;
    }

    fn branch_advance(resolver: *Resolver, state: *State, node: View) Action {
        assert(node.index() == state.node);
        assert(state.library == .none);

        const work_count_before = resolver.work_count;
        var plain = state.*;

        plain.fork_depth = plain.step_count;

        const complete = switch (node.kind()) {
            .@"catch", .@"orelse" => blk: {
                var held = plain;
                const fallback = node.children().last() orelse return .stuck;
                const value = node.child_first() orelse return .stuck;

                held.push(.{ .first = 0, .kind = .payload, .second = 0 });
                break :blk resolver.fork(&held, value.index()) and
                    resolver.fork_value(&plain, fallback);
            },
            .@"if" => blk: {
                const statement = node.as_statement().?;
                const body = statement.body() orelse return .stuck;
                const otherwise = statement.else_branch() orelse return .stuck;

                break :blk resolver.fork_value(&plain, body) and
                    resolver.fork_value(&plain, otherwise);
            },
            .@"switch" => resolver.prongs_fork(&plain, node) and
                resolver.breaks_fork(&plain, node),
            .@"for", .@"while" => blk: {
                const otherwise = node.as_statement().?.else_branch() orelse return .stuck;

                break :blk resolver.fork_value(&plain, otherwise) and
                    resolver.breaks_fork(&plain, node);
            },
            .block => node.token_first(.colon) != null and resolver.breaks_fork(&plain, node),
            else => unreachable,
        };

        if (!complete) return .stuck;
        if (resolver.work_count == work_count_before) return .stuck;
        return .silent;
    }

    fn fork_value(resolver: *Resolver, state: *const State, value: View) bool {
        assert(value.index() < resolver.front.node_count());
        assert(state.library == .none);

        if (is_silent(value)) return true;
        return resolver.fork(state, value.index());
    }

    fn prongs_fork(resolver: *Resolver, state: *const State, node: View) bool {
        assert(state.library == .none);
        assert(node.kind() == .@"switch");

        var prongs = node.children();

        for (0..child_count_max) |_| {
            const prong = prongs.next() orelse break;
            if (prong.kind() != .switch_case) continue;

            const arrow = prong.token_first(.arrow) orelse return false;
            const target = prong.children().last() orelse return false;
            if (target.token_start() < arrow) return false;
            if (!resolver.fork_value(state, target)) return false;
        }

        return true;
    }

    fn breaks_fork(resolver: *Resolver, state: *const State, node: View) bool {
        assert(state.library == .none);
        assert(node.index() < resolver.front.node_count());

        const looped = node.kind() == .@"for" or node.kind() == .@"while";
        const labelled = looped or node.token_kind(node.token_start()) == .identifier;
        if (!labelled) return true;

        const stop = node.token_end();
        const first = node.index() + 1;

        for (first..@min(resolver.front.node_count(), first + scan_count_max)) |index| {
            const held = resolver.view(@intCast(index));
            if (held.token_start() >= stop) return true;
            if (held.kind() != .@"break") continue;
            if (resolver.break_target(held) != node.index()) continue;

            const value = held.child_first() orelse continue;
            if (!resolver.fork_value(state, value)) return false;
        }

        return first + scan_count_max >= resolver.front.node_count();
    }

    fn break_target(resolver: *const Resolver, node: View) ?u32 {
        assert(resolver.semantic.scope_count() > 0);
        assert(node.kind() == .@"break");

        if (node.token_first(.colon)) |colon| {
            if (colon + 1 >= node.token_end()) return null;

            const label = node.token_at(colon + 1).span();
            const index = resolver.semantic.reference_bound_named(label) orelse return null;
            const reference = resolver.semantic.reference_at(index);
            return resolver.semantic.at(reference.resolution.bound).node;
        }

        var current = node.parent();

        for (0..frame_depth_max) |_| {
            const held = current orelse return null;

            switch (held.kind()) {
                .fn_decl => return null,
                .@"for", .@"while" => return held.index(),
                else => current = held.parent(),
            }
        }

        return null;
    }

    fn library_of(resolver: *const Resolver, callee: View) Library {
        assert(callee.kind() == .field_access or callee.kind() == .identifier_node);

        const last = callee.positions_of(.identifier).last() orelse return .none;
        const name = resolver.text(callee.token_at(last).span());
        const listed = scan.word_in(&list_names, name) or resolver.names_array_list(callee);
        const mapped = scan.word_in(&map_names, name) or scan.word_in(&map_string_names, name);

        const library: Library = if (listed)
            .list
        else if (mapped)
            .map
        else if (std.mem.eql(u8, name, "SegmentedList"))
            .segmented_list
        else
            .none;

        if (library == .none) return .none;
        if (resolver.is_declared_here(callee)) return .none;
        return library;
    }

    fn names_array_list(resolver: *const Resolver, callee: View) bool {
        assert(callee.index() < resolver.front.node_count());

        const position = callee.positions_of(.identifier).last() orelse return false;
        const name = resolver.text(callee.token_at(position).span());
        if (!scan.word_in(&.{ "Managed", "Unmanaged" }, name)) return false;

        const base = callee.child_first() orelse return false;
        const last = base.positions_of(.identifier).last() orelse return false;

        return std.mem.eql(u8, resolver.text(base.token_at(last).span()), "array_list");
    }

    fn is_declared_here(resolver: *const Resolver, callee: View) bool {
        assert(resolver.semantic.scope_count() > 0);
        assert(callee.index() < resolver.front.node_count());

        var head = callee;

        for (0..frame_depth_max) |_| {
            if (head.kind() != .field_access) break;

            head = head.child_first() orelse return false;
        }

        if (head.kind() != .identifier_node) return false;

        const index = resolver.semantic.reference_bound_named(head.span()) orelse return false;
        const reference = resolver.semantic.reference_at(index);
        const binding = resolver.semantic.at(reference.resolution.bound);
        if (binding.kind == .function) return true;

        const declaration = resolver.view(binding.node).as_declaration() orelse return false;
        const value = declaration.value() orelse return false;
        return value.as_container() != null;
    }

    fn library_enter(resolver: *Resolver, state: *State, library: Library) Action {
        assert(state.top_is(.call));
        assert(library != .none);

        const step = state.top().?;
        const call = resolver.view(step.first);
        const callee = resolver.view(state.node);
        const named = if (callee.kind() == .call) callee.child_first().? else callee;
        const last = named.positions_of(.identifier).last() orelse return .stuck;
        const keyed = scan.word_in(&map_names, resolver.text(named.token_at(last).span()));
        const first = call_argument(call, 0) orelse return .stuck;

        state.pop();
        state.head = none;
        state.library = library;
        state.scope = step.second;
        state.key = if (keyed) first.index() else none;

        const value = if (keyed) call_argument(call, 1) orelse return .stuck else first;

        state.element = value.index();

        return .moved;
    }

    fn library_advance(resolver: *Resolver, state: *State) Action {
        assert(state.library != .none);
        assert(state.element != none);

        const step = state.top() orelse return .stuck;

        if (step.kind != .member) {
            switch (step.kind) {
                .element, .ordinal => {
                    if (state.library != .slice) return .stuck;
                    return library_leave(state, state.element);
                },
                .call, .parameter => return .stuck,
                .deref, .instance, .member, .payload, .strip, .tag, .type_of => {},
            }

            state.pop();
            return .moved;
        }

        const name = resolver.text(step.name());

        state.pop();

        const called = state.top_is(.call);
        if (called) state.pop();

        return switch (state.library) {
            .list => list_member(state, name, called),
            .map => map_member(state, name, called),
            .segmented_list => segmented_member(state, name, called),
            .entry => entry_member(state, name, called),
            .slice => slice_member(state, name, called),
            .entry_iterator, .key_iterator, .value_iterator => iterator_member(state, name, called),
            .none => unreachable,
        };
    }
};

const Pair = struct {
    current: View,
    parent: View,
};

const advance_count_max: u32 = 1 << 10;
const alias_count_max: u32 = 16;
const entry_count_max: u32 = 32;
const none: u32 = std.math.maxInt(u32);
const scan_count_max: u32 = 1 << 14;
const spare_count_max: u32 = 4;
const step_count_max: u32 = 64;
const work_count_max: u32 = 32;

const list_names = [_][]const u8{
    "ArrayList",
    "ArrayListAligned",
    "ArrayListAlignedUnmanaged",
    "ArrayListUnmanaged",
    "BoundedArray",
    "BoundedArrayAligned",
    "MultiArrayList",
};

const list_element_calls = [_][]const u8{
    "get",
    "getLast",
    "getLastOrNull",
    "last",
    "orderedRemove",
    "pop",
    "swapRemove",
};

const map_calls = std.StaticStringMap(Library).initComptime(.{
    .{ "fetchRemove", .entry },
    .{ "getOrPut", .entry },
    .{ "getOrPutAssumeCapacity", .entry },
    .{ "iterator", .entry_iterator },
    .{ "keyIterator", .key_iterator },
    .{ "valueIterator", .value_iterator },
    .{ "values", .slice },
});

const map_names = [_][]const u8{
    "ArrayHashMap",
    "ArrayHashMapUnmanaged",
    "AutoArrayHashMap",
    "AutoArrayHashMapUnmanaged",
    "AutoHashMap",
    "AutoHashMapUnmanaged",
    "EnumMap",
    "HashMap",
    "HashMapUnmanaged",
};

const map_string_names = [_][]const u8{
    "StringArrayHashMap",
    "StringArrayHashMapUnmanaged",
    "StringHashMap",
    "StringHashMapUnmanaged",
};

pub fn container_of(front: *const Front, expression: View) Found {
    assert(front.language == .zig);
    assert(expression.index() < front.node_count());

    var resolver: Resolver = undefined;

    resolver.init(front);

    const target = resolver.run(&.at(expression.index()));

    if (target.node) |node| {
        const kind = resolver.view(node).kind();
        const held = kind == .container_decl or kind == .root or kind == .tagged_union;

        return .{ .head = null, .node = if (held) node else null };
    }

    if (target.head == none) return .{ .head = null, .node = null };
    return .{ .head = resolver.head_settled(resolver.view(target.head)), .node = null };
}

pub fn container_returned_by(front: *const Front, function: View) ?u32 {
    assert(front.language == .zig);
    assert(function.index() < front.node_count());

    var resolver: Resolver = undefined;
    var state: State = .at(function.index());

    resolver.init(front);
    state.push(.{ .first = function.index(), .kind = .call, .second = none });

    const node = resolver.run(&state).node orelse return null;

    if (resolver.view(node).as_container() == null) return null;
    return node;
}

pub fn function_of(front: *const Front, call: View) ?u32 {
    assert(front.language == .zig);
    assert(call.index() < front.node_count());

    const callee = callee_of(front, call) orelse return null;
    var resolver: Resolver = undefined;

    resolver.init(front);

    const node = resolver.run(&.at(callee.index())).node orelse return null;

    return switch (resolver.view(node).kind()) {
        .fn_decl, .fn_proto => node,
        else => null,
    };
}

fn callee_of(front: *const Front, call: View) ?View {
    assert(front.language == .zig);
    assert(call.index() < front.node_count());

    if (call.kind() == .call) return call.child_first();
    if (call.kind() != .builtin_call) return null;

    const name = call.token_at(call.token_start()).text(front.source);

    if (!std.mem.eql(u8, name, "@call")) return null;
    return child_at(call, 1);
}

fn call_argument(call: View, ordinal: u32) ?View {
    assert(call.kind() == .builtin_call or call.kind() == .call);
    assert(ordinal < none);

    if (call.kind() == .call) return child_at(call, ordinal + 1);

    const arguments = child_at(call, 2) orelse return null;

    if (arguments.kind() != .array_init_dot) return null;
    return child_at(arguments, ordinal);
}

fn capture_of(node: View, position: u32) ?Capture {
    assert(position >= node.token_start());
    assert(position < node.token_end());

    var pipes = node.positions_of(.pipe);
    var open: ?u32 = null;

    for (0..position) |_| {
        const pipe = pipes.next() orelse return null;

        if (pipe > position) break;

        open = if (open == null) pipe else null;
    }

    const start = open orelse return null;
    var ordinal: u32 = 0;

    for (start..position) |index| {
        if (node.token_kind(@intCast(index)) == .comma) ordinal += 1;
    }

    return .{ .group_start = start, .ordinal = ordinal };
}

fn child_at(node: View, ordinal: u32) ?View {
    assert(node.token_start() < node.token_end());
    assert(ordinal < none);

    var children = node.children();

    for (0..@as(u64, ordinal) + 1) |index| {
        const child = children.next() orelse return null;

        if (index == ordinal) return child;
    }

    unreachable;
}

fn child_ordinal(node: View, child: u32) ?u32 {
    assert(child < none);
    assert(child > node.index());

    var children = node.children();

    for (0..child_count_max) |index| {
        const held = children.next() orelse return null;

        if (held.index() == child) return @intCast(index);
    }

    return null;
}

fn constructor_advance(state: *State, node: View) Action {
    assert(node.index() == state.node);
    assert(state.library == .none);

    const step = state.top() orelse return .stuck;
    const child = node.children().last() orelse return .stuck;

    if (step.kind == .strip) {
        if (is_sequence(node)) return .stuck;

        state.node = child.index();
        return .moved;
    }

    if (step.kind != .instance) return .stuck;

    const next = state.second() orelse {
        if (is_sequence(node)) return .stuck;

        state.node = child.index();
        return .moved;
    };

    switch (next.kind) {
        .type_of => {
            state.pop();
            state.pop();
        },
        .deref => {
            if (node.kind() == .ptr_type) state.node = child.index();

            state.second_drop();
        },
        .payload => {
            const pays = node.kind() == .error_union or node.kind() == .optional_type;
            if (pays) state.node = child.index();

            state.second_drop();
        },
        .element, .ordinal => {
            if (is_sequence(node)) state.second_drop();

            state.node = child.index();
        },
        .call, .member, .parameter, .tag => {
            if (is_sequence(node)) return .stuck;

            state.node = child.index();
        },
        .instance, .strip => return .stuck,
    }

    return .moved;
}

fn container_enclosing(node: View) u32 {
    assert(node.index() > 0);
    assert(node.token_start() < node.token_end());

    var current = node;

    for (0..frame_depth_max) |_| {
        current = current.parent() orelse break;

        if (current.as_container() != null) return current.index();
    }

    return 0;
}

fn context_push(state: *State, pair: Pair) bool {
    assert(pair.current.index() > pair.parent.index());

    state.push(.{ .first = 0, .kind = .type_of, .second = 0 });

    switch (pair.parent.kind()) {
        .struct_init, .struct_init_dot => {
            state.push_member(init_name_before(pair.current) orelse return false);
        },
        .array_init, .array_init_dot => {
            const position = child_ordinal(pair.parent, pair.current.index()) orelse return false;
            const typed = pair.parent.kind() == .array_init;

            if (typed) assert(position > 0);

            const ordinal = if (typed) position - 1 else position;

            state.push(.{ .first = ordinal, .kind = .ordinal, .second = 0 });
        },
        else => unreachable,
    }

    state.push(.{ .first = 0, .kind = .instance, .second = 0 });
    return true;
}

fn function_enclosing(node: View) ?u32 {
    assert(node.index() > 0);
    assert(node.token_start() < node.token_end());

    var current = node;

    for (0..frame_depth_max) |_| {
        current = current.parent() orelse return null;

        if (current.kind() == .fn_decl) return current.index();
        if (current.kind() == .test_decl) return null;
    }

    return null;
}

fn index_before(node: u32, index: u32) bool {
    assert(node < none);
    assert(index < none);

    return index < node;
}

fn init_name_before(value: View) ?Span {
    assert(value.index() > 0);
    assert(value.token_start() < value.token_end());

    const start = value.token_start();
    const parent = value.parent() orelse return null;

    if (start < parent.token_start() + 3) return null;
    if (value.token_kind(start - 1) != .equal) return null;
    if (value.token_kind(start - 2) != .identifier) return null;
    if (value.token_kind(start - 3) != .dot) return null;
    return value.token_at(start - 2).span();
}

fn is_container_spelling(value: View) bool {
    assert(value.index() > 0);
    assert(value.token_start() < value.token_end());

    return switch (value.kind()) {
        .container_decl, .identifier_node, .tagged_union => true,
        else => false,
    };
}

fn is_sequence(node: View) bool {
    assert(node.token_start() < node.token_end());
    assert(node.kind().is_node());

    if (node.kind() == .array_type) return true;
    if (node.kind() != .ptr_type) return false;
    return node.token_kind(node.token_start()) == .bracket_open;
}

fn is_silent(node: View) bool {
    assert(node.index() > 0);
    assert(node.token_start() < node.token_end());

    return switch (node.kind()) {
        .array_init_dot, .@"break", .@"continue", .enum_literal, .@"return" => true,
        .struct_init_dot, .unreachable_literal => true,
        .block => node.token_kind(node.token_start()) != .identifier,
        .call => node.child_first().?.kind() == .enum_literal,
        else => false,
    };
}

fn is_type_spelling(node: View) bool {
    assert(node.token_start() < node.token_end());
    assert(node.kind().is_node());

    return switch (node.kind()) {
        .array_type, .call, .container_decl, .error_union, .field_access => true,
        .identifier_node, .optional_type, .ptr_type, .tagged_union => true,
        .builtin_call => true,
        else => false,
    };
}

fn ordinal_field(state: *State, container: View, ordinal: u32) Action {
    assert(ordinal < none);
    assert(state.top_is(.instance));

    const held = container.as_container() orelse return .stuck;
    var fields = held.fields();

    for (0..@as(u64, ordinal) + 1) |index| {
        const field = fields.next() orelse return .stuck;

        if (index < ordinal) continue;

        const tuple = field.as_field().?;

        if (tuple.name_token()) |position| {
            if (field.token_first(.colon) != null) return .stuck;
            if (position != field.token_start()) return .stuck;
        }

        const spelled = field.child_first() orelse return .stuck;

        state.second_drop();
        state.node = spelled.index();
        return .moved;
    }

    unreachable;
}

fn parameter_slot(signature: View, position: u32) Slot {
    assert(position > signature.token_start());
    assert(position < signature.token_end());

    const open = signature.token_first(.paren_open).?;
    var commas = signature.positions_of(.comma);
    var ordinal: u32 = 0;

    for (0..position) |_| {
        const comma = commas.next() orelse break;

        if (comma > position) break;
        if (comma > open) ordinal += 1;
    }

    return .{ .ordinal = ordinal, .signature = signature };
}

fn parameter_type(slot: Slot) ?View {
    assert(slot.signature.kind() == .fn_proto);

    const signature = slot.signature;
    const close = signature.token_first(.paren_close) orelse return null;
    var start = signature.token_first(.paren_open) orelse return null;
    var commas = signature.positions_of(.comma);

    assert(start < close);

    for (0..slot.ordinal) |_| {
        start = commas.next() orelse return null;

        if (start > close) return null;
    }

    const next = commas.next() orelse close;
    const stop = @min(next, close);
    var children = signature.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;

        if (child.token_start() <= start) continue;
        if (child.token_start() >= stop) return null;
        return child;
    }

    return null;
}

fn prong_advance(state: *State, prong: View) Action {
    assert(prong.kind() == .switch_case);
    assert(state.library == .none);

    const switched = prong.parent() orelse return .stuck;
    const operand = switched.child_first() orelse return .stuck;
    const item = prong.child_first() orelse return .stuck;
    const arrow = prong.token_first(.arrow) orelse return .stuck;
    const listed = item.token_start() < arrow;

    const narrowed = if (listed)
        tag_of(item) != null
    else
        prong.token_first(.inline_keyword) != null;

    if (listed) {
        if (item.kind() == .error_value) return .stuck;
    }

    if (narrowed) state.push(.{ .first = prong.index(), .kind = .tag, .second = 0 });

    state.node = operand.index();
    return .moved;
}

fn returned_value(options: *const struct { function: View, statement: View }) ?View {
    assert(options.statement.kind() == .@"return");
    assert(options.statement.index() > options.function.index());

    if (function_enclosing(options.statement) != options.function.index()) return null;
    return options.statement.child_first();
}

fn scope_before(node: u32, scope: Semantic.Scope) bool {
    assert(scope.node < none);
    assert(node < none);

    return scope.node < node;
}

fn tag_of(item: View) ?Span {
    assert(item.index() > 0);
    assert(item.token_start() < item.token_end());

    const tagged = item.kind() == .enum_literal or item.kind() == .field_access;

    if (!tagged) return null;

    const position = item.positions_of(.identifier).last() orelse return null;

    return item.token_at(position).span();
}

fn tuple_ordinal(name: []const u8) ?u32 {
    assert(name.len > 0);

    const digits = if (is_zig_quoted(name)) name[2 .. name.len - 1] else name;

    for (digits) |byte| {
        if (!std.ascii.isDigit(byte)) return null;
    }

    return std.fmt.parseUnsigned(u32, digits, 10) catch |failure| switch (failure) {
        error.InvalidCharacter, error.Overflow => null,
    };
}

fn value_advance(state: *State, node: View) Action {
    assert(node.index() == state.node);
    assert(state.library == .none);

    const child = node.child_first() orelse return .stuck;

    state.node = child.index();
    return .moved;
}

fn value_step(state: *State, node: View, kind: StepKind) Action {
    assert(node.index() == state.node);
    assert(state.library == .none);

    const child = node.child_first() orelse return .stuck;

    if (kind == .instance) {
        state.held_as(child.index());
        return .moved;
    }

    state.push(.{ .first = 0, .kind = kind, .second = 0 });
    state.node = child.index();
    return .moved;
}

fn entry_member(state: *State, name: []const u8, called: bool) Action {
    assert(state.library == .entry);
    assert(name.len > 0);

    if (called) return .stuck;
    if (scan.word_in(&.{ "value", "value_ptr" }, name)) return library_leave(state, state.element);
    if (state.key == none) return .stuck;
    if (scan.word_in(&.{ "key", "key_ptr" }, name)) return library_leave(state, state.key);
    return .stuck;
}

fn iterator_member(state: *State, name: []const u8, called: bool) Action {
    assert(name.len > 0);
    assert(state.library != .none);

    if (!called) return .stuck;
    if (!std.mem.eql(u8, name, "next")) return .stuck;

    switch (state.library) {
        .entry_iterator => {
            state.library = .entry;
            return .moved;
        },
        .key_iterator => {
            if (state.key == none) return .stuck;
            return library_leave(state, state.key);
        },
        .value_iterator => return library_leave(state, state.element),
        .entry, .list, .map, .none, .segmented_list, .slice => unreachable,
    }
}

fn library_leave(state: *State, node: u32) Action {
    assert(node != none);
    assert(state.library != .none);

    if (state.library == .slice) {
        const sequenced = state.top_is(.element) or state.top_is(.ordinal);

        assert(sequenced);

        state.pop();
    }

    state.library = .none;
    state.element = none;
    state.key = none;
    state.held_as(node);
    return .moved;
}

fn list_member(state: *State, name: []const u8, called: bool) Action {
    assert(state.library == .list);
    assert(name.len > 0);

    if (!called) {
        if (std.mem.eql(u8, name, "empty")) return .moved;
        if (!std.mem.eql(u8, name, "items")) return .stuck;

        state.library = .slice;
        return .moved;
    }

    if (scan.word_in(&.{ "constSlice", "items", "slice" }, name)) {
        state.library = .slice;
        return .moved;
    }

    if (scan.word_in(&.{ "init", "initCapacity" }, name)) return .moved;
    if (scan.word_in(&list_element_calls, name)) return library_leave(state, state.element);
    return .stuck;
}

fn map_member(state: *State, name: []const u8, called: bool) Action {
    assert(state.library == .map);
    assert(name.len > 0);

    if (!called) return if (std.mem.eql(u8, name, "empty")) .moved else .stuck;
    if (scan.word_in(&.{ "init", "initContext" }, name)) return .moved;
    if (scan.word_in(&.{ "get", "getPtr" }, name)) return library_leave(state, state.element);

    state.library = map_calls.get(name) orelse return .stuck;
    return .moved;
}

fn slice_member(state: *const State, name: []const u8, called: bool) Action {
    assert(state.library == .slice);
    assert(name.len > 0);

    if (called) return .stuck;
    return if (std.mem.eql(u8, name, "ptr")) .moved else .stuck;
}

fn segmented_member(state: *State, name: []const u8, called: bool) Action {
    assert(state.library == .segmented_list);
    assert(name.len > 0);

    if (!called) return .stuck;
    if (scan.word_in(&.{ "at", "pop" }, name)) return library_leave(state, state.element);
    if (!std.mem.eql(u8, name, "iterator")) return .stuck;

    state.library = .value_iterator;
    return .moved;
}

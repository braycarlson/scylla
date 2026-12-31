const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Binding = @import("binding.zig").Bindings.Binding;
const Brackets = @import("brackets.zig").Brackets;
const Call = @import("view.zig").View.Call;
const ClassHierarchy = @import("calls/class_hierarchy.zig").ClassHierarchy;
const Enclosures = @import("calls/enclosures.zig");
const Front = @import("front.zig").Front;
const FrontCapacity = @import("front.zig").Front.Capacity;
const FunctionView = @import("view.zig").View.Function;
const Language = @import("language.zig").Language;
const Members = @import("calls/members.zig").Members;
const Reference = @import("binding.zig").Bindings.Reference;
const RustKind = @import("rust.zig").Kind;
const Scratch = @import("front.zig").Front.Scratch;
const Span = @import("../stdx.zig").bounded.Span;
const Spines = @import("calls/spines.zig");
const Token = @import("token.zig");
const Trail = @import("calls/trail.zig");
const View = @import("view.zig").View;
const child_count_max = @import("view.zig").child_count_max;
const frame_depth_max = @import("tree.zig").frame_depth_max;
const front_module = @import("front.zig");
const go = @import("calls/go.zig");
const go_receiver = @import("calls/go_receiver.zig");
const graph = @import("../stdx.zig").graph;
const group_close_of = front_module.group_close_of;
const is_single_dot = front_module.is_single_dot;
const is_zig_quoted = front_module.is_zig_quoted;
const javascript = @import("calls/javascript.zig");
const name_order = front_module.name_order;
const names_equal = front_module.names_equal;
const odin = @import("calls/odin.zig");
const python = @import("python.zig");
const python_find_subscript_open = front_module.python_find_subscript_open;
const python_last_segment_of = front_module.python_last_segment_of;
const python_scope_of = front_module.python_scope_of;
const python_span_trim = front_module.python_span_trim;
const python_split_top = front_module.python_split_top;
const python_strip_parens = front_module.python_strip_parens;
const python_strip_quotes = front_module.python_strip_quotes;
const python_union_sole = front_module.python_union_sole;
const reference_count_max = @import("binding.zig").reference_count_max;
const rust = @import("calls/rust.zig");
const rust_closure = @import("calls/rust_closure.zig");
const rust_expansion = @import("calls/rust_expansion.zig");
const rust_infer = @import("calls/rust_infer.zig");
const rust_pattern = @import("calls/rust_pattern.zig");
const rust_wrapper = @import("calls/rust_wrapper.zig");
const scan = @import("../text.zig").scan;
const TextPair = front_module.TextPair;
const TokenRange = front_module.TokenRange;
const ViewPair = front_module.ViewPair;
const sort = @import("../stdx.zig").sort;
const stream = @import("stream.zig");
const types_named = @import("calls/type_names.zig").types_named;
const zig = @import("calls/zig.zig");
pub const MemberChains = @import("calls/member_chains.zig").MemberChains;
pub const NamespacePaths = @import("calls/namespace_paths.zig").NamespacePaths;
pub const TypeNames = @import("calls/type_names.zig").TypeNames;

pub const Calls = struct {
    aliases: ArrayType(Alias),
    class_aliases: ArrayType(ClassAlias),
    classes: ClassHierarchy,
    concretes: ArrayType(javascript.Concrete),
    edges: ArrayType(Edge),
    enclosures: Enclosures,
    fields: ArrayType(Field),
    file_alias: ?Span,
    front: ?*const Front,
    front_builds: u32,
    marks: ArrayType(bool),
    members_alias: Members,
    members_field: Members,
    members_function: Members,
    members_promoted: Members,
    names: ArrayType(u32),
    narrowings: ArrayType(javascript.Narrowing),
    nodes: ArrayType(u32),
    primaries: ArrayType(javascript.Primary),
    results: *go.Results,
    rows: ArrayType(Function),
    rust: rust.Index,
    scratch: graph.Scratch,
    source: []const u8,
    spines: *Spines,
    subjects: ArrayType(Span),
    trail: *Trail,
    truncated: Truncation,

    const Alias = struct {
        name: Span,
        target: Span,
    };

    pub const Capacity = struct {
        edge_count_max: u32,
        function_count_max: u32,
        node_count_max: u32,
    };

    pub const method_targets_max: u32 = javascript.targets_max;

    pub const MethodQuery = struct {
        held: []const u8,
        name: []const u8,
    };

    pub const Methods = struct {
        calls: *const Calls,
        name: []const u8,
        owner: Owner,
        rows: Members.Rows,

        pub const Owner = union(enum) {
            container: u32,
            name: []const u8,
        };

        pub fn next(methods: *Methods) ?u32 {
            const rows = methods.calls.rows.const_slice();

            assert(methods.name.len > 0);

            for (0..rows.len + 1) |_| {
                const row = methods.rows.next() orelse return null;
                if (methods.holds(&rows[row])) return row;
            }

            return null;
        }

        fn holds(methods: *const Methods, function: *const Function) bool {
            const source = methods.calls.source;

            const pair: TextPair = .{
                .first = function.name.text(source),
                .second = methods.name,
            };

            assert(!function.overload);
            if (!names_equal(methods.calls.language_of(), &pair)) return false;

            switch (methods.owner) {
                .container => |node| return function.container_node == node,
                .name => |name| {
                    const container = function.container orelse return false;
                    return std.mem.eql(u8, container.text(source), name);
                },
            }
        }
    };

    pub const ReceiverQuery = struct {
        node: View,
        receiver: View,
    };

    pub const Edge = struct {
        call: Span,
        source: u32,
        target: u32,
    };

    const Field = struct {
        access: javascript.MemberAccess,
        container: Span,
        container_node: ?u32,
        coroutine: bool,
        element: ?Span,
        index_depth: u8,
        indexed: bool,
        inferred: bool,
        key: ?Span,
        name: Span,
        outer: ?Span,
        spelled: Span,
        spelled_node: ?u32,
        tuple: ?Span,

        pub fn shape(field: *const Field) Shape {
            assert(field.spelled.length > 0);
            assert(field.name.length > 0);

            return .{
                .access = field.access,
                .container = field.spelled_node,
                .coroutine = field.coroutine,
                .element = field.element,
                .index_depth = field.index_depth,
                .indexed = field.indexed,
                .key = field.key,
                .outer = field.outer,
                .spelled = field.spelled,
                .tuple = field.tuple,
            };
        }
    };

    pub const Function = struct {
        binding: ?u32,
        @"comptime": bool,
        container: ?Span,
        container_node: ?u32,
        edge_count: u32,
        edge_start: u32,
        fallible: bool,
        is_async: bool,
        name: Span,
        node: u32,
        overload: bool,
        recursive: bool,
        returned: ?Span,
        returned_node: ?u32,
        value: bool,
    };

    pub const Returns = struct {
        nothing_words: []const []const u8,
        optional_markers: []const []const u8,
        spelled: bool,
    };

    pub const RowRange = struct {
        end: u32,
        first: u32,
    };

    pub const Truncation = struct {
        aliases: bool = false,
        edges: bool = false,
        fields: bool = false,
        functions: bool = false,
        narrowings: bool = false,

        pub fn any(truncation: Truncation) bool {
            const set = truncation.aliases or
                truncation.edges or
                truncation.fields or
                truncation.functions or
                truncation.narrowings;

            if (truncation.functions) assert(set);
            if (truncation.edges) assert(set);

            return set;
        }
    };

    fn aliases_collect(calls: *Calls, front: *const Front) void {
        const source = front.source;

        assert(front.source.len <= std.math.maxInt(u32));

        const tokens = front.tokens();

        assert(calls.aliases.empty());

        for (front.nodes_of(.declaration)) |position| {
            const node = front.view(position) orelse continue;
            const declaration = node.as_declaration() orelse continue;
            const name = declaration.name_token() orelse continue;
            const value = declaration.value() orelse continue;

            assert(name < tokens.len);

            if (!is_bare_path(value.span().text(source))) continue;
            if (calls.aliases.full()) {
                calls.truncated.aliases = true;
                return;
            }

            const span = tokens[name].span();
            if (span.length == 0) continue;

            const member: Members.Member = .{
                .language = front.language,
                .name = span.text(source),
            };

            calls.members_alias.push(.named(member), calls.aliases.count());
            calls.aliases.push(.{ .name = span, .target = value.span() });
        }

        assert(calls.aliases.count() <= front.nodes_of(.declaration).len);
    }

    fn assigned_shape_of(calls: *const Calls, front: *const Front, node: View) ?Shape {
        assert(node.index() < front.node_count());
        assert(front.source.len <= std.math.maxInt(u32));

        const declaration = node.as_declaration() orelse return null;

        if (declaration.type_of()) |spelled| return shape_of_type(front, spelled.span());

        return calls.expression_shape_of(front, declaration.value() orelse return null, 0);
    }

    fn attributes_collect(calls: *Calls, front: *const Front) error{Truncated}!void {
        assert(front.source.len <= std.math.maxInt(u32));

        if (javascript.is_script(front.language)) {
            return javascript.attributes_collect(calls, front);
        }

        if (front.language != .python) return;

        const file_none: ?Span = null;

        for (front.nodes_of(.declaration)) |position| {
            const node = front.view(position) orelse continue;
            const target = node.child_first() orelse continue;
            const name = self_attribute_of(front, target) orelse continue;
            const owner = calls.owner_of(node) orelse continue;
            const function = owner.as_function() orelse continue;
            const container = container_reference_of(front, owner, function, file_none) orelse
                continue;

            const shape = calls.assigned_shape_of(front, node) orelse continue;
            const declaration = node.as_declaration() orelse continue;
            const inferred = declaration.type_of() == null;

            try calls.field_push(
                .{ .first = container.name, .second = name },
                container.node,
                &shape,
                inferred,
            );
        }

        assert(calls.fields.count() <= calls.fields.capacity());
    }

    fn base_shape_of(
        calls: *const Calls,
        front: *const Front,
        head: *const Head,
        within: Within,
    ) ?Shape {
        const source = front.source;

        assert(head.name.end() <= source.len);
        assert(head.position < front.tokens().len);
        assert(within.end <= source.len);

        if (call_open_of(front, .{ .end = within.end, .name = head.position }) != null) {
            return calls.called_shape_of(front, head, within);
        }

        if (bound_type_shape_of(front, head.name)) |shape| return shape;

        if (head.itself) {
            const file = calls.file_alias;

            const anchor = if (front.language == .python)
                if (declaring_view_of(front, head.name)) |bound|
                    bound.name.offset
                else
                    head.name.offset
            else
                head.name.offset;

            const held = container_reference_enclosing(front, anchor, file) orelse
                return null;

            const shape = Shape.with_container(held.name, held.node);
            if (front.language != .rust) return shape;
            return rust.self_shape_of(front, head.name) orelse shape;
        }

        const followed = within.called or path_follows(front.tokens(), head.name, source);

        if (!followed) return null;
        if (!reads_as_a_type(front, head.name)) return null;

        if (rust.ends_a_path(front, head.position)) return rust.path_shape_of(front, head.position);

        const container = declared_container_node_of(front, head.name);
        return Shape.with_container(head.name, container);
    }

    fn called_shape_of(
        calls: *const Calls,
        front: *const Front,
        head: *const Head,
        within: Within,
    ) ?Shape {
        const source = front.source;
        const tokens = front.tokens();

        assert(head.position < tokens.len);
        assert(within.end <= source.len);

        const open = call_open_of(front, .{
            .end = within.end,
            .name = head.position,
        }) orelse return null;

        const close = group_close_of(tokens, .{ .end = within.end, .start = open }) orelse
            return null;
        const position = if (tokens[close].end() == within.end) within.position else 0;

        assert(close > head.position);
        assert(tokens[close].end() <= within.end);

        const is_super = front.language == .python and
            std.mem.eql(u8, head.name.text(source), "super");

        if (is_super) {
            if (declaring_view_of(front, head.name) == null) {
                if (position != 0) return null;

                return calls.super_shape_of(front, &.{
                    .call_node = null,
                    .close = close,
                    .offset = head.name.offset,
                });
            }
        }

        if (head.itself) {
            if (position != 0) return null;

            const file = calls.file_alias;
            const held = container_reference_enclosing(front, head.name.offset, file) orelse
                return null;

            return Shape.with_container(held.name, held.node);
        }

        if (calls.function_bound_of(front, head.name)) |function| {
            return calls.result_shape_of(front, function, position);
        }

        if (calls.rust_function_reached_of(front, head)) |function| {
            return calls.result_shape_of(front, function, position);
        }

        if (position != 0) return null;

        if (!reads_as_a_type(front, head.name)) return null;

        const container = declared_container_node_of(front, head.name);
        return Shape.with_container(head.name, container);
    }

    fn rust_function_reached_of(
        calls: *const Calls,
        front: *const Front,
        head: *const Head,
    ) ?*const Function {
        assert(head.name.end() <= front.source.len);
        assert(head.position < front.tokens().len);

        if (!rust.ends_a_path(front, head.position)) return null;

        const segment = front.view_at(.name, head.name.offset) orelse return null;
        const path = segment.parent() orelse return null;
        const spelled = path.parent() orelse return null;
        const node = spelled.parent() orelse return null;
        const call = node.as_call() orelse return null;
        const callee = call.callee() orelse return null;
        if (callee.index() != spelled.index()) return null;

        const name = head.name.text(front.source);
        const row = calls.rust_path_target_of(front, node, call, name) orelse return null;
        return &calls.rows.const_slice()[row];
    }

    fn chain_apply(
        calls: *const Calls,
        front: *const Front,
        chain: *const Chain,
        base: *const Shape,
    ) ?Shape {
        const source = front.source;

        assert(chain.count <= inference_depth_max);
        assert(base.spelled.end() <= source.len);

        var shape = base.*;

        for (0..chain.count) |step| {
            const run = chain.runs[chain.count - 1 - step];
            const at = walk_head_of(front, run.span).?;

            const access: Access = .{
                .head = at,
                .position = run.position,
                .resolved = shape,
                .span = run.span,
            };

            shape = calls.fields_walk(front, &access) orelse
                fallback_shape_of(front, &run, calls.file_alias) orelse return null;
        }

        assert(shape.spelled.end() <= source.len);

        return shape;
    }

    fn chained_shape_of(
        calls: *const Calls,
        front: *const Front,
        head: *const Head,
        end: u32,
    ) ?Shape {
        const source = front.source;

        assert(head.name.end() <= end);
        assert(end <= source.len);

        const chain = chain_of(front, head) orelse return null;
        const base = calls.base_shape_of(front, &chain.deepest, chain.within(end)) orelse
            return null;

        return calls.chain_apply(front, &chain, &base);
    }

    fn collect(calls: *Calls, front: *const Front) void {
        const bindings = front.bindings();

        assert(calls.nodes.count() == calls.rows.count());

        if (javascript.is_script(front.language)) return javascript.edges_collect(calls, front);

        for (0..bindings.reference_count()) |index| {
            const reference = bindings.reference_at(@intCast(index));
            if (reference.is_store) continue;
            if (reference.declared() == null) continue;

            const node = calls.callee_call_of(front, &reference) orelse continue;

            if (front.language == .python) {
                if (!calls.python_edges_collect(front, node, @intCast(index))) return;

                continue;
            }

            const target = calls.target_row_of(front, @intCast(index), &reference) orelse continue;

            calls.edges_push(node, node.span(), target) catch |err| switch (err) {
                error.Truncated => {
                    calls.truncated.edges = true;
                    return;
                },
            };
        }

        assert(calls.edges.count() <= calls.edges.capacity());
    }

    fn python_edges_collect(calls: *Calls, front: *const Front, node: View, index: u32) bool {
        assert(front.language == .python);
        assert(node.index() < front.node_count());
        assert(index < std.math.maxInt(u32));

        const semantic = switch (front.bindings()) {
            .python => |held| held,
            else => unreachable,
        };

        var nodes: [python_targets_max]u32 = undefined;
        const count = front_module.python_call_targets(front, semantic, index, &nodes);

        for (nodes[0..count]) |target_node| {
            const target = calls.row_of_node(target_node) orelse continue;

            calls.edges_push(node, node.span(), target) catch |err| switch (err) {
                error.Truncated => {
                    calls.truncated.edges = true;
                    return false;
                },
            };
        }

        return true;
    }

    fn callee_call_of(
        calls: *const Calls,
        front: *const Front,
        reference: *const Reference,
    ) ?View {
        assert(!javascript.is_script(front.language));
        assert(reference.declared() != null);

        const enclosing = calls.enclosures.call_at(reference.node) orelse return null;
        const held = front.view(enclosing) orelse return null;
        const call = held.as_call() orelse return null;
        const position = call.name_token() orelse return null;
        const tokens = front.tokens();

        assert(position < tokens.len);

        if (tokens[position].offset == reference.name.offset) {
            if (rust_call_is_qualified_path(front.language, call)) return null;
            return held;
        }

        const forwarded = forwarded_of(front, call) orelse return null;
        const span = forwarded.span();

        if (span.offset != reference.name.offset) return null;
        if (span.length != reference.name.length) return null;
        return held;
    }

    fn container_span_at(calls: *const Calls, node: View) ?Span {
        assert(node.index() < node.node_count());

        const row = calls.enclosures.row_at(node.index()) orelse return null;

        assert(row < calls.rows.count());

        return calls.rows.get(row).container;
    }

    fn cycles_mark(calls: *Calls) void {
        const count = calls.rows.count();

        calls.marks.clear();

        for (0..count) |_| calls.marks.push(false);

        const called: Called = .{
            .edges = calls.edges.const_slice(),
            .functions = calls.rows.const_slice(),
        };

        var recursion: Recursion = .{ .marks = calls.marks.slice() };

        graph.components(Called, Recursion, count, &calls.scratch, &called, &recursion) catch
            unreachable;

        for (calls.rows.slice(), calls.marks.const_slice()) |*function, marked| {
            if (marked) function.recursive = true;
        }

        assert(calls.marks.count() == count);
        assert(calls.rows.count() == count);
    }

    fn edges_collect(calls: *Calls, front: *const Front) void {
        assert(calls.edges.empty());
        assert(calls.fields.empty());
        assert(front.source.len <= std.math.maxInt(u32));

        if (front.language == .go) calls.results.begin(front.node_count());

        calls.fields_collect(front);
        calls.spines_begin(front);
        calls.collect(front);
        calls.methods_collect(front);

        if (javascript.is_script(front.language)) {
            javascript.construct_and_accessor_edges_collect(calls, front);
        }

        comptime assert(@sizeOf(Edge) == 16);

        sort.unstable(Edge, calls.edges.slice(), void, {}, edge_less);
        calls.edges_range();
    }

    pub fn edges_push(calls: *Calls, node: View, call: Span, target: u32) error{Truncated}!void {
        assert(node.index() < node.node_count());
        assert(target < calls.rows.count());

        const source = calls.enclosures.row_at(node.index()) orelse return;
        if (calls.edges.full()) return error.Truncated;

        assert(source < calls.rows.count());

        calls.edges.push(.{ .call = call, .source = source, .target = target });
    }

    fn edges_range(calls: *Calls) void {
        const rows = calls.rows.slice();

        for (calls.edges.const_slice(), 0..) |edge, index| {
            const function = &rows[edge.source];

            if (function.edge_count == 0) function.edge_start = @intCast(index);

            assert(function.edge_start + function.edge_count == index);

            function.edge_count += 1;
        }

        for (rows) |function| {
            assert(function.edge_start + function.edge_count <= calls.edges.count());
        }
    }

    fn direct_path_shape_of(
        calls: *const Calls,
        front: *const Front,
        span: Span,
        position: u32,
    ) ?Shape {
        const source = front.source;

        assert(span.end() <= source.len);
        assert(position < std.math.maxInt(u32));

        const head = walk_head_of(front, span);
        const resolved = if (head) |found|
            calls.chained_shape_of(front, &found, span.end())
        else
            null;

        const access: Access = .{
            .head = head,
            .position = position,
            .resolved = resolved,
            .span = span,
        };

        return calls.fields_walk(front, &access);
    }

    fn element_type_of(calls: *const Calls, front: *const Front, name: Span) ?Shape {
        const source = front.source;

        assert(name.end() <= source.len);

        const held = declaring_view_of(front, name) orelse return null;
        const walked = walked_input_of(front, &held) orelse return null;
        const span = walked.iterable.span();
        const spelled = calls.direct_path_shape_of(front, span, 0) orelse
            calls.list_literal_shape_of(front, walked.iterable) orelse return null;
        const element = calls.element_in(front, &spelled, walked.part) orelse return null;

        assert(element.spelled.end() <= source.len);

        return element;
    }

    pub fn element_in(
        calls: *const Calls,
        front: *const Front,
        spelled: *const Shape,
        part: Walked.Part,
    ) ?Shape {
        const source = front.source;

        assert(spelled.spelled.end() <= source.len);
        assert(source.len == calls.source.len);

        const iterated = if (front.language == .rust)
            rust.resolved_of(front, spelled.*)
        else
            spelled.*;

        const shape = if (iterated.indexed)
            iterated
        else if (rust_is_iterable_wrapper(front, &iterated))
            iterated
        else
            definition_shape_of(front, &iterated) orelse return null;

        assert(shape.spelled.end() <= source.len);

        if (!shape.indexed) {
            if (!rust_is_iterable_wrapper(front, &shape)) return null;
        }

        return calls.iterated_element_shape_of(front, &shape, part);
    }

    fn field_direct_in(
        calls: *const Calls,
        language: Language,
        lookup: *const MemberLookup,
        source: []const u8,
    ) ?Shape {
        if (lookup.held.len == 0) return null;
        if (lookup.name.len == 0) return null;
        assert(source.len <= std.math.maxInt(u32));

        const fields = calls.fields.const_slice();
        var held = calls.members_field.rows_of(lookup.key(language));
        var declared: ?Shape = null;
        var inferred: ?Shape = null;
        var conflicted = false;

        for (0..fields.len + 1) |_| {
            const position = held.next() orelse break;
            const field = &fields[position];
            const name_pair: TextPair = .{
                .first = field.name.text(source),
                .second = lookup.name,
            };
            if (!names_equal(language, &name_pair)) continue;
            if (!calls.is_held_by(position, lookup)) continue;

            const shape = field.shape();
            const slot = if (field.inferred) &inferred else &declared;

            const seen = slot.* orelse {
                slot.* = shape;
                continue;
            };

            if (shapes_agree(&.{ .left = seen, .right = shape }, source)) continue;
            if (!field.inferred) return null;

            conflicted = true;
        }

        if (declared) |shape| return shape;
        if (conflicted) return null;
        return inferred;
    }

    fn is_held_by(calls: *const Calls, position: u32, lookup: *const MemberLookup) bool {
        const front = calls.front_of();
        const source = front.source;

        assert(lookup.held.len > 0);
        assert(position < calls.fields.count());

        const field = &calls.fields.const_slice()[position];

        assert(field.container.end() <= source.len);

        if (lookup.container_node) |target_node| return field.container_node == target_node;

        const pair: TextPair = .{ .first = field.container.text(source), .second = lookup.held };
        if (!names_equal(front.language, &pair)) return false;
        if (front.language != .rust) return true;
        return lookup.identity.admits(calls.rust.field_owners.const_slice()[position]);
    }

    fn class_aliases_collect(calls: *Calls, front: *const Front) void {
        assert(front.language == .python);
        assert(calls.class_aliases.empty());

        const flow = front_module.python_flow_of(front) orelse return;
        const semantic = switch (front.bindings()) {
            .python => |held| held,
            else => return,
        };

        for (semantic.binding_slice(), 0..) |held, index| {
            const is_repeated = held.name_previous < index;
            if (is_repeated) continue;

            const scope = semantic.scope_at(held.scope);
            if (scope.kind != .class) continue;
            if (!flow.is_aliased(@intCast(index))) continue;

            if (calls.class_aliases.full()) {
                calls.truncated.aliases = true;

                return;
            }

            calls.class_aliases.push(.{
                .binding = @intCast(index),
                .class_node = scope.node,
                .name = held.name,
            });
        }

        sort.unstable(
            ClassAlias,
            calls.class_aliases.slice(),
            []const u8,
            front.source,
            ClassAlias.before,
        );
    }

    fn class_alias_from(calls: *const Calls, query: *const ClassAlias.Query) ?*const ClassAlias {
        assert(query.name.len > 0);
        assert(query.source.len == calls.source.len);

        const held = calls.class_aliases.const_slice();
        const first = std.sort.partitionPoint(ClassAlias, held, query.*, ClassAlias.Query.precedes);
        if (first == held.len) return null;

        const alias = &held[first];
        if (!std.mem.eql(u8, alias.name.text(query.source), query.name)) return null;

        assert(alias.class_node >= query.class_node);

        return alias;
    }

    fn bound_shape_of(calls: *const Calls, front: *const Front, name: Span) ?Shape {
        assert(name.end() <= front.source.len);
        assert(front.source.len == calls.source.len);

        if (front.language != .rust) return null;
        return rust_pattern.shape_of(calls, front, name);
    }

    fn container_node_resolve(
        calls: *const Calls,
        front: *const Front,
        container_node: ?u32,
        held: []const u8,
    ) ContainerLookup {
        assert(held.len <= std.math.maxInt(u32));
        if (container_node) |id| assert(id < front.node_count());

        if (container_node) |target| return .{ .unique = target };
        return unique_container_named(front, held, calls.file_alias);
    }

    fn field_type_in(calls: *const Calls, front: *const Front, lookup: *const MemberLookup) ?Shape {
        const source = front.source;

        assert(front.source.len <= std.math.maxInt(u32));
        assert(lookup.held.len <= std.math.maxInt(u32));
        if (lookup.container_node) |id| assert(id < front.node_count());

        const language = front.language;

        const resolved: ?u32 = switch (calls.container_node_resolve(
            front,
            lookup.container_node,
            lookup.held,
        )) {
            .unique => |target| target,
            .ambiguous => return null,
            .missing => null,
        };

        const direct: MemberLookup = .{
            .container_node = resolved,
            .held = lookup.held,
            .identity = lookup.identity,
            .name = lookup.name,
        };
        if (calls.field_direct_in(language, &direct, source)) |shape| return shape;

        if (javascript.is_script(language)) {
            const ancestors = javascript.ancestors_of(front, resolved orelse return null);

            for (ancestors.nodes[0..ancestors.count]) |base_node| {
                const base_view = front.view(base_node) orelse continue;
                const base_name = container_name_of(front, base_view);
                const base: MemberLookup = .{
                    .container_node = base_node,
                    .held = if (base_name) |span| span.text(source) else "",
                    .name = lookup.name,
                };
                if (calls.field_direct_in(language, &base, source)) |shape| return shape;
            }

            return null;
        }

        if (language != .python) return null;

        const ancestors = python_ancestors_of(front, resolved orelse return null);

        for (ancestors.nodes[0..ancestors.count]) |base_node| {
            const base_name = container_name_of(front, front.view(base_node) orelse continue) orelse
                continue;

            const base: MemberLookup = .{
                .container_node = base_node,
                .held = base_name.text(source),
                .name = lookup.name,
            };
            if (calls.field_direct_in(language, &base, source)) |shape| return shape;
        }

        return null;
    }

    fn element_shape_of(
        calls: *const Calls,
        front: *const Front,
        held: *const Shape,
        group: Group,
    ) ?Shape {
        const source = front.source;

        assert(group.open < group.close);
        assert(held.spelled.end() <= source.len);

        const indexes = switch (front.language) {
            .python, .rust => true,
            .css, .go, .javascript, .markup, .odin, .typescript, .zig => false,
        };

        if (!indexes) return null;

        if (slices_a_range(front.tokens(), group, source)) {
            return if (front.language == .rust) rust.sliced_of(front, held.*) else held.*;
        }

        if (front.language == .python) {
            const element = held.element orelse return null;
            return python_type_parse(front, element);
        }

        if (front.language == .rust) {
            const resolved = rust.resolved_of(front, held.*);

            if (resolved.element) |element| {
                return rust_pattern.written_in(front, resolved, element);
            }
        }

        if (held.index_depth > 0) return held.unindexed();

        const named = calls.normalized_of(front, held) orelse return null;
        const definition = definition_shape_of(front, &named) orelse return null;

        if (definition.index_depth > 1) return definition.unindexed();
        return Shape.with_container(definition.spelled, definition.container);
    }

    fn fields_bound(calls: *const Calls, bound: *const FieldBound) []const Field {
        assert(bound.name.len > 0);

        const fields = calls.fields.const_slice();
        const first = std.sort.partitionPoint(Field, fields, bound.*, FieldBound.before);
        const end = std.sort.partitionPoint(Field, fields, bound.*, FieldBound.through);

        assert(first <= end);

        return fields[first..end];
    }

    fn fields_collect(calls: *Calls, front: *const Front) void {
        const source = front.source;

        assert(front.source.len <= std.math.maxInt(u32));

        const order: FieldOrder = .{ .language = front.language, .source = source };

        calls.fields_gather(front) catch |err| switch (err) {
            error.Truncated => calls.truncated.fields = true,
        };

        sort.unstable(Field, calls.fields.slice(), FieldOrder, order, field_less);
        calls.fields_index();

        calls.attributes_collect(front) catch |err| switch (err) {
            error.Truncated => calls.truncated.fields = true,
        };

        sort.unstable(Field, calls.fields.slice(), FieldOrder, order, field_less);
        calls.fields_index();

        if (front.language == .go) go.promoted_collect(calls, front);
        if (front.language == .rust) rust.fields_own(calls, front);

        assert(calls.fields.count() <= calls.fields.capacity());
    }

    fn fields_gather(calls: *Calls, front: *const Front) error{Truncated}!void {
        assert(front.source.len <= std.math.maxInt(u32));

        if (javascript.is_script(front.language)) {
            return javascript.fields_gather(calls, front);
        }

        for (front.nodes_of(.@"struct")) |position| {
            const node = front.view(position) orelse continue;
            const container = node.as_container() orelse continue;
            const named = container_name_of(front, node) orelse continue;
            const tracked: ?u32 = if (tracks_container_node(front.language))
                node.index()
            else
                null;

            var members = container.body().children();

            try calls.fields_push(front, named, tracked, &members);
        }

        if (calls.file_alias) |held| {
            var members = front.root().?.children();

            try calls.fields_push(front, held, 0, &members);
        }

        assert(calls.fields.count() <= calls.fields.capacity());
    }

    fn field_index(calls: *Calls, position: u32) void {
        assert(position < calls.fields.count());
        assert(calls.fields.count() <= calls.fields.capacity());

        const field = &calls.fields.const_slice()[position];
        const member: Members.Member = .{
            .language = calls.language_of(),
            .name = field.name.text(calls.source),
        };

        const key: Members.Key = if (calls.language_of() == .go)
            .within_span(member, field.container.offset)
        else
            .held_by(member, field.container.text(calls.source));

        calls.trail.clear();
        calls.members_field.push(key, position);

        if (field.container_node) |node| {
            calls.members_field.push(.within(member, node), position);
        }
    }

    fn field_push(
        calls: *Calls,
        spans: SpanPair,
        container_node: ?u32,
        shape: *const Shape,
        inferred: bool,
    ) error{Truncated}!void {
        assert(spans.first.length > 0);
        assert(spans.second.length > 0);
        assert(shape.spelled.length > 0);
        if (container_node) |id| assert(id < std.math.maxInt(u32));

        const field: Field = .{
            .access = shape.access,
            .container = spans.first,
            .container_node = container_node,
            .coroutine = shape.coroutine,
            .element = shape.element,
            .index_depth = shape.index_depth,
            .indexed = shape.indexed,
            .inferred = inferred,
            .key = shape.key,
            .name = spans.second,
            .outer = shape.outer,
            .spelled = shape.spelled,
            .spelled_node = shape.container,
            .tuple = shape.tuple,
        };

        if (calls.field_is_known(&field)) return;
        if (calls.fields.full()) return error.Truncated;

        calls.fields.push(field);
        calls.field_index(calls.fields.count() - 1);
    }

    fn field_is_known(calls: *const Calls, field: *const Field) bool {
        const node = field.container_node orelse return false;
        const source = calls.source;
        const language = calls.language_of();

        assert(field.name.length > 0);
        assert(field.container.length > 0);

        const name = field.name.text(source);
        const owner = field.container.text(source);
        const fields = calls.fields.const_slice();
        const member: Members.Member = .{ .language = language, .name = name };
        var held = calls.members_field.rows_of(.within(member, node));
        var first: ?*const Field = null;
        var conflicted = false;

        for (0..fields.len + 1) |_| {
            const known = &fields[held.next() orelse break];
            if (known.container_node != node) continue;
            if (known.inferred != field.inferred) continue;

            const names: TextPair = .{ .first = known.name.text(source), .second = name };
            if (!names_equal(language, &names)) continue;
            if (!std.mem.eql(u8, known.container.text(source), owner)) continue;

            const seen = first orelse {
                first = known;

                continue;
            };

            const pair: ShapePair = .{ .left = seen.shape(), .right = known.shape() };

            if (!shapes_agree(&pair, source)) conflicted = true;
            if (known.name.offset < seen.name.offset) first = known;
        }

        const seen = first orelse return false;
        if (field.name.offset < seen.name.offset) return false;
        if (conflicted) return true;

        return shapes_agree(&.{ .left = seen.shape(), .right = field.shape() }, source);
    }

    fn fields_index(calls: *Calls) void {
        assert(calls.source.len <= std.math.maxInt(u32));

        calls.members_field.clear();

        for (0..calls.fields.count()) |position| calls.field_index(@intCast(position));

        if (calls.fields.empty()) assert(calls.members_field.entries.empty());
    }

    fn fields_push(
        calls: *Calls,
        front: *const Front,
        container: Span,
        container_node: ?u32,
        members: *View.Children,
    ) error{Truncated}!void {
        const source = front.source;

        assert(container.end() <= source.len);
        assert(front.source.len <= std.math.maxInt(u32));
        if (container_node) |id| assert(id < front.node_count());

        const tokens = front.tokens();

        for (0..child_count_max) |_| {
            const member = members.next() orelse break;
            const name = member.name_token() orelse embedded: {
                if (front.language != .go) continue;

                break :embedded go.embedded_name_token(member) orelse continue;
            };

            const shape: Shape = if (member.type_of()) |spelled|
                shape_of_type(front, spelled.span()) orelse continue
            else
                continue;

            assert(name < tokens.len);

            try calls.field_push(
                .{ .first = container, .second = tokens[name].span() },
                container_node,
                &shape,
                false,
            );

            if (front.language != .go) continue;

            const listed = member.go.as_field() orelse continue;
            var names = listed.names();

            _ = names.next();

            for (0..child_count_max) |_| {
                const held = names.next() orelse break;
                const spans: SpanPair = .{ .first = container, .second = held.span() };

                try calls.field_push(spans, container_node, &shape, false);
            }
        }
    }

    fn fields_walk(calls: *const Calls, front: *const Front, access: *const Access) ?Shape {
        assert(front.source.len <= std.math.maxInt(u32));

        const tokens = front.tokens();
        const head = access.head orelse return null;

        var walk: Walk = .{
            .end = access.span.end(),
            .held = access.resolved orelse return null,
            .placed = access.position == 0,
            .position = access.position,
            .prefix_end = head.position,
            .prefix_start = stream.index_starting_from(Token, tokens, access.span.offset),
            .resume_at = head.position + 1,
        };

        assert(head.position < tokens.len);
        assert(access.span.contains(head.name.offset));

        if (call_open_of(front, .{ .end = walk.end, .name = head.position })) |open| {
            const close = group_close_of(tokens, .{ .end = walk.end, .start = open }) orelse
                return null;

            if (tokens[close].end() == walk.end) walk.placed = true;

            walk.resume_at = close + 1;
        }

        const round = if (access.position == 0) calls.trail_follow(front, &walk) else null;
        const start_index = walk.resume_at;

        for (tokens[start_index..], start_index..) |token, index| {
            if (index < walk.resume_at) continue;
            if (token.offset >= walk.end) break;
            if (!calls.step_apply(front, &walk, @intCast(index))) return null;

            const index_next: u32 = @intCast(index + 1);
            const round_held = round orelse continue;

            calls.trail_extend(front, &walk, .{ .index_next = index_next, .round = round_held });
        }

        if (!walk.placed) return null;

        if (front.language == .python) {
            if (!python_prefix_close(front, &walk, .chain)) return null;
        }

        if (front.language == .rust) {
            const prefix = tokens[walk.prefix_start..walk.prefix_end];

            walk.held = rust.prefix_applied(calls, front, walk.held, prefix) orelse return null;
        }

        return calls.normalized_of(front, &walk.held);
    }

    pub fn function_bound_of(
        calls: *const Calls,
        front: *const Front,
        name: Span,
    ) ?*const Function {
        assert(name.end() <= front.source.len);
        assert(calls.rows.count() <= calls.rows.capacity());

        const bindings = front.bindings();
        const index = bindings.reference_declared_named(name) orelse return null;
        const reference = bindings.reference_at(index);
        if (reference.is_store) return null;

        const row = calls.target_row_of(front, index, &reference) orelse return null;
        return &calls.rows.const_slice()[row];
    }

    fn function_push(
        calls: *Calls,
        front: *const Front,
        returns: *const Returns,
        pushed: struct { binding: ?u32, name: Span, node: View },
    ) error{Truncated}!void {
        assert(pushed.name.end() <= front.source.len);
        if (pushed.binding) |index| assert(index < front.bindings().count());
        assert(pushed.node.index() < front.node_count());

        const binding = pushed.binding;
        const name = pushed.name;
        const node = pushed.node;
        const source = front.source;
        const function = node.as_function().?;
        const spelled = if (function.returns_span()) |span| spelled_of(source, span) else "";
        var container_name: ?Span = null;
        var container_node: ?u32 = null;

        if (javascript.is_script(front.language)) {
            if (javascript.container_of_function(front, node)) |found| {
                container_name = found.name;
                container_node = found.node;
            }
        } else if (container_reference_of(front, node, function, calls.file_alias)) |reference| {
            container_name = reference.name;
            container_node = reference.node;
        } else {}

        if (front.language == .rust) {
            if (container_name) |held| container_name = rust.container_unaliased_of(front, held);
        }

        if (calls.rows.full()) return error.Truncated;

        calls.rows.push(.{
            .binding = binding,
            .@"comptime" = is_comptime(function, &.{ .first = source, .second = spelled }),
            .container = container_name,
            .container_node = container_node,
            .edge_count = 0,
            .edge_start = 0,
            .fallible = is_fallible(spelled, returns.optional_markers),
            .is_async = function.is_async(),
            .name = name,
            .node = node.index(),
            .overload = is_python_overload(front, node),
            .recursive = false,
            .returned = null,
            .returned_node = null,
            .value = is_value(spelled),
        });

        assert(calls.rows.count() > 0);
    }

    fn functions_collect(calls: *Calls, front: *const Front, returns: *const Returns) void {
        assert(front.source.len <= std.math.maxInt(u32));

        const bindings = front.bindings();

        assert(calls.rows.empty());

        for (0..bindings.count()) |position| {
            const index: u32 = @intCast(position);
            const binding = bindings.at(index);

            const named = switch (binding.class) {
                .constant, .function, .local, .method => true,
                else => false,
            };

            if (!named) continue;

            const node = calls.function_view_of(front, index, &binding) orelse continue;

            if (javascript.is_script(front.language)) {
                if (javascript.is_inner_bound_function_expression(
                    front,
                    binding.name,
                    node,
                )) continue;
            }

            calls.function_push(front, returns, .{
                .binding = index,
                .name = binding.name,
                .node = node,
            }) catch |err| switch (err) {
                error.Truncated => {
                    calls.truncated.functions = true;
                    break;
                },
            };
        }

        if (javascript.is_script(front.language)) javascript.rows_deduplicate(calls);
        if (calls.truncated.functions) return;

        calls.methods_unbound_collect(front, returns);

        assert(calls.nodes.empty());
    }

    fn function_view_of(
        calls: *const Calls,
        front: *const Front,
        index: u32,
        binding: *const Binding,
    ) ?View {
        assert(index < front.bindings().count());
        assert(binding.node < front.node_count());

        if (binding.class == .parameter) return null;

        const named = front.view(binding.node) orelse return null;
        const held = named.declaring_of();
        if (held.as_function() != null) return held;

        const valued = switch (front.language) {
            .go => go.function_valued_of(front, index),
            .odin => odin.function_valued_of(front, index),
            .python => front_module.python_assigned_function_of(front, binding.node),
            else => declared_function_of(front, held),
        };

        if (valued) |function| return function;
        if (assigned_function_of(front, index)) |assigned| return assigned;

        const owner = calls.owner_of(held) orelse return null;
        const function = owner.as_function() orelse return null;
        const position = function.name_token() orelse return null;
        const tokens = front.tokens();

        assert(position < tokens.len);
        assert(owner.index() < held.index());

        if (tokens[position].offset != binding.name.offset) return null;
        return owner;
    }

    fn iterated_element_shape_of(
        calls: *const Calls,
        front: *const Front,
        shape: *const Shape,
        part: Walked.Part,
    ) ?Shape {
        assert(shape.spelled.end() <= front.source.len);
        assert(front.source.len <= std.math.maxInt(u32));

        if (front.language == .python) {
            const target = switch (part) {
                .key => shape.key orelse return null,
                .value => shape.element orelse return null,
                .element => if (shape.key) |key| key else shape.element orelse return null,
            };

            return python_type_parse(front, target);
        }

        if (front.language == .rust) {
            if (if (part == .key) shape.key else shape.element) |element| {
                var parsed = rust_pattern.written_in(front, shape.*, element) orelse return null;
                const borrowed: u8 = if (rust.is_borrowed(front, shape.*)) 1 else 0;

                parsed.borrowed = borrowed;

                return calls.normalized_of(front, &parsed);
            }

            if (rust_argument_shape_of(front, shape, .{ .names = &rust_option_result })) |inner| {
                return calls.normalized_of(front, &inner);
            }
        }

        if (part == .key) return Shape.plain(shape.key orelse return null);
        if (shape.index_depth > 1) return shape.unindexed();

        return calls.normalized_of(front, &Shape.with_container(shape.spelled, shape.container));
    }

    fn language_of(calls: *const Calls) Language {
        if (calls.front) |front| {
            assert(front.builds == calls.front_builds);

            return front.language;
        }

        assert(calls.rows.empty());

        return .zig;
    }

    fn list_literal_shape_of(calls: *const Calls, front: *const Front, node: View) ?Shape {
        assert(node.index() < front.node_count());
        assert(front.source.len == calls.source.len);

        if (front.language != .python) return null;

        var held = expression_unwrapped_of(front, node);

        if (held.python.kind() == .name_node) {
            const bound = declaring_view_of(front, held.span()) orelse return null;
            const valued = bound_value_of(front, &bound) orelse return null;
            if (valued.position != 0) return null;

            held = expression_unwrapped_of(front, valued.value);
        }

        const kind = held.python.kind();
        const sequence = kind == .list or kind == .tuple or kind == .set;
        if (!sequence) return null;

        const first = held.child_first() orelse return null;
        const element = calls.direct_path_shape_of(front, first.span(), 0) orelse return null;
        if (element.coroutine) return null;

        return .{
            .element = element.spelled,
            .index_depth = 1,
            .indexed = true,
            .spelled = element.spelled,
        };
    }

    fn candidates_of(
        calls: *const Calls,
        front: *const Front,
        lookup: *const MemberLookup,
    ) []const u32 {
        assert(lookup.name.len > 0);
        assert(front.source.len <= std.math.maxInt(u32));

        const indexed = front.language == .rust and lookup.held.len > 0;

        if (indexed) {
            return rust.members_of(calls, front, &.{
                .container = lookup.held,
                .name = lookup.name,
            });
        }

        const start = calls.names_start(&.{ .first = lookup.name, .second = front.source });
        return calls.names.const_slice()[start..];
    }

    fn members_deinit(calls: *Calls, gpa: std.mem.Allocator) void {
        assert(calls.members_field.entries.capacity() >= calls.members_alias.entries.capacity());
        assert(calls.members_function.entries.capacity() >= calls.members_alias.entries.capacity());

        calls.results.destroy(gpa);
        calls.members_promoted.deinit(gpa);
        calls.members_function.deinit(gpa);
        calls.members_field.deinit(gpa);
        calls.members_alias.deinit(gpa);
    }

    fn members_init(
        calls: *Calls,
        gpa: std.mem.Allocator,
        capacity: *const Capacity,
    ) std.mem.Allocator.Error!void {
        const count_max = capacity.function_count_max;

        assert(count_max > 0);
        assert(entries_per_function_max > 0);

        calls.members_alias = try .init(gpa, count_max);
        errdefer calls.members_alias.deinit(gpa);

        calls.members_field = try .init(gpa, count_max *| entries_per_field_max);
        errdefer calls.members_field.deinit(gpa);

        calls.members_function = try .init(gpa, count_max *| entries_per_function_max);
        errdefer calls.members_function.deinit(gpa);

        calls.members_promoted = try .init(gpa, count_max);
        errdefer calls.members_promoted.deinit(gpa);

        calls.results = try .create(gpa, capacity.node_count_max);
    }

    fn members_index(calls: *Calls, front: *const Front) void {
        const source = front.source;

        assert(calls.members_function.entries.empty());
        assert(source.len <= std.math.maxInt(u32));

        for (calls.rows.const_slice(), 0..) |*function, position| {
            if (function.overload) continue;
            if (function.name.length == 0) continue;

            if (front.language == .rust) {
                if (!rust.is_member(front, function)) continue;
            }

            const member: Members.Member = .{
                .language = front.language,
                .name = function.name.text(source),
            };
            const row: u32 = @intCast(position);

            if (function.container_node) |node| {
                calls.members_function.push(.within(member, node), row);
            }

            const container = function.container orelse continue;
            if (container.length == 0) continue;

            calls.members_function.push(.held_by(member, container.text(source)), row);

            if (front.language != .zig) continue;

            calls.members_function.push(.within_span(member, container.offset), row);
            calls.members_function.push(.at_container(container.offset), row);
        }
    }

    pub fn method_direct_in(
        calls: *const Calls,
        front: *const Front,
        lookup: *const MemberLookup,
    ) ?u32 {
        const no_container = lookup.container_node == null and lookup.held.len == 0;
        if (no_container) return null;
        if (lookup.name.len == 0) return null;

        const language = front.language;
        const source = front.source;
        const rows = calls.rows.const_slice();
        var held = calls.members_function.rows_of(lookup.key(language));
        var found: ?u32 = null;

        assert(lookup.held.len <= std.math.maxInt(u32));
        assert(source.len <= std.math.maxInt(u32));
        assert(calls.names.count() == rows.len);

        for (0..rows.len + 1) |_| {
            const position = held.next() orelse break;
            const function = &rows[position];
            const name_pair: TextPair = .{
                .first = function.name.text(source),
                .second = lookup.name,
            };

            assert(!function.overload);

            if (!names_equal(language, &name_pair)) continue;

            if (lookup.container_node) |target_node| {
                if (function.container_node != target_node) continue;
            } else {
                const container = function.container orelse continue;
                const held_pair: TextPair = .{
                    .first = container.text(source),
                    .second = lookup.held,
                };
                if (!names_equal(language, &held_pair)) continue;
            }

            if (javascript.is_script(language)) {
                const fn_view = front.view(function.node) orelse continue;
                if (!javascript.member_matches(front, fn_view, lookup.access, lookup.accessor)) {
                    continue;
                }
            }

            if (found != null) return null;

            found = position;
        }

        if (found) |position| assert(position < calls.rows.count());

        return found;
    }

    pub fn method_in(
        calls: *const Calls,
        front: *const Front,
        owner: *const Shape,
        name: []const u8,
    ) ?u32 {
        assert(owner.spelled.end() <= front.source.len);
        assert(name.len > 0);

        return calls.method_position_in(front, &.{
            .container_node = owner.container,
            .held = owner.spelled.text(front.source),
            .name = name,
        });
    }

    fn method_position_in(
        calls: *const Calls,
        front: *const Front,
        lookup: *const MemberLookup,
    ) ?u32 {
        assert(front.source.len <= std.math.maxInt(u32));
        assert(lookup.held.len <= std.math.maxInt(u32));
        if (lookup.container_node) |id| assert(id < front.node_count());

        const language = front.language;

        if (language == .python) {
            var rows: [1]u32 = undefined;
            const found = calls.python_method_rows(front, lookup, &rows);

            return if (found.len == 0) null else found[0];
        }

        if (language == .go) return go.method_row_of(calls, front, lookup);

        const resolved: ?u32 = switch (calls.container_node_resolve(
            front,
            lookup.container_node,
            lookup.held,
        )) {
            .unique => |target| target,
            .ambiguous => return null,
            .missing => null,
        };

        const direct: MemberLookup = .{
            .access = lookup.access,
            .accessor = lookup.accessor,
            .container_node = resolved,
            .held = lookup.held,
            .name = lookup.name,
        };
        if (calls.method_direct_in(front, &direct)) |found| return found;

        if (javascript.is_script(language)) {
            const ancestors = javascript.ancestors_of(front, resolved orelse return null);
            const source = front.source;

            for (ancestors.nodes[0..ancestors.count]) |base_node| {
                const base_view = front.view(base_node) orelse continue;
                const base_name = container_name_of(front, base_view);
                const base: MemberLookup = .{
                    .access = lookup.access,
                    .accessor = lookup.accessor,
                    .container_node = base_node,
                    .held = if (base_name) |span| span.text(source) else "",
                    .name = lookup.name,
                };
                if (calls.method_direct_in(front, &base)) |target| return target;
            }

            return null;
        }

        return null;
    }

    fn python_class_rows(
        calls: *const Calls,
        front: *const Front,
        lookup: *const MemberLookup,
        out: []u32,
    ) ?[]const u32 {
        assert(front.language == .python);
        assert(out.len > 0);

        if (lookup.container_node) |class_node| {
            const query: ClassAlias.Query = .{
                .class_node = class_node,
                .name = lookup.name,
                .source = front.source,
            };

            if (calls.class_alias_from(&query)) |alias| {
                if (alias.class_node == class_node) {
                    const semantic = switch (front.bindings()) {
                        .python => |held| held,
                        else => return null,
                    };

                    return calls.python_exit_rows(front, semantic, alias.binding, out);
                }
            }
        }

        out[0] = calls.method_direct_in(front, lookup) orelse return null;

        return out[0..1];
    }

    fn python_exit_rows(
        calls: *const Calls,
        front: *const Front,
        semantic: *const python.Semantic,
        binding: u32,
        out: []u32,
    ) []const u32 {
        assert(binding < semantic.count());
        assert(out.len > 0);

        var nodes: [python_targets_max]u32 = undefined;
        const count = front_module.python_exit_targets(front, semantic, binding, &nodes);
        var row_count: u32 = 0;

        assert(count <= nodes.len);

        for (nodes[0..count]) |node| {
            if (row_count == out.len) break;

            out[row_count] = calls.row_of_node(node) orelse continue;
            row_count += 1;
        }

        return out[0..row_count];
    }

    fn python_method_rows(
        calls: *const Calls,
        front: *const Front,
        lookup: *const MemberLookup,
        out: []u32,
    ) []const u32 {
        assert(front.language == .python);
        assert(out.len > 0);

        const resolved: ?u32 = switch (calls.container_node_resolve(
            front,
            lookup.container_node,
            lookup.held,
        )) {
            .unique => |target| target,
            .ambiguous => return out[0..0],
            .missing => null,
        };

        const direct: MemberLookup = .{
            .container_node = resolved,
            .held = lookup.held,
            .name = lookup.name,
        };
        if (calls.python_class_rows(front, &direct, out)) |rows| return rows;

        const ancestors = python_ancestors_of(front, resolved orelse return out[0..0]);

        for (ancestors.nodes[0..ancestors.count]) |base_node| {
            const base_view = front.view(base_node) orelse continue;
            const base_name = container_name_of(front, base_view) orelse continue;
            const base: MemberLookup = .{
                .container_node = base_node,
                .held = base_name.text(front.source),
                .name = lookup.name,
            };
            if (calls.python_class_rows(front, &base, out)) |rows| return rows;
        }

        return out[0..0];
    }

    fn python_methods_collect(calls: *Calls, front: *const Front) void {
        assert(front.language == .python);
        assert(front.source.len <= std.math.maxInt(u32));

        const tokens = front.tokens();

        for (front.nodes_of(.call)) |position| {
            const node = front.view(position) orelse continue;
            const call = node.as_call() orelse continue;
            const invoked = invoked_of(front, call) orelse continue;
            const receiver = invoked.receiver orelse continue;

            assert(invoked.name < tokens.len);

            const method = tokens[invoked.name].text(front.source);
            const query: ClassAlias.Query = .{
                .class_node = 0,
                .name = method,
                .source = front.source,
            };
            const is_named = calls.function_of(method) != null or
                calls.class_alias_from(&query) != null;
            if (!is_named) continue;

            const shape = calls.receiver_shape_of(front, &.{
                .first = node,
                .second = receiver,
            }) orelse continue;

            const lookup: MemberLookup = .{
                .container_node = shape.container,
                .held = shape.spelled.text(front.source),
                .name = method,
            };

            var rows: [python_targets_max]u32 = undefined;

            for (calls.python_method_rows(front, &lookup, &rows)) |target| {
                calls.edges_push(node, node.span(), target) catch |err| switch (err) {
                    error.Truncated => {
                        calls.truncated.edges = true;

                        return;
                    },
                };
            }
        }
    }

    fn method_position_of(
        calls: *const Calls,
        lookup: *const MemberLookup,
        source: []const u8,
    ) ?u32 {
        if (lookup.held.len == 0) return null;
        if (lookup.name.len == 0) return null;

        const front = calls.front_of();

        assert(front.source.len == source.len);
        assert(lookup.held.len <= std.math.maxInt(u32));

        return calls.method_position_in(front, lookup);
    }

    fn methods_collect(calls: *Calls, front: *const Front) void {
        assert(front.source.len <= std.math.maxInt(u32));

        if (javascript.is_script(front.language)) {
            return javascript.methods_collect(calls, front);
        }

        if (front.language == .python) return calls.python_methods_collect(front);
        if (front.language == .zig) return calls.zig_methods_collect(front);

        const tokens = front.tokens();

        assert(calls.nodes.count() == calls.rows.count());

        const source = front.source;

        for (front.nodes_of(.call)) |position| {
            const node = front.view(position) orelse continue;
            const call = node.as_call() orelse continue;
            if (front.language == .rust) rust_closure.bound_push(calls, front, call);

            const invoked = invoked_of(front, call) orelse continue;

            assert(invoked.name < tokens.len);

            const method = tokens[invoked.name].text(source);

            if (calls.function_of(method) == null) {
                if (front.language != .rust) continue;

                rust_infer.renamed_push(calls, front, position, method);
                continue;
            }

            const found = calls.call_method_target_of(front, node, call, &invoked, method);

            if (front.language == .rust) {
                if (found) |target| rust_closure.handed_push(calls, front, call, target);
                if (rust_infer.is_deferred(calls, front, position, found)) continue;
            }

            const target = found orelse continue;

            calls.edges_push(node, node.span(), target) catch |err| switch (err) {
                error.Truncated => {
                    calls.truncated.edges = true;
                    return;
                },
            };
        }

        if (front.language == .rust) rust_infer.edges_collect(calls, front);
    }

    fn zig_methods_collect(calls: *Calls, front: *const Front) void {
        assert(front.language == .zig);
        assert(calls.nodes.count() == calls.rows.count());

        if (front.bindings() == .empty) return;

        for (front.nodes_of(.call)) |position| {
            const node = front.view(position) orelse continue;
            const call = node.as_call() orelse continue;
            const invoked = invoked_of(front, call) orelse continue;
            if (invoked.receiver == null) {
                const callee = call.callee() orelse continue;
                if (callee.zig.kind() != .enum_literal) continue;
            }

            const function = zig.function_of(front, node.zig) orelse continue;
            const target = calls.row_of_node(function) orelse continue;

            calls.edges_push(node, node.span(), target) catch |err| switch (err) {
                error.Truncated => {
                    calls.truncated.edges = true;
                    return;
                },
            };
        }
    }

    fn call_method_target_of(
        calls: *const Calls,
        front: *const Front,
        node: View,
        call: Call,
        invoked: *const Invoked,
        method: []const u8,
    ) ?u32 {
        assert(call.view.index() == node.index());
        assert(front.source.len <= std.math.maxInt(u32));
        assert(method.len > 0);

        if (invoked.receiver) |receiver| {
            const shape = calls.receiver_shape_of(front, &.{
                .first = node,
                .second = receiver,
            }) orelse return null;

            if (front.language != .rust) return calls.method_in(front, &shape, method);

            const sent: rust.MethodCall = .{
                .name = method,
                .offset = front.tokens()[invoked.name].offset,
            };
            const target = switch (rust.dispatch_of(calls, front, shape, &sent)) {
                .inner => calls.method_in(front, &shape, method) orelse return null,
                .row => |row| row,
                .wrapper => return null,
            };

            return if (rust.reaches(calls, front, call, target)) target else null;
        }

        if (invoked.forwarded) return null;
        if (front.language != .rust) return null;

        const target = calls.rust_path_target_of(front, node, call, method) orelse return null;
        return if (rust.reaches(calls, front, call, target)) target else null;
    }

    fn methods_unbound_collect(calls: *Calls, front: *const Front, returns: *const Returns) void {
        assert(front.source.len <= std.math.maxInt(u32));

        const tokens = front.tokens();
        const is_js = javascript.is_script(front.language);

        calls.nodes_index();

        for (front.nodes_of(.function)) |position| {
            const node = front.view(position) orelse continue;
            const name = function_name_token(front, node) orelse continue;
            if (calls.row_of_node(node.index()) != null) continue;

            assert(name < tokens.len);

            if (is_js) {
                if (javascript.is_inner_bound_function_expression(
                    front,
                    tokens[name].span(),
                    node,
                )) continue;
            }

            const span = if (is_js)
                javascript.stripped_name_span(front.source, tokens[name])
            else
                tokens[name].span();

            calls.function_push(front, returns, .{
                .binding = null,
                .name = span,
                .node = node,
            }) catch |err| switch (err) {
                error.Truncated => {
                    calls.truncated.functions = true;
                    break;
                },
            };
        }

        const collect_extra = is_js and !calls.truncated.functions;

        if (collect_extra) {
            calls.nodes.clear();
            calls.nodes_index();
            javascript.extra_functions_collect(calls, front, returns);
        }

        calls.python_store_lambdas_collect(front, returns);
        calls.nodes.clear();

        assert(calls.nodes.empty());
    }

    fn python_store_lambdas_collect(
        calls: *Calls,
        front: *const Front,
        returns: *const Returns,
    ) void {
        assert(front.source.len <= std.math.maxInt(u32));
        assert(calls.nodes.count() <= calls.rows.count());

        if (front.language != .python) return;

        const semantic = switch (front.bindings()) {
            .python => |held| held,
            else => return,
        };

        for (semantic.reference_slice()) |reference| {
            if (reference.context != .store) continue;

            const node = front_module.python_assigned_function_of(front, reference.node) orelse
                continue;
            if (calls.row_of_node(node.index()) != null) continue;

            calls.function_push(front, returns, .{
                .binding = null,
                .name = reference.name,
                .node = node,
            }) catch |err| switch (err) {
                error.Truncated => {
                    calls.truncated.functions = true;
                    break;
                },
            };
        }
    }

    fn names_index(calls: *Calls, source: []const u8) void {
        assert(calls.names.empty());
        assert(source.len <= std.math.maxInt(u32));

        for (0..calls.rows.count()) |position| calls.names.push(@intCast(position));

        const named: Named = .{
            .functions = calls.rows.const_slice(),
            .language = calls.language_of(),
            .source = source,
        };

        std.sort.pdq(u32, calls.names.slice(), named, Named.less);

        assert(calls.names.count() == calls.rows.count());
    }

    pub fn names_start(calls: *const Calls, pair: *const TextPair) u32 {
        assert(pair.first.len > 0);
        assert(pair.second.len <= std.math.maxInt(u32));

        const bound: NameBound = .{
            .functions = calls.rows.const_slice(),
            .language = calls.language_of(),
            .name = pair.first,
            .source = pair.second,
        };

        const names = calls.names.const_slice();
        const first = std.sort.partitionPoint(u32, names, bound, NameBound.before);

        assert(first <= names.len);

        return @intCast(first);
    }

    fn nodes_index(calls: *Calls) void {
        assert(calls.nodes.empty());

        for (0..calls.rows.count()) |position| calls.nodes.push(@intCast(position));

        const rows = calls.rows.const_slice();

        std.sort.pdq(u32, calls.nodes.slice(), rows, node_less);

        assert(calls.nodes.count() == calls.rows.count());
    }

    pub fn normalized_of(calls: *const Calls, front: *const Front, held: *const Shape) ?Shape {
        const source = front.source;

        assert(held.spelled.end() <= source.len);
        assert(front.source.len <= std.math.maxInt(u32));

        const spelled = held.spelled.text(source);
        const file = calls.file_alias;

        if (!receives_itself(front.language, spelled)) {
            const resolves_python = front.language == .python and held.container == null;

            if (resolves_python) {
                const offset = held.spelled.offset;
                var resolved = held.*;

                resolved.container = resolve_python_class_at(front, held.spelled, offset);
                return resolved;
            }

            return held.*;
        }

        if (!names_a_type_of_itself(front.language, spelled)) return null;

        const outer = container_reference_enclosing(front, held.spelled.offset, file) orelse
            return null;

        const shape: Shape = .{
            .borrowed = held.borrowed,
            .container = outer.node,
            .coroutine = held.coroutine,
            .guard = held.guard,
            .outer = held.outer,
            .shared = held.shared,
            .spelled = outer.name,
        };

        return if (front.language == .rust) rust.itself_applied(front, shape) else shape;
    }

    fn rust_item_target_of(
        calls: *const Calls,
        front: *const Front,
        step: rust.ModuleStep,
        near: ?u32,
    ) ?u32 {
        assert(front.language == .rust);
        assert(step.name.len > 0);
        if (near) |module| assert(module < front.node_count());

        if (calls.rust_row_in_of(front, &.{
            .module_node = step.module,
            .name = step.name,
            .near = near,
        })) |row| return row;

        const index = rust.item_in(front, .{
            .from = step.from,
            .module = step.module,
            .name = step.name,
            .wanted = .value,
        }) orelse return null;
        return calls.row_of_binding(index);
    }

    fn rust_path_target_of(
        calls: *const Calls,
        front: *const Front,
        node: View,
        call: Call,
        method: []const u8,
    ) ?u32 {
        assert(front.language == .rust);
        assert(call.view.index() == node.index());
        assert(method.len > 0);

        const callee = call.callee() orelse return null;
        if (callee.rust.kind() != .expr_path) return null;

        const first = callee.rust.child_first() orelse return null;

        if (first.kind() != .path) {
            return calls.rust_qualified_target_of(
                front,
                &.{ .callee = callee, .node = node },
                method,
            );
        }

        if (rust_path_is_global(callee)) return null;

        var segments: [rust_path_segments_max]Span = undefined;
        const count = rust_path_segments_of(callee, &segments);
        if (count < 2) return null;

        const owner = segments[0 .. count - 1];
        const row = calls.rust_segments_target_of(front, node, owner, method) orelse return null;
        const is_concealed = rust.is_concealed(front, owner[0], calls.rows.get(row).node);

        return if (is_concealed) null else row;
    }

    fn rust_qualified_target_of(
        calls: *const Calls,
        front: *const Front,
        options: *const struct { callee: View, node: View },
        method: []const u8,
    ) ?u32 {
        const source = front.source;

        assert(front.language == .rust);
        assert(options.callee.rust.kind() == .expr_path);
        assert(options.node.index() < front.node_count());
        assert(method.len > 0);

        const qself_name = rust_qself_type_name(options.callee) orelse return null;
        const itself = receives_itself(.rust, qself_name.text(source));

        const name = if (itself)
            calls.container_span_at(options.node) orelse return null
        else
            qself_name;

        const trait = rust_qualified_trait_name(options.callee);
        const held = rust.container_unaliased_of(front, name).text(source);
        const implemented = if (itself) rust.unnamed_type_of(front, options.node) else null;

        if (implemented != null) {
            return calls.rust_row_in_of(front, &.{
                .held = held,
                .implemented = implemented,
                .name = method,
                .trait = trait,
            });
        }

        const generic = !itself and rust.is_parameter(front, name);
        const known = generic or rust.declared_type_of(front, name) != null;

        if (known) {
            return rust.declared_row_of(calls, front, &.{
                .method = method,
                .name = name,
                .trait = trait,
            });
        }

        const wanted: rust_expansion.Wanted = .at(front, qself_name);

        if (trait != null) {
            return calls.rust_row_in_of(front, &.{
                .held = held,
                .name = method,
                .trait = trait,
                .wanted = wanted,
            });
        }

        const module_node = rust_enclosing_module(options.node);
        const nearest = calls.rust_nearest_of(front, &.{
            .held = held,
            .module_node = module_node,
            .name = method,
            .near = module_node,
            .wanted = wanted,
        });
        if (nearest.count > 0) return nearest.row();
        return calls.method_position_of(&.{ .held = held, .name = method }, source);
    }

    fn rust_segments_target_of(
        calls: *const Calls,
        front: *const Front,
        node: View,
        prefix: []const Span,
        method: []const u8,
    ) ?u32 {
        const source = front.source;

        assert(front.language == .rust);
        assert(node.index() < front.node_count());
        assert(prefix.len > 0);
        assert(method.len > 0);

        const from = rust_enclosing_module(node);
        const root = rust_path_root_of(front, node, prefix) orelse return null;

        if (std.mem.eql(u8, prefix[0].text(source), "crate")) {
            const next = if (prefix.len > 1) prefix[1].text(source) else method;
            if (!rust.crate_holds(front, next)) return null;
        }

        var module_node = root.module_node;
        var index = root.count;
        var explicit_module = root.count > 0;
        var near: ?u32 = module_node;

        for (prefix[index..]) |segment| {
            const child_module = if (explicit_module)
                rust.module_named(front, &.{
                    .from = from,
                    .module = module_node,
                    .name = segment.text(source),
                })
            else
                rust.module_bound(front, segment);

            module_node = child_module orelse break;
            index += 1;
            explicit_module = true;
            near = null;
        }

        const remaining = prefix.len - index;
        if (remaining == 0) {
            const step: rust.ModuleStep = .{ .from = from, .module = module_node, .name = method };
            return calls.rust_item_target_of(front, step, near);
        }

        if (remaining != 1) return null;

        if (rust.declared_row_of(calls, front, &.{
            .method = method,
            .name = prefix[index],
        })) |row| return row;

        if (rust.is_parameter(front, prefix[index])) return null;

        return calls.rust_type_segment_target_of(
            front,
            node,
            &.{
                .explicit_module = explicit_module,
                .method = method,
                .module_node = module_node,
                .name = prefix[index],
                .near = near,
            },
        );
    }

    fn rust_type_segment_target_of(
        calls: *const Calls,
        front: *const Front,
        node: View,
        query: *const RustTypeSegmentQuery,
    ) ?u32 {
        const source = front.source;

        assert(front.language == .rust);
        assert(node.index() < front.node_count());
        assert(query.method.len > 0);
        assert(query.name.end() <= source.len);

        const wanted: rust_expansion.Wanted = .at(front, query.name);

        if (query.explicit_module) {
            return calls.rust_row_in_of(front, &.{
                .held = rust.container_unaliased_of(front, query.name).text(source),
                .module_node = query.module_node,
                .name = query.method,
                .near = query.near,
                .wanted = wanted,
            });
        }

        const itself = receives_itself(.rust, query.name.text(source));
        const enclosing = if (itself) calls.container_span_at(node) else query.name;
        const held = rust.container_unaliased_of(front, enclosing orelse return null).text(source);
        const implemented = if (itself) rust.unnamed_type_of(front, node) else null;

        if (implemented != null) {
            return calls.rust_row_in_of(front, &.{
                .held = held,
                .implemented = implemented,
                .name = query.method,
                .near = query.near,
            });
        }

        const nearest = calls.rust_nearest_of(front, &.{
            .held = held,
            .module_node = query.module_node,
            .name = query.method,
            .near = query.near,
            .wanted = wanted,
        });
        if (nearest.count > 0) return nearest.row();
        return calls.method_position_of(&.{ .held = held, .name = query.method }, source);
    }

    fn rust_row_in_of(calls: *const Calls, front: *const Front, query: *const RustRowQuery) ?u32 {
        assert(front.language == .rust);
        assert(query.name.len > 0);

        const nearest = calls.rust_nearest_of(front, query);
        return nearest.row();
    }

    fn rust_nearest_of(
        calls: *const Calls,
        front: *const Front,
        query: *const RustRowQuery,
    ) rust.Nearest {
        const source = front.source;

        assert(front.language == .rust);
        assert(query.name.len > 0);

        const rows = calls.rows.const_slice();
        const lookup: MemberLookup = .{ .held = query.held orelse "", .name = query.name };
        const implemented: ?rust_expansion.Wanted = if (query.implemented) |span|
            rust.implemented_wanted_of(front, span)
        else
            null;
        var nearest: rust.Nearest = .{
            .module = query.near,
            .wanted = implemented orelse query.wanted,
        };

        for (calls.candidates_of(front, &lookup)) |position| {
            if (nearest.full()) break;

            const function = &rows[position];
            const pair: TextPair = .{ .first = function.name.text(source), .second = query.name };
            if (!names_equal(.rust, &pair)) break;
            if (!rust_row_matches(front, function, query)) continue;

            nearest.add(front, rust.Reached.of(front, function, position) orelse continue);
        }

        return nearest;
    }

    pub fn owner_of(calls: *const Calls, view: View) ?View {
        assert(view.index() < view.node_count());

        const above = view.parent() orelse return null;
        const owner = calls.enclosures.owner_at(above.index()) orelse return null;

        assert(owner < view.index());

        switch (view) {
            inline else => |held, tag| return @unionInit(View, @tagName(tag), held.at(owner)),
        }
    }

    fn path_shape_of(calls: *const Calls, front: *const Front, span: Span, position: u32) ?Shape {
        assert(span.end() <= front.source.len);
        assert(front.source.len <= std.math.maxInt(u32));
        assert(position < std.math.maxInt(u32));

        const root = Root.of(front, span) orelse return null;
        const base = calls.root_shape_of(front, &root) orelse
            calls.bound_shape_of(front, root.name()) orelse return null;

        return calls.rooted_shape_of(front, &root, &.{ .position = position, .shape = base });
    }

    fn receiver_returns_collect(calls: *Calls, front: *const Front, receiver: []const u8) void {
        const source = front.source;

        assert(receiver.len > 0);
        assert(front.source.len <= std.math.maxInt(u32));

        const rows = calls.rows.slice();

        calls.marks.clear();

        for (0..rows.len) |_| calls.marks.push(false);

        const refused = calls.marks.slice();

        for (front.nodes_of(.@"return")) |position| {
            const statement = front.view(position) orelse continue;
            if (returns_receiver(statement, &.{ .first = receiver, .second = source })) continue;

            const owner = calls.owner_of(statement) orelse continue;
            const row = calls.row_of_node(owner.index()) orelse continue;

            refused[row] = true;
        }

        for (rows, refused) |*function, refusing| {
            if (refusing) continue;
            if (function.container == null) continue;
            if (!ends_returning_receiver(front, function, receiver)) continue;

            function.returned = function.container;
            function.returned_node = function.container_node;
        }

        assert(calls.marks.count() == rows.len);
    }

    fn result_shape_of(
        calls: *const Calls,
        front: *const Front,
        function: *const Function,
        position: u32,
    ) ?Shape {
        const source = front.source;

        assert(function.node < front.node_count());
        assert(front.source.len == calls.source.len);
        assert(position < std.math.maxInt(u32));

        const is_coro = (front.language == .python or javascript.is_script(front.language)) and
            function.is_async;

        if (function.returned) |container| {
            return returned_shape_of(front, function, container, position, is_coro);
        }

        const node = front.view(function.node) orelse return null;
        const declared = node.as_function() orelse return null;
        const returns = declared.returns() orelse return null;
        const spelled = result_at(returns, position) orelse return null;
        var shape = shape_of_type(front, spelled.span()) orelse return null;
        const text = shape.spelled.text(source);

        if (is_coro) shape.coroutine = true;

        if (!names_a_type_of_itself(front.language, text)) return shape;

        const returned = self_returned_shape(front.language, function, &shape) orelse return null;
        return if (front.language == .rust) rust.itself_applied(front, returned) else returned;
    }

    fn returned_shape_of(
        front: *const Front,
        function: *const Function,
        container: Span,
        position: u32,
        is_coro: bool,
    ) ?Shape {
        assert(function.node < front.node_count());
        assert(container.end() <= front.source.len);

        if (position != 0) return null;

        const access: javascript.MemberAccess = if (javascript.is_script(front.language)) blk: {
            const fn_node = front.view(function.node) orelse break :blk .instance;
            break :blk if (javascript.is_static_row(front, fn_node)) .static else .instance;
        } else .any;

        return .{
            .access = access,
            .container = function.returned_node,
            .coroutine = is_coro,
            .spelled = container,
        };
    }

    fn self_returned_shape(
        language: Language,
        function: *const Function,
        shape: *const Shape,
    ) ?Shape {
        assert(shape.spelled.length > 0);
        assert(function.name.length <= std.math.maxInt(u32) - function.name.offset);

        var updated = shape.*;

        if (function.container) |container| {
            updated.spelled = container;
            updated.container = function.container_node;
            return updated;
        }

        if (javascript.is_script(language)) {
            if (function.container_node) |cnode| {
                updated.anonymous = true;
                updated.container = cnode;
                return updated;
            }
        }

        return null;
    }

    fn returned_collect(calls: *Calls, front: *const Front) void {
        assert(calls.nodes.count() == calls.rows.count());
        assert(front.source.len <= std.math.maxInt(u32));

        const receiver: []const u8 = switch (front.language) {
            .javascript, .typescript => "this",
            .python => "self",
            .css, .go, .markup, .odin, .rust, .zig => "",
        };

        if (receiver.len > 0) return calls.receiver_returns_collect(front, receiver);
        if (front.language != .zig) return;

        calls.zig_returned_collect(front);
    }

    fn zig_returned_collect(calls: *Calls, front: *const Front) void {
        assert(front.language == .zig);
        assert(front.source.len <= std.math.maxInt(u32));

        if (front.bindings() == .empty) return;

        for (calls.rows.slice()) |*row| {
            if (!row.@"comptime") continue;

            const function = front.view(row.node) orelse continue;
            const node = zig.container_returned_by(front, function.zig) orelse continue;
            if (node == 0) continue;

            const container = front.view(node) orelse continue;

            row.returned = container_name_of(front, container) orelse continue;
            row.returned_node = node;
        }
    }

    pub fn root_shape_of(calls: *const Calls, front: *const Front, root: *const Root) ?Shape {
        assert(root.span.end() <= front.source.len);
        assert(root.chain.count <= inference_depth_max);

        const within = root.chain.within(root.span.end());
        if (calls.base_shape_of(front, &root.chain.deepest, within)) |shape| return shape;
        return calls.element_type_of(front, root.name());
    }

    pub fn rooted_shape_of(
        calls: *const Calls,
        front: *const Front,
        root: *const Root,
        base: *const struct { position: u32 = 0, shape: Shape },
    ) ?Shape {
        assert(root.span.end() <= front.source.len);
        assert(base.position < std.math.maxInt(u32));
        assert(base.shape.spelled.end() <= front.source.len);

        const access: Access = .{
            .head = root.head,
            .position = base.position,
            .resolved = calls.chain_apply(front, &root.chain, &base.shape) orelse return null,
            .span = root.span,
        };

        return calls.fields_walk(front, &access);
    }

    pub fn row_of_binding(calls: *const Calls, binding: u32) ?u32 {
        assert(binding < std.math.maxInt(u32));

        const rows = calls.rows.const_slice();
        const first = std.sort.partitionPoint(Function, rows, binding, binding_before);

        assert(first <= rows.len);

        if (first == rows.len) return null;
        if (rows[first].binding != binding) return null;

        assert(first < rows.len);

        assert(binding < std.math.maxInt(u32));

        return @intCast(first);
    }

    pub fn row_of_node(calls: *const Calls, node: u32) ?u32 {
        assert(node < std.math.maxInt(u32));

        const rows = calls.rows.const_slice();
        const nodes = calls.nodes.const_slice();
        const bound: NodeBound = .{ .functions = rows, .node = node };
        const first = std.sort.partitionPoint(u32, nodes, bound, NodeBound.before);

        assert(first <= nodes.len);

        if (first == nodes.len) return null;

        const position = nodes[first];

        assert(position < rows.len);

        if (rows[position].node != node) return null;
        return position;
    }

    fn target_row_of(
        calls: *const Calls,
        front: *const Front,
        reference_index: u32,
        reference: *const Reference,
    ) ?u32 {
        assert(reference_index < front.bindings().reference_count());
        assert(!reference.is_store);

        const binding = reference.declared().?;
        if (front.language != .python) return calls.row_of_binding(binding);

        const semantic = switch (front.bindings()) {
            .python => |held| held,
            else => return calls.row_of_binding(binding),
        };

        var nodes: [python_targets_max]u32 = undefined;
        const count = front_module.python_call_targets(front, semantic, reference_index, &nodes);
        if (count == 0) return null;

        return calls.row_of_node(nodes[0]);
    }

    fn step_apply(calls: *const Calls, front: *const Front, walk: *Walk, index: u32) bool {
        const source = front.source;
        const tokens = front.tokens();

        assert(index < tokens.len);
        assert(walk.end <= source.len);

        const token = tokens[index];

        if (front.language == .python) {
            if (token.is_punctuation(.paren_close)) {
                return python_prefix_close(front, walk, .group);
            }

            if (!python_is_chained(token)) return false;
        }

        if (walk.held.coroutine) return false;

        if (token.is_punctuation(.paren_open)) return false;

        if (token.is_punctuation(.bracket_open)) {
            const close = group_close_of(
                tokens,
                .{ .end = walk.end, .start = index },
            ) orelse return false;
            const group: Group = .{ .close = close, .open = index };

            walk.held = calls.element_shape_of(front, &walk.held, group) orelse return false;
            walk.resume_at = close + 1;

            return true;
        }

        const unwraps = front.language == .rust and std.mem.eql(u8, token.text(source), "?");

        if (unwraps) {
            walk.held = unwrapped_shape_of(front, &walk.held) orelse return false;
            return true;
        }

        if (rust.generics_close_of(front, .{ .end = walk.end, .position = index })) |close| {
            const range: TokenRange = .{ .end = tokens[close].end(), .start = index };

            walk.held = rust.argued_of(front, walk.held, range);
            walk.resume_at = close + 1;

            if (rust.is_declared(front, walk.held.spelled)) return true;
            return rust.declared_type_of(front, walk.held.spelled) != null;
        }

        const steps = token.kind == .identifier or token.kind == .number;
        if (!steps) return true;

        const name = token.text(source);
        const numbered = front.language == .rust and token.kind == .number;

        if (numbered) {
            walk.held = rust_pattern.numbered_in(calls, front, walk.held, name) orelse return false;
            return true;
        }

        const open = call_open_of(front, .{ .end = walk.end, .name = index }) orelse {
            return calls.step_member_apply(front, walk, name);
        };

        return calls.step_call_apply(front, walk, open, name);
    }

    fn step_member_apply(
        calls: *const Calls,
        front: *const Front,
        walk: *Walk,
        name: []const u8,
    ) bool {
        const source = front.source;

        assert(name.len > 0);
        assert(front.source.len <= std.math.maxInt(u32));

        const normal = calls.normalized_of(front, &walk.held) orelse return false;
        const outer = if (front.language == .rust) rust.resolved_of(front, normal) else normal;
        const outer_name = outer.spelled.text(source);
        var member: MemberLookup = .{
            .container_node = outer.container,
            .held = outer_name,
            .identity = if (front.language == .rust) .of(front, outer.spelled) else .anywhere,
            .name = name,
        };

        if (calls.field_type_in(front, &member)) |found| {
            walk.held = fielded_of(front, &.{ .field = found, .holder = outer });
            return true;
        }

        if (member.identity.widened()) |identity| {
            member.identity = identity;

            const found = calls.field_type_in(front, &member) orelse return false;

            walk.held = fielded_of(front, &.{ .field = found, .holder = outer });
            return true;
        }

        if (front.language == .python) {
            if (python_nested_class_of(front, &member)) |found| {
                walk.held = found;
                return true;
            }
        }

        return false;
    }

    fn step_call_apply(
        calls: *const Calls,
        front: *const Front,
        walk: *Walk,
        open: u32,
        name: []const u8,
    ) bool {
        const tokens = front.tokens();

        assert(open < tokens.len);
        assert(tokens[open].is_punctuation(.paren_open));
        assert(name.len > 0);

        const close = group_close_of(tokens, .{ .end = walk.end, .start = open }) orelse
            return false;
        const last = tokens[close].end() == walk.end;
        const position = if (last) walk.position else 0;
        const is_python_collection = front.language == .python and walk.held.indexed and
            walk.held.element != null;

        var next: ?Shape = if (is_python_collection)
            python_collection_call_shape(front, &walk.held, name, position)
        else
            null;

        if (next == null) {
            const outer = calls.normalized_of(front, &walk.held) orelse return false;

            next = calls.step_call_result_of(front, &.{
                .close = close,
                .index = open,
                .name = name,
                .outer = outer,
                .position = position,
                .raw = walk.held,
            });
        }

        walk.held = next orelse return false;
        walk.resume_at = close + 1;
        if (last) walk.placed = true;
        return true;
    }

    fn step_call_result_of(calls: *const Calls, front: *const Front, step: *const CallStep) ?Shape {
        const source = front.source;

        assert(step.name.len > 0);
        assert(step.index < step.close);

        const outer = step.outer;
        const outer_name = outer.spelled.text(source);
        const member: MemberLookup = .{
            .container_node = outer.container,
            .held = outer_name,
            .name = step.name,
        };

        if (front.language == .rust) {
            const sent: rust.MethodCall = .{
                .name = step.name,
                .offset = front.tokens()[step.index].offset,
            };

            switch (rust.dispatch_of(calls, front, outer, &sent)) {
                .inner => {},
                .row => |row| {
                    const function = &calls.rows.const_slice()[row];
                    const result = calls.result_shape_of(front, function, step.position) orelse
                        return null;

                    return rust.itself_held(front, function.node, .{
                        .held = outer,
                        .result = result,
                    });
                },
                .wrapper => |shape| return if (step.position == 0) shape else null,
            }
        }

        if (calls.method_position_in(front, &member)) |row| {
            const function = &calls.rows.const_slice()[row];
            return calls.result_shape_of(front, function, step.position);
        }

        if (step.position == 0) {
            if (front.language == .python) {
                return python_nested_class_of(front, &member);
            }

            if (front.language == .rust) {
                if (rust_step_call_shape_of(front, step)) |shape| return shape;
            }
        }

        if (!scan.word_in(&result_unwraps, step.name)) return null;
        return unwrapped_shape_of(front, &step.raw);
    }

    fn super_shape_of(calls: *const Calls, front: *const Front, super: *const SuperCall) ?Shape {
        const source = front.source;

        assert(front.language == .python);
        assert(super.offset < source.len);
        assert(super.close < front.tokens().len);
        if (super.call_node) |held| assert(held.index() < front.node_count());

        const start_class = python_super_class_of(
            front,
            .{ .end = super.close, .start = super.offset },
        ) orelse return null;
        const ancestors = python_ancestors_of(front, start_class);
        if (ancestors.count == 0) return null;

        const method_name: ?[]const u8 = if (super.call_node) |held_call| blk: {
            const parsed = held_call.as_call() orelse break :blk null;
            const position = parsed.name_token() orelse break :blk null;
            break :blk front.tokens()[position].text(source);
        } else null;

        if (method_name) |method| {
            for (ancestors.nodes[0..ancestors.count]) |base_node| {
                const base_view = front.view(base_node) orelse continue;
                const base_name = container_name_of(front, base_view) orelse continue;
                const lookup: MemberLookup = .{
                    .container_node = base_node,
                    .held = base_name.text(source),
                    .name = method,
                };

                if (calls.method_direct_in(front, &lookup) != null) {
                    return Shape.with_container(base_name, base_node);
                }
            }
        }

        const view_first = front.view(ancestors.nodes[0]) orelse return null;
        const name_first = container_name_of(front, view_first) orelse return null;
        return Shape.with_container(name_first, ancestors.nodes[0]);
    }

    fn simple_expression_shape_of(
        calls: *const Calls,
        front: *const Front,
        expression: View,
        position: u32,
    ) ?Shape {
        assert(expression.index() < front.node_count());
        assert(position < std.math.maxInt(u32));

        const held = expression_unwrapped_of(front, expression);

        if (calls.path_shape_of(front, held.span(), position)) |shape| return shape;

        const try_literal = position == 0 and front.language == .python;

        return if (try_literal) calls.list_literal_shape_of(front, held) else null;
    }

    fn expression_shape_of(
        calls: *const Calls,
        front: *const Front,
        expression: View,
        position: u32,
    ) ?Shape {
        assert(expression.index() < front.node_count());
        assert(position < std.math.maxInt(u32));

        if (javascript.is_script(front.language)) {
            if (position != 0) return null;
            return javascript.expression_shape_of(calls, front, expression);
        }

        const held = expression_unwrapped_of(front, expression);

        if (calls.simple_expression_shape_of(front, held, position)) |shape| return shape;
        if (position != 0) return null;
        if (calls.branch_expression_shape_of(front, held)) |shape| return shape;

        const span = held.span();
        const head = walk_head_of(front, span) orelse return null;
        const base = calls.complex_binding_shape_of(front, head.name) orelse return null;
        const access: Access = .{ .head = head, .position = 0, .resolved = base, .span = span };
        return calls.fields_walk(front, &access);
    }

    fn complex_binding_shape_of(calls: *const Calls, front: *const Front, name: Span) ?Shape {
        assert(name.end() <= front.source.len);
        assert(front.source.len == calls.source.len);

        var name_current = name;

        for (0..inference_depth_max) |_| {
            const bound = declaring_view_of(front, name_current) orelse return null;
            const valued = bound_value_of(front, &bound) orelse return null;
            if (valued.position != 0) return null;

            const value = expression_unwrapped_of(front, valued.value);

            if (calls.simple_expression_shape_of(front, value, 0)) |shape| return shape;
            if (calls.branch_expression_shape_of(front, value)) |shape| return shape;

            const head_next = walk_head_of(front, value.span()) orelse return null;

            if (head_next.name.end() != value.span().end()) return null;

            if (front.language == .python) {
                if (head_next.name.offset != value.span().offset) return null;
            }

            name_current = head_next.name;
        }

        return null;
    }

    fn branch_expression_shape_of(
        calls: *const Calls,
        front: *const Front,
        expression: View,
    ) ?Shape {
        const source = front.source;

        assert(expression.index() < front.node_count());
        assert(source.len == calls.source.len);

        var work: [branch_work_max]View = undefined;
        var count: u32 = 0;

        if (!branch_children_push(front, expression, &work, &count)) return null;

        var agreed: ?Shape = null;
        var index: u32 = 0;

        for (0..branch_work_max) |_| {
            if (index >= count) break;

            const item = expression_unwrapped_of(front, work[index]);
            index += 1;

            if (is_diverging_or_null(front, item)) continue;
            if (branch_children_push(front, item, &work, &count)) continue;

            const shape = calls.simple_expression_shape_of(front, item, 0) orelse continue;
            if (shape.coroutine) continue;

            if (agreed) |seen| {
                if (!shapes_agree(&.{ .left = seen, .right = shape }, source)) return null;
            } else {
                agreed = shape;
            }
        }

        return agreed;
    }

    fn receiver_shape_of(calls: *const Calls, front: *const Front, pair: *const ViewPair) ?Shape {
        assert(std.meta.activeTag(pair.second) == std.meta.activeTag(pair.first));
        assert(front.source.len == calls.source.len);

        const receiver = pair.second;

        if (javascript.is_script(front.language)) {
            return javascript.receiver_shape_of(calls, front, receiver);
        }

        if (front.language == .python) {
            if (calls.is_isinstance_subject(front, receiver)) {
                if (python_isinstance_narrowing(front, receiver)) |narrowed| {
                    return calls.normalized_of(front, &narrowed);
                }
            }

            const unwrapped = expression_unwrapped_of(front, receiver);

            if (python_super_call_close(front, unwrapped)) |close| {
                return calls.super_shape_of(front, &.{
                    .call_node = pair.first,
                    .close = close,
                    .offset = unwrapped.span().offset,
                });
            }
        }

        if (front.language == .go) {
            return go_receiver.shape_of(calls, front, receiver);
        }

        const shape = calls.expression_shape_of(front, receiver, 0) orelse return null;
        if (shape.coroutine) return null;
        return shape;
    }

    fn is_isinstance_subject(calls: *const Calls, front: *const Front, receiver: View) bool {
        assert(front.language == .python);
        assert(receiver.index() < front.node_count());

        const subjects = calls.subjects.const_slice();
        if (calls.subjects.full()) return true;

        const target = expression_unwrapped_of(front, receiver).span().text(front.source);
        const text: SubjectText = .{
            .source = front.source,
            .text = scan.trim_ascii(target),
        };
        const first = std.sort.partitionPoint(Span, subjects, text, SubjectText.precedes);
        if (first == subjects.len) return false;

        return std.mem.eql(u8, subjects[first].text(front.source), text.text);
    }

    fn spines_begin(calls: *Calls, front: *const Front) void {
        assert(calls.nodes.count() == calls.rows.count());
        assert(front.outcome != null);

        if (!javascript.is_script(front.language)) return;

        calls.spines.begin(front.node_count());
    }

    fn subjects_collect(calls: *Calls, front: *const Front) void {
        assert(front.language == .python);
        assert(calls.subjects.empty());

        const tokens = front.tokens();

        for (front.nodes_of(.call)) |position| {
            if (calls.subjects.full()) return;

            const node = front.view(position) orelse continue;
            const call = node.as_call() orelse continue;
            const name = call.name_token() orelse continue;

            assert(name < tokens.len);

            if (!std.mem.eql(u8, tokens[name].text(front.source), "isinstance")) continue;

            var arguments = call.arguments();
            const subject = arguments.next() orelse continue;

            calls.subjects.push(python_span_trim(
                expression_unwrapped_of(front, subject).span(),
                front.source,
            ));
        }

        sort.unstable(
            Span,
            calls.subjects.slice(),
            []const u8,
            front.source,
            SubjectText.before,
        );
    }

    fn tables_clear(calls: *Calls) void {
        calls.aliases.clear();
        calls.class_aliases.clear();
        calls.classes.clear();
        calls.concretes.clear();
        calls.edges.clear();
        calls.fields.clear();
        calls.members_alias.clear();
        calls.members_field.clear();
        calls.members_function.clear();
        calls.members_promoted.clear();
        calls.names.clear();
        calls.narrowings.clear();
        calls.nodes.clear();
        calls.primaries.clear();
        calls.results.clear();
        calls.rows.clear();
        calls.rust.clear();
        calls.spines.clear();
        calls.subjects.clear();
        calls.trail.clear();

        assert(calls.edges.empty());
        assert(calls.rows.empty());
    }

    fn trail_extend(
        calls: *const Calls,
        front: *const Front,
        walk: *const Walk,
        options: struct { index_next: u32, round: u32 },
    ) void {
        const tokens = front.tokens();
        const resume_at = @max(walk.resume_at, options.index_next);

        assert(options.index_next <= tokens.len);
        assert(walk.prefix_end < resume_at);

        const is_called = resume_at < tokens.len and tokens[resume_at].is_punctuation(.paren_open);
        if (is_called) return;

        calls.trail.push(options.round, .{
            .held = walk.held,
            .prefix_end = walk.prefix_end,
            .resume_at = resume_at,
        });
    }

    fn trail_follow(calls: *const Calls, front: *const Front, walk: *Walk) u32 {
        assert(walk.placed);
        assert(walk.prefix_end < walk.resume_at);

        const round = calls.trail.begin(walk.prefix_end, walk.held);
        const stop = stream.index_starting_from(Token, front.tokens(), walk.end);

        if (calls.trail.within(stop)) |step| {
            assert(step.resume_at > walk.prefix_end);

            walk.held = step.held;
            walk.prefix_end = step.prefix_end;
            walk.resume_at = step.resume_at;
        }

        return round;
    }

    fn values_mark(calls: *Calls, front: *const Front, returns: *const Returns) void {
        const source = front.source;

        if (returns.spelled) return;
        assert(front.source.len <= std.math.maxInt(u32));

        const rows = calls.rows.slice();

        assert(calls.nodes.count() == rows.len);

        for (front.nodes_of(.@"return")) |position| {
            const statement = front.view(position) orelse continue;
            if (!returns_something(statement, source, returns.nothing_words)) continue;

            const owner = calls.owner_of(statement) orelse continue;
            const row = calls.row_of_node(owner.index()) orelse continue;
            const function = owner.as_function().?;
            if (function.returns_span() != null) continue;

            assert(row < rows.len);

            rows[row].value = true;
        }

        if (javascript.is_script(front.language)) {
            javascript.values_mark(calls, front, returns);
        }
    }

    pub fn init(
        calls: *Calls,
        gpa: std.mem.Allocator,
        capacity: Capacity,
    ) std.mem.Allocator.Error!void {
        assert(capacity.edge_count_max > 0);
        assert(capacity.function_count_max > 0);
        assert(capacity.node_count_max > 0);

        calls.aliases = try .init(gpa, capacity.function_count_max);
        errdefer calls.aliases.deinit(gpa);

        calls.class_aliases = try .init(gpa, capacity.function_count_max);
        errdefer calls.class_aliases.deinit(gpa);

        calls.classes = try .init(gpa, capacity.node_count_max);
        errdefer calls.classes.deinit(gpa);

        calls.concretes = try .init(gpa, capacity.function_count_max);
        errdefer calls.concretes.deinit(gpa);

        calls.subjects = try .init(gpa, capacity.function_count_max);
        errdefer calls.subjects.deinit(gpa);

        calls.edges = try .init(gpa, capacity.edge_count_max);
        errdefer calls.edges.deinit(gpa);

        calls.enclosures = try .init(gpa, capacity.node_count_max);
        errdefer calls.enclosures.deinit(gpa);

        calls.fields = try .init(gpa, capacity.function_count_max);
        errdefer calls.fields.deinit(gpa);

        calls.rows = try .init(gpa, capacity.function_count_max);
        errdefer calls.rows.deinit(gpa);

        calls.marks = try .init(gpa, capacity.function_count_max);
        errdefer calls.marks.deinit(gpa);

        try calls.members_init(gpa, &capacity);
        errdefer calls.members_deinit(gpa);

        calls.names = try .init(gpa, capacity.function_count_max);
        errdefer calls.names.deinit(gpa);

        calls.narrowings = try .init(gpa, capacity.function_count_max);
        errdefer calls.narrowings.deinit(gpa);

        calls.nodes = try .init(gpa, capacity.function_count_max);
        errdefer calls.nodes.deinit(gpa);

        calls.primaries = try .init(gpa, capacity.function_count_max);
        errdefer calls.primaries.deinit(gpa);

        calls.spines = try .create(gpa, capacity.node_count_max);
        errdefer calls.spines.destroy(gpa);

        calls.rust = try .init(gpa, capacity);
        errdefer calls.rust.deinit(gpa);

        calls.trail = try .create(gpa);
        errdefer calls.trail.destroy(gpa);

        calls.scratch = try .init(gpa, capacity.function_count_max);

        calls.front_forget();

        assert(calls.rows.empty());
        assert(calls.scratch.capacity() == capacity.function_count_max);
    }

    pub fn deinit(calls: *Calls, gpa: std.mem.Allocator) void {
        assert(calls.names.capacity() == calls.rows.capacity());
        assert(calls.nodes.capacity() == calls.rows.capacity());

        calls.scratch.deinit(gpa);
        calls.trail.destroy(gpa);
        calls.rust.deinit(gpa);
        calls.spines.destroy(gpa);
        calls.primaries.deinit(gpa);
        calls.nodes.deinit(gpa);
        calls.narrowings.deinit(gpa);
        calls.names.deinit(gpa);
        calls.members_deinit(gpa);
        calls.marks.deinit(gpa);
        calls.rows.deinit(gpa);
        calls.fields.deinit(gpa);
        calls.enclosures.deinit(gpa);
        calls.edges.deinit(gpa);
        calls.subjects.deinit(gpa);
        calls.concretes.deinit(gpa);
        calls.classes.deinit(gpa);
        calls.class_aliases.deinit(gpa);
        calls.aliases.deinit(gpa);
        calls.* = undefined;
    }

    pub fn build(calls: *Calls, front: *const Front, returns: *const Returns) void {
        const source = front.source;

        assert(source.len <= std.math.maxInt(u32));
        assert(front.outcome != null);

        calls.tables_clear();
        calls.file_alias = file_alias_of(front);
        calls.front = front;
        calls.front_builds = front.builds;
        calls.source = source;
        calls.truncated = .{};

        calls.enclosures.begin(front);
        calls.functions_collect(front, returns);
        calls.nodes_index();
        calls.enclosures.rows_mark(calls, front);

        if (javascript.is_script(front.language)) {
            javascript.concretes_index(calls, front);
            javascript.overloads_mark(calls, front);
        }

        calls.names_index(source);

        if (javascript.is_script(front.language)) {
            calls.classes.build(front);
            javascript.primaries_collect(calls, front);
            javascript.narrowings_collect(calls, front);
        }

        calls.members_index(front);

        if (front.language == .python) {
            calls.class_aliases_collect(front);
            calls.subjects_collect(front);
        }

        if (front.language == .rust) {
            calls.rust.traits = rust.traits_imported(front);
            rust.markers_collect(calls, front);
            rust.members_collect(calls, front);
            rust.wrapped_collect(calls, front);
        }

        calls.returned_collect(front);
        calls.values_mark(front, returns);
        calls.edges_collect(front);
        calls.aliases_collect(front);
        calls.trail.clear();
        calls.cycles_mark();
        calls.spines_begin(front);

        assert(calls.names.count() == calls.rows.count());
        assert(calls.nodes.count() == calls.rows.count());
        if (calls.truncated.edges) assert(calls.edges.full());
    }

    pub fn alias_of(calls: *const Calls, name: []const u8) ?Span {
        assert(name.len <= std.math.maxInt(u32));

        const source = calls.source;
        const language = calls.language_of();
        if (name.len == 0) return null;

        assert(source.len <= std.math.maxInt(u32));

        var held = calls.members_alias.rows_of(.named(.{ .language = language, .name = name }));

        for (0..calls.aliases.count() + 1) |_| {
            const alias = calls.aliases.get(held.next() orelse return null);

            if (names_equal(language, &.{ .first = alias.name.text(source), .second = name })) {
                assert(alias.target.end() <= source.len);

                return alias.target;
            }
        }

        return null;
    }

    pub fn edges_of(calls: *const Calls, function: *const Function) []const Edge {
        const start = function.edge_start;
        const stop = start + function.edge_count;

        assert(stop <= calls.edges.count());

        const edges = calls.edges.const_slice()[start..stop];

        for (edges) |edge| assert(edge.target < calls.rows.count());

        return edges;
    }

    fn front_forget(calls: *Calls) void {
        calls.file_alias = null;
        calls.front = null;
        calls.front_builds = 0;
        calls.source = &.{};
        calls.truncated = .{};

        assert(!calls.truncated.any());
        assert(calls.source.len == 0);
    }

    fn front_of(calls: *const Calls) *const Front {
        const front = calls.front.?;

        assert(front.builds == calls.front_builds);

        return front;
    }

    pub fn fields_held(calls: *const Calls, query: *const MethodQuery) []const Field {
        assert(query.held.len > 0);
        assert(query.name.len > 0);

        return calls.fields_bound(&.{
            .held = query.held,
            .language = calls.language_of(),
            .name = query.name,
            .source = calls.source,
        });
    }

    pub fn fields_named(calls: *const Calls, name: []const u8) []const Field {
        assert(name.len > 0);
        assert(calls.fields.count() <= calls.fields.capacity());

        return calls.fields_bound(&.{
            .held = null,
            .language = calls.language_of(),
            .name = name,
            .source = calls.source,
        });
    }

    pub fn function_at(calls: *const Calls, node: u32) ?*const Function {
        assert(node < std.math.maxInt(u32));
        assert(calls.nodes.count() == calls.rows.count());

        const position = calls.row_of_node(node) orelse return null;
        const function = &calls.rows.const_slice()[position];

        assert(function.node == node);

        return function;
    }

    pub fn function_of(calls: *const Calls, name: []const u8) ?*const Function {
        const source = calls.source;
        const language = calls.language_of();

        if (name.len == 0) return null;

        const first = calls.names_start(&.{ .first = name, .second = source });
        if (first == calls.names.count()) return null;

        const function = &calls.rows.const_slice()[calls.names.get(first)];
        const pair: TextPair = .{ .first = function.name.text(source), .second = name };

        return if (names_equal(language, &pair)) function else null;
    }

    pub fn functions(calls: *const Calls) []const Function {
        const held = calls.rows.const_slice();

        assert(held.len <= calls.rows.capacity());
        assert(calls.names.count() <= held.len);

        return held;
    }

    pub fn is_truncated(calls: *const Calls) bool {
        assert(calls.rows.count() <= calls.rows.capacity());
        assert(calls.edges.count() <= calls.edges.capacity());

        return calls.truncated.any();
    }

    pub fn method_of(calls: *const Calls, query: *const MethodQuery) ?*const Function {
        assert(query.held.len <= std.math.maxInt(u32));
        assert(query.name.len <= std.math.maxInt(u32));

        const source = calls.source;
        const language = calls.language_of();
        const lookup: MemberLookup = .{ .held = query.held, .name = query.name };
        const position = if (language == .zig)
            calls.zig_method_position_of(&lookup) orelse return null
        else
            calls.method_position_of(&lookup, source) orelse return null;

        const function = &calls.rows.const_slice()[position];
        const pair: TextPair = .{ .first = function.name.text(source), .second = query.name };
        if (!names_equal(language, &pair)) return null;

        assert(function.container != null or language == .python);

        return function;
    }

    pub fn method_targets_of(
        calls: *const Calls,
        call: View,
        out: *[method_targets_max]*const Function,
    ) []const *const Function {
        const front = calls.front_of();

        assert(javascript.is_script(front.language));
        assert(call.index() < front.node_count());

        var positions: [method_targets_max]u32 = undefined;
        const found = javascript.method_rows_of(calls, front, call, &positions);
        const rows = calls.rows.const_slice();

        for (found, 0..) |position, index| out[index] = &rows[position];

        return out[0..found.len];
    }

    pub fn methods_in(calls: *const Calls, owner: *const Methods.Owner, name: []const u8) Methods {
        assert(name.len > 0);
        assert(name.len <= std.math.maxInt(u32));

        const member: Members.Member = .{ .language = calls.language_of(), .name = name };

        const key: Members.Key = switch (owner.*) {
            .container => |node| .within(member, node),
            .name => |text| .held_by(member, text),
        };

        return .{
            .calls = calls,
            .name = name,
            .owner = owner.*,
            .rows = calls.members_function.rows_of(key),
        };
    }

    pub fn receiver_type_of(calls: *const Calls, query: *const ReceiverQuery) ?[]const u8 {
        assert(std.meta.activeTag(query.receiver) == std.meta.activeTag(query.node));

        const front = calls.front_of();
        const source = calls.source;

        if (front.language == .zig) return calls.zig_receiver_type_of(front, query.receiver);

        const shape = calls.receiver_shape_of(front, &.{
            .first = query.node,
            .second = query.receiver,
        }) orelse return null;

        if (shape.anonymous) return null;

        assert(shape.spelled.end() <= source.len);

        return shape.spelled.text(source);
    }

    fn zig_method_position_of(calls: *const Calls, lookup: *const MemberLookup) ?u32 {
        assert(calls.language_of() == .zig);
        assert(lookup.container_node == null);

        if (lookup.held.len == 0) return null;
        if (lookup.name.len == 0) return null;

        const offset = calls.source_offset_of(lookup.held) orelse
            return calls.method_position_of(lookup, calls.source);
        const front = calls.front_of();
        const held: Span = .{ .length = @intCast(lookup.held.len), .offset = offset };

        if (calls.zig_method_held_at(held, lookup.name)) |position| return position;

        const bindings = front.bindings();
        const index = bindings.reference_bound_named(held) orelse {
            if (calls.names_a_row_container(held)) return null;
            return calls.method_position_of(lookup, calls.source);
        };

        const named = front.view(bindings.reference_at(index).node) orelse return null;
        const container = zig.container_of(front, named.zig).node orelse return null;

        return calls.method_direct_in(front, &.{
            .container_node = container,
            .held = lookup.held,
            .name = lookup.name,
        });
    }

    fn zig_method_held_at(calls: *const Calls, held: Span, name: []const u8) ?u32 {
        assert(name.len > 0);
        assert(held.end() <= calls.source.len);

        const member: Members.Member = .{ .language = .zig, .name = name };
        const source = calls.source;
        const rows = calls.rows.const_slice();
        var candidates = calls.members_function.rows_of(.within_span(member, held.offset));
        var found: ?u32 = null;

        for (0..rows.len + 1) |_| {
            const position = candidates.next() orelse break;
            const function = &rows[position];
            const pair: TextPair = .{ .first = function.name.text(source), .second = name };
            if (!names_equal(.zig, &pair)) continue;

            const container = function.container orelse continue;
            if (container.offset != held.offset) continue;
            if (container.length != held.length) continue;
            if (found != null) return null;

            found = position;
        }

        return found;
    }

    fn names_a_row_container(calls: *const Calls, held: Span) bool {
        assert(calls.language_of() == .zig);
        assert(held.length > 0);
        assert(held.end() <= calls.source.len);

        const rows = calls.rows.const_slice();
        var candidates = calls.members_function.rows_of(.at_container(held.offset));

        for (0..rows.len + 1) |_| {
            const position = candidates.next() orelse return false;
            const container = rows[position].container orelse continue;
            if (container.offset == held.offset) return true;
        }

        return false;
    }

    pub fn source_offset_of(calls: *const Calls, held: []const u8) ?u32 {
        assert(held.len > 0);
        assert(calls.source.len <= std.math.maxInt(u32));

        const start = @intFromPtr(calls.source.ptr);
        const position = @intFromPtr(held.ptr);
        if (position < start) return null;
        if (position + held.len > start + calls.source.len) return null;

        const offset = position - start;

        assert(offset < calls.source.len);

        return @intCast(offset);
    }

    fn zig_receiver_type_of(
        calls: *const Calls,
        front: *const Front,
        receiver: View,
    ) ?[]const u8 {
        assert(front.language == .zig);
        assert(receiver.index() < front.node_count());

        if (front.bindings() == .empty) return null;

        const found = zig.container_of(front, receiver.zig);
        const name = if (found.node) |node|
            if (node == 0) calls.file_alias else container_name_of(front, front.view(node).?)
        else
            found.head;

        return (name orelse return null).text(calls.source);
    }

    pub fn receiver_types_of(
        calls: *const Calls,
        query: *const ReceiverQuery,
        out: *[javascript.targets_max][]const u8,
    ) []const []const u8 {
        assert(std.meta.activeTag(query.receiver) == std.meta.activeTag(query.node));

        const front = calls.front_of();

        if (!javascript.is_script(front.language)) {
            const single = calls.receiver_type_of(query) orelse return out[0..0];

            out[0] = single;
            return out[0..1];
        }

        var count: u32 = 0;
        var shapes: javascript.ReceiverShapes = .{};

        javascript.receiver_shapes_of(calls, front, query.receiver, &shapes);

        for (shapes.slice()) |shape| {
            if (shape.anonymous) continue;

            out[count] = shape.spelled.text(calls.source);
            count += 1;
        }

        return out[0..count];
    }

    pub fn rows_bound(calls: *const Calls, binding: u32) RowRange {
        assert(binding < std.math.maxInt(u32) - 1);

        const rows = calls.rows.const_slice();
        const first = std.sort.partitionPoint(Function, rows, binding, binding_before);
        const end = std.sort.partitionPoint(Function, rows, binding + 1, binding_before);

        assert(first <= end);

        return .{ .end = @intCast(end), .first = @intCast(first) };
    }

    pub fn rows_named(calls: *const Calls, name: []const u8) []const u32 {
        assert(name.len > 0);

        const bound: NameBound = .{
            .functions = calls.rows.const_slice(),
            .language = calls.language_of(),
            .name = name,
            .source = calls.source,
        };

        const names = calls.names.const_slice();
        const first = std.sort.partitionPoint(u32, names, bound, NameBound.before);
        const end = std.sort.partitionPoint(u32, names, bound, NameBound.through);

        assert(first <= end);

        return names[first..end];
    }

    pub fn value_of(calls: *const Calls, name: []const u8) ?bool {
        const source = calls.source;
        const language = calls.language_of();

        if (name.len == 0) return null;

        const first = calls.names_start(&.{ .first = name, .second = source });
        const rows = calls.rows.const_slice();
        var held: ?bool = null;

        for (calls.names.const_slice()[first..]) |position| {
            assert(position < rows.len);

            const function = &rows[position];
            const pair: TextPair = .{ .first = function.name.text(source), .second = name };
            if (!names_equal(language, &pair)) break;
            if (function.overload) continue;

            if (held) |seen| {
                if (seen != function.value) return null;
            } else {
                held = function.value;
            }
        }

        assert(first <= calls.names.count());

        return held;
    }

    pub fn is_value(spelled: []const u8) bool {
        assert(spelled.len <= std.math.maxInt(u32));

        if (spelled.len == 0) return false;

        for (void_types) |void_type| {
            assert(void_type.len > 0);

            if (std.mem.eql(u8, spelled, void_type)) return false;
        }

        return true;
    }
};

const Access = struct {
    head: ?Head,
    position: u32,
    resolved: ?Shape,
    span: Span,
};

const Ancestors = struct {
    count: u32,
    nodes: [inheritance_depth_max]u32,
};

pub const Bound = struct {
    binding: u32,
    declaring: View,
    name: Span,
    reference: View,
};

const Called = struct {
    edges: []const Calls.Edge,
    functions: []const Calls.Function,

    pub fn edge_count_of(called: *const Called, node: u32) u32 {
        assert(node < called.functions.len);

        const function = &called.functions[node];

        assert(function.edge_start + function.edge_count <= called.edges.len);
        assert(function.edge_count <= called.edges.len);

        return function.edge_count;
    }

    pub fn edge_target_of(called: *const Called, slot: graph.EdgeSlot) ?u32 {
        assert(slot.node < called.functions.len);

        const function = &called.functions[slot.node];

        assert(slot.ordinal < function.edge_count);

        const edge = called.edges[function.edge_start + slot.ordinal];

        assert(edge.source == slot.node);
        assert(edge.target < called.functions.len);

        return edge.target;
    }

    pub fn holds(called: *const Called, node: u32) bool {
        assert(node < called.functions.len);
        assert(called.functions.len <= std.math.maxInt(u32));

        return true;
    }
};

const CallStep = struct {
    close: u32,
    index: u32,
    name: []const u8,
    outer: Shape,
    position: u32,
    raw: Shape,
};

const Chain = struct {
    count: u32,
    deepest: Head,
    runs: [inference_depth_max]Run,

    fn within(chain: *const Chain, end: u32) Within {
        assert(chain.count <= inference_depth_max);
        assert(end < std.math.maxInt(u32));

        if (chain.count == 0) return .{ .called = false, .end = end, .position = 0 };

        const run = chain.runs[chain.count - 1];

        return .{ .called = run.called, .end = run.span.end(), .position = run.position };
    }
};

const ContainerLookup = union(enum) { ambiguous, missing, unique: u32 };

const ContainerRef = struct {
    name: Span,
    node: ?u32,
};

const FieldBound = struct {
    held: ?[]const u8,
    language: Language,
    name: []const u8,
    source: []const u8,

    fn before(bound: FieldBound, field: Calls.Field) bool {
        assert(bound.name.len > 0);

        return bound.order_of(&field) == .lt;
    }

    fn through(bound: FieldBound, field: Calls.Field) bool {
        assert(bound.name.len > 0);

        return bound.order_of(&field) != .gt;
    }

    fn order_of(bound: *const FieldBound, field: *const Calls.Field) std.math.Order {
        assert(field.name.end() <= bound.source.len);
        assert(field.container.end() <= bound.source.len);

        const names = name_order(bound.language, &.{
            .first = field.name.text(bound.source),
            .second = bound.name,
        });

        if (names != .eq) return names;

        const held = bound.held orelse return .eq;

        return name_order(bound.language, &.{
            .first = field.container.text(bound.source),
            .second = held,
        });
    }
};

const FieldOrder = struct {
    language: Language,
    source: []const u8,
};

const Group = struct {
    close: u32,
    open: u32,
};

const Head = struct {
    itself: bool,
    name: Span,
    position: u32,
};

const Invoked = struct {
    forwarded: bool,
    name: u32,
    receiver: ?View,
};

pub const MemberLookup = struct {
    access: javascript.MemberAccess = .any,
    accessor: javascript.Accessor = .any,
    container_node: ?u32 = null,
    held: []const u8,
    identity: rust.Identity = .anywhere,
    name: []const u8,

    fn key(lookup: *const MemberLookup, language: Language) Members.Key {
        assert(lookup.container_node != null or lookup.held.len > 0);
        assert(lookup.name.len > 0);

        const member: Members.Member = .{ .language = language, .name = lookup.name };
        if (lookup.container_node) |node| return .within(member, node);
        return .held_by(member, lookup.held);
    }
};

const ClassAlias = struct {
    binding: u32,
    class_node: u32,
    name: Span,

    const Query = struct {
        class_node: u32,
        name: []const u8,
        source: []const u8,

        fn precedes(query: Query, alias: ClassAlias) bool {
            assert(query.name.len > 0);
            assert(alias.name.end() <= query.source.len);

            const order = std.mem.order(u8, alias.name.text(query.source), query.name);
            if (order != .eq) return order == .lt;

            return alias.class_node < query.class_node;
        }
    };

    fn before(source: []const u8, left: *const ClassAlias, right: *const ClassAlias) bool {
        assert(left.name.end() <= source.len);
        assert(right.name.end() <= source.len);

        const order = std.mem.order(u8, left.name.text(source), right.name.text(source));
        if (order != .eq) return order == .lt;

        return left.class_node < right.class_node;
    }
};

const NameBound = struct {
    functions: []const Calls.Function,
    language: Language,
    name: []const u8,
    source: []const u8,

    fn before(bound: NameBound, position: u32) bool {
        assert(position < bound.functions.len);
        assert(bound.name.len > 0);

        const named = bound.functions[position].name.text(bound.source);
        return name_order(bound.language, &.{ .first = named, .second = bound.name }) == .lt;
    }

    fn through(bound: NameBound, position: u32) bool {
        assert(position < bound.functions.len);
        assert(bound.name.len > 0);

        const named = bound.functions[position].name.text(bound.source);
        return name_order(bound.language, &.{ .first = named, .second = bound.name }) != .gt;
    }
};

const Named = struct {
    functions: []const Calls.Function,
    language: Language,
    source: []const u8,

    fn less(named: Named, left: u32, right: u32) bool {
        assert(left < named.functions.len);
        assert(right < named.functions.len);

        const left_row = &named.functions[left];
        const right_row = &named.functions[right];
        const order = name_order(named.language, &.{
            .first = left_row.name.text(named.source),
            .second = right_row.name.text(named.source),
        });

        if (order != .eq) return order == .lt;
        if (left_row.overload != right_row.overload) return right_row.overload;
        return left < right;
    }
};

const NarrowContext = struct {
    child: View,
    parent: View,
    target: View,
};

const NodeBound = struct {
    functions: []const Calls.Function,
    node: u32,

    fn before(bound: NodeBound, position: u32) bool {
        assert(position < bound.functions.len);
        assert(bound.functions.len <= std.math.maxInt(u32));

        return bound.functions[position].node < bound.node;
    }
};

const OptionalSpanPair = struct {
    left: ?Span,
    right: ?Span,
};

const Recursion = struct {
    marks: []bool,

    pub fn component(recursion: *Recursion, members: []const u32, looping: bool) void {
        assert(members.len > 0);
        assert(members.len <= recursion.marks.len);

        if (!looping) return;

        for (members) |member| recursion.marks[member] = true;
    }
};

pub const Root = struct {
    chain: Chain,
    head: Head,
    span: Span,

    pub fn of(front: *const Front, span: Span) ?Root {
        assert(span.length > 0);
        assert(span.end() <= front.source.len);

        const head = walk_head_of(front, span) orelse return null;
        const chain = chain_of(front, &head) orelse return null;
        return .{ .chain = chain, .head = head, .span = span };
    }

    pub fn name(root: *const Root) Span {
        const held = root.chain.deepest.name;

        assert(held.length > 0);

        return held;
    }
};

const Run = struct {
    called: bool,
    position: u32,
    span: Span,
};

const RunStep = enum {
    group,
    name,
    other,
    reference,
};

pub const RustDepth = struct {
    angle: u32 = 0,
    group: u32 = 0,

    pub fn is_zero(depth: RustDepth) bool {
        if (depth.angle != 0) return false;
        return depth.group == 0;
    }

    pub fn step(depth: *RustDepth, token: Token) void {
        assert(depth.angle < std.math.maxInt(u32));
        assert(depth.group < std.math.maxInt(u32));
        assert(token.offset <= std.math.maxInt(u32) - token.length);

        if (token.is_punctuation(.less)) {
            depth.angle += 1;
        } else if (token.is_punctuation(.greater)) {
            depth.angle -|= 1;
        } else {}

        if (token.opens_a_group()) {
            depth.group += 1;
        } else if (token.closes_a_group()) {
            depth.group -|= 1;
        } else {}
    }
};

const RustCollection = struct {
    element: ?Span,
    end: u32,
    index_depth: u8,
    name: Span,
    open: u32,
    outer: Span,
};

const RustPathRoot = struct {
    count: u32,
    module_node: u32,
};

const RustRowQuery = struct {
    held: ?[]const u8 = null,
    implemented: ?Span = null,
    module_node: ?u32 = null,
    name: []const u8,
    near: ?u32 = null,
    trait: ?Span = null,
    wanted: ?rust_expansion.Wanted = null,
};

const RustTypeSegmentQuery = struct {
    explicit_module: bool,
    method: []const u8,
    module_node: u32,
    name: Span,
    near: ?u32,
};

pub const Shape = struct {
    access: javascript.MemberAccess = .any,
    anonymous: bool = false,
    applied: ?Span = null,
    borrowed: u8 = 0,
    container: ?u32 = null,
    coroutine: bool = false,
    derefs: bool = false,
    element: ?Span = null,
    form: javascript.ShapeForm = .plain,
    guard: ?*const rust_wrapper.Wrapper = null,
    index_depth: u8 = 0,
    indexed: bool = false,
    key: ?Span = null,
    outer: ?Span = null,
    shared: bool = false,
    sliced: bool = false,
    spelled: Span,
    tuple: ?Span = null,

    pub fn from_js_type(parsed: javascript.TypeShape) Shape {
        assert(parsed.spelled.length > 0);
        assert(parsed.spelled.offset <= std.math.maxInt(u32) - parsed.spelled.length);

        return .{
            .access = .instance,
            .container = parsed.container,
            .coroutine = parsed.coroutine,
            .element = parsed.element,
            .index_depth = parsed.index_depth,
            .indexed = parsed.indexed,
            .key = parsed.key,
            .spelled = parsed.spelled,
        };
    }

    pub fn plain(spelled: Span) Shape {
        assert(spelled.length > 0);
        assert(spelled.offset <= std.math.maxInt(u32) - spelled.length);

        return .{ .spelled = spelled };
    }

    pub fn unindexed(shape: *const Shape) Shape {
        assert(shape.index_depth > 0);
        assert(shape.spelled.length > 0);

        const depth_next = shape.index_depth - 1;
        return .{
            .container = shape.container,
            .index_depth = depth_next,
            .indexed = depth_next > 0,
            .spelled = shape.spelled,
        };
    }

    fn with_container(spelled: Span, container: ?u32) Shape {
        assert(spelled.length > 0);
        assert(spelled.offset <= std.math.maxInt(u32) - spelled.length);
        if (container) |id| assert(id < std.math.maxInt(u32));

        return .{ .container = container, .spelled = spelled };
    }
};

const ShapePair = struct {
    left: Shape,
    right: Shape,
};

pub const SpanPair = struct {
    first: Span,
    second: Span,
};

const SuperCall = struct {
    call_node: ?View,
    close: u32,
    offset: u32,
};

pub const Valued = struct {
    position: u32,
    value: View,
};

const SubjectText = struct {
    source: []const u8,
    text: []const u8,

    fn before(source: []const u8, left: *const Span, right: *const Span) bool {
        assert(left.end() <= source.len);
        assert(right.end() <= source.len);

        return std.mem.lessThan(u8, left.text(source), right.text(source));
    }

    fn precedes(subject: SubjectText, held: Span) bool {
        assert(held.end() <= subject.source.len);
        assert(subject.text.len <= subject.source.len);

        return std.mem.lessThan(u8, held.text(subject.source), subject.text);
    }
};

const Walk = struct {
    end: u32,
    held: Shape,
    placed: bool,
    position: u32,
    prefix_end: u32,
    prefix_start: u32,
    resume_at: u32,
};

const Walked = struct {
    iterable: View,
    part: Part,

    const Part = enum { element, key, value };
};

const Within = struct {
    called: bool,
    end: u32,
    position: u32,
};

const PythonSubscriptStep = union(enum) {
    done: Shape,
    invalid,
    unwrap: struct { coroutine: bool, span: Span },
};

const NarrowStep = union(enum) { found: Shape, none, stop };
const access_steps = [_][]const u8{ "&", ".", ".*", "?" };
const branch_work_max: u32 = 16;
const entries_per_field_max: u32 = 2;
const entries_per_function_max: u32 = 4;
const forwarding_builtin = "@call";
const inference_depth_max: u32 = 4;
const inheritance_depth_max: u32 = 32;
const path_roots = [_][]const u8{ "crate", "super" };
const python_ignored_types = [_][]const u8{ "Any", "Never", "NoReturn", "None", "object" };
const python_targets_max: u32 = 16;

const python_mapping_types = [_][]const u8{
    "ChainMap",
    "DefaultDict",
    "Dict",
    "Mapping",
    "MutableMapping",
    "OrderedDict",
    "defaultdict",
    "dict",
};

const python_sequence_types = [_][]const u8{
    "Collection",
    "Deque",
    "FrozenSet",
    "Iterable",
    "Iterator",
    "List",
    "MutableSequence",
    "MutableSet",
    "Sequence",
    "Set",
    "Tuple",
    "deque",
    "frozenset",
    "list",
    "set",
    "tuple",
};

const python_single_wrappers = [_][]const u8{
    "Annotated",
    "ClassVar",
    "Final",
    "InitVar",
    "NotRequired",
    "Optional",
    "ReadOnly",
    "Required",
};

const range_words = [_][]const u8{ "..", "..=" };

const result_unwraps = [_][]const u8{
    "expect",
    "unwrap",
    "unwrap_or",
    "unwrap_or_default",
    "unwrap_or_else",
    "unwrap_unchecked",
};

const rust_cell_unwraps = [_][]const u8{
    "borrow",
    "borrow_mut",
    "get_mut",
    "into_inner",
};

const rust_cell_wrappers = [_][]const u8{
    "Cell",
    "Mutex",
    "RefCell",
    "RwLock",
};

const rust_collection_passthrough = [_][]const u8{
    "as_mut_slice",
    "as_slice",
    "into_iter",
    "iter",
    "iter_mut",
    "values",
    "values_mut",
};

const rust_map_wrappers = [_][]const u8{
    "BTreeMap",
    "HashMap",
    "IndexMap",
};

const rust_option_result = [_][]const u8{ "Option", "Result" };
pub const rust_path_segments_max: u32 = 32;

pub const rust_primitives = [_][]const u8{
    "bool",
    "char",
    "f32",
    "f64",
    "i128",
    "i16",
    "i32",
    "i64",
    "i8",
    "isize",
    "str",
    "u128",
    "u16",
    "u32",
    "u64",
    "u8",
    "usize",
};

const rust_sequence_wrappers = [_][]const u8{
    "BTreeSet",
    "BinaryHeap",
    "HashSet",
    "LinkedList",
    "SmallVec",
    "Vec",
    "VecDeque",
};

const rust_unwrap_containers = [_][]const u8{
    "Mutex",
    "Option",
    "Result",
    "RwLock",
};

const rust_wrapper_passthrough = [_][]const u8{
    "as_deref",
    "as_deref_mut",
    "as_mut",
    "as_ref",
    "lock",
    "read",
    "try_lock",
    "try_read",
    "try_write",
    "write",
};

const this_call = "@This()";
const type_head_marks = [_][]const u8{ "&", ",", ".", "::", "<", ">", "map", "mut" };
const type_unwrap_max: u32 = 8;
const unwrap_words = [_][]const u8{ "catch", "orelse" };
const void_types = [_][]const u8{ "()", "!noreturn", "!void", "None", "noreturn", "void" };

const capacity_test: FrontCapacity = .{
    .diagnostic_count_max = 1 << 6,
    .event_count_max = 1 << 14,
    .node_count_max = 1 << 12,
    .semantic = .{
        .binding_count_max = 1 << 10,
        .fact_count_max = 1 << 8,
        .reference_count_max = 1 << 10,
        .scope_count_max = 1 << 8,
    },
    .tag_count_max = 1 << 8,
    .token_count_max = 1 << 12,
};

const returns_test: Calls.Returns = .{
    .nothing_words = &.{"None"},
    .optional_markers = &.{ "Option<", "Result<" },
    .spelled = true,
};

fn is_fallible(spelled: []const u8, optional_markers: []const []const u8) bool {
    assert(spelled.len <= std.math.maxInt(u32));

    if (spelled.len == 0) return false;
    if (scan.find(&.{ .haystack = spelled, .needle = "error" }) != null) return true;
    assert(optional_markers.len <= std.math.maxInt(u32));

    for (optional_markers) |marker| {
        assert(marker.len > 0);

        if (scan.find(&.{ .haystack = spelled, .needle = marker }) != null) return true;
    }

    return false;
}

fn access_bound_of(front: *const Front, name: Span) ?Run {
    const source = front.source;

    assert(name.end() <= source.len);

    const held = declaring_view_of(front, name) orelse return null;
    const valued = bound_value_of(front, &held) orelse return null;
    const value = unwrapped_of(front, valued.value);
    const run = (if (front.language == .python)
        python_access_run_of(front, value.span())
    else
        access_run_of(front, value.span())) orelse return null;

    assert(run.span.offset == value.span().offset);
    assert(run.span.end() <= value.span().end());

    return .{ .called = run.called, .position = valued.position, .span = run.span };
}

fn steps_an_access(front: *const Front, token: Token, referenced: bool) bool {
    assert(token.end() <= front.source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    const text = token.text(front.source);
    if (token.kind == .number) return true;
    if (std.mem.eql(u8, text, "::")) return true;
    if (scan.word_in(&access_steps, text)) return true;
    if (std.mem.eql(u8, text, "mut")) return referenced;
    if (front.language != .rust) return false;
    return scan.word_in(&path_roots, text);
}

fn access_run_of(front: *const Front, span: Span) ?Run {
    const source = front.source;

    assert(front.source.len <= std.math.maxInt(u32));
    assert(span.end() <= source.len);

    const tokens = front.tokens();
    const first = stream.index_starting_from(Token, tokens, span.offset);
    var end = span.offset;
    var named = false;
    var called = false;
    var last: RunStep = .other;
    var resume_at: u32 = 0;

    for (tokens[first..], first..) |token, index| {
        if (index < resume_at) continue;
        if (token.offset >= span.end()) break;

        const position: u32 = @intCast(index);
        const calling = token.is_punctuation(.paren_open);
        const indexing = token.is_punctuation(.bracket_open);
        const grouping = calling or indexing;

        if (grouping) {
            const follows = last == .name or (indexing and last == .group);
            if (!follows) return null;

            const range: TokenRange = .{ .end = span.end(), .start = position };
            const close = group_close_of(tokens, range) orelse return null;

            if (calling) called = true;

            last = .group;
            end = tokens[close].end();
            resume_at = close + 1;

            continue;
        }

        if (rust.generics_close_of(front, .{ .end = span.end(), .position = position })) |close| {
            end = tokens[close].end();
            resume_at = close + 1;

            continue;
        }

        const text = token.text(source);
        const identifier = token.kind == .identifier or receives_itself(front.language, text);
        const steps = identifier or steps_an_access(front, token, last == .reference);
        const references = std.mem.eql(u8, text, "&");

        if (!steps) {
            if (!scan.word_in(&unwrap_words, text)) return null;

            break;
        }

        if (identifier) named = true;

        last = if (identifier) .name else if (references) .reference else .other;
        end = token.end();
    }

    if (!named) return null;
    assert(end > span.offset);

    const result: Span = .between(.{ .start = span.offset, .stop = end });
    return .{ .called = called, .position = 0, .span = result };
}

fn assigned_function_of(front: *const Front, binding: u32) ?View {
    assert(binding < front.bindings().count());

    var references = front.bindings().references_of(binding);

    for (0..reference_count_max) |_| {
        const reference = references.next() orelse return null;
        const named = front.view(reference.node) orelse continue;
        const assignment = named.parent() orelse continue;
        if (assignment.category() != .assignment) continue;

        var children = assignment.children();
        const target_raw = children.next() orelse continue;
        const target = if (javascript.is_script(front.language))
            javascript.unwrap_value_down(target_raw)
        else
            target_raw;
        if (target.index() != named.index()) continue;

        const value_raw = children.next() orelse continue;
        const value = if (javascript.is_script(front.language))
            javascript.unwrap_value_down(value_raw)
        else
            value_raw;
        if (value.as_function() == null) continue;

        assert(value.index() > assignment.index());

        return value;
    }

    return null;
}

fn binding_before(binding: u32, function: Calls.Function) bool {
    assert(binding < std.math.maxInt(u32));
    assert(function.name.length <= std.math.maxInt(u32) - function.name.offset);

    const held = function.binding orelse std.math.maxInt(u32);

    return held < binding;
}

fn bound_type_shape_of(front: *const Front, name: Span) ?Shape {
    const source = front.source;

    assert(name.end() <= source.len);

    const held = declaring_view_of(front, name) orelse return null;

    if (held.declaring == .rust) {
        if (held.declaring.rust.kind() == .item_type) return .plain(name);
    }

    const spelled = type_span_of(front, &held) orelse return null;

    assert(spelled.end() <= source.len);

    return shape_of_type(front, spelled);
}

fn bound_value_of(front: *const Front, bound: *const Bound) ?Valued {
    const declaring = bound.declaring;
    const tokens = front.tokens();
    const first = declaring.token_start();

    assert(declaring.index() < front.node_count());
    assert(first <= tokens.len);

    if (front.language == .python) {
        if (declaring.python.kind() == .with_item) {
            var children = declaring.children();
            const context = children.next() orelse return null;
            const target = children.next() orelse return null;

            if (!target.span().contains(bound.name.offset)) return null;
            return .{ .position = 0, .value = context };
        }

        if (declaring.python.kind() == .named_expr) {
            var children = declaring.children();
            _ = children.next() orelse return null;

            const value = children.next() orelse return null;
            return .{ .position = 0, .value = value };
        }
    }

    switch (declaring.category()) {
        .branch, .loop => {
            if (first == tokens.len) return null;

            const keyword = tokens[first].text(front.source);
            if (!scan.word_in(&.{ "if", "while" }, keyword)) return null;

            const condition = declaring.child_first() orelse return null;
            return .{ .position = 0, .value = condition };
        },
        else => {},
    }

    if (declaring.type_of() != null) return null;

    const declaration = declaring.as_declaration() orelse return null;
    const value = declaration.value() orelse return null;
    return .{ .position = 0, .value = value };
}

fn case_type_span_of(bound: *const Bound) ?Span {
    const switched = bound.declaring.parent() orelse return null;
    var current = bound.reference;

    for (0..frame_depth_max) |_| {
        const enclosing = current.parent() orelse return null;
        const grandparent = enclosing.parent() orelse return null;

        assert(grandparent.index() < enclosing.index());

        if (grandparent.index() == switched.index()) {
            const spelled = current.child_first() orelse return null;

            assert(current.index() > switched.index());

            return spelled.span();
        }

        current = enclosing;
    }

    return null;
}

fn chain_of(front: *const Front, head: *const Head) ?Chain {
    const source = front.source;

    assert(head.name.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    var chain: Chain = .{ .count = 0, .deepest = head.*, .runs = undefined };

    for (0..inference_depth_max) |_| {
        const run = access_bound_of(front, chain.deepest.name) orelse break;

        chain.runs[chain.count] = run;
        chain.count += 1;
        chain.deepest = walk_head_of(front, run.span) orelse return null;
    }

    assert(chain.count <= inference_depth_max);

    return chain;
}

fn container_reference_enclosing(front: *const Front, offset: u32, file: ?Span) ?ContainerRef {
    const source = front.source;

    assert(offset < source.len);
    assert(front.source.len <= std.math.maxInt(u32));
    if (file) |held| assert(held.end() <= source.len);

    const tracked = tracks_container_node(front.language);
    var current = struct_enclosing(front, offset) orelse {
        const held = file orelse return null;
        return .{ .name = held, .node = if (tracked) 0 else null };
    };

    assert(current.span().contains(offset));

    for (0..frame_depth_max) |_| {
        if (current.category() == .@"struct") {
            if (container_name_of(front, current)) |name| {
                return .{ .name = name, .node = if (tracked) current.index() else null };
            }
        }

        current = current.parent() orelse return null;
    }

    return null;
}

pub fn container_name_of(front: *const Front, node: View) ?Span {
    assert(node.category() == .@"struct");
    assert(front.source.len <= std.math.maxInt(u32));

    if (javascript.is_script(front.language)) {
        const kind = node.javascript.kind();
        if (javascript.is_class_kind(kind)) return javascript.class_name_of(front, node);
        if (kind == .interface_declaration) return javascript.interface_name_of(front, node);
        return null;
    }

    if (front.language == .rust) {
        if (node.rust.kind() == .item_impl) return header_name_of(front, node);
    }

    if (node.as_container()) |container| {
        if (container.name_token()) |name| {
            assert(name < front.tokens().len);

            return front.tokens()[name].span();
        }
    }

    const alias = this_alias_of(front, node);

    if (alias) |name| {
        if (!std.mem.eql(u8, name.text(front.source), "Self")) return name;
    }

    if (generic_owner_name_of(front, node)) |owner_name| return owner_name;
    if (alias) |name| return name;
    return header_name_of(front, node);
}

fn container_reference_of(
    front: *const Front,
    node: View,
    function: FunctionView,
    file: ?Span,
) ?ContainerRef {
    const source = front.source;

    assert(function.view.index() == node.index());
    assert(front.source.len <= std.math.maxInt(u32));
    if (file) |held| assert(held.end() <= source.len);

    if (function.receiver()) |receiver| {
        const received = if (front.language == .go)
            go_receiver_type_name(receiver)
        else
            name_last_in(front, receiver.span());

        if (received) |name| {
            if (!receives_itself(front.language, name.text(source))) {
                return .{ .name = name, .node = null };
            }
        }
    }

    const tracked = tracks_container_node(front.language);
    var current = node;
    var enclosed = false;

    for (0..frame_depth_max) |_| {
        const holder = current.ancestor_among(
            comptime .initMany(&.{ .function, .lambda, .@"struct" }),
        );

        const parent = holder orelse {
            if (enclosed) return null;

            const held = file orelse return null;
            return .{ .name = held, .node = if (tracked) 0 else null };
        };

        assert(parent.index() < current.index());

        if (parent.category() == .@"struct") {
            if (container_name_of(front, parent)) |name| {
                return .{ .name = name, .node = if (tracked) parent.index() else null };
            }

            enclosed = true;
        } else if (front.language == .python) {
            return null;
        } else {}

        current = parent;
    }

    return null;
}

fn declared_container_of(front: *const Front, name: Span) ?View {
    const source = front.source;

    assert(name.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    const held = declaring_view_of(front, name) orelse return null;
    if (held.declaring.as_container() != null) return held.declaring;

    const declaration = held.declaring.as_declaration() orelse return null;
    const value = declaration.value() orelse return null;
    if (value.as_container() != null) return value;
    if (!std.mem.eql(u8, scan.trim_ascii(value.span().text(source)), this_call)) return null;

    return struct_enclosing(front, value.span().offset) orelse front.root();
}

fn declared_function_of(front: *const Front, declaring: View) ?View {
    assert(declaring.index() < front.node_count());
    assert(front.language != .python);

    const declaration = declaring.as_declaration() orelse return null;
    const value = declaration.value() orelse return null;
    const is_script = javascript.is_script(front.language);
    const function = if (is_script) javascript.unwrap_value_down(value) else value;

    return if (function.as_function() == null) null else function;
}

fn declares_a_type(declaring: View, source: []const u8) bool {
    assert(declaring.index() < declaring.node_count());
    assert(source.len <= std.math.maxInt(u32));

    if (declaring.as_container() != null) return true;
    if (declaring == .go) return false;

    const declaration = declaring.as_declaration() orelse return false;
    const value = declaration.value() orelse return false;
    if (value.as_container() != null) return true;

    return std.mem.eql(u8, scan.trim_ascii(value.span().text(source)), this_call);
}

pub fn declaring_view_of(front: *const Front, name: Span) ?Bound {
    assert(name.end() <= front.source.len);

    const bindings = front.bindings();
    const index = bindings.reference_declared_named(name) orelse return null;
    const reference = bindings.reference_at(index);

    assert(reference.name.offset == name.offset);

    const declared_index = reference.declared().?;
    const binding = bindings.at(declared_index);
    const declared = front.view(binding.node) orelse return null;
    const referenced = front.view(reference.node) orelse return null;

    assert(declared.index() == binding.node);
    assert(referenced.index() == reference.node);

    return .{
        .binding = declared_index,
        .declaring = declared.declaring_of(),
        .name = binding.name,
        .reference = referenced,
    };
}

fn definition_of(declaring: View) ?View {
    assert(declaring.index() < declaring.node_count());

    if (declaring.as_container() != null) return declaring.child_first_of(.type);

    const declaration = declaring.as_declaration() orelse return null;
    const value = declaration.value() orelse return null;

    assert(value.index() > declaring.index());

    return value;
}

fn definition_shape_of(front: *const Front, shape: *const Shape) ?Shape {
    const source = front.source;

    assert(shape.spelled.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    const held = declaring_view_of(front, shape.spelled) orelse return null;
    const definition = definition_of(held.declaring) orelse return null;
    const span = definition.span();

    if (!spells_an_index(span.text(source))) return null;
    return shape_of_type(front, span);
}

fn edge_less(context: void, left: Calls.Edge, right: Calls.Edge) bool {
    _ = context;
    assert(left.call.length > 0);
    assert(right.call.length > 0);

    if (left.source != right.source) return left.source < right.source;
    if (left.call.offset != right.call.offset) return left.call.offset < right.call.offset;
    if (left.target != right.target) return left.target < right.target;

    return left.call.length < right.call.length;
}

pub fn name_first_in(front: *const Front, span: Span) ?Span {
    const source = front.source;

    assert(span.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    const tokens = front.tokens();
    const first = stream.index_starting_from(Token, tokens, span.offset);

    const prefixed = switch (front.language) {
        .go, .odin => true,
        .css, .javascript, .markup, .python, .rust, .typescript, .zig => false,
    };

    var previous: ?Token = null;
    var resume_at: u32 = 0;

    for (tokens[first..], first..) |token, index| {
        if (index < resume_at) continue;
        if (token.offset >= span.end()) break;

        const quoted = if (previous) |held| std.mem.eql(u8, held.text(source), "'") else false;
        const bracketed = prefixed and token.is_punctuation(.bracket_open);

        previous = token;

        assert(token.offset >= span.offset);

        if (bracketed) {
            const range: TokenRange = .{ .end = span.end(), .start = @intCast(index) };
            const close = group_close_of(tokens, range) orelse return null;

            resume_at = close + 1;
        } else if (spells_a_name(token, quoted, source)) {
            return token.span();
        } else {}
    }

    return null;
}

fn element_span_of(front: *const Front, span: Span) Span {
    const source = front.source;

    assert(span.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    if (front.language != .go) return span;

    const tokens = tokens_from(front.tokens(), span.offset);

    if (tokens.len < 2) return span;
    if (!std.mem.eql(u8, tokens[0].text(source), "map")) return span;
    if (!tokens[1].is_punctuation(.bracket_open)) return span;

    const close = group_close_of(tokens, .{ .end = span.end(), .start = 1 }) orelse return span;

    assert(tokens[close].end() <= span.end());

    return .between(.{ .start = tokens[close].end(), .stop = span.end() });
}

fn ends_returning_receiver(
    front: *const Front,
    function: *const Calls.Function,
    receiver: []const u8,
) bool {
    assert(function.node < front.node_count());
    assert(receiver.len > 0);
    assert(front.source.len <= std.math.maxInt(u32));

    const node = front.view(function.node) orelse return false;
    const declared = node.as_function() orelse return false;
    if (declared.returns_span() != null) return false;

    const body = declared.body() orelse return false;
    const statements = body.children();
    const last = statements.last() orelse return false;

    if (last.category() != .@"return") return false;
    return returns_receiver(last, &.{ .first = receiver, .second = front.source });
}

fn fallback_shape_of(front: *const Front, run: *const Run, file: ?Span) ?Shape {
    const source = front.source;

    assert(run.span.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));
    if (file) |held| assert(held.end() <= source.len);

    if (front.language != .rust) return null;
    if (run.position != 0) return null;

    const tokens = front.tokens();
    const head = walk_head_of(front, run.span) orelse return null;
    const first = head.name;
    if (!path_follows(tokens, first, source)) return null;

    if (names_a_type_of_itself(front.language, first.text(source))) {
        const held = container_reference_enclosing(front, first.offset, file) orelse return null;
        return Shape.with_container(held.name, held.node);
    }

    if (!reads_as_a_type(front, first)) return null;
    if (rust.ends_a_path(front, head.position)) return rust.path_shape_of(front, head.position);

    const close = rust.generics_close_of(front, .{
        .end = run.span.end(),
        .position = head.position + 1,
    }) orelse
        return Shape.plain(first);
    const stop = tokens[close].end();
    return rust_type_shape(front, .between(.{ .start = first.offset, .stop = stop }));
}

fn field_less(order: FieldOrder, left: *const Calls.Field, right: *const Calls.Field) bool {
    assert(order.source.len <= std.math.maxInt(u32));
    assert(left.name.end() <= order.source.len);
    assert(right.name.end() <= order.source.len);

    const source = order.source;
    const names = name_order(order.language, &.{
        .first = left.name.text(source),
        .second = right.name.text(source),
    });
    if (names != .eq) return names == .lt;

    const containers = name_order(order.language, &.{
        .first = left.container.text(source),
        .second = right.container.text(source),
    });

    if (containers != .eq) return containers == .lt;
    return left.name.offset < right.name.offset;
}

fn file_alias_of(front: *const Front) ?Span {
    assert(front.source.len <= std.math.maxInt(u32));

    if (front.language != .zig) return null;

    const root = front.root() orelse return null;
    var members = root.children();

    assert(root.category() == .file);

    return this_alias_among(front, &members);
}

fn forwarded_of(front: *const Front, call: Call) ?View {
    assert(call.view.category() == .call);

    const position = call.name_token() orelse return null;
    const tokens = front.tokens();

    assert(position < tokens.len);

    if (!std.mem.eql(u8, tokens[position].text(front.source), forwarding_builtin)) return null;

    var arguments = call.arguments();

    _ = arguments.next() orelse return null;

    const forwarded = arguments.next() orelse return null;

    assert(forwarded.index() > call.view.index());

    return forwarded;
}

fn function_name_token(front: *const Front, node: View) ?u32 {
    assert(node.index() < front.node_count());

    const function = node.as_function() orelse return null;

    if (!javascript.is_script(front.language)) {
        const held = function.name_token() orelse return null;
        if (function.is_anonymous()) return null;
        return held;
    }

    if (node.category() == .lambda) return null;

    const kind = node.javascript.kind();
    const is_member = kind == .method_definition or
        kind == .method_signature or
        kind == .abstract_method_signature;
    if (is_member) return javascript.member_name_token(front, node);
    return function.name_token();
}

fn header_name_of(front: *const Front, node: View) ?Span {
    assert(node.category() == .@"struct");
    assert(node.index() < front.node_count());

    const header = if (front.language == .rust) rust.header_of(node) else node.span();
    const first = header_name_first_in(front, header) orelse return null;
    if (front.language != .rust) return first;

    const last = path_last_of(front, .{ .first = first, .second = header });
    return if (rust.enters_module(front, .{ .first = first, .last = last })) last else first;
}

fn header_name_first_in(front: *const Front, header: Span) ?Span {
    const source = front.source;

    assert(header.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    var previous: ?Token = null;
    var depth: u32 = 0;

    for (tokens_from(front.tokens(), header.offset)) |token| {
        if (token.offset >= header.end()) break;
        if (token.kind == .block_start) break;

        const quoted = if (previous) |held| std.mem.eql(u8, held.text(source), "'") else false;

        previous = token;

        if (token.is_punctuation(.less)) {
            depth += 1;
        } else if (depth > 0) {
            if (token.is_punctuation(.greater)) depth -= 1;
        } else if (spells_a_name(token, quoted, source)) {
            return token.span();
        } else {}
    }

    return null;
}

pub fn invoked_result_span_of(value: View) ?Span {
    assert(value.index() < value.node_count());

    const call = value.as_call() orelse return null;
    const callee = call.callee() orelse return null;
    const function = callee.as_function() orelse return null;
    const returns = function.returns() orelse return null;
    const result = result_at(returns, 0) orelse return null;

    assert(result.span().end() <= value.span().end());

    return result.span();
}

fn invoked_of(front: *const Front, call: Call) ?Invoked {
    assert(call.view.category() == .call);

    const forwarded = forwarded_of(front, call) orelse {
        const name = call.name_token() orelse return null;

        return .{ .forwarded = false, .name = name, .receiver = call.receiver() };
    };

    const tokens = front.tokens();
    var positions = forwarded.positions();
    var name: ?u32 = null;

    for (0..positions.remaining) |_| {
        const position = positions.next() orelse break;

        assert(position < tokens.len);

        if (tokens[position].kind == .identifier) name = position;
    }

    return .{
        .forwarded = true,
        .name = name orelse return null,
        .receiver = forwarded.child_first(),
    };
}

fn is_bare_path(text: []const u8) bool {
    if (text.len == 0) return false;

    const leading = std.ascii.isAlphabetic(text[0]) or text[0] == '_';
    if (!leading) return false;

    for (text) |byte| {
        const allowed = std.ascii.isAlphanumeric(byte) or byte == '_' or byte == '.' or byte == ':';
        if (!allowed) return false;
    }

    return true;
}

fn is_comptime(function: FunctionView, pair: *const TextPair) bool {
    assert(pair.second.len <= pair.first.len);
    assert(function.view.index() < function.view.node_count());

    if (function.view != .zig) return false;
    return std.mem.eql(u8, scan.trim_ascii(pair.second), "type");
}

pub fn iterable_of(held: View) ?View {
    assert(held.category() == .loop);

    var children = held.children();
    var found: ?View = null;

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;
        if (child.category() == .block) break;

        found = child;
    }

    if (found) |child| assert(child.index() > held.index());

    return found;
}

fn key_name_of(front: *const Front, span: Span) ?Span {
    const source = front.source;

    assert(span.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    if (front.language != .go) return null;

    const tokens = tokens_from(front.tokens(), span.offset);

    if (tokens.len < 2) return null;
    if (!std.mem.eql(u8, tokens[0].text(source), "map")) return null;
    if (!tokens[1].is_punctuation(.bracket_open)) return null;

    const close = group_close_of(tokens, .{ .end = span.end(), .start = 1 }) orelse return null;

    assert(close > 1);

    return type_name_in(
        front,
        .between(.{
            .start = tokens[1].end(),
            .stop = tokens[close].offset,
        }),
    );
}

pub fn literal_type_span_of(front: *const Front, value: View) ?Span {
    const tokens = front.tokens();
    const source = front.source;

    assert(value.index() < front.node_count());
    assert(value.token_end() <= tokens.len);

    const first = value.token_start();
    const last = stream.significant_previous(tokens, value.token_end()) orelse return null;

    if (last <= first) return null;

    const constructs = std.mem.eql(u8, tokens[first].text(source), "new");
    const head = if (constructs) first + 1 else first;

    if (tokens[last].kind == .block_end) {
        const open = Brackets.block_open(tokens, last) orelse return null;

        if (open <= head) return null;
        if (!spells_a_type_head(tokens, .{ .end = open, .start = head }, source)) return null;
        return .between(.{ .start = tokens[first].offset, .stop = tokens[open].offset });
    }

    if (!spells_a_type_head(tokens, .{ .end = last + 1, .start = head }, source)) return null;
    if (constructs) return value.span();
    if (!tokens[last].is_punctuation(.paren_close)) return null;

    const name = name_first_in(front, value.span()) orelse return null;

    if (!reads_as_a_type(front, name)) return null;
    return value.span();
}

fn name_last_in(front: *const Front, span: Span) ?Span {
    const source = front.source;
    var found: ?Span = null;
    var previous: ?Token = null;

    assert(span.end() <= source.len);

    for (tokens_from(front.tokens(), span.offset)) |token| {
        if (token.offset >= span.end()) break;

        const quoted = if (previous) |held| std.mem.eql(u8, held.text(source), "'") else false;

        previous = token;

        if (spells_a_name(token, quoted, source)) found = token.span();
    }

    if (found) |name| assert(name.end() <= span.end());

    return found;
}

fn names_a_type_of_itself(language: Language, spelled: []const u8) bool {
    assert(spelled.len <= std.math.maxInt(u32));

    const text = scan.trim_ascii(spelled);

    assert(text.len <= spelled.len);
    if (text.len > 0) assert(!scan.is_ascii_whitespace(text[0]));

    if (language == .go) return false;
    if (javascript.is_script(language)) return std.mem.eql(u8, text, "this");
    return scan.word_in(&.{ "@This", "Self", "cls" }, text);
}

fn names_before(pair: *const ViewPair) u32 {
    assert(pair.first.index() <= pair.second.index());

    var children = pair.first.children();
    var count: u32 = 0;

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;
        if (child.span().offset >= pair.second.span().offset) break;

        count += 1;
    }

    assert(count <= child_count_max);

    return count;
}

fn node_less(functions: []const Calls.Function, left: u32, right: u32) bool {
    assert(left < functions.len);
    assert(right < functions.len);

    const left_node = functions[left].node;
    const right_node = functions[right].node;
    if (left_node != right_node) return left_node < right_node;
    return left < right;
}

fn call_open_of(front: *const Front, bounds: struct { end: u32, name: u32 }) ?u32 {
    const tokens = front.tokens();

    assert(bounds.name < tokens.len);
    assert(bounds.end <= front.source.len);

    if (opens_a_call(tokens, .{ .end = bounds.end, .start = bounds.name + 1 })) {
        return bounds.name + 1;
    }

    if (front.language != .rust) return null;

    const close = rust.generics_close_of(front, .{
        .end = bounds.end,
        .position = bounds.name + 1,
    }) orelse return null;

    if (!opens_a_call(tokens, .{ .end = bounds.end, .start = close + 1 })) return null;

    assert(tokens[close + 1].is_punctuation(.paren_open));

    return close + 1;
}

fn opens_a_call(tokens: []const Token, range: TokenRange) bool {
    assert(tokens.len <= std.math.maxInt(u32));
    assert(range.end < std.math.maxInt(u32));

    if (range.start >= tokens.len) return false;
    if (tokens[range.start].offset >= range.end) return false;
    return tokens[range.start].is_punctuation(.paren_open);
}

fn owner_of(view: View) ?View {
    assert(view.index() < view.node_count());

    var current = view.parent();

    for (0..frame_depth_max) |_| {
        const held = current orelse return null;
        const category = held.category();

        assert(held.index() < view.index());

        const owns = category == .function or category == .lambda;

        if (owns) {
            assert(held.as_function() != null);

            return held;
        }

        current = held.parent();
    }

    return null;
}

fn parameter_end_of(front: *const Front, from: u32) u32 {
    assert(from <= front.source.len);

    var depth: u32 = 0;

    for (tokens_from(front.tokens(), from)) |token| {
        assert(token.offset >= from);

        const punctuation = switch (token.kind) {
            .punctuation => |held| held,
            else => continue,
        };

        switch (punctuation) {
            .bracket_open, .paren_open => depth += 1,
            .bracket_close => depth -|= 1,
            .paren_close => {
                if (depth == 0) return token.offset;

                depth -= 1;
            },
            .comma => {
                if (depth == 0) return token.offset;
            },
            else => {},
        }
    }

    assert(depth <= front.tokens().len);

    return std.math.maxInt(u32);
}

fn parameter_type_span_of(front: *const Front, bound: *const Bound) ?Span {
    const limit = parameter_end_of(front, bound.name.end());
    var children = bound.declaring.children();

    assert(bound.declaring.category() == .parameters);
    assert(limit >= bound.name.end());

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;
        const offset = child.span().offset;
        if (offset < bound.name.end()) continue;
        if (offset >= limit) continue;
        return child.span();
    }

    return null;
}

fn path_follows(tokens: []const Token, name: Span, source: []const u8) bool {
    assert(tokens.len <= std.math.maxInt(u32));
    assert(name.end() <= source.len);

    const index = stream.index_starting_from(Token, tokens, name.end());

    if (index >= tokens.len) return false;
    return std.mem.eql(u8, tokens[index].text(source), "::");
}

pub fn path_last_of(front: *const Front, spans: SpanPair) Span {
    const source = front.source;

    assert(spans.first.end() <= spans.second.end());
    assert(spans.second.end() <= source.len);

    const first = spans.first;
    const span = spans.second;
    const separator_text = if (front.language == .rust) "::" else ".";
    const tokens = front.tokens();
    const start_offset = first.end();
    var last = first;
    var separated = false;

    for (tokens_from(tokens, start_offset)) |token| {
        if (token.offset >= span.end()) break;

        const separator = std.mem.eql(u8, token.text(source), separator_text);

        if (separator) {
            if (separated) break;

            separated = true;
        } else {
            if (!separated) break;
            if (token.kind != .identifier) break;

            last = token.span();
            separated = false;
        }
    }

    assert(last.end() <= span.end());

    return last;
}

fn reads_as_a_type(front: *const Front, name: Span) bool {
    const source = front.source;

    assert(name.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    const bindings = front.bindings();
    const text = name.text(source);
    const cased = text.len > 0 and std.ascii.isUpper(text[0]);
    const primitive = scan.word_in(&rust_primitives, text);
    const rust_value = front.language == .rust and !cased and !primitive;
    const builtin_name = std.mem.startsWith(u8, text, "@") and !is_zig_quoted(text);
    if (builtin_name) return false;
    if (rust_value) return false;

    const index = bindings.reference_declared_named(name) orelse return true;
    const binding = bindings.at(bindings.reference_at(index).declared().?);

    if (binding.class == .import) return true;

    const held = declaring_view_of(front, name) orelse return false;
    return declares_a_type(held.declaring, source);
}

fn receives_itself(language: Language, receiver: []const u8) bool {
    assert(receiver.len <= std.math.maxInt(u32));

    const text = scan.trim_ascii(receiver);
    const stripped = if (std.mem.startsWith(u8, text, "&")) text[1..] else text;
    const bare = std.mem.trimStart(u8, stripped, scan.ascii_whitespace);

    assert(text.len <= receiver.len);
    assert(bare.len <= text.len);

    if (language == .go) return false;
    if (javascript.is_script(language)) return std.mem.eql(u8, bare, "this");
    if (language == .rust) return scan.word_in(&.{ "Self", "self" }, bare);
    return scan.word_in(&.{ "@This", "self", "Self", "cls", "this" }, bare);
}

fn result_at(returns: View, position: u32) ?View {
    assert(returns.index() < returns.node_count());
    assert(position < std.math.maxInt(u32));

    if (returns.category() != .parameters) return if (position == 0) returns else null;

    var fields = returns.children();
    var covered: u32 = 0;

    for (0..child_count_max) |_| {
        const field = fields.next() orelse return null;
        const spelled = field.type_of() orelse field;
        const width = @max(names_before(&.{ .first = field, .second = spelled }), 1);

        if (position < covered + width) return spelled;

        covered += width;
    }

    return null;
}

fn returns_something(statement: View, source: []const u8, nothing_words: []const []const u8) bool {
    assert(statement.category() == .@"return");
    assert(source.len <= std.math.maxInt(u32));
    assert(nothing_words.len <= std.math.maxInt(u32));

    var children = statement.children();
    const first = children.next() orelse return false;

    if (children.next() != null) return true;

    const text = scan.trim_ascii(first.span().text(source));

    for (nothing_words) |word| {
        assert(word.len > 0);

        if (std.mem.eql(u8, text, word)) return false;
    }

    return true;
}

fn returns_receiver(statement: View, pair: *const TextPair) bool {
    assert(statement.category() == .@"return");
    assert(pair.first.len > 0);
    assert(pair.second.len <= std.math.maxInt(u32));

    var children = statement.children();
    const first = children.next() orelse return false;

    if (children.next() != null) return false;
    return std.mem.eql(u8, scan.trim_ascii(first.span().text(pair.second)), pair.first);
}

fn self_attribute_of(front: *const Front, target: View) ?Span {
    const source = front.source;

    assert(target.index() < front.node_count());
    assert(front.source.len <= std.math.maxInt(u32));

    const tokens = front.tokens();
    const first = target.token_start();

    if (first + 2 >= tokens.len) return null;
    if (!std.mem.eql(u8, tokens[first].text(source), "self")) return null;
    if (!tokens[first + 1].is_punctuation(.dot)) return null;

    const name = tokens[first + 2];

    if (name.kind != .identifier) return null;
    if (name.end() != target.span().end()) return null;
    return name.span();
}

fn shape_of_type(front: *const Front, span: Span) ?Shape {
    const source = front.source;

    assert(span.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    if (javascript.is_script(front.language)) {
        return Shape.from_js_type(javascript.type_parse(front, span) orelse return null);
    }

    if (front.language == .python) return python_type_parse(front, span);
    if (front.language == .rust) return rust_type_shape(front, span);

    const element = element_span_of(front, span);
    const name = type_name_in(front, element) orelse return null;

    const index_depth: u8 = if (front.language == .go)
        go_index_depth_of(front, span)
    else if (spells_an_index(span.text(source)))
        1
    else
        0;

    assert(name.end() <= span.end());

    return .{
        .index_depth = index_depth,
        .indexed = index_depth > 0,
        .key = key_name_of(front, span),
        .spelled = name,
    };
}

fn shapes_agree(pair: *const ShapePair, source: []const u8) bool {
    assert(pair.left.spelled.end() <= source.len);
    assert(pair.right.spelled.end() <= source.len);

    const left = pair.left;
    const right = pair.right;

    if (left.coroutine != right.coroutine) return false;
    if (left.form != right.form) return false;
    if (left.indexed != right.indexed) return false;
    if (left.index_depth != right.index_depth) return false;
    if (left.container != right.container) return false;
    if (!spans_agree(&.{ .left = left.key, .right = right.key }, source)) return false;
    if (!spans_agree(&.{ .left = left.element, .right = right.element }, source)) return false;
    return std.mem.eql(u8, left.spelled.text(source), right.spelled.text(source));
}

fn slices_a_range(tokens: []const Token, group: Group, source: []const u8) bool {
    assert(group.open < group.close);
    assert(group.close < tokens.len);
    assert(tokens[group.close].end() <= source.len);

    var depth: u32 = 0;

    for (tokens[group.open .. group.close + 1]) |token| {
        if (token.opens_a_group()) {
            depth += 1;
        } else if (token.closes_a_group()) {
            depth -|= 1;
        } else if (depth == 1) {
            if (scan.word_in(&range_words, token.text(source))) return true;
            if (token.is_punctuation(.colon)) return true;
        } else {}
    }

    return false;
}

fn spans_agree(pair: *const OptionalSpanPair, source: []const u8) bool {
    assert(source.len <= std.math.maxInt(u32));
    if (pair.left) |held| assert(held.end() <= source.len);
    if (pair.right) |held| assert(held.end() <= source.len);

    const left_text = if (pair.left) |held| held.text(source) else return pair.right == null;
    const right_text = if (pair.right) |held| held.text(source) else return false;

    assert(left_text.len <= source.len);

    return std.mem.eql(u8, left_text, right_text);
}

fn spelled_of(source: []const u8, span: Span) []const u8 {
    assert(span.end() <= source.len);

    const text = scan.trim_ascii(span.text(source));
    var stripped = text;

    if (std.mem.startsWith(u8, text, "->")) {
        stripped = text[2..];
    } else if (std.mem.startsWith(u8, text, ":")) {
        stripped = text[1..];
    } else {}

    const spelled = scan.trim_ascii(stripped);

    assert(spelled.len <= span.length);

    return spelled;
}

fn spells_a_name(token: Token, quoted: bool, source: []const u8) bool {
    assert(token.end() <= source.len);

    if (token.kind != .identifier) return false;
    if (quoted) return false;
    return !std.mem.eql(u8, token.text(source), "'");
}

fn spells_a_type_head(tokens: []const Token, range: TokenRange, source: []const u8) bool {
    assert(range.start <= range.end);
    assert(range.end <= tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    const from = range.start;
    const until = range.end;
    const end: u32 = if (until < tokens.len) tokens[until].offset else @intCast(source.len);
    var named = false;
    var resume_at = from;

    for (tokens[from..until], from..) |token, index| {
        if (index < resume_at) continue;
        if (!Token.is_significant(token.kind)) continue;

        if (token.opens_a_group()) {
            const close = group_close_of(
                tokens,
                .{ .end = end, .start = @intCast(index) },
            ) orelse return false;
            const constructs = token.is_punctuation(.paren_open);
            const continues = constructs and close + 1 != until;

            if (continues) return false;

            resume_at = close + 1;
        } else if (token.kind == .identifier) {
            named = true;
        } else {
            if (!scan.word_in(&type_head_marks, token.text(source))) return false;
        }
    }

    return named;
}

fn spells_an_index(spelled: []const u8) bool {
    assert(spelled.len <= std.math.maxInt(u32));

    return std.mem.findScalar(u8, spelled, '[') != null;
}

pub fn struct_enclosing(front: *const Front, offset: u32) ?View {
    assert(offset < front.source.len);

    return front.enclosing(.@"struct", offset);
}

fn this_alias_among(front: *const Front, members: *View.Children) ?Span {
    const source = front.source;

    assert(front.source.len <= std.math.maxInt(u32));
    assert(members.remaining <= front.node_count());

    for (0..child_count_max) |_| {
        const member = members.next() orelse return null;
        const declaration = member.as_declaration() orelse continue;
        const value = declaration.value() orelse continue;
        if (!std.mem.eql(u8, scan.trim_ascii(value.span().text(source)), this_call)) continue;

        const name = member.name_token() orelse return null;

        assert(name < front.tokens().len);

        return front.tokens()[name].span();
    }

    return null;
}

fn this_alias_of(front: *const Front, node: View) ?Span {
    assert(front.source.len <= std.math.maxInt(u32));
    assert(node.index() < front.node_count());

    const container = node.as_container() orelse return null;
    var members = container.body().children();

    assert(node.category() == .@"struct");

    return this_alias_among(front, &members);
}

fn tokens_from(tokens: []const Token, offset: u32) []const Token {
    assert(tokens.len <= std.math.maxInt(u32));
    assert(offset < std.math.maxInt(u32));

    const first = stream.index_starting_from(Token, tokens, offset);

    assert(first <= tokens.len);
    if (first < tokens.len) assert(tokens[first].offset >= offset);

    return tokens[first..];
}

fn type_name_in(front: *const Front, span: Span) ?Span {
    const source = front.source;

    assert(span.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    const tokens = front.tokens();
    const first = name_first_in(front, span) orelse return null;
    const last = path_last_of(front, .{ .first = first, .second = span });
    const after = stream.index_starting_from(Token, tokens, last.end());
    const associated = names_a_type_of_itself(front.language, first.text(source));

    if (last.offset == first.offset) return first;
    if (opens_a_call(tokens, .{ .end = span.end(), .start = @intCast(after) })) return first;
    if (front.language == .rust) return if (associated) last else first;
    return first;
}

fn type_span_of(front: *const Front, bound: *const Bound) ?Span {
    const declaring = bound.declaring;

    assert(std.meta.activeTag(bound.declaring) == std.meta.activeTag(bound.reference));

    if (declaring.category() == .assignment) {
        if (declaring.parent()) |parent| {
            if (parent.category() == .match) return case_type_span_of(bound);
        }
    }

    if (declaring.category() == .parameters) return parameter_type_span_of(front, bound);
    if (declaring.type_of()) |spelled| return spelled.span();
    if (declaring.as_container() != null) return bound.name;

    const declaration = declaring.as_declaration() orelse return null;
    const value = declaration.value() orelse return null;

    assert(value.index() > declaring.index());

    if (value.as_container() != null) return bound.name;
    if (invoked_result_span_of(value)) |result| return result;
    return literal_type_span_of(front, value);
}

fn unwrapped_of(front: *const Front, value: View) View {
    assert(value.index() < value.node_count());
    assert(value.node_count() == front.node_count());

    var current = value;

    for (0..frame_depth_max) |_| {
        const inner = current.child_first() orelse return current;
        const tried = current.category() == .@"try" and front.language != .rust;
        const unwraps = tried or wraps_one_value(front, current);

        if (!unwraps) return current;

        current = inner;
    }

    return current;
}

fn unwrapped_shape_of(front: *const Front, held: *const Shape) ?Shape {
    assert(held.spelled.end() <= front.source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    if (front.language != .rust) return null;
    return rust_argument_shape_of(front, held, .{ .names = &rust_unwrap_containers });
}

fn walk_head_of(front: *const Front, span: Span) ?Head {
    const source = front.source;
    const tokens = front.tokens();

    assert(tokens.len <= std.math.maxInt(u32));
    assert(span.end() <= source.len);

    if (front.language == .python) return python_walk_head_of(tokens, span, source);

    const first = stream.index_starting_from(Token, tokens, span.offset);

    assert(first <= tokens.len);

    for (tokens[first..], first..) |token, position| {
        if (token.offset >= span.end()) return null;
        if (token.is_punctuation(.bracket_open)) return null;
        if (token.is_punctuation(.paren_open)) return null;

        const itself = receives_itself(front.language, token.text(source));
        const qualifies = token.kind == .identifier or itself;

        if (qualifies) {
            if (front.language == .rust) {
                const range: TokenRange = .{ .end = span.end(), .start = @intCast(position) };
                if (rust.leads_a_path(front, range)) continue;
            }

            return .{ .itself = itself, .name = token.span(), .position = @intCast(position) };
        }
    }

    return null;
}

fn walked_input_of(front: *const Front, held: *const Bound) ?Walked {
    const source = front.source;

    assert(held.name.end() <= source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    if (front.language == .python) return python_walked_input_of(front, held);

    var loop = held.declaring;

    if (front.language == .rust) {
        if (loop.rust.kind() == .pat_reference) {
            loop = loop.parent() orelse return null;
        }
    }

    if (loop.category() != .loop) return null;

    return .{ .iterable = iterable_of(loop) orelse return null, .part = .element };
}

fn fielded_of(front: *const Front, options: *const struct { field: Shape, holder: Shape }) Shape {
    assert(options.field.spelled.end() <= front.source.len);
    assert(options.holder.spelled.end() <= front.source.len);

    return if (front.language == .rust)
        rust_pattern.applied_in(front, &.{ .held = options.field, .holder = options.holder })
    else
        options.field;
}

fn go_index_depth_of(front: *const Front, span: Span) u8 {
    const source = front.source;

    assert(front.language == .go);
    assert(span.end() <= source.len);

    const tokens = front.tokens();
    const first = stream.index_starting_from(Token, tokens, span.offset);
    var depth: u8 = 0;
    var resume_at: u32 = 0;

    for (tokens[first..], first..) |token, index| {
        if (index < resume_at) continue;
        if (token.offset >= span.end()) break;

        const text = token.text(source);

        if (std.mem.eql(u8, text, "*")) continue;
        if (std.mem.eql(u8, text, "&")) continue;
        if (token.is_punctuation(.paren_open)) continue;

        if (token.is_punctuation(.bracket_open)) {
            const range: TokenRange = .{ .end = span.end(), .start = @intCast(index) };
            const close = group_close_of(tokens, range) orelse break;

            depth +|= 1;
            resume_at = close + 1;
            continue;
        }

        if (std.mem.eql(u8, text, "map")) {
            if (index + 1 >= tokens.len) break;
            if (!tokens[index + 1].is_punctuation(.bracket_open)) break;

            const range: TokenRange = .{ .end = span.end(), .start = @intCast(index + 1) };
            const close = group_close_of(tokens, range) orelse break;

            depth +|= 1;
            resume_at = close + 1;
            continue;
        }

        break;
    }

    assert(depth <= tokens.len);

    return depth;
}

fn go_receiver_type_name(receiver: View) ?Span {
    assert(receiver == .go);
    assert(receiver.go.kind() == .field_list);

    const field_view = receiver.go.child_first_of(.field) orelse return null;
    const field = field_view.as_field() orelse return null;
    var current = field.type_of() orelse return null;

    for (0..frame_depth_max) |_| {
        switch (current.kind()) {
            .index_expr, .index_list_expr, .paren_expr, .star_expr => {
                current = current.child_first() orelse return null;
            },
            .ident => return current.span(),
            else => return null,
        }
    }

    return null;
}

pub fn rust_angle_argument_at(
    front: *const Front,
    bounds: struct { end: u32, open_index: u32, wanted: u32 },
) ?Span {
    const tokens = front.tokens();

    assert(front.language == .rust);
    assert(bounds.open_index < tokens.len);
    assert(tokens[bounds.open_index].is_punctuation(.less));
    assert(bounds.end <= front.source.len);
    assert(bounds.wanted < std.math.maxInt(u32));

    var depth: RustDepth = .{};
    var argument_start = tokens[bounds.open_index].end();
    var seen: u32 = 0;

    for (tokens[bounds.open_index + 1 ..]) |token| {
        if (token.offset >= bounds.end) return null;

        if (!depth.is_zero()) {
            depth.step(token);
            continue;
        }

        if (token.kind == .block_start) return null;
        if (token.is_punctuation(.semicolon)) return null;

        const closes = token.is_punctuation(.greater) or token.is_punctuation(.comma);

        if (!closes) {
            depth.step(token);
            continue;
        }

        const argument: Span = .between(.{ .start = argument_start, .stop = token.offset });

        if (rust_is_type_argument(front, argument)) {
            if (seen == bounds.wanted) return argument;

            seen += 1;
        }

        if (token.is_punctuation(.greater)) return null;

        argument_start = token.end();
    }

    return null;
}

pub fn rust_angle_open_after(front: *const Front, bounds: struct { end: u32, offset: u32 }) ?u32 {
    const tokens = front.tokens();

    assert(front.language == .rust);
    assert(bounds.offset <= bounds.end);
    assert(bounds.end <= front.source.len);

    var index = stream.index_starting_from(Token, tokens, bounds.offset);
    if (index >= tokens.len) return null;
    if (tokens[index].offset >= bounds.end) return null;

    if (std.mem.eql(u8, tokens[index].text(front.source), "::")) {
        index += 1;
        if (index >= tokens.len) return null;
        if (tokens[index].offset >= bounds.end) return null;
    }

    if (!tokens[index].is_punctuation(.less)) return null;

    assert(index < tokens.len);

    return @intCast(index);
}

pub fn rust_bracket_element(
    front: *const Front,
    bounds: struct { end: u32, open_index: u32 },
) ?Span {
    const tokens = front.tokens();

    assert(front.language == .rust);
    assert(bounds.open_index < tokens.len);
    assert(tokens[bounds.open_index].is_punctuation(.bracket_open));
    assert(bounds.end <= front.source.len);

    const range: TokenRange = .{ .end = bounds.end, .start = bounds.open_index };
    const close = group_close_of(tokens, range) orelse return null;
    var depth: RustDepth = .{};

    for (tokens[bounds.open_index + 1 .. close]) |token| {
        if (depth.is_zero()) {
            if (token.is_punctuation(.semicolon)) {
                return .between(.{
                    .start = tokens[bounds.open_index].end(),
                    .stop = token.offset,
                });
            }
        }

        depth.step(token);
    }

    return .between(.{ .start = tokens[bounds.open_index].end(), .stop = tokens[close].offset });
}

fn rust_call_is_qualified_path(language: Language, call: Call) bool {
    assert(call.view.category() == .call);
    assert(call.view.index() < call.view.node_count());

    if (language != .rust) return false;
    if (call.view.rust.kind() != .expr_call) return false;

    const callee = call.callee() orelse return false;
    if (callee.rust.kind() != .expr_path) return false;

    const first = callee.rust.child_first() orelse return false;
    return first.kind() != .path;
}

fn rust_path_root_of(front: *const Front, node: View, prefix: []const Span) ?RustPathRoot {
    const source = front.source;

    assert(front.language == .rust);
    assert(node.index() < front.node_count());
    assert(prefix.len > 0);

    var root: RustPathRoot = .{ .count = 0, .module_node = rust_enclosing_module(node) };
    const text_first = prefix[0].text(source);

    if (std.mem.eql(u8, text_first, "crate")) {
        root = .{ .count = 1, .module_node = 0 };
    } else if (std.mem.eql(u8, text_first, "self")) {
        root.count = 1;
    } else {}

    for (prefix[root.count..]) |segment| {
        if (!std.mem.eql(u8, segment.text(source), "super")) break;
        if (root.module_node == 0) return null;

        const held_module = front.view(root.module_node) orelse return null;
        root.module_node = rust_enclosing_module(held_module);
        root.count += 1;
    }

    assert(root.count <= prefix.len);

    return root;
}

pub fn rust_enclosing_module(node: View) u32 {
    comptime assert(RustKind.item_mod.is_boundary());

    assert(node == .rust);
    assert(node.index() < node.node_count());

    const tree = node.rust.tree;
    var child = tree.rise_of(node.index()).top;

    for (0..frame_depth_max) |_| {
        const held = tree.parent_of(child) orelse return 0;
        if (tree.kind_at(held) == .item_mod) return held;

        child = tree.rise_of(held).top;
    }

    return 0;
}

pub fn rust_implementation_trait_name(front: *const Front, implementation_view: View) ?Span {
    assert(front.language == .rust);
    assert(implementation_view.index() < front.node_count());

    if (implementation_view.rust.kind() != .item_impl) return null;

    const path = rust.implemented_trait_of(implementation_view) orelse return null;
    const last = path.children_of(.path_segment).last() orelse return null;
    const ident = last.child_first_of(.ident) orelse return null;

    assert(implementation_view.span().contains(ident.span().offset));

    return ident.span();
}

pub fn rust_argument_shape_of(
    front: *const Front,
    spelled: *const Shape,
    comptime query: struct { names: []const []const u8, position: u32 = 0 },
) ?Shape {
    const source = front.source;

    assert(front.language == .rust);
    assert(spelled.spelled.end() <= source.len);
    comptime assert(query.names.len > 0);

    const held = rust.resolved_of(front, spelled.*);
    const rest: Span = .between(.{ .start = held.spelled.offset, .stop = @intCast(source.len) });
    const last = path_last_of(front, .{ .first = held.spelled, .second = rest });
    if (!scan.word_in(query.names, last.text(source))) return null;

    const open = rust_angle_open_after(front, .{
        .end = @intCast(source.len),
        .offset = last.end(),
    }) orelse return null;

    const named = rust_angle_argument_at(front, .{
        .end = @intCast(source.len),
        .open_index = open,
        .wanted = query.position,
    }) orelse
        return null;
    const inner = rust_expansion.argument_in(front, .{
        .applied = spelled.applied orelse spelled.outer orelse spelled.spelled,
        .span = named,
    }) orelse return null;
    var shape = rust_pattern.shape_as(front, inner) orelse return null;

    if (held.derefs) {
        if (rust.pointee_of(front, inner.span)) |pointee| {
            shape = rust.entered_of(front, shape, pointee);
        }
    }

    shape.borrowed = if (rust.is_borrowed(front, held)) 1 else 0;
    shape.guard = held.guard;

    return shape;
}

fn rust_is_iterable_wrapper(front: *const Front, shape: *const Shape) bool {
    assert(shape.spelled.end() <= front.source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    if (front.language != .rust) return false;
    return rust_argument_shape_of(front, shape, .{ .names = &rust_option_result }) != null;
}

fn rust_is_type_argument(front: *const Front, span: Span) bool {
    const source = front.source;

    assert(front.language == .rust);
    assert(span.end() <= source.len);

    const tokens = front.tokens();
    const first = stream.index_starting_from(Token, tokens, span.offset);
    if (first >= tokens.len) return false;
    if (tokens[first].offset >= span.end()) return false;
    if (std.mem.eql(u8, tokens[first].text(source), "'")) return false;

    return true;
}

fn rust_row_matches(
    front: *const Front,
    function: *const Calls.Function,
    query: *const RustRowQuery,
) bool {
    assert(front.language == .rust);
    assert(function.node < front.node_count());
    assert(query.name.len > 0);

    if (function.overload) return false;

    const fn_view = front.view(function.node) orelse return false;

    if (query.held) |held| {
        const container = function.container orelse return false;
        const source = front.source;
        const held_pair: TextPair = .{ .first = container.text(source), .second = held };
        if (!names_equal(.rust, &held_pair)) return false;

        const applies = if (query.implemented) |span|
            rust.is_implemented_alike(front, function.node, span)
        else
            rust.is_implemented_on_name(front, function.node);

        if (!applies) return false;

        if (query.module_node) |module_node| {
            const enclosing = rust_enclosing_module(fn_view);
            const modules: rust.NodePair = .{ .first = enclosing, .second = module_node };
            if (!rust.is_same_module(front, modules)) return false;
        }

        if (query.trait) |trait| {
            if (!rust.row_implements_named(front, function.node, trait)) return false;
        }

        return true;
    }

    if (function.container != null) return false;

    const module_node = query.module_node orelse return false;
    const parent = fn_view.parent() orelse return false;
    return rust.is_same_module(front, .{ .first = parent.index(), .second = module_node });
}

fn rust_path_is_global(callee: View) bool {
    assert(callee == .rust);
    assert(callee.rust.kind() == .expr_path);

    const path = callee.rust.child_first_of(.path) orelse return false;
    const first = path.token_start();
    if (first >= path.raw.len) return false;

    return path.raw[first] == .colon_colon;
}

fn rust_path_segments_of(callee: View, out: *[rust_path_segments_max]Span) u32 {
    assert(callee == .rust);
    assert(callee.rust.kind() == .expr_path);
    assert(out.len == rust_path_segments_max);

    const path = callee.rust.child_first_of(.path) orelse return 0;
    var children = path.children_of(.path_segment);
    var count: u32 = 0;

    for (0..rust_path_segments_max) |_| {
        const segment = children.next() orelse break;
        const ident = segment.child_first_of(.ident) orelse return 0;

        out[count] = ident.span();
        count += 1;
    }

    if (children.next() != null) return 0;

    assert(count <= rust_path_segments_max);

    return count;
}

pub fn rust_qself_type_name(callee: View) ?Span {
    assert(callee == .rust);
    assert(callee.rust.kind() == .expr_path);

    var current = callee.rust.child_first() orelse return null;

    for (0..frame_depth_max) |_| {
        switch (current.kind()) {
            .type_group, .type_paren => current = current.child_first() orelse return null,
            .type_path => {
                const path = current.child_first_of(.path) orelse return null;
                const last = path.children_of(.path_segment).last() orelse return null;
                const ident = last.child_first_of(.ident) orelse return null;
                return ident.span();
            },
            else => return null,
        }
    }

    return null;
}

pub fn rust_qualified_trait_name(callee: View) ?Span {
    assert(callee == .rust);
    assert(callee.rust.kind() == .expr_path);

    var segments: [rust_path_segments_max]Span = undefined;
    const count = rust_path_segments_of(callee, &segments);
    if (count < 2) return null;

    return segments[count - 2];
}

fn rust_guard_of(method: []const u8) ?*const rust_wrapper.Wrapper {
    assert(method.len > 0);
    assert(method.len <= std.math.maxInt(u32));

    const guards: std.StaticStringMap([]const u8) = comptime .initComptime(.{
        .{ "borrow", "Ref" },
        .{ "borrow_mut", "RefMut" },
        .{ "lock", "MutexGuard" },
        .{ "read", "RwLockReadGuard" },
        .{ "write", "RwLockWriteGuard" },
    });
    const text = std.mem.cutPrefix(u8, method, "try_") orelse method;
    const name = guards.get(text) orelse return null;

    return rust_wrapper.wrapper_of(name).?;
}

fn rust_step_call_shape_of(front: *const Front, step: *const CallStep) ?Shape {
    assert(front.language == .rust);
    assert(step.name.len > 0);

    const collection = rust.resolved_of(front, step.raw);
    var held = step.raw;

    if (collection.indexed) {
        if (collection.element != null) {
            if (scan.word_in(&rust_collection_passthrough, step.name)) {
                held = collection;
                if (!std.mem.eql(u8, step.name, "into_iter")) held.borrowed = 1;
                if (scan.word_in(&.{ "values", "values_mut" }, step.name)) held.key = null;

                held.outer = null;

                return held;
            }
        }
    }

    if (scan.word_in(&rust_wrapper_passthrough, step.name)) {
        if (unwrapped_shape_of(front, &step.raw) != null) {
            held.guard = rust_guard_of(step.name);
            held.borrowed = if (held.guard == null) 1 else 0;
            held.derefs = scan.word_in(&.{ "as_deref", "as_deref_mut" }, step.name);

            return held;
        }
    }

    if (scan.word_in(&rust_cell_unwraps, step.name)) {
        var inner = rust_argument_shape_of(front, &step.raw, .{
            .names = &rust_cell_wrappers,
        }) orelse return null;

        inner.guard = rust_guard_of(step.name);
        inner.borrowed = if (std.mem.eql(u8, step.name, "get_mut")) 1 else 0;

        return inner;
    }

    return null;
}

fn rust_type_has_top_comma(tokens: []const Token, bounds: struct { close: u32, open: u32 }) bool {
    assert(bounds.open < bounds.close);
    assert(bounds.close < tokens.len);

    var depth: RustDepth = .{};

    for (tokens[bounds.open + 1 .. bounds.close]) |token| {
        if (depth.is_zero()) {
            if (token.is_punctuation(.comma)) return true;
        }

        depth.step(token);
    }

    return false;
}

fn rust_collection_shape_of(front: *const Front, held: *const RustCollection) ?Shape {
    const source = front.source;

    assert(front.language == .rust);
    assert(held.name.end() <= held.end);
    assert(held.open < front.tokens().len);
    assert(held.end <= source.len);
    if (held.element) |element| assert(element.end() <= source.len);

    const name = held.name.text(source);
    const depth: u8 = if (held.index_depth > 0) held.index_depth else 1;

    if (scan.word_in(&rust_sequence_wrappers, name)) {
        const element = rust_angle_argument_at(front, .{
            .end = held.end,
            .open_index = held.open,
            .wanted = 0,
        }) orelse return null;

        return .{
            .element = held.element orelse element,
            .index_depth = depth,
            .indexed = true,
            .outer = held.outer,
            .spelled = held.name,
        };
    }

    if (scan.word_in(&rust_map_wrappers, name)) {
        const keyed = held.index_depth == 0;

        const key = if (keyed) rust_angle_argument_at(front, .{
            .end = held.end,
            .open_index = held.open,
            .wanted = 0,
        }) else null;

        const value = rust_angle_argument_at(front, .{
            .end = held.end,
            .open_index = held.open,
            .wanted = 1,
        }) orelse return null;

        return .{
            .element = held.element orelse value,
            .index_depth = depth,
            .indexed = true,
            .key = key,
            .outer = held.outer,
            .spelled = held.name,
        };
    }

    return null;
}

pub fn rust_type_shape(front: *const Front, span: Span) ?Shape {
    const tokens = front.tokens();

    assert(front.language == .rust);
    assert(span.end() <= front.source.len);

    var current = span;
    var index_depth: u8 = 0;
    var element_first: ?Span = null;

    for (0..type_unwrap_max) |_| {
        current = rust_type_strip_prefix(front, current) orelse return null;

        const index_first = stream.index_starting_from(Token, tokens, current.offset);
        if (index_first >= tokens.len) return null;
        if (tokens[index_first].offset >= current.end()) return null;

        if (tokens[index_first].is_punctuation(.bracket_open)) {
            current = rust_bracket_element(front, .{
                .end = current.end(),
                .open_index = @intCast(index_first),
            }) orelse return null;

            element_first = element_first orelse current;
            index_depth +|= 1;
            continue;
        }

        if (tokens[index_first].is_punctuation(.less)) return null;

        const first = name_first_in(front, current) orelse return null;
        const last = path_last_of(front, .{ .first = first, .second = current });
        const grouped = tokens[index_first].is_punctuation(.paren_open);
        const stop = if (grouped) last.end() else current.end();

        if (rust_angle_open_after(front, .{ .end = stop, .offset = last.end() })) |open| {
            if (rust.wrapped_in(
                front,
                .{ .first = first, .last = last },
                .{ .end = current.end(), .open_index = open },
            )) |inner| {
                current = inner;
                continue;
            }

            if (rust_collection_shape_of(front, &.{
                .element = element_first,
                .end = stop,
                .index_depth = index_depth,
                .name = last,
                .open = open,
                .outer = span,
            })) |shape| return shape;
        }

        const entered = rust.enters_module(front, .{ .first = first, .last = last });
        const name = if (entered) last else type_name_in(front, current) orelse return null;
        return .{
            .element = element_first,
            .index_depth = index_depth,
            .indexed = index_depth > 0,
            .outer = span,
            .spelled = name,
            .tuple = if (grouped) current else null,
        };
    }

    return null;
}

pub fn rust_type_strip_prefix(front: *const Front, span: Span) ?Span {
    const source = front.source;
    const tokens = front.tokens();

    assert(front.language == .rust);
    assert(span.end() <= source.len);

    var start = span.offset;
    var stop = span.end();

    for (0..type_unwrap_max) |_| {
        const first = stream.index_starting_from(Token, tokens, start);
        if (first >= tokens.len) return null;
        if (tokens[first].offset >= stop) return null;

        const token = tokens[first];
        const text = token.text(source);

        if (scan.word_in(&.{ "&", "*", "const", "dyn", "impl", "mut" }, text)) {
            start = token.end();
            continue;
        }

        if (std.mem.eql(u8, text, "'")) {
            start = if (first + 1 < tokens.len) tokens[first + 1].end() else token.end();
            continue;
        }

        if (token.is_punctuation(.paren_open)) {
            const range: TokenRange = .{ .end = stop, .start = @intCast(first) };
            const close = group_close_of(tokens, range) orelse break;
            const trailing = stream.index_starting_from(Token, tokens, tokens[close].end());
            const spans_all = trailing >= tokens.len or tokens[trailing].offset >= stop;

            if (spans_all) {
                if (!rust_type_has_top_comma(tokens, .{
                    .close = close,
                    .open = @intCast(first),
                })) {
                    start = token.end();
                    stop = tokens[close].offset;
                    continue;
                }
            }
        }

        break;
    }

    if (start >= stop) return null;
    return .between(.{ .start = start, .stop = stop });
}

fn wraps_one_value(front: *const Front, node: View) bool {
    const tokens = front.tokens();

    assert(node.index() < front.node_count());
    assert(node.token_end() <= tokens.len);

    const first = node.token_start();
    const last = stream.significant_previous(tokens, node.token_end()) orelse return false;
    if (last <= first) return false;
    if (!tokens[first].is_punctuation(.paren_open)) return false;

    var children = node.children();
    if (children.next() == null) return false;
    if (children.next() != null) return false;
    return group_close_of(tokens, .{ .end = node.span().end(), .start = first }) == last;
}

fn tracks_container_node(language: Language) bool {
    const tracked = language == .python or language == .zig or javascript.is_script(language);

    if (language == .rust) assert(!tracked);
    if (language == .zig) assert(tracked);

    return tracked;
}

fn unique_container_named(front: *const Front, held: []const u8, file: ?Span) ContainerLookup {
    const source = front.source;

    assert(front.source.len <= std.math.maxInt(u32));
    assert(held.len <= std.math.maxInt(u32));
    if (file) |alias| assert(alias.end() <= source.len);

    if (javascript.is_script(front.language)) {
        return switch (javascript.unique_container_named(front, held)) {
            .ambiguous => .ambiguous,
            .missing => .missing,
            .unique => |node| .{ .unique = node },
        };
    }

    if (!tracks_container_node(front.language)) return .missing;
    if (held.len == 0) return .missing;

    const matches = types_named(front, &.{ .name = held, .role = .container });
    const names_file = if (file) |alias|
        names_equal(front.language, &.{ .first = alias.text(source), .second = held })
    else
        false;

    if (names_file) return if (matches.is_empty()) .{ .unique = 0 } else .ambiguous;
    if (matches.is_empty()) return .missing;

    const sole = matches.sole() orelse return .ambiguous;

    return .{ .unique = sole.node };
}

pub fn expression_unwrapped_of(front: *const Front, expression: View) View {
    assert(expression.index() < front.node_count());
    assert(expression.node_count() == front.node_count());

    var current = expression;

    for (0..frame_depth_max) |_| {
        current = unwrapped_of(front, current);

        switch (front.language) {
            .python => {
                if (current.python.kind() != .named_expr) return current;

                var children = current.children();
                _ = children.next() orelse return current;
                current = children.next() orelse return current;
            },
            else => return current,
        }
    }

    return current;
}

fn is_diverging_or_null(front: *const Front, expression: View) bool {
    const source = front.source;

    assert(expression.index() < front.node_count());
    assert(source.len <= std.math.maxInt(u32));

    const text = scan.trim_ascii(expression.span().text(source));

    return switch (front.language) {
        .python => expression.python.kind() == .constant and std.mem.eql(u8, text, "None"),
        else => false,
    };
}

fn branch_work_push(work: *[branch_work_max]View, count: *u32, node: View) bool {
    assert(count.* <= branch_work_max);
    assert(node.index() < node.node_count());

    if (count.* >= branch_work_max) return false;

    work[count.*] = node;
    count.* += 1;
    return true;
}

fn branch_children_push(
    front: *const Front,
    expression: View,
    work: *[branch_work_max]View,
    count: *u32,
) bool {
    assert(expression.index() < front.node_count());
    assert(count.* <= branch_work_max);

    if (front.language == .python) {
        if (expression.python.kind() == .bool_op) {
            if (expression.python.token_first(.or_keyword) == null) return false;

            var children = expression.children();

            for (0..child_count_max) |_| {
                const child = children.next() orelse break;
                if (!branch_work_push(work, count, child)) return false;
            }

            return true;
        }

        if (expression.python.kind() == .if_exp) {
            var children = expression.children();
            const then_arm = children.next() orelse return false;
            _ = children.next() orelse return false;
            const else_arm = children.next() orelse return false;

            if (!branch_work_push(work, count, then_arm)) return false;
            return branch_work_push(work, count, else_arm);
        }

        return false;
    }

    return false;
}

fn is_python_overload(front: *const Front, node: View) bool {
    const source = front.source;

    assert(node.index() < front.node_count());
    assert(source.len <= std.math.maxInt(u32));

    if (front.language != .python) return false;

    const function = node.python.as_function() orelse return false;
    var decorators = function.decorators();

    for (0..child_count_max) |_| {
        const decorator = decorators.next() orelse return false;
        const expression = decorator.child_first() orelse continue;
        const valid = expression.kind() == .name_node or expression.kind() == .attribute;
        if (!valid) continue;

        const wrapped = front.view(expression.node) orelse continue;
        const last = name_last_in(front, wrapped.span()) orelse continue;
        if (std.mem.eql(u8, last.text(source), "overload")) return true;
    }

    return false;
}

fn python_class_in_scope(front: *const Front, scope: View, name: []const u8) ?u32 {
    assert(front.language == .python);
    assert(scope.index() < front.node_count());
    assert(name.len > 0);

    var matches = types_named(front, &.{
        .name = name,
        .role = .container,
        .scope = scope.index(),
    });
    const class = matches.next() orelse return null;

    assert(class.node < front.node_count());

    return class.node;
}

fn python_scope_around(front: *const Front, offset: u32) ?View {
    assert(front.language == .python);
    assert(offset <= front.source.len);

    const function = front.enclosing(.function, offset);
    const class = front.enclosing(.@"struct", offset);
    const inner_function = function orelse return class orelse front.root();
    const inner_class = class orelse return inner_function;
    const is_in_class = inner_class.span().offset >= inner_function.span().offset;

    return if (is_in_class) inner_class else inner_function;
}

fn resolve_python_class_at(front: *const Front, name: Span, offset: u32) ?u32 {
    const source = front.source;

    assert(name.end() <= source.len);
    assert(offset <= source.len);
    assert(front.language == .python);

    if (declaring_view_of(front, name)) |bound| {
        if (bound.declaring.as_container() != null) return bound.declaring.index();
    }

    const wanted = name.text(source);
    if (wanted.len == 0) return null;

    var current = python_scope_around(front, offset);

    for (0..frame_depth_max) |_| {
        const scope = current orelse return null;

        if (python_class_in_scope(front, scope, wanted)) |found| return found;

        current = python_scope_of(scope);
    }

    return null;
}

fn python_nested_class_of(front: *const Front, lookup: *const MemberLookup) ?Shape {
    assert(front.language == .python);
    assert(lookup.held.len <= std.math.maxInt(u32));
    assert(lookup.name.len > 0);
    if (lookup.container_node) |id| assert(id < front.node_count());

    const no_file: ?Span = null;
    const parent_index: u32 = if (lookup.container_node) |node|
        node
    else switch (unique_container_named(front, lookup.held, no_file)) {
        .unique => |node| node,
        .ambiguous, .missing => return null,
    };

    const parent_view = front.view(parent_index) orelse return null;
    const found = python_class_in_scope(front, parent_view, lookup.name) orelse return null;
    const found_view = front.view(found) orelse return null;
    const found_name = container_name_of(front, found_view) orelse return null;
    return Shape.with_container(found_name, found);
}

fn python_access_run_of(front: *const Front, span: Span) ?Run {
    const tokens = front.tokens();

    assert(front.language == .python);
    assert(span.end() <= front.source.len);

    const head = python_walk_head_of(tokens, span, front.source) orelse return null;
    var called = false;
    var resume_at = head.position + 1;

    for (tokens[resume_at..], resume_at..) |token, index| {
        if (token.offset >= span.end()) break;
        if (index < resume_at) continue;

        const is_group = token.is_punctuation(.paren_open) or token.is_punctuation(.bracket_open);

        if (is_group) {
            const range: TokenRange = .{ .end = span.end(), .start = @intCast(index) };

            if (token.is_punctuation(.paren_open)) called = true;

            resume_at = (group_close_of(tokens, range) orelse return null) + 1;

            continue;
        }

        const is_closing = token.is_punctuation(.paren_close);
        const is_step = is_closing or python_is_chained(token);
        if (!is_step) return null;
    }

    return .{ .called = called, .position = 0, .span = span };
}

fn python_is_chained(token: Token) bool {
    assert(token.offset <= std.math.maxInt(u32) - token.length);
    assert(token.kind != .punctuation or token.length > 0);

    return token.is_punctuation(.bracket_open) or
        token.is_punctuation(.dot) or
        token.kind == .identifier or
        python_is_filler(token);
}

fn python_is_filler(token: Token) bool {
    assert(token.offset <= std.math.maxInt(u32) - token.length);
    assert(token.kind != .identifier or token.length > 0);

    return token.length == 0 or !Token.is_significant(token.kind);
}

fn python_is_walrus(token: Token) bool {
    assert(token.length > 0 or token.kind != .punctuation);
    assert(token.offset <= std.math.maxInt(u32) - token.length);

    return token.is_punctuation(.colon) and token.length == 2;
}

fn python_prefix_close(front: *const Front, walk: *Walk, until: enum { chain, group }) bool {
    const tokens = front.tokens();

    assert(front.language == .python);
    assert(walk.prefix_end < tokens.len);

    for (0..tokens.len) |_| {
        if (walk.prefix_end <= walk.prefix_start) break;

        walk.prefix_end -= 1;

        const token = tokens[walk.prefix_end];

        if (token.is_punctuation(.paren_open)) return until == .group;
        if (!std.mem.eql(u8, token.text(front.source), "await")) continue;
        if (!walk.held.coroutine) return false;

        walk.held.coroutine = false;
    }

    return until == .chain;
}

fn python_walk_head_of(tokens: []const Token, span: Span, source: []const u8) ?Head {
    assert(tokens.len <= std.math.maxInt(u32));
    assert(span.end() <= source.len);

    const first = stream.index_starting_from(Token, tokens, span.offset);
    var resume_at = first;

    for (tokens[first..], first..) |token, position| {
        if (token.offset >= span.end()) return null;
        if (position < resume_at) continue;
        if (python_is_filler(token)) continue;
        if (token.is_punctuation(.paren_open)) continue;

        const text = token.text(source);
        if (std.mem.eql(u8, text, "await")) continue;

        const itself = receives_itself(.python, text);
        const qualifies = token.kind == .identifier or itself;
        if (!qualifies) return null;

        const is_target = position + 1 < tokens.len and python_is_walrus(tokens[position + 1]);

        if (!is_target) {
            return .{ .itself = itself, .name = token.span(), .position = @intCast(position) };
        }

        resume_at = @intCast(position + 2);
    }

    return null;
}

fn python_ancestors_of(front: *const Front, start_node: u32) Ancestors {
    assert(front.language == .python);
    assert(start_node < front.node_count());

    var result: Ancestors = .{ .count = 0, .nodes = undefined };
    var queue: [inheritance_depth_max]u32 = undefined;
    var queue_length: u32 = 1;
    var head: u32 = 0;

    queue[0] = start_node;

    for (0..inheritance_depth_max) |_| {
        if (head >= queue_length) break;

        const node_current = queue[head];
        head += 1;

        const view = front.view(node_current) orelse continue;
        const class_def = view.python.as_class() orelse continue;
        var bases = class_def.bases();

        for (0..child_count_max) |_| {
            const base_inner = bases.next() orelse break;
            var target = front.view(base_inner.node) orelse continue;
            if (target.python.kind() == .subscript) target = target.child_first() orelse continue;

            const parsed = python_type_parse(front, target.span()) orelse continue;
            const base_id = parsed.container orelse
                resolve_python_class_at(front, parsed.spelled, view.span().offset) orelse continue;

            if (base_id == start_node) continue;
            if (std.mem.findScalar(u32, result.nodes[0..result.count], base_id) != null) continue;
            if (result.count >= inheritance_depth_max) return result;

            result.nodes[result.count] = base_id;
            result.count += 1;

            if (queue_length < inheritance_depth_max) {
                queue[queue_length] = base_id;
                queue_length += 1;
            }
        }
    }

    return result;
}

fn python_super_call_close(front: *const Front, node: View) ?u32 {
    assert(front.language == .python);
    assert(node.index() < front.node_count());

    const call = node.as_call() orelse return null;
    if (call.receiver() != null) return null;

    const position = call.name_token() orelse return null;
    const tokens = front.tokens();
    const span = tokens[position].span();
    if (!std.mem.eql(u8, span.text(front.source), "super")) return null;
    if (declaring_view_of(front, span) != null) return null;
    if (position + 1 >= tokens.len) return null;
    if (!tokens[position + 1].is_punctuation(.paren_open)) return null;
    return group_close_of(tokens, .{ .end = node.span().end(), .start = position + 1 });
}

fn python_super_class_of(front: *const Front, range: TokenRange) ?u32 {
    const source = front.source;

    assert(front.language == .python);
    assert(range.start < source.len);
    assert(range.end < front.tokens().len);

    const offset = range.start;
    const close = range.end;
    const tokens = front.tokens();
    const open = stream.index_starting_from(Token, tokens, offset) + 1;
    const has_parens = open < close and open < tokens.len and
        tokens[open].is_punctuation(.paren_open);

    if (has_parens) {
        var arguments: [4]Span = undefined;
        const inner = python_span_trim(
            .between(.{
                .start = tokens[open].end(),
                .stop = tokens[close].offset,
            }),
            source,
        );
        const raw = if (inner.length > 0)
            python_split_top(inner, ',', source, &arguments)
        else
            null;

        if (raw orelse 0 > 0) {
            const parsed = python_type_parse(front, arguments[0]) orelse return null;
            return parsed.container orelse resolve_python_class_at(front, parsed.spelled, offset);
        }
    }

    const enclosing = struct_enclosing(front, offset) orelse return null;
    return enclosing.index();
}

fn python_type_parse(front: *const Front, span: Span) ?Shape {
    const source = front.source;

    assert(span.end() <= source.len);
    assert(front.language == .python);

    var current = span;
    var is_coroutine = false;

    for (0..type_unwrap_max) |_| {
        current = python_span_trim(current, source);
        if (current.length == 0) return null;

        if (python_strip_quotes(current, source)) |unquoted| {
            current = unquoted;
            continue;
        }

        if (python_strip_parens(current, source)) |inner| {
            current = inner;
            continue;
        }

        var parts: [4]Span = undefined;
        const bar_count = python_split_top(current, '|', source, &parts) orelse return null;

        if (bar_count > 1) {
            current = python_union_sole(parts[0..bar_count], source) orelse return null;
            continue;
        }

        if (python_find_subscript_open(current, source)) |open_relative| {
            const open_off = current.offset + open_relative;
            const head = python_span_trim(
                .between(.{
                    .start = current.offset,
                    .stop = open_off,
                }),
                source,
            );

            const inner = python_span_trim(
                .between(.{
                    .start = open_off + 1,
                    .stop = current.end() - 1,
                }),
                source,
            );

            switch (python_subscript_step(
                .{ .first = head, .second = inner },
                is_coroutine,
                source,
            )) {
                .invalid => return null,
                .done => |shape| return shape,
                .unwrap => |next| {
                    current = next.span;
                    is_coroutine = next.coroutine;
                    continue;
                },
            }
        }

        return python_path_type_resolve(front, current, span.offset, is_coroutine);
    }

    return null;
}

fn python_subscript_step(
    spans: SpanPair,
    is_coroutine: bool,
    source: []const u8,
) PythonSubscriptStep {
    assert(spans.first.end() <= source.len);
    assert(spans.second.end() <= source.len);

    const last = python_last_segment_of(spans.first, source) orelse return .invalid;
    const name = last.text(source);
    var arguments: [4]Span = undefined;
    const count = python_split_top(spans.second, ',', source, &arguments) orelse return .invalid;

    if (count == 0) return .invalid;
    if (std.mem.eql(u8, name, "Literal")) return .invalid;
    if (scan.word_in(&python_single_wrappers, name)) {
        return .{ .unwrap = .{ .coroutine = is_coroutine, .span = arguments[0] } };
    }

    if (std.mem.eql(u8, name, "Union")) {
        const found = python_union_sole(arguments[0..count], source) orelse return .invalid;
        return .{ .unwrap = .{ .coroutine = is_coroutine, .span = found } };
    }

    if (std.mem.eql(u8, name, "Awaitable")) {
        return .{ .unwrap = .{ .coroutine = true, .span = arguments[0] } };
    }

    if (std.mem.eql(u8, name, "Coroutine")) {
        if (count < 3) return .invalid;
        return .{ .unwrap = .{ .coroutine = true, .span = arguments[2] } };
    }

    if (scan.word_in(&python_sequence_types, name)) {
        var element: ?Span = arguments[0];
        const is_tuple = std.mem.eql(u8, name, "tuple") or std.mem.eql(u8, name, "Tuple");
        const variadic = count == 2 and std.mem.eql(u8, arguments[1].text(source), "...");
        const fixed_multi = is_tuple and !variadic and count > 1;

        if (fixed_multi) {
            for (arguments[1..count]) |argument| {
                if (std.mem.eql(u8, argument.text(source), arguments[0].text(source))) continue;

                element = null;
                break;
            }
        }

        return .{ .done = .{
            .coroutine = is_coroutine,
            .element = element,
            .index_depth = 1,
            .indexed = true,
            .spelled = last,
        } };
    }

    if (scan.word_in(&python_mapping_types, name)) {
        return .{ .done = .{
            .coroutine = is_coroutine,
            .element = if (count >= 2) arguments[1] else null,
            .index_depth = 1,
            .indexed = true,
            .key = arguments[0],
            .spelled = last,
        } };
    }

    return .{ .unwrap = .{ .coroutine = is_coroutine, .span = spans.first } };
}

fn python_path_type_resolve(
    front: *const Front,
    span: Span,
    offset: u32,
    is_coroutine: bool,
) ?Shape {
    const source = front.source;

    assert(span.end() <= source.len);
    assert(offset <= source.len);
    assert(front.language == .python);

    const last = python_last_segment_of(span, source) orelse return null;
    if (scan.word_in(&python_ignored_types, last.text(source))) return null;

    const text = span.text(source);

    if (std.mem.findScalar(u8, text, '.') == null) {
        const class_node = resolve_python_class_at(front, last, offset);
        return .{ .container = class_node, .coroutine = is_coroutine, .spelled = last };
    }

    var start: u32 = 0;
    var node_current: ?u32 = null;

    for (text, 0..) |byte, index| {
        const at_end = byte == '.' or index + 1 == text.len;
        if (!at_end) continue;

        const segment_end: u32 = @intCast(if (byte == '.') index else text.len);
        const segment = python_span_trim(
            .between(.{ .start = span.offset + start, .stop = span.offset + segment_end }),
            source,
        );
        start = @as(u32, @intCast(index)) + 1;

        if (node_current) |parent_id| {
            const lookup: MemberLookup = .{
                .container_node = parent_id,
                .held = "",
                .name = segment.text(source),
            };
            const nested = python_nested_class_of(front, &lookup) orelse return null;

            node_current = nested.container;
        } else {
            node_current = resolve_python_class_at(front, segment, offset);
        }
    }

    return .{ .container = node_current, .coroutine = is_coroutine, .spelled = last };
}

fn python_collection_call_shape(
    front: *const Front,
    held: *const Shape,
    name: []const u8,
    position: u32,
) ?Shape {
    assert(front.language == .python);
    assert(name.len > 0);
    assert(held.indexed);

    if (position != 0) return null;

    const element = held.element orelse return null;
    if (scan.word_in(&.{ "get", "pop", "setdefault" }, name)) {
        return python_type_parse(front, element);
    }
    if (std.mem.eql(u8, name, "values")) {
        return .{ .element = element, .index_depth = 1, .indexed = true, .spelled = held.spelled };
    }

    if (held.key == null) return null;

    if (std.mem.eql(u8, name, "keys")) {
        return .{
            .element = held.key.?,
            .index_depth = 1,
            .indexed = true,
            .spelled = held.spelled,
        };
    }

    return if (std.mem.eql(u8, name, "items")) held.* else null;
}

fn python_walked_input_of(front: *const Front, held: *const Bound) ?Walked {
    assert(front.language == .python);
    assert(held.name.end() <= front.source.len);

    const declaring = held.declaring;
    const is_tuple = declaring.python.kind() == .tuple;
    const container = if (is_tuple) declaring.parent() orelse return null else declaring;
    const iterable: View = if (container.category() == .loop)
        iterable_of(container) orelse return null
    else if (container.python.kind() == .comprehension) blk: {
        var children = container.children();

        if (is_tuple) {
            _ = children.next() orelse return null;
        } else {
            const target = children.next() orelse return null;
            if (!target.span().contains(held.name.offset)) return null;
        }

        break :blk children.next() orelse return null;
    } else return null;

    if (!is_tuple) return .{ .iterable = iterable, .part = .element };

    var targets = declaring.children();
    var slot: ?u32 = null;

    for (0..child_count_max) |index| {
        const child = targets.next() orelse break;
        if (child.span().contains(held.name.offset)) {
            slot = @intCast(index);
            break;
        }
    }

    const position = slot orelse return null;
    const call = iterable.as_call() orelse return null;
    const name_position = call.name_token() orelse return null;
    const call_name = front.tokens()[name_position].text(front.source);

    if (call.receiver()) |receiver| {
        if (!std.mem.eql(u8, call_name, "items")) return null;
        if (position > 1) return null;
        return .{ .iterable = receiver, .part = if (position == 0) .key else .value };
    }

    if (!std.mem.eql(u8, call_name, "enumerate")) return null;
    if (position != 1) return null;

    var arguments = call.arguments();
    return .{ .iterable = arguments.next() orelse return null, .part = .element };
}

fn python_isinstance_narrowing(front: *const Front, receiver: View) ?Shape {
    assert(front.language == .python);
    assert(receiver.index() < front.node_count());

    const target = expression_unwrapped_of(front, receiver);
    const kind = target.python.kind();
    const eligible = kind == .name_node or kind == .attribute;
    if (!eligible) return null;

    var child = receiver;

    for (0..frame_depth_max) |_| {
        const parent = child.parent() orelse return null;
        const context: NarrowContext = .{ .child = child, .parent = parent, .target = target };

        switch (python_parent_narrowing(front, &context)) {
            .found => |shape| return shape,
            .stop => return null,
            .none => {},
        }

        switch (parent.python.kind()) {
            .function_def, .async_function_def, .class_def, .lambda => return null,
            else => {},
        }

        child = parent;
    }

    return null;
}

fn python_parent_narrowing(front: *const Front, context: *const NarrowContext) NarrowStep {
    assert(front.language == .python);
    assert(context.parent.index() < context.child.index());
    assert(context.target.index() < front.node_count());

    const parent = context.parent;
    const child = context.child;
    const target = context.target;

    switch (parent.python.kind()) {
        .bool_op => {
            if (parent.python.token_first(.and_keyword) == null) return .none;

            var terms = parent.children();

            for (0..child_count_max) |_| {
                const term = terms.next() orelse return .none;
                if (term.index() == child.index()) return .none;
                if (python_isinstance_from_cond(
                    front,
                    &.{ .first = term, .second = target },
                    false,
                )) |found| {
                    return .{ .found = found };
                }
            }

            return .none;
        },
        .if_exp, .@"if" => {
            var parts = parent.children();
            const first = parts.next() orelse return .none;
            const second = parts.next() orelse return .none;
            const is_exp = parent.python.kind() == .if_exp;
            const cond = if (is_exp) second else first;
            const negated = if (is_exp) blk: {
                const else_arm = parts.next() orelse return .none;
                if (child.index() == first.index()) break :blk false;
                if (child.index() == else_arm.index()) break :blk true;
                return .none;
            } else blk: {
                if (child.index() == cond.index()) return .none;
                break :blk child.index() != second.index();
            };

            if (python_isinstance_from_cond(
                front,
                &.{ .first = cond, .second = target },
                negated,
            )) |found| {
                return .{ .found = found };
            }

            return .none;
        },
        .block => return python_block_narrowing(front, context),
        else => return .none,
    }
}

fn python_block_narrowing(front: *const Front, context: *const NarrowContext) NarrowStep {
    assert(front.language == .python);
    assert(context.parent.index() < context.child.index());
    assert(context.target.index() < front.node_count());

    const block = context.parent;
    const stop_statement = context.child;
    const target = context.target;
    var children = block.children();
    var narrowed: ?Shape = null;
    var reassigned = false;

    for (0..child_count_max) |_| {
        const statement = children.next() orelse break;
        if (statement.index() == stop_statement.index()) break;

        if (python_statement_assigns_target(front, &.{ .first = statement, .second = target })) {
            narrowed = null;
            reassigned = true;

            continue;
        }

        if (statement.python.kind() == .assert) {
            const cond = statement.child_first() orelse continue;
            if (python_isinstance_from_cond(
                front,
                &.{ .first = cond, .second = target },
                false,
            )) |found| {
                narrowed = found;
            }
        } else if (statement.python.kind() == .@"if") {
            var parts = statement.children();
            const cond = parts.next() orelse continue;
            const body = parts.next() orelse continue;
            if (parts.next() != null) continue;

            const last = body.children().last() orelse continue;
            const exits = switch (last.python.kind()) {
                .@"break", .@"continue", .raise, .@"return" => true,
                else => false,
            };

            if (!exits) continue;
            if (python_isinstance_from_cond(
                front,
                &.{ .first = cond, .second = target },
                true,
            )) |found| {
                narrowed = found;
            }
        } else {}
    }

    if (narrowed) |found| return .{ .found = found };
    if (reassigned) return .stop;
    return .none;
}

fn python_isinstance_term(front: *const Front, pair: *const ViewPair, negated: bool) ?Shape {
    assert(front.language == .python);
    assert(pair.first.index() < front.node_count());
    assert(pair.second.index() < front.node_count());

    const expression = pair.first;
    const target = pair.second;

    if (!negated) return python_isinstance_call_match(front, pair);
    if (expression.python.kind() != .unary_op) return null;
    if (expression.python.token_first(.not_keyword) == null) return null;

    const inner = expression_unwrapped_of(front, expression.child_first() orelse return null);
    return python_isinstance_call_match(front, &.{ .first = inner, .second = target });
}

fn python_isinstance_from_cond(front: *const Front, pair: *const ViewPair, negated: bool) ?Shape {
    assert(front.language == .python);
    assert(pair.first.index() < front.node_count());
    assert(pair.second.index() < front.node_count());

    const target = pair.second;
    const held = expression_unwrapped_of(front, pair.first);
    if (python_isinstance_term(front, &.{ .first = held, .second = target }, negated)) |found| {
        return found;
    }

    if (held.python.kind() != .bool_op) return null;
    if (held.python.token_first(if (negated) .or_keyword else .and_keyword) == null) return null;

    var terms = held.children();

    for (0..child_count_max) |_| {
        const term = expression_unwrapped_of(front, terms.next() orelse break);
        if (python_isinstance_term(front, &.{ .first = term, .second = target }, negated)) |found| {
            return found;
        }
    }

    return null;
}

fn python_isinstance_call_match(front: *const Front, pair: *const ViewPair) ?Shape {
    assert(front.language == .python);
    assert(pair.first.index() < front.node_count());
    assert(pair.second.index() < front.node_count());

    const call = pair.first.as_call() orelse return null;
    if (call.receiver() != null) return null;

    const name_span = front.tokens()[call.name_token() orelse return null].span();
    if (!std.mem.eql(u8, name_span.text(front.source), "isinstance")) return null;
    if (declaring_view_of(front, name_span) != null) return null;

    var arguments = call.arguments();
    const subject = arguments.next() orelse return null;
    const class_argument = arguments.next() orelse return null;
    if (arguments.next() != null) return null;

    const unwrapped = expression_unwrapped_of(front, subject);
    if (!python_expression_matches_target(front, &.{ .first = unwrapped, .second = pair.second })) {
        return null;
    }

    const argument_view = expression_unwrapped_of(front, class_argument);
    if (argument_view.python.kind() == .tuple) {
        var elements = argument_view.children();
        const first = elements.next() orelse return null;
        return if (elements.next() == null) python_type_parse(front, first.span()) else null;
    }

    return python_type_parse(front, argument_view.span());
}

fn python_expression_matches_target(front: *const Front, pair: *const ViewPair) bool {
    const source = front.source;

    assert(front.language == .python);
    assert(pair.first.index() < front.node_count());
    assert(pair.second.index() < front.node_count());

    const left = pair.first;
    const right = pair.second;
    const ltext = scan.trim_ascii(left.span().text(source));
    const rtext = scan.trim_ascii(right.span().text(source));
    if (!std.mem.eql(u8, ltext, rtext)) return false;

    const both_names = left.python.kind() == .name_node and right.python.kind() == .name_node;
    if (!both_names) return true;

    const bindings = front.bindings();
    const lref = bindings.reference_bound_named(left.span()) orelse return true;
    const rref = bindings.reference_bound_named(right.span()) orelse return true;
    return bindings.reference_at(lref).resolution.bound ==
        bindings.reference_at(rref).resolution.bound;
}

fn python_statement_assigns_target(front: *const Front, pair: *const ViewPair) bool {
    assert(front.language == .python);
    assert(pair.first.index() < front.node_count());
    assert(pair.second.index() < front.node_count());

    const statement = pair.first;
    const target = pair.second;
    const end = statement.span().end();

    for (statement.index()..@min(front.node_count(), statement.index() + child_count_max)) |index| {
        const node = front.view(@intCast(index)) orelse break;
        if (node.span().offset >= end) break;

        const lhs: ?View = switch (node.python.kind()) {
            .ann_assign, .assign, .async_for, .aug_assign => node.child_first(),
            .delete, .@"for", .named_expr => node.child_first(),
            .with_item => blk: {
                var children = node.children();
                _ = children.next() orelse break :blk null;
                break :blk children.next();
            },
            else => null,
        };

        if (lhs) |written| {
            const pair_match: ViewPair = .{
                .first = expression_unwrapped_of(front, written),
                .second = target,
            };
            if (python_expression_matches_target(front, &pair_match)) return true;
        }
    }

    return false;
}

fn generic_owner_name_of(front: *const Front, node: View) ?Span {
    assert(node.category() == .@"struct");
    assert(front.source.len <= std.math.maxInt(u32));

    if (front.language != .zig) return null;

    var current = node;

    for (0..frame_depth_max) |_| {
        const parent = current.parent() orelse return null;
        const kind = parent.zig.kind();
        const wraps = kind == .grouped_expression or kind == .@"comptime";

        if (wraps) {
            current = parent;
            continue;
        }

        if (kind != .@"return") return null;

        const owner = owner_of(parent) orelse return null;
        const name = (owner.as_function() orelse return null).name_token() orelse return null;
        return front.tokens()[name].span();
    }

    return null;
}

fn declared_container_node_of(front: *const Front, name: Span) ?u32 {
    assert(name.end() <= front.source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    if (!tracks_container_node(front.language)) return null;
    return if (declared_container_of(front, name)) |container| container.index() else null;
}

test Calls {
    const gpa = std.testing.allocator;
    const source = "fn helper() -> u32 {\n    1\n}\n\nfn open() -> u32 {\n    helper()\n}\n";
    var scratch: Scratch = undefined;

    try scratch.init(gpa, &capacity_test, .initOne(.rust));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity_test, .rust);
    defer front.deinit(gpa);

    try front.parse(&scratch, .of(.rust), source, &.{});

    var calls: Calls = undefined;

    try calls.init(gpa, .{
        .edge_count_max = 16,
        .function_count_max = 16,
        .node_count_max = capacity_test.node_count_max,
    });

    defer calls.deinit(gpa);

    calls.build(&front, &returns_test);

    const open = calls.function_of("open").?;
    const edges = calls.edges_of(open);
    const target = calls.functions()[edges[0].target];

    try std.testing.expectEqual(2, calls.functions().len);
    try std.testing.expectEqual(1, edges.len);
    try std.testing.expectEqualStrings("helper", target.name.text(source));
}

test "a fallible return is read from the markers" {
    try std.testing.expect(is_fallible("Result<(), Error>", &.{"Result<"}));
    try std.testing.expect(is_fallible("error", &.{}));
    try std.testing.expect(is_fallible("?u32", &.{"?"}));
    try std.testing.expect(!is_fallible("u32", &.{"Result<"}));
    try std.testing.expect(!is_fallible("", &.{"Result<"}));
    try std.testing.expect(Calls.is_value("u32"));
    try std.testing.expect(!Calls.is_value("void"));
    try std.testing.expect(!Calls.is_value(""));
}

pub fn bridge_index_nodes(calls: *Calls) void {
    assert(calls.nodes.empty());
    assert(calls.rows.count() <= calls.rows.capacity());

    calls.nodes_index();
}

pub fn bridge_lookup_declaring_view(front: *const Front, name: Span) ?Bound {
    assert(name.end() <= front.source.len);
    assert(front.source.len <= std.math.maxInt(u32));

    return declaring_view_of(front, name);
}

pub fn bridge_lookup_field(
    calls: *const Calls,
    front: *const Front,
    lookup: *const MemberLookup,
) ?Shape {
    assert(front.source.len <= std.math.maxInt(u32));
    assert(lookup.name.len > 0);

    return calls.field_type_in(front, lookup);
}

pub fn bridge_lookup_function_view(
    calls: *const Calls,
    front: *const Front,
    binding: u32,
) ?View {
    assert(binding < front.bindings().count());
    assert(front.source.len <= std.math.maxInt(u32));

    const held = front.bindings().at(binding);
    return calls.function_view_of(front, binding, &held);
}

pub fn bridge_lookup_method(
    calls: *const Calls,
    front: *const Front,
    lookup: *const MemberLookup,
) ?u32 {
    assert(front.source.len <= std.math.maxInt(u32));
    assert(lookup.name.len > 0);

    return calls.method_position_in(front, lookup);
}

pub fn bridge_lookup_method_direct(
    calls: *const Calls,
    front: *const Front,
    lookup: *const MemberLookup,
) ?u32 {
    assert(front.source.len <= std.math.maxInt(u32));
    assert(lookup.name.len > 0);

    return calls.method_direct_in(front, lookup);
}

pub fn bridge_lookup_names_start(
    calls: *const Calls,
    options: *const struct { name: []const u8, source: []const u8 },
) u32 {
    assert(options.name.len > 0);
    assert(options.source.len <= std.math.maxInt(u32));

    return calls.names_start(&.{ .first = options.name, .second = options.source });
}

pub fn bridge_lookup_result(calls: *const Calls, front: *const Front, row: u32) ?Shape {
    assert(row < calls.rows.count());
    assert(front.source.len <= std.math.maxInt(u32));

    return calls.result_shape_of(front, &calls.rows.const_slice()[row], 0);
}

pub fn bridge_lookup_row_of_binding(calls: *const Calls, binding: u32) ?u32 {
    assert(binding < std.math.maxInt(u32));
    assert(calls.rows.count() <= calls.rows.capacity());

    return calls.row_of_binding(binding);
}

pub fn bridge_lookup_row_of_node(calls: *const Calls, node: u32) ?u32 {
    assert(node < std.math.maxInt(u32));
    assert(calls.nodes.count() <= calls.rows.count());

    return calls.row_of_node(node);
}

pub fn bridge_push_edge(calls: *Calls, node: View, call: Span, target: u32) error{Truncated}!void {
    assert(node.index() < node.node_count());
    assert(target < calls.rows.count());

    return calls.edges_push(node, call, target);
}

pub fn bridge_push_field(
    calls: *Calls,
    spans: SpanPair,
    container_node: ?u32,
    shape: *const Shape,
    inferred: bool,
) error{Truncated}!void {
    assert(spans.first.length > 0);
    assert(spans.second.length > 0);
    assert(shape.spelled.length > 0);
    if (container_node) |id| assert(id < std.math.maxInt(u32));

    return calls.field_push(spans, container_node, shape, inferred);
}

pub fn bridge_push_function(
    calls: *Calls,
    front: *const Front,
    returns: *const Calls.Returns,
    name: Span,
    node: View,
) error{Truncated}!void {
    assert(name.end() <= front.source.len);
    assert(node.index() < front.node_count());

    return calls.function_push(front, returns, .{ .binding = null, .name = name, .node = node });
}

pub fn bridge_shapes_agree(
    pair: *const struct { left: Shape, right: Shape },
    source: []const u8,
) bool {
    assert(pair.left.spelled.end() <= source.len);
    assert(pair.right.spelled.end() <= source.len);

    return shapes_agree(&.{ .left = pair.left, .right = pair.right }, source);
}

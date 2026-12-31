const std = @import("std");
const assert = std.debug.assert;
const Binding = @import("../binding.zig").Bindings.Binding;
const Call = @import("../view.zig").View.Call;
const Calls = calls_module.Calls;
const Front = @import("../front.zig").Front;
const Language = @import("../language.zig").Language;
const MemberChains = @import("member_chains.zig").MemberChains;
const MemberLookup = calls_module.MemberLookup;
const Members = @import("members.zig").Members;
const Reference = @import("../binding.zig").Bindings.Reference;
const Shape = calls_module.Shape;
const Span = @import("../../stdx.zig").bounded.Span;
const Spines = @import("spines.zig");
const Token = @import("../token.zig");
const TreeType = @import("../tree.zig").TreeType;
const TypeNames = @import("type_names.zig").TypeNames;
const PRNG = @import("../../testing/prng.zig");
const View = @import("../view.zig").View;
const calls_module = @import("../calls.zig");
const child_count_max = @import("../view.zig").child_count_max;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const js_ast = @import("../javascript.zig").ast;
const js_kind = @import("../javascript.zig").kind;
const keys_equal = @import("../javascript.zig").property_key.keys_equal;
const namespaces = @import("namespaces.zig");
const property_key = @import("../javascript.zig").property_key;
const reference_count_max = @import("../binding.zig").reference_count_max;
const scan = @import("../../text.zig").scan;
const types_named = @import("type_names.zig").types_named;

pub const Accessor = enum {
    any,
    getter,
    method,
    setter,
};

pub const Ancestors = struct {
    count: u32,
    nodes: [inheritance_depth_max]u32,

    fn push(ancestors: *Ancestors, options: struct { base_node: u32, start_node: u32 }) void {
        assert(ancestors.count <= inheritance_depth_max);
        assert(options.base_node < std.math.maxInt(u32));

        const held = ancestors.nodes[0..ancestors.count];

        if (options.base_node == options.start_node) return;
        if (std.mem.findScalar(u32, held, options.base_node) != null) return;
        if (ancestors.count == inheritance_depth_max) return;

        ancestors.nodes[ancestors.count] = options.base_node;
        ancestors.count += 1;

        assert(ancestors.count > 0);
    }
};

pub const CallTarget = struct {
    forwarded: bool,
    name: u32,
    receiver: ?View,
};

pub const Container = struct {
    anonymous: bool = false,
    name: ?Span,
    node: u32,
};

pub const ForOfInput = struct {
    iterable: View,
    part: Part,

    pub const Part = enum { element, entry, key };
};

pub const MemberAccess = enum {
    any,
    instance,
    static,
};

pub const MemberUse = enum {
    none,
    read,
    read_write,
    write,
};

pub const NarrowStep = union(enum) {
    found: TypeShape,
    none,
    stop,
};

pub const Concrete = struct {
    contained: bool,
    position: u32,
    scope: u32,
    static: bool,

    fn of(front: *const Front, row: *const Calls.Function, position: u32) ?Concrete {
        assert(is_script(front.language));
        assert(position < std.math.maxInt(u32));

        const node = front.view(row.node) orelse return null;
        const scope = row.container_node orelse enclosing_block_of(node) orelse scope_none;

        return .{
            .contained = row.container_node != null,
            .position = position,
            .scope = scope,
            .static = is_static_row(front, node),
        };
    }

    fn scope_order(pair: struct { left: *const Concrete, right: *const Concrete }) std.math.Order {
        assert(pair.left.position < std.math.maxInt(u32));
        assert(pair.right.position < std.math.maxInt(u32));

        if (pair.left.scope != pair.right.scope) {
            return std.math.order(pair.left.scope, pair.right.scope);
        }

        const contained = std.math.order(
            @intFromBool(pair.left.contained),
            @intFromBool(pair.right.contained),
        );

        if (contained != .eq) return contained;

        return std.math.order(@intFromBool(pair.left.static), @intFromBool(pair.right.static));
    }
};

const ConcreteNames = struct {
    rows: []const Calls.Function,
    source: []const u8,

    fn before(bound: ConcreteBound, concrete: Concrete) bool {
        assert(bound.concrete.position < bound.names.rows.len);
        assert(concrete.position < bound.names.rows.len);

        return bound.names.order(.{ .left = &concrete, .right = &bound.concrete }) == .lt;
    }

    fn less(names: ConcreteNames, left: Concrete, right: Concrete) bool {
        assert(left.position < names.rows.len);
        assert(right.position < names.rows.len);

        return switch (names.order(.{ .left = &left, .right = &right })) {
            .lt => true,
            .gt => false,
            .eq => left.position < right.position,
        };
    }

    fn order(
        names: *const ConcreteNames,
        pair: struct { left: *const Concrete, right: *const Concrete },
    ) std.math.Order {
        assert(pair.left.position < names.rows.len);
        assert(pair.right.position < names.rows.len);

        const scope = Concrete.scope_order(.{ .left = pair.left, .right = pair.right });
        if (scope != .eq) return scope;

        return property_key.keys_order(&.{
            .left = names.rows[pair.left.position].name.text(names.source),
            .right = names.rows[pair.right.position].name.text(names.source),
        });
    }
};

const ConcreteBound = struct {
    concrete: Concrete,
    names: ConcreteNames,
};

const NarrowingKey = enum(u32) {
    _,

    fn of(source: []const u8, target: View) NarrowingKey {
        assert(target == .javascript);
        assert(target.span().end() <= source.len);

        const text = scan.trim_ascii(target.span().text(source));
        const prefix = text[0..@min(text.len, target_key_bytes_max)];
        const digest: u32 = @truncate(std.hash.Wyhash.hash(text.len, prefix));

        return @fromBackingInt(digest);
    }
};

pub const Narrowing = struct {
    block: u32,
    key: NarrowingKey,
    statement: u32,

    fn less(context: void, left: Narrowing, right: Narrowing) bool {
        _ = context;
        assert(left.block <= left.statement);
        assert(right.block <= right.statement);

        if (left.key != right.key) return @backingInt(left.key) < @backingInt(right.key);
        if (left.block != right.block) return left.block < right.block;

        return left.statement < right.statement;
    }
};

pub const Primary = struct {
    binding: u32,
    row: ?u32,
};

pub const ReceiverShapes = struct {
    count: u32 = 0,
    items: [targets_max]Shape = undefined,

    pub fn clear(shapes: *ReceiverShapes) void {
        assert(shapes.count <= targets_max);

        shapes.count = 0;
    }

    pub fn fill(shapes: *ReceiverShapes, held: []const Shape) void {
        assert(shapes.count <= targets_max);
        assert(held.len <= targets_max);

        @memcpy(shapes.items[0..held.len], held);
        shapes.count = @intCast(held.len);
    }

    pub fn push(shapes: *ReceiverShapes, shape: Shape, source: []const u8) void {
        assert(shapes.count <= targets_max);
        assert(source.len <= std.math.maxInt(u32));
        assert(shape.spelled.end() <= source.len);

        if (shapes.count >= targets_max) return;

        for (shapes.items[0..shapes.count]) |existing| {
            if (calls_module.bridge_shapes_agree(&.{ .left = existing, .right = shape }, source)) {
                return;
            }
        }

        shapes.items[shapes.count] = shape;
        shapes.count += 1;
    }

    pub fn slice(shapes: *const ReceiverShapes) []const Shape {
        assert(shapes.count <= targets_max);

        return shapes.items[0..shapes.count];
    }
};

pub const ShapeForm = enum {
    entries,
    entry,
    plain,
};

const Sought = struct {
    name: []const u8,
    offset: u32,
};

pub const TypeOrigin = struct {
    scope: ?View,
    span: Span,
};

pub const ThisContext = struct {
    access: MemberAccess,
    container: Container,
};

pub const TypeShape = struct {
    container: ?u32 = null,
    coroutine: bool = false,
    element: ?Span = null,
    index_depth: u8 = 0,
    indexed: bool = false,
    key: ?Span = null,
    spelled: Span,
};

const SpanPair = struct {
    first: Span,
    second: Span,
};

const ViewPair = struct {
    first: View,
    second: View,
};

const BlockStatement = struct {
    block: View,
    statement: View,
};

const ConditionWalk = struct {
    count: u32,
    index: u32,
    join: js_kind.Kind,
    work: [cond_work_max]View,

    fn init(condition: View, negated: bool) ConditionWalk {
        assert(condition == .javascript);
        assert(condition.index() < condition.node_count());

        var walk: ConditionWalk = .{
            .count = 1,
            .index = 0,
            .join = if (negated) .bar_bar else .ampersand_ampersand,
            .work = undefined,
        };

        walk.work[0] = condition;

        return walk;
    }

    fn next(walk: *ConditionWalk) ?View {
        assert(walk.index <= walk.count);
        assert(walk.count <= cond_work_max);

        if (walk.index == walk.count) return null;

        const item = unwrap_value_down(walk.work[walk.index]);

        walk.index += 1;

        if (item.javascript.kind() != .binary_expression) return item;
        if (!item.javascript.holds(walk.join)) return item;

        var parts = item.children();
        const left = parts.next() orelse return item;
        const right = parts.next() orelse return item;

        walk.push(left);
        walk.push(right);

        return item;
    }

    fn push(walk: *ConditionWalk, part: View) void {
        assert(part == .javascript);
        assert(walk.count <= cond_work_max);

        if (walk.count == cond_work_max) return;

        walk.work[walk.count] = part;
        walk.count += 1;
    }
};

const NarrowContext = struct {
    child: View,
    key: NarrowingKey,
    parent: View,
    target: View,
};

const BindingTargets = struct {
    count: u32 = 0,
    items: [targets_max]u32 = undefined,

    fn const_slice(targets: *const BindingTargets) []const u32 {
        assert(targets.count <= targets_max);

        return targets.items[0..targets.count];
    }

    fn full(targets: *const BindingTargets) bool {
        assert(targets.count <= targets_max);

        return targets.count == targets_max;
    }

    fn push(targets: *BindingTargets, row: u32) void {
        assert(!targets.full());
        assert(row < std.math.maxInt(u32));

        targets.items[targets.count] = row;
        targets.count += 1;
    }
};

const SplitArgs = struct {
    count: u32,
    items: [split_items_max]Span,
};

const MemberChain = struct {
    base: Container,
    properties: [frame_depth_max]Span,
    property_count: u32,

    fn hash_of(
        chain: *const MemberChain,
        front: *const Front,
        prefix_length: u32,
    ) MemberChains.Hash {
        assert(prefix_length > 0);
        assert(prefix_length <= chain.property_count);

        var hash: MemberChains.Hash = .at(chain.base.node);

        for (0..prefix_length) |step| {
            hash.extend(chain.properties[chain.property_count - 1 - step].text(front.source));
        }

        return hash;
    }
};

const ThisStep = union(enum) {
    continue_from: View,
    done: ThisContext,
    none,
};

const TypeWork = struct {
    count: u32 = 0,
    items: [targets_max * 2]Item = undefined,

    const Item = struct {
        coroutine: bool,
        depth: u8,
        scope: ?u32,
        span: Span,
    };

    fn push(work: *TypeWork, item: Item) void {
        assert(work.count <= work.items.len);
        assert(item.depth <= type_unwrap_max);

        if (work.count >= work.items.len) return;

        work.items[work.count] = item;
        work.count += 1;
    }
};

const GenericStep = union(enum) {
    done: TypeShape,
    invalid,
    unwrap: struct { coroutine: bool, span: Span },
};

const CallbackSlot = struct {
    function: View,
    slot: u32,
};

pub const ContainerMatch = union(enum) {
    ambiguous,
    missing,
    unique: u32,
};

const EmitOutcome = enum { emitted, none, truncated };

const MethodShapesEmit = struct {
    call_node: View,
    is_this: bool,
    method: []const u8,
    shapes: []const Shape,
};

const SubclassDispatch = struct {
    access: MemberAccess,
    accessor: Accessor,
    base_node: u32,
    call_node: View,
    call_span: Span,
    name: []const u8,
    skip: ?u32,
};

const AccessorEmit = struct {
    kind: Accessor,
    member_node: View,
    name: []const u8,
    object_unwrapped: View,
    shapes: []const Shape,
};

pub const SpineStep = union(enum) {
    awaited,
    call: []const u8,
    for_of: ForOfInput.Part,
    index: u32,
    key: []const u8,
    member: []const u8,
    spread_array,
    subscript,
    wrap_array,
};

const SpineBase = union(enum) {
    branch: View,
    remembered: Spines.Entry,
    resolved,
};

const SpineCursor = struct {
    current: View,
    hops: u32,
    shapes: *ReceiverShapes,
    spines: *Spines,
    start: u32,
    truncated: bool,

    fn begin(calls: *const Calls, current: View, out: *ReceiverShapes) SpineCursor {
        assert(current == .javascript);

        const spines = calls.spines;
        const start = spines.steps.count();

        assert(start <= Spines.walk_steps_max);

        out.clear();

        return .{
            .current = current,
            .hops = 0,
            .shapes = out,
            .spines = spines,
            .start = start,
            .truncated = false,
        };
    }

    fn end(cursor: *SpineCursor) void {
        assert(cursor.start <= cursor.spines.steps.count());

        cursor.spines.steps.truncate(cursor.start);

        assert(cursor.steps().len == 0);
    }

    fn index_pop(cursor: *SpineCursor) ?u32 {
        const held = cursor.steps();

        assert(held.len <= Spines.walk_steps_max);

        if (held.len == 0) return null;

        const slot = switch (held[held.len - 1].action) {
            .index => |slot| slot,
            .key => |name| index_of_key(name) orelse return null,
            else => return null,
        };

        cursor.spines.steps.truncate(cursor.spines.steps.count() - 1);

        assert(cursor.steps().len + 1 == held.len);

        return slot;
    }

    fn push(cursor: *SpineCursor, step: *const SpineStep) bool {
        return cursor.push_step(.{ .action = step.*, .node = null });
    }

    fn push_node(cursor: *SpineCursor, node: View, step: *const SpineStep) bool {
        assert(node.index() == cursor.current.index());

        return cursor.push_step(.{
            .action = step.*,
            .node = if (cursor.hops == 0) node.index() else null,
        });
    }

    fn push_step(cursor: *SpineCursor, step: Spines.Step) bool {
        if (step.node) |index| assert(index < cursor.current.node_count());

        const count = cursor.steps().len;

        assert(count <= Spines.walk_steps_max);

        if (count == Spines.walk_steps_max) {
            cursor.truncated = true;

            return false;
        }

        cursor.spines.steps.push(step);

        assert(cursor.steps().len == count + 1);

        return true;
    }

    fn steps(cursor: *const SpineCursor) []const Spines.Step {
        assert(cursor.start <= cursor.spines.steps.count());

        return cursor.spines.steps.const_slice()[cursor.start..];
    }
};

const SpineAction = union(enum) {
    advance,
    branch: View,
    done: Shape,
    done_shapes,
    none,
};

pub const inheritance_depth_max: u32 = 32;
pub const targets_max: u32 = 256;
const array_slot_count_max: u32 = 64;
const branch_work_max: u32 = 16;
const cond_work_max: u32 = 16;
const inference_depth_max: u32 = 8;
const scope_none: u32 = std.math.maxInt(u32);
const split_items_max = targets_max;
const target_key_bytes_max: u32 = 64;
const type_unwrap_max: u32 = 8;
const with_child_max: u32 = 3;

const ignored_types = [_][]const u8{
    "any",
    "bigint",
    "boolean",
    "never",
    "null",
    "number",
    "object",
    "string",
    "symbol",
    "undefined",
    "unknown",
    "void",
};

const nullish_types = [_][]const u8{
    "never",
    "null",
    "undefined",
    "void",
};

const mapping_wrappers = [_][]const u8{
    "Map",
    "ReadonlyMap",
    "Record",
    "WeakMap",
};

const sequence_wrappers = [_][]const u8{
    "Array",
    "AsyncIterable",
    "AsyncIterableIterator",
    "Generator",
    "Iterable",
    "IterableIterator",
    "Iterator",
    "ReadonlyArray",
    "ReadonlySet",
    "Set",
};

const single_wrappers = [_][]const u8{
    "Awaited",
    "NonNullable",
    "Partial",
    "Readonly",
    "Required",
};

const exports_node: u32 = 0;

pub fn is_script(language: Language) bool {
    const script = language == .javascript or language == .typescript;

    if (language == .javascript) assert(script);
    if (language == .python) assert(!script);

    return script;
}

pub fn is_class_kind(kind: js_kind.Kind) bool {
    const is_class = switch (kind) {
        .abstract_class_declaration, .class, .class_declaration => true,
        else => false,
    };

    if (kind == .class_declaration) assert(is_class);
    if (kind == .object) assert(!is_class);

    return is_class;
}

pub fn is_signature_kind(kind: js_kind.Kind) bool {
    const signature = switch (kind) {
        .abstract_method_signature, .function_signature, .method_signature => true,
        else => false,
    };

    if (kind == .method_signature) assert(signature);
    if (kind == .method_definition) assert(!signature);

    return signature;
}

pub fn is_concrete_function_kind(kind: js_kind.Kind) bool {
    const concrete = switch (kind) {
        .function_declaration, .generator_function_declaration, .method_definition => true,
        else => false,
    };

    if (kind == .method_definition) assert(concrete);
    if (kind == .method_signature) assert(!concrete);

    return concrete;
}

pub fn is_namespace_kind(kind: js_kind.Kind) bool {
    const namespace = switch (kind) {
        .internal_module, .module => true,
        else => false,
    };

    if (kind == .internal_module) assert(namespace);
    if (kind == .object) assert(!namespace);

    return namespace;
}

fn is_method_kind(kind: js_kind.Kind) bool {
    const method = switch (kind) {
        .abstract_method_signature, .method_definition, .method_signature => true,
        else => false,
    };

    if (kind == .method_definition) assert(method);
    if (kind == .object) assert(!method);

    return method;
}

fn is_function_declaration_kind(kind: js_kind.Kind) bool {
    const declaration = switch (kind) {
        .function_declaration, .generator_function_declaration => true,
        else => false,
    };

    if (kind == .function_declaration) assert(declaration);
    if (kind == .object) assert(!declaration);

    return declaration;
}

fn is_parameter_kind(kind: js_kind.Kind) bool {
    const parameter = switch (kind) {
        .optional_parameter, .required_parameter => true,
        else => false,
    };

    if (kind == .required_parameter) assert(parameter);
    if (kind == .object) assert(!parameter);

    return parameter;
}

fn is_pattern_kind(kind: js_kind.Kind) bool {
    const pattern = switch (kind) {
        .array_pattern,
        .assignment_pattern,
        .object_assignment_pattern,
        .object_pattern,
        .pair_pattern,
        .rest_pattern,
        => true,
        else => false,
    };

    if (kind == .array_pattern) assert(pattern);
    if (kind == .variable_declarator) assert(!pattern);

    return pattern;
}

fn is_member_access(kind: js_kind.Kind) bool {
    const access = switch (kind) {
        .member_expression, .subscript_expression => true,
        else => false,
    };

    if (kind == .member_expression) assert(access);
    if (kind == .call_expression) assert(!access);

    return access;
}

fn is_object_or_class_kind(kind: js_kind.Kind) bool {
    const container = kind == .object or is_class_kind(kind);

    if (kind == .object) assert(container);
    if (kind == .identifier_node) assert(!container);

    return container;
}

pub fn stripped_name_span(source: []const u8, token: Token) Span {
    assert(source.len <= std.math.maxInt(u32));
    assert(token.end() <= source.len);

    if (token.kind != .string) return token.span();
    if (token.length == 0) return token.span();

    const first = source[token.offset];
    const last = source[token.end() - 1];
    const quoted = token.length > 1 and (first == '"' or first == '\'') and first == last;

    if (!quoted) {
        if (token.offset == 0) return token.span();
        if (source[token.offset - 1] != '`') return token.span();
        if (!property_key.quotes_carry_meaning(token.text(source))) return token.span();
        return .{ .offset = token.offset - 1, .length = token.length + 2 };
    }

    if (token.length == 2) return token.span();

    const content = source[token.offset + 1 .. token.end() - 1];
    if (property_key.quotes_carry_meaning(content)) return token.span();

    return .{ .offset = token.offset + 1, .length = token.length - 2 };
}

pub fn accessor_kind(front: *const Front, node: View) Accessor {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    const kind = node.javascript.kind();
    const eligible = kind == .method_definition or
        kind == .method_signature or
        kind == .abstract_method_signature;

    if (!eligible) return .method;

    const source = front.source;
    const tokens = front.tokens();
    var positions = node.javascript.positions();

    for (0..child_count_max) |_| {
        const position = positions.next() orelse break;

        assert(position < tokens.len);
        if (tokens[position].kind != .identifier) continue;

        const word = tokens[position].text(source);
        if (std.mem.eql(u8, word, "get")) return .getter;
        if (std.mem.eql(u8, word, "set")) return .setter;
    }

    return .method;
}

pub fn member_name_token(front: *const Front, node: View) ?u32 {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    var children = node.javascript.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;

        switch (child.kind()) {
            .accessibility_modifier, .decorator, .override_modifier => continue,
            .formal_parameters, .statement_block, .type_annotation, .type_parameters => return null,
            .computed_property_name => return computed_literal_token(&child),
            .identifier_node,
            .number_node,
            .private_property_identifier,
            .property_identifier,
            .string_node,
            => {
                var positions = child.positions();
                return positions.next();
            },
            else => return null,
        }
    }

    return null;
}

fn computed_literal_token(computed: *const js_ast.View) ?u32 {
    assert(computed.kind() == .computed_property_name);
    assert(computed.node < computed.tree.count());

    var current = computed.child_first() orelse return null;

    for (0..frame_depth_max) |_| {
        switch (current.kind()) {
            .parenthesized_expression => current = current.child_first() orelse return null,
            .number_node, .string_node, .template_string => return literal_token_of(&current),
            else => return null,
        }
    }

    return null;
}

pub fn unwrap_value_down(node: View) View {
    assert(node == .javascript);
    assert(node.index() < node.node_count());

    var current = node;

    for (0..frame_depth_max) |_| {
        switch (current.javascript.kind()) {
            .as_expression,
            .instantiation_expression,
            .non_null_expression,
            .parenthesized_expression,
            .satisfies_expression,
            => current = current.child_first() orelse return current,
            .type_assertion => {
                var children = current.children();
                _ = children.next() orelse return current;
                current = children.next() orelse return current;
            },
            else => return current,
        }
    }

    return current;
}

pub fn unwrap_value_up(node: View) View {
    assert(node == .javascript);
    assert(node.index() < node.node_count());

    var current = node;

    for (0..frame_depth_max) |_| {
        const parent = current.parent() orelse return current;

        switch (parent.javascript.kind()) {
            .as_expression,
            .instantiation_expression,
            .non_null_expression,
            .parenthesized_expression,
            .satisfies_expression,
            .type_assertion,
            => current = parent,
            else => return current,
        }
    }

    return current;
}

fn class_own_name_of(front: *const Front, class_node: View) ?Span {
    assert(is_script(front.language));
    assert(is_class_kind(class_node.javascript.kind()));

    const tokens = front.tokens();
    var children = class_node.javascript.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;

        switch (child.kind()) {
            .class_body, .class_heritage, .type_parameters => break,
            .identifier_node, .type_identifier => {
                var positions = child.positions();
                const position = positions.next() orelse break;

                assert(position < tokens.len);

                return tokens[position].span();
            },
            else => {},
        }
    }

    return null;
}

pub fn class_name_of(front: *const Front, class_node: View) ?Span {
    assert(is_script(front.language));
    assert(is_class_kind(class_node.javascript.kind()));

    if (class_own_name_of(front, class_node)) |own| return own;
    if (class_node.javascript.kind() != .class) return null;
    return bound_owner_name_of(front, class_node);
}

pub fn class_outer_name_of(front: *const Front, class_node: View) ?Span {
    assert(is_script(front.language));
    assert(is_class_kind(class_node.javascript.kind()));

    if (class_node.javascript.kind() == .class) return bound_owner_name_of(front, class_node);
    return class_own_name_of(front, class_node);
}

pub fn interface_name_of(front: *const Front, node: View) ?Span {
    assert(is_script(front.language));
    assert(node.javascript.kind() == .interface_declaration);

    const tokens = front.tokens();
    var children = node.javascript.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;

        switch (child.kind()) {
            .extends_type_clause, .interface_body, .object_type, .type_parameters => return null,
            .identifier_node, .type_identifier => {
                var positions = child.positions();
                const position = positions.next() orelse return null;

                assert(position < tokens.len);

                return tokens[position].span();
            },
            else => {},
        }
    }

    return null;
}

pub fn object_name_of(front: *const Front, object_node: View) ?Span {
    assert(is_script(front.language));
    assert(object_node.javascript.kind() == .object);

    return bound_owner_name_of(front, object_node);
}

fn object_container_of(front: *const Front, object: View) Container {
    assert(is_script(front.language));
    assert(object.javascript.kind() == .object);

    const name = object_name_of(front, object);

    if (is_exported_object(front, object)) {
        return .{ .anonymous = true, .name = name, .node = exports_node };
    }

    return .{ .anonymous = name == null, .name = name, .node = object.index() };
}

fn exports_container_of(front: *const Front, held: View) ?Container {
    assert(is_script(front.language));
    assert(held.index() < front.node_count());

    if (front.language != .javascript) return null;

    if (is_member_access(held.javascript.kind())) {
        const token = assigned_member_name_token(held) orelse return null;
        const named = stripped_name_span(front.source, front.tokens()[token]);
        if (!std.mem.eql(u8, named.text(front.source), "exports")) return null;

        const member = held.javascript.as_member() orelse return null;
        const object = member.object() orelse return null;
        const module = unwrap_value_down(.{ .javascript = object });
        if (!is_unbound_name(front, module, "module")) return null;
        return .{ .anonymous = true, .name = named, .node = exports_node };
    }

    if (!is_unbound_name(front, held, "exports")) return null;
    return .{ .anonymous = true, .name = held.span(), .node = exports_node };
}

pub fn is_exported_object(front: *const Front, object: View) bool {
    assert(is_script(front.language));
    assert(object.javascript.kind() == .object);

    if (front.language != .javascript) return false;

    var current = unwrap_value_up(object);

    for (0..frame_depth_max) |_| {
        const assign = current.parent() orelse return false;
        if (assign.javascript.kind() != .assignment_expression) return false;

        const target = unwrap_value_down(assign.child_first() orelse return false);
        if (target.index() == unwrap_value_down(current).index()) return false;
        if (exports_container_of(front, target) != null) return true;

        current = unwrap_value_up(assign);
    }

    return false;
}

fn is_unbound_name(front: *const Front, held: View, name: []const u8) bool {
    assert(is_script(front.language));
    assert(name.len > 0);

    if (held.javascript.kind() != .identifier_node) return false;
    if (!std.mem.eql(u8, held.text(front.source), name)) return false;
    return front.bindings().reference_bound_named(held.span()) == null;
}

fn bound_owner_name_of(front: *const Front, node: View) ?Span {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    const wrapped = unwrap_value_up(node);
    const parent = wrapped.parent() orelse return null;
    const tokens = front.tokens();

    if (parent.javascript.kind() == .variable_declarator) {
        const target = parent.child_first() orelse return null;
        if (target.index() == wrapped.index()) return null;
        if (target.javascript.kind() != .identifier_node) return null;

        var positions = target.javascript.positions();
        const position = positions.next() orelse return null;

        assert(position < tokens.len);

        return tokens[position].span();
    }

    if (parent.javascript.kind() == .assignment_expression) {
        var children = parent.children();
        const lhs = children.next() orelse return null;
        const rhs = children.next() orelse return null;
        if (rhs.index() != wrapped.index()) return null;

        const unwrapped = unwrap_value_down(lhs);
        if (unwrapped.javascript.kind() != .identifier_node) return null;

        var positions = unwrapped.javascript.positions();
        const position = positions.next() orelse return null;

        assert(position < tokens.len);

        return tokens[position].span();
    }

    return null;
}

pub fn container_of_function(front: *const Front, node: View) ?Container {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    const kind = node.javascript.kind();
    if (is_method_kind(kind)) return container_of_method(front, node);

    const wrapped = unwrap_value_up(node);
    const parent = wrapped.parent() orelse return null;

    switch (parent.javascript.kind()) {
        .field_definition, .public_field_definition => {
            const body = parent.parent() orelse return null;
            if (body.javascript.kind() != .class_body) return null;

            const class_node = body.parent() orelse return null;
            if (!is_class_kind(class_node.javascript.kind())) return null;

            const name = class_name_of(front, class_node);
            return .{ .anonymous = name == null, .name = name, .node = class_node.index() };
        },
        .pair => {
            var children = parent.children();
            const key = children.next() orelse return null;
            if (key.index() == wrapped.index()) return null;

            const object = parent.parent() orelse return null;
            if (object.javascript.kind() != .object) return null;
            return object_container_of(front, object);
        },
        .assignment_expression => return container_of_assigned_member(front, &.{
            .assign = parent,
            .rhs_wrapped = wrapped,
        }),
        else => return enclosing_namespace_of(front, node),
    }
}

fn container_of_method(front: *const Front, method: View) ?Container {
    assert(is_script(front.language));
    assert(method.index() < front.node_count());

    const parent = method.parent() orelse return null;

    return switch (parent.javascript.kind()) {
        .class_body => {
            const class_node = parent.parent() orelse return null;
            if (!is_class_kind(class_node.javascript.kind())) return null;

            const name = class_name_of(front, class_node);
            return .{ .anonymous = name == null, .name = name, .node = class_node.index() };
        },
        .object => object_container_of(front, parent),
        .interface_body, .object_type => {
            const interface = parent.parent() orelse return null;
            if (interface.javascript.kind() != .interface_declaration) return null;

            const name = interface_name_of(front, interface);
            return .{ .anonymous = name == null, .name = name, .node = interface.index() };
        },
        else => null,
    };
}

fn container_of_assigned_member(
    front: *const Front,
    options: *const struct { assign: View, rhs_wrapped: View },
) ?Container {
    assert(is_script(front.language));
    assert(options.assign.javascript.kind() == .assignment_expression);

    var children = options.assign.children();
    const lhs = children.next() orelse return null;
    const rhs = children.next() orelse return null;
    if (rhs.index() != options.rhs_wrapped.index()) return null;

    const target = unwrap_value_down(lhs);
    const object_node = assigned_member_object_node(target) orelse return null;
    const object = unwrap_value_down(front.view(object_node) orelse return null);

    if (prototype_owner_of(front, object)) |owner| {
        return owner_container_of_expression(front, owner);
    }

    return owner_container_of_expression(front, object);
}

fn assigned_member_object_node(target: View) ?u32 {
    assert(target == .javascript);
    assert(target.index() < target.node_count());

    if (target.javascript.kind() == .member_expression) {
        const member = target.javascript.as_member() orelse return null;
        const object = member.object() orelse return null;
        return object.node;
    }

    if (target.javascript.kind() == .subscript_expression) {
        if (subscript_literal_token(target) == null) return null;

        const object = target.child_first() orelse return null;
        return object.index();
    }

    return null;
}

pub fn assigned_member_name_token(target: View) ?u32 {
    assert(target == .javascript);
    assert(target.index() < target.node_count());

    if (target.javascript.kind() == .member_expression) {
        const member = target.javascript.as_member() orelse return null;
        const property = member.property() orelse return null;
        return property_name_token(&property);
    }

    if (target.javascript.kind() == .subscript_expression) {
        return subscript_literal_token(target);
    }

    return null;
}

fn subscript_literal_token(subscript: View) ?u32 {
    assert(subscript == .javascript);
    assert(subscript.javascript.kind() == .subscript_expression);

    const member = subscript.javascript.as_member() orelse return null;
    const index = member.property() orelse return null;
    const unwrapped = unwrap_value_down(.{ .javascript = index });
    return literal_token_of(&unwrapped.javascript);
}

fn literal_token_of(literal: *const js_ast.View) ?u32 {
    assert(literal.node < literal.tree.count());
    assert(literal.tokens.len == literal.raw.len);

    var positions = literal.positions();

    switch (literal.kind()) {
        .number_node, .string_node => return positions.next(),
        .template_string => {},
        else => return null,
    }

    if (literal.child_first_of(.template_substitution) != null) return null;

    for (0..child_count_max) |_| {
        const position = positions.next() orelse return null;
        if (literal.raw[position] != .template_chars) continue;

        return if (literal.tokens[position].length == 0) null else position;
    }

    return null;
}

fn prototype_owner_of(front: *const Front, node: View) ?View {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    if (node.javascript.kind() != .member_expression) return null;

    const member = node.javascript.as_member() orelse return null;
    const property = member.property() orelse return null;
    if (!std.mem.eql(u8, property.text(front.source), "prototype")) return null;

    const object = member.object() orelse return null;
    return front.view(object.node);
}

fn enclosing_namespace_of(front: *const Front, node: View) ?Container {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    var current = unwrap_value_up(node);

    for (0..frame_depth_max) |_| {
        const parent = current.parent() orelse return null;

        switch (parent.javascript.kind()) {
            .ambient_declaration,
            .export_statement,
            .lexical_declaration,
            .variable_declaration,
            .variable_declarator,
            => current = parent,
            .statement_block => {
                const ns = parent.parent() orelse return null;
                if (!is_namespace_kind(ns.javascript.kind())) return null;

                const name = namespaces.namespace_name_of(front, ns);
                const canonical = namespaces.canonical_node_of(front, ns);
                return .{ .anonymous = name == null, .name = name, .node = canonical };
            },
            else => return null,
        }
    }

    return null;
}

pub fn owner_container_of_expression(front: *const Front, expression: View) ?Container {
    assert(is_script(front.language));
    assert(expression.index() < front.node_count());

    const held = unwrap_value_down(expression);
    const is_base = held.javascript.kind() != .member_expression or
        exports_container_of(front, held) != null;

    if (is_base) return base_owner_container_of(front, held);

    var chain: MemberChain = .{ .base = undefined, .properties = undefined, .property_count = 0 };
    const base_view = member_chain_collect(front, held, &chain) orelse return null;
    chain.base = base_owner_container_of(front, base_view) orelse return null;
    return member_chain_walk(front, &chain);
}

fn owner_container_of_non_this(front: *const Front, expression: View) ?Container {
    assert(is_script(front.language));
    assert(expression.index() < front.node_count());

    const held = unwrap_value_down(expression);
    const is_base = held.javascript.kind() != .member_expression or
        exports_container_of(front, held) != null;

    if (is_base) return base_owner_container_non_this(front, held);

    var chain: MemberChain = .{ .base = undefined, .properties = undefined, .property_count = 0 };
    const base_view = member_chain_collect(front, held, &chain) orelse return null;
    chain.base = base_owner_container_non_this(front, base_view) orelse return null;
    return member_chain_walk(front, &chain);
}

fn base_owner_container_of(front: *const Front, held: View) ?Container {
    assert(is_script(front.language));
    assert(held.index() < front.node_count());

    if (held.javascript.kind() == .this) {
        const context = this_context_of(front, held) orelse return null;
        return context.container;
    }

    return base_owner_container_non_this(front, held);
}

fn base_owner_container_non_this(front: *const Front, held: View) ?Container {
    assert(is_script(front.language));
    assert(held.index() < front.node_count());

    if (exports_container_of(front, held)) |container| return container;
    if (held.javascript.kind() == .object) return object_container_of(front, held);

    if (is_class_kind(held.javascript.kind())) {
        const name = class_name_of(front, held);
        return .{ .anonymous = name == null, .name = name, .node = held.index() };
    }

    if (held.javascript.kind() != .identifier_node) return null;
    return owner_container_of_identifier(front, held);
}

fn owner_container_of_identifier(front: *const Front, held: View) ?Container {
    assert(is_script(front.language));
    assert(held.index() < front.node_count());

    const bindings = front.bindings();
    const index = bindings.reference_bound_named(held.span()) orelse return null;
    const reference = bindings.reference_at(index);
    if (reference.resolution != .bound) return null;

    const binding = bindings.at(reference.resolution.bound);
    const declared = front.view(binding.node) orelse return null;
    const declaring = declared.declaring_of();
    const kind = declaring.javascript.kind();

    if (is_class_kind(kind)) {
        const name = class_name_of(front, declaring) orelse binding.name;
        return .{ .anonymous = false, .name = name, .node = declaring.index() };
    }

    if (is_namespace_kind(kind)) {
        return namespaces.container_named_by(front, declaring, binding.name);
    }

    return declarator_container_of(front, declaring, binding.name) orelse
        .{ .anonymous = false, .name = binding.name, .node = declaring.index() };
}

fn declarator_container_of(front: *const Front, declaring: View, name: Span) ?Container {
    assert(is_script(front.language));
    assert(name.end() <= front.source.len);

    if (declaring.javascript.kind() != .variable_declarator) return null;

    const declaration = declaring.as_declaration() orelse return null;
    const value = unwrap_assignment_rhs(declaration.value() orelse return null);
    if (exports_container_of(front, value)) |container| return container;

    if (value.javascript.kind() == .object) {
        if (is_exported_object(front, value)) return object_container_of(front, value);
    }

    if (!is_object_or_class_kind(value.javascript.kind())) return null;
    return .{ .anonymous = false, .name = name, .node = value.index() };
}

fn member_chain_collect(front: *const Front, start: View, chain: *MemberChain) ?View {
    assert(is_script(front.language));
    assert(start.javascript.kind() == .member_expression);
    assert(chain.property_count == 0);

    var property_count: u32 = 0;
    var current = start;

    for (0..frame_depth_max) |_| {
        if (current.javascript.kind() != .member_expression) break;
        if (exports_container_of(front, current) != null) break;

        const member = current.javascript.as_member() orelse return null;
        const property = member.property() orelse return null;
        const token = property_name_token(&property) orelse return null;
        const object = member.object() orelse return null;

        chain.properties[property_count] = front.tokens()[token].span();
        property_count += 1;
        current = unwrap_value_down(front.view(object.node) orelse return null);
    }

    if (property_count == 0) return null;

    if (current.javascript.kind() == .member_expression) {
        if (exports_container_of(front, current) == null) return null;
    }

    chain.property_count = property_count;

    assert(chain.property_count <= frame_depth_max);

    return current;
}

fn member_chain_walk(front: *const Front, chain: *const MemberChain) ?Container {
    assert(is_script(front.language));
    assert(chain.property_count > 0);
    assert(chain.property_count <= frame_depth_max);

    var owner = chain.base;

    for (0..chain.property_count) |step| {
        const property = chain.properties[chain.property_count - 1 - step];

        owner = member_chain_step(
            front,
            chain,
            owner,
            @intCast(step + 1),
            property,
        ) orelse return null;
    }

    return owner;
}

fn member_chain_step(
    front: *const Front,
    chain: *const MemberChain,
    owner: Container,
    prefix_length: u32,
    property: Span,
) ?Container {
    assert(is_script(front.language));
    assert(owner.node < front.node_count());
    assert(property.end() <= front.source.len);
    assert(prefix_length > 0);
    assert(prefix_length <= chain.property_count);

    const owner_view = front.view(owner.node) orelse return null;
    const owner_kind = owner_view.javascript.kind();
    const property_name = property.text(front.source);

    if (namespaces.nested_member_container(front, owner.node, property_name)) |nested| {
        return nested;
    }

    if (owner_kind == .object) {
        if (object_pair_container(front, owner_view, property_name)) |child| return child;
    }

    if (owner_kind == .program) {
        if (exports_pair_container(front, property_name)) |child| return child;
    }

    return canonical_member_chain_node(front, chain, prefix_length);
}

fn object_pair_container(front: *const Front, object_view: View, wanted: []const u8) ?Container {
    assert(is_script(front.language));
    assert(object_view.javascript.kind() == .object);

    var children = object_view.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;
        if (child.javascript.kind() != .pair) continue;

        const name_token = member_name_token(front, child) orelse continue;
        const name_span = stripped_name_span(front.source, front.tokens()[name_token]);
        if (!keys_equal(&.{ .left = name_span.text(front.source), .right = wanted })) continue;

        const raw_value = pair_value_of(child) orelse continue;
        const value = unwrap_value_down(raw_value);
        if (is_object_or_class_kind(value.javascript.kind())) {
            return .{ .anonymous = true, .name = name_span, .node = value.index() };
        }
    }

    return null;
}

fn exports_pair_container(front: *const Front, wanted: []const u8) ?Container {
    assert(front.language == .javascript);
    assert(wanted.len > 0);

    const exported = if (front.member_chains) |*chains| chains.rows_of(.exported) else null;

    if (exported) |rows| {
        for (rows) |row| {
            if (row.role != .exported) continue;

            const object = front.view(row.node) orelse continue;
            if (object_pair_container(front, object, wanted)) |child| return child;
        }

        return null;
    }

    for (0..front.node_count()) |index| {
        const object = front.view(@intCast(index)) orelse continue;
        if (object.javascript.kind() != .object) continue;
        if (!is_exported_object(front, object)) continue;
        if (object_pair_container(front, object, wanted)) |child| return child;
    }

    return null;
}

fn canonical_member_chain_node(
    front: *const Front,
    chain: *const MemberChain,
    prefix_length: u32,
) ?Container {
    assert(is_script(front.language));
    assert(prefix_length > 0);
    assert(prefix_length <= chain.property_count);

    if (front.member_chains) |*chains| {
        if (chains.rows_of(chain.hash_of(front, prefix_length))) |rows| {
            return chain_container_among(front, rows, chain, prefix_length);
        }
    }

    return chain_container_scanned(front, chain, prefix_length);
}

fn chain_container_among(
    front: *const Front,
    rows: []const MemberChains.Row,
    chain: *const MemberChain,
    prefix_length: u32,
) ?Container {
    assert(is_script(front.language));
    assert(prefix_length > 0);
    assert(prefix_length <= chain.property_count);
    if (rows.len > 0) assert(rows[0].node < front.node_count());

    const property = chain.properties[chain.property_count - prefix_length];

    for (rows) |row| {
        const node = front.view(row.node) orelse continue;

        switch (row.role) {
            .assigned => {
                if (assignment_chain_container(
                    front,
                    node,
                    chain,
                    prefix_length,
                    property,
                )) |assigned| {
                    return assigned;
                }
            },
            .exported => continue,
            .member => {
                if (!member_expression_matches_chain(front, node, chain, prefix_length)) continue;
                return .{ .anonymous = true, .name = property, .node = row.node };
            },
        }
    }

    return null;
}

fn chain_container_scanned(
    front: *const Front,
    chain: *const MemberChain,
    prefix_length: u32,
) ?Container {
    assert(is_script(front.language));
    assert(prefix_length > 0);
    assert(prefix_length <= chain.property_count);

    const property = chain.properties[chain.property_count - prefix_length];
    var member_first: ?u32 = null;

    for (0..front.node_count()) |index| {
        const position: u32 = @intCast(index);
        const node = front.view(position) orelse continue;
        const kind = node.javascript.kind();

        if (kind == .assignment_expression) {
            if (assignment_chain_container(
                front,
                node,
                chain,
                prefix_length,
                property,
            )) |assigned| {
                return assigned;
            }
        } else if (kind == .member_expression) {
            if (member_first == null) {
                if (member_expression_matches_chain(front, node, chain, prefix_length)) {
                    member_first = position;
                }
            }
        } else {}
    }

    const found = member_first orelse return null;
    return .{ .anonymous = true, .name = property, .node = found };
}

fn assignment_chain_container(
    front: *const Front,
    assign: View,
    chain: *const MemberChain,
    prefix_length: u32,
    property: Span,
) ?Container {
    assert(is_script(front.language));
    assert(assign.javascript.kind() == .assignment_expression);

    var children = assign.children();
    const lhs = unwrap_value_down(children.next() orelse return null);
    const rhs = unwrap_assignment_rhs(children.next() orelse return null);
    if (lhs.javascript.kind() != .member_expression) return null;

    const rkind = rhs.javascript.kind();
    if (!is_object_or_class_kind(rkind)) return null;
    if (!member_expression_matches_chain(front, lhs, chain, prefix_length)) return null;

    return .{ .anonymous = true, .name = property, .node = rhs.index() };
}

pub fn assigns_a_container(options: *const struct { assign: View, target: View }) bool {
    assert(options.assign.javascript.kind() == .assignment_expression);
    assert(options.target.index() > options.assign.index());

    var children = options.assign.children();
    const lhs = children.next() orelse return false;
    if (lhs.index() != options.target.index()) return false;

    const rhs = unwrap_assignment_rhs(children.next() orelse return false);

    return is_object_or_class_kind(rhs.javascript.kind());
}

pub fn chain_base_of(front: *const Front, start: View) ?u32 {
    assert(is_script(front.language));
    assert(start.javascript.kind() == .member_expression);

    const member = start.javascript.as_member() orelse return null;
    const object = member.object() orelse return null;
    const base = unwrap_value_down(front.view(object.node) orelse return null);
    if (exports_container_of(front, base)) |container| return container.node;
    if (base.javascript.kind() != .identifier_node) return null;

    const container = owner_container_of_identifier(front, base) orelse return null;

    return container.node;
}

pub fn chain_property_of(front: *const Front, node: View) ?[]const u8 {
    assert(is_script(front.language));
    assert(node.javascript.kind() == .member_expression);

    const member = node.javascript.as_member() orelse return null;
    const property = member.property() orelse return null;
    const token = property_name_token(&property) orelse return null;

    return front.tokens()[token].text(front.source);
}

fn unwrap_assignment_rhs(node: View) View {
    assert(node == .javascript);
    assert(node.index() < node.node_count());

    var current = unwrap_value_down(node);

    for (0..frame_depth_max) |_| {
        if (current.javascript.kind() != .assignment_expression) return current;

        var children = current.children();
        _ = children.next() orelse return current;
        current = unwrap_value_down(children.next() orelse return current);
    }

    return current;
}

fn member_expression_matches_chain(
    front: *const Front,
    member_node: View,
    chain: *const MemberChain,
    prefix_length: u32,
) bool {
    assert(is_script(front.language));
    assert(member_node.index() < front.node_count());
    assert(prefix_length > 0);
    assert(prefix_length <= chain.property_count);

    var current = member_node;

    for (0..prefix_length) |step| {
        if (current.javascript.kind() != .member_expression) return false;

        const member = current.javascript.as_member() orelse return false;
        const property = member.property() orelse return false;
        const token = property_name_token(&property) orelse return false;
        const expected = chain.properties[chain.property_count - prefix_length + step];

        if (!std.mem.eql(
            u8,
            front.tokens()[token].text(front.source),
            expected.text(front.source),
        )) return false;

        const object = member.object() orelse return false;
        current = unwrap_value_down(front.view(object.node) orelse return false);
    }

    if (exports_container_of(front, current)) |base| return base.node == chain.base.node;
    if (current.javascript.kind() != .identifier_node) return false;

    const base = owner_container_of_identifier(front, current) orelse return false;
    return base.node == chain.base.node;
}

fn is_function_container(declaring: View) bool {
    assert(declaring == .javascript);
    assert(declaring.index() < declaring.node_count());

    const kind = declaring.javascript.kind();
    if (is_function_declaration_kind(kind)) return true;
    if (kind != .variable_declarator) return false;

    const declaration = declaring.as_declaration() orelse return false;
    const raw_value = declaration.value() orelse return false;
    return unwrap_value_down(raw_value).as_function() != null;
}

fn expression_is_function_object(front: *const Front, expression: View) bool {
    assert(is_script(front.language));
    assert(expression.index() < front.node_count());

    const held = unwrap_value_down(expression);
    if (held.javascript.kind() != .identifier_node) return false;

    const bindings = front.bindings();
    const index = bindings.reference_bound_named(held.span()) orelse return false;
    const reference = bindings.reference_at(index);
    if (reference.resolution != .bound) return false;

    const binding = bindings.at(reference.resolution.bound);
    const declared = front.view(binding.node) orelse return false;
    return is_function_container(declared.declaring_of());
}

pub fn is_static_row(front: *const Front, node: View) bool {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    const kind = node.javascript.kind();
    if (is_method_kind(kind)) return node.javascript.holds(.static_keyword);

    const wrapped = unwrap_value_up(node);
    const parent = wrapped.parent() orelse return false;
    const parent_kind = parent.javascript.kind();
    const is_field = parent_kind == .field_definition or parent_kind == .public_field_definition;
    if (is_field) return parent.javascript.holds(.static_keyword);

    if (parent.javascript.kind() != .assignment_expression) return false;

    var children = parent.children();
    const lhs = children.next() orelse return false;
    const rhs = children.next() orelse return false;
    if (rhs.index() != wrapped.index()) return false;

    const target = unwrap_value_down(lhs);
    const object_node = assigned_member_object_node(target) orelse return false;
    const object = unwrap_value_down(front.view(object_node) orelse return false);

    if (prototype_owner_of(front, object) != null) return false;

    if (object.javascript.kind() == .this) {
        const context = this_context_of(front, object) orelse return false;
        return context.access == .static;
    }

    return expression_is_class_constructor(front, object) or
        expression_is_function_object(front, object);
}

pub fn expression_is_class_constructor(front: *const Front, expression: View) bool {
    assert(is_script(front.language));
    assert(expression.index() < front.node_count());

    const held = unwrap_value_down(expression);
    if (is_class_kind(held.javascript.kind())) return true;
    if (held.javascript.kind() != .identifier_node) return false;

    const bindings = front.bindings();
    const index = bindings.reference_bound_named(held.span()) orelse return false;
    const reference = bindings.reference_at(index);
    if (reference.resolution != .bound) return false;

    const binding = bindings.at(reference.resolution.bound);
    const declared = front.view(binding.node) orelse return false;
    const declaring = declared.declaring_of();

    if (is_class_kind(declaring.javascript.kind())) return true;

    if (declaring.javascript.kind() == .variable_declarator) {
        if (declaring.as_declaration()) |declaration| {
            if (declaration.value()) |raw_value| {
                return is_class_kind(unwrap_value_down(raw_value).javascript.kind());
            }
        }
    }

    return false;
}

pub fn this_context_of(front: *const Front, from: View) ?ThisContext {
    assert(is_script(front.language));
    assert(from.index() < front.node_count());

    var current: ?View = from;

    for (0..frame_depth_max) |_| {
        const held = current orelse return null;

        switch (held.javascript.kind()) {
            .arrow_function => {},
            .method_definition => {
                const container = container_of_method(front, held) orelse return null;
                const access: MemberAccess = if (held.javascript.holds(.static_keyword))
                    .static
                else
                    .instance;
                return .{ .access = access, .container = container };
            },
            .class_static_block => return class_body_this_context(front, held, .static),
            .field_definition, .public_field_definition => {
                const access: MemberAccess = if (held.javascript.holds(.static_keyword))
                    .static
                else
                    .instance;
                return class_body_this_context(front, held, access);
            },
            .function_expression, .generator_function => {
                switch (function_expression_this_step(front, held)) {
                    .done => |context| return context,
                    .continue_from => |next| {
                        current = next.parent();
                        continue;
                    },
                    .none => return null,
                }
            },
            .function_declaration, .generator_function_declaration => {
                const name = function_declaration_name_of(front, held);
                return .{
                    .access = .instance,
                    .container = .{ .anonymous = true, .name = name, .node = held.index() },
                };
            },
            .program => return null,
            else => {},
        }

        current = held.parent();
    }

    return null;
}

fn function_declaration_name_of(front: *const Front, fn_node: View) ?Span {
    assert(is_script(front.language));
    assert(fn_node.index() < front.node_count());

    const function = fn_node.as_function() orelse return null;
    const token = function.name_token() orelse return null;
    return front.tokens()[token].span();
}

fn function_expression_this_step(front: *const Front, held: View) ThisStep {
    assert(is_script(front.language));
    assert(held.index() < front.node_count());

    const fallback: ThisStep = .{ .done = .{
        .access = .instance,
        .container = .{ .anonymous = true, .name = null, .node = held.index() },
    } };

    const wrapped = unwrap_value_up(held);
    const parent = wrapped.parent() orelse return fallback;

    switch (parent.javascript.kind()) {
        .field_definition, .public_field_definition => {
            const access: MemberAccess = if (parent.javascript.holds(.static_keyword))
                .static
            else
                .instance;
            const context = class_body_this_context(front, parent, access) orelse return .none;
            return .{ .done = context };
        },
        .pair => {
            const key = parent.child_first() orelse return .none;
            if (key.index() == wrapped.index()) return .none;

            const object = parent.parent() orelse return .none;
            if (object.javascript.kind() != .object) return .none;

            return .{ .done = .{
                .access = .instance,
                .container = object_container_of(front, object),
            } };
        },
        .assignment_expression => return assigned_function_this_step(front, &.{
            .assign = parent,
            .rhs_wrapped = wrapped,
        }),
        .variable_declarator => {
            const target = parent.child_first() orelse return .none;
            const is_bound = target.index() != wrapped.index() and
                target.javascript.kind() == .identifier_node;

            if (!is_bound) return fallback;
            return .{ .done = .{
                .access = .instance,
                .container = .{ .anonymous = true, .name = target.span(), .node = parent.index() },
            } };
        },
        .member_expression => {
            const applied = applied_this_step(front, &.{
                .fn_wrapped = wrapped,
                .member_view = parent,
            });

            return if (applied == .none) fallback else applied;
        },
        else => return fallback,
    }
}

fn assigned_function_this_step(
    front: *const Front,
    options: *const struct { assign: View, rhs_wrapped: View },
) ThisStep {
    assert(is_script(front.language));
    assert(options.assign.javascript.kind() == .assignment_expression);

    var children = options.assign.children();
    const lhs = children.next() orelse return .none;
    const rhs = children.next() orelse return .none;
    if (rhs.index() != options.rhs_wrapped.index()) return .none;

    const target = unwrap_value_down(lhs);

    if (target.javascript.kind() == .identifier_node) {
        const owner = owner_container_of_non_this(front, target) orelse return .none;
        return .{ .done = .{ .access = .instance, .container = owner } };
    }

    const object_node = assigned_member_object_node(target) orelse return .none;
    const object = unwrap_value_down(front.view(object_node) orelse return .none);

    if (object.javascript.kind() == .this) return .{ .continue_from = object };

    if (prototype_owner_of(front, object)) |proto_owner| {
        const unwrapped = unwrap_value_down(proto_owner);
        if (unwrapped.javascript.kind() == .this) return .{ .continue_from = unwrapped };

        const owner = owner_container_of_non_this(front, unwrapped) orelse return .none;
        return .{ .done = .{ .access = .instance, .container = owner } };
    }

    const owner = owner_container_of_non_this(front, object) orelse return .none;
    const is_static = expression_is_class_constructor(front, object) or
        expression_is_function_object(front, object);
    const access: MemberAccess = if (is_static) .static else .instance;
    return .{ .done = .{ .access = access, .container = owner } };
}

fn applied_this_step(
    front: *const Front,
    options: *const struct { fn_wrapped: View, member_view: View },
) ThisStep {
    assert(is_script(front.language));
    assert(options.member_view.javascript.kind() == .member_expression);

    const member = options.member_view.javascript.as_member() orelse return .none;
    const object = member.object() orelse return .none;
    if (object.node != options.fn_wrapped.index()) return .none;

    const property = member.property() orelse return .none;
    const property_name = property.text(front.source);
    const applies = std.mem.eql(u8, property_name, "apply") or
        std.mem.eql(u8, property_name, "call") or
        std.mem.eql(u8, property_name, "bind");

    if (!applies) return .none;

    const call_node = unwrap_value_up(options.member_view).parent() orelse return .none;
    if (call_node.javascript.kind() != .call_expression) return .none;

    const arguments = call_node.javascript.child_first_of(.arguments) orelse return .none;
    const argument_first = arguments.child_first() orelse return .none;
    const target = unwrap_value_down(front.view(argument_first.node) orelse return .none);

    if (target.javascript.kind() == .this) return .{ .continue_from = target };

    const owner = owner_container_of_non_this(front, target) orelse return .none;
    return .{ .done = .{ .access = .instance, .container = owner } };
}

fn class_body_this_context(
    front: *const Front,
    member: View,
    access: MemberAccess,
) ?ThisContext {
    assert(is_script(front.language));
    assert(member.index() < front.node_count());

    const body = member.parent() orelse return null;
    if (body.javascript.kind() != .class_body) return null;

    const class_node = body.parent() orelse return null;
    if (!is_class_kind(class_node.javascript.kind())) return null;

    const name = class_name_of(front, class_node);
    return .{
        .access = access,
        .container = .{
            .anonymous = name == null,
            .name = name,
            .node = class_node.index(),
        },
    };
}

pub fn this_context_at_offset(front: *const Front, offset: u32) ?ThisContext {
    assert(is_script(front.language));
    assert(offset < front.source.len);

    var best: ?View = null;

    for (0..front.node_count()) |index| {
        const held = front.view(@intCast(index)) orelse continue;
        const span = held.span();
        if (span.offset > offset) break;
        if (span.end() <= offset) continue;

        best = held;
    }

    const node = best orelse return null;
    return this_context_of(front, node);
}

pub fn is_inner_bound_function_expression(
    front: *const Front,
    binding_name: Span,
    fn_node: View,
) bool {
    assert(is_script(front.language));
    assert(fn_node.index() < front.node_count());

    const kind = fn_node.javascript.kind();
    const is_fn_expression = kind == .function_expression or kind == .generator_function;
    if (!is_fn_expression) return false;
    if (!fn_node.span().contains(binding_name.offset)) return false;

    const wrapped = unwrap_value_up(fn_node);
    const parent = wrapped.parent() orelse return false;

    return switch (parent.javascript.kind()) {
        .field_definition, .public_field_definition => true,
        .pair => blk: {
            const first = parent.child_first() orelse break :blk false;
            break :blk first.index() != wrapped.index();
        },
        .variable_declarator => blk: {
            const target = parent.child_first() orelse break :blk false;
            if (target.index() == wrapped.index()) break :blk false;
            break :blk target.javascript.kind() == .identifier_node;
        },
        .assignment_expression => blk: {
            var children = parent.children();
            const lhs = children.next() orelse break :blk false;
            const rhs = children.next() orelse break :blk false;
            if (rhs.index() != wrapped.index()) break :blk false;

            const unwrapped = unwrap_value_down(lhs);
            const lhs_kind = unwrapped.javascript.kind();
            break :blk lhs_kind == .identifier_node or
                assigned_member_name_token(unwrapped) != null;
        },
        else => false,
    };
}

pub fn expression_body_has_value(
    front: *const Front,
    node: View,
    nothing_words: []const []const u8,
) bool {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    if (node.javascript.kind() != .arrow_function) return false;

    const function = node.as_function() orelse return false;
    if (function.returns_span() != null) return false;

    const body = function.body() orelse return false;
    if (body.category() == .block) return false;

    var unwrapped = body;

    for (0..frame_depth_max) |_| {
        if (unwrapped.javascript.kind() != .parenthesized_expression) break;

        unwrapped = unwrapped.child_first() orelse break;
    }

    if (unwrapped.javascript.kind() == .unary_expression) {
        if (unwrapped.javascript.holds(.void_keyword)) return false;
    }

    const text = scan.trim_ascii(unwrapped.span().text(front.source));
    if (std.mem.eql(u8, text, "undefined")) return false;

    for (nothing_words) |word| {
        assert(word.len > 0);

        if (std.mem.eql(u8, text, word)) return false;
    }

    return true;
}

pub fn call_for_reference(front: *const Front, reference: *const Reference) ?View {
    assert(is_script(front.language));
    assert(reference.resolution == .bound);

    const named = front.view(reference.node) orelse return null;
    if (named.javascript.kind() != .identifier_node) return null;
    if (invoking_call(named)) |call| return call;

    var bound = named;

    for (0..frame_depth_max) |_| {
        const above = unwrap_value_up(bound).parent() orelse return null;
        if (above.javascript.kind() != .member_expression) return null;

        const member = above.javascript.as_member() orelse return null;
        const object = above.child_first() orelse return null;
        if (unwrap_value_down(object).index() != bound.index()) return null;

        const held = invoking_call(above) orelse return null;
        const property = member.property() orelse return null;
        const text = property.text(front.source);
        const is_run = std.mem.eql(u8, text, "apply") or std.mem.eql(u8, text, "call");
        if (is_run) return held;
        if (!std.mem.eql(u8, text, "bind")) return null;
        if (enclosing_invoking_call(held)) |invoked| return invoked;
        if (held.javascript.kind() != .call_expression) return null;

        bound = held;
    }

    return null;
}

fn invoking_call(callee: View) ?View {
    assert(callee == .javascript);
    assert(callee.index() < callee.node_count());

    const parent = unwrap_value_up(callee).parent() orelse return null;
    const call = parent.as_call() orelse return null;
    const first = call.callee() orelse return null;
    return if (unwrap_value_down(first).index() == callee.index()) parent else null;
}

fn unwrap_bind_chain(front: *const Front, node: View) View {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    var current = unwrap_value_down(node);

    for (0..frame_depth_max) |_| {
        if (current.javascript.kind() != .call_expression) return current;

        const call = current.as_call() orelse return current;
        const callee = unwrap_value_down(call.callee() orelse return current);
        if (callee.javascript.kind() != .member_expression) return current;

        const member = callee.javascript.as_member() orelse return current;
        const property = member.property() orelse return current;
        if (!std.mem.eql(u8, property.text(front.source), "bind")) return current;

        const object = member.object() orelse return current;
        current = unwrap_value_down(front.view(object.node) orelse return current);
    }

    return current;
}

fn enclosing_invoking_call(bind_call: View) ?View {
    assert(bind_call == .javascript);
    assert(bind_call.index() < bind_call.node_count());

    const wrapped = unwrap_value_up(bind_call);
    const parent = wrapped.parent() orelse return null;
    if (parent.javascript.kind() != .call_expression) return null;

    const outer = parent.as_call() orelse return null;
    const outer_callee = outer.callee() orelse return null;
    if (outer_callee.index() != wrapped.index()) return null;
    return parent;
}

pub fn call_invoked_of(front: *const Front, call: Call) ?CallTarget {
    assert(is_script(front.language));
    assert(call.view.category() == .call);

    const raw_callee = call.callee() orelse return null;
    const callee = unwrap_value_down(raw_callee);

    if (callee.javascript.kind() == .member_expression) {
        const member = callee.javascript.as_member() orelse return null;
        const property = member.property() orelse return null;
        const property_token = property_name_token(&property) orelse return null;
        const object_inner = member.object() orelse return null;
        const object = front.view(object_inner.node) orelse return null;

        return .{ .forwarded = false, .name = property_token, .receiver = object };
    }

    if (callee.javascript.kind() == .subscript_expression) {
        const property_token = subscript_literal_token(callee) orelse return null;
        const object = callee.child_first() orelse return null;

        return .{ .forwarded = false, .name = property_token, .receiver = object };
    }

    return null;
}

pub fn call_forwarded_method_of(front: *const Front, call: Call) ?CallTarget {
    assert(is_script(front.language));
    assert(call.view.category() == .call);

    if (call.view.javascript.kind() != .call_expression) return null;

    const raw_callee = call.callee() orelse return null;
    const callee = unwrap_value_down(raw_callee);

    if (callee.javascript.kind() == .member_expression) {
        const member = callee.javascript.as_member() orelse return null;
        const property = member.property() orelse return null;
        const property_name = property.text(front.source);
        const forwards = std.mem.eql(u8, property_name, "call") or
            std.mem.eql(u8, property_name, "apply");

        if (!forwards) return null;

        const object_inner = member.object() orelse return null;
        const target = unwrap_bind_chain(front, front.view(object_inner.node) orelse return null);
        return member_target_of(front, target);
    }

    if (callee.javascript.kind() == .call_expression) {
        const target = unwrap_bind_chain(front, callee);
        if (target.index() == callee.index()) return null;
        return member_target_of(front, target);
    }

    return null;
}

fn member_target_of(front: *const Front, target: View) ?CallTarget {
    assert(is_script(front.language));
    assert(target.index() < front.node_count());

    if (target.javascript.kind() != .member_expression) return null;

    const member = target.javascript.as_member() orelse return null;
    const property = member.property() orelse return null;
    const property_token = property_name_token(&property) orelse return null;
    const object_inner = member.object() orelse return null;
    const object = front.view(object_inner.node) orelse return null;

    return .{ .forwarded = true, .name = property_token, .receiver = object };
}

fn property_name_token(property: *const js_ast.View) ?u32 {
    assert(property.node < property.tree.count());

    const allowed = switch (property.kind()) {
        .identifier_node, .private_property_identifier, .property_identifier => true,
        else => false,
    };

    if (!allowed) return null;

    var positions = property.positions();
    return positions.next();
}

pub fn member_use_of(node: View) MemberUse {
    assert(node == .javascript);
    assert(is_member_access(node.javascript.kind()));

    const wrapped = unwrap_value_up(node);
    const parent = wrapped.parent() orelse return .read;

    switch (parent.javascript.kind()) {
        .augmented_assignment_expression => {
            const lhs = parent.child_first() orelse return .read;
            if (lhs.index() == wrapped.index()) return .read_write;
            return .read;
        },
        .update_expression => return .read_write,
        .unary_expression => {
            if (parent.javascript.holds(.delete_keyword)) return .none;
            return .read;
        },
        else => {},
    }

    if (member_is_assignment_target(wrapped)) return .write;
    return .read;
}

fn member_is_assignment_target(wrapped: View) bool {
    assert(wrapped == .javascript);
    assert(wrapped.index() < wrapped.node_count());

    var current = wrapped;

    for (0..frame_depth_max) |_| {
        const parent = current.parent() orelse return false;

        switch (parent.javascript.kind()) {
            .assignment_expression, .for_in_statement => {
                const lhs = parent.child_first() orelse return false;

                return lhs.index() == current.index();
            },
            .assignment_pattern => {
                const lhs = parent.child_first() orelse return false;
                if (lhs.index() != current.index()) return false;

                current = parent;
            },
            .pair, .pair_pattern => {
                var children = parent.children();
                _ = children.next() orelse return false;
                const value = children.next() orelse return false;
                if (value.index() != current.index()) return false;

                current = parent;
            },
            .array,
            .array_pattern,
            .object,
            .object_pattern,
            .rest_pattern,
            .spread_element,
            => current = parent,
            else => return false,
        }
    }

    return false;
}

pub fn is_parameter_property(front: *const Front, parameter: View) bool {
    assert(is_script(front.language));
    assert(parameter.index() < front.node_count());

    const kind = parameter.javascript.kind();
    if (!is_parameter_kind(kind)) return false;
    if (parameter.javascript.child_first_of(.accessibility_modifier) != null) return true;
    if (parameter.javascript.child_first_of(.override_modifier) != null) return true;

    const source = front.source;
    const tokens = front.tokens();
    var positions = parameter.javascript.positions();

    for (0..child_count_max) |_| {
        const position = positions.next() orelse return false;

        assert(position < tokens.len);

        if (std.mem.eql(u8, tokens[position].text(source), "readonly")) return true;
    }

    return false;
}

pub fn parameter_name_token(parameter: View) ?u32 {
    assert(parameter == .javascript);
    assert(parameter.index() < parameter.node_count());

    var children = parameter.javascript.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;

        switch (child.kind()) {
            .accessibility_modifier, .decorator, .override_modifier => continue,
            .identifier_node => {
                var positions = child.positions();
                return positions.next();
            },
            else => return null,
        }
    }

    return null;
}

pub fn ancestors_of(front: *const Front, start_node: u32) Ancestors {
    assert(is_script(front.language));
    assert(start_node < front.node_count());

    var result: Ancestors = .{ .count = 0, .nodes = undefined };
    var current = start_node;

    for (0..inheritance_depth_max + 1) |index| {
        const view = front.view(current) orelse break;
        const kind = view.javascript.kind();

        if (is_class_kind(kind)) {
            if (direct_base_class_of(front, view)) |base| {
                result.push(.{ .base_node = base, .start_node = start_node });
            }
        } else if (kind == .interface_declaration) {
            interface_bases_push(front, start_node, view, &result);
        } else {}

        if (index == result.count) break;

        current = result.nodes[index];
    }

    return result;
}

fn interface_bases_push(
    front: *const Front,
    start_node: u32,
    interface: View,
    result: *Ancestors,
) void {
    assert(start_node < front.node_count());
    assert(interface.javascript.kind() == .interface_declaration);

    const clause = interface.javascript.child_first_of(.extends_type_clause) orelse return;
    var bases = clause.children();

    for (0..child_count_max) |_| {
        const base = bases.next() orelse break;
        const named = unwrap_base_expression(.{ .javascript = base });

        switch (named.javascript.kind()) {
            .identifier_node, .type_identifier => {
                const container = resolve_container_by_span(front, named.span()) orelse continue;

                result.push(.{ .base_node = container, .start_node = start_node });
            },
            .member_expression, .nested_type_identifier => {
                const container = namespaces.resolve_qualified_container(
                    front,
                    named.span(),
                ) orelse continue;

                result.push(.{ .base_node = container.node, .start_node = start_node });
            },
            else => {},
        }
    }
}

pub fn direct_base_class_of(front: *const Front, class_node: View) ?u32 {
    assert(is_script(front.language));
    assert(is_class_kind(class_node.javascript.kind()));

    const heritage = class_node.javascript.child_first_of(.class_heritage) orelse return null;
    const extends = heritage.child_first_of(.extends_clause) orelse blk: {
        if (heritage.holds(.extends_keyword)) break :blk heritage;
        return null;
    };
    const first = extends.child_first() orelse return null;
    const base_expression = front.view(first.node) orelse return null;
    const unwrapped = unwrap_base_expression(base_expression);
    const unwrapped_kind = unwrapped.javascript.kind();
    const is_ident = unwrapped_kind == .identifier_node or unwrapped_kind == .type_identifier;

    if (is_ident) {
        return resolve_class_by_span(front, unwrapped.span());
    }

    if (unwrapped.javascript.kind() == .member_expression) {
        const container = namespaces.resolve_qualified_container(
            front,
            unwrapped.span(),
        ) orelse return null;

        const view = front.view(container.node) orelse return null;
        if (!is_class_kind(view.javascript.kind())) return null;
        return container.node;
    }

    return null;
}

fn unwrap_base_expression(expression: View) View {
    assert(expression == .javascript);
    assert(expression.index() < expression.node_count());

    var current = expression;

    for (0..frame_depth_max) |_| {
        switch (current.javascript.kind()) {
            .generic_type, .instantiation_expression, .parenthesized_expression => {
                current = current.child_first() orelse return current;
            },
            else => return current,
        }
    }

    return current;
}

pub fn resolve_class_by_span(front: *const Front, span: Span) ?u32 {
    assert(is_script(front.language));
    assert(span.end() <= front.source.len);

    const bindings = front.bindings();

    if (bindings.reference_bound_named(span)) |index| {
        const reference = bindings.reference_at(index);

        if (reference.resolution == .bound) {
            const binding = bindings.at(reference.resolution.bound);
            if (binding.class == .import) return null;
            if (binding.class == .parameter) return null;

            const declared = front.view(binding.node) orelse return null;
            const declaring = declared.declaring_of();

            if (is_class_kind(declaring.javascript.kind())) {
                const outside_expression = declaring.javascript.kind() == .class and
                    !declaring.span().contains(span.offset);
                if (outside_expression) return null;
                return declaring.index();
            }

            if (declaring.javascript.kind() == .variable_declarator) {
                if (class_from_declarator(declaring)) |class_index| return class_index;
            }
        }
    }

    return resolve_class_sought(front, &.{
        .name = span.text(front.source),
        .offset = span.offset,
    });
}

fn class_from_declarator(declaring: View) ?u32 {
    assert(declaring == .javascript);
    assert(declaring.javascript.kind() == .variable_declarator);

    const declaration = declaring.as_declaration() orelse return null;
    const raw_value = declaration.value() orelse return null;
    const value = unwrap_value_down(raw_value);
    if (!is_class_kind(value.javascript.kind())) return null;

    assert(value.index() < declaring.node_count());

    return value.index();
}

fn resolve_class_sought(front: *const Front, sought: *const Sought) ?u32 {
    assert(is_script(front.language));
    assert(sought.name.len <= std.math.maxInt(u32));
    assert(sought.offset <= front.source.len);

    if (sought.name.len == 0) return null;

    const inner = class_expression_around(front, sought);
    const matches = types_named(front, &.{ .name = sought.name, .role = .class });
    const outer = matches.sole() orelse return if (matches.is_empty()) inner else null;
    if (inner) |held| return if (held == outer.node) held else null;
    return outer.node;
}

fn class_expression_around(front: *const Front, sought: *const Sought) ?u32 {
    assert(is_script(front.language));
    assert(sought.name.len > 0);
    assert(sought.offset <= front.source.len);

    var current = front.enclosing(.@"struct", sought.offset);

    for (0..frame_depth_max) |_| {
        const held = current orelse return null;

        if (held.javascript.kind() == .class) {
            if (class_own_name_of(front, held)) |own| {
                if (std.mem.eql(u8, own.text(front.source), sought.name)) return held.index();
            }
        }

        current = held.parent();
    }

    return null;
}

pub fn resolve_container_by_span(front: *const Front, span: Span) ?u32 {
    assert(is_script(front.language));
    assert(span.end() <= front.source.len);

    if (interface_by_span(front, span)) |interface_node| return interface_node;
    if (resolve_class_by_span(front, span)) |class_node| return class_node;

    const bindings = front.bindings();

    if (bindings.reference_bound_named(span)) |index| {
        const reference = bindings.reference_at(index);

        if (reference.resolution == .bound) {
            const binding = bindings.at(reference.resolution.bound);
            if (binding.class == .import) return null;
            if (binding.class == .parameter) return null;

            const declared = front.view(binding.node) orelse return null;
            const declaring = declared.declaring_of();
            const kind = declaring.javascript.kind();

            if (kind == .interface_declaration) return declaring.index();
            if (is_namespace_kind(kind)) {
                return namespaces.container_named_by(front, declaring, binding.name).node;
            }

            if (is_function_container(declaring)) return declaring.index();
        }
    }

    return resolve_unique_container_sought(front, &.{
        .name = span.text(front.source),
        .offset = span.offset,
    });
}

fn interface_by_span(front: *const Front, span: Span) ?u32 {
    assert(is_script(front.language));
    assert(span.end() <= front.source.len);

    const bindings = front.bindings();
    const index = bindings.reference_bound_named(span) orelse return null;
    const reference = bindings.reference_at(index);
    if (reference.resolution != .bound) return null;

    const binding = bindings.at(reference.resolution.bound);
    const declared = front.view(binding.node) orelse return null;
    const declaring = declared.declaring_of();
    if (declaring.javascript.kind() != .interface_declaration) return null;

    const merged = bindings.javascript.binding_newest_in(binding.scope, .value, &.{
        .name = binding.name.text(front.source),
        .source = front.source,
    });

    return if (merged == null) declaring.index() else null;
}

fn resolve_unique_container_sought(front: *const Front, sought: *const Sought) ?u32 {
    assert(is_script(front.language));
    assert(sought.name.len <= std.math.maxInt(u32));
    assert(sought.offset <= front.source.len);

    if (sought.name.len == 0) return null;

    const interfaces = types_named(front, &.{ .name = sought.name, .role = .interface });
    if (interfaces.is_empty()) return resolve_class_sought(front, sought);

    const classes = types_named(front, &.{ .name = sought.name, .role = .class });
    const is_shared = !classes.is_empty() or class_expression_around(front, sought) != null;
    if (is_shared) return null;

    const interface = interfaces.sole() orelse return null;

    return interface.node;
}

pub fn is_valid_ident_span(span: Span, source: []const u8) bool {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const text = span.text(source);
    if (text.len == 0) return false;

    for (text) |byte| {
        const valid = std.ascii.isAlphanumeric(byte) or byte == '_' or byte == '$';
        if (!valid) return false;
    }

    return true;
}

pub fn type_parse(front: *const Front, span: Span) ?TypeShape {
    assert(is_script(front.language));
    assert(span.end() <= front.source.len);

    return type_parse_scoped(front, .{ .scope = null, .span = span });
}

fn type_parse_scoped(front: *const Front, origin: TypeOrigin) ?TypeShape {
    assert(is_script(front.language));
    assert(origin.span.end() <= front.source.len);
    if (origin.scope) |held| assert(held.index() < front.node_count());

    var collected: ReceiverShapes = .{};

    type_shapes_collect(front, origin, &collected);

    if (collected.count == 1) {
        const only = collected.items[0];
        return .{
            .container = only.container,
            .coroutine = only.coroutine,
            .element = only.element,
            .index_depth = only.index_depth,
            .indexed = only.indexed,
            .key = only.key,
            .spelled = only.spelled,
        };
    }

    var unique_container: ?Shape = null;

    for (collected.slice()) |candidate| {
        if (candidate.container == null) continue;
        if (unique_container != null) return null;

        unique_container = candidate;
    }

    const chosen = unique_container orelse return null;
    return .{
        .container = chosen.container,
        .coroutine = chosen.coroutine,
        .element = chosen.element,
        .index_depth = chosen.index_depth,
        .indexed = chosen.indexed,
        .key = chosen.key,
        .spelled = chosen.spelled,
    };
}

fn type_shapes_collect(front: *const Front, start: TypeOrigin, out: *ReceiverShapes) void {
    assert(is_script(front.language));
    assert(start.span.end() <= front.source.len);

    var work: TypeWork = .{};

    work.push(.{
        .coroutine = false,
        .depth = 0,
        .scope = if (start.scope) |scope| scope.index() else null,
        .span = start.span,
    });

    var index: u32 = 0;

    for (0..targets_max * 4) |_| {
        if (index >= work.count) break;
        if (out.count >= targets_max) break;

        const item = work.items[index];
        index += 1;

        if (item.depth >= type_unwrap_max) continue;

        type_work_step(front, &item, &work, out);
    }
}

fn type_work_step(
    front: *const Front,
    item: *const TypeWork.Item,
    work: *TypeWork,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(item.span.end() <= front.source.len);

    const source = front.source;
    var current = span_trim_colon(item.span, source);
    var is_coroutine = item.coroutine;

    for (0..type_unwrap_max) |_| {
        current = span_trim(current, source);
        if (current.length == 0) return;

        const peeled = strip_prefix_keyword(current, &.{
            .keyword = "readonly",
            .source = source,
        }) orelse
            strip_parens(current, source);

        if (peeled) |next| {
            current = next;
            continue;
        }

        const union_parts = split_top_level(current, '|', source) orelse return;

        if (union_parts.count > 1) {
            var base = item.*;

            base.coroutine = is_coroutine;
            type_enqueue_union(union_parts.items[0..union_parts.count], base, source, work);
            return;
        }

        if (type_array_push(front, current, is_coroutine, out)) return;

        if (find_angle_open(current, source)) |open_relative| {
            switch (generic_at(current, open_relative, is_coroutine, source)) {
                .invalid => return,
                .done => |shape| {
                    out.push(Shape.from_js_type(shape), source);
                    return;
                },
                .unwrap => |next| {
                    current = next.span;
                    is_coroutine = next.coroutine;
                    continue;
                },
            }
        }

        const leaf: TypeWork.Item = .{
            .coroutine = is_coroutine,
            .depth = item.depth,
            .scope = item.scope,
            .span = current,
        };
        type_resolve_leaf(front, leaf, work, out);
        return;
    }
}

fn type_array_push(
    front: *const Front,
    current: Span,
    is_coroutine: bool,
    out: *ReceiverShapes,
) bool {
    assert(current.length > 0);
    assert(current.end() <= front.source.len);

    if (strip_trailing_array(current, front.source)) |element| {
        if (type_array_shape(front, element, is_coroutine)) |shape| {
            out.push(Shape.from_js_type(shape), front.source);
        }

        return true;
    }

    if (front.source[current.offset] != '[') return false;

    out.push(.{ .access = .instance, .spelled = current }, front.source);
    return true;
}

fn type_enqueue_union(
    parts: []const Span,
    base: TypeWork.Item,
    source: []const u8,
    work: *TypeWork,
) void {
    assert(parts.len > 1);
    assert(base.depth < type_unwrap_max);
    assert(source.len <= std.math.maxInt(u32));

    for (parts) |part| {
        const trimmed = span_trim(part, source);
        if (trimmed.length == 0) continue;
        if (scan.word_in(&nullish_types, trimmed.text(source))) continue;

        work.push(.{
            .coroutine = base.coroutine,
            .depth = base.depth + 1,
            .scope = base.scope,
            .span = trimmed,
        });
    }
}

fn type_resolve_leaf(
    front: *const Front,
    item: TypeWork.Item,
    work: *TypeWork,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(item.span.end() <= front.source.len);

    const source = front.source;
    const current = item.span;
    const scope = if (item.scope) |node| front.view(node) else null;

    if (index_signature_value(current, source)) |value_span| {
        out.push(
            Shape.from_js_type(.{
                .coroutine = item.coroutine,
                .element = value_span,
                .index_depth = 1,
                .indexed = true,
                .spelled = current,
            }),
            source,
        );

        return;
    }

    if (type_expand_named(front, scope, current)) |expanded| {
        work.push(.{
            .coroutine = item.coroutine,
            .depth = item.depth + 1,
            .scope = if (expanded.scope) |found| found.index() else null,
            .span = expanded.span,
        });

        return;
    }

    if (plain_type_resolve(front, current, item.coroutine)) |shape| {
        out.push(Shape.from_js_type(shape), source);
    }
}

fn type_expand_named(front: *const Front, scope: ?View, span: Span) ?TypeOrigin {
    assert(is_script(front.language));
    assert(span.end() <= front.source.len);
    if (scope) |anchor| assert(anchor.index() < front.node_count());

    const trimmed = span_trim(span, front.source);
    if (trimmed.length == 0) return null;

    if (std.mem.findScalar(u8, trimmed.text(front.source), '.') != null) {
        return namespaces.resolve_qualified_type_alias(front, trimmed);
    }

    if (!is_valid_ident_span(trimmed, front.source)) return null;

    const name = trimmed.text(front.source);
    if (scan.word_in(&ignored_types, name)) return null;

    if (scope) |anchor| {
        if (type_parameter_constraint_of(front, anchor, name)) |constraint| return constraint;
    }

    return type_alias_body_of(front, trimmed);
}

fn takes_type_parameters(kind: js_kind.Kind) bool {
    assert(kind.is_node());

    const takes = switch (kind) {
        .abstract_class_declaration,
        .abstract_method_signature,
        .arrow_function,
        .call_signature,
        .class,
        .class_declaration,
        .construct_signature,
        .constructor_type,
        .function_declaration,
        .function_expression,
        .function_signature,
        .function_type,
        .generator_function,
        .generator_function_declaration,
        .interface_declaration,
        .method_definition,
        .method_signature,
        .type_alias_declaration,
        => true,
        else => false,
    };

    if (kind == .program) assert(!takes);

    return takes;
}

fn type_parameter_constraint_of(front: *const Front, anchor: View, wanted: []const u8) ?TypeOrigin {
    assert(is_script(front.language));
    assert(anchor.index() < front.node_count());
    assert(wanted.len > 0);

    var current: ?View = anchor;

    for (0..frame_depth_max) |_| {
        const held = current orelse return null;

        const list = if (takes_type_parameters(held.javascript.kind()))
            held.javascript.child_first_of(.type_parameters)
        else
            null;

        if (list) |parameters| {
            var children = parameters.children();

            for (0..child_count_max) |_| {
                const parameter = children.next() orelse break;
                if (parameter.kind() != .type_parameter) continue;

                const ident = parameter.child_first_of(.type_identifier) orelse continue;
                if (!std.mem.eql(u8, ident.text(front.source), wanted)) continue;

                const constraint = parameter.child_first_of(.constraint) orelse return null;
                const bound = constraint.child_first() orelse return null;
                return .{ .scope = held, .span = bound.span() };
            }
        }

        current = held.parent();
    }

    return null;
}

fn type_alias_body_of(front: *const Front, span: Span) ?TypeOrigin {
    assert(is_script(front.language));
    assert(span.end() <= front.source.len);

    const bindings = front.bindings();

    if (bindings.reference_bound_named(span)) |index| {
        const reference = bindings.reference_at(index);

        if (reference.resolution == .bound) {
            const binding = bindings.at(reference.resolution.bound);
            const declared = front.view(binding.node) orelse return null;
            const declaring = declared.declaring_of();

            if (declaring.javascript.kind() == .type_alias_declaration) {
                return type_alias_rhs(front, declaring);
            }

            if (binding.class == .import) return null;
            if (binding.class == .parameter) return null;
        }
    }

    if (span.length == 0) return null;

    const aliases = types_named(front, &.{ .name = span.text(front.source), .role = .alias });
    const alias = aliases.sole() orelse return null;
    const node = front.view(alias.node) orelse return null;

    return type_alias_rhs(front, node);
}

pub fn type_alias_name_of(front: *const Front, node: View) ?Span {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    if (node.javascript.kind() != .type_alias_declaration) return null;

    const name = node.javascript.child_first_of(.type_identifier) orelse return null;

    return name.span();
}

pub fn type_alias_rhs(front: *const Front, alias: View) ?TypeOrigin {
    assert(is_script(front.language));
    assert(alias.javascript.kind() == .type_alias_declaration);

    var children = alias.children();
    var saw_name = false;

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;
        const kind = child.javascript.kind();

        if (!saw_name) {
            if (kind == .type_identifier) saw_name = true;
            continue;
        }

        if (kind == .type_parameters) continue;
        return .{ .scope = alias, .span = child.span() };
    }

    return null;
}

fn this_parameter_type_origin(front: *const Front, from: View) ?TypeOrigin {
    assert(is_script(front.language));
    assert(from.index() < front.node_count());

    var current: ?View = from;

    for (0..frame_depth_max) |_| {
        const held = current orelse return null;

        switch (held.javascript.kind()) {
            .arrow_function => {},
            .function_declaration,
            .function_expression,
            .generator_function,
            .generator_function_declaration,
            .method_definition,
            => return function_this_parameter_origin(front, held),
            .program => return null,
            else => {},
        }

        current = held.parent();
    }

    return null;
}

fn function_this_parameter_origin(front: *const Front, held: View) ?TypeOrigin {
    assert(is_script(front.language));
    assert(held.index() < front.node_count());

    const parameters = held.javascript.child_first_of(.formal_parameters) orelse return null;
    const first = parameters.child_first() orelse return null;
    const view_first = front.view(first.node) orelse return null;
    if (!is_parameter_kind(view_first.javascript.kind())) return null;

    const is_this = view_first.javascript.child_first_of(.this) != null or
        view_first.javascript.holds(.this_keyword);
    if (!is_this) return null;

    const ann = view_first.javascript.child_first_of(.type_annotation) orelse return null;
    return .{ .scope = held, .span = ann.span() };
}

fn hidden_by_with(front: *const Front, binding: u32, reference: *const Reference, node: View) bool {
    assert(node == .javascript);
    assert(binding < front.bindings().count());

    const body = with_body_of(front, reference.scope, node) orelse return false;
    const tree = node.javascript.tree;
    const row = front.bindings().at(binding);
    const scope = front.bindings().scope_at(row.scope);
    if (is_inside(tree, &.{ .inner = scope.node, .outer = body })) return false;

    const declared = front.view(row.node) orelse return true;
    const declaring = declared.declaring_of();
    if (!is_function_declaration_kind(declaring.javascript.kind())) return true;

    const block = declaring.parent() orelse return true;
    if (!is_inside(tree, &.{ .inner = block.index(), .outer = body })) return true;
    return !is_inside(tree, &.{ .inner = node.index(), .outer = block.index() });
}

fn is_inside(
    tree: *const TreeType(js_kind.Kind),
    nodes: *const struct { inner: u32, outer: u32 },
) bool {
    assert(nodes.inner < tree.count());
    assert(nodes.outer < tree.count());

    if (nodes.inner < nodes.outer) return false;

    return tree.at(nodes.inner).token_start < tree.at(nodes.outer).token_end;
}

fn with_body_of(front: *const Front, scope: u32, node: View) ?u32 {
    assert(node == .javascript);
    assert(scope < front.bindings().scope_count());

    const semantic = switch (front.bindings()) {
        .javascript => |held| held,
        else => return null,
    };

    if (semantic.scopes.full()) return with_body_around(node);

    const tree = node.javascript.tree;
    var held = semantic.scope_at(scope).extension.with_scope;

    for (0..semantic.scope_count()) |_| {
        if (held == scope_none) return null;

        const with = semantic.scope_at(held);

        assert(with.kind == .with);

        var child = tree.child_first_of(with.node);

        for (0..with_child_max) |index| {
            const body = child orelse break;

            if (index > 0) {
                if (is_inside(tree, &.{ .inner = node.index(), .outer = body })) return body;
            }

            child = tree.sibling_next_of(body);
        }

        held = semantic.scope_at(with.parent).extension.with_scope;
    }

    unreachable;
}

fn with_body_around(node: View) ?u32 {
    comptime assert(js_kind.Kind.with_statement.is_boundary());

    assert(node == .javascript);
    assert(node.index() < node.node_count());

    const tree = node.javascript.tree;
    var child = tree.rise_of(node.index()).top;

    for (0..frame_depth_max) |_| {
        const held = tree.parent_of(child) orelse return null;

        if (tree.kind_at(held) == .with_statement) {
            if (tree.child_first_of(held) != child) return child;
        }

        child = tree.rise_of(held).top;
    }

    return null;
}

fn generic_at(span: Span, open_relative: u32, is_coroutine: bool, source: []const u8) GenericStep {
    assert(span.end() <= source.len);
    assert(open_relative < span.length);

    const head_span: Span = .between(.{
        .start = span.offset,
        .stop = span.offset + open_relative,
    });

    const inner_span: Span = .between(.{
        .start = span.offset + open_relative + 1,
        .stop = span.end() - 1,
    });
    const head = span_trim(head_span, source);
    const inner = span_trim(inner_span, source);
    return generic_step(.{ .first = head, .second = inner }, is_coroutine, source);
}

fn generic_step(spans: SpanPair, is_coroutine: bool, source: []const u8) GenericStep {
    assert(spans.first.end() <= source.len);
    assert(spans.second.end() <= source.len);

    const arguments = split_top_level(spans.second, ',', source) orelse return .invalid;
    if (arguments.count == 0) return .invalid;

    const head = span_trim(spans.first, source);
    if (head.length == 0) return .invalid;

    if (std.mem.findScalar(u8, head.text(source), '.') != null) {
        return .{ .unwrap = .{ .coroutine = is_coroutine, .span = head } };
    }

    if (!is_valid_ident_span(head, source)) return .invalid;

    const name = head.text(source);
    const is_promise = std.mem.eql(u8, name, "Promise") or std.mem.eql(u8, name, "PromiseLike");

    if (is_promise) {
        return .{ .unwrap = .{ .coroutine = true, .span = arguments.items[0] } };
    }

    if (scan.word_in(&single_wrappers, name)) {
        return .{ .unwrap = .{ .coroutine = is_coroutine, .span = arguments.items[0] } };
    }

    if (scan.word_in(&sequence_wrappers, name)) {
        return .{ .done = .{
            .coroutine = is_coroutine,
            .element = arguments.items[0],
            .index_depth = 1,
            .indexed = true,
            .spelled = head,
        } };
    }

    if (scan.word_in(&mapping_wrappers, name)) {
        return .{ .done = .{
            .coroutine = is_coroutine,
            .element = if (arguments.count >= 2) arguments.items[1] else null,
            .index_depth = 1,
            .indexed = true,
            .key = arguments.items[0],
            .spelled = head,
        } };
    }

    return .{ .unwrap = .{ .coroutine = is_coroutine, .span = head } };
}

fn type_array_shape(front: *const Front, element: Span, is_coroutine: bool) ?TypeShape {
    assert(is_script(front.language));
    assert(element.end() <= front.source.len);

    const source = front.source;
    var depth: u8 = 1;
    var inner = span_trim(element, source);

    for (0..type_unwrap_max) |_| {
        const next = strip_trailing_array(inner, source) orelse break;
        inner = span_trim(next, source);
        depth +|= 1;
    }

    if (inner.length == 0) return null;

    const base_name = strip_parens(inner, source) orelse inner;
    return .{
        .coroutine = is_coroutine,
        .element = element,
        .index_depth = depth,
        .indexed = true,
        .spelled = base_name,
    };
}

fn plain_type_resolve(front: *const Front, span: Span, is_coroutine: bool) ?TypeShape {
    assert(is_script(front.language));
    assert(span.end() <= front.source.len);

    const source = front.source;
    const trimmed = span_trim(span, source);
    if (trimmed.length == 0) return null;

    if (std.mem.findScalar(u8, trimmed.text(source), '.') != null) {
        const segments = namespaces.Segments.of(trimmed, source) orelse return null;

        const container = namespaces.resolve_qualified_container(front, trimmed) orelse {
            return .{ .container = null, .coroutine = is_coroutine, .spelled = trimmed };
        };

        const tail = segments.items[segments.count - 1];
        return .{ .container = container.node, .coroutine = is_coroutine, .spelled = tail };
    }

    if (!is_valid_ident_span(trimmed, source)) return null;

    const name = trimmed.text(source);
    if (scan.word_in(&ignored_types, name)) return null;

    const container = resolve_container_by_span(front, trimmed);
    return .{ .container = container, .coroutine = is_coroutine, .spelled = trimmed };
}

fn span_trim_colon(span: Span, source: []const u8) Span {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    var trimmed = span_trim(span, source);

    if (trimmed.length > 0) {
        if (source[trimmed.offset] == ':') {
            const rest: Span = .{ .offset = trimmed.offset + 1, .length = trimmed.length - 1 };
            trimmed = span_trim(rest, source);
        }
    }

    return trimmed;
}

pub fn span_trim(span: Span, source: []const u8) Span {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    var start = span.offset;
    var end = span.end();

    while (start < end) : (start += 1) {
        if (!scan.is_ascii_whitespace(source[start])) break;
    }

    while (end > start) : (end -= 1) {
        if (!scan.is_ascii_whitespace(source[end - 1])) break;
    }

    return .between(.{ .start = start, .stop = end });
}

fn strip_prefix_keyword(
    span: Span,
    options: *const struct { keyword: []const u8, source: []const u8 },
) ?Span {
    assert(span.end() <= options.source.len);
    assert(options.keyword.len > 0);

    const text = span.text(options.source);
    if (text.len <= options.keyword.len) return null;
    if (!std.mem.startsWith(u8, text, options.keyword)) return null;
    if (!scan.is_ascii_whitespace(text[options.keyword.len])) return null;

    const start = span.offset + @as(u32, @intCast(options.keyword.len));
    return span_trim(.between(.{ .start = start, .stop = span.end() }), options.source);
}

fn strip_parens(span: Span, source: []const u8) ?Span {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const text = span.text(source);
    if (text.len < 2) return null;
    if (text[0] != '(') return null;
    if (text[text.len - 1] != ')') return null;

    var depth: u32 = 0;

    for (text, 0..) |byte, index| {
        if (byte == '(') {
            depth += 1;
        } else if (byte == ')') {
            depth -|= 1;

            if (depth == 0) {
                if (index + 1 < text.len) return null;
            }
        } else {}
    }

    if (depth != 0) return null;

    return span_trim(.between(.{ .start = span.offset + 1, .stop = span.end() - 1 }), source);
}

fn strip_trailing_array(span: Span, source: []const u8) ?Span {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const text = span.text(source);
    if (text.len < 3) return null;
    if (text[text.len - 1] != ']') return null;

    var open = text.len - 1;

    while (open > 0) {
        open -= 1;

        if (scan.is_ascii_whitespace(text[open])) continue;
        if (text[open] != '[') return null;

        return span_trim(
            .between(.{ .start = span.offset, .stop = span.offset + @as(u32, @intCast(open)) }),
            source,
        );
    }

    return null;
}

fn index_signature_value(span: Span, source: []const u8) ?Span {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const text = span.text(source);
    if (text.len < 6) return null;
    if (text[0] != '{') return null;
    if (text[text.len - 1] != '}') return null;

    const inner_span: Span = .between(.{ .start = span.offset + 1, .stop = span.end() - 1 });
    const inner = span_trim(inner_span, source);
    const inner_text = inner.text(source);
    if (inner_text.len == 0) return null;
    if (inner_text[0] != '[') return null;

    const close = std.mem.findScalar(u8, inner_text, ']') orelse return null;
    const after = span_trim(
        .between(.{ .start = inner.offset + @as(u32, @intCast(close)) + 1, .stop = inner.end() }),
        source,
    );
    const after_text = after.text(source);
    if (after_text.len == 0) return null;
    if (after_text[0] != ':') return null;

    var value = span_trim(.between(.{ .start = after.offset + 1, .stop = after.end() }), source);

    if (value.length > 0) {
        if (source[value.end() - 1] == ';') {
            value = span_trim(
                .between(.{ .start = value.offset, .stop = value.end() - 1 }),
                source,
            );
        }
    }

    if (value.length == 0) return null;
    return value;
}

fn find_angle_open(span: Span, source: []const u8) ?u32 {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const text = span.text(source);
    if (text.len < 3) return null;
    if (text[text.len - 1] != '>') return null;

    var angle_depth: u32 = 0;
    var group_depth: u32 = 0;
    var index = text.len;

    while (index > 0) {
        index -= 1;

        const byte = text[index];

        switch (byte) {
            ')', ']', '}' => {
                group_depth += 1;
                continue;
            },
            '(', '[', '{' => {
                if (group_depth == 0) return null;

                group_depth -= 1;
                continue;
            },
            else => {},
        }

        if (group_depth > 0) continue;

        if (byte == '>') {
            const is_arrow = index > 0 and text[index - 1] == '=';
            if (!is_arrow) angle_depth += 1;
        } else if (byte == '<') {
            angle_depth -|= 1;

            if (angle_depth == 0) {
                if (index == 0) return null;

                const found: u32 = @intCast(index);

                assert(found < span.length);

                return found;
            }
        } else {}
    }

    return null;
}

fn split_top_level(span: Span, separator: u8, source: []const u8) ?SplitArgs {
    assert(span.end() <= source.len);
    assert(separator == '|' or separator == ',');

    const text = span.text(source);
    var result: SplitArgs = .{ .count = 0, .items = undefined };
    var depth: u32 = 0;
    var start: u32 = 0;

    for (text, 0..) |byte, index| {
        const position: u32 = @intCast(index);

        switch (byte) {
            '(', '[', '{', '<' => {
                depth += 1;
                continue;
            },
            ')', ']', '}' => {
                depth -|= 1;
                continue;
            },
            '>' => {
                const is_arrow = index > 0 and text[index - 1] == '=';
                if (!is_arrow) depth -|= 1;
                continue;
            },
            else => {},
        }

        if (byte != separator) continue;
        if (depth != 0) continue;
        if (result.count >= split_items_max) return null;

        result.items[result.count] = span_trim(
            .between(.{ .start = span.offset + start, .stop = span.offset + position }),
            source,
        );
        result.count += 1;
        start = position + 1;
    }

    if (result.count >= split_items_max) return null;

    result.items[result.count] = span_trim(
        .between(.{ .start = span.offset + start, .stop = span.end() }),
        source,
    );
    result.count += 1;
    return result;
}

fn segment_last_of(span: Span, source: []const u8) ?Span {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const trimmed = span_trim(span, source);
    const text = trimmed.text(source);
    if (text.len == 0) return null;

    const dot = std.mem.findScalarLast(u8, text, '.');

    const start = if (dot) |position|
        trimmed.offset + @as(u32, @intCast(position)) + 1
    else
        trimmed.offset;

    const segment = span_trim(.between(.{ .start = start, .stop = trimmed.end() }), source);
    if (segment.length == 0) return null;

    for (segment.text(source)) |byte| {
        const valid = std.ascii.isAlphanumeric(byte) or byte == '_' or byte == '$';
        if (!valid) return null;
    }

    return segment;
}

fn array_pattern_slot(front: *const Front, pattern: View, offset: u32) ?u32 {
    assert(is_script(front.language));
    assert(pattern.javascript.kind() == .array_pattern);
    assert(offset <= front.source.len);

    var matched = false;
    var elements = pattern.children();

    for (0..child_count_max) |_| {
        const item = elements.next() orelse break;
        if (!item.span().contains(offset)) continue;
        if (item.javascript.kind() == .rest_pattern) return null;

        matched = true;
        break;
    }

    if (!matched) return null;

    const tokens = front.tokens();
    var positions = pattern.javascript.positions();
    var slot: u32 = 0;

    for (0..child_count_max) |_| {
        const position = positions.next() orelse break;

        assert(position < tokens.len);

        if (tokens[position].offset >= offset) break;
        if (pattern.javascript.raw[position] == .comma) slot += 1;
    }

    assert(slot <= child_count_max);

    return slot;
}

fn walked_input_of(front: *const Front, declaring: View, name: Span) ?ForOfInput {
    assert(is_script(front.language));
    assert(declaring.index() < front.node_count());

    if (declaring.javascript.kind() != .for_in_statement) return null;
    if (!declaring.javascript.holds(.of_keyword)) return null;

    var children = declaring.children();
    const pattern = children.next() orelse return null;
    const iterable = children.next() orelse return null;

    if (!pattern.span().contains(name.offset)) return null;
    return .{ .iterable = iterable, .part = .entry };
}

fn callback_input_of(front: *const Front, declaring: View, name: Span) ?ForOfInput {
    assert(is_script(front.language));
    assert(declaring.index() < front.node_count());
    assert(name.end() <= front.source.len);

    const slot_information = callback_parameter_slot(front, declaring, name) orelse return null;
    const wrapped = unwrap_value_up(slot_information.function);
    const arguments = wrapped.parent() orelse return null;
    if (arguments.javascript.kind() != .arguments) return null;

    const call_view = arguments.parent() orelse return null;
    if (call_view.javascript.kind() != .call_expression) return null;

    const call = call_view.as_call() orelse return null;
    const invoked = call_invoked_of(front, call) orelse return null;
    const receiver = invoked.receiver orelse return null;
    const method_span = stripped_name_span(front.source, front.tokens()[invoked.name]);
    const method_name = method_span.text(front.source);
    var argument_iterator = arguments.children();
    const argument_first = argument_iterator.next() orelse return null;

    if (argument_first.index() != wrapped.index()) {
        const second_argument = argument_iterator.next() orelse return null;
        if (second_argument.index() != wrapped.index()) return null;
        if (!is_array_from_target(front, receiver, method_name)) return null;
        if (slot_information.slot != 0) return null;

        return .{ .iterable = argument_first, .part = .entry };
    }

    const part = callback_method_part(method_name, slot_information.slot) orelse return null;
    return .{ .iterable = receiver, .part = part };
}

fn is_array_from_target(front: *const Front, receiver: View, method_name: []const u8) bool {
    assert(is_script(front.language));
    assert(receiver.index() < front.node_count());

    if (!std.mem.eql(u8, method_name, "from")) return false;

    const base = unwrap_value_down(receiver);
    if (base.javascript.kind() != .identifier_node) return false;
    if (!std.mem.eql(u8, base.text(front.source), "Array")) return false;
    return calls_module.bridge_lookup_declaring_view(front, base.span()) == null;
}

fn callback_parameter_slot(front: *const Front, declaring: View, name: Span) ?CallbackSlot {
    assert(is_script(front.language));
    assert(declaring.index() < front.node_count());
    assert(name.end() <= front.source.len);

    const kind = declaring.javascript.kind();

    if (kind == .arrow_function) {
        return .{ .function = declaring, .slot = 0 };
    }

    const parameters: View = if (kind == .formal_parameters)
        declaring
    else if (is_parameter_kind(kind)) blk: {
        const parent = declaring.parent() orelse return null;
        if (parent.javascript.kind() != .formal_parameters) return null;
        break :blk parent;
    } else return null;

    const function = parameters.parent() orelse return null;
    const fn_kind = function.javascript.kind();
    const is_callback = fn_kind == .arrow_function or fn_kind == .function_expression;
    if (!is_callback) return null;

    var items = parameters.children();

    for (0..child_count_max) |slot| {
        const parameter = items.next() orelse return null;
        if (!parameter.span().contains(name.offset)) continue;
        return .{ .function = function, .slot = @intCast(slot) };
    }

    return null;
}

fn callback_method_part(method: []const u8, slot: u32) ?ForOfInput.Part {
    assert(method.len <= std.math.maxInt(u32));
    assert(slot < child_count_max);

    const element_first = [_][]const u8{
        "every",
        "filter",
        "find",
        "findIndex",
        "findLast",
        "findLastIndex",
        "flatMap",
        "forEach",
        "map",
        "some",
    };

    if (scan.word_in(&element_first, method)) {
        if (slot == 0) return .element;

        if (slot == 1) {
            if (std.mem.eql(u8, method, "forEach")) return .key;
        }

        return null;
    }

    const is_reduce = std.mem.eql(u8, method, "reduce") or std.mem.eql(u8, method, "reduceRight");
    if (is_reduce) return if (slot == 1) .element else null;

    const is_sort = std.mem.eql(u8, method, "sort") or std.mem.eql(u8, method, "toSorted");
    if (is_sort) return if (slot <= 1) .element else null;

    return null;
}

pub fn instanceof_narrowing(
    calls: *const Calls,
    front: *const Front,
    receiver: View,
) ?TypeShape {
    assert(is_script(front.language));
    assert(receiver.index() < front.node_count());

    const target = unwrap_value_down(receiver);
    const kind = target.javascript.kind();
    const eligible = kind == .identifier_node or kind == .member_expression;
    if (!eligible) return null;

    if (calls.narrowings.empty()) return null;

    const key: NarrowingKey = .of(front.source, target);
    if (!narrowing_is_tested(calls.narrowings.const_slice(), key)) return null;

    var child = receiver;

    for (0..frame_depth_max) |_| {
        const parent = child.parent() orelse return null;

        const context: NarrowContext = .{
            .child = child,
            .key = key,
            .parent = parent,
            .target = target,
        };

        switch (parent_narrowing(calls, front, &context)) {
            .found => |shape| return shape,
            .stop => return null,
            .none => {},
        }

        const boundary = switch (parent.javascript.kind()) {
            .arrow_function,
            .class,
            .class_declaration,
            .abstract_class_declaration,
            .function_declaration,
            .function_expression,
            .generator_function,
            .generator_function_declaration,
            .method_definition,
            => true,
            else => false,
        };

        if (boundary) return null;

        child = parent;
    }

    return null;
}

pub fn instanceof_narrowing_at(calls: *const Calls, front: *const Front, name: Span) ?TypeShape {
    assert(is_script(front.language));
    assert(name.end() <= front.source.len);

    const bindings = front.bindings();
    const index = bindings.reference_bound_named(name) orelse return null;
    const reference = bindings.reference_at(index);
    const node = front.view(reference.node) orelse return null;
    return instanceof_narrowing(calls, front, node);
}

fn parent_narrowing(
    calls: *const Calls,
    front: *const Front,
    context: *const NarrowContext,
) NarrowStep {
    assert(is_script(front.language));
    assert(context.parent.index() < context.child.index());

    const parent = context.parent;
    const child = context.child;
    const target = context.target;

    switch (parent.javascript.kind()) {
        .binary_expression => {
            const is_and = parent.javascript.holds(.ampersand_ampersand);
            const is_or = parent.javascript.holds(.bar_bar);
            const is_logical = is_and or is_or;
            if (!is_logical) return .none;

            var parts = parent.children();
            const lhs = parts.next() orelse return .none;
            const rhs = parts.next() orelse return .none;
            if (rhs.index() != child.index()) return .none;

            return condition_narrowing(front, &.{ .first = lhs, .second = target }, is_or);
        },
        .ternary_expression => {
            var parts = parent.children();
            const cond = parts.next() orelse return .none;
            const then_arm = parts.next() orelse return .none;
            const else_arm = parts.next() orelse return .none;
            const is_arm = child.index() == then_arm.index() or child.index() == else_arm.index();
            if (!is_arm) return .none;

            const negated = child.index() == else_arm.index();

            return condition_narrowing(front, &.{ .first = cond, .second = target }, negated);
        },
        .if_statement => {
            var parts = parent.children();
            const cond = parts.next() orelse return .none;
            const body = parts.next() orelse return .none;
            if (child.index() == cond.index()) return .none;

            const negated = child.index() != body.index();

            return condition_narrowing(front, &.{ .first = cond, .second = target }, negated);
        },
        .program, .statement_block, .switch_case, .switch_default => {
            return block_narrowing(calls, front, context);
        },
        else => return .none,
    }
}

fn block_narrowing(
    calls: *const Calls,
    front: *const Front,
    context: *const NarrowContext,
) NarrowStep {
    assert(is_script(front.language));
    assert(context.parent.index() < context.child.index());

    const block = context.parent.index();
    const target = context.target;
    const narrowings = calls.narrowings.const_slice();

    const bound: Narrowing = .{
        .block = block,
        .key = context.key,
        .statement = context.child.index(),
    };

    const stop = std.sort.partitionPoint(Narrowing, narrowings, bound, narrowing_before);

    for (0..stop) |offset| {
        const narrowing = narrowings[stop - 1 - offset];
        if (narrowing.key != context.key) break;
        if (narrowing.block != block) break;

        const statement = front.view(narrowing.statement) orelse continue;

        if (statement_assigns_target(front, &.{ .first = statement, .second = target })) {
            return .stop;
        }

        const cond = exit_condition_of(statement) orelse continue;

        if (instanceof_from_cond(front, &.{ .first = cond, .second = target }, true)) |found| {
            return .{ .found = found };
        }
    }

    return .none;
}

fn condition_narrowing(front: *const Front, pair: *const ViewPair, negated: bool) NarrowStep {
    assert(is_script(front.language));
    assert(pair.first.index() < front.node_count());

    const found = instanceof_from_cond(front, pair, negated) orelse return .none;

    return .{ .found = found };
}

fn exit_condition_of(statement: View) ?View {
    assert(statement == .javascript);
    assert(statement.index() < statement.node_count());

    if (statement.javascript.kind() != .if_statement) return null;

    var parts = statement.children();
    const cond = parts.next() orelse return null;
    const body = parts.next() orelse return null;
    if (parts.next() != null) return null;

    return if (statement_always_exits(body)) cond else null;
}

fn narrowing_before(bound: Narrowing, narrowing: Narrowing) bool {
    assert(bound.block <= bound.statement);
    assert(narrowing.block <= narrowing.statement);

    return Narrowing.less({}, narrowing, bound);
}

fn narrowing_is_tested(narrowings: []const Narrowing, key: NarrowingKey) bool {
    assert(narrowings.len <= std.math.maxInt(u32));

    const bound: Narrowing = .{ .block = 0, .key = key, .statement = 0 };
    const first = std.sort.partitionPoint(Narrowing, narrowings, bound, narrowing_before);

    assert(first <= narrowings.len);

    if (first == narrowings.len) return false;

    return narrowings[first].key == key;
}

fn narrowing_push(calls: *Calls, narrowing: Narrowing) error{Truncated}!void {
    assert(narrowing.block <= narrowing.statement);
    assert(calls.narrowings.count() <= calls.narrowings.capacity());

    if (calls.narrowings.full()) return error.Truncated;

    calls.narrowings.push(narrowing);
}

pub fn narrowings_collect(calls: *Calls, front: *const Front) void {
    assert(is_script(front.language));
    assert(calls.narrowings.empty());

    if (std.mem.find(u8, front.source, "instanceof") == null) return;

    narrowings_index(calls, front) catch |err| switch (err) {
        error.Truncated => calls.truncated.narrowings = true,
    };

    std.sort.pdq(Narrowing, calls.narrowings.slice(), {}, Narrowing.less);
}

fn narrowings_index(calls: *Calls, front: *const Front) error{Truncated}!void {
    assert(is_script(front.language));
    assert(calls.narrowings.empty());

    for (0..front.node_count()) |position| {
        const node = front.view(@intCast(position)) orelse continue;
        const target = instanceof_target_of(node) orelse continue;
        const key: NarrowingKey = .of(front.source, target);

        try narrowing_push(calls, .{ .block = 0, .key = key, .statement = 0 });
    }

    const tested = narrowings_deduplicate(calls);

    for (0..front.node_count()) |position| {
        const statement = front.view(@intCast(position)) orelse continue;
        const block = statement.parent() orelse continue;

        switch (block.javascript.kind()) {
            .program, .statement_block, .switch_case, .switch_default => {},
            else => continue,
        }

        const held: BlockStatement = .{ .block = block, .statement = statement };

        try statement_index(calls, front, &held, tested);
    }
}

fn narrowings_deduplicate(calls: *Calls) u32 {
    const narrowings = calls.narrowings.slice();

    assert(narrowings.len <= calls.narrowings.capacity());

    std.sort.pdq(Narrowing, narrowings, {}, Narrowing.less);

    var kept: u32 = 0;

    for (narrowings) |narrowing| {
        if (kept > 0) {
            if (narrowings[kept - 1].key == narrowing.key) continue;
        }

        narrowings[kept] = narrowing;
        kept += 1;
    }

    calls.narrowings.truncate(kept);

    assert(calls.narrowings.count() == kept);

    return kept;
}

fn statement_index(
    calls: *Calls,
    front: *const Front,
    held: *const BlockStatement,
    tested: u32,
) error{Truncated}!void {
    assert(held.block.index() < held.statement.index());
    assert(tested <= calls.narrowings.count());

    const block = held.block.index();
    const source = front.source;
    const statement = held.statement.index();

    if (assigned_target_of(held.statement)) |target| {
        const key: NarrowingKey = .of(source, target);
        const names = calls.narrowings.const_slice()[0..tested];
        if (!narrowing_is_tested(names, key)) return;

        return narrowing_push(calls, .{ .block = block, .key = key, .statement = statement });
    }

    const cond = exit_condition_of(held.statement) orelse return;
    var walk: ConditionWalk = .init(cond, true);

    for (0..cond_work_max) |_| {
        const term = walk.next() orelse break;
        const tests = negated_of(term) orelse continue;
        const target = instanceof_target_of(tests) orelse continue;

        if (instanceof_term(front, &.{ .first = term, .second = target }, true) == null) continue;

        const key: NarrowingKey = .of(source, target);

        try narrowing_push(calls, .{ .block = block, .key = key, .statement = statement });
    }
}

fn negated_of(expression: View) ?View {
    assert(expression == .javascript);
    assert(expression.index() < expression.node_count());

    if (expression.javascript.kind() != .unary_expression) return null;
    if (!expression.javascript.holds(.bang)) return null;

    return unwrap_value_down(expression.child_first() orelse return null);
}

fn instanceof_target_of(expression: View) ?View {
    assert(expression == .javascript);
    assert(expression.index() < expression.node_count());

    if (expression.javascript.kind() != .binary_expression) return null;
    if (!expression.javascript.holds(.instanceof_keyword)) return null;

    return unwrap_value_down(expression.child_first() orelse return null);
}

fn statement_always_exits(statement: View) bool {
    assert(statement == .javascript);
    assert(statement.index() < statement.node_count());

    const held = if (statement.javascript.kind() == .statement_block)
        statement.children().last() orelse return false
    else
        statement;

    return switch (held.javascript.kind()) {
        .break_statement, .continue_statement, .return_statement, .throw_statement => true,
        else => false,
    };
}

fn assigned_target_of(statement: View) ?View {
    assert(statement == .javascript);
    assert(statement.index() < statement.node_count());

    const held = if (statement.javascript.kind() == .expression_statement)
        statement.child_first() orelse return null
    else
        statement;

    const kind = held.javascript.kind();
    const is_assign = kind == .assignment_expression or kind == .augmented_assignment_expression;
    if (!is_assign) return null;

    return unwrap_value_down(held.child_first() orelse return null);
}

fn statement_assigns_target(front: *const Front, pair: *const ViewPair) bool {
    assert(is_script(front.language));
    assert(pair.first.index() < front.node_count());

    const assigned = assigned_target_of(pair.first) orelse return false;

    return targets_equal(front.source, &.{ .left = assigned, .right = pair.second });
}

fn instanceof_from_cond(front: *const Front, pair: *const ViewPair, negated: bool) ?TypeShape {
    assert(is_script(front.language));
    assert(pair.first.index() < front.node_count());

    var walk: ConditionWalk = .init(pair.first, negated);

    for (0..cond_work_max) |_| {
        const item = walk.next() orelse break;

        if (instanceof_term(front, &.{ .first = item, .second = pair.second }, negated)) |found| {
            return found;
        }
    }

    return null;
}

fn instanceof_term(front: *const Front, pair: *const ViewPair, negated: bool) ?TypeShape {
    assert(is_script(front.language));
    assert(pair.first.index() < front.node_count());

    const expression = pair.first;
    const target = pair.second;

    if (!negated) return instanceof_match(front, pair);

    const inner = negated_of(expression) orelse return null;
    return instanceof_match(front, &.{ .first = inner, .second = target });
}

fn instanceof_match(front: *const Front, pair: *const ViewPair) ?TypeShape {
    assert(is_script(front.language));
    assert(pair.first.index() < front.node_count());

    const lhs = instanceof_target_of(pair.first) orelse return null;
    var parts = pair.first.children();
    _ = parts.next() orelse return null;
    const rhs = unwrap_value_down(parts.next() orelse return null);

    if (!targets_equal(front.source, &.{ .left = lhs, .right = pair.second })) return null;
    return type_parse(front, rhs.span());
}

fn targets_equal(source: []const u8, pair: *const struct { left: View, right: View }) bool {
    assert(pair.left.span().end() <= source.len);
    assert(pair.right.span().end() <= source.len);

    const left_text = scan.trim_ascii(pair.left.span().text(source));
    const right_text = scan.trim_ascii(pair.right.span().text(source));
    return std.mem.eql(u8, left_text, right_text);
}

pub fn collection_call_shape(
    front: *const Front,
    options: *const struct { element: ?Span, key: ?Span },
    spelled: Span,
    name: []const u8,
) ?TypeShape {
    assert(is_script(front.language));
    assert(name.len > 0);
    if (options.element) |held| assert(held.end() <= front.source.len);

    const item = options.element orelse return null;

    if (scan.word_in(&.{ "at", "find", "get", "pop", "shift" }, name)) {
        return type_parse(front, item);
    }

    if (std.mem.eql(u8, name, "values")) {
        return .{ .element = item, .index_depth = 1, .indexed = true, .spelled = spelled };
    }

    if (std.mem.eql(u8, name, "keys")) {
        const key_span = options.key orelse return null;
        return .{ .element = key_span, .index_depth = 1, .indexed = true, .spelled = spelled };
    }

    return null;
}

pub fn type_assertion_shape(front: *const Front, held: View) ?TypeShape {
    assert(is_script(front.language));
    assert(held.index() < front.node_count());

    if (held.javascript.kind() == .as_expression) {
        var children = held.children();
        _ = children.next() orelse return null;

        const target = children.next() orelse return null;
        return type_parse(front, target.span());
    }

    if (held.javascript.kind() == .type_assertion) {
        const type_arguments = held.child_first() orelse return null;
        const span = type_arguments.span();
        const source = front.source;
        const text = span.text(source);
        if (text.len < 3) return null;
        if (text[0] != '<') return null;
        if (text[text.len - 1] != '>') return null;

        const inner: Span = .between(.{ .start = span.offset + 1, .stop = span.end() - 1 });
        return type_parse(front, inner);
    }

    if (held.javascript.kind() == .satisfies_expression) {
        var children = held.children();
        _ = children.next() orelse return null;

        const target = children.next() orelse return null;
        return type_parse(front, target.span());
    }

    return null;
}

fn enclosing_block_of(node: View) ?u32 {
    assert(node == .javascript);
    assert(node.index() < node.node_count());

    var current = node;

    for (0..frame_depth_max) |_| {
        const parent = current.parent() orelse return null;

        switch (parent.javascript.kind()) {
            .ambient_declaration, .export_statement, .expression_statement => current = parent,
            else => return parent.index(),
        }
    }

    return null;
}

pub fn assigned_function_rhs(front: *const Front, assignment: View, lhs_node: u32) ?View {
    assert(is_script(front.language));
    assert(assignment.index() < front.node_count());

    if (assignment.javascript.kind() != .assignment_expression) return null;

    var children = assignment.children();
    const lhs = children.next() orelse return null;
    const rhs = children.next() orelse return null;
    if (unwrap_value_down(lhs).index() != lhs_node) return null;

    const value = unwrap_value_down(rhs);
    if (value.as_function() == null) return null;
    return value;
}

pub fn unique_container_named(front: *const Front, wanted: []const u8) ContainerMatch {
    assert(is_script(front.language));
    assert(wanted.len <= std.math.maxInt(u32));

    if (wanted.len == 0) return .missing;

    var found: ?u32 = null;

    for ([_]TypeNames.Role{ .class, .interface, .namespace }) |role| {
        const matches = types_named(front, &.{ .name = wanted, .role = role });
        if (matches.is_empty()) continue;

        const sole = matches.sole() orelse return .ambiguous;
        if (found != null) return .ambiguous;

        found = sole.node;
    }

    return if (found) |node| .{ .unique = node } else .missing;
}

pub fn field_value_of(front: *const Front, field: View) ?View {
    assert(is_script(front.language));
    assert(field.index() < front.node_count());

    const kind = field.javascript.kind();
    const is_field = kind == .field_definition or kind == .public_field_definition;
    if (!is_field) return null;

    var children = field.children();
    var past_name = false;

    for (0..child_count_max) |_| {
        const child = children.next() orelse return null;

        switch (child.javascript.kind()) {
            .accessibility_modifier, .decorator, .override_modifier => continue,
            .type_annotation => {
                past_name = true;
                continue;
            },
            else => {
                if (!past_name) {
                    past_name = true;
                    continue;
                }

                return child;
            },
        }
    }

    return null;
}

pub fn pair_value_of(pair: View) ?View {
    assert(pair == .javascript);
    assert(pair.javascript.kind() == .pair);

    var children = pair.children();
    _ = children.next() orelse return null;
    return children.next();
}

pub fn has_extends_clause(class_node: View) bool {
    assert(class_node == .javascript);
    assert(is_class_kind(class_node.javascript.kind()));

    const heritage = class_node.javascript.child_first_of(.class_heritage) orelse return false;
    return heritage.child_first_of(.extends_clause) != null or heritage.holds(.extends_keyword);
}

pub fn is_diverging_or_null(front: *const Front, expression: View) bool {
    assert(is_script(front.language));
    assert(expression.index() < front.node_count());

    const kind = expression.javascript.kind();
    if (kind == .null) return true;
    if (kind == .undefined) return true;

    const text = scan.trim_ascii(expression.span().text(front.source));
    return std.mem.eql(u8, text, "null") or std.mem.eql(u8, text, "undefined");
}

pub fn branch_pair_of(expression: View) ?ViewPair {
    assert(expression == .javascript);
    assert(expression.index() < expression.node_count());

    if (expression.javascript.kind() == .ternary_expression) {
        var children = expression.children();
        _ = children.next() orelse return null;

        const first = children.next() orelse return null;
        const second = children.next() orelse return null;
        return .{ .first = first, .second = second };
    }

    if (expression.javascript.kind() == .binary_expression) {
        const logical = expression.javascript.holds(.bar_bar) or
            expression.javascript.holds(.question_question);
        if (!logical) return null;

        var children = expression.children();
        const first = children.next() orelse return null;
        const second = children.next() orelse return null;
        return .{ .first = first, .second = second };
    }

    return null;
}

pub fn parameter_type_of(front: *const Front, declaring: View, name: Span) ?TypeShape {
    assert(is_script(front.language));
    assert(declaring.index() < front.node_count());
    assert(name.end() <= front.source.len);

    const origin = declaring_type_origin(front, declaring, name) orelse return null;
    return type_parse_scoped(front, origin);
}

fn declaring_type_origin(front: *const Front, declaring: View, name: Span) ?TypeOrigin {
    assert(is_script(front.language));
    assert(declaring.index() < front.node_count());
    assert(name.end() <= front.source.len);

    if (declaring.javascript.child_first_of(.type_annotation)) |ann| {
        return .{ .scope = declaring, .span = ann.span() };
    }

    if (declaring.javascript.kind() == .formal_parameters) {
        var parameters = declaring.children();

        for (0..child_count_max) |_| {
            const parameter = parameters.next() orelse return null;
            if (!parameter.span().contains(name.offset)) continue;

            const ann = parameter.javascript.child_first_of(.type_annotation) orelse return null;
            return .{ .scope = declaring, .span = ann.span() };
        }
    }

    return null;
}

pub fn new_callee_class(front: *const Front, call: Call) ?Container {
    assert(is_script(front.language));
    assert(call.view.javascript.kind() == .new_expression);

    const raw_callee = call.callee() orelse return null;
    const callee = unwrap_value_down(raw_callee);

    if (callee.javascript.kind() == .this) {
        const context = this_context_of(front, callee) orelse return null;
        if (context.access != .static) return null;
        return context.container;
    }

    if (is_class_kind(callee.javascript.kind())) {
        const name = class_name_of(front, callee);
        return .{ .anonymous = name == null, .name = name, .node = callee.index() };
    }

    if (callee.javascript.kind() == .identifier_node) {
        const node = resolve_class_by_span(front, callee.span()) orelse return null;
        const view = front.view(node) orelse return null;
        const name = class_name_of(front, view);
        return .{ .anonymous = name == null, .name = name, .node = node };
    }

    return null;
}

pub fn new_callee_type(front: *const Front, call: Call) ?TypeShape {
    assert(is_script(front.language));
    assert(call.view.javascript.kind() == .new_expression);

    const raw_callee = call.callee() orelse return null;
    const callee = unwrap_value_down(raw_callee);
    const type_arguments = call.view.javascript.child_first_of(.type_arguments);
    const callee_kind = callee.javascript.kind();
    const is_target = callee_kind == .identifier_node or callee_kind == .member_expression;
    if (!is_target) return null;

    const base_span = callee.span();

    const span: Span = if (type_arguments) |arguments|
        .between(.{ .start = base_span.offset, .stop = arguments.span().end() })
    else
        base_span;

    return type_parse(front, span);
}

pub fn constructor_name_matches(front: *const Front, method: View) bool {
    assert(is_script(front.language));
    assert(method.javascript.kind() == .method_definition);

    const token = member_name_token(front, method) orelse return false;
    const span = stripped_name_span(front.source, front.tokens()[token]);
    return keys_equal(&.{ .left = span.text(front.source), .right = "constructor" });
}

pub fn array_first_element(expression: View) ?View {
    assert(expression == .javascript);
    assert(expression.index() < expression.node_count());

    if (expression.javascript.kind() != .array) return null;
    return expression.child_first();
}

pub fn member_matches(
    front: *const Front,
    fn_view: View,
    access: MemberAccess,
    accessor: Accessor,
) bool {
    assert(is_script(front.language));
    assert(fn_view.index() < front.node_count());

    switch (access) {
        .any => {},
        .instance => if (is_static_row(front, fn_view)) return false,
        .static => if (!is_static_row(front, fn_view)) return false,
    }

    if (accessor != .any) {
        if (accessor_kind(front, fn_view) != accessor) return false;
    }

    return true;
}

pub fn rows_deduplicate(calls: *Calls) void {
    assert(calls.nodes.empty());
    assert(calls.rows.count() <= calls.rows.capacity());

    const count = calls.rows.count();
    if (count < 2) return;

    calls_module.bridge_index_nodes(calls);
    calls.marks.clear();

    for (0..count) |_| calls.marks.push(true);

    const rows = calls.rows.const_slice();
    const nodes = calls.nodes.const_slice();
    const keep = calls.marks.slice();
    var duplicate = false;

    for (1..count) |index| {
        const previous = nodes[index - 1];
        const current = nodes[index];
        if (rows[previous].node != rows[current].node) continue;

        keep[current] = false;
        duplicate = true;
    }

    if (duplicate) {
        var write: u32 = 0;
        const mutable = calls.rows.slice();

        for (0..count) |index| {
            if (!keep[index]) continue;

            mutable[write] = mutable[index];
            write += 1;
        }

        calls.rows.item_count = write;
    }

    calls.nodes.clear();
    calls.marks.clear();

    assert(calls.nodes.empty());
}

pub fn extra_functions_collect(
    calls: *Calls,
    front: *const Front,
    returns: *const Calls.Returns,
) void {
    assert(is_script(front.language));
    assert(calls.nodes.count() == calls.rows.count());

    for (0..front.node_count()) |index| {
        const node = front.view(@intCast(index)) orelse continue;

        const pushed = switch (node.javascript.kind()) {
            .field_definition, .public_field_definition => extra_field_push(
                calls,
                front,
                returns,
                node,
            ),
            .pair => extra_pair_push(calls, front, returns, node),
            .assignment_expression => extra_assignment_push(calls, front, returns, node),
            else => true,
        };

        if (!pushed) {
            calls.truncated.functions = true;
            return;
        }
    }
}

fn extra_field_push(
    calls: *Calls,
    front: *const Front,
    returns: *const Calls.Returns,
    field: View,
) bool {
    assert(is_script(front.language));
    assert(field.index() < front.node_count());

    const raw_value = field_value_of(front, field) orelse return true;
    const value = unwrap_value_down(raw_value);
    if (value.as_function() == null) return true;
    if (calls_module.bridge_lookup_row_of_node(calls, value.index()) != null) return true;

    const name_token = member_name_token(front, field) orelse return true;
    const span = stripped_name_span(front.source, front.tokens()[name_token]);

    calls_module.bridge_push_function(calls, front, returns, span, value) catch |err|
        switch (err) {
            error.Truncated => return false,
        };

    return true;
}

fn extra_pair_push(
    calls: *Calls,
    front: *const Front,
    returns: *const Calls.Returns,
    pair: View,
) bool {
    assert(is_script(front.language));
    assert(pair.javascript.kind() == .pair);

    const raw_value = pair_value_of(pair) orelse return true;
    const value = unwrap_value_down(raw_value);
    if (value.as_function() == null) return true;
    if (calls_module.bridge_lookup_row_of_node(calls, value.index()) != null) return true;

    const name_token = member_name_token(front, pair) orelse return true;
    const span = stripped_name_span(front.source, front.tokens()[name_token]);

    calls_module.bridge_push_function(calls, front, returns, span, value) catch |err|
        switch (err) {
            error.Truncated => return false,
        };

    return true;
}

fn extra_assignment_push(
    calls: *Calls,
    front: *const Front,
    returns: *const Calls.Returns,
    assign: View,
) bool {
    assert(is_script(front.language));
    assert(assign.javascript.kind() == .assignment_expression);

    var children = assign.children();
    const lhs = children.next() orelse return true;
    const rhs = children.next() orelse return true;
    const value = unwrap_value_down(rhs);
    if (value.as_function() == null) return true;
    if (calls_module.bridge_lookup_row_of_node(calls, value.index()) != null) return true;

    const target = unwrap_value_down(lhs);

    const name_span: Span = if (assigned_member_name_token(target)) |token|
        stripped_name_span(front.source, front.tokens()[token])
    else if (target.javascript.kind() == .identifier_node) blk: {
        if (front.bindings().reference_bound_named(target.span()) == null) return true;
        break :blk target.span();
    } else return true;

    calls_module.bridge_push_function(calls, front, returns, name_span, value) catch |err|
        switch (err) {
            error.Truncated => return false,
        };

    return true;
}

pub fn concretes_index(calls: *Calls, front: *const Front) void {
    assert(is_script(front.language));
    assert(calls.concretes.empty());

    const rows = calls.rows.const_slice();

    for (rows, 0..) |*row, position| {
        const node = front.view(row.node) orelse continue;
        if (!is_concrete_function_kind(node.javascript.kind())) continue;

        const concrete = Concrete.of(front, row, @intCast(position)) orelse continue;

        calls.concretes.push(concrete);
    }

    const names: ConcreteNames = .{ .rows = rows, .source = front.source };

    std.sort.pdq(Concrete, calls.concretes.slice(), names, ConcreteNames.less);
}

fn concrete_row_of(calls: *const Calls, front: *const Front, position: u32) ?u32 {
    assert(is_script(front.language));
    assert(position < calls.rows.count());

    const rows = calls.rows.const_slice();
    if (rows[position].name.length == 0) return null;

    const signature = front.view(rows[position].node) orelse return null;
    if (!is_signature_kind(signature.javascript.kind())) return null;

    const names: ConcreteNames = .{ .rows = rows, .source = front.source };
    const wanted = Concrete.of(front, &rows[position], position) orelse return null;
    const bound: ConcreteBound = .{ .concrete = wanted, .names = names };
    const concretes = calls.concretes.const_slice();
    const first = std.sort.partitionPoint(Concrete, concretes, bound, ConcreteNames.before);

    assert(first <= concretes.len);

    if (first == concretes.len) return null;
    if (names.order(.{ .left = &concretes[first], .right = &wanted }) != .eq) return null;

    return concretes[first].position;
}

pub fn overloads_mark(calls: *Calls, front: *const Front) void {
    assert(is_script(front.language));
    assert(calls.concretes.count() <= calls.rows.count());

    for (calls.rows.slice(), 0..) |*row, position| {
        if (concrete_row_of(calls, front, @intCast(position)) != null) row.overload = true;
    }
}

pub fn values_mark(calls: *Calls, front: *const Front, returns: *const Calls.Returns) void {
    assert(is_script(front.language));
    assert(calls.nodes.count() == calls.rows.count());

    for (calls.rows.slice()) |*row| {
        if (row.value) continue;

        const node = front.view(row.node) orelse continue;
        if (expression_body_has_value(front, node, returns.nothing_words)) {
            row.value = true;
        }
    }
}

pub fn fields_gather(calls: *Calls, front: *const Front) error{Truncated}!void {
    assert(is_script(front.language));
    assert(front.source.len <= std.math.maxInt(u32));

    for (front.nodes_of(.@"struct")) |position| {
        const node = front.view(position) orelse continue;
        const kind = node.javascript.kind();

        if (is_class_kind(kind)) {
            try class_fields_gather(calls, front, node);
        } else if (kind == .interface_declaration) {
            try interface_fields_gather(calls, front, node);
        } else {}
    }
}

fn class_fields_gather(calls: *Calls, front: *const Front, class_node: View) error{Truncated}!void {
    assert(is_script(front.language));
    assert(is_class_kind(class_node.javascript.kind()));

    const body = class_node.javascript.child_first_of(.class_body) orelse return;
    const container_name = class_name_of(front, class_node) orelse
        front.tokens()[class_node.token_start()].span();

    var members = body.children();

    for (0..child_count_max) |_| {
        const inner = members.next() orelse break;
        const member = front.view(inner.node) orelse continue;

        switch (inner.kind()) {
            .field_definition, .public_field_definition => {
                try member_typed_field_push(
                    calls,
                    front,
                    container_name,
                    class_node.index(),
                    member,
                );
            },
            .method_definition => {
                if (constructor_name_matches(front, member)) {
                    try constructor_fields_gather(
                        calls,
                        front,
                        container_name,
                        class_node.index(),
                        member,
                    );
                }
            },
            else => {},
        }
    }
}

fn interface_fields_gather(
    calls: *Calls,
    front: *const Front,
    interface: View,
) error{Truncated}!void {
    assert(is_script(front.language));
    assert(interface.javascript.kind() == .interface_declaration);

    const container_name = interface_name_of(front, interface) orelse return;
    const body = interface.javascript.child_first_of(.interface_body) orelse
        interface.javascript.child_first_of(.object_type) orelse return;

    var members = body.children();

    for (0..child_count_max) |_| {
        const inner = members.next() orelse break;
        if (inner.kind() != .property_signature) continue;

        const member = front.view(inner.node) orelse continue;
        try member_typed_field_push(calls, front, container_name, interface.index(), member);
    }
}

fn annotation_field_shape(front: *const Front, scope: View, annotation: Span) ?Shape {
    assert(is_script(front.language));
    assert(scope.index() < front.node_count());
    assert(annotation.end() <= front.source.len);

    var collected: ReceiverShapes = .{};

    type_shapes_collect(front, .{ .scope = scope, .span = annotation }, &collected);

    if (collected.count == 0) return null;
    if (collected.count == 1) return collected.items[0];

    var raw = span_trim_colon(annotation, front.source);
    if (raw.length == 0) return null;

    if (is_valid_ident_span(raw, front.source)) {
        if (type_parameter_constraint_of(front, scope, raw.text(front.source))) |bound| {
            raw = span_trim(bound.span, front.source);
        }
    }

    if (raw.length == 0) return null;
    return .{ .access = .instance, .spelled = raw };
}

fn member_typed_field_push(
    calls: *Calls,
    front: *const Front,
    container_name: Span,
    container_node: u32,
    member: View,
) error{Truncated}!void {
    assert(is_script(front.language));
    assert(container_name.length > 0);
    assert(container_node < front.node_count());
    assert(member.index() < front.node_count());

    const annotation = member.javascript.child_first_of(.type_annotation) orelse return;
    const name_token = member_name_token(front, member) orelse return;
    const name_span = stripped_name_span(front.source, front.tokens()[name_token]);
    if (name_span.length == 0) return;

    const shape = annotation_field_shape(front, member, annotation.span()) orelse return;

    try calls_module.bridge_push_field(
        calls,
        .{ .first = container_name, .second = name_span },
        container_node,
        &shape,
        false,
    );
}

fn constructor_fields_gather(
    calls: *Calls,
    front: *const Front,
    container_name: Span,
    container_node: u32,
    ctor: View,
) error{Truncated}!void {
    assert(is_script(front.language));
    assert(container_node < front.node_count());
    assert(ctor.javascript.kind() == .method_definition);

    const parameters_node = ctor.javascript.child_first_of(.formal_parameters) orelse return;
    var parameters = parameters_node.children();

    for (0..child_count_max) |_| {
        const inner = parameters.next() orelse break;
        const parameter = front.view(inner.node) orelse continue;
        if (!is_parameter_property(front, parameter)) continue;

        const annotation = parameter.javascript.child_first_of(.type_annotation) orelse continue;
        const name_token = parameter_name_token(parameter) orelse continue;
        const name_span = front.tokens()[name_token].span();
        const shape = annotation_field_shape(front, parameter, annotation.span()) orelse continue;

        try calls_module.bridge_push_field(
            calls,
            .{ .first = container_name, .second = name_span },
            container_node,
            &shape,
            false,
        );
    }
}

pub fn attributes_collect(calls: *Calls, front: *const Front) error{Truncated}!void {
    assert(is_script(front.language));
    assert(front.source.len <= std.math.maxInt(u32));

    for (front.nodes_of(.@"struct")) |position| {
        const node = front.view(position) orelse continue;
        if (!is_class_kind(node.javascript.kind())) continue;

        try class_inferred_fields_gather(calls, front, node);
    }

    for (0..front.node_count()) |index| {
        const node = front.view(@intCast(index)) orelse continue;
        const kind = node.javascript.kind();

        if (kind == .assignment_expression) {
            try member_assignment_field_push(calls, front, node);
        } else if (kind == .object) {
            try object_inferred_fields_gather(calls, front, node);
        } else {}
    }
}

fn class_inferred_fields_gather(
    calls: *Calls,
    front: *const Front,
    class_node: View,
) error{Truncated}!void {
    assert(is_script(front.language));
    assert(is_class_kind(class_node.javascript.kind()));

    const body = class_node.javascript.child_first_of(.class_body) orelse return;
    const container_name = class_name_of(front, class_node) orelse
        front.tokens()[class_node.token_start()].span();

    var members = body.children();

    for (0..child_count_max) |_| {
        const inner = members.next() orelse break;
        const member = front.view(inner.node) orelse continue;

        switch (inner.kind()) {
            .field_definition, .public_field_definition => {
                if (inner.child_first_of(.type_annotation) != null) continue;

                const value = field_value_of(front, member) orelse continue;
                if (unwrap_value_down(value).as_function() != null) continue;

                const name_token = member_name_token(front, member) orelse continue;
                const name_span = stripped_name_span(front.source, front.tokens()[name_token]);
                if (name_span.length == 0) continue;

                const shape = expression_shape_of(calls, front, value) orelse continue;

                try calls_module.bridge_push_field(
                    calls,
                    .{ .first = container_name, .second = name_span },
                    class_node.index(),
                    &shape,
                    true,
                );
            },
            .method_definition => {
                if (constructor_name_matches(front, member)) {
                    try constructor_default_fields_gather(
                        calls,
                        front,
                        container_name,
                        class_node.index(),
                        member,
                    );
                }
            },
            else => {},
        }
    }
}

fn constructor_default_fields_gather(
    calls: *Calls,
    front: *const Front,
    container_name: Span,
    container_node: u32,
    ctor: View,
) error{Truncated}!void {
    assert(is_script(front.language));
    assert(container_node < front.node_count());
    assert(ctor.javascript.kind() == .method_definition);

    const parameters_node = ctor.javascript.child_first_of(.formal_parameters) orelse return;
    var parameters = parameters_node.children();

    for (0..child_count_max) |_| {
        const inner = parameters.next() orelse break;
        const parameter = front.view(inner.node) orelse continue;
        if (!is_parameter_property(front, parameter)) continue;
        if (inner.child_first_of(.type_annotation) != null) continue;
        if (!inner.holds(.equal)) continue;

        const name_token = parameter_name_token(parameter) orelse continue;
        const default_inner = inner.children().last() orelse continue;
        const default_value = front.view(default_inner.node) orelse continue;
        if (unwrap_value_down(default_value).as_function() != null) continue;

        const shape = expression_shape_of(calls, front, default_value) orelse continue;

        try calls_module.bridge_push_field(
            calls,
            .{ .first = container_name, .second = front.tokens()[name_token].span() },
            container_node,
            &shape,
            true,
        );
    }
}

fn object_has_callable_member(front: *const Front, start: View) bool {
    assert(is_script(front.language));
    assert(start.javascript.kind() == .object);

    var work: [8]View = undefined;
    var count: u32 = 1;
    var index: u32 = 0;

    work[0] = start;

    for (0..8) |_| {
        if (index >= count) break;

        const object = work[index];
        index += 1;

        var children = object.children();

        for (0..child_count_max) |_| {
            const child = children.next() orelse break;
            const kind = child.javascript.kind();

            if (kind == .method_definition) return true;
            if (kind != .pair) continue;

            const raw_value = pair_value_of(child) orelse continue;
            const value = unwrap_value_down(raw_value);
            if (value.as_function() != null) return true;
            if (is_class_kind(value.javascript.kind())) return true;

            if (value.javascript.kind() == .object) {
                if (count < work.len) {
                    work[count] = value;
                    count += 1;
                }
            }
        }
    }

    return false;
}

fn object_inferred_fields_gather(
    calls: *Calls,
    front: *const Front,
    object_node: View,
) error{Truncated}!void {
    assert(is_script(front.language));
    assert(object_node.javascript.kind() == .object);

    const container_name = object_name_of(front, object_node) orelse
        front.tokens()[object_node.token_start()].span();

    const annotated = is_annotated_value(object_node);
    var children = object_node.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse break;

        const is_shorthand = switch (child.javascript.kind()) {
            .pair => false,
            .shorthand_property_identifier => true,
            else => continue,
        };

        const raw_value = if (is_shorthand) child else pair_value_of(child) orelse continue;

        const name_span = if (is_shorthand) child.span() else pair: {
            const name_token = member_name_token(front, child) orelse continue;
            break :pair stripped_name_span(front.source, front.tokens()[name_token]);
        };

        if (name_span.length == 0) continue;

        const value = unwrap_value_down(raw_value);

        if (annotated) {
            if (is_shorthand) continue;
            if (value.javascript.kind() == .identifier_node) continue;
        }

        const shape = held_value_shape(front, name_span, value) orelse continue;

        try calls_module.bridge_push_field(
            calls,
            .{ .first = container_name, .second = name_span },
            object_container_of(front, object_node).node,
            &shape,
            true,
        );
    }
}

fn is_annotated_value(value: View) bool {
    assert(value == .javascript);
    assert(value.index() < value.node_count());

    const parent = unwrap_value_up(value).parent() orelse return false;
    if (parent.javascript.kind() != .variable_declarator) return false;
    return parent.javascript.child_first_of(.type_annotation) != null;
}

fn held_value_shape(front: *const Front, name: Span, value: View) ?Shape {
    assert(is_script(front.language));
    assert(name.length > 0);
    assert(value.index() < front.node_count());

    const kind = value.javascript.kind();

    const is_named = switch (kind) {
        .identifier_node, .shorthand_property_identifier => true,
        else => false,
    };

    if (is_named) {
        const held = owner_container_of_identifier(front, value) orelse return null;
        const holder = front.view(held.node) orelse return null;
        const is_class = is_class_kind(holder.javascript.kind());
        const is_container = is_class or is_function_container(holder);
        if (!is_container) return null;
        return shape_of_container(front, held, .static);
    }

    const container: Container = .{ .anonymous = true, .name = name, .node = value.index() };
    if (is_class_kind(kind)) return shape_of_container(front, container, .static);
    if (kind != .object) return null;
    if (!object_has_callable_member(front, value)) return null;
    return shape_of_container(front, container, .instance);
}

fn member_assignment_field_push(
    calls: *Calls,
    front: *const Front,
    assign: View,
) error{Truncated}!void {
    assert(is_script(front.language));
    assert(assign.javascript.kind() == .assignment_expression);

    var children = assign.children();
    const lhs = children.next() orelse return;
    const rhs = children.next() orelse return;
    const target = unwrap_value_down(lhs);
    if (target.javascript.kind() != .member_expression) return;

    const member = target.javascript.as_member() orelse return;
    const object_inner = member.object() orelse return;
    const object = unwrap_value_down(front.view(object_inner.node) orelse return);

    if (unwrap_value_down(rhs).as_function() != null) {
        if (object.javascript.kind() == .member_expression) {
            try member_chain_fields_push(calls, front, object);
        }

        return;
    }

    const property = member.property() orelse return;
    const property_token = property_name_token(&property) orelse return;
    const property_span = front.tokens()[property_token].span();

    if (object.javascript.kind() == .this) {
        return this_member_field_push(calls, front, property_span, &.{
            .object = object,
            .rhs = rhs,
        });
    }

    const shape = held_value_shape(front, property_span, unwrap_assignment_rhs(rhs)) orelse return;
    const owner = owner_container_of_expression(front, object) orelse return;
    const owner_view = front.view(owner.node) orelse return;
    const cname = owner.name orelse front.tokens()[owner_view.token_start()].span();

    try calls_module.bridge_push_field(
        calls,
        .{ .first = cname, .second = property_span },
        owner.node,
        &shape,
        true,
    );
}

fn this_member_field_push(
    calls: *Calls,
    front: *const Front,
    property_span: Span,
    options: *const struct { object: View, rhs: View },
) error{Truncated}!void {
    assert(is_script(front.language));
    assert(options.object.javascript.kind() == .this);
    assert(options.rhs.index() < front.node_count());

    const context = this_context_of(front, options.object) orelse return;
    const owner = front.view(context.container.node) orelse return;
    if (!is_class_kind(owner.javascript.kind())) return;

    const shape = expression_shape_of(calls, front, options.rhs) orelse return;
    const cname = context.container.name orelse front.tokens()[owner.token_start()].span();

    try calls_module.bridge_push_field(
        calls,
        .{ .first = cname, .second = property_span },
        context.container.node,
        &shape,
        true,
    );
}

fn member_chain_fields_push(
    calls: *Calls,
    front: *const Front,
    chain_node: View,
) error{Truncated}!void {
    assert(is_script(front.language));
    assert(chain_node.javascript.kind() == .member_expression);

    var chain: MemberChain = .{ .base = undefined, .properties = undefined, .property_count = 0 };
    const base_view = member_chain_collect(front, chain_node, &chain) orelse return;
    chain.base = base_owner_container_of(front, base_view) orelse return;
    var parent = chain.base;

    for (0..chain.property_count) |step| {
        const property = chain.properties[chain.property_count - 1 - step];

        const child = member_chain_step(
            front,
            &chain,
            parent,
            @intCast(step + 1),
            property,
        ) orelse return;

        if (!field_exists_in(calls, parent.node, &.{
            .name = property.text(front.source),
            .source = front.source,
        })) {
            const parent_view = front.view(parent.node) orelse return;
            const cname = parent.name orelse front.tokens()[parent_view.token_start()].span();
            const shape = shape_of_container(front, child, .instance);

            try calls_module.bridge_push_field(
                calls,
                .{ .first = cname, .second = property },
                parent.node,
                &shape,
                true,
            );
        }

        parent = child;
    }
}

fn field_exists_in(
    calls: *const Calls,
    container_node: u32,
    options: *const struct { name: []const u8, source: []const u8 },
) bool {
    assert(container_node < std.math.maxInt(u32));
    assert(options.name.len > 0);
    assert(options.source.len <= std.math.maxInt(u32));

    const fields = calls.fields.const_slice();
    const member: Members.Member = .{ .language = .javascript, .name = options.name };
    var candidates = calls.members_field.rows_of(.within(member, container_node));

    for (0..fields.len + 1) |_| {
        const position = candidates.next() orelse return false;
        const field = &fields[position];
        if (field.container_node != container_node) continue;

        if (keys_equal(&.{ .left = field.name.text(options.source), .right = options.name })) {
            return true;
        }
    }

    return false;
}

fn binding_targets_of(calls: *const Calls, front: *const Front, binding: u32) BindingTargets {
    assert(is_script(front.language));
    assert(binding < front.bindings().count());

    var targets: BindingTargets = .{};

    if (primary_row_of(calls, binding)) |primary| targets.push(primary);

    var references = front.bindings().references_of(binding);

    for (0..reference_count_max) |_| {
        const reference = references.next() orelse break;
        const named = front.view(reference.node) orelse continue;
        const assign = unwrap_value_up(named).parent() orelse continue;
        const rhs = assigned_function_rhs(front, assign, named.index()) orelse continue;
        const row = calls_module.bridge_lookup_row_of_node(calls, rhs.index()) orelse continue;

        if (std.mem.findScalar(u32, targets.const_slice(), row) != null) continue;
        if (targets.full()) break;

        targets.push(row);
    }

    return targets;
}

pub fn edges_collect(calls: *Calls, front: *const Front) void {
    assert(is_script(front.language));
    assert(calls.nodes.count() == calls.rows.count());

    const bindings = front.bindings();

    for (0..bindings.count()) |position| {
        const binding: u32 = @intCast(position);
        const targets = binding_targets_of(calls, front, binding);
        if (targets.count == 0) continue;

        var references = bindings.references_of(binding);

        for (0..reference_count_max) |_| {
            const reference = references.next() orelse break;
            if (reference.is_store) continue;

            const node = call_for_reference(front, &reference) orelse continue;

            if (hidden_by_with(front, binding, &reference, node)) continue;

            targets_push(calls, node, &targets) catch |err| switch (err) {
                error.Truncated => {
                    calls.truncated.edges = true;
                    return;
                },
            };
        }
    }
}

fn targets_push(
    calls: *Calls,
    node: View,
    targets: *const BindingTargets,
) error{Truncated}!void {
    assert(node == .javascript);
    assert(targets.count > 0);

    for (targets.const_slice()) |target| {
        try calls_module.bridge_push_edge(calls, node, node.span(), target);
    }
}

fn overload_implementation_row_of(calls: *const Calls, front: *const Front, position: u32) ?u32 {
    assert(is_script(front.language));
    assert(position < calls.rows.count());

    const rows = calls.rows.const_slice();
    const signature = front.view(rows[position].node) orelse return null;
    if (signature.javascript.kind() != .function_signature) return null;

    const concrete = concrete_row_of(calls, front, position) orelse return null;
    const node = front.view(rows[concrete].node) orelse return null;

    return if (is_function_declaration_kind(node.javascript.kind())) concrete else null;
}

fn primary_before(binding: u32, primary: Primary) bool {
    assert(binding < std.math.maxInt(u32));
    assert(primary.binding < std.math.maxInt(u32));

    return primary.binding < binding;
}

fn primary_row_of(calls: *const Calls, binding: u32) ?u32 {
    assert(binding < std.math.maxInt(u32));

    const primaries = calls.primaries.const_slice();
    const first = std.sort.partitionPoint(Primary, primaries, binding, primary_before);

    assert(first <= primaries.len);

    if (first < primaries.len) {
        if (primaries[first].binding == binding) return primaries[first].row;
    }

    return calls_module.bridge_lookup_row_of_binding(calls, binding);
}

pub fn primaries_collect(calls: *Calls, front: *const Front) void {
    assert(is_script(front.language));
    assert(calls.primaries.empty());

    const bindings = front.bindings();

    for (0..bindings.count()) |position| {
        const binding: u32 = @intCast(position);
        const held = calls_module.bridge_lookup_row_of_binding(calls, binding);

        const row = if (bindings.at(binding).class == .parameter)
            null
        else if (held) |row|
            if (calls.rows.const_slice()[row].overload)
                overload_implementation_row_of(calls, front, row) orelse row
            else
                row
        else
            assigned_row_of(calls, front, binding);

        if (row == held) continue;

        if (calls.primaries.full()) {
            calls.truncated.functions = true;
            return;
        }

        calls.primaries.push(.{ .binding = binding, .row = row });
    }
}

fn assigned_row_of(calls: *const Calls, front: *const Front, binding: u32) ?u32 {
    assert(is_script(front.language));
    assert(binding < front.bindings().count());

    const function = calls_module.bridge_lookup_function_view(calls, front, binding) orelse
        return null;

    return calls_module.bridge_lookup_row_of_node(calls, function.index());
}

pub fn methods_collect(calls: *Calls, front: *const Front) void {
    assert(is_script(front.language));
    assert(calls.nodes.count() == calls.rows.count());

    for (front.nodes_of(.call)) |position| {
        const node = front.view(position) orelse continue;
        const kind = node.javascript.kind();
        const is_call = kind == .call_expression or kind == .new_expression;
        if (!is_call) continue;

        const call = node.as_call() orelse continue;
        const direct = method_target_emit(
            calls,
            front,
            node,
            call_invoked_of(front, call),
        );

        switch (direct) {
            .truncated => {
                calls.truncated.edges = true;
                return;
            },
            .emitted => continue,
            .none => {},
        }

        const forwarded = method_target_emit(
            calls,
            front,
            node,
            call_forwarded_method_of(front, call),
        );

        if (forwarded == .truncated) {
            calls.truncated.edges = true;
            return;
        }
    }
}

fn method_target_emit(
    calls: *Calls,
    front: *const Front,
    call_node: View,
    maybe_target: ?CallTarget,
) EmitOutcome {
    assert(is_script(front.language));
    assert(call_node.index() < front.node_count());
    if (maybe_target) |held| assert(held.name < front.tokens().len);

    const target = maybe_target orelse return .none;
    const receiver = target.receiver orelse return .none;
    const method_span = stripped_name_span(front.source, front.tokens()[target.name]);
    const method = method_span.text(front.source);
    if (method.len == 0) return .none;
    if (calls.function_of(method) == null) return .none;

    const unwrapped = unwrap_value_down(receiver);

    if (unwrapped.javascript.kind() == .super) {
        return super_method_emit(
            calls,
            front,
            &.{ .call_node = call_node, .super_node = unwrapped },
            method,
        );
    }

    var shapes: ReceiverShapes = .{};

    receiver_shapes_of(calls, front, receiver, &shapes);

    if (shapes.count == 0) return .none;

    return method_shapes_emit(
        calls,
        front,
        &.{
            .call_node = call_node,
            .is_this = unwrapped.javascript.kind() == .this,
            .method = method,
            .shapes = shapes.slice(),
        },
    );
}

fn method_shapes_emit(
    calls: *Calls,
    front: *const Front,
    options: *const MethodShapesEmit,
) EmitOutcome {
    assert(is_script(front.language));
    assert(options.method.len > 0);

    var seen: [targets_max]u32 = undefined;
    var seen_count: u32 = 0;
    var emitted = false;

    for (options.shapes) |shape| {
        if (shape.container == null) continue;

        const lookup: MemberLookup = .{
            .access = shape.access,
            .accessor = .method,
            .container_node = shape.container,
            .held = shape.spelled.text(front.source),
            .name = options.method,
        };

        const primary = method_row_of(calls, front, &lookup);

        if (primary) |row| {
            if (std.mem.findScalar(u32, seen[0..seen_count], row) == null) {
                if (seen_count < targets_max) {
                    seen[seen_count] = row;
                    seen_count += 1;
                }

                calls_module.bridge_push_edge(
                    calls,
                    options.call_node,
                    options.call_node.span(),
                    row,
                ) catch |err| switch (err) {
                    error.Truncated => return .truncated,
                };

                emitted = true;
            }
        }

        if (options.is_this) {
            if (shape.container) |base_node| {
                const sub = subclass_edges_push(
                    calls,
                    front,
                    &.{
                        .accessor = .method,
                        .access = shape.access,
                        .base_node = base_node,
                        .call_node = options.call_node,
                        .call_span = options.call_node.span(),
                        .name = options.method,
                        .skip = primary,
                    },
                );

                if (sub == .truncated) return .truncated;
                if (sub == .emitted) emitted = true;
            }
        }
    }

    return if (emitted) .emitted else .none;
}

fn method_row_of(calls: *const Calls, front: *const Front, lookup: *const MemberLookup) ?u32 {
    assert(is_script(front.language));
    assert(lookup.name.len > 0);

    if (calls_module.bridge_lookup_method(calls, front, lookup)) |row| return row;

    const field = calls_module.bridge_lookup_field(calls, front, lookup) orelse return null;
    if (field.indexed) return null;

    const holder = front.view(field.container orelse return null) orelse return null;
    if (!is_function_container(holder)) return null;

    if (is_function_declaration_kind(holder.javascript.kind())) {
        return calls_module.bridge_lookup_row_of_node(calls, holder.index());
    }

    const declaration = holder.as_declaration() orelse return null;
    const value = declaration.value() orelse return null;
    return calls_module.bridge_lookup_row_of_node(calls, unwrap_value_down(value).index());
}

pub fn method_rows_of(
    calls: *const Calls,
    front: *const Front,
    call_node: View,
    out: *[targets_max]u32,
) []const u32 {
    assert(is_script(front.language));
    assert(call_node.index() < front.node_count());

    const call = call_node.as_call() orelse return out[0..0];
    const target = call_invoked_of(front, call) orelse return out[0..0];
    const receiver = target.receiver orelse return out[0..0];
    const name = stripped_name_span(front.source, front.tokens()[target.name]);
    if (name.length == 0) return out[0..0];

    var shapes: ReceiverShapes = .{};
    var count: u32 = 0;

    receiver_shapes_of(calls, front, receiver, &shapes);

    for (shapes.slice()) |shape| {
        const container = shape.container orelse continue;

        const row = method_row_of(calls, front, &.{
            .access = shape.access,
            .accessor = .method,
            .container_node = container,
            .held = shape.spelled.text(front.source),
            .name = name.text(front.source),
        }) orelse continue;

        if (std.mem.findScalar(u32, out[0..count], row) != null) continue;

        out[count] = row;
        count += 1;
    }

    assert(count <= targets_max);

    return out[0..count];
}

fn super_method_emit(
    calls: *Calls,
    front: *const Front,
    options: *const struct { call_node: View, super_node: View },
    method: []const u8,
) EmitOutcome {
    assert(is_script(front.language));
    assert(options.call_node.index() < front.node_count());
    assert(options.super_node.javascript.kind() == .super);

    const context = this_context_of(front, options.super_node) orelse return .none;
    const ancestors = ancestors_of(front, context.container.node);

    for (ancestors.nodes[0..ancestors.count]) |base_node| {
        const base_view = front.view(base_node) orelse continue;
        const base_name = class_name_of(front, base_view);
        const lookup: MemberLookup = .{
            .access = context.access,
            .accessor = .method,
            .container_node = base_node,
            .held = if (base_name) |span| span.text(front.source) else "",
            .name = method,
        };

        const row = calls_module.bridge_lookup_method_direct(calls, front, &lookup) orelse continue;

        calls_module.bridge_push_edge(
            calls,
            options.call_node,
            options.call_node.span(),
            row,
        ) catch |err|
            switch (err) {
                error.Truncated => return .truncated,
            };

        return .emitted;
    }

    return .none;
}

fn subclass_edges_push(
    calls: *Calls,
    front: *const Front,
    dispatch: *const SubclassDispatch,
) EmitOutcome {
    assert(is_script(front.language));
    assert(dispatch.name.len > 0);

    if (!calls.classes.has_subclass(dispatch.base_node)) return .none;

    const named = calls.rows_named(dispatch.name);

    const classes = calls.classes.descendants_of(.{
        .base = dispatch.base_node,
        .count_max = @intCast(named.len),
    });

    var emitted = false;

    for (classes orelse named) |candidate| {
        const found = if (classes == null)
            override_at(calls, front, dispatch, candidate)
        else
            override_in(calls, front, dispatch, candidate);
        const row = found orelse continue;

        const push = calls_module.bridge_push_edge(
            calls,
            dispatch.call_node,
            dispatch.call_span,
            row,
        );
        push catch |err| switch (err) {
            error.Truncated => return .truncated,
        };

        emitted = true;
    }

    return if (emitted) .emitted else .none;
}

fn override_at(
    calls: *const Calls,
    front: *const Front,
    dispatch: *const SubclassDispatch,
    row: u32,
) ?u32 {
    assert(is_script(front.language));
    assert(row < calls.rows.count());

    const class_node = calls.rows.const_slice()[row].container_node orelse return null;
    if (class_node == dispatch.base_node) return null;

    if (!calls.classes.is_descendant(.{ .ancestor = dispatch.base_node, .child = class_node })) {
        return null;
    }

    const found = override_in(calls, front, dispatch, class_node) orelse return null;
    return if (found == row) found else null;
}

fn override_in(
    calls: *const Calls,
    front: *const Front,
    dispatch: *const SubclassDispatch,
    class_node: u32,
) ?u32 {
    assert(class_node != dispatch.base_node);
    assert(class_node < front.node_count());

    const row = calls_module.bridge_lookup_method_direct(calls, front, &.{
        .access = dispatch.access,
        .accessor = dispatch.accessor,
        .container_node = class_node,
        .held = "",
        .name = dispatch.name,
    }) orelse return null;

    if (row == dispatch.skip) return null;
    return row;
}

pub fn construct_and_accessor_edges_collect(calls: *Calls, front: *const Front) void {
    assert(is_script(front.language));
    assert(calls.nodes.count() == calls.rows.count());

    if (!constructor_edges_collect(calls, front)) {
        calls.truncated.edges = true;
        return;
    }

    if (!has_any_accessor(calls, front)) return;

    if (!accessor_edges_collect(calls, front)) {
        calls.truncated.edges = true;
    }
}

fn constructor_edges_collect(calls: *Calls, front: *const Front) bool {
    assert(is_script(front.language));
    assert(calls.nodes.count() == calls.rows.count());

    if (calls.function_of("constructor") == null) return true;

    for (front.nodes_of(.call)) |position| {
        const node = front.view(position) orelse continue;
        const call = node.as_call() orelse continue;
        const kind = node.javascript.kind();

        if (kind == .new_expression) {
            const container = new_class_target(calls, front, call) orelse continue;
            const held = if (container.name) |span| span.text(front.source) else "";
            const lookup: MemberLookup = .{
                .access = .instance,
                .accessor = .method,
                .container_node = container.node,
                .held = held,
                .name = "constructor",
            };

            const row = calls_module.bridge_lookup_method(calls, front, &lookup) orelse continue;

            calls_module.bridge_push_edge(calls, node, node.span(), row) catch |err| switch (err) {
                error.Truncated => return false,
            };
        } else if (kind == .call_expression) {
            const raw_callee = call.callee() orelse continue;
            const callee = unwrap_value_down(raw_callee);
            if (callee.javascript.kind() != .super) continue;

            if (super_method_emit(
                calls,
                front,
                &.{ .call_node = node, .super_node = callee },
                "constructor",
            ) == .truncated) {
                return false;
            }
        } else {}
    }

    return true;
}

fn new_class_target(calls: *const Calls, front: *const Front, call: Call) ?Container {
    assert(is_script(front.language));
    assert(call.view.javascript.kind() == .new_expression);

    if (new_callee_class(front, call)) |container| return container;

    const raw_callee = call.callee() orelse return null;
    const callee = unwrap_value_down(raw_callee);
    if (callee.javascript.kind() != .member_expression) return null;

    const shape = expression_shape_of(calls, front, callee) orelse return null;
    const cnode = shape.container orelse return null;
    const view = front.view(cnode) orelse return null;
    if (!is_class_kind(view.javascript.kind())) return null;

    const name = class_name_of(front, view);
    return .{ .anonymous = name == null, .name = name, .node = cnode };
}

fn has_any_accessor(calls: *const Calls, front: *const Front) bool {
    assert(is_script(front.language));
    assert(calls.rows.count() <= calls.rows.capacity());

    for (calls.rows.const_slice()) |row| {
        const node = front.view(row.node) orelse continue;
        if (accessor_kind(front, node) != .method) return true;
    }

    return false;
}

fn accessor_edges_collect(calls: *Calls, front: *const Front) bool {
    assert(is_script(front.language));
    assert(calls.nodes.count() == calls.rows.count());

    var shapes: ReceiverShapes = .{};

    for (0..front.node_count()) |index| {
        const node = front.view(@intCast(index)) orelse continue;
        if (!is_member_access(node.javascript.kind())) continue;

        const member = node.javascript.as_member() orelse continue;
        const property_token = assigned_member_name_token(node) orelse continue;
        const property_span = stripped_name_span(front.source, front.tokens()[property_token]);
        const property_name = property_span.text(front.source);
        if (calls.function_of(property_name) == null) continue;

        const use = member_use_of(node);
        if (use == .none) continue;

        const object_inner = member.object() orelse continue;
        const object = front.view(object_inner.node) orelse continue;
        const unwrapped = unwrap_value_down(object);

        receiver_shapes_of(calls, front, object, &shapes);

        if (shapes.count == 0) continue;

        const is_read = use == .read or use == .read_write;
        const is_write = use == .write or use == .read_write;

        if (is_read) {
            if (!accessor_shapes_emit(calls, front, &.{
                .kind = .getter,
                .member_node = node,
                .name = property_name,
                .object_unwrapped = unwrapped,
                .shapes = shapes.slice(),
            })) return false;
        }

        if (is_write) {
            if (!accessor_shapes_emit(calls, front, &.{
                .kind = .setter,
                .member_node = node,
                .name = property_name,
                .object_unwrapped = unwrapped,
                .shapes = shapes.slice(),
            })) return false;
        }
    }

    return true;
}

fn accessor_shapes_emit(
    calls: *Calls,
    front: *const Front,
    options: *const AccessorEmit,
) bool {
    assert(is_script(front.language));
    assert(options.kind == .getter or options.kind == .setter);

    var seen: [targets_max]u32 = undefined;
    var seen_count: u32 = 0;

    for (options.shapes) |shape| {
        if (shape.container == null) continue;

        const lookup: MemberLookup = .{
            .access = shape.access,
            .accessor = options.kind,
            .container_node = shape.container,
            .held = shape.spelled.text(front.source),
            .name = options.name,
        };

        const primary = calls_module.bridge_lookup_method(calls, front, &lookup);

        if (primary) |row| {
            if (std.mem.findScalar(u32, seen[0..seen_count], row) == null) {
                if (seen_count < targets_max) {
                    seen[seen_count] = row;
                    seen_count += 1;
                }

                const push = calls_module.bridge_push_edge(
                    calls,
                    options.member_node,
                    options.member_node.span(),
                    row,
                );
                push catch |err| switch (err) {
                    error.Truncated => return false,
                };
            }
        }

        if (options.object_unwrapped.javascript.kind() == .this) {
            if (shape.container) |base_node| {
                const sub = subclass_edges_push(
                    calls,
                    front,
                    &.{
                        .access = shape.access,
                        .accessor = options.kind,
                        .base_node = base_node,
                        .call_node = options.member_node,
                        .call_span = options.member_node.span(),
                        .name = options.name,
                        .skip = primary,
                    },
                );

                if (sub == .truncated) return false;
            }
        }
    }

    return true;
}

pub fn receiver_shapes_of(
    calls: *const Calls,
    front: *const Front,
    receiver: View,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(receiver.index() < front.node_count());

    expression_shapes_of(calls, front, receiver, out);

    var kept: u32 = 0;

    for (out.slice()) |shape| {
        if (shape.coroutine) continue;
        if (holds_slots(front, shape)) continue;

        out.items[kept] = shape;
        kept += 1;
    }

    assert(kept <= out.count);

    out.count = kept;
}

pub fn receiver_shape_of(calls: *const Calls, front: *const Front, receiver: View) ?Shape {
    assert(is_script(front.language));
    assert(receiver.index() < front.node_count());

    const shape = expression_shape_of(calls, front, receiver) orelse return null;
    if (shape.coroutine) return null;
    if (holds_slots(front, shape)) return null;
    return shape;
}

pub fn expression_shape_of(calls: *const Calls, front: *const Front, expression: View) ?Shape {
    assert(is_script(front.language));
    assert(expression.index() < front.node_count());

    const resolved = &calls.spines.sole;

    expression_shapes_of(calls, front, expression, resolved);

    if (resolved.count == 1) return resolved.items[0];
    return null;
}

fn expression_shapes_of(
    calls: *const Calls,
    front: *const Front,
    expression: View,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(expression.index() < front.node_count());

    var cursor: SpineCursor = .begin(calls, expression, out);
    defer cursor.end();

    switch (spine_base_of(calls, front, &cursor)) {
        .branch => |branch| {
            branch_shapes_of(calls, front, branch, out);
            spine_replay(calls, front, &cursor, .{ .branched = true });
        },
        .remembered => |entry| {
            spine_replay(calls, front, &cursor, .{ .branched = entry.branched });
        },
        .resolved => spine_replay(calls, front, &cursor, .{ .branched = false }),
    }
}

fn branch_shapes_of(
    calls: *const Calls,
    front: *const Front,
    branch: View,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(branch.index() < front.node_count());
    assert(out.count == 0);

    const arm = &calls.spines.arm;
    var work: [branch_work_max]View = undefined;
    var count: u32 = 1;
    var index: u32 = 0;

    work[0] = branch;

    for (0..branch_work_max) |_| {
        if (index >= count) break;

        const item = unwrap_value_down(work[index]);
        index += 1;

        if (is_diverging_or_null(front, item)) continue;

        if (branch_pair_of(item)) |pair| {
            if (count + 2 <= branch_work_max) {
                work[count] = pair.first;
                work[count + 1] = pair.second;
                count += 2;
            }

            continue;
        }

        arm_shapes_of(calls, front, item, arm);

        if (arm.count == 0) {
            out.clear();
            return;
        }

        for (arm.slice()) |shape| {
            if (!shape.coroutine) out.push(shape, front.source);
        }
    }
}

fn arm_shapes_of(
    calls: *const Calls,
    front: *const Front,
    arm: View,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(arm.index() < front.node_count());

    var cursor: SpineCursor = .begin(calls, arm, out);
    defer cursor.end();

    const is_branched = switch (spine_base_of(calls, front, &cursor)) {
        .branch => true,
        .remembered => |entry| entry.branched,
        .resolved => false,
    };

    if (is_branched) {
        out.clear();
        return;
    }

    spine_replay(calls, front, &cursor, .{ .branched = false });
}

fn spine_base_of(calls: *const Calls, front: *const Front, cursor: *SpineCursor) SpineBase {
    assert(is_script(front.language));
    assert(cursor.steps().len == 0);

    const shapes = cursor.shapes;

    assert(shapes.count == 0);

    for (0..frame_depth_max) |_| {
        if (calls.spines.entry_of(cursor.current.index())) |entry| {
            if (cursor.hops + entry.hops > inference_depth_max) return .resolved;

            cursor.hops += entry.hops;
            shapes.fill(calls.spines.shapes_of(&entry));

            return .{ .remembered = entry };
        }

        if (instanceof_narrowing(calls, front, cursor.current)) |narrowed| {
            shapes.push(Shape.from_js_type(narrowed), front.source);
            return .resolved;
        }

        switch (spine_step(calls, front, cursor)) {
            .advance => {},
            .branch => |branch| return .{ .branch = branch },
            .done => |shape| {
                shapes.push(shape, front.source);
                return .resolved;
            },
            .done_shapes => return .resolved,
            .none => {
                assert(shapes.count == 0);
                return .resolved;
            },
        }
    }

    cursor.truncated = true;

    return .resolved;
}

fn spine_step(calls: *const Calls, front: *const Front, cursor: *SpineCursor) SpineAction {
    assert(is_script(front.language));
    assert(cursor.hops <= inference_depth_max);

    const node = cursor.current;
    if (branch_pair_of(node) != null) return .{ .branch = node };

    if (exports_container_of(front, node)) |container| {
        return .{ .done = shape_of_container(front, container, .instance) };
    }

    switch (node.javascript.kind()) {
        .instantiation_expression, .non_null_expression, .parenthesized_expression => {
            cursor.current = node.child_first() orelse return .none;
            return .advance;
        },
        .await_expression => {
            if (!cursor.push_node(node, &.awaited)) return .none;

            cursor.current = node.child_first() orelse return .none;
            return .advance;
        },
        .as_expression, .satisfies_expression, .type_assertion => {
            if (asserted_constant(front, node)) |value| {
                cursor.current = value;
                return .advance;
            }

            type_assertion_collect(front, node, cursor.shapes);

            return if (cursor.shapes.count > 0) .done_shapes else .none;
        },
        .assignment_expression => {
            var children = node.children();
            _ = children.next() orelse return .none;

            cursor.current = children.next() orelse return .none;
            return .advance;
        },
        .array => return spine_array_step(node, cursor),
        .member_expression, .subscript_expression, .call_expression => {
            return spine_postfix_step(calls, front, cursor);
        },
        .identifier_node => return spine_ident_step(front, cursor),
        .new_expression => {
            if (held_class_shape(calls, front, node)) |shape| return .{ .done = shape };

            const shape = shape_of_new(front, node) orelse return .none;
            return .{ .done = shape };
        },
        else => return spine_leaf_step(front, node, cursor.shapes),
    }
}

fn held_class_shape(calls: *const Calls, front: *const Front, node: View) ?Shape {
    assert(is_script(front.language));
    assert(node.javascript.kind() == .new_expression);

    const call = node.as_call() orelse return null;
    const callee = unwrap_value_down(call.callee() orelse return null);
    if (callee.javascript.kind() != .member_expression) return null;

    var chain: MemberChain = .{ .base = undefined, .properties = undefined, .property_count = 0 };
    const base_view = member_chain_collect(front, callee, &chain) orelse return null;
    chain.base = base_owner_container_of(front, base_view) orelse return null;

    var held = shape_of_container(front, chain.base, .instance);

    for (0..chain.property_count) |step| {
        const property = chain.properties[chain.property_count - 1 - step];

        held = calls_module.bridge_lookup_field(calls, front, &.{
            .container_node = held.container orelse return null,
            .held = held.spelled.text(front.source),
            .name = property.text(front.source),
        }) orelse return null;
    }

    const holder = front.view(held.container orelse return null) orelse return null;
    if (held.access != .static) return null;
    if (!is_class_kind(holder.javascript.kind())) return null;

    held.access = .instance;

    return held;
}

fn spine_array_step(node: View, cursor: *SpineCursor) SpineAction {
    assert(node == .javascript);
    assert(node.javascript.kind() == .array);

    const first = array_first_element(node) orelse return .none;

    if (first.javascript.kind() != .spread_element) {
        if (cursor.index_pop()) |slot| {
            cursor.current = array_element_at(node, slot) orelse return .none;
            return .advance;
        }
    }

    if (first.javascript.kind() == .spread_element) {
        const inner = first.child_first() orelse return .none;
        if (!cursor.push(&.spread_array)) return .none;

        cursor.current = inner;
        return .advance;
    }

    if (!cursor.push(&.wrap_array)) return .none;

    cursor.current = first;
    return .advance;
}

fn array_element_at(array: View, slot: u32) ?View {
    assert(array.javascript.kind() == .array);
    assert(slot <= child_count_max);

    if (slot >= array_slot_count_max) return null;

    var separators = array.javascript.positions();
    var opening = array.token_start();

    for (0..slot) |_| opening = separator_next(array, &separators) orelse return null;

    const closing = separator_next(array, &separators) orelse array.token_end() - 1;
    var elements = array.children();

    for (0..slot + 1) |_| {
        const element = elements.next() orelse return null;
        if (element.javascript.kind() == .spread_element) return null;

        const start = element.token_start();
        if (start > closing) return null;
        if (start > opening) return element;
    }

    return null;
}

fn separator_next(array: View, positions: *js_ast.Positions) ?u32 {
    assert(array.javascript.kind() == .array);
    assert(positions.limit <= array.javascript.raw.len);

    for (0..child_count_max) |_| {
        const position = positions.next() orelse return null;
        if (array.javascript.raw[position] == .comma) return position;
    }

    return null;
}

fn index_of_key(name: []const u8) ?u32 {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    const has_leading_zero = name.len > 1 and name[0] == '0';
    if (has_leading_zero) return null;

    for (name) |byte| {
        if (!std.ascii.isDigit(byte)) return null;
    }

    const slot = std.fmt.parseInt(u32, name, 10) catch |err| switch (err) {
        error.InvalidCharacter, error.Overflow => return null,
    };

    return if (slot < child_count_max) slot else null;
}

fn asserted_constant(front: *const Front, held: View) ?View {
    assert(is_script(front.language));
    assert(held.index() < front.node_count());

    if (held.javascript.kind() != .as_expression) return null;

    var children = held.children();
    const value = children.next() orelse return null;
    const target = children.next() orelse return value;
    return if (std.mem.eql(u8, target.text(front.source), "const")) value else null;
}

fn type_assertion_collect(front: *const Front, held: View, out: *ReceiverShapes) void {
    assert(is_script(front.language));
    assert(held.index() < front.node_count());

    const kind = held.javascript.kind();
    const is_infix = kind == .as_expression or kind == .satisfies_expression;

    if (is_infix) {
        var children = held.children();
        _ = children.next() orelse return;

        const target = children.next() orelse return;
        type_shapes_collect(front, .{ .scope = held, .span = target.span() }, out);
        return;
    }

    if (kind != .type_assertion) return;

    const type_arguments = held.child_first() orelse return;
    const span = type_arguments.span();
    const text = span.text(front.source);
    if (text.len < 3) return;
    if (text[0] != '<') return;
    if (text[text.len - 1] != '>') return;

    const inner: Span = .between(.{ .start = span.offset + 1, .stop = span.end() - 1 });
    type_shapes_collect(front, .{ .scope = held, .span = inner }, out);
}

fn spine_leaf_step(front: *const Front, node: View, out: *ReceiverShapes) SpineAction {
    assert(is_script(front.language));
    assert(node.index() < front.node_count());

    switch (node.javascript.kind()) {
        .this => {
            if (this_parameter_type_origin(front, node)) |origin| {
                type_shapes_collect(front, origin, out);

                if (out.count > 0) return .done_shapes;
            }

            const context = this_context_of(front, node) orelse return .none;
            return .{ .done = shape_of_container(front, context.container, context.access) };
        },
        .super => {
            const context = this_context_of(front, node) orelse return .none;
            const ancestors = ancestors_of(front, context.container.node);
            if (ancestors.count == 0) return .none;

            const shape = shape_of_class_node(front, ancestors.nodes[0], context.access) orelse
                return .none;
            return .{ .done = shape };
        },
        .object => {
            const container = object_container_of(front, node);
            return .{ .done = shape_of_container(front, container, .instance) };
        },
        .abstract_class_declaration, .class, .class_declaration => {
            const name = class_name_of(front, node);
            const container: Container = .{
                .anonymous = name == null,
                .name = name,
                .node = node.index(),
            };
            return .{ .done = shape_of_container(front, container, .static) };
        },
        else => return .none,
    }
}

fn spine_postfix_step(
    calls: *const Calls,
    front: *const Front,
    cursor: *SpineCursor,
) SpineAction {
    assert(is_script(front.language));
    assert(cursor.hops <= inference_depth_max);

    const node = cursor.current;

    if (node.javascript.kind() == .member_expression) {
        const member = node.javascript.as_member() orelse return .none;
        const property = member.property() orelse return .none;
        const token = property_name_token(&property) orelse return .none;
        const object = member.object() orelse return .none;
        const name = front.tokens()[token].text(front.source);
        if (!cursor.push_node(node, &.{ .member = name })) return .none;

        cursor.current = front.view(object.node) orelse return .none;
        return .advance;
    }

    if (node.javascript.kind() == .subscript_expression) {
        const object = node.child_first() orelse return .none;
        if (!cursor.push_node(node, &subscript_step(front, node))) return .none;

        cursor.current = object;
        return .advance;
    }

    return spine_call_step(calls, front, node, cursor);
}

fn subscript_step(front: *const Front, subscript: View) SpineStep {
    assert(is_script(front.language));
    assert(subscript.javascript.kind() == .subscript_expression);

    const token = subscript_literal_token(subscript) orelse return .subscript;
    const name = stripped_name_span(front.source, front.tokens()[token]).text(front.source);
    return if (name.len == 0) .subscript else .{ .key = name };
}

fn spine_call_step(
    calls: *const Calls,
    front: *const Front,
    node: View,
    cursor: *SpineCursor,
) SpineAction {
    assert(is_script(front.language));
    assert(node.javascript.kind() == .call_expression);

    const call = node.as_call() orelse return .none;

    if (call_invoked_of(front, call)) |invoked| {
        const name_span = stripped_name_span(front.source, front.tokens()[invoked.name]);
        const name = name_span.text(front.source);
        if (name.len == 0) return .none;

        const receiver = invoked.receiver orelse return .none;

        if (is_array_from_target(front, receiver, name)) {
            const arguments = node.javascript.child_first_of(.arguments) orelse return .none;
            const argument_first = arguments.child_first() orelse return .none;
            if (!cursor.push_node(node, &.spread_array)) return .none;

            cursor.current = front.view(argument_first.node) orelse return .none;
            return .advance;
        }

        if (!cursor.push_node(node, &.{ .call = name })) return .none;

        cursor.current = receiver;
        return .advance;
    }

    const raw_callee = call.callee() orelse return .none;
    const callee = unwrap_value_down(raw_callee);
    if (callee.javascript.kind() != .identifier_node) return .none;

    const bindings = front.bindings();
    const reference_index = bindings.reference_bound_named(callee.span()) orelse return .none;
    const reference = bindings.reference_at(reference_index);
    if (reference.resolution != .bound) return .none;

    const row = primary_row_of(calls, reference.resolution.bound) orelse return .none;

    result_shapes_of(calls, front, row, cursor.shapes);

    return if (cursor.shapes.count > 0) .done_shapes else .none;
}

fn spine_ident_step(front: *const Front, cursor: *SpineCursor) SpineAction {
    assert(is_script(front.language));
    assert(cursor.current.javascript.kind() == .identifier_node);

    const bound = calls_module.bridge_lookup_declaring_view(front, cursor.current.span()) orelse
        return .none;
    const declaring = bound.declaring;
    const kind = declaring.javascript.kind();

    if (is_class_kind(kind)) {
        const shape = shape_of_class_node(front, declaring.index(), .static) orelse return .none;
        return .{ .done = shape };
    }

    if (is_namespace_kind(kind)) {
        const container = namespaces.container_named_by(front, declaring, bound.name);
        return .{ .done = shape_of_container(front, container, .any) };
    }

    if (is_pattern_kind(kind)) return spine_pattern_step(front, declaring, bound.name, cursor);

    if (declaring_type_origin(front, declaring, bound.name)) |origin| {
        type_shapes_collect(front, origin, cursor.shapes);

        if (cursor.shapes.count > 0) return .done_shapes;
    }

    if (walked_input_of(front, declaring, bound.name) orelse
        callback_input_of(front, declaring, bound.name)) |walked|
    {
        if (cursor.hops >= inference_depth_max) return .none;
        if (!cursor.push(&.{ .for_of = walked.part })) return .none;

        cursor.hops += 1;
        cursor.current = walked.iterable;
        return .advance;
    }

    return spine_ident_fallback(front, declaring, bound.name, cursor);
}

fn spine_pattern_step(
    front: *const Front,
    declaring: View,
    name: Span,
    cursor: *SpineCursor,
) SpineAction {
    assert(is_script(front.language));
    assert(is_pattern_kind(declaring.javascript.kind()));
    assert(name.end() <= front.source.len);

    var current = declaring;

    for (0..frame_depth_max) |_| {
        if (!is_pattern_kind(current.javascript.kind())) {
            return pattern_source_step(front, current, name, cursor);
        }

        const parent = current.parent() orelse return .none;

        switch (current.javascript.kind()) {
            .array_pattern => {
                const slot = array_pattern_slot(front, current, name.offset) orelse return .none;
                if (!cursor.push(&.{ .index = slot })) return .none;
            },
            .assignment_pattern, .object_assignment_pattern => {
                const target = current.child_first() orelse return .none;
                if (!target.span().contains(name.offset)) return .none;
            },
            .object_pattern => {
                const key = object_pattern_key(front, current, name) orelse return .none;
                if (!cursor.push(&.{ .member = key })) return .none;
            },
            .pair_pattern => {},
            else => return .none,
        }

        current = parent;
    }

    return .none;
}

fn object_pattern_key(front: *const Front, pattern: View, name: Span) ?[]const u8 {
    assert(is_script(front.language));
    assert(pattern.javascript.kind() == .object_pattern);
    assert(name.end() <= front.source.len);

    var members = pattern.children();

    for (0..child_count_max) |_| {
        const member = members.next() orelse return null;
        if (!member.span().contains(name.offset)) continue;

        switch (member.javascript.kind()) {
            .object_assignment_pattern, .shorthand_property_identifier_pattern => {
                return name.text(front.source);
            },
            .pair_pattern => {
                const token = member_name_token(front, member) orelse return null;
                const key = stripped_name_span(front.source, front.tokens()[token]);
                return if (key.length == 0) null else key.text(front.source);
            },
            else => return null,
        }
    }

    return null;
}

fn pattern_source_step(
    front: *const Front,
    source: View,
    name: Span,
    cursor: *SpineCursor,
) SpineAction {
    assert(is_script(front.language));
    assert(!is_pattern_kind(source.javascript.kind()));
    assert(name.end() <= front.source.len);

    if (declaring_type_origin(front, source, name)) |origin| {
        type_shapes_collect(front, origin, cursor.shapes);

        return if (cursor.shapes.count > 0) .done_shapes else .none;
    }

    if (cursor.hops >= inference_depth_max) return .none;

    if (walked_input_of(front, source, name) orelse
        callback_input_of(front, source, name)) |walked|
    {
        if (!cursor.push(&.{ .for_of = walked.part })) return .none;

        cursor.hops += 1;
        cursor.current = walked.iterable;
        return .advance;
    }

    if (source.javascript.kind() != .variable_declarator) return .none;

    var children = source.children();
    _ = children.next() orelse return .none;

    cursor.hops += 1;
    cursor.current = children.next() orelse return .none;
    return .advance;
}

fn spine_ident_fallback(
    front: *const Front,
    declaring: View,
    name: Span,
    cursor: *SpineCursor,
) SpineAction {
    assert(is_script(front.language));
    assert(declaring.index() < front.node_count());

    const kind = declaring.javascript.kind();

    if (is_function_declaration_kind(kind)) {
        const container: Container = .{
            .anonymous = true,
            .name = name,
            .node = declaring.index(),
        };
        return .{ .done = shape_of_container(front, container, .static) };
    }

    const is_import = kind == .import_specifier or
        kind == .import_clause or
        kind == .namespace_import;

    if (is_import) {
        const container: Container = .{
            .anonymous = true,
            .name = name,
            .node = declaring.index(),
        };
        return .{ .done = shape_of_container(front, container, .instance) };
    }

    if (kind == .variable_declarator) {
        if (declaring.as_declaration()) |declaration| {
            if (declaration.value()) |value| {
                if (unwrap_value_down(value).as_function() != null) {
                    const container: Container = .{
                        .anonymous = true,
                        .name = name,
                        .node = declaring.index(),
                    };
                    return .{ .done = shape_of_container(front, container, .static) };
                }

                if (cursor.hops >= inference_depth_max) return .none;

                cursor.hops += 1;
                cursor.current = value;
                return .advance;
            }
        }

        const container: Container = .{
            .anonymous = false,
            .name = name,
            .node = declaring.index(),
        };
        return .{ .done = shape_of_container(front, container, .instance) };
    }

    return .none;
}

fn spine_replay(
    calls: *const Calls,
    front: *const Front,
    cursor: *const SpineCursor,
    base: struct { branched: bool },
) void {
    assert(is_script(front.language));
    assert(cursor.shapes.count <= targets_max);

    const next = &calls.spines.next;
    const shapes = cursor.shapes;
    const steps = cursor.steps();

    for (0..steps.len) |ordinal| {
        const step = steps[steps.len - 1 - ordinal];

        assert(next.count == 0);

        for (shapes.slice()) |shape| {
            apply_step_shapes(calls, front, shape, &step.action, next);
        }

        shapes.fill(next.slice());
        next.clear();

        if (cursor.truncated) continue;

        calls.spines.remember(step.node orelse continue, &.{
            .branched = base.branched,
            .hops = cursor.hops,
            .shapes = shapes.slice(),
        });
    }
}

fn apply_step_shapes(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    step: *const SpineStep,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(shape.spelled.end() <= front.source.len);
    if (step.* == .call) assert(step.call.len > 0);
    if (step.* == .key) assert(step.key.len > 0);
    if (step.* == .member) assert(step.member.len > 0);

    const pending = shape.coroutine and step.* != .awaited;
    if (pending) return;

    switch (step.*) {
        .awaited => {
            var settled = shape;
            settled.coroutine = false;

            out.push(settled, front.source);
        },
        .wrap_array => out.push(
            .{
                .access = .instance,
                .anonymous = shape.anonymous,
                .container = shape.container,
                .element = shape.spelled,
                .index_depth = shape.index_depth +| 1,
                .indexed = true,
                .spelled = shape.spelled,
            },
            front.source,
        ),
        .spread_array => {
            if (shape.indexed) {
                var spread = shape;
                spread.access = .instance;
                if (spread.key != null) spread.form = .entries;

                out.push(spread, front.source);
                return;
            }

            if (shape.container) |cnode| {
                iterable_shapes_of_container(front, cnode, out);
            }
        },
        .index => |slot| apply_index_shapes(front, shape, slot, out),
        .key => |name| {
            if (index_of_key(name)) |slot| {
                if (holds_slots(front, shape)) {
                    apply_index_shapes(front, shape, slot, out);
                    return;
                }
            }

            if (shape.indexed) {
                apply_subscript_shapes(front, shape, out);
            } else {
                apply_member_shapes(calls, front, shape, name, out);
            }
        },
        .subscript => apply_subscript_shapes(front, shape, out),
        .for_of => |part| apply_for_of_shapes(front, shape, part, out),
        .member => |name| apply_member_shapes(calls, front, shape, name, out),
        .call => |name| apply_call_shapes(calls, front, shape, name, out),
    }
}

fn holds_slots(front: *const Front, shape: Shape) bool {
    assert(is_script(front.language));
    assert(shape.spelled.end() <= front.source.len);

    if (shape.form == .entry) return true;
    if (shape.indexed) return false;
    if (shape.container != null) return false;
    if (shape.spelled.length < 2) return false;
    if (front.source[shape.spelled.offset] != '[') return false;
    return front.source[shape.spelled.end() - 1] == ']';
}

fn apply_index_shapes(
    front: *const Front,
    shape: Shape,
    slot: u32,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(slot <= child_count_max);
    assert(shape.spelled.end() <= front.source.len);

    if (shape.form == .entry) {
        const part = switch (slot) {
            0 => shape.key,
            1 => shape.element,
            else => null,
        };

        type_shapes_collect(front, .{ .scope = null, .span = part orelse return }, out);
        return;
    }

    if (!holds_slots(front, shape)) {
        if (shape.key == null) apply_subscript_shapes(front, shape, out);
        return;
    }

    const inner: Span = .between(.{
        .start = shape.spelled.offset + 1,
        .stop = shape.spelled.end() - 1,
    });
    const members = split_top_level(inner, ',', front.source) orelse return;
    if (slot >= members.count) return;

    const member = tuple_member_type(front, members.items[slot]) orelse return;
    type_shapes_collect(front, .{ .scope = null, .span = member }, out);
}

fn tuple_member_type(front: *const Front, member: Span) ?Span {
    assert(is_script(front.language));
    assert(member.end() <= front.source.len);

    const text = member.text(front.source);
    if (std.mem.startsWith(u8, text, "...")) return null;

    const colon = std.mem.findScalar(u8, text, ':') orelse {
        if (std.mem.endsWith(u8, text, "?")) {
            return .{ .offset = member.offset, .length = member.length - 1 };
        }

        return member;
    };

    const label = std.mem.trimEnd(u8, text[0..colon], " \t\r\n?");
    if (label.len == 0) return null;

    const is_label = is_valid_ident_span(
        .{ .offset = member.offset, .length = @intCast(label.len) },
        front.source,
    );

    if (!is_label) return member;

    const type_start = member.offset + @as(u32, @intCast(colon)) + 1;
    return .between(.{ .start = type_start, .stop = member.end() });
}

fn entry_shape_of(shape: Shape) Shape {
    assert(shape.key != null);
    assert(shape.spelled.length > 0);

    return .{
        .access = .instance,
        .element = shape.element,
        .form = .entry,
        .key = shape.key,
        .spelled = shape.spelled,
    };
}

fn apply_subscript_shapes(front: *const Front, shape: Shape, out: *ReceiverShapes) void {
    assert(is_script(front.language));
    assert(shape.spelled.end() <= front.source.len);

    if (shape.form == .entries) {
        out.push(entry_shape_of(shape), front.source);
        return;
    }

    const peel_anon = shape.anonymous and shape.index_depth == 1;

    if (peel_anon) {
        out.push(
            .{
                .access = .instance,
                .anonymous = true,
                .container = shape.container,
                .spelled = shape.spelled,
            },
            front.source,
        );
        return;
    }

    if (shape.element) |element| {
        type_shapes_collect(front, .{ .scope = null, .span = element }, out);
        return;
    }

    if (shape.index_depth > 0) out.push(shape.unindexed(), front.source);
}

fn apply_for_of_shapes(
    front: *const Front,
    shape: Shape,
    part: ForOfInput.Part,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(shape.spelled.end() <= front.source.len);

    if (!shape.indexed) {
        const cnode = shape.container orelse return;
        var iterator_shapes: ReceiverShapes = .{};

        iterable_shapes_of_container(front, cnode, &iterator_shapes);

        for (iterator_shapes.slice()) |iterator_shape| {
            const target: ?Span = switch (part) {
                .key => iterator_shape.key,
                .element, .entry => iterator_shape.element,
            };
            const span = target orelse continue;

            type_shapes_collect(front, .{ .scope = null, .span = span }, out);
        }

        return;
    }

    const is_entry = switch (part) {
        .element => shape.form == .entries,
        .entry => shape.key != null,
        .key => false,
    };

    if (is_entry) {
        out.push(entry_shape_of(shape), front.source);
        return;
    }

    const peel_anon = part != .key and shape.anonymous and shape.index_depth == 1;

    if (peel_anon) {
        out.push(
            .{
                .access = .instance,
                .anonymous = true,
                .container = shape.container,
                .spelled = shape.spelled,
            },
            front.source,
        );
        return;
    }

    const target: ?Span = switch (part) {
        .key => shape.key,
        .element, .entry => shape.element,
    };
    const span = target orelse return;
    type_shapes_collect(front, .{ .scope = null, .span = span }, out);
}

fn apply_member_shapes(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    name: []const u8,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(shape.spelled.end() <= front.source.len);
    assert(name.len > 0);

    const is_prototype = shape.access == .static and std.mem.eql(u8, name, "prototype");

    if (is_prototype) {
        var next = shape;
        next.access = .instance;
        out.push(next, front.source);
        return;
    }

    const owner_node = shape.container orelse return;
    const field_lookup: MemberLookup = .{
        .container_node = owner_node,
        .held = shape.spelled.text(front.source),
        .name = name,
    };

    if (calls_module.bridge_lookup_field(calls, front, &field_lookup)) |found| {
        field_shapes_push(front, found, out);
        return;
    }

    const getter_lookup: MemberLookup = .{
        .access = shape.access,
        .accessor = .getter,
        .container_node = owner_node,
        .held = shape.spelled.text(front.source),
        .name = name,
    };

    if (calls_module.bridge_lookup_method(calls, front, &getter_lookup)) |row| {
        result_shapes_of(calls, front, row, out);
        return;
    }

    const nested = namespaces.nested_member_container(front, owner_node, name) orelse return;
    const nested_view = front.view(nested.node) orelse return;
    const access: MemberAccess = if (is_class_kind(nested_view.javascript.kind()))
        .static
    else
        .any;

    out.push(shape_of_container(front, nested, access), front.source);
}

fn field_shapes_push(front: *const Front, field: Shape, out: *ReceiverShapes) void {
    assert(is_script(front.language));
    assert(field.spelled.end() <= front.source.len);

    const is_plain_type = field.container == null and !field.indexed;

    if (!is_plain_type) {
        var held = field;
        if (held.access != .static) held.access = .instance;

        out.push(held, front.source);
        return;
    }

    const start = out.count;

    type_shapes_collect(front, .{ .scope = null, .span = field.spelled }, out);

    for (out.items[start..out.count]) |*collected| {
        collected.coroutine = collected.coroutine or field.coroutine;
    }
}

fn apply_call_shapes(
    calls: *const Calls,
    front: *const Front,
    shape: Shape,
    name: []const u8,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(shape.spelled.end() <= front.source.len);
    assert(name.len > 0);

    if (shape.indexed) {
        if (collection_call_shapes(front, shape, name, out)) return;
    }

    const owner_node = shape.container orelse return;
    const lookup: MemberLookup = .{
        .access = shape.access,
        .accessor = .method,
        .container_node = owner_node,
        .held = shape.spelled.text(front.source),
        .name = name,
    };

    const row = calls_module.bridge_lookup_method(calls, front, &lookup) orelse return;
    result_shapes_of(calls, front, row, out);
}

fn collection_call_shapes(
    front: *const Front,
    shape: Shape,
    name: []const u8,
    out: *ReceiverShapes,
) bool {
    assert(is_script(front.language));
    assert(shape.spelled.end() <= front.source.len);
    assert(name.len > 0);

    const item = shape.element orelse return false;

    if (scan.word_in(&.{ "at", "find", "get", "pop", "shift" }, name)) {
        collection_item_shapes(front, shape, item, out);
        return true;
    }

    var listed: Shape = .{
        .access = .instance,
        .element = item,
        .index_depth = 1,
        .indexed = true,
        .spelled = shape.spelled,
    };

    if (std.mem.eql(u8, name, "values")) {
        out.push(listed, front.source);
        return true;
    }

    if (std.mem.eql(u8, name, "entries")) {
        listed.form = .entries;
        listed.key = shape.key;
        out.push(listed, front.source);
        return true;
    }

    if (scan.word_in(
        &.{ "concat", "filter", "reverse", "slice", "toReversed", "toSorted", "toSpliced" },
        name,
    )) {
        var copy = shape;
        copy.access = .instance;
        out.push(copy, front.source);
        return true;
    }

    if (std.mem.eql(u8, name, "keys")) {
        listed.element = shape.key orelse return false;
        out.push(listed, front.source);
        return true;
    }

    return false;
}

fn collection_item_shapes(
    front: *const Front,
    shape: Shape,
    item: Span,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(shape.element != null);
    assert(item.end() <= front.source.len);

    if (shape.form == .entries) {
        out.push(entry_shape_of(shape), front.source);
    } else {
        type_shapes_collect(front, .{ .scope = null, .span = item }, out);
    }
}

fn result_shapes_of(calls: *const Calls, front: *const Front, row: u32, out: *ReceiverShapes) void {
    assert(is_script(front.language));
    assert(row < calls.rows.count());

    const function = &calls.rows.const_slice()[row];
    const fn_node = front.view(function.node) orelse return;

    if (function.returned) |container| {
        const access: MemberAccess = if (is_static_row(front, fn_node)) .static else .instance;
        out.push(
            .{
                .access = access,
                .container = function.returned_node,
                .coroutine = function.is_async,
                .spelled = container,
            },
            front.source,
        );
        return;
    }

    const declared = fn_node.as_function() orelse return;
    const returns_span = declared.returns_span() orelse return;
    const raw = span_trim_colon(returns_span, front.source);
    if (raw.length == 0) return;

    if (std.mem.eql(u8, raw.text(front.source), "this")) {
        push_self_returned_shape(front, function, fn_node, raw, out);
        return;
    }

    var collected: ReceiverShapes = .{};

    type_shapes_collect(front, .{ .scope = fn_node, .span = raw }, &collected);

    for (collected.slice()) |candidate| {
        var next = candidate;
        if (function.is_async) next.coroutine = true;

        const is_this = next.container == null and
            std.mem.eql(u8, next.spelled.text(front.source), "this");

        if (is_this) {
            push_self_returned_shape(front, function, fn_node, next.spelled, out);
            continue;
        }

        out.push(next, front.source);
    }
}

fn push_self_returned_shape(
    front: *const Front,
    function: *const Calls.Function,
    fn_node: View,
    fallback: Span,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(fn_node.index() < front.node_count());
    assert(fallback.end() <= front.source.len);

    const access: MemberAccess = if (is_static_row(front, fn_node)) .static else .instance;

    if (function.container) |container| {
        out.push(
            .{
                .access = access,
                .container = function.container_node,
                .coroutine = function.is_async,
                .spelled = container,
            },
            front.source,
        );
        return;
    }

    if (function.container_node) |cnode| {
        out.push(
            .{
                .access = access,
                .anonymous = true,
                .container = cnode,
                .coroutine = function.is_async,
                .spelled = fallback,
            },
            front.source,
        );
    }
}

fn iterable_shapes_of_container(
    front: *const Front,
    container_node: u32,
    out: *ReceiverShapes,
) void {
    assert(is_script(front.language));
    assert(container_node < front.node_count());

    const start_view = front.view(container_node) orelse return;

    if (start_view.javascript.kind() == .interface_declaration) {
        interface_iterable_shapes(front, start_view, out);
        return;
    }

    if (!is_class_kind(start_view.javascript.kind())) return;

    class_iterable_shapes(front, start_view, out);
    if (out.count > 0) return;

    const ancestors = ancestors_of(front, container_node);

    for (ancestors.nodes[0..ancestors.count]) |base_node| {
        const base_view = front.view(base_node) orelse continue;
        if (!is_class_kind(base_view.javascript.kind())) continue;

        class_iterable_shapes(front, base_view, out);
        if (out.count > 0) return;
    }
}

fn class_iterable_shapes(front: *const Front, class_node: View, out: *ReceiverShapes) void {
    assert(is_script(front.language));
    assert(is_class_kind(class_node.javascript.kind()));

    if (class_node.javascript.child_first_of(.class_body)) |body| {
        body_iterator_shapes(front, body, out);
        if (out.count > 0) return;
    }

    const heritage = class_node.javascript.child_first_of(.class_heritage) orelse return;
    const implementation = heritage.child_first_of(.implements_clause) orelse return;
    var items = implementation.children();

    for (0..child_count_max) |_| {
        const item = items.next() orelse break;
        var collected: ReceiverShapes = .{};

        type_shapes_collect(front, .{ .scope = class_node, .span = item.span() }, &collected);

        for (collected.slice()) |candidate| {
            if (candidate.indexed) {
                out.push(candidate, front.source);
                continue;
            }

            const interface_node = candidate.container orelse continue;
            const interface_view = front.view(interface_node) orelse continue;
            if (interface_view.javascript.kind() == .interface_declaration) {
                interface_iterable_shapes(front, interface_view, out);
            }
        }
    }
}

fn interface_iterable_shapes(front: *const Front, interface: View, out: *ReceiverShapes) void {
    assert(is_script(front.language));
    assert(interface.javascript.kind() == .interface_declaration);

    const body = interface.javascript.child_first_of(.interface_body) orelse
        interface.javascript.child_first_of(.object_type);

    if (body) |held| {
        body_iterator_shapes(front, held, out);
        if (out.count > 0) return;
    }

    const extends = interface.javascript.child_first_of(.extends_type_clause) orelse return;
    var items = extends.children();

    for (0..child_count_max) |_| {
        const item = items.next() orelse break;
        var collected: ReceiverShapes = .{};

        type_shapes_collect(front, .{ .scope = interface, .span = item.span() }, &collected);

        for (collected.slice()) |candidate| {
            if (candidate.indexed) out.push(candidate, front.source);
        }
    }
}

fn body_iterator_shapes(front: *const Front, body: js_ast.View, out: *ReceiverShapes) void {
    assert(is_script(front.language));
    assert(body.node < body.tree.count());

    var members = body.children();

    for (0..child_count_max) |_| {
        const inner = members.next() orelse break;
        const kind = inner.kind();
        const eligible = kind == .method_definition or
            kind == .method_signature or
            kind == .abstract_method_signature;
        if (!eligible) continue;

        const member = front.view(inner.node) orelse continue;
        if (!is_symbol_iterator_member(front, member)) continue;

        const returns_span: Span = if (member.as_function()) |function|
            function.returns_span() orelse continue
        else if (member.javascript.child_first_of(.type_annotation)) |ann|
            ann.span()
        else
            continue;

        var collected: ReceiverShapes = .{};

        type_shapes_collect(front, .{ .scope = member, .span = returns_span }, &collected);

        for (collected.slice()) |candidate| {
            if (candidate.indexed) out.push(candidate, front.source);
        }
    }
}

fn is_symbol_iterator_member(front: *const Front, member: View) bool {
    assert(is_script(front.language));
    assert(member.index() < front.node_count());

    var children = member.javascript.children();

    for (0..child_count_max) |_| {
        const child = children.next() orelse return false;

        switch (child.kind()) {
            .accessibility_modifier, .decorator, .override_modifier => continue,
            .computed_property_name => {
                const first = child.child_first() orelse return false;
                const expression = unwrap_value_down(front.view(first.node) orelse return false);
                if (expression.javascript.kind() != .member_expression) return false;

                const memory = expression.javascript.as_member() orelse return false;
                const object = memory.object() orelse return false;
                const property = memory.property() orelse return false;
                if (!std.mem.eql(u8, object.text(front.source), "Symbol")) return false;

                const property_name = property.text(front.source);
                return std.mem.eql(u8, property_name, "iterator") or
                    std.mem.eql(u8, property_name, "asyncIterator");
            },
            else => return false,
        }
    }

    return false;
}

fn shape_of_container(front: *const Front, container: Container, access: MemberAccess) Shape {
    assert(is_script(front.language));
    assert(container.node < front.node_count());

    const node = front.view(container.node).?;
    const spelled = container.name orelse front.tokens()[node.token_start()].span();

    return .{
        .access = access,
        .anonymous = container.anonymous,
        .container = container.node,
        .spelled = spelled,
    };
}

fn shape_of_class_node(front: *const Front, class_node: u32, access: MemberAccess) ?Shape {
    assert(is_script(front.language));
    assert(class_node < front.node_count());

    const view = front.view(class_node) orelse return null;
    if (!is_class_kind(view.javascript.kind())) return null;

    const name = class_name_of(front, view);
    return shape_of_container(
        front,
        .{ .anonymous = name == null, .name = name, .node = class_node },
        access,
    );
}

fn shape_of_new(front: *const Front, node: View) ?Shape {
    assert(is_script(front.language));
    assert(node.javascript.kind() == .new_expression);

    const call = node.as_call() orelse return null;

    if (new_callee_class(front, call)) |container| {
        return shape_of_container(front, container, .instance);
    }

    if (node.javascript.child_first_of(.type_arguments) != null) {
        const parsed = new_callee_type(front, call) orelse return null;
        return Shape.from_js_type(parsed);
    }

    const raw_callee = call.callee() orelse return null;
    const callee = unwrap_value_down(raw_callee);

    if (callee.javascript.kind() == .member_expression) {
        if (member_namespace_class(front, callee)) |container| {
            return shape_of_container(front, container, .instance);
        }
    }

    if (callee.javascript.kind() == .identifier_node) {
        if (owner_container_of_expression(front, callee)) |container| {
            const view = front.view(container.node) orelse return null;
            if (is_function_container(view)) {
                return shape_of_container(front, container, .instance);
            }
        }
    }

    const parsed = new_callee_type(front, call) orelse return null;
    return Shape.from_js_type(parsed);
}

fn member_namespace_class(front: *const Front, member_node: View) ?Container {
    assert(is_script(front.language));
    assert(member_node.javascript.kind() == .member_expression);

    const found = namespaces.resolve_qualified_container(
        front,
        member_node.span(),
    ) orelse return null;

    const view = front.view(found.node) orelse return null;
    if (!is_class_kind(view.javascript.kind())) return null;
    return found;
}

const with_openers = [_][2][]const u8{
    .{ "a(b(), ", ");" },
    .{ "class A extends a() { [b()] = a(); m(c = b()) { a(); ", "} }" },
    .{ "const f = (c = a()) => { b(); ", "};" },
    .{ "for (const c of a()) { b(); ", "}" },
    .{ "function g(c = a()) { b(); ", "}" },
    .{ "if (a()) ", "" },
    .{ "with (a()) ", "" },
    .{ "with (b()) { a(); ", "}" },
    .{ "with (function () { b(); ", "}) { a(); }" },
    .{ "{ let c = a(); b(); ", "}" },
};

test "a scope knows the with body that a climb finds" {
    const gpa = std.testing.allocator;

    const capacity: Front.Capacity = .{
        .diagnostic_count_max = 1 << 6,
        .event_count_max = 1 << 14,
        .node_count_max = 1 << 12,
        .semantic = .{
            .binding_count_max = 1 << 10,
            .fact_count_max = 1 << 10,
            .reference_count_max = 1 << 10,
            .scope_count_max = 1 << 10,
        },
        .tag_count_max = 1 << 4,
        .token_count_max = 1 << 12,
    };

    var scratch: Front.Scratch = undefined;

    try scratch.init(gpa, &capacity, .initOne(.javascript));
    defer scratch.deinit(gpa);

    var front: Front = undefined;

    try front.init(gpa, &capacity, .javascript);
    defer front.deinit(gpa);

    var prng: PRNG = .init(std.testing.random_seed);
    var found = [_]u32{ 0, 0 };
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..256) |_| {
        source.clearRetainingCapacity();

        try source.appendSlice(gpa, "function a() {} function b() {} ");

        var closers: [12][]const u8 = undefined;

        for (&closers) |*closer| {
            const opener = with_openers[prng.index(with_openers.len)];

            closer.* = opener[1];

            try source.appendSlice(gpa, opener[0]);
        }

        try source.appendSlice(gpa, "a();");

        for (0..closers.len) |index| {
            try source.appendSlice(gpa, closers[closers.len - 1 - index]);
        }

        try front.parse(&scratch, .of(.javascript), source.items, &.{});

        for (0..front.bindings().reference_count()) |index| {
            const reference = front.bindings().reference_at(@intCast(index));
            if (reference.resolution != .bound) continue;

            const node = call_for_reference(&front, &reference) orelse continue;
            const body = with_body_around(node);

            errdefer std.debug.print("{s}\n", .{source.items});

            try std.testing.expectEqual(body, with_body_of(&front, reference.scope, node));

            found[@intFromBool(body != null)] += 1;
        }
    }

    try std.testing.expect(found[0] > 256);
    try std.testing.expect(found[1] > 256);
}

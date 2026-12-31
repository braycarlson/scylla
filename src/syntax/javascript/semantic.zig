const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const BindingClass = @import("../semantic.zig").BindingClass;
const ChainPairType = @import("../semantic.zig").ChainPairType;
const Dialect = @import("dialect.zig").Dialect;
const EventsType = @import("../tree.zig").EventsType;
const Fact = @import("../fact.zig").Fact;
const FactKind = @import("../fact.zig").FactKind;
const Instantiation = @import("instantiation.zig").Instantiation;
const Kind = @import("kind.zig").Kind;
const NamePair = @import("../semantic.zig").NamePair;
const NamespaceTable = @import("namespace_table.zig").NamespaceTable;
const Parser = @import("parse.zig").Parser;
const Pick = @import("../semantic.zig").Pick;
const Position = @import("../semantic.zig").Position;
const ScopeClass = @import("../semantic.zig").ScopeClass;
const ScopeSite = @import("../semantic.zig").ScopeSite;
const SemanticType = @import("../semantic.zig").SemanticType;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const Tree = TreeType(Kind);
const TreeType = @import("../tree.zig").TreeType;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const is_ascii_whitespace = @import("../../text.zig").scan.is_ascii_whitespace;
const javascript_semantic = @This();
const lex = @import("lex.zig").lex;
const none = @import("../semantic.zig").none;
const raw_of = @import("../raw.zig").raw_of;
const scope_depth_max = @import("../semantic.zig").scope_depth_max;
const walk = @import("../tree.zig").walk;
const Binding = Semantic.Binding;
const Limits = @import("../semantic.zig").Limits;
const Reference = Semantic.Reference;
const Resolution = @import("../semantic.zig").Resolution;
pub const Semantic = SemanticType(Rules);

const Rules = struct {
    pub const BindingKind = javascript_semantic.BindingKind;
    pub const Extension = javascript_semantic.Extension;
    pub const Namespace = javascript_semantic.Namespace;
    pub const ScopeKind = javascript_semantic.ScopeKind;

    pub const BindingExtension = struct {
        flags: BindingFlags = .{},
        parameter: u8,
    };

    pub const Climb = struct {
        lexical_parent: u32 = none,
        segments_left: u32 = 0,
    };

    pub const Options = struct {
        globals: []const []const u8,
        module: ?ModuleKind,
        typed: bool,
    };

    pub const ReferenceExtension = packed struct(u8) {
        in_global: bool = false,
        padding: u6 = 0,
        positional: bool,
    };

    pub const ScopeExtension = struct {
        ambient: bool = false,
        arrow: bool,
        has_arguments: bool = false,
        lexical_parent: u32 = none,
        lists_exports: bool = false,
        namespace_role: NamespaceRole = .none,
        namespace_segment: u32 = 0,
        with_scope: u32 = none,
    };

    pub const pick: Pick = .newest;
    pub const scopes_in_walk_order: bool = true;
    pub const binds_in = javascript_semantic.BindingKind.binds_in;
    pub const build = semantic_build;
    pub const class_of = javascript_semantic.BindingKind.class_of;
    pub const namespace_of = javascript_semantic.BindingKind.namespace_of;
    pub const scope_class_of = javascript_semantic.ScopeKind.class_of;

    pub fn after_resolve(
        semantic: *Semantic,
        source: []const u8,
        options: *const Options,
    ) void {
        assert(semantic.scope_count() >= 1);
        assert(source.len <= std.math.maxInt(u32));
        assert(options.globals.len <= std.math.maxInt(u32));

        shadow_implicit_arguments(semantic, source, options);
        prefer_local_over_global_augmentation(semantic, source);
    }

    pub fn chains_with(pair: ChainPairType(Rules.BindingKind)) bool {
        assert(@backingInt(pair.previous) < @typeInfo(Rules.BindingKind).@"enum".field_names.len);
        assert(@backingInt(pair.kind) < @typeInfo(Rules.BindingKind).@"enum".field_names.len);

        return true;
    }

    pub fn crosses(scope: Rules.ScopeKind) bool {
        assert(@backingInt(scope) < @typeInfo(Rules.ScopeKind).@"enum".field_names.len);

        return false;
    }

    pub fn fallback(reference: *const Reference, dynamic_seen: bool) Resolution {
        assert(reference.resolution == .unresolved);
        assert(reference.scope != none);

        if (dynamic_seen) return .maybe;
        return .unresolved;
    }

    pub fn is_builtin(name: []const u8, options: *const Options) bool {
        assert(name.len > 0);

        for (options.globals) |global| {
            if (Rules.names_equal(&.{ .left = global, .right = name })) return true;
        }

        return false;
    }

    pub fn name_hash(name: []const u8) u32 {
        assert(name.len <= std.math.maxInt(u32));

        const normalized = quoted_string(name) or std.mem.findScalar(u8, name, '\\') != null;
        if (!normalized) return std.hash.Fnv1a_32.hash(name);

        var hasher: std.hash.Fnv1a_32 = .init();
        var bytes: NameBytes = .init(name);
        var count: usize = 0;

        for (0..name.len + 1) |_| {
            const byte = bytes.next() orelse break;

            hasher.update(&.{byte});
            count += 1;
        }

        assert(count <= name.len);

        return hasher.final();
    }

    pub fn names_equal(pair: *const NamePair) bool {
        assert(pair.left.len <= std.math.maxInt(u32));
        assert(pair.right.len <= std.math.maxInt(u32));

        const normalized = quoted_string(pair.left) or
            quoted_string(pair.right) or
            std.mem.findScalar(u8, pair.left, '\\') != null or
            std.mem.findScalar(u8, pair.right, '\\') != null;

        if (!normalized) return std.mem.eql(u8, pair.left, pair.right);

        var left: NameBytes = .init(pair.left);
        var right: NameBytes = .init(pair.right);

        for (0..@max(pair.left.len, pair.right.len) + 1) |_| {
            const byte_left = left.next();
            const byte_right = right.next();

            if (byte_left != byte_right) return false;
            if (byte_left == null) return true;
        }

        return false;
    }

    pub fn lands(kind: Rules.BindingKind, scope: Rules.ScopeKind) bool {
        if (!kind.hoists()) return true;
        if (scope.holds_a_function()) return true;

        const result = !kind.hoists() or scope.holds_a_function();

        if (!kind.hoists()) assert(result);
        if (scope.is_root()) assert(result);

        return result;
    }

    pub fn retry_namespace(reference: *const Reference) ?Rules.Namespace {
        assert(reference.scope != none);

        return null;
    }

    pub fn scope_after(semantic: *const Semantic, scope: u32, climb: *Climb) u32 {
        assert(scope < semantic.scope_count());
        assert(climb.segments_left < semantic.scope_count());

        const held = semantic.scope_at(scope);

        if (held.extension.namespace_role == .body) {
            climb.* = .{
                .lexical_parent = held.extension.lexical_parent,
                .segments_left = held.extension.namespace_segment,
            };

            assert(climb.lexical_parent < scope);
            assert(climb.segments_left > 0);

            return held.parent;
        }

        if (climb.segments_left == 0) return held.parent;

        assert(held.extension.namespace_role == .shared);

        climb.segments_left -= 1;

        return if (climb.segments_left > 0) held.parent else climb.lexical_parent;
    }

    pub fn skips(scope: Rules.ScopeKind, position: Position) bool {
        assert(@backingInt(scope) < @typeInfo(Rules.ScopeKind).@"enum".field_names.len);
        assert(!position.redirected);

        return false;
    }

    pub fn start_scope(
        semantic: *const Semantic,
        source: []const u8,
        reference: *const Reference,
    ) u32 {
        assert(reference.scope < semantic.scope_count());
        assert(reference.name.end() <= source.len);

        return reference.scope;
    }

    pub fn visible_in(
        semantic: *const Semantic,
        index: u32,
        held: *const Binding,
        reference: *const Reference,
        scope: Rules.ScopeKind,
        position: Position,
    ) bool {
        assert(index < semantic.count());
        assert(reference.scope != none);
        assert(!position.redirected);
        assert(@backingInt(scope) < @typeInfo(Rules.ScopeKind).@"enum".field_names.len);

        if (held.from > 0) assert(held.kind.hoists());
        if (reference.name.offset < held.from) return false;

        if (held.extension.flags.has_window) {
            const window = semantic.extension.window_of(index);

            if (!window.shows(reference.name.offset)) return false;
        }

        if (held.kind == .namespace) {
            if (!held.extension.flags.instantiated) {
                switch (reference.namespace) {
                    .value, .query => return false,
                    .any, .namespace, .type => {},
                }
            }
        }

        return true;
    }
};

pub const BindingFlags = packed struct(u8) {
    from_global: bool = false,
    has_window: bool = false,
    instantiated: bool = false,
    padding: u5 = 0,
};

pub const Window = struct {
    binding: u32,
    branch: Range,
    constraint: Range,

    pub fn shows(window: *const Window, offset: u32) bool {
        assert(window.binding != none);
        assert(offset != none);

        return window.branch.holds(offset) or window.constraint.holds(offset);
    }
};

const Range = struct {
    end: u32 = 0,
    start: u32 = 0,

    fn holds(range: Range, offset: u32) bool {
        assert(range.start <= range.end);
        assert(offset != none);

        return range.start <= offset and offset < range.end;
    }

    fn of(span: Span) Range {
        assert(span.offset <= span.end());
        assert(span.end() != none);

        return .{ .end = span.end(), .start = span.offset };
    }
};

pub const Extension = struct {
    namespaces: NamespaceTable,
    windows: ArrayType(Window),

    pub fn init(
        extension: *Extension,
        gpa: std.mem.Allocator,
        limits: *const Limits,
    ) std.mem.Allocator.Error!void {
        assert(limits.binding_count_max > 0);
        assert(limits.scope_count_max > 0);

        try extension.namespaces.init(gpa, limits.scope_count_max);
        errdefer extension.namespaces.deinit(gpa);

        extension.windows = try .init(gpa, limits.binding_count_max);

        assert(extension.windows.empty());
    }

    pub fn deinit(extension: *Extension, gpa: std.mem.Allocator) void {
        assert(extension.windows.count() <= extension.windows.capacity());
        assert(extension.windows.capacity() > 0);

        extension.windows.deinit(gpa);
        extension.namespaces.deinit(gpa);
        extension.* = undefined;
    }

    pub fn clear(extension: *Extension) void {
        assert(extension.windows.count() <= extension.windows.capacity());
        assert(extension.windows.capacity() > 0);

        extension.namespaces.clear();
        extension.windows.clear();
    }

    pub fn push(extension: *Extension, window: *const Window) void {
        assert(window.branch.start <= window.branch.end);
        assert(window.constraint.start <= window.constraint.end);
        assert(!extension.windows.full());

        if (!extension.windows.empty()) {
            const last = extension.windows.get(extension.windows.count() - 1);

            assert(last.binding < window.binding);
        }

        extension.windows.push(window.*);
    }

    pub fn window_of(extension: *const Extension, binding: u32) Window {
        const items = extension.windows.const_slice();

        assert(binding < none);
        assert(items.len > 0);
        assert(items.len <= extension.windows.capacity());

        var low: u32 = 0;
        var high: u32 = @intCast(items.len);

        for (0..32) |_| {
            assert(low < high);

            const mid = low + @divFloor(high - low, 2);
            const entry = items[mid];

            if (entry.binding == binding) return entry;

            if (entry.binding < binding) {
                low = mid + 1;
            } else {
                high = mid;
            }
        }

        unreachable;
    }
};

pub const BindingKind = enum {
    catch_parameter,
    class,
    @"const",
    @"enum",
    enum_member,
    function,
    import,
    import_default,
    import_namespace,
    import_type,
    interface,
    let,
    mapped_key,
    namespace,
    parameter,
    parameter_property,
    signature,
    type_alias,
    type_parameter,
    variable,

    pub fn binds_in(kind: BindingKind, space: Namespace) bool {
        const result = switch (kind) {
            .@"enum", .import, .import_default, .import_namespace => true,
            .import_type => true,
            .namespace => space != .type,
            .class => space != .namespace,
            .interface, .mapped_key, .type_alias, .type_parameter => switch (space) {
                .any, .type => true,
                .namespace, .query, .value => false,
            },
            .catch_parameter, .@"const", .enum_member, .function, .let => switch (space) {
                .any, .query, .value => true,
                .namespace, .type => false,
            },
            .parameter, .parameter_property, .signature, .variable => switch (space) {
                .any, .query, .value => true,
                .namespace, .type => false,
            },
        };

        if (space == .any) assert(result);
        if (kind.namespace_of() == space) assert(result);

        return result;
    }

    pub fn hoists(kind: BindingKind) bool {
        const result = switch (kind) {
            .function, .signature, .variable => true,
            else => false,
        };

        if (result) assert(kind.namespace_of() == .value);
        if (result) assert(!kind.zones());

        return result;
    }

    pub fn imports(kind: BindingKind) bool {
        const result = switch (kind) {
            .import, .import_default, .import_namespace, .import_type => true,
            else => false,
        };

        if (result) assert(!kind.hoists());
        if (result) assert(!kind.zones());

        return result;
    }

    pub fn namespace_of(kind: BindingKind) Namespace {
        const result: Namespace = switch (kind) {
            .import_type, .interface, .mapped_key, .type_alias, .type_parameter => .type,
            else => .value,
        };

        assert(result != .any);
        if (kind == .class) assert(result == .value);

        return result;
    }

    fn zones(kind: BindingKind) bool {
        const result = switch (kind) {
            .class, .@"const", .let => true,
            else => false,
        };

        if (result) assert(kind.namespace_of() == .value);
        if (kind == .variable) assert(!result);

        return result;
    }

    pub fn class_of(kind: BindingKind) BindingClass {
        const class: BindingClass = switch (kind) {
            .catch_parameter, .parameter => .parameter,
            .class, .@"enum", .interface, .mapped_key, .type_alias, .type_parameter => .type,
            .@"const" => .constant,
            .enum_member => .variant,
            .function, .signature => .function,
            .import, .import_default, .import_namespace, .import_type => .import,
            .let, .variable => .local,
            .namespace => .other,
            .parameter_property => .field,
        };

        if (kind.imports()) assert(class == .import);
        if (kind == .parameter_property) assert(class == .field);

        return class;
    }
};

pub const ModuleKind = enum {
    module,
    script,
};

pub const Namespace = enum {
    any,
    namespace,
    query,
    type,
    value,
};

pub const Role = enum {
    ambient,
    arguments,
    array_pattern,
    arrow_function,
    as_expression,
    assignment_expression,
    assignment_pattern,
    async_keyword,
    augmented_assignment,
    call_expression,
    call_signature,
    catch_clause,
    class,
    class_body,
    class_declaration,
    class_static_block,
    comma,
    comment,
    conditional_type,
    const_keyword,
    constant,
    default_keyword,
    else_clause,
    enum_body,
    enum_declaration,
    equal,
    export_clause,
    export_specifier,
    export_statement,
    expression_statement,
    field_definition,
    for_in_statement,
    for_statement,
    formal_parameters,
    function_declaration,
    function_expression,
    function_signature,
    function_type,
    identifier,
    identifier_node,
    if_statement,
    import_alias,
    import_clause,
    import_require,
    import_specifier,
    import_statement,
    index_signature,
    infer_type,
    interface_declaration,
    jsx_namespace_name,
    jsx_tag,
    labeled_statement,
    let_keyword,
    lexical_declaration,
    literal_type,
    mapped_type_clause,
    member_expression,
    method_definition,
    method_signature,
    modifier,
    named_imports,
    namespace,
    namespace_export,
    namespace_import,
    nested_type,
    non_null_expression,
    object_assignment_pattern,
    object_pattern,
    other,
    pair,
    pair_pattern,
    parameter,
    parenthesized_expression,
    program,
    property_identifier,
    rest_pattern,
    satisfies_expression,
    sequence_expression,
    shorthand_pattern_name,
    shorthand_property,
    star,
    statement_block,
    statement_identifier,
    string_node,
    switch_body,
    switch_case,
    type_alias_declaration,
    type_assertion,
    type_identifier,
    type_parameter,
    type_parameters,
    type_predicate,
    type_query,
    undefined_name,
    update_expression,
    var_keyword,
    variable_declaration,
    variable_declarator,
    with_statement,
};

pub const ScopeKind = enum {
    ambient,
    block,
    @"catch",
    class,
    function,
    function_name,
    global,
    module,
    with,

    fn holds_a_function(kind: ScopeKind) bool {
        const result = switch (kind) {
            .ambient, .function, .global, .module => true,
            .block, .@"catch", .class, .function_name, .with => false,
        };

        if (kind.is_root()) assert(result);
        if (kind == .block) assert(!result);

        return result;
    }

    fn is_root(kind: ScopeKind) bool {
        const result = kind == .global or kind == .module;

        if (result) assert(kind != .function);
        if (kind == .ambient) assert(!result);

        return result;
    }

    pub fn class_of(kind: ScopeKind) ScopeClass {
        const class: ScopeClass = switch (kind) {
            .block, .@"catch", .with => .block,
            .class => .type,
            .function => .function,
            .function_name => .other,
            .ambient, .global, .module => .module,
        };

        if (kind.is_root()) assert(class == .module);
        if (kind == .class) assert(class == .type);

        return class;
    }
};

const Builder = struct {
    annex: bool,
    depth: u32,
    global_depth: u32,
    global_scope_depth: u32,
    infers: [scope_depth_max]u32,
    instantiation: Instantiation = .{},
    namespace_binding_count: u32,
    namespaces_counted: bool,
    scope_next: u32,
    outcome: Structure,
    parameter: u8,
    positional: Positional = .{},
    raw: []const Kind,
    semantic: *Semantic,
    source: []const u8,
    stack: [scope_depth_max]u32,
    tokens: []const Token,
    tree: *const Tree,

    const CallImportKinds = struct {
        named: FactKind,
        namespace: FactKind,
    };

    const CallObjectFacts = struct {
        kinds: CallImportKinds,
        placement: Fact.Placement,
        specifier: Span,
    };

    const Children = struct {
        node: ?u32,
        tree: *const Tree,

        fn next(held: *Children) ?u32 {
            const node = held.node orelse return null;

            held.node = held.tree.sibling_next_of(node);

            if (held.node) |sibling| assert(sibling > node);

            return node;
        }
    };

    const roles = roles_of();

    fn collect(builder: *Builder) void {
        if (builder.tree.count() == 0) return;

        builder.stack[0] = 0;
        builder.depth = 1;

        var steps = walk(Tree, builder.tree);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            switch (step) {
                .enter => |node| builder.enter(node),
                .leave => |node| builder.leave(node),
            }
        }

        assert(steps.node == null);
        assert(builder.depth >= 1);
    }

    fn collect_facts(builder: *Builder) void {
        if (builder.tree.count() == 0) return;

        builder.stack[0] = 0;
        builder.depth = 1;
        builder.global_depth = 0;
        builder.scope_next = 1;

        var steps = walk(Tree, builder.tree);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            switch (step) {
                .enter => |node| builder.fact_enter(node),
                .leave => |node| builder.fact_leave(node),
            }
        }

        assert(steps.node == null);
        assert(builder.global_depth == 0);

        if (builder.outcome == .complete) {
            assert(builder.scope_next == builder.semantic.scope_count());
        }
    }

    fn fact_enter(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        const role = builder.role_of(node);

        if (builder.opens_global_augmentation(node, role)) builder.global_depth += 1;

        if (builder.clause_function(node, role)) {
            builder.scope_reenter(builder.parent_of(node).?);
        }

        const top_level = builder.scope_current() == 0 and builder.global_depth == 0;

        switch (role) {
            .call_expression => builder.call_fact(node),
            .import_require => if (top_level) builder.import_equals_fact(node),
            .import_statement => if (top_level) {
                builder.import_statement_fact(node);
            },
            else => {},
        }

        if (builder.declines_the_conditional(node)) builder.escape();

        if (builder.scope_kind_at(node, role) != null) {
            if (builder.names_itself(node, role)) builder.scope_reenter(node);

            if (role == .namespace) {
                builder.scope_reenter_namespace(node);
            } else {
                builder.scope_reenter(node);
            }
        }

        if (builder.decorates_a_method(node)) builder.lift();
    }

    fn fact_leave(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        const role = builder.role_of(node);

        if (role == .export_statement) {
            if (builder.scope_current() == 0) {
                if (builder.global_depth == 0) builder.export_leave(node);
            }
        }

        builder.scope_pop(node, role);

        if (builder.opens_global_augmentation(node, role)) {
            assert(builder.global_depth > 0);

            builder.global_depth -= 1;
        }
    }

    fn scope_reenter(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        if (builder.scope_next >= builder.semantic.scope_count()) return;

        const index = builder.scope_next;

        assert(builder.semantic.scope_at(index).node == node);

        builder.scope_next += 1;

        if (builder.depth >= scope_depth_max) return;

        builder.stack[builder.depth] = index;
        builder.depth += 1;
    }

    fn scope_reenter_namespace(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        const total = builder.semantic.scope_count();
        var last: ?u32 = null;

        for (0..total) |_| {
            if (builder.scope_next >= total) break;
            if (builder.semantic.scope_at(builder.scope_next).node != node) break;

            last = builder.scope_next;
            builder.scope_next += 1;
        }

        const index = last orelse return;
        if (builder.depth >= scope_depth_max) return;

        builder.stack[builder.depth] = index;
        builder.depth += 1;
    }

    fn scope_pop(builder: *Builder, node: u32, role: Role) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        if (builder.decorates_a_method(node)) {
            if (builder.depth > 1) builder.depth -= 1;

            return;
        }

        if (builder.scope_kind_at(node, role) != null) {
            if (builder.depth > 1) builder.depth -= 1;

            if (builder.names_itself(node, role)) {
                if (builder.depth > 1) builder.depth -= 1;
            }
        }

        if (builder.clause_function(node, role)) {
            if (builder.depth > 1) builder.depth -= 1;
        }
    }

    fn scope_current(builder: *const Builder) u32 {
        assert(builder.depth > 0);
        assert(builder.depth <= scope_depth_max);

        const scope = builder.stack[builder.depth - 1];

        assert(scope < builder.semantic.scope_count());

        return scope;
    }

    fn role_of(builder: *const Builder, node: ?u32) Role {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const held = node orelse return .other;

        assert(held < builder.tree.count());

        const kind = builder.tree.kind_at(held);

        assert(kind.is_node());

        return roles[@backingInt(kind)];
    }

    fn token_role(builder: *const Builder, position: u32) Role {
        assert(builder.raw.len == builder.tokens.len);
        assert(position < builder.raw.len);

        return roles[@backingInt(builder.raw[position])];
    }

    fn token_text(builder: *const Builder, position: u32) []const u8 {
        assert(builder.raw.len == builder.tokens.len);
        assert(position < builder.tokens.len);

        return builder.tokens[position].text(builder.source);
    }

    fn step_count(builder: *const Builder) u32 {
        const steps = builder.tree.count() *| 2 +| 1;

        assert(steps > 0);
        assert(steps >= builder.tree.count());

        return steps;
    }

    fn children(builder: *const Builder, node: u32) Children {
        assert(node < builder.tree.count());

        const child_first = builder.tree.child_first_of(node);

        if (child_first) |held| assert(held > node);

        return .{ .node = child_first, .tree = builder.tree };
    }

    fn child_at(builder: *const Builder, query: NodeIndex) ?u32 {
        assert(query.node < builder.tree.count());
        assert(query.index < builder.tree.count());

        var each = builder.children(query.node);
        var position: u32 = 0;

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse return null;
            if (position == query.index) return child;

            position += 1;
        }

        return null;
    }

    fn child_last(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        var each = builder.children(node);
        var last: ?u32 = null;

        for (0..builder.tree.count()) |_| {
            last = each.next() orelse break;
        }

        if (last) |held| assert(held > node);

        return last;
    }

    fn parent_of(builder: *const Builder, node: ?u32) ?u32 {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const held = node orelse return null;

        assert(held < builder.tree.count());

        const parent = builder.tree.parent_of(held);

        if (parent) |above| assert(above < held);

        return parent;
    }

    fn position_of(builder: *const Builder, relation: ParentChild) u32 {
        assert(relation.parent < relation.child);
        assert(builder.tree.parent_of(relation.child) == relation.parent);

        var each = builder.children(relation.parent);

        for (0..position_last) |position| {
            if (each.next() == relation.child) return @intCast(position);
        }

        return position_last;
    }

    fn span_of(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        const span = builder.tree.at(node).span(Token, builder.tokens);

        assert(span.end() <= builder.source.len);

        return span;
    }

    fn text_of(builder: *const Builder, name: Span) []const u8 {
        assert(name.end() <= builder.source.len);

        const text = name.text(builder.source);

        assert(text.len == name.length);

        return text;
    }

    fn word_at(builder: *const Builder, query: NodeIndex) []const u8 {
        assert(query.node < none);

        const held = builder.tree.at(query.node);
        var seen: u32 = 0;

        assert(held.token_start <= held.token_end);

        for (held.token_start..held.token_end) |position| {
            if (builder.token_role(@intCast(position)) == .comment) continue;
            if (seen == query.index) return builder.token_text(@intCast(position));

            seen += 1;
        }

        assert(seen <= held.token_end - held.token_start);

        return "";
    }

    fn typed_import(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const typed = std.mem.eql(u8, builder.word_at(.{ .node = node, .index = 1 }), "type");
        if (!typed) return false;

        const next = builder.word_at(.{ .node = node, .index = 2 });
        if (std.mem.eql(u8, next, "from")) return false;
        if (std.mem.eql(u8, next, "=")) return false;
        return !std.mem.eql(u8, next, ",");
    }

    fn typed_require(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        if (builder.role_of(node) != .import_require) return false;

        const parent = builder.parent_of(node) orelse return false;
        if (builder.role_of(parent) != .import_statement) return false;

        const start = builder.tree.at(parent).token_start;
        const stop = builder.tree.at(node).token_start;

        assert(start <= stop);

        for (start..stop) |position| {
            if (builder.token_role(@intCast(position)) == .comment) continue;
            if (std.mem.eql(u8, builder.token_text(@intCast(position)), "type")) return true;
        }

        return false;
    }

    fn unquoted_of(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        const held = builder.span_of(node);

        assert(held.end() <= builder.source.len);

        if (held.length < 2) return held;

        switch (builder.source[held.offset]) {
            '"', '\'', '`' => {},
            else => return held,
        }

        if (held.length == 2) return Span.empty;
        return .{ .length = held.length - 2, .offset = held.offset + 1 };
    }

    fn module_name_of(builder: *const Builder, node: u32) Span {
        assert(builder.role_of(node) == .string_node);

        const held = builder.span_of(node);
        if (held.length == 2) return .{ .length = 0, .offset = held.offset + 1 };
        return builder.unquoted_of(node);
    }

    fn clause_function(builder: *const Builder, node: u32, role: Role) bool {
        assert(node < builder.tree.count());

        if (role != .function_declaration) return false;

        const parent = builder.role_of(builder.parent_of(node));
        return parent == .if_statement or parent == .else_clause;
    }

    fn typed_specifier(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        if (!std.mem.eql(u8, builder.word_at(.{ .node = node, .index = 0 }), "type")) return false;
        if (builder.word_at(.{ .node = node, .index = 1 }).len == 0) return false;
        if (!std.mem.eql(u8, builder.word_at(.{ .node = node, .index = 1 }), "as")) return true;
        return builder.word_at(.{ .node = node, .index = 3 }).len != 0;
    }

    fn holds_token(builder: *const Builder, node: u32, role: Role, word: []const u8) bool {
        assert(node < none);
        assert(word.len <= std.math.maxInt(u32));

        const held = builder.tree.at(node);

        assert(held.token_start <= held.token_end);
        assert(role != .other);

        for (held.token_start..held.token_end) |position| {
            if (builder.token_role(@intCast(position)) != role) continue;
            if (word.len == 0) return true;
            if (std.mem.eql(u8, builder.token_text(@intCast(position)), word)) return true;
        }

        return false;
    }

    fn scope_kind_at(builder: *const Builder, node: u32, role: Role) ?ScopeKind {
        assert(node < builder.tree.count());

        if (builder.opens_global_augmentation(node, role)) return null;

        const kind = scope_kind_of(role) orelse return null;
        const parent = builder.role_of(builder.parent_of(node));

        if (parent == .ambient) {
            if (role == .namespace) return .ambient;
            if (role == .statement_block) return .ambient;
        }

        if (parent == .namespace) {
            if (role == .statement_block) return null;
        }

        if (role == .namespace) {
            if (builder.global_depth > 0) return .ambient;
        }

        return kind;
    }

    fn opens_global_augmentation(builder: *const Builder, node: u32, role: Role) bool {
        assert(node < builder.tree.count());

        const parent = builder.role_of(builder.parent_of(node));

        if (parent == .ambient) {
            if (role == .statement_block) return true;
        }

        return role == .namespace and builder.is_global_augmentation_node(node);
    }

    fn enter(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        const role = builder.role_of(node);

        if (builder.opens_global_augmentation(node, role)) {
            if (builder.global_depth == 0) builder.global_scope_depth = builder.depth;

            builder.global_depth += 1;
        }

        if (builder.clause_function(node, role)) {
            builder.open(builder.parent_of(node).?, .block, &.{ .arrow = false });
        }

        builder.before(node, role);

        if (builder.declines_the_conditional(node)) builder.escape();

        if (builder.scope_kind_at(node, role)) |kind| {
            if (builder.names_itself(node, role)) {
                builder.open(node, .function_name, &.{ .arrow = false });
                builder.own_name(node, role);
            }

            builder.open_for(node, role, kind);
            builder.opened(node, role);
        }

        if (builder.decorates_a_method(node)) builder.lift();

        builder.name_refer(node, role);
    }

    fn leave(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        const role = builder.role_of(node);

        builder.scope_pop(node, role);

        if (builder.opens_global_augmentation(node, role)) {
            assert(builder.global_depth > 0);

            builder.global_depth -= 1;
        }
    }

    fn names_itself(builder: *const Builder, node: u32, role: Role) bool {
        assert(node < builder.tree.count());

        if (role != .function_expression) return false;
        return builder.name_token_of(node) != null;
    }

    fn declines_the_conditional(builder: *const Builder, node: u32) bool {
        assert(node < none);

        const parent = builder.parent_of(node) orelse return false;

        assert(parent < node);

        if (builder.role_of(parent) != .conditional_type) return false;

        const child = builder.child_at(.{ .node = parent, .index = 3 }) orelse return false;
        return child == node;
    }

    fn decorates_a_method(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        if (builder.tree.kind_at(node) != .decorator) return false;

        const parameter = builder.parent_of(node) orelse return false;
        const parameters = builder.parent_of(parameter) orelse return false;
        const method = builder.parent_of(parameters) orelse return false;

        if (builder.role_of(parameter) != .parameter) return false;
        if (builder.role_of(parameters) != .formal_parameters) return false;
        return builder.role_of(method) == .method_definition;
    }

    fn lift(builder: *Builder) void {
        const held = builder.scope_current();
        const parent = builder.semantic.scope_at(held).parent;

        assert(parent == none or parent < held);

        if (builder.depth >= scope_depth_max) {
            builder.outcome = .too_deep;

            return;
        }

        builder.infers[builder.depth] = infer_unknown;
        builder.stack[builder.depth] = if (parent == none) held else parent;
        builder.depth += 1;
    }

    fn escape(builder: *Builder) void {
        const held = builder.scope_current();
        const parent = builder.semantic.scope_at(held).parent;

        assert(parent == none or parent < held);

        if (parent != none) builder.stack[builder.depth - 1] = parent;
    }

    fn scope_add(
        builder: *Builder,
        site: ScopeSite,
        kind: ScopeKind,
        extension: *const Rules.ScopeExtension,
    ) error{Truncated}!u32 {
        assert(site.parent < builder.semantic.scope_count());
        assert(!extension.ambient);
        assert(!kind.is_root());

        const parent = builder.semantic.scope_at(site.parent);
        var held = extension.*;

        held.ambient = kind == .ambient or parent.extension.ambient;
        held.with_scope = if (kind == .with)
            builder.semantic.scope_count()
        else
            parent.extension.with_scope;

        return builder.semantic.scope_open(site, kind, held);
    }

    fn open(
        builder: *Builder,
        node: u32,
        kind: ScopeKind,
        extension: *const Rules.ScopeExtension,
    ) void {
        assert(node < none);
        assert(extension.namespace_role == .none);

        const parent = builder.scope_current();
        const semantic = builder.semantic;

        assert(parent < semantic.scope_count());
        assert(!kind.is_root());

        const index = builder.scope_add(
            .{ .node = node, .parent = parent },
            kind,
            extension,
        ) catch {
            if (builder.outcome == .complete) builder.outcome = .{ .truncated = .scopes };

            return;
        };

        if (kind == .with) semantic.scope_mark_dynamic(index);

        if (builder.depth >= scope_depth_max) {
            builder.outcome = .too_deep;

            return;
        }

        builder.infers[builder.depth] = infer_unknown;
        builder.stack[builder.depth] = index;
        builder.depth += 1;
    }

    fn open_for(builder: *Builder, node: u32, role: Role, kind: ScopeKind) void {
        assert(node < builder.tree.count());
        assert(!kind.is_root());

        if (role == .namespace) {
            builder.namespace_open(node, kind);
        } else {
            builder.open(node, kind, &.{
                .arrow = role == .arrow_function,
                .has_arguments = role_has_arguments(role),
            });
        }
    }

    fn namespace_open(builder: *Builder, node: u32, kind: ScopeKind) void {
        assert(builder.role_of(node) == .namespace);
        assert(!kind.is_root());

        const lists_exports = builder.namespace_has_export_clause(node);

        const path = builder.namespace_path_of(node) orelse {
            builder.open(node, kind, &.{ .arrow = false, .lists_exports = lists_exports });

            return;
        };

        if (!builder.namespaces_counted) builder.namespaces_count();

        const current = builder.scope_current();
        const exported = builder.binding_is_exported(.{ .node = node, .scope = current });
        const inside_merged = exported and
            builder.semantic.scope_at(current).extension.namespace_role == .body;

        if (!builder.namespace_needs_shared(node, &path, inside_merged)) {
            builder.open(node, kind, &.{ .arrow = false, .lists_exports = lists_exports });

            return;
        }

        const start_parent = if (inside_merged)
            builder.semantic.scope_at(current).parent
        else
            current;

        const shared_parent = builder.namespace_path_open(&path, start_parent, .{
            .kind = kind,
            .node = node,
        }) orelse return;

        builder.open_under(
            .{ .node = node, .parent = shared_parent },
            kind,
            &.{
                .arrow = false,
                .lexical_parent = current,
                .lists_exports = lists_exports,
                .namespace_role = .body,
                .namespace_segment = path.count,
            },
        );
    }

    fn namespace_path_open(
        builder: *Builder,
        path: *const NamespacePath,
        start_parent: u32,
        opened_by: struct { kind: ScopeKind, node: u32 },
    ) ?u32 {
        assert(opened_by.node < builder.tree.count());
        assert(path.count > 0);
        assert(start_parent < builder.semantic.scope_count());

        const instantiated = builder.namespace_is_instantiated(opened_by.node);
        var held = path.first;
        var shared_parent = start_parent;

        for (0..path.count) |index| {
            const segment = builder.namespace_segment_of(path, held);

            held = builder.parent_of(held).?;

            if (index > 0) {
                builder.record_in(shared_parent, &.{
                    .dead_zone_end = none,
                    .instantiated = instantiated,
                    .kind = .namespace,
                    .name = segment,
                    .node = opened_by.node,
                });
            }

            const key: NamespaceTable.Key = .{
                .name = segment,
                .owner = shared_parent,
                .role = .scope,
            };

            shared_parent = builder.namespace_shared_scope(&key, .{
                .kind = opened_by.kind,
                .node = opened_by.node,
                .segment_index = @intCast(index),
            }) orelse return null;
        }

        return shared_parent;
    }

    fn namespace_needs_shared(
        builder: *const Builder,
        node: u32,
        path: *const NamespacePath,
        inside_merged: bool,
    ) bool {
        assert(node < builder.tree.count());
        assert(path.count > 0);

        if (path.count > 1) return true;
        if (inside_merged) return true;

        const container = builder.namespace_container_of(node) orelse return false;

        const count = builder.semantic.extension.namespaces.value_of(builder.source, &.{
            .name = builder.span_of(path.first),
            .owner = container,
            .role = .statement,
        });

        return (count orelse 0) > 1;
    }

    fn namespace_container_of(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        var container = builder.parent_of(node) orelse return null;

        for (0..namespace_work_max) |_| {
            const role = builder.role_of(container);

            const is_transparent = switch (role) {
                .ambient, .export_statement, .expression_statement => true,
                .namespace, .statement_block => builder.opens_global_augmentation(container, role),
                else => false,
            };

            if (!is_transparent) return container;

            container = builder.parent_of(container) orelse return null;
        }

        return container;
    }

    fn namespaces_count(builder: *Builder) void {
        assert(!builder.namespaces_counted);

        const table = &builder.semantic.extension.namespaces;

        assert(table.rows.empty());

        builder.namespaces_counted = true;

        for (0..builder.tree.count()) |position| {
            const node: u32 = @intCast(position);
            if (builder.role_of(node) != .namespace) continue;
            if (builder.is_global_augmentation_node(node)) continue;

            const name = builder.name_token_of(node) orelse continue;
            const container = builder.namespace_container_of(node) orelse continue;

            const key: NamespaceTable.Key = .{
                .name = name,
                .owner = container,
                .role = .statement,
            };

            const count = table.value_of(builder.source, &key) orelse 0;

            table.put(builder.source, &key, count + 1) catch |failure| switch (failure) {
                error.Full => builder.scopes_truncate(),
            };
        }
    }

    fn scopes_truncate(builder: *Builder) void {
        assert(builder.tree.count() > 0);

        if (builder.outcome == .complete) builder.outcome = .{ .truncated = .scopes };

        assert(builder.outcome != .complete);
    }

    fn namespace_shared_scope(
        builder: *Builder,
        key: *const NamespaceTable.Key,
        scope: struct { kind: ScopeKind, node: u32, segment_index: u32 },
    ) ?u32 {
        assert(key.owner < builder.semantic.scope_count());
        assert(key.role == .scope);
        assert(scope.node < builder.tree.count());
        assert(scope.segment_index < builder.tree.count());

        const table = &builder.semantic.extension.namespaces;
        if (table.value_of(builder.source, key)) |held| return held;

        const index = builder.scope_add(.{
            .node = scope.node,
            .parent = key.owner,
        }, scope.kind, &.{
            .arrow = false,
            .namespace_role = .shared,
            .namespace_segment = scope.segment_index,
        }) catch {
            builder.scopes_truncate();

            return null;
        };

        table.put(builder.source, key, index) catch |failure| switch (failure) {
            error.Full => builder.scopes_truncate(),
        };

        assert(index < builder.semantic.scope_count());

        return index;
    }

    fn open_under(
        builder: *Builder,
        options: struct { node: u32, parent: u32 },
        kind: ScopeKind,
        extension: *const Rules.ScopeExtension,
    ) void {
        assert(options.parent < builder.semantic.scope_count());
        assert(options.node < builder.tree.count());
        assert(!kind.is_root());
        assert(!extension.arrow);

        const index = builder.scope_add(
            .{ .node = options.node, .parent = options.parent },
            kind,
            extension,
        ) catch {
            if (builder.outcome == .complete) builder.outcome = .{ .truncated = .scopes };

            return;
        };

        if (builder.depth >= scope_depth_max) {
            builder.outcome = .too_deep;

            return;
        }

        builder.infers[builder.depth] = infer_unknown;
        builder.stack[builder.depth] = index;
        builder.depth += 1;
    }

    fn opened(builder: *Builder, node: u32, role: Role) void {
        assert(node < builder.tree.count());
        assert(scope_kind_of(role) != null);

        switch (role) {
            .arrow_function => builder.arrow_parameter(node),
            .catch_clause => builder.catch_parameter(node),
            .enum_declaration => builder.enum_members(node),
            .for_in_statement => builder.iteration_declare(node),
            .index_signature => builder.index_declare(node),
            .class, .class_declaration => builder.own_name(node, role),
            else => {},
        }

        switch (role) {
            .arrow_function, .call_signature, .class, .class_declaration => {},
            .function_declaration, .function_expression, .function_signature => {},
            .function_type, .interface_declaration, .method_definition => {},
            .method_signature, .type_alias_declaration => {},
            else => return,
        }

        builder.type_parameters(node);
    }

    fn own_name(builder: *Builder, node: u32, role: Role) void {
        assert(node < none);

        const name = builder.name_token_of(node) orelse return;

        const kind: BindingKind = switch (role) {
            .class, .class_declaration => .class,
            else => .function,
        };

        assert(name.end() <= builder.source.len);
        assert(role != .other);

        builder.record_in(builder.scope_current(), &.{
            .dead_zone_end = none,
            .kind = kind,
            .name = name,
            .node = node,
        });
    }

    fn name_token_of(builder: *const Builder, node: u32) ?Span {
        assert(node < builder.tree.count());

        var held = node;

        for (0..builder.tree.count() + 1) |_| {
            var nested: ?u32 = null;
            var each = builder.children(held);

            for (0..builder.tree.count()) |_| {
                const child = each.next() orelse break;
                const role = builder.role_of(child);
                if (role == .identifier_node) return builder.span_of(child);
                if (role == .type_identifier) return builder.span_of(child);

                if (nested == null) {
                    if (role == .member_expression) nested = child;
                }
            }

            held = nested orelse return null;

            assert(held > node);
        }

        return null;
    }

    fn type_parameters(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());

        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) != .type_parameters) continue;

            var inner = builder.children(child);

            for (0..builder.tree.count()) |_| {
                const held = inner.next() orelse break;
                if (builder.role_of(held) != .type_parameter) continue;

                const name = builder.name_token_of(held) orelse continue;

                builder.record(&.{
                    .dead_zone_end = none,
                    .kind = .type_parameter,
                    .name = name,
                    .node = held,
                });
            }
        }

        assert(builder.depth > 0);
    }

    fn before(builder: *Builder, node: u32, role: Role) void {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        switch (role) {
            .call_expression => builder.call_dynamic(node),
            .class_declaration => builder.declaration_record(node, .class),
            .enum_declaration => builder.declaration_record(node, .@"enum"),
            .export_statement => builder.export_namespace_declare(node),
            .formal_parameters => builder.parameters_declare(node),
            .function_declaration => builder.function_record(node, .function),
            .function_signature => builder.function_record(node, .signature),
            .import_alias, .import_require => builder.import_equals(node),
            .import_statement => builder.import_declare(node),
            .infer_type => builder.infer_declare(node),
            .interface_declaration => builder.declaration_record(node, .interface),
            .lexical_declaration => builder.lexical_declare(node),
            .mapped_type_clause => builder.mapped_declare(node),
            .namespace => builder.namespace_declare(node),
            .type_alias_declaration => builder.declaration_record(node, .type_alias),
            .variable_declaration => builder.variable_declare(node),
            else => {},
        }
    }

    fn function_record(builder: *Builder, node: u32, kind: BindingKind) void {
        assert(node < none);

        const name = builder.name_token_of(node) orelse return;
        const scope = builder.scope_current();
        const landing = builder.semantic.scope_landing(scope, kind);
        const body = builder.body_scope(.{ .scope = scope, .landing = landing });

        const hoisted = body == scope or builder.annexed(&.{
            .body = body,
            .landing = landing,
            .name = name,
            .node = node,
            .scope = scope,
        });

        assert(kind.hoists());
        assert(landing < builder.semantic.scope_count());

        builder.record_redirect(if (hoisted) landing else scope, &.{
            .dead_zone_end = none,
            .kind = kind,
            .name = name,
            .node = node,
        });
    }

    fn body_scope(builder: *const Builder, scopes: ScopePair) u32 {
        assert(scopes.scope < none);

        const semantic = builder.semantic;
        var held = scopes.scope;

        assert(scopes.scope < semantic.scope_count());
        assert(scopes.landing < semantic.scope_count());

        if (semantic.scope_at(scopes.landing).kind.is_root()) return scopes.landing;

        for (0..scope_depth_max + 1) |_| {
            if (held == scopes.landing) return scopes.landing;

            const parent = semantic.scope_at(held).parent;
            if (parent == none) return scopes.landing;
            if (parent == scopes.landing) break;

            held = parent;
        }

        const block = semantic.scope_at(held).node;
        const function = semantic.scope_at(scopes.landing).node;
        if (builder.parent_of(block) == function) return held;
        return scopes.landing;
    }

    fn body_start(builder: *const Builder, scopes: ScopePair, kind: BindingKind) u32 {
        assert(scopes.scope < builder.semantic.scope_count());
        assert(scopes.landing <= scopes.scope);

        if (!kind.hoists()) return 0;
        if (scopes.scope == scopes.landing) return 0;

        const block = builder.body_scope(scopes);
        if (block == scopes.landing) return 0;

        assert(builder.semantic.scope_at(block).parent == scopes.landing);

        const start = builder.span_of(builder.semantic.scope_at(block).node).offset;

        assert(start > 0);

        return start;
    }

    fn annexed(builder: *const Builder, query: *const AnnexQuery) bool {
        assert(query.node < none);
        assert(query.name.length <= std.math.maxInt(u32) - query.name.offset);

        const first = builder.tree.at(query.node).token_start;
        const semantic = builder.semantic;

        assert(first < builder.tokens.len);
        assert(query.landing < semantic.scope_count());
        assert(query.scope < semantic.scope_count());

        if (!builder.annex) return false;
        if (builder.tree.kind_at(query.node) == .generator_function_declaration) return false;
        if (builder.token_role(first) == .async_keyword) return false;
        if (builder.strict_at(query.node)) return false;

        var cursor = query.scope;

        for (0..scope_depth_max + 1) |_| {
            if (builder.annex_blocked(query, cursor)) return false;
            if (cursor == query.landing) return true;

            cursor = semantic.scope_at(cursor).parent;
            if (cursor == none) return true;
        }

        return false;
    }

    fn annex_blocked(builder: *const Builder, query: *const AnnexQuery, cursor: u32) bool {
        const semantic = builder.semantic;
        const text = builder.text_of(query.name);

        assert(cursor < semantic.scope_count());
        assert(text.len > 0);

        if (semantic.binding_newest(cursor, &.{ .name = text, .source = builder.source })) |index| {
            const held = semantic.at(index);
            const simple_catch = held.kind == .catch_parameter and
                builder.role_of(builder.parent_of(held.node)) == .catch_clause;

            if (!simple_catch) return true;
        }

        return builder.annex_forward(query, cursor);
    }

    fn annex_forward(builder: *const Builder, query: *const AnnexQuery, cursor: u32) bool {
        assert(cursor < builder.semantic.scope_count());
        assert(query.node < builder.tree.count());

        const container = builder.semantic.scope_at(cursor).node;

        switch (builder.role_of(container)) {
            .program, .statement_block, .switch_body => {},
            else => return false,
        }

        const lexical_functions = cursor != query.scope and
            cursor != query.landing and
            cursor != query.body;
        const text = builder.text_of(query.name);
        var each = builder.children(container);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (child == query.node) continue;

            if (builder.role_of(child) == .switch_case) {
                var inner = builder.children(child);

                for (0..builder.tree.count()) |_| {
                    const statement = inner.next() orelse break;
                    if (statement == query.node) continue;
                    if (builder.annex_statement(statement, text, lexical_functions)) return true;
                }
            } else {
                if (builder.annex_statement(child, text, lexical_functions)) return true;
            }
        }

        return false;
    }

    fn annex_statement(
        builder: *const Builder,
        node: u32,
        text: []const u8,
        lexical_functions: bool,
    ) bool {
        assert(node < builder.tree.count());
        assert(text.len > 0);

        var held = node;

        for (0..frame_depth_max) |_| {
            if (builder.role_of(held) != .labeled_statement) break;

            held = builder.child_last(held) orelse return false;
        }

        switch (builder.role_of(held)) {
            .lexical_declaration => {
                var each = builder.children(held);

                for (0..builder.tree.count()) |_| {
                    const child = each.next() orelse break;
                    if (builder.role_of(child) != .variable_declarator) continue;

                    const target = builder.child_at(.{ .node = child, .index = 0 });
                    if (builder.pattern_matches(target, text)) return true;
                }

                return false;
            },
            .class_declaration => {
                const named = builder.name_token_of(held) orelse return false;
                return Rules.names_equal(&.{ .left = builder.text_of(named), .right = text });
            },
            .function_declaration => {
                if (!lexical_functions) return false;

                const named = builder.name_token_of(held) orelse return false;
                return Rules.names_equal(&.{ .left = builder.text_of(named), .right = text });
            },
            else => return false,
        }
    }

    fn pattern_matches(builder: *const Builder, node: ?u32, text: []const u8) bool {
        assert(text.len > 0);
        if (node) |held| assert(held < builder.tree.count());

        const root = node orelse return false;
        var stack: [pattern_depth_max]Pending = undefined;
        var depth: u32 = 1;

        stack[0] = .{ .node = root, .stop = builder.tree.sibling_next_of(root) };

        for (0..builder.step_count()) |_| {
            if (depth == 0) return false;

            depth -= 1;

            const held = stack[depth];

            if (builder.pending_sibling(held)) |sibling| {
                stack[depth] = sibling;
                depth += 1;
            }

            const role = builder.role_of(held.node);

            switch (role) {
                .identifier_node, .shorthand_pattern_name, .undefined_name => {
                    const left = builder.text_of(builder.span_of(held.node));
                    if (Rules.names_equal(&.{ .left = left, .right = text })) return true;

                    continue;
                },
                else => {},
            }

            const inner = inner_of(role) orelse continue;
            if (depth >= pattern_depth_max) return false;

            stack[depth] = builder.pending_inner(held.node, inner) orelse continue;
            depth += 1;
        }

        return false;
    }

    fn strict_at(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        var held = builder.parent_of(node);

        assert(builder.annex);

        for (0..builder.tree.count()) |_| {
            const ancestor = held orelse return false;

            switch (builder.role_of(ancestor)) {
                .class, .class_declaration => return true,
                .program => return builder.directed(ancestor),
                .arrow_function, .function_declaration, .function_expression => {
                    if (builder.body_directed(ancestor)) return true;
                },
                .method_definition => {
                    if (builder.body_directed(ancestor)) return true;
                },
                else => {},
            }

            held = builder.parent_of(ancestor);
        }

        return false;
    }

    fn body_directed(builder: *const Builder, function: u32) bool {
        assert(function < builder.tree.count());

        var each = builder.children(function);

        assert(builder.annex);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse return false;
            if (builder.role_of(child) == .statement_block) return builder.directed(child);
        }

        return false;
    }

    fn directed(builder: *const Builder, container: u32) bool {
        assert(container < builder.tree.count());

        var each = builder.children(container);

        assert(builder.annex);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse return false;
            if (builder.role_of(child) != .expression_statement) return false;

            const held = builder.tree.at(child);
            const count = held.token_end - held.token_start;

            if (builder.raw[held.token_start] != .string) return false;

            if (count != 1) {
                const terminated = count == 2 and builder.raw[held.token_end - 1] == .semicolon;
                if (!terminated) return false;
            }

            const spelling = builder.token_text(held.token_start);
            if (std.mem.eql(u8, spelling, "\"use strict\"")) return true;
            if (std.mem.eql(u8, spelling, "'use strict'")) return true;
        }

        return false;
    }

    fn declaration_record(builder: *Builder, node: u32, kind: BindingKind) void {
        assert(node < none);

        const name = builder.name_token_of(node) orelse return;
        const zone = if (kind.zones()) builder.span_of(node).end() else none;

        assert(name.end() <= builder.source.len);
        assert(!kind.imports());

        builder.record(&.{ .dead_zone_end = zone, .kind = kind, .name = name, .node = node });
    }

    fn lexical_declare(builder: *Builder, node: u32) void {
        assert(node < none);

        const keyword = builder.holds_token(node, .const_keyword, "");
        const constant = keyword or builder.resource(node);
        const kind: BindingKind = if (constant) .@"const" else .let;
        var each = builder.children(node);

        assert(kind.zones());

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) != .variable_declarator) continue;

            const zone = builder.span_of(child).end();
            const target = builder.child_at(.{ .node = child, .index = 0 });

            builder.pattern(target, .{ .bind = .{ .kind = kind, .zone = zone } });
        }

        assert(builder.depth > 0);
    }

    fn resource(builder: *const Builder, node: u32) bool {
        assert(node < none);

        const text = builder.text_of(builder.span_of(node));
        const head = if (std.mem.startsWith(u8, text, "await")) text["await".len..] else text;
        var start: usize = 0;

        assert(head.len <= text.len);

        for (head) |byte| {
            if (!is_ascii_whitespace(byte)) break;

            start += 1;
        }

        assert(start <= head.len);

        return std.mem.startsWith(u8, head[start..], "using");
    }

    fn variable_declare(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());

        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) != .variable_declarator) continue;

            const target = builder.child_at(.{ .node = child, .index = 0 });

            builder.pattern(target, .{ .bind = .{ .kind = .variable, .zone = none } });
        }

        assert(builder.depth > 0);
    }

    fn parameters_declare(builder: *Builder, node: u32) void {
        assert(builder.parameter == parameter_none);
        assert(node < none);

        var position: u8 = 0;
        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;

            const target = if (builder.role_of(child) == .parameter)
                builder.parameter_target(child)
            else
                child;

            const kind: BindingKind = if (builder.declares_a_field(child))
                .parameter_property
            else
                .parameter;

            const zone = builder.span_of(child).end();

            builder.parameter = position;

            builder.pattern(target, .{ .bind = .{ .kind = kind, .zone = zone } });
            position = @min(position +| 1, parameter_max);
        }

        builder.parameter = parameter_none;

        assert(position <= parameter_max);
    }

    fn parameter_target(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) != .modifier) return child;
        }

        return null;
    }

    fn declares_a_field(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        if (builder.role_of(node) != .parameter) return false;

        const target = builder.parameter_target(node) orelse return false;
        const stop = builder.tree.at(target).token_start;
        var cursor = builder.tree.at(node).token_start;
        var each = builder.children(node);

        assert(cursor <= stop);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (child == target) break;

            switch (builder.tree.kind_at(child)) {
                .accessibility_modifier, .override_modifier => return true,
                else => {},
            }

            const start = builder.tree.at(child).token_start;
            if (builder.has_readonly(.{ .start = cursor, .stop = start })) return true;

            cursor = builder.tree.at(child).token_end;
        }

        return builder.has_readonly(.{ .start = cursor, .stop = stop });
    }

    fn has_readonly(builder: *const Builder, bounds: struct { start: u32, stop: u32 }) bool {
        assert(bounds.start <= bounds.stop);
        assert(bounds.stop <= builder.tokens.len);

        for (bounds.start..bounds.stop) |position| {
            if (builder.token_role(@intCast(position)) == .comment) continue;
            if (std.mem.eql(u8, builder.token_text(@intCast(position)), "readonly")) return true;
        }

        return false;
    }

    fn import_equals(builder: *Builder, node: u32) void {
        assert(node < none);

        const name = builder.name_token_of(node) orelse return;
        const kind: BindingKind = if (builder.typed_require(node)) .import_type else .import;

        assert(name.end() <= builder.source.len);

        builder.record(&.{
            .dead_zone_end = none,
            .kind = kind,
            .name = name,
            .node = node,
        });
    }

    fn import_equals_fact(builder: *Builder, node: u32) void {
        assert(node < none);

        const name = builder.name_token_of(node) orelse return;
        const specifier = builder.specifier_of(node);
        if (is_empty(specifier)) return;

        const typed = builder.typed_require(node);
        const kind: FactKind = if (typed) .import_type else .import_namespace;

        assert(name.end() <= builder.source.len);
        assert(specifier.end() <= builder.source.len);

        builder.fact_push(&.{
            .exact = true,
            .kind = kind,
            .local = name,
            .specifier = specifier,
            .type_only = typed,
        });
    }

    fn index_declare(builder: *Builder, node: u32) void {
        assert(builder.role_of(node) == .index_signature);
        assert(node < none);

        const key = builder.child_at(.{ .node = node, .index = 0 }) orelse return;
        if (builder.role_of(key) != .identifier_node) return;

        builder.record_in(builder.scope_current(), &.{
            .dead_zone_end = none,
            .kind = .parameter,
            .name = builder.span_of(key),
            .node = key,
        });
    }

    fn infer_declare(builder: *Builder, node: u32) void {
        assert(node < none);

        const name = builder.name_token_of(node) orelse return;
        const placed = builder.infer_conditional(node);
        const constraint = builder.child_at(.{ .node = node, .index = 1 });

        assert(placed.scope < builder.semantic.scope_count());
        assert(name.end() <= builder.source.len);

        builder.record_in(placed.scope, &.{
            .branch = placed.branch,
            .constraint = if (constraint) |held| .of(builder.span_of(held)) else .{},
            .dead_zone_end = none,
            .kind = .type_parameter,
            .name = name,
            .node = node,
        });
    }

    fn mapped_declare(builder: *Builder, node: u32) void {
        assert(node < none);

        const name = builder.name_token_of(node) orelse return;
        const scope = builder.scope_current();

        assert(scope < builder.semantic.scope_count());
        assert(name.end() <= builder.source.len);

        builder.record_in(scope, &.{
            .dead_zone_end = none,
            .kind = .mapped_key,
            .name = name,
            .node = node,
        });
    }

    fn infer_conditional(builder: *Builder, node: u32) InferPlacement {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        const position = builder.infer_position(node);

        if (position == 0) return .{ .branch = .{}, .scope = builder.scope_current() };

        const scope = builder.stack[position];
        const conditional = builder.semantic.scope_at(scope).node;
        const branch = builder.child_at(.{ .node = conditional, .index = 2 });

        return .{
            .branch = if (branch) |held| .of(builder.span_of(held)) else .{},
            .scope = scope,
        };
    }

    fn infer_position(builder: *Builder, node: u32) u32 {
        const tree = builder.tree;

        assert(node < tree.count());
        assert(builder.depth > 0);

        var index = builder.depth - 1;

        const position = for (0..builder.depth) |_| {
            if (index == 0) break 0;

            const held = builder.semantic.scope_at(builder.stack[index]).node;

            if (builder.role_of(held) == .conditional_type) {
                if (builder.child_at(.{ .node = held, .index = 1 })) |extended| {
                    const is_inside = extended <= node and
                        node <= tree.descendant_last_of(extended);

                    if (is_inside) break index;
                }
            }

            if (builder.infers[index] != infer_unknown) break builder.infers[index];

            index -= 1;
        } else unreachable;

        for (index + 1..builder.depth) |passed| builder.infers[passed] = position;

        return position;
    }

    fn arrow_parameter(builder: *Builder, node: u32) void {
        assert(node < none);

        const target = builder.child_at(.{ .node = node, .index = 0 }) orelse return;
        if (builder.role_of(target) != .identifier_node) return;

        assert(target > node);
        assert(builder.parameter == parameter_none);

        builder.parameter = 0;

        builder.record(&.{
            .dead_zone_end = none,
            .kind = .parameter,
            .name = builder.span_of(target),
            .node = target,
        });

        builder.parameter = parameter_none;
    }

    fn enum_members(builder: *Builder, node: u32) void {
        assert(node < none);

        const body = builder.child_last(node) orelse return;
        if (builder.role_of(body) != .enum_body) return;

        assert(body > node);

        var each = builder.children(body);

        for (0..builder.tree.count()) |_| {
            const member = each.next() orelse break;
            const named = builder.member_name_of(member) orelse continue;

            builder.record(&.{
                .dead_zone_end = none,
                .kind = .enum_member,
                .name = builder.span_of(named),
                .node = named,
            });
        }

        assert(builder.depth > 0);
    }

    fn member_name_of(builder: *const Builder, member: u32) ?u32 {
        assert(member < builder.tree.count());

        if (names_a_member(builder.role_of(member))) return member;

        const first = builder.tree.child_first_of(member) orelse return null;

        assert(first > member);

        if (names_a_member(builder.role_of(first))) return first;
        return null;
    }

    fn iteration_declare(builder: *Builder, node: u32) void {
        assert(node < none);

        const target = builder.child_at(.{ .node = node, .index = 0 });
        const kind = builder.iteration_kind(node, target) orelse return;

        assert(target.? > node);
        assert(!kind.imports());

        builder.pattern(target, .{ .bind = .{ .kind = kind, .zone = none } });
    }

    fn iteration_kind(builder: *const Builder, node: u32, target: ?u32) ?BindingKind {
        assert(node < none);
        if (target) |held| assert(held < std.math.maxInt(u32));

        const found = target orelse return null;
        const held = builder.tree.at(node);
        const limit = builder.tree.at(found).token_start;

        assert(found > node);
        assert(held.token_start <= limit);

        for (held.token_start..limit) |position| {
            switch (builder.token_role(@intCast(position))) {
                .const_keyword => return .@"const",
                .let_keyword => return .let,
                .var_keyword => return .variable,
                .identifier => {
                    const text = builder.token_text(@intCast(position));
                    if (std.mem.eql(u8, text, "using")) return .@"const";
                },
                else => {},
            }
        }

        return null;
    }

    fn catch_parameter(builder: *Builder, node: u32) void {
        assert(node < none);

        const target = builder.child_at(.{ .node = node, .index = 0 });

        assert(node < builder.tree.count());

        switch (builder.role_of(target)) {
            .statement_block, .other => return,
            else => {},
        }

        assert(target.? > node);

        builder.pattern(target, .{ .bind = .{ .kind = .catch_parameter, .zone = none } });
    }

    fn bound_record(builder: *Builder, node: u32, target: Target) void {
        assert(node < none);

        if (target == .bind) assert(target.bind.zone == none or
            target.bind.zone <= builder.source.len);

        const name = builder.span_of(node);

        assert(name.end() <= builder.source.len);
        assert(node < builder.tree.count());

        switch (target) {
            .bind => |bind| builder.record(&.{
                .dead_zone_end = bind.zone,
                .kind = bind.kind,
                .name = name,
                .node = node,
            }),
            .@"export" => builder.fact_push(&.{
                .exact = true,
                .kind = .export_named,
                .local = name,
                .remote = name,
            }),
        }
    }

    fn pattern(builder: *Builder, node: ?u32, target: Target) void {
        if (node) |held| assert(held < std.math.maxInt(u32));

        if (target == .bind) assert(target.bind.zone == none or
            target.bind.zone <= builder.source.len);

        const root = node orelse return;
        var stack: [pattern_depth_max]Pending = undefined;
        var depth: u32 = 1;

        stack[0] = .{ .node = root, .stop = builder.tree.sibling_next_of(root) };

        for (0..builder.step_count()) |_| {
            if (depth == 0) return;

            depth -= 1;

            const held = stack[depth];

            if (builder.pending_sibling(held)) |sibling| {
                stack[depth] = sibling;
                depth += 1;
            }

            const role = builder.role_of(held.node);

            switch (role) {
                .identifier_node, .shorthand_pattern_name, .undefined_name => {
                    builder.bound_record(held.node, target);

                    continue;
                },
                else => {},
            }

            const inner = inner_of(role) orelse continue;

            if (depth >= pattern_depth_max) {
                builder.outcome = .too_deep;

                return;
            }

            stack[depth] = builder.pending_inner(held.node, inner) orelse continue;
            depth += 1;
        }

        builder.outcome = .too_deep;
    }

    fn pending_sibling(builder: *const Builder, held: Pending) ?Pending {
        if (held.stop) |stop| assert(stop > held.node);

        const sibling = builder.tree.sibling_next_of(held.node) orelse return null;

        assert(sibling > held.node);

        if (held.stop) |stop| {
            if (stop == sibling) return null;
        }

        assert(sibling < builder.tree.count());

        return .{ .node = sibling, .stop = held.stop };
    }

    fn pending_inner(builder: *const Builder, node: u32, inner: Inner) ?Pending {
        assert(node < builder.tree.count());

        if (inner == .every) {
            const first = builder.tree.child_first_of(node) orelse return null;
            return .{ .node = first, .stop = null };
        }

        const index: u32 = if (inner == .first) 0 else 1;
        const child = builder.child_at(.{ .node = node, .index = index }) orelse return null;

        assert(child > node);

        return .{ .node = child, .stop = builder.tree.sibling_next_of(child) };
    }

    fn import_declare(builder: *Builder, node: u32) void {
        assert(node < none);

        const typed = builder.typed_import(node);
        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) != .import_clause) continue;

            var inner = builder.children(child);

            for (0..builder.tree.count()) |_| {
                const held = inner.next() orelse break;

                builder.import_of(held, typed);
            }
        }

        assert(builder.depth > 0);
    }

    fn import_statement_fact(builder: *Builder, node: u32) void {
        assert(node < none);

        const typed = builder.typed_import(node);
        const specifier = builder.specifier_of(node);
        var clauses: u32 = 0;
        var each = builder.children(node);

        assert(specifier.end() <= builder.source.len);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) != .import_clause) continue;

            clauses += 1;

            var inner = builder.children(child);

            for (0..builder.tree.count()) |_| {
                const held = inner.next() orelse break;

                builder.import_fact(held, typed, specifier);
            }
        }

        if (clauses > 0) return;
        if (is_empty(specifier)) return;

        builder.fact_push(&.{
            .bind = false,
            .kind = .import_side_effect,
            .specifier = specifier,
        });
    }

    fn import_fact(builder: *Builder, node: u32, typed: bool, specifier: Span) void {
        assert(node < builder.tree.count());
        assert(specifier.end() <= builder.source.len);

        switch (builder.role_of(node)) {
            .identifier_node => {
                const local = builder.span_of(node);

                builder.fact_push(&.{
                    .exact = true,
                    .kind = if (typed) .import_type else .import_default,
                    .local = local,
                    .specifier = specifier,
                    .type_only = typed,
                });
            },
            .namespace_import => {
                const local = builder.name_token_of(node) orelse Span.empty;

                builder.fact_push(&.{
                    .exact = true,
                    .kind = if (typed) .import_type else .import_namespace,
                    .local = local,
                    .specifier = specifier,
                    .type_only = typed,
                });
            },
            .named_imports => {
                var each = builder.children(node);

                for (0..builder.tree.count()) |_| {
                    const held = each.next() orelse break;
                    if (builder.role_of(held) != .import_specifier) continue;

                    builder.import_specifier(held, typed, specifier);
                }
            },
            else => {},
        }
    }

    fn import_specifier(builder: *Builder, node: u32, typed: bool, specifier: Span) void {
        assert(node < none);

        const type_only = typed or builder.typed_specifier(node);
        const kind: FactKind = if (type_only) .import_type else .import_named;
        const spans = builder.spans_named(node);

        assert(spans.last.end() <= builder.source.len);
        assert(specifier.end() <= builder.source.len);

        builder.fact_push(&.{
            .exact = true,
            .kind = kind,
            .local = spans.last,
            .remote = spans.first,
            .specifier = specifier,
            .type_only = type_only,
        });
    }

    fn spans_named(builder: *const Builder, node: u32) Spans {
        assert(node < builder.tree.count());

        var spans: Spans = .{ .first = Span.empty, .last = Span.empty };
        var seen = false;
        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;

            const found = switch (builder.role_of(child)) {
                .identifier_node, .type_identifier => builder.span_of(child),
                .string_node => builder.module_name_of(child),
                else => continue,
            };

            if (!seen) {
                spans.first = found;
                seen = true;
            }

            spans.last = found;
        }

        if (!seen) {
            assert(is_empty(spans.first));
            assert(is_empty(spans.last));
        }

        return spans;
    }

    fn specifier_of(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) != .string_node) continue;

            const held = builder.unquoted_of(child);

            assert(held.end() <= builder.source.len);

            return held;
        }

        return Span.empty;
    }

    fn fact_push(builder: *Builder, fact: *const FactInput) void {
        assert(fact.local.end() <= builder.source.len);
        assert(fact.remote.end() <= builder.source.len);

        const binding = if (fact.bind) builder.binding_for(fact.local, fact.exact) else null;

        builder.semantic.fact_push(.{
            .binding = .of(binding),
            .kind = fact.kind,
            .local = fact.local,
            .placement = fact.placement,
            .remote = fact.remote,
            .specifier = fact.specifier,
            .type_only = fact.type_only,
        }) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .facts };
            },
        };
    }

    fn binding_for(builder: *const Builder, local: Span, exact: bool) ?u32 {
        if (local.length == 0) return null;

        const semantic = builder.semantic;
        const name = builder.text_of(local);

        assert(local.end() <= builder.source.len);
        assert(name.len > 0);

        if (!exact) {
            return semantic.binding_newest(0, &.{ .name = name, .source = builder.source });
        }

        var scope = builder.scope_current();

        for (0..scope_depth_max + 1) |_| {
            if (scope == none) break;

            var cursor = semantic.binding_newest(scope, &.{
                .name = name,
                .source = builder.source,
            }) orelse none;

            for (0..semantic.count() + 1) |_| {
                if (cursor == none) break;

                const held = semantic.at(cursor);
                if (std.meta.eql(held.name, local)) return cursor;

                cursor = held.name_previous;
            }

            scope = semantic.scope_at(scope).parent;
        }

        return null;
    }

    fn placement_current(builder: *const Builder) Fact.Placement {
        const semantic = builder.semantic;
        var scope = builder.scope_current();

        assert(scope < semantic.scope_count());

        for (0..scope_depth_max + 1) |_| {
            if (scope == none) break;

            const held = semantic.scope_at(scope);

            switch (held.kind) {
                .function, .function_name => return .function_body,
                .class => return .class_body,
                else => {},
            }

            scope = held.parent;
        }

        assert(scope == none);

        return .module;
    }

    fn export_leave(builder: *Builder, node: u32) void {
        assert(node < none);

        const after = builder.token_after_export(node);

        if (after) |position| {
            switch (builder.raw[position]) {
                .default_keyword => {
                    builder.export_default(node);

                    return;
                },
                .equal => {
                    builder.export_equals(node);

                    return;
                },
                else => {},
            }
        }

        const specifier = builder.specifier_of(node);
        const typed = builder.typed_export(node, after);
        var named = false;
        var each = builder.children(node);

        assert(specifier.end() <= builder.source.len);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;

            named = builder.export_of(child, specifier, typed) or named;
        }

        if (named) return;
        if (is_empty(specifier)) return;

        builder.fact_push(&.{
            .bind = false,
            .kind = .export_all,
            .specifier = specifier,
            .type_only = typed,
        });
    }

    fn token_after_export(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        const held = builder.tree.at(node);
        var cursor = held.token_start;
        var each = builder.children(node);

        assert(held.token_start <= held.token_end);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) != .modifier) break;

            cursor = builder.tree.at(child).token_end;
        }

        var saw_export = false;

        for (cursor..held.token_end) |position| {
            const index: u32 = @intCast(position);
            if (builder.token_role(index) == .comment) continue;

            if (!saw_export) {
                if (builder.raw[index] != .export_keyword) return null;

                saw_export = true;

                continue;
            }

            assert(index < held.token_end);

            return index;
        }

        return null;
    }

    fn typed_export(builder: *const Builder, node: u32, after: ?u32) bool {
        assert(node < builder.tree.count());
        if (after) |position| assert(position < builder.tree.at(node).token_end);

        const start = after orelse return false;
        const stop = builder.tree.at(node).token_end;

        if (!std.mem.eql(u8, builder.token_text(start), "type")) return false;

        for (start + 1..stop) |position| {
            const index: u32 = @intCast(position);
            if (builder.token_role(index) == .comment) continue;

            return switch (builder.raw[index]) {
                .brace_open, .star => true,
                else => false,
            };
        }

        return false;
    }

    fn export_payload(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) == .modifier) continue;

            assert(child > node);

            return child;
        }

        return null;
    }

    fn unwrap_ambient(builder: *const Builder, node: u32) u32 {
        assert(node < builder.tree.count());

        var held = node;

        for (0..frame_depth_max) |_| {
            if (builder.role_of(held) != .ambient) break;

            held = builder.export_payload(held) orelse break;
        }

        assert(held >= node);

        return held;
    }

    fn export_default(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());

        const payload = builder.export_payload(node);
        const target = if (payload) |held| builder.unwrap_ambient(held) else null;

        const local = if (target) |held|
            builder.default_local_of(held)
        else
            Span.empty;

        const declared = if (target) |held| switch (builder.role_of(held)) {
            .class_declaration, .function_declaration => true,
            .function_signature, .interface_declaration => true,
            else => false,
        } else false;

        const type_only = if (target) |held|
            builder.role_of(held) == .interface_declaration
        else
            false;

        assert(local.end() <= builder.source.len);

        builder.fact_push(&.{
            .exact = declared,
            .kind = .export_default,
            .local = local,
            .type_only = type_only,
        });
    }

    fn export_equals(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());

        const payload = builder.export_payload(node);

        const local = if (payload) |held|
            builder.default_local_of(held)
        else
            Span.empty;

        assert(local.end() <= builder.source.len);

        builder.fact_push(&.{
            .kind = .export_equals,
            .local = local,
        });
    }

    fn default_local_of(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        const result = switch (builder.role_of(node)) {
            .identifier_node, .undefined_name => builder.span_of(node),
            .class_declaration,
            .function_declaration,
            .function_signature,
            .interface_declaration,
            => builder.declaration_name_of(node) orelse Span.empty,
            else => Span.empty,
        };

        assert(result.end() <= builder.source.len);

        return result;
    }

    fn declaration_name_of(builder: *const Builder, node: u32) ?Span {
        assert(node < builder.tree.count());

        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;

            switch (builder.role_of(child)) {
                .identifier_node, .type_identifier => return builder.span_of(child),
                else => {},
            }
        }

        assert(node < none);

        return null;
    }

    fn export_of(builder: *Builder, node: u32, specifier: Span, typed: bool) bool {
        assert(node < none);
        assert(specifier.length <= std.math.maxInt(u32) - specifier.offset);

        var stack: [pattern_depth_max]Pending = undefined;
        var depth: u32 = 1;
        var named = false;

        stack[0] = .{ .node = node, .stop = builder.tree.sibling_next_of(node) };

        for (0..builder.step_count()) |_| {
            if (depth == 0) break;

            depth -= 1;

            const held = stack[depth];

            if (builder.pending_sibling(held)) |sibling| {
                stack[depth] = sibling;
                depth += 1;
            }

            const role = builder.role_of(held.node);
            const leaf_role = role != .ambient and role != .import_statement;

            if (leaf_role) {
                named = builder.export_leaf(held.node, specifier, typed) or named;

                continue;
            }

            const first = builder.tree.child_first_of(held.node) orelse continue;

            if (depth >= pattern_depth_max) break;

            stack[depth] = .{ .node = first, .stop = null };
            depth += 1;
        }

        assert(depth <= pattern_depth_max);

        return named;
    }

    fn export_leaf(builder: *Builder, node: u32, specifier: Span, typed: bool) bool {
        assert(node < builder.tree.count());
        assert(specifier.end() <= builder.source.len);

        switch (builder.role_of(node)) {
            .export_clause => {
                var each = builder.children(node);

                for (0..builder.tree.count()) |_| {
                    const held = each.next() orelse break;
                    if (builder.role_of(held) != .export_specifier) continue;

                    builder.export_specifier(held, specifier, typed);
                }
            },
            .namespace_export => {
                const local = builder.spans_named(node).last;

                builder.fact_push(&.{
                    .bind = false,
                    .kind = .export_all,
                    .local = local,
                    .specifier = specifier,
                    .type_only = typed,
                });
            },
            .class_declaration, .enum_declaration, .function_declaration, .function_signature => {
                builder.export_named(node, false);
            },
            .import_alias, .namespace => builder.export_named(node, false),
            .import_require => builder.export_named(node, builder.typed_require(node)),
            .interface_declaration, .type_alias_declaration => builder.export_named(node, true),
            .lexical_declaration, .variable_declaration => builder.export_declaration(node),
            else => return false,
        }

        return true;
    }

    fn export_named(builder: *Builder, node: u32, type_only: bool) void {
        assert(node < none);

        const local = builder.name_token_of(node) orelse return;

        assert(local.end() <= builder.source.len);
        assert(node < builder.tree.count());

        builder.fact_push(&.{
            .exact = true,
            .kind = .export_named,
            .local = local,
            .remote = local,
            .type_only = type_only,
        });
    }

    fn export_declaration(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());

        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) != .variable_declarator) continue;

            builder.pattern(builder.child_at(.{ .node = child, .index = 0 }), .@"export");
        }

        assert(builder.depth > 0);
    }

    fn export_specifier(builder: *Builder, node: u32, specifier: Span, typed: bool) void {
        assert(node < none);

        const spans = builder.spans_named(node);
        const type_only = typed or builder.typed_specifier(node);

        assert(spans.first.end() <= builder.source.len);
        assert(specifier.end() <= builder.source.len);

        if (is_empty(specifier)) {
            builder.fact_push(&.{
                .kind = .export_named,
                .local = spans.first,
                .remote = spans.last,
                .type_only = type_only,
            });

            return;
        }

        builder.fact_push(&.{
            .bind = false,
            .kind = .reexport,
            .local = spans.last,
            .remote = spans.first,
            .specifier = specifier,
            .type_only = type_only,
        });
    }

    fn import_of(builder: *Builder, node: u32, typed: bool) void {
        assert(node < builder.tree.count());

        switch (builder.role_of(node)) {
            .identifier_node => builder.record(&.{
                .dead_zone_end = none,
                .kind = if (typed) .import_type else .import_default,
                .name = builder.span_of(node),
                .node = node,
            }),
            .namespace_import => {
                const name = builder.name_token_of(node) orelse return;

                builder.record(&.{
                    .dead_zone_end = none,
                    .kind = if (typed) .import_type else .import_namespace,
                    .name = name,
                    .node = node,
                });
            },
            .named_imports => {
                var each = builder.children(node);

                for (0..builder.tree.count()) |_| {
                    const held = each.next() orelse break;
                    if (builder.role_of(held) != .import_specifier) continue;

                    builder.specifier_bind(held, typed);
                }
            },
            else => {},
        }

        assert(builder.depth > 0);
    }

    fn specifier_bind(builder: *Builder, node: u32, typed: bool) void {
        assert(node < none);

        const kind: BindingKind = if (typed)
            .import_type
        else if (builder.typed_specifier(node))
            .import_type
        else
            .import;

        var name: ?Span = null;
        var each = builder.children(node);

        assert(kind.imports());

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;

            switch (builder.role_of(child)) {
                .identifier_node, .type_identifier => name = builder.span_of(child),
                else => {},
            }
        }

        const found = name orelse return;

        assert(found.end() <= builder.source.len);

        builder.record(&.{ .dead_zone_end = none, .kind = kind, .name = found, .node = node });
    }

    fn call_dynamic(builder: *Builder, node: u32) void {
        assert(node < none);

        const callee = builder.child_at(.{ .node = node, .index = 0 }) orelse return;
        if (builder.role_of(callee) != .identifier_node) return;

        const name = builder.text_of(builder.span_of(callee));

        assert(callee > node);

        if (Rules.names_equal(&.{ .left = name, .right = "eval" })) {
            builder.dynamic_flag();

            return;
        }

        if (!Rules.names_equal(&.{ .left = name, .right = "require" })) return;

        const arguments = builder.child_at(.{ .node = node, .index = 1 }) orelse return;
        if (builder.role_of(arguments) != .arguments) return;

        const first = builder.child_at(.{ .node = arguments, .index = 0 }) orelse return;
        if (builder.role_of(first) != .string_node) builder.dynamic_flag();
    }

    fn call_fact(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());

        const callee = builder.child_at(.{ .node = node, .index = 0 }) orelse return;

        assert(callee > node);

        if (builder.tree.kind_at(callee) == .import_node) {
            builder.import_dynamic_fact(node);

            return;
        }

        builder.require_fact(node);
    }

    fn import_dynamic_fact(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());

        const arguments = builder.child_at(.{ .node = node, .index = 1 }) orelse return;
        if (builder.role_of(arguments) != .arguments) return;

        const first = builder.child_at(.{ .node = arguments, .index = 0 }) orelse return;
        if (builder.child_at(.{ .node = arguments, .index = 2 }) != null) return;

        const specifier = builder.static_specifier_of(first);
        if (is_empty(specifier)) return;

        const placement = builder.placement_current();

        assert(specifier.end() <= builder.source.len);

        if (builder.import_dynamic_target(node)) |target| {
            switch (builder.role_of(target)) {
                .identifier_node, .undefined_name => {
                    builder.fact_push(&.{
                        .exact = true,
                        .kind = .import_dynamic,
                        .local = builder.span_of(target),
                        .placement = placement,
                        .specifier = specifier,
                    });

                    return;
                },
                .object_pattern => {
                    const context: CallObjectFacts = .{
                        .kinds = .{
                            .named = .import_dynamic,
                            .namespace = .import_dynamic,
                        },
                        .placement = placement,
                        .specifier = specifier,
                    };

                    if (builder.call_object_facts(target, &context) > 0) return;
                },
                else => {},
            }
        }

        builder.fact_push(&.{
            .bind = false,
            .kind = .import_dynamic,
            .placement = placement,
            .specifier = specifier,
        });
    }

    fn static_specifier_of(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        var current = node;

        for (0..frame_depth_max) |_| {
            if (builder.role_of(current) != .parenthesized_expression) break;

            current = builder.child_at(.{ .node = current, .index = 0 }) orelse {
                return Span.empty;
            };
        }

        const kind = builder.tree.kind_at(current);

        switch (kind) {
            .string_node => {},
            .template_string => {
                if (builder.template_has_substitution(current)) return Span.empty;
            },
            else => return Span.empty,
        }

        const held = builder.span_of(current);
        if (held.length < 2) return Span.empty;
        if (builder.source[held.offset] != builder.source[held.end() - 1]) return Span.empty;

        const result = builder.unquoted_of(current);

        assert(result.end() <= builder.source.len);

        return result;
    }

    fn template_has_substitution(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());
        assert(builder.tree.kind_at(node) == .template_string);

        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.tree.kind_at(child) == .template_substitution) return true;
        }

        return false;
    }

    fn import_dynamic_target(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        var child = node;
        var awaited = false;

        for (0..frame_depth_max) |_| {
            const parent = builder.parent_of(child) orelse return null;

            if (builder.tree.kind_at(parent) == .await_expression) {
                if (awaited) return null;

                awaited = true;
                child = parent;

                continue;
            }

            switch (builder.role_of(parent)) {
                .parenthesized_expression => {},
                .as_expression, .non_null_expression, .satisfies_expression => {
                    if (builder.child_at(.{ .node = parent, .index = 0 }) != child) return null;
                },
                .type_assertion => {
                    if (builder.child_at(.{ .node = parent, .index = 1 }) != child) return null;
                },
                .variable_declarator => {
                    if (!awaited) return null;

                    const target = builder.child_at(.{ .node = parent, .index = 0 }) orelse {
                        return null;
                    };

                    if (target == child) return null;

                    assert(parent < node);

                    return target;
                },
                else => return null,
            }

            child = parent;
        }

        return null;
    }

    fn require_fact(builder: *Builder, node: u32) void {
        assert(node < none);

        const callee = builder.child_at(.{ .node = node, .index = 0 }) orelse return;
        if (builder.role_of(callee) != .identifier_node) return;

        const name = builder.text_of(builder.span_of(callee));
        if (!Rules.names_equal(&.{ .left = name, .right = "require" })) return;
        if (builder.semantic.reference_bound_named(builder.span_of(callee)) != null) return;

        const arguments = builder.child_at(.{ .node = node, .index = 1 }) orelse return;
        if (builder.role_of(arguments) != .arguments) return;

        const first = builder.child_at(.{ .node = arguments, .index = 0 }) orelse return;
        if (builder.child_at(.{ .node = arguments, .index = 1 }) != null) return;
        if (builder.role_of(first) != .string_node) return;

        const specifier = builder.unquoted_of(first);
        if (is_empty(specifier)) return;

        const placement = builder.placement_current();

        assert(specifier.end() <= builder.source.len);

        if (builder.require_declarator_target(node)) |target| {
            switch (builder.role_of(target)) {
                .identifier_node, .undefined_name => {
                    builder.fact_push(&.{
                        .exact = true,
                        .kind = .import_default,
                        .local = builder.span_of(target),
                        .placement = placement,
                        .specifier = specifier,
                    });

                    return;
                },
                .object_pattern => {
                    const context: CallObjectFacts = .{
                        .kinds = .{
                            .named = .import_named,
                            .namespace = .import_namespace,
                        },
                        .placement = placement,
                        .specifier = specifier,
                    };

                    if (builder.call_object_facts(target, &context) > 0) return;
                },
                else => {},
            }
        }

        builder.fact_push(&.{
            .bind = false,
            .kind = .import_side_effect,
            .placement = placement,
            .specifier = specifier,
        });
    }

    fn require_declarator_target(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        var child = node;

        for (0..frame_depth_max) |_| {
            const parent = builder.parent_of(child) orelse return null;

            switch (builder.role_of(parent)) {
                .parenthesized_expression => {},
                .as_expression, .non_null_expression, .satisfies_expression => {
                    if (builder.child_at(.{ .node = parent, .index = 0 }) != child) return null;
                },
                .type_assertion => {
                    if (builder.child_at(.{ .node = parent, .index = 1 }) != child) return null;
                },
                .variable_declarator => {
                    const target = builder.child_at(.{ .node = parent, .index = 0 }) orelse {
                        return null;
                    };

                    if (target == child) return null;

                    assert(parent < node);

                    return target;
                },
                else => return null,
            }

            child = parent;
        }

        return null;
    }

    fn call_object_facts(
        builder: *Builder,
        node: u32,
        context: *const CallObjectFacts,
    ) u32 {
        assert(node < builder.tree.count());
        assert(context.specifier.end() <= builder.source.len);

        var emitted: u32 = 0;
        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;

            if (builder.call_object_item(child, context)) emitted += 1;
        }

        assert(emitted <= builder.tree.count());

        return emitted;
    }

    fn call_object_item(
        builder: *Builder,
        node: u32,
        context: *const CallObjectFacts,
    ) bool {
        assert(node < builder.tree.count());
        assert(context.specifier.end() <= builder.source.len);

        switch (builder.role_of(node)) {
            .shorthand_pattern_name => {
                const name = builder.span_of(node);

                builder.fact_push(&.{
                    .exact = true,
                    .kind = context.kinds.named,
                    .local = name,
                    .placement = context.placement,
                    .remote = name,
                    .specifier = context.specifier,
                });

                return true;
            },
            .object_assignment_pattern => {
                const first = builder.child_at(.{ .node = node, .index = 0 }) orelse return false;
                if (builder.role_of(first) != .shorthand_pattern_name) return false;

                const name = builder.span_of(first);

                builder.fact_push(&.{
                    .exact = true,
                    .kind = context.kinds.named,
                    .local = name,
                    .placement = context.placement,
                    .remote = name,
                    .specifier = context.specifier,
                });

                return true;
            },
            .pair_pattern => return builder.call_pair_fact(node, context),
            .rest_pattern => {
                const first = builder.child_at(.{ .node = node, .index = 0 }) orelse return false;

                switch (builder.role_of(first)) {
                    .identifier_node, .undefined_name => {},
                    else => return false,
                }

                builder.fact_push(&.{
                    .exact = true,
                    .kind = context.kinds.namespace,
                    .local = builder.span_of(first),
                    .placement = context.placement,
                    .specifier = context.specifier,
                });

                return true;
            },
            else => return false,
        }
    }

    fn call_pair_fact(
        builder: *Builder,
        node: u32,
        context: *const CallObjectFacts,
    ) bool {
        assert(node < builder.tree.count());
        assert(context.specifier.end() <= builder.source.len);

        const key = builder.child_at(.{ .node = node, .index = 0 }) orelse return false;
        const value = builder.child_at(.{ .node = node, .index = 1 }) orelse return false;
        const remote = builder.require_property_key(key);
        if (is_empty(remote)) return false;

        const target = if (builder.role_of(value) == .assignment_pattern)
            builder.child_at(.{ .node = value, .index = 0 }) orelse value
        else
            value;

        const local = switch (builder.role_of(target)) {
            .identifier_node, .shorthand_pattern_name, .undefined_name => builder.span_of(target),
            else => Span.empty,
        };

        builder.fact_push(&.{
            .bind = !is_empty(local),
            .exact = true,
            .kind = context.kinds.named,
            .local = local,
            .placement = context.placement,
            .remote = remote,
            .specifier = context.specifier,
        });

        return true;
    }

    fn require_property_key(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        const result = switch (builder.role_of(node)) {
            .identifier_node, .property_identifier => builder.span_of(node),
            .string_node => builder.unquoted_of(node),
            else => Span.empty,
        };

        assert(result.end() <= builder.source.len);

        return result;
    }

    fn dynamic_flag(builder: *Builder) void {
        const scope = builder.scope_current();

        assert(scope < builder.semantic.scope_count());

        builder.semantic.scope_mark_dynamic(scope);
    }

    fn name_refer(builder: *Builder, node: u32, role: Role) void {
        assert(node < none);

        switch (role) {
            .identifier_node, .shorthand_pattern_name, .shorthand_property => {},
            .type_identifier, .undefined_name => {},
            else => return,
        }

        const standing = builder.standing_of(node);
        if (standing == .bound) return;
        if (standing == .skip) return;
        if (builder.keyword_type(node, role)) return;

        const namespace = builder.namespace_at(node, role);

        if (role == .undefined_name) {
            if (namespace == .type) return;
        }

        const reference: Reference = .{
            .context = if (standing == .load) .load else .store,
            .dead_zone = false,
            .extension = .{
                .in_global = builder.global_depth > 0,
                .positional = builder.positional_at(node),
            },
            .name = builder.span_of(node),
            .name_hash = 0,
            .namespace = namespace,
            .node = node,
            .resolution = .unresolved,
            .scope = builder.scope_current(),
        };

        builder.reference_push(&reference);

        if (standing == .update) {
            var read = reference;

            read.context = .load;
            builder.reference_push(&read);
        }
    }

    fn reference_push(builder: *Builder, reference: *const Reference) void {
        assert(reference.name.end() <= builder.source.len);
        assert(reference.resolution == .unresolved);

        builder.semantic.refer(builder.source, reference) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .references };
            },
        };
    }

    fn keyword_type(builder: *const Builder, node: u32, role: Role) bool {
        assert(node < builder.tree.count());
        assert(role != .other);

        if (role != .type_identifier) return false;

        const name = builder.text_of(builder.span_of(node));
        if (std.mem.eql(u8, name, "bigint")) return true;

        if (std.mem.eql(u8, name, "intrinsic")) {
            return builder.role_of(builder.parent_of(node)) == .type_alias_declaration;
        }

        return false;
    }

    fn namespace_at(builder: *const Builder, node: u32, role: Role) Namespace {
        assert(node < builder.tree.count());
        assert(role != .other);

        const parent = builder.role_of(builder.parent_of(node));
        if (parent == .export_specifier) return .any;
        if (parent == .literal_type) return .type;

        switch (builder.past_members(node)) {
            .export_statement => return .any,
            .import_alias => return .namespace,
            .type_query => return .query,
            else => {},
        }

        if (role == .type_identifier) return .type;
        if (builder.nested_type(node)) return .namespace;
        return .value;
    }

    fn nested_type(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        var held = builder.parent_of(node);

        for (0..frame_depth_max) |_| {
            const above = held orelse return false;
            const role = builder.role_of(above);
            if (role == .nested_type) return true;
            if (role != .member_expression) return false;

            held = builder.parent_of(above);
        }

        assert(held != null);

        return false;
    }

    fn past_members(builder: *const Builder, node: u32) Role {
        assert(node < builder.tree.count());

        var held = builder.parent_of(node);

        for (0..frame_depth_max) |_| {
            const above = held orelse return .other;
            const role = builder.role_of(above);

            const passed = switch (role) {
                .member_expression, .nested_type => true,
                else => builder.instantiation_queried(above),
            };

            if (!passed) return role;

            held = builder.parent_of(above);
        }

        assert(held != null);

        return .other;
    }

    fn instantiation_queried(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        if (builder.tree.kind_at(node) != .instantiation_expression) return false;
        return builder.role_of(builder.parent_of(node)) == .type_query;
    }

    fn positional_at(builder: *Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const start = builder.parent_of(builder.tree.rise_of(node).top);
        var held = start;

        const positional = for (0..frame_depth_max) |_| {
            const above = held orelse break false;
            if (above == builder.positional.node) break builder.positional.answer;

            const role = builder.role_of(above);
            if (role == .formal_parameters) break true;
            if (scope_kind_of(role) != null) break false;

            held = builder.parent_of(builder.tree.rise_of(above).top);
        } else false;

        builder.positional = .{ .answer = positional, .node = start orelse none };

        return positional;
    }

    fn intrinsic(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const name = builder.text_of(builder.span_of(node));

        if (name.len == 0) return false;
        if (std.ascii.isLower(name[0])) return true;
        return std.mem.findScalar(u8, name, '-') != null;
    }

    fn standing_of(builder: *const Builder, node: u32) Standing {
        assert(node < builder.tree.count());

        var child = node;
        var parent = builder.parent_of(node);

        for (0..frame_depth_max) |_| {
            const above = parent orelse break;
            const role = builder.role_of(above);
            const relation: ParentChild = .{ .parent = above, .child = child };
            const position = builder.position_of(relation);

            assert(above < child);

            if (builder.standing_special(relation, role, position)) |held| return held;
            if (standing_in(role, position)) |held| return held;

            child = above;
            parent = builder.parent_of(above);
        }

        return .load;
    }

    fn standing_special(
        builder: *const Builder,
        relation: ParentChild,
        role: Role,
        position: u32,
    ) ?Standing {
        assert(relation.parent < relation.child);
        assert(relation.child < builder.tree.count());

        switch (role) {
            .export_statement => {
                if (builder.is_export_as_namespace(relation.parent)) return .bound;
                return builder.reexports(relation.parent);
            },
            .jsx_tag => return if (builder.intrinsic(relation.child)) .skip else .load,
            .for_in_statement => {
                if (position != 0) return null;

                const first = builder.child_at(.{ .node = relation.parent, .index = 0 });
                const kind = builder.iteration_kind(relation.parent, first);
                return if (kind == null) .store else .bound;
            },
            .parameter => {
                const target = builder.parameter_target(relation.parent) orelse none;
                return if (target == relation.child) .bound else .load;
            },
            .member_expression => {
                if (position != 0) return null;
                if (builder.jsx_this(relation)) return .skip;
                if (builder.in_namespace_name(relation.parent)) return .bound;
                return null;
            },
            else => return null,
        }
    }

    fn in_namespace_name(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        var held: ?u32 = node;

        for (0..frame_depth_max) |_| {
            const above = held orelse return false;
            const role = builder.role_of(above);
            if (role == .namespace) return true;
            if (role != .member_expression) return false;

            held = builder.parent_of(above);
        }

        return false;
    }

    fn jsx_this(builder: *const Builder, relation: ParentChild) bool {
        assert(relation.parent < relation.child);
        assert(relation.child < builder.tree.count());

        if (builder.role_of(relation.child) != .identifier_node) return false;
        if (!std.mem.eql(u8, builder.text_of(builder.span_of(relation.child)), "this")) {
            return false;
        }

        var held: ?u32 = relation.parent;

        for (0..frame_depth_max) |_| {
            const above = held orelse return false;
            const role = builder.role_of(above);
            if (role == .jsx_tag) return true;
            if (role != .member_expression) return false;

            held = builder.parent_of(above);
        }

        return false;
    }

    fn reexports(builder: *const Builder, node: u32) Standing {
        assert(node < builder.tree.count());

        var each = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = each.next() orelse break;
            if (builder.role_of(child) == .string_node) return .skip;
        }

        assert(builder.role_of(node) == .export_statement);

        return .load;
    }

    fn record(builder: *Builder, declared: *const Declared) void {
        const raw_scope = builder.semantic.scope_landing(builder.scope_current(), declared.kind);

        assert(raw_scope < builder.semantic.scope_count());
        assert(declared.name.end() <= builder.source.len);

        builder.record_redirect(raw_scope, declared);
    }

    fn record_redirect(builder: *Builder, raw_scope: u32, declared: *const Declared) void {
        assert(raw_scope < builder.semantic.scope_count());
        assert(declared.name.end() <= builder.source.len);

        const global_direct = builder.global_depth > 0 and
            builder.depth == builder.global_scope_depth and
            raw_scope == builder.scope_current();

        if (global_direct) {
            var adjusted = declared.*;

            adjusted.from_global = true;

            builder.record_in(0, &adjusted);

            return;
        }

        const raw_held = builder.semantic.scope_at(raw_scope);
        const is_body = raw_held.extension.namespace_role == .body;

        const promoted = is_body and
            builder.binding_is_exported(.{ .node = declared.node, .scope = raw_scope });

        const target_scope = if (promoted) raw_held.parent else raw_scope;

        builder.record_in(target_scope, declared);
    }

    fn record_in(builder: *Builder, scope: u32, declared: *const Declared) void {
        assert(scope < builder.semantic.scope_count());
        assert(declared.node < builder.tree.count());

        const from = if (scope <= builder.scope_current())
            builder.body_start(
                .{ .scope = builder.scope_current(), .landing = scope },
                declared.kind,
            )
        else
            0;

        if (declared.kind == .namespace) builder.namespace_binding_count += 1;

        const has_window = declared.branch != null;

        const declared_index = builder.semantic.declare(builder.source, scope, &.{
            .dead_zone_end = declared.dead_zone_end,
            .extension = .{
                .flags = .{
                    .from_global = declared.from_global,
                    .has_window = has_window,
                    .instantiated = declared.instantiated,
                },
                .parameter = builder.parameter,
            },
            .from = from,
            .kind = declared.kind,
            .name = declared.name,
            .node = declared.node,
        }) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .bindings };

                return;
            },
        };

        const branch = declared.branch orelse return;

        builder.semantic.extension.push(&.{
            .binding = declared_index,
            .branch = branch,
            .constraint = declared.constraint,
        });
    }

    fn export_namespace_declare(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.role_of(node) == .export_statement);

        if (!builder.is_export_as_namespace(node)) return;

        const ident = builder.child_at(.{ .node = node, .index = 0 }) orelse return;
        if (builder.role_of(ident) != .identifier_node) return;

        builder.record(&.{
            .dead_zone_end = none,
            .instantiated = true,
            .kind = .namespace,
            .name = builder.span_of(ident),
            .node = ident,
        });
    }

    fn is_export_as_namespace(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        if (builder.role_of(node) != .export_statement) return false;

        const held = builder.tree.at(node);
        const words = [_][]const u8{ "export", "as", "namespace" };
        var cursor = held.token_start;

        for (words) |word| {
            for (0..held.token_end - held.token_start) |_| {
                if (cursor >= held.token_end) return false;
                if (builder.token_role(cursor) != .comment) break;

                cursor += 1;
            }

            if (cursor >= held.token_end) return false;
            if (!std.mem.eql(u8, builder.token_text(cursor), word)) return false;

            cursor += 1;
        }

        return true;
    }

    fn is_global_augmentation_node(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const start = builder.tree.at(node).token_start;
        if (start >= builder.tokens.len) return false;
        return std.mem.eql(u8, builder.token_text(start), "global");
    }

    fn namespace_declare(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());

        const name = builder.name_token_of(node) orelse return;
        const instantiated = builder.namespace_is_instantiated(node);

        builder.record(&.{
            .dead_zone_end = none,
            .instantiated = instantiated,
            .kind = .namespace,
            .name = name,
            .node = node,
        });
    }

    fn namespace_is_instantiated(builder: *Builder, node: u32) bool {
        assert(node < builder.tree.count());
        assert(builder.raw.len == builder.tokens.len);

        return builder.instantiation.holds(node, &.{
            .raw = builder.raw,
            .source = builder.source,
            .tokens = builder.tokens,
            .tree = builder.tree,
        });
    }

    fn namespace_path_of(builder: *const Builder, node: u32) ?NamespacePath {
        assert(node < builder.tree.count());

        var count: u32 = 1;
        var held = builder.child_at(.{ .node = node, .index = 0 }) orelse return null;

        for (0..builder.tree.count()) |_| {
            switch (builder.role_of(held)) {
                .identifier_node, .type_identifier => return .{ .count = count, .first = held },
                .member_expression => {},
                else => return null,
            }

            if (builder.child_at(.{ .node = held, .index = 1 }) == null) return null;

            count += 1;
            held = builder.child_at(.{ .node = held, .index = 0 }).?;
        }

        unreachable;
    }

    fn namespace_segment_of(builder: *const Builder, path: *const NamespacePath, held: u32) Span {
        assert(held <= path.first);
        assert(path.count > 0);

        if (held == path.first) return builder.span_of(held);

        return builder.span_of(builder.child_at(.{ .node = held, .index = 1 }).?);
    }

    fn binding_is_exported(
        builder: *const Builder,
        options: struct { node: u32, scope: u32 },
    ) bool {
        assert(options.node < builder.tree.count());
        assert(options.scope < builder.semantic.scope_count());

        const scope_held = builder.semantic.scope_at(options.scope);
        const scope_node = scope_held.node;
        var current: ?u32 = options.node;

        for (0..frame_depth_max) |_| {
            const held = current orelse break;
            if (builder.role_of(held) == .export_statement) return true;
            if (held == scope_node) break;
            if (builder.role_of(held) == .statement_block) break;

            current = builder.parent_of(held);
        }

        if (!scope_held.extension.ambient) return false;
        if (builder.role_of(scope_node) != .namespace) return false;

        return !scope_held.extension.lists_exports;
    }

    fn namespace_has_export_clause(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const body = builder.child_last(node) orelse return false;
        if (builder.role_of(body) != .statement_block) return false;

        var each = builder.children(body);

        for (0..builder.tree.count()) |_| {
            const statement = each.next() orelse return false;
            if (builder.role_of(statement) != .export_statement) continue;

            const child = builder.child_at(.{ .node = statement, .index = 0 }) orelse continue;
            if (builder.role_of(child) == .export_clause) return true;
        }

        return false;
    }

    fn propagate_namespace_instantiation(builder: *Builder) void {
        assert(builder.semantic.scope_count() >= 1);

        if (builder.namespace_binding_count < 2) return;

        const bindings = builder.semantic.bindings.slice();

        for (bindings) |*held| {
            if (held.kind != .namespace) continue;
            if (!held.extension.flags.instantiated) continue;

            bindings[builder.namespace_newest_of(held)].extension.flags.instantiated = true;
        }

        for (bindings) |*held| {
            if (held.kind != .namespace) continue;

            const newest = &bindings[builder.namespace_newest_of(held)];

            held.extension.flags.instantiated = newest.extension.flags.instantiated;
        }
    }

    fn namespace_newest_of(builder: *const Builder, wanted: *const Binding) u32 {
        assert(wanted.kind == .namespace);
        assert(wanted.scope < builder.semantic.scope_count());

        const semantic = builder.semantic;
        const name = wanted.name.text(builder.source);

        var index = semantic.heads.get(semantic.bucket_of(.{
            .hash = wanted.name_hash,
            .scope = wanted.scope,
        }));

        for (0..semantic.count()) |_| {
            const held = semantic.at(index);
            const same = held.scope == wanted.scope and held.name_hash == wanted.name_hash;

            if (same) {
                if (held.kind == .namespace) {
                    const spelled = held.name.text(builder.source);
                    if (Rules.names_equal(&.{ .left = spelled, .right = name })) return index;
                }
            }

            index = held.scope_previous;
        }

        unreachable;
    }
};

const InferPlacement = struct {
    branch: Range,
    scope: u32,
};

const NamespaceRole = enum(u2) {
    body,
    none,
    shared,
};

const NamespacePath = struct {
    count: u32,
    first: u32,
};

const Declared = struct {
    branch: ?Range = null,
    constraint: Range = .{},
    dead_zone_end: u32,
    from_global: bool = false,
    instantiated: bool = false,
    kind: BindingKind,
    name: Span,
    node: u32,
};

const Inner = enum {
    every,
    first,
    second,
};

const Pending = struct {
    node: u32,
    stop: ?u32,
};

const Spans = struct {
    first: Span,
    last: Span,
};

const Standing = enum {
    bound,
    load,
    skip,
    store,
    update,
};

const Target = union(enum) {
    bind: Bind,
    @"export",

    const Bind = struct {
        kind: BindingKind,
        zone: u32,
    };
};

const Decoded = struct {
    codepoint: u21,
    next: u32,
};

pub const NameBytes = struct {
    buffer: [4]u8,
    cursor: usize,
    pending_index: u8,
    pending_length: u8,
    source: []const u8,

    pub fn init(source: []const u8) NameBytes {
        assert(source.len <= std.math.maxInt(u32));

        const text = if (quoted_string(source)) source[1 .. source.len - 1] else source;

        const result: NameBytes = .{
            .buffer = @splat(0),
            .cursor = 0,
            .pending_index = 0,
            .pending_length = 0,
            .source = text,
        };

        assert(result.pending_index == 0);

        return result;
    }

    pub fn next(bytes: *NameBytes) ?u8 {
        assert(bytes.pending_index <= bytes.pending_length);
        assert(bytes.cursor <= bytes.source.len);

        for (0..bytes.source.len + 1) |_| {
            if (bytes.pending_index < bytes.pending_length) {
                const byte = bytes.buffer[bytes.pending_index];

                bytes.pending_index += 1;

                return byte;
            }

            if (bytes.cursor >= bytes.source.len) return null;

            const byte = bytes.source[bytes.cursor];

            if (byte != '\\') {
                bytes.cursor += 1;

                return byte;
            }

            if (bytes.decode_escape()) continue;

            bytes.cursor += 1;

            return '\\';
        }

        return null;
    }

    fn decode_escape(bytes: *NameBytes) bool {
        assert(bytes.cursor < bytes.source.len);
        assert(bytes.source[bytes.cursor] == '\\');

        const start = bytes.cursor + 1;
        if (start >= bytes.source.len) return false;

        switch (bytes.source[start]) {
            'u' => return bytes.decode_unicode(start + 1),
            'x' => return bytes.decode_hex(start + 1),
            '\n' => {
                bytes.cursor = start + 1;

                return true;
            },
            '\r' => {
                const pair = start + 1 < bytes.source.len and bytes.source[start + 1] == '\n';

                bytes.cursor = start + @as(usize, if (pair) 2 else 1);

                return true;
            },
            '0'...'7' => {
                bytes.decode_octal(start);

                return true;
            },
            else => |kind| {
                const rest = bytes.source[start..];
                const separator = std.mem.startsWith(u8, rest, "\u{2028}") or
                    std.mem.startsWith(u8, rest, "\u{2029}");

                if (separator) {
                    bytes.cursor = start + "\u{2028}".len;

                    return true;
                }

                bytes.buffer[0] = simple_escape(kind);
                bytes.pending_index = 0;
                bytes.pending_length = 1;
                bytes.cursor = start + 1;

                return true;
            },
        }
    }

    fn decode_octal(bytes: *NameBytes, start: usize) void {
        assert(bytes.cursor < start);
        assert(start < bytes.source.len);

        var value: u21 = 0;
        var cursor = start;

        for (0..octal_digits_max) |_| {
            if (cursor >= bytes.source.len) break;

            const digit = bytes.source[cursor] -% '0';
            if (digit > 7) break;

            const wider = value * 8 + digit;
            if (wider > std.math.maxInt(u8)) break;

            value = wider;
            cursor += 1;
        }

        assert(cursor > start);

        bytes.pending_length = utf8_encode_codepoint(value, &bytes.buffer);
        bytes.pending_index = 0;
        bytes.cursor = cursor;
    }

    fn decode_unicode(bytes: *NameBytes, start: usize) bool {
        assert(start <= bytes.source.len);
        assert(bytes.cursor < start);

        const braced = start < bytes.source.len and bytes.source[start] == '{';

        if (braced) {
            const decoded = hex_braced(bytes.source, start + 1) orelse return false;

            bytes.pending_length = utf8_encode_codepoint(decoded.codepoint, &bytes.buffer);
            bytes.pending_index = 0;
            bytes.cursor = decoded.next;

            return true;
        }

        const first = hex_fixed(bytes.source, .{ .start = start, .width = 4 }) orelse return false;
        var codepoint: u21 = @intCast(first);
        var after = start + 4;
        const is_lead = first >= 0xd800 and first <= 0xdbff;

        if (is_lead) {
            const has_pair = after + 6 <= bytes.source.len and
                bytes.source[after] == '\\' and
                bytes.source[after + 1] == 'u';

            if (has_pair) {
                if (hex_fixed(bytes.source, .{ .start = after + 2, .width = 4 })) |second| {
                    const is_trail = second >= 0xdc00 and second <= 0xdfff;

                    if (is_trail) {
                        const high: u32 = (@as(u32, first) - 0xd800) << 10;
                        const low: u32 = @as(u32, second) - 0xdc00;

                        codepoint = @intCast(0x10000 + (high | low));
                        after += 6;
                    }
                }
            }
        }

        bytes.pending_length = utf8_encode_codepoint(codepoint, &bytes.buffer);
        bytes.pending_index = 0;
        bytes.cursor = after;

        return true;
    }

    fn decode_hex(bytes: *NameBytes, start: usize) bool {
        assert(start <= bytes.source.len);
        assert(bytes.cursor < start);

        const value = hex_fixed(bytes.source, .{ .start = start, .width = 2 }) orelse return false;

        bytes.pending_length = utf8_encode_codepoint(@intCast(value), &bytes.buffer);
        bytes.pending_index = 0;
        bytes.cursor = start + 2;

        return true;
    }
};

const RolePair = struct {
    kind: Kind,
    role: Role,
};

const AnnexQuery = struct {
    body: u32,
    landing: u32,
    name: Span,
    node: u32,
    scope: u32,
};

const FactInput = struct {
    bind: bool = true,
    exact: bool = false,
    kind: FactKind,
    local: Span = Span.empty,
    placement: Fact.Placement = .module,
    remote: Span = Span.empty,
    specifier: Span = Span.empty,
    type_only: bool = false,
};

const NodeIndex = struct {
    node: u32,
    index: u32,
};

const Positional = struct {
    answer: bool = false,
    node: u32 = none,
};

const ParentChild = struct {
    parent: u32,
    child: u32,
};

const ScopePair = struct {
    scope: u32,
    landing: u32,
};

pub const name_hash = Rules.name_hash;
pub const names_equal = Rules.names_equal;

comptime {
    assert(@sizeOf(BindingFlags) == 1);
    assert(@sizeOf(Rules.BindingExtension) == 2);
    assert(@sizeOf(Rules.ReferenceExtension) == 1);
    assert(@sizeOf(Semantic.Binding) == 44);
    assert(@sizeOf(Semantic.Reference) == 32);
}

const infer_unknown: u32 = std.math.maxInt(u32);
const namespace_work_max: u32 = 64;
const octal_digits_max: u32 = 3;
const parameter_max: u8 = std.math.maxInt(u8) - 1;
pub const parameter_none: u8 = std.math.maxInt(u8);
const pattern_depth_max: u32 = 1 << 8;
const position_last: u32 = 2;

const role_pairs = [_]RolePair{
    .{ .kind = .async_keyword, .role = .async_keyword },
    .{ .kind = .comma, .role = .comma },
    .{ .kind = .comment, .role = .comment },
    .{ .kind = .const_keyword, .role = .const_keyword },
    .{ .kind = .default_keyword, .role = .default_keyword },
    .{ .kind = .equal, .role = .equal },
    .{ .kind = .identifier, .role = .identifier },
    .{ .kind = .let_keyword, .role = .let_keyword },
    .{ .kind = .star, .role = .star },
    .{ .kind = .var_keyword, .role = .var_keyword },
    .{ .kind = .abstract_class_declaration, .role = .class_declaration },
    .{ .kind = .abstract_method_signature, .role = .method_signature },
    .{ .kind = .accessibility_modifier, .role = .modifier },
    .{ .kind = .ambient_declaration, .role = .ambient },
    .{ .kind = .arguments, .role = .arguments },
    .{ .kind = .array_pattern, .role = .array_pattern },
    .{ .kind = .arrow_function, .role = .arrow_function },
    .{ .kind = .as_expression, .role = .as_expression },
    .{ .kind = .asserts, .role = .type_predicate },
    .{ .kind = .assignment_expression, .role = .assignment_expression },
    .{ .kind = .assignment_pattern, .role = .assignment_pattern },
    .{ .kind = .augmented_assignment_expression, .role = .augmented_assignment },
    .{ .kind = .call_expression, .role = .call_expression },
    .{ .kind = .call_signature, .role = .call_signature },
    .{ .kind = .catch_clause, .role = .catch_clause },
    .{ .kind = .class, .role = .class },
    .{ .kind = .class_body, .role = .class_body },
    .{ .kind = .class_declaration, .role = .class_declaration },
    .{ .kind = .class_static_block, .role = .class_static_block },
    .{ .kind = .conditional_type, .role = .conditional_type },
    .{ .kind = .construct_signature, .role = .call_signature },
    .{ .kind = .constructor_type, .role = .function_type },
    .{ .kind = .decorator, .role = .modifier },
    .{ .kind = .else_clause, .role = .else_clause },
    .{ .kind = .enum_body, .role = .enum_body },
    .{ .kind = .enum_declaration, .role = .enum_declaration },
    .{ .kind = .field_definition, .role = .field_definition },
    .{ .kind = .export_clause, .role = .export_clause },
    .{ .kind = .export_specifier, .role = .export_specifier },
    .{ .kind = .export_statement, .role = .export_statement },
    .{ .kind = .expression_statement, .role = .expression_statement },
    .{ .kind = .for_in_statement, .role = .for_in_statement },
    .{ .kind = .for_statement, .role = .for_statement },
    .{ .kind = .formal_parameters, .role = .formal_parameters },
    .{ .kind = .function_declaration, .role = .function_declaration },
    .{ .kind = .function_expression, .role = .function_expression },
    .{ .kind = .function_signature, .role = .function_signature },
    .{ .kind = .function_type, .role = .function_type },
    .{ .kind = .generator_function, .role = .function_expression },
    .{ .kind = .generator_function_declaration, .role = .function_declaration },
    .{ .kind = .identifier_node, .role = .identifier_node },
    .{ .kind = .if_statement, .role = .if_statement },
    .{ .kind = .import_alias, .role = .import_alias },
    .{ .kind = .import_clause, .role = .import_clause },
    .{ .kind = .import_require_clause, .role = .import_require },
    .{ .kind = .import_specifier, .role = .import_specifier },
    .{ .kind = .import_statement, .role = .import_statement },
    .{ .kind = .index_signature, .role = .index_signature },
    .{ .kind = .infer_type, .role = .infer_type },
    .{ .kind = .interface_declaration, .role = .interface_declaration },
    .{ .kind = .internal_module, .role = .namespace },
    .{ .kind = .jsx_closing_element, .role = .jsx_tag },
    .{ .kind = .jsx_namespace_name, .role = .jsx_namespace_name },
    .{ .kind = .jsx_opening_element, .role = .jsx_tag },
    .{ .kind = .jsx_self_closing_element, .role = .jsx_tag },
    .{ .kind = .labeled_statement, .role = .labeled_statement },
    .{ .kind = .lexical_declaration, .role = .lexical_declaration },
    .{ .kind = .literal_type, .role = .literal_type },
    .{ .kind = .mapped_type_clause, .role = .mapped_type_clause },
    .{ .kind = .member_expression, .role = .member_expression },
    .{ .kind = .method_definition, .role = .method_definition },
    .{ .kind = .method_signature, .role = .method_signature },
    .{ .kind = .module, .role = .namespace },
    .{ .kind = .named_imports, .role = .named_imports },
    .{ .kind = .namespace_export, .role = .namespace_export },
    .{ .kind = .namespace_import, .role = .namespace_import },
    .{ .kind = .nested_identifier, .role = .member_expression },
    .{ .kind = .nested_type_identifier, .role = .nested_type },
    .{ .kind = .non_null_expression, .role = .non_null_expression },
    .{ .kind = .number_node, .role = .constant },
    .{ .kind = .object_assignment_pattern, .role = .object_assignment_pattern },
    .{ .kind = .object_pattern, .role = .object_pattern },
    .{ .kind = .optional_parameter, .role = .parameter },
    .{ .kind = .override_modifier, .role = .modifier },
    .{ .kind = .pair, .role = .pair },
    .{ .kind = .pair_pattern, .role = .pair_pattern },
    .{ .kind = .parenthesized_expression, .role = .parenthesized_expression },
    .{ .kind = .program, .role = .program },
    .{ .kind = .property_identifier, .role = .property_identifier },
    .{ .kind = .public_field_definition, .role = .field_definition },
    .{ .kind = .regex_node, .role = .constant },
    .{ .kind = .required_parameter, .role = .parameter },
    .{ .kind = .rest_pattern, .role = .rest_pattern },
    .{ .kind = .rest_type, .role = .rest_pattern },
    .{ .kind = .satisfies_expression, .role = .satisfies_expression },
    .{ .kind = .sequence_expression, .role = .sequence_expression },
    .{ .kind = .shorthand_property_identifier, .role = .shorthand_property },
    .{ .kind = .shorthand_property_identifier_pattern, .role = .shorthand_pattern_name },
    .{ .kind = .statement_block, .role = .statement_block },
    .{ .kind = .statement_identifier, .role = .statement_identifier },
    .{ .kind = .string_node, .role = .string_node },
    .{ .kind = .switch_body, .role = .switch_body },
    .{ .kind = .switch_case, .role = .switch_case },
    .{ .kind = .switch_default, .role = .switch_case },
    .{ .kind = .template_string, .role = .constant },
    .{ .kind = .type_alias_declaration, .role = .type_alias_declaration },
    .{ .kind = .type_assertion, .role = .type_assertion },
    .{ .kind = .type_identifier, .role = .type_identifier },
    .{ .kind = .type_parameter, .role = .type_parameter },
    .{ .kind = .type_parameters, .role = .type_parameters },
    .{ .kind = .type_predicate, .role = .type_predicate },
    .{ .kind = .type_query, .role = .type_query },
    .{ .kind = .undefined, .role = .undefined_name },
    .{ .kind = .update_expression, .role = .update_expression },
    .{ .kind = .variable_declaration, .role = .variable_declaration },
    .{ .kind = .variable_declarator, .role = .variable_declarator },
    .{ .kind = .with_statement, .role = .with_statement },
};

const fixture_event_count_max: u32 = 1 << 16;

const fixture_limits: Semantic.Limits = .{
    .binding_count_max = 1 << 10,
    .fact_count_max = 1 << 10,
    .reference_count_max = 1 << 12,
    .scope_count_max = 1 << 10,
};

const fixture_token_count_max: u32 = 1 << 14;
const globals_test = [_][]const u8{ "console", "eval", "require", "undefined" };

comptime {
    assert(parameter_max < parameter_none);
    assert(pattern_depth_max <= scope_depth_max);

    for (role_pairs) |pair| {
        const ends_a_climb = pair.role == .formal_parameters or scope_kind_of(pair.role) != null;
        if (ends_a_climb) assert(pair.kind.is_boundary());
    }
}

fn shadow_implicit_arguments(
    semantic: *Semantic,
    source: []const u8,
    options: *const Rules.Options,
) void {
    assert(semantic.scope_count() >= 1);
    assert(source.len <= std.math.maxInt(u32));

    const references = semantic.references.slice();
    const bindings = semantic.bindings.slice();
    const scopes = semantic.scope_slice();

    for (references) |*reference| {
        const bound_index = switch (reference.resolution) {
            .bound => |held| held,
            else => continue,
        };

        switch (reference.namespace) {
            .type, .namespace => continue,
            .any, .query, .value => {},
        }

        const name = reference.name.text(source);
        if (!Rules.names_equal(&.{ .left = name, .right = "arguments" })) continue;

        const bound_scope = bindings[bound_index].scope;
        var current = reference.scope;
        var dynamic_seen = false;

        for (0..scopes.len + 1) |_| {
            if (current == none) break;
            if (current == bound_scope) break;

            const held = scopes[current];

            dynamic_seen = dynamic_seen or held.dynamic;

            if (held.extension.has_arguments) {
                assert(bindings[bound_index].reference_count > 0);

                bindings[bound_index].reference_count -= 1;
                reference.dead_zone = false;
                reference.resolution = .unresolved;
                reference.resolution = if (Rules.is_builtin(name, options))
                    .builtin
                else
                    Rules.fallback(reference, dynamic_seen);

                break;
            }

            current = held.parent;
        }
    }
}

fn prefer_local_over_global_augmentation(semantic: *Semantic, source: []const u8) void {
    assert(semantic.scope_count() >= 1);
    assert(source.len <= std.math.maxInt(u32));

    const bindings = semantic.bindings.const_slice();
    const references = semantic.references.slice();
    const bucket_count = semantic.heads.count();
    const scope_kind = semantic.scope_at(0).kind;
    const position: Position = .{
        .crossed_function = false,
        .redirected = false,
        .start = false,
    };

    for (references) |*reference| {
        const bound_index = switch (reference.resolution) {
            .bound => |held| held,
            else => continue,
        };

        const bound = bindings[bound_index];
        const want_global = reference.extension.in_global;
        if (bound.scope != 0) continue;
        if (bound.extension.flags.from_global == want_global) continue;

        const bucket = (reference.name_hash ^ (0 *% 2_654_435_761)) & (bucket_count - 1);
        const name = reference.name.text(source);
        var index = semantic.heads.get(bucket);

        for (0..bindings.len + 1) |_| {
            if (index == none) break;

            const held = bindings[index];
            const matches = held.scope == 0 and
                held.extension.flags.from_global == want_global and
                held.name_hash == reference.name_hash and
                Rules.binds_in(held.kind, reference.namespace) and
                Rules.visible_in(semantic, index, &held, reference, scope_kind, position);

            if (matches) {
                if (Rules.names_equal(&.{ .left = held.name.text(source), .right = name })) {
                    rebind_reference(semantic, reference, index);

                    break;
                }
            }

            index = held.scope_previous;
        }
    }
}

fn rebind_reference(semantic: *Semantic, reference: *Reference, target: u32) void {
    assert(target < semantic.count());
    assert(reference.scope < semantic.scope_count());

    const bindings = semantic.bindings.slice();

    switch (reference.resolution) {
        .bound => |old| {
            assert(bindings[old].reference_count > 0);

            bindings[old].reference_count -= 1;
        },
        else => {},
    }

    const binding = &bindings[target];

    assert(binding.name_hash == reference.name_hash);

    binding.reference_count += 1;
    reference.resolution = .{ .bound = target };
    reference.dead_zone = binding.dead_zone_end != none and
        reference.name.offset < binding.dead_zone_end;
}

fn function_scope_of(semantic: *const Semantic, from: u32) ?u32 {
    assert(from < semantic.scope_count());

    var scope = from;

    for (0..scope_depth_max + 1) |_| {
        if (scope == none) return null;

        const held = semantic.scope_at(scope);

        assert(held.parent == none or held.parent < scope);

        if (held.kind.holds_a_function()) {
            if (!held.extension.arrow) return scope;
        }

        scope = held.parent;
    }

    return null;
}

fn semantic_build(
    semantic: *Semantic,
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    tree: *const TreeType(Kind),
    options: *const Rules.Options,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    semantic.clear();

    const held = options.module orelse module_of(tree);

    const kind: ScopeKind = switch (held) {
        .module => .module,
        .script => .global,
    };

    semantic.scope_root(kind, 0, .{ .arrow = false });

    var builder: Builder = .{
        .annex = !options.typed and held == .script,
        .depth = 0,
        .global_depth = 0,
        .global_scope_depth = 0,
        .infers = undefined,
        .namespace_binding_count = 0,
        .namespaces_counted = false,
        .scope_next = 1,
        .outcome = .complete,
        .parameter = parameter_none,
        .raw = raw,
        .semantic = semantic,
        .source = source,
        .stack = @splat(0),
        .tokens = tokens,
        .tree = tree,
    };

    builder.collect();
    builder.propagate_namespace_instantiation();
    semantic.resolve(source, options);
    builder.collect_facts();

    assert(semantic.scope_count() >= 1);
    assert(semantic.scope_at(0).kind.is_root());

    return builder.outcome;
}

fn role_has_arguments(role: Role) bool {
    const result = switch (role) {
        .function_declaration, .function_expression, .method_definition => true,
        else => false,
    };

    if (role == .arrow_function) assert(!result);
    if (role == .function_declaration) assert(result);

    return result;
}

fn hex_braced(text: []const u8, start: usize) ?Decoded {
    assert(start <= text.len);
    assert(text.len <= std.math.maxInt(u32));

    var value: u32 = 0;
    var digits: u32 = 0;

    for (start..text.len) |position| {
        const byte = text[position];

        if (byte == '}') {
            if (digits == 0) return null;
            if (value > 0x10ffff) return null;
            return .{ .codepoint = @intCast(value), .next = @intCast(position + 1) };
        }

        const digit = hex_digit(byte) orelse return null;

        if (value <= 0x10ffff) value = (value << 4) | digit;

        digits += 1;
    }

    return null;
}

fn hex_digit(byte: u8) ?u8 {
    if (!std.ascii.isHex(byte)) return null;

    const result: u8 = switch (byte) {
        '0'...'9' => byte - '0',
        'a'...'f' => byte - 'a' + 10,
        'A'...'F' => byte - 'A' + 10,
        else => unreachable,
    };

    assert(result < 16);

    return result;
}

fn hex_fixed(text: []const u8, bounds: struct { start: usize, width: usize }) ?u32 {
    assert(bounds.width == 2 or bounds.width == 4);
    assert(text.len <= std.math.maxInt(u32));
    assert(bounds.start <= text.len);

    if (bounds.start + bounds.width > text.len) return null;

    var value: u32 = 0;

    for (0..bounds.width) |offset| {
        const digit = hex_digit(text[bounds.start + offset]) orelse return null;

        value = (value << 4) | digit;
    }

    assert(value <= 0xffff);

    return value;
}

fn quoted_string(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len < 2) return false;

    const first = text[0];
    const last = text[text.len - 1];
    const matched = (first == '"' and last == '"') or (first == '\'' and last == '\'');

    if (matched) assert(text.len >= 2);

    return matched;
}

fn simple_escape(byte: u8) u8 {
    assert(!std.ascii.isDigit(byte) or byte >= '8');

    const result: u8 = switch (byte) {
        'b' => 0x08,
        'f' => 0x0c,
        'n' => '\n',
        'r' => '\r',
        't' => '\t',
        'v' => 0x0b,
        else => byte,
    };

    if (result != byte) assert(std.ascii.isControl(result));

    return result;
}

fn utf8_encode_codepoint(codepoint: u21, out: *[4]u8) u8 {
    assert(codepoint <= 0x10ffff);

    if (codepoint <= 0x7f) {
        out[0] = @intCast(codepoint);

        return 1;
    }

    if (codepoint <= 0x7ff) {
        out[0] = @intCast(0xc0 | (codepoint >> 6));
        out[1] = @intCast(0x80 | (codepoint & 0x3f));

        return 2;
    }

    if (codepoint <= 0xffff) {
        out[0] = @intCast(0xe0 | (codepoint >> 12));
        out[1] = @intCast(0x80 | ((codepoint >> 6) & 0x3f));
        out[2] = @intCast(0x80 | (codepoint & 0x3f));

        return 3;
    }

    out[0] = @intCast(0xf0 | (codepoint >> 18));
    out[1] = @intCast(0x80 | ((codepoint >> 12) & 0x3f));
    out[2] = @intCast(0x80 | ((codepoint >> 6) & 0x3f));
    out[3] = @intCast(0x80 | (codepoint & 0x3f));

    assert(codepoint > 0xffff);

    return 4;
}

fn inner_of(role: Role) ?Inner {
    const inner: ?Inner = switch (role) {
        .array_pattern, .object_pattern => .every,
        .assignment_pattern, .object_assignment_pattern, .parameter, .rest_pattern => .first,
        .pair_pattern => .second,
        else => null,
    };

    if (role == .pair_pattern) assert(inner.? == .second);
    if (role == .other) assert(inner == null);

    return inner;
}

fn is_empty(span: Span) bool {
    assert(span.length <= std.math.maxInt(u32) - span.offset);

    const result = span.offset == 0 and span.length == 0;

    if (result) assert(span.end() == 0);
    if (span.length > 0) assert(!result);

    return result;
}

fn module_of(tree: *const TreeType(Kind)) ModuleKind {
    const roles = comptime roles_of();

    assert(tree.count() == tree.slice().len);

    for (tree.slice(), 0..) |node, index| {
        if (index == 0) continue;
        if (node.parent != 0) continue;

        switch (roles[@backingInt(node.kind)]) {
            .export_statement, .import_statement => return .module,
            else => {},
        }
    }

    assert(tree.count() < std.math.maxInt(u32));

    return .script;
}

fn names_a_member(role: Role) bool {
    const result = role == .property_identifier or role == .string_node;

    if (role == .other) assert(!result);
    if (role == .identifier_node) assert(!result);

    return result;
}

pub fn role_of_kind(kind: Kind) Role {
    const roles = comptime roles_of();

    comptime assert(roles.len == @typeInfo(Kind).@"enum".field_names.len);
    assert(@backingInt(kind) < roles.len);

    return roles[@backingInt(kind)];
}

fn roles_of() [@typeInfo(Kind).@"enum".field_names.len]Role {
    const pairs = &role_pairs;
    var roles: [@typeInfo(Kind).@"enum".field_names.len]Role = @splat(.other);

    @setEvalBranchQuota(1 << 16);

    for (pairs) |pair| {
        assert(roles[@backingInt(pair.kind)] == .other);

        roles[@backingInt(pair.kind)] = pair.role;
    }

    assert(roles[0] == .other);

    return roles;
}

fn scope_kind_of(role: Role) ?ScopeKind {
    const kind: ?ScopeKind = switch (role) {
        .arrow_function, .call_signature, .class_static_block, .function_declaration => .function,
        .function_expression, .function_signature, .function_type => .function,
        .method_definition, .method_signature, .namespace => .function,
        .catch_clause => .@"catch",
        .class, .class_declaration => .class,
        .conditional_type, .enum_declaration, .for_in_statement, .for_statement => .block,
        .index_signature, .interface_declaration, .statement_block, .switch_body => .block,
        .type_alias_declaration => .block,
        .with_statement => .with,
        else => null,
    };

    if (kind) |held| assert(!held.is_root());
    if (role == .other) assert(kind == null);

    return kind;
}

fn signs(role: Role) bool {
    const result = switch (role) {
        .call_signature, .function_signature, .function_type, .method_signature => true,
        else => false,
    };

    if (result) assert(scope_kind_of(role).? == .function);
    if (role == .function_declaration) assert(!result);

    return result;
}

fn standing_declared(role: Role, position: u32) ?Standing {
    const head: Standing = if (position == 0) .bound else .load;

    const standing: ?Standing = switch (role) {
        .formal_parameters, .parameter => .bound,
        .catch_clause, .class, .class_declaration, .enum_declaration => head,
        .function_declaration, .function_expression, .function_signature => head,
        .infer_type, .interface_declaration, .mapped_type_clause, .namespace => head,
        .type_alias_declaration, .type_parameter, .variable_declarator => head,
        .import_alias, .import_require => head,
        .import_clause, .import_specifier, .named_imports, .namespace_import => .bound,
        else => null,
    };

    if (role == .other) assert(standing == null);
    if (standing) |held| assert(held == .bound or held == .load);

    return standing;
}

fn standing_in(role: Role, position: u32) ?Standing {
    assert(position <= position_last);

    if (standing_declared(role, position)) |held| return held;

    const head = position == 0;

    const standing: ?Standing = switch (role) {
        .array_pattern, .object_pattern, .rest_pattern, .export_clause => null,
        .parenthesized_expression => null,
        .as_expression, .non_null_expression, .satisfies_expression => if (head) null else .load,
        .type_assertion => if (position == 1) null else .load,
        .assignment_pattern, .object_assignment_pattern => if (head) null else .load,
        .pair_pattern => if (position == 1) null else .skip,
        .export_specifier, .nested_type => if (head) null else .skip,
        .index_signature => if (head) .skip else .load,
        .jsx_namespace_name, .namespace_export, .labeled_statement => .skip,
        .assignment_expression => if (head) .store else .load,
        .augmented_assignment => if (head) .update else .load,
        .update_expression => .update,
        .arrow_function => if (head) .bound else .load,
        else => .load,
    };

    if (role == .other) assert(standing.? == .load);
    if (role == .export_clause) assert(standing == null);

    return standing;
}

test "the scope chain runs block then function then the root" {
    var fixture: Fixture = undefined;

    try fixture.init(source_chain);
    defer fixture.deinit();

    const scopes = fixture.semantic.scope_slice();

    try std.testing.expectEqual(4, scopes.len);
    try std.testing.expectEqual(ScopeKind.global, scopes[0].kind);
    try std.testing.expectEqual(none, scopes[0].parent);
    try std.testing.expectEqual(ScopeKind.function, scopes[1].kind);
    try std.testing.expectEqual(0, scopes[1].parent);
    try std.testing.expectEqual(ScopeKind.block, scopes[2].kind);
    try std.testing.expectEqual(1, scopes[2].parent);
    try std.testing.expectEqual(ScopeKind.block, scopes[3].kind);
    try std.testing.expectEqual(2, scopes[3].parent);
    try std.testing.expectEqual(Resolution{ .bound = 0 }, fixture.resolution_of("outer", 0));
    try std.testing.expectEqual(Resolution{ .bound = 2 }, fixture.resolution_of("held", 0));
    try std.testing.expectEqual(Resolution{ .bound = 3 }, fixture.resolution_of("inner", 0));
}

const Expected = struct {
    kind: BindingKind,
    name: []const u8,
    scope: u32,
};

const ExpectedReference = struct {
    name: []const u8,
    resolution: Resolution,
};

const FixtureOptions = struct {
    dialect: Dialect = .javascript,
    module: ?ModuleKind = null,
};

const Found = struct {
    binding: Binding,
    index: u32,
};

const Fixture = struct {
    semantic: Semantic,
    source: []const u8,

    fn init(fixture: *Fixture, source: []const u8) !void {
        assert(source.len > 0);
        assert(source.len < fixture_token_count_max);

        try fixture.init_with(source, .{ .dialect = .javascript, .module = null });
    }

    fn init_with(fixture: *Fixture, source: []const u8, options: FixtureOptions) !void {
        assert(source.len > 0);
        assert(source.len < fixture_token_count_max);
        assert(@backingInt(options.dialect) < @typeInfo(Dialect).@"enum".field_names.len);

        try fixture.semantic.init(std.testing.allocator, &fixture_limits);
        errdefer fixture.semantic.deinit(std.testing.allocator);

        fixture.source = source;

        try fixture.parse(options.dialect, options.module);
    }

    fn deinit(fixture: *Fixture) void {
        assert(fixture.source.len > 0);
        assert(fixture.semantic.heads.full());

        fixture.semantic.deinit(std.testing.allocator);
        fixture.* = undefined;
    }

    fn parse(fixture: *Fixture, dialect: Dialect, module: ?ModuleKind) !void {
        const gpa = std.testing.allocator;
        const source = fixture.source;

        assert(source.len > 0);
        assert(fixture.semantic.count() == 0);

        var tokens: Tokens = try .init(gpa, fixture_token_count_max);
        defer tokens.deinit(gpa);

        var raw: ArrayType(Kind) = try .init(gpa, fixture_token_count_max);
        defer raw.deinit(gpa);

        var events: EventsType(Kind) = undefined;

        try events.init(gpa, fixture_event_count_max);
        defer events.deinit(gpa);

        var tree: TreeType(Kind) = try .init(gpa, .{
            .diagnostic_count_max = 1 << 8,
            .node_count_max = fixture_token_count_max,
        });

        defer tree.deinit(gpa);

        const parser = try gpa.create(Parser);
        defer gpa.destroy(parser);

        try lex(source, &tokens, dialect);
        try raw_of(Kind, tokens.slice(), &raw);

        const parsed = parser.build(
            source,
            tokens.slice(),
            raw.const_slice(),
            &events,
            &tree,
            .{ .dialect = dialect, .goal = .module },
        );

        try std.testing.expectEqual(.complete, parsed);

        const built = fixture.semantic.build(
            source,
            tokens.slice(),
            raw.const_slice(),
            &tree,
            &.{ .globals = &globals_test, .module = module, .typed = dialect.typed() },
        );

        try std.testing.expectEqual(.complete, built);
    }

    fn text_of(fixture: *const Fixture, span: Span) []const u8 {
        assert(span.end() <= fixture.source.len);
        assert(fixture.source.len > 0);

        return span.text(fixture.source);
    }

    fn field_of(fixture: *const Fixture, span: Span) []const u8 {
        assert(span.end() <= fixture.source.len);
        assert(fixture.source.len > 0);

        if (is_empty(span)) return ".";
        return fixture.text_of(span);
    }

    fn binding_at(fixture: *const Fixture, name: []const u8, nth: u32) !Found {
        var seen: u32 = 0;

        assert(name.len > 0);
        assert(fixture.semantic.scopes.count() > 0);

        for (fixture.semantic.binding_slice(), 0..) |held, index| {
            if (!std.mem.eql(u8, fixture.text_of(held.name), name)) continue;
            if (seen == nth) return .{ .binding = held, .index = @intCast(index) };

            seen += 1;
        }

        return error.TestUnexpectedResult;
    }

    fn expect_reference_bound(
        fixture: *const Fixture,
        name: []const u8,
        options: struct { nth: u32, target: u32 },
    ) !void {
        assert(name.len > 0);
        assert(options.target < fixture.semantic.count());

        const reference = try fixture.reference_of(name, options.nth);

        try std.testing.expectEqual(Resolution{ .bound = options.target }, reference.resolution);
    }

    fn reference_of(fixture: *const Fixture, name: []const u8, nth: u32) !Reference {
        var seen: u32 = 0;

        assert(name.len > 0);
        assert(fixture.semantic.scopes.count() > 0);

        for (fixture.semantic.reference_slice()) |held| {
            if (!std.mem.eql(u8, fixture.text_of(held.name), name)) continue;
            if (seen == nth) return held;

            seen += 1;
        }

        return error.TestUnexpectedResult;
    }

    fn resolution_of(fixture: *const Fixture, name: []const u8, nth: u32) Resolution {
        assert(name.len > 0);
        assert(fixture.semantic.scopes.count() > 0);
        assert(nth < none);

        const reference = fixture.reference_of(name, nth) catch |err| switch (err) {
            error.TestUnexpectedResult => return .unresolved,
        };

        return reference.resolution;
    }

    fn scope_kind_of_binding(fixture: *const Fixture, binding: *const Binding) ScopeKind {
        assert(binding.scope < fixture.semantic.scopes.count());
        assert(binding.name.end() <= fixture.source.len);

        return fixture.semantic.scopes.get(binding.scope).kind;
    }

    fn expect_bindings(fixture: *const Fixture, expected: []const Expected) !void {
        const bindings = fixture.semantic.binding_slice();

        assert(expected.len > 0);
        assert(bindings.len == fixture.semantic.count());

        try std.testing.expectEqual(expected.len, bindings.len);

        for (expected, bindings) |want, held| {
            try std.testing.expectEqual(want.kind, held.kind);
            try std.testing.expectEqualStrings(want.name, fixture.text_of(held.name));
            try std.testing.expectEqual(want.scope, held.scope);
        }
    }

    fn expect_references(fixture: *const Fixture, expected: []const ExpectedReference) !void {
        const references = fixture.semantic.reference_slice();

        assert(expected.len > 0);
        assert(references.len <= fixture.semantic.references.capacity());

        try std.testing.expectEqual(expected.len, references.len);

        for (expected, references) |want, held| {
            try std.testing.expectEqualStrings(want.name, fixture.text_of(held.name));
            try std.testing.expectEqual(want.resolution, held.resolution);
        }
    }

    fn expect_facts(fixture: *const Fixture, expected: []const []const u8) !void {
        const facts = fixture.semantic.fact_slice();
        var buffer: [256]u8 = undefined;

        assert(expected.len > 0);
        assert(facts.len <= fixture.semantic.facts.items.capacity());

        try std.testing.expectEqual(expected.len, facts.len);

        for (expected, facts) |want, fact| {
            const line = try std.mem.print(&buffer, "{s} {s} {s} {s}", .{
                @tagName(fact.kind),
                fixture.field_of(fact.local),
                fixture.field_of(fact.remote),
                fixture.field_of(fact.specifier),
            });

            try std.testing.expectEqualStrings(want, line);
        }
    }
};

test "a function declaration hoists and an expression names only itself" {
    var fixture: Fixture = undefined;

    try fixture.init(source_functions);
    defer fixture.deinit();

    const call = try fixture.binding_at("call", 0);
    const named = try fixture.binding_at("named", 0);

    try std.testing.expectEqual(BindingKind.function, call.binding.kind);
    try std.testing.expect(call.binding.kind.hoists());
    try std.testing.expectEqual(0, call.binding.scope);

    try std.testing.expectEqual(
        Resolution{ .bound = call.index },
        fixture.resolution_of("call", 0),
    );

    try std.testing.expect(named.binding.scope != 0);
    try std.testing.expectEqual(.unresolved, fixture.resolution_of("named", 0));

    try std.testing.expectEqual(
        Resolution{ .bound = named.index },
        fixture.resolution_of("named", 1),
    );
}

test "a named function expression keeps its name in a scope above its body" {
    var fixture: Fixture = undefined;

    try fixture.init(source_named);
    defer fixture.deinit();

    const name = try fixture.binding_at("range", 0);
    const shadow = try fixture.binding_at("range", 1);

    try std.testing.expectEqual(.function_name, fixture.scope_kind_of_binding(&name.binding));
    try std.testing.expectEqual(.function, fixture.scope_kind_of_binding(&shadow.binding));
    try std.testing.expectEqual(none, shadow.binding.name_previous);

    try std.testing.expectEqual(
        fixture.semantic.scope_at(shadow.binding.scope).parent,
        name.binding.scope,
    );

    try std.testing.expectEqual(
        Resolution{ .bound = shadow.index },
        fixture.resolution_of("range", 0),
    );

    const parameter = try fixture.binding_at("inner", 1);

    try std.testing.expectEqual(
        Resolution{ .bound = parameter.index },
        fixture.resolution_of("inner", 0),
    );

    const recur = try fixture.binding_at("recur", 0);

    try std.testing.expectEqual(
        Resolution{ .bound = recur.index },
        fixture.resolution_of("recur", 0),
    );
}

test "a var climbs past a block and merges with the var before it" {
    var fixture: Fixture = undefined;

    try fixture.init(source_variable);
    defer fixture.deinit();

    const first = try fixture.binding_at("held", 0);
    const second = try fixture.binding_at("held", 1);

    try std.testing.expectEqual(first.binding.scope, second.binding.scope);
    try std.testing.expect(first.binding.kind.hoists());
    try std.testing.expect(second.binding.kind.hoists());
    try std.testing.expectEqual(first.index, second.binding.name_previous);
    try std.testing.expectEqual(.function, fixture.scope_kind_of_binding(&first.binding));

    const climbed = try fixture.binding_at("inner", 0);

    try std.testing.expectEqual(
        Resolution{ .bound = climbed.index },
        fixture.resolution_of("inner", 0),
    );
}

test "a lexical binding carries a dead zone and a redeclaration chains" {
    var fixture: Fixture = undefined;

    try fixture.init(source_lexical);
    defer fixture.deinit();

    const early = try fixture.binding_at("late", 0);
    const second = try fixture.binding_at("late", 1);
    const held = try fixture.reference_of("late", 0);
    const shape = try fixture.binding_at("Shape", 0);
    const redeclared = try fixture.binding_at("Shape", 2);

    try std.testing.expect(early.binding.dead_zone_end != none);
    try std.testing.expectEqual(early.index, second.binding.name_previous);
    try std.testing.expect(held.dead_zone);
    try std.testing.expect(held.resolution == .bound);
    try std.testing.expectEqual(shape.index, redeclared.binding.name_previous);
    try std.testing.expect(redeclared.binding.dead_zone_end != none);
}

test "a parameter binds in the function and a default reads only the ones before it" {
    var fixture: Fixture = undefined;

    try fixture.init(source_parameters);
    defer fixture.deinit();

    const first = try fixture.binding_at("first", 0);

    try std.testing.expectEqual(BindingKind.parameter, first.binding.kind);
    try std.testing.expectEqual(.function, fixture.scope_kind_of_binding(&first.binding));

    try std.testing.expectEqual(
        Resolution{ .bound = first.index },
        fixture.resolution_of("first", 0),
    );

    try std.testing.expectEqual(.unresolved, fixture.resolution_of("body", 0));
}

test "a signature resolves past the declarations its body hoists" {
    var fixture: Fixture = undefined;

    try fixture.init_with(source_signatures, .{ .dialect = .typescript });
    defer fixture.deinit();

    const outer = try fixture.binding_at("held", 0);
    const inner = try fixture.binding_at("held", 1);

    try std.testing.expectEqual(BindingKind.variable, inner.binding.kind);
    try std.testing.expectEqual(.function, fixture.scope_kind_of_binding(&inner.binding));

    try std.testing.expectEqual(
        Resolution{ .bound = outer.index },
        fixture.resolution_of("held", 0),
    );

    try std.testing.expectEqual(
        Resolution{ .bound = inner.index },
        fixture.resolution_of("held", 1),
    );

    try std.testing.expectEqual(.unresolved, fixture.resolution_of("named", 0));

    const named = try fixture.binding_at("named", 0);

    try std.testing.expectEqual(
        Resolution{ .bound = named.index },
        fixture.resolution_of("named", 1),
    );
}

test "a default reads a parameter written after it inside that parameter's dead zone" {
    var fixture: Fixture = undefined;

    try fixture.init(source_forward);
    defer fixture.deinit();

    const first = try fixture.binding_at("first", 0);
    const second = try fixture.binding_at("second", 0);
    const early = try fixture.reference_of("second", 0);
    const late = try fixture.reference_of("first", 0);

    try std.testing.expectEqual(BindingKind.parameter, second.binding.kind);
    try std.testing.expectEqual(Resolution{ .bound = second.index }, early.resolution);
    try std.testing.expect(early.dead_zone);
    try std.testing.expectEqual(Resolution{ .bound = first.index }, late.resolution);
    try std.testing.expect(!late.dead_zone);
}

test "a decorator on a method parameter resolves outside the method" {
    var fixture: Fixture = undefined;

    try fixture.init_with(source_decorated, .{ .dialect = .typescript });
    defer fixture.deinit();

    const token = try fixture.binding_at("token", 0);
    const property = try fixture.binding_at("token", 1);

    try std.testing.expectEqual(BindingKind.@"const", token.binding.kind);
    try std.testing.expectEqual(BindingKind.parameter_property, property.binding.kind);

    try std.testing.expectEqual(
        Resolution{ .bound = token.index },
        fixture.resolution_of("token", 0),
    );

    try std.testing.expectEqual(.unresolved, fixture.resolution_of("first", 0));
}

test "an exported overload signature is an export of its own" {
    var fixture: Fixture = undefined;

    try fixture.init_with(source_overloads, .{ .dialect = .typescript });
    defer fixture.deinit();

    try fixture.expect_facts(&.{
        "export_named f f .",
        "export_named f f .",
        "export_named g g .",
    });
}

test "a catch parameter binds in its own scope and a var climbs past it" {
    var fixture: Fixture = undefined;

    try fixture.init(source_catch);
    defer fixture.deinit();

    const held = try fixture.binding_at("held", 0);
    const climbed = try fixture.binding_at("climbed", 0);

    try std.testing.expectEqual(BindingKind.catch_parameter, held.binding.kind);
    try std.testing.expectEqual(.@"catch", fixture.scope_kind_of_binding(&held.binding));

    try std.testing.expectEqual(
        Resolution{ .bound = held.index },
        fixture.resolution_of("held", 0),
    );

    try std.testing.expectEqual(.function, fixture.scope_kind_of_binding(&climbed.binding));

    try std.testing.expectEqual(
        Resolution{ .bound = climbed.index },
        fixture.resolution_of("climbed", 0),
    );
}

test "a method name is a property and a class expression names itself" {
    var fixture: Fixture = undefined;

    try fixture.init(source_classes);
    defer fixture.deinit();

    const named = try fixture.binding_at("Named", 0);

    try std.testing.expectError(error.TestUnexpectedResult, fixture.binding_at("area", 0));
    try std.testing.expectError(error.TestUnexpectedResult, fixture.binding_at("other", 0));
    try std.testing.expectEqual(.class, fixture.scope_kind_of_binding(&named.binding));

    try std.testing.expectEqual(
        Resolution{ .bound = named.index },
        fixture.resolution_of("Named", 0),
    );

    try std.testing.expectEqual(.unresolved, fixture.resolution_of("Named", 1));
}

test "an arrow owns no arguments and reads the function around it" {
    var fixture: Fixture = undefined;

    try fixture.init(source_arrows);
    defer fixture.deinit();

    const held = try fixture.reference_of("arguments", 0);
    const scope = fixture.semantic.scopes.get(held.scope);
    const owner = function_scope_of(&fixture.semantic, held.scope).?;

    try std.testing.expect(scope.extension.arrow);
    try std.testing.expectEqual(ScopeKind.function, scope.kind);
    try std.testing.expect(owner != held.scope);
    try std.testing.expect(!fixture.semantic.scopes.get(owner).extension.arrow);
}

test "a with statement and an eval call degrade a failed load to maybe" {
    var fixture: Fixture = undefined;

    try fixture.init(source_dynamic);
    defer fixture.deinit();

    try std.testing.expectEqual(.maybe, fixture.resolution_of("missing", 0));
    try std.testing.expectEqual(.maybe, fixture.resolution_of("absent", 0));
    try std.testing.expectEqual(.unresolved, fixture.resolution_of("elsewhere", 0));
}

test "an export reads its local and a reexport reads none" {
    var fixture: Fixture = undefined;

    try fixture.init(source_exports);
    defer fixture.deinit();

    const local = try fixture.binding_at("local", 0);

    try fixture.expect_references(&.{
        .{ .name = "local", .resolution = .{ .bound = local.index } },
        .{ .name = "local", .resolution = .{ .bound = local.index } },
    });

    try std.testing.expectEqual(ScopeKind.module, fixture.semantic.scope_at(0).kind);
}

test "an import binds each clause by its form" {
    var fixture: Fixture = undefined;

    try fixture.init(source_imports);
    defer fixture.deinit();

    try fixture.expect_bindings(&.{
        .{ .kind = .import_default, .name = "fallback", .scope = 0 },
        .{ .kind = .import_namespace, .name = "space", .scope = 0 },
        .{ .kind = .import, .name = "named", .scope = 0 },
        .{ .kind = .import, .name = "renamed", .scope = 0 },
        .{ .kind = .@"const", .name = "held", .scope = 0 },
    });
}

test "the module kind falls out of the syntax and the caller can override it" {
    var script: Fixture = undefined;

    try script.init("var held = 1;\n");
    defer script.deinit();

    var module: Fixture = undefined;

    try module.init_with("var held = 1;\n", .{ .module = .module });
    defer module.deinit();

    try std.testing.expectEqual(ScopeKind.global, script.semantic.scopes.get(0).kind);
    try std.testing.expectEqual(ScopeKind.module, module.semantic.scopes.get(0).kind);
}

test "the module facts name every form the source writes" {
    var fixture: Fixture = undefined;

    try fixture.init(source_facts);
    defer fixture.deinit();

    try fixture.expect_facts(&.{
        "import_default fallback . ./one",
        "import_namespace space . two",
        "import_named named named ./three/four",
        "import_named renamed aliased ./three/four",
        "import_side_effect . . ./side-effect",
        "import_default required . ./five",
        "import_side_effect . . ./six",
        "export_named first first .",
        "export_named second second .",
        "export_named Third Third .",
        "export_named first first .",
        "export_named second alias .",
        "export_default first . .",
        "export_all . . ./seven",
        "export_all bundle . ./eight",
        "reexport remote remote ./nine",
        "reexport renamedRemote other ./nine",
    });
}

test "every javascript specifier slices back to the text the source wrote" {
    var fixture: Fixture = undefined;

    try fixture.init(source_facts);
    defer fixture.deinit();

    var buffer: [256]u8 = undefined;
    var compared: u32 = 0;

    for (fixture.semantic.fact_slice()) |fact| {
        if (is_empty(fact.specifier)) continue;

        const quoted = try std.mem.print(&buffer, "\"{s}\"", .{fixture.text_of(fact.specifier)});

        try std.testing.expect(std.mem.find(u8, fixture.source, quoted) != null);

        compared += 1;
    }

    try std.testing.expect(compared > 6);
}

test "a binding a fact names carries the name the fact carries" {
    var fixture: Fixture = undefined;

    try fixture.init(source_facts);
    defer fixture.deinit();

    var compared: u32 = 0;

    for (fixture.semantic.fact_slice()) |fact| {
        const binding = fact.binding.unwrap() orelse continue;
        const held = fixture.semantic.at(binding);

        try std.testing.expectEqualStrings(fixture.text_of(held.name), fixture.text_of(fact.local));

        compared += 1;
    }

    try std.testing.expect(compared > 6);
}

test "a declaration merge chains both bindings" {
    var fixture: Fixture = undefined;

    try fixture.init_with(source_merges, .{ .dialect = .typescript });
    defer fixture.deinit();

    const first = try fixture.binding_at("Shape", 0);
    const second = try fixture.binding_at("Shape", 1);
    const class = try fixture.binding_at("Widget", 0);
    const own = try fixture.binding_at("Widget", 1);

    try std.testing.expectEqual(first.index, second.binding.name_previous);
    try std.testing.expectEqual(BindingKind.class, class.binding.kind);
    try std.testing.expectEqual(BindingKind.class, own.binding.kind);
    try std.testing.expect(own.binding.scope != class.binding.scope);
    try std.testing.expectEqual(none, own.binding.name_previous);

    const interface = try fixture.binding_at("Widget", 2);

    try std.testing.expectEqual(BindingKind.interface, interface.binding.kind);
    try std.testing.expectEqual(class.index, interface.binding.name_previous);

    const function = try fixture.binding_at("overload", 0);
    const namespace = try fixture.binding_at("overload", 1);

    try std.testing.expectEqual(BindingKind.function, function.binding.kind);
    try std.testing.expectEqual(BindingKind.namespace, namespace.binding.kind);
    try std.testing.expectEqual(function.index, namespace.binding.name_previous);
}

test "a type alias binds in the type space alone and a type only import in both" {
    var fixture: Fixture = undefined;

    try fixture.init_with(source_namespaces, .{ .dialect = .typescript });
    defer fixture.deinit();

    const alias = try fixture.binding_at("Alias", 0);
    const colour = try fixture.binding_at("Colour", 0);

    try std.testing.expectEqual(Namespace.type, alias.binding.namespace);
    try std.testing.expect(!alias.binding.kind.binds_in(.value));

    try std.testing.expectEqual(
        Resolution{ .bound = alias.index },
        fixture.resolution_of("Alias", 0),
    );

    try std.testing.expect(colour.binding.kind.binds_in(.type));
    try std.testing.expect(colour.binding.kind.binds_in(.value));

    try std.testing.expectEqual(
        Resolution{ .bound = colour.index },
        fixture.resolution_of("Colour", 0),
    );

    try std.testing.expectEqual(
        Resolution{ .bound = colour.index },
        fixture.resolution_of("Colour", 1),
    );

    const remote = try fixture.binding_at("Remote", 0);

    try std.testing.expectEqual(BindingKind.import_type, remote.binding.kind);
    try std.testing.expect(remote.binding.kind.binds_in(.type));
    try std.testing.expect(remote.binding.kind.binds_in(.value));

    try std.testing.expectEqual(
        Resolution{ .bound = remote.index },
        fixture.resolution_of("Remote", 0),
    );

    try std.testing.expectEqual(
        Resolution{ .bound = remote.index },
        fixture.resolution_of("Remote", 1),
    );
}

test "a type parameter binds beside the declaration that opens it" {
    var fixture: Fixture = undefined;

    try fixture.init_with(source_generics, .{ .dialect = .typescript });
    defer fixture.deinit();

    const held = try fixture.binding_at("Held", 0);
    const inner = try fixture.binding_at("Inner", 0);

    try std.testing.expectEqual(BindingKind.type_parameter, held.binding.kind);
    try std.testing.expectEqual(.function, fixture.scope_kind_of_binding(&held.binding));

    try std.testing.expectEqual(
        Resolution{ .bound = held.index },
        fixture.resolution_of("Held", 0),
    );

    try std.testing.expectEqual(.unresolved, fixture.resolution_of("Held", 2));

    try std.testing.expectEqual(
        Resolution{ .bound = inner.index },
        fixture.resolution_of("Inner", 0),
    );
}

test "a variance modifier leaves a type parameter its own name" {
    var fixture: Fixture = undefined;
    const source = "interface O<out Shape, in A, const B> {}\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    try fixture.expect_bindings(&.{
        .{ .kind = .interface, .name = "O", .scope = 0 },
        .{ .kind = .type_parameter, .name = "Shape", .scope = 1 },
        .{ .kind = .type_parameter, .name = "A", .scope = 1 },
        .{ .kind = .type_parameter, .name = "B", .scope = 1 },
    });
}

test "a type parameter may itself be named out" {
    var fixture: Fixture = undefined;

    try fixture.init_with("type Q<out> = out;\n", .{ .dialect = .typescript });
    defer fixture.deinit();

    const held = try fixture.binding_at("out", 0);

    try std.testing.expectEqual(BindingKind.type_parameter, held.binding.kind);
    try std.testing.expectEqual(Resolution{ .bound = held.index }, fixture.resolution_of("out", 0));
}

test "a signature declares its parameters inside its own scope" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\type F = (k: string) => void;
        \\interface I { m(k: number): void; (k: number): void }
        \\declare function h(k: number): void;
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    var parameters: u32 = 0;

    for (fixture.semantic.binding_slice()) |held| {
        if (held.kind != .parameter) continue;

        try std.testing.expectEqualStrings("k", fixture.text_of(held.name));
        try std.testing.expectEqual(.function, fixture.scope_kind_of_binding(&held));

        parameters += 1;
    }

    try std.testing.expectEqual(4, parameters);
}

test "a parameter carrying a member modifier declares a field" {
    var fixture: Fixture = undefined;

    const source = "class C extends B { constructor(readonly cfg: T, private x: U, " ++
        "override span: V, plain: W) { super(); } }\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    const cfg = try fixture.binding_at("cfg", 0);
    const x = try fixture.binding_at("x", 0);
    const span = try fixture.binding_at("span", 0);
    const plain = try fixture.binding_at("plain", 0);

    try std.testing.expectEqual(BindingKind.parameter_property, cfg.binding.kind);
    try std.testing.expectEqual(BindingKind.parameter_property, x.binding.kind);
    try std.testing.expectEqual(BindingKind.parameter_property, span.binding.kind);
    try std.testing.expectEqual(BindingKind.parameter, plain.binding.kind);
}

test "a pattern binds its names in the order the source writes them" {
    var fixture: Fixture = undefined;

    try fixture.init("function f([first, second], { third }) {}\n");
    defer fixture.deinit();

    try fixture.expect_bindings(&.{
        .{ .kind = .function, .name = "f", .scope = 0 },
        .{ .kind = .parameter, .name = "first", .scope = 1 },
        .{ .kind = .parameter, .name = "second", .scope = 1 },
        .{ .kind = .parameter, .name = "third", .scope = 1 },
    });
}

test "a parameter carries the position it stands at" {
    var fixture: Fixture = undefined;

    try fixture.init("function f(first, [second, third]) {}\n");
    defer fixture.deinit();

    const first = try fixture.binding_at("first", 0);
    const second = try fixture.binding_at("second", 0);
    const third = try fixture.binding_at("third", 0);
    const named = try fixture.binding_at("f", 0);

    try std.testing.expectEqual(0, first.binding.extension.parameter);
    try std.testing.expectEqual(1, second.binding.extension.parameter);
    try std.testing.expectEqual(1, third.binding.extension.parameter);
    try std.testing.expectEqual(parameter_none, named.binding.extension.parameter);
}

test "a javascript binding kind maps onto the shared class" {
    var fixture: Fixture = undefined;
    const source = "class Store {\n    constructor(private held) {}\n}\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    const held = try fixture.binding_at("held", 0);
    const row = fixture.semantic.row(held.index);
    const scope = fixture.semantic.scope_row(held.binding.scope);

    try std.testing.expectEqual(BindingClass.field, row.class);
    try std.testing.expectEqual(held.binding.node, row.node);
    try std.testing.expectEqual(BindingClass.field, Rules.class_of(.parameter_property));
    try std.testing.expectEqual(ScopeClass.block, Rules.scope_class_of(.with));
    try std.testing.expectEqual(ScopeClass.function, scope.class);
    try std.testing.expectEqual(null, fixture.semantic.scope_row(0).parent);
}

test "a built in jsx tag looks for no declaration" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\import Comp from "m";
        \\const held = <div><Comp /><foo-bar /></div>;
        \\
    , .{ .dialect = .tsx });

    defer fixture.deinit();

    const comp = try fixture.binding_at("Comp", 0);

    try fixture.expect_references(&.{
        .{ .name = "Comp", .resolution = .{ .bound = comp.index } },
    });
}

test "a jsx component reads at its opening and its closing tag" {
    var fixture: Fixture = undefined;

    try fixture.init_with("const held = <Ns.T>text</Ns.T>;\n", .{ .dialect = .tsx });
    defer fixture.deinit();

    try fixture.expect_references(&.{
        .{ .name = "Ns", .resolution = .unresolved },
        .{ .name = "Ns", .resolution = .unresolved },
    });
}

test "an inline type specifier types only its own import" {
    var fixture: Fixture = undefined;
    const source = "import { type A, b, type C, d } from \"m\";\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    try fixture.expect_bindings(&.{
        .{ .kind = .import_type, .name = "A", .scope = 0 },
        .{ .kind = .import, .name = "b", .scope = 0 },
        .{ .kind = .import_type, .name = "C", .scope = 0 },
        .{ .kind = .import, .name = "d", .scope = 0 },
    });
}

test "an import named type is not a type only import" {
    var fixture: Fixture = undefined;
    const source = "import type from \"m\";\nimport { type as held } from \"m\";\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    try fixture.expect_bindings(&.{
        .{ .kind = .import_default, .name = "type", .scope = 0 },
        .{ .kind = .import, .name = "held", .scope = 0 },
    });
}

test "an import equals binds the name it writes" {
    var fixture: Fixture = undefined;
    const source = "import held = require(\"m\");\nimport alias = A.B;\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    try fixture.expect_bindings(&.{
        .{ .kind = .import, .name = "held", .scope = 0 },
        .{ .kind = .import, .name = "alias", .scope = 0 },
    });

    try fixture.expect_facts(&.{"import_namespace held . m"});
}

test "an exported pattern hands out every name it binds" {
    var fixture: Fixture = undefined;

    try fixture.init("export const { first, second: [third] } = held;\n");
    defer fixture.deinit();

    try fixture.expect_facts(&.{ "export_named first first .", "export_named third third ." });
}

test "an export clause reaches either space and names no alias" {
    var fixture: Fixture = undefined;
    const source = "interface Held {}\nexport { Held, Held as other };\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    const held = try fixture.binding_at("Held", 0);

    try fixture.expect_references(&.{
        .{ .name = "Held", .resolution = .{ .bound = held.index } },
        .{ .name = "Held", .resolution = .{ .bound = held.index } },
    });
}

test "an infer binds for the conditional type that holds it" {
    var fixture: Fixture = undefined;
    const source = "type J<T> = T extends (k: infer Held) => void ? Held : never;\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    const held = try fixture.binding_at("Held", 0);

    try std.testing.expectEqual(BindingKind.type_parameter, held.binding.kind);

    try std.testing.expectEqual(
        Resolution{ .bound = held.index },
        fixture.resolution_of("Held", 0),
    );
}

test "an infer under a mapped type or an index signature binds for the conditional type" {
    const sources = [_][]const u8{
        "type B<A, Key extends 'q'> = A extends { [K in Key]: infer Q } ? Q : never;\n",
        "type C<A> = A extends { [k: string]: infer Q } ? Q : never;\n",
        "type D<A> = A extends { [K in keyof A]: (x: infer Q) => void } ? Q : never;\n",
    };

    for (sources) |source| {
        var fixture: Fixture = undefined;

        try fixture.init_with(source, .{ .dialect = .typescript });
        defer fixture.deinit();

        const held = try fixture.binding_at("Q", 0);

        try std.testing.expectEqual(BindingKind.type_parameter, held.binding.kind);

        try std.testing.expectEqual(
            Resolution{ .bound = held.index },
            fixture.resolution_of("Q", 0),
        );
    }

    var fixture: Fixture = undefined;
    const source = "type E<A> = A extends { [K in keyof A]: infer Q } ? 1 : Q;\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    try std.testing.expectEqual(Resolution.unresolved, fixture.resolution_of("Q", 0));
}

test "a type predicate binds to its signature parameter and an index signature names nothing" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\type P = (k: unknown) => k is string;
        \\interface I { [key: string]: unknown }
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    const k = try fixture.binding_at("k", 0);

    try std.testing.expectEqual(BindingKind.parameter, k.binding.kind);
    try fixture.expect_references(&.{.{ .name = "k", .resolution = .{ .bound = k.index } }});
}

test "a dotted type name reads only its qualifier" {
    var fixture: Fixture = undefined;
    const source = "import type { Ns } from \"m\";\ntype A = Ns.Props;\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    const ns = try fixture.binding_at("Ns", 0);

    try fixture.expect_references(&.{.{ .name = "Ns", .resolution = .{ .bound = ns.index } }});
}

test "a typeof in the type space reaches a type only import" {
    var fixture: Fixture = undefined;
    const source = "import type { held } from \"m\";\ntype A = typeof held;\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    const binding = try fixture.binding_at("held", 0);

    try std.testing.expectEqual(
        Resolution{ .bound = binding.index },
        fixture.resolution_of("held", 0),
    );

    try std.testing.expectEqual(Namespace.query, (try fixture.reference_of("held", 0)).namespace);
}

test "a typeof with type arguments queries the value it instantiates" {
    var fixture: Fixture = undefined;

    const source = "const held = <T>(value: T) => value;\n" ++
        "type A = typeof held<string>;\n" ++
        "type B = typeof Math.max<number>;\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    const binding = try fixture.binding_at("held", 0);

    try std.testing.expectEqual(
        Resolution{ .bound = binding.index },
        fixture.resolution_of("held", 0),
    );

    try std.testing.expectEqual(Namespace.query, (try fixture.reference_of("held", 0)).namespace);
    try std.testing.expectEqual(Namespace.query, (try fixture.reference_of("Math", 0)).namespace);
}

test "an ambient module opens a scope of its own" {
    var fixture: Fixture = undefined;
    const source = "declare module \"m\" { interface Held { a: number } }\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    const held = try fixture.binding_at("Held", 0);
    const scope = fixture.semantic.scopes.get(held.binding.scope);

    try std.testing.expectEqual(ScopeKind.ambient, scope.kind);
    try std.testing.expectEqual(ScopeKind.global, fixture.semantic.scopes.get(scope.parent).kind);
}

test "a namespace written without declare opens a function scope" {
    var fixture: Fixture = undefined;
    const source = "namespace M { interface Held { a: number } }\n";

    try fixture.init_with(source, .{ .dialect = .typescript });
    defer fixture.deinit();

    const held = try fixture.binding_at("Held", 0);
    const scope = fixture.semantic.scopes.get(held.binding.scope);

    try std.testing.expectEqual(ScopeKind.function, scope.kind);
    try std.testing.expectEqual(ScopeKind.global, fixture.semantic.scopes.get(scope.parent).kind);
}

test "a name below a chain deeper than the scope bound still resolves" {
    const operands: [400][4]u8 = @splat(" | a".*);
    const members: [400][2]u8 = @splat(".b".*);

    const source = "const a = 1;\na" ++ std.mem.asBytes(&operands) ++ ";\na" ++
        std.mem.asBytes(&members) ++ ";\n";

    var fixture: Fixture = undefined;

    try fixture.init(source);
    defer fixture.deinit();

    const held = try fixture.binding_at("a", 0);
    const bound: Resolution = .{ .bound = held.index };

    try std.testing.expectEqual(bound, fixture.resolution_of("a", 0));
    try std.testing.expectEqual(bound, fixture.resolution_of("a", 400));
    try std.testing.expectEqual(bound, fixture.resolution_of("a", 401));
    try std.testing.expect(!(try fixture.reference_of("a", 0)).extension.positional);
}

test "a name in the default of a parameter is positional unless a function holds it" {
    var fixture: Fixture = undefined;

    try fixture.init("const a = 1;\nfunction f({ b = [a] }, c = () => a) {\n    return a;\n}\n");
    defer fixture.deinit();

    try std.testing.expect((try fixture.reference_of("a", 0)).extension.positional);
    try std.testing.expect(!(try fixture.reference_of("a", 1)).extension.positional);
    try std.testing.expect(!(try fixture.reference_of("a", 2)).extension.positional);
}

test "undefined in type position emits no reference while value and typeof undefined do" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\type T = undefined;
        \\let x: string | undefined;
        \\function f(v: unknown): v is undefined {
        \\    return v === undefined;
        \\}
        \\type U = typeof undefined;
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    const value_reference = try fixture.reference_of("undefined", 0);
    const query_reference = try fixture.reference_of("undefined", 1);

    try std.testing.expectEqual(Namespace.value, value_reference.namespace);
    try std.testing.expectEqual(Resolution.builtin, value_reference.resolution);
    try std.testing.expectEqual(Namespace.query, query_reference.namespace);
    try std.testing.expectEqual(Resolution.builtin, query_reference.resolution);
    try std.testing.expectError(error.TestUnexpectedResult, fixture.reference_of("undefined", 2));
}

test "bigint and intrinsic type aliases emit no reference while user intrinsic resolves" {
    var keyword: Fixture = undefined;

    try keyword.init_with(
        \\let a: bigint;
        \\type Upper<S extends string> = intrinsic;
        \\const bigint = 1;
        \\type Q = typeof bigint;
        \\const v = bigint;
        \\
    , .{ .dialect = .typescript });

    defer keyword.deinit();

    const value = try keyword.binding_at("bigint", 0);
    const query_reference = try keyword.reference_of("bigint", 0);
    const value_reference = try keyword.reference_of("bigint", 1);

    try std.testing.expectEqual(Namespace.query, query_reference.namespace);
    try std.testing.expectEqual(Resolution{ .bound = value.index }, query_reference.resolution);
    try std.testing.expectEqual(Namespace.value, value_reference.namespace);
    try std.testing.expectEqual(Resolution{ .bound = value.index }, value_reference.resolution);
    try std.testing.expectError(error.TestUnexpectedResult, keyword.reference_of("bigint", 2));
    try std.testing.expectError(error.TestUnexpectedResult, keyword.reference_of("intrinsic", 0));

    var user: Fixture = undefined;

    try user.init_with(
        \\type intrinsic = string;
        \\let x: intrinsic;
        \\type Union = intrinsic | number;
        \\
    , .{ .dialect = .typescript });

    defer user.deinit();

    const alias = try user.binding_at("intrinsic", 0);
    const bound: Resolution = .{ .bound = alias.index };

    try std.testing.expectEqual(bound, user.resolution_of("intrinsic", 0));
    try std.testing.expectEqual(bound, user.resolution_of("intrinsic", 1));
}

test "every signature form declares its parameters for type predicates and typeof" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\const shadowed = 1;
        \\type F = (shadowed: number) => typeof shadowed;
        \\type Ctor = new (ctorParam: string) => typeof ctorParam;
        \\declare function fn(fnParam: unknown): asserts fnParam is string;
        \\interface I {
        \\    (callParam: number): typeof callParam;
        \\    new (newParam: number): typeof newParam;
        \\    m(methParam: unknown): methParam is number;
        \\}
        \\abstract class A {
        \\    abstract m(absParam: unknown): absParam is string;
        \\}
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    const outer = try fixture.binding_at("shadowed", 0);
    const parameter = try fixture.binding_at("shadowed", 1);

    try std.testing.expect(outer.index != parameter.index);
    try std.testing.expectEqual(BindingKind.parameter, parameter.binding.kind);

    try std.testing.expectEqual(
        Resolution{ .bound = parameter.index },
        fixture.resolution_of("shadowed", 0),
    );

    const names = [_][]const u8{
        "ctorParam",
        "fnParam",
        "callParam",
        "newParam",
        "methParam",
        "absParam",
    };

    for (names) |name| {
        const held = try fixture.binding_at(name, 0);

        try std.testing.expectEqual(BindingKind.parameter, held.binding.kind);

        try std.testing.expectEqual(
            Resolution{ .bound = held.index },
            fixture.resolution_of(name, 0),
        );
    }
}

test "jsx namespaced names and this member tags emit no references" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\import Comp from "m";
        \\const url = "x";
        \\const a = <svg:path xml:lang="en" xlink:href={url} />;
        \\const b = <Foo:Bar>
        \\    <this.Baz />
        \\    <this.state.Item></this.state.Item>
        \\    <Comp />
        \\    <foo.Bar />
        \\</Foo:Bar>;
        \\
    , .{ .dialect = .tsx });

    defer fixture.deinit();

    const comp = try fixture.binding_at("Comp", 0);
    const url = try fixture.binding_at("url", 0);

    try fixture.expect_references(&.{
        .{ .name = "url", .resolution = .{ .bound = url.index } },
        .{ .name = "Comp", .resolution = .{ .bound = comp.index } },
        .{ .name = "foo", .resolution = .unresolved },
    });
}

test "qualified type heads resolve in the namespace space alone" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\const Val = 1;
        \\interface Ifc {}
        \\type Ali = {};
        \\class Cls {}
        \\namespace Ns { export type T = number; }
        \\enum En { A }
        \\import { Imp } from "m";
        \\import type { TImp } from "m";
        \\class Merged {}
        \\namespace Merged { export type T = number; }
        \\type A = Val.X;
        \\type B = Ifc.X;
        \\type C = Ali.X;
        \\type D = Cls.X;
        \\type E = Ns.T;
        \\type F = En.A;
        \\type G = Imp.X;
        \\type H = TImp.X;
        \\type J = Merged.T;
        \\type K = typeof Val.p;
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    const merged_ns = try fixture.binding_at("Merged", 2);

    try std.testing.expectEqual(BindingKind.namespace, merged_ns.binding.kind);
    try std.testing.expectEqual(.unresolved, fixture.resolution_of("Val", 0));

    try std.testing.expectEqual(
        Namespace.namespace,
        (try fixture.reference_of("Val", 0)).namespace,
    );

    try std.testing.expectEqual(.unresolved, fixture.resolution_of("Ifc", 0));
    try std.testing.expectEqual(.unresolved, fixture.resolution_of("Ali", 0));
    try std.testing.expectEqual(.unresolved, fixture.resolution_of("Cls", 0));

    const ns = try fixture.binding_at("Ns", 0);

    try std.testing.expectEqual(Resolution{ .bound = ns.index }, fixture.resolution_of("Ns", 0));

    const binding_enum = try fixture.binding_at("En", 0);

    try std.testing.expectEqual(
        Resolution{ .bound = binding_enum.index },
        fixture.resolution_of("En", 0),
    );

    const imp = try fixture.binding_at("Imp", 0);

    try std.testing.expectEqual(Resolution{ .bound = imp.index }, fixture.resolution_of("Imp", 0));

    const timp = try fixture.binding_at("TImp", 0);

    try std.testing.expectEqual(
        Resolution{ .bound = timp.index },
        fixture.resolution_of("TImp", 0),
    );

    try std.testing.expectEqual(
        Resolution{ .bound = merged_ns.index },
        fixture.resolution_of("Merged", 0),
    );

    const value = try fixture.binding_at("Val", 0);

    try std.testing.expectEqual(
        Resolution{ .bound = value.index },
        fixture.resolution_of("Val", 1),
    );

    try std.testing.expectEqual(Namespace.query, (try fixture.reference_of("Val", 1)).namespace);
}

test "unicode escapes match raw identifiers across bindings references builtins and eval" {
    var fixture: Fixture = undefined;

    try fixture.init(
        \\const f\u006fo = 1;
        \\const a = foo;
        \\const bar = 2;
        \\const b = b\u{61}r;
        \\const c = b\u{000061}r;
        \\\u0063onsole.log(a, b, c);
        \\function dyn() {
        \\    \u0065val("1");
        \\    return missing;
        \\}
        \\
    );

    defer fixture.deinit();

    const foo = try fixture.binding_at("f\\u006fo", 0);
    const bar = try fixture.binding_at("bar", 0);

    try std.testing.expectEqual(Resolution{ .bound = foo.index }, fixture.resolution_of("foo", 0));

    try std.testing.expectEqual(
        Resolution{ .bound = bar.index },
        fixture.resolution_of("b\\u{61}r", 0),
    );

    try std.testing.expectEqual(
        Resolution{ .bound = bar.index },
        fixture.resolution_of("b\\u{000061}r", 0),
    );

    try std.testing.expectEqual(Resolution.builtin, fixture.resolution_of("\\u0063onsole", 0));
    try std.testing.expectEqual(Resolution.maybe, fixture.resolution_of("missing", 0));

    const equal_pairs = [_]NamePair{
        .{ .left = "foo", .right = "f\\u006fo" },
        .{ .left = "foo", .right = "f\\u{6f}o" },
        .{ .left = "foo", .right = "f\\u{0000006f}o" },
        .{ .left = "\xf0\x9f\x98\x80", .right = "\\u{1F600}" },
        .{ .left = "\xf0\x9f\x98\x80", .right = "\\uD83D\\uDE00" },
        .{ .left = "a", .right = "\\x61" },
        .{ .left = "ab", .right = "a\\\nb" },
        .{ .left = "ab", .right = "a\\\r\nb" },
        .{ .left = "ab", .right = "a\\\u{2028}b" },
        .{ .left = "ab", .right = "a\\\u{2029}b" },
        .{ .left = "a", .right = "\\a" },
        .{ .left = "b-c", .right = "b\\-c" },
        .{ .left = "8", .right = "\\8" },
        .{ .left = "\u{e9}", .right = "\\\u{e9}" },
        .{ .left = "A", .right = "\\101" },
        .{ .left = "\x01" ++ "8", .right = "\\18" },
        .{ .left = " 0", .right = "\\400" },
        .{ .left = "\x07z", .right = "\\7z" },
        .{ .left = "\u{ff}", .right = "\\377" },
        .{ .left = "\x00", .right = "\\0" },
    };

    for (equal_pairs) |pair| {
        try std.testing.expect(Rules.names_equal(&pair));
        try std.testing.expectEqual(Rules.name_hash(pair.left), Rules.name_hash(pair.right));
    }

    try std.testing.expect(!Rules.names_equal(&.{ .left = "foo", .right = "f\\u006eo" }));
    try std.testing.expect(!Rules.names_equal(&.{ .left = "\\u{110000}", .right = "a" }));
    try std.testing.expect(!Rules.names_equal(&.{ .left = "\\n", .right = "n" }));
    try std.testing.expect(!Rules.names_equal(&.{ .left = "\\\\a", .right = "\\a" }));
}

test "string enum members match bare and escaped member references" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\enum E {
        \\    "A" = 1,
        \\    'B' = A,
        \\    C = B,
        \\    "\u0064" = 4,
        \\    e = d,
        \\    "" = 0,
        \\    "a-b" = 2,
        \\}
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    try fixture.expect_bindings(&.{
        .{ .kind = .@"enum", .name = "E", .scope = 0 },
        .{ .kind = .enum_member, .name = "\"A\"", .scope = 1 },
        .{ .kind = .enum_member, .name = "'B'", .scope = 1 },
        .{ .kind = .enum_member, .name = "C", .scope = 1 },
        .{ .kind = .enum_member, .name = "\"\\u0064\"", .scope = 1 },
        .{ .kind = .enum_member, .name = "e", .scope = 1 },
        .{ .kind = .enum_member, .name = "\"\"", .scope = 1 },
        .{ .kind = .enum_member, .name = "\"a-b\"", .scope = 1 },
    });

    const binding_double = try fixture.binding_at("\"A\"", 0);
    const binding_single = try fixture.binding_at("'B'", 0);
    const binding_escaped = try fixture.binding_at("\"\\u0064\"", 0);

    try std.testing.expectEqual(
        Resolution{ .bound = binding_double.index },
        fixture.resolution_of("A", 0),
    );

    try std.testing.expectEqual(
        Resolution{ .bound = binding_single.index },
        fixture.resolution_of("B", 0),
    );

    try std.testing.expectEqual(
        Resolution{ .bound = binding_escaped.index },
        fixture.resolution_of("d", 0),
    );
}

test "assignments through type assertions non null and satisfies mark store" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\let a = 0;
        \\let b = 0;
        \\let c = 0;
        \\let d = 0;
        \\let e = 0;
        \\const obj = { p: 0 };
        \\(a as number) = 1;
        \\b! = 2;
        \\(c satisfies number) = 3;
        \\(<T>d) = 4;
        \\[e as number] = [5];
        \\for ((a!) of [1]) {}
        \\for (a! in obj) {}
        \\(obj.p as number) = 6;
        \\const read = a as T;
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    try std.testing.expectEqual(.store, (try fixture.reference_of("a", 0)).context);
    try std.testing.expectEqual(.store, (try fixture.reference_of("b", 0)).context);
    try std.testing.expectEqual(.store, (try fixture.reference_of("c", 0)).context);
    try std.testing.expectEqual(.load, (try fixture.reference_of("T", 0)).context);
    try std.testing.expectEqual(.store, (try fixture.reference_of("d", 0)).context);
    try std.testing.expectEqual(.store, (try fixture.reference_of("e", 0)).context);
    try std.testing.expectEqual(.store, (try fixture.reference_of("a", 1)).context);
    try std.testing.expectEqual(.store, (try fixture.reference_of("a", 2)).context);
    try std.testing.expectEqual(.load, (try fixture.reference_of("obj", 0)).context);
    try std.testing.expectEqual(.load, (try fixture.reference_of("obj", 1)).context);
    try std.testing.expectEqual(.load, (try fixture.reference_of("a", 3)).context);
    try std.testing.expectEqual(.load, (try fixture.reference_of("T", 1)).context);
}

test "update and compound assignment targets mark store while operands remain load" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\let x = 0;
        \\let y = 1;
        \\const obj = { n: 0 };
        \\x++;
        \\++x;
        \\x += y;
        \\x &&= y;
        \\(x as number)++;
        \\obj.n++;
        \\obj.n += y;
        \\x = y;
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    for (0..5) |nth| {
        const first: u32 = @intCast(nth * 2);
        const written = try fixture.reference_of("x", first);
        const read = try fixture.reference_of("x", first + 1);

        try std.testing.expectEqual(.store, written.context);
        try std.testing.expectEqual(.load, read.context);
        try std.testing.expectEqual(written.name, read.name);
        try std.testing.expectEqual(written.node, read.node);
        try std.testing.expectEqual(written.resolution, read.resolution);
    }

    try std.testing.expectEqual(.store, (try fixture.reference_of("x", 10)).context);
    try std.testing.expectError(error.TestUnexpectedResult, fixture.reference_of("x", 11));

    for (0..3) |nth| {
        try std.testing.expectEqual(.load, (try fixture.reference_of("y", @intCast(nth))).context);
    }

    try std.testing.expectEqual(.load, (try fixture.reference_of("obj", 0)).context);
    try std.testing.expectEqual(.load, (try fixture.reference_of("obj", 1)).context);
}

test "annex b skips hoisting past lexical bindings and bare if clause functions stay scoped" {
    const blocked = [_][]const u8{
        "{ let f; { function f() {} } } f;\n",
        "{ { function f() {} } let f; } f;\n",
        "for (let f of []) { { function f() {} } } f;\n",
        "for (let f in {}) { { function f() {} } } f;\n",
        "for (let f = 0; false; ) { { function f() {} } } f;\n",
        "switch (0) { case 0: let f; { function f() {} } } f;\n",
        "switch (0) { case 0: { function f() {} } case 1: let f; } f;\n",
        "switch (0) { default: function f() {} case 1: let f; } f;\n",
        "try {} catch ({ f }) { { function f() {} } } f;\n",
        "\"use strict\"; if (true) function f() {} f;\n",
    };

    for (blocked) |source| {
        var fixture: Fixture = undefined;

        try fixture.init(source);
        defer fixture.deinit();

        try std.testing.expectEqual(.unresolved, fixture.resolution_of("f", 0));
    }

    const hoisted = [_][]const u8{
        "try {} catch (f) { { function f() {} } } f;\n",
        "if (true) function f() {} f;\n",
        "if (false) {} else function f() {} f;\n",
    };

    for (hoisted) |source| {
        var fixture: Fixture = undefined;

        try fixture.init(source);
        defer fixture.deinit();

        const fn_binding = try fixture.binding_at("f", if (source[0] == 't') 1 else 0);

        try std.testing.expectEqual(BindingKind.function, fn_binding.binding.kind);
        try std.testing.expectEqual(0, fn_binding.binding.scope);

        try std.testing.expectEqual(
            Resolution{ .bound = fn_binding.index },
            fixture.resolution_of("f", 0),
        );
    }

    const shadowed = [_][]const u8{
        "let f = 123; if (true) function f() {} f;\n",
        "if (true) function f() {} let f = 123; f;\n",
        "function outer() { let f = 1; if (true) function f() {} return f; }\n",
    };

    for (shadowed) |source| {
        var fixture: Fixture = undefined;

        try fixture.init(source);
        defer fixture.deinit();

        var let_index: ?u32 = null;

        for (fixture.semantic.binding_slice(), 0..) |held, index| {
            if (held.kind == .let) let_index = @intCast(index);
        }

        try std.testing.expectEqual(
            Resolution{ .bound = let_index.? },
            fixture.resolution_of("f", 0),
        );
    }
}

test "parameters named like modifiers stay plain parameters" {
    var javascript: Fixture = undefined;

    try javascript.init("function f(public, private, protected, override, readonly) {}\n");
    defer javascript.deinit();

    const names = [_][]const u8{ "public", "private", "protected", "override", "readonly" };

    for (names) |name| {
        const held = try javascript.binding_at(name, 0);

        try std.testing.expectEqual(BindingKind.parameter, held.binding.kind);
    }

    var typescript: Fixture = undefined;

    try typescript.init_with(
        \\function g(public: number, override: string, readonly: boolean) {}
        \\class C {
        \\    constructor(
        \\        @Dec(override) x: number,
        \\        @Dec(readonly) y: string,
        \\        @Dec(a) readonly z: number,
        \\        public public: number,
        \\    ) {}
        \\}
        \\
    , .{ .dialect = .typescript });

    defer typescript.deinit();

    const pub_parameter = try typescript.binding_at("public", 0);
    const ov_parameter = try typescript.binding_at("override", 0);
    const ro_parameter = try typescript.binding_at("readonly", 0);

    try std.testing.expectEqual(BindingKind.parameter, pub_parameter.binding.kind);
    try std.testing.expectEqual(BindingKind.parameter, ov_parameter.binding.kind);
    try std.testing.expectEqual(BindingKind.parameter, ro_parameter.binding.kind);

    try std.testing.expectEqual(
        BindingKind.parameter,
        (try typescript.binding_at("x", 0)).binding.kind,
    );

    try std.testing.expectEqual(
        BindingKind.parameter,
        (try typescript.binding_at("y", 0)).binding.kind,
    );

    try std.testing.expectEqual(
        BindingKind.parameter_property,
        (try typescript.binding_at("z", 0)).binding.kind,
    );

    try std.testing.expectEqual(
        BindingKind.parameter_property,
        (try typescript.binding_at("public", 1)).binding.kind,
    );
}

test "export default names only declarations and bare identifiers not member expressions" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\export default function f2() {}
        \\export default class Named {}
        \\export default abstract class A2 {}
        \\export default interface I2 {}
        \\export default function() {}
        \\export default class {}
        \\const url = { URLSearchParams: 1 };
        \\export default url.URLSearchParams;
        \\export default url;
        \\export default undefined;
        \\export declare global {
        \\    const x: typeof import("m").default;
        \\}
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    try fixture.expect_facts(&.{
        "export_default f2 . .",
        "export_default Named . .",
        "export_default A2 . .",
        "export_default I2 . .",
        "export_default . . .",
        "export_default . . .",
        "export_default . . .",
        "export_default url . .",
        "export_default undefined . .",
    });

    const facts = fixture.semantic.fact_slice();
    const named = try fixture.binding_at("Named", 0);

    try std.testing.expectEqual((try fixture.binding_at("f2", 0)).index, facts[0].binding.unwrap());
    try std.testing.expectEqual(named.index, facts[1].binding.unwrap());
    try std.testing.expectEqual((try fixture.binding_at("A2", 0)).index, facts[2].binding.unwrap());
    try std.testing.expectEqual((try fixture.binding_at("I2", 0)).index, facts[3].binding.unwrap());
    try std.testing.expect(facts[3].type_only);
    try std.testing.expect(!facts[0].type_only);
    try std.testing.expectEqual(null, facts[6].binding.unwrap());

    const url = try fixture.binding_at("url", 0);

    try std.testing.expectEqual(url.index, facts[7].binding.unwrap());
}

test "type only imports and exports record type_only on facts and import_type bindings" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\import type J from "m7";
        \\import type * as K from "m8";
        \\import type { L } from "m9";
        \\import { type O, p } from "m10";
        \\import type A = require("foo");
        \\import type = require("bar");
        \\export type { J };
        \\export { type O, p };
        \\export type { T1 } from "./t";
        \\export { type T2, v } from "./t";
        \\export type * from "./u";
        \\export type * as ns from "./u";
        \\export type Alias = number;
        \\export interface Ifc {}
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    const binding_double = try fixture.binding_at("A", 0);
    const type_imp = try fixture.binding_at("type", 0);

    try std.testing.expectEqual(BindingKind.import_type, binding_double.binding.kind);
    try std.testing.expectEqual(BindingKind.import, type_imp.binding.kind);

    try fixture.expect_facts(&.{
        "import_type J . m7",
        "import_type K . m8",
        "import_type L L m9",
        "import_type O O m10",
        "import_named p p m10",
        "import_type A . foo",
        "import_namespace type . bar",
        "export_named J J .",
        "export_named O O .",
        "export_named p p .",
        "reexport T1 T1 ./t",
        "reexport T2 T2 ./t",
        "reexport v v ./t",
        "export_all . . ./u",
        "export_all ns . ./u",
        "export_named Alias Alias .",
        "export_named Ifc Ifc .",
    });

    const wanted_type_only = [_]bool{
        true,
        true,
        true,
        true,
        false,
        true,
        false,
        true,
        true,
        false,
        true,
        true,
        false,
        true,
        true,
        true,
        true,
    };

    for (fixture.semantic.fact_slice(), wanted_type_only) |fact, want| {
        try std.testing.expectEqual(want, fact.type_only);
    }
}

test "export equals and export import require record their facts" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\const value = 1;
        \\const foo = { default: 1 };
        \\export = value;
        \\export = foo.default;
        \\export import fs = require("fs");
        \\export import type T = require("t");
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    try fixture.expect_facts(&.{
        "export_equals value . .",
        "export_equals . . .",
        "import_namespace fs . fs",
        "export_named fs fs .",
        "import_type T . t",
        "export_named T T .",
    });

    const facts = fixture.semantic.fact_slice();
    const value = try fixture.binding_at("value", 0);

    try std.testing.expectEqual(value.index, facts[0].binding.unwrap());
    try std.testing.expectEqual(null, facts[1].binding.unwrap());
    try std.testing.expectEqual((try fixture.binding_at("fs", 0)).index, facts[2].binding.unwrap());
    try std.testing.expectEqual((try fixture.binding_at("fs", 0)).index, facts[3].binding.unwrap());
    try std.testing.expect(!facts[3].type_only);
    try std.testing.expectEqual((try fixture.binding_at("T", 0)).index, facts[4].binding.unwrap());
    try std.testing.expectEqual((try fixture.binding_at("T", 0)).index, facts[5].binding.unwrap());
    try std.testing.expect(facts[4].type_only);
    try std.testing.expect(facts[5].type_only);
}

test "namespace and ambient module members emit no module facts" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\namespace Space {
        \\    export function inner() {}
        \\    export const x = 1;
        \\}
        \\declare module "ambient" {
        \\    import x from "y";
        \\    export const a: number;
        \\    export default a;
        \\}
        \\declare global {
        \\    export const g: number;
        \\}
        \\export namespace Public {
        \\    export function inner() {}
        \\}
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    try fixture.expect_facts(&.{"export_named Public Public ."});
}

test "require facts track placement destructuring local bindings and shadowing" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\import type fflate from "fflate";
        \\const {
        \\    join,
        \\    resolve: res,
        \\    "a-b": ab,
        \\    c = 1,
        \\    d: e = 2,
        \\    nested: { k },
        \\    ...rest
        \\} = require("path");
        \\function gen() {
        \\    const fflate = require("fflate");
        \\    return fflate;
        \\}
        \\class C {
        \\    x = require("cls");
        \\}
        \\function wrap(require) {
        \\    return require("shadowed");
        \\}
        \\function hoisted() {
        \\    require("hoisted");
        \\    function require() {}
        \\}
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    try fixture.expect_facts(&.{
        "import_type fflate . fflate",
        "import_named join join path",
        "import_named res resolve path",
        "import_named ab a-b path",
        "import_named c c path",
        "import_named e d path",
        "import_named . nested path",
        "import_namespace rest . path",
        "import_default fflate . fflate",
        "import_side_effect . . cls",
    });

    const facts = fixture.semantic.fact_slice();
    const join = try fixture.binding_at("join", 0);
    const res = try fixture.binding_at("res", 0);

    try std.testing.expectEqual(Fact.Placement.module, facts[1].placement);
    try std.testing.expectEqual(join.index, facts[1].binding.unwrap());
    try std.testing.expectEqual(res.index, facts[2].binding.unwrap());
    try std.testing.expectEqual((try fixture.binding_at("ab", 0)).index, facts[3].binding.unwrap());
    try std.testing.expectEqual((try fixture.binding_at("c", 0)).index, facts[4].binding.unwrap());
    try std.testing.expectEqual((try fixture.binding_at("e", 0)).index, facts[5].binding.unwrap());
    try std.testing.expectEqual(null, facts[6].binding.unwrap());

    const rest = try fixture.binding_at("rest", 0);

    try std.testing.expectEqual(rest.index, facts[7].binding.unwrap());
    try std.testing.expectEqual(Fact.Placement.function_body, facts[8].placement);

    const module_fflate = try fixture.binding_at("fflate", 0);

    try std.testing.expectEqual(module_fflate.index, facts[0].binding.unwrap());

    const local_fflate = try fixture.binding_at("fflate", 1);

    try std.testing.expectEqual(local_fflate.index, facts[8].binding.unwrap());
    try std.testing.expect(module_fflate.index != local_fflate.index);
    try std.testing.expectEqual(Fact.Placement.class_body, facts[9].placement);
}

test "dynamic import facts cover literals templates bindings placement and dynamic expressions" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\export {};
        \\const { join, resolve: res, ...rest } = await import("node:path");
        \\const os = await import(`node:os`);
        \\const pending = import("node:fs");
        \\import("node:url", { with: { type: "json" } });
        \\import(dynamic_expr);
        \\import(`./${dynamic_expr}.js`);
        \\import("");
        \\async function load() {
        \\    const vm = await import("node:vm");
        \\    return vm;
        \\}
        \\class Loader {
        \\    mod = import("node:net");
        \\}
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    try fixture.expect_facts(&.{
        "import_dynamic join join node:path",
        "import_dynamic res resolve node:path",
        "import_dynamic rest . node:path",
        "import_dynamic os . node:os",
        "import_dynamic . . node:fs",
        "import_dynamic . . node:url",
        "import_dynamic vm . node:vm",
        "import_dynamic . . node:net",
    });

    const facts = fixture.semantic.fact_slice();
    const join = try fixture.binding_at("join", 0);
    const res = try fixture.binding_at("res", 0);
    const rest = try fixture.binding_at("rest", 0);
    const os = try fixture.binding_at("os", 0);

    try std.testing.expectEqual(Fact.Placement.module, facts[0].placement);
    try std.testing.expectEqual(join.index, facts[0].binding.unwrap());
    try std.testing.expectEqual(res.index, facts[1].binding.unwrap());
    try std.testing.expectEqual(rest.index, facts[2].binding.unwrap());
    try std.testing.expectEqual(os.index, facts[3].binding.unwrap());
    try std.testing.expectEqual(null, facts[4].binding.unwrap());
    try std.testing.expectEqual(null, facts[5].binding.unwrap());
    try std.testing.expectEqual(Fact.Placement.function_body, facts[6].placement);

    const vm = try fixture.binding_at("vm", 0);

    try std.testing.expectEqual(vm.index, facts[6].binding.unwrap());
    try std.testing.expectEqual(Fact.Placement.class_body, facts[7].placement);
    try std.testing.expectEqual(null, facts[7].binding.unwrap());
}

test "string module export and import names strip quotes including namespace reexports" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\import { "a-b" as q } from "m11";
        \\const k1 = 1;
        \\export { k1 as "k-1" };
        \\export { "s-t" as "u-v" } from "m20";
        \\export * as "foo" from "foo";
        \\export type * as "ns2" from "./mod";
        \\export * as "" from "./e.mjs";
        \\export { k1 as "" };
        \\import { "" as e } from "./e.mjs";
        \\export * from "./e.mjs";
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    try fixture.expect_facts(&.{
        "import_named q a-b m11",
        "export_named k1 k-1 .",
        "reexport u-v s-t m20",
        "export_all foo . foo",
        "export_all ns2 . ./mod",
        "export_all  . ./e.mjs",
        "export_named k1  .",
        "import_named e  ./e.mjs",
        "export_all . . ./e.mjs",
    });

    const facts = fixture.semantic.fact_slice();

    try std.testing.expect(!facts[3].type_only);
    try std.testing.expect(facts[4].type_only);
    try std.testing.expectEqual(0, facts[5].local_span().?.length);
    try std.testing.expectEqual(null, facts[8].local_span());
}

test "export clauses before their declarations bind to those declarations" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\export { baseMimes as mimes };
        \\export type { SomeThing };
        \\export default later;
        \\export = assigned;
        \\const baseMimes = {};
        \\import type { SomeThing } from "./some-module";
        \\const later = 1;
        \\const assigned = 2;
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    const facts = fixture.semantic.fact_slice();
    const mimes = try fixture.binding_at("baseMimes", 0);
    const thing = try fixture.binding_at("SomeThing", 0);
    const later = try fixture.binding_at("later", 0);
    const assigned = try fixture.binding_at("assigned", 0);

    try std.testing.expectEqual(mimes.index, facts[0].binding.unwrap());
    try std.testing.expectEqual(thing.index, facts[1].binding.unwrap());
    try std.testing.expect(facts[1].type_only);
    try std.testing.expectEqual(later.index, facts[2].binding.unwrap());
    try std.testing.expectEqual(assigned.index, facts[3].binding.unwrap());
}

test "declare global bindings resolve in modules and stay shadowed by locals" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\export {};
        \\declare global {
        \\    interface Gx { a: number }
        \\    var gv: number;
        \\    function gf(): Gx;
        \\}
        \\let x: Gx = gf();
        \\gv = x.a;
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    const binding_global = try fixture.binding_at("Gx", 0);
    const gv = try fixture.binding_at("gv", 0);
    const gf = try fixture.binding_at("gf", 0);

    try fixture.expect_reference_bound("Gx", .{ .nth = 1, .target = binding_global.index });
    try fixture.expect_reference_bound("gf", .{ .nth = 0, .target = gf.index });
    try fixture.expect_reference_bound("gv", .{ .nth = 0, .target = gv.index });

    var shadowed: Fixture = undefined;

    try shadowed.init_with(
        \\export {};
        \\declare global {
        \\    var gv: number;
        \\}
        \\const gv = 1;
        \\const y = gv;
        \\
    , .{ .dialect = .typescript });

    defer shadowed.deinit();

    const local_gv = try shadowed.binding_at("gv", 1);

    try shadowed.expect_reference_bound("gv", .{ .nth = 0, .target = local_gv.index });

    var inside_global: Fixture = undefined;

    try inside_global.init_with(
        \\export {};
        \\class Sub<T> { local = 1; }
        \\declare global {
        \\    interface Sub<T> { globalProp: T; }
        \\    var Sub: { readonly prototype: Sub<unknown>; };
        \\}
        \\const a: Sub<number> = new Sub();
        \\
    , .{ .dialect = .typescript });

    defer inside_global.deinit();

    const local_sub = try inside_global.binding_at("Sub", 0);
    const global_sub = try inside_global.binding_at("Sub", 2);

    try inside_global.expect_reference_bound("Sub", .{ .nth = 0, .target = global_sub.index });
    try inside_global.expect_reference_bound("Sub", .{ .nth = 1, .target = local_sub.index });
    try inside_global.expect_reference_bound("Sub", .{ .nth = 2, .target = local_sub.index });
}

test "dotted namespace names of three or more parts record no loads" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\namespace a.b {}
        \\namespace a.b.c {}
        \\namespace a.b.c.d {}
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    try std.testing.expectEqual(@as(u32, 0), fixture.semantic.reference_count());
}

test "arguments in a non-arrow function shadows outer arguments bindings" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\let arguments = 1;
        \\function f() { return arguments; }
        \\function h() { const k = () => arguments; return k; }
        \\function p(arguments) { return arguments; }
        \\
    , .{ .dialect = .javascript, .module = .script });

    defer fixture.deinit();

    const parameter = try fixture.binding_at("arguments", 1);
    const references = fixture.semantic.reference_slice();
    var seen: u32 = 0;

    for (references) |held| {
        if (!std.mem.eql(u8, held.name.text(fixture.source), "arguments")) continue;

        if (seen < 2) {
            try std.testing.expectEqual(Resolution.unresolved, held.resolution);
        } else {
            try std.testing.expectEqual(Resolution{ .bound = parameter.index }, held.resolution);
        }

        seen += 1;
    }

    try std.testing.expectEqual(@as(u32, 3), seen);
}

test "infer type parameters scope to their owning conditional true branch only" {
    var first: Fixture = undefined;

    try first.init_with(
        \\type First<T> = T extends [infer T, ...unknown[]] ? T : never;
        \\
    , .{ .dialect = .typescript });

    defer first.deinit();

    const parameter_t = try first.binding_at("T", 0);
    const infer_t = try first.binding_at("T", 1);

    try first.expect_reference_bound("T", .{ .nth = 0, .target = parameter_t.index });
    try first.expect_reference_bound("T", .{ .nth = 1, .target = infer_t.index });

    var pick: Fixture = undefined;

    try pick.init_with(
        \\type Pick2<U, T> = T extends (infer U extends number ? U : T) ? U : T;
        \\
    , .{ .dialect = .typescript });

    defer pick.deinit();

    const parameter_u = try pick.binding_at("U", 0);
    const infer_u = try pick.binding_at("U", 1);

    try pick.expect_reference_bound("U", .{ .nth = 0, .target = parameter_u.index });
    try pick.expect_reference_bound("U", .{ .nth = 1, .target = infer_u.index });

    var extends_use: Fixture = undefined;

    try extends_use.init_with(
        \\type Bad<T> = T extends [infer U, U] ? U : never;
        \\
    , .{ .dialect = .typescript });

    defer extends_use.deinit();

    const bad_u = try extends_use.binding_at("U", 0);
    var u_count: u32 = 0;

    for (extends_use.semantic.reference_slice()) |held| {
        if (!std.mem.eql(u8, held.name.text(extends_use.source), "U")) continue;

        if (u_count == 0) {
            try std.testing.expectEqual(Resolution.unresolved, held.resolution);
        } else {
            try std.testing.expectEqual(Resolution{ .bound = bad_u.index }, held.resolution);
        }

        u_count += 1;
    }

    try std.testing.expectEqual(@as(u32, 2), u_count);
}

test "an infer is visible in its own constraint and in the true branch" {
    const Case = struct {
        occurrence: u32,
        reads: []const ?u32,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .occurrence = 0,
            .reads = &.{ 0, 0 },
            .source = "type D<T> = T extends [infer V extends Box<V>] ? V : never;\n",
        },
        .{
            .occurrence = 1,
            .reads = &.{ 1, 1 },
            .source = "type D<T, V> = T extends [infer V extends Box<V>] ? V : never;\n",
        },
        .{
            .occurrence = 1,
            .reads = &.{ 1, 1, 0 },
            .source = "type D<T, V> = T extends [infer V extends { next: V }] ? V : V;\n",
        },
        .{
            .occurrence = 1,
            .reads = &.{ 0, 1, 0, 1 },
            .source = "type D<V, T> = [V, T] extends [infer V extends Box<V>, V] ? V : 1;\n",
        },
        .{
            .occurrence = 0,
            .reads = &.{ 0, null },
            .source = "type D<T> = T extends [infer V extends (V extends 1 ? 2 : 3)] ? 1 : V;\n",
        },
    };

    for (cases) |case| {
        var fixture: Fixture = undefined;

        try fixture.init_with(case.source, .{ .dialect = .typescript });
        defer fixture.deinit();

        const held = try fixture.binding_at("V", case.occurrence);

        try std.testing.expectEqual(BindingKind.type_parameter, held.binding.kind);

        for (case.reads, 0..) |read, position| {
            const occurrence: u32 = @intCast(position);

            const expected: Resolution = if (read) |binding|
                .{ .bound = (try fixture.binding_at("V", binding)).index }
            else
                .unresolved;

            try std.testing.expectEqual(expected, fixture.resolution_of("V", occurrence));
        }
    }
}

test "an index signature declares its parameter" {
    const sources = [_][]const u8{
        "const k = 1; interface I { [k: string]: typeof k; }\n",
        "const k = 1; type L = { [k: number]: typeof k };\n",
        "const k = 1; class M { [k: string]: typeof k; }\n",
        "const k = 1; type L = { [k: string]: { a: typeof k } };\n",
    };

    for (sources) |source| {
        var fixture: Fixture = undefined;

        try fixture.init_with(source, .{ .dialect = .typescript });
        defer fixture.deinit();

        const held = try fixture.binding_at("k", 1);

        try std.testing.expectEqual(BindingKind.parameter, held.binding.kind);
        try std.testing.expectEqual(
            Resolution{ .bound = held.index },
            fixture.resolution_of("k", 0),
        );
    }

    var outer: Fixture = undefined;

    try outer.init_with(
        \\const k = 1;
        \\interface I { [k: string]: 1; a: typeof k; }
        \\
    , .{ .dialect = .typescript });

    defer outer.deinit();

    const constant = try outer.binding_at("k", 0);

    try std.testing.expectEqual(BindingKind.@"const", constant.binding.kind);

    try std.testing.expectEqual(
        Resolution{ .bound = constant.index },
        outer.resolution_of("k", 0),
    );
}

test "namespace bindings answer only meanings they hold" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\namespace Iterable { export function empty<T>(): Iterable<T> { return []; } }
        \\namespace JSON { export interface Extra { a: number } }
        \\function count(x: Iterable<number>): number { return JSON.parse("1") as number; }
        \\export { count };
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    for (fixture.semantic.reference_slice()) |held| {
        const name = held.name.text(fixture.source);

        if (std.mem.eql(u8, name, "Iterable")) {
            try std.testing.expectEqual(Resolution.unresolved, held.resolution);
        }

        if (std.mem.eql(u8, name, "JSON")) {
            try std.testing.expectEqual(Resolution.unresolved, held.resolution);
        }
    }
}

test "a namespace answers values whatever the number of namespaces before the value" {
    const gpa = std.testing.allocator;

    for ([_]u32{ 0, 1, 70, 400 }) |count| {
        for ([_]bool{ false, true }) |valued| {
            var source: std.ArrayList(u8) = .empty;
            defer source.deinit(gpa);

            try source.appendSlice(gpa, "namespace A { ");

            for (0..count) |_| try source.appendSlice(gpa, "namespace B { type T = 1 } ");

            if (valued) try source.appendSlice(gpa, "export namespace C.D { const v = 1 } ");

            try source.appendSlice(gpa, "}\nA;\n");

            var fixture: Fixture = undefined;

            try fixture.init_with(source.items, .{ .dialect = .typescript });
            defer fixture.deinit();

            const references = fixture.semantic.reference_slice();
            const held = references[references.len - 1];

            try std.testing.expectEqualStrings("A", held.name.text(fixture.source));
            try std.testing.expectEqual(valued, held.resolution != .unresolved);
        }
    }
}

test "merged namespace bodies see each other's exports and not private locals" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\namespace Shapes {
        \\    export function area(s: Square): number { return s.side * unit; }
        \\}
        \\namespace Shapes {
        \\    export interface Square { side: number }
        \\    export const unit = 1;
        \\    const priv = 2;
        \\}
        \\namespace Shapes {
        \\    export const bad = priv;
        \\}
        \\export { Shapes };
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    const square = try fixture.binding_at("Square", 0);
    const unit = try fixture.binding_at("unit", 0);

    try fixture.expect_reference_bound("Square", .{ .nth = 0, .target = square.index });
    try fixture.expect_reference_bound("unit", .{ .nth = 0, .target = unit.index });

    for (fixture.semantic.reference_slice()) |held| {
        if (std.mem.eql(u8, held.name.text(fixture.source), "priv")) {
            try std.testing.expectEqual(Resolution.unresolved, held.resolution);
        }
    }

    var dotted: Fixture = undefined;

    try dotted.init_with(
        \\namespace Outer.Inner { export const x = 1; }
        \\namespace Outer { export const y = Inner.x; }
        \\
    , .{ .dialect = .typescript });

    defer dotted.deinit();

    const inner = try dotted.binding_at("Inner", 0);

    try dotted.expect_reference_bound("Inner", .{ .nth = 0, .target = inner.index });

    var reverse: Fixture = undefined;

    try reverse.init_with(
        \\namespace Outer { export namespace Inner { export function f() {} } }
        \\namespace Outer.Inner { export const y = f(); }
        \\
    , .{ .dialect = .typescript });

    defer reverse.deinit();

    const function_f = try reverse.binding_at("f", 0);

    try reverse.expect_reference_bound("f", .{ .nth = 0, .target = function_f.index });
}

test "export as namespace declares a UMD global namespace" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\export as namespace Lib;
        \\export interface Item { v: number }
        \\export interface Holder { item: Lib.Item }
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    const lib = try fixture.binding_at("Lib", 0);

    try std.testing.expectEqual(BindingKind.namespace, lib.binding.kind);
    try fixture.expect_reference_bound("Lib", .{ .nth = 0, .target = lib.index });
}

test "import alias targets resolve in namespace space" {
    var fixture: Fixture = undefined;

    try fixture.init_with(
        \\export namespace A { export type T = number; }
        \\export namespace B {
        \\    const A = 1;
        \\    import P = A;
        \\    export const r: P.T = A;
        \\}
        \\
    , .{ .dialect = .typescript });

    defer fixture.deinit();

    const namespace_a = try fixture.binding_at("A", 0);
    const const_a = try fixture.binding_at("A", 1);

    try fixture.expect_reference_bound("A", .{ .nth = 0, .target = namespace_a.index });
    try fixture.expect_reference_bound("A", .{ .nth = 1, .target = const_a.index });
}

const source_arrows =
    \\function outer() {
    \\    const inner = () => arguments;
    \\
    \\    return inner;
    \\}
    \\
;

const source_catch =
    \\function outer() {
    \\    try {
    \\        return 1;
    \\    } catch (held) {
    \\        var climbed = held;
    \\    }
    \\
    \\    return climbed;
    \\}
    \\
;

const source_chain =
    \\const outer = 1;
    \\
    \\function middle() {
    \\    const held = outer;
    \\
    \\    {
    \\        const inner = held;
    \\
    \\        return inner;
    \\    }
    \\}
    \\
;

const source_classes =
    \\class Shape {
    \\    area() {
    \\        return 1;
    \\    }
    \\}
    \\
    \\const held = class Named {
    \\    other() {
    \\        return Named;
    \\    }
    \\};
    \\
    \\const outside = Named;
    \\
;

const source_dynamic =
    \\function outer() {
    \\    with (held) {
    \\        return missing;
    \\    }
    \\}
    \\
    \\function other() {
    \\    eval("1");
    \\
    \\    return absent;
    \\}
    \\
    \\function third() {
    \\    return elsewhere;
    \\}
    \\
;

const source_exports =
    \\const local = 1;
    \\
    \\export { local };
    \\
    \\export default local;
    \\
    \\export * from "other";
    \\
    \\export { remote } from "other";
    \\
;

const source_facts =
    \\import fallback from "./one";
    \\import * as space from "two";
    \\import { named, aliased as renamed } from "./three/four";
    \\import "./side-effect";
    \\
    \\const required = require("./five");
    \\
    \\require("./six");
    \\
    \\export const first = 1;
    \\
    \\export function second() {}
    \\
    \\export class Third {}
    \\
    \\export { first, second as alias };
    \\
    \\export default first;
    \\
    \\export * from "./seven";
    \\
    \\export * as bundle from "./eight";
    \\
    \\export { remote, other as renamedRemote } from "./nine";
    \\
;

const source_forward =
    \\function outer(first = second, second = 1) {
    \\    return first;
    \\}
    \\
;

const source_functions =
    \\call();
    \\
    \\function call() {
    \\    return named;
    \\}
    \\
    \\const held = function named() {
    \\    return named;
    \\};
    \\
    \\const unnamed = function () {
    \\    return held;
    \\};
    \\
;

const source_imports =
    \\import fallback from "one";
    \\import * as space from "two";
    \\import { named, aliased as renamed } from "three";
    \\import "four";
    \\
    \\const held = [fallback, space, named, renamed];
    \\
;

const source_lexical =
    \\{
    \\    const early = late;
    \\    let late = 1;
    \\    let late = 2;
    \\}
    \\
    \\class Shape {}
    \\class Shape {}
    \\
;

const source_named =
    \\const held = function range(size) {
    \\    var range = size;
    \\
    \\    return range;
    \\};
    \\
    \\const other = function inner(inner) {
    \\    return inner;
    \\};
    \\
    \\const third = function recur() {
    \\    return recur;
    \\};
    \\
;

const source_parameters =
    \\function outer(first, second = first, third = body) {
    \\    const body = 1;
    \\
    \\    return second + third;
    \\}
    \\
;

const source_variable =
    \\function outer() {
    \\    var held = 1;
    \\
    \\    {
    \\        var held = 2;
    \\
    \\        var inner = held;
    \\    }
    \\
    \\    return inner;
    \\}
    \\
;

const source_decorated =
    \\const token = 1;
    \\
    \\class Holder {
    \\    constructor(@Inject(token) public token: string) {}
    \\
    \\    method(first: number, @Inject(first) second: number) {
    \\        return second;
    \\    }
    \\}
    \\
;

const source_generics =
    \\function identity<Held>(one: Held): Held {
    \\    return one;
    \\}
    \\
    \\class Box<Inner> {
    \\    held: Inner;
    \\}
    \\
    \\type Pair<Left, Right> = [Left, Right];
    \\
    \\const escaped: Held = 1;
    \\
;

const source_merges =
    \\interface Shape {
    \\    area: number;
    \\}
    \\
    \\interface Shape {
    \\    name: string;
    \\}
    \\
    \\class Widget {}
    \\
    \\interface Widget {
    \\    extra: number;
    \\}
    \\
    \\function overload(one: number): number {
    \\    return one;
    \\}
    \\
    \\namespace overload {
    \\    export const version = 1;
    \\}
    \\
    \\const held: Shape = { area: 1, name: "a" };
    \\
;

const source_namespaces =
    \\type Alias = number;
    \\
    \\enum Colour {
    \\    Red,
    \\    Blue,
    \\}
    \\
    \\interface Only {
    \\    field: Alias;
    \\}
    \\
    \\import type { Remote } from "other";
    \\
    \\const value: Colour = Colour.Red;
    \\
    \\const typed: Remote = value;
    \\
    \\const missing: Only = value;
    \\
    \\const keyed = { [Remote]: value };
    \\
;

const source_overloads =
    \\export function f(value: string): string;
    \\export function f(value: unknown) {
    \\    return value;
    \\}
    \\
    \\export declare function g(): void;
    \\
;

const source_signatures =
    \\var held = 1;
    \\
    \\function outer(): typeof held {
    \\    var held = 2;
    \\
    \\    return held;
    \\}
    \\
    \\function other(): typeof named {
    \\    function named() {}
    \\
    \\    return named;
    \\}
    \\
;

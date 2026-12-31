const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const BindingClass = @import("../semantic.zig").BindingClass;
const ChainPairType = @import("../semantic.zig").ChainPairType;
const NamePair = @import("../semantic.zig").NamePair;
const Call = @import("ast.zig").Call;
const EvaluationOrder = @import("evaluation_order.zig").EvaluationOrder;
const EventsType = @import("../tree.zig").EventsType;
const Fact = @import("../fact.zig").Fact;
const FactKind = @import("../fact.zig").FactKind;
const Inlining = @import("inlining.zig").Inlining;
const Kind = @import("kind.zig").Kind;
const NameUses = @import("name_uses.zig").NameUses;
const Parser = @import("parse.zig").Parser;
const Pick = @import("../semantic.zig").Pick;
const Position = @import("../semantic.zig").Position;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Resource = @import("../tree.zig").Structure.Resource;
const ScopeClass = @import("../semantic.zig").ScopeClass;
const SemanticType = @import("../semantic.zig").SemanticType;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Tables = @import("bind.zig").Tables;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const View = @import("ast.zig").View;
const captures_find = @import("inlining.zig").captures_find;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const identifier = @import("identifier.zig");
const lex = @import("lex.zig").lex;
const lex_for = @import("lex.zig").lex_for;
const literal = @import("literal.zig");
const name_hash = identifier.hash;
const none = @import("../semantic.zig").none;
const outer = @import("outer.zig");
const python_semantic = @This();
const raw_of = @import("../raw.zig").raw_of;
const stdlib = @import("stdlib.zig");
const support = @import("semantic_support.zig");
const uses_build = @import("name_uses.zig").uses_build;
const walk = @import("../tree.zig").walk;
const walk_from = @import("../tree.zig").walk_from;
const StaticAllocator = @import("../../stdx.zig").StaticAllocator;
const bind = @import("bind.zig").bind;
const camel_of = @import("../category.zig").camel_of;
const Events = EventsType(Kind);
const Tree = TreeType(Kind);
const Binding = Semantic.Binding;
const Context = @import("../semantic.zig").Context;
const Reference = Semantic.Reference;
const Resolution = @import("../semantic.zig").Resolution;
const Argument = support.Argument;
const Callable = support.Callable;
const Located = support.Located;
const Named = support.Named;
const Nested = support.Nested;
const Pending = support.Pending;
const Stores = support.Stores;
const Subscripted = support.Subscripted;
const Typed = support.Typed;
const alias_name = support.alias_name;
const annotation_names_of = support.annotation_names_of;
const annotation_nest_max = support.annotation_nest_max;
const annotation_stores_of = support.annotation_stores_of;
const argument_sole = support.argument_sole;
const attribute_name = support.attribute_name;
const bare = support.bare;
const between = support.between;
const callable_names = support.callable_names;
const exported_value = support.exported_value;
const expression_root = support.expression_root;
const forwards = support.forwards;
const joined = support.joined;
const listed_of = support.listed_of;
const located_source = support.located_source;
const may_have_block = support.may_have_block;
const name_last = support.name_last;
const opens_a_scope = support.opens_a_scope;
const path_is = support.path_is;
const plain_string = support.plain_string;
const position_last = support.position_last;
const positions_total = support.positions_total;
const qualified_bytes_max = support.qualified_bytes_max;
const relocation_of = support.relocation_of;
const shifted = support.shifted;
const simple_content = support.simple_content;
const span_empty = support.span_empty;
const submodule = support.submodule;
const subscript_names = support.subscript_names;
const typed_alias = support.typed_alias;
const typed_dictionary_entry = support.typed_dictionary_entry;
const typed_if = support.typed_if;
const typed_metadata = support.typed_metadata;
const typed_named_entry = support.typed_named_entry;
const typed_named_fields = support.typed_named_fields;
const typed_through = support.typed_through;
const upto = support.upto;

pub const MatchQuery = struct {
    member: []const u8,
    module: []const u8,
    source: []const u8,
    view: View,
};

pub const Semantic = SemanticType(Rules);

pub const Rules = struct {
    pub const BindingKind = python_semantic.BindingKind;
    pub const Extension = python_semantic.Extension;
    pub const Namespace = python_semantic.Namespace;
    pub const ScopeKind = python_semantic.ScopeKind;

    pub const BindingExtension = struct {
        branch: u32,
        declared: ?Rules.BindingKind,
        flags: BindingFlags,
        order: u32,
    };

    pub const Options = struct {
        builtins: []const []const u8,
        captures: []const u32 = &.{},
        future_annotations: bool = false,
        module_annotations: bool = false,
        module_conditional_annotations: bool = false,
        package_init: bool = false,
        scoping: Scoping,
        version: PythonVersion,
    };

    pub const ReferenceExtension = struct {
        branch: u32,
        flags: ReferenceFlags,
        order: u32,
        relocated_by: u16,
    };

    pub const ScopeExtension = struct {
        annotation_conditional_first: u32 = none,
        annotation_first: u32 = none,
        binds_annotations: bool = false,
        class_lookup: ClassLookup = .found,
        has_inlined: bool = false,
        inlined_host: u32 = none,
    };

    pub const pick: Pick = .newest;
    pub const scopes_in_walk_order: bool = true;
    pub const build = semantic_build;
    pub const class_of = python_semantic.BindingKind.class_of;
    pub const name_hash = identifier.hash;
    pub const scope_class_of = python_semantic.ScopeKind.class_of;
    pub const spelling = spelling_of;

    pub fn names_equal(pair: *const NamePair) bool {
        assert(pair.left.len <= std.math.maxInt(u32));
        assert(pair.right.len <= std.math.maxInt(u32));

        return identifier.equal(pair.left, pair.right);
    }

    pub fn after_resolve(semantic: *Semantic, source: []const u8, options: *const Options) void {
        assert(references_sorted(semantic.reference_slice()));
        assert(source.len <= std.math.maxInt(u32));
        assert(options.builtins.len <= std.math.maxInt(u32));

        if (options.scoping == .block) outer.block_scopes(semantic, source, options);

        outer.implicit_names(semantic, source, options);
        outer.mark_exports(semantic, source);
    }

    pub fn binds_in(kind: Rules.BindingKind, wanted: Rules.Namespace) bool {
        assert(wanted == .value);
        if (kind == .annotation) return false;

        return kind.answers();
    }

    pub fn chains_with(pair: ChainPairType(Rules.BindingKind)) bool {
        assert(Rules.namespace_of(pair.previous) == Rules.namespace_of(pair.kind));

        return true;
    }

    pub fn crosses(scope: Rules.ScopeKind) bool {
        if (scope == .class) return false;

        const result = scope == .function or scope == .lambda;

        if (scope == .class) assert(!result);

        return result;
    }

    pub fn fallback(reference: *const Reference, dynamic_seen: bool) Resolution {
        assert(reference.resolution == .unresolved);
        assert(reference.namespace == .value);

        return if (dynamic_seen) .maybe else .unresolved;
    }

    pub fn is_builtin(name: []const u8, options: *const Options) bool {
        assert(name.len > 0);

        if (identifier.is_ascii(name)) return outer.builtin_named(name, options);

        var buffer: [identifier.bytes_max]u8 = undefined;

        return outer.builtin_named(identifier.normalized(name, &buffer), options);
    }

    pub fn lands(kind: Rules.BindingKind, scope: Rules.ScopeKind) bool {
        if (kind != .named) return true;
        if (scope != .comprehension) return true;

        const result = kind != .named or scope != .comprehension;

        if (kind != .named) assert(result);

        return result;
    }

    pub fn order_max(reference: *const Reference, position: Position) ?u32 {
        assert(reference.name.end() >= reference.name.offset);
        if (position.redirected) assert(position.crossed_function);

        if (reference.context == .store) return null;
        if (position.crossed_function) return order_last;
        if (reference.extension.flags.deferred) return order_last;

        return reference.extension.order;
    }

    pub fn order_min(held: *const Binding) u32 {
        assert(held.scope != none);
        assert(held.name.end() >= held.name.offset);

        if (held.from == none) return none;

        assert(held.extension.order <= order_last);

        return if (held.extension.flags.annotation_local) 0 else held.extension.order;
    }

    pub fn namespace_of(kind: Rules.BindingKind) Rules.Namespace {
        assert(@backingInt(kind) < @typeInfo(Rules.BindingKind).@"enum".field_names.len);

        return .value;
    }

    pub fn priority_scope(
        semantic: *const Semantic,
        reference: *const Reference,
        start: u32,
    ) ?u32 {
        assert(reference.scope < semantic.scope_count());
        assert(start < semantic.scope_count());

        if (start != reference.scope) return null;
        if (!reference.extension.flags.class_first) return null;

        return outer.enclosing_class_of(semantic, start);
    }

    pub fn retry_namespace(reference: *const Reference) ?Rules.Namespace {
        assert(reference.namespace == .value);

        return null;
    }

    pub fn skips(scope: Rules.ScopeKind, position: Position) bool {
        if (scope != .class) return false;
        if (position.start) return false;

        const result = scope == .class and !position.start and !position.from_type;

        if (position.start) assert(!result);

        return result;
    }

    pub fn start_scope(
        semantic: *const Semantic,
        source: []const u8,
        reference: *const Reference,
    ) u32 {
        assert(reference.scope < semantic.scope_count());
        assert(reference.name.end() <= source.len);

        const query: outer.NameQuery = .{
            .name = spelling_of(semantic, source, reference),
            .source = source,
        };

        return outer.start_of(semantic, &query, reference);
    }

    pub fn types(scope: Rules.ScopeKind) bool {
        if (scope == .class) return false;

        const result = scope == .type or scope == .type_alias;

        if (scope == .class) assert(!result);

        return result;
    }

    pub fn visible(
        held: *const Binding,
        reference: *const Reference,
        scope: Rules.ScopeKind,
        position: Position,
    ) bool {
        assert(held.scope != none);
        assert(held.name.end() >= held.name.offset);
        if (position.redirected) assert(position.crossed_function);

        if (reference.context == .store) return held.kind.binds();

        if (held.from == none) {
            assert(held.kind != .comprehension_variable);

            return false;
        }

        const flags = reference.extension.flags;
        const offset = reference.name.offset;
        const crossed = position.crossed_function;
        const positional = !flags.deferred and !position.redirected;

        if (held.extension.flags.annotation_local) return flags.annotation and offset >= held.from;

        if (reference.context == .delete) {
            if (!position.start) return false;
        }

        if (!positional) {
            if (crossed) return true;
            if (held.kind == .deletion) return held.from <= offset;
            return true;
        }

        if (crossed) return true;

        assert(Rules.order_max(reference, position) == reference.extension.order);

        if (held.extension.order > reference.extension.order) return false;
        if (held.kind == .deletion) return held.from <= offset;

        const classed = scope == .class and held.kind != .named and held.kind != .assignment;
        const ordered = classed or
            held.kind.defines() or
            held.kind == .except_variable or
            held.kind == .match_capture or
            held.extension.flags.deferred_store;

        return !ordered or held.from <= offset;
    }
};

pub const BranchOrder = struct {
    ancestor: ?u32,
    branch: ?u32,
};

pub const BranchPair = struct {
    left: u32,
    right: u32,
};

pub const ChainLink = struct {
    answering: u32,
    undeclared: u32,
};

pub const ClassLookup = enum {
    found,
    hidden,
    missing,
};

pub const ExportOrigin = enum {
    assignment,
    call,
};

pub const Extension = struct {
    branches: ArrayType(Branch),
    exports: ArrayType(Span),
    exports_assigned: bool,
    exports_exact: bool,
    exports_origin: ArrayType(ExportOrigin),
    exports_removed: ArrayType(Span),
    has_future_annotations: bool,
    inlining: Inlining,
    links: ArrayType(ChainLink),
    spelled: ArrayType(Spelled),
    spellings: ArrayType(u8),
    uses: NameUses,
    version: PythonVersion,

    pub fn init(
        extension: *Extension,
        gpa: std.mem.Allocator,
        limits: *const Semantic.Limits,
    ) std.mem.Allocator.Error!void {
        assert(limits.binding_count_max > 0);
        assert(limits.binding_count_max <= spelling_count_max);
        assert(limits.fact_count_max > 0);
        assert(limits.reference_count_max <= spelling_count_max);

        extension.branches = try .init(gpa, limits.binding_count_max);
        errdefer extension.branches.deinit(gpa);

        extension.exports = try .init(gpa, limits.fact_count_max);
        errdefer extension.exports.deinit(gpa);

        extension.exports_origin = try .init(gpa, limits.fact_count_max);
        errdefer extension.exports_origin.deinit(gpa);

        extension.exports_removed = try .init(gpa, limits.fact_count_max);
        errdefer extension.exports_removed.deinit(gpa);

        try extension.inlining.init(gpa, limits);
        errdefer extension.inlining.deinit(gpa);

        extension.links = try .init(gpa, limits.binding_count_max);
        errdefer extension.links.deinit(gpa);

        const spelled_count_max = limits.binding_count_max + limits.reference_count_max;

        extension.spelled = try .init(gpa, spelled_count_max);
        errdefer extension.spelled.deinit(gpa);

        const spelling_bytes_max = limits.binding_count_max * spelling_bytes_per_binding;

        extension.spellings = try .init(gpa, spelling_bytes_max);
        errdefer extension.spellings.deinit(gpa);

        try extension.uses.init(gpa, limits);
        extension.exports_assigned = false;
        extension.exports_exact = true;
        extension.has_future_annotations = false;
        extension.version = .py310;

        assert(extension.branches.empty());
        assert(extension.exports.empty());
        assert(extension.exports_origin.empty());
        assert(extension.spelled.empty());
        assert(extension.spellings.empty());
    }

    pub fn deinit(extension: *Extension, gpa: std.mem.Allocator) void {
        assert(extension.branches.count() <= extension.branches.capacity());
        assert(extension.exports.count() <= extension.exports.capacity());
        assert(extension.exports_origin.count() == extension.exports.count());
        assert(extension.exports_removed.count() <= extension.exports_removed.capacity());

        extension.uses.deinit(gpa);
        extension.spellings.deinit(gpa);
        extension.spelled.deinit(gpa);
        extension.links.deinit(gpa);
        extension.inlining.deinit(gpa);
        extension.exports_removed.deinit(gpa);
        extension.exports_origin.deinit(gpa);
        extension.exports.deinit(gpa);
        extension.branches.deinit(gpa);
        extension.* = undefined;
    }

    pub fn clear(extension: *Extension) void {
        extension.branches.clear();
        extension.exports.clear();
        extension.exports_origin.clear();
        extension.exports_removed.clear();
        extension.inlining.clear();
        extension.links.clear();
        extension.spelled.clear();
        extension.spellings.clear();
        extension.uses.clear();

        extension.exports_assigned = false;
        extension.exports_exact = true;
        extension.has_future_annotations = false;
        extension.version = .py310;

        assert(extension.branches.empty());
        assert(extension.exports.empty());
        assert(extension.exports_origin.empty());
        assert(extension.spelled.empty());
        assert(extension.spellings.empty());
    }
};

pub const Spelled = struct {
    offset: u32,
    text: Span,
};

pub const AnnotationScratch = struct {
    decoded: literal.Buffer,
    events: Events,
    origins: literal.Origins,
    parser: Parser,
    raw: ArrayType(Kind),
    shifts: ArrayType(EvaluationOrder.Shift),
    tokens: Tokens,
    tree: Tree,

    pub const Limits = struct {
        node_count_max: u32,
        token_count_max: u32,
        tree_node_count_max: u32,
    };

    pub fn init(
        scratch: *AnnotationScratch,
        gpa: std.mem.Allocator,
        limits: *const Limits,
    ) std.mem.Allocator.Error!void {
        assert(limits.node_count_max > 0);
        assert(limits.token_count_max > 0);
        assert(limits.tree_node_count_max > 0);

        try scratch.events.init(gpa, limits.node_count_max * 4);
        errdefer scratch.events.deinit(gpa);

        scratch.decoded = try .init(gpa, annotation_bytes_max);
        errdefer scratch.decoded.deinit(gpa);

        scratch.origins = try .init(gpa, annotation_bytes_max);
        errdefer scratch.origins.deinit(gpa);

        scratch.raw = try .init(gpa, limits.token_count_max);
        errdefer scratch.raw.deinit(gpa);

        scratch.shifts = try .init(gpa, limits.tree_node_count_max);
        errdefer scratch.shifts.deinit(gpa);

        scratch.tokens = try .init(gpa, limits.token_count_max);
        errdefer scratch.tokens.deinit(gpa);

        scratch.tree = try .init(gpa, .{
            .diagnostic_count_max = annotation_depth_max,
            .node_count_max = limits.node_count_max,
        });
        scratch.parser = undefined;

        assert(scratch.raw.capacity() == scratch.tokens.items.capacity());
        assert(scratch.tree.count() == 0);
        assert(scratch.decoded.capacity() == scratch.origins.capacity());
    }

    pub fn deinit(scratch: *AnnotationScratch, gpa: std.mem.Allocator) void {
        assert(scratch.raw.capacity() == scratch.tokens.items.capacity());
        assert(scratch.decoded.capacity() == scratch.origins.capacity());

        scratch.tree.deinit(gpa);
        scratch.tokens.deinit(gpa);
        scratch.shifts.deinit(gpa);
        scratch.raw.deinit(gpa);
        scratch.origins.deinit(gpa);
        scratch.events.deinit(gpa);
        scratch.decoded.deinit(gpa);
        scratch.* = undefined;
    }

    fn decoded_clear(scratch: *AnnotationScratch) void {
        scratch.decoded.clear();
        scratch.origins.clear();

        assert(scratch.decoded.empty());
        assert(scratch.origins.empty());
    }

    fn decoded_truncate(scratch: *AnnotationScratch, count: u32) void {
        assert(count <= scratch.decoded.count());
        assert(count <= scratch.origins.count());

        scratch.decoded.truncate(count);
        scratch.origins.truncate(count);
    }

    fn clear(scratch: *AnnotationScratch) void {
        scratch.raw.clear();
        scratch.tokens.clear();
        scratch.tree.clear();

        assert(scratch.raw.empty());
        assert(scratch.tree.count() == 0);
    }
};

pub const BindingFlags = packed struct(u16) {
    alias: bool = false,
    annotation_local: bool = false,
    deferred_store: bool = false,
    deleted: bool = false,
    export_assigned: bool = false,
    export_explicit: bool = false,
    implicit_cell: bool = false,
    mangled: bool = false,
    overload: bool = false,
    private: bool = false,
    redirected: bool = false,
    restored: bool = false,
    shadowed: bool = false,
    stored_outside: bool = false,
    type_checking: bool = false,
    unpacked: bool = false,
};

pub const BindingKind = enum {
    annotation,
    assignment,
    augmented,
    class_definition,
    comprehension_variable,
    deletion,
    except_variable,
    function_definition,
    future_import,
    global,
    import,
    import_from,
    import_star,
    loop_variable,
    match_capture,
    named,
    nonlocal,
    parameter,
    submodule_import,
    type_alias,
    type_parameter,
    with_variable,

    pub fn answers(kind: BindingKind) bool {
        const result = switch (kind) {
            .annotation, .global, .nonlocal => false,
            else => true,
        };

        if (kind == .deletion) assert(result);
        if (!result) assert(!kind.binds());

        return result;
    }

    pub fn class_of(kind: BindingKind) BindingClass {
        const class: BindingClass = switch (kind) {
            .annotation,
            .assignment,
            .augmented,
            .comprehension_variable,
            .except_variable,
            .loop_variable,
            .match_capture,
            .named,
            .with_variable,
            => .local,
            .class_definition, .type_alias, .type_parameter => .type,
            .deletion, .global, .nonlocal => .other,
            .function_definition => .function,
            .future_import, .import, .import_from, .import_star, .submodule_import => .import,
            .parameter => .parameter,
        };

        if (kind.imports()) assert(class == .import);
        if (kind == .deletion) assert(class == .other);

        return class;
    }

    pub fn binds(kind: BindingKind) bool {
        const result = switch (kind) {
            .annotation, .deletion, .global, .nonlocal => false,
            else => true,
        };

        if (kind.imports()) assert(result);
        if (kind.defines()) assert(result);

        return result;
    }

    pub fn defines(kind: BindingKind) bool {
        const result = kind == .class_definition or kind == .function_definition;

        if (result) assert(!kind.imports());
        if (kind == .assignment) assert(!result);

        return result;
    }

    pub fn imports(kind: BindingKind) bool {
        const result = switch (kind) {
            .future_import, .import, .import_from, .import_star, .submodule_import => true,
            else => false,
        };

        if (kind == .parameter) assert(!result);
        if (kind == .import_star) assert(result);

        return result;
    }
};

pub const Branch = struct {
    node: u32,
    parent: u32,
};

pub const Namespace = enum {
    value,
};

pub const Qualified = union(enum) {
    builtin,
    local: u32,
    relative: u32,
    resolved,
    unresolved,
};

pub const ReferenceFlags = packed struct(u10) {
    annotation: bool = false,
    cell_missing: bool = false,
    class_first: bool = false,
    deferred: bool = false,
    deleted: bool = false,
    forward: bool = false,
    free_missing: bool = false,
    mangled: bool = false,
    type_checking: bool = false,
    typing_only: bool = false,
};

pub const ScopeKind = enum {
    class,
    comprehension,
    function,
    lambda,
    module,
    type,
    type_alias,

    pub fn class_of(kind: ScopeKind) ScopeClass {
        const class: ScopeClass = switch (kind) {
            .class => .type,
            .comprehension => .block,
            .function, .lambda => .function,
            .module => .module,
            .type, .type_alias => .other,
        };

        if (kind == .module) assert(class == .module);

        return class;
    }
};

pub const Scoping = enum {
    block,
    flow,
};

pub const SemanticInput = struct {
    builtins: []const []const u8,
    mangling: bool = true,
    package_init: bool = false,
    raw: []const Kind,
    scoping: Scoping = .block,
    source: []const u8,
    stub: bool = false,
    tokens: []const Token,
    tree: *const Tree,
    version: PythonVersion,
};

const AncestorCheck = struct {
    ancestor: u32,
    node: u32,
};

const BlockCache = struct {
    block: u32,
    node: u32,
};

const CallChild = struct {
    call: View,
    child: View,
};

const DeclaredBinding = struct {
    flags: BindingFlags,
    kind: BindingKind,
    name: Span,
    node: u32,
    scope: u32,
    visible: u32,
};

const ImportFact = struct {
    binding: ?u32,
    kind: FactKind,
    local: Span,
    remote: Span,
    specifier: Span,
};

const LoopEdge = struct {
    bound: u32,
    read: u32,
    stop: u32,
};

const LoopStep = struct {
    bound: u32,
    child: u32,
    loop: u32,
    read: u32,
};

const NodePair = struct {
    child: u32,
    parent: u32,
};

const NodeRange = struct {
    end: u32,
    start: u32,
};

const Parsed = enum {
    overflow,
    parsed,
    refused,
};

const QualifiedMember = struct {
    member: []const u8,
    module: []const u8,
};

const Read = enum {
    default,
    header,
    inside,
};

const ScopePlacement = struct {
    node: u32,
    parent: u32,
};

const ScopeTarget = struct {
    node: u32,
    scope: u32,
};

const Usage = struct {
    context: Context,
    kind: ?BindingKind,
    unpacked: bool,
};

const VisibleBinding = struct {
    flags: BindingFlags,
    kind: BindingKind,
    mangled: bool,
    name: Span,
    node: u32,
    visible: u32,
};

const Builder = struct {
    annotation_root: ?u32,
    annotation_scratch: *AnnotationScratch,
    block_cache: [block_cache_count]BlockCache,
    branch_depth: u32,
    branch_stack: [branch_depth_max]u32,
    declares_outer: bool,
    decorator_run: [decorator_depth_max]bool,
    deferred_type_root: ?u32,
    depth: u32,
    evaluation: EvaluationOrder,
    future_annotations: bool,
    inlines_comprehensions: bool,
    lazy_annotations: bool,
    mangling: bool,
    module_annotations: bool,
    module_conditional_annotations: bool,
    outcome: Structure,
    overload_pending: bool,
    raw: []const Kind,
    scoping: Scoping,
    semantic: *Semantic,
    source: []const u8,
    spelling_cache: [spelling_cache_count]Span,
    stack: [scope_depth_max]u32,
    statement_part: NodeRange,
    store_count: u32,
    stub: bool,
    tokens: []const Token,
    tree: *const Tree,
    tree_depth: u32,
    type_checking_block: ?u32,
    type_definition_root: ?u32,
    version: PythonVersion,

    fn init(semantic: *Semantic, input: *const SemanticInput, scratch: *AnnotationScratch) Builder {
        assert(input.tokens.len == input.raw.len);
        assert(input.source.len <= std.math.maxInt(u32));

        return .{
            .annotation_root = null,
            .annotation_scratch = scratch,
            .block_cache = @splat(.{ .block = none, .node = none }),
            .branch_depth = 0,
            .branch_stack = undefined,
            .declares_outer = false,
            .decorator_run = @splat(false),
            .deferred_type_root = null,
            .depth = 0,
            .evaluation = .init(input.tree, &scratch.shifts),
            .future_annotations = false,
            .inlines_comprehensions = input.version.at_least(.py312),
            .lazy_annotations = input.version.at_least(.py314),
            .mangling = input.mangling,
            .module_annotations = false,
            .module_conditional_annotations = false,
            .outcome = .complete,
            .overload_pending = false,
            .raw = input.raw,
            .scoping = input.scoping,
            .semantic = semantic,
            .source = input.source,
            .spelling_cache = @splat(.empty),
            .stack = undefined,
            .statement_part = .{ .end = 0, .start = 0 },
            .store_count = 0,
            .stub = input.stub,
            .tokens = input.tokens,
            .tree = input.tree,
            .tree_depth = 0,
            .type_checking_block = null,
            .type_definition_root = null,
            .version = input.version,
        };
    }

    fn collect(builder: *Builder) void {
        if (builder.tree.count() == 0) return;

        builder.branch_stack[0] = 0;
        builder.branch_depth = 1;
        builder.stack[0] = 0;
        builder.depth = 1;

        var steps = walk(Tree, builder.tree);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            switch (step) {
                .enter => |node| builder.entered(node),
                .leave => |node| {
                    assert(builder.tree_depth > 0);

                    builder.tree_depth -= 1;

                    builder.leave(node);
                },
            }
        }

        assert(steps.node == null);
        assert(builder.tree_depth == 0);
    }

    fn entered(builder: *Builder, node: u32) void {
        const slot = builder.tree_depth;

        assert(node < builder.tree.count());

        builder.overload_pending = slot < decorator_depth_max and builder.decorator_run[slot];

        builder.decorator_note(node);
        builder.enter(node);
        builder.tree_depth += 1;

        if (builder.tree_depth < decorator_depth_max) {
            builder.decorator_run[builder.tree_depth] = false;
        }

        assert(builder.tree_depth == slot + 1);
    }

    fn decorator_note(builder: *Builder, node: u32) void {
        const slot = builder.tree_depth;

        assert(node < builder.tree.count());

        if (slot >= decorator_depth_max) return;

        if (builder.kind_of(node) != .decorator) {
            builder.decorator_run[slot] = false;

            return;
        }

        builder.decorator_run[slot] = builder.decorator_run[slot] or builder.overloads(node);
    }

    fn overloads(builder: *const Builder, decorator: u32) bool {
        assert(builder.kind_of(decorator) == .decorator);

        const expression = builder.view_of(decorator).child_first() orelse return false;
        const name = name_last(builder.source, bare(expression)) orelse return false;

        assert(expression.index() > decorator);

        return identifier.equal(name, "overload");
    }

    fn branch_current(builder: *const Builder) u32 {
        assert(builder.branch_depth > 0);
        assert(builder.branch_depth <= branch_depth_max);

        return builder.branch_stack[builder.branch_depth - 1];
    }

    fn scope_current(builder: *const Builder) u32 {
        assert(builder.depth > 0);
        assert(builder.depth <= scope_depth_max);

        return builder.stack[builder.depth - 1];
    }

    fn reading_scope(builder: *const Builder, node: u32) u32 {
        const scope = builder.scope_current();
        const held = builder.semantic.scope_at(scope);

        assert(node < builder.tree.count());

        switch (held.kind) {
            .type, .type_alias => return scope,
            else => {},
        }

        if (held.parent == none) return scope;

        const read = builder.read_of(node);
        if (read == .inside) return scope;

        assert(held.parent < builder.semantic.scope_count());

        const parent = builder.semantic.scope_at(held.parent);

        if (read != .default) return held.parent;
        if (held.kind != .function) return held.parent;
        if (parent.kind != .type) return held.parent;

        assert(parent.parent != none);

        return parent.parent;
    }

    fn read_of(builder: *const Builder, node: u32) Read {
        assert(node < builder.tree.count());

        var below: u32 = none;
        var held = builder.tree.rise_of(node).top;

        for (0..builder.tree.count()) |_| {
            const parent = builder.tree.parent_of(held) orelse return .inside;
            const kind = builder.kind_of(parent);

            if (!opens_a_scope(kind)) {
                below = held;
                held = builder.tree.rise_of(parent).top;

                continue;
            }

            assert(parent < held);

            switch (kind) {
                .async_function_def, .function_def => {
                    if (builder.kind_of(held) == .block) return .inside;
                    if (builder.kind_of(held) != .arguments) return .header;

                    assert(below != none);

                    return if (builder.kind_of(below) == .arg) .header else .default;
                },
                .lambda => {
                    if (builder.tree.sibling_next_of(held) == null) return .inside;
                    return .default;
                },
                .dict_comp, .generator_exp, .list_comp, .set_comp => {},
                else => return .inside,
            }

            if (builder.kind_of(held) != .comprehension) return .inside;
            if (builder.clause_first(parent) != held) return .inside;
            if ((builder.iterable_of(held) orelse none) == below) return .header;
            return .inside;
        }

        return .inside;
    }

    fn clause_first(builder: *const Builder, node: u32) ?u32 {
        assert(node < none);

        const held = builder.view_of(node).child_first_of(.comprehension) orelse return null;

        assert(held.index() > node);
        assert(held.kind() == .comprehension);

        return held.index();
    }

    fn iterable_of(builder: *const Builder, node: u32) ?u32 {
        assert(node < none);

        const first = builder.tree.child_first_of(node) orelse return null;
        const second = builder.tree.sibling_next_of(first);

        assert(first > node);
        if (second) |held| assert(held > first);

        return second;
    }

    fn view_of(builder: *const Builder, node: u32) View {
        assert(node < builder.tree.count());
        assert(builder.tokens.len == builder.raw.len);

        return View.init(builder.tree, builder.tokens, builder.raw, node);
    }

    fn kind_of(builder: *const Builder, node: u32) Kind {
        assert(node < builder.tree.count());

        const kind = builder.tree.kind_at(node);

        assert(kind.is_node());

        return kind;
    }

    fn text_of(builder: *const Builder, name: Span) []const u8 {
        assert(name.end() <= builder.source.len);
        assert(builder.source.len <= std.math.maxInt(u32));

        return name.text(builder.source);
    }

    fn outcome_truncate(builder: *Builder, resource: Resource) void {
        assert(builder.semantic.scope_count() > 0);

        if (builder.outcome == .complete) builder.outcome = .{ .truncated = resource };

        assert(builder.outcome != .complete);
    }

    fn enter(builder: *Builder, node: u32) void {
        assert(node < none);

        const kind = builder.kind_of(node);

        assert(builder.depth > 0);
        assert(builder.branch_depth > 0);

        if (builder.opens_a_branch(node, kind)) builder.branch_open(node);

        if (builder.type_checking_block == null) {
            if (builder.guards_type_checking(node, kind)) builder.type_checking_block = node;
        }

        if (builder.annotation_root == null) {
            if (builder.annotates(node)) builder.annotation_root = node;
        }

        if (builder.type_definition_root == null) {
            if (builder.defines_a_type(node, kind)) builder.type_definition_root = node;
        }

        if (builder.deferred_type_root == null) {
            if (builder.defers_a_type(node, kind)) builder.deferred_type_root = node;
        }

        if (kind == .block) {
            if (builder.tree.parent_of(node)) |parent| {
                assert(may_have_block(builder.kind_of(parent)));
            }
        }

        if (kind == .assign) builder.evaluation.assign_enter(node);

        if (kind == .constant) builder.annotation_string(node);
        if (kind == .call) builder.evaluation.call_enter(node);

        builder.statement(node, kind);

        if (builder.type_parameters_of(node, kind)) |held| {
            builder.scope_enter(held);
            builder.type_parameters(node);
        }

        if (opens_a_scope(kind)) {
            if (kind != .class_def) {
                builder.scope_enter(node);
                builder.scope_entered(node, kind);
            }
        }

        if (builder.bodies_a_class(node, kind)) {
            const held = builder.tree.parent_of(node).?;

            builder.scope_enter(held);
            builder.scope_entered(held, .class_def);
        }
    }

    fn bodies_a_class(builder: *const Builder, node: u32, kind: Kind) bool {
        assert(kind == builder.kind_of(node));

        if (kind != .block) return false;

        const parent = builder.tree.parent_of(node) orelse return false;

        assert(parent < node);

        return builder.kind_of(parent) == .class_def;
    }

    fn type_parameters_of(builder: *const Builder, node: u32, kind: Kind) ?u32 {
        assert(kind == builder.kind_of(node));

        switch (kind) {
            .async_function_def, .class_def, .function_def, .type_alias => {},
            else => return null,
        }

        const held = builder.view_of(node).child_first_of(.type_params) orelse return null;

        assert(held.index() > node);

        return held.index();
    }

    fn leave(builder: *Builder, node: u32) void {
        assert(node < none);

        const kind = builder.kind_of(node);

        assert(builder.depth > 0);
        assert(builder.branch_depth > 0);

        if (kind == .except_handler) builder.unhandled(node);
        if (kind == .call) builder.evaluation.call_leave(node);
        if (builder.annotation_root == node) builder.annotation_root = null;
        if (builder.type_checking_block == node) builder.type_checking_block = null;
        if (builder.type_definition_root == node) builder.type_definition_root = null;
        if (builder.deferred_type_root == node) builder.deferred_type_root = null;

        if (builder.opens_a_branch(node, kind)) {
            if (builder.branch_depth > 1) {
                const top = builder.branch_current();

                if (builder.semantic.extension.branches.get(
                    top,
                ).node == node) builder.branch_depth -= 1;
            }
        }

        if (opens_a_scope(kind)) {
            if (kind != .class_def) builder.depth_pop();
        }

        if (builder.bodies_a_class(node, kind)) builder.depth_pop();
        if (builder.type_parameters_of(node, kind) != null) builder.depth_pop();
    }

    fn depth_pop(builder: *Builder) void {
        assert(builder.depth > 0);
        assert(builder.depth <= scope_depth_max);

        if (builder.depth > 1) builder.depth -= 1;
    }

    fn back_edges(builder: *const Builder) void {
        const semantic = builder.semantic;

        assert(semantic.scope_count() > 0);

        for (semantic.references.slice()) |*reference| {
            if (!reference.dead_zone) continue;

            const binding = semantic.at(reference.resolution.bound);
            if (binding.node == none) continue;
            if (reference.node == none) continue;

            const stop = semantic.scope_at(binding.scope).node;

            if (builder.loops_back(.{
                .bound = binding.node,
                .read = reference.node,
                .stop = stop,
            })) reference.dead_zone = false;
        }
    }

    fn loops_back(builder: *const Builder, edge: LoopEdge) bool {
        const tree = builder.tree;

        assert(edge.read < tree.count());
        assert(edge.bound < tree.count());

        var child = tree.rise_of(edge.read).top;

        for (0..tree.count()) |_| {
            const parent = tree.parent_of(child) orelse return false;
            if (parent < edge.stop) return false;

            if (builder.repeats(.{
                .bound = edge.bound,
                .child = child,
                .loop = parent,
                .read = edge.read,
            })) return true;

            if (parent == edge.stop) return false;

            child = tree.rise_of(parent).top;
        }

        return false;
    }

    fn repeats(builder: *const Builder, step: LoopStep) bool {
        assert(builder.tree.parent_of(step.child) == step.loop);
        assert(builder.within(.{ .ancestor = step.child, .node = step.read }));
        assert(step.bound < builder.tree.count());

        const view = builder.view_of(step.loop);

        switch (view.kind()) {
            .async_for, .@"for" => {
                const body = view.child_first_of(.block) orelse return false;

                return step.child == body.index() and
                    builder.within(.{ .ancestor = step.child, .node = step.bound });
            },
            .@"while" => {
                const body = view.child_first_of(.block) orelse return false;
                const condition = view.child_first() orelse return false;
                const iterated = step.child == body.index() or step.child == condition.index();
                if (!iterated) return false;

                const rebound = builder.within(.{ .ancestor = body.index(), .node = step.bound }) or
                    builder.within(.{ .ancestor = condition.index(), .node = step.bound });

                return rebound;
            },
            .dict_comp, .generator_exp, .list_comp, .set_comp => {
                const clause = view.child_first_of(.comprehension) orelse return false;
                const target = clause.child_first() orelse return false;
                const iterable = target.sibling_next() orelse return false;
                if (builder.within(.{ .ancestor = iterable.index(), .node = step.read })) {
                    return false;
                }

                return builder.within(.{ .ancestor = step.loop, .node = step.bound });
            },
            else => return false,
        }
    }

    fn within(builder: *const Builder, check: AncestorCheck) bool {
        assert(check.node < builder.tree.count());
        assert(check.ancestor < builder.tree.count());

        const end = builder.evaluation.subtree_end(check.ancestor);

        return check.ancestor <= check.node and check.node < end;
    }

    fn opens_a_branch(builder: *const Builder, node: u32, kind: Kind) bool {
        assert(kind == builder.kind_of(node));

        switch (kind) {
            .except_handler, .finally_clause, .match_case, .@"try", .try_star => return true,
            .block, .else_clause => {},
            else => return false,
        }

        const parent = builder.tree.parent_of(node) orelse return false;

        assert(parent < node);

        return switch (builder.kind_of(parent)) {
            .@"if" => true,
            .async_with, .with => kind == .block,
            else => false,
        };
    }

    fn branch_open(builder: *Builder, node: u32) void {
        assert(node < none);

        const parent = builder.branch_current();

        assert(parent < builder.semantic.extension.branches.count());

        if (builder.branch_depth >= branch_depth_max) {
            builder.outcome = .too_deep;

            return;
        }

        const index = builder.semantic.extension.branches.count();

        if (builder.semantic.extension.branches.full()) {
            builder.outcome = .too_deep;

            return;
        }

        builder.semantic.extension.branches.push(.{ .node = node, .parent = parent });
        builder.branch_stack[builder.branch_depth] = index;
        builder.branch_depth += 1;

        assert(builder.branch_current() == index);
    }

    fn guards_type_checking(builder: *const Builder, node: u32, kind: Kind) bool {
        assert(kind == builder.kind_of(node));

        if (kind != .block) return false;

        const parent = builder.tree.parent_of(node) orelse return false;
        if (builder.kind_of(parent) != .@"if") return false;

        if (builder.tree.parent_of(parent)) |grand| {
            if (builder.kind_of(grand) == .else_clause) return false;
        }

        const first = builder.view_of(parent).child_first() orelse return false;
        const condition = bare(first);

        assert(condition.index() > parent);

        return switch (condition.kind()) {
            .name_node => builder.name_is_type_checking(condition.text(builder.source)),
            .attribute => builder.attribute_is_type_checking(condition),
            else => false,
        };
    }

    fn name_is_type_checking(builder: *const Builder, name: []const u8) bool {
        assert(name.len > 0);
        assert(builder.scope_current() < builder.semantic.scope_count());

        if (identifier.equal(name, "TYPE_CHECKING")) return true;

        const held = outer.binding_visible_now(builder.semantic, builder.scope_current(), &.{
            .name = name,
            .source = builder.source,
        }) orelse return false;

        if (held.kind != .import_from) return false;

        var buffer: [segment_count_max]Span = undefined;
        var out: ArrayType(Span) = .init_storage(&buffer);
        const qualified = remote_of(builder.source, builder.view_of(held.node), &out);

        if (qualified != .resolved) return false;
        if (out.count() != 2) return false;
        if (!outer.is_typing_module(builder.text_of(out.get(0)))) return false;
        return identifier.equal(builder.text_of(out.get(1)), "TYPE_CHECKING");
    }

    fn attribute_is_type_checking(builder: *const Builder, condition: View) bool {
        assert(condition.kind() == .attribute);
        assert(condition.span().end() <= builder.source.len);

        const attribute = attribute_name(builder.source, condition) orelse return false;
        if (!identifier.equal(attribute, "TYPE_CHECKING")) return false;

        const receiver = bare(condition.child_first() orelse return false);
        if (receiver.kind() != .name_node) return false;

        const text = receiver.text(builder.source);

        const held = outer.binding_visible_now(builder.semantic, builder.scope_current(), &.{
            .name = text,
            .source = builder.source,
        }) orelse return outer.is_typing_module(text);

        if (held.kind != .import) return false;

        const alias = builder.view_of(held.node).as_alias() orelse return false;
        var buffer: [segment_count_max]Span = undefined;
        var out: ArrayType(Span) = .init_storage(&buffer);

        alias.name_segments(&out) catch |err| switch (err) {
            error.Truncated => return false,
        };

        if (out.count() != 1) return false;
        return outer.is_typing_module(builder.text_of(out.get(0)));
    }

    fn annotation_string(builder: *Builder, node: u32) void {
        assert(node < none);

        const held = builder.view_of(node);
        const root = builder.type_root();

        if (!plain_string(held, builder.source)) return;

        if (root != null) {
            if (builder.inside_literal(node)) return;
        }

        if (builder.typed_of(held, root, &located_source) != .type) return;

        builder.annotation_scratch.decoded_clear();

        const first = builder.annotation_first(held, builder.source, &located_source) orelse return;

        builder.annotation_names(node, first);
    }

    fn inside_literal(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        var held = builder.tree.parent_of(node);

        assert(builder.type_root() != null);

        for (0..attribute_depth_max + 1) |_| {
            const current = held orelse return false;

            if (builder.kind_of(current) == .subscript) {
                if (builder.view_of(current).child_first()) |target| {
                    const name = name_last(builder.source, target) orelse "";
                    if (identifier.equal(name, "Literal")) return true;
                }
            }

            if (builder.type_root() == current) return false;

            held = builder.tree.parent_of(current);
        }

        return false;
    }

    fn annotation_first(
        builder: *const Builder,
        string: View,
        text: []const u8,
        located: *const Located,
    ) ?Pending {
        assert(plain_string(string, text));
        assert(located.origins.len <= std.math.maxInt(u32));

        const scratch = builder.annotation_scratch;
        const start = scratch.decoded.count();
        var positions = string.positions();

        assert(start == scratch.origins.count());

        for (0..positions_total(string.positions())) |_| {
            const position = positions.next() orelse break;
            const token = string.token_at(position).span();
            const written = scratch.decoded.count();

            const outcome = literal.decode_traced(
                token.text(text),
                &scratch.decoded,
                &scratch.origins,
            );

            if (outcome != .complete) {
                scratch.decoded_truncate(start);

                return null;
            }

            for (scratch.origins.slice()[written..]) |*origin| {
                if (origin.* == literal.origin_escaped) continue;

                origin.* = located.origin_at(token.offset + origin.*);
            }
        }

        const decoded: Span = .{ .offset = start, .length = scratch.decoded.count() - start };

        if (located.relocated == null) {
            const spelled = decoded.text(scratch.decoded.const_slice());

            if (simple_content(string, &.{ .decoded = spelled, .text = text })) |content| {
                scratch.decoded_truncate(start);

                return .{ .content = shifted(content, located.base), .relocated = null };
            }
        }

        const relocated = located.relocated orelse located.origin_at(string.span().offset);

        assert(decoded.end() == scratch.origins.count());

        return .{ .content = decoded, .relocated = relocated };
    }

    fn annotation_names(builder: *Builder, node: u32, first: Pending) void {
        assert(node < none);
        assert(first.content.length <= std.math.maxInt(u32) - first.content.offset);

        var found: [annotation_depth_max]Named = undefined;
        var stores: Stores = .{ .count = 0, .spans = undefined };
        const total = builder.annotation_parse(first, &found, &stores);
        const branch = builder.branch_current();
        const ending: u32 = @intCast(builder.source.len);
        const scope = builder.reading_scope(node);
        const type_checking = builder.type_checking_block != null;
        const order = builder.evaluation.order_of(node);

        assert(total <= annotation_depth_max);

        for (found[0..total]) |named| {
            const relocated_by = relocation_of(named) orelse continue;

            assert(named.name.end() <= builder.source.len);

            builder.refer(&.{
                .context = .load,
                .dead_zone = false,
                .extension = .{
                    .branch = branch,
                    .flags = .{
                        .annotation = true,
                        .deferred = true,
                        .forward = true,
                        .type_checking = type_checking,
                        .typing_only = true,
                    },
                    .order = order,
                    .relocated_by = relocated_by,
                },
                .name = named.name,
                .name_hash = name_hash(builder.text_of(named.name)),
                .namespace = .value,
                .node = node,
                .resolution = .unresolved,
                .scope = scope,
            });
        }

        for (stores.spans[0..stores.count]) |name| {
            assert(name.end() <= builder.source.len);

            _ = builder.record_visible(&.{
                .flags = .{ .deferred_store = true },
                .kind = .assignment,
                .mangled = false,
                .name = name,
                .node = node,
                .visible = ending,
            });
        }
    }

    fn annotation_parse(
        builder: *Builder,
        first: Pending,
        found: *[annotation_depth_max]Named,
        stores: *Stores,
    ) u32 {
        assert(first.content.length <= std.math.maxInt(u32) - first.content.offset);

        var nested: Nested = .{ .count = 0, .pending = undefined, .seen = 0 };
        var total: u32 = 0;
        var pending = first;

        assert(stores.count == 0);

        if (first.relocated == null) assert(first.content.offset > 0);

        for (0..annotation_nest_max + 1) |round| {
            switch (builder.annotation_parsed(pending, found, &total, &nested, stores)) {
                .overflow => {
                    stores.count = 0;

                    return 0;
                },
                .parsed => {},
                .refused => if (round == 0) return 0,
            }

            if (nested.count == 0) break;

            nested.count -= 1;
            pending = nested.pending[nested.count];
        }

        assert(total <= annotation_depth_max);
        assert(nested.seen <= annotation_nest_max);

        return total;
    }

    fn annotation_parsed(
        builder: *Builder,
        pending: Pending,
        found: *[annotation_depth_max]Named,
        total: *u32,
        nested: *Nested,
        stores: *Stores,
    ) Parsed {
        if (pending.relocated == null) assert(pending.content.offset > 0);

        const scratch = builder.annotation_scratch;
        const relocated = pending.relocated != null;

        const text = if (relocated)
            pending.content.text(scratch.decoded.const_slice())
        else
            builder.text_of(pending.content);

        const located: Located = if (relocated) .{
            .base = 0,
            .origins = scratch.origins.const_slice()[pending.content.offset..pending.content.end()],
            .relocated = pending.relocated,
        } else .{ .base = pending.content.offset, .origins = &.{}, .relocated = null };

        assert(total.* <= annotation_depth_max);
        assert(located.origins.len == if (relocated) text.len else 0);

        scratch.clear();

        lex_for(text, &scratch.tokens, builder.version) catch |err| switch (err) {
            error.Truncated => return .refused,
        };

        if (!relocated) {
            if (std.mem.findAny(u8, text, "\n\r") != null) scratch.tokens.layout_drop();
        }

        raw_of(Kind, scratch.tokens.slice(), &scratch.raw) catch |err| switch (err) {
            error.Truncated => return .refused,
        };

        const built = scratch.parser.build_for(
            text,
            scratch.tokens.slice(),
            scratch.raw.const_slice(),
            &scratch.events,
            &scratch.tree,
            builder.version,
        );

        assert(scratch.tokens.count() == scratch.raw.count());

        if (built != .complete) return .refused;
        if (scratch.tree.diagnostic_slice().len > 0) return .refused;

        const tokens = scratch.tokens.slice();
        const raw = scratch.raw.const_slice();
        const root = expression_root(&scratch.tree, tokens, raw) orelse return .refused;
        const rest = found[total.*..];
        const listed = annotation_names_of(&scratch.tree, tokens, raw, text, &located, rest);
        const added = listed orelse return .overflow;
        const expression = View.init(&scratch.tree, tokens, raw, root);

        total.* += added;

        annotation_stores_of(expression, text, &located, stores);
        builder.annotation_nested(expression, text, &located, nested);

        return .parsed;
    }

    fn annotation_nested(
        builder: *const Builder,
        root: View,
        text: []const u8,
        located: *const Located,
        nested: *Nested,
    ) void {
        assert(root.node < root.tree.count());
        assert(text.len <= std.math.maxInt(u32));
        assert(located.origins.len <= std.math.maxInt(u32));

        var steps = walk_from(Tree, root.tree, root.index());

        assert(nested.count <= nested.seen);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            const inner = switch (step) {
                .enter => |held| held,
                .leave => continue,
            };

            if (root.tree.kind_at(inner) != .constant) continue;

            const string = root.at(inner);
            if (!plain_string(string, text)) continue;
            if (builder.typed_of(string, root.index(), located) != .type) continue;
            if (nested.seen == annotation_nest_max) return;

            const pending = builder.annotation_first(string, text, located) orelse continue;

            nested.pending[nested.count] = pending;
            nested.count += 1;
            nested.seen += 1;
        }
    }

    fn typed_of(builder: *const Builder, string: View, root: ?u32, located: *const Located) Typed {
        assert(string.kind() == .constant);
        if (root) |held| assert(held < std.math.maxInt(u32));
        assert(located.origins.len <= std.math.maxInt(u32));

        var path: [typed_depth_max]u32 = undefined;
        var depth: u32 = 0;
        var child = string;

        for (0..typed_depth_max) |_| {
            if (root) |held| {
                if (child.index() == held) return .type;
            }

            const parent = child.parent() orelse return .value;

            path[depth] = child.index();
            depth += 1;

            const step: Typed = switch (parent.kind()) {
                .call => builder.typed_call(parent, path[0..depth], located),
                .subscript => builder.typed_subscript(parent, path[0..depth], located),
                .type_alias => typed_alias(&.{ .alias = parent, .child = child }),
                else => if (typed_through(parent.kind())) .climb else .value,
            };

            if (step != .climb) return step;

            child = parent;
        }

        return .value;
    }

    fn typed_call(
        builder: *const Builder,
        call: View,
        path: []const u32,
        located: *const Located,
    ) Typed {
        assert(path.len > 0);
        assert(call.node < call.tree.count());
        assert(located.origins.len <= std.math.maxInt(u32));

        const callee = call.child_first() orelse return .value;
        const child = call.at(path[path.len - 1]);

        assert(call.kind() == .call);

        if (callee.index() == child.index()) return .climb;

        const callable = builder.callable_of(callee, located) orelse return .value;
        const argument = builder.argument_of(&.{ .call = call, .child = child }, located);
        const named = argument.name orelse "";
        const keyword = argument.keyword;
        const positional = !keyword;
        const first = argument.ordinal == 0;
        const second = argument.ordinal == 1;

        return switch (callable) {
            .bool => .climb,
            .cast => typed_if(if (keyword) identifier.equal(named, "typ") else first),
            .mypy_extension => typed_if(if (argument.positionals > 0)
                positional and argument.positional == 0
            else
                identifier.equal(named, "type")),
            .named_tuple => if (keyword)
                typed_named_entry(call, path, &argument)
            else if (argument.positional == 0) .value else typed_named_fields(call, path),
            .new_type => typed_if(if (keyword) identifier.equal(named, "tp") else second),
            .type_alias_type => typed_if(if (keyword)
                identifier.equal(named, "value") or identifier.equal(named, "type_params")
            else
                second),
            .type_variable => typed_if(if (keyword)
                identifier.equal(named, "bound") or identifier.equal(named, "default")
            else
                argument.positional > 0),
            .typed_dictionary => if (keyword)
                .type
            else if (argument.positional == 0)
                .value
            else
                typed_dictionary_entry(call, path, .type),
        };
    }

    fn typed_subscript(
        builder: *const Builder,
        subscript: View,
        path: []const u32,
        located: *const Located,
    ) Typed {
        assert(subscript.node < subscript.tree.count());
        assert(located.origins.len <= std.math.maxInt(u32));

        const target = subscript.child_first() orelse return .value;

        assert(path.len > 0);

        assert(subscript.kind() == .subscript);

        if (target.index() == path[path.len - 1]) return .climb;

        const subscripted = builder.subscripted_of(target, located) orelse return .climb;

        return switch (subscripted) {
            .annotated => typed_metadata(subscript, path),
            .generic => .type,
            .literal => .literal,
            .typed_dictionary => typed_dictionary_entry(subscript, path, .value),
        };
    }

    fn callable_of(builder: *const Builder, callee: View, located: *const Located) ?Callable {
        assert(callee.node < callee.tree.count());
        assert(located.origins.len <= std.math.maxInt(u32));

        var buffer: [qualified_bytes_max]u8 = undefined;
        const qualified = builder.qualified_text(callee, located, &buffer) orelse return null;

        return callable_names.get(qualified);
    }

    fn subscripted_of(builder: *const Builder, target: View, located: *const Located) ?Subscripted {
        assert(target.node < target.tree.count());
        assert(located.origins.len <= std.math.maxInt(u32));

        var buffer: [qualified_bytes_max]u8 = undefined;
        const qualified = builder.qualified_text(target, located, &buffer) orelse return null;

        return subscript_names.get(qualified);
    }

    fn qualified_text(
        builder: *const Builder,
        view: View,
        located: *const Located,
        buffer: *[qualified_bytes_max]u8,
    ) ?[]const u8 {
        assert(located.origins.len <= std.math.maxInt(u32));
        assert(view.node < view.tree.count());

        var segments: [attribute_depth_max]Span = undefined;
        var depth: u32 = 0;
        var held = view;

        for (0..attribute_depth_max + 1) |_| {
            if (held.kind() != .attribute) break;
            if (depth == attribute_depth_max) return null;

            const position = position_last(held.positions_of(.identifier)) orelse return null;

            segments[depth] = located.span_of(held.token_at(position).span()) orelse return null;
            depth += 1;
            held = held.child_first() orelse return null;
        }

        if (held.kind() != .name_node) return null;

        const head = located.span_of(held.span()) orelse return null;
        var length = builder.head_qualified(head, buffer) orelse return null;
        var index = depth;

        for (0..depth) |_| {
            index -= 1;

            if (length == buffer.len) return null;

            const written = builder.text_of(segments[index]);
            const segment = identifier.written(written, buffer[length + 1 ..]) orelse return null;

            buffer[length] = '.';
            length += 1 + @as(u32, @intCast(segment.len));
        }

        assert(length <= buffer.len);

        return buffer[0..length];
    }

    fn head_qualified(builder: *const Builder, name: Span, buffer: *[qualified_bytes_max]u8) ?u32 {
        assert(name.length <= std.math.maxInt(u32) - name.offset);

        const text = builder.text_of(name);

        const binding = get(builder.semantic, builder.bound_of(name)) orelse
            return joined(buffer, &.{ .head = "builtins", .tail = text });

        assert(text.len > 0);

        switch (binding.kind) {
            .import => {
                const module = upto(builder.view_of(binding.node), .as_keyword);
                return joined(buffer, &.{ .head = builder.text_of(module), .tail = "" });
            },
            .import_from => {
                const alias = builder.view_of(binding.node);
                const imported = alias.parent() orelse return null;
                const module = between(imported, .{
                    .close = .import_keyword,
                    .open = .from_keyword,
                });

                const remote = upto(alias, .as_keyword);

                return joined(buffer, &.{
                    .head = builder.text_of(module),
                    .tail = builder.text_of(remote),
                });
            },
            .submodule_import => return joined(buffer, &.{ .head = text, .tail = "" }),
            else => return null,
        }
    }

    fn argument_of(
        builder: *const Builder,
        views: *const CallChild,
        located: *const Located,
    ) Argument {
        assert(views.call.node < views.call.tree.count());
        assert(views.child.node < views.child.tree.count());
        assert(located.origins.len <= std.math.maxInt(u32));

        var children = views.call.children();

        var argument: Argument = .{
            .keyword = views.child.kind() == .keyword,
            .name = null,
            .ordinal = 0,
            .positional = 0,
            .positionals = 0,
        };

        var reached = false;

        _ = children.next();

        for (0..views.call.tree.count()) |_| {
            const held = children.next() orelse break;
            const keyword = held.kind() == .keyword;

            if (held.index() == views.child.index()) reached = true;
            if (!keyword) argument.positionals += 1;
            if (reached) continue;

            argument.ordinal += 1;

            if (!keyword) argument.positional += 1;
        }

        assert(reached);
        assert(argument.positional <= argument.ordinal);

        if (argument.keyword) {
            const cast = views.child.as_keyword().?;

            if (cast.name_token()) |position| {
                if (located.span_of(views.child.token_at(position).span())) |name| {
                    argument.name = builder.text_of(name);
                }
            }
        }

        return argument;
    }

    fn type_root(builder: *const Builder) ?u32 {
        const root = builder.annotation_root orelse builder.type_definition_root;

        if (root) |held| assert(held < builder.tree.count());
        if (builder.annotation_root != null) assert(root == builder.annotation_root);

        return root;
    }

    fn defers_a_type(builder: *const Builder, node: u32, kind: Kind) bool {
        assert(kind == builder.kind_of(node));

        const parent = builder.tree.parent_of(node) orelse return false;

        assert(parent < node);

        switch (builder.kind_of(parent)) {
            .param_spec, .type_var, .type_var_tuple => return true,
            .type_alias => {},
            else => return false,
        }

        if (kind == .type_params) return false;
        if (builder.tree.child_first_of(parent) == node) return false;
        return builder.tree.sibling_next_of(node) == null;
    }

    fn defines_a_type(builder: *const Builder, node: u32, kind: Kind) bool {
        assert(kind == builder.kind_of(node));

        if (kind == .arguments) return false;

        const parent = builder.tree.parent_of(node) orelse return false;
        const held = builder.view_of(parent);

        assert(parent < node);

        if (builder.kind_of(parent) == .ann_assign) {
            const value = held.child_at(2) orelse return false;
            if (value.index() != node) return false;

            const annotation = held.child_at(1) orelse return false;
            return builder.names(annotation, &.{ .member = "TypeAlias", .module = "typing" });
        }

        if (builder.kind_of(parent) != .call) return false;

        const argument = held.child_at(1) orelse return false;
        if (argument.index() != node) return false;

        const callee = held.child_first() orelse return false;
        return builder.names(callee, &.{ .member = "cast", .module = "typing" });
    }

    fn names(builder: *const Builder, view: View, target: *const QualifiedMember) bool {
        assert(target.module.len > 0);
        assert(target.member.len > 0);
        assert(view.node < view.tree.count());

        const name = name_last(builder.source, view) orelse return false;
        if (!identifier.equal(name, target.member)) return false;

        if (view.kind() == .name_node) {
            return builder.imported_from(builder.bound_of(view.span()), target.module);
        }

        const head = view.child_first() orelse return false;
        if (head.kind() != .name_node) return false;
        return builder.module_named(builder.bound_of(head.span()), target.module);
    }

    fn bound_of(builder: *const Builder, name: Span) ?u32 {
        assert(name.end() <= builder.source.len);

        var buffer: [spelled_bytes_max]u8 = undefined;
        const scope = builder.scope_current();
        const spelled = builder.spelled_into(name, scope, &buffer) orelse return null;

        const reference: Reference = .{
            .context = .load,
            .dead_zone = false,
            .extension = .{ .branch = 0, .flags = .{}, .order = none, .relocated_by = 0 },
            .name = name,
            .name_hash = name_hash(spelled),
            .namespace = .value,
            .node = none,
            .resolution = .unresolved,
            .scope = scope,
        };

        assert(reference.scope < builder.semantic.scope_count());

        const query: outer.NameQuery = .{ .name = spelled, .source = builder.source };

        return outer.bound_in(builder.semantic, &query, &reference);
    }

    fn imported_from(builder: *const Builder, binding: ?u32, module: []const u8) bool {
        if (binding) |held| assert(held < std.math.maxInt(u32));

        const held = get(builder.semantic, binding) orelse return false;

        assert(module.len > 0);

        if (held.kind != .import_from) return false;

        const statement_view = builder.view_of(held.node).parent() orelse return false;
        const span = between(statement_view, .{ .close = .import_keyword, .open = .from_keyword });

        assert(span.end() <= builder.source.len);

        return forwards(&.{ .module = module, .text = builder.text_of(span) });
    }

    fn module_named(builder: *const Builder, binding: ?u32, module: []const u8) bool {
        if (binding) |held| assert(held < std.math.maxInt(u32));

        const held = get(builder.semantic, binding) orelse return false;

        assert(module.len > 0);

        switch (held.kind) {
            .import, .submodule_import => {},
            else => return false,
        }

        const span = upto(builder.view_of(held.node), .as_keyword);

        assert(span.end() <= builder.source.len);

        return forwards(&.{ .module = module, .text = builder.text_of(span) });
    }

    fn annotates(builder: *const Builder, node: u32) bool {
        assert(node < none);

        const parent = builder.tree.parent_of(node) orelse return false;
        const held = builder.view_of(parent);

        assert(parent < node);

        switch (builder.kind_of(parent)) {
            .ann_assign => {
                const annotation = held.child_at(1) orelse return false;
                return annotation.index() == node;
            },
            .arg => {
                const first = held.child_first() orelse return false;
                return first.index() == node;
            },
            .async_function_def, .function_def => {},
            else => return false,
        }

        const function = held.as_function() orelse return false;
        const returns = function.returns_annotation() orelse return false;

        assert(returns.index() > parent);

        return returns.index() == node;
    }

    fn scope_enter(builder: *Builder, node: u32) void {
        assert(node < none);

        const kind = scope_kind_of(builder.kind_of(node));

        const parent = switch (kind) {
            .comprehension, .lambda => builder.reading_scope(node),
            else => builder.scope_current(),
        };

        if (builder.depth >= scope_depth_max) {
            builder.outcome = .too_deep;

            return;
        }

        const inlined_host = if (kind == .comprehension)
            builder.comprehension_inlined_host(.{ .node = node, .parent = parent })
        else
            none;

        const scope = builder.semantic.scope_open(.{
            .node = node,
            .parent = parent,
        }, kind, .{
            .inlined_host = inlined_host,
        }) catch |err| switch (err) {
            error.Truncated => return builder.outcome_truncate(.scopes),
        };

        if (inlined_host != none) {
            builder.semantic.scopes.slice()[inlined_host].extension.has_inlined = true;
        }

        builder.stack[builder.depth] = scope;
        builder.depth += 1;

        assert(builder.scope_current() == scope);
        assert(parent < scope);
    }

    fn comprehension_inlined_host(builder: *const Builder, placement: ScopePlacement) u32 {
        assert(placement.node < builder.tree.count());
        assert(placement.parent < builder.semantic.scope_count());

        if (!builder.inlines_comprehensions) return none;
        if (builder.kind_of(placement.node) == .generator_exp) return none;

        if (builder.annotation_root != null) {
            if (builder.future_annotations) return none;
            if (builder.lazy_annotations) return none;
            if (builder.stub) return none;
        }

        const held = builder.semantic.scope_at(placement.parent);

        if (held.kind == .type) {
            if (builder.deferred_type_root != null) return none;
        }

        switch (held.kind) {
            .type, .type_alias => {
                if (outer.enclosing_class_of(builder.semantic, placement.parent) != null) {
                    return none;
                }
            },
            else => {},
        }

        if (held.extension.inlined_host == none) return placement.parent;
        return held.extension.inlined_host;
    }

    fn scope_entered(builder: *Builder, node: u32, kind: Kind) void {
        assert(node < builder.tree.count());
        assert(opens_a_scope(kind));

        switch (kind) {
            .async_function_def, .function_def, .lambda => builder.parameters(node),
            else => {},
        }
    }

    fn statement(builder: *Builder, node: u32, kind: Kind) void {
        assert(kind == builder.kind_of(node));
        assert(kind.is_node());

        switch (kind) {
            .async_function_def, .function_def => builder.definition(node, .function_definition),
            .class_def => builder.definition(node, .class_definition),
            .except_handler => builder.handler(node),
            .global => builder.declaration(node, .global),
            .import => builder.import(node),
            .import_from => builder.import_from(node),
            .match_as, .match_mapping, .match_star => builder.capture(node),
            .name_node => builder.name_visit(node),
            .nonlocal => builder.declaration(node, .nonlocal),
            .type_alias => builder.type_alias(node),
            .ann_assign => {
                builder.scope_annotated(node);
                builder.exported(node);
            },
            .assign, .aug_assign => builder.exported(node),
            .call => builder.exported_call(node),
            .delete => builder.exported_delete(node),
            .named_expr => builder.exported_named(node),
            else => {},
        }
    }

    fn scope_annotated(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .ann_assign);

        const scope = builder.scope_current();
        const held = &builder.semantic.scopes.slice()[scope];

        held.extension.annotation_first = @min(held.extension.annotation_first, node);
        held.extension.binds_annotations = builder.future_annotations and
            builder.version.at_least(.py314);

        if (held.kind == .class) {
            if (builder.is_conditional_in(.{ .node = node, .class = held.node })) {
                held.extension.annotation_conditional_first = @min(
                    held.extension.annotation_conditional_first,
                    node,
                );
            }
        }

        if (scope != 0) return;

        builder.module_conditional_annotations = true;

        const target = builder.view_of(node).child_first() orelse return;
        if (target.kind() == .name_node) builder.module_annotations = true;
    }

    fn is_conditional_in(
        builder: *const Builder,
        annotated: struct { class: u32, node: u32 },
    ) bool {
        assert(annotated.class < annotated.node);
        assert(builder.kind_of(annotated.class) == .class_def);

        const parent = builder.tree.parent_of(annotated.node).?;
        if (builder.kind_of(parent) != .block) return true;
        return builder.tree.parent_of(parent) != annotated.class;
    }

    fn definition(builder: *Builder, node: u32, kind: BindingKind) void {
        assert(node < none);

        const held = builder.view_of(node);
        const position = held.token_first(.identifier) orelse return;
        const name = held.token_at(position).span();

        assert(kind.defines());
        assert(position >= held.token_start());

        _ = builder.record_with(kind, name, node, .{ .overload = builder.overloaded(node) });
    }

    fn overloaded(builder: *const Builder, node: u32) bool {
        assert(node < none);

        if (builder.tree_depth < decorator_depth_max) return builder.overload_pending;

        assert(builder.tree_depth >= decorator_depth_max);

        const parent = builder.tree.parent_of(node) orelse return false;
        var child = builder.tree.child_first_of(parent);
        var decorated = false;

        assert(parent < node);

        for (0..builder.tree.count() + 1) |_| {
            const current = child orelse break;
            if (current == node) break;

            const held = builder.tree.at(current);

            if (held.kind == .decorator) {
                decorated = decorated or builder.overloads(current);
            } else {
                decorated = false;
            }

            child = builder.tree.sibling_next_of(current);
        }

        return decorated;
    }

    fn parameters(builder: *Builder, node: u32) void {
        assert(node < none);

        const view = builder.view_of(node);
        const held = view.child_first_of(.arguments) orelse view;
        var children = held.children();

        assert(held.index() >= node);

        for (0..builder.tree.count()) |_| {
            const child = children.next() orelse break;
            if (child.kind() != .arg) continue;

            const position = child.token_first(.identifier) orelse continue;

            builder.record(.parameter, child.token_at(position).span(), child.index());
        }

        assert(children.current == null);
    }

    fn type_parameters(builder: *Builder, node: u32) void {
        assert(node < none);

        const held = builder.view_of(node).child_first_of(.type_params) orelse return;
        var children = held.children();

        assert(held.index() > node);

        for (0..builder.tree.count()) |_| {
            const child = children.next() orelse break;

            switch (child.kind()) {
                .param_spec, .type_var, .type_var_tuple => {},
                else => continue,
            }

            const position = child.token_first(.identifier) orelse continue;

            builder.record(.type_parameter, child.token_at(position).span(), child.index());
        }

        assert(children.current == null);
    }

    fn handler(builder: *Builder, node: u32) void {
        assert(node < none);

        const name = builder.handler_name(node) orelse return;

        assert(builder.kind_of(node) == .except_handler);
        assert(name.end() <= builder.source.len);

        builder.record(.except_variable, name, node);
    }

    fn handler_name(builder: *const Builder, node: u32) ?Span {
        assert(node < none);

        const held = builder.view_of(node);
        const position = position_last(held.positions_of(.identifier)) orelse return null;

        assert(position >= held.token_start());
        assert(position < held.token_end());

        return held.token_at(position).span();
    }

    fn unhandled(builder: *Builder, node: u32) void {
        assert(node < none);

        const name = builder.handler_name(node) orelse return;
        const after = builder.after_of(node);

        assert(after > node);
        assert(after <= builder.tree.count());

        const placed = @min(after, builder.tree.count() - 1);
        const ending = builder.view_of(node).span().end();

        _ = builder.record_visible(&.{
            .flags = binding_flags_none,
            .kind = .deletion,
            .mangled = true,
            .name = name,
            .node = placed,
            .visible = ending,
        });
    }

    fn after_of(builder: *const Builder, node: u32) u32 {
        assert(node < none);

        var found = node;
        var steps = walk_from(Tree, builder.tree, node);

        for (0..steps.step_max) |_| {
            const step = steps.next() orelse break;

            switch (step) {
                .enter => |held| found = @max(found, held),
                .leave => {},
            }
        }

        assert(steps.node == null);
        assert(found < builder.tree.count());

        return found + 1;
    }

    fn declaration(builder: *Builder, node: u32, kind: BindingKind) void {
        assert(node < none);

        const held = builder.view_of(node);
        var positions = held.positions_of(.identifier);

        assert(kind == .global or kind == .nonlocal);

        builder.declares_outer = true;

        for (0..held.raw.len + 1) |_| {
            const position = positions.next() orelse break;

            builder.record(kind, held.token_at(position).span(), node);
        }

        assert(positions.position >= positions.limit);
    }

    fn import(builder: *Builder, node: u32) void {
        assert(node < none);

        const held = builder.view_of(node);
        var children = held.children_of(.alias);

        assert(held.kind() == .import);

        for (0..builder.tree.count()) |_| {
            const child = children.next() orelse break;
            const name = alias_name(child) orelse continue;
            const module = upto(child, .as_keyword);
            const chosen: BindingKind = if (submodule(child)) .submodule_import else .import;
            const remote = if (chosen == .submodule_import) name else module;

            const binding = builder.record_with(chosen, name, child.index(), .{
                .alias = builder.reexports(child, module),
            });

            builder.fact_with(&.{
                .binding = binding,
                .kind = .import_named,
                .local = name,
                .remote = remote,
                .specifier = module,
            });
        }

        assert(children.current == null);
    }

    fn fact_with(builder: *Builder, fact: *const ImportFact) void {
        assert(fact.local.length <= std.math.maxInt(u32) - fact.local.offset);
        assert(fact.local.end() <= builder.source.len);
        assert(fact.specifier.end() <= builder.source.len);
        if (fact.binding) |index| assert(index < builder.semantic.count());

        builder.semantic.fact_push(.{
            .binding = .of(fact.binding),
            .kind = fact.kind,
            .local = fact.local,
            .placement = builder.placement_current(),
            .remote = fact.remote,
            .specifier = fact.specifier,
        }) catch |err| switch (err) {
            error.Truncated => builder.outcome_truncate(.facts),
        };
    }

    fn placement_current(builder: *const Builder) Fact.Placement {
        var scope = builder.scope_current();
        var placement: Fact.Placement = .module;

        assert(scope < builder.semantic.scope_count());

        for (0..builder.semantic.scope_count()) |_| {
            if (scope == none) break;

            const held = builder.semantic.scope_at(scope);

            switch (held.kind) {
                .function, .lambda => return .function_body,
                .class => placement = .class_body,
                .comprehension, .module, .type, .type_alias => {},
            }

            scope = held.parent;
        }

        assert(placement != .function_body);

        return placement;
    }

    fn import_from(builder: *Builder, node: u32) void {
        assert(node < none);

        const held = builder.view_of(node);
        const future = builder.future_import(node);
        const module = between(held, .{ .close = .import_keyword, .open = .from_keyword });
        var children = held.children_of(.alias);

        assert(held.kind() == .import_from);

        for (0..builder.tree.count()) |_| {
            const child = children.next() orelse break;

            if (std.mem.eql(u8, child.text(builder.source), "*")) {
                builder.import_star(child, module);

                continue;
            }

            const name = alias_name(child) orelse continue;
            const kind: BindingKind = if (future) .future_import else .import_from;
            const remote = upto(child, .as_keyword);

            if (future) {
                if (identifier.equal(builder.text_of(remote), "annotations")) {
                    builder.future_annotations = true;
                }
            }

            const binding = builder.record_with(kind, name, child.index(), .{
                .alias = builder.reexports(child, remote),
            });

            builder.fact_with(&.{
                .binding = binding,
                .kind = .import_named,
                .local = name,
                .remote = remote,
                .specifier = module,
            });
        }

        assert(children.current == null);
    }

    fn import_star(builder: *Builder, child: View, module: Span) void {
        assert(module.length <= std.math.maxInt(u32) - module.offset);

        const scope = builder.scope_current();

        assert(child.kind() == .alias);

        builder.record(.import_star, child.span(), child.index());

        builder.fact_with(&.{
            .binding = null,
            .kind = .import_namespace,
            .local = Span.empty,
            .remote = Span.empty,
            .specifier = module,
        });

        builder.semantic.scope_mark_dynamic(scope);

        assert(builder.semantic.scope_at(scope).dynamic);
    }

    fn future_import(builder: *const Builder, node: u32) bool {
        assert(node < none);

        const held = builder.view_of(node);
        const module = between(held, .{ .close = .import_keyword, .open = .from_keyword });

        assert(held.kind() == .import_from);

        if (module.length == 0) return false;
        return identifier.equal(builder.text_of(module), "__future__");
    }

    fn reexports(builder: *const Builder, alias: View, remote: Span) bool {
        assert(alias.node < alias.tree.count());

        const cast = alias.as_alias() orelse return false;
        const position = cast.asname_token() orelse return false;

        if (span_empty(remote)) return false;

        const renamed = builder.text_of(alias.token_at(position).span());

        assert(position > alias.token_start());
        assert(renamed.len > 0);

        return identifier.equal(renamed, builder.text_of(remote));
    }

    fn capture(builder: *Builder, node: u32) void {
        assert(node < none);

        const held = builder.view_of(node);
        var positions = held.positions_of(.identifier);

        assert(node < builder.tree.count());

        for (0..held.raw.len + 1) |_| {
            const position = positions.next() orelse break;
            const name = held.token_at(position).span();
            if (std.mem.eql(u8, name.text(builder.source), "_")) continue;

            builder.record(.match_capture, name, node);
        }

        assert(positions.position >= positions.limit);
    }

    fn type_alias(builder: *Builder, node: u32) void {
        assert(node < none);

        const name = builder.view_of(node).child_first_of(.name_node) orelse return;

        assert(name.index() > node);
        assert(builder.kind_of(node) == .type_alias);

        builder.record(.type_alias, name.span(), node);
    }

    fn name_visit(builder: *Builder, node: u32) void {
        assert(node < none);

        const name = builder.view_of(node).span();
        const usage = builder.context_of(node);

        assert(builder.kind_of(node) == .name_node);
        if (usage.context == .delete) assert(usage.kind == .deletion);

        if (usage.kind) |kind| {
            var declared = kind;

            if (builder.stub) {
                if (kind == .annotation) declared = .assignment;
            } else if (kind == .named) {
                if (builder.annotation_uncompiled()) declared = .annotation;
            } else {}

            const skipped = declared == .deletion and builder.conditional(node);

            if (!skipped) {
                _ = builder.record_with(declared, name, node, .{
                    .unpacked = usage.unpacked and declared == .assignment,
                });
            }
        }

        if (usage.kind == .augmented) return builder.augmented_read(node, name);

        if (usage.context == .store) {
            if (usage.kind != null) return;
        }

        if (builder.names_an_alias(node)) return;
        if (usage.context == .load) builder.exported_read(node);

        const annotation = builder.annotation_root != null;
        const postponed = annotation and (builder.future_annotations or builder.stub);
        const lazy = annotation and builder.lazy_annotations;
        const deferred = builder.stub or postponed or lazy or builder.deferred_type_root != null;
        const type_checking = builder.type_checking_block != null;
        const scope = builder.reading_scope(node);
        const class_first = builder.is_class_first(scope, lazy and !postponed);
        const mangled = !postponed and builder.spelling_for(name, scope);

        builder.refer(&.{
            .context = usage.context,
            .dead_zone = false,
            .extension = .{
                .branch = builder.branch_current(),
                .flags = .{
                    .annotation = annotation,
                    .class_first = class_first,
                    .deferred = deferred,
                    .forward = postponed,
                    .mangled = mangled,
                    .type_checking = type_checking,
                    .typing_only = postponed or type_checking,
                },
                .order = builder.evaluation.order_of(node),
                .relocated_by = 0,
            },
            .name = name,
            .name_hash = name_hash(builder.text_of(name)),
            .namespace = .value,
            .node = node,
            .resolution = .unresolved,
            .scope = scope,
        });
    }

    fn is_class_first(builder: *const Builder, scope: u32, lazy_annotation: bool) bool {
        assert(scope < builder.semantic.scope_count());
        assert(builder.depth > 0);

        const kind = builder.semantic.scope_at(scope).kind;
        if (kind == .type_alias) return true;
        if (kind != .type) return false;

        return builder.deferred_type_root != null or lazy_annotation;
    }

    fn augmented_read(builder: *Builder, node: u32, name: Span) void {
        assert(node < none);

        var augmented = builder.tree.parent_of(node);

        assert(builder.kind_of(node) == .name_node);
        assert(name.end() <= builder.source.len);

        for (0..builder.tree.count()) |_| {
            const held = augmented orelse return;
            if (builder.kind_of(held) == .aug_assign) break;

            augmented = builder.tree.parent_of(held);
        }

        const scope = builder.reading_scope(node);
        const mangled = builder.spelling_for(name, scope);

        builder.refer(&.{
            .context = .load,
            .dead_zone = false,
            .extension = .{
                .branch = builder.branch_current(),
                .flags = .{
                    .deferred = builder.stub,
                    .mangled = mangled,
                    .type_checking = builder.type_checking_block != null,
                },
                .order = builder.evaluation.order_of(augmented.?),
                .relocated_by = 0,
            },
            .name = name,
            .name_hash = name_hash(builder.text_of(name)),
            .namespace = .value,
            .node = node,
            .resolution = .unresolved,
            .scope = scope,
        });
    }

    fn names_an_alias(builder: *const Builder, node: u32) bool {
        assert(node < none);

        const parent = builder.tree.parent_of(node) orelse return false;

        assert(builder.kind_of(node) == .name_node);

        if (builder.kind_of(parent) != .type_alias) return false;
        return builder.tree.child_first_of(parent) == node;
    }

    fn conditional(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        var held = builder.tree.parent_of(node);

        assert(builder.kind_of(node) == .name_node);

        for (0..builder.tree.count() + 1) |_| {
            const current = held orelse return false;
            const kind = builder.kind_of(current);

            switch (kind) {
                .async_function_def, .class_def, .function_def, .lambda, .module => return false,
                .except_handler, .@"if", .match_case, .@"while" => return true,
                else => {},
            }

            const parent = builder.tree.parent_of(current);

            if (kind == .else_clause) {
                if (parent) |above| {
                    if (builder.kind_of(above) == .@"try") return true;
                }
            }

            held = parent;
        }

        return false;
    }

    fn context_of(builder: *const Builder, node: u32) Usage {
        assert(node < builder.tree.count());

        var child = node;
        var parent = builder.tree.parent_of(child);
        var unpacked = false;

        assert(builder.kind_of(node) == .name_node);

        for (0..frame_depth_max) |_| {
            const above = parent orelse break;
            const kind = builder.kind_of(above);

            switch (kind) {
                .list, .parenthesized, .starred, .tuple => {},
                else => {
                    var usage = builder.context_in(.{ .child = child, .parent = above }, kind);

                    usage.unpacked = unpacked;

                    return usage;
                },
            }

            unpacked = unpacked or kind == .list or kind == .tuple;
            child = above;
            parent = builder.tree.parent_of(above);
        }

        return .{ .context = .load, .kind = null, .unpacked = unpacked };
    }

    fn annotation_uncompiled(builder: *const Builder) bool {
        assert(builder.depth > 0);
        assert(builder.tree.count() > 0);

        const root = builder.annotation_root orelse return false;
        const parent = builder.tree.parent_of(root) orelse return false;

        switch (builder.kind_of(parent)) {
            .ann_assign => {
                if (builder.statement_scope_kind() == .function) return true;

                const target = builder.tree.child_first_of(parent) orelse return false;
                const named = builder.kind_of(target) == .name_node;

                if (builder.future_annotations) return named or builder.version.at_least(.py310);
                return !named and builder.version.at_least(.py314);
            },
            .arg, .async_function_def, .function_def => return builder.future_annotations,
            else => return false,
        }
    }

    fn statement_scope_kind(builder: *const Builder) ScopeKind {
        assert(builder.depth > 0);
        assert(builder.depth <= scope_depth_max);

        var slot = builder.depth;

        for (0..builder.depth) |_| {
            slot -= 1;

            const kind = builder.semantic.scope_at(builder.stack[slot]).kind;

            switch (kind) {
                .class, .function, .module => return kind,
                .comprehension, .lambda, .type, .type_alias => {},
            }
        }

        unreachable;
    }

    fn context_in(builder: *const Builder, pair: NodePair, kind: Kind) Usage {
        assert(builder.tree.parent_of(pair.child) == pair.parent);
        assert(kind.is_node());

        const first = builder.tree.child_first_of(pair.parent) orelse unreachable;
        const is_first = first == pair.child;

        return switch (kind) {
            .delete => .{ .context = .delete, .kind = .deletion, .unpacked = false },
            .assign => if (builder.tree.sibling_next_of(pair.child) == null)
                loaded
            else
                stored(.assignment),
            .ann_assign => if (is_first)
                if (builder.has_three_children(first))
                    stored(.assignment)
                else
                    stored(.annotation)
            else
                loaded,
            .with_item => if (is_first) loaded else stored(.with_variable),
            .aug_assign => if (is_first) stored(.augmented) else loaded,
            .async_for, .@"for" => if (is_first) stored(.loop_variable) else loaded,
            .comprehension => if (is_first) stored(.comprehension_variable) else loaded,
            .named_expr => if (is_first) stored(.named) else loaded,
            else => loaded,
        };
    }

    fn has_three_children(builder: *const Builder, first: u32) bool {
        assert(first < builder.tree.count());

        const second = builder.tree.sibling_next_of(first) orelse return false;

        assert(second > first);

        return builder.tree.sibling_next_of(second) != null;
    }

    fn exported(builder: *Builder, node: u32) void {
        assert(node < none);

        const kind = builder.kind_of(node);

        assert(kind == .ann_assign or kind == .assign or kind == .aug_assign);

        const held = builder.view_of(node);
        const value = exported_value(held, kind) orelse return;
        const first = held.child_first() orelse return;
        const target_limit = if (kind == .ann_assign) first.index() + 1 else value.index();
        const touch = outer.exported_targets_touch(builder.source, held, target_limit);

        if (touch == .none) return;

        if (builder.scope_current() != 0) {
            if (outer.all_mutated_in_scope(
                builder.semantic,
                builder.source,
                builder.scope_current(),
                touch == .indirect,
            )) builder.exports_inexact();

            return;
        }

        const single_target = kind != .assign or held.child_at(1).?.index() == value.index();
        const direct = single_target and touch == .direct and first.kind() == .name_node;

        if (!direct) {
            builder.exports_inexact();

            return;
        }

        if (outer.exported_conditional(builder.tree, node)) builder.exports_inexact();

        var current = bare(value);

        if (kind != .aug_assign) {
            if (builder.semantic.extension.exports_assigned) builder.exports_inexact();

            builder.semantic.extension.exports_assigned = true;
        }

        for (0..builder.tree.count()) |_| {
            if (current.kind() != .bin_op) return builder.exported_elements(current, .assignment);

            const left = current.child_at(0) orelse return builder.exports_inexact();
            const right = current.child_at(1) orelse return builder.exports_inexact();

            builder.exported_elements(bare(right), .assignment);
            current = bare(left);
        }
    }

    fn exported_delete(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .delete);

        const held = builder.view_of(node);
        const touch = outer.exported_targets_touch(builder.source, held, builder.tree.count());
        if (touch == .none) return;

        if (builder.scope_current() != 0) {
            if (outer.all_mutated_in_scope(
                builder.semantic,
                builder.source,
                builder.scope_current(),
                touch == .indirect,
            )) builder.exports_inexact();

            return;
        }

        builder.exports_inexact();
    }

    fn exported_named(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .named_expr);

        const target = builder.view_of(node).child_first() orelse return;
        if (target.kind() != .name_node) return;
        if (!identifier.equal(target.text(builder.source), "__all__")) return;

        if (builder.scope_current() != 0) {
            if (outer.all_mutated_in_scope(
                builder.semantic,
                builder.source,
                builder.scope_current(),
                false,
            )) builder.exports_inexact();

            return;
        }

        builder.exports_inexact();
    }

    fn exported_call(builder: *Builder, node: u32) void {
        assert(node < none);
        assert(builder.kind_of(node) == .call);

        const held = builder.view_of(node);
        const call = held.as_call() orelse return;
        const callee = bare(call.callee() orelse return);
        if (callee.kind() != .attribute) return;

        const receiver = bare(callee.child_first() orelse return);
        if (receiver.kind() != .name_node) return;
        if (!identifier.equal(receiver.text(builder.source), "__all__")) return;

        if (builder.scope_current() != 0) {
            if (outer.all_mutated_in_scope(
                builder.semantic,
                builder.source,
                builder.scope_current(),
                true,
            )) builder.exports_inexact();

            return;
        }

        const uncertain = builder.annotation_root != null or
            outer.exported_conditional(builder.tree, node);

        if (uncertain) return builder.exports_inexact();

        const method = attribute_name(builder.source, callee) orelse {
            return builder.exports_inexact();
        };

        if (identifier.equal(method, "append")) {
            const argument = argument_sole(call, .{ .ordinal = 0, .total = 1 }) orelse {
                return builder.exports_inexact();
            };

            return builder.exported_item(bare(argument), .call);
        }

        if (identifier.equal(method, "extend")) {
            const argument = argument_sole(call, .{ .ordinal = 0, .total = 1 }) orelse {
                return builder.exports_inexact();
            };

            return builder.exported_elements(bare(argument), .call);
        }

        if (identifier.equal(method, "insert")) {
            const argument = argument_sole(call, .{ .ordinal = 1, .total = 2 }) orelse {
                return builder.exports_inexact();
            };

            return builder.exported_item(bare(argument), .call);
        }

        if (identifier.equal(method, "remove")) {
            const argument = argument_sole(call, .{ .ordinal = 0, .total = 1 }) orelse {
                return builder.exports_inexact();
            };

            return builder.exported_remove(bare(argument));
        }

        builder.exports_inexact();
    }

    fn exported_read(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .name_node);
        assert(builder.semantic.scope_count() > 0);

        const name = builder.view_of(node);
        if (!identifier.equal(name.text(builder.source), "__all__")) return;
        if (!outer.exports_escape(builder.source, name)) return;

        const scope = builder.scope_current();

        if (scope != 0) {
            if (!outer.all_mutated_in_scope(
                builder.semantic,
                builder.source,
                scope,
                true,
            )) return;
        }

        builder.exports_inexact();
    }

    fn exported_elements(builder: *Builder, value: View, origin: ExportOrigin) void {
        assert(value.node < value.tree.count());

        var current = value;

        for (0..builder.tree.count()) |_| {
            switch (current.kind()) {
                .list, .tuple => return builder.exported_items(current, origin),
                .call => {
                    const listed = listed_of(builder.source, current) orelse {
                        return builder.exports_inexact();
                    };

                    return builder.exported_items(listed, origin);
                },
                .named_expr => {
                    const named = current.child_at(1) orelse return builder.exports_inexact();

                    current = bare(named);
                },
                else => return builder.exports_inexact(),
            }
        }
    }

    fn exported_items(builder: *Builder, list: View, origin: ExportOrigin) void {
        assert(list.kind() == .list or list.kind() == .set or list.kind() == .tuple);

        var items = list.children();

        for (0..builder.tree.count()) |_| {
            const item = items.next() orelse break;

            builder.exported_item(item, origin);
        }

        assert(items.current == null);
    }

    fn exported_item(builder: *Builder, item: View, origin: ExportOrigin) void {
        assert(item.node < item.tree.count());
        assert(builder.scope_current() == 0);

        const span = builder.exported_literal(item) orelse return builder.exports_inexact();

        if (builder.semantic.extension.exports.full()) {
            builder.outcome_truncate(.facts);
        } else {
            builder.semantic.extension.exports.push(span);
            builder.semantic.extension.exports_origin.push(origin);
        }

        builder.fact_with(&.{
            .binding = null,
            .kind = .export_named,
            .local = span,
            .remote = span,
            .specifier = Span.empty,
        });
    }

    fn exported_literal(builder: *const Builder, item: View) ?Span {
        assert(item.node < item.tree.count());
        assert(builder.source.len <= std.math.maxInt(u32));

        const constant = item.as_constant() orelse return null;
        if (constant.literal_class() != .text) return null;
        if (item.token_end() - item.token_start() != 1) return null;
        if (item.token_kind(item.token_start()) != .string_plain) return null;

        const span = constant.content_span(builder.source);
        const text = builder.text_of(span);

        if (std.mem.findScalar(u8, text, '\\') != null) return null;
        return span;
    }

    fn exported_remove(builder: *Builder, item: View) void {
        assert(item.node < item.tree.count());
        assert(builder.scope_current() == 0);

        const span = builder.exported_literal(item) orelse return builder.exports_inexact();
        const target = builder.text_of(span);
        const exports = &builder.semantic.extension.exports;
        const origins = &builder.semantic.extension.exports_origin;
        const removed = &builder.semantic.extension.exports_removed;

        assert(origins.count() == exports.count());

        for (exports.const_slice(), 0..) |held, index| {
            if (!std.mem.eql(u8, builder.text_of(held), target)) continue;

            const is_assigned = origins.get(@intCast(index)) == .assignment;

            if (is_assigned) {
                if (removed.full()) {
                    builder.outcome_truncate(.facts);
                } else {
                    removed.push(held);
                }
            }

            exports.shift_tail(.{ .from = @intCast(index + 1), .to = @intCast(index) });
            origins.shift_tail(.{ .from = @intCast(index + 1), .to = @intCast(index) });

            break;
        }

        const facts = &builder.semantic.facts.items;

        for (facts.const_slice(), 0..) |held, index| {
            if (held.kind != .export_named) continue;
            if (!std.mem.eql(u8, builder.text_of(held.local), target)) continue;

            facts.shift_tail(.{ .from = @intCast(index + 1), .to = @intCast(index) });

            break;
        }
    }

    fn exports_inexact(builder: *Builder) void {
        builder.semantic.extension.exports_exact = false;

        assert(!builder.semantic.extension.exports_exact);
    }

    fn visible_from(builder: *Builder, node: u32) u32 {
        assert(node < none);

        if (node >= builder.tree.count()) return 0;

        const held = builder.statement_part_of(node);

        assert(held <= node);

        const deferred = switch (builder.kind_of(held)) {
            .async_function_def, .except_handler, .function_def => true,
            else => false,
        };

        if (deferred) {
            if (builder.block_child_of(held)) |body| return builder.view_of(body).span().offset;
        }

        return builder.view_of(held).span().end();
    }

    fn statement_part_of(builder: *Builder, node: u32) u32 {
        assert(node < builder.tree.count());

        const last = builder.statement_part;
        const is_known = last.start <= node and node < last.end;
        if (is_known) return last.start;

        var held = node;

        for (0..builder.tree.count() + 1) |_| {
            const parent = builder.tree.parent_of(held) orelse break;

            switch (builder.kind_of(parent)) {
                .block, .module => break,
                else => {},
            }

            if (builder.block_child_of(parent) != null) break;

            held = parent;
        }

        builder.statement_part = .{ .end = builder.statement_part_end(held), .start = held };

        return held;
    }

    fn statement_part_end(builder: *const Builder, part: u32) u32 {
        assert(part < builder.tree.count());

        const kind = builder.kind_of(part);

        switch (kind) {
            .block, .module => return part,
            .match => if (builder.view_of(part).child_first_of(.match_case)) |case| {
                return case.index();
            },
            else => if (may_have_block(kind)) return part,
        }

        return builder.evaluation.subtree_end(part);
    }

    fn block_child_of(builder: *Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        if (!may_have_block(builder.kind_of(node))) return null;

        const slot = &builder.block_cache[node % block_cache_count];

        if (slot.node == node) return if (slot.block == none) null else slot.block;

        const found = builder.view_of(node).child_first_of(.block);
        const block = if (found) |body| body.index() else none;

        slot.* = .{ .block = block, .node = node };

        return if (block == none) null else block;
    }

    fn spelling_for(builder: *Builder, name: Span, scope: u32) bool {
        assert(name.end() <= builder.source.len);
        assert(scope < builder.semantic.scope_count());

        if (!builder.mangling) return false;

        const text = builder.text_of(name);
        if (!identifier.is_private(text)) return false;

        const class = builder.mangler_of(scope, text) orelse return false;
        const extension = &builder.semantic.extension;
        const index = spelled_search(extension.spelled.const_slice(), name.offset);

        if (index < extension.spelled.count()) {
            const held = extension.spelled.get(index);
            if (held.offset == name.offset) return true;
        }

        if (extension.spelled.full()) {
            builder.outcome_truncate(.bindings);

            return false;
        }

        const spelling = builder.spelling_interned(&.{ .class = class, .text = text }) orelse {
            builder.outcome_truncate(.bindings);

            return false;
        };

        extension.spelled.shift_tail(.{ .from = index, .to = index + 1 });
        extension.spelled.slice()[index] = .{ .offset = name.offset, .text = spelling };

        assert(spelling.length >= mangled_bytes_min);

        return true;
    }

    fn spelling_interned(builder: *Builder, parts: *const identifier.Spelling) ?Span {
        assert(parts.class.len > 0);
        assert(identifier.is_private(parts.text));

        const spellings = &builder.semantic.extension.spellings;
        const offset = spellings.count();

        if (!identifier.spelled_pushed(spellings, parts)) {
            spellings.truncate(offset);

            return null;
        }

        const length = spellings.count() - offset;
        const pushed: Span = .{ .offset = offset, .length = length };
        const spelled = pushed.text(spellings.const_slice());
        const slot = &builder.spelling_cache[name_hash(spelled) % spelling_cache_count];
        const slotted = slot.text(spellings.const_slice());
        const cached = slot.length == length and std.mem.eql(u8, slotted, spelled);

        if (cached) {
            spellings.truncate(offset);

            return slot.*;
        }

        slot.* = pushed;

        return pushed;
    }

    fn spelled_into(
        builder: *const Builder,
        name: Span,
        scope: u32,
        buffer: *[spelled_bytes_max]u8,
    ) ?[]const u8 {
        assert(name.end() <= builder.source.len);
        assert(scope < builder.semantic.scope_count());

        const spelling = builder.spelling_in(name, scope);
        if (spelling.class.len == 0) return spelling.text;

        buffer[0] = '_';

        const class = identifier.written(spelling.class, buffer[1..]) orelse return null;
        const start = 1 + class.len;
        const text = identifier.written(spelling.text, buffer[start..]) orelse return null;

        return buffer[0 .. start + text.len];
    }

    fn spelling_in(builder: *const Builder, name: Span, scope: u32) identifier.Spelling {
        assert(name.end() <= builder.source.len);
        assert(scope < builder.semantic.scope_count());

        const text = builder.text_of(name);
        if (!builder.mangling) return .{ .class = "", .text = text };
        if (!identifier.is_private(text)) return .{ .class = "", .text = text };
        return .{ .class = builder.mangler_of(scope, text) orelse "", .text = text };
    }

    fn mangler_of(builder: *const Builder, scope: u32, text: []const u8) ?[]const u8 {
        assert(builder.mangling);
        assert(scope < builder.semantic.scope_count());
        assert(identifier.is_private(text));

        var held = scope;

        for (0..scope_depth_max + 1) |_| {
            if (held == none) return null;

            const current = builder.semantic.scope_at(held);

            switch (current.kind) {
                .class => return builder.class_spelling(current.node),
                .module => return null,
                .type => if (builder.generic_class_of(current.node)) |class| {
                    if (!builder.type_parameter_named(current.node, text)) return null;

                    return builder.class_spelling(class);
                },
                .comprehension, .function, .lambda, .type_alias => {},
            }

            held = current.parent;
        }

        return null;
    }

    fn class_spelling(builder: *const Builder, node: u32) ?[]const u8 {
        assert(builder.kind_of(node) == .class_def);
        assert(node < builder.tree.count());

        const view = builder.view_of(node);
        const position = view.token_first(.identifier) orelse return null;
        const stripped = identifier.stripped(view.token_at(position).text(builder.source));
        if (stripped.len == 0) return null;

        return stripped;
    }

    fn generic_class_of(builder: *const Builder, node: u32) ?u32 {
        assert(builder.kind_of(node) == .type_params);

        const owner = builder.tree.parent_of(node) orelse return null;
        if (builder.kind_of(owner) != .class_def) return null;

        return owner;
    }

    fn type_parameter_named(builder: *const Builder, node: u32, text: []const u8) bool {
        assert(builder.kind_of(node) == .type_params);
        assert(text.len > 0);

        var children = builder.view_of(node).children();

        for (0..builder.tree.count()) |_| {
            const child = children.next() orelse return false;

            switch (child.kind()) {
                .param_spec, .type_var, .type_var_tuple => {},
                else => continue,
            }

            const position = child.token_first(.identifier) orelse continue;
            if (identifier.equal(child.token_at(position).text(builder.source), text)) return true;
        }

        return false;
    }

    fn record(builder: *Builder, kind: BindingKind, name: Span, node: u32) void {
        assert(node < builder.tree.count());
        assert(name.end() <= builder.source.len);

        _ = builder.record_with(kind, name, node, binding_flags_none);
    }

    fn record_with(
        builder: *Builder,
        kind: BindingKind,
        name: Span,
        node: u32,
        flags: BindingFlags,
    ) ?u32 {
        assert(node < builder.tree.count());
        assert(!flags.private);
        assert(name.length <= std.math.maxInt(u32) - name.offset);

        return builder.record_visible(&.{
            .flags = flags,
            .kind = kind,
            .mangled = true,
            .name = name,
            .node = node,
            .visible = builder.visible_from(node),
        });
    }

    fn record_visible(builder: *Builder, entry: *const VisibleBinding) ?u32 {
        assert(entry.name.length <= std.math.maxInt(u32) - entry.name.offset);
        assert(entry.node < none);
        assert(entry.visible < none);

        const text = builder.text_of(entry.name);
        const natural = builder.natural_of(entry.kind, entry.node);
        const spelled = entry.mangled and builder.spelling_for(entry.name, natural);
        const spelling = if (spelled) spelled_at(builder.semantic, entry.name) else text;
        var held = entry.flags;

        assert(entry.name.end() <= builder.source.len);

        held.mangled = spelled;
        held.private = text.len > 0 and text[0] == '_';
        held.type_checking = builder.type_checking_block != null;

        const scope = builder.target_of(entry.kind, spelling, natural);

        assert(scope < builder.semantic.scope_count());

        held.redirected = scope != natural;

        if (entry.kind.binds()) {
            builder.store(.{ .node = entry.node, .scope = natural }, entry.name, held);
        }

        return builder.declare_binding(&.{
            .flags = held,
            .kind = entry.kind,
            .name = entry.name,
            .node = entry.node,
            .scope = scope,
            .visible = entry.visible,
        });
    }

    fn declare_binding(builder: *Builder, binding: *const DeclaredBinding) ?u32 {
        assert(binding.scope < builder.semantic.scope_count());
        assert(binding.name.end() <= builder.source.len);

        const root = if (builder.lazy_annotations) builder.annotation_root else null;
        const root_local = if (binding.kind == .named) root else null;
        var flags = binding.flags;

        flags.annotation_local = root_local != null;

        const index = builder.semantic.declare(builder.source, binding.scope, &.{
            .dead_zone_end = none,
            .extension = .{
                .branch = builder.branch_current(),
                .declared = null,
                .flags = flags,
                .order = builder.evaluation.order_of(binding.node),
            },
            .from = if (root_local) |node| builder.view_of(node).span().offset else binding.visible,
            .kind = binding.kind,
            .name = binding.name,
            .node = binding.node,
        }) catch |err| switch (err) {
            error.Truncated => {
                builder.outcome_truncate(.bindings);

                return null;
            },
        };

        chain_note(builder.semantic, index);

        return index;
    }

    fn store(builder: *Builder, target: ScopeTarget, name: Span, flags: BindingFlags) void {
        assert(target.node < none);
        assert(name.length > 0);
        assert(target.scope < builder.semantic.scope_count());

        if (!builder.declares_outer) return;
        if (target.scope == 0) return;

        const semantic = builder.semantic;
        const spelling = if (flags.mangled) spelled_at(semantic, name) else builder.text_of(name);
        const newest = semantic.binding_newest(target.scope, &.{
            .name = spelling,
            .source = builder.source,
        }) orelse return;
        const held = &semantic.bindings.slice()[newest];
        if (held.extension.declared == null) return;

        if (builder.scoping == .flow) held.extension.flags.restored = true;

        builder.store_count += 1;

        builder.refer(&.{
            .context = .store,
            .dead_zone = false,
            .extension = .{
                .branch = builder.branch_current(),
                .flags = .{ .mangled = flags.mangled, .type_checking = flags.type_checking },
                .order = builder.evaluation.order_of(target.node),
                .relocated_by = 0,
            },
            .name = name,
            .name_hash = name_hash(builder.text_of(name)),
            .namespace = .value,
            .node = target.node,
            .resolution = .unresolved,
            .scope = target.scope,
        });
    }

    fn refer(builder: *Builder, reference: *const Reference) void {
        assert(reference.extension.branch < builder.semantic.extension.branches.count());
        assert(reference.namespace == .value);

        var held = reference.*;

        if (builder.scoping == .flow) {
            if (builder.declares_outer) {
                held.extension.flags.deleted = outer.deleted_before(
                    builder.semantic,
                    builder.source,
                    &held,
                );
            }
        }

        builder.semantic.refer(builder.source, &held) catch |err| switch (err) {
            error.Truncated => builder.outcome_truncate(.references),
        };
    }

    fn natural_of(builder: *const Builder, kind: BindingKind, node: u32) u32 {
        assert(node < builder.tree.count());

        const walrus = kind == .named or
            (kind == .annotation and builder.is_walrus_target(node));

        const scope = if (walrus)
            builder.containing(builder.reading_scope(node))
        else
            builder.scope_current();

        assert(scope < builder.semantic.scope_count());

        return scope;
    }

    fn is_walrus_target(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const parent = builder.tree.parent_of(node) orelse return false;

        assert(parent < node);

        if (builder.kind_of(parent) != .named_expr) return false;
        return builder.tree.child_first_of(parent) == node;
    }

    fn target_of(
        builder: *const Builder,
        kind: BindingKind,
        spelling: []const u8,
        natural: u32,
    ) u32 {
        assert(spelling.len > 0);
        assert(natural < builder.semantic.scope_count());

        switch (kind) {
            .deletion, .global, .nonlocal => return natural,
            else => {},
        }

        const query: outer.NameQuery = .{ .name = spelling, .source = builder.source };

        if (outer.implicit_cell_of(builder.semantic, &query, natural, builder.version) != null) {
            return natural;
        }

        return outer.redirect_of(builder.semantic, &query, natural);
    }

    fn containing(builder: *const Builder, start: u32) u32 {
        assert(start < none);

        var scope = start;

        assert(scope < builder.semantic.scope_count());

        for (0..scope_depth_max + 1) |_| {
            const held = builder.semantic.scope_at(scope);
            if (held.kind != .comprehension) return scope;
            if (held.parent == none) return scope;

            scope = held.parent;
        }

        assert(scope < builder.semantic.scope_count());

        return scope;
    }
};

const Fixture = struct {
    events: Events,
    gpa: std.mem.Allocator,
    out: ArrayType(Span),
    parser: *Parser,
    raw: ArrayType(Kind),
    scratch: *AnnotationScratch,
    semantic: Semantic,
    source: []const u8,
    tables: Tables,
    tokens: Tokens,
    tree: Tree,
    version: PythonVersion,

    const Scale = struct {
        event_count_max: u32,
        limits: Semantic.Limits,
        token_count_max: u32,
    };

    fn init(fixture: *Fixture, gpa: std.mem.Allocator) !void {
        return fixture.init_with(gpa, .{
            .event_count_max = fixture_event_count_max,
            .limits = limits_fixture,
            .token_count_max = fixture_token_count_max,
        });
    }

    fn init_with(fixture: *Fixture, gpa: std.mem.Allocator, scale: Scale) !void {
        assert(scale.event_count_max > 0);
        assert(scale.token_count_max > 0);

        fixture.gpa = gpa;
        fixture.version = .py310;

        try fixture.events.init(gpa, scale.event_count_max);
        errdefer fixture.events.deinit(gpa);

        fixture.out = try .init(gpa, attribute_depth_max + segment_count_max);
        errdefer fixture.out.deinit(gpa);

        fixture.parser = try gpa.create(Parser);
        errdefer gpa.destroy(fixture.parser);

        fixture.raw = try .init(gpa, scale.token_count_max);
        errdefer fixture.raw.deinit(gpa);

        fixture.scratch = try gpa.create(AnnotationScratch);
        errdefer gpa.destroy(fixture.scratch);

        try fixture.scratch.init(gpa, &.{
            .node_count_max = 1 << 8,
            .token_count_max = 1 << 8,
            .tree_node_count_max = scale.token_count_max,
        });

        errdefer fixture.scratch.deinit(gpa);

        try fixture.semantic.init(gpa, &scale.limits);
        errdefer fixture.semantic.deinit(gpa);

        try fixture.tables.init(gpa, &tables_fixture);
        errdefer fixture.tables.deinit(gpa);

        fixture.tokens = try .init(gpa, scale.token_count_max);
        errdefer fixture.tokens.deinit(gpa);

        fixture.tree = try .init(gpa, .{
            .diagnostic_count_max = fixture_error_count_max,
            .node_count_max = scale.token_count_max,
        });
        fixture.source = "";

        assert(fixture.raw.capacity() == fixture.tokens.items.capacity());
        assert(fixture.semantic.count() == 0);
    }

    fn deinit(fixture: *Fixture) void {
        const gpa = fixture.gpa;

        assert(fixture.raw.capacity() == fixture.tokens.items.capacity());
        assert(fixture.tokens.items.capacity() > 0);

        fixture.tree.deinit(gpa);
        fixture.tokens.deinit(gpa);
        fixture.tables.deinit(gpa);
        fixture.semantic.deinit(gpa);
        fixture.scratch.deinit(gpa);
        gpa.destroy(fixture.scratch);
        fixture.raw.deinit(gpa);
        gpa.destroy(fixture.parser);
        fixture.out.deinit(gpa);
        fixture.events.deinit(gpa);
        fixture.* = undefined;
    }

    fn outcome_of(fixture: *Fixture, source: []const u8) !Structure {
        assert(source.len > 0);
        assert(source.len < fixture.tokens.items.capacity());

        fixture.source = source;

        fixture.tokens.clear();

        try lex(source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        _ = fixture.parser.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.events,
            &fixture.tree,
        );

        const input: SemanticInput = .{
            .builtins = &builtins_fixture,
            .raw = fixture.raw.const_slice(),
            .source = source,
            .tokens = fixture.tokens.slice(),
            .tree = &fixture.tree,
            .version = fixture.version,
        };

        return fixture.semantic.build(&input, fixture.scratch);
    }

    fn build(fixture: *Fixture, source: []const u8) !void {
        assert(source.len > 0);

        const outcome = try fixture.outcome_of(source);

        try std.testing.expectEqual(.complete, outcome);

        assert(fixture.semantic.scope_slice().len > 0);
    }

    fn bind_tables(fixture: *Fixture) !void {
        assert(fixture.source.len > 0);
        assert(fixture.tree.count() > 0);

        try bind(
            fixture.source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.tree,
            &fixture.tables,
        );
    }

    fn bindings_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        assert(expected.len <= std.math.maxInt(u32));

        const bindings = fixture.semantic.binding_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(fixture.source.len > 0);
        assert(bindings.len <= limits_fixture.binding_count_max);

        if (bindings.len != expected.len) {
            for (bindings) |held| {
                const kind = binding_title(held.kind);
                const name = fixture.text_of(held.name);

                std.debug.print("{s} {s} scope {d}\n", .{ kind, name, held.scope });
            }
        }

        try std.testing.expectEqual(expected.len, bindings.len);

        for (bindings, expected) |held, row| {
            const actual = try std.mem.print(&buffer, "{s} {s} scope {d}", .{
                binding_title(held.kind),
                fixture.text_of(held.name),
                held.scope,
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn resolutions_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const references = fixture.semantic.reference_slice();
        var buffer: [row_bytes_max]u8 = undefined;
        var bound: [row_bytes_max]u8 = undefined;

        assert(fixture.source.len > 0);
        assert(references.len <= limits_fixture.reference_count_max);

        try std.testing.expectEqual(expected.len, references.len);

        for (references, expected) |held, row| {
            const actual = try std.mem.print(&buffer, "{s} {s} scope {d}", .{
                fixture.text_of(held.name),
                try resolution_title(&bound, held.resolution),
                held.scope,
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn facts_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const facts = fixture.semantic.fact_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(fixture.source.len > 0);
        assert(facts.len <= limits_fixture.fact_count_max);

        try std.testing.expectEqual(expected.len, facts.len);

        for (facts, expected) |fact, row| {
            const actual = try std.mem.print(&buffer, "{s} {s} {s} {s}", .{
                fact.kind.name(),
                fixture.field_of(fact.local),
                fixture.field_of(fact.remote),
                fixture.field_of(fact.specifier),
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn segments_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const segments = fixture.out.const_slice();

        assert(fixture.source.len > 0);
        assert(segments.len <= attribute_depth_max + segment_count_max);

        try std.testing.expectEqual(expected.len, segments.len);

        for (segments, expected) |span, row| {
            try std.testing.expectEqualStrings(row, fixture.text_of(span));
        }
    }

    fn field_of(fixture: *const Fixture, name: Span) []const u8 {
        assert(name.end() <= fixture.source.len);
        assert(fixture.source.len > 0);

        if (span_empty(name)) return ".";
        return fixture.text_of(name);
    }

    fn text_of(fixture: *const Fixture, name: Span) []const u8 {
        assert(name.end() <= fixture.source.len);
        assert(fixture.source.len > 0);

        return name.text(fixture.source);
    }

    fn name_node(fixture: *const Fixture, wanted: []const u8, ordinal: u32) ?u32 {
        var seen: u32 = 0;

        assert(wanted.len > 0);
        assert(fixture.tree.count() > 0);

        for (0..fixture.tree.count()) |position| {
            const node: u32 = @intCast(position);
            if (fixture.tree.kind_at(node) != .name_node) continue;

            const raw = fixture.raw.const_slice();
            const view = View.init(&fixture.tree, fixture.tokens.slice(), raw, node);
            if (!std.mem.eql(u8, view.text(fixture.source), wanted)) continue;

            if (seen == ordinal) {
                assert(node < std.math.maxInt(u32));

                return node;
            }

            seen += 1;
        }

        return null;
    }

    fn binding_named(fixture: *const Fixture, name: []const u8) ?Binding {
        assert(name.len > 0);
        assert(fixture.source.len > 0);

        for (fixture.semantic.binding_slice()) |held| {
            if (std.mem.eql(u8, fixture.text_of(held.name), name)) return held;
        }

        return null;
    }

    fn reference_named(fixture: *const Fixture, name: []const u8) ?Reference {
        assert(name.len > 0);
        assert(fixture.source.len > 0);

        for (fixture.semantic.reference_slice()) |held| {
            if (std.mem.eql(u8, fixture.text_of(held.name), name)) return held;
        }

        return null;
    }

    fn read_last(fixture: *const Fixture, name: []const u8) View {
        const root = View.init(&fixture.tree, fixture.tokens.slice(), fixture.raw.const_slice(), 0);
        var found: ?u32 = null;

        assert(name.len > 0);
        assert(root.kind() == .module);

        for (0..fixture.tree.count()) |index| {
            const node: u32 = @intCast(index);

            switch (fixture.tree.kind_at(node)) {
                .attribute, .name_node => {},
                else => continue,
            }

            if (std.mem.eql(u8, root.at(node).text(fixture.source), name)) found = node;
        }

        return root.at(found.?);
    }
};

const ExpectedModel = struct {
    bindings: []const []const u8,
    resolutions: []const []const u8,
};

pub const annotation_bytes_max: u32 = 1 << 14;
pub const annotation_depth_max: u32 = support.annotation_depth_max;
pub const attribute_depth_max: u32 = support.attribute_depth_max;
pub const branch_depth_max: u32 = @divFloor(frame_depth_max, 2) - 1;
pub const decorator_depth_max: u32 = 1 << 8;
pub const scope_depth_max: u32 = frame_depth_max;
pub const segment_count_max: u32 = 1 << 6;
const binding_flags_none: BindingFlags = .{};
pub const bisect_step_max: u32 = 33;
const block_cache_count: u32 = 1 << 6;
const mangled_bytes_min: u32 = "_A__x".len;
const order_last: u32 = none - 1;

const repeating_kinds = [_]Kind{
    .async_for,
    .dict_comp,
    .@"for",
    .generator_exp,
    .list_comp,
    .set_comp,
    .@"while",
};

const scope_extension_none: Rules.ScopeExtension = .{};
const spelled_bytes_max: u32 = 1 << 8;
const spelling_bytes_per_binding: u32 = 1 << 4;
const spelling_cache_count: u32 = 1 << 6;
const spelling_count_max: u32 = 1 << 24;
const typed_depth_max: u32 = 1 << 6;
const loaded: Usage = .{ .context = .load, .kind = null, .unpacked = false };
const builtins_fixture = [_][]const u8{ "len", "list", "print", "str", "sum", "tuple" };
const evaluation_node_count_max: u32 = 1 << 8;
const fixture_error_count_max: u32 = 1 << 11;
const fixture_event_count_max: u32 = 1 << 18;
const fixture_token_count_max: u32 = 1 << 16;
const row_bytes_max = 256;

const limits_fixture: Semantic.Limits = .{
    .binding_count_max = 1 << 12,
    .fact_count_max = 1 << 8,
    .reference_count_max = 1 << 14,
    .scope_count_max = 1 << 10,
};

const tables_fixture: Tables.Limits = .{
    .binding_count_max = 1 << 12,
    .reference_count_max = 1 << 14,
    .scope_count_max = 1 << 10,
    .segment_count_max = 1 << 12,
};

const builtins_source =
    \\value = len([1, 2, 3])
    \\text = str(value)
    \\print(text)
    \\missing(value)
    \\
;

const class_scope_source =
    \\field = 1
    \\
    \\
    \\class Holder:
    \\    field = 2
    \\    other = field
    \\
    \\    def read(self):
    \\        return field
    \\
;

const comprehensions_source =
    \\items = [1, 2, 3]
    \\squares = [item * item for item in items]
    \\pairs = {key: key for key in items}
    \\total = sum(value for value in items)
    \\item
    \\
;

const conditional_source =
    \\import os
    \\
    \\if os.name == "nt":
    \\    handle = 1
    \\else:
    \\    handle = 2
    \\
    \\print(handle)
    \\
;

const deletion_source =
    \\value = 1
    \\del value
    \\print(value)
    \\
    \\
    \\def run():
    \\    held = 2
    \\    del held
    \\    return held
    \\
    \\
    \\def caught():
    \\    try:
    \\        pass
    \\    except ValueError as error:
    \\        print(error)
    \\
    \\    return error
    \\
;

const rise_source =
    \\def outer(a: list = f(1)(2), *b, c=[d for d in e(3)]) -> int:
    \\    match f(g(a), (h := b)):
    \\        case [x, y] if x(1) and (lambda z=c(2): z(3)(4)):
    \\            x = [i for i in f(lambda: a)(1) if (j := i)]
    \\        case _:
    \\            pass
    \\    while k(1).l(2):
    \\        for m, n in o(3)[4]:
    \\            p: dict[q(1), r] = {s(2): t for s, t in u(5)}
    \\    else:
    \\        v = w if y(1) else (yield)
    \\@f(1)
    \\class C(g(2), metaclass=h):
    \\    if a: b = 1
    \\    elif c(1): d = 2
    \\    else: e = f(3)
    \\
;

const evaluation_source =
    \\x = a if (b := c) else d
    \\y = [e for f in g if h]
    \\z = {i: j for k in l}
    \\m: n = o
    \\p += q
    \\for r in s:
    \\    pass
    \\t = u = v
    \\w(x1, k=(y1 := y2), *[y1], **z1)
    \\
;

const exports_source =
    \\__all__ = ["first", "second"]
    \\__all__ += ["third"]
    \\
    \\
    \\def first():
    \\    pass
    \\
    \\
    \\def second():
    \\    pass
    \\
    \\
    \\def third():
    \\    pass
    \\
;

const facts_source =
    \\import os
    \\import os.path as held
    \\from collections import OrderedDict
    \\from collections import deque as queue
    \\from . import sibling
    \\from ..package.module import thing
    \\from json import *
    \\
    \\__all__ = ["os", "held", "thing"]
    \\
;

const globals_source =
    \\counter = 0
    \\
    \\
    \\def bump():
    \\    global counter
    \\    counter = counter + 1
    \\
    \\
    \\def read():
    \\    return counter
    \\
;

const nonlocal_source =
    \\def outer():
    \\    held = 1
    \\
    \\    def inner():
    \\        nonlocal held
    \\        held = 2
    \\
    \\    inner()
    \\
    \\    return held
    \\
    \\
    \\def bare():
    \\    def inner():
    \\        nonlocal missing
    \\        missing = 1
    \\
    \\    return inner
    \\
;

const parameters_source =
    \\def run(first, second=1, *rest, keyword=2, **extra):
    \\    return first, second, rest, keyword, extra
    \\
    \\
    \\lam = lambda left, right=1: left + right
    \\
;

const qualified_source =
    \\import os
    \\import os.path
    \\import numpy as np
    \\
    \\from collections import OrderedDict as OD
    \\from . import sibling
    \\from ..pkg import thing
    \\
    \\
    \\def local():
    \\    return 1
    \\
    \\
    \\print(os.path.join("a"))
    \\print(np.array([]))
    \\print(OD.fromkeys([]))
    \\print(sibling.value)
    \\print(thing.value)
    \\print(local.__doc__)
    \\print(len.__doc__)
    \\
;

const redefinition_source =
    \\import os
    \\import os
    \\
    \\value = 1
    \\value = 2
    \\
    \\
    \\def run():
    \\    pass
    \\
    \\
    \\def run():
    \\    pass
    \\
;

const shadowing_source =
    \\value = 1
    \\
    \\
    \\def outer():
    \\    value = 2
    \\
    \\    def inner():
    \\        return value
    \\
    \\    return inner
    \\
    \\
    \\def reader():
    \\    return value
    \\
;

const star_source =
    \\from os.path import *
    \\
    \\print(join("a", "b"))
    \\print(missing_name)
    \\
;

const string_annotations_source =
    \\from typing import TYPE_CHECKING
    \\
    \\if TYPE_CHECKING:
    \\    from collections import OrderedDict
    \\    from decimal import Decimal
    \\
    \\import json
    \\
    \\
    \\def read(held: "OrderedDict[str, int]") -> "json.JSONDecoder":
    \\    return held
    \\
    \\
    \\value: "Decimal" = 1
    \\
;

const type_parameters_source =
    \\type Alias[T] = list[T]
    \\
    \\
    \\def run[T](value: T) -> T:
    \\    return value
    \\
    \\
    \\class Holder[T]:
    \\    def read(self) -> T:
    \\        return self
    \\
;

const unused_source =
    \\import os
    \\import sys as system
    \\
    \\
    \\def run():
    \\    held = 1
    \\    other = 2
    \\
    \\    return other
    \\
;

const walrus_source =
    \\items = [1, 2, 3]
    \\found = [total for value in items if (total := value * 2) > 2]
    \\print(total)
    \\
    \\
    \\def run():
    \\    if (held := len(items)) > 0:
    \\        return held
    \\
    \\    return 0
    \\
;

const builtins_bindings = [_][]const u8{ "Assignment value scope 0", "Assignment text scope 0" };

const builtins_resolutions = [_][]const u8{
    "len Builtin scope 0",
    "str Builtin scope 0",
    "value Bound(0) scope 0",
    "print Builtin scope 0",
    "text Bound(1) scope 0",
    "missing Unresolved scope 0",
    "value Bound(0) scope 0",
};

const class_scope_bindings = [_][]const u8{
    "Assignment field scope 0",
    "ClassDefinition Holder scope 0",
    "Assignment field scope 1",
    "Assignment other scope 1",
    "FunctionDefinition read scope 1",
    "Parameter self scope 2",
};

const class_scope_resolutions = [_][]const u8{
    "field Bound(2) scope 1",
    "field Bound(0) scope 2",
};

const comprehensions_bindings = [_][]const u8{
    "Assignment items scope 0",
    "Assignment squares scope 0",
    "ComprehensionVariable item scope 1",
    "Assignment pairs scope 0",
    "ComprehensionVariable key scope 2",
    "Assignment total scope 0",
    "ComprehensionVariable value scope 3",
};

const comprehensions_resolutions = [_][]const u8{
    "item Bound(2) scope 1",
    "item Bound(2) scope 1",
    "items Bound(0) scope 0",
    "key Bound(4) scope 2",
    "key Bound(4) scope 2",
    "items Bound(0) scope 0",
    "sum Builtin scope 0",
    "value Bound(6) scope 3",
    "items Bound(0) scope 0",
    "item Unresolved scope 0",
};

const conditional_bindings = [_][]const u8{
    "Import os scope 0",
    "Assignment handle scope 0",
    "Assignment handle scope 0",
};

const conditional_resolutions = [_][]const u8{
    "os Bound(0) scope 0",
    "print Builtin scope 0",
    "handle Bound(2) scope 0",
};

const deletion_bindings = [_][]const u8{
    "Assignment value scope 0",
    "Deletion value scope 0",
    "FunctionDefinition run scope 0",
    "Assignment held scope 1",
    "Deletion held scope 1",
    "FunctionDefinition caught scope 0",
    "ExceptVariable error scope 2",
    "Deletion error scope 2",
};

const deletion_resolutions = [_][]const u8{
    "value Bound(0) scope 0",
    "print Builtin scope 0",
    "value Bound(1) scope 0",
    "held Bound(3) scope 1",
    "held Bound(4) scope 1",
    "ValueError Builtin scope 2",
    "print Builtin scope 2",
    "error Bound(6) scope 2",
    "error Bound(7) scope 2",
};

const evaluation_pairs = [_][2][]const u8{
    .{ "c", "b" },
    .{ "b", "a" },
    .{ "a", "d" },
    .{ "g", "f" },
    .{ "f", "h" },
    .{ "h", "e" },
    .{ "l", "k" },
    .{ "k", "i" },
    .{ "i", "j" },
    .{ "n", "o" },
    .{ "o", "m" },
    .{ "q", "p" },
    .{ "s", "r" },
    .{ "v", "t" },
    .{ "t", "u" },
    .{ "x1", "y2" },
    .{ "y2", "z1" },
};

const exports_bindings = [_][]const u8{
    "Assignment __all__ scope 0",
    "Augmented __all__ scope 0",
    "FunctionDefinition first scope 0",
    "FunctionDefinition second scope 0",
    "FunctionDefinition third scope 0",
};

const facts_bindings = [_][]const u8{
    "Import os scope 0",
    "Import held scope 0",
    "ImportFrom OrderedDict scope 0",
    "ImportFrom queue scope 0",
    "ImportFrom sibling scope 0",
    "ImportFrom thing scope 0",
    "ImportStar * scope 0",
    "Assignment __all__ scope 0",
};

const facts_facts = [_][]const u8{
    "ImportNamed os os os",
    "ImportNamed held os.path os.path",
    "ImportNamed OrderedDict OrderedDict collections",
    "ImportNamed queue deque collections",
    "ImportNamed sibling sibling .",
    "ImportNamed thing thing ..package.module",
    "ImportNamespace . . json",
    "ExportNamed os os .",
    "ExportNamed held held .",
    "ExportNamed thing thing .",
};

const globals_bindings = [_][]const u8{
    "Assignment counter scope 0",
    "FunctionDefinition bump scope 0",
    "Global counter scope 1",
    "FunctionDefinition read scope 0",
};

const globals_resolutions = [_][]const u8{
    "counter Bound(0) scope 1",
    "counter Bound(0) scope 1",
    "counter Bound(0) scope 2",
};

const nonlocal_bindings = [_][]const u8{
    "FunctionDefinition outer scope 0",
    "Assignment held scope 1",
    "FunctionDefinition inner scope 1",
    "Nonlocal held scope 2",
    "FunctionDefinition bare scope 0",
    "FunctionDefinition inner scope 3",
    "Nonlocal missing scope 4",
    "Assignment missing scope 4",
};

const nonlocal_resolutions = [_][]const u8{
    "held Bound(1) scope 2",
    "inner Bound(2) scope 1",
    "held Bound(1) scope 1",
    "inner Bound(5) scope 3",
};

const parameters_bindings = [_][]const u8{
    "FunctionDefinition run scope 0",
    "Parameter first scope 1",
    "Parameter second scope 1",
    "Parameter rest scope 1",
    "Parameter keyword scope 1",
    "Parameter extra scope 1",
    "Assignment lam scope 0",
    "Parameter left scope 2",
    "Parameter right scope 2",
};

const parameters_resolutions = [_][]const u8{
    "first Bound(1) scope 1",
    "second Bound(2) scope 1",
    "rest Bound(3) scope 1",
    "keyword Bound(4) scope 1",
    "extra Bound(5) scope 1",
    "left Bound(7) scope 2",
    "right Bound(8) scope 2",
};

const redefinition_bindings = [_][]const u8{
    "Import os scope 0",
    "Import os scope 0",
    "Assignment value scope 0",
    "Assignment value scope 0",
    "FunctionDefinition run scope 0",
    "FunctionDefinition run scope 0",
};

const shadowing_bindings = [_][]const u8{
    "Assignment value scope 0",
    "FunctionDefinition outer scope 0",
    "Assignment value scope 1",
    "FunctionDefinition inner scope 1",
    "FunctionDefinition reader scope 0",
};

const shadowing_resolutions = [_][]const u8{
    "value Bound(2) scope 2",
    "inner Bound(3) scope 1",
    "value Bound(0) scope 3",
};

const star_bindings = [_][]const u8{"ImportStar * scope 0"};

const star_resolutions = [_][]const u8{
    "print Builtin scope 0",
    "join Maybe scope 0",
    "print Builtin scope 0",
    "missing_name Maybe scope 0",
};

const type_parameters_bindings = [_][]const u8{
    "TypeAlias Alias scope 0",
    "TypeParameter T scope 1",
    "FunctionDefinition run scope 0",
    "TypeParameter T scope 3",
    "Parameter value scope 4",
    "ClassDefinition Holder scope 0",
    "TypeParameter T scope 5",
    "FunctionDefinition read scope 6",
    "Parameter self scope 7",
};

const type_parameters_resolutions = [_][]const u8{
    "list Builtin scope 2",
    "T Bound(1) scope 2",
    "T Bound(3) scope 3",
    "T Bound(3) scope 3",
    "value Bound(4) scope 4",
    "T Bound(6) scope 6",
    "self Bound(8) scope 7",
};

const unused_bindings = [_][]const u8{
    "Import os scope 0",
    "Import system scope 0",
    "FunctionDefinition run scope 0",
    "Assignment held scope 1",
    "Assignment other scope 1",
};

const unused_resolutions = [_][]const u8{"other Bound(4) scope 1"};

const walrus_bindings = [_][]const u8{
    "Assignment items scope 0",
    "Assignment found scope 0",
    "ComprehensionVariable value scope 1",
    "Named total scope 0",
    "FunctionDefinition run scope 0",
    "Named held scope 2",
};

const walrus_resolutions = [_][]const u8{
    "total Bound(3) scope 1",
    "items Bound(0) scope 0",
    "value Bound(2) scope 1",
    "print Builtin scope 0",
    "total Bound(3) scope 0",
    "len Builtin scope 2",
    "items Bound(0) scope 2",
    "held Bound(5) scope 2",
};

comptime {
    assert(annotation_depth_max <= scope_depth_max);
    assert(bisect_step_max > @bitSizeOf(u32));

    for (repeating_kinds) |kind| assert(kind.is_boundary());
}

pub fn branch_slice(semantic: *const Semantic) []const Branch {
    const branches = semantic.extension.branches.const_slice();

    assert(branches.len <= semantic.extension.branches.capacity());
    if (branches.len > 0) assert(branches[0].parent == none);

    return branches;
}

pub fn branch_within(semantic: *const Semantic, query: BranchOrder) bool {
    if (query.branch) |held| assert(held < std.math.maxInt(u32));

    const branches = &semantic.extension.branches;
    var held = query.branch;

    if (query.branch) |index| assert(index < branches.count());
    if (query.ancestor) |index| assert(index < branches.count());

    for (0..branch_depth_max + 1) |_| {
        if (held == query.ancestor) return true;

        const index = held orelse return false;
        const parent = branches.get(index).parent;

        held = if (parent == none) null else parent;
    }

    return false;
}

pub fn chain_used(semantic: *const Semantic, source: []const u8, binding: ?u32) bool {
    assert(source.len <= std.math.maxInt(u32));
    if (binding) |held| assert(held < std.math.maxInt(u32));

    const held = get(semantic, binding) orelse return false;
    const name = spelling_of(semantic, source, &held);
    var index = semantic.binding_newest(held.scope, &.{ .name = name, .source = source });

    assert(held.scope < semantic.scope_count());

    for (0..semantic.count() + 1) |_| {
        const current = index orelse break;
        if (is_used(semantic, current)) return true;

        const shadowed = semantic.at(current).name_previous;

        assert(shadowed == none or shadowed < current);

        if (shadowed == none) break;
        if (semantic.at(shadowed).kind == .deletion) break;

        index = shadowed;
    }

    return false;
}

pub fn export_slice(semantic: *const Semantic) []const Span {
    const exports = semantic.extension.exports.const_slice();

    assert(exports.len <= semantic.extension.exports.capacity());
    if (exports.len > 0) assert(semantic.scope_count() > 0);

    return exports;
}

pub fn exports_exact(semantic: *const Semantic) bool {
    assert(semantic.extension.exports.count() <= semantic.extension.exports.capacity());

    return semantic.extension.exports_exact;
}

pub fn get(semantic: *const Semantic, index: ?u32) ?Binding {
    if (index) |held| assert(held < std.math.maxInt(u32));

    const held = index orelse return null;
    if (held >= semantic.count()) return null;

    const binding = semantic.at(held);

    assert(binding.scope < semantic.scope_count());
    assert(binding.name_previous == none or binding.name_previous < held);

    return binding;
}

pub fn is_used(semantic: *const Semantic, binding: ?u32) bool {
    if (binding) |held| assert(held < std.math.maxInt(u32));

    const held = get(semantic, binding) orelse return false;
    var references = semantic.references_of(binding.?);

    assert(held.name_previous == none or held.name_previous < binding.?);
    assert(held.scope < semantic.scope_count());

    for (0..held.reference_count) |_| {
        const reference = references.next() orelse break;
        if (reference.context != .store) return true;
    }

    return false;
}

pub fn matches(
    semantic: *const Semantic,
    query: *const MatchQuery,
    out: *ArrayType(Span),
) bool {
    assert(query.member.len > 0);
    assert(query.module.len > 0);
    assert(query.source.len <= std.math.maxInt(u32));
    assert(query.view.span().end() <= query.source.len);

    const qualified = qualified_name_of(semantic, query.source, query.view, out);
    const written = out.const_slice();
    if (written.len == 0) return false;

    const head = written.len - 1;
    if (!identifier.equal(written[head].text(query.source), query.member)) return false;

    const segments = written[0..head];

    return switch (qualified) {
        .builtin => segments.len == 0 and std.mem.eql(u8, query.module, "builtins"),
        .resolved => path_is(segments, &.{ .path = query.module, .source = query.source }) or
            (std.mem.eql(u8, query.module, "typing") and
                path_is(segments, &.{ .path = "typing_extensions", .source = query.source })),
        .local, .relative, .unresolved => false,
    };
}

pub fn qualified_name_of(
    semantic: *const Semantic,
    source: []const u8,
    view: View,
    out: *ArrayType(Span),
) Qualified {
    assert(source.len <= std.math.maxInt(u32));
    assert(view.node < view.tree.count());

    var chain: [attribute_depth_max]Span = undefined;
    var depth: u32 = 0;
    var held = view;

    out.clear();

    for (0..attribute_depth_max + 1) |_| {
        if (held.kind() != .attribute) break;
        if (depth == attribute_depth_max) return .unresolved;

        const position = position_last(held.positions_of(.identifier)) orelse
            return .unresolved;

        chain[depth] = held.token_at(position).span();
        depth += 1;
        held = held.child_first() orelse return .unresolved;
    }

    if (held.kind() != .name_node) return .unresolved;

    const reference = reference_of(semantic, held.index()) orelse return .unresolved;
    const resolution = semantic.reference_at(reference).resolution;
    const outcome = head_of(semantic, source, held, resolution, out);

    if (outcome == .unresolved) {
        out.clear();

        return outcome;
    }

    var index = depth;

    for (0..depth) |_| {
        index -= 1;

        if (out.full()) {
            out.clear();

            return .unresolved;
        }

        out.push(chain[index]);
    }

    assert(out.count() >= depth);
    assert(outcome != .unresolved);

    return outcome;
}

pub fn reference_from(semantic: *const Semantic, node: u32) u32 {
    const references = semantic.reference_slice();
    var low: u32 = 0;
    var high: u32 = @intCast(references.len);

    for (0..bisect_step_max) |_| {
        if (low >= high) break;

        const middle = low + @divFloor(high - low, 2);

        if (references[middle].node < node) {
            low = middle + 1;
        } else {
            high = middle;
        }
    }

    assert(low == high);
    if (low > 0) assert(references[low - 1].node < node);

    return low;
}

pub fn reference_of(semantic: *const Semantic, node: u32) ?u32 {
    assert(node < none);

    const references = semantic.reference_slice();
    const index = reference_from(semantic, node);

    assert(index <= references.len);

    if (index == references.len) return null;
    if (references[index].node != node) return null;

    return index;
}

pub fn same_branch(semantic: *const Semantic, pair: BranchPair) bool {
    assert(pair.left < semantic.extension.branches.count());
    assert(pair.right < semantic.extension.branches.count());

    return pair.left == pair.right;
}

pub fn spelling_of(semantic: *const Semantic, source: []const u8, item: anytype) []const u8 {
    assert(item.name.end() <= source.len);

    if (!item.extension.flags.mangled) return item.name.text(source);
    return spelled_at(semantic, item.name);
}

fn spelled_at(semantic: *const Semantic, name: Span) []const u8 {
    assert(name.length > 0);

    const spelled = spelled_for(semantic, name).?;

    assert(spelled.len >= mangled_bytes_min);

    return spelled;
}

pub fn spelled_for(semantic: *const Semantic, name: Span) ?[]const u8 {
    assert(name.length > 0);

    const spelled = semantic.extension.spelled.const_slice();
    const index = spelled_search(spelled, name.offset);
    if (index == spelled.len) return null;
    if (spelled[index].offset != name.offset) return null;

    assert(spelled[index].text.length >= mangled_bytes_min);

    return spelled[index].text.text(semantic.extension.spellings.const_slice());
}

fn spelled_search(spelled: []const Spelled, offset: u32) u32 {
    assert(spelled.len <= std.math.maxInt(u32));

    var low: u32 = 0;
    var high: u32 = @intCast(spelled.len);

    for (0..bisect_step_max) |_| {
        if (low >= high) break;

        const middle = low + @divFloor(high - low, 2);

        if (spelled[middle].offset < offset) {
            low = middle + 1;
        } else {
            high = middle;
        }
    }

    assert(low == high);
    if (low > 0) assert(spelled[low - 1].offset < offset);

    return low;
}

pub fn chain_note(semantic: *Semantic, index: u32) void {
    assert(index < none);

    const bindings = semantic.bindings.slice();
    const held = &bindings[index];

    assert(index + 1 == semantic.count());
    assert(held.extension.declared == null);

    if (held.name_previous != none) {
        const earlier = &bindings[held.name_previous];

        held.extension.declared = earlier.extension.declared;
        earlier.extension.flags.shadowed = earlier.extension.flags.shadowed or held.kind.binds();
        earlier.extension.flags.deleted = earlier.extension.flags.deleted or held.kind == .deletion;
    }

    if (held.extension.declared == null) {
        switch (held.kind) {
            .global, .nonlocal => held.extension.declared = held.kind,
            else => {},
        }
    }

    link_note(semantic, index);
}

fn link_note(semantic: *Semantic, index: u32) void {
    assert(index < semantic.count());
    assert(semantic.extension.links.count() == index);

    const held = semantic.at(index);
    const links = &semantic.extension.links;

    const earlier: ChainLink = if (held.name_previous == none)
        .{ .answering = none, .undeclared = none }
    else
        links.get(held.name_previous);

    const is_declaration = switch (held.kind) {
        .global, .nonlocal => true,
        else => false,
    };

    links.push(.{
        .answering = if (held.kind.answers()) index else earlier.answering,
        .undeclared = if (is_declaration) earlier.undeclared else index,
    });

    assert(links.count() == semantic.count());
}

fn head_of(
    semantic: *const Semantic,
    source: []const u8,
    head: View,
    resolution: Resolution,
    out: *ArrayType(Span),
) Qualified {
    assert(head.kind() == .name_node);
    assert(out.empty());
    assert(source.len <= std.math.maxInt(u32));
    if (resolution == .bound) assert(resolution.bound < semantic.count());

    const binding = switch (resolution) {
        .builtin => {
            if (out.full()) return .unresolved;

            out.push(head.span());

            return .builtin;
        },
        .bound => |index| index,
        .external => unreachable,
        .maybe, .unresolved => return .unresolved,
    };

    const bound = semantic.at(binding);

    if (!bound.kind.imports()) {
        if (out.full()) return .unresolved;

        out.push(head.span());

        return .{ .local = binding };
    }

    const alias = head.at(bound.node);

    switch (bound.kind) {
        .import, .submodule_import => {
            const cast = alias.as_alias() orelse return .unresolved;

            cast.name_segments(out) catch |err| switch (err) {
                error.Truncated => return .unresolved,
            };

            if (cast.asname_token() == null) out.truncate(1);

            return .resolved;
        },
        else => return remote_of(source, alias, out),
    }
}

fn scope_kind_of(kind: Kind) ScopeKind {
    assert(kind.is_node());

    const result: ScopeKind = switch (kind) {
        .async_function_def, .function_def => .function,
        .class_def => .class,
        .dict_comp, .generator_exp, .list_comp, .set_comp => .comprehension,
        .lambda => .lambda,
        .type_alias => .type_alias,
        .type_params => .type,
        else => unreachable,
    };

    if (opens_a_scope(kind)) assert(result != .type);
    if (kind == .type_params) assert(result == .type);

    return result;
}

fn semantic_build(
    semantic: *Semantic,
    input: *const SemanticInput,
    scratch: *AnnotationScratch,
) Structure {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    semantic.clear();
    semantic.scope_root(.module, 0, scope_extension_none);
    semantic.extension.branches.push(.{ .node = none, .parent = none });

    var builder: Builder = .init(semantic, input, scratch);

    builder.collect();

    semantic.extension.has_future_annotations = builder.future_annotations;
    semantic.extension.version = input.version;

    var outcome = builder.outcome;
    const is_block_scoped = outcome == .complete and input.scoping == .block;

    if (is_block_scoped) {
        symbols_complete(semantic, input) catch |err| switch (err) {
            error.Truncated => outcome = .{ .truncated = .bindings },
        };
    }

    const settled = outcome == .complete and
        semantic.count() > 0 and
        (builder.store_count > 0 or builder.declares_outer);

    if (settled) outer.settle(semantic, input.source, input.scoping, input.version);

    outer.exports_check_bindings(semantic, input.source);

    semantic.resolve(input.source, &.{
        .builtins = input.builtins,
        .captures = semantic.reference_next.const_slice(),
        .future_annotations = builder.future_annotations,
        .module_annotations = builder.module_annotations,
        .module_conditional_annotations = builder.module_conditional_annotations,
        .package_init = input.package_init,
        .scoping = input.scoping,
        .version = input.version,
    });

    builder.back_edges();

    if (builder.declares_outer) uses_build(semantic, input);

    assert(semantic.extension.branches.count() >= 1);

    return outcome;
}

fn symbols_complete(semantic: *Semantic, input: *const SemanticInput) error{Truncated}!void {
    assert(input.scoping == .block);
    assert(semantic.scope_count() > 0);

    try outer.deletions_declare(semantic, input.source);

    if (semantic.count() > 0) try captures_find(semantic, input);
}

fn references_sorted(references: []const Reference) bool {
    assert(references.len <= std.math.maxInt(u32));

    if (references.len < 2) return true;

    assert(references.len >= 2);

    for (references[0 .. references.len - 1], references[1..]) |left, right| {
        if (left.node > right.node) return false;
    }

    return true;
}

fn stored(kind: BindingKind) Usage {
    const usage: Usage = .{ .context = .store, .kind = kind, .unpacked = false };

    assert(usage.kind != null);
    assert(kind != .deletion);

    return usage;
}

fn remote_of(source: []const u8, alias: View, out: *ArrayType(Span)) Qualified {
    assert(alias.span().end() <= source.len);

    const statement = alias.parent() orelse return .unresolved;
    const cast = statement.as_import() orelse return .unresolved;

    assert(alias.kind() == .alias);

    cast.module_segments(out) catch |err| switch (err) {
        error.Truncated => return .unresolved,
    };

    const position = alias.token_first(.identifier) orelse return .unresolved;

    if (out.full()) return .unresolved;

    out.push(alias.token_at(position).span());

    assert(source.len > 0);

    const level = cast.level();
    if (level > 0) return .{ .relative = level };
    return .resolved;
}

fn binding_title(kind: BindingKind) []const u8 {
    @setEvalBranchQuota(1 << 14);

    const title: []const u8 = switch (kind) {
        inline else => |tag| comptime camel_of(@tagName(tag)),
    };

    assert(title.len > 0);
    assert(std.ascii.isUpper(title[0]));

    return title;
}

fn resolution_title(buffer: []u8, resolution: Resolution) ![]const u8 {
    assert(buffer.len > 0);
    assert(buffer.len <= row_bytes_max);
    if (resolution == .bound) assert(resolution.bound < std.math.maxInt(u32));

    return switch (resolution) {
        .bound => |index| try std.mem.print(buffer, "Bound({d})", .{index}),
        .builtin => "Builtin",
        .external => unreachable,
        .maybe => "Maybe",
        .unresolved => "Unresolved",
    };
}

fn fixture_expect(source: []const u8, expected: *const ExpectedModel) !void {
    assert(source.len > 0);
    assert(expected.bindings.len > 0);
    assert(expected.resolutions.len <= std.math.maxInt(u32));

    try fixture_expect_at(source, .py310, expected);
}

fn fixture_expect_at(
    source: []const u8,
    version: PythonVersion,
    expected: *const ExpectedModel,
) !void {
    assert(expected.resolutions.len <= std.math.maxInt(u32));

    var fixture: Fixture = undefined;

    assert(source.len > 0);
    assert(expected.bindings.len > 0);

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    fixture.version = version;

    try fixture.build(source);
    try fixture.bindings_expect(expected.bindings);
    try fixture.resolutions_expect(expected.resolutions);
}

fn dead_zones_expect(source: []const u8, expected: []const bool) !void {
    assert(source.len > 0);
    assert(expected.len > 0);

    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);

    const references = fixture.semantic.reference_slice();

    try std.testing.expectEqual(expected.len, references.len);

    for (references, expected) |held, dead| try std.testing.expectEqual(dead, held.dead_zone);
}

fn elif_chain(buffer: []u8, links: u32) []const u8 {
    const head = "if value:\n    held = 1\n";
    const link = "elif value:\n    held = 1\n";
    var length: usize = head.len;

    assert(buffer.len >= head.len + links * link.len);
    assert(links > 0);

    @memcpy(buffer[0..head.len], head);

    for (0..links) |_| {
        @memcpy(buffer[length..][0..link.len], link);
        length += link.len;
    }

    return buffer[0..length];
}

fn tally(iterator: anytype) u32 {
    comptime assert(@hasDecl(@TypeOf(iterator), "next"));

    var rest = iterator;
    var total: u32 = 0;

    for (0..fixture_token_count_max) |_| {
        if (rest.next() == null) break;

        total += 1;
    }

    assert(total <= fixture_token_count_max);

    return total;
}

test "a load without a binding is unresolved or a builtin" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(builtins_source);
    try fixture.bindings_expect(&builtins_bindings);
    try fixture.resolutions_expect(&builtins_resolutions);
    try std.testing.expect(!fixture.semantic.scope_at(0).dynamic);
}

test "a class scope is invisible to a function inside it" {
    try fixture_expect(class_scope_source, &.{
        .bindings = &class_scope_bindings,
        .resolutions = &class_scope_resolutions,
    });
}

test "a comprehension keeps its iteration variable" {
    try fixture_expect(comprehensions_source, &.{
        .bindings = &comprehensions_bindings,
        .resolutions = &comprehensions_resolutions,
    });
}

test "a conditional binding reads as the last one" {
    try fixture_expect(conditional_source, &.{
        .bindings = &conditional_bindings,
        .resolutions = &conditional_resolutions,
    });
}

test "a deletion binds and a handler name is gone below the block that caught it" {
    try fixture_expect(deletion_source, &.{
        .bindings = &deletion_bindings,
        .resolutions = &deletion_resolutions,
    });
}

test "an all assignment records its exports" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(exports_source);
    try fixture.bindings_expect(&exports_bindings);
    try fixture.resolutions_expect(&.{"__all__ Bound(0) scope 0"});

    const exports = export_slice(&fixture.semantic);

    try std.testing.expectEqual(3, exports.len);
    try std.testing.expectEqualStrings("first", fixture.text_of(exports[0]));
    try std.testing.expectEqualStrings("second", fixture.text_of(exports[1]));
    try std.testing.expectEqualStrings("third", fixture.text_of(exports[2]));
}

test "an import fact records the body it runs in" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(
        "import pkg.mod\n\n\nclass Holder:\n    from b import value\n\n\n" ++
            "def run():\n    from b import other\n",
    );

    try fixture.facts_expect(&.{
        "ImportNamed pkg pkg pkg.mod",
        "ImportNamed value value b",
        "ImportNamed other other b",
    });

    const facts = fixture.semantic.fact_slice();

    try std.testing.expectEqual(Fact.Placement.module, facts[0].placement);
    try std.testing.expectEqual(Fact.Placement.class_body, facts[1].placement);
    try std.testing.expectEqual(Fact.Placement.function_body, facts[2].placement);
}

test "an append or extend on all adds its exports" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(
        "__all__ = ['a']\n__all__.append('b')\n__all__.extend(['c'])\na = b = c = 1\n",
    );

    const exports = export_slice(&fixture.semantic);

    try std.testing.expectEqual(3, exports.len);
    try std.testing.expectEqualStrings("a", fixture.text_of(exports[0]));
    try std.testing.expectEqualStrings("b", fixture.text_of(exports[1]));
    try std.testing.expectEqualStrings("c", fixture.text_of(exports[2]));
    try std.testing.expect(exports_exact(&fixture.semantic));
}

test "a compatibility spelling of all and append still adds its export" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("__all__ = ['a']\n__\u{FF41}ll__.\u{FF41}ppend('b')\na = b = 1\n");

    const exports = export_slice(&fixture.semantic);

    try std.testing.expectEqual(2, exports.len);
    try std.testing.expectEqualStrings("a", fixture.text_of(exports[0]));
    try std.testing.expectEqualStrings("b", fixture.text_of(exports[1]));
    try std.testing.expect(exports_exact(&fixture.semantic));
}

test "a concatenated string in all is not read as its first part" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("__all__ = ['a', 'b' 'c']\n");

    const exports = export_slice(&fixture.semantic);

    try std.testing.expectEqual(1, exports.len);
    try std.testing.expectEqualStrings("a", fixture.text_of(exports[0]));
    try std.testing.expect(!exports_exact(&fixture.semantic));
}

test "an all built from another module is inexact" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("import base\n__all__ = base.__all__ + ['x']\n__all__.remove('y')\n");

    const exports = export_slice(&fixture.semantic);

    try std.testing.expectEqual(1, exports.len);
    try std.testing.expectEqualStrings("x", fixture.text_of(exports[0]));
    try std.testing.expect(!exports_exact(&fixture.semantic));
}

test "the module facts name every import form and every export" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(facts_source);
    try fixture.bindings_expect(&facts_bindings);
    try fixture.resolutions_expect(&.{});
    try fixture.facts_expect(&facts_facts);
}

test "a global declaration redirects to the module scope" {
    try fixture_expect(globals_source, &.{
        .bindings = &globals_bindings,
        .resolutions = &globals_resolutions,
    });
}

test "a nonlocal declaration redirects to the enclosing function" {
    try fixture_expect(nonlocal_source, &.{
        .bindings = &nonlocal_bindings,
        .resolutions = &nonlocal_resolutions,
    });
}

test "a parameter binds in the scope it opens" {
    try fixture_expect(parameters_source, &.{
        .bindings = &parameters_bindings,
        .resolutions = &parameters_resolutions,
    });
}

test "a redefinition chains to the binding it shadows" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(redefinition_source);
    try fixture.bindings_expect(&redefinition_bindings);
    try fixture.resolutions_expect(&.{});

    const expected = [_]u32{ none, 0, none, 2, none, 4 };

    for (fixture.semantic.binding_slice(), expected) |held, shadowed| {
        try std.testing.expectEqual(shadowed, held.name_previous);
    }
}

test "a load walks local then enclosing then module then builtins" {
    try fixture_expect(shadowing_source, &.{
        .bindings = &shadowing_bindings,
        .resolutions = &shadowing_resolutions,
    });
}

test "a star import degrades a failed load to maybe" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(star_source);
    try fixture.bindings_expect(&star_bindings);
    try fixture.resolutions_expect(&star_resolutions);
    try std.testing.expect(fixture.semantic.scope_at(0).dynamic);
}

test "a type parameter binds beside its definition" {
    try fixture_expect(type_parameters_source, &.{
        .bindings = &type_parameters_bindings,
        .resolutions = &type_parameters_resolutions,
    });
}

test "an import binds its alias and a load reads it" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(unused_source);
    try fixture.bindings_expect(&unused_bindings);
    try fixture.resolutions_expect(&unused_resolutions);

    const references_first = tally(fixture.semantic.references_of(0));
    const references_second = tally(fixture.semantic.references_of(4));
    const bindings_first = tally(fixture.semantic.bindings_of(1));

    try std.testing.expectEqual(0, references_first);
    try std.testing.expectEqual(1, references_second);
    try std.testing.expectEqual(2, bindings_first);
}

test "the evaluation order permutes the tree the way ruff visits it" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(evaluation_source);

    const input: SemanticInput = .{
        .builtins = &builtins_fixture,
        .raw = fixture.raw.const_slice(),
        .source = evaluation_source,
        .tokens = fixture.tokens.slice(),
        .tree = &fixture.tree,
        .version = .py310,
    };

    var builder: Builder = .init(&fixture.semantic, &input, fixture.scratch);
    var seen: [evaluation_node_count_max]bool = @splat(false);
    const count = fixture.tree.count();
    const call = fixture.tree.parent_of(fixture.name_node("w", 0).?).?;

    try std.testing.expect(count <= evaluation_node_count_max);

    builder.evaluation.call_enter(call);

    for (0..count) |node| {
        const order = builder.evaluation.order_of(@intCast(node));

        try std.testing.expect(!seen[order]);

        seen[order] = true;
    }

    for (evaluation_pairs) |pair| {
        const before = builder.evaluation.order_of(fixture.name_node(pair[0], 0).?);
        const after = builder.evaluation.order_of(fixture.name_node(pair[1], 0).?);

        try std.testing.expect(before < after);
    }

    const target = builder.evaluation.order_of(fixture.name_node("y1", 0).?);
    const spread = builder.evaluation.order_of(fixture.name_node("y1", 1).?);

    try std.testing.expect(spread < target);
}

test "a stored evaluation order equals the one a fresh climb finds" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(evaluation_source);

    const tree = &fixture.tree;
    const count = tree.count();
    const call = tree.parent_of(fixture.name_node("w", 0).?).?;
    const shifts = &fixture.scratch.shifts;
    var fresh: [2][evaluation_node_count_max]u32 = undefined;

    try std.testing.expect(count <= evaluation_node_count_max);

    for (0..count) |node| {
        var closed: EvaluationOrder = .init(tree, shifts);

        fresh[0][node] = closed.order_of(@intCast(node));

        var open: EvaluationOrder = .init(tree, shifts);

        open.call_enter(call);

        fresh[1][node] = open.order_of(@intCast(node));
    }

    try std.testing.expect(!std.mem.eql(u32, fresh[0][0..count], fresh[1][0..count]));

    var order: EvaluationOrder = .init(tree, shifts);

    for (0..3) |round| {
        const is_open = round == 1;

        if (is_open) order.call_enter(call);

        for (0..count) |offset| {
            const node: u32 = @intCast(if (round == 2) offset else count - 1 - offset);

            try std.testing.expectEqual(
                fresh[@intFromBool(is_open)][node],
                order.order_of(node),
            );
        }

        if (is_open) order.call_leave(call);
    }
}

test "a rise stops where a climb past open parents stops" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    for ([_][]const u8{ evaluation_source, rise_source }) |source| {
        try fixture.build(source);

        const tree = &fixture.tree;
        var call_count: u32 = 0;

        for (0..tree.count()) |index| {
            const node: u32 = @intCast(index);
            var call: u32 = none;
            var top = node;

            for (0..tree.count()) |_| {
                const parent = tree.parent_of(top) orelse break;
                if (tree.kind_at(parent).is_boundary()) break;
                if (tree.kind_at(parent) == .call) call = parent;

                top = parent;
            }

            const rise = tree.rise_of(node);

            try std.testing.expectEqual(top, rise.top);
            try std.testing.expectEqual(call, rise.call);

            if (call != none) call_count += 1;
        }

        try std.testing.expect(call_count > 0);
    }
}

test "a remembered statement part equals the one a fresh builder finds" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(rise_source);

    const input: SemanticInput = .{
        .builtins = &builtins_fixture,
        .raw = fixture.raw.const_slice(),
        .source = rise_source,
        .tokens = fixture.tokens.slice(),
        .tree = &fixture.tree,
        .version = .py310,
    };

    const count = fixture.tree.count();
    var fresh: [evaluation_node_count_max]u32 = undefined;

    try std.testing.expect(count <= evaluation_node_count_max);

    for (0..count) |node| {
        var builder: Builder = .init(&fixture.semantic, &input, fixture.scratch);

        fresh[node] = builder.statement_part_of(@intCast(node));
    }

    var builder: Builder = .init(&fixture.semantic, &input, fixture.scratch);

    for (0..count) |node| {
        try std.testing.expectEqual(fresh[node], builder.statement_part_of(@intCast(node)));
    }

    for (0..count) |offset| {
        const node: u32 = @intCast(count - 1 - offset);

        try std.testing.expectEqual(fresh[node], builder.statement_part_of(node));
    }
}

test "a walrus inside a comprehension binds in the containing scope" {
    try fixture_expect(walrus_source, &.{
        .bindings = &walrus_bindings,
        .resolutions = &walrus_resolutions,
    });
}

test "an except name binds the handler variable" {
    try fixture_expect(
        "try:\n    pass\nexcept ValueError as error:\n    print(error)\n",
        &.{
            .bindings = &.{ "ExceptVariable error scope 0", "Deletion error scope 0" },
            .resolutions = &.{
                "ValueError Builtin scope 0",
                "print Builtin scope 0",
                "error Bound(0) scope 0",
            },
        },
    );
}

test "every python specifier slices back to the text the source wrote" {
    var fixture: Fixture = undefined;
    var compared: u32 = 0;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(facts_source);

    for (fixture.semantic.fact_slice()) |fact| {
        if (span_empty(fact.specifier)) continue;

        const held = fixture.text_of(fact.specifier);

        try std.testing.expectEqualStrings(fact.specifier.text(fixture.source), held);
        try std.testing.expect(held.len > 0);

        compared += 1;
    }

    try std.testing.expect(compared > 5);
}

test "a future import reads as its own kind" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("from __future__ import annotations\n");
    try fixture.bindings_expect(&.{"FutureImport annotations scope 0"});
}

test "a binding in an if body and one after it sit on different branches" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("if value:\n    left = 1\nright = 2\n");

    const bindings = fixture.semantic.binding_slice();

    try std.testing.expectEqual(2, bindings.len);
    try std.testing.expect(bindings[0].extension.branch != bindings[1].extension.branch);

    try std.testing.expect(!same_branch(&fixture.semantic, .{
        .left = bindings[0].extension.branch,
        .right = bindings[1].extension.branch,
    }));

    try std.testing.expect(branch_within(&fixture.semantic, .{
        .ancestor = 0,
        .branch = bindings[0].extension.branch,
    }));
}

test "a loop body opens no branch of its own" {
    var fixture: Fixture = undefined;
    var branches: [2]u32 = undefined;
    var found: u32 = 0;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("for item in value:\n    left = 1\nright = 2\n");

    for (fixture.semantic.binding_slice()) |held| {
        if (held.kind == .loop_variable) continue;

        branches[found] = held.extension.branch;
        found += 1;
    }

    try std.testing.expectEqual(2, found);
    try std.testing.expectEqualSlices(u32, &.{ 0, 0 }, &branches);
}

test "the else of a try shares the arm its body stands on" {
    var fixture: Fixture = undefined;
    const source = "try:\n    left = 1\nexcept Exception:\n    pass\nelse:\n    right = 2\n";

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);

    const bindings = fixture.semantic.binding_slice();

    try std.testing.expectEqual(2, bindings.len);

    try std.testing.expect(same_branch(&fixture.semantic, .{
        .left = bindings[0].extension.branch,
        .right = bindings[1].extension.branch,
    }));
}

test "an elif body is its own branch" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("if value:\n    held = 1\nelif other:\n    held = 2\n");

    const bindings = fixture.semantic.binding_slice();

    try std.testing.expectEqual(2, bindings.len);

    try std.testing.expect(!same_branch(&fixture.semantic, .{
        .left = bindings[0].extension.branch,
        .right = bindings[1].extension.branch,
    }));
}

test "two bindings in one block share a branch" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("if value:\n    left = 1\n    right = 2\n");

    const bindings = fixture.semantic.binding_slice();

    try std.testing.expectEqual(2, bindings.len);
    try std.testing.expectEqual(bindings[0].extension.branch, bindings[1].extension.branch);

    try std.testing.expect(same_branch(&fixture.semantic, .{
        .left = bindings[0].extension.branch,
        .right = bindings[1].extension.branch,
    }));
}

test "a branch within its own ancestor reads true" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("if value:\n    if other:\n        held = 1\nlast = 2\n");

    const bindings = fixture.semantic.binding_slice();

    try std.testing.expectEqual(2, bindings.len);

    const inner = bindings[0].extension.branch;

    try std.testing.expect(branch_within(&fixture.semantic, .{ .ancestor = 0, .branch = inner }));
    try std.testing.expect(branch_within(&fixture.semantic, .{
        .ancestor = inner,
        .branch = inner,
    }));
    try std.testing.expect(!branch_within(&fixture.semantic, .{ .ancestor = inner, .branch = 0 }));
    try std.testing.expectEqual(0, bindings[1].extension.branch);
}

test "an import as itself is an alias" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("import os as os\nfrom held import name as name\nimport io as f\n");

    const bindings = fixture.semantic.binding_slice();

    try std.testing.expectEqual(3, bindings.len);
    try std.testing.expect(bindings[0].extension.flags.alias);
    try std.testing.expect(bindings[1].extension.flags.alias);
    try std.testing.expect(!bindings[2].extension.flags.alias);
}

test "a dotted import renamed to its last segment is not an alias" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("import os.path as path\n");

    const bindings = fixture.semantic.binding_slice();

    try std.testing.expectEqual(1, bindings.len);
    try std.testing.expect(!bindings[0].extension.flags.alias);
}

test "a tuple target is unpacked" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("left, right = 1, 2\nheld = 3\n");

    const bindings = fixture.semantic.binding_slice();

    try std.testing.expectEqual(3, bindings.len);
    try std.testing.expect(bindings[0].extension.flags.unpacked);
    try std.testing.expect(bindings[1].extension.flags.unpacked);
    try std.testing.expect(!bindings[2].extension.flags.unpacked);
}

test "an overload decorator flags the definition" {
    var fixture: Fixture = undefined;
    var decorated: [2]bool = undefined;
    var found: u32 = 0;

    const source = "from typing import overload\n\n\n" ++
        "@overload\ndef read(value): ...\n" ++
        "def read(value): ...\n";

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);

    for (fixture.semantic.binding_slice()) |held| {
        if (held.kind != .function_definition) continue;

        decorated[found] = held.extension.flags.overload;
        found += 1;
    }

    try std.testing.expectEqual(2, found);
    try std.testing.expectEqualSlices(bool, &.{ true, false }, &decorated);
}

test "a deletion flags the binding it removes" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("held = 1\ndel held\n");

    const bindings = fixture.semantic.binding_slice();

    try std.testing.expectEqual(2, bindings.len);
    try std.testing.expect(bindings[0].extension.flags.deleted);
    try std.testing.expect(!bindings[0].extension.flags.shadowed);
}

test "a redefinition flags the binding it shadows" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("held = 1\nheld = 2\n");

    const bindings = fixture.semantic.binding_slice();

    try std.testing.expectEqual(2, bindings.len);
    try std.testing.expect(bindings[0].extension.flags.shadowed);
    try std.testing.expect(!bindings[1].extension.flags.shadowed);
}

test "a name in dunder all is an explicit export" {
    var fixture: Fixture = undefined;
    var exported: [2]bool = undefined;
    var found: u32 = 0;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("__all__ = [\"read\"]\n\n\ndef read(): ...\ndef write(): ...\n");

    for (fixture.semantic.binding_slice()) |held| {
        if (held.kind != .function_definition) continue;

        exported[found] = held.extension.flags.export_explicit;
        found += 1;
    }

    try std.testing.expectEqual(2, found);
    try std.testing.expectEqualSlices(bool, &.{ true, false }, &exported);
}

test "a type checking block flags its bindings and references" {
    var fixture: Fixture = undefined;
    var guarded: u32 = 0;

    const source = "from typing import TYPE_CHECKING\n\n" ++
        "if TYPE_CHECKING:\n    import os\n\n    held = os\n";

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);

    for (fixture.semantic.binding_slice()) |held| {
        if (held.extension.flags.type_checking) guarded += 1;
    }

    try std.testing.expectEqual(2, guarded);

    const read = fixture.reference_named("os").?;

    try std.testing.expect(read.extension.flags.type_checking);
    try std.testing.expect(read.extension.flags.typing_only);
}

test "a future annotations import makes annotations typing only" {
    var fixture: Fixture = undefined;

    const source = "from __future__ import annotations\n\nimport os\n\n\n" ++
        "def read(value: os): ...\n";

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);

    const annotated = fixture.reference_named("os").?;

    try std.testing.expect(annotated.extension.flags.annotation);
    try std.testing.expect(annotated.extension.flags.typing_only);
    try std.testing.expect(!annotated.extension.flags.type_checking);
}

test "a future annotations import under an alias still defers annotations" {
    var fixture: Fixture = undefined;

    const source = "from __future__ import annotations as _annotations\n\n\n" ++
        "class Table:\n" ++
        "    def sorted(self) -> Table: ...\n";

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);

    const annotated = fixture.reference_named("Table").?;

    try std.testing.expect(annotated.extension.flags.annotation);
    try std.testing.expect(annotated.extension.flags.deferred);
    try std.testing.expect(annotated.extension.flags.typing_only);
}

test "a reference counts toward its binding" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("held = 1\nprint(held)\nprint(held)\n");

    try std.testing.expectEqual(2, fixture.semantic.binding_slice()[0].reference_count);
    try std.testing.expect(is_used(&fixture.semantic, 0));
    try std.testing.expect(chain_used(&fixture.semantic, fixture.source, 0));
}

test "the branch stack overflow reads too deep" {
    const gpa = std.testing.allocator;
    const links = branch_depth_max;
    const buffer = try gpa.alloc(u8, 1 << 18);
    defer gpa.free(buffer);

    const source = elif_chain(buffer, links);
    var fixture: Fixture = undefined;

    try fixture.init_with(gpa, .{
        .event_count_max = 1 << 20,
        .limits = .{
            .binding_count_max = 1 << 15,
            .fact_count_max = 1 << 8,
            .reference_count_max = 1 << 15,
            .scope_count_max = 1 << 10,
        },
        .token_count_max = 1 << 18,
    });

    defer fixture.deinit();

    try std.testing.expect(links * 2 > branch_depth_max);

    const outcome = try fixture.outcome_of(source);

    try std.testing.expectEqual(.too_deep, outcome);
}

test "an elif chain inside the branch bound builds" {
    const gpa = std.testing.allocator;
    const links = @divFloor(branch_depth_max, 4);
    const buffer = try gpa.alloc(u8, 1 << 17);
    defer gpa.free(buffer);

    const source = elif_chain(buffer, links);
    var fixture: Fixture = undefined;

    try fixture.init_with(gpa, .{
        .event_count_max = 1 << 19,
        .limits = .{
            .binding_count_max = 1 << 14,
            .fact_count_max = 1 << 8,
            .reference_count_max = 1 << 14,
            .scope_count_max = 1 << 10,
        },
        .token_count_max = 1 << 17,
    });

    defer fixture.deinit();

    try std.testing.expect(links * 2 + 1 < branch_depth_max);

    const outcome = try fixture.outcome_of(source);

    try std.testing.expectEqual(.complete, outcome);
}

test "a string in a typing cast reads the import it names" {
    var fixture: Fixture = undefined;

    const source = "from typing import cast\n" ++
        "from decimal import Decimal\n\n" ++
        "print(cast(\"Decimal\", value))\n";

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);
    try std.testing.expectEqual(1, fixture.binding_named("Decimal").?.reference_count);
}

test "a string in a dotted cast reads the import it names" {
    var fixture: Fixture = undefined;

    const source = "import typing\n" ++
        "from decimal import Decimal\n\n" ++
        "print(typing.cast(\"Decimal\", value))\n";

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);
    try std.testing.expectEqual(1, fixture.binding_named("Decimal").?.reference_count);
}

test "a string in a type alias value reads the import it names" {
    var fixture: Fixture = undefined;

    const source = "from typing import Any, Callable, TypeAlias\n" ++
        "from decimal import Decimal\n\n" ++
        "Hook: TypeAlias = Callable[[\"Decimal\"], Any]\n";

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);
    try std.testing.expectEqual(1, fixture.binding_named("Decimal").?.reference_count);
}

test "a cast that names something else leaves its string alone" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("from decimal import cast\n\nprint(cast(\"Decimal\", value))\n");
    try std.testing.expect(fixture.reference_named("Decimal") == null);
}

test "a string annotation reads a name bound after it" {
    var fixture: Fixture = undefined;
    const source = "def read(held: \"Decimal\"): ...\n\n\nfrom decimal import Decimal\n";

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);
    try std.testing.expectEqual(1, fixture.binding_named("Decimal").?.reference_count);
}

test "a plain annotation reads no name bound after it" {
    var fixture: Fixture = undefined;
    const source = "def read(held: Decimal): ...\n\n\nfrom decimal import Decimal\n";

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);
    try std.testing.expectEqual(0, fixture.binding_named("Decimal").?.reference_count);
}

test "a qualified name reads an import through its attribute chain" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(qualified_source);

    const held = fixture.read_last("os.path.join");
    const outcome = qualified_name_of(&fixture.semantic, fixture.source, held, &fixture.out);

    try std.testing.expectEqual(Qualified.resolved, outcome);
    try fixture.segments_expect(&.{ "os", "path", "join" });
}

test "a qualified name reads through an import alias" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(qualified_source);

    const held = fixture.read_last("np.array");
    const outcome = qualified_name_of(&fixture.semantic, fixture.source, held, &fixture.out);

    try std.testing.expectEqual(Qualified.resolved, outcome);
    try fixture.segments_expect(&.{ "numpy", "array" });
}

test "a qualified name reads a from import as its module and its remote name" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(qualified_source);

    const held = fixture.read_last("OD.fromkeys");
    const outcome = qualified_name_of(&fixture.semantic, fixture.source, held, &fixture.out);

    try std.testing.expectEqual(Qualified.resolved, outcome);
    try fixture.segments_expect(&.{ "collections", "OrderedDict", "fromkeys" });
}

test "a relative import reads its level and keeps its segments" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(qualified_source);

    const held = fixture.read_last("sibling.value");
    const outcome = qualified_name_of(&fixture.semantic, fixture.source, held, &fixture.out);

    try std.testing.expectEqual(Qualified{ .relative = 1 }, outcome);
    try fixture.segments_expect(&.{ "sibling", "value" });

    const deeper = fixture.read_last("thing.value");
    const nested = qualified_name_of(&fixture.semantic, fixture.source, deeper, &fixture.out);

    try std.testing.expectEqual(Qualified{ .relative = 2 }, nested);
    try fixture.segments_expect(&.{ "pkg", "thing", "value" });
}

test "a local definition and a builtin read apart from an import" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(qualified_source);

    const held = fixture.read_last("local.__doc__");
    const outcome = qualified_name_of(&fixture.semantic, fixture.source, held, &fixture.out);

    try std.testing.expect(outcome == .local);
    try fixture.segments_expect(&.{ "local", "__doc__" });

    const builtin = fixture.read_last("len.__doc__");
    const read = qualified_name_of(&fixture.semantic, fixture.source, builtin, &fixture.out);

    try std.testing.expectEqual(Qualified.builtin, read);
    try fixture.segments_expect(&.{ "len", "__doc__" });
}

test "a match reads a module member and accepts the forward port" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("from typing import TYPE_CHECKING\n\nprint(TYPE_CHECKING)\n");

    const held = fixture.read_last("TYPE_CHECKING");
    const semantic = &fixture.semantic;
    const out = &fixture.out;
    const typing_match = matches(
        semantic,
        &.{
            .member = "TYPE_CHECKING",
            .module = "typing",
            .source = fixture.source,
            .view = held,
        },
        out,
    );

    try std.testing.expect(typing_match);

    const os_match = matches(
        semantic,
        &.{
            .member = "TYPE_CHECKING",
            .module = "os",
            .source = fixture.source,
            .view = held,
        },
        out,
    );

    try std.testing.expect(!os_match);

    try fixture.build("from typing_extensions import Self\n\nprint(Self)\n");

    const read = fixture.read_last("Self");

    const self_match = matches(
        semantic,
        &.{
            .member = "Self",
            .module = "typing",
            .source = fixture.source,
            .view = read,
        },
        out,
    );

    try std.testing.expect(self_match);
}

test "a python binding kind maps onto the shared class" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("import os.path\nprint([held for held in os.path])\ndel os\n");

    const semantic = &fixture.semantic;
    const imported = semantic.at(0);
    var deleted: ?u32 = null;

    for (semantic.reference_slice(), 0..) |held, index| {
        if (held.context == .delete) deleted = @intCast(index);
    }

    try std.testing.expectEqual(.submodule_import, imported.kind);
    try std.testing.expectEqual(BindingClass.import, semantic.row(0).class);
    try std.testing.expectEqual(imported.node, semantic.row(0).node);
    try std.testing.expectEqual(BindingClass.other, Rules.class_of(.deletion));

    const scope = semantic.scope_count() - 1;

    try std.testing.expectEqual(.comprehension, semantic.scope_at(scope).kind);
    try std.testing.expectEqual(ScopeClass.block, semantic.scope_row(scope).class);
    try std.testing.expectEqual(0, semantic.scope_row(scope).parent.?);
    try std.testing.expectEqual(null, semantic.scope_row(0).parent);
    try std.testing.expect(semantic.reference_row(deleted.?).is_store);
    try std.testing.expect(semantic.reference_row(deleted.?).resolution == .bound);
}

test "a lambda in a default reads beside the function and not inside it" {
    try fixture_expect(
        "value = 1\n\n\ndef run(read=lambda: value):\n    value = 2\n    return read\n",
        &.{
            .bindings = &.{
                "Assignment value scope 0",
                "FunctionDefinition run scope 0",
                "Parameter read scope 1",
                "Assignment value scope 1",
            },
            .resolutions = &.{
                "value Bound(0) scope 2",
                "read Bound(2) scope 1",
            },
        },
    );
}

test "a lambda default reads the scope around the lambda" {
    try fixture_expect(
        "value = 1\nread = lambda value=value: value\nother = lambda *, value=value: value\n",
        &.{
            .bindings = &.{
                "Assignment value scope 0",
                "Assignment read scope 0",
                "Parameter value scope 1",
                "Assignment other scope 0",
                "Parameter value scope 2",
            },
            .resolutions = &.{
                "value Bound(0) scope 0",
                "value Bound(2) scope 1",
                "value Bound(0) scope 0",
                "value Bound(4) scope 2",
            },
        },
    );
}

test "a generic function default reads past its type parameters" {
    try fixture_expect(
        "T = int\n\n\ndef read[T](value=T, *, other=T, third=lambda: T) -> T:\n    pass\n",
        &.{
            .bindings = &.{
                "Assignment T scope 0",
                "FunctionDefinition read scope 0",
                "TypeParameter T scope 1",
                "Parameter value scope 2",
                "Parameter other scope 2",
                "Parameter third scope 2",
            },
            .resolutions = &.{
                "int Builtin scope 0",
                "T Bound(0) scope 0",
                "T Bound(0) scope 0",
                "T Bound(0) scope 3",
                "T Bound(2) scope 1",
            },
        },
    );
}

test "a global in an enclosing function hides the outer binding from nested scopes" {
    try fixture_expect(
        "x = 0\n\n\ndef f():\n    x = 1\n\n    def g():\n        global x\n\n" ++
            "        def h():\n            return x\n\n        return lambda: [x for _ in x]\n\n" ++
            "    class C:\n        global x\n\n        def m(self):\n            return x\n",
        &.{
            .bindings = &.{
                "Assignment x scope 0",
                "FunctionDefinition f scope 0",
                "Assignment x scope 1",
                "FunctionDefinition g scope 1",
                "Global x scope 2",
                "FunctionDefinition h scope 2",
                "ComprehensionVariable _ scope 5",
                "ClassDefinition C scope 1",
                "Global x scope 6",
                "FunctionDefinition m scope 6",
                "Parameter self scope 7",
            },
            .resolutions = &.{
                "x Bound(0) scope 3",
                "x Bound(0) scope 5",
                "x Bound(0) scope 4",
                "x Bound(2) scope 7",
            },
        },
    );
}

test "a class cell reads inside every function nested in a class" {
    try fixture_expect(
        "class C:\n    def f(self):\n        def g():\n            return __class__\n\n" ++
            "        return [__class__ for _ in range(1)], __class__\n\n" ++
            "    h = lambda self: __class__\n",
        &.{
            .bindings = &.{
                "ClassDefinition C scope 0",
                "FunctionDefinition f scope 1",
                "Parameter self scope 2",
                "FunctionDefinition g scope 2",
                "ComprehensionVariable _ scope 4",
                "Assignment h scope 1",
                "Parameter self scope 5",
            },
            .resolutions = &.{
                "__class__ Builtin scope 3",
                "__class__ Builtin scope 4",
                "range Builtin scope 2",
                "__class__ Builtin scope 2",
                "__class__ Builtin scope 5",
            },
        },
    );
}

test "a class body reads the names the class namespace starts with" {
    try fixture_expect_at(
        "__class__ = 0\n\n\nclass A:\n    __class__ = 1\n" ++
            "    a = __qualname__, __module__, __firstlineno__\n    b = __class__\n" ++
            "    c = [__qualname__ for _ in range(1)]\n\n    def m(self):\n" ++
            "        return __class__\n\n\ndef f():\n    return __class__\n",
        .py313,
        &.{
            .bindings = &.{
                "Assignment __class__ scope 0",
                "ClassDefinition A scope 0",
                "Assignment __class__ scope 1",
                "Assignment a scope 1",
                "Assignment b scope 1",
                "Assignment c scope 1",
                "ComprehensionVariable _ scope 2",
                "FunctionDefinition m scope 1",
                "Parameter self scope 3",
                "FunctionDefinition f scope 0",
            },
            .resolutions = &.{
                "__qualname__ Builtin scope 1",
                "__module__ Builtin scope 1",
                "__firstlineno__ Builtin scope 1",
                "__class__ Bound(2) scope 1",
                "__qualname__ Unresolved scope 2",
                "range Builtin scope 1",
                "__class__ Builtin scope 3",
                "__class__ Bound(0) scope 4",
            },
        },
    );

    try fixture_expect_at(
        "class A:\n    a = __module__, __firstlineno__\n",
        .py312,
        &.{
            .bindings = &.{ "ClassDefinition A scope 0", "Assignment a scope 1" },
            .resolutions = &.{ "__module__ Builtin scope 1", "__firstlineno__ Unresolved scope 1" },
        },
    );

    try fixture_expect(
        "class A[T]:\n    x = __type_params__\n\n\nclass B:\n    x = __type_params__\n",
        &.{
            .bindings = &.{
                "ClassDefinition A scope 0",
                "TypeParameter T scope 1",
                "Assignment x scope 2",
                "ClassDefinition B scope 0",
                "Assignment x scope 3",
            },
            .resolutions = &.{
                "__type_params__ Builtin scope 2",
                "__type_params__ Unresolved scope 3",
            },
        },
    );
}

test "an annotation on python 314 reads a name bound after it" {
    const Case = struct {
        bindings: []const []const u8,
        source: []const u8,
        wanted: []const u8,
    };

    const cases = [_]Case{
        .{
            .bindings = &.{ "FunctionDefinition f scope 0", "ClassDefinition X scope 0" },
            .source = "def f() -> X:\n    pass\n\n\nclass X:\n    pass\n",
            .wanted = "X Bound(1) scope 0",
        },
        .{
            .bindings = &.{
                "FunctionDefinition f scope 0",
                "Parameter a scope 1",
                "ClassDefinition X scope 0",
            },
            .source = "def f(a: X):\n    pass\n\n\nclass X:\n    pass\n",
            .wanted = "X Bound(2) scope 0",
        },
        .{
            .bindings = &.{
                "ClassDefinition A scope 0",
                "FunctionDefinition m scope 1",
                "Parameter self scope 2",
            },
            .source = "class A:\n    def m(self) -> A:\n        pass\n",
            .wanted = "A Bound(0) scope 1",
        },
        .{
            .bindings = &.{ "Annotation x scope 0", "ClassDefinition Later scope 0" },
            .source = "x: Later\n\n\nclass Later:\n    pass\n",
            .wanted = "Later Bound(1) scope 0",
        },
        .{
            .bindings = &.{
                "ClassDefinition A scope 0",
                "Annotation y scope 1",
                "ClassDefinition B scope 0",
            },
            .source = "class A:\n    y: B\n\n\nclass B:\n    pass\n",
            .wanted = "B Bound(2) scope 1",
        },
    };

    var buffer: [row_bytes_max]u8 = undefined;

    for (cases) |case| {
        try fixture_expect_at(case.source, .py314, &.{
            .bindings = case.bindings,
            .resolutions = &.{case.wanted},
        });

        const space = std.mem.findScalar(u8, case.wanted, ' ').?;
        const scope = std.mem.findScalarLast(u8, case.wanted, ' ').?;

        const eager = try std.mem.print(&buffer, "{s} Unresolved scope{s}", .{
            case.wanted[0..space],
            case.wanted[scope..],
        });

        try fixture_expect_at(case.source, .py313, &.{
            .bindings = case.bindings,
            .resolutions = &.{eager},
        });
    }
}

test "a read before a later binding in its function reads the local binding" {
    try fixture_expect(
        "x = 1\n\n\ndef f():\n    print(x)\n    x = 2\n",
        &.{
            .bindings = &.{
                "Assignment x scope 0",
                "FunctionDefinition f scope 0",
                "Assignment x scope 1",
            },
            .resolutions = &.{ "print Builtin scope 1", "x Bound(2) scope 1" },
        },
    );

    try fixture_expect(
        "def f():\n    for i in range(2):\n        if i:\n            print(y)\n\n        y = 1\n",
        &.{
            .bindings = &.{
                "FunctionDefinition f scope 0",
                "LoopVariable i scope 1",
                "Assignment y scope 1",
            },
            .resolutions = &.{
                "range Builtin scope 1",
                "i Bound(1) scope 1",
                "print Builtin scope 1",
                "y Bound(2) scope 1",
            },
        },
    );

    try fixture_expect(
        "def f():\n    for i in range(2):\n        if i:\n            del y\n\n        y = 1\n",
        &.{
            .bindings = &.{
                "FunctionDefinition f scope 0",
                "LoopVariable i scope 1",
                "Assignment y scope 1",
            },
            .resolutions = &.{
                "range Builtin scope 1",
                "i Bound(1) scope 1",
                "y Bound(2) scope 1",
            },
        },
    );

    try fixture_expect(
        "x = 1\n\n\ndef f():\n    x += 1\n",
        &.{
            .bindings = &.{
                "Assignment x scope 0",
                "FunctionDefinition f scope 0",
                "Augmented x scope 1",
            },
            .resolutions = &.{"x Bound(2) scope 1"},
        },
    );

    try fixture_expect(
        "def f():\n    while n:\n        n = 0\n",
        &.{
            .bindings = &.{ "FunctionDefinition f scope 0", "Assignment n scope 1" },
            .resolutions = &.{"n Bound(1) scope 1"},
        },
    );

    try fixture_expect(
        "x = 1\n\n\ndef f():\n    [x for _ in range(1)]\n    x = 2\n",
        &.{
            .bindings = &.{
                "Assignment x scope 0",
                "FunctionDefinition f scope 0",
                "ComprehensionVariable _ scope 2",
                "Assignment x scope 1",
            },
            .resolutions = &.{ "x Bound(3) scope 2", "range Builtin scope 1" },
        },
    );

    try fixture_expect(
        "x = 1\n[x for y in [1] if x for x in [2]]\n",
        &.{
            .bindings = &.{
                "Assignment x scope 0",
                "ComprehensionVariable y scope 1",
                "ComprehensionVariable x scope 1",
            },
            .resolutions = &.{ "x Bound(2) scope 1", "x Bound(2) scope 1" },
        },
    );
}

test "a name a function only annotates or deletes reads as unresolved" {
    try fixture_expect(
        "x = 1\n\n\ndef f():\n    x: int\n    return x\n",
        &.{
            .bindings = &.{
                "Assignment x scope 0",
                "FunctionDefinition f scope 0",
                "Annotation x scope 1",
            },
            .resolutions = &.{ "int Builtin scope 1", "x Unresolved scope 1" },
        },
    );

    try fixture_expect(
        "x = 1\n\n\ndef f():\n    print(x)\n    del x\n",
        &.{
            .bindings = &.{
                "Assignment x scope 0",
                "FunctionDefinition f scope 0",
                "Deletion x scope 1",
            },
            .resolutions = &.{
                "print Builtin scope 1",
                "x Unresolved scope 1",
                "x Unresolved scope 1",
            },
        },
    );

    try fixture_expect(
        "x = 0\n\n\ndef f():\n    x: int\n\n    def g():\n        return x\n",
        &.{
            .bindings = &.{
                "Assignment x scope 0",
                "FunctionDefinition f scope 0",
                "Annotation x scope 1",
                "FunctionDefinition g scope 1",
            },
            .resolutions = &.{ "int Builtin scope 1", "x Unresolved scope 2" },
        },
    );
}

test "a class body read of a name the class binds skips the enclosing functions" {
    const later = "def f():\n    x = 1\n\n    class A:\n        y = x\n        x = 2\n";
    const annotated = "def f():\n    x = 1\n\n    class A:\n        x: int\n        y = x\n";

    try fixture_expect(later, &.{
        .bindings = &.{
            "FunctionDefinition f scope 0",
            "Assignment x scope 1",
            "ClassDefinition A scope 1",
            "Assignment y scope 2",
            "Assignment x scope 2",
        },
        .resolutions = &.{"x Unresolved scope 2"},
    });

    try fixture_expect("x = 0\n\n\n" ++ later, &.{
        .bindings = &.{
            "Assignment x scope 0",
            "FunctionDefinition f scope 0",
            "Assignment x scope 1",
            "ClassDefinition A scope 1",
            "Assignment y scope 2",
            "Assignment x scope 2",
        },
        .resolutions = &.{"x Bound(0) scope 2"},
    });

    try fixture_expect(annotated, &.{
        .bindings = &.{
            "FunctionDefinition f scope 0",
            "Assignment x scope 1",
            "ClassDefinition A scope 1",
            "Annotation x scope 2",
            "Assignment y scope 2",
        },
        .resolutions = &.{ "int Builtin scope 2", "x Unresolved scope 2" },
    });

    try fixture_expect("x = 0\n\n\n" ++ annotated, &.{
        .bindings = &.{
            "Assignment x scope 0",
            "FunctionDefinition f scope 0",
            "Assignment x scope 1",
            "ClassDefinition A scope 1",
            "Annotation x scope 2",
            "Assignment y scope 2",
        },
        .resolutions = &.{ "int Builtin scope 2", "x Bound(0) scope 2" },
    });
}

test "a generic class body or header read of a name the class binds skips the type scope" {
    const generic = "class A[T]:\n    x = T\n    T = 2\n";

    const method = "def f():\n    x = 1\n\n    class A:\n        def g[T](self, a: x):\n" ++
        "            pass\n\n        x = 2\n";

    const method_bindings = [_][]const u8{
        "FunctionDefinition f scope 0",
        "Assignment x scope 1",
        "ClassDefinition A scope 1",
        "FunctionDefinition g scope 2",
        "TypeParameter T scope 3",
        "Parameter self scope 4",
        "Parameter a scope 4",
        "Assignment x scope 2",
    };

    try fixture_expect_at(generic, .py312, &.{
        .bindings = &.{
            "ClassDefinition A scope 0",
            "TypeParameter T scope 1",
            "Assignment x scope 2",
            "Assignment T scope 2",
        },
        .resolutions = &.{"T Unresolved scope 2"},
    });

    try fixture_expect_at("T = 0\n\n\n" ++ generic, .py312, &.{
        .bindings = &.{
            "Assignment T scope 0",
            "ClassDefinition A scope 0",
            "TypeParameter T scope 1",
            "Assignment x scope 2",
            "Assignment T scope 2",
        },
        .resolutions = &.{"T Bound(0) scope 2"},
    });

    try fixture_expect_at(method, .py313, &.{
        .bindings = &method_bindings,
        .resolutions = &.{"x Unresolved scope 3"},
    });

    try fixture_expect_at(method, .py314, &.{
        .bindings = &method_bindings,
        .resolutions = &.{"x Bound(7) scope 3"},
    });
}

test "a read before every binding it reaches is in the dead zone unless a loop returns to it" {
    try dead_zones_expect("x = 1\n\n\ndef f():\n    print(x)\n    x = 2\n", &.{ false, true });
    try dead_zones_expect("def f():\n    for _ in y:\n        y = 1\n", &.{true});
    try dead_zones_expect("def f():\n    while n:\n        n = 0\n", &.{false});

    try dead_zones_expect(
        "def f():\n    for i in range(2):\n        if i:\n            print(y)\n\n        y = 1\n",
        &.{ false, false, false, false },
    );

    try dead_zones_expect(
        "def f():\n    for _ in range(2):\n        print(y)\n    else:\n        y = 1\n",
        &.{ false, false, true },
    );

    try dead_zones_expect(
        "for _ in range(2):\n\n    def f():\n        print(x)\n        x = 1\n",
        &.{ false, false, true },
    );

    try dead_zones_expect(
        "def f():\n    for i in range(2):\n        if i:\n" ++
            "            print([y for _ in range(1)])\n\n        y = 1\n",
        &.{ false, false, false, false, false },
    );

    try dead_zones_expect(
        "print([x for y in [0, 1, 2] if not y or x for x in [2]])\n",
        &.{ false, false, false, false },
    );
}

test "a private name inside a class reads the name mangled with the innermost class" {
    const method = [_][]const u8{
        "ClassDefinition A scope 0",
        "FunctionDefinition f scope 1",
        "Parameter self scope 2",
    };

    try fixture_expect(
        "__x = 1\n\n\nclass A:\n    def f(self):\n        return __x\n",
        &.{
            .bindings = &(.{"Assignment __x scope 0"} ++ method),
            .resolutions = &.{"__x Unresolved scope 2"},
        },
    );

    try fixture_expect(
        "_A__x = 1\n\n\nclass A:\n    def f(self):\n        return __x\n",
        &.{
            .bindings = &(.{"Assignment _A__x scope 0"} ++ method),
            .resolutions = &.{"__x Bound(0) scope 2"},
        },
    );

    try fixture_expect(
        "__y__ = 1\n\n\nclass A:\n    def f(self):\n        return __y__\n",
        &.{
            .bindings = &(.{"Assignment __y__ scope 0"} ++ method),
            .resolutions = &.{"__y__ Bound(0) scope 2"},
        },
    );

    try fixture_expect(
        "_A__y = 1\n\n\nclass _A:\n    def f(self):\n        return __y\n",
        &.{
            .bindings = &.{
                "Assignment _A__y scope 0",
                "ClassDefinition _A scope 0",
                "FunctionDefinition f scope 1",
                "Parameter self scope 2",
            },
            .resolutions = &.{"__y Bound(0) scope 2"},
        },
    );

    try fixture_expect(
        "__y = 1\n\n\nclass __:\n    def f(self):\n        return __y\n",
        &.{
            .bindings = &.{
                "Assignment __y scope 0",
                "ClassDefinition __ scope 0",
                "FunctionDefinition f scope 1",
                "Parameter self scope 2",
            },
            .resolutions = &.{"__y Bound(0) scope 2"},
        },
    );

    try fixture_expect(
        "_B__x = 1\n_A__x = 2\n\n\nclass A:\n    class B:\n" ++
            "        def f(self):\n            return __x\n",
        &.{
            .bindings = &.{
                "Assignment _B__x scope 0",
                "Assignment _A__x scope 0",
                "ClassDefinition A scope 0",
                "ClassDefinition B scope 1",
                "FunctionDefinition f scope 2",
                "Parameter self scope 3",
            },
            .resolutions = &.{"__x Bound(0) scope 3"},
        },
    );

    try fixture_expect(
        "class A:\n    class __B:\n        pass\n\n    c = __B\n",
        &.{
            .bindings = &.{
                "ClassDefinition A scope 0",
                "ClassDefinition __B scope 1",
                "Assignment c scope 1",
            },
            .resolutions = &.{"__B Bound(1) scope 1"},
        },
    );
}

test "every mangled occurrence keeps one row at its offset and repeats share a spelling" {
    const source = "class A:\n    __y = 1\n    __y += __y\n\n" ++
        "    def read(self, x=__y):\n        return __y\n";
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);

    const extension = &fixture.semantic.extension;
    const spelled = extension.spelled.const_slice();
    const spellings = extension.spellings.const_slice();
    var position: u32 = 0;
    var count: u32 = 0;

    for (0..source.len) |_| {
        const found = std.mem.findPos(u8, source, position, "__y") orelse break;

        try std.testing.expect(count < spelled.len);
        try std.testing.expectEqual(found, spelled[count].offset);
        try std.testing.expectEqualStrings("_A__y", spelled[count].text.text(spellings));

        position = @intCast(found + 1);
        count += 1;
    }

    try std.testing.expectEqual(5, count);
    try std.testing.expectEqual(count, spelled.len);
    try std.testing.expectEqualStrings("_A__y", spellings);
}

test "a private name declared global in a class binds the mangled module name" {
    try fixture_expect(
        "class A:\n    global __x\n    __x = 1\n\n\nprint(__x)\n",
        &.{
            .bindings = &.{
                "ClassDefinition A scope 0",
                "Global __x scope 1",
                "Assignment __x scope 0",
            },
            .resolutions = &.{ "print Builtin scope 0", "__x Unresolved scope 0" },
        },
    );

    try fixture_expect(
        "class A:\n    global __x\n    __x = 1\n    y = _A__x\n",
        &.{
            .bindings = &.{
                "ClassDefinition A scope 0",
                "Global __x scope 1",
                "Assignment __x scope 0",
                "Assignment y scope 1",
            },
            .resolutions = &.{"_A__x Bound(2) scope 1"},
        },
    );

    try fixture_expect(
        "class Foo:\n    def f(self):\n        global __x1\n        __x1 = 0\n" ++
            "        [_Foo__x1 := 1 for a in [2]]\n        print(__x1)\n" ++
            "        [__x1 := 2 for a in [3]]\n        print(__x1)\n\n\nprint(_Foo__x1)\n",
        &.{
            .bindings = &.{
                "ClassDefinition Foo scope 0",
                "FunctionDefinition f scope 1",
                "Parameter self scope 2",
                "Global __x1 scope 2",
                "Assignment __x1 scope 0",
                "ComprehensionVariable a scope 3",
                "ComprehensionVariable a scope 4",
            },
            .resolutions = &.{
                "_Foo__x1 Bound(4) scope 2",
                "print Builtin scope 2",
                "__x1 Bound(4) scope 2",
                "__x1 Bound(4) scope 2",
                "print Builtin scope 2",
                "__x1 Bound(4) scope 2",
                "print Builtin scope 0",
                "_Foo__x1 Bound(4) scope 0",
            },
        },
    );
}

test "a generic class mangles its type parameters and nothing else in its header" {
    try fixture_expect_at(
        "class D:\n    __base = 1\n\n    class A[T](__base):\n        pass\n",
        .py312,
        &.{
            .bindings = &.{
                "ClassDefinition D scope 0",
                "Assignment __base scope 1",
                "ClassDefinition A scope 1",
                "TypeParameter T scope 2",
            },
            .resolutions = &.{"__base Unresolved scope 2"},
        },
    );

    try fixture_expect_at(
        "class A[__T]:\n    x: __T\n",
        .py312,
        &.{
            .bindings = &.{
                "ClassDefinition A scope 0",
                "TypeParameter __T scope 1",
                "Annotation x scope 2",
            },
            .resolutions = &.{"__T Bound(1) scope 2"},
        },
    );

    const nested =
        \\__B = int
        \\_D__B = str
        \\
        \\
        \\class D:
        \\    class A[T: __B = __B](list[__B]):
        \\        pass
        \\
        \\    def f[U: __B](self, x: __B) -> __B:
        \\        pass
        \\
        \\    type Alias[V: __B] = list[__B]
        \\
    ;

    try fixture_expect_at(nested, .py313, &.{
        .bindings = &.{
            "Assignment __B scope 0",
            "Assignment _D__B scope 0",
            "ClassDefinition D scope 0",
            "ClassDefinition A scope 1",
            "TypeParameter T scope 2",
            "FunctionDefinition f scope 1",
            "TypeParameter U scope 4",
            "Parameter self scope 5",
            "Parameter x scope 5",
            "TypeAlias Alias scope 1",
            "TypeParameter V scope 6",
        },
        .resolutions = &.{
            "int Builtin scope 0",
            "str Builtin scope 0",
            "__B Bound(0) scope 2",
            "__B Bound(0) scope 2",
            "list Builtin scope 2",
            "__B Bound(0) scope 2",
            "__B Bound(1) scope 4",
            "__B Bound(1) scope 4",
            "__B Bound(1) scope 4",
            "__B Bound(1) scope 7",
            "list Builtin scope 7",
            "__B Bound(1) scope 7",
        },
    });
}

test "a scope in a header or a first iterable opens in the enclosing scope" {
    var fixture: Fixture = undefined;

    const source =
        \\def run(read=lambda: 1):
        \\    return [cell for cell in (item for item in read)]
        \\
    ;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(source);

    const semantic = &fixture.semantic;

    try std.testing.expectEqual(5, semantic.scope_count());
    try std.testing.expectEqual(.lambda, semantic.scope_at(2).kind);
    try std.testing.expectEqual(0, semantic.scope_at(2).parent);
    try std.testing.expectEqual(.comprehension, semantic.scope_at(4).kind);
    try std.testing.expectEqual(1, semantic.scope_at(4).parent);
}

test "a walrus in a default binds beside the function" {
    try fixture_expect(
        "def run(held=(marker := object())):\n    return held is marker\n",
        &.{
            .bindings = &.{
                "FunctionDefinition run scope 0",
                "Parameter held scope 1",
                "Named marker scope 0",
            },
            .resolutions = &.{
                "object Builtin scope 0",
                "held Bound(1) scope 1",
                "marker Bound(2) scope 1",
            },
        },
    );
}

test "a reference reads back from the node that made it" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("held = 1\nprint(held)\n");

    const read = fixture.read_last("held");
    const index = reference_of(&fixture.semantic, read.index()).?;

    try std.testing.expectEqual(read.index(), fixture.semantic.reference_slice()[index].node);
    try std.testing.expectEqual(null, reference_of(&fixture.semantic, read.index() + 1_000));
}

test "a name in a string annotation reads the import it names" {
    var fixture: Fixture = undefined;
    var unused: u32 = 0;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(string_annotations_source);

    for (fixture.semantic.binding_slice()) |held| {
        if (!held.kind.imports()) continue;

        if (held.reference_count == 0) unused += 1;
    }

    try std.testing.expect(fixture.semantic.binding_slice().len > 4);
    try std.testing.expectEqual(0, unused);
}

test "a reference a string annotation made is typing only" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("import json\n\n\ndef read(held: \"json.JSONDecoder\"): ...\n");

    const held = fixture.reference_named("json").?;

    try std.testing.expect(held.extension.flags.annotation);
    try std.testing.expect(held.extension.flags.typing_only);
    try std.testing.expect(held.resolution == .bound);
}

test "a string annotation over several lines reads alike under every line ending" {
    var fixture: Fixture = undefined;

    const source = "import json\n\n\nheld: \"\"\"list[\n    json.JSONDecoder\n]\"\"\" = 1\n" ++
        "read: r\'\'\'dict[\n    str, json.JSONEncoder\n]\'\'\' = 2\n";

    var carriage: [source.len]u8 = undefined;
    var paired: [2 * source.len]u8 = undefined;
    const count = std.mem.replace(u8, source, "\n", "\r\n", &paired);

    _ = std.mem.replace(u8, source, "\n", "\r", &carriage);

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    for ([_][]const u8{ source, paired[0 .. source.len + count], &carriage }) |held| {
        try fixture.build(held);
        try std.testing.expectEqual(2, fixture.semantic.at(0).reference_count);

        const named = fixture.reference_named("json").?;

        try std.testing.expectEqual(0, named.extension.relocated_by);
        try std.testing.expectEqualStrings("json", named.name.text(held));
    }
}

test "a string annotation a re lex cannot place back is left opaque" {
    var fixture: Fixture = undefined;
    const head = "import json\n\n\n";

    const sources = [_][]const u8{
        head ++ "def read(held: \"json.\\nJSONDecoder\"): ...\n",
        head ++ "def read(held: b\"json\"): ...\n",
        head ++ "def read(held: \"js\" \"on\"): ...\n",
    };

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    for (sources) |source| {
        try fixture.build(source);
        try std.testing.expect(!is_used(&fixture.semantic, 0));
    }
}

test "a string inside a literal subscript is a value and not a type" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("import typing\n\n\ndef read(held: typing.Literal[\"adhoc\"]): ...\n");
    try std.testing.expect(fixture.reference_named("adhoc") == null);
}

test "a type parameter is read by the annotations of the definition that declares it" {
    var fixture: Fixture = undefined;
    var reads: u32 = 0;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("def read[T](value: T) -> T:\n    return value\n");

    for (fixture.semantic.reference_slice()) |held| {
        if (!std.mem.eql(u8, fixture.text_of(held.name), "T")) continue;

        try std.testing.expectEqual(Resolution{ .bound = 1 }, held.resolution);

        reads += 1;
    }

    try std.testing.expectEqual(2, reads);
    try std.testing.expectEqual(.type_parameter, fixture.semantic.binding_slice()[1].kind);
}

test "a class base reads the type parameter the class declares" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("class Holder[T](Base[T]):\n    pass\n");

    const read = fixture.reference_named("T").?;

    try std.testing.expectEqual(Resolution{ .bound = 1 }, read.resolution);
    try std.testing.expectEqual(.type_parameter, fixture.semantic.binding_slice()[1].kind);
}

test "a type alias leaves its parameter unbound in the scope that follows it" {
    var fixture: Fixture = undefined;
    var outside: [2]Resolution = undefined;
    var found: u32 = 0;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("type Alias[T] = list[T]\n\nprint(T)\n");

    for (fixture.semantic.reference_slice()) |held| {
        if (!std.mem.eql(u8, fixture.text_of(held.name), "T")) continue;

        outside[found] = held.resolution;
        found += 1;
    }

    try std.testing.expectEqual(2, found);
    try std.testing.expectEqual(Resolution{ .bound = 1 }, outside[0]);
    try std.testing.expectEqual(Resolution.unresolved, outside[1]);
}

test "a wildcard pattern binds no name and a load of the name reads past it" {
    var fixture: Fixture = undefined;
    var found: u32 = 0;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build(
        "def read(value):\n" ++
            "    match value:\n" ++
            "        case [*_]:\n" ++
            "            return _\n" ++
            "        case {\"key\": _, **rest}:\n" ++
            "            return _\n" ++
            "        case Point(_, axis=_):\n" ++
            "            return _\n" ++
            "        case _:\n" ++
            "            return _\n",
    );

    try fixture.bindings_expect(&.{
        "FunctionDefinition read scope 0",
        "Parameter value scope 1",
        "MatchCapture rest scope 1",
    });

    for (fixture.semantic.reference_slice()) |held| {
        if (!std.mem.eql(u8, fixture.text_of(held.name), "_")) continue;

        try std.testing.expectEqual(Resolution.unresolved, held.resolution);

        found += 1;
    }

    try std.testing.expectEqual(4, found);
}

test "a binding kind reports whether it binds" {
    try std.testing.expect(BindingKind.assignment.binds());
    try std.testing.expect(!BindingKind.annotation.binds());
    try std.testing.expect(!BindingKind.deletion.binds());
    try std.testing.expect(!BindingKind.global.binds());
    try std.testing.expect(!BindingKind.nonlocal.binds());
    try std.testing.expect(BindingKind.import.imports());
    try std.testing.expect(BindingKind.import_star.imports());
    try std.testing.expect(!BindingKind.assignment.imports());
}

test "a model runs on a frozen thread" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    var fixture: Fixture = undefined;
    const source = "import os\n\n\ndef run(value):\n    return os.path.join(value)\n";

    try fixture.init(static_allocator.allocator());

    static_allocator.transition_from_init_to_static();

    const outcome = fixture.outcome_of(source);
    const binding_count = fixture.semantic.count();

    static_allocator.transition_from_static_to_deinit();
    fixture.deinit();

    try std.testing.expectEqual(.complete, try outcome);
    try std.testing.expectEqual(3, binding_count);
}

test "a bound import keeps its alias, its level and its dotted segments" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    try fixture.build("import os.path\nfrom ..pkg import thing as other\n");
    try fixture.bind_tables();

    const imports = fixture.tables.imports.const_slice();
    const segments = fixture.tables.segments.const_slice();

    try std.testing.expectEqual(2, imports.len);
    try std.testing.expectEqualStrings("os", fixture.text_of(imports[0].alias));
    try std.testing.expectEqual(0, imports[0].level);
    try std.testing.expectEqual(2, imports[0].segment_count);
    try std.testing.expectEqualStrings("path", fixture.text_of(segments[1]));
    try std.testing.expectEqualStrings("other", fixture.text_of(imports[1].alias));
    try std.testing.expectEqual(2, imports[1].level);
    try std.testing.expectEqual(1, imports[1].segment_count);
    try std.testing.expectEqualStrings("thing", fixture.text_of(segments[2]));
}

test "a bind table that fills reports rather than grows" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;
    var tables: Tables = undefined;

    try fixture.init(gpa);
    defer fixture.deinit();

    try fixture.build("def run():\n    pass\n");

    try tables.init(gpa, &.{
        .binding_count_max = 4,
        .reference_count_max = 4,
        .scope_count_max = 1,
        .segment_count_max = 4,
    });

    defer tables.deinit(gpa);

    const bound = bind(
        fixture.source,
        fixture.tokens.slice(),
        fixture.raw.const_slice(),
        &fixture.tree,
        &tables,
    );

    try std.testing.expectError(error.ScopesFull, bound);
    try std.testing.expectEqual(1, tables.scopes.count());
}

test "except type expressions resolve before the handler target is bound" {
    try fixture_expect(
        "def f(E):\n    try:\n        pass\n    except E as E:\n        return E\n",
        &.{
            .bindings = &.{
                "FunctionDefinition f scope 0",
                "Parameter E scope 1",
                "ExceptVariable E scope 1",
                "Deletion E scope 1",
            },
            .resolutions = &.{
                "E Bound(1) scope 1",
                "E Bound(2) scope 1",
            },
        },
    );

    try fixture_expect_at(
        "def f(E):\n    try:\n        pass\n    except* E as E:\n        return E\n",
        .py311,
        &.{
            .bindings = &.{
                "FunctionDefinition f scope 0",
                "Parameter E scope 1",
                "ExceptVariable E scope 1",
                "Deletion E scope 1",
            },
            .resolutions = &.{
                "E Bound(1) scope 1",
                "E Bound(2) scope 1",
            },
        },
    );

    try fixture_expect(
        "def f(err):\n    try:\n        pass\n    except KeyError:\n        pass\n" ++
            "    except (err, TypeError) as err:\n        return err\n",
        &.{
            .bindings = &.{
                "FunctionDefinition f scope 0",
                "Parameter err scope 1",
                "ExceptVariable err scope 1",
                "Deletion err scope 1",
            },
            .resolutions = &.{
                "KeyError Builtin scope 1",
                "err Bound(1) scope 1",
                "TypeError Builtin scope 1",
                "err Bound(2) scope 1",
            },
        },
    );
}

test "module except type expressions resolve before the handler target" {
    try fixture_expect(
        "E = ValueError\ntry:\n    pass\nexcept E as E:\n    print(E)\n",
        &.{
            .bindings = &.{
                "Assignment E scope 0",
                "ExceptVariable E scope 0",
                "Deletion E scope 0",
            },
            .resolutions = &.{
                "ValueError Builtin scope 0",
                "E Bound(0) scope 0",
                "print Builtin scope 0",
                "E Bound(1) scope 0",
            },
        },
    );
}

test "match value patterns resolve before case captures" {
    try fixture_expect(
        "def f(Color, x):\n    match x:\n" ++
            "        case Color.RED as Color if Color == 99:\n            return Color\n",
        &.{
            .bindings = &.{
                "FunctionDefinition f scope 0",
                "Parameter Color scope 1",
                "Parameter x scope 1",
                "MatchCapture Color scope 1",
            },
            .resolutions = &.{
                "x Bound(2) scope 1",
                "Color Bound(1) scope 1",
                "Color Bound(3) scope 1",
                "Color Bound(3) scope 1",
            },
        },
    );

    try fixture_expect(
        "def f(Color, x):\n    match x:\n" ++
            "        case [Color, Color.RED] if Color == 5:\n            return Color\n",
        &.{
            .bindings = &.{
                "FunctionDefinition f scope 0",
                "Parameter Color scope 1",
                "Parameter x scope 1",
                "MatchCapture Color scope 1",
            },
            .resolutions = &.{
                "x Bound(2) scope 1",
                "Color Bound(1) scope 1",
                "Color Bound(3) scope 1",
                "Color Bound(3) scope 1",
            },
        },
    );
}

test "match mapping keys and class patterns resolve before case captures" {
    try fixture_expect(
        "def f(v, x):\n    match x:\n" ++
            "        case {v.key: w} as v:\n            return v, w\n",
        &.{
            .bindings = &.{
                "FunctionDefinition f scope 0",
                "Parameter v scope 1",
                "Parameter x scope 1",
                "MatchCapture v scope 1",
                "MatchCapture w scope 1",
            },
            .resolutions = &.{
                "x Bound(2) scope 1",
                "v Bound(1) scope 1",
                "v Bound(3) scope 1",
                "w Bound(4) scope 1",
            },
        },
    );

    try fixture_expect(
        "def f(Point, v, x):\n    match x:\n" ++
            "        case Point(x=v, y=v.a):\n            return v\n",
        &.{
            .bindings = &.{
                "FunctionDefinition f scope 0",
                "Parameter Point scope 1",
                "Parameter v scope 1",
                "Parameter x scope 1",
                "MatchCapture v scope 1",
            },
            .resolutions = &.{
                "x Bound(3) scope 1",
                "Point Bound(1) scope 1",
                "v Bound(2) scope 1",
                "v Bound(4) scope 1",
            },
        },
    );
}

test "later assignment targets read earlier targets while rhs reads prior bindings" {
    try fixture_expect(
        "def m(node):\n    node, node.next = node.next, None\n",
        &.{
            .bindings = &.{
                "FunctionDefinition m scope 0",
                "Parameter node scope 1",
                "Assignment node scope 1",
            },
            .resolutions = &.{
                "node Bound(2) scope 1",
                "node Bound(1) scope 1",
            },
        },
    );

    try fixture_expect(
        "def h(x, y):\n    x = y[x] = x\n",
        &.{
            .bindings = &.{
                "FunctionDefinition h scope 0",
                "Parameter x scope 1",
                "Parameter y scope 1",
                "Assignment x scope 1",
            },
            .resolutions = &.{
                "y Bound(2) scope 1",
                "x Bound(3) scope 1",
                "x Bound(1) scope 1",
            },
        },
    );

    try fixture_expect(
        "def p(a, b):\n    a, *b[a:] = [1, 2]\n",
        &.{
            .bindings = &.{
                "FunctionDefinition p scope 0",
                "Parameter a scope 1",
                "Parameter b scope 1",
                "Assignment a scope 1",
            },
            .resolutions = &.{
                "b Bound(2) scope 1",
                "a Bound(3) scope 1",
            },
        },
    );
}

test "earlier targets, class multi-target assignments, and rhs walrus stay ordered" {
    try fixture_expect(
        "def q(x):\n    x[0], x = 1, 2\n",
        &.{
            .bindings = &.{
                "FunctionDefinition q scope 0",
                "Parameter x scope 1",
                "Assignment x scope 1",
            },
            .resolutions = &.{
                "x Bound(1) scope 1",
            },
        },
    );

    try fixture_expect(
        "a = 0\nclass C:\n    a, a.b = 1, a\n",
        &.{
            .bindings = &.{
                "Assignment a scope 0",
                "ClassDefinition C scope 0",
                "Assignment a scope 1",
            },
            .resolutions = &.{
                "a Bound(2) scope 1",
                "a Bound(0) scope 1",
            },
        },
    );

    try fixture_expect(
        "def r(x):\n    x, y = (x := 1), x\n",
        &.{
            .bindings = &.{
                "FunctionDefinition r scope 0",
                "Parameter x scope 1",
                "Assignment x scope 1",
                "Assignment y scope 1",
                "Named x scope 1",
            },
            .resolutions = &.{
                "x Bound(4) scope 1",
            },
        },
    );
}

test "untracked mutations to __all__ mark exports inexact" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    const cases = [_][]const u8{
        "x = 1\ny = 2\n__all__ = ['x']\n__all__[0] = 'y'\n",
        "x = 1\ny = 2\n__all__ = ['x']\n__all__[:] = ['y']\n",
        "x = 1\ny = 2\n__all__ = ['x']\n__all__.__iadd__(['y'])\n",
        "x = 1\ny = 2\n__all__ = ['x']\ndef f():\n    global __all__\n    __all__ = ['y']\n",
        "x = 1\ny = 2\n__all__, z = ['y'], 0\n",
        "x = 1\ny = 2\n__all__ = ['x', 'y']\ndel __all__[0]\n",
        "x = 1\ny = 2\n__all__ = ['x', 'y']\nif False:\n    __all__.remove('y')\n",
    };

    for (cases) |source| {
        try fixture.build(source);
        try std.testing.expect(!exports_exact(&fixture.semantic));
    }

    try fixture.build("x = 1\ny = 2\n__all__ = ['x', 'y']\nif False:\n    __all__.remove('y')\n");
    try std.testing.expectEqual(2, export_slice(&fixture.semantic).len);
}

test "type checking guard handles parens and typing aliases without taking elif" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    const guarded_cases = [_][]const u8{
        "from typing import TYPE_CHECKING\nif (TYPE_CHECKING):\n    from os import path\n",
        "from typing import TYPE_CHECKING as TC\nif TC:\n    from os import path\n",
        "from typing_extensions import TYPE_CHECKING as TC\nif TC:\n    from os import path\n",
        "import typing as t\nif t.TYPE_CHECKING:\n    from os import path\n",
    };

    for (guarded_cases) |source| {
        try fixture.build(source);

        var found = false;

        for (fixture.semantic.binding_slice()) |held| {
            if (std.mem.eql(u8, fixture.text_of(held.name), "path")) {
                found = held.extension.flags.type_checking;
            }
        }

        try std.testing.expect(found);
    }

    try fixture.build(
        "from typing import TYPE_CHECKING\nif cond:\n    pass\nelif TYPE_CHECKING:\n" ++
            "    from os import path\n",
    );

    for (fixture.semantic.binding_slice()) |held| {
        if (std.mem.eql(u8, fixture.text_of(held.name), "path")) {
            try std.testing.expect(!held.extension.flags.type_checking);
        }
    }
}

test "nonlocal implicit class cells redirect stores and deletes without local bindings" {
    var fixture: Fixture = undefined;

    try fixture.init(std.testing.allocator);
    defer fixture.deinit();

    const cases = [_]struct { source: []const u8, version: PythonVersion }{
        .{
            .source = "class X:\n    def f(self):\n        nonlocal __class__\n" ++
                "        __class__ = 1\n        return __class__\n",
            .version = .py312,
        },
        .{
            .source = "class X:\n    def f(self):\n        nonlocal __class__\n" ++
                "        del __class__\n",
            .version = .py312,
        },
        .{
            .source = "class X:\n    def f(self):\n        def g():\n" ++
                "            nonlocal __class__\n            __class__ = 1\n" ++
                "            return __class__\n",
            .version = .py312,
        },
        .{
            .source = "class X:\n    def f(self):\n        nonlocal __classdict__\n" ++
                "        __classdict__ = 1\n",
            .version = .py312,
        },
        .{
            .source = "class X:\n    def f(self):\n" ++
                "        nonlocal __conditional_annotations__\n" ++
                "        __conditional_annotations__ = 1\n",
            .version = .py314,
        },
    };

    for (cases) |case| {
        fixture.version = case.version;

        try fixture.build(case.source);

        for (fixture.semantic.binding_slice()) |held| {
            switch (held.kind) {
                .assignment, .deletion => try std.testing.expect(
                    !std.mem.startsWith(u8, fixture.text_of(held.name), "__"),
                ),
                else => {},
            }
        }

        for (fixture.semantic.reference_slice()) |reference| {
            if (std.mem.startsWith(u8, fixture.text_of(reference.name), "__")) {
                try std.testing.expectEqual(Resolution.builtin, reference.resolution);
            }
        }
    }
}

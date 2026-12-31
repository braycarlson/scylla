const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const BindingClass = @import("../semantic.zig").BindingClass;
const ChainPairType = @import("../semantic.zig").ChainPairType;
const EventsType = @import("../tree.zig").EventsType;
const Fact = @import("../fact.zig").Fact;
const Kind = @import("kind.zig").Kind;
const Order = @import("../semantic.zig").Order;
const Parser = @import("parse.zig").Parser;
const Pick = @import("../semantic.zig").Pick;
const Position = @import("../semantic.zig").Position;
const ScopeClass = @import("../semantic.zig").ScopeClass;
const SemanticType = @import("../semantic.zig").SemanticType;
const Span = @import("../../stdx.zig").bounded.Span;
const StaticAllocator = @import("../../stdx.zig").StaticAllocator;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const View = @import("ast.zig").View;
const camel_of = @import("../category.zig").camel_of;
const expression = @import("expression.zig");
const lex = @import("lex.zig").lex;
const none = @import("../semantic.zig").none;
const raw_of = @import("../raw.zig").raw_of;
const walk = @import("../tree.zig").walk;
const Tree = TreeType(Kind);
const Limits = @import("../semantic.zig").Limits;
const Reference = Semantic.Reference;
const Resolution = @import("../semantic.zig").Resolution;
pub const Semantic = SemanticType(Rules);

pub const OmittedPosition = enum {
    keyed_literal_field,
    selector_name,
    struct_field_name,
};

pub const OmittedQuery = struct {
    offset: u32,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
};

pub const Place = struct {
    position: u32,
    type_node: u32,
    value_node: u32,

    pub const unplaced: Place = .{ .position = 0, .type_node = none, .value_node = none };
};

const Rules = struct {
    pub const BindingExtension = void;
    pub const ReferenceExtension = void;
    pub const ScopeExtension = void;

    pub const Extension = struct {
        assigned: []Assigned,
        pending: []u32,
        places: []Place,
        stack: []u32,

        pub fn init(
            extension: *Extension,
            gpa: std.mem.Allocator,
            limits: *const Limits,
        ) std.mem.Allocator.Error!void {
            assert(limits.binding_count_max > 0);
            assert(limits.scope_count_max > 0);

            const depth_limit = @min(limits.scope_count_max, scope_depth_max);
            const assigned = try StaticAllocator.reserve(Assigned, gpa, depth_limit);
            errdefer StaticAllocator.release(Assigned, gpa, assigned);

            const pending = try StaticAllocator.reserve(u32, gpa, depth_limit);
            errdefer StaticAllocator.release(u32, gpa, pending);

            const places = try StaticAllocator.reserve(Place, gpa, limits.binding_count_max);
            errdefer StaticAllocator.release(Place, gpa, places);

            const stack = try StaticAllocator.reserve(u32, gpa, depth_limit);

            assert(pending.len == stack.len);

            extension.* = .{
                .assigned = assigned,
                .pending = pending,
                .places = places,
                .stack = stack,
            };
        }

        pub fn deinit(extension: *Extension, gpa: std.mem.Allocator) void {
            assert(extension.pending.len == extension.stack.len);
            assert(extension.pending.len > 0);

            StaticAllocator.release(u32, gpa, extension.stack);
            StaticAllocator.release(Place, gpa, extension.places);
            StaticAllocator.release(u32, gpa, extension.pending);
            StaticAllocator.release(Assigned, gpa, extension.assigned);
            extension.* = undefined;
        }

        pub fn clear(extension: *Extension) void {
            assert(extension.pending.len == extension.stack.len);
            assert(extension.pending.len > 0);
        }
    };

    pub const BindingKind = enum {
        @"const",
        field,
        function,
        import,
        import_blank,
        import_dot,
        label,
        method,
        parameter,
        receiver,
        result,
        short,
        type,
        type_parameter,
        variable,

        pub fn hoists(kind: BindingKind) bool {
            const result = switch (kind) {
                .@"const", .function, .method, .type, .variable => true,
                .field, .import, .import_blank, .import_dot, .label => false,
                .parameter, .receiver, .result, .short, .type_parameter => false,
            };

            if (kind == .short) assert(!result);
            if (kind == .function) assert(result);

            return result;
        }
    };

    pub const Namespace = enum {
        label,
        method,
        value,
    };

    pub const Options = struct {
        globals: []const []const u8,
    };

    pub const ScopeKind = enum {
        block,
        file,
        function,
        package,

        fn is_ordered(kind: ScopeKind) bool {
            const result = kind == .block or kind == .function;

            if (kind == .package) assert(!result);
            if (kind == .block) assert(result);

            return result;
        }
    };

    pub const pick: Pick = .oldest;
    pub const scopes_in_walk_order: bool = true;

    pub fn after_resolve(
        semantic: *const Semantic,
        source: []const u8,
        options: *const Options,
    ) void {
        assert(semantic.scope_count() >= 2);
        assert(source.len <= std.math.maxInt(u32));
        assert(options.globals.len <= std.math.maxInt(u32));
    }

    pub fn binds_in(kind: BindingKind, wanted: Namespace) bool {
        return namespace_of(kind) == wanted;
    }

    pub fn build(
        semantic: *Semantic,
        source: []const u8,
        tokens: []const Token,
        raw: []const Kind,
        tree: *const Tree,
        universe: []const []const u8,
    ) Structure {
        assert(source.len <= std.math.maxInt(u32));
        assert(tokens.len == raw.len);
        assert(semantic.scopes.capacity() >= 2);
        assert(universe.len <= std.math.maxInt(u32));

        semantic.clear();
        semantic.scope_root(.package, 0, {});

        const file = semantic.scope_open(.{ .node = 0, .parent = 0 }, .file, {}) catch unreachable;

        assert(file == 1);

        var builder: Builder = .{
            .assigned = semantic.extension.assigned,
            .depth = 0,
            .listed = .{ .end = 0, .node = none },
            .outcome = .complete,
            .pending = semantic.extension.pending,
            .raw = raw,
            .semantic = semantic,
            .source = source,
            .stack = semantic.extension.stack,
            .tokens = tokens,
            .tree = tree,
            .type_declaration_count = 0,
            .type_declaration_overflow = false,
            .type_declarations = undefined,
        };

        builder.type_declarations_collect();
        builder.collect();
        semantic.resolve(source, &.{ .globals = universe });

        assert(semantic.scope_count() >= 2);
        assert(semantic.scope_at(1).parent == 0);

        return builder.outcome;
    }

    pub fn chains_with(pair: ChainPairType(BindingKind)) bool {
        assert(@backingInt(pair.previous) < @typeInfo(BindingKind).@"enum".field_names.len);
        assert(@backingInt(pair.kind) < @typeInfo(BindingKind).@"enum".field_names.len);

        return namespace_of(pair.previous) == namespace_of(pair.kind);
    }

    pub fn class_of(kind: BindingKind) BindingClass {
        const class: BindingClass = switch (kind) {
            .@"const" => .constant,
            .field => .field,
            .function => .function,
            .import, .import_blank, .import_dot => .import,
            .label => .other,
            .method => .method,
            .parameter, .receiver => .parameter,
            .result, .short, .variable => .local,
            .type, .type_parameter => .type,
        };

        if (kind == .label) assert(class == .other);
        if (kind == .receiver) assert(class == .parameter);

        return class;
    }

    pub fn crosses(scope: ScopeKind) bool {
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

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

        if (predeclared.has(name)) return true;

        for (options.globals) |builtin| {
            if (std.mem.eql(u8, builtin, name)) return true;
        }

        return false;
    }

    pub fn lands(kind: BindingKind, scope: ScopeKind) bool {
        const result = !(scope == .file and kind.hoists());

        if (scope != .file) assert(result);
        if (!result) assert(kind.hoists());

        return result;
    }

    pub fn namespace_of(kind: BindingKind) Namespace {
        const result: Namespace = switch (kind) {
            .label => .label,
            .method => .method,
            .@"const", .field, .function, .import, .import_blank, .import_dot => .value,
            .parameter, .receiver, .result, .short, .type, .type_parameter, .variable => .value,
        };

        if (kind == .label) assert(result == .label);
        if (kind == .method) assert(result == .method);

        return result;
    }

    pub fn order(reference: *const Reference, scope: ScopeKind, position: Position) Order {
        assert(reference.scope != none);
        assert(!position.redirected);

        if (reference.namespace != .value) return .unordered;
        if (scope.is_ordered()) return .from_or_self;
        return .unordered;
    }

    pub fn retry_namespace(reference: *const Reference) ?Namespace {
        assert(reference.scope != none);

        return null;
    }

    pub fn scope_class_of(kind: ScopeKind) ScopeClass {
        const class: ScopeClass = switch (kind) {
            .block => .block,
            .file, .package => .module,
            .function => .function,
        };

        if (kind == .file) assert(class == .module);

        return class;
    }

    pub fn skips(scope: ScopeKind, position: Position) bool {
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);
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
};

const Assigned = struct {
    node: u32,
    operator: ?u32,

    const unread: Assigned = .{ .node = none, .operator = null };
};

const Builder = struct {
    assigned: []Assigned,
    depth: u32,
    listed: struct { end: u32, node: u32 },
    outcome: Structure,
    pending: []u32,
    raw: []const Kind,
    semantic: *Semantic,
    source: []const u8,
    stack: []u32,
    tokens: []const Token,
    tree: *const Tree,
    type_declaration_count: u32,
    type_declaration_overflow: bool,
    type_declarations: [type_declaration_count_max]TypeDeclaration,

    const ChildQuery = struct {
        index: u32,
        node: u32,
    };

    const NameBatch = struct {
        name_count: u32,
        node: u32,
    };

    const NamesQuery = struct {
        node: u32,
        parent: u32,
    };

    const ScopePlacement = struct {
        node: u32,
        parent: u32,
    };

    const ShortDeclaration = struct {
        from: u32,
        node: u32,
    };

    fn collect(builder: *Builder) void {
        if (builder.tree.count() == 0) return;

        builder.stack[0] = 1;
        builder.pending[0] = none;
        builder.assigned[0] = .unread;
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

    fn type_declarations_collect(builder: *Builder) void {
        assert(builder.type_declaration_count == 0);
        assert(builder.tree.count() < none);

        for (0..builder.tree.count()) |position| {
            const node: u32 = @intCast(position);
            if (builder.tree.kind_at(node) != .type_spec) continue;

            const declaration = builder.type_declaration_of(node) orelse continue;
            if (!declaration.indexable) continue;

            builder.type_declaration_append(declaration);
        }

        const indexable_count = builder.type_declaration_count;
        if (indexable_count == 0) return;

        for (0..builder.tree.count()) |position| {
            const node: u32 = @intCast(position);
            if (builder.tree.kind_at(node) != .type_spec) continue;

            const declaration = builder.type_declaration_of(node) orelse continue;
            if (declaration.indexable) continue;
            if (!builder.indexable_named(declaration.name, indexable_count)) continue;

            builder.type_declaration_append(declaration);
        }
    }

    fn type_declaration_of(builder: *const Builder, node: u32) ?TypeDeclaration {
        assert(builder.kind_of(node) == .type_spec);

        const name = builder.child_at(.{ .node = node, .index = 0 }) orelse return null;
        if (builder.kind_of(name) != .ident) return null;

        return .{
            .indexable = builder.declares_indexable(node),
            .name = builder.span_of(name),
            .visible = builder.visible_from(node),
        };
    }

    fn type_declaration_append(builder: *Builder, declaration: TypeDeclaration) void {
        assert(builder.type_declaration_count <= type_declaration_count_max);
        assert(declaration.name.length > 0);

        if (builder.type_declaration_count == type_declaration_count_max) {
            builder.type_declaration_overflow = true;

            return;
        }

        builder.type_declarations[builder.type_declaration_count] = declaration;
        builder.type_declaration_count += 1;
    }

    fn indexable_named(builder: *const Builder, name: Span, count: u32) bool {
        assert(name.length > 0);
        assert(count <= builder.type_declaration_count);

        const text = builder.text_of(name);

        for (builder.type_declarations[0..count]) |declaration| {
            assert(declaration.indexable);

            if (std.mem.eql(u8, builder.text_of(declaration.name), text)) return true;
        }

        return false;
    }

    fn declares_indexable(builder: *const Builder, node: u32) bool {
        assert(builder.kind_of(node) == .type_spec);

        const view = View.init(builder.tree, builder.tokens, builder.raw, node);
        const specification = view.as_specification() orelse return false;
        const spelled = specification.type_spelled() orelse return false;

        return switch (spelled.kind()) {
            .array_type, .map_type => true,
            else => false,
        };
    }

    fn visible_from(builder: *const Builder, node: u32) Span {
        assert(builder.kind_of(node) == .type_spec);

        const whole = Span.between(.{ .start = 0, .stop = @intCast(builder.source.len) });
        const declaration = builder.parent_of(node) orelse return whole;
        const statement = builder.parent_of(declaration) orelse return whole;

        if (builder.kind_of(statement) != .decl_stmt) return whole;

        const block = builder.parent_of(statement) orelse return whole;

        return Span.between(.{
            .start = builder.span_of(node).offset,
            .stop = builder.end_of(block),
        });
    }

    fn scope_current(builder: *const Builder) u32 {
        assert(builder.depth > 0);
        assert(builder.depth <= builder.stack.len);

        const scope = builder.stack[builder.depth - 1];

        assert(scope < builder.semantic.scope_count());

        return scope;
    }

    fn scope_hoisted(builder: *const Builder, kind: Rules.BindingKind) u32 {
        assert(kind == .@"const" or kind == .label or kind == .type or
            kind == .type_parameter or kind == .variable);

        const held = builder.scope_current();
        const scope = builder.semantic.scope_landing(held, kind);

        assert(scope <= held);
        if (scope == 0) assert(kind.hoists() or held == 0);

        return scope;
    }

    fn kind_of(builder: *const Builder, node: ?u32) Kind {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const held = node orelse return .error_node;

        assert(held < builder.tree.count());

        const kind = builder.tree.kind_at(held);

        assert(kind.is_node());

        return kind;
    }

    fn children(builder: *const Builder, node: u32) Children {
        assert(node < builder.tree.count());

        const child_first = builder.tree.child_first_of(node);

        if (child_first) |held| assert(held > node);

        return .{ .node = child_first, .tree = builder.tree };
    }

    fn child_at(builder: *const Builder, query: ChildQuery) ?u32 {
        assert(query.node < builder.tree.count());
        assert(query.index < builder.tree.count());

        var held = builder.children(query.node);
        var position: u32 = 0;

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse return null;
            if (position == query.index) return child;

            position += 1;
        }

        return null;
    }

    fn child_of_kind(builder: *const Builder, node: u32, kind: Kind) ?u32 {
        assert(node < builder.tree.count());
        assert(kind.is_node());

        var held = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse return null;
            if (builder.kind_of(child) == kind) return child;
        }

        return null;
    }

    fn parent_of(builder: *const Builder, node: ?u32) ?u32 {
        if (node) |held| assert(held < std.math.maxInt(u32));

        const held = node orelse return null;

        assert(held < builder.tree.count());

        const parent = builder.tree.parent_of(held);

        if (parent) |above| assert(above < held);

        return parent;
    }

    fn span_of(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        const span = builder.tree.at(node).span(Token, builder.tokens);

        assert(span.end() <= builder.source.len);

        return span;
    }

    fn end_of(builder: *const Builder, node: u32) u32 {
        assert(node < none);

        const span = builder.span_of(node);
        const end = span.end();

        assert(end >= span.offset);
        assert(end <= builder.source.len);

        return end;
    }

    fn text_of(builder: *const Builder, name: Span) []const u8 {
        assert(name.end() <= builder.source.len);

        const text = name.text(builder.source);

        assert(text.len == name.length);

        return text;
    }

    fn at(builder: *const Builder, position: u32) Kind {
        assert(builder.raw.len == builder.tokens.len);
        assert(position < std.math.maxInt(u32));

        if (position >= builder.raw.len) return .error_token;

        const kind = builder.raw[position];

        assert(kind.is_token());

        return kind;
    }

    fn significant(builder: *const Builder, from: u32) u32 {
        assert(builder.raw.len == builder.tokens.len);
        assert(from < none);

        var position = from;

        while (position < builder.raw.len) : (position += 1) {
            if (!builder.raw[position].is_trivia()) break;
        }

        assert(position >= from);

        return position;
    }

    fn token_of(builder: *const Builder, node: u32, kind: Kind) ?u32 {
        assert(node < none);

        const held = builder.tree.at(node);
        var position = held.token_start;
        var child = builder.tree.child_first_of(node);

        assert(held.token_end <= builder.raw.len);
        assert(kind.is_token());

        for (0..held.token_end - held.token_start + builder.tree.count()) |_| {
            if (position >= held.token_end) break;

            if (child) |inner| {
                const inner_node = builder.tree.at(inner);

                if (position >= inner_node.token_start) {
                    position = @max(position, inner_node.token_end);
                    child = builder.tree.sibling_next_of(inner);

                    continue;
                }
            }

            if (builder.raw[position] == kind) return position;

            position += 1;
        }

        return null;
    }

    fn opens_with(builder: *const Builder, node: u32, kind: Kind) bool {
        assert(node < none);

        const position = builder.significant(builder.tree.at(node).token_start);

        assert(kind.is_token());
        assert(position >= builder.tree.at(node).token_start);

        return builder.at(position) == kind;
    }

    fn leading_names(builder: *const Builder, node: u32) Names {
        assert(node < builder.tree.count());

        var child = builder.tree.child_first_of(node);
        var name_count: u32 = 0;

        for (0..builder.tree.count()) |_| {
            const held = child orelse break;

            if (builder.kind_of(held) != .ident) {
                return .{ .covered = false, .end = held, .name_count = name_count };
            }

            name_count += 1;
            child = builder.tree.sibling_next_of(held);

            const after = builder.significant(builder.tree.at(held).token_end);
            if (builder.at(after) != .comma) break;
        }

        assert(name_count <= builder.tree.count());

        return .{ .covered = child == null, .end = child orelse none, .name_count = name_count };
    }

    fn opens(builder: *const Builder, node: u32) ?Rules.ScopeKind {
        assert(node < builder.tree.count());

        const scope_kind = scope_kind_of(builder.kind_of(node));

        if (scope_kind) |held| {
            assert(held != .file);
            assert(held != .package);
        }

        return scope_kind;
    }

    fn is_body(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        if (builder.kind_of(node) != .block_stmt) return false;

        const parent = builder.kind_of(builder.parent_of(node));

        assert(parent != .file);

        return parent == .func_decl or parent == .func_lit;
    }

    fn enter(builder: *Builder, node: u32) void {
        assert(node < none);

        const kind = builder.kind_of(node);

        builder.before(node, kind);

        if (builder.opens(node)) |held| {
            const written = if (builder.is_body(node)) builder.pending[builder.depth - 1] else none;

            if (written == none) {
                builder.open(node, held);
            } else {
                builder.push(written);
            }

            builder.opened(node, kind);
        }

        builder.name_refer(node, kind);

        assert(builder.depth > 0);
    }

    fn leave(builder: *Builder, node: u32) void {
        assert(builder.depth > 0);
        assert(node < none);

        if (builder.opens(node) == null) return;

        if (builder.depth > 1) builder.depth -= 1;

        assert(builder.depth >= 1);
    }

    fn open(builder: *Builder, node: u32, kind: Rules.ScopeKind) void {
        assert(node < none);
        assert(scope_kind_of(builder.kind_of(node)) == kind);

        const parent = builder.scope_current();
        const index = builder.scope_under(.{ .parent = parent, .node = node }, kind) orelse return;

        assert(index > parent);
        assert(builder.semantic.scope_at(index).parent == parent);

        builder.push(index);
    }

    fn scope_under(builder: *Builder, placement: ScopePlacement, kind: Rules.ScopeKind) ?u32 {
        assert(placement.parent < none);
        assert(kind == .function or kind == .block);
        assert(placement.node < builder.tree.count());

        const semantic = builder.semantic;

        const index = semantic.scope_open(
            .{
                .node = placement.node,
                .parent = placement.parent,
            },
            kind,
            {},
        ) catch |err| {
            switch (err) {
                error.Truncated => {
                    if (builder.outcome == .complete) builder.outcome = .{ .truncated = .scopes };

                    return null;
                },
            }
        };

        assert(index > placement.parent);
        assert(semantic.scope_count() == index + 1);

        return index;
    }

    fn push(builder: *Builder, index: u32) void {
        assert(index < builder.semantic.scope_count());

        if (builder.depth >= builder.stack.len) {
            builder.outcome = .too_deep;

            return;
        }

        builder.stack[builder.depth] = index;
        builder.pending[builder.depth] = none;
        builder.assigned[builder.depth] = .unread;
        builder.depth += 1;

        assert(builder.scope_current() == index);
    }

    fn before(builder: *Builder, node: u32, kind: Kind) void {
        assert(builder.kind_of(node) == kind);
        assert(builder.depth > 0);

        switch (kind) {
            .assign_stmt => builder.short_declare(.{ .node = node, .from = builder.end_of(node) }),
            .func_decl => builder.function_declare(node),
            .func_type => builder.function_type_declare(node),
            .import_spec => builder.import_declare(node),
            .labeled_stmt => builder.label_declare(node),
            .type_spec => builder.type_declare(node),
            .value_spec => builder.value_declare(node),
            else => {},
        }
    }

    fn opened(builder: *Builder, node: u32, kind: Kind) void {
        assert(builder.kind_of(node) == kind);
        assert(builder.depth > 0);

        switch (kind) {
            .func_decl, .func_lit => {
                const body = builder.body_open(node);

                if (kind == .func_decl) builder.receiver_declare(node, body);

                builder.signature_declare(node, body);
            },
            .case_clause => builder.guard_declare(node),
            .range_stmt => builder.range_declare(node),
            .type_spec => builder.type_parameters_declare(node),
            else => {},
        }
    }

    fn body_open(builder: *Builder, node: u32) ?u32 {
        assert(node < none);

        const parent = builder.scope_current();
        const held = builder.child_of_kind(node, .block_stmt);
        const index = builder.scope_under(
            .{ .parent = parent, .node = held orelse node },
            .function,
        ) orelse return null;

        if (held != null) builder.pending[builder.depth - 1] = index;

        assert(index > parent);
        assert(builder.semantic.scope_at(index).kind == .function);

        return index;
    }

    fn function_declare(builder: *Builder, node: u32) void {
        assert(node < none);

        const signature = builder.child_of_kind(node, .func_type) orelse return;
        const held = builder.child_of_kind(signature, .ident) orelse return;
        const method = builder.receiver_of(signature) != null;
        const kind: Rules.BindingKind = if (method) .method else .function;
        const name = builder.span_of(held);

        assert(held > signature);
        assert(signature > node);

        _ = builder.record_within(0, &.{
            .from = name.offset,
            .kind = kind,
            .name = name,
            .node = held,
        });
    }

    fn receiver_of(builder: *const Builder, signature: u32) ?u32 {
        assert(builder.kind_of(signature) == .func_type);

        var held = builder.children(signature);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            const kind = builder.kind_of(child);
            if (kind == .ident) return null;
            if (kind == .field_list) return child;
        }

        assert(held.node == null);

        return null;
    }

    fn receiver_declare(builder: *Builder, node: u32, body: ?u32) void {
        assert(builder.kind_of(node) == .func_decl);
        if (body) |held| assert(held < std.math.maxInt(u32));

        const signature = builder.child_of_kind(node, .func_type) orelse return;
        const held = builder.receiver_of(signature) orelse return;

        assert(held > signature);

        builder.field_list_declare(body, held, .receiver);
        builder.receiver_parameters_declare(held);
    }

    fn receiver_parameters_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .field_list);

        var stack: [stack_depth_max]u32 = undefined;
        var depth: u32 = 1;

        stack[0] = node;

        for (0..step_max) |_| {
            if (depth == 0) return;

            depth -= 1;

            const held = stack[depth];

            switch (builder.kind_of(held)) {
                .index_expr, .index_list_expr => {
                    builder.receiver_type_parameters_declare(held);

                    continue;
                },
                else => {},
            }

            var inner = builder.children(held);

            for (0..builder.tree.count()) |_| {
                const child = inner.next() orelse break;

                if (depth >= stack_depth_max) return;

                stack[depth] = child;
                depth += 1;
            }
        }

        assert(depth <= stack_depth_max);
    }

    fn receiver_type_parameters_declare(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());

        var held = builder.children(node);

        _ = held.next();

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.kind_of(child) != .ident) continue;

            _ = builder.record(.type_parameter, child);
        }

        assert(held.node == null);
    }

    fn function_type_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .func_type);

        switch (builder.kind_of(builder.parent_of(node))) {
            .func_decl, .func_lit => return,
            else => {},
        }

        const held = builder.scope_current();
        const scope = builder.scope_under(.{ .parent = held, .node = node }, .function);

        if (scope) |index| assert(index > held);

        builder.parameters_declare(node, &.{ .named = none, .parameters = scope, .types = scope });
    }

    fn signature_declare(builder: *Builder, node: u32, body: ?u32) void {
        assert(node < builder.tree.count());
        if (body) |held| assert(held < std.math.maxInt(u32));

        const signature = builder.child_of_kind(node, .func_type) orelse return;
        const named = builder.child_of_kind(signature, .ident);

        assert(signature > node);

        builder.parameters_declare(signature, &.{
            .named = named orelse none,
            .parameters = body,
            .types = builder.scope_current(),
        });
    }

    fn parameters_declare(builder: *Builder, signature: u32, lists: *const Lists) void {
        assert(builder.kind_of(signature) == .func_type);
        assert(lists.named == none or lists.named > signature);

        var seen = lists.named == none;
        var parameters = false;
        var held = builder.children(signature);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;

            if (child == lists.named) {
                seen = true;

                continue;
            }

            if (!seen) continue;
            if (builder.kind_of(child) != .field_list) continue;

            if (builder.opens_with(child, .bracket_open)) {
                builder.field_list_declare(lists.types, child, .type_parameter);

                continue;
            }

            const kind: Rules.BindingKind = if (parameters) .result else .parameter;

            parameters = true;

            builder.field_list_declare(lists.parameters, child, kind);
        }
    }

    fn field_list_declare(
        builder: *Builder,
        scope: ?u32,
        node: u32,
        kind: Rules.BindingKind,
    ) void {
        if (scope) |held| assert(held < std.math.maxInt(u32));
        assert(node < none);

        const target = scope orelse return;
        var held = builder.children(node);

        assert(target < builder.semantic.scope_count());
        assert(builder.kind_of(node) == .field_list);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.kind_of(child) != .field) continue;

            const names = builder.leading_names(child);
            if (names.covered) continue;

            builder.names_record(.{ .node = child, .name_count = names.name_count }, &.{
                .from = null,
                .kind = kind,
                .scope = target,
            });
        }
    }

    fn names_record(builder: *Builder, batch: NameBatch, recorded: *const Recorded) void {
        assert(batch.node < builder.tree.count());
        assert(batch.name_count <= builder.tree.count());

        var held = builder.children(batch.node);
        var placed = builder.placed_of(&.{
            .name_count = batch.name_count,
            .node = batch.node,
            .operator = builder.token_of(batch.node, .equal) orelse none,
        });

        for (0..batch.name_count) |_| {
            const name = held.next() orelse break;
            const span = builder.span_of(name);

            _ = builder.record_within(recorded.scope, &.{
                .from = recorded.from orelse span.offset,
                .kind = recorded.kind,
                .name = span,
                .node = name,
                .place = placed.next(),
            });
        }
    }

    fn placed_of(builder: *const Builder, listed: *const Listed) Placed {
        assert(listed.node < builder.tree.count());
        assert(listed.operator == none or listed.operator < builder.raw.len);

        var held = builder.children(listed.node);
        var name_count: u32 = 0;
        var type_node: u32 = none;
        var value_node: u32 = none;

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;

            if (builder.tree.at(child).token_start > listed.operator) {
                value_node = child;

                break;
            }

            if (name_count < listed.name_count) {
                name_count += 1;
            } else if (type_node == none) {
                type_node = child;
            } else {}
        }

        return .{
            .is_shared = name_count > 1 and value_node != none and held.node == null,
            .position = 0,
            .tree = builder.tree,
            .type_node = type_node,
            .value_node = value_node,
        };
    }

    fn value_declare(builder: *Builder, node: u32) void {
        assert(node > 0);

        const parent = builder.parent_of(node).?;
        const constant = builder.opens_with(parent, .const_keyword);
        const kind: Rules.BindingKind = if (constant) .@"const" else .variable;
        const names = builder.leading_names(node);

        assert(parent < node);

        builder.names_record(.{ .node = node, .name_count = names.name_count }, &.{
            .from = builder.end_of(node),
            .kind = kind,
            .scope = builder.scope_hoisted(kind),
        });
    }

    fn type_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .type_spec);

        const held = builder.child_at(.{ .node = node, .index = 0 }) orelse return;
        if (builder.kind_of(held) != .ident) return;

        assert(held > node);

        _ = builder.record(.type, held);
    }

    fn type_parameters_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .type_spec);

        const parameters = builder.child_at(.{ .node = node, .index = 1 }) orelse return;
        if (builder.kind_of(parameters) != .field_list) return;

        assert(parameters > node);

        builder.field_list_declare(builder.scope_current(), parameters, .type_parameter);
    }

    fn short_declare(builder: *Builder, declaration: ShortDeclaration) void {
        assert(declaration.node < builder.tree.count());
        assert(declaration.from < none);

        const node = declaration.node;
        const from = declaration.from;
        const colon_equal = builder.token_of(node, .colon_equal) orelse return;
        var held = builder.children(node);
        var placed = builder.placed_of(&.{
            .name_count = none,
            .node = node,
            .operator = if (builder.kind_of(node) == .range_stmt) none else colon_equal,
        });

        assert(colon_equal < builder.raw.len);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.tree.at(child).token_start >= colon_equal) break;

            const place = placed.next();
            if (builder.kind_of(child) != .ident) continue;

            const name = builder.span_of(child);
            if (builder.scope_holds(name)) continue;

            _ = builder.record_within(builder.scope_current(), &.{
                .from = from,
                .kind = .short,
                .name = name,
                .node = child,
                .place = place,
            });
        }
    }

    fn range_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .range_stmt);

        const block = builder.child_of_kind(node, .block_stmt);
        const from = if (block) |held| builder.span_of(held).offset else builder.end_of(node);

        assert(from <= builder.source.len);

        builder.short_declare(.{ .node = node, .from = from });
    }

    fn guard_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .case_clause);

        const block = builder.parent_of(node) orelse return;
        const switch_node = builder.parent_of(block) orelse return;
        if (builder.kind_of(switch_node) != .type_switch_stmt) return;

        const held = builder.guard_of(switch_node) orelse return;
        const name = builder.span_of(held);

        assert(held > switch_node);

        _ = builder.record_within(builder.scope_current(), &.{
            .from = name.offset,
            .kind = .short,
            .name = name,
            .node = held,
        });
    }

    fn guard_of(builder: *const Builder, switch_node: u32) ?u32 {
        assert(builder.kind_of(switch_node) == .type_switch_stmt);

        var held = builder.children(switch_node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (!builder.guards(child)) continue;

            const first = builder.child_at(.{ .node = child, .index = 0 });
            if (builder.kind_of(first) == .ident) return first;
        }

        assert(held.node == null);

        return null;
    }

    fn label_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .labeled_stmt);

        const held = builder.child_at(.{ .node = node, .index = 0 }) orelse return;
        if (builder.kind_of(held) != .ident) return;

        assert(held > node);

        _ = builder.record(.label, held);
    }

    fn import_declare(builder: *Builder, node: u32) void {
        assert(node < none);

        const held = builder.child_at(.{ .node = node, .index = 0 });
        const specifier = builder.specifier_of(node);
        const named = builder.kind_of(held) == .ident;
        const name = if (named) builder.span_of(held.?) else package_of(builder.source, specifier);
        const text = builder.text_of(name);

        const kind: Rules.BindingKind = if (std.mem.eql(u8, text, "_"))
            .import_blank
        else if (std.mem.eql(u8, text, "."))
            .import_dot
        else
            .import;

        assert(builder.kind_of(node) == .import_spec);
        assert(specifier.end() <= builder.source.len);

        if (kind == .import_dot) builder.semantic.scope_mark_dynamic(builder.scope_current());

        const binding = if (kind == .import) builder.record_within(1, &.{
            .from = name.offset,
            .kind = kind,
            .name = name,
            .node = node,
        }) else null;

        builder.fact_push(&.{
            .binding = .of(binding),
            .kind = .import_named,
            .local = name,
            .remote = specifier,
            .specifier = specifier,
        });
    }

    fn specifier_of(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        const literal = builder.child_of_kind(node, .basic_lit) orelse return Span.empty;
        const held = builder.span_of(literal);

        assert(literal > node);

        if (held.length < 2) return held;
        return .{ .offset = held.offset + 1, .length = held.length - 2 };
    }

    fn scope_holds(builder: *const Builder, name: Span) bool {
        assert(name.length <= std.math.maxInt(u32) - name.offset);

        const text = builder.text_of(name);
        const scope = builder.scope_current();

        assert(scope != none);
        assert(text.len == name.length);

        return builder.semantic.binding_newest_in(scope, .value, &.{
            .name = text,
            .source = builder.source,
        }) != null;
    }

    fn scope_holds_before(builder: *const Builder, name: Span, node: u32) bool {
        assert(name.length <= std.math.maxInt(u32) - name.offset);
        assert(node < builder.tree.count());

        const text = builder.text_of(name);
        const scope = builder.scope_current();

        assert(scope != none);
        assert(text.len == name.length);

        const held = builder.semantic.binding_newest_in(scope, .value, &.{
            .name = text,
            .source = builder.source,
        }) orelse return false;

        return builder.semantic.at(held).node != node;
    }

    fn stores(builder: *Builder, node: u32) bool {
        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .ident);

        var current = node;

        for (0..step_max) |_| {
            const parent = builder.parent_of(current) orelse return false;
            const kind = builder.kind_of(parent);

            if (kind == .paren_expr) {
                current = parent;

                continue;
            }

            if (kind == .inc_dec_stmt) return true;

            const assigned = kind == .assign_stmt or kind == .range_stmt;

            if (assigned) {
                const operator = builder.assign_token_of(parent) orelse return false;
                return builder.tree.at(current).token_start < operator;
            }

            return false;
        }

        return false;
    }

    fn assign_token_of(builder: *Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        const held = &builder.assigned[builder.depth - 1];
        if (held.node == node) return held.operator;

        const operator = builder.assign_token_scan(node);

        held.* = .{ .node = node, .operator = operator };

        if (operator) |position| assert(position < builder.tree.at(node).token_end);

        return operator;
    }

    fn assign_token_scan(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        const held = builder.tree.at(node);
        var position = held.token_start;
        var child = builder.tree.child_first_of(node);

        assert(held.token_end <= builder.raw.len);

        for (0..held.token_end - held.token_start + builder.tree.count()) |_| {
            if (position >= held.token_end) break;

            if (child) |inner| {
                const inner_node = builder.tree.at(inner);

                if (position >= inner_node.token_start) {
                    position = @max(position, inner_node.token_end);
                    child = builder.tree.sibling_next_of(inner);

                    continue;
                }
            }

            if (expression.assigns(builder.raw[position])) return position;

            position += 1;
        }

        return null;
    }

    fn name_refer(builder: *Builder, node: u32, kind: Kind) void {
        assert(builder.kind_of(node) == kind);

        if (kind != .ident) return;

        const name = builder.span_of(node);
        if (std.mem.eql(u8, builder.text_of(name), "_")) return;
        if (!builder.reads(node)) return;

        const labelled = builder.kind_of(builder.parent_of(node)) == .branch_stmt;
        const namespace: Rules.Namespace = if (labelled) .label else .value;

        assert(name.end() <= builder.source.len);

        builder.semantic.refer(builder.source, &.{
            .context = if (builder.stores(node)) .store else .load,
            .dead_zone = false,
            .extension = {},
            .name = name,
            .name_hash = 0,
            .namespace = namespace,
            .node = node,
            .resolution = .unresolved,
            .scope = builder.scope_current(),
        }) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .references };
            },
        };
    }

    fn reads(builder: *Builder, node: u32) bool {
        assert(builder.kind_of(node) == .ident);

        const parent = builder.parent_of(node) orelse return true;

        assert(parent < node);

        return switch (builder.kind_of(parent)) {
            .file => false,
            .func_type => builder.child_of_kind(parent, .ident) != node,
            .selector_expr => builder.child_at(.{ .node = parent, .index = 0 }) == node,
            .key_value_expr => builder.pair_reads(.{ .node = node, .pair = parent }),
            .field, .import_spec, .labeled_stmt, .type_spec => !builder.declares(.{
                .node = node,
                .parent = parent,
            }),
            .value_spec => !builder.declares(.{ .node = node, .parent = parent }),
            .assign_stmt, .range_stmt => builder.reads_short(.{ .node = node, .parent = parent }),
            else => true,
        };
    }

    fn pair_reads(builder: *const Builder, options: struct { node: u32, pair: u32 }) bool {
        assert(builder.kind_of(options.pair) == .key_value_expr);
        assert(options.pair < options.node);

        if (builder.child_at(.{ .node = options.pair, .index = 0 }) != options.node) return true;

        const view = View.init(builder.tree, builder.tokens, builder.raw, options.pair);

        return switch (view.key_role(builder.source)) {
            .expression => true,
            .field, .unknown => false,
            .named => builder.names_an_indexable_type(view),
        };
    }

    fn names_an_indexable_type(builder: *const Builder, pair: View) bool {
        assert(pair.kind() == .key_value_expr);
        assert(builder.type_declaration_count <= type_declaration_count_max);

        if (builder.type_declaration_overflow) return false;
        if (builder.type_declaration_count == 0) return false;

        const literal = pair.parent() orelse return false;
        const governing = literal.literal_type() orelse return false;
        const name = builder.text_of(governing.type_origin().span());
        const offset = pair.span().offset;
        var indexable = false;

        for (builder.type_declarations[0..builder.type_declaration_count]) |declaration| {
            if (!std.mem.eql(u8, builder.text_of(declaration.name), name)) continue;
            if (!declaration.visible.contains(offset)) continue;
            if (!declaration.indexable) return false;

            indexable = true;
        }

        return indexable;
    }

    fn reads_short(builder: *Builder, options: struct { node: u32, parent: u32 }) bool {
        assert(options.parent < options.node);
        assert(builder.kind_of(options.node) == .ident);

        if (!builder.declares(.{ .node = options.node, .parent = options.parent })) return true;
        if (builder.guards(options.parent)) return false;
        return builder.scope_holds_before(builder.span_of(options.node), options.node);
    }

    fn guards(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const parent = builder.parent_of(node) orelse return false;

        assert(parent < node);

        if (builder.kind_of(parent) != .type_switch_stmt) return false;
        if (builder.kind_of(node) != .assign_stmt) return false;

        const value = builder.tree.child_last_of(node) orelse return false;
        if (builder.kind_of(value) != .type_assert_expr) return false;
        return builder.token_of(value, .type_keyword) != null;
    }

    fn declares(builder: *Builder, options: struct { node: u32, parent: u32 }) bool {
        assert(options.parent < options.node);

        const kind = builder.kind_of(options.parent);

        switch (kind) {
            .import_spec, .labeled_stmt, .type_spec => {
                return builder.child_at(.{ .node = options.parent, .index = 0 }) == options.node;
            },
            .assign_stmt, .range_stmt => {
                const operator = builder.assign_token_of(options.parent) orelse return false;
                if (builder.raw[operator] != .colon_equal) return false;
                return builder.tree.at(options.node).token_start < operator;
            },
            else => {},
        }

        if (builder.listed.node != options.parent) {
            builder.listed = .{
                .end = builder.names_end_of(.{ .node = options.node, .parent = options.parent }),
                .node = options.parent,
            };
        }

        return options.node < builder.listed.end;
    }

    fn names_end_of(builder: *const Builder, query: NamesQuery) u32 {
        assert(query.parent < query.node);
        assert(query.node < builder.tree.count());

        if (builder.tree.sibling_previous_of(query.node)) |previous| {
            if (builder.kind_of(previous) != .ident) return query.node;
        }

        const names = builder.leading_names(query.parent);

        assert(names.name_count <= builder.tree.count());

        if (builder.kind_of(query.parent) == .field) {
            if (names.covered) return 0;
            if (builder.kind_of(names.end) == .basic_lit) return 0;
        }

        return names.end;
    }

    fn fact_push(builder: *Builder, fact: *const Fact) void {
        assert(fact.local.end() <= builder.source.len);
        assert(fact.specifier.end() <= builder.source.len);

        builder.semantic.fact_push(fact.*) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .facts };
            },
        };
    }

    fn record(builder: *Builder, kind: Rules.BindingKind, node: u32) ?u32 {
        assert(node < none);
        assert(kind == .label or kind == .type or kind == .type_parameter);

        const name = builder.span_of(node);
        const scope = builder.scope_hoisted(kind);

        assert(scope < builder.semantic.scope_count());
        assert(builder.kind_of(node) == .ident);

        return builder.record_within(scope, &.{
            .from = name.offset,
            .kind = kind,
            .name = name,
            .node = node,
        });
    }

    fn record_within(builder: *Builder, scope: u32, declared: *const Declared) ?u32 {
        assert(scope < none);

        const text = builder.text_of(declared.name);
        if (std.mem.eql(u8, text, "_")) return null;

        const semantic = builder.semantic;

        const index = semantic.declare(builder.source, scope, &.{
            .dead_zone_end = none,
            .extension = {},
            .from = if (declared.kind == .type_parameter) 0 else declared.from,
            .kind = declared.kind,
            .name = declared.name,
            .node = declared.node,
        }) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .bindings };

                return null;
            },
        };

        semantic.extension.places[index] = declared.place;

        assert(semantic.count() == index + 1);
        assert(semantic.at(index).scope == scope);

        return index;
    }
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

const Declared = struct {
    from: u32,
    kind: Rules.BindingKind,
    name: Span,
    node: u32,
    place: Place = .unplaced,
};

const Lists = struct {
    named: u32,
    parameters: ?u32,
    types: ?u32,
};

const Names = struct {
    covered: bool,
    end: u32,
    name_count: u32,
};

const Listed = struct {
    name_count: u32,
    node: u32,
    operator: u32,
};

const Placed = struct {
    is_shared: bool,
    position: u32,
    tree: *const Tree,
    type_node: u32,
    value_node: u32,

    fn next(placed: *Placed) Place {
        assert(placed.position < none);
        if (placed.value_node != none) assert(placed.value_node < placed.tree.count());

        const place: Place = .{
            .position = if (placed.is_shared) placed.position else 0,
            .type_node = placed.type_node,
            .value_node = placed.value_node,
        };

        placed.position += 1;

        if (placed.is_shared) return place;
        if (placed.value_node == none) return place;

        placed.value_node = placed.tree.sibling_next_of(placed.value_node) orelse none;

        return place;
    }
};

const Recorded = struct {
    from: ?u32,
    kind: Rules.BindingKind,
    scope: u32,
};

const TypeDeclaration = struct {
    indexable: bool,
    name: Span,
    visible: Span,
};

const Fixture = struct {
    events: Events,
    parser: *Parser,
    raw: ArrayType(Kind),
    semantic: Semantic,
    source: []const u8,
    tokens: Tokens,
    tree: Tree,

    fn init(fixture: *Fixture) !void {
        const gpa = std.testing.allocator;

        try fixture.events.init(gpa, fixture_event_count_max);
        errdefer fixture.events.deinit(gpa);

        fixture.parser = try gpa.create(Parser);
        errdefer gpa.destroy(fixture.parser);

        fixture.raw = try .init(gpa, fixture_token_count_max);
        errdefer fixture.raw.deinit(gpa);

        try fixture.semantic.init(gpa, &limits_fixture);
        errdefer fixture.semantic.deinit(gpa);

        fixture.tokens = try .init(
            gpa,
            fixture_token_count_max,
        );

        errdefer fixture.tokens.deinit(gpa);

        fixture.tree = try .init(gpa, .{
            .diagnostic_count_max = fixture_error_count_max,
            .node_count_max = fixture_token_count_max,
        });
        fixture.source = "";

        assert(fixture.raw.capacity() == fixture.tokens.items.capacity());
        assert(fixture.semantic.count() == 0);
    }

    fn deinit(fixture: *Fixture) void {
        const gpa = std.testing.allocator;

        assert(fixture.raw.capacity() == fixture_token_count_max);
        assert(fixture.tokens.items.capacity() == fixture_token_count_max);

        fixture.tree.deinit(gpa);
        fixture.tokens.deinit(gpa);
        fixture.semantic.deinit(gpa);
        fixture.raw.deinit(gpa);
        gpa.destroy(fixture.parser);
        fixture.events.deinit(gpa);
        fixture.* = undefined;
    }

    fn build(fixture: *Fixture, source: []const u8) !void {
        assert(source.len > 0);
        assert(source.len < fixture_token_count_max);

        try fixture.build_with(source, &universe_test);
    }

    fn build_with(
        fixture: *Fixture,
        source: []const u8,
        universe: []const []const u8,
    ) !void {
        assert(source.len < fixture_token_count_max);
        assert(source.len > 0);
        assert(universe.len <= 128);

        fixture.source = source;

        fixture.tokens.clear();

        try lex(source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        const parsed = fixture.parser.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.events,
            &fixture.tree,
        );

        try std.testing.expectEqual(.complete, parsed);

        const built = fixture.semantic.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.tree,
            universe,
        );

        try std.testing.expectEqual(.complete, built);
    }

    fn binding_row(fixture: *const Fixture, index: u32, buffer: []u8) ![]const u8 {
        assert(index < none);

        const binding = fixture.semantic.at(index);

        assert(buffer.len == row_bytes_max);
        assert(binding.name.end() <= fixture.source.len);

        return std.mem.print(buffer, "{s} {s} scope {d} from {d}", .{
            title_of(Rules.BindingKind, binding.kind),
            binding.name.text(fixture.source),
            binding.scope,
            binding.from,
        });
    }

    fn reference_row(fixture: *const Fixture, index: u32, buffer: []u8) ![]const u8 {
        assert(index < none);

        const reference = fixture.semantic.reference_slice()[index];
        var bound: [row_bytes_max]u8 = undefined;

        assert(buffer.len == row_bytes_max);
        assert(reference.name.end() <= fixture.source.len);

        const resolution = switch (reference.resolution) {
            .bound => |binding| try std.mem.print(&bound, "Bound({d})", .{binding}),
            inline else => |_, tag| comptime camel_of(@tagName(tag)),
        };

        return std.mem.print(buffer, "{s} {s} {s} scope {d}{s}", .{
            reference.name.text(fixture.source),
            title_of(Rules.Namespace, reference.namespace),
            resolution,
            reference.scope,
            if (reference.context == .store) " store" else "",
        });
    }

    fn binding_matches(fixture: *const Fixture, pattern: *const Pattern) !u32 {
        var buffer: [row_bytes_max]u8 = undefined;
        var matched: u32 = 0;

        assert(pattern.prefix.len > 0);

        for (0..fixture.semantic.count()) |index| {
            const row = try fixture.binding_row(@intCast(index), &buffer);

            if (pattern.matches(row)) matched += 1;
        }

        assert(matched <= fixture.semantic.count());

        return matched;
    }

    fn reference_matches(fixture: *const Fixture, pattern: *const Pattern) !u32 {
        var buffer: [row_bytes_max]u8 = undefined;
        var matched: u32 = 0;
        const reference_count = fixture.semantic.reference_slice().len;

        assert(pattern.prefix.len > 0);

        for (0..reference_count) |index| {
            const row = try fixture.reference_row(@intCast(index), &buffer);

            if (pattern.matches(row)) matched += 1;
        }

        assert(matched <= reference_count);

        return matched;
    }
};

const Pattern = struct {
    contains: []const u8 = "",
    exact: bool = false,
    prefix: []const u8,
    suffix: []const u8 = "",

    fn matches(pattern: *const Pattern, row: []const u8) bool {
        assert(pattern.prefix.len > 0);
        assert(row.len > 0);

        if (pattern.exact) return std.mem.eql(u8, row, pattern.prefix);
        if (!std.mem.startsWith(u8, row, pattern.prefix)) return false;
        if (!std.mem.endsWith(u8, row, pattern.suffix)) return false;
        return std.mem.find(u8, row, pattern.contains) != null;
    }
};

const Events = EventsType(Kind);
const scope_depth_max: u32 = 1 << 17;
const stack_depth_max: u32 = 1 << 6;
const step_max: u32 = 1 << 18;
const type_declaration_count_max: u32 = 1 << 6;

const predeclared = std.StaticStringMap(void).initComptime(.{
    .{ "any", {} },
    .{ "append", {} },
    .{ "bool", {} },
    .{ "byte", {} },
    .{ "cap", {} },
    .{ "clear", {} },
    .{ "close", {} },
    .{ "comparable", {} },
    .{ "complex", {} },
    .{ "complex128", {} },
    .{ "complex64", {} },
    .{ "copy", {} },
    .{ "delete", {} },
    .{ "error", {} },
    .{ "false", {} },
    .{ "float32", {} },
    .{ "float64", {} },
    .{ "imag", {} },
    .{ "int", {} },
    .{ "int16", {} },
    .{ "int32", {} },
    .{ "int64", {} },
    .{ "int8", {} },
    .{ "iota", {} },
    .{ "len", {} },
    .{ "make", {} },
    .{ "max", {} },
    .{ "min", {} },
    .{ "new", {} },
    .{ "nil", {} },
    .{ "panic", {} },
    .{ "print", {} },
    .{ "println", {} },
    .{ "real", {} },
    .{ "recover", {} },
    .{ "rune", {} },
    .{ "string", {} },
    .{ "true", {} },
    .{ "uint", {} },
    .{ "uint16", {} },
    .{ "uint32", {} },
    .{ "uint64", {} },
    .{ "uint8", {} },
    .{ "uintptr", {} },
});

const fixture_error_count_max: u32 = 1 << 8;
const fixture_event_count_max: u32 = 1 << 16;
const fixture_token_count_max: u32 = 1 << 14;
const row_bytes_max = 128;

const limits_fixture: Semantic.Limits = .{
    .binding_count_max = 1 << 10,
    .fact_count_max = 1 << 10,
    .reference_count_max = 1 << 12,
    .scope_count_max = 1 << 10,
};

const universe_test = [_][]const u8{
    "any",
    "append",
    "bool",
    "error",
    "false",
    "int",
    "len",
    "make",
    "nil",
    "panic",
    "string",
    "true",
};

comptime {
    assert(scope_depth_max < step_max);
    assert(stack_depth_max < step_max);
}

pub fn omitted_position(query: *const OmittedQuery) ?OmittedPosition {
    assert(query.tree.count() <= std.math.maxInt(u32));
    assert(query.tokens.len == query.raw.len);

    const node = deepest_node_at(query.tree, query.tokens, query.offset) orelse return null;
    if (query.tree.kind_at(node) != .ident) return null;

    const parent = query.tree.parent_of(node) orelse return null;

    return switch (query.tree.kind_at(parent)) {
        .selector_expr => if (query.tree.child_first_of(parent) == node) null else .selector_name,
        .key_value_expr => keyed_literal_omitted(query, .{ .node = node, .pair = parent }),
        .field => struct_field_omitted(query, .{ .field = parent, .node = node }),
        else => null,
    };
}

fn deepest_node_at(tree: *const Tree, tokens: []const Token, offset: u32) ?u32 {
    assert(tree.count() <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(offset < none);

    if (tree.count() == 0) return null;

    const root_span = tree.at(0).span(Token, tokens);
    if (!root_span.contains(offset)) return null;

    var current: u32 = 0;

    for (0..tree.count()) |_| {
        var child = tree.child_first_of(current);
        var next: ?u32 = null;

        for (0..tree.count()) |_| {
            const held = child orelse break;
            const span = tree.at(held).span(Token, tokens);

            if (span.contains(offset)) {
                next = held;

                break;
            }

            child = tree.sibling_next_of(held);
        }

        current = next orelse return current;
    }

    return current;
}

fn keyed_literal_omitted(
    query: *const OmittedQuery,
    options: struct { node: u32, pair: u32 },
) ?OmittedPosition {
    assert(query.tree.kind_at(options.pair) == .key_value_expr);
    assert(query.tree.kind_at(options.node) == .ident);

    if (query.tree.child_first_of(options.pair) != options.node) return null;

    const view = View.init(query.tree, query.tokens, query.raw, options.pair);

    return switch (view.key_role(query.source)) {
        .expression => null,
        .field, .unknown => .keyed_literal_field,
        .named => if (named_literal_indexable(query, view)) null else .keyed_literal_field,
    };
}

fn named_literal_indexable(query: *const OmittedQuery, pair: View) bool {
    assert(pair.kind() == .key_value_expr);
    assert(query.tree.count() < none);

    const literal = pair.parent() orelse return false;
    const governing = literal.literal_type() orelse return false;
    const name = governing.type_origin().span().text(query.source);
    const offset = pair.span().offset;
    var indexable = false;

    for (0..query.tree.count()) |position| {
        const specification: u32 = @intCast(position);
        if (query.tree.kind_at(specification) != .type_spec) continue;

        const ident = query.tree.child_first_of(specification) orelse continue;
        if (query.tree.kind_at(ident) != .ident) continue;

        const declared = query.tree.at(ident).span(Token, query.tokens).text(query.source);
        if (!std.mem.eql(u8, declared, name)) continue;

        if (!type_specification_visible_at(query, .{
            .offset = offset,
            .specification = specification,
        })) continue;

        if (!type_specification_is_indexable(query, specification)) return false;

        indexable = true;
    }

    return indexable;
}

fn type_specification_visible_at(
    query: *const OmittedQuery,
    bounds: struct { offset: u32, specification: u32 },
) bool {
    assert(query.tree.kind_at(bounds.specification) == .type_spec);
    assert(bounds.offset <= query.source.len);

    const declaration = query.tree.parent_of(bounds.specification) orelse return true;
    const statement = query.tree.parent_of(declaration) orelse return true;
    if (query.tree.kind_at(statement) != .decl_stmt) return true;

    const block = query.tree.parent_of(statement) orelse return true;
    const start = query.tree.at(bounds.specification).span(Token, query.tokens).end();
    const stop = query.tree.at(block).span(Token, query.tokens).end();
    return bounds.offset >= start and bounds.offset < stop;
}

fn type_specification_is_indexable(query: *const OmittedQuery, node: u32) bool {
    assert(query.tree.kind_at(node) == .type_spec);
    assert(query.tokens.len == query.raw.len);

    const view = View.init(query.tree, query.tokens, query.raw, node);
    const specification = view.as_specification() orelse return false;
    const spelled = specification.type_spelled() orelse return false;

    return switch (spelled.kind()) {
        .array_type, .map_type => true,
        else => false,
    };
}

fn struct_field_omitted(
    query: *const OmittedQuery,
    options: struct { field: u32, node: u32 },
) ?OmittedPosition {
    assert(query.tree.kind_at(options.field) == .field);
    assert(query.tree.kind_at(options.node) == .ident);

    const list = query.tree.parent_of(options.field) orelse return null;
    if (query.tree.kind_at(list) != .field_list) return null;

    const owner = query.tree.parent_of(list) orelse return null;
    if (query.tree.kind_at(owner) != .struct_type) return null;

    var child = query.tree.child_first_of(options.field);
    var matched = false;

    for (0..query.tree.count()) |_| {
        const held = child orelse return null;
        if (query.tree.kind_at(held) != .ident) {
            return if (matched) .struct_field_name else null;
        }

        if (held == options.node) matched = true;

        child = query.tree.sibling_next_of(held);

        const after = significant_token_at(query.raw, query.tree.at(held).token_end);
        if (after >= query.raw.len) break;
        if (query.raw[after] != .comma) break;
    }

    const trailing = child orelse return null;
    if (query.tree.kind_at(trailing) == .basic_lit) return null;
    return if (matched) .struct_field_name else null;
}

fn significant_token_at(raw: []const Kind, from: u32) u32 {
    assert(from <= raw.len);

    var position = from;

    for (0..raw.len - from) |_| {
        if (position >= raw.len) break;

        const kind = raw[position];
        if (!is_layout_token(kind)) break;

        position += 1;
    }

    assert(position >= from);

    return position;
}

fn is_layout_token(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .comment, .newline => true,
        else => false,
    };
}

fn scope_kind_of(kind: Kind) ?Rules.ScopeKind {
    assert(kind.is_node());

    const scope_kind: ?Rules.ScopeKind = switch (kind) {
        .func_decl, .func_lit, .type_spec => .function,
        .block_stmt, .case_clause, .comm_clause, .for_stmt, .if_stmt => .block,
        .range_stmt, .select_stmt, .switch_stmt, .type_switch_stmt => .block,
        else => null,
    };

    if (kind == .func_lit) assert(scope_kind.? == .function);
    if (kind == .file) assert(scope_kind == null);

    return scope_kind;
}

fn package_of(source: []const u8, specifier: Span) Span {
    assert(source.len <= std.math.maxInt(u32));
    assert(specifier.end() <= source.len);

    const text = specifier.text(source);
    var start = segment_of(text);
    var end: u32 = specifier.length;

    if (start > 0) {
        if (versioned(text[start..])) {
            end = start - 1;
            start = segment_of(text[0..end]);
        }
    }

    assert(start <= end);
    assert(end <= text.len);

    return .{ .offset = specifier.offset + start, .length = end - start };
}

fn segment_of(path: []const u8) u32 {
    assert(path.len <= std.math.maxInt(u32));

    const slash = std.mem.findScalarLast(u8, path, '/');
    const start: u32 = if (slash) |index| @intCast(index + 1) else 0;

    assert(start <= path.len);
    if (start > 0) assert(path[start - 1] == '/');

    return start;
}

fn versioned(segment: []const u8) bool {
    if (segment.len < 2) return false;
    if (segment[0] != 'v') return false;

    for (segment[1..]) |byte| {
        if (!std.ascii.isDigit(byte)) return false;
    }

    assert(segment.len >= 2);
    assert(segment[0] == 'v');

    return true;
}

fn title_of(comptime Enum: type, value: Enum) []const u8 {
    comptime assert(@typeInfo(@TypeOf(value)) == .@"enum");

    if (Enum == Rules.BindingKind) {
        if (value == .variable) return "Var";
    }

    const title: []const u8 = switch (value) {
        inline else => |tag| comptime camel_of(@tagName(tag)),
    };

    assert(title.len > 0);
    assert(std.ascii.isUpper(title[0]));

    return title;
}

fn fixture_build(fixture: *Fixture, source: []const u8) !void {
    assert(source.len > 0);

    try fixture.init();
    errdefer fixture.deinit();

    try fixture.build(source);

    assert(fixture.semantic.scope_slice().len >= 2);
}

test "a short declaration reads the name that stood before it inside its own right hand side" {
    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source_short_shadow);
    defer fixture.deinit();

    const outer: Pattern = .{ .exact = true, .prefix = "key Value Bound(0) scope 4" };
    const inner: Pattern = .{ .exact = true, .prefix = "key Value Bound(2) scope 4" };

    try std.testing.expect(try fixture.reference_matches(&outer) > 0);
    try std.testing.expect(try fixture.reference_matches(&inner) > 0);
}

test "a short declaration of an existing name stores it without self-reading the first" {
    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source_short_again);
    defer fixture.deinit();

    const written: Pattern = .{ .prefix = "Short one " };
    const stored: Pattern = .{ .prefix = "one Value Bound(1) ", .suffix = " store" };
    const referred: Pattern = .{ .prefix = "one Value Bound(1) " };

    try std.testing.expectEqual(1, try fixture.binding_matches(&written));
    try std.testing.expectEqual(1, try fixture.reference_matches(&stored));
    try std.testing.expectEqual(2, try fixture.reference_matches(&referred));
}

test "a type parameter is read by the sibling that is written before the word declaring it" {
    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source_type_parameters);
    defer fixture.deinit();

    const written: Pattern = .{ .prefix = "TypeParameter K ", .suffix = " from 0" };
    const read: Pattern = .{ .prefix = "K Value Bound(" };

    try std.testing.expect(try fixture.binding_matches(&written) > 0);
    try std.testing.expect(try fixture.reference_matches(&read) > 0);
}

test "a dot import leaves an unresolved name a maybe rather than a mistake" {
    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source_dot_import);
    defer fixture.deinit();

    var dynamic = false;

    for (fixture.semantic.scope_slice()) |scope| dynamic = dynamic or scope.dynamic;

    const maybe: Pattern = .{ .prefix = "Pi Value Maybe " };

    try std.testing.expect(dynamic);
    try std.testing.expect(try fixture.reference_matches(&maybe) > 0);
}

test "a parameter and a result bind in the body rather than in the signature" {
    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source_signature);
    defer fixture.deinit();

    const expected = [_][]const u8{
        "Function run scope 0 from 16",
        "Parameter one scope 3 from 20",
        "Result two scope 3 from 30",
    };

    var buffer: [row_bytes_max]u8 = undefined;

    try std.testing.expectEqual(expected.len, fixture.semantic.count());

    for (expected, 0..) |row, index| {
        try std.testing.expectEqualStrings(row, try fixture.binding_row(@intCast(index), &buffer));
    }

    const read: Pattern = .{ .exact = true, .prefix = "one Value Bound(1) scope 3" };

    try std.testing.expect(try fixture.reference_matches(&read) > 0);
}

test "a method takes a space of its own and leaves the universe where it was" {
    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source_method);
    defer fixture.deinit();

    const method: Pattern = .{ .prefix = "Method string scope 0 " };
    const named: Pattern = .{ .prefix = "string" };
    const builtin: Pattern = .{ .contains = "Builtin", .prefix = "string" };

    try std.testing.expect(try fixture.binding_matches(&method) > 0);
    try std.testing.expect(try fixture.reference_matches(&named) > 0);

    try std.testing.expectEqual(
        try fixture.reference_matches(&named),
        try fixture.reference_matches(&builtin),
    );
}

test "a go binding kind maps onto the shared class" {
    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source_method);
    defer fixture.deinit();

    var receivers: u32 = 0;

    for (0..fixture.semantic.count()) |index| {
        const held = fixture.semantic.at(@intCast(index));
        if (held.kind != .receiver) continue;

        const row = fixture.semantic.row(@intCast(index));

        try std.testing.expectEqual(BindingClass.parameter, row.class);
        try std.testing.expectEqual(held.node, row.node);

        receivers += 1;
    }

    try std.testing.expectEqual(1, receivers);
    try std.testing.expectEqual(BindingClass.other, Rules.class_of(.label));
    try std.testing.expectEqual(ScopeClass.module, fixture.semantic.scope_row(1).class);
    try std.testing.expectEqual(0, fixture.semantic.scope_row(1).parent.?);
    try std.testing.expectEqual(null, fixture.semantic.scope_row(0).parent);
}

test "an import names its package by the last segment that is not a version" {
    const source = "example.com/mod/v2";
    const specifier: Span = .{ .offset = 0, .length = source.len };

    try std.testing.expectEqualStrings("mod", package_of(source, specifier).text(source));
    const bare: Span = .{ .offset = 0, .length = 1 };

    try std.testing.expectEqualStrings("v", package_of("v", bare).text("v"));
    try std.testing.expect(versioned("v10"));
    try std.testing.expect(!versioned("v"));
    try std.testing.expect(!versioned("vx1"));
}

test "a composite literal key reads the name it spells unless the literal is a struct" {
    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source_composite_keys);
    defer fixture.deinit();

    const key: Pattern = .{ .prefix = "key Value Bound(" };
    const count: Pattern = .{ .prefix = "count Value Bound(" };
    const first: Pattern = .{ .prefix = "first Value Bound(" };
    const host: Pattern = .{ .prefix = "Host " };

    try std.testing.expectEqual(6, try fixture.reference_matches(&key));
    try std.testing.expectEqual(4, try fixture.reference_matches(&count));
    try std.testing.expectEqual(1, try fixture.reference_matches(&first));
    try std.testing.expectEqual(0, try fixture.reference_matches(&host));
}

test "assignment targets and increment operands record stores while containers stay loads" {
    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source_stores);
    defer fixture.deinit();

    const x_store: Pattern = .{ .prefix = "x Value Bound(", .suffix = " store" };
    const y_store: Pattern = .{ .prefix = "y Value Bound(", .suffix = " store" };
    const z_store: Pattern = .{ .prefix = "z Value Bound(", .suffix = " store" };
    const a_store: Pattern = .{ .prefix = "a Value Bound(", .suffix = " store" };
    const i_store: Pattern = .{ .prefix = "i Value Bound(", .suffix = " store" };
    const p_store: Pattern = .{ .prefix = "p Value Bound(", .suffix = " store" };

    try std.testing.expectEqual(4, try fixture.reference_matches(&x_store));
    try std.testing.expectEqual(1, try fixture.reference_matches(&y_store));
    try std.testing.expectEqual(1, try fixture.reference_matches(&z_store));
    try std.testing.expectEqual(0, try fixture.reference_matches(&a_store));
    try std.testing.expectEqual(0, try fixture.reference_matches(&i_store));
    try std.testing.expectEqual(0, try fixture.reference_matches(&p_store));
}

test "a short declaration emits no self-reference on newly declared names" {
    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source_short_defs);
    defer fixture.deinit();

    const a_references: Pattern = .{ .prefix = "a Value Bound(" };
    const b_references: Pattern = .{ .prefix = "b Value Bound(" };
    const c_references: Pattern = .{ .prefix = "c Value Bound(" };
    const i_references: Pattern = .{ .prefix = "i Value Bound(" };
    const v_references: Pattern = .{ .prefix = "v Value Bound(" };
    const u_references: Pattern = .{ .prefix = "unused Value " };
    const error_stores: Pattern = .{ .prefix = "err Value Bound(", .suffix = " store" };

    try std.testing.expectEqual(2, try fixture.reference_matches(&a_references));
    try std.testing.expectEqual(1, try fixture.reference_matches(&b_references));
    try std.testing.expectEqual(2, try fixture.reference_matches(&c_references));
    try std.testing.expectEqual(1, try fixture.reference_matches(&i_references));
    try std.testing.expectEqual(1, try fixture.reference_matches(&v_references));
    try std.testing.expectEqual(0, try fixture.reference_matches(&u_references));
    try std.testing.expectEqual(1, try fixture.reference_matches(&error_stores));
}

test "predeclared go identifiers resolve as builtins with no external globals" {
    var fixture: Fixture = undefined;

    try fixture.init();
    defer fixture.deinit();

    try fixture.build_with(source_predeclared, &.{});

    var unresolved_count: u32 = 0;
    var builtin_count: u32 = 0;

    for (fixture.semantic.reference_slice()) |held| {
        if (held.resolution == .unresolved) unresolved_count += 1;
        if (held.resolution == .builtin) builtin_count += 1;
    }

    try std.testing.expectEqual(0, unresolved_count);
    try std.testing.expect(builtin_count >= 10);
}

test "omitted go name positions are classified and left out of bindings and references" {
    const source =
        \\package p
        \\
        \\type Embed struct{}
        \\
        \\type Holder struct {
        \\    Embed
        \\    first, second int
        \\}
        \\
        \\type Labels map[string]int
        \\
        \\func work(h Holder, key string, val int) int {
        \\    _ = Holder{first: val, second: h.first}
        \\    _ = Labels{key: val}
        \\    return h.second
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture_build(&fixture, source);
    defer fixture.deinit();

    const OmittedCase = struct {
        expected: OmittedPosition,
        marker: []const u8,
    };

    const omitted_cases = [_]OmittedCase{
        .{ .expected = .struct_field_name, .marker = "first, second" },
        .{ .expected = .struct_field_name, .marker = "second int" },
        .{ .expected = .keyed_literal_field, .marker = "first: val" },
        .{ .expected = .keyed_literal_field, .marker = "second: h.first" },
        .{ .expected = .selector_name, .marker = "first}" },
        .{ .expected = .selector_name, .marker = "second\n}" },
    };

    for (omitted_cases) |case| {
        const offset: u32 = @intCast(std.mem.find(u8, source, case.marker).?);

        try std.testing.expectEqual(
            @as(?OmittedPosition, case.expected),
            omitted_position(&.{
                .offset = offset,
                .raw = fixture.raw.const_slice(),
                .source = source,
                .tokens = fixture.tokens.slice(),
                .tree = &fixture.tree,
            }),
        );

        for (fixture.semantic.reference_slice()) |reference| {
            try std.testing.expect(reference.name.offset != offset);
        }

        for (fixture.semantic.binding_slice()) |binding| {
            try std.testing.expect(binding.name.offset != offset);
        }
    }

    const kept_markers = [_][]const u8{
        "Embed\n",
        "key: val",
        "h.first",
        "h.second",
    };

    for (kept_markers) |marker| {
        const offset: u32 = @intCast(std.mem.find(u8, source, marker).?);

        try std.testing.expectEqual(
            @as(?OmittedPosition, null),
            omitted_position(&.{
                .offset = offset,
                .raw = fixture.raw.const_slice(),
                .source = source,
                .tokens = fixture.tokens.slice(),
                .tree = &fixture.tree,
            }),
        );

        var found = false;

        for (fixture.semantic.reference_slice()) |reference| {
            if (reference.name.offset == offset) found = true;
        }

        try std.testing.expect(found);
    }
}

const source_stores =
    \\package p
    \\
    \\func f(a []int, i int, p *int, s struct{ f int }) int {
    \\    var x int
    \\    x = 2
    \\    x += 1
    \\    x++
    \\    (x)--
    \\    y, z := 1, 2
    \\    y, z = z, y
    \\    a[i] = 1
    \\    s.f = 1
    \\    *p = 1
    \\    return x + y + z
    \\}
    \\
;

const source_short_defs =
    \\package p
    \\
    \\func g() (int, error) { return 0, nil }
    \\
    \\func f(xs []int) int {
    \\    unused := 1
    \\    a, err := g()
    \\    b, err := g()
    \\    for i, v := range xs {
    \\        _ = i
    \\        _ = v
    \\    }
    \\    if c := a; c > 0 {
    \\        return c
    \\    }
    \\    _ = err
    \\    return a + b
    \\}
    \\
;

const source_predeclared =
    \\package p
    \\
    \\func g(s []byte, x any) (int, error) {
    \\    _ = append(s, byte(len(s)))
    \\    _ = cap(s)
    \\    _ = max(1, min(2, 3))
    \\    _ = true
    \\    _ = false
    \\    _ = iota
    \\    _ = string(s)
    \\    _ = rune(0)
    \\    _ = uintptr(0)
    \\    return 0, nil
    \\}
    \\
;

const source_composite_keys =
    \\package p
    \\
    \\import "net/url"
    \\
    \\type labels map[string]int
    \\
    \\type options struct{ count int }
    \\
    \\func run(count int, key string) {
    \\    const first = 0
    \\    _ = map[string]int{key: count}
    \\    _ = labels{key: count}
    \\    _ = url.Values{key: nil}
    \\    _ = url.URL{Host: key}
    \\    _ = options{count: count}
    \\    _ = []*options{{count: count}}
    \\    _ = map[string][]int{"a": {first: 1}}
    \\}
    \\
    \\func shadow(key string) {
    \\    type labels struct{ key string }
    \\    _ = labels{key: key}
    \\}
    \\
    \\func local(key string) {
    \\    type names map[string]bool
    \\    _ = names{key: true}
    \\}
    \\
;

const source_dot_import =
    "package p\n\nimport (\n\t. \"math\"\n)\n\nfunc run() float64 {\n\treturn Pi\n}\n";

const source_method = "package p\n\ntype Directive struct{}\n\n" ++
    "func (d Directive) string() string {\n\treturn \"a\"\n}\n\n" ++
    "func use() string {\n\treturn string(nil)\n}\n";

const source_short_again = "package p\n\nfunc run() (int, int) {\n\tone, two := 1, 2\n" ++
    "\tone, three := 3, 4\n\treturn two + three - one\n}\n";

const source_short_shadow =
    "package p\n\ntype key struct{}\n\nfunc run() {\n\tkey := make(key)\n\t_ = key\n}\n";

const source_signature =
    "package p\n\nfunc run(one int) (two int) {\n\ttwo = one\n\n\treturn two\n}\n";

const source_type_parameters = "package p\n\n" ++
    "func run[Map ~map[K]V, K comparable, V any](held Map) {\n\t_ = held\n}\n";

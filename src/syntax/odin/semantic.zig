const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const BindingClass = @import("../semantic.zig").BindingClass;
const ChainPairType = @import("../semantic.zig").ChainPairType;
const EventsType = @import("../tree.zig").EventsType;
const Fact = @import("../fact.zig").Fact;
const Kind = @import("kind.zig").Kind;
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
const assignment_of = @import("expression.zig").assignment_of;
const camel_of = @import("../category.zig").camel_of;
const lex = @import("lex.zig").lex;
const none = @import("../semantic.zig").none;
const raw_of = @import("../raw.zig").raw_of;
const walk = @import("../tree.zig").walk;
const Tree = TreeType(Kind);
const Context = @import("../semantic.zig").Context;
const Limits = @import("../semantic.zig").Limits;
const Lookup = @import("../semantic.zig").Lookup;
const Reference = Semantic.Reference;
const Resolution = @import("../semantic.zig").Resolution;
pub const Semantic = SemanticType(Rules);
const scope_depth_max = @import("../tree.zig").frame_depth_max;

pub const OmittedPosition = enum {
    attribute_or_package,
    implicit_selector,
    member_access,
    named_argument,
    polymorphic_argument,
    struct_literal_field,
};

pub const OmittedQuery = struct {
    offset: u32,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
};

const Arm = struct {
    block: Range,
    chain: Range,
    outer: u32,
};

const Range = struct {
    end: u32,
    start: u32,

    fn holds(range: Range, offset: u32) bool {
        assert(range.start <= range.end);
        assert(offset != none);

        return range.start <= offset and offset < range.end;
    }
};

const Assigned = struct { node: u32, operator: ?u32 };

const Brought = union(enum) {
    absent,
    field: u32,
    open,
};

const Listed = struct { end: u32, node: u32 };

const Sought = struct {
    name: []const u8,
    offset: u32,
    scope: u32,
    source: []const u8,
};

const Using = struct {
    arm: u32,
    from: u32,
    is_carried: bool,
    is_declared: bool,
    node: u32,
    offset: u32,
    previous: u32,
    scope: u32,
    target: u32,
};

const Rules = struct {
    pub const BindingExtension = void;
    pub const ReferenceExtension = void;

    pub const Absence = struct {
        dynamic: bool,
        open: bool,
        options: *const Options,
    };

    pub const ScopeExtension = struct {
        procedure: u32,
        using_count: u32,
        using_last: u32,
    };

    pub const Extension = struct {
        arm_count: u32,
        arms: []Arm,
        homes: []u32,
        using_count: u32,
        usings: []Using,
        values: []u32,

        pub fn init(
            extension: *Extension,
            gpa: std.mem.Allocator,
            limits: *const Limits,
        ) std.mem.Allocator.Error!void {
            assert(limits.binding_count_max > 0);
            assert(limits.scope_count_max > 0);

            const arms = try StaticAllocator.reserve(Arm, gpa, limits.scope_count_max);
            errdefer StaticAllocator.release(Arm, gpa, arms);

            const homes = try StaticAllocator.reserve(u32, gpa, limits.binding_count_max);
            errdefer StaticAllocator.release(u32, gpa, homes);

            const usings = try StaticAllocator.reserve(Using, gpa, limits.scope_count_max);
            errdefer StaticAllocator.release(Using, gpa, usings);

            const values = try StaticAllocator.reserve(u32, gpa, limits.binding_count_max);

            assert(homes.len == values.len);

            extension.* = .{
                .arm_count = 0,
                .arms = arms,
                .homes = homes,
                .using_count = 0,
                .usings = usings,
                .values = values,
            };
        }

        pub fn deinit(extension: *Extension, gpa: std.mem.Allocator) void {
            assert(extension.arms.len > 0);
            assert(extension.homes.len > 0);

            StaticAllocator.release(u32, gpa, extension.values);
            StaticAllocator.release(Using, gpa, extension.usings);
            StaticAllocator.release(u32, gpa, extension.homes);
            StaticAllocator.release(Arm, gpa, extension.arms);
            extension.* = undefined;
        }

        pub fn clear(extension: *Extension) void {
            assert(extension.arm_count <= extension.arms.len);
            assert(extension.homes.len > 0);

            extension.arm_count = 0;
            extension.using_count = 0;
        }

        fn excludes(
            extension: *const Extension,
            use: struct { home: u32, offset: u32 },
        ) bool {
            assert(use.home == none or use.home < extension.arm_count);
            assert(use.offset != none);

            var index = use.home;

            for (0..extension.arm_count + 1) |_| {
                if (index == none) return false;

                const arm = &extension.arms[index];

                assert(arm.outer == none or arm.outer < index);

                if (arm.block.holds(use.offset)) return false;
                if (arm.chain.holds(use.offset)) return true;

                index = arm.outer;
            }

            return false;
        }
    };

    pub const BindingKind = enum {
        @"const",
        field,
        import,
        label,
        member,
        parameter,
        procedure,
        result,
        type,
        variable,

        pub fn annotated(kind: BindingKind) bool {
            const result = switch (kind) {
                .field, .parameter => true,
                else => false,
            };

            if (result) assert(kind.hoists());
            if (kind == .variable) assert(!result);

            return result;
        }

        pub fn hoists(kind: BindingKind) bool {
            const result = kind != .variable;

            if (!result) assert(kind.namespace() == .value);
            if (kind == .label) assert(result);

            return result;
        }

        pub fn namespace(kind: BindingKind) Namespace {
            const held: Namespace = if (kind == .label) .label else .value;

            if (held == .label) assert(kind == .label);
            if (kind == .variable) assert(held == .value);

            return held;
        }
    };

    pub const Namespace = enum {
        label,
        value,
    };

    pub const Options = struct {
        globals: []const []const u8,
    };

    pub const ScopeKind = enum {
        block,
        file,
        item,
        procedure,

        pub fn is_ordered(kind: ScopeKind) bool {
            const result = switch (kind) {
                .block, .procedure => true,
                .file, .item => false,
            };

            if (kind == .file) assert(!result);
            if (kind == .procedure) assert(result);

            return result;
        }
    };

    pub const pick: Pick = .newest;
    pub const scopes_in_walk_order: bool = true;

    pub fn absent(
        semantic: *const Semantic,
        source: []const u8,
        reference: *const Reference,
        absence: *const Absence,
    ) Resolution {
        assert(reference.resolution == .unresolved);
        assert(reference.name.end() <= source.len);

        const name = reference.name.text(source);

        if (is_builtin(name, absence.options)) {
            if (!absence.open) return .builtin;

            const is_field = names_brought_field(semantic, &.{
                .name = name,
                .offset = reference.name.offset,
                .scope = reference.scope,
                .source = source,
            });

            return if (is_field) .maybe else .builtin;
        }

        return fallback(reference, absence.dynamic);
    }

    pub fn after_resolve(
        semantic: *const Semantic,
        source: []const u8,
        options: *const Options,
    ) void {
        assert(semantic.scope_count() >= 1);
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
        assert(universe.len <= std.math.maxInt(u32));

        semantic.clear();
        semantic.scope_root(.file, 0, .{
            .procedure = 0,
            .using_count = 0,
            .using_last = none,
        });

        var builder: Builder = .{
            .arm = none,
            .arm_skipped = 0,
            .assigned = .{ .node = none, .operator = null },
            .depth = 0,
            .listed = .{ .end = 0, .node = none },
            .outcome = .complete,
            .raw = raw,
            .semantic = semantic,
            .source = source,
            .stack = @splat(0),
            .tokens = tokens,
            .tree = tree,
            .type_declaration_count = 0,
            .type_declaration_overflow = false,
            .type_declarations = undefined,
        };

        builder.type_declarations_collect();
        builder.collect();
        builder.usings_settle();
        semantic.resolve(source, &.{ .globals = universe });

        assert(semantic.scope_count() >= 1);
        assert(semantic.scope_at(0).kind == .file);
        assert(semantic.scope_at(0).parent == none);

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
            .field, .member => .field,
            .import => .import,
            .label => .other,
            .parameter => .parameter,
            .procedure => .function,
            .result, .variable => .local,
            .type => .type,
        };

        if (kind == .label) assert(class == .other);
        if (kind == .member) assert(class == .field);

        return class;
    }

    pub fn crosses(scope: ScopeKind) bool {
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

        return false;
    }

    pub fn fallback(reference: *const Reference, dynamic_seen: bool) Resolution {
        assert(reference.resolution == .unresolved);

        if (dynamic_seen) return .maybe;
        return .unresolved;
    }

    pub fn hides(
        semantic: *const Semantic,
        source: []const u8,
        reference: *const Reference,
        wanted: Namespace,
        scope: u32,
    ) bool {
        assert(scope < semantic.scope_count());
        assert(reference.name.end() <= source.len);

        if (wanted == .label) return false;
        if (!semantic.scope_at(scope).dynamic) return false;

        const held = brought_into(semantic, scope, &.{
            .name = reference.name.text(source),
            .offset = reference.name.offset,
            .scope = reference.scope,
            .source = source,
        });

        return held != .absent;
    }

    pub fn is_builtin(name: []const u8, options: *const Options) bool {
        assert(name.len > 0);
        assert(options.globals.len <= std.math.maxInt(u32));

        if (predeclared.has(name)) return true;

        for (options.globals) |builtin| {
            if (std.mem.eql(u8, builtin, name)) return true;
        }

        return false;
    }

    pub fn lands(kind: BindingKind, scope: ScopeKind) bool {
        assert(@backingInt(kind) < @typeInfo(BindingKind).@"enum".field_names.len);
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

        return true;
    }

    pub fn namespace_of(kind: BindingKind) Namespace {
        return kind.namespace();
    }

    pub fn retry_namespace(reference: *const Reference) ?Namespace {
        assert(reference.scope != none);

        return null;
    }

    pub fn scope_class_of(kind: ScopeKind) ScopeClass {
        const class: ScopeClass = switch (kind) {
            .block => .block,
            .file => .module,
            .item => .other,
            .procedure => .function,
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

    pub fn visible_in(
        semantic: *const Semantic,
        index: u32,
        held: *const Semantic.Binding,
        reference: *const Reference,
        scope: ScopeKind,
        position: Position,
    ) bool {
        assert(index < semantic.count());
        assert(reference.scope != none);
        assert(!position.redirected);
        assert(@backingInt(scope) < @typeInfo(ScopeKind).@"enum".field_names.len);

        const offset = reference.name.offset;

        if (held.name.offset == offset) return true;
        if (held.from > offset) return false;
        const home = semantic.extension.homes[index];
        return !semantic.extension.excludes(.{ .home = home, .offset = offset });
    }
};

const Builder = struct {
    arm: u32,
    arm_skipped: u32,
    assigned: Assigned,
    depth: u32,
    listed: Listed,
    outcome: Structure,
    raw: []const Kind,
    semantic: *Semantic,
    source: []const u8,
    stack: [scope_depth_max]u32,
    tokens: []const Token,
    tree: *const Tree,
    type_declaration_count: u32,
    type_declaration_overflow: bool,
    type_declarations: [type_declaration_count_max]TypeDeclaration,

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

    fn type_declarations_collect(builder: *Builder) void {
        assert(builder.type_declaration_count == 0);
        assert(builder.tree.count() < none);

        for (0..builder.tree.count()) |position| {
            const node: u32 = @intCast(position);
            if (builder.tree.kind_at(node) != .const_declaration) continue;

            const declaration = builder.type_declaration_of(node) orelse continue;
            if (!declaration.indexable) continue;

            builder.type_declaration_append(declaration);
        }

        const indexable_count = builder.type_declaration_count;
        if (indexable_count == 0) return;

        for (0..builder.tree.count()) |position| {
            const node: u32 = @intCast(position);
            if (!declares_a_type(builder.tree.kind_at(node))) continue;

            const declaration = builder.type_declaration_of(node) orelse continue;
            if (declaration.indexable) continue;
            if (!builder.indexable_named(declaration.name, indexable_count)) continue;

            builder.type_declaration_append(declaration);
        }
    }

    fn type_declaration_of(builder: *const Builder, node: u32) ?TypeDeclaration {
        assert(declares_a_type(builder.kind_of(node)));

        const name = builder.child_of(node, .identifier_node) orelse return null;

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
        assert(node < builder.tree.count());

        if (builder.kind_of(node) != .const_declaration) return false;

        var spelled = builder.child_last(node) orelse return false;

        for (0..indexable_wrapping_max) |_| {
            switch (builder.kind_of(spelled)) {
                .array_type, .map_type => return true,
                .distinct_type, .type => {},
                else => return false,
            }

            spelled = builder.tree.child_first_of(spelled) orelse return false;
        }

        return false;
    }

    fn visible_from(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());

        const whole = Span.between(.{ .start = 0, .stop = @intCast(builder.source.len) });
        const parent = builder.parent_of(node) orelse return whole;

        if (builder.kind_of(parent) == .source_file) return whole;
        return Span.between(.{
            .start = builder.span_of(node).offset,
            .stop = builder.end_of(parent),
        });
    }

    fn scope_current(builder: *const Builder) u32 {
        assert(builder.depth > 0);
        assert(builder.depth <= scope_depth_max);

        const scope = builder.stack[builder.depth - 1];

        assert(scope < builder.semantic.scope_count());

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

    fn child_of(builder: *const Builder, node: u32, kind: Kind) ?u32 {
        assert(node < builder.tree.count());
        assert(kind.is_node());

        var held = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse return null;
            if (builder.kind_of(child) == kind) return child;
        }

        return null;
    }

    fn child_last(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        var held = builder.children(node);
        var last: ?u32 = null;

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;

            last = child;
        }

        if (last) |child| assert(child > node);

        return last;
    }

    fn leads(builder: *const Builder, options: struct { node: u32, parent: u32 }) bool {
        assert(options.parent < builder.tree.count());
        assert(options.node < builder.tree.count());

        const child = builder.tree.child_first_of(options.parent) orelse return false;
        return child == options.node;
    }

    fn parent_of(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        const parent = builder.tree.parent_of(node);

        if (parent) |above| assert(above < node);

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

    fn operator_of(builder: *Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        if (builder.assigned.node == node) return builder.assigned.operator;

        const operator = builder.operator_scan(node);

        builder.assigned = .{ .node = node, .operator = operator };

        if (operator) |position| assert(position < builder.tree.at(node).token_end);

        return operator;
    }

    fn operator_scan(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        const held = builder.tree.at(node);
        const statement = builder.kind_of(node);
        var position = held.token_start;
        var child = builder.tree.child_first_of(node);

        assert(held.token_end <= builder.raw.len);
        assert(statement == .assignment_statement or statement == .update_statement);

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

            if (assignment_of(builder.raw[position]) == statement) return position;

            position += 1;
        }

        return null;
    }

    fn listed_end(builder: *Builder, node: u32) u32 {
        assert(node < builder.tree.count());

        if (builder.listed.node == node) return builder.listed.end;

        const end = switch (builder.kind_of(node)) {
            .const_declaration,
            .const_type_declaration,
            .var_declaration,
            .variable_declaration,
            => builder.leading_end(node),
            .asm_specification,
            .default_parameter,
            .field,
            .parameter,
            .struct_member,
            => builder.group_end(node),
            else => unreachable,
        };

        assert(end >= builder.tree.at(node).token_start);

        builder.listed = .{ .end = end, .node = node };

        return end;
    }

    fn leading_end(builder: *const Builder, node: u32) u32 {
        assert(node < builder.tree.count());

        var end = builder.tree.at(node).token_start;
        var held = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;

            switch (builder.kind_of(child)) {
                .attributes, .tag => continue,
                .identifier_node => {},
                else => break,
            }

            end = builder.tree.at(child).token_end;
            if (!builder.followed_by(child, .comma)) break;
        }

        assert(end <= builder.tree.at(node).token_end);

        return end;
    }

    fn group_end(builder: *const Builder, node: u32) u32 {
        assert(node < builder.tree.count());

        const group = builder.tree.at(node);

        if (builder.kind_of(node) == .struct_member) {
            if (builder.token_of(node, .colon) == null) return group.token_start;
        }

        const assigned = builder.token_of(node, .colon_equal) orelse
            builder.token_of(node, .equal) orelse group.token_end;

        var end = group.token_start;
        var held = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.kind_of(child) == .tag) continue;
            if (builder.kind_of(child) != .identifier_node) break;
            if (builder.tree.at(child).token_start > assigned) break;

            end = builder.tree.at(child).token_end;
        }

        assert(end <= group.token_end);

        return end;
    }

    fn opens(builder: *const Builder, node: u32) ?Rules.ScopeKind {
        assert(node < builder.tree.count());

        const kind = builder.kind_of(node);

        if (kind == .block) {
            if (builder.block_transparent(node)) return null;
        }

        const scope_kind = scope_kind_of(kind);

        if (kind == .foreign_block) assert(scope_kind == null);
        if (kind == .when_statement) assert(scope_kind == null);

        return scope_kind;
    }

    fn block_transparent(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .block);

        const parent = builder.parent_of(node) orelse return false;

        return switch (builder.kind_of(parent)) {
            .else_when_clause, .foreign_block, .when_statement => true,
            .else_clause => builder.kind_of(builder.parent_of(parent)) == .when_statement,
            else => false,
        };
    }

    fn enter(builder: *Builder, node: u32) void {
        assert(node < none);

        const kind = builder.kind_of(node);

        if (builder.is_arm(node)) builder.arm_open(node);

        builder.before(node, kind);

        if (builder.opens(node)) |held| builder.open(node, held);

        builder.after(node, kind);

        assert(builder.depth > 0);
    }

    fn leave(builder: *Builder, node: u32) void {
        assert(builder.depth > 0);
        assert(node < none);

        if (builder.is_arm(node)) builder.arm_close();
        if (builder.opens(node) == null) return;

        if (builder.depth > 1) builder.depth -= 1;

        assert(builder.depth >= 1);
    }

    fn is_arm(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());
        assert(builder.depth > 0);

        const parent = builder.parent_of(node) orelse return false;

        const is_branch = switch (builder.kind_of(parent)) {
            .else_when_clause, .when_statement => true,
            .else_clause => builder.kind_of(builder.parent_of(parent)) == .when_statement,
            else => false,
        };

        if (!is_branch) return false;
        if (builder.kind_of(node) == .block) return true;
        return builder.preceded_by(node, .do_keyword);
    }

    fn arm_open(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(node > 0);

        const extension = &builder.semantic.extension;
        const parent = builder.parent_of(node).?;

        const chain = switch (builder.kind_of(parent)) {
            .when_statement => parent,
            else => builder.parent_of(parent).?,
        };

        assert(builder.kind_of(chain) == .when_statement);

        if (extension.arm_count == extension.arms.len) {
            if (builder.outcome == .complete) builder.outcome = .{ .truncated = .scopes };

            builder.arm_skipped += 1;

            return;
        }

        extension.arms[extension.arm_count] = .{
            .block = builder.range_of(node),
            .chain = builder.range_of(chain),
            .outer = builder.arm,
        };
        builder.arm = extension.arm_count;
        extension.arm_count += 1;
    }

    fn arm_close(builder: *Builder) void {
        assert(builder.arm != none or builder.arm_skipped > 0);

        if (builder.arm_skipped > 0) {
            builder.arm_skipped -= 1;

            return;
        }

        assert(builder.arm < builder.semantic.extension.arm_count);

        builder.arm = builder.semantic.extension.arms[builder.arm].outer;
    }

    fn range_of(builder: *const Builder, node: u32) Range {
        assert(node < builder.tree.count());

        const span = builder.span_of(node);

        assert(span.end() <= builder.source.len);

        return .{ .end = span.end(), .start = span.offset };
    }

    fn open(builder: *Builder, node: u32, kind: Rules.ScopeKind) void {
        assert(node < none);
        assert(scope_kind_of(builder.kind_of(node)) == kind);

        const parent = builder.scope_current();
        const semantic = builder.semantic;

        const procedure = if (kind == .procedure)
            semantic.scope_count()
        else
            semantic.scope_at(parent).extension.procedure;

        const index = semantic.scope_open(
            .{
                .node = node,
                .parent = parent,
            },
            kind,
            .{ .procedure = procedure, .using_count = 0, .using_last = none },
        ) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .scopes };

                return;
            },
        };

        assert(parent < index);

        if (builder.depth >= scope_depth_max) {
            builder.outcome = .too_deep;

            return;
        }

        builder.stack[builder.depth] = index;
        builder.depth += 1;

        assert(builder.scope_current() == index);
        assert(builder.semantic.scope_at(index).parent == parent);
    }

    fn before(builder: *Builder, node: u32, kind: Kind) void {
        assert(node < builder.tree.count());
        assert(kind.is_node());

        switch (kind) {
            .assignment_statement => builder.short_declare(node),
            .bit_field_declaration => builder.declaration_record(node, .type),
            .const_declaration => builder.names_declare(node, .{ .from = 0, .kind = .@"const" }),
            .const_type_declaration => builder.names_declare(node, .{
                .from = 0,
                .kind = builder.typed_constant_kind(node),
            }),
            .enum_declaration => builder.declaration_record(node, .type),
            .import_declaration => builder.import_declare(node),
            .label_statement => builder.declaration_record(node, .label),
            .overloaded_procedure_declaration => builder.declaration_record(node, .procedure),
            .procedure_declaration => builder.declaration_record(node, .procedure),
            .struct_declaration => builder.declaration_record(node, .type),
            .union_declaration => builder.declaration_record(node, .type),
            .using_statement => builder.using_declare(node),
            .var_declaration, .variable_declaration => builder.names_declare(node, .{
                .from = builder.end_of(node),
                .kind = .variable,
            }),
            else => {},
        }
    }

    fn after(builder: *Builder, node: u32, kind: Kind) void {
        assert(node < builder.tree.count());
        assert(kind.is_node());

        switch (kind) {
            .array_type => builder.array_poly_declare(node),
            .asm_specification => builder.specification_declare(node),
            .constant_type => builder.constant_type_declare(node),
            .default_parameter => builder.group_declare(node, .parameter),
            .enum_declaration, .enum_type => builder.members_declare(node),
            .field => builder.group_declare(node, .field),
            .for_statement => builder.iteration_declare(node),
            .identifier_node => builder.name_refer(node),
            .parameter => builder.parameter_declare(node),
            .polymorphic_parameters => builder.poly_parameters_declare(node),
            .struct_member => builder.member_declare(node),
            .switch_statement => builder.switch_declare(node),
            .tuple_type => builder.tuple_results_declare(node),
            else => {},
        }
    }

    fn declaration_record(builder: *Builder, node: u32, kind: Rules.BindingKind) void {
        assert(kind.hoists());
        assert(!kind.annotated());
        assert(node < none);

        const held = builder.child_of(node, .identifier_node) orelse return;

        assert(held > node);

        _ = builder.record(&.{
            .from = 0,
            .kind = kind,
            .name = builder.span_of(held),
            .node = held,
        });
    }

    fn specification_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .asm_specification);
        assert(node < builder.tree.count());

        if (!builder.specification_scratch(node)) return;

        builder.group_declare(node, .parameter);
    }

    fn specification_scratch(builder: *const Builder, node: u32) bool {
        assert(builder.kind_of(node) == .asm_specification);
        assert(node < builder.tree.count());

        if (builder.token_of(node, .arrow) != null) return false;
        return builder.token_of(node, .colon) != null;
    }

    fn member_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .struct_member);
        assert(node < builder.tree.count());

        if (builder.token_of(node, .colon) == null) return;

        builder.group_declare(node, .field);
    }

    fn group_declare(builder: *Builder, node: u32, kind: Rules.BindingKind) void {
        assert(kind.annotated());
        assert(node < builder.tree.count());

        builder.names_declare(node, .{ .from = builder.end_of(node), .kind = kind });

        if (builder.leads_with_using(node)) builder.using_annotated(node);
    }

    fn leads_with_using(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const start = builder.tree.at(node).token_start;
        const name = builder.child_of(node, .identifier_node) orelse return false;
        const end = builder.tree.at(name).token_start;

        assert(start <= end);

        return std.mem.findScalar(Kind, builder.raw[start..end], .using_keyword) != null;
    }

    fn using_annotated(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());
        assert(builder.leads_with_using(node));

        const scope = builder.scope_current();
        const is_item = builder.semantic.scope_at(scope).kind == .item;

        if (!is_item) builder.semantic.scope_mark_dynamic(scope);

        const from = if (is_item) builder.end_of(node) else builder.body_start(scope);
        const typed = builder.child_of(node, .type) orelse builder.value_first(node) orelse none;

        builder.using_record(&.{
            .from = from,
            .is_declared = true,
            .node = typed,
        });
    }

    fn body_start(builder: *const Builder, scope: u32) u32 {
        assert(scope < builder.semantic.scope_count());

        const opened = builder.semantic.scope_at(scope).node;

        const from = if (builder.child_of(opened, .block)) |body|
            builder.span_of(body).offset
        else
            builder.end_of(opened);

        assert(from <= builder.source.len);

        return from;
    }

    fn value_first(builder: *Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        var values = builder.values_from(.{ .node = node, .position = builder.listed_end(node) });
        const value = builder.value_next(&values);
        return if (value == none) null else value;
    }

    fn members_declare(builder: *Builder, node: u32) void {
        assert(node < builder.tree.count());

        const kind = builder.kind_of(node);

        assert(kind == .enum_declaration or kind == .enum_type);

        const declared = if (kind == .enum_declaration)
            builder.child_of(node, .identifier_node) orelse none
        else
            none;

        var held = builder.children(node);

        assert(declared == none or declared > node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (child == declared) continue;
            if (builder.kind_of(child) != .identifier_node) continue;
            if (builder.preceded_by(child, .equal)) continue;

            _ = builder.record(&.{
                .from = 0,
                .kind = .member,
                .name = builder.span_of(child),
                .node = child,
            });
        }
    }

    fn tuple_results_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .tuple_type);
        assert(node < builder.tree.count());

        var held = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;

            const ident = switch (builder.kind_of(child)) {
                .identifier_node => child,
                .default_type, .named_type => builder.child_of(child, .identifier_node) orelse
                    continue,
                else => continue,
            };

            assert(ident > node);

            _ = builder.record(&.{
                .from = 0,
                .kind = .result,
                .name = builder.span_of(ident),
                .node = ident,
            });
        }
    }

    fn constant_type_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .constant_type);
        assert(node < builder.tree.count());

        const ident = builder.constant_type_name(node) orelse return;

        builder.poly_record(ident);
    }

    fn array_poly_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .array_type);
        assert(node < builder.tree.count());

        const ident = builder.array_poly_name(node) orelse return;

        builder.poly_record(ident);
    }

    fn parameter_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .parameter);
        assert(node < builder.tree.count());

        builder.group_declare(node, .parameter);

        const ident = builder.parameter_poly_name(node) orelse return;

        builder.poly_record(ident);
    }

    fn poly_parameters_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .polymorphic_parameters);
        assert(node < builder.tree.count());

        var held = builder.children(node);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.kind_of(child) != .identifier_node) continue;
            if (builder.preceded_by(child, .equal)) continue;
            if (builder.preceded_by(child, .colon_equal)) continue;

            _ = builder.record(&.{
                .from = builder.end_of(child),
                .kind = .parameter,
                .name = builder.span_of(child),
                .node = child,
            });
        }
    }

    fn poly_record(builder: *Builder, ident: u32) void {
        assert(ident < builder.tree.count());
        assert(builder.kind_of(ident) == .identifier_node);

        _ = builder.record_in(builder.poly_scope(), &.{
            .from = builder.end_of(ident),
            .kind = .parameter,
            .name = builder.span_of(ident),
            .node = ident,
        });
    }

    fn poly_scope(builder: *const Builder) u32 {
        assert(builder.depth > 0);
        assert(builder.depth <= scope_depth_max);

        var index = builder.depth - 1;
        var scope = builder.stack[index];

        if (builder.semantic.scope_at(scope).kind != .procedure) return scope;

        for (0..builder.depth) |_| {
            if (index == 0) break;

            const above = builder.stack[index - 1];
            if (builder.semantic.scope_at(above).kind != .procedure) break;

            index -= 1;
            scope = above;
        }

        assert(scope < builder.semantic.scope_count());

        return scope;
    }

    fn constant_type_name(builder: *const Builder, node: u32) ?u32 {
        assert(builder.kind_of(node) == .constant_type);
        assert(node < builder.tree.count());

        const first = builder.tree.child_first_of(node) orelse return null;
        if (builder.kind_of(first) == .identifier_node) return first;
        if (builder.kind_of(first) != .type) return null;

        const inner = builder.tree.child_first_of(first) orelse return null;
        if (builder.kind_of(inner) == .identifier_node) return inner;
        if (builder.kind_of(inner) != .specialized_type) return null;

        const base = builder.tree.child_first_of(inner) orelse return null;
        if (builder.kind_of(base) != .type) return null;

        const ident = builder.tree.child_first_of(base) orelse return null;
        if (builder.kind_of(ident) != .identifier_node) return null;
        return ident;
    }

    fn array_poly_name(builder: *const Builder, node: u32) ?u32 {
        assert(builder.kind_of(node) == .array_type);
        assert(node < builder.tree.count());

        const dollar = builder.token_of(node, .dollar) orelse return null;
        const first = builder.tree.child_first_of(node) orelse return null;
        if (builder.kind_of(first) != .identifier_node) return null;
        if (builder.tree.at(first).token_start < dollar) return null;
        return first;
    }

    fn parameter_poly_name(builder: *const Builder, node: u32) ?u32 {
        assert(builder.kind_of(node) == .parameter);
        assert(node < builder.tree.count());

        if (builder.token_of(node, .dollar) == null) return null;
        if (builder.token_of(node, .colon) != null) return null;

        const typed = builder.child_of(node, .type) orelse return null;
        const ident = builder.tree.child_first_of(typed) orelse return null;
        if (builder.kind_of(ident) != .identifier_node) return null;
        return ident;
    }

    fn names_declare(
        builder: *Builder,
        node: u32,
        options: struct { from: u32, kind: Rules.BindingKind },
    ) void {
        assert(node < builder.tree.count());
        assert(options.from <= builder.source.len);

        const end = builder.listed_end(node);
        var held = builder.children(node);
        var values = builder.values_from(.{ .node = node, .position = end });

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.tree.at(child).token_start >= end) break;
            if (builder.kind_of(child) != .identifier_node) continue;

            _ = builder.record(&.{
                .from = options.from,
                .kind = options.kind,
                .name = builder.span_of(child),
                .node = child,
                .value = builder.value_next(&values),
            });
        }
    }

    fn value_next(builder: *const Builder, values: *Children) u32 {
        assert(values.tree == builder.tree);

        for (0..builder.tree.count()) |_| {
            const child = values.next() orelse return none;
            if (builder.kind_of(child) != .tag) return child;
        }

        return none;
    }

    fn values_from(
        builder: *const Builder,
        listed: struct { node: u32, position: u32 },
    ) Children {
        assert(listed.node < builder.tree.count());
        assert(listed.position <= builder.tree.at(listed.node).token_end);

        const is_typed = switch (builder.kind_of(listed.node)) {
            .const_type_declaration, .var_declaration => true,
            else => false,
        };

        var held = builder.children(listed.node);

        for (0..builder.tree.count()) |_| {
            const child = held.node orelse break;

            if (builder.tree.at(child).token_start >= listed.position) {
                if (!is_typed) break;
                if (builder.kind_of(child) != .type) break;
            }

            _ = held.next();
        }

        return held;
    }

    fn typed_constant_kind(builder: *const Builder, node: u32) Rules.BindingKind {
        assert(builder.kind_of(node) == .const_type_declaration);
        assert(node < builder.tree.count());

        const spelled = builder.child_of(node, .type) orelse return .@"const";

        if (std.mem.eql(u8, builder.text_of(builder.span_of(spelled)), "typeid")) return .type;

        const value = builder.child_last(node) orelse return .@"const";
        return if (builder.kind_of(value) == .procedure) .procedure else .@"const";
    }

    fn short_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .assignment_statement);

        const position = builder.token_of(node, .colon_equal) orelse return;

        assert(position >= builder.tree.at(node).token_start);

        builder.locals_record(node, &.{ .from = builder.end_of(node), .token_limit = position });
    }

    fn iteration_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .for_statement);

        const position = builder.token_of(node, .in_keyword) orelse return;
        const body = builder.child_of(node, .block);

        const from = if (body) |held|
            builder.span_of(held).offset
        else if (builder.token_of(node, .do_keyword)) |do_position|
            builder.tokens[do_position].end()
        else
            builder.end_of(node);

        var held = builder.children(node);

        assert(position >= builder.tree.at(node).token_start);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.tree.at(child).token_start >= position) break;

            const ident = builder.binding_ident(child) orelse continue;

            _ = builder.record(&.{
                .from = from,
                .kind = .variable,
                .name = builder.span_of(ident),
                .node = ident,
            });
        }
    }

    fn switch_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .switch_statement);

        const capture = builder.switch_capture(node) orelse return;
        const body = builder.child_of(node, .switch_case);
        const from = if (body) |held| builder.span_of(held).offset else builder.end_of(node);

        assert(capture > node);
        assert(from <= builder.source.len);

        _ = builder.record(&.{
            .from = from,
            .kind = .variable,
            .name = builder.span_of(capture),
            .node = capture,
        });
    }

    fn switch_capture(builder: *const Builder, node: u32) ?u32 {
        assert(builder.kind_of(node) == .switch_statement);

        const brace = builder.token_of(node, .brace_open) orelse builder.tree.at(node).token_end;
        var held = builder.children(node);

        assert(brace <= builder.raw.len);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.tree.at(child).token_start >= brace) break;
            if (builder.kind_of(child) != .in_expression) continue;

            const capture = builder.in_capture(child) orelse return null;

            assert(capture > node);

            return capture;
        }

        return null;
    }

    fn in_capture(builder: *const Builder, node: u32) ?u32 {
        assert(builder.kind_of(node) == .in_expression);

        const position = builder.token_of(node, .in_keyword) orelse return null;
        const left = builder.tree.child_first_of(node) orelse return null;

        assert(position >= builder.tree.at(node).token_start);

        if (builder.tree.at(left).token_start >= position) return null;

        if (builder.tree.sibling_next_of(left)) |sibling| {
            if (builder.tree.at(sibling).token_start < position) return null;
        }

        return builder.binding_ident(left);
    }

    fn binding_ident(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        return switch (builder.kind_of(node)) {
            .identifier_node => node,
            .unary_expression => builder.by_reference_identifier(node),
            else => null,
        };
    }

    fn by_reference_identifier(builder: *const Builder, node: u32) ?u32 {
        assert(builder.kind_of(node) == .unary_expression);
        assert(node < builder.tree.count());

        if (builder.token_of(node, .ampersand) == null) return null;

        const operand = builder.tree.child_first_of(node) orelse return null;
        if (builder.kind_of(operand) != .identifier_node) return null;
        if (builder.tree.sibling_next_of(operand) != null) return null;
        return operand;
    }

    fn locals_record(builder: *Builder, node: u32, locals: *const Locals) void {
        assert(node < builder.tree.count());
        assert(locals.token_limit < builder.tree.at(node).token_end);

        var held = builder.children(node);
        var values = builder.values_from(.{ .node = node, .position = locals.token_limit });

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;
            if (builder.tree.at(child).token_start >= locals.token_limit) break;

            const value = builder.value_next(&values);
            if (builder.kind_of(child) != .identifier_node) continue;

            _ = builder.record(&.{
                .from = locals.from,
                .kind = .variable,
                .name = builder.span_of(child),
                .node = child,
                .value = value,
            });
        }
    }

    fn using_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .using_statement);

        const from = builder.end_of(node);
        var held = builder.children(node);

        builder.semantic.scope_mark_dynamic(builder.scope_current());

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse break;

            switch (builder.kind_of(child)) {
                .assignment_statement, .var_declaration, .variable_declaration => {
                    const read = builder.child_of(child, .type) orelse
                        builder.assigned_first(child) orelse none;

                    builder.using_record(&.{ .from = from, .is_declared = true, .node = read });
                },
                else => {
                    builder.using_record(&.{ .from = from, .is_declared = false, .node = child });
                },
            }
        }
    }

    fn assigned_first(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        const position = builder.token_of(node, .colon_equal) orelse return null;
        var values = builder.values_from(.{ .node = node, .position = position });
        const value = builder.value_next(&values);

        assert(position >= builder.tree.at(node).token_start);

        return if (value == none) null else value;
    }

    fn using_record(
        builder: *Builder,
        recorded: *const struct { from: u32, is_declared: bool, node: u32 },
    ) void {
        assert(recorded.from <= builder.source.len);
        assert(recorded.node == none or recorded.node < builder.tree.count());

        const extension = &builder.semantic.extension;
        const index = builder.scope_current();
        const scope = &builder.semantic.scopes.slice()[index].extension;

        if (scope.using_count > using_count_max) return;

        if (extension.using_count == extension.usings.len) {
            if (builder.outcome == .complete) builder.outcome = .{ .truncated = .scopes };

            return;
        }

        const node = if (scope.using_count == using_count_max) none else recorded.node;
        const offset = if (node == none) recorded.from else builder.span_of(node).offset;

        extension.usings[extension.using_count] = .{
            .arm = builder.arm,
            .from = recorded.from,
            .is_carried = !recorded.is_declared,
            .is_declared = recorded.is_declared,
            .node = node,
            .offset = offset,
            .previous = scope.using_last,
            .scope = index,
            .target = none,
        };

        scope.using_count += 1;
        scope.using_last = extension.using_count;
        extension.using_count += 1;
    }

    fn usings_settle(builder: *Builder) void {
        const semantic = builder.semantic;
        const usings = semantic.extension.usings[0..semantic.extension.using_count];

        for ([_]bool{ true, false }) |is_embedded| {
            for (usings) |*using| {
                assert(using.scope < semantic.scope_count());

                if ((semantic.scope_at(using.scope).kind == .item) != is_embedded) continue;
                if (using.node == none) continue;

                builder.using_settle(using);
            }
        }
    }

    fn using_settle(builder: *const Builder, using: *Using) void {
        assert(using.node < builder.tree.count());
        assert(using.target == none);

        var site: Site = .{
            .is_value = using.is_declared,
            .member_count = 0,
            .members = undefined,
            .node = using.node,
            .offset = using.offset,
            .scope = using.scope,
        };

        for (0..site_count_max) |_| {
            using.is_carried = !site.is_value;

            switch (builder.kind_of(site.node)) {
                .array_type => if (!builder.site_iterated(&site)) return,
                .enum_declaration, .enum_type, .struct_declaration, .struct_type => {
                    const scope = builder.scope_of(site.node) orelse return;

                    if (site.member_count == 0) {
                        using.target = scope;

                        return;
                    }

                    site.member_count -= 1;

                    const member = site.members[site.member_count];
                    if (member == none) return;

                    const name = builder.text_of(builder.span_of(member));

                    switch (member_in(builder.semantic, scope, &builder.sought_at(&site, name))) {
                        .absent, .open => return,
                        .field => |binding| if (!builder.site_bound(&site, binding)) return,
                    }
                },
                .identifier_node => if (!builder.site_named(&site)) return,
                .member_expression => if (!builder.site_selected(&site)) return,
                else => site.node = builder.site_inner(site.node) orelse return,
            }
        }
    }

    fn sought_at(builder: *const Builder, site: *const Site, name: []const u8) Sought {
        assert(site.scope < builder.semantic.scope_count());
        assert(name.len > 0);

        return .{
            .name = name,
            .offset = site.offset,
            .scope = site.scope,
            .source = builder.source,
        };
    }

    fn site_named(builder: *const Builder, site: *Site) bool {
        assert(builder.kind_of(site.node) == .identifier_node);
        assert(site.scope < builder.semantic.scope_count());

        const name = builder.text_of(builder.span_of(site.node));

        return switch (declared_as(builder.semantic, &builder.sought_at(site, name))) {
            .absent, .open => false,
            .field => |binding| builder.site_bound(site, binding),
        };
    }

    fn site_bound(builder: *const Builder, site: *Site, binding: u32) bool {
        assert(binding < builder.semantic.count());

        const held = builder.semantic.at(binding);
        const holder = builder.parent_of(held.node) orelse return false;
        const value = builder.semantic.extension.values[binding];

        const next = switch (held.kind) {
            .@"const" => value,
            .field, .parameter, .variable => blk: {
                site.is_value = true;

                if (value == none) {
                    if (builder.iterated_by(held.node)) |iterated| {
                        if (!builder.site_push(site, none)) return false;

                        break :blk iterated;
                    }
                }

                break :blk builder.child_of(holder, .type) orelse value;
            },
            .type => holder,
            .import, .label, .member, .procedure, .result => none,
        };

        if (next == none) return false;

        site.node = next;
        site.offset = builder.span_of(next).offset;
        site.scope = held.scope;

        assert(site.node < builder.tree.count());

        return true;
    }

    fn site_selected(builder: *const Builder, site: *Site) bool {
        assert(builder.kind_of(site.node) == .member_expression);

        const base = builder.tree.child_first_of(site.node) orelse return false;
        const member = builder.tree.sibling_next_of(base) orelse return false;

        if (builder.kind_of(member) != .identifier_node) return false;
        if (!builder.site_push(site, member)) return false;

        site.node = base;

        assert(base < member);

        return true;
    }

    fn site_push(builder: *const Builder, site: *Site, member: u32) bool {
        assert(member == none or member < builder.tree.count());
        assert(site.member_count <= member_count_max);

        if (site.member_count == member_count_max) return false;

        site.members[site.member_count] = member;
        site.member_count += 1;

        return true;
    }

    fn site_iterated(builder: *const Builder, site: *Site) bool {
        assert(builder.kind_of(site.node) == .array_type);
        assert(site.member_count <= member_count_max);

        if (site.member_count == 0) return false;
        if (site.members[site.member_count - 1] != none) return false;

        site.node = builder.child_last(site.node) orelse return false;
        site.member_count -= 1;

        return true;
    }

    fn iterated_by(builder: *const Builder, name: u32) ?u32 {
        assert(builder.kind_of(name) == .identifier_node);

        const parent = builder.parent_of(name) orelse return null;
        const is_by_reference = builder.kind_of(parent) == .unary_expression;
        const spelled = if (is_by_reference) parent else name;
        const loop = builder.parent_of(spelled) orelse return null;

        if (builder.kind_of(loop) != .for_statement) return null;
        if (!builder.leads(.{ .node = spelled, .parent = loop })) return null;

        const position = builder.token_of(loop, .in_keyword) orelse return null;
        var held = builder.children(loop);

        for (0..builder.tree.count()) |_| {
            const child = held.next() orelse return null;
            if (builder.tree.at(child).token_start > position) return child;
        }

        return null;
    }

    fn site_inner(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        const leading = builder.tree.child_first_of(node) orelse return null;

        const first = if (builder.kind_of(leading) == .tag)
            builder.tree.sibling_next_of(leading) orelse return null
        else
            leading;

        return switch (builder.kind_of(node)) {
            .address,
            .distinct_type,
            .parenthesized_expression,
            .pointer_type,
            .polymorphic_type,
            .@"struct",
            .type,
            => first,
            .call_expression => {
                if (builder.kind_of(first) != .identifier_node) return first;

                const is_new = std.mem.eql(u8, builder.text_of(builder.span_of(first)), "new");
                return if (is_new) builder.tree.sibling_next_of(first) else first;
            },
            .cast_expression, .named_type => builder.child_of(node, .type),
            .unary_expression => if (builder.token_of(node, .ampersand) == null) null else first,
            else => null,
        };
    }

    fn scope_of(builder: *const Builder, node: u32) ?u32 {
        assert(node < builder.tree.count());

        const scopes = builder.semantic.scope_slice();
        var low: u32 = 0;
        var high: u32 = builder.semantic.scope_count();

        for (0..@bitSizeOf(u32)) |_| {
            if (low >= high) return null;

            const middle = low + @divFloor(high - low, 2);
            const held = scopes[middle].node;

            if (held == node) {
                assert(middle < builder.semantic.scope_count());

                return middle;
            }

            if (held < node) low = middle + 1 else high = middle;
        }

        return null;
    }

    fn import_declare(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .import_declaration);

        const alias = builder.child_of(node, .identifier_node);
        const specifier = builder.specifier_of(node);
        const package = package_of(builder.source, specifier);
        const name = if (alias) |held| builder.span_of(held) else package;

        assert(name.end() <= builder.source.len);
        assert(package.end() == specifier.end());

        if (std.meta.eql(name, Span.empty)) return;

        const binding = builder.record(&.{
            .from = 0,
            .kind = .import,
            .name = name,
            .node = node,
        });

        if (std.meta.eql(specifier, Span.empty)) return;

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
        assert(builder.kind_of(node) == .import_declaration);

        const last = builder.tree.descendant_last_of(node);

        for (node + 1..last + 1) |index| {
            const held: u32 = @intCast(index);
            if (builder.kind_of(held) != .string) continue;
            if (builder.kind_of(builder.parent_of(held)) == .binary_expression) continue;

            const content = builder.string_content(held);
            if (content.length > 0) return content;
        }

        return Span.empty;
    }

    fn string_content(builder: *const Builder, node: u32) Span {
        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .string);

        if (builder.child_of(node, .string_content)) |inner| return builder.span_of(inner);

        const quoted = builder.span_of(node);
        if (quoted.length < 2) return Span.empty;

        assert(quoted.end() <= builder.source.len);

        return .{ .offset = quoted.offset + 1, .length = quoted.length - 2 };
    }

    fn name_refer(builder: *Builder, node: u32) void {
        assert(builder.kind_of(node) == .identifier_node);

        if (builder.declares(node)) return;
        if (builder.selects(node)) return;
        if (builder.decorates(node)) return;

        const name = builder.span_of(node);
        if (std.mem.eql(u8, builder.text_of(name), "_")) return;

        builder.reference_push(&.{
            .context = if (builder.stores(node)) .store else .load,
            .name = name,
            .namespace = if (builder.branches(node)) .label else .value,
            .node = node,
        });
    }

    fn decorates(builder: *const Builder, node: u32) bool {
        comptime assert(Kind.attribute.is_boundary());
        comptime assert(Kind.attributes.is_boundary());
        comptime assert(Kind.package_declaration.is_boundary());

        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .identifier_node);

        var held: ?u32 = node;

        for (0..step_max) |_| {
            const current = held orelse return false;

            switch (builder.kind_of(current)) {
                .attribute, .attributes, .package_declaration => return true,
                else => {},
            }

            held = builder.parent_of(builder.tree.rise_of(current).top);
        }

        return false;
    }

    fn branches(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const parent = builder.parent_of(node);

        const result = switch (builder.kind_of(parent)) {
            .break_statement, .continue_statement => true,
            else => false,
        };

        if (result) assert(parent != null);

        return result;
    }

    fn selects(builder: *const Builder, node: u32) bool {
        assert(node < builder.tree.count());

        const parent = builder.parent_of(node) orelse return false;

        assert(parent < node);

        switch (builder.kind_of(parent)) {
            .field_type, .selector_call_expression => return !builder.leads(.{
                .node = node,
                .parent = parent,
            }),
            .member_expression => {
                if (!builder.leads(.{ .node = node, .parent = parent })) return true;

                const dot = builder.token_of(parent, .dot) orelse return false;
                return builder.tree.at(node).token_start > dot;
            },
            .polymorphic_type => return builder.followed_by(node, .equal),
            .call_expression => {
                if (!builder.leads(.{ .node = node, .parent = parent })) {
                    return builder.followed_by(node, .equal);
                }
            },
            .@"struct" => {
                if (!builder.leads(.{ .node = node, .parent = parent })) return false;
            },
            else => return false,
        }

        const above = builder.parent_of(parent) orelse return false;

        switch (builder.kind_of(above)) {
            .member_expression, .selector_call_expression => {},
            else => return false,
        }

        return !builder.leads(.{ .node = parent, .parent = above });
    }

    fn preceded_by(builder: *const Builder, node: u32, kind: Kind) bool {
        assert(node < builder.tree.count());
        assert(kind.is_token());

        var position = builder.tree.at(node).token_start;

        for (0..position) |_| {
            position -= 1;

            const held = builder.raw[position];
            if (held.is_trivia()) continue;
            if (held == .newline) continue;
            return held == kind;
        }

        return false;
    }

    fn followed_by(builder: *const Builder, node: u32, kind: Kind) bool {
        assert(node < builder.tree.count());
        assert(kind.is_token());

        var position = builder.tree.at(node).token_end;

        for (position..builder.raw.len) |_| {
            const held = builder.raw[position];
            if (!held.is_trivia()) return held == kind;

            position += 1;
        }

        return false;
    }

    fn declares(builder: *Builder, node: u32) bool {
        assert(node < none);

        const parent = builder.parent_of(node) orelse return false;
        const kind = builder.kind_of(parent);

        assert(parent < node);

        assert(builder.kind_of(node) == .identifier_node);

        switch (kind) {
            .bit_field_declaration,
            .default_type,
            .enum_declaration,
            .import_declaration,
            .label_statement,
            .named_type,
            .overloaded_procedure_declaration,
            .procedure_declaration,
            .struct_declaration,
            .union_declaration,
            => return builder.declared_by(.{ .node = node, .parent = parent }),
            .enum_type => return !builder.preceded_by(node, .equal),
            .tuple_type => return true,
            .array_type => return builder.array_poly_name(parent) == node,
            .constant_type => return builder.constant_type_name(parent) == node,
            .polymorphic_parameters => {
                if (builder.preceded_by(node, .equal)) return false;
                return !builder.preceded_by(node, .colon_equal);
            },
            .type => return builder.type_declares(.{ .node = node, .typed = parent }),
            .struct_field => return builder.names_a_field(.{ .element = parent, .node = node }),
            .const_declaration,
            .const_type_declaration,
            .default_parameter,
            .field,
            .parameter,
            .struct_member,
            .var_declaration,
            .variable_declaration,
            => return builder.tree.at(node).token_start < builder.listed_end(parent),
            .asm_specification => {
                if (!builder.specification_scratch(parent)) return false;
                return builder.child_of(parent, .identifier_node) == node;
            },
            .assignment_statement => {
                const operator = builder.operator_of(parent) orelse return false;
                if (builder.raw[operator] != .colon_equal) return false;
                return builder.tree.at(node).token_start < operator;
            },
            .for_statement => {
                const position = builder.token_of(parent, .in_keyword) orelse return false;
                return builder.tree.at(node).token_start < position;
            },
            .in_expression => return builder.switch_binds(.{ .node = node, .parent = parent }),
            .unary_expression => {
                return builder.switch_binds(.{ .node = node, .parent = parent }) or
                    builder.for_binds(.{ .node = node, .unary = parent });
            },
            else => return false,
        }
    }

    fn type_declares(builder: *const Builder, options: struct { node: u32, typed: u32 }) bool {
        assert(builder.kind_of(options.typed) == .type);
        assert(builder.kind_of(options.node) == .identifier_node);

        const above = builder.parent_of(options.typed) orelse return false;

        return switch (builder.kind_of(above)) {
            .constant_type => builder.constant_type_name(above) == options.node,
            .parameter => builder.parameter_poly_name(above) == options.node,
            .specialized_type => {
                const great = builder.parent_of(above) orelse return false;
                if (builder.kind_of(great) != .type) return false;

                const holder = builder.parent_of(great) orelse return false;
                if (builder.kind_of(holder) != .constant_type) return false;
                return builder.constant_type_name(holder) == options.node;
            },
            else => false,
        };
    }

    fn for_binds(builder: *const Builder, options: struct { node: u32, unary: u32 }) bool {
        assert(builder.kind_of(options.unary) == .unary_expression);
        assert(builder.kind_of(options.node) == .identifier_node);

        if (builder.by_reference_identifier(options.unary) != options.node) return false;

        const loop = builder.parent_of(options.unary) orelse return false;
        if (builder.kind_of(loop) != .for_statement) return false;

        const position = builder.token_of(loop, .in_keyword) orelse return false;
        return builder.tree.at(options.unary).token_start < position;
    }

    fn switch_binds(builder: *const Builder, options: struct { node: u32, parent: u32 }) bool {
        assert(options.parent < options.node);
        assert(builder.kind_of(options.node) == .identifier_node);

        const expression = switch (builder.kind_of(options.parent)) {
            .in_expression => options.parent,
            .unary_expression => builder.parent_of(options.parent) orelse return false,
            else => return false,
        };

        if (builder.kind_of(expression) != .in_expression) return false;

        const switch_node = builder.parent_of(expression) orelse return false;
        if (builder.kind_of(switch_node) != .switch_statement) return false;
        return builder.switch_capture(switch_node) == options.node;
    }

    fn names_a_field(builder: *const Builder, options: struct { element: u32, node: u32 }) bool {
        assert(builder.kind_of(options.element) == .struct_field);
        assert(options.element < options.node);

        const assigned = builder.token_of(options.element, .equal) orelse return false;
        if (!builder.leads(.{ .node = options.node, .parent = options.element })) return false;
        if (builder.tree.at(options.node).token_start > assigned) return false;

        const literal = builder.parent_of(options.element) orelse return true;

        return !builder.literal_indexes(literal);
    }

    fn literal_indexes(builder: *const Builder, literal: u32) bool {
        assert(literal < builder.tree.count());

        if (builder.kind_of(literal) != .@"struct") return false;
        if (builder.token_of(literal, .bracket_open) != null) return true;

        const brace = builder.token_of(literal, .brace_open) orelse return false;
        const named = builder.tree.child_first_of(literal) orelse return false;

        if (builder.kind_of(named) != .identifier_node) return false;
        if (builder.tree.at(named).token_start > brace) return false;

        return builder.names_an_indexable_type(named);
    }

    fn names_an_indexable_type(builder: *const Builder, named: u32) bool {
        assert(builder.kind_of(named) == .identifier_node);
        assert(builder.type_declaration_count <= type_declaration_count_max);

        if (builder.type_declaration_overflow) return false;
        if (builder.type_declaration_count == 0) return false;

        const spelled = builder.span_of(named);
        const name = builder.text_of(spelled);
        var indexable = false;

        for (builder.type_declarations[0..builder.type_declaration_count]) |declaration| {
            if (!std.mem.eql(u8, builder.text_of(declaration.name), name)) continue;
            if (!declaration.visible.contains(spelled.offset)) continue;
            if (!declaration.indexable) return false;

            indexable = true;
        }

        return indexable;
    }

    fn declared_by(builder: *const Builder, options: struct { node: u32, parent: u32 }) bool {
        assert(options.parent < options.node);
        assert(options.node < builder.tree.count());

        const kind = builder.kind_of(options.parent);
        if (kind == .enum_declaration) return !builder.preceded_by(options.node, .equal);

        if (kind == .overloaded_procedure_declaration) {
            return builder.leads(.{ .node = options.node, .parent = options.parent });
        }

        const held = builder.child_of(options.parent, .identifier_node) orelse return false;
        return held == options.node;
    }

    fn stores(builder: *Builder, node: u32) bool {
        assert(node < builder.tree.count());
        assert(builder.kind_of(node) == .identifier_node);

        var current = node;

        for (0..step_max) |_| {
            const parent = builder.parent_of(current) orelse return false;

            assert(parent < current);

            switch (builder.kind_of(parent)) {
                .assignment_statement, .update_statement => {
                    const operator = builder.operator_of(parent) orelse return false;
                    return builder.tree.at(current).token_start < operator;
                },
                .parenthesized_expression => current = parent,
                else => return false,
            }
        }

        return false;
    }

    fn reference_push(builder: *Builder, referred: *const Referred) void {
        const scope = builder.scope_current();
        const reference_count_before = builder.semantic.reference_count();

        assert(referred.name.end() <= builder.source.len);
        if (referred.namespace == .label) assert(referred.context == .load);

        builder.semantic.refer(builder.source, &.{
            .context = referred.context,
            .dead_zone = false,
            .extension = {},
            .name = referred.name,
            .name_hash = 0,
            .namespace = referred.namespace,
            .node = referred.node,
            .resolution = .unresolved,
            .scope = scope,
        }) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .references };

                return;
            },
        };

        assert(builder.semantic.reference_count() == reference_count_before + 1);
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

    fn record(builder: *Builder, declared: *const Declared) ?u32 {
        assert(declared.name.end() <= builder.source.len);
        assert(builder.depth > 0);

        return builder.record_in(builder.scope_current(), declared);
    }

    fn record_in(builder: *Builder, scope: u32, declared: *const Declared) ?u32 {
        assert(scope < builder.semantic.scope_count());
        assert(declared.name.end() <= builder.source.len);

        const text = builder.text_of(declared.name);
        if (std.mem.eql(u8, text, "_")) return null;

        const semantic = builder.semantic;
        const ordered = semantic.scope_at(scope).kind.is_ordered();
        const opens_at = ordered or declared.kind.annotated();

        const index = semantic.declare(builder.source, scope, &.{
            .dead_zone_end = none,
            .extension = {},
            .from = if (opens_at) declared.from else 0,
            .kind = declared.kind,
            .name = declared.name,
            .node = declared.node,
        }) catch |err| switch (err) {
            error.Truncated => {
                if (builder.outcome == .complete) builder.outcome = .{ .truncated = .bindings };

                return null;
            },
        };

        semantic.extension.homes[index] = builder.arm;
        semantic.extension.values[index] = declared.value;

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
    value: u32 = none,
};

const Locals = struct {
    from: u32,
    token_limit: u32,
};

const Referred = struct {
    context: Context,
    name: Span,
    namespace: Rules.Namespace,
    node: u32,
};

const TypeDeclaration = struct {
    indexable: bool,
    name: Span,
    visible: Span,
};

const Site = struct {
    is_value: bool,
    member_count: u32,
    members: [member_count_max]u32,
    node: u32,
    offset: u32,
    scope: u32,
};

const Expected = struct {
    bindings: []const []const u8,
    facts: []const []const u8,
    references: []const []const u8,
    scopes: []const []const u8,
};

const Fixture = struct {
    events: Events,
    parser: *Parser,
    raw: ArrayType(Kind),
    semantic: Semantic,
    source: []const u8,
    tokens: Tokens,
    tree: Tree,

    fn init(fixture: *Fixture, limits: *const Semantic.Limits) !void {
        const gpa = std.testing.allocator;

        try fixture.events.init(gpa, fixture_event_count_max);
        errdefer fixture.events.deinit(gpa);

        fixture.parser = try gpa.create(Parser);
        errdefer gpa.destroy(fixture.parser);

        fixture.raw = try .init(gpa, fixture_token_count_max);
        errdefer fixture.raw.deinit(gpa);

        try fixture.semantic.init(gpa, limits);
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

    fn bound_count(fixture: *const Fixture, name: []const u8) u32 {
        assert(name.len > 0);

        var total: u32 = 0;

        for (fixture.semantic.reference_slice()) |reference| {
            if (!std.mem.eql(u8, reference.name.text(fixture.source), name)) continue;
            if (reference.resolution == .bound) total += 1;
        }

        assert(total <= fixture.semantic.reference_count());

        return total;
    }

    fn build(fixture: *Fixture, source: []const u8) !Structure {
        assert(source.len < fixture_token_count_max);

        return fixture.build_with(source, &universe_test);
    }

    fn build_with(
        fixture: *Fixture,
        source: []const u8,
        universe: []const []const u8,
    ) !Structure {
        assert(source.len < fixture_token_count_max);
        assert(universe.len <= std.math.maxInt(u32));

        fixture.source = source;

        fixture.tokens.clear();

        try lex(source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        assert(fixture.tokens.count() == fixture.raw.count());

        const parsed = fixture.parser.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.events,
            &fixture.tree,
        );

        try std.testing.expectEqual(.complete, parsed);

        return fixture.semantic.build(
            source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.tree,
            universe,
        );
    }

    fn declared_count(fixture: *const Fixture, name: []const u8) u32 {
        assert(name.len > 0);

        var total: u32 = 0;

        for (fixture.semantic.binding_slice()) |binding| {
            if (std.mem.eql(u8, binding.name.text(fixture.source), name)) total += 1;
        }

        assert(total <= fixture.semantic.count());

        return total;
    }

    fn expect_no_overlap(fixture: *const Fixture) !void {
        assert(fixture.source.len > 0);
        assert(fixture.semantic.scope_count() >= 1);

        for (fixture.semantic.reference_slice()) |reference| {
            for (fixture.semantic.binding_slice()) |binding| {
                try std.testing.expect(reference.name.offset != binding.name.offset);
            }
        }
    }

    fn named_reference_count(fixture: *const Fixture, name: []const u8) u32 {
        assert(name.len > 0);
        assert(fixture.source.len > 0);

        var total: u32 = 0;

        for (fixture.semantic.reference_slice()) |reference| {
            if (std.mem.eql(u8, reference.name.text(fixture.source), name)) total += 1;
        }

        assert(total <= fixture.semantic.reference_count());

        return total;
    }

    fn unresolved_count(fixture: *const Fixture, name: []const u8) u32 {
        assert(name.len > 0);
        assert(fixture.source.len > 0);

        var total: u32 = 0;

        for (fixture.semantic.reference_slice()) |reference| {
            if (!std.mem.eql(u8, reference.name.text(fixture.source), name)) continue;
            if (reference.resolution == .unresolved) total += 1;
        }

        assert(total <= fixture.semantic.reference_count());

        return total;
    }

    fn expect(fixture: *const Fixture, expected: *const Expected) !void {
        assert(expected.scopes.len > 0);
        assert(fixture.semantic.scope_slice().len > 0);

        try fixture.scopes_expect(expected.scopes);
        try fixture.bindings_expect(expected.bindings);
        try fixture.references_expect(expected.references);
        try fixture.facts_expect(expected.facts);
    }

    fn scopes_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const scopes = fixture.semantic.scope_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(scopes.len <= limits_fixture.scope_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, scopes.len);

        for (scopes, expected) |scope, row| {
            const kind = title_of(Rules.ScopeKind, scope.kind);
            const dynamic = if (scope.dynamic) " using" else "";

            const actual = if (scope.parent == none)
                try std.mem.print(&buffer, "{s} none{s}", .{ kind, dynamic })
            else
                try std.mem.print(&buffer, "{s} under {d}{s}", .{ kind, scope.parent, dynamic });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn bindings_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const bindings = fixture.semantic.binding_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(bindings.len <= limits_fixture.binding_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, bindings.len);

        for (bindings, expected) |binding, row| {
            const actual = try std.mem.print(&buffer, "{s} {s} scope {d} from {d}", .{
                title_of(Rules.BindingKind, binding.kind),
                binding.name.text(fixture.source),
                binding.scope,
                binding.from,
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn references_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const references = fixture.semantic.reference_slice();
        var buffer: [row_bytes_max]u8 = undefined;
        var bound: [row_bytes_max]u8 = undefined;

        assert(references.len <= limits_fixture.reference_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, references.len);

        for (references, expected) |reference, row| {
            const resolution = switch (reference.resolution) {
                .bound => |index| try std.mem.print(&bound, "Bound({d})", .{index}),
                inline else => |_, tag| comptime camel_of(@tagName(tag)),
            };

            const actual = try std.mem.print(&buffer, "{s} {s} {s} scope {d}{s}", .{
                reference.name.text(fixture.source),
                title_of(Rules.Namespace, reference.namespace),
                resolution,
                reference.scope,
                if (reference.context == .store) " store" else "",
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }

    fn facts_expect(fixture: *const Fixture, expected: []const []const u8) !void {
        const facts = fixture.semantic.fact_slice();
        var buffer: [row_bytes_max]u8 = undefined;

        assert(facts.len <= limits_fixture.fact_count_max);
        assert(fixture.source.len > 0);

        try std.testing.expectEqual(expected.len, facts.len);

        for (facts, expected) |fact, row| {
            const kind = switch (fact.kind) {
                inline else => |_, tag| comptime camel_of(@tagName(tag)),
            };

            const actual = try std.mem.print(&buffer, "{s} {s} {s}", .{
                kind,
                fact.local.text(fixture.source),
                fact.specifier.text(fixture.source),
            });

            try std.testing.expectEqualStrings(row, actual);
        }
    }
};

const Events = EventsType(Kind);
const indexable_wrapping_max: u32 = 4;
const step_max: u32 = 1 << 15;
const declared_step_max: u32 = 1 << 6;
const embedded_count_max: u32 = 1 << 5;
const member_count_max: u32 = 1 << 3;
const site_count_max: u32 = 1 << 5;
const type_declaration_count_max: u32 = 1 << 6;
const using_count_max: u32 = 1 << 4;

const predeclared_names = [_]struct { []const u8, void }{
    .{ "Maybe", {} },
    .{ "ODIN_ARCH", {} },
    .{ "ODIN_ARCH_STRING", {} },
    .{ "ODIN_BEDROCK", {} },
    .{ "ODIN_BUILD_MODE", {} },
    .{ "ODIN_BUILD_PROJECT_NAME", {} },
    .{ "ODIN_COMPILE_TIMESTAMP", {} },
    .{ "ODIN_DEBUG", {} },
    .{ "ODIN_DEFAULT_CALLING_CONVENTION", {} },
    .{ "ODIN_DEFAULT_TO_NIL_ALLOCATOR", {} },
    .{ "ODIN_DEFAULT_TO_PANIC_ALLOCATOR", {} },
    .{ "ODIN_DISABLE_ASSERT", {} },
    .{ "ODIN_ENDIAN", {} },
    .{ "ODIN_ENDIAN_STRING", {} },
    .{ "ODIN_ERROR_POS_STYLE", {} },
    .{ "ODIN_FOREIGN_ERROR_PROCEDURES", {} },
    .{ "ODIN_MICROARCH_STRING", {} },
    .{ "ODIN_MINIMUM_OS_VERSION", {} },
    .{ "ODIN_NO_BOUNDS_CHECK", {} },
    .{ "ODIN_NO_CRT", {} },
    .{ "ODIN_NO_ENTRY_POINT", {} },
    .{ "ODIN_NO_RTTI", {} },
    .{ "ODIN_NO_TYPE_ASSERT", {} },
    .{ "ODIN_OPTIMIZATION_MODE", {} },
    .{ "ODIN_OS", {} },
    .{ "ODIN_OS_STRING", {} },
    .{ "ODIN_PLATFORM_SUBTARGET", {} },
    .{ "ODIN_PLATFORM_SUBTARGET_IOS", {} },
    .{ "ODIN_ROOT", {} },
    .{ "ODIN_SANITIZER_FLAGS", {} },
    .{ "ODIN_TEST", {} },
    .{ "ODIN_USE_SEPARATE_MODULES", {} },
    .{ "ODIN_VALGRIND_SUPPORT", {} },
    .{ "ODIN_VENDOR", {} },
    .{ "ODIN_VERSION", {} },
    .{ "ODIN_VERSION_HASH", {} },
    .{ "ODIN_WINDOWS_SUBSYSTEM", {} },
    .{ "ODIN_WINDOWS_SUBSYSTEM_STRING", {} },
    .{ "Objc_Block", {} },
    .{ "__ODIN_LLVM_F16_SUPPORTED", {} },
    .{ "abs", {} },
    .{ "align_of", {} },
    .{ "any", {} },
    .{ "append", {} },
    .{ "append_elem", {} },
    .{ "append_elem_string", {} },
    .{ "append_elems", {} },
    .{ "append_fixed_capacity_elem", {} },
    .{ "append_fixed_capacity_elems", {} },
    .{ "append_fixed_capacity_string", {} },
    .{ "append_nothing", {} },
    .{ "append_nothing_dynamic_array", {} },
    .{ "append_nothing_fixed_capacity_dynamic_array", {} },
    .{ "append_nothing_soa", {} },
    .{ "append_soa", {} },
    .{ "append_soa_elem", {} },
    .{ "append_soa_elems", {} },
    .{ "append_string", {} },
    .{ "assert", {} },
    .{ "assert_contextless", {} },
    .{ "assign_at", {} },
    .{ "assign_at_elem", {} },
    .{ "assign_at_elem_fixed_capacity_dynamic_array", {} },
    .{ "assign_at_elem_string", {} },
    .{ "assign_at_elem_string_fixed_capacity_dynamic_array", {} },
    .{ "assign_at_elems", {} },
    .{ "assign_at_elems_fixed_capacity_dynamic_array", {} },
    .{ "b16", {} },
    .{ "b32", {} },
    .{ "b64", {} },
    .{ "b8", {} },
    .{ "bool", {} },
    .{ "byte", {} },
    .{ "cap", {} },
    .{ "card", {} },
    .{ "clamp", {} },
    .{ "clear", {} },
    .{ "clear_dynamic_array", {} },
    .{ "clear_fixed_capacity_dynamic_array", {} },
    .{ "clear_map", {} },
    .{ "clear_soa", {} },
    .{ "clear_soa_dynamic_array", {} },
    .{ "complex", {} },
    .{ "complex128", {} },
    .{ "complex32", {} },
    .{ "complex64", {} },
    .{ "compress_values", {} },
    .{ "conj", {} },
    .{ "container_of", {} },
    .{ "context", {} },
    .{ "copy", {} },
    .{ "copy_from_string", {} },
    .{ "copy_from_string16", {} },
    .{ "copy_slice", {} },
    .{ "cstring", {} },
    .{ "cstring16", {} },
    .{ "delete", {} },
    .{ "delete_cstring", {} },
    .{ "delete_cstring16", {} },
    .{ "delete_dynamic_array", {} },
    .{ "delete_key", {} },
    .{ "delete_map", {} },
    .{ "delete_slice", {} },
    .{ "delete_soa", {} },
    .{ "delete_soa_dynamic_array", {} },
    .{ "delete_soa_slice", {} },
    .{ "delete_string", {} },
    .{ "delete_string16", {} },
    .{ "ensure", {} },
    .{ "ensure_contextless", {} },
    .{ "expand_to_tuple", {} },
    .{ "expand_values", {} },
    .{ "f16", {} },
    .{ "f16be", {} },
    .{ "f16le", {} },
    .{ "f32", {} },
    .{ "f32be", {} },
    .{ "f32le", {} },
    .{ "f64", {} },
    .{ "f64be", {} },
    .{ "f64le", {} },
    .{ "false", {} },
    .{ "free", {} },
    .{ "free_all", {} },
    .{ "i128", {} },
    .{ "i128be", {} },
    .{ "i128le", {} },
    .{ "i16", {} },
    .{ "i16be", {} },
    .{ "i16le", {} },
    .{ "i32", {} },
    .{ "i32be", {} },
    .{ "i32le", {} },
    .{ "i64", {} },
    .{ "i64be", {} },
    .{ "i64le", {} },
    .{ "i8", {} },
    .{ "imag", {} },
    .{ "init_global_temporary_allocator", {} },
    .{ "inject_at", {} },
    .{ "inject_at_elem", {} },
    .{ "inject_at_elem_fixed_capacity_dynamic_array", {} },
    .{ "inject_at_elem_soa", {} },
    .{ "inject_at_elem_string", {} },
    .{ "inject_at_elem_string_fixed_capacity_dynamic_array", {} },
    .{ "inject_at_elems", {} },
    .{ "inject_at_elems_fixed_capacity_dynamic_array", {} },
    .{ "inject_at_elems_soa", {} },
    .{ "inject_at_soa", {} },
    .{ "int", {} },
    .{ "jmag", {} },
    .{ "kmag", {} },
    .{ "len", {} },
    .{ "make", {} },
    .{ "make_aligned", {} },
    .{ "make_dynamic_array", {} },
    .{ "make_dynamic_array_len", {} },
    .{ "make_dynamic_array_len_cap", {} },
    .{ "make_map", {} },
    .{ "make_map_cap", {} },
    .{ "make_multi_pointer", {} },
    .{ "make_slice", {} },
    .{ "make_soa", {} },
    .{ "make_soa_aligned", {} },
    .{ "make_soa_dynamic_array", {} },
    .{ "make_soa_dynamic_array_len", {} },
    .{ "make_soa_dynamic_array_len_cap", {} },
    .{ "make_soa_slice", {} },
    .{ "map_entry", {} },
    .{ "map_insert", {} },
    .{ "map_upsert", {} },
    .{ "max", {} },
    .{ "mem_free", {} },
    .{ "mem_free_all", {} },
    .{ "min", {} },
    .{ "new", {} },
    .{ "new_aligned", {} },
    .{ "new_clone", {} },
    .{ "nil", {} },
    .{ "non_zero_append", {} },
    .{ "non_zero_append_elem", {} },
    .{ "non_zero_append_elem_fixed_capacity_string", {} },
    .{ "non_zero_append_elem_string", {} },
    .{ "non_zero_append_elems", {} },
    .{ "non_zero_append_soa_elem", {} },
    .{ "non_zero_append_soa_elems", {} },
    .{ "non_zero_reserve", {} },
    .{ "non_zero_reserve_dynamic_array", {} },
    .{ "non_zero_reserve_soa", {} },
    .{ "non_zero_resize", {} },
    .{ "non_zero_resize_dynamic_array", {} },
    .{ "non_zero_resize_fixed_capacity_dynamic_array", {} },
    .{ "non_zero_resize_soa", {} },
    .{ "offset_of", {} },
    .{ "offset_of_by_string", {} },
    .{ "ordered_remove", {} },
    .{ "ordered_remove_dynamic_array", {} },
    .{ "ordered_remove_fixed_capacity_dynamic_array", {} },
    .{ "ordered_remove_soa", {} },
    .{ "panic", {} },
    .{ "panic_contextless", {} },
    .{ "pop", {} },
    .{ "pop_dynamic_array", {} },
    .{ "pop_fixed_capacity_dynamic_array", {} },
    .{ "pop_front", {} },
    .{ "pop_front_dynamic_array", {} },
    .{ "pop_front_fixed_capacity_dynamic_array", {} },
    .{ "pop_front_safe", {} },
    .{ "pop_front_safe_dynamic_array", {} },
    .{ "pop_front_safe_fixed_capacity_dynamic_array", {} },
    .{ "pop_front_safe_soa", {} },
    .{ "pop_front_soa", {} },
    .{ "pop_safe", {} },
    .{ "pop_safe_dynamic_array", {} },
    .{ "pop_safe_fixed_capacity_dynamic_array", {} },
    .{ "pop_safe_soa", {} },
    .{ "pop_soa", {} },
    .{ "quaternion", {} },
    .{ "quaternion128", {} },
    .{ "quaternion256", {} },
    .{ "quaternion64", {} },
    .{ "raw_data", {} },
    .{ "raw_soa_footer_dynamic_array", {} },
    .{ "raw_soa_footer_slice", {} },
    .{ "rawptr", {} },
    .{ "real", {} },
    .{ "remove_range", {} },
    .{ "remove_range_dynamic_array", {} },
    .{ "remove_range_fixed_capacity_dynamic_array", {} },
    .{ "reserve", {} },
    .{ "reserve_dynamic_array", {} },
    .{ "reserve_map", {} },
    .{ "reserve_soa", {} },
    .{ "resize", {} },
    .{ "resize_dynamic_array", {} },
    .{ "resize_fixed_capacity_dynamic_array", {} },
    .{ "resize_soa", {} },
    .{ "rune", {} },
    .{ "shrink", {} },
    .{ "shrink_dynamic_array", {} },
    .{ "shrink_map", {} },
    .{ "size_of", {} },
    .{ "soa_unzip", {} },
    .{ "soa_zip", {} },
    .{ "string", {} },
    .{ "string16", {} },
    .{ "swizzle", {} },
    .{ "true", {} },
    .{ "type_info_of", {} },
    .{ "type_of", {} },
    .{ "typeid", {} },
    .{ "typeid_of", {} },
    .{ "u128", {} },
    .{ "u128be", {} },
    .{ "u128le", {} },
    .{ "u16", {} },
    .{ "u16be", {} },
    .{ "u16le", {} },
    .{ "u32", {} },
    .{ "u32be", {} },
    .{ "u32le", {} },
    .{ "u64", {} },
    .{ "u64be", {} },
    .{ "u64le", {} },
    .{ "u8", {} },
    .{ "uint", {} },
    .{ "uintptr", {} },
    .{ "unimplemented", {} },
    .{ "unimplemented_contextless", {} },
    .{ "unordered_remove", {} },
    .{ "unordered_remove_dynamic_array", {} },
    .{ "unordered_remove_fixed_capacity_dynamic_array", {} },
    .{ "unordered_remove_soa", {} },
    .{ "unreachable", {} },
};

const predeclared = std.StaticStringMap(void).initComptime(predeclared_names);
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

const limits_starved: Semantic.Limits = .{
    .binding_count_max = 2,
    .fact_count_max = 2,
    .reference_count_max = 2,
    .scope_count_max = 2,
};

const universe_test = [_][]const u8{ "bool", "false", "int", "nil", "string", "true" };

comptime {
    assert(scope_depth_max < step_max);

    @setEvalBranchQuota(16_384);

    for (1..predeclared_names.len) |index| {
        const ordered = std.mem.order(
            u8,
            predeclared_names[index - 1][0],
            predeclared_names[index][0],
        );

        assert(ordered == .lt);
    }
}

pub fn omitted_position(query: *const OmittedQuery) ?OmittedPosition {
    assert(query.tree.count() <= std.math.maxInt(u32));
    assert(query.tokens.len == query.raw.len);

    const node = deepest_node_at(query.tree, query.tokens, query.offset) orelse return null;
    if (query.tree.kind_at(node) != .identifier_node) return null;
    if (node_decorated(query.tree, node)) return .attribute_or_package;

    const parent = query.tree.parent_of(node) orelse return null;

    switch (query.tree.kind_at(parent)) {
        .field_type, .selector_call_expression => {
            if (query.tree.child_first_of(parent) != node) return .member_access;
        },
        .member_expression => {
            if (query.tree.child_first_of(parent) != node) return .member_access;

            const dot = token_in_node(query.tree, query.raw, parent, .dot) orelse return null;
            if (query.tree.at(node).token_start > dot) return .implicit_selector;
        },
        .polymorphic_type => {
            if (node_followed_by(query.tree, query.raw, node, .equal)) return .polymorphic_argument;
        },
        .call_expression => {
            if (query.tree.child_first_of(parent) == node) {
                if (parent_is_member_tail(query.tree, parent)) return .member_access;
            } else if (node_followed_by(query.tree, query.raw, node, .equal)) {
                return .named_argument;
            } else {}
        },
        .struct_field => {
            if (struct_field_is_omitted(query, .{ .element = parent, .node = node })) {
                return .struct_literal_field;
            }
        },
        .@"struct" => {
            if (query.tree.child_first_of(parent) == node) {
                if (parent_is_member_tail(query.tree, parent)) return .member_access;
            }
        },
        else => {},
    }

    return null;
}

fn brought_into(semantic: *const Semantic, scope: u32, sought: *const Sought) Brought {
    assert(scope < semantic.scope_count());
    assert(sought.name.len > 0);

    const extension = &semantic.extension;
    const held = semantic.scope_at(scope).extension;
    const is_crossed = semantic.scope_at(sought.scope).extension.procedure != held.procedure;
    var index = held.using_last;
    var is_open = false;

    for (0..using_count_max + 1) |_| {
        if (index == none) break;

        const using = &extension.usings[index];

        assert(using.scope == scope);

        index = using.previous;

        if (using.from > sought.offset) continue;
        if (extension.excludes(.{ .home = using.arm, .offset = sought.offset })) continue;

        if (is_crossed) {
            if (!using.is_carried) continue;
        }

        switch (member_in(semantic, using.target, sought)) {
            .absent => {},
            .field => |binding| return .{ .field = binding },
            .open => is_open = true,
        }
    }

    return if (is_open) .open else .absent;
}

fn declared_as(semantic: *const Semantic, sought: *const Sought) Brought {
    assert(sought.scope < semantic.scope_count());
    assert(sought.name.len > 0);

    var scope = sought.scope;

    for (0..semantic.scope_count() + 1) |_| {
        if (scope == none) return .absent;

        const held = semantic.scope_at(scope);
        const declared = declared_in(semantic, scope, sought);
        if (declared != .absent) return declared;

        if (held.dynamic) {
            const brought = brought_into(semantic, scope, sought);
            if (brought != .absent) return brought;
        }

        scope = held.parent;
    }

    return .absent;
}

fn declared_in(semantic: *const Semantic, scope: u32, sought: *const Sought) Brought {
    assert(scope < semantic.scope_count());
    assert(sought.name.len > 0);

    const query: Lookup = .{ .name = sought.name, .source = sought.source };
    const is_item = semantic.scope_at(scope).kind == .item;
    var newest = semantic.binding_newest_in(scope, .value, &query);
    var found: ?u32 = null;

    for (0..declared_step_max) |_| {
        const index = newest orelse {
            return if (found) |binding| .{ .field = binding } else .absent;
        };

        const held = semantic.at(index);

        newest = semantic.binding_older(index, &query);

        if (held.from > sought.offset) continue;

        switch (held.kind) {
            .field => if (is_item) continue,
            .label => continue,
            else => {},
        }

        const home = semantic.extension.homes[index];

        if (semantic.extension.excludes(.{ .home = home, .offset = sought.offset })) continue;
        if (found != null) return .open;
        if (!held.kind.hoists()) return .{ .field = index };

        found = index;
    }

    return .open;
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

fn member_in(semantic: *const Semantic, root: u32, sought: *const Sought) Brought {
    assert(root == none or root < semantic.scope_count());
    assert(sought.name.len > 0);

    if (root == none) return .open;

    const query: Lookup = .{ .name = sought.name, .source = sought.source };
    var is_open = false;
    var pending: [embedded_count_max]u32 = undefined;
    var pending_count: u32 = 1;

    pending[0] = root;

    for (0..embedded_count_max) |visited| {
        if (visited == pending_count) break;

        const scope = pending[visited];

        if (semantic.binding_newest_in(scope, .value, &query)) |binding| {
            switch (semantic.at(binding).kind) {
                .field, .member => return .{ .field = binding },
                else => {},
            }
        }

        var index = semantic.scope_at(scope).extension.using_last;

        for (0..using_count_max + 1) |_| {
            if (index == none) break;

            const using = &semantic.extension.usings[index];

            index = using.previous;

            if (using.target == none) {
                is_open = true;

                continue;
            }

            const seen = std.mem.findScalar(u32, pending[0..pending_count], using.target);
            if (seen != null) continue;

            if (pending_count == embedded_count_max) {
                is_open = true;

                continue;
            }

            pending[pending_count] = using.target;
            pending_count += 1;
        }
    }

    return if (is_open) .open else .absent;
}

fn names_brought_field(semantic: *const Semantic, sought: *const Sought) bool {
    assert(sought.scope < semantic.scope_count());
    assert(sought.name.len > 0);

    var scope = sought.scope;

    for (0..semantic.scope_count() + 1) |_| {
        if (scope == none) return false;

        const held = semantic.scope_at(scope);

        if (held.dynamic) {
            if (brought_into(semantic, scope, sought) == .field) return true;
        }

        scope = held.parent;
    }

    return false;
}

fn node_decorated(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .identifier_node);

    var held: ?u32 = node;

    for (0..step_max) |_| {
        const current = held orelse return false;

        switch (tree.kind_at(current)) {
            .attribute, .attributes, .package_declaration => return true,
            else => {},
        }

        held = tree.parent_of(current);
    }

    return false;
}

fn token_in_node(tree: *const Tree, raw: []const Kind, node: u32, wanted: Kind) ?u32 {
    assert(node < tree.count());
    assert(wanted.is_token());

    const held = tree.at(node);

    assert(held.token_end <= raw.len);

    for (held.token_start..held.token_end) |index| {
        if (raw[index] == wanted) return @intCast(index);
    }

    return null;
}

fn node_followed_by(tree: *const Tree, raw: []const Kind, node: u32, wanted: Kind) bool {
    assert(node < tree.count());
    assert(raw.len <= std.math.maxInt(u32));
    assert(wanted.is_token());

    var position = tree.at(node).token_end;

    for (position..raw.len) |_| {
        const held = raw[position];
        if (!held.is_trivia()) return held == wanted;

        position += 1;
    }

    return false;
}

fn parent_is_member_tail(tree: *const Tree, parent: u32) bool {
    assert(parent < tree.count());

    const kind = tree.kind_at(parent);

    assert(kind == .@"struct" or kind == .call_expression);

    const above = tree.parent_of(parent) orelse return false;

    return switch (tree.kind_at(above)) {
        .member_expression, .selector_call_expression => tree.child_first_of(above) != parent,
        else => false,
    };
}

fn struct_field_is_omitted(
    query: *const OmittedQuery,
    options: struct { element: u32, node: u32 },
) bool {
    assert(query.tree.kind_at(options.element) == .struct_field);
    assert(query.tree.kind_at(options.node) == .identifier_node);

    const assigned = token_in_node(
        query.tree,
        query.raw,
        options.element,
        .equal,
    ) orelse return false;

    if (query.tree.child_first_of(options.element) != options.node) return false;
    if (query.tree.at(options.node).token_start > assigned) return false;

    const literal = query.tree.parent_of(options.element) orelse return true;
    if (query.tree.kind_at(literal) != .@"struct") return true;
    if (token_in_node(query.tree, query.raw, literal, .bracket_open) != null) return false;

    const brace = token_in_node(query.tree, query.raw, literal, .brace_open) orelse return true;
    const named = query.tree.child_first_of(literal) orelse return true;
    if (query.tree.kind_at(named) != .identifier_node) return true;
    if (query.tree.at(named).token_start > brace) return true;

    return !named_type_is_indexable(query, named);
}

fn named_type_is_indexable(query: *const OmittedQuery, named: u32) bool {
    assert(query.tree.kind_at(named) == .identifier_node);
    assert(query.tree.count() < none);

    const spelled = query.tree.at(named).span(Token, query.tokens);
    const name = spelled.text(query.source);
    var indexable = false;

    for (0..query.tree.count()) |position| {
        const node: u32 = @intCast(position);
        if (query.tree.kind_at(node) != .const_type_declaration) continue;

        const ident = query.tree.child_first_of(node) orelse continue;
        if (query.tree.kind_at(ident) != .identifier_node) continue;

        const declared = query.tree.at(ident).span(Token, query.tokens).text(query.source);
        if (!std.mem.eql(u8, declared, name)) continue;
        if (!const_type_visible_at(query, .{ .node = node, .offset = spelled.offset })) continue;
        if (!const_type_is_indexable(query, node)) return false;

        indexable = true;
    }

    return indexable;
}

fn const_type_visible_at(
    query: *const OmittedQuery,
    bounds: struct { node: u32, offset: u32 },
) bool {
    assert(query.tree.kind_at(bounds.node) == .const_type_declaration);
    assert(bounds.offset <= query.source.len);

    const parent = query.tree.parent_of(bounds.node) orelse return true;
    if (query.tree.kind_at(parent) == .source_file) return true;

    const span = query.tree.at(parent).span(Token, query.tokens);
    return bounds.offset >= span.offset and bounds.offset < span.end();
}

fn const_type_is_indexable(query: *const OmittedQuery, node: u32) bool {
    assert(query.tree.kind_at(node) == .const_type_declaration);
    assert(query.tokens.len == query.raw.len);

    var child = query.tree.child_first_of(node);

    for (0..query.tree.count()) |_| {
        const held = child orelse return false;

        if (query.tree.kind_at(held) == .type) {
            const inner = query.tree.child_first_of(held) orelse return false;

            return switch (query.tree.kind_at(inner)) {
                .array_type, .map_type, .matrix_type => true,
                else => false,
            };
        }

        child = query.tree.sibling_next_of(held);
    }

    return false;
}

fn declares_a_type(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .bit_field_declaration,
        .const_declaration,
        .const_type_declaration,
        .enum_declaration,
        .struct_declaration,
        .union_declaration,
        => true,
        else => false,
    };
}

fn scope_kind_of(kind: Kind) ?Rules.ScopeKind {
    assert(kind.is_node());

    const scope_kind: ?Rules.ScopeKind = switch (kind) {
        .asm_template, .procedure, .procedure_type => .procedure,
        .bit_field_declaration, .enum_declaration, .enum_type => .item,
        .struct_declaration, .union_declaration => .item,
        .struct_type => .item,
        .block, .for_statement, .if_statement => .block,
        .switch_case, .switch_statement => .block,
        else => null,
    };

    if (kind == .procedure_type) assert(scope_kind.? == .procedure);
    if (kind == .foreign_block) assert(scope_kind == null);
    if (kind == .when_statement) assert(scope_kind == null);

    return scope_kind;
}

fn package_of(source: []const u8, specifier: Span) Span {
    assert(specifier.end() <= source.len);

    const text = specifier.text(source);
    var start: u32 = 0;

    for (text, 0..) |byte, index| {
        switch (byte) {
            ':', '/' => start = @intCast(index + 1),
            else => {},
        }
    }

    assert(start <= specifier.length);

    return .{ .offset = specifier.offset + start, .length = specifier.length - start };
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

fn targets_expect(
    read: *const struct { name: []const u8, source: []const u8 },
    lines: []const ?u32,
) !void {
    assert(read.name.len > 0);
    assert(lines.len > 0);

    var fixture: Fixture = undefined;
    var found_count: usize = 0;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(read.source));

    for (fixture.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(read.source), read.name)) continue;

        const line: ?u32 = switch (reference.resolution) {
            .bound => |index| line: {
                const target = fixture.semantic.at(index).name.offset;
                break :line @intCast(std.mem.countScalar(u8, read.source[0..target], '\n') + 1);
            },
            else => null,
        };

        try std.testing.expect(found_count < lines.len);
        try std.testing.expectEqual(lines[found_count], line);

        found_count += 1;
    }

    try std.testing.expectEqual(lines.len, found_count);
}

fn fixture_expect(source: []const u8, expected: *const Expected) !void {
    assert(source.len > 0);
    assert(expected.scopes.len > 0);

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect(expected);
}

test "a file scope declaration is read from anywhere in the file" {
    try fixture_expect(declarations_source, &.{
        .bindings = &declarations_bindings,
        .facts = &declarations_facts,
        .references = &declarations_references,
        .scopes = &declarations_scopes,
    });
}

test "a foreign block binds each entry into the file that holds it" {
    try fixture_expect(foreign_source, &.{
        .bindings = &foreign_bindings,
        .facts = &foreign_facts,
        .references = &foreign_references,
        .scopes = &foreign_scopes,
    });
}

test "a procedure names its parameters its results and its locals" {
    try fixture_expect(procedures_source, &.{
        .bindings = &procedures_bindings,
        .facts = &procedures_facts,
        .references = &procedures_references,
        .scopes = &procedures_scopes,
    });
}

test "a using leaves an unresolved name a maybe rather than a mistake" {
    try fixture_expect(using_source, &.{
        .bindings = &using_bindings,
        .facts = &using_facts,
        .references = &using_references,
        .scopes = &using_scopes,
    });
}

test "a using statement brings a field in front of an outer declaration" {
    const inner =
        \\package p
        \\
        \\Inner :: struct { x: int }
        \\Box :: struct { point: []int }
        \\
        \\f :: proc(box: Box, point: Inner, ok: bool) {
        \\    if ok { using box; copied := point }
        \\    copied := point
        \\    { using box; other := ok }
        \\    { before := point; using box }
        \\}
        \\
    ;
    const unread =
        \\package p
        \\
        \\import "core:os"
        \\
        \\outer :: 1
        \\
        \\f :: proc(info: os.File_Info) {
        \\    before := outer
        \\    using info
        \\    after := outer + len("a")
        \\}
        \\
    ;

    try targets_expect(&.{ .name = "point", .source = inner }, &.{ null, 6, 6 });
    try targets_expect(&.{ .name = "ok", .source = inner }, &.{ 6, 6 });
    try targets_expect(&.{ .name = "outer", .source = unread }, &.{ 5, null });
    try targets_expect(&.{ .name = "info", .source = unread }, &.{7});
}

test "every form of using reads the struct its value spells" {
    const head =
        \\package p
        \\
        \\Base :: struct { deep: int }
        \\Box :: struct { x: int, using base: Base, held: ^Base, inner: struct { nested: int } }
        \\Pair :: struct($T: typeid) { x: T }
        \\Alias :: Box
        \\Far :: distinct Box
        \\
    ;
    const tail =
        \\
        \\x, deep, nested, T, other :: 1, 2, 3, 4, 5
        \\
    ;
    const brought = [_]struct { []const u8, []const u8 }{
        .{ "f :: proc(using box: Box) { a := x; b := other }", "x" },
        .{ "f :: proc(using box: Box) { a := deep; b := other }", "deep" },
        .{ "f :: proc(using box := Box{}) { a := x; b := other }", "x" },
        .{ "f :: proc(box: ^Box) { using box; a := deep; b := other }", "deep" },
        .{ "f :: proc(box: Alias) { using box; a := x; b := other }", "x" },
        .{ "f :: proc(box: Far) { using box; a := deep; b := other }", "deep" },
        .{ "f :: proc(box: Pair(int)) { using box; a := x; b := T; c := other }", "x" },
        .{ "f :: proc(box: Box) { using box.inner; a := nested; b := other + x }", "nested" },
        .{ "f :: proc(box: Box) { using box.held; a := deep; b := other + x }", "deep" },
        .{ "f :: proc(box: Box) { using box; using inner; a := nested; b := other }", "nested" },
        .{ "f :: proc() { using box: Box; a := x; b := other }", "x" },
        .{ "f :: proc() { using box := Box{}; a := x; b := other }", "x" },
        .{ "f :: proc() { box := new(Box); using box; a := x; b := other }", "x" },
        .{ "f :: proc(at: ^Box) { box := at^; using box; a := x; b := other }", "x" },
        .{ "f :: proc() { box: struct { x: int }; using box; a := x; b := other }", "x" },
        .{ "f :: proc(box: Box) { when A { using box }; a := x; b := other }", "x" },
        .{ "f :: proc(all: []Box) { for box in all { using box; a := x; b := other } }", "x" },
        .{ "f :: proc() { all: #soa[2]Box; for &v in all { using v; a := x; b := other } }", "x" },
        .{ "f :: proc(all: []^Box) { for v in all { using v; a := deep; b := other } }", "deep" },
    };

    for (brought) |case| {
        var bytes: [1 << 10]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&bytes);

        try writer.print("{s}{s}\n{s}", .{ head, case[0], tail });

        try targets_expect(&.{ .name = case[1], .source = writer.buffered() }, &.{null});
        try targets_expect(&.{ .name = "other", .source = writer.buffered() }, &.{10});
    }
}

test "a using reaches only what follows it in its own procedure" {
    const values =
        \\package p
        \\
        \\x :: 100
        \\Box :: struct { x: int }
        \\
        \\f :: proc(box: Box) {
        \\    using box
        \\    g :: proc() -> int { return x }
        \\    { x := 5; a := x }
        \\    b := x
        \\}
        \\
    ;
    const types =
        \\package p
        \\
        \\East, PI, other :: 1, 2, 3
        \\Dir :: enum { North, East }
        \\
        \\f :: proc() {
        \\    using Dir
        \\    g :: proc() -> int { return East + other }
        \\}
        \\
    ;
    const arms =
        \\package p
        \\
        \\x :: 100
        \\Box :: struct { x: int }
        \\
        \\f :: proc(box: Box) {
        \\    when A { using box; a := x } else { b := x }
        \\}
        \\
    ;
    const fields =
        \\package p
        \\
        \\nested :: 100
        \\Box :: struct { inner: struct { nested: int } }
        \\
        \\f :: proc(box: Box) {
        \\    using box
        \\    a := nested
        \\}
        \\
    ;

    const signature =
        \\package p
        \\
        \\x :: 100
        \\Kind :: int
        \\Box :: struct { x: int, Kind: string }
        \\
        \\f :: proc(using box: Box, y := x) -> Kind {
        \\    return x
        \\}
        \\
    ;

    try targets_expect(&.{ .name = "x", .source = values }, &.{ 3, 9, null });
    try targets_expect(&.{ .name = "x", .source = signature }, &.{ 3, null });
    try targets_expect(&.{ .name = "Kind", .source = signature }, &.{4});
    try targets_expect(&.{ .name = "East", .source = types }, &.{null});
    try targets_expect(&.{ .name = "other", .source = types }, &.{3});
    try targets_expect(&.{ .name = "x", .source = arms }, &.{ null, 3 });
    try targets_expect(&.{ .name = "nested", .source = fields }, &.{3});
}

test "a builtin name stays a builtin unless a using brings a field of that name" {
    const source =
        \\package p
        \\
        \\Lens :: struct { len: int }
        \\
        \\f :: proc(lens: Lens, slice: other.Slice) {
        \\    { using slice; a := cap(slice) }
        \\    { using lens; b := len }
        \\}
        \\
    ;
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    var found: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "cap")) {
            try std.testing.expectEqual(.builtin, reference.resolution);
        } else if (std.mem.eql(u8, name, "len")) {
            try std.testing.expectEqual(.maybe, reference.resolution);
        } else {
            continue;
        }

        found += 1;
    }

    try std.testing.expectEqual(2, found);
}

test "a scope reads a fixed number of using statements and leaves the rest open" {
    var bytes: [1 << 12]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&bytes);

    try writer.writeAll("package p\n\nouter :: 1\nBox :: struct { x: int }\n\n");
    try writer.writeAll("f :: proc(box: Box) {\n");

    for (0..using_count_max) |_| try writer.writeAll("    using box\n");

    try writer.writeAll("    a := outer\n    using box\n    b := outer\n}\n");
    try targets_expect(&.{ .name = "outer", .source = writer.buffered() }, &.{ 3, null });
}

test "a nested constant is read from inside its own body" {
    const source = "package p\n\nouter :: proc() {\n" ++
        "\tinner :: proc(a: int) -> bool {\n\t\treturn inner(a)\n\t}\n\n\tx := inner(1)\n}\n";

    var fixture: Fixture = undefined;
    var bound: u32 = 0;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    for (fixture.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "inner")) continue;

        try std.testing.expect(reference.resolution == .bound);

        bound += 1;
    }

    try std.testing.expectEqual(2, bound);
}

test "an exclusive or assignment stores into its target" {
    const source = "package p\n\nrun :: proc() {\n\tcount: u32 = 12\n\tcount ~= 5\n}\n";
    var fixture: Fixture = undefined;
    var stored: u32 = 0;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    for (fixture.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "count")) continue;

        try std.testing.expect(reference.resolution == .bound);
        try std.testing.expectEqual(.store, reference.context);

        stored += 1;
    }

    try std.testing.expectEqual(1, stored);
}

test "every name left of an assignment operator is stored, and none right of it" {
    const source = "package p\n\nrun :: proc(held, kept: int) {\n\tone, two, three: int\n" ++
        "\tone, two = held, kept\n\t(three) = held\n\t(one) += kept\n" ++
        "\tpoint.x, three = held, kept\n\trow[kept], one = 1, 2\n" ++
        "\tfor one, two = kept, held; three < held; one, two = held, kept {}\n" ++
        "\tif two, three = kept, held; held < kept {}\n}\n";
    var fixture: Fixture = undefined;
    var stored_count: u32 = 0;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);
        const read = std.mem.eql(u8, name, "held") or std.mem.eql(u8, name, "kept");

        if (reference.resolution != .bound) continue;

        const compared = std.mem.startsWith(u8, source[reference.name.end()..], " < held;");
        const loaded = read or compared;
        const expected: Context = if (loaded) .load else .store;

        try std.testing.expectEqual(expected, reference.context);

        if (reference.context == .store) stored_count += 1;
    }

    try std.testing.expectEqual(12, stored_count);
}

test "a list of any length declares each of its names" {
    const name_count = 512;
    const Shape = struct { head: []const u8, tail: []const u8 };

    const shapes = [_]Shape{
        .{ .head = "package p\n\nf :: proc(", .tail = ": int) {}\n" },
        .{ .head = "package p\n\nS :: struct { ", .tail = ": int }\n" },
        .{ .head = "package p\n\n", .tail = ": int\n" },
        .{ .head = "package p\n\n", .tail = " :: 1\n" },
    };

    for (shapes) |shape| {
        var buffer: [16 * name_count]u8 = undefined;
        var writer: std.Io.Writer = .fixed(&buffer);
        var fixture: Fixture = undefined;

        try writer.writeAll(shape.head);

        for (0..name_count) |index| {
            if (index > 0) try writer.writeAll(", ");
            try writer.print("name_{d}", .{index});
        }

        try writer.writeAll(shape.tail);

        try fixture.init(&limits_fixture);
        defer fixture.deinit();

        try std.testing.expectEqual(.complete, try fixture.build(writer.buffered()));

        var found: u32 = 0;

        for (0..fixture.semantic.count()) |index| {
            const binding = fixture.semantic.at(@intCast(index));
            const spelled = binding.name.text(writer.buffered());

            found += @intFromBool(std.mem.startsWith(u8, spelled, "name_"));
        }

        try std.testing.expectEqual(name_count, found);

        for (fixture.semantic.reference_slice()) |reference| {
            try std.testing.expectEqualStrings("int", reference.name.text(writer.buffered()));
        }
    }
}

test "each name of a list takes the value at its place" {
    const source = "package p\n\nmain :: proc() {\n" ++
        "\tone, _, two := 1, 2, #force_inline proc() {}\n\tthree: int = 3\n" ++
        "\tfour, five := next()\n\tsix: int\n}\n\nseven, eight :: 7, 8\n";

    const expected = [_]struct { []const u8, ?[]const u8 }{
        .{ "one", "1" },
        .{ "two", "proc() {}" },
        .{ "three", "3" },
        .{ "four", "next()" },
        .{ "five", null },
        .{ "six", null },
        .{ "seven", "7" },
        .{ "eight", "8" },
    };

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    var found_count: u32 = 0;

    for (0..fixture.semantic.count()) |index| {
        const name = fixture.semantic.at(@intCast(index)).name.text(source);

        for (expected) |entry| {
            if (!std.mem.eql(u8, name, entry[0])) continue;

            const node = fixture.semantic.extension.values[index];

            const spelled: ?[]const u8 = if (node == none)
                null
            else
                fixture.tree.at(node).span(Token, fixture.tokens.slice()).text(source);

            try std.testing.expectEqualDeep(entry[1], spelled);

            found_count += 1;
        }
    }

    try std.testing.expectEqual(expected.len, found_count);
}

test "an assignment with more targets than a name list holds stores each of them" {
    const target_count = 512;
    var buffer: [16 * target_count]u8 = undefined;
    var writer: std.Io.Writer = .fixed(&buffer);
    var fixture: Fixture = undefined;

    try writer.writeAll("package p\n\nrun :: proc(held: int) {\n\t");

    for (0..target_count) |index| {
        try writer.print("{s}held", .{if (index == 0) "" else ", "});
    }

    try writer.writeAll(" = next()\n}\n");

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(writer.buffered()));

    var stored_count: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        if (reference.context == .store) stored_count += 1;
    }

    try std.testing.expectEqual(target_count, stored_count);
}

test "a procedure type constant is declared once and read by name" {
    const source = "package p\n\nRun :: proc(a, b, c, d, e, f, g, h: i32)\n\n" ++
        "wide :: proc(a, b, c, d, e, f, g, h: i32) {}\n\n" ++
        "main :: proc() {\n\tcallback: Run = wide\n\t_ = callback\n}\n";
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try std.testing.expectEqual(1, fixture.declared_count("Run"));
    try std.testing.expectEqual(1, fixture.bound_count("Run"));
    try std.testing.expectEqual(1, fixture.bound_count("wide"));

    for (fixture.semantic.binding_slice()) |binding| {
        if (!std.mem.eql(u8, binding.name.text(source), "Run")) continue;

        try std.testing.expectEqual(.@"const", binding.kind);
    }
}

test "an asm template scopes its parameters and declares a typed specification" {
    const source = "package p\n\n" ++
        "f :: asm(a: i32) -> (r: i32) [x: i32 = %eax] { mov x, a; mov r, x }\n\n" ++
        "h :: asm(b: i32) [b = %ecx] { inc b }\n\n" ++
        "g :: proc() -> i32 {\n\treturn a\n}\n";
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try std.testing.expectEqual(1, fixture.declared_count("x"));
    try std.testing.expectEqual(1, fixture.declared_count("b"));
    try std.testing.expectEqual(2, fixture.bound_count("x"));
    try std.testing.expectEqual(1, fixture.bound_count("r"));
    try std.testing.expectEqual(2, fixture.bound_count("b"));
    try std.testing.expectEqual(1, fixture.bound_count("a"));

    var unbound: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "a")) continue;
        if (reference.resolution != .bound) unbound += 1;
    }

    try std.testing.expectEqual(1, unbound);
}

test "a group of names declares each name and reads only its defaults" {
    const source = "package p\n\nLIMIT :: 1\n\nBase :: struct {\n\tkind: int,\n}\n\n" ++
        "Vector :: struct {\n\tx, y: int,\n\tusing base: Base,\n}\n\n" ++
        "run :: proc(one, two: int, count := LIMIT, other: int = LIMIT) -> int {\n" ++
        "\treturn one + two + count + other\n}\n\n" ++
        "copy :: proc(#no_alias target, #no_alias origin: ^int) {\n\ttarget^ = origin^\n}\n";

    const names = [_][]const u8{
        "LIMIT",
        "base",
        "count",
        "kind",
        "one",
        "origin",
        "other",
        "target",
        "two",
        "x",
        "y",
    };

    const reads = [_]u32{ 2, 0, 1, 0, 1, 1, 1, 1, 1, 0, 0 };
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    for (names, reads) |name, read| {
        try std.testing.expectEqual(1, fixture.declared_count(name));
        try std.testing.expectEqual(read, fixture.bound_count(name));
    }

    for (fixture.semantic.reference_slice()) |reference| {
        for (fixture.semantic.binding_slice()) |binding| {
            try std.testing.expect(reference.name.offset != binding.name.offset);
        }
    }
}

test "omitted odin name positions are classified and left out of references" {
    const source =
        \\package sample
        \\
        \\Kind :: enum { Alpha }
        \\
        \\Holder :: struct {
        \\    value: int,
        \\    call: proc(x: int) -> int,
        \\}
        \\
        \\@(private)
        \\helper :: proc(arg: int) -> int {
        \\    return arg
        \\}
        \\
        \\work :: proc(h: Holder, local: int) -> int {
        \\    k: Kind = .Alpha
        \\    _ = Holder{value = local}
        \\    _ = h.call(local)
        \\    _ = helper(arg = local)
        \\    _ = k
        \\    return h.value
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    const OmittedCase = struct { adjust: u32 = 0, expected: OmittedPosition, marker: []const u8 };

    const cases = [_]OmittedCase{
        .{ .expected = .attribute_or_package, .marker = "sample" },
        .{ .expected = .attribute_or_package, .marker = "private)" },
        .{ .adjust = 1, .expected = .implicit_selector, .marker = ".Alpha" },
        .{ .expected = .struct_literal_field, .marker = "value = local" },
        .{ .adjust = 2, .expected = .member_access, .marker = "h.call(" },
        .{ .adjust = 2, .expected = .member_access, .marker = "h.value" },
        .{ .expected = .named_argument, .marker = "arg = local" },
    };

    for (cases) |case| {
        const offset: u32 = @intCast(std.mem.find(u8, source, case.marker).? + case.adjust);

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
    }
}

test "every reference resolves into a scope on its own chain" {
    const sources = [_][]const u8{
        declarations_source,
        foreign_source,
        procedures_source,
        using_source,
    };

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    for (sources) |source| {
        try std.testing.expectEqual(.complete, try fixture.build(source));

        const scopes = fixture.semantic.scope_slice();

        for (fixture.semantic.reference_slice()) |reference| {
            const index = switch (reference.resolution) {
                .bound => |held| held,
                .builtin, .external, .maybe, .unresolved => continue,
            };

            const binding = fixture.semantic.at(index);
            var scope = reference.scope;
            var walked = false;

            for (0..scope_depth_max + 1) |_| {
                if (scope == none) break;

                if (scope == binding.scope) {
                    walked = true;

                    break;
                }

                scope = scopes[scope].parent;
            }

            try std.testing.expect(walked);
        }
    }
}

test "a compound literal element reads the name it spells unless it names a struct field" {
    const source =
        \\package p
        \\
        \\Labels :: map[string]int
        \\Distinct :: distinct map[string]int
        \\
        \\Point :: struct {
        \\    x: int,
        \\    y: int,
        \\}
        \\
        \\run :: proc(count: int, key: string) {
        \\    first :: 0
        \\    pair := [2]int{count, count}
        \\    point := Point{count, count}
        \\    named := Point{x = count, y = count}
        \\    indexed := [2]int{first = count}
        \\    labels := Labels{key = count}
        \\    distinct_labels := Distinct{key = count}
        \\    _ = pair
        \\    _ = point
        \\    _ = named
        \\    _ = indexed
        \\    _ = labels
        \\    _ = distinct_labels
        \\}
        \\
        \\shadowed :: proc(key: string) {
        \\    Labels :: struct {
        \\        key: string,
        \\    }
        \\
        \\    labels := Labels{key = key}
        \\    _ = labels
        \\}
        \\
    ;

    var fixture: Fixture = undefined;
    var fields: u32 = 0;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "x")) fields += 1;
        if (std.mem.eql(u8, name, "y")) fields += 1;
    }

    try std.testing.expectEqual(9, fixture.bound_count("count"));
    try std.testing.expectEqual(1, fixture.bound_count("first"));
    try std.testing.expectEqual(3, fixture.bound_count("key"));
    try std.testing.expectEqual(0, fields);
}

test "a type switch binds its value and pointer captures only inside its cases" {
    const source =
        \\package p
        \\
        \\run :: proc(value: any) {
        \\    switch chosen in value {
        \\    case int:
        \\        _ = chosen
        \\    case:
        \\        _ = chosen
        \\    }
        \\    _ = chosen
        \\
        \\    switch &mutated in value {
        \\    case int:
        \\        mutated = 2
        \\    case:
        \\    }
        \\    _ = mutated
        \\
        \\    #partial switch tagged in value {
        \\    case int:
        \\        _ = tagged
        \\    }
        \\
        \\    switch unused in value {}
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try std.testing.expectEqual(1, fixture.declared_count("chosen"));
    try std.testing.expectEqual(2, fixture.bound_count("chosen"));
    try std.testing.expectEqual(1, fixture.declared_count("mutated"));
    try std.testing.expectEqual(1, fixture.bound_count("mutated"));
    try std.testing.expectEqual(1, fixture.declared_count("tagged"));
    try std.testing.expectEqual(1, fixture.bound_count("tagged"));
    try std.testing.expectEqual(1, fixture.declared_count("unused"));
    try std.testing.expectEqual(0, fixture.bound_count("unused"));
    try std.testing.expectEqual(4, fixture.bound_count("value"));

    var unresolved_chosen: u32 = 0;
    var unresolved_mutated: u32 = 0;
    var stored_mutated: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "chosen")) {
            if (reference.resolution == .unresolved) unresolved_chosen += 1;
        }

        if (std.mem.eql(u8, name, "mutated")) {
            if (reference.resolution == .unresolved) unresolved_mutated += 1;

            if (reference.resolution == .bound) {
                if (reference.context == .store) stored_mutated += 1;
            }
        }

        for (fixture.semantic.binding_slice()) |binding| {
            try std.testing.expect(reference.name.offset != binding.name.offset);
        }
    }

    try std.testing.expectEqual(1, unresolved_chosen);
    try std.testing.expectEqual(1, unresolved_mutated);
    try std.testing.expectEqual(1, stored_mutated);
}

test "a type switch capture shadows an outer binding only in its cases" {
    const source =
        \\package p
        \\
        \\run :: proc(item: any, entry: any, source_value: any) {
        \\    switch item in item {
        \\    case int:
        \\        _ = item
        \\    case:
        \\        _ = item
        \\    }
        \\    _ = item
        \\
        \\    switch &entry in entry {
        \\    case int:
        \\        entry = 1
        \\    }
        \\    _ = entry
        \\
        \\    switch &target in &source_value {
        \\    case int:
        \\        target = 2
        \\    }
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try std.testing.expectEqual(2, fixture.declared_count("item"));
    try std.testing.expectEqual(2, fixture.declared_count("entry"));
    try std.testing.expectEqual(1, fixture.declared_count("target"));
    try std.testing.expectEqual(1, fixture.declared_count("source_value"));
    try std.testing.expectEqual(1, fixture.bound_count("target"));
    try std.testing.expectEqual(1, fixture.bound_count("source_value"));

    var item_targets: [4]u32 = undefined;
    var item_count: u32 = 0;
    var entry_targets: [3]u32 = undefined;
    var entry_count: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);

        if (std.mem.eql(u8, name, "item")) {
            item_targets[item_count] = reference.resolution.bound;
            item_count += 1;
        }

        if (std.mem.eql(u8, name, "entry")) {
            entry_targets[entry_count] = reference.resolution.bound;
            entry_count += 1;
        }
    }

    try std.testing.expectEqual(4, item_count);
    try std.testing.expectEqual(item_targets[0], item_targets[3]);
    try std.testing.expectEqual(item_targets[1], item_targets[2]);
    try std.testing.expect(item_targets[0] != item_targets[1]);

    try std.testing.expectEqual(3, entry_count);
    try std.testing.expectEqual(entry_targets[0], entry_targets[2]);
    try std.testing.expect(entry_targets[0] != entry_targets[1]);
}

test "a use binds the declaration of its own when branch or an outer one" {
    const files =
        \\package p
        \\
        \\when ODIN_OS == .Windows {
        \\    Handle :: distinct rawptr
        \\    close :: proc(h: Handle) {}
        \\} else when ODIN_OS == .Darwin {
        \\    Handle :: distinct i32
        \\    close :: proc(h: Handle) {}
        \\} else {
        \\    Handle :: distinct int
        \\    close :: proc(h: Handle) {}
        \\}
        \\
        \\open :: proc() -> Handle
        \\
    ;
    const locals =
        \\package p
        \\
        \\f :: proc(arg: int) -> int {
        \\    when ODIN_DEBUG {
        \\        arg := arg
        \\        when ODIN_TEST {
        \\            inner := arg
        \\            return inner
        \\        } else {
        \\            return inner
        \\        }
        \\    } else {
        \\        arg := arg + 1
        \\        return arg
        \\    }
        \\}
        \\
    ;
    const bodies = "package p\n\nf :: proc(arg: int) {\n\twhen A do arg := arg\n" ++
        "\telse do arg := arg\n}\n";

    try targets_expect(&.{ .name = "Handle", .source = files }, &.{ 4, 7, 10, 10 });
    try targets_expect(&.{ .name = "arg", .source = locals }, &.{ 3, 5, 3, 13 });
    try targets_expect(&.{ .name = "inner", .source = locals }, &.{ 7, null });
    try targets_expect(&.{ .name = "arg", .source = bodies }, &.{ 3, 3 });
}

test "a name behind the sign of a declaration is a load" {
    const source =
        \\package p
        \\
        \\LIMIT :: 4
        \\
        \\@(private)
        \\value := LIMIT
        \\
        \\@(private)
        \\a, b := LIMIT, LIMIT
        \\
        \\plain := LIMIT
        \\typed: int = LIMIT
        \\ONE, TWO :: LIMIT, LIMIT
        \\
        \\use :: proc() -> int {
        \\    return LIMIT + TWO
        \\}
        \\
    ;

    try targets_expect(&.{ .name = "LIMIT", .source = source }, &.{ 3, 3, 3, 3, 3, 3, 3, 3 });
    try targets_expect(&.{ .name = "TWO", .source = source }, &.{13});
}

test "a constant with a spelled type has the class of its value" {
    const source =
        \\package p
        \\
        \\LOW: f64 : 1.5
        \\Alias: typeid : f64
        \\run: proc() : proc() {}
        \\LEFT, RIGHT: int : 1, 2
        \\
    ;

    const Case = struct { class: BindingClass, name: []const u8 };

    const cases = [_]Case{
        .{ .class = .constant, .name = "LOW" },
        .{ .class = .type, .name = "Alias" },
        .{ .class = .function, .name = "run" },
        .{ .class = .constant, .name = "LEFT" },
        .{ .class = .constant, .name = "RIGHT" },
    };

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    for (cases, fixture.semantic.binding_slice()) |case, binding| {
        try std.testing.expectEqualStrings(case.name, binding.name.text(source));
        try std.testing.expectEqual(case.class, Rules.class_of(binding.kind));
    }
}

test "a foreign import declares its name whatever its list holds" {
    const source =
        \\package p
        \\
        \\LIB :: "a"
        \\foreign import one "system:c"
        \\foreign import two { LIB }
        \\foreign import three { LIB when LIB != "a" else "b.lib" }
        \\foreign import four { "x.lib" when LIB == "a" else "y.lib", "z.lib" }
        \\
        \\foreign one { a :: proc() --- }
        \\foreign two { b :: proc() --- }
        \\foreign three { c :: proc() --- }
        \\foreign four { d :: proc() --- }
        \\
    ;

    try targets_expect(&.{ .name = "one", .source = source }, &.{4});
    try targets_expect(&.{ .name = "two", .source = source }, &.{5});
    try targets_expect(&.{ .name = "three", .source = source }, &.{6});
    try targets_expect(&.{ .name = "four", .source = source }, &.{7});

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    const specifiers = [_][]const u8{ "system:c", "b.lib", "x.lib" };
    const facts = fixture.semantic.fact_slice();

    try std.testing.expectEqual(specifiers.len, facts.len);

    for (specifiers, facts) |specifier, fact| {
        try std.testing.expectEqualStrings(specifier, fact.specifier.text(source));
    }
}

test "context is a builtin, and names that only the documentation spells are not" {
    const source =
        \\package p
        \\
        \\f :: proc() {
        \\    x := context.allocator
        \\    context.user_index = 1
        \\    c := context
        \\    _ = ODIN_TILDE
        \\    _ = offset_of_member
        \\    _ = offset_of_selector
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));

    var context_count: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        const is_context = std.mem.eql(u8, reference.name.text(source), "context");
        const wanted: Resolution = if (is_context) .builtin else .unresolved;

        try std.testing.expectEqual(wanted, reference.resolution);

        context_count += @intFromBool(is_context);
    }

    try std.testing.expectEqual(3, context_count);
}

test "branches past the scope limit are reported and hide nothing" {
    const source = "package p\n\nwhen A {\n\tx :: 1\n} else {\n\tx :: 2\n}\n";
    var limits = limits_fixture;
    var fixture: Fixture = undefined;

    limits.scope_count_max = 1;

    try fixture.init(&limits);
    defer fixture.deinit();

    const built = try fixture.build(source);

    try std.testing.expectEqual(Structure{ .truncated = .scopes }, built);
    try std.testing.expectEqual(2, fixture.declared_count("x"));
}

test "anonymous underscore and value switches bind no type switch capture" {
    const source =
        \\package p
        \\
        \\run :: proc(value: any, plain: int, member: int, group: bit_set[0..=3]) {
        \\    switch in value {
        \\    case int:
        \\    }
        \\
        \\    switch _ in value {
        \\    case int:
        \\    }
        \\
        \\    switch &_ in value {
        \\    case int:
        \\    }
        \\
        \\    switch plain {
        \\    case 1:
        \\        _ = plain
        \\    }
        \\
        \\    switch initial := plain; initial {
        \\    case 1:
        \\        _ = initial
        \\    }
        \\
        \\    switch (member in group) {
        \\    case true:
        \\        _ = member
        \\    }
        \\
        \\    switch flag := (member in group); flag {
        \\    case true:
        \\        _ = flag
        \\    }
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try std.testing.expectEqual(1, fixture.declared_count("value"));
    try std.testing.expectEqual(3, fixture.bound_count("value"));
    try std.testing.expectEqual(0, fixture.declared_count("_"));
    try std.testing.expectEqual(0, fixture.bound_count("_"));
    try std.testing.expectEqual(1, fixture.declared_count("plain"));
    try std.testing.expectEqual(3, fixture.bound_count("plain"));
    try std.testing.expectEqual(1, fixture.declared_count("initial"));
    try std.testing.expectEqual(2, fixture.bound_count("initial"));
    try std.testing.expectEqual(1, fixture.declared_count("member"));
    try std.testing.expectEqual(3, fixture.bound_count("member"));
    try std.testing.expectEqual(1, fixture.declared_count("group"));
    try std.testing.expectEqual(2, fixture.bound_count("group"));
    try std.testing.expectEqual(1, fixture.declared_count("flag"));
    try std.testing.expectEqual(2, fixture.bound_count("flag"));
}

test "builtin types, constants, and procedures resolve without an external universe" {
    const source =
        \\package p
        \\
        \\run :: proc(items: []int, label: string, flag: bool) -> int {
        \\    copied := make([dynamic]int, len(items))
        \\    append(&copied, size_of(u64))
        \\    assert(flag or_else (ODIN_OS != nil))
        \\    box: Maybe(f32)
        \\    _ = box
        \\    _ = missing_name
        \\    return len(copied)
        \\}
        \\
        \\shadow :: proc() -> int {
        \\    len := 4
        \\    return len
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build_with(source, &.{}));

    var builtin_count: u32 = 0;
    var unresolved_missing: u32 = 0;
    var other_unresolved: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        if (reference.resolution == .builtin) builtin_count += 1;

        if (reference.resolution == .unresolved) {
            const name = reference.name.text(source);

            if (std.mem.eql(u8, name, "missing_name")) {
                unresolved_missing += 1;
            } else {
                other_unresolved += 1;
            }
        }
    }

    try std.testing.expectEqual(16, builtin_count);
    try std.testing.expectEqual(1, unresolved_missing);
    try std.testing.expectEqual(0, other_unresolved);
    try std.testing.expectEqual(1, fixture.bound_count("len"));
}

test "a table that fills reports rather than grows" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_starved);
    defer fixture.deinit();

    try std.testing.expect(try fixture.build(procedures_source) != .complete);
    try std.testing.expect(fixture.semantic.count() <= limits_starved.binding_count_max);
}

test "an odin binding kind maps onto the shared class" {
    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(declarations_source));

    const row = fixture.semantic.row(4);
    const item = fixture.semantic.scope_row(1);

    try std.testing.expectEqual(BindingClass.field, Rules.class_of(.member));
    try std.testing.expectEqual(BindingClass.field, row.class);
    try std.testing.expectEqual(fixture.semantic.at(4).node, row.node);
    try std.testing.expectEqual(ScopeClass.other, item.class);
    try std.testing.expectEqual(0, item.parent.?);
    try std.testing.expectEqual(null, fixture.semantic.scope_row(0).parent);
}

test "shared type and default named results are bound in procedure scope" {
    const source =
        \\package results
        \\
        \\BASE :: 1
        \\
        \\size :: proc(image: int) -> (w, h: int) {
        \\    w = image
        \\    h = image
        \\    return
        \\}
        \\
        \\quad :: proc() -> (a, b: int, c, d: f32) {
        \\    a = 1
        \\    b = 2
        \\    c = 3
        \\    d = 4
        \\    return
        \\}
        \\
        \\with_default :: proc() -> (res := BASE) {
        \\    res = 2
        \\    return
        \\}
        \\
        \\unnamed :: proc() -> (int, bool) {
        \\    return 0, false
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect_no_overlap();

    for ([_][]const u8{ "w", "h", "a", "b", "c", "d", "res" }) |name| {
        try std.testing.expectEqual(1, fixture.declared_count(name));
        try std.testing.expectEqual(1, fixture.bound_count(name));
        try std.testing.expectEqual(0, fixture.unresolved_count(name));
    }

    try std.testing.expectEqual(1, fixture.declared_count("BASE"));
    try std.testing.expectEqual(1, fixture.bound_count("BASE"));
    try std.testing.expectEqual(0, fixture.declared_count("int"));
    try std.testing.expectEqual(0, fixture.declared_count("bool"));
}

test "by-reference for-in loop variables are bound only inside the loop" {
    const source =
        \\package loop
        \\
        \\walk :: proc(results: []int) -> int {
        \\    total := 0
        \\    for &event in results {
        \\        event += 1
        \\        total += event
        \\    }
        \\    _ = event
        \\    for &elem, idx in &results {
        \\        elem += idx
        \\    }
        \\    for &slot in results do slot = 0
        \\    return total
        \\}
        \\
        \\shadow :: proc(item: []int) {
        \\    for &item in item {
        \\        item += 1
        \\    }
        \\    _ = item
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect_no_overlap();
    try std.testing.expectEqual(1, fixture.declared_count("event"));
    try std.testing.expectEqual(2, fixture.bound_count("event"));
    try std.testing.expectEqual(1, fixture.unresolved_count("event"));
    try std.testing.expectEqual(1, fixture.declared_count("elem"));
    try std.testing.expectEqual(1, fixture.bound_count("elem"));
    try std.testing.expectEqual(1, fixture.declared_count("idx"));
    try std.testing.expectEqual(1, fixture.bound_count("idx"));
    try std.testing.expectEqual(1, fixture.declared_count("slot"));
    try std.testing.expectEqual(1, fixture.bound_count("slot"));
    try std.testing.expectEqual(3, fixture.bound_count("results"));
    try std.testing.expectEqual(2, fixture.declared_count("item"));

    var item_targets: [3]u32 = undefined;
    var item_count: u32 = 0;

    for (fixture.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "item")) continue;

        item_targets[item_count] = reference.resolution.bound;
        item_count += 1;
    }

    try std.testing.expectEqual(3, item_count);
    try std.testing.expectEqual(item_targets[0], item_targets[2]);
    try std.testing.expect(item_targets[0] != item_targets[1]);
}

test "attributed file and procedure variables are bound" {
    const source =
        \\package attr
        \\
        \\@(private) first := 1
        \\@(rodata)
        \\values := [2]int{1, 2}
        \\@(private) second: int
        \\@(private) third, fourth := 3, 4
        \\@(private) fifth, sixth: int = 5, 6
        \\
        \\use_all :: proc() -> int {
        \\    @(static) counter := 0
        \\    @(static) typed_counter: int
        \\    counter += first + values[0] + second + third + fourth + fifth + sixth + typed_counter
        \\    return counter
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect_no_overlap();

    const names = [_][]const u8{
        "first",
        "values",
        "second",
        "third",
        "fourth",
        "fifth",
        "sixth",
        "typed_counter",
    };

    for (names) |name| {
        try std.testing.expectEqual(1, fixture.declared_count(name));
        try std.testing.expectEqual(1, fixture.bound_count(name));
        try std.testing.expectEqual(0, fixture.unresolved_count(name));
    }

    try std.testing.expectEqual(1, fixture.declared_count("counter"));
    try std.testing.expectEqual(2, fixture.bound_count("counter"));
    try std.testing.expectEqual(0, fixture.named_reference_count("private"));
    try std.testing.expectEqual(0, fixture.named_reference_count("rodata"));
    try std.testing.expectEqual(0, fixture.named_reference_count("static"));
}

test "implicit selectors never look up names in scope" {
    const source =
        \\package implicit
        \\
        \\Kind :: enum u8 {
        \\    Invalid,
        \\    Register,
        \\}
        \\
        \\Register :: enum u16 {
        \\    Low,
        \\    High,
        \\}
        \\
        \\classify :: proc() -> Kind {
        \\    k: Kind = .Register
        \\    if k == .Invalid {
        \\        return .Invalid
        \\    }
        \\    return k
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect_no_overlap();
    try std.testing.expectEqual(0, fixture.named_reference_count("Register"));
    try std.testing.expectEqual(0, fixture.named_reference_count("Invalid"));
    try std.testing.expectEqual(2, fixture.bound_count("Kind"));
    try std.testing.expectEqual(2, fixture.bound_count("k"));
}

test "named call and polymorphic type arguments are not looked up in scope" {
    const source =
        \\package named
        \\
        \\Box :: struct($T: typeid) {
        \\    value: T,
        \\}
        \\
        \\pick :: proc(loc: int, other := 0) -> int {
        \\    return loc + other
        \\}
        \\
        \\caller :: proc(loc: int, obj: Box(T = int)) -> int {
        \\    _ = obj.pick(loc = loc, other = 2)
        \\    _ = obj->pick(loc = loc)
        \\    return pick(loc = loc, other = 1)
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect_no_overlap();
    try std.testing.expectEqual(4, fixture.bound_count("loc"));
    try std.testing.expectEqual(1, fixture.bound_count("other"));
    try std.testing.expectEqual(0, fixture.unresolved_count("other"));
    try std.testing.expectEqual(1, fixture.bound_count("T"));
    try std.testing.expectEqual(0, fixture.unresolved_count("T"));
    try std.testing.expectEqual(1, fixture.bound_count("pick"));
    try std.testing.expectEqual(1, fixture.bound_count("Box"));
}

test "anonymous enum type members are bound inside their own scope" {
    const source =
        \\package anon
        \\
        \\Mode :: struct {
        \\    speed: enum { Fast, Slow },
        \\}
        \\
        \\Flags :: bit_set[enum { Read, Write }]
        \\
        \\WithVal :: struct {
        \\    state: enum u8 { Init = Fast, Done = Init },
        \\}
        \\
        \\Fast :: 7
        \\
        \\use_fast :: proc() -> int {
        \\    return Fast
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect_no_overlap();
    try std.testing.expectEqual(2, fixture.declared_count("Fast"));
    try std.testing.expectEqual(1, fixture.declared_count("Slow"));
    try std.testing.expectEqual(1, fixture.declared_count("Read"));
    try std.testing.expectEqual(1, fixture.declared_count("Write"));
    try std.testing.expectEqual(1, fixture.declared_count("Init"));
    try std.testing.expectEqual(1, fixture.declared_count("Done"));
    try std.testing.expectEqual(0, fixture.named_reference_count("Slow"));
    try std.testing.expectEqual(0, fixture.named_reference_count("Read"));
    try std.testing.expectEqual(0, fixture.named_reference_count("Write"));
    try std.testing.expectEqual(0, fixture.named_reference_count("Done"));
    try std.testing.expectEqual(2, fixture.bound_count("Fast"));
    try std.testing.expectEqual(1, fixture.bound_count("Init"));

    var fast_const: u32 = none;

    for (fixture.semantic.binding_slice(), 0..) |binding, index| {
        if (!std.mem.eql(u8, binding.name.text(source), "Fast")) continue;
        if (binding.kind == .@"const") fast_const = @intCast(index);
    }

    try std.testing.expect(fast_const != none);

    for (fixture.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "Fast")) continue;

        try std.testing.expectEqual(fast_const, reference.resolution.bound);
    }
}

test "polymorphic type parameters written with dollar are bound" {
    const source =
        \\package poly
        \\
        \\Base :: struct {
        \\    x: int,
        \\}
        \\
        \\clamp_to :: proc(value: $T, limit: T) -> T {
        \\    return value if value < limit else limit
        \\}
        \\
        \\first :: proc(items: []$E, fallback: E) -> E {
        \\    if len(items) == 0 {
        \\        return fallback
        \\    }
        \\    return items[0]
        \\}
        \\
        \\spec :: proc(items: $S/[]$Elem, extra: S, base: $C/Base) -> (S, Elem, C) {
        \\    _ = extra
        \\    return items, items[0], base
        \\}
        \\
        \\fixed :: proc(arr: [$N]$U) -> [N]U {
        \\    return arr
        \\}
        \\
        \\apply :: proc(cb: proc(x: $P), val: P) {
        \\    cb(val)
        \\}
        \\
        \\unnamed :: proc($Z) -> Z {
        \\    return {}
        \\}
        \\
        \\bad_order :: proc(a: W, b: $W) -> W {
        \\    return a
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect_no_overlap();

    const pairs = [_]struct { []const u8, u32 }{
        .{ "T", 2 },
        .{ "E", 2 },
        .{ "S", 2 },
        .{ "Elem", 1 },
        .{ "C", 1 },
        .{ "Base", 1 },
        .{ "N", 1 },
        .{ "U", 1 },
        .{ "P", 1 },
        .{ "Z", 1 },
    };

    for (pairs) |pair| {
        try std.testing.expectEqual(1, fixture.declared_count(pair[0]));
        try std.testing.expectEqual(pair[1], fixture.bound_count(pair[0]));
        try std.testing.expectEqual(0, fixture.unresolved_count(pair[0]));
    }

    try std.testing.expectEqual(1, fixture.declared_count("W"));
    try std.testing.expectEqual(1, fixture.bound_count("W"));
    try std.testing.expectEqual(1, fixture.unresolved_count("W"));
}

test "when branches share their enclosing scope" {
    const source =
        \\package w
        \\
        \\when ODIN_OS == .Linux {
        \\    LIBRARY :: "libc.so.6"
        \\    counter := 0
        \\} else when ODIN_OS == .Darwin {
        \\    LIBRARY :: "libc.dylib"
        \\} else {
        \\    LIBRARY :: "libc"
        \\}
        \\
        \\library_name :: proc() -> string {
        \\    _ = counter
        \\    return LIBRARY
        \\}
        \\
        \\inside :: proc() -> int {
        \\    when true {
        \\        local := 1
        \\        {
        \\            nested := 2
        \\        }
        \\        _ = nested
        \\    } else {
        \\        local := 3
        \\    }
        \\    if true {
        \\        hidden := 4
        \\    } else {
        \\        other_hidden := 5
        \\    }
        \\    _ = hidden
        \\    _ = other_hidden
        \\    return local
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect_no_overlap();
    try std.testing.expectEqual(1, fixture.bound_count("LIBRARY"));
    try std.testing.expectEqual(1, fixture.bound_count("counter"));
    try std.testing.expectEqual(1, fixture.bound_count("local"));
    try std.testing.expectEqual(1, fixture.unresolved_count("nested"));
    try std.testing.expectEqual(1, fixture.unresolved_count("hidden"));
    try std.testing.expectEqual(1, fixture.unresolved_count("other_hidden"));

    var counter_scope: u32 = none;

    for (fixture.semantic.binding_slice()) |binding| {
        if (!std.mem.eql(u8, binding.name.text(source), "counter")) continue;

        counter_scope = binding.scope;
    }

    try std.testing.expectEqual(0, counter_scope);
}

test "package-qualified type names are not looked up in scope" {
    const source =
        \\package qual
        \\
        \\import la "core:math/linalg"
        \\
        \\Vector2f32 :: struct {
        \\    a: int,
        \\}
        \\
        \\make_vector :: proc(other: la.Generic(int)) -> la.Vector2f32 {
        \\    _ = other
        \\    _ = Vector2f32{1, 2}.a
        \\    _ = la.Vector2f32{a = 1}.a
        \\    return la.Vector2f32{1, 2}
        \\}
        \\
    ;

    var fixture: Fixture = undefined;

    try fixture.init(&limits_fixture);
    defer fixture.deinit();

    try std.testing.expectEqual(.complete, try fixture.build(source));
    try fixture.expect_no_overlap();
    try std.testing.expectEqual(4, fixture.bound_count("la"));
    try std.testing.expectEqual(1, fixture.bound_count("Vector2f32"));
    try std.testing.expectEqual(1, fixture.named_reference_count("Vector2f32"));
    try std.testing.expectEqual(0, fixture.named_reference_count("Generic"));
}

const declarations_bindings = [_][]const u8{
    "Import fmt scope 0 from 0",
    "Import str scope 0 from 0",
    "Const TOP scope 0 from 0",
    "Type Shade scope 0 from 0",
    "Member Light scope 1 from 0",
    "Member Dark scope 1 from 0",
    "Type Holder scope 0 from 0",
    "Field field scope 2 from 135",
    "Field shade scope 2 from 150",
    "Const Handler scope 0 from 0",
    "Parameter one scope 3 from 179",
    "Procedure top scope 0 from 0",
};

const declarations_facts = [_][]const u8{
    "ImportNamed fmt core:fmt",
    "ImportNamed str core:strings",
};

const declarations_references = [_][]const u8{
    "int Value Builtin scope 2",
    "Shade Value Bound(3) scope 2",
    "int Value Builtin scope 3",
    "int Value Builtin scope 3",
    "int Value Builtin scope 4",
    "fmt Value Bound(0) scope 5",
    "str Value Bound(1) scope 5",
    "TOP Value Bound(2) scope 5",
};

const declarations_scopes = [_][]const u8{
    "File none",
    "Item under 0",
    "Item under 0",
    "Procedure under 0",
    "Procedure under 0",
    "Block under 4",
};

const declarations_source =
    "package sample\n" ++
    "\n" ++
    "import \"core:fmt\"\n" ++
    "import str \"core:strings\"\n" ++
    "\n" ++
    "TOP :: 4\n" ++
    "\n" ++
    "Shade :: enum {\n" ++
    "\tLight,\n" ++
    "\tDark,\n" ++
    "}\n" ++
    "\n" ++
    "Holder :: struct {\n" ++
    "\tfield: int,\n" ++
    "\tshade: Shade,\n" ++
    "}\n" ++
    "\n" ++
    "Handler :: proc(one: int) -> int\n" ++
    "\n" ++
    "top :: proc() -> int {\n" ++
    "\tfmt.println(str.to_upper(\"x\"))\n" ++
    "\n" ++
    "\treturn TOP\n" ++
    "}\n";

const foreign_bindings = [_][]const u8{
    "Import c scope 0 from 0",
    "Import lib scope 0 from 0",
    "Procedure native scope 0 from 0",
    "Parameter one scope 1 from 140",
    "Procedure call scope 0 from 0",
};

const foreign_facts = [_][]const u8{
    "ImportNamed c core:c",
    "ImportNamed lib system:lib",
};

const foreign_references = [_][]const u8{
    "lib Value Bound(1) scope 0",
    "int Value Builtin scope 1",
    "int Value Builtin scope 1",
    "int Value Builtin scope 2",
    "native Value Bound(2) scope 3",
};

const foreign_scopes = [_][]const u8{
    "File none",
    "Procedure under 0",
    "Procedure under 0",
    "Block under 2",
};

const foreign_source =
    "package sample\n" ++
    "\n" ++
    "import \"core:c\"\n" ++
    "\n" ++
    "foreign import lib \"system:lib\"\n" ++
    "\n" ++
    "@(default_calling_convention = \"c\")\n" ++
    "foreign lib {\n" ++
    "\tnative :: proc(one: int) -> int ---\n" ++
    "}\n" ++
    "\n" ++
    "call :: proc() -> int {\n" ++
    "\treturn native(1)\n" ++
    "}\n";

const procedures_bindings = [_][]const u8{
    "Procedure build scope 0 from 0",
    "Parameter one scope 1 from 38",
    "Parameter two scope 1 from 51",
    "Result held scope 1 from 0",
    "Result ok scope 1 from 0",
    "Var kept scope 2 from 104",
    "Var total scope 2 from 122",
    "Var item scope 3 from 149",
    "Var index scope 3 from 149",
    "Var inner scope 6 from 204",
    "Label outer scope 2 from 0",
    "Procedure teardown scope 0 from 0",
    "Parameter one scope 12 from 390",
    "Procedure read scope 0 from 0",
    "Parameter one scope 14 from 418",
    "Procedure group scope 0 from 0",
};

const procedures_facts = [_][]const u8{};

const procedures_references = [_][]const u8{
    "int Value Builtin scope 1",
    "string Value Builtin scope 1",
    "int Value Builtin scope 1",
    "bool Value Builtin scope 1",
    "held Value Bound(3) scope 2 store",
    "one Value Bound(1) scope 2",
    "two Value Bound(2) scope 2",
    "int Value Builtin scope 2",
    "one Value Bound(1) scope 2",
    "kept Value Bound(5) scope 3",
    "total Value Bound(6) scope 4 store",
    "index Value Bound(8) scope 4",
    "total Value Bound(6) scope 5",
    "total Value Bound(6) scope 6",
    "total Value Bound(6) scope 6 store",
    "inner Value Bound(9) scope 6",
    "total Value Bound(6) scope 7",
    "total Value Bound(6) scope 8 store",
    "total Value Bound(6) scope 9 store",
    "outer Label Bound(10) scope 11",
    "teardown Value Bound(11) scope 2",
    "total Value Bound(6) scope 2",
    "total Value Bound(6) scope 2",
    "int Value Builtin scope 12",
    "int Value Builtin scope 14",
    "int Value Builtin scope 14",
    "one Value Bound(14) scope 15",
    "build Value Bound(0) scope 0",
    "read Value Bound(13) scope 0",
};

const procedures_scopes = [_][]const u8{
    "File none",
    "Procedure under 0",
    "Block under 1",
    "Block under 2",
    "Block under 3",
    "Block under 2",
    "Block under 5",
    "Block under 2",
    "Block under 7",
    "Block under 7",
    "Block under 2",
    "Block under 10",
    "Procedure under 0",
    "Block under 12",
    "Procedure under 0",
    "Block under 14",
};

const procedures_source =
    "package sample\n" ++
    "\n" ++
    "build :: proc(one: int, two: string) -> (held: int, ok: bool) {\n" ++
    "\theld = one\n" ++
    "\tkept := two\n" ++
    "\ttotal: int = one\n" ++
    "\n" ++
    "\tfor item, index in kept {\n" ++
    "\t\ttotal += index\n" ++
    "\t}\n" ++
    "\n" ++
    "\tif total > 0 {\n" ++
    "\t\tinner := total\n" ++
    "\n" ++
    "\t\ttotal = inner\n" ++
    "\t}\n" ++
    "\n" ++
    "\tswitch total {\n" ++
    "\tcase 0:\n" ++
    "\t\ttotal = 1\n" ++
    "\tcase:\n" ++
    "\t\ttotal = 2\n" ++
    "\t}\n" ++
    "\n" ++
    "\touter: for {\n" ++
    "\t\tbreak outer\n" ++
    "\t}\n" ++
    "\n" ++
    "\tdefer teardown(total)\n" ++
    "\n" ++
    "\treturn total, true\n" ++
    "}\n" ++
    "\n" ++
    "teardown :: proc(one: int) {\n" ++
    "}\n" ++
    "\n" ++
    "read :: proc(one: int) -> int {\n" ++
    "\treturn one\n" ++
    "}\n" ++
    "\n" ++
    "group :: proc{build, read}\n";

const using_bindings = [_][]const u8{
    "Type Holder scope 0 from 0",
    "Field field scope 1 from 46",
    "Procedure read scope 0 from 0",
    "Parameter self scope 2 from 76",
    "Procedure plain scope 0 from 0",
    "Parameter self scope 4 from 143",
};

const using_facts = [_][]const u8{};

const using_references = [_][]const u8{
    "int Value Builtin scope 1",
    "Holder Value Bound(0) scope 2",
    "int Value Builtin scope 2",
    "self Value Bound(3) scope 3",
    "field Value Maybe scope 3",
    "Holder Value Bound(0) scope 4",
    "int Value Builtin scope 4",
    "missing Value Unresolved scope 5",
};

const using_scopes = [_][]const u8{
    "File none",
    "Item under 0",
    "Procedure under 0",
    "Block under 2 using",
    "Procedure under 0",
    "Block under 4",
};

const using_source =
    "package sample\n" ++
    "\n" ++
    "Holder :: struct {\n" ++
    "\tfield: int,\n" ++
    "}\n" ++
    "\n" ++
    "read :: proc(self: Holder) -> int {\n" ++
    "\tusing self\n" ++
    "\n" ++
    "\treturn field\n" ++
    "}\n" ++
    "\n" ++
    "plain :: proc(self: Holder) -> int {\n" ++
    "\treturn missing\n" ++
    "}\n";

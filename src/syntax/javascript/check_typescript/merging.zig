const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Scratch = @import("../scratch.zig");
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const follow = @import("entities.zig").follow;
const members = @import("members.zig");
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const resolve = @import("resolve.zig");
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const tokens = @import("../check_ecmascript.zig").tokens;
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;
const SymbolTable = names.MemberTableType(SymbolEntry);
const offset_none = Scratch.offset_none;
const space_namespace: u32 = 4;
const space_type: u32 = 1;
const space_value: u32 = 2;

const Entity = enum(u32) {
    alias,
    class,
    enum_const,
    enum_member,
    enum_regular,
    function,
    interface,
    member_accessor,
    member_getter,
    member_method,
    member_property,
    member_setter,
    namespace_empty,
    namespace_value,
    type_alias,
    type_parameter,
    variable_block,
    variable_function,

    fn flag(entity: Entity) u32 {
        const result = @as(u32, 1) << @intCast(@backingInt(entity));

        assert(@popCount(result) == 1);

        return result;
    }

    fn mask(entities: []const Entity) u32 {
        assert(entities.len > 0);

        var result: u32 = 0;

        for (entities) |entity| result |= entity.flag();

        assert(@popCount(result) == entities.len);

        return result;
    }

    fn excludes(entity: Entity) u32 {
        const types = comptime mask(&.{
            .class,
            .enum_const,
            .enum_member,
            .enum_regular,
            .interface,
            .type_alias,
            .type_parameter,
        });

        const values = comptime mask(&.{
            .class,
            .enum_const,
            .enum_member,
            .enum_regular,
            .function,
            .member_accessor,
            .member_getter,
            .member_method,
            .member_property,
            .member_setter,
            .namespace_value,
            .variable_block,
            .variable_function,
        });

        const merges = switch (entity) {
            .alias => return comptime mask(&.{.alias}),
            .class => comptime mask(&.{ .function, .interface, .namespace_value }),
            .enum_const => comptime mask(&.{.enum_const}),
            .enum_regular => comptime mask(&.{ .enum_regular, .namespace_value }),
            .function => comptime mask(&.{ .class, .function, .namespace_value }),
            .interface => comptime mask(&.{ .class, .interface }),
            .member_accessor => comptime mask(&.{
                .member_accessor,
                .member_getter,
                .member_setter,
            }),
            .member_getter => comptime mask(&.{.member_setter}),
            .member_method => comptime mask(&.{.member_method}),
            .member_property => return 0,
            .member_setter => comptime mask(&.{.member_getter}),
            .namespace_empty => return 0,
            .namespace_value => comptime mask(&.{
                .class,
                .enum_regular,
                .function,
                .namespace_value,
            }),
            .enum_member, .type_alias, .variable_block => 0,
            .type_parameter => comptime mask(&.{.type_parameter}),
            .variable_function => comptime mask(&.{.variable_function}),
        };

        const meaning = switch (entity) {
            .class, .enum_const, .enum_member, .enum_regular => types | values,
            .interface, .type_alias, .type_parameter => types,
            else => values,
        };

        const result = meaning & ~merges;

        assert(result != 0);

        return result;
    }

    fn spaces(entity: Entity) u32 {
        const result = switch (entity) {
            .alias => 0,
            .class, .enum_const, .enum_member, .enum_regular => space_type | space_value,
            .function, .variable_block, .variable_function => space_value,
            .member_accessor, .member_getter, .member_method => space_value,
            .member_property, .member_setter => space_value,
            .interface, .type_alias, .type_parameter => space_type,
            .namespace_empty => space_namespace,
            .namespace_value => space_namespace | space_value,
        };

        assert(result <= space_type | space_value | space_namespace);

        return result;
    }

    fn spaces_of(flags: u32) u32 {
        var result: u32 = 0;

        assert(flags != 0);

        for (std.enums.values(Entity)) |entity| {
            if (flags & entity.flag() == 0) continue;

            result |= entity.spaces();
            if (entity.is_enum()) result |= space_namespace;
        }

        assert(result <= space_type | space_value | space_namespace);

        return result;
    }

    fn is_enum(entity: Entity) bool {
        return entity == .enum_const or entity == .enum_regular;
    }

    fn is_namespace(entity: Entity) bool {
        return entity == .namespace_empty or entity == .namespace_value;
    }

    fn is_object(entity: Entity) bool {
        return entity == .class or entity == .interface;
    }

    fn precedes_property(flags: u32) bool {
        const never_static = comptime mask(&.{
            .class,
            .enum_const,
            .enum_regular,
            .function,
            .variable_block,
            .variable_function,
        });

        return flags & never_static != 0;
    }
};

const Export = enum(u32) {
    default,
    local,
    named,
};

const Declaration = struct {
    ambient: bool align(4),
    apart: bool align(4) = false,
    detached: bool align(4) = false,
    entity: Entity,
    exported: Export,
    name: u32,
    next: u32 = offset_none,
    node: u32,
    seen: Export,
};

const Statement = struct {
    ambient: bool,
    exported: Export,
    node: u32,
    seen: Export,
};

const Side = struct {
    flags: u32 = 0,
    name: u32 = std.math.maxInt(u32),
    reported: u32 = offset_none,

    fn add(side: *Side, name: u32) void {
        assert(name > 0);
        assert(name < std.math.maxInt(u32));

        side.name = @min(side.name, name);
    }
};

const Symbol = struct {
    exports: Side = .{},
    first: u32,
    last: u32,
    locals: Side = .{},
    next: u32,
};

const Segment = struct {
    module: u32,
    name: u32,
};

const SymbolEntry = struct {
    symbol: u32,
};

const Declarations = struct {
    exported: ?Export,
    offset: u32,
    scope: *const Scope,

    fn next(list: *Declarations) ?Declaration {
        assert(list.scope.container < list.scope.tree.count());

        for (0..list.scope.context.scratch.used + 1) |_| {
            if (list.offset == offset_none) return null;

            const held = list.scope.at(list.offset).*;

            assert(held.next == offset_none or held.next > list.offset);

            list.offset = held.next;

            const wanted = list.exported orelse return held;
            if (held.detached) continue;
            if (held.exported == wanted) return held;
        }

        unreachable;
    }
};

const Extent = enum {
    exports,
    locals,
    whole,
};

const Scope = struct {
    ambient: bool,
    auto_exported: ?bool = null,
    container: u32,
    context: *const Context,
    exhausted: bool = false,
    extent: Extent,
    function: ?u32 = null,
    global: bool = false,
    hoisted: ?bool = null,
    in_namespace: bool = false,
    outcome: *Structure,
    prototyped: bool = false,
    symbols: u32 = offset_none,
    table: SymbolTable = .empty,
    table_of_file: *const Table,
    tree: *Tree,
    variable_scope: bool,

    fn at(scope: *const Scope, offset: u32) *Declaration {
        assert(offset != offset_none);

        return scope.context.scratch.at(Declaration, offset);
    }

    fn symbol_at(scope: *const Scope, offset: u32) *Symbol {
        assert(offset != offset_none);

        return scope.context.scratch.at(Symbol, offset);
    }

    fn collect(scope: *Scope, list: u32) void {
        const tree = scope.tree;

        assert(list < tree.count());
        assert(list >= scope.container);

        var child = tree.child_first_of(list);

        for (0..tree.count()) |_| {
            const held = child orelse break;

            scope.collect_statement(held);

            child = tree.sibling_next_of(held);
        }
    }

    fn collect_body(scope: *Scope, body: *const symbols.Body) void {
        const tree = scope.tree;

        assert(body.shared);
        assert(scope.extent == .exports);

        scope.container = body.node;

        switch (tree.kind_at(body.node)) {
            .class_body => scope.collect_statics(body.node),
            .enum_body => scope.collect_members(body.node),
            .statement_block => {
                scope.ambient = scan.in_ambient_context(scope.context, tree, body.node);
                scope.auto_exported = null;

                scope.collect_hoisted(body.node);
            },
            else => scope.collect_segment(body),
        }
    }

    fn collect_hoisted(scope: *Scope, list: u32) void {
        assert(list < scope.tree.count());
        assert(scope.hoisted == null or scope.extent == .exports);

        const tree = scope.tree;

        if (tree.parent_of(list)) |parent| {
            scope.in_namespace = switch (tree.kind_at(parent)) {
                .ambient_declaration, .internal_module, .module => true,
                else => false,
            };
        }

        for ([_]bool{ true, false }) |hoisted| {
            scope.hoisted = hoisted;
            scope.collect(list);
        }
    }

    fn collect_members(scope: *Scope, body: u32) void {
        const tree = scope.tree;

        assert(tree.kind_at(body) == .enum_body);
        assert(scope.extent == .exports);

        var child = tree.child_first_of(body);

        for (0..tree.count()) |_| {
            const member = child orelse return;

            child = tree.sibling_next_of(member);

            const key = if (tree.kind_at(member) == .enum_assignment)
                tree.child_first_of(member) orelse continue
            else
                member;

            scope.declare(&.{
                .ambient = false,
                .entity = .enum_member,
                .exported = .named,
                .seen = .named,
                .name = key,
                .node = body,
            });
        }

        unreachable;
    }

    fn collect_parameters(scope: *Scope, function: u32) void {
        const tree = scope.tree;

        assert(function < scope.container);
        assert(scope.symbols == offset_none);

        if (scan.child_of_kind(tree, function, .type_parameters)) |list| {
            var child = tree.child_first_of(list);

            for (0..tree.count()) |_| {
                const parameter = child orelse break;

                child = tree.sibling_next_of(parameter);

                const name = scan.child_of_kind(tree, parameter, .type_identifier) orelse continue;

                scope.declare_parameter(.type_parameter, .{ .function = function, .name = name });
            }
        }

        const list = scan.child_of_kind(tree, function, .formal_parameters) orelse blk: {
            if (tree.kind_at(function) != .arrow_function) return;

            break :blk tree.child_first_of(function) orelse return;
        };

        var targets: nodes.PatternBindings = .init(tree, list);

        for (0..tree.count()) |_| {
            const name = targets.next(tree) orelse return;

            scope.declare_parameter(.variable_function, .{ .function = function, .name = name });
        }

        unreachable;
    }

    fn declare_parameter(
        scope: *Scope,
        entity: Entity,
        parameter: struct { function: u32, name: u32 },
    ) void {
        const context = scope.context;
        const tree = scope.tree;

        assert(parameter.function < parameter.name);
        assert(parameter.name < scope.container);

        const name = names.member_name(context, tree, parameter.name) orelse return;
        var matches = scope.table.find(context, tree, &name);

        if (matches.next()) |entry| {
            const flags = scope.symbol_at(entry.value.symbol).locals.flags;
            if (flags & entity.flag() != 0) return;
        }

        scope.enter(&.{
            .ambient = false,
            .entity = entity,
            .exported = .local,
            .seen = .local,
            .name = parameter.name,
            .node = parameter.function,
        });
    }

    fn collect_segment(scope: *Scope, body: *const symbols.Body) void {
        const tree = scope.tree;
        const module = body.module;

        assert(body.node < tree.count());
        assert(scope.extent == .exports);

        const segment: Segment = .{ .module = module, .name = body.node };
        const next = segment_next(tree, segment) orelse return;
        const empty = nodes.namespace_is_type_only(scope.context, tree, module);

        scope.declare(&.{
            .ambient = scan.in_ambient_context(scope.context, tree, module),
            .entity = if (empty) .namespace_empty else .namespace_value,
            .exported = .named,
            .seen = .named,
            .name = next,
            .node = module,
        });
    }

    fn collect_statement(scope: *Scope, root: u32) void {
        const tree = scope.tree;

        assert(root < tree.count());
        assert(root > scope.container);

        const statement = scope.unwrap(root) orelse return;
        const node = statement.node;

        if (scope.hoisted) |wanted| {
            if (is_function_kind(tree.kind_at(node)) != wanted) return;
        }

        switch (tree.kind_at(node)) {
            .abstract_class_declaration, .class_declaration => scope.add_named(statement, .class),
            .enum_declaration => {
                const first = tree.at(node).token_start;
                const constant = scope.context.raw[first] == .const_keyword;

                scope.add_named(statement, if (constant) .enum_const else .enum_regular);
            },
            .export_clause => if (scope.in_namespace) scope.collect_specifiers(statement),
            .function_declaration, .function_signature, .generator_function_declaration => {
                scope.add_named(statement, .function);
            },
            .import_alias => scope.add_named(statement, .alias),
            .import_statement => scope.collect_import(node),
            .interface_declaration => scope.add_named(statement, .interface),
            .internal_module, .module => {
                const empty = nodes.namespace_is_type_only(scope.context, tree, node);

                scope.add_named(statement, if (empty) .namespace_empty else .namespace_value);
            },
            .lexical_declaration => scope.collect_variables(statement, .variable_block),
            .type_alias_declaration => scope.add_named(statement, .type_alias),
            .variable_declaration => {
                if (scope.variable_scope) scope.collect_variables(statement, .variable_function);
            },
            else => if (scope.variable_scope) scope.collect_nested(root),
        }
    }

    fn collect_nested(scope: *Scope, root: u32) void {
        const context = scope.context;
        const tree = scope.tree;

        assert(root > scope.container);
        assert(scope.variable_scope);

        var statements: nodes.Statements = .init(tree, root);

        for (0..tree.count() + 1) |_| {
            const node = statements.next(tree) orelse return;

            switch (tree.kind_at(node)) {
                .for_in_statement => {
                    const kind = nodes.for_in_declaration_kind(context, tree, node);
                    if (kind != .variable_declaration) continue;

                    const statement = scope.unwrap(node) orelse continue;
                    const pattern = tree.child_first_of(node) orelse continue;

                    scope.declare_pattern(statement, .variable_function, pattern);
                },
                .variable_declaration => {
                    const statement = scope.unwrap(node) orelse continue;

                    scope.collect_variables(statement, .variable_function);
                },
                else => {},
            }
        }

        unreachable;
    }

    fn collect_specifiers(scope: *Scope, statement: Statement) void {
        const tree = scope.tree;

        assert(tree.kind_at(statement.node) == .export_clause);
        assert(scope.in_namespace);

        var child = tree.child_first_of(statement.node);

        for (0..tree.count()) |_| {
            const specifier = child orelse return;

            child = tree.sibling_next_of(specifier);

            if (tree.kind_at(specifier) != .export_specifier) continue;

            const name = nodes.child_last_of(tree, specifier) orelse continue;

            scope.declare(&.{
                .ambient = statement.ambient,
                .entity = .alias,
                .exported = .named,
                .seen = .named,
                .name = name,
                .node = specifier,
            });
        }

        unreachable;
    }

    fn collect_statics(scope: *Scope, body: u32) void {
        const context = scope.context;
        const tree = scope.tree;

        assert(tree.kind_at(body) == .class_body);
        assert(scope.extent == .exports);

        scope.collect_prototype();

        var child = tree.child_first_of(body);

        for (0..tree.count()) |_| {
            const member = child orelse return;

            child = tree.sibling_next_of(member);

            const entity = member_entity(context, tree, member) orelse continue;
            if (!members.member_is_static(context, tree, member)) continue;

            const key = scan.member_key_node(tree, member) orelse continue;
            if (tree.kind_at(key) == .private_property_identifier) continue;

            scope.declare(&.{
                .ambient = false,
                .entity = entity,
                .exported = .named,
                .seen = .named,
                .name = key,
                .node = member,
            });
        }

        unreachable;
    }

    fn collect_prototype(scope: *Scope) void {
        assert(scope.extent == .exports);

        if (scope.prototyped) return;

        scope.prototyped = true;

        var matches = scope.table.find(scope.context, scope.tree, &members.prototype_name);
        const entry = matches.next() orelse return;
        const first = scope.symbol_at(entry.value.symbol).first;

        assert(first != offset_none);

        scope.report(.duplicate_declaration, scope.at(first).name);
    }

    fn unwrap(scope: *Scope, root: u32) ?Statement {
        const tree = scope.tree;

        assert(root < tree.count());
        assert(scope.context.dialect.typed());

        var node = root;
        var ambient = scope.ambient;
        var declared = false;
        var exported: Export = .local;

        for (0..4) |_| {
            switch (tree.kind_at(node)) {
                .ambient_declaration => {
                    ambient = true;
                    declared = true;
                    node = nodes.child_non_decorator_first(tree, node) orelse return null;
                },
                .export_statement => {
                    const default = scan.export_is_default(scope.context, tree, node);

                    exported = if (default) .default else .named;
                    node = nodes.child_non_decorator_first(tree, node) orelse return null;
                },
                .expression_statement => {
                    node = tree.child_first_of(node) orelse return null;
                    if (tree.kind_at(node) != .internal_module) return null;
                },
                else => break,
            }
        }

        var seen = exported;

        if (exported == .local) {
            if (tree.kind_at(node) != .import_alias) {
                if (scope.exports_all()) {
                    exported = .named;
                    seen = if (declared) .local else scope.seen_implicitly(node);
                }
            }
        }

        return .{ .ambient = ambient, .exported = exported, .node = node, .seen = seen };
    }

    fn seen_implicitly(scope: *const Scope, node: u32) Export {
        assert(node < scope.tree.count());
        assert(scope.ambient);

        if (!scope.global) return .named;

        return switch (scope.tree.kind_at(node)) {
            .for_in_statement, .lexical_declaration, .variable_declaration => .named,
            else => .local,
        };
    }

    fn exports_all(scope: *Scope) bool {
        assert(scope.container < scope.tree.count());
        assert(scope.context.dialect.typed());

        if (!scope.ambient) return false;
        if (scope.auto_exported) |known| return known;

        const table = scope.table_of_file;
        const body = if (table.exhausted) null else table.body_of(scope.container);

        if (scope.tree.kind_at(scope.container) == .program) {
            if (!table.module_file) return false;
        }

        const exported = if (body) |held|
            held.exports_all
        else
            scan.declarations_auto_exported(scope.context, scope.tree, scope.container);

        scope.auto_exported = exported;

        return exported;
    }

    fn collect_import(scope: *Scope, import: u32) void {
        const tree = scope.tree;

        assert(import < tree.count());
        assert(tree.kind_at(import) == .import_statement);

        const end = tree.at(import).token_end;

        for (import + 1..tree.count()) |index| {
            const node: u32 = @intCast(index);
            if (tree.at(node).token_start >= end) return;
            if (tree.kind_at(node) != .identifier_node) continue;

            const binds = switch (tree.kind_at(tree.parent_of(node).?)) {
                .import_clause, .import_require_clause, .namespace_import => true,
                .import_specifier => tree.sibling_next_of(node) == null,
                else => false,
            };

            if (!binds) continue;

            scope.declare(&.{
                .ambient = scope.ambient,
                .entity = .alias,
                .exported = .local,
                .seen = .local,
                .name = node,
                .node = import,
            });
        }
    }

    fn collect_variables(scope: *Scope, statement: Statement, entity: Entity) void {
        const tree = scope.tree;

        assert(statement.node < tree.count());
        assert(entity == .variable_block or entity == .variable_function);

        var child = tree.child_first_of(statement.node);

        for (0..tree.count()) |_| {
            const declarator = child orelse break;

            child = tree.sibling_next_of(declarator);

            if (tree.kind_at(declarator) != .variable_declarator) continue;

            const pattern = tree.child_first_of(declarator) orelse continue;

            scope.declare_pattern(statement, entity, pattern);
        }
    }

    fn declare_pattern(scope: *Scope, statement: Statement, entity: Entity, pattern: u32) void {
        const tree = scope.tree;

        assert(pattern < tree.count());
        assert(pattern > statement.node);

        var targets: nodes.PatternBindings = .init(tree, pattern);

        for (0..tree.count()) |_| {
            const name = targets.next(tree) orelse break;

            scope.declare(&.{
                .ambient = statement.ambient,
                .entity = entity,
                .exported = statement.exported,
                .seen = statement.seen,
                .name = name,
                .node = statement.node,
            });
        }
    }

    fn add_named(scope: *Scope, statement: Statement, entity: Entity) void {
        assert(statement.node < scope.tree.count());
        assert(entity != .variable_block);

        const name = declared_name(scope.tree, statement.node) orelse return;

        scope.declare(&.{
            .ambient = statement.ambient,
            .entity = entity,
            .exported = statement.exported,
            .seen = statement.seen,
            .name = name,
            .node = statement.node,
        });
    }

    fn declare(scope: *Scope, declaration: *const Declaration) void {
        assert(declaration.next == offset_none);
        assert(declaration.name > scope.container);

        if (scope.function) |function| {
            scope.function = null;
            scope.collect_parameters(function);
        }

        scope.enter(declaration);
    }

    fn enter(scope: *Scope, declaration: *const Declaration) void {
        const context = scope.context;
        const tree = scope.tree;

        assert(declaration.next == offset_none);
        assert(declaration.name > declaration.node);

        if (scope.exhausted) return;
        if (context.node_text(tree, declaration.name).len == 0) return;

        if (scope.extent == .exports) {
            if (declaration.exported != .named) return;
        }

        const name = names.member_name(context, tree, declaration.name) orelse return;

        if (scope.prototyped) {
            if (name.eql(&members.prototype_name)) {
                if (declaration.entity.excludes() & Entity.member_property.flag() != 0) {
                    scope.report(.duplicate_declaration, declaration.name);
                }

                return;
            }
        }

        var matches = scope.table.find(context, tree, &name);

        const found: u32 = if (matches.next()) |entry|
            entry.value.symbol
        else
            scope.open(declaration.name) orelse return;

        const symbol = scope.symbol_at(found);
        const apart = is_apart(symbol, declaration);
        const admitted = scope.admit(symbol, declaration);

        if (!admitted) {
            if (apart) return;
            if (scope.extent != .whole) return;
            if (declaration.exported != .named) return;
        }

        const offset = context.scratch.create(Declaration, .{
            .ambient = declaration.ambient,
            .apart = apart,
            .detached = !admitted,
            .entity = declaration.entity,
            .exported = declaration.exported,
            .name = declaration.name,
            .node = declaration.node,
            .seen = declaration.seen,
        }) orelse {
            scope.exhaust();

            return;
        };

        if (symbol.first == offset_none) {
            symbol.first = offset;
        } else {
            scope.at(symbol.last).next = offset;
        }

        symbol.last = offset;
    }

    fn is_apart(symbol: *const Symbol, declaration: *const Declaration) bool {
        assert(declaration.name > declaration.node);
        assert(symbol.next == offset_none or symbol.next > 0);

        if (declaration.exported != .named) return false;
        if (declaration.entity == .alias) return true;

        return symbol.locals.flags & declaration.entity.excludes() != 0;
    }

    fn admit(scope: *Scope, symbol: *Symbol, declaration: *const Declaration) bool {
        const entity = declaration.entity;

        assert(declaration.name < scope.tree.count());
        assert(!scope.exhausted);

        if (declaration.exported == .default) return true;

        const local = declaration.exported == .local;
        const side = if (local) &symbol.locals else &symbol.exports;

        if (!local) {
            if (entity != .alias) scope.check_locals(symbol, declaration);
            if (scope.extent == .locals) return true;
        }

        if (side.flags & entity.excludes() != 0) {
            scope.report_conflict(symbol, side, declaration);

            if (scope.body_named(declaration)) |body| body.alone = true;

            return false;
        }

        if (local) {
            assert(scope.extent != .exports);

            if (scope.tree.kind_at(scope.container) == .program) {
                if (scope.body_named(declaration)) |body| body.local = true;
            }
        }

        if (entity == .member_property) {
            if (Entity.precedes_property(side.flags)) {
                scope.report(.invalid_declaration, declaration.name);
            }
        }

        side.flags |= entity.flag();
        side.add(declaration.name);

        return true;
    }

    fn check_locals(scope: *Scope, symbol: *Symbol, declaration: *const Declaration) void {
        const side = &symbol.locals;

        assert(declaration.exported == .named);
        assert(declaration.entity != .alias);

        if (side.flags & declaration.entity.excludes() == 0) {
            side.add(declaration.name);

            return;
        }

        assert(scope.extent != .exports);
        assert(side.name < scope.tree.count());

        scope.report(.invalid_declaration, side.name);
        scope.report(.invalid_declaration, declaration.name);
        scope.report_conflict(symbol, side, declaration);
    }

    fn report_conflict(
        scope: *Scope,
        symbol: *const Symbol,
        side: *Side,
        declaration: *const Declaration,
    ) void {
        const local = side == &symbol.locals;
        const lowest = @min(declaration.name, side.name);
        const kind: Diagnostic.Kind = if (local == (declaration.exported == .local))
            .duplicate_declaration
        else
            .invalid_declaration;

        assert(side.name < scope.tree.count());
        assert(symbol.first != offset_none);

        if (side.name != lowest) scope.report(kind, side.name);

        var offset = if (side.reported == offset_none)
            symbol.first
        else
            scope.at(side.reported).next;

        for (0..scope.context.scratch.used + 1) |_| {
            if (offset == offset_none) break;

            const held = scope.at(offset).*;
            const member = if (local) !held.apart else held.exported == .named and !held.detached;

            if (member) {
                if (held.name != lowest) scope.report(kind, held.name);
            }

            side.reported = offset;
            offset = held.next;
        } else unreachable;

        if (declaration.name != lowest) scope.report(kind, declaration.name);

        side.name = lowest;
    }

    fn body_named(scope: *const Scope, declaration: *const Declaration) ?*symbols.Body {
        const tree = scope.tree;

        assert(declaration.name < tree.count());
        assert(scope.context.dialect.typed());

        if (scope.table_of_file.exhausted) return null;

        const node = if (declaration.entity == .class)
            scan.child_of_kind(tree, declaration.node, .class_body)
        else if (declaration.entity.is_enum())
            scan.child_of_kind(tree, declaration.node, .enum_body)
        else if (declaration.entity.is_namespace())
            segment_body(tree, .{ .module = declaration.node, .name = declaration.name })
        else
            null;

        return scope.table_of_file.body_of(node orelse return null);
    }

    fn open(scope: *Scope, name: u32) ?u32 {
        const context = scope.context;

        assert(name < scope.tree.count());
        assert(!scope.exhausted);

        const offset = context.scratch.create(Symbol, .{
            .first = offset_none,
            .last = offset_none,
            .next = scope.symbols,
        }) orelse {
            scope.exhaust();

            return null;
        };

        if (!scope.table.insert(context, scope.tree, name, .{ .symbol = offset })) {
            scope.exhaust();

            return null;
        }

        scope.symbols = offset;

        return offset;
    }

    fn exhaust(scope: *Scope) void {
        assert(!scope.exhausted);
        assert(scope.context.scratch.used <= scope.context.scratch.bytes.len);

        scope.exhausted = true;
        nodes.record_exhausted(scope.outcome);
    }

    fn check_symbols(scope: *Scope) void {
        const limit = scope.context.scratch.used;

        assert(!scope.exhausted);
        assert(scope.symbols == offset_none or scope.symbols < limit);

        var offset = scope.symbols;

        for (0..limit + 1) |_| {
            if (offset == offset_none) return;

            const symbol = scope.symbol_at(offset).*;

            offset = symbol.next;

            if (symbol.first == symbol.last) continue;

            if (scope.extent != .exports) {
                scope.check_export_spaces(&symbol);
                scope.check_enum_starts(&symbol, .local);
            }

            if (scope.extent != .locals) {
                scope.check_enum_starts(&symbol, .named);
                scope.check_specifiers(&symbol);
            }

            for (std.enums.values(Export)) |exported| {
                if (scope.extent == .locals) {
                    if (exported == .named) continue;
                }

                const list = scope.declarations(&symbol, .{ .exported = exported });

                scope.check_enums(&list);
                scope.check_functions(&list);
                if (scope.extent == .exports) scope.check_signatures(&list);
                scope.check_namespaces(&list);
                scope.check_objects(&list);
            }
        }

        unreachable;
    }

    fn declarations(
        scope: *const Scope,
        symbol: *const Symbol,
        options: struct { exported: ?Export },
    ) Declarations {
        assert(symbol.first != offset_none);
        assert(symbol.last != offset_none);

        return .{ .exported = options.exported, .offset = symbol.first, .scope = scope };
    }

    fn check_export_spaces(scope: *Scope, symbol: *const Symbol) void {
        assert(symbol.first != offset_none);
        assert(symbol.first != symbol.last);

        const limit = scope.context.scratch.used;
        var spaces: [3]u32 = @splat(0);
        var checked = false;
        var list = scope.declarations(symbol, .{ .exported = null });

        for (0..limit + 1) |_| {
            const held = list.next() orelse break;
            if (held.apart) continue;

            spaces[@backingInt(held.seen)] |= held.entity.spaces();
            if (held.entity != .function) checked = true;
        }

        if (!checked) return;

        const default = spaces[@backingInt(Export.default)];
        const local = spaces[@backingInt(Export.local)];
        const named = spaces[@backingInt(Export.named)];
        const shared = (local & named) | (default & (local | named));
        if (shared == 0) return;

        list = scope.declarations(symbol, .{ .exported = null });

        for (0..limit + 1) |_| {
            const held = list.next() orelse break;
            if (held.apart) continue;

            if (held.entity.spaces() & shared != 0) scope.report(.invalid_declaration, held.name);
        }
    }

    fn check_enum_starts(scope: *Scope, symbol: *const Symbol, opened: Export) void {
        assert(opened != .default);
        assert(symbol.first != offset_none);

        const tree = scope.tree;
        const local = opened == .local;
        var bare = false;
        var count: u32 = 0;
        var list = scope.declarations(symbol, .{ .exported = if (local) null else opened });

        for (0..scope.context.scratch.used + 1) |_| {
            const held = list.next() orelse break;
            if (!held.entity.is_enum()) continue;

            if (local) {
                if (held.apart) continue;
            }

            if (count == 0) {
                if (held.exported != opened) return;
            }

            count += 1;

            const body = scan.child_of_kind(tree, held.node, .enum_body) orelse continue;
            const first = tree.child_first_of(body) orelse continue;
            if (tree.kind_at(first) == .enum_assignment) continue;
            if (bare) scope.report(.invalid_declaration, first);

            bare = true;
        }
    }

    fn check_specifiers(scope: *Scope, symbol: *const Symbol) void {
        assert(symbol.first != offset_none);
        assert(scope.extent != .locals);

        if (scope.table_of_file.exhausted) return;
        if (symbol.exports.flags & Entity.alias.flag() == 0) return;

        const taken = Entity.spaces_of(symbol.exports.flags);
        if (taken == 0) return;

        var list = scope.declarations(symbol, .{ .exported = .named });

        for (0..scope.context.scratch.used + 1) |_| {
            const held = list.next() orelse return;
            if (scope.tree.kind_at(held.node) != .export_specifier) continue;

            if (scope.specifier_flags(held.node) & taken != 0) {
                scope.report(.invalid_export, held.node);
            }
        }

        unreachable;
    }

    fn specifier_flags(scope: *const Scope, specifier: u32) u32 {
        const table = scope.table_of_file;
        const tree = scope.tree;

        assert(tree.kind_at(specifier) == .export_specifier);
        assert(!table.exhausted);

        const statement = tree.parent_of(tree.parent_of(specifier).?).?;
        if (scan.has_child_kind(tree, statement, .string_node)) return 0;

        const meaning = flag.namespace | flag.types | flag.value;

        const found = switch (resolve.resolve(table, .{
            .meaning = meaning,
            .node = tree.child_first_of(specifier).?,
        })) {
            .found => |held| held.symbol,
            .none, .refused, .reserved => return 0,
        };

        const target = follow(table, .{ .meaning = meaning, .symbol = found }) orelse return 0;
        const kept = &table.answers_of().spaces;
        if (kept.first(table.context.scratch, target)) |held| return held.*;

        const spaces = spaces_admitted(table, target);

        _ = kept.insert_kept(table.context.scratch, target, spaces);

        return spaces;
    }

    fn check_enums(scope: *Scope, all: *const Declarations) void {
        const context = scope.context;
        const mark = context.scratch.used;
        defer context.scratch.release(mark);

        assert(all.offset != offset_none);
        assert(all.scope == scope);

        const tree = scope.tree;
        var order: u32 = 0;
        var list = all.*;
        var table: members.TypeTable = .empty;

        for (0..mark + 1) |_| {
            const held = list.next() orelse break;
            if (!held.entity.is_enum()) continue;

            const body = scan.child_of_kind(tree, held.node, .enum_body) orelse continue;

            order += 1;

            scope.check_enum_members(.{ .body = body, .order = order }, &table);
        }
    }

    fn check_enum_members(
        scope: *Scope,
        options: struct { body: u32, order: u32 },
        table: *members.TypeTable,
    ) void {
        const context = scope.context;
        const tree = scope.tree;

        assert(tree.kind_at(options.body) == .enum_body);
        assert(options.order > 0);

        var child = tree.child_first_of(options.body);

        for (0..tree.count()) |_| {
            const member = child orelse break;
            const assigned = tree.kind_at(member) == .enum_assignment;
            const key = if (assigned) tree.child_first_of(member) orelse member else member;

            child = tree.sibling_next_of(member);

            const name = names.member_name(context, tree, key) orelse continue;
            var matches = table.find(context, tree, &name);

            if (matches.next()) |existing| {
                if (existing.value.order < options.order) scope.report(.duplicate_declaration, key);

                continue;
            }

            const inserted = table.insert(context, tree, key, .{
                .kind = .property,
                .order = options.order,
            });

            if (!inserted) return nodes.record_exhausted(scope.outcome);
        }
    }

    fn check_functions(scope: *Scope, all: *const Declarations) void {
        assert(all.offset != offset_none);
        assert(all.scope == scope);

        const count = scope.context.scratch.used;
        var classes: u32 = 0;
        var functions: u32 = 0;
        var implemented = false;
        var list = all.*;
        var lowest = offset_none;

        for (0..count + 1) |_| {
            const held = list.next() orelse break;

            lowest = @min(lowest, held.name);

            switch (held.entity) {
                .class => classes += @intFromBool(!held.ambient),
                .function => {
                    functions += 1;

                    if (held.ambient) continue;
                    if (scope.tree.kind_at(held.node) == .function_signature) continue;
                    if (implemented) scope.report(.duplicate_declaration, held.name);

                    implemented = true;
                },
                else => {},
            }
        }

        if (classes == 0) return;
        if (functions == 0) return;

        list = all.*;

        for (0..count + 1) |_| {
            const held = list.next() orelse break;
            if (held.name == lowest) continue;

            switch (held.entity) {
                .class, .function => scope.report(.invalid_declaration, held.name),
                else => {},
            }
        }
    }

    fn check_signatures(scope: *Scope, all: *const Declarations) void {
        assert(all.offset != offset_none);
        assert(scope.extent == .exports);

        const tree = scope.tree;
        const count = scope.context.scratch.used;
        var first: ?Declaration = null;
        var implementation: ?Declaration = null;
        var places = [_]bool{ false, false };
        var signed = false;
        var list = all.*;

        for (0..count + 1) |_| {
            const held = list.next() orelse break;

            first = first orelse held;

            if (held.entity != .function) continue;

            places[@intFromBool(held.ambient)] = true;

            if (scan.has_child_kind(tree, held.node, .statement_block)) {
                implementation = implementation orelse held;
            } else {
                signed = true;
            }
        }

        if (!signed) return;
        if (!places[0]) return;
        if (!places[1]) return;

        const opened = first.?;
        var ambient = opened.ambient;

        if (implementation) |held| {
            const body = symbols.scope_node(tree, held.node, .block);
            const shared = body == symbols.scope_node(tree, opened.node, .block);
            if (shared) ambient = held.ambient;
        }

        list = all.*;

        for (0..count + 1) |_| {
            const held = list.next() orelse break;
            if (held.ambient != ambient) scope.report(.invalid_declaration, held.name);
        }
    }

    fn check_namespaces(scope: *Scope, all: *const Declarations) void {
        assert(all.offset != offset_none);
        assert(all.scope == scope);

        const tree = scope.tree;
        const count = scope.context.scratch.used;
        var limit: u32 = 0;
        var list = all.*;

        for (0..count + 1) |_| {
            const held = list.next() orelse break;
            if (held.ambient) continue;

            switch (tree.kind_at(held.node)) {
                .abstract_class_declaration,
                .class_declaration,
                .function_declaration,
                .generator_function_declaration,
                => {
                    limit = held.node;

                    break;
                },
                else => {},
            }
        }

        list = all.*;

        for (0..count + 1) |_| {
            const held = list.next() orelse break;
            if (held.node >= limit) continue;
            if (held.ambient) continue;
            if (held.entity != .namespace_value) continue;
            if (nodes.namespace_state(scope.context, tree, held.node) != .value) continue;

            scope.report(.invalid_declaration, held.name);
        }
    }

    fn check_objects(scope: *Scope, all: *const Declarations) void {
        assert(all.offset != offset_none);
        assert(all.scope == scope);

        var longest: ?u32 = null;
        var count: u32 = 0;
        var list = all.*;

        for (0..scope.context.scratch.used + 1) |_| {
            const held = list.next() orelse break;
            if (!held.entity.is_object()) continue;

            count += 1;

            const previous = longest orelse {
                longest = held.node;

                continue;
            };

            const pair: ParameterLists = .init(scope.context, scope.tree, .{
                .next = held.node,
                .previous = previous,
            });

            if (!pair.identical()) scope.report(.invalid_declaration, held.name);
            if (pair.counts[1] > pair.counts[0]) longest = held.node;
        }

        if (count > 1) scope.check_object_members(all);
    }

    fn check_object_members(scope: *Scope, all: *const Declarations) void {
        const context = scope.context;
        const mark = context.scratch.used;
        defer context.scratch.release(mark);

        assert(all.offset != offset_none);
        assert(all.scope == scope);

        const tree = scope.tree;
        var list = all.*;
        var merge: members.Merge = .{};

        for (0..mark + 1) |_| {
            const held = list.next() orelse break;
            if (!held.entity.is_object()) continue;

            const body = scan.child_of_kind(tree, held.node, .interface_body) orelse
                scan.child_of_kind(tree, held.node, .class_body) orelse
                continue;

            merge.add(context, tree, scope.outcome, body);
        }
    }

    fn report(scope: *Scope, kind: Diagnostic.Kind, node: u32) void {
        const opened = scope.tree.parent_of(scope.container) orelse scope.container;

        assert(node < scope.tree.count());
        assert(scope.extent == .exports or node > opened);

        const start = scope.tree.at(node).token_start;

        scan.record_semantic(scope.context, scope.tree, scope.outcome, kind, start);
    }
};

const Group = struct {
    first: *symbols.Body,
    local: bool,
    table: *const Table,

    fn holds(group: *const Group, body: *const symbols.Body) bool {
        assert(body.node < group.table.tree.count());
        assert(body.owner.kind == group.first.owner.kind);

        return if (body.alone) false else body.local == group.local;
    }

    fn settle(group: *const Group) bool {
        const table = group.table;
        const count_max = table.tree.count();
        var body = group.first;
        var namespaces: u32 = 0;
        var together: u32 = 0;

        assert(group.first.node < count_max);
        assert(!table.exhausted);

        for (0..count_max) |_| {
            body_inherit(table, body);

            if (group.holds(body)) {
                assert(!body.checked);

                body.checked = true;
                together += 1;

                switch (table.tree.kind_at(body.node)) {
                    .class_body, .enum_body => {},
                    else => namespaces += 1,
                }
            }

            if (body.next == offset_none) break;

            body = table.body_at(body.next);
        } else unreachable;

        return if (namespaces == 0) false else together > 1;
    }

    fn check(group: *const Group, tree: *Tree, outcome: *Structure) void {
        const table = group.table;
        const context = table.context;
        const scratch = context.scratch;
        const mark = scratch.used;
        defer scratch.release(mark);

        assert(group.first.node < tree.count());
        assert(!table.exhausted);

        var body = group.first;

        var scope: Scope = .{
            .ambient = false,
            .container = body.node,
            .context = context,
            .extent = .exports,
            .outcome = outcome,
            .table_of_file = table,
            .tree = tree,
            .variable_scope = true,
        };

        for (0..tree.count()) |_| {
            if (group.holds(body)) {
                body.shared = true;
                scope.collect_body(body);
            }

            if (body.next == offset_none) break;

            body = table.body_at(body.next);
        } else unreachable;

        if (!scope.exhausted) scope.check_symbols();
    }
};

const ParameterLists = struct {
    context: *const Context,
    counts: [2]u32,
    firsts: [2]?u32,
    tree: *const Tree,

    fn init(
        context: *const Context,
        tree: *const Tree,
        pair: struct { next: u32, previous: u32 },
    ) ParameterLists {
        assert(pair.previous < pair.next);
        assert(pair.next < tree.count());

        var result: ParameterLists = .{
            .context = context,
            .counts = @splat(0),
            .firsts = @splat(null),
            .tree = tree,
        };

        for ([_]u32{ pair.previous, pair.next }, 0..) |node, side| {
            const list = scan.child_of_kind(tree, node, .type_parameters) orelse continue;
            var parameter = tree.child_first_of(list);

            result.firsts[side] = parameter;

            for (0..tree.count()) |_| {
                const held = parameter orelse break;

                result.counts[side] += 1;
                parameter = tree.sibling_next_of(held);
            }
        }

        return result;
    }

    fn identical(pair: *const ParameterLists) bool {
        const tree = pair.tree;

        assert((pair.firsts[0] == null) == (pair.counts[0] == 0));
        assert((pair.firsts[1] == null) == (pair.counts[1] == 0));

        var first = pair.firsts[0];
        var second = pair.firsts[1];

        for (0..@max(pair.counts[0], pair.counts[1])) |_| {
            if (!pair.position_identical(.{ .first = first, .second = second })) return false;
            if (first) |held| first = tree.sibling_next_of(held);
            if (second) |held| second = tree.sibling_next_of(held);
        }

        return true;
    }

    fn position_identical(
        pair: *const ParameterLists,
        options: struct { first: ?u32, second: ?u32 },
    ) bool {
        const tree = pair.tree;

        assert(options.first orelse options.second.? < tree.count());
        assert(options.second orelse options.first.? < tree.count());

        const left = options.first orelse return scan.has_child_kind(
            tree,
            options.second.?,
            .default_type,
        );

        const right = options.second orelse return scan.has_child_kind(tree, left, .default_type);

        return pair.parameters_identical(.{ .first = left, .second = right });
    }

    fn parameters_identical(
        pair: *const ParameterLists,
        options: struct { first: u32, second: u32 },
    ) bool {
        const context = pair.context;
        const tree = pair.tree;

        assert(options.first < options.second);
        assert(options.second < tree.count());

        const name_first = scan.child_of_kind(
            tree,
            options.first,
            .type_identifier,
        ) orelse return true;

        const name_second = scan.child_of_kind(
            tree,
            options.second,
            .type_identifier,
        ) orelse return true;

        if (!tokens.name_eql(&.{
            .first = nodes.name_atom_of(context, tree, name_first),
            .second = nodes.name_atom_of(context, tree, name_second),
        })) return false;

        for ([_]Kind{ .constraint, .default_type }) |kind| {
            const held_first = scan.child_of_kind(tree, options.first, kind) orelse continue;
            const held_second = scan.child_of_kind(tree, options.second, kind) orelse continue;
            const type_first = tree.child_first_of(held_first) orelse continue;
            const type_second = tree.child_first_of(held_second) orelse continue;

            if (pair.types_differ(.{ .first = type_first, .second = type_second })) return false;
        }

        return true;
    }

    fn types_differ(pair: *const ParameterLists, options: struct { first: u32, second: u32 }) bool {
        const context = pair.context;
        const tree = pair.tree;

        assert(options.first < options.second);
        assert(options.second < tree.count());

        const left = scan.unwrap_type_parens(tree, options.first);
        const right = scan.unwrap_type_parens(tree, options.second);
        const kind = tree.kind_at(left);

        for ([_]u32{ left, right }) |node| {
            switch (tree.kind_at(node)) {
                .literal_type, .object_type, .predefined_type => {},
                else => return false,
            }
        }

        if (kind != tree.kind_at(right)) return true;

        return switch (kind) {
            .literal_type => literals_differ(context, tree, .{ .first = left, .second = right }),
            .object_type => false,
            else => !std.mem.eql(
                u8,
                context.node_text(tree, left),
                context.node_text(tree, right),
            ),
        };
    }
};

pub fn check_node(table: *const Table, tree: *Tree, outcome: *Structure, node: u32) void {
    const context = table.context;

    assert(node < tree.count());
    assert(context.dialect.typed());

    const variable_scope = switch (tree.kind_at(node)) {
        .ambient_declaration, .enum_declaration, .internal_module, .module => {
            return check_bodies(table, tree, outcome, node);
        },
        .program => true,
        .statement_block => block_is_variable_scope(tree, node),
        .switch_body => false,
        else => return,
    };

    const body = if (table.exhausted) null else table.body_of(node);
    const shared = if (body) |held| held.shared else false;
    const scratch = context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    var scope: Scope = .{
        .ambient = scan.in_ambient_context(context, tree, node),
        .container = node,
        .context = context,
        .extent = if (shared) .locals else .whole,
        .global = if (body) |held| held.owner.kind == .global else !table.module_file,
        .outcome = outcome,
        .table_of_file = table,
        .tree = tree,
        .variable_scope = variable_scope,
    };

    if (tree.kind_at(node) == .switch_body) {
        var child = tree.child_first_of(node);

        for (0..tree.count()) |_| {
            const clause = child orelse break;

            scope.collect(clause);

            child = tree.sibling_next_of(clause);
        }
    } else {
        if (tree.kind_at(node) == .statement_block) {
            const parent = tree.parent_of(node).?;
            if (symbols.is_function(tree, parent)) scope.function = parent;
        }

        scope.collect_hoisted(node);
    }

    if (!scope.exhausted) scope.check_symbols();
}

fn check_bodies(table: *const Table, tree: *Tree, outcome: *Structure, node: u32) void {
    assert(node < tree.count());
    assert(table.context.dialect.typed());

    if (table.exhausted) return;

    switch (tree.kind_at(node)) {
        .ambient_declaration => {
            const block = tree.child_first_of(node) orelse return;
            if (tree.kind_at(block) == .statement_block) check_group(table, tree, outcome, block);
        },
        .enum_declaration => {
            const body = scan.child_of_kind(tree, node, .enum_body) orelse return;

            check_group(table, tree, outcome, body);
        },
        else => {
            var name = declared_name(tree, node);

            for (0..tree.count()) |_| {
                const held = name orelse break;
                const options: Segment = .{ .module = node, .name = held };
                const body = segment_body(tree, options) orelse return;

                check_group(table, tree, outcome, body);

                name = segment_next(tree, options);
            } else unreachable;

            if (declared_name(tree, node) != null) return;

            const block = scan.child_of_kind(tree, node, .statement_block) orelse return;

            check_group(table, tree, outcome, block);
        },
    }
}

fn check_group(table: *const Table, tree: *Tree, outcome: *Structure, node: u32) void {
    assert(node < tree.count());
    assert(!table.exhausted);

    const opened = table.body_of(node) orelse return;

    body_inherit(table, opened);

    if (opened.alone) return;
    if (opened.checked) return;

    const group: Group = .{
        .first = table.bodies_first(opened.owner),
        .local = opened.local,
        .table = table,
    };

    if (group.settle()) group.check(tree, outcome);
}

fn body_inherit(table: *const Table, body: *symbols.Body) void {
    assert(body.node < table.tree.count());
    assert(!table.exhausted);

    if (body.outer == offset_none) return;

    const outer = table.body_at(body.outer);

    body.alone = body.alone or outer.alone;
    body.local = body.local or outer.local;
}

fn literals_differ(
    context: *const Context,
    tree: *const Tree,
    pair: struct { first: u32, second: u32 },
) bool {
    assert(pair.first < pair.second);
    assert(pair.second < tree.count());

    if (literal_name(context, tree, pair.first)) |left| {
        if (literal_name(context, tree, pair.second)) |right| {
            if (left.atom.is_string != right.atom.is_string) return true;
            return !left.eql(&right);
        }
    }

    for ([_]u32{ pair.first, pair.second }) |node| {
        const span = tree.at(node);
        if (span.token_end - span.token_start != 1) return false;
        if (scan.is_bigint_literal(context.node_text(tree, node))) return false;
    }

    return !std.mem.eql(
        u8,
        context.node_text(tree, pair.first),
        context.node_text(tree, pair.second),
    );
}

fn literal_name(context: *const Context, tree: *const Tree, node: u32) ?names.MemberName {
    assert(node < tree.count());
    assert(tree.kind_at(node) == .literal_type);

    const inner = tree.child_first_of(node) orelse return null;

    return names.signed_name(context, tree, inner);
}

fn block_is_variable_scope(tree: *const Tree, block: u32) bool {
    assert(block < tree.count());
    assert(tree.kind_at(block) == .statement_block);

    const parent = tree.parent_of(block) orelse return false;

    return switch (tree.kind_at(parent)) {
        .ambient_declaration,
        .arrow_function,
        .class_static_block,
        .function_declaration,
        .function_expression,
        .generator_function,
        .generator_function_declaration,
        .internal_module,
        .method_definition,
        .module,
        => true,
        else => false,
    };
}

fn declared_name(tree: *const Tree, node: u32) ?u32 {
    assert(node < tree.count());
    assert(tree.kind_at(node).is_node());

    var child = nodes.child_non_decorator_first(tree, node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;

        switch (tree.kind_at(held)) {
            .identifier_node, .type_identifier, .undefined => return held,
            .member_expression, .nested_identifier => child = tree.child_first_of(held),
            else => return null,
        }
    }

    unreachable;
}

fn spaces_admitted(table: *const Table, symbol: u32) u32 {
    assert(symbol != offset_none);
    assert(!table.exhausted);

    var admitted: u32 = 0;
    var offset = table.symbol_at(symbol).first;

    for (0..table.tree.count()) |_| {
        if (offset == offset_none) break;

        const held = table.declaration_at(offset);

        if (entity_of(held.flags)) |entity| {
            if (admitted & entity.excludes() == 0) admitted |= entity.flag();
        }

        offset = held.next;
    } else unreachable;

    return if (admitted == 0) 0 else Entity.spaces_of(admitted);
}

fn entity_of(flags: u32) ?Entity {
    assert(flags != 0);
    assert(@popCount(flags) == 1);

    return switch (flags) {
        flag.class => .class,
        flag.enum_const => .enum_const,
        flag.enum_member => .enum_member,
        flag.enum_regular => .enum_regular,
        flag.function => .function,
        flag.interface => .interface,
        flag.module_empty => .namespace_empty,
        flag.module_value => .namespace_value,
        flag.type_alias => .type_alias,
        flag.type_parameter => .type_parameter,
        flag.variable_block => .variable_block,
        flag.variable_function => .variable_function,
        else => null,
    };
}

fn member_entity(context: *const Context, tree: *const Tree, member: u32) ?Entity {
    assert(member < tree.count());
    assert(context.dialect.typed());

    return switch (tree.kind_at(member)) {
        .field_definition, .public_field_definition => {
            const key = scan.member_key_node(tree, member) orelse return null;
            const end = tree.at(key).token_start;
            const start = tree.at(member).token_start;
            const word = scan.word_in_range(context, .{ .end = end, .start = start }, "accessor");
            const accessor = word != null;

            return if (accessor) .member_accessor else .member_property;
        },
        .abstract_method_signature, .method_definition, .method_signature => {
            return switch (scan.accessor_kind(context, tree, member)) {
                .get => .member_getter,
                .none => .member_method,
                .set => .member_setter,
            };
        },
        else => null,
    };
}

fn segment_body(tree: *const Tree, segment: Segment) ?u32 {
    assert(segment.module < segment.name);
    assert(segment.name < tree.count());

    if (segment_next(tree, segment) != null) return segment.name;

    return scan.child_of_kind(tree, segment.module, .statement_block);
}

fn segment_next(tree: *const Tree, segment: Segment) ?u32 {
    assert(segment.module < segment.name);
    assert(segment.name < tree.count());

    var path = segment.name;
    const parent = tree.parent_of(path).?;

    if (symbols.is_path(tree.kind_at(parent))) {
        if (tree.child_first_of(parent) != path) path = parent;
    }

    const above = tree.parent_of(path).?;
    if (above == segment.module) return null;
    if (!symbols.is_path(tree.kind_at(above))) return null;

    const last = nodes.child_last_of(tree, above) orelse return null;

    return if (last == segment.name) null else last;
}

fn is_function_kind(kind: Kind) bool {
    return switch (kind) {
        .function_declaration, .function_signature, .generator_function_declaration => true,
        else => false,
    };
}

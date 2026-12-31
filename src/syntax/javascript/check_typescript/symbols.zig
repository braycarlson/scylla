const std = @import("std");
const assert = std.debug.assert;
const Answers = @import("answers.zig").Answers;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Scratch = @import("../scratch.zig");
const TreeType = @import("../../tree.zig").TreeType;
const TrieType = @import("../trie.zig").TrieType;
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const scan = @import("scan.zig");
const Tree = TreeType(Kind);
const offset_none = Scratch.offset_none;
pub const none = offset_none;

pub const flag = struct {
    pub const alias: u32 = 1 << 0;
    pub const class: u32 = 1 << 1;
    pub const enum_const: u32 = 1 << 2;
    pub const enum_member: u32 = 1 << 3;
    pub const enum_regular: u32 = 1 << 4;
    pub const function: u32 = 1 << 5;
    pub const interface: u32 = 1 << 6;
    pub const module_empty: u32 = 1 << 7;
    pub const module_value: u32 = 1 << 8;
    pub const type_alias: u32 = 1 << 9;
    pub const type_parameter: u32 = 1 << 10;
    pub const variable_block: u32 = 1 << 11;
    pub const variable_function: u32 = 1 << 12;
    pub const enumeration = enum_const | enum_regular;
    pub const module = module_empty | module_value;
    pub const namespace = enumeration | module;
    pub const shape = interface | type_alias | type_parameter;
    pub const types = class | enum_member | enumeration | shape;
    pub const value = class | enum_member | enumeration | function | module_value | variable;
    pub const variable = variable_block | variable_function;
};

pub const Container = struct {
    kind: ContainerKind,
    owner: u32,

    fn hash(container: Container, name: names.MemberName) u32 {
        assert(container.owner != offset_none);
        assert(name.atom.text.len <= std.math.maxInt(u32));

        return name.hash() ^ container.mixed();
    }

    fn mixed(container: Container) u32 {
        assert(container.owner != offset_none);
        assert(container.kind != .global or container.owner == 0);

        const result = container.owner *% 0x9e37_79b1 +% @backingInt(container.kind);

        return result ^ result >> 15;
    }

    fn eql(container: Container, other: Container) bool {
        return container.kind == other.kind and container.owner == other.owner;
    }
};

pub const ContainerKind = enum(u32) {
    exports,
    global,
    itself,
    locals,
    modules,
};

pub const Declaration = struct {
    exported: bool align(4),
    flags: u32,
    name: u32,
    next: u32 = offset_none,
    node: u32,
};

pub const Symbol = struct {
    container: Container,
    first: u32,
    flags: u32,
    last: u32,
    name: u32,
    namesake: u32 = offset_none,
    previous: u32,
};

pub const Named = struct {
    count: u32,
    first: u32,
    scattered: bool align(4),
};

pub const Body = struct {
    alone: bool align(4) = false,
    checked: bool align(4) = false,
    exports_all: bool align(4),
    local: bool align(4) = false,
    module: u32,
    next: u32 = offset_none,
    node: u32,
    outer: u32 = offset_none,
    owner: Container,
    segments: u32,
    shared: bool align(4) = false,
};

pub const InferAnswer = struct {
    conditional: u32,
};

const Nesting = struct {
    conditional: u32,
    infers: bool align(4),
    outer: u32,
};

const SymbolEntry = struct {
    symbol: u32,
};

const BodyEntry = struct {
    body: u32,
};

const Bodies = struct {
    first: u32,
    last: u32,
    owner: Container,
};

pub const Place = enum {
    block,
    function,
};

pub const Table = struct {
    answers: u32 = offset_none,
    bodies: TrieType(BodyEntry) = .empty,
    context: *const Context,
    entries: TrieType(SymbolEntry) = .empty,
    exhausted: bool = false,
    module_file: bool,
    nestings: TrieType(Nesting) = .empty,
    newest: u32 = offset_none,
    owners: TrieType(Bodies) = .empty,
    tree: *const Tree,

    pub fn init(context: *const Context, tree: *const Tree, module_file: bool) Table {
        assert(context.dialect.typed());
        assert(context.tokens.len == context.raw.len);

        var table: Table = .{ .context = context, .module_file = module_file, .tree = tree };

        table.answers = context.scratch.create_kept(Answers, .empty) orelse offset_none;
        table.exhausted = table.answers == offset_none;

        for (0..tree.count()) |position| {
            if (table.exhausted) break;

            table.collect(@intCast(position));
        }

        return table;
    }

    pub fn answers_of(table: *const Table) *Answers {
        assert(!table.exhausted);
        assert(table.answers != offset_none);

        return table.context.scratch.at(Answers, table.answers);
    }

    pub fn symbol_at(table: *const Table, offset: u32) *Symbol {
        assert(offset != offset_none);

        const symbol = table.context.scratch.at(Symbol, offset);

        assert(symbol.name < table.tree.count());

        return symbol;
    }

    pub fn declaration_at(table: *const Table, offset: u32) *Declaration {
        assert(offset != offset_none);

        const declaration = table.context.scratch.at(Declaration, offset);

        assert(declaration.node < table.tree.count());

        return declaration;
    }

    pub fn declaration_of(
        table: *const Table,
        options: struct { flags: u32, symbol: u32 },
    ) ?*Declaration {
        assert(options.symbol < table.context.scratch.used);
        assert(options.flags != 0);

        const found = table.symbol_at(options.symbol);
        if (found.flags & options.flags == 0) return null;

        var offset = found.first;

        for (0..table.tree.count()) |_| {
            if (offset == offset_none) return null;

            const held = table.declaration_at(offset);
            if (held.flags & options.flags != 0) return held;

            offset = held.next;
        }

        return null;
    }

    pub fn exports_of(table: *const Table, symbol: u32) Container {
        assert(table.symbol_at(symbol).flags != 0);
        assert(table.context.dialect.typed());

        return .{ .kind = .exports, .owner = symbol };
    }

    pub fn global(table: *const Table) Container {
        assert(table.tree.count() > 0);
        assert(table.context.dialect.typed());

        return .{ .kind = if (table.module_file) .global else .locals, .owner = 0 };
    }

    pub fn body_of(table: *const Table, node: u32) ?*Body {
        const scratch = table.context.scratch;

        assert(node < table.tree.count());

        var matches = table.bodies.find(scratch, node);
        const entry = matches.advance(scratch) orelse return null;
        const body = scratch.at(Body, entry.body);

        assert(body.node == node);

        return body;
    }

    pub fn body_at(table: *const Table, offset: u32) *Body {
        assert(offset != offset_none);

        const body = table.context.scratch.at(Body, offset);

        assert(body.node < table.tree.count());

        return body;
    }

    pub fn bodies_first(table: *const Table, owner: Container) *Body {
        assert(owner.owner != offset_none);

        const bodies = table.bodies_of(owner).?;

        assert(bodies.first <= bodies.last);
        assert(bodies.owner.eql(owner));

        return table.body_at(bodies.first);
    }

    fn bodies_of(table: *const Table, owner: Container) ?*Bodies {
        const scratch = table.context.scratch;

        assert(owner.owner != offset_none);

        var matches = table.owners.find(scratch, owner.mixed());

        for (0..table.tree.count() + 1) |_| {
            const bodies = matches.advance(scratch) orelse return null;
            if (bodies.owner.eql(owner)) return bodies;
        }

        unreachable;
    }

    pub fn conditional_outer(table: *const Table, node: u32) u32 {
        assert(node < table.tree.count());

        const nesting = table.nesting_of(node) orelse return node;

        assert(nesting.outer <= node);

        return nesting.outer;
    }

    pub fn infer_conditional(table: *const Table, node: u32) ?u32 {
        const infers = &table.answers_of().infers;
        const scratch = table.context.scratch;
        const tree = table.tree;

        assert(node < tree.count());
        assert(tree.kind_at(node) == .infer_type);

        var inner = node;
        var steps: u32 = 0;

        const conditional = for (0..tree.count()) |_| {
            if (infers.first(scratch, inner)) |held| break held.conditional;

            const parent = tree.parent_of(inner) orelse break offset_none;

            if (tree.kind_at(parent) == .conditional_type) {
                const extended = scan.child_at(tree, .{ .node = parent, .target = 1 });
                if (extended == inner) break parent;
            }

            inner = parent;
            steps += 1;
        } else unreachable;

        if (steps >= infer_steps_kept_min) {
            inner = node;

            for (0..steps) |_| {
                const answer: InferAnswer = .{ .conditional = conditional };

                _ = infers.insert_kept(scratch, inner, answer) orelse break;

                inner = tree.parent_of(inner).?;
            }
        }

        return if (conditional == offset_none) null else conditional;
    }

    fn parameter_scope(table: *const Table, node: u32) ?u32 {
        const tree = table.tree;

        assert(node < tree.count());
        assert(node > 0);

        return switch (tree.kind_at(node)) {
            .infer_type => table.infer_conditional(node),
            .mapped_type_clause => tree.parent_of(node).?,
            .type_parameter => tree.parent_of(tree.parent_of(node).?),
            else => null,
        };
    }

    fn nesting_of(table: *const Table, conditional: u32) ?*Nesting {
        const scratch = table.context.scratch;

        assert(conditional < table.tree.count());

        if (table.tree.kind_at(conditional) != .conditional_type) return null;

        var matches = table.nestings.find(scratch, conditional);
        const nesting = matches.advance(scratch) orelse return null;

        assert(nesting.conditional == conditional);

        return nesting;
    }

    fn nesting_keep(table: *Table, held: Nesting) void {
        assert(table.nesting_of(held.conditional) == null);
        assert(!table.exhausted);

        _ = table.nestings.insert(table.context.scratch, held.conditional, held) orelse {
            table.exhausted = true;
        };
    }

    pub fn find(table: *const Table, container: Container, name: names.MemberName) ?u32 {
        const scratch = table.context.scratch;

        assert(container.owner != offset_none);
        assert(name.atom.text.len <= std.math.maxInt(u32));
        assert(table.context.dialect.typed());

        var matches = table.entries.find(scratch, container.hash(name));

        for (0..scratch.used + 1) |_| {
            const entry = matches.advance(scratch) orelse return null;
            const symbol = table.symbol_at(entry.symbol);
            if (!symbol.container.eql(container)) continue;

            const held = names.symbol_name(table.context, table.tree, symbol.name).?;
            if (held.eql(&name)) return entry.symbol;
        }

        unreachable;
    }

    pub fn lookup(
        table: *const Table,
        container: Container,
        name: names.MemberName,
        meaning: u32,
    ) ?u32 {
        assert(container.owner != offset_none);
        assert(meaning != 0);
        assert(name.atom.text.len <= std.math.maxInt(u32));

        const symbol = table.find(container, name) orelse return null;
        const flags = table.symbol_at(symbol).flags;

        return if (flags & (meaning | flag.alias) == 0) null else symbol;
    }

    pub fn symbol_of(table: *const Table, node: u32) ?u32 {
        const tree = table.tree;

        assert(node < tree.count());
        assert(!table.exhausted);

        const exported = statement_is_exported(tree, node);

        const name = switch (tree.kind_at(node)) {
            .abstract_class_declaration,
            .class,
            .class_declaration,
            => nodes.class_name_node(tree, node),
            .import_alias, .import_require_clause => tree.child_first_of(node),
            .infer_type,
            .interface_declaration,
            .mapped_type_clause,
            .type_alias_declaration,
            .type_parameter,
            => scan.child_of_kind(tree, node, .type_identifier),
            .optional_parameter, .required_parameter => parameter_name(tree, node),
            .variable_declarator => tree.child_first_of(node),
            else => null,
        } orelse return null;

        const container: Container = switch (tree.kind_at(node)) {
            .class => if (exported)
                table.container_of(node, .block, true)
            else
                .{ .kind = .itself, .owner = node },
            .infer_type, .mapped_type_clause, .type_parameter => locals_of(
                table.parameter_scope(node) orelse return null,
            ),
            .optional_parameter, .required_parameter => blk: {
                const list = tree.parent_of(node).?;
                if (tree.kind_at(list) != .formal_parameters) return null;

                break :blk locals_of(tree.parent_of(list).?);
            },
            .variable_declarator => blk: {
                const statement = tree.parent_of(node).?;
                const block = tree.kind_at(statement) == .lexical_declaration;
                const held = statement_is_exported(tree, statement);

                break :blk table.container_of(statement, if (block) .block else .function, held);
            },
            else => table.container_of(node, .block, exported),
        };

        const held = names.symbol_name(table.context, tree, name) orelse return null;

        return table.find(container, held);
    }

    fn collect(table: *Table, node: u32) void {
        const tree = table.tree;

        assert(node < tree.count());
        assert(!table.exhausted);

        switch (tree.kind_at(node)) {
            .abstract_class_declaration, .class_declaration => table.collect_class(node),
            .ambient_declaration => table.collect_global(node),
            .class => table.collect_expression(.{ .flags = flag.class, .node = node }),
            .conditional_type => table.collect_conditional(node),
            .enum_declaration => table.collect_enum(node),
            .function_declaration,
            .function_signature,
            .generator_function_declaration,
            => {
                table.declare_statement(nodes.function_name_node(tree, node), .{
                    .flags = flag.function,
                    .node = node,
                });
            },
            .function_expression,
            .generator_function,
            => table.collect_expression(.{ .flags = flag.function, .node = node }),
            .identifier_node,
            .shorthand_property_identifier_pattern,
            .undefined,
            => table.collect_binding(node),
            .import_alias,
            .import_clause,
            .import_require_clause,
            .import_specifier,
            .namespace_import,
            => table.collect_import(node),
            .interface_declaration => {
                const name = scan.child_of_kind(tree, node, .type_identifier);

                table.declare_statement(name, .{ .flags = flag.interface, .node = node });
            },
            .internal_module, .module => table.collect_module(node),
            .type_alias_declaration => {
                const name = scan.child_of_kind(tree, node, .type_identifier);

                table.declare_statement(name, .{ .flags = flag.type_alias, .node = node });
            },
            .type_identifier => table.collect_type_parameter(node),
            else => {},
        }
    }

    fn collect_binding(table: *Table, name: u32) void {
        const tree = table.tree;

        assert(name < tree.count());
        assert(!table.exhausted);

        const owner = binding_owner(table.context, tree, name) orelse return;

        switch (tree.kind_at(owner)) {
            .arrow_function, .catch_clause, .index_signature => {
                const caught = tree.kind_at(owner) == .catch_clause;

                _ = table.declare(
                    locals_of(owner),
                    &.{
                        .exported = false,
                        .flags = if (caught) flag.variable_block else flag.variable_function,
                        .name = name,
                        .node = owner,
                    },
                );
            },
            .for_in_statement => {
                const kind = nodes.for_in_declaration_kind(table.context, tree, owner).?;

                if (kind == .variable_declaration) {
                    table.declare_in(owner, .function, &.{
                        .exported = false,
                        .flags = flag.variable_function,
                        .name = name,
                        .node = owner,
                    });
                } else {
                    _ = table.declare(locals_of(owner), &.{
                        .exported = false,
                        .flags = flag.variable_block,
                        .name = name,
                        .node = owner,
                    });
                }
            },
            .optional_parameter, .required_parameter => {
                const function = tree.parent_of(tree.parent_of(owner).?).?;

                _ = table.declare(locals_of(function), &.{
                    .exported = false,
                    .flags = flag.variable_function,
                    .name = name,
                    .node = owner,
                });
            },
            .variable_declarator => {
                const statement = tree.parent_of(owner).?;
                const block = tree.kind_at(statement) == .lexical_declaration;

                table.declare_in(
                    statement,
                    if (block) .block else .function,
                    &.{
                        .exported = statement_is_exported(tree, statement),
                        .flags = if (block) flag.variable_block else flag.variable_function,
                        .name = name,
                        .node = owner,
                    },
                );
            },
            else => unreachable,
        }
    }

    fn collect_class(table: *Table, node: u32) void {
        const tree = table.tree;

        assert(node < tree.count());
        assert(!table.exhausted);

        const name = nodes.class_name_node(tree, node) orelse return;
        const exported = statement_is_exported(tree, node);
        const container = table.container_of(node, .block, exported);

        const symbol = table.declare(container, &.{
            .exported = exported,
            .flags = flag.class,
            .name = name,
            .node = node,
        }) orelse return;

        const body = scan.child_of_kind(tree, node, .class_body) orelse return;
        const parent = tree.parent_of(node).?;

        const default = if (tree.kind_at(parent) == .export_statement)
            scan.export_is_default(table.context, tree, parent)
        else
            false;

        _ = table.open(&.{
            .alone = default,
            .exports_all = true,
            .module = node,
            .node = body,
            .outer = table.body_around(node),
            .owner = table.exports_of(symbol),
            .segments = 1,
        });
    }

    fn collect_conditional(table: *Table, node: u32) void {
        const tree = table.tree;

        assert(tree.kind_at(node) == .conditional_type);
        assert(!table.exhausted);

        const inner = tree.rise_of(node).top;
        const parent = tree.parent_of(inner) orelse return;
        if (tree.kind_at(parent) != .conditional_type) return;

        const above: Nesting = if (table.nesting_of(parent)) |held|
            held.*
        else
            .{ .conditional = parent, .infers = false, .outer = parent };

        var outer = above.outer;

        if (above.infers) {
            if (scan.child_at(tree, .{ .node = parent, .target = 2 }) == inner) outer = node;
        }

        table.nesting_keep(.{ .conditional = node, .infers = false, .outer = outer });
    }

    fn collect_enum(table: *Table, node: u32) void {
        const context = table.context;
        const tree = table.tree;

        assert(tree.kind_at(node) == .enum_declaration);
        assert(!table.exhausted);

        const name = scan.child_of_kind(tree, node, .identifier_node) orelse return;
        const body = scan.child_of_kind(tree, node, .enum_body) orelse return;
        const first = nodes.node_first_significant_token(context, tree, node) orelse return;
        const constant = context.raw[first] == .const_keyword;
        const container = table.container_of(node, .block, statement_is_exported(tree, node));

        const symbol = table.declare(
            container,
            &.{
                .exported = statement_is_exported(tree, node),
                .flags = if (constant) flag.enum_const else flag.enum_regular,
                .name = name,
                .node = node,
            },
        ) orelse return;

        const owner = table.exports_of(symbol);

        _ = table.open(&.{
            .exports_all = true,
            .module = node,
            .node = body,
            .outer = table.body_around(node),
            .owner = owner,
            .segments = 1,
        });

        var child = tree.child_first_of(body);

        for (0..tree.count()) |_| {
            const member = child orelse return;

            child = tree.sibling_next_of(member);

            const key = if (tree.kind_at(member) == .enum_assignment)
                tree.child_first_of(member) orelse continue
            else
                member;

            if (names.symbol_name(context, tree, key) == null) continue;

            _ = table.declare(owner, &.{
                .exported = true,
                .flags = flag.enum_member,
                .name = key,
                .node = member,
            }) orelse return;
        }
    }

    fn collect_expression(table: *Table, options: struct { flags: u32, node: u32 }) void {
        const tree = table.tree;

        assert(options.node < tree.count());
        assert(options.flags == flag.class or options.flags == flag.function);
        assert(!table.exhausted);

        const name = if (options.flags == flag.class)
            nodes.class_name_node(tree, options.node) orelse return
        else
            nodes.function_name_node(tree, options.node) orelse return;

        const parent = tree.parent_of(options.node) orelse return;
        if (tree.kind_at(parent) == .export_statement) {
            return table.declare_statement(name, .{ .flags = options.flags, .node = options.node });
        }

        _ = table.declare(.{ .kind = .itself, .owner = options.node }, &.{
            .exported = false,
            .flags = options.flags,
            .name = name,
            .node = options.node,
        });
    }

    fn collect_global(table: *Table, node: u32) void {
        const tree = table.tree;

        assert(tree.kind_at(node) == .ambient_declaration);
        assert(!table.exhausted);

        const block = tree.child_first_of(node) orelse return;
        if (tree.kind_at(block) != .statement_block) return;

        table.open_global(block);
    }

    fn collect_import(table: *Table, node: u32) void {
        const tree = table.tree;

        assert(node < tree.count());
        assert(!table.exhausted);

        const first = tree.child_first_of(node) orelse return;

        const name = if (tree.kind_at(node) == .import_specifier)
            nodes.child_last_of(tree, node) orelse return
        else
            first;

        if (tree.kind_at(name) != .identifier_node) return;

        table.declare_statement(name, .{ .flags = flag.alias, .node = node });
    }

    fn collect_module(table: *Table, node: u32) void {
        const context = table.context;
        const tree = table.tree;

        assert(node < tree.count());
        assert(!table.exhausted);

        const block = scan.child_of_kind(tree, node, .statement_block);
        const root = tree.child_first_of(node) orelse return;

        if (tree.kind_at(node) == .module) {
            if (scan.module_is_global(context, tree, node)) return table.open_global(block);
        }

        const empty = nodes.namespace_is_type_only(context, tree, node);
        const exported = statement_is_exported(tree, node);
        const quoted = tree.kind_at(root) == .string_node;

        var container: Container = if (quoted)
            .{ .kind = .modules, .owner = 0 }
        else
            table.container_of(node, .block, exported);

        var outer = table.body_around(node);
        var path = path_first(tree, root);
        var segments: u32 = 0;

        for (0..tree.count()) |_| {
            const joined = is_path(tree.kind_at(path));
            const name = if (joined) nodes.child_last_of(tree, path).? else path;
            if (names.symbol_name(context, tree, name) == null) return;

            const symbol = table.declare(container, &.{
                .exported = exported or segments > 0,
                .flags = if (empty) flag.module_empty else flag.module_value,
                .name = name,
                .node = node,
            }) orelse return;

            container = table.exports_of(symbol);
            segments += 1;

            if (path == root) break;

            const opened = table.open(&.{
                .exports_all = true,
                .module = node,
                .node = name,
                .outer = outer,
                .owner = container,
                .segments = 1,
            }) orelse return;

            outer = opened;
            path = tree.parent_of(path).?;
        }

        const body = block orelse return;

        _ = table.open(&.{
            .alone = quoted and scope_node(tree, node, .block) != 0,
            .exports_all = scan.declarations_auto_exported(context, tree, body),
            .module = node,
            .node = body,
            .outer = outer,
            .owner = container,
            .segments = segments,
        });
    }

    fn open_global(table: *Table, block: ?u32) void {
        assert(!table.exhausted);
        assert(block orelse 0 < table.tree.count());

        const node = block orelse return;
        if (!table.module_file) return;

        const owner = table.global();

        _ = table.open(&.{
            .exports_all = !scan.holds_export_clause(table.context, table.tree, node),
            .module = node,
            .node = node,
            .owner = owner,
            .segments = 1,
        });
    }

    fn collect_type_parameter(table: *Table, name: u32) void {
        const tree = table.tree;

        assert(tree.kind_at(name) == .type_identifier);
        assert(!table.exhausted);

        const node = tree.parent_of(name) orelse return;
        if (tree.child_first_of(node) != name) return;

        const owner = table.parameter_scope(node) orelse return;

        if (tree.kind_at(node) == .infer_type) {
            table.note_infer(owner);

            if (table.exhausted) return;
        }

        _ = table.declare(locals_of(owner), &.{
            .exported = false,
            .flags = flag.type_parameter,
            .name = name,
            .node = node,
        });
    }

    fn note_infer(table: *Table, conditional: u32) void {
        assert(table.tree.kind_at(conditional) == .conditional_type);
        assert(!table.exhausted);

        if (table.nesting_of(conditional)) |held| {
            held.infers = true;
        } else {
            table.nesting_keep(.{
                .conditional = conditional,
                .infers = true,
                .outer = conditional,
            });
        }
    }

    fn declare_statement(
        table: *Table,
        name: ?u32,
        options: struct { flags: u32, node: u32 },
    ) void {
        assert(options.node < table.tree.count());
        assert(name == null or name.? < table.tree.count());
        assert(@popCount(options.flags) == 1);

        const held = name orelse return;

        table.declare_in(options.node, .block, &.{
            .exported = statement_is_exported(table.tree, options.node),
            .flags = options.flags,
            .name = held,
            .node = options.node,
        });
    }

    fn declare_in(
        table: *Table,
        statement: u32,
        place: Place,
        declaration: *const Declaration,
    ) void {
        assert(statement < table.tree.count());
        assert(declaration.name < table.tree.count());

        const container = table.container_of(statement, place, declaration.exported);

        _ = table.declare(container, declaration);
    }

    pub fn container_of(
        table: *const Table,
        statement: u32,
        place: Place,
        exported: bool,
    ) Container {
        assert(statement < table.tree.count());
        assert(table.context.dialect.typed());

        const owner = scope_node(table.tree, statement, place);

        if (table.body_of(owner)) |body| {
            if (body.exports_all) return body.owner;
            if (exported) return body.owner;
        }

        return locals_of(owner);
    }

    fn declare(table: *Table, container: Container, declaration: *const Declaration) ?u32 {
        const context = table.context;
        const scratch = context.scratch;

        assert(container.owner != offset_none);
        assert(@popCount(declaration.flags) == 1);
        assert(declaration.next == offset_none);

        if (table.exhausted) return null;

        const name = names.symbol_name(context, table.tree, declaration.name) orelse return null;
        const offset = scratch.create(Declaration, declaration.*) orelse return table.exhaust();

        if (table.find(container, name)) |found| {
            const symbol = table.symbol_at(found);

            table.declaration_at(symbol.last).next = offset;
            symbol.flags |= declaration.flags;
            symbol.last = offset;

            return found;
        }

        const symbol = scratch.create(Symbol, .{
            .container = container,
            .first = offset,
            .flags = declaration.flags,
            .last = offset,
            .name = declaration.name,
            .previous = table.newest,
        }) orelse return table.exhaust();

        const entry: SymbolEntry = .{ .symbol = symbol };

        _ = table.entries.insert(scratch, container.hash(name), entry) orelse
            return table.exhaust();

        table.newest = symbol;

        return symbol;
    }

    pub fn named_as(table: *const Table, name: *const names.MemberName) ?*Named {
        assert(!table.exhausted);
        assert(name.atom.text.len <= std.math.maxInt(u32));

        if (!table.answers_of().names_collected) table.collect_names();

        return table.named_held(name);
    }

    fn named_held(table: *const Table, name: *const names.MemberName) ?*Named {
        const answers = table.answers_of();
        const scratch = table.context.scratch;

        assert(answers.names_collected);
        assert(name.atom.text.len <= std.math.maxInt(u32));

        var matches = answers.named.find(scratch, name.hash());

        for (0..table.tree.count() + 1) |_| {
            const named = matches.advance(scratch) orelse return null;
            const symbol = table.symbol_at(named.first);
            const held = names.symbol_name(table.context, table.tree, symbol.name).?;
            if (held.eql(name)) return named;
        }

        unreachable;
    }

    fn collect_names(table: *const Table) void {
        const answers = table.answers_of();

        assert(!answers.names_collected);
        assert(!table.exhausted);

        answers.names_collected = true;

        var offset = table.newest;

        for (0..table.tree.count() + 1) |_| {
            if (offset == offset_none) return;

            table.collect_name(offset);

            offset = table.symbol_at(offset).previous;
        }

        unreachable;
    }

    fn collect_name(table: *const Table, symbol: u32) void {
        assert(symbol != offset_none);
        assert(symbol < table.context.scratch.used);

        const answers = table.answers_of();
        const created = table.symbol_at(symbol);

        assert(answers.names_collected);
        assert(created.namesake == offset_none);

        const declared = table.declaration_at(created.first).node;

        const scattered = created.container.kind == .exports or
            table.tree.kind_at(declared) == .infer_type;

        const name = names.symbol_name(table.context, table.tree, created.name).?;

        if (table.named_held(&name)) |named| {
            created.namesake = named.first;
            named.count += 1;
            named.first = symbol;
            named.scattered = named.scattered or scattered;
        } else {
            _ = answers.named.insert_kept(table.context.scratch, name.hash(), .{
                .count = 1,
                .first = symbol,
                .scattered = scattered,
            });
        }
    }

    fn open(table: *Table, body: *const Body) ?u32 {
        const scratch = table.context.scratch;

        assert(body.next == offset_none);
        assert(body.node < table.tree.count());
        assert(body.segments > 0);

        if (table.exhausted) return null;

        const offset = scratch.create(Body, body.*) orelse return table.exhaust();

        _ = table.bodies.insert(scratch, body.node, .{ .body = offset }) orelse
            return table.exhaust();

        if (table.bodies_of(body.owner)) |bodies| {
            table.body_at(bodies.last).next = offset;
            bodies.last = offset;
        } else {
            _ = table.owners.insert(scratch, body.owner.mixed(), .{
                .first = offset,
                .last = offset,
                .owner = body.owner,
            }) orelse return table.exhaust();
        }

        return offset;
    }

    fn body_around(table: *const Table, node: u32) u32 {
        assert(node < table.tree.count());
        assert(!table.exhausted);

        const around = table.body_of(scope_node(table.tree, node, .block)) orelse return none;

        return table.context.scratch.offset_of(around);
    }

    fn exhaust(table: *Table) ?u32 {
        assert(!table.exhausted);
        assert(table.context.scratch.used <= table.context.scratch.bytes.len);

        table.exhausted = true;

        return null;
    }
};

const infer_steps_kept_min: u32 = 8;

const scope_kinds = [_]Kind{
    .abstract_method_signature,
    .arrow_function,
    .call_signature,
    .catch_clause,
    .construct_signature,
    .constructor_type,
    .for_in_statement,
    .for_statement,
    .function_declaration,
    .function_expression,
    .function_signature,
    .function_type,
    .generator_function,
    .generator_function_declaration,
    .index_signature,
    .method_definition,
    .method_signature,
    .statement_block,
    .switch_body,
};

comptime {
    for (scope_kinds) |kind| assert(kind.is_boundary());
}

pub fn binding_owner(context: *const Context, tree: *const Tree, name: u32) ?u32 {
    assert(name < tree.count());
    assert(context.tokens.len == context.raw.len);

    var inner = name;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return null;
        const first = tree.child_first_of(parent).? == inner;

        switch (tree.kind_at(parent)) {
            .array_pattern, .object_pattern, .rest_pattern => {},
            .arrow_function => {
                if (!first) return null;

                return if (tree.sibling_next_of(inner) == null) null else parent;
            },
            .assignment_pattern, .object_assignment_pattern => if (!first) return null,
            .catch_clause, .index_signature => {
                if (tree.kind_at(inner) == .computed_property_name) return null;

                return if (first) parent else null;
            },
            .for_in_statement => {
                if (!first) return null;

                return if (nodes.for_in_declaration_kind(context, tree, parent) == null)
                    null
                else
                    parent;
            },
            .optional_parameter, .required_parameter => {
                if (nodes.parameter_pattern_node(tree, parent) != inner) return null;

                const list = tree.parent_of(parent) orelse return null;

                return if (tree.kind_at(list) == .formal_parameters) parent else null;
            },
            .pair_pattern => if (first) return null,
            .variable_declarator => return if (first) parent else null,
            else => return null,
        }

        inner = parent;
    }

    unreachable;
}

pub fn is_function(tree: *const Tree, node: u32) bool {
    assert(node < tree.count());

    return switch (tree.kind_at(node)) {
        .abstract_method_signature,
        .arrow_function,
        .call_signature,
        .construct_signature,
        .constructor_type,
        .function_declaration,
        .function_expression,
        .function_signature,
        .function_type,
        .generator_function,
        .generator_function_declaration,
        .method_definition,
        .method_signature,
        => true,
        .index_signature => !scan.has_child_kind(tree, node, .mapped_type_clause),
        else => false,
    };
}

pub fn locals_of(scope: u32) Container {
    assert(scope != offset_none);
    assert(scope < std.math.maxInt(i32));

    return .{ .kind = .locals, .owner = scope };
}

fn parameter_name(tree: *const Tree, parameter: u32) ?u32 {
    assert(parameter < tree.count());

    const pattern = nodes.parameter_pattern_node(tree, parameter) orelse return null;

    return if (tree.kind_at(pattern) == .rest_pattern) tree.child_first_of(pattern) else pattern;
}

fn path_first(tree: *const Tree, root: u32) u32 {
    assert(root < tree.count());

    var path = root;

    for (0..tree.count()) |_| {
        if (!is_path(tree.kind_at(path))) return path;

        path = tree.child_first_of(path) orelse return path;
    }

    unreachable;
}

pub fn is_path(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .member_expression, .nested_identifier => true,
        else => false,
    };
}

pub fn scope_node(tree: *const Tree, node: u32, place: Place) u32 {
    assert(node < tree.count());
    assert(tree.count() > 0);

    var inner = tree.rise_of(node).top;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return inner;

        switch (tree.kind_at(parent)) {
            .catch_clause, .for_in_statement, .for_statement, .switch_body => {
                if (place == .block) return parent;
            },
            .statement_block => {
                const owner = tree.parent_of(parent).?;

                switch (tree.kind_at(owner)) {
                    .ambient_declaration, .internal_module, .module => return parent,
                    .class_static_block => return owner,
                    else => {
                        if (is_function(tree, owner)) return owner;
                        if (place == .block) return parent;
                    },
                }
            },
            else => if (is_function(tree, parent)) return parent,
        }

        inner = tree.rise_of(parent).top;
    }

    unreachable;
}

pub fn statement_is_exported(tree: *const Tree, statement: u32) bool {
    assert(statement < tree.count());

    var inner = statement;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(inner) orelse return false;

        switch (tree.kind_at(parent)) {
            .ambient_declaration, .expression_statement => inner = parent,
            .export_statement => return true,
            else => return false,
        }
    }

    unreachable;
}

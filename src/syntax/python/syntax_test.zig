const std = @import("std");
const assert = std.debug.assert;
const AnnotationScratch = @import("semantic.zig").AnnotationScratch;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const BindingKind = @import("bind.zig").BindingKind;
const CheckError = @import("check.zig").CheckError;
const EventsType = @import("../tree.zig").EventsType;
const Index = @import("../../text.zig").line_index.LineIndex;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Random = @import("../../testing/random.zig");
const Semantic = @import("semantic.zig").Semantic;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const View = @import("ast.zig").View;
const bind = @import("bind.zig").bind;
const checker = @import("check.zig");
const raw_of = @import("../raw.zig").raw_of;
const corpus = @import("../../testing/corpus.zig");
const environment = @import("../../testing/environment.zig");
const floor = @import("../../testing/floor.zig");
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const lex = @import("lex.zig").lex;
const lex_for = @import("lex.zig").lex_for;
const nestings = @import("../testing/nesting.zig");
const oracle = @import("../../testing/oracle.zig");
const oracle_names = @import("../testing/names.zig");
const python = @import("../../testing/python.zig");
const stripe = @import("../../testing/stripe.zig");
const tally = @import("../../testing/tally.zig");
const trivia = @import("../trivia.zig");
const Events = EventsType(Kind);
const Golden = python.Golden;
const Node = Tree.Node;
const Row = oracle.Row;
const Scope = @import("bind.zig").Scope;
const ScopeRow = python.Scope;
const Tables = @import("bind.zig").Tables;
const Tree = TreeType(Kind);

const Machine = struct {
    arena: std.heap.ArenaAllocator,
    events: Events,
    expected: std.ArrayList(Row),
    held: std.ArrayList(Row),
    lines: Index,
    parser: Parser,
    raw: ArrayType(Kind),
    stack: ArrayType(u32),
    tables: Tables,
    tokens: Tokens,
    tree: Tree,

    fn create(gpa: std.mem.Allocator) !*Machine {
        const machine = try gpa.create(Machine);
        errdefer gpa.destroy(machine);

        try machine.events.init(gpa, event_count_max);
        errdefer machine.events.deinit(gpa);

        machine.lines = try .init(gpa, line_count_max);
        errdefer machine.lines.deinit(gpa);

        machine.raw = try .init(gpa, raw_count_max);
        errdefer machine.raw.deinit(gpa);

        machine.stack = try .init(gpa, node_count_max);
        errdefer machine.stack.deinit(gpa);

        try machine.tables.init(gpa, &.{
            .binding_count_max = binding_count_max,
            .reference_count_max = reference_count_max,
            .scope_count_max = scope_count_max,
            .segment_count_max = segment_count_max,
        });

        errdefer machine.tables.deinit(gpa);

        machine.tokens = try .init(gpa, token_count_max);
        errdefer machine.tokens.deinit(gpa);

        machine.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });
        machine.arena = .init(gpa);
        machine.expected = .empty;
        machine.held = .empty;

        assert(machine.raw.capacity() == machine.tokens.items.capacity());
        assert(machine.tree.count() == 0);

        return machine;
    }

    fn destroy(machine: *Machine, gpa: std.mem.Allocator) void {
        assert(machine.raw.capacity() == raw_count_max);
        assert(machine.tokens.items.capacity() == token_count_max);

        machine.held.deinit(gpa);
        machine.expected.deinit(gpa);
        machine.arena.deinit();
        machine.tree.deinit(gpa);
        machine.tokens.deinit(gpa);
        machine.tables.deinit(gpa);
        machine.stack.deinit(gpa);
        machine.raw.deinit(gpa);
        machine.lines.deinit(gpa);
        machine.events.deinit(gpa);
        gpa.destroy(machine);
    }

    fn complete(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex(source, &machine.tokens) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(!machine.tokens.items.full() or machine.tokens.count() > 0);

        return true;
    }

    fn run(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        return machine.run_for(source, .py314);
    }

    fn run_for(machine: *Machine, source: []const u8, version: PythonVersion) bool {
        assert(source.len <= std.math.maxInt(u32));

        machine.tokens.clear();

        lex_for(source, &machine.tokens, version) catch |err| switch (err) {
            error.Truncated => assert(machine.tokens.items.full()),
        };

        raw_of(Kind, machine.tokens.slice(), &machine.raw) catch |err| switch (err) {
            error.Truncated => return false,
        };

        assert(machine.raw.count() == machine.tokens.count());

        return true;
    }

    fn invalid(machine: *const Machine) ?u32 {
        const raw = machine.raw.const_slice();

        assert(raw.len == machine.tokens.count());

        const position = std.mem.findScalar(Kind, raw, .error_token) orelse return null;

        assert(raw[position] == .error_token);

        return @intCast(position);
    }

    fn parse(machine: *Machine, source: []const u8) !Structure {
        assert(source.len <= std.math.maxInt(u32));

        return machine.parse_for(source, .py314);
    }

    fn parse_for(machine: *Machine, source: []const u8, version: PythonVersion) !Structure {
        assert(source.len <= std.math.maxInt(u32));

        try require(machine.run_for(source, version), "the source overran its tokens", .{});

        assert(machine.raw.count() == machine.tokens.count());
        assert(machine.events.count() <= event_count_max);

        return machine.parser.build_for(
            source,
            machine.tokens.slice(),
            machine.raw.const_slice(),
            &machine.events,
            &machine.tree,
            version,
        );
    }

    fn view_of(machine: *const Machine, node: u32) View {
        const tokens = machine.tokens.slice();
        const raw = machine.raw.const_slice();

        assert(node < machine.tree.count());
        assert(tokens.len == raw.len);

        return View.init(&machine.tree, tokens, raw, node);
    }

    fn walk(machine: *Machine, gpa: std.mem.Allocator, length: u32) !void {
        assert(length < none);

        const node_count = machine.tree.count();

        machine.held.clearRetainingCapacity();
        machine.stack.clear();

        if (node_count == 0) return;

        machine.stack.push(0);

        for (0..node_count) |_| {
            const node = machine.stack.pop() orelse break;
            const view = machine.view_of(node);

            try machine.walk_visit(gpa, view, length);

            var children = view.children();

            for (0..node_count) |_| {
                const child = children.next() orelse break;

                machine.stack.push(child.node);
            }
        }

        assert(machine.stack.empty());
        assert(machine.held.items.len <= node_count);

        Row.sort_slice(machine.held.items);
    }

    fn walk_visit(machine: *Machine, gpa: std.mem.Allocator, view: View, length: u32) !void {
        assert(view.node < view.tree.count());

        const name = oracle_name(oracle_names.name_of(Kind, view.kind()));
        const span = echo_span(view) orelse view.span();

        assert(name.len > 0);
        assert(span.end() <= length);

        if (std.mem.eql(u8, name, "Module")) {
            try machine.held.append(gpa, .{ .name = name, .offset = 0, .end = length });

            return;
        }

        if (names_contain(&skipped, name)) return;

        try machine.held.append(gpa, .{ .name = name, .offset = span.offset, .end = span.end() });
    }

    fn walk_matches(
        machine: *Machine,
        gpa: std.mem.Allocator,
        length: u32,
        rows: []const Row,
    ) !bool {
        assert(length < none);
        assert(rows.len <= std.math.maxInt(u32));

        try machine.walk(gpa, length);

        machine.expected.clearRetainingCapacity();

        try machine.expected.appendSlice(gpa, rows);
        Row.sort_slice(machine.expected.items);

        assert(machine.held.items.len <= machine.tree.count());
        assert(machine.expected.items.len == rows.len);

        return rows_equal(&.{
            .expected = machine.expected.items,
            .held = machine.held.items,
        });
    }

    fn census(machine: *const Machine) Census {
        var kinds: [statements.len]Kind = undefined;
        var found: Census = @splat(0);

        for (statements, &kinds) |name, *kind| {
            const held = oracle_names.kind_of(Kind, name);

            assert(held != null);

            kind.* = held.?;
        }

        for (machine.tree.slice()) |node| {
            const index = std.mem.findScalar(Kind, &kinds, node.kind) orelse continue;

            found[index] += 1;
        }

        assert(std.mem.findScalar(Kind, &kinds, .module) == null);

        return found;
    }

    fn bind_tables(machine: *Machine, source: []const u8) !bool {
        assert(source.len <= std.math.maxInt(u32));

        const built = if (machine.lines.build(source)) |_| true else |err| switch (err) {
            error.Truncated => false,
        };

        try require(built, "the source overran its line index", .{});

        assert(machine.lines.count() > 0);
        assert(machine.raw.count() == machine.tokens.count());

        bind(
            source,
            machine.tokens.slice(),
            machine.raw.const_slice(),
            &machine.tree,
            &machine.tables,
        ) catch |err| switch (err) {
            error.BindingsFull,
            error.ImportsFull,
            error.JobsFull,
            error.ReferencesFull,
            error.ScopesFull,
            error.SegmentsFull,
            => return false,
        };

        return true;
    }

    fn scopes(machine: *Machine, source: []const u8) ![]const ScopeRow {
        assert(source.len <= std.math.maxInt(u32));

        _ = machine.arena.reset(.retain_capacity);

        var symtable = try Symtable.init(machine.arena.allocator(), machine, source);

        try symtable.gather();
        try symtable.propagate();
        try symtable.globalise();

        const rows = try symtable.rows();

        assert(rows.len == machine.tables.scopes.count());
        if (rows.len > 1) assert(!ScopeRow.less_than({}, &rows[1], &rows[0]));

        return rows;
    }
};

const Symtable = struct {
    arena: std.mem.Allocator,
    bindings: []Key,
    machine: *const Machine,
    references: []Key,
    source: []const u8,
    symbols: []std.ArrayList(Symbol),

    fn init(arena: std.mem.Allocator, machine: *const Machine, source: []const u8) !Symtable {
        assert(source.len <= std.math.maxInt(u32));

        const tables = &machine.tables;

        const symtable: Symtable = .{
            .arena = arena,
            .bindings = try arena.alloc(Key, tables.bindings.count()),
            .machine = machine,
            .references = try arena.alloc(Key, tables.references.count()),
            .source = source,
            .symbols = try arena.alloc(std.ArrayList(Symbol), tables.scopes.count()),
        };

        for (tables.bindings.const_slice(), symtable.bindings, 0..) |binding, *key, position| {
            key.* = .{
                .name = binding.name.text(source),
                .position = @intCast(position),
                .scope = binding.scope,
            };
        }

        for (tables.references.const_slice(), symtable.references, 0..) |held, *key, position| {
            key.* = .{
                .name = held.name.text(source),
                .position = @intCast(position),
                .scope = held.scope,
            };
        }

        @memset(symtable.symbols, .empty);
        std.mem.sort(Key, symtable.bindings, {}, Key.less_than);
        std.mem.sort(Key, symtable.references, {}, Key.less_than);

        assert(symtable.bindings.len == tables.bindings.count());
        assert(symtable.references.len == tables.references.count());

        return symtable;
    }

    fn gather(symtable: *Symtable) !void {
        const arena = symtable.arena;

        assert(symtable.symbols.len == symtable.scope_count());

        for (symtable.symbols, 0..) |*list, position| {
            const index: u32 = @intCast(position);

            assert(list.items.len == 0);

            if (symtable.scope_at(index).kind == .comprehension) {
                try list.append(arena, .{ .name = ".0", .letters = "lp" });
            }

            try list.appendSlice(arena, symtable.compiler_state(index));

            const names = try symtable.symbol_names(index);

            if (symtable.class_cell(index)) |letters| {
                if (!names_contain(names, "__class__")) {
                    try list.append(arena, .{ .name = "__class__", .letters = letters });
                }
            }

            const owner = try symtable.mangling(index);

            for (names) |name| {
                try list.append(arena, .{
                    .name = try symtable.mangled(&.{ .name = name, .owner = owner }),
                    .letters = try symtable.letters_of(index, name),
                });
            }
        }
    }

    fn propagate(symtable: *Symtable) !void {
        const count = symtable.scope_count();

        assert(symtable.symbols.len == count);

        for (0..count) |_| {
            var added = false;

            for (0..count) |index| {
                const scope_added = try symtable.propagate_scope(@intCast(index));

                added = added or scope_added;
            }

            if (!added) return;
        }
    }

    fn propagate_scope(symtable: *Symtable, index: u32) !bool {
        assert(index < symtable.symbols.len);

        const parent = symtable.scope_at(index).parent;
        var added = false;

        assert(index < symtable.scope_count());
        assert(parent != index);

        for (symtable.symbols[index].items) |symbol| {
            if (std.mem.findScalar(u8, symbol.letters, 'f') == null) continue;
            if (synthetic(symbol.name)) continue;
            if (parent == none) continue;

            const owner = if (std.mem.eql(u8, symbol.name, "__class__"))
                symtable.class_owner(index)
            else
                symtable.owner_of(index, symbol.name);

            if (parent == owner) continue;
            if (symtable.scope_at(parent).kind == .module) continue;
            if (symbols_contain(symtable.symbols[parent].items, symbol.name)) continue;

            try symtable.symbols[parent].append(symtable.arena, .{
                .name = symbol.name,
                .letters = "f",
            });

            added = true;
        }

        return added;
    }

    fn globalise(symtable: *Symtable) !void {
        const bindings = symtable.machine.tables.bindings.const_slice();

        if (symtable.scope_count() == 0) {
            assert(bindings.len == 0);

            return;
        }

        const module = symtable.module_scope();

        assert(module < symtable.scope_count());

        for (bindings) |binding| {
            if (binding.kind != .global) continue;

            const name = binding.name.text(symtable.source);
            if (symbols_contain(symtable.symbols[module].items, name)) continue;

            try symtable.symbols[module].append(symtable.arena, .{ .name = name, .letters = "g" });
        }
    }

    fn module_scope(symtable: *const Symtable) u32 {
        const scopes = symtable.machine.tables.scopes.const_slice();

        assert(scopes.len > 0);
        assert(scopes.len == symtable.symbols.len);

        for (scopes, 0..) |scope, index| {
            if (scope.kind == .module) {
                assert(index < scopes.len);

                return @intCast(index);
            }
        }

        return 0;
    }

    fn rows(symtable: *Symtable) ![]const ScopeRow {
        const found = try symtable.arena.alloc(ScopeRow, symtable.scope_count());

        assert(found.len == symtable.symbols.len);

        for (found, symtable.symbols, 0..) |*row, list, position| {
            const index: u32 = @intCast(position);

            std.mem.sort(Symbol, list.items, {}, Symbol.less_than);

            row.* = .{
                .kind = symtable.scope_kind(index),
                .name = try symtable.scope_name(index),
                .line = symtable.scope_line(index),
                .symbols = try symtable.joined(list.items),
            };
        }

        ScopeRow.sort_slice(found);

        if (found.len > 0) assert(found[0].kind.len > 0);

        return found;
    }

    fn joined(symtable: *const Symtable, symbols: []const Symbol) ![]const u8 {
        var text: std.ArrayList(u8) = .empty;

        assert(symbols.len <= symtable.bindings.len + symtable.references.len + state_count_max);

        for (symbols, 0..) |symbol, position| {
            if (position > 0) try text.append(symtable.arena, ',');

            try text.print(symtable.arena, "{f}:{s}", .{
                std.unicode.fmtUtf8(symbol.name),
                symbol.letters,
            });
        }

        assert(text.items.len >= symbols.len);

        return text.items;
    }

    fn compiler_state(symtable: *const Symtable, index: u32) []const Symbol {
        assert(index < symtable.scope_count());

        const scope = symtable.scope_at(index);

        if (scope.kind == .class) {
            if (scope.parent == none) return &.{};
            if (symtable.scope_at(scope.parent).kind == .type) return &state_class_generic;
            return &.{};
        }

        if (scope.kind != .type) return &.{};

        const owner = symtable.machine.tree.at(scope.node).parent;

        assert(owner != none);

        return switch (symtable.raw_kind(owner)) {
            .async_function_def, .function_def => state: {
                if (scope.parent == none) break :state &state_function;
                if (symtable.scope_at(scope.parent).kind == .class) break :state &state_method;

                break :state &state_function;
            },
            .class_def => &state_class,
            else => &.{},
        };
    }

    fn symbol_names(symtable: *const Symtable, index: u32) ![]const []const u8 {
        assert(index < none);

        const no_name: ?[]const u8 = null;
        const bound = keys_of(symtable.bindings, index, no_name);
        const referenced = keys_of(symtable.references, index, no_name);
        const names = try symtable.arena.alloc([]const u8, bound.len + referenced.len);
        var unique: usize = 0;

        for (bound, names[0..bound.len]) |key, *name| name.* = key.name;
        for (referenced, names[bound.len..]) |key, *name| name.* = key.name;

        std.mem.sort([]const u8, names, {}, name_less_than);

        for (names) |name| {
            const repeated = unique > 0 and std.mem.eql(u8, names[unique - 1], name);
            if (repeated) continue;

            names[unique] = name;
            unique += 1;
        }

        assert(unique <= names.len);
        if (unique > 1) assert(name_less_than({}, names[0], names[1]));

        return names[0..unique];
    }

    fn letters_of(symtable: *const Symtable, index: u32, name: []const u8) ![]const u8 {
        assert(index < none);
        assert(name.len > 0);

        const held = symtable.marks_of(index, name);
        const module = symtable.scope_at(index).kind == .module;
        const local = held.bound and !held.declared_global and !held.declared_nonlocal;
        const enclosed = held.declared_nonlocal or symtable.owner_of(index, name) != none;
        const free = !local and !held.declared_global and enclosed;
        const global = module or held.declared_global or (!local and !free);

        const flags = [letters_all.len]bool{
            held.assigned,
            free,
            global,
            held.imported,
            local,
            held.parameter,
        };

        var buffer: [letters_all.len]u8 = undefined;
        var letter_count: usize = 0;

        for (flags, letters_all) |flag, letter| {
            if (!flag) continue;

            buffer[letter_count] = letter;
            letter_count += 1;
        }

        if (local) assert(!free);
        assert(letter_count <= letters_all.len);

        return symtable.arena.dupe(u8, buffer[0..letter_count]);
    }

    fn marks_of(symtable: *const Symtable, index: u32, name: []const u8) Marks {
        assert(index < none);
        assert(name.len > 0);

        const bindings = symtable.machine.tables.bindings.const_slice();
        const references = symtable.machine.tables.references.const_slice();
        var held: Marks = .empty;
        var isolated = false;
        var comprehension_only = false;
        var outside = false;

        for (keys_of(symtable.bindings, index, name)) |key| {
            const kind = bindings[key.position].kind;
            const assigning = kind.assigns() and kind != .comprehension_target;

            switch (kind) {
                .global => held.declared_global = true,
                .nonlocal => held.declared_nonlocal = true,
                .comprehension_target => comprehension_only = true,
                .parameter => held.parameter = true,
                .import => held.imported = true,
                .assignment,
                .class_def,
                .function_def,
                .pattern_capture,
                .type_parameter,
                .walrus_target,
                => {},
            }

            if (isolating(kind)) {
                held.bound = true;
                isolated = true;
            }

            if (assigning) held.assigned = true;
        }

        for (keys_of(symtable.references, index, name)) |key| {
            if (!references[key.position].comprehension) outside = true;
        }

        const inferred = comprehension_only and !isolated and !outside;

        if (inferred) {
            held.bound = true;
            held.assigned = true;
        }

        if (!held.bound) {
            if (symtable.walrus_above(index, name)) held.assigned = true;
        }

        if (isolated) assert(held.bound);

        return held;
    }

    fn walrus_above(symtable: *const Symtable, index: u32, name: []const u8) bool {
        assert(index < symtable.scope_count());

        const bindings = symtable.machine.tables.bindings.const_slice();
        var held = symtable.scope_at(index).parent;

        assert(name.len > 0);

        if (symtable.scope_at(index).kind != .comprehension) return false;

        for (0..symtable.scope_count()) |_| {
            if (held == none) return false;

            for (keys_of(symtable.bindings, held, name)) |key| {
                if (bindings[key.position].kind == .walrus_target) return true;
            }

            held = symtable.scope_at(held).parent;
        }

        return false;
    }

    fn declares(
        symtable: *const Symtable,
        scope: u32,
        name: []const u8,
        declared: BindingKind,
    ) bool {
        assert(name.len > 0);

        const bindings = symtable.machine.tables.bindings.const_slice();

        assert(scope < symtable.scope_count());
        assert(declared == .global or declared == .nonlocal);

        for (keys_of(symtable.bindings, scope, name)) |key| {
            if (bindings[key.position].kind == declared) return true;
        }

        return false;
    }

    fn binds(symtable: *const Symtable, scope: u32, name: []const u8) bool {
        const bindings = symtable.machine.tables.bindings.const_slice();

        assert(scope < symtable.scope_count());
        assert(name.len > 0);

        if (symtable.declares(scope, name, .nonlocal)) return false;

        for (keys_of(symtable.bindings, scope, name)) |key| {
            switch (bindings[key.position].kind) {
                .global, .nonlocal => {},
                else => return true,
            }
        }

        return false;
    }

    fn captures(symtable: *const Symtable, scopes: ScopePair, name: []const u8) bool {
        assert(scopes.reader < symtable.scope_count());
        assert(scopes.owner < symtable.scope_count());
        assert(name.len > 0);

        const bindings = symtable.machine.tables.bindings.const_slice();
        const tree = &symtable.machine.tree;
        const keys = keys_of(symtable.bindings, scopes.owner, name);
        var node = tree.at(symtable.scope_at(scopes.reader).node).parent;

        for (0..tree.count()) |_| {
            if (node == none) return false;

            switch (symtable.raw_kind(node)) {
                .dict_comp, .list_comp, .set_comp => {
                    const span = symtable.machine.view_of(node).span();

                    for (keys) |key| {
                        const binding = bindings[key.position];

                        const inside = span.offset <= binding.name.offset and
                            binding.name.end() <= span.end();

                        const bound = binding.kind == .comprehension_target and inside;
                        if (bound) return true;
                    }
                },
                else => {},
            }

            node = tree.at(node).parent;
        }

        return false;
    }

    fn owner_of(symtable: *const Symtable, scope: u32, name: []const u8) u32 {
        assert(scope < symtable.scope_count());

        var held = symtable.scope_at(scope).parent;

        assert(name.len > 0);

        for (0..symtable.scope_count()) |_| {
            if (held == none) return none;

            const kind = symtable.scope_at(held).kind;
            const enclosing = kind == .module or kind == .class;

            if (enclosing) {
                if (symtable.captures(.{ .owner = held, .reader = scope }, name)) return held;
                if (kind == .module) return none;
            } else {
                if (symtable.declares(held, name, .global)) return none;
                if (symtable.binds(held, name)) return held;
            }

            held = symtable.scope_at(held).parent;
        }

        return none;
    }

    fn class_owner(symtable: *const Symtable, index: u32) u32 {
        assert(index < symtable.scope_count());

        var held = symtable.scope_at(index).parent;

        assert(held != index);

        for (0..symtable.scope_count()) |_| {
            if (held == none) return none;

            const kind = symtable.scope_at(held).kind;
            if (kind == .class) return held;
            if (kind == .module) return none;

            held = symtable.scope_at(held).parent;
        }

        return none;
    }

    fn class_cell(symtable: *const Symtable, index: u32) ?[]const u8 {
        assert(index < symtable.scope_count());

        const scope = symtable.scope_at(index);

        assert(scope.parent != index);

        switch (scope.kind) {
            .class, .function, .lambda => {},
            else => return null,
        }

        const supers = keys_of(symtable.references, index, "super");
        const cells = keys_of(symtable.references, index, "__class__");
        if (supers.len + cells.len == 0) return null;
        if (scope.kind == .class) return "g";
        if (symtable.class_owner(index) != none) return "f";
        return "g";
    }

    fn mangling(symtable: *const Symtable, index: u32) ![]const u8 {
        assert(index < symtable.scope_count());

        var held = index;

        assert(symtable.symbols.len == symtable.scope_count());

        for (0..symtable.scope_count()) |_| {
            const scope = symtable.scope_at(held);

            if (scope.kind == .class) {
                const name = try symtable.scope_name(held);
                return std.mem.trimStart(u8, name, "_");
            }

            if (scope.parent == none) break;

            held = scope.parent;
        }

        return "";
    }

    fn mangled(symtable: *const Symtable, query: *const MangleQuery) ![]const u8 {
        assert(query.name.len > 0);
        assert(symtable.symbols.len == symtable.scope_count());
        assert(query.owner.len <= std.math.maxInt(u32));

        if (query.owner.len == 0) return query.name;
        if (!std.mem.startsWith(u8, query.name, "__")) return query.name;
        if (std.mem.endsWith(u8, query.name, "__")) return query.name;
        return std.mem.concat(symtable.arena, u8, &.{ "_", query.owner, query.name });
    }

    fn scope_name(symtable: *const Symtable, index: u32) ![]const u8 {
        assert(index < symtable.scope_count());

        const scope = symtable.scope_at(index);

        switch (scope.kind) {
            .module => return "top",
            .comprehension => return "genexpr",
            .lambda => return "lambda",
            .type, .type_alias, .type_variable => return symtable.owner_name(index),
            .class, .function => {},
        }

        const view = symtable.machine.view_of(scope.node);
        const position = view.token_first(.identifier);

        try require(position != null, "a definition names itself", .{});

        return symtable.lossy(view.token_at(position.?).text(symtable.source));
    }

    fn owner_name(symtable: *const Symtable, index: u32) ![]const u8 {
        assert(index < symtable.scope_count());

        var node = symtable.scope_at(index).node;

        if (symtable.raw_kind(node) == .type_params) node = symtable.machine.tree.at(node).parent;

        const view = symtable.machine.view_of(node);

        if (symtable.raw_kind(node) == .type_alias) {
            if (view.child_first_of(.name_node)) |named| {
                if (named.token_first(.identifier)) |position| {
                    return symtable.lossy(named.token_at(position).text(symtable.source));
                }
            }
        }

        const position = view.token_first(.identifier) orelse return "";

        assert(position < view.token_end());

        return symtable.lossy(view.token_at(position).text(symtable.source));
    }

    fn lossy(symtable: *const Symtable, bytes: []const u8) ![]const u8 {
        assert(bytes.len <= symtable.source.len);
        assert(symtable.symbols.len == symtable.scope_count());

        if (std.unicode.utf8ValidateSlice(bytes)) return bytes;
        return symtable.arena.print("{f}", .{std.unicode.fmtUtf8(bytes)});
    }

    fn raw_kind(symtable: *const Symtable, node: u32) Kind {
        const tree = &symtable.machine.tree;

        assert(node < tree.count());
        assert(tree.count() > 0);

        return tree.kind_at(node);
    }

    fn scope_kind(symtable: *const Symtable, index: u32) []const u8 {
        assert(index < symtable.scope_count());
        assert(symtable.symbols.len == symtable.scope_count());

        return switch (symtable.scope_at(index).kind) {
            .class => "class",
            .module => "module",
            .type => "type parameters",
            .type_alias => "type alias",
            .type_variable => "type variable",
            .comprehension, .function, .lambda => "function",
        };
    }

    fn scope_line(symtable: *const Symtable, index: u32) u32 {
        assert(index < symtable.scope_count());

        const scope = symtable.scope_at(index);

        if (scope.kind == .module) return 0;

        const offset = symtable.machine.view_of(scope.node).span().offset;

        assert(offset <= symtable.source.len);

        return symtable.machine.lines.line_of(offset) + 1;
    }

    fn scope_at(symtable: *const Symtable, index: u32) Scope {
        const scopes = &symtable.machine.tables.scopes;

        assert(index < scopes.count());
        assert(scopes.count() == symtable.symbols.len);

        return scopes.get(index);
    }

    fn scope_count(symtable: *const Symtable) u32 {
        const count = symtable.machine.tables.scopes.count();

        assert(count <= scope_count_max);
        assert(count == symtable.symbols.len);

        return count;
    }
};

const Census = [statements.len]u32;

const Check = enum {
    census,
    classify,
    invariants,
    scope,
    walk,
};

const CorpusShared = struct {
    carried: *const oracle.Residue,
    golden: ?[]const u8,
};

const CorpusTally = struct {
    abstained: u32,
    carried: u32,
    compared: u32,
    differing: u32,
};

const Construct = struct {
    name: []const u8,
    source: []const u8,
};

const Differing = struct {
    count: u32,
    shown_end: usize,
    shown_max: u32,
    text: std.ArrayList(u8),

    fn noted(differing: *Differing) void {
        differing.count += 1;

        if (differing.count <= differing.shown_max) differing.shown_end = differing.text.items.len;

        assert(differing.count > 0);
        assert(differing.shown_end <= differing.text.items.len);
    }
};

const Fixture = corpus.File;

const Key = struct {
    name: []const u8,
    position: u32,
    scope: u32,

    fn less_than(context: void, left: Key, right: Key) bool {
        _ = context;

        assert(left.scope != none);
        assert(right.scope != none);

        if (left.scope != right.scope) return left.scope < right.scope;
        return std.mem.lessThan(u8, left.name, right.name);
    }
};

const Marks = struct {
    assigned: bool,
    bound: bool,
    declared_global: bool,
    declared_nonlocal: bool,
    imported: bool,
    parameter: bool,

    const empty: Marks = .{
        .assigned = false,
        .bound = false,
        .declared_global = false,
        .declared_nonlocal = false,
        .imported = false,
        .parameter = false,
    };
};

const Outcome = enum {
    abstained,
    compared,
};

const Walked = enum {
    abstained,
    differs,
    matches,
};

const Probe = struct {
    name: ?[]const u8,
    scope: u32,

    fn order(probe: Probe, key: Key) std.math.Order {
        assert(probe.scope != none);
        assert(key.scope != none);

        if (probe.scope != key.scope) return std.math.order(probe.scope, key.scope);

        const name = probe.name orelse return .eq;
        return std.mem.order(u8, name, key.name);
    }
};

const Residues = struct {
    carried: *const oracle.Residue,
    corpus_held: bool,
    named: *std.ArrayList([]const u8),
    scoped: *const oracle.Residue,
};

const Symbol = struct {
    letters: []const u8,
    name: []const u8,

    fn less_than(context: void, left: Symbol, right: Symbol) bool {
        _ = context;

        assert(left.name.len > 0);
        assert(right.name.len > 0);

        const by_name = std.mem.order(u8, left.name, right.name);
        if (by_name != .eq) return by_name == .lt;
        return std.mem.lessThan(u8, left.letters, right.letters);
    }
};

const alphabet = "abc_09 \t\n\r()[]{}:,.=+-*/%<>!&|^~@;'\"\\#defclassifrtuwyn\x00\xff\xc3\xa9";
const binding_count_max: u32 = 1 << 16;
const continuation: u8 = '\\';
const element_count: u32 = 4_000;
const diagnostic_count_max: u32 = 0x0000_0400;
const event_count_max: u32 = 0x000C_0000;
const every_category = [_][]const u8{"not-python"};
const file_count_max: u32 = 1 << 20;
const fixture_root = "tests/fixtures/python";
const golden_root = "tests/fixtures/golden-python";
const letters_all = "afgilp";
const level_edge: u32 = frame_depth_max - 10;
const level_past: u32 = frame_depth_max + 1;
const line_count_max: u32 = 1 << 16;
const node_count_max: u32 = 0x0004_0000;
const none: u32 = std.math.maxInt(u32);
const not_python = [_][]const u8{"not-python"};
const raw_count_max: u32 = 0x0004_0000;
const reference_count_max: u32 = 1 << 18;
const report_extra_max: u32 = 12;
const report_missing_max: u32 = 24;
const residue_name = "residue-python.json";
const scope_category = [_][]const u8{"not-python"};
const scope_count_max: u32 = 1 << 12;
const scope_extra_max: u32 = 6;
const scope_missing_max: u32 = 12;
const scope_shown_max: u32 = 2;
const scopes_only = [_][]const u8{"pep-695-type-parameter-scopes"};
const segment_count_max: u32 = 1 << 14;
const soup_bytes_max: u32 = 512;
const soup_round_count: u32 = 512;
const source_bytes_max: u32 = 1 << 24;
const state_count_max: u32 = 3;
const suite = "syntax_python";
const token_count_max: u32 = 0x0004_0000;
const walk_shown_max: u32 = 3;

const state_class = [_]Symbol{
    .{ .name = ".generic_base", .letters = "al" },
    .{ .name = ".type_params", .letters = "al" },
};

const state_class_generic = [_]Symbol{
    .{ .name = ".type_params", .letters = "f" },
    .{ .name = "__type_params__", .letters = "al" },
};

const state_function = [_]Symbol{
    .{ .name = ".defaults", .letters = "lp" },
};

const state_method = [_]Symbol{
    .{ .name = ".defaults", .letters = "lp" },
    .{ .name = "__classdict__", .letters = "f" },
};

const statements = [_][]const u8{
    "AnnAssign",
    "Assert",
    "Assign",
    "AsyncFor",
    "AsyncFunctionDef",
    "AsyncWith",
    "AugAssign",
    "Break",
    "ClassDef",
    "Continue",
    "Delete",
    "Expr",
    "For",
    "FunctionDef",
    "Global",
    "If",
    "Import",
    "ImportFrom",
    "Match",
    "Nonlocal",
    "Pass",
    "Raise",
    "Return",
    "Try",
    "TryStar",
    "TypeAlias",
    "While",
    "With",
};

const renamed = [_][2][]const u8{
    .{ "Alias", "alias" },
    .{ "Arg", "arg" },
    .{ "Keyword", "keyword" },
};

const skipped = [_][]const u8{
    "Arguments",
    "Block",
    "Comprehension",
    "Decorator",
    "ElseClause",
    "ErrorNode",
    "FinallyClause",
    "MatchCase",
    "Parenthesized",
    "TypeParams",
    "WithItem",
};

const synthetic_names = [_][]const u8{
    ".defaults",
    ".generic_base",
    ".type_params",
    "__classdict__",
    "__type_params__",
};

comptime {
    assert(alphabet.len == 58);
    assert(alphabet.len < soup_bytes_max);
    assert(state_class_generic.len <= state_count_max);
    assert(state_method.len <= state_count_max);
}

fn corpus_fixtures(gpa: std.mem.Allocator) !corpus.Files {
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    const found = try corpus.collect(gpa, root, source_bytes_max, corpus_selected);

    assert(root.len > 0);
    assert(found.slice().len <= file_count_max);

    return found;
}

fn corpus_selected(basename: []const u8) bool {
    assert(basename.len > 0);

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), ".py");
}

fn fixtures(gpa: std.mem.Allocator) !corpus.Files {
    const found = try corpus.collect(gpa, fixture_root, source_bytes_max, corpus_selected);

    assert(found.slice().len <= file_count_max);
    if (found.slice().len > 1) assert(Fixture.less_than({}, found.slice()[0], found.slice()[1]));

    return found;
}

fn soup(random: *Random, buffer: *[soup_bytes_max]u8) []const u8 {
    const length = random.below(soup_bytes_max) + 1;

    assert(length > 0);
    assert(length <= buffer.len);

    for (buffer[0..length]) |*byte| byte.* = alphabet[random.below(alphabet.len)];

    return buffer[0..length];
}

fn gaps_are_blank(case: *const SourceCase, tokens: []const Token) !void {
    assert(case.source.len <= std.math.maxInt(u32));
    assert(tokens.len < std.math.maxInt(u32));

    const length: u32 = @intCast(case.source.len);
    var gaps = trivia.gaps(Token, length, tokens);
    var end_previous: u32 = 0;
    var gap_count: u32 = 0;

    assert(case.name.len > 0);

    while (gaps.next()) |gap| : (gap_count += 1) {
        assert(gap_count <= tokens.len);

        try require(
            trivia.gap_is_blank_continued(case.source, gap.span, continuation),
            "{s} carries a non-blank gap at {d} of {d} bytes",
            .{ case.name, gap.span.offset, gap.span.length },
        );

        try require(
            gap.span.offset >= end_previous,
            "{s} runs its gaps backwards",
            .{case.name},
        );
        try require(gap.token == gap_count, "{s} numbers its gaps out of order", .{case.name});

        end_previous = gap.span.end();
    }

    try require(
        gap_count == tokens.len + 1,
        "{s} owes one gap per token plus a trailing one",
        .{case.name},
    );

    try require(end_previous == length, "{s} leaves bytes past its last gap", .{case.name});
}

fn invariants_hold(machine: *const Machine, name: []const u8) !void {
    const nodes = machine.tree.slice();
    const node_count = machine.tree.count();
    const token_count = machine.tokens.count();

    assert(nodes.len == node_count);
    assert(name.len > 0);

    for (nodes, 0..) |node, position| {
        const index: u32 = @intCast(position);
        const parent_held = node.parent == none or node.parent < index;
        const child_held = node.child_first == none or node.child_first > index;
        const sibling_held = node.sibling_next == none or node.sibling_next < node_count;

        try require(node.token_start <= node.token_end, "{s}: node {d}", .{ name, index });

        try require(
            node.token_end <= token_count,
            "{s}: node {d} runs past the tokens",
            .{ name, index },
        );

        try require(parent_held, "{s}: node {d} names a parent out of preorder", .{ name, index });
        try require(child_held, "{s}: node {d} names a child out of preorder", .{ name, index });

        try require(
            sibling_held,
            "{s}: node {d} names a sibling out of bounds",
            .{ name, index },
        );

        try children_hold(nodes, index, name);
    }
}

fn children_hold(nodes: []const Node, index: u32, name: []const u8) !void {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(index < nodes.len);
    assert(name.len > 0);

    const node = nodes[index];
    const node_count: u32 = @intCast(nodes.len);
    var child = node.child_first;
    var end_previous = node.token_start;

    assert(index < node_count);
    assert(node.token_start <= node.token_end);

    for (0..node_count) |_| {
        if (child == none) break;

        try require(child < node_count, "{s}: node {d} names no node", .{ name, child });

        const held = nodes[child];

        try require(held.parent == index, "{s}: node {d} disowns its parent", .{ name, child });

        try require(
            held.token_start >= end_previous,
            "{s}: node {d} overlaps its sibling",
            .{ name, child },
        );

        try require(
            held.token_end <= node.token_end,
            "{s}: node {d} runs past its parent",
            .{ name, child },
        );

        end_previous = held.token_end;
        child = held.sibling_next;
    }

    try require(child == none, "{s}: node {d} loops over its children", .{ name, index });
}

fn CorpusWorkerType(comptime check: Check) type {
    return struct {
        gpa: std.mem.Allocator,
        machine: *Machine,
        shared: *const CorpusShared,

        const CorpusWorker = @This();
        pub const Item = Fixture;
        pub const Shared = CorpusShared;
        pub const Tally = CorpusTally;
        pub const weight = Fixture.weight;

        pub fn init(worker: *CorpusWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
            assert(shared.carried.fixtures.items.len <= file_count_max);
            assert((shared.golden == null) == (check == .classify or check == .invariants));

            worker.* = .{ .gpa = gpa, .machine = try Machine.create(gpa), .shared = shared };

            assert(worker.machine.tree.count() == 0);
        }

        pub fn deinit(worker: *CorpusWorker, gpa: std.mem.Allocator) void {
            assert(worker.gpa.vtable == gpa.vtable);
            assert(worker.shared.carried.fixtures.items.len <= file_count_max);

            worker.machine.destroy(gpa);
            worker.* = undefined;
        }

        pub fn visit(worker: *CorpusWorker, fixture: *const Fixture, counted: *Tally) !void {
            const gpa = worker.gpa;
            const machine = worker.machine;

            assert(fixture.name.len > 0);
            assert(counted.differing <= counted.compared);

            if (!machine.complete(fixture.source)) return;

            if (worker.shared.carried.contains(fixture.name)) {
                if (check == .classify) counted.carried += 1;

                return;
            }

            switch (check) {
                .census => {
                    const root = worker.shared.golden.?;

                    switch (try census_against_corpus(gpa, machine, root, fixture)) {
                        .abstained => counted.abstained += 1,
                        .compared => counted.compared += 1,
                    }
                },
                .classify => {
                    try require(machine.run(fixture.source), "{s} overran", .{fixture.name});

                    const invalid = machine.invalid();

                    try require(
                        invalid == null,
                        "{s} classifies token {?d} to an ErrorToken",
                        .{ fixture.name, invalid },
                    );

                    try gaps_are_blank(
                        &.{ .name = fixture.name, .source = fixture.source },
                        machine.tokens.slice(),
                    );
                    try tally.agree(&.{
                        .name = fixture.name,
                        .suite = suite,
                        .test_name = "classify",
                    });
                    counted.compared += 1;
                },
                .invariants => {
                    _ = try machine.parse(fixture.source);

                    try invariants_hold(machine, fixture.name);
                    try tally.agree(&.{
                        .name = fixture.name,
                        .suite = suite,
                        .test_name = "invariants",
                    });
                },
                .scope, .walk => {
                    const root = worker.shared.golden.?;
                    const no_differing: ?*Differing = null;
                    const walked = if (check == .scope)
                        try scope_against_corpus(gpa, machine, root, fixture, no_differing)
                    else
                        try walk_against_corpus(gpa, machine, root, fixture, no_differing);

                    try walked_counted(walked, check, fixture.name, counted);
                },
            }
        }
    };
}

fn corpus_checked(
    comptime check: Check,
    gpa: std.mem.Allocator,
    carried: *const oracle.Residue,
    golden: ?[]const u8,
    found: []const Fixture,
) !CorpusTally {
    if (golden) |held| assert(held.len <= std.math.maxInt(u32));

    const shared: CorpusShared = .{ .carried = carried, .golden = golden };
    var counted: CorpusTally = .{ .abstained = 0, .carried = 0, .compared = 0, .differing = 0 };

    assert(found.len > 0);
    assert(found.len <= file_count_max);

    try stripe.run(CorpusWorkerType(check), gpa, &shared, found, &counted);

    assert(counted.differing <= counted.compared);
    assert(counted.abstained + counted.carried + counted.compared <= found.len);

    return counted;
}

fn walked_counted(
    walked: Walked,
    comptime check: Check,
    name: []const u8,
    counted: *CorpusTally,
) !void {
    comptime assert(check == .scope or check == .walk);
    assert(name.len > 0);
    assert(counted.differing <= counted.compared);

    switch (walked) {
        .abstained => counted.abstained += 1,
        .differs => {
            counted.compared += 1;
            counted.differing += 1;
        },
        .matches => {
            const test_name = if (check == .scope) "scope" else "walk";

            try tally.agree(&.{ .name = name, .suite = suite, .test_name = test_name });
            counted.compared += 1;
        },
    }
}

fn differing_reported(
    comptime check: Check,
    gpa: std.mem.Allocator,
    carried: *const oracle.Residue,
    root: []const u8,
    found: []const Fixture,
    counted: *const CorpusTally,
) !void {
    comptime assert(check == .scope or check == .walk);

    assert(root.len > 0);
    assert(counted.differing <= counted.compared);
    assert(found.len <= std.math.maxInt(u32));

    if (counted.differing == 0) return;

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var differing: Differing = .{
        .count = 0,
        .shown_end = 0,
        .shown_max = if (check == .walk) walk_shown_max else scope_shown_max,
        .text = .empty,
    };

    defer differing.text.deinit(gpa);

    for (found) |*fixture| {
        if (!machine.complete(fixture.source)) continue;
        if (carried.contains(fixture.name)) continue;

        if (check == .walk) {
            _ = try walk_against_corpus(gpa, machine, root, fixture, &differing);
        } else {
            _ = try scope_against_corpus(gpa, machine, root, fixture, &differing);
        }
    }

    assert(differing.count == counted.differing);

    try differing_fail(&differing, counted.compared, check);
}

fn walk_diverges(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
) !bool {
    var golden: Golden = undefined;
    if (!try python.golden(gpa, &.{ .name = fixture.name, .root = root }, &golden)) return true;
    defer golden.deinit(gpa);

    assert(root.len > 0);
    assert(fixture.name.len > 0);

    if (!machine.run(fixture.source)) return true;
    if (machine.invalid() != null) return true;

    _ = try machine.parse(fixture.source);

    const length: u32 = @intCast(fixture.source.len);
    const matches = try machine.walk_matches(gpa, length, golden.ast.items);

    return !matches;
}

fn scopes_diverge(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
) !bool {
    var golden: Golden = undefined;
    if (!try python.golden(gpa, &.{ .name = fixture.name, .root = root }, &golden)) return true;
    defer golden.deinit(gpa);

    assert(root.len > 0);
    assert(fixture.name.len > 0);

    _ = try machine.parse(fixture.source);

    if (!try machine.bind_tables(fixture.source)) return true;

    const held = try machine.scopes(fixture.source);
    return !scopes_equal(&.{ .expected = golden.scopes.items, .held = held });
}

fn residue_diverges(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
    residue: *const Residues,
) !void {
    const where = if (residue.corpus_held) "corpus " else "";

    assert(root.len > 0);
    assert(fixture.name.len > 0);

    if (residue.carried.contains(fixture.name)) {
        try residue.named.append(gpa, fixture.name);

        try require(
            try walk_diverges(gpa, machine, root, fixture),
            "{s} matches its {s}golden and needs no residue row",
            .{ fixture.name, where },
        );
    }

    if (residue.scoped.contains(fixture.name)) {
        try residue.named.append(gpa, fixture.name);

        try require(
            try scopes_diverge(gpa, machine, root, fixture),
            "{s} binds the scopes its {s}golden records and needs no residue row",
            .{ fixture.name, where },
        );
    }
}

fn census_against_corpus(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
) !Outcome {
    assert(root.len <= std.math.maxInt(u32));

    var golden: Golden = undefined;
    if (!try python.golden(
        gpa,
        &.{
            .name = fixture.name,
            .root = root,
        },
        &golden,
    )) return .abstained;

    defer golden.deinit(gpa);

    assert(root.len > 0);

    assert(fixture.name.len > 0);

    _ = try machine.parse(fixture.source);

    try census_matches(machine, golden.ast.items, fixture.name);
    try tally.agree(&.{ .name = fixture.name, .suite = suite, .test_name = "census" });

    return .compared;
}

fn walk_against_corpus(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
    differing: ?*Differing,
) !Walked {
    if (differing) |held| assert(held.text.items.len <= held.text.capacity);
    assert(root.len <= std.math.maxInt(u32));

    var golden: Golden = undefined;
    if (!try python.golden(
        gpa,
        &.{
            .name = fixture.name,
            .root = root,
        },
        &golden,
    )) return .abstained;

    defer golden.deinit(gpa);

    assert(root.len > 0);

    assert(fixture.name.len > 0);

    _ = try machine.parse(fixture.source);

    const length: u32 = @intCast(fixture.source.len);
    if (try machine.walk_matches(gpa, length, golden.ast.items)) return .matches;

    if (differing) |shown| {
        try report(gpa, &shown.text, fixture.name, &.{
            .expected = machine.expected.items,
            .held = machine.held.items,
        });
        shown.noted();
    }

    return .differs;
}

fn scope_against_corpus(
    gpa: std.mem.Allocator,
    machine: *Machine,
    root: []const u8,
    fixture: *const Fixture,
    differing: ?*Differing,
) !Walked {
    if (differing) |held| assert(held.text.items.len <= held.text.capacity);
    assert(root.len <= std.math.maxInt(u32));

    var golden: Golden = undefined;
    if (!try python.golden(
        gpa,
        &.{
            .name = fixture.name,
            .root = root,
        },
        &golden,
    )) return .abstained;

    defer golden.deinit(gpa);

    assert(root.len > 0);

    assert(fixture.name.len > 0);

    _ = try machine.parse(fixture.source);

    try require(try machine.bind_tables(fixture.source), "{s} overran", .{fixture.name});

    const held = try machine.scopes(fixture.source);
    const wanted = golden.scopes.items;
    if (scopes_equal(&.{ .expected = wanted, .held = held })) return .matches;

    if (differing) |shown| {
        try scope_report(gpa, &shown.text, fixture.name, &.{
            .expected = wanted,
            .held = held,
        });
        shown.noted();
    }

    return .differs;
}

fn census_matches(machine: *const Machine, rows: []const Row, name: []const u8) !void {
    assert(rows.len <= std.math.maxInt(u32));

    const held = machine.census();
    const expected = census_of(rows);

    assert(name.len > 0);
    assert(held.len == expected.len);

    try require(
        std.meta.eql(held, expected),
        "{s} counts its statements differently: {any} against {any}",
        .{ name, held, expected },
    );
}

fn differing_fail(
    differing: *const Differing,
    compared: u32,
    comptime check: Check,
) !void {
    comptime assert(check == .scope or check == .walk);
    assert(differing.count <= compared);
    assert(differing.shown_end <= differing.text.items.len);

    if (differing.count == 0) return;

    const variable = if (check == .walk) "SCYLLA_REPORT" else "SCYLLA_SCOPE_REPORT";
    const verb = if (check == .walk) "differ" else "bind differently";
    var path_bytes: [environment.value_bytes_max]u8 = undefined;

    if (environment.get(variable, &path_bytes)) |path| {
        try std.Io.Dir.cwd().writeFile(std.testing.io, .{
            .sub_path = path,
            .data = differing.text.items,
        });
    }

    std.debug.print("{d} of {d} corpus files " ++ verb ++ "\n{s}", .{
        differing.count,
        compared,
        differing.text.items[0..differing.shown_end],
    });

    return error.TestUnexpectedResult;
}

fn golden_held(
    gpa: std.mem.Allocator,
    path: *const GoldenPath,
    golden: *Golden,
) !void {
    assert(path.root.len > 0);
    assert(path.name.len > 0);

    const found = try python.golden(gpa, &.{ .name = path.name, .root = path.root }, golden);

    try require(found, "{s} has no golden", .{path.name});
}

fn census_of(rows: []const Row) Census {
    assert(rows.len <= std.math.maxInt(u32));

    var found: Census = @splat(0);
    var counted: u32 = 0;

    for (rows) |row| {
        const index = statement_index(row.name) orelse continue;

        found[index] += 1;
        counted += 1;
    }

    assert(counted <= rows.len);
    assert(std.mem.findScalar(u32, &found, counted + 1) == null);

    return found;
}

fn statement_index(name: []const u8) ?usize {
    assert(statements.len > 0);
    assert(statements[0].len > 0);
    assert(name.len > 0);

    for (statements, 0..) |statement, index| {
        if (std.mem.eql(u8, statement, name)) return index;
    }

    return null;
}

fn oracle_name(name: []const u8) []const u8 {
    assert(name.len > 0);
    assert(renamed.len > 0);

    for (renamed) |entry| {
        if (std.mem.eql(u8, entry[0], name)) return entry[1];
    }

    return name;
}

fn synthetic(name: []const u8) bool {
    assert(name.len > 0);
    assert(synthetic_names.len > 0);

    return names_contain(&synthetic_names, name);
}

fn keys_of(keys: []const Key, scope: u32, name: ?[]const u8) []const Key {
    assert(keys.len <= std.math.maxInt(u32));
    assert(scope <= scope_count_max);
    if (name) |held| assert(held.len <= std.math.maxInt(u32));

    const probe: Probe = .{ .name = name, .scope = scope };
    const range = std.sort.equalRange(Key, keys, probe, Probe.order);

    assert(range[0] <= range[1]);
    assert(range[1] <= keys.len);

    return keys[range[0]..range[1]];
}

fn isolating(kind: BindingKind) bool {
    if (kind == .comprehension_target) return false;

    const result = switch (kind) {
        .assignment,
        .class_def,
        .function_def,
        .import,
        .parameter,
        .pattern_capture,
        .type_parameter,
        .walrus_target,
        => true,
        .comprehension_target, .global, .nonlocal => false,
    };

    if (kind == .global) assert(!result);
    if (kind == .parameter) assert(result);

    return result;
}

fn name_less_than(context: void, left: []const u8, right: []const u8) bool {
    _ = context;

    assert(left.len > 0);
    assert(right.len > 0);

    return std.mem.lessThan(u8, left, right);
}

fn symbols_contain(symbols: []const Symbol, name: []const u8) bool {
    assert(name.len > 0);
    assert(symbols.len <= binding_count_max + reference_count_max + state_count_max);

    for (symbols) |symbol| {
        if (std.mem.eql(u8, symbol.name, name)) return true;
    }

    return false;
}

fn rows_equal(pair: *const RowPair) bool {
    assert(pair.held.len <= node_count_max);
    assert(pair.expected.len <= node_count_max);

    if (pair.held.len != pair.expected.len) return false;

    for (pair.held, pair.expected) |left, right| {
        if (Row.order(.{ .left = &left, .right = &right }) != .eq) return false;
    }

    return true;
}

fn rows_contain(rows: []const Row, held: Row) bool {
    assert(held.name.len > 0);
    assert(rows.len <= node_count_max);

    return Row.contains(rows, &held);
}

fn rows_named(rows: []const Row, name: []const u8) u32 {
    var found: u32 = 0;

    assert(name.len > 0);
    assert(rows.len <= node_count_max);

    for (rows) |row| {
        if (std.mem.eql(u8, row.name, name)) found += 1;
    }

    assert(found <= rows.len);

    return found;
}

fn scopes_equal(pair: *const ScopeRowPair) bool {
    assert(pair.held.len <= scope_count_max);
    assert(pair.expected.len <= scope_count_max);

    if (pair.held.len != pair.expected.len) return false;

    for (pair.held, pair.expected) |left, right| {
        if (ScopeRow.order(.{ .left = &left, .right = &right }) != .eq) return false;
    }

    return true;
}

fn scopes_contain(rows: []const ScopeRow, held: ScopeRow) bool {
    assert(held.kind.len > 0);
    assert(rows.len <= scope_count_max);

    for (rows) |row| {
        if (ScopeRow.order(.{ .left = &row, .right = &held }) == .eq) return true;
    }

    return false;
}

fn report(
    gpa: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    name: []const u8,
    pair: *const RowPair,
) !void {
    var shown: u32 = 0;

    assert(name.len > 0);
    assert(!rows_equal(pair));

    try lines.print(gpa, "{s}: the walks differ\n", .{name});

    for (pair.held) |row| {
        if (!rows_contain(pair.expected, row)) {
            try lines.print(gpa, "  extra   {s} {d} {d}\n", .{ row.name, row.offset, row.end });
            shown += 1;
        }

        if (shown > report_extra_max) return;
    }

    for (pair.expected) |row| {
        if (!rows_contain(pair.held, row)) {
            try lines.print(gpa, "  missing {s} {d} {d}\n", .{ row.name, row.offset, row.end });
            shown += 1;
        }

        if (shown > report_missing_max) return;
    }
}

fn scope_report(
    gpa: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    name: []const u8,
    pair: *const ScopeRowPair,
) !void {
    var shown: u32 = 0;

    assert(name.len > 0);
    assert(!scopes_equal(pair));

    try lines.print(gpa, "{s}: the scopes differ\n", .{name});

    for (pair.held) |row| {
        if (!scopes_contain(pair.expected, row)) {
            try scope_report_row(gpa, lines, "extra  ", row);
            shown += 1;
        }

        if (shown > scope_extra_max) return;
    }

    for (pair.expected) |row| {
        if (!scopes_contain(pair.held, row)) {
            try scope_report_row(gpa, lines, "missing", row);
            shown += 1;
        }

        if (shown > scope_missing_max) return;
    }
}

fn scope_report_row(
    gpa: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    label: []const u8,
    row: ScopeRow,
) !void {
    assert(row.kind.len > 0);

    const lines_before = lines.items.len;

    assert(label.len == "missing".len);

    try lines.print(gpa, "  {s} {s} {s} {d} {s}\n", .{
        label,
        row.kind,
        row.name,
        row.line,
        row.symbols,
    });

    assert(lines.items.len > lines_before);
}

fn names_contain(names: []const []const u8, name: []const u8) bool {
    assert(name.len > 0);
    assert(names.len <= file_count_max);

    for (names) |held| {
        if (std.mem.eql(u8, held, name)) return true;
    }

    return false;
}

fn acceptance_expect(gpa: std.mem.Allocator, cases: *const Acceptance) !void {
    assert(cases.accepted.len + cases.rejected.len > 0);

    try acceptance_expect_for(gpa, .py314, cases);
}

fn acceptance_expect_for(
    gpa: std.mem.Allocator,
    version: PythonVersion,
    cases: *const Acceptance,
) !void {
    assert(cases.accepted.len + cases.rejected.len > 0);

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (cases.accepted) |source| {
        const built = try machine.parse_for(source, version);

        try std.testing.expectEqual(Structure.complete, built);

        machine.tree.verify(Token, machine.tokens.slice(), source);

        const errors = machine.tree.diagnostic_slice();

        try require(errors.len == 0, "\"{s}\" reported an error", .{source});
    }

    for (cases.rejected) |source| {
        const built = try machine.parse_for(source, version);

        try std.testing.expectEqual(Structure.complete, built);

        machine.tree.verify(Token, machine.tokens.slice(), source);

        const errors = machine.tree.diagnostic_slice();

        try require(errors.len > 0, "\"{s}\" parsed without an error", .{source});
    }
}

fn check_error_count_for(gpa: std.mem.Allocator, source: []const u8, version: PythonVersion) !u32 {
    assert(source.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const built = try machine.parse_for(source, version);

    try std.testing.expectEqual(Structure.complete, built);
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);

    machine.tree.verify(Token, machine.tokens.slice(), source);

    const scratch = try gpa.create(AnnotationScratch);
    defer gpa.destroy(scratch);

    try scratch.init(gpa, &.{
        .node_count_max = 1 << 8,
        .token_count_max = 1 << 8,
        .tree_node_count_max = node_count_max,
    });

    defer scratch.deinit(gpa);

    var semantic: Semantic = undefined;

    try semantic.init(gpa, &check_semantic_limits);
    defer semantic.deinit(gpa);

    const model = semantic.build(
        &.{
            .builtins = &.{},
            .raw = machine.raw.const_slice(),
            .source = source,
            .tokens = machine.tokens.slice(),
            .tree = &machine.tree,
            .version = version,
        },
        scratch,
    );

    try std.testing.expectEqual(Structure.complete, model);

    return errors_counted(gpa, machine, &.{
        .semantic = &semantic,
        .source = source,
        .version = version,
    });
}

const Counted = struct {
    semantic: *const Semantic,
    source: []const u8,
    version: PythonVersion,
};

fn errors_counted(gpa: std.mem.Allocator, machine: *const Machine, held: *const Counted) !u32 {
    assert(held.source.len > 0);
    assert(machine.tree.count() > 0);

    var errors: ArrayType(CheckError) = try .init(gpa, 64);
    defer errors.deinit(gpa);

    var names: ArrayType(Span) = try .init(gpa, 64);
    defer names.deinit(gpa);

    const completion = checker.check(
        &.{
            .raw = machine.raw.const_slice(),
            .semantic = held.semantic,
            .source = held.source,
            .tokens = machine.tokens.slice(),
            .tree = &machine.tree,
            .version = held.version,
        },
        &errors,
        &names,
    );

    try std.testing.expectEqual(.complete, completion);

    return errors.count();
}

fn diagnostics_absent(machine: *const Machine, name: []const u8) !void {
    const errors = machine.tree.diagnostic_slice();

    assert(name.len > 0);
    assert(errors.len <= diagnostic_count_max);

    const shown = errors[0..@min(errors.len, report_extra_max)];

    try require(errors.len == 0, "{s} reports {any}", .{ name, shown });
}

fn require(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

fn echo_span(view: View) ?Span {
    if (view.kind() != .constant) return null;

    const field = view.parent() orelse return null;
    if (field.kind() != .formatted_value) return null;
    if (view.token_end() == view.token_start()) return null;
    if (view.token_kind(view.token_end() - 1) != .equal) return null;

    const brace = view.token_at(field.token_start());
    var position = view.token_end();

    assert(view.token_kind(field.token_start()) == .brace_open);

    for (0..view.tokens.len) |_| {
        if (position >= view.tokens.len) return null;
        if (view.token_kind(position) != .comment) break;

        position += 1;
    }

    const start = brace.offset + brace.length;
    const terminator = view.token_at(position);

    assert(start <= terminator.offset);

    return .{ .offset = start, .length = terminator.offset - start };
}

fn walk_require(condition: bool, rows: []const Row, comptime message: []const u8) !void {
    comptime assert(message.len > 0);
    assert(rows.len <= node_count_max);

    if (condition) return;

    std.debug.print(message ++ "\n", .{});

    for (rows) |row| {
        std.debug.print("  {s} {d} {d}\n", .{ row.name, row.offset, row.end });
    }

    return error.TestUnexpectedResult;
}

test "classify is total over the fixtures" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (found.slice()) |*fixture| {
        try require(machine.run(fixture.source), "{s} overran", .{fixture.name});

        const errors = std.mem.countScalar(Kind, machine.raw.const_slice(), .error_token);

        try require(errors == 0, "{s} classifies to an ErrorToken", .{fixture.name});
        try std.testing.expectEqual(machine.raw.count(), machine.tokens.count());
    }
}

test "the gaps over the fixtures hold only blank bytes" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (found.slice()) |*fixture| {
        _ = machine.run(fixture.source);

        try gaps_are_blank(
            &.{ .name = fixture.name, .source = fixture.source },
            machine.tokens.slice(),
        );
    }
}

test "classify is total on byte soup" {
    const gpa = std.testing.allocator;
    var random: Random = .init(0x2545_F491_4F6C_DD1D);
    var buffer: [soup_bytes_max]u8 = undefined;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (0..soup_round_count) |round| {
        const source = soup(&random, &buffer);

        try require(machine.run(source), "round {d} overran", .{round});
        try std.testing.expectEqual(machine.raw.count(), machine.tokens.count());
        try gaps_are_blank(
            &.{ .name = "byte soup", .source = source },
            machine.tokens.slice(),
        );
    }
}

test "the parser holds its invariants on byte soup" {
    const gpa = std.testing.allocator;
    var random: Random = .init(0x9E37_79B9_7F4A_7C15);
    var buffer: [soup_bytes_max]u8 = undefined;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (0..soup_round_count) |round| {
        const source = soup(&random, &buffer);

        _ = try machine.parse(source);

        try invariants_hold(machine, "byte soup");

        const first = try gpa.dupe(Node, machine.tree.slice());
        defer gpa.free(first);

        _ = try machine.parse(source);
        errdefer std.debug.print("round {d} parses differently the second time\n", .{round});

        try std.testing.expectEqualSlices(Node, first, machine.tree.slice());
    }
}

test "classify runs the corpus without an unclaimed byte" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try python.residue_of(gpa, residue_name, &not_python);
    defer carried.deinit(gpa);

    const no_golden: ?[]const u8 = null;
    const counted = try corpus_checked(.classify, gpa, &carried, no_golden, found.slice());

    try require(
        counted.carried == carried.fixtures.items.len,
        "tests/residue-python.json names a file the corpus does not carry",
        .{},
    );

    try require(
        counted.compared >= floor.corpus_classify_python,
        "the corpus lost its Python files: {d} classified, floor {d}",
        .{ counted.compared, floor.corpus_classify_python },
    );
}

test "the statement census matches the goldens" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var compared: u32 = 0;

    for (found.slice()) |*fixture| {
        var golden: Golden = undefined;

        try golden_held(gpa, &.{ .name = fixture.name, .root = golden_root }, &golden);
        defer golden.deinit(gpa);

        const outcome = try machine.parse(fixture.source);

        try require(outcome == .complete, "{s}", .{fixture.name});
        try census_matches(machine, golden.ast.items, fixture.name);

        compared += 1;
    }

    try require(compared == found.slice().len, "a fixture went uncompared", .{});
}

test "the statement census matches the corpus goldens" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try python.residue_of(gpa, residue_name, &not_python);
    defer carried.deinit(gpa);

    const counted = try corpus_checked(.census, gpa, &carried, held, found.slice());

    try require(
        counted.compared >= floor.corpus_census_python,
        "the corpus lost its Python files: {d} counted, {d} abstained, floor {d}",
        .{ counted.compared, counted.abstained, floor.corpus_census_python },
    );
}

test "the tree holds its invariants over the corpus" {
    const gpa = std.testing.allocator;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try python.residue_of(gpa, residue_name, &not_python);
    defer carried.deinit(gpa);

    const no_golden: ?[]const u8 = null;

    _ = try corpus_checked(.invariants, gpa, &carried, no_golden, found.slice());
}

test "an operator without the operands it owes is an error" {
    const gpa = std.testing.allocator;
    const sources = [_][]const u8{ "/", "*", "<", "==", "1 +", "x /", "/ x", "x ==" };

    const whole = [_][]const u8{
        "x = 1 + 2\n",
        "y = -1\n",
        "z = not a\n",
        "w = a if b else c\n",
        "v = a < b < c\n",
        "u = 3 .real\n",
        "t = 3.5.real\n",
        "s = 0x1 .real\n",
        "r = 3j.real\n",
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (sources) |source| {
        _ = try machine.parse(source);

        const errors = machine.tree.diagnostic_slice();

        try require(errors.len > 0, "\"{s}\" parsed without an error", .{source});
    }

    for (whole) |source| {
        _ = try machine.parse(source);

        const errors = machine.tree.diagnostic_slice();

        try require(errors.len == 0, "\"{s}\" reported an error", .{source});
    }
}

test "a type parameter carries a default" {
    const gpa = std.testing.allocator;
    const source = "def read[Held = int]() -> Held:\n    return Held()\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);
    try machine.walk(gpa, length);

    const variable: Row = .{ .name = "TypeVar", .offset = 9, .end = 19 };
    const default: Row = .{ .name = "Name", .offset = 16, .end = 19 };
    const walk = machine.held.items;

    try walk_require(rows_contain(walk, variable), walk, "the type variable spans its default");
    try walk_require(rows_contain(walk, default), walk, "the default is its own name");
}

test "a starred type parameter takes an unpacked default" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const sources = [_][]const u8{
        "type Alias[*Shape = *tuple[int]] = int\n",
        "def read[*Shape = *tuple[int]](): pass\n",
        "class Holder[*Shape = *tuple[int]]: pass\n",
    };

    const variables = [_]Row{
        .{ .name = "TypeVarTuple", .offset = 11, .end = 31 },
        .{ .name = "TypeVarTuple", .offset = 9, .end = 29 },
        .{ .name = "TypeVarTuple", .offset = 13, .end = 33 },
    };

    const unpackings = [_]Row{
        .{ .name = "Starred", .offset = 20, .end = 31 },
        .{ .name = "Starred", .offset = 18, .end = 29 },
        .{ .name = "Starred", .offset = 22, .end = 33 },
    };

    for (sources, variables, unpackings) |source, variable, unpacking| {
        const length: u32 = @intCast(source.len);
        const parsed = try machine.parse(source);

        try std.testing.expectEqual(Structure.complete, parsed);

        const errors = machine.tree.diagnostic_slice();

        try require(errors.len == 0, "\"{s}\" reported an error", .{source});
        try machine.walk(gpa, length);

        const walk = machine.held.items;
        const spanned = rows_contain(walk, variable);
        const unpacked = rows_contain(walk, unpacking);

        try walk_require(spanned, walk, "the tuple variable spans its default");
        try walk_require(unpacked, walk, "the default is an unpacking");
    }
}

test "an except clause reads an unparenthesized tuple" {
    const gpa = std.testing.allocator;
    const source = "try:\n    pass\nexcept ValueError, TypeError:\n    pass\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);
    try machine.walk(gpa, length);

    const tuple: Row = .{ .name = "Tuple", .offset = 21, .end = 42 };
    const walk = machine.held.items;

    try walk_require(rows_contain(walk, tuple), walk, "the handler types are one tuple");
}

test "a lone unpacking in a subscript is a tuple" {
    const gpa = std.testing.allocator;
    const source = "held = Select[*tuple[Any, ...]]\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);
    try machine.walk(gpa, length);

    const tuple: Row = .{ .name = "Tuple", .offset = 14, .end = 30 };
    const starred: Row = .{ .name = "Starred", .offset = 14, .end = 30 };
    const walk = machine.held.items;

    try walk_require(rows_contain(walk, tuple), walk, "the lone unpacking is a tuple");
    try walk_require(rows_contain(walk, starred), walk, "the tuple holds the unpacking");
}

test "a bare tuple in a format string field ends before its debug sign, conversion and spec" {
    const gpa = std.testing.allocator;

    const source = "a = f\"{x, y!r}\"\nb = f\"{x,:>3}\"\nc = f\"{x, y:>3}\"\nd = f\"{x,=}\"\n" ++
        "e = f\"{x, y = !s:>3}\"\n";

    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);
    try machine.walk(gpa, length);

    const wanted = [_]Row{
        .{ .name = "Tuple", .offset = 7, .end = 11 },
        .{ .name = "Tuple", .offset = 23, .end = 25 },
        .{ .name = "JoinedStr", .offset = 25, .end = 28 },
        .{ .name = "Tuple", .offset = 38, .end = 42 },
        .{ .name = "JoinedStr", .offset = 42, .end = 45 },
        .{ .name = "Constant", .offset = 55, .end = 58 },
        .{ .name = "Tuple", .offset = 55, .end = 57 },
        .{ .name = "Constant", .offset = 68, .end = 75 },
        .{ .name = "Tuple", .offset = 68, .end = 72 },
        .{ .name = "JoinedStr", .offset = 77, .end = 80 },
    };

    const walk = machine.held.items;

    for (wanted) |row| {
        try walk_require(rows_contain(walk, row), walk, "the field holds the span cpython gives");
    }

    try walk_require(rows_named(walk, "Tuple") == 5, walk, "each field holds one tuple");
}

test "a literal before a debug field in the next part reaches the field brace" {
    const gpa = std.testing.allocator;
    const source = "held = f\"a, \" f\"{b=}c\"\nplain = f\"a\" f\"{b}\"\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);
    try machine.walk(gpa, length);

    const reaching: Row = .{ .name = "Constant", .offset = 9, .end = 16 };
    const echoed: Row = .{ .name = "Constant", .offset = 17, .end = 19 };
    const kept: Row = .{ .name = "Constant", .offset = 33, .end = 34 };
    const walk = machine.held.items;

    try walk_require(rows_contain(walk, reaching), walk, "the literal reaches the brace");
    try walk_require(rows_contain(walk, echoed), walk, "the debug text is its own constant");
    try walk_require(rows_contain(walk, kept), walk, "a plain field leaves the literal alone");
}

test "the debug text spans the bytes between the field brace and its terminator" {
    const gpa = std.testing.allocator;

    const source = "a = f\"{x = !r}\"\nb = f\"{ y = }\"\n" ++
        "c = f\"\"\"{z = # c\n:>3}\"\"\"\nd = f\"{w=}\"\n";

    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);
    try machine.walk(gpa, length);

    const converted: Row = .{ .name = "Constant", .offset = 7, .end = 11 };
    const padded: Row = .{ .name = "Constant", .offset = 23, .end = 28 };
    const commented: Row = .{ .name = "Constant", .offset = 40, .end = 48 };
    const bare: Row = .{ .name = "Constant", .offset = 63, .end = 65 };
    const walk = machine.held.items;

    try walk_require(rows_contain(walk, converted), walk, "the debug text reaches the conversion");
    try walk_require(rows_contain(walk, padded), walk, "the debug text keeps its padding");
    try walk_require(rows_contain(walk, commented), walk, "the debug text passes a comment");
    try walk_require(rows_contain(walk, bare), walk, "a bare debug text ends at the brace");
}

test "a global declaration hides an enclosing binding from nested scopes" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "def outer():\n    global held\n    held = 1\n\n    def inner():\n" ++
            "        return held\n\n    return inner\n",
        "def outer():\n    global Held\n\n    class Held:\n        pass\n\n" ++
            "    class Child(Held):\n        def read(self):\n            return Held\n\n" ++
            "    return Child\n",
    };

    const wanted = [_]ScopeRow{
        .{ .kind = "function", .name = "inner", .line = 5, .symbols = "held:g" },
        .{ .kind = "class", .name = "Child", .line = 7, .symbols = "read:al" },
        .{ .kind = "function", .name = "read", .line = 8, .symbols = "Held:g,self:lp" },
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var found: u32 = 0;

    for (sources) |source| {
        _ = try machine.parse(source);

        try require(try machine.bind_tables(source), "the source overran", .{});

        const held = try machine.scopes(source);

        for (wanted) |row| {
            for (held) |scope| {
                if (!std.mem.eql(u8, scope.name, row.name)) continue;
                if (scope.line != row.line) continue;

                try std.testing.expectEqualStrings(row.kind, scope.kind);
                try std.testing.expectEqualStrings(row.symbols, scope.symbols);

                found += 1;
            }
        }
    }

    try std.testing.expectEqual(@as(u32, wanted.len), found);
}

test "a lambda inside an inlined comprehension closes over the names the comprehension binds" {
    const gpa = std.testing.allocator;

    const Case = struct {
        rows: []const ScopeRow,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .rows = &.{
                .{ .kind = "function", .name = "lambda", .line = 1, .symbols = "dtyp:f,f:g,q:lp" },
            },
            .source = "x = [[lambda q: f(q, d=dtyp), {}] for dtyp in A]\n",
        },
        .{
            .rows = &.{
                .{ .kind = "class", .name = "C", .line = 1, .symbols = "K:g,k:al,y:al" },
                .{ .kind = "function", .name = "lambda", .line = 2, .symbols = "k:f" },
            },
            .source = "class C:\n    y = [lambda: k for k in K]\n",
        },
        .{
            .rows = &.{
                .{ .kind = "function", .name = "genexpr", .line = 1, .symbols = ".0:lp,_:al,m:f" },
                .{ .kind = "function", .name = "lambda", .line = 1, .symbols = "m:f" },
            },
            .source = "z = [(lambda: m for _ in R) for m in M]\n",
        },
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (cases) |case| {
        _ = try machine.parse(case.source);

        try require(try machine.bind_tables(case.source), "the source overran", .{});

        const held = try machine.scopes(case.source);
        var found: u32 = 0;

        for (case.rows) |row| {
            for (held) |scope| {
                if (!std.mem.eql(u8, scope.name, row.name)) continue;
                if (scope.line != row.line) continue;

                try std.testing.expectEqualStrings(row.kind, scope.kind);
                try std.testing.expectEqualStrings(row.symbols, scope.symbols);

                found += 1;
            }
        }

        try std.testing.expectEqual(@as(u32, @intCast(case.rows.len)), found);
    }
}

test "a lambda reads the enclosing scope for a name the inlined comprehension does not bind" {
    const gpa = std.testing.allocator;

    const Case = struct {
        rows: []const ScopeRow,
        source: []const u8,
    };

    const cases = [_]Case{
        .{
            .rows = &.{
                .{
                    .kind = "function",
                    .name = "g",
                    .line = 1,
                    .symbols = "c:al,cols:g,formatters:al,self:lp",
                },
                .{ .kind = "function", .name = "lambda", .line = 2, .symbols = "c:lp,x:lp" },
            },
            .source = "def g(self):\n" ++
                "    formatters = {c: (lambda x, c=c: f\"{c}: {x}\") for c in cols}\n" ++
                "    return formatters\n",
        },
        .{
            .rows = &.{
                .{ .kind = "function", .name = "lambda", .line = 1, .symbols = "t:g" },
                .{ .kind = "function", .name = "lambda", .line = 2, .symbols = "n:g" },
            },
            .source = "u = [lambda: t for _ in T]\nr = lambda: n\ns = [n for n in N]\n",
        },
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (cases) |case| {
        _ = try machine.parse(case.source);

        try require(try machine.bind_tables(case.source), "the source overran", .{});

        const held = try machine.scopes(case.source);
        var found: u32 = 0;

        for (case.rows) |row| {
            for (held) |scope| {
                if (!std.mem.eql(u8, scope.name, row.name)) continue;
                if (scope.line != row.line) continue;

                try std.testing.expectEqualStrings(row.kind, scope.kind);
                try std.testing.expectEqualStrings(row.symbols, scope.symbols);

                found += 1;
            }
        }

        try std.testing.expectEqual(@as(u32, @intCast(case.rows.len)), found);
    }
}

test "a literal pattern takes a complex number and a signed real part" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "match x:\n    case 1 + 2j:\n        pass\n",
        "match x:\n    case -1 - 2j:\n        pass\n",
        "match x:\n    case -1j:\n        pass\n",
        "match x:\n    case +1:\n        pass\n",
        "match x:\n    case +1 + 2j:\n        pass\n",
        "match x:\n    case [1 + 2j, -3 - 4j]:\n        pass\n",
        "match x:\n    case {-1: y, +1: w, 1 + 2j: z}:\n        pass\n",
    };

    const rejected = [_][]const u8{
        "match x:\n    case +y:\n        pass\n",
        "match x:\n    case -+1:\n        pass\n",
        "match x:\n    case 1 + +2j:\n        pass\n",
        "match x:\n    case 1 + 2:\n        pass\n",
        "match x:\n    case 1j + 2j:\n        pass\n",
        "match x:\n    case 1 + -2j:\n        pass\n",
        "match x:\n    case -\"a\":\n        pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a delete takes a trailing comma and an import only the targets its form allows" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "del a, b,\n",
        "del a,; x = 1\n",
        "from a import (b, c,)\n",
        "from a import *\n",
        "from a import b, \\\n    c\n",
        "import a.b.c as d, e\n",
    };

    const rejected = [_][]const u8{
        "import a,\n",
        "import *\n",
        "from a import b,\n",
        "from a import *, b\n",
        "from a import b, *\n",
        "from a import (*)\n",
        "from a import b.c\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a dictionary entry takes one key and a lambda may be that key" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "x = {lambda: a: b}\n",
        "x = {lambda d=1: d: e, f: g}\n",
        "x = {a: lambda d=1: d}\n",
        "x = {**a, b: c}\n",
        "x = {*a, b}\n",
        "x = y[lambda: a : b]\n",
        "x = 0x_1F + 0b_1 + 0o_7 + 0_0\n",
    };

    const rejected = [_][]const u8{
        "x = {a: b: c}\n",
        "x = {a: lambda: b: c}\n",
        "x = {a, b: c}\n",
        "x = {a: b, c}\n",
        "x = {a: b, **c, d}\n",
        "x = (lambda: a: b)\n",
        "x = 01\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a target, a condition and an argument list take only what the grammar allows" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "(a) += 1\n",
        "a.b[0].c += 1\n",
        "self.x: int = 1\n",
        "if (a, b):\n    pass\n",
        "@a.b(c)\ndef f():\n    pass\n",
        "f(a, *b, c=1, **d)\n",
        "f(x for x in y if z)\n",
        "del a[*b], c\n",
    };

    const rejected = [_][]const u8{
        "a, b += 1\n",
        "[a] += 1\n",
        "f() += 1\n",
        "(a, b): int\n",
        "if a, b:\n    pass\n",
        "while a, b:\n    pass\n",
        "@a, b\ndef f():\n    pass\n",
        "type X = a, b\n",
        "f(**a, *b)\n",
        "f(a for a in b, c)\n",
        "f(c, a for a in b)\n",
        "del *a, b\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a mapping pattern key holds the whole complex number" {
    const gpa = std.testing.allocator;
    const source = "match x:\n    case {-1 + 2j: y}:\n        pass\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);
    try machine.walk(gpa, length);

    const number: Row = .{ .name = "BinOp", .offset = 19, .end = 26 };
    const walk = machine.held.items;

    try walk_require(rows_contain(walk, number), walk, "the key is one binary operation");
}

test "a bare yield stands only where the grammar takes one" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "def g():\n    x = yield\n",
        "def g():\n    x = f\"{yield!r}\"\n",
        "def g():\n    x = f\"{yield:>10}\"\n",
        "def g():\n    with (yield):\n        pass\n",
        "def g():\n    f((yield))\n",
        "def g():\n    x = yield a, *b\n",
    };

    const rejected = [_][]const u8{
        "def g():\n    f(yield)\n",
        "def g():\n    x = 1 + yield\n",
        "def g():\n    return yield\n",
        "def g():\n    x = yield from\n",
        "def g():\n    yield from a, b\n",
        "def g():\n    x = (yield a for b in c)\n",
        "def g():\n    yield a := 1\n",
        "def g():\n    x = {yield: 1}\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a starred expression takes a bitwise operand where the grammar takes one" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "def g():\n    yield from (a, *b)\n",
        "def g():\n    yield *a, b\n",
        "x = *a + b, c\n",
        "x = *a.b, *c()\n",
        "x = *await a, b\n",
    };

    const rejected = [_][]const u8{
        "def g():\n    yield from *a\n",
        "def g():\n    x = yield from *a\n",
        "x = *a < b, c\n",
        "x = *not a, b\n",
        "x = *lambda: 1, b\n",
        "x = *a or b, c\n",
        "x = *a if b else c, d\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a named expression binds one name where the grammar takes one" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "if a := 1:\n    pass\n",
        "while a := b():\n    pass\n",
        "@a := b\ndef f():\n    pass\n",
        "x = (a := 1)\n",
        "f(a := 1)\n",
        "x = [a := 1, b := 2]\n",
        "x = a[b := 1]\n",
        "match a := b:\n    case 1:\n        pass\n",
        "class C(a := 1):\n    pass\n",
        "x = f\"{a := 1}\"\n",
        "x = (a := lambda: 1)\n",
        "x = [a := 1 for b in c]\n",
    };

    const rejected = [_][]const u8{
        "a := 1\n",
        "x = a := 1\n",
        "assert a := 1\n",
        "x = (a.b := 1)\n",
        "x = ((a) := 1)\n",
        "f(a=b := 1)\n",
        "x = {a: b := 1}\n",
        "x = {a := 1: 2}\n",
        "x = a[1:b := 2]\n",
        "x = a[b := 1:2]\n",
        "x = [a for a in b if c := 1]\n",
        "x = lambda: a := 1\n",
        "x = (a := b := 1)\n",
        "def f(a=b := 1):\n    pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "an unpacking leads an element only where the grammar takes one" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "x = *a, b\n",
        "x = *a\n",
        "f(*a or b)\n",
        "x = a[*b]\n",
        "x = [*a, *b]\n",
        "x = {**a, b: c}\n",
        "for *a, b in c:\n    pass\n",
        "x = [i for *a, b in c]\n",
        "x = [i for a, *b in c]\n",
        "with a as *b:\n    pass\n",
        "def f(*a: *b):\n    pass\n",
        "with (*a, b):\n    pass\n",
        "x = f\"{*a}\"\n",
        "f(a=1, *b, c=2)\n",
        "x = [*a for a in b]\n",
        "x = {*a for a in b}\n",
        "x = {**a for a in b}\n",
        "x = (*a for a in b)\n",
        "f(*a for a in b)\n",
    };

    const rejected = [_][]const u8{
        "x = a + *b\n",
        "x = (*a)\n",
        "x = [**a for a in b]\n",
        "x = {*a: 1 for a in b}\n",
        "f(**a for a in b)\n",
        "x = a[*b:c]\n",
        "x = lambda: *a\n",
        "f(a=*b)\n",
        "x = {*a: 1}\n",
        "with *a:\n    pass\n",
        "if *a:\n    pass\n",
        "match *a:\n    case 1:\n        pass\n",
        "x = **a\n",
        "x = [*a or b]\n",
        "x = [*not a]\n",
        "def f(a: *b):\n    pass\n",
        "f(**a, b)\n",
        "f(a=1, b)\n",
        "class C(**a, b):\n    pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a prefix operator takes only the operands its level allows" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "x = -await a\n",
        "x = not -a\n",
        "x = not not a\n",
        "x = a and not b\n",
        "x = a ** -b\n",
        "x = a if b else lambda: c\n",
        "f(*not a)\n",
        "x = [a for a in not b]\n",
    };

    const rejected = [_][]const u8{
        "x = await -a\n",
        "x = await await a\n",
        "x = -not a\n",
        "x = a + not b\n",
        "x = a < not b\n",
        "x = not lambda: a\n",
        "x = a and lambda: b\n",
        "x = a if lambda: b else c\n",
        "x = [a for a in lambda: b]\n",
        "x = [a for a in b, c]\n",
        "x = [a for a in b if c, d]\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a parameter list keeps the order the grammar sets" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "def f(a, b=1, /, c=2, *d, e, f=3, **g):\n    pass\n",
        "def f(*, a):\n    pass\n",
        "def f(**a,):\n    pass\n",
        "x = lambda a, /, b=1, *, c: 0\n",
        "x = lambda *a, **b: 0\n",
    };

    const rejected = [_][]const u8{
        "def f(a=1, b):\n    pass\n",
        "def f(*):\n    pass\n",
        "def f(*, **a):\n    pass\n",
        "def f(**a, b):\n    pass\n",
        "def f(/):\n    pass\n",
        "def f(*a, /):\n    pass\n",
        "def f(*a=1):\n    pass\n",
        "x = lambda a=1, b: 0\n",
        "x = lambda *: 0\n",
        "x = lambda *,: 0\n",
        "x = lambda **a, b: 0\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a pattern takes only the forms the grammar allows" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "match x:\n    case f\"x\":\n        pass\n",
        "match x:\n    case \"a\" f\"b\" | \"c\":\n        pass\n",
        "match x:\n    case {f\"x\": 1}:\n        pass\n",
        "match x:\n    case C(a, b=1):\n        pass\n",
        "match x:\n    case C(a=1 | 2):\n        pass\n",
        "match x:\n    case *a, b:\n        pass\n",
        "match x:\n    case (*a,):\n        pass\n",
        "match x:\n    case {a.b: 1, **r}:\n        pass\n",
        "match x:\n    case (a as b) | c:\n        pass\n",
        "match x:\n    case _ as a:\n        pass\n",
    };

    const rejected = [_][]const u8{
        "match x:\n    case a as b as c:\n        pass\n",
        "match x:\n    case a as _:\n        pass\n",
        "match x:\n    case a as b | c:\n        pass\n",
        "match x:\n    case *a:\n        pass\n",
        "match x:\n    case (*a):\n        pass\n",
        "match x:\n    case C(*a):\n        pass\n",
        "match x:\n    case C(a=1, b):\n        pass\n",
        "match x:\n    case {a: 1}:\n        pass\n",
        "match x:\n    case {**r, a.b: 1}:\n        pass\n",
        "match x:\n    case {**_}:\n        pass\n",
        "match x:\n    case [*a | b]:\n        pass\n",
        "match x:\n    case -f\"x\":\n        pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a try, an import and a format string keep the parts the grammar requires" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "try:\n    pass\nexcept* a:\n    pass\n",
        "try:\n    pass\nfinally:\n    pass\n",
        "x = f\"a}}b\"\n",
    };

    const rejected = [_][]const u8{
        "from a import\n",
        "import\n",
        "try:\n    pass\nelse:\n    pass\n",
        "try:\n    pass\n",
        "try:\n    pass\nexcept* a:\n    pass\nexcept b:\n    pass\n",
        "try:\n    pass\nexcept*:\n    pass\n",
        "x = f\"a}b\"\n",
        "x = f\"{a}}\"\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a compound statement takes an indented block" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "if x: pass\n",
        "if x:\n    pass\n",
        "with a:\n    # c\n    pass\n",
        "def g():\n    for x in (\n    a\n):\n        pass\n",
    };

    const rejected = [_][]const u8{
        "if x:\npass\n",
        "def f():\nreturn 1\n",
        "class C:\n\nx = 1\n",
        "if x:\n",
        "while x:\n    pass\nelse:\npass\n",
        "def g():\n    for x in (\n    a\n):\n    pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a flat literal is not nesting" {
    const gpa = std.testing.allocator;
    var list: std.ArrayList(u8) = .empty;
    defer list.deinit(gpa);

    var dictionary: std.ArrayList(u8) = .empty;
    defer dictionary.deinit(gpa);

    var tuple: std.ArrayList(u8) = .empty;
    defer tuple.deinit(gpa);

    try list.appendSlice(gpa, "held = [");
    try dictionary.appendSlice(gpa, "held = {");
    try tuple.appendSlice(gpa, "held = (");

    for (0..element_count) |index| {
        try list.print(gpa, "{d}, ", .{index});
        try dictionary.print(gpa, "\"k{d}\": {d}, ", .{ index, index });
        try tuple.print(gpa, "{d}, ", .{index});
    }

    try list.appendSlice(gpa, "]\n");
    try dictionary.appendSlice(gpa, "}\n");
    try tuple.appendSlice(gpa, ")\n");

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const literals = [_]Construct{
        .{ .name = "a list", .source = list.items },
        .{ .name = "a dict", .source = dictionary.items },
        .{ .name = "a tuple", .source = tuple.items },
    };

    for (literals) |literal| {
        const outcome = try machine.parse(literal.source);
        const errors = machine.tree.diagnostic_slice();

        try require(
            outcome == .complete,
            "{s} of {d} elements does not parse whole",
            .{ literal.name, element_count },
        );

        try require(
            errors.len == 0,
            "{s} of {d} elements parses with {any}",
            .{ literal.name, element_count, errors },
        );
    }
}

test "every construct parses at the deepest nesting cpython takes" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, nestings.source_bytes_max);
    defer gpa.free(buffer);

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (&nestings.python) |*nesting| {
        var writer: std.Io.Writer = .fixed(buffer);

        try nesting.write(nesting.level_max, &writer);

        const outcome = try machine.parse(writer.buffered());
        const held = .{ nesting.name, nesting.level_max, outcome };

        try require(outcome == .complete, "{s} nested {d} levels deep reads {any}", held);
        try diagnostics_absent(machine, nesting.name);
    }
}

test "a construct nested past the parser bound is too deep and names no token" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, nestings.source_bytes_max);
    defer gpa.free(buffer);

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (&nestings.python) |*nesting| {
        if (nesting.format) continue;
        if (nesting.level_max <= 200) continue;

        var writer: std.Io.Writer = .fixed(buffer);

        try nesting.write(level_past, &writer);

        const outcome = try machine.parse(writer.buffered());
        const held = .{ nesting.name, level_past, outcome };

        try require(outcome == .too_deep, "{s} nested {d} levels deep reads {any}", held);
        try diagnostics_absent(machine, nesting.name);
    }
}

test "every construct at the parser bound is whole or too deep and names no token" {
    const gpa = std.testing.allocator;
    const buffer = try gpa.alloc(u8, nestings.source_bytes_max);
    defer gpa.free(buffer);

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (nestings.python_innermost) |held| {
        const nesting: nestings.Nesting = .{
            .close = "",
            .held = held,
            .name = held,
            .open = "lambda: ",
        };

        for (level_edge..level_past) |level| {
            var writer: std.Io.Writer = .fixed(buffer);

            try nesting.write(@intCast(level), &writer);

            const outcome = try machine.parse(writer.buffered());
            const bounded = outcome == .complete or outcome == .too_deep;
            const shown = .{ held, level, outcome };

            try require(bounded, "{s} nested {d} levels deep reads {any}", shown);

            for (machine.tree.diagnostic_slice()) |diagnostic| {
                const depth_only = diagnostic.kind == .depth_exceeded and
                    diagnostic.found == null and diagnostic.expected == null;

                try require(depth_only, "{s} reports {any}", .{ held, diagnostic });
            }
        }
    }
}

test "a flat run of operands, patterns, fields or defaults is not nesting" {
    const gpa = std.testing.allocator;

    const parsed_only = [_]nestings.Nesting{
        .{
            .head = "held = lambda ",
            .held = "",
            .name = "a run of lambda defaults",
            .open = "one=1, ",
            .tail = ": 1\n",
        },
        .{
            .head = "match held:\n    case {",
            .held = "",
            .name = "a mapping pattern",
            .open = "1: 2, ",
            .tail = "}:\n        pass\n",
        },
    };

    const buffer = try gpa.alloc(u8, nestings.source_bytes_max);
    defer gpa.free(buffer);

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (&(nestings.python_flat ++ parsed_only)) |*nesting| {
        var writer: std.Io.Writer = .fixed(buffer);

        try nesting.write(nestings.flat_count, &writer);

        const outcome = try machine.parse(writer.buffered());
        const held = .{ nesting.name, nestings.flat_count, outcome };

        try require(outcome == .complete, "{s} of {d} elements reads {any}", held);
        try diagnostics_absent(machine, nesting.name);
    }
}

test "a literal reads back as the kind its brackets name" {
    const gpa = std.testing.allocator;

    const held = [_]Construct{
        .{ .name = "Dict", .source = "held = {}\n" },
        .{ .name = "Dict", .source = "held = {1: 2}\n" },
        .{ .name = "Set", .source = "held = {1}\n" },
        .{ .name = "Set", .source = "held = {1, 2}\n" },
        .{ .name = "Set", .source = "held = {1,}\n" },
        .{ .name = "Tuple", .source = "held = (1,)\n" },
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (held) |literal| {
        _ = try machine.parse(literal.source);

        const length: u32 = @intCast(literal.source.len);

        try machine.walk(gpa, length);

        const walk = machine.held.items;

        try walk_require(rows_named(walk, literal.name) > 0, walk, "the literal reads as its kind");
    }
}

test "the normalized walk matches the goldens" {
    const gpa = std.testing.allocator;
    var carried = try python.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var lines: std.ArrayList(u8) = .empty;
    defer lines.deinit(gpa);

    var compared: u32 = 0;

    for (found.slice()) |*fixture| {
        if (carried.contains(fixture.name)) continue;

        var golden: Golden = undefined;

        try golden_held(gpa, &.{ .name = fixture.name, .root = golden_root }, &golden);
        defer golden.deinit(gpa);

        _ = try machine.parse(fixture.source);

        const length: u32 = @intCast(fixture.source.len);

        if (!try machine.walk_matches(gpa, length, golden.ast.items)) {
            try report(gpa, &lines, fixture.name, &.{
                .expected = machine.expected.items,
                .held = machine.held.items,
            });
            std.debug.print("{s}", .{lines.items});

            return error.TestUnexpectedResult;
        }

        compared += 1;
    }

    try require(
        compared >= floor.fixture_walk_python,
        "the Python fixtures lost a walk: {d} compared, floor {d}",
        .{ compared, floor.fixture_walk_python },
    );
}

test "the normalized walk matches the corpus goldens" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try python.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    const counted = try corpus_checked(.walk, gpa, &carried, held, found.slice());
    const named: u32 = counted.compared + @as(u32, @intCast(carried.fixtures.items.len));

    try require(
        named >= floor.corpus_walk_python,
        "the corpus lost its Python files: {d} named, {d} abstained, floor {d}",
        .{ named, counted.abstained, floor.corpus_walk_python },
    );

    try differing_reported(.walk, gpa, &carried, held, found.slice(), &counted);
}

test "the scope tables match the goldens" {
    const gpa = std.testing.allocator;
    var carried = try python.residue_of(gpa, residue_name, &scope_category);
    defer carried.deinit(gpa);

    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    try require(found.slice().len > 0, "{s} holds no source", .{fixture_root});

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var lines: std.ArrayList(u8) = .empty;
    defer lines.deinit(gpa);

    var compared: u32 = 0;

    for (found.slice()) |*fixture| {
        if (carried.contains(fixture.name)) continue;

        var golden: Golden = undefined;

        try golden_held(gpa, &.{ .name = fixture.name, .root = golden_root }, &golden);
        defer golden.deinit(gpa);

        _ = try machine.parse(fixture.source);

        try require(try machine.bind_tables(fixture.source), "{s} overran", .{fixture.name});

        const scopes = try machine.scopes(fixture.source);
        const pair: ScopeRowPair = .{ .expected = golden.scopes.items, .held = scopes };

        if (!scopes_equal(&pair)) {
            try scope_report(gpa, &lines, fixture.name, &pair);

            std.debug.print("{s} binds its scopes differently\n{s}", .{
                fixture.name,
                lines.items,
            });

            return error.TestUnexpectedResult;
        }

        compared += 1;
    }

    try require(
        compared >= floor.fixture_scope_python,
        "the Python fixtures lost a scope table: {d} compared, floor {d}",
        .{ compared, floor.fixture_scope_python },
    );
}

test "the scope tables match the corpus goldens" {
    const gpa = std.testing.allocator;
    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found = try corpus_fixtures(gpa);
    defer found.deinit(gpa);

    try std.testing.expect(found.slice().len > 0);

    var carried = try python.residue_of(gpa, residue_name, &scope_category);
    defer carried.deinit(gpa);

    const counted = try corpus_checked(.scope, gpa, &carried, held, found.slice());
    const named: u32 = counted.compared + @as(u32, @intCast(carried.fixtures.items.len));

    try require(
        named >= floor.corpus_scope_python,
        "the corpus lost its Python files: {d} named, {d} abstained, floor {d}",
        .{ named, counted.abstained, floor.corpus_scope_python },
    );

    try differing_reported(.scope, gpa, &carried, held, found.slice(), &counted);
}

test "every residue row names a file that diverges" {
    const gpa = std.testing.allocator;
    var carried = try python.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var scoped = try python.residue_of(gpa, residue_name, &scopes_only);
    defer scoped.deinit(gpa);

    var named: std.ArrayList([]const u8) = .empty;
    defer named.deinit(gpa);

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var found = try fixtures(gpa);
    defer found.deinit(gpa);

    const residue: Residues = .{
        .carried = &carried,
        .corpus_held = false,
        .named = &named,
        .scoped = &scoped,
    };

    for (found.slice()) |*fixture| {
        try residue_diverges(gpa, machine, golden_root, fixture, &residue);
    }

    const held = corpus.named(.golden) orelse return error.SkipZigTest;
    var found_corpus = try corpus_fixtures(gpa);
    defer found_corpus.deinit(gpa);

    const residue_corpus: Residues = .{
        .carried = &carried,
        .corpus_held = true,
        .named = &named,
        .scoped = &scoped,
    };

    for (found_corpus.slice()) |*fixture| {
        const touched = carried.contains(fixture.name) or scoped.contains(fixture.name);
        if (!touched) continue;
        if (!machine.complete(fixture.source)) continue;

        try residue_diverges(gpa, machine, held, fixture, &residue_corpus);
    }

    for ([_]*const oracle.Residue{ &carried, &scoped }) |rows| {
        for (rows.fixtures.items) |name| {
            try require(
                names_contain(named.items, name),
                "the residue names `{s}` and neither the fixtures nor the corpus carry it",
                .{name},
            );
        }
    }
}

test "a syntax error names the kind it expected and the kind it found" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse("for x y:\n    pass\n");

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const held = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(Kind.in_keyword, held.expected_kind(Kind).?);
    try std.testing.expectEqual(Kind.identifier, held.found_kind(Kind).?);

    const ended_source = "x = 1 +";

    _ = try machine.parse(ended_source);

    try std.testing.expect(machine.tree.diagnostic_slice().len > 0);

    const ended = machine.tree.diagnostic_slice()[0];

    try std.testing.expectEqual(ended_source.len, ended.span.offset);
    try std.testing.expectEqual(0, ended.span.length);

    try std.testing.expectEqual(null, ended.expected_kind(Kind));
    try std.testing.expectEqual(null, ended.found_kind(Kind));
}

test "a format string field takes a comment where CPython does" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "x = f\"\"\"{y!r # c\n}\"\"\"\n",
        "x = f\"\"\"{y = !r # c\n}\"\"\"\n",
        "x = f\"\"\"{y = # c\n}\"\"\"\n",
        "x = f\"\"\"{y = # c\n# d\n}\"\"\"\n",
        "x = f\"\"\"{y!r # c\n:>3}\"\"\"\n",
        "x = f\"{y = # c\n}\"\n",
        "x = f\"\"\"{y # {\n}\"\"\"\n",
        "x = f\"\"\"{y # c \"\"\"\n}\"\"\"\n",
        "x = f'{y:\"^5}'\n",
        "x = f'{y:{x}{{}'\n",
    };

    const rejected = [_][]const u8{
        "x = f\"{y = # c}\"\n",
        "x = f'{y # c}'\n",
        "x = f\"\"\"{y!r # c}\"\"\"\n",
        "x = f'{y:'}'\n",
        "x = f'{y:}}'\n",
        "x = f'{a:{b:{c:{d}}}}'\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a format string field takes one conversion and its parts in order" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "x = f'{a!r}'\n",
        "x = f'{a!s:>3}'\n",
        "x = f'{a=!a}'\n",
        "x = f'{a, b}'\n",
        "x = f'{a!=b}'\n",
        "x = f'{a:{b:{c}}}'\n",
    };

    const rejected = [_][]const u8{
        "x = f'{a!x}'\n",
        "x = f'{a!}'\n",
        "x = f'{a!rr}'\n",
        "x = f'{a!r!s}'\n",
        "x = f'{a!r=}'\n",
        "x = f'{}'\n",
        "x = f'{a:{}}'\n",
        "x = f'{,}'\n",
        "x = f\"\" {y}\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "an expression rejects a missing operand, else, body, key, or index" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "x = (lambda: 1)\n",
        "x = {1: 2, **a}\n",
        "x = {**a, 'k': 1}\n",
        "x = a[:]\n",
        "x = a[::2]\n",
        "x = a[1:2, ::]\n",
        "x = [a for b in c if d]\n",
        "x = a if b else c if d else e\n",
        "x = lambda x=1, y=2: x\n",
        "x = f(*a, **b)\n",
        "x = a < b < c\n",
    };

    const rejected = [_][]const u8{
        "x = (1\n",
        "x = [1\n",
        "x = {\n",
        "x = [a if b]\n",
        "x = a if b else c else d\n",
        "x = lambda:\n",
        "x = (lambda: )\n",
        "x = {:1}\n",
        "x = {1: }\n",
        "x = a[]\n",
        "x = [][]\n",
        "x.\n",
        "x = (lambda x(): 1)\n",
        "x = [a for]\n",
        "x = [a for in b]\n",
        "x = a in < b\n",
        "x = a < b <\n",
        "x = [a, (and b)]\n",
        "x = lambda x=: 1\n",
        "x = {'': for y in b}\n",
        "x = (for y in b)\n",
        "x = a[:::]\n",
        "x = f(*y=1)\n",
        "x = a[f:and b]\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a dedent that lands between two levels or a bare base prefix is an error" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "if x:\n    a\nb\n",
        "x = 0x_ff\n",
    };

    const rejected = [_][]const u8{
        "if x:\n    a\n  b\n",
        "for i in x:\n  s\n a\n",
        "x = 0or 1\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a case block takes a simple statement list after its colon" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "match x:\n    case 1: pass\n",
        "match x:\n    case _: return\n",
        "match x:\n    case 1: y = 1; z = 2\n    case 2:\n        pass\n",
        "match x:\n    case {1: a}: pass\n",
        "match x:\n    case a if b: pass\n",
    };

    const rejected = [_][]const u8{
        "match x:\n    case 1: pass pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a case block holds its simple statement" {
    const gpa = std.testing.allocator;
    const source = "match x:\n    case 1: pass\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const parsed = try machine.parse(source);

    try std.testing.expectEqual(Structure.complete, parsed);
    try machine.walk(gpa, length);

    const value: Row = .{ .name = "MatchValue", .offset = 18, .end = 19 };
    const body: Row = .{ .name = "Pass", .offset = 21, .end = 25 };
    const walk = machine.held.items;

    try walk_require(rows_contain(walk, value), walk, "the case holds its pattern");
    try walk_require(rows_contain(walk, body), walk, "the case holds its body");
}

test "a match block holds one or more case blocks and nothing else" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "match x:\n    case 1:\n        pass\n\n    # c\n    case 2:\n        pass\n",
        "match x:\n    case 1:\n        pass\ny = 1\n",
    };

    const rejected = [_][]const u8{
        "match x:\n    x = 1\n",
        "match(x):\n    pass\n",
        "match x:\n    case 1:\n        pass\n    x = 1\n",
        "match x:\n",
        "match x:",
        "match x:\npass\n",
        "match 0:\n    case\n",
        "match x:\n    if y:\n        z\n    case 1:\n        pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a match block keeps a stray statement inside the match" {
    const gpa = std.testing.allocator;
    const source = "match x:\n    case 1:\n        pass\n    x = 1\ny = 2\n";
    const length: u32 = source.len;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    _ = try machine.parse(source);
    try machine.walk(gpa, length);

    const after: Row = .{ .name = "Assign", .offset = 44, .end = 49 };
    const stray: Row = .{ .name = "Assign", .offset = 38, .end = 43 };
    const walk = machine.held.items;

    try walk_require(rows_contain(walk, after), walk, "the next statement stands alone");
    try walk_require(!rows_contain(walk, stray), walk, "the stray line is not a statement");
}

test "a required token stays required" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "from .a import b\n",
        "from ... import b\n",
        "from ....a.b import c\n",
        "from . import (a, b,)\n",
        "from .. a import b\n",
        "import a.b as c, d\n",
        "@d\ndef f(): pass\n",
        "@d  # c\nclass C: pass\n",
        "class C(A, B):\n    pass\n",
        "def f[T](x) -> int:\n    pass\n",
        "with (a as b):\n    pass\n",
        "with (a, b):\n    pass\n",
        "with (a as b, c as d,):\n    pass\n",
        "with (a, b) as c:\n    pass\n",
        "match x:\n    case a.b.c(1):\n        pass\n",
        "match x:\n    case {a.b: 1, \"c\": d}:\n        pass\n",
    };

    const rejected = [_][]const u8{
        "def f: pass\n",
        "def f[T]: pass\n",
        "with (a as b: pass\n",
        "from a import (b\n",
        "from a import (b, c\n",
        "from a import b as c, d as\n",
        "from .a. import b\n",
        "try:\n    pass\nexcept E as:\n    pass\n",
        "import a as\n",
        "import a.\n",
        "import a..b\n",
        "from a b import c\n",
        "from a. import b\n",
        "from a..b import c\n",
        "class C(A:\n    pass\n",
        "class C(A, B:\n    x = 1\n",
        "class C( (A):\n    pass\n",
        "def f(x -> int:\n    pass\n",
        "def f[(): pass\n",
        "def f[T(): pass\n",
        "class C[T(A): pass\n",
        "from import x\n",
        "from a import *as b\n",
        "match x:\n    case a..b:\n        pass\n",
        "match x:\n    case a.:\n        pass\n",
        "match x:\n    case a.(1):\n        pass\n",
        "match x:\n    case a..b():\n        pass\n",
        "@d def f(): pass\n",
        "@d class C: pass\n",
        "@d async def f(): pass\n",
        "match x:\n    case {1 2}:\n        pass\n",
        "match x:\n    case {1}:\n        pass\n",
        "match x:\n    case {\"a\" b, \"c\": d}:\n        pass\n",
        "match x:\n    case {a.b c}:\n        pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a bare return or raise ends at a semicolon or the end of its block" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "def f(): return; x = 1\n",
        "def f(): raise; x = 1\n",
        "def f():\n    return",
        "def f():\n    return  ",
        "def f():\n    return # c",
        "if x:\n    raise",
        "if x:\n    y;",
        "if x:\n    y; ",
        "def f():\n    return 1;",
        "class A:\n    x = 1;  # c",
        "if x:\n    del a,",
        "if x:\n    pass;",
        "def f():\n    yield",
    };

    const rejected = [_][]const u8{
        "def f(): return;;\n",
        "if x:\n    y;;",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a lambda default at the start of a statement is not an assignment" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "lambda x=1: x\n",
        "lambda *, a=1, b: 1\n",
        "lambda a=(b := 1): a\n",
        "def f():\n    yield lambda x, y=1: None\n",
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (sources) |source| {
        _ = try machine.parse(source);
        try machine.walk(gpa, @intCast(source.len));

        const walk = machine.held.items;
        const errors = machine.tree.diagnostic_slice();

        try require(errors.len == 0, "\"{s}\" reported an error", .{source});
        try walk_require(rows_named(walk, "Assign") == 0, walk, "the lambda is no assignment");
        try walk_require(rows_named(walk, "Expr") == 1, walk, "the lambda is an expression");
    }
}

test "a set display takes no double-star unpacking" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "{*a, *b}\n",
        "{**a, **b}\n",
        "{a: 1, **b}\n",
    };

    const rejected = [_][]const u8{
        "{*a, **b}\n",
        "{a, **b}\n",
        "{**a, b}\n",
        "{a: 1, *b}\n",
        "{**a, *b}\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "an unparenthesized except tuple takes no as clause" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "try:\n    pass\nexcept E, F:\n    pass\n",
        "try:\n    pass\nexcept (E, F) as e:\n    pass\n",
        "try:\n    pass\nexcept E as e:\n    pass\n",
    };

    const rejected = [_][]const u8{
        "try:\n    pass\nexcept E, F as e:\n    pass\n",
        "try:\n    pass\nexcept* E, F as e:\n    pass\n",
        "try:\n    pass\nexcept E as e.f:\n    pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "an or-pattern and an as-pattern start at a parenthesized first option" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { source: []const u8, row: Row }{
        .{
            .source = "match x:\n    case (1) | 2:\n        pass\n",
            .row = .{ .name = "MatchOr", .offset = 18, .end = 25 },
        },
        .{
            .source = "match x:\n    case (1 as a) | (2 as a):\n        pass\n",
            .row = .{ .name = "MatchOr", .offset = 18, .end = 37 },
        },
        .{
            .source = "match x:\n    case ((1)) | 2:\n        pass\n",
            .row = .{ .name = "MatchOr", .offset = 18, .end = 27 },
        },
        .{
            .source = "match x:\n    case (0 as w) as z:\n        pass\n",
            .row = .{ .name = "MatchAs", .offset = 18, .end = 31 },
        },
        .{
            .source = "match x:\n    case [(1) | 2]:\n        pass\n",
            .row = .{ .name = "MatchOr", .offset = 19, .end = 26 },
        },
        .{
            .source = "match x:\n    case Foo(b=(1) | 2):\n        pass\n",
            .row = .{ .name = "MatchOr", .offset = 24, .end = 31 },
        },
        .{
            .source = "match x:\n    case ((1 | 2)) as y:\n        pass\n",
            .row = .{ .name = "MatchAs", .offset = 18, .end = 32 },
        },
        .{
            .source = "match x:\n    case ((1 | 2)) as y:\n        pass\n",
            .row = .{ .name = "MatchOr", .offset = 20, .end = 25 },
        },
    };

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (cases) |case| {
        const parsed = try machine.parse(case.source);

        try std.testing.expectEqual(Structure.complete, parsed);
        try machine.walk(gpa, @intCast(case.source.len));

        const walk = machine.held.items;

        try walk_require(rows_contain(walk, case.row), walk, "the pattern spans its paren");
    }
}

test "a type alias is a simple statement" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "class A: type X = int\n",
        "if x: type X = int\n",
        "y = 1; type X = int\n",
        "type X = int;\n",
        "type X = int; y = 1\n",
        "type = 1; type X = 2\n",
        "type(x)\n",
    };

    const rejected = [_][]const u8{
        "type X = int 1\n",
        "type X = int pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a comprehension target takes no empty element" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "[a for a, in c]\n",
        "[a for a, b in c]\n",
        "{k: v for a, b, in c}\n",
    };

    const rejected = [_][]const u8{
        "[a for , b in c]\n",
        "[a for a, , b in c]\n",
        "[a for a,, in c]\n",
        "{k: v for a, , b in c}\n",
        "[a for a in b for c, , d in e]\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "an annotation target led by a parenthesized group is illegal" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "(a.b): int\n",
        "a.b: int\n",
        "(a).b = 1\n",
        "((a)): int\n",
        "(a): int\n",
        "a[0]: int = 1\n",
    };

    const rejected = [_][]const u8{
        "(a).b: int\n",
        "(a)[0]: int\n",
        "((a)).b: int\n",
        "(a)(b).c: int\n",
        "(a)[0]: int = 1\n",
        "(a.b)[0]: int\n",
        "(a)(b): int\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a mapping and a keyword pattern take a key and a value" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "match x:\n    case {None: _, True: 1, -1: 2, 1+2j: 3}:\n        pass\n",
        "match x:\n    case {\"s\" \"t\": 4, b\"x\": 5, a.b: 6}:\n        pass\n",
        "match x:\n    case Foo(b=1, c=d):\n        pass\n",
        "match x:\n    case Foo(b=()):\n        pass\n",
        "match x:\n    case {**rest,}:\n        pass\n",
        "match x:\n    case {0: a, }:\n        pass\n",
        "match x:\n    case {0: ()}:\n        pass\n",
    };

    const rejected = [_][]const u8{
        "match x:\n    case {: a}:\n        pass\n",
        "match x:\n    case {0: _, : _}:\n        pass\n",
        "match x:\n    case {0: _, class: _}:\n        pass\n",
        "match x:\n    case {async: _}:\n        pass\n",
        "match x:\n    case {...: _}:\n        pass\n",
        "match x:\n    case {(1): _}:\n        pass\n",
        "match x:\n    case ...:\n        pass\n",
        "match x:\n    case [...]:\n        pass\n",
        "match x:\n    case {0: }:\n        pass\n",
        "match x:\n    case Foo(b=):\n        pass\n",
        "match x:\n    case Foo(b=, c=1):\n        pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "the rest of a mapping pattern takes no as clause and no alternative" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "match x:\n    case {0: a, **rest}:\n        pass\n",
        "match x:\n    case 1 | {**rest}:\n        pass\n",
        "match x:\n    case {0: a as b, 1: c | d}:\n        pass\n",
    };

    const rejected = [_][]const u8{
        "match x:\n    case {**rest as a}:\n        pass\n",
        "match x:\n    case {0: a, **rest as b}:\n        pass\n",
        "match x:\n    case 1 | {**rest as a}:\n        pass\n",
        "match x:\n    case [1, {**rest as a}]:\n        pass\n",
        "match x:\n    case {0: a, **rest | b}:\n        pass\n",
        "match x:\n    case 1 | {**rest | a}:\n        pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a type parameter takes a name" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "def f[T, *Ts, **P](): pass\n",
        "type X[A, B,] = 1\n",
    };

    const rejected = [_][]const u8{
        "def f[, T](): pass\n",
        "type X[A, , B] = 1\n",
        "def f[**, A](): pass\n",
        "type T[A, *] = 1\n",
        "class C[*]: pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a comprehension clause takes no colon after it" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "{a for a in b if c}\n",
        "{a: b for a in c if d}\n",
        "{a: (lambda: b) for a in c}\n",
    };

    const rejected = [_][]const u8{
        "{a for a in b: }\n",
        "{a for a in b:}\n",
        "{a for a in b if c: d}\n",
        "[a for a in b: c]\n",
        "{a: b for a in c: d}\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a dict comprehension accepts starred targets and dict displays bound double star" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "x = {key: rest for key, *rest in rows}\n",
        "x = {f: r for *r, f in rows}\n",
        "x = {k: r for k, *_ in rows if k}\n",
        "async def f():\n    return {k: r async for k, *r in rows}\n",
        "x = {k: r for group in rows for k, *r in group}\n",
        "x = {**(extra or {})}\n",
        "x = {**a | b}\n",
        "f(**extra or {})\n",
        "x = {**a or b for a in maps}\n",
        "x = (*a or b for a in rows)\n",
        "lazy import json\n",
        "lazy from a import b\n",
        "lazy = 1\n",
    };

    const rejected = [_][]const u8{
        "x = {**base, **extra or {}}\n",
        "x = {**a and b}\n",
        "x = {**not a}\n",
        "x = {**a == b}\n",
        "x = {**a in b}\n",
        "x = {**a is b}\n",
        "x = {**a if c else b}\n",
        "x = {**lambda: a}\n",
        "x = (*a or b,)\n",
        "x = [*a or b for a in rows]\n",
        "x = {*a or b for a in sets}\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "a wildcard pattern cannot lead a value or class pattern" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "match x:\n    case {_.x: 1}:\n        pass\n",
        "match x:\n    case a._:\n        pass\n",
        "match x:\n    case _x.y:\n        pass\n",
        "match x:\n    case _:\n        pass\n",
    };

    const rejected = [_][]const u8{
        "match x:\n    case _.x:\n        pass\n",
        "match x:\n    case _():\n        pass\n",
        "match x:\n    case _.x():\n        pass\n",
        "match x:\n    case [_.x]:\n        pass\n",
        "match x:\n    case A(a=_.x):\n        pass\n",
        "match x:\n    case 1 | _.x:\n        pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "annotated and augmented targets accept format strings and outer parentheses" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "f\"a\"[x] += 1\n",
        "f\"a\".x: int\n",
        "t\"a\"[x] += 1\n",
        "(f\"a\"[x]): int\n",
        "((x).y): int\n",
        "((x)[0]): int\n",
        "((x.y).z): int\n",
    };

    const rejected = [_][]const u8{
        "(x).y: int\n",
        "((x)).y: int\n",
        "(x)[0]: int\n",
        "(f\"a\"[0]).x: int\n",
        "f\"a\" += 1\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "unparenthesized walrus in sets and subscripts follows python versions" {
    const gpa = std.testing.allocator;

    const set_forms = [_][]const u8{
        "{y := 1}\n",
        "{y := 1, 2}\n",
        "{1, y := 2}\n",
        "{*a, y := 1}\n",
        "{y := 1 for z in w}\n",
        "f(y := 1 for z in w)\n",
    };

    const subscript_forms = [_][]const u8{
        "x[y := 1]\n",
        "x[y := 1, z]\n",
        "x[z, y := 1]\n",
        "x[y := 1,]\n",
        "x[y := 1] = 2\n",
        "del x[y := 1]\n",
        "x[1:2, y := 3]\n",
        "x[y := 3, 1:2]\n",
    };

    const always_accepted = [_][]const u8{
        "{(y := 1) for z in w}\n",
        "x[(y := 1)]\n",
        "x[(y := 1):2]\n",
        "x[1:(y := 2)]\n",
        "f((y := 1) for z in w)\n",
        "[y := 1 for z in w]\n",
        "(y := 1 for z in w)\n",
    };

    const always_rejected = [_][]const u8{
        "{k: y := 1}\n",
        "{y := 1: v}\n",
        "{k: y := 1 for z in w}\n",
        "{y := 1: v for z in w}\n",
        "x[y := 1 : 2]\n",
        "x[1 : y := 2]\n",
        "x[1 : 2 : y := 3]\n",
    };

    for (std.enums.values(PythonVersion)) |version| {
        try acceptance_expect_for(gpa, version, &.{
            .accepted = &always_accepted,
            .rejected = &always_rejected,
        });

        if (version.at_least(.py39)) {
            try acceptance_expect_for(gpa, version, &.{ .accepted = &set_forms });
        } else {
            try acceptance_expect_for(gpa, version, &.{ .rejected = &set_forms });
        }

        if (version.at_least(.py310)) {
            try acceptance_expect_for(gpa, version, &.{ .accepted = &subscript_forms });
        } else {
            try acceptance_expect_for(gpa, version, &.{ .rejected = &subscript_forms });
        }
    }
}

test "parenthesized walrus targets are accepted only at python 38" {
    const gpa = std.testing.allocator;

    const py38_only = [_][]const u8{
        "((x) := 1)\n",
        "((((x))) := 1)\n",
        "((x) := 1, 2)\n",
        "f((x) := 1)\n",
        "[(x) := 1]\n",
        "if (x) := 1:\n    pass\n",
        "while (x) := 1:\n    pass\n",
        "[(x) := 1 for z in w]\n",
        "f\"{((x) := 1)}\"\n",
    };

    const always_rejected = [_][]const u8{
        "((x, y) := 1)\n",
        "((x,) := 1)\n",
        "(x.y := 1)\n",
        "((x.y) := 1)\n",
        "((x[0]) := 1)\n",
        "((1) := 1)\n",
        "(x) := 1\n",
        "((x) := (y) := 1)\n",
    };

    for (std.enums.values(PythonVersion)) |version| {
        if (version == .py38) {
            try acceptance_expect_for(gpa, version, &.{
                .accepted = &py38_only,
                .rejected = &always_rejected,
            });
        } else {
            try acceptance_expect_for(gpa, version, &.{ .rejected = &py38_only });
            try acceptance_expect_for(gpa, version, &.{ .rejected = &always_rejected });
        }
    }
}

test "lambda comprehension conditions are accepted only at python 38" {
    const gpa = std.testing.allocator;

    const py38_only = [_][]const u8{
        "[a for a in x if lambda: y]\n",
        "[a for a in x if lambda: lambda: y]\n",
        "[a for a in x if lambda y: y]\n",
        "[a for a in x if lambda *y: y]\n",
        "[a for a in x if lambda y=1: y]\n",
        "[a for a in x if y if lambda: z]\n",
        "[a for a in x if lambda: y for b in c]\n",
        "(a for a in x if lambda: y)\n",
        "{a for a in x if lambda: y}\n",
        "{a: b for a in x if lambda: y}\n",
        "[a for a in x if lambda: y if z]\n",
        "[a for a in x if lambda: lambda: y if z]\n",
        "[a for a in x if lambda: (y if z else w)]\n",
        "[a for a in x if lambda y=1 if 2 else 3: y]\n",
        "[a for a in x if lambda: y + 1 if z]\n",
        "[a for a in x if lambda: not y if z]\n",
    };

    const always_rejected = [_][]const u8{
        "[a for a in x if lambda: y if z else w]\n",
        "[a for a in x if lambda: lambda: y if z else w]\n",
        "[a for a in x if lambda: y if z else 1 for b in c]\n",
        "[a for a in lambda: x]\n",
        "[a for a in x if not lambda: y]\n",
        "[a for a in x if y or lambda: z]\n",
        "[a for a in x if lambda: y := 1]\n",
        "[a for a in x if lambda: if z]\n",
    };

    for (std.enums.values(PythonVersion)) |version| {
        try acceptance_expect_for(gpa, version, &.{
            .accepted = &.{"[a for a in x if (lambda: y)]\n"},
            .rejected = &always_rejected,
        });

        if (version == .py38) {
            try acceptance_expect_for(gpa, version, &.{ .accepted = &py38_only });
        } else {
            try acceptance_expect_for(gpa, version, &.{ .rejected = &py38_only });
        }
    }
}

test "parenthesized starred items are accepted at python 38 and refused from 39" {
    const gpa = std.testing.allocator;

    const py38_only = [_][]const u8{
        "(*x), y = 1, 2\n",
        "z, (*x) = 1, 2\n",
        "((*x), y) = 1, 2\n",
        "[(*x), y] = 1, 2\n",
        "(*x), = 1, 2\n",
        "a, (b, (*c)) = d\n",
        "for (*x), y in z:\n    pass\n",
        "with a as ((*x), y):\n    pass\n",
        "[w for (*x), y in z]\n",
        "x = (*a), b\n",
        "print((*a))\n",
        "print((*a), b)\n",
        "(*a), b\n",
        "def f():\n    x: (*a)\n",
        "((*a)), b = 1, 2\n",
    };

    const always_rejected = [_][]const u8{
        "x = (*a or b), c\n",
        "x = (*not a), c\n",
        "f((*a or b))\n",
    };

    for (std.enums.values(PythonVersion)) |version| {
        if (version == .py38) {
            try acceptance_expect_for(gpa, version, &.{
                .accepted = &py38_only,
                .rejected = &always_rejected,
            });
        } else {
            try acceptance_expect_for(gpa, version, &.{ .rejected = &py38_only });
            try acceptance_expect_for(gpa, version, &.{ .rejected = &always_rejected });
        }
    }
}

test "lone parenthesized starred assignment still fails semantic check at python 38" {
    const gpa = std.testing.allocator;

    try std.testing.expectEqual(1, try check_error_count_for(gpa, "x = (*a)\n", .py38));
    try std.testing.expectEqual(1, try check_error_count_for(gpa, "x = ((*a))\n", .py38));
    try std.testing.expectEqual(1, try check_error_count_for(gpa, "(*a) = 1\n", .py38));
    try std.testing.expectEqual(1, try check_error_count_for(gpa, "(*a), (*b) = 1, 2\n", .py38));
    const local_annotation = "def f():\n    x: (*a)\n";

    try std.testing.expectEqual(0, try check_error_count_for(gpa, local_annotation, .py38));
    try std.testing.expectEqual(0, try check_error_count_for(gpa, "(*x), y = 1, 2\n", .py38));
    try std.testing.expectEqual(0, try check_error_count_for(gpa, "print((*a))\n", .py38));
}

test "decorated async requires def immediately after async" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "@d\nasync def f():\n    pass\n",
    };

    const rejected = [_][]const u8{
        "@x\nasync y f():\n    pass\n",
        "@x\nasync 1 f():\n    pass\n",
        "@d\nasync ) f():\n    pass\n",
        "@d\nasync ] f():\n    pass\n",
        "@d\nasync $ f():\n    pass\n",
        "@d\nasync ? f():\n    pass\n",
        "@d\nasync \\ f():\n    pass\n",
        "@d\nasync \xc2\xb7 f():\n    pass\n",
        "@d\nasync for x in y:\n    pass\n",
        "@d\nasync with x:\n    pass\n",
        "@d\nasync class C:\n    pass\n",
        "@d\nasync\ndef f():\n    pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "match case rejects a guard with no leading pattern" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "match x:\n    case x if y:\n        pass\n",
        "match x:\n    case _ if y:\n        pass\n",
        "match x:\n    case 1 if y:\n        pass\n",
        "match x:\n    case (a, b) if y:\n        pass\n",
        "match x:\n    case () if y:\n        pass\n",
        "match x:\n    case a, if y:\n        pass\n",
    };

    const rejected = [_][]const u8{
        "match x:\n    case if y:\n        pass\n",
        "match x:\n    case if (y := 1):\n        pass\n",
        "match x:\n    case if lambda: 1:\n        pass\n",
        "match x:\n    case , if y:\n        pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "bare lambda in a format string replacement field is rejected" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "f'{(lambda: 1)}'\n",
        "f'{(lambda: 1):s}'\n",
        "f'{[lambda: 1]}'\n",
        "f'{f(lambda: 1)}'\n",
        "f'{{1: lambda: 1}}'\n",
        "f'{ {1: lambda: 1} }'\n",
        "f'{a := lambda: 1}'\n",
        "f'{a := lambda:{y}}'\n",
        "f'{(a := lambda: 1)}'\n",
        "def g():\n    f'{yield (lambda: 1)}'\n",
    };

    const rejected = [_][]const u8{
        "f'{lambda:{y}}'\n",
        "f'{lambda x:{y}}'\n",
        "f'{lambda *a:{y}}'\n",
        "f'{x, lambda:{y}}'\n",
        "f'{lambda:{{y}}}'\n",
        "f'{x:{lambda:{y}}}'\n",
        "f'{lambda:{y}}{z}'\n",
        "t'{lambda:{y}}'\n",
        "f'{lambda: 1}'\n",
        "f'{1 if a else lambda:{y}}'\n",
        "def g():\n    f'{yield lambda:{y}}'\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "annotation targets led by parenthesized names pass only at python 38" {
    const gpa = std.testing.allocator;

    const py38_only = [_][]const u8{
        "(a)[x]: int\n",
        "(a).b: int\n",
        "(a.b)[x]: int\n",
        "(a.b).c: int\n",
        "(a)(b).c: int\n",
        "(a)(b)[c]: int\n",
        "(a).b.c: int\n",
        "(a)[x][y]: int\n",
        "(a) .b: int\n",
        "(a)[x]: int = 1\n",
        "((a)).b: int\n",
    };

    const always_rejected = [_][]const u8{
        "(a)(b): int\n",
        "(a, b): int\n",
        "(a + b): int\n",
    };

    for (std.enums.values(PythonVersion)) |version| {
        if (version == .py38) {
            try acceptance_expect_for(gpa, version, &.{
                .accepted = &py38_only,
                .rejected = &always_rejected,
            });
        } else {
            try acceptance_expect_for(gpa, version, &.{ .rejected = &py38_only });
            try acceptance_expect_for(gpa, version, &.{ .rejected = &always_rejected });
        }
    }
}

test "positional-only slash rejects a default value" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "def f(a=1, /):\n    pass\n",
        "x = lambda a=1, /: 0\n",
    };

    const rejected = [_][]const u8{
        "def f(a, / = 1):\n    pass\n",
        "x = lambda a, / = 1: 0\n",
        "def f(a, / = 1, *, b):\n    pass\n",
        "async def f(a, / = 1):\n    pass\n",
        "def f[T](a, / = 1):\n    pass\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "bare yield is rejected as a generator expression iterable" {
    const gpa = std.testing.allocator;

    const accepted = [_][]const u8{
        "def f():\n    (a for a in (yield))\n",
        "def f():\n    (a for a in (yield x))\n",
        "def f():\n    (yield)\n",
        "def f():\n    (yield x, y)\n",
        "def f():\n    (yield from x)\n",
    };

    const rejected = [_][]const u8{
        "def f():\n    (a for a in yield)\n",
        "def f():\n    (a for a in yield x)\n",
        "def f():\n    (a for a in yield from b)\n",
        "def f():\n    (a for a in yield + 1)\n",
        "async def f():\n    (a async for a in yield)\n",
        "lambda: (a for a in yield)\n",
        "def f():\n    f\"{(a for a in yield)}\"\n",
        "def f():\n    (a for a in b if yield)\n",
        "def f():\n    (a for yield in b)\n",
        "def f():\n    f\"{a for a in yield}\"\n",
    };

    try acceptance_expect(gpa, &.{ .accepted = &accepted, .rejected = &rejected });
}

test "f-string conversion normalizes NFKC only from python 312 onward" {
    const gpa = std.testing.allocator;

    const nfkc_forms = [_][]const u8{
        "f'{x!\xef\xbd\x92}'\n",
        "f'{x!\xef\xbd\x93}'\n",
        "f'{x!\xc2\xaa}'\n",
        "f'{x!\xca\xb3}'\n",
        "f'{x!\xe1\xb5\x83}'\n",
        "f'{x!\xf0\x9d\x90\xab}'\n",
        "f'{x!\xf0\x9d\x90\xac}'\n",
    };

    const ascii_forms = [_][]const u8{
        "f'{x!r}'\n",
        "f'{x!s}'\n",
        "f'{x!a}'\n",
    };

    const always_rejected = [_][]const u8{
        "f'{x!R}'\n",
        "f'{x!\xef\xbc\xb2}'\n",
    };

    for (std.enums.values(PythonVersion)) |version| {
        try acceptance_expect_for(gpa, version, &.{
            .accepted = &ascii_forms,
            .rejected = &always_rejected,
        });

        if (version.at_least(.py312)) {
            try acceptance_expect_for(gpa, version, &.{ .accepted = &nfkc_forms });
        } else {
            try acceptance_expect_for(gpa, version, &.{ .rejected = &nfkc_forms });
        }
    }
}

fn syntax_span_first(machine: *Machine, source: []const u8, version: PythonVersion) !Span {
    assert(source.len <= std.math.maxInt(u32));

    _ = try machine.parse_for(source, version);

    const diagnostics = machine.tree.diagnostic_slice();

    try std.testing.expect(diagnostics.len > 0);

    var best = diagnostics[0].span;

    for (diagnostics[1..]) |diag| {
        if (diag.span.offset < best.offset) best = diag.span;
    }

    assert(best.offset <= source.len);

    return best;
}

fn expect_depth_boundary(
    machine: *Machine,
    gpa: std.mem.Allocator,
    case: *const DepthBoundary,
) !void {
    assert(case.pass_count > 0);
    assert(case.open.len > 0);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, case.head);

    for (0..case.pass_count) |_| try source.appendSlice(gpa, case.open);

    try source.appendSlice(gpa, case.body);

    for (0..case.pass_count) |_| try source.appendSlice(gpa, case.close);

    try source.appendSlice(gpa, case.tail);

    try std.testing.expectEqual(.complete, try machine.parse_for(source.items, case.version));
    try std.testing.expectEqual(0, machine.tree.diagnostic_slice().len);

    source.clearRetainingCapacity();

    try source.appendSlice(gpa, case.head);

    for (0..case.pass_count + 1) |_| try source.appendSlice(gpa, case.open);

    try source.appendSlice(gpa, case.body);

    for (0..case.pass_count + 1) |_| try source.appendSlice(gpa, case.close);

    try source.appendSlice(gpa, case.tail);

    try std.testing.expectEqual(.complete, try machine.parse_for(source.items, case.version));
    try std.testing.expectEqual(1, machine.tree.diagnostic_slice().len);
    try std.testing.expectEqual(.depth_exceeded, machine.tree.diagnostic_slice()[0].kind);
}

test "raw f-string format spec bad escape fails only on 3.12" {
    const gpa = std.testing.allocator;

    const specification_escapes = [_][]const u8{
        "x = rf'{a:\\x}'\n",
        "x = rf'{a:\\u12}'\n",
        "x = rf'{a:\\N{bad}}'\n",
    };

    const raw_body = [_][]const u8{
        "x = rf'\\x'\n",
        "x = rf'\\u12'\n",
        "x = rf'{a:\\d}'\n",
    };

    for (std.enums.values(PythonVersion)) |version| {
        try acceptance_expect_for(gpa, version, &.{ .accepted = &raw_body });

        if (version == .py312) {
            try acceptance_expect_for(gpa, version, &.{ .rejected = &specification_escapes });
        } else {
            try acceptance_expect_for(gpa, version, &.{ .accepted = &specification_escapes });
        }
    }
}

test "python 3.8 nesting limit tracks pgen parser stack depth" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const cases = [_]DepthBoundary{
        .{
            .body = "1",
            .close = ")",
            .head = "x = ",
            .open = "(",
            .pass_count = 98,
            .tail = "\n",
            .version = .py38,
        },
        .{
            .body = "1",
            .close = "]",
            .head = "x = ",
            .open = "[",
            .pass_count = 98,
            .tail = "\n",
            .version = .py38,
        },
        .{
            .body = "",
            .close = "]",
            .head = "x = ",
            .open = "[",
            .pass_count = 99,
            .tail = "\n",
            .version = .py38,
        },
        .{
            .body = "1",
            .close = "}",
            .head = "x = ",
            .open = "{1:",
            .pass_count = 104,
            .tail = "\n",
            .version = .py38,
        },
        .{
            .body = "a",
            .close = ",)",
            .head = "x = [",
            .open = "*(",
            .pass_count = 138,
            .tail = "]\n",
            .version = .py38,
        },
        .{
            .body = "",
            .close = "",
            .head = "x = (a",
            .open = " for a in b",
            .pass_count = 555,
            .tail = ")\n",
            .version = .py38,
        },
        .{
            .body = "1",
            .close = "",
            .head = "x = ",
            .open = "-",
            .pass_count = 1679,
            .tail = "\n",
            .version = .py38,
        },
        .{
            .body = "2",
            .close = "",
            .head = "x = ",
            .open = "2**",
            .pass_count = 839,
            .tail = "\n",
            .version = .py38,
        },
        .{
            .body = "1",
            .close = ": a",
            .head = "x = ",
            .open = "lambda a=",
            .pass_count = 559,
            .tail = "\n",
            .version = .py38,
        },
    };

    for (&cases) |*case| try expect_depth_boundary(machine, gpa, case);
}

test "python 3.9 onward nesting limit tracks peg parser stack depth" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const if_head = "if a:\n pass\n";
    const elif_arm = "elif a:\n pass\n";

    const cases = [_]DepthBoundary{
        .{
            .body = "1",
            .close = ": a",
            .head = "x = ",
            .open = "lambda a=",
            .pass_count = 745,
            .tail = "\n",
            .version = .py39,
        },
        .{
            .body = "1",
            .close = ": a",
            .head = "x = ",
            .open = "lambda a=",
            .pass_count = 745,
            .tail = "\n",
            .version = .py314,
        },
        .{
            .body = "1",
            .close = ")",
            .head = "x = ",
            .open = "(1,",
            .pass_count = 199,
            .tail = "\n",
            .version = .py314,
        },
        .{
            .body = "1",
            .close = ")",
            .head = "x = ",
            .open = "(1,",
            .pass_count = 187,
            .tail = "\n",
            .version = .py315,
        },
        .{
            .body = "",
            .close = "",
            .head = if_head,
            .open = elif_arm,
            .pass_count = 5962,
            .tail = "",
            .version = .py314,
        },
        .{
            .body = "",
            .close = "",
            .head = if_head,
            .open = elif_arm,
            .pass_count = 5961,
            .tail = "",
            .version = .py315,
        },
        .{
            .body = "1",
            .close = "]}'",
            .head = "x = ",
            .open = "f'{[",
            .pass_count = 96,
            .tail = "\n",
            .version = .py312,
        },
        .{
            .body = "1",
            .close = ")}'",
            .head = "x = ",
            .open = "f'{(",
            .pass_count = 98,
            .tail = "\n",
            .version = .py312,
        },
    };

    for (&cases) |*case| try expect_depth_boundary(machine, gpa, case);
}

test "eof errors sit before the final newline and follow version rules" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(5, (try syntax_span_first(machine, "x = (\n", .py38)).offset);
    try std.testing.expectEqual(5, (try syntax_span_first(machine, "x = (\n", .py39)).offset);
    try std.testing.expectEqual(
        10,
        (try syntax_span_first(machine, "def f():\r\n", .py311)).offset,
    );
    try std.testing.expectEqual(8, (try syntax_span_first(machine, "def f():\r\n", .py312)).offset);
    try std.testing.expectEqual(8, (try syntax_span_first(machine, "def f():\r\n", .py315)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, "@dec\n", .py39)).offset);
    try std.testing.expectEqual(0, (try syntax_span_first(machine, "@dec\n", .py310)).offset);
    try std.testing.expectEqual(7, (try syntax_span_first(machine, "x = 1 \\", .py38)).offset);
    try std.testing.expectEqual(7, (try syntax_span_first(machine, "x = 1 \\", .py314)).offset);
}

test "unclosed brackets report at their innermost opener from 3.10" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const paren = "x = (1 + 2\ny = 3\n";
    const nested = "x = ([1, 2\n)\n";

    try std.testing.expectEqual(11, (try syntax_span_first(machine, paren, .py38)).offset);
    try std.testing.expectEqual(11, (try syntax_span_first(machine, paren, .py39)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, paren, .py310)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, paren, .py315)).offset);
    try std.testing.expectEqual(11, (try syntax_span_first(machine, nested, .py310)).offset);
    try std.testing.expectEqual(5, (try syntax_span_first(machine, "x = ([1, 2\n", .py310)).offset);
}

test "indentation errors match cpython tokenizer columns across versions" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(3, (try syntax_span_first(machine, "    x = 1\n", .py38)).offset);
    try std.testing.expectEqual(3, (try syntax_span_first(machine, "    x = 1\n", .py315)).offset);

    const tab_error = "if True:\n\tx = 1\n        y = 2\n";

    try std.testing.expectEqual(29, (try syntax_span_first(machine, tab_error, .py38)).offset);
    try std.testing.expectEqual(16, (try syntax_span_first(machine, tab_error, .py39)).offset);
    try std.testing.expectEqual(16, (try syntax_span_first(machine, tab_error, .py315)).offset);

    const unindent = "if True:\n    x = 1\n  y = 2\n";

    try std.testing.expectEqual(26, (try syntax_span_first(machine, unindent, .py38)).offset);
    try std.testing.expectEqual(26, (try syntax_span_first(machine, unindent, .py315)).offset);

    const ff_dedent = "if x:\n  if y:\n   \x0cpass\npass\n";
    const ff_same = "if True:\n    \x0cx = 1\n";

    try std.testing.expectEqual(17, (try syntax_span_first(machine, ff_dedent, .py314)).offset);
    try std.testing.expectEqual(14, (try syntax_span_first(machine, ff_same, .py314)).offset);

    const lead_bs = "\\\n    x = 1\n";

    try std.testing.expectEqual(0, blk: {
        _ = try machine.parse_for(lead_bs, .py39);
        break :blk machine.tree.diagnostic_slice().len;
    });
    try std.testing.expectEqual(5, (try syntax_span_first(machine, lead_bs, .py310)).offset);
    try std.testing.expectEqual(
        4,
        (try syntax_span_first(machine, "\n    A fake 's\n", .py314)).offset,
    );
    try std.testing.expectEqual(
        29,
        (try syntax_span_first(machine, "if True:\n    x = 1\n  y = 'abc\n", .py314)).offset,
    );
}

test "number literal errors point at the offending digit across versions" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(5, (try syntax_span_first(machine, "x = 0b2\n", .py39)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, "x = 0b2\n", .py310)).offset);
    try std.testing.expectEqual(7, (try syntax_span_first(machine, "x = 0b12\n", .py38)).offset);
    try std.testing.expectEqual(7, (try syntax_span_first(machine, "x = 0b12\n", .py315)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, "x = 0b_2\n", .py39)).offset);
    try std.testing.expectEqual(7, (try syntax_span_first(machine, "x = 0b_2\n", .py310)).offset);
    try std.testing.expectEqual(5, (try syntax_span_first(machine, "x = 0o8\n", .py39)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, "x = 0o8\n", .py310)).offset);
    try std.testing.expectEqual(5, (try syntax_span_first(machine, "x = 0x\n", .py312)).offset);
    try std.testing.expectEqual(5, (try syntax_span_first(machine, "x = 1_\n", .py312)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, "x = 1e+\n", .py312)).offset);
    try std.testing.expectEqual(5, (try syntax_span_first(machine, "x = 01\n", .py39)).offset);
    try std.testing.expectEqual(
        Span{ .offset = 4, .length = 1 },
        try syntax_span_first(machine, "x = 01\n", .py310),
    );
    try std.testing.expectEqual(
        Span{ .offset = 4, .length = 2 },
        try syntax_span_first(machine, "x = 001\n", .py314),
    );
    try std.testing.expectEqual(5, (try syntax_span_first(machine, "x = 1abc\n", .py39)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, "x = 1abc\n", .py310)).offset);
}

test "f-string errors from 3.12 point at cpython tokens" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(
        10,
        (try syntax_span_first(machine, "f'{x:{y:{z:{w}}}}'\n", .py312)).offset,
    );
    try std.testing.expectEqual(5, (try syntax_span_first(machine, "f'{x!r0}'\n", .py312)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, "f'{x! y}'\n", .py312)).offset);
    try std.testing.expectEqual(5, (try syntax_span_first(machine, "f'{x!1}'\n", .py312)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, "f'{1%}'\n", .py312)).offset);
    try std.testing.expectEqual(3, (try syntax_span_first(machine, "f'{(%)}'\n", .py312)).offset);
    try std.testing.expectEqual(5, (try syntax_span_first(machine, "f'{x=>}'\n", .py314)).offset);
    try std.testing.expectEqual(
        12,
        (try syntax_span_first(machine, "x = f'{1 + \\ 2}'\n", .py312)).offset,
    );
}

test "string escape and non-ascii bytes errors match cpython per version" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(4, (try syntax_span_first(machine, "x = '\\x'\n", .py38)).offset);
    try std.testing.expectEqual(8, (try syntax_span_first(machine, "x = '\\x'\n", .py39)).offset);
    try std.testing.expectEqual(8, (try syntax_span_first(machine, "x = '\\x'\n", .py311)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, "x = '\\x'\n", .py312)).offset);

    const nonascii = "x = b'\xc3\xa9'\n";

    try std.testing.expectEqual(4, (try syntax_span_first(machine, nonascii, .py38)).offset);
    try std.testing.expectEqual(9, (try syntax_span_first(machine, nonascii, .py39)).offset);
    try std.testing.expectEqual(9, (try syntax_span_first(machine, nonascii, .py310)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, nonascii, .py311)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, nonascii, .py315)).offset);

    try std.testing.expectEqual(4, (try syntax_span_first(machine, "x = f'\\x'\n", .py38)).offset);
    try std.testing.expectEqual(9, (try syntax_span_first(machine, "x = f'\\x'\n", .py311)).offset);
    try std.testing.expectEqual(8, (try syntax_span_first(machine, "x = f'\\x'\n", .py312)).offset);
    try std.testing.expectEqual(
        4,
        (try syntax_span_first(machine, "x = 'a' '\\x'\n", .py38)).offset,
    );
    try std.testing.expectEqual(
        12,
        (try syntax_span_first(machine, "x = 'a' '\\x'\n", .py311)).offset,
    );
    try std.testing.expectEqual(
        8,
        (try syntax_span_first(machine, "x = 'a' '\\x'\n", .py312)).offset,
    );
}

test "f-string errors before 3.12 match cpython legacy positions" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const f_empty = "x = f'{}'\n";
    const f_expression = "x = f'{1 + }'\n";

    try std.testing.expectEqual(4, (try syntax_span_first(machine, f_empty, .py38)).offset);
    try std.testing.expectEqual(9, (try syntax_span_first(machine, f_empty, .py39)).offset);
    try std.testing.expectEqual(9, (try syntax_span_first(machine, f_empty, .py311)).offset);
    try std.testing.expectEqual(5, (try syntax_span_first(machine, f_expression, .py38)).offset);
    try std.testing.expectEqual(5, (try syntax_span_first(machine, f_expression, .py310)).offset);
    try std.testing.expectEqual(0, (try syntax_span_first(machine, "f'{\\t3}'\n", .py38)).offset);
    try std.testing.expectEqual(8, (try syntax_span_first(machine, "f'{\\t3}'\n", .py39)).offset);
    try std.testing.expectEqual(8, (try syntax_span_first(machine, "f'{\\t3}'\n", .py311)).offset);
    try std.testing.expectEqual(
        0,
        (try syntax_span_first(machine, "f'{x:{y:{z:{w}}}}'\n", .py38)).offset,
    );
    try std.testing.expectEqual(
        18,
        (try syntax_span_first(machine, "f'{x:{y:{z:{w}}}}'\n", .py39)).offset,
    );
    try std.testing.expectEqual(
        18,
        (try syntax_span_first(machine, "f'{x:{y:{z:{w}}}}'\n", .py311)).offset,
    );
}

test "mixed string concatenation points at the offending component" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(
        4,
        (try syntax_span_first(machine, "x = 'a' b'b'\n", .py38)).offset,
    );
    try std.testing.expectEqual(
        12,
        (try syntax_span_first(machine, "x = 'a' b'b'\n", .py39)).offset,
    );
    try std.testing.expectEqual(
        12,
        (try syntax_span_first(machine, "x = 'a' b'b'\n", .py312)).offset,
    );
    try std.testing.expectEqual(
        12,
        (try syntax_span_first(machine, "x = b'a' 'b'\n", .py314)).offset,
    );
    try std.testing.expectEqual(
        Span{ .offset = 4, .length = 8 },
        try syntax_span_first(machine, "x = 'a' t'b'\n", .py314),
    );
    try std.testing.expectEqual(
        Span{ .offset = 4, .length = 8 },
        try syntax_span_first(machine, "x = 'a' t'b'\n", .py315),
    );
}

test "stray backslashes point at line end in 3.8 and next character from 3.9" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(9, (try syntax_span_first(machine, "x = 1 \\ 2\n", .py38)).offset);
    try std.testing.expectEqual(7, (try syntax_span_first(machine, "x = 1 \\ 2\n", .py39)).offset);
    try std.testing.expectEqual(7, (try syntax_span_first(machine, "x = 1 \\ 2\n", .py315)).offset);

    const same_line = "Cannot subclass \\*Ts\n";
    const line_next = "x = 1 2\ny = 3 \\ 4\n";

    try std.testing.expectEqual(7, (try syntax_span_first(machine, same_line, .py38)).offset);
    try std.testing.expectEqual(7, (try syntax_span_first(machine, same_line, .py39)).offset);
    try std.testing.expectEqual(17, (try syntax_span_first(machine, same_line, .py310)).offset);
    try std.testing.expectEqual(17, (try syntax_span_first(machine, same_line, .py315)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, line_next, .py38)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, line_next, .py314)).offset);
}

test "python 3.8 and 3.9 string and diamond errors match legacy positions" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(8, (try syntax_span_first(machine, "x = 'abc\n", .py38)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, "x = 'abc\n", .py310)).offset);
    try std.testing.expectEqual(10, (try syntax_span_first(machine, "x = '''abc\n", .py39)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, "x = '''abc\n", .py310)).offset);
    try std.testing.expectEqual(7, (try syntax_span_first(machine, "x = 1 <> 2\n", .py38)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, "x = 1 <> 2\n", .py39)).offset);
    try std.testing.expectEqual(
        6,
        (try syntax_span_first(machine, "def f(a=1, b): pass\n", .py38)).offset,
    );
    try std.testing.expectEqual(
        12,
        (try syntax_span_first(machine, "def f(a=1, b): pass\n", .py39)).offset,
    );
    try std.testing.expectEqual(
        11,
        (try syntax_span_first(machine, "def f(a=1, b): pass\n", .py310)).offset,
    );
}

test "python 3.8 and 3.9 pgen errors match legacy positions" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const class_generator = "class C(a for a in b): pass\n";
    const keyword_generator = "f(k=a for a in b)\n";
    const for_comparison = "for a < b in x: pass\n";

    try std.testing.expectEqual(
        8,
        (try syntax_span_first(machine, class_generator, .py38)).offset,
    );
    try std.testing.expectEqual(
        20,
        (try syntax_span_first(machine, class_generator, .py39)).offset,
    );
    try std.testing.expectEqual(
        10,
        (try syntax_span_first(machine, class_generator, .py310)).offset,
    );
    try std.testing.expectEqual(
        6,
        (try syntax_span_first(machine, keyword_generator, .py38)).offset,
    );
    try std.testing.expectEqual(
        16,
        (try syntax_span_first(machine, keyword_generator, .py39)).offset,
    );
    try std.testing.expectEqual(
        2,
        (try syntax_span_first(machine, keyword_generator, .py310)).offset,
    );
    try std.testing.expectEqual(4, (try syntax_span_first(machine, "[*a or b]\n", .py38)).offset);
    try std.testing.expectEqual(8, (try syntax_span_first(machine, "[*a or b]\n", .py39)).offset);
    try std.testing.expectEqual(4, (try syntax_span_first(machine, "[*a or b]\n", .py310)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, for_comparison, .py38)).offset);
    try std.testing.expectEqual(14, (try syntax_span_first(machine, for_comparison, .py39)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, for_comparison, .py310)).offset);
}

test "line-end errors after comments point at the comment" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source = "def f() # comment\n    pass\n";

    for (std.enums.values(PythonVersion)) |version| {
        try std.testing.expectEqual(8, (try syntax_span_first(machine, source, version)).offset);
    }
}

test "later tokenizer errors replace earlier parse errors from 3.10" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const unterm = "x = 1 2\ny = 'abc\n";
    const badnum = "x = 1 2\ny = 0b2\n";
    const ctrl = "x = 1 2\ny = \x1b\n";

    try std.testing.expectEqual(6, (try syntax_span_first(machine, unterm, .py39)).offset);
    try std.testing.expectEqual(12, (try syntax_span_first(machine, unterm, .py310)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, badnum, .py39)).offset);
    try std.testing.expectEqual(14, (try syntax_span_first(machine, badnum, .py310)).offset);
    try std.testing.expectEqual(6, (try syntax_span_first(machine, ctrl, .py310)).offset);
    try std.testing.expectEqual(12, (try syntax_span_first(machine, ctrl, .py311)).offset);
    try std.testing.expectEqual(12, (try syntax_span_first(machine, ctrl, .py315)).offset);
}

test "words between two strings span the middle expression from 3.14" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source = "x = 'a' foo bar 'b'\n";

    try std.testing.expectEqual(
        Span{ .offset = 8, .length = 3 },
        try syntax_span_first(machine, source, .py313),
    );
    try std.testing.expectEqual(
        Span{ .offset = 8, .length = 7 },
        try syntax_span_first(machine, source, .py314),
    );
    try std.testing.expectEqual(
        Span{ .offset = 8, .length = 7 },
        try syntax_span_first(machine, source, .py315),
    );
}

fn expect_offset(
    machine: *Machine,
    source: []const u8,
    version: PythonVersion,
    expected: u32,
) !void {
    assert(source.len > 0);
    assert(expected <= source.len);

    try std.testing.expectEqual(expected, (try syntax_span_first(machine, source, version)).offset);
}

test "parameter and lambda order errors match cpython positions" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_offset(machine, "def f(**a0, a1): pass\n", .py314, 12);
    try expect_offset(machine, "def f(*a0=1): pass\n", .py314, 9);
    try expect_offset(machine, "def f(*, **a1): pass\n", .py38, 9);
    try expect_offset(machine, "def f(*, **a1): pass\n", .py310, 6);
    try expect_offset(machine, "lambda *, **a: 0\n", .py314, 10);
    try expect_offset(machine, "def f(a, *, b, *c): pass\n", .py314, 15);
    try expect_offset(machine, "lambda **a, b: 0\n", .py314, 12);
    try expect_offset(machine, "def f(/, a): pass\n", .py38, 6);
    try expect_offset(machine, "def f(*, /): pass\n", .py314, 9);
    try expect_offset(machine, "def f(a, /, /): pass\n", .py314, 12);
    try expect_offset(machine, "def f(*): pass\n", .py38, 6);
    try expect_offset(machine, "def f(*): pass\n", .py39, 7);
    try expect_offset(machine, "def f(*): pass\n", .py310, 6);
    try expect_offset(machine, "lambda *: 0\n", .py38, 7);
    try expect_offset(machine, "lambda *: 0\n", .py39, 8);
    try expect_offset(machine, "lambda a=1, b: 0\n", .py310, 12);
    try expect_offset(machine, "def f(= 1): pass\n", .py314, 6);
    try expect_offset(machine, "def f(*, = 1): pass\n", .py314, 9);
    try expect_offset(machine, "def f(a, / b = 1): pass\n", .py314, 11);
    try expect_offset(machine, "lambda y, / a = c: 0\n", .py314, 12);
    try expect_offset(machine, "lambda a += 1: 0\n", .py314, 9);
    try expect_offset(machine, "lambda a: a += 1\n", .py314, 0);
}

test "invalid equal and walrus target errors match cpython spans" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(
        Span{ .offset = 2, .length = 5 },
        try syntax_span_first(machine, "f(a0.b=1)\n", .py314),
    );
    try std.testing.expectEqual(
        Span{ .offset = 2, .length = 5 },
        try syntax_span_first(machine, "x[ka0=1]\n", .py310),
    );
    try std.testing.expectEqual(
        Span{ .offset = 2, .length = 5 },
        try syntax_span_first(machine, "x[a + b = 1]\n", .py314),
    );
    try expect_offset(machine, "if x = 1: pass\n", .py310, 3);
    try expect_offset(machine, "f(*a = 1)\n", .py312, 2);
    try expect_offset(machine, "f(*a = 1)\n", .py311, 5);
    try expect_offset(machine, "x[*a = 1]\n", .py310, 2);
    try expect_offset(machine, "x[*a = 1]\n", .py312, 2);
    try expect_offset(machine, "if x = f(a=): pass\n", .py312, 9);
    try expect_offset(machine, "if x = f(a=): pass\n", .py311, 3);
    try expect_offset(machine, "while x = {a: }: pass\n", .py310, 12);
    try expect_offset(machine, "@a = b * not c\ndef f(): pass\n", .py313, 9);
    try expect_offset(machine, "(True := 1)\n", .py314, 1);
    try expect_offset(machine, "((x) := 1)\n", .py39, 2);
    try expect_offset(machine, "(lambda: a := 1)\n", .py314, 1);
    try expect_offset(machine, "f(lambda: a := 1)\n", .py39, 2);
    try expect_offset(machine, "f(lambda: a := 1)\n", .py310, 12);
    try expect_offset(machine, "(f'x' := 1)\n", .py310, 1);
    try expect_offset(machine, "x = a := 1\n", .py314, 6);
}

test "call generators, argument order, starred, and missing commas match cpython" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_offset(machine, "f(a0 for a0 in b, c)\n", .py314, 2);
    try expect_offset(machine, "f(c, a0 for a0 in b)\n", .py314, 5);
    try expect_offset(machine, "f(ka0=1, a1)\n", .py38, 9);
    try expect_offset(machine, "f(ka0=1, a1)\n", .py39, 11);
    try expect_offset(machine, "f(**a0, *a1)\n", .py310, 2);
    try expect_offset(machine, "f(**a0, *a1)\n", .py311, 6);
    try expect_offset(machine, "f(**x, *)\n", .py311, 8);
    try expect_offset(machine, "x[*a0 for a0 in b]\n", .py314, 2);
    try expect_offset(machine, "x[*a0 for a0 in b]\n", .py315, 6);
    try expect_offset(machine, "[a, b for b in c]\n", .py310, 1);
    try expect_offset(machine, "f(a, k=b for b in c)\n", .py310, 5);
    try expect_offset(machine, "(*x), y = 1, 2\n", .py39, 1);
    try expect_offset(machine, "{k: a, *b}\n", .py314, 7);
    try expect_offset(machine, "{**a or b}\n", .py314, 5);
    try expect_offset(machine, "{**a or b}\n", .py315, 1);
    try expect_offset(machine, "x = (a b)\n", .py310, 5);
    try expect_offset(machine, "x = (a.b\n     c)\n", .py310, 5);
    try expect_offset(machine, "x = f'{x 0 y}'\n", .py312, 7);
    try expect_offset(machine, "[*a b]\n", .py310, 2);
    try expect_offset(machine, "{**a b}\n", .py315, 3);
    try expect_offset(machine, "{**a b}\n", .py314, 5);
    try expect_offset(machine, "(a 'b')\n", .py314, 3);
    try expect_offset(machine, "(match x)\n", .py310, 7);
    try expect_offset(machine, "(lazy x)\n", .py315, 6);
}

test "stray async, as targets, patterns, conditionals, targets, except, and 3.15 rules match" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_offset(machine, "async lambda: 0\n", .py314, 6);
    try expect_offset(machine, "@d\nasync class C: pass\n", .py314, 9);
    try expect_offset(machine, "x[*a:b]\n", .py310, 2);
    try expect_offset(machine, "x[*a:b]\n", .py311, 4);
    try expect_offset(machine, "import m as a.b\n", .py314, 12);
    try expect_offset(machine, "import m as (a)\n", .py314, 13);
    try expect_offset(machine, "from m import (n as a b)\n", .py314, 20);
    try expect_offset(machine, "match x:\n    case y as _: pass\n", .py310, 23);
    try expect_offset(machine, "match x:\n    case 1j + 2: pass\n", .py310, 18);
    try expect_offset(machine, "match x:\n    case {'a': 1, **r, 'b': 2}: pass\n", .py315, 29);
    try expect_offset(machine, "match x:\n    case (if y): pass\n", .py310, 19);
    try expect_offset(machine, "x = 1 if y\n", .py310, 4);
    try expect_offset(machine, "x + 1 =\n", .py39, 0);
    try expect_offset(machine, "del True.\n", .py39, 4);
    try expect_offset(machine, "for f() y in z: pass\n", .py39, 4);
    try expect_offset(machine, "yield =\n", .py38, 6);
    try expect_offset(machine, "yield =\n", .py39, 0);
    try expect_offset(machine, "try:\n    pass\nexcept* A: pass\nexcept B: pass\n", .py311, 30);
    try expect_offset(machine, "try:\n    pass\nexcept (x), B as e:\n    pass\n", .py314, 22);
    try expect_offset(machine, "raise from x\n", .py315, 0);
    try expect_offset(machine, "raise E from *a\n", .py315, 8);
    try expect_offset(machine, "{*a: v}\n", .py315, 1);
    try expect_offset(machine, "[*a if b else c]\n", .py315, 1);
    try expect_offset(machine, "assert a := b\n", .py315, 7);
    try expect_offset(machine, "with a,: pass\n", .py315, 6);
    try expect_offset(machine, "case []:\n    pass\n", .py315, 0);
    try expect_offset(machine, "case x:\n    pass\n", .py314, 5);
}

test "def headers, type alias second pass, and furthest token errors match cpython" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_offset(machine, "def f() -> *Ts: pass\n", .py39, 11);
    try std.testing.expectEqual(
        Span{ .offset = 8, .length = 2 },
        try syntax_span_first(machine, "def f() -> *Ts: pass\n", .py310),
    );
    try expect_offset(machine, "def f() -> a + : pass\n", .py39, 15);
    try expect_offset(machine, "def f() -> a + : pass\n", .py310, 13);
    try expect_offset(machine, "def f() -> (*a): pass\n", .py312, 8);
    try expect_offset(machine, "def f() -> (*a): pass\n", .py313, 12);
    try expect_offset(machine, "def f() -> a := b: pass\n", .py314, 13);
    try expect_offset(machine, "def f[T: a:b](): pass\n", .py314, 5);
    try expect_offset(machine, "def f[**T0 = *a](): pass\n", .py314, 5);

    try std.testing.expectEqual(
        Span{ .offset = 7, .length = 6 },
        try syntax_span_first(machine, "type X[T0 = 1, **T1 = *a] = int\n", .py314),
    );
    try std.testing.expectEqual(
        Span{ .offset = 7, .length = 9 },
        try syntax_span_first(machine, "type X[*T0 = int, **T1 = *a] = int\n", .py312),
    );
    try expect_offset(machine, "type X[T0 = 1, *T1: int] = int\n", .py314, 7);
    try expect_offset(machine, "type X[*T0, **T1 = *a] = int\n", .py312, 17);
    try expect_offset(machine, "type X[*T0, **T1 = *a] = int\n", .py313, 19);

    try expect_offset(machine, "x not y\n", .py314, 6);
    try expect_offset(machine, "x not\n", .py314, 5);
    try expect_offset(machine, "*a: int\n", .py38, 0);
    try expect_offset(machine, "*a: int\n", .py39, 2);
    try expect_offset(machine, "[y for a < b in x]\n", .py38, 9);
    try expect_offset(machine, "[y for a < b in x]\n", .py39, 17);
    try expect_offset(machine, "[y for a < b in x]\n", .py314, 9);
    try expect_offset(machine, "match {a: b}: c\n", .py39, 6);
    try expect_offset(machine, "match {a: b}: c\n", .py310, 14);
    try expect_offset(machine, "match x y\n", .py310, 8);
    try expect_offset(machine, "type X Y\n", .py311, 5);
    try expect_offset(machine, "type X Y\n", .py312, 7);
    try expect_offset(machine, "type X[T] Y\n", .py312, 10);
}

test "target, dict, print, default, import, and match error rules match cpython" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try expect_offset(machine, "(a + b): int\n", .py38, 0);
    try std.testing.expectEqual(
        Span{ .offset = 1, .length = 5 },
        try syntax_span_first(machine, "(a + b): int\n", .py310),
    );
    try std.testing.expectEqual(
        Span{ .offset = 1, .length = 6 },
        try syntax_span_first(machine, "(a := b) += x\n", .py310),
    );
    try std.testing.expectEqual(
        Span{ .offset = 2, .length = 5 },
        try syntax_span_first(machine, "((a + b)): int\n", .py314),
    );
    try std.testing.expectEqual(
        Span{ .offset = 0, .length = 6 },
        try syntax_span_first(machine, "(a, b) += 1\n", .py314),
    );
    try expect_offset(machine, "{k: a, b}\n", .py39, 8);
    try expect_offset(machine, "{k: a, b}\n", .py310, 7);
    try expect_offset(machine, "{a: 1, b for b in c}\n", .py314, 7);
    try expect_offset(machine, "{a: }\n", .py39, 4);
    try expect_offset(machine, "{a: }\n", .py310, 2);
    try expect_offset(machine, "print 'x'\n", .py39, 6);
    try std.testing.expectEqual(
        Span{ .offset = 0, .length = 9 },
        try syntax_span_first(machine, "print 'x'\n", .py310),
    );
    try std.testing.expectEqual(
        Span{ .offset = 0, .length = 8 },
        try syntax_span_first(machine, "exec 'x'\n", .py310),
    );
    try expect_offset(machine, "f(g=)\n", .py311, 4);
    try std.testing.expectEqual(
        Span{ .offset = 2, .length = 2 },
        try syntax_span_first(machine, "f(g=)\n", .py312),
    );
    try expect_offset(machine, "def f(a=): pass\n", .py310, 8);
    try expect_offset(machine, "def f(a=): pass\n", .py311, 7);
    try expect_offset(machine, "lambda k, g=, *c: 0\n", .py310, 12);
    try expect_offset(machine, "lambda k, g=, *c: 0\n", .py311, 11);
    try expect_offset(machine, "lambda a=: 0\n", .py311, 9);
    try expect_offset(machine, "import a from b\n", .py311, 9);
    try std.testing.expectEqual(
        Span{ .offset = 0, .length = 15 },
        try syntax_span_first(machine, "import a from b\n", .py312),
    );
    try expect_offset(machine, "match * x += 1, :\n    case _: pass\n", .py38, 16);
    try expect_offset(machine, "match * x += 1, :\n    case _: pass\n", .py310, 0);
    try expect_offset(machine, "x if y: pass\n", .py314, 6);
    try expect_offset(machine, "f(): %d\n", .py39, 5);
    try expect_offset(machine, "f(): %d\n", .py310, 3);
    try expect_offset(machine, "f() += %d\n", .py310, 4);
    try expect_offset(machine, "yield 1: int\n", .py314, 7);
    try expect_offset(machine, "yield 1 += 1\n", .py314, 8);
}

test "priority rules, comprehensions, target ops, slices, and dedup match cpython" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    try std.testing.expectEqual(
        Span{ .offset = 2, .length = 3 },
        try syntax_span_first(machine, "1,x=1\n", .py310),
    );
    try std.testing.expectEqual(
        Span{ .offset = 10, .length = 5 },
        try syntax_span_first(machine, "a, b + 1, c = 2\n", .py314),
    );
    try expect_offset(machine, "del * - not x\n", .py310, 4);
    try expect_offset(machine, "del * - not x\n", .py313, 8);
    try expect_offset(machine, "{a, for x y}\n", .py39, 4);
    try expect_offset(machine, "{a, for x y}\n", .py310, 8);
    try expect_offset(machine, "{a, for x y}\n", .py313, 10);
    try expect_offset(machine, "try: except\nexcept: pass\n", .py310, 5);
    try expect_offset(machine, "try: except\nexcept: pass\n", .py311, 11);
    try expect_offset(machine, "if c = [* ,]: pass\n", .py310, 5);
    try expect_offset(machine, "if c = [* ,]: pass\n", .py311, 10);
    try expect_offset(machine, "if c = [* ,]: pass\n", .py315, 5);
    try expect_offset(machine, "x = 1 2 [*,]\n", .py310, 6);
    try expect_offset(machine, "x = 1 2 [*,]\n", .py311, 10);
    try expect_offset(machine, "x = 1 2 [*,]\n", .py314, 6);
    try expect_offset(machine, "with (0,,):\nx\n", .py39, 8);
    try expect_offset(machine, "with (0,,):\nx\n", .py310, 12);
    try expect_offset(machine, "with (0,,):\n    x\n", .py310, 15);
    try expect_offset(machine, "with (0,,):\n    x\n", .py311, 8);
    try expect_offset(machine, "[x for 1, *b in c]\n", .py313, 10);
    try std.testing.expectEqual(
        Span{ .offset = 1, .length = 4 },
        try syntax_span_first(machine, "[a, b for x in y]\n", .py310),
    );
    try std.testing.expectEqual(
        Span{ .offset = 1, .length = 2 },
        try syntax_span_first(machine, "[a, for x in y]\n", .py310),
    );
    try expect_offset(machine, "del a.b +\n", .py39, 9);
    try expect_offset(machine, "del a.b +\n", .py310, 8);
    try expect_offset(machine, "for x + in y: pass\n", .py310, 6);
    try expect_offset(machine, "with a as b +: pass\n", .py310, 12);
    try expect_offset(machine, "[a for x + in y]\n", .py310, 9);
    try expect_offset(machine, "[a for x + in y]\n", .py313, 11);
    try expect_offset(machine, "x[a:b:c:d]\n", .py314, 7);
    try expect_offset(machine, "x[:::]\n", .py314, 4);

    for ([_][]const u8{ "$\n", ")\n", "x = $\n", "import $\n", "def f(:\n    pass\n" }) |source| {
        _ = try machine.parse_for(source, .py314);
        try std.testing.expectEqual(1, machine.tree.diagnostic_slice().len);
    }
}

fn test_parse_diagnostics(source: []const u8) !u32 {
    assert(source.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    return test_parse_diagnostics_for(source, .py314);
}

fn test_parse_diagnostics_for(source: []const u8, version: PythonVersion) !u32 {
    assert(source.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    var out: Tokens = try .init(gpa, 256);
    defer out.deinit(gpa);

    var raw: ArrayType(Kind) = try .init(gpa, 256);
    defer raw.deinit(gpa);

    var events: Events = undefined;

    try events.init(gpa, 1024);
    defer events.deinit(gpa);

    var tree: Tree = try .init(gpa, .{ .diagnostic_count_max = 64, .node_count_max = 256 });
    defer tree.deinit(gpa);

    const parser = try gpa.create(Parser);
    defer gpa.destroy(parser);

    try lex(source, &out);
    try raw_of(Kind, out.slice(), &raw);

    const structure = parser.build_for(
        source,
        out.slice(),
        raw.const_slice(),
        &events,
        &tree,
        version,
    );

    try std.testing.expectEqual(Structure.complete, structure);

    tree.verify(Token, out.slice(), source);

    const count: u32 = @intCast(tree.diagnostic_slice().len);

    assert(count <= 64);

    return count;
}

const Acceptance = struct {
    accepted: []const []const u8 = &.{},
    rejected: []const []const u8 = &.{},
};

const check_semantic_limits: Semantic.Limits = .{
    .binding_count_max = 1 << 10,
    .fact_count_max = 1 << 8,
    .reference_count_max = 1 << 12,
    .scope_count_max = 1 << 8,
};

const DepthBoundary = struct {
    body: []const u8,
    close: []const u8,
    head: []const u8,
    open: []const u8,
    pass_count: u32,
    tail: []const u8,
    version: PythonVersion,
};

const GoldenPath = struct {
    name: []const u8,
    root: []const u8,
};

const MangleQuery = struct {
    name: []const u8,
    owner: []const u8,
};

const RowPair = struct {
    expected: []const Row,
    held: []const Row,
};

const ScopePair = struct {
    owner: u32,
    reader: u32,
};

const ScopeRowPair = struct {
    expected: []const ScopeRow,
    held: []const ScopeRow,
};

const SourceCase = struct {
    name: []const u8,
    source: []const u8,
};

test "class pattern refuses wildcard keyword after a positional pattern" {
    const cases = [_]struct { source: []const u8, expected: u32 }{
        .{ .source = "match a:\n    case Point(x, _=1):\n        pass\n", .expected = 1 },
        .{ .source = "match a:\n    case Point(_, _=1):\n        pass\n", .expected = 1 },
        .{ .source = "match a:\n    case Point(1, _=1, y=2):\n        pass\n", .expected = 1 },
        .{ .source = "match a:\n    case Point(_=1):\n        pass\n", .expected = 0 },
        .{ .source = "match a:\n    case Point(x, y=1, _=2):\n        pass\n", .expected = 0 },
        .{ .source = "match a:\n    case Point(_=1, y=2):\n        pass\n", .expected = 0 },
    };

    for (cases) |case| {
        try std.testing.expectEqual(case.expected, try test_parse_diagnostics(case.source));
    }
}

test "barry_as_FLUFL switches inequality between diamond and bang-equal" {
    const cases = [_]struct { source: []const u8, expected: u32 }{
        .{ .source = "from __future__ import barry_as_FLUFL\nx = a <> b\n", .expected = 0 },
        .{
            .source = "from __future__ import (annotations, barry_as_FLUFL)\n" ++
                "x = 1 < a <> b <= 2\n",
            .expected = 0,
        },
        .{
            .source = "from __future__ import barry_as_FLUFL as b\nx = f\"{a <> b}\"\n",
            .expected = 0,
        },
        .{ .source = "from __future__ import barry_as_FLUFL\nx = a != b\n", .expected = 1 },
        .{
            .source = "from __future__ import barry_as_FLUFL\nx = f\"{a != b}\"\n",
            .expected = 1,
        },
        .{ .source = "from __future__ import barry_as_FLUFL\nx = a < > b\n", .expected = 1 },
        .{ .source = "x = a <> b\n", .expected = 1 },
        .{ .source = "from other import barry_as_FLUFL\nx = a <> b\n", .expected = 1 },
        .{ .source = "from other import barry_as_FLUFL\nx = a != b\n", .expected = 0 },
    };

    for (cases) |case| {
        try std.testing.expectEqual(case.expected, try test_parse_diagnostics(case.source));
    }
}

test "barry_as_FLUFL switches operators only from python 312 onward" {
    const diamond = "from __future__ import barry_as_FLUFL\nx = a <> b\n";
    const bang_equal = "from __future__ import barry_as_FLUFL\nx = a != b\n";

    for (std.enums.values(PythonVersion)) |version| {
        const diamond_expected: u32 = if (version.at_least(.py312)) 0 else 1;
        const bang_expected: u32 = if (version.at_least(.py312)) 1 else 0;

        try std.testing.expectEqual(
            diamond_expected,
            try test_parse_diagnostics_for(diamond, version),
        );
        try std.testing.expectEqual(
            bang_expected,
            try test_parse_diagnostics_for(bang_equal, version),
        );
    }
}

test "parser wires version-aware encoding and escape checks" {
    const codec_314 = "# coding: iso-8859-8-e\nx = 1\n";

    try std.testing.expectEqual(1, try test_parse_diagnostics_for(codec_314, .py313));
    try std.testing.expectEqual(0, try test_parse_diagnostics_for(codec_314, .py314));

    const tangut_plain = "x = '\\N{TANGUT IDEOGRAPH-17000}'\n";
    const tangut_format = "x = f'\\N{TANGUT IDEOGRAPH-17000}'\n";
    const zero_padded = "x = '\\N{CJK UNIFIED IDEOGRAPH-04E00}'\n";

    try std.testing.expectEqual(1, try test_parse_diagnostics_for(tangut_plain, .py312));
    try std.testing.expectEqual(0, try test_parse_diagnostics_for(tangut_plain, .py313));
    try std.testing.expectEqual(1, try test_parse_diagnostics_for(tangut_format, .py312));
    try std.testing.expectEqual(0, try test_parse_diagnostics_for(tangut_format, .py313));
    try std.testing.expectEqual(0, try test_parse_diagnostics_for(zero_padded, .py312));
    try std.testing.expectEqual(1, try test_parse_diagnostics_for(zero_padded, .py313));
}

test "parenthesized starred items unwrap directly to starred at python 38" {
    const gpa = std.testing.allocator;
    var out: Tokens = try .init(gpa, 256);
    defer out.deinit(gpa);

    var raw: ArrayType(Kind) = try .init(gpa, 256);
    defer raw.deinit(gpa);

    var events: Events = undefined;

    try events.init(gpa, 1024);
    defer events.deinit(gpa);

    var tree: Tree = try .init(gpa, .{ .diagnostic_count_max = 64, .node_count_max = 256 });
    defer tree.deinit(gpa);

    const parser = try gpa.create(Parser);
    defer gpa.destroy(parser);

    const cases = [_]struct { source: []const u8, parent: Kind }{
        .{ .source = "x = (*a)\n", .parent = .assign },
        .{ .source = "x = ((*a))\n", .parent = .assign },
        .{ .source = "(*a) = 1\n", .parent = .assign },
        .{ .source = "def f():\n    x: (*a)\n", .parent = .ann_assign },
        .{ .source = "x = ((*a) + 1)\n", .parent = .bin_op },
    };

    for (cases) |case| {
        out.clear();
        raw.clear();

        try lex(case.source, &out);
        try raw_of(Kind, out.slice(), &raw);

        const structure = parser.build_for(
            case.source,
            out.slice(),
            raw.const_slice(),
            &events,
            &tree,
            .py38,
        );

        try std.testing.expectEqual(Structure.complete, structure);
        try std.testing.expectEqual(0, tree.diagnostic_slice().len);

        tree.verify(Token, out.slice(), case.source);

        var found: ?u32 = null;

        for (0..tree.count()) |index| {
            if (tree.kind_at(@intCast(index)) == .starred) {
                found = @intCast(index);

                break;
            }
        }

        const starred = found.?;
        const parent = tree.parent_of(starred).?;

        try std.testing.expectEqual(case.parent, tree.kind_at(parent));
    }
}

test "a nesting past the statement bound stays too deep" {
    const gpa = std.testing.allocator;
    const level = "if a:\n @d\n";
    const level_count = (1 << 14) + 8;
    const source = try gpa.alloc(u8, level.len * level_count);
    defer gpa.free(source);

    for (0..level_count) |index| @memcpy(source[index * level.len ..][0..level.len], level);

    var out: Tokens = try .init(gpa, 1 << 18);
    defer out.deinit(gpa);

    var raw: ArrayType(Kind) = try .init(gpa, 1 << 18);
    defer raw.deinit(gpa);

    var events: Events = undefined;

    try events.init(gpa, 1 << 21);
    defer events.deinit(gpa);

    var tree: Tree = try .init(gpa, .{
        .diagnostic_count_max = 1 << 17,
        .node_count_max = 1 << 18,
    });

    defer tree.deinit(gpa);

    const parser = try gpa.create(Parser);
    defer gpa.destroy(parser);

    try lex(source, &out);
    try raw_of(Kind, out.slice(), &raw);

    const structure = parser.build(source, out.slice(), raw.const_slice(), &events, &tree);

    try std.testing.expectEqual(Structure.too_deep, structure);
    try std.testing.expectEqual(Structure.too_deep, events.outcome);
    try std.testing.expectEqual(Kind.module, tree.kind_at(0));
}

test "a dedent eaten by a stray decorator keeps the block open" {
    const gpa = std.testing.allocator;
    const source = "if a:\n @d\nb\n";
    var out: Tokens = try .init(gpa, 64);
    defer out.deinit(gpa);

    var raw: ArrayType(Kind) = try .init(gpa, 64);
    defer raw.deinit(gpa);

    var events: Events = undefined;

    try events.init(gpa, 256);
    defer events.deinit(gpa);

    var tree: Tree = try .init(gpa, .{ .diagnostic_count_max = 16, .node_count_max = 64 });
    defer tree.deinit(gpa);

    const parser = try gpa.create(Parser);
    defer gpa.destroy(parser);

    try lex(source, &out);
    try raw_of(Kind, out.slice(), &raw);

    const structure = parser.build(source, out.slice(), raw.const_slice(), &events, &tree);

    const expected = [_]Kind{
        .module,
        .@"if",
        .name_node,
        .block,
        .decorator,
        .name_node,
        .error_node,
        .expr,
        .name_node,
    };

    try std.testing.expectEqual(Structure.complete, structure);
    try std.testing.expectEqual(expected.len, tree.count());
    try std.testing.expectEqual(2, tree.diagnostic_slice().len);

    for (expected, 0..) |kind, index| {
        try std.testing.expectEqual(kind, tree.kind_at(@intCast(index)));
    }
}

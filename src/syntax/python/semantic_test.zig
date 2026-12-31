const std = @import("std");
const assert = std.debug.assert;
const AnnotationScratch = @import("semantic.zig").AnnotationScratch;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Binding = @import("semantic.zig").Semantic.Binding;
const BindingKind = @import("semantic.zig").BindingKind;
const CheckError = @import("check.zig").CheckError;
const CheckInput = @import("check.zig").Input;
const Completion = @import("check.zig").Completion;
const EventsType = @import("../tree.zig").EventsType;
const Fact = @import("../fact.zig").Fact;
const Index = @import("../../text.zig").line_index.LineIndex;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Reference = @import("semantic.zig").Semantic.Reference;
const Resolution = @import("../semantic.zig").Resolution;
const Semantic = @import("semantic.zig").Semantic;
const SemanticInput = @import("semantic.zig").SemanticInput;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../tree.zig").Structure;
const Suppressions = @import("../../lint.zig").suppress.Suppressions;
const Tables = @import("bind.zig").Tables;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const bind = @import("bind.zig").bind;
const chain_used = @import("semantic.zig").chain_used;
const check = @import("check.zig").check;
const raw_of = @import("../raw.zig").raw_of;
const corpus = @import("../../testing/corpus.zig");
const environment = @import("../../testing/environment.zig");
const export_slice = @import("semantic.zig").export_slice;
const exports_exact = @import("semantic.zig").exports_exact;
const floor = @import("../../testing/floor.zig");
const get = @import("semantic.zig").get;
const is_used = @import("semantic.zig").is_used;
const lex = @import("lex.zig").lex;
const oracle = @import("../../testing/oracle.zig");
const branch_slice = @import("semantic.zig").branch_slice;
const same_branch = @import("semantic.zig").same_branch;
const stripe = @import("../../testing/stripe.zig");
const tally_file = @import("../../testing/tally.zig");
const Events = EventsType(Kind);
const Row = oracle.Row;
const Tree = TreeType(Kind);

const AncestorQuery = struct {
    ancestor: u32,
    node: u32,
};

const BindingPair = struct {
    earlier: Binding,
    held: Binding,
};

const DifferingCounts = struct {
    compared: u32,
    count: u32,
};

const DifferingOutput = struct {
    shown: []const u8,
    text: []const u8,
};

const DivergeTarget = struct {
    name: []const u8,
    root: []const u8,
    source: []const u8,
};

const Fixture = struct {
    name: []u8,
    source: []u8,
};

const NameQuery = struct {
    name: []const u8,
    source: []const u8,
};

const RowComparison = struct {
    expected: []const Row,
    held: []const Row,
};

const SuppressionQuery = struct {
    code: []const u8,
    source: []const u8,
};

const Linter = struct {
    found: std.ArrayList(Row),
    machine: *Machine,
    suppressions: Suppressions,

    fn create(gpa: std.mem.Allocator) !Linter {
        const machine = try Machine.create(gpa);
        errdefer machine.destroy(gpa);

        var found = try std.ArrayList(Row).initCapacity(gpa, row_count_max);
        errdefer found.deinit(gpa);

        const suppressions = try Suppressions.init(gpa, .{
            .code_count_max = binding_count_max,
            .directive_count_max = binding_count_max,
        });

        assert(found.capacity >= row_count_max);
        assert(machine.semantic.count() == 0);

        return .{ .found = found, .machine = machine, .suppressions = suppressions };
    }

    fn destroy(linter: *Linter, gpa: std.mem.Allocator) void {
        assert(linter.found.capacity >= row_count_max);
        assert(linter.found.items.len <= linter.found.capacity);

        linter.suppressions.deinit(gpa);
        linter.found.deinit(gpa);
        linter.machine.destroy(gpa);
        linter.* = undefined;
    }

    fn run(linter: *Linter, source: []const u8) bool {
        assert(source.len <= source_bytes_max);

        return linter.run_with(source, false);
    }

    fn run_with(linter: *Linter, source: []const u8, package_init: bool) bool {
        const machine = linter.machine;

        assert(source.len <= source_bytes_max);

        if (!machine.run_with(source, package_init)) return false;

        assert(machine.lines.count() > 0);

        const comments = machine.comments.const_slice();
        const suppressions = &linter.suppressions;

        suppressions.scan(&.{
            .comments = comments,
            .file_prefixes = &file_prefixes,
            .index = &machine.lines,
            .source = source,
            .word = "noqa",
        }) catch |err| {
            switch (err) {
                error.CodesExhausted,
                error.DirectivesExhausted,
                error.RunsExhausted,
                => return false,
            }
        };

        suppressions.join(source, machine.tokens.slice(), &machine.lines) catch |err| {
            switch (err) {
                error.CodesExhausted,
                error.DirectivesExhausted,
                error.RunsExhausted,
                => return false,
            }
        };

        return true;
    }

    fn errored(linter: *const Linter) bool {
        assert(linter.machine.tree.count() <= node_count_max);
        assert(linter.machine.tree.diagnostic_slice().len <= diagnostic_count_max);

        return linter.machine.tree.diagnostic_slice().len > 0;
    }

    fn rows(linter: *Linter, source: []const u8) ![]const Row {
        assert(source.len <= std.math.maxInt(u32));

        linter.found.clearRetainingCapacity();

        try linter.unused_imports(source);
        try linter.redefinitions(source);
        try linter.undefined_rows(source);
        try linter.unused_variables(source);
        try linter.checked(source);

        var kept: usize = 0;

        for (linter.found.items) |row| {
            if (linter.suppressed(source, row)) continue;

            linter.found.items[kept] = row;
            kept += 1;
        }

        linter.found.shrinkRetainingCapacity(kept);
        Row.sort_slice(linter.found.items);

        assert(linter.found.items.len == kept);
        assert(kept <= row_count_max);

        return linter.found.items;
    }

    fn push(linter: *Linter, code: []const u8, offset: u32) !void {
        assert(offset < none);

        const line = linter.machine.lines.line_of(offset);
        const column = offset - linter.machine.lines.line_start(line) + 1;

        assert(code.len > 0);
        assert(linter.found.items.len <= linter.found.capacity);

        if (linter.found.items.len == linter.found.capacity) return error.Overflow;

        linter.found.appendAssumeCapacity(.{ .name = code, .offset = line + 1, .end = column });
    }

    fn suppressed(linter: *const Linter, source: []const u8, row: Row) bool {
        assert(row.offset >= 1);
        assert(row.name.len > 0);

        if (std.mem.eql(u8, row.name, "invalid-syntax")) return false;
        assert(source.len <= std.math.maxInt(u32));

        return linter.suppressions.matches(row.offset - 1, &.{
            .code = row.name,
            .source = source,
        }) != null;
    }

    fn suppressed_at(linter: *const Linter, query: *const SuppressionQuery, node: u32) bool {
        assert(query.source.len <= std.math.maxInt(u32));
        assert(node != none);

        const machine = linter.machine;
        const span = machine.tree.at(node).span(Token, machine.tokens.slice());
        const line = machine.lines.line_of(span.offset);

        assert(query.code.len > 0);

        return linter.suppressions.matches(line, &.{
            .code = query.code,
            .source = query.source,
        }) != null;
    }

    fn checked(linter: *Linter, source: []const u8) !void {
        const checks = linter.machine.checks.const_slice();

        assert(source.len <= std.math.maxInt(u32));
        assert(checks.len <= diagnostic_count_max);
        assert(linter.found.items.len <= row_count_max);

        var has_global_after_use = false;

        for (checks) |held| {
            switch (held.kind) {
                .global_after_use => {
                    has_global_after_use = true;

                    continue;
                },
                .nonlocal_and_global, .nonlocal_without_binding => {
                    const offset = linter.nonlocal_name_offset(held.span) orelse held.span.offset;

                    try linter.push(held.kind.code(), offset);

                    continue;
                },
                else => {},
            }

            try linter.push(held.kind.code(), held.span.offset);
        }

        if (has_global_after_use) try linter.global_after_use_rows(source);
    }

    fn nonlocal_name_offset(linter: *const Linter, span: Span) ?u32 {
        const semantic = &linter.machine.semantic;

        assert(span.length > 0);
        assert(semantic.count() <= binding_count_max);

        for (semantic.binding_slice()) |held| {
            if (held.kind != .nonlocal) continue;
            if (held.name.offset < span.offset) continue;
            if (held.name.end() > span.end()) continue;

            return held.name.offset;
        }

        return null;
    }

    fn global_after_use_rows(linter: *Linter, source: []const u8) !void {
        const semantic = &linter.machine.semantic;
        const references = semantic.reference_slice();

        assert(source.len <= std.math.maxInt(u32));
        assert(semantic.count() <= binding_count_max);

        for (semantic.binding_slice()) |held| {
            if (held.kind != .global) continue;

            const name = held.name.text(source);
            var previous: u32 = none;

            for (references) |reference| {
                if (reference.scope != held.scope) continue;
                if (reference.name.offset >= held.name.offset) continue;
                if (reference.name.offset == previous) continue;
                if (!std.mem.eql(u8, reference.name.text(source), name)) continue;

                previous = reference.name.offset;

                try linter.push("PLE0118", reference.name.offset);
            }
        }
    }

    fn unused_imports(linter: *Linter, source: []const u8) !void {
        assert(source.len <= std.math.maxInt(u32));

        const machine = linter.machine;
        const semantic = &machine.semantic;
        const scopes = semantic.scope_slice();

        assert(semantic.count() <= binding_count_max);
        assert(scopes.len >= 1);

        for (semantic.binding_slice(), 0..) |held, position| {
            const index: u32 = @intCast(position);

            switch (held.kind) {
                .import, .import_from, .submodule_import => {},
                else => continue,
            }

            if (held.extension.flags.redirected) continue;
            if (linter.import_read(index)) continue;
            if (linter.shadowed_plainly(index)) continue;
            if (held.extension.flags.export_assigned) continue;
            if (scopes[held.scope].kind == .class) continue;

            if (held.extension.declared != null) {
                if (held.scope != module_scope) continue;
            }

            const statement = machine.tree.at(held.node).parent;

            if (statement != none) {
                const query: SuppressionQuery = .{ .code = "F401", .source = source };
                if (linter.suppressed_at(&query, statement)) continue;
            }

            if (held.extension.flags.deleted) continue;
            if (held.extension.flags.alias) continue;
            if (linter.package_alias_used(source, held)) continue;

            try linter.push("F401", held.name.offset);
        }
    }

    fn plain_previous(linter: *const Linter, held: Binding) ?u32 {
        assert(held.name.length > 0);

        const semantic = &linter.machine.semantic;
        var index = held.name_previous;

        assert(semantic.count() <= binding_count_max);

        for (0..semantic.count() + 1) |_| {
            if (index == none) return null;

            const earlier = semantic.at(index);
            if (!earlier.extension.flags.redirected) return index;

            index = earlier.name_previous;
        }

        return null;
    }

    fn shadowed_plainly(linter: *const Linter, index: u32) bool {
        assert(index < none);

        const bindings = linter.machine.semantic.binding_slice();
        var current = index;

        assert(index < bindings.len);

        if (!bindings[index].extension.flags.shadowed) return false;

        for (0..bindings.len) |_| {
            const successor = successor_of(bindings, current) orelse return false;
            const later = bindings[successor];
            if (!later.extension.flags.redirected) return later.kind.binds();

            current = successor;
        }

        return false;
    }

    fn package_alias_used(linter: *const Linter, source: []const u8, held: Binding) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(held.name.length > 0);

        const machine = linter.machine;
        const name = held.name.text(source);
        const segments = machine.tables.segments.const_slice();

        assert(name.len > 0);
        assert(segments.len <= segment_count_max);

        if (held.kind != .submodule_import) return false;

        for (machine.tables.imports.const_slice()) |import| {
            const alias = import.alias.text(source);

            if (import.level != 0) continue;
            if (import.segment_count != 1) continue;
            if (std.mem.eql(u8, alias, name)) continue;
            if (import.segment_first >= segments.len) continue;
            if (!std.mem.eql(u8, segments[import.segment_first].text(source), name)) continue;

            const newest = machine.semantic.binding_newest(held.scope, &.{
                .name = alias,
                .source = source,
            });
            if (is_used(&machine.semantic, newest)) return true;
        }

        return false;
    }

    fn binds_a_lambda(linter: *const Linter, held: Binding) bool {
        const tree = &linter.machine.tree;

        assert(tree.count() <= node_count_max);
        assert(held.scope != none);

        if (held.kind != .assignment) return false;
        if (held.node == none) return false;

        const parent = tree.at(held.node).parent;
        if (parent == none) return false;

        var child = tree.at(parent).child_first;

        for (0..tree.count() + 1) |_| {
            if (child == none) return false;
            if (tree.kind_at(child) == .lambda) return true;

            child = tree.at(child).sibling_next;
        }

        return false;
    }

    fn reads_locals(linter: *const Linter, source: []const u8, scope: u32) bool {
        assert(source.len <= std.math.maxInt(u32));

        const references = linter.machine.semantic.reference_slice();

        assert(scope != none);
        assert(references.len <= reference_count_max);

        for (references) |reference| {
            if (reference.scope != scope) continue;
            if (std.mem.eql(u8, reference.name.text(source), "locals")) return true;
        }

        return false;
    }

    fn redefinitions(linter: *Linter, source: []const u8) !void {
        assert(source.len <= std.math.maxInt(u32));

        const machine = linter.machine;
        const semantic = &machine.semantic;

        assert(semantic.count() <= binding_count_max);
        assert(semantic.scope_slice().len >= 1);

        for (semantic.binding_slice()) |held| {
            if (held.name_previous == none) continue;
            if (held.node >= machine.tree.count()) continue;
            if (held.kind == .loop_variable) continue;
            if (held.extension.flags.redirected) continue;

            const previous = linter.plain_previous(held) orelse continue;
            const earlier = get(semantic, previous) orelse continue;
            const pair: BindingPair = .{ .earlier = earlier, .held = held };
            if (!linter.redefines(source, &pair)) continue;

            if (held.scope == module_scope) {
                const parent = machine.tree.at(held.node).parent;
                if (!linter.stands_at_module_level(parent)) continue;
            }

            if (is_used(semantic, previous)) continue;
            if (linter.read_between(source, &pair)) continue;

            if (dummy(held.name.text(source))) {
                if (!earlier.kind.imports()) continue;
            }

            if (!linter.same_statement_branch(&.{ .earlier = earlier, .held = held })) continue;
            if (earlier.extension.flags.overload) continue;
            if (held.extension.flags.overload) continue;

            try linter.push("F811", held.name.offset);
        }

        for (semantic.binding_slice()) |held| {
            const shadows_import = linter.shadows_an_import(source, held);

            if (!shadows_import) {
                const shadows_global = linter.shadows_a_global(source, held);
                if (!shadows_global) continue;
            }

            try linter.push("F811", held.name.offset);
        }
    }

    fn shadows_a_global(linter: *const Linter, source: []const u8, held: Binding) bool {
        assert(source.len <= std.math.maxInt(u32));

        const machine = linter.machine;
        const semantic = &machine.semantic;

        assert(held.scope != none);
        assert(semantic.count() <= binding_count_max);

        if (!definition(held.kind)) return false;
        if (held.scope != module_scope) return false;
        if (!linter.stands_at_module_level(machine.tree.at(held.node).parent)) return false;

        const name = held.name.text(source);

        for (semantic.binding_slice(), 0..) |global, position| {
            if (global.kind != .global) continue;
            if (!std.mem.eql(u8, global.name.text(source), name)) continue;
            if (is_used(semantic, @intCast(position))) continue;

            const hoist = linter.hoist_of(global) orelse continue;
            if (hoist <= held.name.offset) return true;
        }

        return false;
    }

    fn stands_at_module_level(linter: *const Linter, node: u32) bool {
        assert(node <= node_count_max);

        const tree = &linter.machine.tree;
        var held = node;

        assert(tree.count() <= node_count_max);
        assert(node == none or node < tree.count());

        for (0..tree.count() + 1) |_| {
            if (held == none) return true;

            switch (tree.kind_at(held)) {
                .async_function_def, .function_def, .lambda => return false,
                else => {},
            }

            held = tree.at(held).parent;
        }

        return false;
    }

    fn hoist_of(linter: *const Linter, global: Binding) ?u32 {
        const machine = linter.machine;
        const scopes = machine.semantic.scope_slice();

        assert(global.kind == .global);
        assert(scopes.len >= 1);

        if (global.scope >= scopes.len) return null;

        const owner = scopes[global.scope];
        if (owner.kind != .function) return null;
        if (!linter.eager_in(.{ .scope = owner.parent, .wanted = module_scope })) return null;
        return machine.tree.at(owner.node).span(Token, machine.tokens.slice()).offset;
    }

    fn shadows_an_import(linter: *const Linter, source: []const u8, held: Binding) bool {
        assert(source.len <= std.math.maxInt(u32));

        const semantic = &linter.machine.semantic;
        const scopes = semantic.scope_slice();

        assert(held.scope < scopes.len);
        assert(scopes.len <= scope_count_max);

        if (held.name_previous != none) return false;
        if (held.kind == .loop_variable) return false;
        if (scopes[held.scope].kind == .class) return false;

        const name = held.name.text(source);
        var scope = scopes[held.scope].parent;

        for (0..scopes.len + 1) |_| {
            if (scope == none) return false;

            if (semantic.binding_newest(scope, &.{ .name = name, .source = source })) |index| {
                const earlier = get(semantic, index) orelse return false;
                if (!earlier.kind.imports()) return false;
                if (earlier.extension.flags.export_assigned) return false;
                const earlier_checking = earlier.extension.flags.type_checking;
                if (earlier_checking != held.extension.flags.type_checking) return false;
                if (is_used(semantic, index)) return false;

                if (!linter.same_statement_branch(&.{ .earlier = earlier, .held = held })) {
                    return false;
                }

                const pair: BindingPair = .{ .earlier = earlier, .held = held };
                return linter.redefines(source, &pair);
            }

            scope = scopes[scope].parent;
        }

        return false;
    }

    fn read_between(linter: *const Linter, source: []const u8, pair: *const BindingPair) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(pair.earlier.name.length > 0);
        assert(pair.held.name.length > 0);

        const earlier = pair.earlier;
        const held = pair.held;
        const semantic = &linter.machine.semantic;
        const name = held.name.text(source);
        const point = linter.effect_of(held);

        assert(name.len > 0);
        assert(point >= held.name.offset);

        for (semantic.reference_slice()) |reference| {
            if (reference.context != .load) continue;
            if (reference.name.offset <= earlier.name.offset) continue;
            if (reference.name.offset >= point) continue;
            if (!std.mem.eql(u8, reference.name.text(source), name)) continue;

            const bound = switch (reference.resolution) {
                .bound => |index| index,
                else => continue,
            };

            const target = get(semantic, bound) orelse continue;
            if (target.scope != held.scope) continue;
            if (linter.eager_in(.{ .scope = reference.scope, .wanted = held.scope })) return true;
        }

        return false;
    }

    fn redefines(linter: *const Linter, source: []const u8, pair: *const BindingPair) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(pair.held.name.length > 0);
        assert(pair.earlier.name.length > 0);

        const earlier = pair.earlier;
        const held = pair.held;

        switch (held.kind) {
            .import, .import_from => if (earlier.kind == .submodule_import) {
                return linter.same_qualified(source, pair);
            },
            .submodule_import => switch (earlier.kind) {
                .import, .import_from, .submodule_import => {
                    return linter.same_qualified(source, pair);
                },
                else => {},
            },
            .annotation, .augmented, .deletion, .future_import, .global, .nonlocal => {
                return false;
            },
            else => {
                if (assigns(held.kind)) {
                    if (assigns(earlier.kind)) return false;
                }
            },
        }

        return switch (earlier.kind) {
            .class_definition, .function_definition, .import, .import_from => true,
            .augmented => false,
            else => assigns(earlier.kind),
        };
    }

    fn same_statement_branch(
        linter: *const Linter,
        options: *const struct { earlier: Binding, held: Binding },
    ) bool {
        assert(options.earlier.name.length > 0);
        assert(options.held.name.length > 0);

        const semantic = &linter.machine.semantic;
        const left = linter.statement_branch(options.earlier);
        const right = linter.statement_branch(options.held);

        return same_branch(semantic, .{ .left = left, .right = right });
    }

    fn statement_branch(linter: *const Linter, held: Binding) u32 {
        assert(held.name.length > 0);

        const tree = &linter.machine.tree;
        const branches = branch_slice(&linter.machine.semantic);
        const statement = linter.clause_statement(held) orelse return held.extension.branch;
        var branch = held.extension.branch;

        assert(branch < branches.len);

        for (0..branches.len) |_| {
            const record = branches[branch];
            if (record.node == none) return branch;
            if (!descends(tree, .{ .ancestor = statement, .node = record.node })) return branch;
            if (record.parent == none) return branch;

            branch = record.parent;
        }

        return branch;
    }

    fn clause_statement(linter: *const Linter, held: Binding) ?u32 {
        assert(held.name.length > 0);

        const tree = &linter.machine.tree;
        var node = held.node;

        switch (held.kind) {
            .except_variable, .match_capture => {},
            else => return null,
        }

        if (node >= tree.count()) return null;

        for (0..tree.count()) |_| {
            switch (tree.kind_at(node)) {
                .match, .@"try", .try_star => return node,
                else => {},
            }

            node = tree.at(node).parent;

            if (node == none) return null;
        }

        return null;
    }

    fn same_qualified(linter: *const Linter, source: []const u8, pair: *const BindingPair) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(pair.held.name.length > 0);
        assert(pair.earlier.name.length > 0);

        var left: [qualified_bytes_max]u8 = undefined;
        var right: [qualified_bytes_max]u8 = undefined;
        const mine = linter.qualified_of(source, pair.held, &left) orelse return false;
        const theirs = linter.qualified_of(source, pair.earlier, &right) orelse return false;

        return std.mem.eql(u8, mine, theirs);
    }

    fn qualified_of(
        linter: *const Linter,
        source: []const u8,
        held: Binding,
        buffer: *[qualified_bytes_max]u8,
    ) ?[]const u8 {
        assert(source.len <= std.math.maxInt(u32));

        const machine = linter.machine;
        const tree = &machine.tree;
        const raw = machine.raw.const_slice();
        const tokens = machine.tokens.slice();
        var length: u32 = 0;

        if (held.node >= tree.count()) return null;

        const alias = tree.at(held.node);
        const statement = alias.parent;
        if (statement == none) return null;

        if (tree.kind_at(statement) == .import_from) {
            const node = tree.at(statement);
            var inside = false;

            for (node.token_start..node.token_end) |position| {
                switch (raw[position]) {
                    .from_keyword => inside = true,
                    .import_keyword => break,
                    else => if (inside) {
                        length = written(buffer, length, tokens[position].text(source)) orelse
                            return null;
                    },
                }
            }

            length = written(buffer, length, ".") orelse return null;
        }

        for (alias.token_start..alias.token_end) |position| {
            if (raw[position] == .as_keyword) break;

            length = written(buffer, length, tokens[position].text(source)) orelse return null;
        }

        assert(length <= buffer.len);

        return buffer[0..length];
    }

    fn same_module_path(
        linter: *const Linter,
        source: []const u8,
        pair: *const BindingPair,
    ) bool {
        assert(pair.earlier.name.length > 0);
        assert(pair.held.name.length > 0);

        if (pair.earlier.kind != .submodule_import) return true;
        assert(source.len <= std.math.maxInt(u32));

        const left = linter.module_path(pair.earlier) orelse return false;
        const right = linter.module_path(pair.held) orelse return false;
        if (left.len != right.len) return false;

        for (left, right) |one, two| {
            if (!std.mem.eql(u8, one.text(source), two.text(source))) return false;
        }

        return true;
    }

    fn module_path(linter: *const Linter, held: Binding) ?[]const Span {
        const tables = &linter.machine.tables;
        const segments = tables.segments.const_slice();

        assert(held.name.length > 0);
        assert(segments.len <= segment_count_max);

        for (tables.imports.const_slice()) |import| {
            if (!std.meta.eql(import.alias, held.name)) continue;

            const end = import.segment_first + import.segment_count;
            if (end > segments.len) return null;
            return segments[import.segment_first..end];
        }

        return null;
    }

    fn effect_of(linter: *const Linter, held: Binding) u32 {
        const machine = linter.machine;

        assert(held.name.length > 0);
        assert(held.scope != none);

        if (held.kind != .class_definition) return held.name.offset;
        return machine.tree.at(held.node).span(Token, machine.tokens.slice()).end();
    }

    fn eager_in(linter: *const Linter, options: struct { scope: u32, wanted: u32 }) bool {
        assert(options.scope <= scope_count_max);

        const scopes = linter.machine.semantic.scope_slice();
        var held = options.scope;

        assert(options.wanted < scopes.len);
        assert(scopes.len <= scope_count_max);

        for (0..scopes.len + 1) |_| {
            if (held == options.wanted) return true;
            if (held >= scopes.len) return false;

            switch (scopes[held].kind) {
                .function, .lambda => return false,
                else => {},
            }

            held = scopes[held].parent;
        }

        return false;
    }

    fn undefined_rows(linter: *Linter, source: []const u8) !void {
        const semantic = &linter.machine.semantic;

        assert(semantic.reference_slice().len <= reference_count_max);
        assert(source.len <= source_bytes_max);

        for (semantic.reference_slice()) |held| {
            const deleted: ?Binding = switch (held.resolution) {
                .bound => |index| bound: {
                    if (held.context == .store) break :bound null;

                    const target = get(semantic, index) orelse break :bound null;

                    break :bound if (target.kind == .deletion) target else null;
                },
                else => null,
            };

            const gone = deleted != null or held.resolution == .unresolved;
            if (!gone) continue;
            if (linter.declared_global_above(source, held, deleted)) continue;
            if (linter.global_synthesized(source, held, deleted)) continue;
            if (linter.probed_for_a_name(source, held.node)) continue;
            if (linter.rebound_past_a_clause(held)) continue;

            try linter.push("F821", held.name.offset - held.extension.relocated_by);
        }
    }

    fn import_read(linter: *const Linter, index: u32) bool {
        assert(index < none);

        const semantic = &linter.machine.semantic;
        const scope = semantic.at(index).scope;
        var current = index;

        assert(index < semantic.count());
        assert(semantic.count() <= binding_count_max);

        for (0..semantic.count() + 1) |_| {
            const plain = current == index or !semantic.at(current).extension.flags.redirected;

            if (plain) {
                if (linter.read_directly(.{ .index = current, .scope = scope })) return true;
            }

            const shadowed = semantic.at(current).name_previous;
            if (shadowed == none) return false;
            if (semantic.at(shadowed).kind == .deletion) return false;

            current = shadowed;
        }

        return false;
    }

    fn read_directly(linter: *const Linter, options: struct { index: u32, scope: u32 }) bool {
        assert(options.index < none);

        const semantic = &linter.machine.semantic;
        var references = semantic.references_of(options.index);

        assert(options.index < semantic.count());
        assert(semantic.reference_count() <= reference_count_max);

        for (0..semantic.reference_count() + 1) |_| {
            const held = references.next() orelse return false;
            const declared_away = held.context == .delete and held.scope != options.scope;
            if (!declared_away) return true;
        }

        return false;
    }

    fn declared_global_above(
        linter: *const Linter,
        source: []const u8,
        held: Reference,
        deleted: ?Binding,
    ) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(held.name.length > 0);
        if (deleted) |binding| assert(binding.name.length > 0);

        const semantic = &linter.machine.semantic;
        const scopes = semantic.scope_slice();
        const name = held.name.text(source);
        var scope = held.scope;

        assert(name.len > 0);
        assert(held.scope < scopes.len);

        if (deleted) |target| {
            if (target.scope != 0) return false;
        }

        for (0..scopes.len + 1) |_| {
            if (scope >= scopes.len) return false;
            if (scopes[scope].kind == .module) return false;

            const looked = scope == held.scope or scopes[scope].kind != .class;

            if (looked) {
                if (semantic.binding_newest(scope, &.{ .name = name, .source = source })) |newest| {
                    if (semantic.at(newest).extension.declared == .global) return true;
                }
            }

            scope = scopes[scope].parent;
        }

        return false;
    }

    fn global_synthesized(
        linter: *const Linter,
        source: []const u8,
        held: Reference,
        deleted: ?Binding,
    ) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(held.name.length > 0);
        if (deleted) |binding| assert(binding.name.length > 0);

        const semantic = &linter.machine.semantic;
        const name = held.name.text(source);
        const deferred = linter.deferred_in(held.scope, true);

        assert(name.len > 0);
        assert(held.scope < semantic.scope_slice().len);

        if (held.context == .delete) {
            if (held.scope != 0) return false;
        }

        if (deleted) |target| {
            if (target.scope != 0) return false;
        }

        for (semantic.binding_slice()) |declaration| {
            if (declaration.kind != .global) continue;
            if (declaration.scope == 0) continue;
            if (!std.mem.eql(u8, declaration.name.text(source), name)) continue;
            if (linter.deferred_in(declaration.scope, false)) continue;

            const offset = declaration.name.offset;
            const ordered = deferred or offset < held.name.offset;

            if (ordered) {
                const fresh = if (deleted) |target| offset > target.name.offset else true;
                if (fresh) return true;
            }
        }

        return false;
    }

    fn deferred_in(linter: *const Linter, scope: u32, inclusive: bool) bool {
        assert(scope <= scope_count_max);

        const scopes = linter.machine.semantic.scope_slice();
        var held = if (inclusive) scope else scopes[scope].parent;

        assert(scope < scopes.len);
        assert(scopes.len <= scope_count_max);

        for (0..scopes.len + 1) |_| {
            if (held >= scopes.len) return false;

            switch (scopes[held].kind) {
                .function, .lambda => return true,
                else => {},
            }

            held = scopes[held].parent;
        }

        return false;
    }

    fn rebound_past_a_clause(linter: *const Linter, held: Reference) bool {
        assert(held.name.length > 0);

        const machine = linter.machine;

        const index = switch (held.resolution) {
            .bound => |bound| bound,
            else => return false,
        };

        assert(index < machine.semantic.count());

        const handler = linter.clause_of(index) orelse return false;
        const clause = get(&machine.semantic, handler) orelse return false;
        if (clause.name_previous == none) return false;

        const span = machine.tree.at(clause.node).span(Token, machine.tokens.slice());
        const outside = held.name.offset < span.offset or held.name.offset >= span.end();

        assert(span.end() >= span.offset);

        if (!outside) return false;
        return machine.tree.kind_at(clause.node) == .except_handler;
    }

    fn clause_of(linter: *const Linter, deletion: u32) ?u32 {
        assert(deletion < none);

        const semantic = &linter.machine.semantic;
        var index = deletion;

        assert(deletion < semantic.count());
        assert(semantic.count() <= binding_count_max);

        for (0..semantic.count() + 1) |_| {
            if (index == none) return null;

            const held = get(semantic, index) orelse return null;
            if (held.kind == .except_variable) return index;

            index = held.name_previous;
        }

        return null;
    }

    fn probed_for_a_name(linter: *const Linter, source: []const u8, node: u32) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(node != none);

        const tree = &linter.machine.tree;
        var child = node;
        var held = tree.at(node).parent;

        assert(tree.count() <= node_count_max);

        for (0..tree.count() + 1) |_| {
            if (held == none) return false;

            const kind = tree.kind_at(held);

            switch (kind) {
                .async_function_def, .function_def, .lambda => return false,
                else => {},
            }

            if (kind == .@"try") {
                if (tree.kind_at(child) == .block) {
                    if (linter.catches_a_name_error(source, held)) return true;
                }
            }

            child = held;
            held = tree.at(held).parent;
        }

        return false;
    }

    fn catches_a_name_error(linter: *const Linter, source: []const u8, node: u32) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(node != none);

        const tree = &linter.machine.tree;
        var child = tree.at(node).child_first;

        assert(tree.count() <= node_count_max);

        for (0..tree.count() + 1) |_| {
            if (child == none) return false;

            if (tree.kind_at(child) == .except_handler) {
                if (linter.names_a_name_error(source, child)) return true;
            }

            child = tree.at(child).sibling_next;
        }

        return false;
    }

    fn names_a_name_error(linter: *const Linter, source: []const u8, handler: u32) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(handler != none);

        const machine = linter.machine;
        const tree = &machine.tree;
        const held = tree.at(handler);
        var end = held.token_end;
        var child = held.child_first;

        assert(held.token_start <= held.token_end);

        for (0..tree.count() + 1) |_| {
            if (child == none) break;

            if (tree.kind_at(child) == .block) {
                end = tree.at(child).token_start;

                break;
            }

            child = tree.at(child).sibling_next;
        }

        const raw = machine.raw.const_slice();
        const tokens = machine.tokens.slice();

        for (held.token_start..@max(held.token_start, end)) |position| {
            if (position >= raw.len) return false;
            if (raw[position] != .identifier) continue;
            if (position >= tokens.len) return false;
            if (std.mem.eql(u8, tokens[position].text(source), "NameError")) return true;
        }

        return false;
    }

    fn unused_variables(linter: *Linter, source: []const u8) !void {
        assert(source.len <= std.math.maxInt(u32));

        const semantic = &linter.machine.semantic;
        const scopes = semantic.scope_slice();

        assert(semantic.count() <= binding_count_max);
        assert(scopes.len >= 1);

        for (semantic.binding_slice(), 0..) |held, position| {
            switch (held.kind) {
                .assignment, .except_variable, .named, .with_variable => {},
                else => continue,
            }

            if (linter.unpacking(held.node)) continue;

            const alone = held.kind == .except_variable;

            if (!alone) {
                if (held.extension.flags.shadowed) continue;

                switch (scopes[held.scope].kind) {
                    .function, .lambda => {},
                    else => continue,
                }
            }

            const name = held.name.text(source);
            if (dummy(name)) continue;

            if (!alone) {
                if (debugger_named(name)) continue;
            }

            if (linter.reads_locals(source, held.scope)) continue;

            const dropped = held.extension.flags.deleted and !alone;
            const index: u32 = @intCast(position);

            const used = if (alone)
                is_used(semantic, index) or linter.read_in_the_clause(source, held)
            else
                chain_used(semantic, source, index);

            if (used) continue;
            if (dropped) continue;
            if (linter.declared_nonlocal(source, held)) continue;

            try linter.push("F841", held.name.offset);
        }
    }

    fn read_in_the_clause(linter: *const Linter, source: []const u8, held: Binding) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(held.name.length > 0);

        const machine = linter.machine;
        const name = held.name.text(source);
        const span = machine.tree.at(held.node).span(Token, machine.tokens.slice());

        assert(name.len > 0);
        assert(span.end() >= span.offset);

        for (machine.semantic.reference_slice()) |reference| {
            if (reference.context != .load) continue;
            if (reference.name.offset < span.offset) continue;
            if (reference.name.offset >= span.end()) continue;
            if (std.mem.eql(u8, reference.name.text(source), name)) return true;
        }

        return false;
    }

    fn declared_nonlocal(linter: *const Linter, source: []const u8, held: Binding) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(held.name.length > 0);

        const semantic = &linter.machine.semantic;
        const name = held.name.text(source);

        assert(name.len > 0);
        assert(semantic.count() <= binding_count_max);

        for (semantic.binding_slice()) |declaration| {
            if (declaration.kind != .nonlocal) continue;
            if (!std.mem.eql(u8, declaration.name.text(source), name)) continue;
            if (!linter.within(.{ .ancestor = held.scope, .scope = declaration.scope })) continue;

            const query: NameQuery = .{ .name = name, .source = source };
            if (linter.reaches_a_binding(declaration, &query)) return true;
        }

        return false;
    }

    fn reaches_a_binding(
        linter: *const Linter,
        declaration: Binding,
        query: *const NameQuery,
    ) bool {
        assert(query.source.len <= std.math.maxInt(u32));

        const semantic = &linter.machine.semantic;
        const scopes = semantic.scope_slice();

        assert(query.name.len > 0);
        assert(scopes.len <= scope_count_max);

        if (declaration.scope >= scopes.len) return false;

        var scope = scopes[declaration.scope].parent;

        for (0..scopes.len + 1) |_| {
            if (scope >= scopes.len) return false;

            const named = scopes[scope];

            if (named.kind == .function) {
                const newest = semantic.binding_newest(scope, &.{
                    .name = query.name,
                    .source = query.source,
                });
                if (newest != null) return true;
            }

            scope = named.parent;
        }

        return false;
    }

    fn within(linter: *const Linter, options: struct { ancestor: u32, scope: u32 }) bool {
        assert(options.scope <= scope_count_max);

        const scopes = linter.machine.semantic.scope_slice();
        var held = options.scope;

        assert(options.ancestor < scopes.len);
        assert(scopes.len <= scope_count_max);

        for (0..scopes.len + 1) |_| {
            if (held == options.ancestor) return true;
            if (held >= scopes.len) return false;

            held = scopes[held].parent;
        }

        return false;
    }

    fn unpacking(linter: *const Linter, node: u32) bool {
        assert(node <= node_count_max);

        const tree = &linter.machine.tree;
        const statement = linter.statement_of(node) orelse return false;

        assert(node != none);

        assert(statement != node);

        return switch (tree.kind_at(statement)) {
            .assign => linter.assign_unpacks(.{ .node = node, .statement = statement }),
            .async_with, .with => linter.with_unpacks(.{ .node = node, .statement = statement }),
            else => false,
        };
    }

    fn statement_of(linter: *const Linter, node: u32) ?u32 {
        assert(node != none);

        const tree = &linter.machine.tree;
        var held = node;

        assert(tree.count() <= node_count_max);

        for (0..tree.count() + 1) |_| {
            const parent = tree.at(held).parent;
            if (parent == none) return null;

            switch (tree.kind_at(parent)) {
                .block, .module => return if (held == node) null else held,
                else => {},
            }

            held = parent;
        }

        return null;
    }

    fn assign_unpacks(linter: *const Linter, options: struct { node: u32, statement: u32 }) bool {
        assert(options.statement < none);
        assert(options.node <= node_count_max);

        const tree = &linter.machine.tree;
        const value = linter.child_last(options.statement) orelse return false;
        var targets_displayed = true;
        var child_displayed = false;
        var target = tree.at(options.statement).child_first;

        assert(tree.kind_at(options.statement) == .assign);
        assert(value != none);

        for (0..tree.count() + 1) |_| {
            if (target == none) break;
            if (target == value) break;

            const displayed = displays(tree.kind_at(linter.unwrapped(target)));

            targets_displayed = targets_displayed and displayed;

            if (displayed) {
                if (linter.encloses(.{ .ancestor = target, .node = options.node })) {
                    child_displayed = true;
                }
            }

            target = tree.at(target).sibling_next;
        }

        const in_display = targets_displayed or child_displayed;

        if (in_display) {
            const value_displayed = displays(tree.kind_at(linter.unwrapped(value)));
            if (!value_displayed) return true;
            return !targets_displayed;
        }

        return false;
    }

    fn with_unpacks(linter: *const Linter, options: struct { node: u32, statement: u32 }) bool {
        assert(options.statement < none);

        const tree = &linter.machine.tree;
        var item = tree.at(options.statement).child_first;

        assert(options.node != none);
        assert(tree.count() <= node_count_max);

        for (0..tree.count() + 1) |_| {
            if (item == none) return false;

            if (tree.kind_at(item) == .with_item) {
                const context = tree.at(item).child_first;
                const target = if (context == none) none else tree.at(context).sibling_next;

                if (target != none) {
                    const tupled = tree.kind_at(linter.unwrapped(target)) == .tuple;

                    const enclosed = tupled and
                        linter.encloses(.{ .ancestor = target, .node = options.node });

                    if (enclosed) return true;
                }
            }

            item = tree.at(item).sibling_next;
        }

        return false;
    }

    fn unwrapped(linter: *const Linter, node: u32) u32 {
        assert(node != none);

        const tree = &linter.machine.tree;
        var held = node;

        assert(tree.count() <= node_count_max);

        for (0..tree.count() + 1) |_| {
            if (tree.kind_at(held) != .parenthesized) return held;

            const inner = tree.at(held).child_first;
            if (inner == none) return held;

            held = inner;
        }

        return held;
    }

    fn encloses(linter: *const Linter, options: struct { ancestor: u32, node: u32 }) bool {
        assert(options.node != none);

        const tree = &linter.machine.tree;
        var held = options.node;

        assert(options.ancestor != none);

        for (0..tree.count() + 1) |_| {
            if (held == options.ancestor) return true;
            if (held == none) return false;

            held = tree.at(held).parent;
        }

        return false;
    }

    fn child_last(linter: *const Linter, node: u32) ?u32 {
        assert(node != none);

        const tree = &linter.machine.tree;
        var child = tree.at(node).child_first;
        var last: ?u32 = null;

        assert(tree.count() <= node_count_max);

        for (0..tree.count() + 1) |_| {
            if (child == none) return last;

            last = child;
            child = tree.at(child).sibling_next;
        }

        return last;
    }
};

const Report = struct {
    line: u32,
    name: []const u8,
};

fn displays(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .list, .set, .tuple => true,
        else => false,
    };

    if (result) assert(kind.is_node());

    return result;
}

const Machine = struct {
    annotations: AnnotationScratch,
    checks: ArrayType(CheckError),
    comments: ArrayType(Span),
    events: Events,
    lines: Index,
    names: ArrayType(Span),
    parser: Parser,
    raw: ArrayType(Kind),
    semantic: Semantic,
    tables: Tables,
    tokens: Tokens,
    tree: Tree,

    fn analyze(machine: *Machine, source: []const u8, package_init: bool) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(machine.tokens.count() == machine.raw.count());

        const semantic_input: SemanticInput = .{
            .builtins = &.{},
            .mangling = false,
            .package_init = package_init,
            .raw = machine.raw.const_slice(),
            .scoping = .flow,
            .source = source,
            .tokens = machine.tokens.slice(),
            .tree = &machine.tree,
            .version = .py310,
        };

        const built = machine.semantic.build(&semantic_input, &machine.annotations);
        if (built != Structure.complete) return false;

        const check_input: CheckInput = .{
            .raw = machine.raw.const_slice(),
            .semantic = &machine.semantic,
            .source = source,
            .tokens = machine.tokens.slice(),
            .tree = &machine.tree,
            .version = .py314,
        };

        const completion = check(&check_input, &machine.checks, &machine.names);

        return completion == Completion.complete;
    }

    fn comments_gather(machine: *Machine) bool {
        machine.comments.clear();

        assert(machine.comments.empty());
        assert(machine.comments.capacity() == token_count_max);

        for (machine.tokens.slice()) |token| {
            if (token.kind != .comment) continue;
            if (machine.comments.full()) return false;

            machine.comments.push(token.span());
        }

        return true;
    }

    fn create(gpa: std.mem.Allocator) !*Machine {
        const machine = try gpa.create(Machine);
        errdefer gpa.destroy(machine);

        try machine.annotations.init(gpa, &.{
            .node_count_max = annotation_count_max,
            .token_count_max = annotation_count_max,
            .tree_node_count_max = node_count_max,
        });

        errdefer machine.annotations.deinit(gpa);

        machine.checks = try .init(gpa, diagnostic_count_max);
        errdefer machine.checks.deinit(gpa);

        machine.comments = try .init(gpa, token_count_max);
        errdefer machine.comments.deinit(gpa);

        try machine.events.init(gpa, event_count_max);
        errdefer machine.events.deinit(gpa);

        machine.lines = try .init(gpa, line_count_max);
        errdefer machine.lines.deinit(gpa);

        machine.names = try .init(gpa, binding_count_max);
        errdefer machine.names.deinit(gpa);

        machine.raw = try .init(gpa, token_count_max);
        errdefer machine.raw.deinit(gpa);

        try machine.semantic.init(gpa, &.{
            .binding_count_max = binding_count_max,
            .fact_count_max = fact_count_max,
            .reference_count_max = reference_count_max,
            .scope_count_max = scope_count_max,
        });

        errdefer machine.semantic.deinit(gpa);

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

        assert(machine.raw.capacity() == token_count_max);
        assert(machine.semantic.count() == 0);

        return machine;
    }

    fn destroy(machine: *Machine, gpa: std.mem.Allocator) void {
        assert(machine.raw.capacity() == token_count_max);
        assert(machine.comments.capacity() == token_count_max);

        machine.tree.deinit(gpa);
        machine.tokens.deinit(gpa);
        machine.tables.deinit(gpa);
        machine.semantic.deinit(gpa);
        machine.raw.deinit(gpa);
        machine.names.deinit(gpa);
        machine.lines.deinit(gpa);
        machine.events.deinit(gpa);
        machine.comments.deinit(gpa);
        machine.checks.deinit(gpa);
        machine.annotations.deinit(gpa);
        gpa.destroy(machine);
    }

    fn run(machine: *Machine, source: []const u8) bool {
        assert(source.len <= std.math.maxInt(u32));

        return machine.run_with(source, false);
    }

    fn run_with(machine: *Machine, source: []const u8, package_init: bool) bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(machine.tokens.count() <= token_count_max);

        machine.tokens.clear();

        lex(source, &machine.tokens) catch |err| switch (err) {
            error.Truncated => return false,
        };

        raw_of(Kind, machine.tokens.slice(), &machine.raw) catch |err| switch (err) {
            error.Truncated => return false,
        };

        const structure = machine.parser.build(
            source,
            machine.tokens.slice(),
            machine.raw.const_slice(),
            &machine.events,
            &machine.tree,
        );

        if (structure != Structure.complete) return false;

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

        machine.lines.build(source) catch |err| switch (err) {
            error.Truncated => return false,
        };

        if (!machine.comments_gather()) return false;
        return machine.analyze(source, package_init);
    }
};

fn is_package_init(path: []const u8) bool {
    assert(path.len <= std.math.maxInt(u32));

    var start: usize = 0;

    for (path, 0..) |byte, index| {
        switch (byte) {
            '/', '\\' => start = index + 1,
            else => {},
        }
    }

    const base = path[start..];

    assert(base.len <= path.len);

    return std.mem.eql(u8, base, "__init__.py") or std.mem.eql(u8, base, "__init__.pyi");
}

const ResidueWorker = struct {
    gpa: std.mem.Allocator,
    linter: Linter,
    shared: *const Shared,

    pub const Item = corpus.File;
    pub const Shared = struct { carried: *const oracle.Residue, golden_root: []const u8 };
    pub const Tally = struct { named: u32 };
    pub const weight = corpus.File.weight;

    pub fn init(worker: *ResidueWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(shared.golden_root.len > 0);

        worker.gpa = gpa;
        worker.shared = shared;
        worker.linter = try Linter.create(gpa);

        assert(worker.linter.found.items.len == 0);
    }

    pub fn deinit(worker: *ResidueWorker, gpa: std.mem.Allocator) void {
        assert(worker.shared.golden_root.len > 0);

        worker.linter.destroy(gpa);
        worker.* = undefined;
    }

    pub fn visit(worker: *ResidueWorker, file: *const corpus.File, tally: *Tally) !void {
        const shared = worker.shared;

        assert(file.name.len > 0);
        assert(shared.golden_root.len > 0);

        if (!shared.carried.contains(file.name)) return;

        tally.named += 1;

        const target: DivergeTarget = .{
            .name = file.name,
            .root = shared.golden_root,
            .source = file.source,
        };

        const diverged = try diverges(worker.gpa, &worker.linter, &target);

        try require(diverged, "{s} matches its corpus golden and needs no residue row", .{
            file.name,
        });
    }
};

const RuffWorker = struct {
    gpa: std.mem.Allocator,
    linter: Linter,
    shared: *const Shared,

    pub const Item = corpus.File;
    pub const Shared = struct { carried: *const oracle.Residue, golden_root: []const u8 };
    pub const Tally = struct { compared: u32, differing: u32 };
    pub const weight = corpus.File.weight;

    pub fn init(worker: *RuffWorker, gpa: std.mem.Allocator, shared: *const Shared) !void {
        assert(shared.golden_root.len > 0);

        worker.gpa = gpa;
        worker.shared = shared;
        worker.linter = try Linter.create(gpa);

        assert(worker.linter.found.items.len == 0);
    }

    pub fn deinit(worker: *RuffWorker, gpa: std.mem.Allocator) void {
        assert(worker.shared.golden_root.len > 0);

        worker.linter.destroy(gpa);
        worker.* = undefined;
    }

    pub fn visit(worker: *RuffWorker, file: *const corpus.File, tally: *Tally) !void {
        const shared = worker.shared;
        const gpa = worker.gpa;

        assert(file.name.len > 0);
        assert(shared.golden_root.len > 0);

        if (shared.carried.contains(file.name)) return;

        var golden: oracle.Golden = undefined;
        if (!try oracle.golden(
            gpa,
            &.{
                .name = file.name,
                .root = shared.golden_root,
            },
            &golden,
        )) return;

        defer golden.deinit(gpa);

        if (!worker.linter.run_with(file.source, is_package_init(file.name))) {
            tally.differing += 1;

            return;
        }

        if (worker.linter.errored()) return;

        const rows = try worker.linter.rows(file.source);

        Row.sort_slice(golden.ast.items);
        tally.compared += 1;

        if (rows_equal(&.{ .expected = golden.ast.items, .held = rows })) {
            try tally_file.agree(&.{
                .name = file.name,
                .suite = "semantic_python",
                .test_name = "ruff",
            });

            return;
        }

        tally.differing += 1;
    }
};

const annotation_count_max: u32 = 1 << 8;
const binding_count_max: u32 = 1 << 16;

const debugger_names = [_][]const u8{
    "__debuggerskip__",
    "__traceback_info__",
    "__traceback_supplement__",
    "__tracebackhide__",
};

const diagnostic_count_max: u32 = 1 << 10;
const every_category = [_][]const u8{ "check", "model", "not-python", "ruff" };
const event_count_max: u32 = 1 << 21;
const fact_count_max: u32 = 1 << 16;
const file_count_max: u32 = 1 << 20;
const file_prefixes = [_][]const u8{ "flake8:", "ruff:" };
const fixture_root = "tests/fixtures/python-semantic";
const line_count_max: u32 = 1 << 16;
const module_scope: u32 = 0;
const node_count_max: u32 = 1 << 19;
const none: u32 = std.math.maxInt(u32);
const qualified_bytes_max: u32 = 1 << 8;
const reference_count_max: u32 = 1 << 18;
const report_count_max: u32 = 3;
const report_line_count_max: u32 = 24;
const residue_name = "residue-semantic.json";
const row_count_max: u32 = binding_count_max * 2 + reference_count_max + diagnostic_count_max;
const ruff_fixture_root = "tests/fixtures/golden-ruff";
const scope_count_max: u32 = 1 << 12;
const segment_count_max: u32 = 1 << 14;
const source_bytes_max: u32 = 1 << 26;
const token_count_max: u32 = 1 << 19;

fn collect(gpa: std.mem.Allocator, root: []const u8, found: *std.ArrayList(Fixture)) !void {
    const io = std.testing.io;

    assert(root.len > 0);
    assert(found.items.len == 0);

    var directory = std.Io.Dir.cwd().openDir(io, root, .{ .iterate = true }) catch |err| {
        switch (err) {
            error.FileNotFound => return,
            else => return err,
        }
    };

    defer directory.close(io);

    var walker = try corpus.Walker.init(gpa, directory);
    defer walker.deinit();

    var walked: u32 = 0;

    while (try walker.advance(io)) : (walked += 1) {
        assert(walked < file_count_max);

        const entry = walker.entry;
        if (!std.mem.eql(u8, std.Io.Dir.path.extension(entry.basename), ".py")) continue;

        const limit: std.Io.Limit = .limited(source_bytes_max);
        const read = entry.dir.readFileAlloc(io, entry.basename, gpa, limit);

        const source = read catch |err| switch (err) {
            error.AccessDenied, error.FileNotFound, error.IsDir, error.StreamTooLong => continue,
            else => return err,
        };

        errdefer gpa.free(source);

        const name = try gpa.dupe(u8, entry.path);
        errdefer gpa.free(name);

        std.mem.replaceScalar(u8, name, '\\', '/');

        try found.append(gpa, .{ .name = name, .source = source });
    }
}

fn fixture_free(gpa: std.mem.Allocator, fixture: *const Fixture) void {
    assert(fixture.name.len > 0);
    assert(fixture.source.len <= source_bytes_max);

    gpa.free(fixture.name);
    gpa.free(fixture.source);
}

fn fixture_less_than(context: void, left: Fixture, right: Fixture) bool {
    _ = context;

    assert(left.name.len > 0);
    assert(right.name.len > 0);

    return std.mem.order(u8, left.name, right.name) == .lt;
}

fn fixtures(gpa: std.mem.Allocator) !std.ArrayList(Fixture) {
    var found: std.ArrayList(Fixture) = .empty;
    errdefer fixtures_free(gpa, &found);

    try collect(gpa, fixture_root, &found);
    std.mem.sort(Fixture, found.items, {}, fixture_less_than);

    assert(found.items.len <= file_count_max);
    if (found.items.len > 1) assert(fixture_less_than({}, found.items[0], found.items[1]));

    return found;
}

fn fixtures_free(gpa: std.mem.Allocator, found: *std.ArrayList(Fixture)) void {
    assert(found.items.len <= found.capacity);
    assert(found.items.len <= file_count_max);

    for (found.items) |*fixture| fixture_free(gpa, fixture);

    found.deinit(gpa);
    found.* = undefined;
}

fn total_expect(machine: *const Machine, name: []const u8) !void {
    const scope_count = machine.semantic.scope_slice().len;

    assert(name.len > 0);
    assert(machine.semantic.binding_slice().len <= binding_count_max);

    for (machine.semantic.reference_slice()) |held| {
        if (held.scope >= scope_count) {
            std.debug.print("{s}: a reference names a scope out of bounds\n", .{name});

            return error.TestUnexpectedResult;
        }
    }

    for (machine.semantic.binding_slice()) |held| {
        if (held.scope >= scope_count) {
            std.debug.print("{s}: a binding names a scope out of bounds\n", .{name});

            return error.TestUnexpectedResult;
        }

        const chained = held.name_previous == none or
            get(&machine.semantic, held.name_previous) != null;

        if (!chained) {
            std.debug.print("{s}: a binding chains to nothing\n", .{name});

            return error.TestUnexpectedResult;
        }
    }
}

fn assigns(kind: BindingKind) bool {
    if (kind == .import) return false;

    return switch (kind) {
        .assignment,
        .augmented,
        .comprehension_variable,
        .match_capture,
        .named,
        .type_alias,
        => true,
        else => false,
    };
}

fn definition(kind: BindingKind) bool {
    if (kind == .assignment) return false;

    return switch (kind) {
        .class_definition, .function_definition, .import, .import_from => true,
        else => false,
    };
}

fn descends(tree: *const Tree, query: AncestorQuery) bool {
    assert(query.node <= node_count_max);

    var held = query.node;

    assert(query.ancestor < tree.count());

    for (0..tree.count()) |_| {
        if (held == query.ancestor) return true;
        if (held == none) return false;
        if (held < query.ancestor) return false;

        held = tree.at(held).parent;
    }

    return false;
}

fn debugger_named(name: []const u8) bool {
    assert(name.len > 0);

    for (debugger_names) |held| {
        if (std.mem.eql(u8, held, name)) return true;
    }

    return false;
}

fn dummy(name: []const u8) bool {
    assert(name.len > 0);

    if (name[0] != '_') return false;
    if (std.mem.findNone(u8, name, "_") == null) return true;

    for (name) |byte| {
        if (!std.ascii.isAlphanumeric(byte)) {
            if (byte != '_') return false;
        }
    }

    return std.ascii.isAlphanumeric(name[name.len - 1]);
}

fn imports(kind: BindingKind) bool {
    if (kind == .assignment) return false;

    return switch (kind) {
        .import, .import_from, .submodule_import => true,
        else => false,
    };
}

fn successor_of(bindings: []const Binding, index: u32) ?u32 {
    assert(index < bindings.len);

    for (bindings[index + 1 ..], index + 1..) |later, position| {
        if (later.name_previous == index) {
            assert(position < std.math.maxInt(u32));

            return @intCast(position);
        }
    }

    return null;
}

fn written(buffer: *[qualified_bytes_max]u8, length: u32, text: []const u8) ?u32 {
    assert(length <= buffer.len);
    assert(text.len <= std.math.maxInt(u32));

    if (length + text.len > buffer.len) return null;

    @memcpy(buffer[length..][0..text.len], text);

    const returned = length + @as(u32, @intCast(text.len));

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn differing_fail(
    gpa: std.mem.Allocator,
    files: []const corpus.File,
    shared: *const RuffWorker.Shared,
    compared: u32,
) !void {
    var linter = try Linter.create(gpa);
    defer linter.destroy(gpa);

    var lines: std.ArrayList(u8) = .empty;
    defer lines.deinit(gpa);

    var count: u32 = 0;
    var shown_end: usize = 0;

    assert(files.len <= file_count_max);
    assert(compared <= files.len);

    for (files) |file| {
        if (shared.carried.contains(file.name)) continue;

        var golden: oracle.Golden = undefined;
        if (!try oracle.golden(
            gpa,
            &.{
                .name = file.name,
                .root = shared.golden_root,
            },
            &golden,
        )) continue;

        defer golden.deinit(gpa);

        if (linter.run_with(file.source, is_package_init(file.name))) {
            if (linter.errored()) continue;

            const rows = try linter.rows(file.source);

            Row.sort_slice(golden.ast.items);

            const comparison: RowComparison = .{ .expected = golden.ast.items, .held = rows };
            if (rows_equal(&comparison)) continue;

            try report(gpa, &lines, file.name, &comparison);
        } else {
            try lines.print(gpa, "{s}: the model overran\n", .{file.name});
        }

        count += 1;

        if (count <= report_count_max) shown_end = lines.items.len;
    }

    const output: DifferingOutput = .{ .shown = lines.items[0..shown_end], .text = lines.items };

    try differing_write(&output, .{ .compared = compared, .count = count });
}

fn differing_write(output: *const DifferingOutput, counts: DifferingCounts) !void {
    assert(output.shown.len <= output.text.len);
    assert(output.text.len >= output.shown.len);
    assert(counts.count < none);
    assert(counts.compared < none);

    var path_bytes: [environment.value_bytes_max]u8 = undefined;

    if (environment.get("SCYLLA_REPORT", &path_bytes)) |path| {
        try std.Io.Dir.cwd().writeFile(std.testing.io, .{
            .data = output.text,
            .sub_path = path,
        });
    }

    std.debug.print(
        "{d} of {d} corpus files differ\n{s}",
        .{ counts.count, counts.compared, output.shown },
    );

    return error.TestUnexpectedResult;
}

fn diverges(
    gpa: std.mem.Allocator,
    linter: *Linter,
    target: *const DivergeTarget,
) !bool {
    var golden: oracle.Golden = undefined;

    assert(target.root.len > 0);
    assert(target.name.len > 0);

    if (!try oracle.golden(
        gpa,
        &.{
            .name = target.name,
            .root = target.root,
        },
        &golden,
    )) return true;

    defer golden.deinit(gpa);

    if (golden.broken) return true;
    if (!linter.run_with(target.source, is_package_init(target.name))) return true;

    const rows = try linter.rows(target.source);

    Row.sort_slice(golden.ast.items);

    return !rows_equal(&.{ .expected = golden.ast.items, .held = rows });
}

fn golden_required(
    gpa: std.mem.Allocator,
    fixture: *const Fixture,
    golden: *oracle.Golden,
) !void {
    assert(fixture.name.len > 0);
    assert(fixture.source.len <= source_bytes_max);

    const found = try oracle.golden(
        gpa,
        &.{
            .name = fixture.name,
            .root = ruff_fixture_root,
        },
        golden,
    );

    try require(found, "{s} has no golden", .{fixture.name});
}

fn rows_equal(rows: *const RowComparison) bool {
    assert(rows.held.len <= row_count_max);
    assert(rows.expected.len <= std.math.maxInt(u32));

    if (rows.held.len != rows.expected.len) return false;

    for (rows.held, rows.expected) |mine, theirs| {
        if (Row.order(.{ .left = &mine, .right = &theirs }) != .eq) return false;
    }

    return true;
}

fn report(
    gpa: std.mem.Allocator,
    lines: *std.ArrayList(u8),
    name: []const u8,
    rows: *const RowComparison,
) !void {
    assert(rows.expected.len <= std.math.maxInt(u32));

    const expected = rows.expected;
    const held = rows.held;
    var shown: u32 = 0;
    var mine: usize = 0;
    var theirs: usize = 0;

    assert(name.len > 0);
    assert(held.len <= row_count_max);

    try lines.print(gpa, "{s}: the rows differ\n", .{name});

    for (0..held.len + expected.len + 1) |_| {
        if (shown >= report_line_count_max) break;

        if (mine >= held.len) {
            if (theirs >= expected.len) break;
        }

        const extra = theirs >= expected.len or
            (mine < held.len and Row.less_than({}, &held[mine], &expected[theirs]));

        if (extra) {
            const row = held[mine];

            try lines.print(gpa, "  extra   {s} {d} {d}\n", .{ row.name, row.offset, row.end });
            mine += 1;
            shown += 1;

            continue;
        }

        const missing = mine >= held.len or Row.less_than({}, &expected[theirs], &held[mine]);

        if (missing) {
            const row = expected[theirs];

            try lines.print(gpa, "  missing {s} {d} {d}\n", .{ row.name, row.offset, row.end });
            theirs += 1;
            shown += 1;

            continue;
        }

        mine += 1;
        theirs += 1;
    }
}

fn selected(basename: []const u8) bool {
    assert(basename.len > 0);
    assert(basename.len <= std.Io.Dir.max_name_bytes);

    return std.mem.eql(u8, std.Io.Dir.path.extension(basename), ".py");
}

fn carried_by(found: []const Fixture, name: []const u8) bool {
    assert(name.len > 0);
    assert(found.len <= file_count_max);

    for (found) |fixture| {
        if (std.mem.eql(u8, fixture.name, name)) return true;
    }

    return false;
}

fn filed(files: []const corpus.File, name: []const u8) bool {
    assert(name.len > 0);
    assert(files.len <= file_count_max);

    const probe: corpus.File = .{ .name = name, .source = "" };
    return std.sort.binarySearch(corpus.File, files, probe, file_order) != null;
}

fn file_order(probe: corpus.File, file: corpus.File) std.math.Order {
    assert(probe.name.len > 0);
    assert(file.name.len > 0);

    return std.mem.order(u8, probe.name, file.name);
}

fn require(condition: bool, comptime format: []const u8, arguments: anytype) !void {
    comptime assert(format.len > 0);
    comptime assert(@typeInfo(@TypeOf(arguments)) == .@"struct");

    if (condition) return;

    std.debug.print(format ++ "\n", arguments);

    return error.TestUnexpectedResult;
}

test "the model is total over the fixtures" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    for (found.items) |fixture| {
        if (!machine.run_with(fixture.source, is_package_init(fixture.name))) {
            std.debug.print("{s} overran\n", .{fixture.name});

            return error.TestUnexpectedResult;
        }

        try total_expect(machine, fixture.name);
    }
}

test "every fixture reports the rows ruff reports" {
    const gpa = std.testing.allocator;
    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    try require(found.items.len > 0, "tests/fixtures/python-semantic holds no source", .{});

    var linter = try Linter.create(gpa);
    defer linter.destroy(gpa);

    var compared: u32 = 0;

    for (found.items) |*fixture| {
        try require(
            linter.run_with(fixture.source, is_package_init(fixture.name)),
            "{s} overran",
            .{fixture.name},
        );

        const rows = try linter.rows(fixture.source);
        var golden: oracle.Golden = undefined;

        try golden_required(gpa, fixture, &golden);
        defer golden.deinit(gpa);

        try require(!golden.broken, "{s}", .{fixture.name});
        Row.sort_slice(golden.ast.items);

        const comparison: RowComparison = .{ .expected = golden.ast.items, .held = rows };

        if (!rows_equal(&comparison)) {
            var lines: std.ArrayList(u8) = .empty;
            defer lines.deinit(gpa);

            try report(gpa, &lines, fixture.name, &comparison);
            std.debug.print("{s}", .{lines.items});

            return error.TestUnexpectedResult;
        }

        compared += 1;
    }

    try std.testing.expectEqual(found.items.len, compared);
}

test "the corpus reports the rows ruff reports" {
    const gpa = std.testing.allocator;
    const golden_root = corpus.named(.ruff) orelse return error.SkipZigTest;
    const root = corpus.named(.root) orelse return error.SkipZigTest;
    var files = try corpus.collect(gpa, root, source_bytes_max, selected);
    defer files.deinit(gpa);

    try std.testing.expect(files.slice().len > 0);

    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    const shared: RuffWorker.Shared = .{ .carried = &carried, .golden_root = golden_root };
    var tally: RuffWorker.Tally = .{ .compared = 0, .differing = 0 };

    try stripe.run(RuffWorker, gpa, &shared, files.slice(), &tally);

    const named: u32 = tally.compared + @as(u32, @intCast(carried.fixtures.items.len));
    const floor_held = floor.corpus_semantic_python;

    try require(named >= floor_held, "the corpus lost its Python files: {d} named, floor {d}", .{
        named,
        floor_held,
    });

    if (tally.differing > 0) try differing_fail(gpa, files.slice(), &shared, tally.compared);
}

test "every residue row names a file that diverges" {
    const gpa = std.testing.allocator;
    var carried = try oracle.residue_of(gpa, residue_name, &every_category);
    defer carried.deinit(gpa);

    var found = try fixtures(gpa);
    defer fixtures_free(gpa, &found);

    var linter = try Linter.create(gpa);
    defer linter.destroy(gpa);

    for (found.items) |fixture| {
        if (!carried.contains(fixture.name)) continue;

        const target: DivergeTarget = .{
            .name = fixture.name,
            .root = ruff_fixture_root,
            .source = fixture.source,
        };

        const diverged = try diverges(gpa, &linter, &target);

        try require(diverged, "{s} matches its golden and needs no residue row", .{fixture.name});
    }

    const golden_root = corpus.named(.golden) orelse return error.SkipZigTest;

    var files: corpus.Files = if (corpus.named(.root)) |root|
        try corpus.collect(gpa, root, source_bytes_max, selected)
    else
        .{ .list = .empty };

    defer files.deinit(gpa);

    const shared: ResidueWorker.Shared = .{ .carried = &carried, .golden_root = golden_root };
    var tally: ResidueWorker.Tally = .{ .named = 0 };

    try stripe.run(ResidueWorker, gpa, &shared, files.slice(), &tally);

    for (carried.fixtures.items) |name| {
        const in_fixtures = carried_by(found.items, name);
        const in_corpus = filed(files.slice(), name);
        const carried_somewhere = in_fixtures or in_corpus;
        const message = "the residue names `{s}` and neither the fixtures nor the corpus carry it";

        try require(carried_somewhere, message, .{name});
    }
}

test "an except variable read inside a class body resolves to the handler binding" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\class Holder:
        \\    try:
        \\        pass
        \\    except ValueError as error:
        \\        message = error
        \\
    ;

    const ok = machine.run(source);

    try std.testing.expect(ok);

    var matched: u32 = 0;

    for (machine.semantic.reference_slice()) |held| {
        if (!std.mem.eql(u8, held.name.text(source), "error")) continue;

        const target = machine.semantic.at(held.resolution.bound);

        try std.testing.expectEqual(BindingKind.except_variable, target.kind);

        matched += 1;
    }

    try std.testing.expectEqual(1, matched);
}

test "a postponed annotation resolves to a type parameter before a module binding" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\from __future__ import annotations
        \\
        \\T = int
        \\
        \\
        \\def read[T](value: T) -> T:
        \\    return value
        \\
        \\
        \\class Holder[T]:
        \\    item: T
        \\
    ;

    const ok = machine.run(source);

    try std.testing.expect(ok);

    var matched: u32 = 0;

    for (machine.semantic.reference_slice()) |held| {
        if (!std.mem.eql(u8, held.name.text(source), "T")) continue;

        const target = machine.semantic.at(held.resolution.bound);

        try std.testing.expectEqual(BindingKind.type_parameter, target.kind);

        matched += 1;
    }

    try std.testing.expectEqual(3, matched);
}

test "a stub binds bare annotations and resolves forward references" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\x: int
        \\
        \\
        \\def read(value: x) -> None: ...
        \\
        \\
        \\y = x
        \\
        \\
        \\class First(Second): ...
        \\
        \\
        \\z = Second
        \\
        \\
        \\class Second: ...
        \\
    ;

    machine.tokens.clear();

    try lex(source, &machine.tokens);
    try raw_of(Kind, machine.tokens.slice(), &machine.raw);

    const parsed = machine.parser.build(
        source,
        machine.tokens.slice(),
        machine.raw.const_slice(),
        &machine.events,
        &machine.tree,
    );

    try std.testing.expectEqual(.complete, parsed);

    const input: SemanticInput = .{
        .builtins = &.{},
        .raw = machine.raw.const_slice(),
        .source = source,
        .stub = true,
        .tokens = machine.tokens.slice(),
        .tree = &machine.tree,
        .version = .py314,
    };

    const outcome = machine.semantic.build(&input, &machine.annotations);

    try std.testing.expectEqual(.complete, outcome);

    var checked: u32 = 0;

    for (machine.semantic.reference_slice()) |held| {
        const name = held.name.text(source);

        if (!std.mem.eql(u8, name, "x")) {
            if (!std.mem.eql(u8, name, "Second")) continue;
        }

        try std.testing.expect(held.resolution == .bound);

        checked += 1;
    }

    try std.testing.expectEqual(4, checked);
}

test "lazy imports and unpacked dict comprehensions bind and resolve" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\lazy import json
        \\lazy from .pkg import item
        \\out = {**entry for entry in maps}
        \\use = (json, item, out)
        \\
    ;

    machine.tokens.clear();

    try lex(source, &machine.tokens);
    try raw_of(Kind, machine.tokens.slice(), &machine.raw);

    const parsed = machine.parser.build(
        source,
        machine.tokens.slice(),
        machine.raw.const_slice(),
        &machine.events,
        &machine.tree,
    );

    try std.testing.expectEqual(.complete, parsed);

    const input: SemanticInput = .{
        .builtins = &.{},
        .raw = machine.raw.const_slice(),
        .source = source,
        .tokens = machine.tokens.slice(),
        .tree = &machine.tree,
        .version = .py315,
    };

    const outcome = machine.semantic.build(&input, &machine.annotations);

    try std.testing.expectEqual(.complete, outcome);

    var resolved: u32 = 0;

    for (machine.semantic.reference_slice()) |held| {
        const name = held.name.text(source);

        const tracked = if (std.mem.eql(u8, name, "json"))
            true
        else if (std.mem.eql(u8, name, "item"))
            true
        else
            std.mem.eql(u8, name, "entry");

        if (tracked) {
            try std.testing.expect(held.resolution == .bound);

            resolved += 1;
        }
    }

    try std.testing.expectEqual(3, resolved);
}

fn build_semantic(
    machine: *Machine,
    source: []const u8,
    version: PythonVersion,
    package_init: bool,
) !void {
    assert(source.len > 0);
    assert(source.len <= std.math.maxInt(u32));

    machine.tokens.clear();

    try lex(source, &machine.tokens);
    try raw_of(Kind, machine.tokens.slice(), &machine.raw);

    const parsed = machine.parser.build(
        source,
        machine.tokens.slice(),
        machine.raw.const_slice(),
        &machine.events,
        &machine.tree,
    );

    try std.testing.expectEqual(.complete, parsed);

    const input: SemanticInput = .{
        .builtins = &.{},
        .package_init = package_init,
        .raw = machine.raw.const_slice(),
        .source = source,
        .tokens = machine.tokens.slice(),
        .tree = &machine.tree,
        .version = version,
    };

    const outcome = machine.semantic.build(&input, &machine.annotations);

    try std.testing.expectEqual(.complete, outcome);
}

test "class annotation scopes resolve class names ahead of type parameters" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\class C:
        \\    T = int
        \\    x = int
        \\
        \\    def f[T: T](self):
        \\        return T
        \\
        \\    type A[T] = list[T]
        \\    type B[U] = list[x]
        \\    type D[U: x] = U
        \\
        \\    def h[T](self, a: T) -> T:
        \\        return a
        \\
    ;

    try build_semantic(machine, source, .py314, false);

    var t_scopes: [5]u32 = undefined;
    var t_count: u32 = 0;
    var x_count: u32 = 0;

    for (machine.semantic.reference_slice()) |reference| {
        const text = reference.name.text(source);

        if (std.mem.eql(u8, text, "T")) {
            t_scopes[t_count] = machine.semantic.at(reference.resolution.bound).scope;
            t_count += 1;
        } else if (std.mem.eql(u8, text, "x")) {
            try std.testing.expectEqual(1, machine.semantic.at(reference.resolution.bound).scope);

            x_count += 1;
        } else {}
    }

    try std.testing.expectEqual(5, t_count);
    try std.testing.expectEqual(2, x_count);
    try std.testing.expectEqualSlices(u32, &.{ 1, 2, 1, 1, 1 }, &t_scopes);

    try build_semantic(machine, source, .py313, false);

    t_count = 0;

    for (machine.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "T")) continue;

        t_scopes[t_count] = machine.semantic.at(reference.resolution.bound).scope;
        t_count += 1;
    }

    try std.testing.expectEqual(5, t_count);
    try std.testing.expectEqual(1, t_scopes[0]);
    try std.testing.expectEqual(2, t_scopes[1]);
    try std.testing.expectEqual(1, t_scopes[2]);
    try std.testing.expect(t_scopes[3] != 1);
    try std.testing.expect(t_scopes[4] != 1);
}

test "function and class body import facts bind their own local binding" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\c = 1
        \\
        \\
        \\def g():
        \\    import os as c
        \\
        \\
        \\class K:
        \\    from os import sep as c
        \\
    ;

    try build_semantic(machine, source, .py314, false);

    const facts = machine.semantic.fact_slice();

    try std.testing.expectEqual(2, facts.len);

    const fn_binding = facts[0].binding.unwrap().?;
    const cls_binding = facts[1].binding.unwrap().?;

    try std.testing.expectEqual(Fact.Placement.function_body, facts[0].placement);
    try std.testing.expectEqual(Fact.Placement.class_body, facts[1].placement);
    try std.testing.expect(fn_binding != 0);
    try std.testing.expect(cls_binding != 0);
    try std.testing.expectEqual(1, machine.semantic.at(fn_binding).scope);
    try std.testing.expectEqual(2, machine.semantic.at(cls_binding).scope);
    try std.testing.expectEqual(BindingKind.import, machine.semantic.at(fn_binding).kind);
    try std.testing.expectEqual(BindingKind.import_from, machine.semantic.at(cls_binding).kind);
}

test "lambda defaults in type parameter scopes read the type parameter" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\T = "module"
        \\
        \\
        \\def f[T](x: (lambda d=T: d)) -> (lambda d=T: d):
        \\    pass
        \\
        \\
        \\def g[T, U: (lambda d=T: d)]():
        \\    pass
        \\
        \\
        \\def h[T, U = (lambda d=T: d)]():
        \\    pass
        \\
        \\
        \\def k[T](x=(lambda d=T: d)):
        \\    pass
        \\
    ;

    try build_semantic(machine, source, .py313, false);

    var kinds: [5]BindingKind = undefined;
    var count: u32 = 0;

    for (machine.semantic.reference_slice()) |reference| {
        if (!std.mem.eql(u8, reference.name.text(source), "T")) continue;

        kinds[count] = machine.semantic.at(reference.resolution.bound).kind;
        count += 1;
    }

    const expected_kinds = [_]BindingKind{
        .type_parameter,
        .type_parameter,
        .type_parameter,
        .type_parameter,
        .assignment,
    };

    try std.testing.expectEqual(5, count);
    try std.testing.expectEqualSlices(BindingKind, &expected_kinds, &kinds);
}

test "removing a literal from all removes the export while staying exact" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const exact_source = "__all__ = [\"a\", \"b\"]\n__all__.remove(\"b\")\na = b = 1\n";

    try build_semantic(machine, exact_source, .py314, false);

    const exports = export_slice(&machine.semantic);
    const facts = machine.semantic.fact_slice();

    try std.testing.expect(exports_exact(&machine.semantic));
    try std.testing.expectEqual(1, exports.len);
    try std.testing.expectEqualStrings("a", exports[0].text(exact_source));
    try std.testing.expectEqual(1, facts.len);
    try std.testing.expectEqualStrings("a", facts[0].local.text(exact_source));

    var a_exported = false;
    var b_exported = true;

    for (machine.semantic.binding_slice()) |held| {
        const name = held.name.text(exact_source);

        if (std.mem.eql(u8, name, "a")) a_exported = held.extension.flags.export_explicit;
        if (std.mem.eql(u8, name, "b")) b_exported = held.extension.flags.export_explicit;
    }

    try std.testing.expect(a_exported);
    try std.testing.expect(!b_exported);

    const dynamic_source = "__all__ = [\"a\", \"b\"]\n__all__.remove(target)\n";

    try build_semantic(machine, dynamic_source, .py314, false);
    try std.testing.expect(!exports_exact(&machine.semantic));
}

test "a write to __all__ that may not run or that an alias makes leaves the exports inexact" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const start = "__all__ = [\"a\"]\n";

    for ([_][]const u8{
        start ++ "False and __all__.append(\"b\")\n",
        start ++ "print(True or __all__.append(\"b\"))\n",
        start ++ "held = (True or 0) and (0 and __all__.append(\"b\"))\n",
        start ++ "1 > 2 < __all__.append(\"b\")\n",
        start ++ "1 < 2 < 1 < __all__.append(\"b\")\n",
        start ++ "assert True, __all__.append(\"b\")\n",
        start ++ "__all__.append(\"b\") if 0 else 1\n",
        start ++ "held: __all__.append(\"b\") = 1\n",
        start ++ "f\"{0 and __all__.append('b')}\"\n",
        start ++ "match 1:\n    case 2 if __all__.append(\"b\"): pass\n",
        start ++ "held = __all__\nheld.append(\"b\")\n",
        start ++ "held = __all__.append\nheld(\"b\")\n",
        start ++ "list.append(__all__, \"b\")\n",
    }) |source| {
        try build_semantic(machine, source, .py312, false);
        try std.testing.expect(!exports_exact(&machine.semantic));
    }

    for ([_][]const u8{
        start ++ "__all__.append(\"b\") and 1\n",
        start ++ "(__all__.append)(\"b\")\n",
        start ++ "1 == __all__.append(\"b\") == 2\n",
        start ++ "assert not __all__.append(\"b\"), 1\n",
        start ++ "0 if __all__.append(\"b\") else 1\n",
        start ++ "if __all__.append(\"b\"): pass\n",
        start ++ "held = [print(__all__.append(\"b\"))]\n",
    }) |source| {
        try build_semantic(machine, source, .py312, false);
        try std.testing.expect(exports_exact(&machine.semantic));
        try std.testing.expectEqual(2, export_slice(&machine.semantic).len);
    }

    for ([_][]const u8{
        start ++ "def __dir__(): return sorted(__all__)\n",
        start ++ "for held in __all__: print(__all__[0], *__all__)\n",
        start ++ "held = __all__ + [\"b\"]\nassert \"a\" in __all__\n",
    }) |source| {
        try build_semantic(machine, source, .py312, false);
        try std.testing.expect(exports_exact(&machine.semantic));
        try std.testing.expectEqual(1, export_slice(&machine.semantic).len);
    }
}

test "annotations, cached, annotate, and path follow version and module rules" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const plain = "x = (__annotations__, __cached__, __annotate__, __path__)\n";

    try build_semantic(machine, plain, .py313, false);
    try std.testing.expectEqual(Resolution.builtin, machine.semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution.builtin, machine.semantic.reference_at(1).resolution);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(2).resolution);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(3).resolution);

    try build_semantic(machine, plain, .py314, false);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution.builtin, machine.semantic.reference_at(1).resolution);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(2).resolution);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(3).resolution);

    try build_semantic(machine, plain, .py315, true);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(1).resolution);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(2).resolution);
    try std.testing.expectEqual(Resolution.builtin, machine.semantic.reference_at(3).resolution);

    const annotated = "def f():\n    return __annotate__\n\nx: int\ny = __annotations__\n";

    try build_semantic(machine, annotated, .py314, false);
    try std.testing.expectEqual(Resolution.builtin, machine.semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(2).resolution);

    const future =
        \\from __future__ import annotations
        \\x: int
        \\y = (__annotations__, __annotate__)
        \\
    ;

    try build_semantic(machine, future, .py315, false);
    try std.testing.expectEqual(Resolution.builtin, machine.semantic.reference_at(1).resolution);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(2).resolution);

    const class_only = "class C:\n    x: int\n    y = __annotate__\n";

    try build_semantic(machine, class_only, .py314, false);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(1).resolution);
}

test "from 3.14 the future import binds __annotations__ in an annotated scope alone" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const future = "from __future__ import annotations\n";

    for ([_][]const u8{
        future ++ "__annotations__\n",
        future ++ "def f():\n    __annotations__\n",
        future ++ "class C:\n    __annotations__\n",
        future ++ "class C:\n    x: 'int'\n__annotations__\n",
        future ++ "class C:\n    x: 'int'\n    def f():\n        __annotations__\n",
        future ++ "class C:\n    x: 'int'\n    [__annotations__ for i in ()]\n",
        future ++ "class C:\n    class D:\n        x: 'int'\n    __annotations__\n",
        future ++ "def f(a: 'int'):\n    x: 'int'\n    __annotations__\n",
        "x: 'int'\n__annotations__\n",
        "class C:\n    x: 'int'\n    __annotations__\n",
    }) |source| {
        try build_semantic(machine, source, .py313, false);
        try std.testing.expectEqual(.builtin, annotations_resolution(machine, source));

        for ([_]PythonVersion{ .py314, .py315 }) |version| {
            try build_semantic(machine, source, version, false);
            try std.testing.expectEqual(.unresolved, annotations_resolution(machine, source));
        }
    }

    for ([_][]const u8{
        future ++ "__annotations__\nx: 'int'\n",
        future ++ "(x): 'int' = 1\n__annotations__\n",
        future ++ "o.x: 'int'\ndef f():\n    __annotations__\n",
        future ++ "for i in ():\n    o[0]: 'int'\nclass C:\n    __annotations__\n",
        future ++ "class C:\n    __annotations__\n    x: 'int'\n",
        future ++ "class C:\n    if 0:\n        o.x: 'int'\n    __annotations__\n",
        future ++ "class C:\n    x: 'int'\n    [i for i in __annotations__]\n",
    }) |source| {
        for ([_]PythonVersion{ .py313, .py314, .py315 }) |version| {
            try build_semantic(machine, source, version, false);
            try std.testing.expectEqual(.builtin, annotations_resolution(machine, source));
        }
    }
}

fn annotations_resolution(machine: *const Machine, source: []const u8) Resolution {
    assert(source.len > 0);
    assert(machine.semantic.reference_count() > 0);

    for (machine.semantic.reference_slice()) |reference| {
        const name = reference.name.text(source);
        if (std.mem.eql(u8, name, "__annotations__")) return reference.resolution;
    }

    unreachable;
}

test "inlined comprehension targets bind their host scope from python 3.12" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const fn_source =
        \\def a(c=1):
        \\    def b():
        \\        f = lambda: c
        \\        [0 for c in range(3)]
        \\        return f()
        \\
        \\    return b()
        \\
    ;

    try build_semantic(machine, fn_source, .py311, false);
    const reference_311 = machine.semantic.reference_at(0);

    try std.testing.expectEqual(
        BindingKind.parameter,
        machine.semantic.at(reference_311.resolution.bound).kind,
    );
    try std.testing.expect(!reference_311.dead_zone);

    try build_semantic(machine, fn_source, .py312, false);
    const reference_312 = machine.semantic.reference_at(0);

    try std.testing.expectEqual(
        BindingKind.comprehension_variable,
        machine.semantic.at(reference_312.resolution.bound).kind,
    );
    try std.testing.expect(reference_312.dead_zone);

    const genexp_source =
        \\def a(c=1):
        \\    def b():
        \\        f = lambda: c
        \\        (0 for c in range(3))
        \\        return f()
        \\
        \\    return b()
        \\
    ;

    try build_semantic(machine, genexp_source, .py314, false);
    const reference_generator = machine.semantic.reference_at(0);

    try std.testing.expectEqual(
        BindingKind.parameter,
        machine.semantic.at(reference_generator.resolution.bound).kind,
    );
}

test "a loop gives no value to a read outside of the inlined comprehension that binds it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\def outer(held):
        \\    def inner():
        \\        for _ in range(2):
        \\            [held for held in range(3)]
        \\
        \\            class Body:
        \\                read = held
        \\
    ;

    try build_semantic(machine, source, .py311, false);
    try std.testing.expectEqual(.parameter, read_last_kind(machine));

    for ([_]PythonVersion{ .py312, .py313, .py314, .py315 }) |version| {
        try build_semantic(machine, source, version, false);

        const reference = machine.semantic.reference_at(machine.semantic.reference_count() - 1);
        const binding = machine.semantic.at(reference.resolution.bound);

        try std.testing.expectEqual(BindingKind.comprehension_variable, binding.kind);
        try std.testing.expect(reference.dead_zone);
    }
}

test "inlined comprehension targets in a generic class mask its type parameter from python 3.12" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const class_source =
        \\class K[T]:
        \\    x = [0 for T in range(1)]
        \\    type A[U: T] = int
        \\
    ;

    try build_semantic(machine, class_source, .py312, false);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(1).resolution);

    const class_module_source = "T = float\n" ++ class_source;

    try build_semantic(machine, class_module_source, .py314, false);
    try std.testing.expectEqual(
        Resolution{ .bound = 0 },
        machine.semantic.reference_at(2).resolution,
    );
}

test "exports from __all__ calls do not suppress unused import findings" {
    const gpa = std.testing.allocator;
    var linter = try Linter.create(gpa);
    defer linter.destroy(gpa);

    const extend_source =
        \\import os
        \\import sys
        \\__all__ = ["os"]
        \\__all__.extend(["sys"])
        \\
    ;

    try std.testing.expect(linter.run(extend_source));

    const extend_rows = try linter.rows(extend_source);

    try std.testing.expectEqual(1, extend_rows.len);
    try std.testing.expectEqualStrings("F401", extend_rows[0].name);
    try std.testing.expectEqual(2, extend_rows[0].offset);

    const os_binding = linter.machine.semantic.at(0);
    const sys_binding = linter.machine.semantic.at(1);

    try std.testing.expect(os_binding.extension.flags.export_explicit);
    try std.testing.expect(os_binding.extension.flags.export_assigned);
    try std.testing.expect(sys_binding.extension.flags.export_explicit);
    try std.testing.expect(!sys_binding.extension.flags.export_assigned);

    const append_source =
        \\import os
        \\import sys
        \\__all__ = ["os"]
        \\__all__.append("sys")
        \\
    ;

    try std.testing.expect(linter.run(append_source));

    const append_rows = try linter.rows(append_source);

    try std.testing.expectEqual(1, append_rows.len);
    try std.testing.expectEqualStrings("F401", append_rows[0].name);
    try std.testing.expectEqual(2, append_rows[0].offset);

    const aug_source =
        \\import os
        \\import sys
        \\__all__ = ["os"]
        \\__all__ += ["sys"]
        \\
    ;

    try std.testing.expect(linter.run(aug_source));

    const aug_rows = try linter.rows(aug_source);

    try std.testing.expectEqual(0, aug_rows.len);
}

test "an export fact resolves its binding even when __all__ precedes the definition" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const forward_source =
        \\__all__ = ["first", "second"]
        \\first = 1
        \\
        \\
        \\def second():
        \\    pass
        \\
    ;

    try build_semantic(machine, forward_source, .py314, false);

    const forward_facts = machine.semantic.fact_slice();

    try std.testing.expectEqual(2, forward_facts.len);
    try std.testing.expectEqualStrings(
        "first",
        machine.semantic.at(forward_facts[0].binding.unwrap().?).name.text(forward_source),
    );
    try std.testing.expectEqualStrings(
        "second",
        machine.semantic.at(forward_facts[1].binding.unwrap().?).name.text(forward_source),
    );

    const reassigned_source = "def f():\n    pass\n__all__ = [\"f\"]\nf = 1\n";

    try build_semantic(machine, reassigned_source, .py314, false);

    const reassigned_facts = machine.semantic.fact_slice();
    const bound = machine.semantic.at(reassigned_facts[0].binding.unwrap().?);

    try std.testing.expectEqual(BindingKind.assignment, bound.kind);

    const global_source = "__all__ = [\"g\"]\ndef h():\n    global g\n    g = 1\n";

    try build_semantic(machine, global_source, .py314, false);

    const global_bound = machine.semantic.at(
        machine.semantic.fact_slice()[0].binding.unwrap().?,
    );

    try std.testing.expectEqual(0, global_bound.scope);
    try std.testing.expectEqualStrings("g", global_bound.name.text(global_source));

    const missing_source = "__all__ = [\"bare\", \"gone\"]\nbare: int\ngone = 1\ndel gone\n";

    try build_semantic(machine, missing_source, .py314, false);

    const missing_facts = machine.semantic.fact_slice();

    try std.testing.expectEqual(@as(?u32, null), missing_facts[0].binding.unwrap());
    try std.testing.expectEqual(@as(?u32, null), missing_facts[1].binding.unwrap());
}

test "wide child and target lists bind and resolve completely" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var buffer: std.ArrayList(u8) = .empty;
    defer buffer.deinit(gpa);

    const width = 128;

    try buffer.appendSlice(gpa, "d = {");

    for (0..width) |index| {
        if (index > 0) try buffer.appendSlice(gpa, ", ");

        var item: [32]u8 = undefined;
        const text = std.mem.print(&item, "k{d}: v{d}", .{ index, index }) catch unreachable;

        try buffer.appendSlice(gpa, text);
    }

    try buffer.appendSlice(gpa, "}\n");

    for (0..width) |index| {
        if (index > 0) try buffer.appendSlice(gpa, ", ");

        var item: [16]u8 = undefined;
        const text = std.mem.print(&item, "t{d}", .{index}) catch unreachable;

        try buffer.appendSlice(gpa, text);
    }

    try buffer.appendSlice(gpa, " = d\n");

    for (0..width) |index| {
        if (index > 0) try buffer.appendSlice(gpa, " = ");

        var item: [16]u8 = undefined;
        const text = std.mem.print(&item, "c{d}", .{index}) catch unreachable;

        try buffer.appendSlice(gpa, text);
    }

    try buffer.appendSlice(gpa, " = t0\n");

    try build_semantic(machine, buffer.items, .py314, false);

    try std.testing.expectEqual(1 + width * 2, machine.semantic.count());
    try std.testing.expectEqual(width * 2 + 2, machine.semantic.reference_count());

    const reference_last = machine.semantic.reference_at(machine.semantic.reference_count() - 1);

    try std.testing.expectEqualStrings(
        "t0",
        machine.semantic.at(reference_last.resolution.bound).name.text(buffer.items),
    );
}

test "a class-local read or deletion does not bind an enclosing function name" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const read_source =
        \\def f():
        \\    T = int
        \\    class C:
        \\        x = T
        \\        T = str
        \\
    ;

    try build_semantic(machine, read_source, .py314, false);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(1).resolution);

    const module_read_source = "T = float\n" ++ read_source;

    try build_semantic(machine, module_read_source, .py314, false);
    try std.testing.expectEqual(
        Resolution{ .bound = 0 },
        machine.semantic.reference_at(2).resolution,
    );

    const ann_source =
        \\def f():
        \\    T = int
        \\    class C:
        \\        T: float
        \\        def m[A](self) -> T:
        \\            pass
        \\
    ;

    try build_semantic(machine, ann_source, .py312, false);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(2).resolution);

    try build_semantic(machine, ann_source, .py314, false);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(2).resolution);

    const del_type_source = "class A[T]:\n    del T\n";

    try build_semantic(machine, del_type_source, .py312, false);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(0).resolution);

    const del_cond_source =
        \\def f():
        \\    T = 1
        \\    class C:
        \\        if cond:
        \\            del T
        \\
    ;

    try build_semantic(machine, del_cond_source, .py314, false);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(1).resolution);
}

test "annotation scopes keep class bindings under an enclosing global" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\b = str
        \\
        \\
        \\def f():
        \\    global b
        \\    class K:
        \\        b = int
        \\        type A = b
        \\
        \\        def m[T: b](self, x: b) -> b:
        \\            pass
        \\
    ;

    const versions = [_]PythonVersion{ .py312, .py313, .py314, .py315 };

    for (versions) |version| {
        try build_semantic(machine, source, version, false);

        var class_hits: u32 = 0;

        for (machine.semantic.reference_slice()) |reference| {
            if (!std.mem.eql(u8, reference.name.text(source), "b")) continue;

            const bound = machine.semantic.at(reference.resolution.bound);

            try std.testing.expectEqual(2, bound.scope);
            class_hits += 1;
        }

        try std.testing.expectEqual(4, class_hits);
    }

    const fallback_source =
        \\b = str
        \\
        \\
        \\def f():
        \\    global b
        \\    class K:
        \\        type A = b
        \\
    ;

    try build_semantic(machine, fallback_source, .py314, false);

    const reference_last = machine.semantic.reference_at(machine.semantic.reference_count() - 1);

    try std.testing.expectEqual(Resolution{ .bound = 0 }, reference_last.resolution);
}

test "a walrus in an uncompiled annotation does not answer reads" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const fn_source =
        \\T = 0
        \\
        \\
        \\def f():
        \\    a: (T := 1) = 2
        \\    return T
        \\
    ;

    for ([_]PythonVersion{ .py312, .py314 }) |version| {
        try build_semantic(machine, fn_source, version, false);

        const reference_last = machine.semantic.reference_at(
            machine.semantic.reference_count() - 1,
        );

        try std.testing.expectEqual(Resolution.unresolved, reference_last.resolution);
    }

    const future_source =
        \\from __future__ import annotations
        \\T = 0
        \\x: [(T := 1) for _ in "y"]
        \\y = T
        \\
    ;

    for ([_]PythonVersion{ .py38, .py314 }) |version| {
        try build_semantic(machine, future_source, version, false);

        const reference_last = machine.semantic.reference_at(
            machine.semantic.reference_count() - 1,
        );
        const bound = machine.semantic.at(reference_last.resolution.bound);

        try std.testing.expectEqual(BindingKind.assignment, bound.kind);
    }

    const attribute_source = "T = 0\no.x: [(T := 1) for _ in \"y\"]\ny = T\n";

    try build_semantic(machine, attribute_source, .py313, false);

    const bound_313 = machine.semantic.at(
        machine.semantic.reference_at(machine.semantic.reference_count() - 1).resolution.bound,
    );

    try std.testing.expectEqual(BindingKind.named, bound_313.kind);

    try build_semantic(machine, attribute_source, .py314, false);

    const bound_314 = machine.semantic.at(
        machine.semantic.reference_at(machine.semantic.reference_count() - 1).resolution.bound,
    );

    try std.testing.expectEqual(BindingKind.assignment, bound_314.kind);

    const value_source = "def f():\n    a: int = [(T := 1) for _ in \"x\"]\n    return T\n";

    try build_semantic(machine, value_source, .py314, false);

    const bound_value = machine.semantic.at(
        machine.semantic.reference_at(machine.semantic.reference_count() - 1).resolution.bound,
    );

    try std.testing.expectEqual(BindingKind.named, bound_value.kind);
}

test "a walrus in an annotation answers a read only where cpython has run the annotation" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const future = "from __future__ import annotations\nT = 0\n";

    for ([_][]const u8{
        future ++ "o.x: (T := 1) = 2\nT\n",
        future ++ "o[0]: (T := 1)\nT\n",
        future ++ "(x): [T := 1 for _ in 'y'] = 2\nT\n",
        future ++ "class C:\n    o.x: (T := 1) = 2\n    T\n",
        "T = 0\nx: (T := 1) = 2\nT\n",
        "T = 0\ndef f(a: (T := 1)): pass\nT\n",
    }) |source| {
        for ([_]PythonVersion{ .py38, .py39 }) |version| {
            try build_semantic(machine, source, version, false);
            try std.testing.expectEqual(.named, read_last_kind(machine));
        }
    }

    for ([_][]const u8{
        future ++ "x: (T := 1) = 2\nT\n",
        future ++ "def f(a: (T := 1)): pass\nT\n",
        future ++ "def f():\n    T = 0\n    o.x: (T := 1) = 2\n    T\n",
    }) |source| {
        for ([_]PythonVersion{ .py38, .py39 }) |version| {
            try build_semantic(machine, source, version, false);
            try std.testing.expectEqual(.assignment, read_last_kind(machine));
        }
    }

    for ([_][]const u8{
        "T = 0\nx: [T := 1 for _ in 'y'] = 2\nT\n",
        "T = 0\ndef f(a: [T := 1 for _ in 'y']): pass\nT\n",
        "T = 0\ndef f() -> [T := 1 for _ in 'y']: pass\nT\n",
        "def f():\n    T = 0\n    def g(a: [T := 1 for _ in 'y']): pass\n    T\n",
    }) |source| {
        try build_semantic(machine, source, .py313, false);
        try std.testing.expectEqual(.named, read_last_kind(machine));

        for ([_]PythonVersion{ .py314, .py315 }) |version| {
            try build_semantic(machine, source, version, false);
            try std.testing.expectEqual(.assignment, read_last_kind(machine));
        }
    }

    for ([_][]const u8{
        "x: [(T := 1) + T for _ in ()] = 2\n",
        "x: [T := 1 for _ in ()]\ny: T\n",
        "def f(a: [T := 1 for _ in ()], b: T): pass\n",
    }) |source| {
        try build_semantic(machine, source, .py314, false);
        try std.testing.expectEqual(.named, read_last_kind(machine));
    }

    const later = "x: [T := 1 for _ in ()]\ndef f():\n    T\n";

    try build_semantic(machine, later, .py313, false);
    try std.testing.expectEqual(.named, read_last_kind(machine));

    try build_semantic(machine, later, .py314, false);

    const reference_last = machine.semantic.reference_at(machine.semantic.reference_count() - 1);

    try std.testing.expectEqual(Resolution.unresolved, reference_last.resolution);
}

fn read_last_kind(machine: *const Machine) BindingKind {
    assert(machine.semantic.reference_count() > 0);

    const reference = machine.semantic.reference_at(machine.semantic.reference_count() - 1);

    assert(!reference.dead_zone);

    return machine.semantic.at(reference.resolution.bound).kind;
}

test "a mangled walrus in a nested comprehension binds the comprehension before 3.11" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const source =
        \\_C__p = 42
        \\
        \\
        \\class C:
        \\    def m(self):
        \\        [[(__p := 1) for _ in "x"] for __p in "y"]
        \\        return __p
        \\
    ;

    for ([_]PythonVersion{ .py38, .py39, .py310 }) |version| {
        try build_semantic(machine, source, version, false);

        var named_scope: ?u32 = null;

        for (machine.semantic.binding_slice()) |held| {
            if (held.kind == .named) named_scope = held.scope;
        }

        try std.testing.expectEqual(@as(?u32, 3), named_scope);

        const reference_last = machine.semantic.reference_at(
            machine.semantic.reference_count() - 1,
        );

        try std.testing.expectEqual(Resolution.unresolved, reference_last.resolution);
    }

    const outer_read_source =
        \\class C:
        \\    def m(self):
        \\        return [([(__p := 1) for _ in "x"], __p) for __p in "y"]
        \\
    ;

    try build_semantic(machine, outer_read_source, .py310, false);

    const reference_last = machine.semantic.reference_at(machine.semantic.reference_count() - 1);
    const bound = machine.semantic.at(reference_last.resolution.bound);

    try std.testing.expectEqual(BindingKind.comprehension_variable, bound.kind);
    try std.testing.expectEqual(3, bound.scope);

    const non_target_source =
        \\class C:
        \\    def m(self):
        \\        [[(__p := 1) for _ in "x"] for _ in "y"]
        \\        return __p
        \\
    ;

    try build_semantic(machine, non_target_source, .py310, false);

    const method_reference = machine.semantic.reference_at(machine.semantic.reference_count() - 1);
    const method_bound = machine.semantic.at(method_reference.resolution.bound);

    try std.testing.expectEqual(BindingKind.named, method_bound.kind);
    try std.testing.expectEqual(2, method_bound.scope);
}

test "implicit class cells and conditional annotations follow version and scope rules" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    const classdict_source =
        \\class C:
        \\    a = __classdict__
        \\    c = [__classdict__ for _ in x]
        \\    f = lambda: __classdict__
        \\    g = (__classdict__ for _ in x)
        \\    type A = __classdict__
        \\
        \\    def m(self):
        \\        return __classdict__
        \\
        \\    class Inner:
        \\        b = __classdict__
        \\
    ;

    try build_semantic(machine, classdict_source, .py311, false);

    for (machine.semantic.reference_slice()) |reference| {
        const name = reference.name.text(classdict_source);
        if (!std.mem.eql(u8, name, "__classdict__")) continue;

        try std.testing.expectEqual(Resolution.unresolved, reference.resolution);
    }

    for ([_]PythonVersion{ .py312, .py314 }) |version| {
        try build_semantic(machine, classdict_source, version, false);

        var hits: [7]Resolution = undefined;
        var count: u32 = 0;

        for (machine.semantic.reference_slice()) |reference| {
            const name = reference.name.text(classdict_source);
            if (!std.mem.eql(u8, name, "__classdict__")) continue;

            hits[count] = reference.resolution;
            count += 1;
        }

        try std.testing.expectEqual(7, count);
        try std.testing.expectEqual(Resolution.unresolved, hits[0]);
        try std.testing.expectEqual(Resolution.unresolved, hits[1]);
        try std.testing.expectEqual(Resolution.builtin, hits[2]);
        try std.testing.expectEqual(Resolution.builtin, hits[3]);
        try std.testing.expectEqual(Resolution.builtin, hits[4]);
        try std.testing.expectEqual(Resolution.builtin, hits[5]);
        try std.testing.expectEqual(Resolution.builtin, hits[6]);
    }

    const module_conditional_source = "o.x: int\ny = __conditional_annotations__\n";

    try build_semantic(machine, module_conditional_source, .py313, false);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(2).resolution);

    try build_semantic(machine, module_conditional_source, .py314, false);
    try std.testing.expectEqual(Resolution.builtin, machine.semantic.reference_at(2).resolution);

    const plain_cond_source = "y = __conditional_annotations__\n";

    try build_semantic(machine, plain_cond_source, .py314, false);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(0).resolution);

    const cond_source =
        \\class C:
        \\    a = __conditional_annotations__
        \\    z: __conditional_annotations__
        \\
        \\    def m(self):
        \\        return __conditional_annotations__
        \\
    ;

    try build_semantic(machine, cond_source, .py313, false);

    for (machine.semantic.reference_slice()) |reference| {
        const name = reference.name.text(cond_source);
        if (!std.mem.eql(u8, name, "__conditional_annotations__")) continue;

        try std.testing.expectEqual(Resolution.unresolved, reference.resolution);
    }

    try build_semantic(machine, cond_source, .py314, false);

    var cond_hits: [3]Resolution = undefined;
    var cond_count: u32 = 0;

    for (machine.semantic.reference_slice()) |reference| {
        const name = reference.name.text(cond_source);
        if (!std.mem.eql(u8, name, "__conditional_annotations__")) continue;

        cond_hits[cond_count] = reference.resolution;
        cond_count += 1;
    }

    try std.testing.expectEqual(3, cond_count);
    try std.testing.expectEqual(Resolution.unresolved, cond_hits[0]);
    try std.testing.expectEqual(Resolution.builtin, cond_hits[1]);
    try std.testing.expectEqual(Resolution.builtin, cond_hits[2]);

    const class_cell_source = "class C:\n    type A = __class__\n    x: __class__\n";

    try build_semantic(machine, class_cell_source, .py314, false);
    try std.testing.expectEqual(Resolution.builtin, machine.semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution.builtin, machine.semantic.reference_at(1).resolution);

    const future_class_cell = "from __future__ import annotations\n" ++ class_cell_source;

    try build_semantic(machine, future_class_cell, .py314, false);
    try std.testing.expectEqual(Resolution.builtin, machine.semantic.reference_at(0).resolution);
    try std.testing.expectEqual(Resolution.unresolved, machine.semantic.reference_at(1).resolution);
}

test "an export that a remove drops keeps its assignment for the import rules" {
    const rows_of = [_]struct { rows: []const Report, source: []const u8 }{
        .{
            .rows = &.{},
            .source = "from os import path\n__all__ = [\"path\"]\n__all__.remove(\"path\")\n",
        },
        .{
            .rows = &.{},
            .source = "from os import path, sep\n" ++
                "__all__ = [\"path\", \"sep\"]\n__all__.remove(\"path\")\n",
        },
        .{
            .rows = &.{},
            .source = "from os import path\n__all__ = []\n" ++
                "__all__ += [\"path\"]\n__all__.remove(\"path\")\n",
        },
        .{
            .rows = &.{.{ .name = "F401", .line = 1 }},
            .source = "from os import path\n__all__ = []\n" ++
                "__all__.append(\"path\")\n__all__.remove(\"path\")\n",
        },
        .{
            .rows = &.{.{ .name = "F401", .line = 1 }},
            .source = "from os import path, sep\n__all__ = [\"path\"]\n" ++
                "__all__.remove(\"path\")\n__all__.append(\"sep\")\n",
        },
        .{
            .rows = &.{},
            .source = "from os import path\n__all__ = [\"path\"]\n" ++
                "__all__.remove(\"path\")\n__all__.append(\"path\")\n",
        },
        .{
            .rows = &.{},
            .source = "from os import path\n__all__ = [\"path\", \"path\"]\n" ++
                "__all__.remove(\"path\")\n",
        },
        .{
            .rows = &.{},
            .source = "from os import path\n__all__ = []\n" ++
                "__all__.append(\"path\")\n__all__ += [\"path\"]\n__all__.remove(\"path\")\n",
        },
        .{
            .rows = &.{},
            .source = "from os import path\ndef f():\n" ++
                "    from os import path\n    return path\n" ++
                "__all__ = [\"path\"]\n__all__.remove(\"path\")\n",
        },
        .{
            .rows = &.{.{ .name = "F811", .line = 2 }},
            .source = "import os\nimport os\n__all__ = [\"os\"]\n__all__.remove(\"os\")\n",
        },
        .{ .rows = &.{}, .source = "from os import path\n__all__ = (\"path\",)\n" },
        .{ .rows = &.{}, .source = "from os import path\n__all__ = []\n__all__ += (\"path\",)\n" },
        .{
            .rows = &.{.{ .name = "F401", .line = 1 }},
            .source = "from os import path\n__all__: list[str] = []\n__all__.append(\"path\")\n",
        },
        .{
            .rows = &.{},
            .source = "from os import path\n__all__ = []\n__all__ = __all__ + [\"path\"]\n",
        },
        .{ .rows = &.{}, .source = "from os import path\n__all__ = list([\"path\"])\n" },
        .{
            .rows = &.{.{ .name = "F401", .line = 1 }},
            .source = "from os import path\n__all__ = []\n__all__.extend((\"path\",))\n",
        },
        .{
            .rows = &.{.{ .name = "F401", .line = 1 }},
            .source = "from os import path\n__all__ = []\n\n\n" ++
                "def f():\n    __all__.extend([\"path\"])\n",
        },
        .{
            .rows = &.{},
            .source = "from os import path\n__all__ = [\"path\"]\n__all__.remove(\"path\")\n",
        },
        .{
            .rows = &.{},
            .source = "from os import path, sep\n__all__ = [\"path\"]\n__all__ += [\"sep\"]\n",
        },
        .{
            .rows = &.{.{ .name = "F401", .line = 1 }},
            .source = "from os import path, sep\n__all__ = []\n" ++
                "__all__ += [\"path\"]\n__all__.extend([\"sep\"])\n",
        },
        .{
            .rows = &.{.{ .name = "F401", .line = 1 }},
            .source = "from os import path\n__all__ = []\n" ++
                "__all__.extend([\"path\"])\n__all__ += []\n",
        },
        .{
            .rows = &.{.{ .name = "F401", .line = 1 }},
            .source = "from os import path\n__all__ = []\n__all__[len(__all__):] = [\"path\"]\n",
        },
    };

    var linter = try Linter.create(std.testing.allocator);
    defer linter.destroy(std.testing.allocator);

    for (rows_of) |held| {
        try std.testing.expect(linter.run(held.source));

        const found = try linter.rows(held.source);

        errdefer std.debug.print("{s}{any}\n", .{ held.source, found });

        try std.testing.expectEqual(held.rows.len, found.len);

        for (held.rows, found) |wanted, row| {
            try std.testing.expectEqualStrings(wanted.name, row.name);
            try std.testing.expectEqual(wanted.line, row.offset);
        }
    }
}

test "linter resolves __path__ in package init modules only" {
    const gpa = std.testing.allocator;
    var linter = try Linter.create(gpa);
    defer linter.destroy(gpa);

    try std.testing.expect(is_package_init("__init__.py"));
    try std.testing.expect(is_package_init("pkg/__init__.py"));
    try std.testing.expect(is_package_init("pkg\\__init__.pyi"));
    try std.testing.expect(!is_package_init("pkg/mod.py"));

    const source = "x = __path__[0]\n";

    try std.testing.expect(linter.run_with(source, true));
    try std.testing.expectEqual(0, (try linter.rows(source)).len);

    try std.testing.expect(linter.run_with(source, false));

    const plain_rows = try linter.rows(source);

    try std.testing.expectEqual(1, plain_rows.len);
    try std.testing.expectEqualStrings("F821", plain_rows[0].name);
}

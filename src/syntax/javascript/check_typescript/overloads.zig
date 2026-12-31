const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Diagnostic = @import("../../diagnostic.zig").Diagnostic;
const Kind = @import("../kind.zig").Kind;
const Scratch = @import("../scratch.zig");
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const scan = @import("scan.zig");
const Tree = TreeType(Kind);
const SymbolTable = names.MemberTableType(SymbolEntry);
const offset_none = Scratch.offset_none;

const Flags = packed struct(u32) {
    abstract: bool = false,
    ambient: bool = false,
    constructor: bool = false,
    default: bool = false,
    exported: bool = false,
    implemented: bool = false,
    optional: bool = false,
    private: bool = false,
    protected: bool = false,
    static: bool = false,
    padding: u22 = 0,

    const compared: Flags = .{
        .abstract = true,
        .ambient = true,
        .exported = true,
        .optional = true,
        .private = true,
        .protected = true,
    };

    fn agrees(flags: *const Flags, other: Flags) bool {
        assert(flags.padding == 0);
        assert(other.padding == 0);

        const mask: u32 = @bitCast(compared);
        const first: u32 = @bitCast(flags.*);
        const second: u32 = @bitCast(other);

        return (first ^ second) & mask == 0;
    }
};

const Overload = struct {
    flags: Flags,
    name: u32,
    next: u32,
    node: u32,
};

const Symbol = struct {
    first: u32,
    implementation: u32 = offset_none,
    last: u32,
    next: u32,
    overloaded: bool align(4) = false,
};

const SymbolEntry = struct {
    constructor: bool align(4),
    static: bool,
    symbol: u32,
};

const Group = struct {
    ambient: bool,
    anonymous: u32 = offset_none,
    auto_exported: ?bool = null,
    container: u32,
    context: *const Context,
    kind: Diagnostic.Kind,
    outcome: *Structure,
    symbols: u32 = offset_none,
    table: SymbolTable = .empty,
    tree: *Tree,

    fn at(group: *const Group, offset: u32) *Overload {
        assert(offset != offset_none);

        return group.context.scratch.at(Overload, offset);
    }

    fn symbol_at(group: *const Group, offset: u32) *Symbol {
        assert(offset != offset_none);

        return group.context.scratch.at(Symbol, offset);
    }

    fn collect(group: *Group) bool {
        const tree = group.tree;

        assert(group.container < tree.count());
        assert(group.symbols == offset_none);

        var child = tree.child_first_of(group.container);

        for (0..tree.count()) |_| {
            const held = child orelse break;

            child = tree.sibling_next_of(held);

            if (!group.add(group.classify(held) orelse continue)) {
                nodes.record_exhausted(group.outcome);

                return false;
            }
        }

        return true;
    }

    fn classify(group: *Group, child: u32) ?Overload {
        assert(child < group.tree.count());
        assert(group.tree.parent_of(child) == group.container);

        if (group.tree.kind_at(group.container) == .class_body) {
            return class_overload(group.context, group.tree, child);
        }

        return switch (group.tree.kind_at(group.container)) {
            .interface_body, .object_type => type_overload(group.context, group.tree, child),
            else => group.function_overload(child),
        };
    }

    fn function_overload(group: *Group, statement: u32) ?Overload {
        const context = group.context;
        const tree = group.tree;

        assert(statement < tree.count());
        assert(context.dialect.typed());

        const exported = tree.kind_at(statement) == .export_statement;
        const default = exported and is_default(context, tree, statement);
        const inner = if (exported) tree.child_first_of(statement) else statement;
        const declared = tree.kind_at(inner orelse return null) == .ambient_declaration;
        const node = (if (declared) tree.child_first_of(inner.?) else inner) orelse return null;

        const implemented = switch (tree.kind_at(node)) {
            .function_signature => false,
            .function_declaration, .generator_function_declaration => true,
            .function_expression, .generator_function => blk: {
                if (!default) return null;

                break :blk true;
            },
            else => return null,
        };

        const name = scan.child_of_kind(tree, node, .identifier_node) orelse
            scan.child_of_kind(tree, node, .undefined);

        if (name == null) {
            if (!default) return null;
        }

        return .{
            .flags = .{
                .ambient = declared or group.ambient,
                .default = default,
                .exported = exported or (!declared and group.exports_all()),
                .implemented = implemented,
            },
            .name = name orelse name_none,
            .next = offset_none,
            .node = if (name == null) statement else node,
        };
    }

    fn exports_all(group: *Group) bool {
        assert(group.container < group.tree.count());
        assert(group.context.dialect.typed());

        if (!group.ambient) return false;
        if (group.auto_exported) |known| return known;

        const exported = scan.declarations_auto_exported(
            group.context,
            group.tree,
            group.container,
        );

        group.auto_exported = exported;

        return exported;
    }

    fn add(group: *Group, overload: Overload) bool {
        assert(overload.next == offset_none);
        assert(overload.node < group.tree.count());

        if (overload.flags.default) {
            if (overload.name != name_none) {
                if (group.anonymous != offset_none) {
                    if (!group.append(overload, group.anonymous)) return false;
                }
            }
        }

        return group.append(overload, group.find(overload));
    }

    fn append(group: *Group, overload: Overload, found: u32) bool {
        const scratch = group.context.scratch;

        assert(found == offset_none or found < scratch.used);
        assert(overload.next == offset_none);
        assert(overload.node < group.tree.count());

        const offset = scratch.create(Overload, overload) orelse return false;

        if (found == offset_none) return group.open(overload, offset);

        const symbol = group.symbol_at(found);

        group.check_duplicate(symbol, overload);
        group.check_previous(symbol, overload);
        group.at(symbol.last).next = offset;
        symbol.last = offset;
        note_overload(symbol, overload, offset);

        return true;
    }

    fn open(group: *Group, overload: Overload, offset: u32) bool {
        const scratch = group.context.scratch;

        assert(offset < scratch.used);
        assert(overload.next == offset_none);

        const symbol = scratch.create(Symbol, .{
            .first = offset,
            .last = offset,
            .next = group.symbols,
        }) orelse return false;

        note_overload(group.symbol_at(symbol), overload, offset);
        group.symbols = symbol;

        if (overload.name == name_none) {
            group.anonymous = symbol;

            return true;
        }

        if (names.symbol_name(group.context, group.tree, overload.name) == null) return true;

        return group.table.insert(group.context, group.tree, overload.name, .{
            .constructor = overload.flags.constructor,
            .static = overload.flags.static,
            .symbol = symbol,
        });
    }

    fn find(group: *const Group, overload: Overload) u32 {
        const context = group.context;
        const tree = group.tree;

        assert(context.tokens.len == context.raw.len);
        assert(overload.node < tree.count());

        if (overload.name == name_none) return group.anonymous;

        const name = names.symbol_name(context, tree, overload.name) orelse return offset_none;
        var matches = group.table.find(context, tree, &name);

        for (0..tree.count() + 1) |_| {
            const entry = matches.next() orelse return offset_none;
            if (entry.value.constructor != overload.flags.constructor) continue;
            if (entry.value.static == overload.flags.static) return entry.value.symbol;
        }

        unreachable;
    }

    fn check_duplicate(group: *Group, symbol: *const Symbol, overload: Overload) void {
        assert(symbol.first != offset_none);
        assert(overload.node < group.tree.count());

        if (group.kind != .invalid_declaration) return;
        if (!overload.flags.implemented) return;
        if (symbol.implementation == offset_none) return;
        if (group.lenient(overload)) return;

        group.record(.duplicate_declaration, overload);
    }

    fn check_previous(group: *Group, symbol: *const Symbol, overload: Overload) void {
        assert(symbol.last != offset_none);
        assert(overload.node < group.tree.count());

        if (group.lenient(overload)) return;
        if (symbol.implementation != offset_none) {
            if (overload.flags.implemented) return;
        }

        const previous = group.at(symbol.last).*;
        if (group.lenient(previous)) return;
        if (group.adjacent(&.{ .overload = overload, .previous = previous })) return;

        group.report_missing(previous);
    }

    fn lenient(group: *const Group, overload: Overload) bool {
        assert(overload.node < group.tree.count());
        assert(group.container < group.tree.count());

        if (group.ambient) return true;
        if (overload.flags.ambient) return true;

        return switch (group.tree.kind_at(group.container)) {
            .interface_body, .object_type => true,
            else => false,
        };
    }

    fn adjacent(
        group: *const Group,
        options: *const struct { overload: Overload, previous: Overload },
    ) bool {
        assert(options.overload.node < group.tree.count());
        assert(options.previous.node < group.tree.count());

        const next = group.sibling_after(options.previous) orelse return false;

        return next == options.overload.node or
            group.statement_inner(next) == options.overload.node;
    }

    fn sibling_after(group: *const Group, overload: Overload) ?u32 {
        const tree = group.tree;

        assert(group.container < overload.node);
        assert(overload.node < tree.count());

        const start = group.member_of(overload);
        var held = tree.sibling_next_of(start) orelse return null;

        for (0..tree.count()) |_| {
            if (tree.kind_at(held) != .decorator) break;

            held = tree.sibling_next_of(held) orelse return null;
        }

        if (tree.kind_at(group.container) != .class_body) return held;

        const limit = tree.at(held).token_start;
        const from = tree.at(start).token_end;
        const own: u32 = @intFromBool(!overload.flags.implemented);

        if (semicolon_count(group.context, .{ .from = from, .limit = limit }) > own) return null;
        return held;
    }

    fn member_of(group: *const Group, overload: Overload) u32 {
        const tree = group.tree;

        assert(overload.node < tree.count());
        assert(group.container < overload.node);

        var held = overload.node;

        for (0..4) |_| {
            const parent = tree.parent_of(held).?;
            if (parent == group.container) return held;

            held = parent;
        }

        unreachable;
    }

    fn statement_inner(group: *const Group, statement: u32) u32 {
        const tree = group.tree;

        assert(statement < tree.count());
        assert(tree.parent_of(statement) == group.container);

        var held = statement;

        for (0..2) |_| {
            switch (tree.kind_at(held)) {
                .ambient_declaration, .export_statement => {
                    held = tree.child_first_of(held) orelse return held;
                },
                else => return held,
            }
        }

        return held;
    }

    fn report_missing(group: *Group, overload: Overload) void {
        assert(overload.node < group.tree.count());
        assert(!group.lenient(overload));

        if (group.sibling_after(overload)) |sibling| {
            if (group.classify(sibling)) |next| {
                if (group.report_mismatch(&.{ .next = next, .overload = overload })) return;
            }
        }

        group.report(overload);
    }

    fn report_mismatch(
        group: *Group,
        options: *const struct { next: Overload, overload: Overload },
    ) bool {
        const tree = group.tree;

        assert(options.overload.node < options.next.node);
        assert(options.next.node < tree.count());

        if (options.overload.name != name_none) {
            if (options.next.name != name_none) {
                if (options.overload.flags.constructor != options.next.flags.constructor) {
                    return false;
                }

                const context = group.context;

                if (names.symbols_equal(context, tree, .{
                    options.overload.name,
                    options.next.name,
                })) {
                    if (options.overload.flags.static != options.next.flags.static) {
                        group.report(options.next);
                    }

                    return true;
                }
            }
        }

        if (!options.next.flags.implemented) return false;

        group.report(options.next);

        return true;
    }

    fn check_symbols(group: *Group) void {
        const limit = group.context.scratch.used;

        assert(limit <= group.context.scratch.bytes.len);
        assert(group.symbols == offset_none or group.symbols < limit);

        var offset = group.symbols;

        for (0..limit + 1) |_| {
            if (offset == offset_none) return;

            const symbol = group.symbol_at(offset);
            const last = group.at(symbol.last).*;

            if (!group.lenient(last)) {
                const complete = last.flags.implemented or
                    last.flags.abstract or
                    last.flags.optional;

                if (!complete) group.report_missing(last);
            }

            if (symbol.overloaded) group.check_agreement(symbol);

            offset = symbol.next;
        }

        unreachable;
    }

    fn check_agreement(group: *Group, symbol: *const Symbol) void {
        const limit = group.context.scratch.used;

        assert(symbol.overloaded);
        assert(symbol.first < limit);

        const canonical = if (symbol.implementation == offset_none)
            symbol.first
        else
            symbol.implementation;

        const expected = group.at(canonical).flags;
        var offset = symbol.first;

        for (0..limit + 1) |_| {
            if (offset == offset_none) return;

            const overload = group.at(offset).*;

            if (!overload.flags.agrees(expected)) group.report(overload);

            offset = overload.next;
        }

        unreachable;
    }

    fn report(group: *Group, overload: Overload) void {
        assert(overload.node < group.tree.count());
        assert(group.container < overload.node);

        group.record(group.kind, overload);
    }

    fn record(group: *Group, kind: Diagnostic.Kind, overload: Overload) void {
        const tree = group.tree;

        assert(overload.node < tree.count());
        assert(overload.name == name_none or overload.name > overload.node);

        const named = overload.name != name_none and !overload.flags.constructor;
        const node = if (named) overload.name else overload.node;
        const start = tree.at(node).token_start;

        scan.record_semantic(group.context, tree, group.outcome, kind, start);
    }
};

const name_none: u32 = std.math.maxInt(u32);

pub fn check_node(context: *const Context, tree: *Tree, outcome: *Structure, node: u32) void {
    assert(node < tree.count());
    assert(context.dialect.typed());

    const kind: Diagnostic.Kind = switch (tree.kind_at(node)) {
        .program, .statement_block, .switch_case, .switch_default => .invalid_declaration,
        .class_body, .interface_body, .object_type => .invalid_class_member,
        else => return,
    };

    const scratch = context.scratch;
    const mark = scratch.used;
    defer scratch.release(mark);

    var group: Group = .{
        .ambient = scan.in_ambient_context(context, tree, node),
        .container = node,
        .context = context,
        .kind = kind,
        .outcome = outcome,
        .tree = tree,
    };

    if (group.collect()) group.check_symbols();
}

fn note_overload(symbol: *Symbol, overload: Overload, offset: u32) void {
    assert(offset != offset_none);
    assert(symbol.first <= offset);

    if (!overload.flags.implemented) {
        symbol.overloaded = true;
    } else if (symbol.implementation == offset_none) {
        symbol.implementation = offset;
    } else {}
}

fn class_overload(context: *const Context, tree: *const Tree, member: u32) ?Overload {
    assert(member < tree.count());
    assert(context.tokens.len == context.raw.len);

    const kind = tree.kind_at(member);

    switch (kind) {
        .abstract_method_signature, .method_definition, .method_signature => {},
        else => return null,
    }

    if (scan.accessor_kind(context, tree, member) != .none) return null;

    const key = scan.member_key_node(tree, member) orelse return null;
    const start = scan.member_modifiers_start(tree, member);
    const end = tree.at(key).token_start;

    return .{
        .flags = .{
            .abstract = scan.word_in_range(
                context,
                .{ .end = end, .start = start },
                "abstract",
            ) != null,
            .constructor = scan.is_constructor_member(context, tree, member),
            .implemented = kind == .method_definition and
                scan.has_child_kind(tree, member, .statement_block),
            .optional = method_is_optional(context, tree, .{ .key = key, .member = member }),
            .private = scan.word_in_range(
                context,
                .{ .end = end, .start = start },
                "private",
            ) != null,
            .protected = scan.word_in_range(
                context,
                .{ .end = end, .start = start },
                "protected",
            ) != null,
            .static = scan.token_in_range(
                context,
                .{ .end = end, .start = start },
                .static_keyword,
            ) != null,
        },
        .name = key,
        .next = offset_none,
        .node = member,
    };
}

fn type_overload(context: *const Context, tree: *const Tree, member: u32) ?Overload {
    assert(member < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(member) != .method_signature) return null;
    if (scan.accessor_kind(context, tree, member) != .none) return null;

    const key = scan.member_key_node(tree, member) orelse return null;

    return .{
        .flags = .{
            .optional = method_is_optional(context, tree, .{ .key = key, .member = member }),
        },
        .name = key,
        .next = offset_none,
        .node = member,
    };
}

fn semicolon_count(context: *const Context, bounds: struct { from: u32, limit: u32 }) u32 {
    assert(bounds.from <= bounds.limit);
    assert(bounds.limit <= context.raw.len);

    var count: u32 = 0;

    for (context.raw[bounds.from..bounds.limit]) |kind| {
        if (kind == .semicolon) count += 1;
    }

    assert(count <= bounds.limit - bounds.from);

    return count;
}

fn is_default(context: *const Context, tree: *const Tree, statement: u32) bool {
    assert(statement < tree.count());
    assert(tree.kind_at(statement) == .export_statement);

    const span = tree.at(statement);

    const second = scan.significant_next(context, .{
        .from = span.token_start + 1,
        .limit = span.token_end,
    }) orelse
        return false;

    return context.raw[second] == .default_keyword;
}

fn method_is_optional(
    context: *const Context,
    tree: *const Tree,
    options: struct { key: u32, member: u32 },
) bool {
    assert(options.member < tree.count());
    assert(options.key < tree.count());

    const limit = if (scan.child_of_kind(tree, options.member, .type_parameters)) |parameters|
        tree.at(parameters).token_start
    else if (scan.child_of_kind(tree, options.member, .formal_parameters)) |parameters|
        tree.at(parameters).token_start
    else
        tree.at(options.member).token_end;

    const after = scan.significant_next(context, .{
        .from = tree.at(options.key).token_end,
        .limit = limit,
    }) orelse return false;

    return context.raw[after] == .question;
}

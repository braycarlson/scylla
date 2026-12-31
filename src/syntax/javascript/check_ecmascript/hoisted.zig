const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Scratch = @import("../scratch.zig");
const TreeType = @import("../../tree.zig").TreeType;
const TrieType = @import("../trie.zig").TrieType;
const names = @import("names.zig");
const nodes = @import("nodes.zig");
const tokens = @import("tokens.zig");
const Tree = TreeType(Kind);
const offset_none = Scratch.offset_none;

pub const Hoisted = struct {
    collected: bool = false,
    count: u32 = 0,
    first: u32 = offset_none,

    pub fn collect(hoisted: *Hoisted, context: *const Context, tree: *const Tree) void {
        const scratch = context.scratch;

        assert(tree.count() > 0);
        assert(hoisted.count == 0 or hoisted.collected);

        if (hoisted.collected) return;

        hoisted.collected = true;

        const used = scratch.used;
        var barriers: Barriers = .empty;

        for (0..tree.count()) |position| {
            const node: u32 = @intCast(position);

            switch (tree.kind_at(node)) {
                .for_in_statement => {
                    const kind = nodes.for_in_declaration_kind(context, tree, node);
                    if (kind != .variable_declaration) continue;

                    const pattern = tree.child_first_of(node) orelse continue;

                    hoisted.collect_pattern(context, tree, .{
                        .barrier = barrier_of(context, tree, &barriers, node),
                        .pattern = pattern,
                        .statement = node,
                    });
                },
                .variable_declaration => hoisted.collect_declarators(context, tree, .{
                    .barrier = barrier_of(context, tree, &barriers, node),
                    .statement = node,
                }),
                else => {},
            }
        }

        scratch.release(used);

        std.sort.pdq(Entry, hoisted.entries(scratch), {}, Entry.before);
    }

    fn collect_declarators(
        hoisted: *Hoisted,
        context: *const Context,
        tree: *const Tree,
        declared: Declared,
    ) void {
        assert(tree.kind_at(declared.statement) == .variable_declaration);
        assert(hoisted.collected);

        var child = tree.child_first_of(declared.statement);

        for (0..tree.count()) |_| {
            const declarator = child orelse return;

            child = tree.sibling_next_of(declarator);

            if (tree.kind_at(declarator) != .variable_declarator) continue;

            const pattern = tree.child_first_of(declarator) orelse continue;

            hoisted.collect_pattern(context, tree, .{
                .barrier = declared.barrier,
                .pattern = pattern,
                .statement = declared.statement,
            });
        }

        unreachable;
    }

    fn collect_pattern(
        hoisted: *Hoisted,
        context: *const Context,
        tree: *const Tree,
        bound: Bound,
    ) void {
        assert(bound.statement < bound.pattern);
        assert(hoisted.collected);

        var targets: nodes.PatternBindings = .init(tree, bound.pattern);

        for (0..tree.count()) |_| {
            const name = targets.next(tree) orelse return;
            if (context.node_text(tree, name).len == 0) continue;

            const offset = context.scratch.create_kept(Entry, .{
                .barrier = bound.barrier,
                .hash = names.hash_of(names.name_atom(context, tree, name)),
                .name = name,
                .statement = bound.statement,
            }) orelse return;

            hoisted.count += 1;
            hoisted.first = offset;
        }

        unreachable;
    }

    fn entries(hoisted: *const Hoisted, scratch: *Scratch) []Entry {
        assert(hoisted.collected);

        if (hoisted.count == 0) return &.{};

        return scratch.slice_at(Entry, .{
            .count = hoisted.count,
            .offset = hoisted.first,
        });
    }

    pub fn find(
        hoisted: *const Hoisted,
        context: *const Context,
        tree: *const Tree,
        wanted: Wanted,
    ) Matches {
        assert(wanted.root < tree.count());
        assert(hoisted.collected);

        const atom = names.name_atom(context, tree, wanted.name);
        const hash = names.hash_of(atom);
        const held = hoisted.entries(context.scratch);
        const from: Position = .{ .hash = hash, .name = wanted.root };

        return .{
            .atom = atom,
            .context = context,
            .entries = held[std.sort.partitionPoint(Entry, held, from, Entry.precedes)..],
            .hash = hash,
            .last = tree.descendant_last_of(wanted.root),
            .root = wanted.root,
            .tree = tree,
        };
    }
};

pub const Matches = struct {
    atom: tokens.NameAtom,
    context: *const Context,
    entries: []const Entry,
    hash: u32,
    last: u32,
    root: u32,
    tree: *const Tree,

    pub fn next(matches: *Matches) ?u32 {
        assert(matches.root <= matches.last);
        assert(matches.last < matches.tree.count());

        for (0..matches.entries.len + 1) |_| {
            if (matches.entries.len == 0) return null;

            const entry = &matches.entries[0];
            if (entry.hash != matches.hash) return null;
            if (entry.name > matches.last) return null;

            const reached = entry.statement == matches.root or entry.barrier < matches.root;

            if (!reached) {
                const from: Position = .{
                    .hash = matches.hash,
                    .name = matches.tree.descendant_last_of(entry.barrier) + 1,
                };

                matches.skip(from);

                continue;
            }

            matches.entries = matches.entries[1..];

            const held = names.name_atom(matches.context, matches.tree, entry.name);
            if (tokens.name_eql(&.{ .first = held, .second = matches.atom })) return entry.name;
        }

        unreachable;
    }

    fn skip(matches: *Matches, from: Position) void {
        const held = matches.entries;
        const first = std.sort.partitionPoint(Entry, held, from, Entry.precedes);

        assert(first > 0);
        assert(first <= held.len);

        matches.entries = held[first..];
    }
};

pub const Wanted = struct {
    name: u32,
    root: u32,
};

const Barrier = struct {
    node: u32,
};

const Barriers = TrieType(Barrier);

const Bound = struct {
    barrier: u32,
    pattern: u32,
    statement: u32,
};

const Declared = struct {
    barrier: u32,
    statement: u32,
};

const Entry = struct {
    barrier: u32,
    hash: u32,
    name: u32,
    statement: u32,

    fn before(_: void, left: Entry, right: Entry) bool {
        assert(left.statement <= left.name);
        assert(right.statement <= right.name);

        if (left.hash != right.hash) return left.hash < right.hash;
        return left.name < right.name;
    }

    fn precedes(from: Position, entry: Entry) bool {
        assert(entry.statement <= entry.name);

        if (entry.hash != from.hash) return entry.hash < from.hash;
        return entry.name < from.name;
    }
};

const Position = struct {
    hash: u32,
    name: u32,
};

const steps_kept_min: u32 = 8;

fn barrier_of(
    context: *const Context,
    tree: *const Tree,
    barriers: *Barriers,
    statement: u32,
) u32 {
    const scratch = context.scratch;

    assert(statement < tree.count());
    assert(statement > 0);

    var inner = statement;
    var barrier: u32 = 0;
    var steps: u32 = 0;

    for (0..tree.count()) |_| {
        if (barriers.first(scratch, inner)) |held| {
            barrier = held.node;

            break;
        }

        const parent = tree.parent_of(inner) orelse break;

        if (!nodes.Statements.descends(tree, inner)) {
            barrier = parent;

            break;
        }

        inner = parent;
        steps += 1;
    }

    if (steps < steps_kept_min) return barrier;

    inner = statement;

    for (0..steps) |_| {
        if (barriers.insert(scratch, inner, .{ .node = barrier }) == null) return barrier;

        inner = tree.parent_of(inner).?;
    }

    return barrier;
}

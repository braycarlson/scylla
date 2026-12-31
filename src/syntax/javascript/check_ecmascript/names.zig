const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const TrieType = @import("../trie.zig").TrieType;
const nodes = @import("nodes.zig");
const tokens = @import("tokens.zig");
const Tree = TreeType(Kind);

pub fn TableType(comptime Value: type) type {
    return struct {
        entries: Entries,

        pub const Held = Entries.Entry;
        const Entries = TrieType(Entry);
        const Table = @This();

        pub const Entry = struct {
            name: u32,
            value: Value,
        };

        pub const Matches = struct {
            atom: tokens.NameAtom,
            context: *const Context,
            hashed: Entries.Matches,
            tree: *const Tree,

            pub fn next(matches: *Matches) ?*Entry {
                const scratch = matches.context.scratch;

                assert(matches.atom.text.len > 0);

                for (0..scratch.used + 1) |_| {
                    const entry = matches.hashed.advance(scratch) orelse return null;
                    const held = name_atom(matches.context, matches.tree, entry.name);
                    if (tokens.name_eql(&.{ .first = held, .second = matches.atom })) return entry;
                }

                unreachable;
            }
        };

        pub const empty: Table = .{ .entries = .empty };

        pub fn find(
            table: *const Table,
            context: *const Context,
            tree: *const Tree,
            name: u32,
        ) Matches {
            assert(name == name_default or name < tree.count());

            const atom = name_atom(context, tree, name);

            return .{
                .atom = atom,
                .context = context,
                .hashed = table.entries.find(context.scratch, hash_of(atom)),
                .tree = tree,
            };
        }

        pub fn insert(
            table: *Table,
            context: *const Context,
            tree: *const Tree,
            outcome: *Structure,
            name: u32,
            value: Value,
        ) void {
            assert(name == name_default or name < tree.count());

            const hash = hash_of(name_atom(context, tree, name));
            const entry: Entry = .{ .name = name, .value = value };
            const inserted = table.entries.insert(context.scratch, hash, entry);

            if (inserted == null) nodes.record_exhausted(outcome);
        }

        pub fn insert_kept(
            table: *Table,
            context: *const Context,
            tree: *const Tree,
            name: u32,
            value: Value,
        ) ?*Entry {
            assert(name < tree.count());

            const hash = hash_of(name_atom(context, tree, name));
            const entry: Entry = .{ .name = name, .value = value };

            return table.entries.insert_kept(context.scratch, hash, entry);
        }

        pub fn inserted_from(context: *const Context, offset: u32) []const Held {
            assert(offset <= context.scratch.used);
            assert(context.tokens.len == context.raw.len);

            return context.scratch.items_from(Held, offset);
        }
    };
}

pub const name_default: u32 = std.math.maxInt(u32);

pub fn hash_of(atom: tokens.NameAtom) u32 {
    assert(atom.text.len <= std.math.maxInt(u32));

    const hash = tokens.name_hash(&atom);
    const high: u32 = @intCast(hash >> 32);
    const low: u32 = @truncate(hash);
    return high ^ low;
}

pub fn name_atom(context: *const Context, tree: *const Tree, name: u32) tokens.NameAtom {
    assert(name == name_default or name < tree.count());

    if (name == name_default) return .{ .is_string = false, .text = "default" };
    return nodes.name_atom_of(context, tree, name);
}

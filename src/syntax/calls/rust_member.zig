const std = @import("std");
const assert = std.debug.assert;
const Inference = @import("rust_infer.zig").Inference;
const RustView = @import("../rust.zig").View;
const Type = rust_type.Type;
const child_count_max = @import("../view.zig").child_count_max;
const rust_builtin = @import("rust_builtin.zig");
const rust_library = @import("rust_library.zig");
const rust_lower = @import("rust_lower.zig");
const rust_name = @import("rust_name.zig");
const rust_type = @import("rust_type.zig");

pub const Block = struct {
    key: u64,
    node: u32,
    trait: u32,

    fn before(_: void, left: Block, right: Block) bool {
        assert(left.node > 0);
        assert(right.node > 0);

        if (left.trait != right.trait) return left.trait < right.trait;
        if (left.key != right.key) return left.key < right.key;
        return left.node < right.node;
    }

    fn order(wanted: Block, held: Block) std.math.Order {
        assert(held.node > 0);
        assert(wanted.node == 0);

        const traits = std.math.order(wanted.trait, held.trait);
        if (traits != .eq) return traits;
        return std.math.order(wanted.key, held.key);
    }

    fn order_node(node: u32, held: Block) std.math.Order {
        assert(node > 0);
        assert(held.node > 0);

        return std.math.order(node, held.node);
    }

    fn order_trait(wanted: Block, held: Block) std.math.Order {
        assert(held.node > 0);
        assert(wanted.trait > 0);

        return std.math.order(wanted.trait, held.trait);
    }
};

pub const Key = enum(u32) {
    blanket,
    array,
    bounded,
    callable,
    field,
    foreign,
    future,
    library,
    never,
    nominal,
    parameter,
    pointer,
    primitive,
    slice,
    trait,
    tuple,

    pub fn with(key: Key, datum: u32) u64 {
        assert(key != .blanket);
        assert(@backingInt(key) <= @backingInt(Key.tuple));

        return (@as(u64, @backingInt(key)) << 32) | datum;
    }
};

pub const Member = struct {
    key: u64,
    name: u32,
    node: u32,
    trait: u32 = 0,

    fn before(_: void, left: Member, right: Member) bool {
        assert(left.node > 0);
        assert(right.node > 0);

        if (left.name != right.name) return left.name < right.name;
        if (left.key != right.key) return left.key < right.key;
        return left.node < right.node;
    }

    fn order(wanted: Member, held: Member) std.math.Order {
        assert(held.node > 0);
        assert(wanted.node == 0);

        const names = std.math.order(wanted.name, held.name);
        if (names != .eq) return names;
        return std.math.order(wanted.key, held.key);
    }

    fn order_node(wanted: u32, held: Member) std.math.Order {
        assert(held.node > 0);
        assert(wanted > 0);

        return std.math.order(wanted, held.node);
    }

    fn order_trait(wanted: Member, held: Member) std.math.Order {
        assert(held.node > 0);
        assert(wanted.node == 0);

        const names = std.math.order(wanted.name, held.name);
        if (names != .eq) return names;

        const family: u32 = @truncate(held.key >> 32);

        return std.math.order(@as(u32, @backingInt(Key.trait)), family);
    }
};

const library_trait_bit: u32 = 1 << 31;

pub fn block_around(inference: *const Inference, node: u32) ?RustView {
    assert(node > 0);

    const view = inference.view_at(node);
    const above = view.parent() orelse return null;

    return switch (above.kind()) {
        .item_impl, .item_trait => above,
        else => null,
    };
}

pub fn blocks_of(inference: *const Inference, trait: u32, key: u64) []const Block {
    assert(key >> 32 <= @backingInt(Key.tuple));
    assert(trait > 0);
    assert(inference.storage.is_indexed);

    const held = inference.storage.blocks.const_slice();
    const wanted: Block = .{ .key = key, .node = 0, .trait = trait };
    const start, const stop = std.sort.equalRange(Block, held, wanted, Block.order);

    assert(start <= stop);

    return held[start..stop];
}

pub fn blocks_of_trait(inference: *const Inference, trait: u32) []const Block {
    assert(trait > 0);
    assert(inference.storage.is_indexed);

    const held = inference.storage.blocks.const_slice();
    const wanted: Block = .{ .key = 0, .node = 0, .trait = trait };
    const start, const stop = std.sort.equalRange(Block, held, wanted, Block.order_trait);

    assert(start <= stop);

    return held[start..stop];
}

pub fn index_build(inference: *Inference) void {
    const storage = inference.storage;

    assert(!storage.is_indexed);
    assert(storage.members.empty());

    for (&storage.identities, &rust_library.traits) |*identity, *trait| {
        identity.* = library_trait(trait.name);
    }

    traits_collect(inference);
    blocks_collect(inference);
    members_collect(inference);

    std.sort.pdq(Block, storage.blocks.slice(), {}, Block.before);
    std.sort.pdq(Member, storage.members.slice(), {}, Member.before);

    storage.is_indexed = true;
}

pub fn is_configured(inference: *const Inference, node: u32) bool {
    assert(node > 0);
    assert(node < inference.tree.count());

    var attributes = inference.view_at(node).children_of(.attribute);

    for (0..child_count_max) |_| {
        const attribute = attributes.next() orelse return false;
        const text = attribute.text(inference.front.source);
        if (std.mem.startsWith(u8, text, "#[cfg")) return true;
    }

    return false;
}

pub fn key_of(inference: *Inference, held: Type) u64 {
    const types = inference.types();

    assert(@backingInt(held) < types.terms.count());

    const current = types.peeled(held);
    const term = types.at(current);

    return switch (term.kind) {
        .array => Key.array.with(0),
        .associated => Key.parameter.with(term.node),
        .bounded => if (rust_builtin.is_object(inference, current))
            Key.bounded.with(term.datum)
        else
            Key.parameter.with(term.node),
        .callable => Key.callable.with(0),
        .foreign => Key.foreign.with(term.datum),
        .future => Key.future.with(0),
        .library => Key.library.with(term.datum),
        .never => Key.never.with(0),
        .nominal => Key.nominal.with(term.datum),
        .parameter => Key.parameter.with(term.datum),
        .pointer => Key.pointer.with(0),
        .primitive => Key.primitive.with(term.datum),
        .slice => Key.slice.with(0),
        .tuple => Key.tuple.with(term.count),
        .constant, .float, .integer, .projection, .reference, .unknown, .variable => 0,
    };
}

pub fn library_row_of(inference: *const Inference, identity: u32) ?*const rust_library.Trait {
    assert(identity > 0);
    assert(inference.storage.is_indexed);

    for (&inference.storage.identities, &rust_library.traits) |held, *trait| {
        if (held == identity) return trait;
    }

    return null;
}

pub fn library_trait(name: []const u8) u32 {
    assert(name.len > 0);

    const identity = rust_name.hash_of(name, true) | library_trait_bit;

    assert(identity >= library_trait_bit);

    return identity;
}

pub fn members_inside(
    inference: *const Inference,
    key: u64,
    options: struct { block: u32, name: u32 },
) []const Member {
    assert(options.name > 0);
    assert(key >> 32 <= @backingInt(Key.tuple));
    assert(options.block > 0);
    assert(options.block < inference.tree.count());

    const held = members_of(inference, options.name, key);
    const end = rust_lower.subtree_end(inference, options.block);
    const start = std.sort.lowerBound(Member, held, options.block, Member.order_node);
    const stop = std.sort.lowerBound(Member, held, end, Member.order_node);

    assert(start <= stop);

    return held[start..stop];
}

pub fn members_of(inference: *const Inference, name: u32, key: u64) []const Member {
    assert(name > 0);
    assert(key >> 32 <= @backingInt(Key.tuple));
    assert(inference.storage.is_indexed);

    const held = inference.storage.members.const_slice();

    assert(held.len <= inference.storage.members.capacity());

    const wanted: Member = .{ .key = key, .name = name, .node = 0 };
    const start, const stop = std.sort.equalRange(Member, held, wanted, Member.order);

    assert(start <= stop);

    return held[start..stop];
}

pub fn members_of_traits(inference: *const Inference, name: u32) []const Member {
    assert(name > 0);
    assert(inference.storage.is_indexed);

    const held = inference.storage.members.const_slice();

    assert(held.len <= inference.storage.members.capacity());

    const wanted: Member = .{ .key = 0, .name = name, .node = 0 };
    const start, const stop = std.sort.equalRange(Member, held, wanted, Member.order_trait);

    assert(start <= stop);

    return held[start..stop];
}

pub fn outside_trait(hash: u32) u32 {
    assert(hash > 0);

    const identity = hash | library_trait_bit;

    assert(identity >= library_trait_bit);

    return identity;
}

pub fn trait_before(inference: *const Inference, path: RustView) ?u32 {
    assert(path.kind() == .path);
    assert(path.index() > 0);

    const found = rust_name.found_of(inference.front, path, .type);
    const tail = found.tail orelse return null;
    if (tail + 1 != path.children_of(.path_segment).count()) return null;
    return identity_of(inference, found.item);
}

pub fn trait_identity_of(inference: *const Inference, path: RustView) ?u32 {
    assert(path.kind() == .path);
    assert(path.index() > 0);

    const found = rust_name.found_of(inference.front, path, .type);
    if (found.tail != null) return null;
    return identity_of(inference, found.item);
}

pub fn trait_of_block(inference: *const Inference, block: RustView) ?u32 {
    assert(block.kind() == .item_impl);
    assert(block.index() > 0);

    const path = block.child_first_of(.path) orelse return 0;

    return trait_identity_of(inference, path);
}

fn blocks_collect(inference: *Inference) void {
    const storage = inference.storage;

    assert(storage.blocks.empty());
    assert(storage.scopes.count() == 1);

    for (0..inference.front.node_count()) |index| {
        const node: u32 = @intCast(index);
        const kind = inference.tree.kind_at(node);

        if (kind == .item_macro) {
            const text = inference.view_at(node).text(inference.front.source);
            if (!std.mem.startsWith(u8, text, "macro_rules")) storage.has_macros = true;
            continue;
        }

        if (kind != .item_impl) continue;

        const view = inference.view_at(node);
        if (is_negative(view)) continue;

        const spelled = rust_lower.type_child_of(view) orelse continue;
        const trait = trait_of_block(inference, view) orelse continue;

        if (storage.blocks.full()) {
            storage.is_partial = true;
            return;
        }

        const mark = inference.mark();
        const itself = rust_lower.lowered(inference, .{ .node = spelled.index(), .scope = 0 });

        if (header_key_of(inference, view, itself)) |key| {
            storage.blocks.push(.{ .key = key, .node = node, .trait = trait });
        }

        inference.rewind(&mark);
    }
}

fn header_key_of(inference: *Inference, block: RustView, itself: Type) ?u64 {
    assert(block.kind() == .item_impl);
    assert(@backingInt(itself) < inference.types().terms.count());

    const key = key_of(inference, itself);
    if (key == 0) return null;
    if (key >> 32 != @backingInt(Key.parameter)) return key;

    const parameter = inference.view_at(@truncate(key));
    const generics = parameter.parent() orelse return key;
    const owner = generics.parent() orelse return key;

    return if (owner.index() == block.index()) 0 else key;
}

fn identity_of(inference: *const Inference, item: rust_name.Named) ?u32 {
    assert(inference.tree.count() > 0);
    assert(inference.tree.count() < library_trait_bit);

    const identity: ?u32 = switch (item) {
        .declared => |node| switch (inference.view_at(node).kind()) {
            .item_trait, .item_trait_alias => node,
            else => null,
        },
        .foreign => |hash| outside_trait(hash),
        .library => |library| library.trait_identity() | library_trait_bit,
        .itself, .primitive, .unknown => null,
    };

    if (identity) |held| assert(held > 0);

    return identity;
}

fn is_negative(block: RustView) bool {
    assert(block.kind() == .item_impl);
    assert(block.index() > 0);

    const path = block.child_first_of(.path) orelse return false;

    return block.raw[path.token_start() - 1] == .bang;
}

fn member_push(inference: *Inference, view: RustView, key: u64, trait: u32) void {
    assert(key >> 32 <= @backingInt(Key.tuple));
    assert(view.index() > 0);
    if (trait < library_trait_bit) assert(trait < inference.tree.count());

    const storage = inference.storage;

    assert(storage.members.count() <= storage.members.capacity());

    const signature = view.child_first_of(.signature);
    const holder = signature orelse view;
    const name = rust_name.name_of(holder, .ident) orelse return;

    if (storage.members.full()) {
        storage.is_partial = true;
        return;
    }

    storage.members.push(.{
        .key = key,
        .name = rust_name.hash_of(name.text(inference.front.source), false),
        .node = view.index(),
        .trait = trait,
    });
}

fn members_collect(inference: *Inference) void {
    const storage = inference.storage;

    assert(storage.members.empty());
    assert(!storage.is_indexed);

    for (0..inference.front.node_count()) |index| {
        const node: u32 = @intCast(index);

        switch (inference.tree.kind_at(node)) {
            .field => {
                const view = inference.view_at(node);
                if (rust_name.name_of(view, .ident) == null) continue;

                const fields = view.parent() orelse continue;
                const holder = fields.parent() orelse continue;

                member_push(inference, view, Key.field.with(holder.index()), 0);
            },
            .impl_item_const, .impl_item_fn, .impl_item_type => {
                const view = inference.view_at(node);
                const above = view.parent() orelse continue;
                const blocks = storage.blocks.const_slice();

                const held = std.sort.binarySearch(
                    Block,
                    blocks,
                    above.index(),
                    Block.order_node,
                ) orelse continue;

                member_push(inference, view, blocks[held].key, blocks[held].trait);
            },
            .trait_item_const, .trait_item_fn, .trait_item_type => {
                const view = inference.view_at(node);
                const above = view.parent() orelse continue;

                member_push(inference, view, Key.trait.with(above.index()), above.index());
            },
            .variant => {
                const view = inference.view_at(node);
                const above = view.parent() orelse continue;

                member_push(inference, view, Key.field.with(above.index()), 0);
            },
            else => {},
        }
    }
}

fn traits_collect(inference: *Inference) void {
    const front = inference.front;
    const storage = inference.storage;

    assert(storage.traits.count() == 0);
    assert(!storage.is_indexed);

    for (front.nodes_of(.import)) |node| {
        const view = inference.view_at(node);

        if (view.kind() == .use_glob) storage.has_globs = true;

        const holder = switch (view.kind()) {
            .use_glob => view.parent() orelse continue,
            .use_name, .use_rename => view,
            else => continue,
        };

        const name = rust_name.name_of(holder, .ident) orelse continue;
        const text = name.text(front.source);
        const is_prelude = view.kind() == .use_glob and std.mem.eql(u8, text, "prelude");

        for (&rust_library.traits, 0..) |*trait, index| {
            const is_taken = if (view.kind() == .use_glob)
                is_prelude and std.mem.eql(u8, trait.module, "io")
            else
                std.mem.eql(u8, trait.name, text);
            if (is_taken) storage.traits.set(index);
        }
    }
}

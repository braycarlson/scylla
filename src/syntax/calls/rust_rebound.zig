const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Inference = @import("rust_infer.zig").Inference;
const RustView = @import("../rust.zig").View;
const rust_name = @import("rust_name.zig");
const rust_value = @import("rust_value.zig");

const Mention = struct {
    name: u32,
    position: u32,

    fn before(_: void, left: Mention, right: Mention) bool {
        assert(left.name > 0);
        assert(right.name > 0);

        return left.order(right) == .lt;
    }

    fn order(wanted: Mention, held: Mention) std.math.Order {
        assert(held.name > 0);
        assert(wanted.name > 0);

        const names = std.math.order(wanted.name, held.name);
        if (names != .eq) return names;
        return std.math.order(wanted.position, held.position);
    }
};

pub const Rebound = struct {
    is_full: bool = false,
    is_met: bool = false,
    is_read: bool = false,
    mentions: ArrayType(Mention),

    pub fn init(gpa: std.mem.Allocator) std.mem.Allocator.Error!Rebound {
        comptime assert(mentions_max > 0);

        const mentions: ArrayType(Mention) = try .init(gpa, mentions_max);

        assert(mentions.empty());

        return .{ .mentions = mentions };
    }

    pub fn deinit(rebound: *Rebound, gpa: std.mem.Allocator) void {
        assert(rebound.mentions.capacity() == mentions_max);

        rebound.mentions.deinit(gpa);
        rebound.* = undefined;
    }

    pub fn clear(rebound: *Rebound) void {
        rebound.is_full = false;
        rebound.is_met = false;
        rebound.is_read = false;
        rebound.mentions.clear();

        assert(rebound.mentions.empty());
    }

    fn collect(rebound: *Rebound, inference: *const Inference) void {
        assert(!rebound.is_read);
        assert(rebound.mentions.empty());

        rebound.is_read = true;

        for (0..inference.tree.count()) |node| {
            if (inference.tree.kind_at(@intCast(node)) != .stmt_macro) continue;

            rebound.mention(inference, inference.view_at(@intCast(node)));
        }

        std.sort.pdq(Mention, rebound.mentions.slice(), {}, Mention.before);
    }

    fn mention(rebound: *Rebound, inference: *const Inference, invoked: RustView) void {
        assert(invoked.kind() == .stmt_macro);
        assert(invoked.token_end() <= invoked.raw.len);

        const macro = invoked.child_first_of(.macro) orelse return;
        const path = macro.child_first_of(.path) orelse return;
        if (rust_name.library_macro_of(inference.front, path) != null) return;

        for (path.token_end()..invoked.token_end()) |position| {
            if (invoked.raw[position] != .identifier) continue;

            if (rebound.mentions.full()) {
                rebound.is_full = true;
                return;
            }

            const name = invoked.tokens[position].text(inference.front.source);

            rebound.mentions.push(.{
                .name = rust_name.hash_of(name, false),
                .position = @intCast(position),
            });
        }
    }
};

const mentions_max: u32 = 1 << 12;

pub fn is_rebound(
    inference: *Inference,
    options: *const struct { declared: u32, node: u32 },
) bool {
    assert(options.declared > inference.root);
    assert(options.node > inference.root);

    if (!rust_value.is_rebinding(inference.storage, inference.front)) return false;

    const rebound = &inference.storage.rebound;
    if (!rebound.is_read) rebound.collect(inference);

    const pattern = inference.view_at(options.declared);
    const name = rust_name.name_of(pattern, .ident) orelse return false;
    const mentions = rebound.mentions.const_slice();

    const wanted: Mention = .{
        .name = rust_name.hash_of(name.text(inference.front.source), false),
        .position = pattern.token_end(),
    };

    const index = std.sort.lowerBound(Mention, mentions, wanted, Mention.order);
    const stop = inference.view_at(options.node).token_start();

    const is_mentioned = index < mentions.len and
        mentions[index].name == wanted.name and mentions[index].position < stop;

    const is_found = is_mentioned or rebound.is_full;
    if (is_found) rebound.is_met = true;

    return is_found;
}

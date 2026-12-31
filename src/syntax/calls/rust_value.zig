const std = @import("std");
const assert = std.debug.assert;
const Front = @import("../front.zig").Front;
const Inference = @import("rust_infer.zig").Inference;
const RustView = @import("../rust.zig").View;
const Storage = @import("rust_infer.zig").Storage;
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const rust_name = @import("rust_name.zig");
const rust_walk = @import("rust_walk.zig");
const locals_max: u32 = 8;

pub fn called_by(storage: *Storage, front: *const Front, call: RustView) ?RustView {
    assert(front.language == .rust);
    assert(call.index() > 0);

    if (call.kind() != .expr_call) return null;
    if (storage.is_rebound orelse false) return null;

    var current = plain_of(rust_walk.operand_of(call) orelse return null);
    var found: ?RustView = null;

    for (0..locals_max) |_| {
        const value = value_of(front, current) orelse return found;
        if (value.kind() != .expr_path) return null;

        if (is_rebinding(storage, front)) return null;

        current = value;
        found = value;
    }

    return null;
}

pub fn is_rebinding(storage: *Storage, front: *const Front) bool {
    assert(front.language == .rust);
    assert(front.node_count() > 0);

    if (storage.is_rebound == null) storage.is_rebound = has_rebinding(front);

    return storage.is_rebound.?;
}

pub fn take(inference: *Inference, call: u32) void {
    assert(call > inference.root);
    assert(call < inference.tree.count());

    const slot = inference.slot_at(call);
    const is_solved = slot.function > 0 or slot.is_outside;
    if (is_solved) return;

    const view = inference.view_at(call);
    const value = called_by(inference.storage, inference.front, view) orelse return;
    const held = inference.slot_at(value.index());
    if (held.is_guess) return;

    slot.function = held.function;
}

fn has_rebinding(front: *const Front) bool {
    assert(front.language == .rust);
    assert(front.node_count() > 0);

    const file = (front.view(0) orelse return true).rust;

    for (0..file.tree.count()) |node| {
        if (file.tree.kind_at(@intCast(node)) != .item_macro) continue;
        if (rebinds(file.at(@intCast(node)))) return true;
    }

    return false;
}

fn plain_of(held: RustView) RustView {
    assert(held.index() > 0);
    assert(held.index() < held.tree.count());

    var current = held;

    for (0..frame_depth_max) |_| {
        switch (current.kind()) {
            .expr_group, .expr_paren => current = rust_walk.operand_of(current) orelse return held,
            else => return current,
        }
    }

    return held;
}

fn rebinds(definition: RustView) bool {
    assert(definition.kind() == .item_macro);
    assert(definition.token_end() <= definition.raw.len);

    var is_pattern = false;

    for (definition.raw[definition.token_start()..definition.token_end()]) |kind| {
        switch (kind) {
            .dollar => if (is_pattern) return true,
            .equal, .semicolon => is_pattern = false,
            .let_keyword => is_pattern = true,
            else => {},
        }
    }

    return false;
}

fn value_of(front: *const Front, held: RustView) ?RustView {
    assert(front.language == .rust);
    assert(held.index() < held.tree.count());

    if (held.kind() != .expr_path) return null;

    const path = held.child_first_of(.path) orelse return null;
    if (path.token_end() - path.token_start() != 1) return null;

    const name = front.tokens()[path.token_start()].text(front.source);
    if (std.ascii.isUpper(name[0])) return null;

    const pattern = switch (rust_name.found_of(front, path, .value).item) {
        .declared => |node| path.at(node),
        else => return null,
    };

    if (pattern.kind() != .pat_ident) return null;

    const local = pattern.parent() orelse return null;
    if (local.kind() != .local) return null;
    if (local.child_first_of(.attribute) != null) return null;

    const value = rust_walk.value_after(&.{ .target = pattern, .view = local }) orelse return null;

    return plain_of(value);
}

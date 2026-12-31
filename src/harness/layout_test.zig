const std = @import("std");
const EventsType = @import("../syntax.zig").tree.EventsType;
const Token = @import("../syntax.zig").Token;
const TreeType = @import("../syntax.zig").tree.TreeType;
const css = @import("../syntax.zig").css.semantic;
const frame_depth_max = @import("../syntax.zig").tree.frame_depth_max;
const go = @import("../syntax.zig").go.semantic;
const javascript = @import("../syntax.zig").javascript.semantic;
const odin = @import("../syntax.zig").odin.semantic;
const python = @import("../syntax.zig").python.semantic;
const rust = @import("../syntax.zig").rust.semantic;
const rust_kind = @import("../syntax.zig").rust.kind;
const zig = @import("../syntax.zig").zig.semantic;

test "the hot rows hold their size" {
    try std.testing.expectEqual(12, @sizeOf(Token));
    try std.testing.expectEqual(24, @sizeOf(TreeType(rust_kind.Kind).Node));
    try std.testing.expectEqual(24, @sizeOf(css.Definition));
    try std.testing.expectEqual(44, @sizeOf(go.Semantic.Binding));
    try std.testing.expectEqual(32, @sizeOf(go.Semantic.Reference));
    try std.testing.expectEqual(44, @sizeOf(javascript.Semantic.Binding));
    try std.testing.expectEqual(32, @sizeOf(javascript.Semantic.Reference));
    try std.testing.expectEqual(44, @sizeOf(odin.Semantic.Binding));
    try std.testing.expectEqual(56, @sizeOf(python.Semantic.Binding));
    try std.testing.expectEqual(44, @sizeOf(python.Semantic.Reference));
    try std.testing.expectEqual(44, @sizeOf(rust.Semantic.Binding));
    try std.testing.expectEqual(44, @sizeOf(zig.Semantic.Binding));
}

test "the replay stacks live on the reserved table" {
    const Events = EventsType(rust_kind.Kind);
    const gpa = std.testing.allocator;
    var events: Events = undefined;

    try events.init(gpa, 2 * frame_depth_max);
    defer events.deinit(gpa);

    const chain = std.mem.sliceAsBytes(events.chain);
    const frames = std.mem.sliceAsBytes(events.frames);
    const open = std.mem.sliceAsBytes(events.open);

    try std.testing.expectEqual(80, @sizeOf(Events));
    try std.testing.expectEqual(327_680, chain.len + frames.len + open.len);
}

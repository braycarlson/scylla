const std = @import("std");
const assert = std.debug.assert;
const Front = @import("../front.zig").Front;
const View = @import("../view.zig").View;
const none = @import("../semantic.zig").none;

pub fn function_valued_of(front: *const Front, binding: u32) ?View {
    assert(front.language == .odin);
    assert(binding < front.bindings().count());

    const semantic = switch (front.bindings()) {
        .odin => |held| held,
        else => unreachable,
    };

    const node = semantic.extension.values[binding];
    if (node == none) return null;

    const value = front.view(node) orelse return null;
    return if (value.as_function() == null) null else value;
}

const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../javascript.zig").Kind;
const suffix = "_keyword";
const tag_bytes_max: u32 = 64;

pub fn kind_of(name: []const u8) Kind {
    assert(name.len > 0);

    var held: [tag_bytes_max]u8 = undefined;
    if (name.len + suffix.len > held.len) return .identifier;

    const tag = std.mem.print(&held, "{s}{s}", .{ name, suffix }) catch unreachable;

    assert(tag.len == name.len + suffix.len);

    return std.meta.stringToEnum(Kind, tag) orelse .identifier;
}

test "a method name takes the kind of its keyword" {
    try std.testing.expectEqual(Kind.delete_keyword, kind_of("delete"));
    try std.testing.expectEqual(Kind.identifier, kind_of("deleted"));
    try std.testing.expectEqual(Kind.identifier, kind_of("name"));
}

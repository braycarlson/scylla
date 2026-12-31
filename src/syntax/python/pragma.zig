const std = @import("std");
const assert = std.debug.assert;
const scan = @import("../../text.zig").scan;

const prefixes = [_][]const u8{
    "flake8:",
    "isort:",
    "nosec",
    "pylint:",
    "pyrefly:",
    "pyright:",
    "ruff:",
    "ty:",
    "type:",
};

pub fn starts_with_pragma(comment: []const u8) bool {
    assert(comment.len <= std.math.maxInt(u32));

    if (!std.mem.startsWith(u8, comment, "#")) return false;

    const rest = comment[scan.whitespace_scan(comment, 1)..];

    assert(rest.len < comment.len);

    if (std.ascii.startsWithIgnoreCase(rest, "noqa")) return true;

    for (prefixes) |prefix| {
        if (std.mem.startsWith(u8, rest, prefix)) return true;
    }

    return false;
}

pub fn trailing_offset(comment: []const u8) ?u32 {
    assert(comment.len <= std.math.maxInt(u32));

    for (comment, 0..) |byte, offset| {
        if (byte != '#') continue;
        if (starts_with_pragma(comment[offset..])) return @intCast(offset);
    }

    return null;
}

test "a pragma comment names a tool" {
    try std.testing.expect(starts_with_pragma("# noqa"));
    try std.testing.expect(starts_with_pragma("#NOQA: E501"));
    try std.testing.expect(starts_with_pragma("#  type: ignore"));
    try std.testing.expect(starts_with_pragma("# pylint: disable"));
    try std.testing.expect(starts_with_pragma("# nosec B602, B607"));
    try std.testing.expect(starts_with_pragma("# nosecurity"));
    try std.testing.expect(starts_with_pragma("# pyrefly: ignore"));
    try std.testing.expect(starts_with_pragma("# ty: ignore[unresolved-import]"));
    try std.testing.expect(!starts_with_pragma("# fmt: off"));
    try std.testing.expect(!starts_with_pragma("# NOSEC"));
    try std.testing.expect(!starts_with_pragma("# Type: int"));
    try std.testing.expect(!starts_with_pragma("# mypy: ignore"));
    try std.testing.expect(!starts_with_pragma("# tyx: ignore"));
    try std.testing.expect(!starts_with_pragma("noqa"));
}

test "a trailing pragma starts at the first number sign that names a tool" {
    const cases = [_]struct { comment: []const u8, expected: ?u32 }{
        .{ .comment = "# noqa: F401", .expected = 0 },
        .{ .comment = "# type: ignore", .expected = 0 },
        .{ .comment = "# some comment # noqa: F401", .expected = 15 },
        .{ .comment = "## noqa: F401", .expected = 1 },
        .{ .comment = "# just a comment", .expected = null },
    };

    for (cases) |case| {
        try std.testing.expectEqual(case.expected, trailing_offset(case.comment));
    }
}

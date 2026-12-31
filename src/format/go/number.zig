const std = @import("std");
const assert = std.debug.assert;
const Buffer = @import("../../stdx.zig").bounded.Buffer;

pub fn is_integer(text: []const u8) bool {
    assert(text.len > 0);

    if (std.mem.endsWith(u8, text, "i")) return false;
    if (std.mem.findScalar(u8, text, '.') != null) return false;

    const is_hexadecimal = is_prefixed(text, 'x');

    return std.mem.findAny(u8, text, if (is_hexadecimal) "Pp" else "Ee") == null;
}

fn is_prefixed(text: []const u8, letter: u8) bool {
    assert(std.ascii.isLower(letter));
    assert(text.len > 0);

    if (text.len < 2) return false;
    if (text[0] != '0') return false;
    return std.ascii.toLower(text[1]) == letter;
}

pub fn push(text: []const u8, out: *Buffer) error{Overflow}!void {
    assert(text.len > 0);

    if (is_prefixed(text, 'x')) {
        try out.push("0x");

        return push_lowered(text[2..], 'P', out);
    }

    for ([_]u8{ 'b', 'o' }) |letter| {
        if (!is_prefixed(text, letter)) continue;

        try out.push(&.{ '0', letter });

        return out.push(text[2..]);
    }

    if (std.mem.findScalar(u8, text, 'E') != null) return push_lowered(text, 'E', out);
    if (!std.mem.endsWith(u8, text, "i")) return out.push(text);
    if (std.mem.findAny(u8, text, ".e") != null) return out.push(text);

    const start = std.mem.findNone(u8, text, "0_").?;
    const rest = text[start..];

    try out.push(if (rest.len == 1) "0i" else rest);
}

fn push_lowered(digits: []const u8, letter: u8, out: *Buffer) error{Overflow}!void {
    assert(digits.len > 0);
    assert(std.ascii.isUpper(letter));

    const at = std.mem.findScalarLast(u8, digits, letter) orelse return out.push(digits);

    try out.push(digits[0..at]);
    try out.push_byte(std.ascii.toLower(letter));
    try out.push(digits[at + 1 ..]);
}

test "push writes a number the way gofmt normalizes it" {
    const gpa = std.testing.allocator;
    var out: Buffer = try .init(gpa, 64);
    defer out.deinit(gpa);

    const cases = [_][2][]const u8{
        .{ "0", "0" },
        .{ "0765i", "765i" },
        .{ "00i", "0i" },
        .{ "0_0.5i", "0_0.5i" },
        .{ "0B101", "0b101" },
        .{ "0O17", "0o17" },
        .{ "0XABCDEF", "0xABCDEF" },
        .{ "0X1.8P-1", "0x1.8p-1" },
        .{ "0x1P3", "0x1p3" },
        .{ "1E3", "1e3" },
        .{ "1.5E+3i", "1.5e+3i" },
        .{ "0123", "0123" },
    };

    for (cases) |case| {
        out.clear();
        try push(case[0], &out);
        try std.testing.expectEqualStrings(case[1], out.const_slice());
    }
}

test "is_integer tells an integer from a float or an imaginary number" {
    for ([_][]const u8{ "0", "10", "0x1E", "0b1", "0o7", "1_000" }) |text| {
        try std.testing.expect(is_integer(text));
    }

    for ([_][]const u8{ "1.", ".5", "1e3", "2E3", "0x1p3", "0X1P3", "3i", "0x1i" }) |text| {
        try std.testing.expect(!is_integer(text));
    }
}

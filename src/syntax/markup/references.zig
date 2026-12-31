const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;
const entities = @import("entities.zig");

pub const Search = struct {
    bytes: []const u8,
    in_attribute: bool,
    position: u32 = 0,
    touching: bool,

    const Reference = struct {
        end: u32,
        valid: bool,
    };

    pub fn next(search: *Search) ?Span {
        const bytes = search.bytes;

        assert(search.position <= bytes.len);

        for (0..bytes.len + 1) |_| {
            const held = std.mem.findScalarPos(u8, bytes, search.position, '&') orelse break;
            const start: u32 = @intCast(held);

            if (start + 1 >= bytes.len) break;

            const reference: Reference = switch (bytes[start + 1]) {
                '#' => search.numeric(start),
                'A'...'Z', 'a'...'z' => search.entity(start),
                else => .{ .end = start + 1, .valid = true },
            };

            search.position = reference.end;

            if (!reference.valid) return .between(.{ .start = start, .stop = reference.end });
        }

        search.position = @intCast(bytes.len);

        return null;
    }

    fn numeric(search: *const Search, start: u32) Reference {
        const bytes = search.bytes;

        assert(bytes[start] == '&');
        assert(bytes[start + 1] == '#');

        var position = start + 2;
        const is_hex = position < bytes.len and (bytes[position] == 'x' or bytes[position] == 'X');

        if (is_hex) position += 1;

        const base: u8 = if (is_hex) 16 else 10;
        const digit_start = position;
        var value: u32 = 0;

        for (bytes[digit_start..]) |byte| {
            const digit = std.fmt.charToDigit(byte, base) catch |err| switch (err) {
                error.InvalidCharacter => break,
            };

            value = @min(value * base + digit, 0x11_0000);
            position += 1;
        }

        const continued = position == bytes.len and search.touching;
        if (continued) return .{ .end = position, .valid = true };
        if (position == digit_start) return .{ .end = position, .valid = false };
        if (position == bytes.len) return .{ .end = position, .valid = false };
        if (bytes[position] != ';') return .{ .end = position, .valid = false };

        return .{ .end = position + 1, .valid = is_valid_scalar(value) };
    }

    fn entity(search: *const Search, start: u32) Reference {
        const bytes = search.bytes;

        assert(bytes[start] == '&');
        assert(std.ascii.isAlphabetic(bytes[start + 1]));

        var end = start + 1;

        for (bytes[start + 1 ..]) |byte| {
            if (!std.ascii.isAlphanumeric(byte)) break;

            end += 1;
        }

        const terminated = end < bytes.len and bytes[end] == ';';

        if (terminated) {
            if (entities.is_named_semicolon(bytes[start + 1 .. end])) {
                return .{ .end = end + 1, .valid = true };
            }
        }

        const legacy = entities.legacy_prefix_length(bytes[start + 1 ..]);

        if (legacy == 0) {
            if (terminated) return .{ .end = end + 1, .valid = false };
            return .{ .end = end, .valid = true };
        }

        const after = start + 1 + legacy;

        if (after == bytes.len) return .{ .end = after, .valid = search.touching };

        const continued = bytes[after] == '=' or std.ascii.isAlphanumeric(bytes[after]);

        return .{ .end = after, .valid = search.in_attribute and continued };
    }
};

fn is_valid_scalar(value: u32) bool {
    assert(value <= 0x110000);

    if (value == 0) return false;
    if (value > 0x10FFFF) return false;
    if (value == 0x0B) return false;

    const surrogate = value >= 0xD800 and value <= 0xDFFF;
    const nonchar = (value >= 0xFDD0 and value <= 0xFDEF) or (value & 0xFFFE) == 0xFFFE;
    const control = (value >= 0x7F and value <= 0x9F) or
        (value >= 0x01 and value <= 0x08) or
        (value >= 0x0D and value <= 0x1F);

    return !surrogate and !nonchar and !control;
}

const std = @import("std");
const assert = std.debug.assert;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const check_support = @import("check_support.zig");
const escape = @import("escape.zig");
const hex_fixed = check_support.hex_fixed;
const literal = @import("literal.zig");
const octal_escape_at = check_support.octal_escape_at;
const unicode_escape_advance = check_support.unicode_escape_advance;

const Decoded = struct {
    byte: ?u8,
    width: u32,
};

pub const PercentFormat = struct {
    digits: u32,
    state: State,
    units: u32,

    pub const empty: PercentFormat = .{ .digits = 0, .state = .text, .units = 0 };

    pub fn is_joined(format: *const PercentFormat, element_count: u32) bool {
        assert(format.digits <= digits_max + 1);

        return format.state == .text and format.units == element_count;
    }

    pub fn literal_push(format: *PercentFormat, text: []const u8, version: PythonVersion) void {
        assert(text.len <= std.math.maxInt(u32));

        const shape = literal.shape_of(text, 0) orelse {
            format.state = .rejected;

            return;
        };

        const content = shape.content.text(text);
        const length: u32 = @intCast(content.len);
        var index: u32 = 0;

        for (0..length) |_| {
            if (index >= length) return;

            const is_escape = content[index] == '\\' and !shape.prefix.raw and index + 1 < length;
            const decoded: Decoded = if (is_escape)
                decoded_at(content, index, version)
            else
                .{ .byte = content[index], .width = 1 };

            assert(decoded.width >= 1);

            if (decoded.byte) |byte| format.byte_push(byte);

            index += decoded.width;
        }
    }

    fn byte_push(format: *PercentFormat, byte: u8) void {
        assert(format.digits <= digits_max + 1);

        format.state = switch (format.state) {
            .flags => format.flag_next(byte),
            .percent => if (byte == '%') .text else format.flag_next(byte),
            .point => switch (byte) {
                '0'...'9' => format.digit_first(.precision),
                else => format.conversion(byte),
            },
            .precision => switch (byte) {
                '0'...'9' => format.digit_next(),
                else => format.conversion(byte),
            },
            .rejected => .rejected,
            .text => if (byte == '%') .percent else .text,
            .width => switch (byte) {
                '0'...'9' => format.digit_next(),
                else => format.width_after(byte),
            },
        };
    }

    fn flag_next(format: *PercentFormat, byte: u8) State {
        assert(format.state == .flags or format.state == .percent);

        return switch (byte) {
            ' ', '#', '+', '-', '0' => .flags,
            '1'...'9' => format.digit_first(.width),
            else => format.width_after(byte),
        };
    }

    fn conversion(format: *PercentFormat, byte: u8) State {
        assert(format.units < std.math.maxInt(u32));

        switch (byte) {
            'a', 'r', 's' => {
                format.units += 1;

                return .text;
            },
            else => return .rejected,
        }
    }

    fn digit_first(format: *PercentFormat, state: State) State {
        assert(state == .precision or state == .width);

        format.digits = 1;

        return state;
    }

    fn digit_next(format: *PercentFormat) State {
        assert(format.digits >= 1);

        format.digits += 1;

        return if (format.digits > digits_max) .rejected else format.state;
    }

    fn width_after(format: *PercentFormat, byte: u8) State {
        assert(format.state == .flags or format.state == .percent or format.state == .width);

        return if (byte == '.') .point else format.conversion(byte);
    }
};

const State = enum {
    flags,
    percent,
    point,
    precision,
    rejected,
    text,
    width,
};

const digits_max: u32 = 2;

fn decoded_at(content: []const u8, index: u32, version: PythonVersion) Decoded {
    assert(index + 1 < content.len);
    assert(content[index] == '\\');

    switch (content[index + 1]) {
        '\n' => return .{ .byte = null, .width = 2 },
        '\r' => {
            const is_pair = index + 2 < content.len and content[index + 2] == '\n';

            return .{ .byte = null, .width = if (is_pair) 3 else 2 };
        },
        '0'...'7' => {
            const octal = octal_escape_at(content, index + 1);

            return .{ .byte = byte_of(octal.value), .width = 1 + octal.digits };
        },
        'N' => {
            const width = unicode_escape_advance(content, index);
            if (width == 2) return .{ .byte = 0, .width = width };

            const name = content[index + 3 .. index + width - 1];

            return .{
                .byte = byte_of(escape.code_point_of_for(name, version) orelse 0),
                .width = width,
            };
        },
        'U', 'u', 'x' => |kind| {
            const width: u32 = switch (kind) {
                'U' => 8,
                'u' => 4,
                else => 2,
            };
            const value = hex_fixed(content, .{ .start = index + 2, .width = width }) orelse {
                return .{ .byte = 0, .width = 2 };
            };

            return .{ .byte = byte_of(value), .width = 2 + width };
        },
        else => return .{ .byte = 0, .width = 2 },
    }
}

fn byte_of(value: u32) u8 {
    const byte: u8 = if (value < 0x80) @intCast(value) else 0;

    assert(byte < 0x80);

    return byte;
}

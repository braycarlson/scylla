const std = @import("std");
const assert = std.debug.assert;
const properties = @import("properties.zig");
const unicode = @import("../../../text.zig").unicode;

pub const ErrorKind = enum {
    invalid_flags,
    invalid_pattern,
    invalid_property_escape,
};

pub const ValidationError = struct {
    kind: ErrorKind,
    offset: u32,
};

pub const Mode = enum {
    annex_b,
    unicode,
    unicode_sets,
};

pub const CodePointSpan = struct {
    value: u21,
    end: u32,
};

pub const ScalarStep = struct {
    value: u21,
    width: u32,
};

pub const PropertyOk = struct {
    end: u32,
    is_string_property: bool,
};

pub const PropertyOutcome = union(enum) {
    ok: PropertyOk,
    err: ValidationError,
};

pub const GroupNameOk = struct {
    end: u32,
    length: u32,
};

pub const GroupNameOutcome = union(enum) {
    capacity_exceeded,
    err: ValidationError,
    ok: GroupNameOk,
};

const scalar_max: u21 = 0x10ffff;
const surrogate_lead_first: u21 = 0xd800;
const surrogate_lead_last: u21 = 0xdbff;
const surrogate_trail_first: u21 = 0xdc00;
const surrogate_trail_last: u21 = 0xdfff;

pub fn is_syntax_character(byte: u8) bool {
    return switch (byte) {
        '^', '$', '\\', '.', '*', '+', '?', '(', ')', '[', ']', '{', '}', '|' => true,
        else => false,
    };
}

pub fn is_class_set_syntax_character(byte: u8) bool {
    return switch (byte) {
        '(', ')', '[', ']', '{', '}', '/', '-', '\\', '|' => true,
        else => false,
    };
}

pub fn is_class_set_reserved_punctuator(byte: u8) bool {
    return switch (byte) {
        '&', '-', '!', '#', '%', ',', ':', ';', '<', '=', '>', '@', '`', '~' => true,
        else => false,
    };
}

pub fn is_class_set_double_punctuator(pair: struct { first: u8, second: u8 }) bool {
    if (pair.first != pair.second) return false;

    return switch (pair.first) {
        '&', '!', '#', '$', '%', '*', '+', ',', '.', ':', ';', '<', '=', '>', '?' => true,
        '@', '^', '`', '~' => true,
        else => false,
    };
}

pub fn is_ecmascript_id_start(scalar: u21) bool {
    assert(scalar <= scalar_max);

    const surrogate = scalar >= surrogate_lead_first and scalar <= surrogate_trail_last;
    if (surrogate) return false;
    if (scalar == '$') return true;
    if (scalar == '_') return true;

    const result = unicode.is_id_start(scalar);

    if (result) assert(unicode.is_id_continue(scalar));

    return result;
}

pub fn is_ecmascript_id_continue(scalar: u21) bool {
    assert(scalar <= scalar_max);

    const surrogate = scalar >= surrogate_lead_first and scalar <= surrogate_trail_last;
    if (surrogate) return false;
    if (scalar == '$') return true;
    if (scalar == '_') return true;
    if (scalar == 0x200c) return true;
    if (scalar == 0x200d) return true;

    const result = unicode.is_id_continue(scalar);

    if (unicode.is_id_start(scalar)) assert(result);

    return result;
}

pub fn hex_value(byte: u8) ?u8 {
    if (!std.ascii.isHex(byte)) return null;

    const value: u8 = switch (byte) {
        '0'...'9' => byte - '0',
        'a'...'f' => byte - 'a' + 10,
        'A'...'F' => byte - 'A' + 10,
        else => unreachable,
    };

    assert(value < 16);

    return value;
}

pub fn decode_scalar_or_byte(pattern: []const u8, position: u32) ScalarStep {
    assert(position < pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    if (unicode.decode(pattern, position)) |decoded| {
        assert(decoded.width >= 1);
        assert(position + decoded.width <= pattern.len);

        return .{ .value = decoded.value, .width = decoded.width };
    }

    return .{ .value = pattern[position], .width = 1 };
}

pub fn parse_hex2(pattern: []const u8, position: u32) ?u8 {
    assert(position <= pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    if (pattern.len - position < 2) return null;

    const high = hex_value(pattern[position]) orelse return null;
    const low = hex_value(pattern[position + 1]) orelse return null;

    assert(high < 16);
    assert(low < 16);

    return (high << 4) | low;
}

pub fn parse_hex4(pattern: []const u8, position: u32) ?u16 {
    assert(position <= pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    if (pattern.len - position < 4) return null;

    const digit_first: u16 = hex_value(pattern[position]) orelse return null;
    const digit_second: u16 = hex_value(pattern[position + 1]) orelse return null;
    const digit_third: u16 = hex_value(pattern[position + 2]) orelse return null;
    const digit_fourth: u16 = hex_value(pattern[position + 3]) orelse return null;

    assert(digit_first < 16);
    assert(digit_fourth < 16);

    return (digit_first << 12) | (digit_second << 8) | (digit_third << 4) | digit_fourth;
}

pub fn parse_unicode_escape_braced(pattern: []const u8, position: u32) ?CodePointSpan {
    assert(position <= pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    if (position >= pattern.len) return null;
    if (pattern[position] != '{') return null;

    var cursor = position + 1;
    var value: u32 = 0;
    var digits: u32 = 0;

    while (cursor < pattern.len) : (cursor += 1) {
        const byte = pattern[cursor];

        if (byte == '}') {
            if (digits == 0) return null;
            if (value > scalar_max) return null;

            assert(cursor + 1 <= pattern.len);

            return .{ .value = @intCast(value), .end = cursor + 1 };
        }

        const digit = hex_value(byte) orelse return null;

        if (value <= scalar_max) value = (value << 4) | digit;

        digits += 1;
    }

    return null;
}

pub fn parse_unicode_escape_unicode_mode(pattern: []const u8, position: u32) ?CodePointSpan {
    assert(position <= pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    if (position >= pattern.len) return null;
    if (pattern[position] == '{') return parse_unicode_escape_braced(pattern, position);

    const lead = parse_hex4(pattern, position) orelse return null;
    const after_lead = position + 4;
    const is_lead = lead >= surrogate_lead_first and lead <= surrogate_lead_last;
    if (!is_lead) return .{ .value = lead, .end = after_lead };
    if (pattern.len - after_lead < 2) return .{ .value = lead, .end = after_lead };

    const unicode_next = pattern[after_lead] == '\\' and pattern[after_lead + 1] == 'u';
    if (!unicode_next) return .{ .value = lead, .end = after_lead };

    const trail = parse_hex4(pattern, after_lead + 2) orelse {
        return .{ .value = lead, .end = after_lead };
    };

    const is_trail = trail >= surrogate_trail_first and trail <= surrogate_trail_last;
    if (!is_trail) return .{ .value = lead, .end = after_lead };

    const high: u21 = lead - surrogate_lead_first;
    const low: u21 = trail - surrogate_trail_first;
    const combined: u21 = 0x10000 + (high << 10) + low;

    assert(combined <= scalar_max);

    return .{ .value = combined, .end = after_lead + 6 };
}

pub fn parse_property_escape(
    pattern: []const u8,
    slash_position: u32,
    mode: Mode,
    negated: bool,
) PropertyOutcome {
    assert(slash_position + 2 <= pattern.len);
    assert(pattern[slash_position] == '\\');
    assert(mode != .annex_b);

    const open_position = slash_position + 2;

    if (open_position >= pattern.len) {
        return .{ .err = .{ .kind = .invalid_property_escape, .offset = slash_position } };
    }

    if (pattern[open_position] != '{') {
        return .{ .err = .{ .kind = .invalid_property_escape, .offset = slash_position } };
    }

    var cursor = open_position + 1;
    var equals_position: ?u32 = null;

    while (cursor < pattern.len) : (cursor += 1) {
        const byte = pattern[cursor];

        if (byte == '}') {
            return resolve_property_body(
                pattern[open_position + 1 .. cursor],
                equals_position,
                .{
                    .body_start = open_position + 1,
                    .end = cursor + 1,
                    .slash_position = slash_position,
                },
                mode,
                negated,
            );
        }

        if (byte == '=') {
            if (equals_position != null) {
                return .{ .err = .{ .kind = .invalid_property_escape, .offset = slash_position } };
            }

            equals_position = cursor;

            continue;
        }

        if (!is_property_value_char(byte)) {
            return .{ .err = .{ .kind = .invalid_property_escape, .offset = slash_position } };
        }
    }

    return .{ .err = .{ .kind = .invalid_property_escape, .offset = slash_position } };
}

fn resolve_property_body(
    body: []const u8,
    equals_position: ?u32,
    bounds: struct { body_start: u32, end: u32, slash_position: u32 },
    mode: Mode,
    negated: bool,
) PropertyOutcome {
    assert(bounds.end > bounds.body_start);
    assert(body.len == bounds.end - bounds.body_start - 1);
    if (equals_position) |equals| assert(equals >= bounds.body_start);
    assert(mode != .annex_b);

    if (body.len == 0) {
        return .{ .err = .{ .kind = .invalid_property_escape, .offset = bounds.slash_position } };
    }

    const kind = if (equals_position) |equals| blk: {
        assert(equals >= bounds.body_start);
        assert(equals - bounds.body_start < body.len);

        const split = equals - bounds.body_start;

        break :blk properties.lookup_named(&.{
            .name = body[0..split],
            .value = body[split + 1 ..],
        });
    } else properties.lookup_lone(body);

    switch (kind) {
        .invalid => return .{
            .err = .{ .kind = .invalid_property_escape, .offset = bounds.slash_position },
        },
        .code_point => return .{ .ok = .{ .end = bounds.end, .is_string_property = false } },
        .string => {
            const disallowed = mode != .unicode_sets or negated;

            if (disallowed) {
                return .{
                    .err = .{ .kind = .invalid_property_escape, .offset = bounds.slash_position },
                };
            }

            return .{ .ok = .{ .end = bounds.end, .is_string_property = true } };
        },
    }
}

fn is_property_value_char(byte: u8) bool {
    return switch (byte) {
        'a'...'z', 'A'...'Z', '0'...'9', '_' => true,
        else => false,
    };
}

pub fn parse_group_name(pattern: []const u8, open_position: u32, buffer: []u8) GroupNameOutcome {
    assert(open_position < pattern.len);
    assert(pattern[open_position] == '<');
    assert(buffer.len <= std.math.maxInt(u32));

    var cursor = open_position + 1;
    var out_length: u32 = 0;
    var char_count: u32 = 0;

    while (cursor < pattern.len) {
        if (pattern[cursor] == '>') {
            if (char_count == 0) {
                return .{ .err = .{ .kind = .invalid_pattern, .offset = open_position } };
            }

            assert(out_length <= buffer.len);

            return .{ .ok = .{ .end = cursor + 1, .length = out_length } };
        }

        const step = read_group_name_char(pattern, cursor) orelse {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = cursor } };
        };

        const valid = if (char_count == 0)
            is_ecmascript_id_start(step.value)
        else
            is_ecmascript_id_continue(step.value);

        if (!valid) return .{ .err = .{ .kind = .invalid_pattern, .offset = cursor } };

        var encoded: [4]u8 = undefined;

        const width = std.unicode.utf8Encode(step.value, &encoded) catch {
            return .{ .err = .{ .kind = .invalid_pattern, .offset = cursor } };
        };

        if (out_length + width > buffer.len) return .capacity_exceeded;

        @memcpy(buffer[out_length .. out_length + width], encoded[0..width]);
        out_length += @intCast(width);
        char_count += 1;
        cursor = step.end;
    }

    return .{ .err = .{ .kind = .invalid_pattern, .offset = open_position } };
}

fn read_group_name_char(pattern: []const u8, position: u32) ?CodePointSpan {
    assert(position < pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    if (pattern[position] == '\\') {
        if (position + 1 >= pattern.len) return null;
        if (pattern[position + 1] != 'u') return null;
        return parse_unicode_escape_unicode_mode(pattern, position + 2);
    }

    const decoded = unicode.decode(pattern, position) orelse return null;

    assert(decoded.width >= 1);

    return .{ .value = decoded.value, .end = position + decoded.width };
}

const std = @import("std");
const assert = std.debug.assert;
const escape = @import("../escape.zig");
const fault_module = @import("fault.zig");
const field = @import("field.zig");
const PythonVersion = @import("../stdlib.zig").PythonVersion;
const machine_module = @import("machine.zig");
const raise = @import("raise.zig");
const unicode = @import("../../../text.zig").unicode;
const utf8 = @import("utf8.zig");
const value_module = @import("value.zig");
const Machine = machine_module.Machine;
const Value = value_module.Value;

pub const Body = struct {
    end: u32,
    is_bytes: bool,
    is_format: bool,
    is_raw: bool,
    start: u32,

    pub fn of(source: []const u8, bounds: struct { end: u32, start: u32 }) Body {
        assert(bounds.end <= source.len);
        assert(bounds.end - bounds.start >= 2);

        const text = source[bounds.start..bounds.end];
        const quote: u32 = @intCast(std.mem.findAny(u8, text, "\"'").?);
        const prefix = text[0..quote];
        const rest = text[quote..];
        const is_triple = rest.len >= 6 and rest[1] == rest[0] and rest[2] == rest[0];
        const width: u32 = if (is_triple) 3 else 1;

        return .{
            .end = bounds.end - width,
            .is_bytes = std.mem.findAny(u8, prefix, "Bb") != null,
            .is_format = std.mem.findAny(u8, prefix, "Ff") != null,
            .is_raw = std.mem.findAny(u8, prefix, "Rr") != null,
            .start = bounds.start + quote + width,
        };
    }
};

const Reason = struct {
    end: u32,
    format: []const u8,
};

pub const format_bytes = "bytes can only contain ASCII literal characters";
pub const mixed_format = "cannot mix bytes and nonbytes literals";

const fault_escape: fault_module.Fault = .{
    .category = .unicode,
    .column = 0,
    .end = 0,
    .format = "'unicodeescape' codec can't decode an escape in a format specifier",
    .line = 0,
};

const position_format = "(unicode error) 'unicodeescape' codec can't decode bytes in position " ++
    "%d-%d: ";

pub fn body_check(machine: *Machine, body: *const Body, token: u32) bool {
    assert(token < machine.tokens.len);

    const text = machine.source[body.start..body.end];

    if (body.is_bytes) {
        for (text) |byte| {
            if (byte < 0x80) continue;

            if (machine.version.at_least(.py311)) {
                raise.span(machine, .{ .end = token, .first = token }, &.{
                    .format = format_bytes,
                });
            } else {
                raise.last(
                    machine,
                    &.{
                        .format = if (machine.version.at_least(.py310))
                            format_bytes
                        else
                            format_bytes ++ ".",
                    },
                );
            }

            return false;
        }
    }

    const message = body_message(text, body, machine.version) orelse return true;

    raise.last(machine, &message);

    return false;
}

pub fn body_message(text: []const u8, body: *const Body, version: PythonVersion) ?raise.Message {
    assert(text.len == body.end - body.start);

    const has_escapes = !body.is_raw and std.mem.findScalar(u8, text, '\\') != null;

    if (body.is_bytes) return if (has_escapes) escapes_message(text, true, version) else null;

    return text_message(text, !has_escapes, version);
}

pub fn constant(m: *Machine, value: Value, is_decoded: bool) Value {
    assert(value.start < m.context().fill);

    const token = &m.tokens[value.start];
    const text = m.text_of(token);
    const mode = &m.context().tokenizer.modes[m.context().tokenizer.mode];
    const is_inside = m.context().tokenizer.mode > 0 and m.version.at_least(.py313);
    const is_raw = is_inside and mode.is_raw;

    assert(m.version.at_least(.py312));

    const is_malformed = is_decoded and
        !is_raw and escape.invalid_for(text, true, m.version) != null;

    if (is_malformed) {
        m.context().is_error = true;
        m.fault = fault_escape;

        return .none;
    }

    return .spanning(.constant_string, .{ .end = value.start, .start = value.start });
}

pub fn escapes_message(text: []const u8, is_bytes: bool, version: PythonVersion) ?raise.Message {
    assert(text.len <= std.math.maxInt(u32));

    const offset = escape.invalid_for(text, !is_bytes, version) orelse return null;

    assert(text[offset] == '\\');

    if (is_bytes) {
        return .{
            .format = "(value error) invalid \\x escape at position %d",
            .numbers = .{ offset, 0 },
        };
    }

    const start = expanded(text[0..offset]);
    const reason = reason_of(text[offset..]);

    assert(reason.end >= 2);

    return .{
        .format = reason.format,
        .numbers = .{ start, start + reason.end - 1 },
    };
}

pub fn joined(machine: *Machine, opening: Value, is_template: bool) Value {
    assert(opening.start < machine.context().fill);

    const start = &machine.tokens[opening.start];
    const is_raw = std.mem.findAny(u8, machine.text_of(start), "Rr") != null;
    const end = machine.token_last();

    assert(machine.version.at_least(.py312));
    assert(start.kind == .fstring_start or start.kind == .tstring_start);

    for (opening.start..end) |index| {
        const token = &machine.tokens[index];
        const is_middle = token.kind == .fstring_middle or token.kind == .tstring_middle;
        const is_skipped = !is_middle or token.level != start.level;
        if (is_skipped) continue;

        const text = machine.text_of(token);
        const has_escapes = !is_raw and std.mem.findScalar(u8, text, '\\') != null;

        if (text_message(text, !has_escapes, machine.version)) |message| {
            raise.last(machine, &message);

            return .none;
        }
    }

    return .spanning(
        if (is_template)
            .template_string
        else
            .joined_string,
        .{ .end = end, .start = opening.start },
    );
}

pub fn string(machine: *Machine, value: Value) Value {
    assert(value.start < machine.context().fill);

    const token = &machine.tokens[value.start];
    const body: Body = .of(machine.source, .{ .end = token.end, .start = token.start });

    assert(token.kind == .string);
    assert(machine.version.at_least(.py312));

    if (!body_check(machine, &body, value.start)) return .none;

    return .spanning(
        if (body.is_bytes)
            .constant_bytes
        else
            .constant_string,
        .{ .end = value.start, .start = value.start },
    );
}

pub fn strings(machine: *Machine, sequence: Value) bool {
    assert(sequence.is_present());

    const held = machine.composites.at(sequence);

    assert(held.count > 0);

    if (!machine.version.at_least(.py312)) {
        field.start(machine, sequence);

        return false;
    }

    if (held.count == 1) {
        machine.resolve(held.first);

        return false;
    }

    const is_mixed = held.has_bytes and held.has_text;

    if (is_mixed) {
        raise.last(machine, &.{ .format = mixed_format });
        machine.resolve(.none);

        return false;
    }

    const kind = if (held.has_format) .joined_string else held.first.kind;

    machine.resolve(.spanning(kind, .{ .end = held.end, .start = sequence.start }));

    return false;
}

pub fn text_message(text: []const u8, is_raw: bool, version: PythonVersion) ?raise.Message {
    assert(text.len <= std.math.maxInt(u32));

    if (utf8.message_in(text, is_raw)) |message| return message;

    return if (is_raw) null else escapes_message(text, false, version);
}

fn expanded(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    var length: u32 = 0;
    var offset: u32 = 0;

    for (0..text.len) |_| {
        if (offset >= text.len) break;

        if (text[offset] >= 0x80) {
            length += 10;
            offset += if (unicode.decode(text, offset)) |scalar| scalar.width else 1;

            continue;
        }

        const is_split = text[offset] == '\\' and
            (offset + 1 == text.len or text[offset + 1] >= 0x80);

        const is_escape = text[offset] == '\\' and !is_split;
        const width: u32 = if (is_escape) 2 else 1;
        const is_pair = std.mem.startsWith(u8, text[offset + width - 1 ..], "\r\n");

        length += if (is_split) 6 else width;
        offset += width + @intFromBool(is_pair);
    }

    assert(length <= text.len * 10);

    return length;
}

fn reason_named(text: []const u8) Reason {
    assert(std.mem.startsWith(u8, text, "\\N"));

    const malformed = position_format ++ "malformed \\N character escape";
    const is_unnamed = text.len < 3 or text[2] != '{';
    if (is_unnamed) return .{ .end = 2, .format = malformed };

    const closing = std.mem.findScalarPos(u8, text, 3, '}') orelse {
        return .{ .end = 3 + expanded(text[3..]), .format = malformed };
    };

    if (closing == 3) return .{ .end = 3, .format = malformed };

    return .{
        .end = 4 + expanded(text[3..closing]),
        .format = position_format ++ "unknown Unicode character name",
    };
}

fn reason_of(text: []const u8) Reason {
    assert(text.len >= 2);
    assert(text[0] == '\\');

    if (text[1] == 'N') return reason_named(text);

    const digits: u32 = switch (text[1]) {
        'U' => 8,
        'u' => 4,
        'x' => 2,
        else => unreachable,
    };

    var count: u32 = 0;

    for (text[2..]) |byte| {
        const is_end = count == digits or !std.ascii.isHex(byte);
        if (is_end) break;

        count += 1;
    }

    if (count == digits) {
        return .{ .end = 2 + count, .format = position_format ++ "illegal Unicode character" };
    }

    return .{
        .end = 2 + count,
        .format = switch (digits) {
            2 => position_format ++ "truncated \\xXX escape",
            4 => position_format ++ "truncated \\uXXXX escape",
            8 => position_format ++ "truncated \\UXXXXXXXX escape",
            else => unreachable,
        },
    };
}

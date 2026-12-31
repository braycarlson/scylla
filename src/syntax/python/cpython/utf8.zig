const std = @import("std");
const assert = std.debug.assert;
const machine_module = @import("machine.zig");
const raise = @import("raise.zig");
const Machine = machine_module.Machine;

pub const Failure = struct {
    byte: u8,
    end: u32,
    offset: u32,
    reason: Reason,

    pub fn message(failure: *const Failure) raise.Message {
        assert(failure.byte >= 0x80);
        assert(failure.end > failure.offset);

        const is_single = failure.end == failure.offset + 1;

        if (is_single) {
            return .{
                .characters = .{ failure.byte, 0 },
                .format = switch (failure.reason) {
                    .continuation => prefix_single ++ "invalid continuation byte",
                    .ending => prefix_single ++ "unexpected end of data",
                    .start => prefix_single ++ "invalid start byte",
                },
                .numbers = .{ failure.offset, 0 },
            };
        }

        return .{
            .format = switch (failure.reason) {
                .continuation => prefix_many ++ "invalid continuation byte",
                .ending => prefix_many ++ "unexpected end of data",
                .start => unreachable,
            },
            .numbers = .{ failure.offset, failure.end - 1 },
        };
    }

    pub fn message_at(failure: *const Failure, position: u32) raise.Message {
        assert(failure.end > failure.offset);
        assert(position < std.math.maxInt(u32) - 4);

        const moved: Failure = .{
            .byte = failure.byte,
            .end = position + failure.end - failure.offset,
            .offset = position,
            .reason = if (failure.reason == .ending) .continuation else failure.reason,
        };

        var described = moved.message();

        assert(std.mem.startsWith(u8, described.format, prefix_error));

        described.format = described.format[prefix_error.len..];

        return described;
    }
};

pub const Replaced = struct {
    count: u32,
    size: u32,
};

const Reason = enum {
    continuation,
    ending,
    start,
};

const prefix_error = "(unicode error) ";
const prefix_many = prefix_error ++ "'utf-8' codec can't decode bytes in position %d-%d: ";
const prefix_single = prefix_error ++ "'utf-8' codec can't decode byte 0x%02x in position %d: ";
const replacement_size: u32 = 3;

pub fn check(machine: *Machine, text: []const u8, is_whole: bool) bool {
    assert(text.len <= machine.source.len);

    const message = message_in(text, is_whole) orelse return true;

    raise.last(machine, &message);

    assert(machine.fault != null);

    return false;
}

pub fn failure_in(text: []const u8) ?Failure {
    assert(text.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    for (0..text.len) |_| {
        if (offset >= text.len) break;

        const rest = text[offset..];
        const size = size_of(rest[0]) orelse return .{
            .byte = rest[0],
            .end = offset + 1,
            .offset = offset,
            .reason = .start,
        };
        const taken = taken_of(rest, size);

        if (taken < size) {
            const is_ending = taken == rest.len;

            return .{
                .byte = rest[0],
                .end = offset + taken,
                .offset = offset,
                .reason = if (is_ending) .ending else .continuation,
            };
        }

        offset += size;
    }

    assert(offset == text.len);

    return null;
}

pub fn message_in(text: []const u8, is_whole: bool) ?raise.Message {
    assert(text.len <= std.math.maxInt(u32));

    var failure = (if (is_whole) failure_in(text) else failure_in_runs(text)) orelse return null;

    if (is_whole) {
        const pairs: u32 = @intCast(std.mem.count(u8, text[0..failure.offset], "\r\n"));

        failure.end -= pairs;
        failure.offset -= pairs;
    }

    return failure.message();
}

pub fn replaced_in(text: []const u8, size_wanted: u32) Replaced {
    assert(text.len <= std.math.maxInt(u32));

    var replaced: Replaced = .{ .count = 0, .size = 0 };
    var offset: u32 = 0;

    for (0..text.len) |_| {
        const is_done = offset >= text.len or replaced.size >= size_wanted;
        if (is_done) break;

        const rest = text[offset..];
        const is_pair = std.mem.startsWith(u8, rest, "\r\n");
        const width = width_of(rest);
        const is_valid = size_of(rest[0]) == width;

        offset += width + @intFromBool(is_pair);
        replaced.count += 1;
        replaced.size += if (is_valid) width else replacement_size;
    }

    assert(replaced.count <= text.len);
    assert(replaced.size >= replaced.count);

    return replaced;
}

pub fn width_of(rest: []const u8) u32 {
    assert(rest.len > 0);

    const size = size_of(rest[0]) orelse return 1;
    const width = taken_of(rest, size);

    assert(width >= 1);
    assert(width <= size);

    return width;
}

fn failure_in_runs(text: []const u8) ?Failure {
    assert(text.len <= std.math.maxInt(u32));

    var start: u32 = 0;

    for (0..text.len) |_| {
        const first = index_of(text, start, true);
        if (first == text.len) break;

        const end = index_of(text, first, false);

        assert(end > first);

        if (failure_in(text[first..end])) |failure| return failure;

        start = end;
    }

    return null;
}

fn index_of(text: []const u8, start: u32, is_high: bool) u32 {
    assert(start <= text.len);

    for (text[start..], start..) |byte, index| {
        if ((byte >= 0x80) == is_high) return @intCast(index);
    }

    return @intCast(text.len);
}

fn is_continuation(index: u32, options: struct { byte: u8, lead: u8 }) bool {
    assert(options.lead >= 0xc2);
    assert(index >= 1);

    if (options.byte & 0xc0 != 0x80) return false;
    if (index > 1) return true;

    return switch (options.lead) {
        0xe0 => options.byte >= 0xa0,
        0xed => options.byte < 0xa0,
        0xf0 => options.byte >= 0x90,
        0xf4 => options.byte < 0x90,
        else => true,
    };
}

fn size_of(lead: u8) ?u32 {
    return switch (lead) {
        0x00...0x7f => 1,
        0xc2...0xdf => 2,
        0xe0...0xef => 3,
        0xf0...0xf4 => 4,
        else => null,
    };
}

fn taken_of(rest: []const u8, size: u32) u32 {
    assert(rest.len > 0);
    assert(size >= 1);
    assert(size <= 4);

    var taken: u32 = 1;

    while (taken < size) : (taken += 1) {
        const is_ended = taken == rest.len or
            !is_continuation(taken, .{ .byte = rest[taken], .lead = rest[0] });
        if (is_ended) break;
    }

    assert(taken <= size);
    assert(taken <= rest.len);

    return taken;
}

test "undecodable text is described as the cpython utf-8 decoder describes it" {
    const Case = struct {
        reason: []const u8,
        text: []const u8,
    };

    const cases = [_]Case{
        .{ .reason = "byte 0xff in position 0: invalid start byte", .text = "\xff" },
        .{ .reason = "byte 0x80 in position 1: invalid start byte", .text = "a\x80" },
        .{ .reason = "byte 0xe9 in position 0: unexpected end of data", .text = "\xe9" },
        .{ .reason = "bytes in position 0-1: unexpected end of data", .text = "\xe4\xb8" },
        .{ .reason = "byte 0xe9 in position 2: invalid continuation byte", .text = "ab\xe9cd" },
        .{ .reason = "bytes in position 0-1: invalid continuation byte", .text = "\xe4\xb8a" },
        .{ .reason = "byte 0xed in position 0: invalid continuation byte", .text = "\xed\xb3\x9c" },
        .{ .reason = "bytes in position 0-2: invalid continuation byte", .text = "\xf0\x9f\x98a" },
    };

    for (cases) |case| {
        const failure = failure_in(case.text).?;
        const fault: @import("fault.zig").Fault = failure_fault(&failure);
        var storage: [128]u8 = undefined;
        var out: std.Io.Writer = .fixed(&storage);

        try fault.write(case.text, &out);
        try std.testing.expectEqualStrings(
            case.reason,
            out.buffered()["(unicode error) 'utf-8' codec can't decode ".len..],
        );
    }

    try std.testing.expectEqual(null, failure_in("caf\u{e9} \u{4e2d} \u{1f600}"));
}

fn failure_fault(failure: *const Failure) @import("fault.zig").Fault {
    const message = failure.message();

    assert(message.format.len > 0);

    return .{
        .characters = message.characters,
        .column = 1,
        .end = failure.end,
        .format = message.format,
        .line = 1,
        .numbers = message.numbers,
    };
}

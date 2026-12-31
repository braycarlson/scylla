const std = @import("std");
const assert = std.debug.assert;
const GitConfig = @import("git_config.zig");
const Entry = GitConfig.Entry;
const Text = GitConfig.Text;
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const Parameters = @This();

count: u32,
cursor: u32,
index: u32,
list: []const u8,
name: Text,
value: Text,
variables: *const std.process.Environ.Map,

const Quoted = enum { ended, followed };
const pair_count_max: u32 = std.math.maxInt(i32);
const pair_count_variable = "GIT_CONFIG_COUNT";
const key_variable = "GIT_CONFIG_KEY_";
const list_variable = "GIT_CONFIG_PARAMETERS";
const value_variable = "GIT_CONFIG_VALUE_";
const variable_bytes_max: u32 = 32;

comptime {
    assert(key_variable.len + std.math.log10_int(pair_count_max) + 1 <= variable_bytes_max);
    assert(value_variable.len + std.math.log10_int(pair_count_max) + 1 <= variable_bytes_max);
}

pub fn of(variables: *const std.process.Environ.Map) Parameters {
    const list = variables.get(list_variable) orelse "";
    const count = count_of(variables.get(pair_count_variable) orelse "");

    assert(list.len <= std.math.maxInt(u32));
    if (count) |held| assert(held <= pair_count_max);

    return .{
        .count = count orelse 0,
        .cursor = 0,
        .index = 0,
        .list = if (count == null) "" else list,
        .name = .empty,
        .value = .empty,
        .variables = variables,
    };
}

pub fn next(parameters: *Parameters) ?Entry {
    assert(parameters.cursor <= parameters.list.len);
    assert(parameters.index <= parameters.count);

    const entry = if (parameters.index < parameters.count)
        parameters.pair_next()
    else
        parameters.list_next();

    if (entry == null) {
        parameters.count = parameters.index;
        parameters.cursor = @intCast(parameters.list.len);
    }

    return entry;
}

fn pair_next(parameters: *Parameters) ?Entry {
    assert(parameters.index < parameters.count);

    const key = parameters.indexed(key_variable) orelse return null;
    const value = parameters.indexed(value_variable) orelse return null;

    if (!parameters.name_assign(key)) return null;

    parameters.index += 1;
    parameters.value.clear();
    parameters.value.append(value);

    assert(parameters.index <= parameters.count);

    return .{ .name = parameters.name.slice(), .value = parameters.value.slice() };
}

fn indexed(parameters: *const Parameters, comptime prefix: []const u8) ?[]const u8 {
    assert(parameters.index < parameters.count);
    comptime assert(prefix.len > 0);

    var buffer: [variable_bytes_max]u8 = undefined;

    const variable = std.mem.print(
        &buffer,
        prefix ++ "{d}",
        .{parameters.index},
    ) catch |err| switch (err) {
        error.NoSpaceLeft => unreachable,
    };

    return parameters.variables.get(variable);
}

fn list_next(parameters: *Parameters) ?Entry {
    assert(parameters.cursor <= parameters.list.len);

    if (parameters.cursor == parameters.list.len) return null;

    var key: Text = .empty;

    parameters.value.clear();

    const after = parameters.quoted_read(&key) orelse return null;
    const list = parameters.list;
    const assigned = after == .followed and list[parameters.cursor] == '=';

    if (assigned) {
        parameters.cursor += 1;

        const ended = parameters.cursor == list.len;
        const valued = !ended and !GitConfig.is_space(list[parameters.cursor]);

        if (valued) {
            if (parameters.quoted_read(&parameters.value) == null) return null;
        }

        if (!parameters.list_advance()) return null;
        if (!parameters.name_assign(key.slice())) return null;

        const value = if (valued) parameters.value.slice() else null;
        return .{ .name = parameters.name.slice(), .value = value };
    }

    if (!parameters.list_advance()) return null;

    return parameters.joined_entry(key.slice());
}

fn joined_entry(parameters: *Parameters, held: []const u8) ?Entry {
    assert(held.len <= std.math.maxInt(u32));

    const equals = std.mem.findScalar(u8, held, '=');
    const key = std.mem.trim(u8, held[0 .. equals orelse held.len], " \t\r\n");

    if (!parameters.name_assign(key)) return null;

    const start = equals orelse {
        return .{ .name = parameters.name.slice(), .value = null };
    };

    assert(parameters.value.length == 0);

    parameters.value.append(held[start + 1 ..]);

    return .{ .name = parameters.name.slice(), .value = parameters.value.slice() };
}

fn list_advance(parameters: *Parameters) bool {
    assert(parameters.cursor <= parameters.list.len);

    const start = parameters.cursor;
    if (start == parameters.list.len) return true;

    for (parameters.list[start..]) |byte| {
        if (!GitConfig.is_space(byte)) break;

        parameters.cursor += 1;
    }

    assert(parameters.cursor <= parameters.list.len);

    return parameters.cursor > start;
}

fn quoted_read(parameters: *Parameters, out: *Text) ?Quoted {
    assert(parameters.cursor < parameters.list.len);
    assert(out.length == 0);

    const list = parameters.list;
    if (list[parameters.cursor] != '\'') return null;

    parameters.cursor += 1;

    for (parameters.cursor..list.len + 1) |_| {
        if (parameters.cursor >= list.len) return null;

        const byte = list[parameters.cursor];

        parameters.cursor += 1;

        if (byte != '\'') {
            out.push(byte);

            continue;
        }

        if (parameters.cursor == list.len) return .ended;

        const rest = list[parameters.cursor..];
        const resumed = rest.len > 2 and rest[0] == '\\' and rest[2] == '\'';
        const escaped = resumed and (rest[1] == '\'' or rest[1] == '!');

        if (!escaped) return .followed;

        out.push(rest[1]);
        parameters.cursor += 3;
    }

    unreachable;
}

fn name_assign(parameters: *Parameters, key: []const u8) bool {
    assert(key.len <= std.math.maxInt(u32));

    const first = std.mem.findScalar(u8, key, '.') orelse return false;
    const last = std.mem.findScalarLast(u8, key, '.') orelse return false;

    if (last == 0) return false;
    if (last + 1 == key.len) return false;
    if (!std.ascii.isAlphabetic(key[last + 1])) return false;

    parameters.name.clear();

    for (key, 0..) |byte, index| {
        const held = index >= first and index <= last;

        if (held) {
            if (byte == '\n') return false;

            parameters.name.push(byte);

            continue;
        }

        if (!GitConfig.is_name(byte)) return false;

        parameters.name.push(std.ascii.toLower(byte));
    }

    assert(parameters.name.overflowed or parameters.name.length == key.len);

    return true;
}

fn count_of(text: []const u8) ?u32 {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return 0;

    const held = std.mem.trimStart(u8, text, " \t\n\r\x0b\x0c");
    if (held.len == 0) return null;

    const signed = held[0] == '+' or held[0] == '-';
    const digits = if (signed) held[1..] else held;
    if (digits.len == 0) return null;

    var count: u64 = 0;

    for (digits) |digit| {
        if (!std.ascii.isDigit(digit)) return null;

        count = @min(count * 10 + (digit - '0'), @as(u64, pair_count_max) + 1);
    }

    const negative = held[0] == '-' and count > 0;

    if (negative) return null;
    if (count > pair_count_max) return null;

    assert(count <= pair_count_max);

    return @intCast(count);
}

fn expect_entries(
    variables: []const [2][]const u8,
    expected: []const Entry,
) !void {
    assert(variables.len > 0);
    assert(expected.len <= std.math.maxInt(u32));

    var map: std.process.Environ.Map = .init(std.testing.allocator);
    defer map.deinit();

    for (variables) |variable| try map.put(variable[0], variable[1]);

    var parameters: Parameters = .of(&map);

    for (expected) |held| {
        const entry = parameters.next() orelse return error.TestUnexpectedResult;

        try expectEqualStrings(held.name, entry.name);

        if (held.value) |value| {
            try expectEqualStrings(value, entry.value orelse return error.TestUnexpectedResult);
        } else {
            try expectEqual(null, entry.value);
        }
    }

    for (0..2) |_| {
        const extra = parameters.next();

        try expectEqual(null, extra);
    }
}

test "numbered pairs come before the quoted list" {
    try expect_entries(&.{
        .{ "GIT_CONFIG_COUNT", "2" },
        .{ "GIT_CONFIG_KEY_0", "CORE.ExcludesFile" },
        .{ "GIT_CONFIG_VALUE_0", "~/a " },
        .{ "GIT_CONFIG_KEY_1", "includeIf.gitdir:A.B/.Path" },
        .{ "GIT_CONFIG_VALUE_1", "" },
        .{
            "GIT_CONFIG_PARAMETERS",
            "'core.x=1=2' 'A.b'='it'\\''s'  'c.d'= 'e.f' ' g.h =y'",
        },
    }, &.{
        .{ .name = "core.excludesfile", .value = "~/a " },
        .{ .name = "includeif.gitdir:A.B/.path", .value = "" },
        .{ .name = "core.x", .value = "1=2" },
        .{ .name = "a.b", .value = "it's" },
        .{ .name = "c.d", .value = null },
        .{ .name = "e.f", .value = null },
        .{ .name = "g.h", .value = "y" },
    });
}

test "a parameter git refuses ends the list" {
    const kept: []const Entry = &.{.{ .name = "a.b", .value = "1" }};

    const lists = [_][]const u8{
        "'a.b'='1' c.d=2 'e.f'='3'",
        "'a.b'='1' 'c'='2'",
        "'a.b'='1' 'c.'='2'",
        "'a.b'='1' '.c'='2'",
        "'a.b'='1' 'c.1'='2'",
        "'a.b'='1' 'c_.d'='2'",
        "'a.b'='1' 'c.d'=2",
        "'a.b'='1' 'c.d'='2",
        "'a.b'='1' 'c.d'='2'x",
        "'a.b'='1' 'c.d'x",
        "'a.b'='1' ''",
    };

    for (lists) |list| try expect_entries(&.{.{ "GIT_CONFIG_PARAMETERS", list }}, kept);

    try expect_entries(
        &.{
            .{ "GIT_CONFIG_COUNT", "2" },
            .{ "GIT_CONFIG_KEY_0", "a.b" },
            .{ "GIT_CONFIG_VALUE_0", "1" },
            .{ "GIT_CONFIG_KEY_1", "a.c" },
            .{ "GIT_CONFIG_PARAMETERS", "'c.d'='2'" },
        },
        kept,
    );
}

test count_of {
    const cases = [_]struct { []const u8, ?u32 }{
        .{ "", 0 },
        .{ "0", 0 },
        .{ " 1", 1 },
        .{ "+1", 1 },
        .{ "001", 1 },
        .{ "-0", 0 },
        .{ "12", 12 },
        .{ "2147483647", 2147483647 },
        .{ "2147483648", null },
        .{ "99999999999999999999999", null },
        .{ "-1", null },
        .{ "1x", null },
        .{ "0x1", null },
        .{ " ", null },
        .{ "+", null },
        .{ "1_0", null },
    };

    for (cases) |case| try expectEqual(case[1], count_of(case[0]));
}

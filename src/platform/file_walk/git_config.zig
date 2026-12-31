const std = @import("std");
const assert = std.debug.assert;
const path = @import("../path.zig");
const expectEqual = std.testing.expectEqual;
const expectEqualStrings = std.testing.expectEqualStrings;
const GitConfig = @This();

budget: *u32,
ended: bool,
file: std.Io.File,
name: Text,
name_base: u32,
pending: ?u8,
reader: std.Io.File.Reader,
storage: [chunk_bytes_max]u8,
value: Text,

pub const Entry = struct {
    name: []const u8,
    value: ?[]const u8,
};

pub const Text = struct {
    bytes: [text_bytes_max]u8,
    length: u32,
    overflowed: bool,

    pub const empty: Text = .{ .bytes = undefined, .length = 0, .overflowed = false };

    pub fn append(text: *Text, bytes: []const u8) void {
        assert(bytes.len <= std.math.maxInt(u32));
        assert(text.length <= text.bytes.len);

        for (bytes) |byte| text.push(byte);
    }

    pub fn clear(text: *Text) void {
        assert(text.length <= text.bytes.len);

        text.length = 0;
        text.overflowed = false;

        assert(text.slice().len == 0);
    }

    pub fn push(text: *Text, byte: u8) void {
        assert(text.length <= text.bytes.len);

        if (text.length == text.bytes.len) {
            text.overflowed = true;

            return;
        }

        text.bytes[text.length] = byte;
        text.length += 1;

        assert(text.length <= text.bytes.len);
    }

    pub fn slice(text: *const Text) []const u8 {
        assert(text.length <= text.bytes.len);

        if (text.overflowed) return "";
        return text.bytes[0..text.length];
    }

    fn truncate(text: *Text, length: u32) void {
        assert(length <= text.length);
        assert(text.length <= text.bytes.len);

        text.length = length;
        text.overflowed = text.overflowed and length == text.bytes.len;
    }
};

pub const text_bytes_max: u32 = 1 << 11;
const byte_order_mark = "\xef\xbb\xbf";
const chunk_bytes_max: u32 = 1 << 12;
const open_cost: u32 = 1 << 10;

comptime {
    assert(chunk_bytes_max >= byte_order_mark.len);
    assert(open_cost > 0);
    assert(text_bytes_max >= path.platform.path_bytes_max);
}

pub fn open(config: *GitConfig, io: std.Io, name: []const u8, budget: *u32) bool {
    assert(name.len > 0);

    if (budget.* < open_cost) return false;

    budget.* -= open_cost;

    const file = path.open(io, name) catch |err| switch (err) {
        error.AccessDenied,
        error.FileNotFound,
        error.IsDirectory,
        error.NameTooLong,
        error.NotDirectory,
        error.PathNotFound,
        error.PermissionDenied,
        error.SymlinkLoop,
        error.Unexpected,
        => return false,
    };

    config.budget = budget;
    config.ended = false;
    config.file = file;
    config.name = .empty;
    config.name_base = 0;
    config.pending = null;
    config.reader = file.reader(io, &config.storage);
    config.value = .empty;
    config.byte_order_mark_skip();

    assert(config.name.slice().len == 0);

    return true;
}

pub fn close(config: *GitConfig, io: std.Io) void {
    assert(config.name_base <= config.name.length);

    config.file.close(io);
}

pub fn next(config: *GitConfig) ?Entry {
    assert(config.name_base <= config.name.length);

    const steps = config.steps_max();
    var comment = false;

    for (0..steps) |_| {
        const byte = config.byte_next();

        if (byte == '\n') {
            if (config.ended) return null;

            comment = false;

            continue;
        }

        if (comment) continue;
        if (is_space(byte)) continue;

        comment = is_comment(byte);

        if (comment) continue;

        if (byte == '[') {
            if (!config.section_read()) return null;

            continue;
        }

        if (!std.ascii.isAlphabetic(byte)) return null;
        return config.entry_read(byte);
    }

    unreachable;
}

pub fn is_name(byte: u8) bool {
    const named = std.ascii.isAlphanumeric(byte) or byte == '-';

    if (named) assert(!is_space(byte));
    return named;
}

pub fn is_space(byte: u8) bool {
    return switch (byte) {
        ' ', '\t', '\n', '\r' => true,
        else => false,
    };
}

fn byte_order_mark_skip(config: *GitConfig) void {
    assert(!config.ended);
    assert(config.pending == null);

    const lead = config.reader.interface.peek(byte_order_mark.len) catch |err| switch (err) {
        error.EndOfStream, error.ReadFailed => return,
    };

    if (std.mem.eql(u8, lead, byte_order_mark)) config.reader.interface.toss(lead.len);
}

fn byte_next(config: *GitConfig) u8 {
    if (config.ended) assert(config.pending == null);

    const byte = config.byte_read() orelse {
        config.ended = true;

        return '\n';
    };

    if (byte != '\r') return byte;

    const after = config.byte_read() orelse return byte;
    if (after == '\n') return after;

    assert(config.pending == null);

    config.pending = after;

    return byte;
}

fn byte_read(config: *GitConfig) ?u8 {
    if (config.pending) |held| {
        assert(!config.ended);

        config.pending = null;

        return held;
    }

    if (config.budget.* == 0) return null;

    config.budget.* -= 1;

    return config.reader.interface.takeByte() catch |err| switch (err) {
        error.EndOfStream, error.ReadFailed => null,
    };
}

fn steps_max(config: *const GitConfig) u64 {
    assert(config.name_base <= config.name.length);

    const steps = @as(u64, config.budget.*) + 3;

    assert(steps > config.budget.*);

    return steps;
}

fn is_comment(byte: u8) bool {
    return byte == '#' or byte == ';';
}

fn section_read(config: *GitConfig) bool {
    const steps = config.steps_max();

    config.name.clear();
    config.name_base = 0;

    for (0..steps) |_| {
        const byte = config.byte_next();

        if (config.ended) return false;
        if (byte == ']') break;

        if (is_space(byte)) {
            if (!config.subsection_read(byte)) return false;

            break;
        }

        const named = is_name(byte) or byte == '.';

        if (!named) return false;

        config.name.push(std.ascii.toLower(byte));
    } else unreachable;

    if (config.name.length == 0) return false;

    config.name.push('.');
    config.name_base = config.name.length;

    assert(config.name_base > 0);

    return true;
}

fn subsection_read(config: *GitConfig, first: u8) bool {
    assert(is_space(first));
    assert(config.name_base == 0);

    const steps = config.steps_max();
    var byte = first;

    for (0..steps) |_| {
        if (!is_space(byte)) break;
        if (byte == '\n') return false;

        byte = config.byte_next();
    } else unreachable;

    if (byte != '"') return false;

    config.name.push('.');

    for (0..steps) |_| {
        byte = config.byte_next();

        if (byte == '\n') return false;
        if (byte == '"') break;

        if (byte == '\\') {
            byte = config.byte_next();

            if (byte == '\n') return false;
        }

        config.name.push(byte);
    } else unreachable;

    return config.byte_next() == ']';
}

fn entry_read(config: *GitConfig, first: u8) ?Entry {
    assert(std.ascii.isAlphabetic(first));
    assert(config.name_base <= config.name.length);

    const steps = config.steps_max();
    var byte = first;

    config.name.truncate(config.name_base);

    for (0..steps) |_| {
        config.name.push(std.ascii.toLower(byte));

        byte = config.byte_next();

        if (!is_name(byte)) break;
    } else unreachable;

    for (0..steps) |_| {
        const blank = byte == ' ' or byte == '\t';

        if (!blank) break;

        byte = config.byte_next();
    } else unreachable;

    if (byte == '\n') return .{ .name = config.name.slice(), .value = null };
    if (byte != '=') return null;
    if (!config.value_read()) return null;

    return .{ .name = config.name.slice(), .value = config.value.slice() };
}

fn value_read(config: *GitConfig) bool {
    assert(config.name_base <= config.name.length);

    const steps = config.steps_max();
    var comment = false;
    var quoted = false;
    var trimmed: ?u32 = null;

    config.value.clear();

    for (0..steps) |_| {
        const byte = config.byte_next();

        if (byte == '\n') {
            if (quoted) return false;
            if (trimmed) |length| config.value.truncate(length);

            return true;
        }

        if (comment) continue;

        const plain = !quoted;
        const space = plain and is_space(byte);

        if (space) {
            if (config.value.length == 0) continue;
            if (trimmed == null) trimmed = config.value.length;

            config.value.push(byte);

            continue;
        }

        comment = plain and is_comment(byte);

        if (comment) continue;

        trimmed = null;

        switch (byte) {
            '"' => quoted = !quoted,
            '\\' => if (!config.escape_read()) return false,
            else => config.value.push(byte),
        }
    }

    unreachable;
}

fn escape_read(config: *GitConfig) bool {
    assert(config.value.length <= config.value.bytes.len);

    const escaped = config.byte_next();

    const decoded: u8 = switch (escaped) {
        '\n' => return true,
        '"', '\\' => escaped,
        'b' => 0x08,
        'n' => '\n',
        't' => '\t',
        else => return false,
    };

    config.value.push(decoded);

    assert(config.value.length > 0);

    return true;
}

fn expect_entries(data: []const u8, expected: []const Entry) !void {
    assert(expected.len <= std.math.maxInt(u32));

    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    try temporary.dir.writeFile(io, .{ .sub_path = "config", .data = data });

    var name_buffer: [path.platform.path_bytes_max]u8 = undefined;
    const name = name_buffer[0..try temporary.dir.realPathFile(io, "config", &name_buffer)];
    var budget: u32 = 1 << 24;
    var config: GitConfig = undefined;

    try std.testing.expect(config.open(io, name, &budget));
    defer config.close(io);

    for (expected) |held| {
        const entry = config.next() orelse return error.TestUnexpectedResult;

        try expectEqualStrings(held.name, entry.name);

        if (held.value) |value| {
            try expectEqualStrings(value, entry.value orelse return error.TestUnexpectedResult);
        } else {
            try expectEqual(null, entry.value);
        }
    }

    const extra = config.next();

    try expectEqual(null, extra);
}

test "entries carry the section, subsection, and value that git reads" {
    try expect_entries(
        "\xef\xbb\xbf# lead\n[Core]\n\tExcludesFile = \"~/a b\" # note\n\tbare\r\n" ++
            "[Core.Sub] key=1\n[core \"Sub \\\"x\\\\\"]Key = a  b  ;c\n[core \"\"]k = \"\" a\n",
        &.{
            .{ .name = "core.excludesfile", .value = "~/a b" },
            .{ .name = "core.bare", .value = null },
            .{ .name = "core.sub.key", .value = "1" },
            .{ .name = "core.Sub \"x\\.key", .value = "a  b" },
            .{ .name = "core..k", .value = "a" },
        },
    );

    try expect_entries("excludesfile = x\n", &.{.{ .name = "excludesfile", .value = "x" }});
    try expect_entries("", &.{});
    try expect_entries("\r", &.{});
}

test "a value ends at the end of the file and joins continued lines" {
    const kept: []const Entry = &.{.{ .name = "a.b", .value = "x" }};

    try expect_entries("[a]\nb = x\\", kept);
    try expect_entries("[a]\nb = \"x\"\\", kept);
    try expect_entries("[a]\nb = x\r", kept);
    try expect_entries("[a]\r\nb = \\\r\n  x\r\n", kept);
    try expect_entries("[a]\nb = x \\", &.{.{ .name = "a.b", .value = "x " }});
    try expect_entries("[a]\nb = x\\ty\\n\\\"\n", &.{.{ .name = "a.b", .value = "x\ty\n\"" }});
    try expect_entries("[a]\nb =\x0bx\x0b\n", &.{.{ .name = "a.b", .value = "\x0bx\x0b" }});
}

test "a line git refuses ends the file" {
    const refused = [_][]const u8{
        "[ a ]\nb = y\n",
        "[a b]\nb = y\n",
        "[a \"b\nc\"]\nb = y\n",
        "[a \"b\" ]\nb = y\n",
        "[]\nb = y\n",
        "[a]\nb c = y\n",
        "[a]\nb # y\n",
        "[a]\nb = \"y\n",
        "[a]\nb = \\q\n",
        "[a]\nb = y\\\r",
        "[a]\n1b = y\n",
        "\xef\xbbb = y\n",
        "[a",
        "\x00",
    };

    for (refused) |held| {
        if (held[0] == 0xef) {
            try expect_entries(held, &.{});
        } else {
            var data: [64]u8 = undefined;
            const lead = try std.mem.print(&data, "[z]\nz = 1\n{s}", .{held});

            try expect_entries(lead, &.{.{ .name = "z.z", .value = "1" }});
        }
    }
}

test "a name, value, or comment larger than its buffer leaves the rest readable" {
    const gpa = std.testing.allocator;
    const long_count = chunk_bytes_max + 1;
    var data: std.ArrayList(u8) = .empty;
    defer data.deinit(gpa);

    const parts = [_][2][]const u8{
        .{ "#", "\n" },
        .{ "[a \"", "\"]\nb = z\n" },
        .{ "[a]\nb = ", "\n" },
        .{ "", " = z\n" },
        .{ "", "\n" },
        .{ "c = ", "   \n" },
        .{ "", " = z\nb = y\n" },
    };

    for (parts) |part| {
        try data.appendSlice(gpa, part[0]);
        try data.appendNTimes(gpa, 'x', long_count);
        try data.appendSlice(gpa, part[1]);
    }

    try expect_entries(data.items, &.{
        .{ .name = "", .value = "z" },
        .{ .name = "a.b", .value = "" },
        .{ .name = "", .value = "z" },
        .{ .name = "", .value = null },
        .{ .name = "a.c", .value = "" },
        .{ .name = "", .value = "z" },
        .{ .name = "a.b", .value = "y" },
    });
}

test "a budget that runs out ends the file" {
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    try temporary.dir.writeFile(io, .{ .sub_path = "config", .data = "[a]\nb = c\nd = e\n" });

    var name_buffer: [path.platform.path_bytes_max]u8 = undefined;
    const name = name_buffer[0..try temporary.dir.realPathFile(io, "config", &name_buffer)];
    var budget: u32 = open_cost + 12;
    var config: GitConfig = undefined;

    try std.testing.expect(config.open(io, name, &budget));
    defer config.close(io);

    for ([_][]const u8{ "a.b", "a.d" }) |name_expected| {
        const entry = config.next() orelse return error.TestUnexpectedResult;

        try expectEqualStrings(name_expected, entry.name);
    }

    const extra = config.next();

    try expectEqual(null, extra);
    try expectEqual(0, budget);

    var refused: GitConfig = undefined;

    try std.testing.expect(!refused.open(io, name, &budget));
}

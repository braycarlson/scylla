const builtin = @import("builtin");
const std = @import("std");
const assert = std.debug.assert;
const Buffer = @import("../stdx.zig").bounded.Buffer;
pub const CapacityError = error{Overflow};
pub const Error = CapacityError || SyntaxError;
pub const SyntaxError = error{SchemeNotFile};

const FileParts = struct {
    authority: []const u8,
    path: []const u8,
};

const Parsed = union(enum) {
    file: FileParts,
    plain: []const u8,
};

const TestCase = struct {
    expected: []const u8,
    input: []const u8,
};

const authority_mark = "://";
const escape_bytes: u32 = 3;
const file_scheme = "file:";
const hex_base: u8 = 16;
const hex_digits = "0123456789ABCDEF";
const hex_letter: u8 = 10;
const localhost = "localhost";
const nibble_mask: u8 = 0x0F;
const nibble_shift: u3 = 4;
const out_capacity: u32 = 1 << 10;
const scheme = "file://";
const unreserved_marks = "/-._~:";

comptime {
    assert(hex_digits.len == hex_base);
    assert(hex_base == @as(u16, nibble_mask) + 1);
}

pub fn bytes_max(path_bytes_max: u32) u32 {
    assert(path_bytes_max > 0);

    const bytes: u32 = @as(u32, scheme.len) + 1 + path_bytes_max * escape_bytes;

    assert(bytes > path_bytes_max);

    return bytes;
}

pub fn decode(target: *Buffer, uri: []const u8) Error!void {
    assert(uri.len <= std.math.maxInt(u32));

    target.clear();

    const parsed = parse_uri(uri) orelse return error.SchemeNotFile;

    switch (parsed) {
        .plain => |path| try target.push(path),
        .file => |parts| try decode_file(target, &parts),
    }

    assert(target.count() <= uri.len);
}

pub fn encode(target: *Buffer, path: []const u8) CapacityError!void {
    assert(path.len <= std.math.maxInt(u32));

    try encode_for(target, path, builtin.target.os.tag == .windows);

    assert(std.mem.startsWith(u8, target.const_slice(), scheme));
}

fn decode_file(target: *Buffer, parts: *const FileParts) CapacityError!void {
    assert(parts.authority.len <= std.math.maxInt(u32));
    assert(parts.path.len <= std.math.maxInt(u32));

    if (parts.authority.len > 0) {
        try target.push("//");
        try decoded(target, parts.authority);
        try decoded(target, parts.path);

        return;
    }

    try decoded(target, parts.path);

    if (is_drive_rooted(target.const_slice())) {
        const length = target.count();

        target.splice(.between(.{ .start = 0, .stop = 1 }), "") catch unreachable;

        assert(target.count() + 1 == length);
    }
}

fn decoded(target: *Buffer, text: []const u8) CapacityError!void {
    assert(text.len <= std.math.maxInt(u32));

    const written_before = target.count();
    var index: usize = 0;

    while (index < text.len) {
        const escaped = escape_at(text, index);

        if (escaped) |byte| {
            try target.push_byte(byte);
            index += 3;

            continue;
        }

        try target.push_byte(text[index]);
        index += 1;
    }

    assert(index == text.len);
    assert(target.count() - written_before <= text.len);
}

fn encode_for(
    target: *Buffer,
    path: []const u8,
    comptime windows: bool,
) CapacityError!void {
    assert(path.len <= std.math.maxInt(u32));

    target.clear();

    try target.push(scheme);

    const rooted = is_rooted(path, windows);

    if (!rooted) try target.push_byte('/');

    try encoded(target, path, windows);

    assert(std.mem.startsWith(u8, target.const_slice(), scheme));
    assert(target.count() >= scheme.len + path.len);
}

fn encoded(
    target: *Buffer,
    path: []const u8,
    comptime windows: bool,
) CapacityError!void {
    assert(path.len <= std.math.maxInt(u32));

    const written_before = target.count();

    for (path) |byte| {
        const held = encoded_byte(byte, windows);

        if (is_unreserved(held)) {
            try target.push_byte(held);

            continue;
        }

        const high = hex_digits[held >> nibble_shift];
        const low = hex_digits[held & nibble_mask];

        try target.push(&.{ '%', high, low });
    }

    assert(target.count() - written_before >= path.len);
    assert(target.count() - written_before <= path.len * escape_bytes);
}

fn encoded_byte(byte: u8, comptime windows: bool) u8 {
    if (windows) {
        if (byte == '\\') return '/';
    }

    return byte;
}

fn is_file_scheme(uri: []const u8) bool {
    if (uri.len < file_scheme.len) return false;
    return std.ascii.eqlIgnoreCase(uri[0..file_scheme.len], file_scheme);
}

fn is_local_host(host: []const u8) bool {
    if (host.len == 0) return true;
    return std.ascii.eqlIgnoreCase(host, localhost);
}

fn is_rooted(path: []const u8, comptime windows: bool) bool {
    if (std.mem.startsWith(u8, path, "/")) return true;

    if (windows) {
        return std.mem.startsWith(u8, path, "\\");
    }

    return false;
}

fn is_unreserved(byte: u8) bool {
    if (std.ascii.isAlphanumeric(byte)) return true;
    return std.mem.findScalar(u8, unreserved_marks, byte) != null;
}

fn escape_at(text: []const u8, index: usize) ?u8 {
    assert(index < text.len);

    if (text[index] != '%') return null;
    if (index + 2 >= text.len) return null;

    const high = nibble_of(text[index + 1]) orelse return null;
    const low = nibble_of(text[index + 2]) orelse return null;

    assert(high < hex_base);
    assert(low < hex_base);

    return high * hex_base + low;
}

fn parse_uri(uri: []const u8) ?Parsed {
    assert(uri.len <= std.math.maxInt(u32));

    if (is_file_scheme(uri)) {
        const rest = uri[file_scheme.len..];

        if (std.mem.startsWith(u8, rest, "//")) {
            return .{ .file = parse_authority(strip_query_fragment(rest[2..])) };
        }

        if (std.mem.startsWith(u8, rest, "/")) {
            return .{ .file = .{ .authority = "", .path = strip_query_fragment(rest) } };
        }
    }

    if (std.mem.find(u8, uri, authority_mark) != null) return null;

    assert(std.mem.find(u8, uri, authority_mark) == null);

    return .{ .plain = uri };
}

fn parse_authority(rest: []const u8) FileParts {
    assert(rest.len <= std.math.maxInt(u32));

    const slash = std.mem.findScalar(u8, rest, '/');
    const host = if (slash) |index| rest[0..index] else rest;
    const path = if (slash) |index| rest[index..] else "";

    assert(host.len + path.len == rest.len);

    if (is_local_host(host)) {
        return .{ .authority = "", .path = path };
    }

    return .{ .authority = host, .path = path };
}

fn strip_query_fragment(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    const end = std.mem.findAny(u8, text, "?#") orelse text.len;

    assert(end <= text.len);

    return text[0..end];
}

fn is_drive_rooted(path: []const u8) bool {
    if (path.len < 3) return false;
    if (path[0] != '/') return false;
    if (!std.ascii.isAlphabetic(path[1])) return false;

    assert(path.len >= 3);

    return path[2] == ':' or path[2] == '|';
}

fn nibble_of(byte: u8) ?u8 {
    if (!std.ascii.isHex(byte)) return null;

    const nibble: u8 = switch (byte) {
        '0'...'9' => byte - '0',
        'a'...'f' => byte - 'a' + hex_letter,
        'A'...'F' => byte - 'A' + hex_letter,
        else => return null,
    };

    assert(nibble < hex_base);

    return nibble;
}

fn decode_expect(target: *Buffer, case: *const TestCase) !void {
    assert(case.input.len <= std.math.maxInt(u32));

    try decode(target, case.input);
    try std.testing.expectEqualStrings(case.expected, target.const_slice());
}

fn encode_expect(target: *Buffer, case: *const TestCase) !void {
    assert(case.input.len <= std.math.maxInt(u32));

    try encode(target, case.input);
    try std.testing.expectEqualStrings(case.expected, target.const_slice());
}

test decode {
    var target = try Buffer.init(std.testing.allocator, out_capacity);
    defer target.deinit(std.testing.allocator);

    try decode(&target, "file:///home/one%20two/page.html");
    try std.testing.expectEqualStrings("/home/one two/page.html", target.const_slice());
    try std.testing.expectError(error.SchemeNotFile, decode(&target, "http://example.com/a"));
}

test encode {
    const spaces: [out_capacity]u8 = @splat(' ');
    var target = try Buffer.init(std.testing.allocator, out_capacity);
    defer target.deinit(std.testing.allocator);

    try encode(&target, "/home/one two/page.html");
    try std.testing.expectEqualStrings("file:///home/one%20two/page.html", target.const_slice());
    try std.testing.expectError(error.Overflow, encode(&target, &spaces));
}

test "a uri reads back as its path" {
    var target = try Buffer.init(std.testing.allocator, out_capacity);
    defer target.deinit(std.testing.allocator);

    try decode_expect(&target, &.{
        .expected = "/home/one/page.html",
        .input = "file:///home/one/page.html",
    });

    try decode_expect(&target, &.{
        .expected = "/home/one/page.html",
        .input = "file://localhost/home/one/page.html",
    });

    try decode_expect(&target, &.{
        .expected = "//localhostile/page.html",
        .input = "file://localhostile/page.html",
    });

    try decode_expect(&target, &.{
        .expected = "//server/share/x.py",
        .input = "file://server/share/x.py",
    });

    try decode_expect(&target, &.{
        .expected = "//wsl.localhost/Ubuntu/home/u/x.py",
        .input = "file://wsl.localhost/Ubuntu/home/u/x.py",
    });

    try decode_expect(&target, &.{
        .expected = "/tmp/a.py",
        .input = "file:///tmp/a.py?x=1#frag",
    });

    try decode_expect(&target, &.{
        .expected = "/tmp/a?b#c.py",
        .input = "file:///tmp/a%3Fb%23c.py?x=1#frag",
    });

    try decode_expect(&target, &.{
        .expected = "/tmp/a.py",
        .input = "file:/tmp/a.py",
    });

    try decode_expect(&target, &.{
        .expected = "/tmp/a.py",
        .input = "FILE:///tmp/a.py",
    });

    try decode_expect(&target, &.{
        .expected = "/tmp/a.py",
        .input = "FILE://LOCALHOST/tmp/a.py",
    });

    try decode_expect(&target, &.{
        .expected = "/home/one two/a.b.c.html",
        .input = "file:///home/one%20two/a%2Eb%2ec.html",
    });

    try decode_expect(&target, &.{ .expected = "/tmp/a.rs", .input = "/tmp/a.rs" });

    try decode_expect(&target, &.{
        .expected = "/tmp/100%41/x.py",
        .input = "/tmp/100%41/x.py",
    });

    try decode_expect(&target, &.{
        .expected = "pct/d%41x/main.zig",
        .input = "pct/d%41x/main.zig",
    });
}

test "an escape that is not two digits is left alone" {
    var target = try Buffer.init(std.testing.allocator, out_capacity);
    defer target.deinit(std.testing.allocator);

    try decode_expect(&target, &.{
        .expected = "/tmp/100%.rs",
        .input = "file:///tmp/100%.rs",
    });

    try decode_expect(&target, &.{
        .expected = "/tmp/%zz.rs",
        .input = "file:///tmp/%zz.rs",
    });

    try decode_expect(&target, &.{ .expected = "/tmp/a%2", .input = "file:///tmp/a%2" });
}

test "a windows drive loses the uris own slash" {
    var target = try Buffer.init(std.testing.allocator, out_capacity);
    defer target.deinit(std.testing.allocator);

    try decode_expect(&target, &.{
        .expected = "C:/one/page.html",
        .input = "file:///C:/one/page.html",
    });

    try decode_expect(&target, &.{
        .expected = "c:/code/a.rs",
        .input = "file:///c%3a/code/a.rs",
    });

    try decode_expect(&target, &.{
        .expected = "C|/code/a.rs",
        .input = "file:///C|/code/a.rs",
    });
}

test "another scheme names no file" {
    var target = try Buffer.init(std.testing.allocator, out_capacity);
    defer target.deinit(std.testing.allocator);

    try std.testing.expectError(
        error.SchemeNotFile,
        decode(&target, "http://example.com/page.html"),
    );

    try std.testing.expectError(error.SchemeNotFile, decode(&target, "untitled://a"));
}

test "a path writes back as a uri" {
    var target = try Buffer.init(std.testing.allocator, out_capacity);
    defer target.deinit(std.testing.allocator);

    try encode_expect(&target, &.{
        .expected = "file:///home/one/page.html",
        .input = "/home/one/page.html",
    });

    try encode_expect(&target, &.{
        .expected = "file:///home/one%20two/page.html",
        .input = "/home/one two/page.html",
    });

    try encode_for(&target, "C:\\one\\page.html", true);
    try std.testing.expectEqualStrings("file:///C:/one/page.html", target.const_slice());

    try encode_for(&target, "/tmp/a\\b.py", false);
    try std.testing.expectEqualStrings("file:///tmp/a%5Cb.py", target.const_slice());

    if (builtin.target.os.tag == .windows) {
        try encode_expect(&target, &.{
            .expected = "file:///C:/one/page.html",
            .input = "C:\\one\\page.html",
        });
    } else {
        try encode_expect(&target, &.{
            .expected = "file:///tmp/a%5Cb.py",
            .input = "/tmp/a\\b.py",
        });
    }
}

test "every path survives the round trip" {
    var uri = try Buffer.init(std.testing.allocator, out_capacity);
    defer uri.deinit(std.testing.allocator);

    var path = try Buffer.init(std.testing.allocator, out_capacity);
    defer path.deinit(std.testing.allocator);

    const paths = [_][]const u8{
        "/home/one/page.html",
        "/home/one two/page.html",
        "/home/one+two/page.html",
        "/home/one%two/page.html",
        "/tmp/100%41/x.py",
        "C:/one/page.html",
    };

    for (paths) |held| {
        try encode(&uri, held);
        try decode(&path, uri.const_slice());
        try std.testing.expectEqualStrings(held, path.const_slice());
    }

    if (builtin.target.os.tag != .windows) {
        try encode(&uri, "/tmp/a\\b.py");
        try decode(&path, uri.const_slice());
        try std.testing.expectEqualStrings("/tmp/a\\b.py", path.const_slice());
    }
}

test "the longest escaped path fits the uri bytes" {
    var target = try Buffer.init(std.testing.allocator, bytes_max(4));
    defer target.deinit(std.testing.allocator);

    try encode(&target, "    ");
    try std.testing.expectEqual(bytes_max(4), target.count());
}

test "a path that outgrows the buffer is refused" {
    var target = try Buffer.init(std.testing.allocator, 8);
    defer target.deinit(std.testing.allocator);

    try std.testing.expectError(error.Overflow, decode(&target, "file:///home/one/page.html"));
    try std.testing.expectError(error.Overflow, encode(&target, "/a"));
    try encode(&target, "");
    try std.testing.expectEqualStrings("file:///", target.const_slice());
}

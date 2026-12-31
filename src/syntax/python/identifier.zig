const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const nfkc = @import("../../text.zig").nfkc;
const stdlib = @import("stdlib.zig");
const unicode = @import("../../text.zig").unicode;

const NamePair = struct {
    left: []const u8,
    right: []const u8,
};

pub const Normal = struct {
    name: []const u8,
    text: []const u8,
};

const Reader = struct {
    index: u32,
    parts: [part_count][]const u8,
    stream: nfkc.Stream,

    fn init(spelling: *const Spelling) Reader {
        assert(spelling.text.len > 0);
        assert(spelling.text.len <= std.math.maxInt(u32));

        const bare = spelling.class.len == 0;

        return .{
            .index = 0,
            .parts = .{ if (bare) "" else "_", spelling.class, spelling.text },
            .stream = .init("", edition_newest),
        };
    }

    fn next(reader: *Reader) ?u21 {
        assert(reader.index <= part_count);

        for (0..part_count + 1) |_| {
            if (reader.stream.next()) |scalar| return scalar;
            if (reader.index == part_count) return null;

            reader.stream = .init(reader.parts[reader.index], edition_newest);
            reader.index += 1;
        }

        unreachable;
    }
};

pub const Spelling = struct {
    class: []const u8,
    text: []const u8,

    fn scalar_limit(spelling: *const Spelling) u64 {
        assert(spelling.class.len <= std.math.maxInt(u32));
        assert(spelling.text.len <= std.math.maxInt(u32));

        return nfkc.scalar_limit_of(spelling.class) + nfkc.scalar_limit_of(spelling.text) + 1;
    }
};

pub const bytes_max: u32 = 1 << 11;

const constants = [_][]const u8{
    "False",
    "None",
    "True",
};

const edition_newest: nfkc.Edition = .unicode_17;
const part_count: u32 = 3;

pub fn constant_for(name: []const u8, version: PythonVersion) ?[]const u8 {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    if (is_ascii(name)) return null;

    for (constants) |constant| {
        if (streams_equal(&.{ .left = constant, .right = name }, version)) return constant;
    }

    return null;
}

pub fn equal(left: []const u8, right: []const u8) bool {
    assert(left.len <= std.math.maxInt(u32));
    assert(right.len <= std.math.maxInt(u32));

    return equal_for(&.{ .left = left, .right = right }, .py315);
}

pub fn equal_for(
    pair: *const struct { left: []const u8, right: []const u8 },
    version: PythonVersion,
) bool {
    assert(pair.left.len <= std.math.maxInt(u32));
    assert(pair.right.len <= std.math.maxInt(u32));

    if (std.mem.eql(u8, pair.left, pair.right)) return true;

    if (is_ascii(pair.left)) {
        if (is_ascii(pair.right)) return false;
    }

    return streams_equal(&.{ .left = pair.left, .right = pair.right }, version);
}

pub fn hash(name: []const u8) u32 {
    assert(name.len <= std.math.maxInt(u32));

    return hash_for(name, .py315);
}

pub fn hash_for(name: []const u8, version: PythonVersion) u32 {
    assert(name.len <= std.math.maxInt(u32));

    if (is_ascii(name)) return std.hash.Fnv1a_32.hash(name);

    var buffer: [unicode.width_max]u8 = undefined;
    var hasher = std.hash.Fnv1a_32.init();
    var stream: nfkc.Stream = .init(name, edition_of(version));

    for (0..nfkc.scalar_limit_of(name)) |_| {
        const scalar = stream.next() orelse return hasher.final();

        hasher.update(nfkc.encode(scalar, &buffer));
    }

    unreachable;
}

pub fn is_ascii(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    for (text) |byte| {
        if (byte >= 0x80) return false;
    }

    return true;
}

pub fn is_constant(name: []const u8) bool {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return is_constant_for(name, .py315);
}

pub fn is_constant_for(name: []const u8, version: PythonVersion) bool {
    assert(name.len > 0);
    assert(name.len <= std.math.maxInt(u32));

    return constant_for(name, version) != null;
}

pub fn is_normalized(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    return is_normalized_for(name, .py315);
}

pub fn is_normalized_for(name: []const u8, version: PythonVersion) bool {
    assert(name.len <= std.math.maxInt(u32));

    if (is_ascii(name)) return true;
    return normalizes_for(&.{ .name = name, .text = name }, version);
}

pub fn is_private(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    if (is_ascii(name)) return stdlib.is_mangled_private(name);

    var count: u32 = 0;
    var stream: nfkc.Stream = .init(name, edition_newest);
    var trailing: u32 = 0;

    for (0..nfkc.scalar_limit_of(name)) |_| {
        const scalar = stream.next() orelse break;
        const underscore = scalar == '_';

        if (count < 2) {
            if (!underscore) return false;
        }

        count += 1;
        trailing = if (underscore) trailing + 1 else 0;
    }

    assert(trailing <= count);

    return count > 2 and trailing < 2;
}

pub fn normalized(name: []const u8, buffer: *[bytes_max]u8) []const u8 {
    assert(name.len <= std.math.maxInt(u32));

    return normalized_for(name, buffer, .py315);
}

pub fn normalized_for(
    name: []const u8,
    buffer: *[bytes_max]u8,
    version: PythonVersion,
) []const u8 {
    assert(name.len <= std.math.maxInt(u32));

    if (is_ascii(name)) return name;

    const held = written_for(name, buffer, version) orelse return name;

    assert(held.len <= bytes_max);

    return held;
}

pub fn normalizes(normal: *const Normal) bool {
    assert(normal.name.len <= std.math.maxInt(u32));
    assert(normal.text.len <= std.math.maxInt(u32));

    if (is_ascii(normal.name)) return std.mem.eql(u8, normal.name, normal.text);
    return normalizes_for(normal, .py315);
}

pub fn spelled_equal(pair: struct { left: *const Spelling, right: *const Spelling }) bool {
    assert(pair.left.text.len > 0);
    assert(pair.right.text.len > 0);

    var first: Reader = .init(pair.left);
    var second: Reader = .init(pair.right);

    for (0..pair.left.scalar_limit()) |_| {
        const scalar = first.next() orelse return second.next() == null;
        if (second.next() != scalar) return false;
    }

    unreachable;
}

pub fn spelled_hash(spelling: *const Spelling) u32 {
    assert(spelling.text.len > 0);
    assert(spelling.text.len <= std.math.maxInt(u32));

    var buffer: [unicode.width_max]u8 = undefined;
    var hasher = std.hash.Fnv1a_32.init();
    var reader: Reader = .init(spelling);

    for (0..spelling.scalar_limit()) |_| {
        const scalar = reader.next() orelse return hasher.final();

        hasher.update(nfkc.encode(scalar, &buffer));
    }

    unreachable;
}

pub fn spelled_pushed(target: *ArrayType(u8), spelling: *const Spelling) bool {
    assert(spelling.text.len > 0);
    assert(target.count() <= target.capacity());

    var buffer: [unicode.width_max]u8 = undefined;
    var reader: Reader = .init(spelling);

    for (0..spelling.scalar_limit()) |_| {
        const scalar = reader.next() orelse return true;
        const bytes = nfkc.encode(scalar, &buffer);
        if (bytes.len > target.unused_capacity()) return false;

        target.push_slice(bytes);
    }

    unreachable;
}

pub fn stripped(name: []const u8) []const u8 {
    assert(name.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    for (0..name.len) |_| {
        const decoded = unicode.decode(name, offset) orelse break;
        var stream: nfkc.Stream = .init(name[offset..][0..decoded.width], edition_newest);
        if (stream.next() != '_') break;

        offset += decoded.width;
        if (offset == name.len) break;
    }

    assert(offset <= name.len);

    return name[offset..];
}

pub fn written(name: []const u8, target: []u8) ?[]u8 {
    assert(name.len <= std.math.maxInt(u32));
    assert(target.len <= std.math.maxInt(u32));

    return written_for(name, target, .py315);
}

pub fn written_for(name: []const u8, target: []u8, version: PythonVersion) ?[]u8 {
    assert(name.len <= std.math.maxInt(u32));
    assert(target.len <= std.math.maxInt(u32));

    if (is_ascii(name)) return copied(name, target);

    var buffer: [unicode.width_max]u8 = undefined;
    var length: usize = 0;
    var stream: nfkc.Stream = .init(name, edition_of(version));

    for (0..nfkc.scalar_limit_of(name)) |_| {
        const scalar = stream.next() orelse return target[0..length];
        const bytes = nfkc.encode(scalar, &buffer);
        if (bytes.len > target.len - length) return null;

        @memcpy(target[length..][0..bytes.len], bytes);
        length += bytes.len;
    }

    unreachable;
}

fn copied(name: []const u8, target: []u8) ?[]u8 {
    assert(name.len <= std.math.maxInt(u32));
    assert(target.len <= std.math.maxInt(u32));

    if (name.len > target.len) return null;

    @memcpy(target[0..name.len], name);

    return target[0..name.len];
}

fn edition_of(version: PythonVersion) nfkc.Edition {
    assert(@backingInt(version) <= @backingInt(PythonVersion.py315));

    return if (version == .py315) .unicode_17 else .unicode_16;
}

fn normalizes_for(normal: *const Normal, version: PythonVersion) bool {
    assert(normal.name.len <= std.math.maxInt(u32));
    assert(normal.text.len <= std.math.maxInt(u32));

    var buffer: [unicode.width_max]u8 = undefined;
    var offset: usize = 0;
    var stream: nfkc.Stream = .init(normal.name, edition_of(version));

    for (0..nfkc.scalar_limit_of(normal.name)) |_| {
        const scalar = stream.next() orelse return offset == normal.text.len;
        const bytes = nfkc.encode(scalar, &buffer);
        if (!std.mem.startsWith(u8, normal.text[offset..], bytes)) return false;

        offset += bytes.len;
    }

    unreachable;
}

fn streams_equal(pair: *const NamePair, version: PythonVersion) bool {
    assert(pair.left.len <= std.math.maxInt(u32));
    assert(pair.right.len <= std.math.maxInt(u32));

    const edition = edition_of(version);
    var left: nfkc.Stream = .init(pair.left, edition);
    var right: nfkc.Stream = .init(pair.right, edition);

    for (0..nfkc.scalar_limit_of(pair.left)) |_| {
        const scalar = left.next() orelse return right.next() == null;
        if (right.next() != scalar) return false;
    }

    unreachable;
}

test equal {
    try std.testing.expect(equal("fi", "\u{fb01}"));
    try std.testing.expect(equal("\u{ff58}", "x"));
    try std.testing.expect(equal("K", "\u{212a}"));
    try std.testing.expect(equal("\u{e9}", "e\u{301}"));
    try std.testing.expect(equal("print", "\u{ff50}\u{ff52}\u{ff49}\u{ff4e}\u{ff54}"));
    try std.testing.expect(!equal("fi", "f"));
    try std.testing.expect(!equal("\u{e9}", "e"));
}

test hash {
    try std.testing.expectEqual(hash("fi"), hash("\u{fb01}"));
    try std.testing.expectEqual(hash("x"), hash("\u{ff58}"));
    try std.testing.expectEqual(std.hash.Fnv1a_32.hash("value"), hash("value"));
}

test is_constant {
    try std.testing.expect(is_constant("N\u{ba}ne"));
    try std.testing.expect(is_constant("Tru\u{1d49}"));
    try std.testing.expect(is_constant("Fal\u{17f}e"));
    try std.testing.expect(!is_constant("None"));
    try std.testing.expect(!is_constant("N\u{ba}n"));
}

test is_normalized {
    try std.testing.expect(is_normalized("name"));
    try std.testing.expect(is_normalized("\u{e9}"));
    try std.testing.expect(!is_normalized("e\u{301}"));
    try std.testing.expect(!is_normalized("\u{fb01}"));
}

test written {
    var target: [4]u8 = undefined;
    const fix = written("\u{fb01}x", &target).?;

    try std.testing.expectEqualStrings("fix", fix);

    const name = written("name", &target).?;

    try std.testing.expectEqualStrings("name", name);

    const overflow_ascii = written("names", &target);

    try std.testing.expectEqual(null, overflow_ascii);

    const overflow_ligatures = written("\u{fb01}\u{fb02}x", &target);

    try std.testing.expectEqual(null, overflow_ligatures);
}

test "unicode 17 NFKC delta applies for Python 3.15 and preserves 3.14" {
    try std.testing.expect(!equal_for(&.{ .left = "\u{a7f1}", .right = "S" }, .py314));
    try std.testing.expect(equal_for(&.{ .left = "\u{a7f1}", .right = "S" }, .py315));
    try std.testing.expectEqual(hash_for("\u{a7f1}", .py315), hash_for("S", .py315));
    try std.testing.expect(equal_for(&.{ .left = "\u{a7f1}\u{301}", .right = "\u{15a}" }, .py315));

    try std.testing.expect(
        !equal_for(&.{ .left = "a\u{1add}\u{301}", .right = "a\u{301}\u{1add}" }, .py314),
    );

    try std.testing.expect(
        equal_for(&.{ .left = "a\u{1add}\u{301}", .right = "a\u{301}\u{1add}" }, .py315),
    );

    try std.testing.expect(
        equal_for(&.{ .left = "a\u{1add}\u{301}", .right = "\u{e1}\u{1add}" }, .py315),
    );

    try std.testing.expect(
        equal_for(&.{ .left = "a\u{1acf}\u{323}", .right = "a\u{323}\u{1acf}" }, .py315),
    );

    try std.testing.expect(
        equal_for(&.{ .left = "a\u{1acf}\u{323}", .right = "\u{1ea1}\u{1acf}" }, .py315),
    );

    try std.testing.expect(
        !equal_for(&.{ .left = "e\u{1acf}\u{301}", .right = "\u{e9}\u{1acf}" }, .py315),
    );

    try std.testing.expect(
        equal_for(&.{ .left = "a\u{1aeb}\u{301}", .right = "\u{e1}\u{1aeb}" }, .py315),
    );

    try std.testing.expect(
        equal_for(&.{ .left = "a\u{10efa}\u{301}", .right = "\u{e1}\u{10efa}" }, .py315),
    );

    try std.testing.expect(
        equal_for(&.{ .left = "a\u{1e6e3}\u{323}", .right = "\u{1ea1}\u{1e6e3}" }, .py315),
    );

    var target: [32]u8 = undefined;
    const mixed = "a\u{316}\u{1add}\u{30d}\u{1acf}\u{35d}\u{1aeb}";
    const out = written_for(mixed, &target, .py315).?;

    try std.testing.expectEqualStrings(mixed, out);

    const reordered_proxy = written_for("a\u{1acf}\u{30d}\u{1add}\u{316}", &target, .py315).?;

    try std.testing.expectEqualStrings("a\u{1add}\u{316}\u{1acf}\u{30d}", reordered_proxy);

    const tail: [600]u8 = @splat('a');
    const long_left = tail ++ "\u{a7f1}\u{301}";
    const long_right = tail ++ "\u{15a}";

    try std.testing.expect(equal_for(&.{ .left = long_left, .right = long_right }, .py315));
    try std.testing.expectEqual(hash_for(long_left, .py315), hash_for(long_right, .py315));
}

test "identifiers past 512 scalars compare and hash by NFKC" {
    const tail: [600]u8 = @splat('a');
    const left_long = "\u{fb01}" ++ tail;
    const right_long = "fi" ++ tail;
    const diff_long = "fi" ++ tail ++ "b";

    try std.testing.expect(equal(left_long, right_long));
    try std.testing.expect(equal(right_long, left_long));
    try std.testing.expect(!equal(left_long, diff_long));
    try std.testing.expectEqual(hash(left_long), hash(right_long));
    try std.testing.expect(!is_normalized(left_long));
    try std.testing.expect(is_normalized(right_long));

    const ligatures: [1_000][3]u8 = @splat("\u{fb01}".*);
    const expanded: [1_000][2]u8 = @splat("fi".*);
    const ligature_bytes = std.mem.sliceAsBytes(&ligatures);
    const expanded_bytes = std.mem.sliceAsBytes(&expanded);

    try std.testing.expect(equal(ligature_bytes, expanded_bytes));
    try std.testing.expectEqual(hash(ligature_bytes), hash(expanded_bytes));

    const edge: [511]u8 = @splat('a');
    const decomposed = edge ++ "a\u{301}\u{328}\u{fb01}";
    const composed = edge ++ "\u{105}\u{301}fi";

    try std.testing.expect(equal(decomposed, composed));
    try std.testing.expectEqual(hash(decomposed), hash(composed));

    const indic_left = edge ++ "\u{b47}\u{b3e}" ++ edge;
    const indic_right = edge ++ "\u{b4b}" ++ edge;

    try std.testing.expect(equal(indic_left, indic_right));
    try std.testing.expectEqual(hash(indic_left), hash(indic_right));

    const arabic: [100][3]u8 = @splat("\u{fdfa}".*);
    const arabic_once = "\u{635}\u{644}\u{649} \u{627}\u{644}\u{644}\u{647} " ++
        "\u{639}\u{644}\u{64a}\u{647} \u{648}\u{633}\u{644}\u{645}";
    var arabic_expanded: [100 * arabic_once.len]u8 = undefined;

    for (0..100) |index| {
        @memcpy(arabic_expanded[index * arabic_once.len ..][0..arabic_once.len], arabic_once);
    }

    try std.testing.expect(equal(std.mem.sliceAsBytes(&arabic), &arabic_expanded));
    try std.testing.expectEqual(hash(std.mem.sliceAsBytes(&arabic)), hash(&arabic_expanded));

    var big_target: [2_048]u8 = undefined;
    const out = written(ligature_bytes, &big_target).?;

    try std.testing.expectEqualStrings(expanded_bytes, out);
}

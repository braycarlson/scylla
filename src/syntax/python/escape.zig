const std = @import("std");
const assert = std.debug.assert;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Sha256 = std.crypto.hash.sha2.Sha256;

const Entry = struct {
    end: u32,
    point: u21,
    shared: u32,
    since: PythonVersion,
    suffix: []const u8,
};

const HexEscape = struct {
    digits: u32,
    offset: u32,
};

const Jamo = struct {
    index: u32,
    length: u32,
};

const PrefixedName = struct {
    name: []const u8,
    prefix: []const u8,
};

const Range = struct {
    first: u32,
    last: u32,
};

pub const LiteralFault = enum {
    escape,
    non_ascii_bytes,
};

const egyptian_prefix = "EGYPTIAN HIEROGLYPH-";

const egyptian_ranges = [_]Range{
    .{ .first = 0x13460, .last = 0x143fa },
};

const ideograph_prefix = "CJK UNIFIED IDEOGRAPH-";

const ideograph_ranges_38 = [_]Range{
    .{ .first = 0x3400, .last = 0x4db5 },
    .{ .first = 0x4e00, .last = 0x9fef },
    .{ .first = 0x20000, .last = 0x2a6d6 },
    .{ .first = 0x2a700, .last = 0x2b734 },
    .{ .first = 0x2b740, .last = 0x2b81d },
    .{ .first = 0x2b820, .last = 0x2cea1 },
    .{ .first = 0x2ceb0, .last = 0x2ebef },
};

const ideograph_ranges_39 = [_]Range{
    .{ .first = 0x3400, .last = 0x4dbf },
    .{ .first = 0x4e00, .last = 0x9ffc },
    .{ .first = 0x20000, .last = 0x2a6dd },
    .{ .first = 0x2a700, .last = 0x2b734 },
    .{ .first = 0x2b740, .last = 0x2b81d },
    .{ .first = 0x2b820, .last = 0x2cea1 },
    .{ .first = 0x2ceb0, .last = 0x2ebe0 },
    .{ .first = 0x30000, .last = 0x3134a },
};

const ideograph_ranges_311 = [_]Range{
    .{ .first = 0x3400, .last = 0x4dbf },
    .{ .first = 0x4e00, .last = 0x9fff },
    .{ .first = 0x20000, .last = 0x2a6df },
    .{ .first = 0x2a700, .last = 0x2b738 },
    .{ .first = 0x2b740, .last = 0x2b81d },
    .{ .first = 0x2b820, .last = 0x2cea1 },
    .{ .first = 0x2ceb0, .last = 0x2ebe0 },
    .{ .first = 0x30000, .last = 0x3134a },
};

const ideograph_ranges_312 = [_]Range{
    .{ .first = 0x3400, .last = 0x4dbf },
    .{ .first = 0x4e00, .last = 0x9fff },
    .{ .first = 0x20000, .last = 0x2a6df },
    .{ .first = 0x2a700, .last = 0x2b739 },
    .{ .first = 0x2b740, .last = 0x2b81d },
    .{ .first = 0x2b820, .last = 0x2cea1 },
    .{ .first = 0x2ceb0, .last = 0x2ebe0 },
    .{ .first = 0x30000, .last = 0x3134a },
    .{ .first = 0x31350, .last = 0x323af },
};

const ideograph_ranges_313 = [_]Range{
    .{ .first = 0x3400, .last = 0x4dbf },
    .{ .first = 0x4e00, .last = 0x9fff },
    .{ .first = 0x20000, .last = 0x2a6df },
    .{ .first = 0x2a700, .last = 0x2b739 },
    .{ .first = 0x2b740, .last = 0x2b81d },
    .{ .first = 0x2b820, .last = 0x2cea1 },
    .{ .first = 0x2ceb0, .last = 0x2ebe0 },
    .{ .first = 0x2ebf0, .last = 0x2ee5d },
    .{ .first = 0x30000, .last = 0x3134a },
    .{ .first = 0x31350, .last = 0x323af },
};

const ideograph_ranges_315 = [_]Range{
    .{ .first = 0x3400, .last = 0x4dbf },
    .{ .first = 0x4e00, .last = 0x9fff },
    .{ .first = 0x20000, .last = 0x2a6df },
    .{ .first = 0x2a700, .last = 0x2b81d },
    .{ .first = 0x2b820, .last = 0x2cead },
    .{ .first = 0x2ceb0, .last = 0x2ebe0 },
    .{ .first = 0x2ebf0, .last = 0x2ee5d },
    .{ .first = 0x30000, .last = 0x3134a },
    .{ .first = 0x31350, .last = 0x33479 },
};

const leading_jamo = [_][]const u8{
    "G",
    "GG",
    "N",
    "D",
    "DD",
    "R",
    "M",
    "B",
    "BB",
    "S",
    "SS",
    "",
    "J",
    "JJ",
    "C",
    "K",
    "T",
    "P",
    "H",
};

const marker_first: u8 = '!';
const name_length_max: u32 = 128;
const names = @embedFile("names.txt");
const scalar_max: u32 = 0x10ffff;
const search_steps_max: u32 = 64;
const syllable_first: u32 = 0xac00;
const syllable_last: u32 = 0xd7a3;
const syllable_prefix = "HANGUL SYLLABLE ";
const tangut_prefix = "TANGUT IDEOGRAPH-";

const tangut_ranges_313 = [_]Range{
    .{ .first = 0x17000, .last = 0x187f7 },
    .{ .first = 0x18d00, .last = 0x18d08 },
};

const tangut_ranges_315 = [_]Range{
    .{ .first = 0x17000, .last = 0x187ff },
    .{ .first = 0x18d00, .last = 0x18d1e },
};

const trailing_jamo = [_][]const u8{
    "",
    "G",
    "GG",
    "GS",
    "N",
    "NJ",
    "NH",
    "D",
    "L",
    "LG",
    "LM",
    "LB",
    "LS",
    "LT",
    "LP",
    "LH",
    "M",
    "B",
    "BS",
    "S",
    "SS",
    "NG",
    "J",
    "C",
    "K",
    "T",
    "P",
    "H",
};

const vowel_jamo = [_][]const u8{
    "A",
    "AE",
    "YA",
    "YAE",
    "EO",
    "E",
    "YEO",
    "YE",
    "O",
    "WA",
    "WAE",
    "OE",
    "YO",
    "U",
    "WEO",
    "WE",
    "WI",
    "YU",
    "EU",
    "YI",
    "I",
};

comptime {
    assert(leading_jamo.len == 19);
    assert(vowel_jamo.len == 21);
    assert(trailing_jamo.len == 28);
    assert(names.len > 0);
    assert(names[0] == marker_first);
    assert(names[names.len - 1] == '\n');
}

pub fn code_point_of(name: []const u8) ?u21 {
    assert(name.len <= std.math.maxInt(u32));

    return code_point_of_for(name, .py314);
}

pub fn code_point_of_for(name: []const u8, version: PythonVersion) ?u21 {
    assert(name.len <= std.math.maxInt(u32));

    if (name.len == 0) return null;
    if (name.len > name_length_max) return null;

    var buffer: [name_length_max]u8 = undefined;
    const upper = std.ascii.upperString(&buffer, name);
    const strict = version.at_least(.py313);
    const derived = if (strict) upper else name;

    assert(upper.len == name.len);

    if (syllable(derived)) |point| return point;

    if (ideograph(
        &.{ .name = derived, .prefix = ideograph_prefix },
        ideograph_ranges_of(version),
        strict,
    )) |point| {
        return point;
    }

    if (strict) {
        if (ideograph(
            &.{ .name = upper, .prefix = tangut_prefix },
            tangut_ranges_of(version),
            true,
        )) |point| {
            return point;
        }
    }

    if (version.at_least(.py314)) {
        if (ideograph(
            &.{ .name = upper, .prefix = egyptian_prefix },
            &egyptian_ranges,
            true,
        )) |point| return point;
    }

    return listed(upper, version);
}

pub fn invalid(body: []const u8, unicode: bool) ?u32 {
    assert(body.len <= std.math.maxInt(u32));

    return invalid_for(body, unicode, .py314);
}

pub fn invalid_for(body: []const u8, unicode: bool, version: PythonVersion) ?u32 {
    assert(body.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    while (offset < body.len) {
        if (body[offset] != '\\') {
            offset += 1;

            continue;
        }

        const width = escape_width(body, offset, unicode, version) orelse return offset;

        assert(width >= 1);

        offset += width;
    }

    assert(offset >= body.len);

    return null;
}

pub fn literal_invalid(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    return literal_invalid_for(text, .py314);
}

pub fn literal_invalid_for(text: []const u8, version: PythonVersion) bool {
    assert(text.len <= std.math.maxInt(u32));

    return literal_fault_for(text, version) != null;
}

pub fn literal_fault_for(text: []const u8, version: PythonVersion) ?LiteralFault {
    assert(text.len <= std.math.maxInt(u32));

    const quote = std.mem.findAny(u8, text, "\"'") orelse return null;
    const prefix = text[0..quote];
    const raw = std.mem.findAny(u8, prefix, "Rr") != null;
    const bytes = std.mem.findAny(u8, prefix, "Bb") != null;
    const rest = text[quote..];
    const triple = std.mem.startsWith(u8, rest, "\"\"\"") or std.mem.startsWith(u8, rest, "'''");
    const width: usize = if (triple) 3 else 1;
    if (text.len < quote + 2 * width) return null;

    const body = text[quote + width .. text.len - width];

    if (bytes) {
        for (body) |byte| {
            if (byte >= 0x80) return .non_ascii_bytes;
        }
    }

    if (raw) return null;
    if (invalid_for(body, !bytes, version) != null) return .escape;
    return null;
}

fn named(name: []const u8, version: PythonVersion) bool {
    assert(name.len <= std.math.maxInt(u32));

    return code_point_of_for(name, version) != null;
}

fn ideograph_ranges_of(version: PythonVersion) []const Range {
    const result: []const Range = switch (version) {
        .py38 => &ideograph_ranges_38,
        .py39, .py310 => &ideograph_ranges_39,
        .py311 => &ideograph_ranges_311,
        .py312 => &ideograph_ranges_312,
        .py313, .py314 => &ideograph_ranges_313,
        .py315 => &ideograph_ranges_315,
    };

    assert(result.len > 0);
    assert(result[0].first == 0x3400);

    return result;
}

fn tangut_ranges_of(version: PythonVersion) []const Range {
    assert(version.at_least(.py313));

    const result: []const Range = switch (version) {
        .py38, .py39, .py310, .py311, .py312 => unreachable,
        .py313, .py314 => &tangut_ranges_313,
        .py315 => &tangut_ranges_315,
    };

    assert(result.len > 0);

    return result;
}

fn escape_width(body: []const u8, offset: u32, unicode: bool, version: PythonVersion) ?u32 {
    assert(offset < body.len);
    assert(body[offset] == '\\');

    if (offset + 1 >= body.len) return 1;

    assert(offset + 1 < body.len);

    return switch (body[offset + 1]) {
        'x' => hexadecimal_width(body, .{ .digits = 2, .offset = offset }),
        'u' => if (unicode) hexadecimal_width(body, .{ .digits = 4, .offset = offset }) else 2,
        'U' => if (unicode) hexadecimal_width(body, .{ .digits = 8, .offset = offset }) else 2,
        'N' => if (unicode) named_width(body, offset, version) else 2,
        else => 2,
    };
}

fn hexadecimal_width(body: []const u8, escape: HexEscape) ?u32 {
    assert(escape.offset + 1 < body.len);
    assert(escape.digits == 2 or escape.digits == 4 or escape.digits == 8);

    const start = escape.offset + 2;
    if (body.len - start < escape.digits) return null;

    var value: u32 = 0;

    for (body[start..][0..escape.digits]) |byte| {
        const digit = std.fmt.charToDigit(byte, 16) catch |err| switch (err) {
            error.InvalidCharacter => return null,
        };

        value = value * 16 + digit;
    }

    if (value > scalar_max) return null;
    assert(2 + escape.digits < std.math.maxInt(u32));

    return 2 + escape.digits;
}

fn named_width(body: []const u8, offset: u32, version: PythonVersion) ?u32 {
    assert(offset + 1 < body.len);
    assert(body[offset + 1] == 'N');

    const open = offset + 2;
    if (open >= body.len) return null;
    if (body[open] != '{') return null;

    const close = std.mem.findScalarPos(u8, body, open + 1, '}') orelse return null;
    if (!named(body[open + 1 .. close], version)) return null;

    assert(close > open + 1);

    return @intCast(close + 1 - offset);
}

fn syllable(name: []const u8) ?u21 {
    assert(name.len <= name_length_max);

    if (!std.mem.startsWith(u8, name, syllable_prefix)) return null;

    const rest = name[syllable_prefix.len..];
    const leading = jamo_longest(rest, &leading_jamo) orelse return null;
    const after = rest[leading.length..];
    const vowel = jamo_longest(after, &vowel_jamo) orelse return null;
    const trailing = jamo_longest(after[vowel.length..], &trailing_jamo) orelse return null;
    if (leading.length + vowel.length + trailing.length != rest.len) return null;

    const opening = leading.index * vowel_jamo.len + vowel.index;
    const point = syllable_first + opening * trailing_jamo.len + trailing.index;

    assert(point >= syllable_first);
    assert(point <= syllable_last);

    return @intCast(point);
}

fn jamo_longest(text: []const u8, table: []const []const u8) ?Jamo {
    assert(table.len > 0);
    assert(table.len <= trailing_jamo.len);
    assert(text.len <= std.math.maxInt(u32));

    var found: ?Jamo = null;

    for (table, 0..) |entry, index| {
        if (!std.mem.startsWith(u8, text, entry)) continue;

        const longer = found == null or entry.len > found.?.length;

        if (longer) found = .{ .index = @intCast(index), .length = @intCast(entry.len) };
    }

    if (found) |jamo| assert(jamo.length <= text.len);

    return found;
}

fn ideograph(input: *const PrefixedName, ranges: []const Range, strict: bool) ?u21 {
    assert(input.prefix.len > 0);
    assert(ranges.len > 0);

    if (!std.mem.startsWith(u8, input.name, input.prefix)) return null;

    const digits = input.name[input.prefix.len..];
    if (digits.len < 4) return null;
    if (digits.len > 5) return null;

    var value: u32 = 0;

    for (digits) |byte| {
        if (!strict) {
            if (std.ascii.isLower(byte)) return null;
        }

        const digit = std.fmt.charToDigit(byte, 16) catch |err| switch (err) {
            error.InvalidCharacter => return null,
        };

        value = value * 16 + digit;
    }

    assert(value < @as(u32, 1) << @intCast(4 * digits.len));

    if (strict) {
        const canonical: usize = if (value < 0x10000) 4 else 5;
        if (digits.len != canonical) return null;
    }

    for (ranges) |range| {
        if (range.first <= value) {
            if (value <= range.last) return @intCast(value);
        }
    }

    return null;
}

fn listed(name: []const u8, version: PythonVersion) ?u21 {
    assert(name.len > 0);
    assert(name.len <= name_length_max);

    var low: u32 = 0;
    var high: u32 = @intCast(names.len);

    for (0..search_steps_max) |_| {
        const middle: u32 = @intCast(block_start(low + (high - low) / 2));
        if (middle == low) return listed_from(name, low, version);

        assert(middle > low);
        assert(middle < high);

        switch (std.mem.order(u8, name, entry_at(middle).suffix)) {
            .lt => high = middle,
            .eq, .gt => low = middle,
        }
    }

    unreachable;
}

fn listed_from(name: []const u8, start: u32, version: PythonVersion) ?u21 {
    assert(name.len > 0);
    assert(start < names.len);
    assert(names[start] == marker_first);

    var buffer: [name_length_max]u8 = undefined;
    var offset = start;

    while (offset < names.len) {
        const entry = entry_at(offset);

        switch (std.mem.order(u8, name, entry_name(&entry, &buffer))) {
            .eq => return if (version.at_least(entry.since)) entry.point else null,
            .gt => offset = entry.end,
            .lt => return null,
        }
    }

    assert(offset == names.len);

    return null;
}

fn block_start(offset: usize) usize {
    assert(offset < names.len);

    const start = std.mem.findScalarLast(u8, names[0 .. offset + 1], marker_first).?;

    if (start > 0) assert(names[start - 1] == '\n');

    return start;
}

fn entry_at(offset: usize) Entry {
    assert(offset < names.len);
    assert(names[offset] >= marker_first);

    const divider = std.mem.findScalarPos(u8, names, offset + 1, ';').?;
    const end = std.mem.findScalarPos(u8, names, divider, '\n').?;
    const tail = names[divider + 1 .. end];
    const tag = std.mem.findScalar(u8, tail, ';');
    const hex = if (tag) |at| tail[0..at] else tail;
    const since: PythonVersion = if (tag) |at| version_of(tail[at + 1 ..]) else .py38;
    const point = std.fmt.parseInt(u21, hex, 16) catch unreachable;

    assert(point <= scalar_max);

    return .{
        .end = @intCast(end + 1),
        .point = point,
        .shared = names[offset] - marker_first,
        .since = since,
        .suffix = names[offset + 1 .. divider],
    };
}

fn version_of(tag: []const u8) PythonVersion {
    assert(tag.len >= 1);
    assert(tag.len <= 2);

    const minor = std.fmt.parseInt(u8, tag, 10) catch unreachable;

    return switch (minor) {
        9 => .py39,
        11 => .py311,
        12 => .py312,
        13 => .py313,
        14 => .py314,
        15 => .py315,
        else => unreachable,
    };
}

fn entry_name(entry: *const Entry, buffer: *[name_length_max]u8) []const u8 {
    assert(entry.suffix.len > 0);
    assert(entry.shared < name_length_max);

    const length = entry.shared + entry.suffix.len;

    assert(length <= name_length_max);

    @memcpy(buffer[entry.shared..length], entry.suffix);

    return buffer[0..length];
}

fn digest_add(digest: *Sha256, name: []const u8, version: PythonVersion) !void {
    assert(name.len > 0);
    assert(name.len <= name_length_max);

    var line: [name_length_max + 8]u8 = undefined;
    const point = code_point_of_for(name, version) orelse return error.TestUnexpectedResult;

    digest.update(try std.mem.print(&line, "{s};{x}\n", .{ name, point }));
}

test "an escape that decodes is valid and one that does not is reported where it starts" {
    try std.testing.expectEqual(null, invalid("a\\x41\\u00e9\\U0001F600\\N{EM DASH}", true));
    try std.testing.expectEqual(null, invalid("\\n\\777\\q\\{", true));
    try std.testing.expectEqual(@as(?u32, 1), invalid("a\\x4", true));
    try std.testing.expectEqual(@as(?u32, 0), invalid("\\x4g", true));
    try std.testing.expectEqual(@as(?u32, 0), invalid("\\u12", true));
    try std.testing.expectEqual(@as(?u32, 0), invalid("\\U00110000", true));
    try std.testing.expectEqual(@as(?u32, 0), invalid("\\N", true));
    try std.testing.expectEqual(@as(?u32, 0), invalid("\\N{}", true));
    try std.testing.expectEqual(@as(?u32, 0), invalid("\\N{EM DASH", true));
    try std.testing.expectEqual(@as(?u32, 2), invalid("ab\\N{NO SUCH NAME}", true));
}

test "a bytes literal decodes only its hexadecimal escapes" {
    try std.testing.expectEqual(null, invalid("\\u12\\U1\\N{NO SUCH NAME}", false));
    try std.testing.expectEqual(@as(?u32, 0), invalid("\\x4", false));
    try std.testing.expectEqual(null, invalid("\\xff", false));
}

test "a character name is found in every family the decoder knows" {
    try std.testing.expect(named("LATIN SMALL LETTER A", .py314));
    try std.testing.expect(named("latin small letter a", .py314));
    try std.testing.expect(named("ABACUS", .py314));
    try std.testing.expect(named("BEL", .py314));
    try std.testing.expect(named("cjk unified ideograph-4e00", .py314));
    try std.testing.expect(named("CJK UNIFIED IDEOGRAPH-2EE5D", .py314));
    try std.testing.expect(named("TANGUT IDEOGRAPH-18D08", .py314));
    try std.testing.expect(named("HANGUL SYLLABLE GA", .py314));
    try std.testing.expect(named("HANGUL SYLLABLE A", .py314));
    try std.testing.expect(named("HANGUL SYLLABLE GGAG", .py314));
    try std.testing.expect(!named("LATIN  SMALL LETTER A", .py314));
    try std.testing.expect(!named("CJK UNIFIED IDEOGRAPH-04E00", .py314));
    try std.testing.expect(!named("CJK UNIFIED IDEOGRAPH-A000", .py314));
    try std.testing.expect(!named("TANGUT IDEOGRAPH-18D09", .py314));
    try std.testing.expect(!named("HANGUL SYLLABLE X", .py314));
    try std.testing.expect(!named("HANGUL SYLLABLE ", .py314));
    try std.testing.expect(!named("LATIN CAPITAL LETTER A WITH MACRON AND GRAVE", .py314));
    try std.testing.expect(!named("ZZZZ", .py314));
    try std.testing.expect(!named("AAAA", .py314));
}

const Oracle = struct {
    count: u32,
    digest: []const u8,
    version: PythonVersion,
};

const ideograph_oracles = [_]Oracle{
    .{
        .count = 87_890,
        .digest = "213820d416dd66e11d59023d68eec967941daf48d0473bdc691f63d4fd32c128",
        .version = .py38,
    },
    .{
        .count = 92_844,
        .digest = "24f9dc88e57f765246605de8c7d15ae93b27cb2feeb825d73c16736aa0e6b94f",
        .version = .py39,
    },
    .{
        .count = 92_844,
        .digest = "24f9dc88e57f765246605de8c7d15ae93b27cb2feeb825d73c16736aa0e6b94f",
        .version = .py310,
    },
    .{
        .count = 92_853,
        .digest = "af59f3bcedc0a1cca6e98ce548e758a5021d9a25b40a72ecb72d2dbbefab8bf4",
        .version = .py311,
    },
    .{
        .count = 97_046,
        .digest = "a1dbec9d5b0d423849e37b02779a17d0a0ccb194173ca5f4fce0845f643c9fa6",
        .version = .py312,
    },
    .{
        .count = 103_813,
        .digest = "4d3fbcd29bf496de88379187d52bf03631a8f561e04afec924fdb4b47fc7c39f",
        .version = .py313,
    },
    .{
        .count = 107_808,
        .digest = "1c465291a0e5594e8e3c37ae39d63145dabb60db6e6bcb31bab1182788c9042a",
        .version = .py314,
    },
    .{
        .count = 112_154,
        .digest = "b9e16023a7072b953fa0fd3d0d9b5d3231d0a8fb1d690e673e99740571135db2",
        .version = .py315,
    },
};

const listed_oracles = [_]Oracle{
    .{
        .count = 33_214,
        .digest = "2f8d3e4443c7a8e04568ea982b9f8a61a7bad67facce2592434a7e1b7387dd57",
        .version = .py38,
    },
    .{
        .count = 34_166,
        .digest = "6683707831f3ab9790959ab317a88d34a04fc13a9cf6803822d5215e03512dbb",
        .version = .py39,
    },
    .{
        .count = 34_166,
        .digest = "6683707831f3ab9790959ab317a88d34a04fc13a9cf6803822d5215e03512dbb",
        .version = .py310,
    },
    .{
        .count = 34_997,
        .digest = "08cb4d003a543eac62b41725d2bc65bb97b99e8e1808c37456cd22dd8f9bdc20",
        .version = .py311,
    },
    .{
        .count = 35_296,
        .digest = "f9fd108e2f12b4e4970f5f5a44753f5a42b0067db29972804356f6f45d628673",
        .version = .py312,
    },
    .{
        .count = 35_301,
        .digest = "503ef24dc36022a4fb393a5afbee123b215449ba52fa3662be1fe0ec28f50199",
        .version = .py313,
    },
    .{
        .count = 36_495,
        .digest = "26fb65feed3044cac92ec54092f04a2324bc58c59211aacf2a988d34f8393a58",
        .version = .py314,
    },
    .{
        .count = 36_956,
        .digest = "fbd74007ae881113224c8bf1668c2dfb9b7d0bcc73215d947064e6db74b6e76d",
        .version = .py315,
    },
};

fn ranges_digest_add(
    digest: *Sha256,
    prefix: []const u8,
    ranges: []const Range,
    version: PythonVersion,
) !u32 {
    assert(prefix.len > 0);
    assert(ranges.len > 0);

    var buffer: [name_length_max]u8 = undefined;
    var count: u32 = 0;

    for (ranges) |range| {
        for (range.first..range.last + 1) |value| {
            const name = try std.mem.print(&buffer, "{s}{X:0>4}", .{ prefix, value });

            try digest_add(digest, name, version);

            count += 1;
        }
    }

    assert(count > 0);

    return count;
}

test "every listed name is found, in order, at the code point CPython decodes" {
    const sha_options: Sha256.Options = .{};
    var buffer: [name_length_max]u8 = undefined;
    var counts: [listed_oracles.len]u32 = @splat(0);
    var digests: [listed_oracles.len]Sha256 = @splat(.init(sha_options));
    var earlier: [name_length_max]u8 = undefined;
    var earlier_length: usize = 0;
    var offset: usize = 0;

    while (offset < names.len) {
        const entry = entry_at(offset);
        const name = entry_name(&entry, &buffer);
        const order = std.mem.order(u8, earlier[0..earlier_length], name);

        try std.testing.expectEqual(std.math.Order.lt, order);

        for (listed_oracles, 0..) |oracle, index| {
            if (oracle.version.at_least(entry.since)) {
                try digest_add(&digests[index], name, oracle.version);

                counts[index] += 1;
            } else {
                try std.testing.expectEqual(null, code_point_of_for(name, oracle.version));
            }
        }

        @memcpy(earlier[0..name.len], name);

        earlier_length = name.len;
        offset = entry.end;
    }

    for (listed_oracles, 0..) |oracle, index| {
        try std.testing.expectEqual(oracle.count, counts[index]);

        try std.testing.expectEqualStrings(
            oracle.digest,
            &std.fmt.bytesToHex(digests[index].finalResult(), .lower),
        );
    }
}

test "every hangul syllable is found at the code point CPython decodes" {
    const sha_options: Sha256.Options = .{};
    var buffer: [name_length_max]u8 = undefined;
    var digest: Sha256 = .init(sha_options);

    for (leading_jamo) |leading| {
        for (vowel_jamo) |vowel| {
            for (trailing_jamo) |trailing| {
                const parts = .{ syllable_prefix, leading, vowel, trailing };

                try digest_add(&digest, try std.mem.print(&buffer, "{s}{s}{s}{s}", parts), .py314);
            }
        }
    }

    try std.testing.expectEqualStrings(
        "23fba9cbe41e56f2e2dce62b6e0eb80bb95bbc6d5fc5b143c425b2feffafbcf0",
        &std.fmt.bytesToHex(digest.finalResult(), .lower),
    );
}

test "every ideograph named by its code point is the set CPython decodes" {
    const sha_options: Sha256.Options = .{};

    for (ideograph_oracles) |oracle| {
        var count: u32 = 0;
        var digest: Sha256 = .init(sha_options);

        count += try ranges_digest_add(
            &digest,
            ideograph_prefix,
            ideograph_ranges_of(oracle.version),
            oracle.version,
        );

        if (oracle.version.at_least(.py314)) {
            count += try ranges_digest_add(
                &digest,
                egyptian_prefix,
                &egyptian_ranges,
                oracle.version,
            );
        }

        if (oracle.version.at_least(.py313)) {
            count += try ranges_digest_add(
                &digest,
                tangut_prefix,
                tangut_ranges_of(oracle.version),
                oracle.version,
            );
        }

        try std.testing.expectEqual(oracle.count, count);

        try std.testing.expectEqualStrings(
            oracle.digest,
            &std.fmt.bytesToHex(digest.finalResult(), .lower),
        );
    }
}

test "a character name Unicode 16 assigns is found" {
    try std.testing.expect(named("TODHRI LETTER A", .py314));
    try std.testing.expect(named("LATIN CAPITAL LETTER LAMBDA", .py314));
    try std.testing.expect(named("ARABIC PEPET", .py314));
    try std.testing.expect(named("EGYPTIAN HIEROGLYPH-13460", .py314));
    try std.testing.expect(named("egyptian hieroglyph-13460", .py314));
    try std.testing.expect(named("EGYPTIAN HIEROGLYPH-143FA", .py314));
    try std.testing.expect(!named("EGYPTIAN HIEROGLYPH-143FB", .py314));
    try std.testing.expect(!named("EGYPTIAN HIEROGLYPH-1345F", .py314));
    try std.testing.expect(!named("EGYPTIAN HIEROGLYPH-013460", .py314));
}

test "a character name resolves according to the targeted Python version" {
    const expect = std.testing.expectEqual;

    try expect(@as(?u21, 0x4e00), code_point_of_for("CJK UNIFIED IDEOGRAPH-04E00", .py38));
    try expect(@as(?u21, 0x4e00), code_point_of_for("CJK UNIFIED IDEOGRAPH-04E00", .py312));
    try expect(null, code_point_of_for("CJK UNIFIED IDEOGRAPH-04E00", .py313));
    try expect(null, code_point_of_for("CJK UNIFIED IDEOGRAPH-004E00", .py312));
    try expect(null, code_point_of_for("CJK UNIFIED IDEOGRAPH-020000", .py312));

    try expect(null, code_point_of_for("cjk unified ideograph-4e00", .py312));
    try expect(null, code_point_of_for("CJK UNIFIED IDEOGRAPH-4e00", .py312));
    try expect(null, code_point_of_for("hangul syllable ga", .py312));
    try expect(null, code_point_of_for("HANGUL SYLLABLE ga", .py312));
    try expect(@as(?u21, 0x4e00), code_point_of_for("cjk unified ideograph-4e00", .py313));
    try expect(@as(?u21, 0xac00), code_point_of_for("hangul syllable ga", .py313));

    try expect(@as(?u21, 0x61), code_point_of_for("latin small letter a", .py38));
    try expect(@as(?u21, 0x07), code_point_of_for("bel", .py38));

    try expect(@as(?u21, 0x2ebe1), code_point_of_for("CJK UNIFIED IDEOGRAPH-2EBE1", .py38));
    try expect(null, code_point_of_for("CJK UNIFIED IDEOGRAPH-2EBE1", .py39));

    try expect(null, code_point_of_for("TANGUT IDEOGRAPH-17000", .py312));
    try expect(@as(?u21, 0x17000), code_point_of_for("TANGUT IDEOGRAPH-17000", .py313));
    try expect(null, code_point_of_for("TANGUT IDEOGRAPH-18D09", .py314));
    try expect(@as(?u21, 0x18d09), code_point_of_for("TANGUT IDEOGRAPH-18D09", .py315));
    try expect(@as(?u21, 0x18d1e), code_point_of_for("TANGUT IDEOGRAPH-18D1E", .py315));
    try expect(null, code_point_of_for("TANGUT IDEOGRAPH-18D1F", .py315));

    try expect(null, code_point_of_for("EGYPTIAN HIEROGLYPH-13460", .py313));
    try expect(@as(?u21, 0x13460), code_point_of_for("EGYPTIAN HIEROGLYPH-13460", .py314));

    try expect(null, code_point_of_for("BAMUM LETTER PHASE-B PUNGGAAM", .py314));
    try expect(@as(?u21, 0x16881), code_point_of_for("BAMUM LETTER PHASE-B PUNGGAAM", .py315));
    try expect(null, code_point_of_for("CJK UNIFIED IDEOGRAPH-33479", .py314));
    try expect(@as(?u21, 0x33479), code_point_of_for("CJK UNIFIED IDEOGRAPH-33479", .py315));

    try std.testing.expect(!literal_invalid_for("'\\N{CJK UNIFIED IDEOGRAPH-04E00}'", .py312));
    try std.testing.expect(literal_invalid_for("'\\N{CJK UNIFIED IDEOGRAPH-04E00}'", .py313));
    try std.testing.expect(literal_invalid_for("'\\N{TANGUT IDEOGRAPH-17000}'", .py312));
    try std.testing.expect(!literal_invalid_for("'\\N{TANGUT IDEOGRAPH-17000}'", .py313));
}

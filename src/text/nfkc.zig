const std = @import("std");
const assert = std.debug.assert;
const tables = @import("nfkc/tables.zig");
const unicode = @import("unicode.zig");
const Combining = tables.Combining;
const Composition = tables.Composition;
const Decomposition = tables.Decomposition;
const Pair = tables.Pair;
const combining_classes = tables.combining_classes;
const combining_classes_17 = tables.combining_classes_17;
const compositions = tables.compositions;
const decompositions = tables.decompositions;
const scalar_max = tables.scalar_max;

const Cursor = struct {
    offset: u32 = 0,
    step: u32 = 0,

    fn next(cursor: *Cursor, text: *const Text) ?u21 {
        assert(cursor.offset <= text.bytes.len);

        if (cursor.offset == text.bytes.len) return null;

        const decoded: unicode.Scalar = unicode.decode(text.bytes, cursor.offset) orelse .{
            .value = undecoded_first + @as(u21, text.bytes[cursor.offset]),
            .width = 1,
        };

        const piece = piece_of(decoded.value, cursor.step, text.edition);
        const scalar = piece.scalar;

        assert(scalar <= scalar_max);

        if (piece.last) {
            cursor.offset += decoded.width;
            cursor.step = 0;
        } else {
            cursor.step += piece.width;
        }

        return scalar;
    }
};

pub const Edition = enum {
    unicode_16,
    unicode_17,
};

const Mark = struct {
    class: u32,
    scalar: u21,
};

const Marks = struct {
    class: u32 = 0,
    class_next: u32 = class_none,
    count: u32 = 0,
    cursor: Cursor = .{},
    end: Cursor = .{},
    index: u32 = 0,
    start: Cursor = .{},

    fn init(text: *const Text, start: Cursor) Marks {
        assert(start.offset < text.bytes.len);

        var class_first: u32 = class_none;
        var count: u32 = 0;
        var cursor = start;
        var end = start;

        for (0..scalar_limit_of(text.bytes)) |_| {
            const scalar = cursor.next(text) orelse break;
            const class = combining_class(scalar, text.edition);
            if (class == 0) break;

            class_first = @min(class_first, class);
            count += 1;
            end = cursor;
        }

        assert(count > 0);
        assert(class_first < class_none);

        return .{
            .class_next = class_first,
            .count = count,
            .cursor = end,
            .end = end,
            .index = count,
            .start = start,
        };
    }

    fn next(marks: *Marks, text: *const Text) ?Mark {
        assert(marks.index <= marks.count);
        assert(marks.class <= class_none);

        for (0..2 * @as(usize, marks.count) + 1) |_| {
            if (marks.index == marks.count) {
                if (marks.class_next == class_none) return null;

                marks.class = marks.class_next;
                marks.class_next = class_none;
                marks.cursor = marks.start;
                marks.index = 0;
            }

            const scalar = marks.cursor.next(text).?;
            const class = combining_class(scalar, text.edition);

            assert(class > 0);

            marks.index += 1;

            if (class == marks.class) return .{ .class = class, .scalar = scalar };
            if (class > marks.class) marks.class_next = @min(marks.class_next, class);
        }

        unreachable;
    }
};

const Piece = struct {
    last: bool,
    scalar: u21,
    width: u32,
};

pub const Stream = struct {
    composed: [composed_max]u32,
    composed_count: u32,
    composed_read: u32,
    cursor: Cursor,
    mark_index: u32,
    marks: Marks,
    text: Text,

    pub fn init(bytes: []const u8, edition: Edition) Stream {
        assert(bytes.len <= std.math.maxInt(u32));

        return .{
            .composed = @splat(0),
            .composed_count = 0,
            .composed_read = 0,
            .cursor = .{},
            .mark_index = 0,
            .marks = .{},
            .text = .{ .bytes = bytes, .edition = edition },
        };
    }

    pub fn next(stream: *Stream) ?u21 {
        assert(stream.composed_read <= stream.composed_count);
        assert(stream.cursor.offset <= stream.text.bytes.len);

        if (stream.mark_next()) |mark| return mark;

        var cursor = stream.cursor;
        const first = cursor.next(&stream.text) orelse return null;

        if (combining_class(first, stream.text.edition) != 0) {
            stream.marks_open(&.init(&stream.text, stream.cursor));

            return stream.mark_next().?;
        }

        stream.cursor = cursor;

        return stream.starter_composed(first);
    }

    fn mark_next(stream: *Stream) ?u21 {
        assert(stream.composed_count <= composed_max);
        assert(stream.mark_index <= stream.marks.count);

        for (0..composed_max + 1) |_| {
            const mark = stream.marks.next(&stream.text) orelse return null;
            const index = stream.mark_index;

            stream.mark_index += 1;

            if (stream.composed_read == stream.composed_count) return mark.scalar;
            if (stream.composed[stream.composed_read] != index) return mark.scalar;

            stream.composed_read += 1;
        }

        unreachable;
    }

    fn marks_composed(stream: *Stream, first: u21) u21 {
        assert(combining_class(first, stream.text.edition) == 0);

        const opened: Marks = .init(&stream.text, stream.cursor);
        var blocked: u32 = 0;
        var ordered = opened;
        var starter = first;

        stream.marks_open(&opened);

        for (0..opened.count) |index| {
            const mark = ordered.next(&stream.text).?;
            if (mark.class == blocked) continue;

            starter = composite_of(.{ .first = starter, .second = mark.scalar }) orelse {
                blocked = mark.class;

                continue;
            };

            assert(stream.composed_count < composed_max);

            stream.composed[stream.composed_count] = @intCast(index);
            stream.composed_count += 1;
        }

        return starter;
    }

    fn marks_open(stream: *Stream, opened: *const Marks) void {
        assert(opened.count > 0);
        assert(opened.end.offset <= stream.text.bytes.len);

        stream.composed_count = 0;
        stream.composed_read = 0;
        stream.cursor = opened.end;
        stream.mark_index = 0;
        stream.marks = opened.*;
    }

    fn starter_composed(stream: *Stream, first: u21) u21 {
        assert(combining_class(first, stream.text.edition) == 0);

        var starter = first;

        for (0..composed_max + 1) |_| {
            var cursor = stream.cursor;
            const held = cursor.next(&stream.text) orelse return starter;
            if (held < combining_first) return starter;

            if (combining_class(held, stream.text.edition) == 0) {
                const pair: Pair = .{ .first = starter, .second = held };

                starter = composite_of(pair) orelse return starter;
                stream.cursor = cursor;

                continue;
            }

            starter = stream.marks_composed(starter);

            if (stream.composed_count < stream.marks.count) return starter;

            stream.marks = .{};
            stream.mark_index = 0;
        }

        unreachable;
    }
};

const Text = struct {
    bytes: []const u8,
    edition: Edition,
};

const Vector = struct {
    expected: []const u8,
    text: []const u8,
};

const class_none: u32 = std.math.maxInt(u8) + 1;
const combining_first: u21 = 0x0300;
const composed_max: u32 = 4;
const decomposition_scalars_max: u32 = 32;
const hangul_count: u21 = leading_count * syllable_vowels_count;
const hangul_first: u21 = 0xac00;
const leading_count: u21 = 19;
const leading_first: u21 = 0x1100;
const modifier_capital_s: u21 = 0xa7f1;
const syllable_vowels_count: u21 = vowel_count * trailing_count;
const trailing_count: u21 = 28;
const trailing_first: u21 = 0x11a7;
const undecoded_first: u21 = 0xdc00;
const vowel_count: u21 = 21;
const vowel_first: u21 = 0x1161;

comptime {
    @setEvalBranchQuota(200_000);

    assert(hangul_count == 11_172);
    assert(combining_classes[0].first == combining_first);
    assert(combining_ranges_valid(&combining_classes));
    assert(combining_ranges_valid(&combining_classes_17));
    assert(compositions_sorted(&compositions));
    assert(decompositions_sorted(&decompositions));
}

pub fn encode(scalar: u21, buffer: *[unicode.width_max]u8) []const u8 {
    assert(scalar <= scalar_max);

    if (scalar >= undecoded_first + 0x80) {
        if (scalar <= undecoded_first + 0xff) {
            buffer[0] = @intCast(scalar - undecoded_first);

            return buffer[0..1];
        }
    }

    const width = std.unicode.utf8Encode(scalar, buffer) catch unreachable;

    assert(width > 0);
    assert(width <= buffer.len);

    return buffer[0..width];
}

pub fn scalar_limit_of(bytes: []const u8) u64 {
    assert(bytes.len <= std.math.maxInt(u32));

    return @as(u64, bytes.len) * decomposition_scalars_max + 1;
}

fn class_in(ranges: []const Combining, scalar: u21) u8 {
    assert(ranges.len > 0);
    assert(scalar <= scalar_max);

    const index = std.sort.partitionPoint(Combining, ranges, scalar, Combining.ends_before);

    assert(index <= ranges.len);

    if (index == ranges.len) return 0;
    if (ranges[index].first > scalar) return 0;
    return ranges[index].class;
}

fn combining_class(scalar: u21, edition: Edition) u8 {
    assert(scalar <= scalar_max);

    if (scalar < combining_first) return 0;

    const class = class_in(&combining_classes, scalar);

    if (class != 0) return class;
    if (edition == .unicode_16) return 0;

    assert(edition == .unicode_17);

    return class_in(&combining_classes_17, scalar);
}

fn composite_of(pair: Pair) ?u21 {
    assert(pair.first <= scalar_max);
    assert(pair.second <= scalar_max);

    if (is_leading(pair.first)) {
        if (!is_vowel(pair.second)) return null;

        const leading = pair.first - leading_first;
        const vowel = pair.second - vowel_first;
        const syllable = hangul_first + (leading * vowel_count + vowel) * trailing_count;

        assert(is_hangul(syllable));
        assert((syllable - hangul_first) % trailing_count == 0);

        return syllable;
    }

    if (is_hangul(pair.first)) {
        if ((pair.first - hangul_first) % trailing_count != 0) return null;
        if (!is_trailing(pair.second)) return null;

        const syllable = pair.first + (pair.second - trailing_first);

        assert(is_hangul(syllable));
        assert((syllable - hangul_first) % trailing_count == pair.second - trailing_first);

        return syllable;
    }

    const index = std.sort.binarySearch(Composition, &compositions, pair, Composition.order);

    return if (index) |found| compositions[found].composite else null;
}

fn hangul_piece_of(scalar: u21, step: u32) Piece {
    assert(is_hangul(scalar));
    assert(step < 3);

    const index = scalar - hangul_first;
    const trailing = index % trailing_count;
    const vowel = @divFloor(index % syllable_vowels_count, trailing_count);

    return switch (step) {
        0 => .{
            .last = false,
            .scalar = leading_first + @divFloor(index, syllable_vowels_count),
            .width = 1,
        },
        1 => .{ .last = trailing == 0, .scalar = vowel_first + vowel, .width = 1 },
        2 => .{ .last = true, .scalar = trailing_first + trailing, .width = 1 },
        else => unreachable,
    };
}

fn piece_of(scalar: u21, step: u32, edition: Edition) Piece {
    assert(scalar <= scalar_max);
    assert(step < decomposition_scalars_max * unicode.width_max);

    if (is_hangul(scalar)) return hangul_piece_of(scalar, step);

    const mapped = mapping_of(scalar, edition) orelse {
        assert(step == 0);

        return .{ .last = true, .scalar = scalar, .width = 1 };
    };

    assert(step < mapped.len);

    const part = unicode.decode(mapped, step).?;

    return .{
        .last = step + part.width == mapped.len,
        .scalar = part.value,
        .width = part.width,
    };
}

fn mapping_of(scalar: u21, edition: Edition) ?[]const u8 {
    assert(scalar <= scalar_max);

    if (scalar < 0x80) return null;

    if (scalar == modifier_capital_s) {
        if (edition == .unicode_17) return "S";
    }

    const table = &decompositions;
    const index = std.sort.binarySearch(Decomposition, table, scalar, decomposition_order);

    return if (index) |found| table[found].mapped else null;
}

fn is_hangul(scalar: u21) bool {
    return scalar >= hangul_first and scalar < hangul_first + hangul_count;
}

fn is_leading(scalar: u21) bool {
    return scalar >= leading_first and scalar < leading_first + leading_count;
}

fn is_trailing(scalar: u21) bool {
    return scalar > trailing_first and scalar < trailing_first + trailing_count;
}

fn is_vowel(scalar: u21) bool {
    return scalar >= vowel_first and scalar < vowel_first + vowel_count;
}

fn combining_ranges_valid(ranges: []const Combining) bool {
    assert(ranges.len > 0);

    var floor: u21 = combining_first;

    for (ranges) |range| {
        if (range.first < floor) return false;
        if (range.last < range.first) return false;
        if (range.last > scalar_max) return false;
        if (range.class == 0) return false;

        floor = range.last + 1;
    }

    return true;
}

fn compositions_sorted(table: []const Composition) bool {
    assert(table.len > 0);

    for (table[1..], 0..) |held, index| {
        const pair: Pair = .{ .first = held.first, .second = held.second };

        if (Composition.order(pair, table[index]) != .gt) return false;
    }

    return true;
}

fn decomposition_order(scalar: u21, decomposition: Decomposition) std.math.Order {
    assert(scalar <= scalar_max);
    assert(decomposition.mapped.len > 0);

    return std.math.order(scalar, decomposition.scalar);
}

fn decompositions_sorted(table: []const Decomposition) bool {
    assert(table.len > 0);

    for (table) |held| {
        if (held.mapped.len == 0) return false;
    }

    for (table[1..], 0..) |held, index| {
        if (table[index].scalar >= held.scalar) return false;
    }

    return true;
}

fn normal_test(bytes: []const u8, buffer: []u8, edition: Edition) []const u8 {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(buffer.len > 0);

    var length: usize = 0;
    var stream: Stream = .init(bytes, edition);
    var scalar_buffer: [unicode.width_max]u8 = undefined;

    for (0..scalar_limit_of(bytes)) |_| {
        const scalar = stream.next() orelse return buffer[0..length];
        const encoded = encode(scalar, &scalar_buffer);

        @memcpy(buffer[length..][0..encoded.len], encoded);
        length += encoded.len;
    }

    unreachable;
}

test Stream {
    const vectors = [_]Vector{
        .{ .expected = "fi", .text = "\u{fb01}" },
        .{ .expected = "x", .text = "\u{ff58}" },
        .{ .expected = "K", .text = "\u{212a}" },
        .{ .expected = "\u{e9}", .text = "e\u{301}" },
        .{ .expected = "\u{e9}", .text = "\u{e9}" },
        .{ .expected = "\u{c5}", .text = "\u{212b}" },
        .{ .expected = "\u{105}\u{301}", .text = "a\u{328}\u{301}" },
        .{ .expected = "\u{105}\u{301}", .text = "a\u{301}\u{328}" },
        .{ .expected = "\u{ac01}", .text = "\u{1100}\u{1161}\u{11a8}" },
        .{ .expected = "\u{ac01}", .text = "\u{ac00}\u{11a8}" },
        .{ .expected = "\u{ac01}", .text = "\u{ac01}" },
        .{ .expected = "\u{308}\u{301}", .text = "\u{344}" },
        .{ .expected = "\u{915}\u{93c}", .text = "\u{958}" },
        .{ .expected = "D\u{17e}", .text = "\u{1c5}" },
        .{ .expected = "ix", .text = "\u{2178}" },
        .{ .expected = "\u{30ac}", .text = "\u{ff76}\u{ff9e}" },
        .{ .expected = "None", .text = "N\u{ba}ne" },
        .{ .expected = "True", .text = "Tru\u{1d49}" },
        .{ .expected = "False", .text = "Fal\u{17f}e" },
        .{ .expected = "\u{1e69}", .text = "\u{1e9b}\u{323}" },
        .{ .expected = "\u{c5}", .text = "A\u{30a}" },
        .{ .expected = "\u{1ea0}\u{30a}", .text = "\u{c5}\u{323}" },
        .{ .expected = "\u{f71}\u{f72}", .text = "\u{f73}" },
        .{ .expected = "abc", .text = "abc" },
        .{ .expected = "", .text = "" },
        .{
            .expected = "\u{635}\u{644}\u{649} \u{627}\u{644}\u{644}\u{647} " ++
                "\u{639}\u{644}\u{64a}\u{647} \u{648}\u{633}\u{644}\u{645}",
            .text = "\u{fdfa}",
        },
        .{ .expected = "MHz", .text = "\u{3392}" },
        .{ .expected = "\u{301}a", .text = "\u{301}a" },
        .{ .expected = "x\u{300}\u{300}", .text = "x\u{300}\u{300}" },
        .{ .expected = "\u{1100}\u{300}\u{1161}", .text = "\u{1100}\u{300}\u{1161}" },
        .{ .expected = "\u{b4b}", .text = "\u{b47}\u{b3e}" },
        .{ .expected = " \u{308}\u{301}", .text = "\u{a8}\u{301}" },
    };

    var buffer: [64]u8 = undefined;
    var again: [64]u8 = undefined;

    for (vectors) |vector| {
        errdefer std.debug.print("\"{f}\"\n", .{std.zig.fmtString(vector.text)});

        const held = normal_test(vector.text, &buffer, .unicode_16);

        try std.testing.expectEqualStrings(vector.expected, held);
        try std.testing.expectEqualStrings(held, normal_test(held, &again, .unicode_16));
    }
}

test "a text of any length has a normal form and an undecodable byte passes through" {
    var buffer: [2_048]u8 = undefined;
    const fitted: [512]u8 = @splat('a');
    const overlong: [513]u8 = @splat('a');
    const ligatures: [257][3]u8 = @splat("\u{fb01}".*);
    const expanded: [257][2]u8 = @splat("fi".*);
    const ligature_bytes = std.mem.sliceAsBytes(&ligatures);
    const expanded_bytes = std.mem.sliceAsBytes(&expanded);

    try std.testing.expectEqualStrings(&fitted, normal_test(&fitted, &buffer, .unicode_16));
    try std.testing.expectEqualStrings(&overlong, normal_test(&overlong, &buffer, .unicode_16));
    try std.testing.expectEqualStrings(
        expanded_bytes,
        normal_test(ligature_bytes, &buffer, .unicode_16),
    );

    const undecoded = "\u{fb01}\xff\u{301}\xc3e\u{301}";

    try std.testing.expectEqualStrings(
        "fi\xff\u{301}\xc3\u{e9}",
        normal_test(undecoded, &buffer, .unicode_16),
    );
}

test "a stream normalizes past 512 scalars and composes at the end" {
    var buffer: [2_048]u8 = undefined;
    const pad: [511]u8 = @splat('a');
    const sample = "\u{fb01}" ++ pad ++ "e\u{301}\u{b47}\u{b3e}";

    try std.testing.expectEqualStrings(
        "fi" ++ pad ++ "\u{e9}\u{b4b}",
        normal_test(sample, &buffer, .unicode_16),
    );
}

test "a run of combining marks of any length is put in order and composes" {
    var buffer: [4_096]u8 = undefined;
    const below: [300][2]u8 = @splat("\u{316}".*);
    const above: [299][2]u8 = @splat("\u{300}".*);
    const mixed_below: [300][4]u8 = @splat("\u{316}\u{300}".*);
    const mixed_above: [300][4]u8 = @splat("\u{300}\u{316}".*);
    const below_bytes = std.mem.asBytes(&below);
    const above_bytes = std.mem.asBytes(&above);
    const ordered = "\u{e0}" ++ below_bytes ++ above_bytes;

    for ([_][]const u8{
        "a" ++ std.mem.asBytes(&mixed_below),
        "a" ++ std.mem.asBytes(&mixed_above),
        "a\u{300}" ++ below_bytes ++ above_bytes,
        "\u{e0}" ++ above_bytes ++ below_bytes,
    }) |sample| {
        try std.testing.expectEqualStrings(ordered, normal_test(sample, &buffer, .unicode_16));
    }

    try std.testing.expectEqualStrings(
        below_bytes ++ "\u{300}" ++ above_bytes ++ "\u{e9}",
        normal_test(std.mem.asBytes(&mixed_above) ++ "e\u{301}", &buffer, .unicode_16),
    );
}

test "no starter composes with more scalars than a stream holds" {
    for (compositions) |entry| {
        if (is_hangul(entry.composite)) continue;

        const mapped = mapping_of(entry.composite, .unicode_16).?;
        const count = try std.unicode.utf8CountCodepoints(mapped);

        try std.testing.expect(count >= 2);
        try std.testing.expect(count <= composed_max);
    }
}

test "the marks and the letter that Unicode 17 added take effect in its edition alone" {
    var buffer: [32]u8 = undefined;
    const marks = "a\u{1acf}\u{1add}\u{301}";

    try std.testing.expectEqualStrings(
        "\u{e1}\u{1acf}\u{1add}",
        normal_test("a\u{301}\u{1acf}\u{1add}", &buffer, .unicode_16),
    );
    try std.testing.expectEqualStrings(marks, normal_test(marks, &buffer, .unicode_16));
    try std.testing.expectEqualStrings(
        "a\u{1add}\u{1acf}\u{301}",
        normal_test(marks, &buffer, .unicode_17),
    );
    try std.testing.expectEqualStrings(
        "\u{a7f1}\u{301}",
        normal_test("\u{a7f1}\u{301}", &buffer, .unicode_16),
    );
    try std.testing.expectEqualStrings(
        "\u{15a}",
        normal_test("\u{a7f1}\u{301}", &buffer, .unicode_17),
    );
}

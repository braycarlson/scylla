const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Machine = @import("syntax_test.zig").Machine;
const Random = @import("../../testing/random.zig");

const Case = struct {
    offsets: []const u32,
    text: []const u8,
};

const alphabet = "\x00\n\r \"'`*+-./01789:\\_abefilnopux\x80\xbb\xbf\xc3\xef\xff";

const comment_cases = [_]Case{
    .{ .offsets = &.{}, .text = "/* held */" },
    .{ .offsets = &.{}, .text = "// held" },
    .{ .offsets = &.{0}, .text = "/*" },
    .{ .offsets = &.{0}, .text = "/*/" },
    .{ .offsets = &.{0}, .text = "/* open *" },
    .{ .offsets = &.{ 4, 6 }, .text = "/* a\x00b\x00 */" },
    .{ .offsets = &.{ 3, 4 }, .text = "// \xff\xfe" },
    .{ .offsets = &.{ 3, 11 }, .text = "/* \xef\xbb\xbf and \xc3 */" },
    .{ .offsets = &.{ 0, 8 }, .text = "/* open \x00" },
    .{ .offsets = &.{}, .text = "// \xe2\x82\xac" },
    .{ .offsets = &.{ 3, 4, 5 }, .text = "// \xed\xa0\x80" },
};

const directive_cases = [_]Case{
    .{ .offsets = &.{}, .text = "//line a.go:1" },
    .{ .offsets = &.{12}, .text = "//line a.go:0" },
    .{ .offsets = &.{14}, .text = "//line a.go:1:0" },
    .{ .offsets = &.{12}, .text = "//line a.go:0:1" },
    .{ .offsets = &.{14}, .text = "//line a.go:0:0" },
    .{ .offsets = &.{12}, .text = "//line a.go:x" },
    .{ .offsets = &.{12}, .text = "//line a.go:" },
    .{ .offsets = &.{14}, .text = "//line a.go:x:0" },
    .{ .offsets = &.{10}, .text = "//line :1:1073741825" },
    .{ .offsets = &.{}, .text = "//line a.go:1073741824" },
    .{ .offsets = &.{12}, .text = "//line a.go:18446744073709551616" },
    .{ .offsets = &.{12}, .text = "//line a.go:1_0" },
    .{ .offsets = &.{12}, .text = "//line a.go:+1" },
    .{ .offsets = &.{12}, .text = "/*line a.go:0*/" },
    .{ .offsets = &.{0}, .text = "/*line a.go:0" },
    .{ .offsets = &.{ 12, 13 }, .text = "//line a.go:0\x00" },
    .{ .offsets = &.{}, .text = "//line a.go" },
    .{ .offsets = &.{}, .text = "// line a.go:0" },
    .{ .offsets = &.{12}, .text = "//line a.go:0\r" },
    .{ .offsets = &.{}, .text = "//line a.go:1\r" },
    .{ .offsets = &.{12}, .text = "//line a.go:1\r\r" },
};

const number_cases = [_]Case{
    .{ .offsets = &.{2}, .text = "0x" },
    .{ .offsets = &.{2}, .text = "0b" },
    .{ .offsets = &.{2}, .text = "0o" },
    .{ .offsets = &.{ 2, 3 }, .text = "0x_" },
    .{ .offsets = &.{}, .text = "0x_1" },
    .{ .offsets = &.{3}, .text = "0b12" },
    .{ .offsets = &.{3}, .text = "0o78" },
    .{ .offsets = &.{1}, .text = "089" },
    .{ .offsets = &.{}, .text = "089i" },
    .{ .offsets = &.{}, .text = "089.5" },
    .{ .offsets = &.{3}, .text = "0b1.1" },
    .{ .offsets = &.{3}, .text = "0o7.8" },
    .{ .offsets = &.{5}, .text = "0x1.8" },
    .{ .offsets = &.{3}, .text = "0x.p1" },
    .{ .offsets = &.{6}, .text = "0x1.8p" },
    .{ .offsets = &.{2}, .text = "1e" },
    .{ .offsets = &.{3}, .text = "1e+" },
    .{ .offsets = &.{1}, .text = "1p2" },
    .{ .offsets = &.{5}, .text = "0x1p+" },
    .{ .offsets = &.{3}, .text = "0b1e2" },
    .{ .offsets = &.{ 3, 4 }, .text = "0b1e" },
    .{ .offsets = &.{2}, .text = "1__2" },
    .{ .offsets = &.{1}, .text = "1_" },
    .{ .offsets = &.{1}, .text = "1_.5" },
    .{ .offsets = &.{2}, .text = "1._5" },
    .{ .offsets = &.{1}, .text = "1_e5" },
    .{ .offsets = &.{2}, .text = "1e_5" },
    .{ .offsets = &.{2}, .text = "0_8" },
    .{ .offsets = &.{ 2, 3 }, .text = "0b_" },
    .{ .offsets = &.{ 2, 3 }, .text = "0b2_" },
    .{ .offsets = &.{}, .text = "0x1p0" },
    .{ .offsets = &.{}, .text = "1_000.5e-3i" },
};

const raw_string_cases = [_]Case{
    .{ .offsets = &.{}, .text = "`a\\z`" },
    .{ .offsets = &.{ 2, 4 }, .text = "`a\x00b\xffc`" },
    .{ .offsets = &.{0}, .text = "`open" },
    .{ .offsets = &.{ 0, 5 }, .text = "`open\x00" },
};

const rune_cases = [_]Case{
    .{ .offsets = &.{}, .text = "'a'" },
    .{ .offsets = &.{}, .text = "'\\''" },
    .{ .offsets = &.{0}, .text = "''" },
    .{ .offsets = &.{0}, .text = "'ab'" },
    .{ .offsets = &.{2}, .text = "'\\z'" },
    .{ .offsets = &.{2}, .text = "'\\zb'" },
    .{ .offsets = &.{2}, .text = "'\\\"'" },
    .{ .offsets = &.{2}, .text = "'\\400'" },
    .{ .offsets = &.{3}, .text = "'\\08'" },
    .{ .offsets = &.{4}, .text = "'\\x4'" },
    .{ .offsets = &.{2}, .text = "'\\ud800'" },
    .{ .offsets = &.{2}, .text = "'\\U00110000'" },
    .{ .offsets = &.{ 2, 4 }, .text = "'\\q\\q'" },
    .{ .offsets = &.{0}, .text = "'a" },
    .{ .offsets = &.{2}, .text = "'\\q" },
    .{ .offsets = &.{1}, .text = "'\x00'" },
    .{ .offsets = &.{1}, .text = "'\xff'" },
    .{ .offsets = &.{ 0, 1, 2 }, .text = "'\xff\x00'" },
    .{ .offsets = &.{ 2, 2 }, .text = "'\\\xff'" },
};

const string_cases = [_]Case{
    .{ .offsets = &.{}, .text = "\"\\a\\b\\f\\n\\r\\t\\v\\\\\\\"\\101\\xff\\u00e9\\U0010ffff\"" },
    .{ .offsets = &.{2}, .text = "\"\\z\"" },
    .{ .offsets = &.{ 3, 7 }, .text = "\"a\\z b\\q\"" },
    .{ .offsets = &.{2}, .text = "\"\\'\"" },
    .{ .offsets = &.{2}, .text = "\"\\400\"" },
    .{ .offsets = &.{3}, .text = "\"\\18\"" },
    .{ .offsets = &.{3}, .text = "\"\\x\"" },
    .{ .offsets = &.{4}, .text = "\"\\x4g\"" },
    .{ .offsets = &.{2}, .text = "\"\\uDFFF\\uE000\"" },
    .{ .offsets = &.{5}, .text = "\"\\u12\"" },
    .{ .offsets = &.{2}, .text = "\"\\U00110000\"" },
    .{ .offsets = &.{7}, .text = "\"\\U0011\"" },
    .{ .offsets = &.{0}, .text = "\"open" },
    .{ .offsets = &.{ 0, 6 }, .text = "\"open\\" },
    .{ .offsets = &.{0}, .text = "\"open\\\"" },
    .{ .offsets = &.{ 0, 2 }, .text = "\"\\q open" },
    .{ .offsets = &.{ 1, 3, 4 }, .text = "\"\x00\\q\xff\"" },
    .{ .offsets = &.{ 2, 2 }, .text = "\"\\\x00\"" },
    .{ .offsets = &.{ 3, 3 }, .text = "\"\\u\xef\xbb\xbf\"" },
};

const declaration = "package p\n\nvar a = ";
const declaration_later = "package p\n\n// held\n\nvar held int\n\nvar a = ";
const header = "package p\n\n";
const round_count: u32 = 4096;
const soup_bytes_max: u32 = 24;

fn expect_cases(prefix: []const u8, cases: []const Case) !void {
    assert(cases.len > 0);
    assert(prefix.len > 0);

    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var mismatch_count: u32 = 0;

    for (cases) |*case| {
        const source = try std.mem.concat(gpa, u8, &.{ prefix, case.text, "\n" });
        defer gpa.free(source);

        _ = try machine.parse(source);

        const found = machine.tree.diagnostic_slice();
        if (offsets_match(found, case.offsets, @intCast(prefix.len))) continue;

        mismatch_count += 1;

        std.debug.print("MISMATCH \"{f}\" at {d}: wanted {any}, found", .{
            std.ascii.hexEscape(case.text, .lower),
            prefix.len,
            case.offsets,
        });

        for (found) |diagnostic| std.debug.print(" {d}", .{diagnostic.span.offset});

        std.debug.print("\n", .{});
    }

    try std.testing.expectEqual(0, mismatch_count);
}

fn offsets_match(found: []const Diagnostic, wanted: []const u32, start: u32) bool {
    assert(start > 0);

    if (found.len != wanted.len) return false;

    for (found, wanted) |diagnostic, offset| {
        if (diagnostic.span.offset != start + offset) return false;
    }

    return true;
}

test "a comment reports each bad byte and its missing end where go/scanner does" {
    try expect_cases(header, &comment_cases);
}

test "a line directive reports its line or its column where go/scanner does" {
    try expect_cases(header, &directive_cases);
}

test "a number reports each error where go/scanner does" {
    try expect_cases(declaration, &number_cases);
}

test "a raw string reports each bad byte and its missing end where go/scanner does" {
    try expect_cases(declaration, &raw_string_cases);
}

test "a rune reports each error where go/scanner does" {
    try expect_cases(declaration, &rune_cases);
}

test "a string reports each bad escape where go/scanner does" {
    try expect_cases(declaration, &string_cases);
}

test "the errors of a literal ascend and move with it" {
    const gpa = std.testing.allocator;
    const machine = try Machine.create(gpa);
    defer machine.destroy(gpa);

    var random: Random = .init(@as(u64, std.testing.random_seed) + 1);
    var held: [256]Diagnostic = undefined;

    for (0..round_count) |_| {
        var soup: [soup_bytes_max]u8 = undefined;
        const text = soup[0 .. 1 + random.below(soup_bytes_max)];

        for (text) |*byte| byte.* = alphabet[random.below(alphabet.len)];

        var buffer: [declaration_later.len + soup_bytes_max]u8 = undefined;
        const source = try std.mem.print(&buffer, "{s}{s}", .{ declaration, text });

        _ = try machine.parse(source);

        const count = machine.tree.diagnostic_slice().len;

        @memcpy(held[0..count], machine.tree.diagnostic_slice());

        const moved = try std.mem.print(&buffer, "{s}{s}", .{ declaration_later, text });

        _ = try machine.parse(moved);

        const later = machine.tree.diagnostic_slice();

        try std.testing.expectEqual(count, later.len);

        var previous: u32 = 0;

        for (held[0..count], later) |before, after| {
            const shift = declaration_later.len - declaration.len;

            try std.testing.expectEqual(before.kind, after.kind);
            try std.testing.expectEqual(before.span.length, after.span.length);
            try std.testing.expectEqual(before.span.offset + shift, after.span.offset);
            try std.testing.expect(before.span.offset >= previous);

            previous = before.span.offset;
        }
    }
}

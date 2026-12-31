const std = @import("std");
const assert = std.debug.assert;
const encoding = @import("encoding.zig");
const lex_module = @import("lex.zig");
const unicode_versions = @import("unicode_versions.zig");
const AnnotationScratch = @import("semantic.zig").AnnotationScratch;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Bindings = @import("../binding.zig").Bindings;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const CheckError = @import("check.zig").CheckError;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const EventsType = @import("../tree.zig").EventsType;
const Front = @import("../front.zig").Front;
const Kind = @import("kind.zig").Kind;
const Lexed = @import("../testing/lexed.zig").Lexed;
const Parser = @import("parse.zig").Parser;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Semantic = @import("semantic.zig").Semantic;
const Span = @import("../../stdx.zig").bounded.Span;
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const check_python = @import("check.zig").check;
const python_checks_of = @import("../front.zig").python_checks_of;
const raw_of = @import("../raw.zig").raw_of;
const Capacity = Front.Capacity;
const Events = EventsType(Kind);
const Options = Front.Options;
const Scratch = Front.Scratch;
const Tree = TreeType(Kind);

const Reader = struct {
    front: Front,
    scratch: Scratch,

    fn create(gpa: std.mem.Allocator) !*Reader {
        const reader = try gpa.create(Reader);
        errdefer gpa.destroy(reader);

        try reader.scratch.init(gpa, &capacity_test, .initOne(.python));
        errdefer reader.scratch.deinit(gpa);

        try reader.front.init(gpa, &capacity_test, .python);

        assert(reader.front.language == .python);

        return reader;
    }

    fn destroy(reader: *Reader, gpa: std.mem.Allocator) void {
        assert(reader.front.language == .python);

        reader.front.deinit(gpa);
        reader.scratch.deinit(gpa);
        gpa.destroy(reader);
    }

    fn decoded_error_count(reader: *Reader, gpa: std.mem.Allocator, bytes: []const u8) !u32 {
        assert(bytes.len < @divFloor(std.math.maxInt(u32), decoded_bytes_max));

        var text: Buffer = try .init(gpa, @intCast(decoded_bytes_max * bytes.len + 1));
        defer text.deinit(gpa);

        try text.push(bytes);

        encoding.decode(&text) catch |err| switch (err) {
            error.ByteUndefined, error.EncodingUnsupported, error.NullByte => return 1,
            error.Overflow => return err,
        };

        return reader.error_count(text.const_slice());
    }

    fn error_count(reader: *Reader, source: []const u8) !u32 {
        assert(source.len <= std.math.maxInt(u32));

        try reader.front.parse(&reader.scratch, .of(.python), source, &options_test);

        const diagnostics = reader.front.diagnostics().len;
        const checks = python_checks_of(&reader.front).len;
        const count: u32 = @intCast(diagnostics + checks);

        assert(count <= capacity_test.diagnostic_count_max);

        return count;
    }
};

const capacity_test: Capacity = .{
    .diagnostic_count_max = 1 << 10,
    .event_count_max = 1 << 20,
    .node_count_max = 1 << 18,
    .semantic = .{
        .binding_count_max = 1 << 12,
        .fact_count_max = 1 << 10,
        .reference_count_max = 1 << 12,
        .scope_count_max = 1 << 10,
    },
    .tag_count_max = 1 << 10,
    .token_count_max = 1 << 18,
};

const decoded_bytes_max: u32 = 3;

const options_test: Options = .{
    .globals = &.{},
    .python_version = .py314,
    .vocabulary = .empty,
};

const Cases = struct {
    accepted: []const []const u8 = &.{},
    rejected: []const []const u8 = &.{},
};

fn acceptance_expect(cases: *const Cases) !void {
    const gpa = std.testing.allocator;

    assert(cases.accepted.len + cases.rejected.len > 0);

    const reader = try Reader.create(gpa);
    defer reader.destroy(gpa);

    for (cases.accepted) |source| {
        errdefer std.debug.print("\"{f}\" reported an error\n", .{std.zig.fmtString(source)});

        try std.testing.expectEqual(0, try reader.decoded_error_count(gpa, source));
    }

    for (cases.rejected) |source| {
        errdefer std.debug.print("\"{f}\" parsed without an error\n", .{std.zig.fmtString(source)});

        try std.testing.expect(try reader.decoded_error_count(gpa, source) > 0);
    }
}

const Refusal = struct {
    name: []const u8,
    source: []const u8,
};

fn refusal_expect(refused: []const Refusal, kind: Diagnostic.Kind) !void {
    const gpa = std.testing.allocator;

    assert(refused.len > 0);
    assert(kind == .encoding_invalid or kind == .encoding_unsupported);

    const reader = try Reader.create(gpa);
    defer reader.destroy(gpa);

    for (refused) |case| {
        errdefer std.debug.print("\"{f}\" was read\n", .{std.zig.fmtString(case.source)});

        var storage: [64]u8 = undefined;
        var text: Buffer = .init_storage(&storage);

        try text.push(case.source);
        try std.testing.expectError(error.EncodingUnsupported, encoding.decode(&text));
        try std.testing.expectEqualStrings(case.source, text.const_slice());

        try reader.front.parse(&reader.scratch, .of(.python), case.source, &options_test);

        const diagnostics = reader.front.diagnostics();

        try std.testing.expect(diagnostics.len > 0);
        try std.testing.expectEqual(kind, diagnostics[0].kind);
        try std.testing.expectEqualStrings(case.name, diagnostics[0].span.text(case.source));
        try std.testing.expectEqual(0, python_checks_of(&reader.front).len);

        if (std.unicode.utf8ValidateSlice(case.source)) {
            try std.testing.expectEqual(1, diagnostics.len);
        }
    }
}

test "a string prefix is one of the combinations CPython accepts" {
    const gpa = std.testing.allocator;
    const letters = "bBfFrRtTuU";
    const valid = [_][]const u8{ "b", "br", "f", "fr", "r", "rb", "rf", "rt", "t", "tr", "u" };
    const reader = try Reader.create(gpa);
    defer reader.destroy(gpa);

    var buffer: [16]u8 = undefined;
    var checked: u32 = 0;

    for (0..letters.len + 1) |first| {
        for (letters) |second| {
            for ("\"'") |quote| {
                var prefix_buffer: [2]u8 = undefined;
                const prefix_length: usize = if (first == letters.len) 1 else 2;

                prefix_buffer[0] = if (first == letters.len) second else letters[first];
                prefix_buffer[1] = second;

                const prefix = prefix_buffer[0..prefix_length];

                const source = try std.mem.print(&buffer, "x = {s}{c}a{c}\n", .{
                    prefix,
                    quote,
                    quote,
                });

                var lowered: [2]u8 = undefined;
                const lower = std.ascii.lowerString(&lowered, prefix);
                const expected = prefix_listed(&valid, lower);
                const errors = try reader.error_count(source);

                errdefer std.debug.print("\"{s}\" reported {d} errors\n", .{ source, errors });

                try std.testing.expectEqual(expected, errors == 0);

                checked += 1;
            }
        }
    }

    try std.testing.expectEqual(2 * (letters.len + letters.len * letters.len), checked);
}

fn prefix_listed(valid: []const []const u8, prefix: []const u8) bool {
    assert(prefix.len > 0);
    assert(valid.len > 0);

    for (valid) |held| {
        if (std.mem.eql(u8, held, prefix)) return true;
    }

    return false;
}

test "a line indented with tabs and spaces in a different order than its block is an error" {
    const accepted = [_][]const u8{
        "if x:\n\tpass\n\tpass\n",
        "if x:\n        pass\n        pass\n",
        "if x:\n\tif y:\n\t\tpass\n\tpass\n",
        "if x:\n\tif y:\n\t        pass\n",
        "if x:\n  \tpass\n",
        "if x:\n\tif y:\n\t\tpass\npass\n",
        "if x:\n\x0c\tpass\n\tpass\n",
        "if x:\n    pass\n\x0c    pass\n",
    };

    const rejected = [_][]const u8{
        "if x:\n\tpass\n        pass\n",
        "if x:\n        pass\n\tpass\n",
        "if x:\n    \tpass\n\tpass\n",
        "if x:\n\tif y:\n\t\tpass\n        pass\n",
        "if x:\n \tpass\n\tpass\n",
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
}

test "a backslash continuation in the indentation or before the end of the file" {
    const accepted = [_][]const u8{
        "if x:\n\\\n    pass\n",
        "pass\n    \\\n\npass\n",
        "if x:\n    \\\n  pass\n",
        "if x:\n  \\\n    pass\n",
        "if x:\n\t\\\n        pass\n",
        "x = 1\n\\\n\n",
        "x = 1 \\\n  ",
        "x = 1 + \\\n    2\n",
        "if x:\n    \\\n    \\\n pass\n",
        "if x:\n\\\n\\\n    pass\n",
    };

    const rejected = [_][]const u8{
        "\\\n 1\n",
        "\\\n  x = 1\n",
        "x = 1 \\\n",
        "x = 1\n\\\n",
        "\\\n",
        "x = 1 \\",
        "\\",
        "x = (1 \\\n",
        "if x:\n    pass\n  \\\n    pass\n",
        "x = 1 \\ \n",
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
}

test "a backslash continuation inside a format string field joins the lines" {
    const accepted = [_][]const u8{
        "x = f\"{x\\\n}\"\n",
        "x = f\"{1+\\\n2}\"\n",
        "x = f\"{x!r\\\n}\"\n",
        "x = f\"{x\\\n!r}\"\n",
        "x = f\"{\\\nx}\"\n",
        "x = f\"{x \\\n= }\"\n",
        "t\"{x\\\n}\"\n",
        "x = f\"\"\"{x\\\n}\"\"\"\n",
        "x = f\"{x:{y\\\n}}\"\n",
    };

    const rejected = [_][]const u8{
        "x = f\"{x\\ }\"\n",
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
}

test "nesting up to the depth CPython takes is not an error and one level more is" {
    const gpa = std.testing.allocator;
    const reader = try Reader.create(gpa);
    defer reader.destroy(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    const depths = [_]Depth{
        .{ .construct = .block, .count = block_depth_accepted, .accepted = true },
        .{ .construct = .block, .count = block_depth_accepted + 1, .accepted = false },
        .{ .construct = .format, .count = format_depth_accepted, .accepted = true },
        .{ .construct = .format, .count = format_depth_accepted + 1, .accepted = false },
    };

    for (depths) |depth| {
        source.clearRetainingCapacity();

        try nested_write(gpa, &source, depth);

        errdefer std.debug.print("{t} nested {d} deep\n", .{ depth.construct, depth.count });

        var lexed: Lexed = try .init(.python, source.items);
        defer lexed.deinit();

        try std.testing.expectEqual(depth.accepted, error_tokens_count(&lexed) == 0);

        if (!depth.accepted) continue;

        const errors = reader.error_count(source.items) catch |err| switch (err) {
            error.DepthExceeded => continue,
            else => return err,
        };

        try std.testing.expectEqual(0, errors);
    }
}

fn error_tokens_count(lexed: *const Lexed) u32 {
    var count: u32 = 0;

    for (lexed.tokens.slice()) |token| {
        if (token.exact_kind(Kind) == .error_token) count += 1;
    }

    assert(count <= lexed.tokens.count());

    return count;
}

const Depth = struct {
    accepted: bool,
    construct: Construct,
    count: u32,

    const Construct = enum {
        block,
        format,
    };
};

const block_depth_accepted: u32 = 99;
const format_depth_accepted: u32 = 149;

fn nested_write(gpa: std.mem.Allocator, source: *std.ArrayList(u8), depth: Depth) !void {
    assert(depth.count > 0);
    assert(source.items.len == 0);

    switch (depth.construct) {
        .block => {
            for (0..depth.count) |level| {
                try source.appendNTimes(gpa, ' ', 4 * level);
                try source.appendSlice(gpa, "if x:\n");
            }

            try source.appendNTimes(gpa, ' ', 4 * depth.count);
            try source.appendSlice(gpa, "pass\n");
        },
        .format => {
            try source.appendSlice(gpa, "x = ");

            for (0..depth.count) |_| try source.appendSlice(gpa, "f\"{");

            try source.appendSlice(gpa, "1");

            for (0..depth.count) |_| try source.appendSlice(gpa, "}\"");

            try source.appendSlice(gpa, "\n");
        },
    }

    assert(source.items.len > depth.count);
}

test "a null byte anywhere in the source is an error" {
    const accepted = [_][]const u8{
        "x = 1\n",
    };

    const rejected = [_][]const u8{
        "# a\x00\n",
        "x = \"\x00\"\n",
        "x = b\"\x00\"\n",
        "x = \"\"\"a\x00b\"\"\"\n",
        "x = f\"a\x00{y}\"\n",
        "x = f\"{y!r:\x00}\"\n",
        "\x00x = 1\n",
        "x = 1\x00\n",
        "x = 1\n# \x00",
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
}

test "a null byte refuses the source at the byte ahead of every other error" {
    const gpa = std.testing.allocator;
    const opened: [300]u8 = @splat('(');
    const nested = "x = " ++ opened ++ "\x00\n";

    const samples = [_]struct { offset: u32, source: []const u8 }{
        .{ .offset = 25, .source = "# coding: shift_jis\nx = 1\x00\n" },
        .{ .offset = 20, .source = "# coding: nonsense\nx\x00\n" },
        .{ .offset = 21, .source = "\xef\xbb\xbf# coding: latin-1\n\x00\n" },
        .{ .offset = 24, .source = "# coding: cp1252\nx = '\x81'\x00\n" },
        .{ .offset = 11, .source = "x = 1\ry = 2\x00\n" },
        .{ .offset = 9, .source = "x = 1\n# a\x00b\n" },
        .{ .offset = 6, .source = "x = 'a\x00b'\n" },
        .{ .offset = 0, .source = "\x00x = 1\n" },
        .{ .offset = 6, .source = "x = 1\n\x00" },
        .{ .offset = 7, .source = "x = '\xff'\x00\n" },
        .{ .offset = 6, .source = "x = (\n\x00\n" },
        .{ .offset = 1, .source = "a\x00b\x00\n" },
        .{ .offset = 17, .source = "# coding: utf-16\n\x00\n" },
        .{ .offset = 304, .source = nested },
    };

    const reader = try Reader.create(gpa);
    defer reader.destroy(gpa);

    for (samples) |sample| {
        errdefer std.debug.print("\"{f}\" was read\n", .{std.zig.fmtString(sample.source)});

        const before = sample.source[0..sample.offset];

        try std.testing.expectEqual(0, sample.source[sample.offset]);
        try std.testing.expectEqual(null, std.mem.findScalar(u8, before, 0));

        var storage: [nested.len]u8 = undefined;
        var text: Buffer = .init_storage(&storage);

        try text.push(sample.source);
        try std.testing.expectError(error.NullByte, encoding.decode(&text));
        try std.testing.expectEqualStrings(sample.source, text.const_slice());
        try std.testing.expectEqual(sample.offset, encoding.null_at(sample.source));

        try reader.front.parse(&reader.scratch, .of(.python), sample.source, &options_test);

        const diagnostics = reader.front.diagnostics();

        try std.testing.expectEqual(1, diagnostics.len);
        try std.testing.expectEqual(.null_byte, diagnostics[0].kind);
        try std.testing.expectEqual(sample.offset, diagnostics[0].span.offset);
        try std.testing.expectEqual(1, diagnostics[0].span.length);
        try std.testing.expectEqual(0, python_checks_of(&reader.front).len);
    }
}

test "the source decodes with the encoding its declaration names or as UTF-8" {
    const accepted = [_][]const u8{
        "\xef\xbb\xbf# coding: UTF_8\nx = 1\n",
        "\xef\xbb\xbfx = 1\n",
        "# coding: latin-1\nx = '\xe9'\n",
        "# vim: set fileencoding=latin-1 :\nx = '\xe9'\n",
        "# coding:latin-1\nx = '\xe9'\n",
        "# coding=  Latin_1\nx = '\xe9'\n",
        "# coding: iso8859-15\nx = '\xa4'\n",
        "# coding: l1\nx = '\xe9'\n",
        "# coding: iso.8859.15\nx = '\xa4'\n",
        "# coding: ascii\nx = 1\n",
        "# coding: u8\nx = '\xc3\xa9'\n",
        "# coding: utf-8-sig\nx = 1\n",
        "x = 1\n# coding: nonsense\n",
        "# a\n\n# coding: nonsense\n",
        "#coding:\nx = 1\n",
        "# coding: \nx = 1\n",
        "x = 1 # coding: nonsense\n",
        "# -*- coding: utf-8 -*-\nx = 1\n",
        "# coding: latin-1-x\nx = 1\n",
        "# coding: utf-8-nonsense\nx = 1\n",
        "x = '\xc3\xa9'\n",
        "\xc3\xa9 = 1\n",
        "# coding: cp1252\x0d\nx = \"\xe9\"\n",
        "\\\n# coding: nonsense\n",
        "#     coding: utf-8\n# coding: nonsense\n",
        "# coding: latin-1\x0dx = '\xe9'",
    };

    const rejected = [_][]const u8{
        "x = '\xe9'\n",
        "# \xe9\n",
        "x = 1 # \xff\n",
        "x = '\xed\xa0\x80'\n",
        "x = '\xc0\x80'\n",
        "# coding: nonsense\nx = 1\n",
        "# coding: utf-8\nx = '\xe9'\n",
        "\xef\xbb\xbf# coding: latin-1\nx = 1\n",
        "\xef\xbb\xbf# coding: utf8\nx = 1\n",
        "\xef\xbb\xbf\n# coding: latin-1\nx = 1\n",
        "# coding: latin.1\nx = '\xe9'\n",
        "# coding: ascii\nx = '\xe9'\n",
        "# coding: us-ascii\n# \xe9\n",
        "# coding: utf8\nx = '\xe9'\n",
        "# coding: rot13\nx = 1\n",
        "# coding: hex\nx = 1\n",
        "# coding: utf-16\nx = 1\n",
        "# coding: mbcs\nx = 1\n",
        "\n# coding: nonsense\n",
        "#!/usr/bin/env python\n# coding: nonsense\n",
        "  # coding: nonsense\nx = 1\n",
        "\x0c# coding: nonsense\nx = 1\n",
        "# coding: ---\nx = 1\n",
        "x = '\xf4\x90\x80\x80'\n",
        "x = '\xf0\x82\x82\xac'\n",
        "# coding: nonsense",
        "#!python\x0d# coding: nonsense\n",
        "#!python\n# coding: nonsense",
        "# coding:\n# coding: nonsense\n",
        "x = '\xe9'\n# coding: latin-1",
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
}

test "a file in a declared single byte encoding reads as its decoded text" {
    const accepted = [_][]const u8{
        "# coding: latin-1\ncaf\xe9 = 1\n",
        "# coding: latin-1\nx = '\xc3'\n",
        "# coding: cp1252\nx = '\x80'\n",
        "# coding: cp1251\n\xe8\xec\xff = 1\n",
        "# coding: iso-8859-7\n\xe1 = '\xe1'\n",
        "# coding: iso-8859-11\n\xa1 = 1\n",
        "# \xe9\n# coding: windows-1250\n\xe1 = 1\n",
    };

    const rejected = [_][]const u8{
        "# coding: cp1252\nx = '\x81'\n",
        "# coding: cp1252\n# \x81\n",
        "# \x81\n# coding: cp1252\nx = 1\n",
        "# coding: iso-8859-7\nx = '\xae'\n",
        "# coding: latin-1\n\xa0x = 1\n",
        "# coding: latin-1\n\xd7 = 1\n",
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
}

test "a file in any other declared encoding is refused at the name it declares" {
    const accepted = [_][]const u8{
        "# coding: shift_jis\nx = 1\n",
        "# coding: shift_jis\nx = '\x82\xa0'\n",
        "# coding: euc-jp\nx = '\xa4\xa2'\n",
        "# coding: x-mac-japanese\nx = 1\n",
        "# a\n# encoding: koi8-r\nx = 1\n",
        "# coding: cp437\nx = 1\n",
        "# coding: cp874\nx = 1\n",
        "# coding: tis-620\nx = 1\n",
        "# coding: mac-roman\nx = 1\n",
        "# coding: utf-7\nx = 1\n",
        "# coding: unicode_escape\nx = 1\n",
        "# coding: cp949\na = \"\xaa\xa7\"\n",
    };

    const rejected = [_][]const u8{
        "# coding: shift_jis\nx = '\x82'\n",
    };

    const invalid = [_]Refusal{
        .{ .name = "utf-16", .source = "# coding: utf-16\n" },
        .{ .name = "nonsense", .source = "# coding: nonsense\nx = 1\n" },
        .{ .name = "latin.1", .source = "# coding: latin.1\nx = 1\n" },
        .{ .name = "latin-1", .source = "\xef\xbb\xbf# coding: latin-1\nx = 1\n" },
        .{ .name = "shift_jis", .source = "\xef\xbb\xbf# coding: shift_jis\nx = 1\n" },
        .{ .name = "rot13", .source = "# coding: rot13\nx = 1\n" },
        .{ .name = "cp037", .source = "# coding: cp037\nx = 1\n" },
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
    try refusal_expect(&invalid, .encoding_invalid);
}

test "an identifier takes the scalars Unicode 16 gives the identifier properties" {
    const accepted = [_][]const u8{
        "\xea\x9f\x8d = 1\n",
        "a\xea\x9f\x8d = 1\n",
        "\xe0\xa2\x8e = 1\n",
        "a\xe0\xa2\x8e = 1\n",
        "\xc3\xa9 = 1\n",
        "a\xc3\xa9 = 1\n",
        "\xe4\xb8\xad = 1\n",
        "a\xe4\xb8\xad = 1\n",
        "\xf0\xb2\x8e\xaf = 1\n",
        "a\xf0\xb2\x8e\xaf = 1\n",
        "a\xe1\xab\x8e = 1\n",
    };

    const rejected = [_][]const u8{
        "\xe0\xa2\x8f = 1\n",
        "a\xe0\xa2\x8f = 1\n",
        "\xe0\xb1\x9c = 1\n",
        "a\xe0\xb1\x9c = 1\n",
        "\xe1\xab\x8f = 1\n",
        "a\xe1\xab\x8f = 1\n",
        "\xea\x9f\x8e = 1\n",
        "a\xea\x9f\x8e = 1\n",
        "\xf0\x90\xa5\x80 = 1\n",
        "a\xf0\x90\xa5\x80 = 1\n",
        "\xf0\x98\xb6\x80 = 1\n",
        "a\xf0\x98\xb6\x80 = 1\n",
        "\xf0\x9e\x9b\x80 = 1\n",
        "a\xf0\x9e\x9b\x80 = 1\n",
        "\xf0\xab\x9c\xba = 1\n",
        "a\xf0\xab\x9c\xba = 1\n",
        "\xf0\xb2\x8e\xb0 = 1\n",
        "a\xf0\xb2\x8e\xb0 = 1\n",
        "\xe1\xab\x8e = 1\n",
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
}

test "a named escape takes a name Unicode 16 assigns" {
    const accepted = [_][]const u8{
        "x = '\\N{TODHRI LETTER A}'\n",
        "x = '\\N{LATIN CAPITAL LETTER LAMBDA}'\n",
        "x = '\\N{ARABIC PEPET}'\n",
        "x = '\\N{EGYPTIAN HIEROGLYPH-13460}'\n",
        "x = f'\\N{EGYPTIAN HIEROGLYPH-143FA}'\n",
    };

    const rejected = [_][]const u8{
        "x = '\\N{EGYPTIAN HIEROGLYPH-143FB}'\n",
        "x = '\\N{EGYPTIAN HIEROGLYPH-013460}'\n",
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
}

test "an identifier is the same name as every spelling with its NFKC form" {
    const accepted = [_][]const u8{
        "\xef\xac\x81 = 1\nprint(fi)\n",
        "def f(\xef\xac\x81):\n    return fi\n",
        "global \xef\xbd\x98\nx = 1\n",
        "from __\xef\xbd\x86uture__ import annotations\n",
        "from __future__ import \xef\xbd\x81nnotations\n",
        "\xef\xbd\x90\xef\xbd\x92\xef\xbd\x89\xef\xbd\x8e\xef\xbd\x94(1)\n",
        "\xef\xbd\x89\xef\xbd\x86 = 1\n",
        "def g():\n    x = 1\n    def f():\n        nonlocal \xef\xbd\x98\n",
        "def g():\n    \xef\xbd\x98 = 1\n    def f():\n        nonlocal x\n        x = 2\n",
    };

    const rejected = [_][]const u8{
        "def f(a, \xef\xbd\x81): pass\n",
        "lambda a, \xef\xbd\x81: 0\n",
        "def f(*, a, \xef\xbd\x81): pass\n",
        "def f(a, /, \xef\xbd\x81): pass\n",
        "class C:\n    def f(self, \xef\xbd\x93elf): pass\n",
        "def f():\n    nonlocal \xef\xbd\x98\n",
        "N\xc2\xbane = 1\n",
        "x = N\xc2\xbane\n",
        "Tru\xe1\xb5\x89\n",
        "Fal\xc5\xbfe = 0\n",
        "def f(N\xc2\xbane): pass\n",
        "x.N\xc2\xbane\n",
        "import N\xc2\xbane\n",
        "f(N\xc2\xbane=1)\n",
        "def f():\n    x = 1\n    global \xef\xbd\x98\n",
        "[a for a in b if (\xef\xbd\x81 := 1)]\n",
        "x = 1\nfrom __\xef\xbd\x86uture__ import annotations\n",
        "def f():\n    \xef\xbd\x98 = 1\n    global x\n",
        "def f():\n    print(\xef\xbd\x98)\n    global x\n",
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
}

test "a load spelled in another compatibility form resolves to the binding or the builtin" {
    const gpa = std.testing.allocator;

    const resolutions = [_]Resolved{
        .{ .declared = "\u{fb01}", .name = "fi", .source = "\u{fb01} = 1\nprint(fi)\n" },
        .{ .declared = "\u{ff58}", .name = "x", .source = "\u{ff58} = 1\nprint(x)\n" },
        .{ .declared = "\u{212a}", .name = "K", .source = "\u{212a} = 1\nprint(K)\n" },
        .{ .declared = "\u{fb01}", .name = "fi", .source = "def f(\u{fb01}):\n    return fi\n" },
        .{ .declared = "e\u{301}", .name = "\u{e9}", .source = "e\u{301} = 1\nprint(\u{e9})\n" },
        .{ .declared = null, .name = "\u{ff50}rint", .source = "\u{ff50}rint(1)\n" },
    };

    const reader = try Reader.create(gpa);
    defer reader.destroy(gpa);

    for (&resolutions) |*resolved| {
        errdefer std.debug.print("\"{f}\"\n", .{std.zig.fmtString(resolved.source)});

        try std.testing.expectEqual(0, try reader.error_count(resolved.source));
        try resolution_expect(reader.front.bindings(), resolved);
    }
}

const Resolved = struct {
    declared: ?[]const u8,
    name: []const u8,
    source: []const u8,
};

fn resolution_expect(bindings: Bindings, resolved: *const Resolved) !void {
    assert(resolved.name.len > 0);
    assert(resolved.source.len > 0);

    var found: u32 = 0;

    for (0..bindings.reference_count()) |index| {
        const reference = bindings.reference_at(@intCast(index));
        const text = reference.name.text(resolved.source);

        if (!std.mem.eql(u8, text, resolved.name)) continue;

        found += 1;

        const declared = resolved.declared orelse {
            try std.testing.expectEqual(.builtin, std.meta.activeTag(reference.resolution));

            continue;
        };

        const bound = switch (reference.resolution) {
            .bound => |binding| binding,
            else => return error.TestUnexpectedResult,
        };

        try std.testing.expectEqualStrings(declared, bindings.at(bound).name.text(resolved.source));
    }

    try std.testing.expectEqual(1, found);
}

test "a format string conversion is the name its NFKC form spells" {
    const accepted = [_][]const u8{
        "x = 1\nf\"{x!\xca\xb3}\"\n",
        "x = 1\nf\"{x!\xcb\xa2}\"\n",
        "x = 1\nf\"{x!\xe1\xb5\x83}\"\n",
        "x = 1\nf\"{x!\xef\xbd\x92}\"\n",
        "x = 1\nf\"{x!\xca\xb3:>3}\"\n",
    };

    const rejected = [_][]const u8{
        "x = 1\nf\"{x!\xef\xbd\x98}\"\n",
        "x = 1\nf\"{x!\xca\xb3\xca\xb3}\"\n",
    };

    try acceptance_expect(&.{ .accepted = &accepted, .rejected = &rejected });
}

const SyntaxResult = union(enum) {
    found: Diagnostic,
    none,
};

const Versioned = struct {
    annotation: AnnotationScratch,
    checks: ArrayType(CheckError),
    events: Events,
    parser: Parser,
    raw: ArrayType(Kind),
    scratch: ArrayType(Span),
    semantic: Semantic,
    tokens: Tokens,
    tree: Tree,

    fn create(gpa: std.mem.Allocator) !*Versioned {
        const held = try gpa.create(Versioned);
        errdefer gpa.destroy(held);

        held.tokens = try .init(gpa, versioned_token_max);
        errdefer held.tokens.deinit(gpa);

        held.raw = try .init(gpa, versioned_token_max);
        errdefer held.raw.deinit(gpa);

        try held.events.init(gpa, versioned_event_max);
        errdefer held.events.deinit(gpa);

        held.tree = try .init(gpa, .{
            .diagnostic_count_max = capacity_test.diagnostic_count_max,
            .node_count_max = versioned_node_max,
        });

        errdefer held.tree.deinit(gpa);

        held.checks = try .init(gpa, capacity_test.diagnostic_count_max);
        errdefer held.checks.deinit(gpa);

        held.scratch = try .init(gpa, 1 << 12);
        errdefer held.scratch.deinit(gpa);

        try held.annotation.init(gpa, &.{
            .node_count_max = 1 << 10,
            .token_count_max = 1 << 10,
            .tree_node_count_max = versioned_node_max,
        });

        errdefer held.annotation.deinit(gpa);

        try held.semantic.init(gpa, &.{
            .binding_count_max = 1 << 10,
            .fact_count_max = 1 << 10,
            .reference_count_max = 1 << 10,
            .scope_count_max = 1 << 9,
        });

        assert(held.tokens.count() == 0);
        assert(held.tree.count() == 0);

        return held;
    }

    fn destroy(held: *Versioned, gpa: std.mem.Allocator) void {
        assert(held.tokens.items.capacity() == versioned_token_max);
        assert(held.raw.capacity() == versioned_token_max);

        held.semantic.deinit(gpa);
        held.annotation.deinit(gpa);
        held.scratch.deinit(gpa);
        held.checks.deinit(gpa);
        held.tree.deinit(gpa);
        held.events.deinit(gpa);
        held.raw.deinit(gpa);
        held.tokens.deinit(gpa);
        gpa.destroy(held);
    }

    fn accepted(held: *Versioned, source: []const u8, version: PythonVersion) !bool {
        assert(source.len <= std.math.maxInt(u32));
        assert(held.tokens.items.capacity() == versioned_token_max);

        held.tokens.clear();

        try lex_module.lex_for(source, &held.tokens, version);
        try raw_of(Kind, held.tokens.slice(), &held.raw);

        const outcome = held.parser.build_for(
            source,
            held.tokens.slice(),
            held.raw.const_slice(),
            &held.events,
            &held.tree,
            version,
        );

        if (outcome != .complete) return false;
        if (held.tree.diagnostic_slice().len > 0) return false;

        _ = held.semantic.build(
            &.{
                .builtins = &.{},
                .raw = held.raw.const_slice(),
                .source = source,
                .stub = false,
                .tokens = held.tokens.slice(),
                .tree = &held.tree,
                .version = version,
            },
            &held.annotation,
        );

        _ = check_python(
            &.{
                .raw = held.raw.const_slice(),
                .semantic = &held.semantic,
                .source = source,
                .tokens = held.tokens.slice(),
                .tree = &held.tree,
                .version = version,
            },
            &held.checks,
            &held.scratch,
        );

        return held.checks.count() == 0;
    }

    fn syntax_first(held: *Versioned, source: []const u8, version: PythonVersion) !SyntaxResult {
        assert(source.len <= std.math.maxInt(u32));
        assert(held.tokens.items.capacity() == versioned_token_max);

        held.tokens.clear();

        try lex_module.lex_for(source, &held.tokens, version);
        try raw_of(Kind, held.tokens.slice(), &held.raw);

        _ = held.parser.build_for(
            source,
            held.tokens.slice(),
            held.raw.const_slice(),
            &held.events,
            &held.tree,
            version,
        );

        const slice = held.tree.diagnostic_slice();
        if (slice.len == 0) return .none;

        var best = slice[0];

        for (slice[1..]) |diag| {
            if (diag.span.offset < best.span.offset) best = diag;
        }

        return .{ .found = best };
    }
};

const all_versions = [_]PythonVersion{
    .py38,
    .py39,
    .py310,
    .py311,
    .py312,
    .py313,
    .py314,
    .py315,
};

const versioned_event_max: u32 = 1 << 16;
const versioned_node_max: u32 = 1 << 15;
const versioned_token_max: u32 = 1 << 14;

fn versioned_expect(
    held: *Versioned,
    version: PythonVersion,
    cases: *const Cases,
) !void {
    assert(cases.accepted.len + cases.rejected.len > 0);
    assert(held.tokens.items.capacity() == versioned_token_max);

    for (cases.accepted) |source| {
        errdefer std.debug.print("{s}: \"{f}\" failed\n", .{
            version.name(),
            std.zig.fmtString(source),
        });

        try std.testing.expect(try held.accepted(source, version));
    }

    for (cases.rejected) |source| {
        errdefer std.debug.print("{s}: \"{f}\" passed\n", .{
            version.name(),
            std.zig.fmtString(source),
        });

        try std.testing.expect(!try held.accepted(source, version));
    }
}

test "the peg parser keyword is refused only on 3.9" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const sources = [_][]const u8{
        "__peg_parser__\n",
        "x = __peg_parser__\n",
        "__peg_parser__ = 1\n",
        "del __peg_parser__\n",
        "f(__peg_parser__=1)\n",
        "f'{__peg_parser__}'\n",
        "def __peg_parser__(): pass\n",
        "class __peg_parser__: pass\n",
        "import __peg_parser__\n",
        "from x import __peg_parser__\n",
        "x.__peg_parser__\n",
        "def f(__peg_parser__): pass\n",
        "lambda __peg_parser__: 0\n",
        "global __peg_parser__\n",
        "import x as __peg_parser__\n",
    };

    const normalized = [_][]const u8{
        "__\xef\xbd\x90eg_parser__\n",
        "def __\xef\xbd\x90eg_parser__(): pass\n",
    };

    for (all_versions) |version| {
        if (version == .py39) {
            try versioned_expect(
                held,
                version,
                &.{ .accepted = &normalized, .rejected = &sources },
            );
        } else {
            try versioned_expect(held, version, &.{ .accepted = &sources });
            try versioned_expect(held, version, &.{ .accepted = &normalized });
        }
    }
}

test "names normalizing to boolean or none constants are refused only from 3.13" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const sources = [_][]const u8{
        "Tru\xe1\xb5\x89\n",
        "x = Tru\xe1\xb5\x89\n",
        "Tru\xe1\xb5\x89 = 1\n",
        "Fal\xc5\xbfe\n",
        "N\xc2\xbane = 1\n",
        "\xef\xbc\xb4rue = 1\n",
        "def f(Tru\xe1\xb5\x89): pass\n",
        "import Tru\xe1\xb5\x89\n",
        "x.Tru\xe1\xb5\x89\n",
        "class Tru\xe1\xb5\x89: pass\n",
        "def Tru\xe1\xb5\x89(): pass\n",
    };

    for (all_versions) |version| {
        if (version.at_least(.py313)) {
            try versioned_expect(held, version, &.{ .rejected = &sources });
        } else {
            try versioned_expect(held, version, &.{ .accepted = &sources });
        }
    }
}

test "identifier scalars follow each version's Unicode database" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const Boundary = struct {
        since: PythonVersion,
        source: []const u8,
    };

    const boundaries = [_]Boundary{
        .{ .since = .py39, .source = "\xe0\xa2\xbe = 1\n" },
        .{ .since = .py311, .source = "\xe0\xa1\xb0 = 1\n" },
        .{ .since = .py312, .source = "\xf0\x9e\x80\xb0 = 1\n" },
        .{ .since = .py313, .source = "x\xe2\x80\x8d = 1\n" },
        .{ .since = .py313, .source = "x\xe3\x83\xbb = 1\n" },
        .{ .since = .py314, .source = "\xf0\x93\x91\xa0 = 1\n" },
        .{ .since = .py315, .source = "\xe0\xa2\x8f = 1\n" },
        .{ .since = .py315, .source = "a\xe1\xab\x8f = 1\n" },
    };

    for (all_versions) |version| {
        for (boundaries) |boundary| {
            const want = version.at_least(boundary.since);

            try std.testing.expectEqual(want, try held.accepted(boundary.source, version));
        }
    }

    var start_previous: u32 = 0;
    var continue_previous: u32 = 0;

    for (all_versions) |version| {
        var starts: u32 = 0;
        var continues: u32 = 0;

        for (0x80..0x110000) |raw| {
            if (raw >= 0xd800) {
                if (raw <= 0xdfff) continue;
            }

            const scalar: u21 = @intCast(raw);

            if (unicode_versions.is_start(scalar, version)) starts += 1;
            if (unicode_versions.is_continue(scalar, version)) continues += 1;
        }

        try std.testing.expect(starts >= start_previous);
        try std.testing.expect(continues >= continue_previous);

        start_previous = starts;
        continue_previous = continues;
    }
}

const Wrap = struct {
    body: []const u8,
    close: []const u8,
    head: []const u8,
    open: []const u8,
    tail: []const u8,
};

test "deeply nested brackets hit each version's depth limit" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    const parens: Wrap = .{ .head = "x = ", .open = "(", .body = "1", .close = ")", .tail = "\n" };

    const f_parens: Wrap = .{
        .head = "x = f\"{",
        .open = "(",
        .body = "1",
        .close = ")",
        .tail = "}\"\n",
    };

    const f_specification_2: Wrap = .{
        .head = "x = ",
        .open = "f\"{x:{",
        .body = "1",
        .close = "}}\"",
        .tail = "\n",
    };

    const f_specification_3: Wrap = .{
        .head = "x = ",
        .open = "f\"{x:{y:{",
        .body = "1",
        .close = "}}}\"",
        .tail = "\n",
    };

    try repeat_wrapped(gpa, &source, &parens, 98);
    try std.testing.expect(try held.accepted(source.items, .py38));

    try repeat_wrapped(gpa, &source, &parens, 99);
    try std.testing.expect(!try held.accepted(source.items, .py38));
    try std.testing.expect(try held.accepted(source.items, .py39));

    try repeat_wrapped(gpa, &source, &parens, 200);
    try std.testing.expect(try held.accepted(source.items, .py39));
    try std.testing.expect(try held.accepted(source.items, .py314));

    try repeat_wrapped(gpa, &source, &parens, 201);
    try std.testing.expect(!try held.accepted(source.items, .py39));
    try std.testing.expect(!try held.accepted(source.items, .py314));

    try repeat_wrapped(gpa, &source, &f_parens, 199);
    try std.testing.expect(try held.accepted(source.items, .py39));
    try std.testing.expect(try held.accepted(source.items, .py312));

    try repeat_wrapped(gpa, &source, &f_parens, 200);
    try std.testing.expect(!try held.accepted(source.items, .py39));
    try std.testing.expect(!try held.accepted(source.items, .py312));

    try repeat_wrapped(gpa, &source, &f_specification_2, 100);
    try std.testing.expect(try held.accepted(source.items, .py312));

    try repeat_wrapped(gpa, &source, &f_specification_2, 101);
    try std.testing.expect(!try held.accepted(source.items, .py312));

    try repeat_wrapped(gpa, &source, &f_specification_3, 66);
    try std.testing.expect(try held.accepted(source.items, .py312));

    try repeat_wrapped(gpa, &source, &f_specification_3, 67);
    try std.testing.expect(!try held.accepted(source.items, .py312));
}

fn repeat_wrapped(
    gpa: std.mem.Allocator,
    buffer: *std.ArrayList(u8),
    wrap: *const Wrap,
    count: u32,
) !void {
    assert(count > 0);
    assert(wrap.open.len > 0);
    assert(wrap.close.len > 0);

    buffer.clearRetainingCapacity();

    try buffer.appendSlice(gpa, wrap.head);

    for (0..count) |_| try buffer.appendSlice(gpa, wrap.open);

    try buffer.appendSlice(gpa, wrap.body);

    for (0..count) |_| try buffer.appendSlice(gpa, wrap.close);

    try buffer.appendSlice(gpa, wrap.tail);
}

test "invalid UTF-8 in a comment passes before 3.14 and fails from 3.14" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const comment_only = [_][]const u8{
        "# \x80\n",
        "x = 1 # \xe2\x82\n",
        "x = 1\n# \xff",
        "# \xc0\x80\n",
        "# \xed\xa0\x80\n",
        "# coding : latin-1\n# \xe9\n",
        "x = 1\n# coding: latin-1\n# \xe9\n",
        "# coding: utf-8\n# \x80\n",
        "\xef\xbb\xbf# \x80\n",
        "# \x80\nx = '\xc3\xa9'\n",
    };

    const always_bad = [_][]const u8{
        "# \x80\nx = '\x80'\n",
        "# \x80\n\x80 = 1\n",
        "x = '\x80'\n",
        "x = b'\x80'\n",
        "# \x00\n",
        "# coding: ascii\n# \x80\n",
        "x = '# \x80'\n",
    };

    for (all_versions) |version| {
        if (version.at_least(.py314)) {
            try versioned_expect(held, version, &.{ .rejected = &comment_only });
        } else {
            try versioned_expect(held, version, &.{ .accepted = &comment_only });
        }

        try versioned_expect(held, version, &.{ .rejected = &always_bad });
    }

    try std.testing.expect(try held.accepted("x = f'{1 # \x80\n}'\n", .py312));
    try std.testing.expect(try held.accepted("x = f'{1 # \x80\n}'\n", .py313));
    try std.testing.expect(!try held.accepted("x = f'{1 # \x80\n}'\n", .py314));
}

test "a newline that ends a single-quoted format spec passes only on 3.12" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const only_312 = [_][]const u8{
        "f'{x:\n}'\n",
        "f'{1:d\n}'\n",
        "f'{x:>10\n}'\n",
        "f'{x: \n}'\n",
        "f'{x!r:\n}'\n",
        "f'{x=:\n}'\n",
        "f'{x:#\n}'\n",
        "f\"{x:\n}\"\n",
        "rf'{x:\n}'\n",
        "f'{x:\n\n}'\n",
        "f'{x:\r\n}'\n",
        "f'{x:\r}'\n",
        "f'{x:\n{y}}'\n",
        "f'{x:\n{y}\n}'\n",
        "f'{x:\n }'\n",
        "f'{x:\n#c\n}'\n",
        "f'__{\n    x:d\n}__'\n",
        "f'{x:{y:\n}}'\n",
    };

    const always_bad = [_][]const u8{
        "f'{x:>\n10}'\n",
        "f'{x:a\nb}'\n",
        "f'{x:{y}\n}'\n",
        "f'{x:\n{y}d}'\n",
        "f'{x:\n{y:d}}'\n",
        "f'{x:\n'\n",
    };

    for (all_versions) |version| {
        if (version == .py312) {
            try versioned_expect(
                held,
                version,
                &.{ .accepted = &only_312, .rejected = &always_bad },
            );
        } else {
            try versioned_expect(held, version, &.{ .rejected = &only_312 });
            try versioned_expect(held, version, &.{ .rejected = &always_bad });
        }
    }

    try std.testing.expect(try held.accepted("f'{x:d\\\r\n10}'\n", .py312));
}

test "indentation across a leading backslash follows each version's rule" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const accepted_38 = [_][]const u8{
        "\\\n pass\n",
        "\\\n\n",
        "if x:\n    \\\npass\n",
        "if x:\n\tpass\n\t\\\npass\n",
    };

    const rejected_38 = [_][]const u8{
        " \\\n\n",
        "pass\n    \\\n\npass\n",
        "if x:\n\\\n pass\n",
        "if x:\n    pass\n    \\\n\n",
        "if x:\n\\\n\n    pass\n",
        "if x:\n        pass\n\t\\\npass\n",
    };

    const accepted_39 = [_][]const u8{
        "\\\n pass\n",
        " \\\npass\n",
        "if x:\n    y = 1\n  \\\n  z = 1\n",
        "if x:\n    pass\n    \\\n\n",
        "if x:\n\\\n\n    pass\n",
    };

    const rejected_39 = [_][]const u8{
        "if x:\n \\\npass\n",
        "if x:\n    \\\npass\n",
        "if x:\n\\\n pass\n",
    };

    const accepted_310 = [_][]const u8{
        "if x:\n\\\n pass\n",
        "pass\n    \\\n\npass\n",
        "if x:\n    \\\npass\n",
        "if x:\n        pass\n\t\\\npass\n",
    };

    const rejected_310 = [_][]const u8{
        "\\\n pass\n",
        " \\\npass\n",
        "if x:\n    y = 1\n  \\\n  z = 1\n",
        "if x:\n\tpass\n\t\\\npass\n",
    };

    try versioned_expect(held, .py38, &.{ .accepted = &accepted_38, .rejected = &rejected_38 });
    try versioned_expect(held, .py39, &.{ .accepted = &accepted_39, .rejected = &rejected_39 });
    try versioned_expect(held, .py310, &.{ .accepted = &accepted_310, .rejected = &rejected_310 });
    try versioned_expect(held, .py314, &.{ .accepted = &accepted_310, .rejected = &rejected_310 });
}

test "a number directly followed by as, async, or from fails from 3.10" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const allowed = [_][]const u8{
        "1and 2\n",
        "1if 1else 2\n",
        "[x for x in [1]if 1for y in [2]]\n",
        "1in x\n",
        "1is x\n",
        "1not in x\n",
        "1or 2\n",
        "0x1or 2\n",
        ".5in x\n",
        "1..real\n",
        "with 1\\\nas y: pass\n",
    };

    const refused_310 = [_][]const u8{
        "with 1as y: pass\n",
        "raise 1from e\n",
        "try: pass\nexcept 1as e: pass\n",
        "with 1 as y, 2as z: pass\n",
        "async def f(): return [1async for x in y]\n",
        "with 0as y: pass\n",
        "with .5as y: pass\n",
        "with 1.as y: pass\n",
        "with 1.0as y: pass\n",
        "with 1e5as y: pass\n",
        "with 1_0as y: pass\n",
        "with 1jas y: pass\n",
        "with 0o7as y: pass\n",
        "with 0b1as y: pass\n",
    };

    for (all_versions) |version| {
        if (version.at_least(.py310)) {
            try versioned_expect(
                held,
                version,
                &.{ .accepted = &allowed, .rejected = &refused_310 },
            );
        } else {
            try versioned_expect(held, version, &.{ .accepted = &allowed });
            try versioned_expect(held, version, &.{ .accepted = &refused_310 });
        }
    }
}

test "a doubled brace after a nested spec field escapes only from 3.12" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const pre_312_ok = [_][]const u8{
        "x = f'{x:{y}{{x}}a}'\n",
        "x = f'{x:{y}.{{x}}f}'\n",
        "x = f'{x:{y}{{1:2}}a}'\n",
        "x = f'{x:{y}{{a}}{{b}}}'\n",
    };

    const since_312_ok = [_][]const u8{
        "x = f'{x:{y}{{z}'\n",
        "x = f'{x:{y}{{}'\n",
        "x = f'{x:{y}a{{b}'\n",
        "x = f'{x!r:{y}{{z}'\n",
        "x = f'{x:{y}{z}{{w}'\n",
        "x = f'''{x:{y}{{z}'''\n",
        "x = rf'{x:{y}{{z}'\n",
    };

    for (all_versions) |version| {
        if (version.at_least(.py312)) {
            try versioned_expect(
                held,
                version,
                &.{ .accepted = &since_312_ok, .rejected = &pre_312_ok },
            );
        } else {
            try versioned_expect(
                held,
                version,
                &.{ .accepted = &pre_312_ok, .rejected = &since_312_ok },
            );
        }
    }
}

test "a last-line backslash before CRLF passes before 3.12" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const crlf_eof = [_][]const u8{
        "x = 1 \\\r\n",
        "x = 1\r\n\\\r\n",
        "x = 1;\\\r\n",
        "def f():\r\n    return 1 \\\r\n",
        "if x:\r\n    pass \\\r\n",
        "\\\r\n",
    };

    const always_bad = [_][]const u8{
        "x = 1 \\\n",
        "x = 1 \\\r",
        "x = 1 + \\\r\n",
        "x = (1 \\\r\n",
    };

    for (all_versions) |version| {
        if (version.at_least(.py312)) {
            try versioned_expect(held, version, &.{ .rejected = &crlf_eof });
        } else {
            try versioned_expect(held, version, &.{ .accepted = &crlf_eof });
        }

        try versioned_expect(held, version, &.{ .rejected = &always_bad });
    }
}

test "a vertical tab inside an f-string field is not a blank" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const rejected = [_][]const u8{
        "x = f'{\x0b1}'\n",
        "x = f'{1\x0b}'\n",
        "x = f'{1 +\x0b2}'\n",
        "x = f'{x\x0b!r}'\n",
        "x = f'{x\x0b:>3}'\n",
        "x = f'{x\x0b=}'\n",
        "x = f'{1:{\x0bx}}'\n",
        "x = f'{x!r\x0b}'\n",
        "x = f'{\\\n\x0b1}'\n",
        "x = t'{\x0b1}'\n",
    };

    const literal_text = [_][]const u8{
        "x = f'{x}\x0b'\n",
        "x = f'{x:{y}\x0b}'\n",
    };

    const debug_pre_312 = [_][]const u8{
        "x = f'{x=\x0b}'\n",
        "x = f'{x=\x0b!r}'\n",
        "x = f'{x=\x0b:>3}'\n",
    };

    for (all_versions) |version| {
        try versioned_expect(
            held,
            version,
            &.{ .accepted = &literal_text, .rejected = &rejected },
        );

        if (version.at_least(.py312)) {
            try versioned_expect(held, version, &.{ .rejected = &debug_pre_312 });
        } else {
            try versioned_expect(held, version, &.{ .accepted = &debug_pre_312 });
        }
    }
}

test "an f-string past 2^20 lexer steps is not cut off silently" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "x = f'");

    for (0..300_000) |_| try source.appendSlice(gpa, "{a}");

    try source.appendSlice(gpa, "{1 +}'\n");

    var tokens: Tokens = try .init(gpa, 1_200_000);
    defer tokens.deinit(gpa);

    try lex_module.lex_for(source.items, &tokens, .py314);

    const fields = tokens.slice();

    try std.testing.expectEqual(900_009, fields.len);
    try std.testing.expectEqual(Kind.plus, fields[fields.len - 4].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.brace_close, fields[fields.len - 3].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.f_string_end, fields[fields.len - 2].exact_kind(Kind).?);

    source.clearRetainingCapacity();
    tokens.clear();

    try source.appendSlice(gpa, "x = f'{[");

    for (0..540_000) |_| try source.appendSlice(gpa, "1,");

    try source.appendSlice(gpa, "]}{yield}'\n");

    try lex_module.lex_for(source.items, &tokens, .py314);

    const list = tokens.slice();

    try std.testing.expectEqual(1_080_012, list.len);
    try std.testing.expectEqual(Kind.yield_keyword, list[list.len - 4].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.brace_close, list[list.len - 3].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.f_string_end, list[list.len - 2].exact_kind(Kind).?);

    var small: Tokens = try .init(gpa, 1_024);
    defer small.deinit(gpa);

    try std.testing.expectError(
        error.Truncated,
        lex_module.lex_for(source.items, &small, .py314),
    );
}

test "a backslash or quote in a nested f-string field never panics" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const malformed = [_][]const u8{
        "f\"{f\"{\\'}\"}\"\n",
        "f\"{f'{\\'}'}\"\n",
        "f\"{f\"{\\\"}\"}\"\n",
        "f\"{f\"{\\(}\"}\"\n",
        "f\"{f\"{\\#}\"}\"\n",
        "f\"{x + f\"{\\'}\"}\"\n",
        "f\"{f\"{1:{\\'}}\"}\"\n",
        "t\"{t\"{\\'}\"}\"\n",
        "f\"{f'{x='}{'}'}\"\n",
        "f\"{f'{x!r'}{'}'}\"\n",
        "t\"{\"\"F'{='}{'}'}\"\n",
    };

    for (all_versions) |version| {
        try versioned_expect(held, version, &.{ .rejected = &malformed });
    }

    const pieces = [_][]const u8{
        "f\"",
        "f'",
        "t\"",
        "\"",
        "'",
        "{",
        "}",
        ":",
        "!",
        "=",
        "\\'",
        "\\\"",
        "\\#",
        "\\\n",
        "\n",
        "x",
        "r",
        "#",
    };

    var prng = std.Random.DefaultPrng.init(0x1337_5eed);
    const random = prng.random();
    var buffer: [128]u8 = undefined;

    for (0..1_000) |iteration| {
        const count = random.intRangeAtMost(u32, 1, 16);
        const head = pieces[random.intRangeLessThan(u32, 0, 3)];
        var length: usize = head.len;

        @memcpy(buffer[0..head.len], head);

        for (0..count) |_| {
            const piece = pieces[random.intRangeLessThan(u32, 0, pieces.len)];
            if (length + piece.len > buffer.len) break;

            @memcpy(buffer[length..][0..piece.len], piece);
            length += piece.len;
        }

        const version = all_versions[iteration % all_versions.len];
        _ = held.accepted(buffer[0..length], version) catch |err| switch (err) {
            error.Truncated => continue,
        };
    }
}

test "utf8 alias cookies decode comments strictly across versions" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const strict_all = [_][]const u8{
        "# coding: utf8\n# \x80\n",
        "# coding: UTF8\n# \xff\n",
        "# coding: u8\n# \x80\n",
        "# coding: cp65001\n# \x80\n",
        "# coding: utf\n# \x80\n",
    };

    const strict_315 = [_][]const u8{
        "# coding: csutf8\n# \x80\n",
        "# coding: utf8_sig\n# \x80\n",
    };

    const lax_before_314 = [_][]const u8{
        "# coding: utf-8\n# \x80\n",
        "# coding: utf_8\n# \x80\n",
        "# coding: utf-8-sig\n# \x80\n",
        "# coding: utf_8_sig\n# \x80\n",
    };

    for (all_versions) |version| {
        try versioned_expect(held, version, &.{ .rejected = &strict_all });

        for (strict_all) |source| {
            var text: Buffer = try .init(gpa, @intCast(3 * source.len + 1));
            defer text.deinit(gpa);

            try text.push(source);
            try std.testing.expectError(error.ByteUndefined, encoding.decode_for(&text, version));
        }

        if (version.at_least(.py314)) {
            try versioned_expect(held, version, &.{ .rejected = &lax_before_314 });
        } else {
            try versioned_expect(held, version, &.{ .accepted = &lax_before_314 });
        }
    }

    try versioned_expect(held, .py315, &.{ .rejected = &strict_315 });
}

test "string prefix splitting matches cpython per version" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    for (all_versions) |version| {
        const t_diag = try held.syntax_first("x = t'a'\n", version);

        if (version.at_least(.py314)) {
            try std.testing.expectEqual(SyntaxResult.none, t_diag);
            try std.testing.expect(try held.accepted("x = tr'a'\n", version));
            try std.testing.expect(try held.accepted("x = rt'a'\n", version));
        } else {
            try std.testing.expectEqual(5, t_diag.found.span.offset);
        }

        const ub_diag = (try held.syntax_first("x = ub'a'\n", version)).found;
        const bru_diag = (try held.syntax_first("x = bru'a'\n", version)).found;
        const bb_diag = (try held.syntax_first("x = bb'a'\n", version)).found;

        if (version.at_least(.py314)) {
            try std.testing.expectEqual(Span{ .offset = 4, .length = 2 }, ub_diag.span);
            try std.testing.expectEqual(Span{ .offset = 4, .length = 3 }, bru_diag.span);
        } else {
            try std.testing.expectEqual(6, ub_diag.span.offset);
            try std.testing.expectEqual(7, bru_diag.span.offset);
        }

        try std.testing.expectEqual(6, bb_diag.span.offset);
    }
}

test "non-utf8 source from 3.14 reports at the bad byte offset" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const comment_after_error = "x = 1 2\n# \xff\n";

    for (all_versions) |version| {
        const diag = (try held.syntax_first(comment_after_error, version)).found;

        if (version.at_least(.py314)) {
            try std.testing.expectEqual(Diagnostic.Kind.invalid_utf8_byte, diag.kind);
            try std.testing.expectEqual(Span{ .offset = 10, .length = 0 }, diag.span);
        } else {
            try std.testing.expectEqual(6, diag.span.offset);
        }
    }

    const strict_diag = (try held.syntax_first("# coding: utf8\n# \xff\n", .py310)).found;

    try std.testing.expectEqual(Diagnostic.Kind.invalid_utf8_byte, strict_diag.kind);
    try std.testing.expectEqual(Span{ .offset = 17, .length = 0 }, strict_diag.span);

    const non_utf8_cases = [_]struct { offset: u32, source: []const u8 }{
        .{ .offset = 5, .source = "x = \"\xe9\"\n" },
        .{ .offset = 2, .source = "# \xe9\nx = 1\n" },
        .{ .offset = 3, .source = "\"\"\"\xe9\"\"\"\n" },
        .{ .offset = 21, .source = "# coding: utf-8\nx = \"\xe9\"\n" },
    };

    for (non_utf8_cases) |case| {
        for ([_]PythonVersion{ .py314, .py315 }) |version| {
            const diag = (try held.syntax_first(case.source, version)).found;
            var diags = [1]Diagnostic{diag};

            lex_module.annotate_diagnostics(
                case.source,
                held.tokens.slice(),
                held.raw.const_slice(),
                &diags,
                version,
            );

            const reason = lex_module.MalformedReason.of_u8(diags[0].detail).?;
            var buffer: [128]u8 = undefined;
            var writer: std.Io.Writer = .fixed(&buffer);

            try lex_module.diagnostic_write(reason, diags[0], case.source, &writer);
            try std.testing.expectEqual(Diagnostic.Kind.invalid_utf8_byte, diag.kind);
            try std.testing.expectEqual(Span{ .offset = case.offset, .length = 0 }, diag.span);
            try std.testing.expectEqualStrings(
                "Non-UTF-8 code starting with '\\xe9'",
                writer.buffered(),
            );
        }
    }
}

test "unclosed named unicode escape in an f-string never opens a field" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const source = "x = f'\\N{abc'\n";

    for (all_versions) |version| {
        const diag = (try held.syntax_first(source, version)).found;
        const expected: u32 = if (version == .py38)
            4
        else if (version.at_least(.py312))
            12
        else
            13;

        const has_brace = std.mem.findScalar(Kind, held.raw.const_slice(), .brace_open) != null;

        try std.testing.expectEqual(expected, diag.span.offset);
        try std.testing.expect(!has_brace);
    }

    const raw_source = "x = rf'\\N{abc'\n";

    try std.testing.expect(!try held.accepted(raw_source, .py312));

    const raw_has_brace = std.mem.findScalar(Kind, held.raw.const_slice(), .brace_open) != null;

    try std.testing.expect(raw_has_brace);
}

test "invalid utf-8 in names and strings matches cpython positions per version" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const ident = "a\xffb = 1\n";
    const string_literal = "x = 'a\xffb'\n";

    try std.testing.expectEqual(2, (try held.syntax_first(ident, .py38)).found.span.offset);
    try std.testing.expectEqual(2, (try held.syntax_first(ident, .py39)).found.span.offset);
    try std.testing.expectEqual(2, (try held.syntax_first(ident, .py310)).found.span.offset);
    try std.testing.expectEqual(1, (try held.syntax_first(ident, .py311)).found.span.offset);
    try std.testing.expectEqual(1, (try held.syntax_first(ident, .py313)).found.span.offset);
    try std.testing.expectEqual(1, (try held.syntax_first(ident, .py314)).found.span.offset);

    try std.testing.expectEqual(
        4,
        (try held.syntax_first(string_literal, .py38)).found.span.offset,
    );
    try std.testing.expectEqual(
        9,
        (try held.syntax_first(string_literal, .py39)).found.span.offset,
    );
    try std.testing.expectEqual(
        9,
        (try held.syntax_first(string_literal, .py310)).found.span.offset,
    );
    try std.testing.expectEqual(
        7,
        (try held.syntax_first(string_literal, .py311)).found.span.offset,
    );
    try std.testing.expectEqual(
        5,
        (try held.syntax_first("x = '\xff'\n", .py311)).found.span.offset,
    );
    try std.testing.expectEqual(
        8,
        (try held.syntax_first("x = 'ab\xff\xffcd'\n", .py311)).found.span.offset,
    );
    try std.testing.expectEqual(
        4,
        (try held.syntax_first(string_literal, .py312)).found.span.offset,
    );
    try std.testing.expectEqual(
        4,
        (try held.syntax_first(string_literal, .py313)).found.span.offset,
    );
    try std.testing.expectEqual(
        6,
        (try held.syntax_first(string_literal, .py314)).found.span.offset,
    );
}

test "invalid utf-8 in multiline strings and bytes matches cpython per version" {
    const gpa = std.testing.allocator;
    const held = try Versioned.create(gpa);
    defer held.destroy(gpa);

    const triple = "\"\"\"\n\xb1\"\"\"\n";
    const bytes = "b'''\n\xb1'''\n";
    const assigned = "x = \"\"\"a\n\xb1\"\"\"\n";

    try std.testing.expectEqual(0, (try held.syntax_first(triple, .py38)).found.span.offset);
    try std.testing.expectEqual(8, (try held.syntax_first(triple, .py39)).found.span.offset);
    try std.testing.expectEqual(8, (try held.syntax_first(triple, .py310)).found.span.offset);
    try std.testing.expectEqual(8, (try held.syntax_first(triple, .py311)).found.span.offset);
    try std.testing.expectEqual(0, (try held.syntax_first(triple, .py312)).found.span.offset);
    try std.testing.expectEqual(0, (try held.syntax_first(triple, .py313)).found.span.offset);
    try std.testing.expectEqual(4, (try held.syntax_first(triple, .py314)).found.span.offset);
    try std.testing.expectEqual(4, (try held.syntax_first(triple, .py315)).found.span.offset);

    try std.testing.expectEqual(0, (try held.syntax_first(bytes, .py38)).found.span.offset);
    try std.testing.expectEqual(9, (try held.syntax_first(bytes, .py39)).found.span.offset);
    try std.testing.expectEqual(9, (try held.syntax_first(bytes, .py310)).found.span.offset);
    try std.testing.expectEqual(0, (try held.syntax_first(bytes, .py311)).found.span.offset);
    try std.testing.expectEqual(0, (try held.syntax_first(bytes, .py312)).found.span.offset);
    try std.testing.expectEqual(5, (try held.syntax_first(bytes, .py314)).found.span.offset);

    try std.testing.expectEqual(4, (try held.syntax_first(assigned, .py38)).found.span.offset);
    try std.testing.expectEqual(13, (try held.syntax_first(assigned, .py310)).found.span.offset);
    try std.testing.expectEqual(13, (try held.syntax_first(assigned, .py311)).found.span.offset);
    try std.testing.expectEqual(4, (try held.syntax_first(assigned, .py312)).found.span.offset);
    try std.testing.expectEqual(9, (try held.syntax_first(assigned, .py314)).found.span.offset);

    const Case = struct {
        expected: u32,
        source: []const u8,
        version: PythonVersion,
    };

    const cases = [_]Case{
        .{ .expected = 10, .source = "\"\"\"\n\n\xb1\n\"\"\"\n", .version = .py311 },
        .{ .expected = 5, .source = "\"\"\"\xb1\"\"\"\n", .version = .py311 },
        .{ .expected = 9, .source = "\"\"\"a\xb1\n\"\"\"\n", .version = .py311 },
        .{ .expected = 20, .source = "\"\"\"\n\xb1\nline3\nline4\"\"\"\n", .version = .py311 },
        .{
            .expected = 22,
            .source = "\"\"\"\r\n\r\n\r\n\r\n\xb1\r\n12345\"\"\"\r\n",
            .version = .py311,
        },
        .{ .expected = 0, .source = "\"\"\"\n\xb1\n", .version = .py311 },
        .{ .expected = 5, .source = "b\"a\" b\"\xb1\"\n", .version = .py38 },
        .{ .expected = 5, .source = "b\"a\" b\"\xb1\"\n", .version = .py311 },
    };

    for (cases) |case| {
        const found = (try held.syntax_first(case.source, case.version)).found;

        try std.testing.expectEqual(case.expected, found.span.offset);
    }
}

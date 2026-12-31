const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const EventsType = @import("../../syntax.zig").tree.EventsType;
const Index = @import("../../text.zig").line_index.LineIndex;
const Kind = @import("../../syntax.zig").python.Kind;
const Parser = @import("../../syntax.zig").python.parse.Parser;
const PythonVersion = @import("../../syntax.zig").python.stdlib.PythonVersion;
const Structure = @import("../../syntax.zig").tree.Structure;
const Style = @import("../../syntax.zig").python.style.Style;
const Tokens = @import("../../syntax.zig").Tokens;
const TreeType = @import("../../syntax.zig").tree.TreeType;
const raw_of = @import("../../syntax.zig").raw.raw_of;
const imports = @import("imports.zig");
const lex = @import("../../syntax.zig").python.lex.lex;
const style = @import("../../syntax.zig").python.style;
const Block = imports.Block;
const Events = EventsType(Kind);
const Parsed = imports.Parsed;
const Tree = TreeType(Kind);

const Fixture = struct {
    blocks: ArrayType(Block),
    events: Events,
    index: Index,
    out: Buffer,
    parser: Parser,
    raw: ArrayType(Kind),
    source: []const u8,
    style: Style,
    tokens: Tokens,
    tree: Tree,

    fn create(gpa: std.mem.Allocator, source: []const u8) !*Fixture {
        assert(source.len <= std.math.maxInt(u32));

        const fixture = try gpa.create(Fixture);
        errdefer gpa.destroy(fixture);

        fixture.blocks = try .init(gpa, block_count_max);
        errdefer fixture.blocks.deinit(gpa);

        try fixture.events.init(gpa, event_count_max);
        errdefer fixture.events.deinit(gpa);

        fixture.index = try .init(gpa, line_count_max);
        errdefer fixture.index.deinit(gpa);

        fixture.out = try .init(gpa, out_capacity_max);
        errdefer fixture.out.deinit(gpa);

        fixture.raw = try .init(gpa, token_count_max);
        errdefer fixture.raw.deinit(gpa);

        fixture.tokens = try .init(gpa, token_count_max);
        errdefer fixture.tokens.deinit(gpa);

        fixture.tree = try .init(gpa, .{
            .diagnostic_count_max = diagnostic_count_max,
            .node_count_max = node_count_max,
        });

        errdefer fixture.tree.deinit(gpa);

        fixture.source = source;

        try fixture.build();

        return fixture;
    }

    fn destroy(fixture: *Fixture, gpa: std.mem.Allocator) void {
        fixture.tree.deinit(gpa);
        fixture.tokens.deinit(gpa);
        fixture.raw.deinit(gpa);
        fixture.out.deinit(gpa);
        fixture.index.deinit(gpa);
        fixture.events.deinit(gpa);
        fixture.blocks.deinit(gpa);
        gpa.destroy(fixture);
    }

    fn build(fixture: *Fixture) !void {
        try lex(fixture.source, &fixture.tokens);
        try raw_of(Kind, fixture.tokens.slice(), &fixture.raw);

        const structure = fixture.parser.build(
            fixture.source,
            fixture.tokens.slice(),
            fixture.raw.const_slice(),
            &fixture.events,
            &fixture.tree,
        );

        try std.testing.expectEqual(Structure.complete, structure);
        try fixture.index.build(fixture.source);

        const parsed_file = fixture.parsed();

        try imports.blocks(&parsed_file, &fixture.blocks);

        fixture.style = style.detect(fixture.source, fixture.tokens.slice());
    }

    fn parsed(fixture: *const Fixture) Parsed {
        return .{
            .index = &fixture.index,
            .source = fixture.source,
            .tokens = fixture.tokens.slice(),
            .tree = &fixture.tree,
        };
    }

    fn file_sorted(fixture: *Fixture, gpa: std.mem.Allocator) ![]u8 {
        assert(fixture.source.len <= std.math.maxInt(u32));

        const options: imports.Options = .{ .style = fixture.style };
        var held: std.ArrayList(u8) = .empty;
        errdefer held.deinit(gpa);

        var position: u32 = 0;

        for (0..fixture.blocks.count()) |index| {
            const span = fixture.blocks.get(@intCast(index)).span;
            const rendered = fixture.sorted_with(@intCast(index), &options, &fixture.out);

            assert(span.offset >= position);

            try held.appendSlice(gpa, fixture.source[position..span.offset]);
            try held.appendSlice(gpa, rendered orelse return error.TestUnexpectedResult);

            position = span.end();
        }

        try held.appendSlice(gpa, fixture.source[position..]);

        return held.toOwnedSlice(gpa);
    }

    fn sorted_with(
        fixture: *const Fixture,
        position: u32,
        options: *const imports.Options,
        out: *Buffer,
    ) ?[]const u8 {
        assert(position < fixture.blocks.count());

        const block = fixture.blocks.get(position);
        const parsed_file = fixture.parsed();

        const sorted_block = imports.sort(
            &parsed_file,
            &block,
            options,
            out,
        );

        sorted_block catch |err| switch (err) {
            error.Overflow, error.Refused => return null,
        };

        return out.const_slice();
    }

    fn sorted_into(
        fixture: *const Fixture,
        position: u32,
        modules_first_party: []const []const u8,
        out: *Buffer,
    ) ?[]const u8 {
        assert(position < fixture.blocks.count());
        assert(modules_first_party.len <= std.math.maxInt(u32));

        const options: imports.Options = .{
            .line_width = line_width,
            .modules_first_party = modules_first_party,
            .style = fixture.style,
        };

        return fixture.sorted_with(position, &options, out);
    }

    fn sorted(fixture: *Fixture) ?[]const u8 {
        assert(fixture.blocks.count() == 1);

        return fixture.sorted_into(0, &.{}, &fixture.out);
    }
};

const block_count_max: u32 = 1 << 8;
const diagnostic_count_max: u32 = 1 << 8;
const event_count_max: u32 = 1 << 16;
const line_count_max: u32 = 1 << 12;
const line_width: u32 = 88;
const node_count_max: u32 = 1 << 14;
const out_capacity_max: u32 = 1 << 14;
const token_count_max: u32 = 1 << 14;

const SortCase = struct {
    expected: []const u8,
    source: []const u8,
};

fn expect_sorted(case: *const SortCase) !void {
    assert(case.source.len <= std.math.maxInt(u32));

    const fixture = try Fixture.create(std.testing.allocator, case.source);
    defer fixture.destroy(std.testing.allocator);

    const held = fixture.sorted() orelse return error.TestUnexpectedResult;

    try std.testing.expectEqualStrings(case.expected, held);
}

fn expect_sorted_idempotent(case: *const SortCase) !void {
    assert(case.source.len <= std.math.maxInt(u32));
    assert(case.expected.len <= std.math.maxInt(u32));

    try expect_sorted(case);

    const again: SortCase = .{ .expected = case.expected, .source = case.expected };

    try expect_full_sorted(&again);
}

fn expect_full_sorted(case: *const SortCase) !void {
    assert(case.source.len <= std.math.maxInt(u32));
    assert(case.expected.len <= std.math.maxInt(u32));

    const fixture = try Fixture.create(std.testing.allocator, case.source);
    defer fixture.destroy(std.testing.allocator);

    const rendered = fixture.sorted() orelse return error.TestUnexpectedResult;
    const block = fixture.blocks.get(0);

    const full = try std.mem.concat(std.testing.allocator, u8, &.{
        case.source[0..block.span.offset],
        rendered,
        case.source[block.span.end()..],
    });

    defer std.testing.allocator.free(full);

    try std.testing.expectEqualStrings(case.expected, full);
}

fn expect_full_sorted_idempotent(case: *const SortCase) !void {
    assert(case.source.len <= std.math.maxInt(u32));
    assert(case.expected.len <= std.math.maxInt(u32));

    try expect_full_sorted(case);

    const again: SortCase = .{ .expected = case.expected, .source = case.expected };

    try expect_full_sorted(&again);
}

fn expect_refused(source: []const u8) !void {
    assert(source.len <= std.math.maxInt(u32));

    const fixture = try Fixture.create(std.testing.allocator, source);
    defer fixture.destroy(std.testing.allocator);

    try std.testing.expect(fixture.sorted() == null);
}

fn expect_rendered(expected: []const u8, held: ?[]const u8) !void {
    if (held == null) return error.TestUnexpectedResult;

    const rendered = held.?;

    try std.testing.expectEqualStrings(expected, rendered);
}

test "a mixed block sorts into sections with a blank line between them" {
    try expect_sorted(&.{
        .source = "import requests\nimport os\nfrom collections import OrderedDict\nimport sys" ++
            "\nfrom mypkg import thing\n",
        .expected = "import os\nimport sys\nfrom collections import OrderedDict\n" ++
            "\nimport requests\nfrom mypkg import thing\n",
    });
}

test "a plain import of several modules splits into one statement each" {
    try expect_sorted(&.{
        .source = "import os, sys, collections\n",
        .expected = "import collections\nimport os\nimport sys\n",
    });
}

test "a from statement past the line width wraps one name a line" {
    try expect_sorted(&.{
        .source = "from collections import OrderedDict, defaultdict, namedtuple, Counter, " ++
            "deque, ChainMap, UserDict\n",
        .expected = "from collections import (\n" ++
            "    ChainMap,\n" ++
            "    Counter,\n" ++
            "    OrderedDict,\n" ++
            "    UserDict,\n" ++
            "    defaultdict,\n" ++
            "    deque,\n" ++
            "    namedtuple,\n" ++
            ")\n",
    });
}

test "a magic trailing comma keeps a short statement exploded" {
    try expect_sorted(&.{
        .source = "from a import (\n    b,\n)\n",
        .expected = "from a import (\n    b,\n)\n",
    });
}

test "a parenthesis closed without a comma collapses onto one line" {
    try expect_sorted(&.{
        .source = "from a import (\n    c,\n    b\n)\n",
        .expected = "from a import b, c\n",
    });
}

test "a magic trailing comma carries through a merge and stays off the alias" {
    try expect_sorted(&.{
        .source = "from a import x as y, b\nfrom a import (\n    z,\n)\n",
        .expected = "from a import (\n    b,\n    z,\n)\nfrom a import x as y\n",
    });
}

test "a magic trailing comma on a statement with an alias keeps only multi plain exploded" {
    try expect_sorted(&.{
        .source = "from a import (B, a, c as d,)\n",
        .expected = "from a import (\n    B,\n    a,\n)\nfrom a import c as d\n",
    });

    try expect_sorted(&.{
        .source = "from pandas._libs import (\n    lib,\n    missing as libmissing,\n)\n",
        .expected = "from pandas._libs import lib\n" ++
            "from pandas._libs import missing as libmissing\n",
    });

    try expect_sorted(&.{
        .source = "from a import (\n    b as c,\n)\n",
        .expected = "from a import (\n    b as c,\n)\n",
    });

    try expect_sorted(&.{
        .source = "from a import (\n    a as x,\n    b as y,\n)\n",
        .expected = "from a import a as x\nfrom a import b as y\n",
    });

    try expect_sorted(&.{
        .source = "from a import (\n    b,\n    c as d,\n)\nfrom a import e\n",
        .expected = "from a import b, e\nfrom a import c as d\n",
    });

    try expect_sorted(&.{
        .source = "from a import (\n    b,\n    b,\n)\n",
        .expected = "from a import (\n    b,\n)\n",
    });

    try expect_sorted(&.{
        .source = "from a import (\n    b,\n    b,\n    c as d,\n)\n",
        .expected = "from a import b\nfrom a import c as d\n",
    });
}

test "a wrapped statement indents with the file s own bytes" {
    try expect_sorted(&.{
        .source = "from a import (\n    c,\n    b,\n)\n\n\ndef f():\n  \treturn 1\n",
        .expected = "from a import (\n  \tb,\n  \tc,\n)\n\n\n",
    });
}

test "an aliased name orders with plain names by its member" {
    try expect_sorted(&.{
        .source = "from collections import OrderedDict as OD, defaultdict, Counter\n",
        .expected = "from collections import Counter, defaultdict\n" ++
            "from collections import OrderedDict as OD\n",
    });

    try expect_sorted(&.{
        .source = "from django.utils.translation import gettext as _\n" ++
            "from django.utils.translation import gettext_lazy\n",
        .expected = "from django.utils.translation import gettext as _\n" ++
            "from django.utils.translation import gettext_lazy\n",
    });

    try expect_sorted(&.{
        .source = "from a import c\nfrom a import b as b\n",
        .expected = "from a import b as b\nfrom a import c\n",
    });

    try expect_sorted(&.{
        .source = "from m import a as x, b, c as y, d\n",
        .expected = "from m import a as x\nfrom m import b, d\nfrom m import c as y\n",
    });

    try expect_sorted(&.{
        .source = "from m import a as x\nfrom m import a, c\n",
        .expected = "from m import a, c\nfrom m import a as x\n",
    });

    try expect_sorted(&.{
        .source = "from m import a, B as X\n",
        .expected = "from m import B as X\nfrom m import a\n",
    });

    try expect_sorted(&.{
        .source = "from m import a as x10\nfrom m import a as x9\n",
        .expected = "from m import a as x9\nfrom m import a as x10\n",
    });
}

test "an aliased module keeps its alias" {
    try expect_sorted(&.{
        .source = "import numpy as np\nimport os\nfrom collections import OrderedDict as OD\n",
        .expected = "import os\nfrom collections import OrderedDict as OD\n\nimport numpy as np\n",
    });
}

test "a deeper relative import stands above a shallower one" {
    try expect_sorted(&.{
        .source = "from . import a\nfrom .. import b\nfrom ...pkg import c\nfrom .mod import d\n",
        .expected = "from ...pkg import c\nfrom .. import b\nfrom . import a\nfrom .mod import d\n",
    });
}

test "a relative import sorts below every absolute one" {
    try expect_sorted(&.{
        .source = "from . import sibling\nfrom ..pkg import thing\nimport os\n",
        .expected = "import os\n\nfrom ..pkg import thing\nfrom . import sibling\n",
    });
}

test "a module name sorts without regard to case" {
    try expect_sorted(&.{
        .source = "import Zebra\nimport apple\nimport Beta\n",
        .expected = "import apple\nimport Beta\nimport Zebra\n",
    });
}

test "a module name differing only in case sorts uppercase first" {
    try expect_sorted(&.{
        .source = "import ab\nimport AB\n",
        .expected = "import AB\nimport ab\n",
    });
}

test "a module name holding a number sorts in natural order" {
    try expect_sorted(&.{
        .source = "import a10\nimport a9\n",
        .expected = "import a9\nimport a10\n",
    });
}

test "a digit run opening on a zero sorts digit by digit" {
    try expect_sorted(&.{
        .source = "import a10\nimport a9\nimport a1\nimport a010\nimport a01\nimport a001\n" ++
            "import a0\nimport a00\n",
        .expected = "import a0\n" ++
            "import a00\n" ++
            "import a001\n" ++
            "import a01\n" ++
            "import a010\n" ++
            "import a1\n" ++
            "import a9\n" ++
            "import a10\n",
    });
}

test "an imported name sorts constants then classes then the rest" {
    try expect_sorted(&.{
        .source = "from m import A, A_B, CONST1, _X, X1, Ab1, a, _, __\n",
        .expected = "from m import _X, A_B, CONST1, X1, A, Ab1, _, __, a\n",
    });
}

test "an imported name list already in type order is left as it stands" {
    try expect_sorted(&.{
        .source = "from collections import ZEBRA, Apple, beta\n",
        .expected = "from collections import ZEBRA, Apple, beta\n",
    });
}

test "a repeated import is written once" {
    try expect_sorted(&.{ .source = "import os\nimport os\n", .expected = "import os\n" });
}

test "two statements over one module merge into one" {
    try expect_sorted(&.{
        .source = "from collections import b\nfrom collections import a\n",
        .expected = "from collections import a, b\n",
    });
}

test "a plain import stands above a from over the same module" {
    try expect_sorted(&.{
        .source = "from a import x\nimport a\n",
        .expected = "import a\nfrom a import x\n",
    });
}

test "a first party module sorts below every third party one" {
    const fixture = try Fixture.create(std.testing.allocator, "import requests\nimport mypkg\n");
    defer fixture.destroy(std.testing.allocator);

    var out: Buffer = try .init(std.testing.allocator, 1 << 12);
    defer out.deinit(std.testing.allocator);

    const modules_first_party: []const []const u8 = &.{"mypkg"};

    try expect_rendered(
        "import requests\n\nimport mypkg\n",
        fixture.sorted_into(0, modules_first_party, &out),
    );
}

test "a future import sorts above every other section" {
    try expect_sorted(&.{
        .source = "import os\nfrom __future__ import annotations\n",
        .expected = "from __future__ import annotations\n\nimport os\n",
    });
}

test "a carriage return line feed file sorts with its own ending" {
    try expect_sorted(&.{
        .source = "import sys\r\nimport os\r\n",
        .expected = "import os\r\nimport sys\r\n",
    });
}

test "a block holding an own line comment moves it with its import" {
    try expect_sorted_idempotent(&.{
        .source = "import os\n# a comment\nimport sys\n",
        .expected = "import os\n\n# a comment\nimport sys\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import c\n# about b\nimport b\nimport a\n",
        .expected = "import a\n\n# about b\nimport b\nimport c\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import c\n# line 1\n# line 2\nimport b\nimport a\n",
        .expected = "import a\n\n# line 1\n# line 2\nimport b\nimport c\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import c\n\n# about b\n\nimport b\nimport a\n",
        .expected = "import a\n\n# about b\nimport b\nimport c\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import c\n# about a\nimport a\nimport b\n",
        .expected = "# about a\nimport a\nimport b\nimport c\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import req\n# about os\nimport os\nimport sys\n",
        .expected = "# about os\nimport os\nimport sys\n\nimport req\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import os\nimport z\n# about a\nimport a\n",
        .expected = "import os\n\n# about a\nimport a\nimport z\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import z\n# about b\nimport b\n# about c\nimport c\nimport a\n",
        .expected = "import a\n\n# about b\nimport b\n\n# about c\nimport c\nimport z\n",
    });
}

test "a plain import keeps its inline and leading comments across splits and merges" {
    try expect_sorted_idempotent(&.{
        .source = "import b  # keep b\nimport a\n",
        .expected = "import a\nimport b  # keep b\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import b # one\nimport c    # four\nimport a#none\n",
        .expected = "import a  #none\nimport b  # one\nimport c  # four\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import c, b, a  # multi\n",
        .expected = "import a\nimport b\nimport c  # multi\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import a  # c1\nimport a  # c2\n",
        .expected = "import a  # c1  # c2\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import a as x  # c1\nimport a as x  # c2\n",
        .expected = "import a as x  # c1  # c2\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import x\n# c1\nimport a\n# c2\nimport a\n",
        .expected = "# c1\n# c2\nimport a\nimport x\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import z\n# lead cb\nimport c, b\nimport a\n",
        .expected = "import a\nimport b\n\n# lead cb\nimport c\nimport z\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import c\n# lead b\nimport b  # trail b\nimport a\n",
        .expected = "import a\n\n# lead b\nimport b  # trail b\nimport c\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import b\n  # indented\nimport a\n",
        .expected = "# indented\nimport a\nimport b\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import b; import a  # c\n",
        .expected = "import a\nimport b  # c\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import c\r\n# about b\r\nimport b  # trail\r\nimport a\r\n",
        .expected = "import a\r\n\r\n# about b\r\nimport b  # trail\r\nimport c\r\n",
    });
}

test "a star import sorts ahead of other members of its module" {
    try expect_sorted_idempotent(&.{
        .source = "from os import *\nimport sys\n",
        .expected = "import sys\nfrom os import *\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from b import *\nimport a\n",
        .expected = "import a\nfrom b import *\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from b import A, B_C, a, _x\nfrom b import *\n",
        .expected = "from b import *\nfrom b import B_C, A, _x, a\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from b import b, a as x\nfrom b import *\n",
        .expected = "from b import *\nfrom b import a as x\nfrom b import b\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from b import *\nfrom b import *\n",
        .expected = "from b import *\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from . import *\nfrom .. import *\nfrom .a import *\nfrom ..b import *\n",
        .expected = "from .. import *\nfrom ..b import *\nfrom . import *\nfrom .a import *\n",
    });

    const a80: [80]u8 = @splat('a');
    const long_star = "from " ++ a80 ++ " import *\n";

    try expect_sorted_idempotent(&.{
        .source = long_star,
        .expected = long_star,
    });

    try expect_sorted_idempotent(&.{
        .source = "import z\n# l1\nfrom m import *  # t1\n# l2\nfrom m import *  # t2\n" ++
            "# about a\nfrom m import a  # ta\n",
        .expected = "import z\n\n# l1\n# l2\nfrom m import *  # t1  # t2\n\n" ++
            "# about a\nfrom m import a  # ta\n",
    });
}

test "a from import keeps leading and trailing comments through merges" {
    try expect_sorted_idempotent(&.{
        .source = "from m import b  # c1\nfrom m import a  # c2\n",
        .expected = "from m import (\n    a,  # c2\n    b,  # c1\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import b  # c1\nfrom m import a\n",
        .expected = "from m import (\n    a,\n    b,  # c1\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import c, d  # cd\nfrom m import a\n",
        .expected = "from m import a, c, d  # cd\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import c, d  # cd\nfrom m import a, b  # ab\n",
        .expected = "from m import a, b, c, d  # cd  # ab\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import a  # c1\nfrom m import a  # c2\n",
        .expected = "from m import a  # c1  # c2\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import z\n# first\nfrom m import c\n# second\nfrom m import a\n" ++
            "# third\nfrom m import b\n",
        .expected = "import z\n\n# first\n# second\n# third\nfrom m import a, b, c\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import z\n# lead\nfrom m import b, a as x, c\n",
        .expected = "import z\nfrom m import a as x\n\n# lead\nfrom m import b, c\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import z\n# lead\nfrom m import a as x, b, c\n",
        .expected = "import z\n\n# lead\nfrom m import a as x\nfrom m import b, c\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import b, c, a as x  # trail\n",
        .expected = "from m import a as x\nfrom m import b, c  # trail\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import a as x, b, c  # trail\n",
        .expected = "from m import a as x  # trail\nfrom m import b, c\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import \\\n    b, \\\n    a  # trail\n",
        .expected = "from m import (\n    a,  # trail\n    b,\n)\n",
    });
}

test "a parenthesized from import attaches member open close and dangling comments" {
    try expect_sorted_idempotent(&.{
        .source = "from m import (\n    b,  # about b\n    a,  # about a\n)\n",
        .expected = "from m import (\n    a,  # about a\n    b,  # about b\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (\n    b,  # about b\n    a\n)\n",
        .expected = "from m import (\n    a,\n    b,  # about b\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (\n    # about b\n    b,\n    a,\n)\n",
        .expected = "from m import (\n    a,\n    # about b\n    b,\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (  # open\n    b,\n    a,\n)  # close\n",
        .expected = "from m import (  # open\n    a,\n    b,\n)  # close\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (  # open\n    b,\n    a\n)  # close\n",
        .expected = "from m import a, b  # open  # close\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (\n    a,\n    c,\n    b,\n    # dangling\n)\n",
        .expected = "from m import (\n    a,\n    b,\n    # dangling\n    c,\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (\n    b,\n    # d1\n)\nfrom m import (\n    a,\n    # d2\n)\n",
        .expected = "from m import (\n    a,\n    # d2\n    b,\n    # d1\n)\n",
    });
}

test "a single member parenthesized import preserves all comment positions" {
    try expect_sorted_idempotent(&.{
        .source = "from m import (  # open\n    # own\n    a,  # inl\n    # dang\n)  # close\n",
        .expected = "from m import (  # open\n    # own\n    a,  # inl\n    # dang\n)  # close\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (  # open\n    # own\n    a  # inl\n    # dang\n)  # close\n",
        .expected = "from m import a  # open  # own  # inl  # dang  # close\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (\n    b  # c1\n    as y,\n    a,\n)\n",
        .expected = "from m import a\nfrom m import b as y  # c1\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (\n    d,\n    b, a, c  # trail\n)\n",
        .expected = "from m import (\n    a,\n    b,  # trail\n    c,\n    d,\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (a,)  # trail\n",
        .expected = "from m import (\n    a,  # trail\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (b, a,)  # trail\n",
        .expected = "from m import (  # trail\n    a,\n    b,\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from m import (\n    # o1\n    a,  # i1\n)\n" ++
            "from m import (\n    # o2\n    a,  # i2\n)\n",
        .expected = "from m import (\n    # o1\n    # o2\n    a,  # i1  # i2\n)\n",
    });
}

test "a comment width contributes to wrapping a from import" {
    const b60: [60]u8 = @splat('b');
    const b63: [63]u8 = @splat('b');

    try expect_sorted_idempotent(&.{
        .source = "from a import " ++ b60 ++ ", c  # xxxxxxx\n",
        .expected = "from a import " ++ b60 ++ ", c  # xxxxxxx\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from a import " ++ b60 ++ ", c  # xxxxxxxx\n",
        .expected = "from a import (  # xxxxxxxx\n    " ++ b60 ++ ",\n    c,\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from a import " ++ b63 ++ "  # xxxxxxx\n",
        .expected = "from a import " ++ b63 ++ "  # xxxxxxx\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from a import " ++ b63 ++ "  # xxxxxxxx\n",
        .expected = "from a import (\n    " ++ b63 ++ ",  # xxxxxxxx\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from a import (\n    # xxxxxxxx\n    " ++ b63 ++ "\n)\n",
        .expected = "from a import (\n    # xxxxxxxx\n    " ++ b63 ++ ",\n)\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "from a import (\n    " ++ b63 ++ "\n)  # xxxxxxxx\n",
        .expected = "from a import (\n    " ++ b63 ++ ",\n)  # xxxxxxxx\n",
    });
}

test "a comment outside the block stays in place and future or eof comments sort" {
    try expect_full_sorted_idempotent(&.{
        .source = "# file header\nimport b\n# about a\nimport a\n",
        .expected = "# file header\n# about a\nimport a\nimport b\n",
    });

    try expect_full_sorted_idempotent(&.{
        .source = "import b\nimport a  # trail\ndef f():\n    pass\n",
        .expected = "import a  # trail\nimport b\n\n\ndef f():\n    pass\n",
    });

    try expect_full_sorted_idempotent(&.{
        .source = "import b\nimport a  # trail",
        .expected = "import a  # trail\nimport b\n",
    });

    try expect_sorted_idempotent(&.{
        .source = "import os\n# about future\nfrom __future__ import generator_stop  # stop\n" ++
            "from __future__ import annotations\n",
        .expected = "# about future\nfrom __future__ import (\n    annotations,\n" ++
            "    generator_stop,  # stop\n)\n\nimport os\n",
    });

    try expect_refused("import b\nimport a;\n");
    try expect_refused("import b\nimport a;  # comment\n");
}

test "a block past the comment count is refused" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "import b\n");

    for (0..513) |position| {
        try source.print(gpa, "# c{d}\n", .{position});
    }

    try source.appendSlice(gpa, "import a\n");
    try expect_refused(source.items);
}

test "a block whose first import follows a statement on its line is refused" {
    const fixture = try Fixture.create(std.testing.allocator, "x = 1; import sys\nimport os\n");
    defer fixture.destroy(std.testing.allocator);

    try std.testing.expectEqual(1, fixture.blocks.count());
    try std.testing.expect(fixture.sorted() == null);
}

test "a block whose last import precedes a statement on its line is refused" {
    const fixture = try Fixture.create(std.testing.allocator, "import sys\nimport os; x = 1\n");
    defer fixture.destroy(std.testing.allocator);

    try std.testing.expectEqual(1, fixture.blocks.count());
    try std.testing.expect(fixture.sorted() == null);
}

test "a block past the import count is refused" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "from m import ");

    for (0..imports.import_count_max + 1) |position| {
        if (position > 0) try source.appendSlice(gpa, ", ");

        try source.print(gpa, "n{d}", .{position});
    }

    try source.append(gpa, '\n');
    try expect_refused(source.items);
}

test "a buffer too small for the block is reported rather than cut" {
    const fixture = try Fixture.create(std.testing.allocator, "import sys\nimport os\n");
    defer fixture.destroy(std.testing.allocator);

    var out: Buffer = try .init(std.testing.allocator, 4);
    defer out.deinit(std.testing.allocator);

    try std.testing.expect(fixture.sorted_into(0, &.{}, &out) == null);
    try std.testing.expectEqual(0, out.count());
}

test "a file with no import at all reports no block" {
    const fixture = try Fixture.create(std.testing.allocator, "value = 1\n");
    defer fixture.destroy(std.testing.allocator);

    try std.testing.expectEqual(0, fixture.blocks.count());
}

test "two runs separated by a statement are two blocks each sorted alone" {
    const source = "import sys\nimport os\n\nvalue = 1\n\nimport b\nimport a\n";
    const fixture = try Fixture.create(std.testing.allocator, source);
    defer fixture.destroy(std.testing.allocator);

    var out: Buffer = try .init(std.testing.allocator, 1 << 12);
    defer out.deinit(std.testing.allocator);

    try std.testing.expectEqual(2, fixture.blocks.count());
    try expect_rendered("import os\nimport sys\n\n", fixture.sorted_into(0, &.{}, &out));
    try expect_rendered("import a\nimport b\n", fixture.sorted_into(1, &.{}, &out));
}

test "a dotted from import keeps its module path and section" {
    try expect_sorted(&.{
        .source = "from django.http import HttpResponse\nfrom os.path import join\n" ++
            "from django.db.models import Model\nfrom .sub.leaf import item\n" ++
            "from ..pkg.mod import helper\n",
        .expected = "from os.path import join\n\n" ++
            "from django.db.models import Model\nfrom django.http import HttpResponse\n\n" ++
            "from ..pkg.mod import helper\nfrom .sub.leaf import item\n",
    });
}

test "a future from import sorts ahead of a plain import of __future__" {
    try expect_sorted(&.{
        .source = "import os\nimport __future__\nfrom __future__ import annotations\n",
        .expected = "from __future__ import annotations\nimport __future__\n\nimport os\n",
    });
}

test "python 3.14 standard library modules sort above third party imports" {
    const source = "import requests\nimport compression\nimport annotationlib\n" ++
        "from compression.zstd import compress\n";

    const fixture = try Fixture.create(std.testing.allocator, source);
    defer fixture.destroy(std.testing.allocator);

    var out: Buffer = try .init(std.testing.allocator, 1 << 12);
    defer out.deinit(std.testing.allocator);

    const options: imports.Options = .{
        .python_version = .py314,
        .style = fixture.style,
    };

    try expect_rendered(
        "import annotationlib\nimport compression\n" ++
            "from compression.zstd import compress\n\nimport requests\n",
        fixture.sorted_with(0, &options, &out),
    );
}

test "standard library classification follows the target python version" {
    const cases = [_]struct {
        expected: []const u8,
        source: []const u8,
        version: PythonVersion,
    }{
        .{
            .source = "import requests\nimport cgi\n",
            .version = .py312,
            .expected = "import cgi\n\nimport requests\n",
        },
        .{
            .source = "import requests\nimport cgi\n",
            .version = .py313,
            .expected = "import cgi\nimport requests\n",
        },
        .{
            .source = "import requests\nimport _compression\n",
            .version = .py313,
            .expected = "import _compression\n\nimport requests\n",
        },
        .{
            .source = "import requests\nimport _compression\n",
            .version = .py314,
            .expected = "import _compression\nimport requests\n",
        },
        .{
            .source = "import requests\nimport distutils\nimport imp\nimport asyncore\n",
            .version = .py310,
            .expected = "import asyncore\nimport distutils\nimport imp\n\nimport requests\n",
        },
        .{
            .source = "import requests\nimport distutils\nimport imp\nimport asyncore\n",
            .version = .py312,
            .expected = "import asyncore\nimport distutils\nimport imp\nimport requests\n",
        },
    };

    for (cases) |case| {
        const fixture = try Fixture.create(std.testing.allocator, case.source);
        defer fixture.destroy(std.testing.allocator);

        var out: Buffer = try .init(std.testing.allocator, 1 << 12);
        defer out.deinit(std.testing.allocator);

        const options: imports.Options = .{
            .python_version = case.version,
            .style = fixture.style,
        };

        try expect_rendered(case.expected, fixture.sorted_with(0, &options, &out));
    }
}

test "an import block separates from following statements with ruff blank lines" {
    const cases = [_]struct {
        expected_file: []const u8,
        source: []const u8,
        stub: bool,
    }{
        .{
            .source = "import sys\nimport os\ntry:\n    import ujson as json\n" ++
                "except ImportError:\n    import json\n",
            .expected_file = "import os\nimport sys\n\ntry:\n    import ujson as json\n" ++
                "except ImportError:\n    import json\n",
            .stub = false,
        },
        .{
            .source = "from typing import TYPE_CHECKING\nimport os\n" ++
                "if TYPE_CHECKING:\n    import sys\n",
            .expected_file = "import os\nfrom typing import TYPE_CHECKING\n\n" ++
                "if TYPE_CHECKING:\n    import sys\n",
            .stub = false,
        },
        .{
            .source = "import sys\nimport os\ndef f():\n    pass\n",
            .expected_file = "import os\nimport sys\n\n\ndef f():\n    pass\n",
            .stub = false,
        },
        .{
            .source = "import sys\nimport os\n@dec\ndef f():\n    pass\n",
            .expected_file = "import os\nimport sys\n\n\n@dec\ndef f():\n    pass\n",
            .stub = false,
        },
        .{
            .source = "import sys\nimport os\n# attached\ndef f():\n    pass\n",
            .expected_file = "import os\nimport sys\n\n\n# attached\ndef f():\n    pass\n",
            .stub = false,
        },
        .{
            .source = "import sys\nimport os\n\n\n# detached\n\ndef f():\n    pass\n",
            .expected_file = "import os\nimport sys\n\n# detached\n\ndef f():\n    pass\n",
            .stub = false,
        },
        .{
            .source = "import sys\nimport os\n\n\n\nx = 1\n",
            .expected_file = "import os\nimport sys\n\nx = 1\n",
            .stub = false,
        },
        .{
            .source = "import sys\nimport os\ndef f(): ...\n",
            .expected_file = "import os\nimport sys\n\ndef f(): ...\n",
            .stub = true,
        },
        .{
            .source = "import sys\nimport os\n\n\n",
            .expected_file = "import os\nimport sys\n\n\n",
            .stub = false,
        },
    };

    for (cases) |case| {
        const fixture = try Fixture.create(std.testing.allocator, case.source);
        defer fixture.destroy(std.testing.allocator);

        var out: Buffer = try .init(std.testing.allocator, 1 << 12);
        defer out.deinit(std.testing.allocator);

        const options: imports.Options = .{
            .stub = case.stub,
            .style = fixture.style,
        };

        const rendered = fixture.sorted_with(0, &options, &out) orelse {
            return error.TestUnexpectedResult;
        };

        const block = fixture.blocks.get(0);

        const full = try std.mem.concat(std.testing.allocator, u8, &.{
            case.source[0..block.span.offset],
            rendered,
            case.source[block.span.end()..],
        });

        defer std.testing.allocator.free(full);

        try std.testing.expectEqualStrings(case.expected_file, full);
    }
}

test "the action comments and pragma widths sort a file as ruff does" {
    const gpa = std.testing.allocator;

    const cases = [_]SortCase{
        .{
            .expected = "import b  # isort:skip\nimport a\n",
            .source = "import b  # isort:skip\nimport a\n",
        },
        .{
            .expected = "import b\nimport c\n\n# isort: split\nimport a\n",
            .source = "import b\nimport c\n# isort: split\nimport a\n",
        },
        .{
            .expected = "# isort: off\nimport b\nimport a\n",
            .source = "# isort: off\nimport b\nimport a\n",
        },
        .{
            .expected =
            \\# ruff: isort: off
            \\import c
            \\import b
            \\# ruff: isort: on
            \\import d
            \\import e
            \\
            ,
            .source =
            \\# ruff: isort: off
            \\import c
            \\import b
            \\# ruff: isort: on
            \\import e
            \\import d
            \\
            ,
        },
        .{
            .expected = "# isort: skip_file\nimport b\nimport a\n",
            .source = "# isort: skip_file\nimport b\nimport a\n",
        },
        .{
            .expected = "import b\nimport a\n# ruff: isort:skip_file\n",
            .source = "import b\nimport a\n# ruff: isort:skip_file\n",
        },
        .{
            .expected = "import c\nimport d\n\nimport b  # keep isort: skip here\nimport a\n",
            .source = "import d\nimport c\nimport b  # keep isort: skip here\nimport a\n",
        },
        .{
            .expected = "#isort: off\nimport a\nimport b\n",
            .source = "#isort: off\nimport b\nimport a\n",
        },
        .{
            .expected = "# isort: off now\nimport a\nimport b\n",
            .source = "# isort: off now\nimport b\nimport a\n",
        },
        .{
            .expected = "import b\nimport c  # isort: split\n\nimport a\n",
            .source = "import b\nimport c  # isort: split\nimport a\n",
        },
        .{
            .expected = "# isort:split\nimport a\nimport b\nimport c\n",
            .source = "import b\nimport c\n# isort:split\nimport a\n",
        },
        .{
            .expected =
            \\# isort: off
            \\import c
            \\import b
            \\# isort: split
            \\import a
            \\# isort: on
            \\import d
            \\import e
            \\
            ,
            .source =
            \\# isort: off
            \\import c
            \\import b
            \\# isort: split
            \\import a
            \\# isort: on
            \\import e
            \\import d
            \\
            ,
        },
        .{
            .expected = "import b; import a  # isort: skip\nimport c\nimport d\n",
            .source = "import b; import a  # isort: skip\nimport d\nimport c\n",
        },
        .{
            .expected = "from b import (\n  c,  # x\n  d,\n)\n",
            .source = "from b import (\n  d,\n  c,  # x\n)\n",
        },
        .{
            .expected = "from typing_extensions import NotRequired, TypedDict, get_args  # " ++
                "noqa: UP035 (for `get_args`)\n",
            .source = "from typing_extensions import NotRequired, TypedDict, get_args  # " ++
                "noqa: UP035 (for `get_args`)\n",
        },
        .{
            .expected =
            \\from typing_extensions import (  # hello: UP035 (for `get_args`)
            \\    NotRequired,
            \\    TypedDict,
            \\    get_args,
            \\)
            \\
            ,
            .source = "from typing_extensions import NotRequired, TypedDict, get_args  # " ++
                "hello: UP035 (for `get_args`)\n",
        },
        .{
            .expected = "from typing_extensions import NotRequired, TypedDict, get_args  # why " ++
                "# pyright: ignore[a, b]\n",
            .source = "from typing_extensions import NotRequired, TypedDict, get_args  # why " ++
                "# pyright: ignore[a, b]\n",
        },
        .{
            .expected =
            \\from typing_extensions import NotRequired, TypedDict, get_args  # 漢字漢字漢字漢字漢字
            \\
            ,
            .source =
            \\from typing_extensions import NotRequired, TypedDict, get_args  # 漢字漢字漢字漢字漢字
            \\
            ,
        },
        .{
            .expected = "from typing_extensions import NotRequired, TypedDict, get_args  # " ++
                "café café café cafe\n",
            .source = "from typing_extensions import NotRequired, TypedDict, get_args  # " ++
                "café café café cafe\n",
        },
    };

    for (cases) |case| {
        const fixture = try Fixture.create(gpa, case.source);
        defer fixture.destroy(gpa);

        const rendered = try fixture.file_sorted(gpa);
        defer gpa.free(rendered);

        try std.testing.expectEqualStrings(case.expected, rendered);
    }
}

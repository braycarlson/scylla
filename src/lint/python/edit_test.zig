const std = @import("std");
const assert = std.debug.assert;
const AnalyzeFixture = @import("analyze.zig").fixture;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const EventsType = @import("../../syntax.zig").tree.EventsType;
const Index = @import("../../text.zig").line_index.LineIndex;
const Kind = @import("../../syntax.zig").python.Kind;
const Parser = @import("../../syntax.zig").python.parse.Parser;
const Span = @import("../../stdx.zig").bounded.Span;
const Structure = @import("../../syntax.zig").tree.Structure;
const Tokens = @import("../../syntax.zig").Tokens;
const TreeType = @import("../../syntax.zig").tree.TreeType;
const raw_of = @import("../../syntax.zig").raw.raw_of;
const edit = @import("edit.zig");
const imports = @import("imports.zig");
const lex = @import("../../syntax.zig").python.lex.lex;
const style = @import("../../syntax.zig").python.style;
const Deletion = edit.Deletion;
const Events = EventsType(Kind);
const Tree = TreeType(Kind);

const Fixture = struct {
    events: Events,
    index: Index,
    parser: Parser,
    raw: ArrayType(Kind),
    source: []const u8,
    tokens: Tokens,
    tree: Tree,

    fn create(gpa: std.mem.Allocator, source: []const u8) !*Fixture {
        assert(source.len <= std.math.maxInt(u32));

        const fixture = try gpa.create(Fixture);
        errdefer gpa.destroy(fixture);

        try fixture.events.init(gpa, event_count_max);
        errdefer fixture.events.deinit(gpa);

        fixture.index = try .init(gpa, line_count_max);
        errdefer fixture.index.deinit(gpa);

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
        fixture.index.deinit(gpa);
        fixture.events.deinit(gpa);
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
    }

    fn first(fixture: *const Fixture, kind: Kind) ?u32 {
        assert(kind.is_node());

        return fixture.nth(kind, 0);
    }

    fn nth(fixture: *const Fixture, kind: Kind, position: u32) ?u32 {
        assert(kind.is_node());

        var seen: u32 = 0;

        for (fixture.tree.slice(), 0..) |node, index| {
            if (node.kind != kind) continue;

            if (seen == position) {
                assert(index < fixture.tree.slice().len);

                return @intCast(index);
            }

            seen += 1;
        }

        return null;
    }

    fn text(fixture: *const Fixture, span: Span) []const u8 {
        assert(span.end() <= fixture.source.len);

        return span.text(fixture.source);
    }

    fn deletion(fixture: *const Fixture, statement: u32) Deletion {
        assert(statement < std.math.maxInt(u32));

        return edit.statement_deletion(
            fixture.source,
            fixture.tokens.slice(),
            &fixture.tree,
            statement,
            &fixture.index,
        );
    }

    fn alias_removal(fixture: *const Fixture, target: edit.AliasTarget) Deletion {
        assert(target.statement < std.math.maxInt(u32));
        assert(target.position < std.math.maxInt(u32));

        return edit.alias_removal(
            fixture.source,
            fixture.tokens.slice(),
            &fixture.tree,
            target,
            &fixture.index,
        );
    }

    fn argument_removal(fixture: *const Fixture, target: edit.ArgumentTarget) []const u8 {
        assert(target.call < std.math.maxInt(u32));
        assert(target.position < std.math.maxInt(u32));

        const span = edit.argument_removal(
            fixture.source,
            fixture.tokens.slice(),
            &fixture.tree,
            target,
            &fixture.index,
        );

        return fixture.text(span);
    }

    fn expect_shown(
        fixture: *const Fixture,
        held: Deletion,
        replaced: bool,
        expected: []const u8,
    ) !void {
        if (held == .remove) assert(held.remove.end() <= fixture.source.len);
        if (held == .replace) assert(held.replace.end() <= fixture.source.len);

        const span = switch (held) {
            .remove => |span| span,
            .replace => |span| span,
        };

        try std.testing.expectEqual(replaced, held == .replace);
        try std.testing.expectEqualStrings(expected, fixture.text(span));
    }
};

const diagnostic_count_max: u32 = 1 << 8;
const event_count_max: u32 = 1 << 16;
const line_count_max: u32 = 1 << 12;
const node_count_max: u32 = 1 << 14;
const token_count_max: u32 = 1 << 14;

const DeletionCase = struct {
    expected: []const u8,
    kind: Kind,
    position: u32,
    replaced: bool,
    source: []const u8,
};

fn expect_deletion(case: *const DeletionCase) !void {
    assert(case.source.len <= std.math.maxInt(u32));
    assert(case.position < std.math.maxInt(u32));
    assert(case.expected.len <= std.math.maxInt(u32));
    assert(case.kind.is_node());

    const fixture = try Fixture.create(std.testing.allocator, case.source);
    defer fixture.destroy(std.testing.allocator);

    const statement = fixture.nth(case.kind, case.position).?;

    try fixture.expect_shown(fixture.deletion(statement), case.replaced, case.expected);
}

test "the only statement of a block is replaced rather than removed" {
    try expect_deletion(&.{
        .expected = "value = 1",
        .kind = .assign,
        .position = 0,
        .replaced = true,
        .source = "def read():\n    value = 1\n",
    });
}

test "a statement that owns its line takes the whole line with it" {
    const source = "def read():\n    value = 1\n    return 2\n";

    try expect_deletion(&.{
        .expected = "    value = 1\n",
        .kind = .assign,
        .position = 0,
        .replaced = false,
        .source = source,
    });
}

test "a statement with a trailing comment still takes the whole line" {
    const source = "def read():\n    value = 1  # keep\n    return 2\n";

    try expect_deletion(&.{
        .expected = "    value = 1  # keep\n",
        .kind = .assign,
        .position = 0,
        .replaced = false,
        .source = source,
    });
}

test "a statement after a semicolon leaves the semicolon standing" {
    const source = "def read():\n    a = 1; b = 2\n    return a\n";

    try expect_deletion(&.{
        .expected = "b = 2",
        .kind = .assign,
        .position = 1,
        .replaced = false,
        .source = source,
    });
}

test "a statement between two semicolons takes the one after it" {
    try expect_deletion(&.{
        .expected = "import os; ",
        .kind = .import,
        .position = 0,
        .replaced = false,
        .source = "x = 1; import os; y = 2\n",
    });
}

test "the only statement of an inline block is replaced" {
    try expect_deletion(&.{
        .expected = "value = 1",
        .kind = .assign,
        .position = 0,
        .replaced = true,
        .source = "if x: value = 1\n",
    });
}

test "a statement on a carriage return line feed line takes both bytes" {
    try expect_deletion(&.{
        .expected = "import os\r\n",
        .kind = .import,
        .position = 0,
        .replaced = false,
        .source = "import os\r\nvalue = 1\r\n",
    });
}

test "a statement before a semicolon takes the semicolon after it" {
    const source = "def read():\n    a = 1; b = 2\n    return b\n";

    try expect_deletion(&.{
        .expected = "a = 1; ",
        .kind = .assign,
        .position = 0,
        .replaced = false,
        .source = source,
    });
}

test "a statement spanning several lines takes every one of them" {
    const source = "def read():\n    value = [\n        1,\n    ]\n    return 2\n";
    const fixture = try Fixture.create(std.testing.allocator, source);
    defer fixture.destroy(std.testing.allocator);

    const statement = fixture.first(.assign).?;
    const held = fixture.deletion(statement);

    try std.testing.expect(held != .replace);
    try fixture.expect_shown(held, false, "    value = [\n        1,\n    ]\n");
}

test "removing a leading alias takes the comma after it" {
    const fixture = try Fixture.create(std.testing.allocator, "import os, sys\n");
    defer fixture.destroy(std.testing.allocator);

    const statement = fixture.first(.import).?;
    const removed = fixture.alias_removal(.{ .position = 0, .statement = statement });

    try fixture.expect_shown(removed, false, "os, ");
}

test "removing a trailing alias takes the comma before it" {
    const fixture = try Fixture.create(std.testing.allocator, "import os, sys\n");
    defer fixture.destroy(std.testing.allocator);

    const statement = fixture.first(.import).?;
    const removed = fixture.alias_removal(.{ .position = 1, .statement = statement });

    try fixture.expect_shown(removed, false, ", sys");
}

test "removing the only alias removes the statement" {
    const fixture = try Fixture.create(std.testing.allocator, "import os\nvalue = 1\n");
    defer fixture.destroy(std.testing.allocator);

    const statement = fixture.first(.import).?;
    const removed = fixture.alias_removal(.{ .position = 0, .statement = statement });

    try fixture.expect_shown(removed, false, "import os\n");
}

test "removing an argument takes the comma on the side it has one" {
    const fixture = try Fixture.create(std.testing.allocator, "read(first, second, third)\n");
    defer fixture.destroy(std.testing.allocator);

    const call = fixture.first(.call).?;
    const first = fixture.argument_removal(.{ .call = call, .position = 0 });
    const second = fixture.argument_removal(.{ .call = call, .position = 1 });
    const third = fixture.argument_removal(.{ .call = call, .position = 2 });

    try std.testing.expectEqualStrings("first, ", first);
    try std.testing.expectEqualStrings("second, ", second);
    try std.testing.expectEqualStrings(", third", third);
}

test "removing the only argument takes the argument alone" {
    const fixture = try Fixture.create(std.testing.allocator, "read(first)\n");
    defer fixture.destroy(std.testing.allocator);

    const call = fixture.first(.call).?;
    const removed = fixture.argument_removal(.{ .call = call, .position = 0 });

    try std.testing.expectEqualStrings("first", removed);
}

test "removing the last multiline alias preserves comments before it" {
    const cases = [_]struct {
        expected: []const u8,
        position: u32,
        source: []const u8,
    }{
        .{
            .source = "from a import (\n    b,  # keep\n    c,\n)\n",
            .position = 1,
            .expected = "from a import (\n    b,  # keep\n)\n",
        },
        .{
            .source = "from a import (\n    b,  # keep\n    c\n)\n",
            .position = 1,
            .expected = "from a import (\n    b,  # keep\n)\n",
        },
        .{
            .source = "from a import (\n    b,\n    c  # last\n)\n",
            .position = 1,
            .expected = "from a import (\n    b,\n)\n",
        },
        .{
            .source = "from a import (\n    b,\n    c,  # last\n)\n",
            .position = 1,
            .expected = "from a import (\n    b,\n)\n",
        },
        .{
            .source = "from a import (\n    b,  # keep\n    # between\n    c,\n)\n",
            .position = 1,
            .expected = "from a import (\n    b,  # keep\n    # between\n)\n",
        },
        .{
            .source = "from a import (\n    b,  # keep\n    c,)\n",
            .position = 1,
            .expected = "from a import (\n    b,  # keep\n)\n",
        },
        .{
            .source = "from a import (\n    b,  # first\n    # for c\n    c,\n)\n",
            .position = 0,
            .expected = "from a import (\n    # for c\n    c,\n)\n",
        },
        .{
            .source = "from a import b, \\\n    c\n",
            .position = 1,
            .expected = "from a import b\n",
        },
    };

    for (cases) |case| {
        const fixture = try Fixture.create(std.testing.allocator, case.source);
        defer fixture.destroy(std.testing.allocator);

        const statement = fixture.first(.import_from).?;
        const target: edit.AliasTarget = .{ .position = case.position, .statement = statement };
        const removed = fixture.alias_removal(target);
        const span = removed.remove;

        const result = try std.mem.concat(std.testing.allocator, u8, &.{
            case.source[0..span.offset],
            case.source[span.end()..],
        });

        defer std.testing.allocator.free(result);

        try std.testing.expectEqualStrings(case.expected, result);
    }
}

test "removing the last multiline argument preserves comments before it" {
    const source = "call(\n    first,  # keep\n    second,\n)\n";
    const fixture = try Fixture.create(std.testing.allocator, source);
    defer fixture.destroy(std.testing.allocator);

    const call = fixture.first(.call).?;
    const span = edit.argument_removal(
        fixture.source,
        fixture.tokens.slice(),
        &fixture.tree,
        .{ .call = call, .position = 1 },
        &fixture.index,
    );

    const result = try std.mem.concat(std.testing.allocator, u8, &.{
        source[0..span.offset],
        source[span.end()..],
    });

    defer std.testing.allocator.free(result);

    try std.testing.expectEqualStrings("call(\n    first,  # keep\n)\n", result);
}

test "a replacement fits up to the width and not past it" {
    const fixture = try Fixture.create(std.testing.allocator, "value = read()\n");
    defer fixture.destroy(std.testing.allocator);

    const span: Span = .{ .offset = 8, .length = 6 };
    const fitting: edit.WidthBudget = .{ .line_width = 14, .tab_width = 4, .width = 6 };
    const wider: edit.WidthBudget = .{ .line_width = 14, .tab_width = 4, .width = 7 };

    try std.testing.expect(edit.fits(fixture.source, &fixture.index, span, fitting));
    try std.testing.expect(!edit.fits(fixture.source, &fixture.index, span, wider));
}

test "a tab counts the width a caller gives it" {
    const fixture = try Fixture.create(std.testing.allocator, "def read():\n\tvalue = 1\n");
    defer fixture.destroy(std.testing.allocator);

    const span: Span = .{ .offset = 21, .length = 1 };
    const fitting: edit.WidthBudget = .{ .line_width = 13, .tab_width = 4, .width = 1 };
    const narrow: edit.WidthBudget = .{ .line_width = 12, .tab_width = 4, .width = 1 };

    try std.testing.expectEqualStrings("1", fixture.text(span));
    try std.testing.expect(edit.fits(fixture.source, &fixture.index, span, fitting));
    try std.testing.expect(!edit.fits(fixture.source, &fixture.index, span, narrow));
}

test "a replacement that would fuse with a keyword asks for a space" {
    const fixture = try Fixture.create(std.testing.allocator, "def read():\n    return(1)\n");
    defer fixture.destroy(std.testing.allocator);

    const span: Span = .{ .offset = 22, .length = 3 };
    const expected: edit.Padding = .{ .after = false, .before = true };
    const replacement: edit.Replacement = .{ .source = fixture.source, .span = span, .text = "1" };

    try std.testing.expectEqualStrings("(1)", fixture.text(span));
    try std.testing.expectEqual(expected, edit.padding(&replacement));
}

test "a replacement that would fuse with a number asks for a space after" {
    const fixture = try Fixture.create(std.testing.allocator, "value = 1 if read else 2\n");
    defer fixture.destroy(std.testing.allocator);

    const span: Span = .{ .offset = 8, .length = 1 };
    const seam: Span = .{ .offset = 9, .length = 1 };
    const neither: edit.Padding = .{ .after = false, .before = false };
    const both: edit.Padding = .{ .after = true, .before = true };
    const digit: edit.Replacement = .{ .source = fixture.source, .span = span, .text = "1" };
    const letter: edit.Replacement = .{ .source = fixture.source, .span = seam, .text = "x" };

    try std.testing.expectEqualStrings("1", fixture.text(span));
    try std.testing.expectEqual(neither, edit.padding(&digit));
    try std.testing.expectEqual(both, edit.padding(&letter));
}

test "a byte of a multi byte character counts as a word byte" {
    const source = "caf\u{e9}";
    const span: Span = .{ .offset = 5, .length = 0 };
    const expected: edit.Padding = .{ .after = false, .before = true };
    const replacement: edit.Replacement = .{ .source = source, .span = span, .text = "x" };

    try std.testing.expectEqual(expected, edit.padding(&replacement));
}

test "a replacement between punctuation asks for nothing" {
    const fixture = try Fixture.create(std.testing.allocator, "value = (1)\n");
    defer fixture.destroy(std.testing.allocator);

    const span: Span = .{ .offset = 9, .length = 1 };
    const expected: edit.Padding = .{ .after = false, .before = false };
    const replacement: edit.Replacement = .{ .source = fixture.source, .span = span, .text = "2" };

    try std.testing.expectEqual(expected, edit.padding(&replacement));
}

test "a tab indented file reads as tab indented" {
    const source = "def read():\n\tvalue = 1\n\treturn value\n";
    const fixture = try Fixture.create(std.testing.allocator, source);
    defer fixture.destroy(std.testing.allocator);

    const found = style.detect(fixture.source, fixture.tokens.slice());

    try std.testing.expect(found.indent_tabs);
    try std.testing.expectEqual(1, found.indent_width);
    try std.testing.expectEqual(.line_feed, found.line_ending);
    try std.testing.expectEqual(.double, found.quote);
}

test "a two space file with single quotes reads as both" {
    const fixture = try Fixture.create(std.testing.allocator, "def read():\r\n  return 'text'\r\n");
    defer fixture.destroy(std.testing.allocator);

    const found = style.detect(fixture.source, fixture.tokens.slice());

    try std.testing.expect(!found.indent_tabs);
    try std.testing.expectEqual(2, found.indent_width);
    try std.testing.expectEqual(.carriage_return_line_feed, found.line_ending);
    try std.testing.expectEqual(.single, found.quote);
}

test "a file with no block at all reads as four spaces" {
    const fixture = try Fixture.create(std.testing.allocator, "value = 1\n");
    defer fixture.destroy(std.testing.allocator);

    const found = style.detect(fixture.source, fixture.tokens.slice());

    try std.testing.expect(!found.indent_tabs);
    try std.testing.expectEqual(4, found.indent_width);
    try std.testing.expectEqual(0, found.indent.length);
}

test "a mixed indent is kept byte for byte" {
    const fixture = try Fixture.create(std.testing.allocator, "def read():\n  \tvalue = 1\n");
    defer fixture.destroy(std.testing.allocator);

    const found = style.detect(fixture.source, fixture.tokens.slice());

    try std.testing.expect(!found.indent_tabs);
    try std.testing.expectEqual(3, found.indent_width);
    try std.testing.expectEqualStrings("  \t", fixture.text(found.indent));
}

test "an empty file reads as the defaults" {
    const found = style.detect("", &.{});

    try std.testing.expect(!found.indent_tabs);
    try std.testing.expectEqual(4, found.indent_width);
    try std.testing.expectEqual(.line_feed, found.line_ending);
    try std.testing.expectEqual(.double, found.quote);
}

test "a comment only file reads as the defaults with its own ending" {
    const fixture = try Fixture.create(std.testing.allocator, "# only a comment\r\n");
    defer fixture.destroy(std.testing.allocator);

    const found = style.detect(fixture.source, fixture.tokens.slice());

    try std.testing.expect(!found.indent_tabs);
    try std.testing.expectEqual(4, found.indent_width);
    try std.testing.expectEqual(.carriage_return_line_feed, found.line_ending);
    try std.testing.expectEqual(.double, found.quote);
}

fn expect_insertion(source: []const u8, expected: imports.Insertion) !void {
    assert(source.len <= std.math.maxInt(u32));

    const fixture = try Fixture.create(std.testing.allocator, source);
    defer fixture.destroy(std.testing.allocator);

    const held = imports.insertion_point(fixture.tokens.slice(), &fixture.tree, &fixture.index);

    try std.testing.expectEqual(expected.leading, held.leading);
    try std.testing.expectEqual(expected.offset, held.offset);
}

test "an import goes under the last import of the first block" {
    try expect_insertion(
        "\"doc\"\n\nimport os\nimport sys\n\nvalue = 1\n",
        .{ .leading = 0, .offset = 28 },
    );
}

test "an import goes under the docstring when the file has no import" {
    try expect_insertion("\"doc\"\n\nvalue = 1\n", .{ .leading = 1, .offset = 6 });
}

test "an import goes to the head of a file with neither" {
    try expect_insertion("value = 1\n", .{ .leading = 0, .offset = 0 });
}

test "a non-string constant is not mistaken for a module docstring" {
    try expect_insertion("1\n\nvalue = 2\n", .{ .leading = 0, .offset = 0 });
    try expect_insertion("None\n\nvalue = 2\n", .{ .leading = 0, .offset = 0 });
    try expect_insertion("...\n\nvalue = 2\n", .{ .leading = 0, .offset = 0 });
    try expect_insertion("b\"bytes\"\n\nvalue = 2\n", .{ .leading = 0, .offset = 0 });
    try expect_insertion("1\nimport os\n", .{ .leading = 0, .offset = 0 });
}

test "symbol_of matches a dotted from import" {
    const gpa = std.testing.allocator;
    const source = "from django.http import HttpResponse\n";
    var fixture: AnalyzeFixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit();

    try fixture.build(source);

    var index: Index = try .init(gpa, line_count_max);
    defer index.deinit(gpa);

    try index.build(source);

    const parsed: imports.Parsed = .{
        .index = &index,
        .source = source,
        .tokens = fixture.tokens.slice(),
        .tree = &fixture.tree,
    };

    const target: imports.Target = .{ .member = "HttpResponse", .module = "django.http" };

    const symbol = try imports.symbol_of(
        &parsed,
        &fixture.semantic,
        &target,
        &fixture.out,
    );

    try std.testing.expect(symbol == .bound);
    try std.testing.expectEqual(@as(u32, 2), fixture.out.count());
    try std.testing.expectEqualStrings("django.http", fixture.out.get(0).text(source));
    try std.testing.expectEqualStrings("HttpResponse", fixture.out.get(1).text(source));
}

test "the raw kinds stay beside the tokens the tree indexes" {
    const fixture = try Fixture.create(std.testing.allocator, "value = 1\n");
    defer fixture.destroy(std.testing.allocator);

    try std.testing.expectEqual(fixture.tokens.slice().len, fixture.raw.count());
}

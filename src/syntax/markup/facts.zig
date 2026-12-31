const std = @import("std");
const assert = std.debug.assert;
const FactKind = @import("../fact.zig").FactKind;
const Facts = @import("../fact.zig").Facts;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("token.zig").Token;
const Tokens = @import("tokens.zig").Tokens;
const Tree = @import("tree.zig").Tree;
const View = @import("view.zig").View;
const bits_module = @import("bits.zig");
const lexer = @import("lex.zig");
const tree_module = @import("tree.zig");
const Structure = @import("../tree.zig").Structure;
const TemplateTag = View.TemplateTag;

pub const Words = struct {
    extends: []const []const u8,
    names: []const []const u8,
    only_word: ?[]const u8,
};

const Case = struct {
    kind: enum { extends, include },
    only: ?bool,
    source: []const u8,
    specifier: ?[]const u8,
};

const Built = struct {
    facts: Facts,
    outcome: Structure,
    tokens: Tokens,
    tree: Tree,

    fn init(built: *Built, gpa: std.mem.Allocator, source: []const u8) !void {
        assert(source.len <= std.math.maxInt(u32));

        built.tokens = try .init(gpa, 1 << 12);
        errdefer built.tokens.deinit(gpa);

        built.tree = try .init(gpa, .{ .diagnostic_count_max = 1 << 6, .node_count_max = 1 << 12 });
        errdefer built.tree.deinit(gpa);

        built.facts = try .init(gpa, 1 << 6);
        errdefer built.facts.deinit(gpa);

        try lexer.lex(source, &built.tokens);

        const structure = tree_module.build(source, built.tokens.slice(), &built.tree);

        try std.testing.expectEqual(Structure.complete, structure);

        const words: Words = .{
            .extends = &extends_test,
            .names = &template_imports_test,
            .only_word = only_test,
        };

        built.outcome = build(source, built.tokens.slice(), &built.tree, &built.facts, &words);
    }

    fn deinit(built: *Built, gpa: std.mem.Allocator) void {
        built.facts.deinit(gpa);
        built.tree.deinit(gpa);
        built.tokens.deinit(gpa);
        built.* = undefined;
    }
};

const cases_django = [_]Case{
    .{
        .kind = .include,
        .only = false,
        .source = "{% include tpl with title='Hello' %}",
        .specifier = null,
    },
    .{
        .kind = .include,
        .only = false,
        .source = "{% include 'a.html' with x=only %}",
        .specifier = "a.html",
    },
    .{ .kind = .include, .only = false, .source = "{% include only %}", .specifier = null },
    .{
        .kind = .include,
        .only = true,
        .source = "{% include 'a.html' with x=a|upper only %}",
        .specifier = "a.html",
    },
    .{
        .kind = .include,
        .only = false,
        .source = "{% include 'a'|add:'.html' %}",
        .specifier = null,
    },
    .{
        .kind = .extends,
        .only = null,
        .source = "{% extends 'base'|add:'.html' %}",
        .specifier = null,
    },
    .{
        .kind = .include,
        .only = false,
        .source = "{% include 'it\\'s.html' with t='a\\'b' %}",
        .specifier = null,
    },
    .{
        .kind = .extends,
        .only = null,
        .source = "{% extends \"a\\\\b.html\" %}",
        .specifier = null,
    },
    .{
        .kind = .extends,
        .only = null,
        .source = "{% extends 'a\\b.html' %}",
        .specifier = "a\\b.html",
    },
    .{
        .kind = .include,
        .only = true,
        .source = "{% include \"a.html\" only %}",
        .specifier = "a.html",
    },
    .{
        .kind = .include,
        .only = false,
        .source = "{% include 'a.html' with only=1 %}",
        .specifier = "a.html",
    },
    .{
        .kind = .include,
        .only = true,
        .source = "{% include 'a.html' only with x=1 %}",
        .specifier = "a.html",
    },
    .{
        .kind = .include,
        .only = false,
        .source = "{% include _(\"a.html\") %}",
        .specifier = null,
    },
    .{
        .kind = .extends,
        .only = null,
        .source = "{% extends 'base.html' %}",
        .specifier = "base.html",
    },
    .{
        .kind = .extends,
        .only = null,
        .source = "{% extends \"base.html\" %}",
        .specifier = "base.html",
    },
    .{
        .kind = .include,
        .only = true,
        .source = "{% include 'a.html' with x='y' only %}",
        .specifier = "a.html",
    },
    .{
        .kind = .include,
        .only = false,
        .source = "{% include 'a b.html' %}",
        .specifier = "a b.html",
    },
    .{
        .kind = .include,
        .only = false,
        .source = "{% include 'a.html'|default:'b.html' %}",
        .specifier = null,
    },
    .{
        .kind = .include,
        .only = false,
        .source = "{% include \"it's.html\" %}",
        .specifier = "it's.html",
    },
    .{
        .kind = .include,
        .only = false,
        .source = "{% include 'say \"hi\".html' %}",
        .specifier = "say \"hi\".html",
    },
    .{ .kind = .extends, .only = null, .source = "{% extends parent %}", .specifier = null },
    .{
        .kind = .include,
        .only = false,
        .source = "{% include 'a.html' with only='x' %}",
        .specifier = "a.html",
    },
    .{
        .kind = .include,
        .only = false,
        .source = "<p>x</p {% include 'a.html' %}>",
        .specifier = "a.html",
    },
    .{
        .kind = .extends,
        .only = null,
        .source = "<p>x</p{% extends 'base.html' %}>",
        .specifier = "base.html",
    },
};

const extends_test = [_][]const u8{"extends"};
const only_test = "only";
const template_imports_test = [_][]const u8{ "extends", "include" };

pub fn build(
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    facts: *Facts,
    words: *const Words,
) Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    facts.clear();

    assert(facts.count() == 0);

    var outcome: Structure = .complete;
    var steps = tree_module.walk(tree);

    for (0..steps.step_max) |_| {
        const step = steps.next() orelse break;

        const node = switch (step) {
            .enter => |held| held,
            .leave => continue,
        };

        const view: View = .init(tree, tokens, @fromBackingInt(node));
        const tag = view.as_template_tag() orelse continue;
        if (!names_a_template(tag, source, words.names)) continue;

        const kind: FactKind = if (names_a_template(tag, source, words.extends))
            .extends
        else
            .{ .include = .{ .only = names_only(tag, source, words.only_word) } };

        facts.push(.{
            .binding = .none,
            .kind = kind,
            .local = view.span(),
            .remote = .empty,
            .specifier = specifier_of(tag, source) orelse .empty,
        }) catch |err| switch (err) {
            error.Truncated => outcome = .{ .truncated = .facts },
        };
    }

    assert(steps.node == null);
    assert(facts.count() <= tree.count());

    return outcome;
}

fn names_a_template(tag: TemplateTag, source: []const u8, names: []const []const u8) bool {
    assert(tag.view.kind() == .template_tag);
    assert(source.len <= std.math.maxInt(u32));
    assert(names.len <= std.math.maxInt(u32));

    const index = tag.name_token() orelse return false;
    const text = tag.view.token_at(index).text(source);

    for (names) |name| {
        if (std.mem.eql(u8, name, text)) return true;
    }

    return false;
}

fn names_only(tag: TemplateTag, source: []const u8, only_word: ?[]const u8) bool {
    assert(tag.view.kind() == .template_tag);
    assert(source.len <= std.math.maxInt(u32));
    if (only_word) |held| assert(held.len > 0);

    const word = only_word orelse return false;
    var bits = arguments_of(tag, source);
    _ = bits.next() orelse return false;

    for (0..source.len) |_| {
        const bit = bits.next() orelse break;

        if (std.mem.eql(u8, bit.text(source), word)) return true;
    }

    return false;
}

fn specifier_of(tag: TemplateTag, source: []const u8) ?Span {
    assert(tag.view.kind() == .template_tag);
    assert(source.len <= std.math.maxInt(u32));

    var bits = arguments_of(tag, source);
    const first = bits.next() orelse return null;

    return literal_of(first, source);
}

fn arguments_of(tag: TemplateTag, source: []const u8) bits_module.Bits {
    assert(tag.view.kind() == .template_tag);
    assert(tag.name_token() != null);
    assert(source.len <= std.math.maxInt(u32));

    const tokens = tag.view.tokens;
    const start = tag.view.token_start();
    const end = tag.view.token_end();
    const contents = bits_module.contents_of(tokens, source, .{ .start = start, .end = end });

    return bits_module.arguments_of(source, contents, .smart);
}

fn literal_of(bit: Span, source: []const u8) ?Span {
    assert(bit.length > 0);
    assert(bit.end() <= source.len);

    const text = bit.text(source);
    if (text.len < 2) return null;

    const quoted = text[0] == '"' or text[0] == '\'';

    if (!quoted) return null;

    const end = bits_module.quoted_end(
        text,
        .{ .start = 0, .end = @intCast(text.len) },
    ) orelse return null;
    if (end != text.len) return null;
    if (!bits_module.literal_plain(text)) return null;

    const inner: Span = .{ .length = bit.length - 2, .offset = bit.offset + 1 };

    assert(inner.end() < bit.end());

    return inner;
}

test "a literal extends spans its whole tag" {
    const gpa = std.testing.allocator;
    const source = "{% extends 'base.html' %}\n<p>hello</p>\n";
    var built: Built = undefined;

    try built.init(gpa, source);
    defer built.deinit(gpa);

    const fact = built.facts.slice()[0];

    try std.testing.expectEqual(Structure.complete, built.outcome);
    try std.testing.expectEqual(1, built.facts.count());
    try std.testing.expectEqual(FactKind.extends, fact.kind);
    try std.testing.expectEqualStrings("{% extends 'base.html' %}", fact.local.text(source));
    try std.testing.expectEqualStrings("base.html", fact.specifier.text(source));
}

test "an include spans its whole tag" {
    const gpa = std.testing.allocator;
    const source = "<div>{% include \"parts/card.html\" %}</div>\n";
    var built: Built = undefined;

    try built.init(gpa, source);
    defer built.deinit(gpa);

    const fact = built.facts.slice()[0];

    try std.testing.expectEqual(1, built.facts.count());
    try std.testing.expectEqual(FactKind{ .include = .{ .only = false } }, fact.kind);

    try std.testing.expectEqualStrings(
        "{% include \"parts/card.html\" %}",
        fact.local.text(source),
    );

    try std.testing.expectEqualStrings("parts/card.html", fact.specifier.text(source));
}

test "a dynamic target keeps its tag and names no specifier" {
    const gpa = std.testing.allocator;
    const source = "{% extends parent %}\n<p>hello</p>\n";
    var built: Built = undefined;

    try built.init(gpa, source);
    defer built.deinit(gpa);

    const fact = built.facts.slice()[0];

    try std.testing.expectEqual(1, built.facts.count());
    try std.testing.expectEqualStrings("{% extends parent %}", fact.local.text(source));
    try std.testing.expectEqual(Span.empty, fact.specifier);
}

test "an include with the only word says so" {
    const gpa = std.testing.allocator;
    const source = "{% include 'a.html' with x=1 only %}{% include 'b.html' with only=1 %}\n";
    var built: Built = undefined;

    try built.init(gpa, source);
    defer built.deinit(gpa);

    const held = built.facts.slice();

    try std.testing.expectEqual(2, held.len);
    try std.testing.expectEqual(FactKind{ .include = .{ .only = true } }, held[0].kind);
    try std.testing.expectEqual(FactKind{ .include = .{ .only = false } }, held[1].kind);
}

test "a tag that names no template is no fact" {
    const gpa = std.testing.allocator;
    const source = "{% block body %}{% endblock %}\n{% load static %}\n";
    var built: Built = undefined;

    try built.init(gpa, source);
    defer built.deinit(gpa);

    try std.testing.expectEqual(0, built.facts.count());
}

test "an extends or include reads its template and only from Django's bits" {
    const gpa = std.testing.allocator;

    for (cases_django) |case| {
        var built: Built = undefined;

        try built.init(gpa, case.source);
        defer built.deinit(gpa);

        try std.testing.expectEqual(1, built.facts.count());

        const fact = built.facts.slice()[0];

        switch (case.kind) {
            .extends => try std.testing.expectEqual(FactKind.extends, fact.kind),
            .include => {
                const only = case.only orelse return error.TestUnexpectedResult;

                try std.testing.expectEqual(FactKind{ .include = .{ .only = only } }, fact.kind);
            },
        }

        if (case.specifier) |expected| {
            try std.testing.expectEqualStrings(expected, fact.specifier.text(case.source));
        } else {
            try std.testing.expectEqual(Span.empty, fact.specifier);
        }
    }
}

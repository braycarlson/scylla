const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Document = @import("document.zig").Document;
const Kind = @import("kind.zig").Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const View = @import("view.zig").View;
const Vocabulary = @import("vocabulary.zig").Vocabulary;
const django = @import("django.zig");
const mask = @import("../../text.zig").mask;

const Built = struct {
    document: Document,
    source: []const u8,

    fn init(built: *Built, gpa: std.mem.Allocator, source: []const u8) !void {
        assert(source.len <= std.math.maxInt(u32));

        try built.init_with(gpa, source, &Vocabulary.empty);
    }

    fn init_with(
        built: *Built,
        gpa: std.mem.Allocator,
        source: []const u8,
        vocabulary: *const Vocabulary,
    ) !void {
        assert(source.len <= std.math.maxInt(u32));
        assert(vocabulary.raw_text_tags.len <= std.math.maxInt(u32));

        built.source = source;

        built.document = try .init(gpa, capacity);
        errdefer built.document.deinit(gpa);

        try built.document.parse(source, vocabulary);

        assert(built.document.node_count() > 0);
    }

    fn rendered(built: *const Built, span: Span, holes: []const Span, buffer: []u8) []const u8 {
        assert(span.end() <= built.source.len);
        assert(buffer.len >= span.length);
        assert(holes.len <= span.length);

        const written = mask.write(built.source, span, holes, buffer);

        return std.mem.trim(u8, buffer[0..written], " ");
    }

    fn deinit(built: *Built, gpa: std.mem.Allocator) void {
        built.document.deinit(gpa);
        built.* = undefined;
    }

    fn first(built: *const Built, kind: Kind) !View {
        assert(kind.is_node());

        for (0..built.document.node_count()) |position| {
            const held = built.document.at(@intCast(position));
            if (held.kind() == kind) return held;
        }

        std.debug.print("the source carries no {s}\n", .{kind.name()});

        return error.TestUnexpectedResult;
    }

    fn span_text(built: *const Built, span: Span) []const u8 {
        assert(span.length <= std.math.maxInt(u32) - span.offset);

        return span.text(built.source);
    }

    fn token_text(built: *const Built, index: u32) []const u8 {
        assert(index < std.math.maxInt(u32));

        return built.document.tokens()[index].text(built.source);
    }

    fn expect_texts(built: *const Built, iterator: anytype, expected: []const []const u8) !void {
        comptime assert(@hasDecl(@TypeOf(iterator.*), "next"));
        assert(expected.len > 0);

        var index: usize = 0;

        while (iterator.next()) |token| {
            try std.testing.expect(index < expected.len);
            try std.testing.expectEqualStrings(expected[index], built.token_text(token));

            index += 1;
        }

        try std.testing.expectEqual(expected.len, index);
    }
};

const capacity: Document.Capacity = .{
    .diagnostic_count_max = 1 << 10,
    .node_count_max = 1 << 12,
    .tag_count_max = 1 << 6,
    .token_count_max = 1 << 14,
};

test "an element names itself and lists its attributes" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "<DIV id=\"one\" class='two' hidden>body</div>");
    defer built.deinit(gpa);

    const element = (try built.first(.element)).as_element() orelse return error.NotElement;
    const name = element.name(built.source) orelse return error.NoName;

    try std.testing.expect(std.ascii.eqlIgnoreCase(name, "div"));
    try std.testing.expect(!std.ascii.eqlIgnoreCase(name, "span"));

    const expected = [_][]const u8{ "id", "class", "hidden" };
    var attributes = element.attributes();
    var index: usize = 0;

    for (0..8) |_| {
        const attribute = attributes.next() orelse break;
        const token = attribute.name_token() orelse continue;

        try std.testing.expect(index < expected.len);
        try std.testing.expectEqualStrings(expected[index], built.token_text(token));

        index += 1;
    }

    try std.testing.expectEqual(expected.len, index);
}

test "an attribute value reports its template holes" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "<div class=\"a {{ name }} b {% if x %} c\">");
    defer built.deinit(gpa);

    const element = (try built.first(.element)).as_element() orelse return error.NotElement;
    var attributes = element.attributes();
    const attribute = attributes.next() orelse return error.NoAttribute;
    const value = attribute.value() orelse return error.NoValue;
    var holes: ArrayType(Span) = try .init(gpa, 8);
    defer holes.deinit(gpa);

    try value.template_holes(&holes);
    try std.testing.expectEqual(2, holes.count());
    try std.testing.expectEqualStrings("{{ name }}", built.span_text(holes.get(0)));
    try std.testing.expectEqualStrings("{% if x %}", built.span_text(holes.get(1)));

    var text = value.text_tokens();

    try built.expect_texts(&text, &.{ "a ", " b ", " c" });
}

test "a comment tag body is a template hole of its attribute value" {
    const gpa = std.testing.allocator;
    const source = "<div x-data=\"{% comment %}a\"b{% endcomment %}{ open: false }\"></div>";
    var built: Built = undefined;

    try built.init_with(gpa, source, &django.vocabulary);
    defer built.deinit(gpa);

    const element = (try built.first(.element)).as_element() orelse return error.NotElement;
    var attributes = element.attributes();
    const attribute = attributes.next() orelse return error.NoAttribute;
    const value = attribute.value() orelse return error.NoValue;
    var holes: ArrayType(Span) = try .init(gpa, 8);
    defer holes.deinit(gpa);

    try value.template_holes(&holes);
    try std.testing.expectEqual(3, holes.count());
    try std.testing.expectEqualStrings("{% comment %}", built.span_text(holes.get(0)));
    try std.testing.expectEqualStrings("a\"b", built.span_text(holes.get(1)));
    try std.testing.expectEqualStrings("{% endcomment %}", built.span_text(holes.get(2)));

    var buffer: [64]u8 = undefined;
    const rendered = built.rendered(value.inner_span(), holes.const_slice(), &buffer);

    try std.testing.expectEqualStrings("{ open: false }", rendered);
}

test "a comment tag body is a template hole of its element content" {
    const gpa = std.testing.allocator;
    const source = "<script>{% comment %}var hidden = 1;{% endcomment %}var shown = 2;</script>";
    var built: Built = undefined;

    try built.init_with(gpa, source, &django.vocabulary);
    defer built.deinit(gpa);

    const element = (try built.first(.element)).as_element() orelse return error.NotElement;
    var holes: ArrayType(Span) = try .init(gpa, 8);
    defer holes.deinit(gpa);

    try element.template_holes(&holes);
    try std.testing.expectEqual(3, holes.count());
    try std.testing.expectEqualStrings("{% comment %}", built.span_text(holes.get(0)));
    try std.testing.expectEqualStrings("var hidden = 1;", built.span_text(holes.get(1)));
    try std.testing.expectEqualStrings("{% endcomment %}", built.span_text(holes.get(2)));

    const content: Span = .between(.{
        .start = "<script>".len,
        .stop = source.len - "</script>".len,
    });
    var buffer: [128]u8 = undefined;
    const rendered = built.rendered(content, holes.const_slice(), &buffer);

    try std.testing.expectEqualStrings("var shown = 2;", rendered);
}

test "a template variable separates its expression from its filters" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "{{ user.profile.name|title|default:\"none\" }}");
    defer built.deinit(gpa);

    const found = try built.first(.template_variable);
    const variable = found.as_template_variable() orelse return error.NotVariable;
    var expression = variable.expression_tokens();

    try built.expect_texts(&expression, &.{ "user", ".", "profile", ".", "name" });

    var filters = variable.filter_names();

    try built.expect_texts(&filters, &.{ "title", "default" });
}

test "a variable without filters carries its whole expression" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "{{ value }}");
    defer built.deinit(gpa);

    const found = try built.first(.template_variable);
    const variable = found.as_template_variable() orelse return error.NotVariable;
    var expression = variable.expression_tokens();

    try built.expect_texts(&expression, &.{"value"});

    var filters = variable.filter_names();
    const filter = filters.next();

    try std.testing.expect(filter == null);
}

test "a filter in a tag ends after its name and its argument as Django's filter_re does" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "{% if a|length > 1 and b|default:\"x\"|upper %}{% endif %}");
    defer built.deinit(gpa);

    const found = try built.first(.template_tag);
    const tag = found.as_template_tag() orelse return error.NotTag;
    var arguments = tag.argument_tokens();

    try built.expect_texts(&arguments, &.{ "a", ">", "1", "and", "b" });

    const expected = [_][]const u8{ "|length", "|default:\"x\"", "|upper" };
    var index: usize = 0;

    for (0..built.document.node_count()) |position| {
        const held = built.document.at(@intCast(position));
        if (held.kind() != .filter) continue;

        try std.testing.expect(index < expected.len);
        try std.testing.expectEqualStrings(expected[index], built.span_text(held.span()));

        index += 1;
    }

    try std.testing.expectEqual(expected.len, index);
}

test "an escaped literal keeps its span while a filtered literal gives no string value" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "{% include 'it\\'s.html' with t='a\\'b' u='c'|upper v='d\\e' %}");
    defer built.deinit(gpa);

    const found = try built.first(.template_tag);
    const tag = found.as_template_tag() orelse return error.NotTag;
    var strings: ArrayType(Span) = try .init(gpa, 8);
    defer strings.deinit(gpa);

    try tag.string_arguments(built.source, &strings);
    try std.testing.expectEqual(3, strings.count());
    try std.testing.expectEqualStrings("it\\'s.html", built.span_text(strings.get(0)));
    try std.testing.expectEqualStrings("a\\'b", built.span_text(strings.get(1)));
    try std.testing.expectEqualStrings("d\\e", built.span_text(strings.get(2)));

    var keywords: ArrayType(View.TemplateTag.KeywordArgument) = try .init(gpa, 8);
    defer keywords.deinit(gpa);

    try tag.keyword_arguments(built.source, &keywords);
    try std.testing.expectEqual(2, keywords.count());
    try std.testing.expectEqualStrings("t", built.token_text(keywords.get(0).name_token));
    try std.testing.expectEqualStrings("a\\'b", built.span_text(keywords.get(0).value));
    try std.testing.expectEqualStrings("v", built.token_text(keywords.get(1).name_token));
    try std.testing.expectEqualStrings("d\\e", built.span_text(keywords.get(1).value));
}

test "escaped string arguments and keywords keep their inner spans" {
    const gpa = std.testing.allocator;
    const include_source = "{% include \"note.html\" with text='it\\'s late' tone=\"calm\" %}";
    var built: Built = undefined;

    try built.init_with(gpa, include_source, &django.vocabulary);
    defer built.deinit(gpa);

    const tag = (try built.first(.template_tag)).as_template_tag() orelse return error.NotTag;
    var strings: ArrayType(Span) = try .init(gpa, 8);
    defer strings.deinit(gpa);

    try tag.string_arguments(built.source, &strings);
    try std.testing.expectEqual(3, strings.count());
    try std.testing.expectEqualStrings("note.html", built.span_text(strings.get(0)));
    try std.testing.expectEqualStrings("it\\'s late", built.span_text(strings.get(1)));
    try std.testing.expectEqualStrings("calm", built.span_text(strings.get(2)));

    var keywords: ArrayType(View.TemplateTag.KeywordArgument) = try .init(gpa, 8);
    defer keywords.deinit(gpa);

    try tag.keyword_arguments(built.source, &keywords);
    try std.testing.expectEqual(2, keywords.count());
    try std.testing.expectEqualStrings("text", built.token_text(keywords.get(0).name_token));
    try std.testing.expectEqualStrings("it\\'s late", built.span_text(keywords.get(0).value));
    try std.testing.expectEqualStrings("tone", built.token_text(keywords.get(1).name_token));
    try std.testing.expectEqualStrings("calm", built.span_text(keywords.get(1).value));
}

test "double-quoted and backslash-escaped string arguments keep their inner spans" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { source: []const u8, wanted: []const []const u8 }{
        .{ .source = "{% trans \"say \\\"hi\\\"\" %}", .wanted = &.{"say \\\"hi\\\""} },
        .{ .source = "{% include 'path\\\\to\\\\file' %}", .wanted = &.{"path\\\\to\\\\file"} },
        .{ .source = "{% include 'a\\\\'%}", .wanted = &.{"a\\\\"} },
        .{ .source = "{% include 'it\\' %}", .wanted = &.{} },
        .{ .source = "{% include 'it\\'%}", .wanted = &.{} },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init_with(gpa, case.source, &django.vocabulary);
        defer built.deinit(gpa);

        const tag = (try built.first(.template_tag)).as_template_tag() orelse return error.NotTag;
        var strings: ArrayType(Span) = try .init(gpa, 8);
        defer strings.deinit(gpa);

        try tag.string_arguments(built.source, &strings);
        try std.testing.expectEqual(case.wanted.len, strings.count());

        for (case.wanted, strings.const_slice()) |expected, held| {
            try std.testing.expectEqualStrings(expected, built.span_text(held));
        }
    }
}

test "comparisons and non-word tokens produce no keyword arguments" {
    const gpa = std.testing.allocator;

    const cases = [_][]const u8{
        "{% if state != \"open\" %}",
        "{% if state !=\"open\" %}",
        "{% if state!=\"open\" %}",
        "{% if state == \"open\" %}",
        "{% if state==\"open\" %}",
        "{% if state <= \"z\" %}",
        "{% if state<=\"z\" %}",
        "{% if state >= \"a\" %}",
        "{% if state>=\"a\" %}",
        "{% if state = \"open\" %}",
        "{% if state =\"open\" %}",
        "{% if state= \"open\" %}",
        "{% include \"a.html\" with foo.bar=\"x\" %}",
        "{% include \"a.html\" with a=b=\"x\" %}",
        "{% include \"a.html\" with foo-bar=\"x\" %}",
        "{% include \"a.html\" with 1.5foo=\"x\" %}",
        "{% include \"a.html\" with 1-foo=\"x\" %}",
        "{% include \"a.html\" with e\xcc\x81=\"x\" %}",
        "{% include \"a.html\" with a='x'b='y' %}",
    };

    for (cases) |source| {
        for ([_]*const Vocabulary{ &Vocabulary.empty, &django.vocabulary }) |vocabulary| {
            var built: Built = undefined;

            try built.init_with(gpa, source, vocabulary);
            defer built.deinit(gpa);

            const found = try built.first(.template_tag);
            const tag = found.as_template_tag() orelse return error.NotTag;
            var keywords: ArrayType(View.TemplateTag.KeywordArgument) = try .init(gpa, 8);
            defer keywords.deinit(gpa);

            try tag.keyword_arguments(built.source, &keywords);
            try std.testing.expectEqual(0, keywords.count());
        }
    }
}

test "valid word keyword arguments yield every matching pair" {
    const gpa = std.testing.allocator;
    const Pair = struct { name: []const u8, value: []const u8 };

    const cases = [_]struct { source: []const u8, wanted: []const Pair }{
        .{
            .source = "{% url 'detail' slug=\"abc\" id_1='x' %}",
            .wanted = &.{
                .{ .name = "slug", .value = "abc" },
                .{ .name = "id_1", .value = "x" },
            },
        },
        .{
            .source = "{% with _key=\"val\" caf\xc3\xa9='ok'%}",
            .wanted = &.{
                .{ .name = "_key", .value = "val" },
                .{ .name = "caf\xc3\xa9", .value = "ok" },
            },
        },
        .{
            .source = "{% include \"a.html\" with 1foo=\"x\" %}",
            .wanted = &.{.{ .name = "1foo", .value = "x" }},
        },
        .{
            .source = "{% url \"x\" 2fa=\"y\" as u %}",
            .wanted = &.{.{ .name = "2fa", .value = "y" }},
        },
        .{
            .source = "{% with 1=\"x\" 1e5='y' \xd9\xa3a=\"z\" 1_000=\"w\" %}{% endwith %}",
            .wanted = &.{
                .{ .name = "1", .value = "x" },
                .{ .name = "1e5", .value = "y" },
                .{ .name = "\xd9\xa3a", .value = "z" },
                .{ .name = "1_000", .value = "w" },
            },
        },
    };

    for (cases) |case| {
        var built: Built = undefined;

        try built.init_with(gpa, case.source, &django.vocabulary);
        defer built.deinit(gpa);

        const tag = (try built.first(.template_tag)).as_template_tag() orelse return error.NotTag;
        var keywords: ArrayType(View.TemplateTag.KeywordArgument) = try .init(gpa, 8);
        defer keywords.deinit(gpa);

        try tag.keyword_arguments(built.source, &keywords);
        try std.testing.expectEqual(case.wanted.len, keywords.count());

        for (case.wanted, keywords.const_slice()) |expected, held| {
            try std.testing.expectEqualStrings(expected.name, built.token_text(held.name_token));
            try std.testing.expectEqualStrings(expected.value, built.span_text(held.value));
        }
    }
}

test "a keyword after a filtered keyword stays an argument of its tag" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "{% with x=a|default:b y='c' %}{% endwith %}");
    defer built.deinit(gpa);

    const found = try built.first(.template_tag);
    const tag = found.as_template_tag() orelse return error.NotTag;
    var keywords: ArrayType(View.TemplateTag.KeywordArgument) = try .init(gpa, 4);
    defer keywords.deinit(gpa);

    try tag.keyword_arguments(built.source, &keywords);
    try std.testing.expectEqual(1, keywords.count());
    try std.testing.expectEqualStrings("y", built.token_text(keywords.get(0).name_token));
    try std.testing.expectEqualStrings("c", built.span_text(keywords.get(0).value));
}

test "a script element reports its raw text" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "<script>var a = 1;</script>");
    defer built.deinit(gpa);

    const element = (try built.first(.element)).as_element() orelse return error.NotElement;
    var raw = element.raw_text_tokens();

    try built.expect_texts(&raw, &.{"var a = 1;"});
}

test "a style element reports its raw text" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "<style>a { b: c }</style>");
    defer built.deinit(gpa);

    const element = (try built.first(.element)).as_element() orelse return error.NotElement;
    var raw = element.raw_text_tokens();

    try built.expect_texts(&raw, &.{"a { b: c }"});
}

test "a direct token walk skips the tokens a child node owns" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "<div class=\"{{ name }}\">");
    defer built.deinit(gpa);

    const element = (try built.first(.element)).as_element() orelse return error.NotElement;
    const open = element.open_tag() orelse return error.NoOpenTag;
    var direct = open.direct_tokens();

    try built.expect_texts(&direct, &.{ "<", "div", " ", ">" });
}

test "an unquoted string argument keeps its span" {
    const gpa = std.testing.allocator;
    var built: Built = undefined;

    try built.init(gpa, "{% url name %}");
    defer built.deinit(gpa);

    const tag = (try built.first(.template_tag)).as_template_tag() orelse return error.NotTag;
    var strings: ArrayType(Span) = try .init(gpa, 8);
    defer strings.deinit(gpa);

    try tag.string_arguments(built.source, &strings);
    try std.testing.expectEqual(0, strings.count());

    var arguments = tag.argument_tokens();

    try built.expect_texts(&arguments, &.{"name"});
}

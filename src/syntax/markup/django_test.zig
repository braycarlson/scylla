const std = @import("std");
const assert = std.debug.assert;
const Clock = @import("../../stdx.zig").timing.Clock;
const Document = @import("document.zig").Document;
const Vocabulary = @import("vocabulary.zig").Vocabulary;
const block_depth_max = @import("blocks.zig").block_depth_max;
const django = @import("django.zig");

const Branched = struct {
    renderings: []const []const u8,
    source: []const u8,
};

const Case = struct {
    accepted: bool,
    source: []const u8,
};

const capacity: Document.Capacity = .{
    .diagnostic_count_max = 1 << 6,
    .node_count_max = 1 << 12,
    .tag_count_max = 1 << 10,
    .token_count_max = 1 << 13,
};

fn problem_count(document: *const Document) u32 {
    const map = document.blocks();
    const unmatched = map.unmatched_closer_slice().len +
        map.unmatched_intermediate_slice().len +
        map.unmatched_opener_slice().len;
    const held = document.diagnostics().len;

    assert(unmatched <= held);
    assert(held <= document.tree().diagnostics.capacity());

    return @intCast(held);
}

fn element_problem_count(document: *const Document) u32 {
    var held: u32 = 0;

    for (document.diagnostics()) |diagnostic| {
        const element = diagnostic.kind == .unclosed_element or
            diagnostic.kind == .unexpected_close_tag or
            diagnostic.kind == .unexpected_open_tag;

        if (element) held += 1;
    }

    assert(held <= document.diagnostics().len);

    return held;
}

fn expect_rendered(cases: []const Branched) !void {
    assert(cases.len > 0);

    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var mismatch_count: u32 = 0;

    for (cases) |case| {
        var rendered_clean = true;

        for (case.renderings) |rendering| {
            try document.parse(rendering, &Vocabulary.empty);

            if (document.diagnostics().len > 0) rendered_clean = false;
        }

        try document.parse(case.source, &django.vocabulary);

        const flagged = problem_count(&document) > 0;

        if (flagged == rendered_clean) {
            const verdict = if (rendered_clean) "renders clean" else "renders broken";

            std.debug.print("Django {s} {s}\n", .{ verdict, case.source });

            mismatch_count += 1;
        }
    }

    try std.testing.expectEqual(0, mismatch_count);
}

fn expect_verdicts(cases: []const Case) !void {
    assert(cases.len > 0);

    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var mismatch_count: u32 = 0;

    for (cases) |case| {
        try document.parse(case.source, &django.vocabulary);

        const flagged = problem_count(&document) > 0;

        if (flagged == case.accepted) {
            const verdict = if (case.accepted) "accepts" else "rejects";

            std.debug.print("Django {s} {s}\n", .{ verdict, case.source });

            mismatch_count += 1;
        }
    }

    try std.testing.expectEqual(0, mismatch_count);
}

const RepeatedParts = struct {
    head: []const u8,
    middle: []const u8,
    tail: []const u8,
};

fn repeated(gpa: std.mem.Allocator, parts: *const RepeatedParts, middle_count: u32) ![]u8 {
    assert(parts.middle.len > 0);
    assert(middle_count > 0);
    assert(parts.head.len <= std.math.maxInt(u32));
    assert(parts.tail.len <= std.math.maxInt(u32));

    var held: std.ArrayList(u8) = .empty;
    errdefer held.deinit(gpa);

    try held.appendSlice(gpa, parts.head);

    for (0..middle_count) |_| try held.appendSlice(gpa, parts.middle);

    try held.appendSlice(gpa, parts.tail);

    assert(held.items.len == parts.head.len + parts.middle.len * middle_count + parts.tail.len);

    return held.toOwnedSlice(gpa);
}

const cases_pairs = [_]Case{
    .{ .accepted = false, .source = "{% else %}" },
    .{ .accepted = false, .source = "{% elif a %}" },
    .{ .accepted = false, .source = "{% empty %}" },
    .{ .accepted = false, .source = "{% plural %}" },
    .{ .accepted = false, .source = "{% if a %}{% empty %}{% endif %}" },
    .{ .accepted = false, .source = "{% for x in y %}{% else %}{% endfor %}" },
    .{ .accepted = false, .source = "{% if a %}{% else %}{% elif b %}{% endif %}" },
    .{ .accepted = false, .source = "{% if a %}x{% else %}y{% else %}z{% endif %}" },
    .{ .accepted = false, .source = "{% for x in y %}a{% empty %}b{% empty %}c{% endfor %}" },
    .{
        .accepted = false,
        .source = "{% for x in y %}{% if a %}{% empty %}{% endif %}{% endfor %}",
    },
    .{ .accepted = true, .source = "{% if a %}x{% elif b %}y{% elif c %}z{% else %}w{% endif %}" },
    .{ .accepted = true, .source = "{% for x in y %}a{% empty %}b{% endfor %}" },
    .{ .accepted = false, .source = "{% block a %}{% endblock b %}" },
    .{ .accepted = true, .source = "{% block a %}{% endblock a %}" },
    .{ .accepted = false, .source = "{% block a %}{% endblock  a %}" },
    .{ .accepted = true, .source = "{% block a %}{% endblock %}" },
    .{ .accepted = false, .source = "{% partialdef p %}x{% endpartialdef q %}" },
    .{ .accepted = true, .source = "{% partialdef p %}x{% endpartialdef p %}" },
    .{ .accepted = true, .source = "{% partialdef p %}x{% endpartialdef %}" },
    .{ .accepted = false, .source = "{% if a %}x{% endif b %}" },
    .{ .accepted = false, .source = "{% if a %}x{% else b %}y{% endif %}" },
    .{ .accepted = true, .source = "{% for x in y %}a{% empty x %}b" },
    .{ .accepted = false, .source = "{% for x in y %}a{% empty x %}b{% endfor %}" },
    .{ .accepted = true, .source = "{% for x in y %}a{% endfor x %}" },
    .{ .accepted = true, .source = "{% ifchanged a %}x{% else b %}y" },
    .{ .accepted = true, .source = "{% ifchanged a %}x{% else %}y{% endifchanged %}" },
    .{ .accepted = false, .source = "{% ifchanged a %}x{% else b %}y{% endifchanged %}" },
    .{ .accepted = true, .source = "{% with a=1 %}x{% endwith foo %}" },
    .{ .accepted = true, .source = "{% autoescape on %}x{% endautoescape off %}" },
    .{ .accepted = true, .source = "{% spaceless %}x{% endspaceless y %}" },
    .{ .accepted = true, .source = "{% comment %}x{% endcomment y %}z{% endcomment %}" },
    .{ .accepted = true, .source = "{% comment %}x{% endcomment %}" },
    .{ .accepted = false, .source = "{% if a %}{% for x in y %}{% endif %}{% endfor %}" },
    .{ .accepted = false, .source = "{% endif %}" },
    .{ .accepted = false, .source = "{% if a %}x" },
    .{ .accepted = true, .source = "{% verbatim %}{% if %}{% endverbatim %}" },
    .{ .accepted = true, .source = "{% filter upper %}x{% endfilter y %}" },
    .{ .accepted = true, .source = "{% localize %}x{% endlocalize y %}" },
};

const cases_text_body = [_]Case{
    .{ .accepted = false, .source = "{% blocktranslate %}x{% endblocktranslate x %}" },
    .{
        .accepted = true,
        .source = "{% blocktranslate count c=n %}one{% plural %}many{% endblocktranslate %}",
    },
    .{
        .accepted = false,
        .source = "{% blocktranslate count c=n %}one{% plural x %}many{% endblocktranslate %}",
    },
    .{
        .accepted = false,
        .source = "{% blocktranslate %}one{% plural %}many{% endblocktranslate %}",
    },
    .{ .accepted = false, .source = "{% blocktranslate count c=n %}one{% endblocktranslate %}" },
    .{
        .accepted = false,
        .source = "{% blocktranslate %}{% if a %}{% endif %}{% endblocktranslate %}",
    },
    .{ .accepted = false, .source = "{% blocktranslate %}a{# c #}b{% endblocktranslate %}" },
    .{ .accepted = true, .source = "{% blocktranslate %}a{{ b }}c{% endblocktranslate %}" },
    .{
        .accepted = true,
        .source = "{% blocktrans count c=n %}one{% plural %}many{% endblocktrans %}",
    },
    .{ .accepted = false, .source = "{% blocktrans %}x{% endblocktranslate %}" },
    .{
        .accepted = false,
        .source = "{% blocktranslate %}a{% comment %}x{% endcomment %}b{% endblocktranslate %}",
    },
    .{
        .accepted = false,
        .source = "{% blocktranslate %}a{% verbatim %}x{% endverbatim %}b{% endblocktranslate %}",
    },
    .{
        .accepted = false,
        .source = "{% blocktranslate count c=n %}one{% plural %}two{% plural %}" ++
            "many{% endblocktranslate %}",
    },
    .{
        .accepted = false,
        .source = "{% blocktranslate count c=n %}one{% plural %}many{% endblocktranslate x %}",
    },
    .{ .accepted = true, .source = "{% blocktranslate with a=b %}x{{ a }}{% endblocktranslate %}" },
    .{ .accepted = false, .source = "{% blocktranslate %}{% endif %}{% endblocktranslate %}" },
    .{ .accepted = false, .source = "{% blocktranslate %}x{% endblocktrans %}" },
};

const cases_constructs = [_]Case{
    .{ .accepted = false, .source = "{{ }}" },
    .{ .accepted = false, .source = "{% %}" },
    .{ .accepted = false, .source = "{{ a b }}" },
    .{ .accepted = false, .source = "{{ a[0] }}" },
    .{ .accepted = false, .source = "{{ a.b() }}" },
    .{ .accepted = false, .source = "{{ a| }}" },
    .{ .accepted = false, .source = "{{ |upper }}" },
    .{ .accepted = false, .source = "{{ a|upper: }}" },
    .{ .accepted = false, .source = "{{ a|default: 'x' }}" },
    .{ .accepted = false, .source = "{{ a._b }}" },
    .{ .accepted = false, .source = "{{{ a }}}" },
    .{ .accepted = false, .source = "{{ {% a %} }}" },
    .{ .accepted = true, .source = "{{ a }}" },
    .{ .accepted = true, .source = "{{ a.b.c }}" },
    .{ .accepted = true, .source = "{{ a|upper }}" },
    .{ .accepted = true, .source = "{{ a | upper }}" },
    .{ .accepted = true, .source = "{{ a|date:\"Y\" |upper }}" },
    .{ .accepted = true, .source = "{{ a|default:-1.5e3 }}" },
    .{ .accepted = true, .source = "{{ _(\"x\")|upper }}" },
    .{ .accepted = true, .source = "{{ _('x') }}" },
    .{ .accepted = false, .source = "{{ _(x) }}" },
    .{ .accepted = true, .source = "{{ 'x' }}" },
    .{ .accepted = true, .source = "{{ 1. }}" },
    .{ .accepted = true, .source = "{{ -1 }}" },
    .{ .accepted = true, .source = "{{ .5 }}" },
    .{ .accepted = true, .source = "{{ 1_000 }}" },
    .{ .accepted = true, .source = "{{ a.0 }}" },
    .{ .accepted = false, .source = "{{ _a }}" },
    .{ .accepted = false, .source = "{{ a-b }}" },
    .{ .accepted = false, .source = "{{ a+b }}" },
    .{ .accepted = false, .source = "{{ a|default:_x }}" },
    .{ .accepted = false, .source = "{{ 'a }}" },
    .{ .accepted = true, .source = "{{ \"a\\\"b\" }}" },
    .{ .accepted = false, .source = "{{ 'a'b }}" },
    .{ .accepted = true, .source = "{{ a|default:\"x\"|upper }}" },
    .{ .accepted = true, .source = "{{ a|default:b.c }}" },
    .{ .accepted = false, .source = "{{ a|default:'x':y }}" },
    .{ .accepted = false, .source = "{{ a||upper }}" },
    .{ .accepted = true, .source = "{{ a|upper|lower }}" },
    .{ .accepted = true, .source = "{{ -1.5 }}" },
    .{ .accepted = true, .source = "{{ +5 }}" },
    .{ .accepted = true, .source = "{{ 1e5 }}" },
    .{ .accepted = true, .source = "{{ 1E5 }}" },
    .{ .accepted = true, .source = "{{ 1e }}" },
    .{ .accepted = false, .source = "{{ 1e+ }}" },
    .{ .accepted = false, .source = "{{ -1. }}" },
    .{ .accepted = true, .source = "{{ 5.5.5 }}" },
    .{ .accepted = true, .source = "{{ . }}" },
    .{ .accepted = true, .source = "{{ a..b }}" },
    .{ .accepted = true, .source = "{{ 1__0 }}" },
    .{ .accepted = true, .source = "{{ -1_0 }}" },
    .{ .accepted = false, .source = "{{ -1_ }}" },
    .{ .accepted = true, .source = "{{ \u{663} }}" },
    .{ .accepted = true, .source = "{{ -\u{663} }}" },
    .{ .accepted = true, .source = "{{ +\u{663}.\u{665} }}" },
    .{ .accepted = true, .source = "{{ -\u{663}e\u{665} }}" },
    .{ .accepted = true, .source = "{{ -\u{ff11} }}" },
    .{ .accepted = false, .source = "{{ -\u{b2} }}" },
    .{ .accepted = true, .source = "{{ a\u{e9} }}" },
    .{ .accepted = true, .source = "{{ \u{e9}.b }}" },
    .{ .accepted = true, .source = "{{ a\u{a0}|upper }}" },
    .{ .accepted = true, .source = "{{ a|upper\u{3000}}}" },
    .{ .accepted = true, .source = "{{\u{3000}a }}" },
    .{ .accepted = true, .source = "{{ a|default:\u{e9} }}" },
    .{ .accepted = false, .source = "{{ a|default:-b }}" },
    .{ .accepted = true, .source = "{{ a|default:+1 }}" },
    .{ .accepted = true, .source = "{{ a|default:_('x') }}" },
    .{ .accepted = true, .source = "{{ a|default:'x'|upper }}" },
    .{ .accepted = true, .source = "{{ a|default:'x' |upper }}" },
    .{ .accepted = true, .source = "{{ a |default:'x' }}" },
    .{ .accepted = true, .source = "{{ a| default:'x' }}" },
    .{ .accepted = false, .source = "{{ a|default :'x' }}" },
    .{ .accepted = true, .source = "{{ a|date:'Y'|default:'' }}" },
    .{ .accepted = true, .source = "{# {{ a b }} #}" },
    .{ .accepted = true, .source = "{% comment %}{{ }}{% endcomment %}" },
    .{ .accepted = true, .source = "{% verbatim %}{{ a b }}{% endverbatim %}" },
    .{ .accepted = true, .source = "{% blocktranslate %}{{ a b }}{% endblocktranslate %}" },
    .{ .accepted = true, .source = "{% blocktranslate %}{{ }}{% endblocktranslate %}" },
    .{ .accepted = false, .source = "{% blocktranslate %}{% %}{% endblocktranslate %}" },
    .{ .accepted = false, .source = "<p class=\"{{ a b }}\"></p>" },
    .{ .accepted = true, .source = "<p class=\"{{ a }}\"></p>" },
    .{ .accepted = false, .source = "<script>{{ a b }}</script>" },
    .{ .accepted = true, .source = "<script>{{ a }}</script>" },
    .{ .accepted = false, .source = "<style>{{ a b }}</style>" },
    .{ .accepted = true, .source = "<p {{ a }}></p>" },
    .{ .accepted = false, .source = "<!-- {{ a b }} -->" },
    .{ .accepted = false, .source = "{% if a %}{{ a b }}{% endif %}" },
    .{ .accepted = false, .source = "{{ a }}{{ }}{{ b }}" },
};

const cases_extends = [_]Case{
    .{ .accepted = true, .source = "{% extends 'a.html' %}" },
    .{ .accepted = true, .source = "  {% extends 'a.html' %}" },
    .{ .accepted = true, .source = "text\n{# c #}\n{% extends 'a.html' %}" },
    .{ .accepted = true, .source = "{# c #}{% extends 'a.html' %}{% block a %}{% endblock %}" },
    .{ .accepted = false, .source = "{% load static %}{% extends 'base.html' %}" },
    .{ .accepted = false, .source = "{{ a }}{% extends 'base.html' %}" },
    .{ .accepted = false, .source = "{% comment %}x{% endcomment %}{% extends 'base.html' %}" },
    .{ .accepted = false, .source = "{% verbatim %}x{% endverbatim %}{% extends 'base.html' %}" },
    .{ .accepted = false, .source = "{% extends 'a.html' %}{% extends 'b.html' %}" },
    .{
        .accepted = false,
        .source = "{% extends 'a.html' %}{% block a %}{% extends 'b.html' %}{% endblock %}",
    },
    .{ .accepted = false, .source = "{% block a %}{% extends 'b.html' %}{% endblock %}" },
    .{ .accepted = false, .source = "{% if a %}{% extends 'b.html' %}{% endif %}" },
    .{ .accepted = true, .source = "{% extends 'a.html' %}{{ a }}" },
    .{
        .accepted = true,
        .source = "{% extends 'a.html' %}{% comment %}{% extends 'b.html' %}{% endcomment %}",
    },
    .{ .accepted = true, .source = "{% extends a|default:'b.html' %}" },
    .{ .accepted = false, .source = "{% extends %}" },
    .{ .accepted = false, .source = "{% extends 'a' 'b' %}" },
    .{ .accepted = false, .source = "{% extends a b %}" },
    .{ .accepted = false, .source = "{% extends 'a.html' only %}" },
    .{ .accepted = false, .source = "{% extends 'a\" %}" },
    .{ .accepted = false, .source = "{% extends _a %}" },
    .{ .accepted = true, .source = "<p>x</p>{% extends 'a.html' %}" },
    .{ .accepted = false, .source = "{% block a %}{% endblock %}{% block a %}{% endblock %}" },
    .{ .accepted = false, .source = "{% block a %}{% block a %}{% endblock %}{% endblock %}" },
    .{
        .accepted = false,
        .source = "{% if x %}{% block a %}{% endblock %}{% else %}{% block a %}{% endblock %}" ++
            "{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% extends 'a.html' %}{% block a %}{% endblock %}{% block a %}{% endblock %}",
    },
    .{ .accepted = true, .source = "{% block a %}{% endblock %}{% block b %}{% endblock %}" },
    .{ .accepted = true, .source = "{% block a %}{% endblock a %}{% block A %}{% endblock %}" },
    .{
        .accepted = false,
        .source = "{% partialdef p %}a{% endpartialdef %}{% partialdef p %}b{% endpartialdef %}",
    },
    .{
        .accepted = false,
        .source = "{% partialdef p %}{% partialdef p %}{% endpartialdef %}{% endpartialdef %}",
    },
    .{
        .accepted = true,
        .source = "{% block p %}{% endblock %}{% partialdef p %}b{% endpartialdef %}",
    },
    .{
        .accepted = true,
        .source = "{% partialdef p inline %}a{% endpartialdef %}{% partialdef q %}" ++
            "b{% endpartialdef %}",
    },
    .{
        .accepted = false,
        .source = "{% partialdef p inline %}a{% endpartialdef %}{% partialdef p %}" ++
            "b{% endpartialdef %}",
    },
    .{ .accepted = true, .source = "{% partialdef 'a b' %}x{% endpartialdef 'a b' %}" },
    .{
        .accepted = false,
        .source = "{% partialdef 'a b' %}x{% endpartialdef %}{% partialdef 'a b' %}" ++
            "y{% endpartialdef %}",
    },
    .{
        .accepted = true,
        .source = "{% comment %}{% block a %}{% endblock %}{% endcomment %}{% block a %}" ++
            "{% endblock %}",
    },
    .{
        .accepted = true,
        .source = "{% verbatim %}{% block a %}{% endblock %}{% endverbatim %}{% block a %}" ++
            "{% endblock %}",
    },
};

const cases_carriage = [_]Case{
    .{ .accepted = true, .source = "{{ a\r }}" },
    .{ .accepted = true, .source = "{# a\r #}" },
    .{ .accepted = true, .source = "{% if a\r %}x{% endif %}" },
    .{ .accepted = true, .source = "{% if\ra %}x{% endif %}" },
    .{ .accepted = false, .source = "{{ a\rb }}" },
    .{ .accepted = true, .source = "{{ a\r|upper }}" },
    .{ .accepted = true, .source = "{% if a\r%}x{% endif %}" },
    .{ .accepted = true, .source = "{%\rif a %}x{% endif %}" },
    .{ .accepted = true, .source = "{% if a %}x{% endif\r %}" },
    .{ .accepted = true, .source = "{% if a %}\r\nx{% endif %}" },
    .{ .accepted = true, .source = "{{ a\n }}" },
    .{ .accepted = false, .source = "{% if a\n %}x{% endif %}" },
    .{ .accepted = true, .source = "{% block a\r %}{% endblock a %}" },
    .{ .accepted = false, .source = "{% block a %}{% endblock\ra %}" },
    .{ .accepted = true, .source = "{% comment %}x{% endcomment\r %}" },
    .{ .accepted = true, .source = "{% verbatim %}{{ a b }}{% endverbatim\r %}" },
    .{ .accepted = false, .source = "{% verbatim\rx %}{{ a b }}{% endverbatim %}" },
    .{ .accepted = true, .source = "{% for x\rin y %}{% endfor %}" },
    .{ .accepted = true, .source = "{% with a=1\rb=2 %}{% endwith %}" },
    .{ .accepted = true, .source = "{{ 'a\rb' }}" },
    .{ .accepted = true, .source = "{% if a %}\r{% else %}\r{% endif %}" },
    .{ .accepted = true, .source = "<p class=\"{{ a\r }}\"></p>" },
};

const cases_arguments = [_]Case{
    .{ .accepted = false, .source = "{% if %}{% endif %}" },
    .{ .accepted = false, .source = "{% if a %}{% elif %}{% endif %}" },
    .{ .accepted = false, .source = "{% if a b %}{% endif %}" },
    .{ .accepted = false, .source = "{% if a and %}{% endif %}" },
    .{ .accepted = false, .source = "{% if and a %}{% endif %}" },
    .{ .accepted = false, .source = "{% if not %}{% endif %}" },
    .{ .accepted = true, .source = "{% if not a %}{% endif %}" },
    .{ .accepted = true, .source = "{% if not not a %}{% endif %}" },
    .{ .accepted = true, .source = "{% if a not in b %}{% endif %}" },
    .{ .accepted = true, .source = "{% if a is not b %}{% endif %}" },
    .{ .accepted = true, .source = "{% if a is not not b %}{% endif %}" },
    .{ .accepted = true, .source = "{% if a == b or c != d and not e %}{% endif %}" },
    .{ .accepted = false, .source = "{% if a in %}{% endif %}" },
    .{ .accepted = false, .source = "{% if a not b %}{% endif %}" },
    .{ .accepted = true, .source = "{% if a > b >= c < d <= e %}{% endif %}" },
    .{ .accepted = true, .source = "{% if a|length > 1 %}{% endif %}" },
    .{ .accepted = true, .source = "{% if a|default:'x y' == 'x y' %}{% endif %}" },
    .{ .accepted = false, .source = "{% if a==b %}{% endif %}" },
    .{ .accepted = false, .source = "{% if (a) %}{% endif %}" },
    .{ .accepted = false, .source = "{% if a %}{% elif b c %}{% endif %}" },
    .{ .accepted = true, .source = "{% if a %}{% elif not b %}{% endif %}" },
    .{ .accepted = false, .source = "{% if not in a %}{% endif %}" },
    .{ .accepted = false, .source = "{% if a is %}{% endif %}" },
    .{ .accepted = false, .source = "{% if _a %}{% endif %}" },
    .{ .accepted = false, .source = "{% for %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for x %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for x in %}{% endfor %}" },
    .{ .accepted = true, .source = "{% for x in y %}{% endfor %}" },
    .{ .accepted = true, .source = "{% for x in y reversed %}{% endfor %}" },
    .{ .accepted = true, .source = "{% for x, y in z %}{% endfor %}" },
    .{ .accepted = true, .source = "{% for x,y in z %}{% endfor %}" },
    .{ .accepted = true, .source = "{% for x , y in z %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for x y in z %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for x, in z %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for 'x' in z %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for x|y in z %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for x on z %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for x in y z %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for x in reversed %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for in in reversed %}{% endfor %}" },
    .{ .accepted = true, .source = "{% for x in y|default:'a b' %}{% endfor %}" },
    .{ .accepted = true, .source = "{% for x in y. %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for x in _y %}{% endfor %}" },
    .{ .accepted = false, .source = "{% for x, ,y in z %}{% endfor %}" },
    .{ .accepted = false, .source = "{% with %}{% endwith %}" },
    .{ .accepted = true, .source = "{% with a=1 %}{% endwith %}" },
    .{ .accepted = true, .source = "{% with a=1 b=c.d %}{% endwith %}" },
    .{ .accepted = false, .source = "{% with a %}{% endwith %}" },
    .{ .accepted = false, .source = "{% with a=1 b %}{% endwith %}" },
    .{ .accepted = true, .source = "{% with 1 as a %}{% endwith %}" },
    .{ .accepted = true, .source = "{% with 1 as a and 2 as b %}{% endwith %}" },
    .{ .accepted = false, .source = "{% with 1 as a 2 as b %}{% endwith %}" },
    .{ .accepted = true, .source = "{% with 1 as a and %}{% endwith %}" },
    .{ .accepted = false, .source = "{% with 1 as a and 2 %}{% endwith %}" },
    .{ .accepted = false, .source = "{% with a=_b %}{% endwith %}" },
    .{ .accepted = false, .source = "{% with a= %}{% endwith %}" },
    .{ .accepted = false, .source = "{% with a=b=c %}{% endwith %}" },
    .{ .accepted = true, .source = "{% with a=1 a=2 %}{% endwith %}" },
    .{ .accepted = false, .source = "{% with a=1 1 as b %}{% endwith %}" },
    .{ .accepted = false, .source = "{% block %}{% endblock %}" },
    .{ .accepted = false, .source = "{% block a b %}{% endblock %}" },
    .{ .accepted = false, .source = "{% block 'a b' %}{% endblock %}" },
    .{ .accepted = false, .source = "{% autoescape maybe %}{% endautoescape %}" },
    .{ .accepted = false, .source = "{% autoescape %}{% endautoescape %}" },
    .{ .accepted = false, .source = "{% autoescape on off %}{% endautoescape %}" },
    .{ .accepted = true, .source = "{% autoescape off %}{% endautoescape %}" },
    .{ .accepted = false, .source = "{% filter escape %}a{% endfilter %}" },
    .{ .accepted = false, .source = "{% filter safe %}a{% endfilter %}" },
    .{ .accepted = false, .source = "{% filter upper|escape %}a{% endfilter %}" },
    .{ .accepted = true, .source = "{% filter upper %}a{% endfilter %}" },
    .{ .accepted = true, .source = "{% filter upper|lower %}a{% endfilter %}" },
    .{ .accepted = true, .source = "{% filter force_escape %}a{% endfilter %}" },
    .{ .accepted = false, .source = "{% filter %}a{% endfilter %}" },
    .{ .accepted = false, .source = "{% filter upper lower %}a{% endfilter %}" },
    .{ .accepted = true, .source = "{% filter default:'x' %}a{% endfilter %}" },
    .{ .accepted = true, .source = "{% filter upper | lower %}a{% endfilter %}" },
    .{ .accepted = false, .source = "{% filter |upper %}a{% endfilter %}" },
    .{ .accepted = false, .source = "{% filter upper: %}a{% endfilter %}" },
    .{ .accepted = false, .source = "{% include %}" },
    .{ .accepted = true, .source = "{% include 'a.html' %}" },
    .{ .accepted = true, .source = "{% include 'a.html' only %}" },
    .{ .accepted = false, .source = "{% include 'a.html' only only %}" },
    .{ .accepted = true, .source = "{% include 'a.html' with x=1 %}" },
    .{ .accepted = true, .source = "{% include 'a.html' with x=1 only %}" },
    .{ .accepted = true, .source = "{% include 'a.html' only with x=1 y=2 %}" },
    .{ .accepted = false, .source = "{% include 'a.html' with x=1 with y=2 %}" },
    .{ .accepted = false, .source = "{% include 'a.html' with %}" },
    .{ .accepted = false, .source = "{% include 'a.html' with 1 as x %}" },
    .{ .accepted = false, .source = "{% include 'a.html' foo %}" },
    .{ .accepted = true, .source = "{% include a|default:'b.html' %}" },
    .{ .accepted = false, .source = "{% include 'a.html' with x=_y %}" },
    .{ .accepted = false, .source = "{% include _a %}" },
    .{ .accepted = false, .source = "{% cycle %}" },
    .{ .accepted = false, .source = "{% cycle a %}" },
    .{ .accepted = true, .source = "{% cycle 'a' 'b' %}" },
    .{ .accepted = true, .source = "{% cycle 'a' 'b' as c %}{% cycle c %}" },
    .{ .accepted = true, .source = "{% cycle 'a' 'b' as c silent %}{% cycle c %}" },
    .{ .accepted = false, .source = "{% cycle 'a' 'b' as c loud %}" },
    .{ .accepted = false, .source = "{% cycle c %}{% cycle 'a' 'b' as c %}" },
    .{ .accepted = false, .source = "{% cycle a as b %}{% cycle b %}" },
    .{ .accepted = false, .source = "{% cycle 'a' _b %}" },
    .{ .accepted = false, .source = "{% resetcycle %}" },
    .{ .accepted = true, .source = "{% cycle 'a' 'b' %}{% resetcycle %}" },
    .{ .accepted = true, .source = "{% cycle 'a' 'b' as c %}{% resetcycle c %}" },
    .{ .accepted = false, .source = "{% cycle 'a' 'b' %}{% resetcycle c %}" },
    .{ .accepted = false, .source = "{% cycle 'a' 'b' as c %}{% resetcycle c d %}" },
    .{ .accepted = false, .source = "{% firstof %}" },
    .{ .accepted = true, .source = "{% firstof a %}" },
    .{ .accepted = true, .source = "{% firstof a b 'c' %}" },
    .{ .accepted = true, .source = "{% firstof a as x %}" },
    .{ .accepted = true, .source = "{% firstof as x %}" },
    .{ .accepted = false, .source = "{% firstof a _b %}" },
    .{ .accepted = true, .source = "{% ifchanged %}x{% endifchanged %}" },
    .{ .accepted = true, .source = "{% ifchanged a b %}x{% endifchanged %}" },
    .{ .accepted = false, .source = "{% ifchanged _a %}x{% endifchanged %}" },
    .{ .accepted = false, .source = "{% now %}" },
    .{ .accepted = true, .source = "{% now 'Y' %}" },
    .{ .accepted = true, .source = "{% now 'Y' as y %}" },
    .{ .accepted = false, .source = "{% now 'Y' 'm' %}" },
    .{ .accepted = true, .source = "{% now Y %}" },
    .{ .accepted = false, .source = "{% now 'Y' as %}" },
    .{ .accepted = false, .source = "{% now as y %}" },
    .{ .accepted = true, .source = "{% regroup a by b as c %}" },
    .{ .accepted = false, .source = "{% regroup a by b %}" },
    .{ .accepted = false, .source = "{% regroup a on b as c %}" },
    .{ .accepted = false, .source = "{% regroup a by b to c %}" },
    .{ .accepted = false, .source = "{% regroup _a by b as c %}" },
    .{ .accepted = true, .source = "{% regroup a by b|lower as c %}" },
    .{ .accepted = false, .source = "{% regroup a by _b as c %}" },
    .{ .accepted = false, .source = "{% regroup a by b as 'c' %}" },
    .{ .accepted = true, .source = "{% templatetag openblock %}" },
    .{ .accepted = false, .source = "{% templatetag %}" },
    .{ .accepted = false, .source = "{% templatetag open %}" },
    .{ .accepted = false, .source = "{% templatetag openblock closeblock %}" },
    .{ .accepted = false, .source = "{% url %}" },
    .{ .accepted = true, .source = "{% url 'a' %}" },
    .{ .accepted = true, .source = "{% url 'a' b c=d %}" },
    .{ .accepted = true, .source = "{% url 'a' as x %}" },
    .{ .accepted = true, .source = "{% url 'a' b as x %}" },
    .{ .accepted = false, .source = "{% url 'a' _b %}" },
    .{ .accepted = false, .source = "{% url 'a' c= %}" },
    .{ .accepted = false, .source = "{% url 'a' c=_d %}" },
    .{ .accepted = true, .source = "{% url a.b %}" },
    .{ .accepted = true, .source = "{% widthratio a b 100 %}" },
    .{ .accepted = false, .source = "{% widthratio a b %}" },
    .{ .accepted = true, .source = "{% widthratio a b 100 as w %}" },
    .{ .accepted = false, .source = "{% widthratio a b 100 to w %}" },
    .{ .accepted = false, .source = "{% widthratio a b 100 c %}" },
    .{ .accepted = false, .source = "{% widthratio a b _c %}" },
    .{ .accepted = true, .source = "{% lorem %}" },
    .{ .accepted = true, .source = "{% lorem 2 w %}" },
    .{ .accepted = true, .source = "{% lorem 2 w random %}" },
    .{ .accepted = true, .source = "{% lorem random %}" },
    .{ .accepted = false, .source = "{% lorem 2 3 %}" },
    .{ .accepted = false, .source = "{% lorem x y z %}" },
    .{ .accepted = true, .source = "{% lorem w %}" },
    .{ .accepted = false, .source = "{% lorem _x %}" },
    .{ .accepted = false, .source = "{% partial %}" },
    .{ .accepted = false, .source = "{% partial p %}" },
    .{ .accepted = true, .source = "{% partial p %}{% partialdef p %}{% endpartialdef %}" },
    .{ .accepted = true, .source = "{% partialdef p %}{% endpartialdef %}{% partial p %}" },
    .{ .accepted = false, .source = "{% partial a b %}" },
    .{ .accepted = false, .source = "{% partialdef %}{% endpartialdef %}" },
    .{ .accepted = true, .source = "{% partialdef p inline %}{% endpartialdef %}" },
    .{ .accepted = false, .source = "{% partialdef p other %}{% endpartialdef %}" },
    .{ .accepted = false, .source = "{% partialdef p inline x %}{% endpartialdef %}" },
    .{ .accepted = true, .source = "{% querystring %}" },
    .{ .accepted = true, .source = "{% querystring a b=c %}" },
    .{ .accepted = false, .source = "{% querystring b=c a %}" },
    .{ .accepted = false, .source = "{% querystring b=c b=d %}" },
    .{ .accepted = true, .source = "{% querystring a as x %}" },
    .{ .accepted = false, .source = "{% querystring _a %}" },
    .{ .accepted = false, .source = "{% querystring b=_c %}" },
    .{ .accepted = true, .source = "{% csp_nonce_attr %}" },
    .{ .accepted = true, .source = "{% csp_nonce_attr 'print' %}" },
    .{ .accepted = true, .source = "{% csp_nonce_attr media='print' %}" },
    .{ .accepted = false, .source = "{% csp_nonce_attr 'a' 'b' %}" },
    .{ .accepted = false, .source = "{% csp_nonce_attr other=1 %}" },
    .{ .accepted = true, .source = "{% csp_nonce_attr as x %}" },
    .{ .accepted = true, .source = "{% csp_nonce_attr 'a' media='b' %}" },
    .{ .accepted = false, .source = "{% csp_nonce_attr media='a' media='b' %}" },
    .{ .accepted = true, .source = "{% get_current_language as l %}" },
    .{ .accepted = false, .source = "{% get_current_language %}" },
    .{ .accepted = false, .source = "{% get_current_language as %}" },
    .{ .accepted = false, .source = "{% get_current_language l %}" },
    .{ .accepted = false, .source = "{% get_current_language as l m %}" },
    .{ .accepted = true, .source = "{% get_available_languages as l %}" },
    .{ .accepted = true, .source = "{% get_current_language_bidi as b %}" },
    .{ .accepted = true, .source = "{% get_language_info for 'de' as l %}" },
    .{ .accepted = true, .source = "{% get_language_info for a.b as l %}" },
    .{ .accepted = false, .source = "{% get_language_info for 'de' %}" },
    .{ .accepted = false, .source = "{% get_language_info 'de' as l %}" },
    .{ .accepted = false, .source = "{% get_language_info for _x as l %}" },
    .{ .accepted = true, .source = "{% get_language_info_list for langs as l %}" },
    .{ .accepted = true, .source = "{% language 'de' %}x{% endlanguage %}" },
    .{ .accepted = false, .source = "{% language %}x{% endlanguage %}" },
    .{ .accepted = false, .source = "{% language 'de' 'fr' %}x{% endlanguage %}" },
    .{ .accepted = true, .source = "{% translate 'x' %}" },
    .{ .accepted = false, .source = "{% translate %}" },
    .{ .accepted = true, .source = "{% translate 'x' noop %}" },
    .{ .accepted = false, .source = "{% translate 'x' noop noop %}" },
    .{ .accepted = true, .source = "{% translate 'x' context 'c' %}" },
    .{ .accepted = false, .source = "{% translate 'x' context %}" },
    .{ .accepted = false, .source = "{% translate 'x' context as %}" },
    .{ .accepted = false, .source = "{% translate 'x' context noop %}" },
    .{ .accepted = true, .source = "{% translate 'x' as y %}" },
    .{ .accepted = false, .source = "{% translate 'x' as %}" },
    .{ .accepted = false, .source = "{% translate 'x' foo %}" },
    .{ .accepted = true, .source = "{% translate 'x' context 'c' as y noop %}" },
    .{ .accepted = true, .source = "{% trans 'x' %}" },
    .{ .accepted = false, .source = "{% translate _x %}" },
    .{ .accepted = true, .source = "{% blocktranslate with a=b c=d %}x{% endblocktranslate %}" },
    .{ .accepted = false, .source = "{% blocktranslate with %}x{% endblocktranslate %}" },
    .{ .accepted = true, .source = "{% blocktranslate with b as a %}x{% endblocktranslate %}" },
    .{
        .accepted = true,
        .source = "{% blocktranslate with b as a and c as d %}x{% endblocktranslate %}",
    },
    .{
        .accepted = false,
        .source = "{% blocktranslate count a=b c=d %}x{% plural %}y{% endblocktranslate %}",
    },
    .{
        .accepted = true,
        .source = "{% blocktranslate count a=1 a=2 %}x{% plural %}y{% endblocktranslate %}",
    },
    .{ .accepted = true, .source = "{% blocktranslate context 'c' %}x{% endblocktranslate %}" },
    .{ .accepted = false, .source = "{% blocktranslate context %}x{% endblocktranslate %}" },
    .{ .accepted = true, .source = "{% blocktranslate trimmed %}x{% endblocktranslate %}" },
    .{
        .accepted = false,
        .source = "{% blocktranslate trimmed trimmed %}x{% endblocktranslate %}",
    },
    .{ .accepted = true, .source = "{% blocktranslate asvar v %}x{% endblocktranslate %}" },
    .{ .accepted = false, .source = "{% blocktranslate asvar %}x{% endblocktranslate %}" },
    .{ .accepted = false, .source = "{% blocktranslate foo %}x{% endblocktranslate %}" },
    .{ .accepted = true, .source = "{% blocktranslate with a as count %}x{% endblocktranslate %}" },
    .{
        .accepted = false,
        .source = "{% blocktranslate with a as count %}x{% plural %}y{% endblocktranslate %}",
    },
    .{ .accepted = false, .source = "{% blocktranslate with a=_b %}x{% endblocktranslate %}" },
    .{
        .accepted = true,
        .source = "{% blocktranslate count n=c with a=b %}x{% plural %}y{% endblocktranslate %}",
    },
    .{
        .accepted = false,
        .source = "{% blocktranslate count %}x{% plural %}y{% endblocktranslate %}",
    },
    .{ .accepted = false, .source = "{% static %}" },
    .{ .accepted = true, .source = "{% static 'a.png' %}" },
    .{ .accepted = true, .source = "{% static 'a.png' as u %}" },
    .{ .accepted = false, .source = "{% static as u %}" },
    .{ .accepted = true, .source = "{% static 'a.png' 'b' %}" },
    .{ .accepted = false, .source = "{% static _a %}" },
    .{ .accepted = true, .source = "{% get_static_prefix %}" },
    .{ .accepted = true, .source = "{% get_static_prefix as p %}" },
    .{ .accepted = false, .source = "{% get_static_prefix p %}" },
    .{ .accepted = false, .source = "{% get_static_prefix as %}" },
    .{ .accepted = true, .source = "{% get_media_prefix as p x %}" },
    .{ .accepted = false, .source = "{% cache %}x{% endcache %}" },
    .{ .accepted = false, .source = "{% cache 500 %}x{% endcache %}" },
    .{ .accepted = true, .source = "{% cache 500 sidebar %}x{% endcache %}" },
    .{ .accepted = true, .source = "{% cache 500 sidebar a b %}x{% endcache %}" },
    .{ .accepted = true, .source = "{% cache 500 sidebar using='c' %}x{% endcache %}" },
    .{ .accepted = false, .source = "{% cache 500 sidebar a using=_c %}x{% endcache %}" },
    .{ .accepted = false, .source = "{% cache _t sidebar %}x{% endcache %}" },
    .{ .accepted = true, .source = "{% cache 500 'side bar' %}x{% endcache %}" },
    .{ .accepted = false, .source = "{% cache 500 sidebar _a %}x{% endcache %}" },
    .{ .accepted = true, .source = "{% cache 500 using='c' %}x{% endcache %}" },
    .{ .accepted = true, .source = "{% localize %}x{% endlocalize %}" },
    .{ .accepted = true, .source = "{% localize on %}x{% endlocalize %}" },
    .{ .accepted = false, .source = "{% localize maybe %}x{% endlocalize %}" },
    .{ .accepted = false, .source = "{% localize on off %}x{% endlocalize %}" },
    .{ .accepted = true, .source = "{% localtime off %}x{% endlocaltime %}" },
    .{ .accepted = true, .source = "{% timezone 'UTC' %}x{% endtimezone %}" },
    .{ .accepted = false, .source = "{% timezone %}x{% endtimezone %}" },
    .{ .accepted = true, .source = "{% get_current_timezone as tz %}" },
    .{ .accepted = false, .source = "{% get_current_timezone %}" },
    .{ .accepted = true, .source = "{% csrf_token x %}" },
    .{ .accepted = true, .source = "{% debug x %}" },
    .{ .accepted = true, .source = "{% spaceless x %}y{% endspaceless %}" },
    .{ .accepted = true, .source = "{% comment 'note' %}x{% endcomment %}" },
};

const cases_comments = [_]Case{
    .{ .accepted = true, .source = "{% blocktranslate %}x{# endblocktranslate #}" },
    .{
        .accepted = false,
        .source = "{% blocktranslate %}x{# endblocktranslate #}{% endblocktranslate %}",
    },
    .{
        .accepted = true,
        .source = "{% blocktranslate count c=n %}one{# plural #}many{% endblocktranslate %}",
    },
    .{
        .accepted = true,
        .source = "{% blocktranslate count c=n %}one{% plural %}many{# endblocktranslate #}",
    },
    .{
        .accepted = true,
        .source = "{% blocktranslate count c=n %}one{# plural #}many{# endblocktranslate #}",
    },
    .{ .accepted = false, .source = "{% blocktranslate %}x{# note #}{% endblocktranslate %}" },
    .{ .accepted = true, .source = "{% blocktrans %}x{# endblocktrans #}" },
    .{ .accepted = true, .source = "{% blocktranslate %}x{#endblocktranslate#}" },
    .{ .accepted = true, .source = "{% blocktranslate %}x{# endblocktranslate #}y" },
    .{
        .accepted = false,
        .source = "{% blocktranslate %}x{# endblocktrans #}{% endblocktranslate %}",
    },
    .{ .accepted = false, .source = "{% blocktranslate %}x{# plural #}{% endblocktranslate %}" },
    .{
        .accepted = false,
        .source = "{% blocktranslate count c=n %}a{# plural #}b{% plural %}" ++
            "c{% endblocktranslate %}",
    },
    .{
        .accepted = false,
        .source = "{% blocktranslate count c=n %}a{# plural x #}b{% endblocktranslate %}",
    },
    .{
        .accepted = false,
        .source = "{% blocktranslate %}x{# endblocktranslate x #}{% endblocktranslate %}",
    },
    .{ .accepted = false, .source = "{% blocktranslate %}x{##}{% endblocktranslate %}" },
    .{ .accepted = true, .source = "{# endblocktranslate #}" },
    .{ .accepted = true, .source = "{# plural #}{% if a %}{# endif #}{% endif %}" },
    .{ .accepted = false, .source = "{% if a %}{# endif #}" },
    .{
        .accepted = true,
        .source = "{% blocktranslate %}{# endblocktranslate #}{% if a %}{% endif %}",
    },
    .{ .accepted = false, .source = "{% blocktranslate %}{% if a %}{# endblocktranslate #}" },
    .{ .accepted = true, .source = "{% for x in y %}{# empty #}{% endfor %}" },
};

const cases_branches = [_]Branched{
    .{
        .renderings = &.{
            "<div></div>",
            "<div class=\"b\"></div>",
        },
        .source = "{% if a %}<div>{% else %}<div class=\"b\">{% endif %}</div>",
    },
    .{
        .renderings = &.{
            "<div></div>",
        },
        .source = "{% ifchanged a %}<div>{% else %}<div class=\"b\">{% endifchanged %}</div>",
    },
    .{
        .renderings = &.{
            "<div>x</div>",
            "<section>x</section>",
            "<span>x</span>",
        },
        .source = "{% if a %}<div>{% elif b %}<section>{% else %}<span>" ++
            "{% endif %}x{% if a %}</div>{% elif b %}</section>" ++
            "{% else %}</span>{% endif %}",
    },
    .{
        .renderings = &.{
            "<ul></ul><p>none</p><ul></ul>",
            "<ul><li>1</li></ul>",
            "<ul><li>1</li><li>2</li></ul>",
        },
        .source = "<ul>{% for x in a %}<li>{{ x }}</li>{% empty %}</ul>" ++
            "<p>none</p><ul>{% endfor %}</ul>",
    },
    .{
        .renderings = &.{
            "<ul><li>x</li></ul>",
            "<ul><li>y</li></ul>",
        },
        .source = "<ul>{% if a %}<li>x{% else %}<li>y{% endif %}</li></ul>",
    },
    .{
        .renderings = &.{
            "<div></div><div></div>",
            "<div></div>",
        },
        .source = "<div>{% if a %}</div><div>{% else %}{% endif %}</div>",
    },
    .{
        .renderings = &.{
            "<div></div>",
        },
        .source = "<div>{% if a %}</div>{% else %}</div>{% endif %}",
    },
    .{
        .renderings = &.{
            "<b><i>x</i></b>",
            "<b><u>x</u></b>",
            "<s>x</s>",
        },
        .source = "{% if a %}<b>{% if b %}<i>{% else %}<u>{% endif %}" ++
            "{% else %}<s>{% endif %}x{% if a %}{% if b %}</i>" ++
            "{% else %}</u>{% endif %}</b>{% else %}</s>{% endif %}",
    },
    .{
        .renderings = &.{
            "<ul><li class=\"x\">a<li>c</li></ul>",
            "<ul><li>b<li>c</li></ul>",
        },
        .source = "<ul>{% if a %}<li class=\"x\">a{% else %}<li>b{% endif %}<li>c</li></ul>",
    },
    .{
        .renderings = &.{
            "<div><p></p></div>",
            "<p></p>",
        },
        .source = "{% if a %}<div><p>{% else %}<p>{% endif %}</p>{% if a %}</div>{% endif %}",
    },
    .{
        .renderings = &.{
            "<div><div>x</div></div>",
            "<div><span>x</span></div>",
        },
        .source = "<div>{% if a %}<div>{% else %}<span>{% endif %}x" ++
            "{% if a %}</div>{% else %}</span>{% endif %}</div>",
    },
    .{
        .renderings = &.{
            "<div><div>x</div></div>",
            "<div><p>x</p></div>",
            "<span><div>x</div></span>",
            "<span><p>x</p></span>",
        },
        .source = "{% if a %}<div>{% else %}<span>{% endif %}{% if b %}" ++
            "<div>{% else %}<p>{% endif %}x{% if b %}</div>{% else %}" ++
            "</p>{% endif %}{% if a %}</div>{% else %}</span>{% endif %}",
    },
    .{
        .renderings = &.{
            "<b>one</b>",
            "<b>many</b>",
        },
        .source = "{% blocktranslate count c=n %}<b>one{% plural %}<b>many" ++
            "{% endblocktranslate %}</b>",
    },
    .{
        .renderings = &.{
            "<p>a<div>c</div>",
            "<p>b<div>c</div>",
        },
        .source = "{% if a %}<p>a{% else %}<p>b{% endif %}<div>c</div>",
    },
    .{
        .renderings = &.{
            "<div id=\"x\"></div>",
            "<div id=\"y\"></div>",
        },
        .source = "<div {% if a %}id=\"x\"{% else %}id=\"y\"{% endif %}></div>",
    },
    .{
        .renderings = &.{
            "<div>",
            "<p>x</p>",
        },
        .source = "{% if a %}<div>{% else %}<p>x</p>{% endif %}",
    },
    .{
        .renderings = &.{
            "<div></div></div>",
        },
        .source = "{% if a %}<div>{% else %}<div>{% endif %}</div></div>",
    },
    .{
        .renderings = &.{
            "<section><div></section>",
            "<section><p>x</p></section>",
        },
        .source = "<section>{% if a %}<div>{% else %}<p>x</p>{% endif %}</section>",
    },
    .{
        .renderings = &.{
            "<div>",
            "<div>x</div>",
        },
        .source = "{% if a %}<div>{% else %}<div>x</div>{% endif %}",
    },
    .{
        .renderings = &.{
            "<div></div><div>",
            "<div></div>",
        },
        .source = "<div>{% if a %}</div><div>{% else %}</div>{% endif %}",
    },
    .{
        .renderings = &.{
            "<div></span>",
            "<span></span>",
        },
        .source = "{% if a %}<div>{% else %}<span>{% endif %}</span>",
    },
    .{
        .renderings = &.{
            "<ul class=\"e\"></ul>",
            "<ul></ul>",
            "<ul><ul></ul>",
        },
        .source = "{% for x in a %}<ul>{% empty %}<ul class=\"e\">{% endfor %}</ul>",
    },
    .{
        .renderings = &.{
            "<div></div>",
            "<div></div></div>",
        },
        .source = "<div>{% for x in a %}</div>{% empty %}</div>{% endfor %}",
    },
    .{
        .renderings = &.{
            "<ul><li>a</li></ul>",
            "<ul><li>a</li><li>1</li></ul>",
            "<ul><li>a</li><li>1</li><li>2</li></ul>",
        },
        .source = "<ul><li>a{% for x in b %}</li><li>{{ x }}{% empty %}{% endfor %}</li></ul>",
    },
    .{
        .renderings = &.{
            "<div></div>",
            "<div></div><div></div>",
            "<div></div><div></div><div></div>",
        },
        .source = "<div>{% for x in a %}</div><div>{% empty %}{% endfor %}</div>",
    },
    .{
        .renderings = &.{
            "<ul><li>a</li><li>none</li></ul>",
            "<ul><li>a</li><li>1</li></ul>",
            "<ul><li>a</li><li>1</li><li>2</li></ul>",
        },
        .source = "<ul><li>a{% for x in b %}</li><li>{{ x }}{% empty %}</li>" ++
            "<li>none{% endfor %}</li></ul>",
    },
    .{
        .renderings = &.{
            "<p>none</p>",
            "<div>",
            "<div><div>",
        },
        .source = "{% for x in a %}<div>{% empty %}<p>none</p>{% endfor %}",
    },
};

const cases_loops = [_]Branched{
    .{
        .renderings = &.{
            "</div>",
            "<div></div>",
            "<div><div></div>",
        },
        .source = "{% for x in a %}<div>{% endfor %}</div>",
    },
    .{
        .renderings = &.{
            "<div>",
            "<div></div>",
            "<div></div></div>",
        },
        .source = "<div>{% for x in a %}</div>{% endfor %}",
    },
    .{
        .renderings = &.{
            "<div></div>",
            "<div></div></div>",
            "<div></div></div></div>",
        },
        .source = "<div>{% for x in a %}</div>{% endfor %}</div>",
    },
    .{
        .renderings = &.{
            "<div></div></div>",
            "<div><div></div></div>",
            "<div><div><div></div></div>",
        },
        .source = "<div>{% for x in a %}<div>{% endfor %}</div></div>",
    },
    .{
        .renderings = &.{
            "<div></div>",
            "<div><div></div>",
        },
        .source = "{% for x in a %}<div>{% empty %}<div>{% endfor %}</div>",
    },
    .{
        .renderings = &.{
            "<div></div>",
            "<p>x</p></div>",
            "<p>x</p><p>x</p></div>",
        },
        .source = "{% for x in a %}<p>x</p>{% empty %}<div>{% endfor %}</div>",
    },
    .{
        .renderings = &.{
            "<div></div>",
            "<div></div></div>",
        },
        .source = "<div>{% for x in a %}</div>{% empty %}</div>{% endfor %}",
    },
    .{
        .renderings = &.{
            "<div>x</div>",
            "<div></div></div>",
        },
        .source = "<div>{% for x in a %}x{% empty %}</div>{% endfor %}</div>",
    },
    .{
        .renderings = &.{
            "</div>",
            "<div></div>",
            "<div><div></div>",
        },
        .source = "{% for x in a %}{% for y in b %}<div>{% endfor %}{% endfor %}</div>",
    },
    .{
        .renderings = &.{
            "",
            "<ul></li></ul>",
            "<ul></li></ul><ul></li></ul>",
        },
        .source = "{% for x in a %}<ul>{% for y in b %}<li>{% endfor %}</li></ul>{% endfor %}",
    },
    .{
        .renderings = &.{
            "",
            "<ul></ul>",
            "<ul></ul><ul></ul>",
            "<ul><li>y</li></ul>",
            "<ul><li>y</li><li>y</li></ul>",
            "<ul><li>y</li></ul><ul><li>y</li></ul>",
        },
        .source = "{% for x in a %}<ul>{% for y in b %}<li>y</li>{% endfor %}</ul>{% endfor %}",
    },
    .{
        .renderings = &.{
            "</div>",
            "<div></div>",
            "<div><div></div>",
        },
        .source = "{% if c %}{% for x in a %}<div>{% endfor %}{% else %}<div>{% endif %}</div>",
    },
    .{
        .renderings = &.{
            "",
            "<div>",
            "<div></div></div>",
        },
        .source = "{% if c %}<div>{% for x in a %}</div>{% endfor %}{% endif %}",
    },
    .{
        .renderings = &.{
            "",
            "<ul></ul>",
            "<ul><li>x</li></ul>",
            "<ul><li>x</li><li>x</li></ul>",
        },
        .source = "{% if c %}<ul>{% for x in a %}<li>x</li>{% endfor %}</ul>{% endif %}",
    },
    .{
        .renderings = &.{
            "",
            "<div>",
            "</div>",
        },
        .source = "{% for x in a %}<div>{% endfor %}{% for y in b %}</div>{% endfor %}",
    },
    .{
        .renderings = &.{
            "",
            "<div></div>",
            "<div><div></div></div>",
        },
        .source = "{% for x in a %}<div>{% endfor %}{% for x in a %}</div>{% endfor %}",
    },
    .{
        .renderings = &.{
            "",
            "<ul><li></li></ul>",
            "<ul><li><ul><li></li></ul></li></ul>",
        },
        .source = "{% for x in a %}<ul><li>{% endfor %}{% for x in a reversed %}</li></ul>" ++
            "{% endfor %}",
    },
    .{
        .renderings = &.{
            "<ul><li></li></ul>",
            "<ul><li>x</li><li></li></ul>",
            "<ul><li>x</li><li>x</li><li></li></ul>",
        },
        .source = "<ul><li>{% for x in a %}x</li><li>{% endfor %}</li></ul>",
    },
    .{
        .renderings = &.{
            "<div></div><div></div>",
            "<div></div><div></div><div></div>",
        },
        .source = "<div>{% for x in a %}</div><div>{% empty %}</div><div>{% endfor %}</div>",
    },
    .{
        .renderings = &.{
            "<div><div></div><div></div></div>",
            "<div><div></div><div></div><div></div></div>",
        },
        .source = "<div><div>{% for x in a %}</div><div>{% empty %}</div><div>{% endfor %}" ++
            "</div></div>",
    },
    .{
        .renderings = &.{
            "<div></p>",
            "<div></div><p></p>",
            "<div></div><p></div><p></p>",
        },
        .source = "<div>{% for x in a %}</div><p>{% endfor %}</p>",
    },
    .{
        .renderings = &.{
            "",
            "<ul><li>x</li></ul>",
            "<ul><li>x</li><li>x</li></ul>",
        },
        .source = "{% for x in a %}{% if forloop.first %}<ul>{% endif %}<li>x</li>" ++
            "{% if forloop.last %}</ul>{% endif %}{% endfor %}",
    },
    .{
        .renderings = &.{
            "",
            "<ul><li>x</li></ul>",
            "<ul><li>x</li><li>x</li></ul>",
        },
        .source = "{% for x in a %}{% if forloop.first %}<ul>{% endif %}<li>x</li>{% endfor %}" ++
            "{% if a %}</ul>{% endif %}",
    },
    .{
        .renderings = &.{
            "</ul>",
            "<ul><li>x</li></ul>",
        },
        .source = "{% for x in a %}{% if forloop.first %}<ul>{% endif %}<li>x</li>{% endfor %}" ++
            "</ul>",
    },
    .{
        .renderings = &.{
            "<div></div>",
            "<div>x</div>",
            "<div>xx</div>",
            "<div></div><div>x</div>",
            "<div></div><div>xx</div>",
            "<div>x</div><div>x</div>",
        },
        .source = "<div>{% for x in a %}{% if x.f %}</div><div>{% endif %}x{% endfor %}</div>",
    },
    .{
        .renderings = &.{
            "<div><div></div></div>",
            "<div><div>y</div></div>",
            "<div><div>yy</div></div>",
            "<div><div></div><div></div></div>",
            "<div><div></div><div>y</div></div>",
            "<div><div>y</div><div></div></div>",
        },
        .source = "<div><div>{% for x in a %}{% if x.f %}</div><div>{% else %}y{% endif %}" ++
            "{% endfor %}</div></div>",
    },
    .{
        .renderings = &.{
            "",
            "<b>x</b>",
            "<b id=\"y\">x</b>",
            "<b>x</b><b>x</b>",
            "<b id=\"y\">x</b><b>x</b>",
            "<b>x</b><b id=\"y\">x</b>",
        },
        .source = "{% for x in a %}{% if x.f %}<b>{% else %}<b id=\"y\">{% endif %}x</b>" ++
            "{% endfor %}",
    },
    .{
        .renderings = &.{
            "</div>",
            "<div></div>",
            "<p>y</p></div>",
        },
        .source = "{% for x in a %}{% if x.f %}<div>{% else %}<p>y</p>{% endif %}{% endfor %}" ++
            "</div>",
    },
    .{
        .renderings = &.{
            "",
            "<div>",
            "<div><div>",
        },
        .source = "{% for x in a %}{% if x.f %}<div>{% endif %}{% endfor %}",
    },
    .{
        .renderings = &.{
            "<ul><li>y</li></ul>",
            "<ul><li>x<li>y</li></ul>",
            "<ul><li>x<li>x<li>y</li></ul>",
        },
        .source = "<ul>{% for x in a %}<li>x{% endfor %}<li>y</li></ul>",
    },
    .{
        .renderings = &.{
            "<ul></li></ul>",
            "<ul><li>x</li></ul>",
        },
        .source = "<ul>{% for x in a %}<li>x{% endfor %}</li></ul>",
    },
    .{
        .renderings = &.{
            "<p>x</p>",
            "<p>x<div>y</div></p>",
            "<p>x<div>y</div><div>y</div></p>",
        },
        .source = "<p>x{% for x in a %}<div>y</div>{% endfor %}</p>",
    },
    .{
        .renderings = &.{
            "<div >y</div>",
            "<div title=\"x\" >y</div>",
            "<div title=\"x\" title=\"x\" >y</div>",
        },
        .source = "<div {% for x in a %}title=\"x\" {% endfor %}>y</div>",
    },
};

test "the Django vocabulary pairs end and intermediate tags as Django does" {
    try expect_verdicts(&cases_pairs);
}

test "a text body admits only text, variables and its own plural" {
    try expect_verdicts(&cases_text_body);
}

test "an empty construct or a malformed variable is reported as Django reports it" {
    try expect_verdicts(&cases_constructs);
}

test "an extends leads its template and a block name appears once" {
    try expect_verdicts(&cases_extends);
}

test "a carriage return inside a construct keeps the construct whole" {
    try expect_verdicts(&cases_carriage);
}

test "every built-in tag checks its arguments against the Django grammar" {
    try expect_verdicts(&cases_arguments);
}

test "a comment in a text body ends or divides it as Django's parser reads it" {
    try expect_verdicts(&cases_comments);
}

test "an element in one branch closes as every Django rendering of it closes" {
    try expect_rendered(&cases_branches);
}

test "an element in a for body closes as every Django rendering of it closes" {
    try expect_rendered(&cases_loops);
}

test "branches nested past the block depth leave the elements around them paired" {
    const gpa = std.testing.allocator;
    const outer = "{% if a %}<div>{% else %}<div class=\"b\">{% endif %}";
    const count = block_depth_max + 2;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, outer);

    for (0..count) |_| try source.appendSlice(gpa, "{% x %}");
    for (0..count) |_| try source.appendSlice(gpa, "{% else %}{% endx %}");

    try source.appendSlice(gpa, "</div>");
    try document.parse(outer ++ "</div>", &django.vocabulary);

    const shallow = element_problem_count(&document);

    try document.parse(source.items, &django.vocabulary);

    try std.testing.expectEqual(count + 1, document.blocks().block_slice().len);
    try std.testing.expectEqual(0, shallow);
    try std.testing.expectEqual(shallow, element_problem_count(&document));
}

test "tags that open no block never count against the pairing depth" {
    const gpa = std.testing.allocator;
    const count: u32 = 129;

    const parts = [_]RepeatedParts{
        .{ .head = "{% block a %}", .middle = "{% translate 'x' %}", .tail = "{% endblock %}" },
        .{ .head = "", .middle = "{% static 'a.png' %}", .tail = "" },
        .{ .head = "{% if a %}", .middle = "{% csrf_token %}", .tail = "{% endif %}" },
        .{
            .head = "{% for x in y %}",
            .middle = "{% cycle 'a' 'b' %}",
            .tail = "{% empty %}{% endfor %}",
        },
    };

    for (&parts) |*part| {
        const source = try repeated(gpa, part, count);
        defer gpa.free(source);

        const cases = [_]Case{.{ .accepted = true, .source = source }};

        try expect_verdicts(&cases);
    }
}

test "an intermediate belongs to the innermost block that is open around it" {
    const gpa = std.testing.allocator;
    const source = "{% if a %}{% flag 'x' %}A{% else %}B{% endflag %}{% endif %}";
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    try document.parse(source, &django.vocabulary);

    const map = document.blocks();
    const tokens = document.tokens();
    const blocks = map.block_slice();

    try std.testing.expectEqual(2, blocks.len);
    try std.testing.expectEqualStrings("if", blocks[0].open.name(tokens, source));
    try std.testing.expectEqual(0, map.intermediates_of(&blocks[0]).len);
    try std.testing.expectEqualStrings("flag", blocks[1].open.name(tokens, source));
    try std.testing.expectEqual(1, map.intermediates_of(&blocks[1]).len);
    try std.testing.expectEqual(0, problem_count(&document));
}

test "an if keeps every elif branch it carries" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "{% extends \"base.html\" %}{% block a %}{% if x == 0 %}0");

    for (1..41) |index| try source.print(gpa, "{{% elif x == {d} %}}{d}", .{ index, index });

    try source.appendSlice(gpa, "{% endif %}{% endblock %}");

    const cases = [_]Case{.{ .accepted = true, .source = source.items }};

    try expect_verdicts(&cases);

    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    try document.parse(source.items, &django.vocabulary);

    const map = document.blocks();
    const branched = map.block_slice()[1];

    try std.testing.expectEqualStrings("if", branched.open.name(document.tokens(), source.items));
    try std.testing.expectEqual(40, map.intermediates_of(&branched).len);
}

test "optional HTML end tags are accepted while required ones stay reported" {
    const cases = [_]Case{
        .{ .accepted = true, .source = "<ul><li>a</ul>" },
        .{ .accepted = true, .source = "<div><p>a</div>" },
        .{ .accepted = true, .source = "<table><tr><td>a</table>" },
        .{ .accepted = true, .source = "<table><tbody><tr><td>a<tfoot><tr><td>b</table>" },
        .{ .accepted = true, .source = "<select><option>a</select>" },
        .{ .accepted = true, .source = "<html><head><title>x</title><body><div>a</div>" },
        .{ .accepted = true, .source = "<div><p>a<details><summary>b</summary></details></div>" },
        .{ .accepted = false, .source = "<div>a" },
        .{ .accepted = false, .source = "<div><span>a</div>" },
        .{ .accepted = false, .source = "<div><a href=\"/\">a</div>" },
    };

    try expect_verdicts(&cases);
}

test "branching inside tag quotes and split tags preserves nesting checks" {
    const cases = [_]Case{
        .{
            .accepted = true,
            .source = "<section><div class=\"{% if a %}x\"{% else %}y\"{% endif %}>t</div>" ++
                "</section>",
        },
        .{
            .accepted = true,
            .source = "<div {% if a %}title=\"a{% else %}title=\"b{% endif %}\">t</div>",
        },
        .{
            .accepted = true,
            .source = "<div class=\"x{% if a %}\" hidden{% else %}\"{% endif %}>t</div>",
        },
        .{
            .accepted = true,
            .source = "<div {% if a %}class=\"a\"{% else %}class=\"b\"{% endif %}>t</div>",
        },
        .{
            .accepted = true,
            .source = "{% if a %}<a href=\"x\"{% else %}<div{% endif %} class=\"y\">t" ++
                "{% if a %}</a>{% else %}</div>{% endif %}",
        },
        .{
            .accepted = false,
            .source = "{% if a %}<a href=\"x\"{% else %}<div{% endif %} class=\"y\">t" ++
                "{% if a %}</a>{% else %}</div>{% endif %}<section><b>t</section>",
        },
        .{
            .accepted = false,
            .source = "<!-- {% if a %} -->x<!-- {% endif %} --><section><b>t</section>",
        },
        .{
            .accepted = false,
            .source = "<!-- {% if a %} --><section><b>t</section><!-- {% endif %} -->",
        },
    };

    try expect_verdicts(&cases);
}

test "opposite conditions, exhaustive closes and matching nested loops agree with Django" {
    const cases = [_]Branched{
        .{
            .renderings = &.{ "<div>t", "t</div>" },
            .source = "{% if a %}<div>{% endif %}t{% if not a %}</div>{% endif %}",
        },
        .{
            .renderings = &.{ "<div>t", "t</div>" },
            .source = "{% if a == 1 %}<div>{% endif %}t{% if a != 1 %}</div>{% endif %}",
        },
        .{
            .renderings = &.{ "<div>t</div>", "<div>t</div>" },
            .source = "{% if a %}<div>{% endif %}{% if not a %}<div>{% endif %}t</div>",
        },
        .{
            .renderings = &.{ "<div></div>", "<div><b>t</div>", "<div><b>t<b>t</div>" },
            .source = "<div>{% for x in xs %}<b>t{% endfor %}" ++
                "{% if a %}</div>{% else %}</div>{% endif %}",
        },
        .{
            .renderings = &.{
                "<div>t</div>",
                "<div><b>t</div>",
                "<section>t</section>",
                "<section><b>t</section>",
            },
            .source = "{% if a %}<div>{% else %}<section>{% endif %}{% if b %}<b>{% endif %}" ++
                "t{% if a %}</div>{% else %}</section>{% endif %}",
        },
        .{
            .renderings = &.{
                "t",
                "<div>t</div>",
                "<div><div>t</div></div>",
                "<div><div><div><div>t</div></div></div></div>",
            },
            .source = "{% for x in xs %}{% for y in ys %}<div>{% endfor %}{% endfor %}t" ++
                "{% for x in xs %}{% for y in ys %}</div>{% endfor %}{% endfor %}",
        },
        .{
            .renderings = &.{
                "t",
                "<div>t</div>",
                "<div><div>t</div></div>",
                "<div><div><div>t</div></div></div>",
            },
            .source = "{% for x in xs %}{% for y in x.ys %}<div>{% endfor %}{% endfor %}t" ++
                "{% for x in xs %}{% for y in x.ys %}</div>{% endfor %}{% endfor %}",
        },
        .{
            .renderings = &.{ "t", "<div>t</div>", "t</div>", "<div>t" },
            .source = "{% for x in xs %}{% for y in ys %}<div>{% endfor %}{% endfor %}t" ++
                "{% for x in xs %}{% for y in zs %}</div>{% endfor %}{% endfor %}",
        },
        .{
            .renderings = &.{ "t", "<div>t</div>", "t</div>", "<div>t" },
            .source = "{% for x in xs %}{% for y in ys %}<div>{% endfor %}{% endfor %}t" ++
                "{% for x in zs %}{% for y in ys %}</div>{% endfor %}{% endfor %}",
        },
        .{
            .renderings = &.{ "t", "<div>t</div>", "t</div>", "<div>t" },
            .source = "{% for x in xs %}{% for y in ys %}<div>{% endfor %}{% endfor %}t" ++
                "{% for y in ys %}</div>{% endfor %}",
        },
        .{
            .renderings = &.{ "t", "<div>t</div>", "t</div>" },
            .source = "{% for x in xs %}{% for y in ys %}<div>{% endfor %}{% endfor %}t" ++
                "{% for x in xs %}</div>{% endfor %}",
        },
        .{
            .renderings = &.{ "t", "<div>t</div>", "<div><div>t</div></div>" },
            .source = "{% for x in xs %}{% if a %}<div>{% endif %}{% endfor %}t" ++
                "{% for x in xs %}{% if a %}</div>{% endif %}{% endfor %}",
        },
        .{
            .renderings = &.{ "t</div>", "<div>t</div></div>" },
            .source = "{% for x in xs %}{% for y in ys %}<div>{% endfor %}{% endfor %}t" ++
                "{% for x in xs %}{% for y in ys %}</div>{% endfor %}{% endfor %}</div>",
        },
    };

    try expect_rendered(&cases);
}

test "a filter after a translated string in a tag argument is rejected" {
    const cases = [_]Case{
        .{ .accepted = false, .source = "{% firstof title _(\"Untitled\")|upper %}" },
        .{ .accepted = false, .source = "{% include _(\"a.html\")|lower %}" },
        .{ .accepted = false, .source = "{% if _(\"a\")|lower == b %}x{% endif %}" },
        .{ .accepted = false, .source = "{% firstof _(\"a\")|upper _(\"b\") %}" },
        .{ .accepted = false, .source = "{% firstof _('Untitled')|upper %}" },
        .{ .accepted = true, .source = "{{ _(\"a\")|upper }}" },
        .{ .accepted = true, .source = "{% include \"a.html\" with label=_(\"Save\")|upper %}" },
        .{ .accepted = true, .source = "{% firstof title _(\"Untitled\") %}" },
    };

    try expect_verdicts(&cases);
}

test "loop-invariant branches, split tags with whitespace, stray quotes, and scoped nesting" {
    const cases = [_]Case{
        .{
            .accepted = false,
            .source = "<ul>{% for x in xs %}<li>{% if user.is_staff %}<a href=\"x\">" ++
                "{% endif %}t</a></li>{% endfor %}</ul>",
        },
        .{
            .accepted = false,
            .source = "{% for x in xs %}<li>{% if a %}<b>{% endif %}t</li>{% endfor %}",
        },
        .{
            .accepted = false,
            .source = "{% for x in xs %}{% if a %}</b>{% endif %}{% endfor %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}<a href=\"x\"{% else %} <div{% endif %} class=\"y\">t" ++
                "{% if a %}</a>{% else %}</div>{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}<a href=\"x\"{% else %}\n    <div{% endif %} class=\"y\">t" ++
                "{% if a %}</a>{% else %}</div>{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}<a{% endif %}{% if not a %}<div{% endif %} class=\"y\">t" ++
                "{% if a %}</a>{% else %}</div>{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}<a>{% else %}<div>{% endif %}t" ++
                "{% if a %}</a{% else %}</div{% endif %}>",
        },
        .{
            .accepted = false,
            .source = "<div><img height=\"1\"\"><b>t</b></div>",
        },
        .{
            .accepted = false,
            .source = "<p id=\"a\" b: c;\"><i class=\"x\">t</p><section><b>t</section>",
        },
        .{
            .accepted = false,
            .source = "<div {% if m %}a=\"{{ m }}{% endif %}\"></div>",
        },
        .{
            .accepted = true,
            .source = "<div class={% if a %}\"foo\"{% else %}\"bar\"{% endif %}></div>",
        },
        .{ .accepted = false, .source = "<p><span><div>x</div></span></p>" },
        .{ .accepted = false, .source = "<a><b><a>x</a></b></a>" },
        .{ .accepted = false, .source = "<form><div><form>x</form></div></form>" },
        .{ .accepted = false, .source = "<button><i><button>x</button></i></button>" },
        .{ .accepted = false, .source = "<h1><h2>x</h2></h1>" },
        .{ .accepted = false, .source = "<li><span><li>x</li></span></li>" },
        .{ .accepted = false, .source = "<span><p>x</span>" },
        .{ .accepted = false, .source = "<a><li>x</a>" },
        .{ .accepted = true, .source = "<li><ul><li>x</li></ul></li>" },
        .{ .accepted = true, .source = "<p><button><div>x</div></button></p>" },
        .{ .accepted = true, .source = "<dl><div><dt>a<dd>b</div></dl>" },
        .{ .accepted = true, .source = "<table><tr><td><p>x</table>" },
        .{ .accepted = true, .source = "<object><p>x</object>" },
        .{ .accepted = true, .source = "<nav><li>a</nav>" },
        .{ .accepted = true, .source = "<li><nav><li>x</li></nav></li>" },
        .{ .accepted = false, .source = "<p><li>x</li></p>" },
        .{ .accepted = true, .source = "<p>a<li>b</li>" },
        .{ .accepted = false, .source = "<p><dd>x</dd></p>" },
        .{ .accepted = false, .source = "<p><dt>x</dt></p>" },
    };

    try expect_verdicts(&cases);
}

fn expect_diagnostic_kinds(
    source: []const u8,
    expected: []const Document.Diagnostic.Kind,
) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(expected.len <= capacity.diagnostic_count_max);

    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    try document.parse(source, &django.vocabulary);

    const found = document.diagnostics();

    try std.testing.expectEqual(expected.len, found.len);

    for (found, expected) |diagnostic, kind| {
        try std.testing.expectEqual(kind, diagnostic.kind);
    }
}

fn expect_verdicts_branched(cases: []const Case) !void {
    assert(cases.len > 0);

    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var wrapped: std.ArrayList(u8) = .empty;
    defer wrapped.deinit(gpa);

    var mismatch_count: u32 = 0;

    for (cases) |case| {
        wrapped.clearRetainingCapacity();

        try wrapped.appendSlice(gpa, "{% if flag %}");
        try wrapped.appendSlice(gpa, case.source);
        try wrapped.appendSlice(gpa, "{% endif %}");
        try document.parse(wrapped.items, &django.vocabulary);

        const flagged = problem_count(&document) > 0;

        if (flagged == case.accepted) {
            const verdict = if (case.accepted) "accepts" else "rejects";

            std.debug.print("Django branched {s} {s}\n", .{ verdict, case.source });

            mismatch_count += 1;
        }
    }

    try std.testing.expectEqual(0, mismatch_count);
}

test "unmatched block tags appear in document diagnostics with their spans" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    try expect_diagnostic_kinds(
        "{% if x %}{% endfor %}",
        &.{ .unmatched_opener, .unmatched_closer },
    );

    try expect_diagnostic_kinds(
        "{% block a %}{% if x %}{% endblock %}",
        &.{.unmatched_opener},
    );

    try expect_diagnostic_kinds(
        "{% for x in y %}{% empty %}{% empty %}{% endfor %}",
        &.{.unmatched_intermediate},
    );

    try expect_diagnostic_kinds(
        "{% if x %}{% else %}{% elif y %}{% endif %}",
        &.{.unmatched_intermediate},
    );

    const source = "{% if x %}{% endfor %}";

    try document.parse(source, &django.vocabulary);

    const diagnostics = document.diagnostics();

    try std.testing.expectEqualStrings("{% if x %}", diagnostics[0].span.text(source));
    try std.testing.expectEqualStrings("if", diagnostics[0].name.text(source));
    try std.testing.expectEqualStrings("{% endfor %}", diagnostics[1].span.text(source));
    try std.testing.expectEqualStrings("endfor", diagnostics[1].name.text(source));
}

const cases_filter_arities = [_]Case{
    .{ .accepted = false, .source = "{{ x|default }}" },
    .{ .accepted = false, .source = "{{ x|upper:\"a\" }}" },
    .{ .accepted = false, .source = "{% if x|default %}a{% endif %}" },
    .{ .accepted = false, .source = "{% with a=x|cut %}b{% endwith %}" },
    .{ .accepted = false, .source = "{% for a in x|dictsort %}b{% endfor %}" },
    .{ .accepted = false, .source = "{% filter upper:\"a\" %}b{% endfilter %}" },
    .{ .accepted = false, .source = "{% filter default %}b{% endfilter %}" },
    .{ .accepted = false, .source = "{{ x|add }}" },
    .{ .accepted = false, .source = "{{ x|center }}" },
    .{ .accepted = false, .source = "{{ x|cut }}" },
    .{ .accepted = false, .source = "{{ x|default_if_none }}" },
    .{ .accepted = false, .source = "{{ x|dictsort }}" },
    .{ .accepted = false, .source = "{{ x|dictsortreversed }}" },
    .{ .accepted = false, .source = "{{ x|divisibleby }}" },
    .{ .accepted = false, .source = "{{ x|get_digit }}" },
    .{ .accepted = false, .source = "{{ x|join }}" },
    .{ .accepted = false, .source = "{{ x|ljust }}" },
    .{ .accepted = false, .source = "{{ x|rjust }}" },
    .{ .accepted = false, .source = "{{ x|slice }}" },
    .{ .accepted = false, .source = "{{ x|stringformat }}" },
    .{ .accepted = false, .source = "{{ x|timezone }}" },
    .{ .accepted = false, .source = "{{ x|truncatechars }}" },
    .{ .accepted = false, .source = "{{ x|truncatechars_html }}" },
    .{ .accepted = false, .source = "{{ x|truncatewords }}" },
    .{ .accepted = false, .source = "{{ x|truncatewords_html }}" },
    .{ .accepted = false, .source = "{{ x|urlizetrunc }}" },
    .{ .accepted = false, .source = "{{ x|wordwrap }}" },
    .{ .accepted = false, .source = "{{ x|lower:\"a\" }}" },
    .{ .accepted = false, .source = "{{ x|length:\"1\" }}" },
    .{ .accepted = false, .source = "{{ x|title:\"a\" }}" },
    .{ .accepted = false, .source = "{{ x|first:1 }}" },
    .{ .accepted = false, .source = "{{ x|slugify:\"a\" }}" },
    .{ .accepted = false, .source = "{{ x|localize:\"a\" }}" },
    .{ .accepted = false, .source = "{{ x|unlocalize:\"a\" }}" },
    .{ .accepted = false, .source = "{{ x|localtime:\"a\" }}" },
    .{ .accepted = false, .source = "{{ x|utc:\"a\" }}" },
    .{ .accepted = false, .source = "{{ x|language_name:\"a\" }}" },
    .{ .accepted = false, .source = "{{ x|language_bidi:1 }}" },
    .{ .accepted = true, .source = "{{ x|add:1 }}" },
    .{ .accepted = true, .source = "{{ x|default:\"a\" }}" },
    .{ .accepted = true, .source = "{{ x|timezone:\"UTC\" }}" },
    .{ .accepted = true, .source = "{{ x|upper }}" },
    .{ .accepted = true, .source = "{{ x|length }}" },
    .{ .accepted = true, .source = "{{ x|date }}" },
    .{ .accepted = true, .source = "{{ x|date:\"Y\" }}" },
    .{ .accepted = true, .source = "{{ x|floatformat }}" },
    .{ .accepted = true, .source = "{{ x|floatformat:2 }}" },
    .{ .accepted = true, .source = "{{ x|pluralize }}" },
    .{ .accepted = true, .source = "{{ x|pluralize:\"es\" }}" },
    .{ .accepted = true, .source = "{{ x|yesno }}" },
    .{ .accepted = true, .source = "{{ x|yesno:\"y,n\" }}" },
    .{ .accepted = true, .source = "{{ x|linebreaks }}" },
    .{ .accepted = true, .source = "{{ x|linebreaks:\"a\" }}" },
    .{ .accepted = true, .source = "{{ x|urlize }}" },
    .{ .accepted = true, .source = "{{ x|urlize:\"a\" }}" },
    .{ .accepted = true, .source = "{{ x|json_script }}" },
    .{ .accepted = true, .source = "{{ x|json_script:\"id\" }}" },
    .{ .accepted = true, .source = "{{ x|custom_filter }}" },
    .{ .accepted = true, .source = "{{ x|custom_filter:\"a\" }}" },
    .{ .accepted = true, .source = "{% filter cut:\"a\"|upper %}b{% endfilter %}" },
};

const cases_html_rules = [_]Case{
    .{ .accepted = true, .source = "<p><select><option><div>x</div></option></select></p>" },
    .{
        .accepted = true,
        .source = "<button><select><option><button>x</button></option></select></button>",
    },
    .{
        .accepted = true,
        .source = "<ul><li><select><option><li>x</li></option></select></li></ul>",
    },
    .{ .accepted = false, .source = "<a><select><option><a>x</a></option></select></a>" },
    .{ .accepted = false, .source = "<select><option>a<input></select>" },
    .{ .accepted = false, .source = "<select><option>a<select></select></select>" },
    .{ .accepted = false, .source = "<select><option>a<select></select>" },
    .{ .accepted = false, .source = "<select><option>a<select>" },
    .{ .accepted = false, .source = "<select><option>a<input>" },
    .{ .accepted = true, .source = "<select><option>a<textarea></textarea></select>" },
    .{ .accepted = true, .source = "<select><option>a<keygen></select>" },
    .{ .accepted = true, .source = "<select><template><input></template></select>" },
    .{
        .accepted = true,
        .source = "<select><template><select></select></template></select>",
    },
    .{
        .accepted = true,
        .source = "<select><table><tr><td><input></td></tr></table></select>",
    },
    .{ .accepted = false, .source = "<select><option>a<li>b<hr></li></select>" },
    .{
        .accepted = false,
        .source = "<select><option>a<li>b<option>c</option></li></select>",
    },
    .{
        .accepted = false,
        .source = "<select><option>a<li>b<optgroup></optgroup></li></select>",
    },
    .{ .accepted = false, .source = "<select><option>a<p>b<hr></p></select>" },
    .{ .accepted = false, .source = "<select><option>a<div>b<hr></div></select>" },
    .{
        .accepted = false,
        .source = "<select><option>a<span>b<option>c</option></span></select>",
    },
    .{
        .accepted = true,
        .source = "<select><optgroup><option>a<option>b</optgroup></select>",
    },
    .{
        .accepted = true,
        .source = "<select><optgroup><option>a<optgroup>b</optgroup></select>",
    },
    .{ .accepted = true, .source = "<select><div><option>x</option></div></select>" },
    .{ .accepted = true, .source = "<option>a<li>b<hr></li></option>" },
    .{ .accepted = true, .source = "<option>a<li>b<option>c</option></li></option>" },
    .{ .accepted = false, .source = "<option>a<option>b</option></option>" },
    .{ .accepted = false, .source = "<nobr><nobr></nobr></nobr>" },
    .{ .accepted = false, .source = "<nobr>a<nobr>b</nobr></nobr>" },
    .{ .accepted = false, .source = "<nobr><span><nobr>a</nobr></span></nobr>" },
    .{
        .accepted = true,
        .source = "<nobr><table><tr><td><nobr>a</nobr></td></tr></table></nobr>",
    },
    .{
        .accepted = true,
        .source = "<nobr><select><option><nobr>a</nobr></option></select></nobr>",
    },
    .{ .accepted = true, .source = "<div><keygen></div>" },
    .{ .accepted = true, .source = "<div><basefont></div>" },
    .{ .accepted = true, .source = "<div><bgsound></div>" },
    .{ .accepted = false, .source = "<keygen></keygen>" },
    .{ .accepted = false, .source = "<basefont></basefont>" },
    .{ .accepted = false, .source = "<bgsound></bgsound>" },
    .{ .accepted = true, .source = "<ruby><rb>a<rb>b</ruby>" },
    .{ .accepted = true, .source = "<ruby>a<rtc>b<rt>c</ruby>" },
    .{ .accepted = true, .source = "<ruby><rb>a</rb><rtc><rt>b</rtc></ruby>" },
    .{ .accepted = true, .source = "<ruby><rb>a<rtc>b<rt>c<rp>(</rp></ruby>" },
    .{ .accepted = true, .source = "<ruby><rtc><rt>x</rt><rb>y</rb></ruby>" },
    .{ .accepted = false, .source = "<ruby><p>x<rt>y</rt></p></ruby>" },
    .{ .accepted = false, .source = "<ruby><p>x<rb>y</rb></p></ruby>" },
    .{ .accepted = false, .source = "<ruby><p>x<rtc>y</rtc></p></ruby>" },
    .{ .accepted = false, .source = "<ruby><p>x<rp>(</rp></p></ruby>" },
    .{ .accepted = false, .source = "<rt>x</rt>" },
    .{ .accepted = false, .source = "<rp>(</rp>" },
    .{ .accepted = false, .source = "<rb>x</rb>" },
    .{ .accepted = false, .source = "<rtc>x</rtc>" },
    .{ .accepted = false, .source = "<ruby><span><rt>x</rt></span></ruby>" },
    .{ .accepted = false, .source = "<ruby><span><rb>x</rb></span></ruby>" },
    .{ .accepted = false, .source = "<ruby><span><rtc>x</rtc></span></ruby>" },
    .{ .accepted = false, .source = "<ruby><span><rp>(</rp></span></ruby>" },
    .{ .accepted = false, .source = "<ruby>a<rp>(</rp><span><rt>x</rt></span></ruby>" },
    .{ .accepted = false, .source = "<ruby><rtc><span><rt>x</rt></span></rtc></ruby>" },
    .{
        .accepted = false,
        .source = "<ruby><table><tr><td><rt>x</rt></td></tr></table></ruby>",
    },
    .{ .accepted = false, .source = "<ruby><li>x</ruby>" },
    .{ .accepted = false, .source = "<datalist><p>x</datalist>" },
    .{ .accepted = false, .source = "<ruby><p>x</ruby>" },
    .{ .accepted = false, .source = "<option><p>x</option>" },
    .{ .accepted = false, .source = "<optgroup><p>x</optgroup>" },
    .{ .accepted = true, .source = "<span><option>x</span>" },
    .{ .accepted = true, .source = "<span><optgroup>x</span>" },
    .{ .accepted = true, .source = "<datalist><option>x</datalist>" },
    .{ .accepted = true, .source = "<ruby><option>x</ruby>" },
    .{ .accepted = true, .source = "<select><p>x</select>" },
    .{ .accepted = true, .source = "<select><li>x</select>" },
    .{ .accepted = false, .source = "<span><b><option>x</span>" },
    .{ .accepted = false, .source = "<span><div><option>x</span>" },
};

const cases_forms_and_omitted = [_]Case{
    .{ .accepted = false, .source = "<form><div><form></div></form>" },
    .{ .accepted = false, .source = "<form><form></form>" },
    .{ .accepted = false, .source = "<form><form></form></form>" },
    .{ .accepted = false, .source = "<form><p><form></p></form>" },
    .{ .accepted = true, .source = "<form><template><form></form></template></form>" },
    .{
        .accepted = true,
        .source = "<form><template><form><form></form></form></template></form>",
    },
    .{
        .accepted = false,
        .source = "<form><template><form><form></form></template></form>",
    },
    .{ .accepted = true, .source = "<table><tr><td>x</td></tr></tbody></table>" },
    .{ .accepted = true, .source = "<table><tr><td>x</td></tbody></table>" },
    .{ .accepted = true, .source = "<table><col></colgroup></table>" },
    .{ .accepted = true, .source = "<table><col><col></colgroup></table>" },
    .{ .accepted = true, .source = "<table><col><tr><td>x</td></tr></tbody></table>" },
    .{
        .accepted = true,
        .source = "<table><thead><tr><th>h</th></tr></thead><tr><td>x</td></tr></tbody></table>",
    },
    .{ .accepted = false, .source = "<table></tbody></table>" },
    .{ .accepted = false, .source = "<table></colgroup></table>" },
    .{ .accepted = false, .source = "<table><tr><td>x</td></tr></tbody></tbody></table>" },
    .{ .accepted = false, .source = "<table><col></colgroup></colgroup></table>" },
    .{ .accepted = false, .source = "<table><col><tr><td>x</td></tr></colgroup></table>" },
    .{ .accepted = false, .source = "<table><tbody><td>x</td></tr></tbody></table>" },
    .{ .accepted = false, .source = "<table><td>x</td></tr></table>" },
    .{ .accepted = false, .source = "<table><tbody></tr></tbody></table>" },
    .{ .accepted = true, .source = "</head>" },
    .{ .accepted = true, .source = "</body>" },
    .{ .accepted = true, .source = "</html>" },
    .{ .accepted = true, .source = "<title>t</title></head><body><p>x</p></body></html>" },
    .{ .accepted = true, .source = "<head><title>t</title><div>x</div></body></html>" },
    .{ .accepted = false, .source = "</head></head>" },
    .{ .accepted = false, .source = "<div></head></div>" },
    .{ .accepted = false, .source = "</html></html>" },
    .{ .accepted = false, .source = "<div>x</body>" },
};

const cases_isolated_markup = [_]Case{
    .{
        .accepted = true,
        .source = "<p>{% partialdef card %}<div>x</div>{% endpartialdef %}</p>",
    },
    .{
        .accepted = false,
        .source = "<p>{% partialdef card inline %}<div>x</div>{% endpartialdef %}</p>",
    },
    .{ .accepted = false, .source = "<div>{% partialdef p %}</div>{% endpartialdef %}</div>" },
    .{ .accepted = true, .source = "<div>{% partialdef p inline %}</div>{% endpartialdef %}" },
    .{
        .accepted = false,
        .source = "<div>{% partialdef p inline %}</div>{% endpartialdef %}</div>",
    },
    .{
        .accepted = true,
        .source = "<p>{% partialdef card %}{% if a %}<div>{% else %}<div class=\"b\">" ++
            "{% endif %}x</div>{% endpartialdef %}</p>",
    },
    .{
        .accepted = false,
        .source = "<p>{% partialdef card %}{% if a %}<div>{% endif %}x{% endpartialdef %}</p>",
    },
    .{
        .accepted = true,
        .source = "<p>{% if a %}{% partialdef card %}<div>x</div>{% endpartialdef %}" ++
            "{% endif %}</p>",
    },
    .{
        .accepted = true,
        .source = "<div>{% partialdef a %}<span>{% partialdef b %}<b>x</b>{% endpartialdef %}" ++
            "</span>{% endpartialdef %}</div>",
    },
    .{
        .accepted = true,
        .source = "{% extends \"b.html\" %}<p>{% block a %}<div>x</div>{% endblock %}</p>",
    },
    .{
        .accepted = true,
        .source = "{% extends \"b.html\" %}</div>{% block a %}<div>x</div>{% endblock %}",
    },
    .{
        .accepted = true,
        .source = "{% extends \"b.html\" %}<div>{% block a %}x{% endblock %}",
    },
    .{
        .accepted = false,
        .source = "{% extends \"b.html\" %}{% block a %}</div>{% endblock %}",
    },
    .{
        .accepted = true,
        .source = "{% extends \"b.html\" %}{% block outer %}<div>{% block inner %}" ++
            "<span>x</span>{% endblock %}</div>{% endblock %}",
    },
    .{
        .accepted = true,
        .source = "{% extends \"b.html\" %}{% partialdef card %}<b>x</b>{% endpartialdef %}" ++
            "{% block a %}{% partial card %}{% endblock %}",
    },
    .{
        .accepted = false,
        .source = "{% extends \"b.html\" %}{% partialdef card %}<b>x{% endpartialdef %}" ++
            "{% block a %}{% partial card %}{% endblock %}",
    },
    .{
        .accepted = true,
        .source = "{% extends \"b.html\" %}{% block a %}{% if x %}<div>{% else %}<span>" ++
            "{% endif %}t{% if x %}</div>{% else %}</span>{% endif %}{% endblock %}",
    },
};

test "built-in Django filters enforce their argument counts" {
    try expect_verdicts(&cases_filter_arities);
}

test "select scope, nobr, immediate-pop void elements, ruby, and end-tag scope match HTML" {
    try expect_verdicts(&cases_html_rules);
    try expect_verdicts_branched(&cases_html_rules);
}

test "nested forms and omitted start tags match HTML" {
    try expect_verdicts(&cases_forms_and_omitted);
    try expect_verdicts_branched(&cases_forms_and_omitted);

    try expect_diagnostic_kinds("<form><div><form></div></form>", &.{.unexpected_open_tag});
    try expect_diagnostic_kinds("<form><form></form>", &.{.unexpected_open_tag});
    try expect_diagnostic_kinds(
        "{% if a %}<form><div><form></div></form>{% endif %}",
        &.{.unexpected_open_tag},
    );
    try expect_diagnostic_kinds(
        "<table><tbody><td>x</td></tr></tbody></table>",
        &.{.unexpected_open_tag},
    );
    try expect_diagnostic_kinds(
        "{% if a %}<table><tbody><td>x</td></tr></tbody></table>{% endif %}",
        &.{.unexpected_open_tag},
    );
}

test "non-inline partialdef and extending child templates isolate rendered markup" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    try expect_verdicts(&cases_isolated_markup);

    const isolated = "<div>{% partialdef p %}</div>{% endpartialdef %}</div>";

    try document.parse(isolated, &django.vocabulary);

    const expected_kind = Document.Diagnostic.Kind.unexpected_close_tag;

    try std.testing.expectEqual(1, document.diagnostics().len);
    try std.testing.expectEqual(expected_kind, document.diagnostics()[0].kind);
    try std.testing.expectEqual(23, document.diagnostics()[0].span.offset);
}

const cases_table_context = [_]Case{
    .{ .accepted = false, .source = "<table><form><tr><td>x</td></tr></form></table>" },
    .{ .accepted = false, .source = "<table><tr><form><td>x</td></form></tr></table>" },
    .{ .accepted = false, .source = "<table><div><tr><td>x</td></tr></div></table>" },
    .{ .accepted = false, .source = "<table><span><tr><td>x</td></tr></span></table>" },
    .{ .accepted = false, .source = "<table><a><tr><td>x</td></tr></a></table>" },
    .{ .accepted = false, .source = "<table><table></table></table>" },
    .{ .accepted = false, .source = "<table><colgroup><div></div></colgroup></table>" },
    .{ .accepted = false, .source = "<table><colgroup>x</colgroup></table>" },
    .{ .accepted = false, .source = "<table><tr><td><col></td></tr></table>" },
    .{ .accepted = false, .source = "<table>x<tr><td>y</td></tr></table>" },
    .{ .accepted = false, .source = "<table><tbody>x<tr><td>y</td></tr></tbody></table>" },
    .{ .accepted = false, .source = "<table><tr>x<td>y</td></tr></table>" },
    .{
        .accepted = true,
        .source = "<table>\n  <tbody>\n    <tr>\n      <td>y</td>\n    </tr>\n  </tbody>\n</table>",
    },
    .{
        .accepted = true,
        .source = "<table><colgroup><col><col></colgroup><tr><td>y</td></tr></table>",
    },
    .{
        .accepted = true,
        .source = "<table><caption><div>t</div></caption><tr><td>y</td></tr></table>",
    },
    .{
        .accepted = true,
        .source = "<table><script>var x = 1;</script><tr><td>y</td></tr></table>",
    },
    .{ .accepted = true, .source = "<table><style>td{}</style><tr><td>y</td></tr></table>" },
    .{
        .accepted = true,
        .source = "<table><template><div>x</div></template><tr><td>y</td></tr></table>",
    },
    .{ .accepted = true, .source = "<table>{{ rows }}</table>" },
    .{
        .accepted = true,
        .source = "<table>{% for r in rows %}<tr><td>{{ r }}</td></tr>{% endfor %}</table>",
    },
    .{ .accepted = true, .source = "<table><tr>{% if x %}<td>a</td>{% endif %}</tr></table>" },
    .{ .accepted = true, .source = "<table><!-- note --><tr><td>y</td></tr></table>" },
    .{
        .accepted = true,
        .source = "<table><!-- {% if a %}x{% endif %} --><tr><td>y</td></tr></table>",
    },
};

const cases_foreign_content = [_]Case{
    .{ .accepted = false, .source = "<svg><div></div></svg>" },
    .{ .accepted = false, .source = "<svg><path d=\"\"/><b>x</b></svg>" },
    .{ .accepted = false, .source = "<p><svg><p>x</p></svg></p>" },
    .{ .accepted = false, .source = "<svg><font color=\"red\">x</font></svg>" },
    .{ .accepted = false, .source = "<svg><font face=\"serif\">x</font></svg>" },
    .{ .accepted = false, .source = "<svg><font size=\"3\">x</font></svg>" },
    .{ .accepted = false, .source = "<svg><title>x<b></title></svg>" },
    .{ .accepted = false, .source = "<svg><style><b>x</style></svg>" },
    .{ .accepted = false, .source = "<svg><script><b>x</script></svg>" },
    .{ .accepted = false, .source = "<math><div></div></math>" },
    .{
        .accepted = false,
        .source = "<math><annotation-xml encoding=\"application/mathml+xml\"><div>x</div>" ++
            "</annotation-xml></math>",
    },
    .{ .accepted = true, .source = "<svg><path d=\"\"/></svg>" },
    .{ .accepted = true, .source = "<svg/>" },
    .{ .accepted = true, .source = "<svg><font></font></svg>" },
    .{ .accepted = true, .source = "<svg><title>x</title></svg>" },
    .{ .accepted = true, .source = "<svg><title><b>x</b></title></svg>" },
    .{ .accepted = true, .source = "<svg><desc><div>x</div></desc></svg>" },
    .{ .accepted = true, .source = "<svg><foreignObject><div>x</div></foreignObject></svg>" },
    .{ .accepted = true, .source = "<svg><foreignObject><title><b></title></foreignObject></svg>" },
    .{ .accepted = true, .source = "<svg><desc><title><b></title></desc></svg>" },
    .{ .accepted = true, .source = "<math><mi>x</mi></math>" },
    .{ .accepted = true, .source = "<math><mi><b>x</b></mi></math>" },
    .{ .accepted = true, .source = "<math><mi><mglyph/></mi></math>" },
    .{
        .accepted = true,
        .source = "<math><annotation-xml encoding=\"text/html\"><div>x</div>" ++
            "</annotation-xml></math>",
    },
    .{
        .accepted = true,
        .source = "<math><annotation-xml encoding=\"application/xhtml+xml\"><div>x</div>" ++
            "</annotation-xml></math>",
    },
    .{ .accepted = true, .source = "<svg><![CDATA[a < b]]></svg>" },
};

const cases_dropped_and_rewritten = [_]Case{
    .{ .accepted = false, .source = "<span/>x</span>" },
    .{ .accepted = false, .source = "<my-el/>x</my-el>" },
    .{ .accepted = false, .source = "<div/>x" },
    .{ .accepted = false, .source = "<image src=\"a.png\"></image>" },
    .{ .accepted = false, .source = "<image src=\"a.png\">" },
    .{ .accepted = false, .source = "<div><head></head></div>" },
    .{ .accepted = false, .source = "<div><head></div>" },
    .{ .accepted = false, .source = "<div><frame></frame></div>" },
    .{ .accepted = false, .source = "<div><frame></div>" },
    .{ .accepted = false, .source = "<div><frameset></frameset></div>" },
    .{ .accepted = false, .source = "<div><frameset></div>" },
    .{ .accepted = false, .source = "<div><body class=\"x\"></div>" },
    .{ .accepted = false, .source = "<div><html lang=\"en\"></div>" },
    .{ .accepted = false, .source = "<svg><foreignObject><span/>x</span></foreignObject></svg>" },
    .{
        .accepted = true,
        .source = "<!DOCTYPE html><html><head><title>t</title></head>" ++
            "<body><div>x</div></body></html>",
    },
    .{
        .accepted = true,
        .source = "<html><head></head><frameset><frame src=\"a.html\">" ++
            "<frame src=\"b.html\"></frameset></html>",
    },
    .{ .accepted = true, .source = "<img src=\"a.png\"/><br/><input type=\"text\"/>" },
    .{ .accepted = true, .source = "<svg><rect/><path d=\"\"/></svg>" },
};

const cases_html_tokenizer = [_]Case{
    .{ .accepted = false, .source = "<a href=\"x\"\"></a>" },
    .{ .accepted = false, .source = "<div class=\"a\" \"b\"></div>" },
    .{ .accepted = false, .source = "<div class=a\"b\"></div>" },
    .{ .accepted = false, .source = "<div class=\"a" },
    .{ .accepted = false, .source = "<div class=\"a\" class=\"b\"></div>" },
    .{ .accepted = false, .source = "<div CLASS=\"a\" class=\"b\"></div>" },
    .{ .accepted = false, .source = "<div class=\"a\"{% if x %} class=\"b\"{% endif %}></div>" },
    .{
        .accepted = false,
        .source = "<div {% if x %}class=\"a\"{% else %}class=\"b\"{% endif %} class=\"c\"></div>",
    },
    .{ .accepted = false, .source = "<div a=\"1\"b=\"2\"></div>" },
    .{ .accepted = false, .source = "<div a<b></div>" },
    .{ .accepted = false, .source = "<div =a></div>" },
    .{ .accepted = false, .source = "<div class=a=b></div>" },
    .{ .accepted = false, .source = "<div class=a'b></div>" },
    .{ .accepted = false, .source = "<div class=a`b></div>" },
    .{ .accepted = false, .source = "<div class=a<b ></div>" },
    .{ .accepted = false, .source = "<div class=></div>" },
    .{ .accepted = false, .source = "<div / a=\"1\"></div>" },
    .{ .accepted = false, .source = "<div a=\"1\"/b=\"2\"></div>" },
    .{ .accepted = false, .source = "<div a" },
    .{ .accepted = false, .source = "<div></div foo=\"1\">" },
    .{ .accepted = false, .source = "<div></div/>" },
    .{ .accepted = false, .source = "</>" },
    .{ .accepted = false, .source = "<1>" },
    .{ .accepted = false, .source = "</1>" },
    .{ .accepted = false, .source = "<!-->" },
    .{ .accepted = false, .source = "<!--->" },
    .{ .accepted = false, .source = "<!-- a <!-- b -->" },
    .{ .accepted = false, .source = "<!-- a --!>" },
    .{ .accepted = false, .source = "<!-- unclosed" },
    .{ .accepted = false, .source = "<?php x ?>" },
    .{ .accepted = false, .source = "<![CDATA[x]]>" },
    .{ .accepted = false, .source = "<!foo>" },
    .{ .accepted = false, .source = "<p>&copy 2024</p>" },
    .{ .accepted = false, .source = "<p>&notarealentity;</p>" },
    .{ .accepted = false, .source = "<p>&foobar;</p>" },
    .{ .accepted = false, .source = "<p>&#0;</p>" },
    .{ .accepted = false, .source = "<p>&#xD800;</p>" },
    .{ .accepted = false, .source = "<p>&#;</p>" },
    .{ .accepted = false, .source = "<p>&#128;</p>" },
    .{ .accepted = false, .source = "<p>&#13;</p>" },
    .{ .accepted = false, .source = "<p>&#x110000;</p>" },
    .{ .accepted = false, .source = "<p>&#xFDD0;</p>" },
    .{ .accepted = false, .source = "<p>&#65</p>" },
    .{ .accepted = false, .source = "<a href=\"?a=1&copy 2\">x</a>" },
    .{ .accepted = false, .source = "<title>&copy 2024</title>" },
    .{ .accepted = false, .source = "<svg><style>&copy 2024 <1></style></svg>" },
    .{ .accepted = false, .source = "<p>\x00</p>" },
    .{ .accepted = false, .source = "<p>\x01</p>" },
    .{ .accepted = false, .source = "<p>\x7f</p>" },
    .{ .accepted = false, .source = "<p>\u{0080}</p>" },
    .{ .accepted = false, .source = "<p>\u{FDD0}</p>" },
    .{ .accepted = false, .source = "<p>\u{FFFF}</p>" },
    .{
        .accepted = true,
        .source = "<div {% if x %}class=\"a\"{% else %}class=\"b\"{% endif %}></div>",
    },
    .{ .accepted = true, .source = "<div data-{{ k1 }}=\"1\" data-{{ k2 }}=\"2\"></div>" },
    .{ .accepted = true, .source = "<{{ tag }}>x</{{ tag }}>" },
    .{ .accepted = true, .source = "<!-- a <!-->" },
    .{ .accepted = true, .source = "<!-- -- -->" },
    .{ .accepted = true, .source = "<!-- &copy 2024 <1> -->" },
    .{ .accepted = false, .source = "<!-- \x00 -->" },
    .{
        .accepted = true,
        .source = "<p>&amp; &nbsp; &copy; &mdash; &NotEqual; &#65; &#x41; &#9; &#10; &#12;</p>",
    },
    .{ .accepted = true, .source = "<a href=\"?a=1&b=2&copy=3\">x</a>" },
    .{ .accepted = true, .source = "<p>a &amp; b & c</p>" },
    .{ .accepted = true, .source = "<title><1></title>" },
    .{ .accepted = true, .source = "<script>a &copy 2024 <1></script>" },
    .{ .accepted = true, .source = "<p>\t\n\x0c\r\u{00A0}\u{FEFF}</p>" },
    .{ .accepted = true, .source = "{# \x00 #}<p>ok</p>" },
};

test "content placed directly in a table follows HTML foster and colgroup rules" {
    try expect_verdicts(&cases_table_context);
    try expect_verdicts_branched(&cases_table_context);

    try expect_diagnostic_kinds(
        "<table><form><tr><td>x</td></tr></form></table>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<table><tr><form><td>x</td></form></tr></table>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<table><div><tr><td>x</td></tr></div></table>",
        &.{ .unexpected_open_tag, .unclosed_element, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<table><table></table></table>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<table><colgroup><div></div></colgroup></table>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<table><tr><td><col></td></tr></table>",
        &.{ .unexpected_close_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<table>x<tr><td>y</td></tr></table>",
        &.{.unexpected_table_text},
    );
    try expect_diagnostic_kinds(
        "{% if a %}<table><form><tr><td>x</td></tr></form></table>{% endif %}",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "{% if a %}<table>x<tr><td>y</td></tr></table>{% endif %}",
        &.{.unexpected_table_text},
    );
}

test "HTML breakout tags and non-raw foreign children match SVG and MathML rules" {
    try expect_verdicts(&cases_foreign_content);
    try expect_verdicts_branched(&cases_foreign_content);

    try expect_diagnostic_kinds(
        "<svg><div></div></svg>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<svg><path d=\"\"/><b>x</b></svg>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<p><svg><p>x</p></svg></p>",
        &.{ .unexpected_open_tag, .unexpected_close_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<svg><style><b>x</style></svg>",
        &.{
            .unexpected_open_tag,
            .unexpected_close_tag,
            .unexpected_close_tag,
            .unclosed_element,
        },
    );
    try expect_diagnostic_kinds(
        "<svg><title>x<b></title></svg>",
        &.{
            .unexpected_close_tag,
            .unexpected_close_tag,
            .unclosed_element,
            .unclosed_element,
            .unclosed_element,
        },
    );
    try expect_diagnostic_kinds(
        "{% if a %}<p><svg><p>x</p></svg></p>{% endif %}",
        &.{ .unexpected_open_tag, .unexpected_close_tag, .unexpected_close_tag },
    );
}

test "active formatting elements reopen and adopt without stray end tag errors" {
    try expect_diagnostic_kinds("<p><strong>Note:</p> text</strong>", &.{.unclosed_element});
    try expect_diagnostic_kinds("<b><i>x</b>y</i>", &.{.unclosed_element});
    try expect_diagnostic_kinds("<div><b>x</div><div>y</b></div>", &.{.unclosed_element});
    try expect_diagnostic_kinds("<li><em>a<li>b</em></li>", &.{.unclosed_element});
    try expect_diagnostic_kinds("<p><b>x</p> </b>", &.{.unclosed_element});
    try expect_diagnostic_kinds("<b><div>x</b></div>", &.{.unclosed_element});
    try expect_diagnostic_kinds(
        "<p><b>x</p></b>",
        &.{ .unclosed_element, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<div><table><tr><td><b>x</td></b></tr></table></div>",
        &.{ .unclosed_element, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<div><object><b>x</object> y</b></div>",
        &.{ .unclosed_element, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<div><template><b>x</template> y</b></div>",
        &.{ .unclosed_element, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "{% if a %}<p><strong>Note:</p> text</strong>{% endif %}",
        &.{.unclosed_element},
    );
    try expect_diagnostic_kinds(
        "{% if a %}<p><b>x</p></b>{% endif %}",
        &.{ .unclosed_element, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<p><b>x</p>{% if a %}y{% else %}z{% endif %}</b>",
        &.{.unclosed_element},
    );
    try expect_diagnostic_kinds(
        "<p><b>x</p>{% if a %}y{% endif %}</b>",
        &.{ .unclosed_element, .unexpected_close_tag },
    );
}

test "self-closing non-void, rewritten image, and dropped root tags match HTML" {
    try expect_verdicts(&cases_dropped_and_rewritten);
    try expect_verdicts_branched(&cases_dropped_and_rewritten);

    try expect_diagnostic_kinds("<span/>x</span>", &.{.self_closing_non_void});
    try expect_diagnostic_kinds("<my-el/>x</my-el>", &.{.self_closing_non_void});
    try expect_diagnostic_kinds("<div/>x", &.{ .self_closing_non_void, .unclosed_element });
    try expect_diagnostic_kinds(
        "<image src=\"a.png\"></image>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds("<image src=\"a.png\">", &.{.unexpected_open_tag});
    try expect_diagnostic_kinds(
        "<div><head></head></div>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds("<div><head></div>", &.{.unexpected_open_tag});
    try expect_diagnostic_kinds(
        "<div><frame></frame></div>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds(
        "<div><frameset></frameset></div>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds("<div><body class=\"x\"></div>", &.{.unexpected_open_tag});
    try expect_diagnostic_kinds("<div><html lang=\"en\"></div>", &.{.unexpected_open_tag});
    try expect_diagnostic_kinds(
        "{% if a %}<div/>x{% endif %}",
        &.{ .self_closing_non_void, .unclosed_element },
    );
}

test "HTML tokenizer parse errors and stray quotes are reported distinctly" {
    try expect_verdicts(&cases_html_tokenizer);

    try expect_diagnostic_kinds(
        "<a href=\"x\"\"></a>",
        &.{ .missing_whitespace_between_attributes, .unexpected_character_in_attribute_name },
    );
    try expect_diagnostic_kinds(
        "<div class=\"a\" \"b\"></div>",
        &.{
            .unexpected_character_in_attribute_name,
            .unexpected_character_in_attribute_name,
        },
    );
    try expect_diagnostic_kinds(
        "<div class=a\"b\"></div>",
        &.{
            .unexpected_character_in_unquoted_attribute_value,
            .unexpected_character_in_unquoted_attribute_value,
        },
    );
    try expect_diagnostic_kinds("<div class=\"a", &.{.unterminated_attribute_value});
    try expect_diagnostic_kinds("<div class=\"a\" class=\"b\"></div>", &.{.duplicate_attribute});
    try expect_diagnostic_kinds(
        "<div class=\"a\"{% if x %} class=\"b\"{% endif %}></div>",
        &.{.duplicate_attribute},
    );
    try expect_diagnostic_kinds(
        "<div a=\"1\"b=\"2\"></div>",
        &.{.missing_whitespace_between_attributes},
    );
    try expect_diagnostic_kinds("<div a<b></div>", &.{.unexpected_character_in_attribute_name});
    try expect_diagnostic_kinds("<div =a></div>", &.{.unexpected_equals_before_attribute_name});
    try expect_diagnostic_kinds(
        "<div class=a=b></div>",
        &.{.unexpected_character_in_unquoted_attribute_value},
    );
    try expect_diagnostic_kinds("<div class=></div>", &.{.missing_attribute_value});
    try expect_diagnostic_kinds("<div / a=\"1\"></div>", &.{.unexpected_solidus_in_tag});
    try expect_diagnostic_kinds("<div a", &.{.unterminated_tag});
    try expect_diagnostic_kinds("<div></div foo=\"1\">", &.{.end_tag_with_attributes});
    try expect_diagnostic_kinds("<div></div/>", &.{.end_tag_with_trailing_solidus});
    try expect_diagnostic_kinds("</>", &.{.empty_close_tag});
    try expect_diagnostic_kinds("<1>", &.{.invalid_tag_name});
    try expect_diagnostic_kinds("<!-->", &.{.invalid_comment});
    try expect_diagnostic_kinds("<!--->", &.{.invalid_comment});
    try expect_diagnostic_kinds("<!-- a <!-- b -->", &.{.invalid_comment});
    try expect_diagnostic_kinds("<!-- a --!>", &.{.invalid_comment});
    try expect_diagnostic_kinds("<!-- unclosed", &.{.unterminated_html_comment});
    try expect_diagnostic_kinds("<?php x ?>", &.{.invalid_comment});
    try expect_diagnostic_kinds("<![CDATA[x]]>", &.{.invalid_comment});
    try expect_diagnostic_kinds("<p>&copy 2024</p>", &.{.invalid_character_reference});
    try expect_diagnostic_kinds("<p>&notarealentity;</p>", &.{.invalid_character_reference});
    try expect_diagnostic_kinds("<p>&foobar;</p>", &.{.invalid_character_reference});
    try expect_diagnostic_kinds("<p>&#0;</p>", &.{.invalid_character_reference});
    try expect_diagnostic_kinds("<p>&#xD800;</p>", &.{.invalid_character_reference});
    try expect_diagnostic_kinds("<p>&#;</p>", &.{.invalid_character_reference});
    try expect_diagnostic_kinds("<p>&#128;</p>", &.{.invalid_character_reference});
    try expect_diagnostic_kinds("<p>\x00</p>", &.{.invalid_input_character});
}

test "branches inside isolated partialdef and block within for loops do not panic" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const broken = [_][]const u8{
        "{% for x in y %}{% partialdef p %}{% if a %}</b>{% endif %}" ++
            "{% endpartialdef %}{% endfor %}",
        "{% for x in y %}{% partialdef p %}{% for a in b %}<b>{% endfor %}" ++
            "{% endpartialdef %}{% endfor %}",
        "{% extends \"b\" %}{% for x in y %}{% block p %}{% if a %}</b>{% endif %}" ++
            "{% endblock %}{% endfor %}",
        "{% for m in a %}{% partialdef p %}{% ifchanged %}<b>{% endifchanged %}" ++
            "{% endpartialdef %}{% endfor %}",
        "{% extends 'b' %}{% for m in a %}{% block m %}<s{% ifchanged %}t{% endifchanged %}" ++
            "{% endblock %}{% endfor %}",
        "{% for x in y %}{% partialdef p %}{% blocktranslate count n=c %}<b>{% plural %}" ++
            "<b>{% endblocktranslate %}{% endpartialdef %}{% endfor %}",
    };

    for (broken) |source| {
        try document.parse(source, &django.vocabulary);
        try std.testing.expect(problem_count(&document) > 0);
    }

    try document.parse(
        "{% for x in y %}{% partialdef p %}{% if a %}<b>x</b>{% endif %}" ++
            "{% endpartialdef %}{% endfor %}",
        &django.vocabulary,
    );
    try std.testing.expectEqual(0, problem_count(&document));
}

test "contrib library tags and filters are checked once loaded and load checks known libraries" {
    const cases = [_]Case{
        .{ .accepted = true, .source = "{% load %}" },
        .{ .accepted = true, .source = "{% load static get_static_prefix from static %}" },
        .{ .accepted = true, .source = "{% load anything from custom_project_tags %}" },
        .{ .accepted = false, .source = "{% load foo from static %}" },
        .{ .accepted = false, .source = "{% load static from i18n %}" },
        .{ .accepted = false, .source = "{% load get_current_timezone_name from tz %}" },
        .{ .accepted = false, .source = "{% load from static %}" },
        .{ .accepted = true, .source = "{{ x|ordinal:1 }}" },
        .{ .accepted = false, .source = "{% load humanize %}{{ x|ordinal:1 }}" },
        .{ .accepted = true, .source = "{% load humanize %}{{ x|ordinal }}{{ x|intcomma:True }}" },
        .{ .accepted = false, .source = "{% load ordinal from humanize %}{{ x|ordinal:1 }}" },
        .{ .accepted = true, .source = "{% load ordinal from humanize %}{{ x|intword:1 }}" },
        .{ .accepted = false, .source = "{% load admin_urls %}{{ x|admin_urlname }}" },
        .{ .accepted = true, .source = "{% load admin_urls %}{{ x|admin_urlname:'changelist' }}" },
        .{ .accepted = false, .source = "{% load admin_urls %}{{ x|admin_urlquote:1 }}" },
        .{ .accepted = false, .source = "{% load admin_urls %}{% add_preserved_filters %}" },
        .{
            .accepted = true,
            .source = "{% load admin_urls %}{% add_preserved_filters u p f as out %}",
        },
        .{ .accepted = false, .source = "{% load admin_list %}{% pagination %}" },
        .{ .accepted = false, .source = "{% load admin_list %}{% pagination cl as out %}" },
        .{ .accepted = true, .source = "{% load admin_list %}{% pagination cl %}" },
        .{ .accepted = true, .source = "{% load admin_list %}{% admin_list_filter cl s as x %}" },
        .{ .accepted = false, .source = "{% load admin_modify %}{{ x|cell_count:1 }}" },
        .{ .accepted = false, .source = "{% load admin_modify %}{% submit_row as out %}" },
        .{ .accepted = true, .source = "{% load admin_modify %}{% submit_row %}" },
        .{
            .accepted = false,
            .source = "{% load admin_filters %}{{ x|truncated_unordered_list }}",
        },
        .{ .accepted = false, .source = "{% load auth %}{% render_password_as_hash %}" },
        .{ .accepted = true, .source = "{% load auth %}{% render_password_as_hash v as out %}" },
        .{ .accepted = false, .source = "{% load log %}{% get_admin_log ten as entries %}" },
        .{ .accepted = true, .source = "{% load log %}{% get_admin_log 10 as entries %}" },
        .{ .accepted = false, .source = "{% load flatpages %}{% get_flatpages %}" },
        .{
            .accepted = true,
            .source = "{% load flatpages %}{% get_flatpages '/a/' for user as pages %}",
        },
    };

    try expect_verdicts(&cases);
}

test "get_flatpages reads its prefix and its user as Django's Variable does" {
    const cases = [_]struct { accepted: bool, prefix: []const u8 }{
        .{ .accepted = false, .prefix = "a-b" },
        .{ .accepted = false, .prefix = "a+b" },
        .{ .accepted = false, .prefix = "x.y-z" },
        .{ .accepted = true, .prefix = "_(prefix)" },
        .{ .accepted = false, .prefix = "_(a-b)" },
        .{ .accepted = false, .prefix = "_(_a)" },
        .{ .accepted = false, .prefix = "_()" },
        .{ .accepted = true, .prefix = "_(\"a-b\")" },
        .{ .accepted = false, .prefix = "_a" },
        .{ .accepted = false, .prefix = "a._b" },
        .{ .accepted = true, .prefix = "-5" },
        .{ .accepted = false, .prefix = "5-3" },
        .{ .accepted = true, .prefix = "1e-5" },
        .{ .accepted = true, .prefix = "2." },
        .{ .accepted = false, .prefix = "-2." },
        .{ .accepted = true, .prefix = "a|upper" },
        .{ .accepted = true, .prefix = "\"user-x\"" },
    };

    for (cases) |case| {
        var buffer: [1 << 8]u8 = undefined;

        const source = try std.mem.print(
            &buffer,
            "{{% load flatpages %}}{{% get_flatpages {s} for {s} as pages %}}",
            .{ case.prefix, case.prefix },
        );

        try expect_verdicts(&.{.{ .accepted = case.accepted, .source = source }});
    }
}

test "the Python version decides which scalars are word characters and digits" {
    const cases = [_]struct { source: []const u8, versions: []const Vocabulary.PythonVersion }{
        .{ .source = "{{ a\u{1c89}b }}", .versions = &.{ .py314, .py315 } },
        .{ .source = "{{ a\u{a7cb}b }}", .versions = &.{ .py314, .py315 } },
        .{ .source = "{{ -\u{10d40} }}", .versions = &.{ .py314, .py315 } },
        .{ .source = "{{ a\u{2ebf0}b }}", .versions = &.{ .py313, .py314, .py315 } },
        .{ .source = "{% with \u{1c89}=1 %}{% endwith %}", .versions = &.{ .py314, .py315 } },
        .{ .source = "{% if \u{1c89} %}{% endif %}", .versions = &.{ .py314, .py315 } },
        .{ .source = "{{ a\u{0345}b }}", .versions = &.{} },
        .{ .source = "{{ a\u{24b6} }}", .versions = &.{} },
    };

    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    for (cases) |case| {
        for (std.enums.values(Vocabulary.PythonVersion)) |version| {
            var vocabulary = django.vocabulary;

            vocabulary.python_version = version;

            try document.parse(case.source, &vocabulary);

            const accepted = std.mem.findScalar(Vocabulary.PythonVersion, case.versions, version);

            try std.testing.expectEqual(accepted != null, problem_count(&document) == 0);
        }
    }
}

test "relative include and extends paths, Unicode word characters, and partial references" {
    const cases = [_]Case{
        .{ .accepted = false, .source = "{% include './a.html'|upper %}" },
        .{ .accepted = false, .source = "{% extends \"../a.html\"|lower %}" },
        .{ .accepted = true, .source = "{% include './a.html'|default:'x' %}" },
        .{ .accepted = true, .source = "{% include ./a.html %}" },
        .{ .accepted = true, .source = "{% extends ./x %}" },
        .{ .accepted = false, .source = "{% include ./a/b.html %}" },
        .{ .accepted = false, .source = "{% include './a\"b.html' %}" },
        .{ .accepted = false, .source = "{{ नाम }}" },
        .{ .accepted = false, .source = "{{ a\u{0345}b }}" },
        .{ .accepted = false, .source = "{{ a\u{24b6} }}" },
        .{ .accepted = false, .source = "{{ x|default:नाम }}" },
        .{ .accepted = false, .source = "{% with नाम=1 %}{% endwith %}" },
        .{ .accepted = false, .source = "{{ -\u{10d40} }}" },
        .{ .accepted = true, .source = "{{ café }}{{ १२३ }}" },
        .{ .accepted = false, .source = "{% partial nope %}" },
        .{
            .accepted = false,
            .source = "{% extends \"b\" %}{% block c %}{% partial nope %}{% endblock %}",
        },
        .{ .accepted = true, .source = "{% partial p %}{% partialdef p %}x{% endpartialdef %}" },
    };

    try expect_verdicts(&cases);
}

test "DOCTYPE syntax and stray DOCTYPE diagnostics match HTML" {
    const cases = [_]Case{
        .{
            .accepted = true,
            .source = "<!DOCTYPE html><html><head><title>t</title></head></html>",
        },
        .{ .accepted = true, .source = "<!DOCTYPE html SYSTEM \"about:legacy-compat\">" },
        .{ .accepted = true, .source = "{% load static %}<!DOCTYPE html>" },
        .{ .accepted = true, .source = "<!-- c -->\n<!DOCTYPE html>" },
        .{ .accepted = false, .source = "<!DOCTYPE html x>" },
        .{ .accepted = false, .source = "<!DOCTYPE html PUBLIC\"x\">" },
        .{ .accepted = false, .source = "<!DOCTYPE html PUBLIC>" },
        .{ .accepted = false, .source = "<!DOCTYPE html PUBLIC \"-//W3C//DTD HTML 4.01//EN\">" },
        .{ .accepted = false, .source = "<!DOCTYPE foo>" },
        .{ .accepted = false, .source = "<!DOCTYPE html\n<html>" },
    };

    try expect_verdicts(&cases);

    try expect_diagnostic_kinds(
        "<!DOCTYPE html><!DOCTYPE html><html><head><title>t</title></head><body></body></html>",
        &.{.unexpected_doctype},
    );
    try expect_diagnostic_kinds(
        "<!DOCTYPE html><html><body><!DOCTYPE html></body></html>",
        &.{.unexpected_doctype},
    );
    try expect_diagnostic_kinds("<html><!DOCTYPE html></html>", &.{.unexpected_doctype});
    try expect_diagnostic_kinds("<p>x</p><!DOCTYPE html>", &.{.unexpected_doctype});
    try expect_diagnostic_kinds("x<!DOCTYPE html>", &.{.unexpected_doctype});
    try expect_diagnostic_kinds(
        "{% if a %}<p>x</p>{% else %}<p>y</p>{% endif %}<!DOCTYPE html>",
        &.{.unexpected_doctype},
    );
}

test "a byte order mark that opens the file is no text in either dialect" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const mark = "\u{feff}";
    const page = "<html lang=\"en\"><head><title>t</title></head><body><p>x</p></body></html>";

    const cases = [_]struct { kinds: []const Document.Diagnostic.Kind, source: []const u8 }{
        .{ .kinds = &.{}, .source = mark },
        .{ .kinds = &.{}, .source = mark ++ page },
        .{ .kinds = &.{}, .source = mark ++ "<!DOCTYPE html>" ++ page },
        .{ .kinds = &.{}, .source = mark ++ "\n<!DOCTYPE html>" ++ page },
        .{ .kinds = &.{}, .source = mark ++ "<!-- c --><!DOCTYPE html>" ++ page },
        .{ .kinds = &.{.invalid_doctype}, .source = mark ++ "<!DOCTYPE foo>" ++ page },
        .{
            .kinds = &.{
                .unexpected_open_tag,
                .unexpected_open_tag,
                .unexpected_close_tag,
                .unexpected_open_tag,
            },
            .source = "<!DOCTYPE html>" ++ mark ++ page,
        },
    };

    for ([_]*const Vocabulary{ &.empty, &django.vocabulary }) |vocabulary| {
        for (cases) |case| {
            try document.parse(case.source, vocabulary);

            const diagnostics = document.diagnostics();

            try std.testing.expectEqual(case.kinds.len, diagnostics.len);

            for (case.kinds, diagnostics) |kind, held| {
                try std.testing.expectEqual(kind, held.kind);
            }
        }
    }

    try expect_diagnostic_kinds(mark ++ "{% load static %}<!DOCTYPE html>" ++ page, &.{});
    try expect_diagnostic_kinds(mark ++ mark ++ "<!DOCTYPE html>", &.{.unexpected_doctype});
}

test "front matter that opens the file is no text in either dialect" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const page = "<!DOCTYPE html><html lang=\"en\"><head><title>t</title></head></html>";
    const unexpected = [_]Document.Diagnostic.Kind{.unexpected_doctype};

    const cases = [_]struct { kinds: []const Document.Diagnostic.Kind, source: []const u8 }{
        .{ .kinds = &.{}, .source = "---\n---\n" ++ page },
        .{ .kinds = &.{}, .source = "---\na: <b>\nendif\n---\n" ++ page },
        .{ .kinds = &.{}, .source = "+++\na = 1\n+++\n" ++ page },
        .{ .kinds = &.{}, .source = "\u{feff}---\r\na: b\r\n---\r\n" ++ page },
        .{ .kinds = &unexpected, .source = "---\na: b\n<!DOCTYPE html>" },
        .{ .kinds = &unexpected, .source = " ---\n---\n<!DOCTYPE html>" },
    };

    for ([_]*const Vocabulary{ &.empty, &django.vocabulary }) |vocabulary| {
        for (cases) |case| {
            try document.parse(case.source, vocabulary);

            const diagnostics = document.diagnostics();

            try std.testing.expectEqual(case.kinds.len, diagnostics.len);

            for (case.kinds, diagnostics) |kind, held| {
                try std.testing.expectEqual(kind, held.kind);
            }
        }
    }

    try expect_diagnostic_kinds("---\na: {{ b }}\n---\n<p>x</p>\n", &.{});
    try expect_diagnostic_kinds("---\n{% if a %}\n---\n<p>x</p>\n", &.{.unmatched_opener});
}

test "HTML tokenizer parse errors run in the html dialect" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const cases = [_]struct { kind: Document.Diagnostic.Kind, source: []const u8 }{
        .{
            .kind = .missing_whitespace_between_attributes,
            .source = "<div a=\"1\"b=\"2\">x</div>",
        },
        .{ .kind = .invalid_comment, .source = "<!-- a --!>" },
        .{ .kind = .invalid_character_reference, .source = "&#0;" },
        .{ .kind = .end_tag_with_trailing_solidus, .source = "<p></p/>" },
        .{ .kind = .empty_close_tag, .source = "</>" },
        .{ .kind = .invalid_comment, .source = "<?php x ?>" },
        .{ .kind = .invalid_tag_name, .source = "<1>" },
        .{ .kind = .invalid_input_character, .source = "<p>\x01</p>" },
    };

    for (cases) |case| {
        try document.parse(case.source, &Vocabulary.empty);
        try std.testing.expect(document.diagnostics().len > 0);
        try std.testing.expectEqual(case.kind, document.diagnostics()[0].kind);
    }
}

test "formatting end tags over options, stray table parts, and end tag attribute errors" {
    const cases = [_]Case{
        .{ .accepted = false, .source = "<b><option>x</b>" },
        .{ .accepted = false, .source = "<em><option>x</em>y" },
        .{ .accepted = false, .source = "<a href=x><option>x</a>" },
        .{ .accepted = false, .source = "<font><optgroup><option>x</font>" },
        .{ .accepted = false, .source = "<b><option>x<option>y</b>" },
        .{ .accepted = true, .source = "<div><option>x</div>" },
        .{ .accepted = false, .source = "<div><td>x</td></div>" },
        .{ .accepted = false, .source = "<div><colgroup></colgroup></div>" },
        .{ .accepted = false, .source = "<p><caption>x</caption></p>" },
        .{ .accepted = false, .source = "<span><col></span>" },
        .{ .accepted = false, .source = "<ul><li><td>x</td></li></ul>" },
        .{ .accepted = true, .source = "<tr><td>a</td></tr><tr><td>b</td></tr>" },
        .{ .accepted = true, .source = "<template><tr><td>x</td></tr></template>" },
    };

    try expect_verdicts(&cases);
    try expect_verdicts_branched(&cases);

    try expect_diagnostic_kinds(
        "<div><tr>x</tr></div>",
        &.{ .unexpected_open_tag, .unexpected_close_tag },
    );
    try expect_diagnostic_kinds("<p></p/><div>x</div>", &.{.end_tag_with_trailing_solidus});
    try expect_diagnostic_kinds("<i></i/><b>x</b>", &.{.end_tag_with_trailing_solidus});
    try expect_diagnostic_kinds(
        "</span/><div a=1 a=2>x</div>",
        &.{ .unexpected_close_tag, .duplicate_attribute, .end_tag_with_trailing_solidus },
    );
    try expect_diagnostic_kinds(
        "<div>x</div lang lang>",
        &.{ .end_tag_with_attributes, .duplicate_attribute },
    );
    try expect_diagnostic_kinds(
        "<div>x</div a=>",
        &.{ .end_tag_with_attributes, .missing_attribute_value },
    );
    try expect_diagnostic_kinds(
        "<div>x</div a=\"b\"c>",
        &.{ .end_tag_with_attributes, .missing_whitespace_between_attributes },
    );
    try expect_diagnostic_kinds(
        "<div>x</div//>",
        &.{ .unexpected_solidus_in_tag, .end_tag_with_trailing_solidus },
    );
}

test "Django tag lexing, branch-aware tag checks, loop correlation, and independent choices" {
    try expect_diagnostic_kinds("<my=el>x</my=el>", &.{});
    try expect_diagnostic_kinds(
        "<div a=b\"c/>x</div>",
        &.{.unexpected_character_in_unquoted_attribute_value},
    );
    try expect_diagnostic_kinds("<div a\"b a>x</div>", &.{.unexpected_character_in_attribute_name});
    try expect_diagnostic_kinds(
        "<n =x =a =x>y</n>",
        &.{
            .duplicate_attribute,
            .unexpected_equals_before_attribute_name,
            .unexpected_equals_before_attribute_name,
        },
    );
    try expect_diagnostic_kinds("<d=/>x", &.{ .self_closing_non_void, .unclosed_element });
    try expect_diagnostic_kinds(
        "<a/=x/>x",
        &.{
            .self_closing_non_void,
            .unclosed_element,
            .unexpected_solidus_in_tag,
            .unexpected_equals_before_attribute_name,
        },
    );
    try expect_diagnostic_kinds(
        "<em title={% if a %}k{% endif %}>x</em>",
        &.{.missing_attribute_value},
    );
    try expect_diagnostic_kinds(
        "<em title={% if a %}{% else %}k{% endif %}>x</em>",
        &.{.missing_attribute_value},
    );
    try expect_diagnostic_kinds(
        "<em title={% for x in l %}k{% endfor %}>x</em>",
        &.{.missing_attribute_value},
    );
    try expect_diagnostic_kinds(
        "<em title={% comment %}k{% endcomment %}>x</em>",
        &.{.missing_attribute_value},
    );
    try expect_diagnostic_kinds(
        "<em title={% load static %}>x</em>",
        &.{.missing_attribute_value},
    );
    try expect_diagnostic_kinds(
        "<div id={% if a %}k{% endif %} {% if not a %}id=\"2\"{% endif %}>y</div>",
        &.{
            .unexpected_character_in_unquoted_attribute_value,
            .unexpected_character_in_unquoted_attribute_value,
            .unexpected_character_in_unquoted_attribute_value,
        },
    );

    const correlated = [_]Case{
        .{
            .accepted = true,
            .source = "<li>{% for i in l %}<em>{% for j in l %}<section>{% endfor %}<li></li>" ++
                "{% for j in l %}</section>{% endfor %}</em>{% endfor %}</li>",
        },
        .{
            .accepted = true,
            .source = "{% if a %}{% for i in l %}{% if a %}<p>{% endif %}</p>" ++
                "{% endfor %}{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}{% for i in l %}<a>{% if a %}</a>{% endif %}" ++
                "{% endfor %}{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}<em>{% for i in l %}{% if not a %}</div>{% endif %}{% endfor %}" ++
                "</em>{% endif %}",
        },
        .{
            .accepted = false,
            .source = "{% for i in l %}<ul>{% if a %}</ul>{% endif %}{% endfor %}" ++
                "{% if a %}</ul>{% endif %}",
        },
        .{
            .accepted = false,
            .source = "{% for i in l1 %}{% if a %}<i>{% else %}<b>{% endif %}{% endfor %}" ++
                "{% for j in l2 %}{% if not a %}<i>{% else %}<p>{% endif %}{% endfor %}" ++
                "{% if a %}</i>{% endif %}",
        },
        .{
            .accepted = false,
            .source = "{% for l in l %}<div>{% for j in l %}</div>{% endfor %}{% endfor %}",
        },
        .{
            .accepted = false,
            .source = "{% if b %}<div>{% endif %}{% if a %}</div>{% endif %}",
        },
        .{
            .accepted = false,
            .source = "{% if a %}<a>{% endif %}<ul>{% for i in l %}<a></a>{% endfor %}</ul>" ++
                "{% if a %}</a>{% endif %}",
        },
    };

    try expect_verdicts(&correlated);
}

const DjangoGolden = struct {
    @"error": ?GoldenError,
    id: []const u8,
    source: []const u8,
};

const GoldenError = struct {
    kind: Document.Diagnostic.Kind,
    offset: ?u32,

    fn matches(golden: GoldenError, diagnostic: *const Document.Diagnostic) bool {
        if (golden.kind != diagnostic.kind) return false;

        const offset = golden.offset orelse return true;

        return offset == diagnostic.span.offset;
    }
};

const HTMLGolden = struct {
    dialect: []const u8,
    errors: []const GoldenError,
    id: []const u8,
    recovered: bool,
    source: []const u8,
};

fn is_template_diagnostic(kind: Document.Diagnostic.Kind) bool {
    assert(kind.title().len > 0);

    return switch (kind) {
        .empty_template_tag,
        .empty_template_variable,
        .invalid_tag_arguments,
        .invalid_template_variable,
        .misplaced_extends,
        .missing_intermediate,
        .repeated_block_name,
        .repeated_extends,
        .tag_not_allowed,
        .unmatched_closer,
        .unmatched_intermediate,
        .unmatched_opener,
        .unterminated_template_comment,
        .unterminated_template_tag,
        .unterminated_template_variable,
        => true,
        else => false,
    };
}

fn is_reported(document: *const Document, golden: GoldenError) bool {
    for (document.diagnostics()) |*held| {
        if (golden.matches(held)) return true;
    }

    return false;
}

fn is_django_matched(document: *const Document, golden: *const DjangoGolden) bool {
    if (golden.@"error") |held| return is_reported(document, held);

    for (document.diagnostics()) |held| {
        if (is_template_diagnostic(held.kind)) return false;
    }

    return true;
}

fn is_html_matched(document: *const Document, golden: *const HTMLGolden) bool {
    for (golden.errors) |held| {
        if (!is_reported(document, held)) return false;
    }

    if (!golden.recovered) return true;

    for (document.diagnostics()) |*diagnostic| {
        const expected = for (golden.errors) |held| {
            if (held.matches(diagnostic)) break true;
        } else false;

        if (!expected) return false;
    }

    return true;
}

test "Django reports each golden error with the same kind at the same offset" {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();

    const arena = arena_state.allocator();
    const bytes = try std.Io.Dir.cwd().readFileAlloc(
        std.testing.io,
        "tests/fixtures/golden-django-diagnostics.json",
        arena,
        .limited(1 << 22),
    );
    const parsed = try std.json.parseFromSlice(
        []const DjangoGolden,
        arena,
        bytes,
        .{ .ignore_unknown_fields = false },
    );
    const cases = parsed.value;

    try std.testing.expect(cases.len >= 200);

    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var mismatch_count: u32 = 0;

    for (cases) |*case| {
        try document.parse(case.source, &django.vocabulary);

        if (is_django_matched(&document, case)) continue;

        std.debug.print("Django 6.2 differs on {s}\n", .{case.id});

        mismatch_count += 1;
    }

    try std.testing.expectEqual(0, mismatch_count);
}

test "the Nu Html Checker reports each golden error with the same kind at the same offset" {
    const gpa = std.testing.allocator;
    var arena_state: std.heap.ArenaAllocator = .init(gpa);
    defer arena_state.deinit();

    const arena = arena_state.allocator();
    const bytes = try std.Io.Dir.cwd().readFileAlloc(
        std.testing.io,
        "tests/fixtures/golden-html-diagnostics.json",
        arena,
        .limited(1 << 22),
    );
    const parsed = try std.json.parseFromSlice(
        []const HTMLGolden,
        arena,
        bytes,
        .{ .ignore_unknown_fields = false },
    );
    const cases = parsed.value;

    try std.testing.expect(cases.len >= 200);

    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var mismatch_count: u32 = 0;

    for (cases) |*case| {
        const vocabulary = if (std.mem.eql(u8, case.dialect, "html"))
            &Vocabulary.empty
        else
            &django.vocabulary;

        try document.parse(case.source, vocabulary);

        if (is_html_matched(&document, case)) continue;

        std.debug.print("the Nu Html Checker differs on {s}\n", .{case.id});

        mismatch_count += 1;
    }

    try std.testing.expectEqual(0, mismatch_count);
}

const ChainHalves = struct {
    closes: [3][]const u8,
    opens: [3][]const u8,
};

const LoopItemCase = struct {
    expected: ?Document.Blocks.Block.Item,
    source: []const u8,
};

const LoopOracleQuery = struct {
    closer: PositionKind,
    opener: PositionKind,
    tag_index: u32,
};

const LoopStep = struct {
    index: u32,
    length: u32,
};

const PairHalves = struct {
    closes: [2][]const u8,
    opens: [2][]const u8,
};

const PositionExpression = struct {
    kind: PositionKind,
    text: []const u8,
};

const PositionKind = enum {
    first,
    last,
    not_first,
    not_last,
};

fn html_rendering_is_broken(document: *Document, html: []const u8) !bool {
    assert(html.len <= std.math.maxInt(u32));

    try document.parse(html, &Vocabulary.empty);

    return document.diagnostics().len > 0;
}

fn position_holds(kind: PositionKind, step: LoopStep) bool {
    assert(step.index < step.length);

    return switch (kind) {
        .first => step.index == 0,
        .last => step.index + 1 == step.length,
        .not_first => step.index != 0,
        .not_last => step.index + 1 != step.length,
    };
}

fn chain_oracle_broken(document: *Document, halves: *const ChainHalves) !bool {
    assert(halves.opens[0].len <= 16);
    assert(halves.closes[0].len <= 16);

    var buffer: [64]u8 = undefined;

    for (0..4) |bits| {
        const first = (bits & 1) != 0;
        const second = (bits & 2) != 0;
        const branch: usize = if (first) 0 else if (second) 1 else 2;
        const html = std.mem.print(&buffer, "{s}x{s}", .{
            halves.opens[branch],
            halves.closes[branch],
        }) catch unreachable;

        if (try html_rendering_is_broken(document, html)) return true;
    }

    return false;
}

fn equality_oracle_broken(document: *Document, halves: *const PairHalves) !bool {
    assert(halves.opens[0].len <= 16);
    assert(halves.closes[0].len <= 16);

    var buffer: [64]u8 = undefined;

    for (0..3) |value| {
        const open = if (value == 0) halves.opens[0] else if (value == 1) halves.opens[1] else "";
        const close = if (value == 0)
            halves.closes[0]
        else if (value == 1)
            halves.closes[1]
        else
            "";
        const html = std.mem.print(&buffer, "{s}x{s}", .{ open, close }) catch unreachable;

        if (try html_rendering_is_broken(document, html)) return true;
    }

    return false;
}

fn nested_oracle_broken(
    document: *Document,
    halves: *const PairHalves,
    nested_first: bool,
) !bool {
    assert(halves.opens[0].len <= 16);
    assert(halves.closes[0].len <= 16);

    var buffer: [64]u8 = undefined;

    for (0..4) |bits| {
        const outer = (bits & 1) != 0;
        const inner = (bits & 2) != 0;
        const both = outer and inner;
        const open = if (nested_first)
            if (!outer) "" else if (inner) halves.opens[0] else halves.opens[1]
        else if (both)
            halves.opens[0]
        else
            halves.opens[1];
        const close = if (nested_first)
            if (both) halves.closes[0] else halves.closes[1]
        else if (!outer)
            ""
        else if (inner)
            halves.closes[0]
        else
            halves.closes[1];
        const html = std.mem.print(&buffer, "{s}x{s}", .{ open, close }) catch unreachable;

        if (try html_rendering_is_broken(document, html)) return true;
    }

    return false;
}

fn loop_oracle_broken(document: *Document, query: LoopOracleQuery) !bool {
    const open_tags = [_][]const u8{ "<span>", "<div>", "<section>" };
    const close_tags = [_][]const u8{ "</span>", "</div>", "</section>" };

    assert(query.tag_index < open_tags.len);

    var buffer: [512]u8 = undefined;

    for (0..7) |count| {
        const length: u32 = @intCast(count);
        var position: usize = 0;

        for (0..length) |item_index| {
            const step: LoopStep = .{ .index = @intCast(item_index), .length = length };

            if (position_holds(query.opener, step)) {
                const text = open_tags[query.tag_index];

                @memcpy(buffer[position..][0..text.len], text);
                position += text.len;
            }

            buffer[position] = 'y';
            position += 1;

            if (position_holds(query.closer, step)) {
                const text = close_tags[query.tag_index];

                @memcpy(buffer[position..][0..text.len], text);
                position += text.len;
            }
        }

        if (try html_rendering_is_broken(document, buffer[0..position])) return true;
    }

    return false;
}

test "Django if/elif/else chains pair matching branches across blocks" {
    try expect_diagnostic_kinds(
        "{% if z %}{% elif r %}{% else %}<div>{% endif %}x" ++
            "{% if z %}{% elif r %}</div>{% else %}{% endif %}",
        &.{ .unexpected_close_tag, .unclosed_element },
    );

    const cases = [_]Case{
        .{
            .accepted = true,
            .source = "{% if z %}{% elif r %}<div>{% endif %}x" ++
                "{% if z %}{% elif r %}</div>{% endif %}",
        },
        .{
            .accepted = false,
            .source = "{% if a %}<div>{% elif b %}<span>{% else %}<section>{% endif %}x" ++
                "{% if a %}</div>{% elif b %}</span>{% endif %}",
        },
        .{
            .accepted = false,
            .source = "{% if a %}<div>{% elif b %}<span>{% endif %}x" ++
                "{% if a %}</div>{% elif b %}</span>{% else %}</section>{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}<div>{% elif b %}<span>{% elif c %}<section>{% endif %}x" ++
                "{% if a %}</div>{% elif b %}</span>{% elif c %}</section>{% endif %}",
        },
        .{
            .accepted = false,
            .source = "{% if a %}<div>{% elif b %}<span>{% elif c %}<section>{% endif %}x" ++
                "{% if a %}</div>{% elif b %}</section>{% elif c %}</span>{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}<div>{% elif b %}<span>{% endif %}x" ++
                "{% if a %}</div>{% else %}{% if b %}</span>{% endif %}{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if s == 'a' %}<div>{% elif s == 'b' %}<span>{% endif %}x" ++
                "{% if s == 'b' %}</span>{% elif s == 'a' %}</div>{% endif %}",
        },
        .{
            .accepted = false,
            .source = "{% for x in l %}{% if flag %}{% elif x %}<div>{% endif %}{% endfor %}",
        },
    };

    try expect_verdicts(&cases);
}

test "Django if/elif/else chains match concrete HTML renderings exhaustively" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const open_choices = [_][]const u8{ "", "<div>", "<span>" };
    const close_choices = [_][]const u8{ "", "</div>", "</span>" };
    var buffer: [256]u8 = undefined;
    var mismatch_count: u32 = 0;

    for (0..729) |index| {
        const halves: ChainHalves = .{
            .closes = .{
                close_choices[@divTrunc(index, 27) % 3],
                close_choices[@divTrunc(index, 81) % 3],
                close_choices[@divTrunc(index, 243) % 3],
            },
            .opens = .{
                open_choices[index % 3],
                open_choices[@divTrunc(index, 3) % 3],
                open_choices[@divTrunc(index, 9) % 3],
            },
        };
        const template = std.mem.print(
            &buffer,
            "{{% if z %}}{s}{{% elif r %}}{s}{{% else %}}{s}{{% endif %}}x" ++
                "{{% if z %}}{s}{{% elif r %}}{s}{{% else %}}{s}{{% endif %}}",
            .{
                halves.opens[0],
                halves.opens[1],
                halves.opens[2],
                halves.closes[0],
                halves.closes[1],
                halves.closes[2],
            },
        ) catch unreachable;
        const expected = try chain_oracle_broken(&document, &halves);

        try document.parse(template, &django.vocabulary);

        if ((problem_count(&document) > 0) != expected) mismatch_count += 1;
    }

    try std.testing.expectEqual(0, mismatch_count);
}

const literal_equality_cases = [_]Case{
    .{
        .accepted = true,
        .source = "<span {% if s == 'a' %}class=\"one\"{% endif %} " ++
            "{% if s == 'b' %}class=\"two\"{% endif %}>x</span>",
    },
    .{
        .accepted = true,
        .source = "<span {% if s == 'a' %}class=\"1\"{% endif %} " ++
            "{% if s == 'b' %}class=\"2\"{% endif %} " ++
            "{% if s == 'c' %}class=\"3\"{% endif %} " ++
            "{% if s == 'd' %}class=\"4\"{% endif %}>x</span>",
    },
    .{
        .accepted = true,
        .source = "<span {% if s != 'a' %}{% else %}class=\"1\"{% endif %} " ++
            "{% if s != 'b' %}{% else %}class=\"2\"{% endif %} " ++
            "{% if s != 'c' %}{% else %}class=\"3\"{% endif %}>x</span>",
    },
    .{
        .accepted = true,
        .source = "{% if s == 'a' %}<b>{% endif %}x{% if s == \"a\" %}</b>{% endif %}",
    },
    .{
        .accepted = true,
        .source = "{% if s == 'a\\'b' %}<b>{% endif %}x{% if s == \"a'b\" %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if s == 'a\\'b' %}<b>{% endif %}x{% if s == \"a\\\"b\" %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if 'a' == s %}<b>{% endif %}x{% if s == 'b' %}</b>{% endif %}",
    },
    .{
        .accepted = true,
        .source = "{% if 'a' == s %}<b>{% endif %}x{% if s == 'a' %}</b>{% endif %}",
    },
    .{
        .accepted = true,
        .source = "{% if s == 'a' %}<b>{% else %}<i>{% endif %}x" ++
            "{% if s != 'a' %}</i>{% else %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if s != 'a' %}<b>{% endif %}x{% if s == 'a' %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if n == 1 %}<b>{% endif %}x{% if n == 2 %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if n == -1 %}<b>{% endif %}x{% if n == 1 %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if n == 1.5 %}<b>{% endif %}x{% if n == 2.5 %}</b>{% endif %}",
    },
    .{
        .accepted = true,
        .source = "{% if n == 1 %}<b>{% endif %}x{% if n == True %}</b>{% endif %}",
    },
    .{
        .accepted = true,
        .source = "{% if n == 0 %}<b>{% endif %}x{% if n == False %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if n == True %}<b>{% endif %}x{% if n == False %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if n == None %}<b>{% endif %}x{% if n == 'a' %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if n is None %}<b>{% endif %}x{% if n is True %}</b>{% endif %}",
    },
    .{
        .accepted = true,
        .source = "{% if n is None %}<b>{% else %}<i>{% endif %}x" ++
            "{% if n is not None %}</i>{% else %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if s == a %}<b>{% endif %}x{% if s == b %}</b>{% endif %}",
    },
    .{
        .accepted = false,
        .source = "{% if s == 'a' or s == 'b' %}<div>{% endif %}x" ++
            "{% if s == 'c' %}</div>{% endif %}",
    },
};

test "Django literal equality tests exclude distinct values" {
    try expect_diagnostic_kinds(
        "{% if s == 'a' %}<b>{% endif %}x{% if s == 'b' %}</b>{% endif %}",
        &.{ .unexpected_close_tag, .unclosed_element },
    );
    try expect_diagnostic_kinds(
        "<span {% if s == 'a' %}class=\"1\"{% endif %} " ++
            "{% if s == 'b' %}class=\"2\"{% endif %} " ++
            "{% if s == 'c' %}class=\"3\"{% endif %} " ++
            "{% if s == 'd' %}class=\"4\"{% endif %} " ++
            "{% if s == 'a' %}class=\"5\"{% endif %}>x</span>",
        &.{.duplicate_attribute},
    );

    try expect_verdicts(&literal_equality_cases);
}

test "Django literal equality chains match concrete HTML renderings exhaustively" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const open_choices = [_][]const u8{ "", "<span>", "<div>", "<section>" };
    const close_choices = [_][]const u8{ "", "</span>", "</div>", "</section>" };
    var buffer: [256]u8 = undefined;
    var mismatch_count: u32 = 0;

    for (0..256) |index| {
        const halves: PairHalves = .{
            .closes = .{
                close_choices[(index >> 4) & 3],
                close_choices[(index >> 6) & 3],
            },
            .opens = .{
                open_choices[index & 3],
                open_choices[(index >> 2) & 3],
            },
        };
        const template = std.mem.print(
            &buffer,
            "{{% if s == 'a' %}}{s}{{% endif %}}{{% if s == 'b' %}}{s}{{% endif %}}x" ++
                "{{% if s == 'a' %}}{s}{{% endif %}}{{% if s == 'b' %}}{s}{{% endif %}}",
            .{ halves.opens[0], halves.opens[1], halves.closes[0], halves.closes[1] },
        ) catch unreachable;
        const expected = try equality_oracle_broken(&document, &halves);

        try document.parse(template, &django.vocabulary);

        if ((problem_count(&document) > 0) != expected) mismatch_count += 1;
    }

    try std.testing.expectEqual(0, mismatch_count);
}

test "Django nested if blocks relate to conjunctions and negations" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const false_positive_source = "{% if a %}{% if b %}<b>{% endif %}{% endif %}x" ++
        "{% if a and b %}</b>{% else %}</b>{% endif %}";
    const second_close = std.mem.findLast(u8, false_positive_source, "</b>") orelse unreachable;

    try document.parse(false_positive_source, &django.vocabulary);
    try std.testing.expectEqual(1, document.diagnostics().len);
    try std.testing.expectEqual(.unexpected_close_tag, document.diagnostics()[0].kind);
    try std.testing.expectEqual(
        @as(u32, @intCast(second_close)),
        document.diagnostics()[0].span.offset,
    );

    try expect_diagnostic_kinds(
        "{% if a and b %}<b>{% endif %}x" ++
            "{% if a %}{% if b %}</b>{% else %}</b>{% endif %}{% endif %}",
        &.{.unexpected_close_tag},
    );

    const cases = [_]Case{
        .{
            .accepted = true,
            .source = "<fieldset>{% if fieldset.name %}{% if fieldset.is_collapsible %}" ++
                "<details><summary>{% endif %}<h2>{{ fieldset.name }}</h2>" ++
                "{% if fieldset.is_collapsible %}</summary>{% endif %}{% endif %}" ++
                "<p>body</p>{% if fieldset.name and fieldset.is_collapsible %}</details>" ++
                "{% endif %}</fieldset>",
        },
        .{
            .accepted = true,
            .source = "{% if a %}{% if b %}{% if c %}<b>{% endif %}{% endif %}{% endif %}x" ++
                "{% if a and b and c %}</b>{% endif %}",
        },
        .{
            .accepted = false,
            .source = "{% if a and b and c %}<b>{% endif %}x" ++
                "{% if a %}{% if b %}{% if c %}</b>{% else %}</b>{% endif %}" ++
                "{% endif %}{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}{% if b %}<b>{% endif %}{% endif %}x" ++
                "{% if b and a %}</b>{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}{% if not b %}<b>{% endif %}{% endif %}x" ++
                "{% if a and not b %}</b>{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}{% else %}{% if b %}<b>{% endif %}{% endif %}x" ++
                "{% if not a and b %}</b>{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}{% if b %}<b>{% endif %}{% endif %}x" ++
                "{% if not a or not b %}{% else %}</b>{% endif %}",
        },
        .{
            .accepted = true,
            .source = "{% if a %}{% elif b %}<b>{% endif %}x{% if not a and b %}</b>{% endif %}",
        },
    };

    try expect_verdicts(&cases);
}

test "Django nested if and conjunction templates match concrete HTML renderings exhaustively" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const open_choices = [_][]const u8{ "", "<span>", "<div>", "<section>" };
    const close_choices = [_][]const u8{ "", "</span>", "</div>", "</section>" };
    var buffer: [256]u8 = undefined;
    var mismatch_count: u32 = 0;

    for (0..512) |index| {
        const nested_first = (index & 256) == 0;
        const halves: PairHalves = .{
            .closes = .{
                close_choices[(index >> 4) & 3],
                close_choices[(index >> 6) & 3],
            },
            .opens = .{
                open_choices[index & 3],
                open_choices[(index >> 2) & 3],
            },
        };
        const template = if (nested_first)
            std.mem.print(
                &buffer,
                "{{% if a %}}{{% if b %}}{s}{{% else %}}{s}{{% endif %}}{{% endif %}}x" ++
                    "{{% if a and b %}}{s}{{% else %}}{s}{{% endif %}}",
                .{ halves.opens[0], halves.opens[1], halves.closes[0], halves.closes[1] },
            ) catch unreachable
        else
            std.mem.print(
                &buffer,
                "{{% if a and b %}}{s}{{% else %}}{s}{{% endif %}}x" ++
                    "{{% if a %}}{{% if b %}}{s}{{% else %}}{s}{{% endif %}}{{% endif %}}",
                .{ halves.opens[0], halves.opens[1], halves.closes[0], halves.closes[1] },
            ) catch unreachable;
        const expected = try nested_oracle_broken(&document, &halves, nested_first);

        try document.parse(template, &django.vocabulary);

        if ((problem_count(&document) > 0) != expected) mismatch_count += 1;
    }

    try std.testing.expectEqual(0, mismatch_count);
}

const loop_item_cases = [_]LoopItemCase{
    .{
        .expected = .{ .negated = false, .place = .first },
        .source = "{% for x in l %}{% if forloop.first %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .last },
        .source = "{% for x in l %}{% if forloop.last %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = true, .place = .first },
        .source = "{% for x in l %}{% if not forloop.first %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = true, .place = .last },
        .source = "{% for x in l %}{% if not forloop.last %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .first },
        .source = "{% for x in l %}{% if forloop.counter == 1 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .first },
        .source = "{% for x in l %}{% if 1 == forloop.counter %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = true, .place = .first },
        .source = "{% for x in l %}{% if forloop.counter != 1 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .first },
        .source = "{% for x in l %}{% if forloop.counter0 == 0 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .first },
        .source = "{% for x in l %}{% if 0 == forloop.counter0 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = true, .place = .first },
        .source = "{% for x in l %}{% if forloop.counter0 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .first },
        .source = "{% for x in l %}{% if not forloop.counter0 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .last },
        .source = "{% for x in l %}{% if forloop.revcounter == 1 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .last },
        .source = "{% for x in l %}{% if 1 == forloop.revcounter %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .last },
        .source = "{% for x in l %}{% if forloop.revcounter0 == 0 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .last },
        .source = "{% for x in l %}{% if 0 == forloop.revcounter0 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = true, .place = .last },
        .source = "{% for x in l %}{% if forloop.revcounter0 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .last },
        .source = "{% for x in l %}{% if forloop.counter == l|length %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .last },
        .source = "{% for x in l %}{% if l|length == forloop.counter %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .last },
        .source = "{% for x in l reversed %}{% if forloop.counter == l|length %}" ++
            "{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .first },
        .source = "{% for x in l %}{% if forloop.revcounter == l|length %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .first },
        .source = "{% for x in l %}{% if forloop.counter <= 1 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .first },
        .source = "{% for x in l %}{% if forloop.counter < 2 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = true, .place = .first },
        .source = "{% for x in l %}{% if forloop.counter > 1 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = true, .place = .last },
        .source = "{% for x in l %}{% if forloop.counter < l|length %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .last },
        .source = "{% for x in l %}{% if forloop.counter >= l|length %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = false, .place = .first },
        .source = "{% for x in l %}{% if forloop.first is True %}{% endif %}{% endfor %}",
    },
    .{
        .expected = .{ .negated = true, .place = .first },
        .source = "{% for x in l %}{% if forloop.first is not True %}{% endif %}{% endfor %}",
    },
    .{
        .expected = null,
        .source = "{% for x in l %}{% if forloop.counter == 2 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = null,
        .source = "{% for x in l %}{% if forloop.counter == other|length %}{% endif %}{% endfor %}",
    },
    .{
        .expected = null,
        .source = "{% for l in l %}{% if forloop.counter == l|length %}{% endif %}{% endfor %}",
    },
    .{
        .expected = null,
        .source = "{% for a, l in l %}{% if forloop.counter == l|length %}{% endif %}{% endfor %}",
    },
    .{
        .expected = null,
        .source = "{% for x in a %}{% for y in b %}{% if forloop.counter == a|length %}" ++
            "{% endif %}{% endfor %}{% endfor %}",
    },
    .{
        .expected = null,
        .source = "{% for x in l %}{% if forloop.counter0|divisibleby:3 %}{% endif %}{% endfor %}",
    },
    .{
        .expected = null,
        .source = "{% for x in l %}{% if forloop.first and flag %}{% endif %}{% endfor %}",
    },
};

test "Django loop position tests recognize counters, revcounters, and iterable lengths" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    for (loop_item_cases) |case| {
        try document.parse(case.source, &django.vocabulary);

        const blocks = document.blocks().block_slice();
        const innermost = &blocks[blocks.len - 1];

        try std.testing.expectEqual(case.expected, innermost.item);
    }

    try expect_diagnostic_kinds(
        "{% for x in l %}{% if forloop.last %}<div>{% endif %}y" ++
            "{% if forloop.counter == 1 %}</div>{% endif %}{% endfor %}",
        &.{ .unexpected_close_tag, .unclosed_element },
    );

    const cases = [_]Case{
        .{
            .accepted = true,
            .source = "{% for x in l %}{% if forloop.first %}<ul>{% endif %}<li>y</li>" ++
                "{% if forloop.revcounter0 == 0 %}</ul>{% endif %}{% endfor %}",
        },
        .{
            .accepted = true,
            .source = "{% for x in l %}{% if 1 == forloop.counter %}<ul>{% endif %}<li>y</li>" ++
                "{% if l|length == forloop.counter %}</ul>{% endif %}{% endfor %}",
        },
        .{
            .accepted = true,
            .source = "{% for x in l reversed %}{% if forloop.first %}<ul>{% endif %}<li>y</li>" ++
                "{% if forloop.counter == l|length %}</ul>{% endif %}{% endfor %}",
        },
        .{
            .accepted = true,
            .source = "{% for x in l %}{% if forloop.counter != 1 %}{% else %}<ul>{% endif %}" ++
                "<li>y</li>{% if forloop.revcounter != 1 %}{% else %}</ul>{% endif %}{% endfor %}",
        },
        .{
            .accepted = true,
            .source = "{% for x in l %}{% if forloop.counter <= 1 %}<ul>{% endif %}<li>y</li>" ++
                "{% if forloop.revcounter0 < 1 %}</ul>{% endif %}{% endfor %}",
        },
        .{
            .accepted = false,
            .source = "{% for x in l %}{% if forloop.first %}<ul>{% endif %}<li>y</li>" ++
                "{% if forloop.counter == other|length %}</ul>{% endif %}{% endfor %}",
        },
        .{
            .accepted = true,
            .source = "{% for l in l %}{% if forloop.first %}<ul>{% endif %}<li>y</li>" ++
                "{% if forloop.counter == l|length %}</ul>{% endif %}{% endfor %}",
        },
    };

    try expect_verdicts(&cases);
}

test "Django loop position templates match concrete HTML renderings exhaustively" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const expressions = [_]PositionExpression{
        .{ .kind = .first, .text = "forloop.first" },
        .{ .kind = .last, .text = "forloop.last" },
        .{ .kind = .not_first, .text = "not forloop.first" },
        .{ .kind = .not_last, .text = "not forloop.last" },
        .{ .kind = .first, .text = "forloop.counter == 1" },
        .{ .kind = .first, .text = "forloop.counter0 == 0" },
        .{ .kind = .last, .text = "forloop.revcounter == 1" },
        .{ .kind = .last, .text = "forloop.revcounter0 == 0" },
        .{ .kind = .last, .text = "forloop.counter == l|length" },
    };
    const open_tags = [_][]const u8{ "<span>", "<div>", "<section>" };
    const close_tags = [_][]const u8{ "</span>", "</div>", "</section>" };
    var buffer: [256]u8 = undefined;
    var mismatch_count: u32 = 0;

    for (expressions) |opener| {
        for (expressions) |closer| {
            for (0..open_tags.len) |tag_usize| {
                const tag_index: u32 = @intCast(tag_usize);
                const template = std.mem.print(
                    &buffer,
                    "{{% for x in l %}}{{% if {s} %}}{s}{{% endif %}}y" ++
                        "{{% if {s} %}}{s}{{% endif %}}{{% endfor %}}",
                    .{ opener.text, open_tags[tag_index], closer.text, close_tags[tag_index] },
                ) catch unreachable;
                const expected = try loop_oracle_broken(&document, .{
                    .closer = closer.kind,
                    .opener = opener.kind,
                    .tag_index = tag_index,
                });

                try document.parse(template, &django.vocabulary);

                if ((problem_count(&document) > 0) != expected) mismatch_count += 1;
            }
        }
    }

    try std.testing.expectEqual(0, mismatch_count);
}

test "legacy and malformed doctypes report invalid_doctype instead of invalid_comment" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const invalid_doctypes = [_][]const u8{
        "<!DOCTYPE html PUBLIC \"-//W3C//DTD XHTML 1.0 Transitional//EN\" " ++
            "\"http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd\"><html></html>",
        "<!DOCTYPE html PUBLIC \"-//W3C//DTD HTML 4.01//EN\"><html></html>",
        "<!DOCTYPEhtml><html></html>",
        "<!DOCTYPE><html></html>",
        "<!DOCTYPE foo><html></html>",
    };

    for (invalid_doctypes) |source| {
        try document.parse(source, &Vocabulary.empty);

        const diagnostics = document.diagnostics();

        try std.testing.expectEqual(1, diagnostics.len);
        try std.testing.expectEqual(Document.Diagnostic.Kind.invalid_doctype, diagnostics[0].kind);
        try std.testing.expectEqualStrings("InvalidDoctype", diagnostics[0].kind.title());
    }

    const invalid_comments = [_][]const u8{
        "<!-->",
        "<?php echo 1; ?>",
        "<![CDATA[x]]>",
        "<!foo>",
    };

    for (invalid_comments) |source| {
        try document.parse(source, &Vocabulary.empty);

        const diagnostics = document.diagnostics();

        try std.testing.expect(diagnostics.len >= 1);
        try std.testing.expectEqual(Document.Diagnostic.Kind.invalid_comment, diagnostics[0].kind);
    }
}

test "quirks mode documents keep p open across table start tags" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    const quirks_sources = [_][]const u8{
        "<html><head><title>t</title></head><body><p><table></table></p></body></html>",
        "<!DOCTYPE html PUBLIC \"-//W3C//DTD HTML 4.01 Transitional//EN\">" ++
            "<html><head><title>t</title></head><body><p><table></table></p></body></html>",
        "<!DOCTYPE html PUBLIC \"-//W3C//DTD HTML 4.0 Transitional//EN\" " ++
            "\"http://www.w3.org/TR/html4/loose.dtd\"><p><table></table></p>",
        "<!DOCTYPE foo><p><table></table></p>",
        "<!DOCTYPE html SYSTEM \"http://www.ibm.com/data/dtd/v11/ibmxhtml1-transitional.dtd\">" ++
            "<p><table></table></p>",
    };

    for (quirks_sources) |source| {
        try document.parse(source, &Vocabulary.empty);

        try std.testing.expectEqual(0, element_problem_count(&document));
    }

    const standards_sources = [_][]const u8{
        "<!DOCTYPE html><p><table></table></p>",
        "<!DOCTYPE html PUBLIC \"-//W3C//DTD HTML 4.01 Transitional//EN\" " ++
            "\"http://www.w3.org/TR/html4/loose.dtd\"><p><table></table></p>",
        "<!DOCTYPE html PUBLIC \"-//W3C//DTD XHTML 1.0 Transitional//EN\" " ++
            "\"http://www.w3.org/TR/xhtml1/DTD/xhtml1-transitional.dtd\"><p><table></table></p>",
    };

    for (standards_sources) |source| {
        try document.parse(source, &Vocabulary.empty);

        try std.testing.expect(element_problem_count(&document) > 0);
    }

    try document.parse(
        "{% if a %}<!DOCTYPE html>{% endif %}<p><table></table></p>",
        &django.vocabulary,
    );

    try std.testing.expect(element_problem_count(&document) > 0);
}

test "Django HTML syntax split across branches matches concrete renderings" {
    const cases = [_]Branched{
        .{
            .renderings = &.{ "<!--  -->", "<!-- " },
            .source = "<!-- {% if a %} -->{% endif %}",
        },
        .{
            .renderings = &.{ "<!-- x<div></div>", "<!-- --><div></div>" },
            .source = "<!-- {% if a %}x{% else %}-->{% endif %}<div></div>",
        },
        .{
            .renderings = &.{ "<div title=\"x\"></div>", "<div title=\"></div>" },
            .source = "<div title=\"{% if a %}x\"{% endif %}></div>",
        },
        .{
            .renderings = &.{ "<div title=\"x></div>", "<div title=\"y\"></div>" },
            .source = "<div title=\"{% if a %}x{% else %}y\"{% endif %}></div>",
        },
        .{
            .renderings = &.{ "<div title=\"x\"></div>", "<div title=\"></div>" },
            .source = "<div title=\"{% for x in y %}x\"{% endfor %}></div>",
        },
        .{
            .renderings = &.{ "<div></div>", "<div</div>" },
            .source = "<div{% if a %}>{% endif %}</div>",
        },
        .{
            .renderings = &.{ "<div /></div>", "<div ></div>" },
            .source = "<div {% if a %}/{% endif %}></div>",
        },
        .{
            .renderings = &.{ "<div/>", "<div/>" },
            .source = "<div/{% if a %}{% endif %}>",
        },
        .{
            .renderings = &.{ "</div>", "<div>" },
            .source = "<{% if a %}/{% endif %}div>",
        },
        .{
            .renderings = &.{ "<br/>", "<br/>" },
            .source = "<br/{% if a %}{% endif %}>",
        },
        .{
            .renderings = &.{ "<!-- x -->", "<!-- y -->" },
            .source = "<!-- {% if a %}x{% else %}y{% endif %} -->",
        },
        .{
            .renderings = &.{ "<div title=\"x\"></div>", "<div title=\"y\"></div>" },
            .source = "<div title=\"{% if a %}x{% else %}y{% endif %}\"></div>",
        },
    };

    try expect_rendered(&cases);
}

test "nested Django conditions report what html5lib reports for their renderings" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var six_wrappers: std.ArrayList(u8) = .empty;
    defer six_wrappers.deinit(gpa);

    for (0..6) |index| {
        try six_wrappers.print(gpa, "{{% if a{d} %}}<div>{{% endif %}}", .{index});
    }

    for (0..6) |step| {
        try six_wrappers.print(gpa, "{{% if a{d} %}}</div>{{% endif %}}", .{5 - step});
    }

    try six_wrappers.appendSlice(gpa, "<p><div></div></p></section>");
    try expect_offsets(&document, six_wrappers.items, &.{ 344, 348 });

    var five_deep: std.ArrayList(u8) = .empty;
    defer five_deep.deinit(gpa);

    for (0..5) |index| try five_deep.print(gpa, "{{% if a{d} %}}<div>{{% endif %}}", .{index});
    for (0..40) |_| try five_deep.appendSlice(gpa, "<section>");
    for (0..40) |_| try five_deep.appendSlice(gpa, "</section>");
    for (0..5) |step| try five_deep.print(gpa, "{{% if a{d} %}}</div>{{% endif %}}", .{4 - step});

    try five_deep.appendSlice(gpa, "<p><div></div></p></section>");
    try expect_offsets(&document, five_deep.items, &.{ 1049, 1053 });

    const six_unclosed =
        "{% if a0 %}<b>{% endif %}x{% if a1 %}<b>{% endif %}x" ++
        "{% if a2 %}<b>{% endif %}x{% if a3 %}<b>{% endif %}x" ++
        "{% if a4 %}<b>{% endif %}x{% if a5 %}<b>{% endif %}x";

    try expect_offsets(&document, six_unclosed, &.{ 141, 115, 89, 63, 37, 11 });

    var many_elif: std.ArrayList(u8) = .empty;
    defer many_elif.deinit(gpa);

    try many_elif.appendSlice(gpa, "{% if a %}");

    for (0..32) |index| {
        try many_elif.print(gpa, "{{% elif b{d} %}}<div>", .{index});
    }

    try many_elif.appendSlice(gpa, "{% endif %}");
    try document.parse(many_elif.items, &django.vocabulary);
    try std.testing.expectEqual(32, document.diagnostics().len);
}

fn expect_offsets(document: *Document, source: []const u8, offsets: []const u32) !void {
    assert(source.len > 0);
    assert(offsets.len > 0);

    try document.parse(source, &django.vocabulary);

    const found = document.diagnostics();

    try std.testing.expectEqual(offsets.len, found.len);

    for (offsets, found) |offset, held| try std.testing.expectEqual(offset, held.span.offset);
}

test "conditions past the decision budget return DepthExceeded and keep the plain checks" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..16) |index| try source.print(gpa, "{{% if a{d} %}}x{{% endif %}}", .{index});
    for (0..16) |index| try source.print(gpa, "{{% if b{d} %}}y{{% endif %}}", .{index});

    try source.appendSlice(gpa, "{% if a0 and b0");

    for (1..16) |index| try source.print(gpa, " or a{d} and b{d}", .{ index, index });

    try source.appendSlice(gpa, " %}z{% endif %}<div a=\"1\"b=\"2\">x</div><!-- x --!></p>");

    try std.testing.expectError(
        error.DepthExceeded,
        document.parse(source.items, &django.vocabulary),
    );

    const kinds = [_]Document.Diagnostic.Kind{
        .unexpected_close_tag,
        .missing_whitespace_between_attributes,
        .invalid_comment,
    };

    try std.testing.expectEqual(kinds.len, document.diagnostics().len);

    for (kinds, document.diagnostics()) |kind, held| {
        try std.testing.expectEqual(kind, held.kind);
    }
}

test "blocks past the block depth report no opener that Django pairs" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..block_depth_max + 1) |_| try source.appendSlice(gpa, "{% if a %}<b>");
    for (0..block_depth_max + 1) |_| try source.appendSlice(gpa, "</b>{% endif %}");

    try std.testing.expectError(
        error.BlockDepthExceeded,
        document.parse(source.items, &django.vocabulary),
    );
    try std.testing.expectEqual(0, document.diagnostics().len);
}

test "HTML nesting past element_depth_max returns DepthExceeded with no fake diagnostics" {
    const gpa = std.testing.allocator;

    var document: Document = try .init(gpa, .{
        .diagnostic_count_max = 1 << 8,
        .node_count_max = 1 << 14,
        .tag_count_max = 1 << 10,
        .token_count_max = 1 << 15,
    });

    defer document.deinit(gpa);

    var balanced_256: std.ArrayList(u8) = .empty;
    defer balanced_256.deinit(gpa);

    for (0..256) |_| try balanced_256.appendSlice(gpa, "<div>");
    for (0..256) |_| try balanced_256.appendSlice(gpa, "</div>");

    try document.parse(balanced_256.items, &Vocabulary.empty);
    try std.testing.expectEqual(0, document.diagnostics().len);

    try document.parse(balanced_256.items, &django.vocabulary);
    try std.testing.expectEqual(0, document.diagnostics().len);

    const deep_counts = [_]usize{ 300, 1000 };

    for (deep_counts) |count| {
        var deep: std.ArrayList(u8) = .empty;
        defer deep.deinit(gpa);

        for (0..count) |_| try deep.appendSlice(gpa, "<div>");
        for (0..count) |_| try deep.appendSlice(gpa, "</div>");

        try std.testing.expectError(
            error.DepthExceeded,
            document.parse(deep.items, &Vocabulary.empty),
        );
        try std.testing.expectEqual(0, document.diagnostics().len);

        try std.testing.expectError(
            error.DepthExceeded,
            document.parse(deep.items, &django.vocabulary),
        );
        try std.testing.expectEqual(0, document.diagnostics().len);
    }
}

test "40 nested Django for loops finish in milliseconds" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    for (0..40) |index| {
        try source.print(gpa, "{{% for x{d} in y %}}<li>", .{index});
    }

    for (0..40) |_| {
        try source.appendSlice(gpa, "{% endfor %}");
    }

    const clock: Clock = .thread(std.testing.io);

    try document.parse(source.items, &django.vocabulary);

    const elapsed_ns = clock.nanoseconds();

    try std.testing.expect(elapsed_ns < 100 * std.time.ns_per_ms);
    try std.testing.expectEqual(0, document.diagnostics().len);
}

test "inner Django loop over outer loop list repeats within each outer iteration" {
    const cases = [_]Branched{
        .{
            .renderings = &.{
                "",
                "<div></div>",
                "<div></div></div><div></div></div>",
            },
            .source = "{% for x in q %}<div>{% for y in q %}</div>{% endfor %}{% endfor %}",
        },
        .{
            .renderings = &.{
                "",
                "<map></map>",
                "<map></map></map><map></map></map>",
            },
            .source = "{% for x in q %}<map>{% for y in q %}</map>{% endfor %}{% endfor %}",
        },
        .{
            .renderings = &.{
                "",
                "<div></div>",
                "<div><div></div><div><div></div>",
            },
            .source = "{% for x in q %}{% for y in q %}<div>{% endfor %}</div>{% endfor %}",
        },
        .{
            .renderings = &.{
                "",
                "<div></div>",
                "<div></div><div></div><div></div><div></div>",
            },
            .source = "{% for x in q %}{% for y in q %}<div></div>{% endfor %}{% endfor %}",
        },
        .{
            .renderings = &.{
                "",
                "<div></div>",
                "<div><div></div></div>",
            },
            .source = "{% for x in q %}<div>{% endfor %}{% for y in q %}</div>{% endfor %}",
        },
    };

    try expect_rendered(&cases);
}

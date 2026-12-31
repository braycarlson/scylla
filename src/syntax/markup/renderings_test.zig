const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("diagnostic.zig").Diagnostic;
const Document = @import("document.zig").Document;
const Random = @import("../../testing/random.zig");
const Vocabulary = @import("vocabulary.zig").Vocabulary;
const django = @import("django.zig");

const Case = struct {
    findings: []const Finding,
    source: []const u8,
};

const Finding = struct {
    kind: Diagnostic.Kind,
    offset: u32,
};

const capacity: Document.Capacity = .{
    .diagnostic_count_max = 1 << 8,
    .node_count_max = 1 << 12,
    .tag_count_max = 1 << 10,
    .token_count_max = 1 << 13,
};

const cases_split_tags = [_]Case{
    .{
        .findings = &.{},
        .source = "{% if a %}<a href=\"x\"{% else %}{# c #}<div" ++
            "{% endif %} class=\"y\">t{% if a %}</a>{% else %}</div>{% endif %}",
    },
    .{
        .findings = &.{},
        .source = "{% if a %}<a href=\"x\"{% else %}<!-- c --><div" ++
            "{% endif %} class=\"y\">t{% if a %}</a>{% else %}</div>{% endif %}",
    },
    .{
        .findings = &.{},
        .source = "{% if a %}<a href=\"x\"{% else %}\n  <div{% endif %} class=\"y\">t" ++
            "{% if a %}</a>{% else %}</div>{% endif %}",
    },
    .{
        .findings = &.{},
        .source = "{% if a %}<a{% endif %}{% if not a %}<div{% endif %} class=\"y\">t" ++
            "{% if a %}</a>{% else %}</div>{% endif %}",
    },
    .{
        .findings = &.{},
        .source = "{% if a %}<a href=\"x\"{% elif b %}<b{% else %}<div" ++
            "{% endif %} class=\"y\">t{% if a %}</a>{% elif b %}</b>" ++
            "{% else %}</div>{% endif %}",
    },
    .{
        .findings = &.{},
        .source = "{% if a %}<a>{% else %}<div>{% endif %}t{% if a %}</a{% else %}</div" ++
            "{% endif %}>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 65 },
            .{ .kind = .unexpected_close_tag, .offset = 50 },
            .{ .kind = .unclosed_element, .offset = 23 },
            .{ .kind = .unclosed_element, .offset = 10 },
        },
        .source = "{% if a %}<a>{% else %}<div>{% endif %}t{% if a %}</div{% else %}</a" ++
            "{% endif %}>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 15 },
            .{ .kind = .unclosed_element, .offset = 0 },
        },
        .source = "<div>{% if a %}</a{% else %}</div{% endif %}>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 69 },
            .{ .kind = .unexpected_close_tag, .offset = 85 },
            .{ .kind = .unclosed_element, .offset = 10 },
            .{ .kind = .unclosed_element, .offset = 32 },
        },
        .source = "{% if a %}<a href=\"x\"{% else %} <div{% endif %} class=\"y\">t" ++
            "{% if a %}</div>{% else %}</a>{% endif %}",
    },
};

const cases_select = [_]Case{
    .{
        .findings = &.{
            .{ .kind = .unexpected_open_tag, .offset = 23 },
        },
        .source = "<select><option><span>a<hr></span></option></select>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_open_tag, .offset = 20 },
        },
        .source = "<select><option><b>a<hr></b></option></select>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 22 },
        },
        .source = "<select><option>a<hr>b</option></select>",
    },
    .{
        .findings = &.{},
        .source = "<select><option>a<hr><option>b</select>",
    },
    .{
        .findings = &.{},
        .source = "<select><optgroup label=\"g\"><option>a<hr></select>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_open_tag, .offset = 23 },
        },
        .source = "<select><option><span>a<option>b</span></select>",
    },
    .{
        .findings = &.{},
        .source = "<select><option>a<option>b</option></select>",
    },
};

const cases_after_body = [_]Case{
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 46 },
        },
        .source = "<!DOCTYPE html><title>t</title><p>x</p></body></body>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 53 },
        },
        .source = "<!DOCTYPE html><title>t</title><p>x</p></body></html></html>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_text, .offset = 46 },
        },
        .source = "<!DOCTYPE html><title>t</title><p>x</p></body>text",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_open_tag, .offset = 46 },
        },
        .source = "<!DOCTYPE html><title>t</title><p>x</p></body><p>y</p>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_open_tag, .offset = 46 },
        },
        .source = "<!DOCTYPE html><title>t</title><p>x</p></html><p>y</p>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 46 },
        },
        .source = "<!DOCTYPE html><title>t</title><p>x</p></body></div>",
    },
    .{
        .findings = &.{},
        .source = "<!DOCTYPE html><title>t</title><p>x</p></body>\n</html>\n<!-- c -->",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_open_tag, .offset = 56 },
        },
        .source = "<!DOCTYPE html><title>t</title><p>x</p></body>{% if a %}<p>y</p>" ++
            "{% endif %}",
    },
};

const cases_doctype = [_]Case{
    .{
        .findings = &.{},
        .source = "<!DOCTYPE html {% if a %}SYSTEM \"about:legacy-compat\"{% endif %}>",
    },
    .{
        .findings = &.{},
        .source = "<!DOCTYPE html{# c #}>",
    },
    .{
        .findings = &.{},
        .source = "<!DOCTYPE {% if x %}html{% else %}html{% endif %}>",
    },
    .{
        .findings = &.{},
        .source = "<!DOCTYPE {{ doctype|default:\"html\" }}>",
    },
    .{
        .findings = &.{
            .{ .kind = .invalid_doctype, .offset = 0 },
        },
        .source = "<!DOCTYPE {% if x %}html{% else %}foo{% endif %}>",
    },
    .{
        .findings = &.{
            .{ .kind = .invalid_doctype, .offset = 10 },
        },
        .source = "{% if a %}<!DOCTYPE html x>{% endif %}<p>x</p>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_doctype, .offset = 8 },
        },
        .source = "<p>x</p><!DOCTYPE html>",
    },
    .{
        .findings = &.{},
        .source = "{% if a %}<!DOCTYPE html>{% else %}<!DOCTYPE html>{% endif %}<p>x</p>",
    },
};

const cases_attributes = [_]Case{
    .{
        .findings = &.{
            .{ .kind = .end_tag_with_attributes, .offset = 22 },
            .{ .kind = .duplicate_attribute, .offset = 38 },
            .{ .kind = .end_tag_with_attributes, .offset = 38 },
        },
        .source = "<div>x</div {% if a %}lang{% endif %} lang>",
    },
    .{
        .findings = &.{
            .{ .kind = .end_tag_with_attributes, .offset = 18 },
            .{ .kind = .duplicate_attribute, .offset = 46 },
            .{ .kind = .end_tag_with_attributes, .offset = 32 },
        },
        .source = "<p>x</p {% if a %}lang{% else %}id{% endif %} lang>",
    },
    .{
        .findings = &.{
            .{ .kind = .end_tag_with_attributes, .offset = 18 },
            .{ .kind = .duplicate_attribute, .offset = 44 },
        },
        .source = "<p>x</p {% if a %}lang{% endif %} {% if a %}lang{% endif %}>",
    },
    .{
        .findings = &.{
            .{ .kind = .end_tag_with_attributes, .offset = 12 },
            .{ .kind = .duplicate_attribute, .offset = 17 },
        },
        .source = "<div>x</div lang lang>",
    },
    .{
        .findings = &.{
            .{ .kind = .unclosed_element, .offset = 5 },
            .{ .kind = .unexpected_character_in_unquoted_attribute_value, .offset = 11 },
        },
        .source = "<svg><g a=b\"c/></svg>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_character_in_unquoted_attribute_value, .offset = 8 },
        },
        .source = "<div a=b\"c/>x</div>",
    },
    .{
        .findings = &.{
            .{ .kind = .duplicate_attribute, .offset = 43 },
        },
        .source = "<div {% if a %}a{% else %}b{% endif %}=\"x\" a=\"y\">x</div>",
    },
    .{
        .findings = &.{},
        .source = "<div a{% if a %}=\"x\"{% endif %}>x</div>",
    },
    .{
        .findings = &.{},
        .source = "<input {{ a }}=\"{{ v }}\">",
    },
    .{
        .findings = &.{},
        .source = "<input {{ a }}=x>",
    },
    .{
        .findings = &.{},
        .source = "<div {% for a, v in attrs.items %}{{ a }}=\"{{ v }}\" " ++
            "{% endfor %}>x</div>",
    },
    .{
        .findings = &.{},
        .source = "<input a=\"1\"{{ b }}>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_equals_before_attribute_name, .offset = 7 },
            .{ .kind = .unexpected_character_in_attribute_name, .offset = 8 },
            .{ .kind = .unexpected_character_in_attribute_name, .offset = 16 },
        },
        .source = "<input =\"{{ v }}\">",
    },
};

const cases_choices = [_]Case{
    .{
        .findings = &.{
            .{ .kind = .duplicate_attribute, .offset = 55 },
        },
        .source = "<a href=\"x\" {% if a %}title=\"one\"{% endif %} " ++
            "{% if b %}title=\"two\"{% endif %}>x</a>",
    },
    .{
        .findings = &.{},
        .source = "<a href=\"x\" {% if a %}title=\"one\"{% endif %} " ++
            "{% if not a %}title=\"two\"{% endif %}>x</a>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 36 },
            .{ .kind = .unclosed_element, .offset = 10 },
        },
        .source = "{% if a %}<div>{% endif %}{% if b %}</div>{% endif %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unclosed_element, .offset = 10 },
        },
        .source = "{% if a %}<div>{% endif %}{% if a and b %}</div>{% endif %}",
    },
    .{
        .findings = &.{},
        .source = "{% if a and b %}<div>{% endif %}{% if a %}{% if b %}</div>" ++
            "{% endif %}{% endif %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 49 },
            .{ .kind = .unclosed_element, .offset = 17 },
        },
        .source = "{% if s == \"a\" %}<b>{% endif %}x{% if s == \"b\" %}</b>{% endif %}",
    },
    .{
        .findings = &.{},
        .source = "{% if s == \"a\" %}<b>{% elif s == \"b\" %}<i>{% endif %}x" ++
            "{% if s == \"a\" %}</b>{% endif %}{% if s == \"b\" %}</i>{% endif %}",
    },
    .{
        .findings = &.{},
        .source = "{% for i in l %}<div>{% if not forloop.last %}</div>{% endif %}" ++
            "{% endfor %}{% if l %}</div>{% endif %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 75 },
        },
        .source = "{% for i in l %}<div>{% if not forloop.last %}</div>{% endif %}" ++
            "{% endfor %}</div>",
    },
    .{
        .findings = &.{},
        .source = "{% for i in l %}{% if forloop.first %}<ul>{% endif %}<li>x</li>" ++
            "{% if forloop.last %}</ul>{% endif %}{% endfor %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 75 },
        },
        .source = "{% for i in l %}{% if forloop.first %}<ul>{% endif %}<li>x</li>" ++
            "{% endfor %}</ul>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 37 },
        },
        .source = "{% for i in l %}<div>{% for j in l %}</div>{% endfor %}{% endfor %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 37 },
            .{ .kind = .unclosed_element, .offset = 16 },
        },
        .source = "{% for i in l %}<div>{% for j in m %}</div>{% endfor %}{% endfor %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 51 },
            .{ .kind = .unclosed_element, .offset = 16 },
        },
        .source = "{% for x in q %}<div>{% with q=r %}{% for y in q %}</div>" ++
            "{% endfor %}{% endwith %}{% endfor %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 48 },
        },
        .source = "{% if a %}{% with a=b %}{% if a %}<p>{% endif %}</p>{% endwith %}" ++
            "{% endif %}",
    },
    .{
        .findings = &.{},
        .source = "{% if a %}{% with a=a %}{% if a %}<div>{% endif %}</div>" ++
            "{% endwith %}{% endif %}",
    },
    .{
        .findings = &.{},
        .source = "{% for i in l %}{% if forloop.counter0|divisibleby:3 %}<div>" ++
            "{% endif %}y{% if forloop.counter|divisibleby:3 or forloop.last %}" ++
            "</div>{% endif %}{% endfor %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unclosed_element, .offset = 20 },
            .{ .kind = .unexpected_close_tag, .offset = 135 },
            .{ .kind = .unexpected_close_tag, .offset = 152 },
        },
        .source = "<li>{% for i in l %}<em>{% with l=m %}{% for j in l %}<section>" ++
            "{% endfor %}<li></li>{% for j in l %}</section>{% endfor %}" ++
            "{% endwith %}</em>{% endfor %}</li>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 59 },
            .{ .kind = .unexpected_close_tag, .offset = 73 },
            .{ .kind = .unclosed_element, .offset = 32 },
            .{ .kind = .unclosed_element, .offset = 10 },
        },
        .source = "{% if a %}<a href=\"x\">{% else %}<div>{% endif %}x{% if b %}</a>" ++
            "{% else %}</div>{% endif %}",
    },
};

const cases_foreign = [_]Case{
    .{
        .findings = &.{},
        .source = "<svg>{% if a %}<title>x</title>{% endif %}<path d=\"M0\"/></svg>",
    },
    .{
        .findings = &.{},
        .source = "{% if a %}<script></script>{% endif %}<math><mi/></math>",
    },
    .{
        .findings = &.{},
        .source = "{% for i in l %}<style>p{}</style>{% endfor %}<svg><g/></svg>",
    },
    .{
        .findings = &.{
            .{ .kind = .self_closing_non_void, .offset = 26 },
        },
        .source = "{% if a %}<svg>{% endif %}<path/>{% if a %}</svg>{% else %}</path>" ++
            "{% endif %}",
    },
    .{
        .findings = &.{
            .{ .kind = .self_closing_non_void, .offset = 0 },
        },
        .source = "<div {% if a %}/{% endif %}></div>",
    },
    .{
        .findings = &.{},
        .source = "<svg><![CDATA[{% if a %}x{% endif %}]]></svg>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_open_tag, .offset = 35 },
            .{ .kind = .unexpected_close_tag, .offset = 62 },
            .{ .kind = .unclosed_element, .offset = 35 },
        },
        .source = "<svg>{% if a %}<![CDATA[{% endif %}<b>{% if a %}]]>{% endif %}</svg>",
    },
    .{
        .findings = &.{
            .{ .kind = .invalid_template_variable, .offset = 14 },
        },
        .source = "<svg><![CDATA[{{ x y }}]]></svg>",
    },
};

const cases_lexed = [_]Case{
    .{
        .findings = &.{
            .{ .kind = .unterminated_html_comment, .offset = 16 },
        },
        .source = "<title>t</title><!-- {% if a %} -->{% endif %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unterminated_attribute_value, .offset = 29 },
        },
        .source = "<style>p{}</style><div title=\"{% if a %}x\"{% endif %}></div>",
    },
    .{
        .findings = &.{
            .{ .kind = .unclosed_element, .offset = 22 },
            .{ .kind = .unexpected_solidus_in_tag, .offset = 49 },
        },
        .source = "<textarea>q</textarea><div{% if a %}>{% endif %}</div>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 23 },
            .{ .kind = .unclosed_element, .offset = 23 },
        },
        .source = "<script>var x;</script><{% if a %}/{% endif %}div>",
    },
    .{
        .findings = &.{
            .{ .kind = .unterminated_html_comment, .offset = 0 },
        },
        .source = "<!-- {% if a %} -->{% endif %}<script>var x;</script>",
    },
    .{
        .findings = &.{
            .{ .kind = .unterminated_attribute_value, .offset = 48 },
        },
        .source = "<title>{% if a %}x{% endif %}</title><div title=\"{% if b %}x\"" ++
            "{% endif %}></div>",
    },
    .{
        .findings = &.{
            .{ .kind = .unclosed_element, .offset = 184 },
        },
        .source = "<input {% if a %}xa=\"1\"{% endif %} {% if b %}xb=\"1\"{% endif %} " ++
            "{% if c %}xc=\"1\"{% endif %} {% if d %}xd=\"1\"{% endif %} " ++
            "{% if e %}xe=\"1\"{% endif %} {% if f %}xf=\"1\"" ++
            "{% endif %}><section><b>t</section>",
    },
};

const cases_quirks = [_]Case{
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 81 },
        },
        .source = "{% extends \"base.html\" %}" ++
            "{% block content %}<p><table><tr><td>x</td></tr></table></p>" ++
            "{% endblock %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 61 },
        },
        .source = "<div class=\"card\"><p>Totals<table><tr><td>x</td></tr></table></p>" ++
            "</div>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 18 },
        },
        .source = "<p><table></table></p>",
    },
    .{
        .findings = &.{},
        .source = "<html><head></head><body><p><table></table></p></body></html>",
    },
    .{
        .findings = &.{
            .{ .kind = .unexpected_close_tag, .offset = 33 },
        },
        .source = "<!DOCTYPE html><p><table></table></p>",
    },
};

const cases_fragments = [_]Case{
    .{
        .findings = &.{},
        .source = "{% extends \"card.html\" %}" ++
            "{% block xdata %}total() { for (let i = 0; i < n; i++) {} }" ++
            "{% endblock %}",
    },
    .{
        .findings = &.{},
        .source = "{% extends \"base_script.html\" %}" ++
            "{% block js %}if (a < b) { run(); }{% endblock %}",
    },
    .{
        .findings = &.{},
        .source = "{% extends \"b\" %}{% block js %}for(i=0;i<n;i++){}{% endblock %}",
    },
    .{
        .findings = &.{},
        .source = "{% extends \"b\" %}{% block js %}if (a<{{ n }}) { run(); }" ++
            "{% endblock %}",
    },
    .{
        .findings = &.{},
        .source = "{% extends \"b\" %}{% block js %}if (a " ++
            "< {{ n }} && b > 1) { run(); }{% endblock %}",
    },
    .{
        .findings = &.{},
        .source = "{% extends \"b\" %}{% block js %}{% if x %}a <= b" ++
            "{% endif %}; x = \"<b>\"{% endblock %}",
    },
    .{
        .findings = &.{},
        .source = "{% extends \"b\" %}{% block js %}x = a&b; y = 1{% endblock %}",
    },
    .{
        .findings = &.{
            .{ .kind = .invalid_tag_name, .offset = 38 },
        },
        .source = "{% extends \"b\" %}{% block body %}<p>a < b</p>{% endblock %}",
    },
    .{
        .findings = &.{
            .{ .kind = .unclosed_element, .offset = 36 },
        },
        .source = "{% extends \"b\" %}{% block body %}Hi <b>x{% endblock %}",
    },
    .{
        .findings = &.{
            .{ .kind = .invalid_tag_name, .offset = 57 },
        },
        .source = "{% extends \"b\" %}{% block body %}<div>{% block inner %}a < b" ++
            "{% endblock %}</div>{% endblock %}",
    },
    .{
        .findings = &.{},
        .source = "{% extends \"b\" %}{% block body %}a < b{% endblock %}" ++
            "{% block c %}<p>{% endblock %}<i>",
    },
    .{
        .findings = &.{},
        .source = "{% partialdef js %}if (a < b) {}{% endpartialdef %}<script>" ++
            "{% partial js %}</script>",
    },
    .{
        .findings = &.{},
        .source = "<script>{% partialdef js inline %}if (a < b) {}" ++
            "{% endpartialdef %}</script>",
    },
    .{
        .findings = &.{
            .{ .kind = .invalid_tag_name, .offset = 35 },
        },
        .source = "<p>{% partialdef js inline %}if (a < b) {}{% endpartialdef %}</p>",
    },
    .{
        .findings = &.{
            .{ .kind = .invalid_character_reference, .offset = 32 },
        },
        .source = "{% extends \"b\" %}{% block t %}A &foo; B{% endblock %}",
    },
};

fn expect_findings(cases: []const Case) !void {
    assert(cases.len > 0);

    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var differing: u32 = 0;

    for (cases) |*case| {
        try document.parse(case.source, &django.vocabulary);

        if (is_expected(&document, case.findings)) continue;

        differing += 1;

        std.debug.print("{s}\n", .{case.source});

        for (document.diagnostics()) |*held| {
            std.debug.print("    {t} at {d}\n", .{ held.kind, held.span.offset });
        }
    }

    try std.testing.expectEqual(0, differing);
}

fn is_expected(document: *const Document, findings: []const Finding) bool {
    const held = document.diagnostics();

    if (held.len != findings.len) return false;

    for (held, findings) |*diagnostic, finding| {
        if (diagnostic.kind != finding.kind) return false;
        if (diagnostic.span.offset != finding.offset) return false;
    }

    return true;
}

test "a tag split over branches opens and closes as each rendering reads it" {
    try expect_findings(&cases_split_tags);
}

test "hr and option in a select close the open option as the HTML standard does" {
    try expect_findings(&cases_select);
}

test "markup after the body end tag is reported where each rendering places it" {
    try expect_findings(&cases_after_body);
}

test "a doctype built from branches is judged by its renderings" {
    try expect_findings(&cases_doctype);
}

test "attributes from branches, loops, and variables are compared per rendering" {
    try expect_findings(&cases_attributes);
}

test "branch and loop choices combine when the conditions of the template allow it" {
    try expect_findings(&cases_choices);
}

test "foreign content keeps its rules after a branch and inside a CDATA section" {
    try expect_findings(&cases_foreign);
}

test "comments, values, and raw text that span a branch are tokenized per rendering" {
    try expect_findings(&cases_lexed);
}

test "only a page that shows its root without a doctype is read in quirks mode" {
    try expect_findings(&cases_quirks);
}

test "a block that another template places is checked once it reads as markup" {
    try expect_findings(&cases_fragments);
}

const chunks = [_][]const u8{
    "<!-- ",
    "-->",
    "<![CDATA[",
    "]]>",
    "</",
    "</a>",
    "</b>",
    "</body>",
    "</div>",
    "</i>",
    "</li>",
    "</option>",
    "</p>",
    "</script>",
    "</select>",
    "</svg>",
    "</table>",
    "</td>",
    "</tr>",
    "</ul>",
    "<a href=\"x\">",
    "<a>",
    "<b>",
    "<br>",
    "<div",
    "<div>",
    "<g/>",
    "<hr>",
    "<i>",
    "<li>",
    "<option>",
    "<p>",
    "<script>",
    "<select>",
    "<svg>",
    "<table>",
    "<td>",
    "<title>",
    "<tr>",
    "<ul>",
    " class=\"y\"",
    " id=x",
    "\"",
    "&foo;",
    "/",
    ">",
    "x",
};
const choice_count: u32 = 3;
const leading = "<!DOCTYPE html><title>t</title>";
const loop_length_max: u32 = 3;
const piece_count: u32 = 9;
const rendering_count: u32 = (1 << choice_count) * (loop_length_max + 1);

const Test = enum {
    always,
    choice,
    choice_not,
    first,
    first_not,
    last,
    last_not,

    fn opening(held: Test) []const u8 {
        return switch (held) {
            .always => "",
            .choice => "{% if a? %}",
            .choice_not => "{% if not a? %}",
            .first => "{% if forloop.first %}",
            .first_not => "{% if not forloop.first %}",
            .last => "{% if forloop.last %}",
            .last_not => "{% if not forloop.last %}",
        };
    }
};

const Rendered = struct {
    offsets: std.ArrayList(u32),
    text: std.ArrayList(u8),
};

const Setting = struct {
    choices: u32,
    length: u32,
};

const Sketch = struct {
    loop_start: u32,
    loop_stop: u32,
    pieces: [piece_count]Piece,
    source: std.ArrayList(u8),

    const Piece = struct {
        choice: u32,
        chunk: []const u8,
        offset: u32,
        tested: Test,
    };

    fn draw(sketch: *Sketch, gpa: std.mem.Allocator, random: *Random) !void {
        const source = &sketch.source;

        assert(chunks.len > piece_count);

        sketch.loop_start = random.below(piece_count);
        sketch.loop_stop = sketch.loop_start + random.below(piece_count - sketch.loop_start + 1);
        source.clearRetainingCapacity();

        try source.appendSlice(gpa, leading);

        for (&sketch.pieces, 0..) |*piece, index| {
            const looped = sketch.is_looped(@intCast(index));

            if (index == sketch.loop_start) {
                if (looped) try source.appendSlice(gpa, "{% for i in l %}");
            }

            piece.choice = random.below(choice_count);
            piece.chunk = chunks[random.below(chunks.len)];
            piece.tested = if (looped)
                @fromBackingInt(@as(u3, @intCast(random.below(7))))
            else
                @fromBackingInt(@as(u3, @intCast(random.below(3))));

            const opening = piece.tested.opening();
            const start = source.items.len;

            try source.appendSlice(gpa, opening);

            if (std.mem.findScalar(u8, opening, '?')) |mark| {
                source.items[start + mark] = '0' + @as(u8, @intCast(piece.choice));
            }

            piece.offset = @intCast(source.items.len);

            try source.appendSlice(gpa, piece.chunk);

            if (opening.len > 0) try source.appendSlice(gpa, "{% endif %}");

            if (index + 1 == sketch.loop_stop) {
                if (looped) try source.appendSlice(gpa, "{% endfor %}");
            }
        }
    }

    fn is_looped(sketch: *const Sketch, index: u32) bool {
        assert(index < piece_count);

        if (index < sketch.loop_start) return false;
        return index < sketch.loop_stop;
    }

    fn render(
        sketch: *const Sketch,
        gpa: std.mem.Allocator,
        setting: Setting,
        rendered: *Rendered,
    ) !void {
        assert(setting.length <= loop_length_max);

        rendered.offsets.clearRetainingCapacity();
        rendered.text.clearRetainingCapacity();

        try rendered.text.appendSlice(gpa, leading);

        for (0..leading.len) |offset| try rendered.offsets.append(gpa, @intCast(offset));

        const count = sketch.loop_stop - sketch.loop_start;
        const total = piece_count - count + count * setting.length;

        for (0..total) |step| {
            const ahead: u32 = @intCast(step);
            const looped = count * setting.length;
            var index = ahead;
            var pass: u32 = 0;

            if (ahead >= sketch.loop_start + looped) {
                index = ahead - looped + count;
            } else if (ahead >= sketch.loop_start) {
                index = sketch.loop_start + (ahead - sketch.loop_start) % count;
                pass = @divFloor(ahead - sketch.loop_start, count);
            } else {}

            const piece = &sketch.pieces[index];
            const chosen = setting.choices >> @intCast(piece.choice) & 1 == 1;

            const held = switch (piece.tested) {
                .always => true,
                .choice => chosen,
                .choice_not => !chosen,
                .first => pass == 0,
                .first_not => pass != 0,
                .last => pass + 1 == setting.length,
                .last_not => pass + 1 != setting.length,
            };

            if (!held) continue;

            try rendered.text.appendSlice(gpa, piece.chunk);

            for (0..piece.chunk.len) |offset| {
                try rendered.offsets.append(gpa, piece.offset + @as(u32, @intCast(offset)));
            }
        }

        try rendered.offsets.append(gpa, @intCast(sketch.source.items.len));

        assert(rendered.offsets.items.len == rendered.text.items.len + 1);
    }
};

const Findings = struct {
    held: [finding_count_max]Finding,
    count: u32,

    const finding_count_max: u32 = 1 << 9;

    fn add(findings: *Findings, finding: Finding) void {
        if (findings.has(finding)) return;

        assert(findings.count < finding_count_max);

        findings.held[findings.count] = finding;
        findings.count += 1;
    }

    fn has(findings: *const Findings, finding: Finding) bool {
        assert(findings.count <= finding_count_max);

        for (findings.held[0..findings.count]) |held| {
            if (held.kind != finding.kind) continue;
            if (held.offset == finding.offset) return true;
        }

        return false;
    }

    fn is_within(options: struct { findings: *const Findings, other: *const Findings }) bool {
        assert(options.findings.count <= finding_count_max);

        for (options.findings.held[0..options.findings.count]) |finding| {
            if (!options.other.has(finding)) return false;
        }

        return true;
    }
};

fn is_placed(kind: Diagnostic.Kind) bool {
    return kind != .unexpected_table_text and kind != .unexpected_text;
}

test "a template reports the findings of its renderings and no others" {
    const gpa = std.testing.allocator;
    var document: Document = try .init(gpa, capacity);
    defer document.deinit(gpa);

    var random: Random = .init(0x7C61_55A3_09E2_4B1D);
    var rendered: Rendered = .{ .offsets = .empty, .text = .empty };
    defer rendered.offsets.deinit(gpa);
    defer rendered.text.deinit(gpa);

    var sketch: Sketch = undefined;

    sketch.source = .empty;
    defer sketch.source.deinit(gpa);

    const plain: Vocabulary = .empty;
    var found: Findings = undefined;
    var wanted: Findings = undefined;

    for (0..192) |_| {
        try sketch.draw(gpa, &random);

        found.count = 0;
        wanted.count = 0;

        for (0..rendering_count) |index| {
            const setting: Setting = .{
                .choices = @intCast(@divFloor(index, loop_length_max + 1)),
                .length = @intCast(index % (loop_length_max + 1)),
            };

            try sketch.render(gpa, setting, &rendered);
            try document.parse(rendered.text.items, &plain);

            for (document.diagnostics()) |*held| {
                const mapped = rendered.offsets.items[held.span.offset];
                const offset = if (is_placed(held.kind)) mapped else 0;

                wanted.add(.{ .kind = held.kind, .offset = offset });
            }
        }

        try document.parse(sketch.source.items, &django.vocabulary);

        for (document.diagnostics()) |*held| {
            const offset = if (is_placed(held.kind)) held.span.offset else 0;

            found.add(.{ .kind = held.kind, .offset = offset });
        }

        errdefer std.debug.print("{s}\n", .{sketch.source.items});

        try std.testing.expect(Findings.is_within(.{ .findings = &found, .other = &wanted }));
        try std.testing.expect(Findings.is_within(.{ .findings = &wanted, .other = &found }));
    }
}

const builtin = @import("builtin");
const std = @import("std");
const assert = std.debug.assert;
const json = @import("json");
const report_testing = @import("testing/report.zig");
const Applicability = @import("fixes.zig").Applicability;
const FileID = @import("../stdx.zig").file_id.FileID;
const Format = @import("report.zig").Format;
const LineIndex = @import("../text.zig").line_index.LineIndex;
const Registry = @import("rule.zig").Registry;
const Report = @import("report.zig").Report;
const Rule = @import("rule.zig").Rule;
const Severity = @import("diagnostics.zig").Severity;
const Span = @import("../stdx.zig").bounded.Span;
const StaticAllocator = @import("../stdx.zig").StaticAllocator;
const Terminal = @import("../cli.zig").Terminal;
const rule_of = report_testing.rule_of;

const Seed = struct {
    code: []const u8,
    column: u32,
    file: u32,
    length: u32,
    line: u32,
    message: []const u8,
    rule: []const u8,
    severity: Severity,
};

const RelatedLookup = struct {
    at: u32,
    row_index: u32,
};

const RelatedSeed = struct {
    line: u32,
    message: []const u8,
    row: u32,
};

const SourceSpan = struct {
    column: u32,
    length: u32,
    line: u32,
};

const Chunk = struct {
    row_count: u32,
    row_first: u32,
    whole: *const Fixture,

    pub fn count(chunk: *const Chunk) u32 {
        assert(chunk.row_first + chunk.row_count <= chunk.whole.count());

        return chunk.row_count;
    }

    pub fn edit(chunk: *const Chunk, slot: Report.ItemSlot) Report.Row.Edit {
        assert(slot.index < chunk.row_count);
        assert(slot.at < std.math.maxInt(u32));

        return chunk.whole.edit(.{ .at = slot.at, .index = chunk.row_first + slot.index });
    }

    pub fn edit_count(chunk: *const Chunk, index: u32) u32 {
        assert(index < chunk.row_count);

        return chunk.whole.edit_count(chunk.row_first + index);
    }

    pub fn related(chunk: *const Chunk, slot: Report.ItemSlot) Report.Row.Related {
        assert(slot.index < chunk.row_count);
        assert(slot.at < std.math.maxInt(u32));

        return chunk.whole.related(.{ .at = slot.at, .index = chunk.row_first + slot.index });
    }

    pub fn related_count(chunk: *const Chunk, index: u32) u32 {
        assert(index < chunk.row_count);

        return chunk.whole.related_count(chunk.row_first + index);
    }

    pub fn row(chunk: *const Chunk, index: u32) Report.Row {
        assert(index < chunk.row_count);

        return chunk.whole.row(chunk.row_first + index);
    }

    pub fn text(chunk: *const Chunk, file: FileID) Report.Text {
        assert(@backingInt(file) != std.math.maxInt(u32));

        return chunk.whole.text(file);
    }
};

const Fixture = struct {
    child: LineIndex,
    context: LineIndex,
    views: LineIndex,
    views_bytes: [views_bytes_max]u8,
    views_length: u32,

    fn init(fixture: *Fixture, gpa: std.mem.Allocator) !void {
        fixture.views_length = 0;

        for (1..view_line_count + 1) |line| {
            const piece: []const u8 = switch (line) {
                21, 25, 30 => render_line,
                else => "\n",
            };

            assert(fixture.views_length + piece.len <= views_bytes_max);

            @memcpy(fixture.views_bytes[fixture.views_length..][0..piece.len], piece);
            fixture.views_length += @intCast(piece.len);
        }

        assert(fixture.views_length <= views_bytes_max);

        fixture.child = try LineIndex.init(gpa, line_count_max);
        errdefer fixture.child.deinit(gpa);

        fixture.context = try LineIndex.init(gpa, line_count_max);
        errdefer fixture.context.deinit(gpa);

        fixture.views = try LineIndex.init(gpa, line_count_max);
        errdefer fixture.views.deinit(gpa);

        try fixture.child.build(child);
        try fixture.context.build(context);
        try fixture.views.build(fixture.views_source());
    }

    fn deinit(fixture: *Fixture, gpa: std.mem.Allocator) void {
        fixture.child.deinit(gpa);
        fixture.context.deinit(gpa);
        fixture.views.deinit(gpa);
    }

    fn views_source(fixture: *const Fixture) []const u8 {
        assert(fixture.views_length <= views_bytes_max);

        return fixture.views_bytes[0..fixture.views_length];
    }

    fn related_seed(lookup: RelatedLookup) ?RelatedSeed {
        var seen: u32 = 0;

        assert(lookup.row_index < seeds.len);

        for (related_seeds) |seed| {
            if (seed.row != lookup.row_index) continue;
            if (seen == lookup.at) return seed;

            seen += 1;
        }

        return null;
    }

    pub fn count(fixture: *const Fixture) u32 {
        _ = fixture;

        return seeds.len;
    }

    pub fn edit(fixture: *const Fixture, slot: Report.ItemSlot) Report.Row.Edit {
        _ = fixture;
        _ = slot;

        unreachable;
    }

    pub fn edit_count(fixture: *const Fixture, index: u32) u32 {
        assert(index < fixture.count());

        return 0;
    }

    pub fn related(fixture: *const Fixture, slot: Report.ItemSlot) Report.Row.Related {
        assert(slot.index < fixture.count());
        assert(slot.at < fixture.related_count(slot.index));

        const seed = related_seed(.{ .at = slot.at, .row_index = slot.index }) orelse unreachable;

        return .{
            .file = FileID.of(2),
            .message = seed.message,
            .span = span_at(&fixture.views, .{ .column = 28, .length = 21, .line = seed.line }),
        };
    }

    pub fn related_count(fixture: *const Fixture, index: u32) u32 {
        var result: u32 = 0;

        assert(index < fixture.count());

        for (related_seeds) |seed| {
            if (seed.row == index) result += 1;
        }

        assert(result <= related_seeds.len);

        return result;
    }

    pub fn row(fixture: *const Fixture, index: u32) Report.Row {
        assert(index < fixture.count());

        const seed = seeds[index];
        const held = if (seed.file == 0) &fixture.child else &fixture.context;

        return .{
            .code = seed.code,
            .file = FileID.of(seed.file),
            .fix = null,
            .message = seed.message,
            .rule = seed.rule,
            .severity = seed.severity,
            .span = span_at(held, .{
                .column = seed.column,
                .length = seed.length,
                .line = seed.line,
            }),
        };
    }

    pub fn text(fixture: *const Fixture, file: FileID) Report.Text {
        assert(file.index() <= 2);

        return switch (file.index()) {
            0 => .{
                .lines = &fixture.child,
                .path = "./templates/django/child.html",
                .source = child,
            },
            1 => .{
                .lines = &fixture.context,
                .path = "./templates/django/context.html",
                .source = context,
            },
            else => .{
                .lines = &fixture.views,
                .path = "./app/location/views.py",
                .source = fixture.views_source(),
            },
        };
    }
};

const Ruleless = struct {
    lines: LineIndex,

    fn init(gpa: std.mem.Allocator) !Ruleless {
        var lines: LineIndex = try .init(gpa, line_count_max);
        errdefer lines.deinit(gpa);

        try lines.build(report_testing.page);

        assert(lines.count() > 0);

        return .{ .lines = lines };
    }

    fn deinit(rows: *Ruleless, gpa: std.mem.Allocator) void {
        rows.lines.deinit(gpa);
    }

    pub fn count(rows: *const Ruleless) u32 {
        assert(rows.lines.count() > 0);

        return 1;
    }

    pub fn edit(rows: *const Ruleless, slot: Report.ItemSlot) Report.Row.Edit {
        assert(slot.index < rows.count());
        assert(slot.at < std.math.maxInt(u32));

        unreachable;
    }

    pub fn edit_count(rows: *const Ruleless, index: u32) u32 {
        assert(index < rows.count());

        return 0;
    }

    pub fn related(rows: *const Ruleless, slot: Report.ItemSlot) Report.Row.Related {
        assert(slot.index < rows.count());
        assert(slot.at < std.math.maxInt(u32));

        unreachable;
    }

    pub fn related_count(rows: *const Ruleless, index: u32) u32 {
        assert(index < rows.count());

        return 0;
    }

    pub fn row(rows: *const Ruleless, index: u32) Report.Row {
        assert(index < rows.count());

        return .{
            .code = "tool",
            .file = FileID.of(0),
            .fix = null,
            .message = "the file does not parse",
            .rule = "",
            .severity = .@"error",
            .span = .{ .offset = 0, .length = 5 },
        };
    }

    pub fn text(rows: *const Ruleless, file: FileID) Report.Text {
        assert(file.index() == 0);

        return .{
            .lines = &rows.lines,
            .path = "templates/page.html",
            .source = report_testing.page,
        };
    }
};

const ChunkRange = struct {
    row_count: u32,
    row_first: u32,
};

const golden_bytes_max: u32 = 1 << 16;
const line_count_max: u32 = 64;
const out_bytes_max: u32 = 1 << 16;
const report_line_count_max: u32 = 1 << 10;
const view_line_count: u32 = 30;
const views_bytes_max: u32 = 512;
const windows = builtin.target.os.tag == .windows;

const child = "\n\n\n\n\n{{ block.super }}\n\n\n\n\n\n{% block script %}<script></script>{% " ++
    "endblock %}\n\n\n\n\n\n<link rel=\"stylesheet\" href=\"{% static " ++
    "'location/ap.css' %}\">\n";

const context = "\n\n\n\n\n<ul class=\"{% if locations %}has-items{% endif %}\">\n\n    " ++
    "<li>{{ title }}</li>\n";

const render_line = "    return render(request, 'django/context.html')\n";

const formats = [_]Format{
    .azure,
    .concise,
    .full,
    .github,
    .gitlab,
    .grouped,
    .json,
    .json_lines,
    .junit,
    .pylint,
    .rdjson,
    .sarif,
};

const tool: Report.Tool = .{
    .information_uri = "https://github.com/braycarlson/scylla",
    .name = "scylla",
    .rule_uri_prefix = "https://github.com/braycarlson/scylla/blob/main/docs/rules/",
    .rule_uri_suffix = ".md",
    .version = "<version>",
};

const rules = [_]Rule{
    rule_of(&.{
        .code = "DG004",
        .name = "django/unknown-context-variable",
        .summary = "Checks for template variables that no view rendering the template puts " ++
            "in its context, and for variables that some of the rendering views leave out.",
    }),
    rule_of(&.{
        .code = "DG008",
        .name = "django/unknown-block",
        .summary = "Checks for `{% block %}` tags in a child template whose name no template " ++
            "in its `{% extends %}` chain defines.",
    }),
    rule_of(&.{
        .code = "DG009",
        .name = "django/block-super-outside-block",
        .summary = "Checks for `{{ block.super }}` written outside any `{% block %}`, or in a " ++
            "template that extends nothing.",
    }),
    rule_of(&.{
        .code = "DG013",
        .name = "django/unknown-static",
        .summary = "Checks for `{% static %}` tags naming a file no `static/` directory in " ++
            "this project holds.",
    }),
};

const seeds = [_]Seed{
    .{
        .code = "DG009",
        .column = 4,
        .file = 0,
        .length = 11,
        .line = 6,
        .message = "`{{ block.super }}` outside any `{% block %}` renders nothing",
        .rule = "django/block-super-outside-block",
        .severity = .warning,
    },
    .{
        .code = "DG008",
        .column = 1,
        .file = 0,
        .length = 49,
        .line = 12,
        .message = "`script` is not a block `django/base.html` or its parents define",
        .rule = "django/unknown-block",
        .severity = .warning,
    },
    .{
        .code = "DG013",
        .column = 41,
        .file = 0,
        .length = 15,
        .line = 18,
        .message = "`location/ap.css` is not a file under any `static/` directory this " ++
            "project has",
        .rule = "django/unknown-static",
        .severity = .warning,
    },
    .{
        .code = "DG004",
        .column = 18,
        .file = 1,
        .length = 9,
        .line = 6,
        .message = "`locations` is not in the context of any view that renders this template. " ++
            "Rendered by `detail_view` in `./app/location/views.py`, `list_view` in " ++
            "`./app/location/views.py`, `stale_view` in `./app/location/views.py`",
        .rule = "django/unknown-context-variable",
        .severity = .warning,
    },
    .{
        .code = "DG004",
        .column = 12,
        .file = 1,
        .length = 5,
        .line = 8,
        .message = "`title` is read here, but `list_view` in `./app/location/views.py`, " ++
            "`stale_view` in `./app/location/views.py` render this template without it",
        .rule = "django/unknown-context-variable",
        .severity = .warning,
    },
};

const related_seeds = [_]RelatedSeed{
    .{ .line = 21, .message = "rendered here by `detail_view` without `locations`", .row = 3 },
    .{ .line = 25, .message = "rendered here by `list_view` without `locations`", .row = 3 },
    .{ .line = 30, .message = "rendered here by `stale_view` without `locations`", .row = 3 },
    .{ .line = 25, .message = "rendered here by `list_view` without `title`", .row = 4 },
    .{ .line = 30, .message = "rendered here by `stale_view` without `title`", .row = 4 },
};

fn span_at(held: *const LineIndex, target: SourceSpan) Span {
    assert(target.line > 0);
    assert(target.column > 0);
    assert(target.length < std.math.maxInt(u32));

    const start = held.line_start(target.line - 1) + target.column - 1;
    return .{ .offset = start, .length = target.length };
}

fn registry_init(gpa: std.mem.Allocator) !Registry {
    var registry: Registry = try .init(gpa, rules.len);

    for (&rules) |*item| registry.register(item);

    assert(registry.count() == rules.len);

    return registry;
}

fn report_init(gpa: std.mem.Allocator, format: Format) !Report {
    const sizes: Report.Capacity = .{
        .body_bytes_max = out_bytes_max,
        .line_count_max = report_line_count_max,
    };

    return Report.init(gpa, sizes, &.{ .format = format, .tool = tool });
}

fn terminal_init(gpa: std.mem.Allocator) !Terminal {
    comptime assert(out_bytes_max >= golden_bytes_max);

    return Terminal.init(gpa, &.{ .buffer_bytes_max = out_bytes_max, .target = .memory });
}

fn rendered_rows(
    gpa: std.mem.Allocator,
    format: Format,
    comptime Rows: type,
    rows: *const Rows,
) ![]u8 {
    var registry = try registry_init(gpa);
    defer registry.deinit(gpa);

    var static_allocator: StaticAllocator = .init(gpa);
    defer static_allocator.deinit();

    const static = static_allocator.allocator();
    var held = try report_init(static, format);
    defer held.deinit(static);

    var out = try terminal_init(static);
    defer out.deinit(static);

    static_allocator.transition_from_init_to_static();
    held.begin(&out);
    held.render_file(Rows, &out, rows);
    held.end(&out, &registry);
    static_allocator.transition_from_static_to_deinit();

    try std.testing.expect(!out.is_truncated());
    try std.testing.expect(!out.is_failed());

    return gpa.dupe(u8, out.contents());
}

fn rendered(gpa: std.mem.Allocator, format: Format) ![]u8 {
    const fixture = try gpa.create(Fixture);
    defer gpa.destroy(fixture);

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    return rendered_rows(gpa, format, Fixture, fixture);
}

fn streamed(gpa: std.mem.Allocator, format: Format, ranges: []const ChunkRange) ![]u8 {
    assert(ranges.len <= std.math.maxInt(u32));

    const fixture = try gpa.create(Fixture);
    defer gpa.destroy(fixture);

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    var registry = try registry_init(gpa);
    defer registry.deinit(gpa);

    var static_allocator: StaticAllocator = .init(gpa);
    defer static_allocator.deinit();

    const static = static_allocator.allocator();
    var held = try report_init(static, format);
    defer held.deinit(static);

    var out = try terminal_init(static);
    defer out.deinit(static);

    static_allocator.transition_from_init_to_static();
    held.begin(&out);

    for (ranges) |range| {
        const chunk: Chunk = .{
            .row_count = range.row_count,
            .row_first = range.row_first,
            .whole = fixture,
        };

        held.render_file(Chunk, &out, &chunk);
    }

    held.end(&out, &registry);
    static_allocator.transition_from_static_to_deinit();

    try std.testing.expect(!out.is_truncated());
    try std.testing.expect(!out.is_failed());
    try std.testing.expect(!held.is_truncated());

    return gpa.dupe(u8, out.contents());
}

fn golden_read(gpa: std.mem.Allocator, format: Format) ![]u8 {
    var name_buffer: [16]u8 = undefined;
    const tag = @tagName(format);

    assert(tag.len <= name_buffer.len);

    @memcpy(name_buffer[0..tag.len], tag);
    std.mem.replaceScalar(u8, name_buffer[0..tag.len], '_', '-');

    var path_buffer: [64]u8 = undefined;

    const path = try std.mem.print(&path_buffer, "tests/fixtures/report/{s}.txt", .{
        name_buffer[0..tag.len],
    });

    assert(path.len < path_buffer.len);

    return std.Io.Dir.cwd().readFileAlloc(
        std.testing.io,
        path,
        gpa,
        .limited(golden_bytes_max),
    );
}

test "every format matches the reference bytes" {
    const gpa = std.testing.allocator;

    for (formats) |format| {
        const golden = try golden_read(gpa, format);
        defer gpa.free(golden);

        const whole = try rendered(gpa, format);
        defer gpa.free(whole);

        try std.testing.expectEqualStrings(golden, whole);
    }
}

test "streaming a run file by file matches rendering it whole" {
    const gpa = std.testing.allocator;

    const split = [_]ChunkRange{
        .{ .row_first = 0, .row_count = 3 },
        .{ .row_first = 3, .row_count = 2 },
    };

    const split_empty = [_]ChunkRange{
        .{ .row_first = 0, .row_count = 3 },
        .{ .row_first = 3, .row_count = 0 },
        .{ .row_first = 3, .row_count = 2 },
    };

    for (formats) |format| {
        const whole = try rendered(gpa, format);
        defer gpa.free(whole);

        const streamed_split = try streamed(gpa, format, &split);
        defer gpa.free(streamed_split);

        const streamed_split_empty = try streamed(gpa, format, &split_empty);
        defer gpa.free(streamed_split_empty);

        try std.testing.expectEqualStrings(whole, streamed_split);
        try std.testing.expectEqualStrings(whole, streamed_split_empty);
    }
}

test "streaming an empty run matches rendering it whole" {
    const gpa = std.testing.allocator;
    const fixture = try gpa.create(Fixture);
    defer gpa.destroy(fixture);

    try fixture.init(gpa);
    defer fixture.deinit(gpa);

    const empty: Chunk = .{ .row_count = 0, .row_first = 0, .whole = fixture };

    for (formats) |format| {
        const streamed_empty = try streamed(gpa, format, &.{});
        defer gpa.free(streamed_empty);

        const whole_empty = try rendered_rows(gpa, format, Chunk, &empty);
        defer gpa.free(whole_empty);

        try std.testing.expectEqualStrings(whole_empty, streamed_empty);
    }
}

const test_rdjson_expected =
    \\{
    \\  "diagnostics": [
    \\    {
    \\      "code": {
    \\        "url": "https://example.invalid/rules/TP001.md",
    \\        "value": "TP001"
    \\      },
    \\      "location": {
    \\        "path": "templates/page.html",
    \\        "range": {
    \\          "end": {
    \\            "column": 19,
    \\            "line": 2
    \\          },
    \\          "start": {
    \\            "column": 2,
    \\            "line": 2
    \\          }
    \\        }
    \\      },
    \\      "message": "`block.super` outside any block",
    \\      "severity": "WARNING",
    \\      "suggestions": [
    \\        {
    \\          "range": {
    \\            "end": {
    \\              "column": 19,
    \\              "line": 2
    \\            },
    \\            "start": {
    \\              "column": 2,
    \\              "line": 2
    \\            }
    \\          },
    \\          "text": "{% block body %}{{ block.super }}{% endblock %}"
    \\        }
    \\      ]
    \\    },
    \\    {
    \\      "code": {
    \\        "url": "https://example.invalid/rules/TP002.md",
    \\        "value": "TP002"
    \\      },
    \\      "location": {
    \\        "path": "templates/page.html",
    \\        "range": {
    \\          "end": {
    \\            "column": 6,
    \\            "line": 1
    \\          },
    \\          "start": {
    \\            "column": 1,
    \\            "line": 1
    \\          }
    \\        }
    \\      },
    \\      "message": "`div` is never closed % of the time",
    \\      "severity": "ERROR",
    \\      "suggestions": []
    \\    }
    \\  ],
    \\  "severity": "WARNING",
    \\  "source": {
    \\    "name": "tool",
    \\    "url": "https://example.invalid/tool"
    \\  }
    \\}
;

const TestDocument = json.DocumentType(.{ .node_count_max = 256, .text_bytes_max = 1 << 12 });
const test_element_count_max: u32 = 1 << 24;

fn test_rendered(format: Format) ![]u8 {
    return report_testing.rendered(std.testing.allocator, format);
}

fn test_expect_rendered(format: Format, expected: []const u8) !void {
    const text = try test_rendered(format);
    defer std.testing.allocator.free(text);

    try std.testing.expectEqualStrings(expected, text);
}

test "the gitlab format carries what code quality reads" {
    const text = try test_rendered(.gitlab);
    defer std.testing.allocator.free(text);

    try std.testing.expectEqualStrings(
        \\[
        \\  {
        \\    "check_name": "TP001",
        \\    "description": "`block.super` outside any block",
        \\    "fingerprint": "97ad2eb8eaa705f7",
        \\    "location": {
        \\      "lines": {
        \\        "begin": 2
        \\      },
        \\      "path": "templates/page.html"
        \\    },
        \\    "severity": "minor"
        \\  },
        \\  {
        \\    "check_name": "TP002",
        \\    "description": "`div` is never closed % of the time",
        \\    "fingerprint": "13d52df7505df7b5",
        \\    "location": {
        \\      "lines": {
        \\        "begin": 1
        \\      },
        \\      "path": "templates/page.html"
        \\    },
        \\    "severity": "major"
        \\  }
        \\]
    , text);
}

test "the json format carries every field a row has" {
    const text = try test_rendered(.json);
    defer std.testing.allocator.free(text);

    try std.testing.expectEqualStrings(
        \\[
        \\  {
        \\    "code": "TP001",
        \\    "column": 2,
        \\    "end_column": 19,
        \\    "end_line": 2,
        \\    "file": "templates/page.html",
        \\    "fixable": true,
        \\    "line": 2,
        \\    "message": "`block.super` outside any block",
        \\    "related": [],
        \\    "rule": "template/super-outside-block",
        \\    "severity": "warning",
        \\    "url": "https://example.invalid/rules/TP001.md"
        \\  },
        \\  {
        \\    "code": "TP002",
        \\    "column": 1,
        \\    "end_column": 6,
        \\    "end_line": 1,
        \\    "file": "templates/page.html",
        \\    "fixable": false,
        \\    "line": 1,
        \\    "message": "`div` is never closed % of the time",
        \\    "related": [
        \\      {
        \\        "column": 12,
        \\        "file": "app/views.py",
        \\        "line": 2,
        \\        "message": "rendered here"
        \\      }
        \\    ],
        \\    "rule": "template/unclosed",
        \\    "severity": "error",
        \\    "url": "https://example.invalid/rules/TP002.md"
        \\  }
        \\]
    , text);
}

test "every json line is a document of its own" {
    const gpa = std.testing.allocator;
    const text = try test_rendered(.json_lines);
    defer gpa.free(text);

    try std.testing.expectEqualStrings(
        "{\"code\":\"TP001\",\"column\":2,\"end_column\":19,\"end_line\":2," ++
            "\"file\":\"templates/page.html\",\"fixable\":true,\"line\":2," ++
            "\"message\":\"`block.super` outside any block\",\"related\":[]," ++
            "\"rule\":\"template/super-outside-block\",\"severity\":\"warning\"," ++
            "\"url\":\"https://example.invalid/rules/TP001.md\"}\n" ++
            "{\"code\":\"TP002\",\"column\":1,\"end_column\":6,\"end_line\":1," ++
            "\"file\":\"templates/page.html\",\"fixable\":false,\"line\":1," ++
            "\"message\":\"`div` is never closed % of the time\",\"related\":[{\"column\":12," ++
            "\"file\":\"app/views.py\",\"line\":2,\"message\":\"rendered here\"}]," ++
            "\"rule\":\"template/unclosed\",\"severity\":\"error\"," ++
            "\"url\":\"https://example.invalid/rules/TP002.md\"}\n",
        text,
    );

    var document: TestDocument = undefined;
    var json_lines = std.mem.splitScalar(u8, text[0 .. text.len - 1], '\n');
    var line_count: u32 = 0;

    while (json_lines.next()) |line| {
        line_count += 1;

        assert(line_count <= text.len);

        try document.parse(line);
        try std.testing.expect(document.member(document.root(), "code") != null);
    }

    try std.testing.expectEqual(@as(u32, 2), line_count);
}

test "the rdjson format names its source and lists the edits" {
    const text = try test_rendered(.rdjson);
    defer std.testing.allocator.free(text);

    try std.testing.expectEqualStrings(test_rdjson_expected, text);
}

test "the sarif format lists every rule and result" {
    const gpa = std.testing.allocator;
    const text = try test_rendered(.sarif);
    defer gpa.free(text);

    var document: TestDocument = undefined;

    try document.parse(text);

    const root = document.root();
    const version = document.member(root, "version") orelse return error.TestUnexpectedResult;

    try std.testing.expect(document.text_is(version, "2.1.0"));

    const runs = document.member(root, "runs") orelse return error.TestUnexpectedResult;
    var run_items = document.items(runs);
    const run = run_items.next() orelse return error.TestUnexpectedResult;
    const run_tool = document.member(run, "tool") orelse return error.TestUnexpectedResult;
    const driver = document.member(run_tool, "driver") orelse return error.TestUnexpectedResult;
    const driver_name = document.member(driver, "name") orelse return error.TestUnexpectedResult;

    const driver_version = document.member(driver, "version") orelse {
        return error.TestUnexpectedResult;
    };

    const driver_rules = document.member(driver, "rules");
    const results = document.member(run, "results");

    try std.testing.expect(document.text_is(driver_name, "tool"));
    try std.testing.expect(document.text_is(driver_version, "1.2.3"));
    try std.testing.expectEqual(@as(u32, 2), test_element_count(&document.base, driver_rules));
    try std.testing.expectEqual(@as(u32, 2), test_element_count(&document.base, results));

    const expected_prefix = "{\n  \"$schema\": " ++
        "\"https://json.schemastore.org/sarif-2.1.0.json\",\n  \"runs\": [\n    {\n" ++
        "      \"columnKind\": \"unicodeCodePoints\",\n" ++
        "      \"results\": [\n        {\n          \"level\": \"warning\",\n";

    const expected_rule = "            {\n" ++
        "              \"helpUri\": \"https://example.invalid/rules/TP001.md\",\n" ++
        "              \"id\": \"TP001\",\n" ++
        "              \"name\": \"template/super-outside-block\",\n" ++
        "              \"shortDescription\": {\n" ++
        "                \"text\": \"Checks for a super call outside any block.\"\n" ++
        "              }\n            },\n";

    try std.testing.expect(std.mem.startsWith(u8, text, expected_prefix));
    try std.testing.expect(std.mem.find(u8, text, expected_rule) != null);

    try std.testing.expect(std.mem.endsWith(u8, text, "\n  \"version\": \"2.1.0\"\n}"));
}

fn test_element_count(document: *const json.Document, array: ?json.Node) u32 {
    if (array) |held| assert(@backingInt(held) < document.node_count);

    const held = array orelse return 0;

    assert(document.kind_of(held) == .array);

    var elements = document.items(held);
    var count: u32 = 0;

    while (elements.next()) |_| {
        count += 1;

        assert(count <= test_element_count_max);
    }

    return count;
}

test "the json statistics are one object a code" {
    const gpa = std.testing.allocator;
    const sizes: Report.Capacity = .{ .body_bytes_max = out_bytes_max, .line_count_max = 64 };
    var held = try Report.init(gpa, sizes, &.{ .format = .json, .tool = report_testing.tool });
    defer held.deinit(gpa);

    var out = try terminal_init(gpa);
    defer out.deinit(gpa);

    const counted = [_]Report.Count{
        .{ .code = "TP002", .count = 1, .fixable_count = 0, .rule = "template/unclosed" },
        .{
            .code = "TP001",
            .count = 1,
            .fixable_count = 0,
            .rule = "template/super-outside-block",
        },
    };

    held.tally_fill(&counted);

    const written = held.statistics(&out);

    try std.testing.expect(written);

    try std.testing.expectEqualStrings(
        \\[
        \\  {
        \\    "code": "TP001",
        \\    "count": 1,
        \\    "fixable": false,
        \\    "fixable_count": 0,
        \\    "name": "template/super-outside-block",
        \\    "url": "https://example.invalid/rules/TP001.md"
        \\  },
        \\  {
        \\    "code": "TP002",
        \\    "count": 1,
        \\    "fixable": false,
        \\    "fixable_count": 0,
        \\    "name": "template/unclosed",
        \\    "url": "https://example.invalid/rules/TP002.md"
        \\  }
        \\]
        \\
    , out.contents());
}

test "the azure format logs one issue a row" {
    const expected = "##vso[task.logissue type=warning;" ++
        "sourcepath=templates/page.html;" ++
        "linenumber=2;columnnumber=2;code=TP001;]`block.super` outside any block\n" ++
        "##vso[task.logissue type=error;sourcepath=templates/page.html;" ++
        "linenumber=1;columnnumber=1;code=TP002;]`div` is never closed %AZP25 of the time\n";

    try test_expect_rendered(.azure, expected);
}

test "the concise format is one headline a row with its related lines" {
    const expected = "templates/page.html:2:2: warning TP001 " ++
        "`block.super` outside any block\n" ++
        "templates/page.html:1:1: error TP002 `div` is never closed % of the time\n" ++
        "    app/views.py:2:12: rendered here\n";

    try test_expect_rendered(.concise, expected);
}

test "the full format quotes the line and shows the fix" {
    const expected = "templates/page.html:2:2: warning TP001 " ++
        "`block.super` outside any block\n" ++
        "  |\n" ++
        "2 |     {{ block.super }}\n" ++
        "  |     ^^^^^^^^^^^^^^^^^\n" ++
        "  |\n" ++
        "  = help: Wrap the super call in a block\n" ++
        "  |\n" ++
        "1 | <div>\n" ++
        "  - \t{{ block.super }}\n" ++
        "2 + \t{% block body %}{{ block.super }}{% endblock %}\n" ++
        "3 | </div>\n" ++
        "  |\n" ++
        "  = note: This is an unsafe fix and may change runtime behavior\n" ++
        "\n" ++
        "templates/page.html:1:1: error TP002 `div` is never closed % of the time\n" ++
        "  |\n" ++
        "1 | <div>\n" ++
        "  | ^^^^^\n" ++
        "  |\n" ++
        "    app/views.py:2:12: rendered here\n" ++
        "\n";

    try test_expect_rendered(.full, expected);
}

test "the github format writes workflow commands" {
    const expected = "::warning file=templates/page.html,line=2,col=2," ++
        "title=TP001 template/super-outside-block::`block.super` outside any block\n" ++
        "::error file=templates/page.html,line=1,col=1," ++
        "title=TP002 template/unclosed::`div` is never closed %25 of the time\n";

    try test_expect_rendered(.github, expected);
}

test "the grouped format names the file once and aligns the locations" {
    const expected = "templates/page.html:\n" ++
        "  2:2  warning TP001 `block.super` outside any block\n" ++
        "  1:1  error TP002 `div` is never closed % of the time\n";

    try test_expect_rendered(.grouped, expected);
}

test "the junit format wraps one suite a file" {
    const expected = "<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n" ++
        "<testsuites name=\"tool\" tests=\"2\" failures=\"2\">\n" ++
        "  <testsuite name=\"templates/page.html\" tests=\"2\" failures=\"2\">\n" ++
        "    <testcase name=\"TP001 2:2\" classname=\"templates/page.html\">\n" ++
        "      <failure type=\"TP001\" message=\"`block.super` outside any block\">" ++
        "warning at 2:2</failure>\n" ++
        "    </testcase>\n" ++
        "    <testcase name=\"TP002 1:1\" classname=\"templates/page.html\">\n" ++
        "      <failure type=\"TP002\" message=\"`div` is never closed % of the time\">" ++
        "error at 1:1</failure>\n" ++
        "    </testcase>\n" ++
        "  </testsuite>\n" ++
        "</testsuites>\n";

    try test_expect_rendered(.junit, expected);
}

test "the pylint format is path line and code" {
    const expected = "templates/page.html:2: [TP001] " ++
        "`block.super` outside any block\n" ++
        "templates/page.html:1: [TP002] `div` is never closed % of the time\n";

    try test_expect_rendered(.pylint, expected);
}

fn rendered_colored(gpa: std.mem.Allocator, format: Format, rows: *const Ruleless) ![]u8 {
    var registry = try registry_init(gpa);
    defer registry.deinit(gpa);

    var held = try report_init(gpa, format);
    defer held.deinit(gpa);

    var out: Terminal = try .init(gpa, &.{
        .buffer_bytes_max = out_bytes_max,
        .colored = true,
        .target = .memory,
    });

    defer out.deinit(gpa);

    held.begin(&out);
    held.render_file(Ruleless, &out, rows);
    held.end(&out, &registry);

    try std.testing.expect(!out.is_truncated());
    try std.testing.expect(!out.is_failed());

    return gpa.dupe(u8, out.contents());
}

test "a finding with no rule links to no page in any format" {
    const gpa = std.testing.allocator;
    var rows: Ruleless = try .init(gpa);
    defer rows.deinit(gpa);

    for (formats) |format| {
        const text = try rendered_colored(gpa, format, &rows);
        defer gpa.free(text);

        try std.testing.expect(std.mem.find(u8, text, "rules/tool.md") == null);
    }

    const headline = try rendered_colored(gpa, .concise, &rows);
    defer gpa.free(headline);

    try std.testing.expect(std.mem.find(u8, headline, "\x1b[1m\x1b[31mtool\x1b[0m") != null);
}

test "a finding with no rule writes a null url as ruff does" {
    const gpa = std.testing.allocator;
    var rows: Ruleless = try .init(gpa);
    defer rows.deinit(gpa);

    const whole = try rendered_rows(gpa, .json, Ruleless, &rows);
    defer gpa.free(whole);

    try std.testing.expectEqualStrings(
        \\[
        \\  {
        \\    "code": "tool",
        \\    "column": 1,
        \\    "end_column": 6,
        \\    "end_line": 1,
        \\    "file": "templates/page.html",
        \\    "fixable": false,
        \\    "line": 1,
        \\    "message": "the file does not parse",
        \\    "related": [],
        \\    "rule": "",
        \\    "severity": "error",
        \\    "url": null
        \\  }
        \\]
    , whole);

    const lines = try rendered_rows(gpa, .json_lines, Ruleless, &rows);
    defer gpa.free(lines);

    try std.testing.expect(std.mem.endsWith(u8, lines, ",\"url\":null}\n"));

    const review = try rendered_rows(gpa, .rdjson, Ruleless, &rows);
    defer gpa.free(review);

    try std.testing.expect(std.mem.find(u8, review, "\"code\": {\n        \"value\"") != null);
}

test "a finding with no rule titles its github command with the code alone" {
    const gpa = std.testing.allocator;
    var rows: Ruleless = try .init(gpa);
    defer rows.deinit(gpa);

    const text = try rendered_rows(gpa, .github, Ruleless, &rows);
    defer gpa.free(text);

    try std.testing.expectEqualStrings(
        "::error file=templates/page.html,line=1,col=1,title=tool::the file does not parse\n",
        text,
    );
}

test "the statistics give a code with no rule no url" {
    const gpa = std.testing.allocator;

    const counted = [_]Report.Count{
        .{ .code = "tool", .count = 1, .fixable_count = 0, .rule = "" },
    };

    var held = try report_init(gpa, .json);
    defer held.deinit(gpa);

    var out: Terminal = try .init(gpa, &.{
        .buffer_bytes_max = out_bytes_max,
        .colored = true,
        .target = .memory,
    });

    defer out.deinit(gpa);

    held.tally_fill(&counted);

    try std.testing.expect(held.statistics(&out));

    try std.testing.expectEqualStrings(
        \\[
        \\  {
        \\    "code": "tool",
        \\    "count": 1,
        \\    "fixable": false,
        \\    "fixable_count": 0,
        \\    "name": "",
        \\    "url": null
        \\  }
        \\]
        \\
    , out.contents());

    out.clear();
    held.format = .concise;

    try std.testing.expect(held.statistics(&out));
    try std.testing.expect(std.mem.find(u8, out.contents(), "rules/tool.md") == null);
    try std.testing.expect(std.mem.find(u8, out.contents(), "\x1b[1m\x1b[31mtool\x1b[0m") != null);
}

const CustomFile = struct {
    lines: LineIndex,
    path: []const u8,
    source: []const u8,

    fn init(
        gpa: std.mem.Allocator,
        options: *const struct { path: []const u8, source: []const u8 },
    ) !CustomFile {
        assert(options.path.len > 0);
        assert(options.source.len <= std.math.maxInt(u32));

        var lines: LineIndex = try .init(gpa, line_count_max);
        errdefer lines.deinit(gpa);

        try lines.build(options.source);

        return .{ .lines = lines, .path = options.path, .source = options.source };
    }

    fn deinit(file: *CustomFile, gpa: std.mem.Allocator) void {
        file.lines.deinit(gpa);
    }
};

const CustomRow = struct {
    applicability: Applicability = .safe,
    code: []const u8,
    edit_replacement: ?[]const u8 = null,
    edit_span: Span = .{ .length = 0, .offset = 0 },
    file: u32 = 0,
    message: []const u8,
    rule: []const u8,
    severity: Severity = .warning,
    span: Span,
};

const CustomRows = struct {
    files: []const CustomFile,
    items: []const CustomRow,

    pub fn count(rows: *const CustomRows) u32 {
        assert(rows.items.len <= std.math.maxInt(u32));

        return @intCast(rows.items.len);
    }

    pub fn edit(rows: *const CustomRows, slot: Report.ItemSlot) Report.Row.Edit {
        assert(slot.index < rows.items.len);
        assert(slot.at == 0);

        const item = rows.items[slot.index];

        return .{ .replacement = item.edit_replacement.?, .span = item.edit_span };
    }

    pub fn edit_count(rows: *const CustomRows, index: u32) u32 {
        assert(index < rows.items.len);

        return @intFromBool(rows.items[index].edit_replacement != null);
    }

    pub fn related(rows: *const CustomRows, slot: Report.ItemSlot) Report.Row.Related {
        assert(slot.index < rows.items.len);
        assert(slot.at < std.math.maxInt(u32));

        unreachable;
    }

    pub fn related_count(rows: *const CustomRows, index: u32) u32 {
        assert(index < rows.items.len);

        return 0;
    }

    pub fn row(rows: *const CustomRows, index: u32) Report.Row {
        assert(index < rows.items.len);

        const item = rows.items[index];

        return .{
            .code = item.code,
            .file = FileID.of(item.file),
            .fix = if (item.edit_replacement) |_| .{
                .applicability = item.applicability,
                .title = "replace",
            } else null,
            .message = item.message,
            .rule = item.rule,
            .severity = item.severity,
            .span = item.span,
        };
    }

    pub fn text(rows: *const CustomRows, file: FileID) Report.Text {
        assert(file.index() < rows.files.len);

        const held = &rows.files[file.index()];

        return .{ .lines = &held.lines, .path = held.path, .source = held.source };
    }
};

fn rendered_custom(
    gpa: std.mem.Allocator,
    options: Report.Options,
    chunks: []const CustomRows,
) ![]u8 {
    assert(chunks.len <= std.math.maxInt(u32));
    assert(options.tool.name.len > 0);

    var registry = try registry_init(gpa);
    defer registry.deinit(gpa);

    var static_allocator: StaticAllocator = .init(gpa);
    defer static_allocator.deinit();

    const static = static_allocator.allocator();

    const sizes: Report.Capacity = .{
        .body_bytes_max = out_bytes_max,
        .line_count_max = report_line_count_max,
    };

    var held = try Report.init(static, sizes, &options);
    defer held.deinit(static);

    var out = try terminal_init(static);
    defer out.deinit(static);

    static_allocator.transition_from_init_to_static();
    held.begin(&out);

    for (chunks) |*chunk| held.render_file(CustomRows, &out, chunk);

    held.end(&out, &registry);
    static_allocator.transition_from_static_to_deinit();

    try std.testing.expect(!out.is_truncated());
    try std.testing.expect(!out.is_failed());

    return gpa.dupe(u8, out.contents());
}

fn custom_files_deinit(gpa: std.mem.Allocator, files: []CustomFile) void {
    assert(files.len <= std.math.maxInt(u32));

    for (files) |*file| file.deinit(gpa);
}

test "github format escapes property delimiters in paths and titles" {
    const gpa = std.testing.allocator;
    const source = "def f(x):\n    return f(x)\n";
    const span: Span = .{ .length = 4, .offset = 21 };

    var files = [_]CustomFile{
        try CustomFile.init(gpa, &.{ .path = "./a,b.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "./c:d.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "./i%j.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "./a\nb\rc.py", .source = source }),
    };

    defer custom_files_deinit(gpa, &files);

    const items = [_]CustomRow{
        .{
            .code = "TS001",
            .file = 0,
            .message = "a,b:c%d\ne\rf",
            .rule = "no:recursion,here",
            .severity = .@"error",
            .span = span,
        },
        .{
            .code = "TS001",
            .file = 1,
            .message = "plain",
            .rule = "no-recursion",
            .severity = .@"error",
            .span = span,
        },
        .{
            .code = "TS001",
            .file = 2,
            .message = "plain",
            .rule = "no-recursion",
            .severity = .@"error",
            .span = span,
        },
        .{
            .code = "TS001",
            .file = 3,
            .message = "plain",
            .rule = "no-recursion",
            .severity = .@"error",
            .span = span,
        },
    };

    const rows: CustomRows = .{ .files = &files, .items = &items };
    const text = try rendered_custom(gpa, .{ .format = .github, .tool = tool }, &.{rows});
    defer gpa.free(text);

    const expected = "::error file=./a%2Cb.py,line=2,col=12," ++
        "title=TS001 no%3Arecursion%2Chere::a,b:c%25d%0Ae%0Df\n" ++
        "::error file=./c%3Ad.py,line=2,col=12,title=TS001 no-recursion::plain\n" ++
        "::error file=./i%25j.py,line=2,col=12,title=TS001 no-recursion::plain\n" ++
        "::error file=./a%0Ab%0Dc.py,line=2,col=12,title=TS001 no-recursion::plain\n";

    try std.testing.expectEqualStrings(expected, text);
    try std.testing.expectEqual(@as(usize, 4), std.mem.countScalar(u8, text, '\n'));
}

test "azure format escapes paths codes and messages" {
    const gpa = std.testing.allocator;
    const source = "def f(x):\n    return f(x)\n";
    const span: Span = .{ .length = 4, .offset = 21 };

    var files = [_]CustomFile{
        try CustomFile.init(gpa, &.{ .path = "./e;f.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "./g]h.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "./i%j.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "./a\nb\rc.py", .source = source }),
    };

    defer custom_files_deinit(gpa, &files);

    const items = [_]CustomRow{
        .{
            .code = "TS;01",
            .file = 0,
            .message = "a;b]c%d\ne\rf",
            .rule = "no-recursion",
            .severity = .@"error",
            .span = span,
        },
        .{
            .code = "TS001",
            .file = 1,
            .message = "plain",
            .rule = "no-recursion",
            .severity = .@"error",
            .span = span,
        },
        .{
            .code = "TS001",
            .file = 2,
            .message = "plain",
            .rule = "no-recursion",
            .severity = .@"error",
            .span = span,
        },
        .{
            .code = "TS001",
            .file = 3,
            .message = "plain",
            .rule = "no-recursion",
            .severity = .@"error",
            .span = span,
        },
    };

    const rows: CustomRows = .{ .files = &files, .items = &items };
    const text = try rendered_custom(gpa, .{ .format = .azure, .tool = tool }, &.{rows});
    defer gpa.free(text);

    const expected = "##vso[task.logissue type=error;sourcepath=./e%3Bf.py;" ++
        "linenumber=2;columnnumber=12;code=TS%3B01;]a%3Bb%5Dc%AZP25d%0Ae%0Df\n" ++
        "##vso[task.logissue type=error;sourcepath=./g%5Dh.py;" ++
        "linenumber=2;columnnumber=12;code=TS001;]plain\n" ++
        "##vso[task.logissue type=error;sourcepath=./i%AZP25j.py;" ++
        "linenumber=2;columnnumber=12;code=TS001;]plain\n" ++
        "##vso[task.logissue type=error;sourcepath=./a%0Ab%0Dc.py;" ++
        "linenumber=2;columnnumber=12;code=TS001;]plain\n";

    try std.testing.expectEqualStrings(expected, text);
    try std.testing.expectEqual(@as(usize, 4), std.mem.countScalar(u8, text, '\n'));
}

test "sarif emits columnKind unicodeCodePoints and percent encoded uris" {
    const gpa = std.testing.allocator;
    const source = "a\u{1F600}b\n";
    const b_span: Span = .{ .length = 1, .offset = "a\u{1F600}".len };

    const paths = [_][]const u8{
        "./k l.py",
        "./m#n.py",
        "./i%j.py",
        "./o\"p<q&r.py",
        "./\u{00e9}.py",
        "c:d.py",
        "C:\\x\\a.py",
        "/abs/k l.py",
    };

    var files: [paths.len]CustomFile = undefined;

    for (paths, 0..) |path, index| {
        files[index] = try CustomFile.init(gpa, &.{ .path = path, .source = source });
    }

    defer custom_files_deinit(gpa, &files);

    var items: [paths.len]CustomRow = undefined;

    for (0..paths.len) |index| {
        items[index] = .{
            .code = "DG009",
            .file = @intCast(index),
            .message = "finding",
            .rule = "django/block-super-outside-block",
            .span = b_span,
        };
    }

    const rows: CustomRows = .{ .files = &files, .items = &items };
    const text = try rendered_custom(gpa, .{ .format = .sarif, .tool = tool }, &.{rows});
    defer gpa.free(text);

    const SarifDocument = json.DocumentType(.{ .node_count_max = 512, .text_bytes_max = 1 << 14 });
    var document: SarifDocument = undefined;

    try document.parse(text);

    const runs = document.member(document.root(), "runs").?;
    var run_items = document.items(runs);
    const run = run_items.next().?;
    const column_kind = document.member(run, "columnKind").?;

    try std.testing.expect(document.text_is(column_kind, "unicodeCodePoints"));

    const results = document.member(run, "results").?;
    var result_items = document.items(results);

    const expected_uris = [_][]const u8{
        "./k%20l.py",
        "./m%23n.py",
        "./i%25j.py",
        "./o%22p%3Cq%26r.py",
        "./%C3%A9.py",
        "./c%3Ad.py",
        if (windows) "file:///C:/x/a.py" else "./C%3A%5Cx%5Ca.py",
        "file:///abs/k%20l.py",
    };

    for (expected_uris) |expected_uri| {
        const result = result_items.next().?;
        const locations = document.member(result, "locations").?;
        var location_items = document.items(locations);
        const location = location_items.next().?;
        const physical = document.member(location, "physicalLocation").?;
        const artifact = document.member(physical, "artifactLocation").?;
        const uri = document.member(artifact, "uri").?;
        const region = document.member(physical, "region").?;
        const start_column = document.member(region, "startColumn").?;
        const end_column = document.member(region, "endColumn").?;

        try std.testing.expect(document.text_is(uri, expected_uri));
        try std.testing.expectEqual(@as(?i64, 3), document.integer_of(start_column));
        try std.testing.expectEqual(@as(?i64, 4), document.integer_of(end_column));
    }

    const empty_rows: CustomRows = .{ .files = &files, .items = &.{} };
    const sarif_options: Report.Options = .{ .format = .sarif, .tool = tool };
    const empty_text = try rendered_custom(gpa, sarif_options, &.{empty_rows});
    defer gpa.free(empty_text);

    var empty_document: TestDocument = undefined;

    try empty_document.parse(empty_text);

    const empty_runs = empty_document.member(empty_document.root(), "runs").?;
    var empty_run_items = empty_document.items(empty_runs);
    const empty_run = empty_run_items.next().?;
    const empty_kind = empty_document.member(empty_run, "columnKind").?;

    try std.testing.expect(empty_document.text_is(empty_kind, "unicodeCodePoints"));
}

test "rdjson uses utf8 byte columns while json and sarif use code points" {
    const gpa = std.testing.allocator;

    const source = "def g():\n    \u{00e9}\u{00e9}\u{00e9} = lambda v: v\n" ++
        "    return \u{00e9}\u{00e9}\u{00e9}\n";

    const astral = "a\u{10400}b\n";
    const lambda_start: u32 = @intCast(std.mem.find(u8, source, "lambda").?);
    const lambda_span: Span = .{ .length = "lambda".len, .offset = lambda_start };
    const b_span: Span = .{ .length = 1, .offset = "a\u{10400}".len };

    var files = [_]CustomFile{
        try CustomFile.init(gpa, &.{ .path = "uni.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "astral.py", .source = astral }),
    };

    defer custom_files_deinit(gpa, &files);

    const items = [_]CustomRow{
        .{
            .code = "TS015",
            .edit_replacement = "named",
            .edit_span = lambda_span,
            .file = 0,
            .message = "no lambda",
            .rule = "no-lambda",
            .span = lambda_span,
        },
        .{
            .code = "TS015",
            .file = 1,
            .message = "after astral",
            .rule = "no-lambda",
            .span = b_span,
        },
    };

    const rows: CustomRows = .{ .files = &files, .items = &items };
    const rdjson = try rendered_custom(gpa, .{ .format = .rdjson, .tool = tool }, &.{rows});
    defer gpa.free(rdjson);

    var rd_document: TestDocument = undefined;

    try rd_document.parse(rdjson);

    const diagnostics = rd_document.member(rd_document.root(), "diagnostics").?;
    var items_iterator = rd_document.items(diagnostics);
    const first = items_iterator.next().?;
    const range_first = rd_document.member(rd_document.member(first, "location").?, "range").?;

    try expect_range_columns(&rd_document, range_first, .{ .end_column = 20, .start_column = 14 });

    var suggestions = rd_document.items(rd_document.member(first, "suggestions").?);
    const suggestion_range = rd_document.member(suggestions.next().?, "range").?;

    try expect_range_columns(&rd_document, suggestion_range, .{
        .end_column = 20,
        .start_column = 14,
    });

    const second = items_iterator.next().?;
    const range_second = rd_document.member(rd_document.member(second, "location").?, "range").?;

    try expect_range_columns(&rd_document, range_second, .{ .end_column = 7, .start_column = 6 });

    const json_text = try rendered_custom(gpa, .{ .format = .json, .tool = tool }, &.{rows});
    defer gpa.free(json_text);

    var json_document: TestDocument = undefined;

    try json_document.parse(json_text);

    var json_items = json_document.items(json_document.root());
    const json_first = json_items.next().?;
    const json_second = json_items.next().?;

    try std.testing.expectEqual(
        @as(?i64, 11),
        json_document.integer_of(json_document.member(json_first, "column").?),
    );
    try std.testing.expectEqual(
        @as(?i64, 17),
        json_document.integer_of(json_document.member(json_first, "end_column").?),
    );
    try std.testing.expectEqual(
        @as(?i64, 3),
        json_document.integer_of(json_document.member(json_second, "column").?),
    );
}

fn expect_range_columns(
    document: *const TestDocument,
    range: json.Node,
    options: struct { end_column: i64, start_column: i64 },
) !void {
    assert(@backingInt(range) < document.base.node_count);
    assert(options.start_column > 0);
    assert(options.end_column >= options.start_column);

    const start = document.member(range, "start").?;
    const end = document.member(range, "end").?;

    try std.testing.expectEqual(
        @as(?i64, options.start_column),
        document.integer_of(document.member(start, "column").?),
    );
    try std.testing.expectEqual(
        @as(?i64, options.end_column),
        document.integer_of(document.member(end, "column").?),
    );
}

test "gitlab deduplicates repeated fingerprints deterministically across a run" {
    const gpa = std.testing.allocator;

    const source = "def f(x):\n    try:\n        return x\n    except:\n        pass\n" ++
        "    try:\n        return x\n    except:\n        pass\n" ++
        "a, b = lambda: 1, lambda: 2\n";

    var files = [_]CustomFile{try CustomFile.init(gpa, &.{ .path = "./dup.py", .source = source })};
    defer custom_files_deinit(gpa, &files);

    const except_one: u32 = @intCast(std.mem.find(u8, source, "except:").?);
    const except_two: u32 = @intCast(std.mem.findPos(u8, source, except_one + 1, "except:").?);
    const lambda_one: u32 = @intCast(std.mem.find(u8, source, "lambda").?);
    const lambda_two: u32 = @intCast(std.mem.findPos(u8, source, lambda_one + 1, "lambda").?);

    const items = [_]CustomRow{
        .{
            .code = "TS009",
            .message = "bare except",
            .rule = "no-bare-except",
            .span = .{ .length = 7, .offset = except_one },
        },
        .{
            .code = "TS010",
            .message = "pass in except",
            .rule = "no-pass-in-except",
            .severity = .@"error",
            .span = .{ .length = 7, .offset = except_one },
        },
        .{
            .code = "TS009",
            .message = "bare except",
            .rule = "no-bare-except",
            .span = .{ .length = 7, .offset = except_two },
        },
        .{
            .code = "TS010",
            .message = "pass in except",
            .rule = "no-pass-in-except",
            .severity = .@"error",
            .span = .{ .length = 7, .offset = except_two },
        },
        .{
            .code = "TS015",
            .message = "no lambda",
            .rule = "no-lambda",
            .span = .{ .length = 6, .offset = lambda_one },
        },
        .{
            .code = "TS015",
            .message = "no lambda",
            .rule = "no-lambda",
            .span = .{ .length = 6, .offset = lambda_two },
        },
    };

    const whole_rows: CustomRows = .{ .files = &files, .items = &items };
    const part_one: CustomRows = .{ .files = &files, .items = items[0..2] };
    const part_two: CustomRows = .{ .files = &files, .items = items[2..] };
    const options: Report.Options = .{ .format = .gitlab, .tool = tool };
    const whole = try rendered_custom(gpa, options, &.{whole_rows});
    defer gpa.free(whole);

    const again = try rendered_custom(gpa, options, &.{whole_rows});
    defer gpa.free(again);

    const chunked = try rendered_custom(gpa, options, &.{ part_one, part_two });
    defer gpa.free(chunked);

    try std.testing.expectEqualStrings(whole, again);
    try std.testing.expectEqualStrings(whole, chunked);

    var document: TestDocument = undefined;

    try document.parse(whole);

    var iterator = document.items(document.root());
    var seen: [items.len][]const u8 = undefined;

    for (0..items.len) |index| {
        const entry = iterator.next().?;
        const fingerprint = document.member(entry, "fingerprint").?;

        seen[index] = document.text_of(fingerprint).?;

        for (seen[0..index]) |earlier| {
            try std.testing.expect(!std.mem.eql(u8, earlier, seen[index]));
        }
    }
}

test "gitlab strips dot slash and relativizes paths to working directory" {
    const gpa = std.testing.allocator;
    const source = "x = lambda: 1\n";
    const span: Span = .{ .length = 6, .offset = 4 };

    var files = [_]CustomFile{
        try CustomFile.init(gpa, &.{ .path = "./a.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "././sub/b.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = ".\\win\\c.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "/abs/repo/a.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "/abs/repo-other/e.py", .source = source }),
    };

    defer custom_files_deinit(gpa, &files);

    const items = [_]CustomRow{
        .{ .code = "TS015", .file = 0, .message = "m", .rule = "no-lambda", .span = span },
        .{ .code = "TS015", .file = 1, .message = "m", .rule = "no-lambda", .span = span },
        .{ .code = "TS015", .file = 2, .message = "m", .rule = "no-lambda", .span = span },
        .{ .code = "TS015", .file = 3, .message = "m", .rule = "no-lambda", .span = span },
        .{ .code = "TS015", .file = 4, .message = "m", .rule = "no-lambda", .span = span },
    };

    const options: Report.Options = .{
        .format = .gitlab,
        .tool = tool,
        .working_directory = "/abs/repo",
    };

    const rows: CustomRows = .{ .files = &files, .items = &items };
    const text = try rendered_custom(gpa, options, &.{rows});
    defer gpa.free(text);

    const expected_paths = [_][]const u8{
        "a.py",
        "sub/b.py",
        if (windows) "win/c.py" else ".\\win\\c.py",
        "a.py",
        "/abs/repo-other/e.py",
    };

    var document: TestDocument = undefined;

    try document.parse(text);

    var iterator = document.items(document.root());

    for (expected_paths) |expected_path| {
        const entry = iterator.next().?;
        const location = document.member(entry, "location").?;
        const path = document.member(location, "path").?;

        try std.testing.expect(document.text_is(path, expected_path));
    }

    const dotted_one: CustomRows = .{ .files = &files, .items = items[0..1] };
    const absolute_one: CustomRows = .{ .files = &files, .items = items[3..4] };
    const dotted_text = try rendered_custom(gpa, options, &.{dotted_one});
    defer gpa.free(dotted_text);

    const absolute_text = try rendered_custom(gpa, options, &.{absolute_one});
    defer gpa.free(absolute_text);

    try std.testing.expectEqualStrings(dotted_text, absolute_text);
}

test "gitlab resolves cwd automatically from a file terminal without allocating" {
    const gpa = std.testing.allocator;
    const io = std.testing.io;
    var temporary = std.testing.tmpDir(.{ .iterate = false });
    defer temporary.cleanup();

    const output_file = try temporary.dir.createFile(io, "gitlab.json", .{ .truncate = true });
    defer output_file.close(io);

    var cwd_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const cwd_length = try std.Io.Dir.cwd().realPath(io, &cwd_buffer);
    const cwd = cwd_buffer[0..cwd_length];
    var path_buffer: [std.Io.Dir.max_path_bytes]u8 = undefined;
    const absolute_path = try std.mem.print(&path_buffer, "{s}/sub/file.py", .{cwd});
    const source = "x = lambda: 1\n";

    var files = [_]CustomFile{
        try CustomFile.init(gpa, &.{ .path = absolute_path, .source = source }),
    };

    defer custom_files_deinit(gpa, &files);

    const items = [_]CustomRow{.{
        .code = "TS015",
        .file = 0,
        .message = "no lambda",
        .rule = "no-lambda",
        .span = .{ .length = 6, .offset = 4 },
    }};

    var registry = try registry_init(gpa);
    defer registry.deinit(gpa);

    var static_allocator: StaticAllocator = .init(gpa);
    defer static_allocator.deinit();

    const static = static_allocator.allocator();
    var held = try report_init(static, .gitlab);
    defer held.deinit(static);

    var out: Terminal = try .init(static, &.{
        .buffer_bytes_max = out_bytes_max,
        .target = .{ .file = .{ .handle = output_file, .io = io } },
    });

    defer out.deinit(static);

    static_allocator.transition_from_init_to_static();
    held.begin(&out);

    const rows: CustomRows = .{ .files = &files, .items = &items };

    held.render_file(CustomRows, &out, &rows);
    held.end(&out, &registry);
    out.flush();
    static_allocator.transition_from_static_to_deinit();

    try std.testing.expect(!out.is_failed());

    const written = try temporary.dir.readFileAlloc(
        io,
        "gitlab.json",
        gpa,
        .limited(out_bytes_max),
    );

    defer gpa.free(written);

    var document: TestDocument = undefined;

    try document.parse(written);

    var iterator = document.items(document.root());
    const entry = iterator.next().?;
    const path = document.member(document.member(entry, "location").?, "path").?;

    try std.testing.expect(document.text_is(path, "sub/file.py"));
}

test "junit strips xml forbidden control characters from paths and messages" {
    const gpa = std.testing.allocator;
    const source = "def f(x):\n    return f(x)\n";

    var files = [_]CustomFile{
        try CustomFile.init(gpa, &.{ .path = "a\x01b\x08c.py", .source = source }),
    };

    defer custom_files_deinit(gpa, &files);

    const items = [_]CustomRow{.{
        .code = "TS001",
        .file = 0,
        .message = "bad\x01msg\x0bhere\tkept",
        .rule = "no-recursion",
        .span = .{ .length = 1, .offset = 21 },
    }};

    const rows: CustomRows = .{ .files = &files, .items = &items };
    const text = try rendered_rows(gpa, .junit, CustomRows, &rows);
    defer gpa.free(text);

    try std.testing.expect(std.mem.find(u8, text, "name=\"abc.py\"") != null);
    try std.testing.expect(std.mem.find(u8, text, "classname=\"abc.py\"") != null);
    try std.testing.expect(std.mem.find(u8, text, "message=\"badmsghere\tkept\"") != null);

    for (text) |byte| {
        if (byte >= 0x20) continue;

        try std.testing.expect(byte == '\t' or byte == '\n' or byte == '\r');
    }
}

test "fixable mark follows applicability and unsafe fixes across text formats" {
    const gpa = std.testing.allocator;
    const source = "x = 1\n";
    const span: Span = .{ .length = 1, .offset = 0 };
    var files = [_]CustomFile{try CustomFile.init(gpa, &.{ .path = "q.py", .source = source })};
    defer custom_files_deinit(gpa, &files);

    const items = [_]CustomRow{
        .{
            .applicability = .safe,
            .code = "TS055",
            .edit_replacement = "y",
            .edit_span = span,
            .message = "safe fix",
            .rule = "safe-rule",
            .span = span,
        },
        .{
            .applicability = .unsafe,
            .code = "TS009",
            .edit_replacement = "y",
            .edit_span = span,
            .message = "unsafe fix",
            .rule = "unsafe-rule",
            .span = span,
        },
        .{
            .applicability = .display_only,
            .code = "TS015",
            .edit_replacement = "y",
            .edit_span = span,
            .message = "display only fix",
            .rule = "display-rule",
            .span = span,
        },
        .{
            .code = "TS001",
            .message = "no fix",
            .rule = "unfixable-rule",
            .span = span,
        },
    };

    const rows: CustomRows = .{ .files = &files, .items = &items };
    const text_formats = [_]Format{ .concise, .full, .grouped };

    for (text_formats) |format| {
        const safe_only = try rendered_custom(
            gpa,
            .{ .format = format, .tool = tool, .unsafe_fixes = false },
            &.{rows},
        );

        defer gpa.free(safe_only);

        try std.testing.expect(std.mem.find(u8, safe_only, "TS055 [*] safe fix") != null);
        try std.testing.expect(std.mem.find(u8, safe_only, "TS009 unsafe fix") != null);
        try std.testing.expect(std.mem.find(u8, safe_only, "TS009 [*]") == null);
        try std.testing.expect(std.mem.find(u8, safe_only, "TS015 display only fix") != null);
        try std.testing.expect(std.mem.find(u8, safe_only, "TS015 [*]") == null);
        try std.testing.expect(std.mem.find(u8, safe_only, "TS001 no fix") != null);

        if (format == .full) {
            try std.testing.expect(std.mem.find(u8, safe_only, "= help: replace") != null);
            try std.testing.expect(std.mem.find(
                u8,
                safe_only,
                "= note: This is an unsafe fix and may change runtime behavior",
            ) != null);
            try std.testing.expect(std.mem.find(
                u8,
                safe_only,
                "= note: This fix is shown for reference and is never applied",
            ) != null);
        }

        const with_unsafe = try rendered_custom(
            gpa,
            .{ .format = format, .tool = tool, .unsafe_fixes = true },
            &.{rows},
        );

        defer gpa.free(with_unsafe);

        try std.testing.expect(std.mem.find(u8, with_unsafe, "TS055 [*] safe fix") != null);
        try std.testing.expect(std.mem.find(u8, with_unsafe, "TS009 [*] unsafe fix") != null);
        try std.testing.expect(std.mem.find(u8, with_unsafe, "TS015 display only fix") != null);
        try std.testing.expect(std.mem.find(u8, with_unsafe, "TS015 [*]") == null);
        try std.testing.expect(std.mem.find(u8, with_unsafe, "TS001 no fix") != null);
    }
}

test "non utf8 paths render lossily with U+FFFD in every report format" {
    const gpa = std.testing.allocator;
    const source = "x = lambda: 1\n";
    const span: Span = .{ .length = 6, .offset = 4 };
    const lossy_bad = "bad\xef\xbf\xbd.py";
    const lossy_other = "other\xef\xbf\xbd.py";

    var files = [_]CustomFile{
        try CustomFile.init(gpa, &.{ .path = "bad\xff.py", .source = source }),
        try CustomFile.init(gpa, &.{ .path = "other\xff.py", .source = source }),
    };

    defer custom_files_deinit(gpa, &files);

    const items = [_]CustomRow{
        .{
            .code = "TS015",
            .file = 0,
            .message = "no lambda",
            .rule = "no-lambda",
            .span = span,
        },
        .{
            .code = "TS015",
            .file = 1,
            .message = "no lambda",
            .rule = "no-lambda",
            .span = span,
        },
    };

    const rows: CustomRows = .{ .files = &files, .items = &items };

    for (formats) |format| {
        const text = try rendered_custom(gpa, .{ .format = format, .tool = tool }, &.{rows});
        defer gpa.free(text);

        try std.testing.expect(std.unicode.utf8ValidateSlice(text));
        try std.testing.expect(std.mem.find(u8, text, "<unknown>") == null);
    }

    const concise = try rendered_custom(gpa, .{ .format = .concise, .tool = tool }, &.{rows});
    defer gpa.free(concise);

    try std.testing.expectEqualStrings(
        "bad\xef\xbf\xbd.py:1:5: warning TS015 no lambda\n" ++
            "other\xef\xbf\xbd.py:1:5: warning TS015 no lambda\n",
        concise,
    );

    const junit = try rendered_custom(gpa, .{ .format = .junit, .tool = tool }, &.{rows});
    defer gpa.free(junit);

    try std.testing.expect(std.mem.find(u8, junit, "name=\"bad\xef\xbf\xbd.py\"") != null);
    try std.testing.expect(std.mem.find(u8, junit, "classname=\"bad\xef\xbf\xbd.py\"") != null);
    try std.testing.expect(std.mem.find(u8, junit, "name=\"other\xef\xbf\xbd.py\"") != null);

    try expect_lossy_json_and_rdjson(gpa, &rows, &.{
        .lossy_bad = lossy_bad,
        .lossy_other = lossy_other,
    });

    try expect_lossy_gitlab_and_sarif(gpa, &rows, &.{
        .lossy_bad = lossy_bad,
        .lossy_other = lossy_other,
    });

    try expect_lossy_gitlab_working_directory(gpa, span, &.{
        .lossy_bad = lossy_bad,
        .source = source,
    });
}

fn expect_lossy_gitlab_working_directory(
    gpa: std.mem.Allocator,
    span: Span,
    pair: *const struct { lossy_bad: []const u8, source: []const u8 },
) !void {
    assert(pair.source.len > 0);
    assert(pair.lossy_bad.len > 0);

    var files = [_]CustomFile{
        try CustomFile.init(gpa, &.{ .path = "/repo\xff/bad\xff.py", .source = pair.source }),
    };

    defer custom_files_deinit(gpa, &files);

    const items = [_]CustomRow{.{
        .code = "TS015",
        .file = 0,
        .message = "no lambda",
        .rule = "no-lambda",
        .span = span,
    }};

    const options: Report.Options = .{
        .format = .gitlab,
        .tool = tool,
        .working_directory = "/repo\xff",
    };

    const rows: CustomRows = .{ .files = &files, .items = &items };
    const gitlab = try rendered_custom(gpa, options, &.{rows});
    defer gpa.free(gitlab);

    var document: TestDocument = undefined;

    try document.parse(gitlab);

    var items_iterator = document.items(document.root());
    const entry = items_iterator.next().?;
    const location = document.member(entry, "location").?;

    try std.testing.expect(document.text_is(document.member(location, "path").?, pair.lossy_bad));
}

fn expect_lossy_json_and_rdjson(
    gpa: std.mem.Allocator,
    rows: *const CustomRows,
    options: *const struct { lossy_bad: []const u8, lossy_other: []const u8 },
) !void {
    assert(options.lossy_bad.len > 0);
    assert(options.lossy_other.len > 0);

    const json_text = try rendered_custom(gpa, .{ .format = .json, .tool = tool }, &.{rows.*});
    defer gpa.free(json_text);

    var document: TestDocument = undefined;

    try document.parse(json_text);

    var json_items = document.items(document.root());
    const json_first = json_items.next().?;
    const json_second = json_items.next().?;

    try std.testing.expect(
        document.text_is(document.member(json_first, "file").?, options.lossy_bad),
    );

    try std.testing.expect(
        document.text_is(document.member(json_second, "file").?, options.lossy_other),
    );

    const rdjson = try rendered_custom(gpa, .{ .format = .rdjson, .tool = tool }, &.{rows.*});
    defer gpa.free(rdjson);

    try document.parse(rdjson);

    var review_items = document.items(document.member(document.root(), "diagnostics").?);
    const review_first = review_items.next().?;

    try std.testing.expect(document.text_is(
        document.member(document.member(review_first, "location").?, "path").?,
        options.lossy_bad,
    ));
}

fn expect_lossy_gitlab_and_sarif(
    gpa: std.mem.Allocator,
    rows: *const CustomRows,
    options: *const struct { lossy_bad: []const u8, lossy_other: []const u8 },
) !void {
    assert(options.lossy_bad.len > 0);
    assert(options.lossy_other.len > 0);

    var document: TestDocument = undefined;
    const gitlab = try rendered_custom(gpa, .{ .format = .gitlab, .tool = tool }, &.{rows.*});
    defer gpa.free(gitlab);

    try document.parse(gitlab);

    var gitlab_items = document.items(document.root());
    const gitlab_first = gitlab_items.next().?;
    const gitlab_second = gitlab_items.next().?;

    try std.testing.expect(document.text_is(
        document.member(document.member(gitlab_first, "location").?, "path").?,
        options.lossy_bad,
    ));

    try std.testing.expect(document.text_is(
        document.member(document.member(gitlab_second, "location").?, "path").?,
        options.lossy_other,
    ));

    const fingerprint_first = document.text_of(document.member(gitlab_first, "fingerprint").?).?;
    const fingerprint_second = document.text_of(document.member(gitlab_second, "fingerprint").?).?;

    try std.testing.expect(!std.mem.eql(u8, fingerprint_first, fingerprint_second));

    const sarif = try rendered_custom(gpa, .{ .format = .sarif, .tool = tool }, &.{rows.*});
    defer gpa.free(sarif);

    try document.parse(sarif);

    var runs = document.items(document.member(document.root(), "runs").?);
    var results = document.items(document.member(runs.next().?, "results").?);
    var locations = document.items(document.member(results.next().?, "locations").?);
    const physical = document.member(locations.next().?, "physicalLocation").?;
    const artifact = document.member(physical, "artifactLocation").?;

    try std.testing.expect(document.text_is(
        document.member(artifact, "uri").?,
        "bad%EF%BF%BD.py",
    ));
}

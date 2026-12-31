const std = @import("std");
const assert = std.debug.assert;
const json = @import("json");
const parts = @import("parts.zig");
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Position = Report.Position;
const Registry = @import("../rule.zig").Registry;
const Report = @import("report.zig");
const Rule = @import("../rule.zig").Rule;
const Terminal = @import("../../cli.zig").Terminal;
const Tool = Report.Tool;
pub const Error = json.Writer.CapacityError || std.Io.Writer.Error;
const rows_max: u32 = 1 << 24;

const compact: json.Writer.Options = .{
    .indent = 2,
    .layout = .compact,
    .non_finite = .refused,
    .notation = .ecmascript,
    .utf8 = .checked,
};

const pretty: json.Writer.Options = .{
    .indent = 2,
    .layout = .pretty,
    .non_finite = .refused,
    .notation = .ecmascript,
    .utf8 = .checked,
};

fn document_open(out: *Terminal, report: *Report, options: json.Writer.Options) *json.Writer {
    assert(out.capacity() > 0);
    assert(options.indent >= 1);

    report.sink = .init(out, &.{});
    report.json = .init(&report.sink.writer, options);

    return &report.json;
}

fn document_resume(out: *Terminal, report: *Report) *json.Writer {
    assert(out.capacity() > 0);
    assert(report.sink.writer.buffer.len == 0);

    report.sink.terminal = out;

    return &report.json;
}

pub fn array_begin(out: *Terminal, report: *Report) Error!void {
    assert(report.streamed == 0);

    const writer = document_open(out, report, pretty);

    try writer.array_begin();
}

pub fn array_end(out: *Terminal, report: *Report) Error!void {
    assert(out.capacity() > 0);

    const writer = document_resume(out, report);

    try writer.array_end();

    writer.finish();
}

pub fn gitlab_file(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
) Error!void {
    const writer = document_resume(out, report);

    assert(rows.count() <= rows_max);
    assert(report.fingerprints.capacity() > 0);

    for (0..rows.count()) |index| {
        try write_gitlab_entry(Rows, writer, report, rows, @intCast(index));
    }
}

pub fn json_file(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
    tool: *const Tool,
) Error!void {
    const writer = document_resume(out, report);

    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        try write_json_entry(Rows, writer, report, rows, tool, @intCast(index));
    }
}

pub fn rdjson_begin(out: *Terminal, report: *Report) Error!void {
    assert(report.streamed == 0);

    const writer = document_open(out, report, pretty);

    try writer.object_begin();
    try writer.key("diagnostics");
    try writer.array_begin();
}

pub fn rdjson_end(out: *Terminal, report: *Report, tool: *const Tool) Error!void {
    assert(tool.name.len > 0);

    const writer = document_resume(out, report);

    try writer.array_end();
    try writer.key("severity");
    try writer.string("WARNING");
    try writer.key("source");
    try writer.object_begin();
    try writer.key("name");
    try writer.string(tool.name);
    try writer.key("url");
    try writer.string(tool.information_uri);
    try writer.object_end();
    try writer.object_end();

    writer.finish();
}

pub fn rdjson_file(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
    tool: *const Tool,
) Error!void {
    const writer = document_resume(out, report);

    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        try write_rdjson_entry(Rows, writer, report, rows, tool, @intCast(index));
    }
}

pub fn render_json_lines(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
    tool: *const Tool,
) Error!void {
    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        const writer = document_open(out, report, compact);

        try write_json_entry(Rows, writer, report, rows, tool, @intCast(index));

        writer.finish();
        out.push("\n");
    }
}

pub fn sarif_begin(out: *Terminal, report: *Report) Error!void {
    assert(report.streamed == 0);

    const writer = document_open(out, report, pretty);

    try writer.object_begin();
    try writer.key("$schema");
    try writer.string(parts.schema_sarif);
    try writer.key("runs");
    try writer.array_begin();
    try writer.object_begin();
    try writer.key("columnKind");
    try writer.string("unicodeCodePoints");
    try writer.key("results");
    try writer.array_begin();
}

pub fn sarif_end(
    out: *Terminal,
    report: *Report,
    rules: *const Registry,
    tool: *const Tool,
) Error!void {
    assert(tool.name.len > 0);

    const writer = document_resume(out, report);

    try writer.array_end();
    try writer.key("tool");
    try writer.object_begin();
    try writer.key("driver");
    try writer.object_begin();
    try writer.key("informationUri");
    try writer.string(tool.information_uri);
    try writer.key("name");
    try writer.string(tool.name);
    try writer.key("rules");
    try writer.array_begin();

    for (rules.slice()) |*held| try sarif_rule(writer, &report.url, held, tool);

    try writer.array_end();
    try writer.key("version");
    try writer.string(tool.version);
    try writer.object_end();
    try writer.object_end();
    try writer.object_end();
    try writer.array_end();
    try writer.key("version");
    try writer.string("2.1.0");
    try writer.object_end();

    writer.finish();
}

fn sarif_rule(writer: *json.Writer, url: *Buffer, rule: *const Rule, tool: *const Tool) Error!void {
    assert(url.capacity() > 0);
    assert(rule.code.len > 0);

    const help = parts.url_of(url, tool, &.{ .code = rule.code, .rule = rule.name });

    try writer.object_begin();

    if (help) |held| {
        try writer.key("helpUri");
        try writer.string(held);
    }

    try writer.key("id");
    try writer.string(rule.code);
    try writer.key("name");
    try writer.string(rule.name);
    try writer.key("shortDescription");
    try writer.object_begin();
    try writer.key("text");
    try writer.string(rule.summary);
    try writer.object_end();
    try writer.object_end();
}

fn url_value(
    writer: *json.Writer,
    url: *Buffer,
    tool: *const Tool,
    identity: *const parts.RuleIdentity,
) Error!void {
    assert(identity.code.len > 0);
    assert(url.capacity() > 0);
    assert(identity.rule.len <= std.math.maxInt(u32));

    const held = parts.url_of(url, tool, identity) orelse return writer.null_value();

    try writer.string(held);
}

pub fn sarif_file(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
) Error!void {
    const writer = document_resume(out, report);

    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        try write_sarif_result(Rows, writer, report, rows, @intCast(index));
    }
}

pub fn statistics_json(out: *Terminal, report: *Report, tool: *const Tool) Error!void {
    assert(tool.name.len > 0);
    assert(!report.tally.empty());

    const writer = document_open(out, report, pretty);

    try writer.array_begin();

    for (report.tally.const_slice()) |held| {
        try writer.object_begin();
        try writer.key("code");
        try writer.string(held.code);
        try writer.key("count");
        try writer.integer(held.count);
        try writer.key("fixable");
        try writer.boolean(held.fixable_count == held.count);
        try writer.key("fixable_count");
        try writer.integer(held.fixable_count);
        try writer.key("name");
        try writer.string(held.rule);
        try writer.key("url");
        try url_value(writer, &report.url, tool, &.{ .code = held.code, .rule = held.rule });
        try writer.object_end();
    }

    try writer.array_end();

    writer.finish();
    out.push("\n");
}

fn write_gitlab_entry(
    comptime Rows: type,
    writer: *json.Writer,
    report: *Report,
    rows: *const Rows,
    index: u32,
) Error!void {
    assert(index < rows.count());
    assert(report.fingerprints.capacity() > 0);

    const row = rows.row(index);
    const text = rows.text(row.file);
    const shown = parts.shown_path(&report.path, text);
    const working_directory = report.working_directory.const_slice();

    const path = parts.gitlab_path_into(&report.window, &.{
        .path = shown,
        .working_directory = working_directory,
    }) catch |err| switch (err) {
        error.Overflow => shown,
    };

    const first = parts.line_first_trimmed(text, row.span);

    const base = parts.fingerprint_of(&.{
        .code = row.code,
        .path = path,
        .text = first,
    });

    const fingerprint = report.fingerprints.unique(base);

    report.url.clear();
    report.url.print("{x:0>16}", .{fingerprint}) catch unreachable;

    try writer.object_begin();
    try writer.key("check_name");
    try writer.string(row.code);
    try writer.key("description");
    try writer.string(row.message);
    try writer.key("fingerprint");
    try writer.string(report.url.const_slice());
    try writer.key("location");
    try writer.object_begin();
    try writer.key("lines");
    try writer.object_begin();
    try writer.key("begin");

    const location = parts.position_of(text, row.span.offset);

    try writer.integer(location.line);
    try writer.object_end();
    try writer.key("path");
    try writer.string(path);
    try writer.object_end();
    try writer.key("severity");
    try writer.string(row.severity.gitlab_severity());
    try writer.object_end();
}

fn write_json_entry(
    comptime Rows: type,
    writer: *json.Writer,
    report: *Report,
    rows: *const Rows,
    tool: *const Tool,
    index: u32,
) Error!void {
    assert(index < rows.count());

    const row = rows.row(index);
    const text = rows.text(row.file);
    const start = parts.position_of(text, row.span.offset);
    const end = parts.position_of(text, row.span.end());

    assert(start.line <= end.line);

    try writer.object_begin();
    try writer.key("code");
    try writer.string(row.code);
    try writer.key("column");
    try writer.integer(start.column);
    try writer.key("end_column");
    try writer.integer(end.column);
    try writer.key("end_line");
    try writer.integer(end.line);
    try writer.key("file");
    try writer.string(parts.shown_path(&report.path, text));
    try writer.key("fixable");
    try writer.boolean(row.fix != null);
    try writer.key("line");
    try writer.integer(start.line);
    try writer.key("message");
    try writer.string(row.message);
    try writer.key("related");
    try writer.array_begin();
    try write_json_related(Rows, writer, &report.path, rows, index);
    try writer.array_end();
    try writer.key("rule");
    try writer.string(row.rule);
    try writer.key("severity");
    try writer.string(row.severity.name());
    try writer.key("url");
    try url_value(writer, &report.url, tool, &.{ .code = row.code, .rule = row.rule });
    try writer.object_end();
}

fn write_json_related(
    comptime Rows: type,
    writer: *json.Writer,
    path_buffer: *Buffer,
    rows: *const Rows,
    index: u32,
) Error!void {
    assert(index < rows.count());

    for (0..rows.related_count(index)) |at| {
        const related = rows.related(.{ .at = @intCast(at), .index = index });
        const held = rows.text(related.file);
        const location = parts.position_of(held, related.span.offset);

        try writer.object_begin();
        try writer.key("column");
        try writer.integer(location.column);
        try writer.key("file");
        try writer.string(parts.shown_path(path_buffer, held));
        try writer.key("line");
        try writer.integer(location.line);
        try writer.key("message");
        try writer.string(related.message);
        try writer.object_end();
    }
}

fn write_range(writer: *json.Writer, range: parts.Range) Error!void {
    assert(range.start.line > 0);
    assert(range.end.line >= range.start.line);

    try writer.object_begin();
    try writer.key("end");
    try writer.object_begin();
    try writer.key("column");
    try writer.integer(range.end.column);
    try writer.key("line");
    try writer.integer(range.end.line);
    try writer.object_end();
    try writer.key("start");
    try writer.object_begin();
    try writer.key("column");
    try writer.integer(range.start.column);
    try writer.key("line");
    try writer.integer(range.start.line);
    try writer.object_end();
    try writer.object_end();
}

fn write_rdjson_entry(
    comptime Rows: type,
    writer: *json.Writer,
    report: *Report,
    rows: *const Rows,
    tool: *const Tool,
    index: u32,
) Error!void {
    assert(index < rows.count());

    const row = rows.row(index);
    const text = rows.text(row.file);
    const start = parts.position_bytes_of(text, row.span.offset);
    const end = parts.position_bytes_of(text, row.span.end());

    assert(start.line <= end.line);

    try writer.object_begin();
    try writer.key("code");
    try writer.object_begin();

    if (parts.url_of(&report.url, tool, &.{ .code = row.code, .rule = row.rule })) |held| {
        try writer.key("url");
        try writer.string(held);
    }

    try writer.key("value");
    try writer.string(row.code);
    try writer.object_end();
    try writer.key("location");
    try writer.object_begin();
    try writer.key("path");
    try writer.string(parts.shown_path(&report.path, text));
    try writer.key("range");
    try write_range(writer, .{ .end = end, .start = start });
    try writer.object_end();
    try writer.key("message");
    try writer.string(row.message);
    try writer.key("severity");
    try writer.string(row.severity.rdjson_severity());
    try writer.key("suggestions");
    try writer.array_begin();

    if (row.fix != null) {
        for (0..rows.edit_count(index)) |at| {
            const edit = rows.edit(.{ .at = @intCast(at), .index = index });

            try writer.object_begin();
            try writer.key("range");

            try write_range(writer, .{
                .end = parts.position_bytes_of(text, edit.span.end()),
                .start = parts.position_bytes_of(text, edit.span.offset),
            });

            try writer.key("text");
            try writer.string(edit.replacement);
            try writer.object_end();
        }
    }

    try writer.array_end();
    try writer.object_end();
}

fn write_sarif_result(
    comptime Rows: type,
    writer: *json.Writer,
    report: *Report,
    rows: *const Rows,
    index: u32,
) Error!void {
    assert(index < rows.count());
    assert(report.window.capacity() > 0);

    const row = rows.row(index);
    const text = rows.text(row.file);
    const start = parts.position_of(text, row.span.offset);
    const end = parts.position_of(text, row.span.end());

    assert(start.line <= end.line);

    try writer.object_begin();
    try writer.key("level");
    try writer.string(row.severity.sarif_level());
    try writer.key("locations");
    try writer.array_begin();
    try writer.object_begin();
    try writer.key("physicalLocation");
    try writer.object_begin();
    try writer.key("artifactLocation");
    try writer.object_begin();
    try writer.key("uri");

    const shown = parts.shown_path(&report.path, text);

    const uri = parts.sarif_uri_into(&report.window, shown) catch |err| switch (err) {
        error.Overflow => shown,
    };

    try writer.string(uri);
    try writer.object_end();
    try writer.key("region");
    try writer.object_begin();
    try writer.key("endColumn");
    try writer.integer(end.column);
    try writer.key("endLine");
    try writer.integer(end.line);
    try writer.key("startColumn");
    try writer.integer(start.column);
    try writer.key("startLine");
    try writer.integer(start.line);
    try writer.object_end();
    try writer.object_end();
    try writer.object_end();
    try writer.array_end();
    try writer.key("message");
    try writer.object_begin();
    try writer.key("text");
    try writer.string(row.message);
    try writer.object_end();
    try writer.key("ruleId");
    try writer.string(row.code);
    try writer.object_end();
}

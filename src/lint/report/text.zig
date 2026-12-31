const std = @import("std");
const assert = std.debug.assert;
const parts = @import("parts.zig");
const scan = @import("../../text.zig").scan;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Diff = @import("../../cli.zig").Diff;
const FileID = @import("../../stdx.zig").file_id.FileID;
const Position = Report.Position;
const Report = @import("report.zig");
const Row = Report.Row;
const Span = @import("../../stdx.zig").bounded.Span;
const Terminal = @import("../../cli.zig").Terminal;
const Text = Report.Text;
const Tool = Report.Tool;

const GithubEscape = enum {
    data,
    property,
};

const TestBand = struct {
    expected: []const u8,
    number: u32,
    range: parts.Range,
    text: []const u8,
};

const XMLStep = struct {
    advance: usize,
    replacement: ?[]const u8,
};

const characters_max: u32 = 1 << 20;
const rows_max: u32 = 1 << 24;
const test_out_bytes_max: u32 = 1 << 14;

comptime {
    assert(characters_max * parts.tab_width_columns <= parts.columns_max);
}

fn display_width_columns(text: []const u8, column: u32) u32 {
    const wanted = column -| 1;
    var width_columns: u32 = 0;
    var character_index: u32 = 0;

    assert(text.len <= characters_max);

    for (text) |byte| {
        if (is_continuation(byte)) continue;
        if (character_index >= wanted) break;

        width_columns += if (byte == '\t') parts.tab_width_columns else 1;
        character_index += 1;
    }

    assert(character_index <= wanted);
    assert(width_columns >= character_index);

    return width_columns;
}

fn is_continuation(byte: u8) bool {
    return byte & 0xc0 == 0x80;
}

fn character_count(text: []const u8) u32 {
    var count: u32 = 0;

    assert(text.len <= characters_max);

    for (text) |byte| {
        if (!is_continuation(byte)) count += 1;
    }

    assert(count <= text.len);

    return count;
}

fn write_caret_band(out: *Terminal, text: []const u8, number: u32, range: parts.Range) void {
    assert(text.len <= std.math.maxInt(u32));
    assert(number < std.math.maxInt(u32));
    assert(range.start.line > 0);
    assert(range.start.line <= range.end.line);

    const last = character_count(text) +| 1;
    const from = if (number == range.start.line) range.start.column else 1;
    const to = if (number == range.end.line) range.end.column else last;
    const lead = display_width_columns(text, from);
    const span = @max(display_width_columns(text, to) -| lead, 1);

    assert(span > 0);
    assert(lead <= parts.columns_max);

    parts.push_spaces(out, lead);

    for (0..parts.columns_max) |index| {
        if (index >= span) break;

        out.push("^");
    }
}

fn write_escaped_azure(out: *Terminal, text: []const u8) void {
    assert(out.capacity() > 0);
    assert(text.len <= characters_max);

    var run_start: usize = 0;

    for (text, 0..) |byte, index| {
        const escaped: []const u8 = switch (byte) {
            '%' => "%AZP25",
            '\r' => "%0D",
            '\n' => "%0A",
            ']' => "%5D",
            ';' => "%3B",
            else => continue,
        };

        out.push(text[run_start..index]);
        out.push(escaped);
        run_start = index + 1;
    }

    assert(run_start <= text.len);

    out.push(text[run_start..]);
}

fn write_escaped_github(out: *Terminal, message: []const u8) void {
    assert(out.capacity() > 0);
    assert(message.len <= characters_max);

    write_escaped_github_as(out, message, .data);
}

fn write_escaped_github_property(out: *Terminal, value: []const u8) void {
    assert(out.capacity() > 0);
    assert(value.len <= characters_max);

    write_escaped_github_as(out, value, .property);
}

fn write_escaped_github_as(out: *Terminal, text: []const u8, kind: GithubEscape) void {
    assert(out.capacity() > 0);
    assert(text.len <= characters_max);

    var run_start: usize = 0;

    for (text, 0..) |byte, index| {
        const escaped: []const u8 = switch (byte) {
            '%' => "%25",
            '\r' => "%0D",
            '\n' => "%0A",
            ':' => if (kind == .property) "%3A" else continue,
            ',' => if (kind == .property) "%2C" else continue,
            else => continue,
        };

        out.push(text[run_start..index]);
        out.push(escaped);
        run_start = index + 1;
    }

    assert(run_start <= text.len);

    out.push(text[run_start..]);
}

fn xml_step(text: []const u8, index: usize) XMLStep {
    assert(index < text.len);
    assert(text.len <= characters_max);

    const byte = text[index];

    if (byte < 0x80) {
        return switch (byte) {
            '&' => .{ .advance = 1, .replacement = "&amp;" },
            '<' => .{ .advance = 1, .replacement = "&lt;" },
            '>' => .{ .advance = 1, .replacement = "&gt;" },
            '"' => .{ .advance = 1, .replacement = "&quot;" },
            0x00...0x08, 0x0b...0x0c, 0x0e...0x1f => .{ .advance = 1, .replacement = "" },
            else => .{ .advance = 1, .replacement = null },
        };
    }

    const length = std.unicode.utf8ByteSequenceLength(byte) catch {
        return .{ .advance = 1, .replacement = "\xef\xbf\xbd" };
    };

    if (length > text.len - index) return .{ .advance = 1, .replacement = "\xef\xbf\xbd" };

    const codepoint = std.unicode.utf8Decode(text[index .. index + length]) catch {
        return .{ .advance = 1, .replacement = "\xef\xbf\xbd" };
    };

    return switch (codepoint) {
        0xfffe, 0xffff => .{ .advance = length, .replacement = "" },
        else => .{ .advance = length, .replacement = null },
    };
}

fn write_escaped_xml(out: *Terminal, text: []const u8) void {
    var run_start: usize = 0;
    var index: usize = 0;

    assert(text.len <= characters_max);

    for (0..text.len) |_| {
        if (index >= text.len) break;

        const step = xml_step(text, index);

        assert(step.advance > 0);
        assert(step.advance <= text.len - index);

        if (step.replacement) |escaped| {
            out.push(text[run_start..index]);
            out.push(escaped);
            run_start = index + step.advance;
        }

        index += step.advance;
    }

    assert(index == text.len);
    assert(run_start <= text.len);

    out.push(text[run_start..]);
}

fn write_expanded(out: *Terminal, text: []const u8) void {
    var run_start: usize = 0;

    assert(text.len <= characters_max);

    for (text, 0..) |byte, index| {
        if (byte != '\t') continue;

        out.push(text[run_start..index]);
        parts.push_spaces(out, parts.tab_width_columns);
        run_start = index + 1;
    }

    assert(run_start <= text.len);

    out.push(text[run_start..]);
}

fn write_snippet(out: *Terminal, text: Text, span: Span, range: parts.Range) u32 {
    assert(span.length <= std.math.maxInt(u32) - span.offset);
    assert(text.lines.line_start(text.lines.count() - 1) <= text.source.len);
    assert(range.start.line > 0);
    assert(range.start.line <= range.end.line);

    const length: u32 = @intCast(@min(text.source.len, std.math.maxInt(u32)));
    const first = text.lines.line_of(@min(span.offset, length));
    var last = text.lines.line_of(@min(span.end(), length));

    if (last > first) {
        if (text.lines.line_start(last) == span.end()) last -= 1;
    }

    const shown_last = @min(last, (first + parts.snippet_line_count_max) -| 1);
    const gutter = scan.decimal_width(shown_last +| 1);

    assert(shown_last >= first);
    assert(gutter > 0);

    parts.push_spaces(out, gutter);
    out.push(" |\n");

    for (first..shown_last + 1) |line_index| {
        const line: u32 = @intCast(line_index);
        const held = parts.line_text(text, line);
        const number = line +| 1;

        parts.push_spaces(out, gutter - scan.decimal_width(number));
        out.push_format("{d} | ", .{number});
        write_expanded(out, held);
        out.push("\n");

        if (number != range.start.line) {
            if (number != range.end.line) continue;
        }

        parts.push_spaces(out, gutter);
        out.push(" | ");
        write_caret_band(out, held, number, range);
        out.push("\n");
    }

    if (last > shown_last) {
        parts.push_spaces(out, gutter);
        out.push(" | ...\n");
    }

    parts.push_spaces(out, gutter);
    out.push(" |\n");

    return gutter;
}

fn grouped_width(comptime Rows: type, rows: *const Rows, row_first: u32) u32 {
    assert(row_first < rows.count());

    const file = rows.row(row_first).file;
    var width_columns: u32 = 1;

    for (row_first..rows.count()) |index| {
        const row = rows.row(@intCast(index));
        if (row.file != file) break;

        const location = parts.position_of(rows.text(row.file), row.span.offset);

        width_columns = @max(width_columns, location_width(location));
    }

    assert(width_columns >= 1);

    return width_columns;
}

fn location_width(location: Position) u32 {
    assert(location.line > 0);
    assert(location.column > 0);

    const result = scan.decimal_width(location.line) + scan.decimal_width(location.column) + 1;

    assert(result >= 3);

    return result;
}

pub fn junit_close(out: *Terminal) void {
    assert(out.capacity() > 0);

    out.push("</testsuites>\n");
}

pub fn junit_file(comptime Rows: type, report: *Report, rows: *const Rows) void {
    assert(report.body.capacity() > 0);

    const streamed_before = report.streamed;

    junit_suites(Rows, &report.body, &report.path, rows);
    report.streamed +|= rows.count();

    assert(report.streamed >= streamed_before);
}

pub fn junit_open(out: *Terminal, count: u32, tool: *const Tool) void {
    assert(tool.name.len > 0);
    assert(count < std.math.maxInt(u32));

    out.push("<?xml version=\"1.0\" encoding=\"UTF-8\"?>\n");

    out.push_line(
        "<testsuites name=\"{s}\" tests=\"{d}\" failures=\"{d}\">",
        .{ tool.name, count, count },
    );
}

fn junit_suites(
    comptime Rows: type,
    out: *Terminal,
    path_buffer: *Buffer,
    rows: *const Rows,
) void {
    assert(out.capacity() > 0);

    var current: ?FileID = null;

    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        const file = rows.row(@intCast(index)).file;

        if (current) |held| {
            if (held == file) continue;
        }

        if (junit_seen(Rows, rows, file, @intCast(index))) continue;

        current = file;

        write_testsuite(Rows, out, path_buffer, rows, file);
    }
}

fn junit_seen(comptime Rows: type, rows: *const Rows, file: FileID, index: u32) bool {
    assert(index < rows.count());
    assert(@backingInt(file) != std.math.maxInt(u32));

    for (0..index) |earlier| {
        if (rows.row(@intCast(earlier)).file == file) return true;
    }

    return false;
}

pub fn render_azure(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
) void {
    assert(out.capacity() > 0);
    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        const row = rows.row(@intCast(index));
        const text = rows.text(row.file);
        const path = parts.shown_path(&report.path, text);
        const location = parts.position_of(text, row.span.offset);
        const level = row.severity.azure_kind();

        out.push_format("##vso[task.logissue type={s};sourcepath=", .{level});
        write_escaped_azure(out, path);

        out.push_format(
            ";linenumber={d};columnnumber={d};code=",
            .{ location.line, location.column },
        );

        write_escaped_azure(out, row.code);
        out.push(";]");
        write_escaped_azure(out, scan.utf8_or(&.{ .bytes = row.message, .fallback = "" }));
        out.push("\n");
    }
}

pub fn render_concise(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
    tool: *const Tool,
) void {
    assert(tool.name.len > 0);
    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        const row = rows.row(@intCast(index));

        write_headline(Rows, out, report, rows, tool, &row);
        write_related(Rows, out, &report.path, rows, @intCast(index));
    }
}

pub fn render_full(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
    tool: *const Tool,
) void {
    assert(tool.name.len > 0);
    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        const row = rows.row(@intCast(index));
        const text = rows.text(row.file);

        write_headline(Rows, out, report, rows, tool, &row);

        const range: parts.Range = .{
            .end = parts.position_of(text, row.span.end()),
            .start = parts.position_of(text, row.span.offset),
        };

        const gutter = write_snippet(out, text, row.span, range);

        assert(gutter > 0);

        if (row.fix) |fix| {
            parts.push_spaces(out, gutter);
            out.push(" = help: ");
            out.push(scan.utf8_or(&.{ .bytes = fix.title, .fallback = "" }));
            out.push("\n");
            write_fix_diff(Rows, out, report, rows, @intCast(index), text);

            if (fix.applicability.fix_note()) |note| {
                parts.push_spaces(out, gutter);
                out.push_line(" = note: {s}", .{note});
            }
        }

        write_related(Rows, out, &report.path, rows, @intCast(index));
        out.push("\n");
    }
}

pub fn render_github(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
) void {
    assert(out.capacity() > 0);
    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        const row = rows.row(@intCast(index));
        const text = rows.text(row.file);
        const path = parts.shown_path(&report.path, text);
        const location = parts.position_of(text, row.span.offset);
        const level = row.severity.github_level();

        out.push_format("::{s} file=", .{level});
        write_escaped_github_property(out, path);
        out.push_format(",line={d},col={d},title=", .{ location.line, location.column });
        write_escaped_github_property(out, row.code);

        if (row.rule.len > 0) {
            out.push(" ");
            write_escaped_github_property(out, row.rule);
        }

        out.push("::");
        write_escaped_github(out, scan.utf8_or(&.{ .bytes = row.message, .fallback = "" }));
        out.push("\n");
    }
}

pub fn render_grouped(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
    tool: *const Tool,
) void {
    assert(tool.name.len > 0);

    var current: ?FileID = null;
    var width_columns: u32 = 1;

    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        const row = rows.row(@intCast(index));
        const text = rows.text(row.file);
        const location = parts.position_of(text, row.span.offset);

        if (current != row.file) {
            if (report.streamed > 0) out.push("\n");

            out.push_line("{s}:", .{parts.shown_path(&report.path, text)});
            current = row.file;
            width_columns = grouped_width(Rows, rows, @intCast(index));
        }

        out.push_format("  {d}:{d}", .{ location.line, location.column });
        parts.push_spaces(out, width_columns -| location_width(location));
        out.push("  ");
        parts.painted_severity_name(out, &row);
        out.push(" ");
        parts.painted_code(out, report, tool, &.{ .code = row.code, .rule = row.rule });
        out.push(parts.fixable_mark(&row, report.unsafe_fixes));
        out.push(" ");
        out.push(scan.utf8_or(&.{ .bytes = row.message, .fallback = "" }));
        out.push("\n");
        report.streamed +|= 1;
    }
}

pub fn render_junit(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
    tool: *const Tool,
) void {
    assert(tool.name.len > 0);
    assert(rows.count() <= rows_max);

    junit_open(out, rows.count(), tool);
    junit_suites(Rows, out, &report.path, rows);
    junit_close(out);
}

pub fn render_pylint(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
) void {
    assert(out.capacity() > 0);
    assert(rows.count() <= rows_max);

    for (0..rows.count()) |index| {
        const row = rows.row(@intCast(index));
        const text = rows.text(row.file);
        const path = parts.shown_path(&report.path, text);
        const location = parts.position_of(text, row.span.offset);

        out.push_format("{s}:{d}: [{s}] ", .{ path, location.line, row.code });
        out.push(scan.utf8_or(&.{ .bytes = row.message, .fallback = "" }));
        out.push("\n");
    }
}

fn write_fix_diff(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
    index: u32,
    text: Text,
) void {
    assert(index < rows.count());
    assert(text.lines.line_start(text.lines.count() - 1) <= text.source.len);

    const edit_count = rows.edit_count(index);
    if (edit_count == 0) return;

    const length: u32 = @intCast(@min(text.source.len, std.math.maxInt(u32)));
    var lowest: u32 = std.math.maxInt(u32);
    var highest: u32 = 0;

    for (0..edit_count) |at| {
        const edit = rows.edit(.{ .at = @intCast(at), .index = index });

        lowest = @min(lowest, edit.span.offset);
        highest = @max(highest, edit.span.end());
    }

    const first = text.lines.line_of(@min(lowest, length)) -| parts.fix_context_line_count;

    const last = @min(
        text.lines.line_of(@min(highest, length)) +| parts.fix_context_line_count,
        text.lines.count() -| 1,
    );

    const window_start = text.lines.line_start(first);
    const window_end = text.lines.line_end(last, text.source);
    if (window_start > window_end) return;

    assert(window_end <= length);

    const window = Span.between(.{ .start = window_start, .stop = window_end });

    write_fix_window(Rows, report, rows, index, text, window) catch |err| {
        switch (err) {
            error.Overflow => return,
        }
    };

    const before = text.source[window_start..window_end];
    const texts: Diff.Texts = .{ .after = report.window.const_slice(), .before = before };

    report.diff.write_window(out, &texts, first +| 1) catch |err| switch (err) {
        error.LinesExhausted => return,
    };
}

fn write_fix_window(
    comptime Rows: type,
    report: *Report,
    rows: *const Rows,
    index: u32,
    text: Text,
    window: Span,
) error{Overflow}!void {
    assert(window.length <= std.math.maxInt(u32) - window.offset);
    assert(window.end() <= text.source.len);
    assert(index < std.math.maxInt(u32));

    report.window.clear();

    const window_end = window.end();
    var cursor = window.offset;

    for (0..rows.edit_count(index)) |at| {
        const edit = rows.edit(.{ .at = @intCast(at), .index = index });
        const start = @min(@max(edit.span.offset, cursor), window_end);
        const end = @min(@max(edit.span.end(), start), window_end);

        try report.window.push(text.source[@min(cursor, start)..start]);
        try report.window.push(edit.replacement);
        cursor = end;
    }

    try report.window.push(text.source[cursor..window_end]);
}

fn write_headline(
    comptime Rows: type,
    out: *Terminal,
    report: *Report,
    rows: *const Rows,
    tool: *const Tool,
    row: *const Row,
) void {
    assert(tool.name.len > 0);

    const text = rows.text(row.file);
    const path = parts.shown_path(&report.path, text);
    const location = parts.position_of(text, row.span.offset);

    assert(row.code.len > 0);

    out.push_format("{s}:{d}:{d}: ", .{ path, location.line, location.column });
    parts.painted_severity_name(out, row);
    out.push(" ");
    parts.painted_code(out, report, tool, &.{ .code = row.code, .rule = row.rule });
    out.push(parts.fixable_mark(row, report.unsafe_fixes));
    out.push(" ");
    out.push(scan.utf8_or(&.{ .bytes = row.message, .fallback = "" }));
    out.push("\n");
}

fn write_related(
    comptime Rows: type,
    out: *Terminal,
    path_buffer: *Buffer,
    rows: *const Rows,
    index: u32,
) void {
    assert(out.capacity() > 0);
    assert(index < rows.count());

    for (0..rows.related_count(index)) |at| {
        const related = rows.related(.{ .at = @intCast(at), .index = index });
        const text = rows.text(related.file);
        const path = parts.shown_path(path_buffer, text);
        const location = parts.position_of(text, related.span.offset);

        out.push_format("    {s}:{d}:{d}: ", .{ path, location.line, location.column });
        out.push(scan.utf8_or(&.{ .bytes = related.message, .fallback = "" }));
        out.push("\n");
    }
}

fn write_testsuite(
    comptime Rows: type,
    out: *Terminal,
    path_buffer: *Buffer,
    rows: *const Rows,
    file: FileID,
) void {
    assert(rows.count() > 0);
    assert(@backingInt(file) != std.math.maxInt(u32));

    const text = rows.text(file);
    const path = parts.shown_path(path_buffer, text);
    var count: u32 = 0;

    for (0..rows.count()) |index| {
        if (rows.row(@intCast(index)).file == file) count += 1;
    }

    assert(count > 0);

    out.push("  <testsuite name=\"");
    write_escaped_xml(out, path);
    out.push_line("\" tests=\"{d}\" failures=\"{d}\">", .{ count, count });

    for (0..rows.count()) |index| {
        const row = rows.row(@intCast(index));
        if (row.file != file) continue;

        const location = parts.position_of(text, row.span.offset);

        out.push("    <testcase name=\"");
        write_escaped_xml(out, row.code);
        out.push_format(" {d}:{d}\" classname=\"", .{ location.line, location.column });
        write_escaped_xml(out, path);
        out.push("\">\n      <failure type=\"");
        write_escaped_xml(out, row.code);
        out.push("\" message=\"");
        write_escaped_xml(out, scan.utf8_or(&.{ .bytes = row.message, .fallback = "" }));

        out.push_line(
            "\">{s} at {d}:{d}</failure>\n    </testcase>",
            .{ row.severity.name(), location.line, location.column },
        );
    }

    out.push("  </testsuite>\n");
}

fn test_memory(gpa: std.mem.Allocator) !Terminal {
    return Terminal.init(gpa, &.{ .buffer_bytes_max = test_out_bytes_max, .target = .memory });
}

fn test_band(text: []const u8, number: u32, range: parts.Range) ![]u8 {
    assert(text.len <= std.math.maxInt(u32));
    assert(number < std.math.maxInt(u32));
    assert(range.start.line > 0);
    assert(range.start.line <= range.end.line);

    const gpa = std.testing.allocator;
    var out = try test_memory(gpa);
    defer out.deinit(gpa);

    write_caret_band(&out, text, number, range);

    return gpa.dupe(u8, out.contents());
}

fn test_expect_band(case: *const TestBand) !void {
    assert(case.text.len <= std.math.maxInt(u32));
    assert(case.number < std.math.maxInt(u32));
    assert(case.range.start.line > 0);
    assert(case.range.start.line <= case.range.end.line);

    const band = try test_band(case.text, case.number, case.range);
    defer std.testing.allocator.free(band);

    try std.testing.expectEqualStrings(case.expected, band);
}

test "carets sit under the range they mark" {
    const start: Position = .{ .column = 5, .line = 1 };
    const end: Position = .{ .column = 8, .line = 1 };

    try test_expect_band(&.{
        .expected = "    ^^^",
        .number = 1,
        .range = .{ .end = end, .start = start },
        .text = "abcdefgh",
    });
}

test "a tab widens the run up to the carets" {
    const start: Position = .{ .column = 2, .line = 1 };
    const end: Position = .{ .column = 4, .line = 1 };

    try std.testing.expectEqual(@as(u32, 4), display_width_columns("\tab", 2));

    try test_expect_band(&.{
        .expected = "    ^^",
        .number = 1,
        .range = .{ .end = end, .start = start },
        .text = "\tab",
    });
}

test "an empty range still takes one caret" {
    const at: Position = .{ .column = 3, .line = 1 };

    try test_expect_band(&.{
        .expected = "  ^",
        .number = 1,
        .range = .{ .end = at, .start = at },
        .text = "abcd",
    });
}

test "a range running past a line is marked to that line s end" {
    const start: Position = .{ .column = 3, .line = 1 };
    const end: Position = .{ .column = 2, .line = 3 };

    try test_expect_band(&.{
        .expected = "  ^^",
        .number = 1,
        .range = .{ .end = end, .start = start },
        .text = "abcd",
    });

    try test_expect_band(&.{
        .expected = "^",
        .number = 3,
        .range = .{ .end = end, .start = start },
        .text = "abcd",
    });
}

test "workflow commands escape what would end them" {
    const gpa = std.testing.allocator;
    var out = try test_memory(gpa);
    defer out.deinit(gpa);

    write_escaped_github(&out, "a\nb%c\rd");

    try std.testing.expectEqualStrings("a%0Ab%25c%0Dd", out.contents());
}

fn test_github_escape_byte(token: []const u8, kind: GithubEscape) ?u8 {
    assert(token.len == 3);
    assert(token[0] == '%');

    const Entry = struct {
        byte: u8,
        property_only: bool,
        sequence: []const u8,
    };

    const entries = [_]Entry{
        .{ .byte = '%', .property_only = false, .sequence = "%25" },
        .{ .byte = '\r', .property_only = false, .sequence = "%0D" },
        .{ .byte = '\n', .property_only = false, .sequence = "%0A" },
        .{ .byte = ':', .property_only = true, .sequence = "%3A" },
        .{ .byte = ',', .property_only = true, .sequence = "%2C" },
    };

    for (entries) |entry| {
        if (entry.property_only) {
            if (kind != .property) continue;
        }

        if (std.mem.eql(u8, token, entry.sequence)) return entry.byte;
    }

    return null;
}

fn test_azure_escape_byte(token: []const u8) ?u8 {
    assert(token.len == 3);
    assert(token[0] == '%');

    const Entry = struct {
        byte: u8,
        sequence: []const u8,
    };

    const entries = [_]Entry{
        .{ .byte = ';', .sequence = "%3B" },
        .{ .byte = '\r', .sequence = "%0D" },
        .{ .byte = '\n', .sequence = "%0A" },
        .{ .byte = ']', .sequence = "%5D" },
    };

    for (entries) |entry| {
        if (std.mem.eql(u8, token, entry.sequence)) return entry.byte;
    }

    return null;
}

fn test_unescape_github(
    target: []u8,
    escaped: []const u8,
    kind: GithubEscape,
) []const u8 {
    assert(target.len >= escaped.len);
    assert(escaped.len <= characters_max);

    var length: usize = 0;
    var index: usize = 0;

    for (0..escaped.len) |_| {
        if (index >= escaped.len) break;

        if (index + 3 <= escaped.len) {
            if (escaped[index] == '%') {
                if (test_github_escape_byte(escaped[index..][0..3], kind)) |byte| {
                    target[length] = byte;
                    length += 1;
                    index += 3;

                    continue;
                }
            }
        }

        target[length] = escaped[index];
        length += 1;
        index += 1;
    }

    assert(length <= escaped.len);

    return target[0..length];
}

fn test_unescape_azure(target: []u8, escaped: []const u8) []const u8 {
    assert(target.len >= escaped.len);
    assert(escaped.len <= characters_max);

    var length: usize = 0;
    var index: usize = 0;

    for (0..escaped.len) |_| {
        if (index >= escaped.len) break;

        if (std.mem.startsWith(u8, escaped[index..], "%AZP25")) {
            target[length] = '%';
            length += 1;
            index += 6;

            continue;
        }

        if (index + 3 <= escaped.len) {
            if (escaped[index] == '%') {
                if (test_azure_escape_byte(escaped[index..][0..3])) |byte| {
                    target[length] = byte;
                    length += 1;
                    index += 3;

                    continue;
                }
            }
        }

        target[length] = escaped[index];
        length += 1;
        index += 1;
    }

    assert(length <= escaped.len);

    return target[0..length];
}

test "workflow command properties also escape colons and commas" {
    const gpa = std.testing.allocator;
    var out = try test_memory(gpa);
    defer out.deinit(gpa);

    const sample = "a:b,c%d\re\nf%25%3A%2C";
    var decoded: [128]u8 = undefined;

    write_escaped_github(&out, sample);

    try std.testing.expectEqualStrings("a:b,c%25d%0De%0Af%2525%253A%252C", out.contents());

    try std.testing.expectEqualStrings(
        sample,
        test_unescape_github(&decoded, out.contents(), .data),
    );

    out.clear();
    write_escaped_github_property(&out, sample);

    try std.testing.expectEqualStrings("a%3Ab%2Cc%25d%0De%0Af%2525%253A%252C", out.contents());
    try std.testing.expectEqualStrings(
        sample,
        test_unescape_github(&decoded, out.contents(), .property),
    );
}

test "azure commands escape delimiters percent and line breaks" {
    const gpa = std.testing.allocator;
    var out = try test_memory(gpa);
    defer out.deinit(gpa);

    const sample = "a;b]c%d\re\nf%3B%AZP25";
    var decoded: [128]u8 = undefined;

    write_escaped_azure(&out, sample);

    try std.testing.expectEqualStrings(
        "a%3Bb%5Dc%AZP25d%0De%0Af%AZP253B%AZP25AZP25",
        out.contents(),
    );
    try std.testing.expectEqualStrings(sample, test_unescape_azure(&decoded, out.contents()));
}

test "markup in a message is escaped for xml" {
    const gpa = std.testing.allocator;
    var out = try test_memory(gpa);
    defer out.deinit(gpa);

    write_escaped_xml(&out, "a <b> & \"c\" 'd'");

    try std.testing.expectEqualStrings("a &lt;b&gt; &amp; &quot;c&quot; 'd'", out.contents());
}

test "xml escaping strips forbidden control bytes and noncharacters while keeping whitespace" {
    const gpa = std.testing.allocator;
    var out = try test_memory(gpa);
    defer out.deinit(gpa);

    write_escaped_xml(&out, "a\x00\x01\x08\x0b\x0c\x0e\x1fb\t\n\rc\xef\xbf\xbe\xef\xbf\xbfé");

    try std.testing.expectEqualStrings("ab\t\n\rcé", out.contents());

    out.clear();
    write_escaped_xml(&out, "x\xffy");

    try std.testing.expectEqualStrings("x\xef\xbf\xbdy", out.contents());
}

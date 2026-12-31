const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Comment = @import("comments.zig").Comment;
const unicode = @import("../../text.zig").unicode;

pub const Outcome = enum {
    empty,
    rewritten,
    unchanged,
};

pub const Scratch = struct {
    blocks: ArrayType(Block),
    directives: ArrayType(u32),
    item_lines: ArrayType(Slice),
    item_paras: ArrayType(ParaSpan),
    items: ArrayType(ListItem),
    line_temporary: Buffer,
    lines: ArrayType(Slice),
    link_buffer: Buffer,
    links: ArrayType(LinkDef),
    spans: ArrayType(Span),

    pub fn init(gpa: std.mem.Allocator) std.mem.Allocator.Error!Scratch {
        var scratch: Scratch = undefined;

        scratch.blocks = try .init(gpa, line_count_max);
        errdefer scratch.blocks.deinit(gpa);

        scratch.directives = try .init(gpa, directive_count_max);
        errdefer scratch.directives.deinit(gpa);

        scratch.item_lines = try .init(gpa, line_count_max);
        errdefer scratch.item_lines.deinit(gpa);

        scratch.item_paras = try .init(gpa, item_count_max);
        errdefer scratch.item_paras.deinit(gpa);

        scratch.items = try .init(gpa, item_count_max);
        errdefer scratch.items.deinit(gpa);

        scratch.line_temporary = try .init(gpa, line_bytes_max);
        errdefer scratch.line_temporary.deinit(gpa);

        scratch.lines = try .init(gpa, line_count_max);
        errdefer scratch.lines.deinit(gpa);

        scratch.link_buffer = try .init(gpa, link_bytes_max);
        errdefer scratch.link_buffer.deinit(gpa);

        scratch.links = try .init(gpa, link_count_max);
        errdefer scratch.links.deinit(gpa);

        scratch.spans = try .init(gpa, line_count_max);

        assert(scratch.lines.capacity() == line_count_max);
        assert(scratch.links.capacity() == link_count_max);

        return scratch;
    }

    pub fn deinit(scratch: *Scratch, gpa: std.mem.Allocator) void {
        assert(scratch.lines.capacity() == line_count_max);
        assert(scratch.links.capacity() == link_count_max);

        scratch.spans.deinit(gpa);
        scratch.links.deinit(gpa);
        scratch.link_buffer.deinit(gpa);
        scratch.lines.deinit(gpa);
        scratch.line_temporary.deinit(gpa);
        scratch.items.deinit(gpa);
        scratch.item_paras.deinit(gpa);
        scratch.item_lines.deinit(gpa);
        scratch.directives.deinit(gpa);
        scratch.blocks.deinit(gpa);
        scratch.* = undefined;
    }
};

const Block = struct {
    blank_before: bool,
    blank_between: bool,
    end: u32,
    kind: BlockKind,
    start: u32,
};

const BlockKind = enum(u8) {
    code,
    heading,
    list,
    paragraph,
};

const LinkDef = struct {
    text_end: u32,
    text_start: u32,
    url_end: u32,
    url_start: u32,
    used: bool,
};

const ListItem = struct {
    number_end: u32,
    number_start: u32,
    para_end: u32,
    para_start: u32,
};

const Marker = struct {
    number_end: u32,
    number_start: u32,
    rest_start: u32,
};

const ParaSpan = struct {
    end: u32,
    start: u32,
};

const Slice = struct {
    end: u32,
    start: u32,

    fn of(slice: Slice, text: []const u8) []const u8 {
        assert(slice.start <= slice.end);
        assert(slice.end <= text.len);

        return text[slice.start..slice.end];
    }
};

const Span = struct {
    end: u32,
    kind: SpanKind,
    start: u32,
};

const SpanKind = enum(u8) {
    code,
    heading,
    heading_old,
    list,
    paragraph,
};

const LinkClose = struct {
    end: usize,
    open: usize,
    wrote: usize,
};

const byte_order_mark: u21 = 0xfeff;
const directive_count_max = 4096;
const directive_words = [_][]const u8{ "line ", "extern ", "export " };
const item_count_max = 8192;
const line_bytes_max = 65536;
const line_count_max = 16384;
const link_bytes_max = 4096;
const link_count_max = 4096;
const schemes = [_][]const u8{ "file", "ftp", "gopher", "http", "https", "mailto", "nntp" };
const url_stack_max = 256;

pub fn literal_of(text: []const u8, out: *Buffer) error{Overflow}![]const u8 {
    assert(text.len > 0);

    const is_plain = text[0] != '`' or std.mem.findScalar(u8, text, '\r') == null;
    if (is_plain) return text;

    const start = out.count();

    try strip_cr(text, false, out);

    return out.const_slice()[start..];
}

pub fn strip_cr(bytes: []const u8, block_comment: bool, out: *Buffer) error{Overflow}!void {
    assert(bytes.len < std.math.maxInt(u32));
    assert(out.capacity() > 0);

    const base = out.count();
    var written: u32 = 0;
    var last: u8 = 0;

    for (bytes, 0..) |byte, index| {
        const kept_star = block_comment and written > 2 and last == '*' and
            index + 1 < bytes.len and bytes[index + 1] == '/';
        const kept = byte != '\r' or kept_star;

        if (kept) {
            try out.push_byte(byte);

            last = byte;
            written += 1;
        }
    }

    assert(out.count() == base + written);
}

pub fn reformat_block(
    raw: []const u8,
    scratch: *Scratch,
    options: struct { body: *Buffer, rendered: *Buffer },
) error{Overflow}!Outcome {
    assert(raw.len >= 4);
    assert(std.mem.startsWith(u8, raw, "/*"));
    assert(std.mem.endsWith(u8, raw, "*/"));

    options.body.clear();
    try strip_cr(raw, true, options.body);

    const text = options.body.const_slice();
    if (std.mem.findScalar(u8, text, '\n') == null) return .unchanged;
    if (all_stars(text)) return .unchanged;

    const inner = text[2 .. text.len - 2];
    if (inner.len == 0) return .unchanged;

    options.rendered.clear();
    try parse_and_print(inner, scratch, options.rendered);

    options.body.clear();
    try options.body.push("/*\n");
    try options.body.push(options.rendered.const_slice());
    try options.body.push("*/");

    return .rewritten;
}

pub fn reformat_lines(
    group: []const Comment,
    scratch: *Scratch,
    options: struct { body: *Buffer, rendered: *Buffer },
) error{Overflow}!Outcome {
    assert(group.len > 0);
    assert(options.body.capacity() > 0);

    scratch.directives.clear();
    options.body.clear();

    for (group, 0..) |*comment, index| {
        if (comment.is_block) return .unchanged;

        const after = comment.text[2..];

        if (is_directive(after)) {
            try scratch.directives.pushed(@intCast(index));

            continue;
        }

        try options.body.push(if (std.mem.startsWith(u8, after, " ")) after[1..] else after);
        try options.body.push("\n");
    }

    if (options.body.empty()) return .unchanged;

    options.rendered.clear();
    try parse_and_print(options.body.const_slice(), scratch, options.rendered);

    const is_blank = options.rendered.empty() and scratch.directives.empty();
    if (is_blank) return .empty;

    try push_lines(group, scratch, options.rendered.const_slice(), options.body);

    return .rewritten;
}

fn push_lines(
    group: []const Comment,
    scratch: *const Scratch,
    text: []const u8,
    out: *Buffer,
) error{Overflow}!void {
    assert(group.len > 0);
    assert(text.len > 0 or !scratch.directives.empty());

    out.clear();

    if (text.len > 0) {
        var rows = std.mem.splitScalar(u8, text[0 .. text.len - 1], '\n');

        assert(text[text.len - 1] == '\n');

        for (0..text.len) |index| {
            const row = rows.next() orelse break;
            const is_tight = row.len == 0 or row[0] == '\t';

            if (index > 0) try out.push("\n");

            try out.push(if (is_tight) "//" else "// ");
            try out.push(row);
        }
    }

    if (scratch.directives.empty()) return;
    if (text.len > 0) try out.push("\n");

    try out.push("//");

    for (scratch.directives.const_slice()) |held| {
        try out.push("\n");
        try out.push(group[held].text);
    }
}

pub fn parse_and_print(text: []const u8, scratch: *Scratch, out: *Buffer) error{Overflow}!void {
    assert(text.len < std.math.maxInt(u32));
    assert(scratch.lines.capacity() == line_count_max);

    scratch.blocks.clear();
    scratch.item_lines.clear();
    scratch.item_paras.clear();
    scratch.items.clear();
    scratch.lines.clear();
    scratch.links.clear();
    scratch.spans.clear();

    try split_lines(text, &scratch.lines);

    const range = unindent_slice(text, scratch.lines.slice());
    const kept = scratch.lines.slice()[range.start..range.end];

    try parse_spans(text, kept, &scratch.spans);
    try build_blocks(text, kept, scratch);
    try mark_used_links(text, kept, scratch);
    try print_doc(text, kept, scratch, out);
}

fn split_lines(text: []const u8, out: *ArrayType(Slice)) error{Overflow}!void {
    assert(text.len < std.math.maxInt(u32));
    assert(out.empty());

    var offset: u32 = 0;

    for (0..text.len + 1) |_| {
        const end: u32 = @intCast(std.mem.findScalarPos(u8, text, offset, '\n') orelse text.len);
        if (out.full()) return error.Overflow;

        out.push(.{ .end = end, .start = offset });

        if (end >= text.len) break;

        offset = end + 1;
    }

    assert(!out.empty());
}

fn unindent_slice(text: []const u8, lines: []Slice) ParaSpan {
    assert(text.len < std.math.maxInt(u32));
    assert(lines.len <= std.math.maxInt(u32));

    var range = trim_blank_bounds(lines, .{ .end = @intCast(lines.len), .start = 0 });
    if (range.start == range.end) return range;

    var prefix = leading_space(lines[range.start].of(text));

    for (lines[range.start + 1 .. range.end]) |slice| {
        if (slice.start == slice.end) continue;

        prefix = common_prefix(&.{ .left = prefix, .right = leading_space(slice.of(text)) });
    }

    for (lines[range.start..range.end]) |*slice| {
        const raw = slice.of(text);

        if (std.mem.startsWith(u8, raw, prefix)) slice.start += @intCast(prefix.len);

        if (trim_space(slice.of(text)).len == 0) slice.end = slice.start;
    }

    range = trim_blank_bounds(lines, range);

    assert(range.start <= range.end);

    return range;
}

fn trim_blank_bounds(lines: []const Slice, span: ParaSpan) ParaSpan {
    assert(span.start <= span.end);
    assert(span.end <= lines.len);

    var start = span.start;
    var end = span.end;

    while (start < end) : (start += 1) {
        if (lines[start].start != lines[start].end) break;
    }

    while (end > start) : (end -= 1) {
        if (lines[end - 1].start != lines[end - 1].end) break;
    }

    assert(start <= end);

    return .{ .end = end, .start = start };
}

fn parse_spans(
    text: []const u8,
    lines: []const Slice,
    out: *ArrayType(Span),
) error{Overflow}!void {
    assert(text.len < std.math.maxInt(u32));
    assert(lines.len <= std.math.maxInt(u32));
    assert(out.empty());

    const count: u32 = @intCast(lines.len);
    var i: u32 = 0;
    var force_indent: u32 = 0;

    for (0..2 * lines.len + 1) |_| {
        while (i < count) : (i += 1) {
            if (lines[i].start != lines[i].end) break;
        }

        if (i >= count) break;

        const is_indented = i < force_indent or indented(lines[i].of(text));

        if (is_indented) {
            const span = scan_indented(text, lines, .{ .force_indent = force_indent, .start = i });
            if (out.full()) return error.Overflow;

            out.push(span);
            i = span.end;

            continue;
        }

        const step = scan_unindented(text, lines, i, &force_indent);

        if (step) |span| {
            if (out.full()) return error.Overflow;

            out.push(span);
            i = span.end;
        }
    }
}

fn scan_indented(
    text: []const u8,
    lines: []const Slice,
    bounds: struct { force_indent: u32, start: u32 },
) Span {
    assert(bounds.start < lines.len);
    assert(text.len < std.math.maxInt(u32));

    const count: u32 = @intCast(lines.len);

    var unindented_list_ok = is_list(lines[bounds.start].of(text)) and
        bounds.start < bounds.force_indent;

    var i = bounds.start + 1;

    while (i < count) : (i += 1) {
        const line = lines[i].of(text);

        if (line.len == 0) {
            unindented_list_ok = false;

            continue;
        }

        const keeps = i < bounds.force_indent or indented(line) or
            (unindented_list_ok and is_list(line));
        if (!keeps) break;
    }

    var end = i;

    while (end > bounds.start) : (end -= 1) {
        if (lines[end - 1].start != lines[end - 1].end) break;
    }

    if (end < count) {
        if (std.mem.startsWith(u8, lines[end].of(text), "}")) end += 1;
    }

    const kind: SpanKind = if (is_list(lines[bounds.start].of(text))) .list else .code;

    assert(end > bounds.start);

    return .{ .end = end, .kind = kind, .start = bounds.start };
}

fn scan_unindented(
    text: []const u8,
    lines: []const Slice,
    start: u32,
    force_indent: *u32,
) ?Span {
    assert(start < lines.len);
    assert(text.len < std.math.maxInt(u32));

    const count: u32 = @intCast(lines.len);
    var i = start + 1;

    while (i < count) : (i += 1) {
        const line = lines[i].of(text);
        if (line.len == 0) break;
        if (indented(line)) break;
    }

    var end = i;
    const followed_code = i < count and lines[i].start < lines[i].end and
        !is_list(lines[i].of(text));

    if (followed_code) {
        const previous = lines[i - 1].of(text);

        const ends_code = std.mem.endsWith(u8, previous, "{") or
            std.mem.endsWith(u8, previous, "\\");

        if (is_list(previous)) {
            force_indent.* = end;
            end -= 1;

            while (end > start) : (end -= 1) {
                if (!is_list(lines[end - 1].of(text))) break;
            }
        } else if (ends_code) {
            force_indent.* = end;
            end -= 1;
        } else {}

        if (start == end) {
            if (force_indent.* > start) return null;
        }
    }

    assert(end > start);

    const kind = unindented_kind(text, lines, .{ .end = end, .start = start });

    return .{ .end = end, .kind = kind, .start = start };
}

fn unindented_kind(
    text: []const u8,
    lines: []const Slice,
    bounds: struct { end: u32, start: u32 },
) SpanKind {
    assert(text.len < std.math.maxInt(u32));
    assert(bounds.start < bounds.end);
    assert(bounds.end <= lines.len);

    if (bounds.end - bounds.start != 1) return .paragraph;

    const head = lines[bounds.start].of(text);
    if (is_heading(head)) return .heading;
    if (is_old_heading(text, lines, bounds.start)) return .heading_old;
    return .paragraph;
}

fn build_blocks(text: []const u8, lines: []const Slice, scratch: *Scratch) error{Overflow}!void {
    assert(text.len < std.math.maxInt(u32));
    assert(lines.len <= std.math.maxInt(u32));
    assert(scratch.blocks.empty());

    var end_previous: u32 = 0;

    for (scratch.spans.const_slice()) |span| {
        switch (span.kind) {
            .list => try build_list(text, lines, span, end_previous < span.start, scratch),
            .code => try push_block(scratch, span, .code),
            .heading, .heading_old => try push_block(scratch, span, .heading),
            .paragraph => {
                if (!try collect_links(text, lines[span.start..span.end], &scratch.links)) {
                    try push_block(scratch, span, .paragraph);
                }
            },
        }

        end_previous = span.end;
    }
}

fn push_block(scratch: *Scratch, span: Span, kind: BlockKind) error{Overflow}!void {
    assert(span.start <= span.end);
    assert(kind != .list);

    if (scratch.blocks.full()) return error.Overflow;

    scratch.blocks.push(.{
        .blank_before = true,
        .blank_between = false,
        .end = span.end,
        .kind = kind,
        .start = span.start,
    });
}

fn build_list(
    text: []const u8,
    lines: []const Slice,
    span: Span,
    force_blank_before: bool,
    scratch: *Scratch,
) error{Overflow}!void {
    assert(text.len < std.math.maxInt(u32));
    assert(span.start < span.end);
    assert(span.end <= lines.len);

    const head_marker = list_marker(lines[span.start].of(text)).?;
    const numbered = head_marker.number_start < head_marker.number_end;
    const item_start = scratch.items.count();
    var force_blank_between = false;
    var item_current: ?u32 = null;
    var para_start = scratch.item_lines.count();

    for (lines[span.start..span.end]) |raw_slice| {
        var slice = raw_slice;

        if (list_marker(slice.of(text))) |marker| {
            const match = (marker.number_start < marker.number_end) == numbered;

            if (match) {
                try flush_list_para(text, item_current, &para_start, scratch);

                item_current = try start_list_item(slice.start, marker, scratch);
                slice.start += marker.rest_start;
            }
        }

        const trimmed = trim_slice(text, slice);

        if (trimmed.start == trimmed.end) {
            force_blank_between = true;
            try flush_list_para(text, item_current, &para_start, scratch);

            continue;
        }

        if (scratch.item_lines.full()) return error.Overflow;

        scratch.item_lines.push(trimmed);
    }

    try flush_list_para(text, item_current, &para_start, scratch);

    const item_end = scratch.items.count();
    var blank_between = force_blank_between;

    for (scratch.items.const_slice()[item_start..item_end]) |item| {
        if (item.para_end - item.para_start != 1) blank_between = true;
    }

    if (scratch.blocks.full()) return error.Overflow;

    scratch.blocks.push(.{
        .blank_before = force_blank_before or blank_between,
        .blank_between = blank_between,
        .end = item_end,
        .kind = .list,
        .start = item_start,
    });
}

fn start_list_item(
    slice_start: u32,
    marker: Marker,
    scratch: *Scratch,
) error{Overflow}!u32 {
    assert(marker.number_start <= marker.number_end);
    assert(slice_start < std.math.maxInt(u32));

    if (scratch.items.full()) return error.Overflow;

    const index = scratch.items.count();

    scratch.items.push(.{
        .number_end = slice_start + marker.number_end,
        .number_start = slice_start + marker.number_start,
        .para_end = scratch.item_paras.count(),
        .para_start = scratch.item_paras.count(),
    });

    assert(index < scratch.items.count());

    return index;
}

fn flush_list_para(
    text: []const u8,
    item_current: ?u32,
    para_start: *u32,
    scratch: *Scratch,
) error{Overflow}!void {
    assert(para_start.* <= scratch.item_lines.count());
    assert(text.len < std.math.maxInt(u32));
    if (item_current) |index| assert(index < scratch.items.count());

    const end = scratch.item_lines.count();
    const start = para_start.*;

    para_start.* = end;

    if (start == end) return;

    const item_index = item_current orelse return;
    const slices = scratch.item_lines.const_slice()[start..end];
    if (try collect_links(text, slices, &scratch.links)) return;
    if (scratch.item_paras.full()) return error.Overflow;

    scratch.item_paras.push(.{ .end = end, .start = start });
    scratch.items.slice()[item_index].para_end = scratch.item_paras.count();
}

fn collect_links(
    text: []const u8,
    lines: []const Slice,
    links: *ArrayType(LinkDef),
) error{Overflow}!bool {
    assert(text.len < std.math.maxInt(u32));
    assert(lines.len <= std.math.maxInt(u32));

    if (lines.len == 0) return false;

    for (lines) |slice| {
        if (parse_link(text, slice) == null) return false;
    }

    for (lines) |slice| {
        if (links.full()) return error.Overflow;

        links.push(parse_link(text, slice).?);
    }

    return true;
}

fn parse_link(text: []const u8, slice: Slice) ?LinkDef {
    assert(text.len < std.math.maxInt(u32));
    assert(slice.start <= slice.end);
    assert(slice.end <= text.len);

    const line = slice.of(text);
    if (line.len == 0) return null;
    if (line[0] != '[') return null;

    const close = std.mem.find(u8, line, "]:") orelse return null;
    if (close + 3 >= line.len) return null;
    if (!is_space_or_tab(line[close + 2])) return null;

    const url_slice = trim_slice(text, .{
        .end = slice.end,
        .start = slice.start + @as(u32, @intCast(close + 3)),
    });
    const url = url_slice.of(text);
    const separator = std.mem.find(u8, url, "://") orelse return null;
    if (!is_scheme(url[0..separator])) return null;

    return .{
        .text_end = slice.start + @as(u32, @intCast(close)),
        .text_start = slice.start + 1,
        .url_end = url_slice.end,
        .url_start = url_slice.start,
        .used = false,
    };
}

fn mark_used_links(
    text: []const u8,
    lines: []const Slice,
    scratch: *Scratch,
) error{Overflow}!void {
    assert(text.len < std.math.maxInt(u32));
    assert(lines.len <= std.math.maxInt(u32));

    if (scratch.links.empty()) return;

    for (scratch.blocks.const_slice()) |block| {
        switch (block.kind) {
            .paragraph => try scan_links_in(text, lines[block.start..block.end], scratch),
            .list => {
                for (scratch.items.const_slice()[block.start..block.end]) |item| {
                    for (scratch.item_paras.const_slice()[item.para_start..item.para_end]) |para| {
                        const slices = scratch.item_lines.const_slice()[para.start..para.end];

                        try scan_links_in(text, slices, scratch);
                    }
                }
            },
            .code, .heading => {},
        }
    }
}

fn scan_links_in(
    text: []const u8,
    slices: []const Slice,
    scratch: *Scratch,
) error{Overflow}!void {
    assert(text.len < std.math.maxInt(u32));
    assert(slices.len <= std.math.maxInt(u32));
    assert(!scratch.links.empty());

    var open = false;

    scratch.link_buffer.clear();

    for (slices, 0..) |slice, line_index| {
        if (line_index > 0) {
            if (open) push_link_byte(&scratch.link_buffer, ' ');
        }

        for (slice.of(text)) |raw_byte| {
            const byte: u8 = if (raw_byte == '\t') ' ' else raw_byte;

            if (byte == '[') {
                open = true;

                continue;
            }

            if (byte == ']') {
                if (open) mark_link_match(
                    &.{ .name = scratch.link_buffer.const_slice(), .text = text },
                    scratch,
                );

                open = false;
                scratch.link_buffer.clear();

                continue;
            }

            if (open) push_link_byte(&scratch.link_buffer, byte);
        }
    }
}

fn push_link_byte(buffer: *Buffer, byte: u8) void {
    assert(buffer.capacity() > 0);

    if (buffer.count() < buffer.capacity()) buffer.push_byte(byte) catch unreachable;
}

fn mark_link_match(
    options: *const struct { name: []const u8, text: []const u8 },
    scratch: *Scratch,
) void {
    assert(options.text.len < std.math.maxInt(u32));
    assert(options.name.len <= std.math.maxInt(u32));
    assert(!scratch.links.empty());

    for (scratch.links.slice()) |*def| {
        if (!std.mem.eql(u8, options.text[def.text_start..def.text_end], options.name)) continue;

        def.used = true;

        return;
    }
}

fn print_doc(
    text: []const u8,
    lines: []Slice,
    scratch: *Scratch,
    out: *Buffer,
) error{Overflow}!void {
    assert(text.len < std.math.maxInt(u32));
    assert(lines.len <= std.math.maxInt(u32));

    for (scratch.blocks.const_slice(), 0..) |block, index| {
        if (index > 0) {
            if (block.blank_before) try out.push("\n");
        }

        switch (block.kind) {
            .paragraph => {
                try print_paragraph(
                    lines[block.start..block.end],
                    &.{ .indent = "", .text = text },
                    scratch,
                    out,
                );

                try out.push("\n");
            },
            .heading => {
                const line = lines[block.start].of(text);
                const body = if (is_heading(line)) trim_space(line[1..]) else trim_space(line);

                try out.push("# ");
                try out.push(body);
                try out.push("\n");
            },
            .code => try print_code(text, lines[block.start..block.end], out),
            .list => try print_list(text, block, scratch, out),
        }
    }

    for ([_]bool{ true, false }) |used| {
        var first = true;

        for (scratch.links.const_slice()) |def| {
            if (def.used != used) continue;

            if (first) {
                try out.push("\n");

                first = false;
            }

            try out.push("[");
            try out.push(text[def.text_start..def.text_end]);
            try out.push("]: ");
            try out.push(text[def.url_start..def.url_end]);
            try out.push("\n");
        }
    }
}

fn print_code(
    text: []const u8,
    slices: []Slice,
    out: *Buffer,
) error{Overflow}!void {
    assert(slices.len > 0);
    assert(text.len < std.math.maxInt(u32));

    const range = unindent_slice(text, slices);

    for (slices[range.start..range.end]) |slice| {
        const line = slice.of(text);

        if (line.len > 0) {
            try out.push("\t");
            try out.push(line);
        }

        try out.push("\n");
    }
}

fn print_list(
    text: []const u8,
    block: Block,
    scratch: *Scratch,
    out: *Buffer,
) error{Overflow}!void {
    assert(text.len < std.math.maxInt(u32));
    assert(block.kind == .list);
    assert(block.start <= block.end);

    const items = scratch.items.const_slice()[block.start..block.end];

    for (items, 0..) |item, index| {
        if (index > 0) {
            if (block.blank_between) try out.push("\n");
        }

        try out.push(" ");

        if (item.number_start == item.number_end) {
            try out.push(" - ");
        } else {
            try out.push(text[item.number_start..item.number_end]);
            try out.push(". ");
        }

        const paras = scratch.item_paras.const_slice()[item.para_start..item.para_end];

        for (paras, 0..) |para, p_index| {
            if (p_index > 0) try out.push("\n    ");

            const slices = scratch.item_lines.const_slice()[para.start..para.end];

            try print_paragraph(slices, &.{ .indent = "    ", .text = text }, scratch, out);
            try out.push("\n");
        }
    }
}

fn print_paragraph(
    slices: []const Slice,
    options: *const struct { indent: []const u8, text: []const u8 },
    scratch: *Scratch,
    out: *Buffer,
) error{Overflow}!void {
    assert(options.text.len < std.math.maxInt(u32));
    assert(slices.len > 0);
    assert(options.indent.len <= 4);

    scratch.line_temporary.clear();

    for (slices, 0..) |slice, index| {
        if (index > 0) try scratch.line_temporary.push_byte('\n');

        try scratch.line_temporary.push(slice.of(options.text));
    }

    try print_linked_text(
        &.{
            .doc_text = options.text,
            .indent = options.indent,
            .para = scratch.line_temporary.const_slice(),
        },
        scratch,
        out,
    );
}

fn print_linked_text(
    options: *const struct { doc_text: []const u8, indent: []const u8, para: []const u8 },
    scratch: *Scratch,
    out: *Buffer,
) error{Overflow}!void {
    assert(options.doc_text.len < std.math.maxInt(u32));
    assert(options.para.len < std.math.maxInt(u32));
    assert(options.indent.len <= 4);

    var wrote: usize = 0;
    var start: ?usize = null;

    scratch.link_buffer.clear();

    for (options.para, 0..) |raw_byte, i| {
        const is_separator = raw_byte == '\n' or raw_byte == '\t';
        const byte: u8 = if (is_separator) ' ' else raw_byte;

        if (byte == '[') {
            start = i;

            continue;
        }

        if (byte == ']') {
            if (start) |open_at| {
                wrote = try print_linked_close(
                    &.{
                        .doc_text = options.doc_text,
                        .indent = options.indent,
                        .para = options.para,
                    },
                    &.{ .end = i, .open = open_at, .wrote = wrote },
                    scratch,
                    out,
                );
            }

            start = null;
            scratch.link_buffer.clear();

            continue;
        }

        if (start != null) push_link_byte(&scratch.link_buffer, byte);
    }

    if (wrote < options.para.len) {
        try print_plain(&.{ .indent = options.indent, .text = options.para[wrote..] }, true, out);
    }
}

fn print_linked_close(
    options: *const struct { doc_text: []const u8, indent: []const u8, para: []const u8 },
    position: *const LinkClose,
    scratch: *const Scratch,
    out: *Buffer,
) error{Overflow}!usize {
    assert(options.doc_text.len < std.math.maxInt(u32));
    assert(position.open < position.end);
    assert(position.end < options.para.len);
    assert(options.indent.len <= 4);

    if (!has_link_def(
        &.{ .doc_text = options.doc_text, .name = scratch.link_buffer.const_slice() },
        scratch,
    )) return position.wrote;

    if (position.wrote < position.open) {
        try print_plain(
            &.{ .indent = options.indent, .text = options.para[position.wrote..position.open] },
            true,
            out,
        );
    }

    try out.push_byte('[');

    try print_plain(
        &.{ .indent = options.indent, .text = options.para[position.open + 1 .. position.end] },
        false,
        out,
    );

    try out.push_byte(']');

    const wrote_next = position.end + 1;

    assert(wrote_next <= options.para.len);

    return wrote_next;
}

fn has_link_def(
    options: *const struct { doc_text: []const u8, name: []const u8 },
    scratch: *const Scratch,
) bool {
    assert(options.doc_text.len < std.math.maxInt(u32));
    assert(options.name.len <= std.math.maxInt(u32));

    for (scratch.links.const_slice()) |def| {
        if (std.mem.eql(u8, options.doc_text[def.text_start..def.text_end], options.name)) {
            return true;
        }
    }

    return false;
}

fn print_plain(
    options: *const struct { indent: []const u8, text: []const u8 },
    auto_link: bool,
    out: *Buffer,
) error{Overflow}!void {
    assert(options.text.len < std.math.maxInt(u32));
    assert(options.indent.len <= 4);

    var i: usize = 0;
    var wrote: usize = 0;

    while (i < options.text.len) {
        const rest = options.text[i..];

        if (auto_link) {
            if (auto_url_length(rest)) |url_length| {
                try push_indented(
                    &.{ .indent = options.indent, .text = options.text[wrote..i] },
                    out,
                );

                try push_indented(&.{ .indent = options.indent, .text = rest[0..url_length] }, out);

                i += url_length;
                wrote = i;

                continue;
            }
        }

        if (std.mem.startsWith(u8, rest, "``")) {
            if (rest.len >= 3) {
                if (rest[2] == '`') {
                    i = skip_backticks(options.text, i + 3);

                    continue;
                }
            }

            try push_indented(&.{ .indent = options.indent, .text = options.text[wrote..i] }, out);
            try out.push("\xe2\x80\x9c");

            i += 2;
            wrote = i;

            continue;
        }

        if (std.mem.startsWith(u8, rest, "''")) {
            try push_indented(&.{ .indent = options.indent, .text = options.text[wrote..i] }, out);
            try out.push("\xe2\x80\x9d");

            i += 2;
            wrote = i;

            continue;
        }

        i += 1;
    }

    try push_indented(&.{ .indent = options.indent, .text = options.text[wrote..] }, out);
}

fn skip_backticks(text: []const u8, start: usize) usize {
    assert(start <= text.len);
    assert(text.len < std.math.maxInt(u32));

    var at = start;

    while (at < text.len) : (at += 1) {
        if (text[at] != '`') break;
    }

    assert(at >= start);

    return at;
}

fn push_indented(
    options: *const struct { indent: []const u8, text: []const u8 },
    out: *Buffer,
) error{Overflow}!void {
    assert(options.text.len < std.math.maxInt(u32));
    assert(options.indent.len <= 4);

    if (options.indent.len == 0) return out.push(options.text);

    var rest = options.text;

    while (rest.len > 0) {
        const cut = std.mem.findScalar(u8, rest, '\n') orelse return out.push(rest);

        try out.push(rest[0 .. cut + 1]);
        try out.push(options.indent);

        rest = rest[cut + 1 ..];
    }
}

fn auto_url_length(text: []const u8) ?usize {
    assert(text.len < std.math.maxInt(u32));

    if (text.len < 7) return null;

    const colon = auto_url_colon(text) orelse return null;
    if (colon + 3 > text.len) return null;
    if (!std.mem.eql(u8, text[colon .. colon + 3], "://")) return null;
    if (!is_scheme(text[0..colon])) return null;

    var i = colon + 3;
    if (i >= text.len) return null;
    if (!is_host(text[i])) return null;
    if (is_url_punct(text[i])) return null;

    i += 1;

    var end = i;

    while (i < text.len) : (i += 1) {
        if (!is_host(text[i])) break;
        if (!is_url_punct(text[i])) end = i + 1;
    }

    return auto_url_path(text, end);
}

fn auto_url_colon(text: []const u8) ?usize {
    assert(text.len >= 7);
    assert(text.len < std.math.maxInt(u32));

    for (3..7) |position| {
        if (text[position] == ':') return position;
    }

    return null;
}

fn auto_url_path(text: []const u8, start: usize) u32 {
    assert(start <= text.len);
    assert(text.len < std.math.maxInt(u32));

    var stack: [url_stack_max]u8 = undefined;
    var depth: usize = 0;
    var end = start;
    var i = start;

    while (i < text.len) : (i += 1) {
        const byte = text[i];

        if (is_url_punct(byte)) continue;
        if (!is_url_path(byte)) break;

        switch (byte) {
            '(', '{', '[' => {
                if (depth == url_stack_max) break;

                stack[depth] = switch (byte) {
                    '(' => ')',
                    '{' => '}',
                    '[' => ']',
                    else => unreachable,
                };

                depth += 1;
            },
            ')', '}', ']' => {
                if (depth == 0) break;
                if (stack[depth - 1] != byte) break;

                depth -= 1;
            },
            else => {},
        }

        if (depth == 0) end = i + 1;
    }

    assert(end >= start);

    return @intCast(end);
}

fn is_scheme(word: []const u8) bool {
    assert(word.len <= std.math.maxInt(u32));

    for (schemes) |scheme| {
        if (std.mem.eql(u8, word, scheme)) return true;
    }

    return false;
}

fn is_host(byte: u8) bool {
    return std.ascii.isAlphanumeric(byte) or switch (byte) {
        '_', '@', '-', '.', '[', ']', ':' => true,
        else => false,
    };
}

fn is_url_punct(byte: u8) bool {
    return switch (byte) {
        '.', ',', ':', ';', '?', '!' => true,
        else => false,
    };
}

fn is_url_path(byte: u8) bool {
    return std.ascii.isAlphanumeric(byte) or switch (byte) {
        '$', '\'', '(', ')', '*', '+', '&', '#', '=', '@' => true,
        '~', '_', '/', '-', '[', ']', '{', '}', '%' => true,
        else => false,
    };
}

fn list_marker(line: []const u8) ?Marker {
    assert(line.len < std.math.maxInt(u32));

    const lead = trim_start_length(line);
    const trimmed = line[lead .. line.len - trim_end_length(line[lead..])];
    if (trimmed.len == 0) return null;

    var number_end: u32 = 0;
    var after: usize = 0;

    if (std.mem.startsWith(u8, trimmed, "\xe2\x80\xa2")) {
        after = 3;
    } else if (is_bullet_ascii(trimmed[0])) {
        after = 1;
    } else if (std.ascii.isDigit(trimmed[0])) {
        const digits = digit_run_length(trimmed);
        if (digits >= trimmed.len) return null;
        if (!is_list_delim(trimmed[digits])) return null;

        number_end = @intCast(digits);
        after = digits + 1;
    } else {
        return null;
    }

    const rest = trimmed[after..];
    if (!indented(rest)) return null;
    if (trim_space(rest).len == 0) return null;

    return .{
        .number_end = @intCast(lead + number_end),
        .number_start = @intCast(lead),
        .rest_start = @intCast(lead + after),
    };
}

fn is_bullet_ascii(byte: u8) bool {
    return switch (byte) {
        '*', '+', '-' => true,
        else => false,
    };
}

fn is_list_delim(byte: u8) bool {
    return switch (byte) {
        '.', ')' => true,
        else => false,
    };
}

fn digit_run_length(text: []const u8) usize {
    assert(text.len > 0);
    assert(text.len < std.math.maxInt(u32));

    var n: usize = 1;

    while (n < text.len) : (n += 1) {
        if (!std.ascii.isDigit(text[n])) break;
    }

    assert(n >= 1);

    return n;
}

fn is_list(line: []const u8) bool {
    assert(line.len < std.math.maxInt(u32));

    return list_marker(line) != null;
}

fn is_heading(line: []const u8) bool {
    assert(line.len < std.math.maxInt(u32));

    if (line.len < 2) return false;
    if (line[0] != '#') return false;
    if (!is_space_or_tab(line[1])) return false;
    return !std.mem.eql(u8, trim_space(line), "#");
}

fn is_old_heading(text: []const u8, lines: []const Slice, off: u32) bool {
    assert(off < lines.len);
    assert(text.len < std.math.maxInt(u32));

    if (off == 0) return false;
    if (off + 2 >= lines.len) return false;
    if (lines[off - 1].start != lines[off - 1].end) return false;
    if (lines[off + 1].start != lines[off + 1].end) return false;
    if (leading_space(lines[off + 2].of(text)).len != 0) return false;

    const line = trim_space(lines[off].of(text));
    if (line.len == 0) return false;

    const first = unicode.decode(line, 0) orelse return false;
    if (!is_upper_letter(first.value)) return false;

    const scalar_last = scalar_last_of(line) orelse return false;
    if (!is_alpha_or_digit(scalar_last)) return false;
    if (has_illegal_heading_char(line)) return false;
    return valid_heading_quotes_and_dots(line);
}

fn is_alpha_or_digit(scalar: u21) bool {
    assert(scalar <= 0x10FFFF);

    if (unicode.is_alphabetic(scalar)) return true;
    return is_digit_scalar(scalar);
}

fn valid_heading_quotes_and_dots(line: []const u8) bool {
    assert(line.len > 0);
    assert(line.len < std.math.maxInt(u32));

    var rest = line;

    for (0..line.len) |_| {
        const at = std.mem.findScalar(u8, rest, '\'') orelse break;

        rest = rest[at + 1 ..];

        const ok = std.mem.eql(u8, rest, "s") or std.mem.startsWith(u8, rest, "s ");
        if (!ok) return false;
    }

    rest = line;

    for (0..line.len) |_| {
        const at = std.mem.findScalar(u8, rest, '.') orelse break;

        rest = rest[at + 1 ..];

        if (rest.len == 0) return false;
        if (rest[0] == ' ') return false;
    }

    return true;
}

fn has_illegal_heading_char(line: []const u8) bool {
    assert(line.len > 0);
    assert(line.len < std.math.maxInt(u32));

    const ascii_bad = ";:!?+*/=[]{}_^&~%#@<\">\\";

    if (std.mem.findAny(u8, line, ascii_bad) != null) return true;
    if (std.mem.find(u8, line, "\xc2\xb0") != null) return true;
    return std.mem.find(u8, line, "\xc2\xa7") != null;
}

fn is_upper_letter(scalar: u21) bool {
    assert(scalar <= 0x10FFFF);

    if (scalar < 0x80) return std.ascii.isUpper(@intCast(scalar));

    return switch (scalar) {
        0x00C0...0x00D6,
        0x00D8...0x00DE,
        0x0391...0x03A1,
        0x03A3...0x03AB,
        0x0400...0x042F,
        => true,
        else => false,
    };
}

fn is_digit_scalar(scalar: u21) bool {
    assert(scalar <= 0x10FFFF);

    if (scalar < 0x80) return std.ascii.isDigit(@intCast(scalar));
    return unicode.is_digit(scalar);
}

fn scalar_last_of(text: []const u8) ?u21 {
    assert(text.len > 0);
    assert(text.len < std.math.maxInt(u32));

    const byte_last = text[text.len - 1];
    if (byte_last < 0x80) return byte_last;

    const scalar = unicode.decode_before(text, @intCast(text.len)) orelse return null;
    return scalar.value;
}

fn all_stars(text: []const u8) bool {
    assert(text.len < std.math.maxInt(u32));

    var i: usize = 0;

    while (i < text.len) : (i += 1) {
        if (text[i] != '\n') continue;

        var j = i + 1;

        while (j < text.len) : (j += 1) {
            if (!is_space_or_tab(text[j])) break;
        }

        if (j < text.len) {
            if (text[j] != '*') return false;
        }
    }

    return true;
}

pub fn is_directive(after: []const u8) bool {
    assert(std.mem.findScalar(u8, after, '\n') == null);

    for (directive_words) |word| {
        if (std.mem.startsWith(u8, after, word)) return true;
    }

    const colon = std.mem.findScalar(u8, after, ':') orelse return false;
    if (colon == 0) return false;
    if (colon + 1 >= after.len) return false;

    for (after[0 .. colon + 2], 0..) |byte, at| {
        if (at == colon) continue;
        if (std.ascii.isLower(byte)) continue;
        if (!std.ascii.isDigit(byte)) return false;
    }

    return true;
}

fn is_space_or_tab(byte: u8) bool {
    return switch (byte) {
        ' ', '\t' => true,
        else => false,
    };
}

fn indented(line: []const u8) bool {
    assert(line.len < std.math.maxInt(u32));

    if (line.len == 0) return false;
    return is_space_or_tab(line[0]);
}

fn leading_space(text: []const u8) []const u8 {
    assert(text.len < std.math.maxInt(u32));

    var i: usize = 0;

    while (i < text.len) : (i += 1) {
        if (!is_space_or_tab(text[i])) break;
    }

    return text[0..i];
}

fn common_prefix(pair: *const struct { left: []const u8, right: []const u8 }) []const u8 {
    assert(pair.left.len < std.math.maxInt(u32));
    assert(pair.right.len < std.math.maxInt(u32));

    const limit = @min(pair.left.len, pair.right.len);
    const diff = std.mem.findDiff(u8, pair.left[0..limit], pair.right[0..limit]) orelse limit;

    return pair.left[0..diff];
}

fn trim_slice(text: []const u8, slice: Slice) Slice {
    assert(slice.start <= slice.end);
    assert(slice.end <= text.len);

    const raw = slice.of(text);
    const lead = trim_start_length(raw);
    const trail = trim_end_length(raw[lead..]);

    return .{
        .end = slice.end - @as(u32, @intCast(trail)),
        .start = slice.start + @as(u32, @intCast(lead)),
    };
}

pub fn trim_space(text: []const u8) []const u8 {
    assert(text.len < std.math.maxInt(u32));

    const lead = trim_start_length(text);
    const trail = trim_end_length(text[lead..]);

    return text[lead .. text.len - trail];
}

pub fn trim_end(text: []const u8) []const u8 {
    assert(text.len < std.math.maxInt(u32));

    return text[0 .. text.len - trim_end_length(text)];
}

fn trim_start_length(text: []const u8) usize {
    assert(text.len < std.math.maxInt(u32));

    var at: usize = 0;

    while (at < text.len) {
        const byte = text[at];

        if (byte < 0x80) {
            if (!is_ascii_go_space(byte)) break;

            at += 1;

            continue;
        }

        const scalar = unicode.decode(text, @intCast(at)) orelse break;
        if (!is_go_space(scalar.value)) break;

        at += scalar.width;
    }

    assert(at <= text.len);

    return at;
}

fn trim_end_length(text: []const u8) usize {
    assert(text.len < std.math.maxInt(u32));

    var end = text.len;

    while (end > 0) {
        const byte = text[end - 1];

        if (byte < 0x80) {
            if (!is_ascii_go_space(byte)) break;

            end -= 1;

            continue;
        }

        const scalar = unicode.decode_before(text, @intCast(end)) orelse break;
        if (!is_go_space(scalar.value)) break;

        end -= scalar.width;
    }

    const result = text.len - end;

    assert(result <= text.len);

    return result;
}

fn is_ascii_go_space(byte: u8) bool {
    return switch (byte) {
        ' ', '\t', '\n', 0x0b, 0x0c, '\r' => true,
        else => false,
    };
}

fn is_go_space(scalar: u21) bool {
    assert(scalar >= 0x80);

    if (scalar == byte_order_mark) return false;
    if (unicode.is_line_terminator(scalar)) return true;
    return unicode.is_whitespace(scalar);
}

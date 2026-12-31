const std = @import("std");
const assert = std.debug.assert;
const Arena = @import("text.zig").Arena;
const Builder = @import("text.zig").Builder;
const Config = @import("shape.zig").Config;
const Indent = @import("shape.zig").Indent;
const LineClasses = @import("classes.zig").LineClasses;
const Lines = @import("text.zig").Lines;
const Shape = @import("shape.zig").Shape;
const contains = @import("text.zig").contains;
const is_blank = @import("text.zig").is_blank;
const is_single_line = @import("text.zig").is_single_line;
const line_first_width = @import("text.zig").line_first_width;
const line_last_width = @import("text.zig").line_last_width;
const prefix_of = @import("text.zig").prefix_of;
const trim = @import("text.zig").trim;
const trim_end = @import("text.zig").trim_end;
const trim_start = @import("text.zig").trim_start;
const trimmed_last_line_width = @import("text.zig").trimmed_last_line_width;
const unicode = @import("../../text.zig").unicode;
const whitespace_at = @import("text.zig").whitespace_at;
pub const Error = error{ Exhausted, Unfit };

pub const Combine = struct {
    extends: bool,
    gap: []const u8,
    next: []const u8,
    previous: []const u8,
    shape: Shape,
};

pub const Commenter = struct {
    arena: *Arena,
    config: *const Config,

    pub fn combined(commenter: *const Commenter, combine: *const Combine) Error![]const u8 {
        assert(combine.shape.valid());
        assert(commenter.config.valid());

        const config = commenter.config;
        const indent = combine.shape.indent;
        const next = combine.next;
        const previous = combine.previous;
        const missed = try commenter.missing(combine.gap, indent);
        const widths = line_last_width(previous, config.tab_spaces) + line_first_width(next);
        var out = commenter.arena.builder();

        try out.push(previous);

        if (missed.len == 0) {
            const joins = previous.len == 0 or next.len == 0 or
                trimmed_last_line_width(previous) == 0;

            const width = widths + @intFromBool(!joins);
            const extends = combine.extends and width <= combine.shape.width;

            if (extends) {
                if (!joins) try out.push_byte(' ');
            } else if (previous.len > 0) {
                try out.push_line(config, indent);
            } else {
                assert(out.length == 0);
            }

            try out.push(next);

            return out.done();
        }

        const slash = std.mem.findScalar(u8, combine.gap, '/') orelse combine.gap.len;
        const same_line = is_single_line(combine.gap[0..slash]);
        const taken = line_last_width(previous, config.tab_spaces) + line_first_width(missed) + 1;
        const beside = same_line and taken <= combine.shape.width;
        const separator_width = if (beside) 1 else 1 + indent.width();

        if (previous.len > 0) try commenter.separated(&out, indent, beside);

        try out.push(missed);

        if (next.len == 0) return out.done();

        const separated_width = if (previous.len > 0) separator_width else 0;
        const width = widths + @as(u32, @intCast(missed.len)) + separated_width + 1;

        const one_line = same_line and
            is_single_line(previous) and
            is_single_line(next) and
            is_single_line(missed) and
            !std.mem.startsWith(u8, missed, "//");

        try commenter.separated(&out, indent, one_line and width <= combine.shape.width);
        try out.push(next);

        return out.done();
    }

    fn lightened(
        commenter: *const Commenter,
        out: *Builder,
        comment: []const u8,
        rewriting: *const Rewriting,
    ) Error!void {
        assert(comment.len <= std.math.maxInt(u32));
        assert(rewriting.indent.valid());

        var lines: Lines = .init(comment);

        for (0..comment.len + 1) |ordinal| {
            const line = lines.next() orelse break;

            if (ordinal > 0) try out.push_line(commenter.config, rewriting.indent);

            const rest = trim_start(line);

            if (std.mem.startsWith(u8, rest, "*")) try out.push_byte(' ');

            try out.push(trimmed_line(rest, rewriting.doc));
        }
    }

    pub fn missing(
        commenter: *const Commenter,
        gap: []const u8,
        indent: Indent,
    ) Error![]const u8 {
        assert(gap.len <= std.math.maxInt(u32));
        assert(indent.valid());

        if (std.mem.findScalar(u8, gap, '/') == null) return "";

        const held = trim(gap);

        assert(held.len > 0);

        return commenter.rewritten(held, &.{ .doc = false, .indent = indent });
    }

    pub fn preserved(
        commenter: *const Commenter,
        text: []const u8,
        indent: Indent,
    ) Error![]const u8 {
        assert(text.len <= std.math.maxInt(u32));
        assert(indent.valid());

        var layout: Layout = .init(text);
        var least: ?u32 = null;
        const first = layout.first() orelse return error.Unfit;

        for (0..text.len + 1) |_| {
            const line = layout.next(commenter.config) orelse break;
            const width = line.counted orelse continue;

            least = @min(least orelse width, width);
        }

        const floor = least orelse return error.Unfit;

        layout = .init(text);
        _ = layout.first();

        var out = commenter.arena.builder();

        try out.push(first);

        for (0..text.len + 1) |_| {
            const line = layout.next(commenter.config) orelse break;

            try out.push_byte('\n');

            if (!line.trimmed) {
                try out.push(line.text);
                continue;
            }

            const width = line.prefix orelse continue;
            const held = indent.width() + (width -| floor);

            try out.push_indent(commenter.config, .of_width(commenter.config, held));
            try out.push(line.text);
        }

        return out.done();
    }

    pub fn recovered(
        commenter: *const Commenter,
        gap: []const u8,
        shape: Shape,
        used_width: u32,
    ) Error![]const u8 {
        assert(gap.len <= std.math.maxInt(u32));
        assert(shape.valid());
        assert(used_width <= std.math.maxInt(u32) / 2);

        const missed = try commenter.missing(gap, shape.indent);
        if (missed.len == 0) return "";

        const slash = std.mem.findScalar(u8, gap, '/') orelse return error.Unfit;
        const width = missed.len + used_width + 1;
        const beside = is_single_line(gap[0..slash]) and width <= commenter.config.width_max;
        var out = commenter.arena.builder();

        try commenter.separated(&out, shape.indent, beside);
        try out.push(missed);

        return out.done();
    }

    pub fn rewritten(
        commenter: *const Commenter,
        text: []const u8,
        rewriting: *const Rewriting,
    ) Error![]const u8 {
        assert(text.len <= std.math.maxInt(u32));
        assert(rewriting.indent.valid());
        assert(commenter.config.valid());

        var out = commenter.arena.builder();
        var rest = text;

        for (0..text.len + 1) |_| {
            const style = style_of(rest);
            const group = group_of(rest, &style);
            const first = rest[0..group.end];
            const preserves = group.bare and style.is_block();
            const spaced = group.bare and !style.is_block();

            if (preserves) {
                const held = try commenter.preserved(first, rewriting.indent);

                try out.push(held);
            } else {
                try commenter.lightened(&out, first, rewriting);
            }

            if (group.end == rest.len) break;

            rest = trim_start(rest[group.end..]);

            try out.push_byte('\n');

            if (spaced) try out.push_byte('\n');

            try out.push_indent(commenter.config, rewriting.indent);

            if (rest.len == 0) break;
        }

        return out.done();
    }

    fn separated(
        commenter: *const Commenter,
        out: *Builder,
        indent: Indent,
        beside: bool,
    ) Error!void {
        assert(indent.valid());

        if (beside) {
            try out.push_byte(' ');
        } else {
            try out.push_line(commenter.config, indent);
        }
    }
};

pub const Rewriting = struct {
    doc: bool,
    indent: Indent,
};

pub const Style = union(enum) {
    custom: []const u8,
    doc,
    double_bullet,
    double_slash,
    exclamation,
    single_bullet,
    triple_slash,

    fn eql(style: *const Style, other: *const Style) bool {
        if (std.meta.activeTag(style.*) != std.meta.activeTag(other.*)) return false;

        return switch (style.*) {
            .custom => |held| std.mem.eql(u8, held, other.custom),
            else => true,
        };
    }

    pub fn is_block(style: *const Style) bool {
        return switch (style.*) {
            .double_bullet, .exclamation, .single_bullet => true,
            .custom, .doc, .double_slash, .triple_slash => false,
        };
    }

    fn start(style: *const Style) []const u8 {
        assert(style.* != .custom or style.custom.len > "//".len);

        return switch (style.*) {
            .custom => |held| trim_end(held),
            .doc => "//!",
            .double_bullet => "/**",
            .double_slash => "//",
            .exclamation => "/*!",
            .single_bullet => "/*",
            .triple_slash => "///",
        };
    }
};

const Group = struct {
    bare: bool,
    end: usize,
};

const Layout = struct {
    lines: LineClasses,
    literal: bool,
    veto: bool,

    const Line = struct {
        counted: ?u32,
        prefix: ?u32,
        text: []const u8,
        trimmed: bool,
    };

    fn init(text: []const u8) Layout {
        assert(text.len <= std.math.maxInt(u32));

        return .{ .lines = .init(text), .literal = false, .veto = false };
    }

    fn first(layout: *Layout) ?[]const u8 {
        assert(!layout.literal);
        assert(!layout.veto);

        const line = layout.lines.next() orelse return null;

        layout.literal = layout.splits_literal(&line);

        return if (line.class.is_string()) line.text else trim_end(line.text);
    }

    fn next(layout: *Layout, config: *const Config) ?Line {
        assert(config.valid());

        const line = layout.lines.next() orelse return null;
        const inside = line.class == .string or line.class == .comment_string;
        const veto = inside and !std.mem.endsWith(u8, line.text, "\\");
        const kept = layout.literal or layout.veto or veto;
        const blank = is_blank(line.text);
        const prefix = if (blank) null else prefix_of(line.text, config.tab_spaces).width;

        const uncounted = layout.literal or switch (line.class) {
            .comment_string, .comment_string_end, .string, .string_end => true,
            else => false,
        };

        layout.literal = layout.splits_literal(&line);
        layout.veto = veto;

        return .{
            .counted = if (uncounted) null else prefix,
            .prefix = prefix,
            .text = if (kept)
                line.text
            else if (line.class.is_string())
                trim_start(line.text)
            else
                trim(line.text),
            .trimmed = !kept,
        };
    }

    fn splits_literal(layout: *const Layout, line: *const LineClasses.Line) bool {
        assert(line.text.len <= layout.lines.classes.text.len);

        const escapes = line.text.len - std.mem.trimEnd(u8, line.text, "\\").len;
        const continued = escapes % 2 == 1 and layout.lines.classes.status == .string;

        return line.class.is_string() and !continued;
    }
};

fn block_group_of(text: []const u8, style: *const Style) Group {
    assert(text.len <= std.math.maxInt(u32));
    assert(style.is_block());

    var bare = false;
    var closers = std.mem.count(u8, text, "*/");
    var end: usize = 0;
    var lines: Lines = .init(text);

    for (0..text.len + 1) |ordinal| {
        const line = lines.next() orelse break;

        end += line_length(&.{ .line = line, .rest = text[end..] });

        var held = trim_start(line);

        const leads = std.mem.startsWith(u8, held, "*") or
            std.mem.startsWith(u8, held, "//") or
            std.mem.startsWith(u8, held, "/*");

        if (!leads) bare = true;
        if (ordinal == 0) held = held[@min(held.len, style.start().len)..];

        if (std.mem.endsWith(u8, held, "*/")) {
            closers -|= 1;
            if (closers == 0) break;
        }
    }

    assert(end <= text.len);

    return .{ .bare = bare, .end = end };
}

fn custom_opener(text: []const u8) []const u8 {
    assert(text.len > 0);

    var lines: Lines = .init(text);
    const line = lines.next() orelse return "";
    const space = std.mem.findScalar(u8, line, ' ') orelse return line;

    assert(space < line.len);

    return line[0 .. space + 1];
}

fn group_of(text: []const u8, style: *const Style) Group {
    assert(text.len <= std.math.maxInt(u32));
    assert(style.start().len > 0);

    if (style.is_block()) return block_group_of(text, style);

    var bare = false;
    var end: usize = 0;
    var lines: Lines = .init(text);

    for (0..text.len + 1) |_| {
        const line = lines.next() orelse break;
        const held = trim_start(line);

        if (held.len == 0) {
            bare = true;
            break;
        }

        const same = std.mem.startsWith(u8, held, style.start()) or style_of(held).eql(style);
        if (!same) break;

        end += line_length(&.{ .line = line, .rest = text[end..] });
    }

    assert(end <= text.len);

    return .{ .bare = bare, .end = end };
}

fn is_custom(text: []const u8) bool {
    if (!std.mem.startsWith(u8, text, "//")) return false;
    if (text.len == 2) return false;

    assert(text.len <= std.math.maxInt(u32));

    const scalar = unicode.decode(text, 2) orelse return false;
    if (unicode.is_alphanumeric(scalar.value)) return false;

    return whitespace_at(text, 2) == 0;
}

pub fn is_last_block(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const held = std.mem.endsWith(u8, trim_end(text), "*/");

    if (held) assert(contains(&.{ .needle = "*/", .text = text }));

    return held;
}

fn line_length(options: *const struct { line: []const u8, rest: []const u8 }) usize {
    assert(options.line.len <= options.rest.len);

    if (options.rest.len == options.line.len) return options.line.len;

    const held = options.line.len + @as(
        usize,
        if (options.rest[options.line.len] == '\r')
            2
        else
            1,
    );

    assert(held <= options.rest.len);

    return held;
}

pub fn style_of(text: []const u8) Style {
    assert(text.len <= std.math.maxInt(u32));

    const doubled = std.mem.startsWith(u8, text, "/**") and !std.mem.startsWith(u8, text, "/**/");
    if (doubled) return .double_bullet;
    if (std.mem.startsWith(u8, text, "/*!")) return .exclamation;
    if (std.mem.startsWith(u8, text, "/*")) return .single_bullet;

    const tripled = std.mem.startsWith(u8, text, "///") and !std.mem.startsWith(u8, text, "////");
    if (tripled) return .triple_slash;
    if (std.mem.startsWith(u8, text, "//!")) return .doc;
    if (is_custom(text)) return .{ .custom = custom_opener(text) };
    return .double_slash;
}

fn trimmed_line(line: []const u8, doc: bool) []const u8 {
    assert(line.len <= std.math.maxInt(u32));

    const broken = doc and std.mem.endsWith(u8, line, "  ");
    if (broken) return line;

    const held = trim_end(line);

    assert(held.len <= line.len);

    return held;
}

const std = @import("std");
const assert = std.debug.assert;
const Arena = @import("text.zig").Arena;
const Builder = @import("text.zig").Builder;
const Commenter = @import("comment.zig").Commenter;
const Config = @import("shape.zig").Config;
const Error = @import("comment.zig").Error;
const Range = @import("unit.zig").Range;
const Shape = @import("shape.zig").Shape;
const contains = @import("text.zig").contains;
const find_comment_end = @import("classes.zig").find_comment_end;
const find_uncommented = @import("classes.zig").find_uncommented;
const is_single_line = @import("text.zig").is_single_line;
const line_first_width = @import("text.zig").line_first_width;
const line_last = @import("text.zig").line_last;
const line_last_width = @import("text.zig").line_last_width;
const newline_count = @import("text.zig").newline_count;
const starts_with_newline = @import("text.zig").starts_with_newline;
const trim = @import("text.zig").trim;
const trim_start = @import("text.zig").trim_start;
const whitespace_at = @import("text.zig").whitespace_at;
const width_of = @import("text.zig").width_of;

pub const Item = struct {
    kind: Item.Kind = .none,
    leading: ?[]const u8 = null,
    leading_same_line: bool = false,
    node: u32 = 0,
    range: Range = .{ .end = 0, .start = 0 },
    spaced: bool = false,
    text: ?[]const u8,
    trailing: ?[]const u8 = null,
    unit: u32 = 0,
    wider: u32 = 0,

    pub const Kind = enum {
        argument,
        capture,
        expression,
        field,
        generic,
        macro_expression,
        macro_item,
        macro_keyword,
        macro_pattern,
        macro_type,
        meta,
        none,
        pattern,
        pattern_field,
        type,
    };

    pub fn has_comment(item: *const Item) bool {
        return item.leading != null or item.trailing != null;
    }

    pub fn has_line_comment(item: *const Item) bool {
        if (item.leading) |comment| {
            if (std.mem.startsWith(u8, trim_start(comment), "//")) return true;
        }

        const comment = item.trailing orelse return false;

        return std.mem.startsWith(u8, trim_start(comment), "//");
    }

    pub fn inner(item: *const Item) []const u8 {
        return item.text orelse "";
    }

    fn is_different_group(item: *const Item) bool {
        if (!is_single_line(item.inner())) return true;
        if (item.leading != null) return true;

        const comment = item.trailing orelse return false;

        return !is_single_line(comment);
    }

    pub fn is_multiline(item: *const Item) bool {
        if (!is_single_line(item.inner())) return true;

        if (item.leading) |comment| {
            if (!is_single_line(comment)) return true;
        }

        const comment = item.trailing orelse return false;

        return !is_single_line(comment);
    }

    fn is_substantial(item: *const Item) bool {
        if (item.inner().len > 0) return true;

        if (item.leading) |comment| {
            if (comment.len > 0) return true;
        }

        const comment = item.trailing orelse return false;

        return comment.len > 0;
    }

    pub fn total_width(item: *const Item) u32 {
        const held = comment_width(item.leading) +
            comment_width(item.trailing) +
            width_of(item.inner());

        assert(held < std.math.maxInt(u32));

        return held;
    }
};

pub const Gaps = struct {
    arena: *Arena,
    commas: bool = false,
    end: u32,
    separator: []const u8 = ",",
    source: []const u8,
    start: u32,
    terminator: []const u8,
};

pub const Layout = struct {
    aligned: bool = true,
    ends_with_newline: bool = true,
    front: bool = false,
    nested: bool = false,
    preserves_newline: bool = false,
    separator: []const u8 = ",",
    shape: Shape,
    tactic: Tactic,
    trailing: Trailing = .never,

    fn front_placed(layout: *const Layout) bool {
        if (!layout.front) return false;
        if (layout.tactic == .vertical) return true;

        return !std.mem.eql(u8, layout.separator, ",");
    }

    fn needs_trailing(layout: *const Layout) bool {
        const vertical = layout.tactic == .vertical;

        return switch (layout.trailing) {
            .always => true,
            .never => vertical and layout.front,
            .vertical => vertical,
        };
    }
};

pub const Literal = struct {
    horizontal: ?Shape,
    vertical: Shape,

    pub fn init(
        shape: Shape,
        config: *const Config,
        options: struct { prefix: u32, suffix: u32 },
    ) Literal {
        assert(shape.valid());
        assert(options.prefix <= std.math.maxInt(u16));
        assert(options.suffix <= std.math.maxInt(u16));

        const deeper = shape.block_indent(config.tab_spaces);
        const taken = options.prefix + options.suffix;

        const horizontal: ?Shape = if (shape.width < taken)
            null
        else
            .legacy(@min(shape.width - taken, config.literal_width), shape.indent);

        return .{ .horizontal = horizontal, .vertical = deeper.with_width_max(config) };
    }

    pub fn shape_for(literal: *const Literal, tactic: Tactic) Shape {
        assert(literal.vertical.valid());

        if (tactic == .horizontal) return literal.horizontal.?;
        return literal.vertical;
    }

    pub fn tactic_for(literal: *const Literal, items: []const Item) Tactic {
        assert(items.len <= std.math.maxInt(u32));
        assert(literal.vertical.valid());

        const horizontal = literal.horizontal orelse return .vertical;

        return tactic_of(items, .horizontal_vertical, .{
            .separator_width = separator_comma,
            .width = horizontal.width,
        });
    }
};

pub const Tactic = union(enum) {
    horizontal,
    mixed,
    special: u32,
    vertical,
};

pub const Trailing = enum { always, never, vertical };

pub const Wanted = union(enum) {
    horizontal,
    horizontal_vertical,
    limited: u32,
    mixed,
    vertical,
};

const Writer = struct {
    commenter: *const Commenter,
    items: []const Item,
    layout: *const Layout,
    line_length: u32,
    nested_last: bool,
    out: Builder,
    trailed_last: bool,
    trails: bool,
    width_most: ?u32,

    const Place = struct {
        first: bool,
        index: usize,
        inner: []const u8,
        last: bool,
        separate: bool,
    };

    fn break_line(writer: *Writer) error{Exhausted}!void {
        const indent = writer.layout.shape.indent;

        assert(indent.valid());

        try writer.out.push_line(writer.commenter.config, indent);
    }

    fn item_write(writer: *Writer, index: usize) Error!void {
        assert(index < writer.items.len);

        const item = &writer.items[index];
        const layout = writer.layout;
        const front = layout.front_placed();
        const last = index + 1 == writer.items.len;

        var place: Place = .{
            .first = index == 0,
            .index = index,
            .inner = item.text orelse return error.Unfit,
            .last = last,
            .separate = if (front) index > 0 else !last or writer.trails,
        };

        const separator_width = if (place.separate) width_of(layout.separator) else 0;

        if (!item.is_substantial()) return;

        try writer.lead(item, &place, separator_width);
        try writer.leading_write(item, &place, separator_width);

        const horizontal = layout.tactic == .horizontal;
        const led = place.separate and front and !place.first;
        const separated = place.separate and !front;
        const trailed = item.trailing != null and !horizontal;
        const vertical = layout.tactic == .vertical;

        if (led) {
            try writer.out.push(trim(layout.separator));
            try writer.out.push_byte(' ');
        }

        try writer.out.push(place.inner);

        if (item.trailing) |comment| {
            if (horizontal) {
                const rewritten = try writer.commenter.rewritten(comment, &.{
                    .doc = false,
                    .indent = .empty,
                });

                try writer.out.push_byte(' ');
                try writer.out.push(rewritten);
            }
        }

        if (separated) try writer.out.push(layout.separator);

        if (trailed) {
            try writer.trailing_write(item, &place, separator_width);
        } else {
            writer.width_most = null;
        }

        const spaced = layout.preserves_newline and vertical and item.spaced and !last;

        if (spaced) {
            writer.width_most = null;
            try writer.out.push_byte('\n');
        }

        writer.trailed_last = item.trailing != null;
        writer.nested_last = contains(&.{ .needle = "::", .text = place.inner });
    }

    fn lead(
        writer: *Writer,
        item: *const Item,
        place: *Place,
        separator_width: u32,
    ) Error!void {
        assert(place.index < writer.items.len);
        assert(separator_width <= 8);

        switch (writer.layout.tactic) {
            .horizontal => if (!place.first) try writer.out.push_byte(' '),
            .mixed => try writer.lead_mixed(item, place, separator_width),
            .special => |before| {
                const breaks = place.index == before or place.index == before + 1;

                if (place.first) {
                    assert(place.index == 0);
                } else if (breaks) {
                    try writer.break_line();
                } else {
                    try writer.out.push_byte(' ');
                }
            },
            .vertical => {
                if (place.first) return;
                if (place.inner.len == 0) return;
                if (writer.out.length == 0) return;

                try writer.break_line();
            },
        }
    }

    fn lead_mixed(
        writer: *Writer,
        item: *const Item,
        place: *Place,
        separator_width: u32,
    ) Error!void {
        assert(place.index < writer.items.len);
        assert(separator_width <= 8);

        const layout = writer.layout;
        const total = item.total_width() + separator_width;
        const length = writer.line_length;
        const full = length > 0 and length + 1 + total > layout.shape.width;

        const nested = layout.nested and
            (writer.nested_last or (!place.first and contains(&.{
                .needle = "::",
                .text = place.inner,
            })));

        const breaks = full or nested or writer.trailed_last;
        const ends = place.last and layout.ends_with_newline;

        if (breaks) {
            try writer.break_line();
            writer.line_length = 0;

            if (layout.ends_with_newline) writer.trails = true;
        } else if (length > 0) {
            try writer.out.push_byte(' ');
            writer.line_length += 1;
        } else {
            assert(length == 0);
        }

        if (ends) place.separate = layout.trailing != .never;

        writer.line_length += total;
    }

    fn leading_write(
        writer: *Writer,
        item: *const Item,
        place: *const Place,
        separator_width: u32,
    ) Error!void {
        assert(place.index < writer.items.len);
        assert(separator_width <= 8);

        const layout = writer.layout;
        const comment = item.leading orelse return;

        const rewritten = try writer.commenter.rewritten(comment, &.{
            .doc = false,
            .indent = layout.shape.indent,
        });

        try writer.out.push(rewritten);
        writer.width_most = null;

        if (place.inner.len == 0) return;
        if (layout.tactic == .horizontal) return writer.out.push_byte(' ');

        const total = item.total_width() + separator_width + 1;
        const beside = item.leading_same_line and total <= layout.shape.width;

        if (beside) {
            try writer.out.push_byte(' ');
        } else {
            try writer.break_line();
            writer.line_length = width_of(place.inner);
        }
    }

    fn trailing_offset(writer: *const Writer, place: *const Place, separator_width: u32) u32 {
        assert(place.index < writer.items.len);
        assert(separator_width <= 8);

        const item = &writer.items[place.index];
        const line = if (item.is_multiline()) line_last(place.inner) else place.inner;
        const width = width_of(line) + separator_width;
        const indent = writer.layout.shape.indent.width();

        const indented = line.len >= indent and for (line[0..indent]) |byte| {
            if (byte != ' ') break false;
        } else true;

        const offset = if (indented) width - indent else width;

        assert(offset <= width);

        return offset;
    }

    fn trailing_rewritten(
        writer: *Writer,
        comment: []const u8,
        place: *const Place,
        separator_width: u32,
    ) Error![]const u8 {
        assert(comment.len <= std.math.maxInt(u32));
        assert(place.index < writer.items.len);
        assert(separator_width <= 8);

        const single = is_single_line(place.inner);
        const measured = writer.width_most == null and single and !place.last;

        if (measured) {
            const config = writer.commenter.config;

            const taken = line_last_width(writer.out.done(), config.tab_spaces) +
                line_first_width(trim(comment));

            writer.width_most = width_most_of(writer.items[place.index..], taken, config);
        }

        var indent = writer.layout.shape.indent;

        if (starts_with_newline(comment)) {
            assert(indent.valid());
        } else if (writer.width_most) |most| {
            indent.alignment += most + 2;
        } else {
            indent.alignment += writer.trailing_offset(place, separator_width) + 1;
        }

        return writer.commenter.rewritten(trim_start(comment), &.{
            .doc = false,
            .indent = indent,
        });
    }

    fn trailing_write(
        writer: *Writer,
        item: *const Item,
        place: *const Place,
        separator_width: u32,
    ) Error!void {
        assert(separator_width <= 8);
        assert(place.index < writer.items.len);
        assert(item.trailing != null);

        const comment = item.trailing.?;
        const config = writer.commenter.config;
        const layout = writer.layout;
        var rewritten = try writer.trailing_rewritten(comment, place, separator_width);

        if (starts_with_newline(comment)) {
            try writer.break_line();
        } else {
            if (layout.aligned) {
                const inner_width = width_of(place.inner);
                var padding = (writer.width_most orelse 0) -| inner_width;

                const reach = line_first_width(rewritten) +
                    line_last_width(writer.out.done(), config.tab_spaces) +
                    padding + 1;

                if (reach > config.width_max) {
                    writer.width_most = null;
                    rewritten = try writer.trailing_rewritten(comment, place, separator_width);
                    padding = (writer.width_most orelse 0) -| inner_width;
                }

                try writer.out.push_repeated(' ', padding + 1);
            }

            const unpaired = place.last and
                writer.width_most != null and
                !place.separate and
                layout.separator.len > 0;

            const spaced = unpaired or !layout.aligned;
            if (spaced) try writer.out.push_byte(' ');
        }

        if (!is_single_line(rewritten)) writer.width_most = null;

        try writer.out.push(rewritten);
    }
};

pub const separator_bar: u32 = 3;
pub const separator_comma: u32 = 2;

fn block_open_of(gap: []const u8) ?usize {
    const open = std.mem.find(u8, gap, "/*") orelse return null;
    const slash = std.mem.findScalar(u8, gap, '/').?;

    assert(slash <= open);

    return if (slash < open) null else open;
}

fn comma_skipped(gap: []const u8) []const u8 {
    assert(gap.len <= std.math.maxInt(u32));

    const text = trim_start(gap);

    assert(text.len <= gap.len);

    return std.mem.cutPrefix(u8, text, ",") orelse gap;
}

fn comment_end_between(gap: []const u8, gaps: *const Gaps) u32 {
    assert(gap.len <= std.math.maxInt(u32));

    const newline = std.mem.findScalar(u8, gap, '\n');
    const line_end: u32 = @intCast(if (newline) |at| at + 1 else gap.len);

    assert(gaps.separator.len > 0);
    assert(line_end <= gap.len);

    const separator = find_uncommented(&.{ .needle = gaps.separator, .text = gap }) orelse {
        return if (newline == null) 0 else line_end;
    };

    const after = separator + 1;
    const open = block_open_of(gap) orelse line_end;
    const beyond = newline == null and open > separator;

    const end = if (open >= line_end)
        if (line_end > after) line_end else gap.len
    else if (beyond)
        after
    else
        @max(open + (find_comment_end(gap[open..]) orelse gap.len - open), after);

    assert(end <= gap.len);

    return @intCast(end);
}

fn comment_end_last(gap: []const u8, gaps: *const Gaps) usize {
    assert(gap.len <= std.math.maxInt(u32));
    assert(gaps.terminator.len <= 8);

    if (gaps.terminator.len == 0) return 0;

    const end = find_uncommented(&.{ .needle = gaps.terminator, .text = gap }) orelse gap.len;

    assert(end <= gap.len);

    return end;
}

fn comment_end_of(gap: []const u8, gaps: *const Gaps, last: bool) usize {
    assert(gap.len <= std.math.maxInt(u32));
    assert(gaps.separator.len > 0);

    const end = if (last) comment_end_last(gap, gaps) else comment_end_between(gap, gaps);

    assert(end <= gap.len);

    return end;
}

fn comment_width(held: ?[]const u8) u32 {
    assert(held == null or held.?.len <= std.math.maxInt(u32) / 2);

    const comment = trim(held orelse return 0);

    assert(comment.len <= std.math.maxInt(u32) / 2);

    if (comment.len == 0) return 0;

    return @as(u32, @intCast(comment.len)) + 6;
}

fn gap_of(source: []const u8, bounds: struct { end: u32, start: u32 }) []const u8 {
    assert(bounds.start <= source.len);
    assert(bounds.end <= source.len);

    return source[@min(bounds.start, bounds.end)..@max(bounds.start, bounds.end)];
}

pub fn gaps_fill(items: []Item, gaps: *const Gaps) error{Exhausted}!void {
    assert(items.len <= std.math.maxInt(u32));
    assert(gaps.start <= gaps.source.len);
    assert(gaps.end <= gaps.source.len);

    var start = gaps.start;

    for (items, 0..) |*item, index| {
        const last = index + 1 == items.len;
        const next = if (last) gaps.end else items[index + 1].range.start;
        const before = gap_of(gaps.source, .{ .end = item.range.start, .start = start });

        try leading_fill(item, if (gaps.commas) comma_skipped(before) else before, gaps);

        const gap = gap_of(gaps.source, .{ .end = next, .start = item.range.end });
        const end = comment_end_of(gap, gaps, last);

        item.spaced = is_spaced(gap, end);
        item.trailing = trailing_of(&.{ .gap = gap[0..end], .separator = gaps.separator }, last);
        start = item.range.end + @as(u32, @intCast(end));

        if (item.trailing) |text| item.trailing = try unseparated(text, gaps);
    }
}

fn is_spaced(gap: []const u8, end: usize) bool {
    assert(end <= gap.len);

    if (end == 0) return false;

    const rest = gap[end - 1 ..];
    const newline = std.mem.findScalar(u8, rest, '\n') orelse return false;
    var at = newline;

    for (newline..rest.len) |_| {
        const width = whitespace_at(rest, at);
        if (width == 0) break;

        at += width;
    }

    return newline_count(rest[newline..at]) > 1;
}

fn leading_fill(item: *Item, gap: []const u8, gaps: *const Gaps) error{Exhausted}!void {
    assert(gap.len <= std.math.maxInt(u32));

    const comment = try unseparated(trim(gap), gaps);

    assert(comment.len <= gap.len + 1);

    const opens = std.mem.startsWith(u8, comment, "//") or std.mem.startsWith(u8, comment, "/*");

    if (std.mem.endsWith(u8, comment, "*/")) {
        const slash = std.mem.findScalarLast(u8, gap, '/').?;

        item.leading = comment;
        item.leading_same_line = is_single_line(gap[slash..]);
    } else if (opens) {
        item.leading = comment;
        item.leading_same_line = false;
    } else {
        item.leading = null;
        item.leading_same_line = false;
    }
}

pub fn literal_layout(shape: Shape, tactic: Tactic, bare: bool) Layout {
    assert(shape.valid());

    return .{
        .ends_with_newline = tactic == .vertical,
        .preserves_newline = true,
        .shape = shape,
        .tactic = tactic,
        .trailing = if (bare) .never else .vertical,
    };
}

pub fn tactic_of(
    items: []const Item,
    wanted: Wanted,
    options: struct { separator_width: u32, width: u32 },
) Tactic {
    assert(options.separator_width == separator_bar or options.separator_width == separator_comma);
    assert(items.len <= std.math.maxInt(u32));

    for (items) |*item| {
        if (item.has_line_comment()) return .vertical;
    }

    const limit = switch (wanted) {
        .horizontal => return .horizontal,
        .vertical => return .vertical,
        .limited => |held| @min(options.width, held),
        .horizontal_vertical, .mixed => options.width,
    };

    var total: u64 = @as(u64, options.separator_width) * (items.len -| 1);

    for (items) |*item| total += item.total_width();

    const single = for (items) |*item| {
        if (item.is_multiline()) break false;
    } else true;

    const fitting = single and total <= limit;
    if (fitting) return .horizontal;

    return if (wanted == .mixed) .mixed else .vertical;
}

fn trailing_of(
    options: *const struct { gap: []const u8, separator: []const u8 },
    last: bool,
) ?[]const u8 {
    assert(options.gap.len <= std.math.maxInt(u32));
    assert(options.separator.len > 0);

    const comment = trailing_text(
        &.{ .gap = trim(options.gap), .separator = options.separator },
        last,
    );

    const text = trim(comment);
    const opens = std.mem.startsWith(u8, text, "//") or std.mem.startsWith(u8, text, "/*");

    return if (opens) comment else null;
}

fn trailing_text(
    options: *const struct { gap: []const u8, separator: []const u8 },
    last: bool,
) []const u8 {
    assert(options.gap.len <= std.math.maxInt(u32));
    assert(options.separator.len > 0);

    const blanks = " \t";
    if (std.mem.startsWith(u8, options.gap, ",")) return std.mem.trim(u8, options.gap[1..], blanks);
    if (std.mem.startsWith(u8, options.gap, ":")) return std.mem.trim(u8, options.gap[1..], blanks);

    if (std.mem.cutPrefix(u8, options.gap, options.separator)) |rest| {
        return std.mem.trim(u8, rest, blanks);
    }

    const line = line_last(options.gap);
    const ends = std.mem.endsWith(u8, options.gap, options.separator);
    const commented = last and ends and std.mem.startsWith(u8, trim(line), "//");
    const lined = std.mem.startsWith(u8, options.gap, "//") and is_single_line(options.gap);
    if (commented) return std.mem.trim(u8, options.gap, blanks);
    if (lined) return options.gap;
    if (ends) return std.mem.trim(u8, options.gap[0 .. options.gap.len - 1], blanks);
    return options.gap;
}

fn unseparated(text: []const u8, gaps: *const Gaps) error{Exhausted}![]const u8 {
    assert(text.len <= std.math.maxInt(u32));
    assert(gaps.separator.len > 0);

    const separator = if (gaps.commas) "," else gaps.separator;
    const at = find_uncommented(&.{ .needle = separator, .text = text }) orelse return text;
    const blanks = " \t";
    const before = std.mem.trimEnd(u8, text[0..at], blanks);
    const after = std.mem.trimStart(u8, text[at + separator.len ..], blanks);
    const alone = before.len == 0 or after.len == 0;
    const lined = std.mem.endsWith(u8, before, "\n") or std.mem.startsWith(u8, after, "\n");
    const tight = alone or lined;
    const held = try gaps.arena.joined(&.{ before, if (tight) "" else " ", after });

    assert(held.len <= text.len);

    return trim(held);
}

fn wider_fill(items: []Item) void {
    assert(items.len <= std.math.maxInt(u32));

    for (0..items.len) |offset| {
        const index = items.len - 1 - offset;
        const item = &items[index];
        const width = width_of(item.inner());

        item.wider = 0;

        if (offset == 0) continue;
        if (item.spaced) continue;
        if (items[index + 1].is_different_group()) continue;
        if (items[index + 1].trailing == null) continue;

        var at = index + 1;

        for (0..items.len) |_| {
            if (width_of(items[at].inner()) > width) {
                item.wider = @intCast(at - index);
                break;
            }

            if (items[at].wider == 0) break;

            at += items[at].wider;
        }

        assert(index + item.wider < items.len);
    }
}

fn width_most_of(items: []const Item, taken: u32, config: *const Config) u32 {
    assert(taken <= std.math.maxInt(u32) / 2);
    assert(items.len > 0);
    assert(config.valid());

    var at: usize = 0;
    var most = width_of(items[0].inner());

    for (0..items.len) |_| {
        if (items[at].wider == 0) break;

        at += items[at].wider;

        const width = width_of(items[at].inner());
        if (width + taken > config.width_max) break;

        assert(width > most);

        most = width;
    }

    return most;
}

pub fn written(
    commenter: *const Commenter,
    items: []Item,
    layout: *const Layout,
) Error![]const u8 {
    assert(items.len <= std.math.maxInt(u32));
    assert(layout.shape.valid());
    assert(commenter.config.valid());

    var writer: Writer = .{
        .commenter = commenter,
        .items = items,
        .layout = layout,
        .line_length = 0,
        .nested_last = false,
        .out = commenter.arena.builder(),
        .trailed_last = false,
        .trails = layout.needs_trailing(),
        .width_most = null,
    };

    wider_fill(items);

    for (0..items.len) |index| try writer.item_write(index);

    return writer.out.done();
}

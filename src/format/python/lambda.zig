const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Comment = @import("comment.zig").Comment;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Measure = @import("../python.zig").Measure;
const Range = @import("../python.zig").Range;
const Scoped = @import("../python.zig").Scoped;
const assignment = @import("assignment.zig");
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const elided = @import("elided.zig");
const expansion = @import("expansion.zig");
const forces_break = @import("head.zig").forces_break;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const is_unary = @import("../python.zig").is_unary;
const item = @import("item.zig");
const onset = @import("onset.zig");
const priority_comma = @import("../python.zig").priority_comma;
const priority_dot = @import("../python.zig").priority_dot;
const suffix = @import("suffix.zig");

pub const Lambda = struct {
    body: u32,
    colon: u32,
    end: u32,
    keyword: u32,
    last: u32,
    origin: ?Origin = null,
    paired: bool = false,

    pub fn at(emitter: *const Emitter, range: Range) ?Lambda {
        assert(range.start < range.end);
        assert(emitter.raw[range.start] == .lambda_keyword);

        const colon = onset.lambda_colon(emitter, range) orelse return null;
        const trimmed: Range = .{
            .end = onset.rider_trimmed(emitter, .{ .end = range.end, .start = colon }),
            .start = colon,
        };
        const end = item.target_as(emitter, trimmed) orelse trimmed.end;
        const bounds: Range = .{ .end = end, .start = colon };
        const body = emitter.next_token(bounds) orelse return null;
        const last = emitter.prior_token(bounds) orelse return null;

        assert(body <= last);
        assert(last < end);

        return .{ .body = body, .colon = colon, .end = end, .keyword = range.start, .last = last };
    }

    pub fn omits(held: *const Lambda, emitter: *const Emitter) bool {
        assert(held.keyword < held.colon);
        assert(held.last < held.end);

        const origin = held.origin_of(emitter) orelse return true;
        const limit = emitter.line_width -| held.trailing(emitter);
        const measured = emitter.measured(.{ .first = origin.first, .last = held.last });
        const width = origin.column + measured - @intFromBool(held.paired);
        const forced = forces_break(emitter, .{ .end = held.end, .start = held.keyword });
        const whole = width <= limit and !forced;
        if (whole) return true;
        if (held.spills(emitter)) return false;
        if (!held.opens(emitter)) return false;
        if (!held.defaults_omit(emitter)) return false;
        return held.segments_fit(emitter, origin, limit);
    }

    fn omits_valued(held: *const Lambda, emitter: *const Emitter) bool {
        assert(held.keyword < held.colon);
        assert(held.last < held.end);

        const origin = held.origin_of(emitter) orelse return true;
        const flat = emitter.indent * emitter.indent_width;
        const reached = emitter.measured(.{ .first = origin.first, .last = held.colon });
        const header = origin.column + reached + blank_columns - @intFromBool(held.paired);
        if (header > emitter.line_width) return false;
        if (held.header_breaks(emitter)) return false;
        if (header + held.opening_noted(emitter) > emitter.line_width) return false;
        if (!held.notes_fit(emitter)) return false;

        const noted = held.trailing(emitter);
        if (noted == 0) return true;

        const empty = held.encloses(emitter) and
            !emitter.filled(.{ .ceiling = held.end, .position = held.body });

        const resumed = if (empty) header + empty_columns else flat + paren_columns;

        return resumed + noted <= emitter.line_width;
    }

    fn header_breaks(held: *const Lambda, emitter: *const Emitter) bool {
        assert(held.keyword < held.colon);
        assert(held.colon < emitter.tokens.len);

        for (held.keyword..held.colon) |scan| {
            if (emitter.raw[scan] == .comment) return true;

            const bytes = emitter.tokens[scan].text(emitter.source);
            if (std.mem.findScalar(u8, bytes, '\n') != null) return true;
        }

        return false;
    }

    fn defaults_omit(held: *const Lambda, emitter: *const Emitter) bool {
        assert(held.keyword < held.colon);
        assert(is_close(emitter.raw[held.last]));

        var count: u32 = 0;
        var default: ?u32 = null;
        var depth: u32 = 0;
        var found: u8 = 0;

        for (held.keyword + 1..held.colon + 1) |index| {
            const scan: u32 = @intCast(index);
            const kind = emitter.raw[scan];

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;
            if (depth > 0) continue;

            if (kind == .equal) default = default orelse scan + 1;

            const ends = kind == .comma or scan == held.colon;
            if (!ends) continue;

            const start = default orelse continue;
            const split = emitter.splits_from(.{ .end = scan, .start = start });

            if (split.found > found) count = 0;
            if (split.found >= found) count += split.count;

            default = null;
            found = @max(found, split.found);
        }

        if (found <= priority_dot) return true;
        if (count > 1) return false;
        return held.ends_filled(emitter);
    }

    fn encloses(held: *const Lambda, emitter: *const Emitter) bool {
        assert(held.body <= held.last);
        assert(held.last < emitter.tokens.len);

        if (!is_open(emitter.raw[held.body])) return false;
        return emitter.closed_at(held.body) == held.last;
    }

    fn ends_filled(held: *const Lambda, emitter: *const Emitter) bool {
        assert(held.body <= held.last);
        assert(is_close(emitter.raw[held.last]));

        const opening = emitter.opened_at(held.last) orelse return false;
        if (!emitter.filled(.{ .ceiling = held.last + 1, .position = opening })) return false;
        if (opening == held.body) return true;
        return emitter.raw[held.last] == .paren_close;
    }

    fn notes_fit(held: *const Lambda, emitter: *const Emitter) bool {
        assert(held.body <= held.last);
        assert(held.last < emitter.tokens.len);

        const end = held.last + 1;
        const body = emitter.raw[held.body..end];
        if (std.mem.findScalar(Kind, body, .comment) == null) return true;

        const split = emitter.splits_from(.{ .end = end, .start = held.body });
        var led = split.found <= priority_dot;
        var scan = held.body;

        for (held.body..end) |_| {
            if (scan >= end) break;

            if (is_open(emitter.raw[scan])) {
                const fits = if (led)
                    held.opening_fits(emitter, scan)
                else
                    expansion.holds(emitter, scan);

                if (!fits) return false;

                led = false;
                scan = emitter.closed_at(scan) orelse return true;
            }

            scan += 1;
        }

        return true;
    }

    fn opening_fits(held: *const Lambda, emitter: *const Emitter, opening: u32) bool {
        assert(held.body <= opening);
        assert(is_open(emitter.raw[opening]));

        if (expansion.opens(emitter, opening)) return true;
        if (!expansion.holds(emitter, opening)) return false;

        const dangling = emitter.rider(opening) orelse return true;
        const indent = (emitter.indent + 1) * emitter.indent_width;
        const reached = emitter.measured(.{ .first = held.body, .last = opening });

        return indent + reached + Comment.at(emitter, dangling).columns() <= emitter.line_width;
    }

    fn origin_of(held: *const Lambda, emitter: *const Emitter) ?Origin {
        assert(held.keyword < held.colon);
        assert(held.colon < emitter.tokens.len);

        if (held.origin) |origin| return origin;
        if (onset.resumption(emitter)) |origin| return origin;

        const first = emitter.line_first_at orelse return null;
        return .{ .column = emitter.indent * emitter.indent_width, .first = first };
    }

    fn opens(held: *const Lambda, emitter: *const Emitter) bool {
        assert(held.colon < held.body);
        assert(held.body <= held.last);

        if (held.encloses(emitter)) return true;

        const kind = emitter.raw[held.body];
        const prefixed = kind == .await_keyword or kind == .lambda_keyword or is_unary(kind);
        if (prefixed) return false;
        if (!is_close(emitter.raw[held.last])) return false;

        const split = emitter.omits_split(.{ .close_at = held.last + 1, .open_at = held.colon });
        if (split.count > 1) return false;
        return split.found == 0 or split.found == priority_dot;
    }

    fn opening_noted(held: *const Lambda, emitter: *const Emitter) u32 {
        assert(held.body <= held.last);
        assert(held.last < emitter.tokens.len);

        if (!held.encloses(emitter)) return 0;

        const noted = onset.rider_columns(emitter, held.body);
        const width = if (noted == 0) 0 else paren_columns + noted;

        assert(width == 0 or width > noted);

        return width;
    }

    fn segments_fit(
        held: *const Lambda,
        emitter: *const Emitter,
        origin: Origin,
        limit: u32,
    ) bool {
        assert(origin.first < held.colon);
        assert(limit <= emitter.line_width);

        const end = held.last + 1;
        const flat = emitter.indent * emitter.indent_width;
        var column = origin.column;
        var opened = held.colon;
        var paired: u32 = @intFromBool(held.paired);
        var start = origin.first;

        for (held.colon..end) |_| {
            const opening = emitter.primary_bracket(.{
                .close_at = end,
                .open_at = opened,
            }) orelse {
                return column + emitter.measured(.{ .first = start, .last = held.last }) <= limit;
            };

            const riding = onset.rider_columns(emitter, opening);
            const width = column + emitter.measured(.{ .first = start, .last = opening }) + riding;
            if (width - paired > emitter.line_width) return false;

            start = emitter.closed_at(opening) orelse return false;
            if (start == held.last) return flat + paren_columns <= limit;

            column = flat;
            opened = start;
            paired = 0;
        }

        return false;
    }

    fn spills(held: *const Lambda, emitter: *const Emitter) bool {
        assert(held.keyword < held.colon);
        assert(held.last < held.end);

        var depth: u32 = 0;
        var hollow = false;
        var noted = false;

        for (emitter.raw[held.keyword .. held.last + 1]) |kind| {
            if (is_layout(kind)) continue;

            if (kind == .comment) {
                if (depth == 0) return true;

                noted = noted or (depth == 1 and hollow);

                continue;
            }

            const closed = is_close(kind);

            if (closed) {
                if (noted) return true;

                depth -|= 1;
            }

            hollow = is_open(kind);
            noted = false;
            depth += @intFromBool(hollow);
        }

        return held.repaired(emitter);
    }

    fn repaired(held: *const Lambda, emitter: *const Emitter) bool {
        assert(held.body <= held.last);
        assert(held.last < emitter.tokens.len);

        if (!held.encloses(emitter)) return false;
        if (emitter.raw[held.body] != .paren_open) return false;

        const inner: Range = .{ .end = held.last, .start = held.body };
        const first = emitter.next_token(inner) orelse return false;
        if (emitter.raw[first] == .comment) return false;
        if (emitter.raw[first] == .yield_keyword) return false;

        const last = emitter.prior_token(inner) orelse return false;
        const enclosed = is_open(emitter.raw[first]) and emitter.closed_at(first) == last;
        const lined = emitter.raw[last] == .comment and emitter.heads_line(last);
        const bounded = enclosed or lined;
        if (bounded) return false;

        const second = emitter.next_token(.{ .end = held.last, .start = first });

        if (second) |operator| {
            if (emitter.raw[operator] == .colon_equal) return false;
        }

        return emitter.splits_from(.{ .end = held.last, .start = first }).found < priority_comma;
    }

    fn trailing(held: *const Lambda, emitter: *const Emitter) u32 {
        assert(held.last < held.end);
        assert(held.end <= emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        const end = held.end + @intFromBool(held.paired);
        if (end == count) return 0;

        switch (emitter.raw[end]) {
            .as_keyword => {},
            .colon => {
                const noted = onset.comment_columns(emitter, end);

                assert(noted < std.math.maxInt(u32));

                return colon_columns + noted;
            },
            .comma => {
                const headed = onset.message_comma(emitter, end) != null;
                return if (headed) elided.message_columns(emitter, end) else 0;
            },
            .comment => return Comment.at(emitter, end).columns(),
            else => return 0,
        }

        const stop = emitter.wrap_end_from(.{ .from = end, .head = .with_keyword });
        if (stop == count) return 0;

        const noted = if (emitter.raw[stop] == .colon)
            onset.comment_columns(emitter, stop)
        else
            0;

        const width = emitter.measured(.{ .first = end, .last = stop });

        assert(width > 0);

        return blank_columns + width + noted;
    }
};

pub const Origin = struct { column: u32, first: u32 };
const blank_columns: u32 = " ".len;
const colon_columns: u32 = ":".len;
const empty_columns: u32 = "()".len;
const paren_columns: u32 = ")".len;

pub fn body_opens(emitter: *const Emitter, scoped: Scoped) bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);

    const opening = emitter.primary_bracket(.{
        .close_at = scoped.end,
        .open_at = scoped.start,
    }) orelse return false;

    return emitter.omits_width(&.{
        .dropped = scoped.dropped,
        .open_at = scoped.start,
        .opening = opening,
    });
}

pub fn rides(emitter: *const Emitter, scoped: Scoped) bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);

    const first = emitter.element_start(scoped.start) orelse return false;
    var width = emitter.element_indent(first);
    var noted = false;
    var measure: Measure = .{ .held = null, .scan = first, .width = 0 };

    for (first..scoped.end) |index| {
        const position: u32 = @intCast(index);
        if (emitter.raw[position] != .comment) continue;
        if (position < scoped.start) return false;
        if (!suffix.trailer(emitter, position)) return false;

        emitter.measure_through(&measure, position - 1);

        measure.scan = position + 1;
        noted = true;
        width += Comment.at(emitter, position).columns();
    }

    if (!noted) return false;

    emitter.measure_through(&measure, scoped.end - 1);

    const comma = scoped.end < emitter.raw.len and emitter.raw[scoped.end] == .comma;
    return width + measure.width + @intFromBool(comma) <= emitter.line_width;
}

pub fn flattens(emitter: *const Emitter, keyword: u32) bool {
    assert(keyword < emitter.tokens.len);
    assert(emitter.raw[keyword] == .lambda_keyword);

    const count: u32 = @intCast(emitter.tokens.len);
    const range: Range = .{ .end = count, .start = keyword };
    const colon = onset.lambda_colon(emitter, range) orelse return false;
    return std.mem.findScalar(Kind, emitter.raw[keyword..colon], .comment) == null;
}

pub fn unwraps(emitter: *const Emitter, brackets: Brackets) ?bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);

    if (emitter.depth > 0) return null;
    if (emitter.previous == .arrow) return null;
    if (emitter.previous == .colon) return null;

    const range: Range = .{ .end = brackets.close_at, .start = brackets.open_at };
    const keyword = emitter.next_token(range) orelse return null;
    if (emitter.listed_line(.{ .from = keyword, .stop = range.end })) return null;

    const held = paired_at(emitter, .{ .end = range.end, .start = keyword }) orelse return null;
    return held.omits(emitter);
}

pub fn unwraps_valued(emitter: *const Emitter, brackets: Brackets) ?bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);

    if (emitter.depth > 0) return null;

    const range: Range = .{ .end = brackets.close_at, .start = brackets.open_at };
    const keyword = emitter.next_token(range) orelse return null;
    if (emitter.listed_line(.{ .from = keyword, .stop = range.end })) return null;

    var held = paired_at(emitter, .{ .end = range.end, .start = keyword }) orelse return null;

    if (origin_after(emitter, keyword)) |origin| {
        held.origin = origin;
        held.paired = false;
    }

    return held.omits_valued(emitter);
}

fn origin_after(emitter: *const Emitter, first: u32) ?Origin {
    assert(first < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    var operator = first;

    for (0..bracket_depth_max) |_| {
        operator = emitter.prior_token_before(operator) orelse return null;
        if (emitter.raw[operator] != .paren_open) break;
    }

    const column = assignment.value_column(emitter, operator) orelse return null;
    return .{ .column = column, .first = first };
}

fn paired_at(emitter: *const Emitter, range: Range) ?Lambda {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .lambda_keyword);

    var held = Lambda.at(emitter, range) orelse return null;
    if (held.end < range.end) return null;
    if (emitter.raw[held.last] == .comma) return null;

    held.paired = true;

    return held;
}

pub fn unwraps_yielded(emitter: *const Emitter, range: Range) ?bool {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .yield_keyword);

    if (emitter.depth > 0) return null;

    const keyword = yielded_lambda(emitter, range.start) orelse return null;
    if (keyword >= range.end) return null;
    if (emitter.raw[keyword] != .lambda_keyword) return null;

    var held = paired_at(emitter, .{ .end = range.end, .start = keyword }) orelse return null;

    if (origin_after(emitter, range.start)) |origin| {
        held.origin = origin;
        held.paired = false;
    }

    return held.omits(emitter);
}

pub fn valued_end(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.depth > 0) return null;
    if (emitter.wrap != null) return null;
    if (emitter.marks.lambdas.active()) return null;

    const assigned = assignment.assigns(emitter, position);
    const valued = assigned or emitter.raw[position] == .return_keyword;
    if (!valued) return null;

    const count: u32 = @intCast(emitter.tokens.len);
    const first = emitter.next_token(.{ .end = count, .start = position }) orelse return null;
    const yielded = assigned and emitter.raw[first] == .yield_keyword;
    const keyword = if (yielded) yielded_lambda(emitter, first) orelse return null else first;
    if (emitter.raw[keyword] != .lambda_keyword) return null;

    const range: Range = .{ .end = emitter.wrap_end(position), .start = keyword };
    var held = Lambda.at(emitter, range) orelse return null;

    held.origin = origin_after(emitter, first);

    const omitted = if (yielded) held.omits(emitter) else held.omits_valued(emitter);
    if (omitted) return null;
    return held.last;
}

fn yielded_lambda(emitter: *const Emitter, yield_at: u32) ?u32 {
    assert(yield_at < emitter.tokens.len);
    assert(emitter.raw[yield_at] == .yield_keyword);

    const count: u32 = @intCast(emitter.tokens.len);
    const next = emitter.next_token(.{ .end = count, .start = yield_at }) orelse return null;
    if (emitter.raw[next] != .from_keyword) return next;
    return emitter.next_token(.{ .end = count, .start = next });
}

const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Comment = @import("comment.zig").Comment;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const Verdict = @import("elided.zig").Verdict;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const concat = @import("concat.zig");
const ends_line = @import("../python.zig").ends_line;
const ends_operand = @import("../python.zig").ends_operand;
const expands = @import("head.zig").expands;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const onset = @import("onset.zig");
const operator_split = @import("statement.zig").operator_split;
const priority_dot = @import("../python.zig").priority_dot;
const significant_after = @import("power.zig").significant_after;
const tupled = @import("elided.zig").tupled;
const undoubled = @import("elided.zig").undoubled;

pub const Items = struct {
    colon: u32,
    count: u32,
    enclosed: ?u32,
    enclosed_close: ?u32,
    keyword: u32,
    trailed: bool,
};

const Level = struct {
    commas: u32,
    last: ?u32,
    pending: u32,

    const empty: Level = .{ .commas = 0, .last = null, .pending = 0 };
};

const Pair = struct {
    close_at: u32,
    inner: u32,
    inner_close: u32,
};

const BackScan = struct {
    floor: u32,
    position: u32,
};

const Content = enum {
    bare,
    owned,
    required,
};

const Scan = struct {
    candidate_close: ?u32,
    colon: u32,
    inner: Level,
    outer: Level,
};

const priority_inversion: u8 = 3;

pub fn items_of(emitter: *const Emitter, first: u32) ?Items {
    assert(first < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const keyword = keyword_of(emitter, first) orelse return null;
    const opening = significant_after(emitter, keyword) orelse return null;
    const candidate: ?u32 = if (emitter.raw[opening] == .paren_open) opening else null;
    const found = items_scan(emitter, keyword, candidate) orelse return null;
    const ended = found.colon;
    const closed = found.candidate_close;
    const owned = closed != null and significant_after(emitter, closed.?) == ended;
    const level = if (owned) found.inner else found.outer;
    const closing = if (owned) closed.? else ended;
    const trailed = if (level.last) |comma| significant_after(emitter, comma) == closing else false;

    assert(ended > keyword);
    assert(level.commas >= @intFromBool(trailed));

    return .{
        .colon = ended,
        .count = level.commas + 1 - @intFromBool(trailed),
        .enclosed = if (owned) candidate else null,
        .enclosed_close = if (owned) closed else null,
        .keyword = keyword,
        .trailed = trailed,
    };
}

fn items_scan(emitter: *const Emitter, keyword: u32, candidate: ?u32) ?Scan {
    assert(keyword < emitter.tokens.len);
    if (candidate) |held| assert(held > keyword);

    const count: u32 = @intCast(emitter.tokens.len);
    var found: Scan = .{ .candidate_close = null, .colon = 0, .inner = .empty, .outer = .empty };
    var depth: u32 = 0;
    var scan = keyword + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .newline) return null;
        if (is_layout(kind)) continue;
        if (kind == .comment) continue;

        if (is_open(kind)) {
            depth += 1;

            continue;
        }

        if (is_close(kind)) {
            if (depth == 0) return null;

            depth -= 1;

            const closes = depth == 0 and candidate != null and found.candidate_close == null;

            if (closes) found.candidate_close = scan;

            continue;
        }

        const outermost = depth == 0;
        const enclosed = depth == 1 and candidate != null and found.candidate_close == null;
        const leveled = outermost or enclosed;
        if (!leveled) continue;

        const level: *Level = if (outermost) &found.outer else &found.inner;

        if (kind == .lambda_keyword) level.pending += 1;

        const separated = kind == .comma and level.pending == 0;

        if (separated) {
            level.commas += 1;
            level.last = scan;
        }

        if (kind != .colon) continue;

        if (level.pending > 0) {
            level.pending -= 1;

            continue;
        }

        if (depth == 0) {
            found.colon = scan;

            return found;
        }
    }

    return null;
}

fn keyword_of(emitter: *const Emitter, first: u32) ?u32 {
    assert(first < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.raw[first] == .with_keyword) return first;
    if (emitter.raw[first] != .async_keyword) return null;

    const next = significant_after(emitter, first) orelse return null;
    return if (emitter.raw[next] == .with_keyword) next else null;
}

pub fn verdict(emitter: *const Emitter, items: *const Items, position: u32) ?Verdict {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .paren_open);

    if (position <= items.keyword) return null;
    if (position >= items.colon) return null;
    if (items.enclosed == position) return if (tuple_sole(emitter, items)) .kept else null;
    if (!opens_item(emitter, items, position)) return null;

    const close_at = emitter.closed_at(position) orelse return null;
    const after = after_elided(emitter, close_at) orelse return null;
    if (!ends_item(emitter, items, after)) return null;

    const inner = undoubled(emitter, position, false);
    const inner_close = emitter.closed_at(inner) orelse return null;
    const inner_brackets: Brackets = .{ .close_at = inner_close, .open_at = inner };
    const content = content_of(emitter, inner_brackets) orelse return null;
    const targeted = emitter.raw[after] == .as_keyword;
    const loose = items.count == 1 and !targeted;
    const single = items.count < 2 and !items.trailed and emitter.depth == 0;
    const commented = comments_between(emitter, .{ .close_at = close_at, .open_at = position });

    assert(inner_close <= close_at);

    if (content == .owned) return .kept;
    if (single) return null;
    if (content == .required) return .kept;

    if (commented) return if (loose) null else .kept;
    if (loose) return .{ .elided = close_at };
    if (forced(emitter, inner_brackets)) return .kept;
    if (concat.parted_unjoined(emitter, inner_brackets)) return .kept;

    const pair: Pair = .{ .close_at = close_at, .inner = inner, .inner_close = inner_close };
    if (!fits(emitter, items, &pair, after)) return .kept;
    return .{ .elided = close_at };
}

pub fn resumes(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);
    assert(emitter.elisions <= emitter.elided.len);

    if (emitter.raw[position] != .paren_open) return;
    if (emitter.depth != 1) return;

    const items = emitter.marks.items orelse return;
    if (items.enclosed == null) return;
    if (!opens_item(emitter, &items, position)) return;

    var held = emitter.frame();
    const level = held.level_count;

    if (held.priority == 0) {
        assert(level == 0);

        held.priority = emitter.priority_of(position);

        emitter.set_frame(&held);
    }

    const cap = if (level > 0) held.levels[level - 1] else held.priority;
    return emitter.starts_element(position, .paren_open, cap);
}

fn tuple_sole(emitter: *const Emitter, items: *const Items) bool {
    assert(items.count > 0);
    assert(items.enclosed != null);

    if (items.count > 1) return false;
    if (items.trailed) return false;
    return tupled(emitter, items.enclosed.?);
}

fn opens_item(emitter: *const Emitter, items: *const Items, position: u32) bool {
    assert(position > items.keyword);
    assert(position < items.colon);

    const prior = prior_significant(emitter, .{ .floor = items.keyword, .position = position });

    if (prior == items.keyword) return true;
    if (items.enclosed == prior) return true;
    if (emitter.raw[prior] == .comma) return item_level(emitter, items);
    if (emitter.raw[prior] != .paren_open) return false;
    if (emitter.elisions == 0) return false;

    const close_at = emitter.closed_at(position) orelse return false;

    const after = emitter.next_token(.{
        .end = items.colon + 1,
        .start = close_at,
    }) orelse return false;

    return emitter.elided[emitter.elisions - 1] == after;
}

fn item_level(emitter: *const Emitter, items: *const Items) bool {
    assert(emitter.depth <= emitter.frames.len);
    assert(items.colon > items.keyword);

    if (emitter.depth == 0) return true;
    if (emitter.depth > 1) return false;

    const close_at = items.enclosed_close orelse return false;
    const elisions = emitter.elided[0..emitter.elisions];
    return std.mem.findScalar(u32, elisions, close_at) == null;
}

fn prior_significant(emitter: *const Emitter, back: BackScan) u32 {
    assert(back.floor < back.position);
    assert(back.position < emitter.tokens.len);

    var scan = back.position;

    while (scan > back.floor) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (!skipped) return scan;
    }

    return back.floor;
}

fn after_elided(emitter: *const Emitter, close_at: u32) ?u32 {
    assert(close_at < emitter.tokens.len);
    assert(emitter.elisions <= emitter.elided.len);

    const elisions = emitter.elided[0..emitter.elisions];
    var after = significant_after(emitter, close_at) orelse return null;

    for (0..elisions.len) |_| {
        if (std.mem.findScalar(u32, elisions, after) == null) return after;

        after = significant_after(emitter, after) orelse return null;
    }

    return after;
}

fn ends_item(emitter: *const Emitter, items: *const Items, after: u32) bool {
    assert(after < emitter.tokens.len);
    assert(items.colon < emitter.tokens.len);

    if (after == items.colon) return true;
    if (items.enclosed_close == after) return true;
    return emitter.raw[after] == .comma or emitter.raw[after] == .as_keyword;
}

fn content_of(emitter: *const Emitter, brackets: Brackets) ?Content {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);

    var depth: u32 = 0;
    var first: ?Kind = null;
    var pending: u32 = 0;

    for (emitter.raw[brackets.open_at + 1 .. brackets.close_at]) |kind| {
        if (is_layout(kind)) continue;
        if (kind == .comment) continue;

        if (first == null) first = kind;
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;

        switch (kind) {
            .async_keyword, .for_keyword => return .owned,
            .colon => pending -|= 1,
            .colon_equal => return .required,
            .comma => if (pending == 0) return .owned,
            .lambda_keyword => pending += 1,
            else => {},
        }
    }

    const leading = first orelse return null;

    return switch (leading) {
        .star, .star_star => .owned,
        .yield_keyword => .required,
        else => .bare,
    };
}

fn comments_between(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    const slice = emitter.raw[brackets.open_at..brackets.close_at];
    return std.mem.findScalar(Kind, slice, .comment) != null;
}

pub fn omittable(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    const split = operator_split(emitter, range);
    const inversions = inversions_of(emitter, range);
    const inverted = inversions > 0 and split.found < priority_inversion;
    const found = if (inverted) priority_inversion else split.found;
    const count = if (inverted) inversions else split.count;

    if (count > 1) return false;
    if (found <= priority_dot) return true;
    if (parenthesized_first(emitter, range)) return true;

    const last = emitter.prior_token(range) orelse return false;
    return parenthesized_last(emitter, .{ .first = range.start, .last = last });
}

pub fn hollow(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    var depth: u32 = 0;

    for (range.start..range.end) |index| {
        const position: u32 = @intCast(index);
        const kind = emitter.raw[position];

        if (is_close(kind)) depth -|= 1;

        if (is_open(kind)) {
            const close_at = emitter.closed_at(position) orelse return false;
            const brackets: Brackets = .{ .close_at = close_at, .open_at = position };
            const empty = !occupied(emitter, brackets);
            const commented = comments_between(emitter, brackets);
            const hollowed = depth == 0 and empty and commented;

            if (hollowed) return true;

            depth += 1;
        }
    }

    return false;
}

fn inversions_of(emitter: *const Emitter, range: Range) u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    var count: u32 = 0;
    var depth: u32 = 0;

    for (emitter.raw[range.start..range.end]) |kind| {
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (depth == 0) {
            if (kind == .tilde) count += 1;
        }
    }

    assert(count <= range.end - range.start);

    return count;
}

fn parenthesized_first(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    const opening = emitter.next_token(.{
        .end = range.end,
        .start = range.start - 1,
    }) orelse return false;

    if (!is_open(emitter.raw[opening])) return false;

    const close_at = emitter.closed_at(opening) orelse return false;
    return emitter.next_token(.{ .end = close_at, .start = opening }) != null;
}

fn parenthesized_last(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    if (!is_close(emitter.raw[run.last])) return false;

    const opening = emitter.opened_at(run.last) orelse return false;
    const before = emitter.prior_token(.{ .end = opening, .start = run.first });
    const trailer = if (before) |held| ends_operand(emitter.raw[held]) else false;
    const subscripted = trailer and emitter.raw[opening] == .bracket_open;

    if (subscripted) return false;
    if (trailer) return occupied(emitter, .{ .close_at = run.last, .open_at = opening });
    return emitter.next_token(.{ .end = run.last, .start = opening }) != null;
}

pub fn occupied(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    for (brackets.open_at + 1..brackets.close_at) |index| {
        const kind = emitter.raw[index];
        const visible = emitter.tokens[index].length > 0;
        const significant = visible and !is_layout(kind) and kind != .comment;

        if (significant) return true;
    }

    return false;
}

pub fn forced(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    return expands(emitter, .{ .end = brackets.close_at, .start = brackets.open_at + 1 });
}

fn fits(emitter: *const Emitter, items: *const Items, pair: *const Pair, after: u32) bool {
    assert(pair.inner < pair.inner_close);
    assert(pair.close_at < after);

    const first = emitter.next_token(.{
        .end = pair.inner_close,
        .start = pair.inner,
    }) orelse return true;

    const last = emitter.prior_token(.{
        .end = pair.inner_close,
        .start = pair.inner,
    }) orelse return true;

    const end = item_end(emitter, items, after);
    const column = (emitter.indent + 1) * emitter.indent_width;
    const content = emitter.measured(.{ .first = first, .last = last });

    if (target_opening(emitter, pair.close_at)) |opening| {
        const reach = emitter.measured(.{ .first = after, .last = opening });
        const riding = onset.rider_columns(emitter, opening);
        return column + content + 1 + reach + riding <= emitter.line_width;
    }

    const target = if (end > after) 1 + emitter.measured(.{
        .first = after,
        .last = end - 1,
    }) else 0;

    const comma: u32 = 1;
    const trailing = trailing_comment(emitter, .{ .end = end, .start = pair.close_at });
    const riding = if (trailing) |comment_at| Comment.at(emitter, comment_at).columns() else 0;

    return column + content + target + comma + riding <= emitter.line_width;
}

fn trailing_comment(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end < emitter.tokens.len);

    for (range.start + 1..range.end) |index| {
        if (emitter.raw[index] != .comment) continue;

        assert(index > range.start);

        return @intCast(index);
    }

    if (emitter.raw[range.end] != .comma) return null;
    return emitter.rider(range.end);
}

fn item_end(emitter: *const Emitter, items: *const Items, after: u32) u32 {
    assert(after <= items.colon);
    assert(items.colon < emitter.tokens.len);

    var depth: u32 = 0;
    var scan = after;

    while (scan < items.colon) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (items.enclosed_close == scan) return scan;
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind == .comma) return scan;
    }

    return items.colon;
}

pub fn parenthesizes(emitter: *const Emitter, open_at: u32) bool {
    assert(open_at < emitter.tokens.len);
    assert(emitter.raw[open_at] == .paren_open);

    if (emitter.python_version.at_least(.py39)) return true;

    const items = emitter.marks.items orelse return false;
    if (items.enclosed != open_at) return false;
    return items.count > 1;
}

pub fn paired(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(emitter.raw[range.end] == .as_keyword);

    const opening = significant_after(emitter, range.start) orelse return false;
    if (emitter.raw[opening] != .paren_open) return false;

    const close_at = emitter.closed_at(opening) orelse return false;
    if (significant_after(emitter, close_at) != range.end) return false;
    return content_of(emitter, .{ .close_at = close_at, .open_at = opening }) != .owned;
}

pub fn pairs_targeted(emitter: *const Emitter, options: struct { first: u32, indent: u32 }) bool {
    assert(options.first < emitter.tokens.len);
    assert(options.indent <= bracket_depth_max);

    const keyword = keyword_of(emitter, options.first) orelse return false;
    const items = items_of(emitter, options.first) orelse return false;
    const header: Brackets = .{ .close_at = items.colon, .open_at = keyword };
    const commented = comments_between(emitter, header);
    var opening = keyword;

    if (commented) return emitter.raw[significant_after(emitter, keyword).?] == .paren_open;

    for (0..bracket_depth_max) |_| {
        opening = significant_after(emitter, opening) orelse return false;
        if (emitter.raw[opening] != .paren_open) return false;

        const close_at = emitter.closed_at(opening) orelse return false;
        const after = significant_after(emitter, close_at) orelse return false;
        if (emitter.raw[after] == .as_keyword) break;
    } else return false;

    if (forced(emitter, header)) return true;

    const spread = emitter.measured(.{ .first = options.first, .last = items.colon });

    const width = options.indent * emitter.indent_width + spread + onset.body_rest(
        emitter,
        items.colon,
    );

    return width > emitter.line_width;
}

pub fn closes_wide(emitter: *const Emitter, scoped: onset.Scoped) bool {
    assert(scoped.start < scoped.end);
    assert(scoped.end <= emitter.tokens.len);

    if (scoped.dropped != scoped.start) return false;

    const items = emitter.marks.items orelse return false;
    const as_at = after_elided(emitter, scoped.end) orelse return false;
    if (emitter.raw[as_at] != .as_keyword) return false;

    const flat = emitter.indent * emitter.indent_width;
    const opening = target_opening(emitter, scoped.end);
    const last = opening orelse items.colon;
    const reach = flat + emitter.measured(.{ .first = scoped.end, .last = last });

    const riding = if (opening) |held|
        onset.rider_columns(emitter, held)
    else
        onset.body_rest(emitter, items.colon);

    return reach + riding > emitter.line_width;
}

pub fn target_opening(emitter: *const Emitter, close_at: u32) ?u32 {
    assert(close_at < emitter.tokens.len);
    assert(is_close(emitter.raw[close_at]));

    const as_at = after_elided(emitter, close_at) orelse return null;
    if (emitter.raw[as_at] != .as_keyword) return null;

    const count: u32 = @intCast(emitter.tokens.len);
    var scan = as_at + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const ends = ends_line(kind) or is_close(kind) or kind == .colon or kind == .comma;
        if (ends) return null;
        if (!is_open(kind)) continue;

        const closing = emitter.closed_at(scan) orelse return null;
        if (occupied(emitter, .{ .close_at = closing, .open_at = scan })) return scan;

        scan = closing;
    }

    return null;
}

pub fn unpairs(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .paren_open);

    const items = emitter.marks.items orelse return false;
    if (items.enclosed == null) return false;
    if (items.count < 2) return false;
    if (position <= items.enclosed.?) return false;
    if (position >= items.colon) return false;

    const prior = prior_significant(emitter, .{ .floor = items.keyword, .position = position });
    const leads = prior == items.enclosed.? or emitter.raw[prior] == .comma;
    if (!leads) return false;

    const close_at = emitter.closed_at(position) orelse return false;
    const after = significant_after(emitter, close_at) orelse return false;
    if (!ends_item(emitter, &items, after)) return false;

    const inner = undoubled(emitter, position, false);
    const inner_close = emitter.closed_at(inner) orelse return false;
    return content_of(emitter, .{ .close_at = inner_close, .open_at = inner }) == .bare;
}

pub fn target_as(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    var depth: u32 = 0;

    for (range.start..range.end) |index| {
        const position: u32 = @intCast(index);
        const kind = emitter.raw[position];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (depth == 0) {
            if (kind == .as_keyword) {
                assert(position >= range.start);
                assert(position < range.end);

                return position;
            }
        }
    }

    return null;
}

const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Comment = @import("comment.zig").Comment;
const ElideBody = @import("../python.zig").ElideBody;
const Emitter = @import("../python.zig").Emitter;
const Exempt = @import("suffix.zig").Exempt;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const Targets = @import("../python.zig").Targets;
const assignment = @import("assignment.zig");
const blank_between = @import("blank.zig").between;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const columns = @import("width.zig").columns;
const concat = @import("concat.zig");
const docstrings = @import("docstring.zig");
const elides_after = @import("../python.zig").elides_after;
const ends_line = @import("../python.zig").ends_line;
const ends_operand = @import("../python.zig").ends_operand;
const expansion = @import("expansion.zig");
const is_augmented = @import("../python.zig").is_augmented;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const is_string_start = @import("../python.zig").is_string_start;
const is_unary = @import("../python.zig").is_unary;
const item = @import("item.zig");
const joined_head = @import("../python.zig").joined_head;
const joined_tail = @import("../python.zig").joined_tail;
const lambda = @import("lambda.zig");
const onset = @import("onset.zig");
const opens_suite = @import("../python.zig").opens_suite;
const part_braces = @import("field.zig").part_braces;
const power = @import("power.zig");
const priority_comma = @import("../python.zig").priority_comma;
const priority_dot = @import("../python.zig").priority_dot;
const quoted_body_length = @import("literal.zig").quoted_body_length;
const relettered_length = @import("literal.zig").relettered_length;
const slice = @import("slice.zig");
const spanned = @import("spanned.zig");
const suffix = @import("suffix.zig");
const token_columns = @import("width.zig").token_columns;

const Closing = struct {
    close_at: u32,
    first: u32,
    flat: bool,
    held: Kind,
    overlong: bool,
    plain: bool,
    position: u32,
    quiet: bool,
};

const CommentsOptions = struct {
    exempt: ?Exempt,
    flat: bool,
};

const Elision = struct {
    deferred: bool,
    exempt: Exempt,
    forced: bool,
};

const Nested = struct {
    end: u32,
    operand: u32,
    operator: u32,
    parenthesized: bool,
};

const RunColumns = struct {
    columns: u32,
    last: u32,
};

const Yielded = struct {
    close_at: u32,
    first: u32,
    open_at: u32,
};

pub const Verdict = union(enum) {
    deferred,
    elided: u32,
    kept,

    fn of(close_at: ?u32) Verdict {
        if (close_at) |at| assert(at > 0);

        const elided_at = close_at orelse return .kept;
        return .{ .elided = elided_at };
    }
};

const LambdaFlags = struct {
    fitted: bool,
    loose: bool,
    overlong: bool,
};

const ColumnsWalk = struct {
    depth: u32,
    doubled_pairs: u32,
    held: ?Kind,
    open_previous: ?u32,
    width: u32,

    fn advance(walk: *ColumnsWalk, emitter: *const Emitter, run: Run, scan: u32) ?u32 {
        assert(run.first <= scan);
        assert(scan < emitter.tokens.len);

        const kind = emitter.raw[scan];
        const headed = walk.depth == 0 and kind == .colon;
        const prior = if (headed) null else walk.held;
        const blank = if (prior) |held| blank_between(emitter, held, scan) else false;

        walk.width += @intFromBool(blank);

        if (string_step(emitter, scan, kind)) |strung| {
            assert(strung.last >= scan);

            walk.held = emitter.raw[strung.last];
            walk.open_previous = null;
            walk.width += strung.columns;

            return strung.last;
        }

        if (multiline_prefix(emitter, scan)) |prefix| {
            walk.width += prefix;

            return null;
        }

        walk.doubled_pairs += @intFromBool(future_doubled(emitter, scan, walk.open_previous));
        walk.held = kind;
        walk.open_previous = if (kind == .paren_open) scan else null;
        walk.width += token_columns(emitter, emitter.tokens[scan]);

        if (!headed) return scan;
        if (!headers_stop(emitter, run, scan)) return scan;

        walk.width += onset.body_rest(emitter, scan);

        return null;
    }
};

const guard_opening = " if (";
const item_depth: u32 = 2;
pub const message_opening = ", (";

pub fn joined_columns(emitter: *const Emitter, run: Run) u32 {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    const marks = emitter.marks_of(run).?;
    const quote = emitter.join_quote(run, marks.format).?;
    var width: u32 = 2 + @as(u32, @intFromBool(marks.bytes)) + @intFromBool(marks.format);
    var scan = run.first;

    while (scan <= run.last) {
        const last = emitter.part_end(scan).?;
        const offset = emitter.tokens[scan].offset;
        const text_first = emitter.tokens[scan].text(emitter.source);
        const text_last = emitter.tokens[last].text(emitter.source);
        const opens = joined_head(emitter.raw[scan], text_first).?;
        const closes = joined_tail(emitter.raw[last], text_last);
        const end = emitter.tokens[last].end();
        const spelled = columns(emitter, .{ .from = offset, .to = end });

        width += spelled -| (opens + closes);

        if (emitter.raw[scan] != .f_string_start) {
            const body = text_first[opens .. text_first.len - closes];
            const length: u32 = @intCast(body.len);
            const braces = part_braces(text_first, marks.format);

            width = (width + quoted_body_length(body, quote, !marks.bytes) + braces) -| length;
        }

        scan = last + 1;
    }

    assert(width < std.math.maxInt(u32));

    return width;
}

pub fn line_columns(emitter: *const Emitter, close_at: u32) u32 {
    assert(close_at < emitter.tokens.len);
    assert(emitter.raw[close_at] == .paren_close);

    const first = emitter.line_first_at orelse return std.math.maxInt(u32);

    if (onset.resumption(emitter)) |origin| {
        return columns_from(emitter, .{ .first = origin.first, .last = close_at }, origin.column);
    }

    const width = columns_from(
        emitter,
        .{ .first = first, .last = close_at },
        emitter.indent * emitter.indent_width,
    );

    assert(width < std.math.maxInt(u32));

    return width;
}

fn columns_from(emitter: *const Emitter, run: Run, column: u32) u32 {
    assert(run.first <= run.last);
    assert(emitter.raw[run.last] == .paren_close);
    assert(column < std.math.maxInt(u32));

    const count: u32 = @intCast(emitter.tokens.len);
    const opening = item.target_opening(emitter, run.last);

    var walk: ColumnsWalk = .{
        .depth = 0,
        .doubled_pairs = 0,
        .held = null,
        .open_previous = null,
        .width = column,
    };
    var scan = run.first;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (ends_line(kind)) break;

        if (kind == .comment) {
            walk.width += Comment.at(emitter, scan).columns();
            walk.open_previous = null;
            if (suffix.holder(emitter, scan) != null) continue;

            break;
        }

        if (scan == opening) {
            _ = walk.advance(emitter, run, scan);

            walk.width += onset.rider_columns(emitter, scan);

            break;
        }

        const trailing = scan > run.last and walk.depth == 0;

        if (trailing) {
            if (rest_opening(emitter, scan)) |added| {
                walk.width += added;

                break;
            }
        }

        walk.depth = walk.depth + @intFromBool(is_open(kind)) -| @intFromBool(is_close(kind));

        const listed = kind == .paren_open and walk.depth == item_depth;

        if (listed) walk.doubled_pairs += @intFromBool(item.unpairs(emitter, scan));

        const empty = is_layout(kind) or emitter.tokens[scan].length == 0;
        const skipped = empty or emitter.drops(scan);
        if (skipped) continue;

        scan = walk.advance(emitter, run, scan) orelse break;
    }

    assert(walk.width < std.math.maxInt(u32));

    return walk.width -| (2 + walk.doubled_pairs * 2);
}

pub fn message_columns(emitter: *const Emitter, comma: u32) u32 {
    assert(emitter.raw[comma] == .comma);
    assert(emitter.line_first == .assert_keyword);

    const count: u32 = @intCast(emitter.tokens.len);
    const lead: u32 = message_opening.len;

    assert(lead > 0);

    const opening = emitter.next_token(.{ .end = count, .start = comma }) orelse return lead;

    if (!is_open(emitter.raw[opening])) return lead;

    const width = lead + onset.rider_columns(emitter, opening);

    assert(width >= lead);

    return width;
}

fn rest_opening(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.line_first_at != null);

    const kind = emitter.raw[position];

    if (kind == .comma) {
        return if (emitter.line_first == .assert_keyword) message_columns(emitter, position) else 0;
    }

    if (kind != .if_keyword) return null;
    return if (onset.cased(emitter)) guard_opening.len else null;
}

fn string_step(emitter: *const Emitter, scan: u32, kind: Kind) ?RunColumns {
    assert(scan < emitter.tokens.len);
    assert(emitter.raw[scan] == kind);

    if (!is_string_start(kind)) return null;
    return run_columns(emitter, scan);
}

fn multiline_prefix(emitter: *const Emitter, scan: u32) ?u32 {
    assert(scan < emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const bytes = emitter.tokens[scan].text(emitter.source);
    const at = std.mem.findScalar(u8, bytes, '\n') orelse return null;
    if (!emitter.tails_line(scan)) return null;

    assert(at < bytes.len);

    return @intCast(at);
}

fn headers_stop(emitter: *const Emitter, run: Run, scan: u32) bool {
    assert(scan < emitter.tokens.len);
    assert(emitter.raw[scan] == .colon);

    if (scan <= run.last) return false;
    return opens_suite(emitter.line_first) or onset.soft_header(emitter, run.first);
}

fn future_doubled(emitter: *const Emitter, scan: u32, open_previous: ?u32) bool {
    assert(scan < emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);
    if (open_previous) |held| assert(held < emitter.tokens.len);

    if (emitter.raw[scan] != .paren_open) return false;

    const outer = open_previous orelse return false;
    if (call_open(emitter, outer)) return false;

    const close_at = elided_close(emitter, scan) orelse return false;
    const count: u32 = @intCast(emitter.tokens.len);

    const after = emitter.next_token(.{ .end = count, .start = close_at }) orelse {
        return false;
    };

    if (emitter.raw[after] != .paren_close) return false;
    return !grouped(emitter, .{ .close_at = close_at, .open_at = scan });
}

fn call_open(emitter: *const Emitter, open_at: u32) bool {
    assert(open_at < emitter.tokens.len);
    assert(emitter.raw[open_at] == .paren_open);

    const prior = emitter.prior_token_before(open_at) orelse return false;
    if (emitter.heads_softly(prior)) return false;
    return ends_operand(emitter.raw[prior]);
}

fn element_columns(emitter: *const Emitter, brackets: Brackets) u32 {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.depth > 0);

    const first = element_first(emitter, brackets.open_at);
    const indent = (emitter.indent + emitter.depth) * emitter.indent_width;
    const end = element_end(emitter, brackets.close_at);
    const after = next_after_elided(emitter, end);
    const trailed: u32 = @intFromBool(if (after) |at| emitter.raw[at] == .comma else false);
    const returned = (indent + emitter.measured(.{ .first = first, .last = end }) + trailed) -| 2;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn element_end(emitter: *const Emitter, close_at: u32) u32 {
    assert(close_at < emitter.tokens.len);
    assert(emitter.raw[close_at] == .paren_close);

    if (emitter.next_kind(close_at) != .as_keyword) return close_at;

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var last = close_at;
    var scan = close_at + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (ends_line(kind)) break;
        if (is_layout(kind)) continue;
        if (kind == .comment) break;

        if (depth == 0) {
            if (kind == .comma) break;
            if (is_close(kind)) break;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        last = scan;
    }

    assert(last >= close_at);

    return last;
}

pub fn element_first(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = position;
    const line_first = emitter.line_first_at orelse 0;
    var from = @max(line_first, power.start_before(emitter, position) orelse 0);

    while (scan > from) {
        scan -= 1;

        if (emitter.elides_at(scan)) continue;

        const kind = emitter.raw[scan];

        if (is_close(kind)) depth += 1;

        if (is_open(kind)) {
            if (depth == 0) {
                from = scan + 1;

                break;
            }

            depth -= 1;
        }
    }

    var lambdas: u32 = 0;
    var start = from;

    depth = 0;
    scan = from;

    while (scan < position) : (scan += 1) {
        if (emitter.elides_at(scan)) continue;

        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;

        if (kind == .lambda_keyword) lambdas += 1;
        if (kind == .colon) lambdas -|= 1;

        const separated = kind == .comma and lambdas == 0;
        const starts = separated or kind == .comment;
        if (starts) start = scan + 1;
        if (kind == .else_keyword) start = scan;
    }

    assert(start <= position);

    return start;
}

fn part_columns(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    const last = emitter.part_end(position).?;
    const offset = emitter.tokens[position].offset;
    const end = emitter.tokens[last].end();
    const spelled = columns(emitter, .{ .from = offset, .to = end });
    if (emitter.raw[position] == .f_string_start) return spelled;

    const bytes = emitter.source[offset..end];
    const length: u32 = @intCast(bytes.len);
    const returned = (spelled + relettered_length(bytes, emitter.quote)) -| length;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn run_columns(emitter: *const Emitter, position: u32) ?RunColumns {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    const end = emitter.concat_end(position) orelse emitter.part_end(position).?;
    var pieces: u32 = 0;
    var widths: u32 = 0;
    var scan = position;

    while (scan <= end) {
        assert(emitter.raw[scan] != .newline);

        const last = emitter.part_end(scan).?;
        const offset = emitter.tokens[scan].offset;
        const spelling = emitter.source[offset..emitter.tokens[last].end()];
        if (std.mem.findScalar(u8, spelling, '\n') != null) return null;

        widths += part_columns(emitter, scan);
        pieces += 1;
        scan = last + 1;
    }

    assert(pieces > 0);

    if (pieces > 1) {
        if (emitter.joins(position)) {
            const joined = joined_columns(emitter, .{ .first = position, .last = end });
            return .{ .columns = joined, .last = end };
        }
    }

    return .{ .columns = widths + pieces - 1, .last = end };
}

pub fn doubled(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .paren_open);

    const held = emitter.frame();

    if (emitter.depth == 0) return null;
    if (emitter.previous == .bracket_open) return doubled_index(emitter, position);
    if (emitter.previous != .paren_open) return null;
    if (held.call) return null;
    if (held.kind != .paren_open) return null;

    const close_at = elided_close(emitter, position) orelse return null;

    const after = emitter.next_token(.{
        .end = @intCast(emitter.tokens.len),
        .start = close_at,
    }) orelse return null;

    if (emitter.raw[after] != .paren_close) return null;
    if (grouped(emitter, .{ .close_at = close_at, .open_at = position })) return null;
    return close_at;
}

pub fn comment_leads(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .comment);

    if (emitter.heads_line(position)) return true;

    const prior = emitter.prior_token_before(position) orelse return false;
    if (emitter.raw[prior] != .paren_open) return false;
    if (emitter.previous != .bracket_open) return false;
    return emitter.elides_at(prior);
}

fn doubled_index(emitter: *const Emitter, position: u32) ?u32 {
    assert(emitter.depth > 0);
    assert(emitter.raw[position] == .paren_open);

    const held = emitter.frame();
    if (!held.call) return null;
    if (held.kind != .bracket_open) return null;

    const close_at = elided_close(emitter, position) orelse return null;
    const after = power.significant_after(emitter, close_at) orelse return null;
    const elisions = emitter.elided[0..emitter.elisions];
    const nested = std.mem.findScalar(u32, elisions, after) != null;
    const ends = nested or emitter.raw[after] == .bracket_close;
    if (!ends) return null;
    return if (tupled(emitter, position)) close_at else null;
}

pub fn tupled(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .paren_open);

    const inner = undoubled(emitter, position, false);
    const tuple = power.significant_after(emitter, inner) orelse return false;
    if (emitter.raw[tuple] != .paren_open) return false;

    const close_at = emitter.closed_at(tuple) orelse return false;
    if (power.significant_after(emitter, close_at) != emitter.closed_at(inner)) return false;

    const brackets: Brackets = .{ .close_at = close_at, .open_at = tuple };
    return emitter.parted_at(brackets, priority_comma) != null;
}

pub fn doubled_target(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .paren_open);

    if (emitter.depth == 0) return null;
    if (emitter.previous != .for_keyword) return null;

    const close_at = elided_close(emitter, position) orelse return null;
    const brackets: Range = .{ .end = close_at, .start = position };
    const inner = emitter.next_token(brackets) orelse return null;
    if (emitter.raw[inner] != .paren_open) return null;
    if (emitter.closed_at(inner) != emitter.prior_token(brackets)) return null;

    const after = next_after_elided(emitter, close_at) orelse return null;
    if (emitter.raw[after] != .in_keyword) return null;
    return close_at;
}

pub fn undoubled(emitter: *const Emitter, position: u32, call: bool) u32 {
    assert(position < emitter.tokens.len);
    assert(is_open(emitter.raw[position]));

    const count: u32 = @intCast(emitter.tokens.len);
    var inner = position;
    if (call) return inner;
    if (emitter.raw[position] != .paren_open) return inner;

    for (0..bracket_depth_max) |_| {
        const next = emitter.next_token(.{ .end = count, .start = inner }) orelse break;
        if (emitter.raw[next] != .paren_open) break;

        const close_at = elided_close(emitter, next) orelse break;
        const after = emitter.next_token(.{ .end = count, .start = close_at }) orelse break;
        if (emitter.raw[after] != .paren_close) break;
        if (grouped(emitter, .{ .close_at = close_at, .open_at = next })) break;

        inner = next;
    }

    assert(inner >= position);
    assert(emitter.raw[inner] == emitter.raw[position]);

    return inner;
}

fn grouped(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    if (emitter.next_token(.{
        .end = brackets.close_at,
        .start = brackets.open_at,
    }) == null) return true;

    var depth: u32 = 0;
    var lambdas: u32 = 0;
    var scan = brackets.open_at + 1;

    while (scan < brackets.close_at) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -= 1;

        if (depth == 0) {
            if (kind == .lambda_keyword) lambdas += 1;
            if (kind == .colon) lambdas -|= 1;

            const separated = lambdas == 0 and (kind == .comma or kind == .for_keyword);
            if (separated) return true;
        }
    }

    assert(scan == brackets.close_at);

    return false;
}

pub fn elidable(emitter: *const Emitter, position: u32) Verdict {
    assert(position < emitter.tokens.len);
    if (emitter.depth > 0) assert(emitter.previous == .colon or emitter.previous == .await_keyword);

    if (docstrings.parens(emitter, position)) |close_at| return .{ .elided = close_at };
    if (statement_boundary(emitter)) return .kept;

    const held = emitter.previous orelse return .kept;
    const defaulted = held == .equal and emitter.marks.lambdas.at(emitter.depth);
    if (defaulted) return .kept;

    const classed = emitter.line_first == .class_keyword and
        class_opens(emitter, emitter.at_previous);
    if (classed) return class_elidable(emitter, position);

    const colon_at = emitter.at_previous.?;
    const bodied = held == .colon and emitter.lambdas(colon_at);
    const patterned = held == .identifier and emitter.soft_keyword() and
        onset.soft_header(emitter, colon_at);
    const annotated = held == .colon and !bodied and emitter.raw[colon_at] == .colon and
        onset.annotation_colon(emitter, colon_at);
    const allowed = patterned or annotated or elidable_after(emitter, held, bodied);
    if (!allowed) return .kept;

    const close_at = elided_close(emitter, position) orelse return .kept;
    const brackets: Brackets = .{ .close_at = close_at, .open_at = position };
    const guarded = held == .if_keyword and emitter.line_first != .if_keyword;

    if (guarded) {
        if (!onset.guards(emitter, colon_at)) return .kept;
    }

    if (!elidable_ended(emitter, held, close_at, bodied)) return .kept;

    if (bodied) {
        if (slice.holds(emitter, close_at)) return .kept;
        if (bracketed_body(emitter, brackets)) return .kept;
    }

    if (held == .await_keyword) {
        if (!emitter.primary_between(.{ .from = position + 1, .to = close_at })) return .kept;
    }

    const annotated_value = annotated or held == .arrow;

    if (annotated_value) {
        if (awaits_annotation(emitter, brackets)) return .kept;
    }

    return elidable_close(emitter, brackets, held);
}

fn statement_boundary(emitter: *const Emitter) bool {
    assert(emitter.depth <= bracket_depth_max);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.depth > 0) return false;
    if (emitter.pending_break) return true;

    const at = emitter.at_previous orelse return false;
    return emitter.raw[at] == .semicolon;
}

fn class_elidable(emitter: *const Emitter, position: u32) Verdict {
    assert(position < emitter.tokens.len);
    assert(emitter.line_first == .class_keyword);

    const class_close = elided_close(emitter, position) orelse return .kept;
    const class_brackets: Brackets = .{ .close_at = class_close, .open_at = position };
    if (class_close == position + 1) return .{ .elided = class_close };
    if (class_rides(emitter, class_brackets)) return .{ .elided = class_close };
    return .kept;
}

pub fn class_rider(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.line_first != .class_keyword) return null;
    if (emitter.depth > 0) return null;
    if (!class_opens(emitter, position)) return null;

    const count: u32 = @intCast(emitter.tokens.len);
    const opening = emitter.next_token(.{ .end = count, .start = position }) orelse return null;
    if (emitter.raw[opening] != .paren_open) return null;

    const close_at = elided_close(emitter, opening) orelse return null;
    if (!class_rides(emitter, .{ .close_at = close_at, .open_at = opening })) return null;

    const comment = emitter.next_token(.{ .end = close_at, .start = opening }).?;

    assert(emitter.raw[comment] == .comment);

    return comment;
}

fn class_opens(emitter: *const Emitter, at_previous: ?u32) bool {
    assert(emitter.line_first == .class_keyword);
    assert(emitter.line_first_at != null);
    if (at_previous) |held| assert(held < emitter.tokens.len);

    const previous = at_previous orelse return false;
    const name_at = emitter.line_first_at.? + 1;
    if (previous == name_at) return emitter.raw[previous] == .identifier;
    if (emitter.raw[previous] != .bracket_close) return false;
    return emitter.opened_at(previous) == name_at + 1;
}

fn class_rides(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.close_at] == .paren_close);

    const comment = emitter.next_token(.{
        .end = brackets.close_at,
        .start = brackets.open_at,
    }) orelse return false;

    if (emitter.raw[comment] != .comment) return false;
    if (emitter.heads_line(comment)) return false;

    return emitter.next_token(.{
        .end = brackets.close_at + 1,
        .start = comment,
    }) == brackets.close_at;
}

fn awaits_annotation(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);

    const inner = undoubled(emitter, brackets.open_at, false);
    const inner_close = emitter.closed_at(inner) orelse brackets.close_at;
    const first = emitter.next_token(.{ .end = inner_close, .start = inner }) orelse return false;
    if (emitter.raw[first] != .await_keyword) return false;
    return emitter.primary_between(.{ .from = first + 1, .to = inner_close });
}

fn elidable_after(emitter: *const Emitter, held: Kind, bodied: bool) bool {
    assert(held.is_token());
    if (bodied) assert(held == .colon);

    if (elides_after(held)) return true;
    if (bodied) return true;

    switch (held) {
        .comma => return emitter.line_first == .assert_keyword,
        .except_keyword, .for_keyword => return true,
        .import_keyword => return emitter.line_first == .from_keyword,
        .in_keyword => return iterates(emitter, emitter.at_previous.?),
        .star => {
            const at = emitter.at_previous.?;
            return at > 0 and emitter.raw[at - 1] == .except_keyword;
        },
        else => return false,
    }
}

fn iterates(emitter: *const Emitter, in_at: u32) bool {
    assert(in_at < emitter.tokens.len);
    assert(emitter.raw[in_at] == .in_keyword);

    const first = emitter.line_first_at orelse return false;
    const keyword = if (emitter.raw[first] == .async_keyword) first + 1 else first;
    if (keyword >= in_at) return false;
    if (emitter.raw[keyword] != .for_keyword) return false;

    var depth: u32 = 0;

    for (emitter.raw[keyword + 1 .. in_at]) |kind| {
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (depth == 0) {
            if (kind == .in_keyword) return false;
        }
    }

    return true;
}

fn bracketed_body(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    const first = emitter.next_token(.{
        .end = brackets.close_at,
        .start = brackets.open_at,
    }) orelse return false;

    const last = emitter.prior_token(.{
        .end = brackets.close_at,
        .start = brackets.open_at,
    }) orelse return false;

    const kind = emitter.raw[first];
    if (!is_open(kind)) return false;
    if (emitter.closed_at(first) != last) return false;
    if (kind == .paren_open) return grouped(emitter, .{ .close_at = last, .open_at = first });
    return true;
}

fn next_after_elided(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.elisions <= bracket_depth_max);

    const count: u32 = @intCast(emitter.tokens.len);
    const elisions = emitter.elided[0..emitter.elisions];
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const indentation = kind == .dedent or kind == .indent;
        const skipped = indentation or emitter.tokens[scan].length == 0;
        if (skipped) continue;
        if (std.mem.findScalar(u32, elisions, scan) != null) continue;
        return scan;
    }

    return null;
}

fn elidable_ended(emitter: *const Emitter, held: Kind, close_at: u32, bodied: bool) bool {
    assert(close_at < emitter.tokens.len);
    assert(emitter.raw[close_at] == .paren_close);
    assert(held.is_token());

    const after = next_after_elided(emitter, close_at) orelse return true;
    const next = emitter.raw[after];

    if (held == .await_keyword) {
        if (next == .comment) return !suffix.trailer(emitter, after);

        return switch (next) {
            .bracket_open, .dot, .paren_open, .star_star => false,
            else => true,
        };
    }

    switch (next) {
        .as_keyword => return held != .identifier,
        .colon, .newline, .semicolon => return true,
        .async_keyword => return bodied and emitter.next_kind(after) == .for_keyword,
        .comment => return !suffix.trailer(emitter, after),
        .comma => {
            if (emitter.line_first == .assert_keyword) return true;
            return bodied;
        },
        .equal => return held == .equal or held == .colon,
        .for_keyword => return bodied,
        .if_keyword => return held == .identifier,
        .in_keyword => return held == .for_keyword,
        else => return bodied and is_close(next),
    }
}

fn comments_inside(emitter: *const Emitter, range: Range, options: CommentsOptions) bool {
    assert(range.start < range.end);
    assert(range.end < emitter.tokens.len);
    if (options.exempt) |exempt| assert(exempt.first <= exempt.last);

    var depth: u32 = 0;

    for (range.start..range.end) |index| {
        const position: u32 = @intCast(index);
        const kind = emitter.raw[position];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (kind != .comment) continue;
        if (suffix.exempts(options.exempt, position)) continue;

        const surfaced = options.flat and depth == 0;
        const passed = surfaced and suffix.passes(emitter, range, position);
        if (!passed) return true;
    }

    return false;
}

fn suffix_elided(emitter: *const Emitter, brackets: Brackets, held: Kind) ?Elision {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);
    assert(held.is_token());

    const bodied = held == .colon and emitter.lambdas(emitter.at_previous.?);
    if (bodied) return null;
    if (!suffixes_after(held)) return null;

    if (held == .with_keyword) {
        if (items_after(emitter, brackets.close_at)) return null;
    }

    const inner = undoubled(emitter, brackets.open_at, false);
    const inner_close = emitter.closed_at(inner) orelse return null;
    const first = emitter.next_token(.{ .end = inner_close, .start = inner }) orelse return null;
    const operator = unary_trailing(emitter, .{ .end = inner_close, .start = first }) orelse {
        return null;
    };

    const exempt = commented_after(emitter, .{ .end = inner_close, .start = operator }) orelse {
        return null;
    };

    const operand = emitter.next_token(.{
        .end = inner_close,
        .start = exempt.last,
    }) orelse return null;

    const end = commented_end(emitter, operator) orelse return null;
    const comment = suffix.held(emitter, operator);
    const virtual = power.powered(emitter, operator) != null or
        suffix.awaited(emitter, operator) != null;

    if (virtual) {
        const last = comment_last(emitter, exempt, end);
        const enclosed: Exempt = .{ .first = exempt.first, .last = last };
        const loose: Elision = .{ .deferred = false, .exempt = enclosed, .forced = false };
        const riding = comment orelse return loose;
        if (enclosed.last != exempt.last) return loose;
        if (operator != first) return null;

        const nested = nested_columns(emitter, .{
            .end = end,
            .operand = operand,
            .operator = operator,
            .parenthesized = true,
        });

        if (nested + Comment.at(emitter, riding).columns() <= emitter.line_width) return null;
        return .{ .deferred = false, .exempt = exempt, .forced = true };
    }

    if (operator != first) return null;

    const riding = comment orelse return null;
    const split = emitter.splits_from(.{ .end = inner_close, .start = operand });
    if (split.found > priority_dot) return null;

    if (split.found == priority_dot) {
        if (split.count > 1) return null;
    }

    return settled_suffix(emitter, exempt, riding, .{
        .end = end,
        .operand = operand,
        .operator = operator,
        .parenthesized = false,
    });
}

fn settled_suffix(
    emitter: *const Emitter,
    exempt: Exempt,
    riding: u32,
    nested: Nested,
) Elision {
    assert(exempt.first <= exempt.last);
    assert(riding < emitter.tokens.len);
    assert(nested.operator < nested.operand);

    const width = nested_columns(emitter, nested);
    const noted = Comment.at(emitter, riding).columns();
    const bracketed = is_close(emitter.raw[nested.end]);
    const fits = width + noted <= emitter.line_width;
    const deferred = !fits and !bracketed and width <= emitter.line_width;

    return .{ .deferred = deferred, .exempt = exempt, .forced = !fits and !deferred };
}

fn items_after(emitter: *const Emitter, close_at: u32) bool {
    assert(close_at < emitter.tokens.len);
    assert(emitter.raw[close_at] == .paren_close);

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var scan = close_at + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .newline) return false;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (depth == 0) {
            if (kind == .colon) return false;
            if (kind == .comma) return true;
        }
    }

    return false;
}

fn unary_trailing(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end < emitter.tokens.len);

    var depth: u32 = 0;
    var previous: ?Kind = null;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (skipped) continue;

        if (depth == 0) {
            if (unary_commented(emitter, .{ .end = range.end, .start = scan }, previous)) {
                return scan;
            }
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        previous = kind;
    }

    return null;
}

fn unary_commented(emitter: *const Emitter, range: Range, previous: ?Kind) bool {
    assert(range.start < range.end);
    assert(range.end < emitter.tokens.len);

    if (previous) |prior| {
        const kind = emitter.raw[range.start];
        if (ends_operand(prior)) return false;

        if (kind == .not_keyword) {
            if (prior == .is_keyword) return false;
        }
    }

    const after = emitter.next_token(range) orelse return false;
    if (emitter.raw[after] != .comment) return false;

    const end = commented_end(emitter, range.start) orelse return false;
    return emitter.next_token(.{ .end = range.end + 1, .start = end }) == range.end;
}

fn commented_end(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (suffix.awaited(emitter, position)) |end| return end;
    if (!is_unary(emitter.raw[position])) return null;
    return power.unary_end(emitter, position);
}

fn commented_after(emitter: *const Emitter, range: Range) ?Exempt {
    assert(range.start < range.end);
    assert(range.end < emitter.tokens.len);

    const first = emitter.next_token(range) orelse return null;
    if (emitter.raw[first] != .comment) return null;

    var last = first;

    for (0..emitter.tokens.len) |_| {
        const next = emitter.next_token(.{ .end = range.end, .start = last }) orelse return null;
        if (emitter.raw[next] != .comment) break;

        last = next;
    }

    assert(first <= last);

    return .{ .first = first, .last = last };
}

fn comment_last(emitter: *const Emitter, exempt: Exempt, end: u32) u32 {
    assert(exempt.first <= exempt.last);
    assert(exempt.last < end);

    var scan = end;

    while (scan > exempt.last) : (scan -= 1) {
        if (emitter.raw[scan] == .comment) return scan;
    }

    return exempt.last;
}

fn nested_columns(emitter: *const Emitter, nested: Nested) u32 {
    assert(nested.operator < nested.operand);
    assert(nested.operand <= nested.end);

    const negated = emitter.raw[nested.operator] == .not_keyword;
    const opening = @as(u32, @intFromBool(nested.parenthesized)) + @intFromBool(negated);
    const closing: u32 = @intFromBool(nested.parenthesized);
    const indent = (emitter.indent + 1) * emitter.indent_width;

    const operator_columns = emitter.measured(.{
        .first = nested.operator,
        .last = nested.operator,
    });

    const operand_columns = emitter.measured(.{ .first = nested.operand, .last = nested.end });
    const width = indent + operator_columns + opening + operand_columns + closing;

    assert(width > operand_columns);

    return width;
}

fn suffixes_after(held: Kind) bool {
    assert(held.is_token());

    if (is_augmented(held)) return true;

    const result = switch (held) {
        .assert_keyword,
        .colon,
        .elif_keyword,
        .equal,
        .except_keyword,
        .identifier,
        .if_keyword,
        .in_keyword,
        .return_keyword,
        .star,
        .while_keyword,
        .with_keyword,
        => true,
        else => false,
    };

    if (result) assert(!is_augmented(held));

    return result;
}

fn accessed(emitter: *const Emitter, close_at: u32) bool {
    assert(close_at < emitter.tokens.len);
    assert(is_close(emitter.raw[close_at]));

    if (emitter.rider(close_at) == null) return false;

    const next = power.significant_after(emitter, close_at) orelse return false;
    return emitter.raw[next] == .dot;
}

fn elidable_close(emitter: *const Emitter, brackets: Brackets, held: Kind) Verdict {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);
    assert(held.is_token());

    const position = brackets.open_at;
    const close_at = brackets.close_at;
    const first = emitter.next_token(.{ .end = close_at, .start = position }) orelse return .kept;
    if (accessed(emitter, close_at)) return .kept;

    const assigning = held == .equal or held == .return_keyword or is_augmented(held);
    const yielded = assigning and held != .return_keyword and emitter.raw[first] == .yield_keyword;

    if (yielded) {
        return yield_elided(emitter, .{
            .close_at = close_at,
            .first = first,
            .open_at = position,
        });
    }

    if (assigning) {
        if (assigned_verdict(emitter, brackets)) |verdict| return verdict;
    }

    const elision = suffix_elided(emitter, brackets, held);
    const exempt = if (elision) |found| found.exempt else null;
    const suffixed = if (elision) |found| found.forced else false;
    const deferred = if (elision) |found| found.deferred else false;

    if (deferred) return .deferred;
    if (suffixed) return .of(elided_tail(emitter, brackets, held, exempt));

    const lambdaed = emitter.raw[first] == .lambda_keyword;
    const fitted = assigning and lambdaed;
    const multilined = !fitted and spanned.spans_deep(emitter, brackets);

    const spread = if (emitter.depth > 0)
        element_columns(emitter, brackets)
    else
        line_columns(emitter, close_at);

    const flat = suffix.flattens(emitter, brackets);
    const inner_range: Range = .{ .end = close_at, .start = first };
    const noted = comments_inside(emitter, inner_range, .{ .exempt = exempt, .flat = flat });
    const forced = item.forced(emitter, brackets);
    const relocated = held == .colon and onset.returns_lambda_fits(emitter, brackets);
    const overlong = (spread > emitter.line_width and !relocated) or multilined or noted or forced;
    const wrapped_message = held == .comma and emitter.wrap != null and emitter.messages(position);
    const annotated = held == .arrow and !onset.returns_bare(emitter, emitter.at_previous.?);
    const lambda_loose = lambdaed and !assigning and !wrapped_message and !annotated;
    const flags: LambdaFlags = .{ .fitted = fitted, .loose = lambda_loose, .overlong = overlong };
    if (lambda_verdict(emitter, brackets, first, flags)) |verdict| return verdict;

    const closing: Closing = .{
        .close_at = close_at,
        .first = first,
        .flat = flat,
        .held = held,
        .overlong = overlong,
        .plain = !wrapped_message and !fitted,
        .position = position,
        .quiet = !multilined and !noted and !forced,
    };

    if (kept(emitter, &closing)) return .kept;
    return .of(elided_tail(emitter, brackets, held, exempt));
}

fn assigned_verdict(emitter: *const Emitter, brackets: Brackets) ?Verdict {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    const position = brackets.open_at;
    const close_at = brackets.close_at;

    if (target_noted(emitter, brackets)) return .kept;
    if (onset.unwraps_comment(emitter, brackets)) return .{ .elided = close_at };
    if (concat.inlines_parens(emitter, brackets)) return .{ .elided = close_at };
    if (onset.inlined_atom_parens(emitter, position) != null) return .{ .elided = close_at };
    return null;
}

fn lambda_verdict(
    emitter: *const Emitter,
    brackets: Brackets,
    first: u32,
    flags: LambdaFlags,
) ?Verdict {
    assert(brackets.open_at < first);
    assert(first < brackets.close_at);

    const inner_range: Range = .{ .end = brackets.close_at, .start = first };
    const lambdaed = flags.fitted or flags.loose;

    if (lambdaed) {
        if (!onset.parenthesized_expression(emitter, brackets)) return .kept;
    }

    if (flags.loose) {
        if (spanned.lambda_spans(emitter, inner_range)) return .kept;

        if (lambda.unwraps(emitter, brackets)) |unwrapped| {
            return if (unwrapped) .{ .elided = brackets.close_at } else .kept;
        }

        if (flags.overlong) {
            if (!onset.lambda_omits(emitter, inner_range)) return .kept;
        }
    }

    if (flags.fitted) {
        if (comment_trails(emitter, inner_range)) return .kept;

        if (lambda.unwraps_valued(emitter, brackets)) |unwrapped| {
            return if (unwrapped) .{ .elided = brackets.close_at } else .kept;
        }
    }

    return null;
}

fn yield_elided(emitter: *const Emitter, yielded: Yielded) Verdict {
    assert(yielded.open_at < yielded.first);
    assert(yielded.first < yielded.close_at);
    assert(emitter.raw[yielded.first] == .yield_keyword);

    const first = yielded.first;
    const close_at = yielded.close_at;
    if (concat.parted_unjoined(emitter, .{ .close_at = close_at, .open_at = yielded.open_at })) {
        return .kept;
    }

    const last = emitter.prior_token(.{ .end = close_at, .start = first }) orelse first;
    if (yield_commented(emitter, .{ .first = first, .last = last })) return .kept;
    if (comment_trails(emitter, .{ .end = close_at, .start = first })) return .kept;

    const priority = emitter.priority_between(.{ .end = close_at, .start = first + 1 });
    const headed = onset.multiline_head(emitter, .{ .end = close_at, .start = first });
    const operated = headed or (priority > priority_dot and priority != priority_comma);

    if (operated) {
        const brackets: Brackets = .{ .close_at = close_at, .open_at = yielded.open_at };
        const overlong = line_columns(emitter, close_at) > emitter.line_width;
        const joined = expansion.concatenated(emitter, .{ .end = close_at, .start = first + 1 });
        const noted = expansion.bracketed(emitter, .{ .end = close_at, .start = first });
        const forced = noted or item.forced(emitter, brackets);
        const breaking = overlong or (!joined and forced);

        if (breaking) {
            const scoped: onset.Scoped = .{
                .dropped = yielded.open_at,
                .end = close_at,
                .start = yielded.open_at,
            };

            if (!emitter.omits(scoped)) return .kept;
        }
    }

    if (lambda.unwraps_yielded(emitter, .{ .end = close_at, .start = first })) |unwrapped| {
        if (!unwrapped) return .kept;
    }

    return .{ .elided = close_at };
}

fn comment_trails(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end < emitter.tokens.len);

    const last = emitter.prior_token(range) orelse return false;
    if (emitter.raw[last] != .comment) return false;
    return emitter.heads_line(last);
}

fn yield_commented(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(emitter.raw[run.first] == .yield_keyword);

    if (!suffix.absorbs(emitter, run.first)) return true;

    const operand = power.significant_after(emitter, run.first) orelse return false;
    const keyword = if (emitter.raw[operand] == .from_keyword) operand else run.first;
    const value = power.significant_after(emitter, keyword) orelse return false;
    var depth: u32 = 0;
    var scan = value;

    while (scan < run.last) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (kind == .comment) {
            const stays = depth == 0 and !suffix.trailer(emitter, scan);
            if (stays) return true;
        }
    }

    return false;
}

fn kept(emitter: *const Emitter, closing: *const Closing) bool {
    assert(closing.position < closing.close_at);
    assert(closing.first < closing.close_at);

    const position = closing.position;
    const close_at = closing.close_at;
    const held = closing.held;
    const returned = held == .arrow and onset.returns_bare(emitter, emitter.at_previous.?);
    if (kept_suffixed(emitter, closing)) return true;

    const annotated_return = held == .arrow and !returned;
    if (annotated_return) return kept_annotated(emitter, closing);

    const listed_with = held == .with_keyword and closing.overlong and
        emitter.listed_line(.{ .from = position + 1, .stop = close_at });
    if (listed_with) return true;

    if (held == .for_keyword) {
        return onset.target_kept(emitter, .{ .close_at = close_at, .open_at = position });
    }

    if (returned) return kept_returned(emitter, closing);
    if (awaited_fits(emitter, closing)) return false;
    if (kept_signed(emitter, closing)) return true;
    if (!closing.overlong) return false;
    if (!closing.plain) return false;
    if (awaited_kept(emitter, closing)) |keeps| return keeps;

    const targeted_equal = held == .equal and targeted(emitter, closing);
    if (targeted_equal) return false;

    if (held == .with_keyword) {
        const scoped: onset.Scoped = .{ .dropped = position, .end = close_at, .start = position };
        if (onset.with_target(emitter, scoped)) |omitted| return !omitted;
    }

    const assigning = held == .equal or held == .return_keyword or is_augmented(held);
    const ridden = assigning or held == .assert_keyword or held == .elif_keyword or
        held == .if_keyword or held == .while_keyword or held == .with_keyword;
    const dropped_ride = ridden and closing.quiet and !rides(emitter, .{
        .close_at = close_at,
        .open_at = position,
    });
    if (dropped_ride) return false;

    const bodied = held == .colon and emitter.lambdas(emitter.at_previous.?);

    if (bodied) {
        if (emitter.raw[closing.first] == .lambda_keyword) return true;
        return !emitter.omits_body(.{ .dropped = position, .end = close_at, .start = position });
    }

    const quiet_colon = held == .colon and closing.quiet;

    if (quiet_colon) {
        if (kept_assignment_annotation(emitter, close_at)) |splits| return splits;
    }

    const expands = held == .identifier and onset.cased(emitter) and
        onset.pattern_expands(emitter, .{ .end = close_at, .start = position + 1 });

    return expands or !emitter.omits(.{ .dropped = position, .end = close_at, .start = position });
}

fn kept_suffixed(emitter: *const Emitter, closing: *const Closing) bool {
    assert(closing.position < closing.close_at);
    assert(closing.close_at < emitter.tokens.len);

    if (!closing.plain) return false;
    return slice.suffix_parenthesizes(emitter, .{
        .bound = closing.close_at,
        .open_at = closing.position,
        .opener_at = emitter.at_previous.?,
    });
}

fn kept_signed(emitter: *const Emitter, closing: *const Closing) bool {
    assert(closing.position < closing.first);
    assert(closing.first < closing.close_at);

    if (closing.held != .colon) return false;
    if (!is_unary(emitter.raw[closing.first])) return false;
    return kept_assignment_annotation(emitter, closing.close_at) orelse false;
}

fn kept_assignment_annotation(emitter: *const Emitter, close_at: u32) ?bool {
    assert(close_at < emitter.tokens.len);
    assert(emitter.raw[close_at] == .paren_close);

    const equal_at = next_after_elided(emitter, close_at) orelse return null;
    if (emitter.raw[equal_at] != .equal) return null;
    return assignment.splits_annotation(emitter, equal_at) orelse false;
}

fn awaited_kept(emitter: *const Emitter, closing: *const Closing) ?bool {
    assert(closing.position < closing.close_at);
    assert(emitter.raw[closing.position] == .paren_open);

    if (closing.held != .await_keyword) return null;
    if (!closing.quiet) return null;
    if (emitter.depth > 0) return null;
    if (emitter.wrap != null) return null;

    const close_at = closing.close_at;
    if (onset.await_closing_fits(emitter, close_at + 1)) return null;
    if (onset.await_concat_multiline(emitter, .{
        .end = close_at,
        .start = closing.position + 1,
    })) return true;
    if (onset.await_gates(emitter)) return false;
    return null;
}

fn awaited_fits(emitter: *const Emitter, closing: *const Closing) bool {
    assert(closing.position < closing.close_at);
    assert(emitter.raw[closing.position] == .paren_open);

    if (closing.held != .await_keyword) return false;
    if (emitter.depth > 0) return false;

    const close_at = closing.close_at;

    if (assignment.awaited_pairs(emitter, .{
        .close_at = close_at,
        .open_at = closing.position,
    }) == null) return false;

    const await_at = emitter.at_previous orelse return false;
    const floor = emitter.line_first_at orelse return false;
    const prior = emitter.prior_token(.{ .end = await_at, .start = floor }) orelse return false;
    const yielded = emitter.raw[prior] == .yield_keyword;
    const first = if (yielded) prior else await_at;
    const operator = if (yielded) emitter.prior_token(.{ .end = prior, .start = floor }) else prior;
    const held = operator orelse return false;

    const column = if (emitter.raw[held] == .in_keyword)
        onset.iterable_column(emitter, held)
    else
        assignment.resumed_column(emitter, held);

    const resumed = column orelse return false;
    const width = columns_from(emitter, .{ .first = first, .last = close_at }, resumed);

    assert(width < std.math.maxInt(u32));

    return width <= emitter.line_width;
}

fn kept_annotated(emitter: *const Emitter, closing: *const Closing) bool {
    assert(closing.position < closing.close_at);
    assert(closing.first < closing.close_at);

    const position = closing.position;
    const close_at = closing.close_at;
    const first = closing.first;
    const last = emitter.prior_token(.{ .end = close_at, .start = position }) orelse return false;
    if (last < first) return false;

    const arrow_at = emitter.at_previous.?;
    const column = onset.returns_column(emitter, arrow_at, false);
    const brackets: Brackets = .{ .close_at = close_at, .open_at = position };
    const span: onset.Annotation = .{ .first = first, .last = last, .rest = close_at + 1 };

    return switch (onset.returns_layout(emitter, .{ .first = first, .last = last }, false)) {
        .best_fit => onset.returns_fitted(emitter, span) and
            onset.returns_overlong(emitter, brackets),
        .expands => onset.returns_overlong(emitter, brackets) or
            annotation_forced(emitter, closing),
        .never => false,
        .optional => !onset.returns_expanded(emitter, span, column),
    };
}

fn annotation_forced(emitter: *const Emitter, closing: *const Closing) bool {
    assert(closing.position < closing.close_at);
    assert(closing.first < closing.close_at);

    const close_at = closing.close_at;
    const first = closing.first;
    const range: Range = .{ .end = close_at, .start = first };
    if (comments_inside(emitter, range, .{ .exempt = null, .flat = closing.flat })) return true;
    return item.forced(emitter, .{ .close_at = close_at, .open_at = closing.position });
}

pub fn resumes(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    if (emitter.depth > 0) return false;
    if (emitter.elisions == 0) return false;

    const next = next_after_elided(emitter, comment) orelse return false;
    const kind = emitter.raw[next];
    return kind != .comment and !ends_line(kind);
}

fn kept_returned(emitter: *const Emitter, closing: *const Closing) bool {
    assert(closing.position < closing.close_at);
    assert(closing.first < closing.close_at);

    const position = closing.position;
    const close_at = closing.close_at;
    const first = closing.first;
    const inner = emitter.prior_token(.{ .end = close_at, .start = position }) orelse return true;
    const forced = !closing.flat and
        suffix.surfaced(emitter, .{ .end = close_at, .start = first });

    if (forced) return true;
    if (!closing.overlong) return false;
    if (inner < first) return false;

    const arrow_at = emitter.at_previous.?;
    const column = onset.returns_column(emitter, arrow_at, true);
    const span: onset.Annotation = .{ .first = first, .last = inner, .rest = close_at + 1 };

    return switch (onset.returns_layout(emitter, .{ .first = first, .last = inner }, true)) {
        .best_fit, .optional => !onset.returns_expanded(emitter, span, column),
        .expands => true,
        .never => false,
    };
}

fn target_noted(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);

    const equal_at = next_after_elided(emitter, brackets.close_at) orelse return false;
    if (emitter.raw[equal_at] != .equal) return false;

    const inner: Range = .{ .end = brackets.close_at, .start = brackets.open_at };
    const first = emitter.next_token(inner) orelse return false;
    if (emitter.raw[first] == .comment) return true;

    const last = emitter.prior_token(inner) orelse return false;
    return emitter.raw[last] == .comment;
}

fn targeted(emitter: *const Emitter, closing: *const Closing) bool {
    assert(closing.position < closing.close_at);
    assert(closing.first < closing.close_at);

    if (emitter.next_kind(closing.close_at) != .equal) return false;

    const last = emitter.prior_token(.{
        .end = closing.close_at,
        .start = closing.position,
    }) orelse return false;

    var scan = closing.first;

    while (scan <= last) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind != .identifier) {
            if (kind != .dot) return false;
        }
    }

    const floor = emitter.line_first_at orelse return false;
    const final = final_equal(emitter, closing.close_at) orelse return false;

    const width = emitter.indent * emitter.indent_width + emitter.measured(.{
        .first = floor,
        .last = final,
    });

    return width <= emitter.line_width;
}

fn final_equal(emitter: *const Emitter, close_at: u32) ?u32 {
    assert(close_at < emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var found: ?u32 = null;
    var scan = close_at + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (ends_line(kind)) break;
        if (kind == .comment) break;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (depth == 0) {
            if (kind == .equal) found = scan;
        }
    }

    return found;
}

fn rides(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    const end = next_after_elided(emitter, brackets.close_at) orelse return true;
    const kind = emitter.raw[end];
    const commented = kind == .comment or (kind == .colon and emitter.rider(end) != null);
    if (!commented) return true;

    const inner: Range = .{ .end = brackets.close_at, .start = brackets.open_at + 1 };
    if (emitter.splits_from(inner).found > priority_dot) return true;

    return emitter.wrap_rides(end);
}

fn elided_tail(
    emitter: *const Emitter,
    brackets: Brackets,
    held: Kind,
    exempt: ?Exempt,
) ?u32 {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);
    assert(held.is_token());
    if (exempt) |range| assert(range.first <= range.last);

    const imported = held == .import_keyword and emitter.line_first == .from_keyword;
    const with_listed = held == .with_keyword and item.parenthesizes(emitter, brackets.open_at);
    const excepted = emitter.python_version.at_least(.py314) and
        elided_except(emitter, held, brackets.close_at);
    const listing = imported or held == .for_keyword or with_listed or excepted;

    if (listing) {
        if (emitter.prior_token(.{ .end = brackets.close_at, .start = brackets.open_at })) |last| {
            if (emitter.raw[last] == .comma) return null;
        }
    }

    const headed = held == .elif_keyword or held == .if_keyword or held == .while_keyword;
    const iterated = held == .for_keyword;
    const targets: Targets = if (iterated) .iterated else if (listing) .listed else .none;
    const body: ElideBody = .{
        .brackets = brackets,
        .exempt = exempt,
        .headed = headed,
        .targets = targets,
    };

    if (!elided_body(emitter, &body)) return null;

    return brackets.close_at;
}

pub fn elided_body(emitter: *const Emitter, body: *const ElideBody) bool {
    assert(body.brackets.open_at < body.brackets.close_at);
    assert(body.brackets.close_at < emitter.tokens.len);
    if (body.exempt) |range| assert(range.first <= range.last);

    if (concat.parted_unjoined(emitter, body.brackets)) return false;

    const flat = suffix.flattens(emitter, body.brackets);
    const inner: Range = .{ .end = body.brackets.close_at, .start = body.brackets.open_at + 1 };
    var depth: u32 = 0;
    var held = false;
    var lambdas: u32 = 0;
    var prior: ?Kind = null;
    var scan = body.brackets.open_at + 1;

    while (scan < body.brackets.close_at) : (scan += 1) {
        const kind = emitter.raw[scan];
        const bracket = is_open(kind) or is_close(kind);

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -= 1;

        if (depth == 0) {
            if (kind == .lambda_keyword) lambdas += 1;
            if (kind == .colon) lambdas -|= 1;
        }

        if (!bracket) {
            const nested = kind == .comment and depth > 0;
            const trailed = flat and kind == .comment and suffix.passes(emitter, inner, scan);
            const lambda_parameter = lambdas > 0 and kind != .comment;

            const passed = nested or trailed or lambda_parameter or
                suffix.exempts(body.exempt, scan);

            if (!passed) {
                if (elided_stops(kind, prior, depth, body.targets, body.headed)) return false;
            }
        }

        if (!is_layout(kind)) {
            if (kind != .comment) {
                held = true;
                prior = kind;
            }
        }
    }

    return held;
}

fn elided_stops(kind: Kind, prior: ?Kind, depth: u32, targets: Targets, headed: bool) bool {
    assert(!is_open(kind));
    assert(!is_close(kind));

    if (kind == .comment) return true;
    if (depth > 0) return false;
    if (prior) |held| assert(held.is_token());

    const operand = if (prior) |held| ends_operand(held) else false;
    const unpacked = kind == .star or kind == .star_star;
    if (unpacked) return !operand and targets != .iterated;

    return switch (kind) {
        .for_keyword, .yield_keyword => true,
        .colon_equal => !headed,
        .comma => targets == .none,
        else => false,
    };
}

fn elided_except(emitter: *const Emitter, held: Kind, close_at: u32) bool {
    assert(close_at < emitter.tokens.len);
    assert(held.is_token());

    const starred = held == .star and emitter.at_previous != null and
        emitter.at_previous.? > 0 and
        emitter.raw[emitter.at_previous.? - 1] == .except_keyword;
    const matched = held == .except_keyword or starred;
    if (!matched) return false;
    return emitter.next_kind(close_at) == .colon;
}

fn elided_close(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(is_open(emitter.raw[position]));

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var scan = position;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;

        if (is_close(kind)) {
            depth -= 1;

            if (depth == 0) {
                if (kind == .paren_close) return scan;
                return null;
            }
        }
    }

    return null;
}

const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Comment = @import("comment.zig").Comment;
const Element = @import("../ir.zig").Element;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const Span = @import("../../stdx.zig").bounded.Span;
const TokenRun = @import("../python.zig").Run;
const blank_between = @import("blank.zig").between;
const blank_lines = @import("../python.zig").blank_lines;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const bracket_from = @import("head.zig").bracket_from;
const chains = @import("chains.zig");
const columns = @import("width.zig").columns;
const docstrings = @import("docstring.zig");
const elided = @import("elided.zig");
const ends_line = @import("../python.zig").ends_line;
const ends_operand = @import("../python.zig").ends_operand;
const interpolated = @import("interpolated.zig");
const is_augmented = @import("../python.zig").is_augmented;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const is_string_start = @import("../python.zig").is_string_start;
const kind_joined = @import("kinds.zig").kind_joined;
const kind_parted = @import("../python.zig").kind_parted;
const operates = @import("kinds.zig").operates;
const patterns = @import("patterns.zig");
const power = @import("power.zig");
const prefix_of = @import("literal.zig").prefix_of;
const priority_alias = @import("../python.zig").priority_alias;
const priority_comprehension = @import("../python.zig").priority_comprehension;
const priority_string = @import("../python.zig").priority_string;
const priority_string_trailed = @import("../python.zig").priority_string_trailed;
const slice = @import("slice.zig");
const statement = @import("statement.zig");
const stops_chain = @import("kinds.zig").stops_chain;
const suffix = @import("suffix.zig");

pub const Callee = struct {
    flat: bool,
    joins: bool,
};

pub const CommentAt = struct {
    comment: u32,
    position: u32,
};

pub const OperatorSpan = struct {
    operator: u32,
    position: u32,
};

pub const Run = struct {
    held: Kind,
    last: u32,
    spanned: ?u32,
    width: u32,
};

pub const Spacing = enum {
    none,
    flat,
    kept,
};

pub const StringParted = struct {
    first: u32,
    last: u32,
    result: u8,
};

pub const SplitsPart = struct {
    first: u32,
    last: u32,
    splits: bool,
};

const Context = enum {
    bounded,
    logical,
    negated,
};

const LineToken = struct {
    line_first: u32,
    token: u32,
};

const OperatorComment = struct {
    comment: u32,
    operator: u32,
};

const Unwrapped = struct {
    first: u32,
    last: u32,
    outer: u32,
};

const ValueSite = struct {
    comment: ?u32,
    opener: u32,
};

pub fn alone_columns(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    const last = emitter.concat_end(position) orelse return null;
    const count: u32 = @intCast(emitter.raw.len);
    const comment = emitter.next_token(.{ .end = count, .start = last }) orelse return null;
    if (emitter.raw[comment] != .comment) return null;
    if (!alone(emitter, comment)) return null;

    const run: TokenRun = .{ .first = position, .last = last };
    if (joined_end(emitter, run) != last) return null;

    const joined = elided.joined_columns(emitter, run);
    const noted = Comment.at(emitter, comment).columns();
    const reach = lead_columns(emitter, position) + joined + noted;

    assert(reach >= joined);

    return reach;
}

pub fn binary_float_end(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    const first = binary_first(emitter, position) orelse return null;
    if (prefix_binds(emitter, first)) return emitter.part_after(position);
    return float_stop(emitter, position);
}

pub fn binary_floats(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    return binary_first(emitter, position) != null;
}

pub fn trailer_after(emitter: *const Emitter, end: u32) bool {
    assert(end < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const next = emitter.part_after(end) orelse return false;
    const kind = emitter.raw[next];

    return kind == .bracket_open or kind == .dot or kind == .paren_open;
}

pub fn unhugs(emitter: *const Emitter, end: u32) bool {
    assert(end < emitter.raw.len);
    assert(kind_joined(emitter.raw[end]));

    if (trailer_after(emitter, end)) return true;
    if (prefixed_end(emitter, end)) return true;
    if (stands_alone(emitter, end)) return true;
    if (emitter.keyed(end)) return true;

    const first = concat_first(emitter, end);
    return first < end and context_from(emitter, .{ .end = end, .start = first }) == .logical;
}

pub fn prefixed_end(emitter: *const Emitter, end: u32) bool {
    assert(end < emitter.raw.len);
    assert(kind_joined(emitter.raw[end]));

    return prefixed(emitter, concat_first(emitter, end));
}

fn run_joins_run(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    if (subscript_commented(emitter, run)) return false;

    const found = callee(emitter, run, block_depth(emitter, run.first)) orelse return false;
    return found.joins;
}

fn subscript_commented(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    const count: u32 = @intCast(emitter.raw.len);
    const next = emitter.next_token(.{ .end = count, .start = run.last }) orelse return false;
    if (emitter.raw[next] != .comment) return false;

    const open_at = enclosing_open(emitter, run.first) orelse return false;
    if (emitter.raw[open_at] != .bracket_open) return false;

    const before = token_before(emitter, open_at) orelse return false;
    return ends_operand(emitter.raw[before]);
}

fn enclosing_open(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);

    var depth: u32 = 0;
    var scan = position;

    for (0..position) |_| {
        scan -= 1;

        const kind = emitter.raw[scan];
        const indentation = kind == .indent or kind == .dedent;
        if (indentation) return null;

        if (is_close(kind)) depth += 1;

        if (is_open(kind)) {
            if (depth == 0) {
                assert(scan < position);

                return scan;
            }

            depth -= 1;
        }
    }

    return null;
}

pub fn callee_from(emitter: *const Emitter, brackets: Brackets) u32 {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at <= emitter.raw.len);

    const first = emitter.next_token(.{ .end = brackets.close_at, .start = brackets.open_at });
    const last = emitter.prior_token(.{ .end = brackets.close_at, .start = brackets.open_at });

    const end = if (first) |head|
        callee_joins(emitter, .{ .first = head, .last = last orelse head })
    else
        null;

    const from = if (end) |held| held + 1 else brackets.open_at + 1;

    assert(from > brackets.open_at);
    assert(from <= brackets.close_at);

    return from;
}

pub fn callee_joins(emitter: *const Emitter, run: TokenRun) ?u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    if (!is_string_start(emitter.raw[run.first])) return null;

    const end = emitter.concat_end(run.first) orelse return null;
    if (end >= run.last) return null;
    if (power.trailed_end(emitter, end) != run.last) return null;

    const found = callee(emitter, .{ .first = run.first, .last = end }, emitter.indent) orelse {
        return null;
    };
    if (!found.joins) return null;

    assert(end < run.last);

    return end;
}

pub fn callee_lands(emitter: *const Emitter, target: CommentAt) bool {
    assert(target.position < target.comment);
    assert(emitter.raw[target.comment] == .comment);

    if (!kind_joined(emitter.raw[target.position])) return false;
    if (emitter.rider(target.position) != target.comment) return false;

    const first = concat_start(emitter, target.position) orelse return false;
    const run: TokenRun = .{ .first = first, .last = target.position };
    const found = callee(emitter, run, block_depth(emitter, first)) orelse return true;
    if (!found.flat) return false;
    return optional_parens(emitter, run);
}

pub fn callee_rides(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    const last = emitter.prior_token_before(comment) orelse return false;
    if (!kind_joined(emitter.raw[last])) return false;
    if (concat_start(emitter, last) == null) return false;
    if (!suffix.trailer(emitter, comment)) return false;
    return !callee_lands(emitter, .{ .comment = comment, .position = last });
}

pub fn binds_strings(emitter: *const Emitter, operator: u32) bool {
    assert(operator < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (boolean_operator(emitter.raw[operator])) return false;

    const head = operator_head(emitter, operator) orelse operator;
    const last = emitter.part_before(head) orelse return false;
    if (!kind_joined(emitter.raw[last])) return false;

    const first = concat_start(emitter, last) orelse return false;
    return !prefix_binds(emitter, first);
}

pub fn boundary_spacing(emitter: *const Emitter, operator: u32) Spacing {
    assert(operator < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!binary_operator(emitter, operator)) return .none;

    const last = emitter.part_before(operator) orelse return .none;
    if (!kind_joined(emitter.raw[last])) return .none;

    const first = concat_start(emitter, last) orelse return .none;
    if (!preceded_by_operator(emitter, first)) return .none;
    if (context_from(emitter, .{ .end = operator, .start = first }) == .logical) return .none;

    const tail = operator_tail(emitter, operator);
    const right = emitter.part_after(tail) orelse return .none;
    const dangling = suffix.operator_dangles(emitter, operator);
    const noted = noted_between(emitter, .{ .end = operator, .start = last }) != null;
    const trailing = noted or (riding_comment(emitter, tail) and !dangling);
    if (!trailing) return .none;
    if (led_between(emitter, .{ .end = right, .start = tail })) return .kept;

    return if (dangling) .none else .flat;
}

pub fn slice_laid(emitter: *const Emitter, span: OperatorSpan, cap: u8) bool {
    assert(span.operator < span.position);
    assert(span.position < emitter.raw.len);
    assert(cap > 0);

    if (boolean_operator(emitter.raw[span.operator])) return false;

    const prior = emitter.prior_token(.{
        .end = span.position,
        .start = span.operator,
    }) orelse return false;

    if (emitter.raw[prior] != .comment) return false;

    const head = operator_head(emitter, span.operator) orelse span.operator;
    const last = emitter.part_before(head) orelse return false;
    if (!kind_joined(emitter.raw[last])) return false;

    const first = concat_start(emitter, last) orelse return false;
    if (context_from(emitter, .{ .end = span.operator, .start = first }) == .logical) return false;

    const stop = chains.stop_ahead(emitter, span.operator);
    return slice_last(emitter, .{ .end = stop, .start = span.position }, cap);
}

pub fn leads_strings(emitter: *const Emitter, operator: u32) bool {
    assert(operator < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!binds_strings(emitter, operator)) return false;

    const head = operator_head(emitter, operator) orelse operator;
    const last = emitter.part_before(head).?;
    const between = emitter.source[emitter.tokens[last].end()..emitter.tokens[head].offset];
    if (std.mem.findScalar(u8, between, '\n') != null) return true;

    const first = concat_first(emitter, last);
    if (preceded_by_operator(emitter, first)) return false;
    return context_from(emitter, .{ .end = operator, .start = first }) != .logical;
}

pub fn leads_concat(emitter: *const Emitter, options: struct { noted: u32, operator: u32 }) bool {
    assert(options.operator < options.noted);
    assert(emitter.raw[options.noted] == .comment);

    if (!emitter.heads_line(options.noted)) return false;
    const head = operator_head(emitter, options.operator) orelse return false;
    if (emitter.marks.chains.raised(head, 0) == 0) return false;

    const right = emitter.part_after(options.noted) orelse return false;
    if (!is_string_start(emitter.raw[right])) return false;

    const second = emitter.part_after(emitter.part_end(right).?) orelse return false;
    return is_string_start(emitter.raw[second]);
}

pub fn bounded_after(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    if (emitter.raw[range.start] != .comment) return bounded_within(emitter, range);

    const after = emitter.part_after(range.start) orelse return false;

    if (binary_operator(emitter, after)) {
        const last = emitter.part_before(range.start).?;
        if (bounds_line(emitter, last)) return true;
    }

    var scan = range.start + 1;

    while (scan < range.end) : (scan += 1) {
        if (!kind_joined(emitter.raw[scan])) continue;
        if (bounds_line(emitter, scan)) return true;
    }

    return false;
}

pub fn bounded_within(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.raw.len);

    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        if (!kind_joined(emitter.raw[scan])) continue;
        if (bounds_operand(emitter, scan)) return true;
    }

    return false;
}

pub fn bounds(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.concat_at != null) return;
    if (bounds_queued(emitter, position)) return emitter.document.push(.boundary);
}

pub fn bounds_queued(emitter: *const Emitter, last: u32) bool {
    assert(last < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!emitter.suffixes.queued) return false;
    if (!bounds_operand(emitter, last)) return false;

    const count: u32 = @intCast(emitter.raw.len);
    const next = emitter.next_token(.{ .end = count, .start = last }) orelse return true;
    if (emitter.raw[next] != .comment) return true;
    return suffix.bound_at(emitter, emitter.tokens[next].offset) != null;
}

fn bounds_operand(emitter: *const Emitter, last: u32) bool {
    assert(last < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!kind_joined(emitter.raw[last])) return false;

    const start = emitter.part_start(last);
    const second = emitter.part_before(start) orelse return false;
    if (!kind_joined(emitter.raw[second])) return false;

    const next = emitter.part_after(last);
    const continued = if (next) |held| is_string_start(emitter.raw[held]) else false;
    if (continued) return false;

    const first = concat_first(emitter, last);
    const operator = emitter.part_before(first) orelse return false;
    if (!binary_operator(emitter, operator)) return false;
    if (iterates(emitter, operator)) return false;
    return preceded_by_operator(emitter, first);
}

pub fn iterates(emitter: *const Emitter, operator: u32) bool {
    assert(operator < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.raw[operator] != .in_keyword) return false;

    var depth: u32 = 0;
    var scan = operator;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (is_close(kind)) depth += 1;

        if (is_open(kind)) {
            if (depth == 0) return false;

            depth -= 1;
        }

        if (depth > 0) continue;
        if (kind == .for_keyword) return true;
        if (kind == .in_keyword) return false;
        if (ends_line(kind)) return false;
    }

    return false;
}

fn bounds_line(emitter: *const Emitter, last: u32) bool {
    assert(last < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!kind_joined(emitter.raw[last])) return false;

    const start = emitter.part_start(last);
    const second = emitter.part_before(start) orelse return false;
    if (!kind_joined(emitter.raw[second])) return false;

    const next = emitter.part_after(last);
    const continued = if (next) |held| is_string_start(emitter.raw[held]) else false;
    if (continued) return false;

    const first = concat_first(emitter, last);
    const operator = emitter.part_before(first) orelse return false;
    const head = operator_head(emitter, operator) orelse return false;

    return emitter.marks.chains.raised(head, 0) > 0;
}

fn led_between(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end < emitter.raw.len);

    var scan = range.start + 1;

    while (scan < range.end) : (scan += 1) {
        if (emitter.raw[scan] != .comment) continue;
        if (emitter.heads_line(scan)) return true;
    }

    return false;
}

fn noted_between(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end < emitter.raw.len);

    var scan = range.start + 1;

    while (scan < range.end) : (scan += 1) {
        if (emitter.raw[scan] == .comment) return scan;
    }

    return null;
}

fn operator_tail(emitter: *const Emitter, operator: u32) u32 {
    assert(operator < emitter.raw.len);
    assert(binary_operator(emitter, operator));

    const kind = emitter.raw[operator];
    const paired = negated_in(emitter, operator) or
        (kind == .is_keyword and emitter.next_kind(operator) == .not_keyword);
    if (!paired) return operator;

    const count: u32 = @intCast(emitter.raw.len);
    const tail = emitter.next_token(.{ .end = count, .start = operator }).?;

    assert(tail > operator);

    return tail;
}

fn riding_comment(emitter: *const Emitter, tail: u32) bool {
    assert(tail < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var scan = tail + 1;

    while (scan < emitter.raw.len) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;
        if (kind != .comment) return false;

        return !emitter.heads_line(scan);
    }

    return false;
}

pub fn binds_chain(emitter: *const Emitter, operator: u32) bool {
    assert(operator < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!binds_strings(emitter, operator)) return false;

    const head = operator_head(emitter, operator) orelse operator;
    const first = concat_first(emitter, emitter.part_before(head).?);

    return context_from(emitter, .{ .end = operator, .start = first }) != .logical;
}

pub fn keeps_operator(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!binary_operator(emitter, position)) return false;

    const tail = operator_tail(emitter, position);
    const from = (emitter.rider(tail) orelse tail) + 1;
    if (!emitter.comments_from(from)) return false;
    return binds_chain(emitter, position);
}

fn operates_alone(emitter: *const Emitter, operator: u32) bool {
    assert(operator < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (boolean_operator(emitter.raw[operator])) return false;

    const head = operator_head(emitter, operator) orelse return false;
    const last = emitter.part_before(head) orelse return false;
    if (!kind_joined(emitter.raw[last])) return false;

    const first = concat_first(emitter, last);
    if (prefix_binds(emitter, first)) return true;
    return context_from(emitter, .{ .end = operator, .start = first }) == .logical;
}

pub fn stands_alone(emitter: *const Emitter, end: u32) bool {
    assert(end < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!kind_joined(emitter.raw[end])) return false;

    const operator = emitter.part_after(end) orelse return false;
    if (!binary_operator(emitter, operator)) return false;

    const tail = operator_tail(emitter, operator);
    const right = emitter.part_after(tail) orelse return false;
    const noted = noted_between(emitter, .{ .end = right, .start = end }) orelse return false;
    if (binary_floats(emitter, noted)) return false;

    const first = concat_first(emitter, end);
    if (prefix_binds(emitter, first)) return true;
    return context_from(emitter, .{ .end = noted, .start = first }) == .logical;
}

pub fn breaks_join(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (patterns.breaks_alias(emitter, position)) return true;
    if (parted_join(emitter, position)) return true;
    return splits_part(emitter, position) or floats_parts(emitter, position);
}

fn floats_parts(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.concat_at != null) return false;
    if (!is_string_start(emitter.raw[position])) return false;

    const previous = emitter.previous orelse return false;
    if (!kind_joined(previous)) return false;
    if (string_parted(emitter, position, priority_string) != priority_string) return false;

    const run = emitter.marks.string_parted orelse return false;
    const operator = emitter.part_after(run.last) orelse return false;
    if (!binary_operator(emitter, operator)) return false;

    const right = emitter.part_after(operator_tail(emitter, operator)) orelse return false;
    const noted = noted_between(emitter, .{ .end = right, .start = run.last }) orelse return false;

    return binary_floats(emitter, noted);
}

fn parted_join(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.starting) return false;
    if (emitter.concat_at != null) return false;

    const at = emitter.at_previous orelse return false;

    if (!is_string_start(emitter.raw[position])) return false;

    const held = emitter.previous orelse return false;
    if (!kind_joined(held)) return false;

    var start = at;

    while (start > 0) {
        if (emitter.raw[start] != .comment) break;

        start -= 1;
    }

    var scan = start + 1;

    while (scan < position) : (scan += 1) {
        if (emitter.raw[scan] == .newline) return false;
    }

    const from = emitter.tokens[at].end();
    const to = emitter.tokens[position].offset;

    return blank_lines(emitter.source, .{ .end = to, .start = from }) > 0;
}

pub fn chain_joins(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    const nested: u32 = if (emitter.depth == 0) 1 else emitter.depth;
    const column = (emitter.indent + nested) * emitter.indent_width;

    if (alone_columns(emitter, position)) |reach| {
        return column + reach <= emitter.line_width;
    }

    const floor = chain_floor(emitter, position);
    const behind = concat_behind(emitter, .{ .end = position, .start = floor });

    if (!behind) {
        if (!concat_ahead(emitter, position)) return true;
    }

    if (behind) {
        if (callee_stop(emitter, position)) |stop| {
            const operator = emitter.part_before(position).?;
            const head = operator_head(emitter, operator).?;
            const span: TokenRun = .{ .first = head, .last = stop };

            return column + chain_columns(emitter, span) <= emitter.line_width;
        }
    }

    const edge = chain_edge(emitter, position, false) orelse return groups_alone(emitter, position);
    const start = @max(edge, floor);
    const stop = chain_edge(emitter, position, true) orelse return groups_alone(emitter, position);

    if (!statement.operand(emitter, position)) return true;
    return statement.chain_joined(emitter, position, .{ .first = start, .last = stop });
}

fn groups_alone(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    const end = emitter.concat_end(position) orelse return false;
    if (commented(emitter, .{ .first = position, .last = end })) return false;
    return context_from(emitter, .{ .end = end, .start = position }) == .logical;
}

fn chain_edge(emitter: *const Emitter, position: u32, forward: bool) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const held = if (forward)
        chains.edge_ahead(emitter, position)
    else
        chains.edge_back(emitter, position);

    const comment = held.comment orelse return held.position;
    const target: CommentAt = .{ .comment = comment, .position = position };
    return chain_edge_commented(emitter, target, held.position);
}

fn chain_edge_commented(emitter: *const Emitter, first: CommentAt, reached: u32) ?u32 {
    assert(emitter.raw[first.comment] == .comment);
    assert(emitter.raw.len == emitter.tokens.len);

    const forward = first.comment > first.position;
    const position = first.position;
    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var edge = reached;
    var scan = if (forward) first.comment - 1 else first.comment + 1;

    for (0..count) |_| {
        const next = if (forward) scan + 1 else scan -% 1;
        if (next >= count) return edge;

        scan = next;

        const kind = emitter.raw[scan];
        const inward = if (forward) is_open(kind) else is_close(kind);
        const outward = if (forward) is_close(kind) else is_open(kind);

        if (kind == .comment) {
            if (depth > 0) continue;

            const target: CommentAt = .{ .comment = scan, .position = position };

            if (forward) {
                if (chain_trails(emitter, scan)) return edge;
                if (chain_comment_floats(emitter, target)) continue;
            }

            if (chain_comment_stops(emitter, target, forward)) return edge;
            return null;
        }

        if (inward) depth += 1;

        if (outward) {
            if (depth == 0) return edge;

            depth -= 1;
        }

        if (depth == 0) {
            if (stops_chain(kind)) return edge;
        }

        edge = scan;
    }

    return edge;
}

fn chain_floor(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(emitter.depth <= bracket_depth_max);

    if (emitter.depth > 0) return 0;
    if (emitter.wrap == null) return 0;

    const floor = emitter.marks.wrapped;
    return if (floor <= position) floor else 0;
}

fn chain_trails(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .comment);

    const after = emitter.part_after(position) orelse return true;
    const kind = emitter.raw[after];

    return is_close(kind) or stops_chain(kind);
}

fn concat_ahead(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    const end = emitter.concat_end(position) orelse return false;
    const after = emitter.part_after(end) orelse return false;
    if (std.mem.findScalar(Kind, emitter.raw[end + 1 .. after], .newline) != null) return false;

    return operates(emitter.raw[after]) or negated_in(emitter, after);
}

fn concat_behind(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end < emitter.raw.len);
    assert(is_string_start(emitter.raw[range.end]));

    const operator = statement.prior(emitter, range.end) orelse return false;
    if (operator < range.start) return false;

    const head = operator_head(emitter, operator) orelse return false;
    const before = statement.prior(emitter, head) orelse return false;
    return ends_operand(emitter.raw[before]);
}

pub fn hold_unjoined(emitter: *Emitter, target: CommentAt) error{Overflow}!void {
    assert(target.position < target.comment);
    assert(emitter.raw[target.comment] == .comment);

    if (emitter.concat_at == target.position) try emitter.unjoin();

    return suffix.hold(emitter, .{ .comment = target.comment, .target = target.position });
}

pub fn groups_unjoined(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    if (emitter.depth == 0) {
        if (emitter.wrap == null) return null;
    }

    const end = emitter.concat_end(position) orelse return null;
    const run: TokenRun = .{ .first = position, .last = end };
    if (joined_end(emitter, run) == end) return null;
    if (commented(emitter, run)) return null;
    if (run_multiline(emitter, run)) return null;
    if (parts_broken(emitter, run)) return null;

    const second = second_part(emitter, .{ .first = emitter.part_end(position).?, .last = end });
    if (string_parted(emitter, second, priority_string) != 0) return null;

    assert(end > position);

    return end;
}

pub fn join_break(emitter: *const Emitter, position: u32, kind: Kind, own_line: bool) ?Element {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == kind);

    const grouped = emitter.depth > 0 or emitter.wrap != null;
    const broken = grouped and breaks_join(emitter, position);

    if (broken) return .hard_line;
    if (own_line) return null;
    if (!parts_joined(emitter, position, kind)) return null;
    return if (grouped) .line else .space;
}

pub fn parts_joined(emitter: *const Emitter, position: u32, kind: Kind) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == kind);

    if (!is_string_start(kind)) return false;

    const previous = emitter.previous orelse return false;
    if (!kind_joined(previous)) return false;
    if (emitter.keyed(position)) return false;
    return string_parted(emitter, position, priority_string) == 0;
}

pub fn leveled(emitter: *const Emitter, position: u32, priority: u8) u8 {
    assert(position < emitter.raw.len);
    assert(priority <= priority_comprehension);

    if (priority == priority_string) return string_parted(emitter, position, priority);
    if (emitter.raw[position] == .as_keyword) return priority_alias;

    if (!operates(emitter.raw[position])) {
        if (emitter.raw[position] != .not_keyword) return priority;
    }

    return emitter.marks.chains.raised(position, priority);
}

pub fn string_parted(emitter: *const Emitter, position: u32, priority: u8) u8 {
    assert(position < emitter.raw.len);
    assert(priority <= priority_comprehension);

    if (priority != priority_string) return priority;

    if (emitter.marks.string_parted) |held| {
        if (held.first < position) {
            if (position <= held.last) return held.result;
        }
    }

    const first = run_start(emitter, position);
    const last = run_end_from(emitter, position);

    assert(first <= position);
    assert(position <= last);

    const run: TokenRun = .{ .first = first, .last = last };
    const result = string_parted_run(emitter, run, position, priority);

    if (first < position) {
        emitter.marks.string_parted = .{
            .first = first,
            .last = last,
            .result = result,
        };
    }

    return result;
}

fn string_parted_run(
    emitter: *const Emitter,
    run: TokenRun,
    position: u32,
    priority: u8,
) u8 {
    assert(run.first <= position);
    assert(position <= run.last);

    if (trailer_after(emitter, run.last)) {
        if (run.first < run.last) {
            if (run_joins_run(emitter, run)) return 0;
        }

        return priority_string_trailed;
    }

    if (run.first == position) return priority;
    if (run_operand_run(emitter, run)) return 0;
    return priority;
}

pub fn opens_bare(
    emitter: *Emitter,
    run: TokenRun,
    held: Span,
) error{Overflow}!void {
    assert(run.first < run.last);
    assert(run.last < emitter.tokens.len);
    assert(held.length > 0);

    const plain = held.text(emitter.arena.const_slice())[0];
    const unprefixed = plain == '"' or plain == '\'';
    const documenting = unprefixed and docstrings.documents(emitter, run);

    if (documenting) docstrings.documented(emitter, docstrings.extent(emitter, run));

    emitter.at_previous = run.last;
    emitter.previous = emitter.raw[run.last];
    emitter.suppress_space = false;
    emitter.until = run.last + 1;
    emitter.concat_at = null;
    emitter.concat_span = .empty;

    const span = if (documenting) try docstrings.joined(emitter, held) else held;

    try emitter.document.push(.{ .text = .{ .source = .arena, .span = span } });

    if (suffix.held(emitter, run.last)) |comment_at| {
        try suffix.hold(emitter, .{ .comment = comment_at, .target = run.last });
    }
}

fn run_operand_run(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    if (!run_operated(emitter, run)) return false;
    if (prefix_binds_end(emitter, run)) return true;

    if (powered_end(emitter, run.first)) |end| {
        if (!emitter.powers.ends_at(end)) return true;
    }

    return context_from(emitter, .{ .end = run.last, .start = run.first }) == .logical;
}

fn powered_end(emitter: *const Emitter, first: u32) ?u32 {
    assert(first < emitter.raw.len);
    assert(is_string_start(emitter.raw[first]));

    const scan: statement.Scan = .{ .limit = 0, .position = first };
    const sign = statement.power_negated(emitter, scan) orelse return null;
    return power.unary_end(emitter, sign);
}

fn run_operated(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    var head = run.first;

    for (0..run.first) |_| {
        const prior = statement.prior(emitter, head) orelse break;
        const kind = emitter.raw[prior];
        const prefixes_run = kind == .await_keyword or signed_unary(emitter, prior);
        if (!prefixes_run) break;

        head = prior;
    }

    if (statement.prior(emitter, head)) |before| {
        if (statement.infix(emitter, before)) return true;
    }

    const after = emitter.part_after(run.last) orelse return false;
    if (std.mem.findScalar(Kind, emitter.raw[run.last + 1 .. after], .newline) != null) {
        return false;
    }
    return binary_operator(emitter, after);
}

fn run_start(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    var first = position;

    for (0..position) |_| {
        const prior = statement.prior(emitter, first) orelse break;
        if (!kind_joined(emitter.raw[prior])) break;

        first = emitter.part_start(prior);
    }

    assert(first <= position);

    return first;
}

pub fn run_end_from(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    var last = emitter.part_end(position).?;

    for (position..emitter.raw.len) |_| {
        const next = emitter.part_after(last) orelse break;
        if (std.mem.findScalar(Kind, emitter.raw[last + 1 .. next], .newline) != null) break;
        if (!is_string_start(emitter.raw[next])) break;

        last = emitter.part_end(next).?;
    }

    assert(last >= position);

    return last;
}

pub fn run_multiline(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    var scan = run.first;

    for (run.first..run.last + 1) |_| {
        if (scan > run.last) break;

        const stop = emitter.part_end(scan).?;
        const offset = emitter.tokens[scan].offset;
        const end = emitter.tokens[stop].end();
        if (std.mem.findScalar(u8, emitter.source[offset..end], '\n') != null) return true;

        scan = stop + 1;
    }

    return false;
}

pub fn callee_spreads(emitter: *const Emitter, open_at: u32) bool {
    assert(open_at < emitter.raw.len);
    assert(is_open(emitter.raw[open_at]));

    const comment = chain_comment(emitter, open_at) orelse return false;
    const last = emitter.prior_token_before(comment) orelse return false;
    if (!kind_joined(emitter.raw[last])) return false;
    if (emitter.rider(last) != comment) return false;

    const first = concat_start(emitter, last) orelse return false;
    if (callee_lands(emitter, .{ .comment = comment, .position = last })) return false;
    if (!optional_parens(emitter, .{ .first = first, .last = last })) return false;

    const close_at = emitter.closed_at(open_at) orelse return false;
    if (!listed(emitter, .{ .close_at = close_at, .open_at = open_at })) return false;

    const column = (block_depth(emitter, first) + 2) * emitter.indent_width;

    return column + emitter.measured(.{
        .first = open_at + 1,
        .last = close_at - 1,
    }) > emitter.line_width;
}

fn chain_comment(emitter: *const Emitter, open_at: u32) ?u32 {
    assert(open_at < emitter.raw.len);
    assert(is_open(emitter.raw[open_at]));

    var scan = open_at;

    for (0..open_at) |_| {
        const before = emitter.prior_token_before(scan) orelse return null;
        const kind = emitter.raw[before];

        if (kind == .comment) return before;

        if (is_close(kind)) {
            scan = emitter.opened_at(before) orelse return null;

            continue;
        }

        if (kind != .identifier) return null;

        const dot = emitter.prior_token_before(before) orelse return null;
        if (emitter.raw[dot] != .dot) return null;

        scan = dot;
    }

    return null;
}

fn listed(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.raw.len);

    var depth: u32 = 0;
    var scan = brackets.open_at + 1;

    while (scan < brackets.close_at) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        const separates = depth == 0 and kind == .comma;
        if (!separates) continue;

        const next = emitter.next_token(.{
            .end = brackets.close_at + 1,
            .start = scan,
        }) orelse return false;

        return next != brackets.close_at;
    }

    return false;
}

fn optional_parens(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    const open_at = token_before(emitter, run.first) orelse return false;
    if (emitter.raw[open_at] != .paren_open) return false;

    const end = power.trailed_end(emitter, run.last) orelse return false;
    const close_at = emitter.part_after(end) orelse return false;
    if (emitter.raw[close_at] != .paren_close) return false;

    const line_first = statement_first(emitter, open_at) orelse return false;
    const before = token_before(emitter, open_at) orelse return false;
    const after = emitter.part_after(close_at);
    const ended = statement_ends(emitter, close_at, after);
    const closer: Kind = if (after) |at| emitter.raw[at] else .newline;
    const body_ends = ended or closer == .comma or closer == .colon or is_close(closer);
    const line_token: LineToken = .{ .line_first = line_first, .token = before };
    const headed = closer == .colon and opens_line(emitter, line_token);
    const matched = std.mem.eql(u8, emitter.tokens[before].text(emitter.source), "match");

    return switch (emitter.raw[before]) {
        .equal, .return_keyword => ended,
        .arrow => closer == .colon and parameters_filled(emitter, before),
        .assert_keyword => before == line_first and (ended or closer == .comma),
        .await_keyword => ended and awaits_value(emitter, line_token),
        .colon => body_ends and slice.lambda_colon(emitter, before),
        .del_keyword => ended and before == line_first,
        .elif_keyword, .except_keyword, .if_keyword, .while_keyword => headed,
        .identifier => headed and matched,
        .in_keyword => closer == .colon and loops(emitter, line_first),
        .with_keyword => opens_line(emitter, line_token) and with_alone(emitter, after),
        else => ended and is_augmented(emitter.raw[before]),
    };
}

fn token_before(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var scan = position;

    for (0..position) |_| {
        scan -= 1;

        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (skipped) continue;

        assert(scan < position);

        return scan;
    }

    return null;
}

fn statement_first(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var depth: u32 = 0;
    var first = position;
    var lined = false;
    var scan = position;

    for (0..position) |_| {
        scan -= 1;

        const kind = emitter.raw[scan];
        const indentation = kind == .indent or kind == .dedent;
        if (indentation) break;

        if (is_close(kind)) depth += 1;

        if (is_open(kind)) {
            if (depth == 0) return null;

            depth -= 1;
        }

        if (depth > 0) continue;
        if (kind == .newline) lined = true;
        if (lined) continue;

        const content = !is_layout(kind) and kind != .comment;
        if (content) first = scan;
    }

    assert(first <= position);

    return first;
}

fn statement_ends(emitter: *const Emitter, close_at: u32, after: ?u32) bool {
    assert(close_at < emitter.raw.len);
    assert(emitter.raw[close_at] == .paren_close);
    if (after) |held| assert(held > close_at);

    const next = after orelse return true;
    if (emitter.raw[next] == .semicolon) return true;

    for (emitter.raw[close_at + 1 .. next]) |kind| {
        if (kind == .newline) return true;
    }

    return false;
}

fn opens_line(emitter: *const Emitter, line: LineToken) bool {
    assert(line.line_first <= line.token);
    assert(line.token < emitter.raw.len);

    if (line.token == line.line_first) return true;
    if (emitter.raw[line.line_first] != .async_keyword) return false;
    return emitter.next_token(.{ .end = line.token + 1, .start = line.line_first }) == line.token;
}

fn parameters_filled(emitter: *const Emitter, arrow_at: u32) bool {
    assert(arrow_at < emitter.raw.len);
    assert(emitter.raw[arrow_at] == .arrow);

    const close_at = emitter.part_before(arrow_at) orelse return false;
    if (emitter.raw[close_at] != .paren_close) return false;

    const inner = emitter.part_before(close_at) orelse return false;
    return emitter.raw[inner] != .paren_open;
}

fn awaits_value(emitter: *const Emitter, line: LineToken) bool {
    assert(line.line_first <= line.token);
    assert(emitter.raw[line.token] == .await_keyword);

    if (line.token == line.line_first) return true;

    const prior = emitter.part_before(line.token) orelse return false;
    const kind = emitter.raw[prior];

    return kind == .equal or kind == .return_keyword or is_augmented(kind);
}

fn loops(emitter: *const Emitter, line_first: u32) bool {
    assert(line_first < emitter.raw.len);

    const kind = emitter.raw[line_first];
    if (kind == .for_keyword) return true;
    if (kind != .async_keyword) return false;

    const next = emitter.part_after(line_first) orelse return false;
    return emitter.raw[next] == .for_keyword;
}

fn with_alone(emitter: *const Emitter, after: ?u32) bool {
    if (after) |held| assert(held < emitter.raw.len);

    const at = after orelse return false;
    if (emitter.raw[at] == .colon) return true;
    if (emitter.raw[at] != .as_keyword) return false;

    const target = emitter.part_after(at) orelse return false;
    const colon = emitter.part_after(target) orelse return false;
    return emitter.raw[colon] == .colon;
}

pub fn callee_stop(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    const end = emitter.concat_end(position) orelse return null;
    const after = emitter.part_after(end) orelse return null;

    switch (emitter.raw[after]) {
        .bracket_open, .dot, .paren_open => {},
        else => return null,
    }

    const primary = power.trailed_end(emitter, end) orelse return null;

    assert(primary > end);

    return bracket_from(emitter, .{ .first = after, .last = primary }) orelse primary;
}

pub fn chain_columns(emitter: *const Emitter, run: TokenRun) u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    var extra: u32 = 0;
    var held: ?Kind = null;
    var scan = run.first;
    var width: u32 = 0;

    while (scan <= run.last) {
        if (width > emitter.line_width) return width;

        const kind = emitter.raw[scan];
        const piece = emitter.tokens[scan];
        const skipped = emitter.drops(scan) or is_layout(kind) or piece.length == 0;

        if (skipped) {
            scan += 1;

            continue;
        }

        if (kind == .comment) {
            const lifted = held == .else_keyword or held == .if_keyword;
            const counted = !lifted and !emitter.heads_line(scan);

            if (counted) extra += Comment.at(emitter, scan).columns();

            scan += 1;

            continue;
        }

        const blank: u32 = if (held) |prior|
            @intFromBool(blank_between(emitter, prior, scan))
        else
            0;

        if (is_string_start(kind)) {
            if (joined_end(emitter, .{ .first = scan, .last = run.last })) |end| {
                width += elided.joined_columns(emitter, .{ .first = scan, .last = end }) + blank;
                held = emitter.raw[end];
                scan = end + 1;

                continue;
            }
        }

        if (kind == .f_string_start) {
            const end = emitter.format_end(scan);

            width += emitter.tokens[end].end() - piece.offset + blank;
            held = .f_string_end;
            scan = end + 1;

            continue;
        }

        width += columns(emitter, .{ .from = piece.offset, .to = piece.end() }) + blank;
        held = kind;
        scan += 1;
    }

    const tail = trailing_columns(emitter, run.last);

    assert(width + extra + tail < std.math.maxInt(u32));

    return width + extra + tail;
}

pub fn chain_comment_floats(emitter: *const Emitter, target: CommentAt) bool {
    assert(target.position < emitter.raw.len);
    assert(emitter.raw[target.comment] == .comment);

    const end = emitter.concat_end(target.position) orelse return false;
    if (target.comment <= end) return false;

    const stop = binary_float_end(emitter, target.comment) orelse return false;
    return later_concat(emitter, .{ .end = stop, .start = target.comment }) == null;
}

pub fn chain_comment_stops(
    emitter: *const Emitter,
    target: CommentAt,
    forward: bool,
) bool {
    assert(target.position < emitter.raw.len);
    assert(emitter.raw[target.comment] == .comment);

    if (forward) {
        const end = emitter.concat_end(target.position) orelse return false;
        if (target.comment <= end) return false;
    }

    const after = emitter.part_after(target.comment) orelse return false;
    const before = emitter.part_before(target.comment) orelse after;

    if (boolean_operator(emitter.raw[after])) return true;
    if (boolean_operator(emitter.raw[before])) return true;
    if (!forward) return stops_chain(emitter.raw[before]) or is_open(emitter.raw[before]);
    if (operates_alone(emitter, before)) return true;
    return alone(emitter, target.comment) or headed_alone(emitter, target.comment);
}

pub fn floats_binary(
    emitter: *Emitter,
    position: u32,
    kind: Kind,
    own_line: bool,
) error{Overflow}!bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == kind);

    if (kind != .comment) return false;
    if (own_line) return false;

    const stop = binary_float_end(emitter, position) orelse return false;
    const end = power_stop(emitter, .{ .end = stop, .start = position });
    const split = later_concat(emitter, .{ .end = end, .start = position }) orelse end;

    emitter.suffixes.broken = .{ .depth = emitter.depth, .end = split };

    if (emitter.heads_line(position)) {
        try suffix.push_line(emitter, position);
    } else {
        try suffix.push(emitter, position);
    }

    return true;
}

pub fn inlines_parens(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.raw.len);

    if (emitter.wrap == null) return false;
    if (emitter.depth > 0) return false;

    const first = emitter.next_token(.{
        .end = brackets.close_at,
        .start = brackets.open_at,
    }) orelse return false;

    const last = emitter.prior_token(.{
        .end = brackets.close_at,
        .start = brackets.open_at,
    }) orelse return false;

    return joined_end(emitter, .{ .first = first, .last = last }) == last;
}

pub fn inlines_value_comment(emitter: *const Emitter, comment: u32, head: ?Kind) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.depth > 0) return false;
    if (emitter.raw[comment] != .comment) return false;
    if (emitter.heads_line(comment)) return false;

    const held = head orelse return false;
    const assigning = held == .equal or held == .return_keyword or is_augmented(held);
    if (!assigning) return false;
    if (!comment_ends_line(emitter, comment)) return false;

    const unwrapped = unwrapped_concat(emitter, comment) orelse return false;
    const opener = emitter.prior_token_before(unwrapped.outer) orelse return false;
    if (emitter.raw[opener] != held) return false;
    if (!statement_level(emitter, opener)) return false;

    const flat_column = opener_column(emitter, opener) orelse return false;
    const joined = elided.joined_columns(emitter, .{
        .first = unwrapped.first,
        .last = unwrapped.last,
    });
    const noted = Comment.at(emitter, comment).columns();
    const nested_column = (emitter.indent + 1) * emitter.indent_width;

    if (flat_column + joined + noted <= emitter.line_width) return false;
    if (nested_column + joined + noted > emitter.line_width) return false;
    return pairs_after(emitter, opener);
}

pub fn joined_end(emitter: *const Emitter, run: TokenRun) ?u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    if (!is_string_start(emitter.raw[run.first])) return null;

    const end = emitter.concat_end(run.first) orelse return null;
    if (end > run.last) return null;

    const span: TokenRun = .{ .first = run.first, .last = end };
    const marks = emitter.marks_of(span) orelse return null;
    if (commented(emitter, span)) return null;
    if (emitter.join_quote(span, marks.format) == null) return null;
    if (interrupted(emitter, span)) return null;
    if (held_apart(emitter, end)) return null;

    assert(end > run.first);

    return end;
}

fn held_apart(emitter: *const Emitter, end: u32) bool {
    assert(end < emitter.raw.len);
    assert(kind_joined(emitter.raw[end]));

    const count: u32 = @intCast(emitter.raw.len);
    var comment = emitter.next_token(.{ .end = count, .start = end }) orelse return false;

    if (binary_operator(emitter, comment)) {
        const tail = operator_tail(emitter, comment);

        comment = emitter.next_token(.{ .end = count, .start = tail }) orelse return false;
    }

    if (emitter.raw[comment] != .comment) return false;
    if (emitter.heads_line(comment)) return false;

    const first = run_concat(emitter, comment) orelse return false;
    if (preceded_by_operator(emitter, first)) return false;
    if (context_of(emitter, .{ .comment = comment, .position = first }) == .logical) return false;
    return bound_held(emitter, comment);
}

fn bound_held(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    if (!slice.bounds_ahead(emitter, comment)) return false;

    const stop = float_stop(emitter, comment);
    if (later_concat(emitter, .{ .end = stop, .start = comment }) != null) return false;

    const after = emitter.part_after(comment) orelse return false;
    if (!binary_operator(emitter, after)) return true;

    const count: u32 = @intCast(emitter.raw.len);
    const tail = operator_tail(emitter, after);
    const next = emitter.next_token(.{ .end = count, .start = tail }) orelse return false;
    if (emitter.raw[next] != .comment) return true;
    return !emitter.heads_line(next);
}

fn interrupted(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    if (emitter.marks.bound.len == 0) return false;

    const floor = emitter.line_first_at orelse return false;
    if (floor >= run.first) return false;

    const line: Range = .{ .end = run.first, .start = floor };
    const anchor = suffix.floated_within(emitter, line) orelse return false;
    if (!suffix.levelled(emitter, .{ .end = run.first, .start = anchor })) return false;
    return bounds_operand(emitter, run.last);
}

pub fn parted_unjoined(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.raw.len);

    var depth: u32 = 0;
    var scan = brackets.open_at + 1;

    for (brackets.open_at + 1..brackets.close_at) |_| {
        if (scan >= brackets.close_at) break;

        const kind = emitter.raw[scan];

        if (is_open(kind)) {
            depth += 1;
            scan += 1;

            continue;
        }

        if (is_close(kind)) {
            depth -|= 1;
            scan += 1;

            continue;
        }

        if (depth > 0) {
            scan += 1;

            continue;
        }

        if (!is_string_start(kind)) {
            scan += 1;

            continue;
        }

        const end = emitter.concat_end(scan) orelse {
            scan = (emitter.part_end(scan) orelse scan) + 1;

            continue;
        };

        assert(end < brackets.close_at);

        const run: TokenRun = .{ .first = scan, .last = end };

        if (parts_broken(emitter, run)) {
            if (joined_end(emitter, run) != end) return true;
        }

        scan = end + 1;
    }

    return false;
}

pub fn parts_broken(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    var scan = run.first;

    for (run.first..run.last + 1) |_| {
        if (scan >= run.last) break;

        const stop = emitter.part_end(scan) orelse break;
        if (stop >= run.last) break;

        const next = stop + 1;
        const from = emitter.tokens[stop].end();
        const to = emitter.tokens[next].offset;

        assert(from <= to);

        if (blank_lines(emitter.source, .{ .end = to, .start = from }) > 0) return true;

        scan = next;
    }

    return false;
}

pub fn string_run(emitter: *const Emitter, run: TokenRun) ?Run {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    if (joined_end(emitter, run)) |end| {
        const joined = elided.joined_columns(emitter, .{ .first = run.first, .last = end });
        return .{ .held = emitter.raw[end], .last = end, .spanned = null, .width = joined };
    }

    if (emitter.raw[run.first] != .f_string_start) return null;

    const end = emitter.format_end(run.first);
    const offset = emitter.tokens[run.first].offset;
    const last = emitter.tokens[end].end();
    const spanned = emitter.spanned_from(.{ .end = last, .start = offset });

    assert(last > offset);

    return .{ .held = .f_string_end, .last = end, .spanned = spanned, .width = last - offset };
}

pub fn callee(emitter: *const Emitter, run: TokenRun, indent: u32) ?Callee {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);
    assert(indent <= run.first);

    const run_width = callee_columns(emitter, run) orelse return null;
    const trailer = power.significant_after(emitter, run.last) orelse return null;
    const end = power.trailed_end(emitter, run.last) orelse return null;
    if (end == run.last) return null;

    const rider = emitter.rider(run.last);
    const noted = if (rider) |at| Comment.at(emitter, at).columns() else 0;
    const column = (indent + 1) * emitter.indent_width;
    const lead = column + run_width + noted;
    const chain = lead + emitter.measured(.{ .first = trailer, .last = end });
    const opening = bracket_from(emitter, .{ .first = trailer, .last = end }) orelse end;
    const opening_rider = if (is_open(emitter.raw[opening])) emitter.rider(opening) else null;
    const opening_noted = if (opening_rider) |at| Comment.at(emitter, at).columns() else 0;
    const head = lead + emitter.measured(.{ .first = trailer, .last = opening }) + opening_noted;

    assert(head <= chain + opening_noted);

    return .{
        .flat = rider != null and chain <= emitter.line_width,
        .joins = head <= emitter.line_width,
    };
}

fn callee_columns(emitter: *const Emitter, run: TokenRun) ?u32 {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    if (joined_end(emitter, run) == run.last) return elided.joined_columns(emitter, run);
    if (emitter.concat_end(run.first) != run.last) return null;
    if (commented(emitter, run)) return null;
    if (run_multiline(emitter, run)) return null;
    return emitter.measured(.{ .first = run.first, .last = run.last });
}

pub fn splits_part(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.concat_at != null) return false;
    if (!is_string_start(emitter.raw[position])) return false;

    const previous = emitter.previous orelse return false;
    if (!kind_joined(previous)) return false;

    const at = emitter.at_previous orelse return false;
    if (!kind_joined(emitter.raw[at])) return false;

    if (emitter.marks.splits_part) |held| {
        if (held.first <= position) {
            if (position <= held.last) return held.splits;
        }
    }

    const first = concat_first(emitter, at);
    const count: u32 = @intCast(emitter.raw.len);

    const end = joined_end(emitter, .{ .first = first, .last = count - 1 }) orelse {
        const last = run_end_from(emitter, position);

        emitter.marks.splits_part = .{ .first = first, .last = last, .splits = false };

        return false;
    };

    if (position > end) return false;

    const splits = splits_value(emitter, .{ .first = first, .last = end });

    emitter.marks.splits_part = .{ .first = first, .last = end, .splits = splits };

    return splits;
}

pub fn splits_value(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    const site = value_site(emitter, run) orelse return false;
    const flat_column = opener_column(emitter, site.opener) orelse return false;

    if (joined_end(emitter, run) != run.last) return false;

    if (parts_after(emitter, site.opener)) return true;

    const joined = elided.joined_columns(emitter, run);
    const noted = if (site.comment) |at| Comment.at(emitter, at).columns() else 0;
    const nested_column = (emitter.indent + 1) * emitter.indent_width;

    if (flat_column + joined + noted <= emitter.line_width) return false;
    if (nested_column + joined + noted > emitter.line_width) return true;
    return !pairs_after(emitter, site.opener);
}

fn pairs_after(emitter: *const Emitter, opener: u32) bool {
    assert(opener < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const settled = emitter.marks.settled orelse return true;
    if (settled.equal_at != opener) return true;

    const found = settled.found orelse return true;
    return found.column < emitter.line_width;
}

fn parts_after(emitter: *const Emitter, opener: u32) bool {
    assert(opener < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const settled = emitter.marks.settled orelse return false;
    if (settled.equal_at != opener) return false;

    const found = settled.found orelse return false;

    return found.parted;
}

fn alone(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    const first = trailed_concat(emitter, comment) orelse return false;
    if (prefix_binds(emitter, first)) return true;
    return context_of(emitter, .{ .comment = comment, .position = first }) == .logical;
}

fn headed_alone(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    if (!emitter.heads_line(comment)) return false;

    const last = emitter.part_before(comment) orelse return false;
    if (!kind_joined(emitter.raw[last])) return false;

    const first = concat_start(emitter, last) orelse return false;
    const after = emitter.part_after(comment) orelse return false;
    if (!binary_operator(emitter, after)) return false;

    return context_of(emitter, .{ .comment = comment, .position = first }) == .logical;
}

fn binary_first(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    if (emitter.depth == 0) {
        if (emitter.wrap == null) return null;
    }

    const first = run_concat(emitter, position) orelse return null;
    if (preceded_by_operator(emitter, first)) return null;
    if (context_of(emitter, .{ .comment = position, .position = first }) == .logical) return null;
    if (bound_held(emitter, position)) return null;

    assert(first < position);

    return first;
}

pub fn boolean_operator(kind: Kind) bool {
    assert(kind.is_token());

    return kind == .and_keyword or kind == .or_keyword;
}

fn block_depth(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var depth: u32 = 0;

    for (emitter.raw[0..position]) |kind| {
        if (kind == .indent) depth += 1;
        if (kind == .dedent) depth -|= 1;
    }

    assert(depth <= position);

    return depth;
}

fn binary_operator(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const kind = emitter.raw[position];

    if (kind == .and_keyword) return false;
    if (kind == .or_keyword) return false;
    return operates(kind) or negated_in(emitter, position);
}

fn comment_ends_line(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    const count: u32 = @intCast(emitter.raw.len);
    var scan = comment + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (ends_line(kind)) return true;
        if (emitter.tokens[scan].length == 0) continue;
        return false;
    }

    return true;
}

fn context_of(emitter: *const Emitter, target: CommentAt) Context {
    assert(target.position < target.comment);
    assert(emitter.raw[target.comment] == .comment);

    return context_from(emitter, .{ .end = target.comment, .start = target.position });
}

fn context_from(emitter: *const Emitter, range: Range) Context {
    assert(range.start < range.end);
    assert(range.end < emitter.raw.len);

    const after = emitter.part_after(range.end);
    const powered = after != null and emitter.raw[after.?] == .star_star;
    const behind = context_before(emitter, range.start, powered);
    if (behind != .bounded) return behind;

    const stop = chains.stop_ahead(emitter, range.end);
    if (stop == emitter.raw.len) return .bounded;

    return if (boolean_operator(emitter.raw[stop])) .logical else .bounded;
}

fn context_before(emitter: *const Emitter, first: u32, starts_powered: bool) Context {
    assert(first < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (power_negates(emitter, first, starts_powered)) return .negated;

    const guard = chains.guard_back(emitter, first) orelse return .bounded;

    return if (boolean_operator(emitter.raw[guard])) .logical else .negated;
}

fn power_negates(emitter: *const Emitter, first: u32, starts_powered: bool) bool {
    assert(first < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var depth: u32 = 0;
    var powered = starts_powered;
    var scan = first;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (is_close(kind)) depth += 1;

        if (is_open(kind)) {
            if (depth == 0) return false;

            depth -= 1;

            continue;
        }

        const skipped = depth > 0 or kind == .comment;
        if (skipped) continue;

        if (kind == .star_star) {
            powered = true;

            continue;
        }

        if (signed_unary(emitter, scan)) {
            if (powered) return true;

            continue;
        }

        const bounded = is_layout(kind) or operates(kind) or stops_chain(kind);
        if (bounded) return false;
    }

    return false;
}

fn signed_unary(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const kind = emitter.raw[position];
    const unary = kind == .minus or kind == .plus or kind == .tilde;
    if (!unary) return false;

    const prior = statement.prior(emitter, position) orelse return true;
    return !ends_operand(emitter.raw[prior]);
}

fn concat_first(emitter: *const Emitter, last: u32) u32 {
    assert(last < emitter.raw.len);
    assert(kind_joined(emitter.raw[last]));

    var first = emitter.part_start(last);

    for (0..last) |_| {
        const prior = emitter.part_before(first) orelse break;
        if (!kind_joined(emitter.raw[prior])) break;

        first = emitter.part_start(prior);
    }

    assert(first <= last);

    return first;
}

fn concat_start(emitter: *const Emitter, last: u32) ?u32 {
    assert(last < emitter.raw.len);
    assert(kind_joined(emitter.raw[last]));

    const first = concat_first(emitter, last);
    if (emitter.part_end(first) == last) return null;

    assert(first < last);

    return first;
}

fn float_stop(emitter: *const Emitter, comment: u32) u32 {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    return chains.stop_ahead(emitter, comment);
}

fn slice_last(emitter: *const Emitter, range: Range, cap: u8) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.raw.len);

    var depth: u32 = 0;
    var previous: ?Kind = null;

    for (emitter.raw[range.start..range.end]) |kind| {
        const skipped = is_layout(kind) or kind == .comment;
        if (skipped) continue;

        const operator = depth == 0 and operates(kind);

        if (operator) {
            if (kind_parted(kind, previous) >= cap) return false;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        previous = kind;
    }

    return true;
}

fn later_concat(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    var depth: u32 = 0;
    var scan = range.start + 1;

    while (scan < range.end) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        const skipped = depth > 0 or !is_string_start(kind);

        if (skipped) {
            scan += 1;

            continue;
        }

        const part = emitter.part_end(scan) orelse return null;
        const last = emitter.concat_end(scan) orelse part;
        const inside = last > part and last < range.end;

        if (inside) {
            if (lone_operand(emitter, .{ .first = scan, .last = last })) {
                return second_part(emitter, .{ .first = part, .last = last });
            }
        }

        scan = last + 1;
    }

    return null;
}

fn lead_columns(emitter: *const Emitter, first: u32) u32 {
    assert(first < emitter.raw.len);
    assert(is_string_start(emitter.raw[first]));

    const before = emitter.part_before(first) orelse return 0;
    const kind = emitter.raw[before];
    const piece = emitter.tokens[before];
    const width = columns(emitter, .{ .from = piece.offset, .to = piece.end() });
    const tight = kind == .minus or kind == .plus or kind == .tilde;
    const prefix = prefixed(emitter, first);

    if (!prefix) {
        const spaced = operates(kind) or kind == .not_keyword;
        if (!spaced) return 0;
    }

    const gap: u32 = if (prefix) @intFromBool(!tight) else 1;
    const lead = width + gap;

    assert(lead >= width);

    return lead;
}

fn lone_operand(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    if (prefixed(emitter, run.first)) return false;

    const after = emitter.part_after(run.last) orelse return true;
    const kind = emitter.raw[after];
    const trailer = kind == .dot or kind == .paren_open or kind == .bracket_open;

    return !trailer;
}

pub fn negated_in(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.raw[position] != .not_keyword) return false;
    return emitter.next_kind(position) == .in_keyword;
}

fn operator_concat(emitter: *const Emitter, target: OperatorComment) ?u32 {
    assert(target.operator < target.comment);
    assert(emitter.raw[target.comment] == .comment);

    if (emitter.heads_line(target.comment)) return null;
    if (boolean_operator(emitter.raw[target.operator])) return null;

    const next = emitter.next_token(.{
        .end = @intCast(emitter.raw.len),
        .start = target.comment,
    }) orelse return null;

    const dangled = emitter.raw[next] != .comment and
        suffix.operator_dangles(emitter, target.operator);

    if (dangled) return null;

    const head = operator_head(emitter, target.operator) orelse return null;
    const last = emitter.part_before(head) orelse return null;
    if (!kind_joined(emitter.raw[last])) return null;

    const first = concat_start(emitter, last) orelse return null;
    if (prefix_binds(emitter, first)) return null;

    assert(first < target.operator);

    return first;
}

pub fn operator_head(emitter: *const Emitter, operator: u32) ?u32 {
    assert(operator < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const kind = emitter.raw[operator];

    if (kind == .not_keyword) {
        const prior = emitter.part_before(operator) orelse return null;
        if (emitter.raw[prior] != .is_keyword) return null;

        return prior;
    }

    if (!operates(kind)) return null;
    if (kind != .in_keyword) return operator;

    const prior = emitter.part_before(operator) orelse return operator;
    if (emitter.raw[prior] == .not_keyword) return prior;
    return operator;
}

fn opener_column(emitter: *const Emitter, opener: u32) ?u32 {
    assert(opener < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const floor = emitter.line_first_at orelse return null;
    if (floor > opener) return null;

    const column = emitter.indent * emitter.indent_width + emitter.measured(.{
        .first = floor,
        .last = opener,
    }) + 1;

    assert(column > 0);

    return column;
}

fn prefix_binds(emitter: *const Emitter, first: u32) bool {
    assert(first < emitter.raw.len);
    assert(is_string_start(emitter.raw[first]));

    return prefix_binds_end(emitter, .{ .first = first, .last = run_end_from(emitter, first) });
}

fn prefix_binds_end(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);
    assert(is_string_start(emitter.raw[run.first]));

    if (!prefixed(emitter, run.first)) return false;

    const after = emitter.part_after(run.last) orelse return true;
    if (emitter.raw[after] != .star_star) return true;

    const before = emitter.part_before(run.first).?;
    return emitter.raw[before] == .await_keyword;
}

fn prefixed(emitter: *const Emitter, first: u32) bool {
    assert(first < emitter.raw.len);
    assert(is_string_start(emitter.raw[first]));

    const before = emitter.part_before(first) orelse return false;
    const kind = emitter.raw[before];
    const unary = kind == .minus or kind == .plus or kind == .tilde;

    if (kind == .await_keyword) return true;
    if (!unary) return false;

    const prior = emitter.part_before(before) orelse return true;
    return !ends_operand(emitter.raw[prior]);
}

fn power_stop(emitter: *const Emitter, range: Range) u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    if (emitter.powers.count == 0) return range.end;

    var scan = range.start + 1;

    while (scan < range.end) : (scan += 1) {
        if (emitter.powers.ends_at(scan)) return scan;
    }

    return range.end;
}

fn preceded_by_operator(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    const operator = emitter.part_before(position) orelse return false;
    const head = operator_head(emitter, operator) orelse return false;
    const before = emitter.part_before(head) orelse return false;
    return ends_operand(emitter.raw[before]);
}

fn run_concat(emitter: *const Emitter, comment: u32) ?u32 {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    const before = emitter.part_before(comment) orelse return null;

    if (!kind_joined(emitter.raw[before])) {
        return operator_concat(emitter, .{ .comment = comment, .operator = before });
    }

    const first = concat_start(emitter, before) orelse return null;
    const after = emitter.part_after(comment) orelse return null;
    if (!binary_operator(emitter, after)) return null;

    assert(first < comment);

    return first;
}

fn second_part(emitter: *const Emitter, run: TokenRun) u32 {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    const next = run.first + 1;

    assert(is_string_start(emitter.raw[next]));

    return next;
}

fn trailing_columns(emitter: *const Emitter, stop: u32) u32 {
    const count: u32 = @intCast(emitter.raw.len);

    assert(stop < count);
    assert(emitter.raw.len == emitter.tokens.len);

    var scan = stop;
    var extra: u32 = 0;

    if (emitter.next_token(.{ .end = count, .start = scan })) |next| {
        if (emitter.raw[next] == .comma) {
            extra += 1;
            scan = next;
        }
    }

    const nested_bare = extra == 0 and emitter.depth > 0;

    if (nested_bare) {
        const held = emitter.frame();
        const trailing_comma = !held.trailed and (held.commas or held.owes);
        const closing = trailing_comma and emitter.separates_closing(scan, held.kind);

        if (closing) extra += 1;
    }

    if (emitter.next_token(.{ .end = count, .start = scan })) |after| {
        if (emitter.raw[after] == .comment) {
            const outside = emitter.depth == 0 and emitter.wrap != null and after >= emitter.wrap.?;

            if (!outside) {
                if (!emitter.heads_line(after)) extra += Comment.at(emitter, after).columns();
            }
        }
    }

    if (scan > stop) assert(extra > 0);

    return extra;
}

fn trailed_concat(emitter: *const Emitter, comment: u32) ?u32 {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    if (emitter.heads_line(comment)) return null;

    const before = emitter.prior_token_before(comment) orelse return null;
    if (!kind_joined(emitter.raw[before])) return null;

    const first = concat_start(emitter, before) orelse return null;
    const count: u32 = @intCast(emitter.raw.len);
    const after = emitter.next_token(.{ .end = count, .start = comment }) orelse return null;
    const operator = binary_operator(emitter, after) or boolean_operator(emitter.raw[after]);
    if (!operator) return null;

    assert(first < comment);

    return first;
}

fn unwrapped_concat(emitter: *const Emitter, comment: u32) ?Unwrapped {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    var close_at = emitter.prior_token_before(comment) orelse return null;
    var outer_open: ?u32 = null;

    for (0..bracket_depth_max) |_| {
        if (emitter.raw[close_at] != .paren_close) break;

        const open_at = emitter.opened_at(close_at) orelse return null;
        if (outer_open == null) outer_open = open_at;

        close_at = emitter.prior_token(.{ .end = close_at, .start = open_at }) orelse return null;
    }

    if (!kind_joined(emitter.raw[close_at])) return null;

    const first = concat_start(emitter, close_at) orelse return null;
    if (joined_end(emitter, .{ .first = first, .last = close_at }) != close_at) return null;

    const open_at = outer_open orelse return .{ .first = first, .last = close_at, .outer = first };
    var check = first;

    for (0..bracket_depth_max) |_| {
        if (check <= open_at) break;

        const prior = emitter.prior_token_before(check) orelse return null;
        if (emitter.raw[prior] != .paren_open) return null;

        check = prior;
    }

    if (check != open_at) return null;

    return .{ .first = first, .last = close_at, .outer = open_at };
}

fn value_site(emitter: *const Emitter, run: TokenRun) ?ValueSite {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    const count: u32 = @intCast(emitter.raw.len);
    var left = run.first;
    var right = run.last;

    if (emitter.depth == 0) {
        if (emitter.wrap == null) return null;

        for (0..bracket_depth_max) |_| {
            const before = emitter.prior_token_before(left) orelse break;
            if (emitter.raw[before] != .paren_open) break;

            const closed = emitter.closed_at(before) orelse break;
            if (emitter.next_token(.{ .end = count, .start = right }) != closed) break;

            left = before;
            right = closed;
        }
    } else if (emitter.depth == 1) {
        const open_at = emitter.prior_token_before(left) orelse return null;
        if (emitter.raw[open_at] != .paren_open) return null;

        const close_at = emitter.closed_at(open_at) orelse return null;
        if (emitter.next_token(.{ .end = count, .start = right }) != close_at) return null;

        left = open_at;
        right = close_at;
    } else {
        return null;
    }

    const opener = emitter.prior_token_before(left) orelse return null;
    const kind = emitter.raw[opener];
    const assigning = kind == .equal or kind == .return_keyword or is_augmented(kind);
    if (!assigning) return null;
    if (!statement_level(emitter, opener)) return null;

    var scan = right + 1;

    while (scan < count) : (scan += 1) {
        const after = emitter.raw[scan];
        if (ends_line(after)) return .{ .comment = null, .opener = opener };
        if (emitter.tokens[scan].length == 0) continue;

        if (after == .comment) {
            if (emitter.heads_line(scan)) return null;
            if (!comment_ends_line(emitter, scan)) return null;

            return .{ .comment = scan, .opener = opener };
        }

        return null;
    }

    return .{ .comment = null, .opener = opener };
}

fn code_after(emitter: *const Emitter, position: u32) ?Kind {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.raw.len);
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;
        if (kind == .comment) continue;
        return kind;
    }

    return null;
}

pub fn commented(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    const count: u32 = @intCast(emitter.raw.len);
    var crossed = false;
    var scan = run.last + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .comment) {
            crossed = true;

            continue;
        }

        if (crossed) {
            if (is_string_start(kind)) return true;
        }

        break;
    }

    crossed = false;
    scan = run.first;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (kind == .comment) {
            crossed = true;

            continue;
        }

        const ended = kind == .f_string_end or kind == .string_bytes or kind == .string_plain;
        return crossed and ended;
    }

    return false;
}

fn statement_level(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (is_close(kind)) depth += 1;

        if (is_open(kind)) {
            if (depth == 0) return false;

            depth -= 1;
        }

        if (depth == 0) {
            if (kind == .newline) return true;
        }
    }

    return depth == 0;
}

pub fn trailed(emitter: *const Emitter, run: TokenRun) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.raw.len);

    if (run.last + 1 == emitter.raw.len) return false;
    if (emitter.raw[run.last + 1] != .comment) return false;
    if (code_after(emitter, run.last + 1) != .paren_close) return false;

    const end_offset = emitter.tokens[run.last].end();
    const comment_offset = emitter.tokens[run.last + 1].offset;
    const trailing = emitter.source[end_offset..comment_offset];
    if (std.mem.findScalar(u8, trailing, '\n') != null) return false;

    var before: ?u32 = null;
    var last = run.first;
    var scan = run.first;

    while (scan <= run.last) {
        assert(emitter.raw[scan] != .newline);

        const closed = emitter.part_end(scan).?;

        if (closed < run.last) before = closed;

        last = scan;
        scan = closed + 1;
    }

    const prior = before orelse return false;
    const spacing = emitter.source[emitter.tokens[prior].end()..emitter.tokens[last].offset];
    if (std.mem.findScalar(u8, spacing, '\n') == null) return false;

    const paren = emitter.prior_token_before(run.first) orelse return false;
    if (emitter.raw[paren] != .paren_open) return false;

    const head = emitter.prior_token_before(paren) orelse return false;
    const kind = emitter.raw[head];
    const assigning = kind == .equal or kind == .return_keyword or is_augmented(kind);
    if (!assigning) return false;
    return statement_level(emitter, head);
}

pub fn hugs_literal(emitter: *const Emitter, position: u32, call: bool) bool {
    assert(position < emitter.raw.len);
    assert(is_open(emitter.raw[position]));

    if (!call) return false;
    if (emitter.raw[position] != .paren_open) return false;

    const count: u32 = @intCast(emitter.tokens.len);
    const scan = emitter.next_token(.{ .end = count, .start = position }) orelse return false;
    const starts = emitter.tokens[scan].offset;
    const between = emitter.source[emitter.tokens[position].end()..starts];
    if (std.mem.findScalar(u8, between, '\n') != null) return false;

    const end = emitter.part_end(scan) orelse return false;
    if (end >= count) return false;
    if (!is_multiline_triple_string(emitter, .{ .end = end, .scan = scan })) return false;

    const after = emitter.next_token(.{ .end = count, .start = end }) orelse return false;
    return is_close(emitter.raw[after]);
}

fn is_multiline_triple_string(
    emitter: *const Emitter,
    options: struct { end: u32, scan: u32 },
) bool {
    assert(options.scan <= options.end);
    assert(options.end < emitter.tokens.len);

    const kind = emitter.raw[options.scan];
    const stringed = kind == .f_string_start or kind == .string_bytes or kind == .string_plain;
    if (!stringed) return false;

    const literal_start = emitter.tokens[options.scan].offset;
    const literal_end = emitter.tokens[options.end].end();
    const literal = emitter.source[literal_start..literal_end];
    const quoted = literal[prefix_of(literal)..];

    const tripled = std.mem.startsWith(u8, quoted, "\"\"\"") or
        std.mem.startsWith(u8, quoted, "'''");

    if (!tripled) return false;
    if (std.mem.findScalar(u8, literal, '\n') == null) return false;

    if (kind == .f_string_start) {
        return interpolated.lined(emitter, .{ .first = options.scan, .last = options.end });
    }

    return true;
}

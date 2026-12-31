const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Comment = @import("comment.zig").Comment;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const Source = @import("../ir.zig").Source;
const Span = @import("../../stdx.zig").bounded.Span;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const comment_head = @import("comment.zig").comment_head;
const concat = @import("concat.zig");
const element_depth_max = @import("../python.zig").element_depth_max;
const elided = @import("elided.zig");
const ends_operand = @import("../python.zig").ends_operand;
const gap = @import("../python.zig").gap;
const interpolated = @import("interpolated.zig");
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const is_unary = @import("../python.zig").is_unary;
const kind_joined = @import("kinds.zig").kind_joined;
const kind_parted = @import("../python.zig").kind_parted;
const onset = @import("onset.zig");
const operates = @import("kinds.zig").operates;
const power = @import("power.zig");
const priority_comma = @import("../python.zig").priority_comma;
const priority_comparator = @import("../python.zig").priority_comparator;
const priority_comprehension = @import("../python.zig").priority_comprehension;
const priority_dot = @import("../python.zig").priority_dot;
const priority_logic = @import("../python.zig").priority_logic;
const priority_power = @import("../python.zig").priority_power;
const priority_string = @import("../python.zig").priority_string;
const slice = @import("slice.zig");
const suffix_held_max = @import("../print.zig").suffix_held_max;

pub const Broken = struct {
    depth: u32,
    end: u32,
};

pub const Carried = struct {
    delegate: u32,
    end: u32,
    operand: u32,
};

pub const Commented = struct {
    comment: u32,
    target: u32,
};

pub const Dangled = struct {
    delegate: ?u32,
    operand: u32,
};

pub const End = struct {
    kept: u32,
    position: u32,
};

pub const Exempt = struct {
    first: u32,
    last: u32,
};

const Gap = struct {
    literal: u32,
    position: u32,
};

pub const State = struct {
    broken: ?Broken,
    deferred: bool,
    held: bool,
    queued: bool,

    pub const empty: State = .{
        .broken = null,
        .deferred = false,
        .held = false,
        .queued = false,
    };
};

pub fn awaited(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    const kind = emitter.raw[position];
    const keyword = kind == .await_keyword or kind == .yield_keyword or kind == .from_keyword;
    if (!keyword) return null;

    const comment = emitter.next_token(.{ .end = count, .start = position }) orelse return null;
    if (emitter.raw[comment] != .comment) return null;

    const operand = power.significant_after(emitter, position) orelse return null;
    const first = emitter.raw[operand];
    if (first == .comma) return null;
    if (is_close(first)) return null;

    if (kind == .yield_keyword) {
        if (first == .from_keyword) return null;
    }

    if (kind == .from_keyword) {
        const prior = significant_before(emitter, position) orelse return null;
        if (emitter.raw[prior] != .yield_keyword) return null;
    }

    assert(operand > comment);

    const end = operand_end(emitter, kind, operand) orelse return null;
    if (enclosed(emitter, .{ .close_at = end, .open_at = operand })) return null;

    return end;
}

pub fn absorbs(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .yield_keyword);

    const count: u32 = @intCast(emitter.tokens.len);
    const next = emitter.next_token(.{ .end = count, .start = position }) orelse return true;
    const operand = power.significant_after(emitter, position) orelse return true;
    if (is_close(emitter.raw[operand])) return true;

    const delegated = emitter.raw[operand] == .from_keyword;

    if (emitter.raw[next] == .comment) {
        if (delegated) return carried(emitter, position) != null;
        return awaited(emitter, position) != null;
    }

    if (!delegated) return true;

    const after = emitter.next_token(.{ .end = count, .start = operand }) orelse return true;
    if (emitter.raw[after] != .comment) return true;
    return awaited(emitter, operand) != null;
}

pub fn accessor(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    const count: u32 = @intCast(emitter.tokens.len);
    const close_at = significant_before(emitter, comment) orelse return false;
    if (emitter.raw[close_at] != .paren_close) return false;
    if (emitter.rider(close_at) != comment) return false;

    const opening = emitter.next_token(.{ .end = count, .start = comment }) orelse return false;
    if (std.mem.findScalar(Kind, emitter.raw[comment + 1 .. opening], .newline) != null) {
        return false;
    }

    if (emitter.raw[opening] != .dot) return false;
    return parenthesized(emitter, close_at);
}

pub fn annotates(emitter: *const Emitter, close_at: u32) bool {
    assert(close_at < emitter.tokens.len);
    assert(emitter.raw[close_at] == .paren_close);

    const arrow = power.significant_after(emitter, close_at) orelse return false;
    if (emitter.raw[arrow] != .arrow) return false;

    const opening = power.significant_after(emitter, arrow) orelse return false;
    if (emitter.raw[opening] != .paren_open) return false;

    const closing = emitter.closed_at(opening) orelse return false;
    const first = power.significant_after(emitter, opening) orelse return false;
    const last = emitter.prior_token(.{ .end = closing, .start = opening }) orelse return false;

    if (power.primary_end(emitter, first) != last) return false;

    const subscripted = emitter.raw[last] == .bracket_close;
    const never = emitter.raw[first] == .paren_open and is_close(emitter.raw[last]);
    const shaped = subscripted or never;

    if (!shaped) return false;
    return surfaced(emitter, .{ .end = closing, .start = first });
}

fn bounds(emitter: *const Emitter, kind: Kind) bool {
    assert(kind.is_token());
    assert(emitter.depth <= bracket_depth_max);

    if (kind != .colon) return false;
    if (!emitter.suffixes.held) return false;
    if (emitter.depth == 0) return false;
    if (emitter.marks.lambdas.at(emitter.depth)) return false;

    const frame = emitter.frame();

    return frame.kind == .bracket_open and frame.call;
}

pub fn breaks(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    if (owed(emitter, position)) try emitter.document.push(.broken);
}

pub fn carried(emitter: *const Emitter, position: u32) ?Carried {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    if (emitter.raw[position] != .yield_keyword) return null;

    const comment = emitter.next_token(.{ .end = count, .start = position }) orelse return null;
    if (emitter.raw[comment] != .comment) return null;

    const delegate = power.significant_after(emitter, position) orelse return null;
    if (emitter.raw[delegate] != .from_keyword) return null;

    const operand = power.significant_after(emitter, delegate) orelse return null;
    if (emitter.raw[operand] == .comma) return null;
    if (is_close(emitter.raw[operand])) return null;

    const end = yielded_end(emitter, operand) orelse return null;
    if (enclosed(emitter, .{ .close_at = end, .open_at = operand })) return null;

    assert(delegate > comment);

    return .{ .delegate = delegate, .end = end, .operand = operand };
}

pub fn carries(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    if (dangled(emitter, position)) |dangle| return dangles(emitter, position, dangle);

    const carry = carried(emitter, position) orelse return;
    const riding = emitter.rider(position);

    try emitter.texted(carry.delegate, true);
    try emitter.opens_power(.{ .end = carry.end, .position = carry.delegate, .riding = riding });

    var scan = (riding orelse position) + 1;

    while (scan < carry.operand) : (scan += 1) {
        if (emitter.raw[scan] != .comment) continue;

        try emitter.heading(scan, .comment, true);
        try emitter.comment(scan, true);
    }

    emitter.until = carry.operand;
}

pub fn ends(emitter: *Emitter, end: End) error{Overflow}!void {
    assert(end.position < emitter.tokens.len);
    assert(end.kept <= element_depth_max);

    try emitter.ends_element(end.kept);
    try breaks(emitter, end.position);
}

pub fn exempts(exempt: ?Exempt, position: u32) bool {
    if (exempt) |given| assert(given.first <= given.last);

    const range = exempt orelse return false;
    return position >= range.first and position <= range.last;
}

pub fn flattens(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    if (emitter.raw[brackets.open_at] != .paren_open) return false;

    const first = power.significant_after(emitter, brackets.open_at) orelse return false;
    const last = significant_before(emitter, brackets.close_at) orelse return false;

    if (last < first) return false;

    const start = unary_skipped(emitter, .{ .first = first, .last = last }) orelse return false;
    if (power.primary_end(emitter, start) != last) return false;

    const before = significant_before(emitter, brackets.open_at) orelse return true;
    const called = start == first and is_close(emitter.raw[last]);
    const never = emitter.raw[start] == .paren_open;

    return switch (emitter.raw[before]) {
        .arrow => never or !onset.returns_bare(emitter, before),
        .colon => !slice.lambda_colon(emitter, before) or called,
        .comma => never or !emitter.messages(brackets.open_at),
        .if_keyword => never or !onset.guards(emitter, before),
        else => true,
    };
}

pub fn flushes(emitter: *Emitter, close_at: u32) error{Overflow}!void {
    assert(close_at < emitter.tokens.len);
    assert(is_close(emitter.raw[close_at]));

    if (!emitter.suffixes.deferred) return;
    if (emitter.depth > 0) return;

    emitter.suffixes.deferred = false;

    const open_at = elided.undoubled(emitter, emitter.opened_at(close_at).?, false);
    const operator = emitter.next_token(.{ .end = close_at, .start = open_at }).?;
    const comment = held(emitter, operator).?;

    assert(emitter.raw[close_at] == .paren_close);

    return push(emitter, comment);
}

pub fn gapped(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    return gapped_with(emitter, .{ .literal = emitter.literals.gap, .position = position });
}

pub fn held(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const comment = holds(emitter, position) orelse return null;
    if (emitter.skip == comment) return null;
    if (line_held(emitter, position) >= suffix_held_max) return null;

    assert(comment > position);
    assert(emitter.raw[comment] == .comment);

    return comment;
}

fn hoists(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    const last = unpacked(emitter, position) orelse return;
    const lined = !emitter.pending_break and !emitter.parted();

    if (lined) try emitter.document.push(.hard_line);

    var scan = position + 1;

    while (scan <= last) : (scan += 1) {
        if (emitter.raw[scan] != .comment) continue;

        try emitter.heading(scan, .comment, true);
        try emitter.comment(scan, true);
    }

    assert(emitter.pending_break);

    emitter.until = last + 1;
}

pub fn precedes(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    try hoists(emitter, position);

    if (!is_unary(emitter.raw[position])) try floats(emitter, position);

    try follows(emitter, position);

    if (bounds(emitter, emitter.raw[position])) emitter.pending_break = true;
}

pub fn bound_at(emitter: *const Emitter, offset: u32) ?u32 {
    assert(offset <= emitter.source.len);
    assert(emitter.marks.bound.len <= emitter.source.len);

    const bound = emitter.marks.bound;
    const index = std.sort.binarySearch(u32, bound, offset, offset_order) orelse return null;

    assert(bound[index] == offset);

    return @intCast(index);
}

fn offset_order(offset: u32, marked: u32) std.math.Order {
    assert(offset < std.math.maxInt(u32));
    assert(marked < std.math.maxInt(u32));

    const order = std.math.order(offset, marked);

    if (offset == marked) assert(order == .eq);
    if (offset < marked) assert(order == .lt);

    return order;
}

pub fn floated_columns(emitter: *const Emitter, range: Range) u32 {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    if (range.start == range.end) return 0;
    if (floated_within(emitter, range) == null) return 0;

    for (emitter.raw[range.end..], range.end..) |kind, index| {
        if (kind == .newline) return 0;
        if (kind != .comment) continue;

        return floating_columns(emitter, @intCast(index));
    }

    return 0;
}

fn floating_columns(emitter: *const Emitter, comment: u32) u32 {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    const token = emitter.tokens[comment];
    var columns: u32 = 0;
    var offset = token.offset;

    for (0..token.length) |_| {
        const span = floating(emitter, .{ .comment = comment, .offset = offset }) orelse break;

        columns += Comment.of(span.text(emitter.source)).columns();
        offset = span.end() + @as(u32, gap.len);
    }

    if (columns > 0) assert(columns > gap.len);

    return columns;
}

pub fn floated_within(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    const bound = emitter.marks.bound;
    const from = emitter.tokens[range.start].offset;
    var index = std.sort.partitionPoint(u32, bound, from, offset_before);
    if (index == bound.len) return null;
    if (bound[index] > emitter.tokens[range.end - 1].offset) return null;

    for (range.start..range.end) |scan| {
        if (index == bound.len) return null;

        const position: u32 = @intCast(scan);
        const token = emitter.tokens[position];
        if (token.offset > bound[index]) return null;
        if (emitter.raw[position] == .comment) return null;

        const anchored = token.offset == bound[index] and token.length > 0;
        if (!anchored) continue;
        if (!is_open(emitter.raw[position])) return position;

        index += 1;
    }

    return null;
}

pub fn levelled(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.raw.len);

    var depth: u32 = 0;

    for (emitter.raw[range.start..range.end]) |kind| {
        if (is_open(kind)) depth += 1;

        if (is_close(kind)) {
            if (depth == 0) return false;

            depth -= 1;
        }
    }

    return depth == 0;
}

fn offset_before(offset: u32, marked: u32) bool {
    assert(offset < std.math.maxInt(u32));
    assert(marked < std.math.maxInt(u32));

    return marked < offset;
}

fn floating(emitter: *const Emitter, options: struct { comment: u32, offset: u32 }) ?Span {
    assert(emitter.raw[options.comment] == .comment);
    assert(options.offset >= emitter.tokens[options.comment].offset);

    const token = emitter.tokens[options.comment];
    if (options.offset >= token.end()) return null;

    const index = bound_at(emitter, options.offset) orelse return null;
    const end = emitter.marks.bound[index + 1];

    assert(end > options.offset);
    assert(end <= token.end());

    return .{ .offset = options.offset, .length = end - options.offset };
}

pub fn floats(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const first = emitter.raw[position];
    const anchored = first != .comment and !is_layout(first) and !is_open(first);
    if (!anchored) return;
    if (bound_at(emitter, emitter.tokens[position].offset) == null) return;
    if (!is_unary(first)) assert(emitter.depth == 0);

    for (emitter.raw[position..], position..) |kind, index| {
        if (kind == .newline) break;
        if (kind != .comment) continue;

        const comment: u32 = @intCast(index);
        const token = emitter.tokens[comment];
        var offset = token.offset;

        for (0..token.length) |_| {
            const span = floating(emitter, .{ .comment = comment, .offset = offset }) orelse break;
            const noted = Comment.of(span.text(emitter.source));
            const source: Source = if (noted.pragma) .suffix_pragma else .suffix;

            emitter.suffixes.queued = true;

            try queued(emitter, &noted, gap, source);

            offset = span.end() + @as(u32, gap.len);
        }
    }

    if (annotates_enclosed(emitter, position)) return emitter.document.push(.boundary_ahead);
}

fn annotates_enclosed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(!is_open(emitter.raw[position]));

    if (emitter.depth > 0) return false;
    if (!is_unary(emitter.raw[position])) return false;

    const operand = power.significant_after(emitter, position) orelse return false;
    if (!is_open(emitter.raw[operand])) return false;

    const arrow_at = onset.header_arrow(emitter) orelse return false;
    return arrow_at < position;
}

fn follows(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    if (!emitter.pending_break) return;
    if (emitter.depth == 0) return;
    if (!operates(emitter.raw[position])) return;

    const prior = emitter.prior_token_before(position) orelse return;
    if (emitter.raw[prior] != .comment) return;

    const riding = emitter.rider(position) orelse return;
    if (operator_dangles(emitter, position)) return;
    if (unpacked(emitter, position) != null) return;

    if (emitter.heads_line(prior)) {
        try emitter.heading(riding, .comment, true);
        try emitter.comment(riding, true);
    } else if (floated_comment(emitter, prior)) {
        try push(emitter, riding);
    } else {
        try gapped(emitter, riding);
        try emitter.text(riding, false);
    }

    assert(emitter.pending_break);

    emitter.skip = riding;
}

pub fn hold(emitter: *Emitter, commented: Commented) error{Overflow}!void {
    assert(commented.target < commented.comment);
    assert(emitter.raw[commented.comment] == .comment);
    assert(emitter.skip == null);

    emitter.skip = commented.comment;

    if (!is_unary(emitter.raw[commented.target])) return trailed(emitter, commented);
    if (defers(emitter, commented.target)) return emitter.document.push(.broken);

    try push(emitter, commented.comment);

    if (emitter.depth == 0) {
        if (emitter.wrap == null) return;
    }

    const end = power.unary_end(emitter, commented.target) orelse {
        return emitter.document.push(.broken);
    };

    assert(end > commented.comment);

    if (emitter.suffixes.broken) |earlier| {
        const nested = earlier.depth == emitter.depth and earlier.end < end;
        if (nested) return;
    }

    emitter.suffixes.broken = .{ .depth = emitter.depth, .end = end };
}

pub fn holder(emitter: *const Emitter, comment: u32) ?u32 {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    const operator = significant_before(emitter, comment) orelse return null;
    if (held(emitter, operator) != comment) return null;

    assert(operator < comment);

    return operator;
}

pub fn lands_last(emitter: *Emitter, comment: u32) error{Overflow}!void {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    const token = emitter.tokens[comment];
    var offset = token.offset;

    for (0..token.length) |_| {
        const span = floating(emitter, .{ .comment = comment, .offset = offset }) orelse break;

        offset = span.end() + @as(u32, gap.len);
    }

    if (offset >= token.end()) return;

    const noted = Comment.of(emitter.source[offset..token.end()]);
    const source: Source = if (noted.pragma) .suffix_pragma else .suffix;

    return queued(emitter, &noted, gap, source);
}

pub fn lands(emitter: *const Emitter, commented: Commented) bool {
    assert(commented.target < commented.comment);
    assert(emitter.raw[commented.comment] == .comment);

    if (fielded(emitter, commented.comment)) return true;

    const end = power.trailed_end(emitter, commented.target) orelse return false;
    if (end <= commented.comment) return false;
    return fluent_after(emitter, .{ .first = commented.target, .last = end });
}

pub fn lifts(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    const colon = significant_before(emitter, range.start) orelse return false;
    if (emitter.raw[colon] != .colon) return false;
    if (!slice.lambda_colon(emitter, colon)) return false;

    const last = emitter.prior_token(range) orelse return false;
    const kind = emitter.raw[last];
    const bracketed = kind == .paren_close or kind == .bracket_close;
    if (!bracketed) return false;
    if (power.primary_end(emitter, range.start) != last) return false;

    const open_at = emitter.opened_at(last) orelse return false;
    const prior = significant_before(emitter, open_at) orelse return false;
    if (!ends_operand(emitter.raw[prior])) return false;
    if (kind == .bracket_close) return true;
    if (!slice.lambda_bounds(emitter, .{ .first = colon, .last = last })) return true;
    return emitter.primary_bracket(.{ .close_at = range.end, .open_at = colon }) != null;
}

pub fn listed(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    var commas: u32 = 0;
    var depth: u32 = 0;
    var scan = run.first;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (kind == .comma) {
            if (depth == 0) commas += 1;
        }
    }

    return commas > @intFromBool(emitter.raw[run.last] == .comma);
}

pub fn opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.tokens.len);
    assert(is_open(emitter.raw[position]));
    assert(emitter.depth > 0);

    if (!emitter.suffixes.held) return;

    const comment = chained(emitter, position) orelse return;
    const operand = holder(emitter, comment) orelse return;
    if (is_unary(emitter.raw[operand])) return;

    const end = power.trailed_end(emitter, operand) orelse return;
    const opening = emitter.next_token(.{ .end = end + 1, .start = comment }) orelse return;
    if (bounded(emitter, .{ .first = opening, .last = end }) != position) return;

    emitter.suffixes.held = false;

    return emitter.document.push(.broken);
}

pub fn operator_dangles(emitter: *const Emitter, operator: u32) bool {
    assert(operator < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const priority = binary_priority(emitter, operator);
    const arithmetic = priority > priority_dot and priority < priority_comparator;
    if (!arithmetic) return false;
    if (emitter.rider(operator) == null) return false;

    const offset = emitter.tokens[operator].offset;
    var before = emitter.part_before(operator).?;

    for (0..operator) |_| {
        const between = emitter.source[emitter.tokens[before].end()..offset];
        const parted = std.mem.findScalar(u8, between, '\n') != null;
        const passed = parted and !queued_between(emitter, .{ .end = operator, .start = before });
        if (passed) return true;
        if (!left_parenthesized(emitter, before, priority)) return false;

        before = emitter.part_before(before) orelse return false;
    }

    return false;
}

fn queued_between(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    const comment = emitter.next_token(range) orelse return false;
    return floated_comment(emitter, comment);
}

fn floated_comment(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    if (emitter.raw[position] != .comment) return false;

    const token = emitter.tokens[position];
    const started = bound_at(emitter, token.offset) != null;
    return started and bound_at(emitter, token.end()) != null;
}

pub fn owed(emitter: *Emitter, position: u32) bool {
    assert(position <= emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    const broken = emitter.suffixes.broken orelse return false;
    if (broken.depth != emitter.depth) return false;
    if (position < broken.end) return false;

    const ridden = position < emitter.tokens.len and emitter.rider(position) != null;

    emitter.suffixes.broken = null;

    if (!ridden) emitter.suffixes.held = false;

    return true;
}

pub fn pending(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    if (!emitter.suffixes.held) return false;
    return !emitter.heads_line(comment);
}

pub fn push(emitter: *Emitter, comment: u32) error{Overflow}!void {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    const noted = Comment.at(emitter, comment);
    const source: Source = if (noted.pragma) .suffix_pragma else .suffix;

    return pushed(emitter, &noted, gap, source);
}

pub fn push_last(emitter: *Emitter, comment: u32) error{Overflow}!void {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);
    assert(emitter.suffixes.queued);

    const noted = Comment.at(emitter, comment);
    const source: Source = if (noted.pragma) .suffix_pragma else .suffix;

    emitter.suffixes.queued = false;

    return queued(emitter, &noted, gap, source);
}

pub fn push_line(emitter: *Emitter, comment: u32) error{Overflow}!void {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    const noted = Comment.at(emitter, comment);

    return pushed(emitter, &noted, "\n", .suffix_pragma);
}

pub fn reach(emitter: *const Emitter, comment: u32, own_line: bool, interrupted: u8) u32 {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);
    assert(interrupted <= priority_comprehension);

    if (own_line) return 0;
    if (interrupted == 0) return 0;
    if (emitter.heads_line(comment)) return 0;

    const next = emitter.part_after(comment) orelse return 0;
    if (concat.boundary_spacing(emitter, next) != .none) return 0;

    const levels = emitter.frame();
    var count: u32 = 0;

    while (count < levels.group_count) : (count += 1) {
        if (levels.levels[count] < interrupted) break;
    }

    assert(count <= levels.group_count);

    return count;
}

pub fn interrupts(emitter: *Emitter, comment: u32, own_line: bool) error{Overflow}!void {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    const hollowed = hollows(emitter, comment, own_line);
    const operator = emitter.part_before(comment);

    const strung = if (operator) |at|
        strings_before(emitter, .{ .noted = comment, .operator = at })
    else
        false;

    const lined = own_line or emitter.heads_line(comment);
    const alone = lined and !strung;
    const before = if (alone) emitter.interruption(comment) else 0;
    const ridden = onset.ridden(emitter, comment);
    const after = if (strung) strung_priority(emitter, operator.?) else ridden;
    const hanging = strung and !lined and operator_dangles(emitter, operator.?);
    const interrupted = if (hanging) priority_dot else @max(before, after);
    const riding = !strung and !hollowed;
    const kept = if (riding) reach(emitter, comment, own_line, interrupted) else 0;

    if (slice.closes(emitter, comment)) try emitter.document.push(.broken);

    try emitter.closes_deferred(hollowed, interrupted, kept);

    if (own_line) try emitter.separates(comment);
}

fn hollows(emitter: *const Emitter, position: u32, own_line: bool) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .comment);

    const inside = if (emitter.previous) |previous| is_open(previous) else false;
    if (inside) return true;
    if (slice.leads(emitter, position)) return true;
    if (own_line) return false;
    if (emitter.heads_line(position)) return false;

    const count: u32 = @intCast(emitter.tokens.len);
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = kind == .comment or is_layout(kind);
        if (skipped) continue;
        return is_close(kind) or interpolated.field_ends(emitter, scan);
    }

    return false;
}

fn strings_before(emitter: *const Emitter, options: struct { noted: u32, operator: u32 }) bool {
    assert(options.operator < options.noted);
    assert(emitter.raw[options.noted] == .comment);

    const head = concat.operator_head(emitter, options.operator) orelse {
        const kind = emitter.raw[options.operator];
        const ternary = kind == .else_keyword or kind == .if_keyword;
        const bare = ternary or kind_joined(kind);

        return !bare and emitter.concats_before(options.operator);
    };

    if (!emitter.concats_before(head)) return concat.leads_concat(emitter, .{
        .noted = options.noted,
        .operator = options.operator,
    });

    if (!emitter.heads_line(options.noted)) return true;
    if (concat.binds_chain(emitter, options.operator)) return true;

    return concat.leads_concat(emitter, .{ .noted = options.noted, .operator = options.operator });
}

fn strung_priority(emitter: *const Emitter, operator: u32) u8 {
    assert(operator < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (concat.operator_head(emitter, operator) == null) return 0;
    if (concat.boolean_operator(emitter.raw[operator])) return priority_logic;
    return priority_string;
}

pub fn passes(emitter: *const Emitter, range: Range, comment: u32) bool {
    assert(range.start <= comment);
    assert(comment < range.end);
    assert(emitter.raw[comment] == .comment);

    if (trailer(emitter, comment)) return true;
    if (!floated_comment(emitter, comment)) return false;
    return surfaced(emitter, range);
}

pub fn surfaced(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    return trailer_first(emitter, range) != null;
}

pub fn trailer_first(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.tokens.len);

    var depth: u32 = 0;

    for (range.start..range.end) |index| {
        const position: u32 = @intCast(index);
        const kind = emitter.raw[position];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        const top = depth == 0 and kind == .comment;
        if (!top) continue;
        if (trailer(emitter, position)) return position;
    }

    return null;
}

pub fn rides(emitter: *Emitter, comment: u32) error{Overflow}!void {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    const follows_held = emitter.suffixes.queued and emitter.previous != .colon;
    if (follows_held) return push(emitter, comment);

    try gapped(emitter, comment);

    return emitter.text(comment, false);
}

pub fn trailer(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    const operand = holder(emitter, comment) orelse return false;
    return !is_unary(emitter.raw[operand]);
}

fn binary_priority(emitter: *const Emitter, operator: u32) u8 {
    assert(operator < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const before = emitter.part_before(operator) orelse return 0;
    return kind_parted(emitter.raw[operator], emitter.raw[before]);
}

fn bounded(emitter: *const Emitter, run: Run) ?u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const latest = emitter.depth > 1;
    var bracket: ?u32 = null;
    var depth: u32 = 0;
    var scan = run.first;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];
        const level = depth == 0 and is_open(kind);

        const inner = if (level) emitter.next_token(.{
            .end = run.last + 1,
            .start = scan,
        }) else null;

        const hollow = if (inner) |at| is_close(emitter.raw[at]) else true;
        const taken = !hollow and (latest or bracket == null);

        if (taken) bracket = scan;
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (kind != .colon) continue;
        if (slice.colon(emitter, scan) != null) return bracket;
    }

    const after = power.significant_after(emitter, run.last) orelse return null;
    const kind = emitter.raw[after];

    if (kind == .colon) {
        if (slice.colon(emitter, after) == null) return null;
        return bracket;
    }

    const closed = kind == .bracket_close or kind == .comma;
    if (!closed) return null;
    if (!uppered(emitter, run.first)) return null;
    return bracket;
}

fn chained(emitter: *const Emitter, open_at: u32) ?u32 {
    assert(open_at < emitter.tokens.len);
    assert(is_open(emitter.raw[open_at]));

    var scan = open_at;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (kind == .comment) return scan;

        if (is_close(kind)) {
            scan = emitter.opened_at(scan) orelse return null;

            continue;
        }

        const dotted = kind == .dot or kind == .identifier or is_layout(kind);
        if (!dotted) return null;
    }

    return null;
}

fn dangled(emitter: *const Emitter, position: u32) ?Dangled {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    const kind = emitter.raw[position];
    const keyword = kind == .await_keyword or kind == .yield_keyword or kind == .from_keyword;
    if (!keyword) return null;

    const comment = emitter.next_token(.{ .end = count, .start = position }) orelse return null;
    if (emitter.raw[comment] != .comment) return null;

    if (kind == .from_keyword) {
        const prior = significant_before(emitter, position) orelse return null;
        if (emitter.raw[prior] != .yield_keyword) return null;
    }

    const next = power.significant_after(emitter, position) orelse return null;
    const delegated = kind == .yield_keyword and emitter.raw[next] == .from_keyword;
    const after = if (delegated) power.significant_after(emitter, next) else next;
    const operand = after orelse return null;
    const end = operand_end(emitter, kind, operand) orelse return null;
    if (!enclosed(emitter, .{ .close_at = end, .open_at = operand })) return null;

    assert(operand > comment);

    return .{ .delegate = if (delegated) next else null, .operand = operand };
}

fn dangles(emitter: *Emitter, position: u32, dangle: Dangled) error{Overflow}!void {
    assert(position < dangle.operand);
    assert(emitter.raw[dangle.operand] == .paren_open);

    const count: u32 = @intCast(emitter.tokens.len);
    const first = emitter.next_token(.{ .end = count, .start = position }) orelse unreachable;

    assert(emitter.raw[first] == .comment);

    if (dangle.delegate) |delegate| try emitter.texted(delegate, true);

    try gapped_with(emitter, .{ .literal = emitter.literals.spacer, .position = first });
    try emitter.texted(first, false);

    emitter.pending_break = true;

    var scan = first + 1;

    while (scan < dangle.operand) : (scan += 1) {
        if (emitter.raw[scan] != .comment) continue;

        try emitter.heading(scan, .comment, true);
        try emitter.comment(scan, true);
    }

    emitter.until = dangle.operand;
}

fn defers(emitter: *const Emitter, operator: u32) bool {
    assert(operator < emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    if (!emitter.suffixes.deferred) return false;
    if (emitter.depth != 1) return false;

    const open_at = significant_before(emitter, operator) orelse return false;
    return emitter.raw[open_at] == .paren_open;
}

fn enclosed(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at <= brackets.close_at);
    assert(brackets.close_at < emitter.tokens.len);

    if (emitter.raw[brackets.open_at] != .paren_open) return false;
    if (emitter.closed_at(brackets.open_at) != brackets.close_at) return false;

    const inner = power.significant_after(emitter, brackets.open_at) orelse return false;
    if (inner == brackets.close_at) return false;
    if (emitter.raw[inner] == .yield_keyword) return true;

    const priority = emitter.priority_between(.{ .end = brackets.close_at, .start = inner });
    if (priority == priority_comma) return false;
    return priority != priority_comprehension;
}

fn fielded(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.tokens.len);
    assert(emitter.raw[comment] == .comment);

    var depth: u32 = 0;
    var scan = comment;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (kind == .newline) return false;

        if (is_close(kind)) {
            depth += 1;

            continue;
        }

        if (!is_open(kind)) continue;

        if (depth > 0) {
            depth -= 1;

            continue;
        }

        if (kind != .brace_open) return false;
        if (scan == 0) return false;

        const prior = emitter.raw[scan - 1];
        const opened = prior == .f_string_start or prior == .f_string_middle;
        const field = opened or prior == .brace_close;
        if (!field) return false;
        return specified(emitter, scan);
    }

    return false;
}

fn fluent_after(emitter: *const Emitter, run: Run) bool {
    assert(run.first < run.last);
    assert(run.last < emitter.tokens.len);

    var depth: u32 = 0;
    var last = emitter.raw[run.first];
    var scan = run.first + 1;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;

        if (skipped) continue;

        const dotted = depth == 0 and kind == .dot and is_close(last) and last != .brace_close;

        if (dotted) {
            if (slice.fluent(emitter, scan)) return true;
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        last = kind;
    }

    return false;
}

fn gapped_with(emitter: *Emitter, target: Gap) error{Overflow}!void {
    assert(target.position < emitter.raw.len);
    assert(emitter.raw[target.position] == .comment);
    assert(target.literal == emitter.literals.gap or target.literal == emitter.literals.spacer);

    if (pending(emitter, target.position)) return;

    const literal_span = emitter.document.literal_span(target.literal);

    if (Comment.at(emitter, target.position).pragma) try emitter.document.push(.pragma);

    try emitter.document.push(.{ .text = .{ .source = .literal, .span = literal_span } });
}

fn holds(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    const kind = emitter.raw[position];
    if (!is_unary(kind)) return trails(emitter, position);

    if (significant_before(emitter, position)) |prior| {
        const before = emitter.raw[prior];

        if (ends_operand(before)) return null;

        if (kind == .not_keyword) {
            if (before == .is_keyword) return null;
        }
    }

    const comment = emitter.rider(position) orelse return null;
    const operand = emitter.next_token(.{ .end = count, .start = comment }) orelse return null;
    if (emitter.raw[operand] == .comment) return null;

    assert(operand > comment);

    return comment;
}

fn left_parenthesized(emitter: *const Emitter, close_at: u32, priority: u8) bool {
    assert(close_at < emitter.tokens.len);
    assert(priority > priority_dot);

    if (emitter.raw[close_at] != .paren_close) return false;

    const open_at = emitter.opened_at(close_at) orelse return false;
    if (!onset.parenthesized_expression(emitter, .{ .close_at = close_at, .open_at = open_at })) {
        return false;
    }

    const prior = emitter.part_before(open_at) orelse return true;
    const kind = emitter.raw[prior];
    if (ends_operand(kind)) return false;
    if (kind == .await_keyword) return false;

    const bound = binary_priority(emitter, prior);
    if (bound > priority) return true;
    if (bound == priority) return priority == priority_power;
    if (bound > 0) return false;

    const prefixed = is_unary(kind) and kind != .not_keyword;
    if (prefixed) return priority == priority_power;
    return true;
}

fn line_held(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var found: u32 = 0;
    var scan = position;

    while (scan < count) : (scan += 1) {
        if (emitter.raw[scan] == .newline) break;
        if (found == suffix_held_max) break;
        if (holds(emitter, scan) != null) found += 1;
    }

    scan = position;

    while (scan > 0) : (scan -= 1) {
        if (emitter.raw[scan - 1] == .newline) break;
        if (found == suffix_held_max) break;
        if (holds(emitter, scan - 1) != null) found += 1;
    }

    assert(found <= suffix_held_max);

    return found;
}

fn operand_end(emitter: *const Emitter, kind: Kind, operand: u32) ?u32 {
    assert(operand < emitter.tokens.len);
    assert(kind.is_token());

    if (kind == .await_keyword) return power.primary_end(emitter, operand);
    return yielded_end(emitter, operand);
}

fn parenthesized(emitter: *const Emitter, close_at: u32) bool {
    assert(close_at < emitter.tokens.len);
    assert(emitter.raw[close_at] == .paren_close);

    const open_at = emitter.opened_at(close_at) orelse return false;

    if (significant_before(emitter, open_at)) |prior| {
        if (ends_operand(emitter.raw[prior])) return false;
    }

    return enclosed(emitter, .{ .close_at = close_at, .open_at = open_at });
}

fn pushed(
    emitter: *Emitter,
    noted: *const Comment,
    lead: []const u8,
    source: Source,
) error{Overflow}!void {
    assert(lead.len > 0);
    assert(source == .suffix or source == .suffix_pragma);
    assert(noted.kept.len > 0);

    emitter.suffixes.held = true;

    return queued(emitter, noted, lead, source);
}

fn queued(
    emitter: *Emitter,
    noted: *const Comment,
    lead: []const u8,
    source: Source,
) error{Overflow}!void {
    assert(lead.len > 0);
    assert(noted.kept.len > 0);
    assert(source == .suffix or source == .suffix_pragma);

    const offset = emitter.arena.count();

    try emitter.arena.push(lead);

    if (noted.headed) try emitter.arena.push(comment_head);

    try emitter.arena.push(noted.kept);

    const span: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };

    try emitter.document.push(.{ .text = .{ .source = source, .span = span } });
}

pub fn significant_before(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (kind == .newline) return null;

        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (!skipped) return scan;
    }

    return null;
}

fn specified(emitter: *const Emitter, open_at: u32) bool {
    assert(open_at < emitter.tokens.len);
    assert(emitter.raw[open_at] == .brace_open);

    const close_at = emitter.closed_at(open_at) orelse return false;
    var depth: u32 = 0;

    for (open_at + 1..close_at) |index| {
        const kind = emitter.raw[index];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;

        const marked = kind == .colon or kind == .equal;
        if (marked) return true;
    }

    return false;
}

fn trailed(emitter: *Emitter, commented: Commented) error{Overflow}!void {
    assert(commented.target < commented.comment);
    assert(emitter.raw[commented.comment] == .comment);

    try push(emitter, commented.comment);

    if (emitter.depth == 0) return;

    const end = power.trailed_end(emitter, commented.target) orelse {
        return emitter.document.push(.broken);
    };

    assert(end > commented.comment);

    if (emitter.suffixes.broken) |earlier| {
        const nested = earlier.depth == emitter.depth and earlier.end < end;
        if (nested) return;
    }

    emitter.suffixes.broken = .{ .depth = emitter.depth, .end = end };
}

fn trails(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    const kind = emitter.raw[position];
    if (!ends_operand(kind)) return null;
    if (elided.class_rider(emitter, position)) |comment| return comment;

    const comment = emitter.rider(position) orelse return null;
    const opening = emitter.next_token(.{ .end = count, .start = comment }) orelse return null;
    if (std.mem.findScalar(Kind, emitter.raw[comment + 1 .. opening], .newline) != null) {
        return null;
    }

    const opener = emitter.raw[opening];
    const opened = opener == .dot or opener == .paren_open or opener == .bracket_open;
    if (!opened) return null;

    const accessed = opener == .dot and kind == .paren_close;

    if (accessed) {
        if (parenthesized(emitter, position)) return null;
    }

    if (lands(emitter, .{ .comment = comment, .target = position })) return null;
    if (concat.callee_lands(emitter, .{ .comment = comment, .position = position })) return null;

    assert(opening > comment);

    return comment;
}

fn unary_skipped(emitter: *const Emitter, run: Run) ?u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    var scan = run.first;

    for (run.first..run.last + 1) |_| {
        if (!is_unary(emitter.raw[scan])) return scan;

        scan = power.significant_after(emitter, scan) orelse return null;
        if (scan > run.last) return null;
    }

    return null;
}

fn unpacked(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    const kind = emitter.raw[position];
    const starred = kind == .star or kind == .star_star;
    if (!starred) return null;
    if (emitter.depth == 0) return null;

    const prior = emitter.raw[significant_before(emitter, position) orelse return null];
    const leading = is_open(prior) or prior == .comma or prior == .lambda_keyword;
    if (!leading) return null;

    var last = emitter.next_token(.{ .end = count, .start = position }) orelse return null;
    if (emitter.raw[last] != .comment) return null;

    for (0..count) |_| {
        const next = emitter.next_token(.{ .end = count, .start = last }) orelse return null;
        const operand = emitter.raw[next];
        if (operand == .comma) return null;
        if (is_close(operand)) return null;
        if (operand != .comment) break;

        last = next;
    }

    assert(last > position);

    return last;
}

fn uppered(emitter: *const Emitter, opening: u32) bool {
    assert(opening < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    var colons: u32 = 0;
    var depth: u32 = 0;
    var last: ?u32 = null;
    var scan = opening;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (kind == .newline) return false;

        if (is_close(kind)) {
            depth += 1;

            continue;
        }

        const ended = is_open(kind) or kind == .comma;
        const nested = depth > 0;

        if (is_open(kind)) depth -|= 1;
        if (nested) continue;
        if (ended) break;
        if (kind != .colon) continue;
        if (slice.lambda_colon(emitter, scan)) continue;

        colons += 1;
        last = scan;
    }

    const colon = last orelse return false;
    if (colons != 1) return false;
    return slice.colon(emitter, colon) != null;
}

fn yielded_end(emitter: *const Emitter, operand: u32) ?u32 {
    assert(operand < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var end = operand;
    var scan = operand;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .newline) return null;

        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (skipped) continue;

        if (is_close(kind)) {
            if (depth == 0) return end;

            depth -= 1;
        }

        if (is_open(kind)) depth += 1;

        end = scan;
    }

    return null;
}

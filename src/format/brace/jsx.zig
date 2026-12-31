const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const commenting = @import("comment.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const ignore = @import("ignore.zig");
const ir = @import("../ir.zig");
const join = @import("join.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const merge = @import("merge.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const splitting = @import("split.zig");
const tags = @import("tags.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;

const Gap = enum {
    blank,
    line,
    none,
    space,
    start,
};

pub const Held = union(enum) {
    expression,
    none,
    tag: bool,
    word: bool,

    pub fn eql(held: Held, other: Held) bool {
        if (std.meta.activeTag(held) != std.meta.activeTag(other)) return false;

        const equal = std.meta.eql(held, other);

        if (equal) assert(std.meta.activeTag(held) == std.meta.activeTag(other));
        if (std.meta.activeTag(held) != std.meta.activeTag(other)) assert(!equal);

        return equal;
    }
};

const Stage = enum {
    children,
    closing,
    opening,
};

const Worded = enum {
    none,
    space,
    word,
};

pub const Tag = struct {
    angles: u32,
    close: u32,
    commented: bool,
    elemental: bool,
    filled: bool,
    first: bool,
    gap: Gap,
    grouped: bool,
    held: Held,
    hole: u32,
    holed: bool,
    inside: bool,
    led: bool,
    level: u32,
    named: bool,
    open: u32,
    run_parted: bool,
    stage: Stage,
    tight: bool,
    wide: bool,
    written: u32,

    pub const empty: Tag = .{
        .angles = 0,
        .close = 0,
        .commented = false,
        .elemental = false,
        .filled = false,
        .first = true,
        .gap = .start,
        .grouped = false,
        .held = .none,
        .hole = 0,
        .holed = false,
        .inside = false,
        .led = false,
        .level = 0,
        .named = false,
        .open = 0,
        .run_parted = false,
        .stage = .opening,
        .tight = false,
        .wide = false,
        .written = 0,
    };
};

const branch_columns: u32 = 2;
const arrow_chain_max: u32 = 64;
const comment_scan_max: u32 = 64;
const chain_scan_max: u32 = 4096;
const chain_link_max: u32 = 32;
const binary_operator_max: u32 = 64;
const parens_owed: u32 = 1;
const parens_written: u32 = 2;
const jsx_end_scan_max: u32 = 4096;
const jsx_whitespace: [4]u8 = .{ ' ', '\n', '\t', '\r' };
const jsx_operand_prefixes: [6][]const u8 = .{ "await", "!", "~", "typeof", "void", "delete" };

const jsx_parenthesized_prefixes: [9][]const u8 = .{
    "await", "...", "!", "~", "typeof", "void", "delete", "new", "extends",
};

const jsx_returned_words: [3][]const u8 = .{ "return", "throw", "default" };

const jsx_parenthesized_suffixes: [7][]const u8 = .{
    "as", "satisfies", ".", "?.", "[", "!", "(",
};
const jsx_enclosed_suffixes: [5][]const u8 = .{ ".", "?.", "[", "!", "(" };
const jsx_cast_words: [2][]const u8 = .{ "as", "satisfies" };

const jsx_unary_words: [11][]const u8 = .{
    "!", "+", "-", "await", "class", "delete", "new", "typeof", "void", "yield", "~",
};

pub fn jsxing(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.roles.len <= std.math.maxInt(u32));

    if (position >= emitter.roles.len) return false;
    return emitter.roles[position] & brace.jsx_roles != 0;
}

pub fn inside(emitter: *const Emitter) bool {
    assert(emitter.jsxed <= core.jsx_depth_max);
    assert(emitter.count == emitter.tokens.len);

    return emitter.jsxed > 0;
}

fn jsx_coded(emitter: *const Emitter) bool {
    assert(emitter.jsxed <= core.jsx_depth_max);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.jsxed == 0) return false;
    if (emitter.depth == 0) return false;

    const frame = emitter.nest[emitter.depth - 1];
    const tag = emitter.jsx[emitter.jsxed - 1];
    if (frame.open <= tag.open) return false;
    return !emit.roled(emitter, frame.open, brace.role_jsx_hole);
}

fn comment_beside(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (comment_lined(emitter, position)) return true;

    const previous = emitter.previous orelse return false;
    return comment_lined(emitter, previous);
}

fn comment_lined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (token.kind != .comment) return false;
    return std.mem.startsWith(u8, token.text(emitter.source), "//");
}

pub fn outer(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!inside(emitter)) return true;
    if (!emit.roled(emitter, position, brace.role_jsx)) return false;
    return !emit.roled(emitter, position, brace.role_jsx_child);
}

pub fn hole_line(emitter: *const Emitter) u32 {
    assert(emitter.line_first <= emitter.count);
    assert(emitter.jsxed <= core.jsx_depth_max);

    if (emitter.jsxed == 0) return emitter.line_first;

    const hole = jsx_frame(emitter).hole;
    if (hole <= emitter.line_first) return emitter.line_first;

    assert(hole < emitter.count);

    const equals = emit.back_of(emitter, hole) orelse return hole;
    if (!walk.eql(emitter.tokens[equals].text(emitter.source), "=")) return hole;
    return emit.back_of(emitter, equals) orelse hole;
}

pub fn holed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return emit.roled(emitter, position, brace.role_jsx_hole);
}

pub fn wrapped(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);

    if (!emit.roled(emitter, position, brace.role_jsx_wrap)) return null;

    const close = span.jsx_body(emitter, position) orelse return null;

    assert(close >= position);

    return .{ comments_held(emitter, close), .tagged };
}

fn comments_parted(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var prior = extent.head;

    while (prior < extent.stop) {
        const position = emit.ahead_of(emitter, prior) orelse return false;
        const text = emitter.tokens[position].text(emitter.source);
        if (std.mem.startsWith(u8, text, "//")) return true;
        if (body.parts_at(emitter, .{ .position = position, .previous = prior })) return true;

        prior = position;
    }

    return false;
}

fn comments_closed(emitter: *Emitter, close: u32) error{Overflow}!void {
    assert(close < emitter.count);
    assert(emitter.previous == close);

    const stop = comments_held(emitter, close);
    var prior = close;

    while (prior < stop) {
        const position = emit.ahead_of(emitter, prior) orelse break;
        const step: core.Step = .{ .position = position, .previous = prior };
        const edge: ir.Element = if (body.parts_at(emitter, step)) .hard_line else .space;

        try emitter.document.push(edge);
        try emit.push_verbatim(emitter, position, emit.written(emitter, position));

        prior = position;
    }

    if (stop > close) {
        emitter.resume_at = stop + 1;
    } else if (emitter.jsxed == 0) {
        try emit.comments_comma(emitter, close);
    } else {}
}

pub fn comments_trailed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const next = emit.ahead_of(emitter, close) orelse return false;
    return comment_held(emitter, next);
}

pub fn comment_held(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[position].kind != .comment) return false;
    return emit.mark_of(emitter, position) & brace.mark_expanded != 0;
}

fn comments_code(emitter: *const Emitter, last: u32) u32 {
    assert(last < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var stop = last;

    for (0..last) |_| {
        if (!comment_held(emitter, stop)) break;

        stop = emit.back_of(emitter, stop) orelse break;
    }

    assert(stop <= last);

    return stop;
}

fn comments_held(emitter: *const Emitter, close: u32) u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var held = close;

    for (0..comment_scan_max) |_| {
        const next = emit.ahead_of(emitter, held) orelse return held;
        if (!comment_held(emitter, next)) return held;

        held = next;
    }

    return held;
}

pub fn opening(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (jsx_comment_led(emitter, position)) |led| {
        const first, const head = led;

        if (head == position) {
            if (first < position) return;
        }
    }

    try jsx_wrap_opens(emitter, position);
}

pub fn split(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (jsx_comment_led(emitter, step.position) != null) return false;
    if (jsx_hole_edged(emitter, step)) return false;

    const walked = inside(emitter) and
        !jsx_coded(emitter) and
        !comment_beside(emitter, step.position);

    if (!walked) {
        if (jsx_sequenced(emitter, step)) return true;
    }

    if (walked) return jsx_hole_parted(emitter, step);

    if (jsxing(emitter, step.position)) {
        if (jsx_comment_ends(emitter, step.previous)) return true;
        if (jsx_stated(emitter, step.previous)) return null;
        if (jsx_comment_suffixed(emitter, step)) return null;
        return false;
    }

    const text = emitter.tokens[step.position].text(emitter.source);

    const linked = walk.eql(text, "?") or walk.eql(text, ":") or
        word_listed(&jsx_parenthesized_suffixes, text) or
        jsx_grouped_end(emitter, step.position);

    if (!linked) return null;
    if (!jsxing(emitter, step.previous)) return null;
    return false;
}

fn jsx_grouped_end(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[position].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(position) orelse return false;
    if (list.calling(emitter, open)) return false;
    return !splitting.headed(emitter, open);
}

fn jsx_sequenced(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.tokens[step.previous].is_punctuation(.comma)) return false;
    if (wrapped(emitter, step.position) == null) return false;
    return bind.sequence_broken(emitter, .{ .position = step.position, .prior = step.previous });
}

fn jsx_hole_edged(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.jsxed == 0) return false;
    if (!jsx_frame(emitter).holed) return false;

    if (holed(emitter, step.previous)) {
        if (walk.eql(emitter.tokens[step.previous].text(emitter.source), "{")) return true;
    }

    if (!holed(emitter, step.position)) return false;
    return walk.eql(emitter.tokens[step.position].text(emitter.source), "}");
}

fn jsx_hole_parted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.jsxed == 0) return false;
    if (!jsx_frame(emitter).holed) return false;
    if (emitter.tokens[step.previous].kind != .comment) return false;
    return body.parts_at(emitter, step);
}

fn jsx_comment_ends(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.jsxed <= core.jsx_depth_max);

    if (!comment_lined(emitter, previous)) return false;
    if (emitter.jsxed == 0) return false;

    const frame = jsx_frame(emitter);
    if (frame.stage == .closing) return false;
    return frame.stage != .opening or !frame.commented;
}

fn jsx_stated(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.jsxed <= core.jsx_depth_max);

    if (inside(emitter)) return false;

    var code = previous;

    if (emitter.tokens[previous].kind == .comment) {
        code = jsx_coded_back(emitter, previous) orelse return true;
    }

    const before = emitter.tokens[code];
    if (before.kind == .block_end) return true;
    if (before.kind == .block_start) return true;
    return before.is_punctuation(.semicolon);
}

fn jsx_wrap_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const held_wrap = wrapped(emitter, position) orelse return;
    const tail, const wrap = held_wrap;
    const close = span.jsx_body(emitter, position) orelse tail;
    const hugged = jsx_hugged(emitter, tail) or jsx_chain_hugged(emitter, position);

    if (hugged) {
        if (!jsx_expands_invoked(emitter)) try emitter.document.push(.hugs);
    }

    if (emitter.wraps_owed == core.wrap_depth_max) return;

    const held = jsx_wrap_opens_held(emitter, position, wrap);
    const parenthesized =
        jsx_wrap_opens_parenthesized(held, emitter, .{ .close = close, .position = position });
    const floor: u32 = if (parenthesized) parens_owed else 0;

    core.wrap_slot_reset(emitter, emitter.wraps_owed);

    emitter.wrapped[emitter.wraps_owed] = .{
        .close = if (parenthesized) jsx_wrap_tail(emitter, close) else tail,
        .wrap = held,
        .depth = emitter.depth,
        .floor = floor,
        .start = position,
    };

    emitter.wraps_owed += 1;

    if (parenthesized) {
        try emitter.document.push(.group_open);

        return;
    }

    if (held == .tagging) {
        try emitter.document.push(.group_open);
        try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.spacing } });
        try emitter.document.push(.indent);
        try emitter.document.push(.hard_line);

        return;
    }

    const headed = if (emitter.previous) |previous|
        emitter.tokens[previous].is_punctuation(.paren_open)
    else
        false;

    const tight = emitter.line_start or headed;
    const spacing = if (tight) emitter.opening else emitter.spacing;
    const lines = jsx_comment_trails(emitter, position) or
        comments_parted(emitter, .{ .head = close, .stop = tail });

    if (held != .linked) try emitter.document.push(.group_open);

    try emitter.document.push(.{ .if_broken = spacing });
    try line.opens_broken(emitter);
    try emitter.document.push(if (lines) .hard_line else .soft_line);
}

fn jsx_comment_trails(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, position) orelse return false;
    const token = emitter.tokens[held];
    if (token.kind != .comment) return false;
    if (!std.mem.startsWith(u8, token.text(emitter.source), "//")) return false;

    const code = join.coded_before(emitter, held) orelse return false;
    return !emitter.tokens[code].is_punctuation(.assign);
}

fn jsx_wrap_opens_held(emitter: *const Emitter, position: u32, wrap: core.Wrap) core.Wrap {
    assert(position < emitter.count);
    assert(wrap == .tagged);

    if (jsx_expands(emitter)) return .tagging;
    if (jsx_chain_linked(emitter, position) != null) return .linked;
    return wrap;
}

fn jsx_wrap_opens_parenthesized(
    held: core.Wrap,
    emitter: *const Emitter,
    cursor: core.Cursor,
) bool {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    if (held != .tagged) return false;
    return jsx_parenthesized(emitter, cursor);
}

fn jsx_wrap_tail(emitter: *const Emitter, close: u32) u32 {
    assert(close < emitter.count);
    assert(emitter.tokens[close].kind != .comment);

    const next = jsx_coded_after(emitter, close) orelse return close;
    const last = emit.back_of(emitter, next) orelse return close;

    assert(last >= close);

    return if (jsx_parenthesized_suffixed(emitter, close)) last else close;
}

pub fn parens_opening(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return;

    const top = emitter.wraps_owed - 1;
    const owed = emitter.wrapped[top];
    if (owed.wrap != .tagged) return;
    if (owed.floor != parens_owed) return;
    if (owed.start != position) return;

    emitter.wrapped[top].floor = parens_written;

    try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.opening } });
    try line.opens_broken(emitter);
    try emitter.document.push(.soft_line);
}

fn jsx_chain_linked(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return null;

    const owed = emitter.wrapped[emitter.wraps_owed - 1];
    if (owed.wrap != .chained) return null;

    const before = join.coded_before(emitter, position) orelse return null;

    const colon, const end = jsx_chain_linked_end(
        emitter,
        .{ .before = before, .close = owed.close, .head = owed.floor },
    ) orelse return null;

    if (jsx_chain_linked_sole(emitter, .{ .end = end, .position = position })) return null;
    if (before != colon) return end;
    if (jsx_chain_nested(emitter, .{ .close = end, .colon = colon }) != null) return null;
    return end;
}

fn jsx_chain_linked_end(
    emitter: *const Emitter,
    bounds: struct { before: u32, close: u32, head: u32 },
) ?struct { u32, u32 } {
    assert(bounds.before < emitter.count);
    assert(bounds.close < emitter.count);
    assert(bounds.head < emitter.count);

    var question = bounds.head;
    var colon = tern.ternary_branch(emitter, question) orelse return null;

    for (0..chain_link_max) |_| {
        if (bounds.before == question) break;
        if (bounds.before == colon) break;
        if (bounds.before < colon) break;

        question = jsx_chain_nested(emitter, .{ .close = bounds.close, .colon = colon }) orelse
            return null;
        colon = tern.ternary_branch(emitter, question) orelse return null;
    }

    if (bounds.before == question) {
        const end = emit.back_of(emitter, colon) orelse return null;

        assert(end < colon);

        return .{ colon, end };
    }

    if (bounds.before == colon) return .{ colon, bounds.close };
    return null;
}

fn jsx_chain_linked_sole(emitter: *const Emitter, bounds: struct { end: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.end < emitter.count);

    if (bounds.position != bounds.end) return false;

    const text = emitter.tokens[bounds.position].text(emitter.source);
    return walk.eql(text, "null") or walk.eql(text, "undefined");
}

pub fn chain_aligns(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return;

    if (emitter.jsx_aligned == position) {
        emitter.jsx_aligned = std.math.maxInt(u32);

        try emitter.document.push(.dealign);

        return;
    }

    if (!walk.eql(emitter.tokens[position].text(emitter.source), ":")) return;

    const chain = jsx_chain_wrap(emitter, position) orelse return;

    try chain_aligns_linked(
        emitter,
        .{ .close = chain.close, .position = position, .question = chain.floor },
    );
}

fn chain_aligns_linked(
    emitter: *Emitter,
    bounds: struct { close: u32, position: u32, question: u32 },
) error{Overflow}!void {
    assert(bounds.position < emitter.count);
    assert(bounds.close < emitter.count);
    assert(bounds.question < emitter.count);

    var colon: ?u32 = tern.ternary_branch(emitter, bounds.question);

    for (0..chain_link_max) |_| {
        const held = colon orelse return;
        if (held > bounds.position) return;

        const nested = jsx_chain_nested(emitter, .{ .close = bounds.close, .colon = held }) orelse
            return;

        if (held == bounds.position) {
            emitter.jsx_aligned = nested;

            try emitter.document.push(.@"align");

            return;
        }

        colon = tern.ternary_branch(emitter, nested);
    }
}

fn jsx_chain_alternate(
    emitter: *const Emitter,
    bounds: struct { close: u32, head: u32, question: u32 },
) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.close < emitter.count);

    var colon: ?u32 = tern.ternary_branch(emitter, bounds.head);

    for (0..chain_link_max) |_| {
        const held = colon orelse return false;
        const nested = jsx_chain_nested(emitter, .{ .close = bounds.close, .colon = held }) orelse
            return false;
        if (nested == bounds.question) return true;

        colon = tern.ternary_branch(emitter, nested);
    }

    return false;
}

fn jsx_chain_nested(emitter: *const Emitter, bounds: struct { close: u32, colon: u32 }) ?u32 {
    assert(bounds.colon < bounds.close);
    assert(bounds.close < emitter.count);

    var scan = jsx_chain_nested_head(
        emitter,
        .{ .close = bounds.close, .colon = bounds.colon },
    ) orelse return null;

    while (scan <= bounds.close) {
        assert(scan < emitter.count);

        const token = emitter.tokens[scan];
        const questioned = walk.eql(token.text(emitter.source), "?") and
            !tern.optional(emitter, scan);

        if (questioned) return scan;
        if (jsx_chain_nested_ends(emitter, scan)) return null;

        const end = span.jsx_body(emitter, scan) orelse
            emitter.brackets.close_of(scan) orelse scan;

        assert(end >= scan);

        scan = end + 1;
    }

    return null;
}

fn jsx_chain_nested_head(
    emitter: *const Emitter,
    bounds: struct { close: u32, colon: u32 },
) ?u32 {
    assert(bounds.colon < bounds.close);
    assert(bounds.close < emitter.count);

    const head = jsx_coded_after(emitter, bounds.colon) orelse return null;
    if (!emitter.tokens[head].is_punctuation(.paren_open)) return head;

    const shut = emitter.brackets.close_of(head) orelse return head;

    if (jsx_coded_after(emitter, shut)) |after| {
        if (after <= bounds.close) return head;
    }

    return jsx_coded_after(emitter, head);
}

fn jsx_chain_nested_ends(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    if (walk.is_close(token.kind)) return true;
    if (token.kind == .block_end) return true;
    if (token.is_punctuation(.semicolon)) return true;
    if (walk.eql(token.text(emitter.source), ":")) return true;
    return tern.ternary_loose(emitter, scan);
}

fn jsx_chain_wrap(emitter: *const Emitter, position: u32) ?core.Wrapped {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    var index = emitter.wraps_owed;

    while (index > 0) {
        index -= 1;

        const held = emitter.wrapped[index];
        if (held.wrap != .chained) continue;
        if (position <= held.close) return held;
    }

    return null;
}

pub fn chain_owned(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const chain = jsx_chain_wrap(emitter, step.position) orelse return false;
    var question: ?u32 = chain.floor;

    for (0..chain_link_max) |_| {
        const held = question orelse return false;
        if (step.position == held) return true;
        if (step.previous == held) return true;

        const colon = tern.ternary_branch(emitter, held) orelse return false;
        if (step.position == colon) return true;
        if (step.previous == colon) return true;
        if (colon >= chain.close) return false;

        question = jsx_chain_nested(emitter, .{ .close = chain.close, .colon = colon });
    }

    return false;
}

pub fn chain_links(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emit.roled(emitter, position, brace.role_jsx)) return;
    if (emitter.wraps_owed == core.wrap_depth_max) return;

    var head = position;

    if (jsx_comment_led(emitter, position)) |led| {
        const lead, const comment_head = led;
        if (lead != position) return;

        head = comment_head;
    }

    if (emit.roled(emitter, head, brace.role_jsx)) return;

    const end = jsx_chain_linked(emitter, head) orelse return;

    core.wrap_slot_reset(emitter, emitter.wraps_owed);

    emitter.wrapped[emitter.wraps_owed] = .{
        .close = end,
        .wrap = .linked,
        .depth = emitter.depth,
        .floor = 0,
        .start = position,
    };

    emitter.wraps_owed += 1;

    try emitter.document.push(.{ .if_broken = emitter.opening });
    try line.opens_broken(emitter);
    try emitter.document.push(.soft_line);
}

fn jsx_expands(emitter: *const Emitter) bool {
    assert(emitter.jsxed <= core.jsx_depth_max);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (emitter.jsxed == 0) return false;
    if (!arrowed_previous(emitter)) return false;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;

    const hole = jsx_frame(emitter).hole;
    if (!emit.roled(emitter, hole, brace.role_jsx_child)) return false;

    const head = jsx_coded_after(emitter, hole) orelse return false;

    const called = if (head == frame.open)
        jsx_invoked(emitter, frame.close) orelse return false
    else
        frame.close;

    return jsx_called(emitter, .{ .close = called, .head = head });
}

fn jsx_expands_invoked(emitter: *const Emitter) bool {
    assert(emitter.jsxed <= core.jsx_depth_max);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!jsx_expands(emitter)) return false;

    const head = jsx_coded_after(emitter, jsx_frame(emitter).hole) orelse return false;
    return head == line.frame(emitter).open;
}

fn jsx_invoked(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = jsx_coded_after(emitter, close) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;
    return emitter.brackets.close_of(open);
}

fn arrowed_previous(emitter: *const Emitter) bool {
    assert(emitter.count == emitter.tokens.len);

    const previous = emitter.previous orelse return false;

    assert(previous < emitter.count);

    return walk.eql(emitter.tokens[previous].text(emitter.source), "=>");
}

fn jsx_called(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) bool {
    assert(bounds.head < bounds.close);
    assert(bounds.close < emitter.count);

    const after = jsx_coded_after(emitter, bounds.close) orelse return false;
    if (emitter.tokens[after].kind != .block_end) return false;
    if (link.chain_prefixed(emitter, bounds.head)) return false;

    const text = emitter.tokens[bounds.head].text(emitter.source);
    if (walk.eql(text, "...")) return false;
    if (walk.eql(text, "new")) return false;
    return link.chain_stop(emitter, bounds.head) == bounds.close;
}

fn jsx_hugged(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const enclosing = line.frame(emitter);
    if (!enclosing.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (!arrowed_previous(emitter)) return false;
    return own.ending(emitter, .{ .close = enclosing.close, .position = close });
}

pub fn run_wrap(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);

    if (emitter.jsxed == 0) return null;
    if (!emitter.policy.binary_lines) return null;

    const open = jsx_hole_before(emitter, position) orelse return null;
    const valued = !emit.roled(emitter, open, brace.role_jsx_child);

    if (valued) {
        if (!run_wrap_valued(emitter, open)) return null;
    }

    const close = join.closing_of(emitter, open) orelse return null;

    assert(close > open);

    const stop = run_wrap_stop(emitter, .{ .close = close, .position = position }) orelse
        return null;

    if (call.ternary_bodied(emitter, .{ .from = position, .to = close })) {
        return run_wrap_paired(emitter, .{ .close = close, .position = position });
    }

    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const count = span.operand_ranked(emitter, .{ .head = position, .stop = stop }, &ranks) orelse
        return null;

    if (count == 1) {
        const operator, _ = ranks[0];
        if (jsx_run_tail(emitter, .{ .operator = operator, .stop = stop })) return null;
    }

    if (valued) return .{ stop, .paired };
    return .{ stop, .argued };
}

fn jsx_hole_before(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const held = emit.back_of(emitter, position) orelse return null;

    assert(held < position);

    if (!emit.roled(emitter, held, brace.role_jsx_hole)) return null;
    if (!walk.eql(emitter.tokens[held].text(emitter.source), "{")) return null;
    return held;
}

fn run_wrap_valued(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const held = emit.back_of(emitter, open) orelse return false;

    assert(held < open);

    return walk.eql(emitter.tokens[held].text(emitter.source), "=");
}

fn run_wrap_stop(emitter: *const Emitter, cursor: core.Cursor) ?u32 {
    assert(cursor.close < emitter.count);
    assert(cursor.position < emitter.count);

    const stop = emit.word_before(emitter, cursor.close) orelse return null;
    if (stop <= cursor.position) return null;
    return stop;
}

fn run_wrap_paired(emitter: *const Emitter, cursor: core.Cursor) ?struct { u32, core.Wrap } {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    const question = jsx_question(
        emitter,
        .{ .close = cursor.close, .from = cursor.position },
    ) orelse return null;
    const test_position = run_wrap_stop(
        emitter,
        .{ .close = question, .position = cursor.position },
    ) orelse return null;
    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    if (span.operand_ranked(
        emitter,
        .{ .head = cursor.position, .stop = test_position },
        &ranks,
    ) == null) return null;
    return .{ test_position, .paired };
}

fn jsx_question(emitter: *const Emitter, bounds: struct { close: u32, from: u32 }) ?u32 {
    assert(bounds.from <= bounds.close);
    assert(bounds.close < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan < bounds.close) {
        assert(scan < emitter.count);

        if (tmpl.template_body(emitter, scan) orelse span.jsx_body(emitter, scan)) |end| {
            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or token.kind == .block_start;
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (jsx_question_marked(emitter, scan)) return scan;
        } else {}

        scan += 1;
    }

    return null;
}

fn jsx_question_marked(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[scan].text(emitter.source);
    if (!walk.eql(text, "?")) return false;
    return !tern.optional(emitter, scan);
}

fn jsx_run_tail(emitter: *const Emitter, bounds: struct { operator: u32, stop: u32 }) bool {
    assert(bounds.operator < emitter.count);
    assert(bounds.stop < emitter.count);

    var head = emit.ahead_of(emitter, bounds.operator) orelse return false;
    const parenthesized = emitter.tokens[head].is_punctuation(.paren_open);

    if (parenthesized) {
        if (join.closing_of(emitter, head)) |held| {
            if (held == bounds.stop) head = emit.ahead_of(emitter, head) orelse return false;
        }
    }

    if (!emit.roled(emitter, head, brace.role_jsx)) return false;
    if (!walk.eql(emitter.tokens[head].text(emitter.source), "<")) return false;

    const end = span.jsx_body(emitter, head) orelse return false;
    if (end == bounds.stop) return true;

    const held = comments_held(emitter, end);
    if (held == bounds.stop) return true;

    const after = emit.ahead_of(emitter, held) orelse return false;

    assert(after > end);

    return after == bounds.stop;
}

fn jsx_chain_hugged(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const argued = jsx_chain_hugged_argued(emitter) orelse return false;
    const operator = emit.back_of(emitter, position) orelse return false;

    assert(operator < position);

    if (operator <= argued.start) return false;
    return jsx_run_tail(emitter, .{ .operator = operator, .stop = argued.close });
}

fn jsx_chain_hugged_argued(emitter: *const Emitter) ?core.Wrapped {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(emitter.count == emitter.tokens.len);

    var index = emitter.wraps_owed;

    while (index > 0) {
        index -= 1;

        const held = emitter.wrapped[index];
        if (held.wrap == .argued) return held;
    }

    return null;
}

fn jsx_chain_held(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);

    if (emitter.jsxed == 0) return null;
    if (!link.chain_linked(emitter, position)) return null;
    if (jsx_coded(emitter)) return null;

    const hole = jsx_frame(emitter).hole;
    if (!emit.roled(emitter, hole, brace.role_jsx_hole)) return null;

    const head = link.chain_start(emitter, position) orelse return null;
    const stop = link.chain_stop(emitter, head) orelse return null;
    if (head <= hole) return null;
    if (link.chain_commented(emitter, .{ .head = head, .stop = stop })) return null;
    return .{ head, stop };
}

pub fn chain_split(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!link.chain_linked(emitter, position)) return false;
    return jsx_chain_held(emitter, position) == null;
}

pub fn chain_dots(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!emitter.policy.chain_groups) return;

    const held = jsx_chain_held(emitter, position) orelse return;
    const head, const stop = held;
    const summary = link.chain_groups(emitter, .{ .head = head, .stop = stop }, .{
        .target = position,
    });
    const merges = merge.chain_merges(
        emitter,
        .{ .groups = summary.count, .head = head },
        summary.first,
    );
    const cutoff: u32 = if (merges) 3 else 2;
    const from: u32 = if (merges) 1 else 0;

    if (summary.count < cutoff) return;
    if (span.chain_calls(emitter, .{ .head = head, .stop = stop }) < 2) return;

    const rank = summary.target_rank orelse return;
    if (rank < from) return;

    const at = rank - from;
    const chain_expanded = span.chain_expanded(emitter, position) or
        chain_dots_headed(emitter, .{ .head = head, .stop = stop });
    const line_element: ir.Element = if (chain_expanded) .hard_line else .soft_line;

    if (at > 0) {
        const first = if (merges) summary.second else summary.first;
        if (!chain_dots_grouped(emitter, first)) return;

        try emitter.document.push(line_element);

        return;
    }

    if (emitter.wraps_owed == core.wrap_depth_max) return;

    const hugs = !chain_expanded and chain_dots_hugs(emitter, .{ .head = head, .stop = stop });
    if (hugs) return;

    core.wrap_slot_reset(emitter, emitter.wraps_owed);

    emitter.wrapped[emitter.wraps_owed] = .{
        .close = stop,
        .wrap = .membered,
        .depth = emitter.depth,
        .floor = 0,
        .start = position,
    };

    emitter.wraps_indent[emitter.wraps_owed] = emitter.indent;
    emitter.wraps_owed += 1;

    try emitter.document.push(.group_open);
    try line.opens_broken(emitter);
    try emitter.document.push(line_element);
}

fn chain_dots_headed(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < extent.stop);
    assert(extent.stop < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[extent.head].is_punctuation(.bracket_open)) return false;

    const close = emitter.brackets.close_of(extent.head) orelse return false;
    if (close >= extent.stop) return false;
    return chain_dots_reach(emitter, .{ .head = extent.head, .stop = close }) >
        emitter.options.line_width;
}

fn chain_dots_hugs(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < extent.stop);
    assert(extent.stop < emitter.count);

    if (call.chain_functioned_last(emitter, extent) != null) return false;

    const headline = chain_dots_headline(emitter, extent) orelse return false;

    const elemental = link.arrow_elemental(
        emitter,
        .{ .arrow = headline, .end = extent.stop },
    );

    const reach = chain_dots_reach(emitter, .{ .head = extent.head, .stop = headline });
    return reach + 2 * @as(u32, @intFromBool(elemental)) <= emitter.options.line_width;
}

fn chain_dots_reach(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const hugged = span.spread_held(emitter);
    const level = (emitter.document.indent_depth + emitter.broken) -| hugged;
    const sole = emit.back_of(emitter, extent.head) == jsx_frame(emitter).hole;
    const seated = sole and !jsx_frame(emitter).holed;
    const from = if (seated) jsx_frame(emitter).hole else extent.head;

    const aligned = if (sole)
        @as(u32, @intFromBool(seated)) * chain_dots_named(emitter)
    else
        chain_dots_aligned(emitter, extent.head);

    const width = span.printed_columns(emitter, .{ .from = from, .to = extent.stop }) +
        span.chain_widened(emitter, .{ .head = extent.head, .stop = extent.stop }) + aligned;

    assert(width > 0);

    return level * emitter.options.indent_width + width;
}

fn chain_dots_named(emitter: *const Emitter) u32 {
    assert(emitter.jsxed > 0);
    assert(emitter.count == emitter.tokens.len);

    const hole = jsx_frame(emitter).hole;
    const name = hole_line(emitter);
    if (name >= hole) return 0;

    assert(emitter.tokens[name].length < std.math.maxInt(u32));

    return emitter.tokens[name].length + 1;
}

fn chain_dots_aligned(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, head) orelse return 0;
    const text = emitter.tokens[before].text(emitter.source);
    if (walk.eql(text, "?")) return branch_columns;
    if (walk.eql(text, ":")) return branch_columns;
    return 0;
}

fn chain_dots_headline(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head < extent.stop);
    assert(extent.stop < emitter.count);

    const headline = link.chain_headline(emitter, .{ .end = extent.stop, .head = extent.head });
    if (headline < extent.stop) return headline;

    const open = emitter.brackets.open_of(extent.stop) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const first = emit.ahead_of(emitter, open) orelse return null;
    if (first >= extent.stop) return null;

    const lambda = call.functioned(emitter, .{ .from = first, .to = extent.stop });
    const hardened = call.chain_hardened(emitter, .{ .from = first, .to = extent.stop });

    if (!lambda) {
        if (hardened) return open;
        return null;
    }

    const arrow = chain_dots_arrow(emitter, .{ .from = first, .to = extent.stop }) orelse
        return null;
    if (hardened) return arrow;

    const start = emit.ahead_of(emitter, arrow) orelse return null;
    const element = operand_head(emitter, start);
    const hole = jsx_frame(emitter).hole;
    const sole = emit.back_of(emitter, extent.head) == hole and
        emitter.brackets.close_of(hole) == emit.ahead_of(emitter, extent.stop);
    const child = sole and emit.roled(emitter, hole, brace.role_jsx_child);
    const expands = child and emit.roled(emitter, element, brace.role_jsx);
    if (expands) return arrow;
    return null;
}

fn chain_dots_arrow(emitter: *const Emitter, bounds: core.Bounds) ?u32 {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        const token = emitter.tokens[scan];
        if (walk.eql(token.text(emitter.source), "=>")) return scan;
        if (!walk.is_open(token.kind)) continue;

        scan = join.closing_of(emitter, scan) orelse return null;
    }

    return null;
}

fn chain_dots_grouped(emitter: *const Emitter, first: u32) bool {
    assert(first < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    var index: u32 = 0;

    while (index < emitter.wraps_owed) {
        const held = emitter.wrapped[index];

        index += 1;

        if (held.wrap != .membered) continue;
        if (held.start == first) return true;
    }

    return false;
}

fn jsx_coded_after(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const held = emit.code_ahead_within(
        emitter,
        .{ .position = position, .steps_max = comment_scan_max },
    ) orelse return null;

    assert(held > position);
    assert(emitter.tokens[held].kind != .comment);

    return held;
}

fn jsx_comment_led(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);

    const head = jsx_comment_head(emitter, position) orelse return null;
    var lead = emit.back_of(emitter, head) orelse return null;

    for (0..comment_scan_max) |_| {
        const before = emit.back_of(emitter, lead) orelse return null;

        assert(before < lead);

        if (emitter.tokens[before].kind != .comment) break;

        lead = before;
    }

    const code = emit.back_of(emitter, lead) orelse return null;

    assert(code < lead);

    const comment = emitter.tokens[lead];
    const code_end = emitter.tokens[code].end();
    const branched = jsx_comment_branched(emitter, code);
    const spaced = code_end <= comment.offset;
    const lined = std.mem.startsWith(u8, comment.text(emitter.source), "//");
    const joined = spaced and
        jsx_comment_joined(emitter, .{ .code_end = code_end, .offset = comment.offset });
    const trailing = !branched and joined and lined;

    if (comment.kind != .comment) return null;
    if (trailing) return null;
    if (jsx_comment_enclosed(emitter, head)) return null;
    if (position < lead) return null;
    if (!jsx_comment_wrapped(emitter, head)) return null;

    assert(lead < head);

    return .{ lead, head };
}

fn jsx_comment_suffixed(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.tokens[step.position].kind == .comment) return false;
    if (emitter.tokens[step.previous].kind != .comment) return false;

    const before = emit.back_of(emitter, step.previous) orelse return false;
    const standing = body.parts_at(emitter, .{ .position = step.previous, .previous = before });

    return standing and jsx_comment_enclosed(emitter, step.position);
}

fn jsx_comment_enclosed(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.tokens[head].kind != .comment);

    const close = span.jsx_body(emitter, head) orelse return false;
    const cursor: core.Cursor = .{ .close = close, .position = head };

    if (jsx_constructed(emitter, cursor)) return false;
    if (jsx_parenthesized_suffixed(emitter, close)) return true;
    if (jsx_parenthesized_indexed(emitter, cursor)) return true;
    return jsx_parenthesized_sequenced(emitter, cursor);
}

fn jsx_constructed(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    const before = join.coded_before(emitter, cursor.position) orelse return false;
    const after = jsx_coded_after(emitter, cursor.close) orelse return false;

    if (!walk.eql(emitter.tokens[before].text(emitter.source), "new")) return false;
    return emitter.tokens[after].is_punctuation(.paren_open);
}

fn jsx_comment_joined(emitter: *const Emitter, bounds: struct { code_end: u32, offset: u32 }) bool {
    assert(bounds.code_end <= bounds.offset);
    assert(bounds.offset <= emitter.source.len);

    return std.mem.findScalar(u8, emitter.source[bounds.code_end..bounds.offset], '\n') == null;
}

fn jsx_comment_head(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (emitter.tokens[position].kind == .comment) return jsx_coded_after(emitter, position);

    const before = emit.back_of(emitter, position) orelse return null;

    assert(before < position);

    assert(before < position);

    if (emitter.tokens[before].kind != .comment) return null;
    return position;
}

fn jsx_comment_branched(emitter: *const Emitter, code: u32) bool {
    assert(code < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[code].text(emitter.source);
    if (walk.eql(text, "?")) return !tern.optional(emitter, code);
    if (walk.eql(text, ":")) return tern.ternary(emitter, code);
    if (walk.eql(text, "=")) return list.spreads(emitter);
    if (word_listed(&jsx_returned_words, text)) return true;
    return word_listed(&jsx_parenthesized_prefixes, text);
}

fn jsx_comment_wrapped(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.jsx_commented == head) return true;
    if (wrapped(emitter, head) != null) return true;
    if (emit.roled(emitter, head, brace.role_jsx)) return false;
    return jsx_chain_linked(emitter, head) != null;
}

pub fn comments(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const led = jsx_comment_led(emitter, position) orelse return;
    const first, const head = led;

    if (position == first) {
        emitter.jsx_commented = head;

        if (!emit.roled(emitter, head, brace.role_jsx)) return;

        try emit.assigns_closed(emitter, position);

        const owed = emitter.wraps_owed;

        try jsx_wrap_opens(emitter, head);

        if (emitter.wraps_owed > owed) emitter.wrapped[owed].start = position;

        return;
    }

    try jsx_comment_breaks(emitter, position);
}

pub fn commented_head(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.tokens[head].kind != .comment);

    const first, _ = jsx_comment_led(emitter, head) orelse return head;

    assert(first < head);

    return first;
}

pub fn comment_followed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const previous = emitter.previous orelse return false;
    if (emitter.tokens[previous].kind != .comment) return false;

    const first, _ = jsx_comment_led(emitter, position) orelse return false;
    return first < position;
}

fn jsx_comment_breaks(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);

    const led = jsx_comment_led(emitter, position) orelse return;
    const first, _ = led;
    if (position == first) return;

    const before = emit.back_of(emitter, position) orelse return;

    assert(before < position);

    if (!jsx_comment_breaks_lined(emitter, .{ .before = before, .position = position })) return;

    if (list.blanked(emitter, .{ .position = position, .previous = before })) {
        return emitter.document.push(.{ .blank_line = 1 });
    }

    const softens = jsx_comment_softened(emitter, .{ .from = first, .to = position });

    try emitter.document.push(if (softens) .line else .hard_line);
}

fn jsx_comment_softened(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    var previous = emit.back_of(emitter, bounds.from) orelse return false;

    for (bounds.from..bounds.to) |index| {
        const position: u32 = @intCast(index);
        const token = emitter.tokens[position];
        if (token.kind != .comment) return false;

        const text = token.text(emitter.source);
        if (std.mem.startsWith(u8, text, "//")) return false;
        if (std.mem.findScalar(u8, text, '\n') != null) return false;
        if (body.parts_at(emitter, .{ .position = position, .previous = previous })) return false;

        previous = position;
    }

    return true;
}

fn jsx_comment_breaks_lined(
    emitter: *const Emitter,
    bounds: struct { before: u32, position: u32 },
) bool {
    assert(bounds.before < bounds.position);
    assert(bounds.position < emitter.count);

    const comment = emitter.tokens[bounds.before];
    const start = emitter.tokens[bounds.position].offset;

    if (std.mem.startsWith(u8, comment.text(emitter.source), "//")) return true;
    if (comment.end() > start) return false;
    return std.mem.findScalar(u8, emitter.source[comment.end()..start], '\n') != null;
}

pub fn chained(emitter: *const Emitter, bounds: struct { close: u32, question: u32 }) bool {
    assert(bounds.question < emitter.count);
    assert(bounds.close < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.question;

    for (0..chain_scan_max) |_| {
        if (scan > bounds.close) return false;
        if (scan >= emitter.count) return false;

        const token = emitter.tokens[scan];
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            const text = token.text(emitter.source);
            if (chained_branched(emitter, scan, text)) return true;
        } else {}

        scan += 1;
    }

    return false;
}

fn chained_branched(emitter: *const Emitter, scan: u32, text: []const u8) bool {
    assert(scan < emitter.count);
    assert(text.len <= std.math.maxInt(u32));

    const branched = walk.eql(text, "?") or walk.eql(text, ":");
    if (!branched) return false;

    const found = jsx_coded_after(emitter, scan) orelse return false;
    return emit.roled(emitter, found, brace.role_jsx);
}

pub fn jsxes(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.jsxed <= core.jsx_depth_max);

    const text = emitter.tokens[position].text(emitter.source);

    if (emit.roled(emitter, position, brace.role_jsx_text)) {
        try jsx_text(emitter, position);

        return;
    }

    if (emit.roled(emitter, position, brace.role_jsx_hole)) {
        try jsx_hole(emitter, position, text);

        return;
    }

    if (walk.eql(text, "<")) {
        if (emit.roled(emitter, position, brace.role_jsx)) {
            try jsx_opens(emitter, position);

            return;
        }
    }

    if (tags.is_close_open(text)) {
        try jsx_ends_token(emitter, position);

        return;
    }

    const closed = walk.eql(text, ">") or tags.is_self_close(text);

    if (closed) {
        try jsx_closes(emitter, position, text);

        return;
    }

    try jsx_word(emitter, position);
}

fn jsx_frame(emitter: *const Emitter) Tag {
    assert(emitter.jsxed > 0);
    assert(emitter.jsxed <= core.jsx_depth_max);

    return emitter.jsx[emitter.jsxed - 1];
}

fn jsx_frame_mut(emitter: *Emitter) *Tag {
    assert(emitter.jsxed > 0);
    assert(emitter.jsxed <= core.jsx_depth_max);

    return &emitter.jsx[emitter.jsxed - 1];
}

fn jsx_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.jsxed <= core.jsx_depth_max);

    if (emitter.jsxed == core.jsx_depth_max) return error.Overflow;

    if (emitter.jsxed > 0) {
        if (emit.roled(emitter, position, brace.role_jsx_child)) {
            const held: Held = .{ .tag = jsx_self_closing(emitter, position) };

            try jsx_separates(emitter, position, held);

            if (ignore.suppressed_span(emitter, position)) |tail| {
                return ignore.suppressed_spanned(emitter, .{ .position = position, .tail = tail });
            }
        }
    }

    const tight = emit.roled(emitter, position, brace.role_jsx_tight);
    const elemental = !jsx_self_closing(emitter, position);
    var tag = Tag.empty;

    tag.close = span.jsx_body(emitter, position) orelse position;
    tag.elemental = elemental;
    tag.open = position;
    tag.tight = tight;
    tag.wide = emit.roled(emitter, position, brace.role_jsx_wide);

    emitter.jsx[emitter.jsxed] = tag;
    emitter.jsxed += 1;
    emitter.previous = position;

    if (elemental) try emitter.document.push(.group_open);
    if (!tight) try emitter.document.push(.group_open);

    try emit.emitted(emitter, position);

    if (jsx_run_ended(emitter, position)) |end| {
        if (walk.eql(emitter.tokens[end].text(emitter.source), ">")) try jsx_run_opens(emitter);
    }
}

fn jsx_run_ended(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.jsxed > 0);

    var lined = false;
    var scan = position;

    for (0..comment_scan_max) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return null;
        if (emitter.tokens[scan].kind != .comment) return if (lined) scan else null;

        lined = lined or comment_lined(emitter, scan);
    }

    return null;
}

fn jsx_run_opens(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.jsxed > 0);
    assert(!jsx_frame(emitter).run_parted);

    jsx_frame_mut(emitter).run_parted = true;

    try emitter.document.push(.indent);
    try emitter.document.push(.hard_line);
}

fn jsx_run_closes(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.jsxed > 0);
    assert(jsx_frame(emitter).run_parted);

    jsx_frame_mut(emitter).run_parted = false;

    try emitter.document.push(.dedent);
    try emitter.document.push(.hard_line);
}

fn jsx_word(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.jsxed <= core.jsx_depth_max);

    if (emitter.jsxed == 0) {
        emitter.previous = position;

        try emit.emitted(emitter, position);

        return;
    }

    if (walk.eql(emitter.tokens[position].text(emitter.source), "<")) {
        jsx_frame_mut(emitter).angles += 1;
    }

    const frame = jsx_frame(emitter);
    const named = frame.stage == .opening and frame.named;

    if (!named) {
        try jsx_named(emitter, position);

        return;
    }

    if (emitter.tokens[position].kind == .comment) {
        try jsx_comment(emitter, position);

        return;
    }

    if (jsx_attributes(emitter, position)) {
        try jsx_attribute(emitter, jsx_comment_blanked(emitter, position));

        if (ignore.suppressed_span(emitter, position)) |tail| {
            return ignore.suppressed_spanned(emitter, .{ .position = position, .tail = tail });
        }
    }

    emitter.previous = position;

    try emit.emitted(emitter, position);
}

fn jsx_named(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.jsxed > 0);

    const opening_stage = jsx_frame(emitter).stage == .opening;

    if (opening_stage) {
        if (emitter.tokens[position].kind == .identifier) {
            const carried = jsx_named_carried(emitter, position);
            if (!carried) jsx_frame_mut(emitter).named = true;
        }
    }

    if (emitter.previous) |held| {
        try jsx_named_parted(emitter, .{ .position = position, .previous = held });
    }

    emitter.previous = position;

    try emit.emitted(emitter, position);

    if (opening_stage) {
        if (comment_lined(emitter, position)) jsx_frame_mut(emitter).commented = true;
    }
}

fn jsx_named_parted(emitter: *Emitter, step: core.Step) error{Overflow}!void {
    assert(step.previous < step.position);
    assert(emitter.jsxed > 0);

    const frame = jsx_frame(emitter);
    const commented = emitter.tokens[step.previous].kind == .comment;
    const run_opened = frame.run_parted and !commented;

    const comment_closes = frame.stage != .opening and
        emitter.tokens[step.position].kind == .comment;

    if (run_opened) return;

    if (comment_lined(emitter, step.previous)) {
        try emitter.document.push(.hard_line);
    } else if (commented) {
        try emitter.document.push(.space);
    } else if (comment_closes) {
        const parted = comment_lined(emitter, step.position) and body.parts_at(emitter, step);
        const separator: ir.Element = if (parted) .hard_line else .space;

        try emitter.document.push(separator);
    } else {}
}

fn jsx_named_carried(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const next = emit.ahead_of(emitter, position) orelse return false;

    assert(next > position);

    const text = emitter.tokens[next].text(emitter.source);
    return walk.eql(text, ".") or walk.eql(text, ":");
}

fn jsx_attributes(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.jsxed > 0);

    if (jsx_frame(emitter).angles > 0) return false;

    const token = emitter.tokens[position];
    const held = token.kind == .identifier or walk.eql(token.text(emitter.source), "{");
    if (!held) return false;

    const previous = jsx_coded_back(emitter, position) orelse return false;
    const text = emitter.tokens[previous].text(emitter.source);

    return !jsx_linking_word(text);
}

fn jsx_coded_back(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    var scan = emit.back_of(emitter, position) orelse return null;

    for (0..comment_scan_max) |_| {
        if (emitter.tokens[scan].kind != .comment) return scan;

        const held = emit.back_of(emitter, scan) orelse return null;

        assert(held < scan);

        scan = held;
    }

    return null;
}

fn jsx_linking_word(text: []const u8) bool {
    if (walk.eql(text, "=")) return true;
    if (walk.eql(text, ".")) return true;
    if (walk.eql(text, ":")) return true;
    return walk.eql(text, "<");
}

fn jsx_comment(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.jsxed <= core.jsx_depth_max);

    const lined = comment_lined(emitter, position) or jsx_comment_standing(emitter, position);

    if (jsx_comment_valued(emitter, position)) {
        try jsx_comment_value(emitter, position, lined);
    } else {
        if (jsx_comment_own(emitter, position)) {
            try jsx_attribute(emitter, jsx_comment_blanked(emitter, position));
        } else {
            try emitter.document.push(.space);
        }

        emitter.previous = position;

        try emit.emitted(emitter, position);
    }

    jsx_frame_mut(emitter).commented = lined;
}

fn jsx_comment_blanked(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.jsxed > 0);

    const held = emitter.previous orelse return false;
    if (!jsx_frame(emitter).commented) return false;
    if (!commenting.leads_element(emitter, held)) return false;
    return list.blanked(emitter, .{ .position = position, .previous = held });
}

fn jsx_comment_standing(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (jsx_frame(emitter).tight) return false;
    if (!jsx_comment_own(emitter, position)) return false;

    const after = emit.ahead_of(emitter, position) orelse return false;
    return body.parts_at(emitter, .{ .position = after, .previous = position });
}

fn jsx_comment_valued(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    const code = jsx_coded_back(emitter, position) orelse return false;
    return walk.eql(emitter.tokens[code].text(emitter.source), "=");
}

fn jsx_comment_value(emitter: *Emitter, position: u32, lined: bool) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    emitter.previous = position;

    try emit.emitted(emitter, position);

    const next = emit.ahead_of(emitter, position) orelse return;
    const parted = lined or body.parts_at(emitter, .{ .position = next, .previous = position });
    const separator: ir.Element = if (parted) .hard_line else .space;

    try emitter.document.push(separator);
}

fn jsx_comment_own(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const previous = emitter.previous orelse return true;
    return body.parts_at(emitter, .{ .position = position, .previous = previous });
}

fn jsx_attribute(emitter: *Emitter, blanked: bool) error{Overflow}!void {
    assert(emitter.jsxed > 0);

    const frame = jsx_frame(emitter);

    if (frame.tight) assert(!frame.commented);
    if (blanked) assert(frame.commented);

    jsx_frame_mut(emitter).written += 1;
    jsx_frame_mut(emitter).commented = false;

    if (frame.tight) {
        try emitter.document.push(.space);

        return;
    }

    const edge: ir.Element = if (frame.commented) .hard_line else .line;

    if (frame.written == 0) {
        jsx_frame_mut(emitter).grouped = true;

        try line.opens_broken(emitter);
        try emitter.document.push(edge);

        return;
    }

    try emitter.document.push(edge);

    if (blanked) try emitter.document.push(.{ .blank_line = 1 });
}

fn jsx_closes(emitter: *Emitter, position: u32, text: []const u8) error{Overflow}!void {
    assert(position < emitter.count);
    assert(text.len <= std.math.maxInt(u32));

    if (emitter.jsxed == 0) {
        emitter.previous = position;

        try emit.emitted(emitter, position);

        return;
    }

    const frame = jsx_frame(emitter);

    if (frame.angles > 0) {
        jsx_frame_mut(emitter).angles -= 1;
        emitter.previous = position;

        try emit.emitted(emitter, position);

        return;
    }

    if (frame.stage == .closing) {
        if (frame.run_parted) {
            try jsx_run_closes(emitter);
        } else if (emitter.previous) |held| {
            if (comment_lined(emitter, held)) try emitter.document.push(.hard_line);
        } else {}

        emitter.previous = position;

        try emit.emitted(emitter, position);

        emitter.jsxed -= 1;

        try comments_closed(emitter, position);

        return;
    }

    try jsx_tagged(emitter, &frame, text);

    emitter.previous = position;

    try emit.emitted(emitter, position);

    if (tags.is_self_close(text)) {
        emitter.jsxed -= 1;

        try comments_closed(emitter, position);

        return;
    }

    jsx_frame_mut(emitter).stage = .children;

    try jsx_children(emitter, position);
}

fn jsx_tagged(emitter: *Emitter, frame: *const Tag, text: []const u8) error{Overflow}!void {
    assert(text.len <= std.math.maxInt(u32));
    assert(frame.open <= frame.close);

    if (frame.tight) {
        assert(!frame.commented);

        if (tags.is_self_close(text)) try emitter.document.push(.space);

        return;
    }

    if (frame.grouped) {
        const edge: ir.Element = jsx_tagged_edge(frame, text);

        try line.closes_broken(emitter);
        try emitter.document.push(edge);
    } else if (frame.run_parted) {
        try jsx_run_closes(emitter);
    } else if (frame.commented) {
        try emitter.document.push(.hard_line);
    } else {
        if (tags.is_self_close(text)) try emitter.document.push(.space);
    }

    try emitter.document.push(.group_close);
}

fn jsx_tagged_edge(frame: *const Tag, text: []const u8) ir.Element {
    assert(text.len <= std.math.maxInt(u32));
    assert(frame.open <= frame.close);

    if (frame.commented) return .hard_line;
    if (tags.is_self_close(text)) return .line;
    return .soft_line;
}

fn jsx_children(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.jsxed > 0);

    const frame = jsx_frame(emitter);
    if (jsx_empty(emitter, .{ .close = frame.close, .position = position })) return;
    if (jsx_templated(emitter, position)) return;

    jsx_frame_mut(emitter).inside = true;
    jsx_frame_mut(emitter).first = true;
    jsx_frame_mut(emitter).gap = .none;

    const texted = jsx_worded(emitter, .{ .close = frame.close, .position = position });
    var led = false;

    if (texted) {
        if (!frame.wide) led = jsx_led(emitter, position);
    }

    jsx_frame_mut(emitter).filled = texted;
    jsx_frame_mut(emitter).led = led;

    try jsx_children_opened(emitter, &frame);

    if (led) {
        try jsx_spacing(emitter);
        try emitter.document.push(.soft_line);
    }

    if (!texted) return;

    try emitter.document.push(.group_open);
    try emitter.document.push(.{ .filled = ir.fill_softs });
}

fn jsx_children_opened(emitter: *Emitter, frame: *const Tag) error{Overflow}!void {
    assert(frame.open <= frame.close);
    assert(frame.close < emitter.count);

    if (!frame.elemental) try emitter.document.push(.group_open);

    if (frame.wide) {
        try emitter.document.push(.indent);
        try emitter.document.push(.hard_line);

        return;
    }

    try line.opens_broken(emitter);
    try emitter.document.push(.soft_line);
}

fn jsx_templated(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const open = jsx_templated_open(emitter, position) orelse return false;
    const shut = join.closing_of(emitter, open) orelse return false;

    assert(shut > open);

    if (!jsx_templated_closed(emitter, shut)) return false;

    var head = open + 1;

    while (head < shut) {
        assert(head < emitter.count);

        if (!jsx_templated_worded(emitter, head)) break;

        head += 1;
    }

    if (head >= shut) return false;

    const last = tmpl.template_whole(emitter, head) orelse return false;
    const after = emit.ahead_of(emitter, last) orelse return false;

    assert(after > last);

    return after == shut;
}

fn jsx_templated_open(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const open = emit.ahead_of(emitter, position) orelse return null;

    assert(open > position);

    if (!emit.roled(emitter, open, brace.role_jsx_hole)) return null;
    if (emitter.tokens[open].offset != emitter.tokens[position].end()) return null;
    return open;
}

fn jsx_templated_closed(emitter: *const Emitter, shut: u32) bool {
    assert(shut < emitter.count);

    const end = emit.ahead_of(emitter, shut) orelse return false;

    assert(end > shut);

    if (!tags.is_close_open(emitter.tokens[end].text(emitter.source))) return false;
    return emitter.tokens[end].offset == emitter.tokens[shut].end();
}

fn jsx_templated_worded(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[head].kind == .identifier) return true;

    const text = emitter.tokens[head].text(emitter.source);
    return walk.eql(text, ".") or walk.eql(text, "");
}

fn jsx_led(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const first = emit.ahead_of(emitter, position) orelse return false;

    assert(first > position);

    const from = emitter.tokens[position].end();
    const blanks = jsx_led_blanks(emitter, from);

    if (blanks > 0) {
        if (!jsx_led_lined(emitter, from + blanks)) {
            return !tags.is_close_open(emitter.tokens[first].text(emitter.source));
        }
    }

    if (!emit.roled(emitter, first, brace.role_jsx_hole)) return false;
    if (!emit.roled(emitter, first, brace.role_jsx_child)) return false;

    const held = emit.ahead_of(emitter, first) orelse return false;

    assert(held > first);

    const text = emitter.tokens[held].text(emitter.source);
    const spaced = walk.eql(text, "\" \"") or walk.eql(text, "' '");
    if (!spaced) return false;

    const close = emit.ahead_of(emitter, held) orelse return false;

    assert(close > held);

    return emitter.tokens[close].kind == .block_end;
}

fn jsx_led_blanks(emitter: *const Emitter, from: u32) u32 {
    assert(from <= emitter.source.len);

    var count: u32 = 0;

    while (from + count < emitter.source.len) {
        const byte = emitter.source[from + count];
        const indented = byte == ' ' or byte == '\t';
        if (!indented) break;

        count += 1;
    }

    assert(count <= emitter.source.len - from);

    return count;
}

fn jsx_led_lined(emitter: *const Emitter, at: u32) bool {
    assert(at <= emitter.source.len);
    assert(emitter.count == emitter.tokens.len);

    if (at >= emitter.source.len) return true;

    const byte = emitter.source[at];
    return byte == '\n' or byte == '\r';
}

fn jsx_empty(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    var scan = cursor.position + 1;

    while (scan < cursor.close) {
        const held = scan;

        scan += 1;

        if (jsx_empty_at(
            emitter,
            .{ .held = held, .position = cursor.position },
        )) |result| return result;
    }

    return true;
}

fn jsx_empty_at(emitter: *const Emitter, bounds: struct { held: u32, position: u32 }) ?bool {
    assert(bounds.held < emitter.count);
    assert(bounds.position < emitter.count);

    const token = emitter.tokens[bounds.held];
    if (token.kind == .newline) return null;
    if (token.length == 0) return null;

    if (!emit.roled(emitter, bounds.held, brace.role_jsx_text)) {
        const text = token.text(emitter.source);
        if (!tags.is_close_open(text)) return false;

        const from = emitter.tokens[bounds.position].end();
        const gap_text = emitter.source[from..token.offset];

        return gap_text.len == 0 or std.mem.findScalar(u8, gap_text, '\n') != null;
    }

    const text = token.text(emitter.source);

    for (text) |byte| {
        if (!jsx_space(byte)) return false;
    }

    if (std.mem.findScalar(u8, text, '\n') == null) return false;
    return null;
}

fn jsx_worded(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    var childed = false;
    var spaced = false;
    var previous = cursor.position;
    var scan = cursor.position + 1;

    while (scan < cursor.close) {
        const held = scan;
        if (tags.is_close_open(emitter.tokens[held].text(emitter.source))) break;

        if (jsx_worded_spaced(emitter, .{ .position = held, .previous = previous })) spaced = true;

        if (span.jsx_body(emitter, held)) |end| {
            childed = true;
            previous = end;
            scan = end + 1;

            continue;
        }

        if (emitter.tokens[held].kind == .block_start) {
            const end = join.closing_of(emitter, held) orelse cursor.close;

            if (jsx_worded_hole(emitter, .{ .close = end, .open = held })) {
                spaced = true;
            } else {
                childed = true;
            }

            previous = end;
            scan = end + 1;

            continue;
        }

        previous = held;
        scan += 1;

        switch (jsx_worded_texted(emitter, held)) {
            .word => return true,
            .space => spaced = true,
            .none => {},
        }
    }

    if (scan < cursor.close) {
        if (jsx_worded_spaced(emitter, .{ .position = scan, .previous = previous })) spaced = true;
    }

    return spaced and childed;
}

fn jsx_worded_spaced(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    const from = emitter.tokens[step.previous].end();
    const to = emitter.tokens[step.position].offset;
    if (from >= to) return false;
    return jsx_worded_text(emitter.source[from..to]) == .space;
}

fn jsx_worded_hole(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close <= emitter.count);

    if (pair.close != pair.open + 2) return false;

    const text = emitter.tokens[pair.open + 1].text(emitter.source);
    return walk.eql(text, "\" \"") or walk.eql(text, "' '");
}

fn jsx_worded_texted(emitter: *const Emitter, held: u32) Worded {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emit.roled(emitter, held, brace.role_jsx_text)) return .none;
    if (emitter.tokens[held].length == 0) return .none;
    return jsx_worded_text(emitter.tokens[held].text(emitter.source));
}

fn jsx_worded_text(text: []const u8) Worded {
    var lined = false;

    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (text) |byte| {
        if (!jsx_space(byte)) return .word;

        if (byte == '\n') lined = true;
    }

    return if (lined) .none else .space;
}

fn jsx_ends_token(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.jsxed <= core.jsx_depth_max);

    if (emitter.jsxed == 0) {
        emitter.previous = position;

        try emit.emitted(emitter, position);

        return;
    }

    const frame = jsx_frame(emitter);

    jsx_frame_mut(emitter).stage = .closing;

    const trailed = frame.inside and frame.filled and !frame.wide;

    if (frame.gap == .space) {
        if (!trailed) try jsx_edge_space(emitter, .{ .leading = false, .wide = frame.wide });
    }

    if (frame.inside) {
        try jsx_ends_inside(emitter, &frame, trailed);
    } else if (frame.elemental) {
        try emitter.document.push(.group_close);
    } else {}

    emitter.previous = position;

    try emit.emitted(emitter, position);

    if (jsx_run_ended(emitter, position) != null) try jsx_run_opens(emitter);
}

fn jsx_ends_inside(emitter: *Emitter, frame: *const Tag, trailed: bool) error{Overflow}!void {
    assert(frame.open <= frame.close);
    assert(frame.close < emitter.count);

    if (frame.filled) try emitter.document.push(.group_close);

    if (trailed) {
        if (frame.gap == .space) try jsx_spacing(emitter);
    }

    if (frame.wide) {
        try emitter.document.push(.dedent);
        try emitter.document.push(.hard_line);
    } else {
        try line.closes_broken(emitter);
        try emitter.document.push(.soft_line);
    }

    try emitter.document.push(.group_close);
}

fn jsx_hole(emitter: *Emitter, position: u32, text: []const u8) error{Overflow}!void {
    assert(position < emitter.count);
    assert(text.len <= std.math.maxInt(u32));

    if (walk.eql(text, "}")) {
        try jsx_hole_closed(emitter, position);

        return;
    }

    if (emit.roled(emitter, position, brace.role_jsx_child)) {
        if (jsx_spacer(emitter, position)) |close| {
            emitter.previous = close;
            emitter.resume_at = close + 1;

            jsx_frame_mut(emitter).gap = .space;

            return;
        }

        try jsx_separates(emitter, position, .expression);
    } else if (emitter.jsxed > 0) {
        if (jsx_frame(emitter).stage == .opening) {
            if (jsx_attributes(emitter, position)) {
                try jsx_attribute(emitter, jsx_comment_blanked(emitter, position));

                if (ignore.suppressed_span(emitter, position)) |tail| {
                    return ignore.suppressed_spanned(
                        emitter,
                        .{ .position = position, .tail = tail },
                    );
                }
            }
        }
    } else {}

    emitter.previous = position;

    if (emitter.jsxed > 0) {
        jsx_frame_mut(emitter).hole = position;
        jsx_frame_mut(emitter).level = emitter.indent;
    }

    if (!jsx_blocked(emitter, position)) {
        try emit.emitted(emitter, position);

        return;
    }

    jsx_frame_mut(emitter).holed = true;

    try emitter.document.push(.group_open);
    try emit.emitted(emitter, position);
    try line.opens_broken(emitter);
    try emitter.document.push(.soft_line);
}

fn jsx_hole_closed(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.jsxed <= core.jsx_depth_max);

    const grouped = emitter.jsxed > 0 and jsx_frame(emitter).holed;

    if (emitter.jsxed > 0) {
        jsx_frame_mut(emitter).hole = 0;

        try line.level(emitter, jsx_frame(emitter).level);
    }

    if (grouped) {
        const lined = if (emitter.previous) |held| comment_lined(emitter, held) else false;
        const edge: ir.Element = if (lined) .hard_line else .soft_line;

        jsx_frame_mut(emitter).holed = false;

        try line.closes_broken(emitter);
        try emitter.document.push(edge);
    }

    emitter.previous = position;

    try emit.emitted(emitter, position);

    if (grouped) try emitter.document.push(.group_close);
}

fn jsx_blocked(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (emitter.jsxed == 0) return false;

    const close = join.closing_of(emitter, open) orelse return false;

    assert(close > open);

    if (close <= open + 1) return false;
    if (jsx_hole_commented(emitter, .{ .close = close, .open = open })) return true;
    if (jsx_elemental(emitter, .{ .close = close, .open = open })) return true;

    if (!emit.roled(emitter, open, brace.role_jsx_child)) {
        if (jsx_operated(emitter, .{ .close = close, .open = open })) return true;
    }

    if (jsx_unary(emitter, .{ .close = close, .open = open })) return true;
    if (jsx_postfixed(emitter, .{ .close = close, .open = open })) return true;
    if (jsx_blocked_whole(emitter, .{ .close = close, .open = open })) return true;

    var scan = open + 1;

    while (scan < close) {
        assert(scan < emitter.count);

        if (!jsx_blocked_held(emitter, scan)) return false;

        scan += 1;
    }

    return true;
}

fn jsx_hole_commented(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const first = emit.ahead_of(emitter, pair.open) orelse return false;
    const last = emit.back_of(emitter, pair.close) orelse return false;

    if (first >= pair.close) return false;

    assert(last > pair.open);

    var coded = false;
    var lined = false;

    for (emitter.tokens[first .. last + 1], first..) |token, scan| {
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;

        if (token.kind != .comment) {
            coded = true;
        } else if (comment_lined(emitter, @intCast(scan))) {
            lined = true;
        } else {}
    }

    if (!coded) return lined;
    if (emitter.tokens[first].kind == .comment) return true;
    if (comment_held(emitter, last)) return false;
    return emitter.tokens[last].kind == .comment;
}

fn jsx_blocked_held(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    if (token.kind == .identifier) return true;
    if (token.kind == .keyword) return true;
    if (token.kind == .number) return true;
    if (token.kind == .newline) return true;

    if (token.kind == .string) {
        const text = token.text(emitter.source);
        if (text.len == 0) return false;
        return text[0] == '"' or text[0] == '\'';
    }

    if (token.length == 0) return true;

    const text = token.text(emitter.source);
    return walk.eql(text, ".") or walk.eql(text, "?.");
}

fn jsx_blocked_whole(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const first = emit.ahead_of(emitter, pair.open) orelse return false;
    if (!emitter.tokens[first].is_punctuation(.paren_open)) return false;

    const shut = emitter.brackets.close_of(first) orelse return false;
    const after = emit.ahead_of(emitter, shut) orelse return false;

    assert(after > first);

    return after == pair.close;
}

fn jsx_elemental(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const first = emit.ahead_of(emitter, pair.open) orelse return false;
    if (!emit.roled(emitter, first, brace.role_jsx)) return false;
    if (!walk.eql(emitter.tokens[first].text(emitter.source), "<")) return false;
    return jsx_unary_tagged(emitter, .{ .close = pair.close, .first = first });
}

fn jsx_unary(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const first = emit.ahead_of(emitter, pair.open) orelse return false;

    assert(first > pair.open);

    const text = emitter.tokens[first].text(emitter.source);

    if (emit.roled(emitter, first, brace.role_jsx)) {
        if (walk.eql(text, "<")) return jsx_unary_tagged(
            emitter,
            .{ .close = pair.close, .first = first },
        );
    }

    if (!word_listed(&jsx_unary_words, text)) return false;

    if (walk.eql(text, "await")) {
        if (jsx_awaited(emitter, .{ .close = pair.close, .first = first })) return false;
    }

    if (walk.eql(text, "new")) {
        if (jsx_construct_called(emitter, .{ .close = pair.close, .open = first })) return false;
    }

    return !jsx_operated(emitter, pair);
}

fn jsx_construct_called(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const last = emit.back_of(emitter, pair.close) orelse return false;
    if (!emitter.tokens[last].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(last) orelse return false;
    const head = emit.ahead_of(emitter, pair.open) orelse return false;
    const grouped = emitter.tokens[head].is_punctuation(.paren_open);
    const held = if (grouped) emitter.brackets.close_of(head) orelse return false else head;

    for (held + 1..open) |index| {
        const scan: u32 = @intCast(index);
        if (!emitter.tokens[scan].is_punctuation(.paren_open)) continue;

        const shut = emitter.brackets.close_of(scan) orelse return false;
        if (shut < open) return true;
    }

    return false;
}

fn jsx_awaited(emitter: *const Emitter, bounds: struct { close: u32, first: u32 }) bool {
    assert(bounds.first < bounds.close);
    assert(bounds.close < emitter.count);

    const tag = emit.ahead_of(emitter, bounds.first) orelse return false;
    if (!emit.roled(emitter, tag, brace.role_jsx)) return false;
    return jsx_unary_tagged(emitter, .{ .close = bounds.close, .first = tag });
}

fn jsx_postfixed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const first = emit.ahead_of(emitter, pair.open) orelse return false;
    const last = emit.back_of(emitter, pair.close) orelse return false;
    if (last <= first) return false;

    var cast = false;
    var scan = first;

    for (first..pair.close) |_| {
        if (scan >= pair.close) break;

        const jumped = tmpl.template_body(emitter, scan) orelse span.jsx_body(emitter, scan) orelse
            emitter.brackets.close_of(scan);

        if (jumped) |end| {
            scan = end + 1;

            continue;
        }

        const text = emitter.tokens[scan].text(emitter.source);
        const casts = scan > first and word_listed(&jsx_cast_words, text);
        const operated = !casts and jsx_operated_marked(emitter, scan);
        if (operated) return false;
        if (jsx_operated_closed(emitter, scan)) return false;

        cast = cast or casts;
        scan += 1;
    }

    if (cast) return true;
    return jsx_postfixed_last(emitter, .{ .close = last, .open = first });
}

fn jsx_postfixed_last(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const token = emitter.tokens[pair.close];
    if (walk.eql(token.text(emitter.source), "!")) return true;

    if (token.is_punctuation(.bracket_close)) {
        const open = emitter.brackets.open_of(pair.close) orelse return false;
        return open > pair.open;
    }

    const dot = emit.back_of(emitter, pair.close) orelse return false;
    const text = emitter.tokens[dot].text(emitter.source);
    return walk.eql(text, ".") or walk.eql(text, "?.");
}

fn jsx_unary_tagged(emitter: *const Emitter, bounds: struct { close: u32, first: u32 }) bool {
    assert(bounds.first < emitter.count);

    const end = span.jsx_body(emitter, bounds.first) orelse return false;
    const after = emit.ahead_of(emitter, end) orelse return false;

    assert(after > end);

    return after == bounds.close;
}

fn jsx_operated(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var operated = false;
    var scan = pair.open + 1;

    while (scan < pair.close) {
        assert(scan < emitter.count);

        if (tmpl.template_body(emitter, scan) orelse span.jsx_body(emitter, scan)) |end| {
            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or token.kind == .block_start;
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (jsx_operated_closed(emitter, scan)) return operated;

            if (jsx_operated_marked(emitter, scan)) operated = true;
        } else {}

        scan += 1;
    }

    return operated;
}

fn jsx_operated_closed(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[scan].text(emitter.source);
    if (walk.eql(text, "=>")) return true;
    if (walk.eql(text, "function")) return true;
    return walk.eql(text, "async");
}

fn jsx_operated_marked(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (span.binary_rank(emitter, scan) != null) return true;

    const text = emitter.tokens[scan].text(emitter.source);
    if (word_listed(&jsx_cast_words, text)) return true;
    if (!walk.eql(text, "?")) return false;
    return !tern.optional(emitter, scan);
}

fn jsx_spacer(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (emitter.jsxed == 0) return null;
    if (jsx_frame(emitter).stage != .children) return null;

    const held = emit.ahead_of(emitter, position) orelse return null;

    assert(held > position);

    const close = emit.ahead_of(emitter, held) orelse return null;

    assert(close > held);

    if (emitter.tokens[close].kind != .block_end) return null;

    const text = emitter.tokens[held].text(emitter.source);
    const spaced = walk.eql(text, "\" \"") or walk.eql(text, "' '");
    if (!spaced) return null;
    return close;
}

fn jsx_text(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.jsxed <= core.jsx_depth_max);

    const text = emitter.tokens[position].text(emitter.source);
    const text_length: u32 = @intCast(text.len);
    const carried = jsx_text_carried(emitter, position);
    var written = jsx_text_continued(emitter, position);
    var scan: u32 = 0;

    if (written) {
        if (jsx_text_parted(emitter, position)) try emitter.document.push(.line);
    }

    while (scan < text_length) {
        const white = jsx_space(text[scan]);
        var stop = scan;

        while (stop < text_length) {
            if (jsx_space(text[stop]) != white) break;

            stop += 1;
        }

        const chunk = text[scan..stop];

        if (white) {
            try jsx_text_blank(emitter, chunk, .{
                .carried = carried,
                .ending = stop == text_length,
                .written = written,
            });
        } else {
            try jsx_text_worded(
                emitter,
                .{ .position = position, .scan = scan, .stop = stop, .text_length = text_length },
                chunk,
                written,
            );

            written = true;
        }

        scan = stop;
    }

    emitter.previous = position;
}

fn jsx_text_continued(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emit.roled(emitter, position, brace.role_jsx_child)) return false;

    const held = emit.back_of(emitter, position) orelse return true;
    if (!emit.roled(emitter, held, brace.role_jsx_child)) return true;

    for (emitter.tokens[held].text(emitter.source)) |byte| {
        if (!jsx_space(byte)) return true;
    }

    return false;
}

fn jsx_text_parted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emit.roled(emitter, position, brace.role_jsx_text));

    const held = emit.back_of(emitter, position) orelse return false;
    if (!emit.roled(emitter, held, brace.role_jsx_text)) return false;
    return emitter.tokens[held].end() < emitter.tokens[position].offset;
}

fn jsx_text_carried(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const held = emit.ahead_of(emitter, position) orelse return false;

    assert(held > position);

    if (!emit.roled(emitter, held, brace.role_jsx_text)) return false;
    return !emit.roled(emitter, held, brace.role_jsx_child);
}

fn jsx_text_blank(
    emitter: *Emitter,
    chunk: []const u8,
    flags: struct { carried: bool, ending: bool, written: bool },
) error{Overflow}!void {
    assert(chunk.len <= std.math.maxInt(u32));

    const held = gap(chunk);

    if (flags.written) {
        if (flags.ending) {
            if (!flags.carried) {
                jsx_held_gap(emitter, if (held == .blank) .line else held);

                return;
            }
        }

        try emitter.document.push(.line);

        return;
    }

    if (emitter.jsxed == 0) return;

    const capped = held == .blank and !flags.ending;
    const result: Gap = if (capped) .line else held;

    jsx_held_gap(emitter, result);
}

fn jsx_text_worded(
    emitter: *Emitter,
    bounds: struct { position: u32, scan: u32, stop: u32, text_length: u32 },
    chunk: []const u8,
    written: bool,
) error{Overflow}!void {
    assert(bounds.position < emitter.count);
    assert(bounds.scan < bounds.stop);
    assert(bounds.stop <= bounds.text_length);
    assert(chunk.len == bounds.stop - bounds.scan);

    const single = jsx_text_single(
        emitter,
        .{
            .position = bounds.position,
            .scan = bounds.scan,
            .stop = bounds.stop,
            .text_length = bounds.text_length,
        },
    );
    const held: Held = .{ .word = single };

    if (written) {
        jsx_frame_or(emitter, held);
    } else {
        try jsx_separates(emitter, bounds.position, held);
    }

    const offset = emitter.tokens[bounds.position].offset;
    const literal = Span.between(.{ .start = offset + bounds.scan, .stop = offset + bounds.stop });
    const commented = std.mem.startsWith(u8, chunk, "//");
    const word: ir.Element = if (commented) .{ .chunk = literal } else .{ .verbatim = literal };

    try emitter.document.push(word);

    if (emitter.jsxed > 0) jsx_frame_mut(emitter).gap = .none;
}

fn jsx_text_single(
    emitter: *const Emitter,
    bounds: struct { position: u32, scan: u32, stop: u32, text_length: u32 },
) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.scan <= bounds.stop);

    const chunk = emitter.tokens[bounds.position].text(emitter.source)[bounds.scan..bounds.stop];
    if (lettered(chunk) != 1) return false;

    if (bounds.stop == bounds.text_length) {
        if (jsx_glued(emitter, bounds.position, true)) return false;
    }

    if (bounds.scan == 0) {
        if (jsx_glued(emitter, bounds.position, false)) return false;
    }

    return true;
}

fn jsx_glued(emitter: *const Emitter, position: u32, after: bool) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const found = jsx_glued_found(emitter, position, after) orelse return false;
    if (!emit.roled(emitter, found, brace.role_jsx_text)) return false;

    const text = emitter.tokens[found].text(emitter.source);

    const byte: u8 = if (after)
        (if (text.len > 0) text[0] else return false)
    else
        (if (text.len > 0) text[text.len - 1] else return false);

    return !jsx_space(byte);
}

fn jsx_glued_found(emitter: *const Emitter, position: u32, after: bool) ?u32 {
    assert(position < emitter.count);

    const token = emitter.tokens[position];

    if (after) {
        const held = emit.ahead_of(emitter, position) orelse return null;

        assert(held > position);

        if (emitter.tokens[held].offset != token.end()) return null;
        return held;
    }

    const held = emit.back_of(emitter, position) orelse return null;

    assert(held < position);

    if (emitter.tokens[held].end() != token.offset) return null;
    return held;
}

fn jsx_separates(emitter: *Emitter, position: u32, next: Held) error{Overflow}!void {
    assert(position < emitter.count);
    assert(next != .none);

    if (emitter.jsxed == 0) return;

    const frame = jsx_frame(emitter);
    if (!frame.inside) return;
    if (frame.stage != .children) return;

    jsx_frame_mut(emitter).held = next;
    jsx_frame_mut(emitter).first = false;
    jsx_frame_mut(emitter).gap = .none;

    if (frame.first) {
        if (frame.gap != .space) return;
        if (frame.led) return;

        try jsx_edge_space(emitter, .{ .leading = true, .wide = frame.wide });

        return;
    }

    const held_gap = jsx_gap(emitter, position, frame.gap);

    if (held_gap == .space) {
        try jsx_spaced(emitter);

        return;
    }

    if (held_gap == .blank) {
        const element: ir.Element = if (frame.filled) .hard_line else .{ .blank_line = 1 };

        try emitter.document.push(element);

        return;
    }

    if (held_gap == .line) {
        const lined = jsx_lined(.{ .after = next, .before = frame.held });
        const element: ir.Element = if (lined) .soft_line else .hard_line;

        try emitter.document.push(element);

        return;
    }

    try jsx_separates_soft(emitter, .{ .held = frame.held, .next = next });
}

fn jsx_separates_soft(
    emitter: *Emitter,
    pair: struct { held: Held, next: Held },
) error{Overflow}!void {
    assert(pair.held != .none);
    assert(pair.next != .none);

    const soft = jsx_soft(.{ .after = pair.next, .before = pair.held });
    const both_plain = pair.held.eql(.{ .word = false }) and pair.next.eql(.{ .word = false });
    const separated = soft or both_plain;

    if (separated) {
        const both_word = paired(.{ .after = pair.next, .before = pair.held });
        const element: ir.Element = if (both_word) .line else .soft_line;

        try emitter.document.push(element);

        return;
    }

    try emitter.document.push(.hard_line);
}

fn jsx_self_closing(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = span.jsx_body(emitter, position) orelse position;
    return tags.is_self_close(emitter.tokens[close].text(emitter.source));
}

fn jsx_gap(emitter: *const Emitter, position: u32, held: Gap) Gap {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const previous = emitter.previous orelse return held;
    const from = emitter.tokens[previous].end();
    const to = emitter.tokens[position].offset;
    if (from >= to) return held;
    if (held == .space) return held;
    return stronger(.{ .found = gap(emitter.source[from..to]), .held = held });
}

fn jsx_held_gap(emitter: *Emitter, held: Gap) void {
    assert(emitter.jsxed <= core.jsx_depth_max);

    if (emitter.jsxed == 0) return;
    if (jsx_frame(emitter).gap == .space) return;

    jsx_frame_mut(emitter).gap = held;
}

fn jsx_frame_or(emitter: *Emitter, held: Held) void {
    assert(emitter.jsxed <= core.jsx_depth_max);

    if (emitter.jsxed == 0) return;

    jsx_frame_mut(emitter).held = held;
}

fn jsx_spaced(emitter: *Emitter) error{Overflow}!void {
    try jsx_spacing(emitter);
    try emitter.document.push(.soft_line);
}

fn jsx_edge_space(
    emitter: *Emitter,
    flags: struct { leading: bool, wide: bool },
) error{Overflow}!void {
    if (!flags.wide) {
        try jsx_spacing(emitter);

        if (flags.leading) try emitter.document.push(.soft_line);

        return;
    }

    try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.hole } });

    if (flags.leading) try emitter.document.push(.hard_line);
}

fn jsx_spacing(emitter: *Emitter) error{Overflow}!void {
    try emitter.document.push(.{ .if_broken = emitter.hole });
    try emitter.document.push(.{ .if_flat = emitter.spaced });
}

fn word_listed(words: []const []const u8, word: []const u8) bool {
    assert(words.len > 0);
    assert(word.len <= std.math.maxInt(u32));

    for (words) |listed| {
        if (walk.eql(listed, word)) return true;
    }

    return false;
}

fn jsx_space(byte: u8) bool {
    if (byte > ' ') return false;

    return std.mem.findScalar(u8, &jsx_whitespace, byte) != null;
}

fn stronger(pair: struct { found: Gap, held: Gap }) Gap {
    if (ranked(pair.found) > ranked(pair.held)) return pair.found;
    return pair.held;
}

fn ranked(held: Gap) u32 {
    return switch (held) {
        .start => 0,
        .none => 1,
        .space => 2,
        .line => 3,
        .blank => 4,
    };
}

fn paired(pair: struct { after: Held, before: Held }) bool {
    if (std.meta.activeTag(pair.before) != .word) return false;
    if (std.meta.activeTag(pair.after) != .word) return false;
    return true;
}

fn jsx_lined(pair: struct { after: Held, before: Held }) bool {
    assert(pair.before != .none);
    assert(pair.after != .none);

    switch (pair.before) {
        .word => |single| {
            if (!single) return false;
            return !pair.after.eql(.{ .tag = true });
        },
        else => {},
    }

    switch (pair.after) {
        .word => |single| return single,
        else => return false,
    }
}

fn jsx_soft(pair: struct { after: Held, before: Held }) bool {
    assert(pair.before != .none);
    assert(pair.after != .none);

    const before_word = std.meta.activeTag(pair.before) == .word;
    const after_word = std.meta.activeTag(pair.after) == .word;
    const both_word = before_word and after_word;
    if (both_word) return true;

    if (before_word) {
        if (pair.after.eql(.{ .tag = true })) return pair.before.word;
        return true;
    }

    if (after_word) {
        if (pair.before.eql(.{ .tag = true })) return pair.after.word;
        return true;
    }

    return false;
}

fn lettered(word: []const u8) u32 {
    assert(word.len <= std.math.maxInt(u32));

    var count: u32 = 0;

    for (word) |byte| {
        if (byte & 0xC0 != 0x80) count += 1;
    }

    assert(count <= word.len);

    return count;
}

fn gap(chunk: []const u8) Gap {
    assert(chunk.len <= std.math.maxInt(u32));

    var lines: u32 = 0;

    for (chunk) |byte| {
        if (byte == '\n') lines += 1;
    }

    if (lines > 1) return .blank;
    if (lines == 1) return .line;
    return .space;
}

pub fn chain_opens(
    emitter: *Emitter,
    bounds: struct { close: u32, position: u32, question: u32 },
) error{Overflow}!void {
    assert(bounds.position <= bounds.close);
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(bounds.question < emitter.count);

    if (chain_opens_nested(
        emitter,
        .{ .position = bounds.position, .question = bounds.question },
    )) return;
    if (emitter.wraps_owed == core.wrap_depth_max) return;

    const guarded = tern.ternary_bodied_at(emitter, bounds.position) and
        !tern.ternary_braced_at(emitter, bounds.position);

    core.wrap_slot_reset(emitter, emitter.wraps_owed);

    emitter.guards[emitter.wraps_owed] = .{
        .active = guarded,
        .depth = emitter.document.group_depth,
        .index = emitter.document.count(),
    };

    emitter.wrapped[emitter.wraps_owed] = .{
        .close = bounds.close,
        .wrap = .chained,
        .depth = emitter.depth,
        .floor = bounds.question,
        .start = bounds.position,
    };

    emitter.wraps_armed[emitter.wraps_owed] = false;
    emitter.wraps_owed += 1;

    if (guarded) try emitter.document.push(.{ .if_flat = emitter.opening });

    try emitter.document.push(.group_open);
}

fn chain_opens_nested(
    emitter: *const Emitter,
    bounds: struct { position: u32, question: u32 },
) bool {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(bounds.question < emitter.count);

    var index: u32 = 0;

    while (index < emitter.wraps_owed) {
        const held = emitter.wrapped[index];

        index += 1;

        if (held.wrap != .chained) continue;
        if (bounds.position > held.close) continue;
        if (jsx_chain_alternate(
            emitter,
            .{ .close = held.close, .head = held.floor, .question = bounds.question },
        )) return true;
    }

    return false;
}

pub fn unframed(emitter: *const Emitter) bool {
    assert(emitter.jsxed <= core.jsx_depth_max);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.jsxed == 0) return false;
    if (emitter.depth == 0) return true;
    return line.frame(emitter).open < jsx_frame(emitter).open;
}

pub fn arrow_bodied(emitter: *const Emitter, arrow: u32) ?u32 {
    assert(arrow < emitter.count);

    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return null;

    const seat = arrow_bodied_seat(emitter, arrow) orelse return null;
    const first = emitter.brackets.code_after(seat) orelse return null;
    const open = jsx_hole_before(emitter, first) orelse return null;
    const close = join.closing_of(emitter, open) orelse return null;

    assert(close > open);

    const head = emit.ahead_of(emitter, arrow) orelse return null;

    assert(head > arrow);

    if (head >= close) return null;

    const coded = call.arrow_body_coded(emitter, head);
    if (call.bodied_arrow(emitter, .{ .end = close, .head = coded })) return null;

    const last = emit.word_before(emitter, close) orelse return null;
    if (last < head) return null;
    return last;
}

pub fn member_headed(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = span.jsx_body(emitter, head) orelse return false;
    const after = line.coding(emitter, close) orelse return false;

    assert(after > close);

    if (emit.is_dot(emitter, after)) return true;
    if (emitter.tokens[after].is_punctuation(.bracket_open)) return true;
    return line.word_is(emitter, after, &.{ "as", "satisfies" });
}

fn arrow_bodied_seat(emitter: *const Emitter, arrow: u32) ?u32 {
    assert(arrow < emitter.count);
    assert(walk.eql(emitter.tokens[arrow].text(emitter.source), "=>"));

    var seat = arrow;

    for (0..arrow_chain_max) |_| {
        const before = emit.back_of(emitter, seat) orelse return null;

        assert(before < seat);

        const signed = call.arrow_branched_typed(emitter, seat) orelse
            arrow_bodied_first(emitter, before) orelse return null;

        seat = call.arrow_branched_seat(emitter, signed) orelse return null;

        if (!walk.eql(emitter.tokens[seat].text(emitter.source), "=>")) return seat;
    }

    return null;
}

fn arrow_bodied_first(emitter: *const Emitter, before: u32) ?u32 {
    assert(before < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[before];
    if (token.is_punctuation(.paren_close)) return emitter.brackets.open_of(before);
    if (token.kind == .identifier) return before;
    return null;
}

pub fn operand_head(emitter: *const Emitter, start: u32) u32 {
    assert(start < emitter.count);

    var head = start;

    for (0..comment_scan_max) |_| {
        const text = emitter.tokens[head].text(emitter.source);
        if (!word_listed(&jsx_operand_prefixes, text)) break;

        const next = emit.ahead_of(emitter, head) orelse break;

        assert(next > head);

        head = next;
    }

    assert(head >= start);

    return head;
}

pub fn parens_closing(emitter: *Emitter, wrap: core.Wrap, floor: u32) error{Overflow}!void {
    assert(emitter.wraps_owed < core.wrap_depth_max);
    assert(emitter.wrapped[emitter.wraps_owed].wrap == wrap);

    if (wrap == .tagged) {
        if (floor == parens_written) {
            try emitter.document.push(.{
                .text = .{ .source = .literal, .span = emitter.closing },
            });

            return;
        }
    }

    try emitter.document.push(.{ .if_broken = emitter.closing });
}

fn jsx_parenthesized(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    if (jsx_parenthesized_prefixed(emitter, cursor.position)) return true;
    if (jsx_parenthesized_suffixed(emitter, cursor.close)) return true;
    if (jsx_parenthesized_indexed(emitter, cursor)) return true;
    return jsx_parenthesized_sequenced(emitter, cursor);
}

fn jsx_parenthesized_indexed(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    const before = emit.back_of(emitter, cursor.position) orelse return false;
    const after = emit.ahead_of(emitter, cursor.close) orelse return false;

    if (!emitter.tokens[before].is_punctuation(.bracket_open)) return false;
    if (!emitter.tokens[after].is_punctuation(.bracket_close)) return false;
    return list.bracket_lookup(emitter, before);
}

fn jsx_parenthesized_prefixed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const before = join.coded_before(emitter, position) orelse return false;

    assert(before < position);

    return word_listed(&jsx_parenthesized_prefixes, emitter.tokens[before].text(emitter.source));
}

fn jsx_parenthesized_suffixed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);

    const after = jsx_coded_after(emitter, close) orelse return false;
    const token = emitter.tokens[after];
    const text = token.text(emitter.source);

    assert(after > close);

    if (word_listed(&jsx_parenthesized_suffixes, text)) return true;

    if (walk.eql(text, "<")) {
        if (!jsxing(emitter, after)) return true;
    }

    return token.kind == .string and std.mem.startsWith(u8, text, "`");
}

pub fn enclosed(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[step.previous].kind != .comment) return false;

    const code = jsx_coded_back(emitter, step.previous) orelse return false;
    if (!jsxing(emitter, code)) return false;
    if (jsxing(emitter, step.position)) return false;

    const text = emitter.tokens[step.position].text(emitter.source);
    return word_listed(&jsx_enclosed_suffixes, text) or std.mem.startsWith(u8, text, "`");
}

fn jsx_parenthesized_sequenced(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    const before = emit.back_of(emitter, cursor.position);
    const after = emit.ahead_of(emitter, cursor.close);

    const comma = jsx_parenthesized_commaed(emitter, before) or
        jsx_parenthesized_commaed(emitter, after);

    if (!comma) return false;
    if (emitter.depth == 0) return false;

    const enclosing = line.frame(emitter);
    if (!enclosing.kind.eql(.{ .punctuation = .paren_open })) return false;
    return !list.calling(emitter, enclosing.open);
}

fn jsx_parenthesized_commaed(emitter: *const Emitter, held: ?u32) bool {
    if (held) |unwrapped| assert(unwrapped < emitter.count);

    const position = held orelse return false;

    assert(position < emitter.count);

    return emitter.tokens[position].is_punctuation(.comma);
}

pub fn ended(emitter: *const Emitter, last: u32) bool {
    assert(last < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const stop = comments_code(emitter, last);

    if (emitter.tokens[stop].is_punctuation(.paren_close)) {
        const head = ended_parenthesized(emitter, stop) orelse return false;
        return ended_tagged(emitter, .{ .head = head, .stop = stop });
    }

    const head = ended_framed(emitter, stop) orelse return ended_at(emitter, stop);
    return ended_tagged(emitter, .{ .head = head, .stop = stop });
}

fn ended_parenthesized(emitter: *const Emitter, stop: u32) ?u32 {
    assert(stop < emitter.count);

    const open = emitter.brackets.open_of(stop) orelse return null;

    assert(open < stop);

    return emit.ahead_of(emitter, open);
}

fn ended_framed(emitter: *const Emitter, stop: u32) ?u32 {
    assert(emitter.jsxed <= core.jsx_depth_max);
    assert(stop < emitter.count);

    var index: u32 = 0;

    while (index < emitter.jsxed) {
        const tag = emitter.jsx[index];
        if (tag.close == stop) return tag.open;

        index += 1;
    }

    return null;
}

fn ended_tagged(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (!emit.roled(emitter, extent.head, brace.role_jsx)) return false;

    const end = span.jsx_body(emitter, extent.head) orelse return false;
    if (end == extent.stop) return true;

    const after = emit.ahead_of(emitter, end) orelse return false;

    assert(after > end);

    return after == extent.stop;
}

fn ended_at(emitter: *const Emitter, stop: u32) bool {
    assert(stop < emitter.count);

    if (!emit.roled(emitter, stop, brace.role_jsx_tag)) return false;

    const text = emitter.tokens[stop].text(emitter.source);
    const tagged = walk.eql(text, ">") or tags.is_self_close(text);
    if (!tagged) return false;

    var scan = stop;

    for (0..jsx_end_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;

        assert(held < scan);

        if (ended_at_opened(emitter, .{ .held = held, .stop = stop })) return true;

        scan = held;
    }

    return false;
}

fn ended_at_opened(emitter: *const Emitter, bounds: struct { held: u32, stop: u32 }) bool {
    assert(bounds.held < emitter.count);
    assert(bounds.stop < emitter.count);

    if (!emit.roled(emitter, bounds.held, brace.role_jsx)) return false;
    if (!walk.eql(emitter.tokens[bounds.held].text(emitter.source), "<")) return false;

    const end = span.jsx_body(emitter, bounds.held) orelse return false;
    return end == bounds.stop;
}

pub fn element_end(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[position].text(emitter.source), "<")) return null;

    const close = span.jsx_body(emitter, position) orelse return null;
    const text = emitter.source[emitter.tokens[position].offset..emitter.tokens[close].end()];
    if (std.mem.findScalar(u8, text, '\n') != null) return null;
    return close;
}

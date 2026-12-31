const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const line = @import("line.zig");
const tern = @import("tern.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const Emitter = core.Emitter;

pub fn wrapping_sequence_paren(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    if (!bind.sequence_spread(emitter, open)) return null;

    if (line.coding(emitter, close)) |after| {
        const token = emitter.tokens[after];
        const ends = token.is_punctuation(.semicolon) or token.kind == .block_end;
        if (!ends) return null;
    }

    return close;
}

pub fn commented_between(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.count);

    for (emitter.tokens[bounds.from..bounds.to]) |token| {
        if (token.kind == .comment) return true;
    }

    return false;
}

pub fn angle_line_start(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.line_first < emitter.count);

    return emitter.line_first;
}

pub fn sole_method_called(emitter: *const Emitter, start: u32) bool {
    assert(start < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = start;
    var dots: u32 = 0;

    for (0..core.type_scan_max) |_| {
        const token = emitter.tokens[scan];

        assert(scan >= start);

        if (token.is_punctuation(.paren_open)) return dots == 1;

        const worded = token.kind == .identifier or token.kind == .keyword;

        if (!worded) {
            if (emit.is_dot(emitter, scan)) {
                dots += 1;
            } else if (walk.eql(token.text(emitter.source), "::")) {} else {
                return false;
            }
        }

        scan = emit.ahead_of(emitter, scan) orelse return false;
    }

    return false;
}

pub fn capped_block_cap(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (wide.valued_brace(emitter, pair.open)) return 0;
    return null;
}

pub fn printed_indent(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    return wide.indent_of(emitter, position);
}

pub fn string_sole_argument(
    emitter: *const Emitter,
    bounds: struct { close: u32, lead: u32 },
) bool {
    assert(bounds.lead < bounds.close);
    assert(bounds.close < emitter.count);

    const next = emit.ahead_of(emitter, bounds.lead) orelse return false;
    if (next == bounds.close) return true;
    return false;
}

pub fn arm_guarded(emitter: *const Emitter, bounds: struct { arrow: u32, head: u32 }) bool {
    assert(bounds.head < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    const parted = emitter.line_first > bounds.head or
        body.parts_at(emitter, .{ .position = bounds.arrow, .previous = bounds.head });

    if (!parted) return false;

    var depth: u32 = 0;
    var scan = bounds.head;

    for (0..core.define_scan_max) |_| {
        if (scan >= bounds.arrow) return false;

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (walk.eql(emitter.tokens[scan].text(emitter.source), "if")) return true;
        } else {}

        scan = emit.ahead_of(emitter, scan) orelse return false;
    }

    return true;
}

pub fn sole_bracket(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = join.closing_of(emitter, open) orelse return null;
    var scan = emit.ahead_of(emitter, open) orelse return null;
    if (scan >= close) return null;

    for (0..core.type_scan_max) |_| {
        const token = emitter.tokens[scan];
        const bracketed = token.is_punctuation(.bracket_open) or token.is_punctuation(.paren_open);

        assert(scan > open);

        if (bracketed) {
            const inner_close = join.closing_of(emitter, scan);
            const matched = std.meta.eql(inner_close, emit.back_of(emitter, close));
            if (matched) return scan;
            return null;
        }

        if (!walk.eql(token.text(emitter.source), "&")) return null;

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

pub fn marked_callee(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!line.word_is(emitter, position, emitter.policy.callee_marks)) return false;

    const text = emitter.tokens[position].text(emitter.source);

    if (walk.eql(text, "!")) return line.nonnull_ended(emitter, position);
    if (!tern.optional(emitter, position)) return false;

    const name = emit.word_before(emitter, position) orelse return false;
    if (!wide.named(emitter, name)) return false;
    if (!walk.eql(text, "?")) return true;
    return tern.typed_frame(emitter);
}

const std = @import("std");
const assert = std.debug.assert;
const access = @import("access.zig");
const awaited = @import("awaited.zig");
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const headline = @import("headline.zig");
const join = @import("join.zig");
const jsx = @import("jsx.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const targets = @import("targets.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;

const Bracketing = struct {
    casted: ?u32,
    inlined: bool,
    membered: bool,
    newed: bool,
    simple: bool,
    slight: bool,
    unslight: bool,
};

const BracketStep = union(enum) {
    found: u32,
    missed,
    scan: u32,
};

const prefix_words_max: u32 = 32;
const head_words: [8][]const u8 = .{ "!", "-", "+", "~", "await", "typeof", "void", "delete" };

fn word_listed(words: []const []const u8, word: []const u8) bool {
    assert(words.len > 0);
    assert(word.len <= std.math.maxInt(u32));

    for (words) |listed| {
        if (walk.eql(listed, word)) return true;
    }

    return false;
}

fn property_returned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, position) orelse return false;
    return emitter.tokens[held].is_punctuation(.paren_close);
}

pub fn propertied(emitter: *const Emitter, position: u32) ?struct { u32, u32, u32 } {
    assert(position < emitter.count);

    if (!emitter.policy.assign_groups) return null;
    if (!list.spreads(emitter)) return null;

    assert(emitter.depth > 0);

    const frame = emitter.nest[emitter.depth - 1];
    if (frame.kind != .block_start) return null;
    if (frame.valued.end != 0) return null;
    if (!emitter.tokens[position].is_punctuation(.colon)) return null;
    if (emitter.typed) return null;
    if (frame.membered) return null;
    if (span.type_framed(emitter, frame.open)) return null;
    if (tern.ternary(emitter, position)) return null;
    if (propertied_tagged(emitter, position)) return null;

    if (comment_led(emitter, position)) {
        const end = value_end(emitter, .{ .close = frame.close, .position = position }) orelse
            return null;
        const bound = valued_bound(emitter, .{ .end = end, .position = position });

        return .{ position, value_shut(emitter, bound), end };
    }

    if (bind.slight_key(emitter, position)) {
        const paired = bind.paired_binary(emitter, position) or
            bind.paired_sequence(emitter, position) or
            propertied_prefixed(emitter, .{ .close = frame.close, .position = position }) or
            targets.valued(emitter, position);

        if (!paired) return null;
    }

    if (propertied_required(emitter, position)) return null;
    if (property_returned(emitter, position)) return null;
    if (emit.property_arrowed(emitter, frame, position)) return null;

    const end = value_end(emitter, .{ .close = frame.close, .position = position }) orelse
        return null;
    const bound = valued_bound(emitter, .{ .end = end, .position = position });

    return propertied_bound(emitter, .{ .bound = bound, .end = end, .position = position });
}

fn propertied_prefixed(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(emitter.policy.assign_groups);

    if (!emitter.policy.chain_simples) return false;

    const end = value_end(emitter, cursor) orelse return false;
    const bound = valued_bound(emitter, .{ .end = end, .position = cursor.position });
    const first = emitter.brackets.code_after(cursor.position) orelse return false;
    var head = first;

    for (0..prefix_words_max) |_| {
        const text = emitter.tokens[head].text(emitter.source);
        const prefixed = word_listed(&head_words, text) or walk.eql(text, "yield");
        if (!prefixed) break;

        head = emitter.brackets.code_after(head) orelse return false;
    }

    if (head == first) return false;
    if (head >= bound) return false;

    const stop = link.chain_stop(emitter, head) orelse return false;
    if (stop <= head) return false;
    if (!chain_whole(emitter, .{ .bound = bound, .head = head })) return false;
    if (bind.value_cast_word(
        emitter,
        .{ .bound = bound, .position = cursor.position },
    ) != null) return false;
    return access.member_slight(emitter, .{ .head = head, .stop = stop });
}

fn propertied_tagged(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.policy.assign_groups);

    const start = line.coding(emitter, position) orelse return false;
    const head = jsx.operand_head(emitter, start);

    return jsx.wrapped(emitter, head) != null;
}

fn propertied_required(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.policy.assign_groups);

    if (!own.required_value(emitter, position)) return false;

    const head = emit.ahead_of(emitter, position) orelse return false;
    return !body.parts_at(emitter, .{ .position = head, .previous = position });
}

fn propertied_bound(
    emitter: *const Emitter,
    bounds: struct { bound: u32, end: u32, position: u32 },
) ?struct { u32, u32, u32 } {
    assert(bounds.position < emitter.count);
    assert(emitter.policy.assign_groups);
    assert(bounds.bound <= emitter.count);
    assert(bounds.end <= emitter.count);

    if (targets.valued(emitter, bounds.position)) {
        return .{ bounds.position, value_shut(emitter, bounds.bound), bounds.end };
    }

    if (awaited.fit(emitter, .{ .end = bounds.bound, .equals = bounds.position })) |fit| {
        if (fit == .joined) return null;
        return .{ bounds.position, value_shut(emitter, bounds.bound), bounds.end };
    }

    if (property_flat(emitter, .{ .bound = bounds.bound, .position = bounds.position })) |fluid| {
        if (!fluid) return null;

        const commented = comment_ended(emitter, bounds.position);
        const shut = if (commented) value_shut(emitter, bounds.bound) else bounds.position;

        return .{ bounds.position, shut, bounds.end };
    }

    if (propertied_headline(emitter, bounds.position)) |fit| {
        if (fit == .joined) return null;
        return .{ bounds.position, value_shut(emitter, bounds.bound), bounds.end };
    }

    if (propertied_dot(emitter, .{ .bound = bounds.bound, .position = bounds.position })) |dot| {
        return chain_property(emitter, .{ .dot = dot, .position = bounds.position });
    }

    if (link.member_held(emitter, .{ .bound = bounds.bound, .colon = bounds.position })) {
        return .{ bounds.position, value_shut(emitter, bounds.bound), bounds.end };
    }

    const close =
        property_bracket(emitter, .{ .bound = bounds.bound, .position = bounds.position });

    if (own.valued_arrow(
        emitter,
        .{ .end = bounds.bound, .position = bounds.position },
    )) |arrow| return .{ bounds.position, arrow, bounds.end };
    if (bind.paired_fluid(
        emitter,
        bounds.position,
    )) return .{ bounds.position, bounds.position, bounds.end };

    if (bind.paired_binary(emitter, bounds.position)) {
        return .{ bounds.position, value_shut(emitter, bounds.bound), bounds.end };
    }

    return .{ bounds.position, close orelse value_shut(emitter, bounds.bound), bounds.end };
}

fn propertied_headline(emitter: *const Emitter, colon: u32) ?headline.Fit {
    assert(colon < emitter.count);
    assert(emitter.policy.assign_groups);

    const found = headline.fit(emitter, colon) orelse return null;
    if (bind.paired_binary(emitter, colon)) return null;
    return found;
}

fn propertied_dot(emitter: *const Emitter, bounds: struct { bound: u32, position: u32 }) ?u32 {
    assert(bounds.position < emitter.count);
    assert(emitter.policy.assign_groups);

    const head = emit.ahead_of(emitter, bounds.position) orelse return null;
    if (head >= bounds.bound) return null;
    if (!chain_whole(emitter, .{ .bound = bounds.bound, .head = head })) return null;

    if (emitter.policy.chain_simples) {
        if (property_bracket_slight(
            emitter,
            .{ .bound = bounds.bound, .position = bounds.position },
        ) orelse false) return null;
    }

    return span.chain_valued(emitter, head);
}

fn property_bracket(emitter: *const Emitter, bounds: struct { bound: u32, position: u32 }) ?u32 {
    assert(bounds.position < emitter.count);
    assert(bounds.bound <= emitter.count);

    const head = emit.ahead_of(emitter, bounds.position);

    const slight = property_bracket_slight(
        emitter,
        .{ .bound = bounds.bound, .position = bounds.position },
    );

    const bracketing: Bracketing = .{
        .casted = bind.value_cast_word(
            emitter,
            .{ .bound = bounds.bound, .position = bounds.position },
        ),
        .inlined = property_bracket_inlined(emitter, head, bounds.bound),
        .membered = property_bracket_membered(emitter, head, bounds.bound),
        .newed = property_bracket_newed(emitter, head),
        .simple = property_bracket_simple(
            emitter,
            .{ .bound = bounds.bound, .position = bounds.position },
        ),
        .slight = slight orelse false,
        .unslight = !(slight orelse true),
    };

    var scan = bounds.position + 1;

    while (scan < bounds.bound) {
        assert(scan < emitter.count);

        switch (property_bracket_step(
            emitter,
            .{ .position = bounds.position, .scan = scan },
            &bracketing,
        )) {
            .found => |held| return held,
            .missed => return null,
            .scan => |held| {
                assert(held > scan);

                scan = held;
            },
        }
    }

    return null;
}

fn property_bracket_inlined(emitter: *const Emitter, head: ?u32, bound: u32) bool {
    assert(bound <= emitter.count);
    assert(emitter.policy.assign_groups);
    if (head) |held| assert(held < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    const start = head orelse return false;
    if (start >= bound) return false;

    const stop = emitter.brackets.code_before(bound) orelse return false;
    if (stop <= start) return false;
    if (!own.valued_binary(emitter, .{ .head = start, .stop = stop })) return false;
    return call.binary_inline_pair(emitter, .{ .head = start, .stop = stop });
}

fn property_bracket_membered(emitter: *const Emitter, head: ?u32, bound: u32) bool {
    assert(bound <= emitter.count);
    assert(emitter.policy.assign_groups);
    if (head) |held| assert(held < emitter.count);

    const start = head orelse return false;
    if (start >= bound) return false;
    return link.member_call_chain(emitter, start);
}

fn property_bracket_newed(emitter: *const Emitter, head: ?u32) bool {
    assert(emitter.policy.assign_groups);
    assert(emitter.count == emitter.tokens.len);
    if (head) |held| assert(held < emitter.count);

    const start = head orelse return false;
    return walk.eql(emitter.tokens[start].text(emitter.source), "new");
}

fn property_bracket_simple(
    emitter: *const Emitter,
    bounds: struct { bound: u32, position: u32 },
) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.bound <= emitter.count);

    const head = head_of(emitter, .{ .bound = bounds.bound, .position = bounds.position }) orelse
        return false;
    if (emitter.tokens[head].kind == .identifier) return true;
    return walk.eql(emitter.tokens[head].text(emitter.source), "this");
}

fn property_bracket_slight(
    emitter: *const Emitter,
    bounds: struct { bound: u32, position: u32 },
) ?bool {
    assert(bounds.position < emitter.count);
    assert(bounds.bound <= emitter.count);

    const head = head_of(emitter, .{ .bound = bounds.bound, .position = bounds.position }) orelse
        return null;

    const named = emitter.tokens[head].kind == .identifier or
        walk.eql(emitter.tokens[head].text(emitter.source), "this");

    if (!named) return null;
    if (!chain_whole(emitter, .{ .bound = bounds.bound, .head = head })) return null;

    const stop = link.chain_stop(emitter, head) orelse return null;
    if (stop >= bounds.bound) return null;
    return access.member_slight(emitter, .{ .head = head, .stop = stop });
}

fn property_bracket_step(
    emitter: *const Emitter,
    bounds: struct { position: u32, scan: u32 },
    bracketing: *const Bracketing,
) BracketStep {
    assert(bounds.position < bounds.scan);
    assert(bounds.scan < emitter.count);

    const token = emitter.tokens[bounds.scan];
    if (token.kind == .newline) return .{ .scan = bounds.scan + 1 };
    if (token.length == 0) return .{ .scan = bounds.scan + 1 };
    if (bind.lined_tag(
        emitter,
        .{ .position = bounds.position, .scan = bounds.scan },
    )) |tag| return .{ .found = tag };
    if (property_bracket_body(emitter, bounds.scan)) |held| return .{ .scan = held + 1 };

    if (bracketing.inlined) {
        if (property_bracket_member(emitter, bounds.scan)) {
            const held = emit.back_of(emitter, bounds.scan) orelse return .missed;
            return .{ .found = held };
        }
    }

    if (bracketing.casted) |word| {
        if (bounds.scan < word) {
            if (property_bracket_member(emitter, bounds.scan)) {
                const held = emit.back_of(emitter, bounds.scan) orelse return .missed;
                return .{ .found = held };
            }
        } else {
            if (bind.cast_stops(
                emitter,
                .{ .scan = bounds.scan, .word = word },
            )) return .{ .found = bounds.scan };
            if (property_bracket_typed(emitter, bounds.scan)) return .{ .found = bounds.scan };
            if (!walk.is_open(token.kind)) return .{ .scan = bounds.scan + 1 };

            const held = join.closing_of(emitter, bounds.scan) orelse
                return .{ .scan = bounds.scan + 1 };
            return .{ .scan = held + 1 };
        }
    }

    if (property_bracket_angled(emitter, bounds.scan, bracketing.unslight)) |step| return step;
    if (property_bracket_cast(emitter, bounds.scan)) |step| return step;
    if (property_bracket_class(emitter, bounds.scan)) return .{ .found = bounds.scan };
    if (walk.is_open(token.kind)) return property_bracket_open(emitter, bounds.scan, bracketing);
    return .{ .scan = bounds.scan + 1 };
}

fn property_bracket_body(emitter: *const Emitter, scan: u32) ?u32 {
    assert(scan < emitter.count);
    assert(emitter.policy.assign_groups);

    if (tmpl.template_body(emitter, scan)) |held| return held;
    if (span.jsx_body(emitter, scan)) |held| return held;
    return own.parenthesized(emitter, scan);
}

fn property_bracket_typed(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.policy.assign_groups);

    const token = emitter.tokens[scan];
    const listed = token.kind == .block_start or token.is_punctuation(.bracket_open);
    if (!listed) return false;
    if (emit.ahead_of(emitter, scan) == join.closing_of(emitter, scan)) return false;

    const word = emit.back_of(emitter, scan) orelse return false;
    return line.word_is(emitter, word, &.{ "&", "as", "satisfies" });
}

fn property_bracket_member(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.policy.assign_groups);

    if (!emit.is_dot(emitter, scan)) return false;
    return link.member_grouped(emitter, scan);
}

fn property_bracket_angled(emitter: *const Emitter, scan: u32, unslight: bool) ?BracketStep {
    assert(scan < emitter.count);
    assert(emitter.policy.assign_groups);

    if (!join.angle_generic(emitter, scan)) return null;

    const ends = join.angle_close(emitter, scan) orelse return null;

    if (emit.ahead_of(emitter, scan)) |head| {
        if (head < ends) {
            if (join.angle_complex(
                emitter,
                .{ .close = ends, .first = head },
            )) return .{ .found = scan };

            if (unslight) {
                if (!join.angle_hugged(
                    emitter,
                    .{ .close = ends, .head = head },
                )) return .{ .found = scan };
            }
        }
    }

    return .{ .scan = ends + 1 };
}

fn property_bracket_cast(emitter: *const Emitter, scan: u32) ?BracketStep {
    assert(scan < emitter.count);
    assert(emitter.policy.assign_groups);

    if (!walk.eql(emitter.tokens[scan].text(emitter.source), "<")) return null;

    const ends = join.angle_close(emitter, scan) orelse return null;
    if (wrap.cast_open(emitter, ends) != scan) return null;
    if (wrap.cast_literal(emitter, scan)) return .{ .found = scan };
    if (wrap.cast_wrapped(emitter, ends) != null) return .{ .found = ends };
    return .{ .scan = ends + 1 };
}

fn property_bracket_class(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.policy.assign_groups);

    if (!line.word_is(emitter, scan, emitter.policy.declaration_words)) return false;

    const held = emit.word_previous(emitter, scan) orelse return false;
    return line.word_is(emitter, held, emitter.policy.construct_words);
}

fn property_bracket_open(
    emitter: *const Emitter,
    scan: u32,
    bracketing: *const Bracketing,
) BracketStep {
    assert(scan < emitter.count);
    assert(walk.is_open(emitter.tokens[scan].kind));

    const held = join.closing_of(emitter, scan) orelse return .missed;

    if (unite.arrow_valued(emitter, scan)) return .{ .found = scan };

    const emptied = property_bracket_emptied(emitter, .{ .held = held, .scan = scan });

    const passed = if (bracketing.casted == null)
        property_bracket_passed(emitter, .{ .held = held, .scan = scan }, bracketing, emptied)
    else
        emptied or bind.numeric_lookup(emitter, .{ .close = held, .open = scan });

    if (!passed) return .{ .found = scan };
    return .{ .scan = held + 1 };
}

fn property_bracket_emptied(emitter: *const Emitter, bounds: struct { held: u32, scan: u32 }) bool {
    assert(bounds.scan < bounds.held);
    assert(bounds.held < emitter.count);

    if (!list.calling(emitter, bounds.scan)) return false;
    if (emit.ahead_of(emitter, bounds.scan) != bounds.held) return false;

    const after = emit.ahead_of(emitter, bounds.held) orelse return true;
    return !emit.is_dot(emitter, after);
}

fn property_bracket_passed(
    emitter: *const Emitter,
    bounds: struct { held: u32, scan: u32 },
    bracketing: *const Bracketing,
    emptied: bool,
) bool {
    assert(bounds.scan < bounds.held);
    assert(bracketing.casted == null);

    if (emptied) return true;

    if (emitter.policy.chain_simples) {
        if (bracketing.slight) return true;

        const after = emit.ahead_of(emitter, bounds.held) orelse return true;
        if (span.wrapping_operator(emitter, after)) return false;
    }

    const plain = !bracketing.membered and !bracketing.newed and !bracketing.unslight;
    const plain_simple = plain and bracketing.simple;

    if (plain_simple) {
        if (list.slight(emitter, .{ .close = bounds.held, .position = bounds.scan })) return true;
    }

    if (bracketing.unslight) return false;
    return list.bracket_poorly(emitter, bounds.scan);
}

pub fn chain_key_parted(
    emitter: *const Emitter,
    bounds: struct { from: u32, head: u32, level: u32 },
) ?u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.from <= bounds.head);

    if (emitter.depth == 0) return null;
    assert(bounds.level < std.math.maxInt(u32));

    const colon = emit.back_of(emitter, bounds.head) orelse return null;
    const valued = emitter.nest[emitter.depth - 1].valued;
    if (valued.keyed != colon) return null;
    if (valued.shut <= bounds.head) return null;
    if (!bind.paired_binary(emitter, colon)) return null;

    const last = emit.back_of(emitter, valued.shut) orelse return null;

    const width = bounds.level * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = bounds.from, .to = last }) + 1;

    if (width > emitter.options.line_width) {
        assert(bounds.level + 1 < std.math.maxInt(u32));

        return bounds.level + 1;
    }

    return null;
}

fn chain_property(
    emitter: *const Emitter,
    bounds: struct { dot: u32, position: u32 },
) ?struct { u32, u32, u32 } {
    assert(bounds.position < bounds.dot);
    assert(bounds.dot < emitter.count);

    const word = emit.word_before(emitter, bounds.dot) orelse return null;
    const held = split.coded_at(emitter, word) orelse return null;

    assert(held <= word);

    const lookup = if (emitter.brackets.open_of(held)) |open|
        list.bracket_lookup(emitter, open)
    else
        false;

    const called = emitter.tokens[held].is_punctuation(.paren_close) or
        (emitter.tokens[held].is_punctuation(.bracket_close) and lookup);

    const shut = if (called) emitter.brackets.open_of(held) orelse held else held;
    const headed = own.literal_headed(
        emitter,
        .{ .dot = bounds.dot, .position = bounds.position },
    ) orelse shut;

    return .{ bounds.position, headed, bounds.dot };
}

fn property_flat(emitter: *const Emitter, bounds: struct { bound: u32, position: u32 }) ?bool {
    assert(bounds.position < bounds.bound);
    assert(bounds.bound <= emitter.count);

    if (bind.lone_value(emitter, .{ .end = bounds.bound, .position = bounds.position })) {
        if (!key_breaks(emitter, bounds.position)) return false;
    }

    if (own.valued_flat(emitter, .{ .colon = bounds.position, .end = bounds.bound })) return true;
    return null;
}

pub fn key_restored(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.tokens[position].is_punctuation(.bracket_close)) return;
    if (emitter.closed.open >= position) return;
    if (emitter.indent <= emitter.closed.inset) return;

    const held = emit.ahead_of(emitter, position) orelse return;

    assert(held > position);

    if (!emitter.tokens[held].is_punctuation(.colon)) return;

    try line.level(emitter, emitter.closed.inset);
}

pub fn key_breaks(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = emit.back_of(emitter, colon) orelse return false;
    if (!emitter.tokens[close].is_punctuation(.bracket_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    var depth: u32 = 0;
    var dotted: ?u32 = null;
    var scan = open + 1;

    while (scan < close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (brace.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (emit.is_dot(emitter, scan)) dotted = scan;
        } else {}
    }

    const dot = dotted orelse return false;
    const first = emit.ahead_of(emitter, open) orelse return true;
    if (emit.ahead_of(emitter, first) != dot) return true;
    return emitter.tokens[first].kind != .identifier;
}

fn comment_ended(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    const comment = emit.ahead_of(emitter, colon) orelse return false;
    if (emitter.tokens[comment].kind != .comment) return false;

    const held = emit.ahead_of(emitter, comment) orelse return false;
    return body.parts_at(emitter, .{ .position = held, .previous = comment });
}

fn comment_led(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const comment = emit.ahead_of(emitter, colon) orelse return false;
    if (emitter.tokens[comment].kind != .comment) return false;
    if (!body.parts_at(emitter, .{ .position = comment, .previous = colon })) return false;

    const held = emit.ahead_of(emitter, comment) orelse return false;
    return body.parts_at(emitter, .{ .position = held, .previous = comment });
}

fn chain_whole(emitter: *const Emitter, bounds: struct { bound: u32, head: u32 }) bool {
    assert(bounds.head < bounds.bound);
    assert(bounds.bound <= emitter.count);

    const stop = link.chain_stop(emitter, bounds.head) orelse return true;
    const next = emit.ahead_of(emitter, stop) orelse return true;
    if (next >= bounds.bound) return true;

    const kind = emitter.tokens[next].kind;
    if (kind == .comment) return true;
    if (kind.eql(.{ .punctuation = .comma })) return true;
    return kind.eql(.{ .punctuation = .semicolon });
}

fn value_shut(emitter: *const Emitter, bound: u32) u32 {
    assert(bound < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const last = emit.word_before(emitter, bound) orelse return bound;

    const standing = emitter.tokens[bound].kind == .comment and
        std.mem.startsWith(u8, emitter.tokens[bound].text(emitter.source), "//") and
        body.parts_at(emitter, .{ .position = bound, .previous = last });

    if (standing) return last;
    return bound;
}

pub fn head_of(emitter: *const Emitter, bounds: struct { bound: u32, position: u32 }) ?u32 {
    assert(bounds.position < bounds.bound);
    assert(bounds.bound <= emitter.count);

    var head = emit.ahead_of(emitter, bounds.position) orelse return null;

    while (head < bounds.bound) {
        if (!word_listed(&head_words, emitter.tokens[head].text(emitter.source))) break;

        head = emit.ahead_of(emitter, head) orelse return null;
    }

    if (head >= bounds.bound) return null;
    return head;
}

pub fn valued_bound(emitter: *const Emitter, bounds: struct { end: u32, position: u32 }) u32 {
    assert(bounds.position < bounds.end);
    assert(bounds.end <= emitter.count);

    var bound = bounds.end;

    while (bound > bounds.position + 1) {
        const above = emit.word_before(emitter, bound) orelse break;
        if (emitter.tokens[above].kind != .comment) break;

        bound = above;
    }

    return bound;
}

fn value_end(emitter: *const Emitter, cursor: core.Cursor) ?u32 {
    assert(cursor.position < cursor.close);
    assert(cursor.close <= emitter.count);

    const end = ended(emitter, cursor) orelse return null;
    if (end != cursor.close) return end;
    return value_end_commented(emitter, cursor);
}

fn value_end_commented(emitter: *const Emitter, cursor: core.Cursor) u32 {
    assert(cursor.position < cursor.close);
    assert(cursor.close <= emitter.count);

    if (cursor.close == emitter.count) return cursor.close;

    var last = emit.back_of(emitter, cursor.close) orelse return cursor.close;

    for (0..cursor.close) |_| {
        if (emitter.tokens[last].kind != .comment) break;

        last = emit.back_of(emitter, last) orelse return cursor.close;
    }

    const first = emit.ahead_of(emitter, last) orelse return cursor.close;

    if (last <= cursor.position) return cursor.close;
    if (first == cursor.close) return cursor.close;
    if (!body.parts_at(emitter, .{ .position = first, .previous = last })) return cursor.close;

    assert(emitter.tokens[first].kind == .comment);
    assert(first < cursor.close);

    return first;
}

pub fn ended(emitter: *const Emitter, cursor: core.Cursor) ?u32 {
    assert(cursor.position < cursor.close);
    assert(cursor.close <= emitter.count);

    var depth: u32 = 0;
    var scan = cursor.position + 1;

    while (scan < cursor.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const kind = token.kind;
        const opens = brace.is_open(kind) or brace.substituting(emitter.source, token);

        if (opens) {
            depth += 1;
        } else if (brace.is_close(kind)) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            const separated = kind.eql(.{ .punctuation = .comma }) or
                kind.eql(.{ .punctuation = .semicolon });

            if (separated) {
                if (emitter.brackets.angles_at(scan) <= emitter.brackets.angles_at(
                    cursor.position,
                )) {
                    const after = emit.ahead_of(emitter, scan);
                    return if (after == cursor.close) cursor.close else scan;
                }
            }
        } else {}
    }

    if (scan == cursor.close) return cursor.close;
    return null;
}

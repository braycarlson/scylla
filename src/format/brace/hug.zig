const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const core = @import("emitter.zig");
const curry = @import("curry.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;
const Callee = struct { from: u32, level: u32, open: u32 };
const Seat = struct { from: u32, level: u32 };
const head_scan_max: u32 = 32;
const tag_open_columns: u32 = 2;
const cast_type_joints: []const []const u8 = &.{ "&", "?", "|" };
const cast_type_words: []const []const u8 = &.{ "keyof", "readonly", "unique" };

const type_leads: []const []const u8 = &.{
    "&",
    "=>",
    "?",
    "extends",
    "is",
    "keyof",
    "readonly",
    "|",
};

pub fn argument(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return null;
    if (pair.close <= pair.open) return null;

    var heads: [span.argument_head_max]u32 = @splat(0);
    const found = span.spread_heads(emitter, pair, &heads);
    if (found == 0) return null;

    if (found == 2) {
        if (call.hugged_first(
            emitter,
            .{ .close = pair.close, .open = pair.open, .position = heads[0] + 1 },
        )) return heads[0];
    }

    const tail = heads[found - 1];
    if (!span.spread_hugged(emitter, .{ .close = pair.close, .head = tail })) return null;

    if (found > 1) {
        if (tail_concise(
            emitter,
            .{ .before = heads[found - 2], .close = pair.close, .tail = tail },
        )) return null;
    }

    return tail_fitted(emitter, .{ .close = pair.close, .open = pair.open, .tail = tail });
}

fn body_grouped(emitter: *const Emitter, bounds: struct { close: u32, start: u32 }) bool {
    assert(bounds.close < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(bounds.start < emitter.count);

    var depth: u32 = 0;
    var called = false;
    var named = true;
    var scan = bounds.start;

    while (scan < bounds.close) {
        const token = emitter.tokens[scan];
        const kind = token.kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            if (depth == 0) {
                if (kind.eql(.{ .punctuation = .paren_open })) called = true;
            }

            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            const text = token.text(emitter.source);

            if (walk.eql(text, "?")) {
                if (!tern.optional(emitter, scan)) return true;
            }

            if (walk.eql(text, ",")) break;

            named = named and body_grouped_named(emitter, scan);
        } else {}

        scan += 1;
    }

    return called and named;
}

fn body_grouped_named(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    if (token.kind == .identifier) return true;
    if (token.kind == .comment) return split.unsourced(emitter);
    if (body_worded(token.text(emitter.source))) return true;
    return emit.is_dot(emitter, scan);
}

fn body_worded(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (walk.eql(text, "!")) return true;
    if (walk.eql(text, "super")) return true;
    return walk.eql(text, "this");
}

fn callee_crossed(emitter: *const Emitter, at: Callee, pair: core.Pair) ?Seat {
    assert(pair.open < at.from);
    assert(pair.close < at.open);

    if (pair.close < at.from) return null;

    const led = emitter.tokens[at.from].kind;
    if (walk.is_close(led)) return null;
    if (led == .block_end) return null;

    const framed = lead.spread_levels(emitter) + lead.chain_levels(emitter);
    const level = if (join.line_lead(emitter, pair.open)) |found| found[1] + framed else at.level;
    const seated: Callee = .{ .from = at.from, .level = level, .open = at.open };
    if (bind.sequence_spread(emitter, pair.open)) return callee_sequenced(emitter, seated, pair);
    return .{ .from = pair.close, .level = level };
}

fn callee_end(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const after = emit.ahead_of(emitter, pair.close) orelse return null;
    if (emitter.tokens[after].is_punctuation(.paren_open)) return after;
    if (!emit.is_dot(emitter, after)) return null;
    if (!element_led(emitter, pair.open)) return null;

    const name = emit.ahead_of(emitter, after) orelse return null;
    const outer = emit.ahead_of(emitter, name) orelse return null;
    const open = emitter.brackets.open_of(outer) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;
    if (bind.sequence_spread(emitter, open)) return pair.close;
    return null;
}

pub fn callee_flat(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.depth == 0) return false;

    const open = emitter.nest[emitter.depth - 1].open;
    const close = emit.ahead_of(emitter, extent.stop) orelse return false;
    if (open < emitter.line_first) return false;
    if (emit.back_of(emitter, extent.head) != open) return false;
    if (emitter.brackets.open_of(close) != open) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const end = callee_end(emitter, .{ .close = close, .open = open }) orelse return false;
    const led, const level = lead.spread_within(
        emitter,
        .{ .depth = emitter.depth - 1, .position = open },
    ) orelse .{ emitter.line_first, emitter.printed };

    const from = if (element_led(emitter, open)) open else led;
    return !callee_overflows(emitter, .{ .from = from, .level = level, .open = end });
}

fn callee_overflows(emitter: *const Emitter, at: Callee) bool {
    assert(at.from <= at.open);
    assert(at.open < emitter.count);

    const room = emitter.options.line_width -| at.level * emitter.options.indent_width;
    return span.printed_over(emitter, .{ .from = at.from, .to = at.open }, room);
}

fn callee_sequenced(emitter: *const Emitter, at: Callee, pair: core.Pair) Seat {
    assert(pair.open < pair.close);
    assert(pair.close < at.open);

    const element = element_last(emitter, pair);
    const start = @max(at.from, element);
    const tail = emit.back_of(emitter, pair.close) orelse start;
    const dot = emit.back_of(emitter, tail) orelse start;
    const membered = dot > element and emit.is_dot(emitter, dot);
    const object = if (membered) emit.back_of(emitter, dot) orelse start else tail;
    const opened = emitter.brackets.open_of(object);

    if (opened) |held| {
        if (held < at.from) return .{ .from = object, .level = at.level };
    }

    const seat: Seat = .{ .from = start, .level = at.level };
    const whole: Callee = .{ .from = start, .level = at.level, .open = at.open };
    if (object < start) return seat;
    if (!callee_overflows(emitter, whole)) return seat;

    const parted = !membered or callee_overflows(
        emitter,
        .{ .from = start, .level = at.level, .open = object },
    );
    if (!parted) return .{ .from = dot, .level = at.level + 1 };
    return .{ .from = if (opened == null) start else object, .level = at.level };
}

fn element_led(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, open) orelse return false;
    return emitter.tokens[before].is_punctuation(.comma);
}

fn element_last(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var scan = pair.close;

    for (pair.open..pair.close) |_| {
        const held = emit.back_of(emitter, scan) orelse break;
        if (held <= pair.open) break;
        if (emitter.tokens[held].is_punctuation(.comma)) break;

        scan = emitter.brackets.open_of(held) orelse held;
    }

    assert(scan > pair.open);

    return scan;
}

pub fn function_parted(emitter: *const Emitter, pair: core.Pair, tail: u32) ?u32 {
    assert(pair.open < tail);
    assert(tail < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.body_owns) return null;
    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return null;
    if (!list.calling(emitter, pair.open)) return null;

    const head = function_word(emitter, .{ .close = pair.close, .open = tail }) orelse return null;
    const end = call.argument_end(emitter, .{ .close = pair.close, .from = tail });
    if (emitter.tokens[emit.back_of(emitter, end) orelse return null].kind == .comment) return null;

    var scan = emitter.brackets.code_after(head) orelse return null;

    if (walk.eql(emitter.tokens[scan].text(emitter.source), "*")) {
        scan = emitter.brackets.code_after(scan) orelse return null;
    }

    if (emitter.tokens[scan].kind != .punctuation) {
        scan = emitter.brackets.code_after(scan) orelse return null;
    }

    var generics: ?u32 = null;

    if (walk.eql(emitter.tokens[scan].text(emitter.source), "<")) {
        const angle = join.angle_close(emitter, scan) orelse return null;
        if (function_generics_listed(emitter, .{ .close = angle, .open = scan })) generics = scan;

        scan = emitter.brackets.code_after(angle) orelse return null;
    }

    if (!emitter.tokens[scan].is_punctuation(.paren_open)) return null;

    const shut = join.closing_of(emitter, scan) orelse return null;
    const parameters: core.Pair = .{ .close = shut, .open = scan };
    if (function_parameters_part(
        emitter,
        .{ .close = pair.close, .end = end, .open = pair.open, .tail = tail },
        parameters,
    )) return generics orelse scan;

    if (function_parameters_lined(emitter, parameters)) return null;
    return generics orelse function_return_parted(emitter, shut);
}

fn function_parameters_part(
    emitter: *const Emitter,
    argued: struct { close: u32, end: u32, open: u32, tail: u32 },
    parameters: core.Pair,
) bool {
    assert(argued.open < argued.tail);
    assert(argued.end <= argued.close);
    assert(parameters.open < parameters.close);

    if (emitter.brackets.code_after(parameters.open) == parameters.close) return false;
    if (emitter.brackets.code_before(argued.tail) != argued.open) return false;

    const end = argued.end;
    const after = if (end < argued.close) emitter.brackets.code_after(end) else end;
    if (after != argued.close) return true;
    return !function_parameters_simple(emitter, parameters);
}

fn function_parameters_lined(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    for (emitter.tokens[pair.open..pair.close]) |token| {
        if (token.kind != .comment) continue;
        if (std.mem.startsWith(u8, token.text(emitter.source), "//")) return true;
    }

    return false;
}

pub fn function_hugged(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var index = emitter.depth;

    while (index > 0) {
        index -= 1;

        const frame = &emitter.nest[index];
        if (frame.open > open) continue;
        if (frame.open < open) return null;
        if (frame.hugged == 0) return null;

        return function_parted(
            emitter,
            .{ .close = frame.close, .open = frame.open },
            frame.hugged,
        );
    }

    return null;
}

fn function_generics_listed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    for (emitter.tokens[pair.open..pair.close]) |token| {
        if (token.is_punctuation(.comma)) return true;
    }

    return false;
}

fn function_return_parted(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.tokens[close].is_punctuation(.paren_close));

    const colon = emitter.brackets.code_after(close) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;

    var found: ?u32 = null;
    var start = colon;
    var scan = colon + 1;

    while (scan < emitter.count) {
        const token = emitter.tokens[scan];
        const skipped = token.kind == .newline or token.kind == .comment;

        if (skipped) {
            scan += 1;

            continue;
        }

        if (starts_a_body(emitter, scan)) return found;

        if (line.word_is(emitter, scan, &.{"|"})) {
            const held = found orelse return start;
            return if (held < start) held else start;
        }

        if (line.word_is(emitter, scan, &.{ "&", "?" })) return null;
        if (line.word_is(emitter, scan, &.{"=>"})) start = scan;

        const angle = walk.eql(token.text(emitter.source), "<");
        const opens = token.opens_a_group() or token.kind == .block_start;
        const shut = if (angle)
            join.angle_close(emitter, scan)
        else if (opens)
            join.closing_of(emitter, scan)
        else
            null;

        if (shut) |held| {
            if (emitter.brackets.code_after(scan) != held) found = found orelse scan;

            scan = held;
        }

        scan += 1;
    }

    return found;
}

fn function_word(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const text = emitter.tokens[pair.open].text(emitter.source);
    if (walk.eql(text, "function")) return pair.open;
    if (!walk.eql(text, "async")) return null;

    const next = emitter.brackets.code_after(pair.open) orelse return null;
    if (next >= pair.close) return null;
    if (walk.eql(emitter.tokens[next].text(emitter.source), "function")) return next;
    return null;
}

fn function_parameters_simple(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    for (pair.open + 1..pair.close) |index| {
        const token = emitter.tokens[index];

        const plain = switch (token.kind) {
            .comment, .identifier, .keyword, .newline => true,
            else => token.is_punctuation(.comma),
        };

        if (plain) continue;
        if (!walk.eql(token.text(emitter.source), "?")) return false;
    }

    return true;
}

pub fn starts_a_body(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[position].kind != .block_start) return false;

    const before = emitter.brackets.code_before(position) orelse return true;
    if (emitter.tokens[before].is_punctuation(.colon)) return false;
    return !line.word_is(emitter, before, type_leads);
}

fn head_broken(emitter: *const Emitter, at: Callee) ?Seat {
    assert(at.open < emitter.count);
    assert(emitter.tokens[at.open].is_punctuation(.paren_open));
    assert(at.from < emitter.count);
    assert(at.level < std.math.maxInt(u32));

    var scan = emit.back_of(emitter, at.open) orelse return null;

    for (0..head_scan_max) |_| {
        const token = emitter.tokens[scan];

        if (walk.is_close(token.kind)) {
            const head = emitter.brackets.open_of(scan) orelse return null;
            const pair: core.Pair = .{ .close = scan, .open = head };
            if (head < at.from) return callee_crossed(emitter, at, pair);
            if (!callee_overflows(emitter, at)) return null;
            if (bind.sequence_spread(emitter, head)) return callee_sequenced(emitter, at, pair);
            return .{ .from = scan, .level = at.level };
        }

        if (token.kind != .identifier) {
            if (!emit.is_dot(emitter, scan)) return null;
        }

        scan = emit.back_of(emitter, scan) orelse return null;
    }

    return null;
}

fn headline(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) u32 {
    assert(bounds.head < bounds.close);
    assert(bounds.close < emitter.count);

    if (emitter.tokens[bounds.head].is_punctuation(.bracket_open)) return bounds.head;
    if (walk.eql(emitter.tokens[bounds.head].text(emitter.source), "<")) return bounds.head;

    const chained = headline_chain(emitter, .{ .close = bounds.close, .head = bounds.head });
    if (chained) |held| return held;

    const casted = headline_casted(emitter, bounds.head);
    var close = bounds.close;
    var depth: u32 = 0;
    var scan = bounds.head;

    if (casted) |pair| {
        close = pair.close;
        scan = pair.open + 1;
    }

    while (scan < close) {
        const kind = emitter.tokens[scan].kind;

        if (kind == .block_start) {
            if (depth == 0) return scan;
        }

        if (depth == 0) {
            const held = headline_arrow(emitter, .{ .close = close, .scan = scan });

            if (held) |arrow| {
                if (casted == null) return arrow;
                if (headline_casted_body(emitter, .{ .from = arrow, .to = close })) return arrow;
                return bounds.close;
            }
        }

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else {}

        scan += 1;
    }

    return bounds.close;
}

fn headline_casted(emitter: *const Emitter, head: u32) ?core.Pair {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[head].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, head) orelse return null;
    const pair: core.Pair = .{ .close = close, .open = head };
    return if (span.spread_casted(emitter, pair)) pair else null;
}

fn headline_casted_body(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    if (!walk.eql(emitter.tokens[bounds.from].text(emitter.source), "=>")) return true;

    const head = emit.ahead_of(emitter, bounds.from) orelse return false;
    if (head >= bounds.to) return false;

    const value: core.Bounds = .{ .from = head, .to = bounds.to };
    if (call.functioned(emitter, value)) return false;
    if (call.arrow_chained_head(emitter, bounds.from)) return false;
    if (call.called_arguments(emitter, value) != null) return true;
    return call.ternary_bodied(emitter, value);
}

fn headline_arrow(emitter: *const Emitter, bounds: struct { close: u32, scan: u32 }) ?u32 {
    assert(bounds.scan < bounds.close);
    assert(bounds.close < emitter.count);

    if (!walk.eql(emitter.tokens[bounds.scan].text(emitter.source), "=>")) return null;

    const opened = emit.ahead_of(emitter, bounds.scan) orelse return null;
    if (opened >= bounds.close) return null;
    if (emitter.tokens[opened].is_punctuation(.bracket_open)) return opened;
    const grouped = body_grouped(emitter, .{ .close = bounds.close, .start = opened });
    if (grouped) return bounds.scan;
    return null;
}

fn headline_chain(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) ?u32 {
    assert(bounds.head < bounds.close);
    assert(bounds.close < emitter.count);

    const start = curry.arrow_chain_body(
        emitter,
        .{ .close = bounds.close, .head = bounds.head },
    ) orelse return null;

    const opener = curry.arrow_chain_hugged(
        emitter,
        .{ .close = bounds.close, .head = bounds.head },
    ) orelse start;

    if (!emit.roled(emitter, opener, brace.role_jsx_wrap)) return opener;
    return emit.back_of(emitter, opener) orelse opener;
}

fn tail_concise(emitter: *const Emitter, at: struct { before: u32, close: u32, tail: u32 }) bool {
    assert(at.before < at.tail);
    assert(at.tail < at.close);

    const kind = emitter.tokens[at.tail].kind;
    const bracket = emitter.tokens[at.tail].is_punctuation(.bracket_open);

    const numeric = if (join.closing_of(emitter, at.tail)) |held|
        list.numeric(emitter, .{ .close = held, .position = at.tail })
    else
        false;

    const concise = bracket and numeric;
    const braced = bracket or kind == .block_start;
    const alike = braced and call.arguments_alike(
        emitter,
        .{ .before = at.before, .close = at.close, .tail = at.tail },
    );

    return concise or alike;
}

fn tail_fitted(emitter: *const Emitter, bounds: struct { close: u32, open: u32, tail: u32 }) ?u32 {
    assert(bounds.open < bounds.tail);
    assert(bounds.tail < bounds.close);

    const pair: core.Pair = .{ .close = bounds.close, .open = bounds.open };

    const end = function_parted(emitter, pair, bounds.tail) orelse
        headline(emitter, .{ .close = bounds.close, .head = bounds.tail });

    const led, const framed = tail_led(emitter, bounds.open);
    const callee: Callee = .{ .from = led, .level = framed, .open = bounds.open };
    const from, const level = tail_seat(emitter, callee);

    const room = level * emitter.options.indent_width + span.printed_columns(
        emitter,
        .{ .from = from, .to = end },
    );
    const tagged = if (emit.ahead_of(emitter, end)) |held|
        emit.roled(emitter, held, brace.role_jsx_wrap)
    else
        false;

    const bodied = !tagged and walk.eql(emitter.tokens[end].text(emitter.source), "=>");

    if (bodied) {
        const whole = level * emitter.options.indent_width + span.printed_columns(
            emitter,
            .{ .from = from, .to = bounds.close },
        ) +
            span.chain_widened(emitter, .{ .head = from, .stop = bounds.close });

        const parted = tail_noted(emitter, .{ .from = end, .to = bounds.close });
        const fitted = whole <= emitter.options.line_width and !parted;
        if (fitted) return null;
    }

    const opened = room + if (tagged) tag_open_columns else 0;
    if (opened <= emitter.options.line_width) return bounds.tail;
    return null;
}

pub fn cast_type_open(emitter: *const Emitter, pair: core.Pair, tail: u32) ?u32 {
    assert(pair.open < tail);
    assert(tail < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return null;

    const token = emitter.tokens[tail];
    const braced = token.kind == .block_start or token.is_punctuation(.bracket_open);
    if (!braced) return null;

    const shut = join.closing_of(emitter, tail) orelse return null;
    const word = emit.ahead_of(emitter, shut) orelse return null;
    if (word >= pair.close) return null;
    if (!link.casts_at(emitter, word)) return null;
    if (emit.mark_of(emitter, tail) & brace.mark_expanded != 0) return null;
    if (span.hardened(emitter, .{ .from = tail, .to = shut })) return null;

    if (token.is_punctuation(.bracket_open)) {
        if (span.spread_matrix(emitter, .{ .close = shut, .open = tail })) return null;
    }

    const open = cast_type_bracket(emitter, .{ .from = word, .to = pair.close }) orelse
        return null;

    const led, const framed = tail_led(emitter, pair.open);
    const from, const level =
        tail_seat(emitter, .{ .from = led, .level = framed, .open = pair.open });
    const columns = level * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = from, .to = open });

    if (columns > emitter.options.line_width) return null;
    return open;
}

fn cast_type_bracket(emitter: *const Emitter, bounds: core.Bounds) ?u32 {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    var found: ?u32 = null;
    var scan = bounds.from;

    for (0..emitter.count) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return null;
        if (scan >= bounds.to) return found;

        const token = emitter.tokens[scan];
        const angled = walk.eql(token.text(emitter.source), "<");
        const opened = angled or token.kind == .block_start or walk.is_open(token.kind);

        if (opened) {
            const close = if (angled)
                join.angle_close(emitter, scan) orelse return null
            else
                join.closing_of(emitter, scan) orelse return null;

            const inner = cast_type_inner(emitter, .{ .close = close, .open = scan }, angled);

            if (inner) |held| found = held;

            scan = close;
        } else {
            if (token.kind == .comment) return null;
            if (line.word_is(emitter, scan, cast_type_joints)) return null;
        }
    }

    return null;
}

fn cast_type_inner(emitter: *const Emitter, pair: core.Pair, angled: bool) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (emitter.tokens[pair.open].is_punctuation(.paren_open)) return null;

    const head = emit.ahead_of(emitter, pair.open) orelse return null;
    if (head == pair.close) return null;

    if (!angled) {
        const indexed = emitter.tokens[pair.open].is_punctuation(.bracket_open) and
            cast_type_indexed(emitter, pair.open);
        return if (indexed) null else pair.open;
    }

    if (!join.angle_hugged(emitter, .{ .close = pair.close, .head = head })) return pair.open;
    if (emitter.tokens[head].kind != .block_start) return null;
    return if (emit.ahead_of(emitter, head) == emitter.brackets.close_of(head)) null else head;
}

fn cast_type_indexed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.bracket_open));

    const before = emit.back_of(emitter, open) orelse return false;
    if (link.casts_at(emitter, before)) return false;
    if (line.word_is(emitter, before, cast_type_words)) return false;

    const kind = emitter.tokens[before].kind;
    if (kind == .block_end) return true;
    if (walk.ends_operand(kind)) return true;
    return walk.eql(emitter.tokens[before].text(emitter.source), ">");
}

pub fn cast_type_hugged(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.depth == 0) return false;

    const opened = emitter.nest[emitter.depth - 1].open == open;
    const levels: u32 = if (opened) 2 else 1;
    if (emitter.depth < levels) return false;

    const outer = emitter.nest[emitter.depth - levels];
    if (outer.hugged == 0) return false;
    if (outer.hugged >= open) return false;
    if (open >= outer.close) return false;
    if (!emit.roled(emitter, open, brace.role_type)) return false;
    return outer.cast_open == open;
}

fn tail_led(emitter: *const Emitter, open: u32) struct { u32, u32 } {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (lead.spread_seated(emitter, open)) |found| return found;

    const led, const level = lead.spread(emitter, open) orelse
        .{ @min(emitter.line_first, open), emitter.printed };

    return .{ led, level + lead.spread_levels(emitter) + lead.chain_levels(emitter) };
}

pub fn argument_bodied(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!split.unsourced(emitter)) return null;

    const last = emitter.brackets.code_before(pair.close) orelse return null;
    if (last + 1 != pair.close) return null;

    const tail = argument(emitter, pair) orelse return null;
    const headed = headline(emitter, .{ .close = pair.close, .head = tail });
    if (headed >= pair.close) return null;
    return headed;
}

fn tail_noted(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    if (!split.unsourced(emitter)) return false;

    const last = emitter.brackets.code_before(bounds.to) orelse return false;
    if (last <= bounds.from) return false;

    for (bounds.from..last) |held| {
        const scan: u32 = @intCast(held);
        if (own.line_comment(emitter, scan)) return true;
    }

    return false;
}

fn tail_seat(emitter: *const Emitter, callee: Callee) struct { u32, u32 } {
    assert(callee.from <= callee.open);
    assert(callee.open < emitter.count);

    if (head_broken(emitter, callee)) |held| return .{ held.from, held.level };

    const angled = call.assign_angle_head(
        emitter,
        .{ .from = callee.from, .level = callee.level, .open = callee.open },
    );

    return .{ angled orelse callee.from, callee.level };
}

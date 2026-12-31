const std = @import("std");
const Token = @import("../../syntax.zig").Token;
const assert = std.debug.assert;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const ir = @import("../ir.zig");
const join = @import("join.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const Emitter = core.Emitter;
const index_run_max: u32 = 16;
const return_edge_columns: u32 = 5;
const return_scan_max: u32 = 16;

pub fn return_object_passed(
    emitter: *const Emitter,
    bounds: struct { end: u32, open: u32 },
    level: u32,
) bool {
    assert(bounds.end < bounds.open);
    assert(bounds.open < emitter.count);
    assert(level <= ir.indent_depth_max);

    if (emitter.brackets.angles_at(bounds.open) == 0) return false;
    if (!list.pattern_end_typed(emitter, bounds.open)) return false;

    const angle = emit.back_of(emitter, bounds.open) orelse return false;
    if (!walk.eql(emitter.tokens[angle].text(emitter.source), "<")) return true;

    const close = join.angle_close(emitter, angle) orelse return false;
    if (!join.angle_hugged(emitter, .{ .close = close, .head = bounds.open })) return true;

    const from = emit.back_of(emitter, bounds.end) orelse bounds.end;
    const after = emit.ahead_of(emitter, close) orelse close;
    const width = span.printed_columns(
        emitter,
        .{ .from = from, .to = list.signature_body_reach(emitter, after) },
    );

    return level * emitter.options.indent_width + width <= emitter.options.line_width;
}

pub fn return_comment_breaks(
    emitter: *const Emitter,
    bounds: struct { close: u32, colon: u32, open: u32 },
) bool {
    assert(bounds.open < bounds.close);
    assert(bounds.close < bounds.colon);

    if (!return_commented(emitter, bounds.colon)) return false;

    const pair: core.Pair = .{ .close = bounds.close, .open = bounds.open };
    if (list.signature_count(emitter, pair) != 1) return true;
    return !list.signature_generics_plain(emitter, bounds.open);
}

fn return_commented(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = colon;

    for (0..list.signature_body_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];

        assert(held > scan);

        if (token.kind == .comment) {
            const commented = std.mem.startsWith(u8, token.text(emitter.source), "//");
            if (commented) return true;
        }

        if (depth == 0) {
            if (token.kind == .block_start) {
                if (body.bodied_brace(emitter, held)) return false;
            }
        }

        if (bind.bracket_opens(emitter, held)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) return false;
            if (token.is_punctuation(.semicolon)) return false;
        } else {}

        scan = held;
    }

    return false;
}

pub fn return_type_wide(emitter: *const Emitter, block: u32) bool {
    assert(block < emitter.count);

    if (emitter.tokens[block].kind != .block_start) return false;

    const colon = emit.back_of(emitter, block) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;
    if (tern.ternary(emitter, colon)) return false;

    const close = emit.back_of(emitter, colon) orelse return false;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    if (!list.signature_headed(emitter, open)) return false;
    if (list.signature_count(emitter, .{ .close = close, .open = open }) != 1) return false;

    const shut = join.closing_of(emitter, block) orelse return false;
    const after = emit.ahead_of(emitter, shut) orelse return false;
    const ending = emitter.tokens[after];

    if (ending.kind != .block_start) {
        if (!ending.is_punctuation(.semicolon)) return false;
    }

    const start = list.signature_head(emitter, open);
    if (start != emitter.line_first) return false;

    const end = list.signature_body(emitter, block) orelse return false;
    const level = emitter.printed * emitter.options.indent_width;
    const tail = @as(u32, @intFromBool(emitter.tokens[end].kind == .block_start)) + 1;
    const room = level + list.signature_columns(emitter, .{ .end = end, .start = start }) + tail;
    if (room <= emitter.options.line_width) return false;
    return level + wide.flat_columns(
        emitter,
        .{ .from = start, .to = block },
    ) < emitter.options.line_width;
}

pub fn return_unparted(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[open];

    if (token.is_punctuation(.paren_open)) {
        if (return_tested(emitter, open)) return false;
        return return_typed(emitter, open);
    }

    if (token.is_punctuation(.bracket_open)) return return_tupled(emitter, open);
    if (token.kind != .block_start) return false;
    if (!span.type_framed(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    if (span.spread_source(emitter, .{ .close = close, .open = open })) return false;
    if (list.type_forced(emitter, .{ .close = close, .open = open })) return false;
    return return_typed(emitter, open);
}

fn return_tested(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = emitter.brackets.close_of(open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;
    if (!line.word_is(emitter, after, &.{"extends"})) return false;
    return list.paren_conditional(emitter, .{ .close = close, .open = open });
}

pub fn return_tupled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.bracket_open));

    if (!return_typed(emitter, open)) return false;

    const colon, _ = return_head(emitter, open) orelse return false;
    const close = emitter.brackets.close_of(open) orelse return false;

    assert(close > open);

    for (emitter.tokens[open..close]) |*token| {
        if (token.kind == .comment) return false;
    }

    const paren = emit.back_of(emitter, colon) orelse return false;
    const held = emit.back_of(emitter, paren) orelse return false;
    const hugged = emitter.tokens[held].kind == .block_end;

    const width = span.printed_columns(emitter, .{
        .from = if (hugged) held else paren,
        .to = return_fit_end(emitter, close),
    });

    return emitter.printed * emitter.options.indent_width + width <= emitter.options.line_width;
}

pub fn return_held(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!return_typed(emitter, pair.open)) return false;
    if (return_tested(emitter, pair.open)) return false;
    if (emitter.tokens[pair.open].kind != .block_start) return true;
    if (return_indexed_wide(emitter, pair)) return false;
    if (span.type_opened(emitter, pair)) return false;
    if (unite.union_parted(emitter, pair.open) != null) return false;
    return !list.type_forced(emitter, pair);
}

fn return_indexed_wide(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!split.unsourced(emitter)) return false;

    var end = pair.close;

    for (0..index_run_max) |_| {
        const held = emit.ahead_of(emitter, end) orelse return false;
        if (!emitter.tokens[held].is_punctuation(.bracket_open)) break;

        end = join.closing_of(emitter, held) orelse return false;
    }

    if (end == pair.close) return false;

    const after = emit.ahead_of(emitter, end) orelse return false;
    if (emitter.tokens[after].kind != .block_start) return false;

    const colon = emit.back_of(emitter, pair.open) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const empty = join.closing_of(emitter, after) == emit.ahead_of(emitter, after);
    const edges = return_edge_columns + @intFromBool(empty);
    const columns = span.printed_columns(emitter, .{ .from = pair.open, .to = end });
    const inset = emitter.printed * emitter.options.indent_width;
    return inset + edges + columns > emitter.options.line_width;
}

fn return_typed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.width_lists) return false;

    const found = return_head(emitter, open) orelse return false;
    const colon, const whole = found;
    if (emit.labels_case(emitter, colon)) return false;

    const paren = emit.back_of(emitter, colon) orelse return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_close)) return false;
    return return_grouped(emitter, .{ .open = open, .paren = paren }, whole);
}

fn return_head(emitter: *const Emitter, open: u32) ?struct { u32, bool } {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = open;
    var whole = return_last(emitter, open);

    for (0..return_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;
        const arrow = walk.eql(emitter.tokens[held].text(emitter.source), "=>");
        const member = return_member(emitter, held);

        if (arrow) {
            if (!emit.roled(emitter, held, brace.role_type)) {
                if (!member) return null;
            }
        }

        if (member) {
            whole = false;
            scan = emitter.brackets.open_of(held) orelse held;

            continue;
        }

        if (kind.eql(.{ .punctuation = .colon })) {
            if (tern.ternary(emitter, held)) return null;
            return .{ held, whole };
        }

        if (return_stops(kind)) return null;

        whole = false;

        if (walk.is_close(kind)) {
            scan = emitter.brackets.open_of(held) orelse return null;

            continue;
        }

        if (walk.is_open(kind)) return null;

        scan = held;
    }

    return null;
}

fn return_stops(kind: Token.Kind) bool {
    if (kind == .comment) return true;

    const stops = switch (kind) {
        .block_end, .block_start, .comment => true,
        .punctuation => |punctuation| punctuation == .assign or punctuation == .comma or
            punctuation == .semicolon,
        .identifier, .keyword, .newline, .number, .string => false,
    };

    if (stops) assert(kind != .identifier);

    return stops;
}

fn return_member(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[held];

    if (walk.eql(token.text(emitter.source), "=>")) {
        const after = emit.ahead_of(emitter, held) orelse return false;
        return emit.roled(emitter, after, brace.role_type);
    }

    if (token.kind != .block_end) return false;

    const open = emitter.brackets.open_of(held) orelse return false;
    return emit.roled(emitter, open, brace.role_type);
}

fn return_last(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = join.closing_of(emitter, open) orelse return true;
    const after = emit.ahead_of(emitter, close) orelse return true;
    const token = emitter.tokens[after];
    if (token.kind == .block_start) return true;
    if (token.is_punctuation(.paren_close)) return true;
    if (token.is_punctuation(.semicolon)) return true;
    if (token.is_punctuation(.comma)) return true;
    return walk.eql(token.text(emitter.source), "=>");
}

fn return_grouped(
    emitter: *const Emitter,
    bounds: struct { open: u32, paren: u32 },
    whole: bool,
) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.paren < bounds.open);

    const sole_whole = whole and emitter.tokens[bounds.open].kind == .block_start;
    const head = emitter.brackets.open_of(bounds.paren) orelse return false;
    if (list.parameters_fixed(emitter, .{ .close = bounds.paren, .open = head })) return false;

    if (sole_whole) {
        if (wide.element_count(
            emitter,
            .{ .close = bounds.paren, .open = head },
        ) == 1) return false;
    }

    return return_fits(emitter, .{ .open = bounds.open, .paren = bounds.paren });
}

fn return_fits(emitter: *const Emitter, bounds: struct { open: u32, paren: u32 }) bool {
    assert(bounds.paren < bounds.open);
    assert(bounds.open < emitter.count);

    var close = join.closing_of(emitter, bounds.open) orelse return true;

    if (return_fit_typed(emitter, close)) |typed_end| close = typed_end;
    if (return_fit_composite(emitter, close)) |composite_end| close = composite_end;

    for (0..return_scan_max) |_| {
        const after = emit.ahead_of(emitter, close) orelse break;
        if (!list.closes_angle(emitter.tokens[after].text(emitter.source))) break;

        close = after;
    }

    const end = return_fit_end(emitter, close);
    const width = span.printed_columns(emitter, .{ .from = bounds.paren, .to = end });
    const level = return_fit_level(emitter, bounds.paren);
    const spreads_held = lead.spread_levels(emitter) + lead.chain_levels(emitter);
    const lost: u32 = @intFromBool(list.hug_lost(emitter, .{ .end = end, .paren = bounds.paren }));
    const indent = (level + spreads_held + lost) * emitter.options.indent_width;

    return indent + width <= emitter.options.line_width;
}

fn return_fit_typed(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const arrow = emit.ahead_of(emitter, close) orelse return null;
    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return null;

    const head = emit.ahead_of(emitter, arrow) orelse return null;
    if (!list.returned_typed(emitter, head)) return null;
    return list.signature_type_end(emitter, head);
}

fn return_fit_composite(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const after = emit.ahead_of(emitter, close) orelse return null;
    const text = emitter.tokens[after].text(emitter.source);
    const composite = walk.eql(text, "|") or walk.eql(text, "&");
    if (!composite) return null;

    const base = emitter.brackets.angles_at(after);
    var depth: u32 = 0;
    var end = after;
    var scan = after;

    for (0..return_scan_max) |_| {
        const next = emit.ahead_of(emitter, scan) orelse break;
        const token = emitter.tokens[next];

        if (depth == 0) {
            if (return_fit_composite_ends(emitter, .{ .base = base, .end = end, .next = next })) {
                break;
            }
        }

        if (bind.bracket_opens(emitter, next)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            if (depth == 0) break;

            depth -= 1;
        } else {}

        end = next;
        scan = next;
    }

    assert(end >= after);

    return end;
}

fn return_fit_composite_ends(
    emitter: *const Emitter,
    bounds: struct { base: u32, end: u32, next: u32 },
) bool {
    assert(bounds.end < emitter.count);
    assert(bounds.next < emitter.count);

    const token = emitter.tokens[bounds.next];
    const angles = emitter.brackets.angles_at(bounds.next);
    if (angles < bounds.base) return true;

    if (angles == bounds.base) {
        const text = token.text(emitter.source);
        if (list.closes_angle(text)) return true;
        if (token.is_punctuation(.semicolon)) return true;
        if (token.is_punctuation(.comma)) return true;
        if (token.is_punctuation(.assign)) return true;
        if (walk.eql(text, "=>")) return !emit.roled(emitter, bounds.next, brace.role_type);
    }

    if (token.kind != .block_start) return false;
    return emitter.tokens[bounds.end].ends_a_value();
}

fn return_fit_end(emitter: *const Emitter, close: u32) u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const after = emit.ahead_of(emitter, close) orelse return close;
    const token = emitter.tokens[after];
    if (token.kind == .block_start) return list.signature_body_reach(emitter, after);
    if (token.is_punctuation(.semicolon)) return after;
    if (!walk.eql(token.text(emitter.source), "=>")) return close;

    return list.signature_body_reach(emitter, after);
}

pub fn return_fit_level(emitter: *const Emitter, paren: u32) u32 {
    assert(paren < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = emitter.brackets.open_of(paren) orelse return emitter.printed;
    const start = list.signature_head(emitter, head);
    var led: ?u32 = null;

    if (lead.spread(emitter, start)) |found| {
        led = found[1];
    } else {
        led = link.line_led(emitter, start);
    }

    const found = led orelse return emitter.printed;
    return @max(found, emitter.printed);
}

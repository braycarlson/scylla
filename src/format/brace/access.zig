const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const core = @import("emitter.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;

const MemberParted = struct {
    head: u32,
    dot: u32,
    stop: u32,
    casted: ?u32,
    named: ?u32,
    valued: bool,
    defaulted: bool,
};

const member_prefix_max: u32 = 4;
const member_prefixes: []const []const u8 = &.{ "!", "await", "delete", "typeof", "void" };
const member_property_stops: []const []const u8 = &.{ ",", ";", "=>", "=" };

const member_type_words: []const []const u8 = &.{
    "as",
    "extends",
    "implements",
    "infer",
    "is",
    "keyof",
    "satisfies",
};

pub fn member_parted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emit.is_dot(emitter, position)) return false;
    if (link.member_grouped(emitter, position)) return false;

    const head = link.chain_start(emitter, position) orelse return false;
    const chained = link.chain_stop(emitter, head) orelse return false;
    const casted = link.member_casted(emitter, .{ .head = head, .stop = chained });
    const stop = casted orelse chained;
    const trimmed = link.member_trimmed(emitter, casted, stop);
    const early = link.member_last(emitter, .{ .head = head, .stop = trimmed }) != position;

    if (early) {
        const kept =
            link.member_early(emitter, .{ .dot = position, .head = head, .trimmed = trimmed });
        if (!kept) return false;
    } else {
        if (emit.ahead_of(emitter, position) != trimmed) return false;
    }

    const before = emit.back_of(emitter, position) orelse return false;
    const bare = emitter.tokens[before].kind == .identifier;
    const plain = !early and before == head and bare and trimmed == stop;
    if (plain) return false;

    const named = link.member_named(emitter, head);
    const valued = named != null and member_parted_valued(emitter, stop);

    if (valued) {
        const object = member_parted_object(emitter, before);
        if (member_parted_called(emitter, object)) return false;
    }

    const defaulted = named != null and own.parameter_defaulted(emitter);

    const parted: MemberParted = .{
        .head = head,
        .dot = position,
        .stop = stop,
        .casted = casted,
        .named = named,
        .valued = valued,
        .defaulted = defaulted,
    };

    if (member_parted_refused(emitter, &parted)) return false;

    const measured = if (casted) |held|
        link.member_cast_end(emitter, .{ .chain_end = chained, .word = held + 1 })
    else
        chained;

    if (early) return link.member_early_overflows(
        emitter,
        .{ .dot = position, .head = head },
        defaulted,
    );

    if (link.member_early_led(emitter, .{ .dot = position, .head = head })) {
        return link.member_led_overflows(emitter, .{ .head = head, .stop = measured });
    }

    return link.member_overflows(
        emitter,
        .{ .dot = position, .head = head, .stop = measured },
        defaulted,
    );
}

fn member_parted_object(emitter: *const Emitter, before: u32) u32 {
    assert(before < emitter.count);
    assert(emitter.policy.chain_simples);

    if (!walk.eql(emitter.tokens[before].text(emitter.source), "!")) return before;
    return emit.back_of(emitter, before) orelse before;
}

fn member_parted_valued(emitter: *const Emitter, stop: u32) bool {
    assert(stop < emitter.count);
    assert(emitter.policy.chain_simples);

    const held = emit.ahead_of(emitter, stop) orelse return true;
    if (emitter.tokens[held].is_punctuation(.comma)) return true;
    return emitter.tokens[held].is_punctuation(.semicolon);
}

fn member_parted_called(emitter: *const Emitter, object: u32) bool {
    assert(object < emitter.count);
    assert(emitter.policy.chain_simples);

    if (!emitter.tokens[object].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(object) orelse return false;
    if (!list.calling(emitter, open)) return false;
    return emit.ahead_of(emitter, open) != object;
}

fn member_parted_refused(emitter: *const Emitter, parted: *const MemberParted) bool {
    assert(parted.head <= parted.dot);
    assert(emitter.policy.chain_simples);

    const head = parted.head;
    const stop = parted.stop;
    const keyed = link.member_keyed(emitter, .{ .head = head, .stop = stop }) != null or
        parted.defaulted;

    if (member_operand(emitter, .{ .head = head, .stop = stop })) return true;

    if (!keyed) {
        if (parted.casted == null) {
            const slight = !link.slight_looped(emitter, head) and
                member_slight(emitter, .{ .head = head, .stop = stop });

            if (slight) return true;
        }
    }

    if (parted.valued) {
        if (parted.named != null) {
            if (link.member_call_chain(emitter, head)) return true;
        }
    }

    if (member_typed(emitter, .{ .dot = parted.dot, .head = head })) return true;
    if (member_newed(emitter, .{ .dot = parted.dot, .head = head })) return true;
    if (parted.casted != null) return false;

    if (!parted.defaulted) {
        if (link.member_lefted(
            emitter,
            parted.named,
            .{ .dot = parted.dot, .stop = stop },
        )) return true;
    }

    return member_valued(emitter, .{ .head = head, .stop = stop });
}

pub fn member_newed_callee(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const open = emit.back_of(emitter, head) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const word = emit.back_of(emitter, open) orelse return false;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "new")) return false;

    const stop = link.chain_stop(emitter, head) orelse return false;
    if (walk.eql(emitter.tokens[stop].text(emitter.source), "!")) return false;

    for (head..stop) |index| {
        if (link.casts_at(emitter, @intCast(index))) return false;
    }

    return emit.ahead_of(emitter, stop) == emitter.brackets.close_of(open);
}

pub fn member_newed(emitter: *const Emitter, bounds: struct { dot: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.dot < emitter.count);

    const held = emit.back_of(emitter, bounds.head) orelse return false;
    if (member_newed_callee(emitter, bounds.head)) return true;
    if (!walk.eql(emitter.tokens[held].text(emitter.source), "new")) return false;

    var scan = bounds.head;

    while (scan < bounds.dot) : (scan += 1) {
        if (emitter.tokens[scan].is_punctuation(.paren_open)) return false;
    }

    return true;
}

pub fn member_slight(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (!member_slight_calls(emitter, extent)) return false;
    return !link.member_call_chain(emitter, extent.head);
}

pub fn member_slight_calls(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    const token = emitter.tokens[extent.head];

    if (token.kind != .identifier) {
        if (!walk.eql(token.text(emitter.source), "this")) return false;
    }

    const angles = emitter.brackets.angles_at(extent.head);
    const room = @divFloor(emitter.options.line_width, 4);
    var scan = extent.head;

    while (scan <= extent.stop) {
        const kind = emitter.tokens[scan].kind;

        if (!walk.is_open(kind)) {
            const leveled = emitter.brackets.angles_at(scan) == angles;
            const complex = leveled and member_typed_complex(emitter, scan);
            if (complex) return false;

            scan += 1;

            continue;
        }

        const close = join.closing_of(emitter, scan) orelse return false;

        assert(close > scan);

        if (kind.eql(.{ .punctuation = .paren_open })) {
            if (!member_slight_call(
                emitter,
                .{ .close = close, .open = scan, .room = room },
            )) return false;
        }

        scan = close + 1;
    }

    return true;
}

fn member_typed_complex(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return false;
    if (!join.angle_generic(emitter, open)) return false;

    const close = join.angle_close(emitter, open) orelse return false;
    const first = emit.ahead_of(emitter, open) orelse return false;
    if (first >= close) return false;
    return join.angle_complex(emitter, .{ .close = close, .first = first });
}

fn member_slight_call(
    emitter: *const Emitter,
    bounds: struct { close: u32, open: u32, room: u32 },
) bool {
    assert(bounds.open < bounds.close);
    assert(bounds.close < emitter.count);

    if (!list.calling(emitter, bounds.open)) return true;

    const from = emit.ahead_of(emitter, bounds.open) orelse return true;
    if (from >= bounds.close) return true;

    const signed = list.slight(emitter, .{ .close = bounds.close, .position = bounds.open });
    const alone = emit.ahead_of(emitter, from) == bounds.close;

    if (!alone) {
        if (!signed) return false;
    }

    if (!signed) {
        const argument = emitter.tokens[from];
        const columns = walk.token_columns(emitter.source, argument);
        if (columns > bounds.room) return false;
    }

    return true;
}

fn member_operand(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop + 1);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (member_operand_operator(emitter, scan)) return true;
        } else {}

        scan += 1;
    }

    return false;
}

fn member_operand_operator(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (span.wrapping_operator(emitter, scan)) return true;
    if (!walk.eql(emitter.tokens[scan].text(emitter.source), "?")) return false;
    return !tern.optional(emitter, scan);
}

pub fn member_typed(emitter: *const Emitter, bounds: struct { dot: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.dot < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.head;

    while (scan < bounds.dot) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (member_typed_word(emitter, scan)) return true;
        } else {}

        scan += 1;
    }

    return false;
}

fn member_typed_word(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[scan].text(emitter.source);
    if (!span.words_contain(member_type_words, text)) return false;

    const held = emit.back_of(emitter, scan) orelse return true;
    return !emit.is_dot(emitter, held);
}

pub fn member_seated(
    emitter: *const Emitter,
    bounds: struct { from: u32, head: u32, level: u32 },
) ?struct { u32, u32 } {
    assert(bounds.head < emitter.count);
    assert(bounds.from < emitter.count);
    assert(bounds.level < std.math.maxInt(u32));

    var before = emit.back_of(emitter, bounds.head) orelse return null;
    var seat = bounds.head;

    if (emitter.tokens[before].is_punctuation(.assign)) {
        const target = edge.statement_head(emitter, before) orelse return null;
        const open = emit.back_of(emitter, target) orelse return null;
        if (open == bounds.from) return null;
        if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

        before = open;
    }

    for (0..member_prefix_max) |_| {
        if (!member_seated_prefixed(emitter, before)) break;

        seat = before;
        before = emit.back_of(emitter, before) orelse return null;
    }

    const over = member_seated_over(
        emitter,
        .{ .from = bounds.from, .head = bounds.head, .level = bounds.level },
        before,
    );
    if (!over) return null;

    if (span.branch_seat(emitter, before)) {
        return .{ before, tern.branch_chain_level(emitter, before) };
    }

    return .{ seat, member_seat_level(emitter, before) };
}

fn member_seated_prefixed(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[before].text(emitter.source);
    if (span.words_contain(member_prefixes, text)) return true;
    if (!walk.eql(text, "(")) return false;
    return !list.calling(emitter, before);
}

fn member_seated_over(
    emitter: *const Emitter,
    bounds: struct { from: u32, head: u32, level: u32 },
    before: u32,
) bool {
    assert(bounds.from < emitter.count);
    assert(before < bounds.head);

    const room = emitter.options.line_width -| bounds.level * emitter.options.indent_width;

    if (span.wrapping_operator(emitter, before)) {
        if (span.printed_over(emitter, .{ .from = bounds.from, .to = before }, room)) return true;
    }

    const close = member_seated_close(emitter, .{ .before = before, .head = bounds.head }) orelse
        return false;

    return span.printed_over(emitter, .{ .from = bounds.from, .to = close }, room);
}

fn member_seated_close(emitter: *const Emitter, bounds: struct { before: u32, head: u32 }) ?u32 {
    assert(bounds.before < bounds.head);
    assert(bounds.head < emitter.count);

    const text = emitter.tokens[bounds.before].text(emitter.source);
    var branched = false;

    if (walk.eql(text, ":")) branched = !member_property(emitter, bounds.before);

    if (!branched) {
        if (walk.eql(text, "?")) branched = !tern.optional(emitter, bounds.before);
    }

    if (branched) return member_branched(emitter, bounds.head);
    if (!span.wrapping_operator(emitter, bounds.before)) return null;

    const run = span.binary_run(emitter, bounds.before) orelse return null;
    return run[1];
}

fn member_seat_level(emitter: *const Emitter, operator: u32) u32 {
    assert(operator < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) {
        assert(emitter.printed + 1 < std.math.maxInt(u32));

        return emitter.printed + 1;
    }

    const top = wrap.run_top(emitter);
    const start = emitter.wrapped[top].start;
    const owned = member_seat_owned(emitter, .{ .operator = operator, .top = top });
    const led = link.line_led(emitter, start) orelse {
        assert(emitter.printed < std.math.maxInt(u32));

        return emitter.printed + 1;
    };

    if (!owned) {
        assert(emitter.printed + 1 < std.math.maxInt(u32));

        return emitter.printed + 1;
    }

    assert(led + 1 < std.math.maxInt(u32));

    return led + 1;
}

fn member_seat_owned(emitter: *const Emitter, bounds: struct { operator: u32, top: u32 }) bool {
    assert(bounds.top < emitter.wraps_owed);
    assert(bounds.operator < emitter.count);

    const held = emitter.wrapped[bounds.top];
    if (held.wrap != .argued) return false;
    if (emitter.wraps_nested[bounds.top] != core.nest_none) return false;
    if (bounds.operator <= held.start) return false;
    if (bounds.operator >= held.close) return false;

    const found = join.line_lead(emitter, held.start) orelse return false;
    return found[0] == held.start;
}

fn member_branched(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    var index = emitter.wraps_owed;

    while (index > 0) {
        index -= 1;

        const held = emitter.wrapped[index];

        const branchy = switch (held.wrap) {
            .guarded, .nested, .ternary => true,
            else => false,
        };

        if (!branchy) continue;
        if (held.floor >= head) continue;
        if (held.start > head) continue;
        if (head > held.close) continue;
        return held.close;
    }

    return null;
}

fn member_valued(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    const colon = member_propertied(emitter, extent.head) orelse return false;
    const end = member_property_end(emitter, colon);

    assert(end >= colon);

    if (member_slight(emitter, extent)) return true;
    return member_operand(emitter, .{ .head = colon + 1, .stop = end });
}

fn member_propertied(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = head;

    for (0..span.chain_scan_max) |_| {
        const before = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[before].kind;
        const closes = walk.is_close(kind) or kind == .block_end;
        const opens = walk.is_open(kind) or kind == .block_start;

        if (closes) {
            scan = emitter.brackets.open_of(before) orelse return null;

            continue;
        }

        if (opens) return null;

        const text = emitter.tokens[before].text(emitter.source);
        if (span.words_contain(member_property_stops, text)) return null;

        if (walk.eql(text, ":")) {
            if (member_property(emitter, before)) return before;
        }

        scan = before;
    }

    return null;
}

pub fn member_property(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const named = emit.back_of(emitter, colon) orelse return false;

    const keyed = switch (emitter.tokens[named].kind) {
        .identifier, .number, .string => true,
        else => false,
    };

    if (!keyed) return false;

    const held = emit.back_of(emitter, named) orelse return false;
    const kind = emitter.tokens[held].kind;
    if (kind == .block_start) return true;
    return kind.eql(.{ .punctuation = .comma });
}

fn member_property_end(emitter: *const Emitter, colon: u32) u32 {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var end = colon;
    var scan = colon;

    for (0..span.chain_scan_max) |_| {
        const after = emit.ahead_of(emitter, scan) orelse break;

        if (tmpl.spanned_unit(emitter, after)) |stop| {
            end = stop;
            scan = stop;

            continue;
        }

        const kind = emitter.tokens[after].kind;
        const opens = walk.is_open(kind) or kind == .block_start;

        const stops = walk.is_close(kind) or kind == .block_end or
            kind.eql(.{ .punctuation = .comma });

        if (opens) {
            const close = join.closing_of(emitter, after) orelse break;

            end = close;
            scan = close;

            continue;
        }

        if (stops) break;

        end = after;
        scan = after;
    }

    assert(end >= colon);

    return end;
}

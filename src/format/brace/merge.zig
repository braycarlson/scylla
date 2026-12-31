const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const clause = @import("clause.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;
const link_scan_max: u32 = 1 << 8;

pub fn chain_merges(
    emitter: *const Emitter,
    bounds: struct { groups: u32, head: u32 },
    first: u32,
) bool {
    assert(bounds.head < emitter.count);
    if (bounds.groups == 0) return false;
    assert(first < emitter.count);

    const noted = first > 0 and emitter.tokens[first - 1].kind == .comment;

    if (noted) {
        if (link.dot_commented(emitter, first)) return false;
    } else {
        if (bounds.groups < 2) return false;
    }

    const text = emitter.tokens[bounds.head].text(emitter.source);
    const factory = chain_merges_factory(emitter, bounds.head, text);
    const before = emitter.brackets.code_before(first);
    if (before == bounds.head) return factory;

    const held = before orelse return false;
    if (chain_merges_indexed(emitter, .{ .from = bounds.head, .to = first })) return true;
    return chain_merges_named(emitter.tokens[held].text(emitter.source));
}

fn chain_merges_factory(emitter: *const Emitter, head: u32, text: []const u8) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (chain_merges_named(text)) return true;

    if (emitter.policy.chain_simples) {
        if (walk.eql(text, "this")) return true;
        if (emitter.tokens[head].kind == .string) return false;
    }

    if (!chain_statement(emitter, head)) return false;
    if (chain_assigned(emitter, head)) return false;
    return text.len <= emitter.options.indent_width;
}

pub fn chain_assigned(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const stop = link.chain_stop(emitter, head) orelse return false;
    const after = emit.ahead_of(emitter, stop) orelse return false;
    if (emitter.tokens[after].is_punctuation(.assign)) return true;
    return own.compound_assign(emitter, after);
}

fn chain_merges_named(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    if (name.len == 0) return false;
    if (std.ascii.isUpper(name[0])) return true;

    for (name) |byte| {
        const marked = byte == '_' or byte == '$';
        if (!marked) return false;
    }

    assert(name.len > 0);

    return true;
}

fn chain_leads(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.line_first <= emitter.count);

    if (emitter.line_first == head) return true;

    const found = join.line_lead(emitter, head) orelse return false;
    return found[0] == head;
}

fn chain_statement(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.policy.chain_simples) {
        if (!chain_statement_whole(emitter, head)) return false;
    }

    const held = comment.back(emitter, head) orelse return true;

    if (emitter.policy.chain_simples) {
        if (chain_statement_headed(emitter, held)) return true;
        if (chain_statement_labeled(emitter, held)) return true;
    }

    if (!chain_leads(emitter, head)) return false;

    const kind = emitter.tokens[held].kind;
    if (kind == .block_end) return true;
    if (kind == .block_start) return true;
    return kind.eql(.{ .punctuation = .semicolon });
}

fn chain_statement_headed(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.policy.chain_simples);

    if (clause.header_closed(emitter, held)) return true;
    if (!line.word_is(emitter, held, &.{ "do", "else" })) return false;
    return !line.word_named(emitter, held);
}

fn chain_statement_labeled(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.policy.chain_simples);

    if (!emitter.tokens[held].is_punctuation(.colon)) return false;
    if (emit.labels_case(emitter, held)) return true;
    if (tern.ternary(emitter, held)) return false;

    const label = emit.back_of(emitter, held) orelse return false;
    return line.word_is(emitter, label, &.{"default"}) or
        emitter.tokens[label].kind == .identifier;
}

fn chain_statement_whole(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.policy.chain_simples);

    const stop = link.chain_stop(emitter, head) orelse return false;
    if (!emitter.tokens[stop].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(stop) orelse return false;
    const callee = emit.back_of(emitter, open) orelse return false;

    if (emitter.tokens[callee].is_punctuation(.paren_close)) return false;

    const after = emit.ahead_of(emitter, stop) orelse return true;
    return emitter.tokens[after].is_punctuation(.semicolon);
}

fn chain_merges_indexed(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    var scan = bounds.from;

    while (scan < bounds.to) {
        if (walk.is_open(emitter.tokens[scan].kind)) {
            const close = join.closing_of(emitter, scan) orelse return false;
            if (emitter.tokens[close].is_punctuation(.paren_close)) return false;

            if (emitter.tokens[close].is_punctuation(.bracket_close)) {
                const after = emit.ahead_of(emitter, close) orelse return false;
                const asserted = after < bounds.to and
                    walk.eql(emitter.tokens[after].text(emitter.source), "!");
                if (asserted) return true;
            }

            scan = close + 1;

            continue;
        }

        scan += 1;
    }

    return false;
}

pub fn operand_inlined(emitter: *const Emitter, stop: u32) ?u32 {
    assert(stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;

    const operator = emit.ahead_of(emitter, stop) orelse return null;
    if (!span.wrapping_operator(emitter, operator)) return null;
    if (!call.logical_operator(emitter, operator)) return null;

    const open = emit.ahead_of(emitter, operator) orelse return null;
    const kind = emitter.tokens[open].kind;
    const opens = kind == .block_start or emitter.tokens[open].is_punctuation(.bracket_open);
    if (!opens) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    if (!span.binary_inlined(emitter, close)) return null;

    if (emit.ahead_of(emitter, close)) |after| {
        if (emit.is_dot(emitter, after)) return null;
        if (span.wrapping_operator(emitter, after)) return null;
        if (emitter.tokens[after].is_punctuation(.bracket_open)) return null;
    }

    return open;
}

pub fn operand_level(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.line_first <= emitter.count);

    if (!emitter.policy.chain_simples) return null;
    if (emitter.line_first >= open) return null;
    if (!emit.is_dot(emitter, emitter.line_first)) return null;

    const operator = emit.back_of(emitter, open) orelse return null;
    const stop = emit.back_of(emitter, operator) orelse return null;
    if (emitter.line_first >= stop) return null;
    if (operand_inlined(emitter, stop) != open) return null;

    const head = link.chain_start(emitter, emitter.line_first) orelse return null;
    if (link.chain_stop(emitter, head) != stop) return null;
    return line.level_at(emitter, head);
}

pub fn value_linked(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const valued = own.assign_operator(emitter, equals) or emit.valued_colon(emitter, equals);
    if (!valued) return false;

    const head = emit.ahead_of(emitter, equals) orelse return false;
    const stop = link.chain_stop(emitter, head) orelse return false;
    if (stop <= head) return false;
    if (operand_inlined(emitter, stop) == null) return false;

    var scan = head;

    while (scan < stop) {
        const previous = scan;

        scan = emit.ahead_of(emitter, scan) orelse return false;

        assert(scan > previous);

        if (emit.is_dot(emitter, scan)) {
            if (span.chain_parts(emitter, .{ .position = scan, .previous = previous })) return true;
        }

        if (bind.bracket_opens(emitter, scan)) {
            scan = join.closing_of(emitter, scan) orelse return false;
        }
    }

    return false;
}

pub fn cast_ended(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return null;
    if (list.calling(emitter, pair.open)) return null;
    if (split.headed(emitter, pair.open)) return null;

    const end = cast_operand(emitter, pair) orelse return null;
    if (!walk.is_close(emitter.tokens[end].kind)) return null;

    const open = emitter.brackets.open_of(end) orelse return null;
    if (open <= pair.open) return null;
    if (emit.ahead_of(emitter, open) == end) return null;
    return end;
}

fn cast_operand(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var scan = pair.open + 1;

    while (scan < pair.close) {
        if (bind.bracket_opens(emitter, scan)) {
            const close = join.closing_of(emitter, scan) orelse return null;

            assert(close > scan);

            scan = close + 1;

            continue;
        }

        if (link.casts_at(emitter, scan)) return emit.back_of(emitter, scan);

        scan += 1;
    }

    return null;
}

pub fn link_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;

    if (!emitter.tokens[position].is_punctuation(.bracket_open)) {
        if (!emit.is_dot(emitter, position)) return null;
    }

    var scan = emit.back_of(emitter, position) orelse return null;

    for (0..link_scan_max) |_| {
        assert(scan < position);

        const token = emitter.tokens[scan];
        var link_head = scan;

        if (walk.is_close(token.kind)) {
            link_head = emitter.brackets.open_of(scan) orelse return null;
        } else if (walk.eql(token.text(emitter.source), ">")) {
            link_head = angle_open(emitter, scan) orelse return null;
        } else {
            if (!link_part(emitter, scan)) return null;
        }

        const before = emit.back_of(emitter, link_head) orelse return null;

        if (link_heads(emitter, .{ .head = link_head, .before = before })) {
            const held = line.at(emitter, link_head) orelse return null;
            if (held.start == link_head + 1) return held.level;
        }

        scan = before;
    }

    return null;
}

fn link_part(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const kind = emitter.tokens[position].kind;
    if (kind == .comment) return true;
    if (kind == .identifier) return true;
    if (emit.is_dot(emitter, position)) return true;
    if (walk.eql(emitter.tokens[position].text(emitter.source), "!")) return true;

    const before = emit.back_of(emitter, position) orelse return false;
    return emit.is_dot(emitter, before);
}

fn link_heads(emitter: *const Emitter, bounds: struct { before: u32, head: u32 }) bool {
    assert(bounds.before < bounds.head);
    assert(bounds.head < emitter.count);

    if (emit.is_dot(emitter, bounds.head)) return true;
    if (!emitter.tokens[bounds.head].is_punctuation(.bracket_open)) return false;

    const kind = emitter.tokens[bounds.before].kind;
    return kind == .identifier or walk.is_close(kind);
}

pub fn angle_open(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = close;

    for (0..link_scan_max) |_| {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);

        if (walk.eql(text, ">")) {
            depth += 1;
        } else if (walk.eql(text, "<")) {
            depth -= 1;
            if (depth == 0) return scan;
        } else {
            const closes = walk.is_close(token.kind) or token.kind == .block_end;
            if (closes) scan = emitter.brackets.open_of(scan) orelse return null;
        }

        if (scan == 0) return null;

        scan -= 1;
    }

    return null;
}

pub fn paren_seat(emitter: *const Emitter, head: u32) struct { depth: u32, start: u32 } {
    assert(head < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var depth = emitter.depth;
    var start = link.chain_seated_at(emitter, head);

    if (!emitter.policy.chain_simples) return .{ .depth = depth, .start = start };

    while (depth > 0) {
        const frame = emitter.nest[depth - 1];
        const led = link.chain_led(emitter, start);
        const before = emit.back_of(emitter, led) orelse break;
        if (before != frame.open) break;
        if (!emitter.tokens[frame.open].is_punctuation(.paren_open)) break;
        if (list.calling(emitter, frame.open)) break;
        if (split.headed(emitter, frame.open)) break;

        depth -= 1;
        start = frame.open;
    }

    assert(depth <= emitter.depth);

    return .{ .depth = depth, .start = start };
}

pub fn negated_fits(
    emitter: *const Emitter,
    bounds: struct { level: u32, seat: ?u32, stop: u32 },
) bool {
    assert(bounds.stop < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (bounds.level == 0) return false;

    const open = bounds.seat orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, open)) return false;

    const bang = emit.back_of(emitter, open) orelse return false;
    if (!walk.eql(emitter.tokens[bang].text(emitter.source), "!")) return false;

    const before = emit.back_of(emitter, bang) orelse return false;
    if (!span.wrapping_operator(emitter, before)) return false;

    const close = emit.ahead_of(emitter, bounds.stop) orelse return false;
    if (emitter.brackets.open_of(close) != open) return false;

    const after = emit.ahead_of(emitter, close);
    const operated = if (after) |held| span.wrapping_operator(emitter, held) else false;
    const end = if (operated) after.? else close;
    const width = span.printed_columns(emitter, .{ .from = bang, .to = end });
    return (bounds.level - 1) * emitter.options.indent_width + width <= emitter.options.line_width;
}

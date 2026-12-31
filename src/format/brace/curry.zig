const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const sole = @import("sole.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const Emitter = core.Emitter;
const arrow_chain_max: u32 = 32;

pub fn arrow_chain_at(emitter: *const Emitter, position: u32) ?struct { u32, u32, u32, bool } {
    assert(position < emitter.count);

    if (!emitter.policy.chain_simples) return null;
    if (emitter.arrow_chain.end != std.math.maxInt(u32)) return null;
    if (!walk.eql(emitter.tokens[position].text(emitter.source), "=")) return null;
    if (emitter.typed) return null;
    if (emit.roled(emitter, position, brace.role_type)) return null;
    if (list.spreads(emitter)) return null;

    if (emitter.depth > 0) {
        if (line.frame(emitter).kind != .block_start) return null;
    }

    const walked = arrow_chain_walk(emitter, position) orelse return null;
    const arrow = walked[0];
    const end = call.valued_semicolon(emitter, walked[2]) orelse return null;

    assert(position < arrow);

    if (!emitter.tokens[end].is_punctuation(.semicolon)) return null;
    if (arrow_chain_commented(emitter, .{ .arrow = arrow, .position = position })) return null;
    return .{ arrow, walked[1], end, walked[3] };
}

fn arrow_chain_walk(emitter: *const Emitter, position: u32) ?struct { u32, u32, u32, bool } {
    assert(position < emitter.count);
    assert(emitter.policy.chain_simples);

    const start = emit.ahead_of(emitter, position) orelse return null;
    return arrow_chain_walk_from(emitter, start);
}

fn arrow_chain_walk_from(emitter: *const Emitter, head: u32) ?struct { u32, u32, u32, bool } {
    assert(head < emitter.count);
    assert(emitter.policy.chain_simples);

    var arrows: u32 = 0;
    var expand = false;
    var start = head;
    var tail: ?struct { u32, u32 } = null;

    for (0..arrow_chain_max) |_| {
        const signature = chain_signature(emitter, start) orelse break;
        const arrow = signature[0];

        arrows += 1;
        expand = expand or signature[1];
        tail = .{ arrow, emit.back_of(emitter, arrow) orelse return null };
        start = emit.ahead_of(emitter, arrow) orelse return null;

        if (own.line_comment(emitter, start)) {
            const coded = line.coding(emitter, start) orelse return null;
            if (chain_signature(emitter, coded) == null) break;

            start = coded;
        }
    }

    assert(arrows <= arrow_chain_max);

    if (arrows <= 1) return null;

    const held = tail orelse return null;
    const noted = arrow_chain_noted(emitter, .{ .arrow = held[0], .position = head });
    return .{ held[0], held[1], start, expand or noted };
}

pub fn arrow_chain_body(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) ?u32 {
    assert(bounds.head < bounds.close);
    assert(bounds.close < emitter.count);

    if (!emitter.policy.chain_simples) return null;

    const walked = arrow_chain_walk_from(emitter, bounds.head) orelse return null;
    if (walked[2] >= bounds.close) return null;
    return walked[2];
}

fn arrow_chain_commented(
    emitter: *const Emitter,
    bounds: struct { arrow: u32, position: u32 },
) bool {
    assert(bounds.position < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    var scan = bounds.position;

    for (bounds.position..bounds.arrow) |_| {
        if (scan >= bounds.arrow) break;

        const token = emitter.tokens[scan];

        if (token.kind == .comment) {
            if (!own.line_comment(emitter, scan)) return true;
        }

        if (walk.is_open(token.kind)) scan = join.closing_of(emitter, scan) orelse return true;

        scan += 1;
    }

    return false;
}

fn arrow_chain_parted(
    emitter: *const Emitter,
    bounds: struct { arrow: u32, position: u32 },
) bool {
    assert(bounds.position < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    var scan = bounds.position;

    for (bounds.position..bounds.arrow) |_| {
        if (scan >= bounds.arrow) break;

        const token = emitter.tokens[scan];
        if (token.kind == .comment) return true;
        if (walk.is_open(token.kind)) scan = join.closing_of(emitter, scan) orelse return true;

        scan += 1;
    }

    return false;
}

fn arrow_chain_noted(
    emitter: *const Emitter,
    bounds: struct { arrow: u32, position: u32 },
) bool {
    assert(bounds.position < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    for (bounds.position..bounds.arrow) |index| {
        if (own.line_comment(emitter, @intCast(index))) return true;
    }

    return false;
}

fn arrow_property_chain_at(
    emitter: *const Emitter,
    position: u32,
) ?struct { u32, u32, u32, bool } {
    assert(position < emitter.count);

    if (!emitter.policy.chain_simples) return null;
    if (emitter.arrow_chain.end != std.math.maxInt(u32)) return null;
    if (!emitter.tokens[position].is_punctuation(.colon)) return null;
    if (emitter.depth == 0) return null;
    if (emit.roled(emitter, position, brace.role_type)) return null;
    if (tern.ternary(emitter, position)) return null;

    const frame = line.frame(emitter);
    if (frame.kind != .block_start) return null;
    if (frame.bodied) return null;
    if (frame.spread == null) return null;

    const named = emit.back_of(emitter, position) orelse return null;
    if (!arrow_property_keyed(emitter, .{ .named = named, .open = frame.open })) return null;

    const walked = arrow_chain_walk(emitter, position) orelse return null;

    assert(position < walked[0]);

    if (arrow_chain_parted(emitter, .{ .arrow = walked[0], .position = position })) return null;
    return arrow_property_chain_end(emitter, walked, frame.close);
}

fn arrow_property_keyed(emitter: *const Emitter, bounds: struct { named: u32, open: u32 }) bool {
    assert(bounds.named < emitter.count);
    assert(bounds.open < emitter.count);

    switch (emitter.tokens[bounds.named].kind) {
        .identifier, .string, .keyword => {},
        else => return false,
    }

    const held = emit.back_of(emitter, bounds.named) orelse return false;
    if (held == bounds.open) return true;
    return emitter.tokens[held].is_punctuation(.comma);
}

fn arrow_property_chain_end(
    emitter: *const Emitter,
    walked: struct { u32, u32, u32, bool },
    close: u32,
) ?struct { u32, u32, u32, bool } {
    assert(walked[0] < walked[2]);
    assert(walked[2] < emitter.count);
    assert(close < emitter.count);

    const start = walked[2];
    var depth: u32 = 0;
    var scan = start;

    while (scan < close) {
        assert(scan < emitter.count);

        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or walk.substituting(emitter.source, token);
        const closes = walk.is_close(token.kind);

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) break;
        } else {}

        scan += 1;
    }

    const last = emit.back_of(emitter, scan) orelse return null;
    if (last < start) return null;
    if (emitter.tokens[last].kind == .comment) return null;

    const blocked = emitter.tokens[start].kind == .block_start and
        join.closing_of(emitter, start) == last;

    const end = if (blocked) last else scan;
    return .{ walked[0], walked[1], end, walked[3] };
}

pub fn curried_callee(emitter: *const Emitter, open: u32) ?struct { bool, u32 } {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!split.unsourced(emitter)) return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;
    if (!curried_callee_called(emitter, open)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    const head = emit.ahead_of(emitter, open) orelse return null;
    if (head == close) return null;

    const walked = arrow_chain_walk_from(emitter, head) orelse return null;
    const level = curried_callee_level(emitter, .{ .head = head, .open = open });
    const bodied = emitter.tokens[walked[2]].kind == .block_start;

    const columns = span.printed_columns(emitter, .{ .from = head, .to = walked[0] }) +
        if (bodied) @as(u32, 2) else 0;

    const overflows = level * emitter.options.indent_width + columns > emitter.options.line_width;
    const expands = walked[3] or overflows;

    if (!expands) {
        if (curried_callee_hugs(emitter, .{ .close = close, .head = walked[2] })) return null;
    }

    return .{ expands, walked[0] };
}

pub fn cast_function(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!split.unsourced(emitter)) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (!sole.cast_commented(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const head = emit.ahead_of(emitter, open) orelse return false;
    if (head == close) return false;
    if (emitter.tokens[head].kind == .block_start) return false;
    if (emitter.tokens[head].is_punctuation(.bracket_open)) return false;
    if (list.paren_grouped(emitter, .{ .close = close, .open = open })) return false;
    return span.hardened(emitter, .{ .from = head, .to = close - 1 });
}

fn curried_callee_called(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    if (list.calling(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;
    if (emitter.tokens[after].is_punctuation(.paren_open)) return true;

    if (walk.eql(emitter.tokens[after].text(emitter.source), "?.")) {
        const held = emit.ahead_of(emitter, after) orelse return false;
        if (emitter.tokens[held].is_punctuation(.paren_open)) return true;
    }

    const before = emit.back_of(emitter, open) orelse return false;
    return line.word_is(emitter, before, &.{"new"});
}

fn curried_callee_level(emitter: *const Emitter, bounds: struct { head: u32, open: u32 }) u32 {
    assert(bounds.open < bounds.head);
    assert(bounds.head < emitter.count);

    const headed = join.line_lead(emitter, bounds.head);
    const opened = join.line_lead(emitter, bounds.open);
    const outer = if (opened) |led| led[1] else emitter.printed;
    const held = headed orelse .{ bounds.open, outer };
    const step: u32 = @intFromBool(held[0] != bounds.head);
    const returned = if (step == 0) held[1] else outer + step;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn curried_callee_hugs(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) bool {
    assert(bounds.head < bounds.close);
    assert(bounds.close < emitter.count);

    if (emit.roled(emitter, bounds.head, brace.role_jsx_wrap)) return true;
    if (emitter.roles[bounds.head] & brace.role_jsx != 0) return true;

    const token = emitter.tokens[bounds.head];
    const literal = token.kind == .block_start or token.is_punctuation(.bracket_open);

    if (literal) {
        const shut = join.closing_of(emitter, bounds.head) orelse return false;
        return emit.ahead_of(emitter, shut) == bounds.close;
    }

    if (!token.is_punctuation(.paren_open)) return false;

    const shut = join.closing_of(emitter, bounds.head) orelse return false;
    if (emit.ahead_of(emitter, shut) != bounds.close) return false;
    if (wide.element_count(emitter, .{ .close = shut, .open = bounds.head }) > 1) return true;

    const inner = emit.ahead_of(emitter, bounds.head) orelse return false;
    if (emitter.tokens[inner].kind != .block_start) return false;

    const ended = join.closing_of(emitter, inner) orelse return false;
    return emit.ahead_of(emitter, ended) == shut;
}

pub fn curried_callee_parted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!split.unsourced(emitter)) return false;

    if (emitter.tokens[step.previous].is_punctuation(.paren_open)) {
        if (cast_function(emitter, step.previous)) return true;
        return curried_callee(emitter, step.previous) != null;
    }

    if (emitter.tokens[step.position].is_punctuation(.paren_close)) {
        const open = emitter.brackets.open_of(step.position) orelse return false;
        if (cast_function(emitter, open)) return true;
        return curried_callee(emitter, open) != null;
    }

    if (emitter.depth == 0) return false;
    if (!walk.eql(emitter.tokens[step.previous].text(emitter.source), "=>")) return false;

    const expands, const tail = curried_callee(emitter, line.frame(emitter).open) orelse
        return false;

    if (!expands) return false;
    return step.previous < tail;
}

pub fn callee_chain_level(emitter: *const Emitter, leading: u32) ?u32 {
    assert(leading < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return null;
    if (emitter.depth == 0) return null;

    const arrow = emit.back_of(emitter, leading) orelse return null;
    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return null;
    if (chain_signature(emitter, leading) == null) return null;

    const head = callee_chain_head(emitter) orelse return null;
    if (head >= leading) return null;
    return lead.leveled_at(emitter, head);
}

fn callee_chain_head(emitter: *const Emitter) ?u32 {
    assert(emitter.depth > 0);
    assert(emitter.depth <= brace.nest_depth_max);

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return null;

    const called = emit.ahead_of(emitter, frame.close) orelse return null;
    if (!emitter.tokens[called].is_punctuation(.paren_open)) return null;

    const head = emit.ahead_of(emitter, frame.open) orelse return null;
    if (chain_signature(emitter, head) == null) return null;
    return head;
}

pub fn callee_chain_tail(emitter: *const Emitter, arrow: u32) bool {
    assert(arrow < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (emitter.line_first <= frame.open) return false;

    if (!curried_callee_called(emitter, frame.open)) return false;

    const body_head = emit.ahead_of(emitter, arrow) orelse return false;

    switch (emitter.tokens[body_head].kind) {
        .block_start => return false,
        .punctuation => |held| switch (held) {
            .bracket_open, .paren_open => return false,
            else => {},
        },
        else => {},
    }

    if (emitter.roles[body_head] & brace.role_jsx != 0) return false;

    var start = emit.ahead_of(emitter, frame.open) orelse return false;
    var arrows: u32 = 0;
    var tail: u32 = 0;

    for (0..arrow_chain_max) |_| {
        const signature = chain_signature(emitter, start) orelse break;

        arrows += 1;
        tail = signature[0];
        start = emit.ahead_of(emitter, tail) orelse return false;
    }

    return arrows >= 2 and tail == arrow;
}

fn chain_signature(emitter: *const Emitter, start: u32) ?struct { u32, bool } {
    assert(start < emitter.count);
    assert(emitter.policy.chain_simples);

    const head, const broken = chain_signature_head(emitter, start) orelse return null;

    if (emitter.tokens[head].kind == .identifier) {
        const arrow = emit.ahead_of(emitter, head) orelse return null;
        if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return null;
        return .{ arrow, broken };
    }

    if (!emitter.tokens[head].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, head) orelse return null;
    const after = emit.ahead_of(emitter, close) orelse return null;
    const simple = parameters_simple(emitter, .{ .close = close, .open = head });

    if (walk.eql(emitter.tokens[after].text(emitter.source), "=>")) {
        return .{ after, broken or !simple };
    }

    if (!emitter.tokens[after].is_punctuation(.colon)) return null;
    if (tern.ternary(emitter, after)) return null;
    return chain_signature_typed(emitter, .{ .after = after, .head = head }, broken or !simple);
}

fn chain_signature_head(emitter: *const Emitter, start: u32) ?struct { u32, bool } {
    assert(start < emitter.count);
    assert(emitter.policy.chain_simples);

    var head = start;

    if (walk.eql(emitter.tokens[head].text(emitter.source), "async")) {
        head = emit.ahead_of(emitter, head) orelse return null;
    }

    if (!walk.eql(emitter.tokens[head].text(emitter.source), "<")) return .{ head, false };

    const shut = join.angle_close(emitter, head) orelse return null;
    const held = emit.ahead_of(emitter, shut) orelse return null;
    return .{ held, true };
}

fn chain_signature_typed(
    emitter: *const Emitter,
    bounds: struct { after: u32, head: u32 },
    broken: bool,
) ?struct { u32, bool } {
    assert(bounds.head < bounds.after);
    assert(bounds.after < emitter.count);

    const close = join.closing_of(emitter, bounds.head) orelse return null;
    const angles = emitter.brackets.angles_at(bounds.after);
    const parameters = emit.ahead_of(emitter, bounds.head) != close;
    var depth: u32 = 0;
    var scan = bounds.after;

    for (0..core.define_scan_max) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return null;

        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            const arrow = walk.eql(emitter.tokens[scan].text(emitter.source), "=>") and
                !chain_signature_typed_arrow(emitter, scan);

            if (arrow) return .{ scan, broken or parameters };
            if (chain_signature_stops(emitter, .{ .angles = angles, .scan = scan })) return null;
        } else {}
    }

    return null;
}

fn chain_signature_typed_arrow(emitter: *const Emitter, arrow: u32) bool {
    assert(arrow < emitter.count);
    assert(emitter.policy.chain_simples);

    const after = emit.ahead_of(emitter, arrow) orelse return false;
    return emit.roled(emitter, after, brace.role_type);
}

fn chain_signature_stops(emitter: *const Emitter, bounds: struct { angles: u32, scan: u32 }) bool {
    assert(bounds.scan < emitter.count);
    assert(emitter.policy.chain_simples);

    if (emitter.brackets.angles_at(bounds.scan) > bounds.angles) return false;
    if (emitter.tokens[bounds.scan].is_punctuation(.comma)) return true;
    return emitter.tokens[bounds.scan].is_punctuation(.semicolon);
}

fn parameters_simple(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var leading = true;

    for (pair.open + 1..pair.close) |index| {
        const token = emitter.tokens[index];
        const text = token.text(emitter.source);

        if (token.kind == .comment) continue;
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;

        const guarded = leading and depth == 0;

        if (guarded) {
            if (token.kind != .identifier) return false;
            if (walk.eql(text, "this")) return false;
        }

        leading = false;

        if (bind.bracket_opens(emitter, @intCast(index))) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) {
                leading = true;
            } else if (walk.eql(text, "=")) {
                return false;
            } else {}
        } else {}
    }

    return true;
}

pub fn arrow_chains(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const chain = emitter.arrow_chain;
    if (chain.end == std.math.maxInt(u32)) return arrow_chain_opened(emitter, position);

    assert(emitter.policy.chain_simples);

    if (position == chain.close) {
        try emitter.document.push(.group_close);
        try emitter.document.push(.group_close);

        return;
    }

    if (position == chain.end) {
        emitter.arrow_chain = core.ArrowChain.empty;

        if (chain.indented) try line.closes_broken(emitter);

        try emitter.document.push(.group_close);

        return;
    }

    if (position >= chain.tail) return;
    if (emitter.depth != chain.depth) return;
    if (!walk.eql(emitter.tokens[position].text(emitter.source), "=>")) return;
    if (emitter.brackets.angles_at(position) > 0) return;

    if (chain.headed) {
        if (!chain.indented) {
            emitter.arrow_chain.indented = true;

            try line.opens_broken(emitter);
        }
    }

    if (chain.expand) {
        try emitter.document.push(.hard_line);
    } else {
        try emitter.document.push(.line);
    }
}

fn arrow_stated(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.policy.chain_simples);

    const word = emit.back_of(emitter, position) orelse return false;
    const text = emitter.tokens[word].text(emitter.source);
    if (walk.eql(text, "return")) return line.at(emitter, word) != null;
    if (!walk.eql(text, "default")) return false;

    const held = emit.back_of(emitter, word) orelse return false;
    return walk.eql(emitter.tokens[held].text(emitter.source), "export");
}

fn arrow_stated_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.arrow_chain.end == std.math.maxInt(u32));

    const walked = arrow_chain_walk_from(emitter, position) orelse return;
    if (arrow_chain_parted(emitter, .{ .arrow = walked[0], .position = position })) return;

    const start = walked[2];
    const semicolon = call.valued_semicolon(emitter, start) orelse return;
    if (!emitter.tokens[semicolon].is_punctuation(.semicolon)) return;

    const last = emit.back_of(emitter, semicolon) orelse return;
    if (last < start) return;

    const blocked = emitter.tokens[start].kind == .block_start and
        join.closing_of(emitter, start) == last;

    try arrow_headed_opens(emitter, &.{
        .tail = walked[0],
        .close = walked[1],
        .end = if (blocked) last else semicolon,
        .depth = emitter.depth,
        .expand = walked[3],
        .headed = true,
        .indented = false,
    });
}

fn arrow_branched(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.policy.chain_simples);

    const mark = emit.back_of(emitter, position) orelse return false;
    const text = emitter.tokens[mark].text(emitter.source);
    if (walk.eql(text, "?")) return !tern.optional(emitter, mark);
    if (!walk.eql(text, ":")) return false;
    return tern.ternary(emitter, mark);
}

fn arrow_branch_end(emitter: *const Emitter, start: u32) ?u32 {
    assert(start < emitter.count);
    assert(emitter.policy.chain_simples);

    if (emitter.tokens[start].kind == .block_start) return join.closing_of(emitter, start);

    var branches: u32 = 0;
    var scan = start;

    for (start..emitter.count) |_| {
        const token = emitter.tokens[scan];
        const spanned = tmpl.template_body(emitter, scan) orelse span.jsx_body(emitter, scan);

        if (spanned) |last| {
            scan = last;
        } else if (walk.is_open(token.kind)) {
            scan = join.closing_of(emitter, scan) orelse return null;
        } else {
            if (walk.is_close(token.kind)) return scan;
            if (token.is_punctuation(.comma)) return scan;
            if (token.is_punctuation(.semicolon)) return scan;

            const text = token.text(emitter.source);

            if (walk.eql(text, "?")) {
                if (!tern.optional(emitter, scan)) branches += 1;
            }

            if (token.is_punctuation(.colon)) {
                if (branches == 0) return scan;

                branches -= 1;
            }
        }

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

fn arrow_branched_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.arrow_chain.end == std.math.maxInt(u32));

    const walked = arrow_chain_walk_from(emitter, position) orelse return;
    if (arrow_chain_parted(emitter, .{ .arrow = walked[0], .position = position })) return;

    const end = arrow_branch_end(emitter, walked[2]) orelse return;

    try arrow_headed_opens(emitter, &.{
        .tail = walked[0],
        .close = walked[1],
        .end = end,
        .depth = emitter.depth,
        .expand = walked[3],
        .headed = true,
        .indented = false,
    });
}

fn arrow_operand(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth > 0);

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (emit.back_of(emitter, position) != frame.open) return false;
    if (list.calling(emitter, frame.open)) return false;

    const before = emit.back_of(emitter, frame.open) orelse return false;
    if (!span.wrapping_operator(emitter, before)) return false;

    const after = emit.ahead_of(emitter, frame.close) orelse return true;
    const token = emitter.tokens[after];
    return !token.is_punctuation(.paren_open) and !emit.is_dot(emitter, after);
}

fn arrow_operand_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth > 0);

    const frame = line.frame(emitter);
    const walked = arrow_chain_walk_from(emitter, position) orelse return;
    if (walked[2] >= frame.close) return;
    if (arrow_chain_parted(emitter, .{ .arrow = walked[0], .position = position })) return;

    const found = arrow_argument_chain_end(emitter, walked, frame.close) orelse return;

    try arrow_headed_opens(emitter, &.{
        .tail = found[0],
        .close = found[1],
        .end = found[2],
        .depth = emitter.depth,
        .expand = found[3],
        .headed = true,
        .indented = false,
    });
}

fn arrow_headed_opens(emitter: *Emitter, chain: *const core.ArrowChain) error{Overflow}!void {
    assert(chain.headed);
    assert(chain.tail < chain.end);

    emitter.arrow_chain = chain.*;

    try emitter.document.push(.group_open);
    try emitter.document.push(.group_open);
    try emitter.document.push(.group_open);
}

pub fn arrow_argument_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return;
    if (emitter.arrow_chain.end != std.math.maxInt(u32)) return;
    if (emitter.typed) return;
    if (arrow_stated(emitter, position)) return arrow_stated_opens(emitter, position);
    if (arrow_branched(emitter, position)) return arrow_branched_opens(emitter, position);
    if (emitter.depth == 0) return;
    if (arrow_operand(emitter, position)) return arrow_operand_opens(emitter, position);
    if (!list.spreads(emitter)) return;

    const frame = line.frame(emitter);
    if (frame.hugged == position) return;

    const calling = frame.kind.eql(.{ .punctuation = .paren_open }) and
        list.calling(emitter, frame.open);

    if (!calling) {
        const arrayed = frame.kind.eql(.{ .punctuation = .bracket_open }) and
            !list.bracket_lookup(emitter, frame.open);

        if (!arrayed) return;
    }

    const before = emit.back_of(emitter, position) orelse return;
    const led = before == frame.open or emitter.tokens[before].is_punctuation(.comma);
    if (!led) return;

    const walked = arrow_chain_walk_from(emitter, position) orelse return;
    if (walked[2] >= frame.close) return;
    if (arrow_chain_parted(emitter, .{ .arrow = walked[0], .position = position })) return;

    const found = arrow_argument_chain_end(emitter, walked, frame.close) orelse return;

    try arrow_headed_opens(emitter, &.{
        .tail = found[0],
        .close = found[1],
        .end = found[2],
        .depth = emitter.depth,
        .expand = found[3],
        .headed = true,
        .indented = false,
    });
}

pub fn arrow_chain_hugged(
    emitter: *const Emitter,
    bounds: struct { close: u32, head: u32 },
) ?u32 {
    assert(bounds.head < bounds.close);
    assert(bounds.close < emitter.count);

    if (arrow_chain_walk_from(emitter, bounds.head)) |walked| {
        if (arrow_chain_noted(emitter, .{ .arrow = walked[0], .position = bounds.head })) {
            return null;
        }
    }

    var start = bounds.head;

    for (0..arrow_chain_max) |_| {
        const signature = chain_signature(emitter, start) orelse break;
        const held = emit.ahead_of(emitter, signature[0]) orelse return null;
        if (chain_signature_refused(emitter, .{ .body = held, .start = start })) return null;

        start = held;
    }

    const head = call.arrow_body_coded(emitter, start);
    if (head >= bounds.close) return null;
    return arrow_chain_opener(emitter, .{ .close = bounds.close, .head = head });
}

fn chain_signature_refused(
    emitter: *const Emitter,
    bounds: struct { body: u32, start: u32 },
) bool {
    assert(bounds.start < bounds.body);
    assert(bounds.body < emitter.count);

    const headed = chain_signature_head(emitter, bounds.start) orelse return false;
    if (!emitter.tokens[headed[0]].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, headed[0]) orelse return false;
    if (call.arrow_referenced(emitter, close) == null) return false;
    if (emitter.tokens[bounds.body].kind != .block_start) return true;
    return join.closing_of(emitter, bounds.body) == emit.ahead_of(emitter, bounds.body);
}

fn arrow_chain_opener(
    emitter: *const Emitter,
    bounds: struct { close: u32, head: u32 },
) ?u32 {
    assert(bounds.head < bounds.close);
    assert(bounds.close < emitter.count);

    if (emit.roled(emitter, bounds.head, brace.role_jsx_wrap)) {
        const tail = span.jsx_body(emitter, bounds.head) orelse return null;
        const beyond = emit.ahead_of(emitter, tail) orelse return null;
        if (beyond == bounds.close) return bounds.head;
        if (!emitter.tokens[beyond].is_punctuation(.comma)) return null;
        return bounds.head;
    }

    const token = emitter.tokens[bounds.head];
    if (token.kind == .block_start) return bounds.head;

    const paired = token.is_punctuation(.paren_open);
    if (!paired) {
        if (!token.is_punctuation(.bracket_open)) return null;
    }

    const shut = join.closing_of(emitter, bounds.head) orelse return null;
    const after = emit.ahead_of(emitter, shut) orelse return null;
    if (after < bounds.close) {
        if (!emitter.tokens[after].is_punctuation(.comma)) return null;
    }

    if (!paired) return bounds.head;

    const curly = emit.ahead_of(emitter, bounds.head) orelse return null;
    if (emitter.tokens[curly].kind != .block_start) return null;

    const held = join.closing_of(emitter, curly) orelse return null;
    if (emit.ahead_of(emitter, held) != shut) return null;
    return curly;
}

fn arrow_argument_chain_end(
    emitter: *const Emitter,
    walked: struct { u32, u32, u32, bool },
    close: u32,
) ?struct { u32, u32, u32, bool } {
    assert(walked[0] < walked[2]);
    assert(walked[2] < close);
    assert(close < emitter.count);

    const start = walked[2];
    var depth: u32 = 0;
    var scan = start;

    while (scan < close) {
        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or walk.substituting(emitter.source, token);
        const closes = walk.is_close(token.kind);

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) break;
        } else {}

        scan += 1;
    }

    const last = emit.back_of(emitter, scan) orelse return null;
    if (last < start) return null;
    if (emitter.tokens[last].kind == .comment) return null;

    const blocked = emitter.tokens[start].kind == .block_start and
        join.closing_of(emitter, start) == last;

    const end = if (blocked) last else scan;
    return .{ walked[0], walked[1], end, walked[3] };
}

fn arrow_chain_opened(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.arrow_chain.end == std.math.maxInt(u32));

    const found = arrow_chain_at(emitter, position) orelse
        arrow_property_chain_at(emitter, position) orelse return;

    assert(emitter.policy.chain_simples);
    assert(position < found[0]);

    emitter.arrow_chain = .{
        .tail = found[0],
        .close = found[1],
        .end = found[2],
        .depth = emitter.depth,
        .expand = found[3],
        .headed = false,
        .indented = true,
    };

    try emitter.document.push(.group_open);
    try emitter.document.push(.group_open);
    try line.opens_broken(emitter);
    try emitter.document.push(.line);
    try emitter.document.push(.group_open);
}

pub fn arrow_chain_overdue(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const chain = emitter.arrow_chain;
    if (chain.end == std.math.maxInt(u32)) return;

    const closing = chain.end == position and emitter.depth == chain.depth;

    if (!closing) {
        if (chain.end >= position) return;
    }

    emitter.arrow_chain = core.ArrowChain.empty;

    if (chain.indented) try line.closes_broken(emitter);

    try emitter.document.push(.group_close);
}

pub fn property_chain_closed(emitter: *Emitter, start: u32, form: core.Wrap) error{Overflow}!void {
    assert(start < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.wrapped[emitter.wraps_owed].wrap == form);

    const chain = emitter.arrow_chain;

    if (!own.chain_tailed(emitter, start, form)) return;
    if (chain.end == std.math.maxInt(u32)) return;

    const ended = emitter.tokens[chain.end].is_punctuation(.comma) or
        emitter.tokens[chain.end].is_punctuation(.colon) or
        walk.is_close(emitter.tokens[chain.end].kind);

    if (!ended) return;

    emitter.arrow_chain = core.ArrowChain.empty;

    if (chain.indented) try line.closes_broken(emitter);

    try emitter.document.push(.group_close);
}

pub fn arrow_chain_joined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const chain = emitter.arrow_chain;
    if (chain.end == std.math.maxInt(u32)) return false;
    if (position > chain.tail) return false;
    return emitter.depth == chain.depth;
}

const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const curry = @import("curry.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const jsx = @import("jsx.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const semi = @import("semi.zig");
const sole = @import("sole.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const Emitter = core.Emitter;
const Span = @import("../../stdx.zig").bounded.Span;
const binary_operator_max: u32 = 64;
const case_scan_max: u32 = 256;
const cast_ends: []const []const u8 = &.{ "false", "null", "super", "this", "true" };
const cast_heads: []const []const u8 = &.{ "async", "class", "function" };
const cast_scan_max: u32 = 256;
const cast_stops: []const []const u8 = &.{ ",", ";", "=>" };
const cast_template_max: u32 = 16;
const cast_words: []const []const u8 = &.{ "as", "satisfies" };
const clause_scan_max: u32 = 1024;
const enum_scan_max: u32 = 256;
const logical_level_max: u32 = 3;
const logical_words: []const []const u8 = &.{ "&&", "||", "??" };
const unary_words: []const []const u8 = &.{ "!", "+", "-", "~", "await", "typeof", "void" };

pub fn wraps(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == core.wrap_depth_max) return;
    if (tmpl.holed(emitter)) return;
    if (tmpl.template_piece(emitter, position)) return;
    if (emitter.cast_wrapped == position) return;

    const close, const wrap, const operand = wraps_run(emitter, position) orelse return;

    const flat = operand == core.nest_none and wrap == .paired and
        own.grouped_flat(emitter, position);

    const nest = if (flat) core.nest_flat else operand;

    try wrap_opened(emitter, .{ .close = close, .position = position }, wrap, nest);

    for (0..core.wrap_depth_max) |_| {
        if (emitter.wraps_owed == core.wrap_depth_max) break;

        const end, const kind = run_operand_head(emitter, position) orelse break;

        try wrap_opened(emitter, .{ .close = end, .position = position }, .argued, kind);
    }
}

fn wraps_run(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap, u8 } {
    assert(position < emitter.count);
    assert(emitter.wraps_owed < core.wrap_depth_max);

    if (wraps_found(emitter, position)) |found| return .{ found[0], found[1], core.nest_none };
    if (run_operand_wrap(emitter, position)) |found| return .{ found[0], .argued, found[1] };
    if (clause_wrap(emitter, position)) |found| return .{ found[0], .argued, found[1] };

    const found = wraps_settled(emitter, position) orelse return null;
    return .{ found[0], found[1], core.nest_none };
}

fn wraps_found(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.wraps_owed < core.wrap_depth_max);

    if (jsx.wrapped(emitter, position)) |found| return found;
    if (span.wrapping(emitter, position)) |close| return .{ close, .parens };
    if (cast_wrapped(emitter, position)) |close| return .{ close, .parens };
    if (extended_wrapped(emitter, position)) |close| return .{ close, .parens };
    if (call.arrow_wrapped(emitter, position)) |found| return found;
    if (own.assign_wrap(emitter, position)) |found| return found;
    if (own.value_wrap(emitter, position)) |found| return found;
    return span.operand_wrap(emitter, position);
}

fn wraps_settled(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.wraps_owed < core.wrap_depth_max);

    if (span.statement_wrap(emitter, position)) |found| return found;
    if (jsx.run_wrap(emitter, position)) |found| return found;
    if (enum_wrap(emitter, position)) |found| return found;
    if (case_wrap(emitter, position)) |found| return found;
    return iterate_wrap(emitter, position);
}

fn wrap_opened(
    emitter: *Emitter,
    cursor: core.Cursor,
    wrap: core.Wrap,
    nest: u8,
) error{Overflow}!void {
    assert(cursor.position < emitter.count);
    assert(emitter.wraps_owed < core.wrap_depth_max);
    assert(cursor.close < emitter.count);
    assert(nest <= core.nest_bare);
    if (nest == core.nest_flat) assert(wrap == .paired);

    const floored: struct { u32, u32 } = if (nest == core.nest_none)
        wrap_floor(emitter, cursor, wrap)
    else
        .{ call.binary_floor(emitter, .{ .close = cursor.close, .head = cursor.position }), 0 };

    const opens: u32 = if (walk.is_open(emitter.tokens[cursor.position].kind)) 1 else 0;
    const owed = emitter.wraps_owed;

    core.wrap_slot_reset(emitter, owed);

    emitter.wrapped[owed] = .{
        .close = cursor.close,
        .wrap = wrap,
        .depth = emitter.depth - opens,
        .floor = floored[0],
        .start = cursor.position,
    };

    emitter.wraps_armed[owed] = wrap != .argued and !sole.run_casted(emitter, cursor.position);
    emitter.wraps_nested[owed] = nest;
    emitter.wraps_indent[owed] = emitter.indent;
    emitter.wraps_heavy[owed] = floored[1];
    emitter.wraps_width[owed] = wrap_width(emitter, cursor, wrap);
    emitter.wraps_owed += 1;

    if (nest == core.nest_right) return;

    if (wrap == .paired) {
        if (nest == core.nest_flat) return;

        if (paired_led(emitter, cursor)) |first| {
            emitter.wraps_inner[owed] = first;

            return;
        }

        try emitter.document.push(.group_open);

        return;
    }

    try wrap_opened_grouped(emitter, .{ .floor = floored[0], .position = cursor.position }, wrap);
}

fn paired_led(emitter: *const Emitter, cursor: core.Cursor) ?u32 {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    if (!emitter.policy.chain_simples) return null;
    if (emitter.tokens[cursor.position].kind != .comment) return null;

    const first = line.coding(emitter, cursor.position) orelse return null;
    return if (first < cursor.close) first else null;
}

fn wrap_width(emitter: *const Emitter, cursor: core.Cursor, wrap: core.Wrap) u32 {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);
    assert(emitter.wrapped[emitter.wraps_owed].wrap == wrap);

    switch (wrap) {
        .bodied, .hugged, .parens => return span.printed_columns(
            emitter,
            .{ .from = cursor.position, .to = cursor.close },
        ),
        else => return 0,
    }
}

fn wrap_opened_hugs(emitter: *Emitter, position: u32, wrap: core.Wrap) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed > 0);

    if (wrap == .hugged) try hug_marked(emitter, position);

    if (wrap == .bodied) {
        if (cast_arrow_hugged(emitter)) try emitter.document.push(.hugs);
    }
}

fn wrap_opened_grouped(
    emitter: *Emitter,
    bounds: struct { floor: u32, position: u32 },
    wrap: core.Wrap,
) error{Overflow}!void {
    assert(bounds.position < emitter.count);
    assert(emitter.wraps_owed > 0);
    assert(bounds.floor < std.math.maxInt(u32));
    assert(emitter.wrapped[emitter.wraps_owed - 1].wrap == wrap);

    try wrap_opened_hugs(emitter, bounds.position, wrap);

    const casted = wrap == .parens and cast_wrapped(emitter, bounds.position) != null;
    const opening = if (casted) emitter.opening else emitter.spacing;

    if (!own.chain_tailed(emitter, bounds.position, wrap)) try emitter.document.push(.group_open);

    switch (wrap) {
        .parens, .tagged => try emitter.document.push(.{ .if_broken = opening }),
        else => {},
    }

    if (wrap != .argued) try line.opens_broken(emitter);

    if (wrap == .argued) {
        if (bounds.floor != call.binary_level_max) try emitter.document.push(.group_open);

        return;
    }

    switch (wrap) {
        .parens, .tagged, .tagging, .valued => {},
        else => return wrap_opened_lined(
            emitter,
            .{ .floor = bounds.floor, .position = bounds.position },
            wrap,
        ),
    }

    const lined = wrap == .parens and !casted and tail_lined(emitter);

    if (wrap == .valued) {
        try emitter.document.push(.line);
    } else if (lined) {
        try emitter.document.push(.hard_line);
    } else {
        try emitter.document.push(.soft_line);
    }

    switch (wrap) {
        .tagged, .tagging => return,
        else => {},
    }

    if (bounds.floor != call.binary_level_max) {
        const deferring = wrap == .parens or wrap == .valued;

        if (deferring) {
            const at = emitter.wraps_owed - 1;

            if (deferred_inner_group(emitter, .{ .at = at, .position = bounds.position })) |first| {
                emitter.wraps_inner[at] = first;

                return;
            }
        }

        try emitter.document.push(.group_open);
    }
}

fn tail_lined(emitter: *const Emitter) bool {
    assert(emitter.wraps_owed > 0);
    assert(emitter.count == emitter.tokens.len);

    const close = emitter.wrapped[emitter.wraps_owed - 1].close;
    if (emitter.tokens[close].kind != .comment) return false;
    if (close == 0) return false;

    const text = emitter.tokens[close].text(emitter.source);
    if (std.mem.startsWith(u8, text, "//")) return true;
    if (std.mem.findScalar(u8, text, '\n') != null) return true;
    return body.parts_at(emitter, .{ .position = close, .previous = close - 1 });
}

fn deferred_inner_group(emitter: *const Emitter, bounds: struct { at: u32, position: u32 }) ?u32 {
    assert(bounds.at < emitter.wraps_owed);
    assert(bounds.position < emitter.count);

    const ahead = emit.ahead_of(emitter, bounds.position) orelse return null;
    if (emitter.tokens[ahead].kind != .comment) return null;

    const first = line.coding(emitter, bounds.position) orelse return null;
    if (first >= emitter.wrapped[bounds.at].close) return null;
    return first;
}

pub fn inner_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    for (0..emitter.wraps_owed) |index| {
        if (emitter.wraps_inner[index] != position) continue;

        emitter.wraps_inner[index] = 0;

        try emitter.document.push(.group_open);
    }
}

fn wrap_opened_lined(
    emitter: *Emitter,
    bounds: struct { floor: u32, position: u32 },
    wrap: core.Wrap,
) error{Overflow}!void {
    assert(bounds.position < emitter.count);
    assert(emitter.wraps_owed > 0);
    assert(emitter.wrapped[emitter.wraps_owed - 1].wrap == wrap);

    const expanded = wrap == .bodied and
        (asserted_expanded(
            emitter,
            bounds.position,
        ) or curry.callee_chain_tail(emitter, bounds.position));

    if (expanded) {
        try emitter.document.push(.hard_line);
    } else {
        try emitter.document.push(.line);
    }

    if (wrap != .bodied) return;
    if (bounds.floor == call.binary_level_max) return;

    try emitter.document.push(.group_open);
}

fn cast_arrow_hugged(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.wraps_owed > 0);

    if (emitter.depth < 2) return false;

    const frame = emitter.nest[emitter.depth - 1];
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (frame.spread != null) return false;
    if (frame.close <= frame.open) return false;

    const outer = emitter.nest[emitter.depth - 2];
    if (outer.hugged != frame.open) return false;
    if (!list.calling(emitter, outer.open)) return false;
    return span.spread_casted(emitter, .{ .close = frame.close, .open = frame.open });
}

fn hug_marked(emitter: *Emitter, arrow: u32) error{Overflow}!void {
    assert(arrow < emitter.count);
    assert(emitter.wraps_owed > 0);

    const ahead = emit.ahead_of(emitter, arrow);
    const spaced = if (ahead) |held| tern.ternary_owns(emitter, held) else false;

    if (spaced) try emitter.document.push(.space);

    try emitter.document.push(.hugged);
}

fn asserted_expanded(emitter: *const Emitter, arrow: u32) bool {
    assert(arrow < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angle = emit.ahead_of(emitter, arrow) orelse return false;
    if (!walk.eql(emitter.tokens[angle].text(emitter.source), "<")) return false;
    if (emitter.roles[angle] & (brace.role_jsx | brace.role_jsx_tag) != 0) return false;

    const close = join.angle_close(emitter, angle) orelse return false;
    const curly = emit.ahead_of(emitter, close) orelse return false;
    if (emitter.tokens[curly].kind != .block_start) return false;

    const held = emit.ahead_of(emitter, curly) orelse return false;
    return body.parts_at(emitter, .{ .position = held, .previous = curly });
}

fn run_operand_head(emitter: *const Emitter, position: u32) ?struct { u32, u8 } {
    assert(position < emitter.count);
    assert(emitter.wraps_owed > 0);

    const wrapped = emitter.wrapped[emitter.wraps_owed - 1];

    const floor = if (wrapped.floor == call.binary_level_max)
        call.binary_floor(emitter, .{ .close = wrapped.close, .head = position })
    else
        wrapped.floor;

    if (wrapped.start != position) return null;

    switch (wrapped.wrap) {
        .argued, .paired => {},
        else => return null,
    }

    if (floor == 0) return null;
    if (floor == call.binary_level_max) return null;
    if (emitter.tokens[position].kind == .comment) return null;
    return operand_run(emitter, .{ .close = wrapped.close, .floor = floor, .position = position });
}

fn operand_run(
    emitter: *const Emitter,
    bounds: struct { close: u32, floor: u32, position: u32 },
) ?struct { u32, u8 } {
    assert(bounds.position < emitter.count);
    assert(bounds.floor < call.binary_level_max);
    assert(bounds.close < emitter.count);

    const end = operand_run_end(
        emitter,
        .{ .close = bounds.close, .floor = bounds.floor, .position = bounds.position },
    );
    if (end <= bounds.position) return null;
    if (!own.valued_binary(emitter, .{ .head = bounds.position, .stop = end })) return null;

    const trailed = operand_run_trailed(emitter, end);
    const plain = !trailed and
        operand_run_plain(emitter, .{ .end = end, .position = bounds.position });
    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const ranked = span.operand_ranked(
        emitter,
        .{ .head = bounds.position, .stop = end },
        &ranks,
    ) orelse return null;

    if (!plain) return null;

    for (ranks[0..ranked]) |pair| {
        if (pair[1] <= bounds.floor) return null;
    }

    const operator = ranks[0][0];
    const logical = ranks[0][1] <= logical_level_max;

    const righted = ranked == 1 and (bounds.floor <= logical_level_max) != logical and
        !operand_side_run(emitter, .{ .from = bounds.position, .to = operator }, logical) and
        !operand_side_run(emitter, .{ .from = operator, .to = end + 1 }, logical);

    return .{ end, if (righted) core.nest_right else core.nest_chain };
}

fn operand_run_end(
    emitter: *const Emitter,
    bounds: struct { close: u32, floor: u32, position: u32 },
) u32 {
    assert(bounds.position < emitter.count);
    assert(bounds.close < emitter.count);
    assert(bounds.floor < std.math.maxInt(u32));

    var depth: u32 = 0;
    var end = bounds.position;
    var scan = bounds.position;

    while (scan <= bounds.close) {
        if (call.spanned_body(emitter, scan)) |stop| {
            assert(stop >= scan);

            end = stop;
            scan = stop + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) break;

            depth -= 1;
        } else if (depth == 0) {
            if (scan > bounds.position) {
                if (call.binary_floored(
                    emitter,
                    .{ .floor = bounds.floor, .position = scan },
                )) break;
            }
        } else {}

        end = scan;
        scan += 1;
    }

    return end;
}

pub fn operand_run_trailed(emitter: *const Emitter, end: u32) bool {
    assert(end < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const ahead = emit.ahead_of(emitter, end) orelse return false;
    const noted = emitter.tokens[ahead].kind == .comment;

    if (!noted) {
        if (emitter.policy.chain_simples) return false;
    }

    const held = if (noted)
        ahead
    else
        emit.ahead_of(emitter, ahead) orelse return false;

    if (emitter.tokens[held].kind != .comment) return false;

    const before = emit.back_of(emitter, held) orelse return true;
    return !body.parts_at(emitter, .{ .position = held, .previous = before });
}

fn operand_run_plain(emitter: *const Emitter, bounds: struct { end: u32, position: u32 }) bool {
    assert(bounds.position <= bounds.end);
    assert(bounds.end < emitter.count);

    for (bounds.position..bounds.end + 1) |index| {
        const held: u32 = @intCast(index);

        switch (emitter.tokens[held].kind) {
            .comment => {
                if (!comment.block_comment(emitter, held)) return false;
            },
            .block_start => {
                if (split.unsourced(emitter)) continue;
                if (body.bodied_brace(emitter, held)) return false;
                if (call.object_parted(emitter, held)) return false;
            },
            else => {},
        }
    }

    return true;
}

fn run_operand_wrap(emitter: *const Emitter, position: u32) ?struct { u32, u8 } {
    assert(position < emitter.count);
    assert(emitter.wraps_owed < core.wrap_depth_max);

    if (!emitter.policy.binary_lines) return null;

    if (emitter.wraps_owed == 0) return null;

    const wrapped = emitter.wrapped[emitter.wraps_owed - 1];

    const seat = switch (wrapped.wrap) {
        .parens, .valued, .bodied => true,
        else => false,
    };

    const reseated = wrapped.floor == call.binary_level_max and seat;
    var floor = wrapped.floor;

    if (reseated) {
        const ahead = emit.ahead_of(emitter, wrapped.start) orelse return null;
        floor = call.binary_floor(emitter, .{ .close = wrapped.close, .head = ahead });
    }

    if (!run_operand_opens(
        emitter,
        .{ .floor = floor, .position = position },
        wrapped,
    )) return null;

    var previous = emit.back_of(emitter, position) orelse return null;

    for (0..emitter.count) |_| {
        if (emitter.tokens[previous].kind != .comment) break;

        previous = emit.back_of(emitter, previous) orelse return null;
    }

    const opens = call.binary_floored(emitter, .{ .floor = floor, .position = previous }) or
        (previous == wrapped.start and seat);

    if (!opens) return null;
    return operand_run(emitter, .{ .close = wrapped.close, .floor = floor, .position = position });
}

fn run_operand_opens(
    emitter: *const Emitter,
    bounds: struct { floor: u32, position: u32 },
    wrapped: core.Wrapped,
) bool {
    assert(bounds.position < emitter.count);
    assert(emitter.wraps_owed > 0);
    assert(wrapped.start < emitter.count);

    const opens: u32 = if (walk.is_open(emitter.tokens[bounds.position].kind)) 1 else 0;

    switch (wrapped.wrap) {
        .argued, .paired, .parens, .valued, .bodied => {},
        else => return false,
    }

    if (bounds.floor == 0) return false;
    if (bounds.floor == call.binary_level_max) return false;
    if (wrapped.depth != emitter.depth - opens) return false;
    if (bounds.position <= wrapped.start) return false;
    if (bounds.position >= wrapped.close) return false;
    return emitter.tokens[bounds.position].kind != .comment;
}

pub fn cast_wrapped(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const text = emitter.tokens[position].text(emitter.source);
    if (!walk.eql(text, ">")) return null;

    const open = cast_open(emitter, position) orelse return null;
    const head = emit.ahead_of(emitter, position) orelse return null;
    const valued = emit.code_onward(emitter, head) orelse return null;
    const kind = emitter.tokens[valued].kind;

    assert(open < position);

    if (walk.is_open(kind)) {
        if (!cast_parenthesized_value(emitter, valued)) return null;
    }

    if (kind == .block_start) return null;
    if (worded(cast_heads, emitter.tokens[valued].text(emitter.source))) return null;

    const close = cast_operand_end(emitter, head);
    const hard = cast_hard_fits(emitter, .{ .close = close, .head = head, .open = open });

    if (cast_worded(emitter, .{ .close = close, .head = head })) return null;
    if (hard) return null;
    if (tern.ternary_wrapped(emitter)) return close;
    if (cast_flat_fits(emitter, .{ .close = close, .open = open })) return null;
    if (!cast_paren_fits(emitter, .{ .close = position, .open = open })) return null;
    if (span.object_inline(emitter, .{ .head = head, .stop = close })) emitter.unsettled.* = true;
    return close;
}

fn extended_wrapped(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!split.unsourced(emitter)) return null;
    if (!line.word_is(emitter, position, &.{"extends"})) return null;
    if (emit.roled(emitter, position, brace.role_type)) return null;

    const head = emit.ahead_of(emitter, position) orelse return null;
    if (emitter.tokens[head].is_punctuation(.paren_open)) return null;

    const equals = extended_assign(emitter, position) orelse return null;
    if (!assign_stated(emitter, equals)) return null;

    var end = head;

    for (0..core.define_scan_max) |_| {
        if (walk.is_open(emitter.tokens[end].kind)) {
            end = join.closing_of(emitter, end) orelse return null;
        }

        const after = emit.ahead_of(emitter, end) orelse return null;
        if (emitter.tokens[after].kind == .comment) return null;
        if (emitter.tokens[after].kind == .block_start) return end;
        if (line.word_is(emitter, after, &.{"implements"})) return end;

        end = after;
    }

    return null;
}

fn extended_assign(emitter: *const Emitter, extends: u32) ?u32 {
    assert(extends < emitter.count);
    assert(line.word_is(emitter, extends, &.{"extends"}));

    var word = emit.back_of(emitter, extends) orelse return null;
    if (emitter.tokens[word].kind == .comment) return null;

    if (!line.word_is(emitter, word, &.{"class"})) {
        word = emit.back_of(emitter, word) orelse return null;
        if (!line.word_is(emitter, word, &.{"class"})) return null;
    }

    const equals = emit.back_of(emitter, word) orelse return null;
    return if (emitter.tokens[equals].is_punctuation(.assign)) equals else null;
}

fn assign_stated(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.tokens[equals].is_punctuation(.assign));

    if (emitter.depth > 0) {
        const frame = line.frame(emitter);
        if (frame.kind != .block_start) return false;
        if (semi.classed_head(emitter, frame.open)) return false;
    }

    const head = edge.statement_head(emitter, equals) orelse return false;
    var scan = head;

    while (scan < equals) {
        if (emitter.tokens[scan].kind != .identifier) return false;

        scan = emit.ahead_of(emitter, scan) orelse return false;
        if (scan == equals) return true;
        if (!emit.is_dot(emitter, scan)) return false;

        scan = emit.ahead_of(emitter, scan) orelse return false;
    }

    return false;
}

fn cast_operand_end(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var start = head;

    for (0..cast_template_max) |_| {
        const whole = tmpl.template_whole(emitter, start) orelse start;
        const chained = link.chain_stop(emitter, whole);
        const stop = chained orelse link.chain_compared_stop(emitter, whole) orelse whole;
        const after = emit.ahead_of(emitter, stop) orelse return stop;
        if (tmpl.template_whole(emitter, after) == null) return stop;

        start = after;
    }

    return start;
}

fn cast_lead(emitter: *const Emitter, open: u32) struct { u32, u32 } {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (lead.spread(emitter, open)) |found| return found;
    if (join.line_lead(emitter, open)) |found| return found;
    return .{ emitter.line_first, emitter.printed };
}

fn cast_paren_fits(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const from, const level = cast_lead(emitter, pair.open);
    if (from > pair.open) return true;

    return (level + cast_spread_levels(emitter)) * emitter.options.indent_width +
        span.printed_columns(
            emitter,
            .{ .from = from, .to = pair.close },
        ) < emitter.options.line_width;
}

fn cast_spread_levels(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    return lead.spread_levels(emitter) + lead.chain_levels(emitter);
}

pub fn cast_paren_edge(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (emitter.tokens[step.position].kind == .comment) return false;
    if (emitter.tokens[step.previous].kind == .comment) return false;

    if (emitter.tokens[step.position].is_punctuation(.paren_close)) {
        const open = emitter.brackets.open_of(step.position) orelse return false;

        assert(open < step.position);

        return cast_value_paren(emitter, open);
    }

    return cast_value_paren(emitter, step.previous);
}

fn cast_value_paren(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const close = emit.back_of(emitter, open) orelse return false;
    const text = emitter.tokens[close].text(emitter.source);

    assert(close < open);

    if (!walk.eql(text, ">")) return false;
    if (cast_open(emitter, close) == null) return false;
    return cast_paren(emitter, open);
}

pub fn cast_open(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.angle_types) return null;
    if (!emitter.policy.return_parens) return null;

    const depth = emitter.brackets.angles_at(close);
    var scan = close;

    for (0..cast_scan_max) |_| {
        scan = emit.back_of(emitter, scan) orelse return null;

        const kind = emitter.tokens[scan].kind;
        const closes = walk.is_close(kind) or kind == .block_end;

        if (closes) {
            scan = emitter.brackets.open_of(scan) orelse return null;

            continue;
        }

        if (emitter.brackets.angles_at(scan) >= depth) continue;
        return cast_opened(emitter, scan);
    }

    return null;
}

fn cast_opened(emitter: *const Emitter, scan: u32) ?u32 {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[scan].text(emitter.source), "<")) return null;
    if (emitter.roles[scan] & (brace.role_jsx | brace.role_jsx_tag) != 0) return null;

    const typed = emitter.brackets.code_after(scan) orelse return null;
    if (emitter.roles[typed] & brace.role_type == 0) return null;

    const held = join.coded_before(emitter, scan) orelse return scan;
    if (walk.eql(emitter.tokens[held].text(emitter.source), "?.")) return null;
    if (edge.statement_ended(emitter, held)) return scan;
    if (cast_ended(emitter, held)) return null;
    if (line.nonnull_ended(emitter, held)) return null;
    if (worded(cast_heads, emitter.tokens[held].text(emitter.source))) return null;
    return scan;
}

pub fn logical_tail(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const kind = emitter.tokens[position].kind;
    const opens = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
    if (!opens) return false;

    const held = emit.back_of(emitter, position) orelse return false;

    assert(held < position);

    if (!worded(logical_words, emitter.tokens[held].text(emitter.source))) return false;

    const close = join.closing_of(emitter, position) orelse return false;

    assert(close > position);

    if (emit.ahead_of(emitter, position) == close) return false;

    const after = emit.ahead_of(emitter, close) orelse return true;
    const shut = emitter.tokens[after].kind;
    if (walk.is_close(shut)) return true;
    if (shut == .block_end) return true;
    if (worded(logical_words, emitter.tokens[after].text(emitter.source))) return true;

    if (emitter.policy.chain_simples) {
        if (shut.eql(.{ .punctuation = .colon })) return kind == .block_start;
    }

    return shut.eql(.{ .punctuation = .comma }) or shut.eql(.{ .punctuation = .semicolon });
}

pub fn wrapped_close(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position <= emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    try wrapped_close_above(emitter, .{ .floor = 0, .position = position });
    try inner_closes(emitter, position);
}

pub fn wrapped_close_above(
    emitter: *Emitter,
    bounds: struct { floor: u32, position: u32 },
) error{Overflow}!void {
    assert(bounds.position <= emitter.count);
    assert(bounds.floor <= core.wrap_depth_max);

    while (emitter.wraps_owed > bounds.floor) {
        if (bounds.position <= emitter.wrapped[emitter.wraps_owed - 1].close) break;

        emitter.wraps_owed -= 1;

        try wrap_closed(emitter, bounds.position);
    }

    assert(emitter.wraps_owed <= core.wrap_depth_max);
}

fn inner_closes(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position <= emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return;
    if (position == emitter.count) return;
    if (emitter.tokens[position].kind != .comment) return;

    const at = emitter.wraps_owed - 1;
    const wrapped = emitter.wrapped[at];
    if (wrapped.wrap != .parens) return;
    if (wrapped.floor == call.binary_level_max) return;
    if (emitter.wraps_inner[at] != 0) return;
    if (emitter.tokens[wrapped.close].kind != .comment) return;

    const next = line.coding(emitter, position) orelse emitter.count;
    if (next <= wrapped.close) return;

    emitter.wraps_inner[at] = position;

    try emitter.document.push(.group_close);
}

fn wrap_closed(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position <= emitter.count);
    assert(emitter.wraps_owed < core.wrap_depth_max);

    const owed = emitter.wraps_owed;
    const wrapped = emitter.wrapped[owed];
    const wrap = wrapped.wrap;

    switch (wrap) {
        .membered, .paired => {},
        else => emitter.wraps_ended = position,
    }

    if (wrap == .paired) {
        if (emitter.wraps_tested[owed]) try line.closes_broken(emitter);
        if (emitter.wraps_nested[owed] != core.nest_flat) try emitter.document.push(.group_close);

        return;
    }

    if (emitter.wraps_nested[owed] == core.nest_right) {
        if (!emitter.wraps_armed[owed]) return;

        try line.closes_broken(emitter);
        try emitter.document.push(.group_close);

        return;
    }

    if (wrap == .nested) {
        try emitter.document.push(.{ .if_flat = emitter.closing });
        try ternary_dealigned(emitter, wrap);
        try line.closes_broken(emitter);
        try emitter.document.push(.@"align");

        return;
    }

    if (wrap == .parens) try line.level(emitter, emitter.wraps_indent[owed]);

    switch (wrap) {
        .argued, .parens, .valued, .bodied => {
            if (wrapped.floor != call.binary_level_max) {
                if (emitter.wraps_inner[owed] == 0) {
                    try emitter.document.push(.group_close);
                } else {
                    emitter.wraps_inner[owed] = 0;
                }
            }
        },
        else => {},
    }

    try wrap_closed_finished(emitter, position, wrapped);
}

fn wrap_closed_finished(
    emitter: *Emitter,
    position: u32,
    wrapped: core.Wrapped,
) error{Overflow}!void {
    assert(position <= emitter.count);
    assert(emitter.wraps_owed < core.wrap_depth_max);
    assert(wrapped.start < emitter.count);

    const wrap = wrapped.wrap;
    const stepped = close_stepped(emitter, .{ .position = position, .start = wrapped.start }, wrap);
    const parenthesized = wrap == .linked or wrap == .parens or wrap == .tagged;
    const softened = stepped or parenthesized;

    try ternary_dealigned(emitter, wrap);

    if (wrap != .tagging) {
        if (emitter.wraps_armed[emitter.wraps_owed]) try line.closes_broken(emitter);
    }

    if (wrap == .hugged) try emitter.document.push(.{ .hugging = hug_separator(emitter, wrapped) });
    if (softened) try emitter.document.push(.soft_line);

    if (wrap == .tagging) {
        try emitter.document.push(.dedent);
        try emitter.document.push(.hard_line);
    }

    if (parenthesized) try jsx.parens_closing(emitter, wrap, wrapped.floor);

    if (wrap == .tagging) {
        try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.closing } });
    }

    if (!groupless(emitter, wrapped.start, wrap)) try emitter.document.push(.group_close);

    try wrap_finished(emitter, wrapped.start, wrap);
}

fn case_wrap(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed > 0) return null;
    if (!emitter.policy.binary_lines) return null;

    const word = emit.back_of(emitter, position) orelse return null;
    if (word != emitter.line_first) return null;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "case")) return null;

    const colon = case_colon(emitter, position) orelse return null;
    const stop = emit.back_of(emitter, colon) orelse return null;
    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });

    if (stop <= position) return null;

    const ranked = span.operand_ranked(emitter, .{ .head = position, .stop = stop }, &ranks) orelse
        return null;
    if (ranked == 0) return null;

    const room = emitter.printed * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = word, .to = colon });

    if (room <= emitter.options.line_width) return null;
    return .{ stop, .argued };
}

fn case_colon(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.wraps_owed == 0);

    var branches: u32 = 0;
    var depth: u32 = 0;
    var scan = position;

    for (0..case_scan_max) |_| {
        const token = emitter.tokens[scan];
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            const question = walk.eql(token.text(emitter.source), "?");

            if (question) {
                if (!tern.optional(emitter, scan)) branches += 1;
            } else if (token.is_punctuation(.colon)) {
                if (branches == 0) return scan;

                branches -= 1;
            } else {}
        } else {}

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

pub fn condition_led(emitter: *const Emitter, start: u32) bool {
    assert(start < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const open = emit.back_of(emitter, start) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const word = emit.back_of(emitter, open) orelse return false;
    return condition_headed(emitter, word);
}

fn condition_headed(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!line.word_is(emitter, word, &.{ "if", "while" })) return false;

    const before = emit.back_of(emitter, word) orelse return true;
    return !emit.is_dot(emitter, before);
}

fn clause_wrap(emitter: *const Emitter, position: u32) ?struct { u32, u8 } {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!emitter.policy.binary_lines) return null;
    if (emitter.depth == 0) return null;

    for (0..emitter.wraps_owed) |held| {
        if (emitter.wrapped[held].depth >= emitter.depth) return null;
    }

    const frame = line.frame(emitter);
    const kind = emitter.tokens[position].kind;

    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return null;
    if (kind == .comment) return null;

    if (kind == .keyword) {
        const operand = line.word_is(emitter, position, emitter.policy.operand_words);
        if (!operand) return null;
    }

    const before = emit.back_of(emitter, position) orelse return null;

    if (before != frame.open) {
        if (!emitter.tokens[before].is_punctuation(.semicolon)) return null;
    }

    const lead_at = emit.back_of(emitter, frame.open) orelse return null;
    const tested = condition_headed(emitter, lead_at);

    if (tested) {
        const tail = emit.back_of(emitter, frame.close) orelse return null;
        if (own.line_comment(emitter, tail)) return null;
    } else {
        if (!walk.eql(emitter.tokens[lead_at].text(emitter.source), "for")) return null;
        if (!clause_semied(emitter, .{ .close = frame.close, .open = frame.open })) return null;
    }

    return clause_wrap_run(emitter, .{ .close = frame.close, .position = position });
}

fn clause_wrap_run(emitter: *const Emitter, cursor: core.Cursor) ?struct { u32, u8 } {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    const end = bind.clause_stop(emitter, cursor);
    const stop = emit.back_of(emitter, end) orelse return null;
    if (stop < cursor.position) return null;

    const bound = line.word_is(emitter, cursor.position, emitter.policy.binder_words);
    const sequenced = !bound and
        clause_sequenced(emitter, .{ .head = cursor.position, .stop = stop });

    if (!sequenced) {
        const binary = own.valued_binary(emitter, .{ .head = cursor.position, .stop = stop }) and
            !clause_assigns(emitter, .{ .head = cursor.position, .stop = stop });

        if (!binary) return null;
    }

    const semied: u32 = if (end < cursor.close) 1 else 0;

    const room = (header_led(emitter) + 1) * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = cursor.position, .to = stop }) + semied;

    const nest = if (sequenced) core.nest_none else core.nest_bare;
    const forced = span.spread_breaks(emitter, .{ .from = cursor.position, .to = stop });
    if (forced) return .{ stop, nest };
    if (room > emitter.options.line_width) return .{ stop, nest };
    return null;
}

fn clause_semied(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    const stop = @min(pair.close, pair.open + 1 + clause_scan_max);

    for (pair.open + 1..stop) |index| {
        const kind = emitter.tokens[index].kind;
        const opens = bind.bracket_opens(emitter, @intCast(index));
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .semicolon })) return true;
        } else {}
    }

    return false;
}

fn clause_assigns(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (own.assign_operator(emitter, scan)) return true;
        } else {}
    }

    return false;
}

fn iterate_wrap(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed > 0) return null;
    if (!emitter.policy.binary_lines) return null;
    if (emitter.depth == 0) return null;

    const kind = emitter.tokens[position].kind;

    if (walk.is_open(kind)) {
        if (emitter.depth < 2) return null;
    }

    const frame = if (walk.is_open(kind)) emitter.nest[emitter.depth - 2] else line.frame(emitter);
    const word = emit.back_of(emitter, position) orelse return null;
    const text = emitter.tokens[word].text(emitter.source);
    const worded_in = walk.eql(text, "of") or walk.eql(text, "in");

    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return null;
    if (kind == .comment) return null;
    if (!worded_in) return null;

    const lead_at = emit.back_of(emitter, frame.open) orelse return null;
    const headed = iterate_headed(emitter, lead_at);
    const stop = emit.back_of(emitter, frame.close) orelse return null;

    if (!headed) return null;
    if (stop < position) return null;
    if (!own.valued_binary(emitter, .{ .head = position, .stop = stop })) return null;

    const ahead = emit.ahead_of(emitter, frame.close);
    const braced = if (ahead) |held| emitter.tokens[held].kind == .block_start else false;
    const level = @max(link.led_level(emitter), emitter.printed);

    const room = level * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = emitter.line_first, .to = frame.close }) +
        @as(u32, if (braced) 2 else 0);

    if (room <= emitter.options.line_width) return null;
    return .{ stop, .argued };
}

fn iterate_headed(emitter: *const Emitter, lead_at: u32) bool {
    assert(lead_at < emitter.count);
    assert(emitter.depth > 0);

    const text = emitter.tokens[lead_at].text(emitter.source);
    if (walk.eql(text, "for")) return true;
    if (!walk.eql(text, "await")) return false;

    const held = emit.back_of(emitter, lead_at) orelse return false;
    return walk.eql(emitter.tokens[held].text(emitter.source), "for");
}

fn enum_wrap(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed > 0) return null;

    const seat = emit.back_of(emitter, position) orelse return null;

    assert(seat < position);

    if (!own.enum_valued(emitter, seat)) return null;

    const close = line.frame(emitter).close;
    var end = position;

    for (0..enum_scan_max) |_| {
        const held = emit.ahead_of(emitter, end) orelse return null;
        if (held >= close) break;
        if (emitter.tokens[held].is_punctuation(.comma)) break;

        end = if (walk.is_open(emitter.tokens[held].kind))
            join.closing_of(emitter, held) orelse held
        else
            held;
    }

    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const ranked = span.operand_ranked(emitter, .{ .head = position, .stop = end }, &ranks) orelse
        return null;
    if (ranked == 0) return null;

    const lead_at = emit.back_of(emitter, seat) orelse return null;
    const from, const level = join.line_lead(emitter, lead_at) orelse return null;
    const ahead = emit.ahead_of(emitter, end);
    const comma: u32 = if (ahead) |held| @intFromBool(held < close) else 0;

    const room = level * emitter.options.indent_width + span.printed_columns(
        emitter,
        .{ .from = from, .to = end },
    ) +
        comma;

    if (room <= emitter.options.line_width) return null;
    return .{ end, .argued };
}

fn worded(words: []const []const u8, text: []const u8) bool {
    assert(words.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(word, text)) return true;
    }

    return false;
}

pub fn cast_paren(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    if (own.arrow_typed_ahead(emitter, close) != null) return false;
    if (cast_parametered(emitter, .{ .close = close, .open = open })) return false;

    const held = emit.ahead_of(emitter, close) orelse return true;
    const token = emitter.tokens[held];
    if (token.kind == .block_start) return false;

    if (token.is_punctuation(.colon)) {
        return cast_coloned(emitter, .{ .colon = held, .open = open });
    }

    return !walk.eql(token.text(emitter.source), "=>");
}

fn cast_coloned(emitter: *const Emitter, bounds: struct { colon: u32, open: u32 }) bool {
    assert(bounds.open < bounds.colon);
    assert(emitter.tokens[bounds.colon].is_punctuation(.colon));

    const stop = bind.enclosing_open(emitter, bounds.open) orelse 0;
    if (tern.ternary_within(emitter, .{ .colon = bounds.colon, .stop = stop })) return true;
    return bind.case_label(emitter, .{ .block = stop, .colon = bounds.colon });
}

fn cast_parametered(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const first = emitter.brackets.code_after(pair.open) orelse return false;
    if (first == pair.close) return true;

    const head = emitter.tokens[first];
    if (walk.eql(head.text(emitter.source), "...")) return true;

    const patterned = head.kind == .block_start or head.is_punctuation(.bracket_open);
    const last = if (patterned) join.closing_of(emitter, first) orelse return false else first;
    const after = emitter.brackets.code_after(last) orelse return false;
    if (emitter.tokens[after].is_punctuation(.colon)) return true;

    if (!walk.eql(emitter.tokens[after].text(emitter.source), "?")) {
        return cast_membered(emitter, pair.open);
    }

    const next = emitter.brackets.code_after(after) orelse return false;
    if (next == pair.close) return true;
    if (emitter.tokens[next].is_punctuation(.colon)) return true;
    return emitter.tokens[next].is_punctuation(.comma);
}

fn cast_membered(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const enclosing = bind.enclosing_open(emitter, open) orelse return false;
    if (span.type_framed(emitter, enclosing)) return true;
    if (emitter.tokens[enclosing].kind != .block_start) return false;

    const word = body.declared_word(emitter, enclosing) orelse return false;
    return walk.eql(emitter.tokens[word].text(emitter.source), "interface");
}

pub fn binary_stated_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.chain_simples) return false;
    if (!span.wrapping_operator(emitter, step.previous)) return false;

    const head, const stop = span.binary_run(emitter, step.previous) orelse return false;

    assert(head <= stop);

    if (!span.binary_stated(emitter, head)) return false;
    if (nest_bodied(
        emitter,
        .{ .head = head, .operator = step.previous, .stop = stop },
    )) return false;

    for (head..stop + 1) |scan| {
        if (emitter.tokens[scan].kind == .comment) return false;
    }

    return !span.binary_wide(emitter, .{ .head = head, .last = stop });
}

pub fn nest_bodied(
    emitter: *const Emitter,
    bounds: struct { head: u32, operator: u32, stop: u32 },
) bool {
    assert(bounds.operator < emitter.count);
    assert(bounds.stop < emitter.count);

    if (!span.binary_nested(emitter, bounds.operator)) return false;
    assert(bounds.head < emitter.count);

    const from = if (sole.binary_soled(
        emitter,
        .{ .head = bounds.head, .stop = bounds.stop },
    )) bounds.operator else bounds.head;

    if (split.unsourced(emitter)) return span.hardened(
        emitter,
        .{ .from = from, .to = bounds.stop },
    );

    return span.spread_breaks(emitter, .{ .from = from, .to = bounds.stop });
}

pub fn header_led(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const led = @max(emitter.printed, link.led_level(emitter));

    assert(led >= emitter.printed);

    return led;
}

pub fn seat_led_level(emitter: *const Emitter) u32 {
    assert(emitter.wraps_owed > 0);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const open = emitter.wrapped[run_top(emitter)].start;
    return link.line_led(emitter, open) orelse link.led_level(emitter);
}

pub fn outer_runs(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed < 2) return 0;

    const held = line.at(emitter, head) orelse return 0;
    const opened = held.start - 1;
    const room = emitter.options.line_width -| held.level * emitter.options.indent_width;
    const top = run_top(emitter);
    var runs: u32 = 0;

    for (emitter.wrapped[0..top]) |wrapped| {
        if (wrapped.wrap != .argued) continue;

        if (outer_run_broken(
            emitter,
            wrapped,
            .{ .head = head, .opened = opened, .room = room },
        )) runs += 1;
    }

    assert(runs <= top);

    return runs;
}

pub fn seated_runs(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const held = line.at(emitter, head) orelse return 0;
    const opened = held.start - 1;
    const room = emitter.options.line_width -| held.level * emitter.options.indent_width;
    var runs: u32 = 0;

    for (emitter.wrapped[0..emitter.wraps_owed]) |wrapped| {
        const broken = switch (wrapped.wrap) {
            .argued => outer_run_broken(
                emitter,
                wrapped,
                .{ .head = head, .opened = opened, .room = room },
            ),
            .bodied, .paired, .valued => seated_value_broken(
                emitter,
                wrapped,
                .{ .head = head, .opened = opened, .room = room },
            ),
            .guarded, .nested, .ternary => seated_whole_broken(
                emitter,
                wrapped,
                .{ .head = head, .opened = opened, .room = room },
            ) and seated_consequent(emitter, wrapped, head),
            .parens => seated_whole_broken(
                emitter,
                wrapped,
                .{ .head = head, .opened = opened, .room = room },
            ),
            else => false,
        };

        runs += @intFromBool(broken);
    }

    assert(runs <= emitter.wraps_owed);

    return runs;
}

pub fn branch_seated(emitter: *const Emitter, head: u32) ?struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.line_first <= emitter.count);

    if (!emitter.policy.chain_simples) return null;

    const inner, const outer = branch_wrapped(emitter, head) orelse return null;
    const room = emitter.options.line_width -| emitter.printed * emitter.options.indent_width;
    if (!span.printed_over(
        emitter,
        .{ .from = emitter.line_first, .to = outer.close },
        room,
    )) return null;

    const mark = branch_mark(emitter, inner, head) orelse return null;
    return .{ mark, tern.branch_chain_level(emitter, mark) };
}

fn branch_wrapped(
    emitter: *const Emitter,
    head: u32,
) ?struct { *const core.Wrapped, *const core.Wrapped } {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    var found: ?struct { *const core.Wrapped, *const core.Wrapped } = null;

    for (emitter.wrapped[0..emitter.wraps_owed]) |*held| {
        const branched = switch (held.wrap) {
            .guarded, .nested, .ternary => true,
            else => false,
        };

        if (!branched) continue;
        if (held.start < emitter.line_first) continue;
        if (held.floor >= head) continue;
        if (held.close <= head) continue;

        const chained = found != null and found.?[1].depth == held.depth;

        found = .{ held, if (chained) found.?[1] else held };
    }

    return found;
}

pub fn bodies_outside(
    emitter: *const Emitter,
    bounds: struct { head: u32, within: u32 },
) u32 {
    assert(bounds.head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!emitter.policy.chain_simples) return 0;

    var count: u32 = 0;

    for (emitter.wrapped[0..emitter.wraps_owed]) |held| {
        const bodied = switch (held.wrap) {
            .bodied, .hugged => true,
            else => false,
        };

        if (!bodied) continue;
        if (held.start < emitter.line_first) continue;
        if (held.start >= bounds.within) continue;
        if (bounds.head > held.close) continue;

        count += 1;
    }

    assert(count <= emitter.wraps_owed);

    return count;
}

pub fn branch_mark(emitter: *const Emitter, wrapped: *const core.Wrapped, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(wrapped.start <= wrapped.floor);

    if (wrapped.floor >= head) return null;

    const framed = emitter.depth > wrapped.depth;
    var scan = if (framed) @min(emitter.nest[wrapped.depth].open, head) else head;

    for (wrapped.floor..head) |_| {
        const held = emit.back_of(emitter, scan) orelse break;
        if (held <= wrapped.floor) break;

        if (emitter.brackets.open_of(held)) |open| {
            scan = open;

            continue;
        }

        if (branch_marked(emitter, wrapped, held)) return held;

        scan = held;
    }

    return wrapped.floor;
}

fn branch_marked(emitter: *const Emitter, wrapped: *const core.Wrapped, position: u32) bool {
    assert(position < emitter.count);
    assert(position > wrapped.floor);

    const text = emitter.tokens[position].text(emitter.source);
    if (walk.eql(text, "?")) return !tern.optional(emitter, position);
    if (!walk.eql(text, ":")) return false;
    return tern.ternary_question(
        emitter,
        .{ .colon = position, .stop = wrapped.start },
    ) != null;
}

fn seated_consequent(emitter: *const Emitter, wrapped: core.Wrapped, head: u32) bool {
    assert(head < emitter.count);
    assert(wrapped.start <= wrapped.floor);

    if (wrapped.floor >= head) return false;

    var scan = wrapped.floor + 1;

    while (scan < head) {
        if (walk.eql(emitter.tokens[scan].text(emitter.source), ":")) {
            const question = tern.ternary_question(
                emitter,
                .{ .colon = scan, .stop = wrapped.start },
            );

            if (question == wrapped.floor) return false;
        }

        const end = emitter.brackets.close_of(scan) orelse scan;

        assert(end >= scan);

        scan = end + 1;
    }

    return true;
}

fn seated_value_broken(
    emitter: *const Emitter,
    wrapped: core.Wrapped,
    bounds: struct { head: u32, opened: u32, room: u32 },
) bool {
    assert(bounds.head < emitter.count);
    assert(wrapped.close < emitter.count);

    if (!seated_whole_broken(
        emitter,
        wrapped,
        .{ .head = bounds.head, .opened = bounds.opened, .room = bounds.room },
    )) return false;

    if (wrapped.wrap == .bodied) return true;
    return run_first_operator(
        emitter,
        .{ .close = wrapped.close, .start = wrapped.start },
    ) != null;
}

fn seated_whole_broken(
    emitter: *const Emitter,
    wrapped: core.Wrapped,
    bounds: struct { head: u32, opened: u32, room: u32 },
) bool {
    assert(bounds.head < emitter.count);
    assert(wrapped.close < emitter.count);

    if (wrapped.start < bounds.opened) return false;
    if (wrapped.start >= bounds.head) return false;
    if (wrapped.close < bounds.head) return false;
    return span.printed_over(
        emitter,
        .{ .from = wrapped.start, .to = wrapped.close },
        bounds.room,
    );
}

fn outer_run_broken(
    emitter: *const Emitter,
    wrapped: core.Wrapped,
    bounds: struct { head: u32, opened: u32, room: u32 },
) bool {
    assert(bounds.head < emitter.count);
    assert(wrapped.close < emitter.count);

    if (wrapped.start < bounds.opened) return false;
    if (!span.printed_over(
        emitter,
        .{ .from = wrapped.start, .to = wrapped.close },
        bounds.room,
    )) return false;

    const operator = run_first_operator(
        emitter,
        .{ .close = wrapped.close, .start = wrapped.start },
    ) orelse return false;
    return operator < bounds.head;
}

fn run_first_operator(emitter: *const Emitter, bounds: struct { close: u32, start: u32 }) ?u32 {
    assert(bounds.start < emitter.count);
    assert(bounds.close < emitter.count);

    var scan = bounds.start;

    while (scan < bounds.close) {
        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or kind == .block_start;

        if (opens) {
            scan = join.closing_of(emitter, scan) orelse return null;
        } else if (span.wrapping_operator(emitter, scan)) {
            return scan;
        } else {}

        scan += 1;
    }

    return null;
}

pub fn run_top(emitter: *const Emitter) u32 {
    assert(emitter.wraps_owed > 0);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    var at = emitter.wraps_owed - 1;

    while (at > 0) : (at -= 1) {
        switch (emitter.wraps_nested[at]) {
            core.nest_chain, core.nest_right => {},
            else => break,
        }
    }

    assert(at < emitter.wraps_owed);

    return at;
}

pub fn statement_expanded(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    for (extent.head..extent.stop + 1) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .block_start) continue;
        if (!call.object_parted(emitter, scan)) continue;

        const shut = join.closing_of(emitter, scan) orelse continue;

        assert(shut > scan);

        if (emit.ahead_of(emitter, scan) == shut) continue;

        const before = emit.back_of(emitter, scan) orelse continue;
        if (line.word_is(emitter, before, logical_words)) continue;
        return true;
    }

    return false;
}

pub fn statement_assigns(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .assign })) return true;
            if (own.compound_assign(emitter, scan)) return true;
        } else {}
    }

    return false;
}

pub fn paired_seat(emitter: *const Emitter, operator: u32) ?u32 {
    assert(operator < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return null;

    const wrapped = emitter.wrapped[run_top(emitter)];

    const floor = if (wrapped.floor == call.binary_level_max)
        call.binary_floor(emitter, .{ .close = wrapped.close, .head = wrapped.start })
    else
        wrapped.floor;

    const text = emitter.tokens[operator].text(emitter.source);

    if (wrapped.wrap != .paired) return null;
    if (wrapped.depth != emitter.depth) return null;
    if (operator <= wrapped.start) return null;
    if (operator >= wrapped.close) return null;
    if (call.binary_level(text) != floor) return null;

    const level = lead.leveled_at(emitter, wrapped.start) orelse return null;
    if (level >= emitter.printed) return null;
    return level;
}

pub fn binary_trailing(emitter: *const Emitter, operator: u32) bool {
    assert(operator < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const wrapped = emitter.wrapped[emitter.wraps_owed - 1];
    var depth: u32 = 0;
    var scan = operator;

    for (0..clause_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        if (held <= wrapped.start) return false;

        const kind = emitter.tokens[held].kind;
        const closes = walk.is_close(kind) or kind == .block_end;
        const opens = bind.bracket_opens(emitter, held);

        if (closes) {
            depth += 1;
        } else if (opens) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (binary_trailing_floored(
                emitter,
                .{ .floor = wrapped.floor, .held = held },
            )) return true;
        } else {}

        scan = held;
    }

    return false;
}

fn binary_trailing_floored(emitter: *const Emitter, bounds: struct { floor: u32, held: u32 }) bool {
    assert(bounds.held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!span.wrapping_operator(emitter, bounds.held)) return false;
    return call.operator_level(emitter, bounds.held) <= bounds.floor;
}

pub fn binary_ancestors(emitter: *const Emitter, operator: u32) u32 {
    assert(operator < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return 0;

    const wrapped = emitter.wrapped[emitter.wraps_owed - 1];
    var rank = call.operator_level(emitter, operator);
    var ancestors: u32 = 0;
    var depth: u32 = 0;
    var scan = operator;

    for (0..clause_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse break;
        if (held <= wrapped.start) break;

        const kind = emitter.tokens[held].kind;
        const closes = walk.is_close(kind) or kind == .block_end;
        const opens = bind.bracket_opens(emitter, held);

        if (closes) {
            depth += 1;
        } else if (opens) {
            if (depth == 0) break;

            depth -= 1;
        } else if (depth == 0) {
            if (emitter.tokens[held].is_punctuation(.comma)) {
                if (emitter.brackets.angles_at(held) == 0) break;
            }

            if (span.wrapping_operator(emitter, held)) {
                const found = call.operator_level(emitter, held);
                if (found <= wrapped.floor) break;

                if (found < rank) {
                    ancestors += 1;
                    rank = found;
                }
            }
        } else {}

        scan = held;
    }

    assert(ancestors <= clause_scan_max);

    return ancestors;
}

pub fn operand_chain_level(emitter: *const Emitter, previous: u32) ?u32 {
    assert(previous < emitter.count);
    assert(emitter.line_before < emitter.count);

    if (!emit.is_dot(emitter, emitter.line_before)) return null;

    const head, _ = span.binary_run(emitter, previous) orelse return null;
    var lead_at = wide.chain_head(emitter, emitter.line_before);

    for (0..emitter.count) |_| {
        const before = emit.back_of(emitter, lead_at) orelse break;
        if (before < head) break;
        if (!worded(unary_words, emitter.tokens[before].text(emitter.source))) break;

        lead_at = before;
    }

    const rank = call.operator_level(emitter, previous);

    if (lead_at == head) {
        assert(emitter.printed -| 1 < std.math.maxInt(u32));

        return emitter.printed -| 1;
    }

    const held = emit.back_of(emitter, lead_at) orelse return null;
    if (held < head) return null;
    if (held >= previous) return null;
    if (call.operator_level(emitter, held) != rank) return null;
    assert(emitter.printed -| 1 < std.math.maxInt(u32));

    return emitter.printed -| 1;
}

pub fn cast_grouped(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (cast_typed(emitter, open)) return true;
    if (cast_hugged(emitter, open)) return true;
    return cast_literal(emitter, open);
}

pub fn cast_hugged(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return false;

    var held = emitter.nest[emitter.depth - 1];

    if (held.open > open) {
        if (emitter.depth > 1) held = emitter.nest[emitter.depth - 2];
    }

    if (!held.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (!emitter.policy.chain_simples) return false;
    if (!list.calling(emitter, held.open)) return false;
    if (call.argument_end(
        emitter,
        .{ .close = held.close, .from = open },
    ) != held.close) return false;

    const before = emit.back_of(emitter, open) orelse return false;

    if (before != held.open) {
        if (!emitter.tokens[before].is_punctuation(.comma)) return false;
    }

    return cast_hugged_close(emitter, open);
}

fn cast_hugged_close(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.policy.chain_simples);

    const close = join.angle_close(emitter, open) orelse return false;
    if (cast_open(emitter, close) != open) return false;

    const head = emit.ahead_of(emitter, open) orelse return false;
    if (head >= close) return false;

    const after = emit.ahead_of(emitter, close) orelse return false;

    const opened = emitter.tokens[after].kind == .block_start or
        emitter.tokens[after].is_punctuation(.bracket_open);

    if (!opened) return false;
    return join.hug_filled(emitter, after);
}

pub fn cast_ended(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    const text = token.text(emitter.source);

    switch (token.kind) {
        .identifier, .number, .block_end => return true,
        .string => return !walk.substituting(emitter.source, token),
        else => {},
    }

    if (walk.is_close(token.kind)) return true;

    if (std.mem.endsWith(u8, text, ">")) {
        if (!walk.eql(text, "=>")) return emitter.brackets.angles_at(position) > 0;
    }

    return worded(cast_ends, text);
}

fn cast_worded(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.close < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.head;

    while (scan <= bounds.close) {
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
            if (cast_worded_at(emitter, scan)) return true;
        } else {}

        scan += 1;
    }

    return false;
}

fn cast_worded_at(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!worded(cast_words, emitter.tokens[scan].text(emitter.source))) return false;

    const held = emit.back_of(emitter, scan) orelse return true;
    return !emit.is_dot(emitter, held);
}

fn cast_rest_closes(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = emitter.brackets.open_of(close) orelse return true;

    if (emitter.tokens[open].is_punctuation(.paren_open)) {
        if (list.calling(emitter, open)) return true;
        return split.headed(emitter, open);
    }

    const held = emit.back_of(emitter, open) orelse return true;
    return !emitter.tokens[held].ends_a_value();
}

fn cast_parenthesized_value(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return cast_paren(emitter, head);
}

pub fn operand_side_run(emitter: *const Emitter, bounds: core.Bounds, logical: bool) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    const operated = !split.unsourced(emitter) or span.wrapping_operator(emitter, bounds.from);
    const grouped = emitter.tokens[bounds.from].is_punctuation(.paren_open);
    const signed = operated and !grouped;

    const open = if (signed)
        emit.ahead_of(emitter, bounds.from) orelse bounds.from
    else
        bounds.from;

    const close = join.closing_of(emitter, open) orelse return false;

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    if (emit.ahead_of(emitter, close)) |after| {
        if (after < bounds.to) return false;
    }

    if (!own.valued_binary(emitter, .{ .head = open + 1, .stop = close -| 1 })) return false;

    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const ranked = span.operand_ranked(
        emitter,
        .{ .head = open + 1, .stop = close -| 1 },
        &ranks,
    ) orelse return false;

    for (ranks[0..ranked]) |pair| {
        if ((pair[1] <= logical_level_max) == logical) return true;
    }

    return false;
}

fn wrap_floor(emitter: *const Emitter, cursor: core.Cursor, wrap: core.Wrap) struct { u32, u32 } {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    switch (wrap) {
        .argued, .paired, .parens, .valued, .bodied => {},
        else => return .{ 0, 0 },
    }

    const floored = call.binary_floor(emitter, .{ .close = cursor.close, .head = cursor.position });
    const bracketed = wrap == .paired and walk.is_open(emitter.tokens[cursor.position].kind);
    const head = wrap_floor_head(emitter, cursor, bracketed);

    if (wrap == .bodied) {
        if (head) |held| {
            if (tern.ternary_owns(emitter, held)) return .{ call.binary_level_max, 0 };
        }
    }

    const sequenced = wrap_floor_sequenced(emitter, cursor, wrap);
    var heavy = false;

    if (!sequenced) {
        const bodied = if (head) |held| span.spread_breaks(
            emitter,
            .{ .from = held, .to = cursor.close },
        ) else false;

        if (!bodied) {
            const templated = tmpl.template_body(emitter, cursor.position) != null;

            if (head) |held| heavy = call.binary_heavy(
                emitter,
                &.{
                    .close = cursor.close,
                    .from = if (templated) cursor.position else held,
                    .head = held,
                    .levels = emitter.printed + 1,
                },
            );
        }
    }

    if (wrap_floor_inlined(
        emitter,
        .{ .close = cursor.close, .floored = floored, .position = cursor.position },
    )) return .{ call.binary_level_max, 0 };
    if (heavy) return .{ call.binary_level_max, floored };
    return .{ floored, 0 };
}

fn wrap_floor_head(emitter: *const Emitter, cursor: core.Cursor, bracketed: bool) ?u32 {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    var head = if (bracketed) cursor.position else emit.ahead_of(emitter, cursor.position);

    for (0..core.wrap_depth_max) |_| {
        const held = head orelse break;
        if (emitter.tokens[held].kind != .comment) break;

        const ahead = emit.ahead_of(emitter, held) orelse null;

        head = null;

        if (ahead) |found| {
            if (found < cursor.close) head = found;
        }
    }

    return head;
}

fn wrap_floor_sequenced(emitter: *const Emitter, cursor: core.Cursor, wrap: core.Wrap) bool {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    if (wrap != .argued) return false;
    if (emitter.depth == 0) return false;
    if (!comment.header_clauses(emitter, line.frame(emitter).open)) return false;
    return clause_sequenced(emitter, .{ .head = cursor.position, .stop = cursor.close });
}

fn wrap_floor_inlined(
    emitter: *const Emitter,
    bounds: struct { close: u32, floored: u32, position: u32 },
) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.close < emitter.count);

    if (bounds.floored > logical_level_max) return false;
    if (!span.binary_inlined(emitter, bounds.close)) return false;
    return call.binary_floor_count(
        emitter,
        .{ .close = bounds.close, .floor = bounds.floored, .head = bounds.position },
    ) <= 1;
}

fn clause_sequenced(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) {
        const spanned = call.spanned_body(emitter, scan) orelse tmpl.spanned_unit(emitter, scan);

        if (spanned) |end| {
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
            if (kind.eql(.{ .punctuation = .comma })) {
                if (emitter.brackets.angles_at(scan) == 0) return true;
            }
        } else {}

        scan += 1;
    }

    return false;
}

fn ternary_dealigned(emitter: *Emitter, wrap: core.Wrap) error{Overflow}!void {
    assert(emitter.wraps_owed < core.wrap_depth_max);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.wrapped[emitter.wraps_owed].wrap == wrap);

    switch (wrap) {
        .guarded, .nested, .ternary => {},
        else => return,
    }

    const owed = emitter.wraps_aligned[emitter.wraps_owed];

    emitter.wraps_aligned[emitter.wraps_owed] = 0;

    for (0..owed) |_| try emitter.document.push(.dealign);
}

fn hug_separator(emitter: *const Emitter, wrapped: core.Wrapped) Span {
    assert(wrapped.wrap == .hugged);
    assert(wrapped.close < emitter.count);

    const close = emit.ahead_of(emitter, wrapped.close) orelse return emitter.comma;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return emitter.comma;

    const open = emitter.brackets.open_of(close) orelse return emitter.comma;
    const listed = list.calling(emitter, open) and !sole.cast_commented(emitter, open);
    if (listed) return emitter.comma;
    return Span{ .offset = emitter.comma.offset, .length = 0 };
}

fn close_stepped(
    emitter: *const Emitter,
    bounds: struct { position: u32, start: u32 },
    wrap: core.Wrap,
) bool {
    assert(bounds.position <= emitter.count);
    assert(bounds.start < emitter.count);
    assert(emitter.wrapped[emitter.wraps_owed].wrap == wrap);

    const ternaried = wrap == .guarded or wrap == .ternary;

    if (ternaried) {
        if (list.ternary_closed(emitter, bounds.position)) return true;
    }

    if (wrap != .bodied) return false;
    return jsx.arrow_bodied(emitter, bounds.start) != null;
}

fn wrap_finished(emitter: *Emitter, start: u32, wrap: core.Wrap) error{Overflow}!void {
    assert(start < emitter.count);
    assert(emitter.wraps_owed < core.wrap_depth_max);
    assert(emitter.wrapped[emitter.wraps_owed].wrap == wrap);

    try tern.ternary_guarded(emitter, wrap);
    try curry.property_chain_closed(emitter, start, wrap);
}

fn groupless(emitter: *const Emitter, start: u32, wrap: core.Wrap) bool {
    assert(start < emitter.count);
    assert(emitter.wraps_owed < core.wrap_depth_max);

    if (wrap == .linked) return true;
    if (own.chain_tailed(emitter, start, wrap)) return true;
    if (wrap != .ternary) return false;
    return tern.ternary_paren_tested(emitter, start);
}

pub fn cast_typed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return false;

    const close = join.angle_close(emitter, open) orelse return false;
    if (cast_open(emitter, close) != open) return false;

    const inner = emit.ahead_of(emitter, open) orelse return false;
    if (inner >= close) return false;

    const head = emit.ahead_of(emitter, close) orelse return false;
    const kind = emitter.tokens[head].kind;

    if (walk.is_open(kind)) {
        if (!cast_parenthesized_value(emitter, head)) return false;
    }

    if (kind == .block_start) return false;
    return !worded(cast_heads, emitter.tokens[head].text(emitter.source));
}

pub fn cast_literal(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return false;

    const close = join.angle_close(emitter, open) orelse return false;
    if (cast_open(emitter, close) != open) return false;

    const inner = emit.ahead_of(emitter, open) orelse return false;
    if (inner >= close) return false;

    const head = emit.ahead_of(emitter, close) orelse return false;
    const kind = emitter.tokens[head].kind;
    if (kind == .block_start) return true;
    return kind.eql(.{ .punctuation = .bracket_open });
}

fn cast_flat_fits(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    const from, const level = cast_lead(emitter, pair.open);
    if (from > pair.open) return false;

    const stop = cast_rest(emitter, pair.close);

    return (level + cast_spread_levels(emitter)) * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = from, .to = stop }) <= emitter.options.line_width;
}

fn cast_rest(emitter: *const Emitter, close: u32) u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var tail = close;
    var scan = close;

    for (0..cast_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return tail;
        if (cast_rest_stops(emitter, held)) return tail;

        if (cast_rest_bare(emitter, held)) {
            const shut = join.closing_of(emitter, held) orelse held;

            tail = shut;
            scan = shut;

            continue;
        }

        const token = emitter.tokens[held];
        const text = token.text(emitter.source);
        const opens = walk.is_open(token.kind) or token.kind == .block_start;
        if (opens) return held;
        if (span.wrapping_operator(emitter, held)) return held;
        if (worded(cast_stops, text)) return held;

        tail = held;
        scan = held;
    }

    return tail;
}

fn cast_rest_stops(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[held];
    const text = token.text(emitter.source);

    if (token.kind == .block_end) return true;
    if (token.kind == .comment) return true;

    if (walk.eql(text, "?")) {
        if (!tern.optional(emitter, held)) return true;
    }

    if (walk.eql(text, ":")) return true;
    if (!walk.is_close(token.kind)) return false;
    return cast_rest_closes(emitter, held);
}

fn cast_rest_bare(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.is_open(emitter.tokens[held].kind)) return false;

    const shut = join.closing_of(emitter, held) orelse return false;
    const inner = emit.ahead_of(emitter, held);
    if (inner == shut) return true;
    if (!walk.eql(emitter.tokens[held].text(emitter.source), "[")) return false;

    const number = inner orelse return false;
    if (emitter.tokens[number].kind != .number) return false;
    return emit.ahead_of(emitter, number) == shut;
}

fn cast_hard_fits(
    emitter: *const Emitter,
    bounds: struct { close: u32, head: u32, open: u32 },
) bool {
    assert(bounds.open < bounds.head);
    assert(bounds.close < emitter.count);

    const stop = cast_hard_found(emitter, .{ .close = bounds.close, .head = bounds.head }) orelse
        return false;
    const from, const level = cast_lead(emitter, bounds.open);
    if (from > bounds.open) return false;

    return (level + cast_spread_levels(emitter)) * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = from, .to = stop }) <= emitter.options.line_width;
}

fn cast_hard_found(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) ?u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.close < emitter.count);

    var scan = bounds.head;

    while (scan <= bounds.close) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or kind == .block_start;

        if (opens) {
            const end = join.closing_of(emitter, scan) orelse return null;
            if (cast_hard(emitter, .{ .close = end, .head = scan })) return scan;

            scan = end + 1;

            continue;
        }

        if (cast_hard(emitter, .{ .close = scan, .head = scan })) return scan;

        scan += 1;
    }

    return null;
}

fn cast_hard(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) bool {
    assert(bounds.head <= bounds.close);
    assert(bounds.close < emitter.count);

    var scan = bounds.head;

    while (scan <= bounds.close) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (token.kind == .block_start) {
            if (emit.bodied(emitter, scan)) return true;
            if (body.parts(emitter, scan)) return true;
            if (call.object_parted(emitter, scan)) return true;
        }

        if (token.kind == .comment) {
            if (std.mem.startsWith(u8, token.text(emitter.source), "//")) return true;
        }

        scan += 1;
    }

    return false;
}

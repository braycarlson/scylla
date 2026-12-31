const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const closure = @import("closure.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const curry = @import("curry.zig");
const edge = @import("edge.zig");
const ignore = @import("ignore.zig");
const imports = @import("imports.zig");
const ir = @import("../ir.zig");
const items = @import("items.zig");
const join = @import("join.zig");
const jsx = @import("jsx.zig");
const key = @import("key.zig");
const lead = @import("lead.zig");
const level = @import("level.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const reach = @import("../reach.zig");
const semi = @import("semi.zig");
const sole = @import("sole.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const stream = @import("../stream.zig");
const table = @import("table.zig");
const targets = @import("targets.zig");
const tern = @import("tern.zig");
const text = @import("../text.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const value = @import("value.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;

const SpanFlags = struct {
    body: bool,
    held: bool,
    template: bool,
};

const whitespace_ascii: []const u8 = " \t\n\x0c\r";
const whitespace_line: []const u8 = " \t";

pub fn run(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.count == emitter.tokens.len);
    assert(emitter.depth == 0);

    var wrote = false;

    for (0..emitter.count) |index| {
        const position: u32 = @intCast(index);

        if (try run_position(emitter, position, wrote)) wrote = true;
    }

    try unite.union_dealigns(emitter, emitter.count);
    try unite.union_groups_close(emitter, emitter.count);
    try unite.intersect_group_close(emitter, emitter.count);
    try sole.soled_close(emitter, emitter.count);
    try wrap.wrapped_close(emitter, emitter.count);
    try line.level(emitter, 0);

    if (!wrote) return;

    if (emitter.previous) |held| {
        if (std.mem.endsWith(u8, emitter.tokens[held].text(emitter.source), "\n")) return;
    }

    try emitter.document.push(.hard_line);

    if (comment.module_blank(emitter)) try emitter.document.push(.{ .blank_line = 1 });
}

fn run_position(emitter: *Emitter, position: u32, wrote: bool) error{Overflow}!bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const current = emitter.tokens[position];

    try closes_reached(emitter, position);

    if (position < emitter.resume_at) return false;
    if (current.kind == .newline) return false;
    if (current.length == 0) return false;

    if (wrote) {
        if (split.added(emitter, position)) {
            try split.separated(emitter, position);

            emitter.comma_added = emitter.previous;
        }
    }

    if (current.kind == .comment) try ends_value(emitter, position);

    const owed = comment_operated(emitter, position) or comment.suffixed(emitter, position);

    if (owed) {
        emitter.comment_owed = position;

        return false;
    }

    if (split.dropped(emitter, position)) {
        if (semi.empty_statement(emitter, position)) semi.voids(emitter, position);

        return false;
    }

    try call.type_reached(emitter, position);

    if (wrote) {
        if (split.wanted(emitter, position)) try line.newline(emitter, position);
    }

    try comment.separates(emitter, position);
    try token(emitter, position);
    try closure.bar_aligns(emitter, position);

    return true;
}

fn closes_reached(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    try sole.soled_close(emitter, position);
    try wrap.wrapped_close(emitter, position);
    try unite.union_dealigns(emitter, position);
    try unite.union_groups_close(emitter, position);
    try unite.intersect_group_close(emitter, position);
    try unite.constraint_close(emitter, position);
    try closure.bar_dealigns(emitter, position);
    try comment.trail_dealigns(emitter, position);
    try list.arrow_sequence_closes(emitter, position);
}

fn token(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.tokens[position].length > 0);

    emitter.arrowed = false;
    emitter.starting = emitter.line_start;

    try call.type_reached(emitter, position);
    try tern.ternary_leads(emitter, position);
    try jsx.comments(emitter, position);

    const body_close = spanning_body(emitter, position);
    var template = tmpl.template_body(emitter, position);

    if (template != null) {
        if (tmpl.template_walked(emitter, position)) template = null;
    }

    if (jsx.jsxing(emitter, position)) return token_jsx(emitter, position);

    const frame_closing = spread_closing(emitter, position);

    try token_separated(emitter, position, .{
        .body = body_close != null,
        .held = frame_closing,
        .template = template != null,
    });

    try jsx.parens_opening(emitter, position);

    if (ignore.suppressed_span(emitter, position)) |tail| {
        return token_suppressed(emitter, .{ .close = tail, .position = position });
    }

    try token_opens(emitter, position);

    if (body_close orelse template) |close| {
        return token_spanned(
            emitter,
            .{ .close = close, .position = position },
            body_close != null,
        );
    }

    if (list.importing(emitter, position)) |close| return grouped(
        emitter,
        .{ .close = close, .position = position },
    );

    try ends_value(emitter, position);

    if (frame_closing) {
        try assigns_closed(emitter, position);
        try closes(emitter, position);
    }

    try bind.sequence_group_closes(emitter, position);
    try targets.closes(emitter, position);

    const rooted = tmpl.hole_level(emitter, position);

    try tmpl.hole_closed(emitter, position);
    try line.nested(emitter, position);

    if (rooted) |depth| try token_seated(emitter, .{ .position = position, .rooted_level = depth });

    try token_finish(emitter, position, frame_closing);
    try tmpl.hole_unroots(emitter, position);
}

fn token_suppressed(emitter: *Emitter, cursor: core.Cursor) error{Overflow}!void {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    try unite.union_suppressed(emitter, cursor);
    try ends_value(emitter, cursor.position);
    try ignore.suppressed_spanned(
        emitter,
        .{ .position = cursor.position, .tail = cursor.close },
    );

    try assigns_passed(emitter, cursor);
    try link.chain_closes(emitter, cursor.close, false);
}

fn token_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    try targets.releases(emitter, position);
    try unite.union_group_opens(emitter, position);
    try unite.intersect_group_opens(emitter, position);
    try unite.decorated_opens(emitter, position);
    try curry.arrow_argument_opens(emitter, position);
    try wrap.inner_opens(emitter, position);
    try list.arrow_sequence_opens(emitter, position);
}

fn token_finish(emitter: *Emitter, position: u32, frame_closing: bool) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    try comment.trail_aligns(emitter, position);

    const comment_led = emitter.starting or emitter.commented;
    emitter.suppress_space = suppresses(emitter, position);
    emitter.commented = comment_led and emitter.tokens[position].kind == .comment;
    emitter.previous = position;

    if (comment_unsettles(emitter, position)) emitter.unsettled.* = true;

    try token_written(emitter, position);
    try token_bound(emitter, position);
    try token_tail(emitter, position, frame_closing);
}

fn token_tail(emitter: *Emitter, position: u32, frame_closing: bool) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (frame_closing) {
        try link.chain_closes(emitter, position, true);

        return comments_comma(emitter, position);
    }

    try token_spread(emitter, position);
    try comments_comma(emitter, position);
}

fn token_spanned(emitter: *Emitter, cursor: core.Cursor, spans_body: bool) error{Overflow}!void {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    try spanning(emitter, cursor, spans_body);

    if (!spans_body) {
        try comments_comma(emitter, cursor.close);
        try link.chain_closes(emitter, cursor.close, false);
    }
}

fn token_separated(
    emitter: *Emitter,
    position: u32,
    flags: SpanFlags,
) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.tokens[position].length > 0);

    if (try unite.union_gap(emitter, position)) return;

    if (emitter.line_start) {
        _ = try unite.decorated_closes(emitter, position);

        return lead.leads(emitter, position);
    }

    if (try unite.decorated_closes(emitter, position)) return;

    const held = flags.held or !valuing(emitter);

    try preceded(emitter, position, .{
        .body = flags.body,
        .held = held,
        .template = flags.template,
    });
}

fn token_jsx(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(jsx.jsxing(emitter, position));

    try assigns_closed(emitter, position);

    if (emitter.jsxed == 0) {
        if (ignore.suppressed_span(emitter, position)) |tail| {
            if (emitter.line_start) {
                try lead.leads(emitter, position);
            } else {
                try preceded(emitter, position, .{
                    .body = false,
                    .held = true,
                    .template = false,
                });
            }

            return ignore.suppressed_spanned(emitter, .{ .position = position, .tail = tail });
        }
    }

    try jsx.opening(emitter, position);

    if (emitter.line_start) {
        try lead.leads(emitter, position);
    } else if (jsx.outer(emitter, position)) {
        try preceded(emitter, position, .{ .body = false, .held = true, .template = false });
    } else {}

    emitter.suppress_space = false;

    try jsx.parens_opening(emitter, position);
    try jsx.jsxes(emitter, position);
}

fn token_seated(
    emitter: *Emitter,
    bounds: struct { position: u32, rooted_level: u32 },
) error{Overflow}!void {
    assert(bounds.position < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(bounds.rooted_level < std.math.maxInt(u32));

    const hole_shut = tmpl.holed_close(emitter, bounds.position);
    const indents = tmpl.hole_indents(emitter, .{ .close = hole_shut, .open = bounds.position });
    const seat = bounds.rooted_level + @intFromBool(indents);

    try line.level(emitter, bounds.rooted_level);

    tmpl.seats(emitter, .{ .level = seat, .position = bounds.position });
}

fn token_spread(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    try bind.sequence_group_opens(emitter, position);

    if (list.spreads(emitter)) {
        const spread_frame = emitter.nest[emitter.depth - 1];

        if (spread_frame.open == position) {
            try marks(emitter, position);
            try opens(emitter, position);

            return targets.opens(emitter, position);
        }
    }

    const reached = @max(position, emitter.previous orelse position);

    assert(reached < emitter.count);

    try targets.opens(emitter, position);
    try link.chain_closes(emitter, reached, false);
}

fn token_written(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.previous != null);

    try own.constructing(emitter, position);
    try link.chain_cast_levels(emitter, position);
    try unite.union_leads(emitter, position);
    try tern.ternary_opens(emitter, position);
    try unite.checked_opens(emitter, position);
    try jsx.chain_links(emitter, position);
    try link.member_opens(emitter, position);
    try jsx.chain_dots(emitter, position);
    try unite.hole_operand_opens(emitter, position);
    try join.angle_closed(emitter, position);

    if (!join.angle_ended(emitter)) try emitted(emitter, position);

    try own.hugs_function(emitter, position);
    try unite.angle_comments_comma(emitter, position);
    try comment_owing(emitter, position);
    try value_angle_holds(emitter, position);
    try join.angle_opened(emitter, position);
    try tern.ternary_aligns(emitter, position);
    try jsx.chain_aligns(emitter, position);
    try unite.union_aligns(emitter, position);
    try own.hugs_body(emitter, position);
    try own.constructed(emitter, position);
    try hole_opened(emitter, position);
    try tmpl.hole_restored(emitter, position);
    try value.key_restored(emitter, position);
}

fn token_bound(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    try unite.annotation_closed(emitter, position);
    try binds(emitter, position);
    try targets.outdents(emitter, position);
    try assigns(emitter, position);
    try targets.steps(emitter, position);
    try curry.arrow_chains(emitter, position);
    try holds_value(emitter, position);
    try values(emitter, position);
    try wrap.wraps(emitter, position);
}

fn spread_closing(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!list.spreads(emitter)) return false;

    assert(emitter.depth > 0);

    return position == emitter.nest[emitter.depth - 1].close;
}

fn preceded_grouped(emitter: *Emitter) error{Overflow}!bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(!emitter.line_start);

    if (bind.sequence_group_lined(emitter)) {
        try line.level(emitter, @min(emitter.indent, line.frame(emitter).inset));
        try emitter.document.push(.line);

        return true;
    }

    if (!targets.lined(emitter)) return false;

    try emitter.document.push(.line);

    return true;
}

fn preceded(
    emitter: *Emitter,
    position: u32,
    flags: SpanFlags,
) error{Overflow}!void {
    assert(position < emitter.count);
    assert(!emitter.line_start);

    const frame_closing = spread_closing(emitter, position);

    if (comment_trailing(emitter, position)) return preceded_trailing(emitter, position);

    if (try preceded_grouped(emitter)) return;

    if (header_comment_standing(emitter, position)) {
        const blanked = emitter.policy.spread_blanks and
            list.blanked(emitter, .{ .position = position, .previous = position - 1 });

        try emitter.document.push(.broken);

        if (!blanked) return emitter.document.push(.line);

        try emitter.document.push(.hard_line);

        return emitter.document.push(.{ .blank_line = 1 });
    }

    const spaced = preceded_spaced(emitter, position, flags);

    try gap_settled(emitter, position, spaced);

    const wrapped = comment.binary_wrapped(emitter);
    const parted = preceded_parted(emitter, position, .{
        .frame_closing = frame_closing,
        .held = flags.held,
        .wrapped = wrapped,
    });

    if (parted) {
        try ternary_leveled(emitter, position);

        var led = false;

        if (emitter.previous) |prior| led = own.operator_led_comment(emitter, prior);

        if (!frame_closing) {
            if (!led) {
                if (list.separating(emitter)) try inset(emitter);
            }
        }

        if (wrapped) {
            try comment.binary_arms(emitter);

            if (wrap.logical_tail(emitter, position)) return emitter.document.push(.space);
        }

        try parts(emitter, position);

        return value_lined(emitter);
    }

    if (line_softened(emitter, position)) return emitter.document.push(.line);

    const open_spaced = spaced and !frame_closing;
    if (try preceded_heavy(emitter, position, open_spaced)) return;

    if (open_spaced) try emitter.document.push(.space);
}

fn gap_settled(emitter: *Emitter, position: u32, spaced: bool) error{Overflow}!void {
    assert(position < emitter.count);
    assert(!emitter.line_start);

    if (!split.gap_unsettled(emitter, position, spaced)) return;

    try emitter.gaps.pushed(.{ .opens = spaced, .position = position });
}

fn line_softened(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(!emitter.line_start);

    const prior = emitter.previous orelse return false;

    assert(prior < position);

    if (join.angle_lined(emitter, prior)) return true;
    return tern.branch_softened(emitter, .{ .position = position, .previous = prior });
}

fn preceded_trailing(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(!emitter.line_start);

    try comment_armed(emitter, position);

    const tight = if (emitter.previous) |prior|
        call.flat_paren(emitter, prior) or list.computed_key(emitter, prior) or
            split.signature_abutted(emitter, .{ .position = position, .previous = prior })
    else
        false;

    if (!tight) try emitter.document.push(.space);
}

fn header_comment_standing(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.tokens[position].kind != .comment) return false;

    const operand = own.unary_grouped(emitter);

    if (!operand) {
        if (!list.chains_a_header(emitter)) return false;
    }

    const before = back_of(emitter, position) orelse return false;
    if (!body.parts_at(emitter, .{ .position = position, .previous = before })) return false;

    if (emitter.tokens[before].kind == .comment) {
        if (!operand) return false;
    }

    var last = position;

    for (0..emitter.count) |_| {
        const after = ahead_of(emitter, last) orelse return false;
        if (emitter.tokens[after].kind != .comment) return after == line.frame(emitter).close;

        last = after;
    }

    return false;
}

fn preceded_spaced(
    emitter: *const Emitter,
    position: u32,
    flags: SpanFlags,
) bool {
    assert(position < emitter.count);
    assert(!emitter.line_start);

    const streamed = flags.body and macro_bracket(emitter, position);
    var tagged = false;
    var gapped = true;
    var defined = false;

    if (emitter.previous) |prior| {
        const current = emitter.tokens[position];
        const held = emitter.tokens[prior];
        const operand = walk.ends_operand(held.kind) and !link.casts_at(emitter, prior);

        tagged = flags.template and operand and !split.header_closes(emitter, prior);
        gapped = held.end() < current.offset;
        defined = flags.body and held.kind == .identifier and defining(emitter, prior);
    }

    const body_spaced = flags.body and !streamed;

    if (defined) return gapped;
    if (body_spaced) return true;
    if (streamed) return false;
    if (tagged) return false;
    if (list.hole_commented(emitter, position)) return true;
    return split.spaced(emitter, position);
}

fn preceded_parted(
    emitter: *const Emitter,
    position: u32,
    flags: struct { frame_closing: bool, held: bool, wrapped: bool },
) bool {
    assert(position < emitter.count);

    if (flags.wrapped) assert(emitter.policy.binary_lines);

    if (emitter.previous) |held| {
        const step: core.Step = .{ .position = position, .previous = held };
        if (comment.suffix_carried(emitter, step)) return false;
        if (own.value_led(emitter, step)) return body.parts_at(emitter, step);
        if (comment.operand_led(emitter, step)) {
            return !sole.soled_heavy(emitter) and !sole.heavy_lined(emitter);
        }
    }

    if (jsx.comment_followed(emitter, position)) return false;

    if (!flags.frame_closing) {
        if (list.separating(emitter)) return true;
        if (split.flushed(emitter, position)) return true;
        if (flags.wrapped) return true;
        if (tern.ternary_parted(emitter, position)) return true;
    }

    if (!flags.held) return true;

    const prior = emitter.previous orelse return false;
    return valued_colon(emitter, prior);
}

fn preceded_heavy(emitter: *Emitter, position: u32, open_spaced: bool) error{Overflow}!bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (open_spaced) {
        if (!wrap.logical_tail(emitter, position)) {
            if (sole.soled_heavy(emitter)) {
                try sole.soled_heavy_lined(emitter);

                return true;
            }
        }
    }

    if (try sole.spread_soled_opens(emitter, position, open_spaced)) return true;

    if (open_spaced) {
        if (!wrap.logical_tail(emitter, position)) {
            if (sole.heavy_lined(emitter)) {
                try sole.heavy_armed(emitter);
                try sole.heavy_leveled(emitter);
                try emitter.document.push(.line);

                return true;
            }
        }
    }

    return false;
}

pub fn comment_trailing(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const current = emitter.tokens[position];
    if (current.kind != .comment) return false;
    if (!std.mem.startsWith(u8, current.text(emitter.source), "//")) return false;

    const prior = emitter.previous orelse return false;
    return !body.parts_at(emitter, .{ .position = position, .previous = prior });
}

fn comment_armed(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    const spelling = emitter.tokens[position].text(emitter.source);
    if (!std.mem.startsWith(u8, spelling, "//")) return;

    if (emitter.depth > 0) {
        if (level.holds_a_condition(emitter, line.frame(emitter).open)) return;
    }

    const operator = emitter.previous orelse return;
    if (!span.wrapping_operator(emitter, operator)) return;
    if (!comment.binary_wrapped(emitter)) return;

    try comment.binary_arms(emitter);
}

fn comment_operated(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].length > 0);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.policy.binary_lines) return false;

    const current = emitter.tokens[position];
    if (current.kind != .comment) return false;
    if (!std.mem.startsWith(u8, current.text(emitter.source), "//")) return false;
    if (jsx.jsxing(emitter, position)) return false;

    const held = join.coded_before(emitter, position) orelse return false;
    if (body.parts_at(emitter, .{ .position = position, .previous = held })) return false;
    if (!emitter.tokens[held].ends_a_value()) return false;

    const operator = ahead_of(emitter, position) orelse return false;
    if (jsx.jsxing(emitter, operator)) return false;
    if (!span.wrapping_spelled(emitter, operator)) return false;
    if (edge.statement_signed(emitter, .{ .held = held, .position = operator })) return false;
    return body.parts_at(emitter, .{ .position = operator, .previous = position });
}

fn comment_owing(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.previous != null);

    const comment_at = emitter.comment_owed orelse return;

    if (!span.wrapping_spelled(emitter, position)) {
        if (!comment.suffix_owed(emitter, .{ .comment = comment_at, .position = position })) return;
    }

    emitter.comment_broke = position;
    emitter.comment_owed = null;

    try emitter.document.push(.space);
    try push_verbatim(emitter, comment_at, written(emitter, comment_at));
}

pub fn comment_ended(emitter: *const Emitter, prior: u32) bool {
    assert(prior < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emitter.tokens[prior];
    if (held.kind != .comment) return false;

    const spelling = held.text(emitter.source);
    if (!std.mem.startsWith(u8, spelling, "//")) return false;
    return !std.mem.endsWith(u8, spelling, "\n");
}

pub fn comment_opening(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const paren = emitter.tokens[position].is_punctuation(.paren_open);
    const bare = paren and !split.headed(emitter, position) and !list.calling(emitter, position);

    if (!emitter.policy.comment_opens) return null;
    if (!bare) return null;

    const prior = emitter.previous orelse return null;
    if (body.parts_at(emitter, .{ .position = position, .previous = prior })) return null;
    if (emitter.tokens[prior].kind == .comment) return null;
    if (comment_opening_blocked(emitter, prior)) return null;

    const comment_at = ahead_of(emitter, position) orelse return null;
    const held = emitter.tokens[comment_at];
    if (held.kind != .comment) return null;
    if (!std.mem.startsWith(u8, held.text(emitter.source), "//")) return null;
    if (body.parts_at(emitter, .{ .position = comment_at, .previous = position })) return null;
    return comment_at;
}

fn comment_opening_blocked(emitter: *const Emitter, prior: u32) bool {
    assert(prior < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (call.unary_at(emitter, prior)) return true;

    const blocked: [13][]const u8 = .{
        "!",
        "~",
        "await",
        "delete",
        "import",
        "keyof",
        "readonly",
        "return",
        "throw",
        "typeof",
        "unique",
        "void",
        "yield",
    };

    const spelling = emitter.tokens[prior].text(emitter.source);

    for (blocked) |word| {
        if (walk.eql(spelling, word)) return true;
    }

    return false;
}

pub fn breaks(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (wide.forced(emitter, step)) return true;
    if (bind.declare_broken(emitter, step)) return true;
    if (span.header_broken(
        emitter,
        .{ .position = step.position, .previous = step.prior },
    )) return true;

    if (span.spread_listed(
        emitter,
        .{ .position = step.position, .previous = step.prior },
    )) return true;
    if (own.assign_runs(emitter, step)) return true;

    if (span.chain_parts(
        emitter,
        .{ .position = step.position, .previous = step.prior },
    )) return true;
    if (span.binary_broken(
        emitter,
        .{ .position = step.position, .previous = step.prior },
    )) return true;
    if (span.binary_assigned(emitter, step.prior)) return true;
    if (own.assign_noted(emitter, step.prior)) return true;

    return case_parted(emitter, step);
}

pub fn case_held(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = case_held_open(emitter, position) orelse return false;
    var coded = back_of(emitter, open);
    var steps: u32 = 0;

    while (coded) |held| {
        assert(steps < emitter.count);
        steps += 1;

        if (emitter.tokens[held].kind != .comment) break;

        coded = back_of(emitter, held);
    }

    const before = coded orelse return false;
    const prior = emitter.tokens[before];

    if (prior.is_punctuation(.colon)) {
        if (!case_labeled(emitter, before)) return false;
        return !case_sole(emitter, open);
    }

    if (prior.is_punctuation(.semicolon)) return true;
    return prior.kind == .block_end;
}

fn case_held_open(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const kind = emitter.tokens[position].kind;
    if (kind == .block_start) return position;
    if (kind == .block_end) return emitter.brackets.open_of(position);
    return null;
}

fn case_labeled(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.depth == 0) return false;
    return bind.case_label(emitter, .{ .block = line.frame(emitter).open, .colon = colon });
}

fn case_parted(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[step.position].kind != .block_start) return false;
    if (!case_labeled(emitter, step.prior)) return false;
    return !case_sole(emitter, step.position);
}

fn case_sole(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = emitter.brackets.close_of(open) orelse return true;

    for (0..core.case_sole_scan_max) |_| {
        const held = ahead_of(emitter, scan) orelse return true;
        const current = emitter.tokens[held];
        const spelling = current.text(emitter.source);
        const skipped = current.kind == .comment or walk.eql(spelling, ";");

        if (skipped) {
            scan = held;

            continue;
        }

        if (current.kind == .block_end) return true;
        if (walk.eql(spelling, "case")) return true;
        return walk.eql(spelling, "default");
    }

    return true;
}

pub fn emitted(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.previous != null);

    if (imports.import_span(emitter, position)) |close| {
        const cursor: core.Cursor = .{ .close = close, .position = position };

        try imports.import_spanned(emitter, cursor);
        return assigns_passed(emitter, cursor);
    }

    if (try table.written(emitter, position)) return;

    if (tmpl.template_piece(emitter, position)) {
        return push_chunk(emitter, position, written(emitter, position));
    }

    if (flat_commented(emitter, position)) {
        return push_chunk(emitter, position, written(emitter, position));
    }

    if (list.arrowed(emitter, position)) {
        try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.opening } });
        try emitter.document.push(.{ .verbatim = written(emitter, position) });
        try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.closing } });

        return;
    }

    if (list.membered(emitter, position)) {
        return emitter.document.push(.{
            .text = .{ .source = .literal, .span = emitter.semicolon },
        });
    }

    if (comment_expands(emitter, position)) try emitter.document.push(.broken);

    if (starring(emitter, position)) {
        return emitter.document.push(.{ .starred = written(emitter, position) });
    }

    const keyed = key.unquoting(emitter, position) orelse key.remodifying(emitter, position);
    if (keyed) |held| return emitter.document.push(.{ .verbatim = held });
    return emitted_rewritten(emitter, position);
}

fn callee_noted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    if (!split.unsourced(emitter)) return false;
    if (!std.mem.startsWith(u8, emitter.tokens[position].text(emitter.source), "//")) return false;

    const close = line.coding(emitter, position) orelse return false;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    if (list.calling(emitter, open)) return false;

    const after = line.coding(emitter, close) orelse return false;
    if (is_dot(emitter, after)) return true;
    if (emitter.tokens[after].is_punctuation(.bracket_open)) return true;
    return emitter.tokens[after].is_punctuation(.paren_open);
}

fn comment_unsettles(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[position].kind != .comment) return false;
    if (callee_noted(emitter, position)) return true;
    if (!emitter.policy.union_parts) return false;

    const held = join.coded_before(emitter, position) orelse return false;
    if (line.word_is(emitter, held, &.{"implements"})) return !line.word_named(emitter, held);
    if (!line.word_is(emitter, held, &.{"="})) return false;

    const after = line.coding(emitter, position) orelse return false;
    return line.word_is(emitter, after, &.{"|"});
}

pub fn comment_written(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    if (comment_expands(emitter, position)) {
        try emitter.document.push(.broken);

        if (starring(emitter, position)) {
            return emitter.document.push(.{ .starred = written(emitter, position) });
        }
    }

    try push_verbatim(emitter, position, written(emitter, position));
}

fn comment_expands(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.comment_suffix) return false;
    if (emitter.tokens[position].kind != .comment) return false;
    return std.mem.findScalar(u8, emitter.tokens[position].text(emitter.source), '\n') != null;
}

fn flat_commented(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const current = emitter.tokens[position];
    if (current.kind != .comment) return false;
    if (!std.mem.startsWith(u8, current.text(emitter.source), "//")) return false;

    const prior = back_of(emitter, position) orelse return false;
    if (split.signature_abutted(emitter, .{ .position = position, .previous = prior })) return true;
    return call.flat_paren(emitter, prior) or list.computed_key(emitter, prior);
}

fn emitted_rewritten(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.arena.count() <= emitter.arena.capacity());

    const offset = emitter.arena.count();
    const spelling = emitter.tokens[position].text(emitter.source);

    if (reflagging(emitter, position)) |split_at| {
        try text.reflagged(emitter.arena, spelling, split_at);

        return emitted_arena(emitter, offset);
    }

    if (renumbering(emitter, position)) {
        try text.renumbered(emitter.arena, spelling);

        return emitted_arena(emitter, offset);
    }

    const quoted, const quote = requoting(emitter, position) orelse {
        return push_verbatim(emitter, position, written(emitter, position));
    };

    try requoted_into(emitter, quoted, quote);

    _ = emitter.arena.line_endings_unify(offset);

    return emitted_arena(emitter, offset);
}

pub fn push_verbatim(emitter: *Emitter, position: u32, span_at: Span) error{Overflow}!void {
    assert(position < emitter.count);
    assert(span_at.end() <= emitter.source.len);

    const bytes = span_at.text(emitter.source);

    if (emitter.policy.escape_spaces) {
        if (!std.mem.startsWith(u8, bytes, "/*")) {
            if (text.escape_broken(bytes)) return push_escapes_spaced(emitter, position, bytes);
        }
    }

    if (std.mem.findScalar(u8, bytes, '\r') == null) {
        return emitter.document.push(.{ .verbatim = span_at });
    }

    const held = emitter.tokens[position];
    const templated = emitter.policy.template_spans and held.kind == .string and
        bytes.len > 0 and bytes[0] == '`';
    const cr_to_lf = emitter.policy.brace_parts or templated;
    const pushed = try normalize_carriages(emitter, bytes, cr_to_lf);

    return emitter.document.push(.{ .verbatim_arena = pushed });
}

fn push_escapes_spaced(
    emitter: *Emitter,
    position: u32,
    bytes: []const u8,
) error{Overflow}!void {
    assert(position < emitter.count);
    assert(text.escape_broken(bytes));
    assert(emitter.policy.escape_spaces);

    const offset = emitter.arena.count();

    try text.escapes_spaced(emitter.arena, bytes);
    carriages_normalized(emitter, .{ .offset = offset, .position = position });

    return emitted_arena(emitter, offset);
}

fn push_chunk(emitter: *Emitter, position: u32, span_at: Span) error{Overflow}!void {
    assert(position < emitter.count);
    assert(span_at.end() <= emitter.source.len);

    const bytes = span_at.text(emitter.source);
    if (std.mem.findScalar(u8, bytes, '\r') == null) {
        return emitter.document.push(.{ .chunk = span_at });
    }

    const pushed = try normalize_carriages(emitter, bytes, true);
    return emitter.document.push(.{ .chunk_arena = pushed });
}

fn normalize_carriages(emitter: *Emitter, bytes: []const u8, cr_to_lf: bool) error{Overflow}!Span {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(emitter.arena.count() <= emitter.arena.capacity());

    const offset = emitter.arena.count();

    for (bytes, 0..) |byte, index| {
        if (byte == '\r') {
            if (index + 1 < bytes.len) {
                if (bytes[index + 1] == '\n') continue;
            }

            if (cr_to_lf) {
                try emitter.arena.push_byte('\n');

                continue;
            }
        }

        try emitter.arena.push_byte(byte);
    }

    return .{ .offset = offset, .length = emitter.arena.count() - offset };
}

pub fn carriages_normalized(emitter: *Emitter, bounds: struct { offset: u32, position: u32 }) void {
    assert(bounds.position < emitter.count);
    assert(bounds.offset <= emitter.arena.count());

    const bytes = emitter.arena.const_slice()[bounds.offset..];
    if (std.mem.findScalar(u8, bytes, '\r') == null) return;

    const held = emitter.tokens[bounds.position];
    const templated = emitter.policy.template_spans and held.kind == .string and
        bytes.len > 0 and bytes[0] == '`';
    const cr_to_lf = emitter.policy.brace_parts or templated;

    _ = emitter.arena.line_endings_unify(bounds.offset);

    if (!cr_to_lf) return;

    std.mem.replaceScalar(
        u8,
        emitter.arena.bytes[bounds.offset..emitter.arena.count()],
        '\r',
        '\n',
    );
}

fn emitted_arena(emitter: *Emitter, offset: u32) error{Overflow}!void {
    assert(offset <= emitter.arena.count());
    assert(emitter.arena.count() <= emitter.arena.capacity());

    const pushed: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };

    try emitter.document.push(.{ .verbatim_arena = pushed });
}

fn starring(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const current = emitter.tokens[position];
    const standing = list.spreads(emitter) and list.comment_standing(emitter, position);
    const started = emitter.starting or standing or emitter.policy.comment_suffix;
    if (!started) return false;
    if (current.kind != .comment) return false;

    const spelling = current.text(emitter.source);
    if (!word_leads(emitter.policy.lead_words, spelling)) return false;

    var rows = std.mem.splitScalar(u8, spelling, '\n');

    _ = rows.first();

    if (rows.peek() == null) return false;

    for (0..spelling.len) |_| {
        const row = rows.next() orelse break;
        const stripped = std.mem.trimStart(u8, row, whitespace_ascii);
        if (!std.mem.startsWith(u8, stripped, "*")) return false;
    }

    assert(rows.peek() == null);

    return true;
}

fn word_leads(words: []const []const u8, spelling: []const u8) bool {
    assert(words.len <= std.math.maxInt(u32));
    assert(spelling.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (std.mem.startsWith(u8, spelling, word)) return true;
    }

    return false;
}

fn reflagging(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.regex_flags) return null;
    if (emitter.tokens[position].kind != .string) return null;
    return text.reflagging(emitter.tokens[position].text(emitter.source));
}

fn renumbering(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.number_forms) return false;
    if (emitter.tokens[position].kind != .number) return false;

    const held = std.mem.endsWith(u8, emitter.tokens[position].text(emitter.source), ".");
    var reached = false;

    if (ahead_of(emitter, position)) |after| {
        reached = walk.eql(emitter.tokens[after].text(emitter.source), ".");
    }

    if (!held) return true;
    return !reached;
}

pub fn requoted_into(emitter: *Emitter, quoted: []const u8, quote: u8) error{Overflow}!void {
    assert(quoted.len < std.math.maxInt(u32));
    assert(quote == '"' or quote == '\'');

    try emitter.arena.push_byte(quote);
    try text.requoted(emitter.arena, quoted, quote);
    try emitter.arena.push_byte(quote);
}

pub fn requoting(emitter: *const Emitter, position: u32) ?struct { []const u8, u8 } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.string_quotes) return null;

    const current = emitter.tokens[position];
    if (current.kind != .string) return null;

    const spelling = current.text(emitter.source);
    const quoted = text.bodied(spelling) orelse return null;
    const wanted = text.preferred(quoted);
    if (wanted == spelling[0]) return null;
    return .{ quoted, wanted };
}

pub fn written(emitter: *const Emitter, position: u32) Span {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const current = emitter.tokens[position];
    const whole = current.span();
    if (current.kind != .comment) return whole;

    const trimmed = std.mem.trimEnd(u8, current.text(emitter.source), whitespace_ascii);

    assert(trimmed.len <= whole.length);

    return .{ .offset = whole.offset, .length = @intCast(trimmed.len) };
}

fn spanning_body(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.tokens[position].length > 0);

    return giving(emitter, position) orelse
        null orelse
        null;
}

fn giving(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.line_start) return null;
    if (std.sort.binarySearch(u32, emitter.gives, position, order_u32) == null) return null;

    const close = skipped_item(emitter, position -| 1) orelse return null;
    if (close < position) return null;
    assert(close <= emitter.count);

    return close;
}

fn order_u32(wanted: u32, held: u32) std.math.Order {
    assert(wanted < std.math.maxInt(u32));
    assert(held < std.math.maxInt(u32));

    return std.math.order(wanted, held);
}

pub fn skipped_item(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var braces: u32 = 0;
    var brackets: u32 = 0;
    var scan = position + 1;

    while (scan < emitter.count) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (kind == .block_start) {
            braces += 1;

            continue;
        }

        if (kind == .block_end) {
            if (braces == 0) {
                assert(scan -| 1 <= emitter.count);

                return scan -| 1;
            }

            braces -= 1;

            const balanced = braces == 0 and brackets == 0;

            if (balanced) {
                if (!carried(emitter, scan)) return ended_item(emitter, scan);
            }

            continue;
        }

        if (walk.is_open(kind)) {
            brackets += 1;

            continue;
        }

        if (walk.is_close(kind)) {
            if (brackets == 0) {
                return null;
            }

            brackets -= 1;

            continue;
        }

        if (braces > 0) continue;
        if (brackets > 0) continue;
        if (skipped_item_stop(emitter, scan)) return scan;
    }

    return null;
}

fn skipped_item_stop(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const kind = emitter.tokens[scan].kind;

    return kind.eql(.{ .punctuation = .semicolon });
}

fn carried(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .block_end);

    const after = ahead_of(emitter, position) orelse return false;
    const spelling = emitter.tokens[after].text(emitter.source);
    if (walk.eql(spelling, "else")) return true;
    if (walk.eql(spelling, ".")) return true;
    if (walk.eql(spelling, "?")) return true;
    return word_in(emitter.policy.continue_words, spelling);
}

fn word_in(words: []const []const u8, spelling: []const u8) bool {
    assert(words.len <= std.math.maxInt(u32));
    assert(spelling.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(word, spelling)) return true;
    }

    return false;
}

fn ended_item(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .block_end);

    const held = ahead_of(emitter, position) orelse return position;
    if (emitter.tokens[held].is_punctuation(.semicolon)) return held;

    return position;
}

fn spanning(emitter: *Emitter, cursor: core.Cursor, spans_body: bool) error{Overflow}!void {
    assert(cursor.position < emitter.count);
    assert(cursor.close >= cursor.position);

    if (spans_body) {
        try join.spread(emitter, cursor);
    } else if (tmpl.template_body(emitter, cursor.position) == null) {
        try spanned(emitter, cursor);
    } else {
        try span.respanned(emitter, cursor, false);
    }

    try binds(emitter, cursor.position);
    try assigns(emitter, cursor.position);

    if (!spans_body) {
        try assigns_passed(emitter, cursor);
        try holds_value(emitter, cursor.close);
    }

    try wrap.wraps(emitter, cursor.position);
}

fn binds(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);

    if (emitter.listed > 0) {
        if (emitter.binders[emitter.listed - 1].start == position) return;
    }

    if (emitter.listed == core.binder_depth_max) return;
    if (!bind.declares_list(emitter, position)) return;

    const stop = bind.declares_stop(emitter, position) orelse return;

    emitter.binders[emitter.listed] = .{
        .stop = stop,
        .depth = emitter.depth,
        .start = position,
        .valued = bind.declares_a_value(emitter, position),
    };

    emitter.listed += 1;
    emitter.levels += 1;
    emitter.printed += 1;
    emitter.indent += 1;

    const newest = (emitter.lined + core.line_level_max - 1) % core.line_level_max;

    emitter.bound_ring = emitter.lines[newest];
    emitter.lines[newest].level = emitter.printed;

    assert(emitter.listed <= core.binder_depth_max);

    try emitter.document.push(.indent);
}

pub fn declares_closed(emitter: *Emitter, position: u32) void {
    assert(position <= emitter.count);
    assert(emitter.listed <= core.binder_depth_max);

    while (emitter.listed > 0) {
        const held = emitter.binders[emitter.listed - 1];

        if (emitter.depth < held.depth) {
            emitter.listed -= 1;

            continue;
        }

        if (position < held.stop) return;

        emitter.listed -= 1;

        emitter.levels -|= 1;
    }
}

fn assigns(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    try assigns_closed(emitter, position);

    if (own.assigning(emitter, position)) |held| {
        if (emitter.owed == core.assign_depth_max) return error.Overflow;
        if (emitter.assigns == core.assign_depth_max) return error.Overflow;

        emitter.assign_hug = !own.value_broken(emitter, position);
        emitter.assigned[emitter.assigns] = .{ .equals = position, .close = held[0] };
        emitter.assigns += 1;

        emitter.dedents[emitter.owed] = .{
            .dedent = held[1],
            .depth = emitter.depth,
            .equals = position,
            .filled = own.assigned_filled(emitter, .{ .close = held[0], .equals = position }),
        };

        emitter.owed += 1;

        const pushed = emitter.document.push(.group_open);

        emitter.assign_groups[emitter.assigns - 1] = emitter.document.group_serial();

        try pushed;
        if (own.value_continued(emitter, position) != null) try emitter.document.push(.broken);
        try line.opens_broken(emitter);
    }

    try assigns_closed(emitter, position);
}

pub fn assigns_closed(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    while (emitter.assigns > 0) {
        if (emitter.assigned[emitter.assigns - 1].close != position) break;

        emitter.assigns -= 1;
        emitter.assign_hug = emitter.assigns > 0;
        emitter.arrowed = walk.eql(emitter.tokens[position].text(emitter.source), "=>");

        if (emitter.tokens[position].is_punctuation(.paren_open)) {
            assigns_arrowed(emitter, position);
        }

        try emitter.document.push(.group_close);
    }

    while (emitter.owed > 0) {
        if (emitter.dedents[emitter.owed - 1].dedent != position) break;

        emitter.owed -= 1;

        try line.closes_broken(emitter);
    }

    assert(emitter.owed <= core.assign_depth_max);
}

fn assigns_passed(emitter: *Emitter, cursor: core.Cursor) error{Overflow}!void {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    for (cursor.position..cursor.close + 1) |held| {
        const settled = emitter.assigns == 0 and emitter.owed == 0;
        if (settled) break;

        try assigns_closed(emitter, @intCast(held));
    }
}

fn assigns_arrowed(emitter: *Emitter, position: u32) void {
    assert(position < emitter.count);
    assert(emitter.tokens[position].is_punctuation(.paren_open));

    const close = join.closing_of(emitter, position) orelse return;
    const arrow_at = own.arrow_typed_ahead(emitter, close) orelse return;

    emitter.arrow_head = arrow_at;
}

pub fn property_arrowed(emitter: *const Emitter, held: core.Frame, position: u32) bool {
    assert(position < emitter.count);
    assert(held.open < emitter.count);

    const open = ahead_of(emitter, position) orelse return false;
    if (!span.spread_arrows(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const after = ahead_of(emitter, close) orelse return false;
    if (!walk.eql(emitter.tokens[after].text(emitter.source), "=>")) return false;

    const head = element_head(emitter, held, position);
    const inset_width = (held.inset + 1) * emitter.options.indent_width;
    const columns = span.printed_columns(emitter, .{ .from = head, .to = position });

    return inset_width + columns < emitter.options.line_width;
}

fn element_head(emitter: *const Emitter, held: core.Frame, position: u32) u32 {
    assert(position < emitter.count);
    assert(held.open < emitter.count);

    var depth: u32 = 0;
    var head = held.open + 1;
    var scan = held.open + 1;

    while (scan < position) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const deeper = bind.bracket_opens(emitter, scan);
        const shallower = walk.is_close(kind) or kind == .block_end;

        if (deeper) {
            depth += 1;
        } else if (shallower) {
            depth -|= 1;
        } else if (depth == 0) {
            if (emitter.tokens[scan].is_punctuation(.comma)) head = scan + 1;
        } else {}
    }

    assert(head > held.open);

    return head;
}

fn values(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const held = value.propertied(emitter, position) orelse return;

    assert(emitter.depth > 0);

    emitter.nest[emitter.depth - 1].valued = .{ .keyed = held[0], .shut = held[1], .end = held[2] };

    try emitter.document.push(.group_open);
    try line.opens_broken(emitter);
}

fn ends_value(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return;

    const held = emitter.nest[emitter.depth - 1].valued;
    if (held.end != position) return;

    emitter.nest[emitter.depth - 1].valued = core.Valued.empty;

    if (held.shut == position) try emitter.document.push(.group_close);

    try line.closes_broken(emitter);
}

fn value_angle_holds(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.previous != null);

    if (!walk.eql(emitter.tokens[position].text(emitter.source), "<")) return;

    try holds_value(emitter, position);
}

fn holds_value(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const owed: u32 = if (walk.is_open(emitter.tokens[position].kind)) 2 else 1;
    if (emitter.depth < owed) return;

    const index = emitter.depth - owed;
    const frame = emitter.nest[index];
    if (frame.valued.shut != position) return;
    if (frame.valued.end == position) return;

    emitter.nest[index].valued.shut = 0;

    try emitter.document.push(.group_close);
}

fn valuing(emitter: *const Emitter) bool {
    assert(emitter.assigns <= core.assign_depth_max);
    assert(emitter.depth <= brace.nest_depth_max);

    const prior = emitter.previous orelse return false;

    for (emitter.assigned[0..emitter.assigns]) |held| {
        if (held.equals == prior) return true;
    }

    if (emitter.depth == 0) return false;

    const frame = emitter.nest[emitter.depth - 1];
    if (frame.valued.keyed != prior) return false;
    return frame.valued.end != 0;
}

fn hole_opened(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.substituting(emitter.source, emitter.tokens[position])) return;

    try tmpl.hole_roots(emitter, position);

    const hole_shut = tmpl.holed_close(emitter, position);
    if (!tmpl.hole_indents(emitter, .{ .close = hole_shut, .open = position })) return;

    const rooted = tmpl.hole_level(emitter, position);
    const held_level = rooted orelse tmpl.hole_held(emitter);

    try emitter.document.push(.group_open);
    try line.level(emitter, held_level + 1);
    try emitter.document.push(.soft_line);

    if (rooted == null) tmpl.seats(emitter, .{ .level = held_level + 1, .position = position });
}

pub fn comments_comma(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.previous != null);

    if (!own.trailed_comma(emitter, position)) return;

    assert(emitter.depth > 0);

    const held = emitter.nest[emitter.depth - 1];
    const close = held.close;
    const trailing = ahead_of(emitter, position) orelse return;
    const trailing_text = emitter.tokens[trailing].text(emitter.source);
    const trailing_lined = std.mem.startsWith(u8, trailing_text, "//");
    const typed = list.type_membered(emitter, held.open);
    const spelling = if (typed) emitter.semicolon else emitter.comma;

    try closes_reached(emitter, close);

    try emitter.document.push(.{ .text = .{ .source = .literal, .span = spelling } });

    if (!trailing_lined) try emitter.document.push(.broken);
}

fn suppresses(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].length > 0);

    const current = emitter.tokens[position];
    const frame = line.frame(emitter);

    if (roled(emitter, position, brace.role_tight)) return true;
    if (roled(emitter, position, brace.role_spaced)) return false;
    if (prefix_item(emitter, position)) return true;
    if (is_dot(emitter, position)) return suppresses_dot(emitter, position);

    if (walk.is_open(current.kind)) {
        if (current.kind != .block_start) return true;
        return !frame.inside;
    }

    if (current.is_punctuation(.bracket_close)) {
        return false;
    }

    if (current.is_punctuation(.paren_close)) return emitter.closed.casts;
    if (ellipsis(emitter, position)) return true;

    if (line.word_is(emitter, position, emitter.policy.prefix_words)) {
        return adjacent(emitter, position);
    }

    if (arrow(emitter, position)) return suppresses_arrow(emitter, position);

    if (current.is_punctuation(.colon)) {
        if (!emitter.policy.slice_colons) return false;
        return frame.kind.eql(.{ .punctuation = .bracket_open });
    }

    return suppresses_unary(emitter, position);
}

fn suppresses_dot(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(is_dot(emitter, position));

    if (ahead_of(emitter, position)) |held| {
        if (spaced_dot(emitter, .{ .position = held, .prior = position })) return false;
    }

    if (doubled(emitter, position)) return false;
    if (position == 0) return true;
    return !doubled(emitter, position - 1);
}

fn suppresses_unary(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(!roled(emitter, position, brace.role_tight));

    if (emitter.tokens[position].kind != .punctuation) return false;
    if (!line.word_is(emitter, position, emitter.policy.unary_words)) return false;

    const spaced = emitter.policy.chain_simples;

    if (!spaced) {
        if (!adjacent(emitter, position)) return false;
    }

    if (emitter.starting) return true;
    if (emitter.commented) return true;
    if (roled(emitter, position, brace.role_start)) return true;

    const prior = line.coded(emitter) orelse return true;
    return unary_seated(emitter, prior);
}

fn unary_seated(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.tokens[held].length > 0);

    if (!walk.ends_operand(emitter.tokens[held].kind)) return true;
    if (link.casts_at(emitter, held)) return true;

    return edge.statement_ended(emitter, held);
}

fn prefix_item(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!items.item_prefix_at(emitter, position)) return false;

    if (ranges(emitter, position)) {
        if (ahead_of(emitter, position)) |next| {
            const spelling = emitter.tokens[next].text(emitter.source);
            if (std.mem.startsWith(u8, spelling, ".")) return false;
        }
    }

    return true;
}

fn adjacent(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].length > 0);

    const held = ahead_of(emitter, position) orelse return true;
    return emitter.tokens[position].end() == emitter.tokens[held].offset;
}

pub fn mark_of(emitter: *const Emitter, position: u32) u8 {
    assert(emitter.marks.len <= std.math.maxInt(u32));
    assert(position < emitter.count);

    if (position < emitter.marks.len) return emitter.marks[position];
    return 0;
}

pub fn labels_case(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.policy.clause_words.len == 0) return false;
    return mark_of(emitter, colon) & brace.mark_case != 0;
}

pub fn roled(emitter: *const Emitter, position: u32, role: u16) bool {
    assert(role != 0);
    assert(emitter.roles.len <= std.math.maxInt(u32));
    assert(position < emitter.count);

    if (position < emitter.roles.len) return emitter.roles[position] & role != 0;
    return false;
}

pub fn bodied(emitter: *const Emitter, position: u32) bool {
    assert(emitter.count == emitter.tokens.len);
    assert(emitter.roles.len <= std.math.maxInt(u32));
    assert(position < emitter.count);

    return roled(emitter, position, brace.role_block);
}

pub fn parts_role(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (emitter.tokens[step.position].kind == .comment) {
        if (!body.parts_at(
            emitter,
            .{ .position = step.position, .previous = step.prior },
        )) return false;
    }

    if (roled(emitter, step.prior, brace.role_part)) return true;
    if (emitter.depth == 0) return false;

    const frame = emitter.nest[emitter.depth - 1];
    if (frame.close != step.position) return false;
    return roled(emitter, frame.open, brace.role_part);
}

pub fn hugged(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (bodied(emitter, step.position)) return false;

    if (opens_a_block(emitter, step.position)) return false;

    const spans = line.inline_item(emitter, step.position);

    if (spans) {
        if (pathed(emitter, step.prior)) return true;
    }

    return false;
}

pub fn opens_a_block(emitter: *const Emitter, position: u32) bool {
    assert(emitter.count == emitter.tokens.len);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.structured) return false;
    assert(position < emitter.count);

    const held = ahead_of(emitter, position) orelse return false;
    if (emitter.tokens[held].kind != .keyword) return false;
    return !line.word_is(emitter, held, emitter.policy.operand_words);
}

pub fn ranges(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const current = emitter.tokens[position];
    if (!current.is_punctuation(.dot)) return false;
    if (current.length < 2) return false;

    const spelling = current.text(emitter.source);
    if (!std.mem.startsWith(u8, spelling, ".")) return false;

    for (spelling) |byte| {
        if (std.ascii.isDigit(byte)) return false;
    }

    return true;
}

pub fn spaced_dot(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!is_dot(emitter, step.prior)) return false;
    if (emitter.tokens[step.position].kind == .string) return true;

    const held = emitter.tokens[step.prior];
    const current = emitter.tokens[step.position];
    if (held.end() >= current.offset) return false;
    if (current.offset >= emitter.source.len) return false;
    return std.ascii.isDigit(emitter.source[current.offset]);
}

pub fn is_dot(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const current = emitter.tokens[position];

    if (current.is_punctuation(.dot)) {
        if (current.length == 1) return true;
    }

    return walk.eql(current.text(emitter.source), "?.");
}

pub fn operand_at(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (walk.ends_operand(emitter.tokens[position].kind)) return true;
    return line.word_is(emitter, position, emitter.policy.operand_words);
}

pub fn pathed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[position].is_punctuation(.colon)) return false;
    if (position == 0) return false;
    return doubled(emitter, position - 1);
}

pub fn doubled(emitter: *const Emitter, position: u32) bool {
    assert(position < std.math.maxInt(u32));
    assert(emitter.count == emitter.tokens.len);

    if (position + 1 >= emitter.count) return false;

    const held = emitter.tokens[position];
    const after = emitter.tokens[position + 1];
    if (held.end() != after.offset) return false;
    if (held.length != after.length) return false;
    return walk.eql(held.text(emitter.source), after.text(emitter.source));
}

pub fn prefixed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (position == 0) return false;

    const held = position - 1;
    if (!line.word_is(emitter, held, emitter.policy.prefix_words)) return false;
    return emitter.tokens[held].end() == emitter.tokens[position].offset;
}

fn suppresses_arrow(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(arrow(emitter, position));

    const held = line.coded(emitter);

    if (emitter.starting) return true;
    if (emitter.commented) return true;

    const prior = held orelse return true;

    assert(prior < position);

    return !walk.ends_operand(emitter.tokens[prior].kind);
}

pub fn arrow(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const current = emitter.tokens[position];
    if (current.length != 2) return false;
    return walk.eql(current.text(emitter.source), "<-");
}

pub fn ellipsis(emitter: *const Emitter, position: u32) bool {
    assert(position < std.math.maxInt(u32) - 2);
    assert(emitter.count == emitter.tokens.len);

    if (position + 2 >= emitter.count) return false;

    for (0..3) |offset| {
        const held = emitter.tokens[position + offset];
        if (held.length != 1) return false;
        if (emitter.source[held.offset] != '.') return false;
    }

    return true;
}

pub fn opened(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const kind = emitter.tokens[position].kind;
    if (walk.is_close(kind)) return emitter.brackets.open_of(position);
    if (kind == .identifier) return emitter.brackets.identifier_open_of(position);
    return reach.opened(emitter.source, emitter.tokens, position);
}

pub fn back_of(emitter: *const Emitter, position: u32) ?u32 {
    assert(position <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emitter.brackets.visible_before(position) orelse return null;

    assert(held < position);
    assert(emitter.tokens[held].kind != .newline);

    return held;
}

pub fn ahead_of(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < std.math.maxInt(u32));
    assert(emitter.count == emitter.tokens.len);

    const held = emitter.brackets.visible_after(position) orelse return null;

    assert(held > position);
    assert(held < emitter.count);

    return held;
}

pub fn code_ahead_within(
    emitter: *const Emitter,
    bounds: struct { position: u32, steps_max: u32 },
) ?u32 {
    assert(bounds.position < emitter.count);
    assert(bounds.steps_max > 0);

    const held = emitter.brackets.code_after(bounds.position) orelse return null;

    assert(held > bounds.position);

    const range: walk.Bounds = .{ .from = bounds.position + 1, .to = held + 1 };
    if (emitter.brackets.stepped(range) > bounds.steps_max) return null;
    return held;
}

pub fn code_back_within(
    emitter: *const Emitter,
    bounds: struct { position: u32, steps_max: u32 },
) ?u32 {
    assert(bounds.position <= emitter.count);
    assert(bounds.steps_max > 0);

    const held = emitter.brackets.code_before(bounds.position) orelse return null;

    assert(held < bounds.position);

    const range: walk.Bounds = .{ .from = held, .to = bounds.position };
    if (emitter.brackets.stepped(range) > bounds.steps_max) return null;
    return held;
}

pub fn code_onward(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[position].kind != .comment) return position;

    const held = emitter.brackets.code_after(position) orelse return null;

    assert(held > position);

    return held;
}

pub fn comments_first(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    const shown = emitter.brackets.stepped(.{ .from = 0, .to = 1 }) == 1;
    const visible_first = if (shown) 0 else emitter.brackets.visible_after(0);
    const code = emitter.brackets.code_before(position);
    const first = if (code) |held| emitter.brackets.visible_after(held) else visible_first;
    const found = first orelse position;

    assert(found <= position);
    assert(emitter.tokens[found].kind == .comment);

    return found;
}

pub fn comments_last(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);
    assert(emitter.tokens[position].length > 0);

    const bound = emitter.brackets.code_after(position) orelse emitter.count;
    const found = emitter.brackets.visible_before(bound) orelse position;

    assert(found >= position);
    assert(emitter.tokens[found].kind == .comment);

    return found;
}

pub fn quiet_at(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const role = if (position < emitter.roles.len) emitter.roles[position] else 0;

    return walk.quiet(emitter.tokens[position], role);
}

pub fn quiet_past(emitter: *const Emitter, cursor: core.Cursor) u32 {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    const after = emitter.brackets.quiet_after(cursor.position) orelse cursor.close;
    const held = @min(after, cursor.close);

    assert(held > cursor.position);

    return held;
}

pub fn word_before(emitter: *const Emitter, position: u32) ?u32 {
    assert(position <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emitter.brackets.visible_before(position) orelse return null;

    assert(held < position);
    assert(emitter.tokens[held].length > 0);

    return held;
}

pub fn defined_brace(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[open].kind != .block_start) return false;

    const name = back_of(emitter, open) orelse return false;
    if (emitter.tokens[name].kind != .identifier) return false;
    return defining(emitter, dollared(emitter, name));
}

fn dollared(emitter: *const Emitter, name: u32) u32 {
    assert(name < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const found = back_of(emitter, name) orelse return name;

    assert(found < name);

    if (!walk.eql(emitter.tokens[found].text(emitter.source), "$")) return name;
    return found;
}

pub fn branch_tailed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[position].kind != .block_end) return false;

    const open = emitter.brackets.open_of(position) orelse return false;
    if (!defined_brace(emitter, open)) return false;
    if (!ruled(emitter, open)) return false;
    if (!branch_fits(emitter, .{ .close = position, .open = open })) return false;

    const held = back_of(emitter, position) orelse return false;
    return emitter.tokens[held].kind == .block_end;
}

fn branch_fits(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const indent = wide.indent_of(emitter, pair.open) + 2 * emitter.options.indent_width;
    const room = emitter.options.line_width -| indent;
    const source_end: u32 = @intCast(emitter.source.len);
    const stop = @min(emitter.tokens[pair.close].offset, source_end);
    var start = emitter.tokens[pair.open].end();

    while (start < stop) {
        const found = std.mem.findAny(u8, emitter.source[start..stop], "\n;");
        const end: u32 = if (found) |at| start + @as(u32, @intCast(at)) else stop;
        const head = std.mem.trimStart(u8, emitter.source[start..end], whitespace_line);

        assert(end <= stop);

        if (!std.mem.startsWith(u8, head, "//")) {
            if (walk.columns(emitter.source, .{ .from = start, .to = end }) > room) return false;
        }

        start = end + 1;
    }

    return true;
}

pub fn ruled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    const name = back_of(emitter, open) orelse return false;
    const bang = word_before(emitter, dollared(emitter, name)) orelse return false;

    return emitter.tokens[bang].is_punctuation(.bang);
}

pub fn defining(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const bang = word_before(emitter, position) orelse return false;

    if (!emitter.tokens[bang].is_punctuation(.bang)) return false;

    const word = word_before(emitter, bang) orelse return false;
    return walk.eql(emitter.tokens[word].text(emitter.source), "macro_rules");
}

fn opening_at(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const current = emitter.tokens[position];
    if (current.kind == .block_start) return true;
    return walk.substituting(emitter.source, current);
}

pub fn closing(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (opening_at(emitter, position)) return emitter.brackets.close_of(position);

    const block = emitter.brackets.block_after(position) orelse return null;
    if (emitter.tokens[block].kind == .block_end) return null;
    return emitter.brackets.close_of(block);
}

pub fn typing(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return typing_word(emitter, position) != null;
}

pub fn typing_alias(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const word = typing_word(emitter, position) orelse return false;
    return walk.eql(emitter.tokens[word].text(emitter.source), "type");
}

fn typing_word(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var held = position;

    while (held < emitter.count) {
        if (line.word_is(emitter, held, emitter.policy.type_words)) {
            if (ahead_of(emitter, held)) |name| {
                if (emitter.tokens[name].kind == .identifier) return held;
            }
        }

        if (!line.word_is(emitter, held, emitter.policy.type_leads)) return null;

        const after = ahead_of(emitter, held) orelse return null;

        assert(after > held);

        held = after;
    }

    return null;
}

pub fn valued_colon(emitter: *const Emitter, prior: u32) bool {
    assert(prior < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.policy.assign_groups) return false;
    if (emitter.depth == 0) return false;

    const frame = emitter.nest[emitter.depth - 1];
    if (frame.valued.keyed == 0) return false;
    return frame.valued.keyed == prior;
}

pub fn brace_joined(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[step.position].kind != .block_start) return false;
    if (!emitter.tokens[step.prior].is_punctuation(.colon)) return false;
    if (!line.clauses(emitter, step.prior)) return false;
    return case_sole(emitter, step.position);
}

pub fn body_brace_joined(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[step.position].kind != .block_start) return false;
    if (!brace_headed(emitter, step.prior)) return false;
    if (!body.bodied_brace(emitter, step.position)) return false;
    return !semi.classed_head(emitter, step.position);
}

fn brace_headed(emitter: *const Emitter, prior: u32) bool {
    assert(prior < emitter.count);
    assert(emitter.policy.chain_simples);

    const held = emitter.tokens[prior];

    switch (held.kind) {
        .identifier, .keyword => return true,
        .punctuation => |punctuation| {
            if (punctuation == .bracket_close) return true;
            if (punctuation == .paren_close) return true;
        },
        .block_end, .block_start, .comment, .newline, .number, .string => {},
    }

    const spelling = held.text(emitter.source);
    if (walk.eql(spelling, "=>")) return true;
    return walk.eql(spelling, ">");
}

pub fn wrap_headed(emitter: *const Emitter) bool {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.assign_lines) return false;
    if (emitter.wraps_owed == 0) return false;

    const prior = emitter.previous orelse return false;
    if (prior != emitter.wrapped[wrap.run_top(emitter)].start) return false;
    return !span.paren_run(emitter);
}

pub fn macro_bracket(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const kind = emitter.tokens[position].kind;
    if (kind == .block_start) return false;
    return walk.is_open(kind);
}

pub fn restreamed(emitter: *Emitter, cursor: core.Cursor) error{Overflow}!void {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    const from = emitter.tokens[cursor.position].offset;
    const bytes = emitter.source[from..emitter.tokens[cursor.close].end()];
    const tabbed = std.mem.findScalar(u8, bytes, '\t') != null;

    if (emitter.options.tabs) return spanned(emitter, cursor);
    if (!tabbed) return spanned(emitter, cursor);

    const window: stream.Cursor = .{ .close = cursor.close, .position = cursor.position };

    if (stream.spilled(emitter.tokens, emitter.source, window)) {
        return spanned(emitter, cursor);
    }

    emitter.previous = cursor.close;
    emitter.resume_at = cursor.close + 1;
    emitter.suppress_space = false;

    const offset = emitter.arena.count();

    stream.restreamed(emitter.arena, bytes, emitter.options.indent_width) catch |err| {
        emitter.arena.truncate(offset);

        return err;
    };

    assert(emitter.arena.count() >= offset);

    try emitter.document.push(.{ .verbatim_arena = .{
        .offset = offset,
        .length = emitter.arena.count() - offset,
    } });
}

pub fn spanned(emitter: *Emitter, cursor: core.Cursor) error{Overflow}!void {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    const from = emitter.tokens[cursor.position].offset;
    const to = emitter.tokens[cursor.close].end();

    emitter.previous = cursor.close;
    emitter.resume_at = cursor.close + 1;
    emitter.suppress_space = false;

    if (origined(emitter, cursor)) |held| {
        return emitter.document.push(.{ .verbatim_arena = held });
    }

    assert(from <= to);

    return push_verbatim(emitter, cursor.position, .{ .offset = from, .length = to - from });
}

fn origined(emitter: *Emitter, cursor: core.Cursor) ?Span {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    if (cursor.close >= emitter.origins.len) return null;

    const from = emitter.origins[cursor.position];
    const held = emitter.origins[cursor.close];
    if (from == std.math.maxInt(u32)) return null;
    if (held == std.math.maxInt(u32)) return null;

    const to = std.math.add(u32, held, emitter.tokens[cursor.close].length) catch |err|
        switch (err) {
            error.Overflow => return null,
        };

    if (to > emitter.origin.len) return null;
    if (to <= from) return null;

    const offset = emitter.arena.count();

    emitter.arena.push(emitter.origin[from..to]) catch {
        emitter.arena.truncate(offset);

        return null;
    };

    carriages_normalized(emitter, .{ .offset = offset, .position = cursor.position });

    assert(emitter.arena.count() > offset);

    return .{ .offset = offset, .length = emitter.arena.count() - offset };
}

pub fn opened_type(spelled: []const u8, depths: struct { angles: *u32, brackets: *u32 }) void {
    assert(spelled.len <= std.math.maxInt(u32));
    assert(depths.angles.* <= std.math.maxInt(u32));

    if (walk.eql(spelled, "<")) {
        depths.angles.* += 1;

        return;
    }

    if (list.closes_angle(spelled)) {
        depths.angles.* -|= @intCast(spelled.len);

        return;
    }

    if (walk.eql(spelled, "[")) {
        depths.brackets.* += 1;

        return;
    }

    if (walk.eql(spelled, "]")) depths.brackets.* -|= 1;
}

fn ternary_leveled(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return;
    if (!tern.ternary_parted(emitter, position)) return;

    const wanted = tern.ternary_wanted(emitter, position) orelse return;

    try line.level(emitter, wanted);

    if (emitter.printed <= wanted) return;
    if (!walk.eql(emitter.tokens[position].text(emitter.source), "?")) return;
    if (emitter.line_first <= tern.ternary_test(emitter, position)) return;
    if (emitter.line_first >= position) return;

    emitter.printed = wanted;
}

fn parts(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    try comment.run_leveled(emitter);

    const blanked = emitter.policy.spread_blanks;

    if (blanked) {
        if (parts_blanked(emitter, position)) {
            try emitter.document.push(.hard_line);
            try emitter.document.push(.{ .blank_line = 1 });

            return;
        }
    }

    const held = line.frame(emitter);
    const clausing = held.spread == .clauses;
    const claused = clausing and comment.header_clauses(emitter, held.open);
    var commented = false;

    if (emitter.previous) |prior| {
        const prior_token = emitter.tokens[prior];
        const slashed = std.mem.startsWith(u8, prior_token.text(emitter.source), "//");
        const lined = prior_token.kind == .comment and slashed;

        commented = lined or comment.leads_line(emitter, prior);
    }

    if (held.spread == .fill) {
        const token_next = emitter.tokens[position];

        if (token_next.kind == .comment) {
            const lined_next = std.mem.startsWith(u8, token_next.text(emitter.source), "//");

            commented = commented or lined_next or list.comment_standing(emitter, position);
        } else if (list.fill_last_commented(
            emitter,
            .{ .close = held.close, .position = position },
        )) {
            commented = true;
        } else {}
    }

    const chained = list.chains_a_header(emitter) and list.operating(emitter, position);
    const softened: ir.Element = if (claused) .line else if (chained) .soft_line else .line;
    const element: ir.Element = if (commented) .hard_line else softened;

    try sole.heavy_tested(emitter);
    try sole.soled_open(emitter);
    try emitter.document.push(element);
}

fn parts_blanked(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (mark_of(emitter, position) & brace.mark_packed != 0) return false;
    if (span.wrapped_run(emitter, position)) return false;
    if (comment.part_blanked(emitter)) return false;
    if (tern.ternary_blank(emitter, position)) return false;

    const held = emitter.previous orelse return false;

    if (!comment.leads_element(emitter, held)) {
        if (list.tuple_blanked(emitter)) return false;
        if (list.specifier_blanked(emitter)) return false;
    }

    const last = comment.written_last(emitter, held);
    if (!list.blanked(emitter, .{ .position = position, .previous = last })) return false;
    return !comment.dangling_part(emitter, .{ .position = position, .previous = held });
}

fn value_lined(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.depth == 0) return;

    const prior = emitter.previous orelse return;
    if (!valued_colon(emitter, prior)) return;

    const index = emitter.depth - 1;
    if (emitter.nest[index].valued.shut != emitter.nest[index].valued.keyed) return;

    emitter.nest[index].valued.shut = 0;

    try emitter.document.push(.group_close);
}

fn marks(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth > 0);

    if (!own.hugging(emitter, position)) return;

    var casted_open = false;

    if (back_of(emitter, position)) |held| {
        if (wrap.cast_open(emitter, held)) |open| casted_open = wrap.cast_hugged(emitter, open);
    }

    const element: ir.Element = if (casted_open) .heads else .hugged;

    try emitter.document.push(element);
}

fn opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth > 0);
    assert(emitter.nest[emitter.depth - 1].open == position);

    const spread = emitter.nest[emitter.depth - 1].spread;
    const kind = emitter.tokens[position].kind;
    const filled = spread == .fill;

    emitter.nest[emitter.depth - 1].grouped = emitter.document.count();

    const shared = emitter.shared == position;
    var sharing = shared;

    if (join.closing_of(emitter, position)) |close| {
        if (list.pattern_shared(emitter, .{ .close = close, .open = position }) != null) sharing =
            true;
    }

    if (shared) emitter.shared = std.math.maxInt(u32);

    const parted = opens_parted(emitter, position, spread, sharing);
    const edged_line: ir.Element = if (parted) .hard_line else list.edged(kind);
    const comment_led = emitter.tokens[@min(position + 1, emitter.count - 1)].kind == .comment;
    const sequenced = spread != null and !comment_led and list.arrow_sequenced(emitter, position);

    if (!shared) try emitter.document.push(.group_open);
    if (filled) try emitter.document.push(.{ .filled = emitter.policy.fill_reserve });

    if (!filled) {
        if (!shared) try call.reach_marks(emitter, position);
    }

    try line.opens_broken(emitter);
    try emitter.document.push(edged_line);

    if (sequenced) try emitter.document.push(.group_open);
}

fn opens_parted(emitter: *const Emitter, position: u32, spread: ?core.Spread, sharing: bool) bool {
    assert(position < emitter.count);
    assert(emitter.depth > 0);

    const kind = emitter.tokens[position].kind;
    const closed = join.closing_of(emitter, position);

    if (!sharing) {
        if (kind == .block_start) {
            if (opens_block_parted(emitter, position, closed)) return true;
        }
    }

    if (parted_parameters(emitter, position)) return true;
    if (list.arrow_sequence_commented(emitter, position)) return true;

    if (list.sole_return_forced(emitter, position)) return true;
    if (list.signature_wide(emitter, position)) return true;
    if (list.arrow_signature_wide(emitter, position)) return true;

    if (closed) |close| {
        if (span.union_returned(emitter, .{ .close = close, .open = position })) return true;
    }

    if (kind == .block_start) {
        if (body.declared(emitter, position)) return true;
    }

    if (call.composed_arguments(emitter, position)) return true;
    if (call.curried_arguments(emitter, position)) return true;

    const close = closed orelse return false;
    if (call.arrow_typed_wide(emitter, .{ .close = close, .open = position })) return true;
    if (call.arrow_generics_wide(emitter, position)) return true;
    if (span.spread_matrix(emitter, .{ .close = close, .open = position })) return true;
    if (mark_of(emitter, position) & brace.mark_expanded != 0) return true;
    if (list.pattern_broken(emitter, .{ .close = close, .open = position })) return true;
    if (spread == null) return false;
    if (list.arguments_commented(emitter, .{ .close = close, .open = position })) return true;
    return list.comments_only(emitter, .{ .close = close, .open = position });
}

fn opens_block_parted(emitter: *const Emitter, position: u32, closed: ?u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .block_start);
    if (closed) |held| assert(held < emitter.count);

    if (closed) |close| {
        if (list.pattern_typing(
            emitter,
            .{ .close = close, .position = position },
        ) != null) return false;
        if (list.pattern_named(
            emitter,
            .{ .close = close, .open = position },
        ) != null) return false;
        if (bind.pattern_assigned(emitter, .{ .close = close, .open = position })) return false;
    }

    if (bind.binding(emitter, position)) return false;
    if (split.specifier_open(emitter, position)) return false;
    if (list.mapped_expanded(emitter, position)) return true;
    if (list.parameter_type_unparted(emitter, position)) return false;

    const held = ahead_of(emitter, position) orelse return false;
    return body.parts_at(emitter, .{ .position = held, .previous = position });
}

fn decorated_property(emitter: *const Emitter, bounds: struct { open: u32, scan: u32 }) bool {
    assert(bounds.open < bounds.scan);
    assert(bounds.scan < emitter.count);

    if (!line.word_is(emitter, bounds.scan, emitter.policy.parameter_words)) return false;

    const start = call.argument_start(emitter, .{ .open = bounds.open, .position = bounds.scan });
    return unite.decorated_word(emitter, start) == bounds.scan;
}

fn parted_parameters(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.policy.parameter_words.len == 0) return false;
    if (!emitter.tokens[position].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, position) orelse return false;
    var angles: u32 = 0;
    var commas: u32 = 0;
    var depth: u32 = 0;
    var held = false;

    assert(close > position);

    for (position + 1..close) |index| {
        const scan: u32 = @intCast(index);
        const current = emitter.tokens[scan];
        var bracketed: u32 = 0;

        opened_type(current.text(emitter.source), .{ .angles = &angles, .brackets = &bracketed });

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(current.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (angles == 0) {
                const shut = if (ahead_of(emitter, scan)) |ahead| ahead == close else false;
                const parting = current.is_punctuation(.comma) and !shut;

                commas += @intFromBool(parting);

                const headed = span.property_head(emitter, scan) or
                    decorated_property(emitter, .{ .open = position, .scan = scan });

                if (headed) held = true;
            }
        } else {}
    }

    return held and commas > 0;
}

fn closes(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth > 0);

    try curry.arrow_chain_overdue(emitter, position);
    try inset(emitter);

    const held = emitter.nest[emitter.depth - 1];
    const edged_line = list.edged(held.kind);
    const chained = held.spread == .chain or held.spread == .clauses;

    if (chained) {
        var spaced = false;

        if (emitter.previous) |prior| {
            if (emitter.tokens[prior].is_punctuation(.semicolon)) {
                spaced = comment.header_clauses(emitter, held.open);
            }
        }

        try line.closes_broken(emitter);

        const element: ir.Element = if (spaced) .line else edged_line;
        return emitter.document.push(element);
    }

    const comment_trailed = emitter.tokens[position - 1].kind == .comment;

    if (!comment_trailed) {
        if (list.arrow_sequenced(emitter, held.open)) try emitter.document.push(.group_close);
    }

    if (!closes_trailed(emitter, held, position)) {
        const typed = list.type_membered(emitter, held.open);
        const separator = if (typed) emitter.semicolon else emitter.comma;

        try emitter.document.push(.{ .if_broken = separator });
    }

    if (own.trailed_standing(emitter, position)) try emitter.document.push(.broken);

    try line.closes_broken(emitter);
    try emitter.document.push(edged_line);
}

fn closes_trailed(emitter: *const Emitter, held: core.Frame, position: u32) bool {
    assert(held.open < position);
    assert(position < emitter.count);

    if (own.trailed_already(emitter, position)) return true;
    return closes_unseparated(emitter, held, position);
}

pub fn closes_unseparated(emitter: *const Emitter, held: core.Frame, position: u32) bool {
    assert(held.open < position);
    assert(position < emitter.count);

    if (span.spread_rest(emitter, position)) return true;
    if (list.pattern_rested(emitter, position)) return true;
    if (list.paren_grouped(emitter, .{ .close = position, .open = held.open })) return true;

    if (emitter.tokens[held.open].is_punctuation(.paren_open)) {
        if (sole.awaited(emitter, held.open)) return true;
        if (sole.cast_commented(emitter, held.open)) return true;
    }

    if (!list.cast_tupled(emitter, held.open)) {
        if (list.bracket_grouped(emitter, .{ .close = position, .open = held.open })) return true;
        if (list.bracket_lookup(emitter, held.open)) return true;
    }

    if (call.imported(emitter, held.open)) return true;
    if (call.required_alias(emitter, held.open)) return true;
    if (list.mapped_key(emitter, held.open)) return true;
    if (list.computed_key(emitter, held.open)) return true;
    if (list.commented_alone(emitter, .{ .close = position, .open = held.open })) return true;

    const prior = back_of(emitter, position) orelse return false;
    return list.hole_comma(emitter, prior);
}

fn soled(emitter: *Emitter, cursor: core.Cursor, hug: bool) error{Overflow}!void {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    try emitter.document.push(.{ .verbatim = written(emitter, cursor.position) });

    if (!hug) try emitter.document.push(.space);

    try listing(emitter, cursor);

    emitter.closed = core.Frame.empty;
    emitter.closed.close = cursor.close;
    emitter.closed.open = cursor.position;
    emitter.previous = cursor.close;
    emitter.resume_at = cursor.close + 1;
    emitter.suppress_space = false;

    if (!hug) try emitter.document.push(.space);

    try emitter.document.push(.{ .verbatim = written(emitter, cursor.close) });
}

fn grouped(emitter: *Emitter, cursor: core.Cursor) error{Overflow}!void {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    const sole_list = !list.separated(emitter, cursor);
    const wide_list = sole_list and wide.import(emitter, cursor.position);

    if (sole_list) {
        if (!wide_list) return soled(emitter, cursor, false);
    }

    const broken = wide_list or
        exported_expanded(emitter, .{ .close = cursor.close, .open = cursor.position });

    const hugged_line: ir.Element = .line;
    const edged_line: ir.Element = if (broken) .hard_line else hugged_line;

    try emitter.document.push(.{ .verbatim = written(emitter, cursor.position) });
    try emitter.document.push(.group_open);
    try emitter.document.push(.indent);
    try emitter.document.push(edged_line);

    try listing(emitter, cursor);

    emitter.closed = core.Frame.empty;
    emitter.closed.close = cursor.close;
    emitter.closed.open = cursor.position;
    emitter.previous = cursor.close;
    emitter.resume_at = cursor.close + 1;
    emitter.suppress_space = false;

    try emitter.document.push(.{ .if_broken = emitter.comma });
    try emitter.document.push(.dedent);
    try emitter.document.push(edged_line);
    try emitter.document.push(.{ .verbatim = written(emitter, cursor.close) });
    try emitter.document.push(.group_close);
}

fn exported_expanded(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const word = word_before(emitter, pair.open) orelse return false;
    var head = word;

    if (walk.eql(emitter.tokens[word].text(emitter.source), "type")) {
        head = word_before(emitter, word) orelse return false;
    }

    if (!walk.eql(emitter.tokens[head].text(emitter.source), "export")) return false;

    const after = ahead_of(emitter, pair.close) orelse return false;
    if (!walk.eql(emitter.tokens[after].text(emitter.source), "from")) return false;

    const first = ahead_of(emitter, pair.open) orelse return false;
    return body.parts_at(emitter, .{ .position = first, .previous = pair.open });
}

fn listing(emitter: *Emitter, cursor: core.Cursor) error{Overflow}!void {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    var count: u32 = 0;
    var held: [core.list_item_max]Span = @splat(.{ .offset = 0, .length = 0 });
    var scan = cursor.position + 1;

    while (scan < cursor.close) {
        const stop = list.parted_at(emitter, .{ .close = cursor.close, .from = scan });

        assert(stop >= scan);

        if (scan < stop) {
            if (count == core.list_item_max) return ordered(emitter, cursor);

            const offset = emitter.arena.count();

            try list.written_into(emitter, .{ .from = scan, .to = stop });

            held[count] = .{ .offset = offset, .length = emitter.arena.count() - offset };
            count += 1;
        }

        scan = stop + 1;
    }

    for (0..count) |index| {
        if (index > 0) {
            try separates_at(emitter, false);
        }

        try listed_item(emitter, held[index]);
    }
}

fn listed_item(emitter: *Emitter, held: Span) error{Overflow}!void {
    assert(held.offset <= emitter.arena.count());
    assert(held.length <= emitter.arena.count() - held.offset);

    return emitter.document.push(.{ .verbatim_arena = held });
}

pub fn list_depth(emitter: *const Emitter, bounds: core.Bounds) u32 {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.count);

    var depth: u32 = 0;
    var deepest: u32 = 0;

    for (bounds.from..bounds.to) |index| {
        const scan: u32 = @intCast(index);
        const kind = emitter.tokens[scan].kind;

        switch (kind) {
            .block_start => {
                depth += 1;
                deepest = @max(deepest, depth);
            },
            .block_end => depth -|= 1,
            else => {
                if (bind.spans_open(emitter, scan)) depth += 1;
            },
        }
    }

    return deepest;
}

fn ordered(emitter: *Emitter, cursor: core.Cursor) error{Overflow}!void {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    var first = true;
    var scan = cursor.position + 1;

    while (scan < cursor.close) {
        const stop = list.parted_at(emitter, .{ .close = cursor.close, .from = scan });

        assert(stop >= scan);

        if (scan < stop) {
            if (!first) try separates_at(emitter, false);

            try specified(emitter, .{ .from = scan, .to = stop });

            first = false;
        }

        scan = stop + 1;
    }
}

fn specified(emitter: *Emitter, bounds: core.Bounds) error{Overflow}!void {
    assert(bounds.from < bounds.to);
    assert(bounds.to <= emitter.count);

    const offset = emitter.arena.count();

    try list.written_into(emitter, bounds);

    assert(emitter.arena.count() >= offset);

    try emitter.document.push(.{ .verbatim_arena = .{
        .offset = offset,
        .length = emitter.arena.count() - offset,
    } });
}

fn separates_at(emitter: *Emitter, broken: bool) error{Overflow}!void {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.indent <= std.math.maxInt(u32));

    try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.comma } });

    if (!broken) return emitter.document.push(.line);

    try emitter.document.push(.group_close);
    try emitter.document.push(.line);
    try emitter.document.push(.group_open);
    try emitter.document.push(.{ .filled = emitter.policy.fill_reserve });
}

fn inset(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return;
    if (emitter.depth == 0) return;

    const wanted = emitter.nest[emitter.depth - 1].inset;

    assert(emitter.policy.chain_simples);

    try line.level(emitter, wanted);
}

pub fn word_previous(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return back_of(emitter, position);
}

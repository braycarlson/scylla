const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const ir = @import("../ir.zig");
const join = @import("join.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const measure = @import("measure.zig");
const own = @import("own.zig");
const semi = @import("semi.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const soles = @import("sole.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;
const Span = @import("../../stdx.zig").bounded.Span;

const Part = enum {
    bar,
    head,
    lead,
};

const angle_return_max: u32 = 32;
const angle_return_words: []const []const u8 = &.{ "<", ",", "|", "&" };
const array_suffix_max: u32 = 64;
const bar_columns: u32 = 2;
const cast_heads: []const []const u8 = &.{ "as", "satisfies", "=>" };
const cast_words: []const []const u8 = &.{ "as", "satisfies" };
const constraint_breaks: []const []const u8 = &.{ "|", "&", "?", "=>", "extends" };
const decorator_max: u32 = 16;
const header_operand_depth: u32 = 8;
const union_returned_max: u32 = 16;

const union_open_stops: [15][]const u8 = .{
    "!=",
    "!==",
    "%",
    "&&",
    "*",
    "*=",
    "+",
    "+=",
    "-=",
    "/",
    "/=",
    "==",
    "===",
    "??",
    "||",
};

const intersect_stops: []const []const u8 = &.{
    "=>",
    "|",
    "||",
    "&&",
    "??",
    "?",
    "as",
    "satisfies",
    "is",
};

const keyword_types: []const []const u8 = &.{
    "any",
    "bigint",
    "boolean",
    "false",
    "never",
    "number",
    "object",
    "string",
    "symbol",
    "true",
    "undefined",
    "unknown",
};

const union_default_max: u32 = 16;
const checked_heads: []const []const u8 = &.{ "<", ",", ":", "=", "=>", "?" };
const test_stops: []const []const u8 = &.{ ",", ";", "=", ":" };
pub const union_group_max: u32 = 8;
const union_list_scan_max: u32 = 256;
const union_item_max: u32 = 256;
const union_outer_max: u32 = 16;
const union_scan_max: u32 = 1024;

fn closes_angles(text: []const u8) bool {
    if (text.len == 0) return false;

    for (text) |byte| {
        if (byte != '>') return false;
    }

    assert(text[0] == '>');

    return true;
}

fn spelled(emitter: *const Emitter, position: u32, text: []const u8) bool {
    assert(position < emitter.count);
    assert(text.len > 0);

    return walk.eql(emitter.tokens[position].text(emitter.source), text);
}

fn words_contain(words: []const []const u8, text: []const u8) bool {
    assert(words.len <= std.math.maxInt(u16));
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(word, text)) return true;
    }

    return false;
}

fn angle_closes_at(emitter: *const Emitter, close: u32) bool {
    assert(emitter.angled <= core.angle_depth_max);
    assert(close < emitter.count);

    for (emitter.angles[0..emitter.angled]) |angle| {
        if (angle.close == close) return true;
    }

    return false;
}

pub fn cast_union_at(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);

    const text = emitter.tokens[word].text(emitter.source);
    const casts = walk.eql(text, "as") or walk.eql(text, "satisfies");
    if (!casts) return false;

    var head = emit.ahead_of(emitter, word) orelse return false;
    if (spelled(emitter, head, "|")) head = emit.ahead_of(emitter, head) orelse return false;

    const found = span.union_bars(emitter, head, true) orelse return false;
    if (union_casted(emitter, .{ .bar = found.first, .head = head })) return false;
    return !union_hugs(emitter, .{ .head = head, .stop = found.stop });
}

pub fn chain_cast_stop(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop <= emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan < extent.stop) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (cast_union_at(emitter, scan)) return scan;
        } else {}

        scan += 1;
    }

    return null;
}

fn returned_type(emitter: *const Emitter, arrow: u32) bool {
    assert(arrow < emitter.count);

    const close = emit.back_of(emitter, arrow) orelse return false;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    const colon = emit.back_of(emitter, open) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const paren = emit.back_of(emitter, colon) orelse return false;

    assert(paren < emitter.count);

    return emitter.tokens[paren].is_punctuation(.paren_close);
}

fn union_group_list(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    if (join.angle_generic(emitter, open)) return open;

    if (spelled(emitter, open, "<")) {
        if (wrap.cast_grouped(emitter, open)) return open;
    }

    if (!emitter.tokens[open].is_punctuation(.comma)) return null;
    return union_angle_list(emitter, open);
}

pub fn angle_active(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    const angled = union_group_list(emitter, open) orelse return false;
    const close = join.angle_close(emitter, angled) orelse return false;
    return angle_closes_at(emitter, close);
}

pub fn union_owed_parameter(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (!emitter.tokens[open].is_punctuation(.colon)) return false;
    return span.union_frame(emitter, open).kind.eql(.{ .punctuation = .paren_open });
}

fn union_group_indented(emitter: *const Emitter, head: u32, casted: bool) ?struct { u32, bool } {
    assert(head < emitter.count);

    if (span.union_of(emitter, head) != null) return null;

    const found = span.union_bars(emitter, head, true) orelse return null;

    assert(found.first >= head);

    if (casted) {
        if (union_casted(emitter, .{ .bar = found.first, .head = head })) return null;
    }

    const extent: core.Extent = .{ .head = head, .stop = found.stop };
    if (union_hugs(emitter, extent)) return null;
    if (union_group_conditional(emitter, extent)) return null;
    return .{ found.stop, true };
}

pub fn union_bar_step(emitter: *const Emitter, bounds: struct { open: u32, opens: u32 }) u32 {
    assert(bounds.open < emitter.count);
    assert(bounds.opens < emitter.count);

    const barred = spelled(emitter, bounds.opens, "|");
    const chained = emit.back_of(emitter, bounds.open) == bounds.opens;

    return @intFromBool(barred and !chained);
}

pub fn union_branch_end(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const text = emitter.tokens[position].text(emitter.source);
    if (walk.eql(text, "?")) return !tern.optional(emitter, position);
    if (walk.eql(text, ":")) return tern.ternary(emitter, position);
    return false;
}

fn union_group_conditional(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (core.memo_found(
        emitter,
        .union_conditional,
        .{ .argument = extent.stop, .position = extent.head },
    )) |answer| return answer == 1;

    const found = union_conditional_scanned(emitter, extent);

    core.memo_store(
        emitter,
        .union_conditional,
        .{ .answer = @intFromBool(found), .argument = extent.stop, .position = extent.head },
    );

    return found;
}

fn union_conditional_scanned(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            const text = emitter.tokens[scan].text(emitter.source);

            const branched = walk.eql(text, "?") or
                walk.eql(text, "extends") or
                walk.eql(text, "=>");

            if (branched) return true;
        } else {}

        scan = emit.ahead_of(emitter, scan) orelse break;
    }

    return false;
}

pub fn angle_commas(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emit.roled(emitter, pair.open, brace.role_type)) return true;

    const after = emit.ahead_of(emitter, pair.close) orelse return false;
    if (!emitter.tokens[after].is_punctuation(.paren_open)) return false;

    const before = emit.back_of(emitter, pair.open) orelse return true;
    const kind = emitter.tokens[before].kind;
    if (kind == .identifier) return false;
    if (walk.is_close(kind)) return false;
    if (spelled(emitter, before, "?.")) return false;
    return !spelled(emitter, before, ">");
}

pub fn angle_signed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (emit.roled(emitter, open, brace.role_type)) return false;

    const close = join.angle_close(emitter, open) orelse return false;
    const paren = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return false;

    const prior = comment.back(emitter, open) orelse return false;
    const constructed = walk.eql(emitter.tokens[prior].text(emitter.source), "new");
    const head = if (constructed) prior else open;
    const member = comment.back(emitter, head) orelse return false;
    const members = bind.enclosing_open(emitter, head) orelse return false;

    assert(member < head);

    if (!angle_member_body(emitter, members)) return false;
    if (member == members) return true;
    if (emitter.tokens[member].is_punctuation(.semicolon)) return true;
    if (emitter.tokens[member].is_punctuation(.comma)) return true;
    return body.parts_at(emitter, .{ .position = head, .previous = member });
}

fn angle_member_body(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (emitter.tokens[open].kind != .block_start) return false;
    if (span.type_framed(emitter, open)) return true;

    const word = body.declared_word(emitter, open) orelse return false;
    return walk.eql(emitter.tokens[word].text(emitter.source), "interface");
}

pub fn angle_comments_comma(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    if (emitter.angled == 0) return;

    const text = emitter.tokens[position].text(emitter.source);
    if (std.mem.startsWith(u8, text, "//")) return;

    const angle = &emitter.angles[emitter.angled - 1];
    if (!angle.commas) return;
    if (position >= angle.close) return;
    if (emitter.depth != angle.nest) return;

    const trailing = emit.ahead_of(emitter, position) orelse return;
    const trailing_text = emitter.tokens[trailing].text(emitter.source);
    const trailing_lined = std.mem.startsWith(u8, trailing_text, "//");

    if (emitter.tokens[trailing].kind != .comment) return;

    if (!trailing_lined) {
        if (!body.parts_at(emitter, .{ .position = trailing, .previous = position })) return;
    }

    if (angle_comments_end(emitter, trailing) != angle.close) return;

    angle.commas = false;

    if (emitter.tokens[position].is_punctuation(.comma)) return;

    try emitter.document.push(.{ .if_broken = emitter.comma });
}

fn angle_comments_end(emitter: *const Emitter, trailing: u32) ?u32 {
    assert(trailing < emitter.count);
    assert(emitter.tokens[trailing].kind == .comment);

    var scan = trailing;

    for (0..core.define_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return null;
        if (emitter.tokens[held].kind != .comment) return held;

        scan = held;
    }

    return null;
}

pub fn angle_returned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    return angle_return_paren(emitter, open) != null;
}

pub fn angle_return_paren(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var scan = open;

    for (0..angle_return_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const token = emitter.tokens[held];
        const text = token.text(emitter.source);
        const marked = token.is_punctuation(.colon) or walk.eql(text, "=>");
        if (marked) return angle_return_before(emitter, held);
        if (!angle_return_passes(emitter, held)) return null;

        scan = held;
    }

    return null;
}

fn angle_return_before(emitter: *const Emitter, held: u32) ?u32 {
    assert(held < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const before = emit.back_of(emitter, held) orelse return null;
    if (!emitter.tokens[before].is_punctuation(.paren_close)) return null;

    const paren = emitter.brackets.open_of(before) orelse return null;
    if (list.parameters_fixed(emitter, .{ .close = before, .open = paren })) return null;
    return before;
}

fn angle_return_passes(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const token = emitter.tokens[held];
    if (token.kind == .identifier) return true;
    if (token.kind == .keyword) return true;
    if (emit.is_dot(emitter, held)) return true;
    return words_contain(angle_return_words, token.text(emitter.source));
}

pub fn angle_comments(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (angle_comments_sole(emitter, pair)) return false;

    const angles = emitter.brackets.angles_at(pair.open + 1);
    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (token.kind == .comment) {
                if (emitter.brackets.angles_at(scan) != angles) continue;
                if (std.mem.startsWith(u8, token.text(emitter.source), "//")) return true;

                const before = emit.back_of(emitter, scan) orelse continue;
                if (body.parts_at(emitter, .{ .position = scan, .previous = before })) return true;
            }
        } else {}
    }

    return false;
}

fn angle_comments_sole(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var named: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        if (token.kind == .comment) continue;
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;
        if (emit.is_dot(emitter, scan)) continue;

        const word = token.kind == .identifier or token.kind == .keyword;
        if (!word) return false;

        named += 1;
    }

    return named > 0;
}

pub fn annotation_closed(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.union_parts) return;
    if (!emitter.tokens[position].is_punctuation(.assign)) return;

    const level = annotation_level(emitter, position) orelse return;

    while (emitter.indent > level) {
        emitter.indent -= 1;

        try emitter.document.push(.dedent);
    }

    assert(emitter.indent <= level);

    const printed = emitter.depth == 0 or line.frame(emitter).kind == .block_start;

    if (printed) emitter.printed = @min(emitter.printed, level);
}

pub fn annotation_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.tokens[step.previous].is_punctuation(.colon)) return false;
    if (!emit.roled(emitter, step.previous, brace.role_type)) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;
    if (spelled(emitter, step.position, "|")) return false;
    return annotation_scan(emitter, step.position);
}

pub fn annotation_comment_broken(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (emitter.tokens[step.previous].kind != .comment) return false;
    if (!body.parts_at(emitter, step)) return false;

    const colon = emit.back_of(emitter, step.previous) orelse return false;
    if (annotation_comment_fits(emitter, step)) return false;
    return annotation_comment_joined(emitter, .{ .position = step.previous, .previous = colon });
}

pub fn annotation_comment_fits(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.comment_suffix) return false;

    const noted = emitter.tokens[step.previous];
    if (noted.kind != .comment) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;

    const text = noted.text(emitter.source);
    if (std.mem.startsWith(u8, text, "//")) return false;
    if (std.mem.findScalar(u8, text, '\n') != null) return false;

    const colon = emit.back_of(emitter, step.previous) orelse return false;
    if (!annotation_comment_joined(
        emitter,
        .{ .position = step.previous, .previous = colon },
    )) return false;
    if (emitter.line_first > colon) return false;

    const mapped = list.mapped_expanded(emitter, line.frame(emitter).open);
    const below = mapped and body.parts_at(emitter, step);
    if (below) return false;

    const end = annotation_end(emitter, step.position) orelse return false;

    if (!emitter.tokens[end].is_punctuation(.assign)) {
        if (semi.classed_head(emitter, line.frame(emitter).open)) return false;
    }

    const width = span.printed_columns(emitter, .{ .from = emitter.line_first, .to = end });

    assert(width > 0);

    return emitter.printed * emitter.options.indent_width + width <= emitter.options.line_width;
}

pub fn annotation_comment_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!annotation_colon(emitter, step.previous)) return false;
    if (emitter.tokens[step.position].kind != .comment) return false;
    if (emitter.depth == 0) return false;
    return line.frame(emitter).kind == .block_start;
}

pub fn annotation_colon(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[position].is_punctuation(.colon)) return false;
    if (emit.roled(emitter, position, brace.role_type)) return true;

    const mark = emit.back_of(emitter, position) orelse return false;
    if (!spelled(emitter, mark, "?")) return false;
    if (emit.roled(emitter, mark, brace.role_type)) return true;

    const sign = emit.back_of(emitter, mark) orelse return false;
    const signed = spelled(emitter, sign, "+") or spelled(emitter, sign, "-");
    return signed and emit.roled(emitter, sign, brace.role_type);
}

pub fn annotation_comment_level(emitter: *const Emitter, leading: u32) ?u32 {
    assert(leading < emitter.count);

    if (spelled(emitter, leading, "|")) return null;
    if (union_broken(emitter, leading)) return null;

    const noted = emitter.previous orelse return null;
    const colon = emit.back_of(emitter, noted) orelse return null;

    if (!annotation_comment_broken(
        emitter,
        .{ .position = leading, .previous = noted },
    )) return null;
    if (!body.parts_at(emitter, .{ .position = leading, .previous = noted })) return null;

    const opened = span.line_opened(emitter, colon) orelse return null;

    assert(opened < emitter.count);

    return line.level_at(emitter, opened);
}

fn annotation_end(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return null;

    const close = line.frame(emitter).close;
    var scan = position;

    for (0..union_scan_max) |_| {
        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or token.kind == .block_start;

        if (opens) {
            scan = join.closing_of(emitter, scan) orelse return null;
        } else if (annotation_stop(emitter, scan)) {
            if (!walk.eql(token.text(emitter.source), "=>")) return scan;
        } else {}

        const after = emit.ahead_of(emitter, scan) orelse return null;
        if (after == close) return scan;

        scan = after;
    }

    return null;
}

fn annotation_scan(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind != .comment);

    var depth: u32 = 0;
    var scan = position;

    for (0..union_scan_max) |_| {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);
        const opens = bind.bracket_opens(emitter, scan) or walk.eql(text, "<");
        const closes = walk.is_close(token.kind) or token.kind == .block_end;
        const angled = closes_angles(text);
        const plain = !opens and !closes and !angled;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return true;

            depth -= 1;
        } else if (angled) {
            depth -|= std.math.cast(u32, text.len) orelse std.math.maxInt(u32);
        } else {}

        if (plain) {
            if (depth == 0) {
                if (walk.eql(text, "|")) return false;
                if (annotation_stop(emitter, scan)) return true;
            }
        }

        scan = emit.ahead_of(emitter, scan) orelse return true;
    }

    return false;
}

fn annotation_stop(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const token = emitter.tokens[position];
    if (token.is_punctuation(.assign)) return true;
    if (token.is_punctuation(.comma)) return true;
    if (token.is_punctuation(.semicolon)) return true;
    return walk.eql(token.text(emitter.source), "=>");
}

fn constraint_grouping(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);

    if (emitter.constraint_owed != null) return null;
    if (emitter.tokens[head].kind == .comment) return null;

    const extends = emit.back_of(emitter, head) orelse return null;
    if (!constraint_listed(emitter, extends)) return null;

    const angle = tern.angle_opening(emitter, extends) orelse return null;
    const close = join.angle_close(emitter, angle) orelse return null;
    if (!angle_closes_at(emitter, close)) return null;
    return constraint_grouping_scan(emitter, .{ .close = close, .head = head });
}

fn constraint_grouping_scan(
    emitter: *const Emitter,
    bounds: struct { close: u32, head: u32 },
) ?u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.close < emitter.count);

    const angles = emitter.brackets.angles_at(bounds.head);
    var last = bounds.head;
    var scan = bounds.head;

    for (0..union_scan_max) |_| {
        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or token.kind == .block_start;
        const nested = emitter.brackets.angles_at(scan) > angles;

        if (opens) {
            scan = join.closing_of(emitter, scan) orelse return null;
        } else if (nested) {} else {
            const ends = scan == bounds.close or
                angle_ends(emitter, .{ .angles = angles, .position = scan }) or
                token.is_punctuation(.comma) or token.is_punctuation(.assign);

            if (ends) break;

            const text = token.text(emitter.source);
            const broken = words_contain(constraint_breaks, text) or token.kind == .comment;
            if (broken) return null;
        }

        last = scan;
        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return last;
}

pub fn constraint_close(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);

    const stop = emitter.constraint_owed orelse return;
    if (stop >= position) return;

    emitter.constraint_owed = null;

    try line.closes_broken(emitter);

    assert(emitter.constraint_owed == null);
}

fn constraint_listed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!spelled(emitter, open, "extends")) return false;

    const angle = tern.angle_opening(emitter, open) orelse return false;

    assert(angle < open);
    assert(emitter.brackets.angles_at(angle) < emitter.brackets.angles_at(open));

    return !emit.roled(emitter, angle, brace.role_type);
}

fn default_listed(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[equals].is_punctuation(.assign)) return false;

    const angles = emitter.brackets.angles_at(equals);
    if (angles == 0) return false;

    const angle = tern.angle_opening(emitter, equals) orelse return false;
    if (emitter.brackets.angles_at(angle) + 1 != angles) return false;
    return !emit.roled(emitter, angle, brace.role_type);
}

fn declare_grouping(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.listed <= core.binder_depth_max);

    if (emitter.listed == 0) return null;
    if (emitter.union_grouped == union_group_max) return null;

    const binder = emitter.binders[emitter.listed - 1];
    if (binder.valued) return null;
    if (binder.depth != emitter.depth) return null;
    if (emit.back_of(emitter, head) != binder.start) return null;

    const tail = emit.back_of(emitter, binder.stop) orelse return null;
    if (tail <= head) return null;
    return tail;
}

pub fn declare_group_comma(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (emitter.union_grouped == 0) return false;
    if (!emitter.tokens[previous].is_punctuation(.comma)) return false;

    const group = emitter.union_groups[emitter.union_grouped - 1];
    if (!group.declared) return false;
    if (previous <= group.head) return false;
    if (previous >= group.stop) return false;
    if (emitter.depth != group.depth) return false;
    return emitter.brackets.angles_at(previous) == group.angles;
}

fn declare_group_item(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (emitter.union_grouped == 0) return false;

    const held = emit.back_of(emitter, position) orelse return false;

    if (own.line_comment(emitter, position)) {
        if (comment.trailed_code(emitter, position) == held) return false;
    }

    return declare_group_comma(emitter, held);
}

fn decorated_end(emitter: *const Emitter, bounds: struct { close: u32, start: u32 }) ?u32 {
    assert(bounds.start < emitter.count);
    assert(bounds.close < emitter.count);

    const angles = emitter.brackets.angles_at(bounds.start);
    var depth: u32 = 0;
    var tail = bounds.start;
    var scan = bounds.start;

    while (scan < bounds.close) {
        if (tmpl.template_body(emitter, scan)) |end| {
            tail = end;
            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or token.kind == .block_start;
        const closes = walk.is_close(token.kind) or token.kind == .block_end;
        const visible = token.kind != .newline and token.kind != .comment and token.length > 0;

        if (depth == 0) {
            const listed = emitter.brackets.angles_at(scan) > angles;

            if (!listed) {
                if (token.is_punctuation(.comma)) break;
            }
        }

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return null;

            depth -= 1;
        } else {}

        if (visible) tail = scan;

        scan += 1;
    }

    return tail;
}

fn decorated_parameter(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (!emitter.policy.decorators) return null;
    if (emitter.union_grouped == union_group_max) return null;
    if (emitter.depth == 0) return null;
    if (!spelled(emitter, head, "@")) return null;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return null;

    const before = emit.back_of(emitter, head) orelse return null;

    if (before != frame.open) {
        if (!emitter.tokens[before].is_punctuation(.comma)) return null;
    }

    const start = decorators_end(emitter, head) orelse return null;
    return decorated_end(emitter, .{ .close = frame.close, .start = start });
}

fn decorator_gap(emitter: *const Emitter, position: u32) ?struct { ended: bool, expanded: bool } {
    assert(position < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (emitter.union_grouped == 0) return null;

    const group = emitter.union_groups[emitter.union_grouped - 1];
    if (!group.declared) return null;
    if (!spelled(emitter, group.head, "@")) return null;
    if (position <= group.head) return null;
    if (position > group.stop) return null;
    if (emitter.depth != group.depth) return null;
    if (emitter.brackets.angles_at(position) != group.angles) return null;

    const start = decorators_end(emitter, group.head) orelse return null;

    if (position != start) {
        if (!spelled(emitter, position, "@")) return null;
    }

    if (position > start) return null;

    return .{
        .ended = position == start and !decorated_whole(emitter, start),
        .expanded = decorators_expanded(emitter, group.head),
    };
}

fn decorated_whole(emitter: *const Emitter, start: u32) bool {
    assert(start < emitter.count);

    if (spelled(emitter, start, "...")) return true;
    if (!line.word_is(emitter, start, list.parameter_modifiers)) return false;
    return !line.word_named(emitter, start);
}

pub fn decorated_start(
    emitter: *const Emitter,
    bounds: struct { head: u32, level: u32, stop: u32 },
) u32 {
    assert(bounds.head <= bounds.stop);
    assert(bounds.stop < emitter.count);

    const seated = emitter.tokens[bounds.head].kind == .newline;
    const head = if (seated) emitter.brackets.code_after(bounds.head) orelse
        return bounds.head else bounds.head;
    if (head >= bounds.stop) return bounds.head;

    const start = decorated_word(emitter, head) orelse return bounds.head;
    if (start >= bounds.stop) return bounds.head;
    if (decorated_whole(emitter, start)) return start;
    if (decorators_expanded(emitter, head)) return start;

    const room = emitter.options.line_width -| bounds.level * emitter.options.indent_width;
    const over = span.printed_over(emitter, .{ .from = head, .to = bounds.stop }, room);

    return if (over) start else bounds.head;
}

fn decorators_part(emitter: *Emitter, position: u32) error{Overflow}!bool {
    assert(position < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    const gap = decorator_gap(emitter, position) orelse return false;
    if (gap.expanded) try emitter.document.push(.broken);
    if (!emitter.line_start) try emitter.document.push(.line);

    if (gap.ended) {
        emitter.union_grouped -= 1;

        try emitter.document.push(.group_close);
    }

    return !emitter.line_start;
}

pub fn decorator_closes(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.decorators) return false;

    var scan = previous;

    if (emitter.tokens[scan].is_punctuation(.paren_close)) {
        const open = emitter.brackets.open_of(scan) orelse return false;

        scan = emit.back_of(emitter, open) orelse return false;

        if (spelled(emitter, scan, "@")) return true;
    }

    for (0..decorator_max) |_| {
        if (emitter.tokens[scan].kind != .identifier) return false;

        const before = emit.back_of(emitter, scan) orelse return false;
        if (spelled(emitter, before, "@")) return true;
        if (!emit.is_dot(emitter, before)) return false;

        scan = emit.back_of(emitter, before) orelse return false;
    }

    return false;
}

pub fn class_decorated(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.decorators) return false;

    const led = spelled(emitter, step.position, "@");
    const end = if (led) decorators_end(emitter, step.position) orelse
        return false else step.position;
    if (!class_worded(emitter, end)) return false;
    if (decorator_closes(emitter, step.previous)) return true;
    if (!led) return false;
    if (spelled(emitter, step.previous, "=")) return true;
    return spelled(emitter, step.previous, "export") or spelled(emitter, step.previous, "default");
}

pub fn decorated_word(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);

    if (!emitter.policy.decorators) return null;
    if (!spelled(emitter, head, "@")) return null;

    const word = decorators_end(emitter, head) orelse return null;

    assert(word > head);

    return word;
}

pub fn decorated_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.decorators) return;
    if (emitter.decorated != null) return;
    if (!spelled(emitter, position, "@")) return;

    const member = decorated_member(emitter, position) orelse return;

    assert(member > position);

    emitter.decorated = member;

    try emitter.document.push(.group_open);

    if (decorators_expanded(emitter, position)) try emitter.document.push(.broken);
}

pub fn decorated_closes(emitter: *Emitter, position: u32) error{Overflow}!bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const member = emitter.decorated orelse return false;
    if (position < member) return decorated_separates(emitter, position);

    emitter.decorated = null;

    if (!emitter.line_start) try emitter.document.push(.line);

    try emitter.document.push(.group_close);

    return !emitter.line_start;
}

fn decorated_separates(emitter: *Emitter, position: u32) error{Overflow}!bool {
    assert(position < emitter.count);
    assert(emitter.decorated != null);

    if (emitter.line_start) return false;
    if (emitter.depth == 0) return false;
    if (line.frame(emitter).kind != .block_start) return false;

    const last = emitter.brackets.code_before(position) orelse return false;
    const next = emitter.brackets.code_after(last) orelse return false;
    if (!spelled(emitter, next, "@")) return false;
    if (decorator_seat(emitter, last) != position) return false;

    const from = emitter.tokens[emit.back_of(emitter, position) orelse return false].end();
    const breaks = body.parted_by(
        emitter,
        .{ .from = from, .to = emitter.tokens[position].offset },
    );

    if (breaks > 1) {
        try emitter.document.push(.hard_line);
        try emitter.document.push(.{ .blank_line = 1 });
    } else {
        try emitter.document.push(.line);
    }

    return true;
}

fn decorator_seat(emitter: *const Emitter, last: u32) ?u32 {
    assert(last < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var before = last;

    for (0..emitter.count) |_| {
        const held = emit.ahead_of(emitter, before) orelse return null;
        if (emitter.tokens[held].kind != .comment) return held;
        if (body.parts_at(emitter, .{ .position = held, .previous = before })) return held;

        before = held;
    }

    return null;
}

fn decorated_member(emitter: *const Emitter, at: u32) ?u32 {
    assert(at < emitter.count);
    assert(spelled(emitter, at, "@"));

    if (emitter.depth == 0) return null;

    const frame = line.frame(emitter);
    if (frame.kind != .block_start) return null;
    if (!semi.classed_head(emitter, frame.open)) return null;

    const before = join.coded_before(emitter, at) orelse return null;
    const held = emitter.tokens[before];
    const ended = held.kind == .block_end or held.is_punctuation(.semicolon);
    const led = before == frame.open or ended;
    if (!led) return null;

    const name = emit.ahead_of(emitter, at) orelse return null;
    if (body.parts_at(emitter, .{ .position = name, .previous = at })) return null;

    const member = decorators_end(emitter, at) orelse return null;
    if (member >= frame.close) return null;
    return member;
}

pub fn decorator_kept(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.policy.decorators) return false;

    const previous = emit.back_of(emitter, position) orelse return false;
    if (!decorator_closes(emitter, previous)) return false;
    if (emitter.tokens[position].is_punctuation(.bracket_open)) return emitter.depth > 0;
    return class_decorated(emitter, .{ .position = position, .previous = previous });
}

fn class_worded(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (spelled(emitter, position, "class")) return true;
    if (spelled(emitter, position, "export")) return true;
    if (!spelled(emitter, position, "abstract")) return false;

    const after = emit.ahead_of(emitter, position) orelse return false;
    return spelled(emitter, after, "class");
}

fn decorator_end(emitter: *const Emitter, at: u32) ?u32 {
    assert(at < emitter.count);
    assert(spelled(emitter, at, "@"));

    var name = emitter.brackets.code_after(at) orelse return null;

    if (emitter.tokens[name].is_punctuation(.paren_open)) return join.closing_of(emitter, name);

    for (0..decorator_max) |_| {
        const dot = emitter.brackets.code_after(name) orelse break;
        if (!emit.is_dot(emitter, dot)) break;

        name = emitter.brackets.code_after(dot) orelse return null;
    }

    var last = name;
    var after = emitter.brackets.code_after(last) orelse return last;

    if (spelled(emitter, after, "<")) {
        last = join.angle_close(emitter, after) orelse return null;
        after = emitter.brackets.code_after(last) orelse return last;
    }

    if (!emitter.tokens[after].is_punctuation(.paren_open)) return last;
    return join.closing_of(emitter, after);
}

fn decorators_end(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(spelled(emitter, head, "@"));

    var scan = head;

    for (0..decorator_max) |_| {
        const last = decorator_end(emitter, scan) orelse return null;
        const next = emitter.brackets.code_after(last) orelse return null;
        if (!spelled(emitter, next, "@")) return decorator_seat(emitter, last);

        scan = next;
    }

    return null;
}

fn decorator_parted(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    var before = bounds.from;

    for (bounds.from..bounds.to) |_| {
        const held = emit.ahead_of(emitter, before) orelse return false;
        if (body.parts_at(emitter, .{ .position = held, .previous = before })) return true;
        if (held >= bounds.to) return false;

        before = held;
    }

    return false;
}

fn decorators_expanded(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(spelled(emitter, head, "@"));

    var scan = head;

    for (0..decorator_max) |_| {
        const last = decorator_end(emitter, scan) orelse return false;
        const next = emitter.brackets.code_after(last) orelse return false;
        if (decorator_parted(emitter, .{ .from = last, .to = next })) return true;
        if (!spelled(emitter, next, "@")) return false;

        scan = next;
    }

    return false;
}

pub fn header_conditioned(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.policy.header_parens) return false;
    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    return condition_parted(emitter, &frame, previous);
}

fn else_head(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const word = emit.word_before(emitter, head) orelse return head;
    if (!line.word_is(emitter, word, &.{"else"})) return head;

    const held = emit.word_before(emitter, word) orelse return word;
    if (emitter.tokens[held].kind != .block_end) return word;
    return held;
}

fn condition_parted(emitter: *const Emitter, frame: *const core.Frame, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!span.wrapping_operator(emitter, previous)) return false;
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (!condition_tested(emitter, frame.open)) return false;

    const logical = condition_spelled(emitter, previous, &.{ "&&", "||", "??" });
    const rank = condition_rank(emitter, .{ .close = frame.close, .open = frame.open });
    const same = ranks_equal(.{ .other = span.binary_rank(emitter, previous), .rank = rank });
    if (!same) return false;

    if (logical) {
        const after = emit.ahead_of(emitter, previous) orelse return false;
        if (wrap.logical_tail(emitter, after)) return false;
    } else if (operand_hardened(emitter, frame, previous)) {
        return true;
    } else {
        if (!condition_ungrouped(emitter, frame, previous)) return false;
    }

    if (operand_hardened(emitter, frame, previous)) return true;

    const head = line.head_word(emitter, frame.open, emitter.policy.header_words) orelse
        return false;

    if (!line.header_word(emitter, head)) return false;

    const close = join.closing_of(emitter, frame.open) orelse return false;
    const end = condition_end(emitter, close);
    const start = else_head(emitter, head);
    const width = join.header_width(emitter, .{ .end = end, .from = start }) orelse
        condition_columns(emitter, .{ .from = start, .to = end }) orelse return false;

    return frame.seated * emitter.options.indent_width + width > emitter.options.line_width;
}

fn condition_columns(emitter: *const Emitter, bounds: core.Bounds) ?u32 {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    if (measure.commented_between(emitter, bounds)) return null;
    return span.printed_columns(emitter, bounds);
}

fn condition_end(emitter: *const Emitter, close: u32) u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, close) orelse return close;
    if (emitter.tokens[held].kind != .block_start) return close;
    return held;
}

fn condition_tested(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.word_before(emitter, open) orelse return false;
    return condition_spelled(emitter, held, &.{ "if", "while" });
}

fn condition_spelled(emitter: *const Emitter, position: u32, words: []const []const u8) bool {
    assert(position < emitter.count);
    assert(words.len > 0);

    const text = emitter.tokens[position].text(emitter.source);

    for (words) |word| {
        if (walk.eql(text, word)) return true;
    }

    return false;
}

fn ranks_equal(pair: struct { other: ?u32, rank: ?u32 }) bool {
    if (pair.rank) |held| assert(held < std.math.maxInt(u32));
    if (pair.other) |held| assert(held < std.math.maxInt(u32));

    const held = pair.rank orelse return pair.other == null;
    return pair.other == held;
}

pub fn header_operand_parted(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.policy.header_parens) return false;
    if (emitter.depth < 2) return false;
    if (!span.wrapping_operator(emitter, previous)) return false;

    const index = emitter.depth - 1;
    const frame = &emitter.nest[index];
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;

    const rank = condition_rank(emitter, .{ .close = frame.close, .open = frame.open });
    const same = ranks_equal(.{ .other = span.binary_rank(emitter, previous), .rank = rank });
    if (!same) return false;
    if (bind.sequence_spread(emitter, frame.open)) return false;

    const header = header_operand_head(emitter, index) orelse return false;
    if (!condition_framed(emitter, &emitter.nest[header])) return false;
    return header_operand_steps(emitter, .{ .header = header, .index = index });
}

fn header_operand_head(emitter: *const Emitter, index: u32) ?u32 {
    assert(index < emitter.depth);
    assert(emitter.depth <= brace.nest_depth_max);

    var header = index;

    for (0..header_operand_depth) |_| {
        if (header == 0) return null;

        const outer = &emitter.nest[header - 1];
        const framed = operand_framed(emitter, .{ .frame = &emitter.nest[header], .outer = outer });
        if (!framed) return null;

        header -= 1;

        if (condition_framed(emitter, &emitter.nest[header])) break;
        if (!emitter.nest[header].kind.eql(.{ .punctuation = .paren_open })) return null;
    }

    assert(header < index);

    return header;
}

fn header_operand_steps(emitter: *const Emitter, bounds: struct { header: u32, index: u32 }) bool {
    assert(bounds.header < bounds.index);
    assert(bounds.index < emitter.depth);

    const header_close = emitter.nest[bounds.header].close;
    var level = emitter.nest[bounds.header].seated;
    var offset: u32 = 0;
    var step = bounds.header + 1;

    while (step <= bounds.index) : (step += 1) {
        const paren = &emitter.nest[step];
        const outer = &emitter.nest[step - 1];
        const stacked = step > bounds.header + 1 and
            emit.back_of(emitter, paren.open) == outer.open;

        if (stacked) {
            offset += 1;
        } else {
            level += 1;
            offset = 0;
        }

        if (!header_operand_wide(
            emitter,
            paren,
            .{ .header = header_close, .level = level, .offset = offset },
        )) return false;
    }

    return true;
}

fn condition_framed(emitter: *const Emitter, frame: *const core.Frame) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    return condition_tested(emitter, frame.open);
}

fn operand_framed(
    emitter: *const Emitter,
    frames: struct { frame: *const core.Frame, outer: *const core.Frame },
) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (!frames.frame.kind.eql(.{ .punctuation = .paren_open })) return false;

    const left = emit.back_of(emitter, frames.frame.open) orelse return false;
    const right = emit.ahead_of(emitter, frames.frame.close) orelse return false;

    if (!operand_edged(emitter, frames.outer, left)) return false;
    if (!operand_edged(emitter, frames.outer, right)) return false;

    const flanked = operand_running(emitter, frames.outer, left) or
        operand_running(emitter, frames.outer, right);

    if (!flanked) return false;
    return !operand_branched(emitter, frames.frame);
}

fn operand_edged(emitter: *const Emitter, outer: *const core.Frame, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (held == outer.open) return true;
    if (held == outer.close) return true;
    return operand_running(emitter, outer, held);
}

fn operand_running(emitter: *const Emitter, outer: *const core.Frame, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (condition_framed(emitter, outer)) return condition_parted(emitter, outer, held);
    if (!span.wrapping_operator(emitter, held)) return false;

    const rank = condition_rank(emitter, .{ .close = outer.close, .open = outer.open });
    if (!ranks_equal(.{ .other = rank, .rank = span.binary_rank(emitter, held) })) return false;
    return bind.enclosing_open(emitter, held) == outer.open;
}

fn operand_branched(emitter: *const Emitter, frame: *const core.Frame) bool {
    assert(frame.open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = frame.open + 1;

    while (scan < frame.close) : (scan += 1) {
        const question = walk.eql(emitter.tokens[scan].text(emitter.source), "?");
        if (!question) continue;
        if (tern.optional(emitter, scan)) continue;
        if (bind.enclosing_open(emitter, scan) == frame.open) return true;
    }

    return false;
}

fn header_operand_wide(
    emitter: *const Emitter,
    frame: *const core.Frame,
    bounds: struct { header: u32, level: u32, offset: u32 },
) bool {
    assert(frame.open < emitter.count);
    assert(bounds.header < emitter.count);
    assert(bounds.level < std.math.maxInt(u32));
    assert(bounds.offset < std.math.maxInt(u32));

    var trail: u32 = 0;
    var scan = frame.close;

    for (0..header_operand_depth) |_| {
        const held = emit.ahead_of(emitter, scan) orelse break;

        if (emitter.tokens[held].is_punctuation(.paren_close)) {
            if (held != bounds.header) {
                trail += 1;
                scan = held;

                continue;
            }
        }

        if (span.wrapping_operator(emitter, held)) {
            trail += emitter.tokens[held].length + 1;
        }

        break;
    }

    const width = span.printed_columns(
        emitter,
        .{ .from = frame.open, .to = frame.close },
    ) + trail + bounds.offset;
    return bounds.level * emitter.options.indent_width + width > emitter.options.line_width;
}

fn operand_hardened(emitter: *const Emitter, frame: *const core.Frame, operator: u32) bool {
    assert(operator < emitter.count);
    assert(frame.open < emitter.count);

    if (!split.unsourced(emitter)) return false;

    const rank = span.binary_rank(emitter, operator) orelse return false;
    const to = ungrouped_to(emitter, frame, .{ .operator = operator, .rank = rank });

    return span.hardened(emitter, .{ .from = operator, .to = to });
}

fn condition_ungrouped(emitter: *const Emitter, frame: *const core.Frame, operator: u32) bool {
    assert(operator < emitter.count);
    assert(frame.open < emitter.count);

    const rank = span.binary_rank(emitter, operator) orelse return false;
    const from = ungrouped_from(emitter, frame, .{ .operator = operator, .rank = rank });
    const to = ungrouped_to(emitter, frame, .{ .operator = operator, .rank = rank });
    const left = ungrouped_left(emitter, .{ .from = from, .operator = operator });
    const right = ungrouped_right(emitter, .{ .operator = operator, .to = to });

    return left or right;
}

fn ungrouped_from(
    emitter: *const Emitter,
    frame: *const core.Frame,
    bounds: struct { operator: u32, rank: u32 },
) u32 {
    assert(bounds.operator < emitter.count);
    assert(frame.open < emitter.count);
    assert(bounds.rank < std.math.maxInt(u32));

    var from = bounds.operator;
    var depth: u32 = 0;

    while (emit.back_of(emitter, from)) |held| {
        if (held <= frame.open) break;

        assert(held < from);

        const kind = emitter.tokens[held].kind;

        if (walk.is_close(kind)) {
            depth += 1;
        } else if (bind.bracket_opens(emitter, held)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (ungrouped_floored(
                emitter,
                .{ .held = held, .operator = bounds.operator, .rank = bounds.rank },
            )) break;
        } else {}

        from = held;
    }

    return from;
}

fn ungrouped_to(
    emitter: *const Emitter,
    frame: *const core.Frame,
    bounds: struct { operator: u32, rank: u32 },
) u32 {
    assert(bounds.operator < emitter.count);
    assert(frame.open < emitter.count);
    assert(bounds.rank < std.math.maxInt(u32));

    var to = bounds.operator;
    var depth: u32 = 0;

    while (emit.ahead_of(emitter, to)) |held| {
        if (held >= frame.close) break;

        assert(held > to);

        const kind = emitter.tokens[held].kind;

        if (bind.bracket_opens(emitter, held)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (ungrouped_floored(
                emitter,
                .{ .held = held, .operator = bounds.operator, .rank = bounds.rank },
            )) break;
        } else {}

        to = held;
    }

    return to;
}

fn ungrouped_floored(
    emitter: *const Emitter,
    bounds: struct { held: u32, operator: u32, rank: u32 },
) bool {
    assert(bounds.operator < emitter.count);
    assert(bounds.held < emitter.count);

    if (bounds.held == bounds.operator) return false;
    return span.binary_rank(emitter, bounds.held) == bounds.rank;
}

fn ungrouped_left(emitter: *const Emitter, bounds: struct { from: u32, operator: u32 }) bool {
    assert(bounds.from <= bounds.operator);
    assert(bounds.operator < emitter.count);

    if (bounds.from >= bounds.operator) return false;

    const tail = emit.back_of(emitter, bounds.operator) orelse return false;
    if (tail < bounds.from) return false;
    return soles.binary_familied(emitter, .{ .head = bounds.from, .stop = tail }, false);
}

fn ungrouped_right(emitter: *const Emitter, bounds: struct { operator: u32, to: u32 }) bool {
    assert(bounds.operator <= bounds.to);
    assert(bounds.to < emitter.count);

    if (bounds.to <= bounds.operator) return false;

    const head = emit.ahead_of(emitter, bounds.operator) orelse return false;
    if (head > bounds.to) return false;
    return soles.binary_familied(emitter, .{ .head = head, .stop = bounds.to }, false);
}

fn condition_rank(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    const extent: core.Extent = .{ .head = pair.open, .stop = pair.close };
    if (core.memo_extent(emitter, .condition_rank, extent)) |held| return held.value;

    const rank = condition_rank_scan(emitter, pair);

    core.memo_store_extent(emitter, .condition_rank, extent, rank);

    return rank;
}

fn condition_rank_scan(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(pair.close < emitter.count);

    var held: ?u32 = null;
    var scan = pair.open + 1;

    while (scan < pair.close) {
        if (call.spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        if (walk.is_open(emitter.tokens[scan].kind)) {
            const shut = emitter.brackets.close_of(scan) orelse return held;

            assert(shut > scan);

            scan = shut + 1;

            continue;
        }

        if (condition_branched(emitter, scan)) return null;

        if (span.binary_rank(emitter, scan)) |rank| {
            held = if (held) |found| @min(found, rank) else rank;
        }

        scan += 1;
    }

    return held;
}

fn condition_branched(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[position].text(emitter.source), "?")) return false;
    return !tern.optional(emitter, position);
}

pub fn hole_operand_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.jsxed == 0) return;

    if (hole_operand_closing(emitter, position)) |closing| {
        const open, const rank = closing;

        if (hole_stepped(
            emitter,
            .{ .open = open, .rank = rank, .to = position },
        )) try line.closes_broken(emitter);

        try emitter.document.push(.group_close);

        return;
    }

    const open = bind.enclosing_open(emitter, position) orelse return;

    _, const rank = hole_operand(emitter, open) orelse return;
    const before = emit.back_of(emitter, position) orelse return;

    if (before == open) {
        try emitter.document.push(.group_open);

        return;
    }

    if (!hole_operator(emitter, .{ .open = open, .rank = rank, .scan = before })) return;

    if (!hole_stepped(
        emitter,
        .{ .open = open, .rank = rank, .to = before },
    )) try line.opens_broken(emitter);

    try emitter.document.push(.soft_line);
}

pub fn hole_operand_owned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.jsxed == 0) return false;
    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (hole_operand(emitter, frame.open) == null) return false;
    return position <= frame.close;
}

fn hole_operand_closing(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.jsxed > 0);

    const open = emitter.brackets.open_of(position) orelse return null;

    _, const rank = hole_operand(emitter, open) orelse return null;

    return .{ open, rank };
}

fn hole_stepped(emitter: *const Emitter, bounds: struct { open: u32, rank: u32, to: u32 }) bool {
    assert(bounds.open < bounds.to);
    assert(bounds.to < emitter.count);
    assert(bounds.rank < std.math.maxInt(u32));

    var scan = bounds.open + 1;

    while (scan < bounds.to) : (scan += 1) {
        if (hole_operator(
            emitter,
            .{ .open = bounds.open, .rank = bounds.rank, .scan = scan },
        )) return true;
    }

    return false;
}

fn hole_operator(emitter: *const Emitter, bounds: struct { open: u32, rank: u32, scan: u32 }) bool {
    assert(bounds.open < bounds.scan);
    assert(bounds.scan < emitter.count);

    if (span.binary_rank(emitter, bounds.scan) != bounds.rank) return false;
    return bind.enclosing_open(emitter, bounds.scan) == bounds.open;
}

fn intersect_assigned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    for (emitter.assigned[0..emitter.assigns]) |held| {
        if (position < held.close) return true;
    }

    return false;
}

pub fn intersect_broken(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const open = intersect_open(emitter, previous) orelse return false;
    return intersect_broken_wide(emitter, .{ .open = open, .previous = previous });
}

pub fn intersect_joined(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const open = intersect_open(emitter, previous) orelse return false;
    return !intersect_broken_wide(emitter, .{ .open = open, .previous = previous });
}

fn intersect_open(emitter: *const Emitter, previous: u32) ?u32 {
    assert(previous < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.union_parts) return null;
    if (!spelled(emitter, previous, "&")) return null;
    if (emitter.brackets.angles_at(previous) > 0) return null;

    const open = span.union_open(emitter, previous) orelse return null;
    if (!span.union_typed(emitter, open)) return null;

    if (emitter.depth > 0) {
        const frame = line.frame(emitter);

        if (frame.kind == .block_start) {
            const flat = !frame.bodied and !frame.parted;
            if (flat) return null;
        }
    }

    if (intersect_broken_stale(emitter, open)) return null;
    if (intersect_broken_objected(emitter, previous)) return null;
    return open;
}

fn intersect_broken_stale(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (spelled(emitter, open, "?")) {
        if (!tern.optional(emitter, open)) return true;
    }

    if (emitter.tokens[open].is_punctuation(.colon)) {
        if (tern.ternary(emitter, open)) return true;
    }

    if (span.predicate_is(emitter, open)) return true;

    const held = emit.back_of(emitter, open) orelse return false;
    return emitter.tokens[held].is_punctuation(.paren_close);
}

fn intersect_broken_objected(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(spelled(emitter, previous, "&"));

    if (emit.ahead_of(emitter, previous)) |held| {
        if (emitter.tokens[held].kind == .block_start) return true;
    }

    const held = emit.back_of(emitter, previous) orelse return false;
    return emitter.tokens[held].kind == .block_end;
}

fn intersect_broken_wide(
    emitter: *const Emitter,
    bounds: struct { open: u32, previous: u32 },
) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.previous < emitter.count);

    const stop, const forced = intersect_stop(emitter, bounds.open) orelse return false;

    if (forced) return true;

    var trailing: u32 = 0;

    if (emit.ahead_of(emitter, stop)) |after| {
        const token = emitter.tokens[after];

        if (token.is_punctuation(.comma)) trailing = 1;
        if (token.is_punctuation(.semicolon)) trailing = 1;

        if (token.is_punctuation(.assign)) {
            trailing = union_defaulted(emitter, .{ .equals = after, .open = bounds.open }) orelse 2;
        }
    }

    const from, const level =
        intersect_seat(emitter, .{ .open = bounds.open, .position = bounds.previous });
    const width = span.printed_columns(emitter, .{ .from = from, .to = stop }) + trailing;

    assert(trailing < std.math.maxInt(u32));

    return level * emitter.options.indent_width + width > emitter.options.line_width;
}

pub fn intersect_chained(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;
    if (!emit.roled(emitter, open, brace.role_type)) return null;

    const ampersand = emit.back_of(emitter, open) orelse return null;
    if (!spelled(emitter, ampersand, "&")) return null;

    const held = emit.back_of(emitter, ampersand) orelse return null;
    if (emitter.tokens[held].kind != .block_end) return null;

    const curly = emitter.brackets.open_of(held) orelse return null;
    const before = emit.back_of(emitter, curly) orelse return null;
    if (!spelled(emitter, before, "&")) return null;

    assert(curly < open);

    return line.level_at(emitter, curly);
}

fn intersect_gap(emitter: *Emitter, position: u32) error{Overflow}!bool {
    assert(position < emitter.count);

    const ampersand = intersect_group_member(emitter, position) orelse return false;

    assert(ampersand <= position);
    assert(emitter.intersect_group != null);

    if (ampersand == position) return false;
    if (emitter.tokens[position].kind == .block_start) return false;

    if (emitter.tokens[position].kind == .comment) {
        if (!body.parts_at(emitter, .{ .position = position, .previous = ampersand })) return false;
    }

    if (emit.back_of(emitter, ampersand)) |held| {
        if (emitter.tokens[held].kind == .block_end) return false;
    }

    const group = emitter.intersect_group orelse return false;
    if (!group.lined) return false;

    if (!group.indented) {
        var updated = group;

        updated.indented = true;
        emitter.intersect_group = updated;

        try line.opens_broken(emitter);
    }

    const step: core.Step = .{ .position = position, .previous = position - 1 };
    const noted = emitter.tokens[position - 1].kind == .comment;
    const stands = noted and body.parts_at(emitter, step);

    try emitter.document.push(if (stands) .hard_line else .line);

    return true;
}

pub fn intersect_group_close(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position <= emitter.count);

    const group = emitter.intersect_group orelse return;
    if (group.stop >= position) return;

    emitter.intersect_group = null;

    if (group.indented) try line.closes_broken(emitter);
    if (group.lined) try emitter.document.push(.group_close);

    assert(emitter.intersect_group == null);
}

pub fn intersect_group_joined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const member = intersect_group_member(emitter, position);

    if (member) |held| assert(held <= position);

    return member != null;
}

fn intersect_group_member(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const group = emitter.intersect_group orelse return null;
    if (position > group.stop) return null;
    if (emitter.depth != group.depth) return null;
    if (emitter.brackets.angles_at(position) != group.angles) return null;
    if (spelled(emitter, position, "&")) return position;

    const held = join.coded_before(emitter, position) orelse return null;
    if (!spelled(emitter, held, "&")) return null;
    return held;
}

pub fn checked_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (union_checked(emitter, position)) |stop| {
        return union_group_checked(emitter, .{ .position = position, .stop = stop });
    }

    return intersect_group_opened(emitter, position, true);
}

pub fn intersect_group_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return intersect_group_opened(emitter, position, false);
}

fn intersect_group_opened(
    emitter: *Emitter,
    position: u32,
    checked: bool,
) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const stop, const lined = intersect_grouping(emitter, position) orelse return;
    if (intersect_checked(emitter, stop) != checked) return;

    emitter.intersect_group = .{
        .stop = stop,
        .depth = emitter.depth,
        .angles = emitter.brackets.angles_at(position),
        .indented = false,
        .lined = lined,
    };

    if (!lined) return;

    if (emitter.assign_hug) {
        const tests = intersect_tested(emitter, .{ .from = position, .to = stop });
        const assigned = !tests and intersect_assigned(emitter, position);

        if (assigned) {
            emitter.assign_hug = false;

            try emitter.document.push(.heads);
        }
    }

    try emitter.document.push(.group_open);
}

fn intersect_checked(emitter: *const Emitter, stop: u32) bool {
    assert(stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.union_parts) return false;

    const after = emitter.brackets.code_after(stop) orelse return false;
    return spelled(emitter, after, "extends");
}

fn intersect_tested(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    if (!emitter.policy.union_parts) return false;
    if (intersect_checked(emitter, bounds.to)) return true;

    if (emitter.brackets.code_before(bounds.from)) |held| {
        if (spelled(emitter, held, "extends")) return true;
    }

    return false;
}

fn intersect_grouping(emitter: *const Emitter, head: u32) ?struct { u32, bool } {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.union_parts) return null;
    if (emitter.intersect_group != null) return null;
    if (emitter.tokens[head].kind == .comment) return null;

    const open = intersect_grouping_open(emitter, head) orelse return null;
    const argued = intersect_argued(emitter, open);

    const tested = mapped_in(emitter, open) or
        (spelled(emitter, open, "extends") and extends_tests(emitter, open));

    const held = argued or tested or
        intersect_grouping_stale(emitter, open) or
        intersect_enclosed(emitter, open);

    const parameter = !held and intersect_parameter(emitter, open);

    if (!held) {
        if (!parameter) return null;
    }

    const typed = argued or tested or span.union_typed(emitter, open) or
        constraint_listed(emitter, open) or default_listed(emitter, open) or
        intersect_tupled(emitter, open);
    if (!typed) return null;

    const found = intersect_grouping_scan(emitter, head) orelse return null;

    if (parameter) {
        if (!found.commented) return null;
    }

    if (found.commented) {
        if (spelled(emitter, open, "=>")) return null;
    }

    return .{ found.ending, found.lined };
}

const intersect_leads: []const []const u8 = &.{ ",", "<", "[", "extends" };

fn intersect_grouping_open(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = emit.back_of(emitter, head) orelse return null;
    if (emitter.tokens[open].kind != .comment) return open;
    if (!split.unsourced(emitter)) return open;

    const coded = join.coded_before(emitter, open) orelse return open;
    const text = emitter.tokens[coded].text(emitter.source);
    return if (words_contain(intersect_leads, text)) coded else open;
}

fn intersect_tupled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const token = emitter.tokens[open];
    const listed = token.is_punctuation(.comma) or token.is_punctuation(.bracket_open);
    if (!listed) return false;
    return intersect_enclosed(emitter, open);
}

fn intersect_enclosed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (spelled(emitter, open, "=>")) return true;
    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    const token = emitter.tokens[open];

    if (token.is_punctuation(.colon)) {
        return frame.kind == .block_start and !frame.bodied and !frame.parted;
    }

    if (token.is_punctuation(.paren_open)) return emit.roled(emitter, open, brace.role_type);

    const listed = token.is_punctuation(.comma) or token.is_punctuation(.bracket_open);
    if (!listed) return false;
    if (!frame.kind.eql(.{ .punctuation = .bracket_open })) return false;
    return emit.roled(emitter, frame.open, brace.role_type);
}

fn intersect_parameter(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (!emitter.tokens[open].is_punctuation(.colon)) return false;

    const kind = line.frame(emitter).kind;
    if (kind.eql(.{ .punctuation = .bracket_open })) return true;
    return kind == .block_start or kind.eql(.{ .punctuation = .paren_open });
}

fn intersect_grouping_stale(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (spelled(emitter, open, "as")) return true;
    if (spelled(emitter, open, "satisfies")) return true;
    if (span.predicate_is(emitter, open)) return true;
    if (constraint_listed(emitter, open)) return true;
    if (default_listed(emitter, open)) return true;
    if (!emitter.tokens[open].is_punctuation(.colon)) return false;

    const held = emit.back_of(emitter, open) orelse return false;
    return emitter.tokens[held].is_punctuation(.paren_close);
}

fn intersect_grouping_scan(
    emitter: *const Emitter,
    head: u32,
) ?struct { commented: bool, ending: u32, lined: bool } {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angles = emitter.brackets.angles_at(head);
    var commented = false;
    var depth: u32 = 0;
    var found = false;
    var ending = head;
    var lined = false;
    var scan = head;

    for (0..union_scan_max) |_| {
        const kind = emitter.tokens[scan].kind;

        if (intersect_grouping_commented(emitter, scan)) {
            commented = commented or depth == 0;
            ending = scan;
            scan = emit.ahead_of(emitter, scan) orelse break;

            continue;
        }

        if (bind.bracket_opens(emitter, scan)) {
            if (intersect_grouping_braced(
                emitter,
                .{ .depth = depth, .head = head, .scan = scan },
            )) break;

            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) break;

            depth -= 1;
        } else if (depth == 0) {
            if (angle_ends(emitter, .{ .angles = angles, .position = scan })) break;

            if (emitter.brackets.angles_at(scan) == angles) {
                if (intersect_grouping_ends(emitter, .{ .angles = angles, .scan = scan })) break;

                found = found or spelled(emitter, scan, "&");
                lined = lined or intersect_grouping_lined(emitter, scan);
            }
        } else {}

        ending = scan;
        scan = emit.ahead_of(emitter, scan) orelse break;
    }

    if (!found) return null;
    if (ending <= head) return null;
    if (spelled(emitter, ending, "&")) return null;
    return .{ .commented = commented, .ending = ending, .lined = lined };
}

fn intersect_grouping_commented(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    if (token.kind != .comment) return false;

    const ampersand = emit.back_of(emitter, scan) orelse return false;
    if (!spelled(emitter, ampersand, "&")) return false;

    if (!std.mem.startsWith(u8, token.text(emitter.source), "//")) {
        const below = emit.ahead_of(emitter, scan) orelse return false;
        const opens = body.parts_at(emitter, .{ .position = scan, .previous = ampersand });
        const stands = opens and body.parts_at(emitter, .{ .position = below, .previous = scan });
        if (!stands) return false;
    }

    const before = emit.back_of(emitter, ampersand) orelse return false;
    if (emitter.tokens[before].kind == .block_end) return false;

    const after = emit.ahead_of(emitter, scan) orelse return false;
    if (emitter.tokens[after].kind == .comment) return false;
    return emitter.tokens[after].kind != .block_start;
}

fn intersect_grouping_braced(
    emitter: *const Emitter,
    bounds: struct { depth: u32, head: u32, scan: u32 },
) bool {
    assert(bounds.head <= bounds.scan);
    assert(bounds.scan < emitter.count);

    if (emitter.tokens[bounds.scan].kind != .block_start) return false;
    if (bounds.depth > 0) return false;
    if (bounds.scan == bounds.head) return false;
    return !ampersand_before(emitter, bounds.scan);
}

fn intersect_grouping_ends(
    emitter: *const Emitter,
    bounds: struct { angles: u32, scan: u32 },
) bool {
    assert(bounds.scan < emitter.count);
    assert(emitter.brackets.angles_at(bounds.scan) == bounds.angles);

    const token = emitter.tokens[bounds.scan];
    if (token.is_punctuation(.comma)) return true;
    if (token.is_punctuation(.semicolon)) return true;
    if (token.is_punctuation(.assign)) return true;
    if (token.is_punctuation(.colon)) return true;
    if (token.kind == .comment) return true;
    if (words_contain(intersect_stops, token.text(emitter.source))) return true;
    if (spelled(emitter, bounds.scan, "extends")) return true;
    return emitter.brackets.angles_at(bounds.scan) < bounds.angles;
}

fn intersect_grouping_lined(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!spelled(emitter, scan, "&")) return false;

    const before = emit.back_of(emitter, scan) orelse return false;
    if (emitter.tokens[before].kind == .block_end) return false;

    const after = emit.ahead_of(emitter, scan) orelse return false;
    return emitter.tokens[after].kind != .block_start;
}

fn intersect_argued(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    const listed = union_group_list(emitter, open) orelse return false;
    const close = join.angle_close(emitter, listed) orelse return false;

    for (emitter.angles[0..emitter.angled]) |held| {
        if (held.close == close) return true;
    }

    return false;
}

pub fn intersect_led(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.union_parts) return false;
    if (!spelled(emitter, position, "&")) return false;

    const open = span.union_open(emitter, position) orelse return false;
    return span.union_typed(emitter, open);
}

pub fn intersect_level(emitter: *const Emitter, leading: u32) ?u32 {
    assert(leading < emitter.count);

    if (emitter.tokens[leading].kind == .block_start) return null;

    const ampersand = join.coded_before(emitter, leading) orelse return null;
    if (!intersect_led(emitter, ampersand)) return null;
    if (emitter.brackets.angles_at(ampersand) > 0) return null;

    if (emit.back_of(emitter, ampersand)) |held| {
        if (emitter.tokens[held].kind == .block_end) return null;
    }

    const open = span.union_open(emitter, ampersand) orelse return null;
    const head = line.coding(emitter, open) orelse return null;
    const found = line.at(emitter, head) orelse return null;
    const commented = comment_before(emitter, head);

    assert(found.start > 0);

    if (found.start - 1 != head) {
        const broken = intersect_assigned_wide(emitter, .{
            .ampersand = ampersand,
            .equals = open,
            .level = found.level,
            .start = found.start - 1,
        });

        if (!broken) return null;
        assert(found.level + 2 < std.math.maxInt(u32));

        return found.level + 2;
    }

    if (!commented) return null;
    assert(found.level + 1 < std.math.maxInt(u32));

    return found.level + 1;
}

fn intersect_assigned_wide(
    emitter: *const Emitter,
    bounds: struct { ampersand: u32, equals: u32, level: u32, start: u32 },
) bool {
    assert(bounds.equals < bounds.ampersand);
    assert(bounds.start < emitter.count);

    if (!emitter.typed) return false;
    if (!emitter.tokens[bounds.equals].is_punctuation(.assign)) return false;
    if (bounds.start > bounds.equals) return false;
    if (own.alias_refused(emitter, bounds.equals)) return false;

    const parted = own.alias_wide(emitter, .{
        .equals = bounds.equals,
        .level = bounds.level,
        .opens = bounds.start,
    });
    const width = span.printed_columns(emitter, .{
        .from = parted orelse bounds.start,
        .to = intersect_breakable(emitter, bounds.equals),
    });

    return bounds.level * emitter.options.indent_width + width > emitter.options.line_width;
}

fn intersect_breakable(emitter: *const Emitter, equals: u32) u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = equals;

    for (0..emitter.count) |_| {
        const next = emit.ahead_of(emitter, scan) orelse return scan;
        const token = emitter.tokens[next];
        if (spelled(emitter, next, "&")) return next;
        if (token.is_punctuation(.semicolon)) return scan;

        if (spelled(emitter, next, "<")) {
            const close = join.angle_close(emitter, next) orelse return next;
            const head = emit.ahead_of(emitter, next) orelse return next;
            if (!join.angle_hugged(emitter, .{ .close = close, .head = head })) return next;

            scan = close;
        } else {
            if (walk.is_open(token.kind)) return next;

            scan = next;
        }
    }

    return scan;
}

fn comment_before(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, position) orelse return false;
    return emitter.tokens[held].kind == .comment;
}

fn setter_annotated(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var name = emit.back_of(emitter, colon) orelse return false;
    if (spelled(emitter, name, "?")) name = emit.back_of(emitter, name) orelse return false;
    if (emitter.tokens[name].kind != .identifier) return false;

    const open = emit.back_of(emitter, name) orelse return false;
    return list.setter_parameters(emitter, open);
}

pub fn union_aligns(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.union_stopped <= core.union_align_max);

    if (!spelled(emitter, position, "|")) {
        if (bar_behind(emitter, position) == null) return;
    }

    const part = union_parted(emitter, position) orelse return;
    if (part == .lead) return;

    if (part == .bar) {
        if (bar_commented(emitter, position)) return;
    }

    try union_opens(emitter, position);
}

pub fn union_hugs(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (bar_behind(emitter, extent.head) != null) return false;

    var named = false;
    var from = extent.head;

    for (0..emitter.count) |_| {
        const bar = span.union_bar_after(emitter, .{ .head = from, .stop = extent.stop });
        const before = if (bar) |held| emit.back_of(emitter, held) else null;
        const to = before orelse extent.stop;
        const text = emitter.tokens[from].text(emitter.source);

        if (emitter.tokens[from].kind == .comment) return false;
        if (emitter.tokens[to].kind == .comment) return false;

        const nulled = walk.eql(text, "void") or walk.eql(text, "null");
        const voids = from == to and nulled;

        if (!voids) {
            if (named) return false;
            if (!union_hugs_named(emitter, .{ .from = from, .to = to })) return false;

            named = true;
        }

        from = emit.ahead_of(emitter, bar orelse break) orelse break;
    }

    return named;
}

fn union_hugs_named(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);

    const braced = emitter.tokens[bounds.from].kind == .block_start and
        emitter.tokens[bounds.to].kind == .block_end;

    if (braced) return true;

    if (bounds.from != bounds.to) {
        const after = emit.ahead_of(emitter, bounds.from) orelse return false;
        const joined = emit.is_dot(emitter, after) or line.word_is(emitter, after, &.{ "(", "<" });
        if (!joined) return false;
    } else if (emitter.policy.chain_simples) {
        const text = emitter.tokens[bounds.from].text(emitter.source);
        if (words_contain(keyword_types, text)) return false;
    } else {}

    if (emitter.tokens[bounds.to].kind == .identifier) return true;
    return walk.eql(emitter.tokens[bounds.to].text(emitter.source), ">");
}

pub fn union_led(emitter: *const Emitter, held: *const span.Union) bool {
    assert(held.open < emitter.count);
    assert(held.head < emitter.count);

    const lead = held.lead orelse return false;
    return bar_commented(emitter, lead);
}

pub fn setter_led(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const bar = emit.ahead_of(emitter, colon) orelse return false;
    if (!bar_commented(emitter, bar)) return false;
    return setter_annotated(emitter, colon);
}

fn bar_behind(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.comment_suffix) return null;
    if (emitter.tokens[position].kind == .comment) return null;

    const noted = emit.back_of(emitter, position) orelse return null;
    if (emitter.tokens[noted].kind != .comment) return null;

    const bar = join.coded_before(emitter, position) orelse return null;
    if (!bar_commented(emitter, bar)) return null;

    assert(bar < noted);

    return bar;
}

fn bar_commented(emitter: *const Emitter, bar: u32) bool {
    assert(bar < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.comment_suffix) return false;
    if (!spelled(emitter, bar, "|")) return false;

    const head = line.coding(emitter, bar) orelse return false;

    for (emitter.tokens[bar + 1 .. head]) |token| {
        if (token.kind != .comment) continue;

        const text = token.text(emitter.source);
        if (std.mem.startsWith(u8, text, "//")) return true;
        if (std.mem.findScalar(u8, text, '\n') != null) return true;
    }

    return false;
}

fn union_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.union_stopped <= core.union_align_max);

    if (emitter.union_stopped == core.union_align_max) return;

    const held = span.union_of(emitter, position) orelse return;

    emitter.union_stops[emitter.union_stopped] = held.stop;
    emitter.union_stopped += 1;

    try emitter.document.push(.@"align");
}

pub fn union_brace_fits(emitter: *const Emitter, held: *const span.Union) bool {
    assert(held.open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = span.union_frame(emitter, held.open);
    if (frame.kind != .block_start) return false;
    if (frame.bodied) return false;
    if (frame.parted) return false;
    if (frame.open > held.open) return false;
    if (frame.close < held.head) return false;

    const found = line.at(emitter, frame.open) orelse return false;
    var trailing: u32 = 0;

    if (emit.ahead_of(emitter, frame.close)) |after| {
        const token = emitter.tokens[after];

        if (token.is_punctuation(.comma)) trailing = 1;
        if (token.is_punctuation(.semicolon)) trailing = 1;
    }

    assert(found.start > 0);

    const width =
        span.printed_columns(emitter, .{ .from = found.start - 1, .to = frame.close }) + trailing;
    return found.level * emitter.options.indent_width + width <= emitter.options.line_width;
}

fn union_angle_heads(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = join.coded_before(emitter, position) orelse return false;
    if (emitter.tokens[held].is_punctuation(.comma)) return true;
    if (spelled(emitter, held, "<")) return true;
    return spelled(emitter, held, "|");
}

fn union_angle_led(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!union_angle_heads(emitter, position)) return false;

    const held = span.union_of(emitter, position) orelse return false;
    if (!union_listed(emitter, held.open)) return false;
    return held.head == position;
}

pub fn union_angle_framed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const held = span.union_of(emitter, position) orelse return false;
    if (!union_listed(emitter, held.open)) return false;
    return bars_contain(emitter, &held, position);
}

pub fn union_angle_item(emitter: *const Emitter, comma: u32) bool {
    assert(comma < emitter.count);

    if (emitter.depth == 0) {
        if (emitter.typed) return false;
    }

    if (!emitter.tokens[comma].is_punctuation(.comma)) return false;
    return union_angle_list(emitter, comma) != null;
}

fn union_angle_list(emitter: *const Emitter, comma: u32) ?u32 {
    assert(comma < emitter.count);

    const angles = emitter.brackets.angles_at(comma);
    if (angles == 0) return null;

    const depth = angles - 1;
    var scan = comma;

    for (0..union_list_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;
        const closes = walk.is_close(kind) or kind == .block_end;

        if (closes) {
            scan = emitter.brackets.open_of(held) orelse return null;

            continue;
        }

        const opened = walk.is_open(kind) or kind == .block_start;
        if (opened) return null;

        const angled = emitter.brackets.angles_at(held) == depth and spelled(emitter, held, "<");

        if (angled) {
            if (join.angle_generic(emitter, held)) return held;
            return null;
        }

        scan = held;
    }

    return null;
}

pub fn union_angled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!spelled(emitter, open, "<")) return false;
    if (!join.angle_generic(emitter, open)) return false;

    const close = join.angle_close(emitter, open) orelse return false;
    if (union_angled_broken(emitter, .{ .close = close, .open = open })) return false;
    if (union_angled_braced(emitter, .{ .close = close, .open = open })) return true;
    return !union_angle_returned(emitter, open);
}

fn union_angled_braced(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);

    var depth: u32 = 0;
    var scan = pair.open + 1;
    var braced = false;

    while (scan < pair.close) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            if (depth == 0) {
                if (kind == .block_start) braced = true;
            }

            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else {}

        scan += 1;
    }

    return braced;
}

fn union_angled_breaks(emitter: *const Emitter, bounds: struct { angles: u32, scan: u32 }) bool {
    assert(bounds.scan < emitter.count);

    if (emitter.tokens[bounds.scan].is_punctuation(.comma)) {
        if (emitter.brackets.angles_at(bounds.scan) == bounds.angles) return true;
    }

    const text = emitter.tokens[bounds.scan].text(emitter.source);
    return walk.eql(text, "extends") or walk.eql(text, "=");
}

fn union_angled_broken(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);

    const angles = emitter.brackets.angles_at(pair.open) + 1;
    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (union_angled_breaks(emitter, .{ .angles = angles, .scan = scan })) return true;
        } else {}

        scan += 1;
    }

    return false;
}

fn union_angle_returned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    var scan = open;

    for (0..union_list_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];
        const chained = token.kind == .identifier or emit.is_dot(emitter, held);

        if (chained) {
            scan = held;

            continue;
        }

        if (spelled(emitter, held, "=>")) return true;
        if (!token.is_punctuation(.colon)) return false;

        const before = emit.back_of(emitter, held) orelse return false;
        return emitter.tokens[before].is_punctuation(.paren_close);
    }

    return false;
}

pub fn union_arrow_head(emitter: *const Emitter, bounds: struct { head: u32, scan: u32 }) bool {
    assert(bounds.head < emitter.count);

    if (bounds.scan != bounds.head) return false;

    const held = emit.back_of(emitter, bounds.head) orelse return false;
    return union_arrow_type(emitter, held);
}

pub fn union_arrow_type(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!spelled(emitter, position, "=>")) return false;

    const after = emit.ahead_of(emitter, position) orelse return false;
    if (!emit.roled(emitter, after, brace.role_type)) return false;

    const close = emit.back_of(emitter, position) orelse return false;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    return emit.ahead_of(emitter, open) == close;
}

pub fn union_defaulted(emitter: *const Emitter, bounds: struct { equals: u32, open: u32 }) ?u32 {
    assert(bounds.open < emitter.count);
    assert(bounds.equals < emitter.count);

    if (emitter.depth == 0) return null;
    if (!span.union_frame(emitter, bounds.open).kind.eql(
        .{ .punctuation = .paren_open },
    )) return null;

    var last = bounds.equals;

    for (0..union_default_max) |_| {
        const next = emit.ahead_of(emitter, last) orelse return null;
        const kind = emitter.tokens[next].kind;
        const token = emitter.tokens[next];

        const ended = kind == .block_end or token.is_punctuation(.comma) or
            token.is_punctuation(.paren_close) or token.is_punctuation(.semicolon);

        if (ended) {
            const trailed = token.is_punctuation(.paren_close) and
                union_default_trailed(emitter, .{ .close = next, .open = bounds.open });
            const separated = token.is_punctuation(.comma) or token.is_punctuation(.semicolon) or
                trailed;
            const columns = span.printed_columns(emitter, .{ .from = bounds.equals, .to = last });
            const returned = 1 + columns + @intFromBool(separated);

            assert(returned < std.math.maxInt(u32));

            return returned;
        }

        if (emitter.policy.chain_simples) {
            if (union_default_parts(emitter, .{ .last = last, .next = next })) |reach| {
                const columns = span.printed_columns(
                    emitter,
                    .{ .from = bounds.equals, .to = reach },
                );

                assert(columns < std.math.maxInt(u32));

                return 1 + columns;
            }
        }

        const opened = walk.is_open(kind) or kind == .block_start;

        if (opened) {
            const close = join.closing_of(emitter, next);
            const empty = close != null and emit.ahead_of(emitter, next) == close.?;

            if (empty) {
                last = close.?;

                continue;
            }

            return union_defaulted_head(emitter, .{ .equals = bounds.equals, .next = next });
        }

        last = next;
    }

    return null;
}

fn union_default_parts(emitter: *const Emitter, bounds: struct { last: u32, next: u32 }) ?u32 {
    assert(bounds.last < bounds.next);
    assert(bounds.next < emitter.count);

    if (spelled(emitter, bounds.next, "?")) return bounds.last;
    if (span.wrapping_operator(emitter, bounds.next)) return bounds.next;

    if (spelled(emitter, bounds.next, "=>")) {
        const head = emit.ahead_of(emitter, bounds.next) orelse return null;
        return if (emitter.tokens[head].kind == .block_start) null else bounds.next;
    }

    if (!emit.is_dot(emitter, bounds.next)) return null;

    var links: u32 = 0;
    var scan = bounds.next;

    for (0..union_default_max) |_| {
        if (!emit.is_dot(emitter, scan)) break;

        links += 1;

        const name = emit.ahead_of(emitter, scan) orelse return null;

        scan = emit.ahead_of(emitter, name) orelse return null;
    }

    if (links < 2) {
        if (!spelled(emitter, bounds.last, "this")) return null;
    }

    if (emitter.tokens[scan].is_punctuation(.paren_open)) return null;
    return bounds.last;
}

fn union_default_trailed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    const frame = span.union_frame(emitter, pair.open);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (frame.spread == null) return false;
    return frame.close == pair.close;
}

fn union_defaulted_head(emitter: *const Emitter, bounds: struct { equals: u32, next: u32 }) ?u32 {
    assert(bounds.next < emitter.count);
    assert(bounds.equals < emitter.count);

    if (emitter.tokens[bounds.next].is_punctuation(.paren_open)) {
        if (!list.calling(emitter, bounds.next)) return null;
    }

    const returned =
        1 + span.printed_columns(emitter, .{ .from = bounds.equals, .to = bounds.next });

    assert(returned < std.math.maxInt(u32));

    return returned;
}

pub fn union_listed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (union_angled(emitter, open)) return true;
    return union_angle_item(emitter, open);
}

pub fn union_binder(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    const held = emit.back_of(emitter, open) orelse return null;
    const questioned = spelled(emitter, held, "?") and tern.optional(emitter, held);
    if (questioned) return emit.back_of(emitter, held);
    return held;
}

pub fn union_arrowed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (emitter.depth == 0) return false;
    if (core.memo_flag(emitter, .union_arrowed, open)) |answer| return answer;

    const frame = span.union_frame(emitter, open);

    const arrowed = !span.type_framed(emitter, frame.open) and frame.open < open and
        union_arrowed_scan(emitter, .{ .open = open, .start = frame.open });

    core.memo_store_flag(emitter, .union_arrowed, open, arrowed);

    return arrowed;
}

fn union_arrowed_scan(emitter: *const Emitter, bounds: struct { open: u32, start: u32 }) bool {
    assert(bounds.start < bounds.open);

    var depth: u32 = 0;
    var scan = union_member_start(emitter, .{ .open = bounds.start, .position = bounds.open });

    while (scan < bounds.open) {
        if (call.spanned_body(emitter, scan)) |end| {
            if (end < bounds.open) {
                scan = end + 1;

                continue;
            }
        }

        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (spelled(emitter, scan, "=>")) return true;
        } else {}

        scan += 1;
    }

    return false;
}

pub fn union_casted(emitter: *const Emitter, bounds: struct { bar: u32, head: u32 }) bool {
    assert(bounds.head <= bounds.bar);
    assert(bounds.bar <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.head;

    while (scan < bounds.bar) {
        if (emit.quiet_at(emitter, scan)) {
            const after = emitter.brackets.quiet_after(scan) orelse bounds.bar;

            assert(after > scan);

            scan = @min(after, bounds.bar);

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
            if (line.group_word(emitter, scan)) return true;
        } else {}

        scan += 1;
    }

    return false;
}

pub fn union_fits(emitter: *const Emitter, held: *const span.Union) bool {
    assert(held.head <= held.stop);
    assert(held.open < emitter.count);

    _, const seat = span.union_seat(emitter, held);
    const level = seat + 1;
    const used = level * emitter.options.indent_width + bar_columns;
    const room = emitter.options.line_width -| used;
    const widest = union_widest(emitter, .{ .head = held.head, .stop = held.stop }) orelse
        return false;

    return widest <= room;
}

fn union_widest(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (core.memo_extent(emitter, .union_widest, extent)) |hit| return hit.value;

    const widest = union_widest_scan(emitter, extent);

    core.memo_store_extent(emitter, .union_widest, extent, widest);

    return widest;
}

fn union_widest_scan(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var from = extent.head;
    var widest: u32 = 0;

    for (0..emitter.count) |_| {
        const bar = span.union_bar_after(emitter, .{ .head = from, .stop = extent.stop });

        const to = if (bar) |held|
            comment.back(emitter, held) orelse return null
        else
            extent.stop;

        if (from > to) return null;

        widest = @max(widest, union_member_columns(emitter, .{ .from = from, .to = to }));
        from = union_fits_step(emitter, to) orelse break;

        if (bar == null) break;
    }

    return widest;
}

fn union_member_columns(emitter: *const Emitter, bounds: core.Bounds) u32 {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    if (union_fits_braced(emitter, bounds)) return 0;
    if (union_fits_enclosed(emitter, bounds)) return 0;
    if (union_objected(emitter, bounds)) return 0;

    const printed = span.printed_columns(emitter, bounds);
    const columns = printed + 0;

    assert(columns >= printed);

    return columns;
}

fn union_fits_braced(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);

    if (emitter.tokens[bounds.from].kind != .block_start) return false;
    if (emitter.tokens[bounds.to].kind == .block_end) return true;
    return emitter.tokens[bounds.to].is_punctuation(.bracket_close);
}

fn union_fits_enclosed(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);

    var scan = bounds.from;

    while (scan <= bounds.to) {
        if (emitter.tokens[scan].kind == .block_start) return true;

        scan += 1;
    }

    return false;
}

fn union_fits_step(emitter: *const Emitter, to: u32) ?u32 {
    assert(to < emitter.count);

    const bar = line.coding(emitter, to) orelse return null;
    return line.coding(emitter, bar);
}

fn union_objected(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);

    if (!emitter.tokens[bounds.from].is_punctuation(.paren_open)) return false;
    if (join.closing_of(emitter, bounds.from) != bounds.to) return false;

    var scan = bounds.from;

    while (scan < bounds.to) {
        if (emitter.tokens[scan].kind == .block_start) return true;

        scan += 1;
    }

    return false;
}

fn union_barred(emitter: *const Emitter, bounds: struct { position: u32, stop: u32 }) bool {
    assert(bounds.position < emitter.count);

    if (!spelled(emitter, bounds.position, "|")) return false;

    const part = union_parted(emitter, bounds.position) orelse return false;
    if (part != .bar) return false;

    const held = span.union_of(emitter, bounds.position) orelse return false;
    return held.stop == bounds.stop;
}

pub fn union_broken(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const part = union_parted(emitter, position);

    if (part != null) assert(emitter.policy.union_parts);

    return part != null;
}

pub fn union_comment_broken(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.tokens[step.position].kind != .comment) return false;
    if (!body.parts_at(emitter, step)) return false;

    const bar = line.coding(emitter, step.position) orelse return false;

    assert(bar > step.position);

    if (!union_broken(emitter, bar)) return false;

    const held = span.union_of(emitter, bar) orelse return false;
    return bars_contain(emitter, &held, bar);
}

pub fn union_angle_comment_broken(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.tokens[step.position].kind != .comment) return false;

    const bar = line.coding(emitter, step.position) orelse return false;
    const held = span.union_of(emitter, bar) orelse return false;

    assert(bar > step.position);

    if (!union_listed(emitter, held.open)) return false;
    if (!union_comment_broken(emitter, step)) return false;
    return held.head < step.position;
}

pub fn union_cast_headed(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (union_checked(emitter, head) != null) return true;

    var open = emit.back_of(emitter, head) orelse return false;
    if (spelled(emitter, open, "|")) open = emit.back_of(emitter, open) orelse return false;

    const opening = emitter.tokens[open].text(emitter.source);
    const colon = walk.eql(opening, ":");
    const tested = walk.eql(opening, "extends") and extends_tests(emitter, open);

    const seated = tested or words_contain(cast_heads, opening) or
        (colon and setter_annotated(emitter, open)) or
        (colon and tern.return_colon(emitter, open));

    if (!seated) return false;

    const held = union_grouping(emitter, head) orelse return false;
    return held[1];
}

pub fn union_cast_joined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (union_cast_headed(emitter, position)) return true;
    if (!union_group_bar(emitter, position)) return false;

    assert(emitter.union_grouped > 0);

    return union_cast_headed(emitter, emitter.union_groups[emitter.union_grouped - 1].head);
}

pub fn union_dealigns(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position <= emitter.count);

    while (emitter.union_stopped > 0) {
        const stop = emitter.union_stops[emitter.union_stopped - 1];
        const barred = union_dealign_barred(emitter, .{ .position = position, .stop = stop });

        if (position <= stop) {
            if (!barred) break;
        }

        emitter.union_stopped -= 1;

        try emitter.document.push(.dealign);

        if (barred) break;
    }

    assert(emitter.union_stopped <= core.union_align_max);
}

fn union_dealign_barred(emitter: *const Emitter, bounds: struct { position: u32, stop: u32 }) bool {
    assert(bounds.position <= emitter.count);
    assert(bounds.stop < emitter.count);

    if (bounds.position > bounds.stop) return false;
    if (union_barred(emitter, .{ .position = bounds.position, .stop = bounds.stop })) return true;
    if (emitter.tokens[bounds.position].kind != .comment) return false;

    const held = line.coding(emitter, bounds.position) orelse return false;
    return union_barred(emitter, .{ .position = held, .stop = bounds.stop });
}

pub fn union_open_stop(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    for (union_open_stops) |word| {
        if (walk.eql(text, word)) return true;
    }

    return false;
}

pub fn union_bar_leads(emitter: *const Emitter, bar: u32) bool {
    assert(bar < emitter.count);
    assert(spelled(emitter, bar, "|"));

    const open = emitter.brackets.code_before(bar) orelse return false;

    assert(open < bar);

    const token = emitter.tokens[open];
    if (walk.is_open(token.kind)) return true;
    return words_contain(checked_heads, token.text(emitter.source));
}

pub fn union_dropped(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!spelled(emitter, position, "|")) return false;

    const held = span.union_of(emitter, position) orelse {
        if (union_leading(emitter, position)) return true;
        return union_group_lead(emitter, position);
    };

    if (held.lead != position) return false;
    return !span.union_wide(emitter, &held);
}

pub fn union_gap(emitter: *Emitter, position: u32) error{Overflow}!bool {
    assert(position < emitter.count);

    if (try decorators_part(emitter, position)) return true;
    if (emitter.line_start) return false;
    if (try intersect_gap(emitter, position)) return true;

    const grouped = union_group_bar(emitter, position) or union_group_comment(emitter, position);

    if (grouped) {
        try union_dealigned(emitter);
        try emitter.document.push(.line);

        return true;
    }

    if (declare_group_item(emitter, position)) {
        try emitter.document.push(.line);

        return true;
    }

    if (union_paren_grouping(emitter, position)) |stop| {
        try union_group_parenthesized(emitter, .{ .position = position, .stop = stop });

        return true;
    }

    if (constraint_grouping(emitter, position)) |stop| {
        emitter.constraint_owed = stop;

        try emitter.document.push(.group_open);
        try line.opens_broken(emitter);
        try emitter.document.push(.line);
        try emitter.document.push(.group_close);

        return true;
    }

    const stop, const indented = union_grouping(emitter, position) orelse return false;

    if (!indented) return false;

    try union_group_opened(emitter, .{ .position = position, .stop = stop }, true);

    return true;
}

fn union_aligned(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.union_grouped > 0);
    assert(emitter.union_grouped <= union_group_max);

    const group = &emitter.union_groups[emitter.union_grouped - 1];
    if (group.aligned) return;

    group.aligned = true;

    try emitter.document.push(.@"align");
}

fn union_dealigned(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.union_grouped > 0);
    assert(emitter.union_grouped <= union_group_max);

    const group = &emitter.union_groups[emitter.union_grouped - 1];
    if (!group.aligned) return;

    group.aligned = false;

    try emitter.document.push(.dealign);
}

pub fn union_group_bar(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (emitter.union_grouped == 0) return false;
    if (!spelled(emitter, position, "|")) return false;

    const group = emitter.union_groups[emitter.union_grouped - 1];
    if (group.declared) return false;
    if (position <= group.head) return false;
    if (position > group.stop) return false;
    if (emitter.depth != group.depth) return false;
    return emitter.brackets.angles_at(position) == group.angles;
}

pub fn union_group_holds(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (emitter.union_grouped == 0) return false;

    const group = emitter.union_groups[emitter.union_grouped - 1];
    if (group.declared) return false;
    if (position <= group.head) return false;
    if (position > group.stop) return false;
    if (emitter.depth != group.depth) return false;
    return emitter.brackets.angles_at(position) == group.angles;
}

fn union_group_comment(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (emitter.tokens[position].kind != .comment) return false;

    const previous = emit.back_of(emitter, position) orelse return false;
    const bar = line.coding(emitter, position) orelse return false;

    assert(previous < position);
    assert(bar > position);

    if (!body.parts_at(emitter, .{ .position = position, .previous = previous })) return false;
    return union_group_bar(emitter, bar);
}

fn union_group_commented_members(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const angles = emitter.brackets.angles_at(extent.head);
    var depth: u32 = 0;
    var scan = extent.head;

    while (scan < extent.stop) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind == .comment) {
                if (union_member_comment(
                    emitter,
                    .{ .angles = angles, .comment_at = scan, .stop = extent.stop },
                )) return true;
            }
        } else {}
    }

    return false;
}

fn union_member_comment(
    emitter: *const Emitter,
    bounds: struct { angles: u32, comment_at: u32, stop: u32 },
) bool {
    assert(bounds.comment_at < bounds.stop);
    assert(emitter.tokens[bounds.comment_at].kind == .comment);

    const previous = emit.back_of(emitter, bounds.comment_at) orelse return false;
    const bar = line.coding(emitter, bounds.comment_at) orelse return false;
    if (bar > bounds.stop) return false;
    if (!spelled(emitter, bar, "|")) return false;
    if (emitter.brackets.angles_at(bar) != bounds.angles) return false;
    return body.parts_at(emitter, .{ .position = bounds.comment_at, .previous = previous });
}

fn union_group_declared(
    emitter: *Emitter,
    bounds: struct { position: u32, stop: u32 },
) error{Overflow}!void {
    assert(bounds.position < bounds.stop);
    assert(emitter.union_grouped < union_group_max);

    emitter.union_groups[emitter.union_grouped] = .{
        .stop = bounds.stop,
        .depth = emitter.depth,
        .angles = emitter.brackets.angles_at(bounds.position),
        .indented = false,
        .head = bounds.position,
        .declared = true,
        .aligned = false,
    };

    emitter.union_grouped += 1;

    try emitter.document.push(.group_open);
}

fn union_group_lead(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!spelled(emitter, position, "|")) return false;

    const head = line.coding(emitter, position) orelse return false;

    assert(head > position);

    if (union_grouping(emitter, head) != null) return true;
    if (union_checked(emitter, head) != null) return true;
    if (union_paren_grouping(emitter, head) != null) return true;
    return union_tuple_grouping(emitter, head) != null;
}

pub fn union_group_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (emitter.union_grouped > 0) {
        if (emitter.union_groups[emitter.union_grouped - 1].head == position) return;
    }

    if (emit.back_of(emitter, position)) |held| {
        if (union_group_bar(emitter, held)) try union_aligned(emitter);
    }

    if (declare_grouping(emitter, position)) |stop| {
        return union_group_declared(emitter, .{ .position = position, .stop = stop });
    }

    if (union_tuple_grouping(emitter, position)) |stop| {
        return union_group_tupled(emitter, .{ .position = position, .stop = stop });
    }

    if (decorated_parameter(emitter, position)) |stop| {
        return union_group_declared(emitter, .{ .position = position, .stop = stop });
    }

    const head = union_group_commented(emitter, position) orelse position;

    if (head != position) {
        if (emitter.union_grouped > 0) {
            if (emitter.union_groups[emitter.union_grouped - 1].head == head) return;
        }
    }

    const stop, const indented = union_grouping(emitter, head) orelse return;

    if (indented) return;
    return union_group_opened(emitter, .{ .position = head, .stop = stop }, false);
}

fn union_group_checked(
    emitter: *Emitter,
    bounds: struct { position: u32, stop: u32 },
) error{Overflow}!void {
    assert(emitter.union_grouped < union_group_max);
    assert(bounds.position < bounds.stop);

    emitter.union_groups[emitter.union_grouped] = .{
        .stop = bounds.stop,
        .depth = emitter.depth,
        .angles = emitter.brackets.angles_at(bounds.position),
        .indented = true,
        .head = bounds.position,
        .declared = false,
        .aligned = false,
    };

    emitter.union_grouped += 1;

    try emitter.document.push(.group_open);

    if (union_group_commented_members(emitter, .{ .head = bounds.position, .stop = bounds.stop })) {
        try emitter.document.push(.broken);
    }

    try line.opens_broken(emitter);
    try emitter.document.push(.soft_line);
    try emitter.document.push(.{ .if_broken = emitter.bar });
    try union_aligned(emitter);
}

fn union_checked(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (!emitter.policy.union_parts) return null;
    if (emitter.union_grouped == union_group_max) return null;
    if (spelled(emitter, head, "|")) return null;
    if (emitter.tokens[head].kind == .comment) return null;
    if (!emit.roled(emitter, head, brace.role_type)) return null;

    var open = join.coded_before(emitter, head) orelse return null;
    if (spelled(emitter, open, "|")) open = join.coded_before(emitter, open) orelse return null;

    const token = emitter.tokens[open];

    const opens = walk.is_open(token.kind) or
        words_contain(checked_heads, token.text(emitter.source));

    if (!opens) return null;

    const found = span.union_bars_tested(emitter, head) orelse return null;
    const extent: core.Extent = .{ .head = head, .stop = found.stop };
    if (union_hugs(emitter, extent)) return null;
    if (union_group_conditional(emitter, extent)) return null;
    return found.stop;
}

pub fn union_suppressed(emitter: *Emitter, span_held: core.Cursor) error{Overflow}!void {
    assert(span_held.position <= span_held.close);
    assert(span_held.close < emitter.count);

    if (emit.back_of(emitter, span_held.position)) |held| {
        if (union_group_bar(emitter, held)) return union_aligned(emitter);
    }

    const stop, const indented = union_grouping(emitter, span_held.position) orelse return;

    if (indented) return;
    if (stop <= span_held.close) return;
    return union_group_opened(emitter, .{ .position = span_held.position, .stop = stop }, false);
}

fn union_group_commented(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[position].kind != .comment) return null;

    const before = emit.back_of(emitter, position) orelse return null;
    if (!spelled(emitter, before, "|")) return null;

    const head = line.coding(emitter, position) orelse return null;

    assert(head > position);

    return head;
}

pub fn union_grouping(emitter: *const Emitter, head: u32) ?struct { u32, bool } {
    assert(head < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (!emitter.policy.union_parts) return null;
    if (emitter.union_grouped == union_group_max) return null;
    if (spelled(emitter, head, "|")) return null;
    if (emitter.tokens[head].kind == .comment) return null;
    if (!emit.roled(emitter, head, brace.role_type)) return null;

    const before = join.coded_before(emitter, head) orelse return null;
    var open = before;
    if (spelled(emitter, before, "|")) open = join.coded_before(emitter, before) orelse return null;

    const opening = emitter.tokens[open].text(emitter.source);
    const cast_worded = words_contain(cast_words, opening) and !line.word_named(emitter, open);
    const casted = cast_worded or
        union_grouping_returns(emitter, .{ .head = head, .open = open }, opening);
    if (casted) return union_group_indented(emitter, head, true);

    if (walk.eql(opening, "extends")) {
        if (extends_tests(emitter, open)) return union_group_indented(emitter, head, false);
    }

    if (union_grouping_seated(emitter, .{ .head = head, .open = open }, opening)) {
        return union_group_indented(emitter, head, false);
    }

    if (mapped_in(emitter, open)) return union_group_indented(emitter, head, false);

    if (union_grouping_commented(emitter, .{ .head = head, .open = open })) |stop| {
        return .{ stop, false };
    }

    if (union_grouping_listed(emitter, .{ .head = head, .open = open }, opening)) |listed| {
        return listed;
    }

    return union_grouping_sole_tuple(emitter, .{ .head = head, .open = open });
}

fn mapped_in(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (!spelled(emitter, position, "in")) return false;

    const open = line.frame(emitter).open;
    if (!list.mapped_key(emitter, open)) return false;

    const name = join.coded_before(emitter, position) orelse return false;
    return join.coded_before(emitter, name) == open;
}

pub fn extends_tests(emitter: *const Emitter, extends: u32) bool {
    assert(extends < emitter.count);
    assert(spelled(emitter, extends, "extends"));

    if (core.memo_flag(emitter, .extends_tests, extends)) |answer| return answer;

    const answer = extends_tests_scanned(emitter, extends);

    core.memo_store_flag(emitter, .extends_tests, extends, answer);

    return answer;
}

fn extends_tests_scanned(emitter: *const Emitter, extends: u32) bool {
    assert(extends < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angles = emitter.brackets.angles_at(extends);
    var scan = extends;

    for (0..emitter.count) |_| {
        scan = emitter.brackets.code_after(scan) orelse return false;

        const token = emitter.tokens[scan];

        if (tmpl.template_body(emitter, scan)) |end| {
            scan = end;

            continue;
        }

        if (walk.is_open(token.kind)) {
            scan = emitter.brackets.close_of(scan) orelse return false;

            continue;
        }

        const depth = emitter.brackets.angles_at(scan);
        if (depth < angles) return false;
        if (walk.is_close(token.kind)) return false;
        if (depth > angles) continue;

        const text = token.text(emitter.source);
        if (walk.eql(text, "?")) return true;
        if (words_contain(test_stops, text)) return false;
    }

    return false;
}

fn union_grouping_returns(
    emitter: *const Emitter,
    bounds: struct { head: u32, open: u32 },
    opening: []const u8,
) bool {
    assert(bounds.open < bounds.head);

    if (!walk.eql(opening, "=>")) return false;
    if (!emit.roled(emitter, bounds.head, brace.role_type)) return false;
    return !returned_type(emitter, bounds.open);
}

fn union_grouping_commented(
    emitter: *const Emitter,
    bounds: struct { head: u32, open: u32 },
) ?u32 {
    assert(bounds.open < bounds.head);
    assert(bounds.head < emitter.count);

    const before = emit.back_of(emitter, bounds.head) orelse return null;
    const barred = spelled(emitter, before, "|");
    const last = if (barred) emit.back_of(emitter, before) orelse return null else before;
    if (!own.value_led(emitter, .{ .position = bounds.head, .previous = last })) return null;

    const stop, _ = union_group_indented(emitter, bounds.head, false) orelse return null;

    assert(stop >= bounds.head);

    return stop;
}

fn union_grouping_seated(
    emitter: *const Emitter,
    bounds: struct { head: u32, open: u32 },
    opening: []const u8,
) bool {
    assert(bounds.open < bounds.head);
    assert(opening.len <= std.math.maxInt(u32));

    const branched = emit.roled(emitter, bounds.head, brace.role_type) and
        union_grouping_branched(emitter, opening, bounds.open);

    if (branched) return true;
    if (union_grouping_returned(emitter, opening, bounds.open)) return true;
    if (!walk.eql(opening, ":")) return false;
    if (bar_behind(emitter, bounds.head) != null) return false;
    if (setter_annotated(emitter, bounds.open)) return true;
    if (!tern.ternary_wrapped(emitter)) return false;
    if (tern.ternary(emitter, bounds.open)) return false;
    return union_owed_parameter(emitter, bounds.open);
}

fn union_grouping_branched(emitter: *const Emitter, opening: []const u8, open: u32) bool {
    assert(open < emitter.count);
    assert(opening.len <= std.math.maxInt(u32));

    if (walk.eql(opening, "?")) return !tern.optional(emitter, open);
    if (walk.eql(opening, ":")) return tern.ternary(emitter, open);
    return false;
}

fn union_grouping_returned(emitter: *const Emitter, opening: []const u8, open: u32) bool {
    assert(open < emitter.count);

    if (span.predicate_colon_of(emitter, open)) |colon| return tern.return_colon(emitter, colon);
    if (!walk.eql(opening, ":")) return false;
    if (!tern.return_colon(emitter, open)) return false;
    return !span.predicate_colon(emitter, open);
}

fn union_grouping_listed(
    emitter: *const Emitter,
    bounds: struct { head: u32, open: u32 },
    opening: []const u8,
) ?struct { u32, bool } {
    assert(bounds.open < bounds.head);
    assert(opening.len <= std.math.maxInt(u32));

    const found: struct { u32, bool } = listed: {
        if (walk.eql(opening, "extends")) {
            break :listed union_grouping_extended(emitter, bounds.open) orelse return null;
        }

        if (walk.eql(opening, "=")) {
            break :listed union_grouping_defaulted(emitter, bounds.open) orelse return null;
        }

        break :listed .{ union_group_list(emitter, bounds.open) orelse return null, false };
    };

    const angled, const indented = found;
    const close = join.angle_close(emitter, angled) orelse return null;
    if (!angle_closes_at(emitter, close)) return null;
    if (span.union_of(emitter, bounds.head) != null) return null;

    const members = span.union_bars(emitter, bounds.head, false) orelse return null;
    const extent: core.Extent = .{ .head = bounds.head, .stop = members.stop };
    if (union_hugs(emitter, extent)) return null;

    const cast_angled = wrap.cast_grouped(emitter, angled);
    const braced = members.braced and !join.angle_generic(emitter, angled) and !cast_angled;
    if (braced) return null;
    if (union_group_conditional(emitter, extent)) return null;
    return .{ members.stop, indented };
}

fn union_grouping_defaulted(emitter: *const Emitter, open: u32) ?struct { u32, bool } {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angled = union_angle_parameter_list(emitter, open) orelse return null;

    return .{ angled, true };
}

fn union_angle_parameter_list(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const angles = emitter.brackets.angles_at(position);
    if (angles == 0) return null;

    const depth = angles - 1;
    var scan = position;

    for (0..union_list_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;
        const closes = walk.is_close(kind) or kind == .block_end;

        if (closes) {
            scan = emitter.brackets.open_of(held) orelse return null;

            continue;
        }

        const opened = walk.is_open(kind) or kind == .block_start;
        if (opened) return null;

        const angled = emitter.brackets.angles_at(held) == depth and spelled(emitter, held, "<");

        if (angled) {
            if (join.angle_generic(emitter, held)) return held;
            if (join.arrow_type_list(emitter, held)) return held;
            return null;
        }

        scan = held;
    }

    return null;
}

fn union_grouping_sole_tuple(
    emitter: *const Emitter,
    bounds: struct { head: u32, open: u32 },
) ?struct { u32, bool } {
    assert(bounds.open < bounds.head);
    assert(bounds.head < emitter.count);

    if (!emitter.tokens[bounds.open].is_punctuation(.bracket_open)) return null;
    if (!emit.roled(emitter, bounds.open, brace.role_type)) return null;
    if (!emit.roled(emitter, bounds.head, brace.role_type)) return null;
    if (spelled(emitter, bounds.head, "...")) return null;

    const end = join.closing_of(emitter, bounds.open) orelse return null;
    if (tuple_count(emitter, .{ .close = end, .open = bounds.open }) != 1) return null;
    if (span.union_of(emitter, bounds.head) != null) return null;

    const found = span.union_bars(emitter, bounds.head, false) orelse return null;
    const extent: core.Extent = .{ .head = bounds.head, .stop = found.stop };
    const after = emit.ahead_of(emitter, found.stop) orelse return null;

    const closed = after == end or
        (emitter.tokens[after].is_punctuation(.comma) and emit.ahead_of(emitter, after) == end);

    if (!closed) return null;
    if (union_hugs(emitter, extent)) return null;
    if (union_group_conditional(emitter, extent)) return null;
    return .{ found.stop, false };
}

fn union_grouping_extended(emitter: *const Emitter, open: u32) ?struct { u32, bool } {
    assert(open < emitter.count);

    const name = emit.back_of(emitter, open) orelse return null;
    if (emitter.tokens[name].kind != .identifier) return null;

    const before = emit.back_of(emitter, name) orelse return null;
    const angled = union_group_list(emitter, before) orelse return null;

    return .{ angled, true };
}

pub fn union_groups_close(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position <= emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    while (emitter.union_grouped > 0) {
        const group = emitter.union_groups[emitter.union_grouped - 1];
        if (group.stop >= position) break;

        try union_dealigned(emitter);

        emitter.union_grouped -= 1;

        const parenthesized = group.indented and
            union_paren_grouping(emitter, group.head) == group.stop;

        const tupled = group.indented and !parenthesized and
            union_tuple_grouping(emitter, group.head) == group.stop;

        const softened = parenthesized or tupled;

        if (group.indented) try line.closes_broken(emitter);
        if (softened) try emitter.document.push(.soft_line);
        if (tupled) try emitter.document.push(.{ .if_broken = emitter.closing });

        try emitter.document.push(.group_close);
    }
}

pub fn union_joined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = span.union_of(emitter, position) orelse
        return union_joined_hugged(emitter, position);

    const leads = position == held.head or held.lead == position;

    if (leads) {
        if (union_joined_commented(emitter, position)) return false;
    } else {
        if (!union_joined_barred(emitter, &held, position)) return false;
    }

    return !span.union_wide(emitter, &held);
}

fn union_joined_barred(emitter: *const Emitter, held: *const span.Union, position: u32) bool {
    assert(position < emitter.count);
    assert(held.open < position);

    if (bars_contain(emitter, held, position)) return true;

    const previous = emit.back_of(emitter, position) orelse return false;
    return bars_contain(emitter, held, previous);
}

pub fn union_joined_hugged(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const previous = emit.back_of(emitter, position) orelse return false;
    const open = span.union_open(emitter, position) orelse return false;
    const barred = spelled(emitter, position, "|") or spelled(emitter, previous, "|");
    const reached = barred or previous == open;
    if (!reached) return false;

    const held = span.union_hugged(emitter, open) orelse return false;
    const leads = position == held.head or held.lead == position;
    if (leads) return !union_joined_commented(emitter, position);
    return union_joined_barred(emitter, &held, position);
}

fn union_joined_commented(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const previous = emit.back_of(emitter, position) orelse return false;
    const barred = spelled(emitter, previous, "|");
    const commented = if (barred) emit.back_of(emitter, previous) orelse return false else previous;
    const token = emitter.tokens[commented];
    if (token.kind != .comment) return false;
    if (!std.mem.startsWith(u8, token.text(emitter.source), "/*")) return false;
    if (!body.parts_at(emitter, .{ .position = position, .previous = commented })) return false;

    const before = emit.back_of(emitter, commented) orelse return false;
    return body.parts_at(emitter, .{ .position = commented, .previous = before });
}

pub fn union_leads(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.union_stopped <= core.union_align_max);

    const led = emitter.starting or union_angle_led(emitter, position);
    if (!led) return;

    const part = union_parted(emitter, position) orelse return;
    if (part != .lead) return;

    const offset = emitter.arena.count();

    try emitter.arena.push(core.bar_lead);

    const pushed: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };

    assert(pushed.length == core.bar_lead.len);

    try emitter.document.push(.{ .text = .{ .source = .arena, .span = pushed } });
    try union_opens(emitter, position);
}

fn union_leading(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.union_parts) return false;
    if (!spelled(emitter, position, "|")) return false;

    const open = span.union_open(emitter, position) orelse return false;
    if (line.coding(emitter, open) != position) return false;
    if (!span.union_typed(emitter, open)) return false;

    const head = line.coding(emitter, position) orelse return false;

    assert(head > position);

    const annotated = span.union_of_annotated(emitter, open);
    const found = span.union_bars(emitter, head, annotated) orelse return true;
    if (union_hugs(emitter, .{ .head = head, .stop = found.stop })) return true;
    return emitter.tokens[open].is_punctuation(.assign) and list.assign_owed(emitter);
}

fn union_level_opens(emitter: *const Emitter, held: *const span.Union) u32 {
    assert(held.open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const listed = union_level_listed(emitter, held);
    const open = if (listed) span.union_frame(emitter, held.open).open else held.open;
    var cast = held.open;

    if (emitter.tokens[held.open].is_punctuation(.paren_open)) {
        cast = emit.back_of(emitter, held.open) orelse held.open;
    }

    if (link.chain_cast_head(emitter, cast)) |head| {
        return span.line_opened(emitter, head) orelse head;
    }

    if (union_return_paren(emitter, held.open)) |paren| {
        return span.line_opened(emitter, paren) orelse paren;
    }

    return span.line_opened(emitter, open) orelse open;
}

fn union_level_listed(emitter: *const Emitter, held: *const span.Union) bool {
    assert(held.open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = span.union_frame(emitter, held.open);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (frame.spread == null) return false;
    if (frame.open >= held.open) return false;
    return !union_listed(emitter, held.open);
}

pub fn union_return_paren(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const anchor = span.union_anchor(emitter, open);

    assert(anchor < emitter.count);

    if (!emitter.tokens[anchor].is_punctuation(.colon)) return null;

    const close = emit.back_of(emitter, anchor) orelse return null;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return null;

    const paren = emitter.brackets.open_of(close) orelse return null;
    const opens = span.line_opened(emitter, open) orelse return null;
    if (opens <= paren) return null;
    return paren;
}

pub fn union_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.union_parts) return null;

    _ = union_parted(emitter, position) orelse return null;

    const held = span.union_of(emitter, position) orelse return null;
    const opens = union_level_opens(emitter, &held);
    const level = union_member_level(emitter, &held, opens);
    if (union_listed(emitter, held.open)) return level;

    if (intersect_chained(emitter, held.open)) |chained| {
        assert(chained + 2 < std.math.maxInt(u32));

        return chained + 2;
    }

    assert(level + 1 < std.math.maxInt(u32));

    return level + 1;
}

pub fn union_item_level(emitter: *const Emitter, frame: core.Frame, opens: u32) ?u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(frame.open < emitter.count);

    var index: ?u32 = null;

    for (0..emitter.depth) |at| {
        if (emitter.nest[at].open == frame.open) {
            index = @intCast(at);

            break;
        }
    }

    const found = index orelse return null;
    if (found == 0) return null;

    const outer = emitter.nest[found - 1];

    const itemed = outer.kind.eql(.{ .punctuation = .paren_open }) and
        outer.spread != null and
        outer.hugged == 0;

    if (!itemed) return null;
    if (list.parameter_hugs(emitter, .{ .close = outer.close, .open = outer.open })) return null;
    if (opens >= call.argument_start(
        emitter,
        .{ .open = outer.open, .position = frame.open },
    )) return null;
    assert(frame.held + 1 < std.math.maxInt(u32));

    return frame.held + 1;
}

fn union_member_level(emitter: *const Emitter, held: *const span.Union, opens: u32) u32 {
    assert(held.open < emitter.count);
    assert(opens < emitter.count);

    const ringed = line.level_at(emitter, opens) orelse emitter.levels;
    if (emitter.depth == 0) return ringed;

    const frame = span.union_frame(emitter, held.open);

    if (!union_member_listed(&frame)) {
        if (frame.kind != .block_start) return ringed;
        if (frame.spread == null) return ringed;
        if (!span.union_membered(emitter, &frame)) return ringed;
    }

    if (frame.open >= held.open) return ringed;
    if (opens >= union_member_start(
        emitter,
        .{ .open = frame.open, .position = held.open },
    )) return ringed;
    return frame.inset;
}

fn union_member_listed(frame: *const core.Frame) bool {
    assert(frame.kind != .block_end);
    assert(frame.kind != .newline);

    const opened = frame.kind.eql(.{ .punctuation = .paren_open }) or
        frame.kind.eql(.{ .punctuation = .bracket_open });

    if (!opened) return false;
    if (frame.spread == null) return false;
    return frame.hugged == 0;
}

pub fn union_return_breaks(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(spelled(emitter, open, "<"));

    if (join.angle_return_wide(emitter, open)) return true;
    return union_return_expanded(emitter, open);
}

fn union_return_expanded(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = join.angle_close(emitter, open) orelse return false;
    const coded = emit.ahead_of(emitter, open) orelse return false;
    const barred = spelled(emitter, coded, "|");
    const led = if (barred) emit.ahead_of(emitter, coded) else coded;
    const head = led orelse return false;
    if (head >= close) return false;

    const found = span.union_bars(emitter, head, false) orelse return false;
    const extent: core.Extent = .{ .head = head, .stop = found.stop };

    assert(found.first >= head);

    if (found.stop >= close) return false;
    if (union_hugs(emitter, extent)) return false;
    return union_brace_expanded(emitter, extent);
}

pub fn angle_return_expanded(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(spelled(emitter, open, "<"));

    const close = join.angle_close(emitter, open) orelse return false;
    const head = emit.ahead_of(emitter, open) orelse return false;
    if (head >= close) return false;
    if (join.angle_hugged(emitter, .{ .close = close, .head = head })) return false;
    return union_expanded(emitter, .{ .head = head, .stop = close });
}

pub fn union_brace_expanded(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    return union_expanded_scan(emitter, extent, false);
}

pub fn union_expanded(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (core.memo_found(
        emitter,
        .union_expanded,
        .{ .argument = extent.stop, .position = extent.head },
    )) |answer| return answer == 1;

    const found = union_expanded_scan(emitter, extent, true);

    core.memo_store(emitter, .union_expanded, .{
        .answer = @intFromBool(found),
        .argument = extent.stop,
        .position = extent.head,
    });

    return found;
}

fn paren_transparent(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const token = emitter.tokens[position];
    const closes = token.is_punctuation(.paren_close);
    const open = if (closes) emitter.brackets.open_of(position) orelse return false else position;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (!emit.roled(emitter, open, brace.role_type)) return false;

    const close = emitter.brackets.close_of(open) orelse return false;
    const held = emit.back_of(emitter, open) orelse return false;
    if (!line.word_is(emitter, held, &.{ "&", "(", ":", "=", "keyof", "|" })) return false;

    const after = emit.ahead_of(emitter, close) orelse return true;
    return !line.word_is(emitter, after, &.{ "=>", ":" });
}

fn union_expanded_scan(emitter: *const Emitter, extent: core.Extent, comments: bool) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) {
        const kind = emitter.tokens[scan].kind;

        if (kind != .block_start) {
            if (comments) {
                if (union_expanded_commented(
                    emitter,
                    .{ .depth = depth, .scan = scan },
                )) return true;
            }

            const grouped = paren_transparent(emitter, scan);

            if (!grouped) {
                if (bind.bracket_opens(emitter, scan)) {
                    depth += 1;
                } else if (walk.is_close(kind)) {
                    depth -|= 1;
                } else {}
            }

            scan += 1;

            continue;
        }

        if (depth > 0) {
            scan += 1;

            continue;
        }

        const close = join.closing_of(emitter, scan) orelse return false;

        assert(close > scan);

        if (union_expanded_parted(emitter, .{ .close = close, .open = scan })) return true;

        scan = close + 1;
    }

    return false;
}

pub fn union_commented(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (union_expanded_commented(emitter, .{ .depth = depth, .scan = scan })) {
            const held = emit.ahead_of(emitter, scan) orelse return false;
            if (held <= extent.stop) return true;
        }

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else {}
    }

    return false;
}

fn union_expanded_commented(
    emitter: *const Emitter,
    bounds: struct { depth: u32, scan: u32 },
) bool {
    assert(bounds.scan < emitter.count);
    assert(bounds.depth <= emitter.count);

    if (bounds.depth > 0) return false;
    if (emitter.tokens[bounds.scan].kind != .comment) return false;

    const held = emit.ahead_of(emitter, bounds.scan) orelse return false;
    if (member_trailed(emitter, .{ .position = held, .previous = bounds.scan })) return false;
    return body.parts_at(emitter, .{ .position = held, .previous = bounds.scan });
}

fn member_trailed(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(emitter.tokens[step.previous].kind == .comment);

    if (!emitter.policy.comment_suffix) return false;
    if (!spelled(emitter, step.position, "|")) return false;

    const text = emitter.tokens[step.previous].text(emitter.source);
    if (std.mem.startsWith(u8, text, "//")) return false;
    if (std.mem.findScalar(u8, text, '\n') != null) return false;

    const member = emit.back_of(emitter, step.previous) orelse return false;
    return !body.parts_at(emitter, .{ .position = step.previous, .previous = member });
}

pub fn bar_comment_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.comment_suffix) return false;
    if (emitter.tokens[step.position].kind != .comment) return false;

    const bar = emit.back_of(emitter, step.position) orelse return false;
    if (bar <= step.previous) return false;
    if (!spelled(emitter, bar, "|")) return false;
    return !body.parts_at(emitter, .{ .position = step.position, .previous = bar });
}

fn union_expanded_parted(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const held = emit.ahead_of(emitter, pair.open) orelse return false;
    if (held >= pair.close) return false;
    if (body.parts_at(emitter, .{ .position = held, .previous = pair.open })) return true;
    if (list.type_forced(emitter, pair)) return true;
    if (emitter.tokens[held].kind != .comment) return false;
    return body.parts_at(emitter, .{ .position = pair.close, .previous = pair.open });
}

pub fn union_member_joined(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (!spelled(emitter, previous, "|")) return false;

    if (union_parted(emitter, previous)) |part| {
        if (part == .bar) return true;
    }

    return union_group_bar(emitter, previous);
}

pub fn union_paren_grouping(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (!emitter.policy.union_parts) return null;
    if (emitter.union_grouped == union_group_max) return null;
    if (spelled(emitter, head, "|")) return null;
    if (emitter.tokens[head].kind == .comment) return null;

    const before = emit.back_of(emitter, head) orelse return null;
    var open = before;
    if (spelled(emitter, before, "|")) open = emit.back_of(emitter, before) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;
    if (!emit.roled(emitter, open, brace.role_type)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    if (return_paren_whole(emitter, .{ .close = close, .open = open })) return null;

    const found = span.union_bars(emitter, head, false) orelse return null;
    const intersected = union_paren_intersected(emitter, .{ .close = close, .open = open });
    const indexed = split.unsourced(emitter) and indexes_after(emitter, close);
    const weak = found.braced and !intersected and !indexed;
    if (weak) return null;
    return union_paren_grouping_tail(
        emitter,
        .{ .head = head, .stop = found.stop },
        .{ .close = close, .open = open },
    );
}

fn indexes_after(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.tokens[close].is_punctuation(.paren_close));

    const after = emit.ahead_of(emitter, close) orelse return false;
    return emitter.tokens[after].is_punctuation(.bracket_open);
}

fn union_paren_grouping_tail(
    emitter: *const Emitter,
    extent: core.Extent,
    pair: core.Pair,
) ?u32 {
    assert(pair.open < extent.head);
    assert(pair.open < pair.close);

    if (emit.ahead_of(emitter, extent.stop) != pair.close) return null;
    if (union_group_conditional(emitter, extent)) return null;
    if (union_hugs(emitter, extent)) return null;
    if (!union_paren_needed(emitter, pair)) return null;
    return extent.stop;
}

fn union_paren_intersected(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var anded: ?u32 = null;

    if (emit.back_of(emitter, pair.open)) |held| {
        if (spelled(emitter, held, "&")) anded = held;
    }

    var chained = false;

    if (anded) |ampersand| {
        if (emit.back_of(emitter, ampersand)) |held| {
            chained = emitter.tokens[held].kind == .block_end;
        }
    }

    if (chained) return false;
    if (anded != null) return true;

    const after = emit.ahead_of(emitter, pair.close) orelse return false;
    return spelled(emitter, after, "&");
}

fn union_paren_needed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);

    if (emit.ahead_of(emitter, pair.close)) |held| {
        const text = emitter.tokens[held].text(emitter.source);
        const reached = walk.eql(text, "[") or walk.eql(text, "&");
        if (reached) return true;
    }

    if (emit.back_of(emitter, pair.open)) |held| {
        if (spelled(emitter, held, "&")) return true;
    }

    return tuple_element(emitter, pair);
}

fn return_paren_whole(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const colon = emit.back_of(emitter, pair.open) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const end = emit.back_of(emitter, colon) orelse return false;
    if (!emitter.tokens[end].is_punctuation(.paren_close)) return false;

    const start = emitter.brackets.open_of(end) orelse return false;
    if (emit.ahead_of(emitter, start) == end) return false;

    var after = emit.ahead_of(emitter, pair.close);

    for (0..array_suffix_max) |_| {
        const held = after orelse break;
        if (!emitter.tokens[held].is_punctuation(.bracket_open)) break;

        const shut = join.closing_of(emitter, held) orelse break;

        after = emit.ahead_of(emitter, shut);
    }

    const held = after orelse return false;
    const kind = emitter.tokens[held].kind;
    const ended = kind == .block_start or kind.eql(.{ .punctuation = .semicolon });
    if (ended) return true;
    return spelled(emitter, held, "=>");
}

fn tuple_element(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const before = emit.back_of(emitter, pair.open) orelse return false;
    var enclosing: ?u32 = null;

    if (emitter.tokens[before].is_punctuation(.bracket_open)) enclosing = before;

    if (emitter.tokens[before].is_punctuation(.comma)) {
        enclosing = bind.enclosing_open(emitter, before);
    }

    const tuple = enclosing orelse return false;
    if (!emitter.tokens[tuple].is_punctuation(.bracket_open)) return false;
    if (!emit.roled(emitter, tuple, brace.role_type)) return false;

    const end = join.closing_of(emitter, tuple) orelse return false;
    if (tuple_count(emitter, .{ .close = end, .open = tuple }) <= 1) return false;

    const after = emit.ahead_of(emitter, pair.close) orelse return false;
    return after == end or emitter.tokens[after].is_punctuation(.comma);
}

fn tuple_count(emitter: *const Emitter, pair: core.Pair) u32 {
    var elements: u32 = 1;
    var depth: u32 = 0;
    var angles: u32 = 0;

    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    for (pair.open + 1..pair.close) |scan| {
        const token = emitter.tokens[scan];
        const opens = bind.bracket_opens(emitter, @intCast(scan));
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else {
            const text = token.text(emitter.source);

            if (walk.eql(text, "<")) {
                angles += 1;
            } else if (angle_run(text)) {
                angles -|= @intCast(text.len);
            } else {}

            const separates = depth == 0 and angles == 0 and token.is_punctuation(.comma);

            if (separates) {
                if (emit.ahead_of(emitter, @intCast(scan)) != pair.close) elements += 1;
            }
        }
    }

    assert(elements >= 1);

    return elements;
}

fn angle_run(text: []const u8) bool {
    if (text.len == 0) return false;

    for (text) |byte| {
        if (byte != '>') return false;
    }

    return true;
}

pub fn union_paren_joined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (spelled(emitter, position, ")")) {
        const open = emitter.brackets.open_of(position) orelse return false;
        return union_parenthesized(emitter, open);
    }

    if (spelled(emitter, position, "|")) {
        if (union_group_lead(emitter, position)) return true;
        if (!union_group_bar(emitter, position)) return false;

        const group = emitter.union_groups[emitter.union_grouped - 1];
        if (!group.indented) return false;
        if (union_paren_grouping(emitter, group.head) == group.stop) return true;
        return union_tuple_grouping(emitter, group.head) == group.stop;
    }

    if (union_paren_grouping(emitter, position) != null) return true;
    return union_tuple_grouping(emitter, position) != null;
}

pub fn union_parenthesized(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    var head = line.coding(emitter, open) orelse return false;
    if (spelled(emitter, head, "|")) head = line.coding(emitter, head) orelse return false;

    assert(head > open);

    return union_paren_grouping(emitter, head) != null;
}

pub fn union_parted(emitter: *const Emitter, position: u32) ?Part {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const seat = bar_behind(emitter, position) orelse position;
    const held = span.union_of(emitter, seat) orelse return null;
    const leads = seat == (held.lead orelse held.head);

    if (!leads) {
        if (!bars_contain(emitter, &held, seat)) return null;
    }

    if (!span.union_wide(emitter, &held)) return null;
    if (seat != position) return .head;

    if (leads) {
        if (held.lead == null) return .lead;
    }

    return .bar;
}

fn union_tuple_grouping(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.union_grouped <= union_group_max);

    if (!emitter.policy.union_parts) return null;
    if (emitter.union_grouped == union_group_max) return null;
    if (tuple_flat(emitter, head)) return null;

    if (core.memo_found(
        emitter,
        .union_tuple_grouping,
        .{ .argument = 0, .position = head },
    )) |answer| {
        return if (answer == core.memo_none) null else answer;
    }

    const stop = union_tuple_stop(emitter, head);

    core.memo_store(
        emitter,
        .union_tuple_grouping,
        .{ .answer = stop orelse core.memo_none, .argument = 0, .position = head },
    );

    return stop;
}

fn tuple_flat(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .bracket_open })) return false;
    if (frame.open >= head) return false;
    if (frame.parted) return false;
    return frame.spread == null;
}

fn union_tuple_stop(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.policy.union_parts);

    if (spelled(emitter, head, "|")) return null;
    if (spelled(emitter, head, "...")) return null;
    if (emitter.tokens[head].kind == .comment) return null;
    if (!emit.roled(emitter, head, brace.role_type)) return null;

    var first = head;

    if (emit.back_of(emitter, head)) |held| {
        if (spelled(emitter, held, "|")) first = held;
    }

    const found = span.union_bars(emitter, head, false) orelse return null;
    const extent: core.Extent = .{ .head = head, .stop = found.stop };
    if (!tuple_element(emitter, .{ .close = found.stop, .open = first })) return null;
    if (union_group_conditional(emitter, extent)) return null;
    if (union_hugs(emitter, extent)) return null;
    return found.stop;
}

pub fn annotation_level(emitter: *const Emitter, assign: u32) ?u32 {
    assert(assign < emitter.count);
    assert(emitter.line_first < emitter.count);

    const head = emitter.line_first;
    const led = spelled(emitter, head, "|") or ampersand_before(emitter, head);
    if (!led) return null;

    const open = span.union_open(emitter, head) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.colon)) return null;
    if (span.union_open(emitter, assign) != open) return null;
    if (!span.union_typed(emitter, open)) return null;

    const opens = span.line_opened(emitter, open) orelse return null;

    assert(opens < emitter.count);

    return line.level_at(emitter, opens);
}

fn ampersand_before(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, position) orelse return false;
    return spelled(emitter, held, "&");
}

fn union_group_tupled(
    emitter: *Emitter,
    bounds: struct { position: u32, stop: u32 },
) error{Overflow}!void {
    assert(emitter.union_grouped < union_group_max);
    assert(bounds.position <= bounds.stop);

    emitter.union_groups[emitter.union_grouped] = .{
        .stop = bounds.stop,
        .depth = emitter.depth,
        .angles = emitter.brackets.angles_at(bounds.position),
        .indented = true,
        .head = bounds.position,
        .declared = false,
        .aligned = false,
    };

    emitter.union_grouped += 1;

    try emitter.document.push(.group_open);
    try emitter.document.push(.{ .if_broken = emitter.opening });
    try line.opens_broken(emitter);
    try emitter.document.push(.soft_line);
    try emitter.document.push(.{ .if_broken = emitter.bar });
    try union_aligned(emitter);
}

fn union_group_parenthesized(
    emitter: *Emitter,
    bounds: struct { position: u32, stop: u32 },
) error{Overflow}!void {
    assert(emitter.union_grouped < union_group_max);
    assert(bounds.position <= bounds.stop);

    emitter.union_groups[emitter.union_grouped] = .{
        .stop = bounds.stop,
        .depth = emitter.depth,
        .angles = emitter.brackets.angles_at(bounds.position),
        .indented = true,
        .head = bounds.position,
        .declared = false,
        .aligned = false,
    };

    emitter.union_grouped += 1;

    try emitter.document.push(.group_open);
    try line.opens_broken(emitter);
    try emitter.document.push(.soft_line);
    try emitter.document.push(.{ .if_broken = emitter.bar });
    try union_aligned(emitter);
}

fn union_group_opened(
    emitter: *Emitter,
    bounds: struct { position: u32, stop: u32 },
    indented: bool,
) error{Overflow}!void {
    assert(emitter.union_grouped < union_group_max);
    assert(bounds.position <= bounds.stop);

    emitter.union_groups[emitter.union_grouped] = .{
        .stop = bounds.stop,
        .depth = emitter.depth,
        .angles = emitter.brackets.angles_at(bounds.position),
        .indented = indented,
        .head = bounds.position,
        .declared = false,
        .aligned = false,
    };

    emitter.union_grouped += 1;

    try emitter.document.push(.group_open);

    if (union_group_commented_members(emitter, .{ .head = bounds.position, .stop = bounds.stop })) {
        try emitter.document.push(.broken);
    }

    if (emitter.previous) |previous| {
        const step: core.Step = .{ .position = bounds.position, .previous = previous };
        const spaced = own.value_led(emitter, step) and !body.parts_at(emitter, step);

        if (spaced) try emitter.document.push(.soft_line);
    }

    if (indented) {
        try line.opens_broken(emitter);
        try emitter.document.push(.line);
    }

    try emitter.document.push(.{ .if_broken = emitter.bar });
    try union_aligned(emitter);
}

pub fn union_tupled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const tupled = union_tuple_typed(emitter, open) or union_rested(emitter, open);
    if (!tupled) return false;

    const frame = span.union_frame(emitter, open);
    return frame.spread != null;
}

pub fn union_rested(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (!emit.roled(emitter, open, brace.role_type)) return false;

    const rest = emitter.brackets.code_before(open) orelse return false;
    return spelled(emitter, rest, "...");
}

pub fn union_tuple_typed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (emitter.depth == 0) return false;
    if (!emitter.tokens[open].is_punctuation(.colon)) return false;

    const frame = span.union_frame(emitter, open);
    if (!frame.kind.eql(.{ .punctuation = .bracket_open })) return false;
    return emit.roled(emitter, frame.open, brace.role_type);
}

fn angle_ends(emitter: *const Emitter, bounds: struct { angles: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(bounds.angles < std.math.maxInt(u32));

    const text = emitter.tokens[bounds.position].text(emitter.source);
    if (!closes_angles(text)) return false;

    const closes: u32 = @intCast(text.len);
    return emitter.brackets.angles_at(bounds.position) < bounds.angles + closes;
}

fn intersect_stop(emitter: *const Emitter, open: u32) ?struct { u32, bool } {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angles = emitter.brackets.angles_at(open);
    var depth: u32 = 0;
    var forced = false;
    var found = false;
    var noted = false;
    var ending = open;
    var scan = line.coding(emitter, open) orelse return null;

    for (0..union_scan_max) |_| {
        const kind = emitter.tokens[scan].kind;

        if (kind == .comment) noted = noted or intersect_commented(emitter, scan);

        if (bind.bracket_opens(emitter, scan)) {
            if (kind == .block_start) forced = forced or call.object_parted(emitter, scan);

            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) break;

            depth -= 1;
        } else if (depth == 0) {
            if (emitter.brackets.angles_at(scan) == angles) {
                if (intersect_stop_at(emitter, scan)) break;

                found = found or spelled(emitter, scan, "&");
            }
        } else {}

        if (kind != .comment) forced = forced or noted;

        ending = scan;
        scan = emit.ahead_of(emitter, scan) orelse break;
    }

    if (emitter.tokens[ending].kind == .comment) {
        const text = emitter.tokens[ending].text(emitter.source);

        if (std.mem.startsWith(u8, text, "//")) {
            ending = join.coded_before(emitter, ending) orelse ending;
        }
    }

    if (!found) return null;
    if (ending <= open) return null;
    return .{ ending, forced };
}

fn intersect_commented(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    const text = emitter.tokens[position].text(emitter.source);
    if (std.mem.startsWith(u8, text, "//")) return true;
    if (position == 0) return false;
    if (position + 1 == emitter.count) return false;
    if (!body.parts_at(emitter, .{ .position = position, .previous = position - 1 })) return false;
    return body.parts_at(emitter, .{ .position = position + 1, .previous = position });
}

fn intersect_stop_at(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    if (token.is_punctuation(.comma)) return true;
    if (token.is_punctuation(.semicolon)) return true;
    if (token.is_punctuation(.assign)) return true;
    if (spelled(emitter, scan, "=>")) return true;
    if (spelled(emitter, scan, "|")) return true;
    return intersect_conditioned(emitter, scan);
}

fn intersect_conditioned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (spelled(emitter, position, "?")) return !tern.optional(emitter, position);
    if (spelled(emitter, position, ":")) return tern.ternary(emitter, position);
    return false;
}

fn intersect_seat(
    emitter: *const Emitter,
    bounds: struct { open: u32, position: u32 },
) struct { u32, u32 } {
    assert(bounds.open < emitter.count);
    assert(bounds.position < emitter.count);

    var seat = bounds.open;

    if (emit.ahead_of(emitter, bounds.open)) |held| {
        if (emitter.tokens[held].kind == .comment) seat = line.coding(emitter, bounds.open) orelse
            bounds.open;
    }

    if (intersect_seat_assigned(emitter, bounds.open)) |held| return held;

    if (emitter.depth == 0) {
        const from, const level = intersect_seat_lined(emitter, seat);
        const close = intersect_seat_angled(
            emitter,
            .{ .from = from, .level = level, .open = bounds.open },
        ) orelse from;

        return .{ close, level };
    }

    const frame = line.frame(emitter);

    if (intersect_seat_member(emitter, &frame, bounds.position)) |head| {
        return .{ head, intersect_seat_level(emitter, frame.open) };
    }

    const parenthesized = frame.kind.eql(.{ .punctuation = .paren_open });
    if (!parenthesized) return intersect_seat_lined(emitter, seat);
    if (frame.spread == null) return intersect_seat_lined(emitter, seat);

    const level = intersect_seat_level(emitter, frame.open);
    const start =
        call.argument_start(emitter, .{ .open = frame.open, .position = bounds.position });
    return .{ start, level };
}

fn intersect_seat_assigned(emitter: *const Emitter, open: u32) ?struct { u32, u32 } {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = line.coding(emitter, open) orelse return null;
    const found = line.at(emitter, open) orelse return null;
    if (found.start == 0) return null;

    const broken = intersect_assigned_wide(emitter, .{
        .ampersand = intersect_first(emitter, open) orelse return null,
        .equals = open,
        .level = found.level,
        .start = found.start - 1,
    });

    if (!broken) return null;
    assert(found.level < std.math.maxInt(u32));

    return .{ head, found.level + 1 };
}

fn intersect_seat_lined(emitter: *const Emitter, seat: u32) struct { u32, u32 } {
    assert(seat < emitter.count);
    assert(emitter.line_first < emitter.count);

    const found = line.at(emitter, seat) orelse {
        return .{ emitter.line_first, emitter.printed };
    };

    assert(found.start > 0);

    return .{ found.start - 1, found.level };
}

fn intersect_seat_angled(
    emitter: *const Emitter,
    bounds: struct { from: u32, level: u32, open: u32 },
) ?u32 {
    assert(bounds.open < emitter.count);
    assert(bounds.level <= ir.indent_depth_max);

    if (bounds.from > bounds.open) return null;
    if (!emitter.tokens[bounds.open].is_punctuation(.assign)) return null;

    const close = emit.back_of(emitter, bounds.open) orelse return null;
    if (!spelled(emitter, close, ">")) return null;

    const angle = tern.angle_opening(emitter, close) orelse return null;
    if (angle < bounds.from) return null;

    const ampersand = intersect_first(emitter, bounds.open) orelse return null;
    const width = span.printed_columns(emitter, .{ .from = bounds.from, .to = ampersand });

    assert(close < ampersand);

    if (bounds.level * emitter.options.indent_width +
        width <= emitter.options.line_width) return null;
    return close;
}

fn intersect_first(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angles = emitter.brackets.angles_at(open);
    var scan = open;

    for (0..union_scan_max) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return null;

        const kind = emitter.tokens[scan].kind;

        if (walk.is_open(kind)) {
            scan = emitter.brackets.close_of(scan) orelse return null;

            continue;
        }

        if (walk.is_close(kind)) return null;
        if (emitter.brackets.angles_at(scan) != angles) continue;
        if (spelled(emitter, scan, "&")) return scan;
        if (intersect_stop_at(emitter, scan)) return null;
    }

    return null;
}

fn intersect_seat_member(emitter: *const Emitter, frame: *const core.Frame, position: u32) ?u32 {
    assert(frame.open < emitter.count);
    assert(position < emitter.count);

    if (frame.kind != .block_start) return null;
    if (frame.spread != core.Spread.members) return null;

    const head = member_head(emitter, .{ .open = frame.open, .position = position });
    if (emitter.line_first >= head) return null;
    return head;
}

fn intersect_seat_level(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.levels <= ir.indent_depth_max);

    const opens = span.line_opened(emitter, open) orelse open;
    const level = line.level_at(emitter, opens) orelse emitter.levels;

    assert(level + 1 < std.math.maxInt(u32));

    return level + 1;
}

fn member_head(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) u32 {
    assert(bounds.open < bounds.position);
    assert(bounds.position <= emitter.count);

    var depth: u32 = 0;
    var head = bounds.open + 1;
    var scan = bounds.open + 1;

    if (core.member_scan_find(&emitter.memos.member_heads, .{
        .open = bounds.open,
        .position = bounds.position,
    })) |hit| {
        depth = hit.depth;
        head = hit.start;
        scan = hit.position;
    }

    while (scan < bounds.position) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const separated = kind.eql(.{ .punctuation = .comma }) or
                kind.eql(.{ .punctuation = .semicolon });

            if (separated) head = scan + 1;
        } else {}
    }

    core.member_scan_store(&emitter.memos.member_heads, &.{
        .depth = depth,
        .open = bounds.open,
        .position = bounds.position,
        .start = head,
        .valid = true,
    });

    assert(head <= bounds.position);

    return line.coding(emitter, head -| 1) orelse head;
}

pub fn union_member_start(
    emitter: *const Emitter,
    bounds: struct { open: u32, position: u32 },
) u32 {
    assert(bounds.open < emitter.count);
    assert(bounds.position <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.open + 1;
    var start = bounds.open + 1;
    var cacheable = bounds.open < bounds.position;

    if (cacheable) {
        if (core.member_scan_find(&emitter.memos.member_starts, .{
            .open = bounds.open,
            .position = bounds.position,
        })) |hit| {
            depth = hit.depth;
            scan = hit.position;
            start = hit.start;
        }
    }

    while (scan < bounds.position) {
        if (call.spanned_body(emitter, scan)) |end| {
            if (end < bounds.position) {
                assert(end >= scan);

                scan = end + 1;

                continue;
            }

            cacheable = false;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;

            if (depth == 0) {
                if (edge.statement_bodied(emitter, scan)) start = scan + 1;
            }
        } else if (depth == 0) {
            if (union_member_separated(emitter, scan)) start = scan + 1;
        } else {}

        scan += 1;
    }

    if (cacheable) {
        core.member_scan_store(&emitter.memos.member_starts, &.{
            .depth = depth,
            .open = bounds.open,
            .position = bounds.position,
            .start = start,
            .valid = true,
        });
    }

    const head = emit.ahead_of(emitter, start -| 1) orelse start;
    return list.comment_skipped(emitter, head);
}

fn union_member_separated(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    const separated = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
    if (!separated) return false;
    return emitter.brackets.angles_at(scan) == 0;
}

pub fn intersect_angled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const name = emit.back_of(emitter, open) orelse return false;
    if (emitter.tokens[name].kind != .identifier) return false;

    const ampersand = emit.back_of(emitter, name) orelse return false;
    if (!spelled(emitter, ampersand, "&")) return false;

    const held = emit.back_of(emitter, ampersand) orelse return false;
    if (emitter.tokens[held].kind != .block_end) return false;

    const curly = emitter.brackets.open_of(held) orelse return false;
    const before = emit.back_of(emitter, curly) orelse return false;

    assert(curly < held);

    return spelled(emitter, before, "&");
}

pub fn union_paren_stop(emitter: *const Emitter, held: *const span.Union) u32 {
    assert(held.open < emitter.count);
    assert(held.stop < emitter.count);

    if (!span.union_paren(emitter, held.open)) return held.stop;

    const close = join.closing_of(emitter, held.open) orelse return held.stop;
    const bracket = emit.ahead_of(emitter, close) orelse return close;

    assert(close > held.open);

    if (!emitter.tokens[bracket].is_punctuation(.bracket_open)) return close;
    return join.closing_of(emitter, bracket) orelse close;
}

pub fn paren_intersect_end(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[close].is_punctuation(.paren_close)) return null;

    const ampersand = emit.ahead_of(emitter, close) orelse return null;
    if (!line.word_is(emitter, ampersand, &.{"&"})) return null;

    const found = emit.ahead_of(emitter, ampersand) orelse return null;

    assert(found > close);

    if (emitter.tokens[found].kind != .block_start) return null;
    return found;
}

pub fn intersect_crossed(emitter: *const Emitter, bounds: struct { close: u32, equals: u32 }) bool {
    assert(bounds.equals < emitter.count);
    assert(bounds.close <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.equals;

    for (0..union_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return false;
        if (held >= bounds.close) return false;

        const kind = emitter.tokens[held].kind;

        if (bind.bracket_opens(emitter, held)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            const casted = spelled(emitter, held, "as") or spelled(emitter, held, "satisfies");
            if (casted) return intersect_crossed_grouped(
                emitter,
                .{ .cast = held, .close = bounds.close },
            );
        } else {}

        scan = held;
    }

    return false;
}

fn intersect_crossed_grouped(
    emitter: *const Emitter,
    bounds: struct { cast: u32, close: u32 },
) bool {
    assert(bounds.cast < bounds.close);
    assert(bounds.close <= emitter.count);

    const head = emit.ahead_of(emitter, bounds.cast) orelse return false;
    const stop, const lined = intersect_grouping(emitter, head) orelse return false;

    if (!lined) return false;
    return stop >= bounds.close;
}

pub fn operand_membered(emitter: *const Emitter, bounds: struct { from: u32, operator: u32 }) ?u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.operator < emitter.count);

    const end = emit.back_of(emitter, bounds.operator) orelse return null;
    if (end <= bounds.from) return null;

    const dot = emit.back_of(emitter, end) orelse return null;
    if (dot <= bounds.from) return null;
    if (!emit.is_dot(emitter, dot)) return null;

    const object = emit.back_of(emitter, dot) orelse return null;

    if (emitter.tokens[end].kind != .identifier) return null;
    if (object == bounds.from) return null;

    var scan = bounds.from;

    while (scan < end) : (scan += 1) {
        if (!membered_plain(emitter, scan)) return null;
    }

    return dot;
}

fn membered_plain(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    if (token.kind == .identifier) return true;
    if (token.kind == .newline) return true;
    if (token.length == 0) return true;
    if (walk.eql(token.text(emitter.source), "this")) return true;
    return emit.is_dot(emitter, scan);
}

pub fn arrow_parameter_argued(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var before = emit.back_of(emitter, open) orelse return false;

    if (spelled(emitter, before, "async")) {
        before = emit.back_of(emitter, before) orelse return false;
    }

    const kind = emitter.tokens[before].kind;
    var listed: ?u32 = null;

    if (kind.eql(.{ .punctuation = .paren_open })) {
        listed = before;
    } else if (kind.eql(.{ .punctuation = .comma })) {
        listed = bind.enclosing_open(emitter, before);
    } else {}

    const held = listed orelse return false;
    return list.calling(emitter, held);
}

pub fn arrow_valued(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var before = emit.back_of(emitter, open) orelse return false;

    if (spelled(emitter, before, "async")) {
        before = emit.back_of(emitter, before) orelse return false;
    }

    const token = emitter.tokens[before];

    if (token.is_punctuation(.assign)) {
        if (spelled(emitter, before, "=")) return true;
    }

    if (!token.is_punctuation(.colon)) return false;
    if (tern.ternary(emitter, before)) return false;
    return !emit.roled(emitter, open, brace.role_type);
}

fn bars_contain(emitter: *const Emitter, held: *const span.Union, position: u32) bool {
    assert(held.first <= held.stop);
    assert(position < emitter.count);

    if (position < held.first) return false;
    if (position > held.stop) return false;
    return spelled(emitter, position, "|");
}

pub fn union_outer_fits(emitter: *const Emitter, held: *const span.Union, level: u32) bool {
    assert(held.open < emitter.count);
    assert(held.head < emitter.count);
    assert(level <= emitter.count);

    if (emitter.policy.type_words.len == 0) return false;

    const head = if (span.union_paren(emitter, held.open)) held.open else held.head;
    var inner = union_list_open(emitter, head) orelse return false;
    var seat = level;

    for (0..union_outer_max) |_| {
        if (seat == 0) return false;

        const outer = union_list_open(emitter, inner) orelse return false;
        const close = union_list_close(emitter, outer) orelse return false;
        const pair: core.Pair = .{ .close = close, .open = outer };
        const from, const to = union_list_item(emitter, pair, inner) orelse return false;
        const tailed = to < close or !spelled(emitter, outer, "<");

        seat -= 1;

        const columns = seat * emitter.options.indent_width +
            span.printed_columns(emitter, .{ .from = from, .to = to - 1 }) +
            @intFromBool(tailed);

        if (columns <= emitter.options.line_width) {
            return !union_list_forced(emitter, .{ .from = from, .to = to });
        }

        inner = outer;
    }

    return false;
}

fn union_list_open(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = bind.enclosing_open(emitter, position);

    if (join.angle_head(emitter, position)) |angle| {
        const found = open orelse return angle;
        if (angle > found) return angle;
    }

    const held = open orelse return null;
    if (emitter.tokens[held].kind == .block_start) return null;
    if (!emit.roled(emitter, held, brace.role_type)) return null;
    return held;
}

fn union_list_close(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (spelled(emitter, open, "<")) return join.angle_close(emitter, open);
    return join.closing_of(emitter, open);
}

fn union_list_item(emitter: *const Emitter, pair: core.Pair, inner: u32) ?struct { u32, u32 } {
    assert(pair.open < inner);
    assert(inner < pair.close);

    const angles = emitter.brackets.angles_at(pair.open + 1);
    var from = inner;
    var to = inner;
    const back = @min(inner - pair.open, union_item_max);
    const ahead = @min(pair.close - inner, union_item_max);

    for (0..back) |_| {
        const held = from - 1;
        if (held <= pair.open) break;
        if (union_list_parts(emitter, .{ .angles = angles, .position = held })) break;

        const open = if (walk.is_close(emitter.tokens[held].kind))
            emitter.brackets.open_of(held)
        else
            null;

        from = open orelse held;
    } else {
        if (from > pair.open + 1) return null;
    }

    for (0..ahead) |_| {
        if (to >= pair.close) break;
        if (union_list_parts(emitter, .{ .angles = angles, .position = to })) break;

        const close = if (walk.is_open(emitter.tokens[to].kind))
            join.closing_of(emitter, to)
        else
            null;

        to = (close orelse to) + 1;
    } else {
        if (to < pair.close) return null;
    }

    assert(from > pair.open);
    assert(to <= pair.close);

    return .{ from, to };
}

fn union_list_forced(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to <= emitter.count);

    for (emitter.tokens[bounds.from..bounds.to], bounds.from..) |token, index| {
        const forced = switch (token.kind) {
            .block_start => call.object_parted(emitter, @intCast(index)),
            .comment => std.mem.startsWith(u8, token.text(emitter.source), "//"),
            else => false,
        };

        if (forced) return true;
    }

    return false;
}

fn union_list_parts(emitter: *const Emitter, at: struct { angles: u32, position: u32 }) bool {
    assert(at.position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[at.position].is_punctuation(.comma)) return false;
    return emitter.brackets.angles_at(at.position) == at.angles;
}

pub fn union_enclosed(
    emitter: *const Emitter,
    held: *const span.Union,
    seat: struct { u32, u32 },
    tail: struct { u32, u32, u32 },
) ?bool {
    assert(held.open < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(seat[0] < emitter.count);
    assert(tail[0] < emitter.count);

    const opens, const level = seat;
    const stop, const extra, const lead = tail;
    if (union_returned_fits(emitter, held, opens)) return false;

    const anchor = returned_anchor(emitter, held.open);
    const paren = emit.back_of(emitter, anchor) orelse return null;
    if (!emitter.tokens[paren].is_punctuation(.paren_close)) return null;

    const open = emitter.brackets.open_of(paren) orelse return null;
    if (open >= opens) return null;
    if (list.parameters_fixed(emitter, .{ .close = paren, .open = open })) return null;

    const seated = line.level_at(emitter, open) orelse level;
    const printed = span.printed_columns(emitter, .{ .from = paren, .to = stop });
    const width = printed + 0 + extra;

    return width - lead > emitter.options.line_width -| seated * emitter.options.indent_width;
}

pub fn returned_anchor(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return function_type_colon(emitter, open) orelse span.union_anchor(emitter, open);
}

fn function_type_colon(emitter: *const Emitter, arrow: u32) ?u32 {
    assert(arrow < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!spelled(emitter, arrow, "=>")) return null;
    if (!returned_type(emitter, arrow)) return null;

    const close = emit.back_of(emitter, arrow) orelse return null;
    const open = emitter.brackets.open_of(close) orelse return null;
    const opened = line.at(emitter, open) orelse return null;
    const closed = line.at(emitter, close) orelse return null;
    if (opened.start != closed.start) return null;
    return emit.back_of(emitter, open);
}

fn union_returned_fits(emitter: *const Emitter, held: *const span.Union, opens: u32) bool {
    assert(held.open < emitter.count);
    assert(opens < emitter.count);

    if (!emitter.policy.union_parts) return false;
    if (!emitter.tokens[held.open].is_punctuation(.colon)) return false;

    const outer = union_returned(emitter, held.open) orelse return false;
    const colon = union_named_before(emitter, outer) orelse return false;
    const paren = emit.back_of(emitter, colon) orelse return false;
    if (paren < opens) return false;

    const head = emitter.brackets.open_of(paren) orelse return false;
    if (emit.ahead_of(emitter, head) == paren) return false;

    const seated = line.level_at(emitter, head) orelse return false;
    const stop = union_returned_end(emitter, outer) orelse return false;
    const width = span.printed_columns(emitter, .{ .from = paren, .to = stop });

    return seated * emitter.options.indent_width + width <= emitter.options.line_width;
}

fn union_returned(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var outer = bind.enclosing_open(emitter, open) orelse return null;
    if (!emitter.tokens[outer].is_punctuation(.paren_open)) return null;

    for (0..union_returned_max) |_| {
        if (!emit.roled(emitter, outer, brace.role_type)) return null;

        const colon = union_named_before(emitter, outer) orelse return null;
        if (union_return_colon(emitter, colon)) return outer;

        outer = bind.enclosing_open(emitter, outer) orelse return null;
    }

    return null;
}

fn union_return_colon(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const paren = emit.back_of(emitter, colon) orelse return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_close)) return false;
    return !tern.ternary(emitter, colon);
}

fn union_returned_end(emitter: *const Emitter, outer: u32) ?u32 {
    assert(outer < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = emitter.brackets.close_of(outer) orelse return null;

    for (0..union_returned_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return scan;
        const token = emitter.tokens[held];
        if (token.kind == .block_start) return held;
        if (token.is_punctuation(.semicolon)) return held;

        if (spelled(emitter, held, "=>")) {
            const bodied = emit.ahead_of(emitter, held) orelse return held;
            return if (emitter.tokens[bodied].kind == .block_start) bodied else held;
        }

        scan = held;
    }

    return null;
}

fn union_named_before(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var before = emit.back_of(emitter, open) orelse return null;

    for (0..union_returned_max) |_| {
        const named = emitter.tokens[before].kind == .identifier or emit.is_dot(emitter, before);
        if (!named) return before;

        before = emit.back_of(emitter, before) orelse return null;
    }

    return before;
}

pub fn hole_operand(emitter: *const Emitter, open: u32) ?struct { u32, u32 } {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.jsxed == 0) return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const before = emit.back_of(emitter, open) orelse return null;
    if (!emit.roled(emitter, before, brace.role_jsx_hole)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    const rank = condition_rank(emitter, .{ .close = close, .open = open }) orelse return null;
    const tailed = hole_tailed(emitter, close);
    const plain = hole_plain(emitter, .{ .close = close, .open = open });

    if (!tailed) return null;
    if (!plain) return null;
    return .{ close, rank };
}

fn hole_tailed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const operator = emit.ahead_of(emitter, close) orelse return false;
    if (!span.wrapping_operator(emitter, operator)) return false;

    const held = emit.ahead_of(emitter, operator) orelse return false;
    return emit.roled(emitter, held, brace.role_jsx);
}

fn hole_plain(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        if (token.kind == .comment) return false;

        const question = walk.eql(token.text(emitter.source), "?");

        if (question) {
            if (!tern.optional(emitter, scan)) return false;
        }
    }

    return true;
}

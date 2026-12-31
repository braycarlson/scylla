const std = @import("std");
const assert = std.debug.assert;
const awaited = @import("awaited.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const clause = @import("clause.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const key = @import("key.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const sole = @import("sole.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;
const Seat = struct { u32, u32, bool };
const TestedSeat = struct { close: u32, from: u32, level: u32 };
const argued_braces: [4][]const u8 = .{ "<", ",", "|", "&" };
const binder_lead_max: u32 = 4;
const branch_align_columns: u32 = 2;
const case_scan_max: u32 = 32;
const case_stops: [3][]const u8 = .{ ";", ":", "?" };
const case_words: [2][]const u8 = .{ "case", "default" };
const cast_halts: [3][]const u8 = .{ "=>", "?", ":" };
const cast_words: [2][]const u8 = .{ "as", "satisfies" };
const iterate_words: [2][]const u8 = .{ "in", "of" };
const jump_values: [2][]const u8 = .{ "return", "throw" };
const lone_literals: [3][]const u8 = .{ "class", "false", "true" };
const pattern_binders: [3][]const u8 = .{ "const", "let", "var" };
const sequence_branch_max: u32 = 4;
const sequence_tested_max: u32 = 8;
const tag_link_max: u32 = 64;

const sequence_heads: [16][]const u8 = .{
    "!",
    "(",
    "+",
    ",",
    "-",
    "...",
    ":",
    ";",
    "=",
    "=>",
    "?",
    "??",
    "&&",
    "[",
    "||",
    "~",
};

const sequence_keywords: [14][]const u8 = .{
    "await",
    "case",
    "default",
    "delete",
    "do",
    "else",
    "in",
    "instanceof",
    "new",
    "return",
    "throw",
    "typeof",
    "void",
    "yield",
};

const sequence_unaries: [10][]const u8 = .{
    "!",
    "+",
    "-",
    "...",
    "await",
    "delete",
    "typeof",
    "void",
    "yield",
    "~",
};
const signature_marks: [8][]const u8 = .{ ".", "|", "&", "<", ">", "?", "[", "]" };

pub fn signature_bodied(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;

    var angles: u32 = 0;
    var scan = open;

    for (0..emitter.count) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const kind = emitter.tokens[held].kind;
        const text = emitter.tokens[held].text(emitter.source);
        const closed = kind == .block_end or kind.eql(.{ .punctuation = .bracket_close });

        assert(held < scan);

        if (closed) {
            const found = emitter.brackets.open_of(held) orelse return false;

            if (kind == .block_end) {
                if (!signature_braced(emitter, found)) return false;
            }

            scan = found;

            continue;
        }

        if (kind.eql(.{ .punctuation = .colon })) {
            if (scan == open) return false;
            return signature_colon(emitter, held);
        }

        if (!signature_piece(emitter, held)) return false;

        if (list.closes_angle(text)) angles += @intCast(text.len);

        if (walk.eql(text, "<")) {
            if (angles == 0) return false;

            angles -= 1;
        }

        scan = held;
    }

    return false;
}

fn signature_braced(emitter: *const Emitter, found: u32) bool {
    assert(found < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, found) orelse return false;
    const token = emitter.tokens[before];

    assert(before < found);

    if (token.is_punctuation(.colon)) return true;
    return word_listed(&argued_braces, token.text(emitter.source));
}

fn signature_colon(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    if (emit.labels_case(emitter, colon)) return false;

    var stop: u32 = 0;
    var at = emitter.depth;

    while (at > 0) {
        at -= 1;

        const opened = emitter.nest[at].open;

        if (opened < colon) {
            stop = opened;

            break;
        }
    }

    if (tern.ternary_within(emitter, .{ .colon = colon, .stop = stop })) return false;

    const found = emit.back_of(emitter, colon) orelse return false;
    return emitter.tokens[found].is_punctuation(.paren_close);
}

fn signature_piece(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);

    const token = emitter.tokens[held];

    assert(token.kind != .newline);

    if (token.kind == .identifier) return true;
    if (token.kind == .keyword) return true;
    return word_listed(&signature_marks, token.text(emitter.source));
}

pub fn case_label(emitter: *const Emitter, bounds: struct { block: u32, colon: u32 }) bool {
    assert(bounds.colon < emitter.count);
    assert(bounds.block < emitter.count);

    if (!emitter.tokens[bounds.colon].is_punctuation(.colon)) return false;
    if (emit.labels_case(emitter, bounds.colon)) return true;
    if (!case_switched(emitter, bounds.block)) return false;

    var scan = bounds.colon;

    for (0..case_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];
        const text = token.text(emitter.source);

        assert(held < scan);

        if (walk.is_close(token.kind)) {
            scan = emitter.brackets.open_of(held) orelse return false;

            continue;
        }

        if (word_listed(&case_words, text)) return true;
        if (walk.is_open(token.kind)) return false;
        if (word_listed(&case_stops, text)) return false;

        scan = held;
    }

    return false;
}

fn case_switched(emitter: *const Emitter, block: u32) bool {
    assert(block < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const held = emit.back_of(emitter, block) orelse return false;
    if (!emitter.tokens[held].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(held) orelse return false;
    const word = emit.back_of(emitter, open) orelse return false;

    return walk.eql(emitter.tokens[word].text(emitter.source), "switch");
}

pub fn declare_broken(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (emitter.tokens[step.position].kind == .comment) {
        if (!declare_led(emitter, step.position)) return false;
    }

    return declares_item(emitter, step.prior);
}

fn declare_led(emitter: *const Emitter, comment_at: u32) bool {
    assert(comment_at < emitter.count);
    assert(emitter.tokens[comment_at].kind == .comment);

    const text = emitter.tokens[comment_at].text(emitter.source);
    if (std.mem.startsWith(u8, text, "//")) return false;

    const held = emit.ahead_of(emitter, comment_at) orelse return false;
    return !body.parts_at(emitter, .{ .position = held, .previous = comment_at });
}

pub fn declares_item(emitter: *const Emitter, prior: u32) bool {
    assert(prior < emitter.count);
    assert(emitter.listed <= core.binder_depth_max);

    if (!emitter.policy.declare_lines) return false;
    if (!emitter.tokens[prior].is_punctuation(.comma)) return false;
    if (!line.statement_level(emitter)) return false;
    if (emitter.brackets.angles_at(prior) > 0) return false;
    if (declares_within(emitter, prior)) return opens_a_declarator(emitter, prior);

    const found = edge.statement_head(emitter, prior) orelse return false;
    const head = if (emitter.tokens[found].kind == .comment) line.coding(emitter, found) else found;
    const coded = head orelse return false;
    const binder = binder_of(emitter, coded) orelse return false;

    assert(binder >= coded);

    if (!opens_a_declarator(emitter, prior)) return false;
    return declares_a_value(emitter, binder);
}

pub fn declares_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.listed <= core.binder_depth_max);

    const prior = line.coded(emitter) orelse return null;

    assert(prior < emitter.count);

    if (declares_header_step(emitter, prior)) |level| return level;
    if (declares_item(emitter, prior)) return declares_base(emitter);
    if (emitter.listed == 0) return null;

    const binder = emitter.binders[emitter.listed - 1];
    if (binder.depth != emitter.depth) return null;
    if (prior < binder.start) return null;
    if (prior >= binder.stop) return null;
    if (prior == binder.start) return declares_base(emitter);
    if (!emitter.tokens[prior].is_punctuation(.comma)) return null;
    if (!opens_a_declarator(emitter, prior)) return null;
    return declares_base(emitter);
}

fn declares_header_step(emitter: *const Emitter, prior: u32) ?u32 {
    assert(prior < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!declares_headed(emitter)) return null;
    if (!emitter.tokens[prior].is_punctuation(.comma)) return null;
    if (!opens_a_declarator(emitter, prior)) return null;

    assert(emitter.depth > 0);

    const spread = emitter.broken > 0 and line.frame(emitter).spread != null;
    const returned = emitter.levels -| @intFromBool(spread);

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn declares_base(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.listed <= core.binder_depth_max);

    return clause.base(emitter);
}

pub fn declares_list(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.declare_lines) return false;
    if (!line.word_is(emitter, position, emitter.policy.binder_words)) return false;
    if (emitter.brackets.angles_at(position) > 0) return false;
    if (binder_cast(emitter, position)) return false;

    if (!line.statement_level(emitter)) {
        if (!declares_headed(emitter)) return false;
    }

    if (emit.ahead_of(emitter, position)) |held| {
        if (walk.eql(emitter.tokens[held].text(emitter.source), "enum")) return false;
    }

    const stop = declares_stop(emitter, position) orelse return false;

    assert(stop > position);

    return declares_next(emitter, .{ .position = position, .stop = stop }) != null;
}

fn binder_cast(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emitter.brackets.code_before(position) orelse return false;
    return walk.eql(emitter.tokens[held].text(emitter.source), "as");
}

pub fn declares_headed(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = emitter.nest[emitter.depth - 1];

    assert(frame.open < emitter.count);

    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    return split.headed(emitter, frame.open);
}

pub fn declares_stop(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = position + 1;

    while (scan < emitter.count) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opened = walk.is_open(kind) or spans_open(emitter, scan);

        if (opened) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) {
                assert(scan <= emitter.count);

                return scan;
            }

            depth -= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .semicolon })) {
                assert(scan <= emitter.count);

                return scan;
            }
        } else {}
    }

    return null;
}

fn declares_next(emitter: *const Emitter, bounds: struct { position: u32, stop: u32 }) ?u32 {
    assert(bounds.position < bounds.stop);
    assert(bounds.stop <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.position + 1;

    while (scan < bounds.stop) {
        if (depth == 0) {
            if (declares_class_end(emitter, scan)) |close| {
                scan = close + 1;

                continue;
            }
        }

        const kind = emitter.tokens[scan].kind;
        const opened = walk.is_open(kind) or spans_open(emitter, scan);

        if (opened) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (declares_comma_opens(emitter, .{ .position = bounds.position, .scan = scan })) {
                assert(scan <= emitter.count);

                return scan;
            }
        } else {}

        scan += 1;
    }

    return null;
}

fn declares_class_end(emitter: *const Emitter, scan: u32) ?u32 {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[scan].text(emitter.source), "class")) return null;

    const open = emitter.brackets.block_after(scan) orelse return null;
    const close = join.closing_of(emitter, open) orelse return null;

    assert(close > scan);

    return close;
}

fn declares_comma_opens(emitter: *const Emitter, bounds: struct { position: u32, scan: u32 }) bool {
    assert(bounds.position < bounds.scan);
    assert(bounds.scan < emitter.count);

    if (!emitter.tokens[bounds.scan].is_punctuation(.comma)) return false;
    if (emitter.brackets.angles_at(bounds.scan) > emitter.brackets.angles_at(
        bounds.position,
    )) return false;
    return opens_a_declarator(emitter, bounds.scan);
}

fn declares_within(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.listed <= core.binder_depth_max);

    if (emitter.listed == 0) return false;

    const binder = emitter.binders[emitter.listed - 1];
    if (!binder.valued) return false;
    if (binder.depth != emitter.depth) return false;
    if (position <= binder.start) return false;
    return position < binder.stop;
}

pub fn declare_headed(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.declare_lines) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;
    if (!emitter.tokens[step.prior].is_punctuation(.comma)) return false;
    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!comment.header_clauses(emitter, frame.open)) return false;
    if (!opens_a_declarator(emitter, step.prior)) return false;

    const head = edge.statement_head(emitter, step.prior) orelse return false;
    if (binder_of(emitter, head) == null) return false;

    const stop = clause_stop(emitter, .{ .close = frame.close, .position = step.prior });
    const based = link.line_led(emitter, head) orelse span.printer_level(emitter);
    const room = based * emitter.options.indent_width + span.printed_columns(
        emitter,
        .{ .from = head, .to = stop },
    );
    if (room > emitter.options.line_width) return true;
    return span.spread_breaks(emitter, .{ .from = head, .to = stop });
}

pub fn clause_stop(emitter: *const Emitter, cursor: core.Cursor) u32 {
    assert(cursor.position < emitter.count);
    assert(cursor.close <= emitter.count);

    var depth: u32 = 0;
    var scan = cursor.position;

    while (scan < cursor.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opened = walk.is_open(kind) or spans_open(emitter, scan);

        if (opened) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .semicolon })) return scan;
        } else {}
    }

    return cursor.close;
}

pub fn binder_joined(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.declare_lines) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;
    if (!line.word_is(emitter, step.prior, emitter.policy.binder_words)) return false;
    return line.statement_level(emitter);
}

fn sequence_callee(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!sequence_spread(emitter, open)) return false;

    const valued = sequence_valued(emitter, open);
    const close = join.closing_of(emitter, open);
    const after = if (close) |held| emit.ahead_of(emitter, held) else null;
    const called = if (after) |held| emitter.tokens[held].is_punctuation(.paren_open) else false;

    return valued and called;
}

fn sequence_valued(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const held = emit.back_of(emitter, open) orelse return false;
    if (sequence_assigned(emitter, held)) return true;
    if (emit.valued_colon(emitter, held)) return true;
    return line.word_is(emitter, held, &jump_values);
}

fn sequence_assigned(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[held].is_punctuation(.assign)) return true;
    if (!emitter.policy.chain_simples) return false;
    return own.compound_operator(emitter, held);
}

pub fn sequence_group_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return;
    if (line.frame(emitter).open != position) return;
    if (!sequence_groupable(emitter, position)) return;

    try emitter.document.push(.group_open);

    emitter.nest[emitter.depth - 1].sequenced = emitter.document.group_serial();
}

fn sequence_groupable(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth > 0);

    if (sequence_callee(emitter, open)) return true;
    if (!sequence_spread(emitter, open)) return false;

    if (join.closing_of(emitter, open)) |close| {
        if (emit.ahead_of(emitter, close)) |after| {
            if (emitter.tokens[after].is_punctuation(.paren_open)) return true;
        }
    }

    if (sequence_unary_head(emitter, open)) return true;
    if (sequence_unseated(emitter, open)) return true;
    if (sequence_patterned(emitter, open)) return true;
    if (sequence_branched(emitter, open)) return sequence_softened(emitter, open);
    if (emitter.depth < 2) return false;

    const outer = emitter.nest[emitter.depth - 2];
    if (outer.spread == null) return false;
    return list.calling(emitter, outer.open);
}

fn sequence_unseated(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.depth < 2) return false;

    const inner = emit.ahead_of(emitter, open) orelse return false;
    if (sequence_owed(emitter, inner) == null) return false;

    const found = line.at(emitter, open) orelse return false;

    assert(found.start > 0);

    if (found.start - 1 == open) return false;
    return !sequence_noted(emitter, open);
}

fn sequence_patterned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const held = emit.back_of(emitter, open) orelse return false;
    if (!emitter.tokens[held].is_punctuation(.assign)) return false;

    const enclosing = emitter.brackets.enclosing_of(open) orelse return false;
    if (!destructures(emitter, enclosing)) return false;
    return !sequence_noted(emitter, open);
}

fn sequence_noted(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const close = join.closing_of(emitter, open) orelse return true;
    var scan = open + 1;

    while (scan < close) : (scan += 1) {
        if (emitter.tokens[scan].kind == .comment) return true;

        if (bracket_opens(emitter, scan)) {
            const end = join.closing_of(emitter, scan) orelse return true;

            assert(end > scan);

            scan = end;
        }
    }

    return false;
}

pub fn sequence_softly_parted(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.depth == 0) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;
    if (!sequence_comma_flat(emitter, step.prior)) return false;

    const frame = line.frame(emitter);
    return frame.sequenced != null or sequence_paren(emitter, frame.open);
}

fn sequence_softened(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(line.frame(emitter).open == open);

    const head = emitter.brackets.code_after(open) orelse return false;
    const close = join.closing_of(emitter, open) orelse return false;
    var scan = head;

    while (scan < close) {
        if (sequence_comma_flat(emitter, scan)) {
            return !sequence_parted(emitter, .{ .comma = scan, .head = head });
        }

        const end = emitter.brackets.close_of(scan) orelse scan;

        assert(end >= scan);

        scan = end + 1;
    }

    return false;
}

fn sequence_branched(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth > 0);

    if (!emitter.policy.chain_simples) return false;

    const mark = emitter.brackets.code_before(open) orelse return false;
    const text = emitter.tokens[mark].text(emitter.source);
    if (walk.eql(text, "?")) return !tern.optional(emitter, mark);
    if (!walk.eql(text, ":")) return false;

    const stop = if (emitter.depth < 2) 0 else emitter.nest[emitter.depth - 2].open;
    return tern.ternary_question(emitter, .{ .colon = mark, .stop = stop }) != null;
}

fn sequence_unary_head(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (list.calling(emitter, open)) return false;

    const before = comment.back(emitter, open) orelse return false;
    const text = emitter.tokens[before].text(emitter.source);
    if (word_listed(&sequence_unaries, text)) return true;
    if (!walk.eql(text, "*")) return false;

    const prior = comment.back(emitter, before) orelse return false;
    return walk.eql(emitter.tokens[prior].text(emitter.source), "yield");
}

pub fn sequence_group_closes(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position <= emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const frame = line.frame(emitter);

    if (emitter.depth == 0) return;
    if (frame.close != position) return;

    const serial = frame.sequenced orelse return;
    if (emitter.document.group_serial() == serial) return emitter.document.push(.group_close);
    if (!emitter.document.group_open(serial)) return;

    try emitter.document.defer_close(serial);
}

pub fn sequence_group_lined(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (line.frame(emitter).sequenced == null) return false;

    const held = emitter.previous orelse return false;

    assert(held < emitter.count);

    return emitter.tokens[held].is_punctuation(.comma);
}

pub fn sequence_broken(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (emitter.tokens[step.position].kind == .comment) return false;

    if (emitter.depth > 0) {
        if (line.frame(emitter).sequenced != null) return false;
    }

    if (sequence_ranged(emitter, step.prior)) return true;

    const head, _ = sequence_comma(emitter, step.prior) orelse return false;
    return sequence_parted(emitter, .{ .comma = step.prior, .head = head });
}

fn sequence_ranged(emitter: *const Emitter, prior: u32) bool {
    assert(prior < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.sequence_lines) return false;
    if (!emitter.tokens[prior].is_punctuation(.comma)) return false;
    if (emitter.brackets.angles_at(prior) != 0) return false;

    if (!line.statement_level(emitter)) {
        if (!sequence_grouped(emitter)) return false;
    }

    return edge.statement_head(emitter, prior) == null;
}

pub fn sequence_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const prior = line.coded(emitter) orelse return null;

    assert(prior < emitter.count);

    if (sequence_headed(emitter, .{ .position = position, .prior = prior })) {
        const keyed = emit.valued_colon(emitter, prior);
        const returned = emitter.printed + @intFromBool(!keyed);

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    if (sequence_ranged(emitter, prior)) return sequence_ranged_level(emitter);

    const head, const indented = sequence_comma(emitter, prior) orelse return null;
    if (sequence_owed(emitter, head)) |open| return sequence_owed_level(emitter, open);

    const level = lead.leveled_at(emitter, head) orelse return null;
    const step = indented and !sequence_wrapped(emitter);
    const returned = level + @intFromBool(step);

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn sequence_ranged_level(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!line.statement_level(emitter)) {
        if (sequence_grouped(emitter)) return line.frame(emitter).seated;
    }

    if (sequence_wrapped(emitter)) {
        const top = wrap.run_top(emitter);
        const start = emitter.wrapped[top].start;

        return lead.leveled_at(emitter, start) orelse emitter.wraps_indent[top];
    }

    if (line.statement_level(emitter)) {
        if (!clause.within(emitter)) {
            assert(emitter.levels + 1 < std.math.maxInt(u32));

            return emitter.levels + 1;
        }
    }

    return emitter.printed;
}

pub fn sequence_headed(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.sequence_lines) return false;

    const keyed = emit.valued_colon(emitter, step.prior);

    if (!sequence_assigned(emitter, step.prior)) {
        if (!keyed) return false;
    }

    if (!sequence_paren(emitter, step.position)) return false;
    if (!sequence_spread(emitter, step.position)) return false;
    if (sequence_callee(emitter, step.position)) return false;
    if (sequence_wrapped_value(emitter, step.prior)) return false;
    if (sequence_defaulted(emitter, step)) return false;

    const close = join.closing_of(emitter, step.position) orelse return false;
    if (sequence_followed(emitter, close)) return false;

    const stop = sequence_tail(emitter, close);

    const level = if (keyed)
        sequence_keyed_level(emitter)
    else
        emitter.printed + lead.spread_levels(emitter) + 1;

    if (span.spread_breaks(emitter, .{ .from = step.position, .to = close })) return true;

    const columns = span.printed_columns(emitter, .{ .from = step.position, .to = stop });
    return level * emitter.options.indent_width + columns > emitter.options.line_width;
}

fn sequence_defaulted(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (emitter.depth == 0) return false;

    var frame = &emitter.nest[emitter.depth - 1];

    if (frame.open == step.position) {
        if (emitter.depth < 2) return false;

        frame = &emitter.nest[emitter.depth - 2];
    }

    return own.value_defaulted(emitter, step.prior, frame);
}

fn sequence_wrapped_value(emitter: *const Emitter, prior: u32) bool {
    assert(prior < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const wrapped = emitter.wrapped[emitter.wraps_owed - 1];
    return wrapped.start == prior and wrapped.wrap == .valued;
}

fn sequence_followed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.tokens[close].is_punctuation(.paren_close));

    const after = emitter.brackets.code_after(close) orelse return false;
    const text = emitter.tokens[after].text(emitter.source);
    if (emit.is_dot(emitter, after)) return true;
    if (emitter.tokens[after].is_punctuation(.bracket_open)) return true;
    if (walk.eql(text, "?")) return !tern.optional(emitter, after);
    return std.mem.startsWith(u8, text, "`");
}

fn sequence_keyed_level(emitter: *const Emitter) u32 {
    assert(emitter.depth > 0);
    assert(emitter.depth <= brace.nest_depth_max);

    const level = lead.leveled_at(emitter, line.frame(emitter).open) orelse emitter.printed;
    assert(level + 2 < std.math.maxInt(u32));

    return level + 2;
}

pub fn bracket_opens(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (token.kind == .block_start) return true;
    if (token.kind == .string) return token.length == 2 and spans_open(emitter, position);
    return walk.is_open(token.kind);
}

pub fn spans_open(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.source.len <= std.math.maxInt(u32));

    return walk.substituting(emitter.source, emitter.tokens[position]);
}

fn sequence_comma(emitter: *const Emitter, prior: u32) ?struct { u32, bool } {
    assert(prior < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.sequence_lines) return null;
    if (!emitter.tokens[prior].is_punctuation(.comma)) return null;
    if (emitter.brackets.angles_at(prior) != 0) return null;

    const indented = line.statement_level(emitter);

    if (!indented) {
        if (!sequence_grouped(emitter)) return null;
    }

    const found = edge.statement_head(emitter, prior) orelse return null;
    const commented = emitter.tokens[found].kind == .comment;
    const found_coded = if (commented) line.coding(emitter, found) else found;
    const coded = found_coded orelse return null;
    const worded = clause.body_worded_at(emitter, coded);
    const head_coded = if (worded) line.coding(emitter, coded) else coded;
    const head = head_coded orelse return null;
    if (binder_of(emitter, head) != null) return null;
    if (line.word_is(emitter, head, emitter.policy.sequence_stops)) return null;

    if (unite.decorated_word(emitter, head)) |word| {
        if (line.word_is(emitter, word, emitter.policy.sequence_stops)) return null;
    }

    return .{ head, indented };
}

pub fn sequence_paren_joined(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (emitter.tokens[step.prior].is_punctuation(.paren_open)) return sequence_spread(
        emitter,
        step.prior,
    );
    if (!emitter.tokens[step.position].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(step.position) orelse return false;

    assert(open < step.position);

    return sequence_spread(emitter, open);
}

pub fn sequence_arrowed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const after = emit.ahead_of(emitter, close) orelse return false;
    const text = emitter.tokens[after].text(emitter.source);
    if (walk.eql(text, "=>")) return true;
    if (!walk.eql(text, ":")) return false;
    if (emit.labels_case(emitter, after)) return false;

    var depth: u32 = 0;

    for (after + 1..after + 1 + core.define_scan_max) |index| {
        const scan: u32 = @intCast(index);
        if (scan >= emitter.count) return false;

        const kind = emitter.tokens[scan].kind;
        const opened = walk.is_open(kind) or spans_open(emitter, scan);

        if (opened) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (sequence_arrow_text(emitter, scan)) |arrowed| return arrowed;
        } else {}
    }

    return false;
}

fn sequence_arrow_text(emitter: *const Emitter, scan: u32) ?bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emitter.tokens[scan].text(emitter.source);
    if (walk.eql(held, "=>")) return true;
    if (walk.eql(held, ";")) return false;
    if (walk.eql(held, ",")) return false;
    return null;
}

pub fn sequence_spread(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.sequence_lines) return false;
    if (!sequence_paren(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    var depth: u32 = 0;
    var scan = open + 1;

    assert(close > open);

    while (scan < close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opened = walk.is_open(kind) or spans_open(emitter, scan);

        if (opened) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (sequence_comma_flat(emitter, scan)) return true;
        } else {}
    }

    return false;
}

fn sequence_parted(emitter: *const Emitter, bounds: struct { comma: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.comma < emitter.count);

    const stop = sequence_end(emitter, bounds.comma) orelse return true;
    if (sequence_header_parted(
        emitter,
        .{ .head = bounds.head, .stop = stop },
    )) |parted| return parted;
    if (sequence_tested_parted(
        emitter,
        .{ .head = bounds.head, .stop = stop },
    )) |parted| return parted;
    if (sequence_branch_parted(
        emitter,
        .{ .head = bounds.head, .stop = stop },
    )) |parted| return parted;
    if (sequence_iterated_parted(
        emitter,
        .{ .head = bounds.head, .stop = stop },
    )) |parted| return parted;
    if (sequence_arrowed_parted(
        emitter,
        .{ .head = bounds.head, .stop = stop },
    )) |parted| return parted;

    const from, const level, const led = sequence_seat(emitter, bounds.head);
    const end = sequence_tail_logical(
        emitter,
        .{ .end = sequence_tail(emitter, stop), .head = bounds.head },
    );
    if (sequence_returned(
        emitter,
        .{ .end = end, .head = bounds.head, .level = level },
    )) |parted| return parted;
    if (span.spread_breaks(emitter, .{ .from = from, .to = end })) return true;

    const spreads = if (led) 0 else lead.spread_levels(emitter);

    const room = (level + spreads) * emitter.options.indent_width +
        sequence_branch_aligns(emitter, bounds.head) +
        span.printed_columns(emitter, .{ .from = from, .to = end });

    return room > emitter.options.line_width;
}

fn sequence_arrowed_parted(emitter: *const Emitter, extent: core.Extent) ?bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    const level = sequence_arrowed_level(emitter, extent.head) orelse return null;
    const ended = emit.back_of(emitter, extent.stop) orelse extent.stop;
    const columns = span.printed_columns(emitter, .{ .from = extent.head, .to = ended });
    if (level * emitter.options.indent_width + columns > emitter.options.line_width) return true;
    return span.spread_breaks(emitter, .{ .from = extent.head, .to = extent.stop });
}

fn sequence_returned(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32, level: u32 },
) ?bool {
    assert(bounds.head < emitter.count);
    assert(bounds.end < emitter.count);

    if (sequence_wrapped_paren(emitter, bounds.head)) |open| {
        const close = join.closing_of(emitter, open) orelse return null;
        const columns = span.printed_columns(emitter, .{ .from = open, .to = close });
        return (bounds.level + 1) * emitter.options.indent_width + columns >
            emitter.options.line_width;
    }

    if (!sequence_wrapped(emitter)) return null;
    if (!word_listed(&jump_values, emitter.tokens[bounds.head].text(emitter.source))) return null;
    assert(bounds.level < std.math.maxInt(u32));

    const opening = emit.ahead_of(emitter, bounds.head) orelse return null;
    const closing = emit.back_of(emitter, bounds.end) orelse return null;
    if (opening > closing) return null;

    const columns = span.printed_columns(emitter, .{ .from = opening, .to = closing });
    return (bounds.level + 1) * emitter.options.indent_width + columns > emitter.options.line_width;
}

fn sequence_wrapped_paren(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return null;
    if (emitter.depth == 0) return null;

    const held = emitter.wrapped[wrap.run_top(emitter)];
    if (held.wrap != .parens) return null;
    if (held.depth + 1 != emitter.depth) return null;

    const open = sequence_paren_before(emitter, head) orelse return null;
    if (open != line.frame(emitter).open) return null;
    if (emit.ahead_of(emitter, held.start) != open) return null;
    return open;
}

fn sequence_header_parted(emitter: *const Emitter, extent: core.Extent) ?bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    const open = emit.back_of(emitter, extent.head) orelse return null;
    const before = emit.back_of(emitter, open) orelse return null;
    const noted = split.unsourced(emitter) and emitter.tokens[before].kind == .comment;
    const outer = if (noted) comment.back(emitter, open) orelse return null else before;
    if (!sequence_header_whole(
        emitter,
        .{ .open = open, .outer = outer, .stop = extent.stop },
    )) return null;
    if (span.spread_breaks(emitter, .{ .from = extent.head, .to = extent.stop })) return true;

    const level = link.line_led(emitter, outer) orelse return null;
    const width = emitter.options.line_width;
    const indent = emitter.options.indent_width;
    const aligns = clause.header_aligns(emitter);
    const step: core.Step = .{ .position = open, .previous = before };
    const lined = noted and body.parts_at(emitter, step);

    if (!lined) {
        const close = emit.ahead_of(emitter, extent.stop) orelse return null;
        const seat = line.at(emitter, outer) orelse return null;
        const whole = span.printed_columns(emitter, .{ .from = seat.start - 1, .to = close });
        if (level * indent + aligns + whole <= width) return false;
    }

    return (level + 1) * indent + aligns + span.printed_columns(
        emitter,
        .{ .from = open, .to = extent.stop },
    ) > width;
}

fn sequence_tested_parted(emitter: *const Emitter, extent: core.Extent) ?bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (!emitter.policy.chain_simples) return null;

    const open = sequence_paren_before(emitter, extent.head) orelse return null;
    if (join.closing_of(emitter, open) != extent.stop) return null;

    const seat = sequence_tested_seat(emitter, open) orelse return null;
    if (span.spread_breaks(emitter, .{ .from = extent.head, .to = extent.stop })) return true;

    const end = sequence_tested_tail(emitter, .{ .head = extent.stop, .stop = seat.close });
    const columns = span.printed_columns(emitter, .{ .from = seat.from, .to = end });

    return seat.level * emitter.options.indent_width + columns > emitter.options.line_width;
}

fn sequence_tested_seat(emitter: *const Emitter, open: u32) ?TestedSeat {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    var from = open;
    var inner = open;
    var led = false;
    var levels: u32 = 1;

    for (0..sequence_tested_max) |_| {
        const outer = emitter.brackets.enclosing_of(inner) orelse return null;
        const before, const start = sequence_tested_before(emitter, inner) orelse return null;
        if (!emitter.tokens[outer].is_punctuation(.paren_open)) return null;

        if (!led) from = start;

        if (span.wrapping_operator(emitter, before)) {
            led = true;
        } else {
            if (before != outer) return null;
        }

        const head = emit.ahead_of(emitter, outer) orelse return null;

        if (wrap.condition_led(emitter, head)) {
            const level = link.line_led(emitter, outer) orelse return null;
            const close = join.closing_of(emitter, outer) orelse return null;

            return .{ .close = close, .from = from, .level = level + levels };
        }

        levels += @intFromBool(led);
        if (!led) from = outer;
        inner = outer;
    }

    return null;
}

fn sequence_tested_before(emitter: *const Emitter, open: u32) ?struct { u32, u32 } {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var from = open;
    var lined = false;
    var scan = open;

    for (0..sequence_tested_max) |_| {
        const before = emit.back_of(emitter, scan) orelse return null;
        if (emitter.tokens[before].kind != .comment) return .{ before, from };

        lined = lined or body.parts_at(emitter, .{ .position = scan, .previous = before });
        scan = before;
        if (!lined) from = before;
    }

    return null;
}

fn sequence_tested_tail(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head < extent.stop);
    assert(extent.stop < emitter.count);

    var end = extent.head;

    for (0..sequence_tested_max) |_| {
        const after = emit.ahead_of(emitter, end) orelse return end;
        if (after >= extent.stop) return end;
        if (span.wrapping_operator(emitter, after)) return after;
        if (!emitter.tokens[after].is_punctuation(.paren_close)) return end;

        end = after;
    }

    assert(end <= extent.stop);

    return end;
}

fn sequence_header_whole(
    emitter: *const Emitter,
    bounds: struct { open: u32, outer: u32, stop: u32 },
) bool {
    assert(bounds.outer < bounds.open);
    assert(bounds.open < emitter.count);

    if (!emitter.tokens[bounds.open].is_punctuation(.paren_open)) return false;
    if (!emitter.tokens[bounds.outer].is_punctuation(.paren_open)) return false;
    if (!split.headed(emitter, bounds.outer)) return false;

    const shut = join.closing_of(emitter, bounds.open) orelse return false;
    if (shut != bounds.stop) return false;

    const close = join.closing_of(emitter, bounds.outer);
    const after = emit.ahead_of(emitter, bounds.stop) orelse return close == null;

    return close == after;
}

fn sequence_branch_parted(emitter: *const Emitter, extent: core.Extent) ?bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (emitter.wraps_owed == 0) return null;

    const open = sequence_paren_before(emitter, extent.head) orelse return null;
    const operator = emit.back_of(emitter, open) orelse return null;
    if (!span.wrapping_operator(emitter, operator)) return null;

    const held = &emitter.wrapped[wrap.run_top(emitter)];
    if (!sequence_branch_owned(
        emitter,
        held,
        .{ .open = open, .operator = operator, .stop = extent.stop },
    )) return null;

    const mark = emit.back_of(emitter, held.start) orelse return null;
    if (!sequence_branch_marked(emitter, mark)) return null;

    const width = emitter.options.line_width;
    const based = sequence_branch_columns(emitter, .{ .mark = mark, .start = held.start }) orelse
        return null;
    const end = sequence_tail(emitter, held.close);
    const spread = span.spread_breaks(emitter, .{ .from = held.start, .to = held.close });
    const broken = spread or
        based + span.printed_columns(emitter, .{ .from = held.start, .to = end }) > width;
    if (!broken) return false;
    if (span.spread_breaks(emitter, .{ .from = extent.head, .to = extent.stop })) return true;
    return based + span.printed_columns(
        emitter,
        .{ .from = open, .to = sequence_tail(emitter, extent.stop) },
    ) > width;
}

fn sequence_branch_owned(
    emitter: *const Emitter,
    held: *const core.Wrapped,
    bounds: struct { open: u32, operator: u32, stop: u32 },
) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.operator < bounds.open);

    if (held.wrap != .paired) return false;
    if (bounds.operator <= held.start) return false;
    if (bounds.operator >= held.close) return false;

    const shut = join.closing_of(emitter, bounds.open) orelse return false;
    if (shut != bounds.stop) return false;
    return call.operator_level(emitter, bounds.operator) == held.floor;
}

fn sequence_branch_marked(emitter: *const Emitter, mark: u32) bool {
    assert(mark < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[mark].text(emitter.source);
    if (walk.eql(text, "?")) return true;
    return walk.eql(text, ":");
}

fn sequence_branch_columns(emitter: *const Emitter, bounds: struct { mark: u32, start: u32 }) ?u32 {
    assert(bounds.mark < emitter.count);
    assert(bounds.start < emitter.count);

    const indent = emitter.options.indent_width;

    if (line.at(emitter, bounds.start)) |seat| {
        if (seat.start - 1 == bounds.mark) {
            const level = link.line_led(emitter, bounds.start) orelse return null;
            const returned = level * indent + branch_align_columns;

            assert(returned < std.math.maxInt(u32));

            return returned;
        }
    }

    const head = sequence_branch_head(emitter, bounds.mark) orelse return null;
    const level = link.line_led(emitter, head) orelse return null;
    const returned = (level + 1) * indent + lead.ternary_align_columns(emitter);

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn sequence_branch_head(emitter: *const Emitter, mark: u32) ?u32 {
    assert(mark < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    var index = emitter.wraps_owed;

    while (index > 0) {
        index -= 1;

        const held = emitter.wrapped[index];

        const kinded = switch (held.wrap) {
            .guarded, .nested, .ternary => true,
            else => false,
        };

        if (!kinded) continue;
        if (held.start >= mark) continue;
        if (mark < held.close) return held.start;
    }

    return null;
}

fn sequence_operand(emitter: *const Emitter, head: u32) ?struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.options.indent_width > 0);

    const open, const columns = sequence_operand_seat(emitter, head) orelse return null;
    return .{ open, @divFloor(columns, emitter.options.indent_width) };
}

fn sequence_operand_aligns(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.options.indent_width > 0);

    _, const columns = sequence_operand_seat(emitter, head) orelse return 0;
    const aligns = @mod(columns, emitter.options.indent_width);

    assert(aligns < emitter.options.indent_width);

    return aligns;
}

fn sequence_operand_seat(emitter: *const Emitter, head: u32) ?struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return null;

    const open = sequence_paren_before(emitter, head) orelse return null;
    const operator = emit.back_of(emitter, open) orelse return null;
    if (!span.wrapping_operator(emitter, operator)) return null;

    const held = &emitter.wrapped[wrap.run_top(emitter)];
    if (held.wrap != .argued) return null;
    if (operator <= held.start) return null;
    if (operator >= held.close) return null;
    if (call.operator_level(emitter, operator) != held.floor) return null;

    const columns = run_columns(emitter, held.start) orelse return null;
    const end = sequence_tail(emitter, held.close);
    const spread = span.spread_breaks(emitter, .{ .from = held.start, .to = held.close });
    const width = emitter.options.line_width;
    const broken = spread or
        columns + span.printed_columns(emitter, .{ .from = held.start, .to = end }) > width;
    if (!broken) return null;
    return .{ open, columns + emitter.options.indent_width };
}

fn sequence_paren_before(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = emit.back_of(emitter, head) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;
    return open;
}

fn run_columns(emitter: *const Emitter, start: u32) ?u32 {
    assert(start < emitter.count);
    assert(emitter.options.indent_width > 0);

    if (sequence_branch(emitter, start)) |branch| {
        if (line.at(emitter, start)) |seat| {
            const mark = branch[0];
            if (seat.start - 1 <= mark) return sequence_branch_columns(
                emitter,
                .{ .mark = mark, .start = start },
            );
        }
    }

    const level = link.line_led(emitter, start) orelse return null;
    assert(level * emitter.options.indent_width < std.math.maxInt(u32));

    return level * emitter.options.indent_width;
}

pub fn pattern_wide(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!pattern_shaped(emitter, pair)) return false;
    return !list.pattern_fits(emitter, pair);
}

pub fn pattern_assigned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!pattern_shaped(emitter, pair)) return false;

    const equals = emit.ahead_of(emitter, pair.close) orelse return false;
    return walk.eql(emitter.tokens[equals].text(emitter.source), "=");
}

pub fn pattern_shaped(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[pair.open].kind != .block_start) return false;
    if (emit.roled(emitter, pair.open, brace.role_type)) return false;
    if (list.pattern_nested(emitter, pair)) return false;

    if (pattern_complex(emitter, pair, false)) {
        if (!list.pattern_signed(emitter, .{ .head = pair.open, .shut = pair.close })) return false;
    }

    if (emit.ahead_of(emitter, pair.close)) |held| {
        if (walk.eql(emitter.tokens[held].text(emitter.source), "=")) return true;
    }

    const before = emit.back_of(emitter, pair.open) orelse return false;
    if (word_listed(&pattern_binders, emitter.tokens[before].text(emitter.source))) return true;

    const paren = pattern_paren(emitter, .{ .before = before, .open = pair.open }) orelse
        return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return false;

    return binding(emitter, pair.open);
}

pub fn binding(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.rest_binds) return false;
    return emit.mark_of(emitter, open) & brace.mark_bound != 0;
}

pub fn destructures(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[open].is_punctuation(.paren_open)) return false;
    return binding(emitter, open);
}

fn pattern_paren(emitter: *const Emitter, bounds: struct { before: u32, open: u32 }) ?u32 {
    assert(bounds.before < bounds.open);
    assert(bounds.open < emitter.count);

    const token = emitter.tokens[bounds.before];
    if (token.is_punctuation(.paren_open)) return bounds.before;
    if (!token.is_punctuation(.comma)) return null;
    return enclosing_open(emitter, bounds.open);
}

pub fn pattern_joined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.depth == 0) return false;

    const framed = emitter.nest[emitter.depth - 1];
    if (pattern_joined_paren(emitter, framed, position)) return true;
    if (framed.kind != .block_start) return false;
    if (framed.open < emitter.line_first) return false;

    const close = join.closing_of(emitter, framed.open) orelse return false;
    if (position > close) return false;
    return pattern_brace(emitter, .{ .close = close, .open = framed.open });
}

fn pattern_joined_paren(emitter: *const Emitter, framed: core.Frame, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth > 0);

    if (!framed.kind.eql(.{ .punctuation = .paren_open })) return false;

    const edged = ahead_is(emitter, .{ .position = framed.open, .target = position }) or
        position == framed.close;
    if (!edged) return false;
    return list.pattern_unparted(emitter, .{ .close = framed.close, .open = framed.open });
}

pub fn hole_open(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.tokens[close].kind != .block_end) return null;

    const open = emitter.brackets.open_of(close) orelse return null;

    assert(open < close);

    if (!spans_open(emitter, open)) return null;
    return open;
}

pub fn enclosing_open(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return emitter.brackets.enclosing_of(position);
}

fn word_listed(words: []const []const u8, word: []const u8) bool {
    assert(words.len > 0);
    assert(word.len <= std.math.maxInt(u32));

    for (words) |listed| {
        if (walk.eql(listed, word)) return true;
    }

    return false;
}

pub fn branched_list(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.rest_binds) return false;

    const before = join.coded_before(emitter, open) orelse return false;
    return walk.eql(emitter.tokens[before].text(emitter.source), "?");
}

pub fn pattern_brace(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!pattern_shaped(emitter, pair)) return false;
    if (pattern_commented(emitter, pair)) return false;
    return list.pattern_fits(emitter, pair);
}

fn pattern_commented(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    for (pair.open + 1..pair.close) |index| {
        const scan: u32 = @intCast(index);
        const token = emitter.tokens[scan];
        if (token.kind != .comment) continue;
        if (std.mem.startsWith(u8, token.text(emitter.source), "//")) return true;

        const before = emit.back_of(emitter, scan) orelse continue;
        if (body.parts_at(emitter, .{ .position = scan, .previous = before })) return true;
    }

    return false;
}

pub fn rested_run(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = emitter.brackets.open_of(close) orelse return false;
    var depth: u32 = 0;
    var held = open;
    var scan = open;

    assert(open < close);

    while (scan < close) {
        const ahead = emit.ahead_of(emitter, scan) orelse break;

        assert(ahead > scan);

        if (ahead >= close) break;

        scan = ahead;

        if (tmpl.templated_unit(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .comma })) held = scan;
        } else {}
    }

    const ahead = emit.ahead_of(emitter, held) orelse return false;
    const found = emit.code_onward(emitter, ahead) orelse return false;

    if (!std.mem.startsWith(u8, emitter.tokens[found].text(emitter.source), "..")) return false;
    if (!emitter.policy.rest_binds) return true;
    return binding(emitter, open);
}

pub fn operand_lined(emitter: *const Emitter) ?struct { u32, u32 } {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.line_first <= emitter.count);

    if (emitter.depth == 0) return null;

    const head = emit.ahead_of(emitter, line.frame(emitter).open) orelse return null;
    const open, const columns = sequence_operand_seat(emitter, head) orelse
        branch_operand_seat(emitter, head) orelse
        awaited.arrowed_operand_seat(emitter, head) orelse return null;
    if (open <= emitter.line_first) return null;
    return .{ open, columns };
}

fn branch_operand_seat(emitter: *const Emitter, head: u32) ?struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!split.unsourced(emitter)) return null;

    const open = sequence_paren_before(emitter, head) orelse return null;
    const mark = emit.back_of(emitter, open) orelse return null;
    if (!sequence_branch_marked(emitter, mark)) return null;

    const start = sequence_branch_head(emitter, mark) orelse return null;
    if (start < emitter.line_first) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    if (!span.spread_breaks(emitter, .{ .from = open, .to = close })) return null;

    const columns = sequence_branch_columns(emitter, .{ .mark = mark, .start = open }) orelse
        return null;
    return .{ open, columns };
}

fn sequence_arrowed_level(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = sequence_paren_before(emitter, head) orelse return null;
    if (!list.arrow_sequenced(emitter, open)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    const end = sequence_tail(emitter, close);
    const seat = line.at(emitter, open) orelse return null;
    const level = link.line_led(emitter, open) orelse return null;
    const columns = span.printed_columns(emitter, .{ .from = seat.start - 1, .to = end });
    const spread = span.spread_breaks(emitter, .{ .from = open, .to = close });
    const width = emitter.options.line_width;
    const broken = spread or level * emitter.options.indent_width + columns > width;
    if (!broken) return null;
    assert(level + 1 < std.math.maxInt(u32));

    return level + 1;
}

fn sequence_tail_logical(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) u32 {
    assert(bounds.head <= bounds.end);
    assert(bounds.end < emitter.count);

    if (sequence_linked(emitter, bounds.head) != null) {
        const after = emit.ahead_of(emitter, bounds.end) orelse return bounds.end;
        return if (span.wrapping_operator(emitter, after)) after else bounds.end;
    }

    if (!sequence_logical(emitter, bounds.head)) return bounds.end;

    const close = emit.ahead_of(emitter, bounds.end) orelse return bounds.end;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return bounds.end;

    const after = emit.ahead_of(emitter, close) orelse return close;
    const token = emitter.tokens[after];
    if (token.is_punctuation(.comma)) return after;
    if (token.is_punctuation(.semicolon)) return after;
    return close;
}

fn sequence_tail(emitter: *const Emitter, stop: u32) u32 {
    assert(stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, stop) orelse return stop;
    const token = emitter.tokens[held];
    if (token.is_punctuation(.comma)) return held;
    if (token.is_punctuation(.semicolon)) return held;
    return stop;
}

fn sequence_seat(emitter: *const Emitter, head: u32) Seat {
    assert(head < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (sequence_seated(emitter, head)) |seat| return seat;

    if (sequence_led(emitter, head)) {
        if (link.line_led(emitter, head)) |level| return .{ head, level, true };
    }

    const level = lead.leveled_at(emitter, head) orelse emitter.printed;

    if (sequence_logical(emitter, head)) {
        const open = emit.back_of(emitter, head) orelse head;
        return .{ open, level + sequence_logical_step(emitter, open), false };
    }

    return .{ head, level, false };
}

fn sequence_logical_step(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const found = line.at(emitter, open) orelse return 1;

    assert(found.start > 0);

    return @intFromBool(found.start - 1 < open);
}

fn sequence_logical(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = emit.back_of(emitter, head) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const operator = emit.back_of(emitter, open) orelse return false;
    if (!span.wrapping_operator(emitter, operator)) return false;

    const run_head, _ = span.binary_run(emitter, operator) orelse return false;

    assert(run_head < operator);

    return span.binary_stated(emitter, run_head);
}

fn sequence_led(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const start, _ = join.line_lead(emitter, head) orelse return false;
    return start == head;
}

pub fn declares_valued(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.listed <= core.binder_depth_max);

    const comma = declares_comma(emitter, position) orelse return false;

    assert(comma < position);

    return declares_item(emitter, comma);
}

fn declares_comma(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.tokens[scan].kind;

        if (walk.is_close(kind)) {
            depth += 1;

            continue;
        }

        const opened = walk.is_open(kind) or spans_open(emitter, scan);

        if (opened) {
            if (depth == 0) return null;

            depth -= 1;

            continue;
        }

        if (depth > 0) continue;
        if (declares_comma_at(emitter, .{ .position = position, .scan = scan })) return scan;
        if (kind.eql(.{ .punctuation = .semicolon })) return null;
    }

    return null;
}

fn declares_comma_at(emitter: *const Emitter, bounds: struct { position: u32, scan: u32 }) bool {
    assert(bounds.scan < bounds.position);
    assert(bounds.position < emitter.count);

    if (!emitter.tokens[bounds.scan].is_punctuation(.comma)) return false;
    return emitter.brackets.angles_at(bounds.scan) <= emitter.brackets.angles_at(bounds.position);
}

pub fn opens_a_declarator(emitter: *const Emitter, comma: u32) bool {
    assert(comma < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (heritage_comma(emitter, comma)) return false;

    const name = line.coding(emitter, comma) orelse return false;
    const kind = emitter.tokens[name].kind;

    if (kind != .identifier) {
        if (!walk.is_open(kind)) return false;
    }

    const held = declarator_after(emitter, name) orelse return true;
    const token = emitter.tokens[held];
    if (token.is_punctuation(.assign)) return true;
    if (token.is_punctuation(.colon)) return true;
    if (token.is_punctuation(.comma)) return true;
    return token.is_punctuation(.semicolon);
}

fn declarator_after(emitter: *const Emitter, name: u32) ?u32 {
    assert(name < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[name].kind == .identifier) return emit.ahead_of(emitter, name);

    assert(walk.is_open(emitter.tokens[name].kind));

    const close = join.closing_of(emitter, name) orelse return null;

    assert(close > name);

    return emit.ahead_of(emitter, close);
}

fn heritage_comma(emitter: *const Emitter, comma: u32) bool {
    assert(comma < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = comma;

    for (0..core.define_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];

        assert(held < scan);

        if (walk.is_close(token.kind)) {
            scan = emitter.brackets.open_of(held) orelse return false;

            continue;
        }

        if (walk.is_open(token.kind)) return false;
        if (token.is_punctuation(.semicolon)) return false;
        if (token.is_punctuation(.assign)) return false;

        if (walk.eql(token.text(emitter.source), "implements")) {
            return !line.word_named(emitter, held);
        }

        scan = held;
    }

    return false;
}

pub fn sequence_grouped(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.depth == 0) return false;
    return sequence_paren(emitter, emitter.nest[emitter.depth - 1].open);
}

fn sequence_paren(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (core.memo_flag(emitter, .sequence_paren, open)) |answer| return answer;

    const held = sequence_paren_scanned(emitter, open);

    core.memo_store_flag(emitter, .sequence_paren, open, held);

    return held;
}

fn sequence_paren_scanned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, open)) return false;
    if (sequence_signed(emitter, open)) return false;

    if (join.closing_of(emitter, open)) |close| {
        if (sequence_arrowed(emitter, close)) return false;
    }

    const before = comment.back(emitter, open) orelse return true;
    const token = emitter.tokens[before];
    const text = token.text(emitter.source);
    if (token.kind == .block_start) return true;
    if (token.kind == .block_end) return sole.listed_ended(emitter, before);
    if (sequence_assigned(emitter, before)) return true;
    if (walk.eql(text, "?")) return !tern.optional(emitter, before);
    if (word_listed(&sequence_heads, text)) return true;
    if (walk.eql(text, ">")) return sequence_cast(emitter, .{ .angle = before, .open = open });

    if (walk.eql(text, "*")) {
        if (comment.back(emitter, before)) |prior| {
            if (walk.eql(emitter.tokens[prior].text(emitter.source), "yield")) return true;
        }
    }

    if (word_listed(&sequence_keywords, text)) return !sequence_named(
        emitter,
        .{ .open = open, .word = before },
    );
    return sequence_iterated(emitter, open);
}

fn sequence_cast(emitter: *const Emitter, bounds: struct { angle: u32, open: u32 }) bool {
    assert(bounds.angle < bounds.open);
    assert(bounds.open < emitter.count);

    if (wrap.cast_open(emitter, bounds.angle) == null) return false;
    return wrap.cast_paren(emitter, bounds.open);
}

fn sequence_named(emitter: *const Emitter, bounds: struct { open: u32, word: u32 }) bool {
    assert(bounds.word < bounds.open);
    assert(bounds.open < emitter.count);

    if (list.member_worded(emitter, bounds.word)) return true;

    const close = join.closing_of(emitter, bounds.open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;

    return emitter.tokens[after].kind == .block_start;
}

fn sequence_signed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (core.memo_flag(emitter, .sequence_signed, open)) |answer| return answer;

    const held = sequence_signed_scanned(emitter, open);

    core.memo_store_flag(emitter, .sequence_signed, open, held);

    return held;
}

fn sequence_signed_scanned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const close = join.closing_of(emitter, open) orelse return false;
    const held = emit.ahead_of(emitter, close) orelse return false;

    assert(held > close);

    if (!emitter.tokens[held].is_punctuation(.colon)) return false;
    if (emit.labels_case(emitter, held)) return false;

    const stop = enclosing_open(emitter, open) orelse 0;
    return !tern.ternary_within(emitter, .{ .colon = held, .stop = stop });
}

fn sequence_iterated(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const held = emit.back_of(emitter, open) orelse return false;
    if (!line.word_is(emitter, held, &iterate_words)) return false;

    const outer = enclosing_open(emitter, open) orelse return false;
    if (!list.headed_loop(emitter, outer)) return false;

    const close = join.closing_of(emitter, outer) orelse return false;
    const shut = join.closing_of(emitter, open) orelse return false;
    const after = emit.ahead_of(emitter, shut) orelse return false;

    return after == close;
}

fn sequence_iterated_parted(emitter: *const Emitter, extent: core.Extent) ?bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    const open = emit.back_of(emitter, extent.head) orelse return null;
    const shut = join.closing_of(emitter, open) orelse return null;
    if (shut != extent.stop) return null;
    if (!sequence_iterated(emitter, open)) return null;
    if (span.spread_breaks(emitter, .{ .from = extent.head, .to = extent.stop })) return true;

    const outer = enclosing_open(emitter, open) orelse return null;
    const close = join.closing_of(emitter, outer) orelse return null;
    const seat = line.at(emitter, outer) orelse return null;
    const level = link.line_led(emitter, outer) orelse return null;
    const columns = span.printed_columns(emitter, .{ .from = seat.start - 1, .to = close });

    return level * emitter.options.indent_width + columns > emitter.options.line_width;
}

pub fn sequence_wrapped(emitter: *const Emitter) bool {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const held = emitter.wrapped[wrap.run_top(emitter)];
    if (held.wrap != .parens) return false;
    return held.depth == emitter.depth;
}

pub fn numeric_lookup(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[pair.open].is_punctuation(.bracket_open)) return false;
    assert(pair.close < emitter.count);

    const held = emit.ahead_of(emitter, pair.open) orelse return false;
    if (emitter.tokens[held].kind != .number) return false;
    return ahead_is(emitter, .{ .position = held, .target = pair.close });
}

fn slight_computed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.options.indent_width > 0);

    if (!split.unsourced(emitter)) return false;
    if (!emitter.tokens[close].is_punctuation(.bracket_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    if (close - open > 2 * emitter.options.indent_width) return false;

    const columns = span.printed_columns(emitter, .{ .from = open, .to = close });
    return columns < emitter.options.indent_width + 3;
}

pub fn slight_key(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const found = comment.back(emitter, position) orelse return false;
    const questioned = walk.eql(emitter.tokens[found].text(emitter.source), "?");
    const word = if (questioned) comment.back(emitter, found) else found;
    const held = word orelse return false;
    const width: u32 = @intFromBool(questioned);
    const token = emitter.tokens[held];

    switch (token.kind) {
        .identifier, .keyword, .number, .string => {},
        else => return !questioned and slight_computed(emitter, held),
    }

    const quoted: u32 = @as(u32, @intFromBool(key.unquoting(emitter, held) != null)) * 2;
    return width + token.length - quoted < emitter.options.indent_width + 3;
}

fn trails(emitter: *const Emitter, bounds: struct { end: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.end <= emitter.count);

    var ahead = emit.ahead_of(emitter, bounds.position) orelse return true;

    if (emitter.tokens[ahead].kind == .comment) {
        ahead = emit.ahead_of(emitter, ahead) orelse return true;
    }

    if (ahead >= bounds.end) return true;

    const token = emitter.tokens[ahead];
    const separated = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
    if (!separated) return false;

    const after = emit.ahead_of(emitter, ahead) orelse return true;
    return after >= bounds.end;
}

fn ahead_is(emitter: *const Emitter, bounds: struct { position: u32, target: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const ahead = emit.ahead_of(emitter, bounds.position) orelse return false;
    return ahead == bounds.target;
}

pub fn lone_value(emitter: *const Emitter, bounds: struct { end: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.end <= emitter.count);

    const held = lone_head(emitter, bounds.position) orelse return false;
    if (held >= bounds.end) return false;

    const text = emitter.tokens[held].text(emitter.source);
    const token = emitter.tokens[held];
    const literal = word_listed(&lone_literals, text);
    const tagged = lone_value_tagged(emitter, held);

    const shaped = literal or tagged != null or token.kind == .number or
        (token.kind == .string and std.mem.startsWith(u8, text, "`"));

    if (!shaped) return false;

    const whole = tmpl.template_whole(emitter, held);
    const plain = token.kind == .number or token.kind == .string;
    const bodied = if (plain) null else own.bodied_of(emitter, held);
    const close = whole orelse tagged orelse bodied;

    return trails(emitter, .{ .end = bounds.end, .position = close orelse held });
}

fn lone_head(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var prior = position;
    var held = emit.ahead_of(emitter, position) orelse return null;

    for (0..emitter.count) |_| {
        const token = emitter.tokens[held];
        if (token.kind != .comment) return held;
        if (!std.mem.startsWith(u8, token.text(emitter.source), "/*")) return null;
        if (body.parts_at(emitter, .{ .position = held, .previous = prior })) return null;

        prior = held;
        held = emit.ahead_of(emitter, held) orelse return null;

        if (body.parts_at(emitter, .{ .position = held, .previous = prior })) return null;
    }

    return null;
}

pub fn lone_value_tagged(emitter: *const Emitter, held: u32) ?u32 {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[held];
    const named = token.kind == .identifier or walk.eql(token.text(emitter.source), "this");
    if (!named) return null;

    var scan = held;

    for (0..tag_link_max) |_| {
        const after = emit.ahead_of(emitter, scan) orelse return null;

        assert(after > scan);

        if (tmpl.template_whole(emitter, after)) |end| return end;

        scan = tag_link_end(emitter, after) orelse return null;
    }

    return null;
}

fn tag_link_end(emitter: *const Emitter, link_at: u32) ?u32 {
    assert(link_at < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emit.is_dot(emitter, link_at)) {
        const name = emit.ahead_of(emitter, link_at) orelse return null;
        const kind = emitter.tokens[name].kind;
        const worded = kind == .identifier or kind == .keyword;

        return if (worded) name else null;
    }

    if (join.angle_generic(emitter, link_at)) return join.angle_close(emitter, link_at);

    const token = emitter.tokens[link_at];
    const bracketed = token.is_punctuation(.paren_open) or token.is_punctuation(.bracket_open);

    if (!bracketed) return null;
    return emitter.brackets.close_of(link_at);
}

pub fn paired_binary(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = emit.ahead_of(emitter, colon) orelse return false;

    assert(head > colon);

    return own.value_wrap(emitter, head) != null;
}

pub fn paired_sequence(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = emit.ahead_of(emitter, colon) orelse return false;

    assert(head > colon);

    return sequence_spread(emitter, head);
}

pub fn paired_fluid(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = emit.ahead_of(emitter, colon) orelse return false;
    const wrapped = own.value_wrap(emitter, head) orelse return false;
    if (wrapped[1] != .argued) return false;
    return call.binary_fluid(emitter, .{ .head = head, .stop = wrapped[0] });
}

pub fn value_cast_word(emitter: *const Emitter, bounds: struct { bound: u32, position: u32 }) ?u32 {
    assert(bounds.position < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(bounds.bound <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.position + 1;

    while (scan < bounds.bound) {
        if (tmpl.template_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const opened = walk.is_open(kind) or kind == .block_start;
        const closed = walk.is_close(kind) or kind == .block_end;

        if (opened) {
            depth += 1;
        } else if (closed) {
            depth -|= 1;
        } else if (depth == 0) {
            if (emitter.brackets.angles_at(scan) == 0) {
                const text = emitter.tokens[scan].text(emitter.source);
                if (word_listed(&cast_words, text)) return scan;
                if (value_cast_halts(emitter, scan)) return null;
            }
        } else {}

        scan += 1;
    }

    return null;
}

fn value_cast_halts(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[scan].text(emitter.source);

    if (word_listed(&cast_halts, text)) {
        if (!tern.optional(emitter, scan)) return true;
    }

    return span.wrapping_operator(emitter, scan);
}

pub fn cast_stops(emitter: *const Emitter, bounds: struct { scan: u32, word: u32 }) bool {
    assert(bounds.word < emitter.count);
    assert(bounds.scan < emitter.count);

    if (bounds.scan == bounds.word) {
        if (unite.cast_union_at(emitter, bounds.word)) return true;
    }

    if (cast_angled(emitter, bounds.scan)) return true;
    return cast_signed(emitter, bounds.scan);
}

pub fn lined_tag(emitter: *const Emitter, bounds: struct { position: u32, scan: u32 }) ?u32 {
    assert(bounds.position < emitter.count);
    assert(bounds.scan < emitter.count);

    const end = tmpl.template_whole(emitter, bounds.scan) orelse return null;
    if (!tmpl.template_lined(emitter, .{ .end = end, .open = bounds.scan })) return null;

    const held = emit.back_of(emitter, bounds.scan) orelse return null;

    assert(held < bounds.scan);

    if (held <= bounds.position) return null;
    if (emitter.tokens[held].kind != .identifier) return null;
    return held;
}

fn cast_angled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return false;

    const ends = join.angle_close(emitter, open) orelse return false;
    const head = emit.ahead_of(emitter, open) orelse return false;
    if (head >= ends) return false;
    return !join.angle_hugged(emitter, .{ .close = ends, .head = head });
}

fn cast_signed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (token.is_punctuation(.paren_open)) return cast_signed_paren(emitter, position);
    if (!walk.eql(token.text(emitter.source), "=>")) return false;

    var head = emit.ahead_of(emitter, position) orelse return false;

    if (walk.eql(emitter.tokens[head].text(emitter.source), "|")) {
        head = emit.ahead_of(emitter, head) orelse return false;
    }

    if (span.union_of(emitter, head) != null) return true;
    return unite.union_cast_headed(emitter, head);
}

fn cast_signed_paren(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].is_punctuation(.paren_open));

    const closing = join.closing_of(emitter, position);
    const ahead = emit.ahead_of(emitter, position);
    if (closing == null) return ahead != null;
    if (ahead == null) return true;
    return closing.? != ahead.?;
}

pub fn declares_headed_item(emitter: *const Emitter, comma: u32) bool {
    assert(comma < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.declare_lines) return false;
    if (!declares_headed(emitter)) return false;
    if (!comment.header_clauses(emitter, line.frame(emitter).open)) return false;
    if (!opens_a_declarator(emitter, comma)) return false;

    const head = edge.statement_head(emitter, comma) orelse return false;
    return binder_of(emitter, head) != null;
}

pub fn declares_later(emitter: *const Emitter, name: u32) bool {
    assert(name < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const comma = emit.back_of(emitter, name) orelse return false;

    assert(comma < name);

    if (!emitter.tokens[comma].is_punctuation(.comma)) return false;

    const declared = declares_comma(emitter, name) orelse return false;
    if (declared != comma) return false;
    if (!emitter.policy.declare_lines) return false;
    if (!line.statement_level(emitter)) return false;

    const found = edge.statement_head(emitter, comma) orelse return false;
    const head = if (emitter.tokens[found].kind == .comment) line.coding(emitter, found) else found;
    const coded = head orelse return false;
    if (binder_of(emitter, coded) == null) return false;
    return opens_a_declarator(emitter, comma);
}

pub fn sequence_wrapped_item(emitter: *const Emitter, prior: u32) bool {
    assert(prior < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.sequence_lines) return false;
    if (!sequence_wrapped(emitter)) return false;

    const close = emitter.wrapped[wrap.run_top(emitter)].close;
    const head = edge.statement_head(emitter, prior) orelse prior;
    const stop = @min(close, emitter.count -| 1);
    var depth: u32 = 0;
    var scan = head;

    while (scan <= stop) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opened = walk.is_open(kind) or spans_open(emitter, scan);

        if (opened) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (sequence_comma_flat(emitter, scan)) return true;
        } else {}
    }

    return false;
}

fn sequence_comma_flat(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[scan].is_punctuation(.comma)) return false;
    if (emitter.brackets.angles_at(scan) != 0) return false;
    return !heritage_comma(emitter, scan);
}

pub fn pattern_complex(emitter: *const Emitter, pair: core.Pair, defaults: bool) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var named = false;
    var properties: u32 = 1;
    var scan = pair.open + 1;

    if (ahead_is(emitter, .{ .position = pair.open, .target = pair.close })) return false;

    while (scan < pair.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opened = bracket_opens(emitter, scan);
        const closed = walk.is_close(kind) or kind == .block_end;

        if (opened) {
            depth += 1;
        } else if (closed) {
            depth -|= 1;
        } else if (depth == 0) {
            if (emitter.tokens[scan].is_punctuation(.comma)) {
                properties += @intFromBool(
                    !ahead_is(emitter, .{ .position = scan, .target = pair.close }),
                );
            } else if (pattern_named(emitter, scan, defaults)) {
                named = true;
            } else {}
        } else {}
    }

    if (!named) return false;
    return properties > 2;
}

fn pattern_named(emitter: *const Emitter, scan: u32, defaults: bool) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    if (token.is_punctuation(.colon)) return true;
    if (!defaults) return false;
    return walk.eql(token.text(emitter.source), "=");
}

pub fn comment_stripped(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(emitter.count == emitter.tokens.len);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(extent.head < emitter.count);
    assert(extent.stop <= emitter.count);

    var end = extent.stop;

    while (end > extent.head) {
        const token = emitter.tokens[end];
        if (token.kind != .comment) break;
        if (!std.mem.startsWith(u8, token.text(emitter.source), "//")) break;

        const before = emit.back_of(emitter, end) orelse break;

        assert(before < end);

        if (before < extent.head) break;

        end = before;
    }

    assert(end <= extent.stop);

    return end;
}

pub fn sequence_seated_run(emitter: *const Emitter, bounds: struct { head: u32, open: u32 }) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.head < emitter.count);

    const before = emit.back_of(emitter, bounds.head) orelse return false;
    if (before != bounds.open) return false;
    if (!sequence_spread(emitter, bounds.open)) return false;
    if (list.arrow_sequenced(emitter, bounds.open)) return false;

    const held = emit.back_of(emitter, bounds.open) orelse return true;
    return !line.word_is(emitter, held, &jump_values);
}

fn sequence_linked(emitter: *const Emitter, head: u32) ?Seat {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!split.unsourced(emitter)) return null;

    const open = sequence_paren_before(emitter, head) orelse return null;
    const operator = emit.back_of(emitter, open) orelse return null;
    if (!span.wrapping_operator(emitter, operator)) return null;

    if (emitter.wraps_owed == 0) {
        const level = link.line_led(emitter, open) orelse return null;
        return .{ open, level, true };
    }

    const held = &emitter.wrapped[emitter.wraps_owed - 1];
    if (held.wrap != .valued) return null;
    if (operator <= held.start) return null;
    if (operator >= held.close) return null;
    if (call.operator_level(emitter, operator) != held.floor) return null;
    if (link.line_led(emitter, open) != emitter.printed) return null;

    const level = emitter.printed + 1;
    const end = sequence_tail(emitter, held.close);
    const columns = span.printed_columns(emitter, .{ .from = held.start + 1, .to = end });
    const width = emitter.options.line_width;
    if (level * emitter.options.indent_width + columns <= width) return null;

    return .{ open, level, true };
}

pub fn sequence_seated(emitter: *const Emitter, head: u32) ?Seat {
    assert(head < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (sequence_owed(emitter, head)) |open| {
        return .{ open, sequence_owed_level(emitter, open), false };
    }

    if (sequence_linked(emitter, head)) |seat| return seat;

    if (sequence_operand(emitter, head)) |operand| return .{ operand[0], operand[1], true };
    if (sequence_arrowed_level(emitter, head)) |level| return .{ head, level, true };

    const before, const level = sequence_branch(emitter, head) orelse return null;
    if (sequence_branch_led(emitter, before)) |led| return .{ before, led, true };
    return .{ before, level, false };
}

fn sequence_branch_led(emitter: *const Emitter, mark: u32) ?u32 {
    assert(mark < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (line.at(emitter, mark)) |seat| {
        if (seat.start - 1 == mark) return link.line_led(emitter, mark);
    }

    const head = tern.ternary_test(emitter, mark);
    const seat = line.at(emitter, head) orelse return null;
    var nested: u32 = 0;

    for (0..emitter.wraps_owed) |index| {
        if (sequence_branch_nests(
            emitter,
            .{ .index = @intCast(index), .mark = mark, .start = seat.start },
        )) nested += 1;
    }

    const level = link.line_led(emitter, head) orelse return null;
    const returned = level + @max(nested, 1);

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn sequence_branch_nests(
    emitter: *const Emitter,
    bounds: struct { index: u32, mark: u32, start: u32 },
) bool {
    assert(bounds.index < emitter.wraps_owed);
    assert(bounds.mark < emitter.count);
    assert(bounds.start < emitter.count);

    const held = &emitter.wrapped[bounds.index];

    const kinded = switch (held.wrap) {
        .guarded, .nested, .ternary, .parens => true,
        else => false,
    };

    if (!kinded) return false;
    if (held.start + 1 < bounds.start) return false;
    if (held.start > bounds.mark) return false;
    return bounds.mark <= held.close;
}

fn sequence_branch_aligns(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (sequence_owed(emitter, head) != null) return 0;
    if (sequence_arrowed_level(emitter, head) != null) return 0;
    if (sequence_operand(emitter, head) != null) return sequence_operand_aligns(emitter, head);

    const outside = lead.ternary_align_columns(emitter);
    const mark, _ = sequence_branch(emitter, head) orelse return outside;

    return lead.ternary_align_outside(emitter, mark);
}

fn sequence_branch(emitter: *const Emitter, head: u32) ?struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = head;

    for (0..sequence_branch_max) |_| {
        const before = emit.back_of(emitter, scan) orelse return null;

        assert(before < scan);

        if (sequence_branch_mark(emitter, before)) return .{ before, emitter.printed + 1 };
        if (!emitter.tokens[before].is_punctuation(.paren_open)) return null;

        scan = before;
    }

    return null;
}

fn sequence_branch_mark(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[before].text(emitter.source);
    if (walk.eql(text, "?")) return !tern.optional(emitter, before);
    if (!walk.eql(text, ":")) return false;
    if (split.armed(emitter, before)) return false;
    return !body.returned(emitter, before);
}

fn sequence_owed_level(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.owed > 0);

    return lead.leveled_at(emitter, open) orelse emitter.printed + emitter.owed;
}

fn sequence_owed(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.owed == 0) return null;

    const open = sequence_paren_before(emitter, head) orelse return null;
    const held = emit.back_of(emitter, open) orelse return null;
    if (!sequence_assigned(emitter, held)) return null;
    return open;
}

fn sequence_end(emitter: *const Emitter, comma: u32) ?u32 {
    assert(comma < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;

    for (comma..comma + core.define_scan_max) |index| {
        const scan: u32 = @intCast(index);
        if (scan >= emitter.count) return null;

        const kind = emitter.tokens[scan].kind;
        const opened = walk.is_open(kind) or spans_open(emitter, scan);

        if (opened) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) {
                assert(scan <= emitter.count);

                return scan;
            }

            depth -= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .semicolon })) {
                assert(scan <= emitter.count);

                return scan;
            }
        } else {}
    }

    return null;
}

fn binder_of(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    for (head..head + binder_lead_max) |index| {
        const scan: u32 = @intCast(index);
        if (scan >= emitter.count) return null;

        if (line.word_is(emitter, scan, emitter.policy.binder_words)) {
            assert(scan <= emitter.count);

            return scan;
        }

        if (emitter.tokens[scan].kind != .keyword) return null;
    }

    return null;
}

pub fn declares_a_value(emitter: *const Emitter, binder: u32) bool {
    assert(binder < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;

    for (binder + 1..binder + 1 + core.define_scan_max) |index| {
        const scan: u32 = @intCast(index);
        if (scan >= emitter.count) return false;

        const kind = emitter.tokens[scan].kind;
        const opened = spans_open(emitter, scan) or walk.is_open(kind);

        if (opened) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .semicolon })) return false;
            if (kind.eql(.{ .punctuation = .assign })) return true;
        } else {}
    }

    return false;
}

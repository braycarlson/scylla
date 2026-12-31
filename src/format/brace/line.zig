const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../../syntax.zig").Token;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const clause = @import("clause.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const curry = @import("curry.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const hug = @import("hug.zig");
const ir = @import("../ir.zig");
const items = @import("items.zig");
const join = @import("join.zig");
const jsx = @import("jsx.zig");
const levels = @import("level.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const merge = @import("merge.zig");
const own = @import("own.zig");
const print = @import("../print.zig");
const returns = @import("returns.zig");
const sole = @import("sole.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const targets = @import("targets.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const Emitter = core.Emitter;

const group_name_follows: []const []const u8 = &.{
    "!",
    ")",
    ",",
    ".",
    ":",
    ";",
    "=",
    "=>",
    "?",
    "?.",
    "]",
    "}",
};

const nonnull_prefixes: []const []const u8 = &.{ "await", "of", "yield" };
const nonnull_run_max: u32 = 8;
const type_group_words: []const []const u8 = &.{ "asserts", "unique" };

pub fn newline(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    try comment.else_comments(emitter, position);

    const moved = emit.comment_opening(emitter, position) orelse
        comment.dotted(emitter, position);

    if (moved) |held| {
        emitter.comment_moved = .{ .open = position, .comment = held };

        try emitter.document.push(.space);
        try emit.push_verbatim(emitter, held, emit.written(emitter, held));
    }

    try assign_closed(emitter);

    const edged = emitter.policy.brace_parts and split.edges(emitter, position);
    const blank_lines = if (edged) 0 else newline_blanks(emitter, position);

    emitter.line_start = true;
    emitter.suppress_space = false;

    try emitter.document.push(.hard_line);
    try emitter.document.push(.{ .blank_line = blank_lines });
}

fn newline_blanks(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const blank_count = @min(blanks(emitter, position), 1);
    return @max(blank_count, 0);
}

fn blanks(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    const prior = emitter.previous orelse return 0;

    assert(prior < emitter.count);

    if (emit.mark_of(emitter, position) & brace.mark_packed != 0) return 0;

    if (blanks_dropped(emitter, .{ .position = position, .prior = prior })) return 0;

    const held = emitter.tokens[prior].kind;
    const kind = emitter.tokens[position].kind;
    const opened = held == .block_start and !moduled(emitter, prior, core.module_words);
    const closed = kind == .block_end and !blanks_foreign(emitter, position);
    const bracket_opened = walk.is_open(held) and held != .block_start;
    const bracket_closed = walk.is_close(kind) and kind != .block_end;
    const edged = opened or closed or bracket_opened or bracket_closed;
    if (edged) return 0;

    const from = emitter.tokens[comment.written_last(emitter, prior)].end();
    const to = emitter.tokens[position].offset;

    if (emitter.voided > from) {
        const after = body.parted_by(emitter, .{ .from = emitter.voided, .to = to });
        const returned = @max(emitter.voided_breaks, after) -| 1;

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    if (blanks_guarded(emitter, prior)) |guard| {
        const before =
            body.parted_by(emitter, .{ .from = guard, .to = emitter.tokens[prior].offset }) -| 1;
        const after = body.parted_by(emitter, .{ .from = from, .to = to }) -| 1;

        return @max(before, after);
    }

    const returned = body.parted_by(emitter, .{ .from = from, .to = to }) -| 1;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn blanks_guarded(emitter: *const Emitter, prior: u32) ?u32 {
    assert(prior < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.empty_semis) return null;
    if (!emitter.tokens[prior].is_punctuation(.semicolon)) return null;

    const before = emit.back_of(emitter, prior) orelse return null;

    assert(before < prior);

    if (!body.parts_at(emitter, .{ .position = prior, .previous = before })) return null;
    return emitter.tokens[before].end();
}

fn blanks_dropped(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (wide.inner_blank(emitter, step)) return true;
    if (comment.dangling_blank(
        emitter,
        .{ .position = step.position, .previous = step.prior },
    )) return true;

    const headed = comment.trailed_code(emitter, step.prior);

    if (split.arms(emitter, headed)) return !split.arm_ahead(emitter, step.position);
    if (bind.declares_item(emitter, headed)) return true;
    if (comment.operator_blanked(emitter)) return true;
    return tern.ternary_blank(emitter, step.position);
}

fn blanks_foreign(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .block_end);

    const open = emit.opened(emitter, position) orelse return false;

    assert(open < position);

    return moduled(emitter, open, core.foreign_words);
}

fn moduled(emitter: *const Emitter, open: u32, words: []const []const u8) bool {
    assert(open < emitter.count);
    assert(words.len > 0);

    var scan = open;

    for (0..core.type_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];
        const kind = token.kind;

        const stops = walk.is_close(kind) or kind == .block_start or
            token.is_punctuation(.semicolon);

        assert(held < scan);

        if (stops) return false;
        if (word_in(token.text(emitter.source), words)) return true;

        scan = held;
    }

    return false;
}

pub fn dedents(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const token = emitter.tokens[position];
    if (walk.is_close(token.kind)) return true;

    if (token.kind == .comment) return dedents_comment(emitter, position);
    return word_in(token.text(emitter.source), &.{});
}

fn dedents_comment(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    const ahead = emitter.brackets.code_after(position) orelse return false;

    assert(ahead > position);

    const worded = word_in(emitter.tokens[ahead].text(emitter.source), &.{});

    if (worded) {
        return column_of(emitter, position) == column_of(emitter, ahead);
    }

    return false;
}

pub fn column_of(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    const offset = emitter.tokens[position].offset;
    var start = offset;

    while (start > 0) : (start -= 1) {
        if (emitter.source[start - 1] == '\n') break;
    }

    assert(start <= offset);
    assert(offset <= emitter.source.len);

    return offset - start;
}

fn continued_by(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const run_end = punctuated_run(emitter, position);
    const bytes = emitter.source[emitter.tokens[position].offset..emitter.tokens[run_end].end()];

    assert(run_end >= position);

    if (!word_in(bytes, emitter.policy.continue_words)) return false;

    const ahead = emit.ahead_of(emitter, run_end) orelse return false;
    if (emitter.tokens[run_end].end() < emitter.tokens[ahead].offset) return true;
    return false;
}

fn punctuated_run(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    var scan = position;

    while (scan + 1 < emitter.count) : (scan += 1) {
        const held = emitter.tokens[scan];
        const ahead = emitter.tokens[scan + 1];
        if (held.end() != ahead.offset) break;
        if (ahead.kind != .punctuation) break;
    }

    assert(scan >= position);
    assert(scan < emitter.count);

    return scan;
}

pub fn carries_on(emitter: *const Emitter) bool {
    assert(emitter.line_first <= emitter.count);

    var scan = emitter.line_first;

    while (scan > 0) {
        scan -= 1;

        const token = emitter.tokens[scan];
        if (token.length == 0) continue;
        if (token.kind == .comment) continue;
        if (token.kind == .newline) return false;
        if (walk.is_open(token.kind)) return false;
        return !is_separator(token.kind);
    }

    return false;
}

pub fn level_at(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.lined < core.line_level_max);

    const found = at(emitter, position) orelse return null;
    return found.level;
}

pub fn at(emitter: *const Emitter, position: u32) ?core.Line {
    assert(position < emitter.count);
    assert(emitter.lined < core.line_level_max);

    var index = emitter.lined;

    for (0..core.line_level_max) |_| {
        index = if (index == 0) core.line_level_max - 1 else index - 1;

        const held = emitter.lines[index];

        assert(held.start <= emitter.count);

        if (held.start == 0) return null;
        if (held.start - 1 <= position) return held;
    }

    return null;
}

fn heads_a_body(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (emitter.policy.header_words.len == 0) return false;
    if (emitter.tokens[step.position].kind == .block_start) return false;
    if (!emitter.tokens[step.prior].is_punctuation(.paren_close)) return false;
    if (!emitter.closed.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (emitter.closed.open == 0) return false;

    const word = emitter.closed.open - 1;
    if (header_word(emitter, word)) return true;
    return loop_awaited(emitter, word) != null;
}

pub fn loop_awaited(emitter: *const Emitter, word: u32) ?u32 {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[word].text(emitter.source), "await")) return null;

    const head = emit.back_of(emitter, word) orelse return null;

    assert(head < word);

    if (!walk.eql(emitter.tokens[head].text(emitter.source), "for")) return null;
    return head;
}

fn nested_already(emitter: *const Emitter, prior: u32) bool {
    assert(prior < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var depth = emitter.depth;

    while (depth > 0) : (depth -= 1) {
        const held = emitter.nest[depth - 1];
        if (!held.indents) continue;
        if (body.parts(emitter, held.open)) return false;
        if (held.parted) return false;
        if (held.open < emitter.line_before) return false;

        const from = emitter.tokens[held.open].end();
        return body.parted_by(emitter, .{ .from = from, .to = emitter.tokens[prior].end() }) == 0;
    }

    return false;
}

fn clause_holds(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.claused_body) return false;
    if (emitter.depth > emitter.claused_depth) return true;

    if (emitter.policy.chain_simples) {
        if (emit.case_held(emitter, position)) return true;
    }

    const kind = emitter.tokens[position].kind;
    if (walk.is_close(kind)) return false;
    if (kind == .block_start) return false;

    return !kind.eql(.{ .punctuation = .semicolon });
}

pub fn arming(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!word_is(emitter, position, emitter.policy.clause_words)) return false;
    if (keying(emitter)) return false;
    if (claused_member(emitter, position)) return false;
    if (!emitter.policy.chain_simples) return true;
    return own.switch_framed(emitter, position);
}

fn claused_member(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emit.ahead_of(emitter, position)) |held| {
        if (walk.eql(emitter.tokens[held].text(emitter.source), "?")) return true;
    }

    if (emitter.depth == 0) return false;
    return span.type_framed(emitter, frame(emitter).open);
}

pub fn keying(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    const held = frame(emitter);

    if (emitter.depth == 0) assert(held.kind == .block_start);

    if (held.kind != .block_start) return false;
    return held.lists;
}

pub fn clauses(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (opens_a_clause(emitter, position)) return true;
    if (!emitter.claused) return false;
    return clause_holds(emitter, position);
}

pub fn opens_a_clause(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (arming(emitter, position)) return true;
    if (emitter.claused) return false;

    const held = coded(emitter) orelse return false;

    assert(held < emitter.count);

    if (!word_is(emitter, held, emitter.policy.clause_words)) return false;
    return !default_exported(emitter, held);
}

fn default_exported(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);

    if (!walk.eql(emitter.tokens[word].text(emitter.source), "default")) return false;

    const before = emit.back_of(emitter, word) orelse return false;
    return walk.eql(emitter.tokens[before].text(emitter.source), "export");
}

pub fn chains(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.policy.brace_continues) return false;
    if (link.lookup_head(emitter, position)) return true;
    if (!link.chain_linked(emitter, position)) return false;

    const prior = coded(emitter) orelse return false;
    const name = coding(emitter, position) orelse return false;

    assert(name > position);

    switch (emitter.tokens[name].kind) {
        .identifier, .keyword, .number => {},
        else => return false,
    }

    const held = emitter.tokens[prior].kind;
    if (walk.is_open(held)) return false;
    return !is_separator(held);
}

pub fn continues(emitter: *const Emitter, position: u32, deep: bool) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const flushed = emit.mark_of(emitter, position) & brace.mark_flush != 0;

    if (flushed) {
        if (!emitter.policy.chain_simples) return false;
    }

    if (split.valued_source(emitter, position)) return true;
    if (!emitter.policy.brace_continues) return false;
    if (arming(emitter, position)) return false;

    const kind = emitter.tokens[position].kind;

    if (emitter.claused) {
        const bodied = emitter.depth > emitter.claused_depth and
            frame(emitter).kind == .block_start;

        if (!bodied) {
            if (emitter.depth != emitter.claused_depth) return false;
            return clause_holds(emitter, position);
        }
    }

    if (flushed) return false;

    const prior = coded(emitter) orelse return false;

    if (walk.is_close(kind)) return false;

    return continues_after(emitter, .{ .position = position, .prior = prior }, deep);
}

fn continues_after(emitter: *const Emitter, step: core.Prior, deep: bool) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (unite.class_decorated(emitter, .{ .position = step.position, .previous = step.prior })) {
        if (!walk.eql(emitter.tokens[step.prior].text(emitter.source), "=")) return false;
    }

    if (chains(emitter, step.position)) return true;

    if (continued_by(emitter, step.position)) return true;
    if (heads_a_body(emitter, step)) return true;
    if (continues_parted(emitter, step)) return true;
    if (items.item_typed_at(emitter, step.prior)) return true;
    if (items.item_patterned_at(emitter, step.prior)) return true;

    if (deep) {
        if (nested_already(emitter, step.prior)) return false;
    }

    const held = emitter.tokens[step.prior].kind;
    if (walk.is_open(held)) return false;
    if (walk.is_close(held)) return false;
    if (held == .comment) return false;

    if (held.eql(.{ .punctuation = .comma })) {
        if (!emitter.policy.comma_continues) return false;
        return statement_level(emitter);
    }

    if (is_separator(held)) return false;
    if (held.eql(.{ .punctuation = .colon })) return emitter.policy.colon_continues;

    if (comment.cast_commented(emitter, step.prior)) return true;

    return !emit.operand_at(emitter, step.prior);
}

fn continues_parted(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    const from = emitter.tokens[step.prior].end();
    if (body.parted_by(
        emitter,
        .{ .from = from, .to = emitter.tokens[step.position].offset },
    ) != 0) return false;
    if (clause.parted(emitter, .{ .position = step.position, .previous = step.prior })) return true;
    return bind.declare_broken(emitter, step);
}

pub fn worded_head(emitter: *const Emitter, open: u32, words: []const []const u8) bool {
    assert(open < emitter.count);
    assert(words.len <= std.math.maxInt(u32));

    const head = head_word(emitter, open, words);

    if (head) |held| assert(held < open);

    return head != null;
}

pub fn header_word(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!word_is(emitter, position, emitter.policy.header_words)) return false;
    if (!word_is(emitter, position, &.{"with"})) return true;

    const after = emit.ahead_of(emitter, position) orelse return false;
    return emitter.tokens[after].is_punctuation(.paren_open);
}

pub fn head_word(emitter: *const Emitter, open: u32, words: []const []const u8) ?u32 {
    assert(open < emitter.count);
    assert(words.len <= std.math.maxInt(u32));

    var budget = core.type_scan_max;
    var depth: u32 = 0;
    var scan = open;

    while (budget > 0) {
        budget -= 1;

        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;
        const closes = walk.is_close(kind) or kind == .block_end;
        const opens = bind.bracket_opens(emitter, held);

        assert(held < scan);

        if (closes) {
            if (span.union_skipped(emitter, held)) |inner| {
                const steps = emitter.brackets.stepped(.{ .from = inner, .to = held });
                if (steps > budget) return null;

                budget -= steps;
                scan = inner;

                continue;
            }

            depth += 1;
        } else if (opens) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            if (word_is(emitter, held, words)) {
                if (list.member_worded(emitter, held)) return null;
                return held;
            }

            if (emitter.tokens[held].is_punctuation(.semicolon)) return null;
            if (word_is(emitter, held, emitter.policy.head_stops)) return null;
        } else {}

        scan = held;
    }

    return null;
}

pub fn coded(emitter: *const Emitter) ?u32 {
    const previous = emitter.previous orelse return null;

    assert(previous < emitter.count);

    if (emitter.tokens[previous].kind != .comment) return previous;

    const held = emitter.brackets.code_before(previous) orelse return null;

    assert(held < previous);
    assert(emitter.tokens[held].kind != .comment);

    return held;
}

pub fn coding(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const held = emitter.brackets.code_after(position) orelse return null;

    assert(held > position);
    assert(emitter.tokens[held].kind != .comment);

    return held;
}

pub fn statement_level(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    var depth = emitter.depth;

    for (0..brace.nest_depth_max) |_| {
        if (depth == 0) return true;
        if (statement_framed(emitter, depth)) |found| return found;

        depth -= 1;
    }

    return false;
}

fn statement_framed(emitter: *const Emitter, depth: u32) ?bool {
    assert(depth > 0);
    assert(depth <= emitter.depth);

    const held = emitter.nest[depth - 1];

    assert(held.open < emitter.count);

    if (held.kind != .block_start) return false;
    if (emit.bodied(emitter, held.open)) return true;
    if (bind.signature_bodied(emitter, held.open)) return true;
    if (emitter.structured) return false;
    if (emitter.tokens[held.open].kind != .block_start) return false;

    const nests = emitter.policy.comment_suffix;

    const before = if (nests)
        join.coded_before(emitter, held.open)
    else
        emit.back_of(emitter, held.open);

    const prior = before orelse return true;
    const kind = emitter.tokens[prior].kind;
    if (kind.eql(.{ .punctuation = .paren_close })) return true;
    if (kind == .block_end) return true;
    if (word_is(emitter, prior, emitter.policy.body_words)) return true;
    if (emit.mark_of(emitter, prior) & brace.mark_label != 0) return true;

    if (nests) {
        if (kind.eql(.{ .punctuation = .semicolon })) return true;
        if (kind == .block_start) {
            return if (enclosed_by(emitter, .{ .depth = depth, .open = prior })) null else false;
        }

        if (word_is(emitter, prior, &.{ "catch", "static" })) return true;
        if (statement_scoped(emitter, held.open)) return true;
    }

    if (depth == 1) return false;
    return bind.case_label(emitter, .{ .block = emitter.nest[depth - 2].open, .colon = prior });
}

fn enclosed_by(emitter: *const Emitter, held: struct { depth: u32, open: u32 }) bool {
    assert(held.depth > 0);
    assert(held.depth <= emitter.depth);
    assert(held.open < emitter.count);

    if (held.depth == 1) return false;
    return emitter.nest[held.depth - 2].open == held.open;
}

fn statement_scoped(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    if (emitter.policy.declaration_words.len == 0) return false;

    const word = body.declared_word(emitter, open) orelse return false;

    assert(word < open);

    return word_is(emitter, word, &.{ "global", "module", "namespace" });
}

pub fn opens_broken(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.broken_low <= emitter.broken);
    assert(emitter.broken < std.math.maxInt(u32));

    if (emitter.broken < core.broken_serial_max) {
        emitter.broken_serials[emitter.broken] = emitter.document.group_serial();
    }

    emitter.broken += 1;

    try emitter.document.push(.indent_broken);
}

pub fn closes_broken(emitter: *Emitter) error{Overflow}!void {
    emitter.broken -|= 1;
    emitter.broken_low = @min(emitter.broken_low, emitter.broken);

    assert(emitter.broken_low <= emitter.broken);

    try emitter.document.push(.dedent_broken);
}

pub fn rings(emitter: *Emitter, positions: struct { position: u32, stepped: u32 }) void {
    assert(positions.position < emitter.count);
    assert(positions.stepped < std.math.maxInt(u32));

    emitter.broken_line = emitter.broken;
    emitter.broken_low = emitter.broken;
    emitter.broken_led = broken_forced(emitter);

    const led = shadow_led(emitter, positions.stepped);

    emitter.leds[emitter.lined] = led orelse
        emitter.broken_led -| link.hugs_open(emitter, positions.position);

    emitter.lines[emitter.lined] = .{ .start = positions.position + 1, .level = positions.stepped };
    emitter.lined = (emitter.lined + 1) % core.line_level_max;

    assert(emitter.lined < core.line_level_max);
}

fn shadow_led(emitter: *Emitter, stepped: u32) ?u32 {
    assert(stepped < std.math.maxInt(u32));

    const elements = emitter.document.elements_slice();
    const element_count: u32 = @intCast(elements.len);
    const floor = element_count -| core.shadow_back_max;
    const hard = shadow_hard(elements, floor) orelse return null;

    assert(hard < element_count);

    var stop = element_count;

    for (hard + 1..element_count) |index| {
        if (!print.steps_blind(elements[index])) {
            stop = @intCast(index);

            break;
        }
    }

    const bytes: print.Bytes = .{
        .arena = emitter.arena.const_slice(),
        .source = emitter.source,
    };

    emitter.shadow.advance(
        emitter.document,
        &bytes,
        emitter.options,
        stop,
    ) catch |err| switch (err) {
        error.Overflow => return null,
    };

    const from = @min(emitter.shadow.index(), element_count);
    var indent_level: i64 = emitter.shadow.indent();

    for (emitter.document.elements_slice()[from..element_count]) |element| {
        switch (element) {
            .indent => indent_level += 1,
            .dedent => indent_level -= 1,
            else => {},
        }
    }

    const led = indent_level - stepped;

    assert(from <= element_count);

    return std.math.cast(u32, @max(led, 0));
}

fn shadow_hard(elements: []const ir.Element, floor: u32) ?u32 {
    assert(floor <= elements.len);
    assert(elements.len <= std.math.maxInt(u32));

    var index: u32 = @intCast(elements.len);

    while (index > floor) {
        index -= 1;

        if (elements[index] == .hard_line) {
            assert(index < std.math.maxInt(u32));

            return index;
        }
    }

    return null;
}

fn broken_forced(emitter: *const Emitter) u32 {
    assert(emitter.broken_low <= emitter.broken);

    const held = @min(emitter.broken, core.broken_serial_max);
    var forced: u32 = 0;

    for (emitter.broken_serials[0..held]) |serial| {
        const found = serial orelse continue;

        if (emitter.document.group_open(found)) forced += 1;
    }

    assert(forced <= held);

    return forced;
}

pub fn level(emitter: *Emitter, wanted: u32) error{Overflow}!void {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.indent < std.math.maxInt(u32));
    assert(wanted < std.math.maxInt(u32));

    if (wanted > ir.indent_depth_max) {
        emitter.depth_exceeded = true;

        return error.Overflow;
    }

    while (emitter.indent > wanted) {
        try emitter.document.push(.dedent);

        emitter.indent -= 1;
    }

    while (emitter.indent < wanted) {
        try emitter.document.push(.indent);

        emitter.indent += 1;
    }

    assert(emitter.indent == wanted);
}

fn assign_closed(emitter: *Emitter) error{Overflow}!void {
    assert(emitter.assigns <= core.assign_depth_max);
    assert(emitter.owed <= core.assign_depth_max);

    if (emitter.assigns > 0) {
        const dedenting = if (emitter.owed > 0)
            emitter.depth <= emitter.dedents[emitter.owed - 1].depth
        else
            false;

        const equals = emitter.assigned[emitter.assigns - 1].equals;

        const severs = tern.ternary_severs(emitter, dedenting) or
            own.value_broken(emitter, equals) or
            targets.valued(emitter, equals);

        if (severs) try emitter.document.push(.broken);
    }

    while (emitter.assigns > 0) {
        emitter.assigns -= 1;

        const serial = emitter.assign_groups[emitter.assigns].?;
        const inner = emitter.document.groups_inside(serial);
        const equals = emitter.assigned[emitter.assigns].equals;
        const angled = inner == 1 and dedent_angled(emitter, equals);
        const framed = inner == 1 and dedent_framed(emitter, equals);
        const deferred = inner > 1 or angled or framed;

        if (deferred) {
            try emitter.document.defer_close(serial);
        } else {
            try emitter.document.push(.group_close);
        }
    }

    const held = emitter.owed;

    while (emitter.owed > 0) {
        const dedent = emitter.dedents[emitter.owed - 1];
        if (emitter.depth > dedent.depth) break;
        if (dedent_wrapped(emitter, .{ .depth = dedent.depth, .equals = dedent.equals })) break;
        if (dedent_angled(emitter, dedent.equals)) break;

        emitter.owed -= 1;

        try closes_broken(emitter);
    }

    emitter.owing = held;
    emitter.owns = held - emitter.owed;
}

fn dedent_wrapped(emitter: *const Emitter, positions: struct { depth: u32, equals: u32 }) bool {
    assert(positions.equals < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    for (emitter.wrapped[0..emitter.wraps_owed]) |held| {
        if (held.depth != positions.depth) continue;
        if (held.wrap != .bodied) continue;
        if (held.start > positions.equals) return true;
    }

    return false;
}

fn dedent_angled(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    if (emitter.angled == 0) return false;

    const angle = emitter.angles[emitter.angled - 1];

    assert(angle.depth > 0);

    return emitter.brackets.angles_at(equals) < angle.depth;
}

fn dedent_framed(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    for (emitter.nest[0..emitter.depth]) |held| {
        if (held.open <= equals) continue;
        if (held.spread != null) return true;
    }

    return false;
}

fn parting_bracket(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (emit.mark_of(emitter, pair.open) & brace.mark_expanded != 0) return true;
    if (list.mapped_expanded(emitter, pair.open)) return true;

    if (span.spread_source(emitter, pair)) {
        if (!clause.seated(emitter, pair.open)) return true;
    }

    if (span.spread_forced(emitter, pair)) return true;
    if (wide.block(emitter, pair.open)) return true;
    if (bind.pattern_wide(emitter, pair)) return true;
    if (list.pattern_broken(emitter, pair)) return true;
    if (returns.return_type_wide(emitter, pair.open)) return true;
    return false;
}

pub fn nested(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const token = emitter.tokens[position];

    const kind: Token.Kind = if (walk.substituting(emitter.source, token))
        .block_start
    else
        token.kind;

    if (walk.is_open(kind)) return nested_open(emitter, position, kind);
    if (!walk.is_close(kind)) return;
    if (emitter.depth == 0) return;
    if (!emitter.nest[emitter.depth - 1].kind.eql(walk.opened_by(kind))) return;

    emitter.depth -= 1;
    emitter.closed = emitter.nest[emitter.depth];
    emitter.levels = emitter.closed.held;

    clause_restored(emitter);
}

fn nested_open(emitter: *Emitter, position: u32, kind: Token.Kind) error{Overflow}!void {
    assert(walk.is_open(kind));

    if (emitter.depth == brace.nest_depth_max) {
        emitter.depth_exceeded = true;

        return error.Overflow;
    }

    assert(position < emitter.count);

    if (merge.operand_level(emitter, position)) |seated| try level(emitter, seated);

    const closes = join.closing_of(emitter, position);

    emitter.claused_body = emitter.claused_body;

    const parted = if (closes) |held| nested_parted(
        emitter,
        .{ .close = held, .position = position },
    ) else false;
    const indents = levels.raised(emitter, position, parted);

    emitter.nest[emitter.depth] = nested_frame(emitter, position, kind, closes);
    emitter.nest[emitter.depth].indents = indents;
    emitter.nest[emitter.depth].parted = parted;
    emitter.depth += 1;

    if (tmpl.hole_level(emitter, position)) |held| {
        const shut = tmpl.holed_close(emitter, position);
        const stepped = tmpl.hole_indents(emitter, .{ .close = shut, .open = position });

        emitter.levels = held + @intFromBool(stepped);

        return;
    }

    if (indents) {
        emitter.levels = levels.nested(emitter, position, false);

        if (emitter.levels > ir.indent_depth_max) {
            emitter.depth_exceeded = true;

            return error.Overflow;
        }
    }

    emitter.nest[emitter.depth - 1].level = emitter.levels;
    emitter.nest[emitter.depth - 1].listed = null;

    assert(emitter.depth <= brace.nest_depth_max);
}

fn nested_parted(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    if (curry.curried_callee(emitter, cursor.position) != null) return true;
    if (curry.cast_function(emitter, cursor.position)) return true;

    if (!parting_bracket(
        emitter,
        .{ .close = cursor.close, .open = cursor.position },
    )) return false;
    if (join.paren_function(emitter, cursor.position)) return false;
    return !list.unparted(emitter, .{ .close = cursor.close, .open = cursor.position });
}

fn nested_frame(
    emitter: *const Emitter,
    position: u32,
    kind: Token.Kind,
    closes: ?u32,
) core.Frame {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    if (closes) |held| assert(held < emitter.count);
    assert(walk.is_open(kind));

    const spread = if (closes) |held| list.spreading(
        emitter,
        .{ .close = held, .position = position },
    ) else null;

    const lists = if (closes) |held|
        emitter.policy.width_lists and sole.listed(emitter, held)
    else
        false;

    const pair: ?core.Pair = if (closes) |held| .{ .close = held, .open = position } else null;
    const hugged = if (pair) |held| hug.argument(emitter, held) else null;
    const cast_open = if (hugged) |tail| hug.cast_type_open(emitter, pair.?, tail) else null;
    const inside_held = kind == .block_start and inside(emitter, position);
    const joined = if (pair) |held| call.joined_arguments(emitter, held) else false;
    const substituted = walk.substituting(emitter.source, emitter.tokens[position]);
    const holed = tmpl.holed(emitter) or (substituted and tmpl.hole_flat(emitter, position));
    const returned = spread == null and
        (list.returns_held(emitter) or returns.return_unparted(emitter, position));

    return .{
        .bodied = body.bodied_brace(emitter, position),
        .cast_open = cast_open,
        .casts = false,
        .claused = .{
            .held = emitter.claused,
            .depth = emitter.claused_depth,
            .bodied = emitter.claused_body,
        },
        .close = closes orelse 0,
        .grouped = null,
        .held = emitter.levels,
        .holed = holed,
        .hugged = hugged orelse 0,
        .indents = false,
        .index = indexes(emitter, position),
        .inset = emitter.indent,
        .inside = inside_held,
        .joined = joined,
        .kind = kind,
        .level = emitter.levels,
        .listed = null,
        .lists = lists,
        .membered = span.typed_open(emitter, position),
        .open = position,
        .parted = false,
        .returned = returned,
        .seated = emitter.printed,
        .sequenced = null,
        .spread = spread,
        .valued = core.Valued.empty,
    };
}

fn clause_restored(emitter: *Emitter) void {
    assert(emitter.depth < brace.nest_depth_max);

    const saved = emitter.closed.claused;

    emitter.claused = saved.held;
    emitter.claused_depth = saved.depth;
    emitter.claused_body = saved.bodied;
}

fn indexes(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emit.roled(emitter, position, brace.role_start)) return false;

    const prior = indexes_prior(emitter) orelse return false;
    const held = emitter.tokens[prior].kind;

    assert(prior < emitter.count);

    if (held.eql(.{ .punctuation = .bracket_close })) return emitter.closed.index;
    if (walk.ends_operand(held)) return true;
    const adjacent = held == .block_end and prior + 1 == position and !emitter.policy.source_gaps;
    if (adjacent) return true;
    return nonnull_ended(emitter, prior);
}

fn indexes_prior(emitter: *const Emitter) ?u32 {
    assert(emitter.count == emitter.tokens.len);

    const previous = emitter.previous orelse return null;

    assert(previous < emitter.count);

    if (emitter.tokens[previous].kind == .comment) {
        if (emitter.starting) return null;
        if (emitter.commented) return null;
        return coded(emitter);
    }

    if (emitter.starting) return null;
    return previous;
}

pub fn nonnull_ended(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    var bang = position;

    for (0..nonnull_run_max) |_| {
        if (bang == 0) return false;
        if (!walk.eql(emitter.tokens[bang].text(emitter.source), "!")) return false;

        const before = emitter.tokens[bang - 1];

        assert(before.end() <= emitter.tokens[bang].end());

        if (before.kind == .comment) return nonnull_commented(emitter, bang);
        if (before.end() != emitter.tokens[bang].offset) {
            if (!nonnull_spaced(emitter, bang)) return false;
        }

        if (nonnull_prefixed(emitter, bang - 1)) return false;
        if (edge.statement_ended(emitter, bang - 1)) return false;
        if (walk.ends_operand(before.kind)) return true;
        if (word_is(emitter, bang - 1, emitter.policy.operand_words)) return true;
        if (before.kind == .block_end) return true;

        bang -= 1;
    }

    return false;
}

pub fn update_ended(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (position == 0) return false;
    if (!word_is(emitter, position, &.{ "++", "--" })) return false;

    const before = emitter.tokens[position - 1];
    if (before.kind == .comment) return nonnull_commented(emitter, position);
    if (!nonnull_spaced(emitter, position)) return false;
    return walk.ends_operand(before.kind);
}

fn nonnull_spaced(emitter: *const Emitter, bang: u32) bool {
    assert(bang > 0);
    assert(bang < emitter.count);

    const before = emitter.tokens[bang - 1];
    const gap = emitter.source[before.end()..emitter.tokens[bang].offset];

    if (std.mem.findScalar(u8, gap, '\n') != null) return false;
    if (clause.header_closed(emitter, bang - 1)) return false;
    return !nonnull_prefixed(emitter, bang - 1);
}

fn nonnull_prefixed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (walk.substituting(emitter.source, emitter.tokens[position])) return true;
    if (!word_is(emitter, position, nonnull_prefixes)) return false;
    if (position == 0) return !word_is(emitter, position, &.{"of"});
    if (emit.is_dot(emitter, position - 1)) return false;
    if (!word_is(emitter, position, &.{"of"})) return true;

    const kind = emitter.tokens[position - 1].kind;
    return kind == .block_end or walk.ends_operand(kind);
}

fn nonnull_commented(emitter: *const Emitter, bang: u32) bool {
    assert(bang > 0);
    assert(emitter.tokens[bang - 1].kind == .comment);

    const held = emitter.brackets.code_before(bang) orelse return false;
    const before = emitter.tokens[held];
    const gap = emitter.source[before.end()..emitter.tokens[bang].offset];

    if (std.mem.findScalar(u8, gap, '\n') != null) return false;
    if (before.kind == .identifier) return true;
    if (before.is_punctuation(.bracket_close)) return true;
    if (before.is_punctuation(.paren_close)) return !clause.header_closed(emitter, held);

    if (before.is_punctuation(.bang)) {
        if (held == 0) return false;

        const inner = emitter.tokens[held - 1];
        if (inner.end() != before.offset) return false;
        return walk.ends_operand(inner.kind);
    }

    return word_is(emitter, held, emitter.policy.operand_words);
}

pub fn frame(emitter: *const Emitter) core.Frame {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return core.Frame.empty;

    assert(emitter.nest[emitter.depth - 1].open < emitter.count);

    return emitter.nest[emitter.depth - 1];
}

pub fn group_word(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!word_is(emitter, position, emitter.policy.group_words)) return false;
    if (word_named(emitter, position)) return false;
    if (emit.roled(emitter, position, brace.role_type)) return true;
    return !word_is(emitter, position, type_group_words);
}

pub fn word_named(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const ahead = emit.ahead_of(emitter, position) orelse return true;
    const scan = emit.code_onward(emitter, ahead) orelse return true;

    assert(scan > position);

    if (emitter.tokens[scan].is_punctuation(.paren_open)) {
        return !emit.roled(emitter, scan, brace.role_type);
    }

    return word_is(emitter, scan, group_name_follows);
}

pub fn word_is(emitter: *const Emitter, position: u32, words: []const []const u8) bool {
    assert(position < emitter.count);
    assert(words.len <= std.math.maxInt(u32));

    const token = emitter.tokens[position];
    if (token.kind == .string) return false;

    const bytes = token.text(emitter.source);

    assert(bytes.len == token.length);

    return word_in(bytes, words);
}

fn word_in(bytes: []const u8, words: []const []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(words.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (word.len != bytes.len) continue;
        if (walk.eql(bytes, word)) return true;
    }

    return false;
}

fn is_separator(kind: Token.Kind) bool {
    if (kind == .comment) return false;

    const result = switch (kind) {
        .punctuation => |punctuation| punctuation == .comma or punctuation == .semicolon,
        else => false,
    };

    if (result) assert(walk.punctuated(kind));
    if (result) assert(!walk.is_open(kind));

    return result;
}

fn inside(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.previous) |held| {
        if (jsx.holed(emitter, held)) {
            if (!emitter.policy.brace_spaces) return false;
            return inline_item(emitter, position);
        }
    }

    if (emit.bodied(emitter, position)) {
        if (inline_item(emitter, position)) return true;
    }

    if (inline_item(emitter, position)) {
        if (emit.opens_a_block(emitter, position)) return true;

        if (emitter.policy.brace_spaces) {
            return true;
        }
    }

    return false;
}

pub fn inline_item(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const close = join.closing_of(emitter, position) orelse return false;

    assert(close > position);

    if (items.item_inlined_at(emitter, position)) return true;

    const laid = emitter.policy.inline_layout or
        !body.parts_at(emitter, .{ .position = close, .previous = position }) or
        join.literal_joined(emitter, position);

    if (!laid) return false;
    return !body.parting(emitter, .{ .from = position, .to = close });
}

pub fn attributed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[position].is_punctuation(.bracket_close)) return false;

    const open = emit.opened(emitter, position) orelse return false;
    const held = emit.word_before(emitter, open) orelse return false;

    assert(held < open);

    return walk.eql(emitter.tokens[held].text(emitter.source), "#");
}

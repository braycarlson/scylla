const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const line = @import("line.zig");
const split = @import("split.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;
const declare_named_heads: []const []const u8 = &.{ "enum", "interface", "module", "namespace" };
const semi_heads: []const []const u8 = &.{ "else", "finally" };
const semi_switches: []const []const u8 = &.{ "catch", "switch" };

const brace_heads: []const []const u8 = &.{
    "catch",
    "do",
    "else",
    "finally",
    "for",
    "if",
    "switch",
    "try",
    "while",
};

const type_leads: []const []const u8 = &.{ "&", ",", ":", "<", "=>", "[", "is", "keyof", "|" };

const declare_prefixes: []const []const u8 = &.{
    "abstract",
    "async",
    "declare",
    "default",
    "export",
};

pub fn empty_statement(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.tokens[position].is_punctuation(.semicolon)) return false;
    if (emit.roled(emitter, position, brace.role_void)) return true;
    if (!emitter.policy.empty_semis) return false;

    const claused = emitter.depth > 0 and
        line.frame(emitter).kind.eql(.{ .punctuation = .paren_open });

    if (claused) return false;

    if (line.statement_level(emitter)) {
        if (empty_statement_coded(emitter)) return true;
    }

    if (classed_member(emitter)) return true;

    const close = emitter.previous orelse return false;
    if (emitter.tokens[close].kind != .block_end) return false;
    if (declares_a_body(emitter, close)) return true;

    const open = emitter.brackets.open_of(close) orelse return false;
    const before = emit.word_before(emitter, open) orelse return false;
    if (line.word_is(emitter, before, semi_heads)) return true;
    if (!emitter.tokens[before].is_punctuation(.paren_close)) return false;

    const paren = emitter.brackets.open_of(before) orelse return false;
    if (split.headed(emitter, paren)) return true;

    const held = emit.word_before(emitter, paren) orelse return false;
    return line.word_is(emitter, held, semi_switches);
}

pub fn voids(emitter: *Emitter, position: u32) void {
    assert(position < emitter.count);
    assert(emitter.tokens[position].is_punctuation(.semicolon));

    const token = emitter.tokens[position];
    const from = if (emitter.previous) |held| emitter.tokens[held].end() else 0;
    const start = @max(from, emitter.voided);
    const breaks = body.parted_by(emitter, .{ .from = start, .to = token.offset });
    const listed = !emitter.policy.empty_semis or classed_member(emitter);
    const runs = listed and emitter.voided > from;

    emitter.voided = token.end();
    emitter.voided_breaks = if (runs) @max(emitter.voided_breaks, breaks) else breaks;
}

fn empty_statement_coded(emitter: *const Emitter) bool {
    assert(emitter.count <= emitter.tokens.len);
    assert(emitter.depth <= brace.nest_depth_max);

    const held = line.coded(emitter) orelse return true;
    const kind = emitter.tokens[held].kind;
    if (kind == .block_start) return true;
    if (kind.eql(.{ .punctuation = .colon })) return empty_statement_cased(emitter, held);
    return kind.eql(.{ .punctuation = .semicolon });
}

fn empty_statement_cased(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    if (emitter.depth == 0) return false;
    return bind.case_label(emitter, .{ .block = line.frame(emitter).open, .colon = colon });
}

fn classed_member(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count <= emitter.tokens.len);

    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (frame.kind != .block_start) return false;
    if (!classed_head(emitter, frame.open)) return false;

    const held = line.coded(emitter) orelse return true;
    const kind = emitter.tokens[held].kind;
    if (kind == .block_start) return true;
    if (kind.eql(.{ .punctuation = .semicolon })) return true;
    if (kind != .block_end) return false;

    const open = emitter.brackets.open_of(held) orelse return false;
    return member_body(emitter, open);
}

pub fn classed_head(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (core.memo_flag(emitter, .classed_head, open)) |answer| return answer;

    const held = classed_head_scanned(emitter, open);

    core.memo_store_flag(emitter, .classed_head, open, held);

    return held;
}

fn classed_head_scanned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const head = edge.statement_head(emitter, open) orelse return false;
    var scan = head;

    assert(head <= open);

    while (scan < open) : (scan += 1) {
        if (line.word_is(emitter, scan, core.class_words)) return true;
    }

    return false;
}

fn member_body(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (emit.roled(emitter, open, brace.role_type)) return false;

    const head = edge.statement_head(emitter, open) orelse return false;
    var scan = unite.decorated_word(emitter, head) orelse head;

    while (scan < open) {
        const kind = emitter.tokens[scan].kind;
        if (kind.eql(.{ .punctuation = .assign })) return false;
        if (kind.eql(.{ .punctuation = .colon })) return false;

        if (kind.eql(.{ .punctuation = .paren_open })) {
            const close = join.closing_of(emitter, scan) orelse return false;
            const after = emit.ahead_of(emitter, close) orelse return false;
            if (after == open) return true;
            return after < open and emitter.tokens[after].is_punctuation(.colon);
        }

        if (walk.is_open(kind)) scan = join.closing_of(emitter, scan) orelse open;

        scan += 1;
    }

    return false;
}

pub fn statement_braced(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);

    const root: edge.Statement = .{ .braced = .{ .close = close, .open = close, .phase = .start } };
    const answer = edge.statement_evaluated(emitter, &root);

    return answer.verdict;
}

pub fn statement_braced_step(
    emitter: *const Emitter,
    frame: *edge.Braced,
    answer: ?edge.StatementAnswer,
) edge.StatementStep {
    assert(frame.close < emitter.count);
    assert(frame.open <= frame.close);
    assert((answer == null) == (frame.phase == .start));

    const returned = answer orelse return statement_braced_start(emitter, frame);

    assert(frame.open < frame.close);

    if (frame.phase == .bodied) {
        if (!returned.verdict) return .{ .done = .{ .verdict = false } };

        frame.phase = .plain;

        return .{ .call = edge.statement_scan_frame(emitter, frame.open, false) };
    }

    assert(frame.phase == .plain);

    const found = returned.head orelse return .{ .done = .{ .verdict = false } };

    assert(found <= frame.open);

    return .{ .done = .{ .verdict = statement_braced_head(
        emitter,
        .{ .found = found, .open = frame.open },
    ) } };
}

fn statement_braced_start(emitter: *const Emitter, frame: *edge.Braced) edge.StatementStep {
    assert(frame.phase == .start);
    assert(frame.open == frame.close);

    const missed: edge.StatementStep = .{ .done = .{ .verdict = false } };
    if (statement_braced_string(emitter, frame.close)) return missed;

    const open = emitter.brackets.open_of(frame.close) orelse return missed;

    assert(open < frame.close);

    if (statement_braced_returned(emitter, open)) return missed;
    if (statement_braced_label(emitter, open)) return .{ .done = .{ .verdict = true } };

    frame.open = open;
    frame.phase = .bodied;

    return .{ .call = .{ .bodied = .{ .position = open, .before = open } } };
}

fn statement_braced_head(emitter: *const Emitter, bounds: struct { found: u32, open: u32 }) bool {
    assert(bounds.found <= bounds.open);
    assert(bounds.open < emitter.count);

    const head = statement_coded(emitter, bounds.found) orelse return false;
    if (head == bounds.open) return true;
    if (else_headed(emitter, bounds.open)) return true;
    if (!words_contain(brace_heads, emitter.tokens[head].text(emitter.source))) return false;
    return brace_headed(emitter, .{ .head = head, .open = bounds.open });
}

fn statement_braced_label(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const colon = comment.back(emitter, open) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;
    return emit.mark_of(emitter, colon) & (brace.mark_case | brace.mark_label) != 0;
}

fn statement_braced_returned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.policy.body_owns) return false;

    const before = emitter.brackets.code_before(open) orelse return false;
    if (emitter.tokens[before].kind != .block_end) return false;
    return body.returned(emitter, before);
}

fn statement_braced_string(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);

    const held = emit.ahead_of(emitter, close) orelse return false;

    assert(held > close);

    if (emitter.tokens[held].kind != .string) return false;
    return tmpl.template_closes(emitter, close);
}

fn statement_coded(emitter: *const Emitter, found: u32) ?u32 {
    assert(found < emitter.count);

    if (emitter.tokens[found].kind != .comment) return found;

    const held = line.coding(emitter, found) orelse return null;

    assert(held > found);

    return held;
}

fn type_opened(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    if (!split.unsourced(emitter)) return false;

    const before = comment.back(emitter, open) orelse return false;
    return words_contain(type_leads, emitter.tokens[before].text(emitter.source));
}

pub fn returned_closed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.tokens[close].kind == .block_end);

    if (!split.unsourced(emitter)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    if (!body.bodied_brace(emitter, open)) return false;
    return statement_braced_returned(emitter, open);
}

fn else_headed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    if (!split.unsourced(emitter)) return false;

    const before = comment.back(emitter, open) orelse return false;
    return line.word_is(emitter, before, &.{"else"});
}

fn brace_headed(emitter: *const Emitter, bounds: struct { head: u32, open: u32 }) bool {
    assert(bounds.head < bounds.open);
    assert(bounds.open < emitter.count);

    const before = emit.back_of(emitter, bounds.open) orelse return false;
    var word = bounds.head;

    if (walk.eql(emitter.tokens[word].text(emitter.source), "else")) {
        if (emit.ahead_of(emitter, word)) |held| {
            if (walk.eql(emitter.tokens[held].text(emitter.source), "if")) word = held;
        }
    }

    if (before == word) return true;

    var paren = emit.ahead_of(emitter, word) orelse return false;

    if (walk.eql(emitter.tokens[paren].text(emitter.source), "await")) {
        paren = emit.ahead_of(emitter, paren) orelse return false;
    }

    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return false;
    return join.closing_of(emitter, paren) == before;
}

pub fn declares_a_body(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);

    const root: edge.Statement = .{ .declares = .{ .close = close } };
    const answer = edge.statement_evaluated(emitter, &root);
    return answer.verdict;
}

pub fn declares_a_body_step(
    emitter: *const Emitter,
    frame: *edge.Declares,
    answer: ?edge.StatementAnswer,
) edge.StatementStep {
    assert(frame.close < emitter.count);
    assert(emitter.count <= emitter.tokens.len);
    if (answer) |held| assert(held != .head or held.head == null or held.head.? < emitter.count);

    const returned = answer orelse return declares_a_body_start(emitter, frame);
    const found = returned.head orelse return .{ .done = .{ .verdict = false } };

    assert(found < frame.close);

    return .{ .done = .{ .verdict = declares_a_body_head(
        emitter,
        .{ .close = frame.close, .found = found },
    ) } };
}

fn declares_a_body_start(emitter: *const Emitter, frame: *edge.Declares) edge.StatementStep {
    assert(frame.close < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const missed: edge.StatementStep = .{ .done = .{ .verdict = false } };
    const open = emitter.brackets.open_of(frame.close) orelse return missed;

    assert(open < frame.close);

    if (emit.roled(emitter, open, brace.role_type)) return missed;
    return .{ .call = edge.statement_scan_frame(emitter, open, false) };
}

fn declares_a_body_head(emitter: *const Emitter, bounds: struct { close: u32, found: u32 }) bool {
    assert(bounds.found < emitter.count);
    assert(bounds.close < emitter.count);

    const coded = statement_coded(emitter, bounds.found) orelse return false;
    const first = unite.decorated_word(emitter, coded) orelse coded;
    const open = emitter.brackets.open_of(bounds.close) orelse return false;
    var head = first;

    for (0..declare_prefixes.len + 2) |_| {
        const prefixed = line.word_is(emitter, head, declare_prefixes) or
            enum_constant(emitter, head);

        if (!prefixed) break;

        head = line.coding(emitter, head) orelse return false;
    }

    if (head >= open) return false;

    const text = emitter.tokens[head].text(emitter.source);
    const plain = head == first and words_contain(core.declare_heads, text);
    if (plain) return true;
    if (!body_opened(emitter, .{ .head = head, .open = open })) return false;
    if (words_contain(core.declare_heads, text)) return true;
    if (walk.eql(text, "global")) return head != first;
    if (!words_contain(declare_named_heads, text)) return false;

    const name = line.coding(emitter, head) orelse return false;

    assert(name > head);

    return switch (emitter.tokens[name].kind) {
        .identifier, .string => true,
        else => false,
    };
}

fn enum_constant(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.policy.header_parens) return false;
    if (!walk.eql(emitter.tokens[head].text(emitter.source), "const")) return false;

    const after = line.coding(emitter, head) orelse return false;
    return walk.eql(emitter.tokens[after].text(emitter.source), "enum");
}

fn body_opened(emitter: *const Emitter, bounds: struct { head: u32, open: u32 }) bool {
    var depth: u32 = 0;

    assert(bounds.head < bounds.open);
    assert(bounds.open < emitter.count);

    for (bounds.head + 1..bounds.open + 1) |scan| {
        const kind = emitter.tokens[scan].kind;

        const opens = kind.eql(.{ .punctuation = .paren_open }) or
            kind.eql(.{ .punctuation = .bracket_open }) or
            bind.spans_open(emitter, @intCast(scan));

        const closes = kind.eql(.{ .punctuation = .paren_close }) or
            kind.eql(.{ .punctuation = .bracket_close });

        if (kind == .block_start) {
            const typed = scan < bounds.open and type_opened(emitter, @intCast(scan));

            if (typed) {
                depth += 1;
            } else if (depth == 0) {
                return scan == bounds.open;
            } else {}
        }

        if (kind == .block_end) depth -|= 1;
        if (opens) depth += 1;
        if (closes) depth -|= 1;
    }

    return false;
}

fn words_contain(words: []const []const u8, text: []const u8) bool {
    assert(words.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| {
        assert(word.len > 0);

        if (walk.eql(word, text)) return true;
    }

    return false;
}

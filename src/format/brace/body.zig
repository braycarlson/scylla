const std = @import("std");
const assert = std.debug.assert;
const brace = @import("../brace.zig");
const bind = @import("bind.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const jsx = @import("jsx.zig");
const line = @import("line.zig");
const list = @import("list.zig");
const reach = @import("../reach.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;
const function_words_max: u32 = 3;

const statement_words: [11][]const u8 = .{
    "const",
    "export",
    "for",
    "function",
    "if",
    "import",
    "let",
    "return",
    "throw",
    "var",
    "while",
};

pub fn return_type_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.tokens[step.previous].is_punctuation(.colon)) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;

    const held = emit.back_of(emitter, step.previous) orelse return false;
    if (!return_type_held(emitter, .{ .held = held, .position = step.position })) return false;
    return !tern.ternary(emitter, step.previous);
}

fn return_type_held(emitter: *const Emitter, bounds: struct { held: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.held < emitter.count);

    const kind = emitter.tokens[bounds.held].kind;
    if (kind.eql(.{ .punctuation = .paren_close })) return true;

    const closed = kind == .block_end or kind.eql(.{ .punctuation = .bracket_close });
    if (!closed) return false;
    if (!emit.roled(emitter, bounds.position, brace.role_type)) return false;

    const text = emitter.tokens[bounds.position].text(emitter.source);
    if (walk.eql(text, "|")) return false;
    return !walk.eql(text, "&");
}

pub fn bodied_brace(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (core.memo_flag(emitter, .bodied_brace, position)) |answer| return answer;

    const root: edge.Statement = .{ .bodied = .{ .position = position, .before = position } };
    const answer = edge.statement_evaluated(emitter, &root);

    core.memo_store_flag(emitter, .bodied_brace, position, answer.verdict);

    return answer.verdict;
}

pub fn bodied_brace_step(
    emitter: *const Emitter,
    frame: *edge.Bodied,
    answer: ?edge.StatementAnswer,
) edge.StatementStep {
    assert(frame.position < emitter.count);
    assert(frame.before <= frame.position);
    if (answer) |held| assert(held != .head or held.head == null or held.head.? < emitter.count);

    const found = answer orelse return bodied_brace_start(emitter, frame);

    assert(frame.before < frame.position);

    if (found.head) |held| {
        assert(held < frame.position);

        return .{ .done = .{ .verdict = true } };
    }

    const tail =
        bodied_brace_tail(emitter, .{ .before = frame.before, .position = frame.position });
    return .{ .done = .{ .verdict = tail } };
}

fn bodied_brace_start(emitter: *const Emitter, frame: *edge.Bodied) edge.StatementStep {
    assert(frame.position < emitter.count);
    assert(frame.before == frame.position);

    if (bodied_brace_judged(emitter, frame)) |judged| return .{ .done = .{ .verdict = judged } };

    assert(frame.before < frame.position);

    return .{ .call = edge.statement_word_frame(emitter, frame.position) };
}

pub fn clause_ended(emitter: *const Emitter, semicolon: u32) bool {
    assert(semicolon < emitter.count);
    assert(emitter.tokens[semicolon].is_punctuation(.semicolon));

    if (!emitter.policy.header_parens) return false;

    const open = bind.enclosing_open(emitter, semicolon) orelse return false;
    return emitter.tokens[open].is_punctuation(.paren_open);
}

fn bodied_brace_judged(emitter: *const Emitter, frame: *edge.Bodied) ?bool {
    assert(frame.position < emitter.count);
    assert(frame.before == frame.position);

    const position = frame.position;
    if (emitter.tokens[position].kind != .block_start) return false;

    if (emitter.policy.angle_calls) {
        if (emitter.brackets.angles_at(position) > 0) return false;
    }

    const word = emit.word_before(emitter, position) orelse return true;
    const before = split.coded_at(emitter, word) orelse return true;
    const held = emitter.tokens[before];

    assert(before < position);

    if (jsx.holed(emitter, before)) return false;

    switch (held.kind) {
        .block_end, .block_start => return true,
        .punctuation => |punctuation| {
            if (punctuation == .paren_close) return true;
            if (punctuation == .semicolon) return !clause_ended(emitter, before);
            if (emit.mark_of(emitter, before) & brace.mark_label != 0) return true;
        },
        else => {},
    }

    const text = held.text(emitter.source);
    if (word_in(text, &.{ "catch", "else", "do", "try", "finally" })) return true;

    if (emitter.policy.clause_lines) {
        if (walk.eql(text, "static")) return true;
    }

    if (word_in(text, &.{ "keyof", "readonly", "unique" })) return false;
    if (walk.eql(text, "extends")) return false;

    frame.before = before;

    return null;
}

fn bodied_brace_tail(emitter: *const Emitter, bounds: struct { before: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.before < bounds.position);

    const held = emitter.tokens[bounds.before];
    const text = held.text(emitter.source);

    if (held.is_punctuation(.colon)) {
        if (split.armed(emitter, bounds.before)) return true;
        return returned(emitter, bounds.before);
    }

    if (emitter.policy.type_words.len > 0) {
        if (word_in(text, &.{ "is", "|", "&" })) return false;
    }

    if (walk.eql(text, "=>")) {
        emitter.statements.contextual = true;

        if (!emitter.typed) {
            if (!emit.roled(emitter, bounds.position, brace.role_type)) return true;
        }
    }

    return returned(emitter, bounds.before);
}

pub fn declared(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const word = declared_word(emitter, position);

    if (word) |held| assert(held < position);

    return word != null;
}

pub fn class_valued(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const word = declared_word(emitter, position) orelse return false;

    assert(word < position);

    if (!walk.eql(emitter.tokens[word].text(emitter.source), "class")) return false;

    const held = emit.back_of(emitter, word) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);

    return word_in(text, &.{ "(", ",", ":", "=", "=>", "?", "[", "new", "return" });
}

pub fn declared_word(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (core.memo_found(
        emitter,
        .declared_word,
        .{ .argument = 0, .position = position },
    )) |answer| {
        return if (answer == core.memo_none) null else answer;
    }

    const held = declared_word_scanned(emitter, position);

    core.memo_store(
        emitter,
        .declared_word,
        .{ .answer = held orelse core.memo_none, .argument = 0, .position = position },
    );

    return held;
}

fn declared_word_scanned(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const frame = edge.statement_word_frame(emitter, position);
    const answer = edge.statement_evaluated(emitter, &frame);
    const word = answer.head;

    if (word) |held| assert(held < position);

    return word;
}

pub fn declared_word_step(
    emitter: *const Emitter,
    frame: *edge.Word,
    answer: ?edge.StatementAnswer,
) edge.StatementStep {
    assert(frame.position < emitter.count);
    assert(frame.steps <= core.type_scan_max);
    if (answer != null) assert(frame.waiting);

    const missed: edge.StatementStep = .{ .done = .{ .head = null } };

    if (answer) |member| {
        assert(frame.waiting);
        assert(frame.depth == 0);

        frame.waiting = false;

        if (!member.verdict) return .{ .done = .{ .head = frame.scan } };
        if (!declared_word_held(emitter, frame.scan)) return missed;

        frame.steps += 1;
    } else {
        assert(frame.steps == 0);

        if (emitter.policy.declaration_words.len == 0) return missed;
        if (emitter.brackets.angles_at(frame.position) > 0) return missed;
    }

    while (frame.steps < core.type_scan_max) : (frame.steps += 1) {
        if (declared_word_token(emitter, frame)) |step| return step;
    }

    return missed;
}

fn declared_word_token(emitter: *const Emitter, frame: *edge.Word) ?edge.StatementStep {
    assert(!frame.waiting);
    assert(frame.scan <= frame.position);

    const missed: edge.StatementStep = .{ .done = .{ .head = null } };
    if (frame.scan == 0) return missed;

    frame.scan -= 1;

    const token = emitter.tokens[frame.scan];
    if (token.kind == .comment) return null;

    const angled = frame.depth == 0 and walk.eql(token.text(emitter.source), ">");

    if (angled) {
        if (tern.angle_opening(emitter, frame.scan)) |angle| {
            assert(angle < frame.scan);

            frame.scan = angle;

            return null;
        }
    }

    if (token.kind == .block_end) {
        const templated = frame.depth > 0 or tmpl.template_closes(emitter, frame.scan);
        if (!templated) return missed;
    }

    if (walk.is_close(token.kind)) {
        frame.depth += 1;

        return null;
    }

    const opens = walk.is_open(token.kind) or walk.substituting(emitter.source, token);

    if (opens) {
        if (frame.depth == 0) return missed;

        frame.depth -= 1;

        return null;
    }

    if (frame.depth > 0) return null;

    const declares = line.word_is(emitter, frame.scan, emitter.policy.declaration_words) and
        declared_word_named(emitter, frame.scan);

    if (declares) {
        frame.waiting = true;

        return .{ .call = edge.statement_member_frame(emitter, frame.scan) };
    }

    if (!declared_word_held(emitter, frame.scan)) return missed;
    return null;
}

fn declared_global(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(line.word_is(emitter, scan, &.{"global"}));

    const open = emit.ahead_of(emitter, scan) orelse return false;
    if (emitter.tokens[open].kind != .block_start) return false;

    const prior = comment.back(emitter, scan) orelse return true;
    if (line.word_is(emitter, prior, &.{"declare"})) return true;

    const token = emitter.tokens[prior];
    const edged = token.kind == .block_start or token.kind == .block_end;
    return edged or token.is_punctuation(.semicolon);
}

fn declared_word_named(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.policy.declaration_words.len > 0);

    if (line.word_is(emitter, scan, &.{"class"})) return true;

    if (line.word_is(emitter, scan, &.{"global"})) return declared_global(emitter, scan);

    const name = emit.ahead_of(emitter, scan) orelse return false;

    return switch (emitter.tokens[name].kind) {
        .identifier, .keyword, .string => true,
        else => false,
    };
}

fn declared_word_held(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.policy.declaration_words.len > 0);

    const token = emitter.tokens[scan];

    switch (token.kind) {
        .identifier, .keyword, .string => return true,
        else => {},
    }

    return word_in(token.text(emitter.source), &.{ ".", ",", "<", ">" });
}

pub fn returned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    var angles: u32 = 0;
    var branches: u32 = 0;
    var brackets: u32 = 0;
    var scan: ?u32 = position;

    for (0..core.type_scan_max) |read_index| {
        const held = scan orelse return false;
        const token = emitter.tokens[held];
        const text = token.text(emitter.source);

        assert(held <= position);

        const bracketed = split.unsourced(emitter) and token.is_punctuation(.bracket_close);
        const nested = angles > 0 or branches > 0 or brackets > 0;

        const grouped = token.is_punctuation(.paren_close) and
            (nested or returned_operand(emitter, held));

        const jumps = bracketed or grouped or token.kind == .block_end;

        if (jumps) {
            scan = returned_opened(emitter, held);

            continue;
        }

        if (token.kind == .comment) {
            scan = emit.word_before(emitter, held);

            continue;
        }

        if (!nested_type(text, .{ .angles = &angles, .brackets = &brackets })) return false;

        const read: u32 = @intCast(read_index);

        if (token.is_punctuation(.colon)) {
            if (read == 0) return false;
            if (returned_colon(emitter, held)) return branches == 0;
            if (!split.unsourced(emitter)) return false;

            branches += 1;
            scan = emit.word_before(emitter, held);

            continue;
        }

        if (branches > 0) {
            if (walk.eql(text, "?")) {
                branches -= 1;
                scan = emit.word_before(emitter, held);

                continue;
            }
        }

        if (!returned_typed(emitter, .{ .held = held, .read = read })) return false;

        scan = emit.word_before(emitter, held);
    }

    return false;
}

fn returned_opened(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(walk.is_close(emitter.tokens[close].kind));

    const open = emitter.brackets.open_of(close) orelse return null;
    return emit.word_before(emitter, open);
}

fn returned_colon(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    const before = emit.word_before(emitter, colon) orelse return false;
    if (!emitter.tokens[before].is_punctuation(.paren_close)) return false;
    if (functioned(emitter, before)) return true;
    return !reach.branched(emitter.source, emitter.tokens, emitter.brackets, colon);
}

pub fn functioned(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.tokens[close].is_punctuation(.paren_close));

    const open = emitter.brackets.open_of(close) orelse return false;
    var held = emitter.brackets.code_before(open) orelse return false;

    if (walk.eql(emitter.tokens[held].text(emitter.source), ">")) {
        const angle = tern.angle_opening(emitter, held) orelse return false;

        held = emitter.brackets.code_before(angle) orelse return false;
    }

    for (0..function_words_max) |_| {
        const text = emitter.tokens[held].text(emitter.source);
        if (walk.eql(text, "function")) return !member_named(emitter, held);

        const named = emitter.tokens[held].kind == .identifier or walk.eql(text, "*");
        if (!named) return false;

        held = emitter.brackets.code_before(held) orelse return false;
    }

    return false;
}

fn member_named(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emitter.brackets.code_before(word) orelse return false;
    return emit.is_dot(emitter, before);
}

fn returned_typed(emitter: *const Emitter, bounds: struct { held: u32, read: u32 }) bool {
    assert(bounds.held < emitter.count);
    assert(bounds.read < core.type_scan_max);

    const token = emitter.tokens[bounds.held];
    const text = token.text(emitter.source);

    if (word_in(text, &statement_words)) {
        const imported = walk.eql(text, "import") and returned_import(emitter, bounds.held);
        if (!imported) return false;
    }

    switch (token.kind) {
        .identifier, .keyword, .number, .string => return true,
        else => {},
    }

    if (word_in(text, &.{ ".", "<", ">", "[", "]", "|", "&", "," })) return true;

    if (split.unsourced(emitter)) {
        if (walk.eql(text, "-")) return true;
    }

    if (!walk.eql(text, "=>")) return false;
    return bounds.read > 0;
}

fn returned_import(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(walk.eql(emitter.tokens[held].text(emitter.source), "import"));

    const after = emit.ahead_of(emitter, held) orelse return false;
    return emitter.tokens[after].is_punctuation(.paren_open);
}

fn returned_operand(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.tokens[close].is_punctuation(.paren_close));

    const held = emit.ahead_of(emitter, close) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);

    if (split.unsourced(emitter)) {
        if (walk.eql(text, "extends")) return true;
    }

    return word_in(text, &.{ "&", ".", "=>", "[", "|" });
}

fn nested_type(text: []const u8, depths: struct { angles: *u32, brackets: *u32 }) bool {
    assert(text.len <= std.math.maxInt(u32));

    const brackets_before = depths.brackets.*;

    if (walk.eql(text, "<")) {
        if (depths.angles.* == 0) return false;

        depths.angles.* -= 1;

        return true;
    }

    if (closes_angles(text)) {
        depths.angles.* += @intCast(text.len);

        return true;
    }

    if (walk.eql(text, "[")) {
        if (depths.brackets.* == 0) return false;

        depths.brackets.* -= 1;

        return true;
    }

    if (walk.eql(text, "]")) depths.brackets.* += 1;

    assert(depths.brackets.* >= brackets_before);

    return true;
}

fn closes_angles(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return false;

    for (text) |byte| {
        if (byte != '>') return false;
    }

    assert(text[0] == '>');

    return true;
}

pub fn parting(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    if (!emitter.policy.body_parts) return false;

    var scan = bounds.from;

    if (core.memo_option(emitter, .body_parting, bounds.from)) |hit| {
        if (hit.value) |held| scan = held;
    }

    assert(scan >= bounds.from);

    while (scan < bounds.to) : (scan += 1) {
        assert(scan < emitter.count);

        if (parts_after(emitter, .{ .open = bounds.from, .position = scan })) break;
    }

    if (scan < emitter.count) {
        core.memo_store_option(emitter, .body_parting, bounds.from, scan);
    }

    return scan < bounds.to;
}

pub fn parts(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.policy.body_parts) return false;
    if (!bodied_brace(emitter, position)) return false;

    const held = emit.ahead_of(emitter, position) orelse return false;

    assert(held > position);

    return emitter.tokens[held].kind != .block_end;
}

fn parts_after(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.open < emitter.count);

    if (parts(emitter, bounds.position)) return true;
    if (split.arms(emitter, bounds.position)) return true;
    if (ends_statement(emitter, .{ .open = bounds.open, .position = bounds.position })) return true;
    return tern.ternary_parted(emitter, bounds.position);
}

fn ends_statement(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.open < emitter.count);

    if (!bodied_brace(emitter, bounds.open)) return false;
    return parted_statement(emitter, bounds.position);
}

pub fn parted_by(emitter: *const Emitter, bounds: core.Bounds) u32 {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.source.len);

    return emitter.breaks.counted(.{ .from = bounds.from, .to = bounds.to });
}

pub fn parts_at(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < emitter.count);
    assert(step.position < emitter.count);

    const from = emitter.tokens[step.previous].end();
    const to = emitter.tokens[step.position].offset;

    return parted_by(emitter, .{ .from = from, .to = to }) > 0;
}

fn word_in(text: []const u8, words: []const []const u8) bool {
    assert(words.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(text, word)) return true;
    }

    return false;
}

pub fn parted_statement(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.policy.body_parts) return false;
    if (emitter.tokens[position].is_punctuation(.semicolon)) return true;
    return list.membered(emitter, position);
}

pub fn ends(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = emitter.nest[emitter.depth - 1];
    if (frame.close != position) return false;
    return parts(emitter, frame.open);
}

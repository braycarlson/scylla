const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../../syntax.zig").Token;
const access = @import("access.zig");
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const core = @import("emitter.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const forced = @import("forced.zig");
const hug = @import("hug.zig");
const ir = @import("../ir.zig");
const join = @import("join.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const list = @import("list.zig");
const merge = @import("merge.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;
const ChainRanking = struct { stop: u32, target: ?u32 };

pub const ChainSummary = struct {
    count: u32,
    first: u32,
    second: u32,
    target_rank: ?u32,
};

const MemberTrailStep = union(enum) {
    closed,
    dotted,
    looked_up: u32,
    passed,
    stopped,
};

const argument_head_max: u32 = 8;
const argument_scan_max: u32 = 64;
const arrow_junctions: []const []const u8 =
    &.{ "!=", "!==", "&&", "=", "==", "===", "??", "||" };

const arrow_operators: []const []const u8 =
    &.{ "!", "+", "-", "function", "new", "typeof", "void", "~" };

const await_operands: []const []const u8 = &.{ "!", "this", "super", "new" };
const await_operators: []const []const u8 = &.{ "...", "typeof", "void", "delete" };
const await_scan_max: u32 = 4096;
const await_tails: []const []const u8 = &.{ "!", "as", "satisfies", "instanceof", "in" };
const cast_words: []const []const u8 = &.{ "as", "satisfies" };
const chain_link_max: u32 = 32;
const left_scan_max: u32 = 64;
const member_lookup_max: u32 = 8;
const prefix_head_max: u32 = 8;
const for_words: []const []const u8 = &.{ "for", "await" };
const header_unary_words: []const []const u8 = &.{ "!", "-", "+", "~" };
const iterating_words: []const []const u8 = &.{ "of", "in" };

const chain_stops: []const []const u8 = &.{
    "await",
    "case",
    "delete",
    "in",
    "instanceof",
    "new",
    "return",
    "throw",
    "typeof",
    "void",
};

const blank_words: []const []const u8 = &.{
    "async",
    "catch",
    "default",
    "do",
    "else",
    "for",
    "from",
    "function",
    "get",
    "if",
    "let",
    "of",
    "set",
    "static",
    "switch",
    "while",
    "with",
    "yield",
};

const cast_open_columns: u32 = 2;

const prefix_led_words: []const []const u8 = &.{
    "!",
    "+",
    "-",
    "~",
    "await",
    "delete",
    "typeof",
    "void",
};

const typed_words: []const []const u8 = &.{
    "as",
    "extends",
    "implements",
    "infer",
    "is",
    "keyof",
    "satisfies",
};

fn member_trail(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var first: ?u32 = null;
    var scan = extent.stop;

    for (0..emitter.count) |_| {
        if (scan <= extent.head) return member_trail_ended(emitter, first, extent);

        switch (member_trail_step(emitter, scan)) {
            .closed => {
                if (member_targeted(emitter, extent)) return null;

                return member_trail_closed(
                    emitter,
                    first,
                    .{ .head = extent.head, .scan = scan },
                );
            },
            .dotted => first = scan,
            .looked_up => |open| {
                scan = open;

                if (emit.back_of(emitter, open)) |held| {
                    const held_text = emitter.tokens[held].text(emitter.source);

                    if (walk.eql(held_text, "?.")) scan = held;
                }
            },
            .passed => {},
            .stopped => return null,
        }

        scan = emit.back_of(emitter, scan) orelse return null;
    }

    return null;
}

fn member_trail_step(emitter: *const Emitter, scan: u32) MemberTrailStep {
    assert(scan < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const token = emitter.tokens[scan];

    if (emit.is_dot(emitter, scan)) return .dotted;
    if (token.is_punctuation(.paren_close)) return .closed;
    if (member_trail_lookup(emitter, scan, token)) |open| return .{ .looked_up = open };

    const stopped = !chain_start_worded(token.kind) and
        !walk.eql(token.text(emitter.source), "!");

    if (stopped) return .stopped;
    return .passed;
}

fn member_trail_lookup(emitter: *const Emitter, scan: u32, token: Token) ?u32 {
    assert(scan < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!token.is_punctuation(.bracket_close)) return null;
    return member_lookup(emitter, scan);
}

fn member_trail_ended(emitter: *const Emitter, first: ?u32, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);
    if (first) |held| assert(held < emitter.count);

    const dot = first orelse return null;
    const bare = member_bare(emitter, .{ .dot = dot, .stop = extent.stop }) and
        emit.back_of(emitter, dot) == extent.head;

    if (bare) {
        if (emitter.tokens[extent.head].kind == .identifier) {
            if (!member_indexing(emitter, extent)) return null;
        }

        const owned = walk.eql(emitter.tokens[extent.head].text(emitter.source), "this");

        if (owned) {
            const parted = member_tested(emitter, extent.stop) or
                slight_looped(emitter, extent.head);

            if (!parted) return null;
        }
    }

    if (!member_alone(emitter, extent)) return null;
    if (member_targeted(emitter, extent)) return null;
    return dot;
}

fn member_indexing(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    const open = emit.back_of(emitter, extent.head) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;
    if (emit.ahead_of(emitter, extent.stop) != emitter.brackets.close_of(open)) return false;
    if (walk.eql(emitter.tokens[extent.stop].text(emitter.source), "!")) return false;
    return list.bracket_lookup(emitter, open);
}

fn member_targeted(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    const open = emit.back_of(emitter, extent.head) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;
    if (emit.ahead_of(emitter, extent.stop) != emitter.brackets.close_of(open)) return false;
    if (!list.bracket_lookup(emitter, open)) return false;
    return merge.chain_assigned(emitter, open);
}

fn member_trail_closed(
    emitter: *const Emitter,
    first: ?u32,
    bounds: struct { head: u32, scan: u32 },
) ?u32 {
    assert(bounds.scan < emitter.count);
    assert(bounds.head <= bounds.scan);
    if (first) |held| assert(held < emitter.count);

    const open = emitter.brackets.open_of(bounds.scan) orelse return null;
    const dot = first orelse return null;
    const uncalled = !list.calling(emitter, open);

    if (uncalled) {
        if (open != bounds.head) return null;
    }

    return dot;
}

fn member_bare(emitter: *const Emitter, bounds: struct { dot: u32, stop: u32 }) bool {
    assert(bounds.dot <= bounds.stop);
    assert(bounds.stop < emitter.count);

    const name = emit.ahead_of(emitter, bounds.dot) orelse return false;
    if (name == bounds.stop) return true;

    const bang = emit.ahead_of(emitter, name) orelse return false;
    if (!walk.eql(emitter.tokens[bang].text(emitter.source), "!")) return false;

    var at = name;

    while (at <= bounds.stop) : (at += 1) {
        if (emit.is_dot(emitter, at)) return false;
    }

    return true;
}

fn member_lookup(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);

    const open = emitter.brackets.open_of(close) orelse return null;
    const before = emit.back_of(emitter, open) orelse return null;
    const token = emitter.tokens[before];

    assert(open < close);

    if (emit.is_dot(emitter, before)) return before;
    if (token.ends_a_value()) return open;
    if (walk.eql(token.text(emitter.source), "!")) return open;
    return null;
}

pub fn member_trimmed(emitter: *const Emitter, casted: ?u32, stop: u32) u32 {
    assert(stop < emitter.count);
    assert(emitter.count <= emitter.tokens.len);
    if (casted) |held| assert(held < emitter.count);

    if (casted != null) return lookup_trimmed(emitter, stop);
    return stop;
}

fn lookup_trimmed(emitter: *const Emitter, stop: u32) u32 {
    assert(stop < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var held = stop;

    for (0..member_lookup_max) |_| {
        if (!emitter.tokens[held].is_punctuation(.bracket_close)) break;

        const open = emitter.brackets.open_of(held) orelse break;
        if (!lookup_trimmed_numbered(emitter, .{ .held = held, .open = open })) break;

        const before = emit.back_of(emitter, open) orelse break;
        if (!emitter.tokens[before].ends_a_value()) break;

        held = before;
    }

    return held;
}

fn lookup_trimmed_numbered(emitter: *const Emitter, bounds: struct { held: u32, open: u32 }) bool {
    assert(bounds.open < bounds.held);
    assert(bounds.held < emitter.count);

    const inner = emit.ahead_of(emitter, bounds.open) orelse return false;
    if (emitter.tokens[inner].kind != .number) return false;
    return emit.ahead_of(emitter, inner) == bounds.held;
}

pub fn member_lefted(
    emitter: *const Emitter,
    equals: ?u32,
    bounds: struct { dot: u32, stop: u32 },
) bool {
    assert(bounds.dot <= bounds.stop);
    assert(bounds.stop < emitter.count);
    if (equals) |held| assert(held < emitter.count);

    if (emit.ahead_of(emitter, bounds.stop)) |held| {
        const assigned = emitter.tokens[held].is_punctuation(.assign) or
            own.compound_assign(emitter, held);

        if (assigned) return !member_lefted_bang(
            emitter,
            .{ .dot = bounds.dot, .stop = bounds.stop },
        );
    }

    const assign = equals orelse return false;
    if (member_tested(emitter, bounds.stop)) return false;
    if (declarator_left(emitter, assign)) return false;

    const left = emit.back_of(emitter, assign) orelse return true;
    if (emitter.tokens[left].kind != .identifier) return true;

    const held = emit.back_of(emitter, left) orelse return false;
    const kind = emitter.tokens[held].kind;

    if (emit.is_dot(emitter, held)) return true;
    if (!walk.is_close(kind)) return false;
    if (edge.header_closed(emitter, .{ .after = left, .close = held })) return false;
    return kind != .block_end;
}

fn member_tested(emitter: *const Emitter, stop: u32) bool {
    assert(stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const after = emit.ahead_of(emitter, stop) orelse return false;
    if (walk.eql(emitter.tokens[after].text(emitter.source), "?")) return true;
    return span.wrapping_operator(emitter, after);
}

fn member_lefted_bang(emitter: *const Emitter, bounds: struct { dot: u32, stop: u32 }) bool {
    assert(bounds.dot < bounds.stop);
    assert(bounds.stop < emitter.count);

    var at = bounds.dot + 1;

    while (at <= bounds.stop) : (at += 1) {
        if (!walk.eql(emitter.tokens[at].text(emitter.source), "!")) continue;

        const held = emit.back_of(emitter, at) orelse continue;
        if (emitter.tokens[held].kind == .identifier) return true;
    }

    return false;
}

fn declarator_left(emitter: *const Emitter, assign: u32) bool {
    assert(assign < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var depth: u32 = 0;
    var scan = assign;

    for (0..left_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];

        if (walk.is_close(token.kind)) {
            depth += 1;
        } else if (bind.bracket_opens(emitter, held)) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (declarator_word(token.text(emitter.source))) return true;
            if (token.is_punctuation(.comma)) return bind.declares_valued(emitter, assign);
            if (token.is_punctuation(.semicolon)) return false;
            if (token.is_punctuation(.assign)) return false;
        } else {}

        scan = held;
    }

    return false;
}

fn declarator_word(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (walk.eql(text, "const")) return true;
    if (walk.eql(text, "let")) return true;
    return walk.eql(text, "var");
}

pub fn member_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == core.wrap_depth_max) return;
    if (!emit.is_dot(emitter, position)) return;
    if (!emitter.policy.chain_simples) return;
    if (!member_grouped(emitter, position)) return;

    const close = emit.ahead_of(emitter, position) orelse return;

    if (member_chain_led(emitter, position)) {
        try emitter.document.push(.dedent);

        emitter.indent -= 1;
    }

    core.wrap_slot_reset(emitter, emitter.wraps_owed);

    emitter.wrapped[emitter.wraps_owed] = .{
        .close = close,
        .wrap = .membered,
        .depth = emitter.depth,
        .floor = 0,
        .start = position,
    };

    emitter.wraps_indent[emitter.wraps_owed] = emitter.indent;
    emitter.wraps_owed += 1;

    try emitter.document.push(.group_open);
    try line.opens_broken(emitter);
    try emitter.document.push(.soft_line);
}

pub fn comment_linked(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (emitter.tokens[step.position].kind != .comment) return false;
    if (!body.parts_at(emitter, step)) return false;

    const held = line.coding(emitter, step.position) orelse return false;
    if (!emit.is_dot(emitter, held)) return false;
    if (dot_commented(emitter, held)) return true;
    if (span.chain_broken(emitter, held)) return true;
    if (access.member_parted(emitter, held)) return true;
    if (!list.spreads(emitter)) return false;
    return span.chain_parts(emitter, .{ .position = held, .previous = step.position });
}

pub fn dot_commented(emitter: *const Emitter, dot: u32) bool {
    assert(dot < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const head = emitter.brackets.code_before(dot) orelse return false;
    var scan = head;

    while (scan < dot) {
        const next = emit.ahead_of(emitter, scan) orelse return false;
        if (next >= dot) return false;
        if (body.parts_at(emitter, .{ .position = next, .previous = scan })) return true;

        scan = next;
    }

    return false;
}

fn prefix_led(emitter: *const Emitter, bounds: struct { first: u32, head: u32 }) bool {
    assert(bounds.first <= bounds.head);
    assert(bounds.head < emitter.count);

    if (bounds.head - bounds.first > prefix_head_max) return false;

    var held = bounds.first;

    while (held < bounds.head) : (held += 1) {
        if (!worded(prefix_led_words, emitter.tokens[held].text(emitter.source))) return false;
    }

    return true;
}

pub fn dotted(emitter: *const Emitter) ?u32 {
    assert(emitter.line_first < emitter.count);
    assert(emitter.lined < core.line_level_max);

    if (!emitter.policy.chain_groups) return null;

    const led = dotted_led(emitter);

    if (!link_led(emitter, led)) return null;

    const head = wide.chain_head(emitter, led);
    var index = emitter.lined;

    for (0..core.line_level_max) |_| {
        index = if (index == 0) core.line_level_max - 1 else index - 1;

        const held = emitter.lines[index];
        if (held.start == 0) return null;

        const first = held.start - 1;
        if (first >= emitter.line_first) continue;
        if (first < head) return dotted_short(
            emitter,
            .{ .first = first, .head = head, .level = held.level },
        );

        if (link_led(emitter, first)) {
            if (wide.chain_head(emitter, first) == head) return @min(held.level, emitter.printed);
        }

        if (first == head) {
            if (head != emitter.line_before) return null;

            const deeper = held.level + 1;

            assert(deeper <= 2 * ir.indent_depth_max);

            return deeper;
        }
    }

    return null;
}

fn dotted_led(emitter: *const Emitter) u32 {
    assert(emitter.line_first < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return emitter.line_first;
    if (emitter.tokens[emitter.line_first].kind != .comment) return emitter.line_first;
    return line.coding(emitter, emitter.line_first) orelse emitter.line_first;
}

fn link_led(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emit.is_dot(emitter, position)) return true;
    if (!emitter.policy.chain_simples) return false;
    return lookup_link(emitter, position);
}

fn dotted_short(
    emitter: *const Emitter,
    bounds: struct { first: u32, head: u32, level: u32 },
) ?u32 {
    assert(bounds.first < bounds.head);
    assert(bounds.head < emitter.count);
    assert(bounds.level < std.math.maxInt(u32));

    if (prefix_led(emitter, .{ .first = bounds.first, .head = bounds.head })) {
        if (bounds.first == emitter.line_before) {
            assert(bounds.level + 1 < std.math.maxInt(u32));

            return bounds.level + 1;
        }

        return null;
    }

    const headed = dotted_headed(emitter, .{ .first = bounds.first, .head = bounds.head });

    if (!headed) {
        if (span.element_level(emitter, bounds.head)) |found| {
            assert(found + 1 < std.math.maxInt(u32));

            return found + 1;
        }

        if (link_declared(emitter, .{ .first = bounds.first, .head = bounds.head })) {
            assert(bounds.level + 1 < std.math.maxInt(u32));

            return bounds.level + 1;
        }

        if (link_sequenced(emitter, bounds.first)) {
            assert(bounds.level + 1 < std.math.maxInt(u32));

            return bounds.level + 1;
        }

        if (link_bodied(emitter, bounds.first)) {
            assert(bounds.level + 1 < std.math.maxInt(u32));

            return bounds.level + 1;
        }
    }

    if (headed) {
        assert(bounds.level + 1 < std.math.maxInt(u32));

        return bounds.level + 1;
    }

    return null;
}

fn dotted_headed(emitter: *const Emitter, bounds: struct { first: u32, head: u32 }) bool {
    assert(bounds.first < bounds.head);
    assert(bounds.head < emitter.count);

    if (bounds.head >= emitter.line_first) return false;
    if (emit.is_dot(emitter, bounds.head)) return false;
    if (emitter.depth == 0) return false;

    const open = line.frame(emitter).open;
    if (open < bounds.first) return false;
    if (open >= bounds.head) return false;
    return link_nested(emitter, .{ .first = bounds.first, .open = open });
}

fn link_bodied(emitter: *const Emitter, first: u32) bool {
    assert(first < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.header_parens) return false;
    if (first != emitter.line_before) return false;

    const previous = emitter.brackets.code_before(first) orelse return false;
    if (split.header_closes(emitter, previous)) return true;
    if (!line.word_is(emitter, previous, &.{ "do", "else" })) return false;

    const held = emit.back_of(emitter, previous) orelse return true;
    return !emit.is_dot(emitter, held);
}

fn link_declared(emitter: *const Emitter, bounds: struct { first: u32, head: u32 }) bool {
    assert(bounds.first <= bounds.head);
    assert(bounds.head < emitter.count);

    if (emitter.listed == 0) return false;
    if (bounds.first != emitter.line_before) return false;

    const binder = emitter.binders[emitter.listed - 1];
    if (binder.depth != emitter.depth) return false;
    if (binder.start > bounds.first) return false;
    if (bounds.head >= binder.stop) return false;
    if (!link_declared_valued(emitter, bounds.head)) return false;
    if (binder.start == bounds.first) return true;

    const comma = emit.back_of(emitter, bounds.first) orelse return false;
    return bind.opens_a_declarator(emitter, comma);
}

fn link_declared_valued(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const held = emit.back_of(emitter, head) orelse return false;
    return emitter.tokens[held].is_punctuation(.assign);
}

fn link_sequenced(emitter: *const Emitter, first: u32) bool {
    assert(first < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (first != emitter.line_before) return false;
    if (!emitter.policy.sequence_lines) return false;

    const held = emit.back_of(emitter, first) orelse return false;
    if (!emitter.tokens[held].is_punctuation(.comma)) return false;
    if (bind.sequence_wrapped(emitter)) return true;
    if (line.statement_level(emitter)) return true;
    return bind.sequence_grouped(emitter);
}

fn link_nested(emitter: *const Emitter, bounds: struct { first: u32, open: u32 }) bool {
    assert(bounds.first <= bounds.open);
    assert(bounds.open < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.first;

    while (scan < bounds.open) {
        if (tmpl.template_body(emitter, scan)) |stop| {
            if (stop >= bounds.open) {
                scan += 1;
            } else {
                scan = stop + 1;
            }

            continue;
        }

        if (!link_nested_step(emitter, scan, &depth)) return false;

        scan += 1;
    }

    return true;
}

fn link_nested_step(emitter: *const Emitter, scan: u32, depth: *u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const kind = emitter.tokens[scan].kind;
    const opens = link_nested_opens(emitter, scan, kind);
    const closes = walk.is_close(kind) or kind == .block_end;

    if (opens) {
        depth.* += 1;

        return true;
    }

    if (closes) {
        if (depth.* == 0) return false;

        depth.* -= 1;

        return true;
    }

    const commas = depth.* == 0 and kind.eql(.{ .punctuation = .comma });
    if (commas) return false;
    return true;
}

fn link_nested_opens(emitter: *const Emitter, scan: u32, kind: Token.Kind) bool {
    assert(scan < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (walk.is_open(kind)) return true;
    if (kind == .block_start) return true;
    return walk.substituting(emitter.source, emitter.tokens[scan]);
}

pub fn chain_cast_levels(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const level = chain_cast_level(emitter, position) orelse return;

    assert(level < emitter.indent);

    try line.level(emitter, level);
}

pub fn chain_cast_close(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (!emitter.tokens[position].is_punctuation(.paren_close)) return null;

    const open = emitter.brackets.open_of(position) orelse return null;
    const before = emit.back_of(emitter, open) orelse return null;
    const head = chain_cast_head(emitter, before) orelse return null;

    assert(open < position);
    assert(head < before);

    return line.level_at(emitter, head);
}

fn chain_cast_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const head = chain_cast_head(emitter, position) orelse return null;
    const level = line.level_at(emitter, head) orelse return null;

    assert(head < position);

    if (level < emitter.indent) return level;
    return null;
}

pub fn chain_cast_head(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    var cast = position;
    var steps: u32 = 0;

    while (steps < emitter.count) : (steps += 1) {
        assert(cast <= position);

        if (!worded(cast_words, emitter.tokens[cast].text(emitter.source))) return null;

        const first = span.line_opened(emitter, cast) orelse return null;
        if (!emit.is_dot(emitter, first)) return null;
        if (bracketed_since(emitter, .{ .from = first, .position = cast })) return null;

        const previous = emit.back_of(emitter, cast) orelse return null;

        if (chain_cast_again(emitter, .{ .first = first, .previous = previous })) |again| {
            assert(again < cast);

            cast = again;

            continue;
        }

        if (!chain_cast_linked(emitter, .{ .first = first, .previous = previous })) return null;

        const head = chain_start(emitter, first) orelse return null;
        if (head < first) return head;
        return null;
    }

    return null;
}

fn chain_cast_again(emitter: *const Emitter, bounds: struct { first: u32, previous: u32 }) ?u32 {
    assert(bounds.first < emitter.count);
    assert(bounds.previous < emitter.count);

    const held = emit.back_of(emitter, bounds.previous) orelse return null;
    const casted = worded(cast_words, emitter.tokens[held].text(emitter.source));
    const dot_previous = emitter.tokens[bounds.previous].is_punctuation(.dot);

    if (!casted) return null;
    if (dot_previous) return null;
    if (held < bounds.first) return null;
    return held;
}

fn chain_cast_linked(emitter: *const Emitter, bounds: struct { first: u32, previous: u32 }) bool {
    assert(bounds.first < emitter.count);
    assert(bounds.previous < emitter.count);

    const kind = emitter.tokens[bounds.previous].kind;

    if (walk.is_close(kind)) {
        const open = emitter.brackets.open_of(bounds.previous) orelse return false;

        assert(open < bounds.previous);

        return open >= bounds.first;
    }

    if (kind != .identifier) return false;

    const dot = emit.back_of(emitter, bounds.previous) orelse return false;
    if (dot < bounds.first) return false;
    return emit.is_dot(emitter, dot);
}

fn bracketed_since(emitter: *const Emitter, bounds: struct { from: u32, position: u32 }) bool {
    assert(bounds.from <= bounds.position);
    assert(bounds.position < emitter.count);

    var scan = bounds.position;

    for (0..emitter.count) |_| {
        const before = emit.back_of(emitter, scan) orelse return false;
        if (before < bounds.from) return false;

        const kind = emitter.tokens[before].kind;

        if (walk.is_close(kind)) {
            scan = emitter.brackets.open_of(before) orelse return false;

            continue;
        }

        if (walk.is_open(kind)) return true;

        assert(before < scan);

        scan = before;
    }

    return false;
}

pub fn chain_start(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (chain_typed(emitter, position)) return null;

    const head = if (core.memo_option(emitter, .chain_start, position)) |held|
        held.value
    else
        chain_start_scan(emitter, position);

    core.memo_store_option(emitter, .chain_start, position, head);

    return chain_start_found(.{ .head = head orelse return null, .position = position });
}

fn chain_start_scan(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    var head = position;
    var scan = position;

    for (0..emitter.count) |_| {
        assert(head <= position);

        if (head == scan) {
            if (core.memo_option(emitter, .chain_start, scan)) |held| return held.value;
        }

        const before = emit.back_of(emitter, scan) orelse return head;
        const kind = emitter.tokens[before].kind;
        const closed = walk.is_close(kind);
        const ended = emitter.policy.chain_simples and kind == .block_end;
        const worded_scan = chain_start_worded(emitter.tokens[scan].kind);
        const bodied = emitter.policy.chain_simples and closed and worded_scan;

        if (ended) return head;
        if (bodied) return head;

        if (closed) {
            if (edge.header_closed(emitter, .{ .after = scan, .close = before })) return head;

            scan = emitter.brackets.open_of(before) orelse return null;
            head = scan;

            continue;
        }

        if (chain_start_angle(emitter, before)) |open| {
            scan = open;
            head = open;

            continue;
        }

        const carried =
            chain_start_carried(emitter, .{ .before = before, .head = head, .scan = scan });

        if (kind == .comment) {
            scan = before;

            continue;
        }

        if (!carried) return head;

        scan = before;
        head = before;
    }

    return null;
}

fn chain_start_found(bounds: struct { head: u32, position: u32 }) ?u32 {
    assert(bounds.head <= bounds.position);
    assert(bounds.position < std.math.maxInt(u32));

    if (bounds.head < bounds.position) return bounds.head;
    return null;
}

fn chain_start_worded(kind: Token.Kind) bool {
    if (kind == .comment) return false;

    const result = kind == .identifier or kind == .keyword;

    if (result) assert(kind != .comment);
    if (kind == .punctuation) assert(!result);

    return result;
}

fn chain_start_angle(emitter: *const Emitter, before: u32) ?u32 {
    assert(before < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const text = emitter.tokens[before].text(emitter.source);

    if (!emitter.policy.chain_simples) return null;
    if (text.len == 0) return null;

    for (text) |byte| {
        if (byte != '>') return null;
    }

    return join.angle_head(emitter, before);
}

fn chain_start_carried(
    emitter: *const Emitter,
    bounds: struct { before: u32, head: u32, scan: u32 },
) bool {
    assert(bounds.before < bounds.scan);
    assert(bounds.head <= emitter.count);

    const kind = emitter.tokens[bounds.before].kind;
    const text = emitter.tokens[bounds.before].text(emitter.source);

    if (kind == .string) {
        if (bounds.head != bounds.scan) return false;
        return emit.is_dot(emitter, bounds.scan);
    }

    if (chain_start_worded(kind)) {
        const inherited = split.unsourced(emitter) and walk.eql(text, "extends");
        const stopped = inherited or worded(chain_stops, text);
        const membered = chain_start_member(emitter, bounds.before);
        const free = !stopped or membered;

        if (free) {
            if (chain_attached(
                emitter,
                .{ .head = bounds.head, .word = bounds.before },
            )) return true;
        }
    }

    if (walk.eql(text, "!")) {
        if (!unary_not(emitter, bounds.before)) return true;
    }

    return emit.is_dot(emitter, bounds.before);
}

fn chain_start_member(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);

    const held = emit.back_of(emitter, before) orelse return false;

    assert(held < before);

    return emit.is_dot(emitter, held);
}

fn chain_typed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emitter.policy.type_words.len == 0) return false;
    if (emitter.typed) return true;

    var scan = position;

    for (0..emitter.count) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];

        assert(held < scan);

        if (worded(cast_words, token.text(emitter.source))) return true;

        if (token.kind != .identifier) {
            if (!emit.is_dot(emitter, held)) return false;
        }

        scan = held;
    }

    return false;
}

fn chain_named(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (chain_start_member(emitter, word)) return true;
    if (emitter.tokens[word].kind != .identifier) return false;
    return !worded(blank_words, emitter.tokens[word].text(emitter.source));
}

fn chain_attached(emitter: *const Emitter, bounds: struct { head: u32, word: u32 }) bool {
    assert(bounds.word < emitter.count);
    assert(bounds.head < emitter.count);

    const token = emitter.tokens[bounds.head];
    const typed = worded(typed_words, emitter.tokens[bounds.word].text(emitter.source));
    if (typed) return true;
    if (emit.is_dot(emitter, bounds.head)) return true;
    if (walk.eql(token.text(emitter.source), "!")) return true;

    const joined = emitter.tokens[bounds.word].end() == token.offset or
        chain_named(emitter, bounds.word);

    if (!joined) return false;
    if (walk.is_open(token.kind)) return true;
    if (token.kind == .string) return true;
    return walk.eql(token.text(emitter.source), "<");
}

fn unary_not(emitter: *const Emitter, bang: u32) bool {
    assert(bang < emitter.count);

    const held = emit.back_of(emitter, bang) orelse return true;
    const token = emitter.tokens[held];

    assert(held < bang);

    if (!token.ends_a_value()) return true;
    return token.end() < emitter.tokens[bang].offset;
}

pub fn angle_membered(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (join.angle_head(emitter, close)) |open| {
        if (emit.back_of(emitter, open)) |name| {
            if (emit.back_of(emitter, name)) |held| {
                if (emit.is_dot(emitter, held)) return true;
            }
        }
    }

    const open = emit.ahead_of(emitter, close) orelse return false;

    assert(open > close);

    return list.signature_opens(emitter, open);
}

pub fn chain_grouped(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emit.is_dot(emitter, step.position)) return false;
    if (!chain_called(emitter, step.position)) return false;

    var name = step.previous;

    for (0..emitter.count) |_| {
        if (emitter.tokens[name].kind != .identifier) return false;

        const dot = emit.back_of(emitter, name) orelse return false;
        if (!emit.is_dot(emitter, dot)) return false;

        const before = emit.back_of(emitter, dot) orelse return false;

        if (emitter.tokens[before].is_punctuation(.paren_close)) {
            return chain_grouped_called(emitter, before);
        }

        name = before;
    }

    return false;
}

fn chain_grouped_called(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const open = emitter.brackets.open_of(before) orelse return false;
    if (!list.calling(emitter, open)) return false;

    const callee = emit.back_of(emitter, open) orelse return false;
    if (emitter.tokens[callee].kind != .identifier) return false;

    const held = emit.back_of(emitter, callee) orelse return false;
    return emit.is_dot(emitter, held);
}

pub fn chain_singled(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emit.is_dot(emitter, position)) return false;

    const head = chain_start(emitter, position) orelse return false;
    const stop = chain_stop(emitter, head) orelse return false;
    if (position > chain_last(emitter, .{ .head = head, .stop = stop })) return false;
    if (chain_commented(emitter, .{ .head = head, .stop = stop })) return false;

    const summary = chain_groups(emitter, .{ .head = head, .stop = stop }, .{ .target = null });
    const merged = merge.chain_merges(
        emitter,
        .{ .groups = summary.count, .head = head },
        summary.first,
    );
    const cutoff: u32 = if (merged) 3 else 2;

    if (summary.count == 0) return false;
    return summary.count < cutoff;
}

pub fn hugs_open(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var count: u32 = 0;

    for (emitter.nest[0..emitter.depth]) |frame| {
        if (frame.spread == null) continue;
        if (frame.hugged == 0) continue;
        if (frame.hugged > position) continue;

        count += 1;
    }

    assert(count <= emitter.depth);

    return count;
}

pub fn chain_closes(emitter: *Emitter, position: u32, closing: bool) error{Overflow}!void {
    assert(position < emitter.count);

    if (closing) {
        if (await_chain_end(emitter, .{ .close = position, .open = emitter.closed.open })) |end| {
            const owed = emitter.chain_owed < core.wrap_depth_max;

            if (owed) {
                emitter.chain_ends[emitter.chain_owed] = end;
                emitter.chain_owed += 1;

                return;
            }
        }

        if (!list.pattern_shares(emitter, position)) try emitter.document.push(.group_close);
    }

    while (emitter.chain_owed > 0) {
        if (emitter.chain_ends[emitter.chain_owed - 1] > position) break;

        emitter.chain_owed -= 1;

        try emitter.document.push(.group_close);
    }

    assert(emitter.chain_owed <= core.wrap_depth_max);
}

fn await_chain_end(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return null;
    if (list.calling(emitter, pair.open)) return null;

    const word = emit.ahead_of(emitter, pair.open) orelse return null;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "await")) return null;
    if (await_operand_end(emitter, word) != pair.close) return null;

    const end = await_group_end(emitter, pair.close) orelse return null;
    const held = await_enclosing(emitter, pair.open) orelse return null;

    assert(end > pair.close);

    if (!await_parenthesized(emitter, held)) return null;
    return end;
}

fn await_operand_end(emitter: *const Emitter, word: u32) ?u32 {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = emit.ahead_of(emitter, word) orelse return null;

    for (0..await_scan_max) |_| {
        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or walk.substituting(emitter.source, token);

        if (opens) {
            scan = join.closing_of(emitter, scan) orelse return null;
        } else {
            if (!await_linked(emitter, scan)) return scan;
        }

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

fn await_linked(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];

    switch (token.kind) {
        .comment, .identifier, .number, .string => return true,
        .block_end, .block_start, .keyword, .newline, .punctuation => {},
    }

    if (emit.is_dot(emitter, position)) return true;
    return worded(await_operands, token.text(emitter.source));
}

fn await_group_end(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var named = false;
    var scan = close;

    for (0..chain_link_max) |_| {
        const dot = emit.ahead_of(emitter, scan) orelse return null;
        if (!emit.is_dot(emitter, dot)) break;

        const name = emit.ahead_of(emitter, dot) orelse return null;
        const kind = emitter.tokens[name].kind;
        const worded_name = kind == .identifier or kind == .keyword;
        if (!worded_name) return null;

        named = true;
        scan = name;
    }

    const open = emit.ahead_of(emitter, scan) orelse return null;

    if (!named) return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const end = emitter.brackets.close_of(open) orelse return null;
    const held = emit.ahead_of(emitter, end) orelse return end;
    const token = emitter.tokens[held];

    if (emit.is_dot(emitter, held)) return null;
    if (token.kind == .string) return null;
    if (walk.eql(token.text(emitter.source), "!")) return null;
    if (token.opens_a_group()) return null;
    return end;
}

fn await_enclosing(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var covered = true;
    var scan = open;

    for (0..await_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const token = emitter.tokens[held];

        assert(held < scan);

        if (walk.is_close(token.kind)) {
            scan = emitter.brackets.open_of(held) orelse return null;

            continue;
        }

        const opens = walk.is_open(token.kind) or walk.substituting(emitter.source, token);

        if (opens) {
            if (token.kind == .block_start) {
                if (emit.bodied(emitter, held)) return null;
            }

            covered = true;
            scan = held;

            continue;
        }

        const text = token.text(emitter.source);

        if (walk.eql(text, "await")) {
            if (covered) return held;
        }

        if (walk.eql(text, ";")) return null;

        covered = covered and await_linked(emitter, held);
        scan = held;
    }

    return null;
}

fn await_parenthesized(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var after = await_operand_end(emitter, word) orelse return false;
    var before = emit.back_of(emitter, word);

    for (0..await_scan_max) |_| {
        const open = before orelse break;
        if (!await_parenthesized_open(emitter, .{ .after = after, .open = open })) break;

        const ahead = emit.ahead_of(emitter, after) orelse return false;

        before = emit.back_of(emitter, open);
        after = ahead;
    }

    if (before) |held| {
        if (await_parenthesized_operated(emitter, held)) return true;
    }

    return await_parenthesized_after(emitter, after);
}

fn await_parenthesized_open(
    emitter: *const Emitter,
    bounds: struct { after: u32, open: u32 },
) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.after < emitter.count);

    if (!emitter.tokens[bounds.open].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, bounds.open)) return false;
    if (split.headed(emitter, bounds.open)) return false;
    return emitter.brackets.close_of(bounds.open) == bounds.after;
}

fn await_parenthesized_operated(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (call.unary_at(emitter, held)) return true;
    if (span.wrapping_operator(emitter, held)) return true;
    return worded(await_operators, emitter.tokens[held].text(emitter.source));
}

fn await_parenthesized_after(emitter: *const Emitter, after: u32) bool {
    assert(after < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[after];
    const text = token.text(emitter.source);

    if (emit.is_dot(emitter, after)) return true;
    if (span.wrapping_operator(emitter, after)) return true;
    if (token.kind == .string) return true;
    if (token.opens_a_group()) return true;
    if (worded(await_tails, text)) return true;
    if (!walk.eql(text, "?")) return false;
    return !tern.optional(emitter, after);
}

pub fn chain_linked(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (emit.is_dot(emitter, position)) return true;
    return lookup_link(emitter, position);
}

fn lookup_link(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;

    const close = emitter.brackets.close_of(open) orelse return false;
    const called = lookup_called(emitter, open);
    const numeric = lookup_numeric(emitter, .{ .close = close, .open = open });

    assert(close > open);

    if (!called) return false;
    if (numeric) return false;
    return emit.ahead_of(emitter, open) != close;
}

pub fn lookup_head(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    return lookup_link(emitter, open);
}

fn lookup_called(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    var held = emit.back_of(emitter, open) orelse return false;

    assert(held < open);

    if (emitter.policy.chain_simples) {
        if (walk.eql(emitter.tokens[held].text(emitter.source), "!")) {
            held = emit.back_of(emitter, held) orelse return false;
        }
    }

    if (!emitter.tokens[held].is_punctuation(.paren_close)) return false;

    const paren = emitter.brackets.open_of(held) orelse return false;
    return list.calling(emitter, paren);
}

fn lookup_numeric(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const held = emit.ahead_of(emitter, pair.open) orelse return false;
    if (emitter.tokens[held].kind != .number) return false;
    return emit.ahead_of(emitter, held) == pair.close;
}

fn worded(words: []const []const u8, text: []const u8) bool {
    assert(words.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(word, text)) return true;
    }

    return false;
}

pub fn line_led(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.lined < core.line_level_max);

    var index = emitter.lined;

    for (0..core.line_level_max) |_| {
        index = if (index == 0) core.line_level_max - 1 else index - 1;

        const held = emitter.lines[index];
        if (held.start == 0) return null;

        if (held.start - 1 <= position) {
            assert(held.level + emitter.leds[index] < std.math.maxInt(u32));

            return held.level + emitter.leds[index];
        }
    }

    return null;
}

pub fn chain_headline(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.end <= emitter.count);

    if (!emitter.policy.chain_simples) return bounds.end;

    const extent: core.Extent = .{ .head = bounds.head, .stop = bounds.end };

    if (core.memo_extent(emitter, .chain_headline, extent)) |held| {
        return held.value orelse bounds.end;
    }

    const headline = chain_headline_scan(
        emitter,
        .{ .end = bounds.end, .head = bounds.head },
    );

    core.memo_store_extent(emitter, .chain_headline, extent, headline);

    return headline;
}

fn chain_headline_scan(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.end <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.head;

    while (scan < bounds.end) : (scan += 1) {
        if (depth == 0) {
            if (chain_headline_generic(emitter, scan)) |found| return found;
        }

        if (arguments_typed(emitter, scan)) |end| {
            if (!forced.within(emitter, .{ .from = scan, .to = end })) {
                scan = end;

                continue;
            }

            if (depth == 0) return chain_headline_typed(emitter, .{ .angle = scan, .close = end });
        }

        const kind = emitter.tokens[scan].kind;

        if (chain_headline_at(
            emitter,
            .{ .depth = depth, .end = bounds.end, .head = bounds.head, .scan = scan },
        )) |found| return found;

        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else {}
    }

    return bounds.end;
}

fn chain_headline_at(
    emitter: *const Emitter,
    bounds: struct { depth: u32, end: u32, head: u32, scan: u32 },
) ?u32 {
    assert(bounds.head <= bounds.scan);
    assert(bounds.scan < bounds.end);

    if (bounds.depth == 0) {
        if (chain_headline_lookup(
            emitter,
            .{ .end = bounds.end, .head = bounds.head, .scan = bounds.scan },
        )) return bounds.scan;
        if (chain_headline_cast(emitter, bounds.scan)) return bounds.scan;
        if (chain_headline_recalled(
            emitter,
            .{ .head = bounds.head, .open = bounds.scan },
        )) return bounds.scan;
    }

    if (chain_headline_braced(emitter, bounds.scan)) {
        if (chain_headline_list(
            emitter,
            .{ .curly = bounds.scan, .head = bounds.head },
        )) |open| return open;
        if (chain_headline_enclosed(
            emitter,
            .{ .curly = bounds.scan, .head = bounds.head },
        )) |open| return open;
        return call.chain_hugged_head(emitter, bounds.scan) orelse bounds.scan;
    }

    const lined = chain_headline_commented(emitter, bounds.scan) or
        chain_headline_matrix(emitter, bounds.scan);

    if (lined) {
        return chain_headline_list(emitter, .{ .curly = bounds.scan, .head = bounds.head }) orelse
            chain_headline_enclosed(emitter, .{ .curly = bounds.scan, .head = bounds.head }) orelse
            bounds.scan;
    }

    if (chain_headline_composed(
        emitter,
        .{ .end = bounds.end, .head = bounds.head, .scan = bounds.scan },
    )) {
        return chain_headline_list(emitter, .{ .curly = bounds.scan, .head = bounds.head }) orelse
            bounds.scan;
    }

    if (chain_template_list(
        emitter,
        .{ .end = bounds.end, .head = bounds.head, .scan = bounds.scan },
    )) |open| return open;
    if (chain_headline_argued(
        emitter,
        .{ .end = bounds.end, .head = bounds.head, .scan = bounds.scan },
    )) return bounds.scan;

    const arrow = walk.eql(emitter.tokens[bounds.scan].text(emitter.source), "=>");

    if (arrow) {
        if (arrow_body_hardened(emitter, .{ .arrow = bounds.scan, .end = bounds.end })) {
            return chain_headline_arrow(emitter, .{ .curly = bounds.scan, .head = bounds.head });
        }
    }

    return null;
}

fn chain_headline_arrow(emitter: *const Emitter, bounds: struct { curly: u32, head: u32 }) u32 {
    assert(bounds.head < bounds.curly);
    assert(bounds.curly < emitter.count);

    if (arrow_body_unhugged(emitter, bounds.curly)) |open| {
        if (open > bounds.head) return open;
    }

    return chain_headline_list(emitter, .{ .curly = bounds.curly, .head = bounds.head }) orelse
        chain_headline_enclosed(emitter, .{ .curly = bounds.curly, .head = bounds.head }) orelse
        bounds.curly;
}

fn chain_headline_ends(emitter: *const Emitter, bounds: struct { close: u32, end: u32 }) bool {
    assert(bounds.close < emitter.count);
    assert(bounds.end <= emitter.count);

    if (bounds.close == bounds.end) return true;
    return emit.ahead_of(emitter, bounds.close) == bounds.end;
}

fn chain_headline_lookup(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32, scan: u32 },
) bool {
    assert(bounds.head <= bounds.scan);
    assert(bounds.scan < bounds.end);

    if (bounds.scan <= bounds.head) return false;
    if (!emitter.tokens[bounds.scan].is_punctuation(.bracket_open)) return false;

    const close = join.closing_of(emitter, bounds.scan) orelse return false;
    if (!chain_headline_ends(emitter, .{ .close = close, .end = bounds.end })) return false;
    return list.bracket_grouped(emitter, .{ .close = close, .open = bounds.scan });
}

fn chain_headline_cast(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    if (emitter.tokens[scan].kind != .block_start) return false;

    const before = emit.back_of(emitter, scan) orelse return false;

    assert(before < scan);

    if (!worded(cast_words, emitter.tokens[before].text(emitter.source))) return false;

    const after = emit.ahead_of(emitter, scan) orelse return false;
    return emitter.tokens[after].kind != .block_end;
}

fn chain_headline_typed(emitter: *const Emitter, bounds: struct { angle: u32, close: u32 }) u32 {
    assert(bounds.angle < bounds.close);
    assert(bounds.close < emitter.count);

    const head = emit.ahead_of(emitter, bounds.angle) orelse return bounds.angle;
    if (emitter.tokens[head].kind != .block_start) return bounds.angle;

    const hugged = join.angle_hugged(emitter, .{ .close = bounds.close, .head = head });
    return if (hugged) head else bounds.angle;
}

fn chain_headline_generic(emitter: *const Emitter, angle: u32) ?u32 {
    assert(angle < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[angle].text(emitter.source), "<")) return null;

    const word = chain_headline_generic_word(emitter, angle) orelse return null;
    if (!casts_at(emitter, word)) return null;

    const close = join.angle_close(emitter, angle) orelse return null;
    const head = emit.ahead_of(emitter, angle) orelse return null;
    if (head >= close) return null;

    if (emitter.tokens[head].kind == .block_start) {
        const blank = emit.ahead_of(emitter, head) == emit.back_of(emitter, close);
        return if (blank) null else head;
    }

    if (join.angle_hugged(emitter, .{ .close = close, .head = head })) return null;
    return angle;
}

fn chain_headline_generic_word(emitter: *const Emitter, angle: u32) ?u32 {
    assert(angle < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = emit.back_of(emitter, angle) orelse return null;

    for (0..chain_link_max) |_| {
        const before = emit.back_of(emitter, scan) orelse return null;
        if (!emit.is_dot(emitter, before)) return before;

        scan = emit.back_of(emitter, before) orelse return null;
    }

    return null;
}

fn chain_headline_braced(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    if (emitter.tokens[scan].kind != .block_start) return false;

    const objected = body.bodied_brace(emitter, scan) or chain_headline_object(emitter, scan);
    if (!objected) return false;

    const held = emit.ahead_of(emitter, scan) orelse return false;

    assert(held > scan);

    return emitter.tokens[held].kind != .block_end;
}

fn chain_headline_object(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.tokens[scan].kind == .block_start);

    if (!call.object_parted(emitter, scan)) return false;
    return !sole_parameter_type(emitter, scan);
}

fn chain_headline_matrix(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[scan].is_punctuation(.bracket_open)) return false;

    const close = join.closing_of(emitter, scan) orelse return false;
    return span.spread_matrix(emitter, .{ .close = close, .open = scan });
}

fn chain_headline_commented(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    const called = emitter.tokens[scan].is_punctuation(.paren_open);

    if (!called) {
        if (!emitter.tokens[scan].is_punctuation(.bracket_open)) return false;
    }

    const close = join.closing_of(emitter, scan) orelse return false;

    assert(close > scan);

    var at = scan + 1;

    while (at < close) : (at += 1) {
        const token = emitter.tokens[at];

        if (token.kind == .comment) {
            if (std.mem.startsWith(u8, token.text(emitter.source), "//")) return true;
        }

        if (called) {
            if (bind.bracket_opens(emitter, at)) at = join.closing_of(emitter, at) orelse at;
            if (walk.eql(token.text(emitter.source), "=>")) return false;
        }
    }

    return false;
}

fn chain_headline_composed(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32, scan: u32 },
) bool {
    assert(bounds.head <= bounds.scan);
    assert(bounds.scan < bounds.end);

    if (!walk.is_open(emitter.tokens[bounds.scan].kind)) return false;
    if (bounds.scan <= bounds.head) return false;

    const close = join.closing_of(emitter, bounds.scan) orelse return false;
    if (close > bounds.end) return false;
    return call.composed_arguments(emitter, bounds.scan);
}

fn chain_headline_recalled(emitter: *const Emitter, bounds: struct { head: u32, open: u32 }) bool {
    assert(bounds.head <= bounds.open);
    assert(bounds.open < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[bounds.open].is_punctuation(.paren_open)) return false;

    const callee = emit.back_of(emitter, bounds.open) orelse return false;
    if (!emitter.tokens[callee].is_punctuation(.paren_close)) return false;

    const close = join.closing_of(emitter, bounds.open) orelse return false;
    if (emit.ahead_of(emitter, bounds.open) == close) return false;
    return chain_stop(emitter, bounds.head) == close;
}

fn chain_headline_argued(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32, scan: u32 },
) bool {
    assert(bounds.head <= bounds.scan);
    assert(bounds.scan < bounds.end);

    if (!emitter.tokens[bounds.scan].is_punctuation(.paren_open)) return false;
    if (bounds.scan <= bounds.head) return false;

    const close = join.closing_of(emitter, bounds.scan) orelse return false;
    if (!chain_headline_ends(emitter, .{ .close = close, .end = bounds.end })) return false;
    return arguments_chained(emitter, .{ .close = close, .open = bounds.scan });
}

fn chain_template_list(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32, scan: u32 },
) ?u32 {
    assert(bounds.head <= bounds.scan);
    assert(bounds.scan < bounds.end);

    if (bounds.scan <= bounds.head) return null;

    const stop = tmpl.template_body(emitter, bounds.scan) orelse return null;
    if (stop > bounds.end) return null;

    const from = emitter.tokens[bounds.scan].offset;
    const to = emitter.tokens[stop].end();
    if (body.parted_by(emitter, .{ .from = from, .to = to }) == 0) return null;

    const open = chain_headline_list(emitter, .{ .curly = bounds.scan, .head = bounds.head }) orelse
        return null;
    const close = join.closing_of(emitter, open) orelse return null;
    if (!chain_headline_ends(emitter, .{ .close = close, .end = bounds.end })) return null;
    return open;
}

fn arguments_chained(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var start = arguments_chained_start(emitter, .{ .close = pair.close, .position = pair.open });

    for (0..argument_scan_max) |_| {
        const from = start orelse return false;
        const to = call.argument_end(emitter, .{ .close = pair.close, .from = from });
        if (arguments_chained_at(emitter, .{ .from = from, .to = to })) return true;

        start = arguments_chained_start(emitter, .{ .close = pair.close, .position = to });
    }

    return false;
}

pub fn argument_started_last(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var last: ?u32 = null;
    var start = arguments_chained_start(emitter, .{ .close = pair.close, .position = pair.open });

    for (0..argument_scan_max) |_| {
        const from = start orelse return last;
        const to = call.argument_end(emitter, .{ .close = pair.close, .from = from });

        last = from;
        start = arguments_chained_start(emitter, .{ .close = pair.close, .position = to });
    }

    return null;
}

fn arguments_chained_start(emitter: *const Emitter, cursor: core.Cursor) ?u32 {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    const held = emit.ahead_of(emitter, cursor.position) orelse return null;
    if (held < cursor.close) return held;
    return null;
}

fn arguments_chained_at(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);

    var head = bounds.from;

    if (walk.eql(emitter.tokens[bounds.from].text(emitter.source), "...")) {
        const held = emit.ahead_of(emitter, bounds.from) orelse return false;
        if (held > bounds.to) return false;

        head = held;
    }

    const token = emitter.tokens[head];
    const named = token.kind == .identifier or walk.eql(token.text(emitter.source), "this");
    if (!named) return false;

    const stop = chain_stop(emitter, head) orelse return false;
    if (stop > bounds.to) return false;
    return call.chain_composed(emitter, .{ .head = head, .stop = stop });
}

fn arrow_body_hardened(emitter: *const Emitter, bounds: struct { arrow: u32, end: u32 }) bool {
    assert(bounds.arrow < emitter.count);
    assert(bounds.end <= emitter.count);

    var start = arrow_body_head(emitter, .{ .arrow = bounds.arrow, .end = bounds.end }) orelse
        return false;

    if (walk.eql(emitter.tokens[start].text(emitter.source), "async")) {
        if (emit.ahead_of(emitter, start)) |held| start = held;
    }

    if (emit.roled(emitter, start, brace.role_jsx)) {
        const close = span.jsx_body(emitter, start) orelse return false;
        return call.chain_hardened(emitter, .{ .from = start, .to = close });
    }

    if (arrow_body_opened(emitter, start)) {
        if (!arrow_body_casted(emitter, start)) return false;
    }

    return arrow_body_scan(emitter, .{ .end = bounds.end, .start = start });
}

fn arrow_argument_end(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.tokens[close].is_punctuation(.paren_close));

    const last = emit.back_of(emitter, close) orelse return null;
    return if (emitter.tokens[last].is_punctuation(.comma)) last else close;
}

fn arrow_body_unhugged(emitter: *const Emitter, arrow: u32) ?u32 {
    assert(arrow < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = bind.enclosing_open(emitter, arrow) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    const head = emit.ahead_of(emitter, arrow) orelse return null;
    const end = arrow_argument_end(emitter, close) orelse return null;
    const last = emit.back_of(emitter, end) orelse return null;
    var operated = line.word_is(emitter, head, arrow_operators);
    var scan = head;

    while (scan < end) {
        if (emitter.tokens[scan].is_punctuation(.comma)) return null;
        if (line.word_is(emitter, scan, &.{"=>"})) return null;

        if (line.word_is(emitter, scan, &.{"?"})) {
            if (!tern.optional(emitter, scan)) return null;
        }

        if (casts_at(emitter, scan)) operated = true;
        if (line.word_is(emitter, scan, arrow_junctions)) operated = true;

        const opens = walk.is_open(emitter.tokens[scan].kind);
        const passed = if (opens) join.closing_of(emitter, scan) orelse return null else scan;
        scan = emit.ahead_of(emitter, passed) orelse return null;
    }

    if (operated) return open;
    if (emitter.tokens[last].is_punctuation(.paren_close)) return null;
    if (emitter.tokens[last].kind != .identifier) return null;
    return open;
}

fn arrow_body_casted(emitter: *const Emitter, start: u32) bool {
    assert(start < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[start];
    const literal = token.kind == .block_start or token.is_punctuation(.bracket_open);
    if (!literal) return false;

    var held = join.closing_of(emitter, start) orelse return false;

    for (0..emitter.count) |_| {
        held = emit.ahead_of(emitter, held) orelse return false;
        if (!emitter.tokens[held].is_punctuation(.paren_close)) break;
    }

    return casts_at(emitter, held);
}

pub fn arrow_elemental(emitter: *const Emitter, bounds: struct { arrow: u32, end: u32 }) bool {
    assert(bounds.arrow < bounds.end);
    assert(bounds.end <= emitter.count);

    if (!walk.eql(emitter.tokens[bounds.arrow].text(emitter.source), "=>")) return false;

    const start = arrow_body_head(emitter, .{ .arrow = bounds.arrow, .end = bounds.end }) orelse
        return false;

    return emit.roled(emitter, start, brace.role_jsx);
}

fn arrow_body_head(emitter: *const Emitter, bounds: struct { arrow: u32, end: u32 }) ?u32 {
    assert(bounds.arrow < emitter.count);
    assert(bounds.end <= emitter.count);

    var start = emit.ahead_of(emitter, bounds.arrow) orelse return null;
    if (start >= bounds.end) return null;

    while (arrow_body_parenthesized(emitter, start)) {
        const inner = emit.ahead_of(emitter, start) orelse return null;

        assert(inner > start);
        start = inner;
    }

    return start;
}

fn arrow_body_parenthesized(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.tokens[position].is_punctuation(.paren_open)) return false;
    return !chain_signature_at(emitter, position);
}

fn arrow_body_opened(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const token = emitter.tokens[position];
    if (token.kind == .block_start) return true;
    if (token.is_punctuation(.bracket_open)) return true;
    if (tmpl.spanned_unit(emitter, position) != null) return true;
    if (chain_signature_at(emitter, position)) return true;
    if (walk.eql(token.text(emitter.source), "<")) return true;

    const held = emit.ahead_of(emitter, position) orelse return false;

    assert(held > position);

    return walk.eql(emitter.tokens[held].text(emitter.source), "=>");
}

fn arrow_body_noted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[position].kind != .comment) return false;
    return std.mem.startsWith(u8, emitter.tokens[position].text(emitter.source), "//");
}

fn arrow_body_scan(emitter: *const Emitter, range: core.Range) bool {
    assert(range.start < emitter.count);
    assert(range.end <= emitter.count);

    var depth: u32 = 0;
    var scan = range.start;

    while (scan < range.end) {
        if (tmpl.spanned_unit(emitter, scan)) |stop| {
            assert(stop >= scan);
            scan = stop + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (arrow_body_braced(emitter, scan)) return true;
        if (arrow_body_noted(emitter, scan)) return true;

        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) return false;
        } else {}

        scan += 1;
    }

    return false;
}

fn arrow_body_braced(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    if (emitter.tokens[scan].kind != .block_start) return false;

    const objected = body.bodied_brace(emitter, scan) or call.object_parted(emitter, scan);
    if (!objected) return false;

    const held = emit.ahead_of(emitter, scan) orelse return false;

    assert(held > scan);

    return emitter.tokens[held].kind != .block_end;
}

fn chain_signature_at(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const held = emit.ahead_of(emitter, close) orelse return false;

    return walk.eql(emitter.tokens[held].text(emitter.source), "=>");
}

fn chain_hugging(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var heads: [argument_head_max]u32 = @splat(0);
    const found = span.spread_heads(emitter, pair, &heads);
    if (found == 0) return false;

    assert(found <= argument_head_max);

    if (found == 2) {
        if (call.hugged_first(
            emitter,
            .{ .close = pair.close, .open = pair.open, .position = heads[0] + 1 },
        )) return true;
    }

    const tail = heads[found - 1];

    if (found > 1) {
        if (forced.within(emitter, .{ .from = heads[0], .to = tail })) return false;
    }

    if (span.spread_hugged(emitter, .{ .close = pair.close, .head = tail })) return true;
    return own.cast_functioned(emitter, tail);
}

fn sole_parameter_type(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const colon = emit.back_of(emitter, open) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const before = emit.back_of(emitter, colon) orelse return false;
    var name = before;

    if (walk.eql(emitter.tokens[before].text(emitter.source), "?")) {
        name = emit.back_of(emitter, before) orelse return false;
    }

    const closed = emitter.tokens[name].kind == .block_end or
        emitter.tokens[name].is_punctuation(.bracket_close);

    if (closed) name = emitter.brackets.open_of(name) orelse return false;

    assert(name < open);

    const paren = emit.back_of(emitter, name) orelse return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, paren) orelse return false;
    return wide.element_count(emitter, .{ .close = close, .open = paren }) == 1;
}

fn chain_headline_list(emitter: *const Emitter, bounds: struct { curly: u32, head: u32 }) ?u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.curly < emitter.count);

    var scan = bounds.head;

    while (scan < bounds.curly) : (scan += 1) {
        if (chain_headline_listed(emitter, .{ .curly = bounds.curly, .scan = scan })) return scan;
    }

    return null;
}

fn chain_headline_listed(emitter: *const Emitter, bounds: struct { curly: u32, scan: u32 }) bool {
    assert(bounds.scan < bounds.curly);
    assert(bounds.curly < emitter.count);

    if (!emitter.tokens[bounds.scan].is_punctuation(.paren_open)) return false;
    if (!list.calling(emitter, bounds.scan)) return false;

    const close = join.closing_of(emitter, bounds.scan) orelse return false;
    if (close <= bounds.curly) return false;

    const held = emit.ahead_of(emitter, bounds.scan) orelse return false;
    if (held == close) return false;
    return !chain_hugging(emitter, .{ .close = close, .open = bounds.scan });
}

fn chain_headline_enclosed(emitter: *const Emitter, bounds: struct { curly: u32, head: u32 }) ?u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.curly < emitter.count);

    var scan = bounds.head;

    while (scan < bounds.curly) : (scan += 1) {
        if (!chain_headline_literal(emitter, scan)) continue;

        const close = join.closing_of(emitter, scan) orelse continue;
        if (close > bounds.curly) return scan;
    }

    return null;
}

fn chain_headline_literal(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const token = emitter.tokens[scan];

    if (token.kind == .block_start) {
        if (!body.bodied_brace(emitter, scan)) return true;
    }

    return token.is_punctuation(.bracket_open);
}

pub fn chain_rest(emitter: *const Emitter, bounds: struct { headline: u32, stop: u32 }) u32 {
    assert(bounds.headline <= emitter.count);
    assert(bounds.stop < emitter.count);

    return chain_loop_tail(
        emitter,
        .{ .headline = bounds.headline, .stop = bounds.stop },
    ) + chain_paren_tail(emitter, .{ .headline = bounds.headline, .stop = bounds.stop });
}

fn chain_paren_tail(emitter: *const Emitter, bounds: struct { headline: u32, stop: u32 }) u32 {
    assert(bounds.headline <= emitter.count);
    assert(bounds.stop < emitter.count);

    if (bounds.headline < bounds.stop) return 0;

    var found: u32 = 0;
    var scan = bounds.stop;

    for (0..chain_link_max) |_| {
        const close = chain_paren_tail_close(emitter, scan) orelse break;
        if (!chain_paren_tail_grouped(emitter, close)) break;

        found += 1;
        scan = close;
    }

    assert(found <= chain_link_max);

    if (found == 0) return 0;

    const rest = chain_paren_tail_rest(emitter, scan);

    assert(rest < emitter.source.len);

    return found + rest;
}

fn chain_paren_tail_close(emitter: *const Emitter, scan: u32) ?u32 {
    assert(scan < emitter.count);

    const held = emit.ahead_of(emitter, scan) orelse return null;

    assert(held > scan);

    if (emitter.tokens[held].is_punctuation(.paren_close)) return held;
    return null;
}

pub fn chain_paren_end(emitter: *const Emitter, stop: u32) u32 {
    assert(stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return stop;

    var end = stop;

    for (0..chain_link_max) |_| {
        const close = chain_paren_tail_close(emitter, end) orelse break;
        if (!chain_paren_tail_grouped(emitter, close)) break;

        end = close;
    }

    return end;
}

fn chain_paren_tail_grouped(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.tokens[close].is_punctuation(.paren_close));

    const open = emitter.brackets.open_of(close) orelse return false;
    if (list.calling(emitter, open)) return false;
    return !split.headed(emitter, open);
}

fn chain_paren_tail_ended(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[held];
    if (token.kind == .comment) return true;
    if (token.kind == .block_start) return true;
    if (token.kind == .block_end) return true;
    if (walk.is_open(token.kind)) return true;
    if (walk.is_close(token.kind)) return true;
    if (emit.is_dot(emitter, held)) return true;
    return walk.eql(token.text(emitter.source), "?");
}

fn chain_paren_tail_rest(emitter: *const Emitter, close: u32) u32 {
    assert(close < emitter.count);
    assert(emitter.tokens[close].is_punctuation(.paren_close));

    var end = close;

    for (0..chain_link_max) |_| {
        const held = emit.ahead_of(emitter, end) orelse break;
        if (chain_paren_tail_ended(emitter, held)) break;
        if (chain_headline_cast(emitter, held)) break;

        const token = emitter.tokens[held];
        const separates = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
        const ending = separates or span.wrapping_operator(emitter, held);

        end = held;

        if (ending) break;
    }

    const width = span.printed_columns(emitter, .{ .from = close, .to = end });

    assert(width > 0);

    return width - 1 + chain_cast_columns(emitter, end);
}

pub fn chain_cast_columns(emitter: *const Emitter, end: u32) u32 {
    assert(end <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return 0;
    if (end == emitter.count) return 0;

    const after = emit.ahead_of(emitter, end) orelse return 0;
    if (!chain_headline_cast(emitter, after)) return 0;

    const close = emitter.brackets.close_of(after) orelse return 0;
    const joint = emit.ahead_of(emitter, close) orelse return cast_open_columns;
    if (!walk.eql(emitter.tokens[joint].text(emitter.source), "|")) return cast_open_columns;

    const member = emit.ahead_of(emitter, joint) orelse return 0;
    const voided = walk.eql(emitter.tokens[member].text(emitter.source), "null");
    return if (voided) cast_open_columns else 0;
}

fn chain_loop_tail(emitter: *const Emitter, bounds: struct { headline: u32, stop: u32 }) u32 {
    assert(bounds.headline <= emitter.count);
    assert(bounds.stop < emitter.count);

    if (bounds.headline < bounds.stop) return 0;

    const close = chain_paren_tail_close(emitter, bounds.stop) orelse return 0;
    const open = emitter.brackets.open_of(close) orelse return 0;

    assert(open < close);

    if (!chain_loop_tail_looped(emitter, open)) return 0;
    if (!chain_loop_tail_iterated(emitter, .{ .open = open, .stop = bounds.stop })) return 0;

    const after = emit.ahead_of(emitter, close);
    const block = if (after) |held| emitter.tokens[held].kind == .block_start else false;
    const returned = 1 + 2 * @as(u32, @intFromBool(block));

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn chain_loop_tail_looped(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const held = emit.back_of(emitter, open) orelse return false;
    const held_text = emitter.tokens[held].text(emitter.source);
    if (walk.eql(held_text, "for")) return true;
    if (!walk.eql(held_text, "await")) return false;

    const word = emit.back_of(emitter, held) orelse return false;

    assert(word < held);

    return walk.eql(emitter.tokens[word].text(emitter.source), "for");
}

fn chain_loop_tail_iterated(emitter: *const Emitter, bounds: struct { open: u32, stop: u32 }) bool {
    assert(bounds.open <= bounds.stop);
    assert(bounds.stop < emitter.count);

    var iterated = false;
    var scan = bounds.open + 1;

    while (scan < bounds.stop) {
        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or kind == .block_start;

        if (opens) {
            const held = join.closing_of(emitter, scan) orelse return false;

            assert(held > scan);
            scan = held + 1;

            continue;
        }

        if (worded(iterating_words, emitter.tokens[scan].text(emitter.source))) iterated = true;

        scan += 1;
    }

    return iterated;
}

pub fn chain_ternary(emitter: *const Emitter, head: u32) ?*const core.Wrapped {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= emitter.wrapped.len);

    var found: ?*const core.Wrapped = null;

    for (emitter.wrapped[0..emitter.wraps_owed]) |*held| {
        if (chain_ternary_wrapped(emitter, held, head)) found = held;
    }

    return found;
}

fn chain_ternary_wrapped(emitter: *const Emitter, held: *const core.Wrapped, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.depth <= emitter.nest.len);

    switch (held.wrap) {
        .guarded, .nested, .ternary => {},
        else => return false,
    }

    if (head <= held.start) return false;
    if (head > held.close) return false;
    return held.depth == emitter.depth;
}

pub fn chain_owned(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.assigns <= emitter.assigned.len);

    if (emitter.owed == 0) return false;

    const held = emit.back_of(emitter, chain_led(emitter, head)) orelse return false;
    const held_text = emitter.tokens[held].text(emitter.source);
    if (walk.eql(held_text, "=>")) return true;
    if (!walk.eql(held_text, "=")) return false;

    for (emitter.assigned[0..emitter.assigns]) |assigned| {
        if (assigned.equals == held) return true;
    }

    for (emitter.dedents[0..emitter.owed]) |dedent| {
        if (dedent.equals == held) return dedent.filled;
    }

    return false;
}

pub fn chain_lowered(emitter: *const Emitter, dot: u32) bool {
    assert(dot < emitter.count);
    assert(emitter.owed <= core.assign_depth_max);

    const head = chain_start(emitter, dot) orelse return true;
    const stop = chain_stop(emitter, head) orelse return true;
    if (call.chain_composed(emitter, .{ .head = head, .stop = stop })) return true;
    if (chain_suffixed(emitter, .{ .head = head, .stop = stop })) return true;

    const level = emitter.printed + seated_frames(emitter) + lead.spread_levels(emitter) +
        lead.chain_levels(emitter) + emitter.owed + 1;

    return span.chain_overflows_width(
        emitter,
        .{ .chain_end = stop, .head = head },
        .{ chain_led(emitter, head), level },
        false,
    );
}

pub fn chain_prefixed(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return worded(prefix_led_words, emitter.tokens[head].text(emitter.source));
}

pub fn chain_led(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var first = chain_seated_at(emitter, head);

    for (0..prefix_head_max) |_| {
        const held = emit.back_of(emitter, first) orelse break;
        if (!worded(prefix_led_words, emitter.tokens[held].text(emitter.source))) break;

        first = held;
    }

    return first;
}

pub fn member_casted(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (core.memo_extent(emitter, .member_casted, extent)) |held| return held.value;

    const casted = member_casted_scan(emitter, extent);

    core.memo_store_extent(emitter, .member_casted, extent, casted);

    return casted;
}

fn member_casted_scan(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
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
        } else if (member_casted_grouped(
            emitter,
            .{ .depth = depth, .head = extent.head, .scan = scan },
        )) {
            return emit.back_of(emitter, scan);
        } else {}

        scan += 1;
    }

    return null;
}

fn member_casted_grouped(
    emitter: *const Emitter,
    bounds: struct { depth: u32, head: u32, scan: u32 },
) bool {
    assert(bounds.head <= bounds.scan);
    assert(bounds.scan < emitter.count);

    if (bounds.depth != 0) return false;
    if (bounds.scan == bounds.head) return false;
    if (!line.group_word(emitter, bounds.scan)) return false;

    const held = emit.back_of(emitter, bounds.scan) orelse return true;
    return !emit.is_dot(emitter, held);
}

pub fn member_cast_end(emitter: *const Emitter, bounds: struct { chain_end: u32, word: u32 }) u32 {
    assert(bounds.word < emitter.count);
    assert(bounds.chain_end < emitter.count);

    var bracket: ?u32 = null;
    var scan = bounds.word;

    for (0..emitter.count) |_| {
        const held = emit.ahead_of(emitter, scan) orelse break;
        const token = emitter.tokens[held];
        const text = token.text(emitter.source);
        if (walk.eql(text, "|")) return bounds.word;
        if (walk.eql(text, "&")) return bounds.word;

        if (walk.eql(text, "<")) {
            if (bracket == null) bracket = held;

            scan = join.angle_close(emitter, held) orelse held;

            continue;
        }

        const opens = walk.is_open(token.kind) or token.kind == .block_start;

        if (opens) {
            if (bracket == null) bracket = held;

            scan = join.closing_of(emitter, held) orelse held;

            continue;
        }

        if (member_cast_end_stop(token, text)) break;

        scan = held;
    }

    return bracket orelse bounds.chain_end;
}

fn member_cast_end_stop(token: Token, text: []const u8) bool {
    if (walk.is_close(token.kind)) return true;
    if (token.kind == .block_end) return true;
    if (token.is_punctuation(.comma)) return true;
    if (token.is_punctuation(.semicolon)) return true;
    assert(text.len <= std.math.maxInt(u32));

    return walk.eql(text, "=>");
}

pub fn member_call_chain(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const stop = chain_stop(emitter, head) orelse return false;
    const summary = chain_groups(emitter, .{ .head = head, .stop = stop }, .{ .target = null });
    const merges = merge.chain_merges(
        emitter,
        .{ .groups = summary.count, .head = head },
        summary.first,
    );

    return summary.count > 1 + @as(u32, @intFromBool(merges));
}

pub fn chain_groups(
    emitter: *const Emitter,
    extent: core.Extent,
    options: struct { target: ?u32 },
) ChainSummary {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);
    if (options.target) |wanted| assert(wanted < emitter.count);

    if (chain_groups_held(emitter, extent, options.target)) |held| return held;

    const summary = chain_groups_scan(emitter, extent, options.target);

    core.chain_groups_store(
        emitter,
        extent,
        .{ .count = summary.count, .first = summary.first, .second = summary.second },
    );

    const target = options.target orelse return summary;

    if (target <= extent.stop) {
        const pair: core.Extent = .{ .head = target, .stop = extent.stop };

        core.memo_store_extent(emitter, .chain_rank, pair, summary.target_rank);
    }

    return summary;
}

fn chain_groups_held(emitter: *const Emitter, extent: core.Extent, target: ?u32) ?ChainSummary {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const groups = core.chain_groups_found(emitter, extent) orelse return null;

    var summary: ChainSummary = .{
        .count = groups.count,
        .first = groups.first,
        .second = groups.second,
        .target_rank = null,
    };

    const wanted = target orelse return summary;
    if (wanted < extent.head) return summary;
    if (wanted > extent.stop) return summary;

    const pair: core.Extent = .{ .head = wanted, .stop = extent.stop };
    const rank = core.memo_extent(emitter, .chain_rank, pair) orelse return null;

    summary.target_rank = rank.value;

    return summary;
}

fn chain_groups_scan(emitter: *const Emitter, extent: core.Extent, target: ?u32) ChainSummary {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);
    if (target) |wanted| assert(wanted < emitter.count);

    const last = chain_last(emitter, extent);
    const newed = chain_newed(emitter, extent);
    const rooted = newed == null and chain_rooted(emitter, extent);
    const ranking: ChainRanking = .{ .stop = extent.stop, .target = target };
    var called = newed != null;
    var summary: ChainSummary = .{ .count = 0, .first = 0, .second = 0, .target_rank = null };
    var headed = false;
    var scan = newed orelse extent.head;

    while (scan <= extent.stop) {
        if (arguments_typed(emitter, scan)) |end| {
            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (walk.is_open(kind)) {
            const matched = chain_groups_looked(
                emitter,
                .{ .called = called, .headed = headed, .last = last, .scan = scan },
            );

            if (matched) {
                chain_groups_record(emitter, &summary, scan, ranking);
                called = false;
                headed = true;
            }

            called = called or kind.eql(.{ .punctuation = .paren_open });
            scan = (join.closing_of(emitter, scan) orelse extent.stop) + 1;

            continue;
        }

        const opens = chain_groups_opens(
            emitter,
            .{ .last = last, .scan = scan },
            .{ .called = called, .headed = headed, .rooted = rooted },
        );

        if (opens) {
            chain_groups_record(emitter, &summary, scan, ranking);
            called = false;
            headed = true;
        }

        scan += 1;
    }

    assert(summary.count <= extent.stop - extent.head + 1);

    return summary;
}

fn chain_rooted(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const head = emitter.tokens[extent.head];
    const parted = head.is_punctuation(.paren_open);
    const rooted = parted or head.kind == .identifier;
    if (!rooted) return false;
    if (line.word_is(emitter, extent.head, &.{ "import", "super" })) return false;

    const last = if (parted)
        join.closing_of(emitter, extent.head) orelse return false
    else
        extent.head;

    const open = emit.ahead_of(emitter, last) orelse return false;
    return open <= extent.stop and emitter.tokens[open].is_punctuation(.paren_open);
}

fn chain_groups_record(
    emitter: *const Emitter,
    summary: *ChainSummary,
    scan: u32,
    ranking: ChainRanking,
) void {
    assert(summary.count < std.math.maxInt(u32));
    assert(scan <= ranking.stop);
    if (ranking.target) |wanted| assert(wanted < std.math.maxInt(u32));

    if (summary.count == 0) summary.first = scan;
    if (summary.count == 1) summary.second = scan;

    if (ranking.target) |wanted| {
        if (scan == wanted) summary.target_rank = summary.count;

        const windowed = scan >= wanted and scan - wanted < core.memo_entry_count;
        const pair: core.Extent = .{ .head = scan, .stop = ranking.stop };
        if (windowed) core.memo_store_extent(emitter, .chain_rank, pair, summary.count);
    }

    summary.count += 1;
}

fn chain_groups_looked(
    emitter: *const Emitter,
    state: struct { called: bool, headed: bool, last: u32, scan: u32 },
) bool {
    assert(state.scan < emitter.count);
    assert(state.last < emitter.count);

    if (!state.called) return false;
    if (state.scan >= state.last) return false;
    if (state.headed) return lookup_link(emitter, state.scan);
    return lookup_head(emitter, state.scan);
}

fn chain_groups_opens(
    emitter: *const Emitter,
    bounds: struct { last: u32, scan: u32 },
    flags: struct { called: bool, headed: bool, rooted: bool },
) bool {
    assert(bounds.scan < emitter.count);

    if (!emit.is_dot(emitter, bounds.scan)) return false;
    if (bounds.scan >= bounds.last) return false;
    if (optional_call(emitter, bounds.scan)) return false;
    if (numeric_linked(emitter, bounds.scan)) return false;
    if (flags.headed) return flags.called;
    if (flags.rooted) return true;
    if (chain_called(emitter, bounds.scan)) return true;
    return chain_asserted(emitter, bounds.scan);
}

fn chain_newed(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const back = emit.back_of(emitter, extent.head) orelse return null;
    if (!walk.eql(emitter.tokens[back].text(emitter.source), "new")) return null;

    var scan = extent.head;

    while (scan <= extent.stop) {
        const kind = emitter.tokens[scan].kind;

        if (kind.eql(.{ .punctuation = .paren_open })) {
            const close = join.closing_of(emitter, scan) orelse return null;
            assert(close + 1 <= emitter.count);

            return close + 1;
        }

        if (walk.is_open(kind)) {
            scan = (join.closing_of(emitter, scan) orelse return null) + 1;
        } else {
            scan += 1;
        }
    }

    return null;
}

fn chain_last(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (core.memo_extent(emitter, .chain_last, extent)) |held| {
        return held.value orelse extent.head;
    }

    const last = chain_last_scan(emitter, extent);

    core.memo_store_extent(emitter, .chain_last, extent, last);

    return last;
}

fn chain_last_scan(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var last = extent.head;
    var scan = extent.head;

    while (scan <= extent.stop) {
        if (arguments_typed(emitter, scan)) |end| {
            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (walk.is_open(kind)) {
            if (chain_last_called(emitter, kind, scan)) last = scan;

            scan = (join.closing_of(emitter, scan) orelse extent.stop) + 1;

            continue;
        }

        scan += 1;
    }

    return last;
}

fn chain_last_called(emitter: *const Emitter, kind: Token.Kind, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!kind.eql(.{ .punctuation = .paren_open })) return false;

    const held = emit.back_of(emitter, scan) orelse return false;
    const token = emitter.tokens[held];
    if (token.ends_a_value()) return true;
    if (walk.eql(token.text(emitter.source), "!")) return true;
    if (walk.eql(token.text(emitter.source), ">")) return true;
    return optional_call(emitter, held);
}

pub fn chain_trailed(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const first = member_trail(emitter, extent) orelse return null;
    if (!member_grouped(emitter, first)) return null;
    return emit.back_of(emitter, first);
}

pub fn slight_looped(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const held = emit.back_of(emitter, head) orelse return false;
    return iterating(emitter, held);
}

fn iterating(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const text = emitter.tokens[word].text(emitter.source);
    if (!worded(iterating_words, text)) return false;
    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;

    const held = emit.back_of(emitter, frame.open) orelse return false;
    return worded(for_words, emitter.tokens[held].text(emitter.source));
}

fn numeric_linked(emitter: *const Emitter, dot: u32) bool {
    assert(dot < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!walk.eql(emitter.tokens[dot].text(emitter.source), "?.")) return false;

    const open = emit.ahead_of(emitter, dot) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    return bind.numeric_lookup(emitter, .{ .close = close, .open = open });
}

fn optional_call(emitter: *const Emitter, dot: u32) bool {
    assert(dot < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!walk.eql(emitter.tokens[dot].text(emitter.source), "?.")) return false;

    const held = emit.ahead_of(emitter, dot) orelse return false;
    return emitter.tokens[held].is_punctuation(.paren_open);
}

fn chain_asserted(emitter: *const Emitter, dot: u32) bool {
    assert(dot < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const name = emit.ahead_of(emitter, dot) orelse return false;
    const bang = emit.ahead_of(emitter, name) orelse return false;
    if (!walk.eql(emitter.tokens[bang].text(emitter.source), "!")) return false;
    if (emitter.tokens[name].end() != emitter.tokens[bang].offset) return false;

    const held = emit.ahead_of(emitter, bang) orelse return false;
    return emit.is_dot(emitter, held);
}

pub fn chain_commented(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var scan = extent.head;

    while (scan <= extent.stop) {
        const kind = emitter.tokens[scan].kind;
        if (kind == .comment) return true;

        if (walk.is_open(kind)) {
            scan = (join.closing_of(emitter, scan) orelse extent.stop) + 1;
        } else {
            scan += 1;
        }
    }

    return false;
}

fn chain_called(emitter: *const Emitter, dot: u32) bool {
    assert(dot < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const name = emit.ahead_of(emitter, dot) orelse return false;
    const held = chain_call_open(emitter, name) orelse return false;

    return emitter.tokens[held].is_punctuation(.paren_open);
}

pub fn arguments_typed(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[open].length != 1) return null;
    if (emitter.source[emitter.tokens[open].offset] != '<') return null;
    if (!emitter.policy.chain_simples) return null;
    return join.angle_close(emitter, open);
}

fn chain_call_open(emitter: *const Emitter, name: u32) ?u32 {
    assert(name < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const after = emit.ahead_of(emitter, name) orelse return null;
    if (optional_call(emitter, after)) return emit.ahead_of(emitter, after);

    var angles = wide.angle_count(emitter, after, '<') orelse return after;
    var scan = after;

    for (0..emitter.count) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return null;

        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or kind == .block_start;

        if (opens) {
            scan = join.closing_of(emitter, scan) orelse return null;

            continue;
        }

        const closes = walk.is_close(kind) or kind == .block_end;
        if (closes) return null;

        if (wide.angle_count(emitter, scan, '<')) |run| {
            angles += run;

            continue;
        }

        const run = wide.angle_count(emitter, scan, '>') orelse continue;
        if (run >= angles) return emit.ahead_of(emitter, scan);

        angles -= run;
    }

    return null;
}

pub fn seated_frames(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);

    var count: u32 = 0;
    var held: u32 = 0;

    while (held < emitter.depth) : (held += 1) {
        count += @intFromBool(seated_frames_parted(emitter, held));
    }

    assert(count <= emitter.depth);

    return count;
}

pub fn seated_frames_parted(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.depth);
    assert(emitter.depth <= brace.nest_depth_max);

    const frame = emitter.nest[held];
    if (frame.spread == null) return false;
    if (frame.open < emitter.line_first) return false;
    if (!seated_frames_hugged(emitter, frame)) return true;
    if (held + 1 != emitter.depth) return false;
    return arrow_argued(emitter) and !arrow_called(emitter);
}

fn seated_frames_hugged(emitter: *const Emitter, frame: core.Frame) bool {
    if (frame.hugged == 0) return false;
    return lead.hug_whole(emitter, .{ .close = frame.close, .head = frame.hugged });
}

fn arrow_called(emitter: *const Emitter) bool {
    assert(emitter.wraps_owed > 0);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const close = emitter.wrapped[emitter.wraps_owed - 1].close;
    return emitter.tokens[close].is_punctuation(.paren_close);
}

pub fn arrow_argued(emitter: *const Emitter) bool {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.wraps_owed == 0) return false;
    if (emitter.depth == 0) return false;

    const close = emitter.wrapped[emitter.wraps_owed - 1].close;
    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;

    const after = emit.ahead_of(emitter, close) orelse return false;
    if (after == frame.close) return true;
    if (!emitter.tokens[after].is_punctuation(.comma)) return false;
    return emit.ahead_of(emitter, after) == frame.close;
}

pub fn member_grouped(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (tmpl.holed(emitter)) return false;
    if (tmpl.template_piece(emitter, position)) return false;
    if (member_grouped_opened(emitter, position)) return false;

    if (emit.is_dot(emitter, position)) {
        if (member_trail_match(emitter, position)) |cached| {
            if (cached.unbroken == position) return false;
            if (access.member_newed_callee(emitter, cached.head)) return false;
            return cached.allowed and position >= cached.first;
        }
    }

    const head = chain_start(emitter, position) orelse return false;
    const found = chain_stop(emitter, head) orelse return false;
    const stop = member_cast(emitter, .{ .head = head, .stop = found }) orelse found;
    const first = member_trail(emitter, .{ .head = head, .stop = stop }) orelse return false;
    const named = member_named(emitter, head);
    const casted = stop != found;
    const lefted = !casted and member_lefted(emitter, named, .{ .dot = position, .stop = stop });

    const allowed = !member_grouped_ended(emitter, named, .{ .first = first, .stop = stop }) or
        member_grouped_renewed(emitter, .{ .first = first, .head = head, .stop = stop }) or
        member_grouped_linked(emitter, .{ .first = first, .head = head, .stop = stop });
    const unbroken = member_unbroken(
        emitter,
        named,
        .{ .first = first, .head = head, .stop = stop },
    );

    if (member_grouped_cacheable(emitter, .{ .head = head, .stop = stop }, lefted)) |plain| {
        const top_open: u32 = if (emitter.depth > 0) line.frame(emitter).open else 0;
        const top_spread = emitter.depth > 0 and line.frame(emitter).spread != null;

        emitter.memos.member_trail = .{
            .allowed = allowed,
            .depth = emitter.depth,
            .first = first,
            .head = head,
            .plain = plain,
            .stop = stop,
            .top_open = top_open,
            .top_spread = top_spread,
            .typed = emitter.typed,
            .unbroken = unbroken,
            .valid = true,
        };

        if (plain) {
            emitter.memos.plain_chain = .{ .head = head, .stop = stop, .valid = true };
        }
    }

    if (position < first) return false;
    if (unbroken == position) return false;
    if (access.member_newed(emitter, .{ .dot = position, .head = head })) return false;
    if (lefted) return false;
    if (access.member_typed(emitter, .{ .dot = position, .head = head })) return false;
    return allowed;
}

pub fn member_plain_cached(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (emitter.typed) return false;
    if (!emit.is_dot(emitter, position)) return false;

    const plain = emitter.memos.plain_chain;

    if (plain.valid) {
        if (position >= plain.head) {
            if (position <= plain.stop) return true;
        }
    }

    const cached = member_trail_match(emitter, position) orelse return false;
    return cached.plain;
}

pub fn member_plain_record(emitter: *const Emitter, extent: core.Extent) void {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (emitter.typed) return;
    if (chain_typed(emitter, extent.head)) return;

    if (emit.back_of(emitter, extent.head)) |held| {
        if (walk.eql(emitter.tokens[held].text(emitter.source), "new")) return;
    }

    const plain = member_grouped_plain(emitter, extent) orelse return;
    if (!plain) return;

    emitter.memos.plain_chain = .{ .head = extent.head, .stop = extent.stop, .valid = true };
}

fn member_trail_match(emitter: *const Emitter, position: u32) ?core.MemberTrailCache {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const cached = emitter.memos.member_trail;
    if (!cached.valid) return null;
    if (position < cached.head) return null;
    if (position > cached.stop) return null;
    if (cached.depth != emitter.depth) return null;
    if (cached.typed != emitter.typed) return null;

    const top_open: u32 = if (emitter.depth > 0) line.frame(emitter).open else 0;
    const top_spread = emitter.depth > 0 and line.frame(emitter).spread != null;
    if (cached.top_open != top_open) return null;
    if (cached.top_spread != top_spread) return null;
    return cached;
}

fn member_grouped_cacheable(
    emitter: *const Emitter,
    extent: core.Extent,
    lefted: bool,
) ?bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (lefted) return null;

    if (emit.back_of(emitter, extent.head)) |held| {
        if (walk.eql(emitter.tokens[held].text(emitter.source), "new")) return null;
    }

    if (emit.ahead_of(emitter, extent.stop)) |held| {
        if (emitter.tokens[held].is_punctuation(.assign)) return null;
        if (own.compound_assign(emitter, held)) return null;
    }

    if (access.member_typed(emitter, .{ .dot = extent.stop, .head = extent.head })) return null;
    return member_grouped_plain(emitter, extent);
}

fn member_grouped_plain(emitter: *const Emitter, extent: core.Extent) ?bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var plain = true;
    var scan = extent.head;

    while (scan <= extent.stop) : (scan += 1) {
        if (tmpl.spanned_unit(emitter, scan) != null) return null;

        const token = emitter.tokens[scan];
        const kind = token.kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            if (depth == 0) {
                if (kind.eql(.{ .punctuation = .paren_open })) plain = false;
                if (kind == .block_start) plain = false;
            }

            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth > 0) {
            if (emit.is_dot(emitter, scan)) return null;
        } else {
            if (kind == .comment) plain = false;
            if (walk.eql(token.text(emitter.source), "!")) plain = false;
        }
    }

    if (depth != 0) return null;
    return plain;
}

fn member_grouped_opened(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const held = emit.ahead_of(emitter, position) orelse return false;
    return walk.is_open(emitter.tokens[held].kind);
}

fn member_grouped_ended(
    emitter: *const Emitter,
    named: ?u32,
    bounds: struct { first: u32, stop: u32 },
) bool {
    assert(bounds.first < emitter.count);
    assert(bounds.stop < emitter.count);

    if (named == null) return false;
    if (!member_grouped_closed(emitter, bounds.stop)) return false;
    return emit.ahead_of(emitter, bounds.first) == bounds.stop;
}

fn member_grouped_closed(emitter: *const Emitter, stop: u32) bool {
    assert(stop < emitter.count);

    const held = emit.ahead_of(emitter, stop) orelse return true;
    const kind = emitter.tokens[held].kind;
    if (kind == .block_start) return split.unsourced(emitter);
    if (kind.eql(.{ .punctuation = .comma })) return true;
    return kind.eql(.{ .punctuation = .semicolon });
}

fn member_grouped_renewed(
    emitter: *const Emitter,
    bounds: struct { first: u32, head: u32, stop: u32 },
) bool {
    assert(bounds.head <= bounds.stop);
    assert(bounds.stop < emitter.count);
    assert(bounds.first < emitter.count);

    const past = chain_newed(emitter, .{ .head = bounds.head, .stop = bounds.stop }) orelse
        return false;

    assert(past > 0);

    return emit.back_of(emitter, bounds.first) == past - 1;
}

fn member_grouped_linked(
    emitter: *const Emitter,
    bounds: struct { first: u32, head: u32, stop: u32 },
) bool {
    assert(bounds.head <= bounds.stop);
    assert(bounds.stop < emitter.count);
    assert(bounds.first < emitter.count);

    const argued = member_grouped_argued(emitter, bounds.first);
    const summary = chain_groups(emitter, .{ .head = bounds.head, .stop = bounds.stop }, .{
        .target = null,
    });
    const merges = merge.chain_merges(
        emitter,
        .{ .groups = summary.count, .head = bounds.head },
        summary.first,
    );

    if (argued) return false;
    return summary.count < 2 + @as(u32, @intFromBool(merges));
}

fn member_unbroken(
    emitter: *const Emitter,
    named: ?u32,
    bounds: struct { first: u32, head: u32, stop: u32 },
) ?u32 {
    assert(bounds.first < emitter.count);
    assert(bounds.stop < emitter.count);

    if (named == null) return null;
    if (!member_grouped_closed(emitter, bounds.stop)) return null;

    const dot = emit.back_of(emitter, bounds.stop) orelse return null;
    if (dot < bounds.first) return null;
    if (!emit.is_dot(emitter, dot)) return null;
    if (!member_call_chain(emitter, bounds.head)) return null;
    return dot;
}

fn member_grouped_argued(emitter: *const Emitter, first: u32) bool {
    assert(first < emitter.count);

    const held = member_grouped_bang(emitter, first) orelse return false;
    const open = emitter.brackets.open_of(held) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (!list.calling(emitter, open)) return false;
    return emit.ahead_of(emitter, open) != join.closing_of(emitter, open);
}

fn member_grouped_bang(emitter: *const Emitter, first: u32) ?u32 {
    assert(first < emitter.count);

    const held = emit.back_of(emitter, first) orelse return null;

    if (walk.eql(emitter.tokens[held].text(emitter.source), "!")) {
        return emit.back_of(emitter, held);
    }

    return held;
}

pub fn member_named(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const back = emit.back_of(emitter, head) orelse return null;
    const newed = walk.eql(emitter.tokens[back].text(emitter.source), "new");
    const held = if (newed) emit.back_of(emitter, back) orelse return null else back;
    if (emitter.tokens[held].is_punctuation(.assign)) return held;
    if (own.compound_assign(emitter, held)) return held;
    return null;
}

pub fn led_level(emitter: *const Emitter) u32 {
    assert(emitter.line_first < emitter.count);

    return line_led(emitter, emitter.line_first) orelse emitter.printed;
}

pub fn asserted_member(emitter: *const Emitter, bang: u32) bool {
    assert(bang < emitter.count);

    if (!walk.eql(emitter.tokens[bang].text(emitter.source), "!")) return false;

    const name = emit.back_of(emitter, bang) orelse return false;
    if (emitter.tokens[name].kind != .identifier) return false;

    const dot = emit.back_of(emitter, name) orelse return false;
    if (!emit.is_dot(emitter, dot)) return false;
    return member_grouped(emitter, dot);
}

pub fn member_cast(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (core.memo_extent(emitter, .member_cast, extent)) |held| return held.value;

    const cast = member_cast_scan(emitter, extent);

    core.memo_store_extent(emitter, .member_cast, extent, cast);

    return cast;
}

fn member_cast_scan(emitter: *const Emitter, extent: core.Extent) ?u32 {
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
        } else if (member_cast_word(
            emitter,
            .{ .depth = depth, .head = extent.head, .scan = scan },
        )) {
            return member_cast_plain(emitter, .{ .scan = scan, .stop = extent.stop });
        } else {}
    }

    return null;
}

fn member_cast_word(
    emitter: *const Emitter,
    bounds: struct { depth: u32, head: u32, scan: u32 },
) bool {
    assert(bounds.head <= bounds.scan);
    assert(bounds.scan < emitter.count);

    if (bounds.depth != 0) return false;
    if (bounds.scan == bounds.head) return false;
    if (!cast_text(emitter.tokens[bounds.scan].text(emitter.source))) return false;

    const held = emit.back_of(emitter, bounds.scan) orelse return true;
    return !emit.is_dot(emitter, held);
}

pub fn casts_at(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[word].kind == .string) return false;
    if (!cast_text(emitter.tokens[word].text(emitter.source))) return false;

    const before = emit.back_of(emitter, word) orelse return false;
    const kind = emitter.tokens[before].kind;
    return kind == .block_end or walk.ends_operand(kind);
}

fn cast_text(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (walk.eql(text, "as")) return true;
    return walk.eql(text, "satisfies");
}

fn member_cast_plain(emitter: *const Emitter, bounds: struct { scan: u32, stop: u32 }) ?u32 {
    assert(bounds.scan <= bounds.stop);
    assert(bounds.stop < emitter.count);

    if (!member_cast_braced(emitter, .{ .scan = bounds.scan, .stop = bounds.stop })) {
        var at = bounds.scan;

        while (at <= bounds.stop) : (at += 1) {
            const token = emitter.tokens[at];
            if (token.kind == .block_start) return null;
            if (token.is_punctuation(.paren_open)) return null;

            const text = token.text(emitter.source);
            if (walk.eql(text, "|")) return null;
            if (walk.eql(text, "&")) return null;
            if (walk.eql(text, "=>")) return null;
        }
    }

    return emit.back_of(emitter, bounds.scan);
}

fn member_cast_braced(emitter: *const Emitter, bounds: struct { scan: u32, stop: u32 }) bool {
    assert(bounds.scan <= bounds.stop);
    assert(bounds.stop < emitter.count);

    const open = emit.ahead_of(emitter, bounds.scan) orelse return false;
    if (emitter.tokens[open].kind != .block_start) return false;
    return join.closing_of(emitter, open) == bounds.stop;
}

fn member_alone(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (member_alone_unspread(emitter)) return false;
    if (emit.roled(emitter, extent.head, brace.role_type)) return false;
    if (emit.roled(emitter, extent.head, brace.role_jsx_tag)) return false;

    var at = extent.head;

    while (at <= extent.stop) : (at += 1) {
        const text = emitter.tokens[at].text(emitter.source);
        if (walk.eql(text, "as")) return false;
        if (walk.eql(text, "satisfies")) return false;
    }

    return true;
}

fn member_alone_unspread(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!member_alone_listed(emitter, frame)) return false;
    return frame.spread == null;
}

fn member_alone_listed(emitter: *const Emitter, frame: core.Frame) bool {
    assert(frame.close == 0 or frame.close > frame.open);

    if (frame.kind == .block_start) return !frame.bodied;

    if (frame.kind.eql(.{ .punctuation = .paren_open })) {
        if (list.headed_loop(emitter, frame.open)) return false;
        if (list.calling(emitter, frame.open)) return true;
        if (split.headed(emitter, frame.open)) return true;
        return list.signature_paren(emitter, frame.open);
    }

    return walk.is_open(frame.kind);
}

pub fn chain_stop(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (core.memo_option(emitter, .chain_stop, head)) |held| return held.value;

    const stop = chain_stop_scan(emitter, head, false);

    core.memo_store_option(emitter, .chain_stop, head, stop);

    return stop;
}

pub fn chain_compared_stop(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return chain_stop_scan(emitter, head, true);
}

fn chain_stop_scan(emitter: *const Emitter, head: u32, compared: bool) ?u32 {
    assert(head < emitter.count);

    const opened = walk.is_open(emitter.tokens[head].kind);
    var scan: u32 = head;
    if (opened) scan = join.closing_of(emitter, head) orelse return null;

    var stop = scan;

    for (0..emitter.count) |_| {
        const after = emit.ahead_of(emitter, scan) orelse break;
        const kind = emitter.tokens[after].kind;
        const bodied = kind == .block_start and split.unsourced(emitter);
        if (bodied) break;

        if (walk.is_open(kind)) {
            const close = join.closing_of(emitter, after) orelse return null;

            scan = close;
            stop = close;

            continue;
        }

        if (kind == .comment) {
            scan = after;

            continue;
        }

        if (!chain_stop_carried(emitter, .{ .after = after, .scan = scan }, kind)) break;

        if (walk.eql(emitter.tokens[after].text(emitter.source), "<")) {
            if (!emitter.policy.chain_simples) return null;

            const close = join.angle_close(emitter, after) orelse {
                if (compared) break;

                return null;
            };

            scan = close;
            stop = close;

            continue;
        }

        scan = after;
        stop = after;
    }

    if (stop > head) return stop;
    return null;
}

fn chain_stop_carried(
    emitter: *const Emitter,
    bounds: struct { after: u32, scan: u32 },
    kind: Token.Kind,
) bool {
    assert(bounds.after < emitter.count);
    assert(bounds.scan < emitter.count);
    assert(kind != .comment);

    const text = emitter.tokens[bounds.after].text(emitter.source);

    if (chain_start_worded(kind)) {
        const stopped = worded(chain_stops, text);
        const membered = emit.is_dot(emitter, bounds.scan);

        if (!stopped) return true;
        if (membered) return true;
    }

    if (walk.eql(text, "!")) return true;
    if (emit.is_dot(emitter, bounds.after)) return true;
    return walk.eql(text, "<");
}

pub fn member_held(emitter: *const Emitter, bounds: struct { bound: u32, colon: u32 }) bool {
    assert(bounds.colon < emitter.count);
    assert(bounds.bound <= emitter.count);

    const head = emit.ahead_of(emitter, bounds.colon) orelse return false;
    if (head >= bounds.bound) return false;

    const stop = chain_stop(emitter, head) orelse return false;
    if (!member_held_whole(emitter, .{ .bound = bounds.bound, .stop = stop })) return false;
    if (!access.member_slight(emitter, .{ .head = head, .stop = stop })) return false;

    const first = member_trail(emitter, .{ .head = head, .stop = stop }) orelse return false;
    return member_grouped(emitter, first);
}

fn member_held_whole(emitter: *const Emitter, bounds: struct { bound: u32, stop: u32 }) bool {
    assert(bounds.stop < emitter.count);

    const after = emit.ahead_of(emitter, bounds.stop) orelse return true;
    if (after >= bounds.bound) return true;
    return emitter.tokens[after].is_punctuation(.comma);
}

fn member_chain_led(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.line_first < emitter.count);

    const first = emitter.line_first;

    if (emitter.indent == 0) return false;
    if (emitter.printed != emitter.indent) return false;
    if (!emit.is_dot(emitter, first)) return false;

    if (member_trail_match(emitter, position)) |cached| {
        return first > cached.head and first < position;
    }

    const head = chain_start(emitter, position) orelse return false;
    if (head >= first) return false;
    if (first >= position) return false;
    return chain_start(emitter, first) == head;
}

pub fn header_filled(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (emitter.depth == 0) return false;
    return header_fits_whole(emitter, line.frame(emitter), extent);
}

pub fn header_fits(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop <= emitter.count);

    if (emitter.depth == 0) return false;
    if (header_grouped_fits(emitter, extent)) return true;

    const frame = line.frame(emitter);
    const whole = header_fits_whole(emitter, frame, extent);
    const found = line.at(emitter, frame.open) orelse return false;

    if (!whole) return false;

    const level = line_led(emitter, frame.open) orelse return false;
    const end = header_fits_end(emitter, frame.close);
    const from = found.start - 1;
    const emptied: u32 = @intFromBool(header_fits_emptied(emitter, end));

    const width = level * emitter.options.indent_width + span.printed_columns(
        emitter,
        .{ .from = from, .to = end },
    ) +
        span.chain_widened(emitter, .{ .head = from, .stop = end });

    return width + emptied <= emitter.options.line_width;
}

fn header_fits_whole(emitter: *const Emitter, frame: core.Frame, extent: core.Extent) bool {
    assert(frame.open < emitter.count);
    assert(extent.head < emitter.count);

    if (!split.headed(emitter, frame.open)) return false;
    if (emit.ahead_of(emitter, frame.open) != extent.head) return false;
    return emit.back_of(emitter, frame.close) == extent.stop;
}

fn header_fits_end(emitter: *const Emitter, close: u32) u32 {
    assert(close < emitter.count);

    const held = emit.ahead_of(emitter, close) orelse return close;

    assert(held > close);

    if (emitter.tokens[held].kind == .block_start) return held;
    return close;
}

fn header_fits_emptied(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var last = emit.ahead_of(emitter, open) orelse return false;

    while (emitter.tokens[last].is_punctuation(.semicolon)) {
        const next = emit.ahead_of(emitter, last) orelse return false;

        assert(next > last);

        last = next;
    }

    const spread = split.emptied(emitter, .{ .position = last, .previous = open }) orelse
        return false;

    return !spread;
}

fn header_grouped_fits(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(emitter.depth <= emitter.nest.len);

    if (emitter.depth < 2) return false;
    assert(extent.stop <= emitter.count);

    const inner = line.frame(emitter);
    const outer = emitter.nest[emitter.depth - 2];
    const filled = header_grouped_filled(
        emitter,
        .{ .inner = &inner, .outer = &outer },
        .{ .head = extent.head, .stop = extent.stop },
    );
    const first = emit.ahead_of(emitter, outer.open) orelse return false;

    if (!filled) return false;

    const unary = header_grouped_unary(emitter, .{ .first = first, .open = inner.open });
    const level = line_led(emitter, outer.open) orelse return false;

    if (!unary) return false;

    const width = (level + 1) * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = first, .to = inner.close });

    return width <= emitter.options.line_width;
}

fn header_grouped_filled(
    emitter: *const Emitter,
    frames: struct { inner: *const core.Frame, outer: *const core.Frame },
    bounds: struct { head: u32, stop: u32 },
) bool {
    assert(frames.inner.open < emitter.count);
    assert(frames.outer.open < frames.inner.open);

    if (!frames.inner.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (frames.inner.parted) return false;
    if (list.calling(emitter, frames.inner.open)) return false;
    if (emit.ahead_of(emitter, frames.inner.open) != bounds.head) return false;
    if (emit.back_of(emitter, frames.inner.close) != bounds.stop) return false;
    if (!split.headed(emitter, frames.outer.open)) return false;
    return emit.back_of(emitter, frames.outer.close) == frames.inner.close;
}

fn header_grouped_unary(emitter: *const Emitter, bounds: struct { first: u32, open: u32 }) bool {
    assert(bounds.first < emitter.count);
    assert(bounds.open < emitter.count);

    var held = bounds.first;

    while (held < bounds.open) : (held += 1) {
        const text = emitter.tokens[held].text(emitter.source);
        if (!worded(header_unary_words, text)) return false;
    }

    return true;
}

pub fn led_argued(emitter: *const Emitter, seat: ?u32) ?u32 {
    assert(emitter.depth <= emitter.nest.len);
    if (seat) |held| assert(held < emitter.count);

    if (emitter.depth == 0) return null;

    const frame = line.frame(emitter);
    if (!led_argued_frame(emitter, frame, seat)) return null;

    const found = line.at(emitter, frame.open) orelse return null;
    if (!link_nested(emitter, .{ .first = found.start - 1, .open = frame.open })) return null;

    const level = line_led(emitter, frame.open) orelse return null;
    assert(level + 1 < std.math.maxInt(u32));

    return level + 1;
}

fn led_argued_frame(emitter: *const Emitter, frame: core.Frame, seat: ?u32) bool {
    assert(frame.open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (frame.hugged != 0) return false;
    if (!list.calling(emitter, frame.open)) return false;
    if (seat) |held| assert(held < emitter.count);

    const held = seat orelse return false;
    if (held == frame.open) return true;
    return emitter.tokens[held].is_punctuation(.comma);
}

pub fn chain_suffixed(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop <= emitter.count);

    return chain_note(emitter, extent) != null;
}

pub fn chain_noted_lined(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var scan = extent.head + 1;

    while (scan <= extent.stop) : (scan += 1) {
        if (emitter.tokens[scan].kind != .comment) continue;
        if (body.parts_at(emitter, .{ .position = scan, .previous = scan - 1 })) return true;
    }

    return false;
}

pub fn chain_noted(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop <= emitter.count);

    const noted = chain_note(emitter, extent) orelse return false;
    const held = emit.back_of(emitter, noted) orelse return false;
    return !body.parts_at(emitter, .{ .position = noted, .previous = held });
}

fn chain_note(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head < emitter.count);
    assert(extent.stop <= emitter.count);

    if (core.memo_extent(emitter, .chain_note, extent)) |held| return held.value;

    const found = chain_note_scan(emitter, extent);

    core.memo_store_extent(emitter, .chain_note, extent, found);

    return found;
}

fn chain_note_scan(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head < emitter.count);
    assert(extent.stop <= emitter.count);

    var scan = extent.head;

    while (scan < extent.stop) {
        assert(scan < emitter.count);

        const token = emitter.tokens[scan];
        const grouped = walk.is_open(token.kind) or token.kind == .block_start;

        if (grouped) {
            const close = join.closing_of(emitter, scan) orelse return null;

            assert(close > scan);
            scan = close + 1;

            continue;
        }

        if (chain_suffixed_trailing(emitter, scan)) return scan;

        scan += 1;
    }

    return null;
}

fn chain_suffixed_trailing(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    const token = emitter.tokens[scan];
    if (token.kind != .comment) return false;

    const coded = line.coding(emitter, scan) orelse return false;
    return emit.is_dot(emitter, coded);
}

pub fn chain_seated_at(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const held = emit.back_of(emitter, head) orelse return head;

    assert(held < head);

    if (walk.eql(emitter.tokens[held].text(emitter.source), "new")) return held;
    return head;
}

pub fn chain_branch_head(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);

    const seated = chain_seated_at(emitter, head);

    assert(seated <= head);

    const held = emit.back_of(emitter, seated) orelse return seated;
    if (walk.eql(emitter.tokens[held].text(emitter.source), "await")) return held;
    return seated;
}

pub fn chain_seat(
    emitter: *const Emitter,
    bounds: struct { from: u32, head: u32, level: u32 },
) struct { u32, u32 } {
    assert(bounds.head < emitter.count);
    assert(bounds.from < emitter.count);
    assert(bounds.level < std.math.maxInt(u32));

    const found = access.member_seated(
        emitter,
        .{ .from = bounds.from, .head = bounds.head, .level = bounds.level },
    ) orelse return .{ bounds.from, bounds.level };
    return .{ found[0], found[1] };
}

pub fn member_overflows(
    emitter: *const Emitter,
    bounds: struct { dot: u32, head: u32, stop: u32 },
    direct: bool,
) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.dot < emitter.count);
    assert(bounds.stop < emitter.count);

    const seat = member_overflows_lead(emitter, bounds.head);
    var from = seat[0];
    var level = seat[1];

    if (from > bounds.head) return false;

    if (from == emitter.line_first) level = @max(level, led_level(emitter));

    const end = member_end(emitter, .{ .head = bounds.head, .stop = bounds.stop });

    if (access.member_seated(
        emitter,
        .{ .from = from, .head = bounds.head, .level = level },
    )) |seated| {
        from = seated[0];
        level = seated[1];
    }

    const room = emitter.options.line_width;
    const widened = span.chain_widened(emitter, .{ .head = bounds.head, .stop = bounds.stop });
    const object = emit.back_of(emitter, bounds.dot) orelse return false;

    if (direct) return member_width(
        emitter,
        .{ .from = from, .level = level, .to = end },
    ) + widened > room;

    if (member_width(emitter, .{ .from = from, .level = level, .to = object }) + widened <= room) {
        if (member_width(
            emitter,
            .{ .from = from, .level = level, .to = end },
        ) + widened <= room) return false;

        if (member_hugged(emitter, .{ .head = bounds.head, .object = object })) |closed| {
            return member_width(
                emitter,
                .{ .from = closed, .level = level, .to = end },
            ) + widened > room;
        }

        return true;
    }

    if (member_closed(emitter, .{ .head = bounds.head, .object = object })) |closed| {
        return member_width(
            emitter,
            .{ .from = closed, .level = level, .to = end },
        ) + widened > room;
    }

    return member_width(
        emitter,
        .{ .from = bounds.head, .level = level + 1, .to = end },
    ) + widened > room;
}

fn member_overflows_lead(emitter: *const Emitter, head: u32) struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.line_first < emitter.count);

    if (span.binary_seated(emitter, head)) {
        return .{ chain_seated_at(emitter, head), emitter.printed + 1 };
    }

    if (lead.spread(emitter, head)) |found| return .{ found[0], found[1] };
    if (wrap.branch_seated(emitter, head)) |found| return .{ found[0], found[1] };
    if (member_key_seat(emitter, head)) |found| return .{ found[0], found[1] };
    if (lead.spread_item(emitter, head)) |found| return .{ found[0], found[1] };
    if (join.line_lead(emitter, head)) |found| return .{ found[0], found[1] };
    return .{ emitter.line_first, emitter.printed };
}

fn member_width(emitter: *const Emitter, bounds: struct { from: u32, level: u32, to: u32 }) u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);
    assert(bounds.level < std.math.maxInt(u32));

    return bounds.level * emitter.options.indent_width + span.printed_columns(
        emitter,
        .{ .from = bounds.from, .to = bounds.to },
    );
}

fn member_end(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (emit.ahead_of(emitter, extent.stop)) |held| {
        const token = emitter.tokens[held];
        if (token.is_punctuation(.comma)) return held;
        if (token.is_punctuation(.semicolon)) return held;
    }

    return member_keyed(emitter, extent) orelse extent.stop;
}

pub fn member_early(
    emitter: *const Emitter,
    bounds: struct { dot: u32, head: u32, trimmed: u32 },
) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.dot < emitter.count);
    assert(bounds.trimmed < std.math.maxInt(u32));

    var scan = bounds.head;

    while (scan < bounds.trimmed) {
        const held = emit.ahead_of(emitter, scan) orelse return false;

        assert(held > scan);

        const token = emitter.tokens[held];

        const plain = token.kind == .identifier or emit.is_dot(emitter, held) or
            walk.eql(token.text(emitter.source), "!");

        if (!plain) return false;

        scan = held;
    }

    const name = emit.ahead_of(emitter, bounds.dot) orelse return false;
    return emitter.tokens[name].kind == .identifier;
}

pub fn member_early_led(emitter: *const Emitter, bounds: struct { dot: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.dot < emitter.count);

    if (emitter.line_first <= bounds.head) return false;
    if (emitter.line_first >= bounds.dot) return false;
    return emit.is_dot(emitter, emitter.line_first);
}

pub fn member_early_overflows(
    emitter: *const Emitter,
    bounds: struct { dot: u32, head: u32 },
    direct: bool,
) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.dot < emitter.count);

    const name = emit.ahead_of(emitter, bounds.dot) orelse return false;
    if (member_early_led(
        emitter,
        .{ .dot = bounds.dot, .head = bounds.head },
    )) return member_led_overflows(emitter, .{ .head = bounds.head, .stop = name });
    return member_overflows(
        emitter,
        .{ .dot = bounds.dot, .head = bounds.head, .stop = name },
        direct,
    );
}

pub fn member_led_overflows(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    const end = member_end(emitter, extent);

    const width = emitter.printed * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = emitter.line_first, .to = end });

    return width > emitter.options.line_width;
}

pub fn member_keyed(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    const open = emit.back_of(emitter, extent.head) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return null;

    const close = emit.ahead_of(emitter, extent.stop) orelse return null;
    if (emitter.brackets.close_of(open) != close) return null;

    const held = emit.ahead_of(emitter, close) orelse return null;
    if (emitter.tokens[held].is_punctuation(.colon)) return held;
    return null;
}

fn member_key_seat(emitter: *const Emitter, head: u32) ?struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.depth <= emitter.nest.len);

    if (emitter.depth < 2) return null;

    const stop = chain_stop(emitter, head) orelse return null;

    _ = member_keyed(emitter, .{ .head = head, .stop = stop }) orelse return null;

    const open = emit.back_of(emitter, head) orelse return null;
    const found = lead.spread_item_seat_in(
        emitter,
        .{ .index = emitter.depth - 2, .position = open },
    ) orelse return null;

    return .{ found[0], found[1] };
}

fn member_hugged(emitter: *const Emitter, bounds: struct { head: u32, object: u32 }) ?u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.object < emitter.count);

    const closed = member_closed(emitter, .{ .head = bounds.head, .object = bounds.object }) orelse
        return null;
    const open = emitter.brackets.open_of(closed) orelse return null;

    _ = hug.argument(emitter, .{ .close = closed, .open = open }) orelse return null;

    return closed;
}

fn member_closed(emitter: *const Emitter, bounds: struct { head: u32, object: u32 }) ?u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.object < emitter.count);

    var closed: ?u32 = null;
    var scan = bounds.head;

    while (scan <= bounds.object) : (scan += 1) {
        if (!walk.is_close(emitter.tokens[scan].kind)) continue;

        const open = emitter.brackets.open_of(scan) orelse continue;
        if (open < bounds.head) continue;
        if (open + 1 == scan) continue;

        closed = scan;
    }

    return closed;
}

pub fn chain_listed_last(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(emitter.depth <= emitter.nest.len);
    assert(extent.stop <= emitter.count);

    var depth = emitter.depth;

    while (depth > 0) : (depth -= 1) {
        const frame = &emitter.nest[depth - 1];
        if (frame.close <= extent.stop) continue;

        if (frame.open < extent.head) {
            const listed = chain_listed_last_listed(frame);
            const after = chain_listed_last_after(emitter, extent.stop);

            if (!listed) return false;
            return after == frame.close;
        }
    }

    return false;
}

fn chain_listed_last_listed(frame: *const core.Frame) bool {
    const spread = frame.spread orelse return false;
    if (spread != .members) return false;
    if (frame.kind.eql(.{ .punctuation = .paren_open })) return true;
    if (frame.kind.eql(.{ .punctuation = .bracket_open })) return true;
    return frame.kind == .block_start;
}

fn chain_listed_last_after(emitter: *const Emitter, stop: u32) ?u32 {
    assert(stop < emitter.count);

    const held = emit.ahead_of(emitter, stop) orelse return null;

    assert(held > stop);

    if (emitter.tokens[held].is_punctuation(.comma)) {
        return emit.ahead_of(emitter, held) orelse held;
    }

    return held;
}

pub fn member_last(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (core.memo_extent(emitter, .member_last, extent)) |held| {
        return held.value orelse extent.head;
    }

    const last = member_last_scan(emitter, extent);

    core.memo_store_extent(emitter, .member_last, extent, last);

    return last;
}

fn member_last_scan(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var found = extent.head;
    var scan = extent.head;

    while (scan <= extent.stop) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
            assert(end >= scan);
            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (emit.is_dot(emitter, scan)) found = scan;
        } else {}

        scan += 1;
    }

    assert(found <= extent.stop);

    return found;
}

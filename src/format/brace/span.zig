const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../../syntax.zig").Token;
const access = @import("access.zig");
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const clause = @import("clause.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const curry = @import("curry.zig");
const destructure = @import("destructure.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const forced = @import("forced.zig");
const heritage = @import("heritage.zig");
const hug = @import("hug.zig");
const ir = @import("../ir.zig");
const jsx = @import("jsx.zig");
const join = @import("join.zig");
const key = @import("key.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const merge = @import("merge.zig");
const wrapping_sequence_paren = @import("measure.zig").wrapping_sequence_paren;
const own = @import("own.zig");
const padded = @import("../text.zig").spaced;
const chain_key_parted = @import("value.zig").chain_key_parted;
const requoted = @import("../text.zig").requoted;
const returns = @import("returns.zig");
const semi = @import("semi.zig");
const sole = @import("sole.zig");
const split = @import("split.zig");
const stream = @import("../stream.zig");
const tags = @import("tags.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;
const Frame = core.Frame;

pub const Union = struct {
    first: u32,
    head: u32,
    lead: ?u32,
    open: u32,
    stop: u32,
};

const Scopes = struct {
    depth: u32,
    held: [brace.nest_depth_max]bool,

    const empty: Scopes = .{ .depth = 0, .held = @splat(false) };

    fn close(scopes: *Scopes) void {
        assert(scopes.depth <= brace.nest_depth_max);

        scopes.depth -|= 1;
    }

    fn open(scopes: *Scopes, template: bool) void {
        assert(scopes.depth <= brace.nest_depth_max);

        if (scopes.depth == brace.nest_depth_max) return;

        scopes.held[scopes.depth] = template;
        scopes.depth += 1;
    }

    fn templated(scopes: *const Scopes) bool {
        assert(scopes.depth <= brace.nest_depth_max);

        return scopes.depth > 0 and scopes.held[scopes.depth - 1];
    }

    fn valued(scopes: *const Scopes) bool {
        assert(scopes.depth <= brace.nest_depth_max);

        return scopes.depth > 0 and !scopes.held[scopes.depth - 1];
    }
};

const LevelFlags = struct { argued: bool, conditioned: bool, parenthesized: bool };

const WrapRoom = struct {
    end: u32,
    floor: u32,
    from: u32,
    open: u32,
    owing: u32,
    tail: u32,
};

const Ranks = [binary_operator_max]struct { u32, u32 };
const RewriteAt = struct { at: u32, close: u32, held: u32 };
const SpreadHeads = [argument_head_max]u32;
const SeatedStep = enum { broke, passed, refused };

const Bars = struct {
    angles: u32,
    braced: bool,
    depth: u32,
    first: ?u32,
    stop: u32,
    tested: bool,
};

const BarsRun = union(enum) { ended, next: u32 };
const BarsStep = enum { ended, refused, walked };
const HeadScan = struct { head: u32, scan: u32 };
const UnionMeasure = struct { led: u32, opens: u32, room: u32, stop: u32, trailing: u32 };
const Measured = struct { leveled: u32, spans: u32 };

const BinarySoles = struct {
    head: u32,
    levels: u32,
    listed: bool,
    opens: u32,
    stop: u32,
    trailing: u32,
    width: u32,
};

const OperandRun = struct {
    from: u32,
    level: u32,
    operator: u32,
    stop: u32,
    trailing: u32,
};

const TailAt = struct { opens: u32, operator: u32 };
pub const argument_head_max: u32 = 8;
const alias_marks: []const []const u8 = &.{ ".", "?.", "<", ">", "," };
const ampersand_words: []const []const u8 = &.{"&"};

const arrow_heads: []const []const u8 = &.{
    "async",
    "await",
    "case",
    "default",
    "delete",
    "do",
    "else",
    "new",
    "return",
    "typeof",
    "void",
    "yield",
};

const binary_equalities: []const []const u8 = &.{ "!=", "!==", "==", "===" };
const binary_operator_max: u32 = 64;
const binary_products: []const []const u8 = &.{ "%", "*", "/" };
const binary_links: []const []const u8 = &.{ "&&", "*", "+", "-", "??", "||" };

const binary_ranks: []const struct { []const u8, u32 } = &.{
    .{ "!=", 7 },
    .{ "!==", 7 },
    .{ "%", 11 },
    .{ "&", 6 },
    .{ "&&", 3 },
    .{ "*", 11 },
    .{ "**", 12 },
    .{ "+", 10 },
    .{ "-", 10 },
    .{ "/", 11 },
    .{ "<<", 9 },
    .{ "<=", 8 },
    .{ "==", 7 },
    .{ "===", 7 },
    .{ ">=", 8 },
    .{ ">>", 9 },
    .{ ">>>", 9 },
    .{ "??", 1 },
    .{ "^", 5 },
    .{ "in", 8 },
    .{ "instanceof", 8 },
    .{ "|", 4 },
    .{ "||", 2 },
};

const bitwise_marks: []const []const u8 = &.{ ".", "?.", "|", "&", "^", "!", "~" };
const bitwise_operators: []const []const u8 = &.{ "&", "^", "|" };
const bitwise_scan_max: u32 = 64;
const bitwise_unaries: []const []const u8 = &.{ "!", "~", "-", "+", "typeof", "void" };
const cast_words: []const []const u8 = &.{ "as", "satisfies" };
const branch_align_columns: u32 = 2;
const clause_word_bodies: []const []const u8 = &.{ "do", "else" };
pub const chain_scan_max: u32 = 4096;
const compare_rank: u32 = 8;
const header_scan_max: u32 = 64;
const hugged_heads: []const []const u8 = &.{ "async", "function" };
const logical_words: []const []const u8 = &.{ "&&", "||", "??" };
const postfix_words: []const []const u8 = &.{ "++", "--" };
pub const printed_line_max: u32 = 4;
const shift_rank: u32 = 9;
const shift_width_max: u32 = 3;
const bar_columns: u32 = 2;

const field_words: []const []const u8 = &.{
    "abstract",
    "declare",
    "override",
    "private",
    "protected",
    "public",
    "readonly",
    "static",
};

const narrow_modifier_words: []const []const u8 = &.{
    "abstract",
    "accessor",
    "declare",
    "override",
    "private",
    "protected",
    "public",
    "readonly",
    "static",
};

const tight_after: []const []const u8 = &.{ "!", "#", "(", "...", "?.", "@", "~" };
const tight_before: []const []const u8 = &.{ "!", ")", ",", "--", ".", ";", "?.", "]" };
const operand_link_max: u32 = 64;
const union_scan_max: u32 = 1024;
const statement_unaries: []const []const u8 = &.{ "delete", "typeof", "void" };

const wrapped_operators: []const []const u8 = &.{
    "!=",
    "!==",
    "%",
    "&&",
    "*",
    "+",
    "-",
    "/",
    "<=",
    "==",
    "===",
    ">=",
    "??",
    "in",
    "instanceof",
    "||",
};

const wrapped_refused: []const []const u8 = &.{ "=", "=>", "?", "as", "satisfies" };
const wrapped_words: []const []const u8 = &.{ "return", "throw" };
const wrapping_comment_max: u32 = 4;
const wrapping_words: []const []const u8 = &.{ "super", "this" };

fn closes_angles(text: []const u8) bool {
    if (text.len == 0) return false;

    for (text) |byte| {
        if (byte != '>') return false;
    }

    assert(text[0] == '>');

    return true;
}

pub fn words_contain(words: []const []const u8, text: []const u8) bool {
    assert(words.len <= std.math.maxInt(u16));
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(word, text)) return true;
    }

    return false;
}

pub fn angled_object(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.angle_objects) return false;
    if (emitter.brackets.angles_at(open) == 0) return false;

    const before = emit.back_of(emitter, open) orelse return false;
    const marked = emitter.tokens[before].text(emitter.source);
    const angled = walk.eql(marked, "<") or walk.eql(marked, ",");
    if (!angled) return false;

    var scan = open;

    for (0..union_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return true;
        const kind = emitter.tokens[held].kind;
        if (kind == .block_start) return true;
        if (kind == .block_end) return true;
        if (kind == .comment) return true;
        if (kind.eql(.{ .punctuation = .semicolon })) return true;
        if (kind.eql(.{ .punctuation = .paren_close })) return false;

        scan = held;
    }

    return false;
}

pub fn binary_assigned(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);

    const head, const stop = binary_assigns(emitter, previous) orelse return false;
    return !binary_parted(emitter, .{ .head = head, .stop = stop });
}

fn binary_assigns(emitter: *const Emitter, previous: u32) ?struct { u32, u32 } {
    assert(previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.binary_parts) return null;
    if (!emitter.tokens[previous].is_punctuation(.assign)) return null;
    if (list.assign_owed(emitter)) return null;
    if (!edge.inside_a_body(emitter)) return null;
    if (binary_inline(emitter, previous)) return null;
    if (own.enum_valued(emitter, previous)) return null;

    const head, const stop = binary_valued(emitter, previous) orelse return null;

    if (binary_inlined(emitter, stop)) return null;
    if (!binary_lined(emitter, .{ .head = head, .stop = stop })) return null;
    return .{ head, stop };
}

pub fn binary_broken(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (emitter.tokens[step.position].length == 0) return false;
    if (shifted_pair(emitter, step)) return false;

    const head, const stop = binary_owned(emitter, step.previous) orelse return false;

    assert(head <= stop);

    if (binary_parted(emitter, .{ .head = head, .stop = stop })) return false;
    if (wrap.nest_bodied(
        emitter,
        .{ .head = head, .operator = step.previous, .stop = stop },
    )) return true;

    if (binary_printed(emitter, step.previous, .{ .head = head, .stop = stop })) return false;
    return binary_wide(emitter, .{ .head = head, .last = stop });
}

fn binary_printed(emitter: *const Emitter, previous: u32, extent: core.Extent) bool {
    assert(previous < emitter.count);
    assert(extent.head <= extent.stop);

    if (!emitter.policy.chain_simples) return false;

    const wrapped = emitter.previous == previous and comment.binary_wrapped(emitter);
    const held = wrapped or binary_nested(emitter, previous);
    if (!held) return false;
    if (wrap.operand_run_trailed(emitter, extent.stop)) return false;
    return sole.binary_soled(emitter, extent);
}

pub fn binary_carried(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;

    const previous = line.coded(emitter) orelse return null;
    if (!wrapping_operator(emitter, previous)) return null;

    const head, const stop = binary_run(emitter, previous) orelse return null;

    if (element_level(emitter, head)) |level| {
        const tested = binary_carried_tested(emitter, previous) +
            call.binary_subrun_step(emitter, .{ .head = head, .previous = previous, .stop = stop });

        assert(level + tested < std.math.maxInt(u32));

        return level + tested;
    }

    if (list.spreads(emitter)) {
        if (line.at(emitter, head)) |found| {
            const frame = line.frame(emitter);
            if (found.start - 1 < frame.open) return frame.inset;
        }
    }

    const level = lead.leveled_at(emitter, head) orelse return null;
    const looked = emitter.depth > 0 and list.bracket_lookup(emitter, line.frame(emitter).open);
    const steps = binary_stated(emitter, head) or looked or binary_cased(emitter, head);
    const returned = level + @intFromBool(steps and !binary_opened(emitter, head));

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn binary_cased(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = comment.back(emitter, head) orelse return false;
    if (emitter.tokens[before].kind != .keyword) return false;
    return walk.eql(emitter.tokens[before].text(emitter.source), "case");
}

fn binary_opened(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const top = emitter.wraps_owed - 1;
    return emitter.wraps_armed[top] and emitter.wrapped[top].start == head;
}

pub fn binary_stated(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.policy.chain_simples);

    const statement = edge.statement_head(emitter, head) orelse return false;

    assert(statement <= head);

    if (statement != head) return false;

    const before = comment.back(emitter, head) orelse return true;
    const token = emitter.tokens[before];
    if (token.is_punctuation(.semicolon)) return true;
    if (token.kind == .block_end) return true;
    if (token.kind != .block_start) return false;
    return !emit.roled(emitter, before, brace.role_jsx_hole);
}

fn binary_carried_tested(emitter: *const Emitter, previous: u32) u32 {
    assert(previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!sole.binary_tested(emitter, previous)) return 0;
    if (!sole.binary_test_indents(emitter, previous)) return 0;
    return 1;
}

fn binary_held(emitter: *const Emitter, previous: u32, spread: bool) ?struct { u32, u32 } {
    assert(previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.binary_parts) return null;
    if (!wrapping_operator(emitter, previous)) return null;

    const owns = list.assign_held(emitter, previous) or body_owned(emitter, previous);

    const settled = !spread and owns and !binary_nested(emitter, previous) and
        !body_grouped(emitter) and !paren_run(emitter);

    if (settled) return null;
    if (binary_inline(emitter, previous)) return null;
    if (binary_nested(emitter, previous)) return call.binary_operand(emitter, previous);

    const head, const stop = binary_run(emitter, previous) orelse return null;
    const seat = binary_seat(emitter, .{ .head = head, .stop = stop }) orelse return null;

    if (binary_inlined(emitter, stop)) return null;
    if (own.enum_valued(emitter, seat)) return null;

    const wrapped_last = emitter.wraps_owed == 0 and
        words_contain(wrapped_words, emitter.tokens[seat].text(emitter.source));

    if (wrapped_last) return null;
    if (!binary_spine(emitter, .{ .head = head, .previous = previous, .stop = stop })) return null;
    return .{ head, stop };
}

pub fn binary_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.binary_parts) return false;
    if (!wrapping_operator(emitter, step.previous)) return false;

    if (!split.unsourced(emitter)) {
        const from = emitter.tokens[step.previous].end();
        const to = emitter.tokens[step.position].offset;
        if (body.parted_by(emitter, .{ .from = from, .to = to }) > 0) return false;
    }

    if (binary_nested(emitter, step.previous)) return !binary_broken(emitter, step);

    const head, const stop = binary_run(emitter, step.previous) orelse return false;
    return !binary_spine(emitter, .{ .head = head, .previous = step.previous, .stop = stop });
}

pub fn binary_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const held = line.coded(emitter) orelse return null;

    assert(held < emitter.count);

    const bodied: u32 = @intFromBool(bodied_owed(emitter, position));
    if (binary_leveled(emitter, held)) return binary_level_run(
        emitter,
        .{ .bodied = bodied, .held = held },
    );

    const head, _ = binary_assigns(emitter, held) orelse return null;

    _ = head;

    const noted = emitter.line_before > held;
    const returned = item_level(emitter) + @intFromBool(!noted);

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn binary_level_run(emitter: *const Emitter, bounds: struct { bodied: u32, held: u32 }) u32 {
    assert(bounds.held < emitter.count);
    assert(bounds.bodied <= 1);

    const argued = binary_argued(emitter, bounds.held);
    const parenthesized = binary_parenthesized(emitter, bounds.held);
    const conditioned = binary_conditioned(emitter, bounds.held);
    const flags: LevelFlags =
        .{ .argued = argued, .conditioned = conditioned, .parenthesized = parenthesized };
    const based = binary_level_based(emitter, bounds.held, flags);
    const later = wrap.binary_trailing(emitter, bounds.held);
    const sequenced = bind.sequence_wrapped_item(emitter, bounds.held);
    const nest_blocked = parenthesized and !later;
    const nest_active = !nest_blocked and !sequenced and binary_nested(emitter, bounds.held);
    const nested: u32 =
        @intFromBool(nest_active) * (1 + wrap.binary_ancestors(emitter, bounds.held));
    const testing =
        binary_level_testing(emitter, .{ .held = bounds.held, .nested = nested }, flags);
    const continued = sole.run_continued(emitter, bounds.held);
    const tested: u32 = @intFromBool(testing and !continued);
    const rooted =
        binary_level_rooted(emitter, .{ .based = based, .held = bounds.held, .nested = nested });
    const stepped = binary_level_stepped(emitter, bounds.held, parenthesized);
    const stepping = argued or binary_casted(emitter, bounds.held) or
        binary_defaulted(emitter, bounds.held);
    const listed = stepping and !binary_level_tested_gap(emitter, bounds.held);
    const level =
        rooted + bounds.bodied + nested + tested + @intFromBool(stepped) + @intFromBool(listed);
    const concluded = testing and continued;
    if (concluded) return @max(level, emitter.printed);
    assert(level < std.math.maxInt(u32));

    return level;
}

fn binary_defaulted(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (!list.spreads(emitter)) return false;

    const head, _ = binary_run(emitter, held) orelse return false;
    const before = emit.back_of(emitter, head) orelse return false;
    const frame = line.frame(emitter);
    return own.value_defaulted(emitter, before, &frame);
}

fn binary_casted(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!list.spreads(emitter)) return false;

    const head, _ = binary_run(emitter, held) orelse return false;
    return sole.run_casted(emitter, head);
}

fn binary_level_based(emitter: *const Emitter, held: u32, flags: LevelFlags) u32 {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (flags.argued) {
        if (binary_based(emitter, held)) |based| return based;
    }

    const headless = flags.parenthesized and emitter.indent < emitter.printed and
        binary_headless(emitter, held);

    if (headless) return emitter.indent;

    const headed = flags.parenthesized or flags.conditioned;

    if (headed) {
        if (binary_headed_level(emitter, held)) |level| return level;
    }

    if (tern.branch_run_seat(emitter, held)) |level| return level;
    if (wrap.paired_seat(emitter, held)) |level| return level;
    if (wrap.operand_chain_level(emitter, held)) |level| return level;
    return item_level(emitter);
}

fn binary_level_testing(
    emitter: *const Emitter,
    bounds: struct { held: u32, nested: u32 },
    flags: LevelFlags,
) bool {
    assert(bounds.held < emitter.count);
    assert(bounds.nested <= core.wrap_depth_max + 1);

    if (bounds.nested != 0) return false;
    if (flags.parenthesized) return false;
    if (flags.argued) return false;
    if (flags.conditioned) return false;
    if (binary_armed(emitter, bounds.held)) return false;

    const tested = sole.binary_tested(emitter, bounds.held) and
        sole.binary_test_indents(emitter, bounds.held);

    return tested or tern.binary_branched(emitter, bounds.held);
}

fn binary_level_tested_gap(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return sole.binary_tested(emitter, held) and !sole.binary_test_indents(emitter, held);
}

fn binary_level_rooted(
    emitter: *const Emitter,
    bounds: struct { based: u32, held: u32, nested: u32 },
) u32 {
    assert(bounds.held < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(bounds.based < std.math.maxInt(u32));

    const inset = call.operand_inset(emitter, bounds.held);

    if (bounds.nested >= 1) {
        const returned = inset + @min(bounds.based, emitter.wraps_indent[wrap.run_top(emitter)]);

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    assert(inset + bounds.based < std.math.maxInt(u32));

    return inset + bounds.based;
}

fn binary_level_stepped(emitter: *const Emitter, held: u32, parenthesized: bool) bool {
    assert(held < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!parenthesized) return false;
    if (binary_level_tested_gap(emitter, held)) return false;

    const armed = paren_run(emitter) and emitter.wraps_armed[wrap.run_top(emitter)];
    return !armed;
}

fn binary_leveled(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);

    const owned = binary_owned(emitter, previous);
    return owned != null;
}

pub fn binary_operand_parted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.binary_lines) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;
    if (!wrapping_operator(emitter, step.previous)) return false;
    if (call.logical_operator(emitter, step.previous)) return false;

    const before = emit.back_of(emitter, step.previous) orelse return false;
    const kind = emitter.tokens[before].kind;

    const closed = kind.eql(.{ .punctuation = .bracket_close }) or
        kind.eql(.{ .punctuation = .paren_close });

    if (!closed) return false;
    if (operand_tailed(emitter, .{ .close = before, .operator = step.previous })) return false;

    const open = emitter.brackets.open_of(before) orelse return false;
    return open < emitter.line_first;
}

pub fn binary_owned(emitter: *const Emitter, previous: u32) ?struct { u32, u32 } {
    assert(previous < emitter.count);

    const found = binary_held(emitter, previous, false);

    if (found) |held| assert(held[0] <= held[1]);

    return found;
}

pub fn binary_rank(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!wrapping_operator(emitter, position)) return null;
    if (shift_width(emitter, position) >= 2) return shift_rank;
    if (shifted_pair(emitter, .{ .position = position, .previous = position -% 1 })) return null;
    if (comparing(emitter, position)) return compare_rank;

    const text = emitter.tokens[position].text(emitter.source);

    for (binary_ranks) |pair| {
        if (walk.eql(pair[0], text)) return pair[1];
    }

    return null;
}

fn bitwise_aliased(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.tokens[equals].is_punctuation(.assign));

    var scan = equals;

    for (0..bitwise_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];
        const text = token.text(emitter.source);
        if (walk.eql(text, "type")) return true;

        if (closes_angles(text)) {
            scan = list.opening(emitter, .{ .depth = @intCast(text.len), .position = held }) orelse
                return false;

            continue;
        }

        if (!token.ends_a_value()) {
            if (!words_contain(alias_marks, text)) return false;
        }

        scan = held;
    }

    return false;
}

fn bitwise_argued(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(walk.is_open(emitter.tokens[held].kind));

    const unaried = if (emit.back_of(emitter, held)) |found|
        words_contain(bitwise_unaries, emitter.tokens[found].text(emitter.source))
    else
        false;

    if (!emitter.tokens[held].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, held)) return true;
    if (split.headed(emitter, held)) return true;
    return unaried;
}

fn bitwise_untyped(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.brackets.angles_at(position) == 0);

    const held = line.coding(emitter, position) orelse return false;
    if (emit.roled(emitter, held, brace.role_type)) return false;
    return !emit.roled(emitter, position, brace.role_type);
}

fn bitwise_valued(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.brackets.angles_at(position) == 0);

    var scan = position;

    for (0..bitwise_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];

        if (walk.is_close(token.kind)) {
            if (emitter.brackets.open_of(held)) |open| {
                scan = open;

                continue;
            }
        }

        if (walk.is_open(token.kind)) return bitwise_argued(emitter, held);
        if (walk.is_close(token.kind)) return false;
        if (token.kind == .block_end) return false;

        if (token.is_punctuation(.comma)) {
            scan = held;

            continue;
        }

        const text = token.text(emitter.source);
        if (words_contain(wrapped_words, text)) return true;
        if (words_contain(cast_words, text)) return false;
        if (token.is_punctuation(.assign)) return !bitwise_aliased(emitter, held);

        if (!token.ends_a_value()) {
            const logical = words_contain(logical_words, text);

            if (!logical) {
                if (!words_contain(bitwise_marks, text)) return false;
            }
        }

        scan = held;
    }

    return false;
}

fn bodied_owed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.owns == 0) return false;

    for (emitter.wrapped[0..emitter.wraps_owed]) |held| {
        if (held.wrap != .bodied) continue;
        if (position > held.close) continue;
        if (held.depth != emitter.depth) continue;

        if (emitter.depth > 0) {
            if (line.frame(emitter).kind != .block_start) continue;
        }

        if (held.start < emitter.line_before) continue;
        if (held.start >= position) continue;
        return true;
    }

    return false;
}

fn branch_seated(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.ternary_levels) return null;
    if (!wrapping_ternary(emitter, position)) return null;

    var depth: u32 = 0;
    var scan = position;

    for (0..chain_scan_max) |_| {
        if (scan == 0) return null;

        scan -= 1;

        assert(scan < position);

        if (bind.hole_open(emitter, scan)) |hole| {
            scan = hole;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const closed = walk.is_close(kind) or kind == .block_end;
        const opened = bind.bracket_opens(emitter, scan);

        if (closed) {
            depth += 1;
        } else if (opened) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            if (branch_seat(emitter, scan)) return scan;
        } else {}
    }

    return null;
}

pub fn chain_broken(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_groups) return false;
    if (!jsx.chain_split(emitter, position)) return false;

    if (!edge.inside_a_body(emitter)) {
        if (!tmpl.holed(emitter)) return false;
    }

    return chain_expanded(emitter, position);
}

pub fn chain_flatted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emit.is_dot(emitter, position)) return false;
    if (!edge.inside_a_body(emitter)) return false;
    if (link.member_plain_cached(emitter, position)) return true;

    const head = link.chain_start(emitter, position) orelse return false;
    const stop = link.chain_stop(emitter, head) orelse return false;
    const summary = link.chain_groups(emitter, .{ .head = head, .stop = stop }, .{
        .target = position,
    });

    const merges = merge.chain_merges(
        emitter,
        .{ .groups = summary.count, .head = head },
        summary.first,
    );

    const cutoff: u32 = if (merges) 3 else 2;

    if (summary.count >= cutoff) {
        const from: u32 = @intFromBool(merges);
        const linked = if (summary.target_rank) |rank| rank >= from else false;
        if (!linked) return true;
        if (call.chain_composed(emitter, .{ .head = head, .stop = stop })) return false;
    }

    if (summary.count < cutoff) return true;
    return !chain_overflows(emitter, .{ .chain_end = stop, .head = head });
}

pub fn chain_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.line_before <= emitter.count);

    if (chain_comment_level(emitter, position)) |level| return level;
    if (merge.link_level(emitter, position)) |level| return level;

    if (emit.is_dot(emitter, position)) {
        if (!emit.is_dot(emitter, emitter.line_before)) {
            if (branch_seated(emitter, position)) |branch| {
                if (branch == emitter.line_before) {
                    assert(emitter.printed + 1 < std.math.maxInt(u32));

                    return emitter.printed + 1;
                }

                if (tern.ternary_chain_level(emitter, branch)) |level| return level;
            }
        }
    }

    return null;
}

fn chain_comment_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.line_before <= emitter.count);

    if (!split.unsourced(emitter)) return null;
    if (!emit.is_dot(emitter, position)) return null;
    if (emitter.line_before == 0) return null;
    if (emitter.line_before >= position) return null;
    if (emitter.tokens[emitter.line_before].kind != .comment) return null;

    const before = comment.back(emitter, emitter.line_before) orelse return null;
    const found = join.line_lead(emitter, before) orelse return null;
    const linked = emit.is_dot(emitter, found[0]) and link.chain_linked(emitter, found[0]);
    const closes = emitter.tokens[found[0]].is_punctuation(.paren_close);

    if (linked) return found[1];
    if (closes) return found[1];
    return null;
}

pub fn chain_parts(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.chain_groups) return false;
    if (!jsx.chain_split(emitter, step.position)) return false;
    if (link.member_plain_cached(emitter, step.position)) return false;

    const head = link.chain_start(emitter, step.position) orelse return false;
    const stop = link.chain_stop(emitter, head) orelse return false;
    const composed = call.chain_composed(emitter, .{ .head = head, .stop = stop });

    if (!composed) {
        if (!emitter.policy.chain_simples) {
            const from = emitter.tokens[head].offset;
            const to = emitter.tokens[stop].end();
            if (body.parted_by(emitter, .{ .from = from, .to = to }) > 0) return false;
        }
    }

    return chain_parts_linked(
        emitter,
        .{ .head = head, .position = step.position, .stop = stop },
        composed,
    );
}

fn chain_parts_linked(
    emitter: *const Emitter,
    bounds: struct { head: u32, position: u32, stop: u32 },
    composed: bool,
) bool {
    assert(bounds.head <= bounds.position);
    assert(bounds.stop < emitter.count);

    const extent: core.Extent = .{ .head = bounds.head, .stop = bounds.stop };
    const summary = link.chain_groups(emitter, extent, .{ .target = bounds.position });
    const merges = merge.chain_merges(
        emitter,
        .{ .groups = summary.count, .head = bounds.head },
        summary.first,
    );
    const cutoff: u32 = if (merges) 3 else 2;
    const from: u32 = @intFromBool(merges);
    const linked = if (summary.target_rank) |rank| rank >= from else false;

    if (linked) {
        if (link.chain_suffixed(emitter, extent)) return true;
    }

    if (summary.count == 0) {
        if (!composed) link.member_plain_record(emitter, extent);
    }

    if (summary.count < cutoff) return false;
    if (!linked) return false;
    if (chain_calls(emitter, extent) < 2) return false;
    if (composed) return true;
    if (!chain_overflows(emitter, .{ .chain_end = extent.stop, .head = extent.head })) return false;
    if (object_inline(emitter, extent)) emitter.unsettled.* = true;
    return true;
}

pub fn object_inline(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (emitter.unsettled.*) return false;

    var close = extent.stop;

    while (close > extent.head) : (close -= 1) {
        if (emitter.tokens[close].is_punctuation(.paren_close)) break;
    }

    const paren = emitter.brackets.open_of(close) orelse return false;
    const open = call.chain_call_start(emitter, paren);

    for (open + 1..close) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .block_start) continue;
        if (call.object_parted(emitter, scan)) continue;

        const held = emit.ahead_of(emitter, scan) orelse return false;
        if (emitter.tokens[held].kind != .block_end) return true;
    }

    return false;
}

fn comparing(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (core.memo_flag(emitter, .comparing, position)) |answer| return answer;

    const held = comparing_scanned(emitter, position);

    core.memo_store_flag(emitter, .comparing, position, held);

    return held;
}

fn comparing_scanned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emitter.brackets.angles_at(position) > 0) return false;
    if (shift_width(emitter, position) >= 2) return false;

    const text = emitter.tokens[position].text(emitter.source);
    if (walk.eql(text, ">")) return true;
    if (!walk.eql(text, "<")) return false;
    if (emit.roled(emitter, position, brace.role_type)) return false;

    if (emit.roled(emitter, position, brace.role_spaced)) {
        const slashed = if (emit.ahead_of(emitter, position)) |held|
            std.mem.startsWith(u8, emitter.tokens[held].text(emitter.source), "/") and
                emitter.tokens[held].offset == emitter.tokens[position].end()
        else
            false;

        if (!slashed) return true;
    }

    return comparing_scan(emitter, position);
}

fn comparing_scan(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(walk.eql(emitter.tokens[position].text(emitter.source), "<"));

    var depth: u32 = 0;
    var scan = position;

    for (0..emitter.count) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return true;
        const kind = emitter.tokens[held].kind;

        if (tmpl.template_body(emitter, held)) |end| {
            scan = end;

            continue;
        }

        const opens = walk.is_open(kind) or kind == .block_start;

        if (opens) {
            scan = join.closing_of(emitter, held) orelse return true;

            continue;
        }

        const closes = walk.is_close(kind) or kind == .block_end or
            emitter.tokens[held].is_punctuation(.semicolon);

        if (closes) return true;

        const spelled = emitter.tokens[held].text(emitter.source);

        if (walk.eql(spelled, "<")) {
            depth += 1;
        } else if (closes_angles(spelled)) {
            if (spelled.len > depth) return false;

            depth -= @intCast(spelled.len);
        } else {}

        scan = held;
    }

    return true;
}

pub fn element_level(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!list.spreads(emitter)) return null;

    const frame = emitter.nest[emitter.depth - 1];
    const before = emit.back_of(emitter, head) orelse return null;
    if (before == frame.open) return frame.inset;
    if (!emitter.tokens[before].is_punctuation(.comma)) return null;

    var depth: u32 = 0;
    var scan = frame.open + 1;

    while (scan < before) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else {}
    }

    if (depth == 0) return frame.inset;
    return null;
}

fn grouping_paren(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const blocked = !emitter.tokens[pair.open].is_punctuation(.paren_open) or
        list.calling(emitter, pair.open);

    if (blocked) return false;

    if (emit.back_of(emitter, pair.open)) |held| {
        if (line.header_word(emitter, held)) return false;
    }

    var depth: u32 = 0;
    var found = false;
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
            const text = emitter.tokens[scan].text(emitter.source);
            const stops = walk.eql(text, ",") or walk.eql(text, "=>");
            if (stops) return false;

            const matched = words_contain(binary_links, text) or
                binary_rank(emitter, scan) != null or
                (walk.eql(text, "?") and !tern.optional(emitter, scan));

            found = found or matched;
        } else {}

        scan += 1;
    }

    return found;
}

pub fn header_bodied(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;
    if (!emitter.policy.header_parens) return null;

    const previous = line.coded(emitter) orelse return null;
    const bodied = clause.else_bodied(emitter, .{ .position = position, .previous = previous });
    if (bodied) |level| return level;
    if (!emitter.tokens[previous].kind.eql(.{ .punctuation = .paren_close })) return null;
    if (emitter.tokens[position].kind == .block_start) return null;

    const open = emitter.brackets.open_of(previous) orelse return null;
    if (!split.headed(emitter, open)) return null;

    const head = emit.word_before(emitter, open) orelse return null;
    const found = line.at(emitter, head) orelse return null;
    var led = found.level;

    if (emitter.bound_ring) |ring| {
        if (ring.start == found.start) led = ring.level;
    }

    assert(led + 1 < std.math.maxInt(u32));

    return led + 1;
}

pub fn header_broken(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.policy.header_parens) return false;
    if (!emitter.tokens[step.previous].kind.eql(.{ .punctuation = .paren_close })) return false;
    if (split.headed_block(emitter, step.position)) return false;

    const open = emitter.brackets.open_of(step.previous) orelse return false;
    if (!split.headed(emitter, open)) return false;
    if (emitter.line_first > open) return false;

    const end = call.valued_semicolon(emitter, step.position) orelse return false;
    if (forced.body(emitter, .{ .from = step.position, .to = end })) return true;

    const bound = clause.bound(emitter, .{ .close = step.previous, .head = open });
    return header_over(emitter, .{ .bound = bound, .end = end });
}

pub fn header_fitted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (header_worded(emitter, step)) {
        if (else_if_step(emitter, step)) return true;
        return !header_wide(emitter, step.position);
    }

    if (!header_headed(emitter, step)) return false;
    return !header_broken(emitter, step);
}

fn else_if_step(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!walk.eql(emitter.tokens[step.previous].text(emitter.source), "else")) return false;
    return walk.eql(emitter.tokens[step.position].text(emitter.source), "if");
}

fn header_headed(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.policy.header_parens) return false;
    if (!emitter.tokens[step.previous].kind.eql(.{ .punctuation = .paren_close })) return false;
    if (split.headed_block(emitter, step.position)) return false;

    const open = emitter.brackets.open_of(step.previous) orelse return false;
    if (!split.headed(emitter, open)) return false;
    return emitter.line_first <= open;
}

pub fn header_lined(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[open].kind != .block_start) return null;

    var scan = open;

    for (0..header_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;

        assert(held < scan);

        if (walk.is_close(kind)) {
            scan = emitter.brackets.open_of(held) orelse return null;

            continue;
        }

        if (walk.is_open(kind)) return null;
        if (line.header_word(emitter, held)) return held;
        if (kind.eql(.{ .punctuation = .semicolon })) return null;
        if (line.word_is(emitter, held, emitter.policy.head_stops)) return null;

        scan = held;
    }

    return null;
}

fn header_worded(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.policy.header_parens) return false;

    const kind = emitter.tokens[step.position].kind;
    if (kind == .block_start) return false;
    if (kind.eql(.{ .punctuation = .semicolon })) return false;
    if (!line.word_is(emitter, step.previous, emitter.policy.body_words)) return false;

    const text = emitter.tokens[step.previous].text(emitter.source);
    if (walk.eql(text, "do")) return emitter.line_first == step.previous;
    if (walk.eql(text, "else")) return else_opens_line(emitter, step.previous);
    return false;
}

fn else_opens_line(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.line_first <= word);

    if (emitter.line_first == word) return true;

    for (emitter.line_first..word) |index| {
        const token = emitter.tokens[index];
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;
        if (token.kind == .comment) continue;
        if (index == emitter.line_first) {
            if (token.kind == .block_end) continue;
        }

        return false;
    }

    return true;
}

fn indented(
    emitter: *Emitter,
    source: []const u8,
    bounds: struct { at: u32, to: u32, width: u32 },
    tabbed: bool,
) error{Overflow}!u32 {
    assert(bounds.at < bounds.to);
    assert(bounds.to <= source.len);
    assert(bounds.width < std.math.maxInt(u32));

    const byte = source[bounds.at];
    const blank = byte == '\n' or byte == ' ' or byte == '\t';
    const plain = !tabbed or !blank;

    if (plain) {
        try emitter.arena.push(source[bounds.at .. bounds.at + 1]);

        assert(bounds.at + 1 <= bounds.to);

        return bounds.at + 1;
    }

    var stop: u32 = bounds.at + @as(u32, @intFromBool(byte == '\n'));

    while (stop < bounds.to) {
        const spaced = source[stop] == ' ' or source[stop] == '\t';
        if (!spaced) break;

        stop += 1;
    }

    const ends = stop >= bounds.to or source[stop] == '\n';

    if (byte != '\n') {
        if (!ends) try emitter.arena.push(source[bounds.at..stop]);

        assert(stop <= bounds.to);

        return stop;
    }

    const lead_width = stream.prefix_width(source[bounds.at + 1 .. stop], bounds.width);

    try emitter.arena.push("\n");

    if (!ends) try padded(emitter.arena, lead_width);

    assert(stop <= bounds.to);

    return stop;
}

pub inline fn jsx_body(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (!emit.roled(emitter, position, brace.role_jsx)) return null;
    return tags.body_close(emitter, position);
}

pub fn line_opened(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const found = line.at(emitter, position) orelse return null;

    assert(found.start > 0);

    return found.start - 1;
}

pub fn opened_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth < 2) return null;

    const held = emitter.nest[emitter.depth - 2];
    if (held.spread == null) return null;
    if (position <= held.open) return null;

    const head = opened_head(emitter, .{ .open = held.open, .position = position });

    if (opened_declared(emitter, held)) {
        if (emitter.line_first == head) return null;

        if (emitter.line_first < head) {
            assert(held.inset + 1 <= emitter.count);

            return held.inset + 1;
        }
    }

    if (emitter.line_first <= head) return held.inset;
    return null;
}

fn opened_declared(emitter: *const Emitter, held: Frame) bool {
    assert(held.open < emitter.count);
    assert(emitter.listed <= core.binder_depth_max);

    if (emitter.listed == 0) return false;
    if (emitter.binders[emitter.listed - 1].start <= held.open) return false;
    return comment.header_clauses(emitter, held.open);
}

fn opened_head(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) u32 {
    assert(bounds.open < bounds.position);
    assert(bounds.position < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.position;

    while (scan > bounds.open + 1) {
        scan -= 1;

        if (bind.hole_open(emitter, scan)) |hole| {
            assert(hole < scan);

            scan = hole;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const closes = walk.is_close(kind) or kind == .block_end;
        const opens = bind.bracket_opens(emitter, scan);

        if (closes) {
            depth += 1;
        } else if (opens) {
            depth -|= 1;
        } else if (depth == 0) {
            if (emitter.tokens[scan].is_punctuation(.comma)) {
                assert(scan + 1 <= emitter.count);

                return scan + 1;
            }
        } else {}
    }

    assert(bounds.open + 1 <= emitter.count);

    return bounds.open + 1;
}

pub fn operand_wrap(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.binary_lines) return null;
    if (emitter.depth == 0) return null;
    if (emitter.tokens[position].kind == .comment) return null;

    const framed = emitter.depth > 1 and
        walk.is_open(emitter.tokens[position].kind) and
        line.frame(emitter).open == position;

    const frame = if (framed) emitter.nest[emitter.depth - 2] else line.frame(emitter);
    const seated = emitter.depth - @intFromBool(framed);
    if (operand_wrapped(emitter, seated)) return null;
    if (!split.headed(emitter, frame.open)) return null;

    const head = line.coding(emitter, frame.open) orelse return null;
    if (head > position) return null;
    if (comment.header_clauses(emitter, frame.open)) return null;

    const stop = comment.back(emitter, frame.close) orelse return null;
    if (head > stop) return null;

    return operand_wrap_ranked(
        emitter,
        .{ .head = head, .open = frame.open, .position = position, .stop = stop },
    );
}

fn operand_wrap_ranked(
    emitter: *const Emitter,
    bounds: struct { head: u32, open: u32, position: u32, stop: u32 },
) ?struct { u32, core.Wrap } {
    assert(bounds.head <= bounds.position);
    assert(bounds.stop < emitter.count);

    if (bounds.position != bounds.head) {
        const held = split.coded_at(emitter, bounds.position) orelse return null;
        if (!wrapping_operator(emitter, held)) return null;
    }

    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const count = operand_ranked(
        emitter,
        .{ .head = bounds.head, .stop = bounds.stop },
        &ranks,
    ) orelse return null;
    var floor: u32 = std.math.maxInt(u32);
    var rank_index: u32 = 0;

    while (rank_index < count) : (rank_index += 1) {
        if (ranks[rank_index][1] < floor) floor = ranks[rank_index][1];
    }

    const coded_opens = operand_coded(
        emitter,
        .{ .count = count, .floor = floor, .position = bounds.position },
        &ranks,
    );
    const opens = bounds.position == bounds.head or coded_opens;
    if (!opens) return null;

    var end = bounds.stop;
    var end_index: u32 = 0;

    while (end_index < count) : (end_index += 1) {
        const at = ranks[end_index][0];
        const rank = ranks[end_index][1];
        const matches = at > bounds.position and rank == floor;

        if (matches) {
            end = comment.back(emitter, at) orelse at -| 1;

            break;
        }
    }

    var from = bounds.position;
    if (bounds.position != bounds.head) from = line.coding(emitter, bounds.position) orelse
        return null;
    if (end <= from) return null;

    const owing = owing: {
        const after = line.coding(emitter, end) orelse break :owing 0;
        if (!wrapping_operator(emitter, after)) break :owing 0;

        break :owing 1 + emitter.tokens[after].length;
    };

    const room: WrapRoom = .{
        .end = end,
        .floor = floor,
        .from = from,
        .open = bounds.open,
        .owing = owing,
        .tail = comment.block_tail(emitter, end),
    };
    return operand_wrap_room(emitter, &room);
}

fn operand_wrap_room(emitter: *const Emitter, bounds: *const WrapRoom) ?struct { u32, core.Wrap } {
    assert(bounds.from < bounds.end);
    assert(bounds.end < emitter.count);
    assert(bounds.owing < std.math.maxInt(u32));

    var inside: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const inner = operand_ranked(
        emitter,
        .{ .head = bounds.from, .stop = bounds.end },
        &inside,
    ) orelse return null;
    var inner_index: u32 = 0;

    while (inner_index < inner) : (inner_index += 1) {
        if (inside[inner_index][1] <= bounds.floor) return null;
    }

    if (split.unsourced(emitter)) {
        const operator = inside[0][0];

        if (hardened(emitter, .{ .from = operator, .to = bounds.tail })) return .{
            bounds.tail,
            .argued,
        };
    }

    const header = link.line_led(emitter, bounds.open) orelse wrap.header_led(emitter);
    const lead_from = operand_noted_head(emitter, bounds.from);

    const room = (header + 1) * emitter.options.indent_width +
        printed_columns(emitter, .{ .from = lead_from, .to = bounds.tail }) + bounds.owing;

    if (room > emitter.options.line_width) return .{ bounds.tail, .argued };
    return null;
}

fn operand_noted_head(emitter: *const Emitter, from: u32) u32 {
    assert(from < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!split.unsourced(emitter)) return from;

    var head = from;

    for (0..wrapping_comment_max) |_| {
        const held = emit.back_of(emitter, head) orelse break;
        if (emitter.tokens[held].kind != .comment) break;
        if (!comment.block_inline(emitter, held)) break;
        if (body.parts_at(emitter, .{ .position = head, .previous = held })) break;

        head = held;
    }

    return head;
}

fn operand_coded(
    emitter: *const Emitter,
    bounds: struct { count: u32, floor: u32, position: u32 },
    ranks: *const Ranks,
) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.count <= binary_operator_max);

    const held = split.coded_at(emitter, bounds.position) orelse return false;
    var index: u32 = 0;

    while (index < bounds.count) : (index += 1) {
        const matched = ranks[index][0] == held and ranks[index][1] == bounds.floor;
        if (matched) return true;
    }

    return false;
}

fn operand_wrapped(emitter: *const Emitter, seated: u32) bool {
    assert(seated <= brace.nest_depth_max);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    var index: u32 = 0;

    while (index < emitter.wraps_owed) : (index += 1) {
        if (emitter.wrapped[index].depth >= seated) return true;
    }

    return false;
}

pub fn operand_ranked(emitter: *const Emitter, extent: core.Extent, ranks: *Ranks) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var count: u32 = 0;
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
            const scored = emitter.brackets.angles_at(scan) == 0 and
                wrapping_operator(emitter, scan);

            const rank = if (scored)
                call.operator_level(emitter, scan)
            else
                call.binary_level_max;

            if (rank < call.binary_level_max) {
                if (count == binary_operator_max) return null;

                ranks[count] = .{ scan, rank };
                count += 1;
            }
        } else {}
    }

    if (count == 0) return null;

    assert(count <= binary_operator_max);

    return count;
}

pub fn operator_leads(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.binary_parts) return false;
    if (!wrapping_operator(emitter, position)) return false;
    if (!walk.eql(emitter.tokens[position].text(emitter.source), "*")) return true;

    var before = emit.back_of(emitter, position);

    for (0..wrapping_comment_max) |_| {
        const held = before orelse return true;
        if (emitter.tokens[held].kind != .comment) break;

        before = emit.back_of(emitter, held);
    }

    const held = before orelse return true;
    return emitter.tokens[held].kind != .block_end;
}

pub fn owned_break(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (heritage.broken(emitter, position)) return true;
    if (unite.union_broken(emitter, position)) return true;
    return union_closed(emitter, position);
}

pub fn owned_join(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (heritage.joined(emitter, position)) return true;
    return unite.union_joined(emitter, position);
}

fn paren_objected(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(emitter.tokens[pair.open].is_punctuation(.paren_open));

    if (!emitter.policy.chain_simples) return false;

    const last = emit.back_of(emitter, pair.close) orelse return false;
    if (emitter.tokens[last].kind != .block_end) return false;

    const curly = emitter.brackets.open_of(last) orelse return false;
    const held = emit.back_of(emitter, curly) orelse return false;
    if (held <= pair.open) return false;
    return line.word_is(emitter, held, ampersand_words);
}

fn paren_intersected(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emit.roled(emitter, pair.open, brace.role_type)) return false;

    if (emit.back_of(emitter, pair.open)) |held| {
        if (line.word_is(emitter, held, ampersand_words)) {
            const found = emit.back_of(emitter, held) orelse return false;
            return emitter.tokens[found].kind == .block_end;
        }

        if (line.word_is(emitter, held, &.{ "keyof", "|" })) {
            if (paren_objected(emitter, pair)) return true;
        }
    }

    const held = emit.ahead_of(emitter, pair.close) orelse return false;

    if (line.word_is(emitter, held, &.{"|"})) {
        if (paren_objected(emitter, pair)) return true;
    }

    return line.word_is(emitter, held, ampersand_words);
}

fn paren_membered(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const bar = emit.back_of(emitter, open) orelse return false;
    if (!walk.eql(emitter.tokens[bar].text(emitter.source), "|")) return false;

    const held = emit.back_of(emitter, bar) orelse return false;
    const token = emitter.tokens[held];
    if (token.ends_a_value()) return true;
    return walk.eql(token.text(emitter.source), ">");
}

fn paren_returned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const colon = emit.back_of(emitter, open) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const held = emit.back_of(emitter, colon) orelse return false;
    return emitter.tokens[held].is_punctuation(.paren_close);
}

pub fn printed_columns(emitter: *const Emitter, bounds: core.Bounds) u32 {
    if (bounds.from <= bounds.to) assert(bounds.to < emitter.count);

    const room = printed_line_max *| emitter.options.line_width;

    const width = printed_columns_until(
        emitter,
        .{ .from = bounds.from, .room = room, .to = bounds.to },
    );

    assert(width < std.math.maxInt(u32));

    return width;
}

pub fn printed_over(emitter: *const Emitter, bounds: core.Bounds, room: u32) bool {
    if (bounds.from <= bounds.to) assert(bounds.to < emitter.count);
    assert(room < std.math.maxInt(u32));

    return printed_columns_until(
        emitter,
        .{ .from = bounds.from, .room = room, .to = bounds.to },
    ) > room;
}

fn printed_columns_until(
    emitter: *const Emitter,
    bounds: struct { from: u32, room: u32, to: u32 },
) u32 {
    if (bounds.from <= bounds.to) assert(bounds.to < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var previous: ?u32 = null;
    var scan = bounds.from;
    var width: u32 = 0;

    while (scan <= bounds.to) {
        if (width > bounds.room) break;

        const token = emitter.tokens[scan];
        const skipped = token.length == 0 or token.kind == .newline;

        if (skipped) {
            scan += 1;

            continue;
        }

        if (printed_whole(emitter, scan)) |found| {
            const close, const columns = found;

            if (previous) |held| width += @intFromBool(
                printed_blank(emitter, .{ .position = scan, .previous = held }),
            );

            width += columns;
            previous = close;
            scan = close + 1;

            continue;
        }

        if (printed_dropped(emitter, scan)) {
            scan += 1;

            continue;
        }

        width += quoted_columns(emitter, scan);

        if (previous) |held| {
            width += @intFromBool(printed_blank(emitter, .{ .position = scan, .previous = held }));

            if (walk.eql(emitter.tokens[held].text(emitter.source), "=>")) {
                const typed = emit.roled(emitter, scan, brace.role_type);
                const valued = !typed and tern.ternary_headed(emitter, scan) != null;

                if (valued) width += 2;
            }
        }

        previous = scan;
        scan += 1;
    }

    assert(width == 0 or previous != null);

    return width;
}

pub fn printed_blank(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    const held = emitter.tokens[step.previous];

    if (emit.is_dot(emitter, step.position)) return false;
    if (emit.is_dot(emitter, step.previous)) return false;
    if (jsx.holed(emitter, step.previous)) return false;
    if (jsx.holed(emitter, step.position)) return false;
    if (held.kind == .block_start) return join.closing_of(emitter, step.previous) != step.position;

    const token = emitter.tokens[step.position];

    if (token.kind == .block_end) {
        const open = emitter.brackets.open_of(step.position) orelse return false;
        return emitter.tokens[open].kind == .block_start and open != step.previous;
    }

    const before = held.text(emitter.source);
    if (words_contain(tight_after, before)) return false;
    if (walk.is_open(held.kind)) return false;
    if (tagged(emitter, step)) return false;

    const text = token.text(emitter.source);
    if (words_contain(tight_before, text)) return tight_blank(emitter, step);
    if (walk.is_close(token.kind)) return tight_blank(emitter, step);
    if (walk.eql(text, ":")) return tern.ternary(emitter, step.position);
    if (walk.eql(text, "?")) return !tern.optional(emitter, step.position);

    const opening = token.is_punctuation(.bracket_open) or token.is_punctuation(.paren_open);
    if (opening) return printed_opening(emitter, step);
    return printed_spaced(emitter, step);
}

fn printed_whole(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);

    if (tmpl.template_body(emitter, position)) |close| {
        return .{ close, tmpl.template_columns(emitter, .{ .close = close, .open = position }) };
    }

    const close = jsx.element_end(emitter, position) orelse return null;

    assert(close > position);

    const from = emitter.tokens[position].offset;
    const span: walk.Bounds = .{ .from = from, .to = emitter.tokens[close].end() };
    return .{ close, walk.columns(emitter.source, span) };
}

pub fn printed_dropped(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emitter.tokens[position].is_punctuation(.comma)) {
        if (emit.ahead_of(emitter, position)) |held| {
            if (walk.is_close(emitter.tokens[held].kind)) return true;
        }

        if (join.angle_comma_dropped(emitter, position)) return true;
    }

    if (emitter.tokens[position].is_punctuation(.semicolon)) {
        if (emit.ahead_of(emitter, position)) |held| {
            if (typed_brace(emitter, held)) return true;

            if (emitter.tokens[held].kind == .block_end) {
                if (type_closed(emitter, held)) return true;
            }
        }
    }

    const dropped = wrap_dropped(emitter, position);

    assert(!dropped);

    return dropped;
}

fn printed_opening(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    const held = emitter.tokens[step.previous];
    const token = emitter.tokens[step.position];
    const before = held.text(emitter.source);
    const braced = held.kind == .block_end and token.is_punctuation(.bracket_open);
    const opened = walk.eql(before, "<") and !comparing(emitter, step.previous);
    const angled = opened or printed_closing(emitter, step);

    if (held.is_punctuation(.paren_close)) {
        if (emitter.brackets.open_of(step.previous)) |open| {
            if (split.headed(emitter, open)) return true;
        }
    }

    if (emit.operand_at(emitter, step.previous)) return false;
    if (braced) return false;
    return !angled;
}

fn printed_closing(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    if (!closes_angles(emitter.tokens[step.previous].text(emitter.source))) return false;
    if (emitter.brackets.angles_at(step.previous) == 0) return false;
    if (emitter.tokens[step.position].is_punctuation(.bracket_open)) return true;
    if (printed_constructed(emitter, step.previous)) return true;
    if (printed_generic(emitter, step.previous)) return true;
    return link.angle_membered(emitter, step.previous);
}

fn printed_generic(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = list.signature_angle_open(emitter, close) orelse return false;
    const before = emit.back_of(emitter, open) orelse return false;
    return emitter.tokens[before].is_punctuation(.paren_open);
}

fn printed_constructed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = join.angle_head(emitter, close) orelse return false;
    const name = emit.back_of(emitter, open) orelse return false;
    const held = emit.back_of(emitter, name) orelse return false;

    return walk.eql(emitter.tokens[held].text(emitter.source), "new");
}

fn printed_spaced(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    const held = emitter.tokens[step.previous];
    const token = emitter.tokens[step.position];
    const before = held.text(emitter.source);
    const text = token.text(emitter.source);

    if (walk.eql(before, "<")) {
        if (!comparing(emitter, step.previous)) return false;
    }

    if (walk.eql(text, ">")) {
        const angled = emitter.brackets.angles_at(step.position) > 0;
        if (angled) return false;
    }

    if (walk.eql(text, "<")) {
        if (emitter.brackets.angles_at(step.position + 1) > 0) {
            if (!comparing(emitter, step.position)) {
                if (held.ends_a_value()) return false;
            }
        }
    }

    const tight = line.word_is(emitter, step.position, emitter.policy.tight_from_source) or
        line.word_is(emitter, step.previous, emitter.policy.tight_from_source);

    if (tight) {
        if (held.end() == token.offset) {
            const spaced = emit.roled(emitter, step.position, brace.role_spaced) or
                emit.roled(emitter, step.previous, brace.role_spaced);

            if (!spaced) return false;
        }
    }

    return true;
}

fn quoted_columns(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    const token = emitter.tokens[position];
    const plain = walk.token_columns(emitter.source, token);

    if (key.unquoting(emitter, position)) |found| {
        const span: walk.Bounds = .{ .from = found.offset, .to = found.offset + found.length };
        const returned = walk.columns(emitter.source, span);

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    const quoted, const quote = emit.requoting(emitter, position) orelse return plain;
    const former: u8 = if (quote == '"') '\'' else '"';
    var held: usize = 0;
    var written: u64 = 0;

    while (held < quoted.len) {
        if (quoted[held] != '\\') {
            written += @as(u64, @intFromBool(quoted[held] == quote)) + 1;
            held += 1;

            continue;
        }

        if (held + 1 >= quoted.len) {
            written += 1;

            break;
        }

        written += @as(u64, @intFromBool(quoted[held + 1] != former)) + 1;
        held += 2;
    }

    assert(held >= quoted.len);

    const grown = std.math.cast(i64, written) orelse 0;
    const shrunk = std.math.cast(i64, quoted.len) orelse 0;
    const moved = std.math.cast(i32, grown - shrunk) orelse 0;

    if (moved >= 0) {
        const returned = plain +| @as(u32, @intCast(moved));

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    const returned = plain -| @abs(moved);

    assert(returned < std.math.maxInt(u32));

    return returned;
}

pub fn comment_operand(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    const token = emitter.tokens[step.previous];
    if (token.kind != .comment) return false;
    if (!std.mem.startsWith(u8, token.text(emitter.source), "//")) return false;

    const text = emitter.tokens[step.position].text(emitter.source);

    if (!words_contain(wrapped_operators, text)) {
        if (!words_contain(emitter.policy.wrap_words, text)) return false;
    }

    const held = join.coded_before(emitter, step.previous) orelse return false;
    if (body.parts_at(emitter, .{ .position = step.previous, .previous = held })) return false;
    if (edge.statement_signed(emitter, .{ .held = held, .position = step.position })) return false;
    return emitter.tokens[held].ends_a_value();
}

fn requotes(
    emitter: *const Emitter,
    bounds: struct { held: u32, position: u32 },
    scopes: *const Scopes,
) bool {
    assert(bounds.position <= bounds.held);
    assert(bounds.held < emitter.count);

    if (scopes.templated()) return false;
    if (scopes.valued()) return true;

    var scan = bounds.held;

    while (scan > bounds.position) {
        scan -= 1;

        const token = emitter.tokens[scan];
        const skipped = token.kind == .newline or token.length == 0;
        if (skipped) continue;
        return token.kind.eql(.{ .punctuation = .assign });
    }

    return false;
}

pub fn respanned(emitter: *Emitter, cursor: core.Cursor, indents: bool) error{Overflow}!void {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    const from = emitter.tokens[cursor.position].offset;
    const to = emitter.tokens[cursor.close].end();

    const tabbed = indents and !emitter.options.tabs and
        std.mem.findScalar(u8, emitter.source[from..to], '\t') != null;

    const quoted = emitter.policy.string_quotes;
    const plain = !tabbed and !quoted;
    if (plain) return emit.spanned(emitter, cursor);

    const offset = emitter.arena.count();

    rewritten(
        emitter,
        .{ .close = cursor.close, .from = from, .position = cursor.position, .to = to },
        tabbed,
    ) catch |err| {
        emitter.arena.truncate(offset);

        return err;
    };

    emit.carriages_normalized(emitter, .{ .offset = offset, .position = cursor.position });

    if (walk.eql(emitter.arena.const_slice()[offset..], emitter.source[from..to])) {
        emitter.arena.truncate(offset);

        return emit.spanned(emitter, cursor);
    }

    emitter.previous = cursor.close;
    emitter.resume_at = cursor.close + 1;
    emitter.suppress_space = false;

    try emitter.document.push(.{ .verbatim_arena = .{
        .offset = offset,
        .length = emitter.arena.count() - offset,
    } });
}

fn rewritten(
    emitter: *Emitter,
    bounds: struct { close: u32, from: u32, position: u32, to: u32 },
    tabbed: bool,
) error{Overflow}!void {
    assert(bounds.from <= bounds.to);
    assert(bounds.position <= bounds.close);
    assert(bounds.close < emitter.count);

    const width = emitter.options.indent_width;
    var at = bounds.from;
    var held = bounds.position;
    var scopes = Scopes.empty;

    while (at < bounds.to) {
        const scoped: RewriteAt = .{ .at = at, .close = bounds.close, .held = held };
        held = rewritten_scoped(emitter, scoped, &scopes);

        if (try rewritten_token(
            emitter,
            .{ .at = at, .close = bounds.close, .held = held, .position = bounds.position },
            &scopes,
        )) {
            at = emitter.tokens[held].end();

            continue;
        }

        const step: RewriteAt = .{ .at = at, .close = bounds.close, .held = held };
        const inside = rewritten_inside(emitter, step, &scopes);

        at = try indented(
            emitter,
            emitter.source,
            .{ .at = at, .to = bounds.to, .width = width },
            tabbed and !inside,
        );
    }
}

fn rewritten_scoped(emitter: *const Emitter, bounds: RewriteAt, scopes: *Scopes) u32 {
    assert(bounds.held <= emitter.count);
    assert(bounds.close < emitter.count);

    var scan = bounds.held;

    while (scan <= bounds.close) {
        if (emitter.tokens[scan].end() > bounds.at) break;

        const token = emitter.tokens[scan];
        const quoted = token.kind == .string and walk.eql(token.text(emitter.source), "`");
        const opens = token.kind == .block_start or walk.substituting(emitter.source, token);

        if (quoted) {
            if (scopes.templated()) {
                scopes.close();
            } else {
                scopes.open(true);
            }
        } else if (opens) {
            scopes.open(false);
        } else if (token.kind == .block_end) {
            scopes.close();
        } else {}

        scan += 1;
    }

    assert(scan <= emitter.count);

    return scan;
}

fn rewritten_token(
    emitter: *Emitter,
    bounds: struct { at: u32, close: u32, held: u32, position: u32 },
    scopes: *const Scopes,
) error{Overflow}!bool {
    assert(bounds.position <= bounds.held);
    assert(bounds.close < emitter.count);

    if (bounds.held > bounds.close) return false;
    if (emitter.tokens[bounds.held].offset != bounds.at) return false;

    if (emit.requoting(emitter, bounds.held)) |wanted| {
        if (requotes(emitter, .{ .held = bounds.held, .position = bounds.position }, scopes)) {
            const spelling, const quote = wanted;

            try emitter.arena.push_byte(quote);
            try requoted(emitter.arena, spelling, quote);
            try emitter.arena.push_byte(quote);

            return true;
        }
    }

    if (scopes.valued()) {
        if (list.arrowed(emitter, bounds.held)) {
            const spelled = emitter.tokens[bounds.held].text(emitter.source);

            try emitter.arena.push("(");
            try emitter.arena.push(spelled);
            try emitter.arena.push(")");

            return true;
        }
    }

    return false;
}

fn rewritten_inside(emitter: *const Emitter, bounds: RewriteAt, scopes: *const Scopes) bool {
    assert(bounds.close < emitter.count);
    assert(scopes.depth <= brace.nest_depth_max);

    if (bounds.held > bounds.close) return false;

    const token = emitter.tokens[bounds.held];
    if (token.offset >= bounds.at) return false;

    const quotable = token.kind == .comment or token.kind == .string;
    if (!quotable) return false;
    if (scopes.depth > 0) return true;

    const spelled = token.text(emitter.source);
    const quoted = std.mem.startsWith(u8, spelled, "\"") or std.mem.startsWith(u8, spelled, "'");

    return quoted;
}

pub fn shifting(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (shift_width(emitter, position) >= 2) return true;

    const paired = shifted_pair(
        emitter,
        .{ .position = position, .previous = position -% 1 },
    );

    return paired and emitter.brackets.angles_at(position) == 0;
}

fn shift_width(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    if (!walk.eql(emitter.tokens[position].text(emitter.source), ">")) return 0;
    if (emitter.brackets.angles_at(position) > 0) return 0;
    if (shifted_pair(emitter, .{ .position = position, .previous = position -% 1 })) return 0;

    var found: u32 = 1;
    var scan = position;

    while (found < shift_width_max) {
        const ahead = emit.ahead_of(emitter, scan) orelse break;
        const held = emitter.tokens[ahead];
        if (!walk.eql(held.text(emitter.source), ">")) break;
        if (emitter.tokens[scan].end() != held.offset) break;

        found += 1;
        scan = ahead;
    }

    assert(found <= shift_width_max);

    return found;
}

pub fn shift_tailed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const ahead = emit.ahead_of(emitter, position) orelse return false;

    assert(ahead > position);

    return shifted_pair(emitter, .{ .position = ahead, .previous = position });
}

pub fn shifted_pair(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);

    if (step.previous >= emitter.count) return false;
    if (step.previous >= step.position) return false;
    if (!walk.eql(emitter.tokens[step.previous].text(emitter.source), ">")) return false;
    if (!walk.eql(emitter.tokens[step.position].text(emitter.source), ">")) return false;

    assert(step.previous < step.position);

    return emitter.tokens[step.previous].end() == emitter.tokens[step.position].offset;
}

pub fn spread_arrows(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.hug_lasts) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (spread_arrows_typed(emitter, open)) return false;
    if (!arrow_opens(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const items = spread_items(emitter, .{ .close = close, .open = open });

    if (!call.spread_arrowed(emitter, close)) return false;
    if (items > 1) return true;
    if (!emitter.policy.hug_soles) return false;
    if (items != 1) return false;
    if (!spread_arrows_sole(emitter, .{ .close = close, .open = open })) return false;
    return !spread_hugs(emitter, .{ .close = close, .open = open });
}

fn spread_arrows_typed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const held = emitter.brackets.code_before(open) orelse return false;
    if (!emitter.tokens[held].is_punctuation(.colon)) return false;

    const before = emitter.brackets.code_before(held) orelse return false;
    if (!emitter.tokens[before].is_punctuation(.paren_close)) return false;
    return emit.roled(emitter, open, brace.role_type);
}

fn spread_arrows_sole(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (spread_typing(emitter, pair)) return true;
    if (call.arrow_returns(emitter, pair.close)) return true;
    if (unite.arrow_valued(emitter, pair.open)) return true;
    return unite.arrow_parameter_argued(emitter, pair.open);
}

fn arrow_opens(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, open) orelse return true;
    const token = emitter.tokens[held];

    assert(held < open);

    if (token.kind == .identifier) return false;
    if (token.kind != .keyword) return true;
    return words_contain(arrow_heads, token.text(emitter.source));
}

fn spread_typing(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const head = spread_within(emitter, pair) orelse return false;
    const held = emit.ahead_of(emitter, head) orelse return false;

    return held < pair.close;
}

pub fn spread_casted(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    const word = emit.ahead_of(emitter, pair.close) orelse return false;
    if (!link.casts_at(emitter, word)) return false;

    const head = emit.ahead_of(emitter, pair.open) orelse return false;
    if (words_contain(hugged_heads, emitter.tokens[head].text(emitter.source))) return true;

    if (emitter.tokens[head].is_punctuation(.paren_open)) {
        const held = join.closing_of(emitter, head) orelse return false;
        return held < pair.close and call.spread_arrowed(emitter, held);
    }

    return call.spread_arrowed(emitter, head);
}

fn spread_hugs(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (pair.open + 1 < pair.close) {
        if (list.parameter_commented(
            emitter,
            .{ .from = pair.open + 1, .to = pair.close - 1 },
        )) return false;
    }

    const head = spread_within(emitter, pair) orelse return false;
    const kind = emitter.tokens[head].kind;
    if (kind == .block_start) return !list.pattern_defaulted(emitter, pair.open);
    if (kind.eql(.{ .punctuation = .bracket_open })) return true;
    if (kind != .identifier) return false;

    var scan = emit.ahead_of(emitter, head) orelse return false;

    if (walk.eql(emitter.tokens[scan].text(emitter.source), "?")) {
        if (emit.ahead_of(emitter, scan)) |held| scan = held;
    }

    if (!emitter.tokens[scan].is_punctuation(.colon)) return false;

    const typed = emit.ahead_of(emitter, scan) orelse return false;
    if (emitter.tokens[typed].kind != .block_start) return false;
    if (list.mapped_name(emitter, typed) != null) return false;

    const end = join.closing_of(emitter, typed) orelse return false;
    const after = emit.ahead_of(emitter, end) orelse return false;

    return after == pair.close;
}

pub fn wrapped_paren(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.return_parens) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const held = emit.back_of(emitter, open) orelse return false;
    return words_contain(wrapped_words, emitter.tokens[held].text(emitter.source));
}

fn spread_break(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const next = emit.ahead_of(emitter, position) orelse return false;
    return body.parted_by(
        emitter,
        .{ .from = emitter.tokens[position].end(), .to = emitter.tokens[next].offset },
    ) > 0;
}

pub fn spread_breaks(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.count);

    var scan = bounds.from;

    while (scan < bounds.to) {
        const end = tmpl.template_body(emitter, scan) orelse jsx_body(emitter, scan);

        if (end) |held| {
            scan = held + 1;

            continue;
        }

        if (body.parts(emitter, scan)) return true;

        scan += 1;
    }

    return false;
}

pub fn hardened(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.count);

    if (spread_breaks(emitter, bounds)) return true;

    for (bounds.from..bounds.to) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .block_start) continue;
        if (call.brace_hardened(emitter, scan)) return true;
    }

    return false;
}

fn spread_edge(emitter: *const Emitter, at: struct { depth: u32, open: u32, position: u32 }) bool {
    assert(at.position < emitter.count);
    assert(at.open <= at.position);

    if (at.position == at.open) return true;
    if (at.depth != 0) return false;

    const token = emitter.tokens[at.position];
    const edged = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
    if (!edged) return false;
    return emitter.brackets.angles_at(at.position) == 0;
}

pub fn spread_forced(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.hug_lasts) return false;
    if (!sole.listed(emitter, pair.close)) return false;
    if (list.headed_loop(emitter, pair.open)) return false;

    if (emitter.tokens[pair.open].is_punctuation(.bracket_open)) {
        var heads: [argument_head_max]u32 = @splat(0);
        const found = spread_heads(emitter, pair, &heads);
        if (found <= 1) return false;
        return spread_breaks(emitter, .{ .from = pair.open + 1, .to = pair.close });
    }

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;

    var heads: [argument_head_max]u32 = @splat(0);
    const count = spread_heads(emitter, pair, &heads);
    if (count == 0) return false;
    if (spread_hooked(emitter, &heads, .{ .close = pair.close, .count = count })) return false;

    const last = heads[count - 1];
    const from, const to = spread_forced_span(
        emitter,
        &heads,
        .{ .close = pair.close, .count = count, .last = last, .open = pair.open },
    );

    return spread_breaks(emitter, .{ .from = from, .to = to });
}

fn spread_forced_span(
    emitter: *const Emitter,
    heads: *const SpreadHeads,
    bounds: struct { close: u32, count: u32, last: u32, open: u32 },
) struct { u32, u32 } {
    assert(bounds.count > 0);
    assert(bounds.open < bounds.close);
    assert(bounds.last < emitter.count);
    assert(heads[bounds.count - 1] == bounds.last);

    const hugged_last = spread_hugged(emitter, .{ .close = bounds.close, .head = bounds.last });
    if (hugged_last) return .{ bounds.open + 1, bounds.last };

    if (bounds.count == 2) {
        const hugged_first = spread_hugged(emitter, .{ .close = bounds.close, .head = heads[0] });
        if (hugged_first) return .{ heads[1], bounds.close };
    }

    return .{ bounds.open + 1, bounds.close };
}

pub fn spread_heads(emitter: *const Emitter, pair: core.Pair, heads: *[argument_head_max]u32) u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var found: u32 = 0;
    var depth: u32 = 0;
    var scan = pair.open;

    while (scan < pair.close) {
        const end = tmpl.template_body(emitter, scan) orelse jsx_body(emitter, scan);

        if (end) |held| {
            scan = held + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        const comma = depth == 0 and emitter.tokens[scan].is_punctuation(.comma) and
            emitter.brackets.angles_at(scan) == 0;

        const nested = scan > pair.open and walk.is_open(kind);
        const heads_one = scan == pair.open or comma;

        if (heads_one) {
            const held = emit.ahead_of(emitter, scan) orelse break;
            if (held >= pair.close) break;
            if (found == argument_head_max) return 0;

            heads[found] = held;
            found += 1;
        } else if (nested) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else {}

        scan += 1;
    }

    assert(found <= argument_head_max);

    return found;
}

fn spread_hooked(
    emitter: *const Emitter,
    heads: *const SpreadHeads,
    bounds: struct { close: u32, count: u32 },
) bool {
    assert(bounds.close < emitter.count);
    assert(bounds.count <= argument_head_max);

    const ranged = bounds.count == 2 or bounds.count == 3;
    if (!ranged) return false;

    const at = bounds.count - 2;
    const held = heads[at];

    if (!emitter.tokens[heads[bounds.count - 1]].is_punctuation(.bracket_open)) return false;
    if (!emitter.tokens[held].is_punctuation(.paren_open)) return false;

    const after = emit.ahead_of(emitter, held) orelse return false;
    if (!emitter.tokens[after].is_punctuation(.paren_close)) return false;
    return spread_hugged(emitter, .{ .close = bounds.close, .head = held });
}

pub fn spread_hugged(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) bool {
    assert(bounds.head < bounds.close);
    assert(bounds.close < emitter.count);

    if (curry.arrow_chain_body(emitter, .{ .close = bounds.close, .head = bounds.head }) != null) {
        return curry.arrow_chain_hugged(
            emitter,
            .{ .close = bounds.close, .head = bounds.head },
        ) != null;
    }

    const token = emitter.tokens[bounds.head];
    const braced = token.kind == .block_start or token.is_punctuation(.bracket_open);
    if (braced) return join.closing_of(emitter, bounds.head) != emit.ahead_of(emitter, bounds.head);
    if (words_contain(hugged_heads, token.text(emitter.source))) return true;

    if (token.is_punctuation(.paren_open)) {
        const held = join.closing_of(emitter, bounds.head) orelse return false;
        if (held >= bounds.close) return false;
        if (call.spread_arrowed(emitter, held)) return true;
        return spread_casted(emitter, .{ .close = held, .open = bounds.head });
    }

    if (token.kind != .identifier) return false;
    if (call.spread_arrowed(emitter, bounds.head)) return true;
    return spread_typed(emitter, .{ .close = bounds.close, .head = bounds.head });
}

pub fn spread_listed(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.list_spreads) return false;
    if (emitter.depth == 0) return false;
    if (list.assign_owed(emitter)) return false;

    const frame = line.frame(emitter);
    if (!frame.parted) return false;
    if (bind.sequence_spread(emitter, frame.open)) return false;

    const commented = emitter.tokens[step.position].kind == .comment and
        !spread_break(emitter, step.previous);

    if (commented) return false;
    if (step.previous == frame.open) return true;
    if (step.position == frame.close) return true;
    return spread_edge(emitter, .{ .depth = 0, .open = frame.open, .position = step.previous });
}

pub fn type_opened(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!type_framed(emitter, pair.open)) return false;

    const first = emit.ahead_of(emitter, pair.open) orelse return false;
    if (first == pair.close) return false;
    return spread_break(emitter, pair.open);
}

pub fn spread_source(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.policy.list_spreads) return false;
    if (pair.close <= pair.open) return false;
    if (body.bodied_brace(emitter, pair.open)) return false;
    if (bind.destructures(emitter, pair.open)) return false;

    if (emitter.policy.chain_simples) {
        if (grouping_paren(emitter, pair)) return false;

        if (emitter.tokens[pair.open].is_punctuation(.bracket_open)) {
            if (emit.roled(emitter, pair.open, brace.role_type)) {
                if (!returns.return_held(emitter, pair)) return false;
                if (returns.return_tupled(emitter, pair.open)) return false;
            }
        }

        if (type_framed(emitter, pair.open)) return type_opened(emitter, pair);
    }

    if (unite.union_parenthesized(emitter, pair.open)) return false;
    if (join.paren_literal(emitter, pair)) return false;

    var depth: u32 = 0;
    var scan = pair.open;

    while (scan < pair.close) {
        const end = tmpl.template_body(emitter, scan) orelse jsx_body(emitter, scan);

        if (end) |held| {
            scan = held + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const nested = scan > pair.open and walk.is_open(kind);

        if (nested) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else {}

        const trailing = if (emit.ahead_of(emitter, scan)) |held| held == pair.close else false;
        const edged = !trailing and
            spread_edge(emitter, .{ .depth = depth, .open = pair.open, .position = scan });
        const breaks = edged and spread_break(emitter, scan);
        if (breaks) return true;

        scan += 1;
    }

    return false;
}

fn spread_typed(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) bool {
    assert(bounds.head < bounds.close);
    assert(emitter.tokens[bounds.head].kind == .identifier);

    const after = emit.ahead_of(emitter, bounds.head) orelse return false;
    if (!emitter.tokens[after].is_punctuation(.colon)) return false;

    const held = emit.ahead_of(emitter, after) orelse return false;
    if (emitter.tokens[held].kind != .block_start) return false;

    const shut = join.closing_of(emitter, held) orelse return false;
    const next = emit.ahead_of(emitter, shut) orelse return false;
    if (next == bounds.close) return true;
    return emitter.tokens[next].is_punctuation(.comma) and
        emit.ahead_of(emitter, next) == bounds.close;
}

pub fn statement_wrap(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);

    if (!emitter.policy.binary_lines) return null;
    if (statement_wrapped(emitter, position)) return null;

    const kind = emitter.tokens[position].kind;
    if (kind == .comment) return null;

    if (kind == .keyword) {
        const unary = emitter.policy.chain_simples and
            line.word_is(emitter, position, statement_unaries);

        const operand = line.word_is(emitter, position, emitter.policy.operand_words) or unary;
        if (!operand) return null;
    }

    if (emitter.depth > 0) {
        if (edge.member_bodied(emitter, run_frame(emitter, position).open)) return null;
    }

    const sequenced = statement_runs(emitter, position) orelse return null;

    const end = statement_stop(emitter, position) orelse blk: {
        if (!sequenced) return null;

        break :blk run_frame(emitter, position).close;
    };

    const stop = emit.back_of(emitter, end) orelse return null;
    if (stop <= position) return null;
    if (wrap.statement_assigns(emitter, .{ .head = position, .stop = stop })) return null;

    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const ranked = operand_ranked(emitter, .{ .head = position, .stop = stop }, &ranks) orelse
        return null;

    assert(ranked <= binary_operator_max);

    if (ranked == 0) return null;
    if (spread_breaks(emitter, .{ .from = position, .to = end })) return .{ stop, .argued };
    if (wrap.statement_expanded(
        emitter,
        .{ .head = position, .stop = stop },
    )) return .{ stop, .argued };
    if (statement_wide(emitter, .{ .end = end, .position = position })) return .{ stop, .argued };
    return null;
}

fn tagged(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    if (!walk.eql(emitter.tokens[step.position].text(emitter.source), "`")) return false;
    if (!walk.ends_operand(emitter.tokens[step.previous].kind)) return false;
    return tmpl.template_body(emitter, step.position) != null;
}

fn tight_blank(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    const held = emitter.tokens[step.previous];
    const text = emitter.tokens[step.position].text(emitter.source);
    const unary = walk.eql(text, "!") and !held.ends_a_value();
    if (unary) return true;
    return comment.header_semi_gap(emitter, step);
}

pub fn type_closed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);

    const open = emitter.brackets.open_of(close) orelse return false;

    assert(open < close);

    return type_framed(emitter, open);
}

pub fn type_framed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (emitter.tokens[open].kind != .block_start) return false;
    return emit.roled(emitter, open, brace.role_type);
}

pub fn typed_brace(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);

    if (emitter.policy.type_words.len == 0) return false;
    if (emitter.tokens[close].kind != .block_end) return false;

    const open = emitter.brackets.open_of(close) orelse return false;

    assert(open < close);

    return typed_open(emitter, open);
}

pub fn typed_open(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.policy.type_words.len == 0) return false;
    if (emitter.tokens[open].kind != .block_start) return false;
    if (body.bodied_brace(emitter, open)) return false;

    if (emit.back_of(emitter, open)) |held| {
        if (line.group_word(emitter, held)) return true;
    }

    return typed_members(emitter, open);
}

pub fn union_bodied(emitter: *const Emitter, curly: u32) ?u32 {
    assert(curly < emitter.count);
    assert(emitter.line_first < emitter.count);

    if (!emitter.policy.union_parts) return null;
    if (emitter.tokens[curly].kind != .block_start) return null;

    const barred = walk.eql(emitter.tokens[emitter.line_first].text(emitter.source), "|");

    if (!barred) {
        if (!union_object_closed(emitter, emitter.line_first)) return null;
    }

    const before = emit.back_of(emitter, curly) orelse return null;
    if (walk.eql(emitter.tokens[before].text(emitter.source), "|")) return null;

    const opened = union_open(emitter, curly) orelse return null;
    var open = opened;

    if (predicate_returned(emitter, opened)) {
        open = predicate_colon_of(emitter, opened) orelse return null;
    }

    const colon = union_arrow_colon(emitter, open) orelse return null;
    const arrowed = colon != open;

    open = colon;

    if (!emitter.tokens[open].kind.eql(.{ .punctuation = .colon })) return null;

    const ahead = emit.back_of(emitter, open) orelse return null;
    if (!emitter.tokens[ahead].is_punctuation(.paren_close)) return null;

    if (!arrowed) {
        const walked = list.signature_walked(emitter, curly) orelse return null;
        if (ahead != walked[1]) return null;
    }

    const paren = unite.union_return_paren(emitter, open);
    const opens = line_opened(emitter, paren orelse open) orelse return null;
    if (opens >= emitter.line_first) return null;
    return line.level_at(emitter, opens);
}

fn union_arrow_colon(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = position;

    for (0..core.type_scan_max) |_| {
        if (!walk.eql(emitter.tokens[scan].text(emitter.source), "=>")) return scan;

        const close = emitter.brackets.code_before(scan) orelse return null;
        if (!emitter.tokens[close].is_punctuation(.paren_close)) return null;

        const open = emitter.brackets.open_of(close) orelse return null;
        scan = emitter.brackets.code_before(open) orelse return null;
    }

    return null;
}

fn union_object_closed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[close].kind != .block_end) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    const held = emit.back_of(emitter, open) orelse return false;

    return walk.eql(emitter.tokens[held].text(emitter.source), "|");
}

fn union_closed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.tokens[position].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(position) orelse return false;
    if (!union_paren(emitter, open)) return false;

    const head = line.coding(emitter, open) orelse return false;
    const held = union_of(emitter, head) orelse return false;

    assert(held.open < emitter.count);
    assert(head < emitter.count);

    if (held.open != open) return false;
    return union_wide(emitter, &held);
}

pub fn union_frame(emitter: *const Emitter, open: u32) Frame {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var depth = emitter.depth;

    while (depth > 0) : (depth -= 1) {
        const held = emitter.nest[depth - 1];
        if (held.open < open) return held;
    }

    return Frame.empty;
}

pub fn union_framed(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (union_itemed(frame.kind)) return true;
    return union_membered(emitter, &frame);
}

fn union_itemed(kind: Token.Kind) bool {
    if (kind == .comment) return false;

    const result = switch (kind) {
        .punctuation => |punctuation| punctuation == .paren_open or punctuation == .bracket_open,
        .block_end, .block_start, .comment, .identifier, .keyword, .newline, .number => false,
        .string => false,
    };

    if (result) assert(walk.is_open(kind));
    if (result) assert(kind != .block_start);

    return result;
}

pub fn union_membered(emitter: *const Emitter, frame: *const Frame) bool {
    assert(frame.open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (frame.kind != .block_start) return false;
    if (frame.spread == null) return false;
    if (!body.bodied_brace(emitter, frame.open)) return true;
    return type_framed(emitter, frame.open);
}

pub inline fn union_of(emitter: *const Emitter, position: u32) ?Union {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.union_parts) return null;
    if (emitter.policy.type_words.len == 0) return null;
    if (unite.union_group_holds(emitter, position)) return null;

    const open = union_open(emitter, position) orelse return null;
    if (!union_admitted(emitter, open)) return null;

    const held, const hugs = union_of_bars(emitter, open) orelse return null;
    if (hugs) return null;
    return held;
}

pub fn union_hugged(emitter: *const Emitter, open: u32) ?Union {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.union_parts) return null;
    if (!union_typed(emitter, open)) return null;

    const held, const hugs = union_of_bars(emitter, open) orelse return null;
    if (!hugs) return null;
    return held;
}

fn union_admitted(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.policy.union_parts);

    const casted = line.group_word(emitter, open);

    if (casted) {
        if (line.word_is(emitter, open, cast_words)) return false;
    }

    const membered = union_of_membered(emitter, open);
    const angled = unite.union_listed(emitter, open);
    const owed = union_of_owed(emitter, .{
        .angled = angled,
        .casted = casted,
        .membered = membered,
        .open = open,
    });

    if (owed) return false;

    if (tern.ternary_wrapped(emitter)) {
        if (casted) return false;
        if (unite.union_owed_parameter(emitter, open)) return false;

        if (angled) {
            if (unite.angle_active(emitter, open)) return false;
        }
    }

    if (angled) {
        if (!casted) {
            if (emitter.assigns > 0) return false;
        }
    }

    if (membered) {
        if (unite.union_arrowed(emitter, open)) return false;
    }

    if (!union_typed(emitter, open)) return false;
    if (!union_seated(emitter, open)) return false;
    if (union_inline(emitter, open)) return false;
    return !tern.return_colon(emitter, union_anchor(emitter, open));
}

fn union_of_membered(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth > 0) {
        const top = line.frame(emitter);
        if (union_membered(emitter, &top)) return true;
    }

    return unite.union_tupled(emitter, open);
}

fn index_framed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const held = union_frame(emitter, open).open;
    return emit.mark_of(emitter, held) & brace.mark_indexed != 0;
}

fn union_of_owed(
    emitter: *const Emitter,
    flags: struct { angled: bool, casted: bool, membered: bool, open: u32 },
) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (flags.casted) return false;
    if (flags.membered) return false;
    if (flags.angled) return false;
    if (index_framed(emitter, flags.open)) return false;
    if (!list.assign_owed(emitter)) return false;
    if (unite.union_owed_parameter(emitter, flags.open)) return false;
    return !owed_bodied(emitter);
}

fn union_of_bars(emitter: *const Emitter, open: u32) ?struct { Union, bool } {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const coded = line.coding(emitter, open) orelse return null;
    const leading = walk.eql(emitter.tokens[coded].text(emitter.source), "|");
    var head = coded;
    if (leading) head = line.coding(emitter, coded) orelse return null;
    if (unite.union_paren_grouping(emitter, head) != null) return null;

    const annotated = union_of_annotated(emitter, open);
    const found = union_bars(emitter, head, annotated) orelse return null;
    if (unite.union_casted(emitter, .{ .bar = found.first, .head = head })) return null;

    const hugs = unite.union_hugs(emitter, .{ .head = head, .stop = found.stop });

    var held: Union = .{
        .first = found.first,
        .head = head,
        .lead = null,
        .open = open,
        .stop = found.stop,
    };

    const measured = found.braced and !hugs;

    if (measured) {
        if (!unite.union_fits(emitter, &held)) return null;
    }

    if (leading) held.lead = coded;
    return .{ held, hugs };
}

pub fn union_of_annotated(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emit.back_of(emitter, open)) |held| {
        if (emitter.tokens[held].kind.eql(.{ .punctuation = .paren_close })) return true;
    }

    return predicate_returned(emitter, open);
}

fn owed_bodied(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.assigns > 0) return false;
    if (emitter.owed == 0) return false;

    const depth = emitter.dedents[emitter.owed - 1].depth;
    if (depth >= emitter.depth) return false;

    for (emitter.nest[depth..emitter.depth]) |frame| {
        if (frame.kind == .block_start) {
            if (frame.bodied) return true;
        }
    }

    return false;
}

fn union_inline(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const head = line_opened(emitter, open) orelse open;
    var depth = emitter.depth;

    while (depth > 0) : (depth -= 1) {
        const frame = emitter.nest[depth - 1];

        if (frame.kind == .block_start) {
            if (frame.open < open) {
                if (union_membered(emitter, &frame)) return false;
                return frame.open >= head;
            }
        }
    }

    return false;
}

fn union_seated(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var depth = emitter.depth;

    while (depth > 0) {
        depth -= 1;

        const frame = emitter.nest[depth];
        if (frame.open >= open) continue;
        if (union_membered(emitter, &frame)) break;

        switch (union_seated_frame(emitter, &frame, open)) {
            .broke => break,
            .passed => {},
            .refused => return false,
        }
    }

    return true;
}

fn union_seated_frame(emitter: *const Emitter, frame: *const Frame, open: u32) SeatedStep {
    assert(frame.open < open);
    assert(open < emitter.count);

    const angles = emitter.brackets.angles_at(frame.open);
    const block = frame.kind == .block_start;
    if (emit.mark_of(emitter, frame.open) & brace.mark_inline != 0) return .passed;

    if (block) {
        if (frame.spread == null) {
            if (angles == 0) return .broke;
        }
    }

    if (union_itemed(frame.kind)) {
        if (frame.kind.eql(.{ .punctuation = .paren_open })) {
            if (angles == 0) {
                const parameterized = spread_arrows(emitter, frame.open) or
                    list.signature_paren(emitter, frame.open);
                if (parameterized) return .broke;
            }
        }

        if (frame.spread != null) {
            if (angles == 0) return .passed;
            if (frame.kind.eql(.{ .punctuation = .bracket_open })) return .passed;
            if (union_seated_arrow(emitter, frame.open)) return .passed;
        }
    }

    if (frame.kind.eql(.{ .punctuation = .paren_open })) {
        if (union_seated_returns(emitter, .{ .open = open, .paren = frame.open })) return .passed;
        if (unite.setter_led(emitter, open)) return .passed;
    }

    if (!block) return .refused;
    if (frame.spread != null) return .refused;
    if (angles > 0) return .refused;
    return .passed;
}

fn union_seated_arrow(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (!emit.roled(emitter, open, brace.role_type)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const arrow = emitter.brackets.code_after(close) orelse return false;
    return line.word_is(emitter, arrow, &.{"=>"});
}

fn union_seated_returns(emitter: *const Emitter, bounds: struct { open: u32, paren: u32 }) bool {
    assert(bounds.paren < bounds.open);
    assert(bounds.open < emitter.count);

    const close = join.closing_of(emitter, bounds.paren) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;

    return after == bounds.open;
}

fn paren_argued(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    if (!emitter.policy.chain_simples) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const ampersand = emit.back_of(emitter, open) orelse return false;
    if (!line.word_is(emitter, ampersand, ampersand_words)) return false;
    return paren_intersected(emitter, .{ .close = close, .open = open });
}

pub fn union_paren(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (emitter.brackets.angles_at(open) > 0) return paren_argued(emitter, open);
    if (paren_returned(emitter, open)) return false;

    if (paren_membered(emitter, open)) {
        if (emitter.depth > 0) {
            const held = union_frame(emitter, open);
            if (held.kind.eql(.{ .punctuation = .paren_open })) return false;
        }
    }

    const close = join.closing_of(emitter, open) orelse return false;
    if (paren_intersected(emitter, .{ .close = close, .open = open })) return true;
    if (unite.union_rested(emitter, open)) return true;

    const held = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[held].is_punctuation(.bracket_open)) return false;

    const found = emit.ahead_of(emitter, held) orelse return false;
    return join.closing_of(emitter, held) == found;
}

pub fn union_skipped(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);

    const open = emitter.brackets.open_of(close) orelse return null;

    assert(open < close);

    if (!walk.is_open(emitter.tokens[open].kind)) return null;
    if (emitter.brackets.substituted(.{ .from = open, .to = close })) return null;
    return open;
}

pub fn wrap_dropped(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.binary_lines) return false;

    const open = wrap_dropped_open(emitter, position) orelse return false;
    const word = emit.back_of(emitter, open) orelse return false;
    const pair = wrap_parens(emitter, word) orelse return false;
    const close = join.closing_of(emitter, open) orelse 0;

    assert(word < open);

    return pair[0] == open and pair[1] == close;
}

fn wrap_dropped_open(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (token.is_punctuation(.paren_open)) return position;
    if (token.is_punctuation(.paren_close)) return emitter.brackets.open_of(position);
    return null;
}

fn wrap_parens(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.binary_lines) return null;

    const open = emit.ahead_of(emitter, position) orelse return null;
    if (!wrapped_paren(emitter, open)) return null;

    const close = join.closing_of(emitter, open) orelse return null;

    assert(open < close);

    if (emit.ahead_of(emitter, close)) |held| {
        if (!emitter.tokens[held].is_punctuation(.semicolon)) return null;
    }

    if (call.binary_floor(
        emitter,
        .{ .close = close, .head = open },
    ) == call.binary_level_max) return null;
    return .{ open, close };
}

pub fn wrapping(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.return_parens) return null;
    if (emitter.line_first != position) return null;
    if (!words_contain(wrapped_words, emitter.tokens[position].text(emitter.source))) return null;
    if (list.member_worded(emitter, position)) return null;

    const head = emit.ahead_of(emitter, position) orelse return null;
    if (jsx.wrapped(emitter, head) != null) return null;

    const inner = wrapping_inner(emitter, .{ .head = head, .position = position });
    const from = inner orelse head;

    if (inner == null) {
        if (comment.chained(emitter, head)) |end| return end;
        if (wrapping_sequence_paren(emitter, head)) |end| {
            return wrapping_tailed(emitter, end) orelse end;
        }
    }

    const end, const operated = wrapping_end(emitter, from) orelse return null;

    if (!operated) return null;
    if (end == from) return null;
    return wrapping_tailed(emitter, end) orelse end;
}

fn wrapping_inner(emitter: *const Emitter, bounds: struct { head: u32, position: u32 }) ?u32 {
    assert(bounds.position < bounds.head);
    assert(bounds.head < emitter.count);

    const open, const close = wrap_parens(emitter, bounds.position) orelse return null;
    if (open != bounds.head) return null;

    const closing = join.closing_of(emitter, bounds.head) orelse return null;
    if (closing != close) return null;
    return emit.ahead_of(emitter, open);
}

fn wrapping_tailed(emitter: *const Emitter, end: u32) ?u32 {
    assert(end < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, end) orelse return null;
    const token = emitter.tokens[held];
    if (token.kind != .comment) return null;

    const stop = line.coding(emitter, end) orelse return held;
    if (emitter.tokens[stop].is_punctuation(.semicolon)) return emit.back_of(emitter, stop);
    if (!std.mem.startsWith(u8, token.text(emitter.source), "//")) return null;
    if (body.parts_at(emitter, .{ .position = held, .previous = end })) return null;
    return held;
}

fn wrapping_end(emitter: *const Emitter, head: u32) ?struct { u32, bool } {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const sequenced = wrapping_sequence(emitter, head);
    var depth: u32 = 0;
    var end = head;
    var operated = false;
    var scan = head;

    while (scan < emitter.count) {
        const element = jsx_body(emitter, scan);

        if (element != null) {
            if (scan <= head) return null;
        }

        if (tmpl.template_body(emitter, scan) orelse element) |stop| {
            assert(stop >= scan);

            end = stop;
            scan = stop + 1;

            continue;
        }

        const token = emitter.tokens[scan];
        const kind = token.kind;

        if (depth == 0) {
            if (wrapping_end_ternary(emitter, scan, sequenced)) return null;
        }

        const skipped = kind == .newline or token.length == 0 or kind == .comment;

        if (skipped) {
            scan += 1;

            continue;
        }

        if (walk.is_open(kind)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) break;

            depth -= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .semicolon })) break;
            if (wrapping_end_refused(emitter, scan, sequenced)) return null;

            if (wrapping_end_operates(emitter, scan)) operated = true;
        } else {}

        end = scan;
        scan += 1;
    }

    assert(end < emitter.count);

    return .{ end, operated };
}

fn wrapping_end_ternary(emitter: *const Emitter, scan: u32, sequenced: bool) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (sequenced) return false;
    if (!walk.eql(emitter.tokens[scan].text(emitter.source), "?")) return false;
    return !tern.optional(emitter, scan);
}

fn wrapping_end_refused(emitter: *const Emitter, scan: u32, sequenced: bool) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (sequenced) return false;
    return words_contain(wrapped_refused, emitter.tokens[scan].text(emitter.source));
}

fn wrapping_end_operates(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[scan].is_punctuation(.comma)) {
        if (emitter.brackets.angles_at(scan) == 0) return true;
    }

    return wrapping_operator(emitter, scan);
}

pub fn wrapping_sequence(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = head;

    while (scan < emitter.count) {
        const token = emitter.tokens[scan];
        const skipped = tmpl.template_body(emitter, scan) orelse jsx_body(emitter, scan);

        if (skipped) |stop| {
            assert(stop >= scan);

            scan = stop + 1;

            continue;
        }

        const opens = walk.is_open(token.kind) or token.kind == .block_start;
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.semicolon)) return false;

            if (token.is_punctuation(.comma)) {
                if (emitter.brackets.angles_at(scan) == 0) return true;
            }
        } else {}

        scan += 1;
    }

    return false;
}

pub fn assign_breaks(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.hug_lasts) return false;

    var depth: u32 = 0;
    var scan = position + 1;

    while (scan < emitter.count) {
        if (tmpl.template_body(emitter, scan) orelse jsx_body(emitter, scan)) |stop| {
            assert(stop >= scan);

            scan = stop + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (walk.is_open(token.kind)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (assign_breaks_stops(emitter, scan)) return false;
            if (wrapping_operator(emitter, scan)) return true;
        } else {}

        scan += 1;
    }

    return false;
}

fn assign_breaks_stops(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[scan].text(emitter.source);
    if (walk.eql(text, ",")) return true;
    if (walk.eql(text, ";")) return true;
    if (walk.eql(text, "=>")) return true;
    if (!walk.eql(text, "?")) return false;
    return !tern.optional(emitter, scan);
}

fn wrapping_operand(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);

    const token = emitter.tokens[held];

    switch (token.kind) {
        .identifier, .number, .string => return true,
        else => {},
    }

    if (walk.is_close(token.kind)) return true;
    if (token.kind == .block_end) return true;
    if (!emitter.policy.chain_simples) return false;
    return line.word_is(emitter, held, wrapping_words);
}

pub fn wrapping_operator(emitter: *const Emitter, spelled: u32) bool {
    assert(spelled < emitter.count);

    if (core.memo_flag(emitter, .wrapping_operator, spelled)) |answer| return answer;

    const held = wrapping_operator_scanned(emitter, spelled);

    core.memo_store_flag(emitter, .wrapping_operator, spelled, held);

    return held;
}

fn wrapping_operator_scanned(emitter: *const Emitter, spelled: u32) bool {
    assert(spelled < emitter.count);

    const position = comment.shift_head(emitter, spelled);

    assert(position < emitter.count);

    if (jsx.jsxing(emitter, position)) return false;
    if (!wrapping_spelled(emitter, position)) return false;

    const held = join.coded_before(emitter, position) orelse return false;
    if (link.casts_at(emitter, held)) return false;
    if (list.mapped_closed(emitter, held)) return false;

    if (wrapping_operand(emitter, held)) {
        if (!edge.statement_signed(emitter, .{ .held = held, .position = position })) return true;
    }

    return wrapping_suffixed(emitter, held);
}

pub fn wrapping_spelled(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emitter.tokens[position].kind == .string) return false;

    const text = emitter.tokens[position].text(emitter.source);
    if (words_contain(wrapped_operators, text)) return true;
    if (walk.eql(text, "**")) return emitter.policy.chain_simples;
    if (words_contain(emitter.policy.wrap_words, text)) return true;
    if (shift_width(emitter, position) >= 2) return true;
    if (comparing(emitter, position)) return true;
    if (!words_contain(bitwise_operators, text)) return false;
    if (emitter.brackets.angles_at(position) != 0) return false;
    if (bitwise_valued(emitter, position)) return true;
    return bitwise_untyped(emitter, position);
}

fn wrapping_suffixed(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);

    const text = emitter.tokens[held].text(emitter.source);
    const nonnull = emitter.policy.type_words.len > 0 and walk.eql(text, "!");
    const postfix = emitter.policy.chain_simples and words_contain(postfix_words, text);

    if (nonnull) {
        if (emit.back_of(emitter, held)) |found| {
            if (wrapping_operand(emitter, found)) return true;
        }
    }

    if (postfix) {
        if (emit.back_of(emitter, held)) |found| {
            if (wrapping_operand(emitter, found)) return true;
        }
    }

    return false;
}

pub fn union_returned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.union_parts) return false;
    if (!emitter.tokens[pair.open].kind.eql(.{ .punctuation = .paren_open })) return false;

    const colon = emit.ahead_of(emitter, pair.close) orelse return false;
    if (!emitter.tokens[colon].kind.eql(.{ .punctuation = .colon })) return false;

    const coded = line.coding(emitter, colon) orelse return false;

    if (list.signature_grouped(emitter, pair)) return false;

    const held = union_of(emitter, coded) orelse return false;
    if (held.open != colon) return false;
    return union_wide(emitter, &held);
}

pub fn spread_matrix(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.hug_lasts) return false;
    if (!emitter.tokens[pair.open].is_punctuation(.bracket_open)) return false;
    if (bind.binding(emitter, pair.open)) return false;
    if (bind.pattern_assigned(emitter, pair)) return false;

    var rows: u32 = 0;
    var held: ?Token.Kind = null;
    var scan = spread_coded(emitter, pair);

    while (scan) |head| {
        assert(head > pair.open);
        assert(head < pair.close);

        const kind = emitter.tokens[head].kind;
        const nested = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
        if (!nested) return false;

        if (held) |item| {
            if (!item.eql(kind)) return false;
        }

        const stop = join.closing_of(emitter, head) orelse return false;
        if (stop >= pair.close) return false;
        if (spread_items(emitter, .{ .close = stop, .open = head }) < 2) return false;

        held = kind;
        rows += 1;
        scan = spread_next(emitter, .{ .close = pair.close, .stop = stop });
    }

    return rows > 1;
}

fn spread_coded(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const held = line.coding(emitter, pair.open) orelse return null;
    if (held >= pair.close) return null;

    assert(held > pair.open);

    return held;
}

fn spread_within(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const held = emit.ahead_of(emitter, pair.open) orelse return null;
    if (held >= pair.close) return null;

    assert(held > pair.open);

    return held;
}

fn spread_next(emitter: *const Emitter, bounds: struct { close: u32, stop: u32 }) ?u32 {
    assert(bounds.stop < bounds.close);
    assert(bounds.close < emitter.count);

    const after = spread_coded(emitter, .{ .close = bounds.close, .open = bounds.stop }) orelse
        return null;
    if (!emitter.tokens[after].is_punctuation(.comma)) return null;
    return spread_coded(emitter, .{ .close = bounds.close, .open = after });
}

fn spread_items(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var items: u32 = 0;
    var depth: u32 = 0;
    var scan = pair.open + 1;
    var written = false;

    while (scan < pair.close) {
        const kind = emitter.tokens[scan].kind;
        const edged = depth == 0 and kind.eql(.{ .punctuation = .comma });

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (edged) {
            items += @intFromBool(written);
            written = false;
            scan += 1;

            continue;
        } else {}

        written = written or (emitter.tokens[scan].length > 0 and kind != .newline);
        scan += 1;
    }

    assert(scan >= pair.close);

    const spread = items + @intFromBool(written);

    assert(spread < pair.close - pair.open);

    return spread;
}

pub fn spread_rest(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const rests = words_contain(emitter.policy.prefix_words, "...") and
        emitter.tokens[close].is_punctuation(.paren_close);

    if (!rests) return false;

    const open = emitter.brackets.open_of(close) orelse return false;

    if (emitter.policy.rest_binds) {
        if (!bind.binding(emitter, open)) return false;
    }

    var depth: u32 = 0;
    var head: ?u32 = null;
    var scan = open + 1;

    while (scan < close) {
        const kind = emitter.tokens[scan].kind;

        const edged = depth == 0 and emitter.tokens[scan].is_punctuation(.comma) and
            emitter.brackets.angles_at(scan) == 0;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (edged) {
            head = emit.ahead_of(emitter, scan);
        } else {
            const unheaded = head == null and kind != .newline and emitter.tokens[scan].length > 0;

            if (unheaded) head = scan;
        }

        scan += 1;
    }

    const first = head orelse return false;
    const held = emit.code_onward(emitter, first) orelse return false;
    const bound = unite.decorated_word(emitter, held) orelse held;

    return walk.eql(emitter.tokens[bound].text(emitter.source), "...");
}

pub fn spread_held(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    var held: u32 = 0;

    for (emitter.nest[0..emitter.depth]) |frame| {
        if (frame.spread == null) continue;
        if (!frame.kind.eql(.{ .punctuation = .paren_open })) continue;
        if (frame.close <= frame.open) continue;

        const pair: core.Pair = .{ .close = frame.close, .open = frame.open };
        const last = link.argument_started_last(emitter, pair) orelse continue;

        held += @intFromBool(call.functioned(emitter, .{ .from = last, .to = frame.close }));
    }

    assert(held <= emitter.depth);

    return held;
}

pub fn chain_expanded(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_groups) return false;
    if (link.member_plain_cached(emitter, position)) return false;
    if (!link.chain_linked(emitter, position)) return false;

    const head = link.chain_start(emitter, position) orelse return false;
    const stop = link.chain_stop(emitter, head) orelse return false;

    if (!call.chain_composed(emitter, .{ .head = head, .stop = stop })) {
        if (!link.chain_suffixed(emitter, .{ .head = head, .stop = stop })) return false;
    }

    const summary = link.chain_groups(emitter, .{ .head = head, .stop = stop }, .{
        .target = position,
    });

    const merges = merge.chain_merges(
        emitter,
        .{ .groups = summary.count, .head = head },
        summary.first,
    );

    const cutoff: u32 = if (merges) 3 else 2;
    const from: u32 = @intFromBool(merges);

    if (summary.count < cutoff) {
        if (!link.chain_suffixed(emitter, .{ .head = head, .stop = stop })) return false;
    }

    if (summary.target_rank) |rank| return rank >= from;
    return false;
}

pub fn chain_calls(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const pair: core.Pair = .{ .close = extent.stop, .open = extent.head };
    if (core.memo_pair_count(emitter, .chain_calls, pair)) |held| return held;

    const calls = chain_calls_scan(emitter, extent);

    core.memo_store_pair_count(emitter, .chain_calls, pair, calls);

    return calls;
}

fn chain_calls_scan(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    var calls: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) {
        if (link.arguments_typed(emitter, scan)) |end| {
            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (walk.is_open(kind)) {
            calls += @intFromBool(kind.eql(.{ .punctuation = .paren_open }));
            scan = (join.closing_of(emitter, scan) orelse extent.stop) + 1;

            continue;
        }

        scan += 1;
    }

    assert(calls <= extent.stop - extent.head + 1);

    return calls;
}

fn chain_arrow_seated(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (chain_paren_wrapped(emitter, head) != null) return false;
    return chain_arrow_led(emitter, head);
}

fn chain_paren_wrapped(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!emitter.policy.chain_simples) return null;
    if (emitter.wraps_owed == 0) return null;

    const held = emitter.wrapped[emitter.wraps_owed - 1];
    if (held.wrap != .parens) return null;

    const led = link.chain_led(emitter, head);
    return if (emit.back_of(emitter, led) == held.start) led else null;
}

fn chain_arrow_led(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const seat = merge.paren_seat(emitter, head);
    const held = emitter.wrapped[chain_arrow_wrap(emitter, seat.depth)];

    const kinded = switch (held.wrap) {
        .bodied, .hugged => true,
        else => false,
    };

    if (!kinded) return false;
    if (head > held.close) return false;
    if (held.depth != seat.depth) return false;
    if (emit.back_of(emitter, link.chain_led(emitter, seat.start)) == held.start) return true;
    return sole.body_operand(emitter, .{ .arrow = held.start, .head = seat.start });
}

fn chain_arrow_wrap(emitter: *const Emitter, depth: u32) u32 {
    assert(depth <= emitter.depth);
    assert(emitter.wraps_owed > 0);

    var at = wrap.run_top(emitter);

    while (at > 0) : (at -= 1) {
        if (emitter.wrapped[at].depth <= depth) break;
    }

    assert(at < emitter.wraps_owed);

    return at;
}

fn chain_arrow_parted(emitter: *const Emitter, depth: u32) bool {
    assert(depth <= emitter.depth);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.wraps_owed == 0) return false;

    const held = emitter.wrapped[chain_arrow_wrap(emitter, depth)];
    if (held.wrap != .bodied) return false;
    if (held.depth == 0) return false;
    if (held.depth > emitter.depth) return false;

    const frame = emitter.nest[held.depth - 1];
    if (frame.open < emitter.line_first) return false;
    if (link.seated_frames_parted(emitter, held.depth - 1)) return false;
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    return list.calling(emitter, frame.open);
}

fn chain_head_widened(
    emitter: *const Emitter,
    bounds: struct { head: u32, headline: u32, stop: u32 },
) u32 {
    assert(bounds.head <= bounds.stop);
    assert(bounds.stop < emitter.count);
    assert(bounds.headline < std.math.maxInt(u32));

    return chain_widened(
        emitter,
        .{ .head = bounds.head, .stop = @min(bounds.headline, bounds.stop) },
    );
}

pub fn chain_widened(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(extent.head < emitter.count);

    var widened: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) {
        widened += 2 * @as(u32, @intFromBool(list.arrowed(emitter, scan)));
        scan += 1;
    }

    assert(scan > extent.stop);
    assert(widened <= 2 * (scan - extent.head));

    return widened;
}

pub fn binary_spread(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (emitter.tokens[step.position].length == 0) return false;
    if (shifted_pair(emitter, step)) return false;

    const head, const stop = binary_held(emitter, step.previous, true) orelse return false;
    const looked = emitter.depth > 0 and list.bracket_lookup(emitter, line.frame(emitter).open);

    if (looked) {
        if (binary_printed(emitter, step.previous, .{ .head = head, .stop = stop })) return false;
    }

    if (!binary_wide(emitter, .{ .head = head, .last = stop })) return false;
    return !hug.callee_flat(emitter, .{ .head = head, .stop = stop });
}

fn header_wide(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const end = call.valued_semicolon(emitter, position) orelse return true;
    if (forced.body(emitter, .{ .from = position, .to = end })) return true;
    return header_over(emitter, .{ .bound = 0, .end = end });
}

pub fn header_over(emitter: *const Emitter, bounds: struct { bound: u32, end: u32 }) bool {
    assert(bounds.end < emitter.count);
    assert(emitter.line_first <= emitter.count);

    const level = link.led_level(emitter);
    const columns = printed_columns(emitter, .{ .from = emitter.line_first, .to = bounds.end });
    const width = columns + clause.header_aligns(emitter);

    return (level -| bounds.bound) * emitter.options.indent_width +
        width > emitter.options.line_width;
}

fn binary_owed(emitter: *const Emitter, plain: bool) u32 {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(emitter.count == emitter.tokens.len);

    const inherited = if (plain) lead.led_owed(emitter) else 0;
    const returned = @max(wrap_levels(emitter), inherited) + lead.wide_wraps(emitter);

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn statement_bodied(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const opened = walk.is_open(emitter.tokens[position].kind);
    const lowered = opened and emitter.depth > 0;
    const depth = emitter.depth - @intFromBool(lowered);
    if (depth == 0) return true;
    return emitter.nest[depth - 1].bodied;
}

fn statement_runs(emitter: *const Emitter, position: u32) ?bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const first = statement_first(emitter, position);
    const coded = split.unsourced(emitter) and first;

    const prior = if (coded)
        comment.back(emitter, position)
    else
        emit.back_of(emitter, position);

    const before = prior orelse {
        if (first) return false;
        return null;
    };

    const held = emitter.tokens[before].kind;
    const frame = run_frame(emitter, position);
    const sequenced = statement_runs_sequenced(emitter, before, frame);

    if (!first) {
        const leading = sequenced and before == frame.open;
        if (leading) return true;
        if (statement_exported(emitter, position)) return false;
        return null;
    }

    const statement =
        statement_runs_statement(emitter, .{ .before = before, .position = position });
    const bodied = statement_bodied(emitter, position) and held.eql(.{ .punctuation = .comma });

    const claused = statement_bodied(emitter, position) and
        statement_runs_claused(emitter, before);

    if (statement) return sequenced;
    if (sequenced) return sequenced;
    if (bodied) return sequenced;
    if (claused) return sequenced;
    return null;
}

fn statement_first(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.line_first < emitter.count);

    if (position == emitter.line_first) return true;
    if (!split.unsourced(emitter)) return false;
    if (emitter.tokens[emitter.line_first].kind != .comment) return false;
    return line.coding(emitter, emitter.line_first) == position;
}

fn statement_runs_sequenced(emitter: *const Emitter, before: u32, frame: Frame) bool {
    assert(before < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (list.calling(emitter, frame.open)) return false;
    if (split.headed(emitter, frame.open)) return false;

    const listed = before == frame.open or emitter.tokens[before].is_punctuation(.comma);
    if (!listed) return false;
    return sequenced_frame(emitter, frame);
}

fn statement_runs_statement(
    emitter: *const Emitter,
    bounds: struct { before: u32, position: u32 },
) bool {
    assert(bounds.before < bounds.position);
    assert(bounds.position < emitter.count);

    if (!statement_bodied(emitter, bounds.position)) return false;

    const held = emitter.tokens[bounds.before].kind;
    if (held == .block_start) return true;
    if (held == .block_end) return true;
    if (held.eql(.{ .punctuation = .semicolon })) return true;
    if (!held.eql(.{ .punctuation = .colon })) return false;
    return split.armed(emitter, bounds.before);
}

fn statement_runs_claused(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[before].is_punctuation(.paren_close)) {
        if (emit.opened(emitter, before)) |open| {
            if (split.headed(emitter, open)) return true;
        }
    }

    if (!emitter.policy.chain_simples) return false;
    return line.word_is(emitter, before, clause_word_bodies);
}

fn statement_wide(emitter: *const Emitter, bounds: struct { end: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.end < emitter.count);

    const width = emitter.options.line_width;
    const indent = emitter.options.indent_width;
    const exported = statement_exported(emitter, bounds.position);
    const first = statement_first(emitter, bounds.position);
    const sequenced = !first and !exported;

    if (sequenced) {
        const from, const level, const led = bind.sequence_seated(emitter, bounds.position) orelse
            return false;

        const spreads = if (led) 0 else lead.spread_levels(emitter);
        return (level + spreads) * indent + printed_columns(
            emitter,
            .{ .from = from, .to = bounds.end },
        ) > width;
    }

    const level = wrap.header_led(emitter);
    const aligned = lead.ternary_align_columns(emitter);
    const from = if (sequenced) bounds.position else emitter.line_first;

    return level * indent + aligned + printed_columns(
        emitter,
        .{ .from = from, .to = bounds.end },
    ) > width;
}

fn statement_exported(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.line_first < emitter.count);

    if (position == emitter.line_first) return false;

    const word = join.coded_before(emitter, position) orelse return false;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "default")) return false;

    const exporting = join.coded_before(emitter, word) orelse return false;

    assert(exporting < word);

    if (exporting != emitter.line_first) return false;
    if (!walk.eql(emitter.tokens[exporting].text(emitter.source), "export")) return false;
    return statement_bodied(emitter, position);
}

fn statement_wrapped(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const opened = walk.is_open(emitter.tokens[position].kind);
    const lowered = opened and emitter.depth > 0;
    const depth = emitter.depth - @intFromBool(lowered);
    const sequenced = statement_wrapped_sequenced(emitter, position);

    for (emitter.wrapped[0..emitter.wraps_owed]) |held| {
        if (held.depth < depth) continue;

        if (sequenced) {
            const parenthesized = held.wrap == .parens and held.depth == depth;
            if (parenthesized) continue;
        }

        return true;
    }

    return false;
}

fn statement_wrapped_sequenced(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, position) orelse return false;
    return emitter.tokens[held].is_punctuation(.comma);
}

fn chain_branch(emitter: *const Emitter, leader: u32) struct { ?u32, bool } {
    assert(leader < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, leader) orelse return .{ null, false };
    const commented = emitter.tokens[before].kind == .comment;
    const candidate = if (commented) join.coded_before(emitter, leader) else before;
    const branch = chain_branch_seat(emitter, candidate) orelse return .{ null, false };

    const lined = commented and
        body.parts_at(emitter, .{ .position = leader, .previous = before });

    return .{ branch, lined };
}

fn chain_branch_seat(emitter: *const Emitter, candidate: ?u32) ?u32 {
    assert(emitter.count == emitter.tokens.len);
    if (candidate) |held| assert(held < emitter.count);

    const held = candidate orelse return null;

    assert(held < emitter.count);

    if (!branch_seat(emitter, held)) return null;
    if (!tern.ternary_parted(emitter, held)) return null;
    return held;
}

fn chain_paren_seat(emitter: *const Emitter, head: u32) ?struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const led = chain_paren_wrapped(emitter, head) orelse return null;
    const open = emitter.wrapped[emitter.wraps_owed - 1].start;

    const from, const level = if (chain_arrow_led(emitter, head))
        chain_arrow_seat(emitter, head)
    else
        chain_line_seat(emitter, open);

    assert(level < std.math.maxInt(u32));

    if (chain_paren_fits(emitter, open, .{ from, level })) return .{ from, level };
    return .{ led, level + 1 };
}

fn chain_paren_fits(emitter: *const Emitter, open: u32, seat: struct { u32, u32 }) bool {
    assert(open < emitter.count);
    assert(seat[0] <= open);

    const from, const level = seat;
    const close = join.closing_of(emitter, open) orelse return false;
    const last = emit.back_of(emitter, close) orelse return false;
    if (forced.within(emitter, .{ .from = open, .to = close })) return false;

    const width = printed_columns(emitter, .{ .from = from, .to = last }) +
        link.chain_rest(emitter, .{ .headline = last, .stop = last });

    return level * emitter.options.indent_width + width <= emitter.options.line_width;
}

fn chain_paren_framed(emitter: *const Emitter, depth: u32) bool {
    assert(depth < emitter.depth);
    assert(emitter.depth <= brace.nest_depth_max);

    const frame = emitter.nest[depth];
    if (frame.spread == null) return false;
    return frame.open >= emitter.line_first;
}

fn chain_framed_seat(
    emitter: *const Emitter,
    seat: struct { u32, u32 },
    outer: u32,
) struct { u32, u32 } {
    assert(outer <= emitter.depth);
    assert(seat[0] < emitter.count);

    var from, var level = seat;

    for (outer..emitter.depth) |depth| {
        level -|= @intFromBool(chain_paren_framed(emitter, @intCast(depth)));
    }

    for (outer..emitter.depth) |depth| {
        if (!chain_paren_framed(emitter, @intCast(depth))) continue;

        const open = emitter.nest[depth].open;
        if (chain_paren_fits(emitter, open, .{ from, level })) break;

        from = emit.ahead_of(emitter, open) orelse break;
        level += 1;
    }

    return .{ from, level };
}

fn chain_arrow_seat(emitter: *const Emitter, head: u32) struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const based = emitter.printed + link.seated_frames(emitter) +
        lead.spread_levels(emitter) + lead.chain_levels(emitter);
    const seat = merge.paren_seat(emitter, head);
    const led = link.chain_led(emitter, seat.start);
    const parted = led < head and chain_arrow_parted(emitter, seat.depth);
    const level = based + @max(emitter.owed, 1) + @intFromBool(parted);

    if (!emitter.policy.chain_simples) return .{ led, level };

    const found = chain_framed_seat(emitter, .{ led, level }, seat.depth);

    return .{ found[0], found[1] };
}

fn chain_enclosed(
    emitter: *const Emitter,
    bounds: struct { from: u32, head: u32, stop: u32 },
) bool {
    assert(bounds.from <= bounds.head);
    assert(bounds.stop < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (bounds.from == bounds.head) return false;

    const open = emit.back_of(emitter, bounds.from) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, open)) return false;
    if (split.headed(emitter, open)) return false;
    return join.closing_of(emitter, open) == emit.ahead_of(emitter, bounds.stop);
}

fn chain_line_seat(emitter: *const Emitter, head: u32) struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (lead.spread_seated(emitter, head)) |found| {
        if (chain_key_seat(
            emitter,
            .{ .from = found[0], .head = head, .level = found[1] },
        )) |seat| return seat;

        return link.chain_seat(emitter, .{ .from = found[0], .head = head, .level = found[1] });
    }

    if (lead.spread(emitter, head) == null) {
        if (wrap.branch_seated(emitter, head)) |found| return .{ found[0], found[1] };
    }

    const from, const level_at = lead.spread(emitter, head) orelse
        lead.spread_item(emitter, head) orelse
        join.line_lead(emitter, head) orelse
        .{ emitter.line_first, emitter.printed };

    const level = level_at + lead.spread_levels(emitter) + lead.chain_levels(emitter);
    const lined = chain_line_seat_lined(emitter, .{ .from = from, .head = head });
    const led = if (lined) @max(level, link.line_led(emitter, head) orelse level) else level;

    if (chain_key_seat(emitter, .{ .from = from, .head = head, .level = level })) |seat| {
        return seat;
    }

    return link.chain_seat(
        emitter,
        .{ .from = from, .head = head, .level = led -| chain_line_bound(emitter, from) },
    );
}

pub fn chain_keyed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!split.unsourced(emitter)) return false;
    if (!emit.is_dot(emitter, position)) return false;

    const head = link.chain_start(emitter, position) orelse return false;
    if (head <= emitter.line_first) return false;

    const colon = emit.back_of(emitter, head) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;
    if (!chain_key_property(emitter, colon)) return false;
    return chain_line_seat(emitter, head)[0] == head;
}

fn chain_key_property(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    if (bind.slight_key(emitter, colon)) return false;
    if (access.member_property(emitter, colon)) return true;

    const close = emit.back_of(emitter, colon) orelse return false;
    if (!emitter.tokens[close].is_punctuation(.bracket_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    const held = emit.back_of(emitter, open) orelse return false;
    const token = emitter.tokens[held];
    return token.kind == .block_start or token.is_punctuation(.comma);
}

fn chain_key_seat(
    emitter: *const Emitter,
    bounds: struct { from: u32, head: u32, level: u32 },
) ?struct { u32, u32 } {
    assert(bounds.head < emitter.count);
    assert(bounds.from < emitter.count);

    if (!split.unsourced(emitter)) return null;
    if (bounds.from >= bounds.head) return null;

    const colon = emit.back_of(emitter, bounds.head) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;
    if (!chain_key_property(emitter, colon)) return null;

    const name = emit.back_of(emitter, colon) orelse return null;
    const from = emitter.brackets.open_of(name) orelse name;
    const spread = lead.spread(emitter, bounds.head) orelse lead.spread_item(emitter, bounds.head);
    const level = if (spread) |seat| seat[1] else @min(bounds.level, emitter.printed);
    const room = emitter.options.line_width -| level * emitter.options.indent_width;
    if (!printed_over(emitter, .{ .from = from, .to = bounds.head }, room)) return null;
    return .{ bounds.head, level + 1 };
}

fn chain_line_bound(emitter: *const Emitter, from: u32) u32 {
    assert(from < emitter.count);
    assert(emitter.lined < core.line_level_max);

    const ring = emitter.bound_ring orelse return 0;
    const found = line.at(emitter, from) orelse return 0;
    if (ring.start != found.start) return 0;
    if (found.start - 1 != from) return 0;
    assert(found.level -| ring.level < std.math.maxInt(u32));

    return found.level -| ring.level;
}

fn chain_line_seat_lined(emitter: *const Emitter, bounds: struct { from: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.from <= emitter.count);

    const found = join.line_lead(emitter, bounds.head) orelse return false;
    return found[0] == bounds.from;
}

pub fn wrapped_around(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    for (emitter.wrapped[0..emitter.wraps_owed]) |held| {
        if (position <= held.start) continue;
        if (position > held.close) continue;
        return true;
    }

    return false;
}

pub fn wrapped_run(emitter: *const Emitter, position: u32) bool {
    assert(position <= emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    for (emitter.wrapped[0..emitter.wraps_owed]) |held| {
        if (held.wrap != .parens) continue;
        if (position <= held.start) continue;
        if (position > held.close) continue;
        if (emitter.depth <= held.depth) return true;
    }

    return false;
}

fn typed_members(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = join.closing_of(emitter, open) orelse return false;
    var depth: u32 = 0;
    var scan = open + 1;

    while (scan < close) {
        if (tmpl.template_body(emitter, scan) orelse jsx_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (walk.is_open(kind)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .semicolon })) return true;
        } else {}

        scan += 1;
    }

    return false;
}

fn operand_tailed(emitter: *const Emitter, bounds: struct { close: u32, operator: u32 }) bool {
    assert(bounds.close < emitter.count);
    assert(bounds.operator < emitter.count);

    _, const ended = binary_run(emitter, bounds.operator) orelse return false;

    if (ended <= bounds.operator) return false;

    const looser = call.operand_looser(emitter, .{ .operator = bounds.operator, .stop = ended });
    const stop = looser orelse ended;
    const trailing = looser == null and operand_tailed_trails(emitter, stop);

    const width = printer_level(emitter) * emitter.options.indent_width +
        printed_columns(emitter, .{ .from = bounds.close, .to = stop }) + @intFromBool(trailing);

    return width <= emitter.options.line_width;
}

fn operand_tailed_trails(emitter: *const Emitter, stop: u32) bool {
    assert(stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, stop) orelse return false;
    const token = emitter.tokens[held];
    if (token.is_punctuation(.comma)) return true;
    return token.is_punctuation(.semicolon);
}

fn binary_tested(emitter: *const Emitter) ?u32 {
    assert(emitter.wraps_owed > 0);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const top = wrap.run_top(emitter);
    if (top == 0) return null;

    const held = emitter.wrapped[top];
    const outer = emitter.wrapped[top - 1];
    if (held.wrap != .paired) return null;
    if (outer.wrap != .ternary) return null;
    if (outer.start != held.start) return null;
    return held.start;
}

pub fn binary_seated(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const held = emitter.wrapped[wrap.run_top(emitter)];

    const kinded = switch (held.wrap) {
        .argued, .paired, .parens, .valued => true,
        else => false,
    };

    const seat = merge.paren_seat(emitter, head);

    if (!kinded) return false;
    if (held.depth != seat.depth) return false;
    if (head > held.close) return false;

    const before = emit.back_of(emitter, seat.start) orelse return false;
    if (call.binary_floored(emitter, .{ .floor = held.floor, .position = before })) return true;
    return before == held.start;
}

pub fn predicate_colon(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var subject = emit.ahead_of(emitter, colon) orelse return false;

    if (walk.eql(emitter.tokens[subject].text(emitter.source), "asserts")) {
        subject = emit.ahead_of(emitter, subject) orelse return false;
    }

    const held = emit.ahead_of(emitter, subject) orelse return false;
    return walk.eql(emitter.tokens[held].text(emitter.source), "is");
}

pub fn predicate_colon_of(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[open].text(emitter.source), "is")) return null;

    const subject = emit.back_of(emitter, open) orelse return null;
    const before = emit.back_of(emitter, subject) orelse return null;
    var colon = before;

    if (walk.eql(emitter.tokens[before].text(emitter.source), "asserts")) {
        colon = emit.back_of(emitter, before) orelse return null;
    }

    if (!emitter.tokens[colon].kind.eql(.{ .punctuation = .colon })) return null;

    assert(colon < open);

    return colon;
}

pub fn predicate_returned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const colon = predicate_colon_of(emitter, open) orelse return false;
    const held = emit.back_of(emitter, colon) orelse return false;

    return emitter.tokens[held].kind.eql(.{ .punctuation = .paren_close });
}

pub fn union_bars(emitter: *const Emitter, head: u32, annotated: bool) ?core.UnionBars {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const found = union_bars_held(emitter, head, annotated) orelse return null;
    return if (found.tested) null else found;
}

pub fn union_bars_tested(emitter: *const Emitter, head: u32) ?core.UnionBars {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const found = union_bars_held(emitter, head, false) orelse return null;
    return if (found.tested) found else null;
}

fn union_bars_held(emitter: *const Emitter, head: u32, annotated: bool) ?core.UnionBars {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (core.union_found(emitter, head, annotated)) |hit| return hit.value;

    const found = union_bars_scan(emitter, head, annotated);

    core.union_store(emitter, head, annotated, found);

    return found;
}

fn union_bars_scan(emitter: *const Emitter, head: u32, annotated: bool) ?core.UnionBars {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var state: Bars = .{
        .angles = 0,
        .braced = false,
        .depth = 0,
        .first = null,
        .stop = head,
        .tested = false,
    };

    var scan = head;

    for (0..emitter.count) |_| {
        if (union_bars_skipped(emitter, &state, scan)) |run| {
            switch (run) {
                .ended => break,
                .next => |next| {
                    scan = next;

                    continue;
                },
            }
        }

        switch (union_bars_step(emitter, &state, .{ .head = head, .scan = scan }, annotated)) {
            .ended => break,
            .refused => return null,
            .walked => {},
        }

        const text = emitter.tokens[scan].text(emitter.source);

        const commented = emitter.tokens[scan].kind == .comment and
            std.mem.startsWith(u8, text, "//");

        if (!commented) state.stop = scan;

        scan = emit.ahead_of(emitter, scan) orelse break;
    }

    assert(state.stop >= head);

    const first = state.first orelse return null;

    return .{
        .braced = state.braced,
        .first = first,
        .stop = state.stop,
        .tested = state.tested,
    };
}

pub fn union_bar_after(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var angles: u32 = 0;
    var scan = extent.head;

    for (0..emitter.count) |_| {
        if (scan > extent.stop) return null;

        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or token.kind == .block_start;
        const closed = if (opens) emitter.brackets.close_of(scan) else null;

        if (tmpl.template_body(emitter, scan) orelse closed) |end| {
            scan = emit.ahead_of(emitter, end) orelse return null;

            continue;
        }

        const text = token.text(emitter.source);

        if (walk.eql(text, "<")) {
            angles += 1;
        } else if (walk.eql(text, ">")) {
            angles -|= 1;
        } else if (angles == 0) {
            if (walk.eql(text, "|")) return scan;
        } else {}

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

fn union_bars_commented(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    if (token.kind != .comment) return false;
    return token.length > 0;
}

fn union_bars_run(emitter: *const Emitter, state: *Bars, scan: u32) BarsRun {
    assert(scan < emitter.count);
    assert(emitter.tokens[scan].kind == .comment);

    const last = emit.comments_last(emitter, scan);

    if (emitter.brackets.block_comment_before(last + 1)) |block| {
        if (block >= scan) state.stop = block;
    }

    const next = emit.ahead_of(emitter, last) orelse return .ended;
    return .{ .next = next };
}

fn union_bars_skipped(emitter: *const Emitter, state: *Bars, scan: u32) ?BarsRun {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (union_bars_commented(emitter, scan)) return union_bars_run(emitter, state, scan);

    const end = tmpl.template_body(emitter, scan) orelse return null;

    state.stop = end;

    const next = emit.ahead_of(emitter, end) orelse return .ended;
    return .{ .next = next };
}

fn union_bars_step(emitter: *const Emitter, state: *Bars, at: HeadScan, annotated: bool) BarsStep {
    assert(at.scan < emitter.count);
    assert(at.head < emitter.count);

    const kind = emitter.tokens[at.scan].kind;
    const opened = bind.bracket_opens(emitter, at.scan);
    const closed = walk.is_close(kind) or kind == .block_end;

    if (opened) {
        if (union_bars_bodied(emitter, state, at, annotated)) return .ended;
        if (union_bars_passes_body(emitter, state, at)) return .ended;

        state.braced = state.braced or kind == .block_start;
        state.depth += 1;

        return .walked;
    }

    if (closed) {
        if (state.depth == 0) return .ended;

        state.depth -= 1;

        return .walked;
    }

    if (state.depth > 0) return .walked;
    return union_bars_level(emitter, state, at.scan);
}

fn union_bars_bodied(
    emitter: *const Emitter,
    state: *const Bars,
    at: HeadScan,
    annotated: bool,
) bool {
    assert(at.scan < emitter.count);
    assert(at.head <= at.scan);

    if (!annotated) return false;
    const arrow = unite.union_arrow_head(emitter, .{ .head = at.head, .scan = at.scan });
    if (arrow) return false;
    if (state.depth != 0) return false;
    if (emitter.tokens[at.scan].kind != .block_start) return false;
    if (body.bodied_brace(emitter, at.scan)) return true;
    if (state.angles != 0) return false;

    const before = emit.back_of(emitter, at.scan);

    const barred = if (before) |held|
        walk.eql(emitter.tokens[held].text(emitter.source), "|")
    else
        false;

    const membered = at.scan == at.head or barred;
    return !membered;
}

fn union_bars_passes_body(emitter: *const Emitter, state: *const Bars, at: HeadScan) bool {
    assert(at.scan < emitter.count);
    assert(at.head <= at.scan);

    if (state.depth != 0) return false;
    if (state.angles != 0) return false;
    if (at.scan == at.head) return false;
    return hug.starts_a_body(emitter, at.scan);
}

fn union_bars_level(emitter: *const Emitter, state: *Bars, scan: u32) BarsStep {
    assert(scan < emitter.count);
    assert(state.depth == 0);

    const text = emitter.tokens[scan].text(emitter.source);

    if (walk.eql(text, "<")) {
        state.angles += 1;

        return .walked;
    }

    if (walk.eql(text, ">")) {
        if (state.angles == 0) return .ended;

        state.angles -= 1;

        return .walked;
    }

    if (state.angles != 0) return .walked;
    if (union_bars_ending(emitter, scan)) return .ended;

    if (walk.eql(text, "extends")) {
        state.tested = unite.extends_tests(emitter, scan);

        return if (state.tested) .ended else .refused;
    }

    if (walk.eql(text, "|")) {
        if (state.first == null) state.first = scan;
    }

    return .walked;
}

fn union_bars_ending(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const kind = emitter.tokens[scan].kind;
    if (kind.eql(.{ .punctuation = .comma })) return true;
    if (kind.eql(.{ .punctuation = .semicolon })) return true;
    if (kind.eql(.{ .punctuation = .assign })) return true;
    if (emit.labels_case(emitter, scan)) return true;
    if (walk.eql(emitter.tokens[scan].text(emitter.source), "=>")) return true;
    return unite.union_branch_end(emitter, scan);
}

fn union_line_level(emitter: *const Emitter, opens: u32) u32 {
    assert(opens < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return link.line_led(emitter, opens) orelse emitter.levels;
}

pub fn union_seat(emitter: *const Emitter, held: *const Union) struct { u32, u32 } {
    assert(held.open < emitter.count);
    assert(held.head < emitter.count);

    if (union_seat_commented(emitter, held)) |head| {
        const lined = line_opened(emitter, held.open) orelse union_head(emitter, held.open);
        const aliased = emitter.tokens[held.open].is_punctuation(.assign);
        return .{ head, union_line_level(emitter, lined) + @intFromBool(aliased) };
    }

    if (emitter.depth > 0) {
        if (union_seat_itemed(emitter, held)) |seat| return seat;
        if (union_seat_membered(emitter, held)) |seat| return seat;
    }

    if (unite.union_listed(emitter, held.open)) return union_seat_listed(emitter, held);

    const opens = line_opened(emitter, held.open) orelse union_head(emitter, held.open);
    const level = union_line_level(emitter, opens);

    if (emit.back_of(emitter, held.open)) |name| {
        if (bind.declares_later(emitter, name)) return .{ name, level + 1 };
    }

    if (own.alias_opened(emitter, .{ .equals = held.open, .opens = opens })) |close| {
        return .{ close, level -| 1 };
    }

    if (own.alias_wide(
        emitter,
        .{ .equals = held.open, .level = level, .opens = opens },
    )) |close| return .{ close, level };
    return .{ opens, level };
}

fn union_seat_commented(emitter: *const Emitter, held: *const Union) ?u32 {
    assert(held.open < emitter.count);
    assert(held.head < emitter.count);

    const first = held.lead orelse held.head;
    const noted = emit.back_of(emitter, first) orelse return null;

    if (emitter.tokens[noted].kind != .comment) return null;

    if (emitter.tokens[held.open].is_punctuation(.assign)) {
        if (!own.aliased(emitter, held.open)) return null;
    } else {
        if (!emitter.tokens[held.open].is_punctuation(.colon)) return null;
        if (!emit.roled(emitter, held.open, brace.role_type)) return null;
    }

    if (!body.parts_at(emitter, .{ .position = first, .previous = noted })) return null;
    return first;
}

fn union_seat_itemed(emitter: *const Emitter, held: *const Union) ?struct { u32, u32 } {
    assert(emitter.depth > 0);
    assert(held.open < emitter.count);

    const frame = union_frame(emitter, held.open);
    if (!union_itemed(frame.kind)) return null;
    if (frame.spread == null) return null;
    if (frame.open >= held.open) return null;
    if (hug.function_hugged(emitter, frame.open) != null) return null;

    const level = union_seat_spread(emitter, held, &frame);

    if (unite.union_listed(emitter, held.open)) {
        return .{ held.head, level + union_seat_lists(emitter, held, frame.open) };
    }

    const head = call.argument_start(emitter, .{ .open = frame.open, .position = held.open });
    const start = unite.decorated_start(
        emitter,
        .{ .head = head, .level = level, .stop = held.open },
    );

    return .{ list.pattern_tail(emitter, start) orelse start, level };
}

fn union_seat_spread(emitter: *const Emitter, held: *const Union, frame: *const Frame) u32 {
    assert(frame.open < held.open);
    assert(held.open < emitter.count);

    const opens = line_opened(emitter, frame.open) orelse frame.open;
    var spread: u32 = 0;

    if (lead.spread(emitter, held.open)) |found| {
        if (found[0] < held.open) spread = found[1];
    } else if (frame.grouped) |grouped| {
        spread = emitter.shadow.inset_after(grouped) orelse 0;
    } else {}

    const lined = union_line_level(emitter, opens);
    const angles = union_seat_angles(emitter, .{ .from = opens, .to = frame.open });

    const returned = @max(
        (lead.item_led(emitter, frame.open) orelse lined) + 1 + angles,
        spread,
    );

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn union_seat_angles(emitter: *const Emitter, bounds: core.Bounds) u32 {
    assert(bounds.from <= bounds.to);
    assert(emitter.angled <= core.angle_depth_max);

    var count: u32 = 0;

    for (emitter.angles[0..emitter.angled]) |angle| {
        const within = angle.open >= bounds.from and angle.open < bounds.to;

        count += @intFromBool(within);
    }

    assert(count <= emitter.angled);

    return count;
}

fn union_seat_membered(emitter: *const Emitter, held: *const Union) ?struct { u32, u32 } {
    assert(emitter.depth > 0);
    assert(held.open < emitter.count);

    const frame = union_frame(emitter, held.open);
    if (frame.open >= held.open) return null;
    if (!union_membered(emitter, &frame)) return null;

    const opens = line_opened(emitter, frame.open) orelse frame.open;
    const barred = unite.union_bar_step(emitter, .{ .open = frame.open, .opens = opens });
    const outer = union_outer_levels(emitter, &frame, opens);

    const level = unite.union_item_level(emitter, frame, opens) orelse
        union_line_level(emitter, opens) + 1 + @max(barred, outer);

    if (unite.union_listed(emitter, held.open)) {
        return .{ held.head, level + union_seat_lists(emitter, held, frame.open) };
    }

    const start = unite.union_member_start(emitter, .{ .open = frame.open, .position = held.open });
    const parted = union_mapped_close(emitter, .{ .level = level, .start = start });
    return .{ parted orelse start, level };
}

fn union_mapped_close(
    emitter: *const Emitter,
    bounds: struct { level: u32, start: u32 },
) ?u32 {
    assert(bounds.start < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;
    if (!list.mapped_key(emitter, bounds.start)) return null;

    const bracket = emitter.brackets.close_of(bounds.start) orelse return null;
    const close = emit.back_of(emitter, bracket) orelse return null;
    if (!walk.eql(emitter.tokens[close].text(emitter.source), ">")) return null;

    const open = join.angle_head(emitter, close) orelse return null;
    const head = emit.ahead_of(emitter, open) orelse return null;
    if (join.angle_hugged(emitter, .{ .close = close, .head = head })) return null;

    const width = printed_columns(emitter, .{ .from = bounds.start, .to = bracket });
    const inset = bounds.level * emitter.options.indent_width;
    if (inset + width <= emitter.options.line_width) return null;
    return close;
}

fn union_outer_levels(emitter: *const Emitter, frame: *const Frame, opens: u32) u32 {
    assert(opens <= frame.open);
    assert(emitter.depth <= brace.nest_depth_max);

    var levels: u32 = 0;

    for (emitter.nest[0..emitter.depth]) |outer| {
        if (outer.open < opens) continue;
        if (outer.open >= frame.open) break;
        if (outer.kind != .block_start) continue;
        if (outer.spread != null) levels += 1;
    }

    for (emitter.angles[0..emitter.angled]) |angle| {
        if (angle.open < opens) continue;
        if (angle.open >= frame.open) continue;
        if (angle.close > frame.open) levels += 1;
    }

    assert(levels <= emitter.depth + emitter.angled);

    return levels;
}

fn union_seat_listed(emitter: *const Emitter, held: *const Union) struct { u32, u32 } {
    assert(held.open < emitter.count);
    assert(held.head < emitter.count);

    const opens = line_opened(emitter, held.open) orelse held.open;
    const level = union_line_level(emitter, opens) + union_seat_lists(emitter, held, opens);

    return .{ held.head, level };
}

fn union_seat_lists(emitter: *const Emitter, held: *const Union, from: u32) u32 {
    assert(from <= held.open);
    assert(held.open < emitter.count);

    const angles = emitter.brackets.angles_at(held.open) -| emitter.brackets.angles_at(from);
    const lists = angles + @intFromBool(line.word_is(emitter, held.open, &.{"<"}));

    return @max(lists, 1);
}

pub fn spread_count(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    var spreads: u32 = 0;

    for (emitter.nest[0..emitter.depth]) |frame| {
        if (frame.spread == null) continue;

        if (frame.hugged > 0) {
            if (frame.hugged <= emitter.line_first) continue;
            if (spread_lambda(
                emitter,
                .{ .close = frame.close, .open = frame.open },
                frame.kind,
            )) continue;
        }

        spreads += 1;
    }

    assert(spreads <= emitter.depth);

    return spreads;
}

fn spread_lambda(emitter: *const Emitter, pair: core.Pair, kind: Token.Kind) bool {
    assert(pair.open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!kind.eql(.{ .punctuation = .paren_open })) return false;
    if (pair.close <= pair.open) return false;

    const head = spread_within(emitter, pair) orelse return false;

    if (wide.element_count(emitter, pair) >= 2) return false;
    return call.functioned(emitter, .{ .from = head, .to = pair.close });
}

pub fn wrap_levels(emitter: *const Emitter) u32 {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(emitter.line_first <= emitter.count);

    const settled = body_innermost(emitter);
    var levels: u32 = 0;

    for (emitter.wrapped[0..emitter.wraps_owed]) |held| {
        if (held.start >= emitter.line_first) continue;
        if (held.start < settled) continue;
        if (wrap.condition_led(emitter, held.start)) continue;

        levels += 1;
    }

    assert(levels <= emitter.wraps_owed);

    return levels;
}

fn body_innermost(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.line_first <= emitter.count);

    if (!emitter.policy.chain_simples) return 0;

    var index = emitter.depth;

    while (index > 0) {
        index -= 1;

        const frame = emitter.nest[index];
        if (frame.open >= emitter.line_first) continue;
        if (frame.bodied) return frame.open;
    }

    return 0;
}

fn union_head_angle(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;
    if (!walk.eql(emitter.tokens[close].text(emitter.source), ">")) return null;
    return join.angle_head(emitter, close);
}

pub fn union_head(emitter: *const Emitter, position: u32) u32 {
    assert(position <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = position;

    for (0..union_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse break;
        const kind = emitter.tokens[held].kind;

        if (union_head_angle(emitter, held)) |open| {
            scan = open;

            continue;
        }

        if (kind == .block_start) break;
        if (kind == .block_end) break;
        if (kind == .comment) break;
        if (kind.eql(.{ .punctuation = .semicolon })) break;
        if (emit.labels_case(emitter, held)) break;

        scan = held;
    }

    assert(scan <= position);

    return scan;
}

pub fn owned_assign(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (binary_assigned(emitter, position)) return true;
    if (union_assigned(emitter, position)) return true;
    return assign_valued(emitter, position);
}

fn assign_valued(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.assign_values) return false;
    if (!own.assign_operator(emitter, position)) return false;

    const value = line.coding(emitter, position) orelse return false;
    const token = emitter.tokens[value];
    const text = token.text(emitter.source);
    const number = token.kind == .number and !std.mem.endsWith(u8, text, "n");
    const literal = number or words_contain(&.{ "class", "false", "true" }, text);

    if (!literal) {
        const templated = token.kind == .string and std.mem.startsWith(u8, text, "`");
        if (!templated) return false;
    }

    const close = tmpl.template_body(emitter, value) orelse
        own.bodied_of(emitter, value) orelse value;

    if (emit.ahead_of(emitter, close)) |after| {
        if (!emitter.tokens[after].kind.eql(.{ .punctuation = .semicolon })) return false;
    }

    return assign_narrow(emitter, position);
}

pub fn assign_narrow(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = equals;

    for (0..union_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return true;
        const kind = emitter.tokens[held].kind;
        if (kind == .block_start) return true;
        if (kind == .block_end) return !(emitter.policy.chain_simples and scan == equals);
        if (kind == .comment) return true;
        if (kind.eql(.{ .punctuation = .semicolon })) return true;

        if (emitter.policy.chain_simples) {
            if (walk.is_open(kind)) return true;
            if (kind.eql(.{ .punctuation = .comma })) return true;
        }

        if (assign_narrow_refused(emitter, held)) return false;

        const text = emitter.tokens[held].text(emitter.source);
        const angle = walk.eql(text, "<") or walk.eql(text, ">");
        const bracketed = walk.is_open(kind) or walk.is_close(kind);
        const stepped = bracketed or angle;

        if (stepped) {
            if (edge.header_closed(emitter, .{ .after = scan, .close = held })) return true;

            scan = own.assign_narrow_step(emitter, held) orelse return false;

            continue;
        }

        scan = held;
    }

    return false;
}

fn assign_narrow_refused(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[held].text(emitter.source);
    if (words_contain(narrow_modifier_words, text)) return true;
    if (link.asserted_member(emitter, held)) return true;
    if (walk.eql(text, "|")) return true;
    return walk.eql(text, "&");
}

fn union_assigned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.union_parts) return false;
    if (!emitter.tokens[position].kind.eql(.{ .punctuation = .assign })) return false;

    const after = emit.ahead_of(emitter, position) orelse return false;
    return unite.union_parted(emitter, after) != null;
}

fn run_frame(emitter: *const Emitter, position: u32) Frame {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const opened = emitter.depth > 1 and
        walk.is_open(emitter.tokens[position].kind) and
        line.frame(emitter).open == position;

    if (opened) return emitter.nest[emitter.depth - 2];
    return line.frame(emitter);
}

fn sequenced_frame(emitter: *const Emitter, frame: Frame) bool {
    assert(frame.open < emitter.count);
    assert(frame.close <= emitter.count);

    var depth: u32 = 0;
    var scan = frame.open + 1;

    while (scan < frame.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (emitter.tokens[scan].is_punctuation(.comma)) {
                if (emit.ahead_of(emitter, scan) != frame.close) return true;
            }
        } else {}
    }

    return false;
}

pub fn statement_stop(emitter: *const Emitter, head: u32) ?u32 {
    assert(head <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = head;

    while (scan < emitter.count) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return null;

            depth -= 1;

            const parted = depth == 0 and edge.statement_bodied(emitter, scan);
            if (parted) return null;
        } else if (depth == 0) {
            const stops = emitter.tokens[scan].is_punctuation(.comma) or
                emitter.tokens[scan].is_punctuation(.semicolon);

            if (stops) return scan;
        } else {}
    }

    return null;
}

pub fn binary_nested(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const top = emitter.wraps_owed - 1;
    const nest = emitter.wraps_nested[top];
    const unbare = nest != core.nest_bare and nest != core.nest_none;
    if (unbare) return false;

    const held = emitter.wrapped[top];

    const nestable = held.wrap == .argued or held.wrap == .paired or held.wrap == .parens or
        held.wrap == .valued or held.wrap == .bodied;

    if (!nestable) return false;
    if (held.floor == call.binary_level_max) return false;
    if (previous <= held.start) return false;
    if (previous > held.close) return false;
    if (!wrapping_operator(emitter, previous)) return false;

    const bracketed = binary_nested_bracketed(emitter, held.depth);
    if (bracketed) return false;

    if (emitter.depth > held.depth) {
        if (wrap.condition_led(emitter, held.start)) return false;
    }

    return call.operator_level(emitter, previous) > held.floor;
}

fn binary_nested_bracketed(emitter: *const Emitter, seated: u32) bool {
    assert(seated <= emitter.depth);
    assert(emitter.depth <= brace.nest_depth_max);

    var at = seated;

    while (at < emitter.depth) : (at += 1) {
        const frame = emitter.nest[at];
        const unparenthesized = !frame.kind.eql(.{ .punctuation = .paren_open });
        const nested = unparenthesized or list.calling(emitter, frame.open);
        if (nested) return true;
    }

    return false;
}

pub fn paren_run(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;
    if (emitter.depth == 0) return false;

    const held = emitter.wrapped[wrap.run_top(emitter)];
    const frame = line.frame(emitter);
    const last = paren_run_last(emitter, frame.close);
    const started = emit.ahead_of(emitter, frame.open) == held.start;
    const commented = line.coding(emitter, frame.open) == held.start;
    const leads = started or commented;
    const parenthesized = held.wrap == .argued or held.wrap == .paired;
    if (!parenthesized) return false;
    if (held.depth != emitter.depth) return false;
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (!leads) return false;
    return last == held.close;
}

fn paren_run_last(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, close) orelse return null;
    if (!emitter.tokens[held].is_punctuation(.comma)) return held;
    return emit.back_of(emitter, held);
}

fn body_grouped(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;
    if (emitter.depth == 0) return false;

    const held = emitter.wrapped[wrap.run_top(emitter)];
    if (held.wrap != .bodied) return false;
    if (held.depth >= emitter.depth) return false;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (list.calling(emitter, frame.open)) return false;

    const before = emit.back_of(emitter, frame.open);
    const before_operator = before != null and wrapping_operator(emitter, before.?);
    const after = emit.ahead_of(emitter, frame.close);
    const after_operator = after != null and wrapping_operator(emitter, after.?);

    return before_operator or after_operator;
}

fn body_owned(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const held = emitter.wrapped[wrap.run_top(emitter)];
    if (held.wrap != .bodied) return false;
    if (held.depth != emitter.depth) return false;
    if (held.floor == call.binary_level_max) return false;
    if (previous <= held.start) return false;
    if (previous > held.close) return false;
    return call.operator_level(emitter, previous) == held.floor;
}

fn binary_spine(emitter: *const Emitter, at: struct { head: u32, previous: u32, stop: u32 }) bool {
    assert(at.head <= at.stop);
    assert(at.stop < emitter.count);

    var ranks: Ranks = @splat(.{ 0, 0 });
    const count = binary_ranked(emitter, .{ .head = at.head, .stop = at.stop }, &ranks) orelse
        return false;
    var least: u32 = std.math.maxInt(u32);
    var rank_index: u32 = 0;

    while (rank_index < count) : (rank_index += 1) {
        if (ranks[rank_index][1] < least) least = ranks[rank_index][1];
    }

    var owned = false;
    var walk_index = count;

    while (walk_index > 0) {
        walk_index -= 1;

        const position = ranks[walk_index][0];
        const rank = ranks[walk_index][1];
        if (rank != least) continue;

        if (owned) {
            if (!binary_flattens(emitter, position)) return false;
        }

        if (position == at.previous) return true;

        owned = true;
    }

    return false;
}

pub fn binary_ranked(emitter: *const Emitter, extent: core.Extent, ranks: *Ranks) ?u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const top = core.memo_top(emitter);
    const overflow = &emitter.memos.binary_rank_overflow;

    const hit = overflow.valid and
        overflow.depth == emitter.depth and
        overflow.head == extent.head and
        overflow.stop == extent.stop and
        overflow.top == top and
        overflow.typed == emitter.typed;

    if (hit) return null;

    var count: u32 = 0;
    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) {
        const skipped = tmpl.template_body(emitter, scan) orelse jsx_body(emitter, scan);

        if (skipped) |end| {
            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (walk.is_open(kind)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (binary_rank(emitter, scan)) |rank| {
                if (count == binary_operator_max) {
                    overflow.* = .{
                        .depth = emitter.depth,
                        .head = extent.head,
                        .stop = extent.stop,
                        .top = top,
                        .typed = emitter.typed,
                        .valid = true,
                    };

                    return null;
                }

                ranks[count] = .{ scan, rank };
                count += 1;
            }
        } else {}

        scan += 1;
    }

    if (count == 0) return null;

    assert(count <= binary_operator_max);

    return count;
}

fn binary_flattens(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[position].text(emitter.source);
    if (words_contain(binary_equalities, text)) return false;
    return !words_contain(binary_products, text);
}

pub fn branch_seat(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.ternary_parts) return false;

    const text = emitter.tokens[position].text(emitter.source);
    if (walk.eql(text, "?")) return !tern.optional(emitter, position);
    if (walk.eql(text, ":")) return tern.ternary(emitter, position);
    return false;
}

fn binary_seat(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    const seat = emit.back_of(emitter, extent.head) orelse return null;
    const token = emitter.tokens[seat];
    const text = token.text(emitter.source);

    const wrapped = token.is_punctuation(.assign) or words_contain(wrapped_words, text) or
        (emitter.policy.chain_simples and walk.eql(text, "=>"));

    if (wrapped) return seat;
    if (branch_seat(emitter, seat)) return seat;

    if (walk.substituting(emitter.source, token)) {
        if (emitter.depth > 0) {
            if (line.frame(emitter).open == seat) return seat;
        }
    }

    const opened = token.is_punctuation(.comma) or token.is_punctuation(.paren_open) or
        token.is_punctuation(.bracket_open);

    const owns = list.spreads(emitter) or binary_grouped(emitter, seat);

    const seated = emitter.policy.chain_simples and owns and opened and
        line.frame(emitter).open <= seat;

    if (seated) return seat;
    if (!token.is_punctuation(.paren_open)) return null;

    const word = emit.back_of(emitter, seat) orelse return null;
    if (!words_contain(wrapped_words, emitter.tokens[word].text(emitter.source))) return null;

    const close = join.closing_of(emitter, seat) orelse return null;
    const after_stop = emit.ahead_of(emitter, extent.stop);
    if (after_stop != close) return null;

    const after_close = emit.ahead_of(emitter, close);
    const trails = after_close == null or emitter.tokens[after_close.?].is_punctuation(.semicolon);
    if (trails) return seat;
    return null;
}

pub fn binary_inlined(emitter: *const Emitter, stop: u32) bool {
    assert(stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const kind = emitter.tokens[stop].kind;

    if (emit.roled(emitter, stop, brace.role_jsx)) return true;
    if (jsx.ended(emitter, stop)) return true;

    const closes = kind == .block_end or emitter.tokens[stop].is_punctuation(.bracket_close);
    if (!closes) return false;

    const open = emitter.brackets.open_of(stop) orelse return false;

    if (emit.word_before(emitter, open)) |held| {
        const token = emitter.tokens[held];

        const operand = token.ends_a_value() or emit.is_dot(emitter, held) or
            line.nonnull_ended(emitter, held);

        if (operand) return false;

        if (emitter.policy.chain_simples) {
            if (wrapping_operator(emitter, held)) {
                if (!call.logical_operator(emitter, held)) return false;
            }
        }
    }

    const after = emit.ahead_of(emitter, open) orelse return false;
    return after != stop;
}

fn chain_overflows(emitter: *const Emitter, bounds: struct { chain_end: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.chain_end < emitter.count);

    const started = emitter.line_first <= bounds.head;
    const unseated = !started and line.at(emitter, bounds.head) == null;
    if (unseated) return true;
    if (chain_overflowed(emitter, bounds.head)) return true;

    const owned = merge.operand_inlined(emitter, bounds.chain_end) == null and
        link.chain_owned(emitter, bounds.head);
    const leader = link.chain_branch_head(emitter, bounds.head);
    const branch, const commented = chain_branch(emitter, leader);
    const seat = chain_overflows_seat(
        emitter,
        .{ .head = bounds.head, .leader = leader },
        owned,
        .{ branch, commented },
    );
    if (seat[0] > bounds.head) return false;

    const framed = if (emitter.depth > 0) line.frame(emitter).open else 0;
    const arrowed = branch == null and (chain_arrow_seated(emitter, bounds.head) or
        chain_paren_wrapped(emitter, bounds.head) != null);
    const within = if (branch) |held|
        tern.ternary_test(emitter, held)
    else if (arrowed)
        chain_frame_open(emitter, bounds.head)
    else
        framed;
    const dropped = if (branch) |held| tern.branch_dropped(emitter, held) else 0;
    const bodied = wrap.bodies_outside(
        emitter,
        .{ .head = bounds.head, .within = @min(seat[0], within) },
    ) + dropped;

    if (branch == null) {
        if (chain_branch_mark(emitter, bounds.head)) |mark| return chain_overflows_branch(
            emitter,
            mark,
            .{ .chain_end = bounds.chain_end, .head = bounds.head },
        );
    }

    return chain_overflows_width(
        emitter,
        .{ .chain_end = bounds.chain_end, .head = bounds.head },
        .{ seat[0], seat[1] + bodied },
        commented,
    );
}

fn chain_overflowed(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.line_first <= emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.line_first <= head) return false;
    if (emitter.line_first >= emitter.count) return false;
    if (!emit.is_dot(emitter, emitter.line_first)) return false;
    if (!jsx.chain_split(emitter, emitter.line_first)) return false;
    return link.chain_start(emitter, emitter.line_first) == head;
}

fn chain_branch_mark(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= emitter.wrapped.len);

    const held = link.chain_ternary(emitter, head) orelse return null;
    return wrap.branch_mark(emitter, held, head);
}

fn chain_overflows_branch(
    emitter: *const Emitter,
    mark: u32,
    bounds: struct { chain_end: u32, head: u32 },
) bool {
    assert(mark < emitter.count);
    assert(bounds.head < bounds.chain_end);
    assert(bounds.chain_end < emitter.count);

    const level = tern.branch_chain_level(emitter, mark) + tern.branch_dropped(emitter, mark) +
        wrap.bodies_outside(
            emitter,
            .{ .head = bounds.head, .within = tern.ternary_test(emitter, mark) },
        );

    return chain_overflows_width(
        emitter,
        .{ .chain_end = bounds.chain_end, .head = bounds.head },
        .{ link.chain_seated_at(emitter, bounds.head), level },
        true,
    );
}

fn chain_frame_open(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const seat = merge.paren_seat(emitter, head);
    if (seat.depth == 0) return 0;

    const open = emitter.nest[seat.depth - 1].open;

    assert(open < emitter.count);

    return open;
}

fn chain_overflows_seat(
    emitter: *const Emitter,
    bounds: struct { head: u32, leader: u32 },
    owned: bool,
    branched: struct { ?u32, bool },
) struct { u32, u32 } {
    assert((branched[0] orelse 0) < emitter.count);
    assert(bounds.head < emitter.count);
    assert(bounds.leader < emitter.count);

    if (emit.back_of(emitter, bounds.head)) |open| {
        if (tmpl.hole_level(emitter, open)) |level| return .{ open, level };
    }

    const branch, const commented = branched;
    const arrowed = owned or chain_arrow_seated(emitter, bounds.head);

    if (arrowed) return chain_arrow_seat(emitter, bounds.head);

    if (binary_seated(emitter, bounds.head)) {
        const seated = merge.paren_seat(emitter, bounds.head).start;

        if (binary_tested(emitter)) |first| {
            const from, const level = chain_line_seat(emitter, first);

            return .{ seated, level + @intFromBool(from < first) };
        }

        const based = @max(emitter.printed, wrap.seat_led_level(emitter));
        return .{ seated, based + 1 + wrap.outer_runs(emitter, bounds.head) };
    }

    if (branch) |held| {
        return .{ if (commented) bounds.leader else held, tern.branch_chain_level(emitter, held) };
    }

    if (chain_paren_seat(emitter, bounds.head)) |seat| return .{ seat[0], seat[1] };

    const from, const level = chain_line_seat(emitter, bounds.head);

    if (chain_key_parted(
        emitter,
        .{ .from = from, .head = bounds.head, .level = level },
    )) |parted| {
        return .{ link.chain_seated_at(emitter, bounds.head), parted };
    }

    const equals = emit.back_of(emitter, link.chain_led(emitter, bounds.head)) orelse
        return .{ from, level };

    const closed = destructure.pattern_parted(
        emitter,
        .{ .equals = equals, .level = level, .start = from },
    );

    return .{ closed orelse from, level };
}

fn chain_aligned(emitter: *const Emitter, from: u32) u32 {
    assert(from < emitter.count);
    assert(emitter.line_first < emitter.count);

    if (!emitter.policy.chain_simples) return 0;

    const text = emitter.tokens[from].text(emitter.source);
    if (walk.eql(text, "?")) return lead.ternary_align_outside(emitter, from);
    if (walk.eql(text, ":")) return lead.ternary_align_outside(emitter, from);
    return lead.ternary_align_columns(emitter);
}

pub fn chain_overflows_width(
    emitter: *const Emitter,
    bounds: struct { chain_end: u32, head: u32 },
    seat: struct { u32, u32 },
    commented: bool,
) bool {
    assert(seat[0] <= bounds.head);
    assert(bounds.chain_end < emitter.count);

    const from, const level = seat;
    const trailed = link.chain_trailed(
        emitter,
        .{ .head = bounds.head, .stop = bounds.chain_end },
    ) orelse bounds.chain_end;
    const stop = unite.chain_cast_stop(emitter, .{ .head = bounds.head, .stop = trailed }) orelse
        trailed;
    const after = emit.ahead_of(emitter, stop);
    var end = stop;

    if (after) |held| {
        const kind = emitter.tokens[held].kind;
        const seated = wrapping_operator(emitter, held);

        const separated = kind.eql(.{ .punctuation = .comma }) or
            kind.eql(.{ .punctuation = .semicolon });

        const ending = seated or separated;

        if (ending) end = held;
    }

    if (merge.operand_inlined(emitter, stop)) |open| end = open;

    const room = emitter.options.line_width;
    const headline = link.chain_headline(emitter, .{ .end = end, .head = bounds.head });
    const reached = headline >= stop;
    const elemental = !reached and
        link.arrow_elemental(emitter, .{ .arrow = headline, .end = end });
    const cast = if (reached) link.chain_cast_columns(emitter, headline) else 0;
    const comma = reached and cast == 0 and chain_arrow_seated(emitter, bounds.head) and
        link.arrow_argued(emitter);
    const enclosed = chain_enclosed(emitter, .{ .from = from, .head = bounds.head, .stop = stop });
    const listed = reached and !enclosed and
        link.chain_listed_last(
            emitter,
            .{ .head = bounds.head, .stop = link.chain_paren_end(emitter, stop) },
        );
    const rest = if (enclosed) 0 else link.chain_rest(
        emitter,
        .{ .headline = headline, .stop = stop },
    );
    const aligned = if (commented) branch_align_columns else chain_aligned(emitter, from);

    const width = printed_columns(emitter, .{ .from = from, .to = headline }) +
        chain_head_widened(emitter, .{ .head = bounds.head, .headline = headline, .stop = stop }) +
        @as(u32, @intFromBool(comma)) +
        @as(u32, @intFromBool(listed and !comma)) +
        2 * @as(u32, @intFromBool(elemental)) +
        rest +
        cast +
        comment.chain_columns(emitter, stop) +
        aligned;

    return level * emitter.options.indent_width + width > room;
}

pub fn chain_valued(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_groups) return null;
    if (!emitter.policy.chain_simples) return null;

    const stop = link.chain_stop(emitter, head) orelse return null;
    const summary = link.chain_groups(emitter, .{ .head = head, .stop = stop }, .{
        .target = null,
    });

    const merges = merge.chain_merges(
        emitter,
        .{ .groups = summary.count, .head = head },
        summary.first,
    );

    const cutoff: u32 = if (merges) 3 else 2;
    const first = if (merges) summary.second else summary.first;

    if (summary.count < cutoff) return null;
    if (chain_calls(emitter, .{ .head = head, .stop = stop }) < 2) return null;
    if (call.chain_composed(emitter, .{ .head = head, .stop = stop })) return first;
    if (chain_overflows(emitter, .{ .chain_end = stop, .head = head })) return first;
    return null;
}

fn binary_armed(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const top = wrap.run_top(emitter);
    const entry = emitter.wrapped[top];
    if (entry.wrap != .argued) return false;
    if (!emitter.wraps_armed[top]) return false;

    const head, const stop = binary_run(emitter, held) orelse return false;
    return head == entry.start and stop == entry.close;
}

pub fn binary_headless(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);

    const head, _ = binary_run(emitter, previous) orelse return false;
    const lead_found = join.line_lead(emitter, head);
    if (lead_found) |found| return found[0] != head;
    return true;
}

fn binary_headed_level(emitter: *const Emitter, previous: u32) ?u32 {
    assert(previous < emitter.count);

    const head, _ = binary_run(emitter, previous) orelse return null;
    const found = join.line_lead(emitter, head) orelse return null;

    return found[1];
}

fn binary_conditioned(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.header_parens) return false;
    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!split.headed(emitter, frame.open)) return false;

    const head, const stop = binary_run(emitter, previous) orelse return false;
    const head_matches = emit.ahead_of(emitter, frame.open) == head;
    const stop_matches = emit.back_of(emitter, frame.close) == stop;

    return head_matches and stop_matches;
}

fn binary_parenthesized(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);

    const head, _ = binary_run(emitter, previous) orelse return false;
    const seat = emit.back_of(emitter, head) orelse return false;

    return !list.spreads(emitter) and binary_grouped(emitter, seat);
}

fn binary_grouped(emitter: *const Emitter, seat: u32) bool {
    assert(seat < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (frame.open != seat) return false;
    if (frame.bodied) return false;
    if (!emitter.tokens[seat].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, seat)) return false;
    return !split.headed(emitter, seat);
}

fn binary_based(emitter: *const Emitter, previous: u32) ?u32 {
    assert(previous < emitter.count);

    const head, _ = binary_run(emitter, previous) orelse return null;
    return element_level(emitter, head);
}

fn item_level(emitter: *const Emitter) u32 {
    assert(emitter.count == emitter.tokens.len);
    assert(emitter.printed <= ir.indent_depth_max);

    return emitter.printed;
}

pub fn printer_level(emitter: *const Emitter) u32 {
    assert(emitter.printed <= ir.indent_depth_max);
    assert(emitter.count == emitter.tokens.len);

    const level = emitter.printed + (emitter.broken -| emitter.broken_line);

    assert(level <= ir.indent_depth_max);

    return level;
}

pub fn binary_run(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return own.binary_run(emitter, position);
}

fn binary_valued(emitter: *const Emitter, equals: u32) ?struct { u32, u32 } {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = emit.ahead_of(emitter, equals) orelse return null;

    for (0..chain_scan_max) |_| {
        const skipped = tmpl.template_body(emitter, scan) orelse jsx_body(emitter, scan);

        if (skipped) |end| {
            scan = emit.ahead_of(emitter, end) orelse return null;

            continue;
        }

        const token = emitter.tokens[scan];

        if (walk.is_open(token.kind)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            if (own.binary_stop_at(token.text(emitter.source))) return null;
            if (wrapping_operator(emitter, scan)) return binary_run(emitter, scan);
        } else {}

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

pub fn property_head(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!line.word_is(emitter, position, emitter.policy.parameter_words)) return false;

    const after = emit.ahead_of(emitter, position) orelse return false;
    const kind = emitter.tokens[after].kind;
    const named = kind == .identifier or kind == .keyword;
    if (!named) return false;

    var scan = position;

    for (0..argument_head_max) |_| {
        const before = emit.back_of(emitter, scan) orelse return true;
        const token = emitter.tokens[before];
        const listed = token.is_punctuation(.paren_open) or token.is_punctuation(.comma);
        if (listed) return true;

        const worded = line.word_is(emitter, before, emitter.policy.parameter_words);

        if (!worded) {
            if (!walk.eql(token.text(emitter.source), "@")) return false;
        }

        scan = before;
    }

    return false;
}

fn binary_parted(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    if (split.unsourced(emitter)) return false;

    var depth: u32 = 0;
    var previous = extent.head;
    var scan = extent.head;

    while (scan <= extent.stop) {
        const skipped = tmpl.template_body(emitter, scan) orelse jsx_body(emitter, scan);

        if (skipped) |end| {
            assert(end >= scan);

            previous = end;
            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];
        const blank = token.kind == .newline or token.length == 0;

        if (blank) {
            scan += 1;

            continue;
        }

        const parting = depth == 0 and scan > extent.head;

        if (parting) {
            const gap = body.parted_by(
                emitter,
                .{ .from = emitter.tokens[previous].end(), .to = token.offset },
            );

            if (gap > 0) {
                if (!operator_leads(emitter, scan)) return true;
            }
        }

        if (walk.is_open(token.kind)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else {}

        previous = scan;
        scan += 1;
    }

    return false;
}

fn run_trailing(emitter: *const Emitter, extent: core.Extent, seat: ?u32) u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);
    if (seat) |held| assert(held < emitter.count);

    const carried = seat != null;
    const after = emit.ahead_of(emitter, extent.stop);
    var separated = false;

    if (after) |held| {
        const token = emitter.tokens[held];

        separated = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
    }

    const added = run_trailing_added(emitter, after);
    const trail = call.operand_trail(emitter, extent);

    if (separated) {
        if (trail > 0) return 1;
    }

    const owed: u32 = @intFromBool(carried and (separated or added));
    assert(owed + trail < std.math.maxInt(u32));

    return owed + trail;
}

fn run_trailing_added(emitter: *const Emitter, after: ?u32) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.comma_adds) return false;
    if (!list.spreads(emitter)) return false;
    if (after) |held| assert(held < emitter.count);

    const held = after orelse return false;

    assert(held < emitter.count);

    if (held != line.frame(emitter).close) return false;
    return !sole.comma_denied(emitter, held);
}

fn binary_inline(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var depth = emitter.depth;
    const found = lead.spread(emitter, position);
    const leader = if (found) |held| held[0] else emitter.line_first;

    while (depth > 0) {
        const frame = emitter.nest[depth - 1];
        if (frame.kind == .block_start) return frame.open >= leader;

        depth -= 1;
    }

    return false;
}

fn wrapping_ternary(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    for (emitter.wrapped[0..emitter.wraps_owed]) |held| {
        const branchy = switch (held.wrap) {
            .guarded, .nested, .ternary => true,
            else => false,
        };

        if (!branchy) continue;
        if (head <= held.start) continue;
        if (head > held.close) continue;
        return true;
    }

    return false;
}

fn binary_argued(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return binary_argued_run(emitter, previous, true);
}

pub fn binary_argued_run(emitter: *const Emitter, previous: u32, leading: bool) bool {
    assert(previous < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;

    const head, const stop = binary_run(emitter, previous) orelse return false;

    if (leading) {
        if (emitter.line_before > head) {
            if (!sole.binary_rank_first(
                emitter,
                .{ .head = head, .previous = previous, .stop = stop },
            )) return false;
        }
    }

    if (bind.sequence_wrapped_item(emitter, previous)) return true;
    if (!list.spreads(emitter)) return false;

    const frame = line.frame(emitter);
    if (split.headed(emitter, frame.open)) return false;
    if (list.paren_grouped(emitter, .{ .close = frame.close, .open = frame.open })) return false;

    const seat = binary_seat(emitter, .{ .head = head, .stop = stop }) orelse return false;
    return list.argued_seat(emitter, seat);
}

pub fn union_open(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.policy.type_words.len == 0) return null;
    if (core.memo_option(emitter, .union_open, position)) |hit| return hit.value;

    const open = union_open_scanned(emitter, position);

    core.memo_store_option(emitter, .union_open, position, open);

    return open;
}

fn union_open_scanned(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var angles: u32 = 0;
    var depth: u32 = 0;
    var scan = position;

    for (0..emitter.count) |_| {
        const settled = scan != position and depth == 0 and angles == 0;

        if (settled) {
            if (core.memo_option(emitter, .union_open, scan)) |hit| return hit.value;
        }

        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;

        assert(held < scan);

        if (kind == .comment) {
            scan = emit.comments_first(emitter, held);

            continue;
        }

        if (bind.hole_open(emitter, held)) |open| {
            scan = open;

            continue;
        }

        const closes = walk.is_close(kind) or kind == .block_end;
        const opens = bind.bracket_opens(emitter, held);

        if (closes) {
            if (union_skipped(emitter, held)) |open| {
                scan = open;

                continue;
            }

            depth += 1;
        } else if (opens) {
            if (depth == 0) return if (union_paren(emitter, held)) held else null;

            depth -= 1;
        } else if (depth == 0) {
            if (union_open_flat(emitter, held, &angles)) |found| return if (found) held else null;
        } else {}

        scan = held;
    }

    return null;
}

fn union_open_flat(emitter: *const Emitter, held: u32, angles: *u32) ?bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[held].kind == .string) return null;

    const text = emitter.tokens[held].text(emitter.source);

    if (walk.eql(text, ">")) {
        angles.* += 1;

        return null;
    }

    if (walk.eql(text, "<")) {
        if (angles.* == 0) return unite.union_angled(emitter, held);

        angles.* -= 1;

        return null;
    }

    if (angles.* > 0) return null;
    return union_open_word(emitter, held);
}

fn union_open_word(emitter: *const Emitter, held: u32) ?bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[held];
    const text = token.text(emitter.source);
    const assigns = token.is_punctuation(.assign) or token.is_punctuation(.colon);

    if (assigns) {
        if (token.is_punctuation(.colon)) {
            if (tern.ternary(emitter, held)) return false;
        }

        return !predicate_colon(emitter, held);
    }

    if (predicate_is(emitter, held)) return true;
    if (walk.eql(text, "asserts")) return false;
    if (line.group_word(emitter, held)) return true;
    if (unite.union_arrow_type(emitter, held)) return true;
    if (unite.union_angle_item(emitter, held)) return true;
    if (walk.eql(text, "extends")) return false;
    if (unite.union_open_stop(text)) return false;

    const separates = token.is_punctuation(.comma) or token.is_punctuation(.semicolon) or
        walk.eql(text, "=>");

    if (separates) return false;
    return null;
}

pub fn predicate_is(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.policy.type_words.len == 0) return false;
    if (!walk.eql(emitter.tokens[position].text(emitter.source), "is")) return false;

    const subject = emit.back_of(emitter, position) orelse return false;
    const token = emitter.tokens[subject];
    const named = token.kind == .identifier or walk.eql(token.text(emitter.source), "this");
    if (!named) return false;

    const held = emit.back_of(emitter, subject) orelse return true;
    return !emit.is_dot(emitter, held);
}

pub fn union_wide(emitter: *const Emitter, held: *const Union) bool {
    assert(held.open < emitter.count);
    assert(held.head < emitter.count);

    if (unite.union_led(emitter, held)) return true;

    const stop = unite.union_paren_stop(emitter, held);
    const angled = unite.union_listed(emitter, held.open);

    if (angled) {
        if (unite.union_commented(emitter, .{ .head = held.head, .stop = stop })) return true;
        if (unite.union_brace_expanded(emitter, .{ .head = held.head, .stop = stop })) return true;
    } else {
        if (unite.union_expanded(emitter, .{ .head = held.head, .stop = stop })) return true;
    }

    const opens, const level = union_seat(emitter, held);
    const trailing = union_wide_trailing(emitter, held, stop);
    const led: u32 = if (held.lead == null) 0 else @as(u32, @intFromBool(!angled)) * bar_columns;
    const aligned = union_wide_aligned(emitter, held);
    const room = emitter.options.line_width -| (level * emitter.options.indent_width + aligned);

    if (room + led >= trailing) {
        const reach = unite.paren_intersect_end(emitter, stop) orelse stop;
        const spare = room + led - trailing;
        if (!printed_over(emitter, .{ .from = opens, .to = reach }, spare)) return false;
    }

    if (unite.union_brace_fits(emitter, held)) return false;
    if (unite.union_outer_fits(emitter, held, level)) return false;

    const enclosed = unite.union_enclosed(
        emitter,
        held,
        .{ opens, level },
        .{ stop, trailing + aligned, led },
    );

    if (enclosed) |judged| return judged;

    const measure: UnionMeasure = .{
        .led = led,
        .opens = opens,
        .room = room,
        .stop = stop,
        .trailing = trailing,
    };

    return union_wide_parted(emitter, held, &measure);
}

fn union_wide_trailing(emitter: *const Emitter, held: *const Union, stop: u32) u32 {
    assert(stop < emitter.count);
    assert(held.open < emitter.count);

    const after = emit.ahead_of(emitter, stop) orelse return 0;
    const kind = emitter.tokens[after].kind;

    if (kind.eql(.{ .punctuation = .semicolon })) {
        const found = comment.separated(emitter, after) orelse return 1;
        const returned = 1 + (1 + printed_columns(emitter, .{ .from = found, .to = found }));

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    if (kind.eql(.{ .punctuation = .comma })) return 1;

    const closed = kind.eql(.{ .punctuation = .paren_close }) or
        kind.eql(.{ .punctuation = .bracket_close });

    if (closed) {
        if (union_listed_last(emitter, .{ .close = after, .open = held.open })) return 1;
        return 0;
    }

    if (kind == .block_start) {
        const emptied = list.body_reach(emitter, after) != after;
        return if (emptied) 3 else 2;
    }

    if (kind == .block_end) return union_wide_membered(emitter, held, after);

    if (kind.eql(.{ .punctuation = .assign })) {
        return unite.union_defaulted(emitter, .{ .equals = after, .open = held.open }) orelse 2;
    }

    return 0;
}

fn union_wide_membered(emitter: *const Emitter, held: *const Union, close: u32) u32 {
    assert(held.open < emitter.count);
    assert(emitter.tokens[close].kind == .block_end);

    if (emitter.depth == 0) return 0;

    const frame = union_frame(emitter, held.open);
    if (frame.close != close) return 0;
    return @intFromBool(union_membered(emitter, &frame));
}

fn union_wide_aligned(emitter: *const Emitter, held: *const Union) u32 {
    assert(held.open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return 0;

    const frame = union_frame(emitter, held.open);
    const itemed = union_itemed(frame.kind) and frame.spread != null;
    const aligned = itemed or union_membered(emitter, &frame);

    if (!aligned) return 0;

    var bars = emitter.union_stopped;

    for (emitter.union_groups[0..emitter.union_grouped]) |group| {
        const enclosing = group.aligned and group.head <= frame.open and group.stop > held.open;

        bars += @intFromBool(enclosing);
    }

    assert(bars * bar_columns < std.math.maxInt(u32));

    return bars * bar_columns;
}

fn union_wide_parted(
    emitter: *const Emitter,
    held: *const Union,
    measure: *const UnionMeasure,
) bool {
    assert(measure.opens < emitter.count);
    assert(measure.stop < emitter.count);

    const anchor = unite.returned_anchor(emitter, held.open);
    if (union_wide_casted(
        emitter,
        held,
        .{ .anchor = anchor, .opens = measure.opens, .room = measure.room },
    )) return true;

    const paren = emit.back_of(emitter, anchor) orelse return true;
    if (!emitter.tokens[paren].kind.eql(.{ .punctuation = .paren_close })) return true;

    const open = emitter.brackets.open_of(paren) orelse return true;

    if (list.parameters_fixed(emitter, .{ .close = paren, .open = open })) return true;

    return printed_columns(
        emitter,
        .{ .from = paren, .to = measure.stop },
    ) + 0 +
        measure.trailing - measure.led > measure.room;
}

fn union_wide_casted(
    emitter: *const Emitter,
    held: *const Union,
    bounds: struct { anchor: u32, opens: u32, room: u32 },
) bool {
    assert(bounds.anchor < emitter.count);
    assert(held.open < emitter.count);

    if (emitter.tokens[bounds.anchor].kind.eql(.{ .punctuation = .colon })) return false;
    if (unite.union_arrow_type(emitter, held.open)) return false;
    assert(bounds.opens < std.math.maxInt(u32));

    return printed_columns(emitter, .{ .from = bounds.opens, .to = held.open }) <= bounds.room;
}

fn union_listed_last(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    const frame = union_frame(emitter, pair.open);
    if (!union_itemed(frame.kind)) return false;
    if (frame.spread == null) return false;
    return frame.close == pair.close;
}

pub fn union_anchor(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (predicate_returned(emitter, open)) {
        const colon = predicate_colon_of(emitter, open) orelse open;

        assert(colon <= open);

        return colon;
    }

    return open;
}

pub fn union_typed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (core.memo_flag(emitter, .union_typed, open)) |answer| return answer;

    const typed = union_typed_scanned(emitter, open);

    core.memo_store_flag(emitter, .union_typed, open, typed);

    return typed;
}

fn union_typed_scanned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.policy.type_words.len == 0) return false;
    if (!union_typed_operand(emitter, open)) return false;

    if (emitter.tokens[open].is_punctuation(.assign)) {
        if (emitter.brackets.angles_at(open) > 0) return false;
    }

    if (emit.typing(emitter, union_head(emitter, open))) return true;
    if (tern.typed_frame(emitter)) return true;
    if (line.group_word(emitter, open)) return true;
    if (predicate_is(emitter, open)) return true;
    if (unite.union_arrow_type(emitter, open)) return true;
    if (union_paren(emitter, open)) return true;
    if (unite.union_listed(emitter, open)) return true;
    if (union_grouped(emitter, open)) return true;
    if (!emitter.tokens[open].kind.eql(.{ .punctuation = .colon })) return false;
    if (tern.ternary(emitter, open)) return false;
    return union_typed_colon(emitter, open);
}

fn union_grouped(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    return emit.roled(emitter, open, brace.role_type);
}

fn union_typed_operand(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const operand = line.coding(emitter, open) orelse return false;
    if (emit.roled(emitter, operand, brace.role_type)) return true;

    const led = line.word_is(emitter, operand, &.{ "&", "|" });
    if (!led) return false;

    const member = line.coding(emitter, operand) orelse return false;
    return emit.roled(emitter, member, brace.role_type);
}

fn union_typed_colon(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind.eql(.{ .punctuation = .colon }));

    if (index_framed(emitter, open)) return true;

    if (emitter.depth > 0) {
        if (type_framed(emitter, union_frame(emitter, open).open)) return true;
    }

    if (unite.union_tuple_typed(emitter, open)) return true;

    if (emitter.depth > 0) {
        if (union_frame(emitter, open).kind.eql(.{ .punctuation = .paren_open })) return true;
    }

    const identified = union_typed_bound(emitter, open);
    const headed = union_head(emitter, open);
    const exported = split.unsourced(emitter) and line.word_is(emitter, headed, &.{"export"});
    const head = if (exported) line.coding(emitter, headed) orelse headed else headed;

    if (emitter.policy.binder_words.len > 0) {
        if (identified) {
            if (line.word_is(emitter, head, emitter.policy.binder_words)) return true;
        }
    }

    if (identified) {
        if (words_contain(field_words, emitter.tokens[head].text(emitter.source))) return true;
    }

    if (emitter.depth > 0) {
        const frame = union_frame(emitter, open);

        if (frame.kind == .block_start) {
            if (semi.classed_head(emitter, frame.open)) {
                if (identified) return true;
            }
        }
    }

    const held = emit.back_of(emitter, open) orelse return false;
    return emitter.tokens[held].kind.eql(.{ .punctuation = .paren_close });
}

fn union_typed_bound(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = unite.union_binder(emitter, open) orelse return false;
    return emitter.tokens[held].kind == .identifier;
}

pub fn binary_wide(emitter: *const Emitter, bounds: struct { head: u32, last: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.last < emitter.count);

    const stop = bind.comment_stripped(emitter, .{ .head = bounds.head, .stop = bounds.last });
    if (link.header_fits(emitter, .{ .head = bounds.head, .stop = stop })) return false;

    if (split.unsourced(emitter)) {
        const extent: core.Extent = .{ .head = bounds.head, .stop = stop };
        const filled = link.header_filled(emitter, extent);

        if (filled) {
            if (!sole.binary_soled(emitter, extent)) return true;
        }
    }

    const seat = binary_seat(emitter, .{ .head = bounds.head, .stop = stop });
    const operated = seat != null or
        call.binary_operated(emitter, .{ .head = bounds.head, .stop = stop });
    const opens = if (operated) bounds.head else binary_origin(emitter, bounds.head);
    if (stop <= opens) return false;

    const trailing = run_trailing(emitter, .{ .head = bounds.head, .stop = stop }, seat);
    const spans, const leveled =
        binary_wide_spans(emitter, .{ .head = bounds.head, .opens = opens, .stop = stop }, seat);

    const measured = lead.run_shadowed(emitter, spans) orelse
        binary_measured(emitter, .{ .leveled = leveled, .spans = spans }, seat);

    const room = emitter.options.line_width;
    const width = printed_columns(emitter, .{ .from = spans, .to = stop }) + chain_widened(
        emitter,
        .{ .head = bounds.head, .stop = stop },
    );

    if (sole.binary_soled(emitter, .{ .head = bounds.head, .stop = stop })) {
        const soles = binary_soles(
            emitter,
            &.{
                .head = bounds.head,
                .levels = measured,
                .listed = binary_listed(emitter, seat),
                .opens = spans,
                .stop = stop,
                .trailing = trailing,
                .width = width,
            },
        );
        if (soles) |held| return held;
    }

    if (!emitter.policy.chain_simples) {
        if (!binary_fits(
            emitter,
            .{ .head = bounds.head, .levels = measured, .stop = stop },
        )) return false;
    }

    if (merge.negated_fits(
        emitter,
        .{ .level = measured, .seat = seat, .stop = stop },
    )) return false;

    const columns = measured * emitter.options.indent_width + width + trailing +
        tern.branch_run_columns(emitter, seat);

    return columns > room;
}

fn binary_wide_spans(
    emitter: *const Emitter,
    bounds: struct { head: u32, opens: u32, stop: u32 },
    seat: ?u32,
) struct { u32, u32 } {
    assert(bounds.opens < bounds.stop);
    assert(bounds.stop < emitter.count);
    assert(bounds.head < emitter.count);
    if (seat) |held| assert(held < emitter.count);

    const opened, const led = lead.spread(emitter, bounds.head) orelse
        .{ emitter.line_first, emitter.printed };

    const based = binary_seat_level(emitter, seat, led);
    const stepped = binary_wide_stepped(
        emitter,
        .{ .head = bounds.head, .opened = opened, .stop = bounds.stop },
        seat,
    );
    const owed = binary_owed(emitter, based == led);
    var worded = false;

    if (seat) |found| {
        worded = words_contain(wrapped_words, emitter.tokens[found].text(emitter.source));
    }

    var sequenced: ?u32 = null;

    if (seat) |held| {
        if (bind.sequence_seated_run(emitter, .{ .head = bounds.head, .open = held })) sequenced =
            held;
    }

    const seated = call.operand_seat(emitter, .{ .head = bounds.head, .stop = bounds.stop });
    if (seated) |found| return found;
    if (worded) return .{ seat.?, based + owed };
    if (sequenced) |open| return .{ open, based + owed };

    const counted = if (seat) |held| lead.wide_seated(emitter, held) else false;
    const levels = based + owed + @as(u32, @intFromBool(stepped and !counted));
    return .{ comment.spanned(emitter, .{ .opens = bounds.opens, .stop = bounds.stop }), levels };
}

fn binary_wide_stepped(
    emitter: *const Emitter,
    bounds: struct { head: u32, opened: u32, stop: u32 },
    seat: ?u32,
) bool {
    assert(bounds.head <= bounds.stop);
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    if (seat) |held| assert(held < emitter.count);
    assert(bounds.opened < std.math.maxInt(u32));

    const held = emitter.wrapped[emitter.wraps_owed -| 1];
    const guarded = held.wrap == .guarded or held.wrap == .nested or held.wrap == .ternary;
    const tested = guarded and bounds.stop < held.floor;
    const owing = emitter.wraps_owed > 0 and bounds.head <= held.close;
    const lined = held.start < emitter.line_first;
    const wrapped = owing and held.wrap != .paired and !tested and !lined and
        !wrap.condition_led(emitter, held.start);

    return clause.run_stepped(
        emitter,
        wrapped,
        seat,
        .{ .head = bounds.head, .opened = bounds.opened },
    );
}

fn binary_measured(emitter: *const Emitter, bounds: Measured, seat: ?u32) u32 {
    assert(bounds.spans < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(bounds.leveled < std.math.maxInt(u32));
    if (seat) |held| assert(held < emitter.count);

    if (bounds.spans == emitter.line_first) return @max(bounds.leveled, link.led_level(emitter));

    const level = link.led_argued(emitter, seat) orelse return bounds.leveled;
    return @max(bounds.leveled, level);
}

fn binary_seat_level(emitter: *const Emitter, seat: ?u32, led: u32) u32 {
    assert(emitter.depth <= brace.nest_depth_max);

    if (seat) |held| assert(held < emitter.count);
    assert(led < std.math.maxInt(u32));

    var framed = false;

    if (seat) |held| framed = held == line.frame(emitter).open;

    const headed = emitter.depth > 0 and split.headed(emitter, line.frame(emitter).open) and
        framed;

    const inset = (list.spreads(emitter) or headed) and framed;
    const based = if (inset) @max(led, line.frame(emitter).inset + 1) else led;

    if (headed) {
        const returned = @max(based, emitter.printed + spread_count(emitter));

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    assert(based < std.math.maxInt(u32));

    return based;
}

fn binary_soles(emitter: *const Emitter, bounds: *const BinarySoles) ?bool {
    assert(bounds.opens < emitter.count);
    assert(bounds.stop < emitter.count);
    assert(bounds.head < emitter.count);
    assert(bounds.levels < std.math.maxInt(u32));
    assert(bounds.width < std.math.maxInt(u32));
    assert(bounds.trailing < std.math.maxInt(u32));

    const extent: core.Extent = .{ .head = bounds.head, .stop = bounds.stop };
    const operator = binary_last(emitter, extent) orelse return false;
    const from, const steps =
        binary_tail(emitter, .{ .opens = bounds.opens, .operator = operator });
    const parting = forced.within(emitter, .{ .from = operator + 1, .to = bounds.stop });
    const opened = emitter.tokens[bounds.opens].text(emitter.source);
    const wrapped = words_contain(wrapped_words, opened);
    const trailing = if (wrapped) 0 else bounds.trailing;

    if (binary_soles_led(emitter, .{ .from = from, .operator = operator })) {
        if (parting) return true;

        return binary_soles_lined(
            emitter,
            .{ .operator = operator, .stop = bounds.stop, .trailing = trailing },
        );
    }

    const listed = @intFromBool(bounds.listed);
    const lined = emitter.policy.chain_simples and bounds.opens < emitter.line_first;
    const seated = (bounds.levels + @intFromBool(wrapped and !lined)) -| listed;
    const indent_width = emitter.options.indent_width;
    const room = emitter.options.line_width;

    if (operand_expanded(emitter, .{ .from = from, .operator = operator })) |ended| {
        const columns = printed_columns(emitter, .{ .from = ended, .to = bounds.stop });
        return seated * indent_width + columns + trailing > room;
    }

    if (operand_fits(
        emitter,
        .{ .from = from, .operator = operator },
        bounds.levels + steps,
    )) return null;
    if (parting) return true;

    if (operand_run_wide(
        emitter,
        .{ .from = from, .operator = operator },
        .{ .level = seated, .stop = bounds.stop, .trailing = trailing },
    )) |overflows| return overflows;

    if (binary_soles_tail(
        emitter,
        .{ .from = from, .operator = operator },
        .{ .level = seated, .stop = bounds.stop },
    )) |columns| return columns + trailing > room;

    const solid = operand_solid(emitter, .{ .from = from, .operator = operator });
    return solid and bounds.levels * indent_width + bounds.width + bounds.trailing > room;
}

fn binary_soles_tail(
    emitter: *const Emitter,
    operand: struct { from: u32, operator: u32 },
    bounds: struct { level: u32, stop: u32 },
) ?u32 {
    assert(operand.operator < emitter.count);
    assert(bounds.stop < emitter.count);

    const from = operand.from;
    const operator = operand.operator;
    const indent_width = emitter.options.indent_width;

    const ended, const deeper = if (operand_ended(
        emitter,
        .{ .from = from, .operator = operator },
    )) |ended|
        .{ ended, false }
    else if (unite.operand_membered(emitter, .{ .from = from, .operator = operator })) |dot|
        .{ dot, true }
    else if (operand_trailed(emitter, .{ .from = from, .operator = operator })) |trailed|
        .{ trailed, emit.is_dot(emitter, trailed) }
    else
        return null;

    const level = bounds.level + @intFromBool(deeper);
    const columns = printed_columns(emitter, .{ .from = ended, .to = bounds.stop });

    assert(level < std.math.maxInt(u32));
    assert(columns < std.math.maxInt(u32));

    return level * indent_width + columns;
}

fn operand_fits(
    emitter: *const Emitter,
    bounds: struct { from: u32, operator: u32 },
    level: u32,
) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.operator < emitter.count);
    assert(level < std.math.maxInt(u32));

    const columns = printed_columns(emitter, .{ .from = bounds.from, .to = bounds.operator }) +
        chain_widened(emitter, .{ .head = bounds.from, .stop = bounds.operator });
    const indent = level * emitter.options.indent_width + lead.ternary_align_columns(emitter);

    return indent + columns <= emitter.options.line_width;
}

fn binary_listed(emitter: *const Emitter, seat: ?u32) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    if (seat) |held| assert(held < emitter.count);

    const held = seat orelse return false;
    if (!list.spreads(emitter)) return false;
    return held == line.frame(emitter).open and list.calling(emitter, held);
}

fn binary_soles_led(emitter: *const Emitter, bounds: struct { from: u32, operator: u32 }) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.operator < emitter.count);

    if (emitter.line_first <= bounds.from) return false;
    if (emitter.line_first >= bounds.operator) return false;
    return unnested(emitter, .{ .from = emitter.line_first, .to = bounds.operator });
}

fn binary_soles_lined(
    emitter: *const Emitter,
    bounds: struct { operator: u32, stop: u32, trailing: u32 },
) bool {
    assert(emitter.line_first < bounds.operator);
    assert(bounds.stop < emitter.count);
    assert(bounds.trailing < std.math.maxInt(u32));

    const led = link.led_level(emitter) * emitter.options.indent_width;
    const room = emitter.options.line_width;

    const operand =
        printed_columns(emitter, .{ .from = emitter.line_first, .to = bounds.operator }) +
        chain_widened(emitter, .{ .head = emitter.line_first, .stop = bounds.operator });

    if (led + operand <= room) {
        const rest = printed_columns(emitter, .{ .from = emitter.line_first, .to = bounds.stop }) +
            chain_widened(emitter, .{ .head = emitter.line_first, .stop = bounds.stop });

        return led + rest + bounds.trailing > room;
    }

    const from = emitter.line_first;
    const ended = operand_ended(emitter, .{ .from = from, .operator = bounds.operator }) orelse
        operand_linked(emitter, .{ .from = from, .operator = bounds.operator }) orelse
        return true;
    return led + printed_columns(
        emitter,
        .{ .from = ended, .to = bounds.stop },
    ) + bounds.trailing > room;
}

fn binary_fits(emitter: *const Emitter, bounds: struct { head: u32, levels: u32, stop: u32 }) bool {
    assert(bounds.head <= bounds.stop);
    assert(bounds.stop < emitter.count);
    assert(bounds.levels < std.math.maxInt(u32));

    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const count = binary_ranked(
        emitter,
        .{ .head = bounds.head, .stop = bounds.stop },
        &ranks,
    ) orelse return false;
    var least: u32 = std.math.maxInt(u32);

    for (ranks[0..count]) |held| least = @min(least, held[1]);

    const indent = bounds.levels * emitter.options.indent_width;
    const room = emitter.options.line_width;
    var from = bounds.head;

    for (ranks[0..count]) |held| {
        const operator, const rank = held;

        if (rank != least) continue;

        if (from < operator) {
            if (indent + printed_columns(
                emitter,
                .{ .from = from, .to = operator },
            ) > room) return false;
        }

        from = emit.ahead_of(emitter, operator) orelse return false;
    }

    if (from > bounds.stop) return true;
    return indent + printed_columns(emitter, .{ .from = from, .to = bounds.stop }) <= room;
}

pub fn binary_last(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const count = binary_ranked(emitter, extent, &ranks) orelse return null;

    assert(count > 0);

    const root, const rank = ranks[0];
    var rooted = true;

    for (ranks[1..count]) |held| {
        if (held[1] <= rank) rooted = false;
    }

    if (rooted) return root;

    var least: u32 = std.math.maxInt(u32);

    for (ranks[0..count]) |held| least = @min(least, held[1]);

    var loosest: ?u32 = null;
    var loosest_count: u32 = 0;

    for (ranks[0..count]) |held| {
        if (held[1] != least) continue;

        if (loosest == null) loosest = held[0];

        loosest_count += 1;
    }

    if (loosest_count == 1) return loosest;
    assert(ranks[count - 1][0] < std.math.maxInt(u32));

    return ranks[count - 1][0];
}

fn binary_lined(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    const opens = binary_origin(emitter, extent.head);
    if (extent.stop <= opens) return false;

    const width = printed_columns(
        emitter,
        .{ .from = opens, .to = extent.stop },
    ) + chain_widened(emitter, extent);

    if (!binary_fits(
        emitter,
        .{ .head = extent.head, .levels = emitter.printed + 1, .stop = extent.stop },
    )) return false;

    const indent = emitter.printed * emitter.options.indent_width;
    return indent + width + 1 > emitter.options.line_width;
}

fn operand_solid(emitter: *const Emitter, bounds: struct { from: u32, operator: u32 }) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.operator < emitter.count);

    var scan = bounds.from;

    while (scan < bounds.operator) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or kind == .block_start;

        if (opens) {
            const close = join.closing_of(emitter, scan) orelse return false;
            if (emit.ahead_of(emitter, scan) != close) return false;
        }
    }

    return true;
}

fn operand_expanded(emitter: *const Emitter, bounds: struct { from: u32, operator: u32 }) ?u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.operator < emitter.count);

    const ended = operand_ended(
        emitter,
        .{ .from = bounds.from, .operator = bounds.operator },
    ) orelse return null;
    const last = emit.back_of(emitter, ended) orelse return null;
    if (emitter.tokens[last].kind != .block_end) return null;

    const open = emitter.brackets.open_of(last) orelse return null;
    const first = emit.ahead_of(emitter, open) orelse return null;
    if (first >= last) return null;
    if (!body.parts_at(emitter, .{ .position = first, .previous = open })) return null;
    return ended;
}

fn operand_trailed(emitter: *const Emitter, bounds: struct { from: u32, operator: u32 }) ?u32 {
    assert(bounds.from < bounds.operator);
    assert(bounds.operator < emitter.count);

    if (!split.unsourced(emitter)) return null;

    var scan = emit.back_of(emitter, bounds.operator) orelse return null;

    for (0..operand_link_max) |_| {
        if (scan <= bounds.from) return null;

        const kind = emitter.tokens[scan].kind;

        if (walk.is_close(kind)) {
            return operand_ended(emitter, .{ .from = bounds.from, .operator = scan + 1 });
        }

        if (emit.is_dot(emitter, scan)) {
            if (link.member_grouped(emitter, scan)) return scan;
        } else {
            const bang = walk.eql(emitter.tokens[scan].text(emitter.source), "!");
            const linked = bang or kind == .identifier;
            if (!linked) return null;
        }

        scan = emit.back_of(emitter, scan) orelse return null;
    }

    return null;
}

fn operand_linked(emitter: *const Emitter, bounds: struct { from: u32, operator: u32 }) ?u32 {
    assert(bounds.from < bounds.operator);
    assert(bounds.operator < emitter.count);

    if (!split.unsourced(emitter)) return null;

    var dot: ?u32 = null;
    var scan = emit.back_of(emitter, bounds.operator) orelse return null;

    for (0..operand_link_max) |_| {
        if (scan <= bounds.from) return null;
        if (walk.is_close(emitter.tokens[scan].kind)) break;

        const dotted = emit.is_dot(emitter, scan);

        if (dotted) dot = scan;

        const linked = dotted or emitter.tokens[scan].kind == .identifier;
        if (!linked) return null;

        scan = emit.back_of(emitter, scan) orelse return null;
    }

    const held = dot orelse return null;
    return if (link.member_grouped(emitter, held)) held else null;
}

fn operand_ended(emitter: *const Emitter, bounds: struct { from: u32, operator: u32 }) ?u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.operator < emitter.count);

    const back = emit.back_of(emitter, bounds.operator) orelse return null;
    if (back <= bounds.from) return null;

    const end = if (emitter.tokens[back].kind == .comment)
        emitter.brackets.code_before(back) orelse return null
    else
        back;

    assert(end <= back);

    if (end <= bounds.from) return null;
    if (!walk.is_close(emitter.tokens[end].kind)) return null;

    const open = emitter.brackets.open_of(end) orelse return null;
    if (open < bounds.from) return null;
    if (emit.ahead_of(emitter, open) == end) return null;
    return merge.cast_ended(emitter, .{ .open = open, .close = end }) orelse end;
}

fn unnested(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan < bounds.to) {
        const skipped = tmpl.template_body(emitter, scan) orelse jsx_body(emitter, scan);

        if (skipped) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or kind == .block_start;
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return false;

            depth -= 1;
        } else {}

        scan += 1;
    }

    return true;
}

fn operand_run_wide(
    emitter: *const Emitter,
    bounds: struct { from: u32, operator: u32 },
    seat: struct { level: u32, stop: u32, trailing: u32 },
) ?bool {
    assert(bounds.from < emitter.count);
    assert(bounds.operator <= seat.stop);
    assert(seat.stop < emitter.count);

    var from = bounds.from;
    var level = seat.level;
    var operator = bounds.operator;
    var overflows: ?bool = null;

    for (0..binary_operator_max) |_| {
        if (overflows != null) {
            if (operand_enclosed(emitter, .{ .from = from, .operator = operator })) |inner| {
                from = inner[0];
                operator = inner[1];
            }
        }

        const held = operand_run_last(
            emitter,
            .{ .from = from, .operator = operator },
        ) orelse break;

        assert(held > from);

        level += 1;

        const columns = printed_columns(emitter, .{ .from = held, .to = seat.stop });
        const taken = level * emitter.options.indent_width + columns + seat.trailing;

        overflows = taken > emitter.options.line_width;
        from = held;

        if (overflows == false) return false;
    }

    if (overflows == null) return null;

    const closed = operand_run_closed(
        emitter,
        &.{
            .from = from,
            .level = level,
            .operator = operator,
            .stop = seat.stop,
            .trailing = seat.trailing,
        },
    );

    return closed orelse true;
}

fn operand_run_closed(emitter: *const Emitter, run: *const OperandRun) ?bool {
    assert(run.from < emitter.count);
    assert(run.operator <= run.stop);
    assert(run.stop < emitter.count);

    if (operand_fits(
        emitter,
        .{ .from = run.from, .operator = run.operator },
        run.level,
    )) return null;

    const indent_width = emitter.options.indent_width;
    const room = emitter.options.line_width;

    if (operand_ended(emitter, .{ .from = run.from, .operator = run.operator })) |ended| {
        const columns = printed_columns(emitter, .{ .from = ended, .to = run.stop });
        return run.level * indent_width + columns + run.trailing > room;
    }

    const dot = unite.operand_membered(
        emitter,
        .{ .from = run.from, .operator = run.operator },
    ) orelse return null;

    const columns = printed_columns(emitter, .{ .from = dot, .to = run.stop });
    return (run.level + 1) * indent_width + columns + run.trailing > room;
}

fn operand_enclosed(
    emitter: *const Emitter,
    bounds: struct { from: u32, operator: u32 },
) ?struct { u32, u32 } {
    assert(bounds.from < emitter.count);
    assert(bounds.operator < emitter.count);

    if (!emitter.tokens[bounds.from].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, bounds.from) orelse return null;
    if (emit.ahead_of(emitter, close) != bounds.operator) return null;

    const inner = emit.ahead_of(emitter, bounds.from) orelse return null;
    if (inner == close) return null;
    return .{ inner, close };
}

fn operand_run_last(emitter: *const Emitter, bounds: struct { from: u32, operator: u32 }) ?u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.operator < emitter.count);

    const end = emit.back_of(emitter, bounds.operator) orelse return null;
    if (end <= bounds.from) return null;

    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const count = binary_ranked(emitter, .{ .head = bounds.from, .stop = end }, &ranks) orelse
        return null;
    var least: u32 = std.math.maxInt(u32);

    for (ranks[0..count]) |held| least = @min(least, held[1]);

    var index = count;
    var tightest: ?u32 = null;

    while (index > 0) {
        index -= 1;

        if (ranks[index][1] == least) {
            tightest = ranks[index][0];

            break;
        }
    }

    const held = tightest orelse return null;
    const after = emit.ahead_of(emitter, held) orelse return null;
    if (after > end) return null;
    return after;
}

fn binary_tail(emitter: *const Emitter, bounds: TailAt) struct { u32, u32 } {
    assert(bounds.opens < emitter.count);
    assert(bounds.operator < emitter.count);

    const held: struct { u32, u32 } = .{ bounds.opens, 0 };
    const end = emit.back_of(emitter, bounds.operator) orelse return held;
    if (end <= bounds.opens) return held;
    if (!emitter.tokens[bounds.opens].is_punctuation(.paren_open)) return held;
    if (join.closing_of(emitter, bounds.opens) != end) return held;

    const value = binary_assigned_value(emitter, .{ .close = end, .opens = bounds.opens }) orelse
        return held;
    if (own.tail_called(emitter, .{ .close = end, .value_at = value })) return held;
    return .{ value, 1 };
}

fn binary_assigned_value(emitter: *const Emitter, bounds: struct { close: u32, opens: u32 }) ?u32 {
    assert(bounds.opens < bounds.close);
    assert(bounds.close < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.opens + 1;

    while (scan < bounds.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const opened = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opened) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (binary_assigned_equals(emitter, scan)) return emit.ahead_of(emitter, scan);
        } else {}
    }

    return null;
}

fn binary_assigned_equals(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (!token.is_punctuation(.assign)) return false;
    return walk.eql(token.text(emitter.source), "=");
}

fn binary_origin(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var opens = head;

    for (0..chain_scan_max) |_| {
        const before = emit.back_of(emitter, opens) orelse break;
        const token = emitter.tokens[before];

        if (walk.is_close(token.kind)) {
            if (token.kind != .block_end) {
                if (edge.header_closed(emitter, .{ .after = opens, .close = before })) break;

                opens = emitter.brackets.open_of(before) orelse break;

                continue;
            }
        }

        if (binary_origin_stops(emitter, before)) break;

        opens = before;
    }

    assert(opens <= head);

    return opens;
}

fn binary_origin_stops(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (walk.is_open(token.kind)) return true;
    if (walk.is_close(token.kind)) return true;
    if (token.kind == .comment) return true;
    if (token.is_punctuation(.colon)) return true;
    if (token.is_punctuation(.comma)) return true;
    return token.is_punctuation(.semicolon);
}

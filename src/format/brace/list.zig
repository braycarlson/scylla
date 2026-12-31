const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../../syntax.zig").Token;
const access = @import("access.zig");
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const classed = @import("../text.zig").classed;
const clause = @import("clause.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const destructure = @import("destructure.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const ir = @import("../ir.zig");
const hug = @import("hug.zig");
const join = @import("join.zig");
const lead = @import("lead.zig");
const jsx = @import("jsx.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const measure = @import("measure.zig");
const own = @import("own.zig");
const returns = @import("returns.zig");
const semi = @import("semi.zig");
const sole = @import("sole.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const versioned = @import("../text.zig").versioned;
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;

const Elements = struct {
    angles: u32,
    commas: u32,
    found: bool,
    templates: bool,
    previous: u32,
};

const ListItem = struct {
    from: u32,
    to: u32,
};

const ListLevel = struct {
    items: [core.list_item_max]ListItem,
    count: u32,
    index: u32,
    writer: ListWriter,
};

const ListWriter = struct {
    scan: u32,
    to: u32,
    offset: u32,
    tight: bool,
};

const TypeEnd = struct {
    angles: u32,
    depth: u32,
    end: u32,
    owed: u32,
    pending: u32,
};

const TypeEndStep = enum {
    advanced,
    ended,
    refused,
};

const ParameterComment = enum { breaks, inlined, none };
const TokenAt = struct { close: u32, position: u32, scan: u32 };
const SoleArrow = struct { arrow: u32, open: u32 };

const PatternEnd = struct {
    close: u32,
    tested_close: ?u32,
};

const arrow_comment_max: u32 = 8;
const cast_type_scan_max: u32 = 64;
const cast_joints: []const []const u8 = &.{ "|", "&", "." };
const cast_links: []const []const u8 = &.{ "|", "&", ".", "=>" };
const cast_type_words: []const []const u8 = &.{ "as", "satisfies", "extends" };
const operand_scan_max: u32 = 256;

const paren_values: []const []const u8 = &.{
    "!",
    "+",
    "-",
    "=",
    "delete",
    "return",
    "throw",
    "typeof",
    "void",
    "yield",
    "~",
};

const paren_signs: []const []const u8 = &.{ "+", "-" };
const unary_word_list: []const []const u8 = &.{ "delete", "typeof", "void" };
const declared_words: []const []const u8 = &.{ "const", "let", "var" };
const define_scan_max: u32 = 512;
const index_edge_columns: u32 = 3;
const mapped_modifier_max: u32 = 2;
const mapped_comment_max: u32 = 8;
const mapped_modifiers: []const []const u8 = &.{ "+", "-", "readonly" };
const mapped_words: []const []const u8 = &.{ "as", "in" };
const member_heads: []const []const u8 = &.{ "class", "interface" };
const member_scan_max: u32 = 4096;

const member_modifiers: []const []const u8 = &.{
    "*",
    "abstract",
    "async",
    "declare",
    "get",
    "override",
    "private",
    "protected",
    "public",
    "readonly",
    "set",
    "static",
};

const list_nest_max: u32 = 8;

pub const parameter_modifiers: []const []const u8 = &.{
    "override",
    "private",
    "protected",
    "public",
    "readonly",
};

pub const signature_body_scan_max: u32 = 256;
const signature_head_scan_max: u32 = 256;
const signature_tail_columns: u32 = 3;
const test_paren_columns: u32 = 2;
const type_return_scan_max: u32 = 256;

const signature_owed: []const []const u8 = &.{
    "abstract",
    "asserts",
    "extends",
    "in",
    "infer",
    "is",
    "keyof",
    "new",
    "readonly",
    "typeof",
};

const signature_heads: []const []const u8 = &.{
    "*",
    "abstract",
    "async",
    "declare",
    "export",
    "function",
    "get",
    "override",
    "private",
    "protected",
    "public",
    "set",
    "static",
};

const comment_skip_max: u32 = 256;
const cast_words: []const []const u8 = &.{ "as", "satisfies" };
const cast_stops: []const []const u8 = &.{ "?", "=>", ",", "=" };
const numeric_words: []const []const u8 = &.{ ",", "-", "+" };

const arrow_stops: []const []const u8 = &.{
    "|",
    "&",
    ".",
    ">",
    "]",
    ")",
    "is",
    "asserts",
    "typeof",
    "unique",
};

const arrow_openers: []const []const u8 = &.{ "{", ",", ";" };
const cast_lookup_max: u32 = 16;
const chain_head_max: u32 = 64;
const template_tag_scan_max: u32 = 16;
const slight_words: []const []const u8 = &.{ "false", "null", "this", "true", "undefined" };

pub fn membered(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (!emitter.tokens[position].is_punctuation(.comma)) return false;

    const frame = line.frame(emitter);
    if (frame.kind != .block_start) return false;
    if (!type_membered(emitter, frame.open)) return false;
    return !angled(emitter, position);
}

pub fn type_membered(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.depth == 0) return false;
    if (emitter.tokens[open].kind != .block_start) return false;
    if (span.type_framed(emitter, open)) return true;
    if (!emitter.typed) return signature_interface(emitter, open);

    const held = comment.back(emitter, open) orelse return false;
    const token = emitter.tokens[held];
    return token.kind == .identifier or closes_angle(token.text(emitter.source));
}

pub fn membered_interface(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!membered(emitter, position)) return false;

    assert(emitter.depth > 0);

    return signature_interface(emitter, line.frame(emitter).open);
}

fn signature_typed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;

    assert(close > open);

    if (walk.eql(emitter.tokens[after].text(emitter.source), "=>")) {
        const typed = emit.ahead_of(emitter, after) orelse return false;
        return returned_typed(emitter, typed);
    }

    if (!bind.binding(emitter, open)) return false;

    const held = emit.word_before(emitter, open) orelse return false;
    return line.word_is(emitter, held, emitter.policy.construct_words);
}

pub fn returned_typed(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.roles.len == emitter.count);

    if (!emit.roled(emitter, head, brace.role_type)) return false;
    return !call.cast_bodied(emitter, head);
}

pub fn generator_paren(emitter: *const Emitter, star: u32) bool {
    assert(star < emitter.count);

    if (!walk.eql(emitter.tokens[star].text(emitter.source), "*")) return false;

    const held = emit.back_of(emitter, star) orelse return false;

    assert(held < star);

    return walk.eql(emitter.tokens[held].text(emitter.source), "function");
}

pub fn signature_paren(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (signature_typed(emitter, open)) return true;

    const before = comment.back(emitter, open) orelse return false;
    const text = emitter.tokens[before].text(emitter.source);

    assert(before < open);

    if (closes_angle(text)) {
        if (emitter.brackets.angles_at(before) > 0) {
            if (wrap.cast_open(emitter, before) == null) return true;
            return !wrap.cast_paren(emitter, open);
        }
    }

    const frame = line.frame(emitter);
    const membered_frame = emitter.depth > 0 and signature_interface(emitter, frame.open);
    const framed = emitter.depth > 0 and span.type_framed(emitter, frame.open);
    const typed = emitter.typed or framed or membered_frame;
    if (!typed) return false;

    const kind = emitter.tokens[before].kind;
    if (kind == .block_start) return true;
    if (kind.eql(.{ .punctuation = .semicolon })) return true;
    if (!kind.eql(.{ .punctuation = .comma })) return false;
    return !signature_tupled(emitter, open);
}

fn signature_tupled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const tuple = bind.enclosing_open(emitter, open) orelse return false;
    if (!emitter.tokens[tuple].is_punctuation(.bracket_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return true;

    return !walk.eql(emitter.tokens[after].text(emitter.source), "=>");
}

fn signature_interface(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth > 0);

    const word = body.declared_word(emitter, open) orelse return false;
    return walk.eql(emitter.tokens[word].text(emitter.source), "interface");
}

pub fn pattern_rested(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[close].is_punctuation(.paren_close)) return false;

    if (emitter.brackets.open_of(close)) |open| {
        if (join.coded_before(emitter, open)) |held| {
            if (walk.eql(emitter.tokens[held].text(emitter.source), "?")) return false;
        }
    }

    return bind.rested_run(emitter, close);
}

pub fn comments_only(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    const kind = emitter.tokens[pair.open].kind;
    const opens = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
    if (!opens) return false;
    return commented_alone(emitter, pair);
}

pub fn commented_alone(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (pair.close <= pair.open + 1) return false;

    var commented = false;

    for (pair.open + 1..pair.close) |scan| {
        const token = emitter.tokens[scan];

        if (token.kind == .comment) {
            commented = true;

            continue;
        }

        if (token.kind == .newline) continue;
        if (token.length == 0) continue;
        return false;
    }

    return commented;
}

pub fn arguments_commented(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!spread_commented(emitter, pair)) return false;

    const headed = hug.argument_bodied(emitter, pair) orelse return true;

    return spread_commented(emitter, .{ .close = headed, .open = pair.open });
}

pub fn spread_commented(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        if (tmpl.template_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (walk.is_open(kind)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (spread_comment_at(emitter, .{ .open = pair.open, .scan = scan })) return true;
        } else {}
    }

    return false;
}

fn spread_comment_at(emitter: *const Emitter, bounds: struct { open: u32, scan: u32 }) bool {
    assert(bounds.open < bounds.scan);
    assert(bounds.scan < emitter.count);

    const token = emitter.tokens[bounds.scan];
    if (token.kind != .comment) return false;

    if (jsx.comment_held(emitter, bounds.scan)) return false;
    if (tagged_comment(emitter, bounds.scan)) return false;

    const held = emit.word_before(emitter, bounds.scan) orelse return false;
    const coded = comment.back(emitter, bounds.scan) orelse return false;
    if (walk.eql(emitter.tokens[coded].text(emitter.source), "=>")) return false;

    if (!std.mem.startsWith(u8, token.text(emitter.source), "//")) {
        if (annotated_comment(emitter, bounds.scan)) return false;
        if (branch_comment(emitter, bounds.scan)) return false;

        const after = emit.ahead_of(emitter, bounds.scan) orelse return false;
        if (inline_comment_barred(emitter, after)) return false;

        if (std.mem.findScalar(u8, token.text(emitter.source), '\n') == null) {
            if (inline_comment_parted(emitter, bounds.scan)) return false;
        }

        return body.parts_at(emitter, .{ .position = after, .previous = bounds.scan });
    }

    if (held <= bounds.open) return false;
    return !body.parts_at(emitter, .{ .position = bounds.scan, .previous = held });
}

fn angled(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    return emitter.brackets.angles_at(position) > 0;
}

pub fn importing(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.list_groups) return null;
    if (emitter.tokens[position].kind != .block_start) return null;

    var led = false;

    if (emit.word_before(emitter, position)) |held| {
        led = line.word_is(emitter, held, emitter.policy.list_leads);
    }

    const worded = line.word_is(emitter, emitter.line_first, emitter.policy.list_words);
    if (!worded) return null;
    if (!led) return null;

    if (emitter.depth > 0) {
        if (line.frame(emitter).kind != .block_start) return null;
    }

    const close = emit.closing(emitter, position) orelse return null;

    assert(close > position);

    if (!importing_names(emitter, .{ .close = close, .position = position })) return null;
    if (!importing_fits(emitter, .{ .close = close, .position = position })) return null;
    return close;
}

fn importing_names(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    const lone = emitter.policy.chain_simples and !separated(emitter, cursor);
    var names: u32 = 0;

    for (cursor.position + 1..cursor.close) |index| {
        const scan: u32 = @intCast(index);
        const kind = emitter.tokens[scan].kind;
        const nested = kind == .block_start or kind == .block_end;
        const commented = emitter.policy.chain_simples and kind == .comment;

        if (commented) {
            if (comment_leads(emitter, .{ .close = cursor.close, .mark = scan })) return false;
            if (emit.ahead_of(emitter, scan) == cursor.close) return false;
        }

        const texted = lone and kind == .string;
        const worded = kind == .identifier or kind == .keyword or texted;
        const plain = worded or kind == .newline or kind.eql(.{ .punctuation = .comma });
        const allowed = nested or commented or plain;
        if (!allowed) return false;

        names += @intFromBool(worded);
    }

    return names > 0;
}

fn importing_fits(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    var item = cursor.position + 1;

    while (item < cursor.close) {
        const stop = parted_at(emitter, .{ .close = cursor.close, .from = item });

        assert(stop >= item);

        if (item < stop) {
            const held = emit.list_depth(emitter, .{ .from = item, .to = stop });
            const deep = held > 2;
            if (deep) return false;
        }

        item = stop + 1;
    }

    return true;
}

pub fn separated(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    for (cursor.position + 1..cursor.close) |index| {
        const scan: u32 = @intCast(index);
        if (!emitter.tokens[scan].is_punctuation(.comma)) continue;
        if (emit.ahead_of(emitter, scan) != cursor.close) return true;
    }

    return false;
}

fn parameter_expands(emitter: *const Emitter, paren: u32) bool {
    assert(paren < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (pattern_constructing(emitter, paren)) return true;
    return setter_parameters(emitter, paren);
}

fn parameter_type_expanded(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const paren = emit.back_of(emitter, pair.open) orelse return false;
    if (!parameter_expands(emitter, paren)) return false;

    const colon = emit.ahead_of(emitter, pair.close) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const typed = emit.ahead_of(emitter, colon) orelse return false;
    if (emitter.tokens[typed].kind != .block_start) return false;
    return call.object_parted(emitter, typed);
}

fn parameter_return_parted(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    const paren = parameter_sole_paren(emitter, open) orelse return false;
    const close = join.closing_of(emitter, paren) orelse return false;
    if (!parameter_hugs(emitter, .{ .close = close, .open = paren })) return false;
    if (wide.element_count(emitter, .{ .close = close, .open = paren }) != 1) return false;

    const colon = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const angle = parameter_return_angle(emitter, colon) orelse return false;
    const head = emit.ahead_of(emitter, angle) orelse return false;
    const shut = join.angle_close(emitter, angle) orelse return false;
    if (join.angle_hugged(emitter, .{ .close = shut, .head = head })) return false;
    return join.angle_return_wide(emitter, angle);
}

fn parameter_return_angle(emitter: *const Emitter, colon: u32) ?u32 {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    var scan = emit.ahead_of(emitter, colon) orelse return null;

    for (0..core.angle_depth_max) |_| {
        if (emitter.tokens[scan].kind != .identifier) return null;
        if (!emit.roled(emitter, scan, brace.role_type)) return null;

        const after = emit.ahead_of(emitter, scan) orelse return null;
        if (walk.eql(emitter.tokens[after].text(emitter.source), "<")) return after;
        if (!emit.is_dot(emitter, after)) return null;

        scan = emit.ahead_of(emitter, after) orelse return null;
    }

    return null;
}

fn parameter_sole_paren(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    var held = emit.back_of(emitter, open) orelse return null;
    if (emitter.tokens[held].is_punctuation(.paren_open)) return held;
    if (!emitter.tokens[held].is_punctuation(.colon)) return null;

    held = emit.back_of(emitter, held) orelse return null;

    if (walk.eql(emitter.tokens[held].text(emitter.source), "?")) {
        held = emit.back_of(emitter, held) orelse return null;
    }

    if (emitter.tokens[held].kind != .identifier) {
        held = emitter.brackets.open_of(held) orelse return null;
    }

    const paren = emit.back_of(emitter, held) orelse return null;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return null;
    return paren;
}

pub fn pattern_broken(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[pair.open].kind != .block_start) return false;

    var assigned: ?u32 = null;

    if (emit.ahead_of(emitter, pair.close)) |held| {
        if (walk.eql(emitter.tokens[held].text(emitter.source), "=")) assigned = held;
    }

    if (parameter_return_parted(emitter, pair.open)) return true;
    if (parameter_type_expanded(emitter, pair)) return true;

    if (pattern_typing(emitter, .{ .close = pair.close, .position = pair.open })) |typing| {
        return !pattern_whole_fits(emitter, .{ .open = typing[0], .typed = typing[1] });
    }

    if (pattern_named(emitter, pair)) |end| return !pattern_line_fits(
        emitter,
        .{ .end = end, .open = pair.open },
    );

    if (pattern_parameter(emitter, pair)) |parameter| {
        return pattern_parameter_wide(emitter, pair, parameter);
    }

    if (pattern_declared(emitter, pair)) |equals| {
        if (destructure.broken(emitter, .{ .equals = equals, .pair = pair })) return true;
        return !pattern_left_fits(emitter, .{ .equals = equals, .pair = pair });
    }

    const equals = assigned orelse return false;
    if (emit.roled(emitter, pair.open, brace.role_type)) return false;
    if (!bind.pattern_complex(emitter, pair, true)) return false;
    if (destructure.broken(emitter, .{ .equals = equals, .pair = pair })) return true;
    return !pattern_fits_to(emitter, pair, true);
}

pub fn pattern_tail(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;

    const seated = emitter.tokens[head].kind == .newline;
    const open = if (seated) emitter.brackets.code_after(head) orelse return null else head;
    if (emitter.tokens[open].kind != .block_start) return null;
    if (!bind.binding(emitter, open)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    const pair: core.Pair = .{ .close = close, .open = open };
    const parameter = pattern_parameter(emitter, pair) orelse return null;
    if (!pattern_parameter_wide(emitter, pair, parameter)) return null;
    return close;
}

fn pattern_hugged(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    const paren = emit.back_of(emitter, pair.open) orelse return null;
    const signed = pattern_signed(emitter, .{ .head = pair.open, .shut = pair.close }) or
        pattern_defaulted(emitter, paren);

    if (!signed) return null;
    if (!pattern_paren(emitter, paren)) return null;

    const colon = emit.ahead_of(emitter, pair.close) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;

    const typed = emit.ahead_of(emitter, colon) orelse return null;
    if (emitter.tokens[typed].kind != .block_start) return null;

    const shut = join.closing_of(emitter, typed) orelse return null;
    const closed = join.closing_of(emitter, paren) orelse return null;
    const after = emit.ahead_of(emitter, shut);

    assert(shut > typed);

    if (after == closed) return typed;

    const held = after orelse return null;

    if (pattern_default_open(emitter, held) != null) {
        if (pattern_defaulted(emitter, paren)) return typed;
    }

    const last = default_hugged(emitter, held) orelse return null;
    if (emit.ahead_of(emitter, last) == closed) return typed;
    return null;
}

fn pattern_paren(emitter: *const Emitter, paren: u32) bool {
    assert(paren < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (signature_headed(emitter, paren)) return true;
    return arrow_assigned(emitter, paren);
}

fn default_hugged(emitter: *const Emitter, assign: u32) ?u32 {
    assert(assign < emitter.count);

    if (!emitter.tokens[assign].is_punctuation(.assign)) return null;

    const value = emit.ahead_of(emitter, assign) orelse return null;
    const token = emitter.tokens[value];

    assert(value > assign);

    if (token.kind == .identifier) return value;

    const bracketed = token.kind == .block_start or token.is_punctuation(.bracket_open);
    const shut = join.closing_of(emitter, value) orelse return null;

    if (!bracketed) return null;
    if (emit.ahead_of(emitter, value) != shut) return null;
    return shut;
}

fn arrow_assigned(emitter: *const Emitter, paren: u32) bool {
    assert(paren < emitter.count);

    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return false;

    var before = emit.back_of(emitter, paren) orelse return false;

    if (walk.eql(emitter.tokens[before].text(emitter.source), "async")) {
        before = emit.back_of(emitter, before) orelse return false;
    }

    assert(before < paren);

    const close = join.closing_of(emitter, paren) orelse return false;
    const arrow_typed = own.arrow_typed_ahead(emitter, close) != null;
    if (!arrow_typed) return false;
    return emitter.tokens[before].is_punctuation(.assign);
}

pub fn pattern_type_joined(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    const typing = pattern_typing(emitter, .{ .close = frame.close, .position = frame.open }) orelse
        return false;
    const pattern, const typed = typing;

    assert(pattern <= emitter.count);

    if (typed != frame.open) return false;
    return pattern_whole_fits(emitter, .{ .open = pattern, .typed = typed });
}

pub fn pattern_typing(emitter: *const Emitter, cursor: core.Cursor) ?struct { u32, u32 } {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    if (emitter.tokens[cursor.position].kind != .block_start) return null;
    if (pattern_hugged(
        emitter,
        .{ .close = cursor.close, .open = cursor.position },
    )) |typed| return .{ cursor.position, typed };

    const colon = emit.back_of(emitter, cursor.position) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;

    const shut = emit.back_of(emitter, colon) orelse return null;
    if (emitter.tokens[shut].kind != .block_end) return null;

    const pattern = emitter.brackets.open_of(shut) orelse return null;
    const paren = emit.back_of(emitter, pattern) orelse return null;

    assert(pattern < shut);

    if (pattern_hugged(
        emitter,
        .{ .close = shut, .open = pattern },
    ) != cursor.position) return null;
    if (parameter_expands(emitter, paren)) return null;
    return .{ pattern, cursor.position };
}

fn pattern_default_close(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const paren = emit.back_of(emitter, open) orelse return null;
    if (!pattern_defaulted(emitter, paren)) return null;
    return join.closing_of(emitter, open);
}

fn pattern_whole_fits(emitter: *const Emitter, bounds: struct { open: u32, typed: u32 }) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.typed < emitter.count);

    if (mapped_expanded(emitter, bounds.typed)) return false;

    if (pattern_default_close(emitter, bounds.open)) |close| {
        const pair: core.Pair = .{ .close = close, .open = bounds.open };
        const parameter = pattern_parameter(emitter, pair) orelse return false;
        return !pattern_parameter_wide(emitter, pair, parameter);
    }

    const shut = join.closing_of(emitter, bounds.typed) orelse return false;
    const end = emit.ahead_of(emitter, shut) orelse return false;

    return pattern_line_fits(emitter, .{ .end = end, .open = bounds.open });
}

pub fn signature_body_reach(emitter: *const Emitter, stop: u32) u32 {
    assert(stop < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[stop].kind == .block_start) return body_reach(emitter, stop);
    if (!walk.eql(emitter.tokens[stop].text(emitter.source), "=>")) return stop;

    const open = emit.ahead_of(emitter, stop) orelse return stop;
    if (emitter.tokens[open].kind != .block_start) return stop;

    const end = body_reach(emitter, open);
    if (end == open) return open;

    const after = emit.ahead_of(emitter, end) orelse return end;
    if (!line.word_is(emitter, after, &.{ ",", ";" })) return end;
    return after;
}

fn pattern_line_fits(emitter: *const Emitter, bounds: struct { end: u32, open: u32 }) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.end < emitter.count);

    const led = join.line_lead(emitter, bounds.open);
    const from = if (led) |found| found[0] else emitter.line_first;
    const level = pattern_level(emitter, led);

    if (from > bounds.open) return false;

    var tail = bounds.end;

    if (default_hugged(emitter, bounds.end)) |last| {
        tail = emit.ahead_of(emitter, last) orelse bounds.end;
    }

    for (0..define_scan_max) |_| {
        const held = emit.ahead_of(emitter, tail) orelse break;
        const token = emitter.tokens[held];
        const arrow = walk.eql(token.text(emitter.source), "=>");
        const stops = token.kind == .block_start or token.is_punctuation(.semicolon) or arrow;

        if (stops) {
            const passed = returns.return_object_passed(
                emitter,
                .{ .end = bounds.end, .open = held },
                level,
            );

            if (passed) {
                tail = join.closing_of(emitter, held) orelse held;

                continue;
            }

            tail = signature_body_reach(emitter, held);

            break;
        }

        tail = held;

        if (walk.is_open(token.kind)) tail = join.closing_of(emitter, held) orelse held;
    }

    const room = level * emitter.options.indent_width + span.printed_columns(
        emitter,
        .{ .from = from, .to = tail },
    );
    return room <= emitter.options.line_width;
}

pub fn pattern_shared(emitter: *const Emitter, pair: core.Pair) ?struct { u32, bool } {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (emitter.tokens[pair.open].kind != .block_start) return null;
    if (!pattern_signed(emitter, .{ .head = pair.open, .shut = pair.close })) return null;

    const paren = emit.back_of(emitter, pair.open) orelse return null;
    const shut = join.closing_of(emitter, paren) orelse return null;
    const colon = emit.ahead_of(emitter, pair.close) orelse return null;
    const end = arrow_return_end(emitter, shut);
    const untyped = colon == shut or emitter.tokens[colon].is_punctuation(.assign);

    if (untyped) {
        if (emit.ahead_of(emitter, pair.open) == pair.close) return null;

        const last = end orelse return null;
        return .{ last, false };
    }

    if (pattern_paren(emitter, paren)) return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;

    const head = emit.ahead_of(emitter, colon) orelse return null;

    assert(head > colon);

    if (emitter.tokens[head].kind == .block_start) {
        const typed = join.closing_of(emitter, head) orelse return .{ shut, false };
        const after = emit.ahead_of(emitter, typed) orelse return .{ shut, false };
        const object = after == shut or emitter.tokens[after].is_punctuation(.assign);
        if (parameter_expands(emitter, paren)) return null;
        if (object) return .{ typed, true };
    }

    return .{ end orelse shut, false };
}

fn pattern_constructing(emitter: *const Emitter, paren: u32) bool {
    assert(paren < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const word = emit.word_before(emitter, paren) orelse return false;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "constructor")) return false;

    const brace_open = bind.enclosing_open(emitter, word) orelse return false;
    return semi.classed_head(emitter, brace_open);
}

fn arrow_return_end(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const colon = emit.ahead_of(emitter, close) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;
    if (tern.ternary(emitter, colon)) return null;

    const arrow = arrow_signature_end(emitter, close) orelse return null;

    assert(arrow > colon);

    return emit.back_of(emitter, arrow);
}

fn pattern_shared_end(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    if (!pattern_shared_type(emitter, open)) return null;

    const colon = emit.back_of(emitter, open) orelse return null;
    const shut = emit.back_of(emitter, colon) orelse return null;
    const pattern = emitter.brackets.open_of(shut) orelse return null;
    const paren = emit.back_of(emitter, pattern) orelse return null;
    const close = join.closing_of(emitter, paren) orelse return null;

    assert(paren < open);

    return arrow_return_end(emitter, close);
}

fn pattern_shared_type(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (emitter.tokens[open].kind != .block_start) return false;

    const colon = emit.back_of(emitter, open) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const shut = emit.back_of(emitter, colon) orelse return false;
    if (emitter.tokens[shut].kind != .block_end) return false;

    const pattern = emitter.brackets.open_of(shut) orelse return false;
    const shared = pattern_shared(emitter, .{ .close = shut, .open = pattern }) orelse return false;

    assert(pattern < shut);

    return shared[1];
}

pub fn pattern_shares(emitter: *Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.chain_owed <= core.wrap_depth_max);

    if (pattern_shared_end(emitter, emitter.closed.open)) |end| return pattern_owed(emitter, end);
    if (type_parameter_end(
        emitter,
        .{ .close = position, .open = emitter.closed.open },
    )) |end| return pattern_owed(emitter, end);

    const shared = pattern_shared(
        emitter,
        .{ .close = position, .open = emitter.closed.open },
    ) orelse return false;
    const end, const object = shared;

    if (object) {
        const colon = emit.ahead_of(emitter, position) orelse return false;
        const typed = emit.ahead_of(emitter, colon) orelse return false;

        emitter.shared = typed;

        return true;
    }

    return pattern_owed(emitter, end);
}

fn pattern_owed(emitter: *Emitter, end: u32) bool {
    assert(end < emitter.count);
    assert(emitter.chain_owed <= core.wrap_depth_max);

    if (emitter.chain_owed == core.wrap_depth_max) return false;

    emitter.chain_ends[emitter.chain_owed] = end;
    emitter.chain_owed += 1;

    return true;
}

pub fn pattern_named(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (emitter.tokens[pair.open].kind != .block_start) return null;
    if (!pattern_signed(emitter, .{ .head = pair.open, .shut = pair.close })) return null;

    const paren = emit.back_of(emitter, pair.open) orelse return null;
    if (!pattern_paren(emitter, paren)) return null;

    const colon = emit.ahead_of(emitter, pair.close) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;

    const head = emit.ahead_of(emitter, colon) orelse return null;
    if (emitter.tokens[head].kind == .block_start) return null;

    const shut = join.closing_of(emitter, paren) orelse return null;
    var scan = head;

    while (scan < shut) {
        const kind = emitter.tokens[scan].kind;
        const assigned = kind.eql(.{ .punctuation = .assign });

        if (assigned) {
            const level = emitter.brackets.angles_at(scan) == emitter.brackets.angles_at(paren);
            if (level) return scan;
        }

        assert(scan < emitter.count);

        if (walk.is_open(kind)) {
            scan = (join.closing_of(emitter, scan) orelse return null) + 1;
        } else {
            scan += 1;
        }
    }

    return shut;
}

pub fn signature_wide(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (constructor_parted(emitter, open)) return true;
    if (signature_typed(emitter, open)) return signature_type_wide(emitter, open);
    if (!signature_headed(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    if (emit.ahead_of(emitter, open) == close) return false;

    const colon = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;
    if (tern.ternary(emitter, colon)) return false;

    const head = emit.ahead_of(emitter, colon) orelse return false;
    if (signature_wide_held(emitter, .{ .close = close, .head = head, .open = open })) return false;
    if (returns.return_comment_breaks(
        emitter,
        .{ .close = close, .colon = colon, .open = open },
    )) return true;

    const end = signature_body(emitter, head) orelse return false;

    if (signature_grouped(emitter, .{ .close = close, .open = open })) return false;
    if (signature_return_parted(emitter, .{ .end = end, .head = head })) return true;
    return signature_wide_over(emitter, .{ .end = end, .open = open });
}

fn signature_return_parted(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) bool {
    assert(bounds.head <= bounds.end);
    assert(bounds.end < emitter.count);

    if (comment.standing_in(emitter, .{ .from = bounds.head, .to = bounds.end })) return true;

    for (bounds.head..bounds.end) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .block_start) continue;
        if (call.object_parted(emitter, scan)) return true;
    }

    return false;
}

fn signature_wide_held(
    emitter: *const Emitter,
    bounds: struct { close: u32, head: u32, open: u32 },
) bool {
    assert(bounds.open < bounds.close);
    assert(bounds.close < bounds.head);

    if (signature_count(
        emitter,
        .{ .close = bounds.close, .open = bounds.open },
    ) != 1) return false;
    if (sole_braced(emitter, bounds.close)) return true;
    if (sole_patterned(emitter, bounds.open)) return true;
    if (!signature_generics_plain(emitter, bounds.open)) return false;
    if (emitter.tokens[bounds.head].kind != .block_start) return false;

    const shut = join.closing_of(emitter, bounds.head) orelse return false;
    const after = emit.ahead_of(emitter, shut) orelse return false;
    if (emitter.tokens[after].kind == .block_start) return true;
    return emitter.tokens[after].is_punctuation(.semicolon);
}

fn signature_wide_over(emitter: *const Emitter, bounds: struct { end: u32, open: u32 }) bool {
    assert(bounds.open < bounds.end);
    assert(bounds.end < emitter.count);

    const signed = signature_head(emitter, bounds.open);
    const unnamed = walk.eql(emitter.tokens[signed].text(emitter.source), "<");
    const broken =
        if (unnamed) null else signature_angled(emitter, .{ .open = bounds.open, .start = signed });
    const start = broken orelse signed;
    const bodied: u32 = @intFromBool(emitter.tokens[bounds.end].kind == .block_start);
    const tail = bodied + 1;
    const width = signature_columns(emitter, .{ .end = bounds.end, .start = start }) + tail;
    const room = emitter.options.line_width;

    if (signed != emitter.line_first) {
        if (!signature_worded(emitter, signed)) {
            const outer = member_open(emitter, bounds.open) orelse return false;

            if (hug.function_hugged(emitter, outer)) |parted| {
                if (parted > bounds.open) return false;

                const led = signature_columns(
                    emitter,
                    .{ .end = bounds.end, .start = emitter.line_first },
                );

                return emitter.printed * emitter.options.indent_width + led + tail > room;
            }

            const shut = join.closing_of(emitter, outer) orelse return false;
            const stop = if (bounds.end < shut) bounds.end else shut;
            const trailing = if (bounds.end < shut) tail else 0;

            return signature_columns(
                emitter,
                .{ .end = stop, .start = bounds.open },
            ) + trailing > room;
        }
    }

    return emitter.printed * emitter.options.indent_width + width > room;
}

pub fn arrow_signature_wide(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    if (emit.ahead_of(emitter, open) == close) return false;

    const colon = emit.ahead_of(emitter, close) orelse return false;
    const typed = emitter.tokens[colon].is_punctuation(.colon);

    if (!typed) {
        const bare = walk.eql(emitter.tokens[colon].text(emitter.source), "=>");
        if (!bare) return false;
    }

    if (typed) {
        if (tern.ternary(emitter, colon)) return false;
    }

    if (signature_count(emitter, .{ .close = close, .open = open }) == 1) {
        if (sole_braced(emitter, close)) return false;
        if (sole_patterned(emitter, open)) return false;
    }

    const arrow = if (typed) arrow_signature_end(emitter, close) orelse return false else colon;

    if (emitter.depth > 0) {
        const held = line.frame(emitter);

        if (held.kind.eql(.{ .punctuation = .paren_open })) {
            if (calling(emitter, held.open)) return false;
        }
    }

    if (arrow_types_forced(emitter, open)) return true;

    if (open != emitter.line_first) {
        if (arrow_signature_head(emitter, open) != emitter.line_first) return false;
    }

    if (!typed) return false;
    if (arrow_return_expanded(emitter, .{ .arrow = arrow, .colon = colon })) return true;

    var bodied = false;

    if (emit.ahead_of(emitter, arrow)) |after| bodied = emitter.tokens[after].kind == .block_start;

    const braces: u32 = 2 * @as(u32, @intFromBool(bodied));
    const width =
        span.printed_columns(emitter, .{ .from = emitter.line_first, .to = arrow }) + braces;

    return emitter.printed * emitter.options.indent_width + width > emitter.options.line_width;
}

fn arrow_types_forced(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const shut = emit.back_of(emitter, open) orelse return false;
    const angle = signature_angle_open(emitter, shut) orelse return false;

    assert(angle < shut);

    for (angle + 1..shut) |index| {
        const scan: u32 = @intCast(index);
        const token = emitter.tokens[scan];

        if (token.kind == .comment) {
            if (std.mem.startsWith(u8, token.text(emitter.source), "//")) return true;

            continue;
        }

        if (token.kind != .block_start) continue;

        const brace_close = join.closing_of(emitter, scan) orelse continue;

        assert(brace_close > scan);

        if (emit.ahead_of(emitter, scan) == brace_close) continue;
        if (call.object_parted(emitter, scan)) return true;
    }

    return false;
}

fn arrow_return_expanded(emitter: *const Emitter, bounds: struct { arrow: u32, colon: u32 }) bool {
    assert(bounds.colon < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    for (bounds.colon + 1..bounds.arrow) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .block_start) continue;

        const shut = join.closing_of(emitter, scan) orelse continue;

        assert(shut > scan);

        if (emit.ahead_of(emitter, scan) == shut) continue;
        if (call.object_parted(emitter, scan)) return true;
    }

    return false;
}

fn arrow_branched(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[position].is_punctuation(.colon)) return tern.ternary(emitter, position);
    if (!walk.eql(emitter.tokens[position].text(emitter.source), "?")) return false;
    return !tern.optional(emitter, position);
}

fn arrow_signature_head(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var start = open;

    if (emit.back_of(emitter, open)) |close| {
        if (signature_angle_open(emitter, close)) |found| start = found;
    }

    for (0..type_return_scan_max) |_| {
        const held = emit.back_of(emitter, start) orelse return start;
        if (arrow_branched(emitter, held)) return start;

        const token = emitter.tokens[held];
        const text = token.text(emitter.source);
        const named = token.kind == .identifier or token.kind == .keyword;
        const punctuated = token.is_punctuation(.assign) or token.is_punctuation(.colon);
        const angle = walk.eql(text, "<") or walk.eql(text, ">");
        const marked = walk.eql(text, "?") or walk.eql(text, "!");
        const angled_held = emitter.brackets.angles_at(held) > 0;

        const worded = named or punctuated or angle or marked or angled_held or
            emit.is_dot(emitter, held);

        assert(held < start);

        if (!worded) return start;

        start = held;
    }

    return start;
}

pub fn signature_angle_open(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = close;

    for (0..type_return_scan_max) |_| {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);

        if (closes_angle(text)) {
            depth += @intCast(text.len);
        } else if (walk.eql(text, "<")) {
            if (depth == 0) return null;

            depth -= 1;

            if (depth == 0) return scan;
        } else {
            if (depth == 0) return null;
            if (walk.is_close(token.kind)) scan = emitter.brackets.open_of(scan) orelse return null;
        }

        scan = emit.back_of(emitter, scan) orelse return null;
    }

    return null;
}

fn arrow_signature_end(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angles = emitter.brackets.angles_at(close);
    var scan = emit.ahead_of(emitter, close) orelse return null;

    for (0..type_return_scan_max) |_| {
        const token = emitter.tokens[scan];

        if (walk.is_close(token.kind)) return null;

        const level = emitter.brackets.angles_at(scan) == angles;

        if (level) {
            if (hug.starts_a_body(emitter, scan)) return null;
            if (walk.eql(token.text(emitter.source), "=>")) return scan;
            if (arrow_signature_stops(token)) return null;
        }

        if (walk.is_open(token.kind)) {
            scan = emitter.brackets.close_of(scan) orelse return null;
        }

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

fn arrow_signature_stops(token: Token) bool {
    assert(token.length > 0);

    if (token.is_punctuation(.assign)) return true;
    if (token.is_punctuation(.comma)) return true;
    return token.is_punctuation(.semicolon);
}

fn type_parameters_hugged(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;

    const arrow = emit.ahead_of(emitter, pair.close) orelse return false;
    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return false;

    const head = emit.ahead_of(emitter, arrow) orelse return false;
    if (!returned_typed(emitter, head)) return false;
    if (signature_count(emitter, pair) != 1) return false;
    return parameter_hugs(emitter, pair);
}

fn type_parameter_end(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return null;
    if (emitter.tokens[pair.open].kind != .block_start) return null;

    const paren = type_parameter_paren(emitter, pair.open) orelse return null;
    const shut = emitter.brackets.close_of(paren) orelse return null;
    if (!type_parameters_hugged(emitter, .{ .close = shut, .open = paren })) return null;

    const arrow = emitter.brackets.code_after(shut) orelse return null;
    const head = emitter.brackets.code_after(arrow) orelse return null;
    const end = signature_type_end(emitter, head) orelse return null;
    const after = emitter.brackets.code_after(end) orelse return null;
    const text = emitter.tokens[after].text(emitter.source);
    const merged = text.len > 1 and closes_angle(text);
    if (merged) return null;
    if (!signature_generics_plain(emitter, paren)) return end;

    const objected = emitter.tokens[head].kind == .block_start and
        emitter.brackets.close_of(head) == end;
    if (objected) return null;
    if (signature_return_parted(emitter, .{ .end = end, .head = head })) return null;
    return end;
}

fn type_parameter_paren(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    var scan = emitter.brackets.code_before(open) orelse return null;

    if (emitter.tokens[scan].is_punctuation(.paren_open)) {
        const close = emitter.brackets.close_of(open) orelse return null;
        const colon = emitter.brackets.code_after(close) orelse return null;
        if (!emitter.tokens[colon].is_punctuation(.colon)) return null;

        const typed = emitter.brackets.code_after(colon) orelse return null;
        return if (emitter.tokens[typed].kind == .block_start) null else scan;
    }

    if (!emitter.tokens[scan].is_punctuation(.colon)) return null;

    scan = emitter.brackets.code_before(scan) orelse return null;

    if (walk.eql(emitter.tokens[scan].text(emitter.source), "?")) {
        scan = emitter.brackets.code_before(scan) orelse return null;
    }

    const paren = emitter.brackets.code_before(scan) orelse return null;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return null;
    return paren;
}

pub fn type_return_grouped(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (signature_count(emitter, pair) != 1) return false;
    if (!signature_generics_plain(emitter, pair.open)) return false;

    const arrow = emit.ahead_of(emitter, pair.close) orelse return false;
    const head = emit.ahead_of(emitter, arrow) orelse return false;
    const end = signature_type_end(emitter, head) orelse return false;

    return signature_return_parted(emitter, .{ .end = end, .head = head });
}

pub fn type_parameters_reach(emitter: *const Emitter, open: u32) ?struct { u32, bool } {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    if (emit.ahead_of(emitter, open) == close) return null;

    const arrow = emit.ahead_of(emitter, close) orelse return null;
    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return null;

    const head = emit.ahead_of(emitter, arrow) orelse return null;
    if (!returned_typed(emitter, head)) return null;

    const end = signature_type_end(emitter, head) orelse return null;
    const single = signature_count(emitter, .{ .close = close, .open = open }) == 1;

    if (single) {
        if (parameter_hugs(emitter, .{ .close = close, .open = open })) return null;
    }

    if (emit.back_of(emitter, open)) |newed| {
        if (walk.eql(emitter.tokens[newed].text(emitter.source), "new")) {
            return .{ end, type_parameters_newed(emitter, .{ .newed = newed, .open = open }) };
        }
    }

    if (single) {
        if (signature_generics_plain(emitter, open)) {
            const objected = emitter.tokens[head].kind == .block_start and
                join.closing_of(emitter, head) == end;

            const breaks = signature_return_grouped(
                emitter,
                .{ .end = end, .head = head, .open = open },
            );

            signature_return_settles(emitter, .{ .from = close, .to = end });

            const shaped = objected or breaks;
            if (shaped) return null;
        }
    }

    return .{ end, false };
}

fn type_parameters_newed(emitter: *const Emitter, bounds: struct { newed: u32, open: u32 }) bool {
    assert(bounds.newed < bounds.open);
    assert(bounds.open < emitter.count);

    const before = emit.back_of(emitter, bounds.newed) orelse bounds.newed;
    var this = false;

    if (emitter.tokens[before].is_punctuation(.colon)) {
        if (emit.back_of(emitter, before)) |held| {
            this = walk.eql(emitter.tokens[held].text(emitter.source), "this");
        }
    }

    if (emitter.depth <= 1) return false;

    const outer = emitter.nest[emitter.depth - 2];
    if (!outer.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (outer.open >= bounds.open) return false;
    if (this) return true;

    const cast = listed_word(cast_words, emitter.tokens[before].text(emitter.source));
    if (!cast) return false;
    return calling(emitter, outer.open);
}

pub fn parameter_commented(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan <= bounds.to) {
        if (tmpl.template_body(emitter, scan)) |end| {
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
            if (kind == .comment) return true;
        } else {}

        scan += 1;
    }

    return false;
}

pub fn signature_type_end(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const bound = @min(head +| type_return_scan_max, emitter.count);

    var state: TypeEnd = .{
        .angles = emitter.brackets.angles_at(head),
        .depth = 0,
        .end = head,
        .owed = 0,
        .pending = 0,
    };

    var scan = head;

    while (scan < bound) : (scan += 1) {
        const step = signature_type_end_step(emitter, &state, .{ .head = head, .scan = scan });
        if (step == .refused) return null;
        if (step == .ended) break;
    }

    assert(state.end >= head);
    assert(state.end < emitter.count);

    return state.end;
}

fn signature_type_end_step(
    emitter: *const Emitter,
    state: *TypeEnd,
    bounds: struct { head: u32, scan: u32 },
) TypeEndStep {
    assert(bounds.head <= bounds.scan);
    assert(bounds.scan < emitter.count);

    const angles = emitter.brackets.angles_at(bounds.scan);
    const token = emitter.tokens[bounds.scan];

    if (state.depth == 0) {
        if (angles < state.angles) return .ended;

        const trailing = angles == state.angles and bounds.scan > bounds.head;

        if (trailing) {
            if (closes_angle(token.text(emitter.source))) return .ended;
        }

        if (signature_type_end_bodied(
            emitter,
            state,
            .{ .head = bounds.head, .scan = bounds.scan },
        )) return .ended;
    }

    const leveled = state.depth == 0 and angles == state.angles;

    if (leveled) {
        const extends = walk.eql(token.text(emitter.source), "extends");

        if (extends) {
            if (!infer_constrained(emitter, bounds.scan)) state.owed += 1;
        }
    }

    const branched = signature_type_end_branch(emitter, state, leveled, bounds.scan);
    if (branched != .advanced) return branched;

    if (bind.bracket_opens(emitter, bounds.scan)) {
        state.depth += 1;
    } else if (walk.is_close(token.kind)) {
        if (state.depth == 0) return .ended;

        state.depth -= 1;
    } else if (state.depth == 0) {
        if (angles == state.angles) {
            if (signature_type_end_stops(token)) return .ended;
        }
    } else {}

    if (token.length > 0) {
        if (token.kind != .newline) state.end = bounds.scan;
    }

    return .advanced;
}

fn signature_type_end_bodied(
    emitter: *const Emitter,
    state: *const TypeEnd,
    bounds: struct { head: u32, scan: u32 },
) bool {
    assert(state.depth == 0);
    assert(state.end < emitter.count);

    if (emitter.tokens[bounds.scan].kind != .block_start) return false;
    if (bounds.scan <= bounds.head) return false;
    if (wrap.cast_open(emitter, state.end) == bounds.head) return false;
    return signature_body_ended(emitter, state.end);
}

fn signature_type_end_branch(
    emitter: *const Emitter,
    state: *TypeEnd,
    leveled: bool,
    scan: u32,
) TypeEndStep {
    assert(scan < emitter.count);

    if (leveled) assert(state.depth == 0);
    if (state.depth != 0) return .advanced;

    const token = emitter.tokens[scan];

    if (walk.eql(token.text(emitter.source), "?")) {
        if (!tern.optional(emitter, scan)) {
            if (!leveled) return .refused;
            if (state.owed == 0) return .refused;

            state.owed -= 1;
            state.pending += 1;
        }
    }

    if (!token.is_punctuation(.colon)) return .advanced;
    if (!emit.roled(emitter, scan, brace.role_spaced)) return .advanced;
    if (!leveled) return .ended;
    if (state.pending == 0) return .ended;

    state.pending -= 1;

    return .advanced;
}

fn signature_type_end_stops(token: Token) bool {
    if (token.is_punctuation(.assign)) return true;
    if (token.is_punctuation(.comma)) return true;
    return token.is_punctuation(.semicolon);
}

pub fn comment_skipped(emitter: *const Emitter, start: u32) u32 {
    assert(start < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var held = start;

    for (0..comment_skip_max) |_| {
        if (emitter.tokens[held].kind != .comment) break;

        const ahead = emit.ahead_of(emitter, held) orelse break;
        if (!body.parts_at(emitter, .{ .position = ahead, .previous = held })) break;

        assert(ahead > held);

        held = ahead;
    }

    assert(held >= start);

    return held;
}

fn constructor_parted(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    var newed = false;

    if (constructor_word(emitter, open)) |held| {
        newed = walk.eql(emitter.tokens[held].text(emitter.source), "new");
    }

    const close = join.closing_of(emitter, open) orelse return false;
    var arrow_after = false;

    if (emit.ahead_of(emitter, close)) |held| {
        arrow_after = walk.eql(emitter.tokens[held].text(emitter.source), "=>");
    }

    if (!newed) return false;
    if (emit.ahead_of(emitter, open) == close) return false;
    if (!arrow_after) return false;
    if (!signature_typed(emitter, open)) return false;
    if (constructor_member(emitter, open)) return true;
    if (constructor_commented(emitter, open)) return true;
    if (constructor_tested(emitter, .{ .close = close, .open = open })) return true;

    if (emitter.brackets.angles_at(open) == 0) {
        const held = line.frame(emitter);

        if (!spreads(emitter)) return false;
        if (!held.kind.eql(.{ .punctuation = .paren_open })) return false;
        return calling(emitter, held.open);
    }

    const head = join.angle_head(emitter, open) orelse return false;
    const stop = join.angle_close(emitter, head) orelse return false;
    const after = emit.ahead_of(emitter, stop) orelse return false;
    if (!emitter.tokens[after].is_punctuation(.paren_open)) return false;

    const led = join.line_lead(emitter, head) orelse .{ emitter.line_first, emitter.printed };
    if (led[0] > head) return false;

    const columns = span.printed_columns(emitter, .{ .from = led[0], .to = stop });
    return led[1] * emitter.options.indent_width + columns > emitter.options.line_width;
}

fn constructor_tested(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var word = constructor_word(emitter, pair.open) orelse return false;
    var held = emit.back_of(emitter, word) orelse return false;

    if (line.word_is(emitter, held, &.{"abstract"})) {
        word = held;
        held = emit.back_of(emitter, held) orelse return false;
    }

    if (!line.word_is(emitter, held, &.{"extends"})) return false;
    if (!unite.extends_tests(emitter, held)) return false;

    return constructor_test_breaks(emitter, .{ .extends = held, .word = word });
}

fn constructor_test_breaks(
    emitter: *const Emitter,
    bounds: struct { extends: u32, word: u32 },
) bool {
    assert(bounds.extends < bounds.word);
    assert(bounds.word < emitter.count);

    const led = constructor_test_lead(emitter, bounds.word) orelse return false;
    const marked = emitter.tokens[led[0]].text(emitter.source);
    const branched = walk.eql(marked, ":") or walk.eql(marked, "?");

    if (branched) {
        if (emit.roled(emitter, led[0], brace.role_spaced)) return true;
    }

    const stop = constructor_test_stop(emitter, bounds.extends) orelse return false;
    if (span.hardened(emitter, .{ .from = bounds.word, .to = stop })) return true;
    if (comment.standing_in(emitter, .{ .from = bounds.word, .to = stop })) return true;

    const nested = constructor_test_nested(emitter, .{ .from = bounds.word, .to = stop });
    const printed = span.printed_columns(emitter, .{ .from = led[0], .to = stop });
    const owes = constructor_test_separated(emitter, .{ .from = led[0], .to = stop });
    const columns = printed + nested * test_paren_columns + @intFromBool(owes);
    return led[1] * emitter.options.indent_width + columns > emitter.options.line_width;
}

fn constructor_test_separated(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    const text = emitter.tokens[bounds.to].text(emitter.source);
    if (walk.eql(text, ",")) return false;

    const open = bind.enclosing_open(emitter, bounds.to) orelse return false;
    if (open >= bounds.from) return false;
    if (walk.eql(text, ";")) return span.printed_dropped(emitter, bounds.to);
    return emitter.tokens[open].kind == .block_start;
}

fn constructor_test_lead(emitter: *const Emitter, word: u32) ?struct { u32, u32 } {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const led = join.line_lead(emitter, word) orelse .{ emitter.line_first, emitter.printed };
    if (led[0] > word) return null;

    const open = bind.enclosing_open(emitter, word) orelse return led;
    if (open < led[0]) return led;
    if (emitter.tokens[open].kind != .block_start) return led;

    const close = join.closing_of(emitter, open) orelse return led;
    if (!span.hardened(emitter, .{ .from = open, .to = close })) return led;

    var start = word;

    for (open..word) |_| {
        const before = emit.back_of(emitter, start) orelse break;
        if (before <= open) break;
        if (walk.eql(emitter.tokens[before].text(emitter.source), ";")) break;

        start = emitter.brackets.open_of(before) orelse before;
    }

    return .{ start, led[1] + 1 };
}

fn constructor_test_nested(emitter: *const Emitter, bounds: core.Bounds) u32 {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    const angles = emitter.brackets.angles_at(bounds.from);
    var answered = false;
    var nested: u32 = 0;
    var scan = bounds.from;

    for (bounds.from..bounds.to) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return nested;
        if (scan >= bounds.to) return nested;

        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or token.kind == .block_start;

        if (opens) {
            scan = join.closing_of(emitter, scan) orelse return nested;

            continue;
        }

        if (emitter.brackets.angles_at(scan) > angles) continue;
        if (!emit.roled(emitter, scan, brace.role_spaced)) continue;

        const text = token.text(emitter.source);

        if (walk.eql(text, "?")) {
            nested += @intFromBool(answered);
            answered = true;
        } else if (walk.eql(text, ":")) {
            answered = false;
        } else {}
    }

    assert(nested <= bounds.to - bounds.from);

    return nested;
}

fn constructor_word(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const held = emit.back_of(emitter, open) orelse return null;
    const text = emitter.tokens[held].text(emitter.source);
    if (!closes_angle(text)) return held;
    return opening(emitter, .{ .depth = @intCast(text.len), .position = held });
}

fn constructor_test_stop(emitter: *const Emitter, extends: u32) ?u32 {
    assert(extends < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angles = emitter.brackets.angles_at(extends);
    var questioned: u32 = 0;
    var scan = extends;

    for (0..emitter.count) |_| {
        const last = scan;

        scan = emit.ahead_of(emitter, scan) orelse return last;

        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);
        const opens = walk.is_open(token.kind) or token.kind == .block_start;

        const closes = walk.is_close(token.kind) or token.kind == .block_end or
            emitter.brackets.angles_at(scan) < angles or walk.eql(text, "=");

        if (opens) {
            if (emit.bodied(emitter, scan)) return last;

            scan = join.closing_of(emitter, scan) orelse return null;

            continue;
        }

        if (closes) return last;
        if (walk.eql(text, ";")) return scan;
        if (walk.eql(text, ",")) return scan;
        if (emitter.brackets.angles_at(scan) > angles) continue;
        if (!emit.roled(emitter, scan, brace.role_spaced)) continue;

        if (walk.eql(text, "?")) {
            questioned += 1;
        } else if (walk.eql(text, ":")) {
            if (questioned == 0) return last;

            questioned -= 1;
        } else {}
    }

    return null;
}

fn constructor_member(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const word = emit.back_of(emitter, open) orelse return false;
    const paren = emit.back_of(emitter, word) orelse return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return false;

    const joint = emit.back_of(emitter, paren) orelse return false;
    const text = emitter.tokens[joint].text(emitter.source);
    const joined = walk.eql(text, "&") or walk.eql(text, "|");
    if (!joined) return false;
    if (emitter.line_first == paren) return true;
    return emitter.line_first == joint;
}

fn constructor_commented(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const newed = emit.back_of(emitter, open) orelse return false;
    const colon = emit.back_of(emitter, newed) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    var name = constructor_commented_name(emitter, colon) orelse return false;

    for (0..member_modifiers.len) |_| {
        const held = emit.back_of(emitter, name) orelse break;
        if (!listed_word(member_modifiers, emitter.tokens[held].text(emitter.source))) break;

        assert(held < name);

        name = held;
    }

    const commented_at = emit.back_of(emitter, name) orelse return false;
    if (emitter.tokens[commented_at].kind != .comment) return false;
    if (!body.parts_at(emitter, .{ .position = name, .previous = commented_at })) return false;

    const held = emit.back_of(emitter, commented_at) orelse return false;

    if (emitter.tokens[held].kind != .block_start) {
        if (!body.parts_at(emitter, .{ .position = commented_at, .previous = held })) return false;
    }

    const member = bind.enclosing_open(emitter, name) orelse return false;
    return member_brace(emitter, member);
}

fn member_brace(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (emitter.tokens[open].kind != .block_start) return false;
    if (span.type_framed(emitter, open)) return true;

    const head = edge.statement_head(emitter, open) orelse return false;

    assert(head <= open);

    return member_headed(emitter, .{ .head = head, .open = open });
}

fn constructor_commented_name(emitter: *const Emitter, colon: u32) ?u32 {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    var first = emit.back_of(emitter, colon) orelse return null;
    const text = emitter.tokens[first].text(emitter.source);
    const marked = walk.eql(text, "?") or walk.eql(text, "!");
    if (marked) first = emit.back_of(emitter, first) orelse return null;

    const token = emitter.tokens[first];
    if (token.is_punctuation(.bracket_close)) return emitter.brackets.open_of(first);

    return switch (token.kind) {
        .identifier, .keyword, .number, .string => first,
        .block_end, .block_start, .comment, .newline, .punctuation => null,
    };
}

fn signature_spread_seat(
    emitter: *const Emitter,
    frame: core.Frame,
    open: u32,
) ?struct { u32, u32 } {
    assert(frame.open < open);
    assert(open < emitter.count);

    if (frame.spread == null) return null;
    if (emitter.brackets.angles_at(open) > 0) return null;

    const start = if (frame.kind == .block_start)
        unite.union_member_start(emitter, .{ .open = frame.open, .position = open })
    else
        call.argument_start(emitter, .{ .open = frame.open, .position = open });

    var held = start;

    while (held < open) : (held += 1) {
        if (walk.is_open(emitter.tokens[held].kind)) return null;
    }

    const opens = span.line_opened(emitter, frame.open) orelse frame.open;
    const level = (link.line_led(emitter, opens) orelse emitter.levels) + 1;

    assert(level > 0);

    return .{ start, level };
}

fn signature_type_wide(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = join.closing_of(emitter, open) orelse return false;
    if (emit.ahead_of(emitter, open) == close) return false;

    const arrow = emit.ahead_of(emitter, close) orelse return false;
    const head = emit.ahead_of(emitter, arrow) orelse return false;
    const single = signature_count(emitter, .{ .close = close, .open = open }) == 1;
    var hugged = false;

    if (emit.back_of(emitter, close)) |held| hugged = emitter.tokens[held].kind == .block_end;

    const start, const level = signature_type_wide_seat(emitter, open) orelse return false;

    if (single) {
        const objected = signature_objected(emitter, head);
        if (objected) return false;
        if (hugged) return false;
    }

    const end = signature_type_end(emitter, head) orelse return false;

    if (single) {
        if (signature_type_wide_breaks(emitter, .{ .end = end, .head = head })) return false;
    }

    const columns = signature_type_columns(emitter, .{ .end = end, .start = start });
    if (level * emitter.options.indent_width + columns <= signature_room(emitter)) return false;
    if (single) signature_return_settles(emitter, .{ .from = close, .to = end });
    return true;
}

fn signature_type_wide_seat(emitter: *const Emitter, open: u32) ?struct { u32, u32 } {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var outer: ?core.Frame = null;
    var index = emitter.depth;

    while (index > 0) {
        index -= 1;

        if (emitter.nest[index].open < open) {
            outer = emitter.nest[index];

            break;
        }
    }

    if (signature_type_wide_led(emitter, open, outer)) {
        const from = emitter.line_first;
        const start = call.assign_angle_head(
            emitter,
            .{ .from = from, .level = emitter.printed, .open = open },
        ) orelse from;

        return .{ start, emitter.printed };
    }

    const frame = outer orelse return null;
    return signature_spread_seat(emitter, frame, open);
}

fn signature_type_wide_led(emitter: *const Emitter, open: u32, outer: ?core.Frame) bool {
    assert(open < emitter.count);
    assert(emitter.line_first <= emitter.count);

    if (emitter.line_first > open) return false;
    if (emitter.brackets.angles_at(open) != 0) return false;
    if (outer) |held| assert(held.close == 0 or held.close > held.open);

    var held = emitter.line_first;

    while (held < open) : (held += 1) {
        const token = emitter.tokens[held];
        if (walk.is_open(token.kind)) return false;
        if (emitter.brackets.angles_at(held) != 0) continue;
        if (walk.eql(token.text(emitter.source), "extends")) return false;
    }

    const frame = outer orelse return true;
    if (frame.kind != .block_start) return false;
    return emitter.line_first > frame.open;
}

fn signature_type_wide_breaks(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32 },
) bool {
    assert(bounds.head <= bounds.end);
    assert(bounds.end < emitter.count);

    var held = bounds.head;

    while (held < bounds.end) : (held += 1) {
        if (emitter.tokens[held].kind != .block_start) continue;

        const after = emit.ahead_of(emitter, held) orelse continue;
        if (body.parts_at(emitter, .{ .position = after, .previous = held })) return true;
    }

    return false;
}

pub fn signature_grouped(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (signature_count(emitter, pair) != 1) return false;
    if (!signature_generics_plain(emitter, pair.open)) return false;

    const colon = emit.ahead_of(emitter, pair.close) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const head = emit.ahead_of(emitter, colon) orelse return false;
    const end = signature_body(emitter, head) orelse return false;

    signature_return_settles(emitter, .{ .from = pair.close, .to = end });

    return signature_return_grouped(emitter, .{ .end = end, .head = head, .open = pair.open });
}

fn signature_return_settles(emitter: *const Emitter, bounds: core.Bounds) void {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    if (!split.unsourced(emitter)) return;
    if (emitter.unsettled.*) return;

    const level = returns.return_fit_level(emitter, bounds.from);
    const columns = span.printed_columns(emitter, bounds) + signature_tail_columns;
    if (level * emitter.options.indent_width + columns <= emitter.options.line_width) return;

    for (bounds.from + 1..bounds.to) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .block_start) continue;
        if (emit.ahead_of(emitter, scan) == join.closing_of(emitter, scan)) continue;

        emitter.unsettled.* = true;

        return;
    }
}

fn signature_return_grouped(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32, open: u32 },
) bool {
    assert(bounds.open < bounds.head);
    assert(bounds.head <= bounds.end);

    if (comment.standing_in(emitter, .{ .from = bounds.head, .to = bounds.end })) return true;

    if (!split.unsourced(emitter)) {
        const first = emit.ahead_of(emitter, bounds.open) orelse return false;
        if (body.parts_at(emitter, .{ .position = first, .previous = bounds.open })) return false;
    }

    return signature_return_parted(emitter, .{ .end = bounds.end, .head = bounds.head });
}

pub fn signature_generics_plain(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angle = emit.back_of(emitter, open) orelse return true;
    if (!walk.eql(emitter.tokens[angle].text(emitter.source), ">")) return true;

    const name = opening(emitter, .{ .depth = 1, .position = angle }) orelse return false;
    const first = emit.ahead_of(emitter, name) orelse return false;

    for (first..angle) |index| {
        const scan: u32 = @intCast(index);
        const text = emitter.tokens[scan].text(emitter.source);
        const listed = walk.eql(text, ",") or walk.eql(text, "=");
        const bounded = walk.eql(text, "extends") or walk.eql(text, "<");

        if (scan == first) continue;
        if (listed) return false;
        if (bounded) return false;
    }

    return true;
}

pub fn sole_return_forced(emitter: *const Emitter, brace_open: u32) bool {
    assert(brace_open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[brace_open].kind != .block_start) return false;

    const paren = sole_brace_paren(emitter, brace_open) orelse return false;
    const close = join.closing_of(emitter, paren) orelse return false;
    if (signature_count(emitter, .{ .close = close, .open = paren }) != 1) return false;

    const colon = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;
    if (tern.ternary(emitter, colon)) return false;

    const arrow = arrow_signature_end(emitter, close);

    if (arrow) |held| {
        if (sole_arrow_wide(emitter, .{ .arrow = held, .open = paren })) return true;
    }

    const head = emit.ahead_of(emitter, colon) orelse return false;
    const end = arrow orelse
        sole_member_end(emitter, .{ .head = head, .paren = paren }) orelse return false;
    if (end <= colon) return false;
    return arrow_return_expanded(emitter, .{ .arrow = end, .colon = colon });
}

fn arrow_return_braced(emitter: *const Emitter, bounds: SoleArrow) bool {
    assert(bounds.open < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    const close = join.closing_of(emitter, bounds.open) orelse return false;

    for (close + 1..bounds.arrow) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .block_start) continue;
        if (emit.ahead_of(emitter, scan) != join.closing_of(emitter, scan)) return true;
    }

    return false;
}

fn sole_arrow_wide(emitter: *const Emitter, bounds: SoleArrow) bool {
    assert(bounds.open < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    if (!arrow_return_braced(emitter, bounds)) return false;
    if (emitter.line_first > bounds.open) return true;

    const from, const level = lead.spread(emitter, bounds.open) orelse
        join.line_lead(emitter, bounds.open) orelse .{ emitter.line_first, emitter.printed };

    if (from > bounds.open) return true;

    var braces: u32 = 0;

    if (emit.ahead_of(emitter, bounds.arrow)) |after| {
        if (emitter.tokens[after].kind == .block_start) braces = 2;
    }

    const width = span.printed_columns(
        emitter,
        .{ .from = from, .to = bounds.arrow },
    );

    return level * emitter.options.indent_width + width + braces > emitter.options.line_width;
}

fn sole_brace_paren(emitter: *const Emitter, brace_open: u32) ?u32 {
    assert(brace_open < emitter.count);
    assert(emitter.tokens[brace_open].kind == .block_start);

    const before = emit.back_of(emitter, brace_open) orelse return null;
    if (emitter.tokens[before].is_punctuation(.paren_open)) return before;
    if (!emitter.tokens[before].is_punctuation(.colon)) return null;

    var name = emit.back_of(emitter, before) orelse return null;

    if (emitter.tokens[name].kind == .block_end) {
        name = emitter.brackets.open_of(name) orelse return null;
    }

    if (walk.eql(emitter.tokens[name].text(emitter.source), "?")) {
        name = emit.back_of(emitter, name) orelse return null;
    }

    if (emitter.tokens[name].kind != .identifier) {
        if (emitter.tokens[name].kind != .block_start) return null;
    }

    const paren = emit.back_of(emitter, name) orelse return null;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, paren) orelse return null;
    const shut = join.closing_of(emitter, brace_open) orelse return null;
    const after = emit.ahead_of(emitter, shut) orelse return null;

    const ended = after == close or
        (emitter.tokens[after].is_punctuation(.comma) and emit.ahead_of(emitter, after) == close);

    if (!ended) return null;
    return paren;
}

fn sole_member_end(emitter: *const Emitter, bounds: struct { head: u32, paren: u32 }) ?u32 {
    assert(bounds.paren < bounds.head);
    assert(bounds.head < emitter.count);

    if (!signature_member_lined(emitter, bounds.paren)) {
        const before = join.coded_before(emitter, bounds.paren) orelse return null;
        if (!signature_called(emitter, before)) return null;
    }

    return signature_body(emitter, bounds.head);
}

fn sole_patterned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, open) orelse return false;
    const token = emitter.tokens[held];
    if (token.kind == .block_start) return true;
    return token.is_punctuation(.bracket_open);
}

fn sole_braced(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var last = emit.back_of(emitter, close) orelse return false;

    if (emitter.tokens[last].is_punctuation(.comma)) {
        last = emit.back_of(emitter, last) orelse return false;
    }

    return emitter.tokens[last].kind == .block_end;
}

fn signature_angled(emitter: *const Emitter, bounds: struct { open: u32, start: u32 }) ?u32 {
    assert(bounds.start <= bounds.open);
    assert(bounds.open < emitter.count);

    const close = emit.back_of(emitter, bounds.open) orelse return null;
    if (!walk.eql(emitter.tokens[close].text(emitter.source), ">")) return null;
    if (join.angle_head(emitter, close) == null) return null;

    const columns = signature_columns(emitter, .{ .end = bounds.open, .start = bounds.start });
    const width = emitter.printed * emitter.options.indent_width + columns + 1;
    if (width > emitter.options.line_width) return close;
    return null;
}

fn signature_worded(emitter: *const Emitter, signed: u32) bool {
    assert(signed < emitter.count);
    assert(emitter.line_first < emitter.count);

    if (emitter.line_first >= signed) return false;

    for (emitter.line_first..signed) |index| {
        const token = emitter.tokens[index];
        const starred = walk.eql(token.text(emitter.source), "*");

        const worded = token.kind == .newline or token.kind == .keyword or
            token.kind == .identifier or starred;

        if (token.length == 0) continue;
        if (!worded) return false;
    }

    return true;
}

pub fn signature_columns(emitter: *const Emitter, range: core.Range) u32 {
    assert(range.start <= range.end);
    assert(range.end < emitter.count);

    const held = emit.back_of(emitter, range.end) orelse return 0;
    if (held < range.start) return 0;
    return span.printed_columns(emitter, .{ .from = range.start, .to = held });
}

pub fn signature_head(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    var start = open;
    var angles: u32 = 0;

    for (0..signature_head_scan_max) |_| {
        const held = emit.back_of(emitter, start) orelse return start;
        const token = emitter.tokens[held];
        const text = token.text(emitter.source);

        assert(held < start);

        if (!signature_head_worded(token, text, angles)) return start;

        if (walk.eql(text, ">")) angles += 1;
        if (walk.eql(text, "<")) angles -|= 1;

        start = held;
    }

    return start;
}

fn signature_head_worded(token: Token, text: []const u8, angles: u32) bool {
    assert(text.len == token.length);
    assert(angles < signature_head_scan_max);

    switch (token.kind) {
        .identifier, .keyword, .string => return true,
        else => {},
    }

    if (angles > 0) return true;
    if (walk.eql(text, "<")) return true;
    return walk.eql(text, ">");
}

pub fn signature_body(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var angles: u32 = 0;
    var previous: ?u32 = null;
    var scan = head;

    for (0..signature_body_scan_max) |_| {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);
        const listed = angles == 0 and token.is_punctuation(.comma);

        if (token.is_punctuation(.semicolon)) return scan;
        if (token.kind == .block_end) return scan;
        if (listed) return scan;
        if (walk.eql(text, "=")) return null;

        if (walk.eql(text, "=>")) {
            const returned = emit.ahead_of(emitter, scan) orelse return null;
            if (!emit.roled(emitter, returned, brace.role_type)) return null;
        }

        if (walk.eql(text, "<")) angles += 1;
        if (walk.eql(text, ">")) angles -|= 1;

        if (token.kind == .block_start) {
            if (previous) |held| {
                if (signature_body_ended(emitter, held)) return scan;
            }

            scan = join.closing_of(emitter, scan) orelse return null;
        } else if (walk.is_open(token.kind)) {
            scan = join.closing_of(emitter, scan) orelse return null;
        } else {}

        previous = scan;
        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

fn signature_body_ended(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emitter.tokens[held];
    const text = before.text(emitter.source);
    if (walk.eql(text, ">")) return true;

    const ended = switch (before.kind) {
        .block_end, .identifier, .keyword, .number, .string => true,
        .punctuation => |punctuation| punctuation == .bracket_close or
            punctuation == .paren_close,
        else => false,
    };

    if (!ended) return false;
    return !listed_word(signature_owed, text);
}

pub fn signature_count(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var count: u32 = 1;
    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (signature_comma(emitter, .{ .close = pair.close, .scan = scan })) count += 1;
        } else {}
    }

    assert(count >= 1);

    return count;
}

fn signature_comma(emitter: *const Emitter, bounds: struct { close: u32, scan: u32 }) bool {
    assert(bounds.scan < bounds.close);
    assert(bounds.close < emitter.count);

    if (!emitter.tokens[bounds.scan].is_punctuation(.comma)) return false;
    if (emitter.brackets.angles_at(bounds.scan) != 0) return false;
    return emit.ahead_of(emitter, bounds.scan) != bounds.close;
}

pub fn signature_headed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (signature_member_lined(emitter, open)) return true;

    var name = emit.back_of(emitter, open) orelse return false;

    if (walk.eql(emitter.tokens[name].text(emitter.source), ">")) {
        if (join.angle_head(emitter, name)) |angle| {
            if (join.coded_before(emitter, angle)) |held| name = held;
        }
    }

    const kind = emitter.tokens[name].kind;
    const text = emitter.tokens[name].text(emitter.source);
    const worded = kind == .identifier or kind == .keyword or kind == .string;

    if (!worded) {
        if (!walk.eql(text, ">")) return signature_called(emitter, name);
    }

    if (walk.eql(text, "function")) return true;

    const before = join.coded_before(emitter, name) orelse return true;
    const token = emitter.tokens[before];

    assert(before < name);

    if (token.kind == .block_end) return true;
    if (token.kind == .block_start) return true;
    if (token.is_punctuation(.semicolon)) return true;
    return listed_word(signature_heads, token.text(emitter.source));
}

fn signature_member_lined(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const shut = emit.back_of(emitter, open) orelse return false;
    const head = signature_angle_open(emitter, shut) orelse open;
    const before = join.coded_before(emitter, head) orelse return false;

    assert(before < head);

    if (!body.parts_at(emitter, .{ .position = head, .previous = before })) return false;

    var index = emitter.depth;

    while (index > 0) {
        index -= 1;

        const frame = emitter.nest[index];
        if (frame.open >= open) continue;

        if (frame.close != 0) {
            if (frame.close < open) return false;
        }

        return signature_called_brace(emitter, frame.open);
    }

    return false;
}

fn signature_called(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.tokens[before].kind == .block_start) return signature_called_brace(emitter, before);
    if (!emitter.tokens[before].is_punctuation(.semicolon)) return false;
    if (emitter.depth == 0) return false;
    return signature_called_brace(emitter, line.frame(emitter).open);
}

fn signature_called_brace(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[open].kind != .block_start) return false;
    if (span.typed_open(emitter, open)) return true;

    const word = body.declared_word(emitter, open) orelse return false;
    return walk.eql(emitter.tokens[word].text(emitter.source), "interface");
}

pub fn unparted(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (pattern_unparted(emitter, pair)) return true;
    if (returns.return_unparted(emitter, pair.open)) return true;
    if (call.flat_paren(emitter, pair.open)) return true;
    if (required_arguments(emitter, pair.open)) return true;
    if (headed_loop(emitter, pair.open)) return true;
    if (mapped_key(emitter, pair.open)) return true;
    if (computed_key(emitter, pair.open)) return true;
    if (lookup_unparted(emitter, pair)) return true;
    return cast_branch_paren(emitter, pair);
}

fn lookup_unparted(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!bracket_lookup(emitter, pair.open)) return false;
    return !comment.standing_in(emitter, .{ .from = pair.open, .to = pair.close });
}

pub fn type_forced(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(emitter.tokens[pair.open].kind == .block_start);

    if (comment.standing_in(emitter, .{ .from = pair.open, .to = pair.close })) return true;

    for (pair.open + 1..pair.close) |index| {
        const position: u32 = @intCast(index);
        if (emitter.tokens[position].kind != .block_start) continue;

        const first = emit.ahead_of(emitter, position) orelse return false;
        if (first == join.closing_of(emitter, position)) continue;
        if (body.parts_at(emitter, .{ .position = first, .previous = position })) return true;
    }

    return false;
}

pub fn pattern_unparted(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!pattern_parens(emitter, pair)) return false;

    const head = line.coding(emitter, pair.open) orelse return false;
    const shut = join.closing_of(emitter, head) orelse return false;

    assert(shut > head);

    return pattern_signed(emitter, .{ .head = head, .shut = shut });
}

fn parameter_comment_kind(emitter: *const Emitter, pair: core.Pair) ParameterComment {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var found = false;
    var scan = pair.open + 1;

    while (scan < pair.close) {
        if (tmpl.template_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (walk.is_open(token.kind)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (token.kind == .comment) {
                if (!parameter_comment_inline(emitter, pair, scan)) return .breaks;

                found = true;
            }
        } else {}

        scan += 1;
    }

    return if (found) .inlined else .none;
}

fn parameter_comment_inline(emitter: *const Emitter, pair: core.Pair, comment_at: u32) bool {
    assert(pair.open < comment_at);
    assert(comment_at < pair.close);

    const text = emitter.tokens[comment_at].text(emitter.source);
    if (!std.mem.startsWith(u8, text, "/*")) return false;
    if (std.mem.findScalar(u8, text, '\n') != null) return false;

    const before = emit.back_of(emitter, comment_at) orelse return false;

    if (before != pair.open) {
        if (body.parts_at(emitter, .{ .position = comment_at, .previous = before })) return false;
    }

    const after = emit.ahead_of(emitter, comment_at) orelse return false;

    if (after != pair.close) {
        if (body.parts_at(emitter, .{ .position = after, .previous = comment_at })) return false;
    }

    return true;
}

fn pattern_parens(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;

    const head = line.coding(emitter, pair.open) orelse return false;
    if (head >= pair.close) return false;

    const commented = parameter_comment_kind(emitter, pair);
    if (commented == .breaks) return false;

    if (commented == .inlined) {
        const shut = join.closing_of(emitter, head) orelse return false;
        if (!pattern_fits_to(emitter, .{ .close = shut, .open = head }, false)) return false;
    }

    if (pattern_arrayed(emitter, pair)) return true;
    if (emitter.tokens[head].kind != .block_start) return false;
    if (pattern_count(emitter, pair) != 1) return false;
    if (pattern_defaulted(emitter, pair.open)) return false;

    const expanded = emit.mark_of(emitter, head) & brace.mark_expanded != 0;
    const shut = join.closing_of(emitter, head) orelse return false;

    if (expanded) return pattern_signed(emitter, .{ .head = head, .shut = shut });

    return bind.binding(emitter, head);
}

fn pattern_arrayed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (split.headed(emitter, pair.open)) return false;

    const head = line.coding(emitter, pair.open) orelse return false;
    if (head >= pair.close) return false;
    if (!emitter.tokens[head].is_punctuation(.bracket_open)) return false;
    if (wide.element_count(emitter, pair) != 1) return false;
    return bind.binding(emitter, head);
}

fn pattern_count(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    return signature_count(emitter, pair);
}

pub fn pattern_signed(emitter: *const Emitter, bounds: struct { head: u32, shut: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.shut < emitter.count);

    const open = emit.back_of(emitter, bounds.head) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;

    assert(close > open);

    if (pattern_count(emitter, .{ .close = close, .open = open }) != 1) return false;
    if (pattern_initialized(emitter, .{ .close = close, .shut = bounds.shut })) return false;
    return bind.binding(emitter, bounds.head);
}

fn pattern_initialized(emitter: *const Emitter, bounds: struct { close: u32, shut: u32 }) bool {
    assert(bounds.shut < emitter.count);
    assert(bounds.close < emitter.count);

    var scan = bounds.shut + 1;

    while (scan < bounds.close) : (scan += 1) {
        if (!emitter.tokens[scan].is_punctuation(.assign)) continue;

        const last = default_hugged(emitter, scan) orelse return true;
        return line.coding(emitter, last) != bounds.close;
    }

    return false;
}

pub fn cast_branch_paren(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (calling(emitter, pair.open)) return false;
    if (split.headed(emitter, pair.open)) return false;
    if (!cast_branched(emitter, pair.open)) return false;

    var cast = false;
    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const text = token.text(emitter.source);

            if (listed_word(cast_words, text)) {
                cast = true;
            } else if (cast) {} else {
                if (cast_stopped(emitter, scan)) return false;
            }
        } else {}
    }

    return cast;
}

fn cast_branched(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const held = emit.back_of(emitter, open) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);

    assert(held < open);

    if (walk.eql(text, "?")) return !tern.optional(emitter, held);
    if (!walk.eql(text, ":")) return false;
    return tern.ternary_within(
        emitter,
        .{ .colon = held, .stop = bind.enclosing_open(emitter, held) orelse 0 },
    );
}

fn cast_stopped(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    const token = emitter.tokens[scan];

    if (span.wrapping_operator(emitter, scan)) return true;
    if (listed_word(cast_stops, token.text(emitter.source))) return true;
    return token.is_punctuation(.assign);
}

pub fn setter_parameters(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const name = emit.back_of(emitter, open) orelse return false;
    const kind = emitter.tokens[name].kind;
    const named = kind == .identifier or kind == .string or kind == .number or kind == .keyword;

    assert(name < open);

    if (!named) return false;

    const held = emit.back_of(emitter, name) orelse return false;
    if (!walk.eql(emitter.tokens[held].text(emitter.source), "set")) return false;

    const before = emit.back_of(emitter, held) orelse return true;
    return !emit.is_dot(emitter, before);
}

pub fn spreading(emitter: *const Emitter, cursor: core.Cursor) ?core.Spread {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    if (tmpl.holed(emitter)) return null;
    if (walk.substituting(emitter.source, emitter.tokens[cursor.position])) return null;
    if (cast_branch_paren(
        emitter,
        .{ .close = cursor.close, .open = cursor.position },
    )) return null;
    const mark = emit.mark_of(emitter, cursor.position);
    if (mark & brace.mark_inline != 0) return null;
    if (mark & brace.mark_indexed != 0) return if (index_wide(emitter, cursor)) .chain else null;
    if (paren_type_led(emitter, cursor.position)) return null;
    if (split.import_note(emitter, cursor.position)) return null;
    if (emit.ahead_of(emitter, cursor.position) == cursor.close) return null;
    if (parameter_emptied(
        emitter,
        .{ .close = cursor.close, .open = cursor.position },
    )) return null;
    if (pattern_typing(emitter, cursor) != null) return .members;
    if (pattern_argued(emitter, cursor)) return .members;
    if (pattern_named(
        emitter,
        .{ .close = cursor.close, .open = cursor.position },
    ) != null) return .members;
    if (pattern_shared(
        emitter,
        .{ .close = cursor.close, .open = cursor.position },
    ) != null) return .members;
    if (pattern_shared_type(emitter, cursor.position)) return .members;
    return spread_decided(emitter, cursor);
}

fn index_wide(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    for (emitter.tokens[cursor.position..cursor.close]) |token| {
        if (token.kind == .comment) return true;
    }

    var stop = cursor.close;

    for (cursor.close + 1..emitter.count) |index| {
        const token = emitter.tokens[index];
        if (token.kind == .block_start) break;
        if (token.kind == .block_end) break;
        if (token.is_punctuation(.comma)) break;
        if (token.is_punctuation(.semicolon)) break;

        stop = @intCast(index);
    }

    const columns = wide.flat_columns(emitter, .{ .from = cursor.position, .to = stop + 1 });
    const inset = emitter.levels * emitter.options.indent_width;

    return inset + index_edge_columns + columns > emitter.options.line_width;
}

fn pattern_argued(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    if (emitter.tokens[cursor.position].kind != .block_start) return false;

    const angle = emit.back_of(emitter, cursor.position) orelse return false;
    const name = emit.back_of(emitter, angle) orelse return false;
    const colon = emit.back_of(emitter, name) orelse return false;
    const shut = emit.back_of(emitter, colon) orelse return false;
    const after = emit.ahead_of(emitter, cursor.close) orelse return false;

    if (!walk.eql(emitter.tokens[angle].text(emitter.source), "<")) return false;
    if (emitter.tokens[name].kind != .identifier) return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;
    if (emitter.tokens[shut].kind != .block_end) return false;
    if (!walk.eql(emitter.tokens[after].text(emitter.source), ">")) return false;

    const pattern = emitter.brackets.open_of(shut) orelse return false;
    if (!pattern_signed(emitter, .{ .head = pattern, .shut = shut })) return false;

    const paren = emit.back_of(emitter, pattern) orelse return false;
    if (!pattern_paren(emitter, paren)) return false;
    return emit.ahead_of(emitter, after) == join.closing_of(emitter, paren);
}

pub fn paren_type_led(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[position].is_punctuation(.paren_open)) return false;
    if (!emit.roled(emitter, position, brace.role_type)) return false;

    const held = emit.ahead_of(emitter, position) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);

    return walk.eql(text, "|") or walk.eql(text, "&");
}

fn spread_decided(emitter: *const Emitter, cursor: core.Cursor) ?core.Spread {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    const listed = emitter.policy.width_lists and sole.listed(emitter, cursor.close);

    const grouped = paren_grouped(emitter, .{ .close = cursor.close, .open = cursor.position }) or
        bracket_grouped(emitter, .{ .close = cursor.close, .open = cursor.position });

    const decided = listed or grouped;
    if (!decided) return null;
    if (spread_refused(emitter, cursor)) return null;
    if (wide.returned_parted(emitter, cursor.close)) return null;
    if (!spread_framed(emitter, cursor)) return null;
    if (!guarded(emitter, cursor)) return null;
    if (!settled(emitter, cursor)) return null;
    if (!elements(emitter, cursor)) return null;

    if (split.headed(emitter, cursor.position)) {
        if (claused_header(emitter, cursor)) return .clauses;
        if (headed_loop(emitter, cursor.position)) return null;
        return .chain;
    }

    if (emitter.tokens[cursor.position].is_punctuation(.bracket_open)) {
        if (numeric(emitter, cursor)) return .fill;
    }

    return .members;
}

fn spread_framed(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(emitter.depth <= brace.nest_depth_max);

    if (bind.destructures(emitter, cursor.position)) return true;

    var inside = false;

    for (0..emitter.depth) |index| {
        const held = emitter.nest[index];

        if (held.spread != null) {
            inside = true;

            continue;
        }

        if (headed_loop(emitter, held.open)) continue;

        const signed = index > 0 and emitter.nest[index - 1].joined and
            emitter.tokens[held.open].is_punctuation(.paren_open);

        const owned = signed or spread_owned(emitter, held, cursor);

        if (inside) {
            if (!owned) {
                if (!emitter.policy.spread_owns) return false;
            }
        }

        if (owned) continue;
        if (!spread_settled(
            emitter,
            .{ .index = @intCast(index), .position = cursor.position },
        )) return false;
    }

    return true;
}

fn spread_owned(emitter: *const Emitter, held: core.Frame, cursor: core.Cursor) bool {
    assert(held.open < cursor.position);
    assert(cursor.position < cursor.close);

    if (emitter.policy.body_owns) {
        if (held.bodied) return true;
        if (own.wrapper_paren(emitter, &held)) return true;
    }

    if (walk.substituting(emitter.source, emitter.tokens[held.open])) return true;
    if (held.joined) return true;
    if (bind.binding(emitter, held.open)) return true;
    if (run_owned(emitter, held, cursor)) return true;
    if (type_parenthesized(emitter, held)) return true;
    if (setter_parameters(emitter, held.open)) return true;
    if (computed_closed(emitter, held.close)) return true;
    if (pattern_arrayed(emitter, .{ .close = held.close, .open = held.open })) return true;
    return emit.ahead_of(emitter, held.open) == held.close;
}

fn spread_settled(emitter: *const Emitter, bounds: struct { index: u32, position: u32 }) bool {
    assert(bounds.index < emitter.depth);
    assert(bounds.position < emitter.count);

    for (bounds.index..emitter.depth) |at| {
        if (emitter.nest[at].parted) return true;
    }

    if (emitter.policy.spread_owns) return true;

    if (emitter.policy.spread_values) {
        if (span.wrapped_around(emitter, bounds.position)) return true;
    }

    const open = emitter.nest[bounds.index].open;
    if (body.parts_at(emitter, .{ .position = bounds.position, .previous = open })) return true;
    return body.parting(emitter, .{ .from = open, .to = bounds.position });
}

fn spread_refused(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    if (type_parameters_hugged(
        emitter,
        .{ .close = cursor.close, .open = cursor.position },
    )) return true;
    if (pattern_parens(emitter, .{ .close = cursor.close, .open = cursor.position })) return true;
    if (call.tested_parameters(emitter, cursor.position)) return true;
    if (call.joined_arguments(
        emitter,
        .{ .close = cursor.close, .open = cursor.position },
    )) return true;

    if (bind.sequence_spread(emitter, cursor.position)) {
        if (!arrow_sequenced(emitter, cursor.position)) return true;
    }

    if (bind.pattern_brace(
        emitter,
        .{ .close = cursor.close, .open = cursor.position },
    )) return true;
    if (required_arguments(emitter, cursor.position)) return true;
    if (returns.return_held(
        emitter,
        .{ .close = cursor.close, .open = cursor.position },
    )) return true;

    return setter_parameters(emitter, cursor.position);
}

fn run_owned(emitter: *const Emitter, held: core.Frame, cursor: core.Cursor) bool {
    assert(held.open < cursor.position);
    assert(cursor.position < cursor.close);

    if (!run_paren(emitter, held.open)) return false;
    return operand_wide(emitter, held, cursor);
}

fn operand_wide(emitter: *const Emitter, frame: core.Frame, cursor: core.Cursor) bool {
    assert(frame.open < cursor.position);
    assert(cursor.position < cursor.close);

    const from, const led = operand_wide_from(emitter, frame, cursor.position);
    const to, const trailed = operand_wide_to(emitter, frame, cursor.close);
    var start = @min(emitter.line_first, from);
    var level = emitter.printed;

    if (led) {
        const lifted = @max(emitter.printed, emitter.levels);
        const seated = lifted + span.spread_count(emitter) + span.wrap_levels(emitter);

        start = from;
        level = seated + 1;
    } else if (trailed) {
        start = operand_wide_head(emitter, frame.open);
        level = emitter.printed + span.spread_count(emitter);

        if (paren_branch(emitter, frame)) |branch| {
            start = branch;
            level = tern.ternary_branch_level(emitter, branch) + span.spread_count(emitter);
        }
    } else {}

    const columns = span.printed_columns(emitter, .{ .from = start, .to = to });
    return level * emitter.options.indent_width + columns > emitter.options.line_width;
}

fn operand_wide_head(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, open) orelse return open;
    if (walk.eql(emitter.tokens[before].text(emitter.source), "...")) return before;
    return open;
}

fn operand_wide_from(
    emitter: *const Emitter,
    frame: core.Frame,
    position: u32,
) struct { u32, bool } {
    assert(frame.open < position);
    assert(position < emitter.count);

    var from = position;

    for (0..operand_scan_max) |_| {
        const before = emit.back_of(emitter, from) orelse break;
        if (before <= frame.open) break;
        if (span.wrapping_operator(emitter, before)) return .{ from, true };

        from = before;

        if (walk.is_close(emitter.tokens[before].kind)) {
            from = emitter.brackets.open_of(before) orelse before;
        }
    }

    return .{ from, false };
}

fn operand_wide_to(emitter: *const Emitter, frame: core.Frame, close: u32) struct { u32, bool } {
    assert(close < emitter.count);
    assert(frame.open < close);

    var to = close;

    for (0..operand_scan_max) |_| {
        const after = emit.ahead_of(emitter, to) orelse break;
        if (after >= frame.close) break;

        to = after;

        if (walk.is_open(emitter.tokens[after].kind)) {
            to = join.closing_of(emitter, after) orelse after;
        }

        if (span.wrapping_operator(emitter, after)) return .{ to, true };
    }

    return .{ to, false };
}

fn paren_branch(emitter: *const Emitter, frame: core.Frame) ?u32 {
    assert(frame.open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.ternary_levels) return null;

    const branch = emit.back_of(emitter, frame.open) orelse return null;
    const text = emitter.tokens[branch].text(emitter.source);

    if (walk.eql(text, "?")) {
        if (tern.optional(emitter, branch)) return null;
        return branch;
    }

    const at = paren_branch_frame(emitter, frame.open) orelse return null;
    const stop = if (at == 0) 0 else emitter.nest[at - 1].open;

    if (!walk.eql(text, ":")) return null;
    if (!tern.ternary_within(emitter, .{ .colon = branch, .stop = stop })) return null;
    return branch;
}

fn paren_branch_frame(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var at: u32 = 0;

    while (at < emitter.depth) : (at += 1) {
        if (emitter.nest[at].open == open) return at;
    }

    return null;
}

fn type_parenthesized(emitter: *const Emitter, held: core.Frame) bool {
    assert(held.open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!held.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (!emit.roled(emitter, held.open, brace.role_type)) return false;
    return !signature_typed(emitter, held.open);
}

fn run_paren(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (calling(emitter, open)) return false;
    if (split.headed(emitter, open)) return false;
    return !signature_paren(emitter, open);
}

fn required_word(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const word = emit.word_before(emitter, open) orelse return false;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "require")) return false;

    const before = emit.back_of(emitter, word) orelse return true;
    return !emit.is_dot(emitter, before);
}

pub fn required_string(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!required_word(emitter, open)) return false;

    const first = emitter.brackets.code_after(open) orelse return false;
    if (!quoted(emitter, first)) return false;

    const next = emitter.brackets.code_after(first) orelse return false;
    const comma = emitter.tokens[next].is_punctuation(.comma);
    const end = if (comma) emitter.brackets.code_after(next) orelse return false else next;

    assert(end > first);

    return emitter.brackets.close_of(open) == end;
}

fn quoted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (token.kind != .string) return false;

    const text = token.text(emitter.source);
    return std.mem.startsWith(u8, text, "\"") or std.mem.startsWith(u8, text, "'");
}

fn defined_arguments(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;

    const word = emit.word_before(emitter, pair.open) orelse return false;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "define")) return false;

    if (join.coded_before(emitter, word)) |before| {
        const headed = emitter.tokens[before].kind == .block_start;
        const starts = headed or edge.statement_ended(emitter, before);
        if (!starts) return false;
    }

    const after = emitter.brackets.code_after(pair.close) orelse return false;
    if (!emitter.tokens[after].is_punctuation(.semicolon)) return false;

    const first = emitter.brackets.code_after(pair.open) orelse return false;
    const count = wide.element_count(emitter, pair);
    if (count == 2) return arrayed(emitter, first);
    if (count != 3) return count == 1;
    if (!quoted(emitter, first)) return false;

    const comma = emitter.brackets.code_after(first) orelse return false;
    const second = emitter.brackets.code_after(comma) orelse return false;
    return emitter.tokens[comma].is_punctuation(.comma) and arrayed(emitter, second);
}

fn arrayed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;

    const close = emitter.brackets.close_of(open) orelse return false;
    const after = emitter.brackets.code_after(close) orelse return false;
    return emitter.tokens[after].is_punctuation(.comma);
}

pub fn required_arguments(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const close = join.closing_of(emitter, open) orelse return false;

    if (!required_word(emitter, open)) {
        return defined_arguments(emitter, .{ .close = close, .open = open });
    }

    if (emit.ahead_of(emitter, close)) |after| {
        if (emitter.tokens[after].kind == .block_start) return false;
    }

    var commas: u32 = 0;
    var depth: u32 = 0;
    var words: u32 = 0;
    var sole_string = false;
    var trailing = false;

    for (open + 1..close) |scan| {
        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or walk.substituting(emitter.source, token);

        if (opens) {
            if (depth == 0) trailing = false;

            depth += 1;

            continue;
        }

        if (walk.is_close(token.kind)) {
            depth -|= 1;

            continue;
        }

        if (depth > 0) continue;

        if (token.is_punctuation(.comma)) {
            commas += 1;
            trailing = true;

            continue;
        }

        if (token.kind == .comment) continue;
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;

        sole_string = words == 0 and quoted(emitter, @intCast(scan));
        words += 1;
        trailing = false;
    }

    assert(commas >= @intFromBool(trailing));

    if (commas - @intFromBool(trailing) > 0) return true;
    if (words != 1) return false;
    return sole_string;
}

pub fn body_reach(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    const close = join.closing_of(emitter, open) orelse return open;
    if (emit.ahead_of(emitter, open) == close) return close;
    return open;
}

pub fn hug_lost(emitter: *const Emitter, bounds: struct { end: u32, paren: u32 }) bool {
    assert(bounds.paren < emitter.count);
    assert(bounds.end < emitter.count);

    if (emitter.depth == 0) return false;

    const held = line.frame(emitter);
    const level = emitter.printed + lead.spread_levels(emitter) + lead.chain_levels(emitter);

    if (held.spread == null) return false;
    if (held.hugged == 0) return false;
    if (emitter.brackets.open_of(bounds.paren) != held.hugged) return false;
    if (held.open < emitter.line_first) return false;

    const width = span.printed_columns(emitter, .{ .from = emitter.line_first, .to = bounds.end });
    return level * emitter.options.indent_width + width > emitter.options.line_width;
}

fn guarded(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    const kind = emitter.tokens[cursor.position].kind;
    if (kind.eql(.{ .punctuation = .paren_open })) return guarded_paren(emitter, cursor);
    if (!kind.eql(.{ .punctuation = .bracket_open })) return true;
    if (bracket_grouped(emitter, .{ .close = cursor.close, .open = cursor.position })) return true;
    return guarded_bracket(emitter, cursor);
}

fn guarded_paren(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(emitter.tokens[cursor.position].is_punctuation(.paren_open));

    if (clause.seated(emitter, cursor.position)) return false;

    var closed = false;

    if (emitter.policy.chain_simples) {
        if (emit.word_before(emitter, cursor.position)) |held| {
            const shut = emitter.tokens[held];

            closed = shut.is_punctuation(.bracket_close) or shut.is_punctuation(.paren_close);
        }
    }

    if (calling(emitter, cursor.position)) return true;
    if (closed) return true;

    if (emit.word_before(emitter, cursor.position)) |held| {
        if (call.class_newed(emitter, held)) return true;
        if (sole.quoted_method(emitter, held)) return true;
    }

    if (emit.back_of(emitter, cursor.position)) |star| {
        if (generator_paren(emitter, star)) return true;
    }

    if (signature_paren(emitter, cursor.position)) return true;
    if (split.headed(emitter, cursor.position)) return true;

    if (span.spread_arrows(emitter, cursor.position)) return true;
    return paren_grouped(emitter, .{ .close = cursor.close, .open = cursor.position });
}

fn guarded_bracket(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(emitter.tokens[cursor.position].is_punctuation(.bracket_open));

    var patterned = false;
    var declared = false;

    if (emit.back_of(emitter, cursor.position)) |held| {
        if (join.closing_of(emitter, held)) |shut| patterned =
            pattern_arrayed(emitter, .{ .close = shut, .open = held });

        declared = line.word_is(emitter, held, declared_words);
    }

    var keyed = false;

    if (key_suffixed(emitter, cursor.close)) |held| {
        const token = emitter.tokens[held];

        keyed = token.is_punctuation(.colon) or token.is_punctuation(.paren_open);
    }

    const branched = bind.branched_list(emitter, cursor.position);
    const listed_key = keyed and !branched and !patterned and !declared;
    var typed = true;

    if (emit.word_before(emitter, cursor.position)) |held| typed = !bracket_typed(emitter, held);
    if (listed_key) return false;
    return typed;
}

pub fn key_suffixed(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, close) orelse return null;
    const text = emitter.tokens[held].text(emitter.source);
    var mark: ?u32 = null;

    if (walk.eql(text, "?")) {
        mark = held;
    } else {
        const signed = walk.eql(text, "-") or walk.eql(text, "+");

        if (signed) {
            if (emit.ahead_of(emitter, held)) |after| {
                if (walk.eql(emitter.tokens[after].text(emitter.source), "?")) mark = after;
            }
        }
    }

    const found = mark orelse return held;
    const after = emit.ahead_of(emitter, found) orelse return null;
    if (!emitter.tokens[after].is_punctuation(.colon)) return null;
    return after;
}

pub fn claused_header(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    var depth: u32 = 0;

    for (cursor.position + 1..cursor.close) |scan| {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, @intCast(scan))) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .semicolon })) return true;
        } else {}
    }

    return false;
}

fn settled_stop(emitter: *const Emitter, cursor: core.Cursor) u32 {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    var called = calling(emitter, cursor.position);

    if (!called) {
        if (emit.back_of(emitter, cursor.position)) |held| {
            called = emitter.tokens[held].is_punctuation(.paren_close);
        }
    }

    if (!emitter.policy.body_settles) return cursor.close;
    if (!called) return cursor.close;

    var depth: u32 = 0;
    var last = cursor.position + 1;

    for (cursor.position + 1..cursor.close) |scan| {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, @intCast(scan))) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .comma })) last = @intCast(scan + 1);
        } else {}
    }

    var brace_at = last;

    while (brace_at < cursor.close) : (brace_at += 1) {
        if (body.bodied_brace(emitter, brace_at)) break;
    }

    if (brace_at == cursor.close) return cursor.close;

    const columns = span.printed_columns(emitter, .{ .from = emitter.line_first, .to = brace_at });
    const width = emitter.printed * emitter.options.indent_width + columns;

    if (width > emitter.options.line_width) {
        assert(last <= emitter.count);

        return last;
    }

    return cursor.close;
}

fn settled(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    const stop = settled_stop(emitter, cursor);
    var depth: u32 = 0;
    var opens: [brace.nest_depth_max]u32 = undefined;
    var scan = cursor.position + 1;

    while (scan < stop) {
        const unit = tmpl.templated_unit(emitter, scan) orelse span.jsx_body(emitter, scan);

        if (unit) |held| {
            scan = held + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            if (depth == brace.nest_depth_max) return false;

            if (settled_body(emitter, scan)) |shut| {
                if (shut < stop) {
                    scan = shut + 1;

                    continue;
                }
            }

            opens[depth] = scan;
            depth += 1;
            scan += 1;

            continue;
        }

        if (walk.is_close(kind)) {
            if (depth == 0) return false;

            depth -= 1;

            if (!settled_close(emitter, .{ .open = opens[depth], .scan = scan })) return false;
        }

        scan += 1;
    }

    if (depth == 0) return true;
    return stop < cursor.close;
}

fn settled_close(emitter: *const Emitter, bounds: struct { open: u32, scan: u32 }) bool {
    assert(bounds.open < bounds.scan);
    assert(bounds.scan < emitter.count);

    const empty = emit.ahead_of(emitter, bounds.open) == bounds.scan;
    const bare = emitter.tokens[bounds.open].kind != .block_start;
    const unfilled = if (split.emptied(
        emitter,
        .{ .position = bounds.scan, .previous = bounds.open },
    )) |held| !held else false;
    const emptied = empty and (bare or unfilled);
    const bodied = emitter.policy.body_parts and !empty and body.bodied_brace(emitter, bounds.open);

    const parted = body.parts_at(emitter, .{ .position = bounds.scan, .previous = bounds.open }) and
        !emptied and
        !template_only(emitter, .{ .close = bounds.scan, .open = bounds.open });

    const broken = bodied or parted;
    if (!broken) return true;
    if (settled_held(emitter, .{ .open = bounds.open, .scan = bounds.scan }, bodied)) return true;
    if (ownable(emitter, .{ .close = bounds.scan, .open = bounds.open })) return true;
    return run_paren(emitter, bounds.open);
}

fn settled_held(
    emitter: *const Emitter,
    bounds: struct { open: u32, scan: u32 },
    bodied: bool,
) bool {
    assert(bounds.open < bounds.scan);
    assert(bounds.scan < emitter.count);

    if (!emitter.policy.body_owns) return false;

    const valued = bodied or
        own.bodied_value(emitter, .{ .close = bounds.scan, .position = bounds.open });
    if (!valued) return false;
    if (!body.declared(emitter, bounds.open)) return true;
    return body.class_valued(emitter, bounds.open);
}

fn settled_body(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.body_owns) return null;
    if (!emitter.policy.body_parts) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    if (emit.ahead_of(emitter, open) == close) return null;
    if (!body.bodied_brace(emitter, open)) return null;

    if (body.declared(emitter, open)) {
        if (!body.class_valued(emitter, open)) return null;
    }

    return close;
}

fn template_only(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!calling(emitter, pair.open)) return false;

    const first = emit.ahead_of(emitter, pair.open) orelse return false;
    if (body.parts_at(emitter, .{ .position = first, .previous = pair.open })) return false;

    const head = template_noted_head(emitter, first) orelse return false;
    const end = tmpl.template_whole(emitter, head) orelse return false;
    const after = emit.ahead_of(emitter, end) orelse return false;
    if (after == pair.close) return true;
    return template_noted_head(emitter, after) == pair.close;
}

fn template_noted_head(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[position].kind != .comment) return position;
    if (!own.comment_inline(emitter, position)) return null;
    return emit.ahead_of(emitter, position);
}

fn ownable(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (emitter.policy.body_owns) {
        if (span.wrapped_paren(emitter, pair.open)) return true;
        if (own.wrapper_parens(emitter, pair)) return true;
    }

    if (ownable_ternary(emitter, pair)) return true;
    if (own.value_owned(emitter, pair)) return true;
    if (bracket_lookup(emitter, pair.open)) return true;
    if (mapped_key(emitter, pair.open)) return true;
    if (computed_key(emitter, pair.open)) return true;
    if (value_assigned(emitter, pair)) return true;
    if (!sole.listed(emitter, pair.close)) return false;
    if (!guarded(emitter, .{ .close = pair.close, .position = pair.open })) return false;
    return elements(emitter, .{ .close = pair.close, .position = pair.open });
}

pub fn mapped_key(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;

    var name = emit.ahead_of(emitter, open) orelse return false;

    for (0..mapped_comment_max) |_| {
        if (emitter.tokens[name].kind != .comment) break;

        name = emit.ahead_of(emitter, name) orelse return false;
    }

    if (emitter.tokens[name].kind != .identifier) return false;

    const word = emit.ahead_of(emitter, name) orelse return false;

    assert(word > name);

    if (!walk.eql(emitter.tokens[word].text(emitter.source), "in")) return false;

    const brace_open = mapped_brace(emitter, open) orelse return false;
    return emit.roled(emitter, brace_open, brace.role_type);
}

fn mapped_brace(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.bracket_open));

    var scan = open;

    for (0..mapped_modifier_max + 1) |_| {
        const held = comment.back(emitter, scan) orelse return null;
        if (emitter.tokens[held].kind == .block_start) return held;
        if (!line.word_is(emitter, held, mapped_modifiers)) return null;

        scan = held;
    }

    return null;
}

pub fn hole_commented(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[position].is_punctuation(.comma)) return false;
    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .bracket_open })) return false;

    const prior = emit.back_of(emitter, position) orelse return false;
    if (emitter.tokens[prior].kind != .comment) return false;

    const before = comment.back(emitter, position) orelse return false;
    return before == frame.open or emitter.tokens[before].is_punctuation(.comma);
}

pub fn computed_commented(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;

    const next = emit.ahead_of(emitter, open) orelse return false;
    if (emitter.tokens[next].kind != .comment) return false;
    return computed_key(emitter, open);
}

pub fn computed_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(position < emitter.count);

    if (emitter.depth == 0) return null;

    const open = line.frame(emitter).open;
    const flat = computed_commented(emitter, open) or
        setter_commented(emitter, .{ .open = open, .position = position });

    if (!flat) return null;
    return emitter.printed;
}

fn setter_commented(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.position < emitter.count);

    if (!emitter.policy.comment_suffix) return false;
    if (!setter_parameters(emitter, bounds.open)) return false;

    const held = emit.back_of(emitter, bounds.position) orelse return false;
    return emitter.tokens[held].kind == .comment;
}

pub fn computed_key(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;

    const enclosing = bind.enclosing_open(emitter, open) orelse return false;
    if (emitter.tokens[enclosing].kind != .block_start) return false;
    if (emit.roled(emitter, enclosing, brace.role_jsx_hole)) return false;

    const bodied = body.bodied_brace(emitter, enclosing);

    if (bodied) {
        if (!computed_key_declared(emitter, enclosing)) return false;
    }

    const before = computed_key_before(emitter, open) orelse return false;
    if (before == enclosing) return true;

    const kind = emitter.tokens[before].kind;
    if (kind.eql(.{ .punctuation = .comma })) return emitter.brackets.angles_at(before) == 0;
    if (kind.eql(.{ .punctuation = .semicolon })) return true;
    if (kind != .block_end) return false;
    return bodied or emit.roled(emitter, enclosing, brace.role_type);
}

fn computed_key_declared(emitter: *const Emitter, enclosing: u32) bool {
    assert(enclosing < emitter.count);
    assert(emitter.tokens[enclosing].kind == .block_start);

    const word = body.declared_word(emitter, enclosing) orelse return false;
    const text = emitter.tokens[word].text(emitter.source);

    return walk.eql(text, "class") or walk.eql(text, "interface");
}

fn computed_key_before(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.bracket_open));

    const modifiers: [13][]const u8 = .{
        "*",
        "abstract",
        "accessor",
        "async",
        "declare",
        "get",
        "override",
        "private",
        "protected",
        "public",
        "readonly",
        "set",
        "static",
    };

    var scan = open;
    var readonly_seen = false;

    for (0..12) |_| {
        const held = comment.back(emitter, scan) orelse return null;
        const text = emitter.tokens[held].text(emitter.source);

        if (readonly_seen) {
            const signed = walk.eql(text, "+") or walk.eql(text, "-");

            if (signed) {
                readonly_seen = false;
                scan = held;

                continue;
            }
        }

        if (listed_word(&modifiers, text)) {
            readonly_seen = walk.eql(text, "readonly");
            scan = held;

            continue;
        }

        return held;
    }

    return null;
}

pub fn computed_closed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[close].is_punctuation(.bracket_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;

    assert(open < close);

    return computed_key(emitter, open);
}

pub fn mapped_closed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[close].is_punctuation(.bracket_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;

    assert(open < close);

    return mapped_key(emitter, open);
}

pub fn mapped_expanded(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const name = mapped_name(emitter, open) orelse return false;
    return body.parts_at(emitter, .{ .position = name, .previous = open });
}

pub fn mapped_name(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[open].kind != .block_start) return null;
    if (!emit.roled(emitter, open, brace.role_type)) return null;

    var scan = open;

    for (0..mapped_modifier_max + 1) |_| {
        const held = line.coding(emitter, scan) orelse return null;

        assert(held > scan);

        if (emitter.tokens[held].is_punctuation(.bracket_open)) {
            if (!mapped_key(emitter, held)) return null;
            return emit.ahead_of(emitter, held);
        }

        if (!line.word_is(emitter, held, mapped_modifiers)) return null;

        scan = held;
    }

    return null;
}

pub fn mapped_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    const opened = emitter.tokens[step.previous].is_punctuation(.bracket_open);
    const closed = emitter.tokens[step.position].is_punctuation(.bracket_close);

    if (opened) return mapped_key(emitter, step.previous) or computed_key(emitter, step.previous);
    if (closed) {
        return mapped_closed(emitter, step.position) or computed_closed(emitter, step.position);
    }

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .bracket_open })) return false;
    if (!mapped_key(emitter, frame.open)) return false;
    if (line.word_is(emitter, step.position, mapped_words)) return true;
    return line.word_is(emitter, step.previous, mapped_words);
}

pub fn lookup_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[step.previous].kind == .comment) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;

    if (emitter.tokens[step.previous].is_punctuation(.bracket_open)) {
        if (!bracket_lookup(emitter, step.previous)) return false;

        const close = join.closing_of(emitter, step.previous) orelse return false;
        return !comment.standing_in(emitter, .{ .from = step.previous, .to = close });
    }

    if (emitter.tokens[step.position].is_punctuation(.bracket_close)) {
        const open = emitter.brackets.open_of(step.position) orelse return false;
        if (!bracket_lookup(emitter, open)) return false;
        return !comment.standing_in(emitter, .{ .from = open, .to = step.position });
    }

    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!bracket_lookup(emitter, frame.open)) return false;
    if (comment.standing_in(emitter, .{ .from = frame.open, .to = frame.close })) return false;
    return span.wrapping_operator(emitter, step.previous);
}

fn ownable_ternary(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;

    const held = emit.ahead_of(emitter, pair.open) orelse return false;
    if (held >= pair.close) return false;
    return tern.ternary_owns(emitter, held);
}

pub fn value_assigned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (calling(emitter, pair.open)) return false;
    if (split.headed(emitter, pair.open)) return false;

    var depth: u32 = 0;

    for (pair.open + 1..pair.close) |index| {
        const scan: u32 = @intCast(index);
        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or bind.spans_open(emitter, scan);

        if (opens) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .assign })) return true;
        } else {}
    }

    return false;
}

pub fn elements(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    const edged_open = walk.is_open(emitter.tokens[cursor.position].kind);

    var state: Elements = .{
        .angles = 0,
        .commas = 0,
        .found = false,
        .templates = false,
        .previous = cursor.position,
    };

    var scan = cursor.position + 1;

    while (scan < cursor.close) {
        const token = emitter.tokens[scan];
        const blank = token.kind == .newline or token.length == 0;

        if (blank) {
            scan += 1;

            continue;
        }

        if (own.parenthesized(emitter, scan)) |held| {
            state.previous = held;
            state.found = true;
            scan = held + 1;

            continue;
        }

        if (tmpl.templated_unit(emitter, scan)) |held| {
            if (!elements_template(emitter, .{ .end = held, .scan = scan }, edged_open, &state)) {
                return false;
            }

            scan = held + 1;

            continue;
        }

        if (walk.is_open(token.kind)) {
            const held = join.closing_of(emitter, scan) orelse return false;
            if (held >= cursor.close) return false;

            if (!edged_open) {
                const parted =
                    elements_blanked(emitter, .{ .position = scan, .previous = state.previous });
                if (parted) return false;
            }

            state.found = true;
            state.previous = held;
            scan = held + 1;

            continue;
        }

        const step: TokenAt = .{ .close = cursor.close, .position = cursor.position, .scan = scan };
        if (!elements_token(emitter, step, edged_open, &state)) return false;

        scan += 1;
    }

    return elements_done(emitter, cursor, edged_open, &state);
}

fn elements_template(
    emitter: *const Emitter,
    bounds: struct { end: u32, scan: u32 },
    edged_open: bool,
    state: *Elements,
) bool {
    assert(bounds.scan <= bounds.end);
    assert(bounds.end < emitter.count);

    if (!edged_open) {
        const step: core.Step = .{ .position = bounds.scan, .previous = state.previous };
        if (elements_blanked(emitter, step)) return false;
    }

    state.templates = state.templates or
        tmpl.template_lined(emitter, .{ .end = bounds.end, .open = bounds.scan });
    state.previous = bounds.end;
    state.found = true;

    return true;
}

fn elements_done(
    emitter: *const Emitter,
    cursor: core.Cursor,
    edged_open: bool,
    state: *const Elements,
) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);
    assert(state.previous < cursor.close);

    if (!state.found) return false;

    if (!edged_open) {
        if (elements_blanked(
            emitter,
            .{ .position = cursor.close, .previous = state.previous },
        )) return false;
    }

    const trailing: u32 = @intFromBool(emitter.tokens[state.previous].is_punctuation(.comma));
    if (state.commas > trailing) return true;
    if (!state.templates) return true;
    if (!emitter.policy.chain_simples) return false;
    return !template_sole(emitter, .{ .close = cursor.close, .open = cursor.position });
}

pub fn template_joined(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return false;

    const open = emit.opened(emitter, close) orelse return false;
    if (!template_sole(emitter, .{ .close = close, .open = open })) return false;
    return !elements(emitter, .{ .close = close, .position = open });
}

fn template_sole(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (template_only(emitter, pair)) return true;

    const head = emit.ahead_of(emitter, pair.open) orelse return false;
    if (head >= pair.close) return false;
    if (!calling(emitter, pair.open)) return false;
    if (body.parts_at(emitter, .{ .position = head, .previous = pair.open })) return false;

    var scan = head;

    for (0..template_tag_scan_max) |_| {
        const token = emitter.tokens[scan];

        if (token.kind != .identifier) {
            if (!emit.is_dot(emitter, scan)) break;
        }

        const held = emit.ahead_of(emitter, scan) orelse return false;
        if (held >= pair.close) return false;

        scan = held;
    }

    if (scan <= head) return false;

    const token = emitter.tokens[scan];
    if (token.offset != emitter.tokens[scan - 1].end()) return false;

    const text = token.text(emitter.source);
    if (text.len == 0) return false;
    if (text[0] != '`') return false;

    const end = tmpl.template_whole(emitter, scan) orelse return false;
    return emit.ahead_of(emitter, end) == pair.close;
}

fn elements_token(
    emitter: *const Emitter,
    bounds: TokenAt,
    edged_open: bool,
    state: *Elements,
) bool {
    assert(bounds.position < bounds.scan);
    assert(bounds.scan < bounds.close);

    const token = emitter.tokens[bounds.scan];
    if (walk.is_close(token.kind)) return false;

    if (token.kind == .comment) {
        if (!elements_comment(
            emitter,
            .{ .close = bounds.close, .previous = state.previous, .scan = bounds.scan },
        )) return false;
    }

    if (!edged_open) {
        if (elements_blanked(
            emitter,
            .{ .position = bounds.scan, .previous = state.previous },
        )) return false;
    }

    if (!elemental(
        emitter,
        .{ .position = bounds.position, .previous = state.previous, .scan = bounds.scan },
    )) return false;

    if (emitter.policy.angle_types) {
        var brackets: u32 = 0;
        const text = token.text(emitter.source);

        emit.opened_type(text, .{ .angles = &state.angles, .brackets = &brackets });
    }

    const comma_parts = state.angles == 0 and token.is_punctuation(.comma);
    const ticked = token.kind == .string and walk.eql(token.text(emitter.source), "`");

    state.commas += @intFromBool(comma_parts);
    state.found = true;
    state.previous = bounds.scan;
    state.templates = state.templates or (!emitter.policy.template_units and ticked);

    return true;
}

fn annotated_comment(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    if (!emitter.policy.comment_suffix) return false;

    const text = emitter.tokens[position].text(emitter.source);
    if (std.mem.startsWith(u8, text, "//")) return false;
    if (std.mem.findScalar(u8, text, '\n') != null) return false;

    const colon = emit.back_of(emitter, position) orelse return false;
    return unite.annotation_colon(emitter, colon);
}

fn elements_blanked(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    if (emitter.policy.spread_blanks) return false;
    return blanked(emitter, step);
}

fn elements_comment(
    emitter: *const Emitter,
    bounds: struct { close: u32, previous: u32, scan: u32 },
) bool {
    assert(bounds.scan < bounds.close);
    assert(emitter.tokens[bounds.scan].kind == .comment);

    if (inline_comment(emitter, .{ .close = bounds.close, .position = bounds.scan })) return true;
    if (trailing_comment(
        emitter,
        .{ .close = bounds.close, .position = bounds.scan, .previous = bounds.previous },
    )) return true;
    if (annotated_comment(emitter, bounds.scan)) return true;
    if (branch_comment(emitter, bounds.scan)) return true;
    if (tagged_comment(emitter, bounds.scan)) return true;
    return standing_comment(
        emitter,
        .{ .close = bounds.close, .position = bounds.scan, .previous = bounds.previous },
    );
}

fn tagged_comment(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    const coded = line.coding(emitter, position) orelse return false;
    return emit.roled(emitter, coded, brace.role_jsx_wrap);
}

fn branch_comment(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    if (!emitter.policy.comment_suffix) return false;

    const mark = join.coded_before(emitter, position) orelse return false;
    const text = emitter.tokens[mark].text(emitter.source);

    assert(mark < position);

    if (walk.eql(text, "?")) return !tern.optional(emitter, mark);
    if (!walk.eql(text, ":")) return false;

    const open = bind.enclosing_open(emitter, mark) orelse 0;
    return tern.ternary_within(emitter, .{ .colon = mark, .stop = open });
}

fn elemental(
    emitter: *const Emitter,
    bounds: struct { position: u32, previous: u32, scan: u32 },
) bool {
    assert(bounds.position < bounds.scan);
    assert(bounds.previous < bounds.scan);

    const token = emitter.tokens[bounds.scan];

    const semicolon = token.is_punctuation(.semicolon) and !emitter.typed and
        !span.typed_open(emitter, bounds.position) and !split.headed(emitter, bounds.position);

    const prefixed = emitter.policy.prefix_words.len > 0 and
        listed_word(emitter.policy.prefix_words, "...");

    const ranged = walk.eql(token.text(emitter.source), "...") and !prefixed;

    if (semicolon) return false;
    if (ranged) return false;

    const prior_comma = emitter.tokens[bounds.previous].is_punctuation(.comma);
    const elided = token.is_punctuation(.comma) and
        (bounds.previous == bounds.position or prior_comma);
    const holed = emitter.tokens[bounds.position].is_punctuation(.bracket_open);

    if (!elided) return true;
    return holed;
}

pub fn specifier_blanked(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.depth == 0) return false;
    return split.specifier_open(emitter, line.frame(emitter).open);
}

pub fn tuple_blanked(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (!frame.kind.eql(.{ .punctuation = .bracket_open })) return false;
    return emit.roled(emitter, frame.open, brace.role_type);
}

pub fn blanked(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous <= step.position);
    assert(step.position < emitter.count);

    const from = emitter.tokens[step.previous].end();
    return body.parted_by(
        emitter,
        .{ .from = from, .to = emitter.tokens[step.position].offset },
    ) > 1;
}

fn standing_comment(
    emitter: *const Emitter,
    bounds: struct { close: u32, position: u32, previous: u32 },
) bool {
    assert(bounds.position < bounds.close);
    assert(bounds.close < emitter.count);

    const token = emitter.tokens[bounds.position];
    const text = token.text(emitter.source);
    if (token.kind != .comment) return false;
    if (!std.mem.startsWith(u8, text, "//")) {
        if (!std.mem.startsWith(u8, text, "/*")) return false;
    }

    if (!body.parts_at(
        emitter,
        .{ .position = bounds.position, .previous = bounds.previous },
    )) return false;

    const held = emit.ahead_of(emitter, bounds.position) orelse return false;

    if (held != bounds.close) {
        if (!body.parts_at(
            emitter,
            .{ .position = held, .previous = bounds.position },
        )) return false;
    }

    if (emitter.brackets.code_after(bounds.position)) |code| {
        assert(code > bounds.position);

        if (code < bounds.close) return true;
    }

    if (emitter.policy.comment_suffix) return true;
    return std.mem.startsWith(u8, text, "//");
}

fn trailing_comment(
    emitter: *const Emitter,
    bounds: struct { close: u32, position: u32, previous: u32 },
) bool {
    assert(bounds.position < bounds.close);
    assert(bounds.close < emitter.count);

    const token = emitter.tokens[bounds.position];
    const text = token.text(emitter.source);
    if (token.kind != .comment) return false;

    if (jsx.comment_held(emitter, bounds.position)) {
        if (emitter.tokens[bounds.close].is_punctuation(.paren_close)) return false;
    }

    if (!std.mem.startsWith(u8, text, "//")) {
        const blocked = std.mem.startsWith(u8, text, "/*");
        const multiline = std.mem.findScalar(u8, text, '\n') != null;
        const spanning = blocked and multiline and
            emit.ahead_of(emitter, bounds.position) == bounds.close;
        if (!spanning) return false;
    }

    if (bounds.previous == bounds.position) return false;
    if (body.parts_at(
        emitter,
        .{ .position = bounds.position, .previous = bounds.previous },
    )) return false;

    const held = emit.ahead_of(emitter, bounds.position) orelse return false;
    if (held == bounds.close) return true;
    return body.parts_at(emitter, .{ .position = held, .previous = bounds.position });
}

fn inline_comment(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    const token = emitter.tokens[cursor.position];
    if (token.kind != .comment) return false;
    if (!emitter.policy.inline_comments) return false;

    const text = token.text(emitter.source);
    if (!std.mem.startsWith(u8, text, "/*")) return false;

    if (!emitter.policy.comment_suffix) {
        if (std.mem.findScalar(u8, text, '\n') != null) return false;
    }

    const held = emit.ahead_of(emitter, cursor.position) orelse return false;
    if (held == cursor.close) return true;
    if (!body.parts_at(emitter, .{ .position = held, .previous = cursor.position })) return true;
    if (span.operator_leads(emitter, held)) return true;
    if (inline_comment_barred(emitter, held)) return true;
    if (inline_comment_parted(emitter, cursor.position)) return true;
    return branch_leads(emitter, .{ .close = cursor.close, .position = held });
}

fn inline_comment_parted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    if (!emitter.policy.comment_suffix) return false;

    const coded = comment.back(emitter, position) orelse return false;
    const token = emitter.tokens[coded];
    const ended = token.is_punctuation(.semicolon) or token.ends_a_value();

    if (!ended) return false;
    return !body.parts_at(emitter, .{ .position = position, .previous = coded });
}

fn inline_comment_barred(emitter: *const Emitter, bar: u32) bool {
    assert(bar < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.comment_suffix) return false;
    return walk.eql(emitter.tokens[bar].text(emitter.source), "|");
}

fn branch_leads(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < emitter.count);
    assert(cursor.close < emitter.count);

    const text = emitter.tokens[cursor.position].text(emitter.source);
    if (walk.eql(text, "?")) return !tern.optional(emitter, cursor.position);
    if (!walk.eql(text, ":")) return false;

    const open = emitter.brackets.open_of(cursor.close) orelse return false;
    return tern.ternary_within(emitter, .{ .colon = cursor.position, .stop = open });
}

pub fn parameter_type_unparted(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[open].kind != .block_start) return false;

    const shut = join.closing_of(emitter, open) orelse return false;
    const after = emit.ahead_of(emitter, shut) orelse return false;
    const ended = emitter.tokens[after];

    const whole = ended.is_punctuation(.paren_close) or ended.is_punctuation(.comma) or
        ended.is_punctuation(.assign);

    if (!whole) return false;

    const colon = emit.back_of(emitter, open) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    var name = emit.back_of(emitter, colon) orelse return false;

    if (walk.eql(emitter.tokens[name].text(emitter.source), "?")) {
        name = emit.back_of(emitter, name) orelse return false;
    }

    if (emitter.tokens[name].kind != .identifier) return false;

    const paren = emit.back_of(emitter, name) orelse return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return false;
    if (parameter_expands(emitter, paren)) return false;

    const closed = join.closing_of(emitter, paren) orelse return false;
    return wide.element_count(emitter, .{ .close = closed, .open = paren }) == 1;
}

pub fn paren_grouped(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (core.memo_found(
        emitter,
        .paren_grouped,
        .{ .argument = pair.close, .position = pair.open },
    )) |answer| return answer == 1;

    const held = paren_grouped_scanned(emitter, pair);

    core.memo_store(
        emitter,
        .paren_grouped,
        .{ .answer = @intFromBool(held), .argument = pair.close, .position = pair.open },
    );

    return held;
}

fn paren_grouped_scanned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (calling(emitter, pair.open)) return false;
    if (split.headed(emitter, pair.open)) return false;
    if (arrow_sequenced(emitter, pair.open)) return true;
    if (paren_grouped_commented(emitter, pair)) return true;

    const unary = paren_grouped_unary(emitter, pair.open);
    const after = line.coding(emitter, pair.close);
    const member_led = paren_grouped_membered(emitter, pair, after);

    if (paren_cast_valued(emitter, pair)) return true;
    if (unary_commented(emitter, pair)) return true;

    if (paren_grouped_owned(emitter, pair.open)) {
        if (paren_operated(emitter, pair)) return true;
    }

    if (paren_tested(emitter, pair)) return true;

    if (!unary) {
        if (!member_led) return false;
    }

    if (member_led) {
        if (paren_conditional(emitter, pair)) {
            if (!paren_valued(emitter, pair.open)) return false;
        }
    }

    const member: ?u32 = if (member_led) after else null;
    if (paren_bare(emitter, pair, unary, member)) return false;
    if (paren_operated(emitter, pair)) return true;
    if (!member_led) return false;
    return paren_headed(emitter, pair);
}

fn paren_grouped_commented(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const held = emit.back_of(emitter, pair.open) orelse return false;
    if (emitter.tokens[held].kind != .comment) return false;
    if (emit.roled(emitter, pair.open, brace.role_type)) return false;
    if (body.parts_at(emitter, .{ .position = pair.open, .previous = held })) return false;

    if (!sole.cast_commented(emitter, pair.open)) {
        if (paren_arrowed(emitter, pair)) return false;
        if (bind.sequence_arrowed(emitter, pair.close)) return false;
    }

    return !own.wrapper_parens(emitter, pair);
}

fn paren_arrowed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or bind.spans_open(emitter, scan);

        if (opens) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const text = emitter.tokens[scan].text(emitter.source);
            if (walk.eql(text, "=>")) return true;
            if (walk.eql(text, "?")) return tern.optional(emitter, scan);
            if (emitter.tokens[scan].is_punctuation(.comma)) return false;
        } else {}
    }

    return false;
}

fn paren_grouped_unary(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const held = emit.back_of(emitter, open) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);
    if (walk.eql(text, "!")) return true;
    if (walk.eql(text, "~")) return true;
    if (call.unary_at(emitter, held)) return true;
    return unary_worded(emitter, held);
}

fn paren_grouped_membered(emitter: *const Emitter, pair: core.Pair, after: ?u32) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);
    if (after) |held| assert(held < emitter.count);

    const held = after orelse return false;
    if (emit.is_dot(emitter, held)) return true;

    const token = emitter.tokens[held];
    if (token.is_punctuation(.bracket_open)) return true;
    if (token.is_punctuation(.paren_open)) return true;
    if (!walk.eql(token.text(emitter.source), "!")) return false;
    return paren_conditional(emitter, pair);
}

fn paren_grouped_owned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const held = comment.back(emitter, open) orelse return false;
    if (!emitter.tokens[held].is_punctuation(.paren_open)) return false;

    const shut = emitter.brackets.close_of(held) orelse return false;
    return unary_commented(emitter, .{ .close = shut, .open = held });
}

fn unary_worded(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!line.word_is(emitter, word, unary_word_list)) return false;

    const held = emit.back_of(emitter, word) orelse return true;
    return !emit.is_dot(emitter, held);
}

fn paren_bare(emitter: *const Emitter, pair: core.Pair, unary: bool, member: ?u32) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);
    if (member) |held| assert(held < emitter.count);

    if (member) |held| {
        if (paren_assigned(emitter, pair)) return true;
        if (unary) return false;
        if (!emitter.tokens[held].is_punctuation(.bracket_open)) return false;
        if (!paren_operated(emitter, pair)) return false;
        return !paren_headed(emitter, pair);
    }

    if (!unary) return false;
    if (paren_conditional(emitter, pair)) return true;
    return paren_assigned(emitter, pair);
}

fn unary_commented(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const held = emit.back_of(emitter, pair.open) orelse return false;

    if (!call.unary_at(emitter, held)) {
        const text = emitter.tokens[held].text(emitter.source);
        const worded = listed_word(unary_word_list, text) or walk.eql(text, "yield");
        if (!worded) return false;
    }

    if (emit.ahead_of(emitter, pair.open)) |inner| {
        if (emitter.tokens[inner].kind == .comment) return true;
    }

    const tail = emit.back_of(emitter, pair.close) orelse return false;
    return emitter.tokens[tail].kind == .comment;
}

fn paren_valued(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, open) orelse return false;
    var seat = before;

    if (line.word_is(emitter, before, &.{"new"})) {
        seat = emit.back_of(emitter, before) orelse before;
    }

    if (split.unsourced(emitter)) {
        if (seat != before) return paren_constructed(emitter, .{ .open = open, .seat = seat });
        if (paren_delegated(emitter, seat)) return true;
        if (call.unary_at(emitter, seat)) return true;
        if (unary_worded(emitter, seat)) return true;
        if (listed_word(paren_signs, emitter.tokens[seat].text(emitter.source))) return false;
    }

    if (!paren_seated(emitter, seat)) return false;

    const stop = link.chain_stop(emitter, open) orelse return true;
    const held = emit.ahead_of(emitter, stop) orelse return true;
    const token = emitter.tokens[held];
    if (walk.is_close(token.kind)) return true;
    if (token.is_punctuation(.comma)) return true;
    return token.is_punctuation(.semicolon);
}

fn paren_seated(emitter: *const Emitter, seat: u32) bool {
    assert(seat < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (listed_word(paren_values, emitter.tokens[seat].text(emitter.source))) return true;
    return split.unsourced(emitter) and own.compound_assign(emitter, seat);
}

fn paren_constructed(emitter: *const Emitter, bounds: struct { open: u32, seat: u32 }) bool {
    assert(bounds.seat < bounds.open);
    assert(bounds.open < emitter.count);

    const unary = call.unary_at(emitter, bounds.seat) or unary_worded(emitter, bounds.seat);

    if (!unary) {
        const text = emitter.tokens[bounds.seat].text(emitter.source);
        if (listed_word(paren_signs, text)) return false;

        const valued =
            paren_seated(emitter, bounds.seat) or paren_delegated(emitter, bounds.seat);
        if (!valued) return false;
    }

    const stop = constructed_stop(emitter, bounds.open) orelse return false;
    const held = emit.ahead_of(emitter, stop) orelse return true;
    const token = emitter.tokens[held];

    if (unary) {
        const text = token.text(emitter.source);
        if (emit.is_dot(emitter, held)) return false;
        return !(walk.is_open(token.kind) or walk.eql(text, "!"));
    }

    if (walk.is_close(token.kind)) return true;
    if (token.is_punctuation(.comma)) return true;
    return token.is_punctuation(.semicolon);
}

fn constructed_stop(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    var scan = join.closing_of(emitter, open) orelse return null;

    for (0..define_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return scan;
        const token = emitter.tokens[held];
        if (token.is_punctuation(.paren_open)) return join.closing_of(emitter, held);

        if (token.is_punctuation(.bracket_open)) {
            scan = join.closing_of(emitter, held) orelse return null;
        } else if (emit.is_dot(emitter, held)) {
            scan = emit.ahead_of(emitter, held) orelse return null;
        } else if (walk.eql(token.text(emitter.source), "!")) {
            scan = held;
        } else {
            return scan;
        }
    }

    return null;
}

fn paren_delegated(emitter: *const Emitter, seat: u32) bool {
    assert(seat < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[seat].text(emitter.source), "*")) return false;

    const word = emit.back_of(emitter, seat) orelse return false;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "yield")) return false;

    const held = emit.back_of(emitter, word) orelse return true;
    return !emit.is_dot(emitter, held);
}

fn paren_cast_valued(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const word = emit.ahead_of(emitter, pair.close) orelse return false;
    if (!listed_word(cast_words, emitter.tokens[word].text(emitter.source))) return false;

    const before = emit.back_of(emitter, pair.open) orelse return false;
    const valued = paren_seated(emitter, before);

    if (!valued) {
        const delegated = split.unsourced(emitter) and paren_delegated(emitter, before);
        if (!delegated) return false;
    }

    if (split.unsourced(emitter)) {
        if (paren_grouped_unary(emitter, pair.open)) return false;
        if (listed_word(paren_signs, emitter.tokens[before].text(emitter.source))) return false;
    }

    if (!paren_conditional(emitter, pair)) return false;
    return cast_type_whole(emitter, word);
}

fn cast_type_whole(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = word;

    for (0..cast_type_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return true;
        const token = emitter.tokens[held];
        if (walk.is_close(token.kind)) return true;
        if (token.is_punctuation(.comma)) return true;
        if (token.is_punctuation(.semicolon)) return true;

        if (scan != word) {
            if (cast_type_parted(emitter, .{ .held = held, .scan = scan })) return true;
        }

        scan = cast_type_step(emitter, held) orelse return false;
    }

    return false;
}

fn cast_type_parted(emitter: *const Emitter, bounds: struct { held: u32, scan: u32 }) bool {
    assert(bounds.scan < bounds.held);
    assert(bounds.held < emitter.count);

    if (!body.parts_at(
        emitter,
        .{ .position = bounds.held, .previous = bounds.scan },
    )) return false;
    return !listed_word(cast_joints, emitter.tokens[bounds.held].text(emitter.source));
}

fn cast_type_step(emitter: *const Emitter, held: u32) ?u32 {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[held];
    const text = token.text(emitter.source);
    if (walk.eql(text, "<")) return join.angle_close(emitter, held) orelse held;
    if (walk.is_open(token.kind)) return join.closing_of(emitter, held);
    if (listed_word(cast_links, text)) return held;

    const worded = switch (token.kind) {
        .identifier, .keyword, .number, .string => true,
        .block_end, .block_start, .comment, .newline, .punctuation => false,
    };

    if (!worded) return null;
    if (listed_word(cast_type_words, text)) return null;
    return held;
}

fn paren_assigned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or bind.spans_open(emitter, scan);

        if (opens) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else {}

        if (depth != 0) continue;
        if (kind.eql(.{ .punctuation = .assign })) return true;
        if (own.compound_assign(emitter, scan)) return true;
    }

    return false;
}

pub fn ternary_closed(emitter: *const Emitter, position: u32) bool {
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (position >= emitter.count) return false;
    if (!emitter.tokens[position].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(position) orelse return false;

    assert(open < position);

    if (calling(emitter, open)) return false;
    if (split.headed(emitter, open)) return false;

    const held = emit.ahead_of(emitter, position) orelse return false;
    if (!emit.is_dot(emitter, held)) return false;
    if (member_targeted(emitter, position)) return false;
    if (!paren_conditional(emitter, .{ .close = position, .open = open })) return false;
    return !paren_valued(emitter, open);
}

fn member_targeted(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const dot = emit.ahead_of(emitter, close) orelse return false;
    const name = emit.ahead_of(emitter, dot) orelse return false;
    const after = emit.ahead_of(emitter, name) orelse return false;
    const token = emitter.tokens[after];
    if (token.is_punctuation(.assign)) return true;
    if (own.compound_assign(emitter, after)) return true;

    const text = token.text(emitter.source);
    return walk.eql(text, "++") or walk.eql(text, "--");
}

fn paren_headed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) {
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
            const text = emitter.tokens[scan].text(emitter.source);
            if (walk.eql(text, "=>")) return false;
            if (paren_headed_word(text)) return true;
        } else {}

        scan += 1;
    }

    return false;
}

fn paren_headed_word(text: []const u8) bool {
    if (walk.eql(text, "as")) return true;
    if (walk.eql(text, "await")) return true;
    return walk.eql(text, "?");
}

pub fn bracket_grouped(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[pair.open].is_punctuation(.bracket_open)) return false;

    const head = emit.ahead_of(emitter, pair.open) orelse return false;
    if (head == pair.close) return false;

    if (emitter.tokens[head].kind == .number) {
        if (emit.ahead_of(emitter, head) == pair.close) return false;
    }

    if (cast_tupled(emitter, pair.open)) return true;
    if (bracket_grouped_typed(emitter, pair.open)) return false;

    var assigned = false;

    if (emit.ahead_of(emitter, pair.close)) |held| {
        assigned = emitter.tokens[held].is_punctuation(.assign);
    }

    if (!bracket_lookup(emitter, pair.open)) return false;

    if (!assigned) {
        if (bracket_member_followed(emitter, pair.close)) {
            if (bracket_member_fits(emitter, pair)) return false;
        }
    }

    return true;
}

fn bracket_member_followed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const dot = emit.ahead_of(emitter, close) orelse return false;
    if (!emit.is_dot(emitter, dot)) return false;
    return link.member_grouped(emitter, dot);
}

fn bracket_member_fits(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const spread = emitter.depth > 0 and spreads(emitter);

    const from = if (spread)
        chain_headed(emitter, pair.open) orelse emitter.line_first
    else
        emitter.line_first;

    const level = @max(emitter.printed, emitter.levels) + span.spread_count(emitter) +
        span.wrap_levels(emitter);
    const columns = span.printed_columns(emitter, .{ .from = from, .to = pair.close });

    return level * emitter.options.indent_width + columns <= emitter.options.line_width;
}

fn bracket_grouped_typed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.typed) return true;
    if (tern.typed_frame(emitter)) return true;
    if (cast_lookup(emitter, open)) return true;
    if (!bracket_lookup(emitter, open)) return false;

    if (emit.word_before(emitter, open)) |word| {
        if (listed_word(cast_words, emitter.tokens[word].text(emitter.source))) return false;
    }

    const held = emit.ahead_of(emitter, open) orelse return false;
    return emit.roled(emitter, held, brace.role_type);
}

pub fn bracket_lookup(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;

    const held = comment.back(emitter, open) orelse return false;
    const token = emitter.tokens[held];

    assert(held < open);

    if (walk.eql(token.text(emitter.source), "?.")) return true;
    if (walk.substituting(emitter.source, token)) return false;
    if (bracket_typed(emitter, held)) return true;

    const other = token.is_keyword(.other);
    const worded = !other or line.word_is(emitter, held, emitter.policy.operand_words);
    const braced = token.kind != .block_end or bracket_braced(emitter, held);
    const valued = token.ends_a_value() or line.nonnull_ended(emitter, held);

    return valued and worded and braced;
}

pub fn bracket_typed(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[held].text(emitter.source), ">")) return false;
    if (emitter.brackets.angles_at(held) == 0) return false;
    return wrap.cast_open(emitter, held) == null;
}

fn bracket_braced(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.tokens[held].kind == .block_end);

    const found = emitter.brackets.open_of(held) orelse return false;
    return !body.bodied_brace(emitter, found);
}

pub fn loop_closed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.tokens[position].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(position) orelse return false;

    assert(open < position);

    return headed_loop(emitter, open);
}

pub fn loop_joined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    if (emitter.tokens[position].kind == .comment) return false;
    return headed_loop(emitter, line.frame(emitter).open);
}

pub fn headed_loop(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!split.headed(emitter, open)) return false;

    const word = emit.word_before(emitter, open) orelse return false;
    const held = line.loop_awaited(emitter, word) orelse word;
    if (!walk.eql(emitter.tokens[held].text(emitter.source), "for")) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    return !claused_header(emitter, .{ .close = close, .position = open });
}

pub fn numeric(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close <= emitter.count);

    var numbered_any = false;
    var scan = cursor.position + 1;

    while (scan < cursor.close) : (scan += 1) {
        const token = emitter.tokens[scan];

        if (token.kind == .comment) {
            if (numeric_trailing_line(emitter, .{ .open = cursor.position, .scan = scan })) {
                return false;
            }

            continue;
        }

        const text = token.text(emitter.source);
        const numbered = token.kind == .number and !std.mem.endsWith(u8, text, "n");
        const signed = listed_word(numeric_words, text);
        const held = token.kind == .newline or token.length == 0 or numbered or signed;
        if (!held) return false;

        numbered_any = numbered_any or numbered;
    }

    return numbered_any;
}

fn numeric_trailing_line(
    emitter: *const Emitter,
    bounds: struct { open: u32, scan: u32 },
) bool {
    assert(bounds.open < bounds.scan);
    assert(bounds.scan < emitter.count);

    const token = emitter.tokens[bounds.scan];
    if (!std.mem.startsWith(u8, token.text(emitter.source), "//")) return false;

    const previous = emit.back_of(emitter, bounds.scan) orelse return false;
    if (previous <= bounds.open) return false;
    return !body.parts_at(emitter, .{ .position = bounds.scan, .previous = previous });
}

pub fn fill_last_commented(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < emitter.count);
    assert(cursor.close <= emitter.count);

    if (cursor.position >= cursor.close) return false;

    var saw_comma = false;
    var saw_comment = false;
    var scan = cursor.position;

    while (scan < cursor.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;

        if (token.kind == .comment) {
            const lined = std.mem.startsWith(u8, token.text(emitter.source), "//");
            const standalone = lined or comment_standing(emitter, scan);

            if (standalone) saw_comment = true;

            continue;
        }

        if (token.is_punctuation(.comma)) {
            if (saw_comma) return false;

            saw_comma = true;

            continue;
        }

        if (saw_comma) return false;
        if (saw_comment) return false;
    }

    return saw_comment;
}

pub fn member_worded(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const frame = edge.statement_member_frame(emitter, word);
    const answer = edge.statement_evaluated(emitter, &frame);
    return answer.verdict;
}

pub fn member_worded_step(
    emitter: *const Emitter,
    frame: *edge.Member,
    answer: ?edge.StatementAnswer,
) edge.StatementStep {
    assert(frame.word < emitter.count);
    assert(frame.open <= frame.word);
    if (answer) |held| assert(held != .head or held.head == null or held.head.? < emitter.count);

    const returned = answer orelse return member_worded_start(emitter, frame);
    const head = returned.head orelse return .{ .done = .{ .verdict = false } };

    assert(frame.open < frame.word);
    assert(head <= frame.open);

    return .{ .done = .{ .verdict = member_headed(
        emitter,
        .{ .head = head, .open = frame.open },
    ) } };
}

fn member_worded_start(emitter: *const Emitter, frame: *edge.Member) edge.StatementStep {
    assert(frame.word < emitter.count);
    assert(frame.open == frame.word);

    const missed: edge.StatementStep = .{ .done = .{ .verdict = false } };

    if (emit.back_of(emitter, frame.word)) |held| {
        if (emit.is_dot(emitter, held)) return .{ .done = .{ .verdict = true } };
    }

    if (member_listed(emitter, frame.word)) return .{ .done = .{ .verdict = true } };

    const open = member_keyword(emitter, frame.word) orelse return missed;

    assert(open < frame.word);

    if (emitter.tokens[open].kind != .block_start) return missed;
    if (span.type_framed(emitter, open)) return .{ .done = .{ .verdict = true } };

    frame.open = open;

    return .{ .call = edge.statement_scan_frame(emitter, open, true) };
}

fn member_listed(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = emit.ahead_of(emitter, word) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const body_open = emit.ahead_of(emitter, close) orelse return false;
    if (emitter.tokens[body_open].kind != .block_start) return false;

    const before = join.coded_before(emitter, word) orelse return false;
    if (emitter.tokens[before].is_punctuation(.comma)) return true;
    if (emitter.tokens[before].kind != .block_start) return false;

    const seat = join.coded_before(emitter, before) orelse return false;
    const seat_token = emitter.tokens[seat];
    if (seat_token.is_punctuation(.assign)) return true;
    if (seat_token.is_punctuation(.paren_open)) return true;
    if (seat_token.is_punctuation(.bracket_open)) return true;
    if (seat_token.is_punctuation(.comma)) return true;
    return seat_token.is_keyword(.@"return");
}

fn member_keyword(emitter: *const Emitter, word: u32) ?u32 {
    assert(word < emitter.count);

    const after = emit.ahead_of(emitter, word) orelse return null;
    const text = emitter.tokens[after].text(emitter.source);
    const angle_marked = walk.eql(text, "<") or walk.eql(text, "?");
    const parametered = emitter.tokens[after].is_punctuation(.paren_open) or angle_marked;
    if (!parametered) return null;

    const before = join.coded_before(emitter, word) orelse return null;
    const kind = emitter.tokens[before].kind;

    const headed = kind == .block_start or kind == .block_end or
        kind.eql(.{ .punctuation = .semicolon }) or
        listed_word(member_modifiers, emitter.tokens[before].text(emitter.source));

    assert(before < word);

    if (!headed) return null;

    const open = member_open(emitter, word) orelse return null;

    assert(open < word);

    return open;
}

fn member_headed(emitter: *const Emitter, bounds: struct { head: u32, open: u32 }) bool {
    assert(bounds.head <= bounds.open);
    assert(bounds.open < emitter.count);

    for (bounds.head..bounds.open) |scan| {
        if (line.word_is(emitter, @intCast(scan), member_heads)) return true;
    }

    return false;
}

fn member_open(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    var scan = position;

    for (0..member_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;

        assert(held < scan);

        if (walk.is_close(kind)) {
            scan = emitter.brackets.open_of(held) orelse return null;

            continue;
        }

        if (walk.is_open(kind)) return held;

        scan = held;
    }

    return null;
}

pub fn calling(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (core.memo_flag(emitter, .calling, position)) |answer| return answer;

    const held = calling_scanned(emitter, position);

    core.memo_store_flag(emitter, .calling, position, held);

    return held;
}

fn calling_scanned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    var held = emit.word_before(emitter, position) orelse return false;
    if (walk.eql(emitter.tokens[held].text(emitter.source), "?.")) return true;

    if (walk.eql(emitter.tokens[held].text(emitter.source), "?")) {
        if (tern.optional(emitter, held)) {
            held = emit.word_before(emitter, held) orelse return false;
        }
    }

    if (walk.eql(emitter.tokens[held].text(emitter.source), "!")) {
        if (emitter.policy.type_words.len > 0) {
            if (calling_nonnull(emitter, held)) |name| held = name;
        }
    }

    assert(held < position);

    const text = emitter.tokens[held].text(emitter.source);

    if (emitter.tokens[held].is_punctuation(.bracket_close)) {
        if (emitter.brackets.open_of(held)) |open| {
            if (bracket_lookup(emitter, open)) return true;
        }
    }

    if (emitter.policy.angle_calls) {
        if (closes_angle(text)) {
            const name = opening(emitter, .{ .depth = @intCast(text.len), .position = held }) orelse
                return false;

            if (emitter.tokens[name].is_punctuation(.bracket_close)) {
                const bracket = emitter.brackets.open_of(name) orelse return false;
                return bracket_lookup(emitter, bracket);
            }

            return wide.named(emitter, name);
        }
    }

    if (walk.eql(text, "import")) {
        if (call.import_typed(emitter, held)) return false;
    }

    return calling_named(emitter, .{ .held = held, .position = position });
}

fn calling_nonnull(emitter: *const Emitter, held: u32) ?u32 {
    assert(held < emitter.count);
    assert(emitter.policy.type_words.len > 0);

    const name = emit.word_before(emitter, held) orelse return null;
    const kind = emitter.tokens[name].kind;

    const closed = kind.eql(.{ .punctuation = .paren_close }) or
        kind.eql(.{ .punctuation = .bracket_close });

    if (emitter.tokens[name].end() != emitter.tokens[held].offset) return null;
    if (wide.named(emitter, name)) return name;
    if (closed) return name;
    return null;
}

fn calling_named(emitter: *const Emitter, bounds: struct { held: u32, position: u32 }) bool {
    assert(bounds.held < emitter.count);
    assert(bounds.position < emitter.count);

    if (core.memo_found(
        emitter,
        .calling_named,
        .{ .argument = bounds.position, .position = bounds.held },
    )) |answer| return answer == 1;

    const named =
        calling_named_scanned(emitter, .{ .held = bounds.held, .position = bounds.position });

    core.memo_store(
        emitter,
        .calling_named,
        .{ .answer = @intFromBool(named), .argument = bounds.position, .position = bounds.held },
    );

    return named;
}

fn calling_named_scanned(
    emitter: *const Emitter,
    bounds: struct { held: u32, position: u32 },
) bool {
    assert(bounds.held < bounds.position);
    assert(bounds.position < emitter.count);

    if (wide.named(emitter, bounds.held)) return true;
    if (line.word_is(emitter, bounds.held, emitter.policy.callee_words)) return true;
    if (measure.marked_callee(emitter, bounds.held)) return true;
    if (tmpl.template_callee(emitter, bounds.held)) return true;
    return paren_callee(emitter, .{ .held = bounds.held, .position = bounds.position });
}

fn paren_callee(emitter: *const Emitter, bounds: struct { held: u32, position: u32 }) bool {
    assert(bounds.held < bounds.position);
    assert(bounds.position < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[bounds.held].is_punctuation(.paren_close)) return false;
    if (emitter.tokens[bounds.held].end() != emitter.tokens[bounds.position].offset) return false;

    const open = emitter.brackets.open_of(bounds.held) orelse return false;
    return !split.headed(emitter, open);
}

pub fn arrowed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.policy.arrow_parens) return false;
    if (emitter.tokens[position].kind != .identifier) return false;

    const next = emit.ahead_of(emitter, position) orelse return false;
    if (!walk.eql(emitter.tokens[next].text(emitter.source), "=>")) return false;
    if (emit.roled(emitter, position, brace.role_type)) return false;

    const before = emit.word_before(emitter, position) orelse return true;
    const text = emitter.tokens[before].text(emitter.source);

    assert(before < position);

    if (listed_word(arrow_stops, text)) return false;
    if (!walk.eql(text, ":")) return true;
    if (tern.ternary(emitter, before)) return true;
    return arrowed_key(emitter, before);
}

fn arrowed_key(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);

    var key = emit.word_before(emitter, colon) orelse return false;
    const kind = emitter.tokens[key].kind;

    if (kind.eql(.{ .punctuation = .bracket_close })) {
        key = emitter.brackets.open_of(key) orelse return false;
    } else {
        const named = kind == .identifier or kind == .number or kind == .string;
        if (!named) return false;
    }

    var opener = emit.word_before(emitter, key);

    for (0..arrow_comment_max) |_| {
        const at = opener orelse break;
        if (emitter.tokens[at].kind != .comment) break;

        opener = emit.word_before(emitter, at);
    }

    const at = opener orelse return false;

    assert(at < colon);

    return listed_word(arrow_openers, emitter.tokens[at].text(emitter.source));
}

pub fn spreads(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;
    return emitter.nest[emitter.depth - 1].spread != null;
}

pub fn returns_held(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = emitter.nest[emitter.depth - 1];

    if (frame.returned) assert(frame.spread == null);

    return frame.returned;
}

pub fn chains_a_header(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const spread = line.frame(emitter).spread orelse return false;

    assert(emitter.depth > 0);

    return spread == .chain or spread == .clauses;
}

pub fn operating(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const held = emitter.tokens[position];
    const clausing = line.frame(emitter).spread == .clauses;

    const parted = if (clausing)
        held.is_punctuation(.semicolon)
    else
        line.word_is(emitter, position, emitter.policy.operator_words);

    if (!parted) return false;
    if (angled(emitter, position)) return false;
    return !nested_at(emitter, position);
}

fn nested_at(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var depth: u32 = 0;
    var scan = line.frame(emitter).open + 1;

    while (scan < position) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else {}
    }

    return depth > 0;
}

pub fn separating(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    const held = emitter.previous orelse return false;

    assert(held < emitter.count);

    if (!spreads(emitter)) return false;
    if (emit.comment_ended(emitter, held)) return true;
    if (comment_standing(emitter, held)) return true;

    if (own.trailed_comma(emitter, held)) {
        if (emit.ahead_of(emitter, held)) |comment_at| {
            if (body.parts_at(emitter, .{ .position = comment_at, .previous = held })) return true;
        }
    }

    if (chains_a_header(emitter)) {
        if (!operating(emitter, held)) return false;

        if (emit.ahead_of(emitter, held)) |next| {
            if (wrap.logical_tail(emitter, next)) return false;
        }

        const first = emit.back_of(emitter, held) orelse return true;
        return !emit.comment_ended(emitter, first);
    }

    const kind = emitter.tokens[held].kind;

    const separator = kind.eql(.{ .punctuation = .comma }) or
        kind.eql(.{ .punctuation = .semicolon });

    if (!separator) return false;
    return !angled(emitter, held);
}

pub fn comment_standing(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (token.kind != .comment) return false;
    if (!std.mem.startsWith(u8, token.text(emitter.source), "/*")) return false;

    const before = emit.back_of(emitter, position) orelse return false;
    if (!body.parts_at(emitter, .{ .position = position, .previous = before })) return false;

    const after = emit.ahead_of(emitter, position) orelse return false;
    return body.parts_at(emitter, .{ .position = after, .previous = position });
}

fn signature_returned(emitter: *const Emitter, block: u32) ?struct { u32, u32 } {
    assert(block < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;

    const closed = emitter.closed;
    if (!closed.kind.eql(.{ .punctuation = .paren_open })) return null;
    if (closed.close >= block) return null;

    const held = emit.back_of(emitter, block) orelse return null;
    const bodied = line.word_is(emitter, held, &.{"=>"});
    const open, const close =
        signature_walked(emitter, if (bodied) held else block) orelse return null;
    const spread = closed.spread != null or closed.hugged != 0;
    const owned = if (open == closed.open) spread else close < closed.open;

    if (!owned) return null;
    return .{ open, close };
}

pub fn signature_level(emitter: *const Emitter, block: u32) ?u32 {
    assert(block < emitter.count);

    const closed = emitter.closed;
    const parenthesized = closed.kind.eql(.{ .punctuation = .paren_open });
    var open: u32 = 0;
    var close: u32 = 0;

    if (signature_returned(emitter, block)) |found| {
        open, close = found;
    } else if (parenthesized) {
        const flat = closed.spread == null and closed.hugged == 0;

        if (flat) {
            if (!setter_parameters(emitter, closed.open)) return null;
        }

        if (closed.close == 0) return null;
        if (closed.close >= block) return null;

        for (closed.close + 1..block) |scan| {
            const kind = emitter.tokens[scan].kind;
            if (walk.is_open(kind)) return null;
            if (walk.is_close(kind)) return null;
        }

        open = closed.open;
        close = closed.close;
    } else {
        const found = signature_braced(emitter, block) orelse
            signature_walked(emitter, block) orelse return null;

        open, close = found;
    }

    if (emitter.line_first <= open) return null;
    if (emitter.line_first >= close) return null;

    const level = line.level_at(emitter, open) orelse return null;
    if (level < emitter.printed) return level;
    return null;
}

fn signature_braced(emitter: *const Emitter, block: u32) ?struct { u32, u32 } {
    assert(block < emitter.count);

    const closed = emitter.closed;
    if (closed.kind != .block_start) return null;
    if (closed.close == 0) return null;
    if (emit.ahead_of(emitter, closed.close) != block) return null;

    const colon = emit.back_of(emitter, closed.open) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;

    const paren = emit.back_of(emitter, colon) orelse return null;
    if (!emitter.tokens[paren].is_punctuation(.paren_close)) return null;

    const open = emitter.brackets.open_of(paren) orelse return null;

    assert(open < paren);

    return .{ open, paren };
}

pub fn signature_walked(emitter: *const Emitter, block: u32) ?struct { u32, u32 } {
    assert(block < emitter.count);

    var angles: u32 = 0;
    var scan = block;

    for (0..emitter.count) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;
        const text = emitter.tokens[held].text(emitter.source);

        assert(held < scan);

        if (closes_angle(text)) {
            angles += @intCast(text.len);
            scan = held;

            continue;
        }

        if (walk.eql(text, "<")) {
            if (angles == 0) return null;

            angles -= 1;
            scan = held;

            continue;
        }

        if (angles > 0) {
            const comma = kind.eql(.{ .punctuation = .comma });
            const arrow = emitter.policy.chain_simples and walk.eql(text, "=>");
            const passed = comma or arrow;

            if (passed) {
                scan = held;

                continue;
            }
        }

        if (kind.eql(.{ .punctuation = .colon })) {
            if (angles == 0) return signature_walked_colon(emitter, held);
        }

        if (walk.is_close(kind)) {
            const open = emitter.brackets.open_of(held) orelse return null;
            if (!signature_spelled(emitter, .{ .held = held, .open = open })) return null;

            scan = open;

            continue;
        }

        if (signature_walk_stops(emitter, held)) return null;

        scan = held;
    }

    return null;
}

fn signature_walked_colon(emitter: *const Emitter, colon: u32) ?struct { u32, u32 } {
    assert(colon < emitter.count);

    const paren = emit.back_of(emitter, colon) orelse return null;
    if (!emitter.tokens[paren].is_punctuation(.paren_close)) return null;

    const open = emitter.brackets.open_of(paren) orelse return null;

    assert(open < paren);

    return .{ open, paren };
}

fn signature_spelled(emitter: *const Emitter, bounds: struct { held: u32, open: u32 }) bool {
    assert(bounds.open < bounds.held);
    assert(bounds.held < emitter.count);

    const kind = emitter.tokens[bounds.held].kind;
    if (kind == .block_end) return emit.roled(emitter, bounds.open, brace.role_type);
    if (!kind.eql(.{ .punctuation = .paren_close })) return true;

    const before = emit.back_of(emitter, bounds.open) orelse return true;
    if (line.word_is(emitter, before, &.{"import"})) return true;

    const named = emitter.tokens[before].kind;

    return named != .identifier and named != .keyword;
}

fn signature_walk_stops(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);

    const kind = emitter.tokens[held].kind;
    if (walk.is_open(kind)) return true;
    if (kind.eql(.{ .punctuation = .assign })) return true;
    if (kind.eql(.{ .punctuation = .comma })) return true;
    if (kind.eql(.{ .punctuation = .semicolon })) return true;
    return walk.eql(emitter.tokens[held].text(emitter.source), "=>");
}

pub fn closes_angle(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return false;

    for (text) |byte| {
        if (byte != '>') return false;
    }

    assert(text[0] == '>');

    return true;
}

fn listed_word(words: []const []const u8, text: []const u8) bool {
    assert(words.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(word, text)) return true;
    }

    return false;
}

pub fn opening(emitter: *const Emitter, bounds: struct { depth: u32, position: u32 }) ?u32 {
    assert(bounds.position < emitter.count);
    assert(bounds.depth > 0);

    var held = bounds.position;
    var owed = bounds.depth;

    for (0..core.angle_scan_max) |_| {
        held = emit.word_before(emitter, held) orelse return null;

        const typed = emitter.policy.type_words.len > 0;
        const jumps = typed and owed > 0 and emitter.tokens[held].kind == .block_end;

        if (jumps) {
            if (emitter.brackets.open_of(held)) |open| {
                held = open;

                continue;
            }
        }

        const text = emitter.tokens[held].text(emitter.source);
        if (opening_stops(emitter, held, text)) return null;

        if (walk.eql(text, "<")) {
            owed -= 1;

            if (owed == 0) return emit.word_before(emitter, held);
        } else if (opening_closes(text)) {
            owed += @intCast(text.len);
        } else {}
    }

    return null;
}

fn opening_stops(emitter: *const Emitter, held: u32, text: []const u8) bool {
    assert(held < emitter.count);
    assert(text.len == emitter.tokens[held].length);

    const stops: []const []const u8 = &.{ ";", "{", "}", "&&", "||", "?" };

    const stopped = for (stops) |stop| {
        if (walk.eql(text, stop)) break true;
    } else false;

    if (!stopped) return false;

    const marked = walk.eql(text, "?") and tern.optional(emitter, held);
    return !marked;
}

fn opening_closes(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return false;

    for (text) |byte| {
        if (byte != '>') return false;
    }

    assert(text[0] == '>');

    return true;
}

pub fn signature_opens(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return signature_headed(emitter, open);
}

pub fn arrow_sequence_commented(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    if (close < open + 2) return false;

    const leads = emitter.tokens[open + 1].kind == .comment;
    const trails = emitter.tokens[close - 1].kind == .comment;
    const commented = leads or trails;
    if (!commented) return false;
    return arrow_sequenced(emitter, open);
}

pub fn arrow_sequence_closes(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return;
    if (emitter.tokens[position].kind != .comment) return;

    const held = emitter.nest[emitter.depth - 1];
    if (held.close == 0) return;
    if (held.spread == null) return;

    const last = comment.back(emitter, held.close) orelse return;
    if (emitter.previous != last) return;
    if (!arrow_sequence_commented(emitter, held.open)) return;

    try emitter.document.push(.group_close);
}

pub fn arrow_sequence_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return;
    if (emitter.tokens[position].kind == .comment) return;

    const held = emitter.nest[emitter.depth - 1];
    if (held.spread == null) return;
    if (held.open + 1 >= position) return;
    if (comment.back(emitter, position) != held.open) return;
    if (!arrow_sequence_commented(emitter, held.open)) return;

    try emitter.document.push(.group_open);
}

pub fn arrow_sequenced(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, open) orelse return false;

    if (!walk.eql(emitter.tokens[before].text(emitter.source), "=>")) {
        if (!yield_commented(emitter, .{ .open = open, .word = before })) return false;
    }

    if (!bind.sequence_spread(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return true;
    const after = emit.ahead_of(emitter, close) orelse return true;
    const kind = emitter.tokens[after].kind;

    if (emit.is_dot(emitter, after)) return false;
    if (walk.is_open(kind)) return false;
    if (kind == .string) return false;
    if (walk.eql(emitter.tokens[after].text(emitter.source), "?")) return false;
    return !span.wrapping_operator(emitter, after);
}

fn yield_commented(emitter: *const Emitter, bounds: struct { open: u32, word: u32 }) bool {
    assert(bounds.word < bounds.open);
    assert(bounds.open < emitter.count);

    if (!line.word_is(emitter, bounds.word, &.{"yield"})) return false;

    const held = emit.ahead_of(emitter, bounds.open) orelse return false;
    return emitter.tokens[held].kind == .comment;
}

pub fn cast_tupled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emit.roled(emitter, open, brace.role_type)) return false;

    const held = emit.word_before(emitter, open) orelse return false;
    return listed_word(cast_words, emitter.tokens[held].text(emitter.source));
}

pub fn hole_comma(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[position].is_punctuation(.comma)) return false;

    const held = comment.back(emitter, position) orelse return false;
    const kind = emitter.tokens[held].kind;
    if (kind.eql(.{ .punctuation = .bracket_open })) return true;
    return kind.eql(.{ .punctuation = .comma });
}

pub fn edged(kind: Token.Kind) ir.Element {
    assert(walk.is_open(kind) or kind == .block_start);

    if (kind == .block_start) return .line;

    assert(kind != .block_start);

    return .soft_line;
}

pub fn parted_at(emitter: *const Emitter, bounds: struct { close: u32, from: u32 }) u32 {
    assert(bounds.from <= bounds.close);
    assert(bounds.close <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan < bounds.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;

            continue;
        }

        if (walk.is_close(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth > 0) continue;
        if (kind.eql(.{ .punctuation = .comma })) return scan;
    }

    return bounds.close;
}

pub fn written_into(emitter: *Emitter, bounds: core.Bounds) error{Overflow}!void {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.count);

    var levels: [list_nest_max]ListLevel = undefined;
    var depth: u32 = 1;
    const steps_max = 4 * (bounds.to - bounds.from) + 4;
    var steps: u32 = 0;

    levels[0].count = 0;
    levels[0].index = 0;
    levels[0].writer =
        .{ .scan = bounds.from, .to = bounds.to, .offset = emitter.arena.count(), .tight = false };

    while (depth > 0) : (steps += 1) {
        assert(steps <= steps_max);
        assert(depth <= list_nest_max);

        const level = &levels[depth - 1];

        if (level.writer.scan < level.writer.to) {
            const scan = level.writer.scan;

            if (emitter.tokens[scan].kind != .block_start) {
                try written_token(emitter, &level.writer);

                continue;
            }

            const close = emit.closing(emitter, scan) orelse return error.Overflow;
            if (close >= level.writer.to) return error.Overflow;
            if (depth == list_nest_max) return error.Overflow;

            level.writer.scan = close + 1;
            level.writer.tight = false;

            try nested_into(emitter, &levels[depth], .{ .close = close, .open = scan });

            depth += 1;

            continue;
        }

        if (depth == 1) return;

        level.index += 1;

        if (level.index < level.count) {
            try emitter.arena.push(", ");

            level.writer = list_writer(emitter, level.items[level.index]);

            continue;
        }

        try emitter.arena.push("}");

        depth -= 1;
    }
}

fn written_token(emitter: *Emitter, writer: *ListWriter) error{Overflow}!void {
    assert(writer.scan < writer.to);
    assert(writer.to <= emitter.count);

    const scan = writer.scan;
    const token = emitter.tokens[scan];

    assert(token.kind != .block_start);

    writer.scan += 1;

    if (token.length == 0) return;
    if (token.kind == .newline) return;

    const text = token.text(emitter.source);
    const shut = walk.eql(text, "}") or walk.eql(text, ")");
    const welded = shut or walk.eql(text, "]") or walk.eql(text, ",");
    const parted = !writer.tight and !welded;

    const opened = walk.eql(text, "{") or walk.eql(text, "(") or
        walk.eql(text, "[");

    writer.tight = opened;

    if (parted) {
        if (emitter.arena.count() > writer.offset) try emitter.arena.push(" ");
    }

    if (emit.requoting(emitter, scan)) |found| {
        return emit.requoted_into(emitter, found[0], found[1]);
    }

    try emitter.arena.push(text);
}

fn nested_into(emitter: *Emitter, level: *ListLevel, pair: core.Pair) error{Overflow}!void {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var count: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) {
        const stop = parted_at(emitter, .{ .close = pair.close, .from = scan });

        assert(stop >= scan);

        if (scan < stop) {
            if (count == core.list_item_max) return error.Overflow;

            level.items[count] = .{ .from = scan, .to = stop };
            count += 1;
        }

        scan = stop + 1;
    }

    nested_sorted(emitter, level.items[0..count]);

    try emitter.arena.push("{");

    level.count = count;
    level.index = 0;
    level.writer = .{ .scan = 0, .to = 0, .offset = emitter.arena.count(), .tight = false };

    if (count > 0) level.writer = list_writer(emitter, level.items[0]);
}

fn nested_sorted(emitter: *const Emitter, items: []ListItem) void {
    assert(items.len <= core.list_item_max);
    assert(emitter.count == emitter.tokens.len);

    var index: usize = 1;

    while (index < items.len) : (index += 1) {
        var back = index;

        while (back > 0) : (back -= 1) {
            if (!item_precedes(emitter, .{ .left = items[back], .right = items[back - 1] })) break;

            std.mem.swap(ListItem, &items[back], &items[back - 1]);
        }
    }
}

fn list_writer(emitter: *const Emitter, item: ListItem) ListWriter {
    assert(item.from < item.to);
    assert(item.to <= emitter.count);

    return .{ .scan = item.from, .to = item.to, .offset = emitter.arena.count(), .tight = false };
}

fn item_precedes(emitter: *const Emitter, pair: struct { left: ListItem, right: ListItem }) bool {
    assert(pair.left.from < pair.left.to);
    assert(pair.right.from < pair.right.to);

    const first = classed(spelling(emitter, pair.left));
    const second = classed(spelling(emitter, pair.right));
    if (first.class != second.class) return first.class < second.class;
    return versioned(&.{ .left = first.text, .right = second.text });
}

fn spelling(emitter: *const Emitter, item: ListItem) []const u8 {
    assert(item.from < item.to);
    assert(item.to <= emitter.count);

    const from = emitter.tokens[item.from].offset;
    const source_end: u32 = @intCast(emitter.source.len);
    const to = @min(emitter.tokens[item.to - 1].end(), source_end);
    if (from >= to) return "";
    return emitter.source[from..to];
}

fn signature_room(emitter: *const Emitter) u32 {
    const room = emitter.options.line_width;

    assert(room > 0);

    return room;
}

fn comment_leads(emitter: *const Emitter, bounds: struct { close: u32, mark: u32 }) bool {
    assert(bounds.mark < bounds.close);
    assert(bounds.close < emitter.count);

    const text = emitter.tokens[bounds.mark].text(emitter.source);

    const commented = std.mem.startsWith(u8, text, "//") or
        comment.leads_line(emitter, bounds.mark);

    if (!commented) return false;

    var held = bounds.mark;

    for (bounds.mark..bounds.close) |_| {
        held = emit.ahead_of(emitter, held) orelse return false;

        if (held >= bounds.close) return false;
        if (emitter.tokens[held].kind != .comment) break;
    }

    assert(held > bounds.mark);

    const wordy = switch (emitter.tokens[held].kind) {
        .identifier, .keyword => true,
        else => false,
    };

    return wordy;
}

fn pattern_declared(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const keyword = emit.back_of(emitter, pair.open) orelse return null;
    const text = emitter.tokens[keyword].text(emitter.source);
    if (!listed_word(declared_words, text)) return null;

    const after = emit.ahead_of(emitter, pair.close) orelse return null;
    if (!emitter.tokens[after].is_punctuation(.colon)) return null;

    const angles = emitter.brackets.angles_at(after);
    var scan = emit.ahead_of(emitter, after) orelse return null;

    for (0..define_scan_max) |_| {
        assert(scan < emitter.count);

        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or token.kind == .block_start;

        if (opens) {
            const shut = join.closing_of(emitter, scan) orelse return null;

            scan = emit.ahead_of(emitter, shut) orelse return null;

            continue;
        }

        const nested = emitter.brackets.angles_at(scan) > angles;

        if (!nested) {
            if (token.is_punctuation(.assign)) {
                const equals = walk.eql(token.text(emitter.source), "=");
                if (!equals) return null;
                return scan;
            }

            const stops = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
            const closes = walk.is_close(token.kind) or token.kind == .block_end;
            const halts = stops or closes;
            if (halts) return null;
        }

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

fn pattern_left_fits(
    emitter: *const Emitter,
    bounds: struct { equals: u32, pair: core.Pair },
) bool {
    assert(bounds.pair.close <= bounds.equals);
    assert(bounds.equals < emitter.count);

    if (pattern_type_parted(
        emitter,
        .{ .from = bounds.pair.close, .to = bounds.equals },
    )) return false;

    const led = join.line_lead(emitter, bounds.pair.open);
    const from = if (led) |found| found[0] else emitter.line_first;
    const level = pattern_level(emitter, led);

    if (from > bounds.pair.open) return false;

    const width = span.printed_columns(emitter, .{ .from = from, .to = bounds.equals });
    const room = level * emitter.options.indent_width + width;
    return room <= emitter.options.line_width;
}

fn pattern_level(emitter: *const Emitter, led: ?struct { u32, u32 }) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.line_first <= emitter.count);
    if (led) |found| assert(found[0] < emitter.count);

    const base = if (led) |found| found[1] else emitter.printed;
    const extra = lead.spread_levels(emitter) + lead.chain_levels(emitter);

    assert(base + extra >= base);

    return base + extra;
}

fn pattern_parameter_wide(
    emitter: *const Emitter,
    pair: core.Pair,
    parameter: struct { u32, u32 },
) bool {
    assert(pair.open < pair.close);
    assert(pair.close <= parameter[1]);
    assert(parameter[1] < emitter.count);

    if (pattern_type_parted(emitter, .{ .from = pair.close, .to = parameter[1] })) return true;

    const opens = span.line_opened(emitter, parameter[0]) orelse parameter[0];
    const base = link.line_led(emitter, opens) orelse
        (emitter.printed + lead.spread_levels(emitter) + lead.chain_levels(emitter));
    const level = base + 1;
    const columns = span.printed_columns(emitter, .{ .from = pair.open, .to = parameter[1] });

    return level * emitter.options.indent_width + columns + 1 > emitter.options.line_width;
}

fn pattern_type_parted(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    for (bounds.from..bounds.to) |index| {
        const scan: u32 = @intCast(index);
        if (emitter.tokens[scan].kind != .block_start) continue;
        if (call.object_parted(emitter, scan)) return true;
    }

    return false;
}

fn pattern_tested_close(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.test_joins) return null;
    if (emitter.depth < 2) return null;

    const paren = bind.enclosing_open(emitter, open) orelse return null;
    if (emitter.nest[emitter.depth - 1].open != paren) return null;
    if (!emitter.nest[emitter.depth - 2].joined) return null;

    const close = join.closing_of(emitter, paren) orelse return null;
    const after = emit.ahead_of(emitter, close) orelse return null;
    const token = emitter.tokens[after];
    const text = token.text(emitter.source);
    const signed = token.kind == .block_start or walk.eql(text, "=>") or walk.eql(text, ":");
    if (!signed) return null;
    return close;
}

pub fn pattern_parameter_typed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);

    const held = emit.ahead_of(emitter, close) orelse return false;
    return emitter.tokens[held].is_punctuation(.colon);
}

fn pattern_listed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (wide.element_count(emitter, pair) >= 2) return true;
    return pattern_defaulted(emitter, pair.open);
}

fn pattern_default_open(emitter: *const Emitter, equals: u32) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[equals].text(emitter.source), "=")) return null;

    const open = emit.ahead_of(emitter, equals) orelse return null;
    if (emitter.tokens[open].kind != .block_start) return null;
    if (emit.ahead_of(emitter, open) == join.closing_of(emitter, open)) return null;
    return open;
}

fn pattern_parameter(emitter: *const Emitter, pair: core.Pair) ?struct { u32, u32 } {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const before = emit.back_of(emitter, pair.open) orelse return null;
    const before_token = emitter.tokens[before];
    var paren: u32 = undefined;

    if (before_token.is_punctuation(.paren_open)) {
        paren = before;
    } else if (before_token.is_punctuation(.comma)) {
        paren = bind.enclosing_open(emitter, pair.open) orelse return null;
    } else {
        return null;
    }

    const shut = join.closing_of(emitter, paren) orelse return null;
    const signed = bind.binding(emitter, paren);
    const typed = pattern_parameter_typed(emitter, pair.close);

    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return null;
    if (pattern_tested_close(emitter, pair.open) != null) return null;
    if (!signed) return null;
    if (!typed) return null;
    if (!pattern_listed(emitter, .{ .close = shut, .open = paren })) return null;

    const angles = emitter.brackets.angles_at(pair.close);
    var depth: u32 = 0;
    var end = pair.close;
    var scan = pair.close + 1;

    while (scan < shut) {
        assert(scan < emitter.count);

        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;
        const stops = depth == 0 and emitter.tokens[scan].is_punctuation(.comma) and
            emitter.brackets.angles_at(scan) == angles;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth = depth -| 1;
        } else if (stops) {
            break;
        } else {}

        const defaulted = depth == 0 and !closes;
        const opened = if (defaulted) pattern_default_open(emitter, scan) else null;

        if (opened) |open| {
            end = open;

            break;
        }

        if (emitter.tokens[scan].length != 0) end = scan;

        scan += 1;
    }

    assert(scan <= shut);

    return .{ paren, end };
}

fn pattern_end_hugged(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.brackets.open_of(close)) |open| {
        for (emitter.nest[0..emitter.depth]) |frame| {
            if (frame.open == open) {
                if (frame.spread != null) return false;
            }
        }
    }

    const held = emit.ahead_of(emitter, close) orelse return false;
    const token = emitter.tokens[held];
    const arrow = walk.eql(token.text(emitter.source), "=>");
    const tailed = token.kind == .block_start or token.is_punctuation(.colon) or
        token.is_punctuation(.semicolon);

    return arrow or tailed;
}

fn pattern_end(emitter: *const Emitter, bounds: PatternEnd, objects: bool) u32 {
    assert(bounds.close < emitter.count);
    if (bounds.tested_close) |shut| assert(shut < emitter.count);

    const angles = emitter.brackets.angles_at(bounds.close);
    var depth: u32 = 0;
    var scan = bounds.close;

    for (0..define_scan_max) |_| {
        const next = emit.ahead_of(emitter, scan) orelse return scan;

        assert(next < emitter.count);

        const kind = emitter.tokens[next].kind;

        const enclosed = pattern_end_typed(emitter, next) or
            pattern_end_objected(emitter, next, objects);

        if (enclosed) {
            depth += 1;
            scan = next;

            continue;
        }

        if (kind == .block_start) {
            const emptied = depth == 0 and
                join.closing_of(emitter, next) == emit.ahead_of(emitter, next);

            if (!emptied) return next;

            scan = join.closing_of(emitter, next) orelse return next;

            continue;
        }

        const leveled = depth == 0 and emitter.brackets.angles_at(next) == angles;
        const opens = walk.is_open(kind) or bind.spans_open(emitter, next);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) {
                const hugged = emitter.tokens[next].is_punctuation(.paren_close) and
                    pattern_end_hugged(emitter, next);

                if (!hugged) return scan;

                scan = next;

                continue;
            }

            depth -= 1;
        } else if (leveled) {
            if (pattern_end_stops(
                emitter,
                .{ .next = next, .tested_close = bounds.tested_close },
            )) return next;
        } else {}

        scan = next;
    }

    return scan;
}

pub fn pattern_end_typed(emitter: *const Emitter, next: u32) bool {
    assert(next < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[next].kind != .block_start) return false;
    if (!emit.roled(emitter, next, brace.role_type)) return false;
    if (call.object_parted(emitter, next)) return false;

    const colon = emit.back_of(emitter, next) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return true;

    const paren = emit.back_of(emitter, colon) orelse return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_close)) return true;

    const close = join.closing_of(emitter, next) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;
    return line.word_is(emitter, after, &.{ "&", "[", "|" });
}

fn pattern_end_objected(emitter: *const Emitter, next: u32, objects: bool) bool {
    assert(next < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!objects) return false;
    if (emitter.tokens[next].kind != .block_start) return false;
    if (body.bodied_brace(emitter, next)) return false;
    if (call.object_parted(emitter, next)) return false;
    return !emit.roled(emitter, next, brace.role_type);
}

fn pattern_end_stops(
    emitter: *const Emitter,
    bounds: struct { next: u32, tested_close: ?u32 },
) bool {
    assert(bounds.next < emitter.count);
    if (bounds.tested_close) |shut| assert(shut < emitter.count);

    const token = emitter.tokens[bounds.next];

    if (token.is_punctuation(.semicolon)) return true;

    if (token.is_punctuation(.comma)) {
        const tested = if (bounds.tested_close) |shut| bounds.next < shut else false;
        return !tested;
    }

    if (bounds.tested_close == null) return false;
    if (!walk.eql(token.text(emitter.source), "=>")) return false;

    const after = emit.ahead_of(emitter, bounds.next) orelse return true;
    return emitter.tokens[after].kind != .block_start;
}

fn pattern_fits_to(emitter: *const Emitter, pair: core.Pair, objects: bool) bool {
    assert(pair.open <= pair.close);
    assert(pair.close < emitter.count);

    const led = join.line_lead(emitter, pair.open);
    const from, const extra = pattern_fits_from(emitter, pair.open, led);
    const level = pattern_level(emitter, led) + extra;

    if (from > pair.open) return false;

    const tested_close = pattern_tested_close(emitter, pair.open);
    const end = pattern_end(
        emitter,
        .{ .close = pair.close, .tested_close = tested_close },
        objects,
    );

    const width = span.printed_columns(emitter, .{ .from = from, .to = end }) +
        0;

    const room = level * emitter.options.indent_width + width;
    return room <= emitter.options.line_width;
}

fn pattern_fits_from(
    emitter: *const Emitter,
    open: u32,
    led: ?struct { u32, u32 },
) struct { u32, u32 } {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    if (led) |held| assert(held[0] < emitter.count);

    const base = if (led) |found| found[0] else emitter.line_first;
    var index = emitter.depth;

    while (index > 0) {
        index -= 1;

        const held = emitter.nest[index];
        if (held.open >= open) continue;
        if (held.spread == null) continue;

        const item = call.argument_start(emitter, .{ .open = held.open, .position = open });

        if (item > base) {
            const stepped: u32 = @intFromBool(held.open >= emitter.line_first);
            return .{ item, stepped };
        }

        break;
    }

    return .{ base, 0 };
}

pub fn pattern_fits(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (span.hardened(emitter, .{ .from = pair.open + 1, .to = pair.close })) return false;
    if (pattern_blanked(emitter, pair)) return false;

    if (pattern_declared(emitter, pair)) |equals| {
        return pattern_left_fits(emitter, .{ .equals = equals, .pair = pair });
    }

    if (pattern_parameter(emitter, pair)) |parameter| {
        return !pattern_parameter_wide(emitter, pair, parameter);
    }

    if (emit.ahead_of(emitter, pair.close)) |held| {
        const assigned = walk.eql(emitter.tokens[held].text(emitter.source), "=");

        if (assigned) {
            if (destructure.broken(emitter, .{ .equals = held, .pair = pair })) return false;
        }
    }

    return pattern_fits_to(emitter, pair, false);
}

fn pattern_blanked(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    for (pair.open + 1..pair.close) |index| {
        const scan: u32 = @intCast(index);
        if (!emitter.tokens[scan].is_punctuation(.comma)) continue;

        const held = emit.ahead_of(emitter, scan) orelse return false;
        const kind = emitter.tokens[held].kind;
        const closes = walk.is_close(kind) or kind == .block_end;

        if (closes) continue;
        if (blanked(emitter, .{ .position = scan + 1, .previous = scan })) return true;
    }

    return false;
}

fn pattern_nested_defaulted(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    if (emit.back_of(emitter, scan)) |held| {
        if (walk.eql(emitter.tokens[held].text(emitter.source), "=")) return true;
    }

    const shut = join.closing_of(emitter, scan) orelse return false;
    const after = emit.ahead_of(emitter, shut) orelse return false;

    return walk.eql(emitter.tokens[after].text(emitter.source), "=");
}

pub fn pattern_nested(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) {
        assert(scan < emitter.count);

        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            const defaulted = pattern_nested_defaulted(emitter, scan);
            const computed = kind.eql(.{ .punctuation = .bracket_open }) and
                computed_key(emitter, scan);
            const bracketed = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
            const found = depth == 0 and !defaulted and !computed and bracketed;
            if (found) return true;

            depth += 1;
        } else if (closes) {
            depth = depth -| 1;
        } else {}

        scan += 1;
    }

    return false;
}

fn signature_objected(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);

    if (emitter.tokens[head].kind != .block_start) return false;

    const shut = join.closing_of(emitter, head) orelse return true;
    const after = emit.ahead_of(emitter, shut) orelse return true;
    const text = emitter.tokens[after].text(emitter.source);
    const unioned = walk.eql(text, "|") or walk.eql(text, "&");

    return !unioned;
}

fn signature_type_columns_separated(emitter: *const Emitter, end: u32) bool {
    assert(end < emitter.count);

    const after = emit.ahead_of(emitter, end) orelse return false;
    const token = emitter.tokens[after];

    return token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
}

fn signature_type_columns(emitter: *const Emitter, range: core.Range) u32 {
    assert(range.start <= range.end);
    assert(range.end < emitter.count);

    const separator = signature_type_columns_separated(emitter, range.end);
    const tail: u32 = if (separator) 1 else 0;
    const returned =
        span.printed_columns(emitter, .{ .from = range.start, .to = range.end }) + tail;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn infer_constrained(emitter: *const Emitter, extends: u32) bool {
    assert(extends < emitter.count);

    const held = emit.back_of(emitter, extends) orelse return false;
    if (emitter.tokens[held].kind != .identifier) return false;

    const name = emit.back_of(emitter, held) orelse return false;
    return walk.eql(emitter.tokens[name].text(emitter.source), "infer");
}

pub fn argued_seat(emitter: *const Emitter, seat: u32) bool {
    assert(seat < emitter.count);

    const token = emitter.tokens[seat];
    const comma_or_paren = token.is_punctuation(.comma) or token.is_punctuation(.paren_open);
    if (comma_or_paren) return true;
    if (token.is_punctuation(.bracket_open)) return true;

    const equals = walk.eql(token.text(emitter.source), "=");
    if (!equals) return false;
    return own.parameter_defaulted(emitter);
}

pub fn paren_tested(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const held = emit.ahead_of(emitter, pair.close) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);
    var tested = walk.eql(text, "extends");

    if (!tested) {
        if (walk.eql(text, "?")) tested = !tern.optional(emitter, held);
    }

    if (!tested) return false;
    return paren_conditional(emitter, pair);
}

pub fn paren_conditional(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const typed = emit.roled(emitter, pair.open, brace.role_type);
    var depth: u32 = 0;
    var extended = false;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or bind.spans_open(emitter, scan);

        if (opens) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const text = emitter.tokens[scan].text(emitter.source);
            if (walk.eql(text, "?")) return !tern.optional(emitter, scan);
            if (walk.eql(text, "extends")) extended = typed;

            if (walk.eql(text, "=>")) {
                if (!extended) return false;
            }

            if (kind.eql(.{ .punctuation = .assign })) return false;
            if (own.compound_assign(emitter, scan)) return false;
        } else {}
    }

    return false;
}

pub fn paren_operated(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var found = false;
    var scan = pair.open + 1;

    while (scan < pair.close) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (paren_operated_stops(emitter, token)) return false;

            if (!found) found = span.wrapping_operator(emitter, scan);
        } else {}

        scan += 1;
    }

    return found;
}

fn paren_operated_stops(emitter: *const Emitter, token: Token) bool {
    assert(emitter.count == emitter.tokens.len);

    if (token.is_punctuation(.comma)) return true;
    if (token.is_punctuation(.semicolon)) return true;
    return walk.eql(token.text(emitter.source), "=>");
}

fn holding(emitter: *const Emitter, position: u32, held: bool) ?u32 {
    assert(position < emitter.count);

    const close = join.closing_of(emitter, position) orelse return null;

    if (held) return null;
    if (spreading(emitter, .{ .close = close, .position = position }) == null) return null;

    assert(close < emitter.count);

    return close;
}

pub fn assign_holds(
    emitter: *const Emitter,
    open: u32,
    flags: struct { breaks: bool, counted: bool },
) ?u32 {
    assert(open < emitter.count);

    const close = join.closing_of(emitter, open) orelse return null;
    const empty_break = flags.breaks and emit.ahead_of(emitter, open) == close;
    if (empty_break) return close;

    const held = flags.counted and !flags.breaks;
    return holding(emitter, open, held);
}

fn chain_calling_blocked(
    emitter: *const Emitter,
    bounds: struct { held: u32, position: u32 },
) bool {
    assert(bounds.held < bounds.position);

    if (paren_callee(emitter, .{ .held = bounds.held, .position = bounds.position })) return true;

    const text = emitter.tokens[bounds.held].text(emitter.source);
    const optional_call = walk.eql(text, "?.");
    if (!optional_call) return false;

    const callee = emit.word_before(emitter, bounds.held) orelse return false;
    return emitter.tokens[callee].is_punctuation(.paren_close);
}

pub fn chain_calling(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!calling(emitter, position)) return false;

    const held = emit.word_before(emitter, position) orelse return true;
    return !chain_calling_blocked(emitter, .{ .held = held, .position = position });
}

pub fn parameters_fixed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (emit.ahead_of(emitter, pair.open) == pair.close) return true;
    return parameter_emptied(emitter, pair);
}

pub fn pattern_defaulted(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (!bind.binding(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const head = emit.ahead_of(emitter, open) orelse return false;
    if (emitter.tokens[head].kind != .block_start) return false;
    if (signature_count(emitter, .{ .close = close, .open = open }) != 1) return false;
    return !parameter_hugs(emitter, .{ .close = close, .open = open });
}

fn parameter_emptied(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (!bind.binding(emitter, pair.open)) return false;
    if (signature_count(emitter, pair) != 1) return false;
    if (!parameter_hugs(emitter, pair)) return false;

    const tail = parameter_hugs_last(emitter, pair.close) orelse return false;

    for (pair.open + 1..tail) |index| {
        const scan: u32 = @intCast(index);
        const token = emitter.tokens[scan];
        const bracketed = token.kind == .block_start or token.is_punctuation(.bracket_open);
        if (!bracketed) continue;
        if (emit.ahead_of(emitter, scan) != join.closing_of(emitter, scan)) return false;
    }

    return true;
}

pub fn parameter_hugs(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const inner = emit.ahead_of(emitter, pair.open) orelse return false;
    if (inner >= pair.close) return false;

    const tail = parameter_hugs_last(emitter, pair.close) orelse return false;
    if (parameter_commented(emitter, .{ .from = inner, .to = tail })) return false;

    const token = emitter.tokens[inner];
    const braced = token.kind == .block_start or token.is_punctuation(.bracket_open);
    if (braced) return parameter_hugs_pattern(
        emitter,
        .{ .inner = inner, .open = pair.open, .tail = tail },
    );

    if (token.kind != .identifier) {
        const receiver = walk.eql(token.text(emitter.source), "this");
        if (!receiver) return false;
    }

    var colon = emit.ahead_of(emitter, inner) orelse return false;

    if (walk.eql(emitter.tokens[colon].text(emitter.source), "?")) {
        colon = emit.ahead_of(emitter, colon) orelse return false;
    }

    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;

    const head = emit.ahead_of(emitter, colon) orelse return false;
    if (emitter.tokens[head].kind != .block_start) return false;
    if (mapped_name(emitter, head) != null) return false;
    return join.closing_of(emitter, head) == tail;
}

fn parameter_hugs_last(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, close) orelse return null;
    if (!emitter.tokens[held].is_punctuation(.comma)) return held;
    return emit.back_of(emitter, held);
}

fn parameter_hugs_pattern(
    emitter: *const Emitter,
    bounds: struct { inner: u32, open: u32, tail: u32 },
) bool {
    assert(bounds.open < bounds.inner);
    assert(bounds.inner < emitter.count);
    assert(bounds.tail < emitter.count);

    const shut = join.closing_of(emitter, bounds.inner) orelse return false;
    const assign = parameter_hugs_default(
        emitter,
        .{ .open = bounds.open, .shut = shut, .tail = bounds.tail },
    ) orelse return true;
    const value = emit.ahead_of(emitter, assign) orelse return false;

    assert(value > assign);

    var emptied = false;

    if (emit.ahead_of(emitter, value)) |held| {
        if (held == bounds.tail) emptied = join.closing_of(emitter, value) == held;
    }

    if (value == bounds.tail) {
        if (emitter.tokens[value].kind == .identifier) return true;
    }

    return emptied;
}

fn parameter_hugs_default(
    emitter: *const Emitter,
    bounds: struct { open: u32, shut: u32, tail: u32 },
) ?u32 {
    assert(bounds.open < bounds.shut);
    assert(bounds.shut < emitter.count);
    assert(bounds.tail < emitter.count);

    const angles = emitter.brackets.angles_at(bounds.open);
    var scan = bounds.shut + 1;

    while (scan < bounds.tail) : (scan += 1) {
        if (!emitter.tokens[scan].is_punctuation(.assign)) continue;

        if (emitter.brackets.angles_at(scan) == angles) {
            assert(scan <= emitter.count);

            return scan;
        }
    }

    return null;
}

pub fn bracket_slight(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = chain_headed(emitter, open) orelse return false;
    const token = emitter.tokens[head];
    const operand = line.word_is(emitter, head, emitter.policy.operand_words);
    const imported = walk.eql(token.text(emitter.source), "import");
    const simple = token.kind == .identifier or (operand and !imported);
    if (!simple) return false;

    var scan = head;

    while (scan < emitter.count) {
        const linked = emit.ahead_of(emitter, scan) orelse return true;
        const kind = emitter.tokens[linked].kind;

        if (!walk.is_open(kind)) {
            const asserted = walk.eql(emitter.tokens[linked].text(emitter.source), "!");
            const stepped = emit.is_dot(emitter, linked) or kind == .identifier or asserted;
            if (!stepped) return true;

            scan = linked;

            continue;
        }

        const closes = join.closing_of(emitter, linked) orelse return false;

        if (emitter.tokens[linked].is_punctuation(.paren_open)) {
            const empty = emit.ahead_of(emitter, linked) == closes;

            if (!empty) {
                if (!slight(emitter, .{ .close = closes, .position = linked })) return false;
            }
        }

        assert(closes > scan);

        scan = closes;
    }

    return true;
}

fn chain_headed(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = open;

    for (0..chain_head_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;

        if (walk.is_close(kind)) {
            scan = emitter.brackets.open_of(held) orelse return null;

            continue;
        }

        if (emit.is_dot(emitter, held)) {
            scan = held;

            continue;
        }

        if (walk.eql(emitter.tokens[held].text(emitter.source), "!")) {
            if (emit.back_of(emitter, held)) |object| {
                if (emitter.tokens[object].ends_a_value()) {
                    scan = held;

                    continue;
                }
            }
        }

        const operand = line.word_is(emitter, held, emitter.policy.operand_words);
        const worded = kind == .identifier or operand;
        if (!worded) return null;

        if (emit.back_of(emitter, held)) |found| {
            if (emit.is_dot(emitter, found)) {
                scan = held;

                continue;
            }
        }

        assert(held < open);

        return held;
    }

    return null;
}

pub fn assign_held(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var element = false;

    if (emitter.depth > 0) {
        if (lead.owing_grouped(emitter)) element = span.binary_argued_run(emitter, previous, false);
    }

    if (!assign_owed(emitter)) return false;
    if (tern.binary_branched(emitter, previous)) return false;
    return !element;
}

pub fn assign_owed(emitter: *const Emitter) bool {
    assert(emitter.assigns <= core.assign_depth_max);

    return emitter.assigns > 0 or emitter.owed > 0;
}

pub fn hugged_parameters_wide(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const shut = join.closing_of(emitter, open) orelse return false;
    if (signature_count(emitter, .{ .close = shut, .open = open }) != 1) return false;
    if (!parameter_hugs(emitter, .{ .close = shut, .open = open })) return false;

    const bracket = hugged_parameters_bracket(emitter, .{ .open = open, .shut = shut }) orelse
        return false;
    const start, const level = lead.spread(emitter, close) orelse
        .{ emitter.line_first, emitter.printed };
    const columns = span.printed_columns(emitter, .{ .from = start, .to = bracket });

    return level * emitter.options.indent_width + columns > emitter.options.line_width;
}

fn hugged_parameters_bracket(
    emitter: *const Emitter,
    bounds: struct { open: u32, shut: u32 },
) ?u32 {
    assert(bounds.open < bounds.shut);
    assert(bounds.shut < emitter.count);

    var scan = bounds.open + 1;

    while (scan < bounds.shut) : (scan += 1) {
        const token = emitter.tokens[scan];

        if (token.kind == .block_start) {
            assert(scan <= emitter.count);

            return scan;
        }

        if (token.is_punctuation(.bracket_open)) {
            assert(scan <= emitter.count);

            return scan;
        }
    }

    return null;
}

pub fn slight_worded(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    if (slight(emitter, cursor)) return true;

    const held = emit.ahead_of(emitter, cursor.position) orelse return false;
    if (emit.ahead_of(emitter, held) != cursor.close) return false;
    return listed_word(slight_words, emitter.tokens[held].text(emitter.source));
}

pub fn lookup_cast(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const after = lookup_after(emitter, open) orelse return false;
    return listed_word(cast_words, emitter.tokens[after].text(emitter.source));
}

fn lookup_after(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = join.closing_of(emitter, open) orelse return null;

    for (0..chain_head_max) |_| {
        const after = emit.ahead_of(emitter, scan) orelse return null;
        const token = emitter.tokens[after];
        const opened = token.is_punctuation(.bracket_open) or token.is_punctuation(.paren_open);

        if (opened) {
            scan = join.closing_of(emitter, after) orelse return null;

            continue;
        }

        if (!lookup_linked(emitter, after)) return after;

        assert(after > scan);

        scan = after;
    }

    return null;
}

fn lookup_linked(emitter: *const Emitter, after: u32) bool {
    assert(after < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[after];

    if (emit.is_dot(emitter, after)) return true;
    if (walk.eql(token.text(emitter.source), "!")) return true;
    if (token.kind == .comment) return true;

    const worded = token.kind == .identifier or token.kind == .keyword;
    if (!worded) return false;

    const held = emit.back_of(emitter, after) orelse return false;
    return emit.is_dot(emitter, held);
}

fn cast_lookup(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = open;

    for (0..cast_lookup_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const text = emitter.tokens[held].text(emitter.source);
        if (listed_word(cast_words, text)) return scan != open;

        if (emitter.tokens[held].kind != .identifier) {
            if (!walk.eql(text, ".")) return false;
        }

        assert(held < scan);

        scan = held;
    }

    return false;
}

pub fn bracket_poorly(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;
    if (!bracket_slight(emitter, open)) return false;
    if (lookup_cast(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;

    if (emit.ahead_of(emitter, close)) |after| {
        if (emitter.tokens[after].is_punctuation(.assign)) return false;
    }

    const head = chain_headed(emitter, open) orelse return false;
    if (access.member_typed(emitter, .{ .dot = open, .head = head })) return false;

    const held = emit.word_before(emitter, head) orelse return true;
    return !listed_word(cast_words, emitter.tokens[held].text(emitter.source));
}

pub fn slight(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    if (emitter.policy.assign_values) {
        if (emitter.tokens[cursor.position].kind == .block_start) {
            if (body.parts_at(
                emitter,
                .{ .position = cursor.close, .previous = cursor.position },
            )) return false;
        }
    }

    if (slight_signed(emitter, cursor)) return true;
    if (slight_template(emitter, cursor)) return true;

    var found: ?u32 = null;
    var scan = cursor.position + 1;

    while (scan < cursor.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const counted = token.kind != .newline and token.length > 0;

        if (counted) {
            const carried = token.is_punctuation(.comma) and
                emit.ahead_of(emitter, scan) == cursor.close;

            if (!carried) {
                if (found != null) return false;

                found = scan;
            }
        }
    }

    const held = found orelse return false;
    const kind = emitter.tokens[held].kind;
    const valued = kind == .identifier or kind == .number or kind == .string or
        listed_word(slight_words, emitter.tokens[held].text(emitter.source));

    if (!valued) return false;

    return emitter.tokens[held].length <= @divTrunc(emitter.options.line_width, 4);
}

fn slight_signed(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    const sign = emit.ahead_of(emitter, cursor.position) orelse return false;
    if (sign >= cursor.close) return false;

    const text = emitter.tokens[sign].text(emitter.source);
    const signed = walk.eql(text, "-") or walk.eql(text, "+");
    if (!signed) return false;

    const number = emit.ahead_of(emitter, sign) orelse return false;
    if (emitter.tokens[number].kind != .number) return false;

    const held = emit.ahead_of(emitter, number) orelse return false;
    return slight_closed(emitter, .{ .close = cursor.close, .held = held });
}

fn slight_closed(emitter: *const Emitter, bounds: struct { close: u32, held: u32 }) bool {
    assert(bounds.held < emitter.count);
    assert(bounds.close < emitter.count);

    if (bounds.held == bounds.close) return true;
    if (!emitter.tokens[bounds.held].is_punctuation(.comma)) return false;
    return emit.ahead_of(emitter, bounds.held) == bounds.close;
}

fn slight_template(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    const open = emit.ahead_of(emitter, cursor.position) orelse return false;
    if (!slight_tick(emitter, open)) return false;

    var end = emit.ahead_of(emitter, open) orelse return false;

    if (!slight_tick(emitter, end)) {
        const chunk = emitter.tokens[end];
        const lined = std.mem.findScalar(u8, chunk.text(emitter.source), '\n') != null;
        const fits = chunk.length <= @divTrunc(emitter.options.line_width, 4);
        const short = chunk.kind == .string and fits and !lined;
        const held = emit.ahead_of(emitter, end) orelse return false;

        if (!short) return false;
        if (!slight_tick(emitter, held)) return false;

        end = held;
    }

    const after = emit.ahead_of(emitter, end) orelse return false;
    return slight_closed(emitter, .{ .close = cursor.close, .held = after });
}

fn slight_tick(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[held].kind != .string) return false;
    return walk.eql(emitter.tokens[held].text(emitter.source), "`");
}

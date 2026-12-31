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
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const field = @import("field.zig");
const heritage = @import("heritage.zig");
const items = @import("items.zig");
const join = @import("join.zig");
const jsx = @import("jsx.zig");
const key = @import("key.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const macros = @import("macros.zig");
const own = @import("own.zig");
const semi = @import("semi.zig");
const sole = @import("sole.zig");
const space = @import("space.zig");
const span = @import("span.zig");
const targets = @import("targets.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;

const ValueElement = struct {
    end: u32,
    start: u32,
};

const ValueItem = enum {
    comment,
    delimiter,
    element,
    joined,
};

const ValueTally = struct {
    count: u32,
    delimited: bool,
    group_count: u32,
    group_size: u32,
    group_size_max: u32,
    items: u32,
    lined: bool,
    size: u32,
};

const Valued = struct {
    colon: u32,
    lined: bool,
};

const RuleFound = struct {
    end: u32,
    kind: core.RuleStop,
};

const angle_words: []const []const u8 = &.{
    "await",
    "case",
    "default",
    "delete",
    "else",
    "in",
    "of",
    "return",
    "throw",
    "typeof",
    "void",
    "yield",
};

const prefix_marks: []const []const u8 = &.{ "!", "+", "++", "-", "--", "~" };
const keyword_heads = [_][]const u8{ "await", "catch", "for", "if", "switch", "while", "with" };

const prefix_words = [_][]const u8{
    "abstract",
    "accessor",
    "as",
    "async",
    "asserts",
    "await",
    "case",
    "class",
    "const",
    "declare",
    "default",
    "delete",
    "enum",
    "export",
    "from",
    "function",
    "get",
    "implements",
    "import",
    "infer",
    "interface",
    "is",
    "keyof",
    "let",
    "module",
    "namespace",
    "new",
    "of",
    "override",
    "private",
    "protected",
    "public",
    "readonly",
    "satisfies",
    "set",
    "static",
    "type",
    "typeof",
    "unique",
    "var",
    "void",
    "yield",
};

pub fn flushed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.marks.len <= emitter.count);

    if (!emitter.policy.chain_simples) return false;
    return emit.mark_of(emitter, position) & brace.mark_flush != 0;
}

fn import_noted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!unsourced(emitter)) return false;
    if (emitter.tokens[step.previous].kind == .block_start) return import_note(
        emitter,
        step.previous,
    );
    if (emitter.tokens[step.position].kind != .block_end) return false;

    const open = emit.opened(emitter, step.position) orelse return false;
    return import_note(emitter, open);
}

pub fn import_note(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!unsourced(emitter)) return false;
    if (emitter.tokens[open].kind != .block_start) return false;

    const noted = emit.ahead_of(emitter, open) orelse return false;
    if (emitter.tokens[noted].kind != .comment) return false;

    const text = emitter.tokens[noted].text(emitter.source);
    if (std.mem.startsWith(u8, text, "//")) return false;
    if (std.mem.findScalar(u8, text, '\n') != null) return false;

    const close = emit.ahead_of(emitter, noted) orelse return false;
    if (emitter.tokens[close].kind != .block_end) return false;

    const word = line.coding(emitter, close) orelse return false;
    if (!line.word_is(emitter, word, &.{"from"})) return false;

    const last = emit.ahead_of(emitter, word) orelse return false;
    if (emitter.line_first > open) return false;

    const columns = span.printed_columns(emitter, .{ .from = emitter.line_first, .to = last });
    return columns < emitter.options.line_width;
}

pub fn wanted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const previous = emitter.previous orelse return false;
    const step: core.Step = .{ .position = position, .previous = previous };

    assert(previous < position);

    if (jsx.comments_trailed(emitter, previous)) return false;
    if (jsx.split(emitter, step)) |held| return held;
    if (flushed(emitter, position)) return !list.spreads(emitter);
    if (import_noted(emitter, step)) return false;

    if (items.item_split(emitter, step)) |held| return held;
    if (split_holed(emitter, step)) |held| return held;
    if (header_commented(emitter, step)) return true;
    if (split_commented(emitter, step)) |held| return held;
    if (field.split(emitter, step)) |held| return held;
    if (split_casted(emitter, step)) |held| return held;
    if (curry.curried_callee_parted(emitter, step)) return true;
    if (keyword_paren(emitter, step)) return false;
    if (split_trailed(emitter, step)) |held| return held;

    if (split_angled(emitter, step)) |held| return held;

    if (targets.lined(emitter)) return false;
    if (link_commented(emitter, step)) return body.parts_at(emitter, step);
    if (arrow_sequence_split(emitter, step)) return true;
    if (split_broken(emitter, step)) return true;
    if (split_parted(emitter, step)) |held| return held;
    if (split_joined(emitter, step)) return false;

    if (emit.parts_role(emitter, .{ .position = position, .prior = previous })) return true;
    if (span.owned_break(emitter, position)) return true;
    if (emptied(emitter, step)) |held| return held;
    if (edge.bodied(emitter, step)) return true;
    if (arm_broken(emitter, step)) return true;

    if (emitter.policy.brace_parts) {
        if (parted(emitter, step)) return true;
        if (value_opened(emitter, step)) |held| return held;
    }

    if (emit.breaks(emitter, .{ .position = position, .prior = previous })) return true;
    if (edge.follows_a_brace(emitter, step)) return false;
    if (semicolon_joined(emitter, step)) return false;
    if (comma_joined(emitter, step)) return false;
    return split_sourced(emitter, step);
}

fn link_commented(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const comment_token = emitter.tokens[step.previous];
    if (comment_token.kind != .comment) return false;
    if (!emit.is_dot(emitter, step.position)) return false;
    if (std.mem.startsWith(u8, comment_token.text(emitter.source), "//")) return false;
    return link.dot_commented(emitter, step.position);
}

fn arrow_sequence_split(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!list.arrow_sequence_commented(emitter, step.position)) return false;
    return walk.eql(emitter.tokens[step.previous].text(emitter.source), "=>");
}

fn header_commented(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[step.position].kind != .comment) return false;
    if (!emitter.tokens[step.previous].is_punctuation(.paren_close)) return false;

    const lined = !comment.blocked(emitter, step.position);
    const breaks_before = lined or body.parts_at(emitter, step);
    if (!breaks_before) return false;

    const open = emitter.brackets.open_of(step.previous) orelse return false;
    if (!headed(emitter, open)) return false;

    const word = emit.word_before(emitter, open) orelse return false;
    const looped = line.word_is(emitter, word, &.{ "for", "if", "while" });
    if (!looped) return false;
    if (list.headed_loop(emitter, open)) return false;

    const statement = coded_after(emitter, step.position) orelse return false;
    const token = emitter.tokens[statement];
    return token.kind != .block_start and !token.is_punctuation(.semicolon);
}

fn split_holed(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const templated = tmpl.holed(emitter) or tmpl.template_piece(emitter, step.position);

    if (templated) {
        if (tmpl.template_piece(emitter, step.position)) return false;
        return span.chain_broken(emitter, step.position);
    }

    if (walk.substituting(emitter.source, emitter.tokens[step.previous])) return false;
    if (tmpl.template_closes(emitter, step.previous)) return false;

    if (unite.intersect_led(emitter, step.position)) {
        if (!emit.comment_ended(emitter, step.previous)) return false;
    }

    return null;
}

fn split_commented(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.policy.chain_simples) {
        if (emit.is_dot(emitter, step.previous)) {
            if (emitter.tokens[step.position].kind != .comment) return false;
        }
    }

    const operand = span.comment_operand(emitter, step) or
        comment.keyword_commented(emitter, step);

    if (operand) return false;
    if (unite.annotation_comment_fits(emitter, step)) return false;
    if (unite.bar_comment_joined(emitter, step)) return false;

    if (emitter.comment_moved) |moved| {
        if (moved.open == step.previous) return false;
    }

    const opening = emit.comment_opening(emitter, step.position) != null or
        comment.dotted(emitter, step.position) != null or
        comment.jump_paren_close(emitter, step) or
        unite.annotation_comment_broken(emitter, step) or
        unite.union_angle_comment_broken(emitter, step);

    if (opening) return true;
    return null;
}

fn split_casted(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const token = emitter.tokens[step.position];
    const text_previous = emitter.tokens[step.previous].text(emitter.source);

    if (wrap.cast_paren_edge(emitter, step)) return false;
    if (emitter.comment_broke == step.previous) return true;
    if (comment.cast_led(emitter, step)) return true;

    if (emitter.wraps_ended == step.position) {
        if (token.is_punctuation(.comma)) return false;
        if (token.is_punctuation(.semicolon)) return false;
        if (key.cast_ended_at(emitter, step.position)) return false;
    }

    if (walk.eql(text_previous, ">")) {
        if (wrap.cast_open(emitter, step.previous) != null) return false;
    }

    if (token.is_punctuation(.paren_open)) {
        if (std.mem.endsWith(u8, text_previous, ">")) {
            const angles_previous = emitter.brackets.angles_at(step.previous);
            const angles_position = emitter.brackets.angles_at(step.position);
            if (angles_previous > angles_position) return false;
        }
    }

    return null;
}

fn keyword_paren(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[step.position].is_punctuation(.paren_open)) return false;
    return line.word_is(emitter, step.previous, &keyword_heads);
}

fn split_trailed(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const kind_previous = emitter.tokens[step.previous].kind;

    if (comment.suffix_carried(emitter, step)) return false;

    if (jsx.enclosed(emitter, step)) return false;

    if (emit.comment_ended(emitter, step.previous)) {
        if (unite.intersect_group_joined(emitter, step.position)) return false;
        if (unite.union_group_bar(emitter, step.position)) return false;
        if (!list.spreads(emitter)) return true;
    }

    if (emit.comment_trailing(emitter, step.position)) {
        if (!walk.is_open(kind_previous)) return false;
    }

    if (comment.commented_tail(emitter, step.position)) return !list.spreads(emitter);

    const opened = kind_previous.eql(.{ .punctuation = .bracket_open }) or
        kind_previous.eql(.{ .punctuation = .paren_open });

    if (opened) {
        if (join.closing_of(emitter, step.previous) == step.position) {
            return false;
        }
    }

    return null;
}

fn split_angled(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (unite.union_angle_framed(emitter, step.position)) {
        if (unite.union_broken(emitter, step.position)) return true;
    }

    if (join.angle_object_edge(emitter, step)) return false;

    const barred = unite.union_group_bar(emitter, step.position);

    if (!barred) {
        if (join.angle_commented(emitter, step)) return true;
    }

    const owned = join.angle_spread(emitter, step.position) or
        unite.hole_operand_owned(emitter, step.position) or
        jsx.chain_owned(emitter, step) or
        curry.arrow_chain_joined(emitter, step.position) or
        unite.union_cast_joined(emitter, step.position) or
        unite.union_paren_joined(emitter, step.position) or
        unite.intersect_group_joined(emitter, step.position);

    if (owned) return false;
    return null;
}

fn split_broken(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (split_expanded(emitter, step)) return true;
    if (span.chain_broken(emitter, step.position)) return true;
    if (call.tested_dot(emitter, step.position)) return true;

    if (access.member_parted(emitter, step.position)) return true;
    if (link.comment_linked(emitter, step)) return true;
    if (span.binary_operand_parted(emitter, step)) return true;

    if (!tern.ternary_source_parted(emitter, step)) {
        if (tern.ternary_forced(emitter, step.position)) return true;
    }

    if (tern.ternary_comment_forced(emitter, step.position)) return true;
    if (unite.class_decorated(emitter, step)) return true;

    const claused = clause.parted(emitter, step) or
        comment.commented_clause(emitter, step) or
        bind.declare_headed(emitter, .{ .position = step.position, .prior = step.previous }) or
        unite.header_conditioned(emitter, step.previous) or
        unite.header_operand_parted(emitter, step.previous) or
        unite.intersect_broken(emitter, step.previous);

    if (claused) return true;

    const cursor: core.Prior = .{ .position = step.position, .prior = step.previous };

    return bind.sequence_headed(emitter, cursor) or bind.sequence_broken(emitter, cursor);
}

fn split_expanded(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.depth == 0) return false;
    if (list.spreads(emitter)) return false;

    const frame = line.frame(emitter);
    if (emit.mark_of(emitter, frame.open) & brace.mark_expanded == 0) return false;
    return span.spread_listed(emitter, step);
}

fn split_parted(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (sole.spread_parted(emitter, step)) |held| return held;

    if (tern.ternary_orphan(emitter, step.position)) {
        if (body.parts_at(emitter, step)) return true;
    }

    if (list.spreads(emitter)) {
        if (span.union_framed(emitter)) {
            if (unite.union_broken(emitter, step.position)) return true;
            if (unite.union_comment_broken(emitter, step)) return true;
        }

        if (heritage.broken(emitter, step.position)) return true;
    }

    return null;
}

fn label_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;
    return emit.mark_of(emitter, step.previous) & brace.mark_label != 0;
}

fn split_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);
    assert(emitter.assigns <= core.assign_depth_max);

    if (own.cast_tested(emitter, step.previous)) return true;

    if (list.spreads(emitter)) return true;
    if (list.returns_held(emitter)) return true;
    if (label_joined(emitter, step)) return true;
    if (own.value_led(emitter, step)) return true;
    if (tern.branch_softened(emitter, step)) return true;

    for (emitter.assigned[0..emitter.assigns]) |held| {
        if (held.equals == step.previous) return true;
    }

    const joined =
        own.assign_body_joined(emitter, .{ .position = step.position, .prior = step.previous }) or
        bind.binder_joined(emitter, .{ .position = step.position, .prior = step.previous }) or
        bind.sequence_softly_parted(
            emitter,
            .{ .position = step.position, .prior = step.previous },
        ) or
        unite.union_member_joined(emitter, step.previous) or
        unite.union_group_bar(emitter, step.position) or
        span.binary_joined(emitter, step) or
        span.chain_flatted(emitter, step.position) or
        own.template_joined(emitter, step.previous) or
        unite.intersect_joined(emitter, step.previous);

    if (joined) return true;

    if (emitter.policy.chain_simples) {
        if (emit.is_dot(emitter, step.position)) {
            if (link.member_grouped(emitter, step.position)) return true;
        }
    }

    return split_fitted(emitter, step);
}

fn split_fitted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const shaped = bind.pattern_joined(emitter, step.position) or
        span.owned_join(emitter, step.position);

    if (shaped) return true;

    const chained = emit.is_dot(emitter, step.position) and
        emit.breaks(emitter, .{ .position = step.position, .prior = step.previous });

    if (emit.wrap_headed(emitter)) {
        if (!chained) return true;
    }

    if (!chained) {
        if (list.loop_joined(emitter, step.position)) return true;
    }

    const fitted = comment.return_joined(emitter, step) or
        emit.brace_joined(emitter, .{ .position = step.position, .prior = step.previous }) or
        emit.body_brace_joined(emitter, .{ .position = step.position, .prior = step.previous }) or
        call.arrow_body_joined(emitter, .{ .position = step.position, .prior = step.previous }) or
        span.header_fitted(emitter, step) or
        own.value_joined(emitter, .{ .position = step.position, .prior = step.previous }) or
        comment.binary_wrapped(emitter) or
        comment.binary_leads(emitter, step.position) or
        tern.ternary_parted(emitter, step.position) or
        tern.ternary_parted(emitter, step.previous) or
        list.pattern_type_joined(emitter) or
        unite.declare_group_comma(emitter, step.previous) or
        flat_joined(emitter, step) or
        list.loop_closed(emitter, step.position);

    return fitted;
}

fn flat_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.depth == 0) return false;

    const comment_led = emitter.tokens[step.previous].kind == .comment and
        !brace.is_close(emitter.tokens[step.position].kind);

    if (comment_led) {
        if (body.parts_at(emitter, step)) return false;
    }

    if (call.tested_joined(emitter, step.position)) return true;
    if (!call.flat_paren(emitter, line.frame(emitter).open)) return false;
    return !unite.union_broken(emitter, step.position);
}

fn prefix_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;
    if (module_named(emitter, step.position)) return true;
    if (call.unary_at(emitter, step.previous)) return true;
    if (!line.word_is(emitter, step.previous, &prefix_words)) return false;

    const held = emit.back_of(emitter, step.previous) orelse return true;
    if (line.word_is(emitter, held, emitter.policy.prefix_words)) return false;
    return !emit.is_dot(emitter, held);
}

fn module_named(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!line.word_is(emitter, position, &.{"from"})) return false;

    const after = emit.ahead_of(emitter, position) orelse return false;
    return emitter.tokens[after].kind == .string;
}

pub fn unsourced(emitter: *const Emitter) bool {
    assert(emitter.count == emitter.tokens.len);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;
    return emitter.policy.header_parens;
}

fn code_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!unsourced(emitter)) return false;
    if (emitter.tokens[step.previous].kind == .comment) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;
    if (emitter.tokens[step.previous].kind == .block_end) return false;
    if (tagged(emitter, step)) return true;
    if (code_joined_before(emitter, step)) return true;
    if (intersected(emitter, step)) return true;
    if (required(emitter, step)) return true;
    return code_joined_behind(emitter, step);
}

fn intersected(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.decorators) return false;
    if (!line.word_is(emitter, step.previous, &.{"&"})) return false;
    if (emitter.tokens[step.position].kind == .block_start) return true;

    const held = emit.back_of(emitter, step.previous) orelse return false;
    return emitter.tokens[held].kind == .block_end;
}

fn required(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.tokens[step.previous].is_punctuation(.assign)) return false;
    if (!line.word_is(emitter, step.position, &.{"require"})) return false;

    const named = emit.back_of(emitter, step.previous) orelse return false;
    const word = emit.back_of(emitter, named) orelse return false;
    return line.word_is(emitter, word, &.{ "import", "type" });
}

fn tagged(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const text = emitter.tokens[step.position].text(emitter.source);
    if (!std.mem.startsWith(u8, text, "`")) return false;
    return emitter.tokens[step.previous].ends_a_value();
}

fn code_joined_before(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const token = emitter.tokens[step.position];
    if (token.is_punctuation(.colon)) return !tern.ternary(emitter, step.position);
    if (token.is_punctuation(.assign)) return true;
    if (token.is_punctuation(.comma)) return true;
    if (token.is_punctuation(.semicolon)) return true;
    if (line.word_is(emitter, step.position, &.{ "=>", "await", "<" })) return true;
    return own.compound_operator(emitter, step.position);
}

fn code_joined_behind(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (line.word_is(emitter, step.previous, &.{ "*", "@", "extends" })) return true;
    if (!emitter.tokens[step.previous].is_punctuation(.comma)) return false;
    if (sequence_stated(emitter, step.previous)) return true;

    const named = emit.back_of(emitter, step.previous) orelse return false;
    const word = emit.back_of(emitter, named) orelse return false;
    return line.word_is(emitter, word, &.{"import"});
}

fn sequence_stated(emitter: *const Emitter, comma: u32) bool {
    assert(comma < emitter.count);
    assert(emitter.tokens[comma].is_punctuation(.comma));

    if (emitter.depth > 0) {
        if (!emitter.nest[emitter.depth - 1].bodied) return false;
    }

    if (bind.declares_item(emitter, comma)) return false;
    return !bind.declares_headed(emitter);
}

fn operand_opened(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.chain_simples) return false;
    if (!walk.is_open(emitter.tokens[step.position].kind)) return false;
    return line.word_is(emitter, step.previous, &.{ "&&", "??", "||" });
}

fn split_sourced(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const from = emitter.tokens[step.previous].end();
    const to = emitter.tokens[step.position].offset;
    if (body.parted_by(emitter, .{ .from = from, .to = to }) == 0) return false;
    if (prefix_joined(emitter, step)) return false;
    if (code_joined(emitter, step)) return false;
    if (operand_opened(emitter, step)) return false;

    const joined =
        own.assign_sourced(emitter, .{ .position = step.position, .prior = step.previous }) or
        join.paren_joined(emitter, step) or
        clause.seated_joined(emitter) or
        wrap.binary_stated_joined(emitter, step) or
        link.chain_grouped(emitter, step) or
        link.chain_singled(emitter, step.position) or
        return_colon_joined(emitter, step) or
        body.return_type_joined(emitter, step) or
        join.angle_joined(emitter, step.position) or
        list.mapped_joined(emitter, step) or
        list.lookup_joined(emitter, step) or
        list.template_joined(emitter, step.position) or
        span.operator_leads(emitter, step.position) or
        join.assign_led(emitter, step.position) or
        call.curried_joined(emitter, .{ .position = step.position, .prior = step.previous }) or
        sole.soled_joined(emitter, step.previous) or
        unite.annotation_joined(emitter, step) or
        bind.sequence_paren_joined(
            emitter,
            .{ .position = step.position, .prior = step.previous },
        ) or
        unite.annotation_comment_joined(emitter, step) or
        comment.return_comment_joined(emitter, step) or
        items.item_glued_at(emitter, step.position) or
        heavy_sourced(emitter, step.position);

    return !joined;
}

fn heavy_sourced(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return false;

    const argued = emitter.wrapped[emitter.wraps_owed - 1].wrap == .argued;

    if (!argued) {
        if (!unsourced(emitter)) return false;
    }

    if (wrap.logical_tail(emitter, position)) return false;
    if (sole.soled_heavy(emitter)) return true;
    return sole.heavy_lined(emitter);
}

fn coded_after(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    var scan = position + 1;

    while (scan < emitter.count) : (scan += 1) {
        const token = emitter.tokens[scan];
        if (token.length == 0) continue;
        if (token.kind == .newline) continue;
        if (token.kind == .comment) continue;
        assert(scan <= emitter.count);

        return scan;
    }

    return null;
}

fn arm_broken(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (arms(emitter, step.previous)) {
        if (arm_commented(emitter, step)) return false;
        if (emitter.tokens[step.position].kind != .block_start) return true;
    }

    if (!emitter.policy.body_parts) return false;
    if (!line.arming(emitter, step.position)) return false;

    const kind = emitter.tokens[step.previous].kind;
    if (kind == .block_end) return true;
    return kind.eql(.{ .punctuation = .semicolon });
}

fn arm_commented(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    var last = step.position;

    if (!emitter.policy.chain_simples) return false;
    if (body.parts_at(emitter, step)) return false;

    for (0..emitter.count) |_| {
        const token = emitter.tokens[last];
        if (token.kind != .comment) return false;
        if (!std.mem.startsWith(u8, token.text(emitter.source), "/*")) return false;

        const after = emit.ahead_of(emitter, last) orelse return true;
        if (body.parts_at(emitter, .{ .position = after, .previous = last })) return true;
        if (emitter.tokens[after].kind == .block_end) return true;

        last = after;
    }

    return false;
}

pub fn valued_source(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.options.indent_width > 0);

    if (emitter.tokens[position].kind == .block_end) return false;
    return value_kept(emitter, position) != null;
}

fn value_opened(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    if (emitter.tokens[step.previous].kind == .comment) return null;

    const plain: ?bool = if (emitter.tokens[step.position].kind == .comment) null else false;
    const layout = value_kept(emitter, step.position) orelse return plain;
    if (step.previous != layout.colon) return null;
    if (layout.lined) return true;
    return plain;
}

fn value_kept(emitter: *const Emitter, position: u32) ?Valued {
    assert(position < emitter.count);
    assert(emitter.options.line_width > 0);

    const valueless = emitter.policy.source_values.len == 0;

    if (valueless) {
        if (emitter.policy.value_cap == 0) return null;
    }

    var head = edge.statement_head(emitter, position) orelse return null;

    for (0..emitter.count) |_| {
        if (head >= position) return null;
        if (emitter.tokens[head].kind != .comment) break;

        head = emit.ahead_of(emitter, head) orelse return null;
    }

    if (head >= position) return null;

    assert(head < position);

    const colon = emit.ahead_of(emitter, head) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;

    const tally = value_tally(emitter, colon);

    if (word_is_folded(emitter, head, emitter.policy.source_values)) {
        return .{ .colon = colon, .lined = tally.lined };
    }

    if (!value_one_per_line(emitter, head, &tally)) return null;
    return .{ .colon = colon, .lined = true };
}

fn word_is_folded(emitter: *const Emitter, position: u32, words: []const []const u8) bool {
    assert(position < emitter.count);
    assert(words.len <= std.math.maxInt(u32));

    const bytes = emitter.tokens[position].text(emitter.source);

    for (words) |word| {
        if (word.len != bytes.len) continue;
        if (std.ascii.eqlIgnoreCase(bytes, word)) return true;
    }

    return false;
}

fn value_one_per_line(emitter: *const Emitter, head: u32, tally: *const ValueTally) bool {
    assert(head < emitter.count);
    assert(tally.group_count > 0);

    if (emitter.policy.value_cap == 0) return false;

    const grouped = tally.group_count >= 2 and tally.group_size_max >= 2;

    if (grouped) {
        const custom = std.mem.startsWith(u8, emitter.tokens[head].text(emitter.source), "--");
        if (!custom) return false;
    }

    if (!tally.delimited) return false;
    if (tally.count <= emitter.policy.value_cap) return false;
    return tally.size >= emitter.options.line_width;
}

fn value_tally(emitter: *const Emitter, colon: u32) ValueTally {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    var tally: ValueTally = .{
        .count = 0,
        .delimited = false,
        .group_count = 1,
        .group_size = 0,
        .group_size_max = 0,
        .items = 0,
        .lined = false,
        .size = 0,
    };

    var depth: u32 = 0;
    var element: ?ValueElement = null;
    var last = emitter.tokens[colon].end();
    var scan = colon;

    for (0..core.define_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse break;
        const token = emitter.tokens[held];

        assert(held > scan);

        scan = held;

        if (depth == 0) {
            if (value_stops(emitter, token)) break;

            const item = value_item(emitter, token, element, last);

            if (item != .joined) element = value_closed(&tally, element);

            switch (item) {
                .comment => continue,
                .delimiter => value_delimited(emitter, &tally, token, last),
                .element => {
                    value_led(emitter, &tally, token, last);

                    element = .{ .end = token.end(), .start = token.offset };
                },
                .joined => {},
            }
        }

        if (bind.bracket_opens(emitter, held)) depth += 1;
        if (walk.is_close(token.kind)) depth -|= 1;
        if (token.kind != .comment) last = token.end();
        if (element) |*open| open.end = last;
    }

    _ = value_closed(&tally, element);

    tally.group_size_max = @max(tally.group_size_max, tally.group_size);

    assert(tally.count <= tally.size);

    return tally;
}

fn value_stops(emitter: *const Emitter, token: Token) bool {
    assert(token.length > 0);
    assert(token.end() <= emitter.source.len);

    if (token.kind == .block_end) return true;

    const bytes = token.text(emitter.source);
    return walk.eql(bytes, ";") or walk.eql(bytes, "!");
}

fn value_item(emitter: *const Emitter, token: Token, element: ?ValueElement, last: u32) ValueItem {
    assert(token.length > 0);
    assert(last <= token.offset);
    if (element) |held| assert(held.start <= held.end);

    if (token.kind == .comment) return .comment;

    const bytes = token.text(emitter.source);
    const delimits = walk.eql(bytes, ",") or walk.eql(bytes, "/");
    if (delimits) return .delimiter;

    const open = element orelse return .element;

    assert(open.start < token.offset);

    return if (token.offset == last) .joined else .element;
}

fn value_closed(tally: *ValueTally, element: ?ValueElement) ?ValueElement {
    if (element) |held| assert(held.start <= held.end);

    const closed = element orelse return null;

    assert(closed.start < closed.end);
    assert(tally.count <= tally.size);

    const length = closed.end - closed.start;

    tally.group_size += 1;

    if (length > 1) {
        tally.count += 1;
        tally.size += length;
    }

    return null;
}

fn value_delimited(emitter: *const Emitter, tally: *ValueTally, token: Token, last: u32) void {
    assert(token.length == 1);
    assert(last <= token.offset);

    value_led(emitter, tally, token, last);

    tally.delimited = true;

    if (!walk.eql(token.text(emitter.source), ",")) {
        tally.group_size += 1;

        return;
    }

    tally.group_size_max = @max(tally.group_size_max, tally.group_size);
    tally.group_size = 0;
    tally.group_count += 1;
}

fn value_led(emitter: *const Emitter, tally: *ValueTally, token: Token, last: u32) void {
    assert(last <= token.offset);
    assert(token.length > 0);

    if (tally.items > 0) {
        if (body.parted_by(emitter, .{ .from = last, .to = token.offset }) > 0) tally.lined = true;
    }

    tally.items += 1;
}

pub fn welded(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (core.memo_found(
        emitter,
        .welded,
        .{ .argument = step.previous, .position = step.position },
    )) |answer| return answer == 1;

    const held = welded_scanned(emitter, step);

    core.memo_store(
        emitter,
        .welded,
        .{ .answer = @intFromBool(held), .argument = step.previous, .position = step.position },
    );

    return held;
}

fn welded_scanned(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    const held = emitter.tokens[step.previous].kind;
    const kind = emitter.tokens[step.position].kind;
    const brace_spaced = emitter.policy.brace_spaces;
    const block_opened = brace_spaced and held == .block_start;
    const block_closed = brace_spaced and kind == .block_end;
    const opened = walk.is_open(held) and !block_opened;
    const closed = walk.is_close(kind) and !block_closed;

    if (opened) return true;
    if (closed) return true;
    if (emit.is_dot(emitter, step.position)) return true;
    if (emit.is_dot(emitter, step.previous)) return true;
    if (tmpl.template_glued(emitter, step)) return true;
    if (kind.eql(.{ .punctuation = .comma })) return true;
    return kind.eql(.{ .punctuation = .semicolon });
}

pub fn semicolon_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.tokens[step.position].is_punctuation(.semicolon)) return false;

    const token = emitter.tokens[step.previous];
    const bytes = token.text(emitter.source);

    if (token.is_punctuation(.semicolon)) return false;
    if (std.mem.startsWith(u8, bytes, "//")) return false;
    if (std.mem.startsWith(u8, bytes, "\\\\")) return false;
    return std.mem.findScalar(u8, bytes, '\n') == null;
}

fn comma_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.comma_joins) return false;
    if (!emitter.tokens[step.position].is_punctuation(.comma)) return false;

    const token = emitter.tokens[step.previous];
    if (token.kind == .comment) return false;
    return !std.mem.startsWith(u8, token.text(emitter.source), "\\\\");
}

fn return_colon_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[step.position].is_punctuation(.colon)) return false;
    if (!emitter.tokens[step.previous].is_punctuation(.paren_close)) return false;
    if (tern.ternary(emitter, step.position)) return false;
    return !arms(emitter, step.position);
}

pub fn arm_ahead(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;

    const token = emitter.tokens[position];

    const coded = if (token.kind == .comment)
        line.coding(emitter, position) orelse return false
    else
        position;

    const text = emitter.tokens[coded].text(emitter.source);
    if (walk.eql(text, "case")) return true;
    return walk.eql(text, "default");
}

pub fn arms(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.body_parts) return false;
    if (!emitter.tokens[position].is_punctuation(.colon)) return false;
    return armed(emitter, position);
}

pub fn armed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emitter.policy.clause_words.len == 0) return false;
    if (emit.labels_case(emitter, position)) return true;

    var depth: u32 = 0;
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        assert(scan < position);
        assert(depth <= position);

        const token = emitter.tokens[scan];

        if (walk.is_close(token.kind)) {
            const open = if (depth == 0) emitter.brackets.open_of(scan) else null;

            if (open) |held| {
                scan = held;

                continue;
            }

            depth += 1;

            continue;
        }

        const opening = walk.is_open(token.kind) or walk.substituting(emitter.source, token);

        if (opening) {
            if (depth == 0) return false;

            depth -= 1;

            continue;
        }

        if (depth > 0) continue;
        if (token.kind == .comment) continue;

        const word = emit.word_before(emitter, scan);
        const reached = if (word) |held| emit.is_dot(emitter, held) else false;
        const clause_armed = !reached and line.word_is(emitter, scan, emitter.policy.clause_words);

        if (clause_armed) {
            if (emitter.policy.chain_simples) {
                if (!own.switch_framed(emitter, scan)) return false;
            }

            return armed_clause(emitter, scan);
        }

        if (armed_stopped(emitter, token)) return false;
    }

    return false;
}

fn armed_clause(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.policy.clause_words.len > 0);

    if (flushed(emitter, scan)) return true;

    const word = emit.word_before(emitter, scan) orelse return true;
    const before = coded_at(emitter, word) orelse return true;
    const kind = emitter.tokens[before].kind;
    if (kind == .block_end) return true;
    if (kind.eql(.{ .punctuation = .colon })) return true;
    if (kind.eql(.{ .punctuation = .semicolon })) return true;
    if (kind != .block_start) return false;

    const held = emit.word_before(emitter, before) orelse return false;
    return emitter.tokens[held].is_punctuation(.paren_close);
}

fn armed_stopped(emitter: *const Emitter, token: Token) bool {
    assert(!walk.is_open(token.kind));
    assert(!walk.is_close(token.kind));

    const bytes = token.text(emitter.source);

    if (token.kind == .keyword) {
        if (!word_listed(&core.arm_operands, bytes)) return true;
    }

    if (token.is_punctuation(.colon)) return true;
    if (token.is_punctuation(.comma)) return true;
    if (token.is_punctuation(.semicolon)) return true;
    return walk.eql(bytes, "?");
}

pub fn separated(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.comma.length == 1);
    assert(emitter.semicolon.length == 1);

    const open = emitter.brackets.open_of(position);
    const membered = if (open) |held| list.type_membered(emitter, held) else false;

    const typed = membered or
        emit.branch_tailed(emitter, position);

    const terminated = typed and emitter.tokens[position].kind == .block_end;
    const held = if (terminated) emitter.semicolon else emitter.comma;

    try emitter.document.push(.{ .text = .{ .source = .literal, .span = held } });
}

pub fn dropped(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (jsx.jsxing(emitter, position)) return false;
    if (semi.empty_statement(emitter, position)) return true;

    if (emitter.comment_after) |last| {
        if (position <= last) {
            if (emitter.tokens[position].kind == .comment) return true;
        }
    }

    if (emitter.comment_moved) |moved| {
        if (moved.comment == position) return true;
    }

    if (span.wrap_dropped(emitter, position)) return true;

    const listed = join.angle_dropped(emitter, position) or
        join.angle_comma_dropped(emitter, position) or
        unite.union_dropped(emitter, position) or
        comment.else_commented(emitter, position);

    if (listed) return true;
    return dropped_separator(emitter, position);
}

fn dropped_separator(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const token = emitter.tokens[position];
    const separator = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
    if (!separator) return false;

    const after = dropped_ahead(emitter, position) orelse return false;
    if (!walk.is_close(emitter.tokens[after].kind)) return false;
    if (tmpl.holed(emitter)) return true;

    if (setter_kept(emitter, after)) return false;
    if (list.membered_interface(emitter, position)) return false;

    if (list.spreads(emitter)) {
        if (dropped_spread(emitter, .{ .close = after, .position = position })) return true;
    }

    if (dropped_flat(emitter, .{ .close = after, .position = position })) return true;

    const joined = dropped_joined(emitter, .{ .close = after, .position = position });
    const dropping = emitter.policy.comma_drops or joined;
    if (!dropping) return false;
    if (!token.is_punctuation(.comma)) return false;

    const before = comment.back(emitter, position) orelse return false;
    const kind = emitter.tokens[before].kind;
    if (walk.is_open(kind)) return false;
    if (kind.eql(.{ .punctuation = .comma })) return false;
    if (joined) return true;
    return !body.parts_at(emitter, .{ .position = after, .previous = position });
}

pub fn dropped_ahead(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind != .comment);

    if (comment.separated(emitter, position) == null) return emit.ahead_of(emitter, position);
    return emit.ahead_of(emitter, comment.block_tail(emitter, position));
}

fn setter_kept(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(walk.is_close(emitter.tokens[close].kind));

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return false;

    const open = emit.opened(emitter, close) orelse return false;
    return list.setter_parameters(emitter, open);
}

fn dropped_spread(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(emitter.depth > 0);

    if (list.chains_a_header(emitter)) return false;

    const soled = soled_tuple(emitter, cursor.close) and
        !body.parts_at(emitter, .{ .position = cursor.close, .previous = cursor.position });
    if (soled) return false;
    if (cursor.close != emitter.nest[emitter.depth - 1].close) return false;
    return !list.hole_comma(emitter, cursor.position);
}

fn dropped_flat(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.depth == 0) return false;

    const frame = &emitter.nest[emitter.depth - 1];
    if (frame.close != cursor.close) return false;

    if (emitter.tokens[cursor.close].is_punctuation(.bracket_close)) return frame.returned;
    if (emitter.tokens[cursor.close].kind != .block_end) return false;
    if (frame.spread != null) return false;
    if (frame.parted) return false;
    if (!emit.roled(emitter, frame.open, brace.role_type)) return false;
    return !body.parts_at(emitter, .{ .position = cursor.close, .previous = cursor.position });
}

fn dropped_joined(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position < cursor.close);
    assert(cursor.close < emitter.count);

    if (!body.parts_at(
        emitter,
        .{ .position = cursor.close, .previous = cursor.position },
    )) return false;

    const joined = bind.pattern_joined(emitter, cursor.close) or
        call.tested_joined(emitter, cursor.position);

    if (!joined) return false;
    return !soled_tuple(emitter, cursor.close);
}

fn soled_tuple(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(walk.is_close(emitter.tokens[close].kind));

    if (emitter.policy.comma_drops) return false;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return false;

    const open = emit.opened(emitter, close) orelse return false;
    if (list.calling(emitter, open)) return false;
    if (turbofished(emitter, open)) return false;
    return wide.element_count(emitter, .{ .close = close, .open = open }) < 2;
}

fn turbofished(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const angle = emit.back_of(emitter, open) orelse return false;
    const text = emitter.tokens[angle].text(emitter.source);
    if (!list.closes_angle(text)) return false;

    const colons = list.opening(emitter, .{ .depth = @intCast(text.len), .position = angle }) orelse
        return false;
    return walk.eql(emitter.tokens[colons].text(emitter.source), "::");
}

fn clausing(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const before = emit.word_before(emitter, position) orelse return true;
    if (line.word_is(emitter, before, emitter.policy.empty_words)) return true;
    if (empty_followed(emitter, position)) return true;
    if (edge.block_stated(emitter, before)) return true;

    if (unsourced(emitter)) {
        const labeled = emitter.tokens[before].is_punctuation(.colon) and
            emit.mark_of(emitter, before) & brace.mark_label != 0;

        if (labeled) return true;
    }

    if (!emitter.tokens[before].is_punctuation(.paren_close)) return false;

    const open = emit.opened(emitter, before) orelse return false;
    const word = clausing_word(emitter, open) orelse return false;
    if (!line.word_is(emitter, word, emitter.policy.empty_words)) return false;
    if (list.member_worded(emitter, word)) return false;
    return !clauses_at(emitter, .{ .close = before, .open = open });
}

fn clausing_word(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const held = emit.word_before(emitter, open) orelse return null;

    if (walk.eql(emitter.tokens[held].text(emitter.source), "await")) {
        return emit.word_before(emitter, held);
    }

    return held;
}

fn empty_followed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (emitter.policy.empty_follows.len == 0) return false;

    const close = join.closing_of(emitter, position) orelse return false;
    const held = line.coding(emitter, close) orelse return false;

    return line.word_is(emitter, held, emitter.policy.empty_follows);
}

fn clauses_at(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const opened = walk.is_open(token.kind) or token.kind == .block_start;

        if (token.is_punctuation(.semicolon)) return true;
        if (opened) scan = emitter.brackets.close_of(scan) orelse return false;
    }

    return false;
}

fn accessor_word(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!line.word_is(emitter, previous, &core.accessor_words)) return false;

    const held = emit.back_of(emitter, previous) orelse return true;
    return !emit.is_dot(emitter, held);
}

pub fn emptied(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (emitter.tokens[step.position].kind != .block_end) return null;
    if (emitter.tokens[step.previous].kind != .block_start) return null;

    if (emitter.policy.empty_words.len == 0) return null;
    return clausing(emitter, step.previous);
}

pub fn added(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (jsx.jsxing(emitter, position)) return false;
    if (tmpl.holed(emitter)) return false;
    if (added_hole(emitter)) return false;

    if (items.item_comma(emitter, position)) return true;

    if (emit.branch_tailed(emitter, position)) return true;

    return closed_added(
        emitter,
        position,
        .{ .last = emit.back_of(emitter, position), .written = emitter.previous },
    );
}

fn closed_added(
    emitter: *const Emitter,
    position: u32,
    prior: struct { last: ?u32, written: ?u32 },
) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    if (prior.written) |held| assert(held < position);
    if (prior.last) |held| assert(held < position);

    if (claused_added(emitter, position, prior.written)) return true;
    if (list.spreads(emitter)) return false;
    if (list.returns_held(emitter)) return false;

    const token = emitter.tokens[position];
    const closing = token.kind == .block_end or token.closes_a_group();
    if (!closing) return false;
    if (list.paren_type_led(emitter, line.frame(emitter).open)) return false;
    if (call.required_alias(emitter, line.frame(emitter).open)) return false;
    if (list.mapped_key(emitter, line.frame(emitter).open)) return false;
    if (list.computed_key(emitter, line.frame(emitter).open)) return false;

    const previous = prior.written orelse return false;
    const listed = emitter.policy.comma_adds;

    if (!listed) return false;
    return added_parted(emitter, .{ .position = position, .written = previous });
}

fn claused_added(emitter: *const Emitter, position: u32, written: ?u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    if (written) |prior| assert(prior < position);

    const token = emitter.tokens[position];
    const allowed = token.kind == .block_start;
    if (!allowed) return false;

    const held = written orelse return false;
    const previous = comment_trailed(emitter, held) orelse return false;

    assert(previous < position);

    if (emitter.tokens[previous].is_punctuation(.comma)) return false;

    const head = claused_head(emitter, previous) orelse return false;
    if (head == previous) return false;

    if (!body.parts_at(emitter, .{ .position = position, .previous = previous })) return false;

    const from = emitter.tokens[head].end();
    const to = emitter.tokens[previous].offset;

    if (body.parted_by(emitter, .{ .from = from, .to = to }) == 0) return false;

    if (wide.invoked(emitter)) return false;
    return wanted(emitter, position);
}

fn claused_head(emitter: *const Emitter, last: u32) ?u32 {
    assert(last < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = last;

    for (0..core.define_scan_max) |_| {
        const token = emitter.tokens[scan];

        if (walk.eql(token.text(emitter.source), "where")) {
            if (!line.word_is(emitter, scan, emitter.policy.clause_words)) return null;
            return scan;
        }

        if (token.kind == .block_start) return null;
        if (token.kind == .block_end) return null;
        if (walk.is_open(token.kind)) return null;
        if (token.is_punctuation(.semicolon)) return null;

        if (walk.is_close(token.kind)) {
            scan = emitter.brackets.open_of(scan) orelse return null;
        }

        scan = emit.back_of(emitter, scan) orelse return null;
    }

    return null;
}

fn added_hole(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const open = line.frame(emitter).open;

    assert(open < emitter.count);

    return walk.substituting(emitter.source, emitter.tokens[open]);
}

fn added_parted(emitter: *const Emitter, bounds: struct { position: u32, written: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.written < bounds.position);

    if (jsx.comments_trailed(emitter, bounds.written)) return false;

    const previous = comment_trailed(emitter, bounds.written) orelse return false;
    const held = emitter.tokens[previous].kind;
    const kind = emitter.tokens[bounds.position].kind;

    assert(previous <= bounds.written);

    if (walk.is_open(held)) return false;
    if (held.eql(.{ .punctuation = .comma })) return false;

    if (kind == .block_end) {
        if (held.eql(.{ .punctuation = .semicolon })) return false;
    }

    if (span.spread_rest(emitter, bounds.position)) return false;

    const block = emitter.brackets.open_of(bounds.position);
    const membered = if (block) |open| list.type_membered(emitter, open) else false;

    const parting =
        body.parts_at(emitter, .{ .position = bounds.position, .previous = previous }) or
        wide.forced(emitter, .{ .position = bounds.position, .prior = previous }) or
        span.spread_listed(emitter, .{ .position = bounds.position, .previous = previous }) or
        (membered and edge.bodied(emitter, .{ .position = bounds.position, .previous = previous }));

    if (!parting) return false;

    const listed = sole.listed(emitter, bounds.position) or
        membered;

    if (!listed) return false;
    if (sole.comma_denied(emitter, bounds.position)) return false;

    if (kind.eql(.{ .punctuation = .bracket_close })) {
        if (emit.opened(emitter, bounds.position)) |open| {
            if (macros.bracket_repeated(
                emitter,
                .{ .close = bounds.position, .open = open },
            )) return false;
        }
    }

    if (rested(emitter, bounds.position)) return false;

    if (call.tested_joined(emitter, previous)) return false;
    if (bind.pattern_joined(emitter, bounds.position)) return false;

    return !wide.invoked(emitter);
}

fn comment_trailed(emitter: *const Emitter, previous: u32) ?u32 {
    assert(previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = previous;

    for (0..emitter.count) |_| {
        const token = emitter.tokens[scan];
        if (token.kind != .comment) return scan;

        const text = token.text(emitter.source);
        if (!std.mem.startsWith(u8, text, "/*")) return null;
        if (std.mem.findScalar(u8, text, '\n') != null) return null;

        const before = emit.back_of(emitter, scan) orelse return null;
        if (body.parts_at(emitter, .{ .position = scan, .previous = before })) return null;

        scan = before;
    }

    return null;
}

fn rested(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!bind.rested_run(emitter, position)) return false;

    return true;
}

pub fn specifier_open(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.chain_simples) return false;
    if (emitter.tokens[open].kind != .block_start) return false;

    const word = emit.word_before(emitter, open) orelse return false;
    const bytes = emitter.tokens[word].text(emitter.source);
    if (walk.eql(bytes, "export")) return true;
    if (walk.eql(bytes, "import")) return true;

    const held = emit.word_before(emitter, word) orelse return false;
    const attributed = walk.eql(bytes, "with") or walk.eql(bytes, "assert");
    if (attributed) return emitter.tokens[held].kind == .string;

    if (emitter.tokens[word].is_punctuation(.comma)) {
        const lead = emit.word_before(emitter, held) orelse return false;
        return walk.eql(emitter.tokens[lead].text(emitter.source), "import");
    }

    if (!walk.eql(bytes, "type")) return false;

    const before = emitter.tokens[held].text(emitter.source);
    if (walk.eql(before, "export")) return true;
    return walk.eql(before, "import");
}

pub fn headed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (core.memo_flag(emitter, .headed, position)) |answer| return answer;

    const held = headed_scanned(emitter, position);

    core.memo_store_flag(emitter, .headed, position, held);

    return held;
}

pub fn header_closes(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[close].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    return headed(emitter, open);
}

pub fn headed_block(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const commented = emitter.tokens[position].kind == .comment;
    const head = if (commented) line.coding(emitter, position) orelse return false else position;
    const token = emitter.tokens[head];
    return token.kind == .block_start or token.is_punctuation(.semicolon);
}

fn headed_scanned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const root: edge.Statement = .{ .headed = .{ .position = position } };
    const answer = edge.statement_evaluated(emitter, &root);
    return answer.verdict;
}

pub fn headed_step(
    emitter: *const Emitter,
    frame: *edge.Headed,
    answer: ?edge.StatementAnswer,
) edge.StatementStep {
    assert(frame.position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    if (answer) |held| assert(held == .verdict);

    if (answer) |member| return .{ .done = .{ .verdict = !member.verdict } };

    const missed: edge.StatementStep = .{ .done = .{ .verdict = false } };
    if (!emitter.policy.header_parens) return missed;

    const word = emit.word_before(emitter, frame.position) orelse return missed;
    const held = line.loop_awaited(emitter, word) orelse word;
    if (!line.header_word(emitter, held)) return missed;
    return .{ .call = edge.statement_member_frame(emitter, held) };
}

pub fn gap_unsettled(emitter: *const Emitter, position: u32, opens: bool) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!unsourced(emitter)) return false;

    const previous = emitter.previous orelse return false;
    if (previous + 1 != position) return false;
    if (jsx.jsxing(emitter, previous)) return false;
    if (jsx.jsxing(emitter, position)) return false;

    const gap = emitter.source[emitter.tokens[previous].end()..emitter.tokens[position].offset];

    if (opens) {
        if (emitter.tokens[previous].kind == .comment) return false;
        if (emitter.tokens[position].kind == .comment) return false;
        return gap.len == 0;
    }

    if (gap.len == 0) return false;
    return std.mem.findNone(u8, gap, " \t") == null;
}

pub fn spaced(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.previous) |held| {
        if (emptied(emitter, .{ .position = position, .previous = held }) == false) return false;
        if (optional_marked(emitter, .{ .position = position, .previous = held })) return false;
        if (header_followed(emitter, .{ .position = position, .previous = held })) return true;
        if (suffixed(emitter, .{ .position = position, .previous = held })) return false;
        if (worded_apart(emitter, .{ .position = position, .previous = held })) return true;

        if (link_commented(emitter, .{ .position = position, .previous = held })) return true;

        if (signature_spaced(emitter, .{ .position = position, .previous = held })) |spaces| {
            return spaces;
        }
    }

    const decision = decided(emitter, position);
    const joinable = !decision and !emitter.glued;

    if (joinable) {
        if (joins(emitter, position)) return true;
    }

    return decision;
}

fn optional_marked(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    if (!walk.eql(emitter.tokens[step.position].text(emitter.source), "?")) return false;

    const held = emitter.tokens[step.previous];

    const named = switch (held.kind) {
        .identifier, .keyword, .number, .string => true,
        else => held.is_punctuation(.bracket_close) or
            held.is_punctuation(.paren_close) or
            mapped_sign(emitter, step.previous),
    };

    if (!named) return false;
    return tern.optional(emitter, step.position);
}

fn mapped_sign(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!unsourced(emitter)) return false;

    const text = emitter.tokens[position].text(emitter.source);
    const signed = walk.eql(text, "+") or walk.eql(text, "-");

    if (!signed) return false;

    const before = emit.back_of(emitter, position) orelse return false;
    if (!emitter.tokens[before].is_punctuation(.bracket_close)) return false;

    const after = emit.ahead_of(emitter, position) orelse return false;
    return walk.eql(emitter.tokens[after].text(emitter.source), "?");
}

fn joins(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const previous = emitter.previous orelse return false;

    assert(previous < position);

    if (emit.roled(emitter, previous, brace.role_jsx_hole)) return false;
    if (emit.roled(emitter, position, brace.role_jsx_hole)) return false;
    if (tmpl.template_closes(emitter, position)) return false;

    const token = emitter.tokens[position];

    if (emitter.policy.chain_simples) {
        if (token.is_punctuation(.colon)) return false;
    }

    const step: core.Step = .{ .position = position, .previous = previous };

    if (token.is_punctuation(.comma)) return false;
    if (token.is_punctuation(.semicolon)) return false;
    if (emptied_pair(emitter, step)) return false;

    if (join.angle_tight(emitter, step)) return false;
    if (angle_parenthesized(emitter, step)) return false;

    const held = emitter.tokens[previous];

    if (emitter.policy.chain_simples) {
        if (token.closes_a_group()) return false;
        if (held.opens_a_group()) return false;
    }

    if (joins_hugged(emitter, step)) return false;
    if (joins_jsx_call(emitter, step)) return false;

    if (join.joined_dot(emitter, step)) return false;

    if (emitter.policy.chain_simples) {
        if (emit.is_dot(emitter, position)) return false;
    }

    if (join.called_gap(emitter, step)) return false;

    if (walk.is_open(token.kind)) {
        const text = held.text(emitter.source);
        if (walk.eql(text, "...")) return false;
        if (walk.eql(text, "?.")) return false;
    }

    if (bang_called(emitter, step)) return false;

    if (!walk.punctuated(held.kind)) return false;
    if (!walk.punctuated(token.kind)) return false;
    if (held.end() == token.offset) return false;
    return !unsourced(emitter) or joins_merged(emitter, step);
}

fn joins_merged(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const held = emitter.tokens[step.previous].text(emitter.source);
    const text = emitter.tokens[step.position].text(emitter.source);

    assert(held.len > 0);
    assert(text.len > 0);

    return switch (text[0]) {
        '+', '-', '/' => |byte| held[held.len - 1] == byte,
        else => false,
    };
}

fn joins_jsx_call(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const token = emitter.tokens[step.position];
    const opens_call = token.is_punctuation(.bracket_open) or token.is_punctuation(.paren_open);
    if (!opens_call) return false;
    return jsx.jsxing(emitter, step.previous);
}

fn bang_called(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const token = emitter.tokens[step.position];
    const opening = token.is_punctuation(.paren_open) or token.is_punctuation(.bracket_open);
    if (!opening) return false;
    if (step.previous == 0) return false;
    return bang_glued(emitter, .{ .position = step.previous, .previous = step.previous - 1 });
}

fn emptied_pair(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const held = emitter.tokens[step.previous];
    const opened = held.is_punctuation(.paren_open) or held.is_punctuation(.bracket_open);
    if (!opened) return false;
    return emitter.brackets.close_of(step.previous) == step.position;
}

fn joins_hugged(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const settled = emitter.policy.brace_parts or
        list.spreads(emitter) or call.tested_joined(emitter, step.position);

    if (settled) {
        const held = emitter.tokens[step.previous].kind;
        const kind = emitter.tokens[step.position].kind;
        const edged = walk.is_close(kind) or walk.is_open(held);
        if (edged) return true;
    }

    return false;
}

fn angle_parenthesized(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.tokens[step.position].is_punctuation(.paren_open)) return false;

    const bytes = emitter.tokens[step.previous].text(emitter.source);
    if (!std.mem.endsWith(u8, bytes, ">")) return false;

    const angles_previous = emitter.brackets.angles_at(step.previous);
    const angles_position = emitter.brackets.angles_at(step.position);
    if (angles_previous <= angles_position) return false;
    if (emit.roled(emitter, step.previous, brace.role_spaced)) return false;
    return !implementation_listed(emitter, step.previous);
}

fn implementation_listed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = tern.angle_opening(emitter, close) orelse return false;

    assert(open < close);

    const held = emit.back_of(emitter, open) orelse return false;
    return walk.eql(emitter.tokens[held].text(emitter.source), "impl");
}

fn asserted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const bang_position = walk.eql(emitter.tokens[step.position].text(emitter.source), "!");

    if (!bang_position) {
        const bang_previous = walk.eql(emitter.tokens[step.previous].text(emitter.source), "!");
        if (!bang_previous) return false;
    }

    const bang = if (bang_position) step.position else step.previous;
    const before = emit.back_of(emitter, bang) orelse return false;
    if (emitter.tokens[before].kind != .identifier) return false;

    const after = emit.ahead_of(emitter, bang) orelse return false;
    return emitter.tokens[after].is_punctuation(.colon);
}

fn roled_pair(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emit.roled(emitter, step.position, brace.role_tight)) return false;
    if (emit.roled(emitter, step.previous, brace.role_tight)) return false;

    const spaced_position = emit.roled(emitter, step.position, brace.role_spaced);
    const spaced_previous = emit.roled(emitter, step.previous, brace.role_spaced);
    const spaced_either = spaced_position or spaced_previous;
    const spaced_both = spaced_position and spaced_previous;

    if (!spaced_either) return null;

    if (spaced_both) {
        const touching =
            emitter.tokens[step.previous].end() == emitter.tokens[step.position].offset;
        if (touching) return false;
    }

    return true;
}

fn marked(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (tern.ternaried(emitter, step)) return true;
    return null;
}

fn header_followed(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!unsourced(emitter)) return false;
    if (emitter.tokens[step.position].is_punctuation(.semicolon)) return false;

    const commented = emitter.tokens[step.previous].kind == .comment;

    const close = if (commented)
        emit.back_of(emitter, step.previous) orelse return false
    else
        step.previous;

    return clause.header_closed(emitter, close);
}

fn worded_apart(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!unsourced(emitter)) return false;
    if (jsx.jsxing(emitter, step.previous)) return false;
    if (jsx_apart(emitter, step)) return true;
    if (jsx.jsxing(emitter, step.position)) return false;
    if (emitter.tokens[step.previous].kind == .string) return false;
    if (emitter.tokens[step.position].kind == .string) return false;
    if (walk.substituting(emitter.source, emitter.tokens[step.position])) return false;

    const held = emitter.tokens[step.previous].text(emitter.source);
    const text = emitter.tokens[step.position].text(emitter.source);

    if (held.len == 0) return false;
    if (text.len == 0) return false;
    if (!word_byte(held[held.len - 1])) return word_follows(emitter, step);
    if (word_byte(text[0])) return true;
    if (emit.roled(emitter, step.position, brace.role_spaced)) return false;
    if (member_named(emitter, step.previous)) return false;
    if (walk.eql(text, "*")) return !comment.star_word(emitter, step.position);
    if (walk.eql(text, "<")) return angle_apart(emitter, step);
    if (!line.word_is(emitter, step.position, prefix_marks)) return false;
    return !asserted(emitter, step);
}

fn member_named(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (position == 0) return false;
    return emit.is_dot(emitter, position - 1);
}

fn jsx_apart(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const grouped = emitter.tokens[step.position].is_punctuation(.paren_open);
    const head = if (grouped) step.position + 1 else step.position;

    if (head >= emitter.count) return false;
    const elemental = emit.roled(emitter, head, brace.role_jsx) or
        jsx.jsxing(emitter, head);

    if (!elemental) return false;
    if (line.word_is(emitter, step.previous, angle_words)) return true;
    if (line.word_is(emitter, step.previous, &.{ "extends", "new" })) return true;
    if (grouped) return false;
    return emitter.tokens[step.previous].is_punctuation(.colon);
}

fn word_follows(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!word_byte(emitter.tokens[step.position].text(emitter.source)[0])) return false;
    if (line.nonnull_ended(emitter, step.previous)) return true;
    if (line.update_ended(emitter, step.previous)) return true;

    const held = emitter.tokens[step.previous].text(emitter.source);
    if (!list.closes_angle(held)) return false;

    const open = tern.angle_opening(emitter, step.previous) orelse return false;
    const before = emit.back_of(emitter, open) orelse return false;
    return emitter.tokens[before].kind == .identifier or
        walk.eql(emitter.tokens[before].text(emitter.source), "class");
}

fn word_byte(byte: u8) bool {
    return switch (byte) {
        '#', '$', '_', '0'...'9', 'A'...'Z', 'a'...'z', 0x80...0xff => true,
        else => false,
    };
}

fn angle_apart(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (line.word_is(emitter, step.previous, angle_words)) {
        return emitter.tokens[step.previous].kind == .keyword;
    }

    if (!line.word_is(emitter, step.previous, &.{"async"})) return false;

    const angle = join.angle_close(emitter, step.position) orelse return false;
    const open = emit.ahead_of(emitter, angle) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;
    if (walk.eql(emitter.tokens[after].text(emitter.source), "=>")) return true;
    if (!emitter.tokens[after].is_punctuation(.colon)) return false;
    return !emit.roled(emitter, after, brace.role_spaced);
}

fn suffix_opened(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    const text = token.text(emitter.source);

    if (token.is_punctuation(.bracket_open)) return true;
    if (token.is_punctuation(.paren_open)) return true;
    if (token.kind == .string) return std.mem.startsWith(u8, text, "`");
    if (walk.eql(text, "<")) return !emit.roled(emitter, position, brace.role_spaced);
    if (walk.eql(text, "++")) return true;
    if (walk.eql(text, "--")) return true;
    return emit.is_dot(emitter, position);
}

fn suffixed(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!unsourced(emitter)) return false;
    if (line.nonnull_ended(emitter, step.position)) return true;
    if (line.update_ended(emitter, step.position)) return true;
    if (mapped_sign(emitter, step.position)) return true;
    if (!suffix_opened(emitter, step.position)) return false;
    if (line.nonnull_ended(emitter, step.previous)) return true;

    const token = emitter.tokens[step.position];
    const held = emitter.tokens[step.previous];
    const angled = walk.eql(token.text(emitter.source), "<");
    const indexed = token.is_punctuation(.bracket_open);
    const templated = token.kind == .string;

    if (list.closes_angle(held.text(emitter.source))) {
        if (indexed == templated) return false;
        return emitter.brackets.angles_at(step.previous) > 0;
    }

    if (walk.eql(held.text(emitter.source), "?")) {
        if (indexed) return false;
        if (templated) return false;
        return tern.optional(emitter, step.previous);
    }

    if (indexed == angled) return false;

    if (angled) {
        if (member_named(emitter, step.previous)) return true;
    }

    if (!walk.is_close(held.kind)) return false;
    if (clause.header_closed(emitter, step.previous)) return false;
    return !unite.decorator_closes(emitter, step.previous);
}

fn bang_glued(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.policy.source_gaps) return false;

    const held = emitter.tokens[step.position];
    if (!walk.eql(held.text(emitter.source), "!")) return false;

    if (emitter.tokens[step.previous].end() != held.offset) return false;
    return emit.operand_at(emitter, step.previous);
}

fn dotted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const held = emitter.tokens[step.previous];

    if (held.kind == .number) {
        return held.end() < emitter.tokens[step.position].offset;
    }

    if (held.kind == .block_end) return false;

    if (emitter.policy.hug_lasts) {
        if (held.kind == .keyword) return false;
    }

    if (step.previous > 0) {
        if (bang_glued(
            emitter,
            .{ .position = step.previous, .previous = step.previous - 1 },
        )) return false;
    }

    if (emit.operand_at(emitter, step.previous)) return false;
    if (closes_a_value(emitter, step.previous)) return false;
    if (emit.is_dot(emitter, step.previous)) return false;
    return true;
}

fn opens_inside(
    kinds: struct { held: Token.Kind, kind: Token.Kind },
    frame: *const core.Frame,
) bool {
    assert(walk.is_open(kinds.held));
    if (frame.inside) assert(frame.kind == .block_start);

    if (kinds.held != .block_start) return false;
    if (!frame.inside) return false;
    return kinds.kind != .block_end;
}

fn kept(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const blocked = comment.blocked(emitter, step.position) or
        comment.blocked(emitter, step.previous);

    if (blocked) {
        if (space.marked_noted(emitter, step)) return false;

        if (emitter.policy.comment_spaces) {
            return comment.commented_space(emitter, step);
        }

        const kind = emitter.tokens[step.position].kind;
        if (walk.is_close(kind)) return false;
        return emitter.tokens[step.previous].end() < emitter.tokens[step.position].offset;
    }

    return kept_tight(emitter, step);
}

fn kept_tight(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const token = emitter.tokens[step.position];
    const held = emitter.tokens[step.previous];

    if (walk.is_open(held.kind)) {
        if (token.kind == .comment) {
            if (call.flat_paren(emitter, step.previous)) return false;
            return true;
        }
    }

    if (step.previous > 0) {
        const before = emitter.tokens[step.previous - 1];

        const hashed = walk.eql(held.text(emitter.source), "#") and
            before.kind == .identifier and before.end() == held.offset;

        if (hashed) return held.end() < token.offset;
    }

    return null;
}

fn decided(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const previous = emitter.previous orelse return false;

    assert(previous < position);

    if (jsx.holed(emitter, previous)) return false;
    if (jsx.holed(emitter, position)) return false;
    if (emit.roled(emitter, previous, brace.role_jsx_hole)) return false;
    if (emit.roled(emitter, position, brace.role_jsx_hole)) return false;
    if (items.item_spaced_at(emitter, position)) return true;
    if (bang_glued(emitter, .{ .position = position, .previous = previous })) return false;

    if (emitter.policy.hole_spaces) {
        const commas = emitter.tokens[position].is_punctuation(.comma) and
            emitter.tokens[previous].is_punctuation(.comma);

        if (commas) return true;
    }

    if (emit.is_dot(emitter, position)) {
        if (emit.roled(emitter, previous, brace.role_jsx_tag)) return false;
    }

    if (emitter.tokens[position].is_punctuation(.bracket_open)) {
        if (jsx.jsxing(emitter, previous)) return false;
    }

    if (clause.header_bodied_gap(
        emitter,
        .{ .position = position, .previous = previous },
    )) return true;
    if (decided_early(emitter, .{ .position = position, .previous = previous })) |held| return held;
    if (asserted(emitter, .{ .position = position, .previous = previous })) return false;
    if (angle_parenthesized(emitter, .{ .position = position, .previous = previous })) return false;
    if (walk.eql(emitter.tokens[previous].text(emitter.source), "...")) return false;
    if (emitter.suppress_space) {
        return false;
    }
    if (roled_pair(emitter, .{ .position = position, .previous = previous })) |held| return held;
    return decided_kind(emitter, .{ .position = position, .previous = previous });
}

fn decided_kind(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const held = emitter.tokens[step.previous].kind;
    const kind = emitter.tokens[step.position].kind;
    const frame = line.frame(emitter);
    if (walk.is_open(held)) return opens_inside(.{ .held = held, .kind = kind }, &frame);
    if (bang_called(emitter, step)) return false;

    const membered = line.word_is(emitter, step.position, emitter.policy.member_words) or
        line.word_is(emitter, step.previous, emitter.policy.member_words);

    if (membered) return false;
    if (space.worded(emitter, step)) |found| return found;
    if (marked(emitter, step)) |found| return found;
    if (emit.is_dot(emitter, step.position)) return dotted(emitter, step);
    if (decided_semicolon(emitter, step, &frame)) |found| return found;

    const listed = kind.eql(.{ .punctuation = .comma }) or
        kind.eql(.{ .punctuation = .semicolon }) or
        kind.eql(.{ .punctuation = .colon });

    if (listed) return false;

    if (emit.is_dot(emitter, step.previous)) {
        if (!emit.spaced_dot(
            emitter,
            .{ .position = step.position, .prior = step.previous },
        )) return false;
    }

    if (braced(emitter, step, &frame)) |found| return found;

    const opening = kind.eql(.{ .punctuation = .bracket_open }) or
        kind.eql(.{ .punctuation = .paren_open });

    if (opening) {
        return bracketed(emitter, step);
    }

    if (emitter.policy.chain_simples) {
        if (walk.is_close(kind)) {
            if (kind != .block_end) return false;
        }
    }

    return true;
}

fn angle_assigned(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.chain_simples) return false;
    if (!walk.eql(emitter.tokens[step.previous].text(emitter.source), ">")) return false;
    return walk.eql(emitter.tokens[step.position].text(emitter.source), "=");
}

fn decided_early(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (tmpl.template_glued(emitter, step)) return false;

    if (emit.back_of(emitter, step.position)) |held| {
        if (held != step.previous) {
            if (join.angle_comma_dropped(emitter, held)) return false;
        }
    }

    if (comment.nestled(emitter, step)) return false;
    if (comment.generator_star(emitter, step.previous)) return false;
    if (angle_assigned(emitter, step)) return true;

    if (emitter.tokens[step.previous].is_punctuation(.semicolon)) {
        const frame = line.frame(emitter);

        if (frame.kind.eql(.{ .punctuation = .paren_open })) {
            if (comment.header_clauses(emitter, frame.open)) return true;
        }
    }

    if (comment.star_word(emitter, step.position)) return false;
    if (comment.star_word(emitter, step.previous)) return true;
    if (comment.module_star(emitter, step)) return true;

    if (sourced(emitter, step)) |found| return found;
    return kept(emitter, step);
}

fn decided_semicolon(emitter: *const Emitter, step: core.Step, frame: *const core.Frame) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const held = emitter.tokens[step.previous].kind;

    if (!emitter.tokens[step.position].is_punctuation(.semicolon)) return null;

    if (held == .keyword) {
        if (emitter.policy.empty_semis) return false;

        return emitter.tokens[step.previous].end() < emitter.tokens[step.position].offset;
    }

    if (!held.eql(.{ .punctuation = .semicolon })) return null;

    const parenthesized = frame.kind.eql(.{ .punctuation = .paren_open });

    if (parenthesized) {
        if (comment.header_clauses(emitter, frame.open)) return true;
    }

    return !parenthesized;
}

fn sourced(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const token = emitter.tokens[step.position];
    const held = emitter.tokens[step.previous];

    if (emitter.policy.brace_leads) {
        if (token.kind == .block_start) return true;
    }

    if (emitter.policy.chain_simples) {
        if (walk.eql(held.text(emitter.source), "?.")) return false;
    }

    if (space.paired(emitter, step)) |found| return found;

    if (emitter.policy.units) {
        const unit = token.kind != .comment and
            !token.is_punctuation(.bang) and
            !line.word_is(emitter, step.position, emitter.policy.spaced_words) and
            held.kind == .number and
            held.end() == token.offset;

        if (unit) return false;
    }

    if (token.kind == .comment) {
        if (walk.eql(held.text(emitter.source), ">")) {
            if (wrap.cast_open(emitter, step.previous) != null) return false;
        }

        if (emitter.policy.chain_simples) {
            if (walk.eql(held.text(emitter.source), "...")) return false;

            if (emit.is_dot(emitter, step.previous)) {
                if (std.mem.startsWith(u8, token.text(emitter.source), "/*")) return false;
            }
        }
    }

    if (token.is_punctuation(.bracket_open)) {
        if (comment_indexed(emitter, step.previous)) return false;
    }

    if (sourced_bracket(emitter, step)) return false;

    if (sourced_angle(emitter, step)) return false;
    if (!emitter.policy.source_gaps) return null;
    return sourced_spaced(emitter, step);
}

pub fn signature_abutted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const spaces = signature_spaced(emitter, step) orelse return false;
    return !spaces;
}

fn signature_spaced(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (emitter.tokens[step.position].is_punctuation(.paren_open)) {
        return if (emit.roled(emitter, step.position, brace.role_tight)) false else null;
    }

    if (walk.eql(emitter.tokens[step.position].text(emitter.source), "<")) {
        return if (emit.roled(emitter, step.position, brace.role_tight)) true else null;
    }

    if (emitter.tokens[step.position].kind != .comment) return null;
    if (!walk.eql(emitter.tokens[step.previous].text(emitter.source), ">")) return null;

    const next = emit.ahead_of(emitter, step.position) orelse return null;
    if (!emitter.tokens[next].is_punctuation(.paren_open)) return null;
    if (!emit.roled(emitter, next, brace.role_tight)) return null;
    return emit.mark_of(emitter, next) & brace.mark_flush == 0;
}

fn sourced_spaced(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.previous < step.position);
    assert(emitter.policy.source_gaps);

    const kind = emitter.tokens[step.position].kind;
    if (kind == .comment) {
        if (call.flat_paren(emitter, step.previous)) return false;
        return true;
    }

    if (emitter.tokens[step.previous].kind == .comment) {
        if (walk.is_close(kind)) return false;
        if (kind.eql(.{ .punctuation = .comma })) return false;
        return !kind.eql(.{ .punctuation = .semicolon });
    }

    return gapped(emitter, step);
}

fn gapped(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.previous < step.position);
    assert(emitter.policy.source_gaps);

    const held = emitter.tokens[step.previous].kind;
    const kind = emitter.tokens[step.position].kind;
    if (kind == .block_start) return null;
    if (kind == .block_end) return null;
    if (held == .block_start) return null;
    if (held == .block_end) return null;
    if (walk.is_open(held)) return false;
    if (walk.is_close(kind)) return false;
    if (verbatim(
        emitter,
    )) return emitter.tokens[step.previous].end() < emitter.tokens[step.position].offset;
    if (kind.eql(.{ .punctuation = .bang })) return !cdo_bang(emitter, step);
    if (held.eql(.{ .punctuation = .bang })) return false;

    const worded = line.word_is(emitter, step.position, emitter.policy.spaced_words) or
        line.word_is(emitter, step.previous, emitter.policy.spaced_words);

    if (worded) {
        if (!verbatim(emitter)) return true;
    }

    return gapped_punctuated(emitter, step);
}

fn cdo_bang(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(emitter.tokens[step.position].is_punctuation(.bang));

    const held = emitter.tokens[step.previous];
    if (!held.is_punctuation(.less)) return false;
    if (held.end() != emitter.tokens[step.position].offset) return false;
    if (step.position + 1 >= emitter.count) return false;

    const next = emitter.tokens[step.position + 1];
    if (emitter.tokens[step.position].end() != next.offset) return false;
    return walk.eql(next.text(emitter.source), "--");
}

fn gapped_punctuated(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(emitter.policy.source_gaps);

    const held = emitter.tokens[step.previous].kind;
    const kind = emitter.tokens[step.position].kind;
    const gap = emitter.tokens[step.previous].end() < emitter.tokens[step.position].offset;

    if (held.eql(.{ .punctuation = .colon })) {
        if (declares(emitter, step.previous)) return true;
        if (queries(emitter, step.previous)) return true;
        return gap;
    }

    if (kind.eql(.{ .punctuation = .comma })) return false;
    if (kind.eql(.{ .punctuation = .semicolon })) return false;
    if (held.eql(.{ .punctuation = .comma })) return true;
    if (held.eql(.{ .punctuation = .semicolon })) return true;

    if (kind.eql(.{ .punctuation = .colon })) {
        if (declares(emitter, step.position)) return false;
        if (queries(emitter, step.position)) return false;
        return gap;
    }

    if (attribute_tight(emitter, step)) return false;
    if (range_spaced(emitter, step, gap)) |found| return found;
    return gap;
}

fn attribute_tight(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(emitter.policy.source_gaps);

    if (emitter.depth == 0) return false;
    if (!line.frame(emitter).kind.eql(.{ .punctuation = .bracket_open })) return false;
    return attribute_operator(emitter, step.position) or
        attribute_operator(emitter, step.previous);
}

fn attribute_operator(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (token.is_punctuation(.assign)) return true;
    if (!token.is_punctuation(.other)) return false;

    const text = token.text(emitter.source);
    if (text.len != 2) return false;
    if (text[1] != '=') return false;

    return switch (text[0]) {
        '$', '*', '^', '|', '~' => true,
        else => false,
    };
}

fn range_spaced(emitter: *const Emitter, step: core.Step, gap: bool) ?bool {
    assert(step.previous < step.position);
    assert(emitter.policy.source_gaps);

    const held = emitter.tokens[step.previous].kind;
    const kind = emitter.tokens[step.position].kind;
    const compared = is_comparison(held) or is_comparison(kind);
    if (!compared) return null;
    if (!query_rule(emitter, step.position)) return null;
    if (!query_frame(emitter, step.position, false)) return null;

    const glued = (held.eql(.{ .punctuation = .less }) or
        held.eql(.{ .punctuation = .greater })) and
        kind.eql(.{ .punctuation = .assign });

    if (glued) {
        if (!gap) return false;
    }

    return true;
}

fn is_comparison(kind: Token.Kind) bool {
    const result = kind.eql(.{ .punctuation = .less }) or
        kind.eql(.{ .punctuation = .greater }) or
        kind.eql(.{ .punctuation = .assign });

    if (kind.eql(.{ .punctuation = .assign })) assert(result);
    if (kind == .identifier) assert(!result);

    return result;
}

fn verbatim(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.policy.verbatim_words.len == 0) return false;

    for (emitter.nest[0..emitter.depth]) |held| {
        assert(held.open < emitter.count);

        if (!held.kind.eql(.{ .punctuation = .paren_open })) continue;

        const word = emit.back_of(emitter, held.open) orelse continue;
        if (line.word_is(emitter, word, emitter.policy.verbatim_words)) return true;
    }

    return false;
}

fn queries(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    if (!query_rule(emitter, colon)) return false;
    return query_frame(emitter, colon, true);
}

fn query_rule(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.policy.source_gaps);

    for ([_][]const u8{ "container", "import", "media", "supports" }) |name| {
        if (at_rule_is(emitter, position, name)) return true;
    }

    return false;
}

fn query_frame(emitter: *const Emitter, position: u32, allow_conditions: bool) bool {
    assert(position < emitter.count);
    assert(emitter.policy.source_gaps);

    if (emitter.depth == 0) return false;

    const open = line.frame(emitter).open;
    if (!line.frame(emitter).kind.eql(.{ .punctuation = .paren_open })) return false;

    assert(open < position);

    if (emit.word_before(emitter, open)) |before| {
        const word = emitter.tokens[before];
        const commented = std.mem.startsWith(u8, word.text(emitter.source), "/*");
        const named = word.kind == .identifier and !commented;

        if (named) {
            if (word.end() >= emitter.tokens[open].offset) {
                if (!attached_query_word(emitter, before, allow_conditions)) return false;
            }
        }
    }

    return at_rule(emitter, position);
}

fn attached_query_word(emitter: *const Emitter, before: u32, allow_conditions: bool) bool {
    assert(before < emitter.count);
    assert(emitter.policy.source_gaps);

    if (allow_conditions) {
        const text = emitter.tokens[before].text(emitter.source);
        if (std.ascii.eqlIgnoreCase(text, "supports")) return true;
        if (std.ascii.eqlIgnoreCase(text, "style")) return true;
    }

    const preceding = emit.word_before(emitter, before) orelse return false;
    return line.word_is(emitter, preceding, &.{"@"});
}

fn at_rule_is(emitter: *const Emitter, position: u32, name: []const u8) bool {
    assert(position < emitter.count);
    assert(name.len > 0);

    if (!at_rule(emitter, position)) return false;

    const first = emitter.memos.rule.at_first;

    assert(first < position);

    if (first + 1 >= emitter.count) return false;
    return std.ascii.eqlIgnoreCase(emitter.tokens[first + 1].text(emitter.source), name);
}

fn rule_boundary(kind: Token.Kind) bool {
    const result = kind == .block_end or
        kind == .block_start or
        kind.eql(.{ .punctuation = .semicolon });

    if (kind == .block_start) assert(result);
    if (kind == .identifier) assert(!result);

    return result;
}

fn rule_stop_scanned(emitter: *const Emitter, position: u32) RuleFound {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = position + 1;

    while (scan < emitter.count) : (scan += 1) {
        switch (emitter.tokens[scan].kind) {
            .punctuation => |punctuation| switch (punctuation) {
                .bracket_open, .paren_open => depth += 1,
                .bracket_close, .paren_close => {
                    if (depth == 0) return .{ .end = scan, .kind = .close };

                    depth -= 1;
                },
                .semicolon => if (depth == 0) return .{ .end = scan, .kind = .semicolon },
                else => {},
            },
            .block_start => if (depth == 0) return .{ .end = scan, .kind = .block_start },
            .block_end => if (depth == 0) return .{ .end = scan, .kind = .block_end },
            else => {},
        }
    }

    return .{ .end = emitter.count, .kind = .eof };
}

fn rule_span_advance(emitter: *const Emitter, held: *core.RuleSpan, position: u32) bool {
    assert(held.cursor <= position);
    assert(position < held.end);

    var depth: u32 = 0;
    var zero_last = held.cursor;
    var scan = held.cursor + 1;

    while (scan <= position) : (scan += 1) {
        switch (emitter.tokens[scan].kind) {
            .punctuation => |punctuation| switch (punctuation) {
                .bracket_open, .paren_open => depth += 1,
                .bracket_close, .paren_close => {
                    assert(depth > 0);

                    depth -= 1;
                },
                else => {},
            },
            else => {},
        }

        if (depth == 0) zero_last = scan;
    }

    held.cursor = zero_last;

    return depth == 0;
}

fn rule_stop(emitter: *const Emitter, position: u32) core.RuleStop {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const cache = &emitter.memos.rule;

    for (0..core.rule_span_depth_max + 1) |_| {
        if (cache.depth == 0) break;

        const top = &cache.spans[cache.depth - 1];

        if (position >= top.end) {
            cache.depth -= 1;

            continue;
        }

        if (position < top.cursor) return rule_stop_scanned(emitter, position).kind;
        if (rule_span_advance(emitter, top, position)) return top.kind;

        break;
    }

    const found = rule_stop_scanned(emitter, position);

    if (cache.depth < core.rule_span_depth_max) {
        cache.spans[cache.depth] = .{
            .cursor = position,
            .end = found.end,
            .kind = found.kind,
        };
        cache.depth += 1;
    }

    return found.kind;
}

fn valued(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    return switch (rule_stop(emitter, colon)) {
        .block_end, .semicolon => true,
        .block_start, .close, .eof => false,
    };
}

fn declares(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    if (emitter.depth == 0) return false;
    if (colon < 2) return false;
    if (emitter.tokens[colon - 1].kind != .identifier) return false;

    var scan = colon - 1;

    while (scan > 0) : (scan -= 1) {
        if (!line.word_is(emitter, scan - 1, emitter.policy.prefix_words)) break;
    }

    const word = emit.word_before(emitter, scan) orelse return false;
    const before = coded_at(emitter, word) orelse return false;
    const kind = emitter.tokens[before].kind;

    assert(before < colon);

    if (!rule_boundary(kind)) return false;

    return valued(emitter, colon);
}

fn parted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(emitter.policy.brace_parts);

    const token = emitter.tokens[step.position].kind;
    const before = emitter.tokens[step.previous].kind;

    if (token == .block_end) return true;
    if (before == .block_start) return true;

    if (token == .comment) {
        const from = emitter.tokens[step.previous].end();
        const to = emitter.tokens[step.position].offset;
        if (body.parted_by(emitter, .{ .from = from, .to = to }) == 0) return false;
    }

    if (before == .comment) {
        if (token.eql(.{ .punctuation = .semicolon })) return false;

        if (cdc_at(emitter, step.position)) {
            const from = emitter.tokens[step.previous].end();
            const to = emitter.tokens[step.position].offset;
            if (body.parted_by(emitter, .{ .from = from, .to = to }) == 0) return false;
        }

        return !emitter.commented;
    }

    const html_ended = cdo_ended(emitter, step.previous) or cdc_ended(emitter, step.previous);

    if (html_ended) {
        const from = emitter.tokens[step.previous].end();
        const to = emitter.tokens[step.position].offset;
        if (body.parted_by(emitter, .{ .from = from, .to = to }) > 0) return true;
    }

    if (before == .block_end) return true;
    if (before.eql(.{ .punctuation = .semicolon })) return !verbatim(emitter);
    if (!before.eql(.{ .punctuation = .comma })) return false;
    return selects(emitter, step.previous);
}

fn cdc_at(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (position + 1 >= emitter.count) return false;

    const token = emitter.tokens[position];
    const next = emitter.tokens[position + 1];
    if (token.end() != next.offset) return false;
    if (!next.is_punctuation(.greater)) return false;
    return walk.eql(token.text(emitter.source), "--");
}

fn cdo_ended(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (position < 2) return false;

    const first = emitter.tokens[position - 2];
    const middle = emitter.tokens[position - 1];
    const token = emitter.tokens[position];
    if (!first.is_punctuation(.less)) return false;
    if (!middle.is_punctuation(.bang)) return false;
    if (first.end() != middle.offset) return false;
    if (middle.end() != token.offset) return false;
    return walk.eql(token.text(emitter.source), "--");
}

fn cdc_ended(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (position == 0) return false;
    return cdc_at(emitter, position - 1);
}

pub fn edges(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.policy.brace_parts);

    if (emitter.tokens[position].kind == .block_end) return true;

    const held = emitter.previous orelse return false;

    assert(held < position);

    return emitter.tokens[held].kind == .block_start;
}

fn selects(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].is_punctuation(.comma));

    if (rule_stop(emitter, position) != .block_start) return false;

    return !at_rule(emitter, position);
}

fn at_rule(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(!rule_boundary(emitter.tokens[position].kind));

    const cache = &emitter.memos.rule;
    const cached = cache.at_valid and position >= cache.at_start and position < cache.at_end;

    if (cached) return cache.at_first < position and cache.at_is_at;

    var start = position;

    while (start > 0) : (start -= 1) {
        if (rule_boundary(emitter.tokens[start - 1].kind)) break;
    }

    var end = position;

    while (end < emitter.count) : (end += 1) {
        if (rule_boundary(emitter.tokens[end].kind)) break;
    }

    var first = end;
    var scan = start;

    while (scan < end) : (scan += 1) {
        const token = emitter.tokens[scan];
        if (token.kind == .newline) continue;
        if (token.kind == .comment) continue;
        if (token.length == 0) continue;

        first = scan;

        break;
    }

    const is_at = first < end and line.word_is(emitter, first, &.{"@"});

    cache.at_start = start;
    cache.at_end = end;
    cache.at_first = first;
    cache.at_is_at = is_at;
    cache.at_valid = true;

    return first < position and is_at;
}

fn sourced_bracket(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const token = emitter.tokens[step.position];
    const held = emitter.tokens[step.previous];

    if (!emitter.policy.chain_simples) return false;
    if (held.kind != .comment) return false;
    if (!std.mem.startsWith(u8, held.text(emitter.source), "/*")) return false;
    if (!token.is_punctuation(.bracket_open)) return false;
    if (held.end() != token.offset) return false;

    const before = emit.back_of(emitter, step.previous) orelse return false;
    if (!walk.ends_operand(emitter.tokens[before].kind)) return false;
    return !body.parts_at(emitter, .{ .position = step.previous, .previous = before });
}

fn sourced_angle(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const token = emitter.tokens[step.position];
    const held = emitter.tokens[step.previous];

    if (token.kind == .comment) {
        if (walk.eql(held.text(emitter.source), "<")) {
            if (emitter.brackets.angles_at(step.position) > 0) return true;
        }
    }

    if (held.kind != .comment) return false;
    if (!walk.eql(token.text(emitter.source), ">")) return false;
    return emitter.brackets.angles_at(step.previous) > 0;
}

fn braced(emitter: *const Emitter, step: core.Step, frame: *const core.Frame) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const kind = emitter.tokens[step.position].kind;

    if (kind == .block_end) {
        if (!frame.inside) return false;

        const held = emitter.tokens[step.previous].kind;
        return held != .block_start;
    }

    if (walk.is_close(kind)) return false;
    if (kind == .block_start) return !emit.hugged(
        emitter,
        .{ .position = step.position, .prior = step.previous },
    );
    return null;
}

pub fn closes_a_value(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.closed.open < emitter.count);

    if (!emitter.structured) return false;
    if (emitter.tokens[position].kind != .block_end) return false;
    if (emitter.closed.kind != .block_start) return false;
    return !emit.bodied(emitter, emitter.closed.open);
}

pub fn coded_at(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (emitter.tokens[position].kind != .comment) return position;

    const held = emitter.brackets.code_before(position) orelse return null;

    assert(held < position);
    assert(emitter.tokens[held].kind != .comment);

    return held;
}

fn bracketed(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const held = emitter.tokens[step.previous];

    if (std.mem.startsWith(u8, held.text(emitter.source), "@")) return false;

    if (emitter.tokens[step.position].is_punctuation(.bracket_open)) {
        if (unite.decorator_closes(emitter, step.previous)) return true;
    }

    if (emit.prefixed(
        emitter,
        step.previous,
    )) return held.end() < emitter.tokens[step.position].offset;
    return bracketed_keyword(emitter, step);
}

fn comment_indexed(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.comment_opens) return false;

    const held = emitter.tokens[previous];
    if (held.kind != .comment) return false;
    if (!std.mem.startsWith(u8, held.text(emitter.source), "/*")) return false;

    const before = emit.back_of(emitter, previous) orelse return false;
    if (emitter.tokens[before].kind == .comment) return false;
    if (body.parts_at(emitter, .{ .position = previous, .previous = before })) return false;
    return emit.operand_at(emitter, before);
}

fn bracketed_keyword(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const held = emitter.tokens[step.previous].kind;

    if (held == .keyword) {
        const hugs = !emitter.policy.keyword_gaps;

        if (hugs) {
            const touching =
                emitter.tokens[step.previous].end() == emitter.tokens[step.position].offset;
            if (touching) return false;
        }
    }

    if (held == .block_end) return false;

    if (emitter.policy.hug_lasts) {
        if (bracketed_accessor(emitter, step)) return true;
    }

    if (modifier_bracketed(emitter, step)) return true;
    if (headed_close(emitter, step.previous)) return true;
    if (emit.operand_at(emitter, step.previous)) return false;

    if (jsx.jsxing(emitter, step.previous)) {
        const text = emitter.tokens[step.previous].text(emitter.source);
        if (std.mem.endsWith(u8, text, ">")) return false;
    }

    return !space.void_arrayed(emitter, step);
}

fn bracketed_accessor(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(emitter.policy.hug_lasts);

    if (!accessor_word(emitter, step.previous)) return false;
    if (!emitter.tokens[step.position].is_punctuation(.bracket_open)) return false;

    const close = join.closing_of(emitter, step.position) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;

    return emitter.tokens[after].is_punctuation(.paren_open);
}

fn modifier_bracketed(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < step.position);
    assert(step.position < emitter.count);

    if (!emitter.tokens[step.position].is_punctuation(.bracket_open)) return false;

    const bytes = emitter.tokens[step.previous].text(emitter.source);
    if (!word_listed(&core.access_words, bytes)) return false;
    if (!word_listed(emitter.policy.parameter_words, bytes)) return false;

    const before = emit.back_of(emitter, step.previous) orelse return true;
    if (emit.is_dot(emitter, before)) return false;
    return !line.word_is(emitter, before, emitter.policy.member_words);
}

fn headed_close(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.tokens[previous].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(previous) orelse return false;
    return headed(emitter, open);
}

fn word_listed(words: []const []const u8, bytes: []const u8) bool {
    assert(words.len <= std.math.maxInt(u32));
    assert(bytes.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(word, bytes)) return true;
    }

    return false;
}

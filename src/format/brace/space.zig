const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../../syntax.zig").Token;
const body = @import("body.zig");
const brace = @import("../brace.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const line = @import("line.zig");
const list = @import("list.zig");
const walk = @import("../walk.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;

const member_modifiers: []const []const u8 = &.{
    "abstract",
    "declare",
    "override",
    "private",
    "protected",
    "public",
    "readonly",
    "static",
};

const angle_words: [15][]const u8 = .{
    "as",
    "asserts",
    "async",
    "await",
    "extends",
    "implements",
    "in",
    "infer",
    "is",
    "keyof",
    "new",
    "of",
    "satisfies",
    "typeof",
    "yield",
};

pub fn paired(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const gap = emitter.tokens[step.previous].end() < emitter.tokens[step.position].offset;

    if (emit.ellipsis(emitter, step.position)) return !emitter.starting and gap;

    const ranged = emit.ranges(emitter, step.previous) or emit.ranges(emitter, step.position);
    if (ranged) return paired_range(emitter, step, gap);

    if (step.previous == 0) return null;
    if (!emit.doubled(emitter, step.previous - 1)) return null;
    if (!emit.is_dot(emitter, step.previous)) return null;
    return gap;
}

fn paired_range(emitter: *const Emitter, step: core.Step, gap: bool) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const held = emitter.tokens[step.previous].kind;
    const kind = emitter.tokens[step.position].kind;
    const opening = walk.is_open(held) and paired_dotted(emitter, step.position);
    const closing = walk.is_close(kind) and paired_dotted(emitter, step.previous);

    if (opening) return false;
    if (closing) return false;
    return gap;
}

fn paired_dotted(emitter: *const Emitter, at: u32) bool {
    assert(at < emitter.count);

    const text = emitter.tokens[at].text(emitter.source);

    for (text) |byte| {
        if (byte != '.') return false;
    }

    assert(text.len == emitter.tokens[at].length);

    return true;
}

fn fields_closed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emitter.tokens[position].kind != .block_end) return false;

    const frame = line.frame(emitter);
    if (!frame.inside) return false;
    if (emitter.policy.chain_simples) return true;

    const held = emit.back_of(emitter, frame.open) orelse return false;

    assert(held < frame.open);

    return false;
}

pub fn void_arrayed(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emit.roled(emitter, step.previous, brace.role_type)) return false;
    if (!walk.eql(emitter.tokens[step.previous].text(emitter.source), "void")) return false;
    return emitter.tokens[step.position].is_punctuation(.bracket_open);
}

fn group_worded(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);

    if (!line.group_word(emitter, previous)) return false;

    const at = emit.back_of(emitter, previous) orelse return false;
    const token = emitter.tokens[at];
    const text = token.text(emitter.source);

    assert(at < previous);

    const operand = walk.ends_operand(token.kind) and !words_contain(member_modifiers, text);
    if (operand) return true;

    if (token.kind == .block_end) {
        if (!body.parts_at(emitter, .{ .position = previous, .previous = at })) return true;
    }

    if (!walk.eql(text, "!")) return false;

    const before = emit.back_of(emitter, at) orelse return false;
    return walk.ends_operand(emitter.tokens[before].kind);
}

pub fn worded(emitter: *const Emitter, step: core.Step) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const fused = emit.doubled(emitter, step.previous) and
        step.previous + 1 == step.position;

    if (fused) {
        if (!fields_closed(emitter, step.position)) return false;
    }

    if (step.previous > 0) {
        if (emit.doubled(emitter, step.previous - 1)) {
            const held = emitter.tokens[step.previous].kind;
            if (held.eql(.{ .punctuation = .colon })) return false;
        }
    }

    const gap = emitter.tokens[step.previous].end() < emitter.tokens[step.position].offset;
    return worded_tight(emitter, step, gap);
}

fn worded_tight(emitter: *const Emitter, step: core.Step, gap: bool) ?bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const held = emitter.tokens[step.previous].kind;
    const kind = emitter.tokens[step.position].kind;
    const held_text = emitter.tokens[step.previous].text(emitter.source);
    const text = emitter.tokens[step.position].text(emitter.source);
    const grouped = group_worded(emitter, step.previous);

    if (grouped) {
        const paren = kind.eql(.{ .punctuation = .paren_open });
        const bracketed = paren or kind.eql(.{ .punctuation = .bracket_open });
        if (bracketed) return true;
    }

    if (join.angle_tight(emitter, step)) return false;
    if (marked_tight(emitter, step)) return false;

    if (walk.eql(held_text, ">")) {
        if (wrap.cast_open(emitter, step.previous) != null) return false;
        if (kind == .block_start) return null;

        if (kind == .block_end) {
            if (emitter.policy.chain_simples) return null;
        }
    }

    const listed = held.eql(.{ .punctuation = .colon }) or held.eql(.{ .punctuation = .comma });
    const assigned = held.eql(.{ .punctuation = .assign });
    const parted = listed or assigned or walk.eql(held_text, "return");
    const angled = walk.eql(text, "<") or walk.eql(text, ">");
    const sourced = worded_sourced(emitter, step);
    const blocked = worded_block(held) or worded_block(kind);
    const braced = emitter.policy.brace_parts and blocked;
    const chained = emitter.policy.chain_simples and parted and !angled;

    if (!sourced) return null;
    if (gap) return null;
    if (braced) return null;
    if (chained) return null;
    return false;
}

fn marked_tight(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.decorators) return false;
    if (walk.eql(emitter.tokens[step.previous].text(emitter.source), "@")) return true;

    if (emit.is_dot(emitter, step.position)) return true;
    if (angle_edged(emitter, step)) return true;
    if (angle_opens(emitter, step.previous)) return true;

    const text = emitter.tokens[step.position].text(emitter.source);
    if (walk.eql(text, "<")) return angle_named(emitter, step);
    if (!walk.eql(text, "!")) return false;
    if (!walk.ends_operand(emitter.tokens[step.previous].kind)) return false;
    if (line.word_is(emitter, step.previous, &angle_words)) return false;

    const after = emit.ahead_of(emitter, step.position) orelse return true;
    const token = emitter.tokens[after];
    if (walk.is_close(token.kind)) return true;
    return line.word_is(emitter, after, &.{ ",", ".", ":", ";", "=", "?" });
}

pub fn marked_noted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!emitter.policy.decorators) return false;
    if (emitter.tokens[step.previous].kind != .comment) return false;

    const text = emitter.tokens[step.position].text(emitter.source);
    const angled = walk.eql(text, "<") and angle_opens(emitter, step.position);
    const banged = walk.eql(text, "!");
    const marks = angled or banged;
    if (!marks) return false;

    if (banged) {
        if (line.nonnull_ended(emitter, step.position)) return true;
    }

    const coded = join.coded_before(emitter, step.previous) orelse return false;
    if (emitter.tokens[coded].kind != .identifier) return false;
    return !line.word_is(emitter, coded, &angle_words);
}

fn angle_edged(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const depth_position = emitter.brackets.angles_at(step.position);
    const depth_previous = emitter.brackets.angles_at(step.previous);

    if (depth_position > 0) {
        if (list.closes_angle(emitter.tokens[step.position].text(emitter.source))) return true;
    }

    if (depth_previous == 0) return false;
    if (!list.closes_angle(emitter.tokens[step.previous].text(emitter.source))) return false;
    return emitter.tokens[step.position].is_punctuation(.paren_open);
}

fn angle_opens(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[position].text(emitter.source), "<")) return false;
    if (position + 1 >= emitter.count) return false;

    const depth = emitter.brackets.angles_at(position);
    return emitter.brackets.angles_at(position + 1) > depth;
}

fn angle_named(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!angle_opens(emitter, step.position)) return false;
    if (line.word_is(emitter, step.previous, &.{"class"})) return true;
    if (emitter.tokens[step.previous].kind != .identifier) return false;
    return !line.word_is(emitter, step.previous, &angle_words);
}

fn worded_block(kind: Token.Kind) bool {
    if (kind == .comment) return false;

    if (kind == .block_end) {
        assert(walk.is_close(kind));

        return true;
    }

    const result = kind == .block_start;

    if (result) assert(walk.is_open(kind));

    return result;
}

fn worded_sourced(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    const words = emitter.policy.tight_from_source;
    if (line.word_is(emitter, step.position, words)) return true;
    return line.word_is(emitter, step.previous, words);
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

const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../../syntax.zig").Token;
const bind = @import("bind.zig");
const bodied = @import("../text.zig").bodied;
const body = @import("body.zig");
const commenting = @import("comment.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const named_key = @import("../text.zig").named_key;
const numbered_key = @import("../text.zig").numbered_key;
const walk = @import("../walk.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;

const modifier_order: [9][]const u8 = .{
    "private",
    "protected",
    "public",
    "declare",
    "static",
    "abstract",
    "override",
    "readonly",
    "accessor",
};

const key_modifier_max: u32 = 4;

const key_modifiers: [9][]const u8 = .{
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

const method_modifiers: [4][]const u8 = .{ "*", "async", "get", "set" };

pub fn remodifying(emitter: *const Emitter, position: u32) ?Span {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.policy.type_words.len == 0) return null;
    if (remodifying_rank(emitter, position) == null) return null;

    var run: [modifier_order.len]u32 = @splat(0);
    const start = remodifying_start(emitter, position);
    const run_count = remodifying_run(emitter, start, &run) orelse return null;

    assert(run_count > 0);
    assert(run_count <= run.len);

    const named = remodifying_named(emitter, run[run_count - 1]);

    if (run_count < 2) return null;
    if (!named) return null;

    const slot = remodifying_slot(run[0..run_count], position) orelse return null;
    var sorted = run;

    std.sort.insertion(u32, sorted[0..run_count], emitter, remodifying_less);

    if (sorted[slot] == position) return null;

    const chosen = emitter.tokens[sorted[slot]];
    return .{ .offset = chosen.offset, .length = chosen.length };
}

fn remodifying_rank(emitter: *const Emitter, at: u32) ?u32 {
    assert(at < emitter.count);

    const text = emitter.tokens[at].text(emitter.source);

    for (modifier_order, 0..) |word, index| {
        if (walk.eql(word, text)) {
            assert(index < modifier_order.len);

            return @intCast(index);
        }
    }

    return null;
}

fn remodifying_key(emitter: *const Emitter, at: u32) u32 {
    assert(at < emitter.count);

    const rank = remodifying_rank(emitter, at) orelse return 0;

    assert(rank < modifier_order.len);

    return rank + 1;
}

fn remodifying_less(emitter: *const Emitter, left: u32, right: u32) bool {
    assert(left < emitter.count);
    assert(right < emitter.count);

    return remodifying_key(emitter, left) < remodifying_key(emitter, right);
}

fn remodifying_start(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    var start = position;

    for (0..modifier_order.len) |_| {
        const held = emit.back_of(emitter, start) orelse break;
        if (remodifying_rank(emitter, held) == null) break;

        assert(held < start);

        start = held;
    }

    assert(start <= position);

    return start;
}

fn remodifying_run(emitter: *const Emitter, start: u32, run: *[modifier_order.len]u32) ?u32 {
    assert(start < emitter.count);

    var filled: u32 = 0;
    var scan = start;

    while (filled < run.len) {
        if (emitter.tokens[scan].kind == .comment) return null;

        run[filled] = scan;
        filled += 1;

        const held = emit.ahead_of(emitter, scan) orelse return filled;
        if (remodifying_rank(emitter, held) == null) return filled;

        assert(held > scan);

        scan = held;
    }

    return null;
}

fn remodifying_named(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    const held = emit.ahead_of(emitter, scan) orelse return false;
    const kind = emitter.tokens[held].kind;

    assert(held > scan);

    if (kind == .identifier) return true;
    if (kind == .keyword) return true;
    if (kind == .string) return true;
    return kind.eql(.{ .punctuation = .bracket_open });
}

fn remodifying_slot(run: []const u32, position: u32) ?u32 {
    assert(run.len > 0);
    assert(run.len <= modifier_order.len);

    for (run, 0..) |held, index| {
        if (held == position) {
            assert(index < run.len);

            return @intCast(index);
        }
    }

    return null;
}

pub fn unquoting(emitter: *const Emitter, position: u32) ?Span {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.key_quotes) return null;

    const token = emitter.tokens[position];
    if (token.kind != .string) return null;

    const spelling = token.text(emitter.source);
    const held = bodied(spelling) orelse return null;
    if (!unquoting_named(emitter, held, position)) return null;
    if (unquoting_excluded(emitter, held)) return null;
    if (!unquoting_opens(emitter, position)) return null;
    if (!keyed(emitter, position)) return null;

    assert(token.length >= 2);

    return .{ .length = token.length - 2, .offset = token.offset + 1 };
}

fn unquoting_named(emitter: *const Emitter, held: []const u8, position: u32) bool {
    assert(held.len <= std.math.maxInt(u32));
    assert(position < emitter.count);

    if (named_key(held)) return true;
    if (!emitter.policy.key_numbers) return false;
    if (unquoting_attributed(emitter, position)) return false;
    return numbered_key(held);
}

fn unquoting_attributed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = bind.enclosing_open(emitter, position) orelse return false;
    if (emitter.tokens[open].kind != .block_start) return false;

    const before = commenting.back(emitter, open) orelse return false;
    const spelling = emitter.tokens[before].text(emitter.source);

    return walk.eql(spelling, "with") or walk.eql(spelling, "assert");
}

fn unquoting_excluded(emitter: *const Emitter, held: []const u8) bool {
    assert(held.len <= std.math.maxInt(u32));

    for (emitter.policy.key_words) |word| {
        if (walk.eql(word, held)) return true;
    }

    return false;
}

fn unquoting_opens(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    var lead = commenting.back(emitter, position);

    for (0..key_modifier_max) |_| {
        const held = lead orelse break;

        const modifies = unquoting_modifier(emitter, held) or
            method_modifier(emitter, held);

        if (!modifies) break;

        lead = commenting.back(emitter, held);
    }

    const held = lead orelse return false;
    return unquoting_boundary(emitter, held);
}

fn unquoting_modifier(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const spelling = emitter.tokens[position].text(emitter.source);

    for (key_modifiers) |word| {
        if (walk.eql(word, spelling)) return true;
    }

    return false;
}

fn method_modifier(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const spelling = emitter.tokens[position].text(emitter.source);

    for (method_modifiers) |word| {
        if (walk.eql(word, spelling)) return true;
    }

    return false;
}

fn unquoting_boundary(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    return switch (emitter.tokens[position].kind) {
        .block_end, .block_start => true,
        .punctuation => |punctuation| switch (punctuation) {
            .comma, .semicolon => true,
            else => false,
        },
        else => false,
    };
}

fn keyed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const next = emit.ahead_of(emitter, position) orelse return false;
    const kind = emitter.tokens[next].kind;
    if (kind.eql(.{ .punctuation = .colon })) return true;
    if (kind.eql(.{ .punctuation = .assign })) return true;
    if (keyed_calls(emitter, next)) return keyed_method(emitter, position);
    if (!walk.eql(emitter.tokens[next].text(emitter.source), "?")) return false;

    const after = emit.ahead_of(emitter, next) orelse return false;
    if (keyed_calls(emitter, after)) return keyed_method(emitter, position);
    return emitter.tokens[after].kind.eql(.{ .punctuation = .colon });
}

fn keyed_calls(emitter: *const Emitter, next: u32) bool {
    assert(next < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[next].is_punctuation(.paren_open)) return true;
    return walk.eql(emitter.tokens[next].text(emitter.source), "<");
}

fn keyed_method(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .string);

    if (!emitter.policy.key_quotes) return false;

    const open = bind.enclosing_open(emitter, position) orelse return false;
    if (emitter.tokens[open].kind != .block_start) return false;
    if (!body.bodied_brace(emitter, open)) return true;

    const word = body.declared_word(emitter, open) orelse return false;
    const spelling = emitter.tokens[word].text(emitter.source);
    return walk.eql(spelling, "class") or walk.eql(spelling, "interface");
}

pub fn cast_ended_at(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!emitter.tokens[position].is_punctuation(.paren_close)) return false;

    assert(emitter.wraps_owed < core.wrap_depth_max);

    const wrapped = emitter.wrapped[emitter.wraps_owed];
    if (wrapped.wrap != .parens) return false;
    if (wrapped.close >= position) return false;
    if (!walk.eql(emitter.tokens[wrapped.start].text(emitter.source), ">")) return false;
    return wrap.cast_wrapped(emitter, wrapped.start) == wrapped.close;
}

pub fn preceding(emitter: *const Emitter, position: u32) ?Token.Kind {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.word_before(emitter, position) orelse return null;
    if (!walk.is_close(emitter.tokens[held].kind)) return null;

    const open = emit.opened(emitter, held) orelse return null;

    assert(open < held);

    if (emitter.tokens[open].is_punctuation(.bracket_open)) {
        if (emit.back_of(emitter, open)) |before| {
            if (emitter.tokens[before].ends_a_value()) return null;
        }
    }

    if (body.bodied_brace(emitter, open)) return null;

    if (emit.back_of(emitter, open)) |before| {
        const kind = emitter.tokens[before].kind;
        const comma = kind.eql(.{ .punctuation = .comma });

        if (!comma) {
            const paren = kind.eql(.{ .punctuation = .paren_open });
            if (!paren) return null;
        }
    }

    return emitter.tokens[open].kind;
}

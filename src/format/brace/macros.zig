const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../../syntax.zig").Token;
const bind = @import("bind.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;

const stream_prefixes: []const []const u8 = &.{
    "!=",
    "%",
    "%=",
    "&=",
    "*=",
    "+",
    "+=",
    "-=",
    "/",
    "/=",
    "<<=",
    "<=",
    "=",
    "==",
    ">",
    ">=",
    ">>",
    ">>=",
    "^",
    "^=",
    "|=",
    "~",
};

pub fn bracket_repeated(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.bracket_open)) return false;

    var depth: u32 = 0;

    for (pair.open + 1..pair.close) |index| {
        const kind = emitter.tokens[index].kind;

        if (bind.bracket_opens(emitter, @intCast(index))) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .semicolon })) return true;
        } else {}
    }

    return false;
}

pub fn prefix_misplaced(source: []const u8, tokens: []const Token, prior: ?u32, scan: u32) bool {
    assert(scan < tokens.len);
    if (prior) |held| assert(held < tokens.len);

    if (!word_among(stream_prefixes, tokens[scan].text(source))) return false;

    const held = prior orelse return true;

    assert(held < scan);

    if (tokens[held].is_punctuation(.comma)) return true;
    return walk.eql(tokens[held].text(source), "=");
}

pub fn attribute_bracket(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;

    var before = emit.back_of(emitter, open) orelse return false;

    if (emitter.tokens[before].is_punctuation(.bang)) {
        before = emit.back_of(emitter, before) orelse return false;
    }

    return walk.eql(emitter.tokens[before].text(emitter.source), "#");
}

pub fn attribute_close(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[close].is_punctuation(.bracket_close)) return false;

    const open = emitter.brackets.open_of(close) orelse return false;
    return attribute_bracket(emitter, open);
}

fn word_among(words: []const []const u8, bytes: []const u8) bool {
    assert(words.len > 0);
    assert(bytes.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(bytes, word)) return true;
    }

    return false;
}

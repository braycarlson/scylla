const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("unit.zig").Kind;
const Token = @import("../../syntax.zig").Token;
const comments_changed = @import("classes.zig").comments_changed;
const trim = @import("text.zig").trim;

const Digest = struct {
    imports: bool,
    previous: Kind,
    sum: u64,

    fn abi_add(digest: *Digest, text: []const u8) void {
        assert(text.len > 0);
        assert(text.len <= std.math.maxInt(u32));

        const bare = std.mem.trim(u8, text, "r#");
        const implied = std.mem.eql(u8, bare, "\"C\"");

        if (!implied) digest.string_add(bare);
    }

    fn add(digest: *Digest, text: []const u8) void {
        assert(text.len > 0);
        assert(text.len <= std.math.maxInt(u32));

        digest.sum +%= std.hash.Wyhash.hash(hash_seed, text);
    }

    fn comment_add(digest: *Digest, text: []const u8) void {
        assert(text.len > 0);
        assert(text.len <= std.math.maxInt(u32));

        var words = std.mem.tokenizeAny(u8, text, &std.ascii.whitespace);

        for (0..text.len + 1) |_| {
            const word = trim(words.next() orelse break);

            digest.sum +%= std.hash.Wyhash.hash(comment_seed, word);
        }
    }

    fn drop(digest: *Digest, text: []const u8, kind: Kind) void {
        assert(text.len > 0);

        if (is_counted(text, kind)) digest.sum -%= std.hash.Wyhash.hash(hash_seed, text);
    }

    fn number_add(digest: *Digest, text: []const u8) void {
        assert(text.len > 0);
        assert(text.len <= std.math.maxInt(u32));

        var parts = std.mem.tokenizeScalar(u8, text, '.');

        for (0..text.len + 1) |_| digest.add(parts.next() orelse break);
    }

    fn string_add(digest: *Digest, text: []const u8) void {
        assert(text.len > 0);
        assert(text.len <= std.math.maxInt(u32));

        const quote = std.mem.findScalar(u8, text, '"') orelse return digest.add(text);
        const verbatim = std.mem.endsWith(u8, std.mem.trimEnd(u8, text[0..quote], "#"), "r");
        if (verbatim) return digest.add(text);

        var hasher: std.hash.Wyhash = .init(hash_seed);
        var rest = text;

        for (0..text.len) |_| {
            const line = std.mem.findScalar(u8, rest, '\n') orelse break;
            const part = rest[0..line];

            hasher.update(part);

            const escapes = part.len - std.mem.trimEnd(u8, part, "\\").len;
            const next = rest[line + 1 ..];

            if (escapes % 2 == 0) hasher.update("\n");

            rest = if (escapes % 2 == 0) next else std.mem.trimStart(u8, next, continued_space);
        }

        hasher.update(rest);

        digest.sum +%= hasher.final();
    }

    fn token_add(digest: *Digest, text: []const u8, kind: Kind) void {
        assert(kind.is_token());
        assert(text.len > 0);

        const empty = kind == .comment and !comments_changed(&.{ .after = "", .before = text });
        if (empty) return;

        switch (kind) {
            .comment, .doc_comment => return digest.comment_add(text),
            .use_keyword => digest.imports = switch (digest.previous) {
                .async_keyword, .gen_keyword => false,
                else => true,
            },
            else => digest.imports = digest.imports and is_import(kind),
        }

        const abi = digest.previous == .extern_keyword and kind == .string_literal;

        digest.previous = kind;

        if (abi) return digest.abi_add(text);
        if (digest.imports) return;

        switch (kind) {
            .byte_string_literal, .c_string_literal, .string_literal => digest.string_add(text),
            .number => digest.number_add(text),
            else => if (is_counted(text, kind)) digest.add(text),
        }
    }
};

const comment_seed: u64 = 1;
const continued_space = " \t\n\r";
const hash_seed: u64 = 0;

pub fn digest_of(source: []const u8, tokens: []const Token, raw: []const Kind) u64 {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    var digest: Digest = .{ .imports = false, .previous = .semicolon, .sum = 0 };

    for (tokens, raw, 0..) |token, kind, at| {
        const derived = kind == .bang and is_derive(source, tokens[at + 1 ..]);
        if (derived) continue;

        const hidden = kind == .use_keyword and is_hollow(raw[at + 1 ..]);

        if (hidden) {
            for (visibility_first(raw[0..at])..at) |position| {
                digest.drop(tokens[position].text(source), raw[position]);
            }
        }

        digest.token_add(token.text(source), kind);
    }

    return digest.sum;
}

fn is_counted(text: []const u8, kind: Kind) bool {
    assert(text.len > 0);

    if (kind == .identifier) return !std.mem.eql(u8, text, "derive");

    return !is_layout(kind);
}

fn is_derive(source: []const u8, tokens: []const Token) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= source.len);

    if (tokens.len < 2) return false;

    const opened = std.mem.eql(u8, tokens[0].text(source), "[");

    return opened and std.mem.eql(u8, tokens[1].text(source), "derive");
}

fn is_hollow(raw: []const Kind) bool {
    assert(raw.len <= std.math.maxInt(u32));

    const alone = raw.len > 1 and raw[0] == .self_lower and raw[1] == .semicolon;
    if (alone) return true;

    var named = false;

    return for (raw) |kind| {
        switch (kind) {
            .brace_close, .brace_open, .comma => if (named) break false,
            .colon_colon => named = false,
            .comment => {},
            .semicolon => break !named,
            else => {
                if (!is_import(kind)) break false;

                named = true;
            },
        }
    } else false;
}

fn is_import(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .as_keyword,
        .brace_close,
        .brace_open,
        .colon_colon,
        .comma,
        .crate_keyword,
        .dollar,
        .identifier,
        .self_lower,
        .self_upper,
        .star,
        .super_keyword,
        .underscore,
        .union_keyword,
        => true,
        else => false,
    };
}

fn is_layout(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .@"or",
        .brace_close,
        .brace_open,
        .bracket_close,
        .bracket_open,
        .colon,
        .colon_colon,
        .comma,
        .dot,
        .equal,
        .fat_arrow,
        .for_keyword,
        .greater,
        .greater_equal,
        .greater_greater_equal,
        .in_keyword,
        .less,
        .or_or,
        .paren_close,
        .paren_open,
        .plus,
        .plus_equal,
        .pound,
        .r_arrow,
        .semicolon,
        .tilde,
        .where_keyword,
        => true,
        else => false,
    };
}

fn visibility_first(raw: []const Kind) usize {
    assert(raw.len <= std.math.maxInt(u32));

    if (raw.len == 0) return 0;

    const last = raw.len - 1;
    if (raw[last] == .pub_keyword) return last;
    if (raw[last] != .paren_close) return raw.len;

    var position = last;

    return for (0..last) |_| {
        position -= 1;

        switch (raw[position]) {
            .colon_colon,
            .crate_keyword,
            .identifier,
            .in_keyword,
            .paren_open,
            .self_lower,
            .super_keyword,
            => {},
            .pub_keyword => break position,
            else => break raw.len,
        }
    } else raw.len;
}

const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const Structure = @import("../../tree.zig").Structure;
const TreeType = @import("../../tree.zig").TreeType;
const nodes = @import("nodes.zig");
const regex = @import("../regex.zig");
const suppression = @import("suppression.zig");
const template = @import("../lex.zig").template;
const unicode = @import("../../../text.zig").unicode;
const Tree = TreeType(Kind);

pub const NameAtom = struct {
    is_string: bool,
    text: []const u8,
};

pub const UTF16Decoder = struct {
    cursor: u32,
    is_string: bool,
    pending_low: u16,
    text: []const u8,

    pub fn init(atom: *const NameAtom) UTF16Decoder {
        assert(atom.text.len <= std.math.maxInt(u32));

        const quoted = atom.is_string and atom.text.len >= 2;
        const body = if (quoted) atom.text[1 .. atom.text.len - 1] else atom.text;

        assert(body.len <= atom.text.len);

        return .{
            .cursor = 0,
            .is_string = atom.is_string,
            .pending_low = 0,
            .text = body,
        };
    }

    pub fn next(decoder: *UTF16Decoder) ?u16 {
        assert(decoder.cursor <= decoder.text.len);
        assert(decoder.text.len <= std.math.maxInt(u32));

        if (decoder.pending_low != 0) {
            const held = decoder.pending_low;

            decoder.pending_low = 0;

            return held;
        }

        const limit: u32 = @intCast(decoder.text.len);

        for (0..decoder.text.len + 1) |_| {
            if (decoder.cursor >= limit) return null;

            if (decoder.text[decoder.cursor] == '\\') {
                if (decoder.decode_escape()) |unit| return unit;

                continue;
            }

            return decoder.decode_plain();
        }

        return null;
    }

    fn decode_plain(decoder: *UTF16Decoder) u16 {
        assert(decoder.cursor < decoder.text.len);
        assert(decoder.pending_low == 0);

        const byte = decoder.text[decoder.cursor];

        if (byte < 0x80) {
            decoder.cursor += 1;

            return byte;
        }

        if (unicode.decode(decoder.text, decoder.cursor)) |scalar| {
            decoder.cursor += scalar.width;

            return decoder.emit_codepoint(scalar.value);
        }

        decoder.cursor += 1;

        return byte;
    }

    fn decode_escape(decoder: *UTF16Decoder) ?u16 {
        assert(decoder.cursor < decoder.text.len);
        assert(decoder.text[decoder.cursor] == '\\');

        decoder.cursor += 1;

        if (decoder.cursor >= decoder.text.len) return '\\';

        const character = decoder.text[decoder.cursor];

        if (!decoder.is_string) {
            if (character == 'u') return decoder.decode_unicode();

            decoder.cursor += 1;

            return character;
        }

        if (decoder.skip_line_continuation()) return null;

        return decoder.decode_string_escape(character);
    }

    fn skip_line_continuation(decoder: *UTF16Decoder) bool {
        assert(decoder.cursor < decoder.text.len);
        assert(decoder.is_string);

        const character = decoder.text[decoder.cursor];

        if (character == '\n') {
            decoder.cursor += 1;

            return true;
        }

        if (character == '\r') {
            decoder.cursor += 1;

            if (decoder.cursor < decoder.text.len) {
                if (decoder.text[decoder.cursor] == '\n') decoder.cursor += 1;
            }

            return true;
        }

        if (is_utf8_line_separator(decoder.text, decoder.cursor)) {
            decoder.cursor += 3;

            return true;
        }

        return false;
    }

    fn decode_string_escape(decoder: *UTF16Decoder, character: u8) u16 {
        assert(decoder.cursor < decoder.text.len);
        assert(decoder.is_string);

        switch (character) {
            'b' => {
                decoder.cursor += 1;

                return 0x08;
            },
            'f' => {
                decoder.cursor += 1;

                return 0x0c;
            },
            'n' => {
                decoder.cursor += 1;

                return '\n';
            },
            'r' => {
                decoder.cursor += 1;

                return '\r';
            },
            't' => {
                decoder.cursor += 1;

                return '\t';
            },
            'v' => {
                decoder.cursor += 1;

                return 0x0b;
            },
            'x' => return decoder.decode_hex2(),
            'u' => return decoder.decode_unicode(),
            '0'...'7' => return decoder.decode_octal(),
            else => return decoder.decode_plain(),
        }
    }

    fn decode_hex2(decoder: *UTF16Decoder) u16 {
        assert(decoder.cursor < decoder.text.len);
        assert(decoder.text[decoder.cursor] == 'x');

        decoder.cursor += 1;

        if (decoder.cursor + 2 > decoder.text.len) return 'x';

        const hi = hex_digit(decoder.text[decoder.cursor]) orelse return 'x';
        const digit_low = hex_digit(decoder.text[decoder.cursor + 1]) orelse return 'x';
        const high_bits: u16 = @as(u16, hi) << 4;
        const result = high_bits | digit_low;

        decoder.cursor += 2;

        assert(result <= 0xff);

        return result;
    }

    fn decode_octal(decoder: *UTF16Decoder) u16 {
        assert(decoder.cursor < decoder.text.len);
        assert(decoder.text[decoder.cursor] >= '0');
        assert(decoder.text[decoder.cursor] <= '7');

        var value: u16 = decoder.text[decoder.cursor] - '0';
        const extra_max: u32 = if (value <= 3) 2 else 1;

        decoder.cursor += 1;

        for (0..extra_max) |_| {
            if (decoder.cursor >= decoder.text.len) break;

            const digit = decoder.text[decoder.cursor];
            if (digit < '0') break;
            if (digit > '7') break;

            value = value * 8 + (digit - '0');
            decoder.cursor += 1;
        }

        assert(value <= 0xff);

        return value;
    }

    fn decode_unicode(decoder: *UTF16Decoder) u16 {
        assert(decoder.cursor < decoder.text.len);
        assert(decoder.text[decoder.cursor] == 'u');

        decoder.cursor += 1;

        if (decoder.cursor >= decoder.text.len) return 'u';

        if (decoder.text[decoder.cursor] == '{') {
            return decoder.decode_unicode_braced();
        }

        if (decoder.cursor + 4 > decoder.text.len) return 'u';

        var value: u32 = 0;

        for (0..4) |step| {
            const digit = hex_digit(decoder.text[decoder.cursor + step]) orelse return 'u';

            value = (value << 4) | digit;
        }

        decoder.cursor += 4;

        assert(value <= 0xffff);

        return @intCast(value);
    }

    fn decode_unicode_braced(decoder: *UTF16Decoder) u16 {
        assert(decoder.cursor < decoder.text.len);
        assert(decoder.text[decoder.cursor] == '{');

        var scan = decoder.cursor + 1;
        var value: u32 = 0;
        var digits: u32 = 0;

        while (scan < decoder.text.len) : (scan += 1) {
            const byte = decoder.text[scan];
            if (byte == '}') break;

            const digit = hex_digit(byte) orelse return 'u';

            value = (value << 4) | digit;
            digits += 1;

            if (value > 0x10ffff) return 'u';
        }

        if (digits == 0) return 'u';
        if (scan >= decoder.text.len) return 'u';

        decoder.cursor = scan + 1;

        return decoder.emit_codepoint(value);
    }

    fn emit_codepoint(decoder: *UTF16Decoder, value: u32) u16 {
        assert(value <= 0x10ffff);
        assert(decoder.pending_low == 0);

        if (value <= 0xffff) return @intCast(value);

        const adjusted = value - 0x10000;
        const high_part = adjusted >> 10;
        const low_part = adjusted & 0x3ff;
        const high: u16 = @intCast(0xd800 + high_part);
        const low: u16 = @intCast(0xdc00 + low_part);

        decoder.pending_low = low;

        assert(high >= 0xd800);
        assert(high <= 0xdbff);

        return high;
    }
};

const always_reserved_words = std.StaticStringMap(void).initComptime(.{
    .{ "break", {} },
    .{ "case", {} },
    .{ "catch", {} },
    .{ "class", {} },
    .{ "const", {} },
    .{ "continue", {} },
    .{ "debugger", {} },
    .{ "default", {} },
    .{ "delete", {} },
    .{ "do", {} },
    .{ "else", {} },
    .{ "enum", {} },
    .{ "export", {} },
    .{ "extends", {} },
    .{ "false", {} },
    .{ "finally", {} },
    .{ "for", {} },
    .{ "function", {} },
    .{ "if", {} },
    .{ "import", {} },
    .{ "in", {} },
    .{ "instanceof", {} },
    .{ "new", {} },
    .{ "null", {} },
    .{ "return", {} },
    .{ "super", {} },
    .{ "switch", {} },
    .{ "this", {} },
    .{ "throw", {} },
    .{ "true", {} },
    .{ "try", {} },
    .{ "typeof", {} },
    .{ "var", {} },
    .{ "void", {} },
    .{ "while", {} },
    .{ "with", {} },
});

const strict_reserved_words = std.StaticStringMap(void).initComptime(.{
    .{ "implements", {} },
    .{ "interface", {} },
    .{ "let", {} },
    .{ "package", {} },
    .{ "private", {} },
    .{ "protected", {} },
    .{ "public", {} },
    .{ "static", {} },
    .{ "yield", {} },
});

pub fn check_tokens(context: *const Context, tree: *Tree, outcome: *Structure) void {
    assert(context.tokens.len == context.raw.len);
    assert(tree.count() <= std.math.maxInt(u32));

    for (context.raw, 0..) |kind, index_usize| {
        const position: u32 = @intCast(index_usize);

        if (kind == .regex) {
            check_regex_token(context, tree, outcome, position);
        } else if (kind == .comment) {
            if (context.goal == .module) {
                check_module_html_comment(context, tree, outcome, position);
            }
        } else {}
    }
}

fn check_regex_token(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    position: u32,
) void {
    assert(position < context.raw.len);
    assert(context.raw[position] == .regex);

    const typed = context.dialect.typed();

    if (typed) {
        if (suppression.holds(context, context.tokens[position].offset)) return;
    }

    const text = context.token_text(position);

    const fault = switch (regex.validate(context.scratch, text, typed)) {
        .exhausted => return nodes.record_exhausted(outcome),
        .fault => |held| held,
        .valid => return,
    };

    const token = context.tokens[position];
    const clamped = @min(fault.offset, token.length);
    const offset = token.offset + clamped;
    const length = token.end() - offset;
    var reported = context.*;

    if (typed) reported.is_semantic = regex.validate(context.scratch, text, false) == .valid;

    reported.record_span(
        tree,
        outcome,
        .invalid_regex,
        .{ .offset = offset, .length = length },
        .regex,
    );
}

fn check_module_html_comment(
    context: *const Context,
    tree: *Tree,
    outcome: *Structure,
    position: u32,
) void {
    assert(position < context.raw.len);
    assert(context.goal == .module);

    const text = context.token_text(position);
    const opens = std.mem.startsWith(u8, text, "<!--");
    const closes = std.mem.startsWith(u8, text, "-->");
    const is_html = opens or closes;

    if (is_html) {
        context.record_at(tree, outcome, .invalid_comment, position);
    }
}

pub fn name_hash(atom: *const NameAtom) u64 {
    assert(atom.text.len <= std.math.maxInt(u32));

    var hash: u64 = 0xcbf29ce484222325;
    var decoder: UTF16Decoder = .init(atom);
    const steps_max = atom.text.len * 2 + 1;

    assert(steps_max > 0);

    for (0..steps_max) |_| {
        const unit = decoder.next() orelse break;
        const byte_low: u8 = @truncate(unit);
        const hi: u8 = @truncate(unit >> 8);

        hash ^= byte_low;
        hash *%= 0x100000001b3;
        hash ^= hi;
        hash *%= 0x100000001b3;
    }

    return hash;
}

pub fn name_eql(pair: *const struct { first: NameAtom, second: NameAtom }) bool {
    assert(pair.first.text.len <= std.math.maxInt(u32));
    assert(pair.second.text.len <= std.math.maxInt(u32));

    const plain_atoms = !pair.first.is_string and !pair.second.is_string;

    if (plain_atoms) {
        const unescaped = std.mem.findScalar(u8, pair.first.text, '\\') == null and
            std.mem.findScalar(u8, pair.second.text, '\\') == null;

        if (unescaped) return std.mem.eql(u8, pair.first.text, pair.second.text);
    }

    var left: UTF16Decoder = .init(&pair.first);
    var right: UTF16Decoder = .init(&pair.second);
    const steps_max = @max(pair.first.text.len, pair.second.text.len) * 2 + 2;

    for (0..steps_max) |_| {
        const unit_left = left.next();
        const unit_right = right.next();

        if (unit_left != unit_right) return false;
        if (unit_left == null) return true;
    }

    return false;
}

pub fn name_eql_ascii(atom: *const NameAtom, target: []const u8) bool {
    assert(atom.text.len <= std.math.maxInt(u32));
    assert(target.len <= std.math.maxInt(u32));

    const plain = !atom.is_string and std.mem.findScalar(u8, atom.text, '\\') == null;
    if (plain) return std.mem.eql(u8, atom.text, target);

    var decoder: UTF16Decoder = .init(atom);

    for (target) |byte| {
        const unit = decoder.next() orelse return false;
        if (unit != byte) return false;
    }

    return decoder.next() == null;
}

pub fn ident_eql_ascii(options: *const struct { target: []const u8, text: []const u8 }) bool {
    assert(options.text.len <= std.math.maxInt(u32));
    assert(options.target.len > 0);

    return name_eql_ascii(&.{ .is_string = false, .text = options.text }, options.target);
}

pub fn decode_ascii_ident(text: []const u8, buffer: *[32]u8) ?[]const u8 {
    assert(text.len <= std.math.maxInt(u32));

    if (std.mem.findScalar(u8, text, '\\') == null) {
        if (text.len > buffer.len) return null;
        return text;
    }

    var decoder: UTF16Decoder = .init(&.{ .is_string = false, .text = text });
    var count: usize = 0;

    assert(buffer.len == 32);

    for (0..buffer.len + 1) |_| {
        const unit = decoder.next() orelse return buffer[0..count];

        if (unit >= 0x80) return null;
        if (count >= buffer.len) return null;

        buffer[count] = @intCast(unit);
        count += 1;
    }

    return null;
}

pub fn is_always_reserved(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    var buffer: [32]u8 = undefined;
    const word = decode_ascii_ident(text, &buffer) orelse return false;

    assert(word.len <= buffer.len);

    return always_reserved_words.has(word);
}

pub fn is_strict_reserved(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    var buffer: [32]u8 = undefined;
    const word = decode_ascii_ident(text, &buffer) orelse return false;

    assert(word.len <= buffer.len);

    return strict_reserved_words.has(word);
}

pub fn is_eval_or_arguments(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    var buffer: [32]u8 = undefined;
    const word = decode_ascii_ident(text, &buffer) orelse return false;

    assert(word.len <= buffer.len);

    return std.mem.eql(u8, word, "eval") or std.mem.eql(u8, word, "arguments");
}

pub fn is_legacy_octal_number(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len < 2) return false;
    if (text[0] != '0') return false;

    const result = std.ascii.isDigit(text[1]);

    if (result) assert(text[0] == '0');

    return result;
}

pub fn string_has_legacy_escape(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len < 2) return false;

    const inner = text[1 .. text.len - 1];
    const fault = template.escape_error(inner, true) orelse return false;

    assert(fault.offset < inner.len);

    return fault.reason == .octal_escape or fault.reason == .decimal_escape;
}

pub fn string_has_lone_surrogate(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len < 2) return false;

    var decoder: UTF16Decoder = .init(&.{ .is_string = true, .text = text });
    var pending_high = false;
    const steps_max = text.len * 2 + 1;

    assert(steps_max > 0);

    for (0..steps_max) |_| {
        const unit = decoder.next() orelse return pending_high;
        const is_high = unit >= 0xd800 and unit <= 0xdbff;
        const is_low = unit >= 0xdc00 and unit <= 0xdfff;

        if (is_high) {
            if (pending_high) return true;

            pending_high = true;
        } else if (is_low) {
            if (!pending_high) return true;

            pending_high = false;
        } else {
            if (pending_high) return true;
        }
    }

    return pending_high;
}

pub fn is_use_strict_string(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    const double_quoted = std.mem.eql(u8, text, "\"use strict\"");
    const single_quoted = std.mem.eql(u8, text, "'use strict'");

    assert(!(double_quoted and single_quoted));

    return double_quoted or single_quoted;
}

pub fn has_line_terminator(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    var index: u32 = 0;
    const limit: u32 = @intCast(bytes.len);

    while (index < limit) : (index += 1) {
        const byte = bytes[index];
        if (byte == '\n') return true;
        if (byte == '\r') return true;
        if (is_utf8_line_separator(bytes, index)) return true;
    }

    assert(index == limit);

    return false;
}

fn is_utf8_line_separator(bytes: []const u8, offset: u32) bool {
    assert(offset <= bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    if (offset + 3 > bytes.len) return false;
    if (bytes[offset] != 0xe2) return false;
    if (bytes[offset + 1] != 0x80) return false;
    return bytes[offset + 2] == 0xa8 or bytes[offset + 2] == 0xa9;
}

fn hex_digit(byte: u8) ?u4 {
    if (!std.ascii.isHex(byte)) return null;

    const digit: u4 = switch (byte) {
        '0'...'9' => @intCast(byte - '0'),
        'a'...'f' => @intCast(byte - 'a' + 10),
        'A'...'F' => @intCast(byte - 'A' + 10),
        else => unreachable,
    };

    if (std.ascii.isDigit(byte)) assert(digit < 10);

    return digit;
}

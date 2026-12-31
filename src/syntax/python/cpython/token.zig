const std = @import("std");
const assert = std.debug.assert;

pub const Token = struct {
    column: i32,
    end: u32,
    kind: TokenKind,
    level: u8,
    line: u32,
    start: u32,

    pub const column_none: i32 = -1;
};

pub const TokenKind = enum(u8) {
    end_marker,
    name,
    number,
    string,
    newline,
    indent,
    dedent,
    fstring_start,
    fstring_middle,
    fstring_end,
    tstring_start,
    tstring_middle,
    tstring_end,
    type_comment,
    operator,
    exclamation,
    not_equal,
    percent,
    percent_equal,
    ampersand,
    ampersand_equal,
    paren_left,
    paren_right,
    star,
    star_star,
    star_star_equal,
    star_equal,
    plus,
    plus_equal,
    comma,
    minus,
    minus_equal,
    arrow,
    dot,
    ellipsis,
    slash,
    slash_slash,
    slash_slash_equal,
    slash_equal,
    colon,
    colon_equal,
    semicolon,
    less,
    less_less,
    less_less_equal,
    less_equal,
    equal,
    equal_equal,
    greater,
    greater_equal,
    greater_greater,
    greater_greater_equal,
    at,
    at_equal,
    bracket_left,
    bracket_right,
    caret,
    caret_equal,
    brace_left,
    pipe,
    pipe_equal,
    brace_right,
    tilde,
    keyword_false,
    keyword_none,
    keyword_true,
    keyword_peg_parser,
    keyword_and,
    keyword_as,
    keyword_assert,
    keyword_async,
    keyword_await,
    keyword_break,
    keyword_class,
    keyword_continue,
    keyword_def,
    keyword_del,
    keyword_elif,
    keyword_else,
    keyword_except,
    keyword_finally,
    keyword_for,
    keyword_from,
    keyword_global,
    keyword_if,
    keyword_import,
    keyword_in,
    keyword_is,
    keyword_lambda,
    keyword_nonlocal,
    keyword_not,
    keyword_or,
    keyword_pass,
    keyword_raise,
    keyword_return,
    keyword_try,
    keyword_while,
    keyword_with,
    keyword_yield,
    failed,

    pub const keyword_first: TokenKind = .keyword_false;
    pub const operator_first: TokenKind = .exclamation;

    pub fn is_whitespace(kind: TokenKind) bool {
        return switch (kind) {
            .dedent, .end_marker, .indent, .newline => true,
            else => false,
        };
    }

    pub fn of_name(text: []const u8) TokenKind {
        assert(text.len > 0);

        if (text.len > keyword_bytes_max) return .name;

        return keywords.get(text) orelse .name;
    }

    pub fn of_operator(text: []const u8) ?TokenKind {
        assert(text.len > 0);
        assert(text.len <= operator_bytes_max);

        return operators.get(text);
    }

    pub fn text_of(kind: TokenKind) []const u8 {
        assert(kind != .failed);

        const text = texts[@backingInt(kind)];

        assert(text.len > 0);

        return text;
    }
};

const Pair = struct { []const u8, TokenKind };
pub const operator_bytes_max: u32 = 3;
const keyword_bytes_max: u32 = 14;

pub const texts = [_][]const u8{
    "ENDMARKER",
    "NAME",
    "NUMBER",
    "STRING",
    "NEWLINE",
    "INDENT",
    "DEDENT",
    "FSTRING_START",
    "FSTRING_MIDDLE",
    "FSTRING_END",
    "TSTRING_START",
    "TSTRING_MIDDLE",
    "TSTRING_END",
    "TYPE_COMMENT",
    "OP",
    "!",
    "!=",
    "%",
    "%=",
    "&",
    "&=",
    "(",
    ")",
    "*",
    "**",
    "**=",
    "*=",
    "+",
    "+=",
    ",",
    "-",
    "-=",
    "->",
    ".",
    "...",
    "/",
    "//",
    "//=",
    "/=",
    ":",
    ":=",
    ";",
    "<",
    "<<",
    "<<=",
    "<=",
    "=",
    "==",
    ">",
    ">=",
    ">>",
    ">>=",
    "@",
    "@=",
    "[",
    "]",
    "^",
    "^=",
    "{",
    "|",
    "|=",
    "}",
    "~",
    "False",
    "None",
    "True",
    "__peg_parser__",
    "and",
    "as",
    "assert",
    "async",
    "await",
    "break",
    "class",
    "continue",
    "def",
    "del",
    "elif",
    "else",
    "except",
    "finally",
    "for",
    "from",
    "global",
    "if",
    "import",
    "in",
    "is",
    "lambda",
    "nonlocal",
    "not",
    "or",
    "pass",
    "raise",
    "return",
    "try",
    "while",
    "with",
    "yield",
};

const keywords = std.StaticStringMap(TokenKind).initComptime(
    pairs_of(&.{ .end = .failed, .first = .keyword_first }),
);

const operators = std.StaticStringMap(TokenKind).initComptime(
    pairs_of(&.{ .end = .keyword_first, .first = .operator_first }),
);

comptime {
    assert(texts.len == @backingInt(TokenKind.failed));
    assert(TokenKind.keyword_peg_parser.text_of().len == keyword_bytes_max);

    const operator_first = @backingInt(TokenKind.operator_first);
    const operator_end = @backingInt(TokenKind.keyword_first);

    for (texts[operator_first..operator_end]) |text| {
        assert(text.len <= operator_bytes_max);
    }
}

fn pairs_of(
    comptime options: *const struct { end: TokenKind, first: TokenKind },
) [@backingInt(options.end) - @backingInt(options.first)]Pair {
    comptime assert(@backingInt(options.first) < @backingInt(options.end));

    var pairs: [@backingInt(options.end) - @backingInt(options.first)]Pair = undefined;

    for (&pairs, @backingInt(options.first)..) |*pair, index| {
        pair.* = .{ texts[index], @fromBackingInt(index) };
    }

    return pairs;
}

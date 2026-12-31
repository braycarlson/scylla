const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Dialect = @import("dialect.zig").Dialect;
const EventsType = @import("../tree.zig").EventsType;
const Goal = @import("dialect.zig").Goal;
const Grammar = @import("dialect.zig").Grammar;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const Slash = @import("lex.zig").Slash;
const Structure = @import("../tree.zig").Structure;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const TreeType = @import("../tree.zig").TreeType;
const is_word = @import("lex.zig").is_word;
const keyword_or_name = @import("lex.zig").keyword_or_name;
const lex_slashed = @import("lex.zig").lex_slashed;
const raw_of = @import("../raw.zig").raw_of;
const slash_count_max = @import("lex.zig").slash_count_max;
const Events = EventsType(Kind);
const Tree = TreeType(Kind);

pub const Lexed = struct {
    raw: *ArrayType(Kind),
    tokens: *Tokens,
};

pub const BuildOptions = struct {
    ambient: bool = false,
    dialect: Dialect,
    fallback_goal: Goal = .script,
    goal: ?Goal = null,
    module_extension: bool = false,
};

pub fn build(
    parser: *Parser,
    source: []const u8,
    lexed: Lexed,
    events: *Events,
    tree: *Tree,
    grammar: Grammar,
) error{Truncated}!Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(lexed.raw.capacity() >= lexed.tokens.items.capacity());

    return build_options(parser, source, lexed, events, tree, .{
        .ambient = grammar.ambient,
        .dialect = grammar.dialect,
        .fallback_goal = grammar.goal,
        .goal = grammar.goal,
        .module_extension = grammar.module_extension,
    });
}

pub fn build_options(
    parser: *Parser,
    source: []const u8,
    lexed: Lexed,
    events: *Events,
    tree: *Tree,
    options: BuildOptions,
) error{Truncated}!Structure {
    assert(source.len <= std.math.maxInt(u32));
    assert(lexed.raw.capacity() >= lexed.tokens.items.capacity());
    assert(!options.ambient or options.dialect.typed());

    var slashes: [slash_count_max]Slash = undefined;
    var slash_count: u32 = 0;
    var lex_goal: Goal = options.goal orelse options.fallback_goal;

    for (0..slash_count_max + 1) |_| {
        const goal = try lex_with_goal(
            source,
            lexed,
            options,
            &lex_goal,
            slashes[0..slash_count],
        );

        const grammar: Grammar = .{
            .ambient = options.ambient,
            .dialect = options.dialect,
            .goal = goal,
            .module_extension = options.module_extension,
        };

        const built = parser.build(
            source,
            lexed.tokens.slice(),
            lexed.raw.const_slice(),
            events,
            tree,
            grammar,
        );

        const slash = parser.slash orelse {
            names_settle(source, lexed, tree, options.dialect.typed());

            return built;
        };

        if (slash_held(slashes[0..slash_count], slash.offset)) return built;
        if (slash_count == slash_count_max) return error.Truncated;

        slashes[slash_count] = slash;
        slash_count += 1;
    }

    unreachable;
}

fn names_settle(source: []const u8, lexed: Lexed, tree: *const Tree, typed: bool) void {
    const raw = lexed.raw.const_slice();
    const tokens = lexed.tokens.items.slice();

    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    if (Diagnostic.syntax_error_first(tree.diagnostic_slice()) == null) {
        for (tokens, raw) |*token, kind| {
            if (token.kind != .identifier) continue;
            if (!is_word(kind)) continue;

            token.kind = keyword_or_name(token.text(source), typed);
        }
    }

    for (tree.slice()) |node| {
        if (!names_a_word(node.kind)) continue;
        if (node.token_start >= tokens.len) continue;

        const token = &tokens[node.token_start];
        if (token.kind != .keyword) continue;
        if (token.kind.keyword == .assert) continue;

        token.kind = .identifier;
    }
}

fn names_a_word(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .identifier_node,
        .property_identifier,
        .shorthand_property_identifier,
        .shorthand_property_identifier_pattern,
        .statement_identifier,
        .type_identifier,
        => true,
        else => false,
    };
}

fn lex_with_goal(
    source: []const u8,
    lexed: Lexed,
    options: BuildOptions,
    lex_goal: *Goal,
    slashes: []const Slash,
) error{Truncated}!Goal {
    assert(source.len <= std.math.maxInt(u32));
    assert(slashes.len <= slash_count_max);

    lexed.tokens.clear();

    try lex_slashed(source, lexed.tokens, options.dialect, lex_goal.*, slashes);
    try raw_of(Kind, lexed.tokens.slice(), lexed.raw);

    const goal = options.goal orelse detect_goal_with_fallback(
        source,
        lexed.tokens.slice(),
        lexed.raw.const_slice(),
        options.fallback_goal,
    );

    if (goal == .module) {
        if (lex_goal.* != .module) {
            if (has_html_comment(source, lexed.tokens.slice(), lexed.raw.const_slice())) {
                lex_goal.* = .module;
                lexed.tokens.clear();

                try lex_slashed(source, lexed.tokens, options.dialect, .module, slashes);
                try raw_of(Kind, lexed.tokens.slice(), lexed.raw);
            }
        }
    }

    return goal;
}

fn has_html_comment(source: []const u8, tokens: []const Token, raw: []const Kind) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    for (raw, 0..) |kind, index| {
        if (kind != .comment) continue;

        const text = tokens[index].text(source);
        if (std.mem.startsWith(u8, text, "<!--")) return true;
        if (std.mem.startsWith(u8, text, "-->")) return true;
    }

    return false;
}

pub fn detect_goal(source: []const u8, tokens: []const Token, raw: []const Kind) Goal {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    return detect_goal_with_fallback(source, tokens, raw, .script);
}

pub fn detect_goal_with_fallback(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    fallback: Goal,
) Goal {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    var depth: u32 = 0;
    var previous: ?Kind = null;

    for (raw, 0..) |kind, index_usize| {
        if (kind == .comment) continue;

        const member_access = previous == .dot or previous == .question_dot;

        if (!member_access) {
            const index: u32 = @intCast(index_usize);

            if (token_marks_module(source, tokens, raw, .{ .depth = depth, .index = index })) {
                return .module;
            }
        }

        depth = depth_step(depth, kind);
        previous = kind;
    }

    return fallback;
}

fn token_marks_module(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    options: struct { depth: u32, index: u32 },
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(options.index < raw.len);

    return switch (raw[options.index]) {
        .import_keyword => import_marks_module(source, tokens, raw, .{
            .depth = options.depth,
            .index = options.index,
        }),
        .export_keyword => options.depth == 0 and export_marks_module(
            source,
            tokens,
            raw,
            options.index,
        ),
        else => false,
    };
}

fn depth_step(depth: u32, kind: Kind) u32 {
    assert(depth <= std.math.maxInt(u32) - 1);

    return switch (kind) {
        .brace_open, .bracket_open, .paren_open, .substitution_start => depth + 1,
        .brace_close, .bracket_close, .paren_close => if (depth > 0) depth - 1 else 0,
        else => depth,
    };
}

fn import_marks_module(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    options: struct { depth: u32, index: u32 },
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(options.index < raw.len);
    assert(raw[options.index] == .import_keyword);

    const first = significant_next(raw, options.index + 1) orelse return false;

    if (raw[first] == .dot) {
        const second = significant_next(raw, first + 1) orelse return false;

        return raw[second] == .identifier and
            token_eql(tokens[second], &.{ .expected = "meta", .source = source });
    }

    if (options.depth > 0) return false;
    if (raw[first] == .paren_open) return false;
    if (raw[first] == .colon) return false;

    const second = significant_next(raw, first + 1) orelse return true;
    if (raw[second] != .equal) return true;

    const third = significant_next(raw, second + 1) orelse return false;
    if (raw[third] != .identifier) return false;
    if (!token_eql(tokens[third], &.{ .expected = "require", .source = source })) return false;

    const fourth = significant_next(raw, third + 1) orelse return false;

    return raw[fourth] == .paren_open;
}

fn export_marks_module(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    index: u32,
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(index < raw.len);
    assert(raw[index] == .export_keyword);

    const first = significant_next(raw, index + 1) orelse return true;
    if (raw[first] == .colon) return false;

    if (raw[first] == .identifier) {
        if (token_eql(tokens[first], &.{ .expected = "as", .source = source })) {
            const second = significant_next(raw, first + 1) orelse return true;

            if (raw[second] == .identifier) {
                if (token_eql(tokens[second], &.{ .expected = "namespace", .source = source })) {
                    return false;
                }
            }
        }
    }

    return true;
}

fn significant_next(raw: []const Kind, start: u32) ?u32 {
    assert(start <= raw.len);

    var index = start;

    for (0..raw.len - start) |_| {
        if (raw[index] != .comment) return index;

        index += 1;
    }

    return null;
}

fn token_eql(
    token: Token,
    options: *const struct { expected: []const u8, source: []const u8 },
) bool {
    assert(token.end() <= options.source.len);
    assert(options.expected.len > 0);

    return std.mem.eql(u8, options.source[token.offset..token.end()], options.expected);
}

fn slash_held(slashes: []const Slash, offset: u32) bool {
    assert(slashes.len <= slash_count_max);

    for (slashes) |slash| {
        if (slash.offset == offset) return true;
    }

    return false;
}

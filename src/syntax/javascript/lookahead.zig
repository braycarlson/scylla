const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const Parser = @import("parse.zig").Parser;
const context_here = @import("parse_context.zig").context_here;
const expression = @import("expression.zig");
const ends_an_iteration_target = expression.ends_an_iteration_target;
const is_closer = expression.is_closer;
const is_layout = expression.is_layout;
const is_name = expression.is_name;
const is_opener = expression.is_opener;
const is_property_name = expression.is_property_name;
const is_statement_word = expression.is_statement_word;
const TokenSpan = @import("parse_state.zig").TokenSpan;
const scan_step_max = @import("parse.zig").scan_step_max;

pub const ArrowStart = enum {
    definite,
    never,
    possible,
};

const PreviousKinds = struct {
    asserted: bool,
    before: Kind,
    previous: Kind,
};

const statement_modifiers = [_][]const u8{
    "accessor",
    "private",
    "protected",
    "public",
    "readonly",
};

const parameter_modifiers = [_][]const u8{
    "abstract",
    "accessor",
    "declare",
    "out",
    "override",
    "private",
    "protected",
    "public",
    "readonly",
};

pub fn arrow_start(parser: *Parser, from: u32) ArrowStart {
    assert(from < parser.count());
    assert(parser.raw[from] == .paren_open);

    const name = parser.significant(from + 1);
    const kind = parser.kind_at(name) orelse return .never;

    switch (kind) {
        .dot_dot_dot => return .definite,
        .paren_close => {
            const after = parser.kind_at(parser.significant(name + 1)) orelse return .never;

            return switch (after) {
                .arrow, .brace_open, .colon => .definite,
                else => .never,
            };
        },
        .brace_open, .bracket_open => return .possible,
        else => {},
    }

    if (!is_name(kind)) {
        if (kind != .this_keyword) return .never;
    }

    const mark = parser.significant(name + 1);
    const follow = parser.kind_at(mark) orelse return .never;

    if (modifies_a_parameter(parser, .{ .from = name, .to = mark })) return .definite;

    if (follow == .question) {
        const marked = parser.kind_at(parser.significant(mark + 1)) orelse return .never;

        return switch (marked) {
            .colon, .comma, .equal, .paren_close => .definite,
            else => .never,
        };
    }

    return switch (follow) {
        .colon => .definite,
        .comma, .equal, .paren_close => .possible,
        else => .never,
    };
}

fn modifies_a_parameter(parser: *Parser, words: TokenSpan) bool {
    assert(words.from < words.to);
    assert(parser.raw.len == parser.tokens.len);

    if (!parser.typed()) return false;

    const name = parser.kind_at(words.to) orelse return false;
    if (!is_name(name)) return false;
    if (parser.word_at(words.to, "as")) return false;

    if (parser.kind_at(words.from) == .static_keyword) return true;

    for (parameter_modifiers) |word| {
        if (parser.word_at(words.from, word)) return true;
    }

    return false;
}

pub fn modifier_misplaced(parser: *Parser) bool {
    assert(parser.typed());
    assert(parser.position <= parser.count());

    const position = parser.significant(parser.position);

    const modifies = parser.at(.static_keyword) or for (statement_modifiers) |word| {
        if (parser.word_at(position, word)) break true;
    } else false;

    if (!modifies) return false;

    const after = parser.significant(position + 1);
    if (parser.starts_line(after)) return false;
    return is_property_name(parser.kind_at(after) orelse .error_token);
}

pub fn generic_head_at(parser: *Parser, from: u32) bool {
    assert(from < parser.count());
    assert(parser.raw[from] == .less);

    var position = parser.significant(from + 1);
    const constant = parser.kind_at(position) == .const_keyword;

    if (constant) {
        position = parser.significant(position + 1);
    } else {
        if (!is_name(parser.kind_at(position) orelse return false)) return false;
    }

    position = parser.significant(position + 1);

    const kind = parser.kind_at(position) orelse return false;
    if (kind == .comma) return true;
    if (kind == .equal) return true;
    if (kind != .extends_keyword) return false;

    return switch (parser.kind_at(parser.significant(position + 1)) orelse .error_token) {
        .equal, .greater, .slash => false,
        else => true,
    };
}

pub fn function_type_ahead(parser: *Parser, from: u32) bool {
    assert(from < parser.count());
    assert(parser.raw[from] == .paren_open);

    var position = parser.significant(from + 1);
    const kind = parser.kind_at(position) orelse return false;
    if (kind == .paren_close) return true;
    if (kind == .dot_dot_dot) return true;

    const named = is_name(kind) or kind == .this_keyword;

    if (named) {
        position = parser.significant(position + 1);
    } else {
        const destructured = kind == .brace_open or kind == .bracket_open;

        if (destructured) {
            position = parser.significant(parser.balanced_end(position));
        } else {
            return false;
        }
    }

    const follow = parser.kind_at(position) orelse return false;

    return switch (follow) {
        .colon, .comma, .equal, .question => true,
        .paren_close => parser.kind_at(parser.significant(position + 1)) == .arrow,
        else => false,
    };
}

pub fn iterates(parser: *Parser) bool {
    assert(parser.at(.for_keyword));
    assert(parser.position <= parser.count());

    var position = parser.ahead_position(1);
    var depth: u32 = 0;
    var ternary_depth: u32 = 0;
    var asserted = false;
    var before: Kind = .paren_open;
    var previous: Kind = .paren_open;

    if (parser.kind_at(position) == .await_keyword) position = parser.significant(position + 1);
    if (declares_using_of(parser, parser.significant(position + 1))) return false;

    for (0..scan_step_max) |_| {
        const kind = parser.kind_at(position) orelse return false;

        if (is_opener(kind)) depth += 1;

        if (is_closer(kind)) {
            if (depth <= 1) return false;

            depth -= 1;
        }

        if (depth == 1) {
            if (kind == .question) {
                ternary_depth += 1;
            } else if (kind == .colon) {
                if (ternary_depth > 0) ternary_depth -= 1;
            } else {}

            if (kind == .in_keyword) {
                const bare_in = ternary_depth == 0 and !is_member_dot(previous);
                if (bare_in) return true;
            }

            if (kind == .of_keyword) {
                const kinds: PreviousKinds = .{
                    .asserted = asserted,
                    .before = before,
                    .previous = previous,
                };

                if (iterates_of(parser, kinds, position)) return true;
            }

            if (asserts_a_type(parser, position)) asserted = !is_member_dot(previous);

            if (kind == .semicolon) return false;
        }

        if (!is_layout(kind)) {
            before = previous;
            previous = kind;
        }

        position += 1;
    }

    return false;
}

fn iterates_of(parser: *Parser, kinds: PreviousKinds, position: u32) bool {
    assert(parser.kind_at(position) == .of_keyword);
    assert(position < parser.count());
    assert(kinds.before.is_token());
    assert(kinds.previous.is_token());

    const before = kinds.before;
    const previous = kinds.previous;

    if (is_member_dot(before)) {
        return is_property_name(previous) or previous == .private_identifier;
    }

    if (is_member_dot(previous)) return false;

    const ends = switch (previous) {
        .await_keyword => !context_here(parser).await_banned,
        .bang => parser.typed() and (before == .bang or ends_an_iteration_target(before)),
        .greater, .greater_greater, .greater_greater_greater => kinds.asserted,
        .let_keyword => before == .var_keyword,
        .minus_minus, .plus_plus => ends_an_iteration_target(before),
        .yield_keyword => !context_here(parser).yield_banned,
        else => ends_an_iteration_target(previous),
    };

    if (!ends) return false;
    if (previous != .async_keyword) return true;
    return parser.kind_at(parser.significant(position + 1)) != .arrow;
}

fn asserts_a_type(parser: *Parser, position: u32) bool {
    assert(position <= parser.count());
    assert(parser.raw.len == parser.tokens.len);

    if (!parser.typed()) return false;
    return parser.word_at(position, "as") or parser.word_at(position, "satisfies");
}

fn is_member_dot(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .dot, .question_dot => true,
        else => false,
    };
}

fn declares_using_of(parser: *Parser, head: u32) bool {
    assert(head <= parser.count() + 2);
    assert(parser.position <= parser.count());

    if (head >= parser.count()) return false;

    var position = head;

    if (parser.kind_at(position) == .await_keyword) position = parser.significant(position + 1);

    if (!parser.word_at(position, "using")) return false;

    const name = parser.significant(position + 1);
    if (parser.kind_at(name) != .of_keyword) return false;

    const after = parser.kind_at(parser.significant(name + 1)) orelse return false;
    return after == .equal or after == .colon;
}

pub fn segments_ahead(parser: *Parser) u32 {
    assert(parser.position <= parser.count());
    assert(parser.raw.len == parser.tokens.len);

    var position = parser.significant(parser.position);
    var segments: u32 = 1;

    for (0..parser.steps()) |_| {
        const after = parser.significant(position + 1);
        if (parser.kind_at(after) != .dot) break;

        const next = parser.significant(after + 1);
        if (!is_property_name(parser.kind_at(next) orelse .error_token)) break;

        position = next;
        segments += 1;
    }

    assert(segments <= parser.steps() + 1);

    return segments;
}

pub fn mapped_modifier_ahead(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.significant_next <= parser.count());

    const signed = parser.at(.minus) or parser.at(.plus);
    if (!signed) return false;
    if (!parser.word_at(parser.ahead_position(1), "readonly")) return false;
    return parser.ahead(2) == .bracket_open;
}

pub fn readonly_index_ahead(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.significant_next <= parser.count());

    if (!parser.word("readonly")) return false;
    if (parser.ahead(1) != .bracket_open) return false;
    if (!is_name(parser.kind_at(parser.ahead_position(2)) orelse .error_token)) return false;

    const kind = parser.kind_at(parser.ahead_position(3)) orelse return false;
    return kind == .colon or kind == .in_keyword;
}

pub fn index_signature_ahead(parser: *Parser) bool {
    assert(parser.at(.bracket_open));
    assert(parser.position <= parser.count());

    const position = parser.ahead_position(1);
    if (!is_name(parser.kind_at(position) orelse .error_token)) return false;

    const kind = parser.kind_at(parser.significant(position + 1)) orelse return false;
    return kind == .colon or kind == .in_keyword;
}

pub fn index_parameter_ahead(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.significant_next <= parser.count());

    if (!parser.at(.comma)) return false;
    if (!is_name(parser.ahead(1) orelse .error_token)) return false;
    return parser.ahead(2) == .colon;
}

pub fn index_signature_at(parser: *Parser, bracket: u32) bool {
    assert(bracket < parser.count());
    assert(parser.raw[bracket] == .bracket_open);

    const position = parser.significant(bracket + 1);
    if (!is_name(parser.kind_at(position) orelse .error_token)) return false;
    return parser.kind_at(parser.significant(position + 1)) == .colon;
}

pub fn mapped_ahead(parser: *Parser) bool {
    assert(parser.position <= parser.count());
    assert(parser.significant_next <= parser.count());

    const position = parser.significant(parser.position);
    if (!is_name(parser.kind_at(position) orelse .error_token)) return false;
    return parser.kind_at(parser.significant(position + 1)) == .in_keyword;
}

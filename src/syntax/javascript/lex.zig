const std = @import("std");
const assert = std.debug.assert;
const Language = @import("../language.zig").Language;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const primitives = @import("../lex.zig").primitives;
const scan = @import("../../text.zig").scan;
const unicode = @import("../../text.zig").unicode;
const Dialect = @import("dialect.zig").Dialect;
const Goal = @import("dialect.zig").Goal;
const Kind = @import("kind.zig").Kind;
const is_name = @import("expression.zig").is_name;
const jsx = @import("lex/jsx.zig");
pub const template = @import("lex/template.zig");

pub const Mode = enum {
    code,
    jsx_children,
    jsx_closing,
    jsx_expression,
    jsx_opening,
    jsx_type_arguments,
    substitution,
    template,
};

const BraceBody = enum(u3) {
    block,
    class_body,
    enum_body,
    export_import,
    interface_body,
    object,
    try_block,
};

const BraceEntry = struct {
    body: BraceBody = .block,
    group_depth: u16 = 0,
    is_value: bool = false,
};

const Frame = struct {
    angle_depth: u16 = 0,
    depth: u16 = 0,
    mode: Mode,
};

const Scanned = struct {
    kind: Kind,
    end: u32,
    coarse: ?Token.Kind = null,
};

pub const Slash = struct {
    offset: u32,
    regex: bool,
};

pub const MalformedReason = enum(u8) {
    expected_exponent_digits = 1,
    expected_radix_digits,
    identifier_after_number,
    invalid_bigint,
    invalid_hex_escape,
    invalid_identifier_escape,
    invalid_radix_digit,
    invalid_unicode_escape,
    non_octal_decimal_escape,
    numeric_separator_consecutive,
    numeric_separator_invalid,
    numeric_separator_leading,
    numeric_separator_trailing,
    octal_escape_in_template,
    unexpected_character,
    unexpected_hash,
    unexpected_jsx_gt,
    unexpected_jsx_rbrace,
    unicode_code_point_out_of_bounds,
    unterminated_block_comment,
    unterminated_jsx,
    unterminated_regex,
    unterminated_string,
    unterminated_template,

    pub fn message(reason: MalformedReason) []const u8 {
        const text: []const u8 = switch (reason) {
            .expected_exponent_digits => "Expected digits in exponent",
            .expected_radix_digits => "Expected digits after radix prefix",
            .identifier_after_number => "Identifier directly after number",
            .invalid_bigint => "Invalid BigInt literal",
            .invalid_hex_escape => "Invalid hexadecimal escape sequence",
            .invalid_identifier_escape => "Invalid Unicode escape sequence",
            .invalid_radix_digit => "Invalid digit for radix",
            .invalid_unicode_escape => "Invalid Unicode escape sequence",
            .non_octal_decimal_escape => "Non-octal decimal escapes are not allowed in templates",
            .numeric_separator_consecutive => "Only one underscore is allowed as numeric separator",
            .numeric_separator_invalid => "Numeric separators are only allowed between two digits",
            .numeric_separator_leading => "Numeric separators are not allowed after leading zero",
            .numeric_separator_trailing => "Numeric separators are not allowed at end of number",
            .octal_escape_in_template => "Octal escape sequences are not allowed in templates",
            .unexpected_character => "Unexpected character",
            .unexpected_hash => "Unexpected '#' outside private identifier",
            .unexpected_jsx_gt => "Unexpected '>' in JSX text",
            .unexpected_jsx_rbrace => "Unexpected '}' in JSX text",
            .unicode_code_point_out_of_bounds => "Unicode code point out of bounds",
            .unterminated_block_comment => "Unterminated block comment",
            .unterminated_jsx => "Unterminated JSX contents",
            .unterminated_regex => "Unterminated regular expression",
            .unterminated_string => "Unterminated string literal",
            .unterminated_template => "Unterminated template literal",
        };

        assert(text.len > 0);
        assert(std.ascii.isUpper(text[0]));

        return text;
    }

    pub fn of_u8(code: u8) ?MalformedReason {
        const count = @typeInfo(MalformedReason).@"enum".field_names.len;

        if (code == 0) return null;
        if (code > count) return null;
        return @fromBackingInt(code);
    }
};

pub const Malformed = struct {
    offset: u32,
    reason: MalformedReason,
};

pub const Lexer = struct {
    brace_depth: u32,
    braces: [brace_depth_max]BraceEntry,
    closed_brace: BraceEntry,
    closed_head: bool,
    coarse_previous: Token.Kind,
    depth: u32,
    dialect: Dialect,
    goal: Goal,
    group_depth: u32,
    group_heads: [group_depth_max]bool,
    head_named: bool,
    offset: u32,
    previous: ?Kind,
    slashes: []const Slash,
    source: []const u8,
    stack: [frame_depth_max]Frame,
    tokens: *Tokens,
    update_postfix: bool,

    pub fn run(lexer: *Lexer) error{Truncated}!void {
        assert(lexer.depth == 1);
        assert(lexer.offset <= lexer.source.len);

        for (0..step_max) |_| {
            if (lexer.offset >= lexer.source.len) return;

            assert(lexer.depth > 0);

            const before = lexer.offset;

            switch (lexer.stack[lexer.depth - 1].mode) {
                .code, .jsx_expression, .jsx_type_arguments, .substitution => try lexer.code_step(),
                .jsx_children => try jsx.children_step(lexer),
                .jsx_closing => try jsx.tag_step(lexer, .jsx_closing),
                .jsx_opening => try jsx.tag_step(lexer, .jsx_opening),
                .template => try template.chars_step(lexer),
            }

            assert(lexer.offset > before);
        }

        return error.Truncated;
    }

    pub fn push(lexer: *Lexer, kind: Kind, end: u32) error{Truncated}!void {
        assert(kind.is_token());
        assert(end > lexer.offset);
        assert(end <= lexer.source.len);

        return lexer.push_coarse(kind, Kind.token_kind(kind), end);
    }

    pub fn push_coarse(
        lexer: *Lexer,
        kind: Kind,
        coarse: Token.Kind,
        end: u32,
    ) error{Truncated}!void {
        const offset = lexer.offset;

        assert(kind.is_token());
        assert(end > offset);

        const updates = kind == .minus_minus or kind == .plus_plus;

        if (updates) {
            lexer.update_postfix = lexer.value_ended() and !lexer.line_break_since_previous(offset);
        }

        try lexer.tokens.push(lexer.source, .{
            .offset = offset,
            .length = end - offset,
            .kind = coarse,
            .code = kind.to_u16(),
        });

        lexer.offset = end;

        switch (kind) {
            .bracket_open, .paren_open => lexer.group_push(),
            .bracket_close, .paren_close => lexer.group_pop(),
            else => {},
        }

        if (kind == .comment) return;
        if (coarse == .comment) return;
        if (lexer.keeps_previous(kind)) return;

        lexer.head_named = lexer.names_a_head(kind, coarse);
        lexer.previous = kind;
        lexer.coarse_previous = coarse;

        if (kind == .jsx_tag_end_self) lexer.coarse_previous = .{ .punctuation = .greater };
    }

    fn group_pop(lexer: *Lexer) void {
        lexer.closed_head = false;

        if (lexer.group_depth == 0) return;

        lexer.group_depth -= 1;

        assert(lexer.group_depth < lexer.source.len);

        if (lexer.group_depth >= group_depth_max) return;

        lexer.closed_head = lexer.group_heads[lexer.group_depth];
    }

    fn group_push(lexer: *Lexer) void {
        assert(lexer.group_depth < lexer.source.len);

        if (lexer.group_depth < group_depth_max) {
            lexer.group_heads[lexer.group_depth] = lexer.head_named;
        }

        lexer.group_depth += 1;

        assert(lexer.group_depth > 0);
    }

    fn names_a_head(lexer: *const Lexer, kind: Kind, coarse: Token.Kind) bool {
        assert(kind.is_token());
        assert(coarse != .comment);

        return switch (kind) {
            .await_keyword => lexer.head_named and lexer.previous == .for_keyword,
            .for_keyword, .if_keyword, .while_keyword, .with_keyword => coarse != .identifier,
            else => false,
        };
    }

    fn keeps_previous(lexer: *const Lexer, kind: Kind) bool {
        if (!lexer.dialect.typed()) return false;
        if (kind != .bang) return false;
        if (divides_word(lexer.previous)) return true;
        return divides(lexer.coarse_previous);
    }

    pub fn open(lexer: *Lexer, mode: Mode) error{Truncated}!void {
        if (lexer.depth >= frame_depth_max) return error.Truncated;

        lexer.stack[lexer.depth] = .{ .mode = mode };
        lexer.depth += 1;

        switch (mode) {
            .jsx_expression, .substitution => {
                lexer.previous = .brace_open;
                lexer.coarse_previous = .{ .punctuation = .bracket_open };
            },
            else => {},
        }

        assert(lexer.depth <= frame_depth_max);
    }

    pub fn close(lexer: *Lexer) void {
        assert(lexer.depth > 1);

        lexer.depth -= 1;

        assert(lexer.depth > 0);
    }

    pub fn top(lexer: *Lexer) *Frame {
        assert(lexer.depth > 0);

        return &lexer.stack[lexer.depth - 1];
    }

    fn code_step(lexer: *Lexer) error{Truncated}!void {
        const source = lexer.source;
        const offset = lexer.offset;
        const typed = lexer.dialect.typed();

        assert(offset < source.len);

        const blank = whitespace_end(source, offset, typed);

        if (blank > offset) {
            lexer.offset = blank;

            return;
        }

        const frame = lexer.top();

        switch (source[offset]) {
            '{' => {
                const information = lexer.classify_brace_open();

                lexer.brace_push(information);
                frame.depth += 1;

                return lexer.push(.brace_open, offset + 1);
            },
            '}' => return lexer.brace_close_step(frame),
            '`' => {
                try lexer.push(.template_start, offset + 1);

                return lexer.open(.template);
            },
            '<' => if (frame.mode == .jsx_type_arguments) {
                if (frame.angle_depth == std.math.maxInt(u16)) return error.Truncated;

                frame.angle_depth += 1;

                return lexer.push(.less, offset + 1);
            } else if (lexer.dialect.allows_jsx()) {
                const jsx_start = lexer.slash_forced(offset) orelse lexer.jsx_opens(offset);

                if (jsx_start) {
                    try lexer.push(.jsx_tag_start, offset + 1);

                    return lexer.open(.jsx_opening);
                }
            } else {},
            '>' => if (frame.mode == .jsx_type_arguments) {
                try lexer.push(.greater, offset + 1);

                assert(frame.angle_depth > 0);

                frame.angle_depth -= 1;

                if (frame.angle_depth == 0) lexer.close();

                return;
            },
            else => {},
        }

        const scanned = lexer.scanned_of(source[offset]);

        assert(scanned.end > offset);
        assert(scanned.end <= source.len);

        if (is_word(scanned.kind)) return lexer.push_word(scanned);
        if (scanned.coarse) |coarse| return lexer.push_coarse(scanned.kind, coarse, scanned.end);
        return lexer.push(scanned.kind, scanned.end);
    }

    fn brace_push(lexer: *Lexer, information: BraceEntry) void {
        assert(lexer.brace_depth < std.math.maxInt(u32));

        if (lexer.brace_depth < brace_depth_max) lexer.braces[lexer.brace_depth] = information;

        lexer.brace_depth += 1;

        assert(lexer.brace_depth > 0);
    }

    fn brace_pop(lexer: *Lexer) BraceEntry {
        assert(lexer.brace_depth > 0);

        lexer.brace_depth -= 1;

        if (lexer.brace_depth < brace_depth_max) return lexer.braces[lexer.brace_depth];
        return .{};
    }

    fn enclosing_brace(lexer: *const Lexer) ?BraceEntry {
        if (lexer.brace_depth == 0) return null;
        if (lexer.brace_depth > brace_depth_max) return .{};
        return lexer.braces[lexer.brace_depth - 1];
    }

    fn enclosing_at_top_group(lexer: *const Lexer) ?BraceBody {
        const entry = lexer.enclosing_brace() orelse return null;
        if (lexer.group_depth != entry.group_depth) return null;
        if (lexer.embeds_expression()) return null;
        return entry.body;
    }

    fn brace_close_step(lexer: *Lexer, frame: *Frame) error{Truncated}!void {
        const offset = lexer.offset;

        assert(lexer.source[offset] == '}');

        if (frame.depth > 0) {
            frame.depth -= 1;
            lexer.closed_brace = lexer.brace_pop();

            return lexer.push(.brace_close, offset + 1);
        }

        lexer.closed_brace = .{};

        try lexer.push(.brace_close, offset + 1);

        if (frame.mode != .code) lexer.close();
    }

    fn classify_brace_open(lexer: *const Lexer) BraceEntry {
        const group: u16 = @intCast(@min(lexer.group_depth, std.math.maxInt(u16)));

        assert(lexer.depth > 0);

        if (lexer.previous == .try_keyword) {
            return .{ .body = .try_block, .group_depth = group, .is_value = false };
        }

        if (lexer.previous == .arrow) {
            return .{ .body = .block, .group_depth = group, .is_value = false };
        }

        const pattern = switch (lexer.previous orelse .semicolon) {
            .const_keyword, .let_keyword, .var_keyword => true,
            else => false,
        };

        if (pattern) {
            return .{ .body = .object, .group_depth = group, .is_value = false };
        }

        const colon_block = lexer.previous == .colon and lexer.colon_opens_block();

        if (colon_block) {
            return .{ .body = .block, .group_depth = group, .is_value = false };
        }

        const embedded = lexer.previous == .brace_open and lexer.embeds_expression();
        const valued = embedded or opens_a_value(lexer.previous);
        const typed = lexer.dialect.typed();

        if (valued) {
            const type_alias = typed and lexer.previous == .equal and lexer.header_is_type_alias();

            if (type_alias) {
                return .{ .body = .interface_body, .group_depth = group, .is_value = false };
            }

            const void_return = typed and
                lexer.previous == .void_keyword and
                lexer.void_ends_return_type();

            if (void_return) {
                return lexer.classify_header_brace(group);
            }

            return .{ .body = .object, .group_depth = group, .is_value = true };
        }

        if (lexer.brace_opens_export_import()) {
            return .{ .body = .export_import, .group_depth = group, .is_value = false };
        }

        const header = lexer.classify_header_brace(group);
        if (typed) return header;
        if (header.body != .block) return header;
        if (!closes_an_angle(lexer.previous)) return header;
        return .{ .body = .object, .group_depth = group, .is_value = true };
    }

    fn embeds_expression(lexer: *const Lexer) bool {
        assert(lexer.depth > 0);
        assert(lexer.depth <= frame_depth_max);

        const frame = lexer.stack[lexer.depth - 1];
        if (frame.depth > 0) return false;
        return frame.mode == .jsx_expression or frame.mode == .substitution;
    }

    fn colon_opens_block(lexer: *const Lexer) bool {
        const held = lexer.tokens.slice();

        assert(lexer.previous == .colon);
        assert(lexer.depth > 0);

        const colon = coded_before(held, held.len) orelse return false;
        return lexer.colon_opens_statement(colon);
    }

    fn colon_opens_statement(lexer: *const Lexer, colon: usize) bool {
        const held = lexer.tokens.slice();

        assert(colon < held.len);
        assert(Kind.of_u16(held[colon].code) == .colon);

        if (lexer.enclosing_brace()) |entry| {
            if (lexer.group_depth > entry.group_depth) return false;

            const block_body = entry.body == .block or entry.body == .try_block;
            if (!block_body) return false;
        } else if (lexer.group_depth > 0) {
            return false;
        } else {}

        const before = coded_before(held, colon) orelse return false;
        const before_kind = Kind.of_u16(held[before].code) orelse return false;
        if (before_kind == .default_keyword) return true;

        if (is_name(before_kind)) {
            const lead = coded_before(held, before) orelse return true;
            const lead_kind = Kind.of_u16(held[lead].code) orelse return false;

            switch (lead_kind) {
                .brace_open, .brace_close, .semicolon => return true,
                .colon => return !ternary_open_in_group(held, colon),
                .else_keyword, .do_keyword => return true,
                .paren_close => return lexer.paren_heads_statement_at(lead),
                else => {},
            }

            if (contains_line_terminator(lexer.source[held[lead].end()..held[before].offset])) {
                return switch (lead_kind) {
                    .question, .var_keyword, .let_keyword, .const_keyword, .equal, .comma => false,
                    .paren_open => false,
                    else => true,
                };
            }
        }

        return lexer.colon_closes_case(colon);
    }

    fn colon_closes_case(lexer: *const Lexer, colon: usize) bool {
        const held = lexer.tokens.slice();

        assert(colon < held.len);
        assert(Kind.of_u16(held[colon].code) == .colon);

        var index = colon;
        var depth: u32 = 0;
        var ternaries: u32 = 0;

        for (0..header_scan_max) |_| {
            index = coded_before(held, index) orelse return false;

            const kind = Kind.of_u16(held[index].code) orelse return false;

            if (depth > 0) {
                switch (kind) {
                    .brace_close, .bracket_close, .paren_close => depth += 1,
                    .brace_open, .bracket_open, .paren_open, .substitution_start => depth -= 1,
                    else => {},
                }

                continue;
            }

            switch (kind) {
                .brace_close, .bracket_close, .paren_close => depth = 1,
                .case_keyword => return true,
                .colon => ternaries += 1,
                .question => {
                    if (ternaries == 0) return false;

                    ternaries -= 1;
                },
                .brace_open, .substitution_start, .semicolon, .equal => return false,
                .var_keyword, .let_keyword, .const_keyword, .return_keyword => return false,
                else => {},
            }
        }

        return false;
    }

    fn brace_opens_export_import(lexer: *const Lexer) bool {
        const held = lexer.tokens.slice();
        const previous = lexer.previous orelse return false;

        if (previous == .export_keyword) return true;
        if (previous == .import_keyword) return true;

        const last = coded_before(held, held.len) orelse return false;
        const text_last = held[last].text(lexer.source);
        const type_word = previous == .identifier and std.mem.eql(u8, text_last, "type");

        if (type_word) {
            const before = coded_before(held, last) orelse return false;
            const kind = Kind.of_u16(held[before].code) orelse return false;
            return kind == .export_keyword or kind == .import_keyword;
        }

        if (previous == .comma) {
            const name = coded_before(held, last) orelse return false;
            const lead = coded_before(held, name) orelse return false;
            const lead_kind = Kind.of_u16(held[lead].code) orelse return false;
            if (lead_kind == .import_keyword) return true;
            if (lead_kind != .identifier) return false;
            if (!std.mem.eql(u8, held[lead].text(lexer.source), "type")) return false;

            const root = coded_before(held, lead) orelse return false;
            return Kind.of_u16(held[root].code) == .import_keyword;
        }

        return false;
    }

    fn header_is_type_alias(lexer: *const Lexer) bool {
        const held = lexer.tokens.slice();
        const equal_index = coded_before(held, held.len) orelse return false;

        assert(Kind.of_u16(held[equal_index].code) == .equal);

        var index = equal_index;
        var angle_depth: u32 = 0;

        for (0..header_scan_max) |_| {
            index = coded_before(held, index) orelse return false;

            const kind = Kind.of_u16(held[index].code) orelse return false;

            if (angle_depth > 0) {
                if (kind == .greater) angle_depth += 1;
                if (kind == .less) angle_depth -= 1;

                continue;
            }

            if (kind == .greater) {
                angle_depth = 1;

                continue;
            }

            if (kind != .identifier) return false;

            const before = coded_before(held, index) orelse return false;
            return held[before].is_keyword(.other) and
                std.mem.eql(u8, held[before].text(lexer.source), "type");
        }

        return false;
    }

    fn void_ends_return_type(lexer: *const Lexer) bool {
        const held = lexer.tokens.slice();
        const void_at = coded_before(held, held.len) orelse return false;

        assert(lexer.dialect.typed());
        assert(Kind.of_u16(held[void_at].code) == .void_keyword);

        var angles: u32 = 0;
        var colons: u32 = 0;
        var depth: u32 = 0;
        var index = void_at;

        for (0..type_scan_max) |_| {
            index = coded_before(held, index) orelse return false;

            const kind = Kind.of_u16(held[index].code) orelse return false;
            const flat = depth == 0 and angles == 0;

            switch (kind) {
                .brace_close, .bracket_close, .paren_close => depth += 1,
                .brace_open, .bracket_open, .paren_open, .substitution_start => {
                    if (depth == 0) return false;

                    depth -= 1;
                },
                .greater => if (depth == 0) {
                    angles += 1;
                },
                .less => if (depth == 0) {
                    if (angles == 0) return false;

                    angles -= 1;
                },
                .semicolon => if (depth == 0) return false,
                .question => if (flat) {
                    if (colons == 0) return false;

                    colons -= 1;
                },
                .colon => if (flat) {
                    if (colons > 0) {
                        colons += 1;
                    } else if (ternary_open_in_group(held, index)) {
                        colons += 1;
                    } else {
                        return colon_opens_return_type(held, index);
                    }
                },
                .equal, .comma, .return_keyword, .throw_keyword => if (flat) return false,
                .yield_keyword, .await_keyword, .if_keyword, .while_keyword => {
                    if (flat) return false;
                },
                .for_keyword, .switch_keyword, .do_keyword, .else_keyword => {
                    if (flat) return false;
                },
                .var_keyword, .let_keyword, .const_keyword, .case_keyword => {
                    if (flat) return false;
                },
                else => {},
            }
        }

        return false;
    }

    fn classify_header_brace(lexer: *const Lexer, group: u16) BraceEntry {
        const held = lexer.tokens.slice();
        var index = held.len;
        var depth: u32 = 0;

        assert(lexer.depth > 0);
        assert(group <= lexer.group_depth);

        for (0..header_scan_max) |_| {
            index = coded_before(held, index) orelse break;

            const kind = Kind.of_u16(held[index].code) orelse break;

            if (depth > 0) {
                switch (kind) {
                    .brace_close, .bracket_close, .paren_close => depth += 1,
                    .brace_open, .bracket_open, .paren_open, .substitution_start => depth -= 1,
                    else => {},
                }

                continue;
            }

            switch (kind) {
                .brace_close => {
                    if (lexer.line_break_follows(held, index)) break;

                    depth = 1;
                },
                .bracket_close, .paren_close => depth = 1,
                .brace_open, .bracket_open, .paren_open, .substitution_start => break,
                .semicolon, .arrow, .equal => break,
                .if_keyword, .while_keyword, .for_keyword, .switch_keyword => break,
                .catch_keyword, .finally_keyword, .else_keyword, .do_keyword => break,
                .with_keyword, .static_keyword, .return_keyword, .const_keyword => break,
                .let_keyword, .var_keyword => break,
                .class_keyword => {
                    if (names_a_method(held, index)) continue;

                    const is_value = lexer.token_opens_expression(held, index);
                    return .{ .body = .class_body, .group_depth = group, .is_value = is_value };
                },
                .function_keyword => {
                    const is_value = lexer.function_opens_expression(held, index);
                    return .{ .body = .block, .group_depth = group, .is_value = is_value };
                },
                .identifier => {
                    if (!lexer.heads_a_body(held, index)) continue;

                    const word = held[index].text(lexer.source);

                    if (std.mem.eql(u8, word, "interface")) {
                        return .{
                            .body = .interface_body,
                            .group_depth = group,
                            .is_value = false,
                        };
                    }

                    if (std.mem.eql(u8, word, "enum")) {
                        return .{ .body = .enum_body, .group_depth = group, .is_value = false };
                    }
                },
                else => {},
            }
        }

        return .{ .body = .block, .group_depth = group, .is_value = false };
    }

    fn heads_a_body(lexer: *const Lexer, held: []const Token, index: usize) bool {
        assert(index < held.len);
        assert(held[index].end() <= lexer.offset);

        if (!lexer.dialect.typed()) return false;

        for (held[index + 1 ..]) |token| {
            if (token.kind == .comment) continue;

            const kind = Kind.of_u16(token.code) orelse return false;

            return is_word(kind);
        }

        return false;
    }

    fn line_break_follows(lexer: *const Lexer, held: []const Token, index: usize) bool {
        assert(index < held.len);
        assert(held[index].end() <= lexer.offset);

        const end = if (index + 1 < held.len) held[index + 1].offset else lexer.offset;

        assert(end >= held[index].end());

        return contains_line_terminator(lexer.source[held[index].end()..end]);
    }

    fn token_opens_expression(lexer: *const Lexer, held: []const Token, index: usize) bool {
        assert(index < held.len);
        assert(lexer.source.len <= std.math.maxInt(u32));

        const before = coded_before(held, index) orelse return false;
        return lexer.token_precedes_expression(held, .{ .before = before, .index = index });
    }

    fn token_precedes_expression(
        lexer: *const Lexer,
        held: []const Token,
        options: struct { before: usize, index: usize },
    ) bool {
        assert(options.before < options.index);
        assert(options.index < held.len);

        const kind = Kind.of_u16(held[options.before].code) orelse return false;
        if (kind == .arrow) return true;
        if (kind == .brace_open) return lexer.embeds_expression();
        if (kind == .colon) return !lexer.colon_opens_statement(options.before);

        if (closes_an_angle(kind)) {
            if (!lexer.dialect.typed()) return true;

            const gap = lexer.source[held[options.before].end()..held[options.index].offset];
            return !contains_line_terminator(gap);
        }

        return opens_a_value(kind);
    }

    fn function_opens_expression(lexer: *const Lexer, held: []const Token, index: usize) bool {
        assert(index < held.len);
        assert(lexer.source.len <= std.math.maxInt(u32));

        const before = coded_before(held, index) orelse return false;
        const kind = Kind.of_u16(held[before].code) orelse return false;

        if (kind == .async_keyword) {
            const lead = coded_before(held, before) orelse return false;
            return lexer.token_precedes_expression(held, .{ .before = lead, .index = before });
        }

        return lexer.token_precedes_expression(held, .{ .before = before, .index = index });
    }

    fn jsx_opens(lexer: *const Lexer, offset: u32) bool {
        assert(lexer.source[offset] == '<');
        assert(lexer.dialect.allows_jsx());

        const typed = lexer.dialect.typed();

        if (lexer.previous) |previous| {
            const typed_header = typed and previous != .equal and
                jsx.function_type_at(lexer.source, offset);
            if (typed_header) return false;

            const joined_less = typed and previous == .less and lexer.adjacent_to_previous(offset);
            if (joined_less) return false;

            const generic_header = typed and lexer.opens_generic_header(previous);
            if (generic_header) return false;

            if (previous == .brace_close) {
                if (lexer.closed_brace.is_value) return false;
            }

            const statement_paren = previous == .paren_close and lexer.closed_head;
            const ended_line = lexer.line_break_since_previous(offset) and
                lexer.statement_ended_for_jsx();
            const starts_statement = statement_paren or ended_line;

            if (starts_statement) {
                return jsx.opens_at(lexer.source, offset, .{ .previous = null, .typed = typed });
            }

            if (lexer.coarse_previous == .identifier) return false;

            const suspended = previous == .await_keyword or previous == .yield_keyword;

            if (suspended) {
                if (!jsx.looks_like_tag(lexer.source, offset, typed)) return false;
            }
        }

        return jsx.opens_at(lexer.source, offset, .{ .previous = lexer.previous, .typed = typed });
    }

    fn adjacent_to_previous(lexer: *const Lexer, offset: u32) bool {
        assert(offset <= lexer.source.len);
        assert(lexer.previous != null);

        const held = lexer.tokens.slice();
        const last = coded_before(held, held.len) orelse return false;

        return held[last].end() == offset;
    }

    fn opens_generic_header(lexer: *const Lexer, previous: Kind) bool {
        assert(lexer.dialect.typed());

        if (previous == .class_keyword) return true;
        if (previous == .function_keyword) return true;
        if (previous != .star) return false;

        const held = lexer.tokens.slice();
        const star = coded_before(held, held.len) orelse return false;
        const before = coded_before(held, star) orelse return false;
        return Kind.of_u16(held[before].code) == .function_keyword;
    }

    fn paren_heads_statement_at(lexer: *const Lexer, paren_close: usize) bool {
        const held = lexer.tokens.slice();

        assert(paren_close < held.len);
        assert(Kind.of_u16(held[paren_close].code) == .paren_close);

        var index = paren_close;
        var depth: u32 = 1;

        for (0..held.len) |_| {
            index = coded_before(held, index) orelse return false;

            const kind = Kind.of_u16(held[index].code) orelse return false;

            if (kind == .paren_close) {
                depth += 1;

                continue;
            }

            if (kind != .paren_open) continue;

            depth -= 1;

            if (depth > 0) continue;

            const before = coded_before(held, index) orelse return false;
            const head = Kind.of_u16(held[before].code) orelse return false;

            if (head == .await_keyword) {
                const earlier = coded_before(held, before) orelse return false;
                return Kind.of_u16(held[earlier].code) == .for_keyword;
            }

            return switch (head) {
                .for_keyword, .if_keyword, .while_keyword, .with_keyword => true,
                else => false,
            };
        }

        return false;
    }

    fn line_break_since_previous(lexer: *const Lexer, offset: u32) bool {
        assert(offset <= lexer.source.len);

        const held = lexer.tokens.slice();
        const last = coded_before(held, held.len) orelse return false;
        const start = held[last].end();

        assert(start <= offset);

        return contains_line_terminator(lexer.source[start..offset]);
    }

    fn statement_ended_for_jsx(lexer: *const Lexer) bool {
        const held = lexer.tokens.slice();
        const typed = lexer.dialect.typed();
        var index = held.len;
        var depth: u32 = 0;
        var saw_equal = false;
        var saw_comma = false;
        var saw_from = false;

        assert(lexer.source.len <= std.math.maxInt(u32));

        for (0..header_scan_max) |_| {
            index = coded_before(held, index) orelse break;

            const kind = Kind.of_u16(held[index].code) orelse break;

            if (depth > 0) {
                switch (kind) {
                    .brace_close, .bracket_close, .paren_close => depth += 1,
                    .brace_open, .bracket_open, .paren_open, .substitution_start => depth -= 1,
                    else => {},
                }

                continue;
            }

            switch (kind) {
                .brace_close, .bracket_close, .paren_close => depth = 1,
                .brace_open, .bracket_open, .paren_open, .substitution_start, .semicolon => break,
                .equal => if (!saw_comma) {
                    saw_equal = true;
                },
                .comma => saw_comma = true,
                .import_keyword => return true,
                .export_keyword => return saw_from,
                .let_keyword, .var_keyword, .const_keyword => return !saw_equal,
                .identifier => {
                    const word = held[index].text(lexer.source);
                    if (std.mem.eql(u8, word, "from")) saw_from = true;

                    const typed_keyword = typed and held[index].is_keyword(.other);

                    if (typed_keyword) {
                        if (std.mem.eql(u8, word, "declare")) return true;
                        if (std.mem.eql(u8, word, "type")) return true;
                    }
                },
                else => {},
            }
        }

        return false;
    }

    fn push_word(lexer: *Lexer, scanned: Scanned) error{Truncated}!void {
        const offset = lexer.offset;

        assert(is_word(scanned.kind));
        assert(scanned.end > offset);

        const coarse = if (scanned.kind == .private_identifier)
            Token.Kind.identifier
        else
            lexer.word_coarse(.{ .offset = offset, .end = scanned.end });

        return lexer.push_coarse(scanned.kind, coarse, scanned.end);
    }

    fn greater_scanned(lexer: *const Lexer) Scanned {
        const source = lexer.source;
        const offset = lexer.offset;

        assert(offset < source.len);
        assert(source[offset] == '>');

        const typed = lexer.dialect.typed();
        if (!typed) return operator_scanned(source, offset, typed, lexer.goal);

        const closers = greater_run(source, offset);
        const after = offset + closers;
        const single: Scanned = .{ .kind = .greater, .end = offset + 1 };
        const compound = operator_scanned(source, offset, typed, lexer.goal);

        assert(closers > 0);

        if (std.mem.startsWith(u8, source[after..], "=>")) return single;
        if (scan.byte_at(source, after) != '=') return compound;
        if (scan.byte_at(source, after + 1) == '=') return compound;
        if (lexer.type_closed(closers)) return single;
        return compound;
    }

    fn type_closed(lexer: *const Lexer, closers: u32) bool {
        assert(closers > 0);
        assert(lexer.dialect.typed());

        const held = lexer.tokens.slice();
        var angles = closers;
        var depth: u32 = 0;
        var index = held.len;

        for (0..type_scan_max) |_| {
            if (index == 0) return false;

            index -= 1;

            const kind = Kind.of_u16(held[index].code) orelse return false;

            switch (kind) {
                .brace_close, .bracket_close, .paren_close => depth += 1,
                .brace_open, .bracket_open, .paren_open, .substitution_start => {
                    if (depth == 0) return false;

                    depth -= 1;
                },
                .greater => if (depth == 0) {
                    angles += 1;
                },
                .less => if (depth == 0) {
                    angles -= 1;

                    if (angles == 0) return lexer.type_headed(index);
                },
                .semicolon => if (depth == 0) return false,
                else => {},
            }
        }

        return false;
    }

    fn type_headed(lexer: *const Lexer, angle: usize) bool {
        const held = lexer.tokens.slice();

        assert(angle < held.len);
        assert(lexer.source.len <= std.math.maxInt(u32));

        if (coded_before(held, angle)) |name| {
            if (held[name].kind == .identifier) {
                if (coded_before(held, name)) |lead| {
                    if (std.mem.eql(u8, held[lead].text(lexer.source), "type")) return true;
                }
            }
        }

        var angles: u32 = 0;
        var depth: u32 = 0;
        var index = angle;

        for (0..type_scan_max) |_| {
            if (index == 0) return false;

            index -= 1;

            if (held[index].kind == .comment) continue;

            const kind = Kind.of_u16(held[index].code) orelse return false;
            const flat = depth == 0 and angles == 0;

            switch (kind) {
                .brace_close, .bracket_close, .paren_close => depth += 1,
                .brace_open, .bracket_open, .paren_open, .substitution_start => {
                    if (depth == 0) return false;

                    depth -= 1;
                },
                .greater => if (depth == 0) {
                    angles += 1;
                },
                .less => if (depth == 0) {
                    if (angles == 0) return false;

                    angles -= 1;
                },
                .equal, .semicolon => if (flat) return false,
                .extends_keyword => if (flat) {
                    return extends_in_type_parameters(held, index);
                },
                .colon => if (flat) {
                    return lexer.colon_opens_type(index);
                },
                else => {},
            }
        }

        return false;
    }

    fn colon_opens_type(lexer: *const Lexer, colon: usize) bool {
        const held = lexer.tokens.slice();

        assert(colon < held.len);
        assert(Kind.of_u16(held[colon].code) == .colon);

        const marked = coded_before(held, colon) orelse return false;
        const marked_kind = Kind.of_u16(held[marked].code) orelse return false;
        const optional = marked_kind == .question or marked_kind == .bang;
        const bound = if (optional) coded_before(held, marked) orelse return false else marked;
        const target = type_target_start(held, bound) orelse return false;
        const binder = coded_before(held, target) orelse return false;
        const binder_kind = Kind.of_u16(held[binder].code) orelse return false;

        if (binder_kind == .dot_dot_dot) return true;
        if (binder_kind == .paren_open) return true;

        if (binder_kind == .comma) {
            if (paren_enclosed(held, binder)) return !ternary_open_in_group(held, binder);
            return declaration_list_before(lexer.source, held, binder);
        }

        const binder_text = held[binder].text(lexer.source);
        if (std.mem.eql(u8, binder_text, "using")) return true;

        for (annotation_binders) |word| {
            if (std.mem.eql(u8, binder_text, word)) return true;
        }

        if (lexer.enclosing_at_top_group() == .class_body) {
            return !ternary_open_in_group(held, target);
        }

        return false;
    }

    fn slash_scanned(lexer: *const Lexer) Scanned {
        const source = lexer.source;
        const offset = lexer.offset;

        assert(offset < source.len);
        assert(source[offset] == '/');

        const next = scan.byte_at(source, offset + 1);
        if (next == '/') return .{ .kind = .comment, .end = line_end(source, offset) };

        if (next == '*') {
            if (comment_block_scan(source, offset)) |end| {
                return .{ .kind = .comment, .end = end };
            }

            return .{ .kind = .error_token, .end = @intCast(source.len), .coarse = .comment };
        }

        const regex = lexer.slash_forced(offset) orelse lexer.slash_opens_regex(offset);
        const operator = operator_scanned(source, offset, lexer.dialect.typed(), lexer.goal);
        if (!regex) return operator;

        const end = regex_scan(source, offset) orelse return operator;

        assert(end > offset + 1);

        return .{ .kind = .regex, .end = end };
    }

    fn slash_forced(lexer: *const Lexer, offset: u32) ?bool {
        assert(offset < lexer.source.len);
        assert(lexer.slashes.len <= slash_count_max);

        for (lexer.slashes) |slash| {
            if (slash.offset == offset) return slash.regex;
        }

        return null;
    }

    fn slash_opens_regex(lexer: *const Lexer, offset: u32) bool {
        const source = lexer.source;

        assert(offset < source.len);
        assert(source[offset] == '/');

        if (offset > 0) {
            if (source[offset - 1] == '<') return false;
        }

        return !lexer.value_ended();
    }

    fn value_ended(lexer: *const Lexer) bool {
        assert(lexer.coarse_previous != .comment);
        assert(lexer.offset <= lexer.source.len);

        if (divides_word(lexer.previous)) return true;

        const previous = lexer.previous orelse return divides(lexer.coarse_previous);

        return switch (previous) {
            .brace_close => lexer.closed_brace.is_value,
            .minus_minus, .plus_plus => lexer.update_postfix,
            .paren_close => !lexer.closed_head,
            else => divides(lexer.coarse_previous),
        };
    }

    fn scanned_of(lexer: *const Lexer, byte: u8) Scanned {
        const source = lexer.source;
        const offset = lexer.offset;

        assert(offset < source.len);
        assert(source[offset] == byte);

        return switch (byte) {
            '0'...'9' => number_scanned(source, offset),
            'A'...'Z', 'a'...'z', '_', '$' => word_scanned(source, offset),
            '"', '\'' => string_scanned(source, offset, byte),
            '#' => hash_scanned(source, offset),
            '-', '<' => lexer.html_comment_scanned(offset),
            '.' => dot_scanned(source, offset),
            '/' => lexer.slash_scanned(),
            '>' => lexer.greater_scanned(),
            else => if (opens_a_word(source, offset))
                word_scanned(source, offset)
            else
                operator_scanned(source, offset, lexer.dialect.typed(), lexer.goal),
        };
    }

    fn html_comment_scanned(lexer: *const Lexer, offset: u32) Scanned {
        const source = lexer.source;

        assert(offset < source.len);
        assert(source[offset] == '-' or source[offset] == '<');

        if (allows_html_comments(lexer.dialect.typed(), lexer.goal)) {
            const rest = source[offset..];
            const opens = std.mem.startsWith(u8, rest, "<!--");
            const closes = std.mem.startsWith(u8, rest, "-->") and
                lexer.html_close_opens_line(offset);

            if (opens) return .{ .kind = .comment, .end = line_end(source, offset) };
            if (closes) return .{ .kind = .comment, .end = line_end(source, offset) };
        }

        if (source[offset] == '<') {
            if (lexer.slash_forced(offset) == false) return .{ .kind = .less, .end = offset + 1 };
        }

        return operator_scanned(source, offset, lexer.dialect.typed(), lexer.goal);
    }

    fn html_close_opens_line(lexer: *const Lexer, offset: u32) bool {
        const source = lexer.source;
        const held = lexer.tokens.slice();
        const mark = scan.mark_width(source);

        assert(offset <= source.len);
        assert(mark <= offset);

        var cursor = offset;
        var index = held.len;

        for (0..held.len + 1) |_| {
            const gap_start = if (index > 0) held[index - 1].end() else mark;

            assert(gap_start <= cursor);

            if (contains_line_terminator(source[gap_start..cursor])) return true;
            if (index == 0) return true;

            index -= 1;

            const token = held[index];
            if (token.kind != .comment) return false;
            if (contains_line_terminator(token.text(source))) return true;

            cursor = token.offset;
        }

        return false;
    }

    fn word_coarse(lexer: *const Lexer, span: WordSpan) Token.Kind {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(span.end > span.offset);
        assert(lexer.coarse_previous != .comment);

        const text = source[span.offset..span.end];

        if (lexer.previous == .dot) return .identifier;
        if (lexer.previous == .question_dot) return .identifier;
        if (lexer.is_assertion(span)) return .{ .keyword = .assert };
        if (lexer.names_a_member(span, text)) return .identifier;
        if (std.mem.eql(u8, text, "catch")) return lexer.catch_coarse();

        const typed = lexer.dialect.typed();

        if (std.mem.eql(u8, text, "function")) {
            return .{ .keyword = function_keyword(source, span.end, typed) };
        }

        if (contextual_of(text, typed)) |contextual| {
            return lexer.contextual_coarse(span, contextual);
        }

        return coarse_word_of(text, typed) orelse .identifier;
    }

    fn catch_coarse(lexer: *const Lexer) Token.Kind {
        assert(lexer.coarse_previous != .comment);
        assert(lexer.depth > 0);

        const after_try = lexer.previous == .brace_close and lexer.closed_brace.body == .try_block;
        if (after_try) return .{ .keyword = .except };
        return .identifier;
    }

    fn names_a_member(lexer: *const Lexer, span: WordSpan, text: []const u8) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(span.end > span.offset);
        assert(text.len == span.end - span.offset);

        const enclosing = lexer.enclosing_at_top_group();
        const non_type_import = enclosing == .export_import and !std.mem.eql(u8, text, "type");
        if (non_type_import) return true;

        if (enclosing == .enum_body) {
            if (lexer.previous == .brace_open) return true;
            if (lexer.previous == .comma) return true;
        }

        const declared_body = enclosing == .class_body or enclosing == .interface_body;

        if (declared_body) {
            if (lexer.names_a_reserved_member(span, text)) return true;
        }

        const same_line_after = space_skip_forward(source, span.end);

        if (scan.byte_at(source, same_line_after) == '=') {
            const second = scan.byte_at(source, same_line_after + 1);
            const bare_equal = second != '=' and second != '>';

            if (bare_equal) return lexer.names_an_assigned(span, text);
        }

        if (lexer.names_a_property(span, same_line_after, text)) return true;

        const member_body = enclosing == .class_body or
            enclosing == .interface_body or
            enclosing == .object;
        if (!member_body) return false;
        if (!lexer.at_member_start(span.offset)) return false;

        const typed = lexer.dialect.typed();
        if (!method_opens_at(source, span.end, typed)) return false;

        if (typed) {
            if (std.mem.eql(u8, text, "new")) {
                if (enclosing == .interface_body) return false;

                if (enclosing == .object) {
                    if (construct_signature_opens_at(source, span.end)) return false;
                }
            }
        }

        return true;
    }

    fn names_an_assigned(lexer: *const Lexer, span: WordSpan, text: []const u8) bool {
        const typed = lexer.dialect.typed();

        assert(text.len > 0);
        assert(text.len == span.end - span.offset);

        if (contextual_of(text, typed) != null) return true;
        if (coarse_word_of(text, typed) == null) return true;
        return lexer.enclosing_at_top_group() == .class_body and lexer.at_member_start(span.offset);
    }

    fn names_a_reserved_member(lexer: *const Lexer, span: WordSpan, text: []const u8) bool {
        const typed = lexer.dialect.typed();

        assert(text.len > 0);
        assert(text.len == span.end - span.offset);

        if (std.mem.eql(u8, text, "new")) return false;
        if (contextual_of(text, typed) != null) return false;
        if (keyword_or_name(text, typed) == .identifier) return false;
        if (!lexer.at_member_start(span.offset)) return false;
        if (!is_binary_word(text)) return true;

        return switch (lexer.previous orelse return false) {
            .brace_close, .brace_open, .semicolon => true,
            else => false,
        };
    }

    fn names_a_property(
        lexer: *const Lexer,
        span: WordSpan,
        same_line_after: u32,
        text: []const u8,
    ) bool {
        const source = lexer.source;

        assert(same_line_after >= span.end);
        assert(same_line_after <= source.len);

        if (lexer.previous == .question) return false;
        if (lexer.previous == .case_keyword) return false;

        const byte_after = scan.byte_at(source, same_line_after);
        const modified = byte_after == '?' or byte_after == '!';
        const colon = if (modified) same_line_after + 1 else same_line_after;
        if (scan.byte_at(source, colon) != ':') return false;

        const enclosing = lexer.enclosing_at_top_group();
        const block = enclosing == null or enclosing == .block or enclosing == .try_block;
        const default_clause = block and std.mem.eql(u8, text, "default");

        if (default_clause) return lexer.previous == .comma;
        return lexer.at_member_start(span.offset);
    }

    fn at_member_start(lexer: *const Lexer, offset: u32) bool {
        assert(offset <= lexer.source.len);

        const previous = lexer.previous orelse return false;
        const enclosing = lexer.enclosing_at_top_group();

        switch (previous) {
            .brace_open, .brace_close, .semicolon => return true,
            .comma => return enclosing != .class_body,
            else => {},
        }

        const ends = lexer.coarse_previous == .identifier or can_end_member(previous, enclosing);

        if (ends) {
            if (lexer.line_break_since_previous(offset)) return true;
        }

        const held = lexer.tokens.slice();
        const last = coded_before(held, held.len) orelse return false;

        if (enclosing == .class_body) {
            if (lexer.ends_a_decorator(held, last)) return true;
        }

        if (!lexer.token_is_member_prefix(previous, held[last])) return false;

        return lexer.prefix_begins_member(held, last);
    }

    fn ends_a_decorator(lexer: *const Lexer, held: []const Token, last: usize) bool {
        assert(last < held.len);
        assert(held[last].end() <= lexer.source.len);

        var index = last;

        if (Kind.of_u16(held[index].code) == .paren_close) {
            const paren_open = open_before(held, index) orelse return false;

            index = coded_before(held, paren_open) orelse return false;
        }

        for (0..held.len) |_| {
            if (held[index].kind != .identifier) return false;

            const before = coded_before(held, index) orelse return false;
            const kind = Kind.of_u16(held[before].code) orelse return false;
            if (kind == .at) return true;
            if (kind != .dot) return false;

            index = coded_before(held, before) orelse return false;
        }

        return false;
    }

    fn can_end_member(kind: Kind, enclosing: ?BraceBody) bool {
        assert(kind.is_token());

        if (kind == .question) return enclosing == .class_body;

        return switch (kind) {
            .bang,
            .brace_close,
            .bracket_close,
            .false_keyword,
            .greater,
            .identifier,
            .minus_minus,
            .null_keyword,
            .number,
            .paren_close,
            .plus_plus,
            .private_identifier,
            .regex,
            .string,
            .super_keyword,
            .template_end,
            .this_keyword,
            .true_keyword,
            .undefined_keyword,
            .void_keyword,
            => true,
            else => false,
        };
    }

    fn token_is_member_prefix(lexer: *const Lexer, kind: Kind, token: Token) bool {
        assert(token.end() <= lexer.source.len);
        assert(kind.is_token());

        switch (kind) {
            .async_keyword, .star, .static_keyword => return true,
            else => return scan.word_in(&member_modifiers, token.text(lexer.source)),
        }
    }

    fn prefix_begins_member(lexer: *const Lexer, held: []const Token, start_index: usize) bool {
        assert(start_index < held.len);
        assert(held[start_index].end() <= lexer.source.len);

        const enclosing = lexer.enclosing_at_top_group();
        var index = start_index;

        for (0..member_modifiers.len + 4) |_| {
            const prior = coded_before(held, index) orelse return true;
            const prior_kind = Kind.of_u16(held[prior].code) orelse return false;
            const ends = held[prior].kind == .identifier or can_end_member(prior_kind, enclosing);

            if (ends) {
                const gap = lexer.source[held[prior].end()..held[index].offset];
                if (contains_line_terminator(gap)) return true;
            }

            switch (prior_kind) {
                .brace_open, .brace_close, .semicolon => return true,
                .comma => return enclosing != .class_body,
                else => {},
            }

            if (!lexer.token_is_member_prefix(prior_kind, held[prior])) return false;

            index = prior;
        }

        return false;
    }

    fn is_assertion(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;
        const typed = lexer.dialect.typed();

        assert(span.end > span.offset);
        assert(span.end <= source.len);

        const text = source[span.offset..span.end];
        if (!scan.word_in(&assertion_names, text)) return false;
        if (lexer.opens_declared_function()) return false;
        if (lexer.previous == .new_keyword) return false;

        const after_offset = trivia_skip(source, span.end, typed);
        const after = scan.byte_at(source, after_offset) orelse return false;

        if (after == '.') {
            if (!std.mem.eql(u8, text, "assert")) return false;
            return assertion_member_call(source, after_offset, typed);
        }

        const paren_open = call_paren_at(source, after_offset, typed) orelse return false;
        return !lexer.declares_a_method(.{ .name_offset = span.offset, .paren_open = paren_open });
    }

    fn opens_declared_function(lexer: *const Lexer) bool {
        assert(lexer.depth > 0);

        const previous = lexer.previous orelse return false;
        if (previous == .function_keyword) return true;
        if (previous != .star) return false;

        const held = lexer.tokens.slice();
        const star = coded_before(held, held.len) orelse return false;
        const before = coded_before(held, star) orelse return false;
        return Kind.of_u16(held[before].code) == .function_keyword;
    }

    fn declares_a_method(
        lexer: *const Lexer,
        options: struct { name_offset: u32, paren_open: u32 },
    ) bool {
        const source = lexer.source;
        const typed = lexer.dialect.typed();

        assert(options.name_offset < options.paren_open);
        assert(options.paren_open < source.len);
        assert(source[options.paren_open] == '(');

        const paren_close = balanced_paren_end(
            source,
            options.paren_open,
            typed,
        ) orelse return false;

        const after = trivia_skip(source, paren_close, typed);
        const byte = scan.byte_at(source, after) orelse return false;
        const enclosing = lexer.enclosing_at_top_group();
        const in_member_body = enclosing == .class_body or
            enclosing == .interface_body or
            enclosing == .object;

        if (byte == '{') {
            if (in_member_body) return true;
            if (!contains_line_terminator(source[paren_close..after])) return true;
            return lexer.method_modifier_previous();
        }

        const typed_colon = typed and byte == ':';

        if (typed_colon) {
            if (lexer.previous == .question) return false;

            const member_start = in_member_body and lexer.at_member_start(options.name_offset);
            if (member_start) return true;
            return lexer.method_modifier_previous();
        }

        return false;
    }

    fn method_modifier_previous(lexer: *const Lexer) bool {
        assert(lexer.depth > 0);

        const previous = lexer.previous orelse return false;

        switch (previous) {
            .async_keyword, .star, .static_keyword => return true,
            else => {},
        }

        const held = lexer.tokens.slice();
        const last = coded_before(held, held.len) orelse return false;
        return scan.word_in(&member_modifiers, held[last].text(lexer.source));
    }

    fn contextual_coarse(lexer: *const Lexer, span: WordSpan, contextual: Contextual) Token.Kind {
        const source = lexer.source;
        const typed = lexer.dialect.typed();

        assert(span.end > span.offset);
        assert(span.end <= source.len);

        const text = source[span.offset..span.end];
        const names = names_a_binding(lexer.coarse_previous, text) and !lexer.asserts_const();
        if (names) return .identifier;

        const active = switch (contextual) {
            .async => lexer.async_is_keyword(span),
            .await => lexer.await_is_keyword(span),
            .let => lexer.let_is_keyword(span),
            .of => lexer.of_is_keyword(span),
            .static => lexer.static_is_keyword(span),
            .yield => lexer.yield_is_keyword(span),
            .type => lexer.type_is_keyword(span),
            .namespace => lexer.namespace_is_keyword(span),
            .declare => lexer.declare_is_keyword(span),
            .abstract => lexer.abstract_is_keyword(span),
            .override => lexer.override_is_keyword(span),
            .readonly => lexer.readonly_is_keyword(span),
            .keyof => lexer.keyof_is_keyword(span),
            .infer => lexer.infer_is_keyword(span),
            .implements => lexer.implements_is_keyword(span),
            .is => lexer.is_is_keyword(span),
            .satisfies => lexer.satisfies_is_keyword(span),
        };

        if (!active) return .identifier;
        return coarse_word_of(text, typed) orelse unreachable;
    }

    fn async_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;
        const typed = lexer.dialect.typed();

        assert(span.end <= source.len);

        const next = inline_trivia_skip(source, span.end, typed);
        const byte = scan.byte_at(source, next) orelse return false;

        if (byte == '(') {
            const paren_close = balanced_paren_end(source, next, typed) orelse return false;
            const after = trivia_skip(source, paren_close, typed);
            if (std.mem.startsWith(u8, source[after..], "=>")) return true;
            return typed and scan.byte_at(source, after) == ':';
        }

        if (byte == '<') return typed and jsx.arrow_after_angles(source, next, true);

        const enclosing = lexer.enclosing_at_top_group();
        const in_member = enclosing == .class_body or enclosing == .object;
        const member_symbol = byte == '*' or byte == '[';
        if (member_symbol) return in_member and lexer.at_member_start(span.offset);
        if (!opens_a_word(source, next)) return false;

        const word_end = identifier_escaped_scan(source, next);
        const word = source[next..word_end];
        if (std.mem.eql(u8, word, "function")) return true;
        if (is_binary_word(word)) return false;

        const member_start = in_member and lexer.at_member_start(span.offset);
        if (member_start) return true;

        const after = inline_trivia_skip(source, word_end, typed);
        return std.mem.startsWith(u8, source[after..], "=>");
    }

    fn await_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;
        const typed = lexer.dialect.typed();

        assert(span.end <= source.len);

        if (lexer.in_function_parameters()) return false;

        const next = trivia_skip(source, span.end, typed);
        const byte = scan.byte_at(source, next) orelse return false;
        if (byte == '<') {
            return lexer.dialect.allows_jsx() and jsx.looks_like_tag(source, next, typed);
        }
        if (byte == '/') return regex_scan(source, next) != null;
        return starts_unary_operand(source, next);
    }

    fn let_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;
        const typed = lexer.dialect.typed();

        assert(span.end <= source.len);

        if (!lexer.can_start_declaration(span.offset)) return false;

        const next = trivia_skip(source, span.end, typed);
        const byte = scan.byte_at(source, next) orelse return false;
        if (byte == '{') return true;
        if (byte == '[') return true;
        if (!opens_a_word(source, next)) return false;

        const word_end = identifier_escaped_scan(source, next);
        const word = source[next..word_end];
        if (!is_binary_word(word)) return true;

        return contextual_binding_word(&.{ .source = source, .word = word }, word_end, typed);
    }

    fn of_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;
        const typed = lexer.dialect.typed();

        assert(span.end <= source.len);

        const next = trivia_skip(source, span.end, typed);
        const byte = scan.byte_at(source, next) orelse return false;

        switch (byte) {
            ')', ';', ',', '=', '.', ':', ']', '}' => return false,
            else => {},
        }

        const previous = lexer.previous orelse return false;
        if (lexer.follows_await_using()) return false;

        const closes = switch (previous) {
            .identifier, .private_identifier, .bracket_close, .brace_close, .paren_close => true,
            else => lexer.coarse_previous == .identifier,
        };

        if (!closes) return false;
        return lexer.in_for_of_header();
    }

    fn follows_await_using(lexer: *const Lexer) bool {
        const held = lexer.tokens.slice();

        assert(held.len <= lexer.source.len);

        if (!lexer.word_previous_is("using")) return false;

        const word = coded_before(held, held.len) orelse return false;
        const before = coded_before(held, word) orelse return false;

        assert(before < word);

        return Kind.of_u16(held[before].code) == .await_keyword;
    }

    fn in_for_of_header(lexer: *const Lexer) bool {
        const held = lexer.tokens.slice();
        var index = held.len;
        var depth: u32 = 0;

        assert(lexer.depth > 0);

        for (0..header_scan_max) |_| {
            index = coded_before(held, index) orelse return false;

            const kind = Kind.of_u16(held[index].code) orelse return false;

            if (depth > 0) {
                switch (kind) {
                    .brace_close, .bracket_close, .paren_close => depth += 1,
                    .brace_open, .bracket_open, .paren_open, .substitution_start => depth -= 1,
                    else => {},
                }

                continue;
            }

            switch (kind) {
                .brace_close, .bracket_close, .paren_close => depth = 1,
                .brace_open, .bracket_open, .substitution_start, .semicolon => return false,
                .of_keyword => if (held[index].kind != .identifier) return false,
                .paren_open => {
                    const before = coded_before(held, index) orelse return false;
                    const head = Kind.of_u16(held[before].code) orelse return false;
                    if (head == .for_keyword) return true;
                    if (head != .await_keyword) return false;

                    const earlier = coded_before(held, before) orelse return false;
                    return Kind.of_u16(held[earlier].code) == .for_keyword;
                },
                else => {},
            }
        }

        return false;
    }

    fn static_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;
        const typed = lexer.dialect.typed();

        assert(span.end <= source.len);

        if (lexer.enclosing_at_top_group() != .class_body) return false;
        if (!lexer.at_member_start(span.offset)) return false;

        const next = trivia_skip(source, span.end, typed);
        const byte = scan.byte_at(source, next) orelse return false;

        return switch (byte) {
            '{', '[', '#', '*', '"', '\'', '0'...'9' => true,
            else => opens_a_word(source, next),
        };
    }

    fn yield_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;
        const typed = lexer.dialect.typed();

        assert(span.end <= source.len);

        if (lexer.in_function_parameters()) return false;

        const next = trivia_skip(source, span.end, typed);
        const byte = scan.byte_at(source, next) orelse return true;

        if (byte == '<') {
            return lexer.dialect.allows_jsx() and jsx.looks_like_tag(source, next, typed);
        }

        switch (byte) {
            '.', '=', ':', '>', '&', '|', '^', '%' => return false,
            '?' => {
                const second = scan.byte_at(source, next + 1);
                if (second == '.') return false;
                if (second == '?') return false;
            },
            '!' => if (scan.byte_at(source, next + 1) == '=') return false,
            '*' => if (scan.byte_at(source, next + 1) == '*') return false,
            ';', ')', ',', ']', '}' => {
                const grouped = lexer.previous == .return_keyword or lexer.previous == .paren_open;
                if (grouped) return lexer.in_generator_body();
            },
            else => {},
        }

        return true;
    }

    fn in_generator_body(lexer: *const Lexer) bool {
        const held = lexer.tokens.slice();
        var index = held.len;
        var depth: u32 = 0;

        assert(lexer.depth > 0);

        for (0..header_scan_max) |_| {
            index = coded_before(held, index) orelse return false;

            const kind = Kind.of_u16(held[index].code) orelse return false;

            if (depth > 0) {
                if (kind == .brace_close) depth += 1;
                if (kind == .brace_open) depth -= 1;
                if (kind == .substitution_start) depth -= 1;

                continue;
            }

            if (kind == .brace_close) {
                depth = 1;

                continue;
            }

            if (kind == .function_keyword) {
                const after = index + 1;
                if (after >= held.len) return false;
                return Kind.of_u16(held[after].code) == .star;
            }
        }

        return false;
    }

    fn in_function_parameters(lexer: *const Lexer) bool {
        const held = lexer.tokens.slice();
        var index = held.len;
        var depth: u32 = 0;

        assert(lexer.depth > 0);

        for (0..header_scan_max) |_| {
            index = coded_before(held, index) orelse return false;

            const kind = Kind.of_u16(held[index].code) orelse return false;

            if (depth > 0) {
                switch (kind) {
                    .brace_close, .bracket_close, .paren_close => depth += 1,
                    .brace_open, .bracket_open, .paren_open, .substitution_start => depth -= 1,
                    else => {},
                }

                continue;
            }

            switch (kind) {
                .brace_close, .bracket_close, .paren_close => depth = 1,
                .brace_open, .substitution_start, .semicolon => return false,
                .paren_open => {
                    const before = coded_before(held, index) orelse return false;
                    const head = Kind.of_u16(held[before].code) orelse return false;
                    if (head == .function_keyword) return true;
                    if (head != .identifier) return false;

                    const earlier = coded_before(held, before) orelse return false;
                    const earlier_kind = Kind.of_u16(held[earlier].code) orelse return false;
                    return earlier_kind == .function_keyword or earlier_kind == .star;
                },
                else => {},
            }
        }

        return false;
    }

    fn type_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const next = inline_trivia_skip(source, span.end, true);
        if (next >= source.len) return false;

        const module_keyword = lexer.previous == .import_keyword or
            lexer.previous == .export_keyword;

        if (module_keyword) {
            const byte = source[next];
            if (byte == '{') return true;
            if (byte == '*') return true;
            return opens_a_word(source, next);
        }

        if (lexer.enclosing_at_top_group() == .export_import) {
            const list_start = lexer.previous == .brace_open or lexer.previous == .comma;
            if (!list_start) return false;
            if (!opens_a_word(source, next)) return false;

            const word_end = identifier_escaped_scan(source, next);
            const word = source[next..word_end];

            if (std.mem.eql(u8, word, "as")) {
                const after_as = inline_trivia_skip(source, word_end, true);
                const word_follows = after_as < source.len and opens_a_word(source, after_as);
                if (word_follows) return false;
            }

            return true;
        }

        if (!lexer.can_start_statement_keyword(span.offset)) return false;
        if (!opens_a_word(source, next)) return false;

        const word_end = identifier_escaped_scan(source, next);
        return !is_binary_word(source[next..word_end]);
    }

    fn namespace_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const next = inline_trivia_skip(source, span.end, true);
        if (next >= source.len) return false;
        if (!opens_a_word(source, next)) return false;

        const word_end = identifier_escaped_scan(source, next);
        if (is_binary_word(source[next..word_end])) return false;

        if (lexer.word_previous_is("as")) return true;
        return lexer.can_start_statement_keyword(span.offset);
    }

    fn declare_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const next = inline_trivia_skip(source, span.end, true);
        const byte = scan.byte_at(source, next) orelse return false;
        const starts_target = opens_a_word(source, next) or
            byte == '[' or
            byte == '"' or
            byte == '\'' or
            std.ascii.isDigit(byte);

        if (!starts_target) return false;

        if (opens_a_word(source, next)) {
            const word_end = identifier_escaped_scan(source, next);
            if (is_binary_word(source[next..word_end])) return false;
        }

        const class_member = lexer.enclosing_at_top_group() == .class_body and
            lexer.at_member_start(span.offset);
        if (class_member) return true;
        return lexer.can_start_statement_keyword(span.offset);
    }

    fn abstract_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const next = inline_trivia_skip(source, span.end, true);
        const byte = scan.byte_at(source, next) orelse return false;
        const starts_target = opens_a_word(source, next) or
            byte == '[' or
            byte == '"' or
            byte == '\'' or
            std.ascii.isDigit(byte);

        if (!starts_target) return false;

        if (opens_a_word(source, next)) {
            const word_end = identifier_escaped_scan(source, next);
            const word = source[next..word_end];
            if (std.mem.eql(u8, word, "new")) return true;
            if (is_binary_word(word)) return false;
        }

        const class_member = lexer.enclosing_at_top_group() == .class_body and
            lexer.at_member_start(span.offset);
        if (class_member) return true;
        return lexer.can_start_statement_keyword(span.offset);
    }

    fn override_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const next = inline_trivia_skip(source, span.end, true);
        const byte = scan.byte_at(source, next) orelse return false;
        const starts_member = opens_a_word(source, next) or
            byte == '[' or
            byte == '#' or
            byte == '*' or
            byte == '"' or
            byte == '\'' or
            std.ascii.isDigit(byte);

        if (!starts_member) return false;

        if (opens_a_word(source, next)) {
            const word_end = identifier_escaped_scan(source, next);
            if (is_binary_word(source[next..word_end])) return false;
        }

        const class_member = lexer.enclosing_at_top_group() == .class_body and
            lexer.at_member_start(span.offset);
        if (class_member) return true;

        return lexer.previous == .paren_open or lexer.previous == .comma or
            lexer.method_modifier_previous();
    }

    fn readonly_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const next = trivia_skip(source, span.end, true);
        const byte = scan.byte_at(source, next) orelse return false;
        const enclosing = lexer.enclosing_at_top_group();
        const in_typed_body = enclosing == .interface_body or enclosing == .class_body;

        switch (byte) {
            '#', '"', '\'', '0'...'9' => return true,
            else => {},
        }

        if (byte == '[') {
            if (in_typed_body) return true;
            return next > span.end and !contains_line_terminator(source[span.end..next]);
        }

        if (byte == '(') {
            if (contains_line_terminator(source[span.end..next])) return false;
            return paren_array_type_at(source, next);
        }

        const broken_outside = !in_typed_body and contains_line_terminator(source[span.end..next]);
        if (broken_outside) return false;
        if (!opens_a_word(source, next)) return false;

        const word_end = identifier_escaped_scan(source, next);
        return !is_binary_word(source[next..word_end]);
    }

    fn keyof_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const next = inline_trivia_skip(source, span.end, true);
        if (next >= source.len) return false;

        const immediate_paren = source[next] == '(' and next == span.end;
        if (immediate_paren) return false;
        return starts_a_type(source, next);
    }

    fn infer_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const next = inline_trivia_skip(source, span.end, true);
        if (next >= source.len) return false;
        if (!opens_a_word(source, next)) return false;

        const word_end = identifier_escaped_scan(source, next);
        return !is_binary_word(source[next..word_end]);
    }

    fn implements_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const previous = lexer.previous orelse return false;

        switch (previous) {
            .class_keyword, .identifier, .greater, .paren_close => {},
            else => return false,
        }

        const next = inline_trivia_skip(source, span.end, true);
        if (next >= source.len) return false;
        if (!opens_a_word(source, next)) return false;

        const word_end = identifier_escaped_scan(source, next);
        return !is_binary_word(source[next..word_end]);
    }

    fn is_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const previous = lexer.previous orelse return false;

        switch (previous) {
            .identifier, .this_keyword => {},
            else => return false,
        }

        const next = inline_trivia_skip(source, span.end, true);
        if (next >= source.len) return false;
        return starts_a_type(source, next);
    }

    fn satisfies_is_keyword(lexer: *const Lexer, span: WordSpan) bool {
        const source = lexer.source;

        assert(span.end <= source.len);
        assert(lexer.dialect.typed());

        const ended = lexer.value_ended_previous() or lexer.asserts_const();
        if (!ended) return false;

        const next = inline_trivia_skip(source, span.end, true);
        if (next >= source.len) return false;
        return starts_a_type(source, next);
    }

    fn asserts_const(lexer: *const Lexer) bool {
        assert(lexer.depth > 0);

        if (!lexer.dialect.typed()) return false;
        if (lexer.previous != .const_keyword) return false;

        const held = lexer.tokens.slice();
        const keyword = coded_before(held, held.len) orelse return false;
        const before = coded_before(held, keyword) orelse return false;
        if (Kind.of_u16(held[before].code) != .identifier) return false;
        return std.mem.eql(u8, held[before].text(lexer.source), "as");
    }

    fn value_ended_previous(lexer: *const Lexer) bool {
        assert(lexer.depth > 0);

        const previous = lexer.previous orelse return false;

        return switch (previous) {
            .bang, .brace_close, .bracket_close, .false_keyword, .identifier => true,
            .jsx_tag_end, .jsx_tag_end_self, .minus_minus, .null_keyword, .number => true,
            .paren_close, .plus_plus, .private_identifier, .regex, .string => true,
            .super_keyword, .template_end, .this_keyword, .true_keyword => true,
            .undefined_keyword => true,
            else => lexer.coarse_previous == .identifier,
        };
    }

    fn can_start_declaration(lexer: *const Lexer, offset: u32) bool {
        assert(offset <= lexer.source.len);

        const previous = lexer.previous orelse return true;

        switch (previous) {
            .brace_close, .brace_open, .colon, .else_keyword, .export_keyword => return true,
            .paren_open, .semicolon => return true,
            else => {},
        }

        if (lexer.word_previous_is("declare")) return true;
        return lexer.line_break_since_previous(offset);
    }

    fn can_start_statement_keyword(lexer: *const Lexer, offset: u32) bool {
        assert(offset <= lexer.source.len);

        const previous = lexer.previous orelse return true;

        switch (previous) {
            .brace_close, .brace_open, .colon, .else_keyword, .export_keyword => return true,
            .semicolon => return true,
            else => {},
        }

        if (lexer.word_previous_is("declare")) return true;
        return lexer.line_break_since_previous(offset);
    }

    fn word_previous_is(lexer: *const Lexer, word: []const u8) bool {
        assert(word.len > 0);

        const held = lexer.tokens.slice();
        const last = coded_before(held, held.len) orelse return false;
        return std.mem.eql(u8, held[last].text(lexer.source), word);
    }
};

const Contextual = enum {
    abstract,
    async,
    await,
    declare,
    implements,
    infer,
    is,
    keyof,
    let,
    namespace,
    of,
    override,
    readonly,
    satisfies,
    static,
    type,
    yield,
};

const WordSpan = struct {
    offset: u32,
    end: u32,
};

const Radix = enum(u8) {
    binary = 2,
    octal = 8,
    decimal = 10,
    hexadecimal = 16,
};

const DecimalTail = struct {
    integer: bool,
    big: bool,
};

const Case = struct {
    word: []const u8,
    source: []const u8,
    kind: Token.Kind,
};

const Shape = struct {
    source: []const u8,
    text: []const u8,
};

const Lexed = struct {
    source: []const u8,
    tokens: Tokens,

    fn init(language: Language, source: []const u8) !Lexed {
        assert(source.len <= std.math.maxInt(u32));
        assert(language == .javascript or language == .typescript);

        var tokens: Tokens = try .init(std.testing.allocator, lexed_token_count_max);
        errdefer tokens.deinit(std.testing.allocator);

        const dialect: Dialect = if (language == .javascript) .javascript else .typescript;

        try lex(source, &tokens, dialect);

        return .{ .source = source, .tokens = tokens };
    }

    fn deinit(lexed: *Lexed) void {
        lexed.tokens.deinit(std.testing.allocator);
        lexed.* = undefined;
    }

    fn count_of(lexed: *const Lexed, kind: Token.Kind) u32 {
        var count: u32 = 0;

        for (lexed.tokens.slice()) |held| {
            if (held.kind.eql(kind)) count += 1;
        }

        assert(count <= lexed.tokens.slice().len);

        return count;
    }

    fn expect_kind_at(lexed: *const Lexed, index: u32, kind: Token.Kind) !void {
        try std.testing.expect(index < lexed.tokens.count());
        try std.testing.expectEqual(kind, lexed.token(index).kind);
    }

    fn find(lexed: *const Lexed, word: []const u8) ?Token {
        assert(word.len <= std.math.maxInt(u32));

        for (lexed.tokens.slice()) |held| {
            if (std.mem.eql(u8, held.text(lexed.source), word)) return held;
        }

        return null;
    }

    fn token(lexed: *const Lexed, index: u32) Token {
        assert(index < lexed.tokens.count());

        return lexed.tokens.slice()[index];
    }
};

const annotation_binders = [_][]const u8{
    "(",
    "accessor",
    "const",
    "declare",
    "let",
    "override",
    "private",
    "protected",
    "public",
    "readonly",
    "static",
    "var",
};

const assertion_methods = [_][]const u8{
    "deepEqual",
    "deepStrictEqual",
    "doesNotMatch",
    "doesNotReject",
    "doesNotThrow",
    "equal",
    "fail",
    "ifError",
    "match",
    "notDeepEqual",
    "notDeepStrictEqual",
    "notEqual",
    "notStrictEqual",
    "ok",
    "partialDeepStrictEqual",
    "rejects",
    "strict",
    "strictEqual",
    "throws",
};

const assertion_names = [_][]const u8{ "assert", "expect", "invariant" };

const contextual_words = [_][]const u8{
    "abstract",
    "async",
    "await",
    "declare",
    "implements",
    "infer",
    "is",
    "keyof",
    "let",
    "namespace",
    "of",
    "override",
    "readonly",
    "satisfies",
    "static",
    "type",
    "yield",
};

const member_modifiers = [_][]const u8{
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

const escape_hex_digits_max: u32 = 4;
const group_depth_max: u32 = 4096;
const paren_head_bytes_max: u32 = 4096;

const words = std.StaticStringMap(Token.Kind).initComptime(.{
    .{ "async", Token.Kind{ .keyword = .other } },
    .{ "await", Token.Kind{ .keyword = .other } },
    .{ "break", Token.Kind{ .keyword = .@"break" } },
    .{ "case", Token.Kind{ .keyword = .match } },
    .{ "catch", Token.Kind{ .keyword = .except } },
    .{ "class", Token.Kind{ .keyword = .@"struct" } },
    .{ "const", Token.Kind{ .keyword = .constant } },
    .{ "continue", Token.Kind{ .keyword = .@"continue" } },
    .{ "debugger", Token.Kind{ .keyword = .other } },
    .{ "default", Token.Kind{ .keyword = .other } },
    .{ "delete", Token.Kind{ .keyword = .other } },
    .{ "do", Token.Kind{ .keyword = .loop } },
    .{ "else", Token.Kind{ .keyword = .branch_else } },
    .{ "export", Token.Kind{ .keyword = .import } },
    .{ "extends", Token.Kind{ .keyword = .other } },
    .{ "finally", Token.Kind{ .keyword = .other } },
    .{ "for", Token.Kind{ .keyword = .loop } },
    .{ "if", Token.Kind{ .keyword = .branch } },
    .{ "import", Token.Kind{ .keyword = .import } },
    .{ "in", Token.Kind{ .keyword = .other } },
    .{ "instanceof", Token.Kind{ .keyword = .other } },
    .{ "let", Token.Kind{ .keyword = .mutable } },
    .{ "new", Token.Kind{ .keyword = .other } },
    .{ "of", Token.Kind{ .keyword = .other } },
    .{ "return", Token.Kind{ .keyword = .@"return" } },
    .{ "static", Token.Kind{ .keyword = .other } },
    .{ "super", Token.Kind{ .keyword = .other } },
    .{ "switch", Token.Kind{ .keyword = .match } },
    .{ "this", Token.Kind{ .keyword = .other } },
    .{ "throw", Token.Kind{ .keyword = .other } },
    .{ "try", Token.Kind{ .keyword = .@"try" } },
    .{ "typeof", Token.Kind{ .keyword = .other } },
    .{ "var", Token.Kind{ .keyword = .mutable } },
    .{ "void", Token.Kind{ .keyword = .other } },
    .{ "while", Token.Kind{ .keyword = .loop } },
    .{ "with", Token.Kind{ .keyword = .other } },
    .{ "yield", Token.Kind{ .keyword = .other } },
});

const words_typescript = std.StaticStringMap(Token.Kind).initComptime(.{
    .{ "abstract", Token.Kind{ .keyword = .other } },
    .{ "declare", Token.Kind{ .keyword = .other } },
    .{ "enum", Token.Kind{ .keyword = .@"struct" } },
    .{ "implements", Token.Kind{ .keyword = .other } },
    .{ "infer", Token.Kind{ .keyword = .other } },
    .{ "interface", Token.Kind{ .keyword = .@"struct" } },
    .{ "is", Token.Kind{ .keyword = .other } },
    .{ "keyof", Token.Kind{ .keyword = .other } },
    .{ "namespace", Token.Kind{ .keyword = .other } },
    .{ "override", Token.Kind{ .keyword = .other } },
    .{ "readonly", Token.Kind{ .keyword = .other } },
    .{ "satisfies", Token.Kind{ .keyword = .other } },
    .{ "type", Token.Kind{ .keyword = .other } },
});

const brace_depth_max: u32 = 4096;
const frame_depth_max: u32 = 8192;
const header_scan_max: u32 = 128;
pub const slash_count_max: u32 = 256;
const step_max: u32 = 1 << 22;
const type_scan_max: u32 = 256;

const contextual_js = std.StaticStringMap(Contextual).initComptime(.{
    .{ "async", .async },
    .{ "await", .await },
    .{ "let", .let },
    .{ "of", .of },
    .{ "static", .static },
    .{ "yield", .yield },
});

const contextual_ts = std.StaticStringMap(Contextual).initComptime(.{
    .{ "abstract", .abstract },
    .{ "declare", .declare },
    .{ "implements", .implements },
    .{ "infer", .infer },
    .{ "is", .is },
    .{ "keyof", .keyof },
    .{ "namespace", .namespace },
    .{ "override", .override },
    .{ "readonly", .readonly },
    .{ "satisfies", .satisfies },
    .{ "type", .type },
});

const keywords = std.StaticStringMap(Kind).initComptime(.{
    .{ "async", .async_keyword },
    .{ "await", .await_keyword },
    .{ "break", .break_keyword },
    .{ "case", .case_keyword },
    .{ "catch", .catch_keyword },
    .{ "class", .class_keyword },
    .{ "const", .const_keyword },
    .{ "continue", .continue_keyword },
    .{ "debugger", .debugger_keyword },
    .{ "default", .default_keyword },
    .{ "delete", .delete_keyword },
    .{ "do", .do_keyword },
    .{ "else", .else_keyword },
    .{ "export", .export_keyword },
    .{ "extends", .extends_keyword },
    .{ "false", .false_keyword },
    .{ "finally", .finally_keyword },
    .{ "for", .for_keyword },
    .{ "function", .function_keyword },
    .{ "if", .if_keyword },
    .{ "import", .import_keyword },
    .{ "in", .in_keyword },
    .{ "instanceof", .instanceof_keyword },
    .{ "let", .let_keyword },
    .{ "new", .new_keyword },
    .{ "null", .null_keyword },
    .{ "of", .of_keyword },
    .{ "return", .return_keyword },
    .{ "static", .static_keyword },
    .{ "super", .super_keyword },
    .{ "switch", .switch_keyword },
    .{ "this", .this_keyword },
    .{ "throw", .throw_keyword },
    .{ "true", .true_keyword },
    .{ "try", .try_keyword },
    .{ "typeof", .typeof_keyword },
    .{ "undefined", .undefined_keyword },
    .{ "var", .var_keyword },
    .{ "void", .void_keyword },
    .{ "while", .while_keyword },
    .{ "with", .with_keyword },
    .{ "yield", .yield_keyword },
});

const operators_three = std.StaticStringMap(Kind).initComptime(.{
    .{ "!==", .bang_equal_equal },
    .{ "&&=", .ampersand_ampersand_equal },
    .{ "**=", .star_star_equal },
    .{ "...", .dot_dot_dot },
    .{ "<<=", .less_less_equal },
    .{ "===", .equal_equal_equal },
    .{ ">>=", .greater_greater_equal },
    .{ "??=", .question_question_equal },
    .{ "||=", .bar_bar_equal },
});

const operators_two = std.StaticStringMap(Kind).initComptime(.{
    .{ "!=", .bang_equal },
    .{ "%=", .percent_equal },
    .{ "&&", .ampersand_ampersand },
    .{ "&=", .ampersand_equal },
    .{ "**", .star_star },
    .{ "*=", .star_equal },
    .{ "++", .plus_plus },
    .{ "+=", .plus_equal },
    .{ "--", .minus_minus },
    .{ "-=", .minus_equal },
    .{ "/=", .slash_equal },
    .{ "<<", .less_less },
    .{ "<=", .less_equal },
    .{ "==", .equal_equal },
    .{ "=>", .arrow },
    .{ ">=", .greater_equal },
    .{ "?.", .question_dot },
    .{ "??", .question_question },
    .{ "^=", .caret_equal },
    .{ "|=", .bar_equal },
    .{ "||", .bar_bar },
});

const word_kinds: [@typeInfo(Kind).@"enum".field_names.len]bool = word_kinds_of();
const zero_width_space = 0x200b;
const lexed_token_count_max = 4_096;

comptime {
    assert(escape_hex_digits_max > 0);
    assert(brace_depth_max >= 256);
    assert(frame_depth_max >= 512);
    assert(slash_count_max >= 256);

    for (words_typescript.keys()) |word| {
        assert(!words.has(word));
    }
}

pub fn lex(source: []const u8, tokens: *Tokens, dialect: Dialect) error{Truncated}!void {
    assert(source.len <= std.math.maxInt(u32));

    return lex_slashed(source, tokens, dialect, .script, &.{});
}

pub fn lex_slashed(
    source: []const u8,
    tokens: *Tokens,
    dialect: Dialect,
    goal: Goal,
    slashes: []const Slash,
) error{Truncated}!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.count() == 0);
    assert(slashes.len <= slash_count_max);

    var lexer: Lexer = .{
        .brace_depth = 0,
        .braces = undefined,
        .closed_brace = .{},
        .closed_head = false,
        .coarse_previous = .newline,
        .depth = 1,
        .dialect = dialect,
        .goal = goal,
        .group_depth = 0,
        .group_heads = undefined,
        .head_named = false,
        .offset = scan.mark_width(source),
        .previous = null,
        .slashes = slashes,
        .source = source,
        .stack = undefined,
        .tokens = tokens,
        .update_postfix = false,
    };

    lexer.stack[0] = .{ .mode = .code };

    try lexer.run();

    assert(lexer.offset == source.len);
    assert(tokens.end_previous <= source.len);
}

pub fn whitespace_width(source: []const u8, offset: u32, typed: bool) u32 {
    assert(offset < source.len);

    const byte = source[offset];
    if (byte < 0x80) return scan.whitespace_width(source, offset);

    const scalar = unicode.decode(source, offset) orelse return 0;
    const untyped_nel = !typed and scalar.value == 0x0085;
    if (untyped_nel) return 0;

    const typed_zero_width = typed and scalar.value == zero_width_space;

    const spaced = typed_zero_width or
        unicode.is_whitespace(scalar.value) or
        unicode.is_line_terminator(scalar.value);

    const width: u32 = if (spaced) scalar.width else 0;

    assert(width <= 3);
    assert(offset + width <= source.len);

    return width;
}

fn whitespace_end(source: []const u8, start: u32, typed: bool) u32 {
    assert(start <= source.len);

    var offset = start;

    while (offset < source.len) {
        const byte = source[offset];

        if (byte < 0x80) {
            const ascii_space = scan.is_ascii_whitespace(byte) or byte == 0x0b;
            if (!ascii_space) break;

            offset += 1;

            continue;
        }

        const width = whitespace_width(source, offset, typed);
        if (width == 0) break;

        offset += width;
    }

    assert(offset >= start);
    assert(offset <= source.len);

    return offset;
}

fn closes_an_angle(previous: ?Kind) bool {
    const kind = previous orelse return false;

    assert(kind.is_token());

    return switch (kind) {
        .greater, .greater_greater, .greater_greater_greater => true,
        else => false,
    };
}

fn opens_a_value(previous: ?Kind) bool {
    if (previous == null) return false;

    const kind = previous.?;

    const result = switch (kind) {
        .ampersand, .ampersand_ampersand, .ampersand_ampersand_equal, .ampersand_equal => true,
        .await_keyword, .bang, .bang_equal, .bang_equal_equal, .bar, .bar_bar => true,
        .bar_bar_equal, .bar_equal, .bracket_open, .caret, .caret_equal => true,
        .case_keyword, .colon => true,
        .comma, .delete_keyword, .dot_dot_dot, .equal, .equal_equal, .equal_equal_equal => true,
        .greater_equal, .greater_greater_equal, .greater_greater_greater_equal => true,
        .in_keyword => true,
        .instanceof_keyword, .less, .less_equal, .less_less, .less_less_equal => true,
        .minus, .minus_equal, .new_keyword, .paren_open, .percent, .percent_equal => true,
        .plus, .plus_equal => true,
        .question, .question_question, .question_question_equal, .return_keyword => true,
        .slash, .slash_equal, .star, .star_equal, .star_star, .star_star_equal => true,
        .substitution_start => true,
        .throw_keyword, .tilde, .typeof_keyword, .void_keyword, .yield_keyword => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(kind != .brace_close);

    return result;
}

pub fn is_word(kind: Kind) bool {
    if (!kind.is_token()) return false;

    const result = switch (kind) {
        .identifier, .private_identifier => true,
        else => keyword_of_kind(kind),
    };

    if (result) assert(kind.is_token());

    return result;
}

fn keyword_of_kind(kind: Kind) bool {
    if (!kind.is_token()) return false;

    return word_kinds[@backingInt(kind)];
}

fn word_kinds_of() [@typeInfo(Kind).@"enum".field_names.len]bool {
    const names = @typeInfo(Kind).@"enum".field_names;
    var held: [names.len]bool = @splat(false);

    @setEvalBranchQuota(100_000);

    for (names, 0..) |name, index| {
        held[index] = std.mem.endsWith(u8, name, "_keyword");
    }

    assert(held[@backingInt(Kind.if_keyword)]);
    assert(!held[@backingInt(Kind.identifier)]);

    return held;
}

fn divides_word(previous: ?Kind) bool {
    if (previous == null) return false;

    const kind = previous.?;

    const result = switch (kind) {
        .async_keyword, .identifier, .let_keyword, .static_keyword => true,
        .super_keyword, .this_keyword => true,
        else => false,
    };

    if (result) assert(kind.is_token());

    return result;
}

fn divides(previous: Token.Kind) bool {
    assert(previous != .comment);

    return switch (previous) {
        .identifier, .number, .string => true,
        .punctuation => |punctuation| switch (punctuation) {
            .bracket_close, .paren_close => true,
            else => false,
        },
        else => false,
    };
}

fn word_scanned(source: []const u8, offset: u32) Scanned {
    assert(offset < source.len);

    const end = identifier_escaped_scan(source, offset);
    const text = source[offset..end];

    assert(end > offset);

    if (!escapes_named(text)) return .{ .kind = .error_token, .end = end, .coarse = .identifier };
    return .{ .kind = keywords.get(text) orelse .identifier, .end = end };
}

fn escapes_named(text: []const u8) bool {
    var offset: u32 = 0;

    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (0..text.len + 1) |_| {
        const found = std.mem.findScalarPos(u8, text, offset, '\\') orelse return true;
        const slash: u32 = @intCast(found);
        const scalar = escape_scalar(text, slash) orelse return false;

        if (slash == 0) {
            if (!names_a_start(scalar.value)) return false;
        } else {
            if (!names_a_part(scalar.value)) return false;
        }

        assert(scalar.width > 0);

        offset = slash + scalar.width;
    }

    return true;
}

fn escape_scalar(text: []const u8, slash: u32) ?struct { value: u32, width: u32 } {
    assert(text.len <= std.math.maxInt(u32));
    assert(slash < text.len);
    assert(text[slash] == '\\');

    if (text.len - slash < 2) return null;
    if (text[slash + 1] != 'u') return null;

    const braced = text.len - slash > 2 and text[slash + 2] == '{';
    const from: u32 = if (braced) slash + 3 else slash + 2;

    const close: u32 = if (braced)
        @intCast(std.mem.findScalarPos(u8, text, from, '}') orelse return null)
    else blk: {
        if (text.len - from < 4) return null;
        break :blk from + 4;
    };

    if (close > text.len) return null;
    if (close == from) return null;

    const value = hex_scalar(text[from..close]) orelse return null;
    const width = if (braced) close + 1 - slash else close - slash;

    return .{ .value = value, .width = width };
}

fn hex_scalar(digits: []const u8) ?u32 {
    assert(digits.len > 0);
    assert(digits.len <= std.math.maxInt(u32));

    var value: u32 = 0;

    for (digits) |byte| {
        if (!std.ascii.isHex(byte)) return null;

        const digit: u32 = std.fmt.charToDigit(byte, 16) catch unreachable;

        value = (value << 4) | digit;

        if (value > 0x10ffff) return null;
    }

    assert(value <= 0x10ffff);

    return value;
}

fn names_a_start(value: u32) bool {
    if (value == '$') return true;
    if (value == '_') return true;
    if (value < 0x80) return std.ascii.isAlphabetic(@intCast(value));
    if (value > 0x10ffff) return false;
    return unicode.is_id_start(@intCast(value));
}

fn names_a_part(value: u32) bool {
    if (value == 0x200c) return true;
    if (value == 0x200d) return true;
    if (names_a_start(value)) return true;
    if (value < 0x80) return std.ascii.isDigit(@intCast(value));
    if (value > 0x10ffff) return false;
    return unicode.is_id_continue(@intCast(value));
}

fn string_scanned(source: []const u8, offset: u32, quote: u8) Scanned {
    assert(offset < source.len);
    assert(source[offset] == quote);

    const end = primitives.string_scan_continued(source, offset, quote);
    const text = source[offset..end];

    if (string_closed(text, quote)) {
        if (template.escapes_valid(text, false)) return .{ .kind = .string, .end = end };
    }

    return .{ .kind = .error_token, .end = end, .coarse = .string };
}

fn string_closed(text: []const u8, quote: u8) bool {
    assert(text.len > 0);
    assert(text[0] == quote);

    if (text.len < 2) return false;
    if (text[text.len - 1] != quote) return false;

    var escapes: u32 = 0;
    var back = text.len - 1;

    while (back > 1) : (back -= 1) {
        if (text[back - 1] != '\\') break;

        escapes += 1;
    }

    return escapes % 2 == 0;
}

fn number_scanned(source: []const u8, offset: u32) Scanned {
    assert(offset < source.len);

    const end = javascript_number_scan(source, offset);

    assert(end > offset);

    if (number_valid(source[offset..end])) return .{ .kind = .number, .end = end };
    return .{ .kind = .error_token, .end = end, .coarse = .number };
}

fn javascript_number_scan(source: []const u8, start: u32) u32 {
    assert(start < source.len);
    assert(std.ascii.isDigit(source[start]) or source[start] == '.');

    const prefixed = source[start] == '0' and is_radix_mark(scan.byte_at(source, start + 1));
    var dotted = source[start] == '.';
    var exponented = false;
    var offset = start + @intFromBool(dotted);

    while (offset < source.len) {
        const byte = source[offset];
        const starts_exponent = !prefixed and !exponented and std.ascii.toLower(byte) == 'e';

        if (starts_exponent) {
            exponented = true;

            const next = scan.byte_at(source, offset + 1);
            const signed = next == '+' or next == '-';

            if (signed) {
                offset += 2;

                continue;
            }

            offset += 1;

            continue;
        }

        if (byte == '.') {
            if (dotted) break;
            if (prefixed) break;
            if (exponented) break;
            if (!decimal_takes_dot(source[start..offset])) break;

            dotted = true;
            offset += 1;

            continue;
        }

        if (!scan.is_javascript_identifier_part(byte)) break;

        offset += 1;
    }

    assert(offset > start);
    assert(offset <= source.len);

    return offset;
}

fn is_radix_mark(byte: ?u8) bool {
    const held = byte orelse return false;

    return switch (std.ascii.toLower(held)) {
        'b', 'o', 'x' => true,
        else => false,
    };
}

fn decimal_takes_dot(prefix: []const u8) bool {
    assert(prefix.len > 0);
    assert(prefix.len <= std.math.maxInt(u32));

    if (prefix[prefix.len - 1] == 'n') return false;
    if (prefix.len < 2) return true;
    if (prefix[0] != '0') return true;

    for (prefix[1..]) |byte| {
        if (byte < '0') return true;
        if (byte > '7') return true;
    }

    return false;
}

fn number_valid(text: []const u8) bool {
    assert(text.len > 0);

    if (text.len >= 2) {
        if (text[0] == '0') {
            const radix: ?Radix = switch (std.ascii.toLower(text[1])) {
                'b' => .binary,
                'o' => .octal,
                'x' => .hexadecimal,
                else => null,
            };

            if (radix) |held| return radix_valid(text[2..], held);
        }
    }

    const big = text[text.len - 1] == 'n';
    const mantissa = if (big) text[0 .. text.len - 1] else text;
    if (mantissa.len == 0) return false;

    const legacy = mantissa.len >= 2 and mantissa[0] == '0' and std.ascii.isDigit(mantissa[1]);
    if (legacy) return !big and legacy_valid(mantissa);

    if (mantissa.len >= 2) {
        if (mantissa[0] == '0') {
            if (mantissa[1] == '_') return false;
        }
    }

    return decimal_valid(mantissa, big);
}

fn radix_valid(text: []const u8, radix: Radix) bool {
    assert(radix == .binary or radix == .octal or radix == .hexadecimal);
    assert(text.len <= std.math.maxInt(u32));

    const big = text.len > 0 and text[text.len - 1] == 'n';
    const digits = if (big) text[0 .. text.len - 1] else text;
    const end = digits_scanned(digits, 0, radix) orelse return false;

    return end == digits.len;
}

fn legacy_valid(text: []const u8) bool {
    assert(text.len >= 2);
    assert(text[0] == '0');

    var at: usize = 0;

    while (at < text.len) : (at += 1) {
        if (!std.ascii.isDigit(text[at])) break;
    }

    if (at == text.len) return true;
    if (std.mem.findAny(u8, text[0..at], "89") == null) return false;
    return decimal_tail_valid(text, at, .{ .integer = true, .big = false });
}

fn decimal_valid(text: []const u8, big: bool) bool {
    assert(text.len > 0);

    if (text[0] == '.') return decimal_tail_valid(text, 0, .{ .integer = false, .big = big });

    const end = digits_scanned(text, 0, .decimal) orelse return false;
    return decimal_tail_valid(text, end, .{ .integer = true, .big = big });
}

fn decimal_tail_valid(text: []const u8, from: usize, tail: DecimalTail) bool {
    assert(from <= text.len);

    var at = from;
    const dotted = at < text.len and text[at] == '.';

    if (dotted) {
        if (tail.big) return false;

        at += 1;

        const fraction_follows = at < text.len and std.ascii.isDigit(text[at]);

        if (fraction_follows) {
            at = digits_scanned(text, at, .decimal) orelse return false;
        } else {
            if (!tail.integer) return false;
        }
    }

    const exponent_follows = at < text.len and std.ascii.toLower(text[at]) == 'e';

    if (exponent_follows) {
        if (tail.big) return false;

        at += 1;

        const signed = at < text.len and (text[at] == '+' or text[at] == '-');

        if (signed) at += 1;

        at = digits_scanned(text, at, .decimal) orelse return false;
    }

    return at == text.len;
}

fn digits_scanned(text: []const u8, from: usize, radix: Radix) ?usize {
    assert(from <= text.len);
    assert(@backingInt(radix) >= 2);
    assert(@backingInt(radix) <= 16);

    if (from >= text.len) return null;
    if (!digit_of(text[from], radix)) return null;

    var at = from + 1;

    while (at < text.len) {
        if (digit_of(text[at], radix)) {
            at += 1;

            continue;
        }

        const separated = text[at] == '_' and at + 1 < text.len and digit_of(text[at + 1], radix);
        if (!separated) break;

        at += 2;
    }

    assert(at <= text.len);

    return at;
}

fn digit_of(byte: u8, radix: Radix) bool {
    const base = @backingInt(radix);

    assert(base >= 2);
    assert(base <= 16);

    if (!std.ascii.isAlphanumeric(byte)) return false;

    const value = std.fmt.charToDigit(byte, base) catch |err| switch (err) {
        error.InvalidCharacter => return false,
    };

    return value < base;
}

fn hash_scanned(source: []const u8, offset: u32) Scanned {
    assert(offset < source.len);
    assert(source[offset] == '#');

    const shebang = offset == 0 and scan.byte_at(source, 1) == '!';
    if (shebang) return .{ .kind = .comment, .end = line_end(source, offset) };

    const private_word = offset + 1 < source.len and opens_a_word(source, offset + 1);

    if (private_word) {
        const end = identifier_escaped_scan(source, offset + 1);
        if (!escapes_named(source[offset + 1 .. end])) {
            return .{ .kind = .error_token, .end = end, .coarse = .identifier };
        }

        return .{ .kind = .private_identifier, .end = end };
    }

    return .{ .kind = .error_token, .end = offset + 1 };
}

fn dot_scanned(source: []const u8, offset: u32) Scanned {
    assert(offset < source.len);
    assert(source[offset] == '.');

    if (std.mem.startsWith(u8, source[offset..], "...")) {
        return .{ .kind = .dot_dot_dot, .end = offset + 3 };
    }

    const next = scan.byte_at(source, offset + 1) orelse 0;
    if (std.ascii.isDigit(next)) return number_scanned(source, offset);
    return .{ .kind = .dot, .end = offset + 1 };
}

fn allows_html_comments(typed: bool, goal: Goal) bool {
    const result = !typed and goal != .module;

    if (goal == .module) assert(!result);
    if (typed) assert(!result);

    return result;
}

fn operator_scanned(source: []const u8, offset: u32, typed: bool, goal: Goal) Scanned {
    assert(offset < source.len);
    assert(source.len <= std.math.maxInt(u32));

    const html_shift = allows_html_comments(typed, goal) and
        std.mem.startsWith(u8, source[offset..], "<<!--");
    if (html_shift) return .{ .kind = .less, .end = offset + 1 };

    if (!typed) {
        if (shift_scanned(source, offset)) |scanned| return scanned;
    }

    if (typed) {
        if (std.mem.startsWith(u8, source[offset..], "<<")) {
            if (jsx.arrow_after_angles(source, offset + 1, true)) {
                return .{ .kind = .less, .end = offset + 1 };
            }
        }
    }

    if (offset + 4 <= source.len) {
        if (std.mem.eql(u8, source[offset..][0..4], ">>>=")) {
            return .{ .kind = .greater_greater_greater_equal, .end = offset + 4 };
        }
    }

    if (offset + 3 <= source.len) {
        if (operators_three.get(source[offset..][0..3])) |kind| {
            return .{ .kind = kind, .end = offset + 3 };
        }
    }

    if (operator_two(source, offset)) |kind| return .{ .kind = kind, .end = offset + 2 };

    const byte = source[offset];

    if (byte >= 0x80) {
        const width: u32 = if (unicode.decode(source, offset)) |scalar| scalar.width else 1;
        return .{ .kind = .error_token, .end = offset + width };
    }

    return .{ .kind = operator_one(byte), .end = offset + 1 };
}

fn greater_run(source: []const u8, offset: u32) u32 {
    assert(offset < source.len);
    assert(source[offset] == '>');

    var run: u32 = 0;

    for (source[offset..]) |byte| {
        if (byte != '>') break;

        run += 1;
    }

    assert(run > 0);

    return run;
}

fn type_target_start(held: []const Token, bound: usize) ?usize {
    assert(bound < held.len);
    assert(held.len <= std.math.maxInt(u32));

    const kind = Kind.of_u16(held[bound].code) orelse return null;

    if (kind == .brace_close) return matching_opener(held, bound);
    if (kind == .bracket_close) return matching_opener(held, bound);

    const named = switch (kind) {
        .identifier, .number, .private_identifier, .string => true,
        else => held[bound].kind == .keyword or is_word(kind),
    };

    if (!named) return null;
    return bound;
}

fn matching_opener(held: []const Token, close: usize) ?usize {
    assert(close < held.len);
    assert(held.len <= std.math.maxInt(u32));

    var depth: u32 = 1;
    var index = close;

    for (0..type_scan_max) |_| {
        if (index == 0) return null;

        index -= 1;

        const kind = Kind.of_u16(held[index].code) orelse return null;

        switch (kind) {
            .brace_close, .bracket_close, .paren_close => depth += 1,
            .brace_open, .bracket_open, .paren_open, .substitution_start => {
                depth -= 1;

                if (depth == 0) {
                    assert(index < close);

                    return index;
                }
            },
            else => {},
        }
    }

    return null;
}

fn colon_opens_return_type(held: []const Token, colon: usize) bool {
    assert(colon < held.len);
    assert(Kind.of_u16(held[colon].code) == .colon);

    const before = coded_before(held, colon) orelse return false;
    if (Kind.of_u16(held[before].code) != .paren_close) return false;

    const open = matching_opener(held, before) orelse return true;
    var depth: u32 = 0;
    var index = open;

    for (0..type_scan_max) |_| {
        index = coded_before(held, index) orelse return true;

        const kind = Kind.of_u16(held[index].code) orelse return true;

        switch (kind) {
            .brace_close, .bracket_close, .paren_close => depth += 1,
            .brace_open, .bracket_open, .paren_open, .substitution_start => {
                if (depth == 0) return true;

                depth -= 1;
            },
            .semicolon, .colon, .equal, .function_keyword, .arrow => {
                if (depth == 0) return true;
            },
            .case_keyword => if (depth == 0) return false,
            else => {},
        }
    }

    return true;
}

fn extends_in_type_parameters(held: []const Token, extends_at: usize) bool {
    assert(extends_at < held.len);
    assert(Kind.of_u16(held[extends_at].code) == .extends_keyword);

    var angles: u32 = 0;
    var depth: u32 = 0;
    var index = extends_at;

    for (0..type_scan_max) |_| {
        if (index == 0) return false;

        index -= 1;

        if (held[index].kind == .comment) continue;

        const kind = Kind.of_u16(held[index].code) orelse return false;
        const flat = depth == 0 and angles == 0;

        switch (kind) {
            .brace_close, .bracket_close, .paren_close => depth += 1,
            .brace_open, .bracket_open, .paren_open, .substitution_start => {
                if (depth == 0) return false;

                depth -= 1;
            },
            .greater => if (depth == 0) {
                angles += 1;
            },
            .less => if (depth == 0) {
                if (angles == 0) return true;

                angles -= 1;
            },
            .colon, .equal, .question, .semicolon => if (flat) return false,
            else => {},
        }
    }

    return false;
}

fn ternary_open_in_group(held: []const Token, from: usize) bool {
    assert(from < held.len);
    assert(held.len <= std.math.maxInt(u32));

    var colons: u32 = 0;
    var depth: u32 = 0;
    var index = from;

    for (0..type_scan_max) |_| {
        if (index == 0) return false;

        index -= 1;

        if (held[index].kind == .comment) continue;

        const kind = Kind.of_u16(held[index].code) orelse return false;

        switch (kind) {
            .brace_close, .bracket_close, .paren_close => depth += 1,
            .brace_open, .bracket_open, .paren_open, .substitution_start => {
                if (depth == 0) return false;

                depth -= 1;
            },
            .semicolon => if (depth == 0) return false,
            .colon => if (depth == 0) {
                colons += 1;
            },
            .question => if (depth == 0) {
                if (colons == 0) return true;

                colons -= 1;
            },
            else => {},
        }
    }

    return false;
}

fn declaration_list_before(source: []const u8, held: []const Token, comma: usize) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(comma < held.len);
    assert(Kind.of_u16(held[comma].code) == .comma);

    var depth: u32 = 0;
    var index = comma;

    for (0..type_scan_max) |_| {
        if (index == 0) return false;

        index -= 1;

        if (held[index].kind == .comment) continue;

        const kind = Kind.of_u16(held[index].code) orelse return false;

        switch (kind) {
            .brace_close, .bracket_close, .paren_close => depth += 1,
            .brace_open, .bracket_open, .paren_open, .substitution_start => {
                if (depth == 0) return false;

                depth -= 1;
            },
            .semicolon => if (depth == 0) return false,
            .const_keyword, .let_keyword, .var_keyword => if (depth == 0) return true,
            .identifier => if (depth == 0) {
                if (std.mem.eql(u8, held[index].text(source), "using")) return true;
            },
            else => {},
        }
    }

    return false;
}

fn paren_enclosed(held: []const Token, from: usize) bool {
    assert(from < held.len);

    var depth: u32 = 0;
    var at = from;

    for (0..held.len) |_| {
        if (at == 0) return false;

        at -= 1;

        const kind = Kind.of_u16(held[at].code) orelse return false;

        switch (kind) {
            .brace_close, .bracket_close, .paren_close => depth += 1,
            .brace_open, .bracket_open, .substitution_start => {
                if (depth == 0) return false;

                depth -= 1;
            },
            .paren_open => {
                if (depth == 0) return true;

                depth -= 1;
            },
            else => {},
        }
    }

    return false;
}

fn names_a_method(held: []const Token, index: usize) bool {
    assert(index < held.len);
    assert(Kind.of_u16(held[index].code) == .class_keyword);

    for (held[index + 1 ..]) |token| {
        if (token.kind != .comment) return Kind.of_u16(token.code) == .paren_open;
    }

    return false;
}

fn coded_before(held: []const Token, index: usize) ?usize {
    assert(index <= held.len);

    var at = index;

    for (0..held.len) |_| {
        if (at == 0) return null;

        at -= 1;

        assert(at < index);

        if (held[at].kind != .comment) return at;
    }

    return null;
}

fn shift_scanned(source: []const u8, offset: u32) ?Scanned {
    assert(offset < source.len);

    const rest = source[offset..];

    if (std.mem.startsWith(u8, rest, ">>>")) {
        if (scan.byte_at(source, offset + 3) == '=') return null;
        return .{ .kind = .greater_greater_greater, .end = offset + 3 };
    }

    if (std.mem.startsWith(u8, rest, ">>")) {
        if (scan.byte_at(source, offset + 2) == '=') return null;
        return .{ .kind = .greater_greater, .end = offset + 2 };
    }

    return null;
}

fn operator_two(source: []const u8, offset: u32) ?Kind {
    assert(offset <= source.len);

    if (offset + 2 > source.len) return null;

    const kind = operators_two.get(source[offset..][0..2]) orelse return null;

    if (kind == .question_dot) {
        const after = offset + 2;

        if (after < source.len) {
            if (std.ascii.isDigit(source[after])) return null;
        }
    }

    assert(kind.is_token());

    return kind;
}

fn operator_one(byte: u8) Kind {
    assert(!std.ascii.isAlphanumeric(byte));

    const result: Kind = switch (byte) {
        '!' => .bang,
        '%' => .percent,
        '&' => .ampersand,
        '(' => .paren_open,
        ')' => .paren_close,
        '*' => .star,
        '+' => .plus,
        ',' => .comma,
        '-' => .minus,
        '.' => .dot,
        '/' => .slash,
        ':' => .colon,
        ';' => .semicolon,
        '<' => .less,
        '=' => .equal,
        '>' => .greater,
        '?' => .question,
        '@' => .at,
        '[' => .bracket_open,
        ']' => .bracket_close,
        '^' => .caret,
        '|' => .bar,
        '~' => .tilde,
        else => .error_token,
    };

    assert(result.is_token());

    return result;
}

fn coarse_word_of(text: []const u8, typed: bool) ?Token.Kind {
    assert(text.len > 0);

    const typed_word = if (typed) words_typescript.get(text) else null;
    const kind = typed_word orelse words.get(text) orelse return null;

    assert(kind == .keyword);

    return kind;
}

pub fn keyword_or_name(text: []const u8, typed: bool) Token.Kind {
    assert(text.len > 0);

    if (std.mem.eql(u8, text, "function")) return .{ .keyword = .function };

    const kind = coarse_word_of(text, typed) orelse return .identifier;

    assert(kind == .keyword);

    return kind;
}

fn open_before(held: []const Token, close: usize) ?usize {
    assert(close < held.len);
    assert(Kind.of_u16(held[close].code) == .paren_close);

    var index = close;
    var depth: u32 = 1;

    while (coded_before(held, index)) |before| {
        assert(before < index);

        index = before;

        switch (Kind.of_u16(held[index].code) orelse continue) {
            .paren_close => depth += 1,
            .paren_open => depth -= 1,
            else => {},
        }

        if (depth == 0) return index;
    }

    return null;
}

fn opens_a_word(source: []const u8, offset: u32) bool {
    assert(offset < source.len);

    if (is_identifier_start_dollar_at(source, offset)) return true;
    return opens_an_escape(source, offset);
}

fn is_identifier_start_dollar_at(source: []const u8, offset: u32) bool {
    assert(offset <= source.len);

    if (scan.byte_at(source, offset) == '$') return true;

    const start = primitives.is_identifier_start;
    return primitives.is_identifier_start_with(source, offset, start, unicode.is_id_start);
}

fn opens_an_escape(source: []const u8, offset: u32) bool {
    assert(offset < source.len);

    if (source[offset] != '\\') return false;
    return scan.byte_at(source, offset + 1) == 'u';
}

fn identifier_escaped_scan(source: []const u8, start: u32) u32 {
    assert(start < source.len);
    assert(is_identifier_start_dollar_at(source, start) or opens_an_escape(source, start));

    var offset = start;

    while (offset < source.len) {
        const byte = source[offset];

        if (byte == '\\') {
            if (!opens_an_escape(source, offset)) break;

            offset = escape_end(source, offset);

            continue;
        }

        if (byte < 0x80) {
            if (!scan.is_javascript_identifier_part(byte)) break;

            offset += 1;

            continue;
        }

        const scalar = unicode.decode(source, offset) orelse break;
        if (!unicode.is_id_continue(scalar.value)) break;

        offset += scalar.width;
    }

    assert(offset > start);
    assert(offset <= source.len);

    return offset;
}

fn escape_end(source: []const u8, offset: u32) u32 {
    assert(opens_an_escape(source, offset));

    const digits = offset + 2;
    if (scan.byte_at(source, digits) == '{') return escape_braced_end(source, digits);

    const ceiling: u32 = @intCast(@min(source.len, digits + escape_hex_digits_max));
    var end = digits;

    while (end < ceiling) : (end += 1) {
        if (!std.ascii.isHex(source[end])) break;
    }

    assert(end >= digits);
    assert(end <= source.len);

    return end;
}

fn escape_braced_end(source: []const u8, open: u32) u32 {
    assert(open < source.len);
    assert(source[open] == '{');

    var cursor = open + 1;

    while (cursor < source.len) : (cursor += 1) {
        if (!std.ascii.isHex(source[cursor])) break;
    }

    if (cursor < source.len) {
        if (source[cursor] == '}') {
            assert(cursor + 1 <= source.len);

            return cursor + 1;
        }
    }

    assert(cursor > open);
    assert(cursor <= source.len);

    return cursor;
}

fn contextual_of(text: []const u8, typed: bool) ?Contextual {
    assert(text.len > 0);

    if (typed) {
        if (contextual_ts.get(text)) |held| return held;
    }

    return contextual_js.get(text);
}

fn contains_line_terminator(slice: []const u8) bool {
    assert(slice.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    while (offset < slice.len) : (offset += 1) {
        const byte = slice[offset];
        if (byte == '\n') return true;
        if (byte == '\r') return true;

        const unicode_break = byte >= 0x80 and terminates_a_line(slice, offset);
        if (unicode_break) return true;
    }

    return false;
}

fn trivia_skip(source: []const u8, start: u32, typed: bool) u32 {
    assert(start <= source.len);

    var offset = start;

    for (0..source.len - start + 1) |_| {
        if (offset >= source.len) break;

        const blank = whitespace_end(source, offset, typed);

        if (blank > offset) {
            offset = blank;

            continue;
        }

        if (source[offset] != '/') break;

        const next = scan.byte_at(source, offset + 1);

        if (next == '/') {
            offset = line_end(source, offset);
        } else if (next == '*') {
            offset = comment_block_scan(source, offset) orelse @intCast(source.len);
        } else {
            break;
        }
    }

    assert(offset >= start);
    assert(offset <= source.len);

    return offset;
}

fn inline_trivia_skip(source: []const u8, start: u32, typed: bool) u32 {
    assert(start <= source.len);

    var offset = start;

    for (0..source.len - start + 1) |_| {
        if (offset >= source.len) break;

        const byte = source[offset];
        if (byte == '\n') break;
        if (byte == '\r') break;

        if (byte < 0x80) {
            const inline_space = byte == ' ' or byte == '\t' or byte == 0x0b or byte == 0x0c;

            if (inline_space) {
                offset += 1;

                continue;
            }

            const block_comment = byte == '/' and scan.byte_at(source, offset + 1) == '*';

            if (block_comment) {
                const close = comment_block_scan(source, offset) orelse break;
                if (contains_line_terminator(source[offset..close])) break;

                offset = close;

                continue;
            }

            break;
        }

        const scalar = unicode.decode(source, offset) orelse break;
        if (unicode.is_line_terminator(scalar.value)) break;

        const untyped_nel = !typed and scalar.value == 0x0085;
        if (untyped_nel) break;
        if (!unicode.is_whitespace(scalar.value)) break;

        offset += scalar.width;
    }

    assert(offset >= start);
    assert(offset <= source.len);

    return offset;
}

fn method_opens_at(source: []const u8, from: u32, typed: bool) bool {
    assert(from <= source.len);

    const offset = trivia_skip(source, from, typed);
    const byte = scan.byte_at(source, offset) orelse return false;
    if (byte == '(') return true;
    if (!typed) return false;
    if (byte != '<') return false;

    const after = type_arguments_end(source, offset) orelse return false;
    const paren = trivia_skip(source, after, typed);
    return scan.byte_at(source, paren) == '(';
}

fn call_paren_at(source: []const u8, from: u32, typed: bool) ?u32 {
    assert(from <= source.len);

    var offset = from;
    const typed_angles = typed and scan.byte_at(source, offset) == '<';

    if (typed_angles) {
        const after = type_arguments_end(source, offset) orelse return null;
        offset = trivia_skip(source, after, typed);
    }

    if (scan.byte_at(source, offset) != '(') return null;
    assert(offset < source.len);

    return offset;
}

fn assertion_member_call(source: []const u8, dot: u32, typed: bool) bool {
    assert(dot < source.len);
    assert(source[dot] == '.');

    const first = member_word_after_dot(source, dot, typed) orelse return false;
    const name = source[first.offset..first.end];
    if (!scan.word_in(&assertion_methods, name)) return false;

    var cursor = trivia_skip(source, first.end, typed);
    const strict_dot = std.mem.eql(u8, name, "strict") and scan.byte_at(source, cursor) == '.';

    if (strict_dot) {
        const second = member_word_after_dot(source, cursor, typed) orelse return false;
        const sub = source[second.offset..second.end];
        if (!scan.word_in(&assertion_methods, sub)) return false;
        if (std.mem.eql(u8, sub, "strict")) return false;

        cursor = trivia_skip(source, second.end, typed);
    }

    return call_paren_at(source, cursor, typed) != null;
}

fn member_word_after_dot(source: []const u8, dot: u32, typed: bool) ?WordSpan {
    assert(dot < source.len);
    assert(source[dot] == '.');

    const start = trivia_skip(source, dot + 1, typed);
    var stop = start;

    while (stop < source.len) : (stop += 1) {
        if (!scan.is_identifier_part(source[stop])) break;
    }

    if (stop == start) return null;
    return .{ .offset = start, .end = stop };
}

fn type_arguments_end(source: []const u8, from: u32) ?u32 {
    assert(from < source.len);
    assert(source[from] == '<');

    const limit: u32 = @intCast(source.len);
    var depth: u32 = 0;
    var offset = from;

    for (0..paren_head_bytes_max) |_| {
        if (offset >= limit) return null;

        const byte = source[offset];
        if (byte == ';') return null;

        const arrow = byte == '=' and scan.byte_at(source, offset + 1) == '>';

        if (arrow) {
            offset += 2;

            continue;
        }

        const logical_and = byte == '&' and scan.byte_at(source, offset + 1) == '&';
        if (logical_and) return null;

        const logical_or = byte == '|' and scan.byte_at(source, offset + 1) == '|';
        if (logical_or) return null;

        const quoted = byte == '"' or byte == '\'';

        if (quoted) {
            offset = primitives.string_scan_continued(source, offset, byte);

            continue;
        }

        if (byte == '<') depth += 1;

        if (byte == '>') {
            assert(depth > 0);

            depth -= 1;

            if (depth == 0) {
                const end = offset + 1;

                assert(end <= limit);

                return end;
            }
        }

        offset += 1;
    }

    return null;
}

fn balanced_paren_end(source: []const u8, from: u32, typed: bool) ?u32 {
    assert(from < source.len);
    assert(source[from] == '(');

    const limit: u32 = @intCast(source.len);
    var depth: u32 = 0;
    var offset = from;

    for (0..paren_head_bytes_max) |_| {
        if (offset >= limit) return null;

        const byte = source[offset];
        const quoted = byte == '"' or byte == '\'';

        if (quoted) {
            offset = primitives.string_scan_continued(source, offset, byte);

            continue;
        }

        const line_comment = byte == '/' and scan.byte_at(source, offset + 1) == '/';

        if (line_comment) {
            offset = line_end(source, offset);

            continue;
        }

        const block_comment = byte == '/' and scan.byte_at(source, offset + 1) == '*';

        if (block_comment) {
            offset = comment_block_scan(source, offset) orelse return null;

            continue;
        }

        if (byte == '(') depth += 1;

        if (byte == ')') {
            assert(depth > 0);

            depth -= 1;

            if (depth == 0) {
                const end = offset + 1;

                assert(end <= limit);

                return end;
            }
        }

        const step = if (byte >= 0x80) whitespace_width(source, offset, typed) else 0;
        offset += if (step > 0) step else 1;
    }

    return null;
}

fn is_binary_word(word: []const u8) bool {
    assert(word.len > 0);

    const binary_words = [_][]const u8{
        "as",
        "extends",
        "in",
        "instanceof",
        "is",
        "of",
        "satisfies",
    };

    return scan.word_in(&binary_words, word);
}

fn contextual_binding_word(
    options: *const struct { source: []const u8, word: []const u8 },
    word_end: u32,
    typed: bool,
) bool {
    assert(options.word.len > 0);
    assert(word_end <= options.source.len);

    if (std.mem.eql(u8, options.word, "in")) return false;
    if (std.mem.eql(u8, options.word, "instanceof")) return false;
    if (std.mem.eql(u8, options.word, "extends")) return false;

    const after = trivia_skip(options.source, word_end, typed);
    const byte = scan.byte_at(options.source, after) orelse return true;

    switch (byte) {
        ';', ',', ':' => return true,
        else => {},
    }

    if (byte == '=') {
        const second = scan.byte_at(options.source, after + 1);
        return second != '=' and second != '>';
    }

    if (!opens_a_word(options.source, after)) return false;

    const word_after_end = identifier_escaped_scan(options.source, after);
    const word_after = options.source[after..word_after_end];
    return std.mem.eql(u8, word_after, "of") or std.mem.eql(u8, word_after, "in");
}

fn starts_unary_operand(source: []const u8, offset: u32) bool {
    assert(offset < source.len);

    const byte = source[offset];

    if (opens_a_word(source, offset)) {
        const end = identifier_escaped_scan(source, offset);
        return !is_binary_word(source[offset..end]);
    }

    if (std.ascii.isDigit(byte)) return true;

    return switch (byte) {
        '"', '\'', '`', '(', '[', '{', '~' => true,
        '!' => scan.byte_at(source, offset + 1) != '=',
        '+' => scan.byte_at(source, offset + 1) != '=',
        '-' => scan.byte_at(source, offset + 1) != '=',
        '.' => std.ascii.isDigit(scan.byte_at(source, offset + 1) orelse 0),
        else => false,
    };
}

fn starts_a_type(source: []const u8, offset: u32) bool {
    assert(offset < source.len);

    const byte = source[offset];

    if (opens_a_word(source, offset)) {
        const end = identifier_escaped_scan(source, offset);
        return !is_binary_word(source[offset..end]);
    }

    if (std.ascii.isDigit(byte)) return true;

    return switch (byte) {
        '"', '\'', '`', '(', '[', '{', '<', '|', '&' => true,
        '-' => std.ascii.isDigit(scan.byte_at(source, offset + 1) orelse 0),
        else => false,
    };
}

fn names_a_binding(previous: Token.Kind, text: []const u8) bool {
    assert(text.len > 0);
    assert(previous != .comment);

    const declares = switch (previous) {
        .keyword => |keyword| keyword == .constant or keyword == .mutable,
        else => false,
    };

    if (!declares) return false;
    return scan.word_in(&contextual_words, text);
}

fn space_skip_forward(source: []const u8, start: u32) u32 {
    assert(start <= source.len);

    var cursor = start;

    while (cursor < source.len) : (cursor += 1) {
        const byte = source[cursor];
        const blank = byte == ' ' or byte == '\t';
        if (!blank) break;
    }

    assert(cursor >= start);
    assert(cursor <= source.len);

    return cursor;
}

fn function_keyword(source: []const u8, end: u32, typed: bool) Token.Keyword {
    assert(end <= source.len);

    var offset = trivia_skip(source, end, typed);

    if (scan.byte_at(source, offset) == '*') offset = trivia_skip(source, offset + 1, typed);

    assert(offset >= end);

    const named = offset < source.len and opens_a_word(source, offset);
    if (named) return .function;
    return .lambda;
}

fn opens_a_line(source: []const u8, start: u32) bool {
    assert(start <= source.len);

    const mark = scan.mark_width(source);
    var cursor = start;

    while (cursor > mark) {
        const byte = source[cursor - 1];
        if (byte == '\n') return true;
        if (byte == '\r') return true;

        if (byte < 0x80) {
            if (!scan.is_ascii_whitespace(byte)) return false;

            cursor -= 1;

            continue;
        }

        const scalar = unicode.decode_before(source, cursor) orelse return false;
        if (unicode.is_line_terminator(scalar.value)) return true;
        if (!unicode.is_whitespace(scalar.value)) return false;

        cursor -= scalar.width;
    }

    return true;
}

fn line_end(source: []const u8, start: u32) u32 {
    assert(start <= source.len);

    var offset = start;

    while (offset < source.len) : (offset += 1) {
        const byte = source[offset];
        if (byte == '\n') break;
        if (byte == '\r') break;
        if (terminates_a_line(source, offset)) break;
    }

    assert(offset >= start);
    assert(offset <= source.len);

    return offset;
}

fn terminates_a_line(source: []const u8, offset: u32) bool {
    assert(offset < source.len);

    if (source[offset] < 0x80) return false;

    const scalar = unicode.decode(source, offset) orelse return false;
    return unicode.is_line_terminator(scalar.value);
}

fn comment_block_scan(source: []const u8, start: u32) ?u32 {
    assert(start + 1 < source.len);
    assert(source[start] == '/');
    assert(source[start + 1] == '*');

    const close = std.mem.findPos(u8, source, start + 2, "*/") orelse return null;

    assert(close >= start + 2);

    return @intCast(close + 2);
}

pub fn diagnose_error_token(
    source: []const u8,
    bounds: struct { end: u32, offset: u32 },
) Malformed {
    assert(bounds.offset < bounds.end);
    assert(bounds.end <= source.len);

    const text = source[bounds.offset..bounds.end];
    const lead = text[0];

    if (lead == '"') return diagnose_string(text, bounds.offset, lead);
    if (lead == '\'') return diagnose_string(text, bounds.offset, lead);

    const block_comment = lead == '/' and text.len >= 2 and text[1] == '*';
    if (block_comment) return .{ .offset = bounds.offset, .reason = .unterminated_block_comment };

    const numeric = std.ascii.isDigit(lead) or (lead == '.' and text.len > 1);
    if (numeric) return diagnose_number(text, bounds.offset);

    const bare_hash = lead == '#' and text.len == 1;
    if (bare_hash) return .{ .offset = bounds.offset, .reason = .unexpected_hash };
    if (lead == '\\') return .{ .offset = bounds.offset, .reason = .invalid_unicode_escape };

    const bare_gt = lead == '>' and text.len == 1;
    if (bare_gt) return .{ .offset = bounds.offset, .reason = .unexpected_jsx_gt };

    const bare_rbrace = lead == '}' and text.len == 1;
    if (bare_rbrace) return .{ .offset = bounds.offset, .reason = .unexpected_jsx_rbrace };

    if (std.mem.findScalar(u8, text, '\\')) |slash| {
        const at = bounds.offset + @as(u32, @intCast(slash));
        return .{ .offset = at, .reason = .invalid_identifier_escape };
    }

    return .{ .offset = bounds.offset, .reason = .unexpected_character };
}

fn diagnose_string(text: []const u8, offset: u32, quote: u8) Malformed {
    assert(text.len > 0);
    assert(text[0] == quote);
    assert(offset < std.math.maxInt(u32));

    if (!string_closed(text, quote)) return .{ .offset = offset, .reason = .unterminated_string };

    if (template.escape_error(text, false)) |fault| {
        const reason: MalformedReason = switch (fault.reason) {
            .code_point_out_of_bounds => .unicode_code_point_out_of_bounds,
            .decimal_escape => .non_octal_decimal_escape,
            .invalid_hex => .invalid_hex_escape,
            .invalid_unicode => .invalid_unicode_escape,
            .octal_escape => .octal_escape_in_template,
        };

        return .{ .offset = offset + fault.offset, .reason = reason };
    }

    return .{ .offset = offset, .reason = .unterminated_string };
}

fn diagnose_number(text: []const u8, offset: u32) Malformed {
    assert(text.len > 0);
    assert(offset < std.math.maxInt(u32));

    const radix_prefixed = text.len >= 2 and text[0] == '0' and is_radix_mark(text[1]);

    if (radix_prefixed) {
        const radix: Radix = switch (std.ascii.toLower(text[1])) {
            'b' => .binary,
            'o' => .octal,
            'x' => .hexadecimal,
            else => unreachable,
        };

        return diagnose_radix_number(text, offset, radix);
    }

    const end = bigint_end(text, 0, .decimal) orelse return diagnose_decimal_number(text, offset);
    const fault = diagnose_decimal_number(text[0..end], offset);
    const legacy = text[0] == '0' and end > 2;
    if (legacy) return fault;
    if (end == text.len) return fault;
    if (fault.reason != .identifier_after_number) return fault;
    return .{ .offset = offset + end, .reason = .identifier_after_number };
}

fn bigint_end(text: []const u8, start: u32, radix: Radix) ?u32 {
    assert(start <= text.len);
    assert(text.len <= std.math.maxInt(u32));

    for (text[start..], start..) |byte, index| {
        if (byte == 'n') {
            const end: u32 = @intCast(index + 1);

            assert(end > start);

            return end;
        }

        const fractional = radix == .decimal and std.mem.findScalar(u8, ".eE", byte) != null;
        const numeric = fractional or byte == '_' or digit_of(byte, radix);
        if (!numeric) return null;
    }

    return null;
}

fn diagnose_decimal_number(text: []const u8, offset: u32) Malformed {
    assert(text.len > 0);
    assert(offset < std.math.maxInt(u32));

    const bigint_suffix = text[text.len - 1] == 'n' and text.len > 1;

    if (bigint_suffix) {
        if (std.mem.findAny(u8, text, ".eE") != null) {
            return .{ .offset = offset, .reason = .invalid_bigint };
        }
    }

    const leading_separator = text.len >= 2 and text[0] == '0' and text[1] == '_';
    if (leading_separator) return .{ .offset = offset + 1, .reason = .numeric_separator_leading };

    if (std.mem.find(u8, text, "__")) |position| {
        const at = offset + @as(u32, @intCast(position)) + 1;
        return .{ .offset = at, .reason = .numeric_separator_consecutive };
    }

    if (text[text.len - 1] == '_') {
        const at = offset + @as(u32, @intCast(text.len - 1));
        return .{ .offset = at, .reason = .numeric_separator_trailing };
    }

    if (diagnose_decimal_separator(text, offset)) |fault| return fault;

    if (diagnose_exponent(text, offset)) |fault| return fault;

    return .{ .offset = offset, .reason = .identifier_after_number };
}

fn diagnose_decimal_separator(text: []const u8, offset: u32) ?Malformed {
    assert(text.len > 0);
    assert(offset < std.math.maxInt(u32));

    if (text.len >= 2) {
        if (text[0] == '0') {
            if (std.ascii.isDigit(text[1])) {
                if (leading_zero_separator(text, offset)) |fault| return fault;
            }
        }
    }

    for (text, 0..) |byte, index| {
        if (byte != '_') continue;

        const at = offset + @as(u32, @intCast(index));

        if (index + 2 == text.len) {
            if (text[index + 1] == 'n') {
                return .{ .offset = at, .reason = .numeric_separator_trailing };
            }
        }

        if (index == 0) return .{ .offset = at, .reason = .numeric_separator_invalid };
        if (index + 1 >= text.len) return .{ .offset = at, .reason = .numeric_separator_trailing };

        if (!std.ascii.isDigit(text[index - 1])) {
            return .{ .offset = at, .reason = .numeric_separator_invalid };
        }

        if (!std.ascii.isDigit(text[index + 1])) {
            return .{ .offset = at, .reason = .numeric_separator_invalid };
        }
    }

    return null;
}

fn leading_zero_separator(text: []const u8, offset: u32) ?Malformed {
    assert(text.len >= 2);
    assert(text[0] == '0');
    assert(offset < std.math.maxInt(u32));

    for (text[1..], 1..) |byte, index| {
        if (byte == '.') break;
        if (byte == 'e') break;
        if (byte == 'E') break;

        if (byte == '_') {
            const at = offset + @as(u32, @intCast(index));
            return .{ .offset = at, .reason = .numeric_separator_leading };
        }
    }

    return null;
}

fn diagnose_radix_number(text: []const u8, offset: u32, radix: Radix) Malformed {
    assert(text.len >= 2);
    assert(text[0] == '0');
    assert(offset < std.math.maxInt(u32));

    const suffixed = bigint_end(text, 2, radix);
    const body = text[2..if (suffixed) |end| end - 1 else text.len];

    if (body.len == 0) return .{ .offset = offset + 2, .reason = .expected_radix_digits };

    if (body[0] == '_') return .{ .offset = offset + 2, .reason = .numeric_separator_invalid };

    if (std.mem.find(u8, body, "__")) |position| {
        const at = offset + 2 + @as(u32, @intCast(position)) + 1;
        return .{ .offset = at, .reason = .numeric_separator_consecutive };
    }

    if (body[body.len - 1] == '_') {
        const at = offset + 2 + @as(u32, @intCast(body.len - 1));
        return .{ .offset = at, .reason = .numeric_separator_trailing };
    }

    for (body, 0..) |byte, index| {
        if (byte == '_') continue;

        if (!digit_of(byte, radix)) {
            const at = offset + 2 + @as(u32, @intCast(index));
            return .{ .offset = at, .reason = .invalid_radix_digit };
        }
    }

    const overrun = suffixed orelse return .{
        .offset = offset,
        .reason = .identifier_after_number,
    };

    return .{ .offset = offset + overrun, .reason = .identifier_after_number };
}

fn paren_array_type_at(source: []const u8, open: u32) bool {
    assert(open < source.len);
    assert(source[open] == '(');

    const close = balanced_paren_end(source, open, true) orelse return false;
    const bracket = trivia_skip(source, close, true);
    if (scan.byte_at(source, bracket) != '[') return false;

    const after = trivia_skip(source, bracket + 1, true);

    return scan.byte_at(source, after) == ']';
}

fn construct_signature_opens_at(source: []const u8, from: u32) bool {
    assert(from <= source.len);

    const start = trivia_skip(source, from, true);
    const paren_open = call_paren_at(source, start, true) orelse return false;
    const paren_close = balanced_paren_end(source, paren_open, true) orelse return false;
    const after = trivia_skip(source, paren_close, true);
    const byte = scan.byte_at(source, after) orelse return false;

    if (byte == '{') return false;
    if (byte == ';') return true;
    if (byte == ',') return true;
    if (byte == '}') return true;
    if (byte != ':') return false;

    return return_type_has_no_body(source, after + 1);
}

fn return_type_has_no_body(source: []const u8, from: u32) bool {
    assert(from <= source.len);

    var position = from;
    var depth: u32 = 0;
    var expect_type = true;

    for (0..source.len - from + 1) |_| {
        const next = trivia_skip(source, position, true);
        if (next >= source.len) return true;

        if (depth == 0) {
            const byte = source[next];
            const saw_newline = contains_line_terminator(source[position..next]);
            const newline_ends = saw_newline and !expect_type and !continues_return_type(byte);
            if (newline_ends) return true;
            if (byte == ';') return true;
            if (byte == ',') return true;
            if (byte == '}') return true;

            const body_opens = byte == '{' and !expect_type;
            if (body_opens) return false;
        }

        position = step_return_type_token(source, next, &depth, &expect_type);
        if (position >= source.len) return true;
    }

    return true;
}

fn continues_return_type(byte: u8) bool {
    return switch (byte) {
        '|', '&', '[', '<', '.', '?', ':', '{' => true,
        else => false,
    };
}

fn step_return_type_token(
    source: []const u8,
    at: u32,
    depth: *u32,
    expect_type: *bool,
) u32 {
    assert(at < source.len);
    assert(depth.* <= source.len);

    const byte = source[at];
    const next: u32 = switch (byte) {
        '"', '\'', '`' => blk: {
            expect_type.* = false;
            break :blk skip_quoted_or_template(source, at);
        },
        '(', '[', '{', '<' => blk: {
            depth.* += 1;
            expect_type.* = true;
            break :blk at + 1;
        },
        ')', ']', '}', '>' => blk: {
            if (depth.* > 0) depth.* -= 1;
            expect_type.* = false;
            break :blk at + 1;
        },
        '=' => blk: {
            if (scan.byte_at(source, at + 1) == '>') {
                expect_type.* = true;
                break :blk at + 2;
            }

            expect_type.* = false;
            break :blk at + 1;
        },
        '|', '&', '?', ':', ',' => blk: {
            expect_type.* = true;
            break :blk at + 1;
        },
        else => blk: {
            if (opens_a_word(source, at)) {
                const end = identifier_escaped_scan(source, at);
                expect_type.* = is_return_type_prefix_word(source[at..end]);
                break :blk end;
            }

            expect_type.* = false;
            break :blk at + 1;
        },
    };

    assert(next > at);
    assert(next <= source.len);

    return next;
}

fn is_return_type_prefix_word(word: []const u8) bool {
    assert(word.len > 0);
    assert(word.len <= std.math.maxInt(u32));

    const prefixes = [_][]const u8{
        "abstract",
        "asserts",
        "extends",
        "infer",
        "is",
        "keyof",
        "new",
        "readonly",
        "typeof",
        "unique",
    };

    for (prefixes) |item| {
        if (std.mem.eql(u8, word, item)) return true;
    }

    return false;
}

fn skip_quoted_or_template(source: []const u8, start: u32) u32 {
    assert(start < source.len);
    assert(source.len <= std.math.maxInt(u32));

    const quote = source[start];
    var position = start + 1;

    while (position < source.len) : (position += 1) {
        if (source[position] == '\\') {
            if (position + 1 < source.len) position += 1;

            continue;
        }

        if (source[position] == quote) {
            const end = position + 1;

            assert(end <= source.len);

            return end;
        }
    }

    const limit: u32 = @intCast(source.len);

    assert(limit > start);

    return limit;
}

fn diagnose_exponent(text: []const u8, offset: u32) ?Malformed {
    assert(text.len > 0);
    assert(offset < std.math.maxInt(u32));

    const position = std.mem.findAny(u8, text, "eE") orelse return null;
    var at = position + 1;

    if (at < text.len) {
        switch (text[at]) {
            '+', '-' => at += 1,
            else => {},
        }
    }

    const fault: Malformed = .{
        .offset = offset + @as(u32, @intCast(position)),
        .reason = .expected_exponent_digits,
    };

    if (at >= text.len) return fault;
    if (!std.ascii.isDigit(text[at])) return fault;

    return null;
}

fn regex_scan(source: []const u8, start: u32) ?u32 {
    assert(start < source.len);
    assert(source[start] == '/');

    var class = false;
    var offset = start + 1;

    while (offset < source.len) {
        if (terminates_a_line(source, offset)) return null;

        switch (source[offset]) {
            '\n', '\r' => return null,
            '\\' => {
                if (offset + 1 == source.len) return null;
                if (source[offset + 1] == '\n') return null;
                if (source[offset + 1] == '\r') return null;
                if (terminates_a_line(source, offset + 1)) return null;

                offset += 2;

                continue;
            },
            '[' => class = true,
            ']' => class = false,
            '/' => if (!class) {
                assert(offset + 1 <= source.len);

                return flags_scan(source, offset + 1);
            },
            else => {},
        }

        offset += 1;
    }

    return null;
}

fn flags_scan(source: []const u8, start: u32) u32 {
    assert(start > 0);
    assert(start <= source.len);
    assert(source[start - 1] == '/');

    if (start == source.len) return start;
    if (!scan.is_identifier_part(source[start])) return start;
    if (scan.whitespace_width(source, start) > 0) return start;

    const part = scan.is_identifier_part;
    return primitives.identifier_scan_with(source, start, part, unicode.is_id_continue);
}

fn expect_kind(language: Language, case: *const Case) !void {
    assert(case.word.len > 0);
    assert(case.source.len <= std.math.maxInt(u32));
    assert(language == .javascript or language == .typescript);

    var lexed: Lexed = try .init(language, case.source);
    defer lexed.deinit();

    const found = lexed.find(case.word) orelse {
        std.debug.print("{s} is not lexed as a token of its own\n", .{case.word});

        return error.TestUnexpectedResult;
    };

    try std.testing.expectEqual(case.kind, found.kind);
}

fn expect_texts(
    language: Language,
    source: []const u8,
    kind: Token.Kind,
    expected: []const []const u8,
) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(expected.len <= std.math.maxInt(u32));
    assert(language == .javascript or language == .typescript);

    var lexed: Lexed = try .init(language, source);
    defer lexed.deinit();

    var matched: u32 = 0;

    for (lexed.tokens.slice()) |held| {
        if (!held.kind.eql(kind)) continue;

        try std.testing.expect(matched < expected.len);
        try std.testing.expectEqualStrings(expected[matched], held.text(source));

        matched += 1;
    }

    try std.testing.expectEqual(expected.len, matched);
}

fn expect_spelled(language: Language, source: []const u8, expected: []const []const u8) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(language == .javascript or language == .typescript);

    var lexed: Lexed = try .init(language, source);
    defer lexed.deinit();

    const held = lexed.tokens.slice();

    assert(expected.len > 0);

    try std.testing.expectEqual(expected.len, held.len);

    for (held, expected) |token, text| {
        try std.testing.expectEqualStrings(text, token.text(source));
    }
}

fn expect_contains(language: Language, shape: *const Shape, kind: Token.Kind) !void {
    assert(shape.source.len <= std.math.maxInt(u32));
    assert(shape.text.len <= std.math.maxInt(u32));
    assert(language == .javascript or language == .typescript);

    var lexed: Lexed = try .init(language, shape.source);
    defer lexed.deinit();

    for (lexed.tokens.slice()) |token| {
        if (!token.kind.eql(kind)) continue;
        if (std.mem.eql(u8, token.text(shape.source), shape.text)) return;
    }

    std.debug.print("{s} carries no {s} {s}\n", .{ shape.source, kind.name(), shape.text });

    return error.TestUnexpectedResult;
}

fn expect_count(language: Language, source: []const u8, kind: Token.Kind, count: u32) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(language == .javascript or language == .typescript);

    var lexed: Lexed = try .init(language, source);
    defer lexed.deinit();

    try std.testing.expectEqual(count, lexed.count_of(kind));
}

fn expect_first(language: Language, shape: *const Shape, kind: Token.Kind) !void {
    assert(shape.source.len <= std.math.maxInt(u32));
    assert(shape.text.len <= std.math.maxInt(u32));
    assert(language == .javascript or language == .typescript);

    var lexed: Lexed = try .init(language, shape.source);
    defer lexed.deinit();

    for (lexed.tokens.slice()) |token| {
        if (!token.kind.eql(kind)) continue;

        try std.testing.expectEqualStrings(shape.text, token.text(shape.source));

        return;
    }

    std.debug.print("{s} carries no {s} token\n", .{ shape.source, kind.name() });

    return error.TestUnexpectedResult;
}

fn expect_leading(language: Language, source: []const u8, kind: Token.Kind) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(language == .javascript or language == .typescript);

    var lexed: Lexed = try .init(language, source);
    defer lexed.deinit();

    try lexed.expect_kind_at(0, kind);
}

test "an escape opens only on a backslash and a u" {
    try std.testing.expect(opens_an_escape("\\u0041", 0));
    try std.testing.expect(!opens_an_escape("\\n", 0));
    try std.testing.expect(!opens_an_escape("u0041", 0));
    try std.testing.expect(!opens_an_escape("\\", 0));
    try std.testing.expect(opens_an_escape("a\\u0041", 1));
}

test "an escape ends where its form says" {
    try std.testing.expectEqual(6, escape_end("\\u0041x", 0));
    try std.testing.expectEqual(6, escape_end("\\u0041", 0));
    try std.testing.expectEqual(4, escape_end("\\u00", 0));
    try std.testing.expectEqual(2, escape_end("\\uZZZZ", 0));
    try std.testing.expectEqual(6, escape_end("\\u00412", 0));
    try std.testing.expectEqual(6, escape_end("\\u{41}x", 0));
    try std.testing.expectEqual(9, escape_end("\\u{1F600}", 0));
    try std.testing.expectEqual(5, escape_end("\\u{41", 0));
    try std.testing.expectEqual(7, escape_end("a\\u0041", 1));
}

test "a braced escape scans all hex digits and stops at non-hex bytes" {
    try std.testing.expectEqual(14, escape_end("\\u{0000000000}", 0));
    try std.testing.expectEqual(10, escape_end("\\u{000000}", 0));
    try std.testing.expectEqual(11, escape_end("\\u{00000000", 0));
    try std.testing.expectEqual(5, escape_end("\\u{41 some trailing text}", 0));
}

test "a blank run forward stops at the first byte that is not a space" {
    try std.testing.expectEqual(3, space_skip_forward("   x", 0));
    try std.testing.expectEqual(3, space_skip_forward("\t \tx", 0));
    try std.testing.expectEqual(0, space_skip_forward("x  ", 0));
    try std.testing.expectEqual(3, space_skip_forward("   ", 0));
    try std.testing.expectEqual(0, space_skip_forward("", 0));
    try std.testing.expectEqual(3, space_skip_forward("a  b", 1));
    try std.testing.expectEqual(1, space_skip_forward(" \n ", 0));
}

test "a slash divides after an increment and opens a pattern after a statement head" {
    const Sample = struct {
        kind: Kind,
        source: []const u8,
    };

    const cases = [_]Sample{
        .{ .kind = .slash, .source = "a++ /b/ c;" },
        .{ .kind = .slash, .source = "a--\n/b/ c;" },
        .{ .kind = .slash, .source = "a()++ /b/ c;" },
        .{ .kind = .regex, .source = "++/b/.c;" },
        .{ .kind = .regex, .source = "a\n++/b/.c;" },
        .{ .kind = .regex, .source = "a + --/b/.c;" },
        .{ .kind = .regex, .source = "if (a) ++/b/.c;" },
        .{ .kind = .slash, .source = "a++ /* d */ /b/ c;" },
        .{ .kind = .regex, .source = "a+ /b/.c;" },
        .{ .kind = .regex, .source = "a+-/b/.c;" },
        .{ .kind = .regex, .source = "if (a) /b/.c;" },
        .{ .kind = .regex, .source = "if (a)\n/b/.c;" },
        .{ .kind = .regex, .source = "if /* ( */ (a) /* ) */ /b/.c;" },
        .{ .kind = .regex, .source = "while (a(b)) /b/.c;" },
        .{ .kind = .regex, .source = "for (;;) /b/.c;" },
        .{ .kind = .regex, .source = "for await (a of ')') /b/.c;" },
        .{ .kind = .regex, .source = "with (a) /b/.c;" },
        .{ .kind = .slash, .source = "foo(a) /b/ c;" },
        .{ .kind = .slash, .source = "xif(a) /b/ c;" },
        .{ .kind = .slash, .source = "a.if(a) /b/ c;" },
        .{ .kind = .slash, .source = "a?.while(a) /b/ c;" },
        .{ .kind = .slash, .source = "a.catch(a) /b/ c;" },
        .{ .kind = .slash, .source = "if ((a) /b/ c);" },
        .{ .kind = .slash, .source = "(a) /b/ c;" },
    };

    for (cases) |case| {
        errdefer std.debug.print("case failed: {s}\n", .{case.source});

        var tokens: Tokens = try .init(std.testing.allocator, lexed_token_count_max);
        defer tokens.deinit(std.testing.allocator);

        try lex(case.source, &tokens, .javascript);

        const offset = std.mem.find(u8, case.source, "/b").?;

        const found = for (tokens.slice()) |token| {
            if (token.offset == offset) break Kind.of_u16(token.code).?;
        } else null;

        try std.testing.expectEqual(case.kind, found);
    }
}

test "a slash behind a tag and a comment close are read as themselves" {
    try expect_count(.javascript, "const a = <b></b>;\n", .string, 0);
    try expect_leading(.javascript, "<!-- a -->\nconst b = 1;\n", .comment);
    try expect_leading(.javascript, "--> a\n", .comment);
    try expect_count(.javascript, "const a = b - c;\n", .comment, 0);
    try expect_count(.javascript, "const a = b --> c;\n", .comment, 0);
}

test "a tag after a block's closing brace opens an element" {
    try std.testing.expectEqual(1, try tags_opened("if (a) {}\n<div />;\n"));
    try std.testing.expectEqual(2, try tags_opened("function f() {}\n<div>text</div>;\n"));
    try std.testing.expectEqual(0, try tags_opened("if (a) {}\nb < c;\n"));
    try std.testing.expectEqual(0, try tags_opened("const d = e < f;\n"));
}

fn tags_opened(source: []const u8) !u32 {
    assert(source.len <= std.math.maxInt(u32));

    var lexed: Lexed = try .init(.javascript, source);
    defer lexed.deinit();

    const tokens = lexed.tokens.slice();
    var count: u32 = 0;

    for (tokens) |token| {
        const kind = token.exact_kind(Kind).?;
        const opens = kind == .jsx_tag_start or kind == .jsx_tag_start_close;

        if (opens) count += 1;
    }

    assert(count <= tokens.len);

    return count;
}

test "a tag after an object's closing brace is a comparison" {
    try std.testing.expectEqual(0, try tags_opened("f({ a: 1 }\n<div\n);\n"));
    try std.testing.expectEqual(0, try tags_opened("const g = {} < h;\n"));
    try std.testing.expectEqual(1, try tags_opened("const i = [{}, <div />];\n"));
    try std.testing.expectEqual(1, try tags_opened("const j = () => {}\n<div />;\n"));
    try std.testing.expectEqual(1, try tags_opened("class K extends L<{}> {}\n<div />;\n"));
}

test "a template closes past its nested frames" {
    try std.testing.expectEqual(3, try template_closes_at("`a`x"));
    try std.testing.expectEqual(8, try template_closes_at("`a${b}c`x"));
    try std.testing.expectEqual(10, try template_closes_at("`a${`b`}c`x"));
    try std.testing.expectEqual(13, try template_closes_at("`a${{b: 1}}c`x"));
    try std.testing.expectEqual(10, try template_closes_at("`a${\"`\"}c`x"));
    try std.testing.expectEqual(10, try template_closes_at("`a${'`'}c`x"));
    try std.testing.expectEqual(6, try template_closes_at("`a\\`b`x"));
    try std.testing.expectEqual(2, try template_closes_at("`a"));
}

fn template_closes_at(source: []const u8) !u32 {
    assert(source.len <= std.math.maxInt(u32));

    var lexed: Lexed = try .init(.javascript, source);
    defer lexed.deinit();

    var depth: u32 = 0;

    for (lexed.tokens.slice()) |token| {
        const kind = token.exact_kind(Kind).?;

        if (kind == .template_start) depth += 1;
        if (kind != .template_end) continue;

        assert(depth > 0);

        depth -= 1;

        if (depth == 0) return token.end();
    }

    return lexed.tokens.end_previous;
}

test "a line is open only when nothing but blanks stands before it" {
    try std.testing.expect(opens_a_line("", 0));
    try std.testing.expect(opens_a_line("  x", 2));
    try std.testing.expect(opens_a_line("a\n  x", 4));
    try std.testing.expect(opens_a_line("\nx", 1));
    try std.testing.expect(!opens_a_line("a x", 2));
    try std.testing.expect(!opens_a_line("ax", 2));
}

const keyword_cases = [_]Case{
    .{
        .word = "async",
        .source = "async function run() {}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "await",
        .source = "async function run() {\n    await ready();\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "break",
        .source = "function run() {\n    while (true) {\n        break;\n    }\n}\n",
        .kind = .{ .keyword = .@"break" },
    },
    .{
        .word = "case",
        .source = "function run(value) {\n    switch (value) {\n    case 1:\n        break;\n" ++
            "    }\n}\n",
        .kind = .{ .keyword = .match },
    },
    .{
        .word = "catch",
        .source = "function run() {\n    try {\n    } catch (failure) {\n    }\n}\n",
        .kind = .{ .keyword = .except },
    },
    .{
        .word = "class",
        .source = "class Store {}\n",
        .kind = .{ .keyword = .@"struct" },
    },
    .{
        .word = "const",
        .source = "const value = 1;\n",
        .kind = .{ .keyword = .constant },
    },
    .{
        .word = "continue",
        .source = "function run() {\n    while (true) {\n        continue;\n    }\n}\n",
        .kind = .{ .keyword = .@"continue" },
    },
    .{
        .word = "debugger",
        .source = "function run() {\n    debugger;\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "default",
        .source = "export default run;\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "delete",
        .source = "function run(store) {\n    delete store.value;\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "do",
        .source = "function run() {\n    do {\n    } while (false);\n}\n",
        .kind = .{ .keyword = .loop },
    },
    .{
        .word = "else",
        .source = "function run(value) {\n    if (value) {\n    } else {\n    }\n}\n",
        .kind = .{ .keyword = .branch_else },
    },
    .{
        .word = "export",
        .source = "export const value = 1;\n",
        .kind = .{ .keyword = .import },
    },
    .{
        .word = "extends",
        .source = "class Store extends Base {}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "finally",
        .source = "function run() {\n    try {\n    } finally {\n    }\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "for",
        .source = "function run() {\n    for (;;) {\n    }\n}\n",
        .kind = .{ .keyword = .loop },
    },
    .{
        .word = "function",
        .source = "function run() {}\n",
        .kind = .{ .keyword = .function },
    },
    .{
        .word = "if",
        .source = "function run(value) {\n    if (value) {\n    }\n}\n",
        .kind = .{ .keyword = .branch },
    },
    .{
        .word = "import",
        .source = "import store from \"./store.js\";\n",
        .kind = .{ .keyword = .import },
    },
    .{
        .word = "in",
        .source = "function run(store) {\n    for (const key in store) {\n    }\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "instanceof",
        .source = "function run(value) {\n    return value instanceof Store;\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "let",
        .source = "function run() {\n    let value = 1;\n}\n",
        .kind = .{ .keyword = .mutable },
    },
    .{
        .word = "new",
        .source = "function run() {\n    return new Store();\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "of",
        .source = "function run(values) {\n    for (const value of values) {\n    }\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "return",
        .source = "function run() {\n    return 1;\n}\n",
        .kind = .{ .keyword = .@"return" },
    },
    .{
        .word = "static",
        .source = "class Store {\n    static value = 1;\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "super",
        .source = "class Store extends Base {\n    constructor() {\n        super();\n    }\n" ++
            "}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "switch",
        .source = "function run(value) {\n    switch (value) {\n    }\n}\n",
        .kind = .{ .keyword = .match },
    },
    .{
        .word = "this",
        .source = "class Store {\n    read() {\n        return this.value;\n    }\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "throw",
        .source = "function run() {\n    throw new Error(\"no\");\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "try",
        .source = "function run() {\n    try {\n    } catch (failure) {\n    }\n}\n",
        .kind = .{ .keyword = .@"try" },
    },
    .{
        .word = "typeof",
        .source = "function run(value) {\n    return typeof value;\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "var",
        .source = "function run() {\n    var value = 1;\n}\n",
        .kind = .{ .keyword = .mutable },
    },
    .{
        .word = "void",
        .source = "function run() {\n    void 0;\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "while",
        .source = "function run() {\n    while (false) {\n    }\n}\n",
        .kind = .{ .keyword = .loop },
    },
    .{
        .word = "with",
        .source = "function run(store) {\n    with (store) {\n    }\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "yield",
        .source = "function* run() {\n    yield 1;\n}\n",
        .kind = .{ .keyword = .other },
    },
};

const typed_keyword_cases = [_]Case{
    .{
        .word = "abstract",
        .source = "abstract class Store {}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "declare",
        .source = "declare const value: number;\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "enum",
        .source = "enum Colour {\n    Red,\n}\n",
        .kind = .{ .keyword = .@"struct" },
    },
    .{
        .word = "implements",
        .source = "class Store implements Reader {}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "infer",
        .source = "type Held<T> = T extends Box<infer U> ? U : never;\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "interface",
        .source = "interface Reader {\n    read(): number;\n}\n",
        .kind = .{ .keyword = .@"struct" },
    },
    .{
        .word = "is",
        .source = "function isStore(value: unknown): value is Store {\n    return true;\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "keyof",
        .source = "type Keys = keyof Store;\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "namespace",
        .source = "namespace store {\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "override",
        .source = "class Store extends Base {\n    override read(): number {\n" ++
            "        return 1;\n    }\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "readonly",
        .source = "interface Reader {\n    readonly value: number;\n}\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "satisfies",
        .source = "const value = 1 satisfies number;\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "type",
        .source = "type Value = number;\n",
        .kind = .{ .keyword = .other },
    },
};

test "every typescript keyword keeps its kind in tsx" {
    const gpa = std.testing.allocator;

    for (typed_keyword_cases) |case| {
        var tokens: Tokens = try .init(gpa, 1 << 10);
        defer tokens.deinit(gpa);

        try lex(case.source, &tokens, .tsx);

        const found = for (tokens.slice()) |token| {
            if (std.mem.eql(u8, token.text(case.source), case.word)) break token;
        } else return error.TestUnexpectedResult;

        try std.testing.expectEqual(case.kind, found.kind);
    }
}

test "every keyword of the specification lexes to its kind" {
    for (keyword_cases) |case| {
        try expect_kind(.javascript, &case);
    }
}

test "every typed keyword of the specification lexes to its kind" {
    for (typed_keyword_cases) |case| {
        try expect_kind(.typescript, &case);
    }
}

test "a typed keyword is an identifier in javascript" {
    for (typed_keyword_cases) |case| {
        if (std.mem.eql(u8, case.word, "enum")) continue;
        if (std.mem.eql(u8, case.word, "interface")) continue;

        try expect_kind(.javascript, &.{
            .word = case.word,
            .source = case.source,
            .kind = .identifier,
        });
    }
}

const template_shapes = [_]Shape{
    .{ .source = "const value = `plain`;\n", .text = "`plain`" },
    .{ .source = "const value = `a${b}c`;\n", .text = "`a${b}c`" },
    .{ .source = "const value = `a${`inner`}c`;\n", .text = "`a${`inner`}c`" },
    .{ .source = "const value = `a${ { b: 1 } }c`;\n", .text = "`a${ { b: 1 } }c`" },
    .{ .source = "const value = `a\\`b`;\n", .text = "`a\\`b`" },
    .{ .source = "const value = `line\nbreak`;\n", .text = "`line\nbreak`" },
    .{ .source = "const value = `${a}${b}`;\n", .text = "`${a}${b}`" },
    .{ .source = "const value = `a$b`;\n", .text = "`a$b`" },
    .{ .source = "const value = `a{b}c`;\n", .text = "`a{b}c`" },
    .{ .source = "const value = `a}b`;\n", .text = "`a}b`" },
    .{ .source = "const value = `${`${a}`}`;\n", .text = "`${`${a}`}`" },
    .{ .source = "const value = `${ { a: 1 } }`;\n", .text = "`${ { a: 1 } }`" },
};

test "every template shape closes where its text ends" {
    for (template_shapes) |shape| {
        const start = std.mem.find(u8, shape.source, shape.text).?;
        const end: u32 = @intCast(start + shape.text.len);

        try std.testing.expectEqual(end, try template_closes_at(shape.source));
        try expect_leading_string(.javascript, shape.source, @intCast(start));
    }
}

fn expect_leading_string(language: Language, source: []const u8, offset: u32) !void {
    assert(source.len <= std.math.maxInt(u32));
    assert(language == .javascript or language == .typescript);

    var lexed: Lexed = try .init(language, source);
    defer lexed.deinit();

    for (lexed.tokens.slice()) |token| {
        if (token.offset != offset) continue;

        try std.testing.expectEqual(Token.Kind.string, token.kind);

        return;
    }

    return error.TestUnexpectedResult;
}

test "an unterminated template runs to the end" {
    const source = "const value = `open;\n";

    try std.testing.expectEqual(source.len, try template_closes_at(source));
}

const regex_shapes = [_]Shape{
    .{ .source = "const found = /ab+c/;\n", .text = "/ab+c/" },
    .{ .source = "const found = /ab+c/gi;\n", .text = "/ab+c/gi" },
    .{ .source = "const found = /a\\/b/;\n", .text = "/a\\/b/" },
    .{ .source = "const found = /[/]/;\n", .text = "/[/]/" },
    .{ .source = "const found = /[a-z]+/u;\n", .text = "/[a-z]+/u" },
    .{ .source = "const found = value.replace(/a/, \"b\");\n", .text = "/a/" },
};

test "every regular expression shape lexes to one string" {
    for (regex_shapes) |shape| {
        try expect_first(.javascript, &shape, .string);
    }
}

test "a regular expression escape cannot reach past the end of its line" {
    const sources = [_][]const u8{
        "const found = /a\\\nb/;\n",
        "const found = /a\\\rb/;\n",
        "const found = /a\\\u{2028}b/;\n",
        "const found = /a\\\u{2029}b/;\n",
        "const found = /a\\",
    };

    for (sources) |source| {
        try expect_count(.javascript, source, .string, 0);
        try expect_kind(.javascript, &.{
            .source = source,
            .word = "/",
            .kind = .{ .punctuation = .slash },
        });
    }

    const shape: Shape = .{
        .source = "const found = /a\\\u{00e9}b/;\n",
        .text = "/a\\\u{00e9}b/",
    };

    try expect_first(.javascript, &shape, .string);
}

test "a division is not a regular expression" {
    const source = "const share = total / count;\n";

    try expect_count(.javascript, source, .string, 0);
    try expect_kind(.javascript, &.{
        .source = source,
        .word = "/",
        .kind = .{ .punctuation = .slash },
    });
}

test "a second division on the line is still a division" {
    try expect_count(.javascript, "const share = total / count / 2;\n", .string, 0);
}

test "a slash that never closes is a division" {
    const source = "const found = /open;\n";

    try expect_kind(.javascript, &.{
        .source = source,
        .word = "/",
        .kind = .{ .punctuation = .slash },
    });
}

test "a slash that opens the source is a regular expression that never closes" {
    for ([_][]const u8{ "/", "/\n", "/a" }) |source| {
        try expect_leading(.javascript, source, .{ .punctuation = .slash });
    }
}

test "a slash at the end of the source is a division" {
    try expect_kind(.javascript, &.{
        .source = "const found = /",
        .word = "/",
        .kind = .{ .punctuation = .slash },
    });
}

test "a forced slash lexes as the parser decided and leaves every other slash alone" {
    const source = "x = await /x/ 2; y = a\n/b/g.exec(s);\n";
    const reference = "x = awaiz /x/ 2; y = (\n/b/g.exec(s);\n";
    const respelled = [_]u32{ 4, 21 };

    const slashes = [_]Slash{
        .{ .offset = 10, .regex = false },
        .{ .offset = 23, .regex = true },
    };

    var guessed: Lexed = try .init(.javascript, source);
    defer guessed.deinit();

    try std.testing.expectEqualStrings("/x/", guessed.find("/x/").?.text(source));
    try std.testing.expect(guessed.find("/b/g") == null);

    var forced: Tokens = try .init(std.testing.allocator, lexed_token_count_max);
    defer forced.deinit(std.testing.allocator);

    var expected: Tokens = try .init(std.testing.allocator, lexed_token_count_max);
    defer expected.deinit(std.testing.allocator);

    try lex_slashed(source, &forced, .javascript, .script, &slashes);
    try lex(reference, &expected, .javascript);
    try std.testing.expectEqual(expected.count(), forced.count());

    for (forced.slice(), expected.slice()) |held, wanted| {
        try std.testing.expectEqual(wanted.offset, held.offset);
        try std.testing.expectEqual(wanted.length, held.length);

        if (std.mem.findScalar(u32, &respelled, held.offset) != null) continue;

        try std.testing.expectEqual(wanted.kind, held.kind);
    }
}

const comment_shapes = [_]Shape{
    .{ .source = "/* note */\nconst value = 1;\n", .text = "/* note */" },
    .{ .source = "/**/\nconst value = 1;\n", .text = "/**/" },
    .{ .source = "/* a\n   b */\nconst value = 1;\n", .text = "/* a\n   b */" },
    .{ .source = "/* a * b */\nconst value = 1;\n", .text = "/* a * b */" },
    .{ .source = "// note\nconst value = 1;\n", .text = "// note" },
    .{ .source = "const value = 1; /* note */\n", .text = "/* note */" },
    .{ .source = "const value = 1; /* a */ const other = 2;\n", .text = "/* a */" },
};

test "every comment shape lexes to one comment" {
    for (comment_shapes) |shape| {
        try expect_first(.javascript, &shape, .comment);
    }
}

test "an unterminated block comment runs to the end" {
    for ([_][]const u8{ "/* open\n", "/* open*", "/* open", "/*", "/*/" }) |source| {
        try expect_first(.javascript, &.{ .source = source, .text = source }, .comment);
    }
}

test "an unterminated string runs to the end of the line" {
    const double = "const value = \"open\nconst other = 1;\n";
    const single = "const value = 'open\nconst other = 1;\n";

    try expect_first(.javascript, &.{ .source = double, .text = "\"open" }, .string);
    try expect_first(.javascript, &.{ .source = single, .text = "'open" }, .string);
}

test "an unterminated string at the end of the source stops there" {
    const shape: Shape = .{ .source = "const value = \"open", .text = "\"open" };

    try expect_first(.javascript, &shape, .string);
}

const function_cases = [_]Case{
    .{
        .word = "function",
        .source = "function run() {}\n",
        .kind = .{ .keyword = .function },
    },
    .{
        .word = "function",
        .source = "const run = function () {};\n",
        .kind = .{ .keyword = .lambda },
    },
    .{
        .word = "function",
        .source = "function* run() {}\n",
        .kind = .{ .keyword = .function },
    },
    .{
        .word = "function",
        .source = "const run = function* () {};\n",
        .kind = .{ .keyword = .lambda },
    },
    .{
        .word = "function",
        .source = "function  run() {}\n",
        .kind = .{ .keyword = .function },
    },
    .{
        .word = "function",
        .source = "function *run() {}\n",
        .kind = .{ .keyword = .function },
    },
    .{
        .word = "function",
        .source = "const run = function*() {};\n",
        .kind = .{ .keyword = .lambda },
    },
};

test "a named function is a function and an anonymous one is a lambda" {
    for (function_cases) |case| {
        try expect_kind(.javascript, &case);
    }
}

test "the function word at the end of the source is a lambda" {
    const sources = [_][]const u8{
        "const run = function",
        "const run = function ",
        "const run = function*",
        "const run = function* ",
    };

    for (sources) |source| {
        try expect_kind(.javascript, &.{
            .source = source,
            .word = "function",
            .kind = .{ .keyword = .lambda },
        });
    }
}

const assertion_cases = [_]Case{
    .{
        .word = "assert",
        .source = "function f(v) {\n    assert(v);\n}\n",
        .kind = .{ .keyword = .assert },
    },
    .{
        .word = "assert",
        .source = "function f(v) {\n    assert (v);\n}\n",
        .kind = .{ .keyword = .assert },
    },
    .{
        .word = "assertEqual",
        .source = "function f(v) {\n    assertEqual(v, 1);\n}\n",
        .kind = .identifier,
    },
    .{
        .word = "expect",
        .source = "function f(v) {\n    expect(v).toBe(1);\n}\n",
        .kind = .{ .keyword = .assert },
    },
    .{
        .word = "invariant",
        .source = "function f(v) {\n    invariant(v);\n}\n",
        .kind = .{ .keyword = .assert },
    },
    .{
        .word = "assert",
        .source = "function f(v) {\n    const assert = v;\n}\n",
        .kind = .identifier,
    },
    .{
        .word = "assured",
        .source = "function f(v) {\n    assured(v);\n}\n",
        .kind = .identifier,
    },
    .{
        .word = "expect",
        .source = "function f(v) {\n    expect\n        .anything();\n}\n",
        .kind = .identifier,
    },
};

test "an assertion word needs a call to be a keyword" {
    for (assertion_cases) |case| {
        try expect_kind(.javascript, &case);
    }
}

test "an assertion word at the end of the source is an identifier" {
    try expect_kind(.javascript, &.{
        .source = "assert",
        .word = "assert",
        .kind = .identifier,
    });
}

test "a backslash carries a string over the newline" {
    const escaped: Shape = .{ .source = "const plain = 'a\\\nb';\n", .text = "'a\\\nb'" };
    const broken: Shape = .{ .source = "const plain = 'a\nconst other = 1;\n", .text = "'a" };

    try expect_first(.javascript, &escaped, .string);
    try expect_first(.javascript, &broken, .string);
}

test "a substitution holding an object does not close its template" {
    const call = "const t = `${f({ a: 1 }, `b`)}`;\n";
    const map = "const t = `${items.map((i) => { return i; })}`;\n";

    try std.testing.expectEqual(call.len - 2, try template_closes_at(call));
    try std.testing.expectEqual(map.len - 2, try template_closes_at(map));
}

test "a quote inside a substitution does not leak" {
    const source = "const t = `${x[\"a\"]}` + 1;\n";

    try std.testing.expectEqual(source.len - 6, try template_closes_at(source));
    try expect_contains(.javascript, &.{ .source = source, .text = "1" }, .number);
}

test "an increment leaves the slash after it a division" {
    try expect_count(.javascript, "const share = sent++ / total * 100 / 2;\n", .string, 0);
}

test "a regular expression after a statement head is not a division" {
    const source = "function f(ok, s) { if (ok) /['\"]/.test(s); }\n";

    try expect_first(.javascript, &.{ .source = source, .text = "/['\"]/" }, .string);
}

test "a call result divided is still a division" {
    try expect_count(.javascript, "const half = size(a) / 2;\n", .string, 0);
}

test "a member name is not a keyword" {
    try expect_kind(.javascript, &.{
        .source = "cache.delete(key);\n",
        .word = "delete",
        .kind = .identifier,
    });

    try expect_kind(.javascript, &.{
        .source = "task.catch(onFailure);\n",
        .word = "catch",
        .kind = .identifier,
    });
}

test "a contextual keyword bound to a name is a name" {
    const enum_kind: Token.Kind = .{ .keyword = .@"struct" };

    try expect_kind(.typescript, &.{
        .source = "const type = \"click\";\n",
        .word = "type",
        .kind = .identifier,
    });

    try expect_kind(.typescript, &.{
        .source = "type Handler = () => void;\n",
        .word = "type",
        .kind = .{ .keyword = .other },
    });

    try expect_kind(.typescript, &.{
        .source = "const enum Mode {}\n",
        .word = "enum",
        .kind = enum_kind,
    });
}

test "a closing angle stands alone before the equals sign of a type it closes" {
    const alias = [_][]const u8{ "type", "X", "<", "T", ">", "=", "T", ";" };
    const annotated = [_][]const u8{ "let", "x", ":", "A", "<", "B", ">", "=", "y", ";" };
    const optional = [_][]const u8{ "(", "a", "?", ":", "B", "<", "C", ">", "=", "d", ")" };
    const arrowed = [_][]const u8{ "(", ")", ":", "A", "<", "B", ">", "=>", "c" };
    const labeled = [_][]const u8{ "x", ":", "A", "<", "B", "<", "C", ">>=", "d" };
    const nested = [_][]const u8{ "let", "x", ":", "A", "<", "B", "<", "C", ">", ">", "=", "d" };
    const compared = [_][]const u8{ "let", "a", "=", "b", ">=", "c", ";" };
    const branched = [_][]const u8{ "v", "=", "c", "?", "a", ":", "B", "<", "C", ">=", "d", ";" };
    const untyped = [_][]const u8{ "a", "<", "b", ">=", "c" };

    try expect_spelled(.typescript, "type X<T>=T;", &alias);
    try expect_spelled(.typescript, "let x: A<B>=y;", &annotated);
    try expect_spelled(.typescript, "(a?: B<C>=d)", &optional);
    try expect_spelled(.typescript, "(): A<B>=>c", &arrowed);
    try expect_spelled(.typescript, "x: A<B<C>>=d", &labeled);
    try expect_spelled(.typescript, "let x: A<B<C>>=d", &nested);
    try expect_spelled(.typescript, "let a = b>=c;", &compared);
    try expect_spelled(.typescript, "v = c ? a : B<C>=d;", &branched);
    try expect_spelled(.javascript, "a<b>=c", &untyped);
}

test "an assertion prefix does not swallow a longer word" {
    try expect_kind(.javascript, &.{
        .source = "expectations(rows);\n",
        .word = "expectations",
        .kind = .identifier,
    });

    try expect_kind(.javascript, &.{
        .source = "expectThat(rows);\n",
        .word = "expectThat",
        .kind = .identifier,
    });

    try expect_kind(.javascript, &.{
        .source = "assert_eq(a, b);\n",
        .word = "assert_eq",
        .kind = .identifier,
    });
}

const key_cases = [_]Case{
    .{
        .word = "continue",
        .source = "const options = { continue: false };\n",
        .kind = .identifier,
    },
    .{
        .word = "continue",
        .source = "const options = { code: 1, continue: false };\n",
        .kind = .identifier,
    },
    .{
        .word = "if",
        .source = "interface Options {\n    if?: string;\n}\n",
        .kind = .identifier,
    },
    .{
        .word = "case",
        .source = "const options = { case: \"sensitive\" };\n",
        .kind = .identifier,
    },
};

test "a reserved word is a key where a key belongs" {
    for (key_cases) |case| {
        try expect_kind(.typescript, &case);
    }
}

test "a switch keeps its clause words" {
    const source = "function f(v) {\n    switch (v) {\n    case 1:\n        break;\n" ++
        "    default:\n        break;\n    }\n}\n";

    try expect_kind(.javascript, &.{
        .source = source,
        .word = "case",
        .kind = .{ .keyword = .match },
    });

    try expect_kind(.javascript, &.{
        .source = source,
        .word = "default",
        .kind = .{ .keyword = .other },
    });
}

test "a spread is one token rather than three dots" {
    const source = "const all = [...new Set(paths)];\n";

    try expect_kind(.javascript, &.{
        .source = source,
        .word = "new",
        .kind = .{ .keyword = .other },
    });

    const spread: Shape = .{ .source = "const all = [...rest];\n", .text = "..." };

    try expect_first(.javascript, &spread, .{ .punctuation = .other });
}

test "an html like comment is a comment" {
    const opening = "<!-- a comment\nconst value = 1;\n";
    const closing = "--> a comment\nconst value = 1;\n";

    try expect_first(.javascript, &.{ .source = opening, .text = "<!-- a comment" }, .comment);
    try expect_first(.javascript, &.{ .source = closing, .text = "--> a comment" }, .comment);
}

test "a byte order mark is whitespace to the scans that walk back over it" {
    const marked = "\u{feff}--> a comment\nconst value = 1;\n";

    try expect_first(.javascript, &.{ .source = marked, .text = "--> a comment" }, .comment);
    try expect_count(.javascript, "--\xef\xbb\xbf/a/", .string, 1);
    try expect_count(.javascript, "--/a/", .string, 1);
    try expect_count(.javascript, "b--\xef\xbb\xbf/a/", .string, 0);
    try expect_count(.javascript, "b--/a/", .string, 0);
}

test "a line comment carries no carriage return of the break that ends it" {
    try expect_first(.javascript, &.{ .source = "// note\r\r\n", .text = "// note" }, .comment);
    try expect_first(.javascript, &.{ .source = "<!--\r\r\n", .text = "<!--" }, .comment);
    try expect_first(.javascript, &.{ .source = "// note\r\n", .text = "// note" }, .comment);
    try expect_first(.javascript, &.{ .source = "// note\n", .text = "// note" }, .comment);
}

test "a private field lexes as one identifier" {
    const source = "class Store {\n    #value = 1;\n}\n";

    try expect_kind(.javascript, &.{
        .source = source,
        .word = "#value",
        .kind = .identifier,
    });
}

test "a one sided dot float is one number" {
    try expect_first(.javascript, &.{ .source = "const half = .5;\n", .text = ".5" }, .number);
    try expect_first(.javascript, &.{ .source = "const one = 1.;\n", .text = "1." }, .number);
}

test "a hexadecimal literal keeps its subtraction" {
    const shape: Shape = .{ .source = "const left = 0xCAFE-1;\n", .text = "0xCAFE" };

    try expect_first(.javascript, &shape, .number);
}

test "a shebang is a comment only at the head of the file" {
    const source = "#!/usr/bin/env node\n";

    try expect_first(.javascript, &.{ .source = source, .text = "#!/usr/bin/env node" }, .comment);
}

test "a typescript bang is transparent to the division that follows" {
    try expect_count(.typescript, "const share = total! / count / 2;\n", .string, 0);
}

test "a javascript bang is not transparent to the division that follows" {
    const source = "const share = total! / count / 2;\n";

    try expect_first(.javascript, &.{ .source = source, .text = "/ count /" }, .string);
}

test "a comment between a value and a slash keeps the division" {
    try expect_count(.javascript, "const share = total /* note */ / count / 2;\n", .string, 0);
}

test "a slash after a keyword opens a regular expression" {
    const shape: Shape = .{ .source = "function run() {\n    return /a/;\n}\n", .text = "/a/" };

    try expect_first(.javascript, &shape, .string);
}

test "a typescript bang is transparent to the regular expression scan" {
    const source = "const found = value!.replace(/a/, \"b\");\n";

    try expect_first(.typescript, &.{ .source = source, .text = "/a/" }, .string);
}

test "a substitution reads through a block comment holding a brace" {
    const source = "`${ /* ` } */ x }`X";

    try std.testing.expectEqual(source.len - 1, try template_closes_at(source));
}

test "a substitution reads through a line comment holding a brace" {
    const source = "`${ a // ` }\n }`X";

    try std.testing.expectEqual(source.len - 1, try template_closes_at(source));
}

test "a substitution reads through a string holding a brace" {
    const source = "`${ \"}\" }`X";

    try std.testing.expectEqual(source.len - 1, try template_closes_at(source));
}

test "a substitution reads through a regex holding a brace" {
    const source = "`${ /[}`]/.test(a) }`X";

    try std.testing.expectEqual(source.len - 1, try template_closes_at(source));
}

test "a division inside a substitution is not read as a regex" {
    const source = "`${ a / b }` c";

    try std.testing.expectEqual(source.len - 2, try template_closes_at(source));
    try expect_contains(.javascript, &.{ .source = source, .text = "/" }, .{
        .punctuation = .slash,
    });
    try expect_count(.javascript, "`${ return /x/ }`", .string, 3);
    try expect_count(.javascript, "`${ return /x/ }`", .block_start, 1);
    try expect_count(.javascript, "`${ return /x/ }`", .block_end, 1);
}

test "a template ends where the scan says it does" {
    const source = "`${ /* ` } */ x }` after";

    try std.testing.expectEqual(18, try template_closes_at(source));
    try expect_contains(.javascript, &.{ .source = source, .text = "after" }, .identifier);
}

test "a regex ahead of a wide space carries no flags" {
    inline for (.{ "\u{feff}", "\u{00a0}", "\u{2028}" }) |space| {
        const source = "const a = /x/" ++ space ++ ";";

        try expect_texts(.javascript, source, .string, &.{"/x/"});
    }
}

test "a jsx expression container opens a block" {
    const source = "const view = <div title={name}>Hello {name} world</div>;";
    var lexed: Lexed = try .init(.typescript, source);
    defer lexed.deinit();

    try std.testing.expectEqual(4, lexed.count_of(.block_start) + lexed.count_of(.block_end));
}

test "a dollar sign belongs to the identifier it touches" {
    for ([_][]const u8{ "$x", "x$", "$", "$$" }) |source| {
        for ([_]Language{ .javascript, .typescript }) |language| {
            try expect_texts(language, source, .identifier, &.{source});
        }
    }
}

test "a dollar sign carries through a declaration and a call" {
    for ([_]Language{ .javascript, .typescript }) |language| {
        try expect_texts(language, "const $x = $(1)", .identifier, &.{ "$x", "$" });
    }
}

test "a dollar sign joins a private name and a member" {
    const source = "class C { #$a; b() { return this.$c; } }";

    for ([_]Language{ .javascript, .typescript }) |language| {
        try expect_contains(language, &.{ .source = source, .text = "#$a" }, .identifier);
        try expect_contains(language, &.{ .source = source, .text = "$c" }, .identifier);
    }
}

test "an identifier opens and continues with the id properties javascript names" {
    const sources = [_][]const u8{
        "\u{309b}a",
        "a\u{037a}",
        "\u{0e33}",
        "\u{323b0}\u{33479}",
        "a\u{00b7}\u{30fb}",
        "\\u{309b}",
        "a\\u{37a}",
    };

    for (sources) |source| {
        for ([_]Language{ .javascript, .typescript }) |language| {
            try expect_texts(language, source, .identifier, &.{source});
        }
    }

    try expect_count(.javascript, "\u{2e2f}", .identifier, 0);
    try expect_texts(.javascript, "a\u{2e2f}", .identifier, &.{"a"});
}

test "a line separator is whitespace rather than an identifier byte" {
    inline for (.{ "\u{2028}", "\u{2029}", "\u{3000}", "\u{202f}", "\u{feff}" }) |separator| {
        var lexed: Lexed = try .init(.javascript, "const" ++ separator ++ "value = 1\n");
        defer lexed.deinit();

        try lexed.expect_kind_at(0, .{ .keyword = .constant });
    }
}

fn lex_dialect(dialect: Dialect, source: []const u8) !Tokens {
    assert(source.len <= std.math.maxInt(u32));

    var tokens: Tokens = try .init(std.testing.allocator, lexed_token_count_max);
    errdefer tokens.deinit(std.testing.allocator);

    try lex(source, &tokens, dialect);

    return tokens;
}

fn has_exact_kind(tokens: []const Token, kind: Kind) bool {
    assert(kind.is_token());

    for (tokens) |token| {
        if (token.exact_kind(Kind) == kind) return true;
    }

    return false;
}

fn count_exact_kind(tokens: []const Token, kind: Kind) u32 {
    assert(kind.is_token());

    var count: u32 = 0;

    for (tokens) |token| {
        if (token.exact_kind(Kind) == kind) count += 1;
    }

    assert(count <= tokens.len);

    return count;
}

test "a bare carriage return ends line comments and hashbangs" {
    try expect_spelled(.javascript, "// comment\rtext here", &.{ "// comment", "text", "here" });
    try expect_spelled(.javascript, "#! comment\r{\n}", &.{ "#! comment", "{", "}" });
    try expect_spelled(.javascript, "<!-- comment\rx", &.{ "<!-- comment", "x" });
    try expect_spelled(.javascript, "--> comment\rx", &.{ "--> comment", "x" });
}

test "an unterminated block comment lexes as an error token" {
    for ([_][]const u8{ "x; /* abc", "x;\n/*/", "/* open" }) |source| {
        var tokens = try lex_dialect(.javascript, source);
        defer tokens.deinit(std.testing.allocator);

        try std.testing.expect(has_exact_kind(tokens.slice(), .error_token));
        try std.testing.expect(!has_exact_kind(tokens.slice(), .comment));
    }
}

test "identifier escapes reject digit separators and plus signs and allow long braced hex" {
    for ([_][]const u8{ "var \\u{00_76} = 1;", "var \\u{+76} = 1;", "var \\u0_76 = 1;" }) |source| {
        var tokens = try lex_dialect(.javascript, source);
        defer tokens.deinit(std.testing.allocator);

        try std.testing.expect(has_exact_kind(tokens.slice(), .error_token));
    }

    const long_cases = [_][]const u8{
        "var \\u{00000061} = 1;",
        "var a\\u{000000062} = 1;",
        "x = a.\\u{000000062};",
        "x = {\\u{000000062}: 1};",
    };

    for (long_cases) |source| {
        var tokens = try lex_dialect(.javascript, source);
        defer tokens.deinit(std.testing.allocator);

        try std.testing.expect(!has_exact_kind(tokens.slice(), .error_token));
    }
}

test "private names accept leading unicode escapes and reject invalid escapes" {
    for ([_][]const u8{ "class C { #\\u{6F} = 1; }", "class C { #\\u2118; }" }) |source| {
        var tokens = try lex_dialect(.javascript, source);
        defer tokens.deinit(std.testing.allocator);

        try std.testing.expect(!has_exact_kind(tokens.slice(), .error_token));
        try std.testing.expect(has_exact_kind(tokens.slice(), .private_identifier));
    }

    var bad = try lex_dialect(.javascript, "class C { #\\u0030 = 1; }");
    defer bad.deinit(std.testing.allocator);

    try std.testing.expect(has_exact_kind(bad.slice(), .error_token));
}

test "member access on non-fraction numeric literals stops before the dot" {
    const valid = [_][]const u8{
        "0n.toString()",
        "1n.toString()",
        "12345n.toLocaleString()",
        "0x1n.toString()",
        "0x1.a",
        "0b1.a",
        "0o1.a",
        "0X1F.toString()",
        "0x1_0.a",
        "1e3.a",
        "017.a",
        "1..a",
        "1.0.a",
        ".5.a",
    };

    for (valid) |source| {
        var tokens = try lex_dialect(.javascript, source);
        defer tokens.deinit(std.testing.allocator);

        try std.testing.expect(!has_exact_kind(tokens.slice(), .error_token));
        try std.testing.expectEqual(Kind.number, tokens.slice()[0].exact_kind(Kind).?);
        try std.testing.expectEqual(Kind.dot, tokens.slice()[1].exact_kind(Kind).?);
    }

    for ([_][]const u8{ "0.a", "1_0.a", "018.a" }) |source| {
        var tokens = try lex_dialect(.javascript, source);
        defer tokens.deinit(std.testing.allocator);

        try std.testing.expect(has_exact_kind(tokens.slice(), .error_token));
    }
}

test "an html close comment opens after a multiline or line-leading block comment" {
    const comment_cases = [_][]const u8{
        "x; /*\n*/--> c",
        "/* a */ /* b */--> c",
        "x;\n/* a */ /* b */--> c",
        "x; /*\r*/ /* b */ --> c",
        "x; /*\u{2028}*/--> c",
    };

    for (comment_cases) |source| {
        var tokens = try lex_dialect(.javascript, source);
        defer tokens.deinit(std.testing.allocator);

        const last = tokens.slice()[tokens.count() - 1];

        try std.testing.expectEqual(Kind.comment, last.exact_kind(Kind).?);
        try std.testing.expect(std.mem.startsWith(u8, last.text(source), "-->"));
    }

    var inline_op = try lex_dialect(.javascript, "a /* c */ --> b");
    defer inline_op.deinit(std.testing.allocator);

    try std.testing.expectEqual(1, count_exact_kind(inline_op.slice(), .comment));
    try std.testing.expect(has_exact_kind(inline_op.slice(), .minus_minus));
}

test "member names spelled like keywords lex as identifiers" {
    const cases = [_]Case{
        .{
            .word = "var",
            .source = "interface I {\n  a: string\n  var: string\n}",
            .kind = .identifier,
        },
        .{ .word = "let", .source = "enum E { let = 1 }", .kind = .identifier },
        .{ .word = "let", .source = "class A { let = 1; var() {} }", .kind = .identifier },
        .{ .word = "var", .source = "class A { let = 1; var() {} }", .kind = .identifier },
        .{ .word = "let", .source = "export { a as let, b as var };", .kind = .identifier },
        .{ .word = "var", .source = "export { a as let, b as var };", .kind = .identifier },
        .{
            .word = "function",
            .source = "class C { function() { return 1; } }",
            .kind = .identifier,
        },
        .{ .word = "function", .source = "enum E { function = 1 }", .kind = .identifier },
        .{ .word = "function", .source = "export { g as function };", .kind = .identifier },
        .{
            .word = "catch",
            .source = "class Filter {\n    catch(e, h) {}\n}",
            .kind = .identifier,
        },
        .{
            .word = "catch",
            .source = "class Filter {\n    public catch(e: unknown) {}\n}",
            .kind = .identifier,
        },
        .{
            .word = "catch",
            .source = "const handlers = { catch(error) {} };",
            .kind = .identifier,
        },
        .{ .word = "catch", .source = "class F { m() {} catch(e) {} }", .kind = .identifier },
        .{ .word = "let", .source = "a?.let;", .kind = .identifier },
        .{
            .word = "if",
            .source = "function f() { a: { b: { if (x) {} } } }",
            .kind = .{ .keyword = .branch },
        },
        .{
            .word = "new",
            .source = "interface Point { new (input: string): Point; }",
            .kind = .{ .keyword = .other },
        },
        .{
            .word = "readonly",
            .source = "type M = {\n    readonly\n    [K in keyof X]: T;\n};",
            .kind = .{ .keyword = .other },
        },
    };

    for (cases) |case| {
        try expect_kind(.typescript, &case);
    }
}

test "a word is a member name only where a member may start" {
    const cases = [_]Case{
        .{ .word = "var", .source = "interface I {\n  a: string\n  var\n}", .kind = .identifier },
        .{ .word = "var", .source = "class C {\n  var;\n  m() {}\n}", .kind = .identifier },
        .{
            .word = "function",
            .source = "class C {\n  function;\n  m() {}\n}",
            .kind = .identifier,
        },
        .{ .word = "var", .source = "class A { static var; }", .kind = .identifier },
        .{
            .word = "let",
            .source = "interface I { let; var; function; catch }",
            .kind = .identifier,
        },
        .{
            .word = "var",
            .source = "interface I { let; var; function; catch }",
            .kind = .identifier,
        },
        .{
            .word = "function",
            .source = "interface I { let; var; function; catch }",
            .kind = .identifier,
        },
        .{
            .word = "catch",
            .source = "interface I { let; var; function; catch }",
            .kind = .identifier,
        },
        .{ .word = "var", .source = "type T = { let; var }", .kind = .identifier },
        .{ .word = "for", .source = "class A { @D() for!: string }", .kind = .identifier },
        .{ .word = "default", .source = "class A { @E.f(x(1)) default = 1 }", .kind = .identifier },
        .{ .word = "delete", .source = "class A { @G delete() {} }", .kind = .identifier },
        .{ .word = "default", .source = "const { default: a } = b;", .kind = .identifier },
        .{
            .word = "default",
            .source = "switch (a) { case 1: default: b() }",
            .kind = .{ .keyword = .other },
        },
        .{ .word = "void", .source = "let f: () => void = g;", .kind = .{ .keyword = .other } },
        .{
            .word = "export",
            .source = "interface A {}\nnamespace B {\n  export const c = 1;\n}",
            .kind = .{ .keyword = .import },
        },
        .{
            .word = "this",
            .source = "class A { static b = `${this.c} d`; }",
            .kind = .{ .keyword = .other },
        },
        .{
            .word = "implements",
            .source = "x = new class implements A {};",
            .kind = .{ .keyword = .other },
        },
        .{
            .word = "satisfies",
            .source = "x = [1] as const satisfies A;",
            .kind = .{ .keyword = .other },
        },
    };

    for (cases) |case| {
        try expect_kind(.typescript, &case);
    }
}

test "javascript contextual keywords used as names lex as identifiers" {
    const cases = [_]Case{
        .{
            .word = "of",
            .source = "function g(of) {\n    assert(of > 0);\n    return of;\n}",
            .kind = .identifier,
        },
        .{
            .word = "of",
            .source = "async function f() { for (await using of of xs) { work(); } }",
            .kind = .identifier,
        },
        .{
            .word = "of",
            .source = "function f(of, i) { for (; i < of;) { work(); } }",
            .kind = .identifier,
        },
        .{ .word = "async", .source = "const f = async => 1;", .kind = .identifier },
        .{
            .word = "static",
            .source = "function f(static) { return static; }",
            .kind = .identifier,
        },
        .{ .word = "let", .source = "x = let < y;", .kind = .identifier },
        .{ .word = "await", .source = "function f(await) { return await; }", .kind = .identifier },
    };

    for (cases) |case| {
        try expect_kind(.javascript, &case);
    }
}

test "typescript contextual keywords used as names lex as identifiers" {
    const cases = [_]Case{
        .{ .word = "type", .source = "const f = type => 1;", .kind = .identifier },
        .{
            .word = "type",
            .source = "function f(type: any) { return type.typeParams; }",
            .kind = .identifier,
        },
        .{
            .word = "type",
            .source = "const { type, errorMessage } = event.data;",
            .kind = .identifier,
        },
        .{ .word = "type", .source = "const head = type.slice(1);", .kind = .identifier },
        .{
            .word = "namespace",
            .source = "let namespace = ns; namespace = 1; return namespace;",
            .kind = .identifier,
        },
        .{
            .word = "readonly",
            .source = "function f(readonly: any) { return readonly.x; }",
            .kind = .identifier,
        },
        .{
            .word = "keyof",
            .source = "function f(keyof: any) { return keyof.x; }",
            .kind = .identifier,
        },
        .{ .word = "is", .source = "function f(is: any) { return is.x; }", .kind = .identifier },
        .{
            .word = "declare",
            .source = "function f(declare: any) { return declare.x; }",
            .kind = .identifier,
        },
        .{
            .word = "abstract",
            .source = "function f(abstract: any) { return abstract.x; }",
            .kind = .identifier,
        },
        .{
            .word = "infer",
            .source = "function f(infer: any) { return infer.x; }",
            .kind = .identifier,
        },
        .{
            .word = "override",
            .source = "function f(override: any) { return override.x; }",
            .kind = .identifier,
        },
        .{
            .word = "satisfies",
            .source = "function f(satisfies: any) { return satisfies.x; }",
            .kind = .identifier,
        },
    };

    for (cases) |case| {
        try expect_kind(.typescript, &case);
    }
}

test "a comment between function and its name keeps the function kind" {
    try expect_kind(.javascript, &.{
        .word = "function",
        .source = "function /* c */ k() {}\n",
        .kind = .{ .keyword = .function },
    });
    try expect_kind(.typescript, &.{
        .word = "function",
        .source = "declare function /* c */ h(a: number): void;\n",
        .kind = .{ .keyword = .function },
    });
    try expect_kind(.javascript, &.{
        .word = "function",
        .source = "const f = function /* c */ () {};\n",
        .kind = .{ .keyword = .lambda },
    });
}

test "assertion keywords match only listed calls and exclude receivers and declarations" {
    const listed = [_]Case{
        .{ .word = "assert", .source = "assert(x);", .kind = .{ .keyword = .assert } },
        .{ .word = "assert", .source = "assert\t(x);", .kind = .{ .keyword = .assert } },
        .{ .word = "assert", .source = "assert\n(x);", .kind = .{ .keyword = .assert } },
        .{ .word = "assert", .source = "assert.ok(x);", .kind = .{ .keyword = .assert } },
        .{
            .word = "assert",
            .source = "assert.partialDeepStrictEqual(x, {});",
            .kind = .{ .keyword = .assert },
        },
        .{ .word = "assert", .source = "assert.strict(x);", .kind = .{ .keyword = .assert } },
        .{
            .word = "assert",
            .source = "assert.strict.equal(x, 1);",
            .kind = .{ .keyword = .assert },
        },
        .{ .word = "expect", .source = "expect<Array<any>>(x);", .kind = .{ .keyword = .assert } },
        .{ .word = "invariant", .source = "invariant(x);", .kind = .{ .keyword = .assert } },
    };

    for (listed) |case| {
        try expect_kind(.typescript, &case);
    }

    const non_assertions = [_]Case{
        .{ .word = "expect", .source = "this.expect(')');", .kind = .identifier },
        .{ .word = "assert", .source = "console.assert(count > 0);", .kind = .identifier },
        .{ .word = "assert", .source = "assert.expect(5);", .kind = .identifier },
        .{ .word = "assertValidHeaders", .source = "assertValidHeaders(h);", .kind = .identifier },
        .{ .word = "assert", .source = "function assert(x) {}", .kind = .identifier },
        .{ .word = "assert", .source = "function* assert(x) {}", .kind = .identifier },
        .{ .word = "expect", .source = "class C { async expect(v, y) {} }", .kind = .identifier },
        .{ .word = "invariant", .source = "const o = { invariant(x) {} };", .kind = .identifier },
        .{
            .word = "expect",
            .source = "interface P { expect(url: string): void; }",
            .kind = .identifier,
        },
    };

    for (non_assertions) |case| {
        try expect_kind(.typescript, &case);
    }
}

test "next-line nel u+0085 is rejected in javascript and whitespace in typescript" {
    for ([_][]const u8{ "x\u{0085}= 1;", "var\u{0085}a = 1;", "f(a,\u{0085}b);" }) |source| {
        var js_tokens = try lex_dialect(.javascript, source);
        defer js_tokens.deinit(std.testing.allocator);

        var ts_tokens = try lex_dialect(.typescript, source);
        defer ts_tokens.deinit(std.testing.allocator);

        try std.testing.expect(has_exact_kind(js_tokens.slice(), .error_token));
        try std.testing.expect(!has_exact_kind(ts_tokens.slice(), .error_token));
    }
}

test "jsx versus less-than disambiguates statement heads properties asi and generics" {
    const opens_js = [_][]const u8{
        "if (x) <a/>; else <b/>;",
        "while (x) <a/>;",
        "for (;;) <a/>;",
        "for (a in b) <a/>;",
        "for (a of b) <a/>;",
        "with (x) <a/>;",
        "let x\n<div />;",
        "var a\n<b/>;",
        "let a, b\n<c/>;",
        "x = <T extends X></T>;",
        "x = <a extends b />;",
        "x = <const a=\"1\" />;",
    };

    for (opens_js) |source| {
        try std.testing.expect(try tags_opened(source) > 0);
    }

    const less_js = [_][]const u8{
        "x = of < y;",
        "x = async < y;",
        "x = let < y;",
        "x = yield < y;",
        "x = await < y;",
        "x = static < y;",
        "x = a.default < b;",
        "x = a?.if < b;",
        "x = function () {} < a;",
        "x = class {} < a;",
        "x = async function () {} < a;",
    };

    for (less_js) |source| {
        try std.testing.expectEqual(0, try tags_opened(source));
    }
}

test "tsx jsx disambiguates asi declarations generic expressions and arrow forms" {
    const opens_tsx = [_][]const u8{
        "let x: null\n<div />;",
        "type A = {}\n<div />;",
        "declare function f(): null\n<div />;",
        "declare const x: number\n<div />;",
        "import \"x\"\n<h></h>;",
        "export * from \"x\"\n<h></h>;",
        "import x = require(\"x\")\n<h></h>;",
        "x = <T>(a) => a;",
        "x = <const T>(a) => a;",
    };

    for (opens_tsx) |source| {
        var tokens = try lex_dialect(.tsx, source);
        defer tokens.deinit(std.testing.allocator);

        try std.testing.expect(has_exact_kind(tokens.slice(), .jsx_tag_start));
    }

    const less_tsx = [_][]const u8{
        "v = class<T> {};",
        "v = function <T>(x: T) {};",
        "v = function* <T>(x: T) {};",
        "v = async function <T>(x: T) {};",
        "x = <T,>(a: T) => a;",
        "x = <const T,>(a: T) => a;",
        "x = <T = number>(a: T) => a;",
        "x = <T extends object>(a: T) => a;",
    };

    for (less_tsx) |source| {
        var tokens = try lex_dialect(.tsx, source);
        defer tokens.deinit(std.testing.allocator);

        try std.testing.expect(!has_exact_kind(tokens.slice(), .jsx_tag_start));
    }
}

test "deep templates jsx braces and value-brace divisions stay within lexer bounds" {
    const gpa = std.testing.allocator;
    var buffer: std.ArrayList(u8) = .empty;
    defer buffer.deinit(gpa);

    try buffer.appendSlice(gpa, "x = ");
    for (0..40) |_| try buffer.appendSlice(gpa, "`${");
    try buffer.appendSlice(gpa, "1");
    for (0..40) |_| try buffer.appendSlice(gpa, "}`");
    try buffer.appendSlice(gpa, ";");

    var deep_template = try lex_dialect(.javascript, buffer.items);
    defer deep_template.deinit(gpa);

    try std.testing.expect(!has_exact_kind(deep_template.slice(), .error_token));

    buffer.clearRetainingCapacity();
    for (0..70) |_| try buffer.appendSlice(gpa, "{");
    try buffer.appendSlice(gpa, "x = {} < b;");
    for (0..70) |_| try buffer.appendSlice(gpa, "}");

    var deep_braces = try lex_dialect(.javascript, buffer.items);
    defer deep_braces.deinit(gpa);

    try std.testing.expect(!has_exact_kind(deep_braces.slice(), .jsx_tag_start));

    buffer.clearRetainingCapacity();
    for (0..70) |_| try buffer.appendSlice(gpa, "x = {} / 1 / 2;\n");

    var divs = try lex_dialect(.javascript, buffer.items);
    defer divs.deinit(gpa);

    try std.testing.expect(!has_exact_kind(divs.slice(), .regex));
}

test "diagnose_error_token names malformed number string escape and comment faults" {
    try std.testing.expectEqual(
        Malformed{ .offset = 6, .reason = .numeric_separator_consecutive },
        diagnose_error_token("x = 1__0;", .{ .end = 8, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 5, .reason = .numeric_separator_trailing },
        diagnose_error_token("x = 1_;", .{ .end = 6, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 6, .reason = .expected_radix_digits },
        diagnose_error_token("x = 0x;", .{ .end = 6, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 5, .reason = .expected_exponent_digits },
        diagnose_error_token("x = 1e;", .{ .end = 6, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 4, .reason = .identifier_after_number },
        diagnose_error_token("x = 3in y;", .{ .end = 7, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 6, .reason = .invalid_radix_digit },
        diagnose_error_token("x = 0b2;", .{ .end = 7, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 4, .reason = .invalid_bigint },
        diagnose_error_token("x = 1.5n;", .{ .end = 8, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 5, .reason = .invalid_hex_escape },
        diagnose_error_token("x = '\\x0';", .{ .end = 9, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 5, .reason = .unicode_code_point_out_of_bounds },
        diagnose_error_token("x = '\\u{110000}';", .{ .end = 16, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 4, .reason = .unterminated_string },
        diagnose_error_token("x = 'abc", .{ .end = 8, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 3, .reason = .unterminated_block_comment },
        diagnose_error_token("x; /* abc", .{ .end = 9, .offset = 3 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 4, .reason = .unexpected_hash },
        diagnose_error_token("x = #;", .{ .end = 5, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 4, .reason = .unexpected_jsx_gt },
        diagnose_error_token("<a>b>c</a>", .{ .end = 5, .offset = 4 }),
    );
    try std.testing.expectEqual(
        Malformed{ .offset = 3, .reason = .unexpected_jsx_rbrace },
        diagnose_error_token("<a>}</a>", .{ .end = 4, .offset = 3 }),
    );
    try std.testing.expect(MalformedReason.of_u8(0) == null);
    try std.testing.expect(MalformedReason.unterminated_string.message().len > 0);
}

test "void return type opens a function body rather than an object literal" {
    const body_cases = [_][]const u8{
        "function r(): void { if (a && b) { g(); } }",
        "class C { m(): void { if (a && b) { g(); } } }",
        "function r(): string | void { if (a && b) { g(); } }",
        "function r(): Promise<void> | void { while (a) { g(); } }",
        "function r(): () => void { for (const x of xs) { g(x); } }",
        "function r(x: any): x is void { switch (x) { default: break; } }",
        "function r(): T extends U ? A : void { try { g(); } catch (e) {} }",
        "const f = function (): void { if (a) {} };",
        "const o = { m(): void { if (a) {} } };",
    };

    for (body_cases) |source| {
        var tokens = try lex_dialect(.typescript, source);
        defer tokens.deinit(std.testing.allocator);

        var saw_keyword = false;

        for (tokens.slice()) |token| {
            const exact = Kind.of_u16(token.code) orelse continue;

            switch (exact) {
                .if_keyword, .while_keyword, .for_keyword, .switch_keyword, .catch_keyword => {
                    if (token.kind == .keyword) saw_keyword = true;
                },
                else => {},
            }
        }

        try std.testing.expect(saw_keyword);
    }

    const object_cases = [_][]const u8{
        "const x = void { if() {} };",
        "const x = cond ? f() : void { if() {} };",
        "const x = () => void { if() {} };",
        "switch (x) { case f(): void { if() {} }; break; }",
    };

    for (object_cases) |source| {
        var tokens = try lex_dialect(.typescript, source);
        defer tokens.deinit(std.testing.allocator);

        var saw_if_keyword = false;

        for (tokens.slice()) |token| {
            const is_if = Kind.of_u16(token.code) == .if_keyword and token.kind == .keyword;
            if (is_if) saw_if_keyword = true;
        }

        try std.testing.expect(!saw_if_keyword);
    }
}

test "class method after template substitution keeps statement keywords" {
    const source = "class s { k() { g(`${x}`); } e() { if (e) {} while (w) {} } }";
    var tokens = try lex_dialect(.javascript, source);
    defer tokens.deinit(std.testing.allocator);

    var saw_if = false;
    var saw_while = false;

    for (tokens.slice()) |token| {
        const is_if = Kind.of_u16(token.code) == .if_keyword and token.is_keyword(.branch);
        if (is_if) saw_if = true;

        const is_while = Kind.of_u16(token.code) == .while_keyword and token.is_keyword(.loop);
        if (is_while) saw_while = true;
    }

    try std.testing.expect(saw_if);
    try std.testing.expect(saw_while);
}

test "for-of lexes of after parenthesized target and let of of" {
    const cases = [_][]const u8{
        "for ((a) of items) {}",
        "for ((a.b) of items) {}",
        "for ((let[a]) of foo);",
        "for ((async) of items) {}",
        "for (async of items) {}",
        "for await ((a) of items) {}",
        "for (let of of items) {}",
        "for (let of of of) {}",
        "for (let of items) {}",
    };

    for (cases) |source| {
        var tokens = try lex_dialect(.javascript, source);
        defer tokens.deinit(std.testing.allocator);

        var of_keywords: u32 = 0;

        for (tokens.slice()) |token| {
            const is_of = Kind.of_u16(token.code) == .of_keyword and token.is_keyword(.other);
            if (is_of) of_keywords += 1;
        }

        try std.testing.expectEqual(@as(u32, 1), of_keywords);
    }

    var let_of = try lex_dialect(.javascript, "for (let of of items) {}");
    defer let_of.deinit(std.testing.allocator);

    var saw_let_kw = false;

    for (let_of.slice()) |token| {
        const is_let = Kind.of_u16(token.code) == .let_keyword and token.kind == .keyword;
        if (is_let) saw_let_kw = true;
    }

    try std.testing.expect(saw_let_kw);

    var bare_let_of = try lex_dialect(.javascript, "for (let of items) {}");
    defer bare_let_of.deinit(std.testing.allocator);

    var saw_bare_let_kw = false;

    for (bare_let_of.slice()) |token| {
        const is_let = Kind.of_u16(token.code) == .let_keyword and token.kind == .keyword;
        if (is_let) saw_bare_let_kw = true;
    }

    try std.testing.expect(!saw_bare_let_kw);
}

test "deep jsx and template nesting lex cleanly and overflow returns truncated" {
    const gpa = std.testing.allocator;
    var source: std.ArrayList(u8) = .empty;
    defer source.deinit(gpa);

    try source.appendSlice(gpa, "x = ");

    for (0..1023) |_| try source.appendSlice(gpa, "<a>");
    for (0..1023) |_| try source.appendSlice(gpa, "</a>");

    try source.append(gpa, ';');

    var tokens: Tokens = try .init(gpa, 1 << 15);
    defer tokens.deinit(gpa);

    try lex(source.items, &tokens, .javascript);

    source.clearRetainingCapacity();
    tokens.clear();

    try source.appendSlice(gpa, "x = ");

    for (0..512) |_| try source.appendSlice(gpa, "<a>{");

    try source.append(gpa, '1');

    for (0..512) |_| try source.appendSlice(gpa, "}</a>");

    try source.append(gpa, ';');
    try lex(source.items, &tokens, .tsx);

    source.clearRetainingCapacity();
    tokens.clear();

    try source.appendSlice(gpa, "x = ");

    for (0..512) |_| try source.appendSlice(gpa, "`${");

    try source.append(gpa, '1');

    for (0..512) |_| try source.appendSlice(gpa, "}`");

    try source.append(gpa, ';');
    try lex(source.items, &tokens, .javascript);

    source.clearRetainingCapacity();
    tokens.clear();

    var huge_tokens: Tokens = try .init(gpa, 1 << 17);
    defer huge_tokens.deinit(gpa);

    try source.appendSlice(gpa, "x = ");

    for (0..8200) |_| try source.appendSlice(gpa, "<a>");
    for (0..8200) |_| try source.appendSlice(gpa, "</a>");

    try std.testing.expectError(
        error.Truncated,
        lex(source.items, &huge_tokens, .javascript),
    );
}

test "async function in property value, readonly paren array, construct sig, and numeric seps" {
    try expect_kind(.javascript, &.{
        .source = "const o = { m: async function () {} };\n",
        .word = "function",
        .kind = .{ .keyword = .lambda },
    });
    try expect_kind(.javascript, &.{
        .source = "class C { m = async function () {} }\n",
        .word = "function",
        .kind = .{ .keyword = .lambda },
    });
    try expect_kind(.javascript, &.{
        .source = "const o = { async function() {} };\n",
        .word = "function",
        .kind = .identifier,
    });
    try expect_kind(.typescript, &.{
        .source = "class C { public static async *function() {} }\n",
        .word = "function",
        .kind = .identifier,
    });
    try expect_kind(.typescript, &.{
        .source = "type A = readonly (keyof T)[];\n",
        .word = "readonly",
        .kind = .{ .keyword = .other },
    });
    try expect_kind(.typescript, &.{
        .source = "function f(a: readonly (string | number)[]) {}\n",
        .word = "readonly",
        .kind = .{ .keyword = .other },
    });
    try expect_kind(.typescript, &.{
        .source = "readonly(x);\n",
        .word = "readonly",
        .kind = .identifier,
    });
    try expect_kind(.typescript, &.{
        .source = "class C { readonly () {} }\n",
        .word = "readonly",
        .kind = .identifier,
    });
    try expect_kind(.typescript, &.{
        .source = "let x: { new (): T };\n",
        .word = "new",
        .kind = .{ .keyword = .other },
    });
    try expect_kind(.typescript, &.{
        .source = "declare const X: { new (props: P): X; prototype: X };\n",
        .word = "new",
        .kind = .{ .keyword = .other },
    });
    try expect_kind(.typescript, &.{
        .source = "const o = { new() {} };\n",
        .word = "new",
        .kind = .identifier,
    });
    try expect_kind(.typescript, &.{
        .source = "const o = { new(): T { return x; } };\n",
        .word = "new",
        .kind = .identifier,
    });

    const separator_cases = [_]struct {
        source: []const u8,
        offset: u32,
        reason: MalformedReason,
    }{
        .{ .source = "0x_1;\n", .offset = 2, .reason = .numeric_separator_invalid },
        .{ .source = "0b_1;\n", .offset = 2, .reason = .numeric_separator_invalid },
        .{ .source = "00_1;\n", .offset = 2, .reason = .numeric_separator_leading },
        .{ .source = "08_1;\n", .offset = 2, .reason = .numeric_separator_leading },
        .{ .source = "1_n;\n", .offset = 1, .reason = .numeric_separator_trailing },
        .{ .source = "1_.5;\n", .offset = 1, .reason = .numeric_separator_invalid },
        .{ .source = "1._5;\n", .offset = 2, .reason = .numeric_separator_invalid },
        .{ .source = "1_e1;\n", .offset = 1, .reason = .numeric_separator_invalid },
        .{ .source = "1e_1;\n", .offset = 2, .reason = .numeric_separator_invalid },
        .{ .source = "1e+_1;\n", .offset = 3, .reason = .numeric_separator_invalid },
    };

    for (separator_cases) |case| {
        var lexed: Lexed = try .init(.javascript, case.source);
        defer lexed.deinit();

        const malformed = lexed.tokens.slice()[0];

        try std.testing.expectEqual(@backingInt(Kind.error_token), malformed.code);

        const diag = diagnose_error_token(case.source, .{
            .end = malformed.end(),
            .offset = malformed.offset,
        });

        try std.testing.expectEqual(case.reason, diag.reason);
        try std.testing.expectEqual(case.offset, diag.offset);
    }
}

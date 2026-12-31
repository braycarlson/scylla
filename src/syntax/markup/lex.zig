const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const Tokens = @import("tokens.zig").Tokens;
const Vocabulary = @import("vocabulary.zig").Vocabulary;
const arguments_module = @import("arguments.zig");
const bits = @import("bits.zig");
const elements = @import("elements.zig");
const scan = @import("../../text.zig").scan;
const token = @import("token.zig");
const Dialect = Vocabulary.Dialect;
const RawTextTag = Vocabulary.RawTextTag;

const BranchKind = enum {
    branch_for,
    branch_if,
    branch_ifchanged,
};

const BranchState = struct {
    after_equals: bool,
    after_name: bool,
    comment_fresh: bool,
    foreign_depth: u32,
    kind: BranchKind,
    mode: Mode,
    raw_pending: ?RawKind,
    script_escape: ScriptEscape,
    tag_attribute_encoding: bool,
    tag_font_breakout: bool,
    tag_html_encoding: bool,
    tag_is_close: bool,
    tag_name: Name,
    value_unquoted: bool,
};

const Delimiters = struct {
    close: Kind,
    closer: []const u8,
    open: Kind,
};

const ForeignFrame = struct {
    name: Name,
    namespace: elements.Namespace,
};

const Range = struct {
    start: u32,
    stop: u32,
};

const RawOpeningOptions = struct {
    stage: ?RawTextTag.Stage = null,
};

const Lexer = struct {
    after_equals: bool,
    after_name: bool,
    branch_depth: u32,
    branch_restored: bool,
    branch_states: [branch_state_max]BranchState,
    comment_fresh: bool,
    dialect: Dialect,
    foreign_depth: u32,
    foreign_frames: [foreign_depth_max]ForeignFrame,
    length: u32,
    mode: Mode,
    position: u32,
    raw_pending: ?RawKind,
    raw_text_tags: []const RawTextTag,
    script_escape: ScriptEscape,
    source: []const u8,
    tag_attribute_encoding: bool,
    tag_font_breakout: bool,
    tag_html_encoding: bool,
    tag_is_close: bool,
    tag_name: Name,
    tokens: *Tokens,
    truncated: bool,
    value_unquoted: bool,
    verbatim_stop: ?u32,

    fn init(
        source: []const u8,
        tokens: *Tokens,
        raw_text_tags: []const RawTextTag,
        dialect: Dialect,
    ) Lexer {
        assert(source.len <= std.math.maxInt(u32));
        assert(raw_text_tags.len <= std.math.maxInt(u32));

        const length = token.source_length(source);

        assert(tokens.count() == 0);
        assert(tokens.end_previous == 0);

        return .{
            .after_equals = false,
            .after_name = false,
            .branch_depth = 0,
            .branch_restored = false,
            .branch_states = undefined,
            .comment_fresh = false,
            .dialect = dialect,
            .foreign_depth = 0,
            .foreign_frames = undefined,
            .length = length,
            .mode = .text,
            .position = 0,
            .raw_pending = null,
            .raw_text_tags = raw_text_tags,
            .script_escape = .none,
            .source = source,
            .tag_attribute_encoding = false,
            .tag_font_breakout = false,
            .tag_html_encoding = false,
            .tag_is_close = false,
            .tag_name = .empty,
            .tokens = tokens,
            .truncated = false,
            .value_unquoted = false,
            .verbatim_stop = null,
        };
    }

    fn run(lexer: *Lexer) error{Truncated}!void {
        lexer.lex_byte_order_mark();
        lexer.lex_front_matter();

        while (lexer.position < lexer.length) {
            const start = lexer.position;

            lexer.step();

            if (lexer.truncated) break;

            if (lexer.position <= start) {
                lexer.push(.error_token, .{ .start = start, .stop = lexer.length });
                lexer.position = lexer.length;

                break;
            }
        }

        if (lexer.truncated) {
            const start = lexer.tokens.end_previous;

            assert(start < lexer.length);

            lexer.tokens.push(
                .error_token,
                .between(
                    .{
                        .start = start,
                        .stop = lexer.length,
                    },
                ),
            ) catch unreachable;

            assert(lexer.tokens.end_previous == lexer.length);

            return error.Truncated;
        }

        assert(lexer.position == lexer.length);
        assert(lexer.tokens.end_previous == lexer.length);
    }

    fn lex_byte_order_mark(lexer: *Lexer) void {
        assert(lexer.position == 0);
        assert(lexer.mode == .text);

        if (!std.mem.startsWith(u8, lexer.source, scan.byte_order_mark)) return;

        lexer.advance(scan.byte_order_mark.len);
        lexer.push(.whitespace, .{ .start = 0, .stop = lexer.position });
    }

    fn lex_front_matter(lexer: *Lexer) void {
        assert(lexer.position <= scan.byte_order_mark.len);
        assert(lexer.mode == .text);

        const start = lexer.position;
        const end = scan.front_matter_end(lexer.source, start) orelse return;
        const close = end - scan.front_matter_fence_bytes;
        const open = start + scan.front_matter_fence_bytes;

        assert(open < close);

        if (lexer.dialect == .django) {
            for (open..close) |position| {
                if (lexer.template_closer(@intCast(position)) != null) return;
            }
        }

        lexer.advance(end - start);
        lexer.push(.comment_open, .{ .start = start, .stop = open });
        lexer.push(.comment_text, .{ .start = open, .stop = close });
        lexer.push(.comment_close, .{ .start = close, .stop = end });
    }

    fn step(lexer: *Lexer) void {
        assert(lexer.position < lexer.length);
        assert(!lexer.truncated);

        switch (lexer.mode) {
            .attribute_value => |quote| lexer.step_attribute_value(quote),
            .cdata => lexer.step_cdata(),
            .declaration => lexer.step_declaration(),
            .html_comment => lexer.step_html_comment(),
            .raw_text => |kind| lexer.step_raw_text(kind),
            .tag => lexer.step_tag(),
            .text => lexer.step_text(),
        }
    }

    fn step_attribute_value(lexer: *Lexer, quote: u8) void {
        assert(lexer.mode == .attribute_value);
        assert(quote == '"' or quote == '\'');

        if (lexer.lex_template_construct()) return;

        const start = lexer.position;

        if (lexer.byte_at(start) == quote) {
            lexer.advance(1);
            lexer.push(.quote, .{ .start = start, .stop = lexer.position });

            lexer.mode = .tag;
            lexer.after_equals = false;
            lexer.after_name = false;
            lexer.value_unquoted = false;

            return;
        }

        while (lexer.position < lexer.length) {
            if (lexer.byte_at(lexer.position) == quote) break;
            if (lexer.is_template_open(lexer.position)) break;

            lexer.advance(1);
        }

        lexer.foreign_note_attribute_value(.{ .start = start, .stop = lexer.position });
        lexer.push(.attribute_text, .{ .start = start, .stop = lexer.position });
    }

    fn step_cdata(lexer: *Lexer) void {
        assert(lexer.dialect == .django);
        assert(lexer.mode == .cdata);

        if (lexer.lex_template_construct()) return;

        lexer.lex_cdata_rest(lexer.position);
    }

    fn step_declaration(lexer: *Lexer) void {
        assert(lexer.dialect == .django);
        assert(lexer.mode == .declaration);

        if (lexer.lex_template_construct()) return;

        lexer.lex_declaration_rest(lexer.position);
    }

    fn step_html_comment(lexer: *Lexer) void {
        assert(lexer.mode == .html_comment);
        assert(lexer.position < lexer.length);

        const fresh = lexer.comment_fresh;

        lexer.comment_fresh = false;

        if (lexer.lex_template_construct()) return;

        const start = lexer.position;

        if (fresh) {
            if (lexer.byte_at(start) == '>') {
                lexer.advance(1);
                lexer.push(.html_comment_close, .{ .start = start, .stop = lexer.position });
                lexer.mode = .text;

                return;
            }

            if (lexer.matches_at(start, "->")) {
                lexer.advance(2);
                lexer.push(.html_comment_close, .{ .start = start, .stop = lexer.position });
                lexer.mode = .text;

                return;
            }
        }

        if (lexer.matches_at(start, "-->")) {
            lexer.advance(3);
            lexer.push(.html_comment_close, .{ .start = start, .stop = lexer.position });
            lexer.mode = .text;

            return;
        }

        if (lexer.matches_at(start, "--!>")) {
            lexer.advance(4);
            lexer.push(.html_comment_close, .{ .start = start, .stop = lexer.position });
            lexer.mode = .text;

            return;
        }

        lexer.advance(1);
        lexer.scan_while(continues_comment_text);
        lexer.push(.text, .{ .start = start, .stop = lexer.position });
    }

    fn step_raw_text(lexer: *Lexer, kind: RawKind) void {
        assert(lexer.mode == .raw_text);
        assert(lexer.position < lexer.length);

        if (lexer.lex_template_construct()) return;

        if (lexer.is_raw_text_end(lexer.position, kind)) {
            lexer.lex_close_tag_name();

            return;
        }

        const start = lexer.position;

        lexer.advance(1);
        lexer.scan_while(continues_text);
        lexer.push(kind.text_kind(), .{ .start = start, .stop = lexer.position });

        if (kind == .script) lexer.script_escape_step(.{ .start = start, .stop = lexer.position });
    }

    fn script_escape_step(lexer: *Lexer, range: Range) void {
        assert(range.start < range.stop);
        assert(range.stop <= lexer.length);

        var search = range.start;

        if (lexer.byte_at(range.start) == '<') {
            switch (lexer.script_escape) {
                .none => if (lexer.matches_at(range.start, "<!--")) {
                    lexer.script_escape = .escaped;
                    search = range.start + 2;
                },
                .escaped => if (lexer.is_name_delimited_at(range.start + 1, "script")) {
                    lexer.script_escape = .double;
                },
                .double => if (lexer.is_end_tag_at(range.start, "script")) {
                    lexer.script_escape = .escaped;
                },
            }
        }

        if (lexer.script_escape == .none) return;
        if (std.mem.find(u8, lexer.source[search..range.stop], "-->") == null) return;

        lexer.script_escape = .none;
    }

    fn step_tag(lexer: *Lexer) void {
        assert(lexer.mode == .tag);
        assert(lexer.position < lexer.length);

        const value_open = lexer.after_equals or lexer.value_unquoted;

        if (lexer.lex_template_construct()) {
            lexer.template_tag_after(value_open);

            return;
        }

        const byte = lexer.byte_at(lexer.position) orelse return;

        if (scan.is_ascii_whitespace(byte)) {
            lexer.lex_whitespace();
            lexer.value_unquoted = false;

            return;
        }

        if (lexer.lex_branch_angle(byte, value_open)) return;

        if (lexer.lex_tag_punctuation(byte)) return;
        if (lexer.dialect == .django) return lexer.lex_tag_run();

        const start = lexer.position;

        if (lexer.after_equals) {
            lexer.scan_while(continues_unquoted_value);
            lexer.foreign_note_attribute_value(.{ .start = start, .stop = lexer.position });
            lexer.push(.attribute_text, .{ .start = start, .stop = lexer.position });

            lexer.after_equals = false;
            lexer.after_name = false;
        } else {
            assert(byte != '/');
            assert(byte != '>');
            assert(!lexer.is_template_open(start));

            lexer.advance(1);
            lexer.scan_while(continues_attribute_name);
            lexer.foreign_note_attribute_name(.{ .start = start, .stop = lexer.position });
            lexer.push(.attribute_name, .{ .start = start, .stop = lexer.position });

            lexer.after_name = true;
        }
    }

    fn template_tag_after(lexer: *Lexer, value_open: bool) void {
        assert(lexer.position <= lexer.length);

        defer lexer.branch_restored = false;

        if (lexer.dialect != .django) return;
        if (lexer.mode != .tag) return;
        if (lexer.branch_restored) return;

        lexer.after_equals = false;
        lexer.after_name = !value_open;
        lexer.value_unquoted = value_open;
    }

    fn lex_branch_angle(lexer: *Lexer, byte: u8, value_open: bool) bool {
        assert(lexer.mode == .tag);
        assert(lexer.position < lexer.length);

        if (byte != '<') return false;
        if (lexer.dialect != .django) return false;
        if (value_open) return false;
        if (lexer.branch_depth == 0) return false;

        const start = lexer.position;

        if (lexer.matches_at(start, "</")) {
            if (lexer.is_name_start(start +| 2)) {
                lexer.after_equals = false;
                lexer.value_unquoted = false;
                lexer.lex_close_tag_name();

                return true;
            }
        }

        if (lexer.is_name_start(start +| 1)) {
            lexer.after_equals = false;
            lexer.value_unquoted = false;
            lexer.mode = .text;
            lexer.lex_angle();

            return true;
        }

        return false;
    }

    fn step_text(lexer: *Lexer) void {
        assert(lexer.mode == .text);
        assert(lexer.position < lexer.length);

        if (lexer.lex_template_construct()) return;

        if (lexer.byte_at(lexer.position) == '<') {
            lexer.lex_angle();

            return;
        }

        const start = lexer.position;

        lexer.scan_while(continues_text);
        lexer.push(.text, .{ .start = start, .stop = lexer.position });
    }

    fn lex_angle(lexer: *Lexer) void {
        assert(lexer.mode == .text);
        assert(lexer.byte_at(lexer.position) == '<');

        const start = lexer.position;

        if (lexer.matches_at(start, "<!--")) {
            lexer.advance(4);
            lexer.push(.html_comment_open, .{ .start = start, .stop = lexer.position });
            lexer.comment_fresh = true;
            lexer.mode = .html_comment;

            return;
        }

        if (lexer.matches_at(start, "<!")) return lexer.lex_markup_declaration();
        if (lexer.matches_at(start, "<?")) return lexer.lex_markup_declaration();

        if (lexer.matches_at(start, "</")) {
            if (lexer.is_name_start(start +| 2)) return lexer.lex_close_tag_name();
        }

        if (lexer.is_name_start(start +| 1)) {
            lexer.advance(1);
            lexer.push(.angle_open, .{ .start = start, .stop = lexer.position });

            const name = lexer.lex_element_name();
            const spelled = lexer.name_bytes(name);
            const foreign_child = lexer.namespace_current().is_foreign_child_start(spelled);

            lexer.tag_attribute_encoding = false;
            lexer.tag_font_breakout = false;
            lexer.tag_html_encoding = false;
            lexer.tag_is_close = false;
            lexer.tag_name = name;
            lexer.raw_pending = if (foreign_child) null else RawKind.of_element_name(spelled);
            lexer.mode = .tag;

            return;
        }

        lexer.advance(1);
        lexer.push(.text, .{ .start = start, .stop = lexer.position });
    }

    fn lex_close_tag_name(lexer: *Lexer) void {
        assert(lexer.position < lexer.length);
        assert(lexer.matches_at(lexer.position, "</"));

        const start = lexer.position;

        lexer.advance(2);
        lexer.push(.angle_open_slash, .{ .start = start, .stop = lexer.position });

        lexer.tag_attribute_encoding = false;
        lexer.tag_font_breakout = false;
        lexer.tag_html_encoding = false;
        lexer.tag_is_close = true;
        lexer.tag_name = lexer.lex_element_name();
        lexer.raw_pending = null;
        lexer.mode = .tag;
    }

    fn lex_delimited(lexer: *Lexer, delimiters: *const Delimiters) Name {
        assert(lexer.byte_at(lexer.position) == '{');
        assert(delimiters.close.is_token());
        assert(delimiters.closer.len == 2);
        assert(delimiters.open.is_token());

        const start = lexer.position;

        lexer.advance(2);
        lexer.push(delimiters.open, .{ .start = start, .stop = lexer.position });

        var name: Name = .empty;
        var name_pending = delimiters.open == .tag_open;

        while (lexer.position < lexer.length) {
            if (lexer.matches_at(lexer.position, delimiters.closer)) {
                const close_start = lexer.position;

                lexer.advance(token.source_length(delimiters.closer));
                lexer.push(delimiters.close, .{ .start = close_start, .stop = lexer.position });

                return name;
            }

            if (lexer.dialect == .django) {
                const byte = lexer.byte_at(lexer.position) orelse unreachable;

                assert(byte != '\n');
            }

            if (name_pending) {
                const scanned = lexer.lex_interior_token(delimiters.closer, true);

                if (!scanned.is_empty()) {
                    name = scanned;
                    name_pending = false;
                }
            } else {
                _ = lexer.lex_interior_token(delimiters.closer, false);
            }
        }

        assert(lexer.dialect == .html or lexer.truncated);

        return name;
    }

    fn lex_element_name(lexer: *Lexer) Name {
        assert(lexer.position <= lexer.length);

        const start = lexer.position;

        lexer.scan_while(is_name_byte);

        if (lexer.position == start) return .empty;

        const stop = lexer.position;

        lexer.push(.element_name, .{ .start = start, .stop = stop });

        assert(start < stop);

        return .{ .start = start, .stop = stop };
    }

    fn lex_interior_number(lexer: *Lexer, closer: []const u8) void {
        assert(closer.len == 2);
        assert(std.ascii.isDigit(lexer.source[lexer.position]));

        const start = lexer.position;

        lexer.scan_while(is_number_byte);
        lexer.scan_interior_run(closer);

        if (!lexer.is_number_text(start)) {
            lexer.position = start;
            lexer.scan_interior_run(closer);
        }

        const kind: Kind = if (lexer.is_number_text(start)) .number else .identifier;

        lexer.push(kind, .{ .start = start, .stop = lexer.position });
    }

    fn lex_interior_string(lexer: *Lexer, quote: u8, closer: []const u8) void {
        assert(lexer.byte_at(lexer.position) == quote);
        assert(quote == '"' or quote == '\'');
        assert(closer.len == 2);

        const start = lexer.position;

        lexer.advance(1);

        while (lexer.position < lexer.length) {
            const byte = lexer.byte_at(lexer.position) orelse break;
            if (byte == '\n') break;
            if (lexer.matches_at(lexer.position, closer)) break;

            if (byte == '\\') {
                lexer.advance(1);

                if (lexer.byte_at(lexer.position) == '\n') break;

                if (lexer.dialect == .django) {
                    if (lexer.matches_at(lexer.position, closer)) break;
                }

                lexer.advance(1);

                continue;
            }

            lexer.advance(1);

            if (byte == quote) break;
        }

        lexer.push(.string, .{ .start = start, .stop = lexer.position });
    }

    fn lex_interior_token(lexer: *Lexer, closer: []const u8, name_pending: bool) Name {
        assert(closer.len == 2);
        assert(lexer.position < lexer.length);

        const start = lexer.position;
        const byte = lexer.byte_at(start) orelse return .empty;

        if (lexer.dialect == .django) {
            if (lexer.python_space_at(start) > 0) {
                lexer.lex_python_whitespace();

                return .empty;
            }

            if (name_pending) return lexer.lex_tag_word(closer);
        }

        if (scan.is_ascii_whitespace(byte)) {
            assert(lexer.dialect == .html);

            lexer.lex_whitespace();

            return .empty;
        }

        if (interior_punctuation(byte)) |kind| {
            lexer.advance(1);
            lexer.push(kind, .{ .start = start, .stop = lexer.position });

            return .empty;
        }

        const quoted = byte == '"' or byte == '\'';

        if (quoted) {
            lexer.lex_interior_string(byte, closer);

            return .empty;
        }

        if (std.ascii.isDigit(byte)) {
            lexer.lex_interior_number(closer);

            return .empty;
        }

        const kind: Kind = if (name_pending) .tag_name else .identifier;

        lexer.scan_interior_run(closer);

        if (lexer.position == start) lexer.advance(1);

        const stop = lexer.position;

        lexer.push(kind, .{ .start = start, .stop = stop });

        assert(start < stop);

        return .{ .start = start, .stop = stop };
    }

    fn lex_markup_declaration(lexer: *Lexer) void {
        assert(lexer.byte_at(lexer.position) == '<');
        assert(lexer.position + 2 <= lexer.length);

        const start = lexer.position;

        if (lexer.namespace_current().is_foreign_content()) {
            if (lexer.matches_at(start, "<![CDATA[")) return lexer.lex_cdata(start);
        }

        lexer.advance(2);
        lexer.lex_declaration_rest(start);
    }

    fn lex_cdata(lexer: *Lexer, start: u32) void {
        assert(lexer.matches_at(start, "<![CDATA["));
        assert(lexer.namespace_current().is_foreign_content());

        lexer.advance(9);
        lexer.lex_cdata_rest(start);
    }

    fn lex_cdata_rest(lexer: *Lexer, start: u32) void {
        assert(start <= lexer.position);
        assert(lexer.position <= lexer.length);

        lexer.mode = .text;

        while (lexer.position < lexer.length) {
            if (lexer.matches_at(lexer.position, "]]>")) {
                lexer.advance(3);

                break;
            }

            const constructs = lexer.dialect == .django and lexer.is_template_open(lexer.position);

            if (constructs) {
                lexer.mode = .cdata;

                break;
            }

            lexer.advance(1);
        }

        lexer.push(.doctype_text, .{ .start = start, .stop = lexer.position });

        assert(lexer.position > start);
    }

    fn lex_declaration_rest(lexer: *Lexer, start: u32) void {
        assert(start <= lexer.position);
        assert(lexer.position <= lexer.length);

        lexer.scan_while(continues_declaration);

        lexer.mode = .text;

        if (lexer.position < lexer.length) {
            if (lexer.byte_at(lexer.position) == '>') {
                lexer.advance(1);
            } else {
                assert(lexer.dialect == .django);
                assert(lexer.is_template_open(lexer.position));

                lexer.mode = .declaration;
            }
        }

        lexer.push(.doctype_text, .{ .start = start, .stop = lexer.position });

        assert(lexer.position > start);
    }

    fn lex_python_whitespace(lexer: *Lexer) void {
        assert(lexer.dialect == .django);
        assert(lexer.python_space_at(lexer.position) > 0);

        const start = lexer.position;

        while (lexer.position < lexer.length) {
            const length = lexer.python_space_at(lexer.position);
            if (length == 0) break;

            assert(lexer.source[lexer.position] != '\n');

            lexer.advance(length);
        }

        assert(lexer.position > start);

        lexer.push(.whitespace, .{ .start = start, .stop = lexer.position });
    }

    fn lex_raw_body(lexer: *Lexer, opening: RawOpening) void {
        assert(lexer.dialect == .django);
        assert(opening.pair.end.len > 0);

        const start = lexer.position;
        const stop = lexer.raw_body_stop(opening);

        switch (opening.pair.body) {
            .comment => {
                lexer.position = stop;

                lexer.push(.comment_text, .{ .start = start, .stop = stop });
            },
            .markup => lexer.verbatim_stop = stop,
            .text => {
                lexer.position = stop;

                lexer.push(.verbatim_text, .{ .start = start, .stop = stop });
            },
        }
    }

    fn raw_body_stop(lexer: *const Lexer, opening: RawOpening) u32 {
        assert(lexer.dialect == .django);
        assert(opening.pair.end.len > 0);

        var position = lexer.position;
        var nested: ?RawOpening = null;

        while (position < lexer.length) {
            const stop = lexer.construct_stop(position) orelse {
                position += 1;

                continue;
            };

            if (lexer.matches_at(position, "{%")) {
                const content = lexer.tag_content(.{ .start = position, .stop = stop });

                if (nested) |held| {
                    if (raw_opening_ends(held, content)) nested = null;
                } else {
                    if (raw_opening_ends(opening, content)) break;

                    if (opening.pair.stage == .parser) {
                        nested = raw_opening_of(
                            lexer.raw_text_tags,
                            content,
                            .{ .stage = .lexer },
                        );
                    }
                }
            }

            position = stop;
        }

        assert(position <= lexer.length);
        assert(position >= lexer.position);

        return position;
    }

    fn lex_raw_body_opened(lexer: *Lexer, start: u32) void {
        assert(lexer.dialect == .django);
        assert(start < lexer.position);

        if (lexer.truncated) return;

        const content = lexer.tag_content(.{ .start = start, .stop = lexer.position });
        const opening = raw_opening_of(
            lexer.raw_text_tags,
            content,
            .{ .stage = null },
        ) orelse return;

        lexer.lex_raw_body(opening);
    }

    fn lex_tag_punctuation(lexer: *Lexer, byte: u8) bool {
        assert(lexer.mode == .tag);
        assert(lexer.byte_at(lexer.position) == byte);

        if (lexer.dialect == .django) return lexer.lex_tag_punctuation_django(byte);

        const start = lexer.position;

        if (byte == '>') {
            lexer.advance(1);
            lexer.push(.angle_close, .{ .start = start, .stop = lexer.position });
            lexer.close_open_tag();

            return true;
        }

        if (byte == '/') {
            if (lexer.byte_after(start) == '>') {
                lexer.advance(2);
                lexer.push(.slash_angle_close, .{ .start = start, .stop = lexer.position });
                lexer.close_self_closing_tag();

                return true;
            }

            if (!lexer.after_equals) {
                lexer.advance(1);
                lexer.push(.slash, .{ .start = start, .stop = lexer.position });

                lexer.after_name = false;

                return true;
            }
        }

        if (byte == '=') {
            if (!lexer.after_name) return false;

            lexer.advance(1);
            lexer.push(.equals, .{ .start = start, .stop = lexer.position });

            lexer.after_equals = true;
            lexer.after_name = false;

            return true;
        }

        if (lexer.after_equals) {
            const quoted = byte == '"' or byte == '\'';

            if (quoted) {
                lexer.advance(1);
                lexer.push(.quote, .{ .start = start, .stop = lexer.position });

                lexer.mode = .{ .attribute_value = byte };

                return true;
            }
        }

        return false;
    }

    fn lex_tag_punctuation_django(lexer: *Lexer, byte: u8) bool {
        assert(lexer.dialect == .django);
        assert(lexer.byte_at(lexer.position) == byte);

        const start = lexer.position;

        switch (byte) {
            '>' => {
                lexer.advance(1);
                lexer.push(.angle_close, .{ .start = start, .stop = lexer.position });
                lexer.close_open_tag();
            },
            '/' => {
                if (lexer.after_equals) return false;
                if (lexer.value_unquoted) return false;

                if (lexer.byte_after(start) != '>') {
                    lexer.advance(1);
                    lexer.push(.slash, .{ .start = start, .stop = lexer.position });
                    lexer.after_name = false;

                    return true;
                }

                lexer.advance(2);
                lexer.push(.slash_angle_close, .{ .start = start, .stop = lexer.position });
                lexer.close_self_closing_tag();
            },
            '=' => {
                if (lexer.after_equals) return false;
                if (lexer.value_unquoted) return false;
                if (!lexer.after_name) return false;

                lexer.advance(1);
                lexer.push(.equals, .{ .start = start, .stop = lexer.position });

                lexer.after_equals = true;
                lexer.after_name = false;
            },
            '"', '\'' => {
                if (!lexer.after_equals) return false;

                lexer.advance(1);
                lexer.push(.quote, .{ .start = start, .stop = lexer.position });
                lexer.mode = .{ .attribute_value = byte };
                lexer.after_equals = false;
                lexer.after_name = false;
                lexer.value_unquoted = false;
            },
            else => return false,
        }

        return true;
    }

    fn lex_tag_run(lexer: *Lexer) void {
        assert(lexer.dialect == .django);
        assert(lexer.mode == .tag);

        const value = lexer.after_equals or lexer.value_unquoted;
        const start = lexer.position;

        if (value) {
            lexer.scan_while(continues_value_run);
            lexer.foreign_note_attribute_value(.{ .start = start, .stop = lexer.position });
            lexer.push(.attribute_text, .{ .start = start, .stop = lexer.position });
            lexer.after_equals = false;
            lexer.after_name = false;
            lexer.value_unquoted = true;
        } else {
            lexer.advance(1);
            lexer.scan_while(continues_tag_run);
            lexer.foreign_note_attribute_name(.{ .start = start, .stop = lexer.position });
            lexer.push(.attribute_name, .{ .start = start, .stop = lexer.position });
            lexer.after_equals = false;
            lexer.after_name = true;
            lexer.value_unquoted = false;
        }

        assert(lexer.position > start);
    }

    fn lex_tag_word(lexer: *Lexer, closer: []const u8) Name {
        assert(lexer.dialect == .django);
        assert(lexer.python_space_at(lexer.position) == 0);
        assert(closer.len <= std.math.maxInt(u32));

        const start = lexer.position;

        while (lexer.position < lexer.length) {
            if (lexer.matches_at(lexer.position, closer)) break;
            if (lexer.python_space_at(lexer.position) > 0) break;

            lexer.advance(1);
        }

        assert(lexer.position > start);

        lexer.push(.tag_name, .{ .start = start, .stop = lexer.position });

        return .{ .start = start, .stop = lexer.position };
    }

    fn lex_template_comment(lexer: *Lexer) void {
        assert(lexer.position + 2 <= lexer.length);
        assert(lexer.matches_at(lexer.position, "{#"));

        const start = lexer.position;

        lexer.advance(2);
        lexer.push(.comment_open, .{ .start = start, .stop = lexer.position });

        const text_start = lexer.position;

        lexer.scan_while(continues_template_comment);
        lexer.push(.comment_text, .{ .start = text_start, .stop = lexer.position });

        if (lexer.dialect == .django) {
            assert(lexer.truncated or lexer.matches_at(lexer.position, "#}"));
        }

        if (lexer.matches_at(lexer.position, "#}")) {
            const close_start = lexer.position;

            lexer.advance(2);
            lexer.push(.comment_close, .{ .start = close_start, .stop = lexer.position });
        }

        if (lexer.dialect == .django) lexer.branch_restored = true;
    }

    fn lex_template_construct(lexer: *Lexer) bool {
        assert(lexer.position < lexer.length);
        assert(!lexer.truncated);

        if (!lexer.is_template_open(lexer.position)) return false;

        if (lexer.verbatim_stop) |stop| assert(stop <= lexer.position);

        lexer.verbatim_stop = null;
        lexer.branch_restored = false;

        const next = lexer.byte_after(lexer.position) orelse unreachable;

        switch (next) {
            '{' => _ = lexer.lex_delimited(&.{
                .close = .variable_close,
                .closer = "}}",
                .open = .variable_open,
            }),
            '%' => lexer.lex_template_tag(),
            '#' => lexer.lex_template_comment(),
            else => unreachable,
        }

        return true;
    }

    fn lex_template_tag(lexer: *Lexer) void {
        assert(lexer.matches_at(lexer.position, "{%"));

        const start = lexer.position;
        const token_start = lexer.tokens.count();
        const name = lexer.lex_delimited(&.{
            .close = .tag_close,
            .closer = "%}",
            .open = .tag_open,
        });
        const text = lexer.name_bytes(name);

        assert(text.len <= lexer.length);

        if (lexer.dialect == .django) {
            lexer.branch_step(text);
            lexer.note_silent_tag(token_start);

            return lexer.lex_raw_body_opened(start);
        }

        for (lexer.raw_text_tags) |pair| {
            if (std.mem.eql(u8, pair.name, text)) return lexer.lex_verbatim_body(pair);
        }
    }

    fn note_silent_tag(lexer: *Lexer, token_start: u32) void {
        assert(lexer.dialect == .django);
        assert(token_start <= lexer.tokens.count());

        if (lexer.truncated) return;
        if (lexer.branch_restored) return;
        if (token_start == lexer.tokens.count()) return;

        const range: bits.Range = .{ .start = token_start, .end = lexer.tokens.count() };

        if (bits.is_silent_tag(lexer.tokens.slice(), lexer.source, range)) {
            lexer.branch_restored = true;
        }
    }

    fn branch_step(lexer: *Lexer, text: []const u8) void {
        assert(lexer.dialect == .django);
        assert(lexer.branch_depth <= branch_state_max);
        assert(text.len <= lexer.length);

        if (std.mem.eql(u8, text, "if")) return lexer.branch_push(.branch_if);
        if (std.mem.eql(u8, text, "for")) return lexer.branch_push(.branch_for);
        if (std.mem.eql(u8, text, "ifchanged")) return lexer.branch_push(.branch_ifchanged);
        if (lexer.branch_depth == 0) return;

        const top = &lexer.branch_states[lexer.branch_depth - 1];

        if (std.mem.eql(u8, text, "elif")) {
            if (top.kind == .branch_if) lexer.branch_restore(top);

            return;
        }

        if (std.mem.eql(u8, text, "else")) {
            switch (top.kind) {
                .branch_if, .branch_ifchanged => lexer.branch_restore(top),
                .branch_for => {},
            }

            return;
        }

        if (std.mem.eql(u8, text, "empty")) {
            if (top.kind == .branch_for) lexer.branch_restore(top);

            return;
        }

        const closes = (top.kind == .branch_if and std.mem.eql(u8, text, "endif")) or
            (top.kind == .branch_for and std.mem.eql(u8, text, "endfor")) or
            (top.kind == .branch_ifchanged and std.mem.eql(u8, text, "endifchanged"));

        if (closes) {
            lexer.branch_depth -= 1;
            lexer.branch_restored = true;
        }
    }

    fn branch_push(lexer: *Lexer, kind: BranchKind) void {
        assert(lexer.dialect == .django);
        assert(lexer.branch_depth <= branch_state_max);

        if (lexer.branch_depth == branch_state_max) return;

        lexer.branch_states[lexer.branch_depth] = .{
            .after_equals = lexer.after_equals,
            .after_name = lexer.after_name,
            .comment_fresh = lexer.comment_fresh,
            .foreign_depth = lexer.foreign_depth,
            .kind = kind,
            .mode = lexer.mode,
            .raw_pending = lexer.raw_pending,
            .script_escape = lexer.script_escape,
            .tag_attribute_encoding = lexer.tag_attribute_encoding,
            .tag_font_breakout = lexer.tag_font_breakout,
            .tag_html_encoding = lexer.tag_html_encoding,
            .tag_is_close = lexer.tag_is_close,
            .tag_name = lexer.tag_name,
            .value_unquoted = lexer.value_unquoted,
        };

        lexer.branch_depth += 1;
        lexer.branch_restored = true;
    }

    fn branch_restore(lexer: *Lexer, state: *const BranchState) void {
        assert(lexer.dialect == .django);
        assert(lexer.branch_depth > 0);

        if (state.mode == .attribute_value) {
            const quote = state.mode.attribute_value;

            assert(quote == '"' or quote == '\'');
        }

        lexer.after_equals = state.after_equals;
        lexer.after_name = state.after_name;
        lexer.comment_fresh = state.comment_fresh;
        lexer.foreign_depth = state.foreign_depth;
        lexer.mode = state.mode;
        lexer.raw_pending = state.raw_pending;
        lexer.script_escape = state.script_escape;
        lexer.tag_attribute_encoding = state.tag_attribute_encoding;
        lexer.tag_font_breakout = state.tag_font_breakout;
        lexer.tag_html_encoding = state.tag_html_encoding;
        lexer.tag_is_close = state.tag_is_close;
        lexer.tag_name = state.tag_name;
        lexer.value_unquoted = state.value_unquoted;
        lexer.branch_restored = true;
    }

    fn lex_verbatim_body(lexer: *Lexer, pair: RawTextTag) void {
        assert(pair.end.len > 0);
        assert(lexer.dialect == .html);

        const start = lexer.position;
        var stop = start;

        while (stop < lexer.length) {
            if (lexer.is_verbatim_end(stop, pair.end)) break;

            stop += 1;
        }

        assert(stop <= lexer.length);

        switch (pair.body) {
            .comment => {
                lexer.position = stop;

                lexer.push(.comment_text, .{ .start = start, .stop = stop });
            },
            .markup => lexer.verbatim_stop = stop,
            .text => {
                lexer.position = stop;

                lexer.push(.verbatim_text, .{ .start = start, .stop = stop });
            },
        }
    }

    fn lex_whitespace(lexer: *Lexer) void {
        assert(lexer.position < lexer.length);

        const start = lexer.position;

        lexer.scan_while(continues_whitespace);
        lexer.push(.whitespace, .{ .start = start, .stop = lexer.position });

        assert(lexer.position >= start);
    }

    fn scan_interior_run(lexer: *Lexer, closer: []const u8) void {
        assert(closer.len == 2);

        while (lexer.position < lexer.length) {
            if (lexer.is_interior_boundary(lexer.position, closer)) break;

            lexer.advance(1);
        }

        assert(lexer.position <= lexer.length);
    }

    fn scan_while(lexer: *Lexer, comptime keep: fn (*const Lexer, u32) bool) void {
        while (lexer.position < lexer.length) {
            if (!keep(lexer, lexer.position)) break;

            lexer.advance(1);
        }

        assert(lexer.position <= lexer.length);
    }

    fn push(lexer: *Lexer, kind: Kind, range: Range) void {
        assert(kind.is_token());
        assert(range.start <= range.stop);

        if (lexer.truncated) return;
        if (range.stop <= range.start) return;

        if (lexer.tokens.count() + 1 < lexer.tokens.capacity()) {
            lexer.tokens.push(
                kind,
                .between(
                    .{
                        .start = range.start,
                        .stop = range.stop,
                    },
                ),
            ) catch unreachable;

            return;
        }

        lexer.truncated = true;
        lexer.position = lexer.length;
    }

    fn advance(lexer: *Lexer, step_count: u32) void {
        assert(step_count > 0);

        lexer.position = @min(lexer.position +| step_count, lexer.length);

        assert(lexer.position <= lexer.length);
    }

    fn close_open_tag(lexer: *Lexer) void {
        assert(lexer.position <= lexer.length);
        assert(lexer.mode == .tag);

        if (lexer.tag_is_close) {
            lexer.foreign_apply_close();
        } else {
            lexer.foreign_apply_open(false);
        }

        lexer.after_equals = false;
        lexer.after_name = false;
        lexer.value_unquoted = false;
        lexer.mode = if (lexer.raw_pending) |kind| .{ .raw_text = kind } else .text;
        lexer.raw_pending = null;
        lexer.script_escape = .none;
        lexer.tag_name = .empty;
        lexer.tag_is_close = false;
        lexer.tag_attribute_encoding = false;
        lexer.tag_font_breakout = false;
        lexer.tag_html_encoding = false;
    }

    fn close_self_closing_tag(lexer: *Lexer) void {
        assert(lexer.position <= lexer.length);
        assert(lexer.mode == .tag);

        if (lexer.tag_is_close) {
            lexer.foreign_apply_close();
        } else {
            lexer.foreign_apply_open(true);
        }

        lexer.raw_pending = null;
        lexer.mode = .text;
        lexer.after_equals = false;
        lexer.after_name = false;
        lexer.value_unquoted = false;
        lexer.tag_name = .empty;
        lexer.tag_is_close = false;
        lexer.tag_attribute_encoding = false;
        lexer.tag_font_breakout = false;
        lexer.tag_html_encoding = false;
    }

    fn namespace_current(lexer: *const Lexer) elements.Namespace {
        assert(lexer.foreign_depth <= foreign_depth_max);
        assert(lexer.length == lexer.source.len);

        if (lexer.foreign_depth == 0) return .html;
        return lexer.foreign_frames[lexer.foreign_depth - 1].namespace;
    }

    fn foreign_note_attribute_name(lexer: *Lexer, range: Range) void {
        assert(range.start <= range.stop);
        assert(range.stop <= lexer.length);

        if (lexer.foreign_depth == 0) return;
        if (lexer.tag_is_close) return;

        const tag = lexer.name_bytes(lexer.tag_name);
        const attribute = lexer.source[range.start..range.stop];

        if (elements.equals(tag, "font")) {
            if (elements.is_font_breakout_attribute(attribute)) lexer.tag_font_breakout = true;
        }

        if (elements.equals(tag, "annotation-xml")) {
            lexer.tag_attribute_encoding = elements.equals(attribute, "encoding");
        } else {
            lexer.tag_attribute_encoding = false;
        }
    }

    fn foreign_note_attribute_value(lexer: *Lexer, range: Range) void {
        assert(range.start <= range.stop);
        assert(range.stop <= lexer.length);

        if (!lexer.tag_attribute_encoding) return;

        lexer.tag_attribute_encoding = false;

        if (elements.is_html_encoding_value(lexer.source[range.start..range.stop])) {
            lexer.tag_html_encoding = true;
        }
    }

    fn foreign_apply_open(lexer: *Lexer, self_closing: bool) void {
        assert(lexer.foreign_depth <= foreign_depth_max);
        assert(!lexer.tag_is_close);

        if (lexer.tag_name.is_empty()) return;

        const tag = lexer.name_bytes(lexer.tag_name);
        var parent_ns = lexer.namespace_current();

        if (parent_ns.is_foreign_content()) {
            if (elements.is_foreign_breakout(tag, lexer.tag_font_breakout)) {
                lexer.foreign_pop_to_html();
                parent_ns = lexer.namespace_current();
            }
        }

        const child_ns = parent_ns.child_for(tag, lexer.tag_html_encoding);

        if (child_ns.is_foreign()) {
            if (self_closing) return;

            lexer.foreign_push(lexer.tag_name, child_ns);

            return;
        }

        if (lexer.foreign_depth == 0) return;
        if (elements.is_void(tag)) return;

        for (0..foreign_depth_max) |_| {
            if (lexer.foreign_depth == 0) break;

            const top = lexer.foreign_frames[lexer.foreign_depth - 1];
            if (top.namespace != .html) break;
            if (!elements.closes_implied(&.{
                .open = lexer.name_bytes(top.name),
                .opening = tag,
                .quirks_mode = false,
            })) {
                break;
            }

            lexer.foreign_depth -= 1;
        }

        lexer.foreign_push(lexer.tag_name, .html);
    }

    fn foreign_push(lexer: *Lexer, name: Name, namespace: elements.Namespace) void {
        assert(lexer.foreign_depth <= foreign_depth_max);
        assert(!name.is_empty());

        if (lexer.foreign_depth >= foreign_depth_max) return;

        lexer.foreign_frames[lexer.foreign_depth] = .{
            .name = name,
            .namespace = namespace,
        };
        lexer.foreign_depth += 1;
    }

    fn foreign_apply_close(lexer: *Lexer) void {
        assert(lexer.foreign_depth <= foreign_depth_max);
        assert(lexer.tag_is_close);

        if (lexer.foreign_depth == 0) return;
        if (lexer.tag_name.is_empty()) return;

        const tag = lexer.name_bytes(lexer.tag_name);
        const foreign_top = lexer.namespace_current().is_foreign();
        var index = lexer.foreign_depth;

        for (0..lexer.foreign_depth) |_| {
            index -= 1;

            const frame = lexer.foreign_frames[index];
            if (frame.namespace.is_foreign() != foreign_top) return;

            if (elements.equals(lexer.name_bytes(frame.name), tag)) {
                lexer.foreign_depth = index;

                return;
            }
        }
    }

    fn foreign_pop_to_html(lexer: *Lexer) void {
        assert(lexer.foreign_depth <= foreign_depth_max);
        assert(lexer.namespace_current().is_foreign_content());

        for (0..foreign_depth_max) |_| {
            if (lexer.foreign_depth == 0) break;

            const top_ns = lexer.foreign_frames[lexer.foreign_depth - 1].namespace;
            if (!top_ns.is_foreign_content()) break;

            lexer.foreign_depth -= 1;
        }
    }

    fn byte_after(lexer: *const Lexer, position: u32) ?u8 {
        assert(lexer.length == lexer.source.len);
        assert(position < std.math.maxInt(u32));

        const target = std.math.add(u32, position, 1) catch |err| switch (err) {
            error.Overflow => return null,
        };

        return lexer.byte_at(target);
    }

    fn byte_at(lexer: *const Lexer, position: u32) ?u8 {
        assert(lexer.position <= lexer.length);
        assert(lexer.length == lexer.source.len);

        if (position >= lexer.source.len) return null;
        return lexer.source[position];
    }

    fn matches_at(lexer: *const Lexer, position: u32, needle: []const u8) bool {
        assert(lexer.length == lexer.source.len);
        assert(needle.len > 0);
        assert(position < std.math.maxInt(u32));

        const start: usize = position;
        if (start + needle.len > lexer.source.len) return false;
        return std.mem.eql(u8, lexer.source[start..][0..needle.len], needle);
    }

    fn python_space_at(lexer: *const Lexer, position: u32) u32 {
        assert(lexer.dialect == .django);
        assert(position <= lexer.length);

        return bits.space_prefix_length(lexer.source[position..]);
    }

    fn tag_content(lexer: *const Lexer, range: Range) []const u8 {
        assert(range.start + 4 <= range.stop);
        assert(lexer.matches_at(range.start, "{%"));
        assert(lexer.matches_at(range.stop - 2, "%}"));

        return bits.trim_space(lexer.source[range.start + 2 .. range.stop - 2]);
    }

    fn name_bytes(lexer: *const Lexer, name: Name) []const u8 {
        assert(name.start <= lexer.length);
        assert(name.stop <= lexer.length);

        if (name.is_empty()) return "";
        return lexer.source[name.start..name.stop];
    }

    fn is_interior_boundary(lexer: *const Lexer, position: u32, closer: []const u8) bool {
        assert(lexer.position <= lexer.length);
        assert(position <= lexer.length);
        assert(closer.len == 2);

        const byte = lexer.byte_at(position) orelse return true;
        if (scan.is_ascii_whitespace(byte)) return true;

        if (lexer.dialect == .django) {
            if (lexer.python_space_at(position) > 0) return true;
        }

        if (byte == '"') return true;
        if (byte == '\'') return true;
        if (interior_punctuation(byte) != null) return true;
        return lexer.matches_at(position, closer);
    }

    fn is_name_byte(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(position < lexer.length);

        const byte = lexer.byte_at(position) orelse return false;
        if (scan.is_ascii_whitespace(byte)) return false;

        return switch (byte) {
            '/', '>' => false,
            else => !lexer.is_template_open(position),
        };
    }

    fn is_name_start(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(lexer.length == lexer.source.len);

        const byte = lexer.byte_at(position) orelse return false;
        return std.ascii.isAlphabetic(byte);
    }

    fn is_number_byte(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(position < lexer.length);

        const byte = lexer.byte_at(position) orelse return false;
        if (std.ascii.isDigit(byte)) return true;
        if (byte != '.') return false;

        const next = lexer.byte_after(position) orelse return false;
        return std.ascii.isDigit(next);
    }

    fn is_number_text(lexer: *const Lexer, start: u32) bool {
        assert(start < lexer.position);
        assert(lexer.position <= lexer.length);

        return arguments_module.number_valid(lexer.source[start..lexer.position], &.{});
    }

    fn is_raw_text_end(lexer: *const Lexer, position: u32, kind: RawKind) bool {
        assert(lexer.mode == .raw_text);
        assert(position < lexer.length);

        if (kind != .script) assert(lexer.script_escape == .none);

        if (kind == .plaintext) return false;
        if (lexer.script_escape == .double) return false;
        return lexer.is_end_tag_at(position, kind.element_name());
    }

    fn is_end_tag_at(lexer: *const Lexer, position: u32, name: []const u8) bool {
        assert(name.len > 0);
        assert(position < lexer.length);

        if (!lexer.matches_at(position, "</")) return false;
        return lexer.is_name_delimited_at(position +| 2, name);
    }

    fn is_name_delimited_at(lexer: *const Lexer, position: u32, name: []const u8) bool {
        assert(name.len > 0);
        assert(lexer.length == lexer.source.len);
        assert(position < std.math.maxInt(u32));

        const start: usize = position;
        const end = start + name.len;
        if (end >= lexer.source.len) return false;
        if (!std.ascii.eqlIgnoreCase(lexer.source[start..end], name)) return false;

        return switch (lexer.source[end]) {
            '\t', '\n', 0x0c, '\r', ' ', '/', '>' => true,
            else => false,
        };
    }

    fn is_tag_run_boundary(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(position <= lexer.length);

        const byte = lexer.byte_at(position) orelse return true;
        if (scan.is_ascii_whitespace(byte)) return true;
        if (byte == '>') return true;

        if (byte == '/') {
            if (lexer.byte_after(position) == '>') return true;
        }

        return lexer.is_template_open(position);
    }

    fn is_template_open(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(lexer.length == lexer.source.len);

        if (lexer.template_closer(position) == null) return false;

        if (lexer.verbatim_stop) |stop| {
            if (position < stop) return false;
        }

        if (lexer.dialect == .html) return true;
        return lexer.construct_stop(position) != null;
    }

    fn construct_stop(lexer: *const Lexer, position: u32) ?u32 {
        assert(lexer.dialect == .django);
        assert(position < lexer.length);

        const closer = lexer.template_closer(position) orelse return null;
        const start = position + 2;
        const stop = lexer.line_stop(start);
        const found = std.mem.find(u8, lexer.source[start..stop], closer) orelse return null;

        assert(found + 2 <= stop - start);

        return start + @as(u32, @intCast(found)) + 2;
    }

    fn line_stop(lexer: *const Lexer, start: u32) u32 {
        assert(lexer.dialect == .django);
        assert(start <= lexer.length);

        const found = std.mem.findScalarPos(u8, lexer.source, start, '\n');
        const stop = found orelse lexer.source.len;

        assert(stop >= start);

        return @intCast(stop);
    }

    fn template_closer(lexer: *const Lexer, position: u32) ?[]const u8 {
        assert(lexer.length == lexer.source.len);

        if (lexer.byte_at(position) != '{') return null;

        const next = lexer.byte_after(position) orelse return null;

        return switch (next) {
            '{' => "}}",
            '%' => "%}",
            '#' => "#}",
            else => null,
        };
    }

    fn is_verbatim_end(lexer: *const Lexer, position: u32, end_name: []const u8) bool {
        assert(end_name.len > 0);
        assert(position < lexer.length);
        assert(lexer.dialect == .html);

        if (!lexer.matches_at(position, "{%")) return false;

        const start: usize = @as(usize, position) + 2;
        const stop = @min(start + verbatim_scan_bytes_max, lexer.source.len);
        if (start > stop) return false;

        const window = lexer.source[start..stop];
        const close = std.mem.find(u8, window, "%}") orelse return false;

        assert(close <= window.len);

        return std.mem.eql(u8, trim_ascii(window[0..close]), end_name);
    }

    fn continues_attribute_name(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(position < lexer.length);

        if (lexer.byte_at(position) == '/') return false;
        if (lexer.byte_at(position) == '=') return false;
        return !lexer.is_tag_run_boundary(position);
    }

    fn continues_comment_text(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(position < lexer.length);

        if (lexer.byte_at(position) == '-') return false;
        return !lexer.is_template_open(position);
    }

    fn continues_declaration(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(position < lexer.length);

        if (lexer.byte_at(position) == '>') return false;
        if (lexer.dialect == .html) return true;
        return !lexer.is_template_open(position);
    }

    fn continues_tag_run(lexer: *const Lexer, position: u32) bool {
        assert(lexer.dialect == .django);
        assert(position < lexer.length);

        const byte = lexer.byte_at(position) orelse return false;

        return switch (byte) {
            '/', '=' => false,
            else => !lexer.is_tag_run_boundary(position),
        };
    }

    fn continues_value_run(lexer: *const Lexer, position: u32) bool {
        assert(lexer.dialect == .django);
        assert(position < lexer.length);

        const byte = lexer.byte_at(position) orelse return false;
        if (scan.is_ascii_whitespace(byte)) return false;

        return switch (byte) {
            '>' => false,
            else => !lexer.is_template_open(position),
        };
    }

    fn continues_template_comment(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(position < lexer.length);

        return !lexer.matches_at(position, "#}");
    }

    fn continues_text(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(position < lexer.length);

        if (lexer.byte_at(position) == '<') return false;
        return !lexer.is_template_open(position);
    }

    fn continues_unquoted_value(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(position < lexer.length);

        return !lexer.is_tag_run_boundary(position);
    }

    fn continues_whitespace(lexer: *const Lexer, position: u32) bool {
        assert(lexer.position <= lexer.length);
        assert(position < lexer.length);

        const byte = lexer.byte_at(position) orelse return false;
        return scan.is_ascii_whitespace(byte);
    }
};

const Mode = union(enum) {
    attribute_value: u8,
    cdata,
    declaration,
    html_comment,
    raw_text: RawKind,
    tag,
    text,
};

const RawKind = enum {
    iframe,
    noembed,
    noframes,
    plaintext,
    script,
    style,
    textarea,
    title,
    xmp,

    fn element_name(kind: RawKind) []const u8 {
        const held: []const u8 = @tagName(kind);

        assert(held.len > 0);
        assert(of_element_name(held) == kind);

        return held;
    }

    fn of_element_name(name: []const u8) ?RawKind {
        assert(name.len <= std.math.maxInt(u32));

        for (std.enums.values(RawKind)) |kind| {
            if (std.ascii.eqlIgnoreCase(name, @tagName(kind))) return kind;
        }

        return null;
    }

    fn text_kind(kind: RawKind) Kind {
        const held: Kind = switch (kind) {
            .script => .script_text,
            .style => .style_text,
            .iframe, .noembed, .noframes, .plaintext, .textarea, .title, .xmp => .text,
        };

        assert(held.is_token());
        assert(held == .text or held.category() == .other);

        return held;
    }
};

const RawOpening = struct {
    arguments: []const u8,
    pair: RawTextTag,
};

const ScriptEscape = enum {
    none,
    escaped,
    double,
};

const Name = struct {
    start: u32,
    stop: u32,

    const empty: Name = .{ .start = 0, .stop = 0 };

    fn is_empty(name: Name) bool {
        return name.stop <= name.start;
    }
};

const branch_state_max: u32 = 32;
const foreign_depth_max: u32 = 32;
const verbatim_scan_bytes_max: u32 = 1_024;

const raw_text_tags_test = [_]RawTextTag{
    .{ .body = .text, .end = "endcomment", .name = "comment", .stage = .parser },
    .{ .body = .text, .end = "endverbatim", .name = "verbatim", .stage = .lexer },
};

pub fn lex(source: []const u8, tokens: *Tokens) error{Truncated}!void {
    assert(tokens.capacity() > 0);
    assert(source.len <= std.math.maxInt(u32));

    return lex_with(source, tokens, &.{});
}

pub fn lex_with(
    source: []const u8,
    tokens: *Tokens,
    raw_text_tags: []const RawTextTag,
) error{Truncated}!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(raw_text_tags.len <= std.math.maxInt(u32));

    return lex_dialect(source, tokens, raw_text_tags, .html);
}

pub fn lex_dialect(
    source: []const u8,
    tokens: *Tokens,
    raw_text_tags: []const RawTextTag,
    dialect: Dialect,
) error{Truncated}!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(raw_text_tags.len <= std.math.maxInt(u32));

    tokens.clear();

    var lexer: Lexer = .init(source, tokens, raw_text_tags, dialect);

    try lexer.run();

    assert(tokens.end_previous == source.len);
    assert(lexer.dialect == dialect);
}

fn interior_punctuation(byte: u8) ?Kind {
    return switch (byte) {
        '|' => .pipe,
        ':' => .colon,
        ',' => .comma,
        '.' => .dot,
        '=' => .equals,
        else => null,
    };
}

fn raw_arguments_open(stage: RawTextTag.Stage, arguments: []const u8) bool {
    if (arguments.len == 0) return true;

    return switch (stage) {
        .lexer => arguments[0] == ' ',
        .parser => bits.space_prefix_length(arguments) > 0,
    };
}

fn raw_opening_ends(opening: RawOpening, content: []const u8) bool {
    assert(opening.pair.end.len > 0);
    assert(raw_arguments_open(opening.pair.stage, opening.arguments));

    if (!std.mem.startsWith(u8, content, opening.pair.end)) return false;

    const rest = content[opening.pair.end.len..];

    return switch (opening.pair.stage) {
        .lexer => std.mem.eql(u8, rest, opening.arguments),
        .parser => rest.len == 0,
    };
}

pub fn raw_body_opened(raw_text_tags: []const RawTextTag, construct: []const u8) ?RawTextTag.Body {
    if (construct.len < 4) return null;
    if (!std.mem.startsWith(u8, construct, "{%")) return null;
    if (!std.mem.endsWith(u8, construct, "%}")) return null;
    assert(raw_text_tags.len <= std.math.maxInt(u32));

    const content = bits.trim_space(construct[2 .. construct.len - 2]);
    const opening = raw_opening_of(raw_text_tags, content, .{ .stage = null }) orelse return null;

    assert(opening.pair.end.len > 0);
    assert(content.len >= opening.pair.name.len);

    return opening.pair.body;
}

fn raw_opening_of(
    pairs: []const RawTextTag,
    content: []const u8,
    options: RawOpeningOptions,
) ?RawOpening {
    assert(pairs.len <= std.math.maxInt(u32));
    assert(content.len <= std.math.maxInt(u32));
    if (options.stage) |wanted| assert(wanted == .lexer);

    for (pairs) |pair| {
        assert(pair.name.len > 0);
        assert(pair.end.len > 0);

        if (options.stage) |wanted| {
            if (pair.stage != wanted) continue;
        }

        if (!std.mem.startsWith(u8, content, pair.name)) continue;

        const arguments = content[pair.name.len..];

        if (raw_arguments_open(pair.stage, arguments)) {
            return .{ .arguments = arguments, .pair = pair };
        }
    }

    return null;
}

fn trim_ascii(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    var start: usize = 0;
    var stop: usize = text.len;

    while (start < stop) {
        if (!scan.is_ascii_whitespace(text[start])) break;

        start += 1;
    }

    while (stop > start) {
        if (!scan.is_ascii_whitespace(text[stop - 1])) break;

        stop -= 1;
    }

    assert(start <= stop);
    assert(stop <= text.len);

    return text[start..stop];
}

fn kinds_lexed(
    gpa: std.mem.Allocator,
    source: []const u8,
    raw_text_tags: []const RawTextTag,
) !std.ArrayList(Kind) {
    assert(source.len <= std.math.maxInt(u32));
    assert(raw_text_tags.len <= std.math.maxInt(u32));

    var tokens: Tokens = try .init(gpa, 1 << 8);
    defer tokens.deinit(gpa);

    try lex_with(source, &tokens, raw_text_tags);

    var found: std.ArrayList(Kind) = .empty;
    errdefer found.deinit(gpa);

    for (tokens.slice()) |held| try found.append(gpa, held.kind);

    assert(found.items.len == tokens.count());

    return found;
}

fn kinds_count(kinds: []const Kind, wanted: Kind) u32 {
    assert(kinds.len <= std.math.maxInt(u32));
    assert(wanted.is_token());

    var held: u32 = 0;

    for (kinds) |kind| {
        if (kind == wanted) held += 1;
    }

    assert(held <= kinds.len);

    return held;
}

test "a named raw text tag swallows its body" {
    const gpa = std.testing.allocator;
    const source = "{% verbatim %}{{ a }}{% endverbatim %}";
    var found = try kinds_lexed(gpa, source, &raw_text_tags_test);
    defer found.deinit(gpa);

    try std.testing.expect(kinds_count(found.items, .verbatim_text) > 0);
    try std.testing.expect(kinds_count(found.items, .variable_open) == 0);
}

test "a body without a named pair lexes as template text" {
    const gpa = std.testing.allocator;
    const source = "{% verbatim %}{{ a }}{% endverbatim %}";
    var found = try kinds_lexed(gpa, source, &.{});
    defer found.deinit(gpa);

    try std.testing.expect(kinds_count(found.items, .verbatim_text) == 0);
    try std.testing.expect(kinds_count(found.items, .variable_open) > 0);
}

test "a raw body opens exactly where the Django lexer opens one" {
    const gpa = std.testing.allocator;

    const pairs = [_]RawTextTag{
        .{ .body = .text, .end = "endcomment", .name = "comment", .stage = .parser },
        .{ .body = .markup, .end = "endverbatim", .name = "verbatim", .stage = .lexer },
    };

    const cases = [_]struct { ?RawTextTag.Body, []const u8 }{
        .{ .markup, "{% verbatim %}" },
        .{ .markup, "{% verbatim x %}" },
        .{ .markup, "{%verbatim%}" },
        .{ .markup, "{% verbatim  x %}" },
        .{ null, "{% verbatim\tx %}" },
        .{ null, "{% verbatimx %}" },
        .{ null, "{% endverbatim %}" },
        .{ .text, "{% comment %}" },
        .{ .text, "{% comment \"n\" %}" },
        .{ .text, "{%\u{a0}comment\u{a0}%}" },
        .{ .text, "{% comment\tn %}" },
        .{ null, "{% commentary %}" },
        .{ null, "{% if a %}" },
        .{ null, "{{ a }}" },
        .{ null, "{%%}" },
    };

    for (cases) |case| {
        var tokens: Tokens = try .init(gpa, 1 << 6);
        defer tokens.deinit(gpa);

        var buffer: [64]u8 = undefined;
        const source = try std.mem.print(&buffer, "{s}{{{{ b }}}}", .{case[1]});

        try lex_dialect(source, &tokens, &pairs, .django);

        var variables: u32 = 0;

        for (tokens.slice()) |held| {
            if (held.kind == .variable_open) variables += 1;
        }

        const opened = raw_body_opened(&pairs, case[1]);
        const constructs: u32 = if (std.mem.startsWith(u8, case[1], "{{")) 2 else 1;

        try std.testing.expectEqual(case[0], opened);
        try std.testing.expectEqual(if (opened == null) constructs else constructs - 1, variables);
    }
}

test "each pair closes on its own end name" {
    const gpa = std.testing.allocator;

    const pairs = [_]RawTextTag{
        .{ .body = .text, .end = "endraw", .name = "raw", .stage = .lexer },
        .{ .body = .text, .end = "endverbatim", .name = "verbatim", .stage = .lexer },
    };

    var found = try kinds_lexed(gpa, "{% raw %}{% endverbatim %}{% endraw %}", &pairs);
    defer found.deinit(gpa);

    try std.testing.expectEqual(1, kinds_count(found.items, .verbatim_text));
    try std.testing.expectEqual(2, kinds_count(found.items, .tag_open));
}

test "a solidus inside a tag is a token of its own" {
    const gpa = std.testing.allocator;
    var found = try kinds_lexed(gpa, "<a/b c//d/>", &.{});
    defer found.deinit(gpa);

    const wanted = [_]Kind{
        .angle_open,
        .element_name,
        .slash,
        .attribute_name,
        .whitespace,
        .attribute_name,
        .slash,
        .slash,
        .attribute_name,
        .slash_angle_close,
    };

    try std.testing.expectEqualSlices(Kind, &wanted, found.items);
}

test "an unquoted value keeps its solidus" {
    const gpa = std.testing.allocator;
    var found = try kinds_lexed(gpa, "<a href=/x/y>", &.{});
    defer found.deinit(gpa);

    const wanted = [_]Kind{
        .angle_open,
        .element_name,
        .whitespace,
        .attribute_name,
        .equals,
        .attribute_text,
        .angle_close,
    };

    try std.testing.expectEqualSlices(Kind, &wanted, found.items);
}

test "a raw text element holds no markup" {
    const gpa = std.testing.allocator;

    const sources = [_][]const u8{
        "<title>a <b>c</b></title><p>",
        "<textarea><div></textarea><p>",
        "<xmp><!-- a --></xmp><p>",
        "<IFRAME><i></iframe><p>",
    };

    for (sources) |source| {
        var found = try kinds_lexed(gpa, source, &.{});
        defer found.deinit(gpa);

        try std.testing.expectEqual(3, kinds_count(found.items, .element_name));
        try std.testing.expectEqual(1, kinds_count(found.items, .angle_open_slash));
        try std.testing.expectEqual(0, kinds_count(found.items, .html_comment_open));
    }
}

test "a plaintext element runs to the end of the source" {
    const gpa = std.testing.allocator;
    var found = try kinds_lexed(gpa, "<plaintext><p>a</plaintext>b", &.{});
    defer found.deinit(gpa);

    try std.testing.expectEqual(1, kinds_count(found.items, .element_name));
    try std.testing.expectEqual(0, kinds_count(found.items, .angle_open_slash));
    try std.testing.expectEqual(Kind.text, found.items[found.items.len - 1]);
}

test "an escape inside a template string stops at the line end" {
    const gpa = std.testing.allocator;
    var spaced = try kinds_lexed(gpa, "{{ 'a\\\t\nb' }}", &.{});
    defer spaced.deinit(gpa);

    var trimmed = try kinds_lexed(gpa, "{{ 'a\\\nb' }}", &.{});
    defer trimmed.deinit(gpa);

    const wanted = [_]Kind{
        .variable_open,
        .whitespace,
        .string,
        .whitespace,
        .identifier,
        .string,
        .variable_close,
    };

    try std.testing.expectEqualSlices(Kind, &wanted, spaced.items);
    try std.testing.expectEqualSlices(Kind, &wanted, trimmed.items);
}

test "an equals sign separates a value only after a name" {
    const gpa = std.testing.allocator;
    var found = try kinds_lexed(gpa, "<a =\"v\" =x b = = c>", &.{});
    defer found.deinit(gpa);

    const wanted = [_]Kind{
        .angle_open,
        .element_name,
        .whitespace,
        .attribute_name,
        .whitespace,
        .equals,
        .attribute_text,
        .whitespace,
        .attribute_name,
        .whitespace,
        .equals,
        .whitespace,
        .attribute_text,
        .whitespace,
        .attribute_name,
        .angle_close,
    };

    try std.testing.expectEqualSlices(Kind, &wanted, found.items);
}

test "an unquoted value runs through its equals signs" {
    const gpa = std.testing.allocator;
    var found = try kinds_lexed(gpa, "<a href=x?a=b&c=d id='e'=f>", &.{});
    defer found.deinit(gpa);

    const wanted = [_]Kind{
        .angle_open,
        .element_name,
        .whitespace,
        .attribute_name,
        .equals,
        .attribute_text,
        .whitespace,
        .attribute_name,
        .equals,
        .quote,
        .attribute_text,
        .quote,
        .attribute_name,
        .angle_close,
    };

    try std.testing.expectEqualSlices(Kind, &wanted, found.items);
}

fn kinds_lexed_django(gpa: std.mem.Allocator, source: []const u8) !std.ArrayList(Kind) {
    assert(source.len <= std.math.maxInt(u32));

    var tokens: Tokens = try .init(gpa, 1 << 8);
    defer tokens.deinit(gpa);

    try lex_dialect(source, &tokens, &raw_text_tags_test, .django);

    var found: std.ArrayList(Kind) = .empty;
    errdefer found.deinit(gpa);

    for (tokens.slice()) |held| try found.append(gpa, held.kind);

    assert(found.items.len == tokens.count());
    assert(tokens.end_previous == source.len);

    return found;
}

test "front matter at the start of the file is one comment" {
    const gpa = std.testing.allocator;
    const comment = [_]Kind{ .comment_open, .comment_text, .comment_close };

    const cases = [_]struct { kinds: []const Kind, source: []const u8 }{
        .{ .kinds = &comment, .source = "---\n---" },
        .{ .kinds = &comment, .source = "+++\na = \"<b>\"\n+++" },
        .{ .kinds = &(comment ++ .{.text}), .source = "---\na: 1\n---\nb" },
        .{
            .kinds = &(.{.whitespace} ++ comment ++ .{.text}),
            .source = "\u{feff}---\na: 1\n---\nb",
        },
        .{ .kinds = &.{.text}, .source = "---\na: 1\nb" },
        .{ .kinds = &.{.text}, .source = "\n---\na: 1\n---\nb" },
    };

    for (cases) |case| {
        var found = try kinds_lexed_django(gpa, case.source);
        defer found.deinit(gpa);

        try std.testing.expectEqualSlices(Kind, case.kinds, found.items);
    }

    var templated = try kinds_lexed_django(gpa, "---\na: {# b #}\n---\nc");
    defer templated.deinit(gpa);

    try std.testing.expectEqualSlices(
        Kind,
        &(.{.text} ++ comment ++ .{.text}),
        templated.items,
    );
}

test "the Django dialect ends an attribute name at a solidus the way HTML does" {
    const gpa = std.testing.allocator;
    var found = try kinds_lexed_django(gpa, "<a/b c//d/>");
    defer found.deinit(gpa);

    const wanted = [_]Kind{
        .angle_open,
        .element_name,
        .slash,
        .attribute_name,
        .whitespace,
        .attribute_name,
        .slash,
        .slash,
        .attribute_name,
        .slash_angle_close,
    };

    try std.testing.expectEqualSlices(Kind, &wanted, found.items);
}

test "the Django dialect keeps quotes and leading equals in attribute names like HTML" {
    const gpa = std.testing.allocator;
    var found = try kinds_lexed_django(gpa, "<a href=x?a=b id='e'=f \"g\">");
    defer found.deinit(gpa);

    const wanted = [_]Kind{
        .angle_open,
        .element_name,
        .whitespace,
        .attribute_name,
        .equals,
        .attribute_text,
        .whitespace,
        .attribute_name,
        .equals,
        .quote,
        .attribute_text,
        .quote,
        .attribute_name,
        .whitespace,
        .attribute_name,
        .angle_close,
    };

    try std.testing.expectEqualSlices(Kind, &wanted, found.items);
}

fn raw_content_lexed(
    gpa: std.mem.Allocator,
    source: []const u8,
    dialect: Dialect,
) ![]const u8 {
    assert(source.len <= std.math.maxInt(u32));

    var tokens: Tokens = try .init(gpa, 1 << 8);
    defer tokens.deinit(gpa);

    try lex_dialect(source, &tokens, &.{}, dialect);

    var start: ?u32 = null;

    for (tokens.slice()) |held| {
        const opened = start orelse {
            if (held.kind == .angle_close) start = held.end();

            continue;
        };

        if (held.kind == .angle_open_slash) return source[opened..held.offset];
    }

    const opened = start orelse return error.TestUnexpectedResult;
    return source[opened..];
}

test "a raw text element ends where the HTML tokenizer of parse5 ends it" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { []const u8, []const u8 }{
        .{ "<title>a <b>c</b></title><p>", "a <b>c</b>" },
        .{ "<textarea><div></textarea><p>", "<div>" },
        .{ "<xmp><!-- a --></xmp><p>", "<!-- a -->" },
        .{ "<IFRAME><i></iframe><p>", "<i>" },
        .{ "<noembed><b></noembed><p>", "<b>" },
        .{ "<noframes><b></noframes><p>", "<b>" },
        .{ "<plaintext><p>a</p></plaintext><b>", "<p>a</p></plaintext><b>" },
        .{ "<script>a</scripts>b</script><p>c</p>", "a</scripts>b" },
        .{ "<textarea>a</textareax>b</textarea><p>c</p>", "a</textareax>b" },
        .{ "<title>a</title/><p>c</p>", "a" },
        .{ "<SCRIPT>a</Script >b", "a" },
        .{ "<script>a</script", "a</script" },
        .{ "<style><!-- </style> --></style><p>", "<!-- " },
        .{ "<textarea><!-- </textarea> --></textarea><p>", "<!-- " },
        .{ "<script><!-- <script> </script> --></script><p>c</p>", "<!-- <script> </script> -->" },
        .{ "<script><!-- <script> </script> </script><p>c</p>", "<!-- <script> </script> " },
        .{ "<script><!--> </script><p>c</p>", "<!--> " },
        .{ "<script><!-- --> </script><p>c</p>", "<!-- --> " },
        .{ "<script><!-- <scriptx> </script><p>c</p>", "<!-- <scriptx> " },
        .{
            "<script><!-- <script/> </script --> </script><p>c</p>",
            "<!-- <script/> </script --> ",
        },
        .{ "<script><!--<script>--></script><p>", "<!--<script>-->" },
        .{ "<script><!-- <SCRIPT\n></script> --></script><p>", "<!-- <SCRIPT\n></script> -->" },
        .{ "<script><!-- <script</script><p>", "<!-- <script" },
        .{ "<script><!---></script><p>", "<!--->" },
        .{ "<script><!-- -></script><p>", "<!-- ->" },
        .{ "<script><!- -></script><p>", "<!- ->" },
    };

    for (cases) |case| {
        for ([_]Dialect{ .html, .django }) |dialect| {
            const content = try raw_content_lexed(gpa, case[0], dialect);

            try std.testing.expectEqualStrings(case[1], content);
        }
    }
}

test "the Django dialect ends a string at the closer as Django does" {
    const gpa = std.testing.allocator;
    var found = try kinds_lexed_django(gpa, "{{ 'a }} b\nc");
    defer found.deinit(gpa);

    var escaped = try kinds_lexed_django(gpa, "{{ 'a\\}} b' }}");
    defer escaped.deinit(gpa);

    var split = try kinds_lexed_django(gpa, "{{ 'a\\\nb' }}");
    defer split.deinit(gpa);

    const wanted = [_]Kind{ .variable_open, .whitespace, .string, .variable_close, .text };

    try std.testing.expectEqualSlices(Kind, &wanted, found.items);
    try std.testing.expectEqualSlices(Kind, &wanted, escaped.items);
    try std.testing.expectEqualSlices(Kind, &.{.text}, split.items);
}

test "the Django dialect lexes a construct inside a declaration" {
    const gpa = std.testing.allocator;
    var split = try kinds_lexed_django(gpa, "<!x{% a %}y>z");
    defer split.deinit(gpa);

    var unclosed = try kinds_lexed_django(gpa, "<!x{% a\n%}y>z");
    defer unclosed.deinit(gpa);

    var html = try kinds_lexed(gpa, "<!x{% a %}y>z", &.{});
    defer html.deinit(gpa);

    const expected_split: []const Kind = &.{
        .doctype_text,
        .tag_open,
        .whitespace,
        .tag_name,
        .whitespace,
        .tag_close,
        .doctype_text,
        .text,
    };

    try std.testing.expectEqualSlices(Kind, expected_split, split.items);

    try std.testing.expectEqualSlices(Kind, &.{ .doctype_text, .text }, unclosed.items);
    try std.testing.expectEqualSlices(Kind, &.{ .doctype_text, .text }, html.items);
}

test "the Django dialect reads an opener that does not close on its line as text" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { source: []const u8, wanted: []const Kind }{
        .{ .source = "{% include 'a.html'\n    with x=1 %}", .wanted = &.{.text} },
        .{ .source = "{#\n    note\n#}", .wanted = &.{.text} },
        .{ .source = "{{ a\n}}", .wanted = &.{.text} },
        .{
            .source = "{{% block a %}",
            .wanted = &.{
                .text,
                .tag_open,
                .whitespace,
                .tag_name,
                .whitespace,
                .identifier,
                .whitespace,
                .tag_close,
            },
        },
        .{
            .source = "<p title=\"{% if a\n%}\">{{ b }}</p>",
            .wanted = &.{
                .angle_open,
                .element_name,
                .whitespace,
                .attribute_name,
                .equals,
                .quote,
                .attribute_text,
                .quote,
                .angle_close,
                .variable_open,
                .whitespace,
                .identifier,
                .whitespace,
                .variable_close,
                .angle_open_slash,
                .element_name,
                .angle_close,
            },
        },
        .{
            .source = "{% verbatim %}a{%\nendverbatim %}{% endverbatim %}",
            .wanted = &.{
                .tag_open,
                .whitespace,
                .tag_name,
                .whitespace,
                .tag_close,
                .verbatim_text,
                .tag_open,
                .whitespace,
                .tag_name,
                .whitespace,
                .tag_close,
            },
        },
    };

    for (cases) |case| {
        var found = try kinds_lexed_django(gpa, case.source);
        defer found.deinit(gpa);

        try std.testing.expectEqualSlices(Kind, case.wanted, found.items);
    }
}

const Construct = struct {
    kind: Kind,
    start: u32,
    stop: u32,
};

fn constructs_lexed_django(
    gpa: std.mem.Allocator,
    source: []const u8,
) !std.ArrayList(Construct) {
    assert(source.len <= std.math.maxInt(u32));

    var tokens: Tokens = try .init(gpa, 1 << 8);
    defer tokens.deinit(gpa);

    try lex_dialect(source, &tokens, &raw_text_tags_test, .django);

    var found: std.ArrayList(Construct) = .empty;
    errdefer found.deinit(gpa);

    var start: ?u32 = null;

    for (tokens.slice()) |held| {
        switch (held.kind) {
            .comment_open, .tag_open, .variable_open => start = held.offset,
            .comment_close, .tag_close, .variable_close => {
                const opened = start orelse unreachable;

                try found.append(gpa, .{ .kind = held.kind, .start = opened, .stop = held.end() });

                start = null;
            },
            .verbatim_text => try found.append(
                gpa,
                construct_raw(.{ .start = held.offset, .stop = held.end() }),
            ),
            else => {},
        }
    }

    assert(start == null);
    assert(found.items.len <= tokens.count());

    return found;
}

fn construct_raw(range: Range) Construct {
    assert(range.start < std.math.maxInt(u32));
    assert(range.stop < std.math.maxInt(u32));

    return .{ .kind = .verbatim_text, .start = range.start, .stop = range.stop };
}

fn construct_tag(range: Range) Construct {
    assert(range.start < std.math.maxInt(u32));
    assert(range.stop < std.math.maxInt(u32));

    return .{ .kind = .tag_close, .start = range.start, .stop = range.stop };
}

fn construct_variable(range: Range) Construct {
    assert(range.start < std.math.maxInt(u32));
    assert(range.stop < std.math.maxInt(u32));

    return .{ .kind = .variable_close, .start = range.start, .stop = range.stop };
}

test "the Django dialect finds the constructs and raw bodies that Django finds" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { source: []const u8, wanted: []const Construct }{
        .{
            .source = "a\r{{ b }}\r{{ c\r}}",
            .wanted = &.{
                construct_variable(.{ .start = 2, .stop = 9 }),
                construct_variable(.{ .start = 10, .stop = 17 }),
            },
        },
        .{
            .source = "{% verbatim x %}{% endverbatim %}{% endverbatim x %}",
            .wanted = &.{
                construct_tag(.{ .start = 0, .stop = 16 }),
                construct_raw(.{ .start = 16, .stop = 33 }),
                construct_tag(.{ .start = 33, .stop = 52 }),
            },
        },
        .{
            .source = "{% verbatim\tx %}{{ a }}{% endverbatim %}",
            .wanted = &.{
                construct_tag(.{ .start = 0, .stop = 16 }),
                construct_variable(.{ .start = 16, .stop = 23 }),
                construct_tag(.{ .start = 23, .stop = 40 }),
            },
        },
        .{
            .source = "{% comment %}{{ '{% endcomment %}' }}{% endcomment %}",
            .wanted = &.{
                construct_tag(.{ .start = 0, .stop = 13 }),
                construct_raw(.{ .start = 13, .stop = 37 }),
                construct_tag(.{ .start = 37, .stop = 53 }),
            },
        },
        .{
            .source = "{% comment %}{% verbatim %}{% endcomment %}" ++
                "{% endverbatim %}{% endcomment %}",
            .wanted = &.{
                construct_tag(.{ .start = 0, .stop = 13 }),
                construct_raw(.{ .start = 13, .stop = 60 }),
                construct_tag(.{ .start = 60, .stop = 76 }),
            },
        },
        .{
            .source = "{%\u{a0}comment\u{a0}%}x{%\u{a0}endcomment\u{a0}%}",
            .wanted = &.{
                construct_tag(.{ .start = 0, .stop = 15 }),
                construct_raw(.{ .start = 15, .stop = 16 }),
                construct_tag(.{ .start = 16, .stop = 34 }),
            },
        },
        .{
            .source = "{% comment \"note\" %}x{% endcomment %}",
            .wanted = &.{
                construct_tag(.{ .start = 0, .stop = 20 }),
                construct_raw(.{ .start = 20, .stop = 21 }),
                construct_tag(.{ .start = 21, .stop = 37 }),
            },
        },
        .{
            .source = "{% comment %}x{% endcomment y %}z{% endcomment %}",
            .wanted = &.{
                construct_tag(.{ .start = 0, .stop = 13 }),
                construct_raw(.{ .start = 13, .stop = 33 }),
                construct_tag(.{ .start = 33, .stop = 49 }),
            },
        },
        .{
            .source = "{% verbatim %}{%x{% endverbatim %}y{% endverbatim %}",
            .wanted = &.{
                construct_tag(.{ .start = 0, .stop = 14 }),
                construct_raw(.{ .start = 14, .stop = 35 }),
                construct_tag(.{ .start = 35, .stop = 52 }),
            },
        },
        .{
            .source = "{% verbatim  x %}a{% endverbatim x %}b{% endverbatim  x %}",
            .wanted = &.{
                construct_tag(.{ .start = 0, .stop = 17 }),
                construct_raw(.{ .start = 17, .stop = 38 }),
                construct_tag(.{ .start = 38, .stop = 58 }),
            },
        },
        .{
            .source = "{% commentary %}{{ a }}{% endcommentary %}",
            .wanted = &.{
                construct_tag(.{ .start = 0, .stop = 16 }),
                construct_variable(.{ .start = 16, .stop = 23 }),
                construct_tag(.{ .start = 23, .stop = 42 }),
            },
        },
    };

    for (cases) |case| {
        var found = try constructs_lexed_django(gpa, case.source);
        defer found.deinit(gpa);

        try std.testing.expectEqualSlices(Construct, case.wanted, found.items);
    }
}

test "the Django dialect names a tag by its first word as Django does" {
    const gpa = std.testing.allocator;

    const cases = [_]struct { source: []const u8, wanted: []const u8 }{
        .{ .source = "{% if\"x\" %}", .wanted = "if\"x\"" },
        .{ .source = "{%\u{a0}if\u{a0}x\u{a0}%}", .wanted = "if" },
        .{ .source = "{% 'a' if %}", .wanted = "'a'" },
        .{ .source = "{% load\u{3000}static %}", .wanted = "load" },
        .{ .source = "{%\x0bwith\x1ca=1 %}", .wanted = "with" },
        .{ .source = "{% url|x %}", .wanted = "url|x" },
    };

    for (cases) |case| {
        var tokens: Tokens = try .init(gpa, 1 << 8);
        defer tokens.deinit(gpa);

        try lex_dialect(case.source, &tokens, &raw_text_tags_test, .django);

        var names: u32 = 0;

        for (tokens.slice()) |held| {
            if (held.kind != .tag_name) continue;

            names += 1;

            try std.testing.expectEqualStrings(case.wanted, held.text(case.source));
        }

        try std.testing.expectEqual(1, names);
    }
}

test "foreign content keeps title and style markup and closes abrupt comments" {
    const gpa = std.testing.allocator;
    var tokens: Tokens = try .init(gpa, 1 << 8);
    defer tokens.deinit(gpa);

    const svg_title = "<svg><title>x<b></title></svg>";

    try lex_dialect(svg_title, &tokens, &raw_text_tags_test, .django);

    var found_b = false;

    for (tokens.slice()) |held| {
        if (held.kind == .element_name) {
            if (std.mem.eql(u8, held.text(svg_title), "b")) found_b = true;
        }
    }

    try std.testing.expect(found_b);

    const fo_title = "<svg><foreignObject><title><b></title></foreignObject></svg>";

    try lex_dialect(fo_title, &tokens, &raw_text_tags_test, .django);

    var fo_found_b = false;

    for (tokens.slice()) |held| {
        if (held.kind == .element_name) {
            if (std.mem.eql(u8, held.text(fo_title), "b")) fo_found_b = true;
        }
    }

    try std.testing.expect(!fo_found_b);

    const comments = [_]struct { closer: []const u8, source: []const u8 }{
        .{ .closer = ">", .source = "<!-->x" },
        .{ .closer = "->", .source = "<!--->x" },
        .{ .closer = "--!>", .source = "<!-- a --!>x" },
    };

    for (comments) |case| {
        try lex_dialect(case.source, &tokens, &raw_text_tags_test, .django);

        const slice = tokens.slice();
        const last = slice[slice.len - 1];

        try std.testing.expectEqual(Kind.text, last.kind);
        try std.testing.expectEqualStrings("x", last.text(case.source));

        const close = slice[slice.len - 2];

        try std.testing.expectEqual(Kind.html_comment_close, close.kind);
        try std.testing.expectEqualStrings(case.closer, close.text(case.source));
    }
}

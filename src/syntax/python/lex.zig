const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const Tokens = @import("../tokens.zig");
const encoding = @import("encoding.zig");
const escape = @import("escape.zig");
const identifier = @import("identifier.zig");
const primitives = @import("../lex.zig").primitives;
const recovery = @import("recovery.zig");
const scan = @import("../../text.zig").scan;
const unicode = @import("../../text.zig").unicode;
const unicode_versions = @import("unicode_versions.zig");
const Lexed = @import("../testing/lexed.zig").Lexed;
const expect_kind = @import("../testing/lexed.zig").expect_kind;

pub const MalformedReason = enum(u8) {
    diamond_not_equal = 1,
    f_string_nested_too_deeply,
    f_string_single_rbrace,
    identifier_keyword_constant,
    incompatible_string_prefix,
    inconsistent_indentation,
    indentation_too_deep,
    invalid_binary_digit,
    invalid_binary_literal,
    invalid_bytes_escape,
    invalid_character,
    invalid_decimal_literal,
    invalid_hexadecimal_literal,
    invalid_imaginary_literal,
    invalid_non_printable_character,
    invalid_octal_digit,
    invalid_octal_literal,
    invalid_string_escape,
    invalid_utf8,
    leading_zeros_in_decimal,
    mixed_bytes_and_string,
    mixed_template_and_string,
    non_ascii_bytes,
    too_many_nested_parentheses,
    unclosed_bracket,
    unexpected_character_after_continuation,
    unexpected_eof_after_continuation,
    unindent_mismatch,
    unmatched_bracket,
    unterminated_f_string,
    unterminated_string,
    unterminated_triple_f_string,
    unterminated_triple_string,
    check_debug_assigned,
    check_f_string_debug_nested,
    check_f_string_unparenthesized_generator,
    check_integer_digits_exceeded,
    check_keyword_constant,
    check_keyword_repeated,
    check_lazy_future_import,
    check_parameter_specification_bound,
    check_parameter_specification_constraints,
    check_target_assign_invalid,
    check_target_delete_invalid,
    check_type_parameters_empty,
    check_type_variable_tuple_bound,
    check_type_variable_tuple_constraints,
    check_unsupported_comprehension_unpacking,
    check_unsupported_except_star,
    check_unsupported_f_string_syntax,
    check_unsupported_lazy_import,
    check_unsupported_match_statement,
    check_unsupported_parenthesized_with_items,
    check_unsupported_pattern_unary_plus,
    check_unsupported_relaxed_decorator,
    check_unsupported_starred_annotation,
    check_unsupported_starred_subscript,
    check_unsupported_starred_unpacking,
    check_unsupported_template_string,
    check_unsupported_type_alias_statement,
    check_unsupported_type_parameter_defaults,
    check_unsupported_type_parameters,
    check_unsupported_unparenthesized_except_tuple,

    pub fn of_u8(code: u8) ?MalformedReason {
        const count = @typeInfo(MalformedReason).@"enum".field_names.len;

        if (code == 0) return null;
        if (code > count) return null;
        return @fromBackingInt(code);
    }

    pub fn is_lexical(reason: MalformedReason) bool {
        return @backingInt(reason) < @backingInt(MalformedReason.check_debug_assigned);
    }
};

const FluflState = enum(u8) {
    after_as,
    after_name,
    expect_future,
    expect_import,
    idle,
    import_list,
};

const Scanner = struct {
    source: []const u8,
    tokens: *Tokens,
    offset: u32,
    brackets: u32,
    depth: u32,
    alternates: [depth_max]u32,
    columns: [depth_max]u32,
    barry_as_flufl: bool,
    flufl_parens: bool,
    flufl_state: FluflState,
    line_start: bool,
    version: PythonVersion,

    fn run(scanner: *Scanner) error{Truncated}!void {
        assert(scanner.depth == 1);

        while (scanner.offset < scanner.source.len) {
            const before = scanner.offset;

            if (scanner.line_start) {
                assert(scanner.brackets == 0);

                switch (try scanner.indentation()) {
                    .blank => assert(scanner.offset > before),
                    .content => scanner.line_start = false,
                }

                continue;
            }

            try scanner.advance();

            assert(scanner.offset > before);
        }

        assert(scanner.offset == scanner.source.len);

        try scanner.dedent_all();
    }

    fn indentation(scanner: *Scanner) error{Truncated}!Indent {
        assert(scanner.line_start);
        assert(scanner.offset < scanner.source.len);

        const source = scanner.source;
        const start = scanner.offset;
        const line = scanner.measure();

        if (scanner.version == .py38) {
            if (line.continued) return scanner.indentation_continued_38(start, &line);
        }

        if (line.continued_error) |span| {
            try scanner.push_error_span(span);

            return .blank;
        }

        const at_end = scanner.offset == source.len;
        const at_comment = !at_end and source[scanner.offset] == '#';
        const at_break = !at_end and scan.line_break_width(source, scanner.offset) > 0;

        if (at_end) return .blank;

        if (at_comment) {
            try scanner.push_comment_line();

            return .blank;
        }

        if (at_break) {
            scanner.offset = line_skip(source, scanner.offset);

            return .blank;
        }

        if (scanner.version.at_least(.py39)) {
            if (source[scanner.offset] == '\\') return .content;
        }

        if (scanner.version == .py39) {
            if (line.continued) return .content;
        }

        const token_start = if (scanner.version.at_least(.py310)) line.line_begin else start;

        return scanner.levelled(
            .{ .indent_end = scanner.offset, .start = token_start },
            line.measured,
            line.continued,
        );
    }

    fn indentation_continued_38(
        scanner: *Scanner,
        start: u32,
        line: *const LineIndent,
    ) error{Truncated}!Indent {
        assert(scanner.version == .py38);
        assert(scanner.offset > start);
        assert(line.measured.alternate <= line.measured.column);

        _ = try scanner.levelled(
            .{ .indent_end = line.indent_end, .start = start },
            line.measured,
            false,
        );

        if (line.continued_error) |span| {
            try scanner.push_error_span(span);

            return .blank;
        }

        const source = scanner.source;
        const at_end = scanner.offset == source.len;
        const at_comment = !at_end and source[scanner.offset] == '#';
        const at_break = !at_end and scan.line_break_width(source, scanner.offset) > 0;
        const blank_tail = at_end or at_comment or at_break;
        if (!blank_tail) return .content;

        if (scanner.depth > 1) {
            if (scanner.tokens.end_previous <= start) {
                try scanner.misindented_at(.{ .indent_end = scanner.offset, .start = start });
            }
        }

        if (at_comment) {
            const end = line_end(source, scanner.offset);

            try scanner.tokens.push(source, .{
                .offset = scanner.offset,
                .length = end - scanner.offset,
                .kind = .comment,
                .code = Kind.comment.to_u16(),
            });

            scanner.offset = end;
        }

        const terminator = scan.line_break_width(source, scanner.offset);

        if (scanner.depth == 1) {
            try scanner.tokens.push(source, .{
                .offset = scanner.offset,
                .length = terminator,
                .kind = .newline,
                .code = Kind.newline.to_u16(),
            });
        }

        scanner.offset += terminator;

        return .blank;
    }

    fn push_comment_line(scanner: *Scanner) error{Truncated}!void {
        const source = scanner.source;

        assert(scanner.offset < source.len);
        assert(source[scanner.offset] == '#');

        const end = line_end(source, scanner.offset);

        try scanner.tokens.push(source, .{
            .offset = scanner.offset,
            .length = end - scanner.offset,
            .kind = .comment,
            .code = Kind.comment.to_u16(),
        });

        scanner.offset = line_skip(source, end);
    }

    fn measure(scanner: *Scanner) LineIndent {
        assert(scanner.line_start);
        assert(scanner.offset < scanner.source.len);

        const source = scanner.source;
        var measured: Measured = .{ .alternate = 0, .column = 0 };
        var continued_measured: Measured = .{ .alternate = 0, .column = 0 };
        var continued = false;
        var continued_error: ?Span = null;
        var continued_column: u32 = 0;
        var indent_end = scanner.offset;
        var line_begin = scanner.offset;

        while (scanner.offset < source.len) {
            switch (source[scanner.offset]) {
                ' ' => {
                    measured.column +|= 1;
                    measured.alternate +|= 1;
                },
                '\t' => {
                    measured.column +|= tab_columns - measured.column % tab_columns;
                    measured.alternate +|= 1;
                },
                form_feed => measured = .{ .alternate = 0, .column = 0 },
                '\\' => {
                    const joined = scan.line_break_width(source, scanner.offset + 1);
                    if (joined == 0) break;

                    if (!continued) {
                        continued = true;
                        continued_measured = measured;
                        indent_end = scanner.offset;
                    }

                    if (continued_column == 0) continued_column = measured.column;

                    if (scanner.continuation_eof(joined)) |span| {
                        continued_error = span;
                    } else if (scanner.version.at_least(.py310)) {
                        line_begin = scanner.offset;
                    } else {}

                    continue;
                },
                else => break,
            }

            scanner.offset += 1;
        }

        if (!continued) indent_end = scanner.offset;

        assert(scanner.offset <= source.len);

        return .{
            .continued = continued,
            .continued_error = continued_error,
            .indent_end = indent_end,
            .line_begin = line_begin,
            .measured = measure_result(scanner.version, continued, continued_column, &.{
                .continued_measured = continued_measured,
                .measured = measured,
            }),
        };
    }

    fn measure_result(
        version: PythonVersion,
        continued: bool,
        continued_column: u32,
        options: *const struct { continued_measured: Measured, measured: Measured },
    ) Measured {
        assert(options.continued_measured.alternate <= options.continued_measured.column);
        assert(options.measured.alternate <= options.measured.column);

        return switch (version) {
            .py38 => if (continued) options.continued_measured else options.measured,
            .py39 => options.measured,
            else => if (continued_column > 0)
                .{ .alternate = continued_column, .column = continued_column }
            else
                options.measured,
        };
    }

    fn continuation_eof(scanner: *Scanner, joined: u32) ?Span {
        assert(joined == 1 or joined == 2);
        assert(scanner.source[scanner.offset] == '\\');

        const start = scanner.offset;

        scanner.offset += 1 + joined;

        assert(scanner.offset <= scanner.source.len);

        if (scanner.offset < scanner.source.len) return null;

        if (joined == 2) {
            if (!scanner.version.at_least(.py312)) return null;
        }

        return .{ .offset = start, .length = scanner.offset - start };
    }

    fn continuation(scanner: *Scanner, joined: u32) error{Truncated}!bool {
        assert(joined == 1 or joined == 2);
        assert(scanner.source[scanner.offset] == '\\');

        const span = scanner.continuation_eof(joined) orelse return false;

        try scanner.push_error_span(span);

        return true;
    }

    fn push_error_span(scanner: *Scanner, span: Span) error{Truncated}!void {
        assert(span.length > 0);
        assert(span.end() <= scanner.source.len);

        try scanner.tokens.push(scanner.source, .{
            .offset = span.offset,
            .length = span.length,
            .kind = Kind.token_kind(.error_token),
            .code = Kind.error_token.to_u16(),
        });
    }

    fn levelled(
        scanner: *Scanner,
        bounds: struct { indent_end: u32, start: u32 },
        measured: Measured,
        continued: bool,
    ) error{Truncated}!Indent {
        assert(scanner.depth >= 1);
        assert(scanner.depth <= depth_max);
        assert(bounds.start <= bounds.indent_end);
        assert(bounds.indent_end <= scanner.offset);
        assert(measured.alternate <= measured.column);

        const column = measured.column;

        if (column > scanner.columns[scanner.depth - 1]) {
            return scanner.indent_open(
                .{ .indent_end = bounds.indent_end, .start = bounds.start },
                measured,
            );
        }

        while (scanner.depth > 1) {
            if (column >= scanner.columns[scanner.depth - 1]) break;

            scanner.depth -= 1;

            try scanner.tokens.push(scanner.source, .{
                .offset = bounds.start,
                .length = 0,
                .kind = .block_end,
                .code = Kind.dedent.to_u16(),
            });
        }

        const level = scanner.depth - 1;

        const expected: Measured = .{
            .alternate = scanner.alternates[level],
            .column = scanner.columns[level],
        };

        if (level > 0) {
            if (column > scanner.columns[level]) {
                scanner.columns[level] = column;

                const alternate = measured.alternate;

                scanner.alternates[level] = alternate;
            }
        }

        if (!std.meta.eql(measured, expected)) {
            const unindent_continued = continued and
                column != expected.column and
                scanner.version.at_least(.py310);

            if (unindent_continued) return scanner.misindented_continued(.{
                .indent_end = bounds.indent_end,
                .start = bounds.start,
            });

            try scanner.misindented_at(.{ .indent_end = bounds.indent_end, .start = bounds.start });
        }

        assert(scanner.columns[0] == 0);
        if (level > 0) assert(scanner.columns[level] == column);

        return .content;
    }

    fn indent_open(
        scanner: *Scanner,
        bounds: struct { indent_end: u32, start: u32 },
        measured: Measured,
    ) error{Truncated}!Indent {
        assert(scanner.depth >= 1);
        assert(scanner.depth <= depth_max);
        assert(bounds.start <= bounds.indent_end);
        assert(bounds.indent_end <= scanner.offset);
        assert(measured.column > scanner.columns[scanner.depth - 1]);

        if (scanner.depth == depth_max) {
            try scanner.misindented_at(.{ .indent_end = bounds.indent_end, .start = bounds.start });

            return .content;
        }

        const widened = measured.alternate > scanner.alternates[scanner.depth - 1];

        if (!widened) {
            try scanner.misindented_at(.{ .indent_end = bounds.indent_end, .start = bounds.start });

            return .content;
        }

        scanner.columns[scanner.depth] = measured.column;
        scanner.alternates[scanner.depth] = measured.alternate;
        scanner.depth += 1;

        try scanner.tokens.push(scanner.source, .{
            .offset = bounds.start,
            .length = 0,
            .kind = .block_start,
            .code = Kind.indent.to_u16(),
        });

        return .content;
    }

    fn misindented_at(
        scanner: *Scanner,
        bounds: struct { indent_end: u32, start: u32 },
    ) error{Truncated}!void {
        assert(bounds.start <= bounds.indent_end);
        assert(bounds.indent_end <= scanner.source.len);

        if (bounds.indent_end > bounds.start) {
            return scanner.push_error_span(.{
                .offset = bounds.start,
                .length = bounds.indent_end - bounds.start,
            });
        }

        assert(scanner.offset == bounds.start);
        assert(scanner.offset < scanner.source.len);

        const width: u32 = if (unicode.decode(scanner.source, bounds.start)) |scalar|
            scalar.width
        else
            1;

        try scanner.push_error_span(.{ .offset = bounds.start, .length = width });

        scanner.offset = bounds.start + width;
    }

    fn misindented_continued(
        scanner: *Scanner,
        bounds: struct { indent_end: u32, start: u32 },
    ) error{Truncated}!Indent {
        assert(bounds.start <= bounds.indent_end);
        assert(bounds.indent_end <= scanner.offset);

        const source = scanner.source;
        const end = line_end(source, scanner.offset);
        const break_width = scan.line_break_width(source, end);

        if (break_width > 0) {
            try scanner.push_error_span(.{ .offset = end, .length = break_width });

            scanner.offset = end + break_width;

            return .blank;
        }

        if (bounds.indent_end > bounds.start) {
            const first = indent_measured(source[bounds.start .. bounds.start + 1]);
            var matched = false;

            for (0..scanner.depth) |level| {
                if (scanner.columns[level] == first.column) matched = true;
            }

            if (!matched) {
                try scanner.push_error_span(.{ .offset = bounds.start, .length = 1 });

                return .content;
            }
        }

        assert(end > scanner.offset);

        const tail_start: u32 = if (unicode.decode_before(source, end)) |scalar|
            end - scalar.width
        else
            end - 1;

        try scanner.push_error_span(.{ .offset = tail_start, .length = end - tail_start });

        scanner.offset = end;

        return .blank;
    }

    fn advance(scanner: *Scanner) error{Truncated}!void {
        assert(scanner.offset < scanner.source.len);
        assert(!scanner.line_start);

        const source = scanner.source;
        const offset = scanner.offset;
        const byte = source[offset];
        const terminator = scan.line_break_width(source, offset);

        if (terminator > 0) {
            if (scanner.brackets == 0) {
                try scanner.tokens.push(source, .{
                    .offset = offset,
                    .length = terminator,
                    .kind = .newline,
                    .code = Kind.newline.to_u16(),
                });

                scanner.flufl_parens = false;
                scanner.flufl_state = .idle;
                scanner.line_start = true;
            }

            scanner.offset += terminator;

            return;
        }

        if (byte == '\\') {
            const joined = scan.line_break_width(source, offset + 1);

            if (joined > 0) {
                _ = try scanner.continuation(joined);

                return;
            }
        }

        switch (byte) {
            ' ', '\t', form_feed => {
                scanner.offset += 1;

                return;
            },
            else => {},
        }

        const token = token_at_with(source, offset, scanner.version, scanner.barry_as_flufl);

        assert(token.offset == offset);

        scanner.flufl_track(token);

        try scanner.emit_token(token);

        scanner.offset = token.end();
    }

    fn flufl_track(scanner: *Scanner, token: Token) void {
        assert(token.end() <= scanner.source.len);
        assert(scanner.offset == token.offset);

        if (scanner.barry_as_flufl) return;
        if (!scanner.version.at_least(.py315)) return;

        const kind = token.exact_kind(Kind) orelse return;
        if (kind == .comment) return;

        switch (scanner.flufl_state) {
            .idle => {
                if (kind == .from_keyword) {
                    scanner.flufl_parens = false;
                    scanner.flufl_state = .expect_future;
                }
            },
            .expect_future => {
                const future = kind == .identifier and
                    identifier.equal(token.text(scanner.source), "__future__");

                scanner.flufl_state = if (future) .expect_import else .idle;
            },
            .expect_import => {
                scanner.flufl_state = if (kind == .import_keyword) .import_list else .idle;
            },
            .import_list => scanner.flufl_step_list(kind, token),
            .after_name => switch (kind) {
                .comma => scanner.flufl_state = .import_list,
                .as_keyword => scanner.flufl_state = .after_as,
                else => {
                    scanner.flufl_parens = false;
                    scanner.flufl_state = .idle;
                },
            },
            .after_as => {
                if (kind == .identifier) {
                    scanner.flufl_state = .after_name;
                } else {
                    scanner.flufl_parens = false;
                    scanner.flufl_state = .idle;
                }
            },
        }
    }

    fn flufl_step_list(scanner: *Scanner, kind: Kind, token: Token) void {
        assert(scanner.flufl_state == .import_list);
        assert(token.end() <= scanner.source.len);

        if (kind == .paren_open) {
            if (!scanner.flufl_parens) {
                scanner.flufl_parens = true;

                return;
            }
        }

        if (kind == .identifier) {
            if (identifier.equal(token.text(scanner.source), "barry_as_FLUFL")) {
                scanner.barry_as_flufl = true;
                scanner.flufl_parens = false;
                scanner.flufl_state = .idle;

                return;
            }

            scanner.flufl_state = .after_name;

            return;
        }

        scanner.flufl_parens = false;
        scanner.flufl_state = .idle;
    }

    fn emit_token(scanner: *Scanner, token: Token) error{Truncated}!void {
        assert(token.offset == scanner.offset);
        assert(token.end() <= scanner.source.len);

        if (token.exact_kind(Kind) == .string_format) {
            return interpolate(
                scanner.source,
                token.span(),
                scanner.tokens,
                scanner.brackets,
                scanner.version,
                scanner.barry_as_flufl,
            );
        }

        var emitted = token;

        if (scanner.brackets_track(token.kind)) {
            emitted.kind = Kind.token_kind(.error_token);
            emitted.code = Kind.error_token.to_u16();
        }

        try scanner.tokens.push(scanner.source, emitted);
    }

    fn brackets_track(scanner: *Scanner, kind: Token.Kind) bool {
        assert(scanner.brackets <= scanner.offset);
        assert(kind != .newline);

        const punctuation = switch (kind) {
            .punctuation => |punctuation| punctuation,
            else => return false,
        };

        switch (punctuation) {
            .bracket_open, .paren_open => {
                scanner.brackets += 1;

                return scanner.brackets > bracket_limit(scanner.version);
            },
            .bracket_close, .paren_close => {
                scanner.brackets -|= 1;

                return false;
            },
            else => return false,
        }
    }

    fn dedent_all(scanner: *Scanner) error{Truncated}!void {
        assert(scanner.offset == scanner.source.len);
        assert(scanner.depth <= depth_max);

        while (scanner.depth > 1) {
            scanner.depth -= 1;

            try scanner.tokens.push(scanner.source, .{
                .offset = scanner.offset,
                .length = 0,
                .kind = .block_end,
                .code = Kind.dedent.to_u16(),
            });
        }

        assert(scanner.depth == 1);
    }
};

const Indent = enum {
    blank,
    content,
};

const LineIndent = struct {
    continued: bool,
    continued_error: ?Span,
    indent_end: u32,
    line_begin: u32,
    measured: Measured,
};

const Measured = struct {
    alternate: u32,
    column: u32,
};

const Pair = struct {
    first: u8,
    second: u8,
    kind: Kind,
};

const Scanned = struct {
    kind: Kind,
    end: u32,
};

const NumberRadix = enum {
    binary,
    octal,
};

const DecimalScan = struct {
    end: u32,
    fault: bool,
    nonzero: bool,
};

const OffsetRange = struct {
    end: u32,
    start: u32,
};

const PrefixRange = struct {
    offset: u32,
    quote: u32,
};

const QuoteDelimiter = struct {
    quote: u8,
    width: u32,
};

const FormatScan = struct {
    end: u32,
    interior: bool,
};

const Reach = struct {
    brackets: u32,
    escaped: bool,
    mode: Mode,
    named: bool,
    quote: u8,
    specification_broken: bool,
    width: u32,

    const empty: Reach = .{
        .brackets = 0,
        .escaped = false,
        .mode = .body,
        .named = false,
        .quote = '"',
        .specification_broken = false,
        .width = 1,
    };
};

const Extent = struct {
    depth: u32,
    offset: u32,
    single_rbrace: bool,
    source: []const u8,
    stack: [extent_depth_max]Reach,
    version: PythonVersion,

    fn close(extent: *Extent) void {
        assert(extent.depth > 0);
        assert(extent.depth <= extent_depth_max);

        extent.depth -= 1;
    }

    fn close_field(extent: *Extent) void {
        assert(extent.depth > 0);
        assert(extent.top().mode != .body);

        extent.close();

        if (extent.depth == 0) return;

        if (extent.top().mode == .specification) {
            if (extent.version.at_least(.py312)) extent.top().escaped = true;
        }
    }

    fn close_literal(extent: *Extent) void {
        assert(extent.depth > 0);

        for (0..extent_depth_max) |_| {
            const mode = extent.top().mode;

            extent.close();

            if (mode == .body) return;
        }

        unreachable;
    }

    fn open(extent: *Extent, reach: Reach) bool {
        assert(extent.depth <= extent_depth_max);
        assert(reach.width == 1 or reach.width == 3);

        if (extent.depth >= extent_depth_max) return false;

        extent.stack[extent.depth] = reach;
        extent.depth += 1;

        return true;
    }

    fn skip_conversion(extent: *Extent) void {
        assert(extent.depth > 0);
        assert(extent.offset <= extent.source.len);

        if (extent.offset >= extent.source.len) return;
        if (!is_identifier_start_at(extent.source, extent.offset, extent.version)) return;

        extent.offset = identifier_scan(extent.source, extent.offset, extent.version);
    }

    fn step_expression(extent: *Extent) ?u32 {
        const source = extent.source;
        const offset = extent.offset;
        const reach = extent.top();
        const byte = source[offset];

        assert(reach.mode == .expression);
        assert(reach.brackets <= offset);

        if (is_identifier_start_at(source, offset, extent.version)) return extent.step_word();

        switch (byte) {
            '#' => extent.offset = expression_comment_end(
                source,
                offset,
                .{ .quote = reach.quote, .width = reach.width },
                extent.version,
            ),
            '\\' => extent.offset = offset + 1 + scan.line_break_width(source, offset + 1),
            '"', '\'' => return extent.step_expression_quote(offset, reach.*),
            '0'...'9' => extent.offset = number_scanned(source, offset, extent.version).end,
            '(', '[', '{' => {
                reach.brackets += 1;
                extent.offset = offset + 1;
            },
            ')', ']' => {
                reach.brackets -|= 1;
                extent.offset = offset + 1;
            },
            '}' => {
                extent.offset = offset + 1;

                if (reach.brackets > 0) reach.brackets -= 1 else extent.close_field();
            },
            ':' => if (reach.brackets == 0) {
                reach.mode = .specification;
                extent.offset = offset + 1;
            } else {
                extent.offset = operator_scanned(source, offset, extent.version, false).end;
            },
            '!', '=' => extent.step_expression_delimiter(offset, byte, reach),
            ' ', '\t', '\n', '\r', form_feed => extent.offset = offset + 1,
            else => extent.offset = operator_scanned(source, offset, extent.version, false).end,
        }

        assert(extent.offset > offset);

        return null;
    }

    fn step_expression_quote(extent: *Extent, offset: u32, reach: Reach) ?u32 {
        assert(offset < extent.source.len);
        assert(is_quote(extent.source[offset]));
        assert(reach.mode == .expression);
        assert(reach.width == 1 or reach.width == 3);

        const string_end = string_python_scan(extent.source, offset);

        if (!scan.string_is_terminated(extent.source[offset..string_end], .escaped)) {
            if (!extent.version.at_least(.py312)) {
                const delimiter: QuoteDelimiter = .{ .quote = reach.quote, .width = reach.width };

                if (closes(extent.source, offset, delimiter)) {
                    const closed = offset + reach.width;

                    extent.offset = closed;
                    extent.close_literal();

                    return if (extent.depth == 0) closed else null;
                }
            }

            extent.offset = string_end;

            return string_end;
        }

        extent.offset = string_end;

        return null;
    }

    fn step_expression_delimiter(extent: *Extent, offset: u32, byte: u8, reach: *Reach) void {
        assert(offset < extent.source.len);
        assert(byte == '!' or byte == '=');

        const scanned = operator_scanned(extent.source, offset, extent.version, false);

        extent.offset = scanned.end;

        if (reach.brackets == 0) {
            if (scanned.end == offset + 1) {
                reach.mode = .field;

                if (byte == '!') extent.skip_conversion();
            }
        }
    }

    fn step_field(extent: *Extent) ?u32 {
        const source = extent.source;
        const offset = extent.offset;
        const reach = extent.top();
        const byte = source[offset];

        assert(reach.mode == .field);
        assert(offset < source.len);

        switch (byte) {
            '#' => extent.offset = line_end(source, offset),
            '\\' => extent.offset = offset + 1 + scan.line_break_width(source, offset + 1),
            '!' => {
                extent.offset = offset + 1;

                extent.skip_conversion();
            },
            ':' => {
                reach.mode = .specification;
                extent.offset = offset + 1;
            },
            '}' => {
                extent.offset = offset + 1;

                extent.close_field();
            },
            '"', '\'' => {
                const delimiter: QuoteDelimiter = .{ .quote = reach.quote, .width = reach.width };

                if (closes(source, offset, delimiter)) {
                    const closed = offset + reach.width;

                    assert(closed <= source.len);

                    extent.offset = closed;

                    if (!extent.version.at_least(.py312)) {
                        extent.close_literal();

                        return if (extent.depth == 0) closed else null;
                    }

                    return closed;
                }

                extent.offset = offset + 1;
            },
            else => extent.offset = offset + 1,
        }

        assert(extent.offset > offset);

        return null;
    }

    fn open_field(extent: *Extent, reach: Reach) ?u32 {
        assert(extent.depth > 0);
        assert(extent.source.len <= std.math.maxInt(u32));
        assert(reach.width == 1 or reach.width == 3);

        const opened = extent.open(.{
            .brackets = 0,
            .escaped = false,
            .mode = .expression,
            .named = reach.named,
            .quote = reach.quote,
            .specification_broken = reach.specification_broken,
            .width = reach.width,
        });

        if (opened) return null;

        const end: u32 = @intCast(extent.source.len);

        assert(end >= extent.offset);

        return end;
    }

    fn step_specification_broken(extent: *Extent) ?u32 {
        const source = extent.source;
        const offset = extent.offset;
        const reach = extent.top().*;
        const byte = source[offset];

        assert(reach.mode == .specification);
        assert(reach.specification_broken);

        if (is_blank(byte)) {
            extent.offset = offset + 1;

            return null;
        }

        if (byte == '\\') {
            extent.offset = offset + 1 + scan.line_break_width(source, offset + 1);

            return null;
        }

        if (byte == '#') {
            extent.offset = line_end(source, offset);

            return null;
        }

        if (closes(source, offset, .{ .quote = reach.quote, .width = reach.width })) {
            extent.offset = offset + reach.width;

            extent.close_literal();

            return if (extent.depth == 0) extent.offset else null;
        }

        extent.offset = offset + 1;

        if (byte == '{') return extent.open_field(reach);
        if (byte == '}') extent.close_field();

        return null;
    }

    fn step_text(extent: *Extent) ?u32 {
        const source = extent.source;
        const offset = extent.offset;
        const reach = extent.top().*;
        const byte = source[offset];
        const delimiter: QuoteDelimiter = .{ .quote = reach.quote, .width = reach.width };

        assert(reach.mode == .body or reach.mode == .specification);

        if (reach.specification_broken) return extent.step_specification_broken();

        if (byte == '\\') {
            const name_end = if (reach.named)
                named_escape_end(source, offset, delimiter)
            else
                null;

            extent.offset = name_end orelse offset + escape_width(source, offset);

            return null;
        }

        if (reach.width == 1) {
            const break_width = scan.line_break_width(source, offset);

            if (break_width > 0) return extent.step_line_break(reach, break_width);
        }

        if (closes(source, offset, delimiter)) {
            extent.offset = offset + reach.width;

            extent.close_literal();

            return if (extent.depth == 0) extent.offset else null;
        }

        const doubled = switch (reach.mode) {
            .body => is_doubled_brace(source, offset),
            .specification => reach.escaped and byte == '{' and is_doubled_brace(source, offset),
            .expression, .field => unreachable,
        };

        if (doubled) {
            extent.offset = offset + 2;

            return null;
        }

        extent.offset = offset + 1;

        switch (byte) {
            '{' => return extent.open_field(reach),
            '}' => {
                if (reach.mode == .specification) {
                    extent.close_field();
                } else {
                    extent.single_rbrace = true;
                }
            },
            else => {},
        }

        return null;
    }

    fn step_line_break(extent: *Extent, reach: Reach, break_width: u32) ?u32 {
        const offset = extent.offset;

        assert(reach.width == 1);
        assert(offset < extent.source.len);
        assert(break_width == 1 or break_width == 2);

        const can_break = reach.mode == .specification and !reach.escaped and
            extent.version == .py312;

        if (can_break) {
            extent.top().specification_broken = true;
            extent.offset = offset + break_width;

            return null;
        }

        if (reach.mode == .specification) {
            if (extent.version.at_least(.py313)) {
                extent.offset = offset + break_width;

                return extent.offset;
            }
        }

        return offset;
    }

    fn step_word(extent: *Extent) ?u32 {
        const source = extent.source;
        const offset = extent.offset;
        const end = identifier_scan(source, offset, extent.version);

        assert(end > offset);

        const valid = end < source.len and is_quote(source[end]) and
            prefix_valid_for(source[offset..end], extent.version);

        if (!valid) {
            extent.offset = end;

            return null;
        }

        if (!interpolates(source, .{ .offset = offset, .quote = end })) {
            extent.offset = string_python_scan(source, end);

            return null;
        }

        const width: u32 = if (is_triple(source, end)) 3 else 1;

        const opened = extent.open(.{
            .brackets = 0,
            .escaped = false,
            .mode = .body,
            .named = std.mem.findAny(u8, source[offset..end], "Rr") == null,
            .quote = source[end],
            .specification_broken = false,
            .width = width,
        });

        if (!opened) {
            assert(source.len <= std.math.maxInt(u32));

            return @intCast(source.len);
        }

        extent.offset = end + width;

        return null;
    }

    fn top(extent: *Extent) *Reach {
        assert(extent.depth > 0);
        assert(extent.depth <= extent_depth_max);

        return &extent.stack[extent.depth - 1];
    }
};

const Mode = enum {
    body,
    expression,
    field,
    specification,
};

const Frame = struct {
    brackets_saved: u32,
    end: u32,
    mode: Mode,
    named: bool,
    quote: u8,
    specification_broken: bool,
    stage: u8,
    width: u32,

    const empty: Frame = .{
        .brackets_saved = 0,
        .end = 0,
        .mode = .body,
        .named = false,
        .quote = '"',
        .specification_broken = false,
        .stage = 0,
        .width = 1,
    };
};

const Interpolation = struct {
    barry_as_flufl: bool,
    brackets: u32,
    depth: u32,
    limit: u32,
    offset: u32,
    source: []const u8,
    stack: [frame_depth_max]Frame,
    tokens: *Tokens,
    version: PythonVersion,

    fn push(scanner: *Interpolation, kind: Kind, range: OffsetRange) error{Truncated}!void {
        assert(kind.is_token());
        assert(scanner.limit <= scanner.source.len);
        assert(range.start < std.math.maxInt(u32));
        assert(range.end < std.math.maxInt(u32));

        const start = @max(range.start, scanner.tokens.end_previous);
        const stop = @min(range.end, scanner.limit);
        if (stop <= start) return;

        try scanner.tokens.push(scanner.source, .{
            .offset = start,
            .length = stop - start,
            .kind = Kind.token_kind(kind),
            .code = kind.to_u16(),
        });
    }

    fn open(scanner: *Interpolation, frame: *const Frame) void {
        assert(scanner.depth < frame_depth_max);
        assert(frame.width == 1 or frame.width == 3);
        assert(frame.end <= scanner.limit);
        if (scanner.depth > 0) assert(frame.end <= scanner.stack[scanner.depth - 1].end);

        scanner.stack[scanner.depth] = frame.*;
        scanner.depth += 1;
    }

    fn top(scanner: *const Interpolation) Frame {
        assert(scanner.depth > 0);
        assert(scanner.depth <= frame_depth_max);

        return scanner.stack[scanner.depth - 1];
    }

    fn close(scanner: *Interpolation) void {
        assert(scanner.depth > 0);
        assert(scanner.depth <= frame_depth_max);

        scanner.depth -= 1;
    }

    fn formats_open(scanner: *const Interpolation) u32 {
        assert(scanner.depth <= frame_depth_max);

        var count: u32 = 0;

        for (scanner.stack[0..scanner.depth]) |frame| {
            if (frame.mode == .body) count += 1;
        }

        assert(count <= scanner.depth);

        return count;
    }

    fn fields_open(scanner: *const Interpolation) u32 {
        assert(scanner.depth <= frame_depth_max);

        var count: u32 = 0;

        for (0..scanner.depth) |above| {
            const frame = scanner.stack[scanner.depth - 1 - above];
            if (frame.mode == .body) break;

            if (frame.mode == .field) count += 1;
        }

        assert(count <= scanner.depth);

        return count;
    }

    fn close_literal(scanner: *Interpolation) void {
        assert(scanner.depth > 0);

        for (0..frame_depth_max) |_| {
            const frame = scanner.top();

            scanner.close();

            if (frame.mode == .body) {
                scanner.brackets = frame.brackets_saved;

                return;
            }
        }

        unreachable;
    }

    fn brackets_track(scanner: *Interpolation, kind: Token.Kind) bool {
        assert(scanner.depth > 0);
        assert(kind != .newline);

        const punctuation = switch (kind) {
            .punctuation => |punctuation| punctuation,
            else => return false,
        };

        switch (punctuation) {
            .bracket_open, .paren_open => {
                scanner.brackets += 1;

                return scanner.brackets > bracket_limit(scanner.version);
            },
            .bracket_close, .paren_close => {
                scanner.brackets -|= 1;

                return false;
            },
            else => return false,
        }
    }

    fn open_string(scanner: *Interpolation, end: u32) error{Truncated}!void {
        assert(scanner.offset <= end);
        assert(end <= scanner.limit);
        assert(scanner.limit <= scanner.source.len);

        const start = scanner.offset;
        const source = scanner.source;
        var quote = start;

        while (quote < end) : (quote += 1) {
            if (is_quote(source[quote])) break;
        }

        if (quote >= end) {
            scanner.offset = end;

            return scanner.push(.string_format, .{ .end = end, .start = start });
        }

        const held = source[quote];
        const tripled = quote + 3 <= end and closes(source, quote, .{ .quote = held, .width = 3 });
        const width: u32 = if (tripled) 3 else 1;

        try scanner.push(.f_string_start, .{ .end = quote + width, .start = start });

        scanner.offset = quote + width;

        var frame: Frame = .empty;

        frame.brackets_saved = scanner.brackets;
        frame.end = end;
        frame.named = std.mem.findAny(u8, source[start..quote], "Rr") == null;
        frame.quote = held;
        frame.specification_broken = false;
        frame.width = width;

        scanner.open(&frame);
    }

    fn step_text(scanner: *Interpolation, frame: *const Frame) error{Truncated}!void {
        assert(scanner.depth > 0);
        assert(frame.mode == .body or frame.mode == .specification);
        assert(scanner.offset <= frame.end);

        if (frame.specification_broken) return scanner.step_specification_broken(frame);

        const escaped = frame.mode == .specification and frame.stage == 1 and
            scanner.version.at_least(.py312);
        const stop_line_break = frame.mode == .specification and frame.width == 1 and
            frame.stage == 0 and scanner.version.at_least(.py312);

        const end = text_end(
            scanner.source,
            .{ .end = frame.end, .start = scanner.offset },
            .{
                .escaped = escaped,
                .named = frame.named,
                .quote = frame.quote,
                .specification = frame.mode == .specification,
                .stop_line_break = stop_line_break,
                .width = frame.width,
            },
        );

        try scanner.push(.f_string_middle, .{ .end = end, .start = scanner.offset });

        scanner.offset = end;

        if (scanner.offset >= frame.end) return scanner.close();

        if (stop_line_break) {
            if (try scanner.step_specification_line_break(frame)) return;
        }

        const byte = scanner.source[scanner.offset];

        if (byte == frame.quote) {
            const closing = @min(scanner.offset + frame.width, frame.end);
            const ends_literal = frame.mode == .body or !scanner.version.at_least(.py312);
            const kind: Kind = if (ends_literal) .f_string_end else .error_token;

            try scanner.push(kind, .{ .end = closing, .start = scanner.offset });

            scanner.offset = closing;

            return scanner.close_literal();
        }

        if (byte == '}') {
            if (frame.mode == .specification) return scanner.close();
        }

        if (byte != '{') {
            const stop = scanner.offset + 1;
            const kind: Kind = if (byte == '}') .error_token else .f_string_middle;

            try scanner.push(kind, .{ .end = stop, .start = scanner.offset });

            scanner.offset = stop;

            return;
        }

        try scanner.field_open(frame);
    }

    fn step_specification_line_break(
        scanner: *Interpolation,
        frame: *const Frame,
    ) error{Truncated}!bool {
        assert(frame.mode == .specification);
        assert(scanner.offset < frame.end);

        const break_width = scan.line_break_width(scanner.source, scanner.offset);
        if (break_width == 0) return false;

        if (scanner.version == .py312) {
            scanner.stack[scanner.depth - 1].specification_broken = true;
            scanner.offset += break_width;

            return true;
        }

        const stop = @min(scanner.offset + break_width, frame.end);

        try scanner.push(.error_token, .{ .end = stop, .start = scanner.offset });

        scanner.offset = stop;
        scanner.close_literal();

        return true;
    }

    fn step_specification_broken(
        scanner: *Interpolation,
        frame: *const Frame,
    ) error{Truncated}!void {
        assert(frame.mode == .specification);
        assert(frame.specification_broken);
        assert(scanner.offset <= frame.end);

        const source = scanner.source;

        scanner.offset = blank_skip(source, .{ .end = frame.end, .start = scanner.offset });

        if (scanner.offset >= frame.end) return scanner.close();

        const byte = source[scanner.offset];

        switch (byte) {
            '#' => return scanner.step_comment(frame.end),
            '{' => return scanner.field_open(frame),
            '}' => return scanner.close(),
            else => {},
        }

        if (byte == frame.quote) {
            const closing = @min(scanner.offset + frame.width, frame.end);

            try scanner.push(.error_token, .{ .end = closing, .start = scanner.offset });

            scanner.offset = closing;

            return scanner.close_literal();
        }

        const end = scanner.offset + 1;

        try scanner.push(.error_token, .{ .end = end, .start = scanner.offset });

        scanner.offset = end;
    }

    fn field_open(scanner: *Interpolation, parent: *const Frame) error{Truncated}!void {
        assert(scanner.offset < parent.end);
        assert(scanner.source[scanner.offset] == '{');

        const saved = scanner.brackets;

        if (scanner.version.at_least(.py312)) {
            scanner.brackets += 1;
        } else if (scanner.version == .py38) {
            scanner.brackets = 0;
        } else {
            scanner.brackets = 1;
        }

        const nested = scanner.fields_open() < field_nesting_max;
        const exceeded = scanner.version.at_least(.py312) and
            scanner.brackets > bracket_limit(scanner.version);
        const kind: Kind = if (nested)
            (if (exceeded) .error_token else .brace_open)
        else
            .error_token;

        try scanner.push(kind, .{ .end = scanner.offset + 1, .start = scanner.offset });

        scanner.offset += 1;

        var field: Frame = .empty;

        field.brackets_saved = saved;
        field.end = parent.end;
        field.mode = .field;
        field.named = parent.named;
        field.quote = parent.quote;
        field.specification_broken = parent.specification_broken;
        field.width = parent.width;

        scanner.open(&field);

        const content_end = scanner.frame_content_end(parent);
        const view = if (scanner.version.at_least(.py312))
            scanner.source
        else
            scanner.source[0..content_end];

        const stop = expression_end(
            view,
            .{ .end = content_end, .start = scanner.offset },
            scanner.version,
            scanner.barry_as_flufl,
        );

        var expression: Frame = .empty;

        expression.brackets_saved = scanner.brackets;
        expression.end = stop;
        expression.mode = .expression;
        expression.quote = parent.quote;
        expression.width = parent.width;

        scanner.open(&expression);
    }

    fn frame_content_end(scanner: *const Interpolation, frame: *const Frame) u32 {
        assert(frame.end <= scanner.limit);
        assert(frame.width == 1 or frame.width == 3);

        if (scanner.version.at_least(.py312)) return frame.end;
        if (frame.end < frame.width) return frame.end;

        const closing = frame.end - frame.width;
        if (closing < scanner.offset) return frame.end;

        const delimiter: QuoteDelimiter = .{ .quote = frame.quote, .width = frame.width };
        if (!closes(scanner.source, closing, delimiter)) return frame.end;

        assert(closing < frame.end);

        return closing;
    }

    fn step_expression(scanner: *Interpolation, frame: *const Frame) error{Truncated}!void {
        assert(frame.mode == .expression);
        assert(frame.end <= scanner.limit);
        assert(scanner.offset <= frame.end);

        const source = scanner.source;

        scanner.offset = blank_skip(source, .{ .end = frame.end, .start = scanner.offset });

        if (scanner.offset >= frame.end) {
            scanner.brackets = frame.brackets_saved;

            return scanner.close();
        }

        const view = if (scanner.version.at_least(.py312)) source else source[0..frame.end];
        const token = token_at_with(view, scanner.offset, scanner.version, scanner.barry_as_flufl);
        const end = @max(@min(token.end(), frame.end), scanner.offset + 1);

        if (token.kind == .string) {
            if (is_format(source[scanner.offset..end])) {
                if (scanner.formats_open() < format_depth_max) return scanner.open_string(end);

                const quote = quote_in(source, .{ .end = end, .start = scanner.offset });

                try scanner.push(.error_token, .{ .end = end, .start = quote });

                scanner.offset = end;

                return;
            }
        }

        if (token.exact_kind(Kind) == .comment) {
            if (!scanner.version.at_least(.py312)) {
                const clipped = expression_comment_end(
                    source,
                    scanner.offset,
                    .{ .quote = frame.quote, .width = frame.width },
                    scanner.version,
                );
                const stop = @min(clipped, frame.end);

                try scanner.push(.comment, .{ .end = stop, .start = scanner.offset });

                scanner.offset = stop;

                return;
            }
        }

        const exceeded = scanner.brackets_track(token.kind);
        const kind: Kind = if (exceeded) .error_token else token.exact_kind(Kind).?;

        try scanner.push(kind, .{ .end = end, .start = scanner.offset });

        scanner.offset = end;
    }

    fn step_field(scanner: *Interpolation, frame: *const Frame) error{Truncated}!void {
        assert(frame.mode == .field);
        assert(scanner.depth > 0);
        assert(scanner.offset <= frame.end);

        const source = scanner.source;

        scanner.offset = blank_skip(source, .{ .end = frame.end, .start = scanner.offset });

        if (scanner.offset >= frame.end) {
            scanner.brackets = frame.brackets_saved;

            return scanner.close();
        }

        const content_end = scanner.frame_content_end(frame);

        if (scanner.offset == content_end) {
            if (content_end < frame.end) {
                try scanner.push(.f_string_end, .{ .end = frame.end, .start = content_end });

                scanner.offset = frame.end;

                return scanner.close_literal();
            }
        }

        const byte = source[scanner.offset];

        if (byte == '}') {
            try scanner.push(.brace_close, .{ .end = scanner.offset + 1, .start = scanner.offset });

            scanner.offset += 1;
            scanner.brackets = frame.brackets_saved;

            scanner.close();

            if (scanner.depth == 0) return;

            if (scanner.top().mode == .specification) {
                if (scanner.version.at_least(.py312)) scanner.stack[scanner.depth - 1].stage = 1;
            }

            return;
        }

        if (frame.stage == 0) {
            switch (byte) {
                '=' => return scanner.step_debug(content_end),
                '!' => return scanner.step_conversion(content_end),
                '#' => return scanner.step_comment(content_end),
                ':' => return scanner.specification_open(frame),
                else => {},
            }
        }

        const end = scanner.offset + 1;

        try scanner.push(.error_token, .{ .end = end, .start = scanner.offset });

        scanner.offset = end;
    }

    fn step_debug(scanner: *Interpolation, limit: u32) error{Truncated}!void {
        assert(scanner.offset < limit);
        assert(scanner.source[scanner.offset] == '=');

        try scanner.push(.equal, .{ .end = scanner.offset + 1, .start = scanner.offset });

        scanner.offset += 1;

        if (scanner.version.at_least(.py312)) return;

        while (scanner.offset < limit) {
            const next = scanner.source[scanner.offset];
            if (!is_blank(next)) {
                if (next != vertical_tab) break;
            }

            scanner.offset += 1;
        }
    }

    fn specification_open(scanner: *Interpolation, field: *const Frame) error{Truncated}!void {
        assert(scanner.depth > 0);
        assert(scanner.source[scanner.offset] == ':');
        assert(field.mode == .field);

        try scanner.push(.colon, .{ .end = scanner.offset + 1, .start = scanner.offset });

        scanner.offset += 1;

        scanner.stack[scanner.depth - 1].stage = 1;

        var specification: Frame = .empty;

        specification.end = field.end;
        specification.mode = .specification;
        specification.named = field.named;
        specification.quote = field.quote;
        specification.specification_broken = field.specification_broken;
        specification.width = field.width;

        scanner.open(&specification);
    }

    fn step_comment(scanner: *Interpolation, limit: u32) error{Truncated}!void {
        assert(scanner.offset < limit);
        assert(scanner.source[scanner.offset] == '#');

        const frame = scanner.top();
        const clipped = expression_comment_end(
            scanner.source,
            scanner.offset,
            .{ .quote = frame.quote, .width = frame.width },
            scanner.version,
        );
        const end = @min(clipped, limit);

        assert(end > scanner.offset);

        try scanner.push(.comment, .{ .end = end, .start = scanner.offset });

        scanner.offset = end;
    }

    fn step_conversion(scanner: *Interpolation, limit: u32) error{Truncated}!void {
        assert(scanner.offset < limit);
        assert(scanner.source[scanner.offset] == '!');

        try scanner.push(.bang, .{ .end = scanner.offset + 1, .start = scanner.offset });

        scanner.offset += 1;

        const start = scanner.offset;

        if (start < limit) {
            const source = scanner.source;

            if (is_identifier_start_at(source, start, scanner.version)) {
                const end = @min(identifier_scan(source, start, scanner.version), limit);

                if (scanner.is_conversion_string(.{ .end = end, .limit = limit, .start = start })) {
                    return scanner.step_conversion_string(.{ .limit = limit, .start = start });
                }

                scanner.offset = end;
            }
        }

        assert(scanner.offset >= start);

        try scanner.push(.identifier, .{ .end = scanner.offset, .start = start });
    }

    fn is_conversion_string(
        scanner: *const Interpolation,
        bounds: struct { end: u32, limit: u32, start: u32 },
    ) bool {
        assert(bounds.start <= bounds.end);
        assert(bounds.end <= bounds.limit);
        assert(bounds.limit <= scanner.source.len);

        if (!scanner.version.at_least(.py312)) return false;
        if (bounds.end >= bounds.limit) return false;
        if (!is_quote(scanner.source[bounds.end])) return false;
        return prefix_valid_for(scanner.source[bounds.start..bounds.end], scanner.version);
    }

    fn step_conversion_string(
        scanner: *Interpolation,
        bounds: struct { limit: u32, start: u32 },
    ) error{Truncated}!void {
        assert(scanner.version.at_least(.py312));
        assert(bounds.start < bounds.limit);
        assert(bounds.limit <= scanner.source.len);

        const source = scanner.source;
        const token = token_at(source, bounds.start, scanner.version);
        const stop = @max(@min(token.end(), bounds.limit), bounds.start + 1);

        if (token.end() <= bounds.limit) {
            if (token.kind == .string) {
                if (is_format(source[bounds.start..stop])) {
                    if (scanner.formats_open() < format_depth_max) return scanner.open_string(stop);

                    const quote = quote_in(source, .{ .end = stop, .start = bounds.start });

                    try scanner.push(.error_token, .{ .end = stop, .start = quote });

                    scanner.offset = stop;

                    return;
                }
            }
        }

        const kind: Kind = if (token.end() > bounds.limit)
            .error_token
        else
            token.exact_kind(Kind).?;

        try scanner.push(kind, .{ .end = stop, .start = bounds.start });

        scanner.offset = stop;
    }

    fn run(scanner: *Interpolation) error{Truncated}!void {
        assert(scanner.depth == 0);
        assert(scanner.offset <= scanner.limit);

        try scanner.open_string(scanner.limit);

        var remaining: u64 = 3 * @as(u64, scanner.limit - scanner.offset) + 4;

        while (remaining > 0) : (remaining -= 1) {
            if (scanner.depth == 0) break;

            if (scanner.depth + 2 > frame_depth_max) {
                try scanner.push(.error_token, .{ .end = scanner.limit, .start = scanner.offset });

                scanner.offset = scanner.limit;

                break;
            }

            const frame = scanner.top();
            const offset_before = scanner.offset;
            const depth_before = scanner.depth;

            switch (frame.mode) {
                .body, .specification => try scanner.step_text(&frame),
                .expression => try scanner.step_expression(&frame),
                .field => try scanner.step_field(&frame),
            }

            if (scanner.offset != offset_before) continue;
            if (scanner.depth != depth_before) continue;

            const end = @min(scanner.offset + 1, frame.end);
            if (end <= scanner.offset) break;

            try scanner.push(.error_token, .{ .end = end, .start = scanner.offset });

            scanner.offset = end;
        }

        assert(scanner.depth == 0 or scanner.offset >= scanner.limit);

        if (scanner.offset >= scanner.limit) return;

        try scanner.push(.f_string_middle, .{ .end = scanner.limit, .start = scanner.offset });

        scanner.offset = scanner.limit;
    }
};

const TextEnd = struct {
    escaped: bool,
    named: bool,
    quote: u8,
    specification: bool,
    stop_line_break: bool,
    width: u32,
};

const brackets_max: u32 = 200;
const depth_max: u32 = 100;
const extent_depth_max: u32 = format_depth_max * (1 + field_nesting_max);
const field_nesting_max: u32 = 3;
const form_feed: u8 = 0x0c;
const format_depth_max: u32 = 149;
const frame_depth_max: u32 = format_depth_max * (1 + 2 * field_nesting_max) + 2;
const operator_width_max: u32 = 3;
const prefix_length_max: u32 = 2;
const tab_columns: u32 = 8;
const vertical_tab: u8 = 0x0b;

const keywords = std.StaticStringMap(Kind).initComptime(.{
    .{ "False", .false_keyword },
    .{ "None", .none_keyword },
    .{ "True", .true_keyword },
    .{ "and", .and_keyword },
    .{ "as", .as_keyword },
    .{ "assert", .assert_keyword },
    .{ "async", .async_keyword },
    .{ "await", .await_keyword },
    .{ "break", .break_keyword },
    .{ "class", .class_keyword },
    .{ "continue", .continue_keyword },
    .{ "def", .def_keyword },
    .{ "del", .del_keyword },
    .{ "elif", .elif_keyword },
    .{ "else", .else_keyword },
    .{ "except", .except_keyword },
    .{ "finally", .finally_keyword },
    .{ "for", .for_keyword },
    .{ "from", .from_keyword },
    .{ "global", .global_keyword },
    .{ "if", .if_keyword },
    .{ "import", .import_keyword },
    .{ "in", .in_keyword },
    .{ "is", .is_keyword },
    .{ "lambda", .lambda_keyword },
    .{ "nonlocal", .nonlocal_keyword },
    .{ "not", .not_keyword },
    .{ "or", .or_keyword },
    .{ "pass", .pass_keyword },
    .{ "raise", .raise_keyword },
    .{ "return", .return_keyword },
    .{ "try", .try_keyword },
    .{ "while", .while_keyword },
    .{ "with", .with_keyword },
    .{ "yield", .yield_keyword },
});

const operators = std.StaticStringMap(Kind).initComptime(.{
    .{ "!", .bang },
    .{ "!=", .not_equal },
    .{ "%", .percent },
    .{ "%=", .percent_equal },
    .{ "&", .ampersand },
    .{ "&=", .ampersand_equal },
    .{ "(", .paren_open },
    .{ ")", .paren_close },
    .{ "*", .star },
    .{ "*=", .star_equal },
    .{ "**=", .star_star_equal },
    .{ "+", .plus },
    .{ "+=", .plus_equal },
    .{ ",", .comma },
    .{ "-", .minus },
    .{ "-=", .minus_equal },
    .{ "->", .arrow },
    .{ "/", .slash },
    .{ "/=", .slash_equal },
    .{ "//=", .slash_slash_equal },
    .{ ":", .colon },
    .{ ";", .semicolon },
    .{ "<", .less },
    .{ "<<=", .less_less_equal },
    .{ "<=", .less_equal },
    .{ "=", .equal },
    .{ "==", .equal_equal },
    .{ ">", .greater },
    .{ ">=", .greater_equal },
    .{ ">>=", .greater_greater_equal },
    .{ "@", .at },
    .{ "[", .bracket_open },
    .{ "]", .bracket_close },
    .{ "^", .caret },
    .{ "^=", .caret_equal },
    .{ "|", .bar },
    .{ "|=", .bar_equal },
    .{ "~", .tilde },
});

const pairs = [_]Pair{
    .{ .first = '*', .second = '*', .kind = .star_star },
    .{ .first = '/', .second = '/', .kind = .slash_slash },
    .{ .first = ':', .second = '=', .kind = .colon_equal },
    .{ .first = '<', .second = '<', .kind = .less_less },
    .{ .first = '<', .second = '>', .kind = .not_equal },
    .{ .first = '@', .second = '=', .kind = .at_equal },
    .{ .first = '>', .second = '>', .kind = .greater_greater },
};

comptime {
    assert(depth_max >= 2);
    assert(tab_columns > 0);
}

pub fn lex(source: []const u8, tokens: *Tokens) error{Truncated}!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.count() == 0);

    return lex_for(source, tokens, .py314);
}

pub fn lex_for(
    source: []const u8,
    tokens: *Tokens,
    version: PythonVersion,
) error{Truncated}!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.count() == 0);

    var scanner: Scanner = .{
        .source = source,
        .tokens = tokens,
        .offset = scan.mark_width(source),
        .brackets = 0,
        .depth = 1,
        .alternates = @splat(0),
        .columns = @splat(0),
        .barry_as_flufl = false,
        .flufl_parens = false,
        .flufl_state = .idle,
        .line_start = true,
        .version = version,
    };

    const rejected = encoding.rejected_for(source, version);
    defer if (rejected) |offset| encoding_mark(source, tokens, offset, version);

    try scanner.run();

    assert(scanner.offset == source.len);
    assert(scanner.depth == 1);
}

pub fn annotate_diagnostics(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostics: []Diagnostic,
    version: PythonVersion,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    for (diagnostics) |held| assert(held.span.end() <= source.len);

    for (diagnostics) |*diagnostic| {
        if (diagnostic.detail != 0) continue;

        if (diagnostic_reason(source, tokens, raw, diagnostic.*, version)) |reason| {
            diagnostic.detail = @backingInt(reason);
        }
    }
}

pub fn diagnostic_write(
    reason: MalformedReason,
    diagnostic: Diagnostic,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostic.span.end() <= source.len);

    switch (reason) {
        .diamond_not_equal => return out.writeAll(
            "invalid syntax. Maybe you meant '!=' instead of '<>'?",
        ),
        .non_ascii_bytes => return out.writeAll("bytes can only contain ASCII literal characters"),
        .f_string_nested_too_deeply => return out.writeAll(
            "f-string: expressions nested too deeply",
        ),
        .f_string_single_rbrace => return out.writeAll("f-string: single '}' is not allowed"),
        .identifier_keyword_constant => return out.writeAll(
            "identifier cannot represent a keyword constant",
        ),
        .incompatible_string_prefix => return out.writeAll("incompatible string literal prefixes"),
        .inconsistent_indentation => return out.writeAll(
            "inconsistent use of tabs and spaces in indentation",
        ),
        .indentation_too_deep => return out.writeAll("too many levels of indentation"),
        .invalid_bytes_escape => return out.writeAll("invalid escape sequence in bytes literal"),
        .invalid_string_escape => return out.writeAll("invalid escape sequence in string literal"),
        .mixed_bytes_and_string => return out.writeAll("cannot mix bytes and nonbytes literals"),
        .mixed_template_and_string => return out.writeAll(
            "cannot mix t-string literals with string or bytes literals",
        ),
        .too_many_nested_parentheses => return out.writeAll("too many nested parentheses"),
        .unexpected_character_after_continuation => return out.writeAll(
            "unexpected character after line continuation character",
        ),
        .unexpected_eof_after_continuation => return out.writeAll("unexpected EOF while parsing"),
        .unindent_mismatch => return out.writeAll(
            "unindent does not match any outer indentation level",
        ),
        .invalid_binary_digit,
        .invalid_binary_literal,
        .invalid_decimal_literal,
        .invalid_hexadecimal_literal,
        .invalid_imaginary_literal,
        .invalid_octal_digit,
        .invalid_octal_literal,
        .leading_zeros_in_decimal,
        => return diagnostic_write_number(reason, diagnostic, source, out),
        .invalid_character, .invalid_non_printable_character, .invalid_utf8 => {
            return diagnostic_write_character(reason, diagnostic, source, out);
        },
        .unclosed_bracket, .unmatched_bracket => {
            return diagnostic_write_bracket(reason, diagnostic, source, out);
        },
        .unterminated_f_string,
        .unterminated_string,
        .unterminated_triple_f_string,
        .unterminated_triple_string,
        => return diagnostic_write_string(reason, diagnostic, source, out),
        else => return diagnostic_write_check(reason, out),
    }
}

fn diagnostic_write_check(
    reason: MalformedReason,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    const text = check_reason_message(reason);

    assert(text.len > 0);
    assert(@backingInt(reason) >= @backingInt(MalformedReason.check_debug_assigned));

    return out.writeAll(text);
}

fn check_reason_message(reason: MalformedReason) []const u8 {
    assert(@backingInt(reason) >= @backingInt(MalformedReason.check_debug_assigned));

    return switch (reason) {
        .check_debug_assigned => "cannot assign to __debug__",
        .check_f_string_debug_nested => "f-string debug expression nested too deeply",
        .check_f_string_unparenthesized_generator => "f-string generator expression must be " ++
            "parenthesized",
        .check_integer_digits_exceeded => "Exceeds the limit (4300 digits) for integer " ++
            "string conversion",
        .check_keyword_constant => "cannot assign to constant",
        .check_keyword_repeated => "keyword argument repeated",
        .check_lazy_future_import => "lazy from __future__ import is not allowed",
        .check_parameter_specification_bound => "cannot use bound with ParamSpec",
        .check_parameter_specification_constraints => "cannot use constraints with ParamSpec",
        .check_target_assign_invalid => "Invalid assignment target",
        .check_target_delete_invalid => "Invalid delete target",
        .check_type_parameters_empty => "Type parameter list cannot be empty",
        .check_type_variable_tuple_bound => "cannot use bound with TypeVarTuple",
        .check_type_variable_tuple_constraints => "cannot use constraints with TypeVarTuple",
        .check_unsupported_comprehension_unpacking => "Cannot use unpacking in comprehensions",
        .check_unsupported_except_star => "Cannot use `except*`",
        .check_unsupported_f_string_syntax => "Cannot use Python 3.12 f-string syntax",
        .check_unsupported_lazy_import => "Cannot use lazy imports",
        .check_unsupported_match_statement => "Cannot use `match` statement",
        .check_unsupported_parenthesized_with_items => "Cannot use parentheses within a " ++
            "`with` statement",
        .check_unsupported_pattern_unary_plus => "Cannot use unary plus in literal pattern",
        .check_unsupported_relaxed_decorator => "Cannot use arbitrary expression as decorator",
        .check_unsupported_starred_annotation => "Cannot use starred expression in annotation",
        .check_unsupported_starred_subscript => "Cannot use starred expression in subscript",
        .check_unsupported_starred_unpacking => "Cannot use unparenthesized starred " ++
            "expression here",
        .check_unsupported_template_string => "Cannot use t-strings",
        .check_unsupported_type_alias_statement => "Cannot use `type` alias statement",
        .check_unsupported_type_parameter_defaults => "Cannot set default type for a type " ++
            "parameter",
        .check_unsupported_type_parameters => "Cannot use type parameter lists",
        .check_unsupported_unparenthesized_except_tuple => "Multiple exception types must be " ++
            "parenthesized",
        else => unreachable,
    };
}

fn diagnostic_write_number(
    reason: MalformedReason,
    diagnostic: Diagnostic,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostic.span.end() <= source.len);

    const offset = diagnostic.span.offset;

    switch (reason) {
        .invalid_binary_digit => {
            if (offset < source.len) {
                const byte = source[offset];

                if (byte >= '2') {
                    if (byte <= '9') {
                        return out.print("invalid digit '{c}' in binary literal", .{byte});
                    }
                }
            }

            return out.writeAll("invalid binary literal");
        },
        .invalid_binary_literal => return out.writeAll("invalid binary literal"),
        .invalid_decimal_literal => return out.writeAll("invalid decimal literal"),
        .invalid_hexadecimal_literal => return out.writeAll("invalid hexadecimal literal"),
        .invalid_imaginary_literal => return out.writeAll("invalid imaginary literal"),
        .invalid_octal_digit => {
            if (offset < source.len) {
                const byte = source[offset];

                switch (byte) {
                    '8', '9' => return out.print("invalid digit '{c}' in octal literal", .{byte}),
                    else => {},
                }
            }

            return out.writeAll("invalid octal literal");
        },
        .invalid_octal_literal => return out.writeAll("invalid octal literal"),
        .leading_zeros_in_decimal => return out.writeAll(
            "leading zeros in decimal integer literals are not permitted; " ++
                "use an 0o prefix for octal integers",
        ),
        else => unreachable,
    }
}

fn diagnostic_write_character(
    reason: MalformedReason,
    diagnostic: Diagnostic,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostic.span.end() <= source.len);

    const offset = diagnostic.span.offset;

    switch (reason) {
        .invalid_utf8 => {
            if (invalid_utf8_byte_near(source, offset)) |byte| {
                return out.print("Non-UTF-8 code starting with '\\x{x:0>2}'", .{byte});
            }

            return out.writeAll("invalid UTF-8 byte sequence");
        },
        .invalid_non_printable_character => {
            if (offset < source.len) {
                if (unicode.decode(source, offset)) |scalar| {
                    return out.print(
                        "invalid non-printable character U+{X:0>4}",
                        .{scalar.value},
                    );
                }
            }

            return out.writeAll("invalid non-printable character");
        },
        .invalid_character => {
            if (offset < source.len) {
                if (unicode.decode(source, offset)) |scalar| {
                    const printable_ascii = scalar.value < 0x80 and
                        scalar.value >= 0x20 and
                        scalar.value != 0x7f;

                    if (printable_ascii) {
                        const byte: u8 = @intCast(scalar.value);
                        return out.print("invalid character '{c}'", .{byte});
                    }

                    const slice = source[offset .. offset + scalar.width];
                    return out.print(
                        "invalid character '{s}' (U+{X:0>4})",
                        .{ slice, scalar.value },
                    );
                }
            }

            return out.writeAll("invalid character");
        },
        else => unreachable,
    }
}

fn diagnostic_write_bracket(
    reason: MalformedReason,
    diagnostic: Diagnostic,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostic.span.end() <= source.len);

    const offset = diagnostic.span.offset;

    switch (reason) {
        .unclosed_bracket => {
            if (offset < source.len) {
                switch (source[offset]) {
                    '(', '[', '{' => |byte| return out.print("'{c}' was never closed", .{byte}),
                    else => {},
                }
            }

            return out.writeAll("unclosed bracket");
        },
        .unmatched_bracket => {
            if (offset < source.len) {
                switch (source[offset]) {
                    ')', ']', '}' => |byte| return out.print("unmatched '{c}'", .{byte}),
                    else => {},
                }
            }

            return out.writeAll("unmatched closing bracket");
        },
        else => unreachable,
    }
}

fn diagnostic_write_string(
    reason: MalformedReason,
    diagnostic: Diagnostic,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(source.len <= std.math.maxInt(u32));
    assert(diagnostic.span.end() <= source.len);

    const line_at = recovery.line_number_of(source, diagnostic.span.offset);
    const eof_line = recovery.line_number_of(source, recovery.eof_span(source, .py312).offset);

    switch (reason) {
        .unterminated_f_string => return out.print(
            "unterminated f-string literal (detected at line {d})",
            .{line_at},
        ),
        .unterminated_string => return out.print(
            "unterminated string literal (detected at line {d})",
            .{line_at},
        ),
        .unterminated_triple_f_string => return out.print(
            "unterminated triple-quoted f-string literal (detected at line {d})",
            .{eof_line},
        ),
        .unterminated_triple_string => return out.print(
            "unterminated triple-quoted string literal (detected at line {d})",
            .{eof_line},
        ),
        else => unreachable,
    }
}

fn diagnostic_reason(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostic: Diagnostic,
    version: PythonVersion,
) ?MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(diagnostic.span.end() <= source.len);

    if (diagnostic.kind == .invalid_utf8_byte) return .invalid_utf8;

    if (diagnostic.kind == .unexpected_indent) {
        if (indent_error_on_line(source, tokens, raw, diagnostic.span.offset)) |index| {
            return classify_indent_error(source, tokens, raw, index);
        }

        return null;
    }

    if (diagnostic.found == Kind.error_token.to_u16()) {
        return error_token_reason(source, tokens, raw, diagnostic, version);
    }

    if (diagnostic.kind != .unexpected_token) return null;
    if (diagnostic.expected != null) return null;

    const found_code = diagnostic.found orelse return null;
    const found = Kind.of_u16(found_code) orelse return null;

    switch (found) {
        .brace_close, .bracket_close, .paren_close => {
            if (diagnostic.span.length == 0) {
                if (is_unmatched_closer(source, tokens, raw, diagnostic.span.offset)) {
                    return .unmatched_bracket;
                }
            }

            return null;
        },
        .f_string_end, .f_string_start, .string_bytes, .string_plain => {
            return literal_error_reason(source, tokens, raw, diagnostic, found, version);
        },
        .not_equal => {
            if (version.at_least(.py315)) {
                if (std.mem.eql(u8, diagnostic.span.text(source), "<>")) {
                    return .diamond_not_equal;
                }
            }

            return null;
        },
        else => return null,
    }
}

fn error_token_reason(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostic: Diagnostic,
    version: PythonVersion,
) ?MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(diagnostic.span.end() <= source.len);

    const offset = diagnostic.span.offset;

    if (diagnostic.span.length == 0) {
        if (zero_span_error_reason(source, tokens, raw, offset)) |reason| return reason;
    }

    const index = error_token_index(source, tokens, raw, offset) orelse return null;

    return classify_error_token(source, tokens, raw, index, version);
}

fn zero_span_error_reason(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    offset: u32,
) ?MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(offset <= source.len);

    const index = token_at_offset(tokens, offset) orelse return null;

    switch (raw[index]) {
        .brace_open, .bracket_open, .paren_open => return .unclosed_bracket,
        .colon => {
            if (index + 1 >= raw.len) return null;
            if (raw[index + 1] != .error_token) return null;

            const next = tokens[index + 1];
            const is_brace = next.length == 1 and source[next.offset] == '{';
            if (is_brace) return .f_string_nested_too_deeply;
            return null;
        },
        else => return null,
    }
}

fn classify_error_token(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    index: usize,
    version: PythonVersion,
) MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(index < tokens.len);
    assert(tokens.len == raw.len);

    const token = tokens[index];
    const text = token.text(source);

    assert(text.len > 0);

    const at_line_start = token.offset == recovery.line_start_of(source, token.offset);

    if (at_line_start) {
        if (all_indent_bytes(text)) return classify_indent_error(source, tokens, raw, index);
    }

    if (scan.line_break_width(text, 0) == text.len) {
        if (fstring_depth_before(raw, index) > 0) return .unterminated_f_string;
        return .unindent_mismatch;
    }

    if (!std.unicode.utf8ValidateSlice(text)) return .invalid_utf8;

    const first = text[0];

    if (first == '\\') {
        const at_eof = text.len >= 2 or token.end() == source.len;
        if (at_eof) return .unexpected_eof_after_continuation;
        return .unexpected_character_after_continuation;
    }

    if (text.len == 1) {
        switch (first) {
            '(', '[' => return .too_many_nested_parentheses,
            '{' => {
                if (brackets_depth_before(raw, index) >= brackets_max) {
                    return .too_many_nested_parentheses;
                }

                return .f_string_nested_too_deeply;
            },
            '}' => return .f_string_single_rbrace,
            else => {},
        }
    }

    if (is_string_token_text(text)) {
        if (!scan.string_is_terminated(text, .escaped)) return classify_string_error(text);
    }

    const is_number = std.ascii.isDigit(first) or
        (first == '.' and text.len >= 2 and std.ascii.isDigit(text[1]));
    if (is_number) return classify_number_error(source, token.offset);

    return classify_error_word_or_char(source, tokens, raw, index, version);
}

fn classify_error_word_or_char(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    index: usize,
    version: PythonVersion,
) MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(index < tokens.len);
    assert(tokens.len == raw.len);

    const token = tokens[index];
    const text = token.text(source);

    if (token.end() < source.len) {
        if (is_quote(source[token.end()])) {
            if (prefix_incompatible(text)) return .incompatible_string_prefix;
        }
    }

    if (version.at_least(.py313)) {
        if (identifier.is_constant(text)) return .identifier_keyword_constant;
    }

    if (token.offset == recovery.line_start_of(source, token.offset)) {
        if (classify_continued_indent_error(source, tokens, raw, index)) |reason| return reason;
    }

    if (unicode.decode(source, token.offset)) |scalar| {
        if (is_non_printable_scalar(scalar.value)) return .invalid_non_printable_character;
    }

    return .invalid_character;
}

fn classify_string_error(text: []const u8) MalformedReason {
    assert(text.len > 0);
    assert(is_string_token_text(text));

    const triple = is_triple_token_text(text);
    const formatted = is_format(text);

    if (triple) {
        return if (formatted) .unterminated_triple_f_string else .unterminated_triple_string;
    }

    return if (formatted) .unterminated_f_string else .unterminated_string;
}

fn classify_number_error(source: []const u8, start: u32) MalformedReason {
    assert(start < source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (source[start] == '0') {
        if (scan.byte_at(source, start + 1)) |mark| {
            switch (mark) {
                'b', 'B' => return classify_radix_number(source, start, .binary),
                'o', 'O' => return classify_radix_number(source, start, .octal),
                'x', 'X' => return .invalid_hexadecimal_literal,
                else => {},
            }
        }
    }

    return classify_decimal_number(source, start);
}

fn classify_radix_number(source: []const u8, start: u32, radix: NumberRadix) MalformedReason {
    assert(start + 1 < source.len);
    assert(source[start] == '0');

    var position = start + 2;

    while (position < source.len) {
        const byte = source[position];

        if (byte == '_') {
            if (scan.byte_at(source, position + 1)) |next| {
                if (radix_digit_valid(radix, next)) {
                    position += 2;

                    continue;
                }

                if (radix_digit_bad(radix, next)) {
                    return if (radix == .binary) .invalid_binary_digit else .invalid_octal_digit;
                }
            }

            return if (radix == .binary) .invalid_binary_literal else .invalid_octal_literal;
        }

        if (radix_digit_valid(radix, byte)) {
            position += 1;

            continue;
        }

        if (radix_digit_bad(radix, byte)) {
            return if (radix == .binary) .invalid_binary_digit else .invalid_octal_digit;
        }

        break;
    }

    return if (radix == .binary) .invalid_binary_literal else .invalid_octal_literal;
}

fn radix_digit_valid(radix: NumberRadix, byte: u8) bool {
    return switch (radix) {
        .binary => byte == '0' or byte == '1',
        .octal => byte >= '0' and byte <= '7',
    };
}

fn radix_digit_bad(radix: NumberRadix, byte: u8) bool {
    return switch (radix) {
        .binary => byte >= '2' and byte <= '9',
        .octal => byte == '8' or byte == '9',
    };
}

fn decimal_run_scan(source: []const u8, start: u32) DecimalScan {
    assert(start < source.len);
    assert(std.ascii.isDigit(source[start]));

    var position = start;
    var nonzero = false;

    while (position < source.len) {
        const byte = source[position];

        if (std.ascii.isDigit(byte)) {
            if (byte != '0') nonzero = true;

            position += 1;

            continue;
        }

        if (byte == '_') {
            if (scan.byte_at(source, position + 1)) |next| {
                if (std.ascii.isDigit(next)) {
                    position += 1;

                    continue;
                }
            }

            return .{ .end = position, .fault = true, .nonzero = nonzero };
        }

        break;
    }

    return .{ .end = position, .fault = false, .nonzero = nonzero };
}

fn classify_decimal_number(source: []const u8, start: u32) MalformedReason {
    assert(start < source.len);
    assert(source.len <= std.math.maxInt(u32));

    var position = start;
    var is_float = source[start] == '.';
    var nonzero = false;

    if (!is_float) {
        const run = decimal_run_scan(source, position);
        if (run.fault) return .invalid_decimal_literal;

        position = run.end;
        nonzero = run.nonzero;
    }

    if (scan.byte_at(source, position) == '.') {
        is_float = true;
        position += 1;

        if (scan.byte_at(source, position)) |digit| {
            if (std.ascii.isDigit(digit)) {
                const frac = decimal_run_scan(source, position);
                if (frac.fault) return .invalid_decimal_literal;

                position = frac.end;
            }
        }
    }

    var bare_exponent = false;

    if (scan.byte_at(source, position)) |byte| {
        const is_exponent = byte == 'e' or byte == 'E';

        if (is_exponent) {
            const next = scan.byte_at(source, position + 1) orelse 0;
            const signed = next == '+' or next == '-';
            const digits = position + 1 + @intFromBool(signed);
            const has_digit = digits < source.len and std.ascii.isDigit(source[digits]);

            if (has_digit) {
                const exp = decimal_run_scan(source, digits);
                if (exp.fault) return .invalid_decimal_literal;

                is_float = true;
                position = exp.end;
            } else if (signed) {
                return .invalid_decimal_literal;
            } else {
                bare_exponent = true;
            }
        }
    }

    const imaginary_byte = scan.byte_at(source, position) orelse 0;
    const is_imaginary = imaginary_byte == 'j' or imaginary_byte == 'J';

    if (is_imaginary) is_float = true;

    const leading_zero = !is_float and !bare_exponent and source[start] == '0' and nonzero;
    if (leading_zero) return .leading_zeros_in_decimal;
    if (is_imaginary) return .invalid_imaginary_literal;
    return .invalid_decimal_literal;
}

fn classify_indent_error(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    index: usize,
) MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(index < tokens.len);
    assert(tokens.len == raw.len);

    const token = tokens[index];

    return classify_indent_measured(
        source,
        tokens,
        raw,
        token.offset,
        indent_measured(token.text(source)),
    );
}

fn classify_indent_measured(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    stop_offset: u32,
    found: Measured,
) MalformedReason {
    assert(tokens.len == raw.len);
    assert(stop_offset <= source.len);

    var columns: [depth_max]u32 = @splat(0);
    var alternates: [depth_max]u32 = @splat(0);
    var depth: u32 = 1;

    for (raw, tokens) |kind, token| {
        if (token.offset >= stop_offset) break;

        if (kind == .indent) {
            if (depth < depth_max) {
                const end = indent_end_of(source, token.offset);
                const measured = indent_measured(source[token.offset..end]);

                columns[depth] = measured.column;
                alternates[depth] = measured.alternate;
                depth += 1;
            }
        } else if (kind == .dedent) {
            if (depth > 1) depth -= 1;
        } else {}
    }

    if (found.column > columns[depth - 1]) {
        if (depth >= depth_max) return .indentation_too_deep;
        if (found.alternate <= alternates[depth - 1]) return .inconsistent_indentation;
    }

    for (0..depth) |level| {
        if (columns[level] == found.column) return .inconsistent_indentation;
    }

    return .unindent_mismatch;
}

fn classify_continued_indent_error(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    index: usize,
) ?MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(index < tokens.len);
    assert(tokens.len == raw.len);

    const offset = tokens[index].offset;
    if (offset == 0) return null;

    var previous = offset - 1;

    if (source[previous] == '\n') {
        if (previous == 0) return null;

        previous -= 1;
    }

    if (source[previous] == '\r') {
        if (previous == 0) return null;

        previous -= 1;
    }

    if (source[previous] != '\\') return null;

    const line_start_previous = recovery.line_start_of(source, previous);
    const indent_end_previous = indent_end_of(source, line_start_previous);
    if (indent_end_previous != previous) return null;

    return classify_indent_measured(
        source,
        tokens,
        raw,
        offset,
        indent_measured(source[line_start_previous..indent_end_previous]),
    );
}

fn literal_error_reason(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    diagnostic: Diagnostic,
    found: Kind,
    version: PythonVersion,
) ?MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(diagnostic.span.end() <= source.len);

    return switch (found) {
        .string_bytes => literal_bytes_reason(
            source,
            tokens,
            raw,
            diagnostic.span.offset,
            version,
        ),
        .string_plain => string_plain_literal_reason(
            source,
            tokens,
            raw,
            diagnostic.span.offset,
            version,
        ),
        .f_string_end => fstring_escape_reason(
            source,
            tokens,
            raw,
            diagnostic.span.offset,
            version,
        ),
        .f_string_start => template_mix_reason(source, tokens, raw, diagnostic.span),
        else => null,
    };
}

fn literal_bytes_reason(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    offset: u32,
    version: PythonVersion,
) ?MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(offset <= source.len);

    for (raw, tokens) |kind, token| {
        if (kind != .string_bytes) continue;
        if (offset < token.offset) continue;
        if (offset > token.end()) continue;

        const fault = escape.literal_fault_for(token.text(source), version) orelse continue;

        return switch (fault) {
            .non_ascii_bytes => .non_ascii_bytes,
            .escape => .invalid_bytes_escape,
        };
    }

    return null;
}

fn fstring_escape_reason(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    offset: u32,
    version: PythonVersion,
) ?MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(offset <= source.len);

    var depth: u32 = 0;

    for (raw, tokens) |kind, token| {
        if (token.offset > offset) break;

        switch (kind) {
            .f_string_start => depth += 1,
            .f_string_end => depth -|= 1,
            .f_string_middle => {
                if (depth > 0) {
                    if (escape.invalid_for(token.text(source), true, version) != null) {
                        return .invalid_string_escape;
                    }
                }
            },
            else => {},
        }
    }

    return null;
}

fn template_mix_reason(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    span: Span,
) ?MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(span.end() <= source.len);

    var has_template = false;
    var has_other = false;

    for (raw, tokens) |kind, token| {
        if (token.offset < span.offset) continue;
        if (token.offset >= span.end()) break;

        switch (kind) {
            .f_string_start => {
                if (std.mem.findAny(u8, token.text(source), "Tt")) |_| {
                    has_template = true;
                } else {
                    has_other = true;
                }
            },
            .string_bytes, .string_plain => has_other = true,
            else => {},
        }
    }

    const mixed = has_template and has_other;
    if (mixed) return .mixed_template_and_string;
    return null;
}

fn string_plain_literal_reason(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    offset: u32,
    version: PythonVersion,
) ?MalformedReason {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(offset <= source.len);

    var end_index: u32 = @intCast(tokens.len);

    for (tokens, 0..) |token, index| {
        if (token.offset > offset) {
            end_index = @intCast(index);

            break;
        }

        if (token.end() >= offset) {
            end_index = @intCast(index + 1);

            break;
        }
    }

    var cursor = end_index;
    var has_bytes = false;
    var has_text = false;

    while (cursor > 0) {
        cursor -= 1;

        const kind = raw[cursor];

        switch (kind) {
            .comment => continue,
            .string_bytes => has_bytes = true,
            .string_plain => {
                has_text = true;

                const fault = escape.literal_fault_for(tokens[cursor].text(source), version);
                if (fault == .escape) return .invalid_string_escape;
            },
            .f_string_start, .f_string_middle, .f_string_end => has_text = true,
            else => {
                const seen = has_bytes or has_text;
                if (seen) break;
                continue;
            },
        }
    }

    const mixed = has_bytes and has_text;
    if (mixed) return .mixed_bytes_and_string;
    return null;
}

fn error_token_index(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    offset: u32,
) ?usize {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(offset <= source.len);

    var touching: ?usize = null;

    for (raw, tokens, 0..) |kind, token, index| {
        if (kind != .error_token) continue;
        if (token.offset == offset) return index;

        const inside = token.offset < offset and offset < token.end();
        if (inside) return index;

        if (token.end() == offset) touching = index;
    }

    if (touching) |found| return found;

    const line_start = recovery.line_start_of(source, offset);
    const line_stop = recovery.line_end_of(source, offset);

    if (indent_error_on_line(source, tokens, raw, offset)) |found| return found;

    var nearest: ?usize = null;

    for (raw, tokens, 0..) |kind, token, index| {
        if (kind != .error_token) continue;
        if (token.offset < line_start) continue;
        if (token.offset > line_stop) break;

        nearest = index;

        if (token.offset >= offset) break;
    }

    return nearest;
}

fn indent_error_on_line(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    offset: u32,
) ?usize {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(offset <= source.len);

    const line_start = recovery.line_start_of(source, offset);

    for (raw, tokens, 0..) |kind, token, index| {
        if (token.offset > line_start) break;
        if (token.offset != line_start) continue;
        if (kind != .error_token) continue;
        if (token.length == 0) continue;
        if (all_indent_bytes(token.text(source))) return index;
    }

    return null;
}

fn token_at_offset(tokens: []const Token, offset: u32) ?usize {
    assert(tokens.len <= std.math.maxInt(u32));
    assert(offset < std.math.maxInt(u32));

    for (tokens, 0..) |token, index| {
        if (token.offset > offset) return null;
        if (token.offset != offset) continue;
        if (token.length > 0) return index;
    }

    return null;
}

fn fstring_depth_before(raw: []const Kind, stop: usize) u32 {
    assert(stop <= raw.len);

    var depth: u32 = 0;

    for (raw[0..stop]) |kind| {
        if (kind == .f_string_start) depth += 1;
        if (kind == .f_string_end) depth -|= 1;
    }

    assert(depth <= stop);

    return depth;
}

fn brackets_depth_before(raw: []const Kind, stop: usize) u32 {
    assert(stop <= raw.len);

    var depth: u32 = 0;

    for (raw[0..stop]) |kind| {
        switch (kind) {
            .brace_open, .bracket_open, .paren_open => depth += 1,
            .brace_close, .bracket_close, .paren_close => depth -|= 1,
            else => {},
        }
    }

    assert(depth <= stop);

    return depth;
}

fn is_unmatched_closer(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    offset: u32,
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);

    var stack: [brackets_max + 8]u8 = undefined;
    var count: u32 = 0;

    for (raw, tokens) |kind, token| {
        if (token.offset > offset) return false;

        switch (kind) {
            .brace_open, .bracket_open, .paren_open => {
                if (count < stack.len) {
                    stack[count] = source[token.offset];
                    count += 1;
                }
            },
            .brace_close, .bracket_close, .paren_close => {
                const expected: u8 = switch (kind) {
                    .paren_close => '(',
                    .bracket_close => '[',
                    .brace_close => '{',
                    else => unreachable,
                };
                const matched = count > 0 and stack[count - 1] == expected;

                if (token.offset == offset) return !matched;
                if (matched) count -= 1;
            },
            else => {},
        }
    }

    return false;
}

fn invalid_utf8_byte_near(source: []const u8, offset: u32) ?u8 {
    assert(offset <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (offset < source.len) {
        if (source[offset] >= 0x80) {
            if (unicode.decode(source, offset) == null) return source[offset];
        }
    }

    const start = recovery.line_start_of(source, offset);
    const stop = recovery.line_end_of(source, offset);
    var position = start;

    while (position < stop) {
        if (source[position] < 0x80) {
            position += 1;

            continue;
        }

        if (unicode.decode(source, position)) |scalar| {
            position += scalar.width;
        } else {
            return source[position];
        }
    }

    return null;
}

fn is_non_printable_scalar(scalar: u21) bool {
    return switch (scalar) {
        0x0000...0x001f,
        0x007f...0x009f,
        0x00ad,
        0x200b...0x200f,
        0x2028...0x202e,
        0x2060...0x206f,
        0xfeff,
        => true,
        else => false,
    };
}

fn is_string_token_text(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    const limit = @min(bytes.len, 2);
    var index: usize = 0;

    while (index < limit) : (index += 1) {
        if (!std.ascii.isAlphabetic(bytes[index])) break;
    }

    if (index >= bytes.len) return false;
    return is_quote(bytes[index]);
}

fn is_triple_token_text(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    const limit = @min(bytes.len, 2);
    var index: usize = 0;

    while (index < limit) : (index += 1) {
        if (!std.ascii.isAlphabetic(bytes[index])) break;
    }

    if (index + 3 > bytes.len) return false;

    const quote = bytes[index];
    return is_quote(quote) and bytes[index + 1] == quote and bytes[index + 2] == quote;
}

fn all_indent_bytes(bytes: []const u8) bool {
    assert(bytes.len > 0);
    assert(bytes.len <= std.math.maxInt(u32));

    for (bytes) |byte| {
        switch (byte) {
            ' ', '\t', form_feed => {},
            else => return false,
        }
    }

    return true;
}

fn indent_end_of(source: []const u8, start: u32) u32 {
    assert(start <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    var position = start;

    while (position < source.len) : (position += 1) {
        switch (source[position]) {
            ' ', '\t', form_feed => {},
            else => break,
        }
    }

    assert(position >= start);

    return position;
}

fn indent_measured(bytes: []const u8) Measured {
    assert(bytes.len <= std.math.maxInt(u32));

    var column: u32 = 0;
    var alternate: u32 = 0;

    for (bytes) |byte| {
        switch (byte) {
            ' ' => {
                column +|= 1;
                alternate +|= 1;
            },
            '\t' => {
                column +|= tab_columns - column % tab_columns;
                alternate +|= 1;
            },
            form_feed => {
                column = 0;
                alternate = 0;
            },
            else => break,
        }
    }

    assert(alternate <= column);

    return .{ .alternate = alternate, .column = column };
}

fn bracket_limit(version: PythonVersion) u32 {
    _ = version;

    return brackets_max;
}

fn encoding_mark(
    source: []const u8,
    tokens: *Tokens,
    offset: u32,
    version: PythonVersion,
) void {
    assert(offset < source.len);
    assert(source.len <= std.math.maxInt(u32));

    if (version.at_least(.py314)) return error_mark(tokens, offset);
    if (encoding.null_at(source)) |null_offset| return error_mark(tokens, null_offset);
    if (encoding.decodes_strictly(source, version)) return error_mark(tokens, offset);

    for (tokens.items.slice()) |*token| {
        if (token.kind == .comment) continue;
        if (std.unicode.utf8ValidateSlice(token.text(source))) continue;

        token.kind = Kind.token_kind(.error_token);
        token.code = Kind.error_token.to_u16();

        return;
    }
}

fn error_mark(tokens: *Tokens, offset: u32) void {
    assert(offset < std.math.maxInt(u32));

    const held = tokens.items.slice();
    const index = std.sort.partitionPoint(Token, held, offset, ends_at_or_before);

    assert(index <= held.len);

    if (index == held.len) return;
    if (held[index].offset > offset) return;

    held[index].kind = Kind.token_kind(.error_token);
    held[index].code = Kind.error_token.to_u16();
}

fn ends_at_or_before(offset: u32, token: Token) bool {
    assert(token.end() >= token.offset);

    return token.end() <= offset;
}

fn token_at(source: []const u8, offset: u32, version: PythonVersion) Token {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset < source.len);

    return token_at_with(source, offset, version, false);
}

fn token_at_with(
    source: []const u8,
    offset: u32,
    version: PythonVersion,
    barry_as_flufl: bool,
) Token {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset < source.len);

    const scanned = kind_at(source, offset, version, barry_as_flufl);

    assert(scanned.end > offset);
    assert(scanned.end <= source.len);
    assert(scanned.kind.is_token());

    return .{
        .offset = offset,
        .length = scanned.end - offset,
        .kind = Kind.token_kind(scanned.kind),
        .code = scanned.kind.to_u16(),
    };
}

fn kind_at(
    source: []const u8,
    offset: u32,
    version: PythonVersion,
    barry_as_flufl: bool,
) Scanned {
    assert(offset < source.len);

    return switch (source[offset]) {
        '#' => .{ .kind = .comment, .end = line_end(source, offset) },
        '"', '\'' => string_scanned(source, .{ .offset = offset, .quote = offset }, version),
        '0'...'9' => number_scanned(source, offset, version),
        '{' => .{ .kind = .brace_open, .end = offset + 1 },
        '}' => .{ .kind = .brace_close, .end = offset + 1 },
        '.' => dot_scanned(source, offset, version),
        else => if (is_identifier_start_at(source, offset, version))
            word_scanned(source, offset, version)
        else
            operator_scanned(source, offset, version, barry_as_flufl),
    };
}

fn is_identifier_start_at(source: []const u8, offset: u32, version: PythonVersion) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset <= source.len);

    if (offset == source.len) return false;

    const byte = source[offset];
    if (byte < 0x80) return primitives.is_identifier_start(byte);

    const scalar = unicode.decode(source, offset) orelse return false;
    return unicode_versions.is_start(scalar.value, version);
}

fn identifier_scan(source: []const u8, start: u32, version: PythonVersion) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(is_identifier_start_at(source, start, version));

    var offset = start;

    while (offset < source.len) {
        const byte = source[offset];

        if (byte < 0x80) {
            if (!scan.is_identifier_part(byte)) break;

            offset += 1;

            continue;
        }

        const scalar = unicode.decode(source, offset) orelse break;
        if (!unicode_versions.is_continue(scalar.value, version)) break;

        offset += scalar.width;
    }

    assert(offset > start);
    assert(offset <= source.len);

    return offset;
}

fn word_scanned(source: []const u8, offset: u32, version: PythonVersion) Scanned {
    assert(is_identifier_start_at(source, offset, version));

    const end = identifier_scan(source, offset, version);
    const word = source[offset..end];

    assert(end > offset);

    if (end < source.len) {
        if (is_quote(source[end])) {
            if (prefix_valid_for(word, version)) {
                return string_scanned(source, .{ .offset = offset, .quote = end }, version);
            }

            if (version.at_least(.py314)) {
                if (prefix_incompatible(word)) return .{ .kind = .error_token, .end = end };
            }
        }
    }

    if (keywords.get(word)) |kind| return .{ .kind = kind, .end = end };

    if (version == .py39) {
        if (std.mem.eql(u8, word, "__peg_parser__")) return .{ .kind = .error_token, .end = end };
    }

    if (version.at_least(.py313)) {
        if (identifier.is_constant(word)) return .{ .kind = .error_token, .end = end };
    }

    return .{ .kind = .identifier, .end = end };
}

fn string_scanned(source: []const u8, prefix: PrefixRange, version: PythonVersion) Scanned {
    assert(prefix.offset <= prefix.quote);
    assert(prefix.quote < source.len);
    assert(is_quote(source[prefix.quote]));

    if (interpolates(source, prefix)) {
        const named = std.mem.findAny(u8, source[prefix.offset..prefix.quote], "Rr") == null;
        const scanned = string_format_scan_detail(source, prefix.quote, named, version);

        assert(scanned.end > prefix.quote);

        if (scanned.interior) return .{ .kind = .string_format, .end = scanned.end };
        return .{ .kind = string_of(source[prefix.offset..scanned.end]), .end = scanned.end };
    }

    const end = string_python_scan(source, prefix.quote);

    assert(end > prefix.quote);

    return .{ .kind = string_of(source[prefix.offset..end]), .end = end };
}

fn string_of(bytes: []const u8) Kind {
    assert(bytes.len <= std.math.maxInt(u32));

    if (!scan.string_is_terminated(bytes, .escaped)) return .error_token;

    const prefix_end = std.mem.findAny(u8, bytes, "\"'") orelse bytes.len;
    const prefix = bytes[0..prefix_end];

    assert(prefix_end < bytes.len);

    for (prefix) |byte| {
        if (std.ascii.toLower(byte) == 'b') return .string_bytes;
    }

    for (prefix) |byte| {
        switch (std.ascii.toLower(byte)) {
            'f', 't' => return .string_format,
            else => {},
        }
    }

    return .string_plain;
}

fn number_scanned(source: []const u8, offset: u32, version: PythonVersion) Scanned {
    assert(offset < source.len);
    assert(std.ascii.isDigit(source[offset]));

    const end = number_python_scan(source, offset);
    const kind = number_of(source[offset..end], .{ .after = scan.byte_at(source, end) });
    const invalid = recovery.number_error_span(source, offset, version) != null;

    assert(end > offset);

    return .{ .kind = if (invalid) .error_token else kind, .end = end };
}

fn number_of(bytes: []const u8, options: struct { after: ?u8 }) Kind {
    assert(bytes.len > 0);

    if (bytes.len >= 2) {
        const radix = bytes[0..2];
        const digited = std.mem.findNone(u8, bytes[2..], "_") != null;

        const based: ?Kind = if (std.ascii.eqlIgnoreCase(radix, "0x"))
            .number_hexadecimal
        else if (std.ascii.eqlIgnoreCase(radix, "0o"))
            .number_octal
        else if (std.ascii.eqlIgnoreCase(radix, "0b"))
            .number_binary
        else
            null;

        if (based) |kind| return if (digited) kind else .error_token;
    }

    if (bytes.len > 0) {
        if (std.ascii.toLower(bytes[bytes.len - 1]) == 'j') return .number_complex;
    }

    for (bytes) |byte| {
        if (byte == '.') return .number_float;
        if (std.ascii.toLower(byte) == 'e') return .number_float;
    }

    const zero_led = bytes.len > 0 and bytes[0] == '0';

    if (zero_led) {
        const bare_exponent = options.after == 'e' or options.after == 'E';

        for (bytes) |byte| {
            const padding = byte == '0' or byte == '_';
            if (!padding) return if (bare_exponent) .number_float else .error_token;
        }
    }

    return .number_integer;
}

fn dot_scanned(source: []const u8, offset: u32, version: PythonVersion) Scanned {
    assert(offset < source.len);
    assert(source[offset] == '.');

    const end = offset + 1;
    const dot: Scanned = .{ .kind = .dot, .end = end };
    const next = scan.byte_at(source, end) orelse return dot;

    if (next == '.') {
        if (scan.byte_at(source, end + 1) == '.') return .{ .kind = .ellipsis, .end = end + 2 };
    }

    if (!std.ascii.isDigit(next)) return dot;

    const digits = digits_scan(source, end, std.ascii.isDigit);
    const stop = imaginary_scan(source, exponent_scan(source, digits));
    const kind = number_of(source[offset..stop], .{ .after = null });
    const invalid = recovery.number_error_span(source, offset, version) != null;

    assert(stop > end);

    return .{ .kind = if (invalid) .error_token else kind, .end = stop };
}

fn operator_scanned(
    source: []const u8,
    offset: u32,
    version: PythonVersion,
    barry_as_flufl: bool,
) Scanned {
    assert(offset < source.len);

    const operator = scan.punctuation_of(source, offset);
    const end = offset + operator.length;

    assert(operator.length > 0);
    assert(operator.length <= operator_width_max or source[offset] >= 0x80);

    if (operator.length == 1) {
        const next = scan.byte_at(source, end);

        for (pairs) |pair| {
            if (pair.first != source[offset]) continue;
            if (next != pair.second) continue;

            if (diamond_splits(source, end, pair.kind, version, barry_as_flufl)) break;

            return .{ .kind = pair.kind, .end = end + 1 };
        }
    }

    if (operators.get(source[offset..end])) |kind| {
        assert(kind.is_token());

        return .{ .kind = kind, .end = end };
    }

    var short = operator.length;

    while (short > 1) {
        short -= 1;

        if (operators.get(source[offset .. offset + short])) |kind| {
            assert(kind.is_token());

            return .{ .kind = kind, .end = offset + short };
        }
    }

    return .{ .kind = .error_token, .end = end };
}

fn diamond_splits(
    source: []const u8,
    end: u32,
    kind: Kind,
    version: PythonVersion,
    barry_as_flufl: bool,
) bool {
    assert(end <= source.len);
    assert(kind.is_token());

    if (kind != .not_equal) return false;
    if (!version.at_least(.py315)) return false;
    if (barry_as_flufl) return false;

    const after = scan.byte_at(source, end + 1) orelse return false;
    return after == '>' or after == '=';
}

fn prefix_valid_for(prefix: []const u8, version: PythonVersion) bool {
    assert(prefix.len > 0);
    assert(prefix.len <= std.math.maxInt(u32));

    if (prefix.len > prefix_length_max) return false;

    if (prefix.len == 1) {
        return switch (std.ascii.toLower(prefix[0])) {
            'b', 'f', 'r', 'u' => true,
            't' => version.at_least(.py314),
            else => false,
        };
    }

    const first = std.ascii.toLower(prefix[0]);
    const second = std.ascii.toLower(prefix[1]);
    const other = if (first == 'r') second else if (second == 'r') first else return false;

    return switch (other) {
        'b', 'f' => true,
        't' => version.at_least(.py314),
        else => false,
    };
}

fn prefix_incompatible(word: []const u8) bool {
    assert(word.len > 0);
    assert(word.len <= std.math.maxInt(u32));

    if (word.len < 2) return false;
    if (word.len > 5) return false;

    var seen: u8 = 0;

    for (word) |byte| {
        const bit: u8 = switch (std.ascii.toLower(byte)) {
            'b' => 1 << 0,
            'f' => 1 << 1,
            'r' => 1 << 2,
            't' => 1 << 3,
            'u' => 1 << 4,
            else => return false,
        };

        if (seen & bit != 0) return false;

        seen |= bit;
    }

    return true;
}

fn interpolates(source: []const u8, prefix: PrefixRange) bool {
    assert(prefix.offset <= prefix.quote);
    assert(prefix.quote - prefix.offset <= prefix_length_max);
    assert(source.len <= std.math.maxInt(u32));

    for (source[prefix.offset..prefix.quote]) |byte| {
        switch (std.ascii.toLower(byte)) {
            'f', 't' => return true,
            else => {},
        }
    }

    return false;
}

fn number_python_scan(source: []const u8, start: u32) u32 {
    assert(start < source.len);
    assert(std.ascii.isDigit(source[start]));

    if (source[start] == '0') {
        if (number_python_based(source, start)) |end| return end;
    }

    var offset = digits_scan(source, start, std.ascii.isDigit);

    if (scan.byte_at(source, offset) == '.') {
        offset = digits_scan(source, offset + 1, std.ascii.isDigit);
    }

    offset = imaginary_scan(source, exponent_scan(source, offset));

    assert(offset > start);
    assert(offset <= source.len);

    return offset;
}

fn number_python_based(source: []const u8, start: u32) ?u32 {
    assert(start < source.len);
    assert(source[start] == '0');

    const mark = scan.byte_at(source, start + 1) orelse return null;
    const prefixed = start + 2;
    const digits = if (scan.byte_at(source, prefixed) == '_') prefixed + 1 else prefixed;

    const end = switch (mark) {
        'b', 'B' => digits_scan(source, digits, is_binary_digit),
        'o', 'O' => digits_scan(source, digits, is_octal_digit),
        'x', 'X' => digits_scan(source, digits, std.ascii.isHex),
        else => return null,
    };

    assert(end >= digits);

    return end;
}

fn is_binary_digit(byte: u8) bool {
    return byte == '0' or byte == '1';
}

fn is_octal_digit(byte: u8) bool {
    return switch (byte) {
        '0'...'7' => true,
        else => false,
    };
}

fn exponent_scan(source: []const u8, start: u32) u32 {
    assert(start <= source.len);

    const mark = scan.byte_at(source, start) orelse return start;
    if (std.ascii.toLower(mark) != 'e') return start;

    const sign = scan.byte_at(source, start + 1);
    const signed = sign == '+' or sign == '-';
    const digits = start + 1 + @intFromBool(signed);
    const end = digits_scan(source, digits, std.ascii.isDigit);

    assert(end >= digits);

    if (end == digits) return start;
    return end;
}

fn imaginary_scan(source: []const u8, start: u32) u32 {
    assert(start > 0);
    assert(start <= source.len);

    const byte = scan.byte_at(source, start) orelse return start;
    if (std.ascii.toLower(byte) != 'j') return start;
    assert(start + 1 <= source.len);

    return start + 1;
}

fn digits_scan(source: []const u8, start: u32, comptime is_digit: fn (u8) bool) u32 {
    assert(start <= source.len);

    var offset = start;

    while (offset < source.len) {
        if (is_digit(source[offset])) {
            offset += 1;

            continue;
        }

        if (source[offset] != '_') break;
        if (offset == start) break;

        const next = scan.byte_at(source, offset + 1) orelse break;
        if (!is_digit(next)) break;

        offset += 2;
    }

    assert(offset >= start);
    assert(offset <= source.len);

    return offset;
}

fn string_format_scan(
    source: []const u8,
    start: u32,
    named: bool,
    version: PythonVersion,
) u32 {
    assert(start < source.len);
    assert(is_quote(source[start]));

    return string_format_scan_detail(source, start, named, version).end;
}

fn string_format_scan_detail(
    source: []const u8,
    start: u32,
    named: bool,
    version: PythonVersion,
) FormatScan {
    assert(start < source.len);
    assert(is_quote(source[start]));

    if (!version.at_least(.py312)) {
        return .{ .end = string_python_scan(source, start), .interior = false };
    }

    const width: u32 = if (is_triple(source, start)) 3 else 1;

    var extent: Extent = .{
        .depth = 0,
        .offset = start + width,
        .single_rbrace = false,
        .source = source,
        .stack = @splat(.empty),
        .version = version,
    };

    const opened = extent.open(.{
        .brackets = 0,
        .escaped = false,
        .mode = .body,
        .named = named,
        .quote = source[start],
        .specification_broken = false,
        .width = width,
    });

    assert(opened);

    for (0..source.len) |_| {
        if (extent.offset >= source.len) break;

        const ended = switch (extent.top().mode) {
            .body, .specification => extent.step_text(),
            .expression => extent.step_expression(),
            .field => extent.step_field(),
        };

        if (ended) |end| {
            return .{
                .end = end,
                .interior = version.at_least(.py312) and
                    (extent.depth > 1 or extent.single_rbrace),
            };
        }
    }

    assert(extent.offset == source.len);

    return .{
        .end = extent.offset,
        .interior = version.at_least(.py312) and (extent.depth > 1 or extent.single_rbrace),
    };
}

fn expression_comment_end(
    source: []const u8,
    offset: u32,
    delimiter: QuoteDelimiter,
    version: PythonVersion,
) u32 {
    assert(offset < source.len);
    assert(source[offset] == '#');
    assert(is_quote(delimiter.quote));
    assert(delimiter.width == 1 or delimiter.width == 3);

    const eol = line_end(source, offset);
    if (version.at_least(.py312)) return eol;

    var position = offset + 1;

    while (position < eol) : (position += 1) {
        if (source[position] == '}') return position;
        if (closes(source, position, delimiter)) return position;
    }

    return eol;
}

fn named_escape_end(source: []const u8, offset: u32, delimiter: QuoteDelimiter) ?u32 {
    assert(offset < source.len);
    assert(source[offset] == '\\');
    assert(is_quote(delimiter.quote));
    assert(delimiter.width == 1 or delimiter.width == 3);

    if (scan.byte_at(source, offset + 1) != 'N') return null;
    if (scan.byte_at(source, offset + 2) != '{') return null;

    var position = offset + 3;

    while (position < source.len) {
        const byte = source[position];

        if (byte == '}') {
            assert(position + 1 <= source.len);

            return position + 1;
        }

        if (closes(source, position, delimiter)) return position;

        if (delimiter.width == 1) {
            if (scan.line_break_width(source, position) > 0) return position;
        }

        if (byte == '\\') {
            position += escape_width(source, position);

            continue;
        }

        position += 1;
    }

    assert(position <= source.len);

    return position;
}

fn escape_width(source: []const u8, offset: u32) u32 {
    assert(offset < source.len);
    assert(source[offset] == '\\');

    const escaped = scan.byte_at(source, offset + 1) orelse return 1;

    const width: u32 = switch (escaped) {
        '{', '}' => 1,
        '\r' => if (scan.byte_at(source, offset + 2) == '\n') 3 else 2,
        else => 2,
    };

    assert(width >= 1);
    assert(width <= 3);

    return width;
}

fn is_doubled_brace(source: []const u8, offset: u32) bool {
    assert(offset < source.len);

    const byte = source[offset];

    return switch (byte) {
        '{', '}' => scan.byte_at(source, offset + 1) == byte,
        else => false,
    };
}

fn string_python_scan(source: []const u8, start: u32) u32 {
    assert(start < source.len);
    assert(is_quote(source[start]));

    const quote = source[start];
    if (!is_triple(source, start)) return primitives.string_scan_continued(source, start, quote);

    var offset = start + 3;

    while (source.len - offset >= 3) {
        if (source[offset] == '\\') {
            offset += 2;

            continue;
        }

        if (closes(source, offset, .{ .quote = quote, .width = 3 })) {
            assert(offset + 3 <= source.len);

            return offset + 3;
        }

        offset += 1;
    }

    assert(offset <= source.len);

    return @intCast(source.len);
}

fn is_triple(source: []const u8, start: u32) bool {
    assert(start < source.len);
    assert(is_quote(source[start]));

    return closes(source, start, .{ .quote = source[start], .width = 3 });
}

fn closes(source: []const u8, offset: u32, delimiter: QuoteDelimiter) bool {
    assert(offset <= source.len);
    assert(delimiter.width == 1 or delimiter.width == 3);
    assert(delimiter.quote == '"' or delimiter.quote == '\'');

    if (source.len - offset < delimiter.width) return false;

    return std.mem.allEqual(u8, source[offset..][0..delimiter.width], delimiter.quote);
}

fn is_quote(byte: u8) bool {
    return byte == '"' or byte == '\'';
}

fn line_end(source: []const u8, start: u32) u32 {
    assert(start <= source.len);

    const end: u32 = @intCast(std.mem.findAnyPos(u8, source, start, "\n\r") orelse source.len);

    assert(end >= start);
    assert(end <= source.len);

    return end;
}

fn line_skip(source: []const u8, end: u32) u32 {
    assert(end <= source.len);

    const skipped = end + scan.line_break_width(source, end);

    assert(skipped <= source.len);
    if (end < source.len) assert(skipped > end);

    return skipped;
}

fn interpolate(
    source: []const u8,
    span: Span,
    tokens: *Tokens,
    brackets: u32,
    version: PythonVersion,
    barry_as_flufl: bool,
) error{Truncated}!void {
    assert(span.end() <= source.len);
    assert(span.length > 0);
    assert(brackets <= source.len);

    var scanner: Interpolation = .{
        .barry_as_flufl = barry_as_flufl,
        .brackets = brackets,
        .depth = 0,
        .limit = span.end(),
        .offset = span.offset,
        .source = source,
        .stack = @splat(.empty),
        .tokens = tokens,
        .version = version,
    };

    try scanner.run();

    assert(scanner.offset == scanner.limit);
}

fn quote_in(source: []const u8, range: OffsetRange) u32 {
    assert(range.start < range.end);
    assert(range.end <= source.len);

    var position = range.start;

    while (position < range.end) : (position += 1) {
        if (is_quote(source[position])) return position;
    }

    return range.start;
}

fn is_format(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    const quote = std.mem.findAny(u8, bytes, "\"'") orelse bytes.len;

    assert(quote <= bytes.len);

    for (bytes[0..quote]) |byte| {
        switch (std.ascii.toLower(byte)) {
            'f', 't' => return true,
            else => {},
        }
    }

    return false;
}

fn blank_skip(source: []const u8, range: OffsetRange) u32 {
    assert(range.start <= range.end);
    assert(range.end <= source.len);

    var offset = range.start;

    while (offset < range.end) {
        if (is_blank(source[offset])) {
            offset += 1;

            continue;
        }

        if (source[offset] != '\\') break;

        const joined = scan.line_break_width(source, offset + 1);
        if (joined == 0) break;
        if (offset + 1 + joined > range.end) break;

        offset += 1 + joined;
    }

    assert(offset >= range.start);
    assert(offset <= range.end);

    return offset;
}

fn is_blank(byte: u8) bool {
    const blank = switch (byte) {
        '\t', '\n', 0x0c, '\r', ' ' => true,
        else => false,
    };

    if (blank) assert(byte <= ' ');

    return blank;
}

fn expression_end(
    source: []const u8,
    range: OffsetRange,
    version: PythonVersion,
    barry_as_flufl: bool,
) u32 {
    assert(range.start <= range.end);
    assert(range.end <= source.len);

    var offset = range.start;
    var depth: u32 = 0;

    for (0..range.end - range.start) |_| {
        offset = blank_skip(source, .{ .end = range.end, .start = offset });

        if (offset >= range.end) return range.end;

        const token = token_at_with(source, offset, version, barry_as_flufl);
        var end = @max(@min(token.end(), range.end), offset + 1);

        if (token.exact_kind(Kind) == .comment) {
            if (!version.at_least(.py312)) {
                const close = std.mem.findScalarPos(u8, source[0..end], offset + 1, '}');
                if (close) |at| end = @intCast(at);
            }
        }

        const text = source[offset..end];

        if (depth == 0) {
            if (text[0] == ':') return offset;

            if (text.len == 1) {
                switch (text[0]) {
                    '}', '!', '=' => return offset,
                    else => {},
                }
            }
        }

        if (text.len == 1) {
            switch (text[0]) {
                '(', '[', '{' => depth += 1,
                ')', ']', '}' => depth -|= 1,
                else => {},
            }
        }

        offset = end;
    }

    return range.end;
}

fn text_end(source: []const u8, range: OffsetRange, options: TextEnd) u32 {
    assert(range.start <= source.len);
    assert(range.end <= source.len);
    assert(is_quote(options.quote));

    const delimiter: QuoteDelimiter = .{ .quote = options.quote, .width = options.width };
    var offset = range.start;

    while (offset < range.end) {
        const byte = source[offset];

        switch (byte) {
            '\\' => {
                const name_end = if (options.named)
                    named_escape_end(source, offset, delimiter)
                else
                    null;
                const escaped = @min(offset + escape_width(source, offset), range.end);

                offset = if (name_end) |end| @min(end, range.end) else escaped;

                continue;
            },
            '{', '}' => {
                if (options.specification) {
                    const escaped = options.escaped and byte == '{';
                    if (!escaped) return offset;
                }

                const next = scan.byte_at(source, offset + 1);
                if (next != byte) return offset;

                offset += 2;

                continue;
            },
            else => {},
        }

        if (options.stop_line_break) {
            if (scan.line_break_width(source, offset) > 0) return offset;
        }

        if (byte == delimiter.quote) {
            if (closes(source, offset, delimiter)) return offset;
        }

        offset += 1;
    }

    return @max(@min(offset, range.end), range.start);
}

test "a format string ends at its own quote and not an interior one" {
    try std.testing.expectEqual(7, string_format_scan("\"a{b}c\"x", 0, true, .py314));
    try std.testing.expectEqual(14, string_format_scan("\"a{b!r:>{w}}c\"", 0, true, .py314));
    try std.testing.expectEqual(7, string_format_scan("\"{'x'}\"y", 0, true, .py314));
    try std.testing.expectEqual(7, string_format_scan("\"{{a}}\"", 0, true, .py314));
    try std.testing.expectEqual(6, string_format_scan("\"a\\\"b\"", 0, true, .py314));
    try std.testing.expectEqual(2, string_format_scan("\"a\nb", 0, true, .py314));
    try std.testing.expectEqual(9, string_format_scan("\"\"\"a\nb\"\"\"c", 0, true, .py314));
    try std.testing.expectEqual(2, string_format_scan("\"a", 0, true, .py314));
    try std.testing.expectEqual(2, string_format_scan("''", 0, true, .py314));
}

test "the scan steps by two and not by double" {
    try std.testing.expectEqual(2, string_format_scan("''x'", 0, true, .py314));
    try std.testing.expectEqual(8, string_format_scan("\"abc\\\"d\"XY", 0, true, .py314));
    try std.testing.expectEqual(8, string_format_scan("\"a{{b}}\"XY", 0, true, .py314));
}

const Case = struct {
    word: []const u8,
    source: []const u8,
    kind: Token.Kind,
};

const keyword_cases = [_]Case{
    .{
        .word = "False",
        .source = "value = False\n",
        .kind = .identifier,
    },
    .{
        .word = "None",
        .source = "value = None\n",
        .kind = .identifier,
    },
    .{
        .word = "True",
        .source = "value = True\n",
        .kind = .identifier,
    },
    .{
        .word = "and",
        .source = "value = first and second\n",
        .kind = .{ .punctuation = .ampersand_double },
    },
    .{
        .word = "as",
        .source = "import os as system\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "assert",
        .source = "def f(value):\n    assert value\n",
        .kind = .{ .keyword = .assert },
    },
    .{
        .word = "async",
        .source = "async def f():\n    pass\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "await",
        .source = "async def f(task):\n    await task\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "break",
        .source = "for index in range(4):\n    break\n",
        .kind = .{ .keyword = .@"break" },
    },
    .{
        .word = "class",
        .source = "class Store:\n    pass\n",
        .kind = .{ .keyword = .@"struct" },
    },
    .{
        .word = "continue",
        .source = "for index in range(4):\n    continue\n",
        .kind = .{ .keyword = .@"continue" },
    },
    .{
        .word = "def",
        .source = "def f():\n    pass\n",
        .kind = .{ .keyword = .function },
    },
    .{
        .word = "del",
        .source = "def f(values):\n    del values[0]\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "elif",
        .source = "if first:\n    pass\nelif second:\n    pass\n",
        .kind = .{ .keyword = .branch_else },
    },
    .{
        .word = "else",
        .source = "if first:\n    pass\nelse:\n    pass\n",
        .kind = .{ .keyword = .branch_else },
    },
    .{
        .word = "except",
        .source = "try:\n    pass\nexcept OSError:\n    pass\n",
        .kind = .{ .keyword = .except },
    },
    .{
        .word = "finally",
        .source = "try:\n    pass\nfinally:\n    pass\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "for",
        .source = "for index in range(4):\n    pass\n",
        .kind = .{ .keyword = .loop },
    },
    .{
        .word = "from",
        .source = "from os import path\n",
        .kind = .{ .keyword = .import },
    },
    .{
        .word = "global",
        .source = "def f():\n    global count\n",
        .kind = .{ .keyword = .global },
    },
    .{
        .word = "if",
        .source = "if first:\n    pass\n",
        .kind = .{ .keyword = .branch },
    },
    .{
        .word = "import",
        .source = "import os\n",
        .kind = .{ .keyword = .import },
    },
    .{
        .word = "in",
        .source = "for index in range(4):\n    pass\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "is",
        .source = "value = first is second\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "lambda",
        .source = "increment = lambda value: value + 1\n",
        .kind = .{ .keyword = .lambda },
    },
    .{
        .word = "nonlocal",
        .source = "def outer():\n    count = 0\n\n    def inner():\n        nonlocal count\n",
        .kind = .{ .keyword = .global },
    },
    .{
        .word = "not",
        .source = "value = not first\n",
        .kind = .{ .punctuation = .bang },
    },
    .{
        .word = "or",
        .source = "value = first or second\n",
        .kind = .{ .punctuation = .bar_double },
    },
    .{
        .word = "pass",
        .source = "def f():\n    pass\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "raise",
        .source = "def f():\n    raise OSError\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "return",
        .source = "def f():\n    return 0\n",
        .kind = .{ .keyword = .@"return" },
    },
    .{
        .word = "try",
        .source = "try:\n    pass\nexcept OSError:\n    pass\n",
        .kind = .{ .keyword = .@"try" },
    },
    .{
        .word = "while",
        .source = "while first:\n    pass\n",
        .kind = .{ .keyword = .loop },
    },
    .{
        .word = "with",
        .source = "with open(path) as handle:\n    pass\n",
        .kind = .{ .keyword = .other },
    },
    .{
        .word = "yield",
        .source = "def f():\n    yield 0\n",
        .kind = .{ .keyword = .other },
    },
};

const soft_keyword_cases = [_]Case{
    .{
        .word = "_",
        .source = "match value:\n    case _:\n        pass\n",
        .kind = .identifier,
    },
    .{
        .word = "case",
        .source = "match value:\n    case 1:\n        pass\n",
        .kind = .identifier,
    },
    .{
        .word = "match",
        .source = "match value:\n    case 1:\n        pass\n",
        .kind = .identifier,
    },
    .{
        .word = "type",
        .source = "type Count = int\n",
        .kind = .identifier,
    },
};

const punctuation_cases = [_]Case{
    .{
        .word = "!=",
        .source = "value = first != second\n",
        .kind = .{ .punctuation = .not_equal },
    },
    .{
        .word = "(",
        .source = "def f():\n    pass\n",
        .kind = .{ .punctuation = .paren_open },
    },
    .{
        .word = ")",
        .source = "def f():\n    pass\n",
        .kind = .{ .punctuation = .paren_close },
    },
    .{
        .word = "*",
        .source = "value = first * second\n",
        .kind = .{ .punctuation = .star },
    },
    .{
        .word = "+",
        .source = "value = first + second\n",
        .kind = .{ .punctuation = .other },
    },
    .{
        .word = ",",
        .source = "def f(first, second):\n    pass\n",
        .kind = .{ .punctuation = .comma },
    },
    .{
        .word = "-",
        .source = "value = first - second\n",
        .kind = .{ .punctuation = .other },
    },
    .{
        .word = "->",
        .source = "def f() -> int:\n    return 0\n",
        .kind = .{ .punctuation = .arrow },
    },
    .{
        .word = ".",
        .source = "value = os.path\n",
        .kind = .{ .punctuation = .dot },
    },
    .{
        .word = "/",
        .source = "value = first / second\n",
        .kind = .{ .punctuation = .slash },
    },
    .{
        .word = ":",
        .source = "def f():\n    pass\n",
        .kind = .{ .punctuation = .colon },
    },
    .{
        .word = ";",
        .source = "value = 1; count = 2\n",
        .kind = .{ .punctuation = .semicolon },
    },
    .{
        .word = "<",
        .source = "value = first < second\n",
        .kind = .{ .punctuation = .less },
    },
    .{
        .word = "<=",
        .source = "value = first <= second\n",
        .kind = .{ .punctuation = .less_equal },
    },
    .{
        .word = "=",
        .source = "value = 1\n",
        .kind = .{ .punctuation = .assign },
    },
    .{
        .word = "==",
        .source = "value = first == second\n",
        .kind = .{ .punctuation = .equal },
    },
    .{
        .word = ">",
        .source = "value = first > second\n",
        .kind = .{ .punctuation = .greater },
    },
    .{
        .word = ">=",
        .source = "value = first >= second\n",
        .kind = .{ .punctuation = .greater_equal },
    },
    .{
        .word = "@",
        .source = "@decorator\ndef f():\n    pass\n",
        .kind = .{ .punctuation = .other },
    },
    .{
        .word = "[",
        .source = "value = values[0]\n",
        .kind = .{ .punctuation = .bracket_open },
    },
    .{
        .word = "]",
        .source = "value = values[0]\n",
        .kind = .{ .punctuation = .bracket_close },
    },
    .{
        .word = "^",
        .source = "value = first ^ second\n",
        .kind = .{ .punctuation = .other },
    },
    .{
        .word = "{",
        .source = "value = {}\n",
        .kind = .{ .punctuation = .bracket_open },
    },
    .{
        .word = "|",
        .source = "value = first | second\n",
        .kind = .{ .punctuation = .other },
    },
    .{
        .word = "}",
        .source = "value = {}\n",
        .kind = .{ .punctuation = .bracket_close },
    },
    .{
        .word = "~",
        .source = "value = ~first\n",
        .kind = .{ .punctuation = .other },
    },
};

test "every keyword of the specification lexes to its kind" {
    try std.testing.expectEqual(35, keyword_cases.len);

    for (keyword_cases) |case| {
        try expect_kind(.python, &.{ .source = case.source, .word = case.word }, case.kind);
    }
}

test "every soft keyword of the specification lexes to its kind" {
    try std.testing.expectEqual(4, soft_keyword_cases.len);

    for (soft_keyword_cases) |case| {
        try expect_kind(.python, &.{ .source = case.source, .word = case.word }, case.kind);
    }
}

test "a number ends where the python grammar ends it" {
    const cases = [_]struct { []const u8, u32 }{
        .{ "1", 1 },
        .{ "0", 1 },
        .{ "1_000_000", 9 },
        .{ "1_", 1 },
        .{ "1.5", 3 },
        .{ "1.", 2 },
        .{ "1..real", 2 },
        .{ "1.e5", 4 },
        .{ "1e5", 3 },
        .{ "1e+9", 4 },
        .{ "1e-9", 4 },
        .{ "1e", 1 },
        .{ "1e+", 1 },
        .{ "1j", 2 },
        .{ "1.5j", 4 },
        .{ "0x1f", 4 },
        .{ "0XCAFE", 6 },
        .{ "0b1010", 6 },
        .{ "0o777", 5 },
        .{ "0x", 2 },
        .{ "0b2", 2 },
        .{ "0or", 2 },
        .{ "0b_", 3 },
        .{ "1if", 1 },
        .{ "1and", 1 },
        .{ "1syntax_error", 1 },
    };

    for (cases) |case| {
        try std.testing.expectEqual(case[1], number_python_scan(case[0], 0));
    }
}

test "a base prefix without a digit is an error token" {
    const sources = [_][]const u8{ "x = 0or 1\n", "x = 0x\n", "x = 0b_\n" };

    for (sources) |source| {
        var lexed = try Lexed.init(.python, source);
        defer lexed.deinit();

        try std.testing.expectEqual(Kind.error_token, lexed.token(2).exact_kind(Kind).?);
    }
}

test "a word behind a number lexes as its own token" {
    var lexed = try Lexed.init(.python, "1syntax_error\n");
    defer lexed.deinit();

    try std.testing.expectEqualStrings("1", lexed.text_at(0));
    try std.testing.expectEqualStrings("syntax_error", lexed.text_at(1));
}

test "a two character operator lexes as one token" {
    const cases = [_]struct { []const u8, []const u8, Kind }{
        .{ "value = first ** second\n", "**", .star_star },
        .{ "value = first // second\n", "//", .slash_slash },
        .{ "if (value := read()) > 0:\n    pass\n", ":=", .colon_equal },
        .{ "value = first << second\n", "<<", .less_less },
        .{ "value = first >> second\n", ">>", .greater_greater },
        .{ "value @= second\n", "@=", .at_equal },
        .{ "value = ...\n", "...", .ellipsis },
        .{ "value **= second\n", "**=", .star_star_equal },
    };

    for (cases) |case| {
        var lexed = try Lexed.init(.python, case[0]);
        defer lexed.deinit();

        const index = word_index(&lexed, case[1]).?;

        try std.testing.expectEqual(case[2], lexed.token(index).exact_kind(Kind).?);
    }
}

test "every token carries the code of its kind" {
    const source = "def f(value: int = 1) -> int:\n    return value // 2  # half\n";
    var lexed = try Lexed.init(.python, source);
    defer lexed.deinit();

    for (lexed.tokens.slice()) |token| {
        const kind = token.exact_kind(Kind).?;

        try std.testing.expect(kind.is_token());
        try std.testing.expectEqual(Kind.token_kind(kind), token.kind);
    }

    try std.testing.expectEqual(Kind.def_keyword, lexed.token(0).exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.indent, lexed.token(13).exact_kind(Kind).?);
}

test "a number lexes to the kind of its shape" {
    const cases = [_]struct { []const u8, []const u8, Kind }{
        .{ "value = 12\n", "12", .number_integer },
        .{ "value = 1.\n", "1.", .number_float },
        .{ "value = .5\n", ".5", .number_float },
        .{ "value = 1.5e3\n", "1.5e3", .number_float },
        .{ "value = 0x1F\n", "0x1F", .number_hexadecimal },
        .{ "value = 0o17\n", "0o17", .number_octal },
        .{ "value = 0b11\n", "0b11", .number_binary },
        .{ "value = 0x_1F\n", "0x_1F", .number_hexadecimal },
        .{ "value = 0o_1_7\n", "0o_1_7", .number_octal },
        .{ "value = 0b_1\n", "0b_1", .number_binary },
        .{ "value = 0_0\n", "0_0", .number_integer },
        .{ "value = 01\n", "01", .error_token },
        .{ "value = 01.5\n", "01.5", .number_float },
        .{ "value = 2j\n", "2j", .number_complex },
    };

    for (cases) |case| {
        var lexed = try Lexed.init(.python, case[0]);
        defer lexed.deinit();

        const index = word_index(&lexed, case[1]).?;

        try std.testing.expectEqual(case[2], lexed.token(index).exact_kind(Kind).?);
    }
}

test "a format string lexes into its pieces" {
    const source = "f'a{b!r:>{w}}c'";
    var lexed = try Lexed.init(.python, source);
    defer lexed.deinit();

    const expected = [_]Kind{
        .f_string_start,
        .f_string_middle,
        .brace_open,
        .identifier,
        .bang,
        .identifier,
        .colon,
        .f_string_middle,
        .brace_open,
        .identifier,
        .brace_close,
        .brace_close,
        .f_string_middle,
        .f_string_end,
    };

    try std.testing.expectEqual(expected.len, lexed.tokens.count());

    for (expected, lexed.tokens.slice()) |kind, token| {
        try std.testing.expectEqual(kind, token.exact_kind(Kind).?);
        try std.testing.expectEqual(Kind.token_kind(kind), token.kind);
    }

    try std.testing.expectEqual(source.len, lexed.tokens.end_previous);
}

test "a nested format string lexes inside its field" {
    const source = "f\"{f'{x}'}\"\n";
    var lexed = try Lexed.init(.python, source);
    defer lexed.deinit();

    const expected = [_]Kind{
        .f_string_start,
        .brace_open,
        .f_string_start,
        .brace_open,
        .identifier,
        .brace_close,
        .f_string_end,
        .brace_close,
        .f_string_end,
        .newline,
    };

    try std.testing.expectEqual(expected.len, lexed.tokens.count());

    for (expected, lexed.tokens.slice()) |kind, token| {
        try std.testing.expectEqual(kind, token.exact_kind(Kind).?);
    }
}

test "a nested format string cut by its parent's end stays inside the parent" {
    const source = "f\"{#\"\"\"\nf\"\"\"}\"\"\"";
    var lexed = try Lexed.init(.python, source);
    defer lexed.deinit();

    const tokens = lexed.tokens.slice();

    try std.testing.expect(tokens.len > 0);

    for (tokens) |token| {
        try std.testing.expect(token.end() <= source.len);
    }
}

test "an unterminated format string is one error token" {
    var lexed = try Lexed.init(.python, "value = f\"{a}\n");
    defer lexed.deinit();

    try std.testing.expectEqual(Kind.error_token, lexed.token(2).exact_kind(Kind).?);
}

fn word_index(lexed: *const Lexed, word: []const u8) ?u32 {
    assert(word.len > 0);

    for (lexed.tokens.slice(), 0..) |held, index| {
        if (std.mem.eql(u8, held.text(lexed.source), word)) {
            assert(index < lexed.tokens.slice().len);

            return @intCast(index);
        }
    }

    return null;
}

test "a backslash joins the next line" {
    var lexed = try Lexed.init(.python, "value = 1 + \\\n    2\n");
    defer lexed.deinit();

    try std.testing.expectEqual(1, lexed.count_of(.newline));
}

test "a backslash before anything else is punctuation" {
    var plain = try Lexed.init(.python, "value = 1\n");
    defer plain.deinit();

    var joined = try Lexed.init(.python, "value = 1 + \\\n    2\n");
    defer joined.deinit();

    try std.testing.expect(joined.tokens.count() > plain.tokens.count());
}

test "a windows continuation joins its line" {
    const windows = "def f():\r\n    value = 1 + \\\r\n        2\r\n    return value\r\n";
    const unix = "def f():\n    value = 1 + \\\n        2\n    return value\n";

    try std.testing.expectEqual(try structure_of(unix), try structure_of(windows));
}

const Structure = struct {
    block_start_count: u32,
    block_end_count: u32,
    newline_count: u32,
};

fn structure_of(source: []const u8) !Structure {
    assert(source.len <= std.math.maxInt(u32));

    var lexed = try Lexed.init(.python, source);
    defer lexed.deinit();

    const structure: Structure = .{
        .block_start_count = lexed.count_of(.block_start),
        .block_end_count = lexed.count_of(.block_end),
        .newline_count = lexed.count_of(.newline),
    };

    assert(structure.block_start_count <= lexed.tokens.count());
    assert(structure.block_end_count <= lexed.tokens.count());

    return structure;
}

test "a lone carriage return ends its line" {
    const returned = "def f():\r    return 1\r";
    const unix = "def f():\n    return 1\n";

    try std.testing.expectEqual(try structure_of(unix), try structure_of(returned));
}

test "a form feed does not dedent the block it sits in" {
    const source = "class Store:\n    def read(self):\n        return 1\n\x0c\n    " ++
        "def write(self):\n        return 2\n";

    const plain = "class Store:\n    def read(self):\n        return 1\n\n    " ++
        "def write(self):\n        return 2\n";

    try std.testing.expectEqual(try structure_of(plain), try structure_of(source));
}

test "a backslash carries a single quoted string over the newline" {
    var lexed = try Lexed.init(.python, "plain = 'a\\\nb'\nafter = 1\n");
    defer lexed.deinit();

    try lexed.expect_kind_at(2, .string);
    try std.testing.expectEqualStrings("'a\\\nb'", lexed.text_at(2));
}

test "an unterminated string still stops at its line" {
    var lexed = try Lexed.init(.python, "plain = 'a\nafter = 1\n");
    defer lexed.deinit();

    try std.testing.expectEqualStrings("'a", lexed.text_at(2));
}

test "a replacement field may carry the quote around it" {
    const source = "value = f\"{palette[\"#fff\"]}\"\nother = 1\n";
    var lexed = try Lexed.init(.python, source);
    defer lexed.deinit();

    try lexed.expect_kind_at(2, .string);
    try std.testing.expectEqualStrings("f\"", lexed.text_at(2));
    try std.testing.expectEqualStrings("\"#fff\"", lexed.text_at(6));
    try std.testing.expectEqual(2, (try structure_of(source)).newline_count);
}

test "a template literal carries its own prefix" {
    var lexed = try Lexed.init(.python, "value = t\"{name}\"\n");
    defer lexed.deinit();

    try lexed.expect_kind_at(2, .string);
    try std.testing.expectEqualStrings("t\"", lexed.text_at(2));
    try std.testing.expectEqual(Kind.f_string_start, lexed.token(2).exact_kind(Kind).?);
    try std.testing.expectEqualStrings("name", lexed.text_at(4));
}

test "a doubled brace is not a replacement field" {
    var lexed = try Lexed.init(.python, "value = f\"{{literal}}\"\n");
    defer lexed.deinit();

    try std.testing.expectEqualStrings("{{literal}}", lexed.text_at(3));
    try std.testing.expectEqual(Kind.f_string_middle, lexed.token(3).exact_kind(Kind).?);
}

test "a colon in a replacement field opens its spec even before an equal sign" {
    const source = "f'{a:=5}'";
    var lexed = try Lexed.init(.python, source);
    defer lexed.deinit();

    const expected = [_]Kind{
        .f_string_start,
        .brace_open,
        .identifier,
        .colon,
        .f_string_middle,
        .brace_close,
        .f_string_end,
    };

    try std.testing.expectEqual(expected.len, lexed.tokens.count());

    for (expected, lexed.tokens.slice()) |kind, token| {
        try std.testing.expectEqual(kind, token.exact_kind(Kind).?);
    }
}

test "a named escape in format text opens no replacement field" {
    const cases = [_]struct { []const u8, []const Kind }{
        .{ "f'\\N{EM DASH}'", &.{ .f_string_start, .f_string_middle, .f_string_end } },
        .{ "f'{a}\\N{EM DASH}'", &.{
            .f_string_start,
            .brace_open,
            .identifier,
            .brace_close,
            .f_string_middle,
            .f_string_end,
        } },
        .{ "rf'\\N{a}'", &.{
            .f_string_start,
            .f_string_middle,
            .brace_open,
            .identifier,
            .brace_close,
            .f_string_end,
        } },
    };

    for (cases) |case| {
        var lexed = try Lexed.init(.python, case[0]);
        defer lexed.deinit();

        try std.testing.expectEqual(case[1].len, lexed.tokens.count());

        for (case[1], lexed.tokens.slice()) |kind, token| {
            try std.testing.expectEqual(kind, token.exact_kind(Kind).?);
        }
    }
}

test "a lone closing brace in format text is an error token" {
    const cases = [_]struct { []const u8, Kind }{
        .{ "value = f\"a}b\"\n", .error_token },
        .{ "value = f\"{a}\"\n", .brace_close },
    };

    for (cases) |case| {
        var lexed = try Lexed.init(.python, case[0]);
        defer lexed.deinit();

        const index = word_index(&lexed, "}").?;

        try std.testing.expectEqual(case[1], lexed.token(index).exact_kind(Kind).?);
    }
}

test "a match statement keyword lexes as a name" {
    const dotted = "found = re.match(pattern, text)\n";
    const statement = "match command:\n    case 1:\n        pass\n";

    try expect_kind(.python, &.{ .source = dotted, .word = "match" }, .identifier);
    try expect_kind(.python, &.{ .source = statement, .word = "match" }, .identifier);
}

test "a bare assert equal name is not a receiver assertion" {
    var lexed = try Lexed.init(.python, "assertEqual = 1\n");
    defer lexed.deinit();

    try lexed.expect_kind_at(0, .identifier);
}

test "a comment at the source end closes the line" {
    var lexed = try Lexed.init(.python, "value = 1\n# a trailing comment");
    defer lexed.deinit();

    const last = lexed.tokens.last().?;

    try std.testing.expectEqual(Token.Kind.comment, last.kind);
    try std.testing.expectEqual(10, last.offset);
    try std.testing.expectEqual(20, last.length);
}

test "a trailing indent without a newline is blank" {
    var lexed = try Lexed.init(.python, "def read():\n    return 0\n   ");
    defer lexed.deinit();

    try std.testing.expect(lexed.tokens.count() > 0);
}

test "a two quote run at the source end is an empty string" {
    var lexed = try Lexed.init(.python, "text = \"\"");
    defer lexed.deinit();

    try std.testing.expectEqual(2, string_token_of(&lexed).?.length);
}

fn string_token_of(lexed: *const Lexed) ?Token {
    assert(lexed.source.len > 0);

    for (lexed.tokens.slice()) |held| {
        if (held.kind == .string) return held;
    }

    return null;
}

test "a triple quote at the source end opens an unclosed string" {
    var lexed = try Lexed.init(.python, "text = \"\"\"");
    defer lexed.deinit();

    const string = lexed.token(2);

    try std.testing.expectEqual(7, string.offset);
    try std.testing.expectEqual(3, string.length);
    try std.testing.expectEqual(Kind.error_token, string.exact_kind(Kind).?);
}

test "a dedent between two levels takes the column it landed on" {
    const source = "if a:\n    if b:\n        x = 1\n      y = 2\n      z = 3\n";
    const structure = try structure_of(source);

    try std.testing.expectEqual(2, structure.block_start_count);
    try std.testing.expectEqual(2, structure.block_end_count);
}

test "a dedent between two levels reads the level it landed in not a deeper one" {
    const source = "if a:\n    if b:\n        if c:\n            x = 1\n      y = 2\n" ++
        "      z = 3\n";

    try std.testing.expectEqual(3, (try structure_of(source)).block_start_count);
}

test "a dedent between the file level and the first block keeps the file level" {
    const source = "if a:\n    x = 1\n  y = 2\n  z = 3\n";

    try std.testing.expectEqual(2, (try structure_of(source)).block_start_count);
}

test "a dedent to the outermost column closes every block" {
    const source = "def read():\n    if ready:\n        return 1\nvalue = 2\n";
    const structure = try structure_of(source);

    try std.testing.expectEqual(2, structure.block_start_count);
    try std.testing.expectEqual(2, structure.block_end_count);
}

test "a triple quoted string runs to its closing triple" {
    const source = "text = \"\"\"a \"quoted\" value\"\"\"\nnext = 1\n";
    var lexed = try Lexed.init(.python, source);
    defer lexed.deinit();

    const string = string_token_of(&lexed).?;

    try std.testing.expectEqual(7, string.offset);
    try std.testing.expectEqual(22, string.length);
}

test "a triple quoted string spans its lines" {
    var lexed = try Lexed.init(.python, "text = \"\"\"first\nsecond\n\"\"\"\n");
    defer lexed.deinit();

    try std.testing.expectEqual(19, string_token_of(&lexed).?.length);
}

test "an unclosed triple quoted string runs to the source end" {
    var lexed = try Lexed.init(.python, "text = \"\"\"unterminated\n");
    defer lexed.deinit();

    const string = lexed.token(2);

    try std.testing.expectEqual(7, string.offset);
    try std.testing.expectEqual(16, string.length);
    try std.testing.expectEqual(Kind.error_token, string.exact_kind(Kind).?);
}

test "a two quote run is an empty string" {
    var lexed = try Lexed.init(.python, "text = \"\"\nnext = 1\n");
    defer lexed.deinit();

    try std.testing.expectEqual(2, string_token_of(&lexed).?.length);
}

test "a single quoted triple string closes on its own quote" {
    var lexed = try Lexed.init(.python, "text = '''a value'''\n");
    defer lexed.deinit();

    try std.testing.expectEqual(13, string_token_of(&lexed).?.length);
}

test "a prefixed string carries its prefix" {
    var lexed = try Lexed.init(.python, "value = r\"text\"\n");
    defer lexed.deinit();

    const string = string_token_of(&lexed).?;

    try std.testing.expectEqual(8, string.offset);
    try std.testing.expectEqual(7, string.length);
    try std.testing.expectEqual(Kind.string_plain, string.exact_kind(Kind).?);
}

test "a two letter string prefix carries both letters" {
    var lexed = try Lexed.init(.python, "value = rb\"text\"\n");
    defer lexed.deinit();

    const string = string_token_of(&lexed).?;

    try std.testing.expectEqual(8, string.offset);
    try std.testing.expectEqual(8, string.length);
}

test "a three letter run before a quote is not a prefix" {
    var lexed = try Lexed.init(.python, "value = rrb\"text\"\n");
    defer lexed.deinit();

    const name = lexed.at_offset(8).?;

    try std.testing.expectEqual(Token.Kind.identifier, name.kind);
    try std.testing.expectEqual(3, name.length);

    var incompatible = try Lexed.init(.python, "value = rbu\"text\"\n");
    defer incompatible.deinit();

    const bad = incompatible.at_offset(8).?;

    try std.testing.expectEqual(Kind.error_token, bad.exact_kind(Kind).?);
    try std.testing.expectEqual(3, bad.length);
}

test "a prefix letter without a quote is a name" {
    var lexed = try Lexed.init(.python, "rb = 1\n");
    defer lexed.deinit();

    try lexed.expect_kind_at(0, .identifier);
    try std.testing.expectEqual(2, lexed.token(0).length);
}

test "a prefix letter at the source end is a name" {
    var lexed = try Lexed.init(.python, "value = f");
    defer lexed.deinit();

    const last = lexed.tokens.last().?;

    try std.testing.expectEqual(Token.Kind.identifier, last.kind);
    try std.testing.expectEqual(8, last.offset);
    try std.testing.expectEqual(1, last.length);
}

test "a tab indents to the next tab stop" {
    const source = "def read():\n\treturn 0\n";

    try std.testing.expectEqual(1, (try structure_of(source)).block_start_count);
}

const triple_strings = [_]struct { []const u8, []const u8 }{
    .{ "value = \"\"\"a\"\"\"\n", "\"\"\"a\"\"\"" },
    .{ "value = \"\"\"a\nb\"\"\"\n", "\"\"\"a\nb\"\"\"" },
    .{ "value = \"\"\"\"\"\"\n", "\"\"\"\"\"\"" },
    .{ "value = \"\"\"a\\\"\"\"b\"\"\"\n", "\"\"\"a\\\"\"\"b\"\"\"" },
    .{ "value = '''a'''\n", "'''a'''" },
    .{ "value = \"a\"\n", "\"a\"" },
};

test "every triple quoted shape lexes to one string" {
    for (triple_strings) |case| {
        var lexed = try Lexed.init(.python, case[0]);
        defer lexed.deinit();

        const found = string_token_of(&lexed).?;

        try std.testing.expectEqualStrings(case[1], found.text(case[0]));
    }
}

test "a triple quoted string that never closes stops at the source end" {
    try std.testing.expectEqual(6, string_python_scan("\"\"\"abc", 0));
    try std.testing.expectEqual(7, string_python_scan("\"\"\"abc\n", 0));
    try std.testing.expectEqual(6, string_python_scan("\"\"\"ab\\", 0));
    try std.testing.expectEqual(7, string_python_scan("\"\"\"ab\"\"", 0));
    try std.testing.expectEqual(6, string_python_scan("\"\"\"ab\"", 0));
}

test "a two byte string at the head of the source is not a triple" {
    try std.testing.expectEqual(2, string_python_scan("\"\"", 0));
    try std.testing.expectEqual(2, string_python_scan("''", 0));
}

test "a line that ends the source skips to the end and no further" {
    var lexed = try Lexed.init(.python, "value = 1");
    defer lexed.deinit();

    try std.testing.expect(lexed.tokens.count() > 0);

    var commented = try Lexed.init(.python, "# note");
    defer commented.deinit();

    try std.testing.expectEqual(1, commented.tokens.count());
    try commented.expect_kind_at(0, .comment);
}

test "a tab and eight spaces indent alike" {
    const tabbed = try structure_of("def read():\n\tif ready:\n\t\treturn 0\n");
    const spaced = try structure_of("def read():\n        if ready:\n                return 0\n");

    try std.testing.expectEqual(2, tabbed.block_start_count);
    try std.testing.expectEqual(tabbed.block_start_count, spaced.block_start_count);
}

test "every punctuation of the specification lexes to its kind" {
    for (punctuation_cases) |case| {
        try expect_kind(.python, &.{ .source = case.source, .word = case.word }, case.kind);
    }
}

test "a function opens and closes a block" {
    var lexed = try Lexed.init(.python, "def main():\n    value = 1\n    return value\n");
    defer lexed.deinit();

    try lexed.expect_kind_at(0, .{ .keyword = .function });
    try lexed.expect_kind_at(1, .identifier);
    try lexed.expect_kind_at(5, .newline);
    try lexed.expect_kind_at(6, .block_start);
    try std.testing.expectEqual(Token.Kind.block_end, lexed.tokens.last().?.kind);
}

test "nesting opens one block for each level" {
    const source = "def a():\n    if b:\n        return 1\n    return 2\n";
    const structure = try structure_of(source);

    try std.testing.expectEqual(2, structure.block_start_count);
    try std.testing.expectEqual(2, structure.block_end_count);
}

test "a blank line holds the indentation" {
    const source = "def a():\n    x = 1\n\n    y = 2\n";

    try std.testing.expectEqual(1, (try structure_of(source)).block_end_count);
}

test "a bracket suppresses the line break" {
    const structure = try structure_of("values = [\n    1,\n    2,\n]\n");

    try std.testing.expectEqual(1, structure.newline_count);
    try std.testing.expectEqual(0, structure.block_start_count);
}

test "a docstring is one string token" {
    const source = "def a():\n    \"\"\"A note.\n\n    More.\n    \"\"\"\n    return 1\n";
    var lexed = try Lexed.init(.python, source);
    defer lexed.deinit();

    const string = string_token_of(&lexed).?;

    try std.testing.expectEqual(1, lexed.count_of(.string));
    try std.testing.expect(std.mem.startsWith(u8, string.text(source), "\"\"\"A note."));
}

test "a prefixed string is one token and a format string is not" {
    var lexed = try Lexed.init(.python, "pattern = rb'\\d+'\nname = f\"{value}\"\n");
    defer lexed.deinit();

    try std.testing.expectEqual(3, lexed.count_of(.string));
    try std.testing.expectEqual(Kind.string_bytes, lexed.token(2).exact_kind(Kind).?);
}

test "a prefix without an f is not scanned as a format string" {
    var lexed = try Lexed.init(.python, "marker = b\"{\"\nvalue = 1\n");
    defer lexed.deinit();

    try std.testing.expectEqual(1, lexed.count_of(.string));
    try std.testing.expectEqual(4, string_token_of(&lexed).?.length);
    try std.testing.expect(lexed.count_of(.number) > 0);
}

test "a tab advances to the next tab stop rather than by one" {
    const source = "def f():\n    \ta = 1\n            b = 2\n";

    try std.testing.expectEqual(2, (try structure_of(source)).block_start_count);
}

test "a crlf line continuation inside an f-string or t-string stays one string" {
    const sources = [_][]const u8{
        "x = f\"a\\\r\nb\"\r\n",
        "x = rf\"a\\\r\nb\"\r\n",
        "x = t\"a\\\r\nb\"\r\n",
        "x = f\"{1:0\\\r\n2d}\"\r\n",
    };

    for (sources) |source| {
        var lexed = try Lexed.init(.python, source);
        defer lexed.deinit();

        for (lexed.tokens.slice()) |token| {
            try std.testing.expect(token.exact_kind(Kind) != .error_token);
        }

        const last = lexed.token(lexed.tokens.count() - 2);
        try std.testing.expectEqual(Kind.f_string_end, last.exact_kind(Kind).?);
    }
}

test "nesting past the indent bound stops opening blocks" {
    const nesting = depth_max + 8;
    const source = comptime nested_of(nesting);
    var lexed = try Lexed.init(.python, source);
    defer lexed.deinit();

    const opened = lexed.count_of(.block_start);

    try std.testing.expect(opened < depth_max);
    try std.testing.expect(opened > 8);
}

fn nested_of(comptime nesting: u32) []const u8 {
    assert(nesting < std.math.maxInt(u32));

    comptime {
        assert(nesting > depth_max);

        var source: []const u8 = "";

        for (0..nesting) |depth| {
            source = source ++ @as([depth * 2]u8, @splat(' ')) ++ "if x:\n";
        }

        return source ++ @as([nesting * 2]u8, @splat(' ')) ++ "pass\n";
    }
}

test "a stray backslash after leading spaces does not emit indent from 3.9 onward" {
    const gpa = std.testing.allocator;
    var tokens: Tokens = try .init(gpa, 64);
    defer tokens.deinit(gpa);

    const sources = [_][]const u8{
        " \\(x)\n",
        " \\ x\n",
        "\t\\(x)\n",
        "if x:\n    pass\n  \\(y)\n",
    };

    for (sources) |source| {
        tokens.clear();

        try lex_for(source, &tokens, .py39);

        var saw_slash = false;

        for (tokens.slice()) |token| {
            const kind = token.exact_kind(Kind).?;
            const is_slash_error = kind == .error_token and source[token.offset] == '\\';
            if (is_slash_error) saw_slash = true;
        }

        try std.testing.expect(saw_slash);
    }

    tokens.clear();

    try lex_for(" \\(x)\n", &tokens, .py38);
    try std.testing.expectEqual(Kind.indent, tokens.slice()[0].exact_kind(Kind).?);
}

test "continued line indentation tokens land on cpython offsets across versions" {
    const gpa = std.testing.allocator;
    var tokens: Tokens = try .init(gpa, 64);
    defer tokens.deinit(gpa);

    try lex_for("if x:\n    pass\n  \\\ny = 1\n", &tokens, .py310);

    var found_unindent: ?Token = null;

    for (tokens.slice()) |token| {
        if (token.exact_kind(Kind).? == .error_token) {
            found_unindent = token;

            break;
        }
    }

    try std.testing.expectEqual(24, found_unindent.?.offset);

    tokens.clear();

    try lex_for("  \\\nx = 1\n", &tokens, .py310);
    try std.testing.expectEqual(Kind.indent, tokens.slice()[0].exact_kind(Kind).?);
    try std.testing.expectEqual(4, tokens.slice()[0].offset);

    tokens.clear();

    try lex_for("x = 1\n    \\\n", &tokens, .py38);

    var saw_indent_38 = false;

    for (tokens.slice()) |token| {
        if (token.exact_kind(Kind).? == .indent) {
            try std.testing.expectEqual(6, token.offset);
            saw_indent_38 = true;
        }
    }

    try std.testing.expect(saw_indent_38);
}

test "pre-3.12 f-string closes at the first unescaped delimiter quote" {
    const gpa = std.testing.allocator;
    var tokens: Tokens = try .init(gpa, 64);
    defer tokens.deinit(gpa);

    try lex_for("f'{a' 'b'\n", &tokens, .py311);
    try std.testing.expectEqual(Kind.f_string_end, tokens.slice()[3].exact_kind(Kind).?);
    try std.testing.expectEqual(4, tokens.slice()[3].offset);
    try std.testing.expectEqual(Kind.string_plain, tokens.slice()[4].exact_kind(Kind).?);
    try std.testing.expectEqual(6, tokens.slice()[4].offset);

    tokens.clear();

    try lex_for("f'{'a'}'\n", &tokens, .py311);
    try std.testing.expectEqual(Kind.f_string_end, tokens.slice()[2].exact_kind(Kind).?);
    try std.testing.expectEqual(3, tokens.slice()[2].offset);
    try std.testing.expectEqual(Kind.identifier, tokens.slice()[3].exact_kind(Kind).?);
    try std.testing.expectEqual(4, tokens.slice()[3].offset);

    tokens.clear();

    try lex_for("a = f\"{\nb\"\n", &tokens, .py39);
    try std.testing.expectEqual(Kind.error_token, tokens.slice()[2].exact_kind(Kind).?);
    try std.testing.expectEqual(4, tokens.slice()[2].offset);
    try std.testing.expectEqual(3, tokens.slice()[2].length);

    tokens.clear();

    try lex_for("f'{'a'}'\n", &tokens, .py312);
    try std.testing.expectEqual(Kind.string_plain, tokens.slice()[2].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.brace_close, tokens.slice()[3].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.f_string_end, tokens.slice()[4].exact_kind(Kind).?);
}

test "python 3.12 f-string conversion treats a string prefix before a quote as a string" {
    const gpa = std.testing.allocator;
    var tokens: Tokens = try .init(gpa, 64);
    defer tokens.deinit(gpa);

    try lex_for("f'{3!r'\n", &tokens, .py312);
    try std.testing.expectEqual(Kind.bang, tokens.slice()[3].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.error_token, tokens.slice()[4].exact_kind(Kind).?);
    try std.testing.expectEqual(5, tokens.slice()[4].offset);

    tokens.clear();

    try lex_for("f'''{3!r'''\n", &tokens, .py312);
    try std.testing.expectEqual(Kind.bang, tokens.slice()[3].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.error_token, tokens.slice()[4].exact_kind(Kind).?);
    try std.testing.expectEqual(7, tokens.slice()[4].offset);

    tokens.clear();

    try lex_for("f'{3!t'\n", &tokens, .py313);
    try std.testing.expectEqual(Kind.identifier, tokens.slice()[4].exact_kind(Kind).?);

    tokens.clear();

    try lex_for("f'{3!t'\n", &tokens, .py314);
    try std.testing.expectEqual(Kind.error_token, tokens.slice()[4].exact_kind(Kind).?);
    try std.testing.expectEqual(5, tokens.slice()[4].offset);

    tokens.clear();

    try lex_for("f'{3!r'\n", &tokens, .py311);
    try std.testing.expectEqual(Kind.identifier, tokens.slice()[4].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.f_string_end, tokens.slice()[5].exact_kind(Kind).?);
}

test "deeper line tab mismatch emits error token without preceding indent" {
    const gpa = std.testing.allocator;
    var tokens: Tokens = try .init(gpa, 64);
    defer tokens.deinit(gpa);

    const sources = [_][]const u8{
        "if x:\n  \tpass\n\t  pass\n",
        "if x:\n        pass\n\t\tpass\n",
    };

    for (sources) |source| {
        tokens.clear();

        try lex_for(source, &tokens, .py312);

        var indent_count: u32 = 0;
        var error_count: u32 = 0;

        for (tokens.slice()) |token| {
            switch (token.exact_kind(Kind).?) {
                .indent => indent_count += 1,
                .error_token => error_count += 1,
                else => {},
            }
        }

        try std.testing.expectEqual(1, indent_count);
        try std.testing.expectEqual(1, error_count);
    }
}

test "python 3.15 splits diamond operator before greater or equal outside barry_as_FLUFL" {
    const gpa = std.testing.allocator;
    var tokens: Tokens = try .init(gpa, 64);
    defer tokens.deinit(gpa);

    try lex_for("x = 1 <>> 2\n", &tokens, .py315);
    try std.testing.expectEqual(Kind.less, tokens.slice()[3].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.greater_greater, tokens.slice()[4].exact_kind(Kind).?);
    try std.testing.expectEqual(7, tokens.slice()[4].offset);

    tokens.clear();

    try lex_for("if a <>= b: pass\n", &tokens, .py315);
    try std.testing.expectEqual(Kind.less, tokens.slice()[2].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.greater_equal, tokens.slice()[3].exact_kind(Kind).?);
    try std.testing.expectEqual(6, tokens.slice()[3].offset);

    tokens.clear();

    try lex_for("x = 1 <>> 2\n", &tokens, .py314);
    try std.testing.expectEqual(Kind.not_equal, tokens.slice()[3].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.greater, tokens.slice()[4].exact_kind(Kind).?);

    tokens.clear();

    try lex_for("from __future__ import barry_as_FLUFL\nx = 1 <>> 2\n", &tokens, .py315);
    try std.testing.expectEqual(Kind.not_equal, tokens.slice()[8].exact_kind(Kind).?);
    try std.testing.expectEqual(Kind.greater, tokens.slice()[9].exact_kind(Kind).?);
}

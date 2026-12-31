const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../stdx.zig").bounded.Span;
const camel_of = @import("category.zig").camel_of;

pub const Diagnostic = struct {
    detail: u8 = 0,
    expected: ?u16,
    found: ?u16,
    is_note: bool = false,
    is_semantic: bool = false,
    kind: Kind,
    span: Span,

    pub const Kind = enum(u8) {
        depth_exceeded,
        duplicate_declaration,
        duplicate_export,
        duplicate_label,
        duplicate_parameter,
        duplicate_property,
        encoding_invalid,
        encoding_undecodable,
        encoding_unsupported,
        expected_block,
        expected_catch_or_finally,
        expected_colon,
        expected_condition_expression,
        expected_equal,
        expected_expression,
        expected_identifier,
        expected_import,
        expected_in,
        expected_type,
        illegal_newline_after_throw,
        invalid_ambient_declaration,
        invalid_assignment_target,
        invalid_await,
        invalid_break_or_continue,
        invalid_byte,
        invalid_character,
        invalid_class_member,
        invalid_comment,
        invalid_declaration,
        invalid_decorator,
        invalid_delete,
        invalid_directive,
        invalid_export,
        invalid_expression,
        invalid_identifier,
        invalid_import,
        invalid_instantiation_property_access,
        invalid_jsx_comma,
        invalid_label,
        invalid_literal,
        invalid_modifier,
        invalid_operator,
        invalid_optional_chain,
        invalid_parameter,
        invalid_private_name,
        invalid_property,
        invalid_regex,
        invalid_return,
        invalid_statement,
        invalid_strict_syntax,
        invalid_super,
        invalid_this,
        invalid_this_type,
        invalid_type,
        invalid_typescript_syntax,
        invalid_utf8_byte,
        invalid_yield,
        missing_final_slice_index,
        missing_initializer,
        missing_middle_slice_index,
        missing_parameter_name,
        namespace_keyword_required,
        null_byte,
        rest_must_be_last,
        too_many_range_variables,
        unclosed_delimiter,
        undefined_export,
        undefined_label,
        unexpected_dedent,
        unexpected_indent,
        unexpected_token,
        unknown_prefix,
        unmatched_bracket,
        unterminated_comment,
        unterminated_literal,

        const messages: std.enums.EnumArray(Kind, []const u8) = .init(.{
            .depth_exceeded = "Nesting too deep",
            .duplicate_declaration = "Duplicate declaration",
            .duplicate_export = "Duplicate export",
            .duplicate_label = "Duplicate label",
            .duplicate_parameter = "Duplicate parameter name",
            .duplicate_property = "Duplicate property name",
            .encoding_invalid = "Invalid source encoding declaration",
            .encoding_undecodable = "Byte that the declared source encoding cannot decode",
            .encoding_unsupported = "Unsupported source encoding",
            .expected_block = "Expected an indented block",
            .expected_catch_or_finally = "Expected 'catch' or 'finally'",
            .expected_colon = "Expected ':'",
            .expected_condition_expression = "Expected condition expression, found statement",
            .expected_equal = "Expected '='",
            .expected_expression = "Expected an expression",
            .expected_identifier = "Expected an identifier",
            .expected_import = "Expected 'import'",
            .expected_in = "Expected 'in'",
            .expected_type = "Expected a type",
            .illegal_newline_after_throw = "Illegal newline after throw",
            .invalid_ambient_declaration = "Invalid declaration in ambient context",
            .invalid_assignment_target = "Invalid assignment target",
            .invalid_await = "Invalid 'await' expression",
            .invalid_break_or_continue = "Invalid 'break' or 'continue' statement",
            .invalid_byte = "Invalid byte in a literal or a comment",
            .invalid_character = "Invalid character",
            .invalid_class_member = "Invalid class member",
            .invalid_comment = "HTML comments are not allowed in modules",
            .invalid_declaration = "Invalid declaration",
            .invalid_decorator = "Invalid decorator",
            .invalid_delete = "Invalid 'delete' operand",
            .invalid_directive = "Invalid triple-slash directive",
            .invalid_export = "Invalid export",
            .invalid_expression = "Invalid expression",
            .invalid_identifier = "Invalid identifier in this context",
            .invalid_import = "Invalid import",
            .invalid_instantiation_property_access = "An instantiation expression " ++
                "cannot be followed by a property access",
            .invalid_jsx_comma = "JSX expressions may not use the comma operator",
            .invalid_label = "Invalid label",
            .invalid_literal = "Invalid literal",
            .invalid_modifier = "Invalid modifier",
            .invalid_operator = "Invalid operator usage",
            .invalid_optional_chain = "Invalid optional chain",
            .invalid_parameter = "Invalid parameter",
            .invalid_private_name = "Invalid private identifier",
            .invalid_property = "Invalid property",
            .invalid_regex = "Invalid regular expression",
            .invalid_return = "Illegal return statement",
            .invalid_statement = "Invalid statement",
            .invalid_strict_syntax = "Invalid syntax in strict mode",
            .invalid_super = "Invalid 'super' reference",
            .invalid_this = "Invalid 'this' reference",
            .invalid_this_type = "Invalid 'this' type",
            .invalid_type = "Invalid type annotation",
            .invalid_typescript_syntax = "TypeScript syntax is not allowed in JavaScript",
            .invalid_utf8_byte = "Invalid UTF-8 byte sequence",
            .invalid_yield = "Invalid 'yield' expression",
            .missing_final_slice_index = "Final index required in 3-index slice",
            .missing_initializer = "Missing initializer in declaration",
            .missing_middle_slice_index = "Middle index required in 3-index slice",
            .missing_parameter_name = "Missing parameter name",
            .namespace_keyword_required = "Use the 'namespace' keyword instead of 'module'",
            .null_byte = "Source code cannot contain null bytes",
            .rest_must_be_last = "Rest element must be last",
            .too_many_range_variables = "Range clause permits at most two iteration variables",
            .unclosed_delimiter = "Unclosed delimiter",
            .undefined_export = "Exported name is not declared",
            .undefined_label = "Undefined label",
            .unexpected_dedent = "Unindent does not match any outer indentation level",
            .unexpected_indent = "Unexpected indentation",
            .unexpected_token = "Unexpected token",
            .unknown_prefix = "Unknown prefix",
            .unmatched_bracket = "Unmatched closing bracket",
            .unterminated_comment = "Unterminated block comment",
            .unterminated_literal = "Unterminated literal",
        });

        pub fn includes_found(kind: Kind) bool {
            return switch (kind) {
                .depth_exceeded,
                .expected_block,
                .expected_catch_or_finally,
                .expected_colon,
                .expected_equal,
                .expected_expression,
                .expected_identifier,
                .expected_import,
                .expected_in,
                .expected_type,
                .invalid_byte,
                .unexpected_dedent,
                .unexpected_indent,
                .unexpected_token,
                .unmatched_bracket,
                => true,
                else => false,
            };
        }

        pub fn is_indentation(kind: Kind) bool {
            return switch (kind) {
                .expected_block, .unexpected_dedent, .unexpected_indent => true,
                else => false,
            };
        }

        pub fn message(kind: Kind) []const u8 {
            const text = messages.get(kind);

            assert(text.len > 0);
            assert(std.ascii.isUpper(text[0]));
            assert(text[text.len - 1] != '.');

            return text;
        }

        pub fn name(kind: Kind) []const u8 {
            @setEvalBranchQuota(16_384);

            const text: []const u8 = switch (kind) {
                inline else => |tag| comptime camel_of(@tagName(tag)),
            };

            assert(text.len > 0);
            assert(std.ascii.isUpper(text[0]));

            return text;
        }
    };

    pub const Names = struct {
        expected: ?[]const u8 = null,
        found: ?[]const u8 = null,

        pub const none: Names = .{ .expected = null, .found = null };
    };

    pub fn expected_kind(held: Diagnostic, comptime Grammar: type) ?Grammar {
        assert(held.span.length <= std.math.maxInt(u32) - held.span.offset);

        const code = held.expected orelse return null;
        const kind = Grammar.of_u16(code).?;

        assert(kind.is_token());

        return kind;
    }

    pub fn found_kind(held: Diagnostic, comptime Grammar: type) ?Grammar {
        assert(held.span.length <= std.math.maxInt(u32) - held.span.offset);

        const code = held.found orelse return null;
        const kind = Grammar.of_u16(code).?;

        assert(kind.is_token());

        return kind;
    }

    pub fn message_write(
        held: *const Diagnostic,
        out: *std.Io.Writer,
        names: *const Names,
    ) std.Io.Writer.Error!void {
        assert(held.span.length <= std.math.maxInt(u32) - held.span.offset);

        if (names.expected != null) assert(held.expected != null);
        if (names.found != null) assert(held.found != null);

        const expected = if (held.kind == .unexpected_token) names.expected else null;

        if (expected) |name| {
            try out.print("Expected {s}", .{name});
        } else {
            try out.writeAll(held.kind.message());
        }

        if (!held.kind.includes_found()) return;
        if (held.found == null) return out.writeAll(", found end of file");

        if (names.found) |name| try out.print(", found {s}", .{name});
    }

    pub fn syntax_error_first(diagnostics: []const Diagnostic) ?Diagnostic {
        assert(diagnostics.len <= std.math.maxInt(u32));

        var first: ?Diagnostic = null;

        for (diagnostics) |held| {
            if (held.is_semantic) continue;

            if (first) |earlier| {
                if (held.span.offset >= earlier.span.offset) continue;
            }

            first = held;
        }

        if (first) |held| assert(!held.is_semantic);

        return first;
    }
};

comptime {
    @setEvalBranchQuota(16_384);

    const names = @typeInfo(Diagnostic.Kind).@"enum".field_names;

    assert(@sizeOf(Diagnostic) == 20);
    assert(names.len == 75);

    for (1..names.len) |index| {
        assert(std.mem.order(u8, names[index - 1], names[index]) == .lt);
    }

    for (std.enums.values(Diagnostic.Kind)) |kind| {
        const text = kind.message();

        assert(text.len > 0);
        assert(std.ascii.isUpper(text[0]));
        assert(text[text.len - 1] != '.');
    }
}

test "a syntax error renders what it expected and what it found" {
    var buffer: [64]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    const colon: Diagnostic = .{
        .expected = 3,
        .found = 5,
        .kind = .expected_colon,
        .span = .empty,
    };

    const brace: Diagnostic = .{
        .expected = 3,
        .found = 5,
        .kind = .unexpected_token,
        .span = .empty,
    };

    const ended: Diagnostic = .{
        .expected = null,
        .found = null,
        .kind = .expected_expression,
        .span = .empty,
    };

    try colon.message_write(&out, &.{ .expected = "colon", .found = "newline" });
    try std.testing.expectEqualStrings("Expected ':', found newline", out.buffered());

    out = .fixed(&buffer);

    try brace.message_write(&out, &.{ .expected = "brace_open", .found = "identifier" });
    try std.testing.expectEqualStrings("Expected brace_open, found identifier", out.buffered());

    out = .fixed(&buffer);

    try ended.message_write(&out, &.none);
    try std.testing.expectEqualStrings("Expected an expression, found end of file", out.buffered());
}

test "a syntax error in the source bytes renders its message alone" {
    var buffer: [64]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    const encoded: Diagnostic = .{
        .expected = null,
        .found = null,
        .kind = .encoding_unsupported,
        .span = .empty,
    };

    const declared: Diagnostic = .{
        .expected = null,
        .found = null,
        .kind = .encoding_invalid,
        .span = .empty,
    };

    const refused: Diagnostic = .{
        .expected = null,
        .found = null,
        .kind = .null_byte,
        .span = .empty,
    };

    const non_utf8: Diagnostic = .{
        .expected = null,
        .found = null,
        .kind = .invalid_utf8_byte,
        .span = .empty,
    };

    try encoded.message_write(&out, &.none);
    try std.testing.expectEqualStrings("Unsupported source encoding", out.buffered());

    out = .fixed(&buffer);

    try declared.message_write(&out, &.none);
    try std.testing.expectEqualStrings("Invalid source encoding declaration", out.buffered());

    out = .fixed(&buffer);

    try refused.message_write(&out, &.none);
    try std.testing.expectEqualStrings("Source code cannot contain null bytes", out.buffered());

    out = .fixed(&buffer);

    try non_utf8.message_write(&out, &.none);
    try std.testing.expectEqualStrings("Invalid UTF-8 byte sequence", out.buffered());
}

test "a syntax error kind names itself and carries a message" {
    try std.testing.expectEqualStrings("DepthExceeded", Diagnostic.Kind.depth_exceeded.name());
    try std.testing.expectEqualStrings("UnexpectedToken", Diagnostic.Kind.unexpected_token.name());
    try std.testing.expectEqualStrings("Expected ':'", Diagnostic.Kind.expected_colon.message());

    try std.testing.expectEqualStrings(
        "Unmatched closing bracket",
        Diagnostic.Kind.unmatched_bracket.message(),
    );
    try std.testing.expectEqualStrings(
        "Use the 'namespace' keyword instead of 'module'",
        Diagnostic.Kind.namespace_keyword_required.message(),
    );
}

test "the first syntax error is the earliest one that is not semantic" {
    const semantic: Diagnostic = .{
        .expected = null,
        .found = null,
        .is_semantic = true,
        .kind = .invalid_type,
        .span = .{ .length = 1, .offset = 2 },
    };

    var late = semantic;
    late.is_semantic = false;
    late.span.offset = 9;

    var early = late;
    early.span.offset = 5;

    const first = Diagnostic.syntax_error_first(&.{ semantic, late, early }).?;

    try std.testing.expectEqual(5, first.span.offset);
    try std.testing.expectEqual(null, Diagnostic.syntax_error_first(&.{semantic}));
    try std.testing.expectEqual(null, Diagnostic.syntax_error_first(&.{}));
}

test "a diagnostic defaults detail and note status without growing its layout" {
    const plain: Diagnostic = .{
        .expected = null,
        .found = null,
        .kind = .unexpected_token,
        .span = .empty,
    };

    const note: Diagnostic = .{
        .detail = 7,
        .expected = 2,
        .found = 3,
        .is_note = true,
        .kind = .unexpected_token,
        .span = .{ .length = 4, .offset = 10 },
    };

    try std.testing.expectEqual(0, plain.detail);
    try std.testing.expect(!plain.is_note);
    try std.testing.expectEqual(7, note.detail);
    try std.testing.expect(note.is_note);
}

test "an early error kind renders its own message without a found token suffix" {
    var buffer: [64]u8 = undefined;
    var out: std.Io.Writer = .fixed(&buffer);

    const duplicate: Diagnostic = .{
        .expected = null,
        .found = 5,
        .kind = .duplicate_declaration,
        .span = .empty,
    };

    const rest: Diagnostic = .{
        .expected = null,
        .found = 9,
        .kind = .rest_must_be_last,
        .span = .empty,
    };

    try duplicate.message_write(&out, &.{ .expected = null, .found = "identifier" });
    try std.testing.expectEqualStrings("Duplicate declaration", out.buffered());

    out = .fixed(&buffer);

    try rest.message_write(&out, &.{ .expected = null, .found = "dot_dot_dot" });
    try std.testing.expectEqualStrings("Rest element must be last", out.buffered());
}

test "dedicated lexer delimiter and go syntax error kinds render without found suffix" {
    const Case = struct { kind: Diagnostic.Kind, expected: []const u8 };

    const cases = [_]Case{
        .{
            .kind = .expected_condition_expression,
            .expected = "Expected condition expression, found statement",
        },
        .{ .kind = .invalid_character, .expected = "Invalid character" },
        .{
            .kind = .missing_final_slice_index,
            .expected = "Final index required in 3-index slice",
        },
        .{
            .kind = .missing_middle_slice_index,
            .expected = "Middle index required in 3-index slice",
        },
        .{ .kind = .missing_parameter_name, .expected = "Missing parameter name" },
        .{
            .kind = .too_many_range_variables,
            .expected = "Range clause permits at most two iteration variables",
        },
        .{ .kind = .unclosed_delimiter, .expected = "Unclosed delimiter" },
        .{ .kind = .unknown_prefix, .expected = "Unknown prefix" },
        .{ .kind = .unterminated_comment, .expected = "Unterminated block comment" },
        .{ .kind = .unterminated_literal, .expected = "Unterminated literal" },
    };

    var buffer: [128]u8 = undefined;

    for (cases) |case| {
        var out: std.Io.Writer = .fixed(&buffer);

        const held: Diagnostic = .{
            .expected = null,
            .found = 1,
            .kind = case.kind,
            .span = .empty,
        };

        try held.message_write(&out, &.{ .expected = null, .found = "identifier" });
        try std.testing.expectEqualStrings(case.expected, out.buffered());
    }
}

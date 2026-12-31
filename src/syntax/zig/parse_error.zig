const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;

pub const Tag = enum(u8) {
    none = 0,
    ampersand_ampersand,
    bit_range_invalid,
    block_expected,
    block_or_assignment_expected,
    block_or_expression_expected,
    block_or_field_expected,
    comma_after_argument_expected,
    comma_after_capture_expected,
    comma_after_field_expected,
    comma_after_for_operand_expected,
    comma_after_initializer_expected,
    comma_after_parameter_expected,
    comma_after_switch_prong_expected,
    comparison_chained,
    container_expected,
    container_in_c_style,
    container_in_zig_style,
    container_members_expected,
    declaration_between_fields,
    doc_comment_on_comptime,
    doc_comment_on_same_line,
    doc_comment_on_test,
    doc_comment_unattached,
    equal_equal_in_declaration,
    expression_expected,
    expression_or_assignment_expected,
    expression_or_variable_expected,
    extern_function_body,
    field_next,
    field_previous,
    function_expected,
    initializer_expected,
    inlinable_expected,
    invalid_byte_character,
    invalid_byte_comment,
    invalid_byte_string,
    labelable_expected,
    loop_payload_expected,
    modifier_on_array_child,
    operator_whitespace_mismatched,
    parameter_list_expected,
    prefix_expression_expected,
    primary_type_expected,
    public_item_expected,
    qualifier_addrspace_repeated,
    qualifier_align_repeated,
    return_type_expected,
    semicolon_after_declaration_expected,
    semicolon_after_statement_expected,
    semicolon_or_brace_expected,
    semicolon_or_else_expected,
    statement_expected,
    suffix_operator_expected,
    token_expected,
    type_expected,
    varargs_not_final,
    variable_constant_expected,
    variable_declare_hint,
    variable_expected,
    variable_or_function_expected,

    pub fn of_u8(value: u8) Tag {
        assert(value < tag_count);

        return @fromBackingInt(value);
    }
};

const SymbolEntry = struct {
    kind: Kind,
    text: []const u8,
};

const operator_symbols = [_]SymbolEntry{
    .{ .kind = .ampersand, .text = "&" },
    .{ .kind = .ampersand_equal, .text = "&=" },
    .{ .kind = .arrow, .text = "=>" },
    .{ .kind = .bang, .text = "!" },
    .{ .kind = .bang_equal, .text = "!=" },
    .{ .kind = .brace_close, .text = "}" },
    .{ .kind = .brace_open, .text = "{" },
    .{ .kind = .bracket_close, .text = "]" },
    .{ .kind = .bracket_open, .text = "[" },
    .{ .kind = .caret, .text = "^" },
    .{ .kind = .caret_equal, .text = "^=" },
    .{ .kind = .colon, .text = ":" },
    .{ .kind = .comma, .text = "," },
    .{ .kind = .dot, .text = "." },
    .{ .kind = .dot_asterisk, .text = ".*" },
    .{ .kind = .dot_dot, .text = ".." },
    .{ .kind = .dot_dot_dot, .text = "..." },
    .{ .kind = .equal, .text = "=" },
    .{ .kind = .equal_equal, .text = "==" },
    .{ .kind = .greater, .text = ">" },
    .{ .kind = .greater_equal, .text = ">=" },
    .{ .kind = .greater_greater, .text = ">>" },
    .{ .kind = .greater_greater_equal, .text = ">>=" },
    .{ .kind = .less, .text = "<" },
    .{ .kind = .less_equal, .text = "<=" },
    .{ .kind = .less_less, .text = "<<" },
    .{ .kind = .less_less_equal, .text = "<<=" },
    .{ .kind = .less_less_pipe, .text = "<<|" },
    .{ .kind = .less_less_pipe_equal, .text = "<<|=" },
    .{ .kind = .minus, .text = "-" },
    .{ .kind = .minus_equal, .text = "-=" },
    .{ .kind = .minus_greater, .text = "->" },
    .{ .kind = .minus_percent, .text = "-%" },
    .{ .kind = .minus_percent_equal, .text = "-%=" },
    .{ .kind = .minus_pipe, .text = "-|" },
    .{ .kind = .minus_pipe_equal, .text = "-|=" },
    .{ .kind = .paren_close, .text = ")" },
    .{ .kind = .paren_open, .text = "(" },
    .{ .kind = .percent, .text = "%" },
    .{ .kind = .percent_equal, .text = "%=" },
    .{ .kind = .pipe, .text = "|" },
    .{ .kind = .pipe_equal, .text = "|=" },
    .{ .kind = .pipe_pipe, .text = "||" },
    .{ .kind = .plus, .text = "+" },
    .{ .kind = .plus_equal, .text = "+=" },
    .{ .kind = .plus_percent, .text = "+%" },
    .{ .kind = .plus_percent_equal, .text = "+%=" },
    .{ .kind = .plus_pipe, .text = "+|" },
    .{ .kind = .plus_pipe_equal, .text = "+|=" },
    .{ .kind = .plus_plus, .text = "++" },
    .{ .kind = .question, .text = "?" },
    .{ .kind = .semicolon, .text = ";" },
    .{ .kind = .slash, .text = "/" },
    .{ .kind = .slash_equal, .text = "/=" },
    .{ .kind = .star, .text = "*" },
    .{ .kind = .star_equal, .text = "*=" },
    .{ .kind = .star_percent, .text = "*%" },
    .{ .kind = .star_percent_equal, .text = "*%=" },
    .{ .kind = .star_pipe, .text = "*|" },
    .{ .kind = .star_pipe_equal, .text = "*|=" },
    .{ .kind = .tilde, .text = "~" },
};

const tag_count: u8 = @intCast(@typeInfo(Tag).@"enum".field_names.len);

comptime {
    assert(tag_count == 61);
    assert(@backingInt(Tag.none) == 0);
}

pub fn symbol(kind: Kind) []const u8 {
    @setEvalBranchQuota(16_384);
    assert(kind.is_token());
    assert(kind != .comment);

    const text = switch (kind) {
        .builtin => "a builtin function",
        .character => "a character literal",
        .doc_comment => "a document comment",
        .error_token => "invalid token",
        .identifier => "an identifier",
        .number => "a number literal",
        .text => "a string literal",
        .text_line => "a multiline string literal",
        inline else => |tag| comptime symbol_of(tag),
    };

    assert(text.len > 0);

    return text;
}

pub fn write(
    diagnostic: Diagnostic,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(diagnostic.span.end() <= source.len);
    assert(diagnostic.detail != 0);

    const tag = Tag.of_u8(diagnostic.detail);

    if (static_message(tag)) |message| return out.writeAll(message);

    if (expected_prefix(tag)) |prefix| {
        return out.print("expected {s}, found '{s}'", .{ prefix, found_symbol(diagnostic) });
    }

    return write_special(tag, diagnostic, source, out);
}

fn found_symbol(diagnostic: Diagnostic) []const u8 {
    assert(diagnostic.detail != 0);

    const kind = diagnostic.found_kind(Kind) orelse return "EOF";

    assert(kind.is_token());

    return symbol(kind);
}

fn static_message(tag: Tag) ?[]const u8 {
    assert(tag != .none);

    return switch (tag) {
        .ampersand_ampersand => "ambiguous use of '&&'; use 'and' for logical AND, " ++
            "or change whitespace to ' & &' for bitwise AND",
        .bit_range_invalid => "bit range only allowed on single item pointers",
        .comma_after_argument_expected => "expected ',' after argument",
        .comma_after_capture_expected => "expected ',' after for capture",
        .comma_after_field_expected => "expected ',' after field",
        .comma_after_for_operand_expected => "expected ',' after for operand",
        .comma_after_initializer_expected => "expected ',' after initializer",
        .comma_after_parameter_expected => "expected ',' after parameter",
        .comma_after_switch_prong_expected => "expected ',' after switch prong",
        .comparison_chained => "comparison operators cannot be chained",
        .declaration_between_fields => "declarations are not allowed between container fields",
        .doc_comment_on_comptime => "documentation comments cannot be attached to comptime blocks",
        .doc_comment_on_same_line => "same line documentation comment",
        .doc_comment_on_test => "documentation comments cannot be attached to tests",
        .doc_comment_unattached => "unattached documentation comment",
        .equal_equal_in_declaration => "variable initialized with '==' instead of '='",
        .extern_function_body => "extern functions have no body",
        .field_next => "field after declarations here",
        .field_previous => "field before declarations here",
        .initializer_expected => "expected field initializer",
        .public_item_expected => "expected function or variable declaration after pub",
        .qualifier_addrspace_repeated => "extra addrspace qualifier",
        .qualifier_align_repeated => "extra align qualifier",
        .semicolon_after_declaration_expected => "expected ';' after declaration",
        .semicolon_after_statement_expected => "expected ';' after statement",
        .semicolon_or_brace_expected => "expected ';' or block after function prototype",
        .semicolon_or_else_expected => "expected ';' or 'else' after statement",
        .varargs_not_final => "function prototype has parameter after varargs",
        .variable_constant_expected => "expected 'var' or 'const' before variable declaration",
        .variable_declare_hint => "use 'var' or 'const' to declare variable",
        else => null,
    };
}

fn expected_prefix(tag: Tag) ?[]const u8 {
    assert(tag != .none);

    return switch (tag) {
        .block_expected => "block",
        .block_or_assignment_expected => "block or assignment",
        .block_or_expression_expected => "block or expression",
        .block_or_field_expected => "block or field",
        .container_expected => "a struct, enum or union",
        .container_members_expected => "test, comptime, var decl, or container field",
        .expression_expected => "expression",
        .expression_or_assignment_expected => "expression or assignment",
        .expression_or_variable_expected => "expression or var decl",
        .function_expected => "function",
        .inlinable_expected => "'while' or 'for'",
        .labelable_expected => "'while', 'for', 'inline', or '{'",
        .loop_payload_expected => "loop payload",
        .parameter_list_expected => "parameter list",
        .prefix_expression_expected => "prefix expression",
        .primary_type_expected => "primary type expression",
        .return_type_expected => "return type expression",
        .statement_expected => "statement",
        .suffix_operator_expected => "pointer dereference, optional unwrap, or field access",
        .type_expected => "type expression",
        .variable_expected => "variable declaration",
        .variable_or_function_expected => "variable declaration or function",
        else => null,
    };
}

fn write_special(
    tag: Tag,
    diagnostic: Diagnostic,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(tag != .none);
    assert(diagnostic.span.end() <= source.len);

    switch (tag) {
        .token_expected => return write_token_expected(diagnostic, out),
        .invalid_byte_character, .invalid_byte_comment, .invalid_byte_string => {
            const byte: u8 = if (diagnostic.span.offset < source.len)
                source[diagnostic.span.offset]
            else
                0;

            const container: []const u8 = switch (tag) {
                .invalid_byte_character => "character literal",
                .invalid_byte_comment => "comment",
                .invalid_byte_string => "string literal",
                else => unreachable,
            };

            return out.print("{s} contains invalid byte: '{f}'", .{
                container,
                std.zig.fmtChar(byte),
            });
        },
        .container_in_c_style => {
            const keyword = symbol(diagnostic.expected_kind(Kind).?);
            const name = diagnostic.span.text(source);

            return out.print("'{s} {s}' is invalid", .{ keyword, name });
        },
        .container_in_zig_style => {
            const keyword = symbol(diagnostic.expected_kind(Kind).?);
            const name = diagnostic.span.text(source);

            return out.print("to declare a container do 'const {s} = {s}'", .{ name, keyword });
        },
        .modifier_on_array_child => {
            const modifier = symbol(diagnostic.found_kind(Kind).?);

            return out.print("pointer modifier '{s}' not allowed on array child type", .{modifier});
        },
        .operator_whitespace_mismatched => {
            const operator = symbol(diagnostic.found_kind(Kind).?);

            return out.print(
                "binary operator '{s}' has whitespace on one side, but not the other",
                .{operator},
            );
        },
        else => unreachable,
    }
}

fn write_token_expected(
    diagnostic: Diagnostic,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(diagnostic.detail == @backingInt(Tag.token_expected));

    const expected = if (diagnostic.expected_kind(Kind)) |kind| symbol(kind) else "EOF";

    if (diagnostic.found_kind(Kind)) |kind| {
        if (kind == .error_token) {
            return out.print("expected '{s}', found invalid bytes", .{expected});
        }

        return out.print("expected '{s}', found '{s}'", .{ expected, symbol(kind) });
    }

    return out.print("expected '{s}', found 'EOF'", .{expected});
}

fn symbol_of(comptime kind: Kind) []const u8 {
    if (!kind.is_token()) return "";
    if (kind == .comment) return "";

    const name = @tagName(kind);

    if (std.mem.endsWith(u8, name, "_keyword")) {
        return name[0 .. name.len - "_keyword".len];
    }

    for (operator_symbols) |entry| {
        if (entry.kind == kind) return entry.text;
    }

    @compileError("missing symbol for zig token " ++ name);
}

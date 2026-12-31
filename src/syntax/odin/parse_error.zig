const std = @import("std");
const assert = std.debug.assert;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Kind = @import("kind.zig").Kind;

pub const Tag = enum(u8) {
    none = 0,
    asm_body_expected,
    asm_instruction_expected,
    asm_operand_invalid,
    asm_segment_invalid,
    asm_specification_expected,
    asm_specification_name_invalid,
    asm_specification_tied,
    asm_specification_untied,
    asm_value_invalid,
    attribute_target_invalid,
    backslash_newline_expected,
    binary_left_missing,
    binary_right_missing,
    bit_field_name_repeated,
    bit_field_type_missing,
    bit_set_type_missing,
    block_at_file_scope,
    body_block,
    body_empty,
    byte_order_mark_invalid,
    call_argument_missing,
    call_argument_positional,
    call_ellipsis_on_name,
    calling_convention_unknown,
    character_invalid,
    column_index_missing,
    comma_before_colon,
    comma_before_newline,
    comma_expected,
    comment_unterminated,
    compound_literal_expected,
    condition_expected,
    constant_undefined,
    declaration_count_mismatched,
    declaration_only,
    declaration_untyped,
    declaration_values_excess,
    defer_at_file_scope,
    defer_defer,
    defer_empty,
    defer_return,
    define_unsupported,
    directive_at_newline,
    directive_conflict_bounds,
    directive_conflict_type,
    directive_on_constant,
    directive_on_empty,
    directive_on_nothing,
    directive_on_statement,
    directive_repeated,
    directive_unknown,
    do_body_line,
    do_procedure_body,
    else_unattached,
    encoding_invalid,
    escape_character_invalid,
    escape_unknown,
    escape_unterminated,
    expression_not_simple,
    expression_single,
    field_directive_repeated,
    field_directive_unknown,
    field_empty,
    field_name_expected,
    field_name_keyword,
    field_name_polymorphic,
    field_name_specialized,
    field_names_mixed,
    field_prefix_disallowed,
    field_tag_disallowed,
    file_end,
    file_tag_feature_conflict,
    file_tag_feature_invalid,
    file_tag_feature_negated,
    file_tag_misplaced,
    file_tag_negation_empty,
    file_tag_platform_invalid,
    file_tag_platform_separator,
    file_tag_space_missing,
    file_tag_subtarget_invalid,
    file_tag_unknown,
    file_tag_vet_invalid,
    float_digit_count,
    float_invalid,
    for_at_file_scope,
    for_in_unnamed,
    for_initializer_only,
    for_names_count,
    for_semicolon_expected,
    foreign_block_statement,
    foreign_import_blank,
    foreign_import_empty,
    foreign_import_in_procedure,
    foreign_invalid,
    if_at_file_scope,
    if_body_expected,
    import_collection_base,
    import_collection_missing,
    import_collection_system,
    import_in_procedure,
    import_in_when,
    import_path_invalid,
    import_using,
    include_unsupported,
    index_colon_expected,
    index_missing,
    inline_conflict,
    inline_operand_invalid,
    integer_invalid,
    label_target_invalid,
    literal_statement,
    not_in_misspelled,
    null_character,
    number_digits_missing,
    operand_expected,
    operator_postfix,
    operator_prefix,
    or_return_unwrapped,
    package_expected,
    package_name_blank,
    package_name_reserved,
    package_preceded,
    parameter_default_disallowed,
    parameter_default_repeated,
    parameter_ellipsis_names,
    parameter_ellipsis_repeated,
    parameter_ellipsis_trailing,
    parameter_ellipsis_type,
    partial_label,
    partial_repeated,
    partial_target_invalid,
    polymorphic_name_blank,
    polymorphic_names_mixed,
    polymorphic_parameter_missing,
    procedure_group_empty,
    procedure_require_results,
    procedure_tag_repeated,
    procedure_tag_unknown,
    procedure_type_tag,
    procedure_type_where,
    procedure_undefined_where,
    range_dots,
    relative_expected,
    relative_removed,
    return_at_file_scope,
    return_in_expression,
    reverse_repeated,
    reverse_target_invalid,
    rune_invalid,
    rune_unterminated,
    selector_expected,
    semicolon_expected,
    semicolon_in_type_expected,
    simple_at_file_scope,
    statement_expected,
    string_closing_content,
    string_escape_invalid,
    string_indentation_mixed,
    string_indentation_short,
    string_invalid,
    string_multiline_invalid,
    string_opening_content,
    string_triple_unterminated,
    string_unterminated,
    struct_tag_conflict,
    struct_tag_repeated,
    struct_tag_unknown,
    switch_at_file_scope,
    switch_in_unnamed,
    switch_names_count,
    tag_type_array,
    tag_type_enumerated,
    tag_type_matrix,
    tag_type_pointer,
    token_expected,
    type_expected,
    type_in_parentheses_expected,
    typeid_specialized,
    union_tag_conflict,
    union_tag_maybe,
    union_tag_repeated,
    union_tag_unknown,
    unroll_argument_missing,
    unroll_name_expected,
    using_invalid,
    using_name_repeated,
    when_body_expected,

    pub fn of_u8(value: u8) Tag {
        assert(value < tag_count);

        return @fromBackingInt(value);
    }

    pub fn kind(tag: Tag) Diagnostic.Kind {
        assert(tag != .none);

        return entries.getPtrConst(tag).kind;
    }
};

const Entry = struct {
    after: []const u8 = "",
    before: []const u8,
    kind: Diagnostic.Kind,
    subject: Subject = .none,
};

const Subject = enum {
    directive,
    expected,
    found,
    none,
    text,
};

const SymbolEntry = struct {
    kind: Kind,
    text: []const u8,
};

const entries: std.EnumArray(Tag, Entry) = .init(.{
    .none = .{ .before = "Invalid syntax", .kind = .unexpected_token },
    .asm_body_expected = .{
        .before = "Expected a body for an asm template",
        .kind = .unexpected_token,
    },
    .asm_instruction_expected = .{
        .after = "'",
        .before = "Expected an asm instruction, got '",
        .kind = .unexpected_token,
        .subject = .found,
    },
    .asm_operand_invalid = .{
        .after = "'",
        .before = "Invalid asm operand, found '",
        .kind = .unexpected_token,
        .subject = .found,
    },
    .asm_segment_invalid = .{
        .before = "Expected an asm register as the segment override",
        .kind = .unexpected_token,
    },
    .asm_specification_expected = .{
        .after = "'",
        .before = "Expected an asm specification that begins with an identifier, got '",
        .kind = .unexpected_token,
        .subject = .found,
    },
    .asm_specification_name_invalid = .{
        .after = "'",
        .before = "Expected #volatile, #clobber, #pure, or #align_stack, got '#",
        .kind = .invalid_directive,
        .subject = .text,
    },
    .asm_specification_tied = .{
        .before = "An asm specification for tied values cannot declare a type",
        .kind = .invalid_type,
    },
    .asm_specification_untied = .{
        .before = "An asm specification must specify a type, or a value if the value is tied",
        .kind = .expected_type,
    },
    .asm_value_invalid = .{
        .before = "Expected a register or scratch parameter",
        .kind = .unexpected_token,
    },
    .attribute_target_invalid = .{
        .before = "Expected a value or foreign declaration after an attribute",
        .kind = .invalid_declaration,
    },
    .backslash_newline_expected = .{
        .before = "Expected a newline after \\",
        .kind = .invalid_byte,
    },
    .binary_left_missing = .{
        .after = "'",
        .before = "No expression on the left-hand side of the binary operator '",
        .kind = .expected_expression,
        .subject = .found,
    },
    .binary_right_missing = .{
        .after = "'",
        .before = "Expected an expression on the right-hand side of the binary operator '",
        .kind = .expected_expression,
        .subject = .found,
    },
    .bit_field_name_repeated = .{
        .before = "'bit_field' fields do not support multiple names per field",
        .kind = .invalid_declaration,
    },
    .bit_field_type_missing = .{
        .before = "Expected a backing type for a 'bit_field'",
        .kind = .expected_type,
    },
    .bit_set_type_missing = .{
        .before = "Expected a type or range, got nothing",
        .kind = .expected_type,
    },
    .block_at_file_scope = .{
        .before = "You cannot use a block statement in the file scope",
        .kind = .invalid_statement,
    },
    .body_block = .{
        .before = "Expected a normal statement rather than a block statement",
        .kind = .invalid_statement,
    },
    .body_empty = .{
        .before = "Expected a non-empty statement",
        .kind = .invalid_statement,
    },
    .byte_order_mark_invalid = .{
        .before = "Illegal byte order mark",
        .kind = .invalid_byte,
    },
    .call_argument_missing = .{
        .after = "'",
        .before = "Expected an expression, not '",
        .kind = .expected_expression,
        .subject = .found,
    },
    .call_argument_positional = .{
        .before = "Positional arguments are not allowed after '..'",
        .kind = .invalid_expression,
    },
    .call_ellipsis_on_name = .{
        .before = "'..' must be applied to the value rather than the field name",
        .kind = .invalid_expression,
    },
    .calling_convention_unknown = .{
        .before = "Unknown procedure calling convention: ",
        .kind = .invalid_literal,
        .subject = .text,
    },
    .character_invalid = .{
        .before = "Illegal character: ",
        .kind = .invalid_byte,
        .subject = .text,
    },
    .column_index_missing = .{
        .before = "Matrix index expressions require both row and column indices",
        .kind = .expected_expression,
    },
    .comma_before_colon = .{
        .before = "A trailing comma before a colon is not allowed",
        .kind = .unexpected_token,
    },
    .comma_before_newline = .{
        .before = "Missing ',' before the newline",
        .kind = .unexpected_token,
    },
    .comma_expected = .{
        .before = "Expected a comma, got a ",
        .kind = .unexpected_token,
        .subject = .found,
    },
    .comment_unterminated = .{
        .before = "Multi-line comment not terminated",
        .kind = .unterminated_comment,
    },
    .compound_literal_expected = .{
        .before = "Expected a compound literal after #",
        .kind = .invalid_expression,
        .subject = .directive,
    },
    .condition_expected = .{
        .after = "'",
        .before = "Expected a condition, got '",
        .kind = .expected_condition_expression,
        .subject = .found,
    },
    .constant_undefined = .{
        .before = "All constant declarations must be defined",
        .kind = .missing_initializer,
    },
    .declaration_count_mismatched = .{
        .before = "A global declaration needs one expression for each name on the right-hand side",
        .kind = .invalid_declaration,
    },
    .declaration_only = .{
        .before = "Only declarations are allowed at file scope",
        .kind = .invalid_statement,
    },
    .declaration_untyped = .{
        .before = "Missing variable type or initialization",
        .kind = .expected_type,
    },
    .declaration_values_excess = .{
        .before = "Too many values on the right-hand side of the declaration",
        .kind = .invalid_declaration,
    },
    .defer_at_file_scope = .{
        .before = "You cannot use a defer statement in the file scope",
        .kind = .invalid_statement,
    },
    .defer_defer = .{
        .before = "You cannot defer a defer statement",
        .kind = .invalid_statement,
    },
    .defer_empty = .{
        .before = "Empty statement after defer",
        .kind = .invalid_statement,
    },
    .defer_return = .{
        .before = "You cannot defer a return statement",
        .kind = .invalid_return,
    },
    .define_unsupported = .{
        .before = "#define is not a valid declaration, Odin does not have a C-like preprocessor",
        .kind = .invalid_directive,
    },
    .directive_at_newline = .{
        .after = " cannot be followed by a newline",
        .before = "#",
        .kind = .invalid_directive,
        .subject = .directive,
    },
    .directive_conflict_bounds = .{
        .before = "#bounds_check and #no_bounds_check cannot be applied together",
        .kind = .invalid_directive,
    },
    .directive_conflict_type = .{
        .before = "#type_assert and #no_type_assert cannot be applied together",
        .kind = .invalid_directive,
    },
    .directive_on_constant = .{
        .after = " may only be applied to a variable declaration, " ++
            "and not a constant value declaration",
        .before = "#",
        .kind = .invalid_directive,
        .subject = .directive,
    },
    .directive_on_empty = .{
        .after = " cannot be applied to an empty statement ';'",
        .before = "#",
        .kind = .invalid_directive,
        .subject = .directive,
    },
    .directive_on_nothing = .{
        .before = "Invalid operand for #",
        .kind = .invalid_directive,
        .subject = .directive,
    },
    .directive_on_statement = .{
        .after = " may only be applied to a block, 'if', 'when', 'for', 'switch', " ++
            "'return', 'defer', an assignment, or a variable declaration",
        .before = "#",
        .kind = .invalid_directive,
        .subject = .directive,
    },
    .directive_repeated = .{
        .after = " has been applied multiple times",
        .before = "#",
        .kind = .invalid_directive,
        .subject = .directive,
    },
    .directive_unknown = .{
        .after = "'",
        .before = "Unknown tag directive used: '#",
        .kind = .invalid_directive,
        .subject = .directive,
    },
    .do_body_line = .{
        .before = "The body of a 'do' must be on the same line as its statement",
        .kind = .unexpected_token,
    },
    .do_procedure_body = .{
        .before = "'do' for procedure bodies is not allowed, prefer {}",
        .kind = .invalid_statement,
    },
    .else_unattached = .{
        .before = "'else' unattached to an 'if' statement",
        .kind = .unexpected_token,
    },
    .encoding_invalid = .{
        .before = "Illegal UTF-8 encoding",
        .kind = .invalid_byte,
    },
    .escape_character_invalid = .{
        .before = "Illegal character in an escape sequence",
        .kind = .invalid_literal,
    },
    .escape_unknown = .{
        .before = "Unknown escape sequence",
        .kind = .invalid_literal,
    },
    .escape_unterminated = .{
        .before = "Escape sequence was not terminated",
        .kind = .invalid_literal,
    },
    .expression_not_simple = .{
        .before = "Expected an expression, found a simple statement",
        .kind = .invalid_expression,
    },
    .expression_single = .{
        .before = "Expected 1 expression",
        .kind = .unexpected_token,
    },
    .field_directive_repeated = .{
        .before = "A prefix is given multiple times in this field list",
        .kind = .invalid_modifier,
    },
    .field_directive_unknown = .{
        .after = "'",
        .before = "Unknown prefix kind '#",
        .kind = .invalid_directive,
        .subject = .text,
    },
    .field_empty = .{
        .before = "Empty field declaration",
        .kind = .expected_identifier,
    },
    .field_name_expected = .{
        .before = "Expected an identifier",
        .kind = .expected_identifier,
    },
    .field_name_keyword = .{
        .after = "' is a keyword",
        .before = "Expected an identifier, '",
        .kind = .expected_identifier,
        .subject = .text,
    },
    .field_name_polymorphic = .{
        .before = "Expected a non-polymorphic identifier",
        .kind = .expected_identifier,
    },
    .field_name_specialized = .{
        .before = "Expected a polymorphic identifier without any specialization",
        .kind = .expected_identifier,
    },
    .field_names_mixed = .{
        .before = "Mixture of polymorphic and non-polymorphic identifiers",
        .kind = .invalid_parameter,
    },
    .field_prefix_disallowed = .{
        .before = "This prefix is not allowed within this field list",
        .kind = .invalid_modifier,
    },
    .field_tag_disallowed = .{
        .before = "Field tags are only allowed within structures",
        .kind = .invalid_parameter,
    },
    .file_end = .{
        .before = "Unexpected end of file",
        .kind = .unexpected_token,
    },
    .file_tag_feature_conflict = .{
        .before = "Only one integer-division-by-zero feature flag can be enabled",
        .kind = .invalid_directive,
    },
    .file_tag_feature_invalid = .{
        .before = "Invalid feature flag name",
        .kind = .invalid_directive,
    },
    .file_tag_feature_negated = .{
        .before = "This feature flag does not support notting with '!'",
        .kind = .invalid_directive,
    },
    .file_tag_misplaced = .{
        .before = "Lines starting with #+ (file tags) are only allowed before the package line",
        .kind = .invalid_directive,
    },
    .file_tag_negation_empty = .{
        .before = "Expected a name after '!'",
        .kind = .invalid_directive,
    },
    .file_tag_platform_invalid = .{
        .before = "Invalid build tag platform",
        .kind = .invalid_directive,
    },
    .file_tag_platform_separator = .{
        .before = "Invalid build tag: Missing ',' between platforms. Format: '#+build linux, " ++
            "windows amd64, darwin'",
        .kind = .invalid_directive,
    },
    .file_tag_space_missing = .{
        .before = "Expected a space after the name of the file tag",
        .kind = .invalid_directive,
    },
    .file_tag_subtarget_invalid = .{
        .before = "Invalid subtarget in the build tag",
        .kind = .invalid_directive,
    },
    .file_tag_unknown = .{
        .before = "Unknown file tag",
        .kind = .invalid_directive,
    },
    .file_tag_vet_invalid = .{
        .before = "Invalid vet flag name",
        .kind = .invalid_directive,
    },
    .float_digit_count = .{
        .before = "Invalid hexadecimal float, expected 4, 8, or 16 digits",
        .kind = .invalid_literal,
    },
    .float_invalid = .{
        .before = "Invalid float literal",
        .kind = .invalid_literal,
    },
    .for_at_file_scope = .{
        .before = "You cannot use a for statement in the file scope",
        .kind = .invalid_statement,
    },
    .for_in_unnamed = .{
        .before = "Prefer 'for _ in' over 'for in'",
        .kind = .unexpected_token,
    },
    .for_initializer_only = .{
        .before = "'for init; ; {' without a condition or post statement is not allowed",
        .kind = .expected_condition_expression,
    },
    .for_names_count = .{
        .before = "Expected either 1 or 2 identifiers",
        .kind = .too_many_range_variables,
    },
    .for_semicolon_expected = .{
        .after = "'",
        .before = "Expected ';' followed by a condition and a post statement, or an 'x in y' " ++
            "style loop, got '",
        .kind = .unexpected_token,
        .subject = .found,
    },
    .foreign_block_statement = .{
        .before = "Foreign blocks only allow procedure and variable declarations",
        .kind = .invalid_declaration,
    },
    .foreign_import_blank = .{
        .before = "Illegal foreign import name: '_'",
        .kind = .invalid_import,
    },
    .foreign_import_empty = .{
        .before = "A foreign import needs at least one path",
        .kind = .invalid_import,
    },
    .foreign_import_in_procedure = .{
        .before = "You cannot use foreign import within a procedure, it must be done at the " ++
            "file scope",
        .kind = .invalid_import,
    },
    .foreign_invalid = .{
        .before = "Invalid foreign declaration",
        .kind = .invalid_declaration,
    },
    .if_at_file_scope = .{
        .before = "You cannot use an if statement in the file scope",
        .kind = .invalid_statement,
    },
    .if_body_expected = .{
        .before = "Expected an if statement or a block statement after 'else'",
        .kind = .unexpected_token,
    },
    .import_collection_base = .{
        .before = "The packages 'builtin' and 'intrinsics' must be imported with the 'base' " ++
            "library collection",
        .kind = .invalid_import,
    },
    .import_collection_missing = .{
        .before = "Expected a collection name",
        .kind = .invalid_import,
    },
    .import_collection_system = .{
        .before = "The library collection 'system' is restricted to 'foreign import'",
        .kind = .invalid_import,
    },
    .import_in_procedure = .{
        .before = "Cannot use 'import' within a procedure, it must be done at the file scope",
        .kind = .invalid_import,
    },
    .import_in_when = .{
        .before = "Cannot use 'import' within a 'when' statement",
        .kind = .invalid_import,
    },
    .import_path_invalid = .{
        .before = "Invalid import path",
        .kind = .invalid_import,
    },
    .import_using = .{
        .before = "'using import' is not allowed, use the import name explicitly",
        .kind = .invalid_import,
    },
    .include_unsupported = .{
        .before = "#include is not a valid import declaration kind. Did you mean 'import'?",
        .kind = .invalid_directive,
    },
    .index_colon_expected = .{
        .before = "Expected a colon, not a range",
        .kind = .unexpected_token,
    },
    .index_missing = .{
        .before = "Expected an operand, got ]",
        .kind = .expected_expression,
    },
    .inline_conflict = .{
        .before = "Cannot apply both '#force_inline' and '#force_no_inline'",
        .kind = .invalid_directive,
    },
    .inline_operand_invalid = .{
        .before = "Expected a procedure literal or call after this directive",
        .kind = .invalid_directive,
    },
    .integer_invalid = .{
        .before = "Invalid integer literal",
        .kind = .invalid_literal,
    },
    .label_target_invalid = .{
        .before = "Labels can only be applied to a loop or switch statement",
        .kind = .invalid_label,
    },
    .literal_statement = .{
        .before = "Procedure literal evaluated but not used",
        .kind = .invalid_statement,
    },
    .not_in_misspelled = .{
        .before = "Did you mean 'not_in'?",
        .kind = .invalid_operator,
    },
    .null_character = .{
        .before = "Illegal character NUL",
        .kind = .null_byte,
    },
    .number_digits_missing = .{
        .before = "Invalid integer, the base prefix has no digits",
        .kind = .invalid_literal,
    },
    .operand_expected = .{
        .after = "'",
        .before = "Expected an operand, got '",
        .kind = .expected_expression,
        .subject = .found,
    },
    .operator_postfix = .{
        .after = "' operator is not supported",
        .before = "Postfix '",
        .kind = .invalid_operator,
        .subject = .text,
    },
    .operator_prefix = .{
        .after = "' operator is not supported",
        .before = "Unary '",
        .kind = .invalid_operator,
        .subject = .text,
    },
    .or_return_unwrapped = .{
        .before = "'or_return', 'or_break', and 'or_continue' must be wrapped in parentheses here",
        .kind = .invalid_expression,
    },
    .package_expected = .{
        .before = "Expected a package declaration at the beginning of the file",
        .kind = .unexpected_token,
    },
    .package_name_blank = .{
        .before = "Invalid package name '_'",
        .kind = .invalid_identifier,
    },
    .package_name_reserved = .{
        .after = "'",
        .before = "Use of reserved package name '",
        .kind = .invalid_identifier,
        .subject = .text,
    },
    .package_preceded = .{
        .before = "Expected only comments or lines starting with '#+' before the package " ++
            "declaration",
        .kind = .unexpected_token,
    },
    .parameter_default_disallowed = .{
        .before = "Default parameters are only allowed for procedures",
        .kind = .invalid_parameter,
    },
    .parameter_default_repeated = .{
        .before = "Default parameters can only be applied to single values",
        .kind = .invalid_parameter,
    },
    .parameter_ellipsis_names = .{
        .before = "Variadic parameters can only have one field name",
        .kind = .invalid_parameter,
    },
    .parameter_ellipsis_repeated = .{
        .before = "Extra variadic parameter after an ellipsis",
        .kind = .invalid_parameter,
    },
    .parameter_ellipsis_trailing = .{
        .before = "Extra parameter after an ellipsis",
        .kind = .rest_must_be_last,
    },
    .parameter_ellipsis_type = .{
        .before = "The variadic field is missing a type after '..'",
        .kind = .expected_type,
    },
    .partial_label = .{
        .before = "Incorrect use of the directive, use 'label: #partial switch'",
        .kind = .invalid_directive,
    },
    .partial_repeated = .{
        .before = "#partial already applied to a switch statement",
        .kind = .invalid_directive,
    },
    .partial_target_invalid = .{
        .before = "#partial can only be applied to a switch statement",
        .kind = .invalid_directive,
    },
    .polymorphic_name_blank = .{
        .before = "Invalid polymorphic type definition with a blank identifier",
        .kind = .invalid_identifier,
    },
    .polymorphic_names_mixed = .{
        .before = "Mixture of polymorphic $ names and normal identifiers is not allowed within " ++
            "record parameters",
        .kind = .invalid_parameter,
    },
    .polymorphic_parameter_missing = .{
        .before = "Expected at least 1 polymorphic parameter",
        .kind = .missing_parameter_name,
    },
    .procedure_group_empty = .{
        .before = "Expected at least 1 argument in a procedure group",
        .kind = .expected_expression,
    },
    .procedure_require_results = .{
        .before = "#require_results has been replaced by the attribute @(require_results) on " ++
            "the declaration",
        .kind = .invalid_directive,
    },
    .procedure_tag_repeated = .{
        .before = "Procedure tag already used: #",
        .kind = .invalid_directive,
        .subject = .directive,
    },
    .procedure_tag_unknown = .{
        .before = "Unknown procedure type tag #",
        .kind = .invalid_directive,
        .subject = .directive,
    },
    .procedure_type_tag = .{
        .before = "A procedure type cannot have suffix tags",
        .kind = .invalid_directive,
    },
    .procedure_type_where = .{
        .before = "'where' clauses are not allowed on procedure types",
        .kind = .invalid_type,
    },
    .procedure_undefined_where = .{
        .before = "'where' clauses are not allowed on procedure literals without a defined body",
        .kind = .invalid_type,
    },
    .range_dots = .{
        .before = "'..' for ranges is not allowed, did you mean '..<' or '..='?",
        .kind = .invalid_operator,
    },
    .relative_expected = .{
        .before = "Expected #relative(<integer type>) <type>",
        .kind = .invalid_directive,
    },
    .relative_removed = .{
        .before = "#relative types have been removed in favour of \"core:relative\"",
        .kind = .invalid_directive,
    },
    .return_at_file_scope = .{
        .before = "You cannot use a return statement in the file scope",
        .kind = .invalid_return,
    },
    .return_in_expression = .{
        .before = "You cannot use a return statement within an expression",
        .kind = .invalid_return,
    },
    .reverse_repeated = .{
        .before = "#reverse already applied to a 'for in' statement",
        .kind = .invalid_directive,
    },
    .reverse_target_invalid = .{
        .before = "#reverse can only be applied to a 'for in' statement",
        .kind = .invalid_directive,
    },
    .rune_invalid = .{
        .before = "Invalid rune literal",
        .kind = .invalid_literal,
    },
    .rune_unterminated = .{
        .before = "Rune literal not terminated",
        .kind = .unterminated_literal,
    },
    .selector_expected = .{
        .after = "'",
        .before = "Expected a selector, got '",
        .kind = .expected_identifier,
        .subject = .found,
    },
    .semicolon_expected = .{
        .after = "'",
        .before = "Expected ';', got '",
        .kind = .unexpected_token,
        .subject = .found,
    },
    .semicolon_in_type_expected = .{
        .before = "Expected a semicolon, got a ",
        .kind = .unexpected_token,
        .subject = .found,
    },
    .simple_at_file_scope = .{
        .before = "You cannot use a simple statement in the file scope",
        .kind = .invalid_statement,
    },
    .statement_expected = .{
        .after = "'",
        .before = "Expected a statement, got '",
        .kind = .unexpected_token,
        .subject = .found,
    },
    .string_closing_content = .{
        .before = "The closing delimiter of a multi-line string literal must be on its own line",
        .kind = .invalid_literal,
    },
    .string_escape_invalid = .{
        .before = "Invalid escape sequence in string literal",
        .kind = .invalid_literal,
    },
    .string_indentation_mixed = .{
        .before = "The indentation of this line does not match the closing delimiter of the " ++
            "multi-line string literal",
        .kind = .invalid_literal,
    },
    .string_indentation_short = .{
        .before = "This line is indented less than the closing delimiter of the multi-line " ++
            "string literal",
        .kind = .invalid_literal,
    },
    .string_invalid = .{
        .before = "Invalid string literal",
        .kind = .invalid_literal,
    },
    .string_multiline_invalid = .{
        .before = "Invalid multi-line string literal",
        .kind = .invalid_literal,
    },
    .string_opening_content = .{
        .before = "A multi-line string literal must begin on the line after the opening delimiter",
        .kind = .invalid_literal,
    },
    .string_triple_unterminated = .{
        .before = "Triple-quote multi-line string literal not terminated",
        .kind = .unterminated_literal,
    },
    .string_unterminated = .{
        .before = "String literal not terminated",
        .kind = .unterminated_literal,
    },
    .struct_tag_conflict = .{
        .before = "'#raw_union' cannot also be '#all_or_none'",
        .kind = .invalid_directive,
    },
    .struct_tag_repeated = .{
        .after = "'",
        .before = "Duplicate struct tag '#",
        .kind = .invalid_directive,
        .subject = .text,
    },
    .struct_tag_unknown = .{
        .after = "'",
        .before = "Invalid struct tag '#",
        .kind = .invalid_directive,
        .subject = .text,
    },
    .switch_at_file_scope = .{
        .before = "You cannot use a switch statement in the file scope",
        .kind = .invalid_statement,
    },
    .switch_in_unnamed = .{
        .before = "Prefer 'switch _ in' over 'switch in'",
        .kind = .unexpected_token,
    },
    .switch_names_count = .{
        .before = "Expected 1 name before 'in'",
        .kind = .unexpected_token,
    },
    .tag_type_array = .{
        .before = "Expected a fixed array type after this directive",
        .kind = .invalid_type,
    },
    .tag_type_enumerated = .{
        .before = "Expected an enumerated array type after this directive",
        .kind = .invalid_type,
    },
    .tag_type_matrix = .{
        .before = "Expected a matrix type after this directive",
        .kind = .invalid_type,
    },
    .tag_type_pointer = .{
        .before = "Expected an array or pointer type after this directive",
        .kind = .invalid_type,
    },
    .token_expected = .{
        .after = "'",
        .before = "Expected '",
        .kind = .unexpected_token,
        .subject = .expected,
    },
    .type_expected = .{
        .after = "'",
        .before = "Expected a type, got '",
        .kind = .expected_type,
        .subject = .found,
    },
    .type_in_parentheses_expected = .{
        .before = "Expected a type within the parentheses",
        .kind = .expected_type,
    },
    .typeid_specialized = .{
        .before = "Specialization of typeid is not allowed without polymorphic names",
        .kind = .invalid_type,
    },
    .union_tag_conflict = .{
        .before = "#shared_nil and #no_nil cannot be applied together",
        .kind = .invalid_directive,
    },
    .union_tag_maybe = .{
        .before = "#maybe functionality has been merged with the standard 'union' functionality",
        .kind = .invalid_directive,
    },
    .union_tag_repeated = .{
        .after = "'",
        .before = "Duplicate union tag '#",
        .kind = .invalid_directive,
        .subject = .text,
    },
    .union_tag_unknown = .{
        .after = "'",
        .before = "Invalid union tag '#",
        .kind = .invalid_directive,
        .subject = .text,
    },
    .unroll_argument_missing = .{
        .before = "#unroll expected at least 1 argument, got 0",
        .kind = .expected_expression,
    },
    .unroll_name_expected = .{
        .before = "Expected an identifier for 'key=value'",
        .kind = .expected_identifier,
    },
    .using_invalid = .{
        .before = "Illegal use of 'using' statement",
        .kind = .invalid_statement,
    },
    .using_name_repeated = .{
        .before = "Cannot apply 'using' to more than one of the same type",
        .kind = .invalid_modifier,
    },
    .when_body_expected = .{
        .before = "Expected a when statement or a block statement after 'else'",
        .kind = .unexpected_token,
    },
});

const operator_symbols = [_]SymbolEntry{
    .{ .kind = .ampersand, .text = "&" },
    .{ .kind = .ampersand_ampersand, .text = "&&" },
    .{ .kind = .ampersand_ampersand_equal, .text = "&&=" },
    .{ .kind = .ampersand_equal, .text = "&=" },
    .{ .kind = .ampersand_tilde, .text = "&~" },
    .{ .kind = .ampersand_tilde_equal, .text = "&~=" },
    .{ .kind = .arrow, .text = "->" },
    .{ .kind = .at, .text = "@" },
    .{ .kind = .bang, .text = "!" },
    .{ .kind = .bang_equal, .text = "!=" },
    .{ .kind = .bar, .text = "|" },
    .{ .kind = .bar_bar, .text = "||" },
    .{ .kind = .bar_bar_equal, .text = "||=" },
    .{ .kind = .bar_equal, .text = "|=" },
    .{ .kind = .brace_close, .text = "}" },
    .{ .kind = .brace_open, .text = "{" },
    .{ .kind = .bracket_close, .text = "]" },
    .{ .kind = .bracket_open, .text = "[" },
    .{ .kind = .caret, .text = "^" },
    .{ .kind = .colon, .text = ":" },
    .{ .kind = .colon_colon, .text = ":" },
    .{ .kind = .colon_equal, .text = ":" },
    .{ .kind = .comma, .text = "," },
    .{ .kind = .directive, .text = "#" },
    .{ .kind = .dollar, .text = "$" },
    .{ .kind = .dot, .text = "." },
    .{ .kind = .dot_dot, .text = ".." },
    .{ .kind = .dot_dot_equal, .text = "..=" },
    .{ .kind = .dot_dot_less, .text = "..<" },
    .{ .kind = .equal, .text = "=" },
    .{ .kind = .equal_equal, .text = "==" },
    .{ .kind = .greater, .text = ">" },
    .{ .kind = .greater_equal, .text = ">=" },
    .{ .kind = .greater_greater, .text = ">>" },
    .{ .kind = .greater_greater_equal, .text = ">>=" },
    .{ .kind = .hash, .text = "#" },
    .{ .kind = .less, .text = "<" },
    .{ .kind = .less_equal, .text = "<=" },
    .{ .kind = .less_less, .text = "<<" },
    .{ .kind = .less_less_equal, .text = "<<=" },
    .{ .kind = .minus, .text = "-" },
    .{ .kind = .minus_equal, .text = "-=" },
    .{ .kind = .minus_minus, .text = "--" },
    .{ .kind = .minus_minus_minus, .text = "---" },
    .{ .kind = .paren_close, .text = ")" },
    .{ .kind = .paren_open, .text = "(" },
    .{ .kind = .percent, .text = "%" },
    .{ .kind = .percent_equal, .text = "%=" },
    .{ .kind = .percent_percent, .text = "%%" },
    .{ .kind = .percent_percent_equal, .text = "%%=" },
    .{ .kind = .plus, .text = "+" },
    .{ .kind = .plus_equal, .text = "+=" },
    .{ .kind = .plus_plus, .text = "++" },
    .{ .kind = .question, .text = "?" },
    .{ .kind = .semicolon, .text = ";" },
    .{ .kind = .slash, .text = "/" },
    .{ .kind = .slash_equal, .text = "/=" },
    .{ .kind = .star, .text = "*" },
    .{ .kind = .star_equal, .text = "*=" },
    .{ .kind = .star_star, .text = "**" },
    .{ .kind = .tilde, .text = "~" },
    .{ .kind = .tilde_equal, .text = "~=" },
};

const directive_name_ends: []const u8 = " \t\r\n\"#(),:;=[]{}";
const file_end_symbol: []const u8 = "EOF";
const message_bytes_max: u32 = 256;
const tag_count: u8 = @intCast(@typeInfo(Tag).@"enum".field_names.len);

comptime {
    assert(tag_count == 188);
    assert(@backingInt(Tag.none) == 0);
}

pub fn symbol(kind: Kind) []const u8 {
    @setEvalBranchQuota(16_384);
    assert(kind.is_token());
    assert(kind != .comment);
    assert(kind != .comment_block);

    const text = switch (kind) {
        .character => "rune",
        .comment_tag => "FileTag",
        .error_token => "invalid token",
        .float => "float",
        .identifier => "identifier",
        .newline => "newline",
        .number => "integer",
        .text => "string",
        inline else => |tag| comptime symbol_of(tag),
    };

    assert(text.len > 0);

    return text;
}

pub fn write(
    diagnostic: *const Diagnostic,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(diagnostic.span.end() <= source.len);
    assert(diagnostic.detail != 0);

    const entry = entries.getPtrConst(.of_u8(diagnostic.detail));

    try out.writeAll(entry.before);

    switch (entry.subject) {
        .directive => try out.writeAll(directive_name(source, diagnostic.span.offset)),
        .expected => {
            try out.writeAll(symbol(diagnostic.expected_kind(Kind).?));
            try out.writeAll("', got '");
            try out.writeAll(found_symbol(diagnostic));
        },
        .found => try out.writeAll(found_symbol(diagnostic)),
        .none => {},
        .text => try out.writeAll(diagnostic.span.text(source)),
    }

    try out.writeAll(entry.after);
}

fn directive_name(source: []const u8, offset: u32) []const u8 {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset <= source.len);

    const text = source[offset..];
    const name = std.mem.cutPrefix(u8, text, "#") orelse text;
    const length = std.mem.findAny(u8, name, directive_name_ends) orelse name.len;

    return name[0..length];
}

fn found_symbol(diagnostic: *const Diagnostic) []const u8 {
    assert(diagnostic.detail != 0);

    const kind = diagnostic.found_kind(Kind) orelse return file_end_symbol;

    assert(kind.is_token());

    return symbol(kind);
}

fn symbol_of(comptime kind: Kind) []const u8 {
    comptime assert(kind.is_token() or kind.is_node());
    if (kind.is_node()) return "node";

    for (operator_symbols) |entry| {
        if (entry.kind == kind) return entry.text;
    }

    const name = @tagName(kind);

    return std.mem.cutSuffix(u8, name, "_keyword") orelse name;
}

test "every tag writes one line that ends without a period" {
    const source = "#name";

    for (1..tag_count) |value| {
        const tag: Tag = .of_u8(@intCast(value));

        const diagnostic: Diagnostic = .{
            .detail = @backingInt(tag),
            .expected = @backingInt(Kind.identifier),
            .found = @backingInt(Kind.newline),
            .is_note = false,
            .is_semantic = false,
            .kind = tag.kind(),
            .span = .{ .offset = 0, .length = source.len },
        };

        var buffer: [message_bytes_max]u8 = undefined;
        var out: std.Io.Writer = .fixed(&buffer);

        try write(&diagnostic, source, &out);

        const message = out.buffered();

        try std.testing.expect(message.len > 0);
        try std.testing.expect(message[message.len - 1] != '.');
        try std.testing.expectEqual(null, std.mem.findScalar(u8, message, '\n'));
    }
}

test "every token that an error can name has a symbol" {
    for (std.enums.values(Kind)) |kind| {
        const is_named = switch (kind) {
            .comment, .comment_block => false,
            else => kind.is_token(),
        };

        if (is_named) try std.testing.expect(symbol(kind).len > 0);
    }

    try std.testing.expectEqualStrings("FileTag", symbol(.comment_tag));
}

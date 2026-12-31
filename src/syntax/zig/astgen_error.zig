const std = @import("std");
const assert = std.debug.assert;
const Span = @import("../../stdx.zig").bounded.Span;

pub const CompileError = struct {
    detail: Detail = .none,
    kind: CompileErrorKind,
    main: u32,
    note_count: u16 = 0,
    note_start: u32 = 0,
    span: Span,

    pub fn message_write(
        held: *const CompileError,
        source: []const u8,
        out: *std.Io.Writer,
    ) std.Io.Writer.Error!void {
        assert(held.span.end() <= source.len);
        assert(held.span.offset <= held.main);
        assert(held.main <= held.span.end());

        switch (held.kind) {
            .address_space_local => try detail_text_write(out, source, held.detail, &.{
                .prefix = "cannot set address space of local variable '",
                .suffix = "'",
            }),
            .builtin_arguments => try arguments_write(out, held.detail),
            .builtin_arguments_two_min => try arguments_min_write(out, held.detail),
            .builtin_invalid => try detail_text_write(out, source, held.detail, &.{
                .prefix = "invalid builtin function: '",
                .suffix = "'",
            }),
            .builtin_outside_function => try detail_text_write(out, source, held.detail, &.{
                .prefix = "'",
                .suffix = "' outside function scope",
            }),
            .builtin_redundant => try detail_text_write(out, source, held.detail, &.{
                .prefix = "redundant ",
                .suffix = "",
            }),
            .destructure_count => try destructure_count_write(out, held.detail),
            .number_leading_zero => try detail_text_write(out, source, held.detail, &.{
                .prefix = "number '",
                .suffix = "' has leading zero",
            }),
            .result_type_unknown => try result_type_write(out, held.detail),
            .section_local => try detail_text_write(out, source, held.detail, &.{
                .prefix = "cannot set section of local variable '",
                .suffix = "'",
            }),
            else => try span_message_write(held, source, out),
        }
    }

    pub fn notes_of(held: *const CompileError, notes: []const Note) []const Note {
        assert(held.note_start <= notes.len);
        assert(held.note_count <= notes.len - held.note_start);

        return notes[held.note_start..][0..held.note_count];
    }
};

pub const Note = struct {
    kind: NoteKind,
    main: u32,
    span: Span,

    pub fn message_write(
        note: Note,
        source: []const u8,
        out: *std.Io.Writer,
    ) std.Io.Writer.Error!void {
        assert(note.span.end() <= source.len);
        assert(note.span.offset <= note.main);
        assert(note.main <= note.span.end());

        const text = note.span.text(source);

        switch (note.kind) {
            .consider_quoted_identifier => try out.print(
                "consider using @\"{s}\" to disambiguate",
                .{text},
            ),
            .parameter_name_annotate => try out.print(
                "if this is a name, annotate its type: '{s}: T'",
                .{text},
            ),
            .parameter_type_name => try out.print(
                "if this is a type, give it a name: 'name: {s}'",
                .{text},
            ),
            else => try out.writeAll(note.kind.message()),
        }
    }
};

pub const NoteKind = union(enum) {
    also_declared_here,
    captured_value_here,
    consider_const,
    consider_else,
    consider_quoted_identifier,
    consider_tagged_union,
    container_declared_here: ContainerKind,
    control_flow_diverted,
    crosses_namespace,
    declaration_previous,
    declared_here,
    declared_mutable_here,
    declared_runtime_known_here,
    defer_expression_here,
    definition_previous,
    destructure_no_result_type,
    duplicate_decltest,
    duplicate_name,
    duplicate_test,
    else_prong_previous,
    local_declared_here: Category,
    marked_non_exhaustive,
    nosuspend_block_here,
    other_nosuspend_block,
    other_suspend_block,
    parameter_name_annotate,
    parameter_type_name,
    result_destructured_here,
    tag_value_specified,
    tuple_field_here,
    underscore_prong_previous,
    use_as_result_type,
    use_float_signed_zero,
    use_integer_zero,
    use_octal_prefix,
    used_here,
    value_used_here,
    zon_allowed_identifiers,
    zon_enum_literal_hint,
    zon_parentheses_redundant,
    zon_replace_type_with_dot,
    zon_void_enum_literal,

    pub const Tag = std.meta.Tag(NoteKind);

    pub fn message(kind: NoteKind) []const u8 {
        const text: []const u8 = switch (kind) {
            .container_declared_here => |container| switch (container) {
                inline else => |held| @tagName(held) ++ " declared here",
            },
            .local_declared_here => |category| switch (category) {
                inline else => |held| comptime held.name() ++ " declared here",
            },
            else => note_messages.get(kind).?,
        };

        assert(text.len > 0);
        assert(std.mem.findScalar(u8, text, '\n') == null);

        return text;
    }
};

pub const CastBuiltin = enum(u8) {
    addrspace_cast,
    align_cast,
    bit_cast,
    enum_from_int,
    error_cast,
    field_parent_pointer,
    float_cast,
    float_from_int,
    from_backing_int,
    int_cast,
    int_from_float,
    pointer_cast,
    pointer_from_int,
    splat,
    truncate,

    pub fn name(builtin: CastBuiltin) []const u8 {
        const text: []const u8 = switch (builtin) {
            .addrspace_cast => "@addrSpaceCast",
            .align_cast => "@alignCast",
            .bit_cast => "@bitCast",
            .enum_from_int => "@enumFromInt",
            .error_cast => "@errorCast",
            .field_parent_pointer => "@fieldParentPtr",
            .float_cast => "@floatCast",
            .float_from_int => "@floatFromInt",
            .from_backing_int => "@fromBackingInt",
            .int_cast => "@intCast",
            .int_from_float => "@intFromFloat",
            .pointer_cast => "@ptrCast",
            .pointer_from_int => "@ptrFromInt",
            .splat => "@splat",
            .truncate => "@truncate",
        };

        assert(text.len > 1);
        assert(text[0] == '@');

        return text;
    }
};

pub const Decoder = struct {
    bytes: []const u8,
    index: u32,
    pending: [4]u8,
    pending_count: u8,
    pending_index: u8,
    quoted: bool,

    pub fn init(text: []const u8) Decoder {
        assert(text.len > 0);
        assert(text.len <= std.math.maxInt(u32));

        const at_quoted = text.len >= 3 and text[0] == '@' and text[1] == '"';
        const string = text.len >= 2 and text[0] == '"';
        const start: u32 = if (at_quoted) 2 else if (string) 1 else 0;

        return .{
            .bytes = text,
            .index = start,
            .pending = undefined,
            .pending_count = 0,
            .pending_index = 0,
            .quoted = at_quoted or string,
        };
    }

    pub fn next(decoder: *Decoder) ?u8 {
        assert(decoder.index <= decoder.bytes.len);
        assert(decoder.pending_index <= decoder.pending_count);

        if (decoder.pending_index < decoder.pending_count) {
            const byte = decoder.pending[decoder.pending_index];

            decoder.pending_index += 1;

            return byte;
        }

        if (decoder.index >= decoder.bytes.len) return null;

        const byte = decoder.bytes[decoder.index];
        const special = decoder.quoted and (byte == '"' or byte == '\\');

        if (!special) {
            decoder.index += 1;
            return byte;
        }

        if (byte == '"') {
            decoder.index = @intCast(decoder.bytes.len);
            return null;
        }

        return decoder.escape();
    }

    pub fn write(out: *std.Io.Writer, text: []const u8) std.Io.Writer.Error!void {
        assert(text.len > 0);
        assert(text.len <= std.math.maxInt(u32));

        var decoder: Decoder = .init(text);

        for (0..text.len + 1) |_| {
            const byte = decoder.next() orelse return;

            try out.writeByte(byte);
        }

        unreachable;
    }

    fn escape(decoder: *Decoder) ?u8 {
        assert(decoder.index < decoder.bytes.len);
        assert(decoder.bytes[decoder.index] == '\\');

        const escape_index = decoder.index + 1;
        var offset: usize = decoder.index;
        const parsed = std.zig.string_literal.parseEscapeSequence(decoder.bytes, &offset);
        const codepoint = switch (parsed) {
            .success => |held| held,
            .failure => {
                decoder.index = @intCast(decoder.bytes.len);
                return null;
            },
        };

        decoder.index = @intCast(offset);

        assert(offset > escape_index - 1);
        assert(offset <= decoder.bytes.len);

        if (decoder.bytes[escape_index] != 'u') {
            assert(codepoint <= std.math.maxInt(u8));

            return @intCast(codepoint);
        }

        const count = std.unicode.utf8Encode(codepoint, &decoder.pending) catch {
            decoder.index = @intCast(decoder.bytes.len);
            return null;
        };

        assert(count >= 1);

        decoder.pending_count = count;
        decoder.pending_index = 1;

        return decoder.pending[0];
    }
};

pub const Detail = union(enum) {
    builtin: CastBuiltin,
    count: Count,
    none,
    number_base: NumberBase,
    span: Span,

    pub const Count = struct {
        expected: u32,
        found: u32,
    };
};

pub const NumberBase = enum(u8) {
    binary,
    decimal,
    hex,
    octal,
};

pub const CompileErrorKind = union(enum) {
    address_space_local,
    array_size_infer,
    assembly_global_operands,
    assembly_global_volatile,
    assembly_inputs_overflow,
    assembly_output_value_multiple,
    assembly_outputs_overflow,
    assembly_volatile_missing,
    assignment_invalid,
    backing_integer_non_packed,
    branch_hint_position,
    break_defer,
    break_outside_loop,
    builtin_arguments,
    builtin_arguments_one_min,
    builtin_arguments_two_min,
    builtin_invalid,
    builtin_outside_function,
    builtin_redundant,
    c_pointer_allowzero,
    c_variadic_start,
    callconv_inline,
    capture_discard,
    capture_error_discard,
    capture_range_reference,
    capture_tag_discard,
    capture_tag_error_union,
    comptime_const_redundant,
    comptime_field_default_missing,
    comptime_redundant,
    comptime_variable_redundant,
    continue_defer,
    continue_loop_operand,
    continue_operand_unlabeled,
    continue_outside_loop,
    continue_outside_target,
    continue_switch_operand_missing,
    declaration_shadows: Category,
    decltest_duplicate,
    destructure_count,
    destructure_empty,
    destructure_struct,
    discard_pointless: Category,
    enum_field_align,
    enum_field_comptime,
    enum_field_name_missing,
    enum_field_type,
    enum_layout,
    enum_mark_last,
    enum_mark_value,
    enum_tag_type_missing,
    enum_value_tag_type_missing,
    error_set_duplicate,
    extern_initializer,
    file_tuple,
    for_capture_extra,
    for_counter_discard,
    for_input_uncaptured,
    for_unbounded,
    function_body_missing,
    function_name_missing,
    function_prototype_inferred_error,
    function_type_addrspace,
    function_type_align,
    function_type_inferred_error,
    function_type_linksection,
    function_type_named,
    identifier_empty,
    identifier_null,
    identifier_undeclared,
    identifier_underscore,
    import_operand,
    import_path_empty,
    import_path_null,
    in_comptime_redundant,
    inline_redundant,
    integer_bit_width_exceeded,
    integer_leading_zero,
    integer_signed_zero,
    label_block_unused,
    label_for_unused,
    label_not_found,
    label_redefinition,
    label_switch_unused,
    label_while_unused,
    library_name_empty,
    library_name_null,
    literal_character_empty,
    literal_escape_invalid,
    literal_hex_digit_expected,
    literal_hex_digit_or_brace_expected,
    literal_left_brace_expected,
    literal_right_brace_expected,
    literal_single_quote_expected,
    literal_unicode_codepoint_invalid,
    literal_unicode_escape_empty,
    local_address_expired,
    local_never_mutated,
    local_unused: Category,
    member_duplicate: ContainerKind,
    mutable_inaccessible,
    namespace_capture_count,
    noalias_overflow,
    nosuspend_redundant,
    number_base_float,
    number_base_uppercase,
    number_digit_after_base,
    number_digit_after_special,
    number_digit_before_exponent,
    number_digit_before_separator,
    number_digit_before_special,
    number_digit_invalid,
    number_exponent_digit_invalid,
    number_exponent_duplicate,
    number_exponent_period,
    number_exponent_sign,
    number_leading_zero,
    number_negative_zero,
    number_separator_repeated,
    number_separator_trailing,
    opaque_field,
    opaque_layout,
    packed_struct_field_align,
    packed_union_field_align,
    parameter_name_missing,
    parameter_name_or_type_missing,
    pointer_discard,
    pointer_qualifier_extra,
    primitive_shadow,
    redeclaration: Category,
    reference_ambiguous,
    result_type_unknown,
    return_defer,
    return_outside_function,
    section_local,
    shadows_declaration: Category,
    shadows_outer: Shadow,
    string_compare: Equality,
    struct_field_comptime_layout: Layout,
    struct_field_duplicate,
    struct_init_array,
    suspend_nested,
    suspend_nosuspend,
    switch_else_multiple,
    switch_error_capture_reference,
    switch_string,
    switch_underscore_error,
    switch_underscore_inline,
    switch_underscore_multiple,
    test_local: Category,
    test_name_duplicate,
    test_name_empty,
    test_name_null,
    test_primitive,
    threadlocal_constant,
    try_defer,
    try_outside_function,
    tuple_backing_integer,
    tuple_declaration,
    tuple_field_align,
    tuple_field_count,
    tuple_field_default,
    tuple_field_named,
    tuple_layout: Layout,
    union_enum_tag_layout: Layout,
    union_field_comptime,
    union_field_name_missing,
    union_field_type_missing,
    union_tag_inferred_required,
    union_tag_type_missing,
    unreachable_code,
    variable_type_infer,
    variable_uninitialized,
    zon_array_access,
    zon_asm,
    zon_block,
    zon_builtin_call,
    zon_comptime,
    zon_control_flow,
    zon_error,
    zon_field_access,
    zon_grouping,
    zon_identifier,
    zon_negation,
    zon_operator,
    zon_optional,
    zon_pointer,
    zon_slice,
    zon_type,
    zon_void,

    pub const Tag = std.meta.Tag(CompileErrorKind);

    pub fn message(kind: CompileErrorKind) []const u8 {
        const text: []const u8 = switch (kind) {
            .declaration_shadows => |category| switch (category) {
                inline else => |held| "declaration shadows " ++ comptime held.name() ++
                    " from outer scope",
            },
            .discard_pointless => |category| switch (category) {
                inline else => |held| "pointless discard of " ++ comptime held.name(),
            },
            .local_unused => |category| switch (category) {
                inline else => |held| "unused " ++ comptime held.name(),
            },
            .member_duplicate => |container| switch (container) {
                inline else => |held| "duplicate " ++ @tagName(held) ++ " member name",
            },
            .redeclaration => |category| switch (category) {
                inline else => |held| "redeclaration of " ++ comptime held.name(),
            },
            .shadows_declaration => |category| switch (category) {
                inline else => |held| comptime held.name() ++ " shadows declaration",
            },
            .shadows_outer => |shadow| shadow.message(),
            .string_compare => |equality| equality.message(),
            .struct_field_comptime_layout => |layout| switch (layout) {
                inline else => |held| @tagName(held) ++ " struct fields cannot be marked comptime",
            },
            .test_local => |category| switch (category) {
                inline else => |held| "cannot test a " ++ comptime held.name(),
            },
            .tuple_layout => |layout| switch (layout) {
                inline else => |held| @tagName(held) ++ " tuples are not supported",
            },
            .union_enum_tag_layout => |layout| switch (layout) {
                inline else => |held| @tagName(held) ++ " union does not support enum tag type",
            },
            else => messages.get(kind).?,
        };

        assert(text.len > 0);
        assert(std.mem.findScalar(u8, text, '\n') == null);

        return text;
    }
};

pub const Category = enum(u3) {
    capture,
    function_parameter,
    local_constant,
    local_variable,
    switch_tag_capture,

    pub fn name(category: Category) []const u8 {
        const text: []const u8 = switch (category) {
            .capture => "capture",
            .function_parameter => "function parameter",
            .local_constant => "local constant",
            .local_variable => "local variable",
            .switch_tag_capture => "switch tag capture",
        };

        assert(text.len > 0);
        assert(text[0] != ' ');

        return text;
    }
};

pub const ContainerKind = enum(u8) {
    @"enum",
    @"opaque",
    @"struct",
    @"union",
};

pub const Equality = enum(u8) {
    equal,
    not_equal,

    fn message(equality: Equality) []const u8 {
        const text: []const u8 = switch (equality) {
            .equal => "cannot compare strings with ==",
            .not_equal => "cannot compare strings with !=",
        };

        assert(text.len > 0);
        assert(std.mem.startsWith(u8, text, "cannot compare"));

        return text;
    }
};

pub const Layout = enum(u8) {
    @"extern",
    @"packed",
};

pub const Shadow = struct {
    category: Category,
    previous: Category,

    fn message(shadow: Shadow) []const u8 {
        const text: []const u8 = switch (shadow.category) {
            inline else => |category| switch (shadow.previous) {
                inline else => |previous| comptime category.name() ++ " shadows " ++
                    previous.name() ++ " from outer scope",
            },
        };

        assert(text.len > 0);
        assert(std.mem.endsWith(u8, text, "from outer scope"));

        return text;
    }
};

const TextFrame = struct {
    prefix: []const u8,
    suffix: []const u8,
};

const messages = messages_block: {
    @setEvalBranchQuota(4_096);

    break :messages_block std.enums.EnumMap(CompileErrorKind.Tag, []const u8).init(.{
        .address_space_local = "cannot set address space of local variable",
        .array_size_infer = "unable to infer array size",
        .assembly_global_operands = "global assembly cannot have inputs, outputs, or clobbers",
        .assembly_global_volatile = "volatile is meaningless on global assembly",
        .assembly_inputs_overflow = "too many asm inputs",
        .assembly_output_value_multiple = "inline assembly allows up to one output value",
        .assembly_outputs_overflow = "too many asm outputs",
        .assembly_volatile_missing = "assembly expression with no output must be marked volatile",
        .assignment_invalid = "invalid left-hand side to assignment",
        .backing_integer_non_packed = "non-packed struct does not support backing integer type",
        .branch_hint_position = "'@branchHint' must appear as the first statement in a " ++
            "function or conditional branch",
        .break_defer = "cannot break out of defer expression",
        .break_outside_loop = "break expression outside loop",
        .builtin_arguments = "wrong number of builtin arguments",
        .builtin_arguments_one_min = "expected at least 1 argument, found 0",
        .builtin_arguments_two_min = "expected at least 2 arguments",
        .builtin_invalid = "invalid builtin function",
        .builtin_outside_function = "builtin outside function scope",
        .builtin_redundant = "redundant pointer cast builtin",
        .c_pointer_allowzero = "C pointers always allow address zero",
        .c_variadic_start = "'@cVaStart' in a non-variadic function",
        .callconv_inline = "explicit callconv incompatible with inline keyword",
        .capture_discard = "discard of capture; omit it instead",
        .capture_error_discard = "discard of error capture; omit it instead",
        .capture_range_reference = "cannot capture reference to range",
        .capture_tag_discard = "discard of tag capture; omit it instead",
        .capture_tag_error_union = "cannot capture tag of error union",
        .comptime_const_redundant = "'comptime const' is redundant; instead wrap the " ++
            "initialization expression with 'comptime'",
        .comptime_field_default_missing = "comptime field without default initialization value",
        .comptime_redundant = "redundant comptime keyword in already comptime scope",
        .comptime_variable_redundant = "'comptime var' is redundant in comptime scope",
        .continue_defer = "cannot continue out of defer expression",
        .continue_loop_operand = "cannot continue loop with operand",
        .continue_operand_unlabeled = "cannot continue with operand without label",
        .continue_outside_loop = "continue expression outside loop",
        .continue_outside_target = "continue outside of loop or labeled switch expression",
        .continue_switch_operand_missing = "cannot continue switch without operand",
        .decltest_duplicate = "duplicate decltest",
        .destructure_count = "wrong number of elements for destructure",
        .destructure_empty = "empty initializer cannot be destructured",
        .destructure_struct = "struct value cannot be destructured",
        .enum_field_align = "enum fields cannot be aligned",
        .enum_field_comptime = "enum fields cannot be marked comptime",
        .enum_field_name_missing = "enum field missing name",
        .enum_field_type = "enum fields do not have types",
        .enum_layout = "enums do not support 'packed' or 'extern'; instead provide an " ++
            "explicit integer tag type",
        .enum_mark_last = "'_' field of non-exhaustive enum must be last",
        .enum_mark_value = "'_' is used to mark an enum as non-exhaustive and cannot be " ++
            "assigned a value",
        .enum_tag_type_missing = "non-exhaustive enum missing integer tag type",
        .enum_value_tag_type_missing = "explicitly valued enum missing integer tag type",
        .error_set_duplicate = "duplicate error set field",
        .extern_initializer = "extern variables have no initializers",
        .file_tuple = "file cannot be a tuple",
        .for_capture_extra = "extra capture in for loop",
        .for_counter_discard = "discard of unbounded counter",
        .for_input_uncaptured = "for input is not captured",
        .for_unbounded = "unbounded for loop",
        .function_body_missing = "non-extern function has no body",
        .function_name_missing = "missing function name",
        .function_prototype_inferred_error = "function prototype may not have inferred error set",
        .function_type_addrspace = "function type cannot have an addrspace",
        .function_type_align = "function type cannot have an alignment",
        .function_type_inferred_error = "function type cannot have an inferred error set",
        .function_type_linksection = "function type cannot have a linksection",
        .function_type_named = "function type cannot have a name",
        .identifier_empty = "identifier cannot be empty",
        .identifier_null = "identifier cannot contain null bytes",
        .identifier_undeclared = "use of undeclared identifier",
        .identifier_underscore = "'_' used as an identifier without @\"_\" syntax",
        .import_operand = "@import operand must be a string literal",
        .import_path_empty = "import path cannot be empty",
        .import_path_null = "import path cannot contain null bytes",
        .in_comptime_redundant = "redundant '@inComptime' in comptime scope",
        .inline_redundant = "redundant inline keyword in comptime scope",
        .integer_bit_width_exceeded = "primitive integer type exceeds maximum bit width of 65535",
        .integer_leading_zero = "primitive integer type has leading zero",
        .integer_signed_zero = "signed integer cannot have bit width 0",
        .label_block_unused = "unused block label",
        .label_for_unused = "unused for loop label",
        .label_not_found = "label not found",
        .label_redefinition = "redefinition of label",
        .label_switch_unused = "unused switch label",
        .label_while_unused = "unused while loop label",
        .library_name_empty = "library name cannot be empty",
        .library_name_null = "library name cannot contain null bytes",
        .literal_character_empty = "empty character literal",
        .literal_escape_invalid = "invalid escape character",
        .literal_hex_digit_expected = "expected hex digit",
        .literal_hex_digit_or_brace_expected = "expected hex digit or '}'",
        .literal_left_brace_expected = "expected '{'",
        .literal_right_brace_expected = "expected '}'",
        .literal_single_quote_expected = "expected single quote (')",
        .literal_unicode_codepoint_invalid = "unicode escape does not correspond to a valid " ++
            "unicode scalar value",
        .literal_unicode_escape_empty = "empty unicode escape sequence",
        .local_address_expired = "returning address of expired local variable",
        .local_never_mutated = "local variable is never mutated",
        .mutable_inaccessible = "mutable local not accessible from here",
        .namespace_capture_count = "this compiler implementation only supports up to 65536 " ++
            "captures per namespace",
        .noalias_overflow = "this compiler implementation only supports 'noalias' on the " ++
            "first 32 parameters",
        .nosuspend_redundant = "redundant nosuspend block",
        .number_base_float = "invalid base for float literal",
        .number_base_uppercase = "base prefix must be lowercase",
        .number_digit_after_base = "expected a digit after base prefix",
        .number_digit_after_special = "expected digit after special character",
        .number_digit_before_exponent = "expected digit before exponent",
        .number_digit_before_separator = "expected digit before digit separator",
        .number_digit_before_special = "expected digit before special character",
        .number_digit_invalid = "invalid digit for base",
        .number_exponent_digit_invalid = "invalid digit in exponent",
        .number_exponent_duplicate = "duplicate exponent",
        .number_exponent_period = "unexpected period after exponent",
        .number_exponent_sign = "sign cannot follow digit in hex base",
        .number_leading_zero = "number has leading zero",
        .number_negative_zero = "integer literal '-0' is ambiguous",
        .number_separator_repeated = "repeated digit separator",
        .number_separator_trailing = "trailing digit separator",
        .opaque_field = "opaque types cannot have fields",
        .opaque_layout = "opaque types do not support 'packed' or 'extern'",
        .packed_struct_field_align = "unable to override alignment of packed struct fields",
        .packed_union_field_align = "unable to override alignment of packed union fields",
        .parameter_name_missing = "missing parameter name",
        .parameter_name_or_type_missing = "missing parameter name or type",
        .pointer_discard = "pointer modifier invalid on discard",
        .pointer_qualifier_extra = "Extra pointer qualifier",
        .primitive_shadow = "name shadows primitive",
        .reference_ambiguous = "ambiguous reference",
        .result_type_unknown = "builtin must have a known result type",
        .return_defer = "cannot return from defer expression",
        .return_outside_function = "'return' outside function scope",
        .section_local = "cannot set section of local variable",
        .struct_field_duplicate = "duplicate struct field name",
        .struct_init_array = "initializing array with struct syntax",
        .suspend_nested = "cannot suspend inside suspend block",
        .suspend_nosuspend = "suspend inside nosuspend block",
        .switch_else_multiple = "multiple else prongs in switch expression",
        .switch_error_capture_reference = "error set cannot be captured by reference",
        .switch_string = "cannot switch on strings",
        .switch_underscore_error = "'_' prong is not allowed when switching on errors",
        .switch_underscore_inline = "cannot inline '_' prong",
        .switch_underscore_multiple = "multiple '_' prongs in switch expression",
        .test_name_duplicate = "duplicate test name",
        .test_name_empty = "empty test name must be omitted",
        .test_name_null = "test name cannot contain null bytes",
        .test_primitive = "cannot test a primitive",
        .threadlocal_constant = "threadlocal variable cannot be constant",
        .try_defer = "'try' not allowed inside defer expression",
        .try_outside_function = "'try' outside function scope",
        .tuple_backing_integer = "tuple does not support backing integer type",
        .tuple_declaration = "tuple declarations cannot contain declarations",
        .tuple_field_align = "tuple field has alignment",
        .tuple_field_count = "this compiler implementation only supports 65535 tuple fields",
        .tuple_field_default = "non-comptime tuple field has default initialization value",
        .tuple_field_named = "tuple field has a name",
        .union_field_comptime = "union fields cannot be marked comptime",
        .union_field_name_missing = "union field missing name",
        .union_field_type_missing = "union field missing type",
        .union_tag_inferred_required = "explicitly valued tagged union requires inferred enum " ++
            "tag type",
        .union_tag_type_missing = "explicitly valued tagged union missing integer tag type",
        .unreachable_code = "unreachable code",
        .variable_type_infer = "unable to infer variable type",
        .variable_uninitialized = "variables must be initialized",
        .zon_array_access = "array indexing is not allowed in ZON",
        .zon_asm = "inline asm is not allowed in ZON",
        .zon_block = "blocks are not allowed in ZON",
        .zon_builtin_call = "builtin function calls are not allowed in ZON",
        .zon_comptime = "keyword 'comptime' is not allowed in ZON",
        .zon_control_flow = "control flow is not allowed in ZON",
        .zon_error = "errors are not available in ZON",
        .zon_field_access = "field accesses are not allowed in ZON",
        .zon_grouping = "expression grouping is not allowed in ZON",
        .zon_identifier = "invalid expression",
        .zon_negation = "expected number or 'inf' after '-'",
        .zon_operator = "operator is not allowed in ZON",
        .zon_optional = "optionals are not available in ZON",
        .zon_pointer = "pointers are not available in ZON",
        .zon_slice = "slice operator is not allowed in ZON",
        .zon_type = "types are not available in ZON",
        .zon_void = "void literals are not available in ZON",
    });
};

const note_messages = note_messages_block: {
    @setEvalBranchQuota(4_096);

    break :note_messages_block std.enums.EnumMap(NoteKind.Tag, []const u8).init(.{
        .also_declared_here = "also declared here",
        .captured_value_here = "captured value here",
        .consider_const = "consider using 'const'",
        .consider_else = "consider using 'else'",
        .consider_quoted_identifier = "consider using quoted identifier to disambiguate",
        .consider_tagged_union = "consider 'union(enum)' here to make it a tagged union",
        .control_flow_diverted = "control flow is diverted here",
        .crosses_namespace = "crosses namespace boundary here",
        .declaration_previous = "previous declaration here",
        .declared_here = "declared here",
        .declared_mutable_here = "declared mutable here",
        .declared_runtime_known_here = "declared runtime-known here",
        .defer_expression_here = "defer expression here",
        .definition_previous = "previous definition here",
        .destructure_no_result_type = "destructure expressions do not provide a single " ++
            "result type",
        .duplicate_decltest = "duplicate decltest here",
        .duplicate_name = "duplicate name here",
        .duplicate_test = "duplicate test here",
        .else_prong_previous = "previous else prong here",
        .marked_non_exhaustive = "marked non-exhaustive here",
        .nosuspend_block_here = "nosuspend block here",
        .other_nosuspend_block = "other nosuspend block here",
        .other_suspend_block = "other suspend block here",
        .parameter_name_annotate = "if this is a name, annotate its type",
        .parameter_type_name = "if this is a type, give it a name",
        .result_destructured_here = "result destructured here",
        .tag_value_specified = "tag value specified here",
        .tuple_field_here = "tuple field here",
        .underscore_prong_previous = "previous '_' prong here",
        .use_as_result_type = "use @as to provide explicit result type",
        .use_float_signed_zero = "use '-0.0' for a floating-point signed zero",
        .use_integer_zero = "use '0' for an integer zero",
        .use_octal_prefix = "use '0o' prefix for octal literals",
        .used_here = "used here",
        .value_used_here = "value used here",
        .zon_allowed_identifiers = "ZON allows identifiers 'true', 'false', 'null', 'inf', " ++
            "and 'nan'",
        .zon_enum_literal_hint = "precede identifier with '.' for an enum literal",
        .zon_parentheses_redundant = "these parentheses are always redundant",
        .zon_replace_type_with_dot = "replace the type with '.'",
        .zon_void_enum_literal = "void union payloads can be represented by enum literals",
    });
};

comptime {
    assert(@sizeOf(Note) == 16);
}

fn detail_text_write(
    out: *std.Io.Writer,
    source: []const u8,
    detail: Detail,
    frame: *const TextFrame,
) std.Io.Writer.Error!void {
    assert(detail == .span);
    assert(detail.span.end() <= source.len);

    try out.writeAll(frame.prefix);
    try out.writeAll(detail.span.text(source));
    try out.writeAll(frame.suffix);
}

fn arguments_write(out: *std.Io.Writer, detail: Detail) std.Io.Writer.Error!void {
    assert(detail == .count);
    assert(detail.count.expected != detail.count.found);

    const suffix: []const u8 = if (detail.count.expected == 1) "" else "s";

    try out.print("expected {d} argument{s}, found {d}", .{
        detail.count.expected,
        suffix,
        detail.count.found,
    });
}

fn arguments_min_write(out: *std.Io.Writer, detail: Detail) std.Io.Writer.Error!void {
    assert(detail == .count);
    assert(detail.count.found < detail.count.expected);

    try out.print("expected at least {d} arguments, found {d}", .{
        detail.count.expected,
        detail.count.found,
    });
}

fn destructure_count_write(out: *std.Io.Writer, detail: Detail) std.Io.Writer.Error!void {
    assert(detail == .count);
    assert(detail.count.expected != detail.count.found);

    try out.print("expected {d} elements for destructure, found {d}", .{
        detail.count.expected,
        detail.count.found,
    });
}

fn result_type_write(out: *std.Io.Writer, detail: Detail) std.Io.Writer.Error!void {
    assert(detail == .builtin);
    assert(detail.builtin.name().len > 1);

    try out.print("{s} must have a known result type", .{detail.builtin.name()});
}

fn span_text(held: *const CompileError, source: []const u8) []const u8 {
    assert(held.span.end() <= source.len);
    assert(held.span.offset <= held.main);

    const target = switch (held.detail) {
        .span => |detail| detail,
        .builtin, .count, .none, .number_base => held.span,
    };

    assert(target.end() <= source.len);

    return target.text(source);
}

fn span_message_write(
    held: *const CompileError,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(held.span.end() <= source.len);
    assert(held.span.offset <= held.main);

    const text = span_text(held, source);

    switch (held.kind) {
        .decltest_duplicate => try decoded_write(out, text, &.{
            .prefix = "duplicate decltest '",
            .suffix = "'",
        }),
        .error_set_duplicate => try decoded_write(out, text, &.{
            .prefix = "duplicate error set field '",
            .suffix = "'",
        }),
        .identifier_undeclared => try decoded_write(out, text, &.{
            .prefix = "use of undeclared identifier '",
            .suffix = "'",
        }),
        .integer_bit_width_exceeded => try out.print(
            "primitive integer type '{s}' exceeds maximum bit width of 65535",
            .{text},
        ),
        .integer_leading_zero => try out.print(
            "primitive integer type '{s}' has leading zero",
            .{text},
        ),
        .label_not_found => try decoded_write(out, text, &.{
            .prefix = "label not found: '",
            .suffix = "'",
        }),
        .label_redefinition => try decoded_write(out, text, &.{
            .prefix = "redefinition of label '",
            .suffix = "'",
        }),
        .local_address_expired => try decoded_write(out, text, &.{
            .prefix = "returning address of expired local variable '",
            .suffix = "'",
        }),
        .mutable_inaccessible => try decoded_write(out, text, &.{
            .prefix = "mutable '",
            .suffix = "' not accessible from here",
        }),
        .test_name_duplicate => try decoded_write(out, text, &.{
            .prefix = "duplicate test name '",
            .suffix = "'",
        }),
        .zon_operator => try out.print("operator '{s}' is not allowed in ZON", .{text}),
        else => try shadow_message_write(held, source, out),
    }
}

fn shadow_message_write(
    held: *const CompileError,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(held.span.end() <= source.len);
    assert(held.span.offset <= held.main);

    const text = held.span.text(source);

    switch (held.kind) {
        .declaration_shadows => |category| try out.print(
            "declaration '{s}' shadows {s} from outer scope",
            .{ text, category.name() },
        ),
        .member_duplicate => |container| {
            try out.print("duplicate {s} member name '", .{@tagName(container)});
            try Decoder.write(out, text);
            try out.writeByte('\'');
        },
        .primitive_shadow => try out.print("name shadows primitive '{s}'", .{text}),
        .redeclaration => |category| {
            try out.print("redeclaration of {s} '", .{category.name()});
            try Decoder.write(out, text);
            try out.writeByte('\'');
        },
        .shadows_declaration => |category| {
            try out.print("{s} shadows declaration of '", .{category.name()});
            try Decoder.write(out, text);
            try out.writeByte('\'');
        },
        .shadows_outer => |shadow| {
            try out.print("{s} '", .{shadow.category.name()});
            try Decoder.write(out, text);
            try out.print("' shadows {s} from outer scope", .{shadow.previous.name()});
        },
        else => try literal_message_write(held, source, out),
    }
}

fn literal_message_write(
    held: *const CompileError,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(held.span.end() <= source.len);
    assert(held.span.offset <= held.main);

    switch (held.kind) {
        .literal_escape_invalid => try byte_write(
            out,
            byte_at(source, held.span.offset),
            "invalid escape character: '{c}'",
        ),
        .literal_hex_digit_expected => try byte_write(
            out,
            byte_at(source, held.span.offset),
            "expected hex digit, found '{c}'",
        ),
        .literal_hex_digit_or_brace_expected => try byte_write(
            out,
            byte_at(source, held.span.offset),
            "expected hex digit or '}}', found '{c}'",
        ),
        .literal_left_brace_expected => try byte_write(
            out,
            byte_at(source, held.span.offset),
            "expected '{{', found '{c}'",
        ),
        .literal_right_brace_expected => try byte_write(
            out,
            byte_at(source, held.span.offset),
            "expected '}}', found '{c}'",
        ),
        .literal_single_quote_expected => try byte_write(
            out,
            byte_at(source, held.span.offset),
            "expected single quote ('), found '{c}'",
        ),
        else => try number_message_write(held, source, out),
    }
}

fn number_message_write(
    held: *const CompileError,
    source: []const u8,
    out: *std.Io.Writer,
) std.Io.Writer.Error!void {
    assert(held.span.end() <= source.len);
    assert(held.span.offset <= held.main);

    switch (held.kind) {
        .number_digit_after_special => {
            assert(held.span.offset > 0);

            try byte_write(
                out,
                byte_at(source, held.span.offset - 1),
                "expected digit after '{c}'",
            );
        },
        .number_digit_before_special => try byte_write(
            out,
            byte_at(source, held.span.offset),
            "expected digit before '{c}'",
        ),
        .number_digit_invalid => {
            assert(held.detail == .number_base);
            assert(held.span.offset < source.len);

            try out.print("invalid digit '{c}' for {s} base", .{
                source[held.span.offset],
                @tagName(held.detail.number_base),
            });
        },
        .number_exponent_digit_invalid => try byte_write(
            out,
            byte_at(source, held.span.offset),
            "invalid digit '{c}' in exponent",
        ),
        .number_exponent_sign => {
            assert(held.span.offset > 0);
            assert(held.span.offset < source.len);

            try out.print("sign '{c}' cannot follow digit '{c}' in hex base", .{
                source[held.span.offset],
                source[held.span.offset - 1],
            });
        },
        else => try out.writeAll(held.kind.message()),
    }
}

fn byte_at(source: []const u8, offset: u32) u8 {
    assert(offset < source.len);

    return source[offset];
}

fn byte_write(
    out: *std.Io.Writer,
    byte: u8,
    comptime format: []const u8,
) std.Io.Writer.Error!void {
    assert(format.len > 0);

    try out.print(format, .{byte});
}

fn decoded_write(
    out: *std.Io.Writer,
    text: []const u8,
    frame: *const TextFrame,
) std.Io.Writer.Error!void {
    assert(text.len > 0);
    assert(frame.prefix.len > 0);

    try out.writeAll(frame.prefix);
    try Decoder.write(out, text);
    try out.writeAll(frame.suffix);
}

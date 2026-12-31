const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const opens_comprehension = @import("check_support.zig").opens_comprehension;

pub const CheckKind = union(enum) {
    annotated_global,
    annotated_nonlocal,
    async_comprehension_outside_async,
    await_outside_async,
    await_outside_function,
    blocks_nested_too_deep,
    break_outside_loop,
    class_cell_in_comprehension,
    class_lookup_in_annotation_scope,
    comprehension_in_class_annotation_scope,
    continue_outside_loop,
    debug_assigned,
    debug_deleted,
    docstring_surrogate,
    duplicate_parameter,
    except_not_last,
    except_star_exit,
    expression_in_type_scope: ScopeUse,
    f_string_debug_nested,
    f_string_unparenthesized_generator,
    free_variable_in_comprehension,
    future_braces,
    future_feature_undefined,
    future_import_late,
    global_after_use,
    import_star_not_module,
    integer_digits_exceeded,
    irrefutable_capture_not_last,
    irrefutable_case_not_last,
    keyword_constant,
    keyword_repeated,
    lambda_in_class_annotation_scope,
    lazy_future_import,
    lazy_import_in_class,
    lazy_import_in_function,
    lazy_import_in_try,
    lazy_import_star,
    nonlocal_after_assign,
    nonlocal_after_use,
    nonlocal_and_global,
    nonlocal_at_module,
    nonlocal_type_parameter,
    nonlocal_without_binding,
    parameter_global,
    parameter_nonlocal,
    pattern_alternatives_differ,
    pattern_attribute_repeated,
    pattern_key_invalid,
    pattern_key_repeated,
    pattern_name_repeated,
    pattern_star_multiple,
    pattern_star_too_many,
    pattern_value_invalid,
    recursion_depth_exceeded,
    return_outside_function,
    return_value_in_async_generator,
    starred_misplaced,
    starred_multiple,
    starred_target_alone,
    starred_too_many,
    target_assign_invalid,
    target_delete_invalid,
    type_parameter_bound: TypeParameterBound,
    type_parameter_duplicate,
    type_parameter_order,
    type_parameter_reserved,
    type_parameters_empty,
    unsupported: Feature,
    walrus_comprehension_in_class,
    walrus_comprehension_in_generic,
    walrus_comprehension_in_type_alias,
    walrus_comprehension_in_type_bound,
    walrus_in_comprehension_iterable,
    walrus_rebinds_comprehension_variable,
    yield_from_in_async,
    yield_in_comprehension: Comprehension,
    yield_outside_function,

    const Tag = std.meta.Tag(CheckKind);

    fn message_early(comptime tag: Tag) ?[]const u8 {
        comptime assert(@FieldType(CheckKind, @tagName(tag)) == void);

        return switch (tag) {
            .annotated_global => "annotated name can't be global",
            .annotated_nonlocal => "annotated name can't be nonlocal",
            .async_comprehension_outside_async => "asynchronous comprehension outside of an " ++
                "asynchronous function",
            .await_outside_async => "`await` should be used within an async function",
            .await_outside_function => "`await` statement outside of a function",
            .blocks_nested_too_deep => "too many statically nested blocks",
            .break_outside_loop => "`break` outside loop",
            .class_cell_in_comprehension => "class cell cannot be referenced from an inlined " ++
                "comprehension",
            .class_lookup_in_annotation_scope => "annotation scope cannot look up names in a " ++
                "class that binds `__classdict__`",
            .comprehension_in_class_annotation_scope => "Cannot use comprehension in " ++
                "annotation scope within class scope",
            .continue_outside_loop => "`continue` not properly in loop",
            .debug_assigned => "cannot assign to __debug__",
            .debug_deleted => "cannot delete __debug__",
            .docstring_surrogate => "docstring cannot contain a surrogate code point",
            .duplicate_parameter => "Duplicate parameter",
            .except_not_last => "An `except` block as not the last exception handler",
            .except_star_exit => "'break', 'continue' and 'return' cannot appear in an " ++
                "except* block",
            .f_string_debug_nested => "f-string debug expression nested too deeply",
            .f_string_unparenthesized_generator => "f-string generator expression must be " ++
                "parenthesized",
            .free_variable_in_comprehension => "free variable cannot be referenced through a " ++
                "comprehension that assigns the name as a global",
            .future_braces => "not a chance",
            .future_feature_undefined => "Future feature is not defined",
            .future_import_late => "`from __future__` imports must occur at the beginning " ++
                "of the file",
            .global_after_use => "Name is used prior to global declaration",
            .import_star_not_module => "`from ... import *` only allowed at module level",
            .integer_digits_exceeded => "Exceeds the limit (4300 digits) for integer " ++
                "string conversion",
            .irrefutable_capture_not_last => "name capture makes remaining patterns unreachable",
            .irrefutable_case_not_last => "wildcard makes remaining patterns unreachable",
            else => null,
        };
    }

    fn message_late(comptime tag: Tag) []const u8 {
        comptime assert(@FieldType(CheckKind, @tagName(tag)) == void);

        return switch (tag) {
            .keyword_constant => "cannot assign to constant",
            .keyword_repeated => "keyword argument repeated",
            .lambda_in_class_annotation_scope => "Cannot use lambda in annotation scope " ++
                "within class scope",
            .lazy_future_import => "lazy from __future__ import is not allowed",
            .lazy_import_in_class => "lazy import not allowed inside classes",
            .lazy_import_in_function => "lazy import not allowed inside functions",
            .lazy_import_in_try => "lazy import not allowed inside try/except blocks",
            .lazy_import_star => "lazy from ... import * is not allowed",
            .nonlocal_after_assign => "name is assigned to before nonlocal declaration",
            .nonlocal_after_use => "name is used prior to nonlocal declaration",
            .nonlocal_and_global => "Name is both `nonlocal` and `global`",
            .nonlocal_at_module => "nonlocal declaration not allowed at module level",
            .nonlocal_type_parameter => "nonlocal binding not allowed for type parameter",
            .nonlocal_without_binding => "Nonlocal name found without binding",
            .parameter_global => "name cannot refer to a parameter and a global variable",
            .parameter_nonlocal => "name cannot refer to a parameter and a nonlocal variable",
            .pattern_alternatives_differ => "alternative patterns bind different names",
            .pattern_attribute_repeated => "attribute name repeated in class pattern",
            .pattern_key_invalid => "mapping pattern keys may only match literals and " ++
                "attribute lookups",
            .pattern_key_repeated => "mapping pattern checks duplicate key",
            .pattern_name_repeated => "multiple assignments to name in pattern",
            .pattern_star_multiple => "multiple starred names in sequence pattern",
            .pattern_star_too_many => "too many expressions in star-unpacking sequence pattern",
            .pattern_value_invalid => "patterns may only match literals and attribute lookups",
            .recursion_depth_exceeded => "maximum recursion depth exceeded during compilation",
            .return_outside_function => "`return` statement outside of a function/method",
            .return_value_in_async_generator => "'return' with value in async generator",
            .starred_misplaced => "can't use starred expression here",
            .starred_multiple => "Two starred expressions in assignment",
            .starred_target_alone => "starred assignment target must be in a list or tuple",
            .starred_too_many => "too many expressions in star-unpacking assignment",
            .target_assign_invalid => "Invalid assignment target",
            .target_delete_invalid => "Invalid delete target",
            .type_parameter_duplicate => "duplicate type parameter",
            .type_parameter_order => "non-default type parameter follows default type parameter",
            .type_parameter_reserved => "reserved name '__classdict__' cannot be used for " ++
                "type parameter",
            .type_parameters_empty => "Type parameter list cannot be empty",
            .walrus_comprehension_in_class => "assignment expression within a comprehension " ++
                "cannot be used in a class body",
            .walrus_comprehension_in_generic => "assignment expression within a comprehension " ++
                "cannot be used within the definition of a generic",
            .walrus_comprehension_in_type_alias => "assignment expression within a " ++
                "comprehension cannot be used in a type alias",
            .walrus_comprehension_in_type_bound => "assignment expression within a " ++
                "comprehension cannot be used in a TypeVar bound",
            .walrus_in_comprehension_iterable => "assignment expression cannot be used in a " ++
                "comprehension iterable expression",
            .walrus_rebinds_comprehension_variable => "assignment expression cannot rebind " ++
                "comprehension variable",
            .yield_from_in_async => "`yield from` statement in async function; use " ++
                "`async for` instead",
            .yield_outside_function => "`yield` statement outside of a function",
            else => @compileError("the kind " ++ @tagName(tag) ++ " carries no message"),
        };
    }

    pub fn code(kind: CheckKind) []const u8 {
        const text = code_lint(kind) orelse "invalid-syntax";

        assert(text.len > 0);
        if (kind == .unsupported) assert(std.mem.eql(u8, text, "invalid-syntax"));

        return text;
    }

    fn code_lint(kind: CheckKind) ?[]const u8 {
        assert(kind.message().len > 0);

        return switch (kind) {
            .async_comprehension_outside_async, .await_outside_async => "PLE1142",
            .await_outside_function, .yield_in_comprehension, .yield_outside_function => "F704",
            .break_outside_loop => "F701",
            .continue_outside_loop => "F702",
            .except_not_last => "F707",
            .future_braces, .future_feature_undefined => "F407",
            .future_import_late => "F404",
            .global_after_use => "PLE0118",
            .import_star_not_module => "F406",
            .nonlocal_and_global => "PLE0115",
            .nonlocal_without_binding => "PLE0117",
            .return_outside_function => "F706",
            .starred_multiple => "F622",
            .yield_from_in_async => "PLE1700",
            else => null,
        };
    }

    pub fn message(kind: CheckKind) []const u8 {
        const text: []const u8 = switch (kind) {
            .expression_in_type_scope => |use| use.message(),
            .type_parameter_bound => |bound| bound.message(),
            .unsupported => |feature| feature.message(),
            .yield_in_comprehension => |comprehension| comprehension.message(),
            inline else => |_, tag| comptime message_early(tag) orelse message_late(tag),
        };

        assert(text.len > 0);
        assert(text[text.len - 1] != '.');

        return text;
    }
};

pub const Comprehension = enum {
    dictionary,
    generator,
    list,
    set,

    pub fn of(kind: Kind) Comprehension {
        assert(opens_comprehension(kind));

        const comprehension: Comprehension = switch (kind) {
            .dict_comp => .dictionary,
            .generator_exp => .generator,
            .list_comp => .list,
            .set_comp => .set,
            else => unreachable,
        };

        assert(comprehension.message().len > 0);

        return comprehension;
    }

    fn message(comprehension: Comprehension) []const u8 {
        const text: []const u8 = switch (comprehension) {
            .dictionary => "'yield' inside dict comprehension",
            .generator => "'yield' inside generator expression",
            .list => "'yield' inside list comprehension",
            .set => "'yield' inside set comprehension",
        };

        assert(text.len > 0);
        assert(text[0] == '\'');

        return text;
    }
};

pub const Feature = enum {
    comprehension_unpacking,
    except_star,
    f_string_syntax,
    lazy_import,
    match_statement,
    parenthesized_with_items,
    pattern_unary_plus,
    relaxed_decorator,
    starred_annotation,
    starred_subscript,
    starred_unpacking,
    template_string,
    type_alias_statement,
    type_parameter_defaults,
    type_parameters,
    unparenthesized_except_tuple,

    pub fn message(feature: Feature) []const u8 {
        const text: []const u8 = switch (feature) {
            .comprehension_unpacking => "Cannot use unpacking in comprehensions",
            .except_star => "Cannot use `except*`",
            .f_string_syntax => "Cannot use Python 3.12 f-string syntax",
            .lazy_import => "Cannot use lazy imports",
            .match_statement => "Cannot use `match` statement",
            .parenthesized_with_items => "Cannot use parentheses within a `with` statement",
            .pattern_unary_plus => "Cannot use unary plus in literal pattern",
            .relaxed_decorator => "Cannot use arbitrary expression as decorator",
            .starred_annotation => "Cannot use starred expression in annotation",
            .starred_subscript => "Cannot use starred expression in subscript",
            .starred_unpacking => "Cannot use unparenthesized starred expression here",
            .template_string => "Cannot use t-strings",
            .type_alias_statement => "Cannot use `type` alias statement",
            .type_parameter_defaults => "Cannot set default type for a type parameter",
            .type_parameters => "Cannot use type parameter lists",
            .unparenthesized_except_tuple => "Multiple exception types must be parenthesized",
        };

        assert(text.len > 0);
        assert(std.ascii.isUpper(text[0]));

        return text;
    }

    pub fn name(feature: Feature) []const u8 {
        const text: []const u8 = switch (feature) {
            .comprehension_unpacking => "unpacking in comprehensions",
            .except_star => "`except*`",
            .f_string_syntax => "Python 3.12 f-string syntax",
            .lazy_import => "lazy imports",
            .match_statement => "`match` statement",
            .parenthesized_with_items => "parentheses within a `with` statement",
            .pattern_unary_plus => "unary plus in literal pattern",
            .relaxed_decorator => "arbitrary expression as decorator",
            .starred_annotation => "starred expression in annotation",
            .starred_subscript => "starred expression in subscript",
            .starred_unpacking => "unparenthesized starred expression",
            .template_string => "t-strings",
            .type_alias_statement => "`type` alias statement",
            .type_parameter_defaults => "type parameter defaults",
            .type_parameters => "type parameter lists",
            .unparenthesized_except_tuple => "unparenthesized except tuples",
        };

        assert(text.len > 0);
        assert(text.len < feature.message().len);

        return text;
    }

    pub fn since(feature: Feature) PythonVersion {
        const version: PythonVersion = switch (feature) {
            .parenthesized_with_items, .relaxed_decorator, .starred_unpacking => .py39,
            .match_statement => .py310,
            .except_star, .starred_annotation, .starred_subscript => .py311,
            .f_string_syntax, .type_alias_statement, .type_parameters => .py312,
            .type_parameter_defaults => .py313,
            .template_string, .unparenthesized_except_tuple => .py314,
            .comprehension_unpacking, .lazy_import, .pattern_unary_plus => .py315,
        };

        assert(version.at_least(.py39));
        if (feature == .match_statement) assert(!PythonVersion.py39.at_least(version));

        return version;
    }
};

pub const ScopeExpression = enum {
    await_expression,
    named_expression,
    yield_expression,

    fn text(expression: ScopeExpression) []const u8 {
        return switch (expression) {
            .await_expression => "await expression",
            .named_expression => "named expression",
            .yield_expression => "yield expression",
        };
    }
};

pub const ScopeUse = struct {
    expression: ScopeExpression,
    scope: TypeScope,

    fn message(use: ScopeUse) []const u8 {
        const text: []const u8 = switch (use.expression) {
            inline else => |expression| switch (use.scope) {
                inline else => |scope| comptime expression.text() ++ " cannot be used within " ++
                    scope.text(),
            },
        };

        assert(text.len > 0);
        assert(std.mem.find(u8, text, "cannot be used within") != null);

        return text;
    }
};

pub const TypeParameterBound = enum {
    parameter_specification_bound,
    parameter_specification_constraints,
    type_variable_tuple_bound,
    type_variable_tuple_constraints,

    fn message(bound: TypeParameterBound) []const u8 {
        const text: []const u8 = switch (bound) {
            .parameter_specification_bound => "cannot use bound with ParamSpec",
            .parameter_specification_constraints => "cannot use constraints with ParamSpec",
            .type_variable_tuple_bound => "cannot use bound with TypeVarTuple",
            .type_variable_tuple_constraints => "cannot use constraints with TypeVarTuple",
        };

        assert(std.mem.startsWith(u8, text, "cannot use"));
        assert(text.len > 0);

        return text;
    }
};

pub const TypeScope = enum {
    annotation,
    generic,
    parameter_specification_default,
    type_alias,
    type_variable_bound,
    type_variable_constraint,
    type_variable_default,
    type_variable_tuple_default,

    fn text(scope: TypeScope) []const u8 {
        return switch (scope) {
            .annotation => "an annotation",
            .generic => "the definition of a generic",
            .parameter_specification_default => "a ParamSpec default",
            .type_alias => "a type alias",
            .type_variable_bound => "a TypeVar bound",
            .type_variable_constraint => "a TypeVar constraint",
            .type_variable_default => "a TypeVar default",
            .type_variable_tuple_default => "a TypeVarTuple default",
        };
    }
};

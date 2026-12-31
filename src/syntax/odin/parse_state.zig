const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const Cursor = @import("cursor.zig").Cursor;
const Kind = @import("kind.zig").Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const Tag = @import("parse_error.zig").Tag;
const validate = @import("validate.zig");
pub const Prefixes = std.EnumSet(validate.FieldPrefix);

pub const Resumed = enum {
    called,
    continued,
    returned,
};

pub const Mode = enum {
    assertion,
    length,
    parameter,
    type,
    value,

    pub fn is_type(mode: Mode) bool {
        return switch (mode) {
            .assertion, .parameter, .type => true,
            .length, .value => false,
        };
    }
};

pub const Scope = enum {
    body,
    clause,
    file,
    file_when,
    foreign,
    when_other,
};

pub const Shape = enum {
    array_type,
    bad,
    basic_directive,
    call,
    compound_literal,
    context,
    dynamic_type,
    identifier,
    literal_type,
    matrix_type,
    none,
    or_result,
    other,
    parenthesized,
    pointer_type,
    polymorphic,
    procedure_literal,
    procedure_type,
    selector,
    selector_arrow,

    pub fn holds_literal(shape: Shape) bool {
        return switch (shape) {
            .array_type,
            .bad,
            .call,
            .dynamic_type,
            .identifier,
            .literal_type,
            .matrix_type,
            .selector,
            .selector_arrow,
            => true,
            else => false,
        };
    }

    pub fn is_type(shape: Shape) bool {
        return switch (shape) {
            .array_type, .dynamic_type, .literal_type, .pointer_type, .procedure_type => true,
            else => false,
        };
    }
};

pub const Value = struct {
    core: Shape,
    head: Span,
    inner: Shape,
    inner_head: Span,
    is_conditional: bool = false,
    is_directive_call: bool = false,
    is_inlined: bool = false,
    is_not_inlined: bool = false,
    is_specialized: bool = false,
    origin: Checkpoint,
    shape: Shape,
    tail: Checkpoint = .{ .index = 0 },
    wrapper: ?Kind = null,

    pub const empty: Value = .{
        .core = .none,
        .head = nowhere,
        .inner = .none,
        .inner_head = nowhere,
        .origin = .{ .index = 0 },
        .shape = .none,
    };

    pub fn of(shape: Shape, head: Span, origin: Checkpoint) Value {
        return .{
            .core = shape,
            .head = head,
            .inner = shape,
            .inner_head = head,
            .origin = origin,
            .shape = shape,
        };
    }

    pub fn reshape(value: *Value, shape: Shape) void {
        assert(shape != .none);

        value.* = .of(shape, value.head, value.origin);
    }
};

pub const List = struct {
    count: u32,
    first: Value,

    pub const empty: List = .{ .count = 0, .first = .empty };
};

pub const NameSpans = struct {
    count: u8,
    rows: [count_max]Row,

    pub const Row = struct {
        span: Span,
        tag: Tag,
    };

    pub const count_max: u8 = 3;
    pub const empty: NameSpans = .{
        .count = 0,
        .rows = @splat(.{ .span = nowhere, .tag = .none }),
    };

    pub fn push(spans: *NameSpans, span: Span, tag: Tag) void {
        assert(span.length > 0);
        assert(tag != .none);
        if (spans.count == count_max) return;

        spans.rows[spans.count] = .{ .span = span, .tag = tag };
        spans.count += 1;
    }

    pub fn report(spans: *const NameSpans, cursor: *Cursor) void {
        assert(spans.count <= count_max);

        for (spans.rows[0..spans.count]) |row| {
            cursor.report_at(row.span, row.tag);
        }
    }
};

pub const Fields = struct {
    mixed: NameSpans,
    name_count: u32,

    pub const empty: Fields = .{ .mixed = .empty, .name_count = 0 };
};

pub const Form = enum {
    assignment,
    bad,
    block,
    branch,
    constant_declaration,
    defer_statement,
    empty_line,
    empty_semicolon,
    expression,
    for_statement,
    foreign_block,
    foreign_import,
    if_statement,
    import_declaration,
    in_assignment,
    none,
    range_statement,
    return_statement,
    switch_statement,
    type_switch_statement,
    unroll_statement,
    using_statement,
    variable_declaration,
    when_statement,

    pub fn has_attributes(form: Form) bool {
        return switch (form) {
            .constant_declaration,
            .foreign_block,
            .foreign_import,
            .import_declaration,
            .variable_declaration,
            => true,
            else => false,
        };
    }

    pub fn has_directive(form: Form) bool {
        return switch (form) {
            .assignment,
            .block,
            .defer_statement,
            .for_statement,
            .if_statement,
            .range_statement,
            .return_statement,
            .switch_statement,
            .type_switch_statement,
            .unroll_statement,
            .variable_declaration,
            .when_statement,
            => true,
            else => false,
        };
    }

    pub fn is_declaration(form: Form) bool {
        return switch (form) {
            .bad,
            .constant_declaration,
            .empty_line,
            .empty_semicolon,
            .foreign_block,
            .foreign_import,
            .import_declaration,
            .variable_declaration,
            .when_statement,
            => true,
            else => false,
        };
    }

    pub fn is_foreign(form: Form) bool {
        return switch (form) {
            .bad,
            .constant_declaration,
            .empty_line,
            .empty_semicolon,
            .variable_declaration,
            .when_statement,
            => true,
            else => false,
        };
    }
};

pub const Statement = struct {
    flags: std.EnumSet(Flag) = .empty,
    form: Form,
    head: Span,
    is_labelled: bool = false,
    terminator_count: u8 = 0,
    value: Value = .empty,

    pub const Flag = enum {
        bounds_check,
        no_bounds_check,
        no_type_assert,
        partial,
        reverse,
        type_assert,
    };

    pub const empty: Statement = .{ .form = .none, .head = nowhere };
    pub const terminator_count_max: u8 = 2;
};

pub const BodyOptions = struct {
    line: ?Span,
    scope: Scope,
};

pub const ExpressionOptions = struct {
    is_atom: bool = false,
    is_declared: bool = false,
    is_left: bool = false,
    mode: Mode = .value,
    precedence: u8 = 1,
};

pub const ImportOptions = struct {
    is_using: bool = false,
    origin: ?Checkpoint = null,
};

pub const ListOptions = struct {
    is_declared: bool = false,
    is_left: bool = false,
};

pub const StatementOptions = struct {
    origin: ?Checkpoint = null,
    tag: ?Checkpoint = null,
};

pub const TagName = struct {
    head: Span,
    is_named: bool,
    name: Span,
};

pub const TypeOptions = struct {
    is_optional: bool = false,
    is_wrapped: bool = true,
    mode: Mode = .type,
};

pub const Task = union(enum) {
    array: Array,
    asm_memory: AsmMemory,
    asm_template: AsmTemplate,
    attribute: Attribute,
    bit_field: BitField,
    block: Block,
    call: Call,
    container: Container,
    declaration: Declaration,
    defer_statement: Defer,
    directive: Directive,
    do_body: Do,
    element: Element,
    enumeration: Enumeration,
    expression: Expression,
    expression_list: ExpressionList,
    field_list: FieldList,
    for_statement: For,
    foreign: Foreign,
    group: Group,
    if_statement: If,
    index: Index,
    literal_value: LiteralValue,
    polymorphic: Polymorphic,
    procedure: Procedure,
    procedure_group: ProcedureGroup,
    record: Record,
    return_statement: Return,
    simple: Simple,
    switch_statement: Switch,
    tagged: Tagged,
    type_expression: TypeExpression,
    unroll: Unroll,
    using_statement: Using,
};

pub const Array = struct {
    head: Span,
    origin: Checkpoint,
    shape: Shape = .array_type,
    stage: Stage = .start,

    pub const Stage = enum { close, count, finish, start };
};

pub const AsmMemory = struct {
    head: Span = nowhere,
    is_register: bool = false,
    is_signed: bool = false,
    stage: Stage = .start,

    pub const Stage = enum { base, close, finish, index, scale, segment, start };
};

pub const AsmTemplate = struct {
    has_type: bool = false,
    has_value: bool = false,
    head: Span,
    is_signed: bool = false,
    is_tied: bool = false,
    origin: Checkpoint,
    stage: Stage = .start,

    pub const Stage = enum {
        clobber,
        instruction,
        open,
        operand,
        operand_next,
        parameters,
        results,
        specification_finish,
        specification_type,
        specification_value,
        specifications,
        start,
    };
};

pub const Attribute = struct {
    allow_range: bool = false,
    head: Span,
    origin: Checkpoint,
    stage: Stage = .start,

    pub const Stage = enum { close, name, separator, start, statement, target, value };
};

pub const BitField = struct {
    head: Span,
    level: i32 = 0,
    origin: Checkpoint,
    stage: Stage = .start,

    pub const Stage = enum { body, finish, name, next, size, start };
};

pub const Block = struct {
    allow_in: bool = false,
    allow_range: bool = false,
    head: Span,
    is_type: bool = false,
    level: i32 = 0,
    outer: Scope = .file,
    scope: Scope,
    stage: Stage = .start,

    pub const Stage = enum { condition, next, start, statement };
};

pub const Call = struct {
    allow_newline: bool = false,
    allow_range: bool = false,
    argument: Checkpoint = .{ .index = 0 },
    ellipsis: ?Span = null,
    is_bare: bool = false,
    is_followed: bool = false,
    is_spread: bool = false,
    is_type: bool,
    level: i32 = 0,
    stage: Stage = .start,

    pub const Stage = enum { argument, finish, next, separator, start, value };
};

pub const Container = struct {
    allow_range: bool = false,
    head: Span,
    kind: Kind,
    origin: Checkpoint,
    stage: Stage = .start,

    pub const Stage = enum { close, finish, first, start };
};

pub const Declaration = struct {
    has_type: bool = false,
    head: Span,
    is_constant: bool = false,
    is_joined: bool,
    name_count: u32,
    origin: Checkpoint,
    stage: Stage = .start,
    using_origin: ?Checkpoint = null,

    pub const Stage = enum { finish, start, type, values };
};

pub const Defer = struct {
    head: Span,
    stage: Stage = .start,

    pub const Stage = enum { finish, start };
};

pub const Directive = struct {
    head: Span,
    is_left: bool,
    kind: validate.ExpressionDirective,
    name: Span,
    origin: Checkpoint,
    stage: Stage = .start,

    pub const Stage = enum { argument, expression, inlined, start, type };
};

pub const Do = struct {
    allow_newline: bool = false,
    level: i32 = 0,
    line: ?Span,
    outer: Scope = .file,
    scope: Scope,
    stage: Stage = .start,

    pub const Stage = enum { finish, start };
};

pub const Element = struct {
    head: Span = nowhere,
    kind: Kind,
    origin: Checkpoint = .{ .index = 0 },
    stage: Stage = .start,

    pub const Stage = enum { finish, start };
};

pub const Enumeration = struct {
    allow_range: bool = false,
    head: Span,
    origin: Checkpoint,
    stage: Stage = .start,

    pub const Stage = enum { body, finish, name, next, start, value };
};

pub const Expression = struct {
    is_atom: bool = false,
    is_cast: bool = false,
    is_checked: bool = false,
    is_declared: bool = false,
    is_left: bool,
    is_left_operand: bool = false,
    mode: Mode = .value,
    operator: Kind = .question,
    operator_span: Span = nowhere,
    origin: Checkpoint,
    precedence: u8,
    prefix_count: u32 = 0,
    prefix_head: Span = nowhere,
    stage: Stage = .prefix,
    value: Value = .empty,

    pub const Stage = enum {
        assertion,
        branch_first,
        branch_last,
        call,
        cast_type,
        finish,
        index,
        literal,
        operand,
        operator,
        postfix,
        prefix,
        right,
    };
};

pub const ExpressionList = struct {
    allow_newline: bool = false,
    count: u32 = 0,
    first: Value = .empty,
    is_declared: bool,
    is_left: bool,
    stage: Stage = .start,

    pub const Stage = enum { item, start };
};

pub const FieldForm = enum {
    asm_template,
    parameters,
    record,
    results,
    structure,

    pub fn closer(form: FieldForm) Kind {
        return if (form == .structure) .brace_close else .paren_close;
    }

    pub fn has_default(form: FieldForm) bool {
        return switch (form) {
            .asm_template, .structure => false,
            .parameters, .record, .results => true,
        };
    }

    pub fn has_polymorphic(form: FieldForm) bool {
        return switch (form) {
            .asm_template, .parameters, .record => true,
            .results, .structure => false,
        };
    }

    pub fn is_signature(form: FieldForm) bool {
        return switch (form) {
            .asm_template, .parameters => true,
            .record, .results, .structure => false,
        };
    }

    pub fn prefixes(form: FieldForm) Prefixes {
        return switch (form) {
            .asm_template, .parameters => .initMany(&.{
                .any_int,
                .by_pointer,
                .c_vararg,
                .const_tag,
                .no_alias,
                .no_broadcast,
                .no_capture,
                .using,
            }),
            .record, .results => .empty,
            .structure => .initMany(&.{ .subtype, .using }),
        };
    }
};

pub const FieldList = struct {
    allow_newline: bool = false,
    entry: Checkpoint = .{ .index = 0 },
    form: FieldForm,
    has_polymorphic: bool = false,
    has_type: bool = false,
    has_value: bool = false,
    has_variadic: bool = false,
    invalid: NameSpans = .empty,
    is_first_polymorphic: bool = false,
    is_named: bool = false,
    is_total_polymorphic: bool = false,
    mixed: NameSpans = .empty,
    mixture: ?Span = null,
    name_count: u32 = 0,
    name_total: u32 = 0,
    prefixes: Prefixes = .empty,
    prefixes_all: Prefixes = .empty,
    stage: Stage = .start,
    type_form: TypeForm = .plain,
    type_head: Span = nowhere,
    type_origin: Checkpoint = .{ .index = 0 },
    variadic_type: Span = nowhere,

    pub const Stage = enum {
        colon,
        entries_end,
        entry,
        entry_type,
        finish,
        names,
        start,
        type,
        value,
    };

    pub const TypeForm = enum { plain, specialized, variadic };

    pub fn name_add(state: *FieldList, head: Span, is_polymorphic: bool) void {
        assert(state.name_total <= std.math.maxInt(u32) - state.name_count);
        assert(head.end() >= head.offset);

        if (state.name_count == 0) {
            state.has_polymorphic = is_polymorphic;
            state.is_first_polymorphic = is_polymorphic;
        } else if (is_polymorphic == state.is_first_polymorphic) {
            assert(state.has_polymorphic or !is_polymorphic);
        } else {
            state.has_polymorphic = true;

            if (state.mixture == null) state.mixture = head;
        }

        if (state.name_total + state.name_count == 0) {
            state.is_total_polymorphic = is_polymorphic;
        } else if (is_polymorphic == state.is_total_polymorphic) {
            assert(state.name_total + state.name_count > 0);
        } else {
            if (head.length > 0) state.mixed.push(head, .polymorphic_names_mixed);
        }

        state.name_count += 1;
    }
};

pub const For = struct {
    allow_range: bool = false,
    condition: Form = .none,
    has_initializer: bool = false,
    has_post: bool = false,
    head: Span,
    initializer: Span = nowhere,
    is_named: bool = false,
    is_range: bool = false,
    level: i32,
    stage: Stage = .start,

    pub const Stage = enum {
        body,
        first,
        open,
        post,
        range,
        second,
        second_end,
        separator,
        start,
    };
};

pub const Foreign = struct {
    head: Span,
    name: Span,
    origin: Checkpoint,
    path_count: u32 = 0,
    stage: Stage,

    pub const Stage = enum { block, close, finish, path, separator };
};

pub const Group = struct {
    allow_newline: bool = false,
    head: Span,
    is_cast: bool = false,
    level: i32 = 0,
    mode: Mode,
    origin: Checkpoint,
    stage: Stage = .start,

    pub const Stage = enum { finish, start };
};

pub const If = struct {
    allow_in: bool = false,
    first: Span,
    head: Span = nowhere,
    is_linked: bool = false,
    is_when: bool,
    level: i32 = 0,
    stage: Stage = .start,
    was_in_when: bool,

    pub const Stage = enum { body, close, condition, initializer, last, start };
};

pub const Index = struct {
    allow_range: bool = false,
    has_first: bool = false,
    open: Span = nowhere,
    separator: ?Kind = null,
    stage: Stage = .start,

    pub const Stage = enum { first, second, start };
};

pub const LiteralValue = struct {
    allow_range: bool = false,
    field: Checkpoint = .{ .index = 0 },
    head: ?Span = null,
    is_flat: bool = false,
    level: i32 = 0,
    origin: Checkpoint = .{ .index = 0 },
    stage: Stage = .start,

    pub const Stage = enum { element, finish, key, start, value };
};

pub const Polymorphic = struct {
    head: Span,
    label: Checkpoint,
    origin: Checkpoint,
    place: Place,
    stage: Stage = .start,

    pub const Place = enum { constant, length, parameter };
    pub const Stage = enum { finish, start };
};

pub const Procedure = struct {
    condition: ?Span = null,
    has_tags: bool = false,
    head: Span,
    is_in_procedure: bool = false,
    level: i32 = 0,
    origin: Checkpoint,
    outer: Scope = .body,
    stage: Stage = .start,

    pub const Stage = enum { body, body_do, condition, parameters, results, start, tags };
};

pub const ProcedureGroup = struct {
    count: u32 = 0,
    head: Span,
    operator: Span = nowhere,
    origin: Checkpoint,
    stage: Stage = .item,
    value: Value = .empty,

    pub const Stage = enum { condition, finish, item, next };
};

pub const Record = struct {
    has_condition: bool = false,
    head: Span,
    kind: Kind,
    level: i32 = 0,
    list_head: Span = nowhere,
    mixed: NameSpans = .empty,
    origin: Checkpoint,
    stage: Stage = .start,
    tag: validate.RecordTag = .simple,
    tags: std.EnumSet(validate.RecordTag) = .empty,

    pub const Stage = enum {
        body,
        finish,
        parameters,
        separator,
        start,
        tag,
        tag_value,
        tags_start,
        variant,
    };
};

pub const Return = struct {
    head: Span,
    stage: Stage = .start,

    pub const Stage = enum { start, value };
};

pub const Simple = struct {
    allow_range: bool = false,
    allows_in: bool = false,
    allows_label: bool = false,
    directive: ?validate.StatementDirective = null,
    head: Span = nowhere,
    is_clause: bool = false,
    kind: Kind = .assignment_statement,
    list: List = .empty,
    origin: ?Checkpoint = null,
    stage: Stage = .start,
    start: Checkpoint = .{ .index = 0 },
    tag: Span = nowhere,

    pub const Stage = enum { declared, labelled, member, names, start, values };
};

pub const Switch = struct {
    condition: Form = .none,
    head: Span,
    is_type: bool = false,
    level: i32,
    stage: Stage = .start,

    pub const Stage = enum { clause, first, open, second, start };
};

pub const Tagged = struct {
    declaration_origin: ?Checkpoint,
    head: Span,
    is_first: bool,
    kind: validate.StatementDirective,
    macro: Span = nowhere,
    name: Span,
    origin: Checkpoint,
    stage: Stage = .start,

    pub const Stage = enum { call, define, define_call, finish, inlined, start, statement };
};

pub const TypeExpression = struct {
    allow_type: bool = false,
    is_optional: bool,
    is_wrapped: bool,
    level: i32 = 0,
    mode: Mode,
    origin: Checkpoint,
    stage: Stage = .start,

    pub const Stage = enum { finish, start };
};

pub const Unroll = struct {
    allow_range: bool = false,
    head: Span,
    is_bad: bool = false,
    level: i32 = 0,
    line: Span = nowhere,
    stage: Stage = .start,

    pub const Stage = enum { argument, body, close, loop, name, range, separator, start, value };
};

pub const Using = struct {
    head: Span,
    origin: Checkpoint,
    stage: Stage = .start,
    start: Checkpoint = .{ .index = 0 },

    pub const Stage = enum { declared, names, start };
};

const nowhere: Span = .{ .length = 0, .offset = 0 };

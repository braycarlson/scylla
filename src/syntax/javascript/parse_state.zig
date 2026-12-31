const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const Kind = @import("kind.zig").Kind;
const expression = @import("expression.zig");
const Frame = expression.Frame;
const is_closer = expression.is_closer;

pub const Context = struct {
    await_banned: bool,
    awaits: bool,
    top_level: bool = false,
    yield_banned: bool,
    yields: bool,
};

pub const Step = enum {
    done,
    operand,
    operator,
};

pub const Resumed = enum {
    called,
    returned,
};

pub const Pending = union(enum) {
    arrow_block: Checkpoint,
    jsx: Checkpoint,
    none,
    step: Step,
    value: Checkpoint,
};

pub const Call = struct {
    task: Task,
    pending: Pending,
};

pub const Advance = union(enum) {
    step: Step,
    call: Call,
};

pub const Progress = struct {
    frame_count: u32,
    position: u32,
    value_count: u32,

    const zero: Progress = .{ .frame_count = 0, .position = 0, .value_count = 0 };
};

pub const Opening = enum {
    bump,
    eat,
    expect,
    none,
};

pub const Style = enum {
    comma_ends,
    comma_skips,
    semicolon_skips,
    separator_skips,
};

pub const Procedure = enum {
    binding_element,
    binding_pattern,
    class_member,
    enum_member,
    expression_decorator,
    expression_required,
    expression_single,
    heritage_item,
    heritage_list,
    object_binding_member,
    object_pattern_member,
    parameter,
    pattern,
    pattern_element,
    signature,
    statement,
    statement_block,
    tuple_member,
    type_expression,
    type_list,
    type_listed,
    type_operand,
    type_parameter,
    type_predicate,
    variable_declarator,
};

pub const Task = union(enum) {
    ambient_declaration: AmbientDeclaration,
    arrow_head: ArrowHead,
    asserts: Asserts,
    call_signature: CallSignature,
    class: Class,
    class_heritage: ClassHeritage,
    class_member: ClassMember,
    comma_list: CommaList,
    declaration: Declaration,
    decorated: Decorated,
    decorators: Decorators,
    do_statement: DoStatement,
    enclosed: Enclosed,
    enum_declaration: EnumDeclaration,
    enum_member: EnumMember,
    export_statement: ExportStatement,
    expression: Expression,
    expression_statement: ExpressionStatement,
    for_in_statement: ForInStatement,
    for_statement: ForStatement,
    function_declaration: FunctionDeclaration,
    function_expression: FunctionExpression,
    function_head: FunctionHead,
    function_type: FunctionType,
    generic_arrow: GenericArrow,
    heritage_item: HeritageItem,
    if_statement: IfStatement,
    import_alias: ImportAlias,
    import_statement: ImportStatement,
    index_signature: IndexSignature,
    infer_type: InferType,
    interface_declaration: InterfaceDeclaration,
    internal_module: InternalModule,
    jsx: Jsx,
    jsx_attribute: JsxAttribute,
    jsx_attributes: JsxAttributes,
    jsx_children: JsxChildren,
    jsx_element: JsxElement,
    jsx_expression: JsxExpression,
    keyword_statement: KeywordStatement,
    labeled_statement: LabeledStatement,
    list: List,
    loop_statement: LoopStatement,
    method_definition: MethodDefinition,
    module_declaration: ModuleDeclaration,
    namespace_statement: NamespaceStatement,
    object_key: ObjectKey,
    object_pattern_member: ObjectPatternMember,
    optional_type: OptionalType,
    parameter: Parameter,
    parameter_modifiers: ParameterModifiers,
    parenthesized: Parenthesized,
    pattern_element: PatternElement,
    query_target: QueryTarget,
    readonly_type: ReadonlyType,
    signature_member: SignatureMember,
    statement: Statement,
    statement_block: StatementBlock,
    statements: Statements,
    switch_body: SwitchBody,
    switch_case: SwitchCase,
    switch_statement: SwitchStatement,
    template_literal_type: TemplateLiteralType,
    try_statement: TryStatement,
    type_alias: TypeAlias,
    type_argument_trailer: TypeArgumentTrailer,
    type_conditional: TypeConditional,
    type_expression: TypeExpression,
    type_import: TypeImport,
    type_intersection: TypeIntersection,
    type_operation: TypeOperation,
    type_parameter: TypeParameter,
    type_postfix: TypePostfix,
    type_predicate: TypePredicate,
    type_query: TypeQuery,
    type_reference: TypeReference,
    type_trailers: TypeTrailers,
    type_union: TypeUnion,
    variable_declarator: VariableDeclarator,
};

pub const AmbientDeclaration = struct {
    stage: enum { start, done } = .start,
    checkpoint: ?Checkpoint = null,
    anonymous: bool = false,
};

pub const ArrowHead = struct {
    stage: enum { start, typed, parameters, done } = .start,
    annotated: bool = false,
    checkpoint: ?Checkpoint = null,
    awaits: bool = false,
    definite: bool = false,
    tried: bool = false,
};

pub const Asserts = struct {
    stage: enum { start, done } = .start,
    annotated: bool = false,
};

pub const CallSignature = struct {
    stage: enum { start, typed, parameters, done } = .start,
    kind: Kind,
    bumped: bool = false,
};

pub const Class = struct {
    stage: enum { start, typed, heritage, done } = .start,
    checkpoint: ?Checkpoint = null,
    kind: Kind,
    abstracted: bool = false,
    anonymous: bool = false,
};

pub const ClassHeritage = struct {
    stage: enum { start, clause, plain } = .start,
    iteration: u32 = 0,
};

pub const ClassMember = struct {
    stage: enum { start, decorated, indexed, keyed, annotated, valued, done } = .start,
    abstracted: bool = false,
    checkpoint: ?Checkpoint = null,
    decorated: bool = false,
};

pub const CommaList = struct {
    stage: enum { start, item } = .start,
    item: Procedure,
    stuck_ends: bool = false,
    before: u32 = 0,
    iteration: u32 = 0,
};

pub const Declaration = struct {
    stage: enum { start, declared } = .start,
    headed: bool = false,
};

pub const Decorated = struct {
    stage: enum { start, decorated, done } = .start,
    checkpoint: ?Checkpoint = null,
    default_export: bool = false,
    expression: bool = false,
};

pub const Decorators = struct {
    stage: enum { start, decorator } = .start,
    iteration: u32 = 0,
};

pub const DoStatement = struct {
    stage: enum { start, body, done } = .start,
};

pub const Enclosed = struct {
    stage: enum { start, done } = .start,
    kind: Kind,
    inner: Procedure,
    closer: Kind = .error_token,
};

pub const EnumDeclaration = struct {
    stage: enum { start, done } = .start,
};

pub const EnumMember = struct {
    stage: enum { start, keyed, done } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const ExportStatement = struct {
    stage: enum { start, done } = .start,
    checkpoint: ?Checkpoint = null,
    owes: bool = false,
    trails: bool = false,
};

pub const Expression = struct {
    stage: enum { start, machine, stepped, fallback, checked, finished } = .start,
    sequence: bool,
    decorated: bool = false,
    heritage: bool = false,
    iterated: bool = false,
    required: bool = false,
    spread: bool = false,
    significant_before: u32 = 0,
    frames_base: u32 = 0,
    values_base: u32 = 0,
    operand: bool = true,
    before: Progress = .zero,
    iteration: u32 = 0,
    pending: Pending = .none,
};

pub const ExpressionStatement = struct {
    stage: enum { start, done } = .start,
    bare_declare: bool = false,
    start: u32 = 0,
};

pub const ForInStatement = struct {
    stage: enum { start, patterned, initialized, subject, done } = .start,
    awaited: bool = false,
    resource: bool = false,
    target_start: u32 = position_none,
};

pub const ForStatement = struct {
    stage: enum {
        start,
        initializer,
        initialized,
        condition,
        conditioned,
        updated,
        done,
    } = .start,
};

pub const FunctionDeclaration = struct {
    stage: enum { start, head, done } = .start,
    checkpoint: ?Checkpoint = null,
    anonymous: bool = false,
    awaits: bool = false,
    generator: bool = false,
    kind: Kind = .function_declaration,
};

pub const FunctionExpression = struct {
    stage: enum { start, head, done } = .start,
    awaits: bool = false,
    generator: bool = false,
};

pub const FunctionHead = struct {
    stage: enum { start, typed, parameters, done } = .start,
    named: bool = false,
};

pub const FunctionType = struct {
    stage: enum { start, typed, parameters, done } = .start,
    kind: Kind,
    abstracted: bool = false,
    banned_before: bool = false,
    bumped: bool = false,
    generic: bool = false,
};

pub const GenericArrow = struct {
    stage: enum { start, typed, parameters, done } = .start,
    annotated: bool = false,
    checkpoint: ?Checkpoint = null,
    tried: bool = false,
};

pub const HeritageItem = struct {
    stage: enum { start, typed, done } = .start,
};

pub const IfStatement = struct {
    stage: enum { start, condition, body, done } = .start,
    chained: u32 = 0,
};

pub const ImportAlias = struct {
    stage: enum { start, done } = .start,
};

pub const ImportStatement = struct {
    stage: enum { start, done } = .start,
};

pub const IndexSignature = struct {
    stage: enum { start, mapped, remapped, keyed, annotated, done } = .start,
};

pub const InferType = struct {
    stage: enum { start, constrained, done } = .start,
    banned_before: bool = false,
    tried: bool = false,
};

pub const InterfaceDeclaration = struct {
    stage: enum { start, typed, extended, done } = .start,
};

pub const InternalModule = struct {
    stage: enum { start, named, done } = .start,
};

pub const Jsx = struct {
    stage: enum { start, done } = .start,
};

pub const JsxAttribute = struct {
    stage: enum { start, done } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const JsxAttributes = struct {
    iteration: u32 = 0,
};

pub const JsxChildren = struct {
    iteration: u32 = 0,
};

pub const JsxElement = struct {
    stage: enum { start, typed, attributed, children } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const JsxExpression = struct {
    stage: enum { start, done } = .start,
    body_start: u32 = position_none,
    checkpoint: ?Checkpoint = null,
    sequenced: bool = false,
    valued: bool = false,
};

pub const KeywordStatement = struct {
    stage: enum { start, done } = .start,
    kind: Kind,
};

pub const LabeledStatement = struct {
    stage: enum { start, done } = .start,
};

pub const List = struct {
    stage: enum { start, item } = .start,
    kind: Kind,
    opening: Opening,
    closer: Kind,
    item: Procedure,
    style: Style,
    before: u32 = 0,
    iteration: u32 = 0,
    items: u32 = 0,
    owed: bool = false,
};

pub const LoopStatement = struct {
    stage: enum { start, condition, done } = .start,
    kind: Kind,
};

pub const MethodDefinition = struct {
    stage: enum { start, keyed, typed, parameters, annotated, done } = .start,
    checkpoint: ?Checkpoint = null,
    abstracted: bool = false,
    awaits: bool = false,
    generator: bool = false,
    literal: bool = false,
};

pub const ModuleDeclaration = struct {
    stage: enum { start, named, done } = .start,
    stringed: bool = false,
};

pub const NamespaceStatement = struct {
    stage: enum { start, done } = .start,
};

pub const ObjectKey = struct {
    stage: enum { start, keyed } = .start,
    checkpoint: Checkpoint,
};

pub const ObjectPatternMember = struct {
    stage: enum { start, keyed, done } = .start,
    checkpoint: ?Checkpoint = null,
    bound: bool = false,
};

pub const OptionalType = struct {
    stage: enum { start, typed } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const Parameter = struct {
    stage: enum { start, modified, patterned, annotated, done } = .start,
    checkpoint: ?Checkpoint = null,
    defaulted: bool = false,
    optional: bool = false,
};

pub const ParameterModifiers = struct {
    start: u32 = position_none,
};

pub const Parenthesized = struct {
    stage: enum { start, done } = .start,
};

pub const PatternElement = struct {
    stage: enum { start, patterned, done } = .start,
    checkpoint: ?Checkpoint = null,
    before: u32 = 0,
    allow_rest: bool = true,
    bound: bool = false,
};

pub const QueryTarget = struct {
    stage: enum { start, called } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const ReadonlyType = struct {
    stage: enum { start, done } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const SignatureMember = struct {
    stage: enum { start, keyed, typed, parameters, method, annotated } = .start,
    checkpoint: ?Checkpoint = null,
    property: Kind,
    modified: u32 = 0,
    keyed: u32 = 0,
};

pub const Statement = struct {
    stage: enum { start, done } = .start,
};

pub const StatementBlock = struct {
    stage: enum { start, body } = .start,
};

pub const Statements = struct {
    stage: enum { start, statement } = .start,
    closer: Kind,
    before: u32 = 0,
    iteration: u32 = 0,
};

pub const SwitchBody = struct {
    stage: enum { start, item } = .start,
    before: u32 = 0,
    defaulted: bool = false,
    iteration: u32 = 0,
};

pub const SwitchCase = struct {
    stage: enum { start, head, item } = .start,
    kind: Kind,
    before: u32 = 0,
    iteration: u32 = 0,
};

pub const SwitchStatement = struct {
    stage: enum { start, subject, done } = .start,
};

pub const TemplateLiteralType = struct {
    stage: enum { start, chars } = .start,
    iteration: u32 = 0,
};

pub const TryStatement = struct {
    stage: enum { start, block, caught, typed, handler, done } = .start,
};

pub const TypeAlias = struct {
    stage: enum { start, typed, done } = .start,
};

pub const TypeArgumentTrailer = struct {
    stage: enum { start, done } = .start,
    checkpoint: Checkpoint,
    heritage: bool = false,
    optional: bool = false,
    type_arguments_start: u32 = 0,
};

pub const TypeConditional = struct {
    stage: enum { start, checked, extended, consequent, done } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const TypeExpression = struct {
    stage: enum { start, done } = .start,
};

pub const TypeImport = struct {
    stage: enum { start, targeted, done } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const TypeIntersection = struct {
    stage: enum { start, first, member } = .start,
    checkpoint: ?Checkpoint = null,
    leading: bool = false,
    iteration: u32 = 0,
};

pub const TypeOperation = struct {
    stage: enum { start, done } = .start,
    checkpoint: Checkpoint,
    kind: Kind,
};

pub const TypeParameter = struct {
    stage: enum { start, constrained, done } = .start,
};

pub const TypePostfix = struct {
    stage: enum { start, primary, done } = .start,
    banned_before: bool = false,
    checkpoint: ?Checkpoint = null,
};

pub const TypePredicate = struct {
    stage: enum { start, done } = .start,
};

pub const TypeQuery = struct {
    stage: enum { start, targeted, instantiated, closed, done } = .start,
    banned_before: bool = false,
    checkpoint: ?Checkpoint = null,
    target: ?Checkpoint = null,
};

pub const TypeReference = struct {
    stage: enum { start, done } = .start,
    checkpoint: ?Checkpoint = null,
    leaf: Kind,
};

pub const TypeTrailers = struct {
    stage: enum { start, lookup } = .start,
    checkpoint: Checkpoint,
    iteration: u32 = 0,
};

pub const TypeUnion = struct {
    stage: enum { start, first, member, readonly, done } = .start,
    checkpoint: ?Checkpoint = null,
    leading: bool = false,
    iteration: u32 = 0,
};

pub const VariableDeclarator = struct {
    stage: enum { start, patterned, annotated, done } = .start,
};

pub const EnclosedOptions = struct {
    kind: Kind,
    inner: Procedure,
    closer: Kind,
};

pub const FrameRange = struct {
    base: u32,
    top: u32,
};

pub const RecordOptions = struct {
    expected: ?Kind = null,
    is_semantic: bool = false,
    position: u32,
};

pub const SpecifierKinds = struct {
    list: Kind,
    item: Kind,
};

pub const TemplateOptions = struct {
    tag: ?Checkpoint = null,
};

pub const TokenSpan = struct {
    from: u32,
    to: u32,
};

pub const accessibility_word_count: u32 = 3;
pub const balanced_slot_count: u32 = 1 << 8;
pub const balanced_stack_max: u32 = 1 << 6;
pub const loop_step_max: u32 = std.math.maxInt(u32);
pub const method_step_max: u32 = 8;
pub const nest_depth_max: u32 = 4_096;
pub const position_none: u32 = std.math.maxInt(u32);
pub const resume_count_max: u64 = std.math.maxInt(u32);
pub const scan_step_max: u32 = 1 << 16;
pub const task_count_max: u32 = 1 << 16;
pub const type_modifier_max: u32 = 3;

pub const ambient_words = [_][]const u8{
    "abstract",
    "async",
    "enum",
    "global",
    "interface",
    "module",
    "namespace",
    "type",
};

pub const exported_words = [_][]const u8{
    "enum",
    "interface",
    "module",
    "namespace",
};

pub const modifier_words = [_][]const u8{
    "private",
    "protected",
    "public",
    "abstract",
    "accessor",
    "async",
    "declare",
    "override",
    "readonly",
    "static",
};

pub const predefined_names = [_][]const u8{
    "any",
    "boolean",
    "never",
    "number",
    "object",
    "string",
    "symbol",
    "unknown",
    "void",
};

comptime {
    assert(task_count_max > nest_depth_max * 8);
    assert(balanced_stack_max < balanced_slot_count);
    assert(expression.value_count_max > expression.depth_max);
}

pub fn owed_of(frame: *const Frame) u32 {
    const stage_max: u32 = if (frame.variant == .argument) 2 else 1;

    assert(frame.checkpoint != null);
    assert(frame.stage <= stage_max);

    const bare_yield = frame.kind == .yield_expression and frame.stage == 0;

    const owed: u32 = switch (frame.variant) {
        .arrow, .binary => 2,
        .pair => 1,
        .ternary => 2 + @as(u32, frame.stage),
        .unary => if (bare_yield) 0 else 1,
        .argument, .array, .object, .paren, .subscript, .substitution, .template, .top => 0,
    };

    assert(owed <= 3);

    return owed;
}

pub fn expression_of(sequence: bool) Task {
    const task: Task = .{ .expression = .{ .sequence = sequence } };

    assert(task.expression.stage == .start);
    assert(!task.expression.required);

    return task;
}

pub fn expression_decorated() Task {
    const task: Task = .{ .expression = .{ .sequence = false, .decorated = true } };

    assert(task.expression.stage == .start);
    assert(!task.expression.required);

    return task;
}

pub fn expression_iterated() Task {
    const task: Task = .{ .expression = .{
        .sequence = false,
        .iterated = true,
        .required = true,
    } };

    assert(task.expression.stage == .start);
    assert(task.expression.iterated);

    return task;
}

pub fn expression_spread() Task {
    const task: Task = .{ .expression = .{ .sequence = false, .spread = true } };

    assert(task.expression.stage == .start);
    assert(task.expression.spread);

    return task;
}

pub fn expression_heritage() Task {
    const task: Task = .{ .expression = .{
        .sequence = false,
        .heritage = true,
        .required = true,
    } };

    assert(task.expression.stage == .start);
    assert(task.expression.heritage);

    return task;
}

pub fn expression_required() Task {
    return expression_required_of(false);
}

pub fn expression_required_of(sequence: bool) Task {
    const task: Task = .{ .expression = .{ .sequence = sequence, .required = true } };

    assert(task.expression.stage == .start);
    assert(task.expression.required);

    return task;
}

pub fn enclosed(kind: Kind, inner: Procedure) Task {
    assert(kind.is_node());
    assert(kind != .error_node);

    return .{ .enclosed = .{ .kind = kind, .inner = inner } };
}

pub fn enclosed_closed(options: EnclosedOptions) Task {
    assert(options.kind.is_node());
    assert(is_closer(options.closer));

    return .{ .enclosed = .{
        .kind = options.kind,
        .inner = options.inner,
        .closer = options.closer,
    } };
}

pub fn formal_parameters_of() Task {
    const task: Task = .{ .list = .{
        .kind = .formal_parameters,
        .opening = .expect,
        .closer = .paren_close,
        .item = .parameter,
        .style = .comma_ends,
    } };

    assert(task.list.kind.is_node());
    assert(is_closer(task.list.closer));

    return task;
}

pub fn argument_list_of() Task {
    const task: Task = .{ .list = .{
        .kind = .arguments,
        .opening = .bump,
        .closer = .paren_close,
        .item = .expression_single,
        .style = .comma_skips,
    } };

    assert(task.list.kind.is_node());
    assert(is_closer(task.list.closer));

    return task;
}

pub fn predefined_of(text: []const u8) bool {
    if (text.len == 0) return false;

    for (predefined_names) |held| {
        if (std.mem.eql(u8, held, text)) return true;
    }

    assert(text.len > 0);

    return false;
}

pub fn pattern_nested(kind: Kind, bound: bool) Task {
    const element: Procedure = if (bound) .binding_element else .pattern_element;
    const member: Procedure = if (bound) .object_binding_member else .object_pattern_member;

    assert(kind == .brace_open or kind == .bracket_open);
    assert(element != member);

    return switch (kind) {
        .bracket_open => .{ .list = .{
            .kind = .array_pattern,
            .opening = .bump,
            .closer = .bracket_close,
            .item = element,
            .style = .comma_skips,
        } },
        else => .{ .list = .{
            .kind = .object_pattern,
            .opening = .bump,
            .closer = .brace_close,
            .item = member,
            .style = .comma_skips,
        } },
    };
}

pub fn terminates_line(gap: []const u8) bool {
    assert(gap.len > 0);

    if (std.mem.findAny(u8, gap, "\n\r") != null) return true;

    const separator = std.mem.find(u8, gap, "\u{2028}") != null;
    const paragraph = std.mem.find(u8, gap, "\u{2029}") != null;

    return separator or paragraph;
}

pub fn list_elides(state: *const List) bool {
    assert(state.closer.is_token());
    assert(state.kind.is_node());

    if (state.style == .semicolon_skips) return true;
    return state.kind == .array_pattern;
}

const std = @import("std");
const Checkpoint = @import("../tree.zig").Checkpoint;
const Edition = @import("edition.zig").Edition;
const EventsType = @import("../tree.zig").EventsType;
const Kind = @import("kind.zig").Kind;
const expression = @import("expression.zig");
const lookahead = @import("lookahead.zig");
const frame_depth_max = @import("../tree.zig").frame_depth_max;
const assert = std.debug.assert;
const signature_qualifier_max = lookahead.signature_qualifier_max;

pub const RecordKinds = struct {
    expected: ?Kind = null,
    found: ?Kind = null,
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

pub const Advance = union(enum) {
    step: Step,
    call: Task,
};

pub const ChainSite = struct {
    base: u32,
    position: u32,
};

pub const Finished = struct {
    is_block: bool = false,
    is_lazy_bool: bool = false,
    kind: ?Kind = null,
};

pub const Jump = struct {
    kind: Kind,
    required: bool = false,
    words: u32 = 1,
};

pub const Operator = struct {
    kind: Kind,
    left: u8,
    right: u8,
    width: u32 = 1,
};

pub const Progress = struct {
    frame_count: u32,
    position: u32,
    value_count: u32,
};

pub const Separator = enum {
    none,
    parted,
    trailing,
};

pub const Value = struct {
    checkpoint: Checkpoint,
    comparison: u32 = index_none,
    is_block: bool = false,
    is_cast: bool = false,
    is_lazy_bool: bool = false,
    is_range: bool = false,
    is_reduced: bool = false,
    let_start: u32 = index_none,
};

pub const Task = union(enum) {
    arm: Arm,
    attributes: Attributes,
    bare_argument: BareArgument,
    bare_function: BareFunction,
    block: Block,
    block_expression: BlockExpression,
    block_statement: BlockStatement,
    bound_lifetimes: BoundLifetimes,
    builtin: Builtin,
    cast: Cast,
    closure: Closure,
    const_block_item: ConstBlockItem,
    constant_argument: ConstantArgument,
    delegation: Delegation,
    enum_item: EnumItem,
    enum_variant: EnumVariant,
    expression: Expression,
    extern_crate: ExternCrate,
    field: Field,
    field_pattern: FieldPattern,
    fields: Fields,
    file: File,
    foreign_module: ForeignMod,
    function: Function,
    generic_argument: GenericArgument,
    generic_arguments: GenericArguments,
    generic_parameter: GenericParameter,
    generics: Generics,
    if_expression: IfExpression,
    implementation_item: ImplItem,
    item: Item,
    items: Items,
    let_operand: LetOperand,
    local: Local,
    macro_item: MacroItem,
    match_expression: MatchExpression,
    member_list: MemberList,
    method_call: MethodCall,
    module_item: ModItem,
    parameter: Parameter,
    parameters: Parameters,
    parenthesized_arguments: ParenthesizedArguments,
    path: Path,
    path_operand: PathOperand,
    path_segments: PathSegments,
    pattern: Pattern,
    pattern_binding: PatternBinding,
    pattern_path: PatternPath,
    pattern_const: PatternConst,
    pattern_range: PatternRange,
    pattern_single: PatternSingle,
    pattern_slice: PatternSlice,
    pattern_struct: PatternStruct,
    pattern_tuple: PatternTuple,
    predicate: Predicate,
    qualified_path: QualifiedPath,
    receiver: Receiver,
    signature: Signature,
    statement: Statement,
    static_item: StaticItem,
    struct_field: StructField,
    struct_item: StructItem,
    trait_item: TraitItem,
    type_alias: TypeAlias,
    type_bounds: TypeBounds,
    type_bracketed: TypeBracketed,
    type_of: TypeOf,
    type_path: TypePath,
    type_tuple: TypeTuple,
    use_group: UseGroup,
    use_item: UseItem,
    use_tree: UseTree,
    visibility: Visibility,
    where_clause: WhereClause,
};

pub const Arm = struct {
    stage: enum { start, attributes, pattern, guard, body } = .start,
    checkpoint: ?Checkpoint = null,
    has_never: bool = false,
    start: u32 = 0,
};

pub const Attributes = struct {
    stage: enum { next, path, value, unsafe_path, unsafe_value, drain } = .next,
    inner: bool = false,
    step: ?Step = null,
    iteration: u32 = 0,
    checkpoint: ?Checkpoint = null,
    end: u32 = 0,
    faults: u32 = 0,
    mark: ?EventsType(Kind).Mark = null,
    start: u32 = 0,
};

pub const BareArgument = struct {
    stage: enum { start, attributes, named, typed } = .start,
    checkpoint: ?Checkpoint = null,
    faults: u32 = 0,
    first: bool = false,
    generic: bool = false,
    start: u32 = 0,
    wrapped: bool = false,
};

pub const BareFunction = struct {
    stage: enum { start, generics, parameters, next, argument, closed, result, finished } = .start,
    before: u32 = 0,
    checkpoint: Checkpoint,
    faults: u32 = 0,
    iteration: u32 = 0,
};

pub const BoundModifiers = struct {
    asynchronous: u32 = index_none,
    constant: u32 = index_none,
    polarity: u32 = index_none,

    pub fn lifetime_fault(modifiers: *const BoundModifiers) ?u32 {
        assert(modifiers.asynchronous > 0);
        assert(modifiers.constant > 0);

        if (modifiers.constant != index_none) return modifiers.constant;
        if (modifiers.polarity != index_none) return modifiers.polarity;
        if (modifiers.asynchronous != index_none) return modifiers.asynchronous;
        return null;
    }
};

pub const Block = struct {
    stage: enum { start, next, statement, closed } = .start,
    inner: bool = true,
    iteration: u32 = 0,
    before: u32 = 0,
};

pub const BlockExpression = struct {
    stage: enum { start, condition, pattern, wrapped, closed } = .start,
    checkpoint: Checkpoint,
    kind: Kind = .expr_block,
    operand: bool = false,
};

pub const BlockStatement = struct {
    stage: enum { start, block, done } = .start,
    held: ?Checkpoint = null,
};

pub const BoundLifetimes = struct {
    stage: enum { start, next, parameter, closed, finished } = .start,
    before: u32 = 0,
    iteration: u32 = 0,
};

pub const Builtin = struct {
    stage: enum { start, container, operand, closed } = .start,
    checkpoint: ?Checkpoint = null,
    end: u32 = 0,
    faults: u32 = 0,
    kind: Kind,
    start: u32 = 0,
    typed: bool = false,
};

pub const Cast = struct {
    stage: enum { start, typed } = .start,
    checkpoint: ?Checkpoint = null,
    faults: u32 = 0,
};

pub const Closure = struct {
    stage: enum {
        start,
        qualifiers,
        next,
        attributes,
        parameter,
        typed,
        separator,
        closed,
        body,
        result,
        block,
    } = .start,
    checkpoint: ?Checkpoint = null,
    held: ?Checkpoint = null,
    iteration: u32 = 0,
    before: u32 = 0,
};

pub const ConstBlockItem = struct {
    stage: enum { start, body } = .start,
    checkpoint: Checkpoint,
};

pub const ConstantArgument = struct {
    stage: enum { start, valued, done } = .start,
    faults: u32 = 0,
    start: u32 = 0,
};

pub const Delegation = struct {
    stage: enum { start, path, body } = .start,
    checkpoint: Checkpoint,
    kind: Kind,
};

pub const EnumItem = struct {
    stage: enum { start, generics, where, next, variant, closed, finished } = .start,
    before: u32 = 0,
    checkpoint: Checkpoint,
    iteration: u32 = 0,
};

pub const EnumVariant = struct {
    stage: enum { start, attributes, visibility, fields, value } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const Expression = struct {
    stage: enum { start, machine, resumed, fallback, progressed, finished } = .start,
    allow_let: bool = false,
    chained: bool = false,
    constant: bool = false,
    statement_expression: bool = false,
    structures: bool,
    required: bool = false,
    continued: ?Checkpoint = null,
    frames_base: u32 = 0,
    values_base: u32 = 0,
    operand: bool = true,
    before: Progress = .{ .frame_count = 0, .position = 0, .value_count = 0 },
    iteration: u32 = 0,
};

pub const ExternCrate = struct {
    checkpoint: Checkpoint,
};

pub const Field = struct {
    stage: enum { start, attributes, visibility, typed, valued } = .start,
    named: bool,
    checkpoint: ?Checkpoint = null,
};

pub const FieldPattern = struct {
    stage: enum { start, attributes, done } = .start,
    checkpoint: ?Checkpoint = null,
    start: u32 = 0,
};

pub const Fields = struct {
    stage: enum { start, next, field, closed } = .start,
    before: u32 = 0,
    end: u32 = 0,
    faults: u32 = 0,
    iteration: u32 = 0,
    kind: Kind,
};

pub const File = struct {
    stage: enum { start, attributes, items } = .start,
    edition: Edition = .default,
    is_expression: bool = false,
};

pub const ForeignMod = struct {
    stage: enum { start, members } = .start,
    checkpoint: Checkpoint,
};

pub const Function = struct {
    stage: enum { start, signature, body } = .start,
    checkpoint: Checkpoint,
    kind: Kind,
};

pub const GenericArgument = struct {
    stage: enum {
        start,
        attributes,
        arguments,
        bound,
        constraint,
        assoc_const,
        assoc_type,
        done,
    } = .start,
    associated: bool = false,
    checkpoint: ?Checkpoint = null,
    faults: u32 = 0,
    start: u32 = 0,
};

pub const GenericArguments = struct {
    stage: enum { start, next, argument, closed } = .start,
    iteration: u32 = 0,
    before: u32 = 0,
};

pub const GenericParameter = struct {
    stage: enum { start, attributes, constant, bounds, closed } = .start,
    checkpoint: ?Checkpoint = null,
    start: u32 = 0,
};

pub const Generics = struct {
    stage: enum { start, next, parameter, closed } = .start,
    iteration: u32 = 0,
    before: u32 = 0,
};

pub const IfExpression = struct {
    stage: enum { start, condition, block, chained, alternative } = .start,
    checkpoint: Checkpoint,
    held: ?Checkpoint = null,
    start: u32 = 0,
};

pub const ImplItem = struct {
    stage: enum { start, generics, trait_of, self_type, typed, where, members } = .start,
    checkpoint: Checkpoint,
    faults: u32 = 0,
    is_default: bool = false,
    is_negative: bool = false,
    is_reused: bool = false,
    is_unsafe: bool = false,
    separator: u32 = index_none,
    start: u32 = 0,
};

pub const Item = struct {
    stage: enum { start, attributes, visibility, body } = .start,
    before: u32,
    checkpoint: ?Checkpoint = null,
    defaulted: u32 = index_none,
    family: Kind = .item_fn,
    start: u32 = 0,
    statement: bool = false,
    visible: bool = false,
};

pub const Items = struct {
    stage: enum { next, item } = .next,
    closer: Kind,
    iteration: u32 = 0,
    before: u32 = 0,
};

pub const LetOperand = struct {
    stage: enum { start, pattern } = .start,
    checkpoint: ?Checkpoint = null,
    faulted: bool,
    start: u32 = 0,
};

pub const Local = struct {
    stage: enum { start, pattern, typed, initializer, valued, diverged, closed } = .start,
    checkpoint: Checkpoint,
    held: ?Checkpoint = null,
    start: u32 = 0,
};

pub const MacroItem = struct {
    stage: enum { start, path } = .start,
    checkpoint: Checkpoint,
    held: ?Checkpoint = null,
    is_braced: bool = false,
    kind: Kind,
    macro_rules: bool = false,
    opener: u32 = index_none,
};

pub const MatchExpression = struct {
    stage: enum { start, scrutinee, next, arm, closed, finished } = .start,
    checkpoint: Checkpoint,
    iteration: u32 = 0,
    before: u32 = 0,
    operand: bool = false,
};

pub const MemberList = struct {
    stage: enum { start, next, member } = .start,
    family: Kind,
    iteration: u32 = 0,
    before: u32 = 0,
};

pub const MethodCall = struct {
    stage: enum { start, arguments } = .start,
    checkpoint: Checkpoint,
    start: u32 = 0,
};

pub const ModItem = struct {
    stage: enum { start, attributes, items } = .start,
    checkpoint: Checkpoint,
};

pub const Parameter = struct {
    stage: enum { start, attributes, pattern, unnamed, typed, done } = .start,
    checkpoint: ?Checkpoint = null,
    faults: u32 = 0,
    first: bool,
    in_trait: bool,
    start: u32 = 0,
};

pub const Parameters = struct {
    stage: enum { start, next, parameter, closed } = .start,
    in_trait: bool = false,
    iteration: u32 = 0,
    before: u32 = 0,
};

pub const ParenthesizedArguments = struct {
    stage: enum { start, next, argument, closed, done } = .start,
    before: u32 = 0,
    iteration: u32 = 0,
};

pub const Path = struct {
    stage: enum { start, segments } = .start,
    style: PathStyle,
};

pub const PathOperand = struct {
    stage: enum { start, path } = .start,
    checkpoint: ?Checkpoint = null,
    start: u32 = 0,
};

pub const PathSegments = struct {
    stage: enum { next, segment } = .next,
    angled: bool = false,
    closing: bool = false,
    iteration: u32 = 0,
    style: PathStyle,
};

pub const PathStyle = enum {
    expression,
    module,
    type_of,
};

pub const Pattern = struct {
    stage: enum { start, single, closed, finished } = .start,
    alternated: bool = false,
    checkpoint: ?Checkpoint = null,
    guarded: bool = false,
    iteration: u32 = 0,
    sole: bool = false,
    start: u32 = 0,
    trailed: bool = false,
};

pub const PatternBinding = struct {
    stage: enum { start, bound } = .start,
    checkpoint: ?Checkpoint = null,
    doubled: bool = false,
};

pub const PatternPath = struct {
    stage: enum { start, path, done } = .start,
    checkpoint: ?Checkpoint = null,
    start: u32 = 0,
};

pub const PatternConst = struct {
    stage: enum { start, block, done } = .start,
    checkpoint: Checkpoint,
    start: u32,
};

pub const PatternRange = struct {
    stage: enum { start, path, constant } = .start,
    checkpoint: Checkpoint,
    held: ?Checkpoint = null,
    start: u32,
};

pub const PatternSingle = struct {
    stage: enum { start, closed } = .start,
    references: u32 = 0,
    start: u32 = 0,
};

pub const PatternSlice = struct {
    stage: enum { start, next, element, closed } = .start,
    iteration: u32 = 0,
    before: u32 = 0,
    start: u32 = 0,
};

pub const PatternStruct = struct {
    stage: enum { start, next, element, closed } = .start,
    checkpoint: Checkpoint,
    iteration: u32 = 0,
    before: u32 = 0,
    rested: bool = false,
    start: u32 = 0,
};

pub const PatternTuple = struct {
    stage: enum { start, next, element, closed, done } = .start,
    checkpoint: ?Checkpoint,
    held: ?Checkpoint = null,
    elements: u32 = 0,
    commas: u32 = 0,
    iteration: u32 = 0,
    before: u32 = 0,
    rested: bool = false,
    start: u32 = 0,
};

pub const Predicate = struct {
    stage: enum { start, attributes, lifetimes, typed, equated, closed } = .start,
    checkpoint: ?Checkpoint = null,
    faults: u32 = 0,
    start: u32,
};

pub const QualifiedPath = struct {
    stage: enum { start, typed, segments } = .start,
    style: PathStyle,
};

pub const Receiver = struct {
    stage: enum { start, typed } = .start,
    checkpoint: Checkpoint,
};

pub const Signature = struct {
    stage: enum { start, generics, parameters, result, where } = .start,
    in_trait: bool,
    start: u32,
};

pub const Statement = struct {
    stage: enum { start, invocation, attributes, valued, done } = .start,
    checkpoint: ?Checkpoint = null,
    start: u32 = 0,
};

pub const StaticItem = struct {
    stage: enum { start, generics, typed, bounded, valued, closed } = .start,
    checkpoint: Checkpoint,
    clause: u32 = index_none,
    faults: u32 = 0,
    kind: Kind,

    pub fn is_static(item: *const StaticItem) bool {
        assert(item.kind.is_node());
        assert(item.kind != .error_node);

        return item.kind == .foreign_item_static or item.kind == .item_static;
    }
};

pub const StructField = struct {
    stage: enum { start, attributes } = .start,
    group: u32,
    checkpoint: ?Checkpoint = null,
};

pub const StructItem = struct {
    stage: enum {
        start,
        generics,
        unnamed,
        unnamed_where,
        terminated,
        where,
        named,
    } = .start,
    checkpoint: Checkpoint,
    kind: Kind,
};

pub const TraitItem = struct {
    stage: enum {
        start,
        generics,
        bounds,
        alias_bounds,
        alias_where,
        where,
        members,
    } = .start,
    checkpoint: Checkpoint,
    colon: u32 = index_none,
    is_qualified: bool = false,
    start: u32,
};

pub const TypeAlias = struct {
    stage: enum { start, generics, bounds, where, typed, closed } = .start,
    checkpoint: Checkpoint,
    kind: Kind,
};

pub const TypeBounds = struct {
    stage: enum { next, binder, rebound, path, remainder, separator } = .next,
    checkpoint: ?Checkpoint = null,
    dynamic: bool = false,
    faults: u32 = 0,
    grouped: bool = false,
    held: u32 = index_none,
    iteration: u32 = 0,
    plural: bool = false,
    plusless: bool = false,
    start: u32 = 0,
    typed: bool = false,
};

pub const TypeBracketed = struct {
    stage: enum { start, element, length } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const TypeOf = struct {
    stage: enum {
        start,
        opened,
        node,
        binder,
        bound_path,
        bounded,
        pathed,
        typeof,
        unsafe_binder,
        closed,
        summed,
    } = .start,
    checkpoint: ?Checkpoint = null,
    faults: u32 = 0,
    held: u32 = index_none,
    plusless: bool = false,
    start: u32 = 0,
};

pub const TypePath = struct {
    stage: enum { start, qualified, path } = .start,
    checkpoint: ?Checkpoint = null,
};

pub const TypeTuple = struct {
    stage: enum { start, next, element, closed } = .start,
    checkpoint: ?Checkpoint = null,
    elements: u32 = 0,
    commas: u32 = 0,
    iteration: u32 = 0,
    before: u32 = 0,
};

pub const UseGroup = struct {
    stage: enum { start, next, tree, closed } = .start,
    iteration: u32 = 0,
    before: u32 = 0,
    start: u32 = 0,
};

pub const UseItem = struct {
    stage: enum { start, tree } = .start,
    checkpoint: Checkpoint,
};

pub const UseTree = struct {
    stage: enum { start, path, group } = .start,
};

pub const Visibility = struct {
    stage: enum { start, path } = .start,
    end: u32 = 0,
    faults: u32 = 0,
    start: u32 = index_none,
    typed: bool = false,
};

pub const WhereClause = struct {
    stage: enum { start, reserved, next, predicate, closed } = .start,
    before: u32 = 0,
    faults: u32 = 0,
    is_struct: bool = false,
    iteration: u32 = 0,
    start: u32 = 0,
};

pub const frame_allow_let: u8 = 1 << 0;
pub const frame_chained: u8 = 1 << 1;
pub const frame_constant: u8 = 1 << 2;
pub const frame_statement: u8 = 1 << 3;
pub const frame_structures: u8 = 1 << 4;
pub const index_none: u32 = std.math.maxInt(u32);
pub const nest_depth_max: u32 = 96;
pub const task_chain_max: u32 = 16;
pub const task_count_max: u32 = (frame_depth_max + nest_depth_max + 1) * task_chain_max;
pub const item_iteration_max: u32 = std.math.maxInt(u32);
pub const machine_step_max: u32 = std.math.maxInt(u32);
pub const resume_count_max: u64 = std.math.maxInt(u64);
pub const lookahead_max: u32 = 2;
pub const parameter_prefix_max: u32 = 4;

comptime {
    assert(task_count_max > nest_depth_max);
    assert(parameter_prefix_max < signature_qualifier_max);
    assert(@sizeOf(Task) <= 64);
}

pub fn fields_of(kind: Kind) Task {
    assert(kind.is_node());
    assert(kind == .fields_named or kind == .fields_unnamed);

    return .{ .fields = .{ .kind = kind } };
}

pub fn macro_item_of(checkpoint: Checkpoint, kind: Kind) Task {
    assert(kind.is_node());
    assert(checkpoint.index < std.math.maxInt(u32));

    return .{ .macro_item = .{ .checkpoint = checkpoint, .kind = kind } };
}

pub fn static_item_of(checkpoint: Checkpoint, kind: Kind) Task {
    assert(kind.is_node());
    assert(checkpoint.index < std.math.maxInt(u32));

    return .{ .static_item = .{ .checkpoint = checkpoint, .kind = kind } };
}

pub fn struct_item_of(checkpoint: Checkpoint, kind: Kind) Task {
    assert(kind == .item_struct or kind == .item_union);
    assert(checkpoint.index < std.math.maxInt(u32));

    return .{ .struct_item = .{ .checkpoint = checkpoint, .kind = kind } };
}

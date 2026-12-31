const std = @import("std");
const Category = @import("astgen_error.zig").Category;
const Span = @import("../../stdx.zig").bounded.Span;
const StaticRef = @import("astgen_literal.zig").StaticRef;

pub const ArrayShape = struct {
    element: u32,
    length: u32,
    sentinel: u32,
};

pub const Binding = struct {
    owner: u32,
    previous: u32,
    slot: u32,
    token: u32,
};

pub const BindingTarget = struct {
    owner: u32,
    token: u32,
};

pub const Bound = struct {
    existing: bool,
    slot: u32,
};

pub const Capture = struct {
    data: u32,
    namespace: u32,
    slot: u32,
    index: u16,
    kind: CaptureKind,
};

pub const CaptureKey = struct {
    data: u32,
    namespace: u32,
    kind: CaptureKind,
};

pub const CaptureKind = enum(u8) {
    declaration_reference,
    declaration_value,
    instruction,
    instruction_load,
    nested,
};

pub const CaptureLimit = struct {
    namespace_node: u32,
    reference_node: u32,
};

pub const CaptureSource = union(enum) {
    declaration: DeclarationKey,
    token: u32,
};

pub const CaptureSwitch = struct {
    capture: u32,
    node: u32,
};

pub const CaptureTarget = struct {
    data: u32,
    entry_index: u32,
    reference_node: u32,
};

pub const Conditional = struct {
    condition: u32,
    continuation: u32,
    error_token: u32,
    otherwise: u32,
    payload: u32,
    then: u32,
};

pub const Count = struct {
    count: u32,
    overflow: u32,
};

pub const DeclarationKey = struct {
    binding: u32,
    namespace: u32,
};

pub const DuplicateField = struct {
    name: u32,
    value: u32,
};

pub const DuplicateMember = struct {
    member: u32,
    token: u32,
};

pub const EntryDetail = union {
    generate: struct {
        location: Location,
        owner: u32,
        purpose: Purpose,
        target: Target,
    },
    local: struct {
        discarded: u32,
        instruction: u32,
        used: u32,
    },
    namespace: struct {
        captures: u32,
        id: u32,
    },
};

pub const EntryFlags = packed struct(u16) {
    category: Category = .capture,
    continue_reference: bool = false,
    defer_current: bool = false,
    hidden: bool = false,
    label_used: bool = false,
    lvalue: bool = false,
    maybe_comptime: bool = false,
    maybe_generic: bool = false,
    unlabeled_allowed: bool = false,
    used: bool = false,
    _: u4 = 0,
};

pub const EntryTag = enum(u8) {
    generate,
    local_noreturn,
    local_pointer,
    local_value,
    namespace,
};

pub const ErrorSpan = struct {
    main: u32,
    span: Span,
};

pub const Field = struct {
    alignment: u32,
    annotation: u32,
    comptime_token: u32,
    main: u32,
    tuple_like: bool,
    value: u32,
};

pub const FrameFlags = packed struct(u16) {
    allocated: bool = false,
    boundary: bool = false,
    bounded: bool = false,
    closed: bool = false,
    diverted: bool = false,
    mutable: bool = false,
    reference: bool = false,
    track: bool = false,
    variadic: bool = false,
    _: u7 = 0,
};

pub const FunctionShape = struct {
    address_space: u32,
    alignment: u32,
    bang: u32,
    calling_convention: u32,
    extern_token: u32,
    fn_token: u32,
    inline_token: u32,
    library: u32,
    name: u32,
    parameters: u32,
    return_type: u32,
    section: u32,
};

pub const Gen = packed struct(u16) {
    comptime_scope: bool = false,
    defer_scope: bool = false,
    diverted: bool = false,
    function_scope: bool = false,
    nosuspend_scope: bool = false,
    suspend_scope: bool = false,
    typeof_scope: bool = false,
    variadic: bool = false,
    within_function: bool = false,
    _: u7 = 0,
};

pub const Item = union(enum) {
    node: u32,
    token: u32,
};

pub const Jump = struct {
    has_operand: bool,
    is_continue: bool,
    label: u32,
};

pub const JumpCandidate = struct {
    index: u32,
    node: u32,
};

pub const Location = enum(u8) {
    coerced,
    destructure,
    discard,
    inferred_pointer,
    none,
    pointer,
    reference,
    reference_constant,
    reference_typed,
    typed,
};

pub const MemberName = struct {
    field: bool,
    missing: bool,
    space: Space,
    token: u32,
};

pub const Mode = enum(u8) {
    body,
    comptime_expression,
    expression,
    lvalue,
};

pub const NamespaceSpan = struct {
    crossed: u32,
    enclosing: u32,
};

pub const NodeIndex = struct {
    index: u32,
    node: u32,
};

pub const NodeToken = struct {
    node: u32,
    token: u32,
};

pub const ParameterCursor = struct {
    child: u32,
    proto: u32,
    token: u32,
};

pub const PlanFlags = packed struct(u8) {
    hint: bool = false,
    mask: bool = false,
    _: u6 = 0,
};

pub const PointerShape = struct {
    address_space: u32,
    alignment: u32,
    allowzero_token: u32,
    bit_end: u32,
    bit_start: u32,
    c_pointer: bool,
    child: u32,
    const_token: u32,
    duplicate_token: u32,
    sentinel: u32,
    volatile_token: u32,
};

pub const PointerSlot = enum {
    address_space,
    alignment,
    bit_end,
    bit_start,
    child,
    sentinel,
};

pub const Procedure = enum(u8) {
    array_type,
    assembly,
    assign,
    block,
    break_expression,
    builtin,
    call,
    catch_expression,
    children,
    comptime_declaration,
    comptime_expression,
    container,
    continue_expression,
    defer_statement,
    destructure,
    for_expression,
    function_declaration,
    function_type,
    global_variable,
    if_expression,
    initializer,
    local_variable,
    nosuspend_expression,
    pointer_type,
    return_expression,
    suspend_expression,
    switch_expression,
    test_declaration,
    while_expression,
};

pub const Purpose = enum(u8) {
    assignment,
    none,
    return_address,
    return_value,
};

pub const RegroupBounds = struct {
    node: u32,
    stop: u32,
};

pub const Resolution = struct {
    binding: u32,
    crossed: u32,
    entry: u32,
    kind: ResolutionKind,
    other_binding: u32 = none,
    other_entry: u32 = none,
};

pub const ResolutionKind = enum {
    ambiguous,
    declaration,
    local,
    undeclared,
};

pub const ResolveQuery = struct {
    enclosing: u32,
    head: u32,
    token: u32,
};

pub const Scan = struct {
    duplicate: bool,
    fields: u32,
    invalid: bool,
    underscore: bool,
};

pub const ScopeMark = struct {
    binding_base: u32,
    entry_base: u32,
};

pub const Slot = struct {
    hash: u32,
    token: u32,
    top: u32,
    duplicate: bool,
    space: Space,
};

pub const SlotLookup = struct {
    hash: u32,
    token: u32,
};

pub const Space = enum(u8) {
    binding,
    decltest,
    error_field,
    init_field,
    member,
    test_name,
};

pub const SwitchItem = struct {
    case: u32,
    item: u32,
};

pub const Target = enum(u8) {
    loop,
    none,
    switch_continue,
};

pub const TokenHead = struct {
    head: u32,
    token: u32,
};

pub const TokenPair = struct {
    first: u32,
    second: u32,
};

pub const TunnelTarget = struct {
    crossed: u32,
    data: u32,
    enclosing: u32,
    reference_node: u32,
};

pub const Value = struct {
    appended: bool = true,
    diverges: bool = false,
    instruction: u32 = none,
    settled: bool = false,
    static_reference: StaticRef = .none,
};

const none: u32 = std.math.maxInt(u32);

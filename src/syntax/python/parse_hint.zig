const std = @import("std");
const assert = std.debug.assert;
const Checkpoint = @import("../tree.zig").Checkpoint;
const Diagnostic = @import("../diagnostic.zig").Diagnostic;
const Events = @import("../tree.zig").EventsType(Kind);
const Kind = @import("kind.zig").Kind;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const expression = @import("expression.zig");
const identifier = @import("identifier.zig");
const parse_literals = @import("parse_literals.zig");
const recovery = @import("recovery.zig");

pub const Extent = struct {
    first: u32,
    last: u32,
};

pub const Block = struct {
    stage: enum { start, statements } = .start,
};

pub const Compound = struct {
    kind: Kind,
    stage: enum { start, body, alternate } = .start,
};

pub const ElseClause = struct {
    stage: enum { start, body } = .start,
};

pub const If = struct {
    opened: u32 = 0,
    stage: enum { start, branch, alternate } = .start,
};

pub const Match = struct {
    cases: u32 = 0,
    iteration: u32 = 0,
    stage: enum { start, case } = .start,
    strayed: bool = false,
};

pub const Progress = struct {
    frame_count: u32,
    position: u32,
    value_count: u32,
};

pub const Resumed = enum {
    called,
    returned,
};

pub const Statements = struct {
    before: u32 = 0,
    iteration: u32 = 0,
    stage: enum { loop, statement } = .loop,
};

pub const Step = enum {
    done,
    operand,
    operator,
};

pub const StrayCase = struct {
    diag_before: u32 = 0,
    indented: bool = false,
    pattern_position: u32 = 0,
    rule_before: u32 = 0,
    span: Span = .{ .offset = 0, .length = 0 },
    stage: enum { start, body } = .start,
};

pub const Task = union(enum) {
    block: Block,
    compound: Compound,
    else_clause: ElseClause,
    if_statement: If,
    match_statement: Match,
    statements: Statements,
    stray_case: StrayCase,
    try_statement: Try,
};

pub const Try = struct {
    checkpoint: ?Checkpoint = null,
    iteration: u32 = 0,
    plain: bool = false,
    stage: enum { start, handlers, handler, alternate, finally } = .start,
    starred: bool = false,
};

pub const WalrusAction = enum {
    accept,
    assert_315,
    invalid_target,
    stop,
};

pub const Range = struct {
    end: u32,
    start: u32,
};

const TargetStep = union(enum) {
    invalid: Span,
    leaf,
    unwrapped,
};

const ExpressionStop = struct {
    end: u32,
    next: u32,
};

const ExpressionScan = struct {
    committed_end: u32,
    depth: u32,
    end_last: u32,
    expect_operand: bool,
    trailing_operator: bool,
};

const BitwiseOrState = struct {
    depth: u32 = 0,
    end_offset: u32 = 0,
    expect_operand: bool = true,
    fstr_depth: u32 = 0,
    valid: bool = false,

    fn step_operand(state: *BitwiseOrState, kind: Kind, token: Token) bool {
        assert(kind.is_token());
        assert(token.length <= std.math.maxInt(u32) - token.offset);
        assert(state.expect_operand);

        if (is_bitwise_or_unary(kind)) return true;

        if (kind == .f_string_start) {
            state.fstr_depth = 1;
            state.expect_operand = false;
            state.valid = false;

            return true;
        }

        const atom = kind == .identifier or expression.is_literal(kind);
        if (!atom) return false;

        state.end_offset = token.end();
        state.expect_operand = false;
        state.valid = true;

        return true;
    }

    fn step_operator(state: *BitwiseOrState, kind: Kind, token: Token) bool {
        assert(kind.is_token());
        assert(token.length <= std.math.maxInt(u32) - token.offset);
        assert(!state.expect_operand);

        if (kind == .dot) {
            state.expect_operand = true;
            state.valid = false;

            return true;
        }

        if (expression.infix_of(kind)) |infix| {
            if (infix.left >= expression.power_bar_left) {
                state.expect_operand = true;
                state.valid = false;

                return true;
            }
        }

        if (kind == .f_string_start) {
            state.fstr_depth = 1;
            state.valid = false;

            return true;
        }

        if (expression.is_string(kind)) {
            state.end_offset = token.end();

            return true;
        }

        return false;
    }

    fn step_fstr(state: *BitwiseOrState, kind: Kind, token: Token) bool {
        assert(state.fstr_depth > 0);
        assert(kind.is_token());
        assert(token.length <= std.math.maxInt(u32) - token.offset);

        if (kind == .f_string_start) state.fstr_depth += 1;
        if (kind != .f_string_end) return false;

        state.fstr_depth -= 1;

        if (state.fstr_depth != 0) return false;
        if (state.depth != 0) return false;

        state.end_offset = token.end();
        state.expect_operand = false;
        state.valid = true;

        return true;
    }
};

pub const LegacyChainHit = struct {
    emit_end: u32,
    kind: Kind,
    span: Span,
};

pub const Shape = struct {
    annotation: ?u32,
    assign: ?u32,
    augmented: ?u32,
};

const DisjunctionStop = struct {
    end: u32,
    next: u32,
};

pub const MisplacedContext = struct {
    comp_span: ?Span,
    content_span: ?Span,
    element_span: ?Span,
    frame: *const expression.Frame,
    position: u32,
    raw: []const Kind,
    significant_next: u32,
    source: []const u8,
    tokens: []const Token,
    value_count: u32,
    version: PythonVersion,
};

pub const MisplacedHit = struct {
    ast_38: bool = false,
    kind: Kind,
    span: Span,
};

pub const CaseHeaderResult = union(enum) {
    not_case,
    pattern_error: Span,
    stray_case: u32,
};

const CaseFrameKind = enum {
    bracket,
    class_arguments,
    mapping,
    paren,
    top,
};

const CaseFrame = struct {
    has_comma: bool = false,
    has_item: bool = false,
    has_keyword: bool = false,
    has_rest: bool = false,
    has_star: bool = false,
    kind: CaseFrameKind = .top,
};

const CaseAtomStep = union(enum) {
    closed: u32,
    failed,
    opened: struct { frame: CaseFrameKind, next: u32 },
    pattern_error: Span,
};

const CaseAfterStep = union(enum) {
    close,
    continue_item: u32,
    continue_after: u32,
    failed,
};

pub const AliasForm = enum {
    bare,
    dotted,
    enclosed,
};

pub const AnnotatedBadTarget = struct {
    ann_failed: bool,
    bare_star: bool,
    colon_position: u32,
    comma_position: ?u32,
    diag_before_ann: u32,
    rule_before_ann: u32,
    start: u32,
    target_span: ?Span,
    value_failed: bool,
};

pub const BadAssignTarget = struct {
    diag_before_rhs: u32,
    operator_position: u32,
    rhs_failed: bool,
    rule_before_rhs: u32,
    tail_ok: bool,
    target_span: ?Span,
};

pub const BinaryInfix = struct {
    kind: Kind,
    left: u8,
    right: u8,
    token: Kind,
};

pub const BinaryOperator = struct {
    kind: Kind,
    token: Kind,
};

pub const ClassClose = struct {
    argument_count: u32,
    offset_last: u32,
    positional: bool,
};

pub const DeleteItem = struct {
    diag_before: u32,
    item_start: u32,
    rule_before: u32,
};

pub const ExceptMix = struct {
    except_position: u32,
    star_position: u32,
    starred: bool,
};

pub const ExceptTupleAs = struct {
    as_position: u32,
    comma_position: u32,
    extras: u32,
    has_colon: bool,
    span_first: ?Span,
};

pub const GroupContext = struct {
    base: u32,
    group: u32,
};

pub const LambdaParameterFault = struct {
    equal_position: u32,
    lead: Kind,
    position_first: u32,
    reason: expression.Signature.Reason,
    span: Span,
};

pub const ParameterFault = struct {
    bare_position: u32,
    equal_position: u32,
    lead: Kind,
    offset_first: u32,
    reason: expression.Signature.Reason,
    span: Span,
};

pub const StarAfterDoubleStar = struct {
    comma_position: u32,
    keyword_position_first: u32,
    star_position: u32,
};

pub const TypeParamsResult = struct {
    default_equal_first: ?Span = null,
    subscript_equal_first: ?Span = null,
    had_error: bool = false,
    had_star_bound: bool = false,
};

pub const CommaSkipAction = union(enum) {
    hint_from: u32,
    legacy,
    none,
    skip_plain,
};

pub const CommaSkipContext = struct {
    diagnostics: []const Diagnostic,
    kind: Kind,
    raw: []const Kind,
    second_position: u32,
    source: []const u8,
    span_first: Span,
    token_first: u32,
    tokens: []const Token,
    version: PythonVersion,
};

pub const StarredShortAction = union(enum) {
    bump_rule,
    none,
    record_star: Span,
};

pub const AssignChainAction = union(enum) {
    bad: Span,
    hint: Span,
    none,
};

pub const AssignChainInput = struct {
    chain_broken: bool,
    diag_before: u32,
    diagnostics: []const Diagnostic,
    exhausted: bool,
    range: Range,
    raw: []const Kind,
    rhs_start: u32,
    rule_changed: bool,
    targets: []const Extent,
    tokens: []const Token,
    version: PythonVersion,
};

pub const DeleteStarAction = union(enum) {
    none,
    record: Span,
    truncate: Span,
};

pub const BadAssignAction = union(enum) {
    ast_38: MisplacedHit,
    none,
    truncate: struct { diag_cut: u32, hit: MisplacedHit },
};

pub const InvalidWalrusAction = union(enum) {
    expected_expression,
    lhs: struct { diag_cut: u32, rule_next: u32 },
    none,
    operator: struct { diag_cut: u32, span: Span },
};

const WalrusPositionalTarget = union(enum) {
    keep,
    none,
    token: u32,
};

pub const ExceptMixOutcome = enum {
    bare_star,
    expression_first,
    keep,
    mix,
    star_position,
};

pub const ExceptMixState = struct {
    bare_star: bool,
    has_colon: bool,
    header_error: bool,
    listed: bool,
    span_first: ?Span,
};

pub const DiagnosticMerge = enum {
    append,
    ignore,
    replace,
};

pub const InvalidEqualAction = union(enum) {
    none,
    record_equal: struct { bump_rule: bool, diag_cut: u32, span: Span },
    record_span: struct { diag_cut: u32, rule_next: u32, span: Span },
};

pub const InvalidEqualContext = struct {
    at_chained: bool,
    diagnostics: []const Diagnostic,
    emitted_end: ?u32,
    frame: *const expression.Frame,
    lhs_start: u32,
    raw: []const Kind,
    rule_count: u32,
    tokens: []const Token,
    value_count: u32,
};

pub const BareGenContext = struct {
    diagnostics: []const Diagnostic,
    frame: *const expression.Frame,
    raw: []const Kind,
    rest_end: u32,
    rule_count: u32,
    source: []const u8,
    tokens: []const Token,
    version: PythonVersion,
};

pub const PrefixNotHit = struct {
    bump_rule: bool,
    kind: Kind,
    short_op: ?u32,
    span: Span,
};

pub const AttributeErrorHit = union(enum) {
    expected_identifier,
    literal: MisplacedHit,
    token: u32,
};

pub const BraceEntryAction = union(enum) {
    expected_expression,
    none,
    record_colon: Span,
    unexpected_token,
};

pub const ConversionAction = union(enum) {
    bump_and_ok,
    none,
    record_between: struct { bump: bool, kind: Kind, span: Span },
    record_literal: MisplacedHit,
    unexpected_token,
};

pub const ShortCondAction = union(enum) {
    none,
    record: struct { bump_rule: bool, span: Span },
    stop,
};

pub const ShortCondContext = struct {
    at_colon: bool,
    checkpoint_span: ?Span,
    diagnostics: []const Diagnostic,
    emitted_end: ?u32,
    frame: *const expression.Frame,
    raw: []const Kind,
    significant_position: u32,
    source_length: u32,
    tokens: []const Token,
    value_count: u32,
    version: PythonVersion,
};

pub const CompForMisplaced = enum {
    misplaced,
    none,
    unexpected,
};

pub const Juxta310Action = union(enum) {
    none,
    record_gap: struct { truncate: bool },
    record_span_314: struct { span: Span, truncate: bool },
};

pub const Juxta310Context = struct {
    diag_tail: u32,
    diagnostics: []const Diagnostic,
    gap_position: u32,
    raw: []const Kind,
    rule_changed: bool,
    soft_lead: bool,
    source: []const u8,
    tail_end: u32,
    tokens: []const Token,
    version: PythonVersion,
};

pub const ForMissingInAction = union(enum) {
    expected_in,
    invalid_target: Span,
    py39_hit: MisplacedHit,
};

pub const ForMissingInContext = struct {
    diag_before: u32,
    diagnostics: []const Diagnostic,
    exhausted: bool,
    raw: []const Kind,
    rule_changed: bool,
    significant_next: u32,
    target_end: u32,
    target_start: u32,
    tokens: []const Token,
    version: PythonVersion,
};

pub const ExceptAsAction = union(enum) {
    expected_identifier,
    literal: Span,
    token: u32,
};

pub const TypeParamDefault = struct {
    emitted_end: ?u32,
    equal_position: u32,
    has_bound: bool,
    kind: Kind,
    parameter_start: u32,
    value_is_star: bool,
    value_ok: bool,
};

pub const MisplacedEventsContext = struct {
    events: *const Events,
    frame: *const expression.Frame,
    position: u32,
    raw: []const Kind,
    significant_next: u32,
    source: []const u8,
    tokens: []const Token,
    value_count: u32,
    version: PythonVersion,
};

const target_stack_max: u32 = 256;

const augmented_kinds = [_]Kind{
    .ampersand_equal,
    .at_equal,
    .bar_equal,
    .caret_equal,
    .greater_greater_equal,
    .less_less_equal,
    .minus_equal,
    .percent_equal,
    .plus_equal,
    .slash_equal,
    .slash_slash_equal,
    .star_equal,
    .star_star_equal,
};

const case_depth_max: u32 = 128;

pub fn compound_of(kind: Kind) Task {
    assert(kind.is_node());
    assert(kind.category() != .other);

    return .{ .compound = .{ .kind = kind } };
}

pub fn is_augmented(kind: Kind) bool {
    assert(kind.is_token());

    return std.mem.findScalar(Kind, &augmented_kinds, kind) != null;
}

pub fn is_closer(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .brace_close, .bracket_close, .paren_close => true,
        else => false,
    };
}

pub fn is_comma_hint_operand(kind: Kind) bool {
    assert(kind.is_token());

    if (expression.is_literal(kind)) return true;

    return switch (kind) {
        .await_keyword,
        .brace_open,
        .bracket_open,
        .f_string_start,
        .identifier,
        .lambda_keyword,
        .not_keyword,
        .paren_open,
        .tilde,
        => true,
        else => false,
    };
}

pub fn is_layout(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .comment, .dedent, .indent, .newline => true,
        else => false,
    };
}

pub fn is_match_expression_follower(kind: Kind) bool {
    assert(kind.is_token());

    if (expression.infix_of(kind) != null) return true;
    if (is_augmented(kind)) return true;

    return switch (kind) {
        .bracket_open,
        .colon,
        .colon_equal,
        .comma,
        .dedent,
        .dot,
        .equal,
        .if_keyword,
        .is_keyword,
        .newline,
        .not_keyword,
        .paren_open,
        .semicolon,
        => true,
        else => false,
    };
}

pub fn is_opener(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .brace_open, .bracket_open, .paren_open => true,
        else => false,
    };
}

pub fn is_unary_kind(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .await_keyword, .lambda_keyword, .minus, .not_keyword, .plus, .tilde => true,
        else => false,
    };
}

pub fn closer_of(raw: []const Kind, opening: u32) ?u32 {
    assert(opening < raw.len);
    assert(is_opener(raw[opening]));

    var depth: u32 = 0;
    var scan = opening;

    while (scan < raw.len) : (scan += 1) {
        const kind = raw[scan];

        if (is_opener(kind)) depth += 1;

        if (is_closer(kind)) {
            depth -= 1;

            if (depth == 0) return scan;
        }
    }

    return null;
}

pub fn target_first(raw: []const Kind, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        if (!is_layout(raw[scan])) return scan;
    }

    return null;
}

pub fn target_last(raw: []const Kind, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var scan = range.end;

    while (scan > range.start) {
        scan -= 1;

        if (!is_layout(raw[scan])) return scan;
    }

    return null;
}

pub fn target_strip(raw: []const Kind, range: Range) ?Extent {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var first = range.start;
    var last = range.end;

    for (0..raw.len + 1) |_| {
        last = target_last(raw, .{ .end = last, .start = first }) orelse return null;

        const enclosed = raw[first] == .paren_open and closer_of(raw, first) == last;
        if (!enclosed) break;

        first = target_first(raw, .{ .end = last, .start = first + 1 }) orelse return null;
    }

    assert(first <= last);

    return .{ .first = first, .last = last };
}

pub fn target_shaped(raw: []const Kind, extent: Extent) bool {
    assert(extent.first <= extent.last);
    assert(extent.last < raw.len);

    const first = extent.first;
    const last = extent.last;
    const head = raw[first];
    if (head == .star) return false;
    if (is_unary_kind(head)) return false;

    var depth: u32 = 0;
    var scan = first;

    while (scan <= last) : (scan += 1) {
        const kind = raw[scan];
        if (is_layout(kind)) continue;

        if (is_opener(kind)) depth += 1;
        if (is_closer(kind)) depth -|= 1;

        if (depth == 0) {
            const bracket = is_opener(kind) or is_closer(kind);

            if (!bracket) {
                const operand = kind == .identifier or kind == .dot or
                    expression.is_literal(kind) or expression.is_piece(kind) or
                    kind == .string_format;
                if (!operand) return false;
            }
        }
    }

    const tail = raw[last];

    if (tail == .bracket_close) return raw[first] != .bracket_open or
        closer_of(raw, first) != last;

    if (tail != .identifier) return false;
    if (first == last) return true;

    const before = target_last(raw, .{ .end = last, .start = first }) orelse return false;
    return raw[before] == .dot;
}

pub fn single_target(raw: []const Kind, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    const extent = target_strip(raw, range) orelse return false;
    return target_shaped(raw, extent);
}

pub fn outer_comma_first(raw: []const Kind, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var depth: u32 = 0;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = raw[scan];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth == 0) {
            if (kind == .comma) return scan;
        }
    }

    return null;
}

pub fn has_outer_augmented(raw: []const Kind, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var depth: u32 = 0;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = raw[scan];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth == 0) {
            if (is_augmented(kind)) return true;
        }
    }

    return false;
}

pub fn has_outer_for(raw: []const Kind, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var depth: u32 = 0;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = raw[scan];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth == 0) {
            if (kind == .for_keyword) return true;
        }
    }

    return false;
}

pub fn has_outer_comma_or_for(raw: []const Kind, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var depth: u32 = 0;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = raw[scan];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth == 0) {
            if (kind == .comma) return true;
            if (kind == .for_keyword) return true;
        }
    }

    return false;
}

pub fn unwrap_extent(raw: []const Kind, extent: Extent) Extent {
    assert(extent.first <= extent.last);
    assert(extent.last < raw.len);

    var first = extent.first;
    var last = extent.last;

    for (0..raw.len + 1) |_| {
        if (first >= last) break;
        if (raw[first] != .paren_open) break;
        if (raw[last] != .paren_close) break;
        if (closer_of(raw, first) != last) break;
        if (has_outer_comma_or_for(raw, .{ .end = last, .start = first + 1 })) break;

        const inner_first = target_first(raw, .{ .end = last, .start = first + 1 }) orelse break;
        const inner_last = target_last(raw, .{ .end = last, .start = inner_first }) orelse break;

        first = inner_first;
        last = inner_last;
    }

    return .{ .first = first, .last = last };
}

pub fn invalid_target_in_tokens(
    tokens: []const Token,
    raw: []const Kind,
    range: Range,
    allow_starred: bool,
) ?Span {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);
    assert(tokens.len == raw.len);

    const first = target_first(raw, range) orelse return null;
    const last = target_last(raw, .{ .end = range.end, .start = first }) orelse return null;
    var stack: [target_stack_max]Extent = undefined;
    var top: u32 = 1;

    stack[0] = .{ .first = first, .last = last };

    for (0..raw.len + 1) |_| {
        if (top == 0) return null;

        top -= 1;

        const item = stack[top];

        if (split_target_commas(raw, item, &stack, &top)) continue;

        switch (target_unwrap_step(tokens, raw, item, allow_starred, &stack, &top)) {
            .unwrapped => continue,
            .invalid => |span| return span,
            .leaf => {},
        }

        const top_level = item.first == first and item.last == last;

        if (invalid_single_target(tokens, raw, item, top_level)) |span| return span;
    }

    return null;
}

fn target_unwrap_step(
    tokens: []const Token,
    raw: []const Kind,
    item: Extent,
    allow_starred: bool,
    stack: *[target_stack_max]Extent,
    top: *u32,
) TargetStep {
    assert(item.first <= item.last);
    assert(item.last < raw.len);
    assert(tokens.len == raw.len);

    const kind_first = raw[item.first];
    const kind_last = raw[item.last];
    const span: Span = .between(.{
        .start = tokens[item.first].offset,
        .stop = tokens[item.last].end(),
    });

    const wrapped = (kind_first == .paren_open and kind_last == .paren_close) or
        (kind_first == .bracket_open and kind_last == .bracket_close);

    if (wrapped) {
        if (closer_of(raw, item.first) == item.last) {
            if (has_outer_for(raw, .{ .end = item.last, .start = item.first + 1 })) {
                return .{ .invalid = span };
            }

            if (top.* < target_stack_max) {
                const inner_first = target_first(
                    raw,
                    .{ .end = item.last, .start = item.first + 1 },
                ) orelse return .unwrapped;
                const inner_last = target_last(
                    raw,
                    .{ .end = item.last, .start = inner_first },
                ) orelse return .unwrapped;

                stack[top.*] = .{ .first = inner_first, .last = inner_last };
                top.* += 1;
            }

            return .unwrapped;
        }
    }

    if (kind_first == .star) {
        if (!allow_starred) return .{ .invalid = span };

        if (top.* < target_stack_max) {
            const inner_first = target_first(
                raw,
                .{ .end = item.last + 1, .start = item.first + 1 },
            ) orelse return .unwrapped;

            stack[top.*] = .{ .first = inner_first, .last = item.last };
            top.* += 1;
        }

        return .unwrapped;
    }

    return .leaf;
}

fn split_target_commas(
    raw: []const Kind,
    item: Extent,
    stack: *[target_stack_max]Extent,
    top: *u32,
) bool {
    assert(item.first <= item.last);
    assert(item.last < raw.len);

    var commas: [target_stack_max]u32 = undefined;
    var comma_count: u32 = 0;
    var depth: u32 = 0;
    var scan = item.first;

    while (scan <= item.last) : (scan += 1) {
        const kind = raw[scan];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth == 0) {
            if (kind == .comma) {
                if (comma_count < target_stack_max) {
                    commas[comma_count] = scan;
                    comma_count += 1;
                }
            }
        }
    }

    if (comma_count == 0) return false;

    var segment_end = item.last + 1;
    var index = comma_count;

    while (index > 0) {
        index -= 1;

        const comma_index = commas[index];

        push_target_segment(raw, .{ .end = segment_end, .start = comma_index + 1 }, stack, top);

        segment_end = comma_index;
    }

    push_target_segment(raw, .{ .end = segment_end, .start = item.first }, stack, top);

    return true;
}

fn push_target_segment(
    raw: []const Kind,
    range: Range,
    stack: *[target_stack_max]Extent,
    top: *u32,
) void {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    if (top.* >= target_stack_max) return;

    const segment_first = target_first(raw, range) orelse return;

    const segment_last = target_last(raw, .{
        .end = range.end,
        .start = segment_first,
    }) orelse return;

    stack[top.*] = .{ .first = segment_first, .last = segment_last };
    top.* += 1;
}

fn invalid_single_target(
    tokens: []const Token,
    raw: []const Kind,
    item: Extent,
    top_level: bool,
) ?Span {
    assert(item.first <= item.last);
    assert(item.last < raw.len);
    assert(tokens.len == raw.len);

    var last = item.last;

    if (top_level) {
        if (raw[last] == .dot) {
            if (last > item.first) {
                last = target_last(raw, .{ .end = last, .start = item.first }) orelse return null;
            }
        }
    }

    const extent: Extent = .{ .first = item.first, .last = last };
    if (target_shaped(raw, extent)) return null;

    return .between(.{ .start = tokens[extent.first].offset, .stop = tokens[extent.last].end() });
}

pub fn scan_item_end(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    start: u32,
) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(start <= raw.len);
    assert(tokens.len == raw.len);

    if (start >= raw.len) {
        const end: u32 = @intCast(source.len);

        assert(end == source.len);

        return end;
    }

    var depth: u32 = 0;
    var position = start;
    var end_last = tokens[start].end();

    while (position < raw.len) : (position += 1) {
        const kind = raw[position];
        if (kind == .comment) continue;

        if (is_opener(kind)) {
            depth += 1;
            end_last = tokens[position].end();

            continue;
        }

        if (is_closer(kind)) {
            if (depth == 0) break;

            depth -= 1;
            end_last = tokens[position].end();

            continue;
        }

        if (depth == 0) {
            switch (kind) {
                .comma, .dedent, .newline, .semicolon => break,
                else => {},
            }
        }

        if (!is_layout(kind)) end_last = tokens[position].end();
    }

    assert(end_last <= source.len);

    return end_last;
}

pub fn scan_expression_end(tokens: []const Token, raw: []const Kind, start: u32) u32 {
    assert(start < raw.len);
    assert(tokens.len == raw.len);

    return scan_expression_stop(tokens, raw, .{ .end = @intCast(raw.len), .start = start }).end;
}

fn scan_expression_stop(tokens: []const Token, raw: []const Kind, range: Range) ExpressionStop {
    assert(range.start < range.end);
    assert(range.end <= raw.len);
    assert(tokens.len == raw.len);

    var state: ExpressionScan = .{
        .committed_end = tokens[range.start].end(),
        .depth = 0,
        .end_last = tokens[range.start].end(),
        .expect_operand = true,
        .trailing_operator = false,
    };
    var position = range.start;

    while (position < range.end) : (position += 1) {
        if (!scan_expression_step(
            tokens,
            raw,
            .{ .end = range.end, .start = position },
            &state,
        )) break;
    }

    return .{
        .end = if (state.trailing_operator) state.committed_end else state.end_last,
        .next = position,
    };
}

fn scan_expression_step(
    tokens: []const Token,
    raw: []const Kind,
    range: Range,
    state: *ExpressionScan,
) bool {
    assert(range.start < range.end);
    assert(range.end <= raw.len);
    assert(tokens.len == raw.len);

    const position = range.start;
    const kind = raw[position];
    if (kind == .comment) return true;

    if (is_opener(kind)) {
        state.depth += 1;
        state.end_last = tokens[position].end();
        state.committed_end = state.end_last;
        state.expect_operand = false;
        state.trailing_operator = false;

        return true;
    }

    if (is_closer(kind)) {
        if (state.depth == 0) return false;

        state.depth -= 1;
        state.end_last = tokens[position].end();
        state.committed_end = state.end_last;
        state.expect_operand = false;
        state.trailing_operator = false;

        return true;
    }

    if (state.depth > 0) {
        if (!is_layout(kind)) {
            state.end_last = tokens[position].end();
            state.committed_end = state.end_last;
        }

        return true;
    }

    return scan_expression_outer(tokens, raw, range, kind, state);
}

fn scan_expression_outer(
    tokens: []const Token,
    raw: []const Kind,
    range: Range,
    kind: Kind,
    state: *ExpressionScan,
) bool {
    assert(state.depth == 0);
    assert(range.start < range.end);
    assert(range.end <= raw.len);
    assert(tokens.len == raw.len);

    const position = range.start;

    if (state.expect_operand) {
        if (is_unary_kind(kind)) {
            state.end_last = tokens[position].end();

            return true;
        }

        const is_operand = kind == .identifier or expression.is_literal(kind) or
            kind == .f_string_start;

        if (is_operand) {
            state.end_last = tokens[position].end();
            state.committed_end = state.end_last;
            state.expect_operand = false;
            state.trailing_operator = false;

            return true;
        }

        return false;
    }

    const is_infix = kind == .dot or expression.infix_of(kind) != null or
        (kind == .not_keyword and
            next_non_comment(raw, .{ .end = range.end, .start = position + 1 }) == .in_keyword);
    if (!is_infix) return false;

    state.end_last = tokens[position].end();
    state.expect_operand = true;
    state.trailing_operator = true;

    return true;
}

fn next_non_comment(raw: []const Kind, range: Range) ?Kind {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var position = range.start;

    while (position < range.end) : (position += 1) {
        if (raw[position] != .comment) return raw[position];
    }

    return null;
}

pub fn scan_star_expressions_end(tokens: []const Token, raw: []const Kind, start: u32) u32 {
    assert(start < raw.len);
    assert(tokens.len == raw.len);

    const limit: u32 = @intCast(raw.len);
    var position = start;
    var end_last = tokens[start].end();

    for (0..raw.len + 1) |_| {
        if (position >= limit) break;

        if (raw[position] == .star) {
            position = skip_comments(raw, .{ .end = limit, .start = position + 1 });

            if (position >= limit) break;
        }

        const stopped = scan_expression_stop(tokens, raw, .{ .end = limit, .start = position });

        end_last = stopped.end;
        position = skip_comments(raw, .{ .end = limit, .start = stopped.next });

        if (position >= limit) break;
        if (raw[position] != .comma) break;

        const after_comma = skip_comments(raw, .{ .end = limit, .start = position + 1 });

        if (after_comma >= limit) {
            end_last = tokens[position].end();

            break;
        }

        const next = raw[after_comma];
        const continues = is_comma_hint_operand(next) or next == .star or is_unary_kind(next);

        if (!continues) {
            end_last = tokens[position].end();

            break;
        }

        position = after_comma;
    }

    return end_last;
}

fn skip_comments(raw: []const Kind, range: Range) u32 {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var position = range.start;

    while (position < range.end) : (position += 1) {
        if (raw[position] != .comment) break;
    }

    assert(position >= range.start);
    assert(position <= range.end);

    return position;
}

pub fn assign_equal_hint(
    tokens: []const Token,
    raw: []const Kind,
    range: Range,
) ?Span {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);
    assert(tokens.len == raw.len);

    var segment_start = range.start;
    var depth: u32 = 0;
    var scan = range.start;

    while (scan <= range.end) : (scan += 1) {
        const at_end = scan == range.end;
        const kind = if (at_end) Kind.newline else raw[scan];

        if (!at_end) {
            if (is_opener(kind)) {
                depth += 1;

                continue;
            }

            if (is_closer(kind)) {
                depth -|= 1;

                continue;
            }
        }

        const at_separator = at_end or (depth == 0 and kind == .comma);

        if (at_separator) {
            const segment_range: Range = .{ .end = scan, .start = segment_start };

            if (find_top_equal(raw, segment_range) != null) {
                return segment_equal_hint(tokens, raw, segment_range);
            }

            segment_start = scan + 1;
        }
    }

    return null;
}

fn segment_equal_hint(
    tokens: []const Token,
    raw: []const Kind,
    range: Range,
) ?Span {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);
    assert(tokens.len == raw.len);

    const equal_position = find_top_equal(raw, range) orelse return null;
    const lhs_first = target_first(
        raw,
        .{ .end = equal_position, .start = range.start },
    ) orelse return null;
    const lhs_last = target_last(
        raw,
        .{ .end = equal_position, .start = lhs_first },
    ) orelse return null;
    if (raw[lhs_first] == .star) return null;

    if (!invalid_equal_lhs_allowed(raw, lhs_first)) return null;
    if (has_non_bitwise_or_in(raw, .{ .end = equal_position, .start = lhs_first })) return null;

    const unwrapped = unwrap_extent(raw, .{ .first = lhs_first, .last = lhs_last });

    const rhs_start = target_first(
        raw,
        .{ .end = range.end, .start = equal_position + 1 },
    ) orelse return null;
    const rhs_stop = scan_bitwise_or_stop(tokens, raw, .{
        .limit_offset = null,
        .range = .{ .end = range.end, .start = rhs_start },
    }) orelse return null;
    const after_rhs = skip_comments(raw, .{ .end = range.end, .start = rhs_stop.next });

    if (after_rhs < range.end) {
        const follower = raw[after_rhs];
        if (follower == .equal) return null;
        if (follower == .colon_equal) return null;
    }

    if (lhs_first == lhs_last) {
        if (raw[lhs_first] == .identifier) {
            return .between(.{ .start = tokens[lhs_first].offset, .stop = rhs_stop.end });
        }
    }

    return .between(.{
        .start = tokens[unwrapped.first].offset,
        .stop = tokens[unwrapped.last].end(),
    });
}

fn has_non_bitwise_or_in(raw: []const Kind, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var depth: u32 = 0;

    for (raw[range.start..range.end]) |kind| {
        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth > 0) continue;

        const rejected = switch (kind) {
            .and_keyword,
            .colon_equal,
            .equal_equal,
            .greater,
            .greater_equal,
            .if_keyword,
            .in_keyword,
            .is_keyword,
            .lambda_keyword,
            .less,
            .less_equal,
            .not_equal,
            .not_keyword,
            .or_keyword,
            .yield_keyword,
            => true,
            else => false,
        };
        if (rejected) return true;
    }

    return false;
}

fn scan_bitwise_or_stop(
    tokens: []const Token,
    raw: []const Kind,
    scanned: struct { limit_offset: ?u32, range: Range },
) ?ExpressionStop {
    const range = scanned.range;

    assert(tokens.len == raw.len);
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var state: BitwiseOrState = .{};
    var best: ?ExpressionStop = null;
    var position = range.start;

    while (position < range.end) : (position += 1) {
        if (scanned.limit_offset) |stop| {
            if (tokens[position].offset >= stop) break;
        }

        const kind = raw[position];
        if (kind == .comment) continue;

        if (state.fstr_depth > 0) {
            if (state.step_fstr(kind, tokens[position])) {
                best = .{ .end = state.end_offset, .next = position + 1 };
            }

            continue;
        }

        if (is_opener(kind)) {
            state.depth += 1;
            state.expect_operand = false;
            state.valid = false;

            continue;
        }

        if (is_closer(kind)) {
            if (state.depth == 0) break;

            state.depth -= 1;

            if (state.depth == 0) {
                state.end_offset = tokens[position].end();
                state.expect_operand = false;
                state.valid = true;
                best = .{ .end = state.end_offset, .next = position + 1 };
            }

            continue;
        }

        if (state.depth > 0) continue;

        const kept = if (state.expect_operand)
            state.step_operand(kind, tokens[position])
        else
            state.step_operator(kind, tokens[position]);
        if (!kept) break;
        if (state.valid) best = .{ .end = state.end_offset, .next = position + 1 };
    }

    if (state.valid) return .{ .end = state.end_offset, .next = position };
    return best;
}

fn is_bitwise_or_unary(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .await_keyword, .minus, .plus, .tilde => true,
        else => false,
    };
}

fn find_top_equal(raw: []const Kind, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var depth: u32 = 0;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = raw[scan];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth == 0) {
            if (kind == .equal) return scan;
        }
    }

    return null;
}

pub fn comp_for_has_in(raw: []const Kind, for_position: u32, closer: Kind) bool {
    assert(for_position < raw.len);
    assert(closer.is_token());

    var position = for_position;

    if (raw[position] == .async_keyword) {
        position = skip_comments(raw, .{ .end = @intCast(raw.len), .start = position + 1 });
    }

    if (position < raw.len) {
        if (raw[position] == .for_keyword) position += 1;
    }

    var depth: u32 = 0;

    while (position < raw.len) : (position += 1) {
        const kind = raw[position];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            if (depth == 0) return false;

            depth -= 1;

            continue;
        }

        if (depth > 0) continue;
        if (kind == .in_keyword) return true;

        switch (kind) {
            .dedent, .for_keyword, .if_keyword, .newline, .semicolon => return false,
            else => if (kind == closer) return false,
        }
    }

    return false;
}

pub fn comp_target_star_313(
    tokens: []const Token,
    raw: []const Kind,
    range: Range,
) ?Span {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);
    assert(tokens.len == raw.len);

    const first = target_first(raw, range) orelse return null;
    if (raw[first] == .star) return null;

    var saw_invalid = false;
    var depth: u32 = 0;
    var segment_start = range.start;
    var scan = range.start;

    while (scan <= range.end) : (scan += 1) {
        const at_end = scan == range.end;

        if (!at_end) {
            const kind = raw[scan];

            if (is_opener(kind)) {
                depth += 1;

                continue;
            }

            if (is_closer(kind)) {
                depth -|= 1;

                continue;
            }

            if (depth != 0) continue;
            if (kind != .comma) continue;
        }

        const segment_first = target_first(raw, .{ .end = scan, .start = segment_start });

        segment_start = scan + 1;

        const index_first = segment_first orelse continue;

        if (raw[index_first] == .star) {
            if (saw_invalid) return tokens[index_first].span();

            continue;
        }

        const bad = invalid_target_in_tokens(
            tokens,
            raw,
            .{ .end = scan, .start = index_first },
            true,
        );
        if (bad != null) saw_invalid = true;
    }

    return null;
}

pub fn character_offset_last(source: []const u8, span: Span) u32 {
    assert(span.length > 0);
    assert(span.end() <= source.len);

    var position = span.end() - 1;

    while (position > span.offset) : (position -= 1) {
        if ((source[position] & 0xC0) != 0x80) break;
    }

    assert(position >= span.offset);
    assert(position < span.end());

    return position;
}

pub fn keyword_span_before_for(tokens: []const Token, raw: []const Kind, start: u32) ?Span {
    assert(tokens.len == raw.len);
    assert(start <= tokens.len);

    var position = start;

    while (position > 0) {
        position -= 1;

        if (raw[position] == .equal) {
            if (position > 0) {
                if (raw[position - 1] == .identifier) {
                    return .between(.{
                        .start = tokens[position - 1].offset,
                        .stop = tokens[position].end(),
                    });
                }
            }
        }

        if (raw[position] == .paren_open) break;
        if (raw[position] == .comma) break;
    }

    return null;
}

pub fn matching_closer_span(
    tokens: []const Token,
    raw: []const Kind,
    start: u32,
    closer: Kind,
) ?Span {
    assert(tokens.len == raw.len);
    assert(start <= tokens.len);
    assert(closer.is_token());

    var depth: u32 = 0;
    var position = start;

    while (position < tokens.len) : (position += 1) {
        const kind = raw[position];

        if (is_opener(kind)) {
            depth += 1;
        } else if (is_closer(kind)) {
            if (depth == 0) {
                if (kind == closer) {
                    return .{ .offset = tokens[position].offset, .length = 0 };
                }

                return null;
            }

            depth -= 1;
        } else {}
    }

    return null;
}

pub fn token_on_line_span(
    tokens: []const Token,
    raw: []const Kind,
    start: u32,
    target: Kind,
) ?Span {
    assert(tokens.len == raw.len);
    assert(start <= tokens.len);
    assert(target.is_token());

    var position = start;

    while (position < tokens.len) : (position += 1) {
        const kind = raw[position];
        if (kind == target) return .{ .offset = tokens[position].offset, .length = 0 };
        if (kind == .newline) return null;
    }

    return null;
}

pub fn emitted_end_last(tokens: []const Token, raw: []const Kind, before: u32) ?u32 {
    assert(tokens.len == raw.len);
    assert(before <= tokens.len);

    var position = before;

    while (position > 0) {
        position -= 1;

        if (!is_layout(raw[position])) return tokens[position].end();
    }

    return null;
}

pub fn token_end_previous(tokens: []const Token, raw: []const Kind, before: u32) u32 {
    assert(tokens.len == raw.len);
    assert(before <= tokens.len);

    var position = before;

    while (position > 0) {
        position -= 1;

        if (!is_layout(raw[position])) return tokens[position].end();
    }

    return tokens[before].offset;
}

pub fn is_soft_keyword_for_version(version: PythonVersion, text: []const u8) bool {
    assert(text.len > 0);

    if (std.mem.eql(u8, text, "match")) return true;
    if (std.mem.eql(u8, text, "case")) return true;
    if (std.mem.eql(u8, text, "_")) return true;

    if (version.at_least(.py312)) {
        if (std.mem.eql(u8, text, "type")) return true;
    }

    if (version.at_least(.py315)) {
        if (std.mem.eql(u8, text, "lazy")) return true;
    }

    return false;
}

pub fn target_prefix_before_offset(
    tokens: []const Token,
    raw: []const Kind,
    range: Range,
    limit: u32,
) u32 {
    assert(tokens.len == raw.len);
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    var depth: u32 = 0;
    var comma_last = range.start;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        if (tokens[scan].offset >= limit) break;

        const kind = raw[scan];

        if (is_opener(kind)) {
            depth += 1;
        } else if (is_closer(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind == .comma) comma_last = scan;
        } else {}
    }

    assert(comma_last >= range.start);
    assert(comma_last <= range.end);

    return comma_last;
}

pub fn has_outer_comma_before_close(raw: []const Kind, start: u32, closer: Kind) bool {
    assert(start <= raw.len);
    assert(closer.is_token());

    var depth: u32 = 0;
    var position = start;

    while (position < raw.len) : (position += 1) {
        const kind = raw[position];

        if (is_opener(kind)) {
            depth += 1;
        } else if (is_closer(kind)) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (kind == .comma) return true;

            const stop = kind == .dedent or kind == .newline or kind == .semicolon;
            if (stop) return false;
        } else {}
    }

    return false;
}

pub fn find_in_after(raw: []const Kind, start: u32) ?u32 {
    assert(start < raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    var depth: u32 = 0;
    var position = start + 1;

    while (position < raw.len) : (position += 1) {
        const kind = raw[position];

        if (is_opener(kind)) {
            depth += 1;
        } else if (is_closer(kind)) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            if (kind == .in_keyword) return position;
            if (kind == .colon) return null;
            if (kind == .newline) return null;
        } else {}
    }

    return null;
}

pub fn line_start_last(source: []const u8, span: Span) u32 {
    assert(span.end() <= source.len);
    assert(source.len <= std.math.maxInt(u32));

    const slice = source[span.offset..span.end()];
    const newline = std.mem.findScalarLast(u8, slice, '\n') orelse return span.offset;
    var offset = span.offset + @as(u32, @intCast(newline)) + 1;

    while (offset < span.end()) : (offset += 1) {
        const byte = source[offset];
        const space = byte == ' ' or byte == '\t';
        if (!space) break;
    }

    assert(offset >= span.offset);
    assert(offset <= span.end());

    return offset;
}

pub fn field_has_closer(raw: []const Kind, start: u32) bool {
    assert(start <= raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    if (start >= raw.len) return false;
    if (raw[start] == .brace_close) return true;
    if (raw[start] != .colon) return false;

    var depth: u32 = 0;
    var position = start + 1;

    while (position < raw.len) : (position += 1) {
        switch (raw[position]) {
            .brace_open => depth += 1,
            .brace_close => {
                if (depth == 0) return true;

                depth -= 1;
            },
            .f_string_end, .newline => if (depth == 0) return false,
            else => {},
        }
    }

    return false;
}

pub fn is_legacy_name(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(position < raw.len);

    if (raw[position] != .identifier) return false;

    const text = tokens[position].text(source);
    return std.mem.eql(u8, text, "print") or std.mem.eql(u8, text, "exec");
}

pub fn legacy_chain_scan(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    name_position: u32,
    kind: Kind,
) ?LegacyChainHit {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(name_position < raw.len);
    assert(kind.is_token());

    const limit: u32 = @intCast(raw.len);
    var current = name_position;
    var legacy_position: ?u32 = null;
    var legacy_end: u32 = 0;

    for (0..raw.len + 1) |_| {
        if (raw[current] != .identifier) break;

        const next = skip_comments(raw, .{ .end = limit, .start = current + 1 });
        if (next >= limit) break;

        const kind_next = raw[next];
        if (kind_next == .paren_open) break;

        const is_legacy = is_legacy_name(source, tokens, raw, current);

        if (is_comma_hint_operand(kind_next)) {
            if (is_legacy) {
                legacy_position = current;
                legacy_end = 0;
            }

            current = next;

            continue;
        }

        if (is_legacy) {
            if (legacy_sign_end(tokens, raw, current, kind_next)) |end_found| {
                legacy_position = current;
                legacy_end = end_found;
            }
        }

        break;
    }

    return legacy_chain_finish(
        tokens,
        raw,
        legacy_position,
        .{ .current = current, .legacy_end = legacy_end },
        kind,
    );
}

fn legacy_sign_end(
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    kind_next: Kind,
) ?u32 {
    assert(tokens.len == raw.len);
    assert(position < raw.len);
    assert(kind_next.is_token());

    const sign_op = kind_next == .minus or kind_next == .plus or kind_next == .star;
    if (!sign_op) return null;

    const limit: u32 = @intCast(raw.len);
    const stopped = scan_disjunction_next(tokens, raw, position) orelse return null;
    const after = skip_comments(raw, .{ .end = limit, .start = stopped.next });
    if (after >= limit) return null;
    if (!is_comma_hint_operand(raw[after])) return null;
    return stopped.end;
}

fn legacy_chain_finish(
    tokens: []const Token,
    raw: []const Kind,
    legacy_position: ?u32,
    options: struct { current: u32, legacy_end: u32 },
    kind: Kind,
) ?LegacyChainHit {
    assert(tokens.len == raw.len);
    assert(options.current <= raw.len);
    if (legacy_position) |position_check| assert(position_check < raw.len);
    if (options.legacy_end > 0) assert(legacy_position != null);
    assert(kind.is_token());

    const limit: u32 = @intCast(raw.len);

    if (scan_if_hint_at(tokens, raw, options.current)) |span| {
        return .{ .emit_end = span.end(), .kind = .if_keyword, .span = span };
    }

    if (unclosed_opener_at(tokens, raw, options.current)) |open_position| {
        const token = tokens[open_position];
        return .{
            .emit_end = token.end(),
            .kind = raw[open_position],
            .span = .{ .offset = token.offset, .length = 0 },
        };
    }

    const print_position = legacy_position orelse return null;
    const after_print = skip_comments(raw, .{ .end = limit, .start = print_position + 1 });
    const end = if (options.legacy_end > 0)
        options.legacy_end
    else
        scan_star_expressions_end(tokens, raw, after_print);

    return .{
        .emit_end = end,
        .kind = kind,
        .span = .between(.{ .start = tokens[print_position].offset, .stop = end }),
    };
}

fn scan_disjunction_next(tokens: []const Token, raw: []const Kind, start: u32) ?DisjunctionStop {
    assert(tokens.len == raw.len);
    assert(start <= raw.len);

    const limit: u32 = @intCast(raw.len);
    var depth: u32 = 0;
    var expect_operand = true;
    var valid = false;
    var end_offset: u32 = 0;
    var position = start;

    while (position < limit) : (position += 1) {
        const kind = raw[position];
        if (kind == .comment) continue;

        if (is_opener(kind)) {
            depth += 1;
            expect_operand = false;
            valid = false;

            continue;
        }

        if (is_closer(kind)) {
            if (depth == 0) break;

            depth -= 1;

            if (depth == 0) {
                end_offset = tokens[position].end();
                expect_operand = false;
                valid = true;
            }

            continue;
        }

        if (depth > 0) continue;

        if (expect_operand) {
            const unary_ok = is_unary_kind(kind) and kind != .lambda_keyword;
            if (unary_ok) continue;

            const atom = kind == .identifier or expression.is_literal(kind) or
                kind == .f_string_start;
            if (!atom) break;

            end_offset = tokens[position].end();
            expect_operand = false;
            valid = true;
        } else {
            const position_next = advance_disjunction_op(raw, .{
                .limit = limit,
                .position = position,
            }) orelse break;

            position = position_next;
            expect_operand = true;
            valid = false;
        }
    }

    if (!valid) return null;
    return .{ .end = end_offset, .next = position };
}

fn advance_disjunction_op(raw: []const Kind, bounds: struct { limit: u32, position: u32 }) ?u32 {
    assert(bounds.position < bounds.limit);
    assert(bounds.limit <= raw.len);

    const kind = raw[bounds.position];
    const is_op = kind == .dot or expression.infix_of(kind) != null;
    if (is_op) return bounds.position;

    if (kind == .is_keyword) {
        const next = skip_comments(raw, .{ .end = bounds.limit, .start = bounds.position + 1 });

        if (next < bounds.limit) {
            if (raw[next] == .not_keyword) return next;
        }

        return bounds.position;
    }

    if (kind == .not_keyword) {
        const next = skip_comments(raw, .{ .end = bounds.limit, .start = bounds.position + 1 });

        if (next < bounds.limit) {
            if (raw[next] == .in_keyword) return next;
        }
    }

    return null;
}

fn scan_if_hint_at(tokens: []const Token, raw: []const Kind, start: u32) ?Span {
    assert(tokens.len == raw.len);
    assert(start <= raw.len);

    const limit: u32 = @intCast(raw.len);
    if (start >= limit) return null;

    const lhs = scan_disjunction_next(tokens, raw, start) orelse return null;
    const if_position = skip_comments(raw, .{ .end = limit, .start = lhs.next });
    if (if_position >= limit) return null;
    if (raw[if_position] != .if_keyword) return null;

    const cond_start = skip_comments(raw, .{ .end = limit, .start = if_position + 1 });
    if (cond_start >= limit) return null;

    const cond = scan_disjunction_next(tokens, raw, cond_start) orelse return null;
    const after = skip_comments(raw, .{ .end = limit, .start = cond.next });

    if (after < limit) {
        if (raw[after] == .else_keyword) return null;
        if (raw[after] == .colon) return null;
    }

    return .between(.{ .start = tokens[start].offset, .stop = cond.end });
}

fn unclosed_opener_at(tokens: []const Token, raw: []const Kind, position: u32) ?u32 {
    assert(tokens.len == raw.len);
    assert(position <= raw.len);

    const limit: u32 = @intCast(raw.len);
    if (position >= limit) return null;

    const open_position = if (is_opener(raw[position]))
        position
    else blk: {
        if (raw[position] == .f_string_start) return null;

        const next = skip_comments(raw, .{ .end = limit, .start = position + 1 });
        if (next >= limit) return null;
        if (!is_opener(raw[next])) return null;
        break :blk next;
    };

    const closer = expression.closer_of(raw[open_position]);
    const matched = matching_closer_span(tokens, raw, open_position + 1, closer);
    if (matched != null) return null;
    return open_position;
}

pub fn is_stray_case_header(
    raw: []const Kind,
    bounds: struct { colon_position: u32, start: u32 },
) bool {
    assert(bounds.start <= bounds.colon_position);
    assert(bounds.colon_position <= raw.len);

    var depth: u32 = 0;
    var scan = bounds.start;

    while (scan < bounds.colon_position) : (scan += 1) {
        const kind = raw[scan];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth > 0) continue;
        if (kind == .if_keyword) return true;

        switch (kind) {
            .as_keyword,
            .bar,
            .comma,
            .comment,
            .dot,
            .false_keyword,
            .f_string_end,
            .f_string_middle,
            .f_string_start,
            .identifier,
            .minus,
            .none_keyword,
            .plus,
            .star,
            .true_keyword,
            => {},
            else => {
                if (!expression.is_literal(kind)) return false;
            },
        }
    }

    return true;
}

pub fn with_is_parenthesized(raw: []const Kind, start: u32) bool {
    assert(start < raw.len);
    assert(raw[start] == .paren_open);

    const limit: u32 = @intCast(raw.len);
    var position = start;
    var depth: u32 = 0;
    var signature = false;
    var previous: Kind = .paren_open;

    while (position < limit) : (position += 1) {
        const kind = raw[position];

        switch (kind) {
            .newline, .dedent => return false,
            .comment => continue,
            else => {},
        }

        if (depth == 1) {
            const leading = previous == .paren_open or previous == .comma;
            const unpacked = kind == .star or kind == .star_star or kind == .yield_keyword;
            const expressed = kind == .colon_equal or kind == .for_keyword;
            const empty = kind == .paren_close and previous == .paren_open;

            if (kind == .lambda_keyword) signature = true;
            if (kind == .colon) signature = false;

            const unpacked_early = leading and unpacked and !signature;

            if (expressed) return false;
            if (empty) return false;
            if (unpacked_early) return false;
            if (kind == .as_keyword) return true;

            previous = kind;
        }

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            if (depth == 1) previous = kind;
            if (depth > 0) continue;

            const next = skip_comments(raw, .{ .end = limit, .start = position + 1 });
            return next < limit and raw[next] == .colon;
        }
    }

    return false;
}

pub fn line_end(raw: []const Kind, start: u32) u32 {
    assert(start <= raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(raw.len);
    var position = start;
    var depth: u32 = 0;

    while (position < limit) : (position += 1) {
        const kind = raw[position];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        switch (kind) {
            .dedent, .newline => return position,
            .semicolon => if (depth == 0) return position,
            else => {},
        }
    }

    assert(position == limit);

    return position;
}

pub fn header_colon(raw: []const Kind, start: u32) ?u32 {
    assert(start <= raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(raw.len);
    var position = start;
    var depth: u32 = 0;
    var lambdas: u32 = 0;

    while (position < limit) : (position += 1) {
        const kind = raw[position];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        switch (kind) {
            .lambda_keyword => if (depth == 0) {
                lambdas += 1;
            },
            .colon => if (depth == 0) {
                if (lambdas == 0) return position;

                lambdas -= 1;
            },
            .dedent, .newline => return null,
            else => {},
        }
    }

    return null;
}

pub fn shape(raw: []const Kind, bounds: struct { end: u32, start: u32 }) Shape {
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= raw.len);

    var position = bounds.start;
    var depth: u32 = 0;
    var lambdas: u32 = 0;
    var found: Shape = .{ .annotation = null, .assign = null, .augmented = null };

    while (position < bounds.end) : (position += 1) {
        const kind = raw[position];

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth > 0) continue;

        switch (kind) {
            .lambda_keyword => lambdas += 1,
            .colon => {
                if (lambdas > 0) {
                    lambdas -= 1;
                } else {
                    if (found.annotation == null) found.annotation = position;
                }
            },
            .equal => {
                if (lambdas == 0) {
                    if (found.assign == null) found.assign = position;
                }
            },
            else => {
                const augmented = lambdas == 0 and is_augmented(kind);

                if (augmented) {
                    if (found.augmented == null) found.augmented = position;
                }
            },
        }
    }

    assert(position <= bounds.end);

    return found;
}

pub fn field_debugged(raw: []const Kind, open: u32) bool {
    assert(open < raw.len);
    assert(raw[open] == .brace_open);

    const limit: u32 = @intCast(raw.len);
    var depth: u32 = 0;
    var formats: u32 = 0;
    var position = open + 1;

    while (position < limit) : (position += 1) {
        const kind = raw[position];

        if (kind == .f_string_start) {
            formats += 1;

            continue;
        }

        if (kind == .f_string_end) {
            if (formats == 0) return false;

            formats -= 1;

            continue;
        }

        if (formats > 0) continue;

        if (depth == 0) {
            switch (kind) {
                .equal => return true,
                .bang, .brace_close, .colon => return false,
                else => {},
            }
        }

        if (is_opener(kind)) depth += 1;
        if (is_closer(kind)) depth -|= 1;
    }

    return false;
}

pub fn field_opens(raw: []const Kind, start: u32) bool {
    assert(start < raw.len);
    assert(raw[start] == .brace_open);

    var position = start;

    for (0..position) |_| {
        position -= 1;

        switch (raw[position]) {
            .comment => {},
            .brace_close, .colon, .f_string_middle, .f_string_start => return true,
            else => return false,
        }
    }

    return false;
}

pub fn run_has_format(raw: []const Kind, start: u32) bool {
    assert(start <= raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(raw.len);
    var position = start;

    while (position < limit) {
        const kind = raw[position];
        if (kind == .f_string_start) return true;
        if (!expression.is_string(kind)) return false;

        position = skip_comments(raw, .{ .end = limit, .start = position + 1 });
    }

    return false;
}

pub fn literal_continues(raw: []const Kind, start: u32) bool {
    assert(start <= raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(raw.len);
    var position = start;
    var crossed = false;

    while (position < limit) {
        const kind = raw[position];

        switch (kind) {
            .f_string_end, .f_string_start => {
                crossed = true;
                position = skip_comments(raw, .{ .end = limit, .start = position + 1 });
            },
            .brace_open => return crossed and field_debugged(raw, position),
            else => return expression.is_contributor(kind),
        }
    }

    return false;
}

pub fn token_diagnostic_span(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    version: PythonVersion,
    barry_as_flufl: bool,
    position: u32,
) Span {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(position < tokens.len);

    const token = tokens[position];

    if (version == .py38) {
        if (!barry_as_flufl) {
            if (raw[position] == .not_equal) {
                const text = token.text(source);
                const diamond = text.len == 2 and text[0] == '<';
                if (diamond) return .{ .offset = token.offset + 1, .length = 0 };
            }
        }
    }

    if (raw[position] == .newline) {
        if (position > 0) {
            if (raw[position - 1] == .comment) {
                const comment = tokens[position - 1];

                if (comment.end() == token.offset) {
                    const stop = if (version.at_least(.py312))
                        token.end()
                    else
                        comment.end();

                    return .between(.{ .start = comment.offset, .stop = stop });
                }
            }
        }
    }

    return token.span();
}

pub fn eof_comment_span(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    kind: Diagnostic.Kind,
) ?Span {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(position <= tokens.len);

    if (kind == .expected_block) return null;

    var limit: u32 = position;

    while (limit > 0) {
        const previous = limit - 1;
        const eof_dedent = raw[previous] == .dedent and tokens[previous].offset == source.len;
        if (!eof_dedent) break;

        limit = previous;
    }

    if (limit == 0) return null;

    const comment_index = limit - 1;
    if (raw[comment_index] != .comment) return null;

    const comment = tokens[comment_index];
    if (comment.end() != source.len) return null;
    if (eof_comment_open_brackets(raw[0..comment_index])) return null;
    if (!eof_comment_line_has_code(raw[0..comment_index])) return null;
    return comment.span();
}

fn eof_comment_open_brackets(prefix: []const Kind) bool {
    assert(prefix.len <= std.math.maxInt(u32));

    var depth: u32 = 0;

    for (prefix) |token_kind| {
        switch (token_kind) {
            .brace_open, .bracket_open, .paren_open => depth +|= 1,
            .brace_close, .bracket_close, .paren_close => depth -|= 1,
            else => {},
        }
    }

    return depth > 0;
}

fn eof_comment_line_has_code(prefix: []const Kind) bool {
    assert(prefix.len <= std.math.maxInt(u32));

    var index = prefix.len;

    while (index > 0) {
        index -= 1;

        switch (prefix[index]) {
            .comment => continue,
            .dedent, .indent, .newline => return false,
            else => return true,
        }
    }

    return false;
}

pub fn annotation_target(raw: []const Kind, range: Range, version: PythonVersion) bool {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);

    if (!single_target(raw, range)) return false;
    if (version == .py38) return true;

    const first = target_first(raw, range) orelse return false;
    const last = target_last(raw, .{ .end = range.end, .start = first }) orelse return false;
    if (raw[first] != .paren_open) return true;

    const closer = closer_of(raw, first) orelse return false;
    if (closer == last) return true;

    assert(closer < last);

    const start = target_first(raw, .{ .end = closer, .start = first + 1 }) orelse return true;
    const inner = target_strip(raw, .{ .end = closer, .start = start }) orelse return true;
    return !target_shaped(raw, inner);
}

pub fn comma_span_first(tokens: []const Token, raw: []const Kind, range: Range) ?Span {
    assert(tokens.len == raw.len);
    assert(range.start <= range.end);
    assert(range.end < raw.len);

    const first = target_first(raw, range) orelse return null;
    const last = target_last(raw, .{ .end = range.end, .start = first }) orelse return null;
    return .between(.{
        .start = tokens[first].offset,
        .stop = tokens[last].end(),
    });
}

pub fn block_follows_colon(raw: []const Kind, colon_position: u32) bool {
    assert(colon_position < raw.len);
    assert(raw[colon_position] == .colon);

    const limit: u32 = @intCast(raw.len);
    const after_colon = skip_comments(raw, .{ .end = limit, .start = colon_position + 1 });
    if (after_colon >= limit) return false;

    const next = raw[after_colon];

    if (next == .newline) {
        const after_line = skip_comments(raw, .{ .end = limit, .start = after_colon + 1 });
        return after_line < limit and raw[after_line] == .indent;
    }

    return next != .dedent;
}

pub fn formatted_backtrack_position(
    frames: []const expression.Frame,
    version: PythonVersion,
    token_count: u32,
) ?u32 {
    assert(frames.len <= expression.depth_max);
    assert(token_count < std.math.maxInt(u32));

    if (!version.at_least(.py312)) return null;

    var index: u32 = @intCast(frames.len);

    while (index > 0) {
        index -= 1;

        if (frames[index].variant == .formatted) {
            if (index + 1 >= frames.len) return null;

            const child = frames[index + 1];
            const backtrackable = child.variant == .binary or child.variant == .paren;

            if (backtrackable) {
                if (child.operator_position < token_count) return child.operator_position;
            }

            return null;
        }

        if (frames[index].variant == .joined) return null;
    }

    return null;
}

pub fn colon_owner(frames: []const expression.Frame, group: u32) ?u32 {
    assert(group < frames.len);
    assert(frames[group].is_group());

    var held = group;

    for (0..expression.depth_max) |_| {
        const frame = frames[held];

        switch (frame.variant) {
            .brace, .subscript => return held,
            .lambda => if (frame.stage != 1) return held,
            else => return null,
        }

        var below = held;

        while (below > 0) {
            below -= 1;

            if (frames[below].is_group()) break;
        }

        if (below == held) return null;
        if (!frames[below].is_group()) return null;

        held = below;
    }

    return null;
}

pub fn comprehension_if_owner(
    frames: []const expression.Frame,
    group: u32,
    version: PythonVersion,
) ?u32 {
    assert(group < frames.len);
    assert(frames[group].is_group());

    const first = frames[group];
    if (first.comprehension) return if (first.stage >= 2) group else null;
    if (version != .py38) return null;

    var held = group;

    for (0..expression.depth_max) |_| {
        const frame = frames[held];

        if (frame.comprehension) return if (frame.stage >= 2) held else null;
        if (frame.variant != .lambda) return null;
        if (frame.stage != 1) return null;
        if (held == 0) return null;

        held -= 1;
    }

    return null;
}

pub fn can_legacy_expression(
    frames: []const expression.Frame,
    group: u32,
    allow_bin_op: bool,
) bool {
    assert(group < frames.len);
    assert(frames.len <= expression.depth_max);

    for (frames[group + 1 ..]) |frame| {
        const ok = switch (frame.variant) {
            .keyword => true,
            .binary => frame.kind == .named_expr or (allow_bin_op and frame.kind == .bin_op),
            .conditional => frame.stage == 1,
            else => false,
        };
        if (!ok) return false;
    }

    return true;
}

pub fn group_allows_comma_hint(frame: *const expression.Frame, version: PythonVersion) bool {
    assert(frame.is_group());
    assert(frame.kind.is_node());

    if (frame.comprehension) {
        const comp_target_ok = frame.stage == 1 and !version.at_least(.py313);
        if (!comp_target_ok) return false;
    }

    const eligible = frame.is_bracketed() or
        (frame.variant == .formatted and frame.stage == 0);
    if (!eligible) return false;

    const starred_dictionary = frame.variant == .brace and frame.keyed and frame.starred;

    if (starred_dictionary) {
        if (!version.at_least(.py315)) return false;
        if (frame.elements > 0) return false;
    }

    return true;
}

pub fn comprehension_misplaced(frame: *const expression.Frame, version: PythonVersion) bool {
    assert(frame.is_group());
    assert(frame.kind.is_node());

    const disallowed_star = frame.variant == .formatted or
        (frame.variant == .call and frame.unpacked);
    const disallowed_walrus = frame.variant == .call and frame.walrus and
        !version.at_least(.py39);
    const disallowed_keyword = frame.variant == .call and frame.element_kw;
    const leading = !frame.comprehension and
        ((frame.starred and disallowed_star) or disallowed_walrus or disallowed_keyword);

    return frame.elements > 0 or leading or frame.variant == .subscript;
}

pub fn starrable(
    frames: []const expression.Frame,
    options: struct { group: u32, value_count: u32 },
) bool {
    assert(options.group < frames.len);
    assert(frames[options.group].is_group());

    const frame = frames[options.group];
    const base = if (frame.variant == .formatted) frame.values else frame.element_values;
    const targeted = frame.comprehension and frame.stage == 1;
    const leading = options.value_count == base or targeted;
    const untargeted = frame.comprehension and !targeted;

    if (options.group + 1 != frames.len) return false;
    if (!leading) return false;
    if (untargeted) return false;

    return switch (frame.variant) {
        .top => frame.tuple or frame.unpacks,
        .brace => (!frame.keyed and !frame.dictionary) or targeted,
        .bracket, .call, .formatted, .legacy, .paren => true,
        .subscript => !frame.slice,
        .yield => frame.kind != .yield_from,
        else => false,
    };
}

pub fn prefix_allowed(
    frames: []const expression.Frame,
    kind: Kind,
    version: PythonVersion,
) bool {
    assert(kind.is_token());
    assert(frames.len > 0);

    const top = frames[frames.len - 1];
    const lambda = kind == .lambda_keyword;
    const loose = lambda or kind == .not_keyword;
    if (narrowed(frames, version)) return !loose;

    return switch (top.variant) {
        .unary => switch (top.kind) {
            .await => false,
            .unary_op => if (top.power == expression.power_not) !lambda else !loose,
            else => true,
        },
        .binary => switch (top.kind) {
            .error_node => top.token == .equal and top.plain,
            .named_expr => true,
            .bool_op => !lambda,
            else => !loose,
        },
        .conditional => !lambda or top.stage == 1,
        else => !lambda or !comprehension_blocks_lambda(&top, version),
    };
}

pub fn narrowed(frames: []const expression.Frame, version: PythonVersion) bool {
    assert(frames.len <= expression.depth_max);

    if (frames.len == 0) return false;

    const top = frames[frames.len - 1];
    if (is_loose_brace(&top)) return top.elements > 0;
    if (top.variant != .unary) return false;
    if (top.kind != .starred) return false;

    const frame = &frames[innermost_group_in(frames)];
    if (frame.variant == .call) return false;
    if (frame.variant == .subscript) return false;

    if (is_loose_paren(frame)) {
        if (version.at_least(.py39)) return false;
    }

    return true;
}

pub fn defer_loose(frames: []const expression.Frame, version: PythonVersion) ?u32 {
    assert(frames.len <= expression.depth_max);

    if (frames.len == 0) return null;

    const top_index: u32 = @intCast(frames.len - 1);
    const top = &frames[top_index];

    if (is_loose_brace(top)) {
        if (top.elements == 0) {
            assert(top_index < frames.len);

            return top_index;
        }
    }

    if (top.variant != .unary) return null;
    if (top.kind != .starred) return null;

    const group = innermost_group_in(frames);
    const frame = &frames[group];

    if (is_loose_paren(frame)) {
        if (version.at_least(.py39)) {
            assert(group < frames.len);

            return group;
        }
    }

    return null;
}

fn comprehension_blocks_lambda(frame: *const expression.Frame, version: PythonVersion) bool {
    assert(frame.kind.is_node());

    if (!frame.comprehension) return false;
    if (frame.stage < 2) return false;
    if (frame.stage == 2) return true;
    return version.at_least(.py39);
}

fn innermost_group_in(frames: []const expression.Frame) u32 {
    assert(frames.len > 0);
    assert(frames.len <= expression.depth_max);

    var index: u32 = @intCast(frames.len);

    while (index > 0) {
        index -= 1;

        if (frames[index].is_group()) return index;
    }

    unreachable;
}

fn is_loose_brace(frame: *const expression.Frame) bool {
    assert(frame.kind.is_node());

    if (frame.variant != .brace) return false;
    if (!frame.keyed) return false;
    if (!frame.starred) return false;
    return !frame.comprehension;
}

fn is_loose_paren(frame: *const expression.Frame) bool {
    assert(frame.kind.is_node());

    if (frame.variant != .paren) return false;
    if (frame.elements != 0) return false;
    return !frame.comprehension;
}

pub fn walrus_context_allows_lambda(frame: *const expression.Frame, version: PythonVersion) bool {
    assert(frame.is_group());
    assert(@backingInt(version) >= @backingInt(PythonVersion.py38));

    return switch (frame.variant) {
        .top => frame.named or
            (frame.assert_expression and version.at_least(.py315)) or
            (frame.unpacked and version.at_least(.py39)),
        .brace => !frame.comprehension and !frame.keyed and version.at_least(.py39),
        .bracket, .paren => !frame.comprehension,
        .call => !frame.comprehension and !version.at_least(.py310),
        .subscript => !frame.slice and version.at_least(.py310),
        else => false,
    };
}

pub fn unclosed_above(frames: []const expression.Frame, base: u32) bool {
    assert(base <= frames.len);
    assert(frames.len <= expression.depth_max);

    for (frames[base..]) |*frame| {
        if (frame.is_bracketed()) return true;
        if (frame.variant == .formatted) return true;
    }

    return false;
}

pub fn unclosed_pattern_above(frames: []const expression.Frame, base: u32) bool {
    assert(base <= frames.len);
    assert(frames.len <= expression.depth_max);

    for (frames[base..]) |*frame| {
        if (frame.is_pattern()) return true;
    }

    return false;
}

pub fn is_except_target_continuation(kind_option: ?Kind) bool {
    const kind = kind_option orelse return false;

    assert(kind.is_token());

    if (expression.infix_of(kind) != null) return true;

    return switch (kind) {
        .bracket_open, .dot, .if_keyword, .is_keyword, .not_keyword, .paren_open => true,
        else => false,
    };
}

pub fn is_juxta_tail_start(kind: Kind) bool {
    assert(kind.is_token());

    if (is_comma_hint_operand(kind)) return true;
    if (is_unary_kind(kind)) return true;
    return kind == .star or kind == .f_string_start;
}

pub fn is_offset_in_fstring(
    tokens: []const Token,
    raw: []const Kind,
    bounds: struct { end: u32, offset: u32, start: u32 },
) bool {
    assert(tokens.len == raw.len);
    assert(bounds.start <= bounds.end);
    assert(bounds.end <= raw.len);

    var depth: u32 = 0;
    var fstr_start: u32 = 0;

    for (bounds.start..bounds.end) |index| {
        const kind = raw[index];
        const token = tokens[index];

        if (kind == .f_string_start) {
            if (depth == 0) fstr_start = token.offset;

            depth += 1;
        } else if (kind == .f_string_end) {
            if (depth == 0) continue;

            depth -= 1;

            if (depth == 0) {
                const inside = bounds.offset >= fstr_start and bounds.offset < token.end();
                if (inside) return true;
            }
        } else {}
    }

    return depth > 0 and bounds.offset >= fstr_start;
}

pub fn mapping_rest_followed_by_items(raw: []const Kind, start: u32) bool {
    assert(start <= raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(raw.len);
    var position = start;
    var items: u32 = 0;

    for (0..raw.len + 1) |_| {
        position = skip_comments(raw, .{ .end = limit, .start = position });
        if (position >= limit) return false;
        if (raw[position] == .brace_close) return items > 0;

        const after_key = mapping_key_scan(raw, .{
            .limit = limit,
            .start = position,
        }) orelse return false;

        const colon_position = skip_comments(raw, .{ .end = limit, .start = after_key });
        if (colon_position >= limit) return false;
        if (raw[colon_position] != .colon) return false;

        const after_value = mapping_pattern_scan(raw, .{
            .limit = limit,
            .start = colon_position + 1,
        }) orelse return false;

        items += 1;
        position = after_value;

        if (position >= limit) return false;
        if (raw[position] == .brace_close) return true;
        if (raw[position] != .comma) return false;

        position += 1;
    }

    return false;
}

fn mapping_key_scan(raw: []const Kind, bounds: struct { limit: u32, start: u32 }) ?u32 {
    assert(bounds.start < bounds.limit);
    assert(bounds.limit <= raw.len);

    const kind = raw[bounds.start];

    if (kind == .identifier) {
        var position = skip_comments(raw, .{ .end = bounds.limit, .start = bounds.start + 1 });
        if (position >= bounds.limit) return null;
        if (raw[position] != .dot) return null;

        for (0..bounds.limit) |_| {
            position = skip_comments(raw, .{ .end = bounds.limit, .start = position + 1 });
            if (position >= bounds.limit) return null;
            if (raw[position] != .identifier) return null;

            const next = skip_comments(raw, .{ .end = bounds.limit, .start = position + 1 });
            if (next >= bounds.limit) return next;
            if (raw[next] != .dot) return next;

            position = next;
        }

        return null;
    }

    const signed = kind == .minus or kind == .plus;

    if (signed) {
        const number = skip_comments(raw, .{ .end = bounds.limit, .start = bounds.start + 1 });
        if (number >= bounds.limit) return null;
        if (!expression.is_number(raw[number])) return null;
        return mapping_complex_tail(raw, .{ .limit = bounds.limit, .start = number + 1 });
    }

    if (expression.is_number(kind)) {
        return mapping_complex_tail(raw, .{ .limit = bounds.limit, .start = bounds.start + 1 });
    }

    if (expression.is_string(kind)) {
        var position = bounds.start + 1;

        while (position < bounds.limit) : (position += 1) {
            if (raw[position] == .comment) continue;
            if (!expression.is_string(raw[position])) break;
        }

        assert(position <= bounds.limit);

        return position;
    }

    if (expression.is_pattern_literal(kind)) return bounds.start + 1;
    return null;
}

fn mapping_complex_tail(raw: []const Kind, bounds: struct { limit: u32, start: u32 }) u32 {
    assert(bounds.start <= bounds.limit);
    assert(bounds.limit <= raw.len);

    const op = skip_comments(raw, .{ .end = bounds.limit, .start = bounds.start });
    if (op >= bounds.limit) return bounds.start;

    const sign = raw[op] == .plus or raw[op] == .minus;
    if (!sign) return bounds.start;

    const imag = skip_comments(raw, .{ .end = bounds.limit, .start = op + 1 });
    if (imag >= bounds.limit) return bounds.start;
    if (!expression.is_number(raw[imag])) return bounds.start;

    assert(imag + 1 <= bounds.limit);

    return imag + 1;
}

fn mapping_pattern_scan(raw: []const Kind, bounds: struct { limit: u32, start: u32 }) ?u32 {
    assert(bounds.start <= bounds.limit);
    assert(bounds.limit <= raw.len);

    var depth: u32 = 0;
    var expect_atom = true;
    var valid = false;
    var position = bounds.start;

    while (position < bounds.limit) : (position += 1) {
        const kind = raw[position];
        if (kind == .comment) continue;

        if (is_opener(kind)) {
            depth += 1;
            expect_atom = false;
            valid = false;

            continue;
        }

        if (is_closer(kind)) {
            if (depth == 0) {
                if (kind == .brace_close) break;
                return null;
            }

            depth -= 1;

            if (depth == 0) {
                expect_atom = false;
                valid = true;
            }

            continue;
        }

        if (depth > 0) continue;
        if (kind == .comma) break;

        const ends_line = kind == .dedent or kind == .newline or kind == .semicolon;
        if (ends_line) return null;

        if (expect_atom) {
            const sign = kind == .minus or kind == .plus;
            if (sign) continue;

            const atom = kind == .identifier or expression.is_pattern_literal(kind);
            if (!atom) return null;

            expect_atom = false;
            valid = true;
        } else if (mapping_pattern_join(kind)) {
            expect_atom = true;
            valid = false;
        } else if (expression.is_string(kind)) {} else {
            return null;
        }
    }

    if (!valid) return null;
    if (depth != 0) return null;

    assert(position <= bounds.limit);

    return position;
}

fn mapping_pattern_join(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .as_keyword, .bar, .dot, .minus, .plus => true,
        else => false,
    };
}

pub fn comprehension_misplaced_hit(context: *const MisplacedContext) ?MisplacedHit {
    assert(context.frame.is_group());
    assert(context.tokens.len == context.raw.len);
    assert(context.position <= context.raw.len);

    return switch (context.frame.variant) {
        .class_arguments => class_comp_misplaced_hit(context),
        .call => call_comp_misplaced_hit(context),
        .subscript => subscript_comp_misplaced_hit(context),
        .brace => brace_comp_misplaced_hit(context),
        .bracket => blk: {
            if (context.frame.elements == 0) break :blk null;
            if (!context.version.at_least(.py310)) break :blk null;

            const span = context.comp_span orelse break :blk null;
            break :blk .{ .kind = .for_keyword, .span = span };
        },
        else => null,
    };
}

fn class_comp_misplaced_hit(context: *const MisplacedContext) ?MisplacedHit {
    assert(context.frame.variant == .class_arguments);
    assert(context.tokens.len == context.raw.len);

    if (context.version == .py38) {
        const limit: u32 = @intCast(context.raw.len);

        if (context.frame.operator_position + 1 < limit) {
            const first = skip_comments(
                context.raw,
                .{ .end = limit, .start = context.frame.operator_position + 1 },
            );

            if (first < limit) {
                return .{
                    .kind = context.raw[first],
                    .span = .{ .offset = context.tokens[first].offset, .length = 0 },
                };
            }
        }
    }

    if (context.version == .py39) {
        if (matching_closer_span(
            context.tokens,
            context.raw,
            context.position,
            .paren_close,
        )) |span| {
            return .{ .kind = .paren_close, .span = span };
        }
    }

    return null;
}

fn call_comp_misplaced_hit(context: *const MisplacedContext) ?MisplacedHit {
    assert(context.frame.variant == .call);
    assert(context.tokens.len == context.raw.len);

    if (context.frame.element_kw) {
        if (context.version == .py39) {
            if (matching_closer_span(
                context.tokens,
                context.raw,
                context.position,
                .paren_close,
            )) |span| {
                return .{ .kind = .paren_close, .span = span };
            }
        }

        if (context.version.at_least(.py310)) {
            if (keyword_span_before_for(
                context.tokens,
                context.raw,
                context.significant_next,
            )) |span| {
                return .{ .kind = .equal, .span = span };
            }
        }

        return null;
    }

    if (context.frame.elements > 0) {
        if (context.element_span) |span_start| {
            const end = scan_item_end(
                context.source,
                context.tokens,
                context.raw,
                context.significant_next,
            );

            return .{
                .ast_38 = true,
                .kind = .for_keyword,
                .span = .between(.{ .start = span_start.offset, .stop = end }),
            };
        }
    }

    if (context.frame.starred) {
        if (context.frame.unpacked) {
            if (context.version == .py39) {
                if (matching_closer_span(
                    context.tokens,
                    context.raw,
                    context.position,
                    .paren_close,
                )) |span| {
                    return .{ .kind = .paren_close, .span = span };
                }
            }

            if (context.version.at_least(.py315)) {
                if (context.element_span) |span| {
                    return .{ .kind = .star_star, .span = span };
                }
            }
        }
    }

    return null;
}

fn subscript_comp_misplaced_hit(context: *const MisplacedContext) ?MisplacedHit {
    assert(context.frame.variant == .subscript);
    assert(context.tokens.len == context.raw.len);

    const frame = context.frame;
    const leading_star = frame.elements == 0 and frame.starred and
        !context.version.at_least(.py315);

    if (leading_star) {
        if (context.content_span) |span| return .{ .kind = .star, .span = span };
    }

    if (frame.elements > 0) {
        const limit: u32 = @intCast(context.raw.len);

        const early_star = frame.star_position_first < limit and
            !context.version.at_least(.py311);

        if (early_star) {
            const at_comma = context.version == .py39 and frame.comma_position < limit;

            if (at_comma) {
                return .{
                    .kind = .comma,
                    .span = context.tokens[frame.comma_position].span(),
                };
            }

            return .{
                .kind = .star,
                .span = context.tokens[frame.star_position_first].span(),
            };
        }

        if (context.version.at_least(.py310)) {
            if (context.content_span) |span| return .{ .kind = .for_keyword, .span = span };
        }
    }

    return null;
}

fn brace_comp_misplaced_hit(context: *const MisplacedContext) ?MisplacedHit {
    assert(context.frame.variant == .brace);
    assert(context.tokens.len == context.raw.len);

    const frame = context.frame;
    const missing_colon = frame.elements > 0 and frame.dictionary and !frame.keyed and
        !frame.starred and context.version.at_least(.py310) and
        context.value_count > frame.element_values;

    if (missing_colon) {
        if (context.element_span) |span| {
            const offset = character_offset_last(context.source, span);

            return .{ .kind = .colon, .span = .{ .offset = offset, .length = 0 } };
        }
    }

    if (frame.elements > 0) {
        if (frame.dictionary) {
            const limit: u32 = @intCast(context.raw.len);

            if (frame.star_position_first < limit) {
                if (context.version.at_least(.py315)) {
                    return .{
                        .kind = .star_star,
                        .span = context.tokens[frame.star_position_first].span(),
                    };
                }
            }
        } else if (context.version.at_least(.py310)) {
            if (context.comp_span) |span| return .{ .kind = .for_keyword, .span = span };
        } else {}
    }

    return null;
}

pub fn brace_star_comp_position(
    raw: []const Kind,
    frame: *const expression.Frame,
    version: PythonVersion,
) ?u32 {
    assert(frame.is_group());
    assert(raw.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(raw.len);

    if (frame.variant != .brace) return null;
    if (!frame.comprehension) return null;
    if (!frame.dictionary) return null;
    if (frame.star_position_first >= limit) return null;
    if (raw[frame.star_position_first] != .star_star) return null;
    if (version.at_least(.py315)) return frame.star_position_first;

    if (version.at_least(.py310)) {
        if (frame.colon_position < limit) return frame.colon_position;
    }

    return null;
}

pub fn starred_comp_delim_hit(
    tokens: []const Token,
    raw: []const Kind,
    frame: *const expression.Frame,
    options: struct { clause_first: u32, content_first: u32 },
    version: PythonVersion,
) ?MisplacedHit {
    assert(tokens.len == raw.len);
    assert(frame.is_group());
    assert(options.content_first < raw.len);
    assert(options.clause_first < raw.len);

    if (options.content_first != frame.star_position_first) return null;

    if (find_in_after(raw, options.clause_first)) |target_end| {
        const limit: u32 = @intCast(raw.len);

        const target_start = skip_comments(raw, .{
            .end = limit,
            .start = options.clause_first + 1,
        });

        const at_for = target_start < limit and raw[target_start] == .for_keyword;
        const skip_for = if (at_for)
            skip_comments(raw, .{ .end = limit, .start = target_start + 1 })
        else
            target_start;

        if (skip_for < target_end) {
            if (invalid_target_in_tokens(
                tokens,
                raw,
                .{ .end = target_end, .start = skip_for },
                true,
            )) |span_bad| {
                return .{ .kind = .identifier, .span = span_bad };
            }
        }
    }

    const stop = token_end_previous(tokens, raw, options.clause_first);
    const span = Span.between(.{ .start = tokens[frame.star_position_first].offset, .stop = stop });

    assert(version.at_least(.py39));

    return .{ .kind = .star, .span = span };
}

pub fn valid_disjunction_prefix(
    tokens: []const Token,
    raw: []const Kind,
    bounds: struct { limit_offset: u32, start: u32 },
) ?u32 {
    assert(tokens.len == raw.len);
    assert(bounds.start <= raw.len);

    const limit: u32 = @intCast(raw.len);
    var depth: u32 = 0;
    var expect_operand = true;
    var best_end: ?u32 = null;
    var position = bounds.start;

    while (position < limit) : (position += 1) {
        if (tokens[position].offset >= bounds.limit_offset) break;

        const kind = raw[position];
        if (kind == .comment) continue;

        if (is_opener(kind)) {
            depth += 1;
            expect_operand = false;

            continue;
        }

        if (is_closer(kind)) {
            if (depth == 0) break;

            depth -= 1;

            if (depth == 0) {
                best_end = tokens[position].end();
                expect_operand = false;
            }

            continue;
        }

        if (depth > 0) continue;

        if (expect_operand) {
            const unary_ok = is_unary_kind(kind) and kind != .lambda_keyword;
            if (unary_ok) continue;

            const atom = kind == .identifier or expression.is_literal(kind) or
                kind == .f_string_start;
            if (!atom) break;

            best_end = tokens[position].end();
            expect_operand = false;
        } else {
            const position_next = advance_disjunction_op(raw, .{
                .limit = limit,
                .position = position,
            }) orelse break;

            position = position_next;
            expect_operand = true;
        }
    }

    return best_end;
}

pub fn can_parse_comma_second(raw: []const Kind, start: u32) bool {
    assert(start <= raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(raw.len);
    var position = start;
    var allow_lambda = true;
    var allow_not = true;

    for (0..raw.len + 1) |_| {
        position = skip_comments(raw, .{ .end = limit, .start = position });
        if (position >= limit) return false;

        const kind = raw[position];

        if (kind == .lambda_keyword) {
            if (!allow_lambda) return false;

            const colon_position = scan_lambda_colon(raw, .{
                .limit = limit,
                .start = position + 1,
            }) orelse return false;

            position = colon_position + 1;
            allow_lambda = true;
            allow_not = true;

            continue;
        }

        if (kind == .not_keyword) {
            if (!allow_not) return false;

            position += 1;
            allow_lambda = false;

            continue;
        }

        const is_factor = kind == .await_keyword or kind == .minus or
            kind == .plus or kind == .tilde;

        if (is_factor) {
            position += 1;
            allow_lambda = false;
            allow_not = false;

            continue;
        }

        const is_atom = kind == .identifier or kind == .f_string_start or
            expression.is_literal(kind) or is_opener(kind);
        return is_atom;
    }

    return false;
}

fn scan_lambda_colon(raw: []const Kind, bounds: struct { limit: u32, start: u32 }) ?u32 {
    assert(bounds.start <= bounds.limit);
    assert(bounds.limit <= raw.len);

    var depth: u32 = 0;
    var position = bounds.start;

    while (position < bounds.limit) : (position += 1) {
        const kind = raw[position];
        if (kind == .comment) continue;

        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            if (depth == 0) return null;

            depth -= 1;

            continue;
        }

        if (depth > 0) continue;
        if (kind == .colon) return position;

        const ends = kind == .dedent or kind == .newline or kind == .semicolon;
        if (ends) return null;
    }

    return null;
}

pub fn invalid_equal_rhs_valid(
    tokens: []const Token,
    raw: []const Kind,
    diagnostics: []const Diagnostic,
    options: struct { diag_before: u32, eq_position: u32 },
    has_rule_error: bool,
) bool {
    assert(tokens.len == raw.len);
    assert(options.eq_position < raw.len);
    assert(options.diag_before <= diagnostics.len);

    const limit: u32 = @intCast(raw.len);
    const rhs_first = skip_comments(raw, .{ .end = limit, .start = options.eq_position + 1 });
    if (rhs_first >= limit) return false;

    const diag_limit: ?u32 = if (has_rule_error)
        null
    else
        diag_offset_first_after(
            diagnostics[options.diag_before..],
            tokens[options.eq_position].offset,
        );
    const rhs_stop = scan_bitwise_or_stop(tokens, raw, .{
        .limit_offset = diag_limit,
        .range = .{ .end = limit, .start = rhs_first },
    }) orelse return false;
    const after_rhs = skip_comments(raw, .{ .end = limit, .start = rhs_stop.next });

    if (after_rhs < limit) {
        if (raw[after_rhs] == .equal) return false;
        if (raw[after_rhs] == .colon_equal) return false;
    }

    const rhs_offset = tokens[rhs_first].offset;
    const rhs_opened = is_opener(raw[rhs_first]);

    for (diagnostics[options.diag_before..]) |diag| {
        if (!has_rule_error) {
            if (diag.span.offset >= rhs_stop.end) continue;
        }

        const trailing_if = !rhs_opened and diag.span.offset == rhs_offset and
            diag.found == Kind.if_keyword.to_u16();
        if (!trailing_if) return false;
    }

    return true;
}

pub fn validate_case_header_315(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    case_position: u32,
) CaseHeaderResult {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(case_position < raw.len);

    const limit: u32 = @intCast(raw.len);
    var stack: [case_depth_max]CaseFrame = undefined;
    var depth: u32 = 1;
    var position = skip_comments(raw, .{ .end = limit, .start = case_position + 1 });
    var expect_item = true;

    stack[0] = .{ .kind = .top };

    for (0..raw.len + 1) |_| {
        position = skip_comments(raw, .{ .end = limit, .start = position });
        if (position >= limit) return .not_case;

        const top = &stack[depth - 1];

        if (expect_item) {
            switch (case_parse_item(source, tokens, raw, position, top)) {
                .closed => |position_next| {
                    position = position_next;
                    expect_item = false;
                },
                .opened => |open| {
                    if (depth >= case_depth_max) return .not_case;

                    stack[depth] = .{ .kind = open.frame };
                    depth += 1;
                    position = open.next;
                },
                .pattern_error => |span| return .{ .pattern_error = span },
                .failed => {
                    if (!case_try_close(raw[position], top, true)) return .not_case;
                    if (depth == 1) return case_finish_top(raw, position, top);

                    depth -= 1;
                    position += 1;
                    expect_item = false;
                },
            }

            continue;
        }

        switch (case_step_after(source, tokens, raw, position, top)) {
            .continue_item => |position_next| {
                position = position_next;
                expect_item = true;
            },
            .continue_after => |position_next| position = position_next,
            .close => {
                if (depth == 1) return case_finish_top(raw, position, top);

                depth -= 1;
                position += 1;
                expect_item = false;
            },
            .failed => return .not_case,
        }
    }

    return .not_case;
}

fn case_step_after(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    top: *CaseFrame,
) CaseAfterStep {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(position < raw.len);

    const kind = raw[position];

    if (kind == .bar) {
        if (top.kind == .mapping) {
            if (top.has_rest) return .failed;
        }

        if (top.has_star) {
            if (!top.has_comma) return .failed;
        }

        return .{ .continue_item = position + 1 };
    }

    if (kind == .as_keyword) {
        const after = case_parse_as(source, tokens, raw, position + 1) orelse return .failed;

        return .{ .continue_after = after };
    }

    if (kind == .comma) {
        if (top.kind == .mapping) {
            if (top.has_rest) return .failed;
        }

        top.has_comma = true;

        return .{ .continue_item = position + 1 };
    }

    if (case_try_close(kind, top, false)) return .close;
    return .failed;
}

fn case_try_close(kind: Kind, top: *const CaseFrame, empty_slot: bool) bool {
    assert(kind.is_token());
    assert(@backingInt(top.kind) <= @backingInt(CaseFrameKind.top));

    if (empty_slot) {
        if (top.kind == .top) return false;
    }

    const matches = switch (top.kind) {
        .bracket => kind == .bracket_close,
        .class_arguments => kind == .paren_close,
        .mapping => kind == .brace_close,
        .paren => kind == .paren_close,
        .top => kind == .colon or kind == .if_keyword,
    };
    if (!matches) return false;

    const bare_star = (top.kind == .top or top.kind == .paren) and top.has_star and !top.has_comma;
    if (bare_star) return false;
    return true;
}

fn case_finish_top(raw: []const Kind, position: u32, top: *const CaseFrame) CaseHeaderResult {
    assert(position < raw.len);
    assert(top.kind == .top);

    const limit: u32 = @intCast(raw.len);
    if (!top.has_item) return .not_case;

    if (raw[position] == .colon) return .{ .stray_case = position };

    assert(raw[position] == .if_keyword);

    const guard_start = skip_comments(raw, .{ .end = limit, .start = position + 1 });
    if (guard_start >= limit) return .not_case;
    if (raw[guard_start] == .colon) return .not_case;

    const colon_position = header_colon(raw, guard_start) orelse return .not_case;
    return .{ .stray_case = colon_position };
}

fn case_parse_as(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    start: u32,
) ?u32 {
    assert(tokens.len == raw.len);
    assert(start <= raw.len);

    const limit: u32 = @intCast(raw.len);
    const name_position = skip_comments(raw, .{ .end = limit, .start = start });
    if (name_position >= limit) return null;
    if (raw[name_position] != .identifier) return null;
    if (std.mem.eql(u8, tokens[name_position].text(source), "_")) return null;

    const after = name_position + 1;

    assert(after <= limit);

    return after;
}

fn case_parse_item(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    top: *CaseFrame,
) CaseAtomStep {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(position < raw.len);

    const kind = raw[position];

    if (top.kind == .mapping) return case_parse_mapping_item(source, tokens, raw, position, top);

    if (top.kind == .class_arguments) {
        return case_parse_class_argument(source, tokens, raw, position, top);
    }

    if (kind == .star) {
        const star_allowed = top.kind == .top or top.kind == .paren or top.kind == .bracket;
        if (!star_allowed) return .failed;

        const limit: u32 = @intCast(raw.len);
        const name_position = skip_comments(raw, .{ .end = limit, .start = position + 1 });
        if (name_position >= limit) return .failed;
        if (raw[name_position] != .identifier) return .failed;

        top.has_item = true;
        top.has_star = true;

        return .{ .closed = name_position + 1 };
    }

    top.has_item = true;

    return case_parse_closed(source, tokens, raw, position);
}

fn case_parse_class_argument(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    top: *CaseFrame,
) CaseAtomStep {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(position < raw.len);

    const kind = raw[position];

    if (kind == .identifier) {
        const limit: u32 = @intCast(raw.len);
        const after_name = skip_comments(raw, .{ .end = limit, .start = position + 1 });
        const is_kw = after_name < limit and raw[after_name] == .equal;

        if (is_kw) {
            top.has_item = true;
            top.has_keyword = true;

            const value_start = skip_comments(raw, .{ .end = limit, .start = after_name + 1 });
            if (value_start >= limit) return .failed;
            return case_parse_closed(source, tokens, raw, value_start);
        }
    }

    if (top.has_keyword) {
        const can_pattern = kind == .identifier or kind == .minus or kind == .paren_open or
            kind == .bracket_open or kind == .brace_open or expression.is_pattern_literal(kind);

        if (can_pattern) return .{ .pattern_error = tokens[position].span() };
        return .failed;
    }

    top.has_item = true;

    return case_parse_closed(source, tokens, raw, position);
}

fn case_parse_mapping_item(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
    top: *CaseFrame,
) CaseAtomStep {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(position < raw.len);

    const limit: u32 = @intCast(raw.len);
    const kind = raw[position];

    if (kind == .star_star) {
        const name_position = skip_comments(raw, .{ .end = limit, .start = position + 1 });
        if (name_position >= limit) return .failed;
        if (raw[name_position] != .identifier) return .failed;
        if (std.mem.eql(u8, tokens[name_position].text(source), "_")) return .failed;

        top.has_item = true;
        top.has_rest = true;

        return .{ .closed = name_position + 1 };
    }

    const after_key = mapping_key_scan(raw, .{
        .limit = limit,
        .start = position,
    }) orelse return .failed;

    const colon_position = skip_comments(raw, .{ .end = limit, .start = after_key });
    if (colon_position >= limit) return .failed;
    if (raw[colon_position] != .colon) return .failed;

    const value_start = skip_comments(raw, .{ .end = limit, .start = colon_position + 1 });
    if (value_start >= limit) return .failed;

    top.has_item = true;

    return case_parse_closed(source, tokens, raw, value_start);
}

fn case_parse_closed(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
) CaseAtomStep {
    assert(tokens.len == raw.len);
    assert(position < raw.len);

    const limit: u32 = @intCast(raw.len);
    const kind = raw[position];

    switch (kind) {
        .paren_open => return .{ .opened = .{ .frame = .paren, .next = position + 1 } },
        .bracket_open => return .{ .opened = .{ .frame = .bracket, .next = position + 1 } },
        .brace_open => return .{ .opened = .{ .frame = .mapping, .next = position + 1 } },
        .false_keyword, .none_keyword, .true_keyword => return .{ .closed = position + 1 },
        .identifier => return case_parse_name_or_class(raw, .{ .limit = limit, .start = position }),
        .minus,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        => {
            return case_parse_number(tokens, raw, .{ .limit = limit, .start = position });
        },
        else => {},
    }

    if (expression.is_string(kind)) {
        var end = position + 1;

        while (end < limit) : (end += 1) {
            if (raw[end] == .comment) continue;
            if (!expression.is_string(raw[end])) break;
        }

        return .{ .closed = end };
    }

    _ = source;

    return .failed;
}

fn case_parse_name_or_class(
    raw: []const Kind,
    bounds: struct { limit: u32, start: u32 },
) CaseAtomStep {
    assert(bounds.start < bounds.limit);
    assert(raw[bounds.start] == .identifier);

    var position = bounds.start + 1;

    while (position < bounds.limit) {
        const next = skip_comments(raw, .{ .end = bounds.limit, .start = position });
        if (next >= bounds.limit) break;
        if (raw[next] != .dot) {
            if (raw[next] == .paren_open) {
                return .{ .opened = .{ .frame = .class_arguments, .next = next + 1 } };
            }

            return .{ .closed = next };
        }

        const member = skip_comments(raw, .{ .end = bounds.limit, .start = next + 1 });
        if (member >= bounds.limit) return .failed;
        if (raw[member] != .identifier) return .failed;

        position = member + 1;
    }

    return .{ .closed = position };
}

fn case_parse_number(
    tokens: []const Token,
    raw: []const Kind,
    bounds: struct { limit: u32, start: u32 },
) CaseAtomStep {
    assert(tokens.len == raw.len);
    assert(bounds.start < bounds.limit);

    var position = bounds.start;

    if (raw[position] == .minus) {
        position = skip_comments(raw, .{ .end = bounds.limit, .start = position + 1 });
        if (position >= bounds.limit) return .failed;
    }

    const first = raw[position];
    const is_number = expression.is_number(first);
    if (!is_number) return .failed;

    const after_first = skip_comments(raw, .{ .end = bounds.limit, .start = position + 1 });
    if (after_first >= bounds.limit) return .{ .closed = after_first };

    const operator = raw[after_first];
    const is_sign = operator == .plus or operator == .minus;
    if (!is_sign) return .{ .closed = after_first };

    const second = skip_comments(raw, .{ .end = bounds.limit, .start = after_first + 1 });
    if (second >= bounds.limit) return .failed;

    const second_kind = raw[second];
    if (!expression.is_number(second_kind)) return .failed;
    if (first == .number_complex) return .{ .pattern_error = tokens[position].span() };
    if (second_kind != .number_complex) return .{ .pattern_error = tokens[second].span() };
    return .{ .closed = second + 1 };
}

pub fn walrus_target(
    events: *const Events,
    raw: []const Kind,
    value: Checkpoint,
    version: PythonVersion,
) bool {
    assert(value.index <= events.count());
    assert(raw.len <= std.math.maxInt(u32));

    if (events.started(value) == .name_node) return true;
    if (version != .py38) return false;

    const items = events.slice();
    if (value.index >= items.len) return false;

    var names: u32 = 0;

    for (items[value.index..]) |event| {
        switch (event) {
            .anchor, .finish, .layout, .tombstone => {},
            .start => |held| switch (held.kind) {
                .parenthesized => {},
                .name_node => names += 1,
                else => return false,
            },
            .token => |position| switch (raw[position]) {
                .identifier, .paren_open, .paren_close => {},
                else => return false,
            },
        }
    }

    return names == 1;
}

pub fn checkpoint_token_first(events: *const Events, checkpoint: Checkpoint) ?u32 {
    assert(checkpoint.index <= events.count());

    const items = events.slice();
    if (checkpoint.index >= items.len) return null;

    for (items[checkpoint.index..]) |event| {
        switch (event) {
            .token => |position| return position,
            else => {},
        }
    }

    return null;
}

pub fn checkpoint_token_range(events: *const Events, checkpoint: Checkpoint) ?Extent {
    assert(checkpoint.index <= events.count());

    const items = events.slice();
    if (checkpoint.index >= items.len) return null;

    var first: ?u32 = null;
    var last: u32 = 0;

    for (items[checkpoint.index..]) |event| {
        switch (event) {
            .token => |position| {
                if (first == null) first = position;

                last = position;
            },
            else => {},
        }
    }

    const start = first orelse return null;
    return .{ .first = start, .last = last };
}

pub fn single_name_token(
    events: *const Events,
    raw: []const Kind,
    checkpoint: Checkpoint,
) ?u32 {
    assert(checkpoint.index <= events.count());
    assert(raw.len <= std.math.maxInt(u32));

    if (events.started(checkpoint) != .name_node) return null;

    const extent = checkpoint_token_range(events, checkpoint) orelse return null;
    if (extent.first != extent.last) return null;
    if (raw[extent.first] != .identifier) return null;
    return extent.first;
}

pub fn lhs_start_offset(
    events: *const Events,
    tokens: []const Token,
    raw: []const Kind,
    frame: *const expression.Frame,
    unwrap: bool,
) u32 {
    assert(frame.checkpoint != null);
    assert(frame.operator_position < raw.len);
    assert(tokens.len == raw.len);

    const fallback = tokens[frame.operator_position].offset;
    const first = checkpoint_token_first(events, frame.checkpoint.?) orelse return fallback;
    if (!unwrap) return tokens[first].offset;

    const last = target_last(
        raw,
        .{ .end = frame.operator_position, .start = first },
    ) orelse return tokens[first].offset;
    const unwrapped = unwrap_extent(raw, .{ .first = first, .last = last });
    return tokens[unwrapped.first].offset;
}

pub fn has_diag_in_span(diagnostics: []const Diagnostic, span: Span) bool {
    assert(diagnostics.len <= std.math.maxInt(u32));
    assert(span.length <= std.math.maxInt(u32) - span.offset);

    for (diagnostics) |diag| {
        const inside = diag.span.offset >= span.offset and diag.span.offset < span.end();
        if (inside) return true;
    }

    return false;
}

pub fn cond_diag_blocks_short(
    diagnostics: []const Diagnostic,
    tokens: []const Token,
    raw: []const Kind,
    if_position: u32,
) bool {
    assert(diagnostics.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(if_position < raw.len);

    const limit: u32 = @intCast(raw.len);
    const if_offset = tokens[if_position].offset;
    const cond_error = diag_offset_first_after(diagnostics, if_offset) orelse return false;
    const cond_start = skip_comments(raw, .{ .end = limit, .start = if_position + 1 });
    if (cond_start >= limit) return true;

    if (!is_opener(raw[cond_start])) {
        const at_start = cond_error == tokens[cond_start].offset;

        if (at_start) {
            for (diagnostics) |diag| {
                if (diag.span.offset != cond_error) continue;
                if (diag.found == Kind.if_keyword.to_u16()) return false;
            }
        }
    }

    return valid_disjunction_prefix(tokens, raw, .{
        .limit_offset = cond_error,
        .start = cond_start,
    }) == null;
}

pub fn diag_offset_first_after(diagnostics: []const Diagnostic, after_offset: u32) ?u32 {
    assert(diagnostics.len <= std.math.maxInt(u32));

    var earliest: ?u32 = null;

    for (diagnostics) |diag| {
        if (diag.span.offset <= after_offset) continue;

        if (earliest) |held| {
            if (diag.span.offset < held) earliest = diag.span.offset;
        } else {
            earliest = diag.span.offset;
        }
    }

    return earliest;
}

pub fn has_tokenizer_diag_from(diagnostics: []const Diagnostic, from_index: u32) bool {
    assert(from_index <= diagnostics.len);

    for (diagnostics[from_index..]) |diag| {
        if (diag.found == Kind.error_token.to_u16()) return true;
    }

    return false;
}

pub fn formatted_backtrack_paren(
    frames: []const expression.Frame,
    version: PythonVersion,
    token_count: u32,
) ?u32 {
    assert(frames.len <= expression.depth_max);
    assert(token_count < std.math.maxInt(u32));

    if (!version.at_least(.py312)) return null;

    var index: u32 = @intCast(frames.len);

    while (index > 0) {
        index -= 1;

        if (frames[index].variant == .formatted) {
            if (index + 1 >= frames.len) return null;

            const child = frames[index + 1];

            if (child.variant == .paren) {
                if (child.operator_position < token_count) return child.operator_position;
            }

            return null;
        }

        if (frames[index].variant == .joined) return null;
    }

    return null;
}

pub fn bare_generator_has_comma_only(
    diagnostics: []const Diagnostic,
    from_index: u32,
    detail_comma: u8,
) bool {
    assert(from_index <= diagnostics.len);
    assert(detail_comma > 0);

    if (from_index >= diagnostics.len) return false;
    return diagnostics[from_index].detail == detail_comma;
}

pub fn has_else(kind: Kind) bool {
    assert(kind.is_node());

    return switch (kind) {
        .async_for, .@"for", .@"while" => true,
        else => false,
    };
}

pub fn closes_operand(kind: Kind) bool {
    assert(kind.is_token());

    if (expression.is_literal(kind)) return true;
    if (is_closer(kind)) return true;
    return kind == .identifier or kind == .f_string_end;
}

pub fn pattern_value_owed(frame: *const expression.Frame) bool {
    assert(frame.is_pattern());

    return switch (frame.variant) {
        .class_arguments => frame.stage == 2,
        .mapping => frame.stage == 1,
        else => false,
    };
}

pub fn is_alias_follower(next: ?Kind, form: AliasForm) bool {
    const held = next orelse return true;

    assert(held.is_token());

    return switch (form) {
        .enclosed => held == .comma or held == .paren_close,
        .bare, .dotted => held == .comma or held == .newline or held == .semicolon or
            held == .dedent,
    };
}

pub fn brace_star_close_cut_315(
    tokens: []const Token,
    raw: []const Kind,
    frame: *const expression.Frame,
    position: u32,
    diagnostics: []const Diagnostic,
) ?u32 {
    assert(tokens.len == raw.len);
    assert(frame.variant == .brace);
    assert(position <= raw.len);
    assert(diagnostics.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(raw.len);
    if (!frame.dictionary) return null;
    if (frame.star_position_first >= limit) return null;
    if (raw[frame.star_position_first] != .star_star) return null;

    const after_star = skip_comments(
        raw,
        .{ .end = limit, .start = frame.star_position_first + 1 },
    );
    if (after_star >= position) return null;

    const star_offset = tokens[frame.star_position_first].offset;
    var replace_from: ?u32 = null;

    for (diagnostics, 0..) |diag, index| {
        if (diag.span.offset <= star_offset) continue;
        if (diag.kind != .expected_expression) return null;

        if (replace_from == null) replace_from = @intCast(index);
    }

    const cut = replace_from orelse return null;

    assert(cut < diagnostics.len);
    assert(diagnostics[cut].span.offset > star_offset);

    return cut;
}

pub fn target_binary_short_comp_hit(
    events: *const Events,
    tokens: []const Token,
    raw: []const Kind,
    frame: *const expression.Frame,
    version: PythonVersion,
) ?MisplacedHit {
    assert(tokens.len == raw.len);
    assert(frame.variant == .binary);
    assert(frame.operator_position < raw.len);

    if (!version.at_least(.py39)) return null;
    if (version.at_least(.py313)) return null;

    if (checkpoint_token_range(events, frame.checkpoint.?)) |extent| {
        if (extent.first < frame.operator_position) {
            if (invalid_target_in_tokens(
                tokens,
                raw,
                .{ .end = frame.operator_position, .start = extent.first },
                true,
            )) |span| {
                return .{ .kind = .identifier, .span = span };
            }
        }
    }

    if (!version.at_least(.py310)) return null;
    return .{
        .kind = raw[frame.operator_position],
        .span = tokens[frame.operator_position].span(),
    };
}

pub fn target_binary_short_top_hit(
    events: *const Events,
    tokens: []const Token,
    raw: []const Kind,
    options: struct { frame: *const expression.Frame, owner: *const expression.Frame },
    version: PythonVersion,
) ?MisplacedHit {
    assert(tokens.len == raw.len);
    assert(options.frame.variant == .binary);
    assert(options.owner.variant == .top);
    assert(options.frame.operator_position < raw.len);

    const check_lhs = (options.owner.target_op == .del_or_for and version.at_least(.py39)) or
        (options.owner.target_op == .with_as and version == .py39);

    if (check_lhs) {
        if (checkpoint_token_range(events, options.frame.checkpoint.?)) |extent| {
            if (extent.first < options.frame.operator_position) {
                const allow_starred = options.owner.target_op == .with_as or options.owner.no_in;

                if (invalid_target_in_tokens(
                    tokens,
                    raw,
                    .{ .end = options.frame.operator_position, .start = extent.first },
                    allow_starred,
                )) |span| {
                    return .{ .kind = .identifier, .span = span };
                }
            }
        }
    }

    if (!version.at_least(.py310)) return null;
    return .{
        .kind = raw[options.frame.operator_position],
        .span = tokens[options.frame.operator_position].span(),
    };
}

pub fn invalid_equal_allowed(frame: *const expression.Frame, version: PythonVersion) bool {
    assert(frame.is_group());

    const bracket_ok = if (frame.starred)
        version.at_least(.py312)
    else
        version.at_least(.py310);

    return switch (frame.variant) {
        .call => !frame.comprehension and (!frame.starred or version.at_least(.py312)),
        .top => (frame.named and (frame.plain or version.at_least(.py310))) or
            (frame.assert_expression and version.at_least(.py315)),
        .paren, .bracket => !frame.comprehension and bracket_ok,
        .brace => !frame.comprehension and !frame.keyed and bracket_ok,
        .subscript => !frame.comprehension and !frame.slice and bracket_ok,
        else => false,
    };
}

pub fn argument_list_close_for_hit(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    bounds: struct { for_position: u32, position: u32 },
    close: ClassClose,
    version: PythonVersion,
) ?MisplacedHit {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(bounds.for_position <= raw.len);
    assert(bounds.position <= raw.len);
    assert(close.offset_last <= source.len);

    if (!comp_for_has_in(raw, bounds.for_position, .paren_close)) return null;

    if (close.positional) {
        if (version == .py38) {
            return .{
                .ast_38 = true,
                .kind = .paren_close,
                .span = .{ .offset = close.offset_last, .length = 0 },
            };
        }

        const multi = close.argument_count > 0 or
            has_outer_comma_before_close(raw, bounds.for_position, .paren_close);

        if (multi) {
            const end = scan_item_end(source, tokens, raw, bounds.for_position);

            return .{
                .kind = .for_keyword,
                .span = .between(.{ .start = close.offset_last, .stop = end }),
            };
        }
    } else if (version.at_least(.py310)) {
        if (keyword_span_before_for(tokens, raw, bounds.for_position)) |span| {
            return .{ .kind = .equal, .span = span };
        }
    } else {}

    if (version == .py39) {
        if (matching_closer_span(tokens, raw, bounds.position, .paren_close)) |close_span| {
            return .{ .kind = .paren_close, .span = close_span };
        }
    }

    return null;
}

pub fn star_after_double_star_hit(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    fault: StarAfterDoubleStar,
    version: PythonVersion,
) ?MisplacedHit {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(fault.star_position < raw.len);

    const limit: u32 = @intCast(raw.len);
    const report_310 = version == .py310 and
        fault.keyword_position_first < fault.comma_position and fault.comma_position < limit;

    if (report_310) {
        const end_previous = token_end_previous(tokens, raw, fault.comma_position);

        return .{
            .kind = .star_star,
            .span = .between(.{
                .start = tokens[fault.keyword_position_first].offset,
                .stop = end_previous,
            }),
        };
    }

    const report_311 = version.at_least(.py311) and fault.comma_position < limit;

    if (report_311) {
        const end = scan_item_end(source, tokens, raw, fault.star_position);

        return .{
            .kind = .comma,
            .span = .between(.{ .start = tokens[fault.comma_position].offset, .stop = end }),
        };
    }

    return null;
}

pub fn parameter_fault_hit(
    tokens: []const Token,
    raw: []const Kind,
    fault: ParameterFault,
    position: u32,
    version: PythonVersion,
) ?MisplacedHit {
    assert(tokens.len == raw.len);
    assert(fault.lead.is_token());
    assert(position <= raw.len);

    const limit: u32 = @intCast(raw.len);

    return switch (fault.reason) {
        .ok, .missing_name => null,
        .after_var_keyword => .{ .kind = fault.lead, .span = fault.span },
        .bare_star_followed_by_var_keyword => blk: {
            const report_bare = version.at_least(.py310) and fault.bare_position < limit;
            if (report_bare) {
                break :blk .{ .kind = .star, .span = tokens[fault.bare_position].span() };
            }

            break :blk .{ .kind = .star_star, .span = fault.span };
        },
        .default_on_star => blk: {
            if (fault.equal_position < limit) {
                break :blk .{ .kind = .equal, .span = tokens[fault.equal_position].span() };
            }

            break :blk null;
        },
        .duplicate_star => .{ .kind = .star, .span = fault.span },
        .non_default_after_default => parameter_non_default_hit(
            tokens,
            raw,
            fault,
            position,
            version,
        ),
        .duplicate_slash, .slash_after_star, .slash_first => .{
            .kind = .slash,
            .span = fault.span,
        },
    };
}

fn parameter_non_default_hit(
    tokens: []const Token,
    raw: []const Kind,
    fault: ParameterFault,
    position: u32,
    version: PythonVersion,
) ?MisplacedHit {
    assert(tokens.len == raw.len);
    assert(position <= raw.len);

    const limit: u32 = @intCast(raw.len);

    if (version == .py38) {
        return .{
            .ast_38 = true,
            .kind = .identifier,
            .span = .{ .offset = fault.offset_first, .length = 0 },
        };
    }

    if (version.at_least(.py310)) return .{ .kind = .identifier, .span = fault.span };

    const current = skip_comments(raw, .{ .end = limit, .start = position });

    if (current < limit) {
        if (raw[current] == .comma) {
            const after = skip_comments(raw, .{ .end = limit, .start = current + 1 });

            if (after < limit) return .{ .kind = raw[after], .span = tokens[after].span() };
        }
    }

    return null;
}

pub fn lambda_parameter_fault_hit(
    tokens: []const Token,
    fault: LambdaParameterFault,
    version: PythonVersion,
) ?MisplacedHit {
    assert(fault.lead.is_token());
    assert(tokens.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(tokens.len);

    return switch (fault.reason) {
        .ok, .missing_name => null,
        .after_var_keyword => .{ .kind = fault.lead, .span = fault.span },
        .bare_star_followed_by_var_keyword => .{ .kind = .star_star, .span = fault.span },
        .default_on_star => blk: {
            if (fault.equal_position < limit) {
                break :blk .{ .kind = .equal, .span = tokens[fault.equal_position].span() };
            }

            break :blk null;
        },
        .duplicate_star => .{ .kind = .star, .span = fault.span },
        .non_default_after_default => blk: {
            if (version == .py38) {
                if (fault.position_first < limit) {
                    const offset = tokens[fault.position_first].offset;
                    break :blk .{
                        .kind = .identifier,
                        .span = .{ .offset = offset, .length = 0 },
                    };
                }
            }

            if (version.at_least(.py310)) {
                break :blk .{ .kind = .identifier, .span = fault.span };
            }

            break :blk null;
        },
        .duplicate_slash, .slash_after_star, .slash_first => .{
            .kind = .slash,
            .span = fault.span,
        },
    };
}

pub fn is_trailing_dot_error(
    raw: []const Kind,
    diagnostics: []const Diagnostic,
    bounds: struct { diag_before: u32, item_start: u32, position: u32 },
) bool {
    assert(bounds.item_start <= bounds.position);
    assert(bounds.position <= raw.len);
    assert(bounds.diag_before < diagnostics.len);

    if (diagnostics.len != bounds.diag_before + 1) return false;
    if (diagnostics[bounds.diag_before].kind != .expected_identifier) return false;

    const last = target_last(raw, .{
        .end = bounds.position,
        .start = bounds.item_start,
    }) orelse return false;

    return raw[last] == .dot;
}

pub fn is_failed_match_line(raw: []const Kind, match_position: u32) bool {
    assert(match_position < raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(raw.len);
    const after = skip_comments(raw, .{ .end = limit, .start = match_position + 1 });
    if (after >= limit) return false;

    const next = raw[after];

    if (next == .not_keyword) {
        const after_not = skip_comments(raw, .{ .end = limit, .start = after + 1 });
        return after_not >= limit or raw[after_not] != .in_keyword;
    }

    return !is_match_expression_follower(next);
}

pub fn comma_skip_action(context: *const CommaSkipContext) CommaSkipAction {
    assert(context.source.len <= std.math.maxInt(u32));
    assert(context.tokens.len == context.raw.len);
    assert(context.diagnostics.len <= std.math.maxInt(u32));
    assert(context.token_first < context.raw.len);
    assert(context.second_position <= context.raw.len);
    assert(context.span_first.end() <= context.source.len);
    assert(context.kind.is_token());

    if (has_diag_in_span(context.diagnostics, context.span_first)) return .skip_plain;

    if (context.token_first < context.second_position) {
        if (parse_literals.juxta_literal_fault(
            context.source,
            context.tokens,
            context.raw,
            .{ .end = context.second_position, .start = context.token_first },
            context.version,
        ) != null) return .skip_plain;
    }

    if (context.raw[context.token_first] != .identifier) return .none;

    const limit: u32 = @intCast(context.raw.len);
    const after_name = skip_comments(
        context.raw,
        .{ .end = limit, .start = context.token_first + 1 },
    );
    const name_text = context.tokens[context.token_first].text(context.source);
    const soft_skip = is_soft_keyword_lookahead(context.version, name_text);

    if (!soft_skip) {
        const is_string = context.kind == .string_plain or context.kind == .string_bytes or
            ((context.kind == .string_format or context.kind == .f_string_start) and
                !context.version.at_least(.py312));

        const string_skip = after_name == context.second_position and is_string;
        if (!string_skip) return .none;
    }

    if (after_name == context.second_position) {
        if (context.kind == .paren_open) return .skip_plain;
        return .legacy;
    }

    if (after_name < context.second_position) {
        if (legacy_tail_hint_start(context.raw, after_name)) return .{ .hint_from = after_name };
    }

    return .skip_plain;
}

fn legacy_tail_hint_start(raw: []const Kind, position: u32) bool {
    assert(position < raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    const kind = raw[position];

    if (kind == .bracket_open) {
        const close = closer_of(raw, position) orelse return false;
        return !has_outer_kind(raw, .{ .end = close, .start = position + 1 }, .colon);
    }

    return switch (kind) {
        .brace_open, .minus, .plus, .tilde => true,
        else => false,
    };
}

pub fn is_soft_keyword_lookahead(version: PythonVersion, text: []const u8) bool {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    if (version.at_least(.py312)) return is_soft_keyword_for_version(version, text);
    if (std.mem.startsWith(u8, "match", text)) return true;
    if (std.mem.startsWith(u8, "case", text)) return true;
    return std.mem.eql(u8, "_", text);
}

pub fn enclosing_has_keywords(
    frames: []const expression.Frame,
    options: struct { base: u32, group: u32 },
) bool {
    assert(options.base <= options.group);
    assert(options.group < frames.len);

    var scan = options.group;

    for (0..expression.depth_max) |_| {
        const frame = frames[scan];

        switch (frame.variant) {
            .call => return frame.keywords or frame.unpacked,
            .legacy, .top => return frame.keywords,
            .conditional, .lambda, .yield => {},
            else => return false,
        }

        if (scan == options.base) return false;

        scan -= 1;
    }

    return false;
}

pub fn for_header_39_span(
    tokens: []const Token,
    raw: []const Kind,
    position: u32,
) ?MisplacedHit {
    assert(tokens.len == raw.len);
    assert(position <= raw.len);

    if (position >= raw.len) return null;

    const kind = raw[position];

    switch (kind) {
        .equal_equal,
        .greater,
        .greater_equal,
        .is_keyword,
        .less,
        .less_equal,
        .not_equal,
        => {
            const colon_span = token_on_line_span(tokens, raw, position, .colon) orelse return null;
            return .{ .kind = .colon, .span = colon_span };
        },
        .not_keyword => {
            const limit: u32 = @intCast(raw.len);
            const next = skip_comments(raw, .{ .end = limit, .start = position + 1 });
            if (next >= limit) return null;

            const kind_next = raw[next];

            if (kind_next == .in_keyword) {
                const colon_span = token_on_line_span(
                    tokens,
                    raw,
                    position,
                    .colon,
                ) orelse return null;
                return .{ .kind = .colon, .span = colon_span };
            }

            if (kind_next == .newline) return null;
            if (kind_next == .dedent) return null;
            return .{ .kind = kind_next, .span = tokens[next].span() };
        },
        else => return null,
    }
}

pub fn is_match_header_body(
    raw: []const Kind,
    range: Range,
    version: PythonVersion,
) bool {
    assert(range.start < range.end);
    assert(range.end <= raw.len);

    if (!version.at_least(.py310)) {
        if (is_match_expression_follower(raw[range.start])) return false;
        return !has_outer_augmented(raw, range);
    }

    if (has_outer_augmented(raw, range)) return false;

    const start_kind = raw[range.start];

    if (start_kind == .not_keyword) {
        const next = skip_comments(raw, .{ .end = range.end, .start = range.start + 1 });
        return next >= range.end or raw[next] != .in_keyword;
    }

    if (start_kind == .star) {
        return outer_comma_first(raw, range) != null;
    }

    if (start_kind == .bracket_open) {
        if (match_bracket_assign(raw, range)) return false;
        return true;
    }

    if (expression.is_literal(start_kind)) return true;
    if (expression.is_string(start_kind)) return true;

    return switch (start_kind) {
        .await_keyword,
        .brace_open,
        .f_string_start,
        .identifier,
        .lambda_keyword,
        .minus,
        .paren_open,
        .plus,
        .tilde,
        => true,
        else => false,
    };
}

fn match_bracket_assign(raw: []const Kind, range: Range) bool {
    assert(range.start < range.end);
    assert(raw[range.start] == .bracket_open);

    const close = closer_of(raw, range.start) orelse return false;
    if (close >= range.end) return false;
    if (has_outer_kind(raw, .{ .end = close, .start = range.start + 1 }, .for_keyword)) {
        return false;
    }

    const after = skip_comments(raw, .{ .end = range.end, .start = close + 1 });
    return after < range.end and raw[after] == .equal;
}

pub fn invalid_equal_target_group(
    frames: []const expression.Frame,
    options: struct { base: u32, group: u32 },
    version: PythonVersion,
) ?u32 {
    assert(options.base <= options.group);
    assert(options.group < frames.len);
    assert(frames[options.group].is_group());

    var target = options.group;

    if (frames[target].variant == .lambda) {
        target = lambda_equal_call_group(frames, .{
            .base = options.base,
            .group = target,
        }) orelse return null;
    }

    const frame = &frames[target];
    if (!invalid_equal_allowed(frame, version)) return null;
    if (frame.walrus) return null;

    const is_call = is_call_argument(frame);

    for (frames[target + 1 ..]) |sub| {
        if (sub.variant == .binary) {
            if (sub.kind == .named_expr) return null;
        }

        if (is_call) continue;

        const non_bitwise_or = switch (sub.variant) {
            .conditional, .lambda, .yield => true,
            .binary => sub.kind == .compare or sub.kind == .bool_op,
            .unary => sub.power == expression.power_not,
            else => false,
        };
        if (non_bitwise_or) return null;
    }

    return target;
}

fn lambda_equal_call_group(
    frames: []const expression.Frame,
    options: struct { base: u32, group: u32 },
) ?u32 {
    assert(options.base <= options.group);
    assert(options.group < frames.len);
    assert(frames[options.group].variant == .lambda);

    if (frames[options.group].stage != 1) return null;

    var scan = options.group;

    while (scan > options.base) {
        scan -= 1;

        const sub = frames[scan];

        if (sub.variant == .call) return scan;
        if (sub.variant == .keyword) return null;

        if (sub.variant == .unary) {
            if (sub.token == .star_star) return null;
        }

        if (sub.variant == .binary) {
            if (sub.kind == .named_expr) return null;
        }

        if (sub.is_group()) {
            if (sub.variant != .lambda) return null;
            if (sub.stage != 1) return null;
        }
    }

    return null;
}

pub fn invalid_equal_lhs_allowed(raw: []const Kind, token_first: u32) bool {
    assert(token_first < raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    const kind = raw[token_first];

    switch (kind) {
        .false_keyword, .none_keyword, .true_keyword => return false,
        else => {},
    }

    if (kind == .bracket_open) {
        const close = closer_of(raw, token_first) orelse return true;
        return has_outer_kind(raw, .{ .end = close, .start = token_first + 1 }, .for_keyword);
    }

    if (kind == .paren_open) {
        const close = closer_of(raw, token_first) orelse return true;
        const inner = skip_comments(raw, .{ .end = close, .start = token_first + 1 });
        if (inner >= close) return false;

        const inner_range: Range = .{ .end = close, .start = inner };
        if (has_outer_kind(raw, inner_range, .comma)) return false;
        if (has_outer_kind(raw, inner_range, .for_keyword)) return false;
    }

    return true;
}

fn has_outer_kind(raw: []const Kind, range: Range, target: Kind) bool {
    assert(range.start <= range.end);
    assert(range.end <= raw.len);
    assert(target.is_token());

    var depth: u32 = 0;

    for (raw[range.start..range.end]) |kind| {
        if (is_opener(kind)) {
            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            depth -|= 1;

            continue;
        }

        if (depth == 0) {
            if (kind == target) return true;
        }
    }

    return false;
}

pub fn rhs_failed_before_value(
    tokens: []const Token,
    raw: []const Kind,
    options: struct { diag_offset_first: u32, rhs_start: u32, statement_end: u32 },
) bool {
    assert(tokens.len == raw.len);
    assert(options.rhs_start <= options.statement_end);
    assert(options.statement_end <= raw.len);

    var scan = options.rhs_start;

    while (scan < options.statement_end) : (scan += 1) {
        if (raw[scan] == .comment) continue;
        if (tokens[scan].offset >= options.diag_offset_first) return true;

        const kind = raw[scan];
        const prefix = kind == .plus or kind == .minus or kind == .tilde or
            kind == .not_keyword or kind == .await_keyword or kind == .star;
        if (prefix) continue;

        if (is_opener(kind)) {
            const close = closer_of(raw, scan) orelse return false;
            return tokens[close].offset >= options.diag_offset_first;
        }

        return false;
    }

    return true;
}

pub fn filter_ast_38_slice(
    tokens: []const Token,
    raw: []const Kind,
    slice: []Diagnostic,
    detail_ast_38: u8,
) u32 {
    assert(tokens.len == raw.len);
    assert(slice.len <= std.math.maxInt(u32));
    assert(detail_ast_38 > 0);

    var has_parse = false;

    for (slice) |diag| {
        const is_ast = diag.detail == detail_ast_38 or
            offset_in_closed_fstring(tokens, raw, diag.span.offset);

        if (!is_ast) {
            has_parse = true;

            break;
        }
    }

    if (!has_parse) return @intCast(slice.len);

    var kept: u32 = 0;

    for (slice) |diag| {
        const is_ast = diag.detail == detail_ast_38 or
            offset_in_closed_fstring(tokens, raw, diag.span.offset);
        if (is_ast) continue;

        slice[kept] = diag;
        kept += 1;
    }

    assert(kept <= slice.len);

    return kept;
}

fn offset_in_closed_fstring(tokens: []const Token, raw: []const Kind, offset: u32) bool {
    assert(tokens.len == raw.len);
    assert(tokens.len <= std.math.maxInt(u32));

    var depth: u32 = 0;
    var outer_start: u32 = 0;

    for (raw, tokens) |kind, token| {
        if (kind == .f_string_start) {
            if (depth == 0) outer_start = token.offset;

            depth += 1;

            continue;
        }

        if (kind != .f_string_end) continue;
        if (depth == 0) continue;

        depth -= 1;

        if (depth != 0) continue;
        if (offset < outer_start) continue;
        if (offset < token.end()) return true;
    }

    return false;
}

pub fn comma_values_min(top: *const expression.Frame) u32 {
    assert(top.kind.is_node());
    assert(top.values <= std.math.maxInt(u32) - 2);

    return switch (top.variant) {
        .lambda => if (top.stage == 1) top.values else top.element_values,
        .conditional => top.values + 2,
        .binary => top.values + 1,
        else => if (top.is_group()) top.element_values else top.values,
    };
}

pub fn short_keyword_span(
    tokens: []const Token,
    raw: []const Kind,
    frame: *const expression.Frame,
    version: PythonVersion,
) ?Span {
    assert(tokens.len == raw.len);
    assert(frame.kind.is_node());

    if (frame.variant != .keyword) return null;
    if (!version.at_least(.py312)) return null;

    const limit: u32 = @intCast(raw.len);
    if (frame.star_position >= limit) return null;
    if (frame.operator_position >= limit) return null;

    const after_position = skip_comments(raw, .{
        .end = limit,
        .start = frame.operator_position + 1,
    });

    if (after_position >= limit) return null;

    const after_kind = raw[after_position];
    const valid_after = after_kind == .comma or after_kind == .paren_close;
    if (!valid_after) return null;

    return .between(.{
        .start = tokens[frame.star_position].offset,
        .stop = tokens[frame.operator_position].end(),
    });
}

pub fn colon_marked_hit(
    tokens: []const Token,
    frame: *const expression.Frame,
    element_span: ?Span,
    version: PythonVersion,
) ?MisplacedHit {
    assert(tokens.len <= std.math.maxInt(u32));
    assert(frame.variant == .brace or frame.variant == .subscript);
    assert(frame.starred or frame.walrus);

    const limit: u32 = @intCast(tokens.len);
    const star_sub_early = frame.variant == .subscript and frame.starred and
        frame.star_position < limit and
        (version == .py38 or version == .py310 or (version == .py39 and frame.elements > 0));

    if (star_sub_early) {
        return .{ .kind = .star, .span = tokens[frame.star_position].span() };
    }

    const star_brace_315 = frame.variant == .brace and frame.starred and version.at_least(.py315);

    if (star_brace_315) {
        if (element_span) |span| return .{ .kind = .star, .span = span };
    }

    return null;
}

pub fn brace_entry_loose_hit(
    tokens: []const Token,
    raw: []const Kind,
    frame: *const expression.Frame,
    element_span: ?Span,
    version: PythonVersion,
) ?MisplacedHit {
    assert(frame.variant == .brace);
    assert(frame.loose);
    assert(tokens.len == raw.len);

    const limit: u32 = @intCast(raw.len);
    const report_colon = !version.at_least(.py315) and frame.colon_position < limit;

    if (report_colon) {
        return .{
            .kind = raw[frame.colon_position],
            .span = tokens[frame.colon_position].span(),
        };
    }

    if (frame.narrowed_star) {
        if (element_span) |span| return .{ .kind = .star_star, .span = span };
        return null;
    }

    const prefix_315 = frame.dictionary and frame.colon_position < limit and
        (raw[frame.colon_position] == .not_keyword or raw[frame.colon_position] == .lambda_keyword);
    const report_star = !prefix_315 and frame.star_position < limit;

    if (report_star) {
        return .{ .kind = .star_star, .span = tokens[frame.star_position].span() };
    }

    return null;
}

pub fn comma_loose_paren_hit(
    tokens: []const Token,
    raw: []const Kind,
    frame: *const expression.Frame,
    version: PythonVersion,
) ?MisplacedHit {
    assert(frame.variant == .paren);
    assert(frame.loose);
    assert(tokens.len == raw.len);

    const limit: u32 = @intCast(raw.len);
    const report_colon = version.at_least(.py310) and
        !version.at_least(.py315) and frame.colon_position < limit;

    if (report_colon) {
        return .{
            .kind = raw[frame.colon_position],
            .span = tokens[frame.colon_position].span(),
        };
    }

    return null;
}

pub fn formatted_backtrack_span(
    tokens: []const Token,
    raw: []const Kind,
    frames: []const expression.Frame,
    popped: *const expression.Frame,
    significant_next: u32,
    version: PythonVersion,
) ?Span {
    assert(tokens.len == raw.len);
    assert(frames.len <= expression.depth_max);
    assert(significant_next <= raw.len);

    if (!version.at_least(.py312)) return null;

    const limit: u32 = @intCast(raw.len);

    if (significant_next < limit) {
        if (raw[significant_next] == .error_token) return null;
    }

    if (formatted_backtrack_position(frames, version, limit)) |position| {
        return tokens[position].span();
    }

    const backtrack = popped.variant == .binary or popped.variant == .unary or
        popped.variant == .yield or
        (popped.variant == .conditional and
            (popped.stage == 0 or !version.at_least(.py314)));
    if (!backtrack) return null;
    if (popped.operator_position >= limit) return null;
    if (frames.len == 0) return null;
    if (frames[frames.len - 1].variant != .formatted) return null;
    return tokens[popped.operator_position].span();
}

pub fn in_fstring(frames: []const expression.Frame) bool {
    assert(frames.len <= expression.depth_max);

    for (frames) |frame| {
        const fstr = frame.variant == .joined or frame.variant == .formatted;
        if (fstr) return true;
    }

    return false;
}

pub fn sole_starred(
    events: *const Events,
    values: []const Checkpoint,
    frame: *const expression.Frame,
    seen: u32,
) bool {
    assert(frame.variant == .paren);
    assert(frame.starred);

    if (seen != 1) return false;
    if (frame.values >= values.len) return false;

    const value = values[frame.values];
    if (value.index >= events.count()) return false;

    const outermost = events.outermost(value);
    return outermost == null or outermost == .starred;
}

pub fn target_binary_short_hit(
    events: *const Events,
    tokens: []const Token,
    raw: []const Kind,
    options: struct { frame: *const expression.Frame, owner: *const expression.Frame },
    version: PythonVersion,
) ?MisplacedHit {
    assert(tokens.len == raw.len);
    assert(options.frame.operator_position < raw.len);

    if (options.frame.variant == .unary) {
        const unary_kind = options.frame.kind == .unary_op or options.frame.kind == .await;
        const target_top = options.owner.variant == .top and
            (options.owner.target_op == .del_or_for or options.owner.target_op == .with_as);
        const report_310 = unary_kind and target_top and version.at_least(.py310);

        if (report_310) {
            return .{
                .kind = raw[options.frame.operator_position],
                .span = tokens[options.frame.operator_position].span(),
            };
        }

        return null;
    }

    if (options.frame.variant != .binary) return null;

    if (options.owner.comprehension) {
        if (options.owner.stage == 1) {
            return target_binary_short_comp_hit(events, tokens, raw, options.frame, version);
        }
    }

    if (options.owner.variant != .top) return null;
    if (options.owner.target_op == .none) return null;

    return target_binary_short_top_hit(
        events,
        tokens,
        raw,
        .{ .frame = options.frame, .owner = options.owner },
        version,
    );
}

pub fn comma_hint_span(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    hint_span: Span,
    second_position: u32,
    version: PythonVersion,
) Span {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(hint_span.end() <= source.len);
    assert(second_position < raw.len);

    const start_offset = if (version.at_least(.py315))
        line_start_last(source, hint_span)
    else
        hint_span.offset;

    return .between(.{
        .start = start_offset,
        .stop = scan_expression_end(tokens, raw, second_position),
    });
}

pub fn starred_short_action(
    frames: []const expression.Frame,
    frame: *const expression.Frame,
    content_span: ?Span,
    current: ?Kind,
    version: PythonVersion,
) StarredShortAction {
    assert(frames.len <= expression.depth_max);
    assert(frame.checkpoint != null);

    if (frame.variant != .unary) return .none;
    if (frame.kind != .starred) return .none;

    if (frames.len > 0) {
        const owner = frames[frames.len - 1];
        const in_arguments = owner.variant == .call or owner.variant == .class_arguments;
        const star_call_310 = in_arguments and version == .py310 and owner.elements > 0;

        if (star_call_310) {
            if (content_span) |span| return .{ .record_star = span };
        }

        const star_argument_311 = in_arguments and version.at_least(.py311) and
            (current == .paren_close or current == .comma);

        if (star_argument_311) return .bump_rule;
    }

    const starred_comma = version.at_least(.py311) and
        !version.at_least(.py315) and current == .comma;

    if (starred_comma) return .bump_rule;
    return .none;
}

pub fn narrowed_closer_hit(
    tokens: []const Token,
    raw: []const Kind,
    frames: []const expression.Frame,
    significant_next: u32,
    version: PythonVersion,
) ?MisplacedHit {
    assert(tokens.len == raw.len);
    assert(frames.len > 0);
    assert(significant_next <= raw.len);

    if (version != .py39) return null;
    if (frames[frames.len - 1].variant != .unary) return null;

    const closer = frames[innermost_group_in(frames)].closer;
    if (closer == .error_token) return null;

    const span = matching_closer_span(tokens, raw, significant_next, closer) orelse return null;
    return .{ .kind = closer, .span = span };
}

pub fn comp_target_span(
    tokens: []const Token,
    raw: []const Kind,
    frame: *const expression.Frame,
    base_span: Span,
    value_count: u32,
) Span {
    assert(tokens.len == raw.len);
    assert(frame.elements > 0);
    assert(base_span.length <= std.math.maxInt(u32) - base_span.offset);

    const limit: u32 = @intCast(raw.len);
    const trailing_comma = frame.elements >= 2 and
        value_count == frame.element_values and frame.comma_position < limit;

    if (trailing_comma) {
        const end = token_end_previous(tokens, raw, frame.comma_position);
        if (end > base_span.offset) return .between(.{ .start = base_span.offset, .stop = end });
    }

    return base_span;
}

pub fn all_indent_bytes(bytes: []const u8) bool {
    assert(bytes.len > 0);
    assert(bytes.len <= std.math.maxInt(u32));

    for (bytes) |byte| {
        const indent = byte == ' ' or byte == '\t' or byte == 0x0c;
        if (!indent) return false;
    }

    return true;
}

pub fn comma_hint_eligible(
    frames: []const expression.Frame,
    context: GroupContext,
    version: PythonVersion,
) bool {
    assert(context.base <= context.group);
    assert(context.group < frames.len);

    const frame = frames[context.group];
    const inner_lambda = frame.variant == .lambda and (frame.stage == 1 or frame.stage == 2);
    const inner = inner_lambda or frame.variant == .yield;

    if (inner) {
        if (frame.closer_depth > context.base) {
            return group_allows_comma_hint(&frames[frame.closer_depth - 1], version);
        }

        return frames[context.base].plain;
    }

    const flat = frame.variant == .top or frame.variant == .legacy;
    if (flat) return frame.plain;

    if (!version.at_least(.py315)) {
        const display = frame.variant == .brace or frame.variant == .bracket or
            frame.variant == .paren;
        const later_star = display and frame.elements > 0 and
            context.group + 1 < frames.len and
            frames[context.group + 1].variant == .unary and
            frames[context.group + 1].kind == .starred;
        if (later_star) return false;
    }

    const star_call_311 = version.at_least(.py311) and !version.at_least(.py314) and
        context.group >= 2 and frames[context.group - 1].variant == .unary and
        frames[context.group - 1].kind == .starred and
        (frames[context.group - 2].variant == .call or
            frames[context.group - 2].variant == .class_arguments);
    if (star_call_311) return false;

    return group_allows_comma_hint(&frame, version);
}

pub fn except_mix_hit(
    tokens: []const Token,
    raw: []const Kind,
    mix: ExceptMix,
    version: PythonVersion,
) ?MisplacedHit {
    assert(tokens.len == raw.len);
    assert(mix.except_position < raw.len);
    assert(raw[mix.except_position] == .except_keyword);
    assert(mix.star_position <= raw.len);

    if (version.at_least(.py311)) {
        const end = if (mix.starred)
            tokens[mix.star_position].end()
        else
            tokens[mix.except_position].end();

        return .{
            .kind = .except_keyword,
            .span = .between(.{ .start = tokens[mix.except_position].offset, .stop = end }),
        };
    }

    if (mix.starred) {
        return .{ .kind = .star, .span = tokens[mix.star_position].span() };
    }

    return null;
}

pub fn except_tuple_as_hit(
    tokens: []const Token,
    fault: ExceptTupleAs,
    emitted_end: ?u32,
    version: PythonVersion,
) MisplacedHit {
    assert(fault.comma_position < tokens.len);
    assert(fault.as_position < tokens.len);
    if (emitted_end) |held_end| assert(held_end <= std.math.maxInt(u32));

    if (!version.at_least(.py310)) {
        return .{ .kind = .comma, .span = tokens[fault.comma_position].span() };
    }

    const use_single = fault.extras == 0 or !fault.has_colon;

    if (use_single) {
        if (version.at_least(.py314)) {
            return .{ .kind = .as_keyword, .span = tokens[fault.as_position].span() };
        }

        return .{ .kind = .comma, .span = tokens[fault.comma_position].span() };
    }

    const start = if (fault.span_first) |span|
        span.offset
    else
        tokens[fault.comma_position].offset;
    const end = emitted_end orelse tokens[fault.as_position].end();

    return .{ .kind = .as_keyword, .span = .between(.{ .start = start, .stop = end }) };
}

pub fn async_without_for_group(
    frames: []const expression.Frame,
    context: GroupContext,
    value_count: u32,
    version: PythonVersion,
) ?u32 {
    assert(context.base <= context.group);
    assert(context.group < frames.len);

    var held = context.group;

    for (0..expression.depth_max) |_| {
        if (frames[held].variant != .lambda) break;
        if (frames[held].stage != 1) return null;
        if (held <= context.base) return null;

        held -= 1;

        while (held > context.base) {
            if (frames[held].is_group()) break;

            held -= 1;
        }
    }

    const frame = frames[held];

    assert(held < frames.len);

    if (frame.comprehension) {
        if (frame.stage == 1) return null;
        return held;
    }

    return switch (frame.variant) {
        .brace, .bracket, .paren => blk: {
            if (frame.elements > 0) break :blk null;

            if (frame.variant == .brace) {
                if (frame.keyed) {
                    if (value_count < frame.element_values + 2) break :blk null;
                }
            }

            if (frame.unpacked) {
                if (version.at_least(.py310)) break :blk null;
            } else if (frame.starred) {
                if (version.at_least(.py310)) {
                    if (!version.at_least(.py315)) break :blk null;
                }
            } else {}

            break :blk held;
        },
        .call => blk: {
            if (frame.element_kw) break :blk if (version == .py39) held else null;

            if (frame.starred) {
                const ok = version == .py39 or version.at_least(.py315);
                break :blk if (ok) held else null;
            }

            if (frame.elements > 0) break :blk if (version.at_least(.py310)) null else held;
            break :blk held;
        },
        .class_arguments => if (version.at_least(.py310)) null else held,
        else => null,
    };
}

pub fn has_diag_in_range(
    diagnostics: []const Diagnostic,
    bounds: struct { start: u32, stop: u32 },
) bool {
    assert(bounds.start <= bounds.stop);
    assert(diagnostics.len <= std.math.maxInt(u32));

    for (diagnostics) |diag| {
        if (diag.span.offset >= bounds.start) {
            if (diag.span.offset <= bounds.stop) return true;
        }
    }

    return false;
}

pub fn invalid_walrus_rhs_valid(
    tokens: []const Token,
    raw: []const Kind,
    diagnostics: []const Diagnostic,
    options: struct { diag_before: u32, op_position: u32 },
) bool {
    assert(tokens.len == raw.len);
    assert(options.op_position < raw.len);
    assert(options.diag_before <= diagnostics.len);

    const limit: u32 = @intCast(raw.len);
    const rhs_first = skip_comments(raw, .{ .end = limit, .start = options.op_position + 1 });
    if (rhs_first >= limit) return false;

    const diag_offset = diag_offset_first_after(
        diagnostics[options.diag_before..],
        tokens[options.op_position].offset,
    ) orelse return true;
    if (diag_offset <= tokens[rhs_first].offset) return false;

    return walrus_rhs_has_atom_before(tokens, raw, .{
        .diag_offset = diag_offset,
        .start = rhs_first,
    });
}

fn walrus_rhs_has_atom_before(
    tokens: []const Token,
    raw: []const Kind,
    bounds: struct { diag_offset: u32, start: u32 },
) bool {
    assert(tokens.len == raw.len);
    assert(bounds.start < raw.len);

    const limit: u32 = @intCast(raw.len);
    var depth: u32 = 0;
    var fstr_depth: u32 = 0;
    var position = bounds.start;

    while (position < limit) : (position += 1) {
        if (tokens[position].offset >= bounds.diag_offset) return false;

        const kind = raw[position];
        if (kind == .comment) continue;

        if (fstr_depth > 0) {
            if (!walrus_rhs_step_fstring(kind, &fstr_depth)) continue;
            if (depth == 0) return true;

            continue;
        }

        if (depth > 0) {
            if (walrus_rhs_step_nested(kind, &depth)) return true;

            continue;
        }

        if (kind == .lambda_keyword) {
            position = scan_lambda_colon(raw, .{
                .limit = limit,
                .start = position + 1,
            }) orelse return false;

            continue;
        }

        if (kind == .f_string_start) {
            fstr_depth = 1;

            continue;
        }

        if (is_opener(kind)) {
            depth = 1;

            continue;
        }

        if (is_unary_kind(kind)) continue;

        const atom = kind == .identifier or expression.is_literal(kind);
        return atom;
    }

    return false;
}

fn walrus_rhs_step_fstring(kind: Kind, fstr_depth: *u32) bool {
    assert(kind.is_token());
    assert(fstr_depth.* > 0);

    if (kind == .f_string_start) {
        fstr_depth.* += 1;

        return false;
    }

    if (kind == .f_string_end) {
        fstr_depth.* -= 1;

        return fstr_depth.* == 0;
    }

    return false;
}

fn walrus_rhs_step_nested(kind: Kind, depth: *u32) bool {
    assert(kind.is_token());
    assert(depth.* > 0);

    if (is_opener(kind)) {
        depth.* += 1;

        return false;
    }

    if (is_closer(kind)) {
        depth.* -= 1;

        return depth.* == 0;
    }

    return false;
}

pub fn assign_chain_action(input: *const AssignChainInput) AssignChainAction {
    assert(input.tokens.len == input.raw.len);
    assert(input.range.start <= input.range.end);
    assert(input.range.end <= input.raw.len);
    assert(input.diag_before <= input.diagnostics.len);

    var bad_first: ?Span = null;

    if (!input.exhausted) {
        for (input.targets) |target| {
            if (invalid_target_in_tokens(
                input.tokens,
                input.raw,
                .{ .end = target.last, .start = target.first },
                true,
            )) |span| {
                bad_first = span;

                break;
            }
        }
    }

    const has_diag = input.diagnostics.len > input.diag_before;

    if (!input.version.at_least(.py310)) {
        if (bad_first) |bad| {
            if (has_diag) return .{ .bad = bad };
        }

        return .none;
    }

    const rhs_empty = has_diag and !input.chain_broken and !input.rule_changed and
        rhs_failed_before_value(input.tokens, input.raw, .{
            .diag_offset_first = input.diagnostics[input.diag_before].span.offset,
            .rhs_start = input.rhs_start,
            .statement_end = input.range.end,
        });
    const try_hint = !input.chain_broken and
        (bad_first != null or (rhs_empty and input.targets.len >= 2));

    if (try_hint) {
        if (assign_equal_hint(input.tokens, input.raw, input.range)) |hint| {
            const same = if (bad_first) |bad|
                hint.offset == bad.offset and hint.length == bad.length
            else
                false;
            if (!same) return .{ .hint = hint };
        }
    }

    if (bad_first) |bad| {
        if (has_diag) return .{ .bad = bad };
    }

    return .none;
}

pub fn delete_invalid_target_span(
    tokens: []const Token,
    raw: []const Kind,
    items: []const Extent,
    diag_first: Diagnostic,
    exhausted: bool,
    version: PythonVersion,
) ?Span {
    assert(tokens.len == raw.len);
    assert(version.at_least(.py39));
    assert(diag_first.span.length <= std.math.maxInt(u32) - diag_first.span.offset);

    if (exhausted) return null;

    if (version == .py39) {
        if (diag_first.found) |found| {
            const tokenizer = found == Kind.paren_close.to_u16() or
                found == Kind.bracket_close.to_u16() or
                found == Kind.brace_close.to_u16() or
                found == Kind.error_token.to_u16();
            if (tokenizer) return null;
        }
    }

    for (items) |item| {
        if (invalid_target_in_tokens(
            tokens,
            raw,
            .{ .end = item.last, .start = item.first },
            false,
        )) |span| {
            return span;
        }
    }

    return null;
}

pub fn delete_star_action(
    tokens: []const Token,
    raw: []const Kind,
    item: DeleteItem,
    options: struct { diag_count: u32, rule_count: u32 },
    emitted_end: ?u32,
    version: PythonVersion,
) DeleteStarAction {
    assert(tokens.len == raw.len);
    assert(item.item_start <= raw.len);
    assert(item.diag_before <= options.diag_count);
    if (emitted_end) |held_end| assert(held_end <= std.math.maxInt(u32));

    if (!version.at_least(.py39)) return .none;
    if (item.item_start >= raw.len) return .none;
    if (raw[item.item_start] != .star) return .none;

    if (options.diag_count == item.diag_before) {
        const end = emitted_end orelse tokens[item.item_start].end();
        return .{ .record = .between(.{ .start = tokens[item.item_start].offset, .stop = end }) };
    }

    const truncate_310 = version.at_least(.py310) and options.rule_count == item.rule_before;
    if (truncate_310) return .{ .truncate = tokens[item.item_start].span() };
    return .none;
}

pub fn starred_comp_delim_eligible(
    raw: []const Kind,
    frame: *const expression.Frame,
    version: PythonVersion,
) bool {
    assert(frame.is_group());
    assert(raw.len <= std.math.maxInt(u32));

    return frame.comprehension and frame.stage >= 2 and frame.elements == 0 and
        version.at_least(.py39) and !version.at_least(.py315) and
        frame.star_position_first < raw.len and
        raw[frame.star_position_first] == .star;
}

pub fn bad_assign_target_action(
    tokens: []const Token,
    raw: []const Kind,
    target: BadAssignTarget,
    rule_count: u32,
    version: PythonVersion,
) BadAssignAction {
    assert(tokens.len == raw.len);
    assert(target.operator_position < raw.len);

    const op = target.operator_position;

    if (target.rhs_failed) {
        if (!version.at_least(.py310)) return .none;
        if (rule_count > target.rule_before_rhs) return .none;

        return .{ .truncate = .{
            .diag_cut = target.diag_before_rhs,
            .hit = .{ .kind = raw[op], .span = tokens[op].span() },
        } };
    }

    if (!target.tail_ok) return .none;

    const span = target.target_span orelse tokens[op].span();
    return .{ .ast_38 = .{ .kind = raw[op], .span = span } };
}

pub fn annotated_bad_target_action(
    tokens: []const Token,
    raw: []const Kind,
    target: *const AnnotatedBadTarget,
    rule_count: u32,
    version: PythonVersion,
) BadAssignAction {
    assert(tokens.len == raw.len);
    assert(target.start <= target.colon_position);
    assert(target.colon_position < raw.len);

    if (target.bare_star) {
        const clean_tail = !target.ann_failed and !target.value_failed;

        if (version.at_least(.py39)) {
            return .{ .truncate = .{
                .diag_cut = target.diag_before_ann,
                .hit = .{ .kind = .colon, .span = tokens[target.colon_position].span() },
            } };
        }

        if (clean_tail) {
            return .{ .ast_38 = .{ .kind = .star, .span = tokens[target.start].span() } };
        }

        return .none;
    }

    const chosen: ?Span = if (target.comma_position) |comma_index|
        comma_span_first(tokens, raw, .{ .end = comma_index, .start = target.start })
    else
        target.target_span;
    const tail_ok = version.at_least(.py39) or !target.value_failed;

    return bad_assign_target_action(
        tokens,
        raw,
        .{
            .diag_before_rhs = target.diag_before_ann,
            .operator_position = target.colon_position,
            .rhs_failed = target.ann_failed,
            .rule_before_rhs = target.rule_before_ann,
            .tail_ok = tail_ok,
            .target_span = chosen,
        },
        rule_count,
        version,
    );
}

pub fn invalid_walrus_action(
    tokens: []const Token,
    raw: []const Kind,
    frame: *const expression.Frame,
    diagnostics: []const Diagnostic,
    options: struct { rule_count: u32, value_count: u32 },
    version: PythonVersion,
) InvalidWalrusAction {
    assert(frame.variant == .binary);
    assert(frame.kind == .named_expr);
    assert(frame.loose);
    assert(tokens.len == raw.len);
    assert(frame.colon_position <= diagnostics.len);

    const rhs_missing = options.value_count < frame.values + 2;

    const had_rhs_error = frame.colon_position < diagnostics.len or
        options.rule_count > frame.elements;

    const rhs_issue = rhs_missing or had_rhs_error;

    if (rhs_issue) {
        if (options.rule_count > frame.elements) return .none;

        const rhs_valid = !rhs_missing and invalid_walrus_rhs_valid(tokens, raw, diagnostics, .{
            .diag_before = frame.colon_position,
            .op_position = frame.operator_position,
        });

        if (!rhs_valid) {
            if (version.at_least(.py310)) {
                const eq_span = tokens[frame.operator_position].span();
                return .{ .operator = .{ .diag_cut = frame.colon_position, .span = eq_span } };
            }

            if (rhs_missing) return .expected_expression;
            return .none;
        }
    }

    return .{ .lhs = .{ .diag_cut = frame.colon_position, .rule_next = frame.elements + 1 } };
}

pub fn is_call_argument(frame: *const expression.Frame) bool {
    assert(frame.is_group());
    assert(frame.kind.is_node());

    return frame.variant == .call or (frame.variant == .top and frame.named and frame.plain);
}

pub fn has_parse_diag_in_range(
    diagnostics: []const Diagnostic,
    bounds: struct { start: u32, stop: u32 },
) bool {
    assert(bounds.start <= bounds.stop);
    assert(diagnostics.len <= std.math.maxInt(u32));

    for (diagnostics) |diag| {
        if (diag.detail == recovery.detail_ast_38) continue;

        if (diag.span.offset >= bounds.start) {
            if (diag.span.offset <= bounds.stop) return true;
        }
    }

    return false;
}

pub fn has_valid_expression_prefix(
    tokens: []const Token,
    raw: []const Kind,
    bounds: struct { limit_offset: u32, start: u32 },
) bool {
    assert(tokens.len == raw.len);
    assert(bounds.start <= raw.len);

    const limit: u32 = @intCast(raw.len);
    var position = bounds.start;

    for (0..raw.len + 1) |_| {
        position = skip_comments(raw, .{ .end = limit, .start = position });
        if (position >= limit) return false;
        if (tokens[position].offset >= bounds.limit_offset) return false;

        const kind = raw[position];

        switch (kind) {
            .await_keyword, .minus, .not_keyword, .plus, .tilde => {
                position += 1;

                continue;
            },
            .brace_open, .bracket_open, .paren_open => {
                const close = closer_of(raw, position) orelse return false;
                return tokens[close].offset < bounds.limit_offset;
            },
            .lambda_keyword => {
                const colon_position = scan_lambda_colon(raw, .{
                    .limit = limit,
                    .start = position + 1,
                }) orelse return false;

                if (tokens[colon_position].offset >= bounds.limit_offset) return false;

                position = colon_position + 1;

                continue;
            },
            .f_string_start => {
                const end_position = scan_fstring_end(raw, .{
                    .limit = limit,
                    .start = position,
                }) orelse return false;

                return tokens[end_position].offset < bounds.limit_offset;
            },
            .identifier => return true,
            else => return expression.is_literal(kind),
        }
    }

    return false;
}

fn scan_fstring_end(raw: []const Kind, bounds: struct { limit: u32, start: u32 }) ?u32 {
    assert(bounds.start < bounds.limit);
    assert(bounds.limit <= raw.len);
    assert(raw[bounds.start] == .f_string_start);

    var depth: u32 = 0;

    for (bounds.start..bounds.limit) |index| {
        if (raw[index] == .f_string_start) {
            depth += 1;
        } else if (raw[index] == .f_string_end) {
            depth -= 1;

            if (depth == 0) return @intCast(index);
        } else {}
    }

    return null;
}

pub fn bad_positional_target(
    tokens: []const Token,
    raw: []const Kind,
    argument_start: u32,
    walrus_seen: bool,
    diag_first: Diagnostic,
) ?u32 {
    assert(tokens.len == raw.len);
    assert(argument_start < raw.len);

    if (diag_first.found == Kind.error_token.to_u16()) return null;

    const limit: u32 = @intCast(raw.len);

    if (is_offset_in_fstring(tokens, raw, .{
        .end = limit,
        .offset = diag_first.span.offset,
        .start = argument_start,
    })) {
        return null;
    }

    if (walrus_seen) {
        switch (bad_positional_walrus_target(tokens, raw, .{
            .argument_start = argument_start,
            .diag_offset = diag_first.span.offset,
        })) {
            .none => {},
            .keep => return null,
            .token => |position| return position,
        }
    }

    if (!has_valid_expression_prefix(tokens, raw, .{
        .limit_offset = diag_first.span.offset,
        .start = argument_start,
    })) {
        return argument_start;
    }

    return null;
}

fn bad_positional_walrus_target(
    tokens: []const Token,
    raw: []const Kind,
    options: struct { argument_start: u32, diag_offset: u32 },
) WalrusPositionalTarget {
    assert(tokens.len == raw.len);
    assert(options.argument_start < raw.len);

    if (raw[options.argument_start] != .identifier) return .none;

    const limit: u32 = @intCast(raw.len);
    const next = skip_comments(raw, .{ .end = limit, .start = options.argument_start + 1 });
    if (next >= limit) return .none;
    if (raw[next] != .colon_equal) return .none;

    const rhs_start = skip_comments(raw, .{ .end = limit, .start = next + 1 });

    const rhs_ok = rhs_start < limit and
        has_valid_expression_prefix(tokens, raw, .{
            .limit_offset = options.diag_offset,
            .start = rhs_start,
        });

    if (!rhs_ok) return .{ .token = next };
    return .keep;
}

pub fn comp_for_has_iterable(raw: []const Kind, for_position: u32, closer: Kind) bool {
    assert(for_position < raw.len);
    assert(closer.is_token());

    const after_in = comp_for_in_after(raw, for_position, closer) orelse return false;
    const limit: u32 = @intCast(raw.len);
    const iterator_start = skip_comments(raw, .{ .end = limit, .start = after_in });
    if (iterator_start >= limit) return false;

    const iterator_kind = raw[iterator_start];

    return switch (iterator_kind) {
        .brace_close,
        .bracket_close,
        .colon,
        .comma,
        .dedent,
        .for_keyword,
        .if_keyword,
        .newline,
        .paren_close,
        .semicolon,
        => false,
        else => iterator_kind != closer,
    };
}

fn comp_for_in_after(raw: []const Kind, for_position: u32, closer: Kind) ?u32 {
    assert(for_position < raw.len);
    assert(closer.is_token());

    const limit: u32 = @intCast(raw.len);
    var position = for_position;

    if (raw[position] == .async_keyword) {
        position = skip_comments(raw, .{ .end = limit, .start = position + 1 });
    }

    if (position < limit) {
        if (raw[position] == .for_keyword) position += 1;
    }

    var depth: u32 = 0;
    var has_target = false;

    while (position < limit) : (position += 1) {
        const kind = raw[position];
        if (kind == .comment) continue;

        if (is_opener(kind)) {
            if (depth == 0) has_target = true;

            depth += 1;

            continue;
        }

        if (is_closer(kind)) {
            if (depth == 0) return null;

            depth -= 1;

            continue;
        }

        if (depth > 0) continue;

        if (kind == .in_keyword) {
            if (!has_target) return null;

            const result = position + 1;

            assert(result <= limit);

            return result;
        }

        switch (kind) {
            .dedent, .for_keyword, .if_keyword, .newline, .semicolon => return null,
            else => {
                if (kind == closer) return null;

                has_target = true;
            },
        }
    }

    return null;
}

pub fn clause_check_reports_for(
    frame: *const expression.Frame,
    has_target: bool,
    count: u32,
    version: PythonVersion,
) bool {
    assert(frame.is_group());
    assert(frame.comprehension);

    if (!version.at_least(.py310)) return false;
    if (frame.star_position >= count) return false;

    if (frame.stage == 2) {
        return frame.variant == .call and frame.elements > 0 and
            !frame.keywords and !frame.unpacked;
    }

    if (frame.stage != 1) return false;
    if (!version.at_least(.py313)) return true;
    if (!has_target) return true;

    return switch (frame.variant) {
        .bracket, .call => false,
        .brace => frame.dictionary,
        .paren => true,
        .subscript => blk: {
            if (frame.elements > 0) break :blk false;
            if (version == .py313) break :blk false;

            const star_314 = version == .py314 and frame.star_position_first < count;
            if (star_314) break :blk false;
            break :blk true;
        },
        else => false,
    };
}

pub fn call_star_fail_cut_310(
    tokens: []const Token,
    raw: []const Kind,
    star_position: u32,
    diagnostics: []const Diagnostic,
) ?u32 {
    assert(tokens.len == raw.len);
    assert(star_position < raw.len);
    assert(diagnostics.len <= std.math.maxInt(u32));

    const star_offset = tokens[star_position].offset;
    const limit: u32 = @intCast(raw.len);
    const after_star = skip_comments(raw, .{ .end = limit, .start = star_position + 1 });
    var index_first: ?u32 = null;

    for (diagnostics, 0..) |diag, index| {
        if (diag.span.offset <= star_offset) continue;

        index_first = @intCast(index);

        break;
    }

    const cut = index_first orelse return null;
    const diag = diagnostics[cut];
    if (diag.found == Kind.error_token.to_u16()) return null;

    const failed_direct = after_star >= limit or
        !has_valid_expression_prefix(tokens, raw, .{
            .limit_offset = diag.span.offset,
            .start = after_star,
        });
    if (!failed_direct) return null;
    return cut;
}

pub fn except_mix_outcome(state: ExceptMixState, version: PythonVersion) ExceptMixOutcome {
    assert(version.at_least(.py311));
    if (state.bare_star) assert(!state.listed);

    const valid_header = !state.bare_star and !state.listed and state.has_colon and
        !state.header_error;
    if (valid_header) return .mix;
    if (version.at_least(.py314)) return .star_position;
    if (state.bare_star) return .bare_star;
    if (state.header_error) return .star_position;
    if (state.listed) return .expression_first;
    return .keep;
}

pub fn diagnostic_merge(
    source: []const u8,
    options: *const struct { existing: Diagnostic, pushed: Diagnostic },
) DiagnosticMerge {
    assert(options.existing.span.end() <= source.len);
    assert(options.pushed.span.end() <= source.len);

    if (options.existing.span.offset != options.pushed.span.offset) return .append;

    if (options.existing.kind == .expected_block) {
        const indent_error = options.pushed.found == Kind.error_token.to_u16() and
            options.pushed.span.length > 0 and all_indent_bytes(options.pushed.span.text(source));
        if (!indent_error) return .ignore;
    }

    const existing_ast = options.existing.detail == recovery.detail_ast_38;
    const pushed_ast = options.pushed.detail == recovery.detail_ast_38;

    if (existing_ast) {
        if (!pushed_ast) return .replace;
    } else if (pushed_ast) {
        return .ignore;
    } else {}

    if (options.pushed.span.length > options.existing.span.length) return .replace;
    return .ignore;
}

pub fn diagnostic_span_at(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    version: PythonVersion,
    barry_as_flufl: bool,
    position: u32,
    kind: Diagnostic.Kind,
) Span {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(position <= tokens.len);

    const ended = position >= tokens.len;
    const eof_dedent = !ended and raw[position] == .dedent and
        tokens[position].offset == source.len;
    const at_eof = ended or eof_dedent;

    if (at_eof) {
        return eof_comment_span(source, tokens, raw, position, kind) orelse
            recovery.eof_span(source, version);
    }

    return token_diagnostic_span(source, tokens, raw, version, barry_as_flufl, position);
}

pub fn invalid_equal_action(context: *const InvalidEqualContext) InvalidEqualAction {
    assert(context.frame.variant == .binary);
    assert(context.frame.token == .equal);
    assert(context.tokens.len == context.raw.len);

    const frame = context.frame;
    const eq_span = context.tokens[frame.operator_position].span();
    const had_rhs_error = frame.colon_position < context.diagnostics.len or
        context.rule_count > frame.elements;
    var diag_cut: u32 = @intCast(context.diagnostics.len);
    var rule_base = context.rule_count;

    if (had_rhs_error) {
        const rhs_valid = invalid_equal_rhs_valid(
            context.tokens,
            context.raw,
            context.diagnostics,
            .{ .diag_before = frame.colon_position, .eq_position = frame.operator_position },
            context.rule_count > frame.elements,
        );

        if (!rhs_valid) {
            if (context.rule_count > frame.elements) return .none;
            return .{ .record_equal = .{
                .bump_rule = false,
                .diag_cut = frame.colon_position,
                .span = eq_span,
            } };
        }

        diag_cut = frame.colon_position;
        rule_base = frame.elements;
    }

    if (context.value_count < frame.values + 2) {
        return .{ .record_equal = .{ .bump_rule = false, .diag_cut = diag_cut, .span = eq_span } };
    }

    const chained_equal = !frame.starred and context.at_chained;

    if (chained_equal) {
        return .{ .record_equal = .{ .bump_rule = true, .diag_cut = diag_cut, .span = eq_span } };
    }

    const end_previous = token_end_previous(context.tokens, context.raw, frame.operator_position);
    const lhs_end = @max(context.lhs_start, end_previous);
    const rhs_end = context.emitted_end orelse eq_span.end();
    const full_span = frame.starred or frame.named;
    const stop = if (full_span) rhs_end else lhs_end;

    return .{ .record_span = .{
        .diag_cut = diag_cut,
        .rule_next = rule_base + 1,
        .span = .between(.{ .start = context.lhs_start, .stop = stop }),
    } };
}

pub fn bare_generator_should_finish(context: *const BareGenContext) bool {
    assert(context.source.len <= std.math.maxInt(u32));
    assert(context.tokens.len == context.raw.len);
    assert(context.frame.variant == .call);
    assert(context.rest_end <= context.raw.len);

    const frame = context.frame;
    const diag_after = frame.signature.bare_position;
    const limit: u32 = @intCast(context.raw.len);
    const rest_start = skip_comments(context.raw, .{ .end = limit, .start = frame.colon_position });

    if (has_tokenizer_diag_from(context.diagnostics, diag_after)) return false;

    if (rest_start < context.rest_end) {
        if (parse_literals.juxta_literal_fault(
            context.source,
            context.tokens,
            context.raw,
            .{ .end = context.rest_end, .start = rest_start },
            context.version,
        ) != null) return false;
    }

    if (context.version.at_least(.py310)) {
        const rule_after = frame.signature.position_first;

        if (context.rule_count > rule_after) {
            const drop_comma = !context.version.at_least(.py312) and
                context.rule_count == rule_after + 1 and
                bare_generator_has_comma_only(context.diagnostics, diag_after, 3);
            if (!drop_comma) return false;
        }
    }

    return true;
}

pub fn prefix_not_rejected_hit(
    tokens: []const Token,
    raw: []const Kind,
    frames: []const expression.Frame,
    not_position: u32,
    version: PythonVersion,
) ?PrefixNotHit {
    assert(tokens.len == raw.len);
    assert(frames.len > 0);
    assert(not_position < raw.len);

    const top = frames[frames.len - 1];
    const limit: u32 = @intCast(raw.len);

    if (version.at_least(.py313)) {
        const is_not_after_op = (top.variant == .binary and top.kind == .bin_op) or
            (top.variant == .unary and top.kind == .unary_op and
                top.power == expression.power_sign);
        if (!is_not_after_op) return null;

        const end = scan_expression_end(tokens, raw, not_position);

        return .{
            .bump_rule = true,
            .kind = .not_keyword,
            .short_op = null,
            .span = .between(.{ .start = tokens[not_position].offset, .stop = end }),
        };
    }

    const short_target = version.at_least(.py310) and top.variant == .binary and
        frames.len >= 2 and top.operator_position < limit;
    if (!short_target) return null;

    const owner = frames[frames.len - 2];
    const target_owner = owner.variant == .top and owner.target_op != .none;
    if (!target_owner) return null;

    return .{
        .bump_rule = false,
        .kind = raw[top.operator_position],
        .short_op = top.operator_position,
        .span = tokens[top.operator_position].span(),
    };
}

pub fn attribute_error_hit(
    source: []const u8,
    frames: []const expression.Frame,
    before_dot: ?Span,
    options: struct { count: u32, dot_position: u32, group: u32 },
    version: PythonVersion,
) AttributeErrorHit {
    assert(source.len <= std.math.maxInt(u32));
    assert(options.group < frames.len);
    assert(options.dot_position < options.count);
    if (before_dot) |span| assert(span.end() <= source.len);

    const frame = frames[options.group];

    const dictionary_key = version.at_least(.py310) and frame.variant == .brace and
        frame.dictionary and
        !frame.keyed and !frame.starred and !frame.comprehension;

    if (dictionary_key) {
        if (before_dot) |span| {
            const offset = character_offset_last(source, span);
            return .{ .literal = .{ .kind = .colon, .span = .{ .offset = offset, .length = 0 } } };
        }

        return .expected_identifier;
    }

    if (version.at_least(.py312)) {
        if (formatted_backtrack_paren(frames, version, options.count)) |paren_position| {
            return .{ .token = paren_position };
        }

        if (frame.variant == .formatted) return .{ .token = options.dot_position };
    }

    return .expected_identifier;
}

pub fn brace_entry_action(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    frame: *const expression.Frame,
    element_span: ?Span,
    value_count: u32,
    version: PythonVersion,
) BraceEntryAction {
    assert(source.len <= std.math.maxInt(u32));
    assert(frame.variant == .brace);
    assert(tokens.len == raw.len);
    if (element_span) |span| assert(span.end() <= source.len);

    if (frame.keyed) {
        const owed: u32 = if (frame.starred) 1 else 2;
        if (value_count >= frame.element_values + owed) return .none;

        const limit: u32 = @intCast(raw.len);

        const after_position = if (frame.colon_position < limit)
            skip_comments(raw, .{ .end = limit, .start = frame.colon_position + 1 })
        else
            limit;
        const after_colon: ?Kind = if (after_position < limit) raw[after_position] else null;
        const colon_empty = after_colon == .brace_close or after_colon == .comma;
        const report_colon = !frame.starred and version.at_least(.py310) and colon_empty;

        if (report_colon) return .{ .record_colon = tokens[frame.colon_position].span() };
        return .expected_expression;
    }

    if (value_count == frame.element_values) return .none;
    if (!frame.dictionary) return .none;

    const report_colon = !frame.starred and version.at_least(.py310);

    if (report_colon) {
        if (element_span) |span| {
            const offset = character_offset_last(source, span);
            return .{ .record_colon = .{ .offset = offset, .length = 0 } };
        }
    }

    return .unexpected_token;
}

pub fn conditional_broken_span(
    tokens: []const Token,
    raw: []const Kind,
    diagnostics: []const Diagnostic,
    frame: *const expression.Frame,
    checkpoint_span: ?Span,
    value_count: u32,
    version: PythonVersion,
) ?Span {
    assert(frame.variant == .conditional);
    assert(tokens.len == raw.len);
    assert(diagnostics.len <= std.math.maxInt(u32));
    if (checkpoint_span) |span| assert(span.length <= std.math.maxInt(u32) - span.offset);

    const limit: u32 = @intCast(raw.len);
    if (!version.at_least(.py310)) return null;
    if (frame.plain) return null;
    if (frame.operator_position >= limit) return null;
    if (value_count < frame.values + 2) return null;

    const if_offset = tokens[frame.operator_position].offset;
    const cond_error = diag_offset_first_after(diagnostics, if_offset) orelse return null;
    const cond_start = skip_comments(raw, .{ .end = limit, .start = frame.operator_position + 1 });

    const prefix_end = valid_disjunction_prefix(tokens, raw, .{
        .limit_offset = cond_error,
        .start = cond_start,
    }) orelse
        return null;
    const start = if (checkpoint_span) |span| span.offset else if_offset;

    return .between(.{ .start = start, .stop = prefix_end });
}

pub fn conversion_action(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    bang: Span,
    position_next: u32,
    version: PythonVersion,
) ConversionAction {
    assert(tokens.len == raw.len);
    assert(bang.end() <= source.len);
    assert(position_next <= raw.len);

    const limit: u32 = @intCast(raw.len);
    if (position_next >= limit) return .unexpected_token;

    const token = tokens[position_next];
    const kind = raw[position_next];

    if (token.offset > bang.end()) {
        if (kind == .brace_close) return .unexpected_token;

        const consume = kind == .identifier or kind == .error_token;

        return .{ .record_between = .{
            .bump = consume,
            .kind = kind,
            .span = .between(.{ .start = bang.offset, .stop = token.end() }),
        } };
    }

    if (kind != .identifier) {
        const single_digit = kind == .error_token and token.length == 1 and
            std.ascii.isDigit(source[token.offset]);

        if (single_digit) {
            return .{ .record_literal = .{ .kind = .number_integer, .span = token.span() } };
        }

        return .unexpected_token;
    }

    var buffer: [identifier.bytes_max]u8 = undefined;
    const text = token.text(source);
    const chosen = if (version.at_least(.py312)) identifier.normalized(text, &buffer) else text;
    const invalid = chosen.len != 1 or std.mem.findScalar(u8, "ars", chosen[0]) == null;
    const is_commented = token.end() < source.len and source[token.end()] == '#';
    const is_refused = is_commented and !version.at_least(.py312);

    if (!invalid) return if (is_refused) .unexpected_token else .bump_and_ok;

    const defer_312 = version.at_least(.py312) and !version.at_least(.py314);

    if (defer_312) {
        const after = skip_comments(raw, .{ .end = limit, .start = position_next + 1 });
        if (!field_has_closer(raw, after)) return .bump_and_ok;
    }

    return .{ .record_between = .{ .bump = true, .kind = .identifier, .span = token.span() } };
}

pub fn short_conditional_action(context: *const ShortCondContext) ShortCondAction {
    assert(context.tokens.len == context.raw.len);
    assert(context.significant_position <= context.raw.len);
    assert(context.diagnostics.len <= std.math.maxInt(u32));
    if (context.checkpoint_span) |span| assert(span.end() <= context.source_length);
    if (context.emitted_end) |end| assert(end <= context.source_length);

    const frame = context.frame;
    const short_conditional = frame.variant == .conditional and frame.stage == 0 and
        !frame.plain and context.value_count >= frame.values + 2 and !context.at_colon;
    if (!short_conditional) return .none;

    const limit: u32 = @intCast(context.raw.len);
    const keyed_early = frame.keyed and !context.version.at_least(.py315) and
        frame.star_position < limit;

    if (keyed_early) {
        return .{ .record = .{
            .bump_rule = false,
            .span = context.tokens[frame.star_position].span(),
        } };
    }

    if (!context.version.at_least(.py310)) return .none;

    if (frame.operator_position < limit) {
        if (cond_diag_blocks_short(
            context.diagnostics,
            context.tokens,
            context.raw,
            frame.operator_position,
        )) return .stop;
    }

    const start = if (context.checkpoint_span) |span|
        span.offset
    else if (context.significant_position < limit)
        context.tokens[context.significant_position].offset
    else
        context.source_length;
    const end = context.emitted_end orelse start;

    return .{ .record = .{
        .bump_rule = true,
        .span = .between(.{ .start = start, .stop = end }),
    } };
}

pub fn comp_for_misplaced_action(
    raw: []const Kind,
    frame: *const expression.Frame,
    for_position: u32,
    has_in: bool,
    version: PythonVersion,
) CompForMisplaced {
    assert(frame.is_group());
    assert(for_position < raw.len);

    if (!comprehension_misplaced(frame, version)) return .none;
    if (frame.variant == .formatted) return .unexpected;

    const call_kw_unpack = frame.variant == .call and (frame.element_kw or frame.unpacked);
    const sub_star_no_in = frame.variant == .subscript and frame.elements == 0 and
        frame.starred and !has_in;

    if (call_kw_unpack) {
        if (version.at_least(.py310)) {
            if (comp_for_has_iterable(raw, for_position, frame.closer)) return .misplaced;
            return .unexpected;
        }
    }

    const report_misplaced = if (sub_star_no_in)
        version == .py38 or version == .py310
    else
        has_in or !version.at_least(.py310) or call_kw_unpack;

    return if (report_misplaced) .misplaced else .none;
}

pub fn walrus_context_allowed(frame: *const expression.Frame, version: PythonVersion) bool {
    assert(frame.is_group());
    assert(@backingInt(version) >= @backingInt(PythonVersion.py38));

    if (frame.starred) return false;

    return switch (frame.variant) {
        .top => frame.named,
        .brace => !frame.comprehension and !frame.keyed and version.at_least(.py39),
        .bracket, .call, .paren => !frame.comprehension,
        .subscript => !frame.slice and version.at_least(.py310),
        else => false,
    };
}

pub fn reduce_frame_owed(frame: *const expression.Frame) u32 {
    assert(frame.kind.is_node());
    assert(frame.values <= expression.value_count_max);

    return switch (frame.variant) {
        .binary => 2,
        .conditional => 3,
        .keyword, .unary => 1,
        .yield => @intFromBool(frame.kind == .yield_from),
        else => 0,
    };
}

pub fn is_soft_juxta_lead(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    bounds: struct { gap_position: u32, start: u32 },
    version: PythonVersion,
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len == raw.len);
    assert(bounds.gap_position <= raw.len);

    if (bounds.start >= bounds.gap_position) return false;
    if (raw[bounds.start] != .identifier) return false;

    const limit: u32 = @intCast(raw.len);

    if (skip_comments(raw, .{ .end = limit, .start = bounds.start + 1 }) != bounds.gap_position) {
        return false;
    }

    return is_soft_keyword_for_version(version, tokens[bounds.start].text(source));
}

pub fn juxta_310_action(context: *const Juxta310Context) Juxta310Action {
    assert(context.tokens.len == context.raw.len);
    assert(context.diag_tail <= context.diagnostics.len);
    assert(context.gap_position <= context.tail_end);
    assert(context.tail_end <= context.raw.len);

    var should_truncate = false;

    if (context.diagnostics.len > context.diag_tail) {
        if (context.soft_lead) {
            if (context.rule_changed) return .none;
        }

        const diag_offset = context.diagnostics[context.diag_tail].span.offset;

        const in_fstr = is_offset_in_fstring(context.tokens, context.raw, .{
            .end = context.tail_end,
            .offset = diag_offset,
            .start = context.gap_position,
        });

        if (in_fstr) {
            if (!context.version.at_least(.py312)) return .none;
            if (!context.rule_changed) return .none;
        }

        should_truncate = true;
    }

    if (parse_literals.juxta_literal_fault(
        context.source,
        context.tokens,
        context.raw,
        .{ .end = context.tail_end, .start = context.gap_position },
        context.version,
    )) |fault| {
        return switch (fault) {
            .deferred => .none,
            .span_314 => |span| .{ .record_span_314 = .{
                .span = span,
                .truncate = should_truncate,
            } },
        };
    }

    return .{ .record_gap = .{ .truncate = should_truncate } };
}

pub fn for_header_missing_in_action(context: *const ForMissingInContext) ForMissingInAction {
    assert(context.tokens.len == context.raw.len);
    assert(context.target_start <= context.target_end);
    assert(context.target_end <= context.raw.len);

    const check_invalid = context.version.at_least(.py39) and
        !context.rule_changed and !context.exhausted;

    if (check_invalid) {
        const range_end = if (context.diagnostics.len > context.diag_before)
            target_prefix_before_offset(
                context.tokens,
                context.raw,
                .{ .end = context.target_end, .start = context.target_start },
                context.diagnostics[context.diag_before].span.offset,
            )
        else
            context.target_end;

        if (range_end > context.target_start) {
            if (invalid_target_in_tokens(
                context.tokens,
                context.raw,
                .{ .end = range_end, .start = context.target_start },
                true,
            )) |span| return .{ .invalid_target = span };
        }
    }

    if (context.version == .py39) {
        if (for_header_39_span(context.tokens, context.raw, context.significant_next)) |hit| {
            return .{ .py39_hit = hit };
        }
    }

    return .expected_in;
}

pub fn legacy_chain_blocked(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    options: struct { tail_end: u32, tail_start: u32 },
    version: PythonVersion,
) bool {
    assert(tokens.len == raw.len);
    assert(options.tail_start <= options.tail_end);
    assert(options.tail_end <= raw.len);

    if (parse_literals.juxta_literal_fault(
        source,
        tokens,
        raw,
        .{ .end = options.tail_end, .start = options.tail_start },
        version,
    ) != null) return true;

    return parse_literals.has_unclosed_fstring_in(raw, .{
        .end = options.tail_end,
        .start = options.tail_start,
    });
}

pub fn legacy_sign_expression_valid(
    source: []const u8,
    tokens: []const Token,
    raw: []const Kind,
    token_first: u32,
) bool {
    assert(tokens.len == raw.len);
    assert(token_first < raw.len);

    if (!is_legacy_name(source, tokens, raw, token_first)) return false;

    const limit: u32 = @intCast(raw.len);
    const after = skip_comments(raw, .{ .end = limit, .start = token_first + 1 });
    if (after >= limit) return false;
    return raw[after] == .minus or raw[after] == .plus or raw[after] == .star;
}

pub fn except_as_after_expression(
    raw: []const Kind,
    options: struct { at_colon: bool, started_name: bool },
    start_position: u32,
    unwrapped: ?Span,
) ExceptAsAction {
    assert(start_position < raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    if (options.at_colon) {
        if (unwrapped) |span| return .{ .literal = span };
        return .expected_identifier;
    }

    if (options.started_name) {
        const limit: u32 = @intCast(raw.len);
        const after_name = skip_comments(raw, .{ .end = limit, .start = start_position + 1 });
        if (after_name < limit) return .{ .token = after_name };
    }

    return .{ .token = start_position };
}

pub fn type_parameter_comma_hint(
    tokens: []const Token,
    raw: []const Kind,
    options: struct { parameter_start: u32, position_next: u32 },
    diag_unchanged: bool,
) ?MisplacedHit {
    assert(tokens.len == raw.len);
    assert(options.parameter_start < raw.len);

    if (!diag_unchanged) return null;
    if (options.position_next >= raw.len) return null;

    const kind = raw[options.position_next];
    if (kind == .bracket_close) return null;
    if (!is_comma_hint_operand(kind)) return null;

    const end = scan_expression_end(tokens, raw, options.position_next);

    return .{
        .kind = kind,
        .span = .between(.{ .start = tokens[options.parameter_start].offset, .stop = end }),
    };
}

pub fn type_parameter_record_default(
    tokens: []const Token,
    result: *TypeParamsResult,
    default: *const TypeParamDefault,
) void {
    assert(default.parameter_start <= default.equal_position);
    assert(default.equal_position < tokens.len);

    if (result.default_equal_first == null) {
        result.default_equal_first = tokens[default.equal_position].span();
    }

    const check_subscript = default.value_ok and !default.has_bound and
        result.subscript_equal_first == null;
    if (!check_subscript) return;

    const subscript_like = default.kind == .type_var or
        (default.kind == .type_var_tuple and !default.value_is_star);
    if (!subscript_like) return;

    const end = default.emitted_end orelse tokens[default.equal_position].end();

    result.subscript_equal_first = .between(.{
        .start = tokens[default.parameter_start].offset,
        .stop = end,
    });
}

pub fn legacy_dictionary_key_offset(
    source: []const u8,
    events: *const Events,
    tokens: []const Token,
    frames: []const expression.Frame,
) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(frames.len <= expression.depth_max);

    if (frames.len == 0) return null;

    const parent = frames[frames.len - 1];
    const dictionary_key = parent.variant == .brace and parent.dictionary and
        !parent.keyed and !parent.starred and !parent.comprehension;
    if (!dictionary_key) return null;

    const checkpoint = parent.element orelse return null;
    const extent = checkpoint_token_range(events, checkpoint) orelse return null;
    const span: Span = .between(.{
        .start = tokens[extent.first].offset,
        .stop = tokens[extent.last].end(),
    });
    return character_offset_last(source, span);
}

pub fn positional_after_keyword_span(
    tokens: []const Token,
    raw: []const Kind,
    options: struct { significant_next: u32, source_length: u32 },
    version: PythonVersion,
) ?Span {
    assert(tokens.len == raw.len);
    assert(options.significant_next <= raw.len);

    const found = matching_closer_span(tokens, raw, options.significant_next, .paren_close) orelse
        return null;
    const nonempty = version.at_least(.py310) and found.offset < options.source_length;
    const length: u32 = if (nonempty) 1 else 0;

    return .{ .offset = found.offset, .length = length };
}

pub fn comprehension_misplaced_from_events(context: *const MisplacedEventsContext) ?MisplacedHit {
    assert(context.frame.is_group());
    assert(context.tokens.len == context.raw.len);
    assert(context.position <= context.raw.len);
    assert(context.significant_next <= context.raw.len);
    assert(context.value_count <= expression.value_count_max);

    const frame = context.frame;
    const content_span: ?Span = if (frame.content) |checkpoint| blk: {
        const extent = checkpoint_token_range(context.events, checkpoint) orelse break :blk null;
        break :blk .between(.{
            .start = context.tokens[extent.first].offset,
            .stop = context.tokens[extent.last].end(),
        });
    } else null;
    const element_span: ?Span = if (frame.element) |checkpoint| blk: {
        const extent = checkpoint_token_range(context.events, checkpoint) orelse break :blk null;
        break :blk .between(.{
            .start = context.tokens[extent.first].offset,
            .stop = context.tokens[extent.last].end(),
        });
    } else null;
    const has_comp = frame.elements > 0 and content_span != null;
    const comp_span: ?Span = if (has_comp)
        comp_target_span(context.tokens, context.raw, frame, content_span.?, context.value_count)
    else
        null;

    return comprehension_misplaced_hit(&.{
        .comp_span = comp_span,
        .content_span = content_span,
        .element_span = element_span,
        .frame = frame,
        .position = context.position,
        .raw = context.raw,
        .significant_next = context.significant_next,
        .source = context.source,
        .tokens = context.tokens,
        .value_count = context.value_count,
        .version = context.version,
    });
}

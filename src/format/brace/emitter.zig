const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Policy = @import("../policy.zig").Policy;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../../syntax.zig").Token;
const brace = @import("../brace.zig");
const edge = @import("edge.zig");
const ir = @import("../ir.zig");
const join = @import("join.zig");
const jsx = @import("jsx.zig");
const print = @import("../print.zig");
const tables = @import("table.zig");
const tern = @import("tern.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");

pub const Emitter = struct {
    added: []const u8 = &.{},
    angle: Span,
    angle_owed: u32 = 0,
    angled: u32 = 0,
    angles: [angle_depth_max]Angle = @splat(Angle.empty),
    arena: *Buffer,
    arrow_chain: ArrowChain = ArrowChain.empty,
    arrow_head: u32 = std.math.maxInt(u32),
    arrowed: bool = false,
    assign_groups: [assign_depth_max]?u32 = @splat(0),
    assign_hug: bool = false,
    cast_wrapped: u32 = std.math.maxInt(u32),
    assigned: [assign_depth_max]Assigned = @splat(Assigned.empty),
    assigns: u32 = 0,
    bar: Span,
    bar_aligned: ?u32 = null,
    bar_parted: bool = false,
    based: u32 = 0,
    binders: [binder_depth_max]Binder = @splat(Binder.empty),
    bindings: [binding_depth_max]Binding = @splat(Binding.empty),
    bound: u32 = 0,
    bound_depth: u32 = 0,
    bound_ring: ?Line = null,
    brackets: *const walk.Brackets,
    breaks: *const walk.Breaks,
    broken: u32 = 0,
    broken_led: u32 = 0,
    broken_line: u32 = 0,
    broken_low: u32 = 0,
    broken_serials: [broken_serial_max]?u32 = @splat(0),
    chain_ends: [wrap_depth_max]u32 = @splat(0),
    chain_owed: u32 = 0,
    chained: bool = false,
    claused: bool = false,
    claused_body: bool = false,
    claused_depth: u32 = 0,
    closed: Frame = Frame.empty,
    closing: Span,
    colons: []const u32 = &.{},
    comma: Span,
    comma_added: ?u32 = null,
    comment_after: ?u32 = null,
    comment_aligned: ?u32 = null,
    comment_broke: ?u32 = null,
    comment_moved: ?CommentMoved = null,
    comment_owed: ?u32 = null,
    commented: bool = false,
    constraint_owed: ?u32 = null,
    constructed: u32 = 0,
    constructs: [brace.nest_depth_max]u32 = @splat(0),
    continued: bool = false,
    count: u32,
    declared: ?u32 = null,
    decorated: ?u32 = null,
    dedents: [assign_depth_max]Dedent = @splat(Dedent.empty),
    depth: u32 = 0,
    depth_exceeded: bool = false,
    document: *ir.Document,
    gaps: *ArrayType(brace.Gap),
    gives: []const u32,
    glued: bool = false,
    guards: [wrap_depth_max]Guard = @splat(Guard.empty),
    hole: Span,
    indent: u32 = 0,
    intersect_group: ?IntersectGroup = null,
    join_stack: *JoinStack,
    jsx: [jsx_depth_max]jsx.Tag = @splat(jsx.Tag.empty),
    jsx_aligned: u32 = std.math.maxInt(u32),
    jsx_commented: u32 = std.math.maxInt(u32),
    jsxed: u32 = 0,
    leds: [line_level_max]u32 = @splat(0),
    levels: u32 = 0,
    line_before: u32 = 0,
    line_first: u32 = 0,
    line_start: bool = true,
    lined: u32 = 0,
    lines: [line_level_max]Line = @splat(Line.empty),
    listed: u32 = 0,
    lists: []const u8,
    macros: []const u32,
    marks: []const u8,
    memos: *Memos,
    nest: [brace.nest_depth_max]Frame = @splat(Frame.empty),
    opaques: []const u32,
    opening: Span,
    options: print.Options,
    origin: []const u8,
    origins: []const u32,
    owed: u32 = 0,
    owing: u32 = 0,
    owns: u32 = 0,
    policy: Policy,
    previous: ?u32 = null,
    printed: u32 = 0,
    resume_at: u32 = 0,
    return_colons: *tern.ReturnColons,
    roles: []const u16,
    semicolon: Span,
    shadow: *print.Shadow,
    shared: u32 = std.math.maxInt(u32),
    soled: u32 = 0,
    soleds: [wrap_depth_max]Soled = @splat(Soled.empty),
    source: []const u8,
    spaced: Span,
    spacing: Span,
    starting: bool = true,
    statements: *edge.StatementScratch,
    structured: bool,
    suppress_space: bool = false,
    suppressed: []const u32 = &.{},
    table: tables.Table = .empty,
    targeted: u32 = 0,
    targets: [targets_depth_max]Targets = @splat(Targets.empty),
    test_aligned: ?u32 = null,
    tokens: []const Token,
    unsettled: *bool,
    type_ended: u32 = 0,
    type_ends: [type_end_max]u32 = @splat(0),
    typed: bool = false,
    typed_depth: u32 = 0,
    union_grouped: u32 = 0,
    union_groups: [unite.union_group_max]UnionGroup = @splat(UnionGroup.empty),
    union_stopped: u32 = 0,
    union_stops: [union_align_max]u32 = @splat(0),
    voided: u32 = 0,
    voided_breaks: u32 = 0,
    wrapped: [wrap_depth_max]Wrapped = @splat(Wrapped.empty),
    wraps_aligned: [wrap_depth_max]u32 = @splat(0),
    wraps_armed: [wrap_depth_max]bool = @splat(true),
    wraps_assigned: [wrap_depth_max]bool = @splat(false),
    wraps_ended: ?u32 = null,
    wraps_heavy: [wrap_depth_max]u32 = @splat(0),
    wraps_indent: [wrap_depth_max]u32 = @splat(0),
    wraps_inner: [wrap_depth_max]u32 = @splat(0),
    wraps_nested: [wrap_depth_max]u8 = @splat(nest_none),
    wraps_owed: u32 = 0,
    wraps_severed: [wrap_depth_max]bool = @splat(false),
    wraps_tested: [wrap_depth_max]bool = @splat(false),
    wraps_width: [wrap_depth_max]u32 = @splat(0),
};

pub const Frame = struct {
    bodied: bool,
    cast_open: ?u32,
    casts: bool,
    claused: Claused,
    close: u32,
    grouped: ?u32,
    held: u32,
    holed: bool,
    hugged: u32,
    indents: bool,
    index: bool,
    inset: u32,
    inside: bool,
    joined: bool,
    kind: Token.Kind,
    level: u32,
    listed: ?u32,
    lists: bool,
    membered: bool,
    open: u32,
    parted: bool,
    returned: bool,
    seated: u32,
    sequenced: ?u32,
    spread: ?Spread,
    valued: Valued,

    pub const empty: Frame = .{
        .bodied = false,
        .cast_open = null,
        .casts = false,
        .claused = Claused.empty,
        .close = 0,
        .grouped = null,
        .held = 0,
        .holed = false,
        .hugged = 0,
        .indents = false,
        .index = false,
        .inset = 0,
        .inside = false,
        .joined = false,
        .kind = .block_start,
        .level = 0,
        .listed = null,
        .lists = false,
        .membered = false,
        .open = 0,
        .parted = false,
        .returned = false,
        .seated = 0,
        .sequenced = null,
        .spread = null,
        .valued = Valued.empty,
    };
};

pub const Spread = enum {
    chain,
    clauses,
    fill,
    members,
};

pub const Wrap = enum {
    argued,
    bodied,
    chained,
    guarded,
    hugged,
    linked,
    membered,
    nested,
    paired,
    parens,
    tagged,
    tagging,
    ternary,
    valued,
};

pub const Bounds = struct { from: u32, to: u32 };
pub const Cursor = struct { close: u32, position: u32 };
pub const Extent = struct { head: u32, stop: u32 };
pub const Pair = struct { close: u32, open: u32 };
pub const Prior = struct { position: u32, prior: u32 };
pub const Range = struct { end: u32, start: u32 };
pub const Step = struct { position: u32, previous: u32 };

pub const Angle = struct {
    close: u32,
    depth: u32,
    nest: u32,
    open: u32,
    commas: bool,
    trailed: bool,
    headed: bool,

    pub const empty: Angle = .{
        .close = 0,
        .depth = 0,
        .nest = 0,
        .open = 0,
        .commas = false,
        .trailed = false,
        .headed = false,
    };
};

pub const ArrowChain = struct {
    tail: u32,
    close: u32,
    end: u32,
    depth: u32,
    expand: bool,
    headed: bool,
    indented: bool,

    pub const empty: ArrowChain = .{
        .tail = std.math.maxInt(u32),
        .close = std.math.maxInt(u32),
        .end = std.math.maxInt(u32),
        .depth = 0,
        .expand = false,
        .headed = false,
        .indented = false,
    };
};

const Assigned = struct {
    equals: u32,
    close: u32,

    pub const empty: Assigned = .{ .equals = 0, .close = 0 };
};

const Binder = struct {
    stop: u32,
    depth: u32,
    start: u32,
    valued: bool,

    pub const empty: Binder = .{ .stop = 0, .depth = 0, .start = 0, .valued = false };
};

pub const Binding = struct {
    tier: u32,
    level: u32,

    pub const empty: Binding = .{ .tier = 0, .level = 0 };
};

const Claused = struct {
    held: bool,
    depth: u32,
    bodied: bool,

    pub const empty: Claused = .{ .held = false, .depth = 0, .bodied = false };
};

const CommentMoved = struct {
    comment: u32,
    open: u32,
};

const Dedent = struct {
    dedent: u32,
    depth: u32,
    equals: u32,
    filled: bool,

    pub const empty: Dedent = .{ .dedent = 0, .depth = 0, .equals = 0, .filled = false };
};

pub const Guard = struct {
    active: bool,
    index: u32,
    depth: u32,

    pub const empty: Guard = .{ .active = false, .index = 0, .depth = 0 };
};

const IntersectGroup = struct {
    stop: u32,
    depth: u32,
    angles: u32,
    indented: bool,
    lined: bool,
};

pub const JoinStack = struct {
    cycled: [join.frame_max]bool,
    evaluating: bool,
    frames: [join.frame_max]join.Frame,

    pub fn init(stack: *JoinStack) void {
        stack.cycled = @splat(false);
        stack.evaluating = false;

        assert(!stack.evaluating);
        assert(stack.frames.len == join.frame_max);
    }
};

pub const Line = struct {
    start: u32,
    level: u32,

    pub const empty: Line = .{ .start = 0, .level = 0 };
};

const LinedEntry = struct {
    line_first: u32,
    lined: u32,
    memo: MemoEntry,
    newest: Line,
    printed: u32,
};

pub const Memo = enum {
    angle_close,
    argued_commented,
    argument_end,
    bodied_brace,
    body_parting,
    braced_head,
    branched_last,
    calling,
    calling_named,
    chain_calls,
    chain_composed,
    chain_head,
    chain_headline,
    chain_last,
    chain_note,
    chain_rank,
    chain_start,
    chain_stop,
    classed_head,
    comparing,
    condition_rank,
    declared_word,
    defined,
    element_count,
    extends_tests,
    flat_width,
    frame_commented,
    headed,
    header_width,
    leads_a_block,
    listed,
    listed_admitted,
    listed_count,
    member_cast,
    member_casted,
    member_last,
    paren_grouped,
    probed,
    sequence_paren,
    sequence_signed,
    spread_item,
    statement_head,
    statement_word,
    streamed,
    ternary_within,
    trailed_comma,
    tupled_sole,
    union_arrowed,
    union_conditional,
    union_expanded,
    union_open,
    union_tuple_grouping,
    union_typed,
    union_widest,
    valued_brace,
    welded,
    wrapping_operator,

    fn boolean(memo: Memo) bool {
        return switch (memo) {
            .angle_close,
            .argument_end,
            .body_parting,
            .braced_head,
            .chain_calls,
            .chain_head,
            .chain_headline,
            .chain_last,
            .chain_note,
            .chain_rank,
            .chain_start,
            .chain_stop,
            .condition_rank,
            .declared_word,
            .element_count,
            .flat_width,
            .header_width,
            .listed_count,
            .member_cast,
            .member_casted,
            .member_last,
            .spread_item,
            .statement_head,
            .statement_word,
            .union_open,
            .union_tuple_grouping,
            .union_widest,
            => false,
            .argued_commented,
            .bodied_brace,
            .branched_last,
            .calling,
            .calling_named,
            .chain_composed,
            .classed_head,
            .comparing,
            .defined,
            .extends_tests,
            .frame_commented,
            .headed,
            .leads_a_block,
            .listed,
            .listed_admitted,
            .paren_grouped,
            .probed,
            .sequence_paren,
            .sequence_signed,
            .streamed,
            .ternary_within,
            .trailed_comma,
            .tupled_sole,
            .union_arrowed,
            .union_conditional,
            .union_expanded,
            .union_typed,
            .valued_brace,
            .welded,
            .wrapping_operator,
            => true,
        };
    }

    fn contextual(memo: Memo) bool {
        return switch (memo) {
            .argued_commented,
            .bodied_brace,
            .body_parting,
            .calling,
            .calling_named,
            .chain_composed,
            .chain_head,
            .chain_headline,
            .chain_last,
            .chain_note,
            .chain_rank,
            .chain_start,
            .classed_head,
            .condition_rank,
            .declared_word,
            .defined,
            .headed,
            .listed,
            .listed_admitted,
            .member_cast,
            .member_casted,
            .member_last,
            .paren_grouped,
            .probed,
            .sequence_paren,
            .sequence_signed,
            .spread_item,
            .statement_head,
            .statement_word,
            .ternary_within,
            .trailed_comma,
            .tupled_sole,
            .union_arrowed,
            .union_expanded,
            .union_open,
            .union_tuple_grouping,
            .union_typed,
            .union_widest,
            .wrapping_operator,
            => true,
            .angle_close,
            .argument_end,
            .braced_head,
            .branched_last,
            .chain_calls,
            .chain_stop,
            .comparing,
            .element_count,
            .extends_tests,
            .flat_width,
            .frame_commented,
            .header_width,
            .leads_a_block,
            .listed_count,
            .streamed,
            .union_conditional,
            .valued_brace,
            .welded,
            => false,
        };
    }
};

const MemoContext = struct {
    depth: u32,
    top: u32,
    typed: bool,

    const none: MemoContext = .{ .depth = 0, .top = memo_none, .typed = false };
};

const MemoEntry = struct {
    answer: u32,
    argument: u32,
    depth: u32,
    generation: u32,
    position: u32,
    top: u32,
    typed: bool,
};

pub const RuleStop = enum(u8) {
    block_end,
    block_start,
    close,
    eof,
    semicolon,
};

pub const RuleSpan = struct {
    cursor: u32,
    end: u32,
    kind: RuleStop,
};

pub const RuleCache = struct {
    at_end: u32,
    at_first: u32,
    at_is_at: bool,
    at_start: u32,
    at_valid: bool,
    depth: u32,
    spans: [rule_span_depth_max]RuleSpan,

    pub const empty: RuleCache = .{
        .at_end = 0,
        .at_first = 0,
        .at_is_at = false,
        .at_start = 0,
        .at_valid = false,
        .depth = 0,
        .spans = undefined,
    };
};

pub const LambdaCache = struct {
    depth: u32,
    lambda: bool,
    open: u32,
    prior: ?u32,
    scan: u32,
    valid: bool,

    pub const empty: LambdaCache = .{
        .depth = 0,
        .lambda = false,
        .open = 0,
        .prior = null,
        .scan = 0,
        .valid = false,
    };
};

pub const MemberScanCache = struct {
    depth: u32,
    open: u32,
    position: u32,
    start: u32,
    valid: bool,

    pub const empty: MemberScanCache = .{
        .depth = 0,
        .open = 0,
        .position = 0,
        .start = 0,
        .valid = false,
    };
};

pub const MemberTrailCache = struct {
    allowed: bool,
    depth: u32,
    first: u32,
    head: u32,
    plain: bool,
    stop: u32,
    top_open: u32,
    top_spread: bool,
    typed: bool,
    unbroken: ?u32,
    valid: bool,

    pub const empty: MemberTrailCache = .{
        .allowed = false,
        .depth = 0,
        .first = 0,
        .head = 0,
        .plain = false,
        .stop = 0,
        .top_open = 0,
        .top_spread = false,
        .typed = false,
        .unbroken = null,
        .valid = false,
    };
};

pub const PlainChainCache = struct {
    head: u32,
    stop: u32,
    valid: bool,

    pub const empty: PlainChainCache = .{
        .head = 0,
        .stop = 0,
        .valid = false,
    };
};

pub const BinaryRankCache = struct {
    depth: u32,
    head: u32,
    stop: u32,
    top: u32,
    typed: bool,
    valid: bool,

    pub const empty: BinaryRankCache = .{
        .depth = 0,
        .head = 0,
        .stop = 0,
        .top = memo_none,
        .typed = false,
        .valid = false,
    };
};

pub const BinaryRunCache = struct {
    angles: u32,
    depth: u32,
    has_jumps: bool,
    head: u32,
    stop: u32,
    top: u32,
    valid: bool,

    pub const empty: BinaryRunCache = .{
        .angles = 0,
        .depth = 0,
        .has_jumps = false,
        .head = 0,
        .stop = 0,
        .top = memo_none,
        .valid = false,
    };
};

pub const Targets = struct {
    close: u32,
    fluid: bool,
    lead: u32,
    level: u32,
    open: u32,
    owed: u32,
    parted: bool,
    serial: ?u32,
    trail: u32,

    pub const empty: Targets = .{
        .close = 0,
        .fluid = false,
        .lead = 0,
        .level = 0,
        .open = 0,
        .owed = 0,
        .parted = false,
        .serial = null,
        .trail = 0,
    };
};

pub const TernaryAheadCache = struct {
    angles: u32,
    depth: u32,
    found: ?u32,
    has_jumps: bool,
    jsxed: u32,
    start: u32,
    stop: u32,
    top: u32,
    typed: bool,
    valid: bool,

    pub const empty: TernaryAheadCache = .{
        .angles = 0,
        .depth = 0,
        .found = null,
        .has_jumps = false,
        .jsxed = 0,
        .start = 0,
        .stop = 0,
        .top = memo_none,
        .typed = false,
        .valid = false,
    };
};

pub const TernaryEndCache = struct {
    angles: u32,
    depth: u32,
    end: u32,
    has_jumps: bool,
    held: ?u32,
    start: u32,
    stop: u32,
    top: u32,
    typed: bool,
    valid: bool,

    pub const empty: TernaryEndCache = .{
        .angles = 0,
        .depth = 0,
        .end = 0,
        .has_jumps = false,
        .held = null,
        .start = 0,
        .stop = 0,
        .top = memo_none,
        .typed = false,
        .valid = false,
    };
};

pub const TernaryLinkCache = struct {
    close: u32,
    colon: u32,
    index: u32,
    question: u32,
    scan: u32,
    valid: bool,

    pub const empty: TernaryLinkCache = .{
        .close = 0,
        .colon = 0,
        .index = 0,
        .question = 0,
        .scan = 0,
        .valid = false,
    };
};

pub const UnionBars = struct { braced: bool, first: u32, stop: u32, tested: bool };

pub const UnionCache = struct {
    annotated: bool,
    context: MemoContext,
    found: ?UnionBars,
    head: u32,
    valid: bool,

    pub const empty: UnionCache = .{
        .annotated = false,
        .context = MemoContext.none,
        .found = null,
        .head = 0,
        .valid = false,
    };
};

pub const ValueBranchCache = struct {
    depth: u32,
    end: u32,
    has_jumps: bool,
    owed_max: u32,
    result: ?u32,
    start: u32,
    top: u32,
    valid: bool,

    pub const empty: ValueBranchCache = .{
        .depth = 0,
        .end = 0,
        .has_jumps = false,
        .owed_max = 0,
        .result = null,
        .start = 0,
        .top = memo_none,
        .valid = false,
    };
};

pub const ChainGroups = struct { count: u32, first: u32, second: u32 };

pub const ChainGroupsCache = struct {
    context: MemoContext,
    groups: ChainGroups,
    head: u32,
    stop: u32,
    valid: bool,

    pub const empty: ChainGroupsCache = .{
        .context = MemoContext.none,
        .groups = .{ .count = 0, .first = 0, .second = 0 },
        .head = 0,
        .stop = 0,
        .valid = false,
    };
};

pub const Memos = struct {
    argument_starts: [member_cache_count]MemberScanCache,
    binary_rank_overflow: BinaryRankCache,
    binary_run: BinaryRunCache,
    chain_groups: [chain_groups_cache_count]ChainGroupsCache,
    entries: [memo_count][memo_entry_count]MemoEntry,
    generation: u32,
    lambda: LambdaCache,
    lined: [memo_entry_count]LinedEntry,
    member_heads: [member_cache_count]MemberScanCache,
    member_starts: [member_cache_count]MemberScanCache,
    member_trail: MemberTrailCache,
    plain_chain: PlainChainCache,
    rule: RuleCache,
    ternary_ahead: TernaryAheadCache,
    ternary_end: TernaryEndCache,
    ternary_link: TernaryLinkCache,
    unions: [union_cache_count]UnionCache,
    value_branch: ValueBranchCache,

    pub fn init(memos: *Memos) void {
        memos.argument_starts = @splat(MemberScanCache.empty);
        memos.binary_rank_overflow = BinaryRankCache.empty;
        memos.binary_run = BinaryRunCache.empty;
        memos.chain_groups = @splat(ChainGroupsCache.empty);
        memos.generation = 1;
        memos.lambda = LambdaCache.empty;
        memos.member_heads = @splat(MemberScanCache.empty);
        memos.member_starts = @splat(MemberScanCache.empty);
        memos.member_trail = MemberTrailCache.empty;
        memos.plain_chain = PlainChainCache.empty;
        memos.rule = RuleCache.empty;
        memos.ternary_ahead = TernaryAheadCache.empty;
        memos.ternary_end = TernaryEndCache.empty;
        memos.ternary_link = TernaryLinkCache.empty;
        memos.unions = @splat(UnionCache.empty);
        memos.value_branch = ValueBranchCache.empty;

        for (&memos.entries) |*table| {
            for (table) |*entry| entry.generation = 0;
        }

        for (&memos.lined) |*entry| entry.memo.generation = 0;

        assert(memos.generation > 0);
        assert(memos.entries[0][0].generation != memos.generation);
    }

    pub fn begin(memos: *Memos) void {
        assert(memos.generation > 0);
        assert(memos.generation < std.math.maxInt(u32));

        memos.argument_starts = @splat(MemberScanCache.empty);
        memos.binary_rank_overflow = BinaryRankCache.empty;
        memos.binary_run = BinaryRunCache.empty;
        memos.chain_groups = @splat(ChainGroupsCache.empty);
        memos.generation += 1;
        memos.lambda = LambdaCache.empty;
        memos.member_heads = @splat(MemberScanCache.empty);
        memos.member_starts = @splat(MemberScanCache.empty);
        memos.member_trail = MemberTrailCache.empty;
        memos.plain_chain = PlainChainCache.empty;
        memos.rule = RuleCache.empty;
        memos.ternary_ahead = TernaryAheadCache.empty;
        memos.ternary_end = TernaryEndCache.empty;
        memos.ternary_link = TernaryLinkCache.empty;
        memos.unions = @splat(UnionCache.empty);
        memos.value_branch = ValueBranchCache.empty;
    }
};

const UnionGroup = struct {
    stop: u32,
    depth: u32,
    angles: u32,
    indented: bool,
    head: u32,
    declared: bool,
    aligned: bool,

    pub const empty: UnionGroup = .{
        .stop = 0,
        .depth = 0,
        .angles = 0,
        .indented = false,
        .head = 0,
        .declared = false,
        .aligned = false,
    };
};

pub const Valued = struct {
    keyed: u32,
    shut: u32,
    end: u32,

    pub const empty: Valued = .{ .keyed = 0, .shut = 0, .end = 0 };
};

pub const Wrapped = struct {
    close: u32,
    wrap: Wrap,
    depth: u32,
    floor: u32,
    start: u32,

    pub const empty: Wrapped = .{ .close = 0, .wrap = .parens, .depth = 0, .floor = 0, .start = 0 };
};

pub const Soled = struct {
    close: u32,
    wraps: u32,

    pub const empty: Soled = .{ .close = 0, .wraps = 0 };
};

pub const MemoPoint = struct { value: ?u32 };
pub const UnionPoint = struct { value: ?UnionBars };
pub const member_cache_count: u32 = 4;
const union_cache_count: u32 = 64;
const chain_groups_cache_count: u32 = 16;
pub const access_words: [3][]const u8 = .{ "private", "protected", "public" };
pub const accessor_words: [2][]const u8 = .{ "get", "set" };
pub const angle_close: []const u8 = ">";
pub const angle_depth_max: u32 = 128;
pub const angle_scan_max: u32 = 256;

pub const arm_operands: [10][]const u8 = .{
    "await",
    "delete",
    "false",
    "in",
    "instanceof",
    "new",
    "null",
    "super",
    "this",
    "typeof",
};

pub const assign_depth_max: u32 = 8;
pub const bar_lead: []const u8 = "| ";
pub const binder_depth_max: u32 = 8;
pub const binding_depth_max: u32 = 16;
pub const broken_serial_max: u32 = 256;
pub const case_sole_scan_max: u32 = 64;
pub const class_words: []const []const u8 = &.{"class"};
pub const comma: []const u8 = ",";
pub const declare_heads: []const []const u8 = &.{ "class", "function" };
pub const define_scan_max: u32 = 512;
pub const foreign_words: []const []const u8 = &.{"extern"};
pub const head_scan_max: u32 = 1024;
pub const jsx_depth_max: u32 = 64;
pub const line_level_max: u32 = 256;
pub const list_item_max: u32 = 128;
const memo_count: u32 = @typeInfo(Memo).@"enum".field_names.len;
pub const memo_entry_count: u32 = 1 << 12;
pub const memo_none: u32 = std.math.maxInt(u32);
pub const module_words: []const []const u8 = &.{ "extern", "mod" };
pub const nest_bare: u8 = 4;
pub const nest_chain: u8 = 1;
pub const nest_flat: u8 = 3;
pub const nest_none: u8 = 0;
pub const nest_right: u8 = 2;
pub const paren_close: []const u8 = ")";
pub const paren_open: []const u8 = "(";
pub const paren_spaced: []const u8 = " (";
pub const rule_span_depth_max: u32 = 64;
pub const semicolon: []const u8 = ";";
pub const shadow_back_max: u32 = 256;
pub const space_hole: []const u8 = "{\" \"}";
pub const spaced: []const u8 = " ";

pub const structure_roles: u16 = brace.role_block | brace.role_lambda | brace.role_part |
    brace.role_start;

pub const targets_depth_max: u32 = 128;
pub const type_end_max: u32 = 16;
pub const type_scan_max: u32 = 64;
pub const union_align_max: u32 = 8;
pub const wrap_depth_max: u32 = 16;

comptime {
    assert(binding_depth_max > 0);
    assert(line_level_max > 0);
    assert(std.math.isPowerOfTwo(memo_entry_count));
}

pub fn memo_found(
    emitter: *const Emitter,
    memo: Memo,
    bounds: struct { argument: u32, position: u32 },
) ?u32 {
    assert(bounds.position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(bounds.argument < std.math.maxInt(u32));

    const memos = emitter.memos;
    const entry = &memos.entries[@backingInt(memo)][
        memo_slot(
            .{ .argument = bounds.argument, .position = bounds.position },
        )
    ];
    if (entry.generation != memos.generation) return null;
    if (entry.position != bounds.position) return null;
    if (entry.argument != bounds.argument) return null;

    const context = memo_context(emitter, memo);
    if (entry.depth != context.depth) return null;
    if (entry.top != context.top) return null;
    if (entry.typed != context.typed) return null;
    return entry.answer;
}

pub fn memo_store(
    emitter: *const Emitter,
    memo: Memo,
    bounds: struct { answer: u32, argument: u32, position: u32 },
) void {
    assert(bounds.position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(bounds.argument < std.math.maxInt(u32));
    assert(!memo.boolean() or bounds.answer <= 1);

    const memos = emitter.memos;
    const context = memo_context(emitter, memo);

    memos.entries[@backingInt(memo)][
        memo_slot(
            .{ .argument = bounds.argument, .position = bounds.position },
        )
    ] = .{
        .answer = bounds.answer,
        .argument = bounds.argument,
        .depth = context.depth,
        .generation = memos.generation,
        .position = bounds.position,
        .top = context.top,
        .typed = context.typed,
    };
}

pub fn memo_flag(emitter: *const Emitter, memo: Memo, position: u32) ?bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(memo.boolean());

    const answer =
        memo_found(emitter, memo, .{ .argument = 0, .position = position }) orelse return null;

    return answer == 1;
}

pub fn memo_store_flag(emitter: *const Emitter, memo: Memo, position: u32, answer: bool) void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(memo.boolean());

    memo_store(
        emitter,
        memo,
        .{ .answer = @intFromBool(answer), .argument = 0, .position = position },
    );
}

pub fn memo_option(emitter: *const Emitter, memo: Memo, position: u32) ?MemoPoint {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(!memo.boolean());

    const answer =
        memo_found(emitter, memo, .{ .argument = 0, .position = position }) orelse return null;

    return .{ .value = if (answer == memo_none) null else answer };
}

pub fn memo_store_option(emitter: *const Emitter, memo: Memo, position: u32, answer: ?u32) void {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(!memo.boolean());
    if (answer) |held| assert(held < emitter.count);

    memo_store(
        emitter,
        memo,
        .{ .answer = answer orelse memo_none, .argument = 0, .position = position },
    );
}

pub fn memo_pair_flag(emitter: *const Emitter, memo: Memo, pair: Pair) ?bool {
    assert(pair.open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(memo.boolean());

    const answer =
        memo_found(emitter, memo, .{ .argument = pair.close, .position = pair.open }) orelse
        return null;

    return answer == 1;
}

pub fn memo_store_pair_flag(emitter: *const Emitter, memo: Memo, pair: Pair, answer: bool) void {
    assert(pair.open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(memo.boolean());

    memo_store(
        emitter,
        memo,
        .{ .answer = @intFromBool(answer), .argument = pair.close, .position = pair.open },
    );
}

pub fn memo_pair_count(emitter: *const Emitter, memo: Memo, pair: Pair) ?u32 {
    assert(pair.open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(!memo.boolean());

    return memo_found(emitter, memo, .{ .argument = pair.close, .position = pair.open });
}

pub fn memo_store_pair_count(emitter: *const Emitter, memo: Memo, pair: Pair, answer: u32) void {
    assert(pair.open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);
    assert(!memo.boolean());
    assert(answer < std.math.maxInt(u32));

    memo_store(emitter, memo, .{ .answer = answer, .argument = pair.close, .position = pair.open });
}

fn memo_context(emitter: *const Emitter, memo: Memo) MemoContext {
    assert(emitter.depth <= brace.nest_depth_max);

    if (!memo.contextual()) return MemoContext.none;
    return memo_context_now(emitter);
}

fn memo_context_now(emitter: *const Emitter) MemoContext {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.depth <= emitter.count);

    return .{ .depth = emitter.depth, .top = memo_top(emitter), .typed = emitter.typed };
}

pub fn chain_groups_found(emitter: *const Emitter, extent: Extent) ?ChainGroups {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const cache = &emitter.memos.chain_groups[@rem(extent.head, chain_groups_cache_count)];
    if (!cache.valid) return null;
    if (cache.head != extent.head) return null;
    if (cache.stop != extent.stop) return null;

    const context = memo_context_now(emitter);
    if (cache.context.depth != context.depth) return null;
    if (cache.context.top != context.top) return null;
    if (cache.context.typed != context.typed) return null;
    return cache.groups;
}

pub fn chain_groups_store(emitter: *const Emitter, extent: Extent, groups: ChainGroups) void {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    emitter.memos.chain_groups[@rem(extent.head, chain_groups_cache_count)] = .{
        .context = memo_context_now(emitter),
        .groups = groups,
        .head = extent.head,
        .stop = extent.stop,
        .valid = true,
    };
}

pub fn union_found(emitter: *const Emitter, head: u32, annotated: bool) ?UnionPoint {
    assert(head < emitter.count);
    assert(emitter.memos.generation > 0);

    const cache = &emitter.memos.unions[@rem(head, union_cache_count)];
    if (!cache.valid) return null;
    if (cache.head != head) return null;
    if (cache.annotated != annotated) return null;

    const context = memo_context_now(emitter);
    if (cache.context.depth != context.depth) return null;
    if (cache.context.top != context.top) return null;
    if (cache.context.typed != context.typed) return null;
    return .{ .value = cache.found };
}

pub fn union_store(emitter: *const Emitter, head: u32, annotated: bool, found: ?UnionBars) void {
    assert(head < emitter.count);
    if (found) |held| assert(held.first >= head);

    emitter.memos.unions[@rem(head, union_cache_count)] = .{
        .annotated = annotated,
        .context = memo_context_now(emitter),
        .found = found,
        .head = head,
        .valid = true,
    };
}

pub fn lined_found(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.lined < line_level_max);

    const entry = &emitter.memos.lined[memo_slot(.{ .argument = 0, .position = position })];
    if (entry.memo.generation != emitter.memos.generation) return null;
    if (entry.memo.position != position) return null;
    if (entry.memo.depth != emitter.depth) return null;
    if (entry.memo.top != memo_top(emitter)) return null;
    if (entry.memo.typed != emitter.typed) return null;
    if (entry.printed != emitter.printed) return null;
    if (entry.line_first != emitter.line_first) return null;
    if (entry.lined != emitter.lined) return null;
    if (!std.meta.eql(entry.newest, lined_newest(emitter))) return null;
    return entry.memo.answer;
}

pub fn lined_store(emitter: *const Emitter, bounds: struct { answer: u32, position: u32 }) void {
    assert(bounds.position < emitter.count);
    assert(emitter.lined < line_level_max);
    assert(bounds.answer == memo_none or bounds.answer <= emitter.count);

    emitter.memos.lined[memo_slot(.{ .argument = 0, .position = bounds.position })] = .{
        .line_first = emitter.line_first,
        .lined = emitter.lined,
        .memo = .{
            .answer = bounds.answer,
            .argument = 0,
            .depth = emitter.depth,
            .generation = emitter.memos.generation,
            .position = bounds.position,
            .top = memo_top(emitter),
            .typed = emitter.typed,
        },
        .newest = lined_newest(emitter),
        .printed = emitter.printed,
    };
}

fn lined_newest(emitter: *const Emitter) Line {
    assert(emitter.lined < line_level_max);

    return emitter.lines[(emitter.lined + line_level_max - 1) % line_level_max];
}

pub fn memo_extent(emitter: *const Emitter, memo: Memo, extent: Extent) ?MemoPoint {
    assert(extent.head < emitter.count);
    assert(!memo.boolean());

    const answer = memo_found(
        emitter,
        memo,
        .{ .argument = extent.stop, .position = extent.head },
    ) orelse return null;

    return .{ .value = if (answer == memo_none) null else answer };
}

pub fn memo_store_extent(
    emitter: *const Emitter,
    memo: Memo,
    extent: Extent,
    answer: ?u32,
) void {
    assert(extent.head < emitter.count);
    assert(!memo.boolean());
    if (answer) |held| assert(held < memo_none);

    memo_store(emitter, memo, .{
        .answer = answer orelse memo_none,
        .argument = extent.stop,
        .position = extent.head,
    });
}

fn memo_slot(bounds: struct { argument: u32, position: u32 }) u32 {
    const slot = (bounds.position +% bounds.argument) & (memo_entry_count - 1);

    assert(slot < memo_entry_count);

    return slot;
}

pub fn at_frontier(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const prior = emitter.previous orelse return position == 0;
    if (position == prior) return true;
    if (position < prior) return false;
    return emitter.brackets.visible_after(prior) == position;
}

pub fn memo_top(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return memo_none;

    const top = emitter.nest[emitter.depth - 1].open;

    assert(top < emitter.count);

    return top;
}

pub fn member_scan_find(
    slots: *const [member_cache_count]MemberScanCache,
    bounds: struct { open: u32, position: u32 },
) ?MemberScanCache {
    assert(bounds.open < bounds.position);

    var best: ?MemberScanCache = null;

    for (slots) |slot| {
        if (!slot.valid) continue;
        if (slot.open != bounds.open) continue;
        if (slot.position > bounds.position) continue;

        const better = if (best) |held| slot.position > held.position else true;
        if (better) best = slot;
    }

    if (best) |held| assert(held.position <= bounds.position);

    return best;
}

pub fn member_scan_store(
    slots: *[member_cache_count]MemberScanCache,
    entry: *const MemberScanCache,
) void {
    assert(entry.valid);
    assert(entry.open < entry.position);

    var best_index: ?usize = null;
    var empty_index: ?usize = null;

    for (slots, 0..) |slot, index| {
        if (!slot.valid) {
            if (empty_index == null) empty_index = index;

            continue;
        }

        if (slot.open != entry.open) continue;
        if (slot.position > entry.position) continue;

        const better = if (best_index) |held| slot.position > slots[held].position else true;
        if (better) best_index = index;
    }

    if (best_index) |index| {
        slots[index] = entry.*;

        return;
    }

    if (empty_index) |index| {
        slots[index] = entry.*;

        return;
    }

    var oldest: usize = 0;

    for (slots, 0..) |slot, index| {
        if (slot.position < slots[oldest].position) oldest = index;
    }

    slots[oldest] = entry.*;
}

pub fn wrap_slot_reset(emitter: *Emitter, owed: u32) void {
    assert(owed < wrap_depth_max);
    assert(emitter.wraps_owed <= wrap_depth_max);

    emitter.guards[owed] = Guard.empty;
    emitter.wraps_aligned[owed] = 0;
    emitter.wraps_armed[owed] = true;
    emitter.wraps_assigned[owed] = false;
    emitter.wraps_heavy[owed] = 0;
    emitter.wraps_indent[owed] = 0;
    emitter.wraps_inner[owed] = 0;
    emitter.wraps_nested[owed] = nest_none;
    emitter.wraps_severed[owed] = false;
    emitter.wraps_tested[owed] = false;
    emitter.wraps_width[owed] = 0;
}

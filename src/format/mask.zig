const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Token = @import("../syntax.zig").Token;
const TreeType = @import("../syntax.zig").tree.TreeType;
const frame_depth_max = @import("../syntax.zig").tree.frame_depth_max;
const arrow_body = @import("arrow_body.zig");
const binary_comment = @import("binary_comment.zig");
const blank_packed = @import("blank_packed.zig");
const brace = @import("brace.zig");
const brace_comment = @import("brace_comment.zig");
const cast = @import("cast.zig");
const chain_keep = @import("chain_keep.zig");
const following = walk.following;
const jump_wrap = @import("jump_wrap.zig");
const preceding = walk.preceding;
const solo = @import("solo.zig");
const suppress = @import("suppress.zig");
const tag = @import("tag.zig");
const walk = @import("walk.zig");
const written_after = walk.written_after;
const written_before = walk.written_before;

pub const Terminators = struct {
    added: ArrayType(u8),
    calls: ArrayType(u32),
    closes: ArrayType(u16),
    fresh: ArrayType(u32),
    labels: ArrayType(u8),
    lists: ArrayType(u8),
    marks: ArrayType(u16),
    moves: ArrayType(u8),
    nests: ArrayType(u32),
    opens: ArrayType(u16),
    origins: ArrayType(u32),
    roles: ArrayType(u16),
    source: Buffer,
    suppressed: ArrayType(u32),
    tokens: ArrayType(Token),

    pub const Capacity = struct { element_count_max: u32, scratch_bytes_max: u32 };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Terminators {
        assert(capacity.element_count_max > 0);
        assert(capacity.scratch_bytes_max > 0);

        var added = try ArrayType(u8).init(gpa, capacity.element_count_max);
        errdefer added.deinit(gpa);

        var calls = try ArrayType(u32).init(gpa, capacity.element_count_max);
        errdefer calls.deinit(gpa);

        var closes = try ArrayType(u16).init(gpa, capacity.element_count_max);
        errdefer closes.deinit(gpa);

        var fresh = try ArrayType(u32).init(gpa, capacity.element_count_max);
        errdefer fresh.deinit(gpa);

        var labels = try ArrayType(u8).init(gpa, capacity.element_count_max);
        errdefer labels.deinit(gpa);

        var lists = try ArrayType(u8).init(gpa, capacity.element_count_max);
        errdefer lists.deinit(gpa);

        var marks = try ArrayType(u16).init(gpa, capacity.element_count_max);
        errdefer marks.deinit(gpa);

        var moves = try ArrayType(u8).init(gpa, capacity.element_count_max);
        errdefer moves.deinit(gpa);

        var nests = try ArrayType(u32).init(gpa, capacity.element_count_max);
        errdefer nests.deinit(gpa);

        var opens = try ArrayType(u16).init(gpa, capacity.element_count_max);
        errdefer opens.deinit(gpa);

        var origins = try ArrayType(u32).init(gpa, capacity.element_count_max);
        errdefer origins.deinit(gpa);

        var roles = try ArrayType(u16).init(gpa, capacity.element_count_max);
        errdefer roles.deinit(gpa);

        var source = try Buffer.init(gpa, capacity.scratch_bytes_max);
        errdefer source.deinit(gpa);

        var suppressed_spans = try ArrayType(u32).init(gpa, capacity.element_count_max);
        errdefer suppressed_spans.deinit(gpa);

        const tokens = try ArrayType(Token).init(gpa, capacity.element_count_max);

        return .{
            .added = added,
            .calls = calls,
            .closes = closes,
            .fresh = fresh,
            .labels = labels,
            .lists = lists,
            .marks = marks,
            .moves = moves,
            .nests = nests,
            .opens = opens,
            .origins = origins,
            .roles = roles,
            .source = source,
            .suppressed = suppressed_spans,
            .tokens = tokens,
        };
    }

    pub fn deinit(stream: *Terminators, gpa: std.mem.Allocator) void {
        assert(stream.marks.capacity() == stream.tokens.capacity());
        assert(stream.roles.capacity() == stream.tokens.capacity());

        stream.added.deinit(gpa);
        stream.calls.deinit(gpa);
        stream.closes.deinit(gpa);
        stream.fresh.deinit(gpa);
        stream.labels.deinit(gpa);
        stream.lists.deinit(gpa);
        stream.marks.deinit(gpa);
        stream.moves.deinit(gpa);
        stream.nests.deinit(gpa);
        stream.opens.deinit(gpa);
        stream.origins.deinit(gpa);
        stream.roles.deinit(gpa);
        stream.source.deinit(gpa);
        stream.suppressed.deinit(gpa);
        stream.tokens.deinit(gpa);
        stream.* = undefined;
    }

    pub fn added_slice(stream: *const Terminators) []const u8 {
        assert(stream.added.count() <= stream.added.capacity());
        assert(stream.added.capacity() == stream.tokens.capacity());

        return stream.added.const_slice();
    }

    pub fn labels_slice(stream: *const Terminators) []const u8 {
        assert(stream.labels.count() <= stream.labels.capacity());
        assert(stream.labels.capacity() == stream.tokens.capacity());

        return stream.labels.const_slice();
    }

    pub fn lists_slice(stream: *const Terminators) []const u8 {
        assert(stream.lists.count() <= stream.lists.capacity());
        assert(stream.lists.capacity() == stream.tokens.capacity());

        return stream.lists.const_slice();
    }

    pub fn origins_slice(stream: *const Terminators) []const u32 {
        assert(stream.origins.count() <= stream.origins.capacity());
        assert(stream.origins.capacity() == stream.tokens.capacity());

        return stream.origins.const_slice();
    }

    pub fn roles_slice(stream: *const Terminators) []const u16 {
        assert(stream.roles.count() == stream.tokens.count());
        assert(stream.roles.capacity() == stream.tokens.capacity());

        return stream.roles.const_slice();
    }

    pub fn source_slice(stream: *const Terminators) []const u8 {
        assert(stream.source.count() <= stream.source.capacity());
        assert(stream.source.capacity() > 0);

        return stream.source.const_slice();
    }

    pub fn gaps_settled(stream: *Terminators, gaps: []const Gap) error{Overflow}!void {
        assert(gaps.len > 0);
        assert(gaps.len <= stream.tokens.count());

        stream.gaps_closed(gaps);

        return stream.gaps_opened(gaps);
    }

    fn gaps_closed(stream: *Terminators, gaps: []const Gap) void {
        assert(gaps.len <= stream.tokens.count());
        assert(stream.source.count() <= stream.source.capacity());

        const source = stream.source.bytes[0..stream.source.count()];
        var cursor: u32 = 0;
        var index: usize = 0;
        var written: u32 = 0;

        for (stream.tokens.slice(), 0..) |*token, position| {
            const settles = index < gaps.len and gaps[index].position == position;
            const closes = settles and !gaps[index].opens;
            const until = if (closes) gap_start(source, token.offset) else token.offset;

            assert(until >= cursor);

            std.mem.copyForwards(u8, source[written..], source[cursor..until]);

            written += until - cursor;
            cursor = token.offset;
            token.offset = written;
            index += @intFromBool(settles);
        }

        const tail = source[cursor..];

        std.mem.copyForwards(u8, source[written..], tail);

        assert(index == gaps.len);

        stream.source.truncate(written + @as(u32, @intCast(tail.len)));
    }

    fn gaps_opened(stream: *Terminators, gaps: []const Gap) error{Overflow}!void {
        assert(gaps.len > 0);
        assert(gaps.len <= stream.tokens.count());

        const tokens = stream.tokens.slice();
        var end = stream.source.count();
        var shift: u32 = 0;

        for (gaps) |gap| {
            if (!gap.opens) continue;

            try stream.source.push(" ");

            shift += 1;
        }

        const source = stream.source.bytes[0..stream.source.count()];
        var index = gaps.len;
        var position = tokens.len;

        while (position > 0) {
            position -= 1;

            const start = tokens[position].offset;

            std.mem.copyBackwards(u8, source[start + shift ..], source[start..end]);

            tokens[position].offset = start + shift;
            end = start;

            if (index == 0) continue;
            if (gaps[index - 1].position != position) continue;

            index -= 1;

            if (!gaps[index].opens) continue;

            shift -= 1;
            source[start + shift] = ' ';
        }

        assert(index == 0);
        assert(shift == 0);
    }

    pub fn suppressed_slice(stream: *const Terminators) []const u32 {
        assert(stream.suppressed.count() % 2 == 0);
        assert(stream.suppressed.capacity() == stream.tokens.capacity());

        return stream.suppressed.const_slice();
    }

    pub fn tokens_slice(stream: *const Terminators) []const Token {
        assert(stream.tokens.count() == stream.roles.count());
        assert(stream.tokens.count() <= stream.tokens.capacity());

        return stream.tokens.const_slice();
    }
};

fn gap_start(source: []const u8, offset: u32) u32 {
    assert(offset > 0);
    assert(offset <= source.len);

    const before = std.mem.findLastNone(u8, source[0..offset], " \t") orelse return 0;
    const start: u32 = @intCast(before + 1);

    assert(start <= offset);

    return start;
}

pub const Gap = struct {
    opens: bool,
    position: u32,
};

pub const Chained = enum {
    call,
    member,
    none,
    optional,
    postfix,
    subscript,
    template,
};

pub const Heads = struct {
    bodied: bool,
    braced: bool,
    branch: bool,
    called: bool,
    decorated: bool,
    followed: bool,
    plain: bool,
    single: bool,
    statement: bool,
};

pub const Holed = enum {
    hole,
    listed,
    plain,
};

pub const Initializer = enum {
    head,
    head_second,
    none,
    statement,
};

const Pairs = struct {
    calls: []u32,
    closes: []u16,
    opens: []u16,
};

pub const Patterned = enum {
    array,
    assigned,
    caught,
    container,
    defaulted,
    none,
    object,
    pair,
    parameter,
    parameters,
    rest,
};

pub const Bounds = struct { from: u32, to: u32 };
const Anchor = struct { anchor: u32, close: u32 };
const LoneRange = struct { end: u32, start: u32 };
const Pair = struct { close: u32, open: u32 };

const Marks = struct {
    flags: []u16,
    pairs: *const Pairs,
};

const MovedSource = struct {
    moves: []const u8,
    source: []const u8,
};

const TokenPair = struct {
    operator: Token,
    token: Token,
};

fn SignsType(comptime Kind: type) type {
    assert(@hasDecl(Kind, "category"));
    assert(@hasDecl(Kind, "is_node"));

    return fn (Kind, Kind, []const u8, []const u8, bool) ?bool;
}

pub const Indexed = enum { classed, member, none };

pub fn RulesType(comptime Kind: type) type {
    assert(@hasDecl(Kind, "category"));
    assert(@hasDecl(Kind, "is_node"));

    return struct {
        angles: fn (Kind, Kind) bool,
        arrows: fn (Kind) bool,
        assignments: fn (Kind) bool,
        bodiless: fn (Kind) bool,
        bodies: fn (Kind) bool,
        braced: fn (Kind) bool,
        branches: fn (Kind) bool,
        calls: fn (Kind) bool,
        cases: fn (Kind) bool,
        casts: fn (Kind) bool,
        chains: fn (Kind) Chained,
        defaults: fn (Kind) bool,
        denies: fn (Kind, Kind) bool,
        drops: fn (Kind, Kind, ?Kind, Heads, bool) bool,
        holes: fn (Kind) Holed,
        imports: fn (Kind, Kind) bool,
        indexes: fn (Kind, Kind, Kind) Indexed,
        initializers: fn (Kind) Initializer,
        invokes: fn (Kind) bool,
        jsx: fn (Kind) tag.Jsx,
        jsx_wraps: fn (Kind) bool,
        jumps: fn (Kind, Kind) bool,
        labels: fn (Kind) bool,
        leads: fn (Kind) bool,
        links: fn (Kind) bool,
        lists: fn (Kind) bool,
        members: fn (Kind) bool,
        mixes: fn (Kind) bool,
        names: fn (Kind) bool,
        nests: fn ([]const u8, []const u8, bool) bool,
        opens: fn (Kind) bool,
        operators: fn (Kind) bool,
        owes: fn (Kind, Kind) bool,
        packs: fn (Kind) blank_packed.Packed,
        parameters: fn (Kind) bool,
        parens: fn (Kind) bool,
        passes: fn (Kind) bool,
        patterns: fn (Kind) Patterned,
        prefixes: fn (Kind) bool,
        queries: fn (Kind) bool,
        signs: SignsType(Kind),
        soles: fn (Kind) bool,
        statements: fn (Kind) bool,
        tests: fn (Kind, Kind) ?bool,
        unaries: fn (Kind) bool,
        updates: fn (Kind) bool,
        wraps: fn (Kind, Kind, ?Kind, bool) bool,
    };
}

fn HeadedType(comptime Kind: type) type {
    assert(@hasDecl(Kind, "category"));
    assert(@hasDecl(Kind, "is_node"));

    return struct {
        inner: *const NodeType(Kind),
        moved: bool,
    };
}

fn PlacedType(comptime Kind: type) type {
    assert(@hasDecl(Kind, "category"));
    assert(@hasDecl(Kind, "is_node"));

    return struct {
        node: *const NodeType(Kind),
        inner: *const NodeType(Kind),
        above: *const NodeType(Kind),
    };
}

fn NodeType(comptime Kind: type) type {
    assert(@hasDecl(Kind, "category"));
    assert(@hasDecl(Kind, "is_node"));

    return TreeType(Kind).Node;
}

const MarkPass = struct {
    flags: []u16,
    moves: []u8,
    pairs: Pairs,
    source: []const u8,
    tokens: []const Token,
};

const Writer = struct {
    source: []const u8,
    stream: *Terminators,
    tokens: []const Token,
    written: u32,
};

const end_owed: u16 = 1 << 0;
const end_denied: u16 = 1 << 1;

const emitter_roles: u16 = brace.role_block | brace.role_lambda | brace.role_part |
    brace.role_start | brace.role_tight;

const call_parens = true;
const callee_parens = true;
const callees_new = true;
const calls_after: u32 = 1 << 16;
const callee_wraps = true;
const nests_parens = true;
const loop_tests = true;
const loop_test_walk_max: u32 = 8;
const double_pairs = true;
const statement_parens = true;
const braced_heads = true;
const chain_heads = true;
const chain_head_max: u32 = 8;
const cast_chains = true;
const import_queries = true;
const paren_ancestors = true;
const comment_ends = true;
const statement_walk_max: u32 = 16;
const paren_drops: u16 = 1 << 2;
const operator_runs = true;
const coalesce_parens = true;
const hole_ternaries = true;
const hole_walk_max: u32 = 64;
const hole_depth: u32 = 3;
const opened_types = true;
const comment_enclosed = true;
const lone_parens = true;
const binary_hoists = true;
const paren_comments = true;
const paren_suffixes = true;
const argued_suffixes = true;
const lone_drops = true;
const paren_leads = true;
const leading_ampersands = true;
const separator_comments = true;
const comma_pulls = true;
const bracket_abuts = true;
const unary_abuts = true;
const paren_abuts = true;
const suppressed_statements = true;
const nested_parens = true;
const paren_nest_max: u32 = 8;
const unary_comments = true;
const arrow_pairs = true;
const initializer_parens = true;
const move_leads: u8 = 1;
const move_drops: u8 = 2;
const move_abuts: u8 = 3;
const move_trails: u8 = 4;
const move_opens: u8 = 7;
const move_separates: u8 = 8;
const move_bars: u8 = 9;
const move_hoists: u8 = 10;
const move_hoisted: u8 = 11;
const move_pulls: u8 = 12;
const move_breaks: u8 = 13;
const move_braces: u8 = 14;
const move_after: u8 = 15;
const move_elements: u8 = 16;
const bar_leads = true;
const bar_comment_max: u32 = 16;
const separator_comment_max: u32 = 16;
const else_comments = true;
const jsx_opens: u16 = 1 << 7;
const type_nodes: u16 = 1 << 8;
const name_words: u16 = 1 << 5;
const operator_spaced: u16 = 1 << 6;
const operand_walk_max: u32 = 16;
const block_opens: u16 = 1 << 3;
const block_closes: u16 = 1 << 4;
const block_drops: u16 = 1 << 5;
const arm_ends: u16 = 1 << 9;
const list_lines: u16 = 1 << 10;
const pattern_walk_max: u32 = 64;
const let_walk_max: u32 = 256;
const list_item_max: u32 = 1 << 16;
const mask_close: u8 = 2;
const mask_open: u8 = 3;
pub const mask_comma: u8 = 4;
const tail_scan_max: u32 = 256;
const paren_close = ")";
const paren_open = "(";
const semicolon = ";";
const logical_marks = [_][]const u8{ "&&", "??", "||" };
const declare_words = [_][]const u8{ "const", "let", "var" };

const cast_led_words = [_][]const u8{
    "await",
    "interface",
    "let",
    "module",
    "type",
    "using",
    "yield",
};

const assignment_operators = [_][]const u8{
    "=",
    "+=",
    "-=",
    "*=",
    "/=",
    "%=",
    "**=",
    "<<=",
    ">>=",
    ">>>=",
    "&=",
    "|=",
    "^=",
    "&&=",
    "||=",
    "??=",
    "++",
    "--",
};

const ascii_whitespace = " \t\n\r\x0c";
const none: u32 = std.math.maxInt(u32);

comptime {
    const flags = end_owed | end_denied | paren_drops | block_opens | block_closes | block_drops;
    const roles = jsx_opens | type_nodes | name_words | operator_spaced | arm_ends | list_lines;

    assert(@popCount(flags) == 6);
    assert(@popCount(roles) == 6);
    assert(flags & roles == name_words);
    assert(move_bars > move_separates);
    assert(move_hoists > move_bars);
    assert(move_hoisted > move_hoists);
    assert(move_pulls > move_hoisted);
    assert(calls_after > frame_depth_max);
    assert(mask_open > mask_close);
    assert(mask_comma > mask_open);
}

fn separated_already(tokens: []const Token, flags: []const u16, position: u32) bool {
    assert(position < tokens.len);
    assert(flags.len == tokens.len);

    if (separating(tokens[position])) return true;

    for (position + 1..tokens.len) |scan| {
        const token = tokens[scan];
        const skipped_token = token.kind == .newline or token.length == 0 or token.kind == .comment;
        if (skipped_token) continue;
        if (flags[scan] & block_drops != 0) return false;

        const moved = flags[scan] & paren_drops != 0;
        const stops = moved and token.is_punctuation(.semicolon);
        if (stops) return false;
        if (moved) continue;
        return separating(token);
    }

    return false;
}

fn separating(token: Token) bool {
    assert(token.length <= std.math.maxInt(u32) - token.offset);

    const result = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);

    if (result) assert(token.kind == .punctuation);

    return result;
}

pub fn terminated(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    stream: *Terminators,
) error{Overflow}!void {
    assert(source.len < std.math.maxInt(u32));
    assert(tokens.len < std.math.maxInt(u32));

    try terminated_reset(stream, @intCast(tokens.len));
    try terminated_marks(Kind, tree, source, tokens, rules, stream);

    var writer: Writer = .{
        .source = source,
        .stream = stream,
        .tokens = tokens,
        .written = 0,
    };

    for (0..tokens.len) |index| {
        try terminated_token(&writer, @intCast(index));
    }

    try stream.source.push(source[writer.written..]);
    try labels_marked(Kind, tree, source, tokens, rules, stream);
    patterns_marked(Kind, tree, source, tokens, rules, stream);
    members_marked(Kind, tree, source, tokens, rules, stream);
    elements_marked(Kind, tree, tokens, rules, stream);
    signatures_marked(Kind, tree, source, tokens, rules, stream);
    blank_packed.marked(
        Kind,
        tree.slice(),
        &.{
            .flags = stream.labels.slice(),
            .fresh = stream.fresh.const_slice(),
            .source = source,
            .tokens = tokens,
        },
        rules.packs,
    );
    suppress.resolve(&stream.suppressed, stream.fresh.const_slice());

    assert(stream.tokens.count() == stream.roles.count());
}

fn labels_marked(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    stream: *Terminators,
) error{Overflow}!void {
    assert(source.len <= std.math.maxInt(u32));

    const nodes = tree.slice();
    const fresh = stream.fresh.const_slice();

    assert(fresh.len == tokens.len);
    assert(stream.labels.empty());

    for (0..stream.tokens.count()) |_| {
        try stream.labels.pushed(0);
    }

    const labels = stream.labels.slice();

    for (nodes) |*node| {
        const mark = label_mark(Kind, rules, node.kind);
        if (mark == 0) continue;
        if (node.child_first == none) continue;

        const colon = following(tokens, nodes[node.child_first].token_end) orelse continue;
        if (!walk.eql(tokens[colon].text(source), ":")) continue;
        if (fresh[colon] == none) continue;

        labels[fresh[colon]] |= mark;
    }

    assert(labels.len == stream.tokens.count());
}

fn label_mark(comptime Kind: type, comptime rules: *const RulesType(Kind), kind: Kind) u8 {
    assert(kind.is_node());
    assert(brace.mark_case != brace.mark_label);

    if (rules.cases(kind)) return brace.mark_case;
    if (rules.labels(kind)) return brace.mark_label;
    return 0;
}

fn elements_marked(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    stream: *Terminators,
) void {
    assert(stream.fresh.count() == tokens.len);
    assert(stream.labels.count() == stream.tokens.count());

    const nodes = tree.slice();
    const fresh = stream.fresh.const_slice();
    const labels = stream.labels.slice();
    const moves = stream.moves.const_slice();

    for (nodes) |*node| {
        if (!rules.parens(node.kind)) continue;
        if (node.token_end == 0) continue;
        if (moves[node.token_end - 1] != move_elements) continue;

        for (nodes[node.child_first].token_end..node.token_end) |index| {
            if (tokens[index].kind != .comment) continue;
            if (fresh[index] == none) continue;

            labels[fresh[index]] |= brace.mark_expanded;
        }
    }
}

fn signatures_marked(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    stream: *Terminators,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(stream.fresh.count() == tokens.len);
    assert(stream.labels.count() == stream.roles.count());

    const nodes = tree.slice();
    const fresh = stream.fresh.const_slice();
    const labels = stream.labels.slice();
    const roles = stream.roles.slice();

    for (nodes, 0..) |*node, index| {
        const inner = node.parent != none and node.child_first != none;

        const indexed: Indexed = if (inner)
            rules.indexes(nodes[node.child_first].kind, node.kind, nodes[node.parent].kind)
        else
            .none;

        if (indexed != .none) {
            index_marked(Kind, nodes, node, source, tokens, indexed, stream);

            continue;
        }

        if (!rules.parameters(node.kind)) continue;

        const angle = preceding(tokens, node.token_start) orelse continue;
        if (!walk.eql(tokens[angle].text(source), ">")) continue;

        if (node.parent != none) {
            if (angle < nodes[node.parent].token_start) continue;
        }

        if (signature_unnamed(Kind, nodes, source, tokens, node.parent)) |head| {
            if (fresh[head] != none) roles[fresh[head]] |= brace.role_tight;
        }

        const comment = tokens[node.token_start - 1];
        if (comment.kind != .comment) continue;

        const open = fresh[node.token_start];
        if (open == none) continue;

        roles[open] |= brace.role_tight;

        if (!std.mem.startsWith(u8, comment.text(source), "//")) continue;

        labels[open] |= brace.mark_flush;

        if (node.child_first == none) continue;

        const held = fresh[signature_brace(Kind, nodes, tokens, @intCast(index))];

        if (held != none) labels[held] |= brace.mark_expanded;
    }
}

fn index_marked(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    node: *const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    indexed: Indexed,
    stream: *Terminators,
) void {
    assert(indexed != .none);
    assert(node.child_first < nodes.len);
    assert(node.token_end <= tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    const fresh = stream.fresh.const_slice();
    const labels = stream.labels.slice();
    const bracket = preceding(tokens, nodes[node.child_first].token_start) orelse return;
    if (fresh[bracket] == none) return;

    labels[fresh[bracket]] |= brace.mark_indexed;

    if (indexed == .member) return;

    labels[fresh[bracket]] |= brace.mark_inline;

    for (tokens[bracket..node.token_end], bracket..) |token, index| {
        if (token.kind != .comment) continue;
        if (!std.mem.startsWith(u8, token.text(source), "//")) continue;

        const next = following(tokens, @intCast(index + 1)) orelse return;

        if (fresh[next] != none) labels[fresh[next]] |= brace.mark_inline;
    }
}

fn signature_unnamed(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    index: u32,
) ?u32 {
    assert(index < nodes.len);
    assert(nodes[index].child_first != none);
    assert(nodes[index].token_end <= tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    const head = nodes[nodes[index].child_first].token_start;
    if (!walk.eql(tokens[head].text(source), "<")) return null;

    const word = preceding(tokens, head) orelse return null;
    if (word < nodes[index].token_start) return null;

    const text = tokens[word].text(source);
    const spaces = walk.eql(text, "function") or walk.eql(text, "new");
    return if (spaces) head else null;
}

fn signature_brace(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    tokens: []const Token,
    index: u32,
) u32 {
    assert(index < nodes.len);
    assert(nodes[index].child_first != none);
    assert(nodes[index].token_end <= tokens.len);

    const open = nodes[index].token_start;
    const sole = &nodes[nodes[index].child_first];
    if (sole.sibling_next != none) return open;
    if (tokens[sole.token_start].kind == .block_start) return sole.token_start;
    if (tokens[sole.token_end - 1].kind != .block_end) return open;

    for (nodes[index..]) |*node| {
        if (node.token_start >= sole.token_end) break;
        if (node.token_end != sole.token_end) continue;
        if (tokens[node.token_start].kind == .block_start) return node.token_start;
    }

    return open;
}

fn elements_held(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
) void {
    assert(pass.flags.len == pass.tokens.len);
    assert(pass.moves.len == pass.tokens.len);

    const nodes = tree.slice();

    for (nodes) |*node| {
        switch (rules.jsx(node.kind)) {
            .element, .self_closing => {},
            else => continue,
        }

        if (node.parent == none) continue;

        const pair = &nodes[node.parent];
        if (!rules.parens(pair.kind)) continue;
        if (!element_wraps(Kind, nodes, rules, pair)) continue;

        const close = pair.token_end - 1;
        const bounds: Bounds = .{ .from = node.token_end, .to = close };
        if (pass.flags[close] & paren_drops == 0) continue;
        if (!paren_commented(pass.tokens, bounds)) continue;

        pass.moves[close] = move_elements;
    }
}

fn element_wraps(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    pair: *const NodeType(Kind),
) bool {
    assert(rules.parens(pair.kind));
    assert(nodes.len <= std.math.maxInt(u32));

    var held = pair.parent;

    for (0..nodes.len) |_| {
        if (held == none) return false;
        if (!rules.parens(nodes[held].kind)) break;

        held = nodes[held].parent;
    }

    const kind = nodes[held].kind;
    return rules.jsx(kind) == .none and rules.jsx_wraps(kind);
}

fn members_marked(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    stream: *Terminators,
) void {
    assert(stream.fresh.count() == tokens.len);
    assert(stream.labels.count() == stream.tokens.count());
    assert(source.len <= std.math.maxInt(u32));

    const nodes = tree.slice();
    const fresh = stream.fresh.const_slice();
    const labels = stream.labels.slice();
    const spans = stream.suppressed.const_slice();

    for (0..@divExact(spans.len, 2)) |index| {
        const held = suppress.node_outermost(Kind, nodes, spans[index * 2]) orelse continue;
        if (!rules.members(nodes[nodes[held].parent].kind)) continue;

        const last = spans[index * 2 + 1];
        const next = following(tokens, last + 1) orelse continue;
        const token = tokens[next];
        const closes = walk.is_close(token.kind) or token.kind == .block_end;
        const ends = closes or separating(token) or token.is_punctuation(.colon);

        const branches = tokens[last].kind == .block_end and
            nodes[nodes[held].parent].token_end > next and
            walk.eql(token.text(source), "else");

        if (ends) continue;
        if (branches) continue;
        if (fresh[next] == none) continue;

        labels[fresh[next]] |= brace.mark_flush;
    }
}

fn patterns_marked(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    stream: *Terminators,
) void {
    assert(source.len <= std.math.maxInt(u32));

    const nodes = tree.slice();
    const fresh = stream.fresh.const_slice();
    const labels = stream.labels.slice();

    assert(fresh.len == tokens.len);
    assert(labels.len == stream.tokens.count());

    for (nodes, 0..) |*node, index| {
        const at: u32 = @intCast(index);

        switch (rules.patterns(node.kind)) {
            .array, .object, .parameters => {
                pattern_mark(Kind, nodes, fresh, labels, at, brace.mark_bound);
            },
            else => continue,
        }

        if (rules.patterns(node.kind) != .object) continue;
        if (!pattern_expands(Kind, nodes, source, tokens, rules, at)) continue;

        pattern_expanded(Kind, nodes, rules, fresh, labels, at);
    }
}

fn pattern_expands(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
) bool {
    assert(index < nodes.len);
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const node = &nodes[index];

    assert(rules.patterns(node.kind) == .object);

    if (node.parent == none) return false;
    if (pattern_parameter(Kind, nodes, rules, index)) return false;

    const assigned = pattern_assigned(Kind, nodes, source, tokens, rules, index);
    var child = node.child_first;

    for (0..list_item_max) |_| {
        if (child == none) return false;
        if (pattern_nests(Kind, nodes, rules, child, assigned)) return true;

        child = nodes[child].sibling_next;
    }

    return false;
}

fn pattern_parameter(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    index: u32,
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    const parent = nodes[index].parent;

    assert(parent != none);
    assert(parent < nodes.len);

    switch (rules.patterns(nodes[parent].kind)) {
        .caught, .parameter, .parameters => return true,
        .defaulted => {},
        else => return false,
    }

    if (nodes[parent].child_first != index) return false;

    const above = nodes[parent].parent;
    if (above == none) return false;
    return rules.patterns(nodes[above].kind) == .parameters;
}

fn pattern_assigned(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    var top = index;

    assert(rules.patterns(nodes[index].kind) == .object);

    for (0..pattern_walk_max) |_| {
        const parent = nodes[top].parent;
        if (parent == none) return false;

        switch (rules.patterns(nodes[parent].kind)) {
            .array, .defaulted, .object, .pair, .rest => top = parent,
            .assigned => return !pattern_declared(source, tokens, nodes[top].token_start),
            else => return false,
        }
    }

    return false;
}

fn pattern_declared(source: []const u8, tokens: []const Token, start: u32) bool {
    assert(start <= tokens.len);
    assert(tokens.len < none);
    assert(source.len <= std.math.maxInt(u32));

    const before = preceding(tokens, start) orelse return false;

    for (declare_words) |word| {
        if (walk.eql(tokens[before].text(source), word)) return true;
    }

    return false;
}

fn pattern_nests(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    child: u32,
    assigned: bool,
) bool {
    assert(child < nodes.len);
    assert(rules.patterns(nodes[nodes[child].parent].kind) == .object);

    if (rules.patterns(nodes[child].kind) != .pair) return false;

    const value = pattern_value(Kind, nodes, child) orelse return false;

    switch (rules.patterns(nodes[value].kind)) {
        .array, .object => return true,
        .defaulted => {},
        else => return false,
    }

    if (!assigned) return false;

    const left = nodes[value].child_first;
    if (left == none) return false;

    const held = rules.patterns(nodes[left].kind);
    return held == .array or held == .object;
}

fn pattern_value(comptime Kind: type, nodes: []const NodeType(Kind), pair: u32) ?u32 {
    assert(pair < nodes.len);

    var held = nodes[pair].child_first;
    if (held == none) return null;

    for (0..list_item_max) |_| {
        const next = nodes[held].sibling_next;

        assert(nodes[held].parent == pair);

        if (next == none) return held;

        held = next;
    }

    return null;
}

fn pattern_expanded(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    fresh: []const u32,
    labels: []u8,
    index: u32,
) void {
    assert(fresh.len <= std.math.maxInt(u32));
    assert(labels.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    var held = index;

    assert(rules.patterns(nodes[index].kind) == .object);

    pattern_mark(Kind, nodes, fresh, labels, index, brace.mark_expanded);

    for (0..pattern_walk_max) |_| {
        const parent = nodes[held].parent;
        if (parent == none) return;

        switch (rules.patterns(nodes[parent].kind)) {
            .array, .object => {
                pattern_mark(Kind, nodes, fresh, labels, parent, brace.mark_expanded);
            },
            .defaulted, .pair, .rest => {},
            else => return,
        }

        held = parent;
    }
}

fn pattern_mark(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    fresh: []const u32,
    labels: []u8,
    index: u32,
    mark: u8,
) void {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(index < nodes.len);
    assert(@popCount(mark) == 1);

    const open = nodes[index].token_start;

    assert(open < fresh.len);

    if (fresh[open] == none) return;

    assert(fresh[open] < labels.len);

    labels[fresh[open]] |= mark;
}

fn terminated_reset(stream: *Terminators, token_count: u32) error{Overflow}!void {
    assert(token_count < none);

    stream.calls.clear();
    stream.closes.clear();
    stream.fresh.clear();
    stream.labels.clear();
    stream.marks.clear();
    stream.moves.clear();
    stream.nests.clear();
    stream.opens.clear();
    stream.source.clear();
    stream.roles.clear();
    stream.suppressed.clear();
    stream.tokens.clear();

    for (0..token_count) |_| {
        try stream.calls.pushed(0);
        try stream.closes.pushed(0);
        try stream.fresh.pushed(none);
        try stream.marks.pushed(0);
        try stream.moves.pushed(0);
        try stream.opens.pushed(0);
    }

    assert(stream.marks.count() == token_count);
    assert(stream.tokens.empty());
}

fn terminated_marks(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    stream: *Terminators,
) error{Overflow}!void {
    assert(source.len <= std.math.maxInt(u32));

    const flags = stream.marks.slice();

    const pairs: Pairs = .{
        .calls = stream.calls.slice(),
        .closes = stream.closes.slice(),
        .opens = stream.opens.slice(),
    };

    assert(flags.len == tokens.len);
    assert(stream.moves.count() == tokens.len);

    const pass: MarkPass = .{
        .flags = flags,
        .moves = stream.moves.slice(),
        .pairs = pairs,
        .source = source,
        .tokens = tokens,
    };

    ended(Kind, tree, rules, &pass);
    dropped(Kind, tree, rules, &pass);
    unary_commented(Kind, tree, rules, &pass);
    arrow_paired(Kind, tree, rules, &pass);
    initialized(Kind, tree, rules, &pass);

    elements_held(Kind, tree, rules, &pass);
    separated(&pass);
    typed(Kind, tree, &pass);
    terminated_moves(Kind, tree, rules, &pass);

    tag.marked(
        Kind,
        tree,
        source,
        tokens,
        rules.jsx,
        &.{ .grouped = rules.parens, .wraps = rules.jsx_wraps },
        flags,
    );

    if (suppressed_statements) {
        const clear: suppress.ClearMask = .{
            .calls = pass.pairs.calls,
            .closes = pass.pairs.closes,
            .flags = pass.flags,
            .flags_ended = end_owed,
            .flags_mask = paren_drops | end_owed,
            .moves = pass.moves,
            .moves_led = &.{ move_bars, move_leads, move_opens },
            .moves_trailed = &.{ move_braces, move_pulls, move_trails },
            .opens = pass.pairs.opens,
            .source = pass.source,
            .tokens = pass.tokens,
        };

        try suppress.mark(Kind, tree, rules.members, &clear, &stream.suppressed);
    }
}

fn terminated_moves(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
) void {
    assert(pass.flags.len == pass.tokens.len);
    assert(pass.moves.len == pass.tokens.len);

    const binary_arguments: binary_comment.MarkArgs = .{
        .move_after = move_after,
        .move_drop = move_drops,
        .move_trail = move_trails,
        .moves = pass.moves,
        .source = pass.source,
        .tokens = pass.tokens,
    };

    if (binary_hoists) binary_comment.mark_trailed(Kind, tree, rules.mixes, &binary_arguments);

    led(Kind, tree, rules, pass);
    ampersanded(Kind, tree, pass);
    abutted(Kind, tree, rules, pass);
    bracket_abutted(Kind, tree, rules, pass);
    paren_abutted(Kind, tree, rules, pass);
    updated(Kind, tree, rules, pass);
    comma_pulled(pass.source, pass.tokens, pass.moves);
    separator_commented(pass.source, pass.tokens, pass.moves);
    elsed(pass.source, pass.tokens, pass.moves);
    else_hoisted(pass.source, pass.tokens, pass.moves);
    bar_led(pass.source, pass.tokens, pass.flags, pass.moves);

    const brace_arguments: brace_comment.MarkArgs = .{
        .flags = pass.flags,
        .mark_drop = paren_drops,
        .move_brace = move_braces,
        .move_drop = move_drops,
        .moves = pass.moves,
        .source = pass.source,
        .tokens = pass.tokens,
    };

    brace_comment.mark(Kind, tree, &brace_arguments);
}

fn terminated_token(writer: *Writer, position: u32) error{Overflow}!void {
    assert(writer.tokens.len <= std.math.maxInt(u32));
    assert(position < writer.tokens.len);

    const token = writer.tokens[position];
    const shift = writer.stream.moves.get(position);

    assert(writer.written <= writer.source.len);
    assert(writer.stream.marks.count() == writer.tokens.len);

    if (shift == move_hoisted) {
        const before = if (position > 0) writer.tokens[position - 1].end() else 0;

        if (writer.written < before) {
            try writer.stream.source.push(writer.source[writer.written..before]);
        }

        writer.written = token.end();

        return;
    }

    if (shift == move_drops) {
        try terminated_opens(writer, token, position);
        try writer.stream.source.push(writer.source[writer.written..token.offset]);

        const moves = writer.stream.moves.const_slice();
        const moved: MovedSource = .{ .moves = moves, .source = writer.source };

        writer.written = lone_dropped(&moved, writer.tokens, position) orelse token.end();

        return;
    }

    const leads = shift == move_leads or shift == move_bars;
    const abuts = shift == move_abuts and position > 0;

    if (leads) try terminated_lead(writer, position);
    if (abuts) try terminated_abut(writer, position);
    if (shift == move_hoists) try terminated_hoists(writer, position);

    try terminated_opens(writer, token, position);
    try terminated_held(writer, token, position);

    try paired(writer, token, position);
    try terminated_shift(writer, position);

    if (shift == move_breaks) try terminated_breaks(writer, token);

    const mark = writer.stream.marks.get(position);
    if (mark & end_owed == 0) return;
    if (mark & end_denied != 0) return;
    if (separated_already(writer.tokens, writer.stream.marks.const_slice(), position)) return;

    try separates(writer, token);
}

fn terminated_breaks(writer: *Writer, token: Token) error{Overflow}!void {
    assert(token.length > 0);
    assert(token.end() <= writer.source.len);

    try written_through(writer, token);
    try writer.stream.source.push("\n");
}

fn terminated_lead(writer: *Writer, position: u32) error{Overflow}!void {
    assert(writer.source.len <= std.math.maxInt(u32));
    assert(writer.tokens.len <= std.math.maxInt(u32));
    assert(position < writer.tokens.len);

    const moves = writer.stream.moves.const_slice();
    const bars = moves[position] == move_bars;

    const found = if (bars)
        dropped_behind(writer.tokens, moves, position)
    else
        lifted(writer.tokens, moves, position);

    const operator = found orelse return error.Overflow;
    const role = roled(writer.stream, operator);

    assert(operator < writer.tokens.len);
    assert(moves[position] == move_leads or bars);

    const pair: TokenPair = .{
        .operator = writer.tokens[operator],
        .token = writer.tokens[position],
    };

    try lifts(writer, &pair, role);
}

fn terminated_hoists(writer: *Writer, position: u32) error{Overflow}!void {
    assert(writer.source.len <= std.math.maxInt(u32));

    const moves = writer.stream.moves.const_slice();
    var colons: u32 = 0;

    assert(position < writer.tokens.len);
    assert(moves[position] == move_hoists);

    try terminated_hoist_gap(writer, position);

    for (position + 1..writer.tokens.len) |index| {
        const held = writer.tokens[index];
        if (held.kind == .newline) continue;
        if (held.length == 0) continue;

        if (held.is_punctuation(.colon)) {
            colons += 1;

            if (colons > 1) break;

            continue;
        }

        if (held.kind != .comment) break;
        if (moves[index] != move_hoisted) break;

        try writer.stream.source.push(held.text(writer.source));

        const at = writer.stream.source.count() - held.length;
        const pushed: Token = .{ .kind = held.kind, .length = held.length, .offset = at };

        try held_pushed(writer.stream, pushed, roled(writer.stream, @intCast(index)));

        try writer.stream.source.push("\n");
    }

    assert(colons <= 2);
}

fn terminated_hoist_gap(writer: *Writer, position: u32) error{Overflow}!void {
    assert(writer.source.len <= std.math.maxInt(u32));
    assert(position < writer.tokens.len);

    const token = writer.tokens[position];

    if (walk.eql(token.text(writer.source), "else")) {
        if (written_before(writer.tokens, position)) |before| {
            const ends = writer.tokens[before].end();

            if (writer.written < ends) {
                try writer.stream.source.push(writer.source[writer.written..ends]);
            }

            const first = written_after(writer.tokens, position);

            const attached = writer.tokens[before].kind == .block_end and
                first != null and
                !parted(writer.source, .{
                    .from = token.end(),
                    .to = writer.tokens[first.?].offset,
                });

            try writer.stream.source.push(if (attached) " " else "\n");
            writer.written = token.offset;

            return;
        }
    }

    try writer.stream.source.push(writer.source[writer.written..token.offset]);
    writer.written = token.offset;
}

fn terminated_abut(writer: *Writer, position: u32) error{Overflow}!void {
    assert(position > 0);
    assert(position < writer.tokens.len);
    assert(writer.source.len <= std.math.maxInt(u32));

    const before = writer.tokens[position - 1].end();
    if (writer.written > before) return;

    try writer.stream.source.push(writer.source[writer.written..before]);
    writer.written = writer.tokens[position].offset;
}

fn terminated_opens(writer: *Writer, token: Token, position: u32) error{Overflow}!void {
    assert(writer.source.len <= std.math.maxInt(u32));
    assert(token.end() <= writer.source.len);
    assert(position < none);

    const opens: u16 = if (opened_types) roled(writer.stream, position) & brace.role_type else 0;

    assert(opens == 0 or opens == brace.role_type);
    assert(position < writer.stream.opens.count());

    if (writer.stream.moves.get(position) == move_opens) try opening(writer, token, 0);

    for (0..writer.stream.opens.get(position)) |_| {
        try opening(writer, token, opens);
    }
}

fn terminated_held(writer: *Writer, token: Token, position: u32) error{Overflow}!void {
    assert(writer.source.len <= std.math.maxInt(u32));
    assert(position < none);

    const mark = writer.stream.marks.get(position);

    assert(writer.written <= token.offset);
    assert(writer.stream.fresh.get(position) == none);

    if (mark & paren_drops == 0) {
        const moved = writer.stream.source.count() + (token.offset - writer.written);
        const keyword = token.kind == .keyword;
        const named = keyword and (token.kind.keyword == .assert or mark & name_words != 0);
        const hole = token.kind == .block_start and
            token.length == 2 and
            walk.eql(token.text(writer.source), "${");

        const kind: Token.Kind = if (named)
            .identifier
        else if (hole)
            .string
        else
            token.kind;

        const kept: Token = .{
            .kind = kind,
            .length = token.length,
            .offset = moved,
        };

        try held_pushed(writer.stream, kept, roled(writer.stream, position));
        writer.stream.fresh.slice()[position] = writer.stream.tokens.count() - 1;

        return;
    }

    const lone = lone_line(writer.source, token, writer.written);
    const alone = lone.start < token.offset;
    const start = if (alone) lone.start else lone_joined(writer, token, position);

    try writer.stream.source.push(writer.source[writer.written..start]);
    writer.written = lone.end;
}

fn lone_joined(writer: *const Writer, token: Token, position: u32) u32 {
    assert(position < writer.tokens.len);
    assert(writer.written <= token.offset);

    if (!lone_parens) return token.offset;
    if (!token.is_punctuation(.paren_close)) return token.offset;

    const code = coded_before(writer.tokens, position) orelse return token.offset;
    const end = writer.tokens[code].end();
    const gap = writer.source[end..token.offset];
    const breaks = std.mem.findScalar(u8, gap, '\n') != null;
    const empties = std.mem.findNone(u8, gap, " \t\r\n") == null;

    if (!breaks) return token.offset;
    if (!empties) return token.offset;
    return @max(end, writer.written);
}

fn terminated_shift(writer: *Writer, position: u32) error{Overflow}!void {
    assert(writer.source.len <= std.math.maxInt(u32));
    assert(writer.tokens.len <= std.math.maxInt(u32));
    assert(position < writer.tokens.len);

    const token = writer.tokens[position];
    const moves = writer.stream.moves.const_slice();
    const flags = writer.stream.marks.const_slice();

    assert(moves.len == writer.tokens.len);
    assert(flags.len == writer.tokens.len);

    switch (moves[position]) {
        move_trails => {
            const operator = hoisted_operator(writer.tokens, moves, position) orelse
                return error.Overflow;

            const role = roled(writer.stream, operator);
            const pair: TokenPair = .{ .operator = writer.tokens[operator], .token = token };

            try trails(writer, &pair, true, role);
        },
        move_separates => {
            const separator = separated_behind(writer.tokens, moves, position) orelse
                return error.Overflow;

            const role = roled(writer.stream, separator);
            const pair: TokenPair = .{ .operator = writer.tokens[separator], .token = token };

            try trails(writer, &pair, false, role);
        },
        move_pulls => {
            const comma = hoisted_operator(writer.tokens, moves, position) orelse
                return error.Overflow;

            const role = roled(writer.stream, comma);
            const pair: TokenPair = .{ .operator = writer.tokens[comma], .token = token };

            try trails(writer, &pair, false, role);
        },
        move_braces => try terminated_braces(writer, position),
        move_after => try terminated_after(writer, position),
        else => {},
    }
}

fn terminated_after(writer: *Writer, position: u32) error{Overflow}!void {
    assert(writer.source.len <= std.math.maxInt(u32));
    assert(position < writer.tokens.len);

    const moves = writer.stream.moves.const_slice();
    const end = after_operator_end(writer.tokens, moves, position) orelse return error.Overflow;
    var start = end;

    while (start > 0) {
        if (moves[start - 1] != move_drops) break;
        if (writer.tokens[start - 1].end() != writer.tokens[start].offset) break;

        start -= 1;
    }

    const token = writer.tokens[position];

    for (start..end + 1) |index| {
        const operator: u32 = @intCast(index);
        const role = roled(writer.stream, operator);
        const pair: TokenPair = .{ .operator = writer.tokens[operator], .token = token };

        try trails(writer, &pair, operator == start, role);
    }
}

fn after_operator_end(tokens: []const Token, moves: []const u8, position: u32) ?u32 {
    assert(position < tokens.len);
    assert(moves.len == tokens.len);

    var scan = position;

    for (0..position) |_| {
        scan -= 1;

        if (moves[scan] == move_drops) {
            assert(scan < position);

            return scan;
        }
        if (tokens[scan].kind == .comment) continue;
        if (tokens[scan].kind == .newline) continue;
        if (tokens[scan].length != 0) return null;
    }

    return null;
}

fn terminated_braces(writer: *Writer, position: u32) error{Overflow}!void {
    assert(writer.source.len <= std.math.maxInt(u32));
    assert(writer.tokens.len <= std.math.maxInt(u32));
    assert(position < writer.tokens.len);

    const moves = writer.stream.moves.const_slice();
    const operator = hoisted_operator(writer.tokens, moves, position) orelse return error.Overflow;
    const role = roled(writer.stream, operator);
    const pair: TokenPair = .{
        .operator = writer.tokens[operator],
        .token = writer.tokens[position],
    };

    try trails(writer, &pair, true, role);

    const first = written_after(writer.tokens, position) orelse return;
    const gap = writer.source[pair.token.end()..writer.tokens[first].offset];
    if (std.mem.findScalar(u8, gap, '\n') == null) try writer.stream.source.push("\n");
}

pub fn logical(text: []const u8) bool {
    assert(logical_marks.len == 3);
    assert(text.len <= std.math.maxInt(u32));

    for (logical_marks) |mark| {
        if (std.mem.eql(u8, text, mark)) return true;
    }

    return false;
}

fn roled(stream: *const Terminators, position: u32) u16 {
    assert(position < stream.marks.count());

    const mark = stream.marks.get(position);
    const result = jsx_role(mark) | spaced_role(mark) | tag.roles(mark) | type_role(mark);

    if (mark & jsx_opens != 0) assert(result & brace.role_jsx != 0);
    if (mark & type_nodes != 0) assert(result & brace.role_type != 0);

    return result;
}

fn jsx_role(mark: u16) u16 {
    comptime assert(@popCount(brace.role_jsx) == 1);

    if (mark & jsx_opens != 0) return brace.role_jsx;
    return 0;
}

fn type_role(mark: u16) u16 {
    comptime assert(@popCount(brace.role_type) == 1);

    if (mark & type_nodes != 0) return brace.role_type;
    return 0;
}

fn spaced_role(mark: u16) u16 {
    comptime assert(@popCount(brace.role_spaced) == 1);

    if (mark & operator_spaced != 0) return brace.role_spaced;
    return 0;
}

fn lone_line(source: []const u8, token: Token, written: u32) LoneRange {
    assert(written <= token.offset);

    const alone: LoneRange = .{ .start = token.offset, .end = token.end() };

    assert(token.end() <= source.len);

    if (!lone_parens) return alone;

    const gap = source[written..token.offset];
    const before = std.mem.findLastNone(u8, gap, " \t") orelse return alone;
    if (gap[before] != '\n') return alone;

    const rest = source[token.end()..];
    const after = std.mem.findNone(u8, rest, " \t\r") orelse return alone;
    if (rest[after] != '\n') return alone;

    return .{
        .start = written + @as(u32, @intCast(before)),
        .end = token.end() + @as(u32, @intCast(after)),
    };
}

fn held_pushed(stream: *Terminators, token: Token, role: u16) error{Overflow}!void {
    assert(stream.tokens.count() == stream.roles.count());
    assert(stream.tokens.count() < std.math.maxInt(u32));
    assert(token.length <= std.math.maxInt(u32) - token.offset);
    assert(role & emitter_roles == 0);

    try stream.tokens.pushed(token);
    try stream.roles.pushed(role);
}

fn opening(writer: *Writer, token: Token, role: u16) error{Overflow}!void {
    assert(writer.written <= token.offset);
    assert(token.offset <= writer.source.len);
    assert(role & emitter_roles == 0);

    try writer.stream.source.push(writer.source[writer.written..token.offset]);
    try writer.stream.source.push(paren_open);
    writer.written = token.offset;

    const at = writer.stream.source.count() - 1;
    const pushed: Token = .{ .kind = .{ .punctuation = .paren_open }, .length = 1, .offset = at };

    try held_pushed(writer.stream, pushed, role);
}

fn written_through(writer: *Writer, token: Token) error{Overflow}!void {
    assert(token.end() <= writer.source.len);
    assert(writer.written <= writer.source.len);

    if (writer.written >= token.end()) return;

    try writer.stream.source.push(writer.source[writer.written..token.end()]);
    writer.written = token.end();
}

fn closing(writer: *Writer, token: Token) error{Overflow}!void {
    assert(token.length > 0);
    assert(token.end() <= writer.source.len);

    try written_through(writer, token);
    try writer.stream.source.push(paren_close);

    const at = writer.stream.source.count() - 1;
    const pushed: Token = .{ .kind = .{ .punctuation = .paren_close }, .length = 1, .offset = at };

    try held_pushed(writer.stream, pushed, 0);
}

fn paired(writer: *Writer, token: Token, position: u32) error{Overflow}!void {
    assert(position < writer.stream.calls.count());
    assert(position < writer.stream.closes.count());

    const called = writer.stream.calls.get(position);
    const counted = writer.stream.closes.get(position);
    const calls = called % calls_after;
    const wrapped_calls = @divFloor(called, calls_after);

    assert(calls < calls_after);
    assert(wrapped_calls <= calls);
    assert(token.end() <= writer.source.len);

    const inside = @min(counted, wrapped_calls);

    for (0..inside) |_| {
        try closing(writer, token);
    }

    for (0..calls) |_| {
        try invoked(writer, token);
    }

    for (inside..counted) |_| {
        try closing(writer, token);
    }
}

fn invoked(writer: *Writer, token: Token) error{Overflow}!void {
    assert(token.length > 0);
    assert(token.end() <= writer.source.len);

    try written_through(writer, token);
    try writer.stream.source.push(paren_open);
    try writer.stream.source.push(paren_close);

    const at = writer.stream.source.count() - 2;
    const open: Token = .{ .kind = .{ .punctuation = .paren_open }, .length = 1, .offset = at };
    const close: Token = .{
        .kind = .{ .punctuation = .paren_close },
        .length = 1,
        .offset = at + 1,
    };

    try held_pushed(writer.stream, open, 0);
    try held_pushed(writer.stream, close, 0);
}

fn lifts(writer: *Writer, pair: *const TokenPair, role: u16) error{Overflow}!void {
    assert(writer.written <= pair.token.offset);
    assert(pair.operator.end() <= writer.source.len);
    assert(role & emitter_roles == 0);

    try writer.stream.source.push(writer.source[writer.written..pair.token.offset]);
    try writer.stream.source.push(pair.operator.text(writer.source));
    try writer.stream.source.push(" ");
    writer.written = pair.token.offset;

    const at = writer.stream.source.count() - pair.operator.length - 1;
    const pushed: Token = .{
        .kind = pair.operator.kind,
        .length = pair.operator.length,
        .offset = at,
    };

    try held_pushed(writer.stream, pushed, role);
}

fn trails(writer: *Writer, pair: *const TokenPair, space: bool, role: u16) error{Overflow}!void {
    assert(pair.token.end() <= writer.source.len);
    assert(pair.operator.end() <= writer.source.len);
    assert(role & emitter_roles == 0);

    if (writer.written < pair.token.end()) {
        try writer.stream.source.push(writer.source[writer.written..pair.token.end()]);
        writer.written = pair.token.end();
    }

    if (space) try writer.stream.source.push(" ");

    try writer.stream.source.push(pair.operator.text(writer.source));

    const at = writer.stream.source.count() - pair.operator.length;
    const pushed: Token = .{
        .kind = pair.operator.kind,
        .length = pair.operator.length,
        .offset = at,
    };

    try held_pushed(writer.stream, pushed, role);
}

fn separates(writer: *Writer, token: Token) error{Overflow}!void {
    assert(token.length > 0);
    assert(token.end() <= writer.source.len);

    try written_through(writer, token);
    try writer.stream.source.push(semicolon);

    const at = writer.stream.source.count() - 1;
    const pushed: Token = .{ .kind = .{ .punctuation = .semicolon }, .length = 1, .offset = at };

    try held_pushed(writer.stream, pushed, 0);
}

fn trivial(tokens: []const Token, bounds: Bounds) bool {
    if (bounds.from > bounds.to) return false;

    assert(bounds.from <= bounds.to);
    assert(bounds.to <= tokens.len);

    for (tokens[bounds.from..bounds.to]) |token| {
        const blank = token.kind == .comment or token.kind == .newline or token.length == 0;
        if (!blank) return false;
    }

    return true;
}

fn flag_set(flags: []u16, position: usize, bit: u16) void {
    assert(bit != 0);
    assert(@popCount(bit) == 1);
    assert(flags.len <= std.math.maxInt(u32));
    assert(position < std.math.maxInt(u32));

    if (position < flags.len) flags[position] |= bit;
}

fn dropped(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
) void {
    assert(pass.source.len <= std.math.maxInt(u32));

    const nodes = tree.slice();

    assert(pass.flags.len == pass.tokens.len);
    assert(nodes.len < none);

    for (nodes, 0..) |*node, index| {
        if (!rules.parens(node.kind)) continue;
        if (node.parent == none) continue;
        if (node.child_first == none) continue;
        if (node.token_end == 0) continue;
        if (node.token_end > pass.tokens.len) continue;
        if (!dropped_loose(Kind, nodes, rules, pass, @intCast(index))) continue;

        pass.flags[node.token_start] |= paren_drops;
        pass.flags[node.token_end - 1] |= paren_drops;
    }

    for (0..nodes.len) |index| {
        const node: u32 = @intCast(index);
        const bar = solo.led(Kind, nodes, pass.source, pass.tokens, rules, node) orelse continue;

        pass.flags[bar] |= paren_drops;
    }
}

fn dropped_loose(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
    index: u32,
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(pass.flags.len == pass.tokens.len);
    assert(index < nodes.len);

    const source = pass.source;
    const tokens = pass.tokens;
    const node = &nodes[index];
    const direct = &nodes[node.child_first];
    const inner = paren_core(Kind, nodes, rules, direct);
    const standing = solo.raised(Kind, nodes, rules, index);
    const above = &nodes[nodes[standing].parent];
    const parent = above.kind;
    const first = above.child_first == standing;
    const imported = import_queries and import_queried(Kind, nodes, rules, &inner);
    const ancestor: ?Kind = if (above.parent == none) null else nodes[above.parent].kind;
    const kind = solo.prefixed_kind(Kind, nodes, rules, &inner);
    const wraps = rules.wraps(kind, parent, ancestor, first) and !imported;

    const jumped = rules.jumps(inner.kind, parent) and
        jump_commented(source, tokens, .{ .from = node.token_start + 1, .to = inner.token_start });

    assert(node.child_first != none);
    assert(node.token_end > 0);

    if (wraps) return false;
    if (jumped) return false;
    if (updates_kept(Kind, rules, pass, parent, .{ .inner = &inner, .node = node })) return false;
    if (arrow_body.kept(Kind, nodes, source, tokens, rules, index)) return false;

    const open = node.token_start;
    const close = node.token_end - 1;
    const plain = plain_pair(Kind, source, tokens, .{ .close = close, .open = open }, direct);

    if (plain) {
        if (arrow_body.doubled(Kind, nodes, source, tokens, rules, index)) return true;
    }

    if (hole_kept(Kind, nodes, rules, index)) return false;
    if (chain_keep.chain_kept(Kind, nodes, source, tokens, rules, index, &inner)) return false;
    if (cast_led_kept(Kind, nodes, source, tokens, rules, index, &inner)) return false;
    if (let_led_kept(Kind, nodes, source, tokens, rules, index, &inner)) return false;
    if (default_led_kept(Kind, rules, pass, .{ .inner = &inner, .node = node })) return false;
    if (angle_led_kept(Kind, nodes, rules, pass, .{ .inner = &inner, .node = node })) return false;
    if (chain_keep.let_word_kept(Kind, nodes, source, tokens, rules, index, &inner)) return false;
    if (assertion_target_kept(Kind, source, tokens, .{ .inner = &inner, .node = node })) {
        return false;
    }
    if (coalescing(Kind, nodes, source, tokens, rules, &inner, parent)) return false;
    if (dropped_hole(Kind, nodes, source, tokens, rules, index, &inner)) return false;

    const moved = moved_head(Kind, nodes, source, tokens, rules, index) != null;
    const led_by: HeadedType(Kind) = .{ .inner = &inner, .moved = moved };

    if (dropped_kept(Kind, nodes, source, tokens, rules, index, &led_by)) return false;
    if (!plain) return false;
    if (cast.leads(source, tokens, open)) return false;
    if (moved) return true;
    return dropped_headed(Kind, nodes, source, tokens, rules, index, &inner);
}

fn updates_kept(
    comptime Kind: type,
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
    parent: Kind,
    pair: struct { inner: *const NodeType(Kind), node: *const NodeType(Kind) },
) bool {
    assert(pair.inner.token_end <= pair.node.token_end);
    assert(pair.node.token_end <= pass.tokens.len);

    if (!rules.updates(parent)) return false;
    return comment_within(
        pass.tokens,
        .{ .from = pair.inner.token_end, .to = pair.node.token_end },
    );
}

fn hole_kept(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    index: u32,
) bool {
    assert(rules.parens(nodes[index].kind));

    var held = nodes[index].parent;
    var depth: u32 = 0;

    assert(held != none);

    for (0..hole_depth) |_| {
        if (held == none) return false;

        const holed = rules.holes(nodes[held].kind);
        depth += if (holed == .listed) 2 else 1;

        if (depth >= hole_depth) return depth == hole_depth and holed == .hole;

        held = nodes[held].parent;
    }

    return false;
}

fn cast_led_kept(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
    inner: *const NodeType(Kind),
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    const node = &nodes[index];

    assert(node.parent != none);
    assert(rules.parens(node.kind));

    if (!rules.casts(nodes[node.parent].kind)) return false;
    if (nodes[node.parent].child_first != index) return false;
    if (inner.token_end != inner.token_start + 1) return false;
    if (!cast_led_word(source, tokens[inner.token_start])) return false;

    var held = node.parent;

    for (0..statement_walk_max) |_| {
        const parent = nodes[held].parent;
        if (parent == none) return false;
        if (rules.statements(nodes[parent].kind)) return true;
        if (nodes[parent].child_first != held) return false;

        const cast_link = rules.casts(nodes[parent].kind) or rules.parens(nodes[parent].kind);
        if (!cast_link) return false;

        held = parent;
    }

    return false;
}

fn default_led_kept(
    comptime Kind: type,
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
    pair: struct { inner: *const NodeType(Kind), node: *const NodeType(Kind) },
) bool {
    const source = pass.source;
    const tokens = pass.tokens;

    assert(pair.node.token_start < tokens.len);
    assert(pair.inner.token_start < tokens.len);

    const word = unbracketed_before(pass, pair.node.token_start) orelse return false;
    if (!walk.eql(tokens[word].text(source), "default")) return false;
    if (rules.defaults(pair.inner.kind)) return true;

    const lead = pair.inner.token_start;
    if (walk.eql(tokens[lead].text(source), "function")) return true;
    if (walk.eql(tokens[lead].text(source), "class")) return true;
    if (!walk.eql(tokens[lead].text(source), "async")) return false;

    const next = following(tokens, lead + 1) orelse return false;
    return walk.eql(tokens[next].text(source), "function");
}

fn angle_led_kept(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
    pair: struct { inner: *const NodeType(Kind), node: *const NodeType(Kind) },
) bool {
    assert(pair.node.parent < nodes.len);
    assert(pair.inner.token_start < pass.tokens.len);

    const listed = &nodes[pair.node.parent];
    if (listed.parent == none) return false;

    const holder = &nodes[listed.parent];
    if (holder.parent == none) return false;
    if (!rules.angles(holder.kind, nodes[holder.parent].kind)) return false;
    if (!walk.eql(pass.tokens[pair.inner.token_start].text(pass.source), "<")) return false;

    const before = coded_before(pass.tokens, pair.node.token_start) orelse return false;
    return walk.eql(pass.tokens[before].text(pass.source), "<");
}

fn unbracketed_before(pass: *const MarkPass, open: u32) ?u32 {
    assert(open < pass.tokens.len);
    assert(pass.flags.len == pass.tokens.len);

    var scan = open;

    for (0..statement_walk_max) |_| {
        scan = coded_before(pass.tokens, scan) orelse return null;

        assert(scan < open);

        if (!pass.tokens[scan].is_punctuation(.paren_open)) return scan;
        if (pass.flags[scan] & paren_drops == 0) return null;
    }

    return null;
}

fn assertion_target_kept(
    comptime Kind: type,
    source: []const u8,
    tokens: []const Token,
    pair: struct { inner: *const NodeType(Kind), node: *const NodeType(Kind) },
) bool {
    const after = pair.node.token_end;

    assert(after > 0);
    assert(pair.inner.token_start < tokens.len);

    if (!walk.eql(tokens[pair.inner.token_start].text(source), "<")) return false;

    const held = following(tokens, after) orelse return false;
    const text = tokens[held].text(source);

    for (assignment_operators) |operator| {
        if (std.mem.eql(u8, text, operator)) return true;
    }

    return false;
}

fn let_led_kept(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
    inner: *const NodeType(Kind),
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    const node = &nodes[index];
    const above = &nodes[node.parent];

    assert(node.parent != none);
    assert(rules.parens(node.kind));

    if (above.child_first != index) return false;
    if (inner.token_end != inner.token_start + 1) return false;
    if (!walk.eql(tokens[inner.token_start].text(source), "let")) return false;

    const subscripted = switch (rules.chains(above.kind)) {
        .subscript => true,
        .call, .member => false,
        .none, .optional, .postfix, .template => return false,
    };

    const head = let_led_head(Kind, nodes, rules, node.parent) orelse return false;
    const first = nodes[head].child_first;
    if (first == none) return false;
    if (!let_led_first(
        tokens,
        .{ .from = nodes[first].token_start, .to = node.token_start },
    )) return false;
    if (rules.statements(nodes[head].kind)) return subscripted;
    if (rules.initializers(nodes[head].kind) != .head) return false;
    if (subscripted) return true;

    const after = following(tokens, nodes[first].token_end) orelse return false;
    return walk.eql(tokens[after].text(source), "of");
}

fn let_led_first(tokens: []const Token, bounds: Bounds) bool {
    assert(bounds.to < tokens.len);
    assert(tokens[bounds.to].is_punctuation(.paren_open));

    if (bounds.from > bounds.to) return false;

    for (bounds.from..bounds.to) |scan| {
        const kind = tokens[scan].kind;
        const blank = kind == .comment or kind == .newline or tokens[scan].length == 0;
        if (blank) continue;
        if (!tokens[scan].is_punctuation(.paren_open)) return false;
    }

    return true;
}

fn let_led_head(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    start: u32,
) ?u32 {
    assert(start < nodes.len);

    var held = start;

    assert(!rules.parens(nodes[start].kind));

    for (0..let_walk_max) |_| {
        const parent = nodes[held].parent;
        if (parent == none) return null;
        if (rules.initializers(nodes[parent].kind) != .none) return parent;

        held = parent;
    }

    return null;
}

fn cast_led_word(source: []const u8, token: Token) bool {
    assert(token.end() <= source.len);
    assert(cast_led_words.len > 0);

    for (cast_led_words) |word| {
        if (walk.eql(token.text(source), word)) return true;
    }

    return false;
}

fn moved_head(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
) ?u32 {
    assert(index < nodes.len);
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const node = &nodes[index];

    assert(rules.parens(node.kind));

    if (node.parent == none) return null;
    if (node.child_first == none) return null;

    if (arrow_body.leading(Kind, nodes, rules, index)) {
        if (!nodes[node.child_first].kind.is_node()) return null;
        if (!arrow_body.passes(Kind, rules, nodes[node.child_first].kind)) return null;
        return arrow_body.led(Kind, nodes, source, tokens, rules, node.child_first);
    }

    if (!statement_leading(Kind, nodes, rules, index)) return null;

    var held = node.child_first;
    if (!nodes[held].kind.is_node()) return null;
    if (!rules.passes(nodes[held].kind)) return null;

    for (0..statement_walk_max) |_| {
        const head = nodes[held].child_first;
        if (head == none) return null;
        if (!nodes[head].kind.is_node()) return null;
        if (prefixes(Kind, nodes, rules, head)) return null;
        if (rules.leads(nodes[head].kind)) return head;
        if (!rules.passes(nodes[head].kind)) return null;

        held = head;
    }

    return null;
}

fn statement_leading(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    index: u32,
) bool {
    assert(index < nodes.len);
    assert(rules.parens(nodes[index].kind));

    var held = index;

    for (0..statement_walk_max) |_| {
        const parent = nodes[held].parent;
        if (parent == none) return false;
        if (nodes[parent].child_first != held) return false;
        if (rules.statements(nodes[parent].kind)) return true;
        if (prefixes(Kind, nodes, rules, held)) return false;
        if (!statement_passes(Kind, rules, nodes[parent].kind)) return false;

        held = parent;
    }

    return false;
}

pub fn prefixes(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    index: u32,
) bool {
    assert(index < nodes.len);
    assert(nodes[index].parent < nodes.len);

    const parent = &nodes[nodes[index].parent];

    return rules.updates(parent.kind) and parent.token_start < nodes[index].token_start;
}

fn statement_passes(
    comptime Kind: type,
    comptime rules: *const RulesType(Kind),
    kind: Kind,
) bool {
    assert(kind.is_node());
    assert(kind != .error_node);

    return rules.passes(kind) or rules.parens(kind);
}

fn moved_wrapped(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
) bool {
    assert(index < nodes.len);
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const node = &nodes[index];

    assert(node.token_start <= node.token_end);

    if (!node.kind.is_node()) return false;
    if (!rules.leads(node.kind)) return false;

    var held = index;

    for (0..statement_walk_max) |_| {
        const parent = nodes[held].parent;
        if (parent == none) return false;
        if (nodes[parent].child_first != held) return false;

        if (rules.parens(nodes[parent].kind)) {
            if (held == index) return false;
            return moved_head(Kind, nodes, source, tokens, rules, parent) == index;
        }

        if (!rules.passes(nodes[parent].kind)) return false;
        if (prefixes(Kind, nodes, rules, held)) return false;

        held = parent;
    }

    return false;
}

fn dropped_hole(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
    inner: *const NodeType(Kind),
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    const node = &nodes[index];

    assert(node.parent != none);
    assert(inner.token_start <= inner.token_end);

    if (!hole_ternaries) return false;
    if (!rules.branches(inner.kind)) return false;
    if (!hole_seated(Kind, nodes, rules, index, &nodes[node.parent])) return false;
    return hole_flat(Kind, nodes, source, tokens, node.parent);
}

fn dropped_kept(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
    led_by: *const HeadedType(Kind),
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    const node = &nodes[index];
    const standing = solo.raised(Kind, nodes, rules, index);
    const above = &nodes[nodes[standing].parent];
    var heads = heads_of(Kind, nodes, rules, above, standing);
    const inner = led_by.inner;

    assert(node.parent != none);
    assert(above.child_first != none);

    heads.braced = inner.token_start < inner.token_end and
        tokens[inner.token_start].kind == .block_start;

    heads.plain = led_by.moved or plain_lead(Kind, source, tokens, inner);
    heads.statement = heads.statement and !led_by.moved;
    heads.bodied = heads.bodied and !led_by.moved;
    heads.single = inner.token_end == inner.token_start + 1;
    heads.called = callees_new and (chain_called(Kind, nodes, rules, inner) or
        walk.eql(tokens[inner.token_start].text(source), "import"));
    heads.decorated = decorator_plain(Kind, source, tokens, &nodes[node.child_first]);

    const first = above.child_first == standing;
    const pair: PlacedType(Kind) = .{ .node = node, .inner = inner, .above = above };
    const placed = pair_placed(Kind, nodes, source, tokens, rules, &pair, first);
    if (placed) |kept| return kept;

    const imported = import_queries and import_queried(Kind, nodes, rules, inner);
    if (imported) return false;

    const kind = solo.prefixed_kind(Kind, nodes, rules, inner);
    const head: ?Kind = if (inner.child_first == none) null else nodes[inner.child_first].kind;
    if (rules.drops(kind, above.kind, head, heads, first)) return false;
    return !nested(Kind, nodes, source, tokens, rules, .{ .inner = inner, .node = node });
}

fn dropped_headed(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
    inner: *const NodeType(Kind),
) bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    const parent = nodes[nodes[index].parent].kind;
    const chained = if (chain_heads) chain_head(Kind, nodes, rules, inner) else inner.child_first;

    const head_wraps = braced_heads and chained != none and
        wrapped(Kind, nodes, rules, chained, &nodes[chained]);

    if (!rules.braced(parent)) return true;
    if (head_wraps) return true;
    return !walk.eql(tokens[inner.token_start].text(source), "{");
}

fn signed(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    pair: *const PlacedType(Kind),
    first: bool,
) ?bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const inner = pair.inner;
    const above = pair.above;

    if (inner.token_end <= inner.token_start) return null;
    if (above.token_end <= above.token_start) return null;

    const operator = signed_operator(Kind, nodes, tokens, rules, above) orelse return null;
    const lead = tokens[inner.token_start].text(source);
    const text = operator_text(source, tokens, operator);

    assert(inner.token_start < tokens.len);
    assert(operator < tokens.len);

    return rules.signs(inner.kind, above.kind, lead, text, first);
}

fn sign_wrapped(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) bool {
    assert(nodes.len < none);
    assert(source.len <= std.math.maxInt(u32));
    assert(node.token_start <= node.token_end);
    assert(node.token_end <= tokens.len);

    if (node.parent == none) return false;

    const above = &nodes[node.parent];
    if (rules.mixes(node.kind)) return false;

    const first = above.child_first != none and &nodes[above.child_first] == node;
    const placed: PlacedType(Kind) = .{ .above = above, .inner = node, .node = node };

    return signed(Kind, nodes, source, tokens, rules, &placed, first) orelse false;
}

fn signed_operator(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    above: *const NodeType(Kind),
) ?u32 {
    assert(above.token_start < above.token_end);
    assert(above.token_end <= tokens.len);
    assert(nodes.len <= std.math.maxInt(u32));

    if (rules.unaries(above.kind)) return above.token_start;
    if (rules.mixes(above.kind)) return operator_of(Kind, nodes, tokens, above);
    return null;
}

fn plain_lead(
    comptime Kind: type,
    source: []const u8,
    tokens: []const Token,
    inner: *const NodeType(Kind),
) bool {
    if (inner.token_end <= inner.token_start) return false;
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const text = tokens[inner.token_start].text(source);
    const leads = [_][]const u8{ "async", "class", "function", "let", "{" };

    assert(inner.token_start < tokens.len);

    assert(text.len == tokens[inner.token_start].length);

    for (leads) |lead| {
        if (std.mem.eql(u8, text, lead)) return false;
    }

    return true;
}

fn decorator_plain(
    comptime Kind: type,
    source: []const u8,
    tokens: []const Token,
    inner: *const NodeType(Kind),
) bool {
    assert(source.len <= std.math.maxInt(u32));

    const start = inner.token_start;
    const end = inner.token_end;

    assert(start <= end);
    assert(end <= tokens.len);

    if (end <= start) return false;
    if (tokens[start].kind != .identifier) return false;
    if (decorator_literal(tokens[start].text(source))) return false;

    var at = start + 1;
    const dotted_next = at + 1 < end and walk.eql(tokens[at].text(source), ".");

    if (dotted_next) {
        const name = tokens[at + 1];

        const named = name.kind == .identifier or name.kind == .keyword or
            std.mem.startsWith(u8, name.text(source), "#");

        if (!named) return false;

        at += 2;
    }

    if (at == end) return true;
    if (!tokens[at].is_punctuation(.paren_open)) return false;
    return decorator_argued(tokens, .{ .end = end, .open = at });
}

fn decorator_literal(text: []const u8) bool {
    const literals = [_][]const u8{ "false", "null", "true" };

    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (literals) |literal| {
        if (walk.eql(text, literal)) return true;
    }

    return false;
}

fn decorator_argued(tokens: []const Token, bounds: struct { end: u32, open: u32 }) bool {
    var depth: u32 = 0;

    assert(bounds.open < bounds.end);
    assert(bounds.end <= tokens.len);

    for (bounds.open..bounds.end) |scan| {
        const token = tokens[scan];

        if (walk.is_open(token.kind)) depth += 1;

        if (walk.is_close(token.kind)) {
            if (depth == 0) return false;

            depth -= 1;

            if (depth == 0) return scan + 1 == bounds.end;
        }
    }

    return false;
}

fn plain_pair(
    comptime Kind: type,
    source: []const u8,
    tokens: []const Token,
    bounds: Pair,
    inner: *const NodeType(Kind),
) bool {
    assert(bounds.open < bounds.close);
    assert(bounds.close < tokens.len);

    if (!trivial(tokens, .{ .from = bounds.open + 1, .to = inner.token_start })) return false;
    if (!trivial(tokens, .{ .from = inner.token_end, .to = bounds.close })) return false;
    if (!walk.eql(tokens[bounds.open].text(source), "(")) return false;
    return walk.eql(tokens[bounds.close].text(source), ")");
}

fn paren_core(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) NodeType(Kind) {
    assert(nodes.len <= std.math.maxInt(u32));

    var core = node.*;

    for (0..paren_nest_max) |_| {
        if (!nested_parens) break;

        if (!rules.parens(core.kind)) {
            if (!solo.holds(Kind, nodes, rules, &core)) break;
        }

        if (core.child_first == none) break;

        assert(core.child_first < nodes.len);

        core = nodes[core.child_first];
    }

    assert(core.token_start <= core.token_end);

    return core;
}

fn operator_text(source: []const u8, tokens: []const Token, at: u32) []const u8 {
    assert(at < tokens.len);
    assert(tokens[at].end() <= source.len);

    if (!operator_runs) return tokens[at].text(source);

    var last = at;

    for (at + 1..tokens.len) |index| {
        const next = tokens[index];

        if (!walk.eql(tokens[last].text(source), ">")) break;
        if (!walk.eql(next.text(source), ">")) break;
        if (tokens[last].end() != next.offset) break;

        last += 1;
    }

    return source[tokens[at].offset..tokens[last].end()];
}

fn nested_operand(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) bool {
    if (!rules.mixes(node.kind)) return false;
    if (node.parent == none) return false;
    if (node.token_end == 0) return false;
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const parent = &nodes[node.parent];
    if (!rules.mixes(parent.kind)) return false;

    const above = operator_of(Kind, nodes, tokens, parent) orelse return false;
    const held = operator_of(Kind, nodes, tokens, node) orelse return false;
    const outer = operator_text(source, tokens, above);

    assert(above < tokens.len);
    assert(held < tokens.len);

    return !rules.nests(outer, operator_text(source, tokens, held), node.token_start > above);
}

fn hole_ternary(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
    node: *const NodeType(Kind),
) bool {
    assert(index < nodes.len);
    assert(node.token_start <= node.token_end);

    if (!rules.branches(node.kind)) return false;
    if (node.parent == none) return false;
    if (node.token_end == 0) return false;
    if (!hole_seated(Kind, nodes, rules, index, &nodes[node.parent])) return false;
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    return hole_flat(Kind, nodes, source, tokens, node.parent);
}

fn hole_seated(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    at: u32,
    parent: *const NodeType(Kind),
) bool {
    assert(at < nodes.len);

    const body = rules.arrows(parent.kind) and child_last(Kind, nodes, parent) == at;

    assert(parent.child_first != none);

    if (body) return true;
    if (!rules.branches(parent.kind)) return false;

    const second = nodes[parent.child_first].sibling_next;
    if (second != at) return false;

    const third = nodes[second].sibling_next;
    if (third == none) return false;
    return nodes[third].sibling_next == none;
}

fn hole_flat(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    from: u32,
) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(from == none or from < nodes.len);

    var above = from;

    assert(tokens.len < none);

    for (0..hole_walk_max) |_| {
        if (above == none) return false;

        const held = &nodes[above];
        const holed = held.token_end > 0 and
            walk.eql(tokens[held.token_start].text(source), "${");

        if (holed) return !spans_lines(
            source,
            tokens,
            .{ .from = held.token_start, .to = held.token_end },
        );

        above = held.parent;
    }

    return false;
}

fn parted_after(
    comptime Kind: type,
    source: []const u8,
    tokens: []const Token,
    node: *const NodeType(Kind),
) bool {
    if (node.token_end == 0) return false;
    if (node.token_end > tokens.len) return false;

    const end = tokens[node.token_end - 1].end();

    assert(end <= source.len);
    assert(node.token_end <= tokens.len);

    for (tokens[node.token_end..]) |token| {
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;
        return std.mem.findScalar(u8, source[end..token.offset], '\n') != null;
    }

    return false;
}

fn nested(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    pair: struct { inner: *const NodeType(Kind), node: *const NodeType(Kind) },
) bool {
    if (!rules.mixes(pair.inner.kind)) return false;
    if (pair.node.parent == none) return false;
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const parent = &nodes[pair.node.parent];
    if (!rules.mixes(parent.kind)) return false;

    const above = operator_of(Kind, nodes, tokens, parent) orelse return false;
    const held = operator_of(Kind, nodes, tokens, pair.inner) orelse return false;
    const outer = operator_text(source, tokens, above);

    assert(above < tokens.len);
    assert(held < tokens.len);

    return rules.nests(outer, operator_text(source, tokens, held), pair.node.token_start > above);
}

fn chain_head(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) u32 {
    var head = node.child_first;

    assert(head == none or head < nodes.len);

    for (0..chain_head_max) |_| {
        if (head == none) break;
        if (rules.parens(node.kind)) break;
        if (!chained_kinds(Kind, rules, .{ .inner = nodes[head].kind, .outer = node.kind })) break;

        head = nodes[head].child_first;
    }

    assert(head == none or head < nodes.len);

    return head;
}

fn chained_kinds(
    comptime Kind: type,
    comptime rules: *const RulesType(Kind),
    kinds: struct { inner: Kind, outer: Kind },
) bool {
    assert(kinds.inner.is_node());
    assert(kinds.outer.is_node());

    const cast_match = cast_chains and rules.casts(kinds.inner) and rules.casts(kinds.outer);
    const result = kinds.inner == kinds.outer or cast_match;

    if (kinds.inner == kinds.outer) assert(result);
    if (!result) assert(kinds.inner != kinds.outer);

    return result;
}

fn called_bare(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    node: *const NodeType(Kind),
) bool {
    assert(node.token_end > 0);
    assert(node.child_first == none or node.child_first < nodes.len);
    assert(source.len <= std.math.maxInt(u32));

    if (node.child_first != none) {
        const callee = &nodes[node.child_first];

        const parenthesized = callee_parens and callee.sibling_next == none and
            callee.token_end == node.token_end;

        if (parenthesized) return true;
    }

    const last = node.token_end - 1;
    if (last >= tokens.len) return false;
    return !walk.eql(tokens[last].text(source), ")");
}

fn ended(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
) void {
    assert(pass.source.len <= std.math.maxInt(u32));
    assert(pass.flags.len == pass.tokens.len);

    const nodes = tree.slice();
    const marks: Marks = .{ .flags = pass.flags, .pairs = &pass.pairs };

    assert(pass.pairs.opens.len == pass.tokens.len);

    for (0..nodes.len) |index| {
        ended_node(Kind, nodes, pass.source, pass.tokens, rules, @intCast(index), &marks);
    }
}

fn ended_node(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
    marks: *const Marks,
) void {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    const node = &nodes[index];
    const pairs = marks.pairs;

    const wrapping = (wrapped(Kind, nodes, rules, index, node) or
        sign_wrapped(Kind, nodes, source, tokens, rules, node) or
        moved_wrapped(Kind, nodes, source, tokens, rules, index) or
        default_wrapped(Kind, nodes, source, tokens, rules, node) or
        jump_wrap.led(Kind, nodes, source, tokens, rules, index)) and
        !lone_separated(Kind, nodes, source, tokens, node);

    const asied = wrapping and rules.bodies(node.kind) and
        parted_after(Kind, source, tokens, node);

    assert(node.token_start <= node.token_end);
    assert(pairs.closes.len == tokens.len);

    if (asied) flag_set(marks.flags, node.token_end - 1, end_owed);

    const counted = (wrapping and !asied) or
        ended_paren(Kind, nodes, source, tokens, rules, index);

    if (counted) {
        const fits = node.token_end > 0 and node.token_start < pairs.opens.len and
            node.token_end - 1 < pairs.closes.len;

        if (!fits) return;

        pairs.opens[ended_opened(Kind, nodes, source, tokens, rules, node)] += 1;
        pairs.closes[node.token_end - 1] += 1;
    }

    ended_marks(Kind, nodes, source, tokens, rules, index, marks);
}

fn ended_opened(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) u32 {
    assert(nodes.len < none);
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const start = cast.opened(source, tokens, node.token_start);
    if (!rules.soles(node.kind)) return start;

    var at = node.parent;

    for (0..nodes.len) |_| {
        if (at == none) break;

        const above = &nodes[at];

        if (rules.prefixes(above.kind)) return above.token_start;
        if (!rules.soles(above.kind)) break;
        if (above.token_start != node.token_start) break;

        at = above.parent;
    }

    return start;
}

fn default_wrapped(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) bool {
    assert(node.token_start <= node.token_end);
    assert(nodes.len < none);

    if (node.parent == none) return false;
    if (node.token_start >= tokens.len) return false;
    if (!rules.defaults(node.kind)) return false;
    if (rules.parens(nodes[node.parent].kind)) return false;

    const word = preceding(tokens, node.token_start) orelse return false;
    if (!walk.eql(tokens[word].text(source), "default")) return false;

    const exported = preceding(tokens, word) orelse return false;
    return walk.eql(tokens[exported].text(source), "export");
}

fn ended_paren(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
) bool {
    assert(index < nodes.len);
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const node = &nodes[index];

    assert(node.token_start <= node.token_end);

    const nests = nests_parens and nested_operand(Kind, nodes, source, tokens, rules, node);
    if (nests) return true;
    if (loop_tested(Kind, nodes, tokens, rules, node.kind, node) orelse false) return true;

    const hole = hole_ternaries and hole_ternary(Kind, nodes, source, tokens, rules, index, node);
    if (hole) return true;
    if (mixed(Kind, nodes, source, tokens, rules, node)) return true;
    return coalesced(Kind, nodes, source, tokens, rules, node);
}

fn ended_marks(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    index: u32,
    marks: *const Marks,
) void {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));
    assert(index < nodes.len);

    const node = &nodes[index];
    const flags = marks.flags;
    const calls = marks.pairs.calls;

    const bare = call_parens and rules.calls(node.kind) and node.token_end > 0 and
        called_bare(Kind, nodes, source, tokens, node);

    const call_fits = bare and node.token_end - 1 < calls.len;

    assert(calls.len == tokens.len);
    assert(flags.len == tokens.len);

    if (call_fits) {
        const call_at = &calls[node.token_end - 1];

        call_at.* += 1 + callee_flags(Kind, nodes, rules, node);
    }

    if (rules.opens(node.kind)) flag_set(flags, node.token_start, jsx_opens);

    if (rules.names(node.kind)) {
        for (node.token_start..node.token_end) |position| {
            flag_set(flags, position, name_words);
        }
    }

    if (rules.operators(node.kind)) operated(Kind, nodes, tokens, node, flags);
    if (rules.queries(node.kind)) queried(Kind, nodes, tokens, node, flags);
    if (node.token_end == 0) return;
    if (node.token_end > tokens.len) return;

    const parent = if (node.parent == none) node.kind else nodes[node.parent].kind;
    const listed = node.parent != none and rules.lists(parent) and node.sibling_next == none;
    const bodiless = rules.bodiless(node.kind) and tokens[node.token_end - 1].kind != .block_end;

    if (bodiless) {
        flag_set(flags, node.token_end - 1, end_owed);

        return;
    }

    const mark = ended_mark(
        Kind,
        rules,
        .{ .kind = node.kind, .parent = parent },
        listed,
    ) orelse return;

    flag_set(flags, node.token_end - 1, mark);
}

fn ended_mark(
    comptime Kind: type,
    comptime rules: *const RulesType(Kind),
    kinds: struct { kind: Kind, parent: Kind },
    listed: bool,
) ?u16 {
    assert(kinds.kind.is_node());
    assert(kinds.parent.is_node());

    if (rules.denies(kinds.kind, kinds.parent)) return end_denied;
    if (!rules.owes(kinds.kind, kinds.parent)) return null;
    if (listed) return null;

    assert(rules.owes(kinds.kind, kinds.parent));
    assert(!rules.denies(kinds.kind, kinds.parent));

    return end_owed;
}

fn separated(pass: *const MarkPass) void {
    assert(pass.flags.len == pass.tokens.len);
    assert(pass.moves.len == pass.tokens.len);
    assert(pass.source.len < none);

    if (!comment_ends) return;

    const flags = pass.flags;
    const moves = pass.moves;
    const source = pass.source;
    const tokens = pass.tokens;
    var depth: u32 = 0;
    var jumped: u32 = none;
    var jumps: [frame_depth_max]bool = @splat(false);
    var parens: [frame_depth_max]bool = @splat(false);

    for (tokens, 0..) |token, index| {
        const position: u32 = @intCast(index);

        if (walk.is_open(token.kind)) {
            if (depth < frame_depth_max) {
                jumps[depth] = jump_opened(source, tokens, flags, position);
                parens[depth] = token.is_punctuation(.paren_open);
            }

            depth += 1;
        }

        if (walk.is_close(token.kind)) {
            depth -|= 1;

            const shuts = depth < frame_depth_max and jumps[depth];
            if (shuts) jumped = position;
            if (moves[position] == move_elements) jumped = position;
        }

        if (token.kind == .comment) jumped = none;

        if (!token.is_punctuation(.semicolon)) continue;
        if (flags[position] & paren_drops != 0) continue;

        const trailed = jumped != none and following(tokens, jumped + 1) == position;
        if (trailed) continue;

        const held = separated_held(source, tokens, flags, position) orelse continue;
        const last = separated_last(tokens, flags, .{ .from = held - 1, .to = position });
        const ends = flags[last] & end_owed != 0 or separating(tokens[held - 1]);
        const looped = depth > 0 and depth <= frame_depth_max and parens[depth - 1];
        const clause = looped and ends;
        if (clause) continue;

        flags[position] |= paren_drops;

        const first = separated_code(tokens, flags, held);

        for (flags[first..position]) |*flag| flag.* &= ~end_owed;

        flags[last] |= end_owed;
    }
}

fn separated_last(tokens: []const Token, flags: []const u16, bounds: Bounds) u32 {
    assert(bounds.from < bounds.to);
    assert(bounds.to < tokens.len);
    assert(flags.len == tokens.len);

    var last = bounds.from;

    for (bounds.from + 1..bounds.to) |scan| {
        const token = tokens[scan];
        if (token.length == 0) continue;
        if (!token.is_punctuation(.paren_close)) break;
        if (flags[scan] & paren_drops == 0) break;

        last = @intCast(scan);
    }

    assert(last < bounds.to);

    return last;
}

fn separated_code(tokens: []const Token, flags: []const u16, held: u32) u32 {
    assert(held > 0);
    assert(held <= tokens.len);
    assert(flags.len == tokens.len);

    var scan = held - 1;

    for (0..held) |_| {
        const token = tokens[scan];
        const drops = flags[scan] & paren_drops != 0;
        const blank = token.length == 0 or token.kind == .newline;
        const passes = drops or blank or token.kind == .comment;

        if (!passes) break;
        if (scan == 0) break;

        scan -= 1;
    }

    assert(scan < held);

    return scan;
}

fn jump_opened(source: []const u8, tokens: []const Token, flags: []const u16, open: u32) bool {
    assert(source.len < none);
    assert(open < tokens.len);
    assert(flags.len == tokens.len);

    if (!tokens[open].is_punctuation(.paren_open)) return false;
    if (flags[open] & paren_drops == 0) return false;
    if (open == 0) return false;

    const text = tokens[open - 1].text(source);
    return walk.eql(text, "return") or walk.eql(text, "throw");
}

fn separated_held(
    source: []const u8,
    tokens: []const Token,
    flags: []const u16,
    position: u32,
) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(position < tokens.len);

    var enclosed = false;
    var held = position;
    var stood = false;

    assert(flags.len == tokens.len);

    for (0..position) |_| {
        const before = tokens[held - 1];
        const drops_before = flags[held - 1] & paren_drops != 0;
        const skips = before.length == 0 or before.kind == .newline or drops_before;

        if (skips) {
            const closes = comment_enclosed and walk.is_close(before.kind) and drops_before;

            enclosed = enclosed or closes;
            held -= 1;

            continue;
        }

        if (before.kind != .comment) break;
        if (!stands(source, tokens, held - 1, enclosed)) break;

        held -= 1;
        stood = true;
    }

    if (!stood) return null;
    if (held == 0) return null;

    assert(held < position);

    return held;
}

fn stands(source: []const u8, tokens: []const Token, position: u32, enclosed: bool) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(position < tokens.len);

    const token = tokens[position];
    const lined_comment = !enclosed and std.mem.startsWith(u8, token.text(source), "//");

    assert(token.kind == .comment);

    if (lined_comment) return true;

    var held = position;

    for (0..position) |_| {
        const before = tokens[held - 1];
        const skips = before.length == 0 or before.kind == .newline;

        if (skips) {
            held -= 1;

            continue;
        }

        return std.mem.findScalar(u8, source[before.end()..token.offset], '\n') != null;
    }

    return false;
}

fn operator_of(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    tokens: []const Token,
    node: *const NodeType(Kind),
) ?u32 {
    if (node.child_first == none) return null;
    assert(tokens.len <= std.math.maxInt(u32));
    if (node.child_first != none) assert(node.child_first < nodes.len);

    const start = nodes[node.child_first].token_end;
    const stop = @min(node.token_end, tokens.len);

    assert(node.child_first < nodes.len);

    assert(stop <= tokens.len);

    if (start >= stop) return null;

    for (start..stop) |scan| {
        if (tokens[scan].kind != .comment) {
            assert(scan < stop);

            return @intCast(scan);
        }
    }

    return null;
}

fn mixed(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) bool {
    if (!rules.mixes(node.kind)) return false;
    if (node.parent == none) return false;
    if (node.token_end == 0) return false;
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const parent = &nodes[node.parent];
    if (!rules.mixes(parent.kind)) return false;

    const inner = operator_of(Kind, nodes, tokens, node) orelse return false;
    const outer = operator_of(Kind, nodes, tokens, parent) orelse return false;
    const held = tokens[inner].text(source);
    const above = tokens[outer].text(source);

    assert(inner < tokens.len);
    assert(outer < tokens.len);

    return logical(held) and logical(above) and !std.mem.eql(u8, held, above);
}

fn coalescing(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    inner: *const NodeType(Kind),
    parent: Kind,
) bool {
    assert(inner.token_start <= inner.token_end);
    assert(tokens.len < none);

    if (!coalesce_parens) return false;
    if (!rules.mixes(inner.kind)) return false;
    if (!rules.branches(parent)) return false;
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));

    const held = operator_of(Kind, nodes, tokens, inner) orelse return false;
    return walk.eql(tokens[held].text(source), "??");
}

fn coalesced(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) bool {
    assert(node.token_start <= node.token_end);
    assert(tokens.len < none);

    if (!coalesce_parens) return false;
    if (!rules.mixes(node.kind)) return false;
    if (node.parent == none) return false;
    if (node.token_end == 0) return false;
    if (!rules.branches(nodes[node.parent].kind)) return false;
    assert(source.len <= std.math.maxInt(u32));

    const inner = operator_of(Kind, nodes, tokens, node) orelse return false;
    return walk.eql(tokens[inner].text(source), "??");
}

fn heads_a_statement(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    index: u32,
    body: bool,
) bool {
    assert(index < nodes.len);

    var held = index;

    assert(nodes.len < none);

    for (0..statement_walk_max) |_| {
        const node = &nodes[held];
        if (node.parent == none) return false;

        const parent = &nodes[node.parent];
        if (rules.statements(parent.kind)) return parent.child_first == held;
        if (prefixes(Kind, nodes, rules, held)) return false;

        const arrowed = body and rules.arrows(parent.kind);
        if (arrowed) return node.sibling_next == none and parent.child_first != held;
        if (parent.child_first != held) return false;
        if (!statement_passes(Kind, rules, parent.kind)) return false;

        held = node.parent;
    }

    return false;
}

fn pair_placed(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    pair: *const PlacedType(Kind),
    first: bool,
) ?bool {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const above = pair.above;

    const doubled = double_pairs and rules.parens(above.kind) and
        !header_paren(source, tokens, above.token_start);

    assert(pair.node.parent != none);
    assert(above.token_start <= pair.node.token_start);

    if (doubled) return false;
    if (loop_tested(Kind, nodes, tokens, rules, pair.inner.kind, pair.node)) |tested| return tested;
    return signed(Kind, nodes, source, tokens, rules, pair, first);
}

fn loop_tested(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    kind: Kind,
    node: *const NodeType(Kind),
) ?bool {
    assert(kind.is_node());

    var at = node.parent;

    assert(at == none or at < nodes.len);
    assert(tokens.len < none);

    if (!loop_tests) return null;

    for (0..loop_test_walk_max) |_| {
        if (at == none) return null;

        const above = &nodes[at];
        const tests = rules.tests(kind, above.kind) orelse return null;
        if (tests) return loop_clause(Kind, tokens, .{ .header = above, .node = node }) == 1;

        at = above.parent;
    }

    return null;
}

fn loop_clause(
    comptime Kind: type,
    tokens: []const Token,
    pair: struct { header: *const NodeType(Kind), node: *const NodeType(Kind) },
) u32 {
    assert(tokens.len <= std.math.maxInt(u32));

    var count: u32 = 0;
    var depth: u32 = 0;

    assert(pair.header.token_start <= pair.header.token_end);
    assert(pair.node.token_start <= pair.node.token_end);

    if (pair.header.token_start >= pair.node.token_start) return 0;

    for (pair.header.token_start..pair.node.token_start) |position| {
        if (position >= tokens.len) break;

        const token = tokens[position];

        const opens = token.kind == .block_start or token.is_punctuation(.bracket_open) or
            token.is_punctuation(.paren_open);

        const closes = token.kind == .block_end or token.is_punctuation(.bracket_close) or
            token.is_punctuation(.paren_close);

        const clause = token.is_punctuation(.semicolon) and depth == 1;

        if (opens) depth += 1;
        if (closes) depth -|= 1;
        if (clause) count += 1;
    }

    assert(count <= pair.node.token_start - pair.header.token_start);

    return count;
}

fn lone_separated(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    node: *const NodeType(Kind),
) bool {
    assert(node.token_start <= node.token_end);
    assert(nodes.len < none);

    if (node.child_first == none) return false;
    if (nodes[node.child_first].sibling_next != none) return false;
    if (node.token_start >= tokens.len) return false;
    assert(source.len <= std.math.maxInt(u32));

    const lead = tokens[node.token_start].text(source);
    return std.mem.eql(u8, lead, "&") or std.mem.eql(u8, lead, "|");
}

fn wrapped(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    index: u32,
    node: *const NodeType(Kind),
) bool {
    if (node.parent == none) return false;
    if (node.token_end == 0) return false;
    assert(index < none);
    assert(index < nodes.len);

    const imported = import_queries and import_queried(Kind, nodes, rules, node);
    if (imported) return false;

    const standing = solo.raised(Kind, nodes, rules, index);
    const first = nodes[nodes[standing].parent].child_first == standing;
    const at = wrapped_chain(Kind, nodes, rules, nodes[standing].parent, first);
    const parent = &nodes[at];
    const above = wrapped_above(Kind, nodes, rules, parent);
    const ancestor: ?Kind = if (above == none) null else nodes[above].kind;

    const callee = callees_new and first and rules.calls(parent.kind) and
        rules.links(node.kind) and chain_called(Kind, nodes, rules, node);

    assert(index < nodes.len);

    assert(at < nodes.len);

    if (chain_keep.destructuring_default(Kind, nodes, rules, standing)) return false;
    if (callee) return true;

    const kind = solo.prefixed_kind(Kind, nodes, rules, node);
    return rules.wraps(kind, parent.kind, ancestor, first);
}

fn wrapped_chain(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    from: u32,
    first: bool,
) u32 {
    assert(from < nodes.len);

    var at = from;

    assert(nodes.len < none);

    for (0..chain_head_max) |_| {
        const outer = nodes[at].parent;

        if (!chain_heads) break;
        if (!first) break;
        if (outer == none) break;
        if (rules.parens(nodes[at].kind)) break;
        const chained = chained_kinds(
            Kind,
            rules,
            .{ .inner = nodes[at].kind, .outer = nodes[outer].kind },
        );

        if (!chained) break;
        if (nodes[outer].child_first != at) break;

        at = outer;
    }

    return at;
}

fn wrapped_above(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) u32 {
    const above = node.parent;

    assert(above == none or above < nodes.len);
    assert(node.child_first != none);

    if (!paren_ancestors) return above;
    if (above == none) return above;
    if (rules.parens(node.kind)) return above;
    if (!rules.parens(nodes[above].kind)) return above;
    if (nodes[above].parent == none) return above;
    return nodes[above].parent;
}

fn callee_flags(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) u32 {
    assert(nodes.len < none);

    const called = (callees_new and callee_called(Kind, nodes, rules, node)) or
        (callee_wraps and callee_wrapped(Kind, nodes, rules, node));

    assert(node.token_start <= node.token_end);

    return if (called) calls_after else 0;
}

fn callee_wrapped(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) bool {
    if (node.child_first == none) return false;

    assert(node.child_first < nodes.len);
    assert(nodes[node.child_first].parent != none);

    return wrapped(Kind, nodes, rules, node.child_first, &nodes[node.child_first]);
}

fn callee_called(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) bool {
    if (node.child_first == none) return false;
    if (node.child_first != none) assert(node.child_first < nodes.len);

    const callee = &nodes[node.child_first];

    assert(node.child_first < nodes.len);

    assert(callee.parent != none);

    return rules.links(callee.kind) and chain_called(Kind, nodes, rules, callee);
}

fn chain_called(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    inner: *const NodeType(Kind),
) bool {
    var held = inner.*;

    assert(inner.child_first == none or inner.child_first < nodes.len);
    assert(nodes.len < none);

    for (0..operand_walk_max) |_| {
        if (held.child_first == none) return false;

        const linking = rules.links(held.kind) or rules.parens(held.kind);
        if (!linking) return false;

        held = nodes[held.child_first];

        if (rules.invokes(held.kind)) return true;
    }

    return false;
}

fn import_queried(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) bool {
    var child = node.child_first;

    assert(child == none or child < nodes.len);
    assert(nodes.len < none);

    for (0..operand_walk_max) |_| {
        if (child == none) return false;
        if (rules.imports(node.kind, nodes[child].kind)) return true;

        child = nodes[child].child_first;
    }

    return false;
}

fn queried(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    tokens: []const Token,
    node: *const NodeType(Kind),
    flags: []u16,
) void {
    var child = node.child_first;

    assert(child == none or child < nodes.len);
    assert(flags.len == tokens.len);

    for (0..operand_walk_max) |_| {
        const next = if (child == none) none else nodes[child].sibling_next;
        if (next == none) return;

        spaced(tokens, .{ .from = nodes[child].token_end, .to = nodes[next].token_start }, flags);
        child = next;
    }
}

fn spaced(tokens: []const Token, bounds: Bounds, flags: []u16) void {
    assert(flags.len == tokens.len);
    assert(bounds.from < none);
    assert(bounds.to < none);

    const stop = @min(bounds.to, tokens.len);

    assert(stop <= tokens.len);

    if (bounds.from >= stop) return;

    for (bounds.from..stop) |position| {
        if (tokens[position].kind == .comment) continue;

        flag_set(flags, position, operator_spaced);
    }
}

fn operated(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    tokens: []const Token,
    node: *const NodeType(Kind),
    flags: []u16,
) void {
    var before: u32 = none;
    var last = node.child_first;

    assert(last == none or last < nodes.len);
    assert(flags.len == tokens.len);

    for (0..operand_walk_max) |_| {
        if (last == none) break;
        if (nodes[last].sibling_next == none) break;

        before = last;
        last = nodes[last].sibling_next;
    }

    if (before == none) return;
    if (last == none) return;

    spaced(tokens, .{ .from = nodes[before].token_end, .to = nodes[last].token_start }, flags);
}

fn typed(comptime Kind: type, tree: *const TreeType(Kind), marks: *const MarkPass) void {
    assert(marks.source.len <= std.math.maxInt(u32));
    assert(marks.tokens.len <= std.math.maxInt(u32));

    const nodes = tree.slice();

    assert(tree.count() < none);
    assert(marks.flags.len < none);

    for (nodes) |*node| {
        if (node.kind.category() != .type) {
            if (!import_typed(Kind, nodes, marks.source, marks.tokens, node)) continue;
        }

        flag_set(marks.flags, node.token_start, type_nodes);
    }
}

fn import_typed(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    node: *const NodeType(Kind),
) bool {
    if (node.parent == none) return false;
    if (nodes[node.parent].kind.category() != .type) return false;
    if (node.token_start >= tokens.len) return false;
    assert(source.len <= std.math.maxInt(u32));

    return walk.eql(tokens[node.token_start].text(source), "import");
}

fn coded(tokens: []const Token, bounds: Bounds) ?u32 {
    assert(tokens.len < none);
    assert(bounds.to < none);

    const stop = @min(bounds.to, tokens.len);

    assert(stop <= tokens.len);

    if (bounds.from >= stop) return null;

    for (bounds.from..stop) |scan| {
        const token = tokens[scan];
        const blank = token.kind == .comment or token.kind == .newline or token.length == 0;

        if (!blank) {
            assert(scan < stop);

            return @intCast(scan);
        }
    }

    return null;
}

fn coded_before(tokens: []const Token, position: u32) ?u32 {
    assert(position <= tokens.len);

    var scan = position;

    assert(tokens.len < none);

    for (0..position) |_| {
        scan -= 1;

        assert(scan < position);

        const token = tokens[scan];
        const blank = token.kind == .comment or token.kind == .newline or token.length == 0;
        if (!blank) return scan;
    }

    return null;
}

fn suffixed(source: []const u8, tokens: []const Token, bounds: Anchor) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(bounds.close < tokens.len);
    assert(bounds.anchor < bounds.close);

    const ends_block = tokens[bounds.anchor].kind == .block_end;
    const unargued = ends_block and argued_body(source, tokens, bounds) == null;

    if (!paren_suffixes) return false;
    if (unargued) return false;

    const comment = suffixed_comment(tokens, bounds) orelse return false;
    const token = tokens[comment];
    if (token.kind != .comment) return false;
    if (!std.mem.startsWith(u8, token.text(source), "//")) return false;
    return std.mem.findScalar(u8, source[tokens[bounds.anchor].end()..token.offset], '\n') == null;
}

fn suffixed_comment(tokens: []const Token, bounds: Anchor) ?u32 {
    var found: ?u32 = null;

    assert(bounds.anchor < bounds.close);
    assert(bounds.close < tokens.len);

    for (bounds.anchor + 1..bounds.close) |held| {
        if (tokens[held].kind == .newline) continue;
        if (tokens[held].length == 0) continue;
        if (found != null) return null;

        found = @intCast(held);
    }

    const at = found orelse return null;

    assert(at > bounds.anchor);
    assert(at < bounds.close);

    return at;
}

fn argued_body(source: []const u8, tokens: []const Token, bounds: Anchor) ?u32 {
    assert(bounds.anchor < tokens.len);
    assert(bounds.close < tokens.len);

    if (!argued_suffixes) return null;
    if (tokens[bounds.anchor].kind != .block_end) return null;
    assert(source.len <= std.math.maxInt(u32));

    const brace_at = argued_brace(source, tokens, bounds.anchor) orelse return null;
    if (tokens[brace_at].kind != .block_start) return null;
    if (tokens[brace_at].length != 1) return null;

    const open = written_before(tokens, brace_at) orelse return null;
    if (!tokens[open].is_punctuation(.paren_open)) return null;

    const arrow = written_before(tokens, open) orelse return null;
    if (!walk.eql(tokens[arrow].text(source), "=>")) return null;

    const call = written_after(tokens, bounds.close) orelse return null;
    if (!tokens[call].is_punctuation(.paren_close)) return null;
    return call;
}

fn argued_brace(source: []const u8, tokens: []const Token, anchor: u32) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(anchor < tokens.len);

    var depth: u32 = 0;
    var scan = anchor;

    assert(tokens[anchor].kind == .block_end);

    for (0..anchor + 1) |_| {
        const token = tokens[scan];
        const opens = token.kind == .block_start or walk.substituting(source, token);

        if (token.kind == .block_end) depth += 1;

        if (opens) {
            if (depth == 0) return null;

            depth -= 1;

            if (depth == 0) return scan;
        }

        if (scan == 0) return null;

        scan -= 1;
    }

    return null;
}

fn lone_dropped(moved: *const MovedSource, tokens: []const Token, position: u32) ?u32 {
    assert(moved.source.len <= std.math.maxInt(u32));
    assert(position < tokens.len);

    var scan = position;

    assert(moved.moves.len == tokens.len);

    if (!lone_drops) return null;

    for (0..position) |_| {
        const before = scan - 1;
        const token = tokens[before];

        if (token.length > 0) {
            const gap = moved.source[token.end()..tokens[scan].offset];
            if (std.mem.findScalar(u8, gap, '\n') != null) break;
            if (moved.moves[before] != move_drops) return null;
        }

        scan = before;
    }

    const end = tokens[position].end();
    const rest = moved.source[end..];
    const after = std.mem.findNone(u8, rest, " \t\r") orelse return null;
    if (rest[after] != '\n') return null;
    assert(end + @as(u32, @intCast(after)) + 1 <= moved.source.len);

    return end + @as(u32, @intCast(after)) + 1;
}

fn asserted_after(source: []const u8, tokens: []const Token, close: u32) bool {
    assert(close < tokens.len);
    assert(tokens.len < none);

    const after = written_after(tokens, close) orelse return false;
    if (walk.eql(tokens[after].text(source), "as")) return true;
    return walk.eql(tokens[after].text(source), "satisfies");
}

fn arrow_paired(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
) void {
    assert(pass.pairs.opens.len == pass.tokens.len);
    assert(pass.pairs.closes.len == pass.tokens.len);
    assert(pass.source.len <= std.math.maxInt(u32));

    if (!arrow_pairs) return;

    for (tree.slice()) |*node| {
        if (!rules.arrows(node.kind)) continue;
        if (node.token_end > pass.tokens.len) continue;

        const head = arrow_head(
            pass.source,
            pass.tokens,
            .{ .end = node.token_end, .start = node.token_start },
        ) orelse continue;
        if (pass.pairs.opens[head] != 0) continue;
        if (pass.pairs.closes[head] != 0) continue;

        pass.pairs.opens[head] += 1;
        pass.pairs.closes[head] += 1;
    }
}

fn initialized(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
) void {
    assert(pass.source.len <= std.math.maxInt(u32));

    const nodes = tree.slice();

    assert(pass.flags.len == pass.tokens.len);
    assert(pass.pairs.opens.len == pass.tokens.len);

    if (!initializer_parens) return;

    for (nodes, 0..) |*node, index| {
        if (!rules.mixes(node.kind)) continue;
        if (node.token_end == 0) continue;
        if (node.token_end > pass.tokens.len) continue;
        if (!operated_in(Kind, nodes, pass.source, pass.tokens, node)) continue;
        if (!jump_wrap.initializer_held(Kind, nodes, rules, @intCast(index))) continue;

        const above = &nodes[node.parent];

        if (rules.parens(above.kind)) {
            pass.flags[above.token_start] &= ~paren_drops;
            pass.flags[above.token_end - 1] &= ~paren_drops;

            continue;
        }

        if (pass.pairs.opens[node.token_start] == std.math.maxInt(u16)) continue;
        if (pass.pairs.closes[node.token_end - 1] == std.math.maxInt(u16)) continue;

        pass.pairs.opens[node.token_start] += 1;
        pass.pairs.closes[node.token_end - 1] += 1;
    }
}

fn operated_in(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    node: *const NodeType(Kind),
) bool {
    assert(node.token_start <= node.token_end);
    assert(node.token_end <= tokens.len);

    if (node.child_first == none) return false;
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));

    const left = &nodes[node.child_first];
    const operator = coded(tokens, .{ .from = left.token_end, .to = node.token_end }) orelse
        return false;

    return walk.eql(tokens[operator].text(source), "in");
}

fn arrow_head(source: []const u8, tokens: []const Token, bounds: LoneRange) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(bounds.start <= bounds.end);
    assert(tokens.len <= std.math.maxInt(u32));

    const count: u32 = @intCast(tokens.len);
    var head = coded(tokens, .{ .from = bounds.start, .to = count }) orelse return null;
    var after = coded(tokens, .{ .from = head + 1, .to = count }) orelse return null;

    const asynced = walk.eql(tokens[head].text(source), "async") and
        tokens[after].kind == .identifier;

    assert(bounds.end <= tokens.len);

    if (asynced) {
        head = after;
        after = coded(tokens, .{ .from = head + 1, .to = count }) orelse return null;
    }

    const worded = tokens[head].kind == .identifier or tokens[head].kind == .keyword;
    const bare = worded and walk.eql(tokens[after].text(source), "=>") and after < bounds.end;

    return if (bare) head else null;
}

fn unary_commented(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    pass: *const MarkPass,
) void {
    const nodes = tree.slice();

    assert(pass.flags.len == pass.tokens.len);
    assert(pass.pairs.opens.len == pass.tokens.len);

    if (!unary_comments) return;

    for (nodes, 0..) |*node, index| {
        const inner =
            unary_comment(Kind, nodes, pass.source, pass.tokens, rules, node) orelse continue;

        pass.flags[node.token_start] &= ~paren_drops;
        pass.flags[node.token_end - 1] &= ~paren_drops;
        unary_commented_operand(Kind, nodes, rules, @intCast(index), &inner, pass);
    }
}

fn unary_commented_operand(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    pair: u32,
    inner: *const NodeType(Kind),
    pass: *const MarkPass,
) void {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(pass.source.len <= std.math.maxInt(u32));
    assert(pass.tokens.len <= std.math.maxInt(u32));
    assert(pair < nodes.len);

    const unary = nodes[pair].parent;
    const owned = paren_held(Kind, nodes, pass.tokens, rules, inner);
    const operand = owned orelse inner.*;
    const led_sign = rules.unaries(operand.kind) or rules.updates(operand.kind);
    const unaried = rules.unaries(nodes[unary].kind) and led_sign;

    const needed = if (unaried)
        signs_repeated(pass, .{ .from = nodes[unary].token_start, .to = operand.token_start })
    else
        operand_paired(Kind, nodes, rules, .{ .pair = pair, .unary = unary }, &operand);

    assert(unary < pair);
    assert(inner.token_end > inner.token_start);

    if (owned != null) {
        const flags = pass.flags;
        const from = inner.token_start;
        const to = inner.token_end - 1;

        if (needed) {
            flags[from] &= ~paren_drops;
            flags[to] &= ~paren_drops;

            return;
        }

        flags[from] |= paren_drops;
        flags[to] |= paren_drops;

        return;
    }

    if (!needed) return;

    pass.pairs.opens[cast.opened(pass.source, pass.tokens, operand.token_start)] += 1;
    pass.pairs.closes[operand.token_end - 1] += 1;
}

fn signs_repeated(pass: *const MarkPass, bounds: Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to < pass.tokens.len);

    const outer = pass.tokens[bounds.from].text(pass.source);
    const inner = pass.tokens[bounds.to].text(pass.source);
    const signed_outer = walk.eql(outer, "+") or walk.eql(outer, "-");
    if (!signed_outer) return false;
    return inner.len > 0 and inner[0] == outer[0];
}

fn paren_held(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) ?NodeType(Kind) {
    if (!rules.parens(node.kind)) return null;
    if (node.child_first == none) return null;
    if (node.token_end < node.token_start + 3) return null;
    assert(nodes.len <= std.math.maxInt(u32));

    const inner = nodes[node.child_first];
    const open = node.token_start;
    const close = node.token_end - 1;

    assert(close < tokens.len);
    assert(open + 2 <= close);

    if (!tokens[open].is_punctuation(.paren_open)) return null;
    if (!tokens[close].is_punctuation(.paren_close)) return null;
    if (inner.token_start <= open) return null;
    if (inner.token_end > close) return null;
    if (!paren_blank(tokens, .{ .from = open + 1, .to = inner.token_start })) return null;
    if (!paren_blank(tokens, .{ .from = inner.token_end, .to = close })) return null;
    return inner;
}

fn paren_blank(tokens: []const Token, bounds: Bounds) bool {
    assert(bounds.to <= tokens.len);
    assert(tokens.len < none);

    if (bounds.from >= bounds.to) return true;

    for (tokens[bounds.from..bounds.to]) |token| {
        const blank = token.kind == .newline or token.length == 0;
        if (!blank) return false;
    }

    return true;
}

fn paren_commented(tokens: []const Token, bounds: Bounds) bool {
    assert(bounds.to <= tokens.len);
    assert(tokens.len < none);

    if (bounds.from >= bounds.to) return false;

    for (tokens[bounds.from..bounds.to]) |token| {
        if (token.kind == .comment) return true;
    }

    return false;
}

pub fn jump_commented(source: []const u8, tokens: []const Token, bounds: Bounds) bool {
    assert(bounds.to < tokens.len);
    assert(tokens.len < none);

    if (bounds.from >= bounds.to) return false;
    assert(source.len <= std.math.maxInt(u32));

    for (tokens[bounds.from..bounds.to], bounds.from..) |token, position| {
        if (token.kind != .comment) continue;

        const next = tokens[position + 1];
        const prior = tokens[position - 1];

        assert(token.end() <= next.offset);

        if (std.mem.findScalar(u8, token.text(source), '\n') != null) return true;
        if (std.mem.findScalar(u8, source[token.end()..next.offset], '\n') != null) return true;
        if (std.mem.findScalar(u8, source[prior.end()..token.offset], '\n') != null) return true;
    }

    return false;
}

fn operand_paired(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    bounds: struct { pair: u32, unary: u32 },
    operand: *const NodeType(Kind),
) bool {
    assert(bounds.unary < nodes.len);
    assert(bounds.pair < nodes.len);

    const above = &nodes[bounds.unary];
    const ancestor: ?Kind = if (above.parent == none) null else nodes[above.parent].kind;
    const first = above.child_first == bounds.pair;
    const head: ?Kind = if (operand.child_first == none) null else nodes[operand.child_first].kind;
    const heads = heads_of(Kind, nodes, rules, above, bounds.pair);

    if (rules.wraps(operand.kind, above.kind, ancestor, first)) return true;
    return !rules.drops(operand.kind, above.kind, head, heads, first);
}

fn unary_comment(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    source: []const u8,
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) ?NodeType(Kind) {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    if (!unary_comments) return null;
    if (!rules.parens(node.kind)) return null;
    if (node.parent == none) return null;
    if (node.child_first == none) return null;
    if (node.token_end < node.token_start + 3) return null;

    const jumps = jump_wrap.head_in(source, tokens, node.token_start, &.{ "return", "throw" });
    const held_unary = jumps or rules.unaries(nodes[node.parent].kind);

    if (!held_unary) return null;

    const inner = nodes[node.child_first];
    const open = node.token_start;
    const close = node.token_end - 1;

    assert(close < tokens.len);
    assert(open + 2 <= close);

    if (!tokens[open].is_punctuation(.paren_open)) return null;
    if (!tokens[close].is_punctuation(.paren_close)) return null;
    if (inner.token_start <= open) return null;
    if (inner.token_end > close) return null;
    if (inner.token_end <= inner.token_start) return null;

    const commented = paren_commented(tokens, .{ .from = open + 1, .to = inner.token_start }) or
        paren_commented(tokens, .{ .from = inner.token_end, .to = close });

    if (!commented) return null;

    if (jumps) {
        const above = &nodes[node.parent];
        const owned = paren_held(Kind, nodes, tokens, rules, &inner);
        const operand = owned orelse inner;
        const ancestor: ?Kind = if (above.parent == none) null else nodes[above.parent].kind;
        if (!rules.wraps(operand.kind, above.kind, ancestor, true)) return null;

        if (owned == null) {
            if (cast.leads(source, tokens, inner.token_start)) return null;
        }
    }

    return inner;
}

fn heads_of(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    above: *const NodeType(Kind),
    index: u32,
) Heads {
    assert(index < nodes.len);
    assert(above.child_first != none);

    return .{
        .bodied = statement_parens and heads_a_statement(Kind, nodes, rules, index, true),
        .braced = false,
        .branch = branch_child(Kind, nodes, above, index),
        .called = false,
        .decorated = false,
        .followed = nodes[index].sibling_next != none,
        .plain = false,
        .single = false,
        .statement = statement_parens and heads_a_statement(Kind, nodes, rules, index, false),
    };
}

fn branch_child(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    above: *const NodeType(Kind),
    index: u32,
) bool {
    assert(index < nodes.len);
    assert(above.child_first == none or above.child_first < nodes.len);

    if (above.child_first == none) return false;
    if (above.child_first == index) return false;
    return nodes[above.child_first].sibling_next != index;
}

fn header_paren(source: []const u8, tokens: []const Token, open: u32) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(open < none);
    assert(tokens.len <= std.math.maxInt(u32));

    const head = coded_before(tokens, open) orelse return false;
    const text = tokens[head].text(source);
    const headers = [_][]const u8{ "if", "switch", "while", "with" };

    assert(head < open);

    assert(open < tokens.len);

    for (headers) |header| {
        if (std.mem.eql(u8, text, header)) return true;
    }

    return false;
}

fn led(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    marks: *const MarkPass,
) void {
    assert(marks.flags.len == marks.tokens.len);
    assert(marks.moves.len == marks.tokens.len);
    assert(marks.source.len <= std.math.maxInt(u32));

    if (!paren_leads) return;

    const nodes = tree.slice();

    for (nodes) |*node| {
        if (!rules.parens(node.kind)) continue;
        if (node.token_end < node.token_start + 3) continue;

        const open = node.token_start;
        const unary = unary_comment(Kind, nodes, marks.source, marks.tokens, rules, node) != null;
        const arrowed = jump_wrap.head_in(marks.source, marks.tokens, open, &.{"=>"});
        if (arrowed) continue;

        if (unary) continue;

        const jumped = led_jumps(Kind, nodes, rules, node) or
            jump_wrap.head_in(marks.source, marks.tokens, open, &jump_wrap.jump_heads) or
            jump_wrap.head_in(marks.source, marks.tokens, open, &jump_wrap.prefix_heads);

        if (jumped) {
            jump_broken(marks, open);

            continue;
        }

        led_pair(marks, .{ .close = node.token_end - 1, .open = open });
    }
}

fn led_jumps(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) bool {
    assert(rules.parens(node.kind));
    assert(nodes.len < none);

    if (node.parent == none) return false;
    if (node.child_first == none) return false;

    const inner = paren_core(Kind, nodes, rules, &nodes[node.child_first]);
    return rules.jumps(inner.kind, nodes[node.parent].kind);
}

fn jump_broken(marks: *const MarkPass, open: u32) void {
    assert(open + 1 < marks.tokens.len);
    assert(marks.moves.len == marks.tokens.len);
    assert(marks.source.len <= std.math.maxInt(u32));
    assert(marks.flags.len <= std.math.maxInt(u32));

    if (!marks.tokens[open].is_punctuation(.paren_open)) return;
    if (marks.flags[open] & paren_drops != 0) return;
    if (marks.moves[open] != 0) return;

    const next = marks.tokens[open + 1];
    if (next.kind != .comment) return;

    const gap = marks.source[marks.tokens[open].end()..next.offset];
    if (std.mem.findScalar(u8, gap, '\n') != null) return;

    marks.moves[open] = move_breaks;
}

fn led_pair(marks: *const MarkPass, bounds: Pair) void {
    assert(bounds.open + 2 <= bounds.close);
    assert(bounds.close < marks.tokens.len);
    assert(marks.source.len <= std.math.maxInt(u32));
    assert(marks.flags.len <= std.math.maxInt(u32));
    assert(marks.moves.len <= std.math.maxInt(u32));

    if (!marks.tokens[bounds.open].is_punctuation(.paren_open)) return;
    if (!marks.tokens[bounds.close].is_punctuation(.paren_close)) return;
    if (marks.flags[bounds.open] & (paren_drops | type_nodes) != 0) return;
    if (marks.flags[bounds.close] & paren_drops != 0) return;
    if (marks.moves[bounds.open] != 0) return;
    if (header_paren(marks.source, marks.tokens, bounds.open)) return;
    if (cast.leads(marks.source, marks.tokens, bounds.open)) return;

    const head = coded(marks.tokens, .{ .from = bounds.open + 1, .to = bounds.close }) orelse
        return;
    const gap = marks.source[marks.tokens[bounds.open].end()..marks.tokens[head].offset];

    if (!paren_commented(marks.tokens, .{ .from = bounds.open + 1, .to = head })) return;
    if (std.mem.findScalar(u8, gap, '\n') == null) return;
    if (marks.moves[head] != 0) return;
    if (cast_led_head(marks.source, marks.tokens, head)) return;

    marks.moves[bounds.open] = move_drops;
    marks.moves[head] = move_opens;
}

fn cast_led_head(source: []const u8, tokens: []const Token, head: u32) bool {
    assert(head > 0);
    assert(head < tokens.len);

    if (!tokens[head].is_punctuation(.paren_open)) return false;
    assert(source.len <= std.math.maxInt(u32));

    return cast.leads(source, tokens, head);
}

fn ampersanded(comptime Kind: type, tree: *const TreeType(Kind), marks: *const MarkPass) void {
    assert(marks.moves.len == marks.tokens.len);
    assert(marks.source.len < none);

    if (!leading_ampersands) return;

    for (tree.slice()) |*node| {
        if (node.kind.category() != .type) continue;
        if (node.token_end <= node.token_start + 1) continue;
        if (node.token_start >= marks.tokens.len) continue;
        if (!walk.eql(marks.tokens[node.token_start].text(marks.source), "&")) continue;
        if (marks.moves[node.token_start] != 0) continue;

        marks.moves[node.token_start] = move_drops;
    }
}

fn abutted(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    marks: *const MarkPass,
) void {
    assert(marks.flags.len == marks.tokens.len);
    assert(marks.moves.len == marks.tokens.len);
    assert(marks.source.len <= std.math.maxInt(u32));

    if (!unary_abuts) return;

    for (tree.slice()) |*node| {
        if (!rules.unaries(node.kind)) continue;
        if (node.token_end <= node.token_start + 1) continue;

        abutted_node(marks, .{ .end = node.token_end, .start = node.token_start });
    }
}

fn abutted_node(marks: *const MarkPass, bounds: LoneRange) void {
    assert(marks.source.len <= std.math.maxInt(u32));
    assert(marks.flags.len == marks.tokens.len);
    assert(marks.moves.len <= std.math.maxInt(u32));
    assert(bounds.start + 1 < bounds.end);

    const text = marks.tokens[bounds.start].text(marks.source);
    if (!abutted_unary(text)) return;

    var at = bounds.start + 1;

    for (0..bounds.end) |_| {
        if (!paren_abuts) break;
        if (at + 1 >= bounds.end) break;
        if (marks.flags[at] & paren_drops == 0) break;
        if (!marks.tokens[at].is_punctuation(.paren_open)) break;

        const gapped = marks.moves[at] == 0 and gap_blank(marks, at);
        if (gapped) marks.moves[at] = move_abuts;

        at += 1;
    }

    if (!gap_blank(marks, at)) return;

    const operand = marks.tokens[at];
    const pair = at > bounds.start + 1;
    const signs = !walk.eql(text, "!") and !walk.eql(text, "~");
    const repeated = signs and operand.length > 0 and operand.text(marks.source)[0] == text[0];
    const free = marks.moves[at] == 0 or !pair;

    if (repeated) {
        if (marks.pairs.opens[at] == 0) return;
    }

    if (free) marks.moves[at] = move_abuts;
}

fn gap_blank(marks: *const MarkPass, position: u32) bool {
    assert(position > 0);
    assert(position < marks.tokens.len);

    const token = marks.tokens[position];
    const gap = marks.source[marks.tokens[position - 1].end()..token.offset];

    if (gap.len == 0) return false;
    if (token.kind == .comment) return false;
    if (token.kind == .newline) return false;
    return std.mem.findNone(u8, gap, ascii_whitespace) == null;
}

fn bracket_abutted(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    marks: *const MarkPass,
) void {
    assert(marks.source.len <= std.math.maxInt(u32));

    const nodes = tree.slice();

    assert(marks.flags.len == marks.tokens.len);
    assert(marks.moves.len == marks.tokens.len);
    assert(nodes.len < none);

    if (!bracket_abuts) return;

    for (nodes) |*node| {
        const open = bracket_of(Kind, nodes, marks.tokens, rules, node) orelse continue;
        const anchor = coded_before(marks.tokens, open) orelse continue;

        if (marks.moves[open] != 0) continue;
        if (marks.flags[anchor] & end_owed != 0) continue;

        if (bracket_parted(marks.source, marks.tokens, open)) {
            marks.moves[open] = move_abuts;

            continue;
        }

        if (!marks.tokens[open].is_punctuation(.paren_open)) continue;
        if (rules.parameters(node.kind)) continue;
        if (anchor + 1 == open) continue;
        if (!unmoved(marks.moves, .{ .from = anchor, .to = open })) continue;

        marks.moves[anchor] = move_pulls;
        marks.moves[open] = move_drops;
    }
}

fn bracket_of(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    tokens: []const Token,
    comptime rules: *const RulesType(Kind),
    node: *const NodeType(Kind),
) ?u32 {
    assert(nodes.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    if (rules.parameters(node.kind)) return parameters_open(Kind, nodes, tokens, node);
    if (node.child_first == none) return null;

    const head = nodes[node.child_first];

    assert(head.token_end <= tokens.len);

    if (rules.links(node.kind)) {
        if (head.token_end >= tokens.len) return null;
        if (!tokens[head.token_end].is_punctuation(.bracket_open)) return null;
        return head.token_end;
    }

    if (!rules.invokes(node.kind)) {
        if (!rules.calls(node.kind)) return null;
    }

    var child = node.child_first;

    for (0..nodes.len) |_| {
        const next = nodes[child].sibling_next;
        if (next == none) break;

        child = next;
    }

    const start = nodes[child].token_start;

    if (child == node.child_first) return null;
    if (start >= tokens.len) return null;
    if (!tokens[start].is_punctuation(.paren_open)) return null;
    return start;
}

fn parameters_open(
    comptime Kind: type,
    nodes: []const NodeType(Kind),
    tokens: []const Token,
    node: *const NodeType(Kind),
) ?u32 {
    const start = node.token_start;

    assert(node.token_start <= node.token_end);
    assert(node.token_end <= tokens.len);

    if (node.parent == none) return null;
    if (start >= tokens.len) return null;
    if (!tokens[start].is_punctuation(.paren_open)) return null;
    if (nodes[node.parent].token_start >= start) return null;
    return start;
}

fn bracket_parted(source: []const u8, tokens: []const Token, open: u32) bool {
    assert(open < tokens.len);
    assert(source.len < none);

    if (open == 0) return false;

    const before = tokens[open - 1];
    if (before.length == 0) return false;
    if (before.kind == .comment) return false;
    if (before.kind == .newline) return false;

    const gap = source[before.end()..tokens[open].offset];
    if (std.mem.findScalar(u8, gap, '\n') == null) return false;
    return std.mem.findNone(u8, gap, ascii_whitespace) == null;
}

fn paren_abutted(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    marks: *const MarkPass,
) void {
    const nodes = tree.slice();

    assert(marks.flags.len == marks.tokens.len);
    assert(marks.moves.len == marks.tokens.len);
    assert(nodes.len < none);

    for (nodes) |*node| {
        if (!rules.parens(node.kind)) continue;
        if (node.child_first == none) continue;
        if (node.token_end <= node.token_start + 2) continue;
        if (!rules.assignments(nodes[node.child_first].kind)) continue;

        paren_abutted_edge(marks, node.token_start + 1);
        paren_abutted_edge(marks, node.token_end - 1);
    }
}

fn paren_abutted_edge(marks: *const MarkPass, position: u32) void {
    assert(position > 0);
    assert(position < marks.tokens.len);

    if (marks.moves[position] != 0) return;
    if (marks.flags[position] & paren_drops != 0) return;
    if (marks.flags[position - 1] & paren_drops != 0) return;
    if (marks.tokens[position].kind == .comment) return;
    if (marks.tokens[position - 1].kind == .comment) return;

    marks.moves[position] = move_abuts;
}

fn abutted_unary(text: []const u8) bool {
    const unaries = [_][]const u8{ "!", "+", "-", "~" };

    assert(unaries.len == 4);
    assert(text.len < none);

    for (unaries) |unary| {
        if (std.mem.eql(u8, text, unary)) return true;
    }

    return false;
}

fn updated(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    comptime rules: *const RulesType(Kind),
    marks: *const MarkPass,
) void {
    assert(marks.source.len <= std.math.maxInt(u32));

    const nodes = tree.slice();

    assert(marks.moves.len == marks.tokens.len);
    assert(nodes.len < none);

    for (nodes) |*node| {
        if (!rules.updates(node.kind)) continue;
        if (node.token_end > marks.tokens.len) continue;
        if (node.token_end < node.token_start + 2) continue;

        const first = node.token_start;
        const last = node.token_end - 1;
        const abutted_at =
            if (update_operator(marks.source, marks.tokens[first])) first + 1 else last;

        if (abutted_at == last) {
            if (!update_operator(marks.source, marks.tokens[last])) continue;
        }

        if (marks.tokens[abutted_at - 1].kind == .comment) continue;
        if (marks.tokens[abutted_at].kind == .comment) continue;
        if (marks.moves[abutted_at] != 0) continue;

        marks.moves[abutted_at] = move_abuts;
    }
}

fn update_operator(source: []const u8, token: Token) bool {
    assert(token.end() <= source.len);

    if (token.kind != .punctuation) return false;
    return walk.eql(token.text(source), "++") or walk.eql(token.text(source), "--");
}

fn parted(source: []const u8, bounds: Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= source.len);

    return std.mem.findScalar(u8, source[bounds.from..bounds.to], '\n') != null;
}

fn separated_behind(tokens: []const Token, moves: []const u8, position: u32) ?u32 {
    assert(position < tokens.len);

    var scan = position;

    assert(moves.len == tokens.len);

    for (0..position) |_| {
        scan -= 1;

        assert(scan < position);

        if (moves[scan] == move_drops) {
            assert(scan < position);

            return scan;
        }
        if (tokens[scan].kind == .comment) continue;
        if (tokens[scan].length != 0) return null;
    }

    return null;
}

fn comma_pulled(source: []const u8, tokens: []const Token, moves: []u8) void {
    assert(moves.len == tokens.len);
    assert(source.len < none);

    if (!comma_pulls) return;

    for (tokens, 0..) |comma, index| {
        const position: u32 = @intCast(index);

        if (!comma.is_punctuation(.comma)) continue;
        if (moves[position] != 0) continue;

        const anchor = comma_anchor(source, tokens, position) orelse continue;
        if (!unmoved(moves, .{ .from = anchor, .to = position })) continue;

        moves[anchor] = move_pulls;
        moves[position] = move_drops;
    }
}

fn comma_anchor(source: []const u8, tokens: []const Token, comma: u32) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(comma < std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const code = coded_before(tokens, comma) orelse return null;
    var anchor = code;

    assert(code < comma);
    assert(comma < tokens.len);

    if (walk.is_open(tokens[code].kind)) return null;
    if (tokens[code].is_punctuation(.comma)) return null;

    for (code + 1..comma) |scan| {
        const token = tokens[scan];
        if (token.kind != .comment) continue;
        if (std.mem.startsWith(u8, token.text(source), "//")) return anchor;
        if (parted(source, .{ .from = tokens[anchor].end(), .to = token.offset })) return anchor;

        anchor = @intCast(scan);
    }

    if (anchor == code) return null;
    if (!parted(source, .{ .from = tokens[anchor].end(), .to = tokens[comma].offset })) return null;

    assert(anchor > code);
    assert(anchor < comma);

    return anchor;
}

fn unmoved(moves: []const u8, bounds: Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to < moves.len);

    for (moves[bounds.from .. bounds.to + 1]) |move| {
        if (move != 0) return false;
    }

    return true;
}

fn separator_commented(source: []const u8, tokens: []const Token, moves: []u8) void {
    assert(moves.len == tokens.len);
    assert(source.len < none);

    if (!separator_comments) return;

    for (tokens, 0..) |comma, index| {
        const position: u32 = @intCast(index);

        if (!comma.is_punctuation(.comma)) continue;
        if (moves[position] != 0) continue;

        const moved: MovedSource = .{ .moves = moves, .source = source };
        const comment = separator_comment_run(&moved, tokens, position) orelse continue;

        moves[position] = move_drops;
        moves[comment] = move_separates;
    }
}

fn separator_comment_run(moved: *const MovedSource, tokens: []const Token, comma: u32) ?u32 {
    assert(moved.source.len <= std.math.maxInt(u32));
    assert(comma < tokens.len);

    var last: ?u32 = null;
    var held = comma;

    assert(moved.moves.len == tokens.len);

    for (0..separator_comment_max) |_| {
        const scan = separator_coded(tokens, held + 1) orelse break;
        const token = tokens[scan];
        if (token.kind != .comment) break;
        if (!std.mem.startsWith(u8, token.text(moved.source), "/*")) break;
        if (moved.moves[scan] != 0) return null;
        if (parted(moved.source, .{ .from = tokens[held].end(), .to = token.offset })) break;

        last = scan;
        held = scan;
    }

    const found = last orelse return null;
    const after = separator_coded(tokens, found + 1) orelse return found;
    const next = tokens[after];
    if (parted(moved.source, .{ .from = tokens[found].end(), .to = next.offset })) return found;
    if (next.kind == .comment) return found;
    if (walk.is_close(next.kind)) return found;
    if (walk.eql(next.text(moved.source), ">")) return found;
    return null;
}

fn separator_coded(tokens: []const Token, from: u32) ?u32 {
    assert(from <= tokens.len);
    assert(tokens.len < none);

    for (from..tokens.len) |scan| {
        if (tokens[scan].length != 0) {
            assert(scan < tokens.len);

            return @intCast(scan);
        }
    }

    return null;
}

fn else_hoisted(source: []const u8, tokens: []const Token, moves: []u8) void {
    assert(moves.len == tokens.len);
    assert(source.len < none);

    for (tokens, 0..) |token, index| {
        const position: u32 = @intCast(index);

        if (!walk.eql(token.text(source), "else")) continue;

        const first = written_after(tokens, position) orelse continue;
        const start = following(tokens, position + 1) orelse continue;
        if (first >= start) continue;
        if (moves[position] != 0) continue;
        if (moves[start] != 0) continue;
        const moved: MovedSource = .{ .moves = moves, .source = source };
        if (!else_lined(&moved, tokens, .{ .first = first, .start = start })) continue;

        for (first..start) |held| {
            if (tokens[held].kind == .comment) moves[held] = move_hoisted;
        }

        moves[position] = move_hoists;
        moves[start] = move_abuts;
    }
}

fn else_lined(
    moved: *const MovedSource,
    tokens: []const Token,
    bounds: struct { first: u32, start: u32 },
) bool {
    assert(bounds.first < bounds.start);
    assert(bounds.start < tokens.len);
    assert(moved.source.len <= std.math.maxInt(u32));
    assert(moved.moves.len <= std.math.maxInt(u32));

    for (bounds.first..bounds.start) |held| {
        const token = tokens[held];
        if (token.kind == .newline) continue;
        if (token.length == 0) continue;
        if (token.kind != .comment) return false;
        if (!std.mem.startsWith(u8, token.text(moved.source), "//")) return false;
        if (suppress.starts_suppression(moved.source, token)) return false;
        if (moved.moves[held] != 0) return false;
    }

    return true;
}

fn elsed(source: []const u8, tokens: []const Token, moves: []u8) void {
    assert(moves.len == tokens.len);
    assert(source.len < none);

    if (!else_comments) return;

    for (tokens, 0..) |token, index| {
        const position: u32 = @intCast(index);

        if (!walk.eql(token.text(source), "else")) continue;

        if (moves[position] != 0) continue;

        elsed_body(source, tokens, moves, position);
    }
}

fn elsed_body(source: []const u8, tokens: []const Token, moves: []u8, position: u32) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(position < tokens.len);

    const before = written_before(tokens, position);
    const ends_block = if (before) |held| tokens[held].kind == .block_end else false;
    var commented = false;
    var scan = position + 1;

    assert(moves[position] == 0);

    for (position + 1..tokens.len) |_| {
        const held = tokens[scan];
        const blank = held.kind == .newline or held.length == 0;

        if (blank) {
            scan += 1;

            continue;
        }

        if (held.kind != .comment) break;
        if (!std.mem.startsWith(u8, held.text(source), "/*")) break;

        commented = true;
        scan += 1;
    }

    if (scan >= tokens.len) return;

    const next = tokens[scan];
    const body = next.kind == .block_start or walk.eql(next.text(source), "if");

    if (!ends_block) return;
    if (!commented) return;
    if (!body) return;
    if (moves[scan] != 0) return;

    moves[position] = move_drops;
    moves[scan] = move_leads;
}

fn bar_led(source: []const u8, tokens: []const Token, flags: []const u16, moves: []u8) void {
    assert(flags.len == tokens.len);
    assert(moves.len == tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    if (!bar_leads) return;

    for (tokens, 0..) |bar, index| {
        const position: u32 = @intCast(index);

        if (!walk.eql(bar.text(source), "|")) continue;
        if (moves[position] != 0) continue;

        bar_led_member(source, tokens, flags, moves, position);
    }
}

fn bar_led_member(
    source: []const u8,
    tokens: []const Token,
    flags: []const u16,
    moves: []u8,
    position: u32,
) void {
    assert(source.len <= std.math.maxInt(u32));
    assert(position < tokens.len);
    assert(flags.len <= std.math.maxInt(u32));

    const bar = tokens[position];
    var commented = false;
    var scan = position + 1;

    assert(moves[position] == 0);

    for (0..bar_comment_max) |_| {
        if (scan >= tokens.len) break;

        const held = tokens[scan];
        const blank = held.kind == .newline or held.length == 0;

        if (blank) {
            scan += 1;

            continue;
        }

        if (held.kind != .comment) break;

        const joined = !commented and !parted(source, .{ .from = bar.end(), .to = held.offset });
        if (joined) break;

        commented = true;
        scan += 1;
    }

    if (scan >= tokens.len) return;

    const member = tokens[scan];

    const membered = member.kind != .comment and moves[scan] == 0 and
        flags[scan] & type_nodes != 0;

    if (!commented) return;
    if (!membered) return;

    moves[position] = move_drops;
    moves[scan] = move_bars;
}

fn lifted(tokens: []const Token, moves: []const u8, position: u32) ?u32 {
    assert(position < tokens.len);
    assert(moves.len == tokens.len);

    return hoisted_operator(tokens, moves, position) orelse
        dropped_behind(tokens, moves, position);
}

fn dropped_behind(tokens: []const Token, moves: []const u8, position: u32) ?u32 {
    assert(position < tokens.len);

    var scan = position;

    assert(moves.len == tokens.len);

    for (0..position) |_| {
        scan -= 1;

        assert(scan < position);

        if (moves[scan] == move_drops) {
            assert(scan < position);

            return scan;
        }

        const token = tokens[scan];
        const blank = token.kind == .comment or token.kind == .newline or token.length == 0;
        if (!blank) return null;
    }

    return null;
}

fn hoisted_operator(tokens: []const Token, moves: []const u8, position: u32) ?u32 {
    assert(position < tokens.len);
    assert(moves.len == tokens.len);

    for (position + 1..tokens.len) |scan| {
        if (moves[scan] == move_drops) {
            assert(scan <= tokens.len);

            return @intCast(scan);
        }

        const token = tokens[scan];
        const blank = token.kind == .comment or token.kind == .newline or token.length == 0;
        if (!blank) return null;
    }

    return null;
}

pub fn marked(
    comptime Kind: type,
    tree: *const TreeType(Kind),
    tokens: []const Token,
    roles: *ArrayType(u16),
) error{Overflow}!void {
    assert(tokens.len < none);
    assert(tree.count() < none);

    roles.clear();

    for (0..tokens.len) |_| {
        try roles.pushed(0);
    }

    const held = roles.slice();

    for (tree.slice()) |*node| {
        if (node.token_start >= held.len) continue;

        held[node.token_start] |= brace.role_start;

        if (node.kind.category() == .block) held[node.token_start] |= brace.role_block;
        if (node.kind.category() == .lambda) held[node.token_start] |= brace.role_lambda;
    }

    assert(roles.count() == tokens.len);
}

fn spans_lines(source: []const u8, tokens: []const Token, bounds: Bounds) bool {
    assert(tokens.len <= std.math.maxInt(u32));
    assert(bounds.to < none);

    const stop = @min(bounds.to, tokens.len);

    assert(stop <= tokens.len);
    assert(source.len < none);

    if (bounds.from >= stop) return false;

    const head = tokens[bounds.from].offset;
    const tail = @min(tokens[stop - 1].end(), @as(u32, @intCast(source.len)));
    if (head >= tail) return false;
    return parted(source, .{ .from = head, .to = tail });
}

fn child_last(comptime Kind: type, nodes: []const NodeType(Kind), node: *const NodeType(Kind)) u32 {
    var held = node.child_first;

    assert(held == none or held < nodes.len);
    assert(nodes.len < none);

    for (0..nodes.len) |_| {
        if (held == none) break;
        if (nodes[held].sibling_next == none) break;

        held = nodes[held].sibling_next;
    }

    return held;
}

fn comment_within(tokens: []const Token, bounds: Bounds) bool {
    assert(tokens.len <= std.math.maxInt(u32));
    assert(bounds.from <= bounds.to);

    const stop: u32 = @min(bounds.to, @as(u32, @intCast(tokens.len)));

    assert(stop <= tokens.len);

    if (stop -| bounds.from > tail_scan_max) return true;

    for (tokens[bounds.from..stop]) |token| {
        if (token.kind == .comment) return true;
    }

    return false;
}

const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Comment = @import("python/comment.zig").Comment;
const Document = @import("ir.zig").Document;
const Element = @import("ir.zig").Element;
const EventsType = @import("../syntax.zig").tree.EventsType;
const Fields = @import("python/field.zig").Fields;
const FormatterError = @import("formatters.zig").FormatterError;
pub const Kind = @import("../syntax.zig").python.Kind;
const LambdaHeaders = kinds.LambdaHeaders;
const LineEnding = @import("../text.zig").line_ending.LineEnding;
const Options = @import("print.zig").Options;
const Origin = @import("python/lambda.zig").Origin;
const Parser = @import("../syntax.zig").python.parse.Parser;
const Placement = @import("python/placement.zig").Placement;
const Powers = @import("python/power.zig").Powers;
const PragmaAt = @import("pragma.zig").PragmaAt;
pub const PythonVersion = @import("../syntax.zig").front.Front.Options.PythonVersion;
const Rewrite = @import("python/rewrite.zig").Rewrite;
const Span = @import("../stdx.zig").bounded.Span;
const Statement = @import("python/stub.zig").Statement;
const Structure = @import("../syntax.zig").tree.Structure;
const Token = @import("../syntax.zig").Token;
const Tokens = @import("../syntax.zig").Tokens;
const Tree = @import("../syntax.zig").tree.TreeType(Kind);
const assignment = @import("python/assignment.zig");
const Chains = chains.Chains;
const branch = @import("python/branch.zig");
const blank_between = @import("python/blank.zig").between;
const blank_lines_before = @import("python/blank.zig").lines_before_continuation;
pub const blanked = kinds.blanked;
const byte_at = @import("../text.zig").scan.byte_at;
const chains = @import("python/chains.zig");
const columns = @import("python/width.zig").columns;
const comment_head = @import("python/comment.zig").comment_head;
const comments = @import("python/comment.zig");
const complicated_kind = kinds.complicated_kind;
const concat = @import("python/concat.zig");
const docstrings = @import("python/docstring.zig");
const elided = @import("python/elided.zig");
pub const elides_after = kinds.elides_after;
pub const ends_line = kinds.ends_line;
pub const ends_operand = kinds.ends_operand;
const expansion = @import("python/expansion.zig");
const field = @import("python/field.zig");
const forces_break = @import("python/head.zig").forces_break;
const interpolated = @import("python/interpolated.zig");
pub const is_augmented = kinds.is_augmented;
const is_binary = kinds.is_binary;
pub const is_close = kinds.is_close;
pub const is_layout = kinds.is_layout;
const is_line_edge = @import("python/selection.zig").is_line_edge;
pub const is_number = kinds.is_number;
pub const is_open = kinds.is_open;
pub const is_string_start = kinds.is_string_start;
pub const is_unary = kinds.is_unary;
const is_word = @import("python/selection.zig").is_word;
const item = @import("python/item.zig");
pub const joined_head = kinds.joined_head;
pub const joined_tail = kinds.joined_tail;
const kind_joined = kinds.kind_joined;
const kinds = @import("python/kinds.zig");
const lambda = @import("python/lambda.zig");
const levels_index = @import("python/levels.zig").levels_index;
const lex = @import("../syntax.zig").lex.lex;
const line_break_width = @import("../text.zig").scan.line_break_width;
const line_end_of = @import("python/selection.zig").line_end_of;
const line_start_of = @import("python/selection.zig").line_start_of;
const mark_width = @import("../text.zig").scan.mark_width;
const numbered = @import("python/literal.zig").numbered;
const onset = @import("python/onset.zig");
const opened_by = kinds.opened_by;
pub const opens_suite = kinds.opens_suite;
const openers_index = chains.openers_index;
const operates = kinds.operates;
const power = @import("python/power.zig");
const preferring = @import("python/literal.zig").preferring;
const prefix_of = @import("python/literal.zig").prefix_of;
const prefixes = kinds.prefixes;
const print = @import("print.zig").print;
const range_span = @import("python/selection.zig").range_span;
const raw_of = @import("../syntax.zig").raw.raw_of;
const relettered = @import("python/literal.zig").relettered;
pub const signed = kinds.signed;
const slice = @import("python/slice.zig");
const source_span = @import("python/selection.zig").source_span;
const spanned = @import("python/spanned.zig");
const statement = @import("python/statement.zig");
const statements_of = @import("python/selection.zig").statements_of;
const stops_chain = kinds.stops_chain;
const stub_file = @import("python/stub.zig");
const suffix = @import("python/suffix.zig");
const target = @import("python/target.zig");
const token_columns = @import("python/width.zig").token_columns;
const trailing_empty_file = @import("python/blank.zig").trailing_empty_file;
const triple_double = @import("python/literal.zig").triple_double;
const triple_single = @import("python/literal.zig").triple_single;
const vertical = @import("python/blank.zig");
const word_positions = @import("python/selection.zig").word_positions;
const word_span = @import("python/selection.zig").word_span;
pub const worded = kinds.worded;
const words_before = @import("python/selection.zig").words_before;
const Pragma = @import("pragma.zig").Pragma;
pub const wrap_end_stops = kinds.wrap_end_stops;
pub const Frame = kinds.Frame;
pub const Splits = kinds.Splits;
pub const kind_parted = kinds.kind_parted;
const balanced = target.balanced;
const broken = target.broken;
const pragmas_sorted = target.pragmas_sorted;

pub const Formatter = struct {
    arena: Buffer,
    close: u32,
    comma: u32,
    continuation: u32,
    document: Document,
    gap: u32,
    head: u32,
    marks: Marks,
    open: u32,
    passed: Buffer,
    rewrite: Rewrite,
    settled: bool,
    spacer: u32,
    statements: [bracket_depth_max + 1]Statement,

    pub const Capacity = struct { arena_bytes_max: u32, element_count_max: u32 };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Formatter {
        assert(capacity.element_count_max > 0);
        assert(capacity.arena_bytes_max > 0);

        var document: Document = try .init(gpa, .{
            .element_count_max = capacity.element_count_max,
            .literal_count_max = literal_count_max,
        });

        errdefer document.deinit(gpa);

        const comma_index = document.literal(comma);
        const gap_index = document.literal(gap);
        const open_index = document.literal(paren_open);
        const head_index = document.literal(paren_head);
        const spacer_index = document.literal(spacer);
        const continuation_index = document.literal(continuation);
        const close_index = document.literal(paren_close);

        assert(comma_index == 0);
        assert(close_index + 1 == literal_count_max);

        var arena: Buffer = try .init(gpa, capacity.arena_bytes_max);
        errdefer arena.deinit(gpa);

        var passed: Buffer = try .init(gpa, capacity.arena_bytes_max);
        errdefer passed.deinit(gpa);

        const rewrite: Rewrite = try .init(gpa, .{
            .arena_bytes_max = capacity.arena_bytes_max,
            .element_count_max = capacity.element_count_max,
        });

        return .{
            .arena = arena,
            .close = close_index,
            .comma = comma_index,
            .continuation = continuation_index,
            .document = document,
            .gap = gap_index,
            .head = head_index,
            .marks = .empty,
            .open = open_index,
            .passed = passed,
            .rewrite = rewrite,
            .settled = true,
            .spacer = spacer_index,
            .statements = @splat(.none),
        };
    }

    pub fn deinit(formatter: *Formatter, gpa: std.mem.Allocator) void {
        assert(formatter.arena.count() <= formatter.arena.capacity());
        assert(formatter.close < literal_count_max);

        formatter.rewrite.deinit(gpa);
        formatter.passed.deinit(gpa);
        formatter.document.deinit(gpa);
        formatter.arena.deinit(gpa);
        formatter.* = undefined;
    }

    pub fn format(formatter: *Formatter, input: *const Input, out: *Buffer) FormatterError!void {
        assert(input.tokens.len == input.raw.len);
        assert(pragmas_sorted(input.pragmas));

        if (format_refused(input)) return error.SourceInvalid;

        formatter.format_emitted(input, out) catch |err| switch (err) {
            error.Overflow => return error.OutputExhausted,
        };
    }

    pub fn format_range(
        formatter: *Formatter,
        input: *const Input,
        selection: Span,
        buffers: RangeBuffers,
        lexed: *Tokens,
    ) FormatterError!Span {
        assert(input.tokens.len == input.raw.len);
        assert(selection.length <= std.math.maxInt(u32) - selection.offset);

        try formatter.format(input, buffers.scratch);

        const statements = statements_of(input.tree, input.tokens, selection) orelse {
            return error.SourceInvalid;
        };

        const before = words_before(input.tokens, input.tree.at(statements.first).token_start);
        const after = words_before(input.tokens, input.tree.at(statements.last).token_end);

        lexed.clear();

        lex(.of(.python), buffers.scratch.const_slice(), lexed) catch |err| switch (err) {
            error.Truncated => return error.OutputExhausted,
        };

        const held = word_span(lexed.slice(), .{ .after = after, .before = before }) orelse {
            return error.SourceInvalid;
        };

        buffers.out.clear();

        buffers.out.push(held.text(buffers.scratch.const_slice())) catch |err| switch (err) {
            error.Overflow => return error.OutputExhausted,
        };

        return source_span(input.source, input.tree, input.tokens, statements);
    }

    pub fn take_output(formatter: *Formatter, out: *Buffer) FormatterError![]const u8 {
        assert(!formatter.settled);
        assert(!out.empty());

        formatter.passed.clear();

        formatter.passed.push(out.const_slice()) catch |err| switch (err) {
            error.Overflow => return error.OutputExhausted,
        };

        out.clear();

        return formatter.passed.const_slice();
    }

    pub fn range(
        formatter: *Formatter,
        input: *const Input,
        lines: Run,
        out: *Buffer,
    ) FormatterError!Span {
        assert(lines.first <= lines.last);
        assert(input.tokens.len == input.raw.len);

        try formatter.format(input, out);

        return range_span(out.const_slice(), lines) orelse error.SourceInvalid;
    }

    fn format_emitted(
        formatter: *Formatter,
        input: *const Input,
        out: *Buffer,
    ) error{Overflow}!void {
        assert(input.outcome == .complete);
        assert(input.tree.diagnostic_slice().len == 0);

        formatter.arena.clear();
        formatter.document.clear();
        formatter.statements = @splat(.none);

        const placed = try formatter.place(input);

        levels_index(placed.raw, &formatter.rewrite.levels);
        openers_index(placed.raw, &formatter.rewrite.openers);

        var emitter = emitting(&placed, formatter);

        try emitter.run();

        var options = placed.options;

        options.terminal = true;

        try print(
            &formatter.document,
            &.{ .arena = formatter.arena.const_slice(), .source = placed.source },
            options,
            out,
        );

        try formatter.reline(placed.line_ending, out);
    }

    fn place(formatter: *Formatter, input: *const Input) error{Overflow}!Input {
        assert(input.tokens.len == input.raw.len);

        const rewrite = &formatter.rewrite;

        rewrite.clear();

        const emitter = emitting(input, formatter);
        var placement: Placement = .init(&emitter, input.tree, rewrite);

        try placement.place();

        formatter.settled = !placement.unsettled;

        if (rewrite.edits.empty()) return input.*;

        try rewrite.apply(&emitter);

        var held = input.*;

        held.pragmas = rewrite.pragmas.const_slice();
        held.raw = rewrite.kinds.const_slice();
        held.source = rewrite.text.const_slice();
        held.tokens = rewrite.tokens.slice();

        assert(held.tokens.len == held.raw.len);

        return held;
    }

    fn parentheses(formatter: *const Formatter) Parentheses {
        assert(formatter.open != formatter.close);
        assert(formatter.head < literal_count_max);

        return .{ .open = formatter.open, .head = formatter.head, .close = formatter.close };
    }

    fn marked(formatter: *Formatter, input: *const Input) *Marks {
        const bound = formatter.rewrite.bound.const_slice();

        assert(input.tokens.len == input.raw.len);
        if (bound.len > 0) assert(bound[bound.len - 1] < input.source.len);

        formatter.marks = .empty;
        formatter.marks.bound = bound;
        formatter.marks.chains = .over(&formatter.rewrite);
        formatter.marks.has_yapf = std.mem.find(u8, input.source, "yapf:") != null;
        formatter.marks.pragmas = input.pragmas;

        return &formatter.marks;
    }

    fn literals(formatter: *const Formatter) Literals {
        assert(formatter.comma != formatter.gap);
        assert(formatter.close < literal_count_max);

        return .{
            .comma = formatter.comma,
            .continuation = formatter.continuation,
            .gap = formatter.gap,
            .spacer = formatter.spacer,
        };
    }

    fn reline(formatter: *Formatter, ending: LineEnding, out: *Buffer) error{Overflow}!void {
        const carriage = std.mem.findScalar(u8, out.const_slice(), '\r') != null;
        const unchanged = ending == .line_feed and !carriage;
        if (unchanged) return;

        formatter.arena.clear();
        try formatter.arena.push(out.const_slice());
        out.clear();

        const bytes = formatter.arena.const_slice();
        var offset: u32 = 0;

        for (0..bytes.len) |_| {
            if (offset >= bytes.len) break;

            const width = line_break_width(bytes, offset);

            if (width > 0) {
                try out.push(ending.bytes());
            } else {
                try out.push(bytes[offset .. offset + 1]);
            }

            offset += @max(width, 1);
        }

        const carried = std.mem.findScalar(u8, out.const_slice(), '\r') != null;

        assert(offset == bytes.len);
        if (ending == .line_feed) assert(!carried);
    }
};

pub const Input = struct {
    line_ending: LineEnding,
    magic_trailing_comma: bool,
    options: Options,
    outcome: Structure,
    pragmas: []const PragmaAt,
    python_version: PythonVersion = .py310,
    quote: QuotePreference,
    raw: []const Kind,
    source: []const u8,
    stub: bool,
    tokens: []const Token,
    tree: *const Tree,

    pub const defaults: Defaults = .{
        .line_ending = .line_feed,
        .magic_trailing_comma = true,
        .python_version = .py310,
        .quote = .double,
    };
};

pub const Defaults = struct {
    line_ending: LineEnding,
    magic_trailing_comma: bool,
    python_version: PythonVersion = .py310,
    quote: QuotePreference,
};

pub const QuotePreference = enum {
    double,
    preserve,
    single,

    pub fn byte(preference: QuotePreference) u8 {
        const quote: u8 = switch (preference) {
            .double => '"',
            .preserve => 0,
            .single => '\'',
        };

        if (preference == .preserve) assert(quote == 0);
        if (quote != 0) assert(preferring(quote) == preference);

        return quote;
    }
};

pub const Brackets = struct {
    close_at: u32,
    open_at: u32,
};

pub const ElideBody = struct {
    brackets: Brackets,
    exempt: ?suffix.Exempt = null,
    headed: bool = false,
    targets: Targets = .none,
};

pub const Head = struct {
    close_at: u32,
    first: u32,
    trailing: u32,
};

pub const OffsetAt = struct {
    offset: u32,
    position: u32,
};

pub const PowerOpen = struct {
    end: u32,
    position: u32,
    riding: ?u32 = null,
};

pub const Range = struct {
    end: u32,
    start: u32,
};

pub const RangeBuffers = struct {
    out: *Buffer,
    scratch: *Buffer,
};

pub const Run = struct {
    first: u32,
    last: u32,
};

pub const Scoped = struct {
    dropped: ?u32 = null,
    end: u32,
    start: u32,
};

pub const WidthScope = struct {
    dropped: ?u32 = null,
    extra: u32 = 0,
    open_at: u32,
    opening: u32,
};

pub const WrapOptions = struct {
    end: u32,
    flat: bool = false,
    from: u32,
    heads: bool = false,
    previous: ?Kind = null,
    sole: bool = false,
    splits: bool = false,
    tuple: bool = false,
};

pub const WrapStart = struct {
    from: u32,
    head: ?Kind = null,
};

const ConditionalOpen = struct {
    last: u32,
    position: u32,
    sliced: bool,
    stop: u32,
};

const Deferred = struct {
    interrupted: u8 = 0,
    lead: ?Element = null,
};

const IndentAt = struct {
    column: u32,
    position: u32,
};

const OmitsDecision = union(enum) {
    decided: bool,
    primary: Scoped,
};

const RiddenOpen = struct {
    end: u32,
    forced: bool = false,
    literal: u32,
    position: u32,
    riding: ?u32 = null,
};

const VirtualOpen = struct {
    end: u32,
    forced: bool = false,
    literal: u32,
    position: u32,
};

const WrapClause = struct {
    bound: u32,
    end: u32,
    position: u32,
};

const WrapDecision = union(enum) {
    clause: WrapClause,
    decided: bool,
};

const Block = packed struct(u8) {
    clause: branch.Clause = .none,
    definition: bool = false,
    function: bool = false,
    padding: u3 = 0,
    stub: bool = false,
};

const SkipSpan = struct {
    end: u32,
    skipped: bool,
    start: u32,
};

const Marks = struct {
    bound: []const u32,
    chains: Chains,
    colon: ?vertical.Colon,
    equal: ?vertical.Equal,
    flat_end: ?u32,
    has_yapf: bool,
    items: ?item.Items,
    lambdas: LambdaHeaders,
    nesting: interpolated.Nesting,
    noted: ?branch.Noted,
    origin: ?Origin,
    powered: [bracket_depth_max]u32,
    pragmas: []const PragmaAt,
    separated: [bracket_depth_max]u32,
    settled: ?assignment.Settled,
    skip_span: ?SkipSpan,
    slice_colon: ?slice.ColonState,
    sliced: ?u32,
    spanned: ?Range,
    splits_part: ?concat.SplitsPart,
    string_parted: ?concat.StringParted,
    stub_open: ?u32,
    valued: ?assignment.Valued,
    wide_return: bool,
    wrapped: u32,

    const empty: Marks = .{
        .bound = &.{},
        .chains = .empty,
        .colon = null,
        .equal = null,
        .flat_end = null,
        .has_yapf = false,
        .items = null,
        .lambdas = .empty,
        .nesting = .empty,
        .noted = null,
        .origin = null,
        .powered = @splat(0),
        .pragmas = &.{},
        .separated = @splat(0),
        .settled = null,
        .skip_span = null,
        .slice_colon = null,
        .sliced = null,
        .spanned = null,
        .splits_part = null,
        .string_parted = null,
        .stub_open = null,
        .valued = null,
        .wide_return = false,
        .wrapped = 0,
    };
};

pub const Emitter = struct {
    after: bool,
    arena: *Buffer,
    at_previous: ?u32,
    blocks: [bracket_depth_max]Block,
    closed: bool,
    columns: [bracket_depth_max]u32,
    concat_at: ?u32,
    concat_grouped: bool,
    concat_span: Span,
    continued: bool,
    depth: u32,
    document: *Document,
    documented: bool,
    documented_past: bool,
    elided: [bracket_depth_max]u32,
    elided_line: LineElisions,
    elisions: u32,
    formatted: interpolated.Formatted,
    frames: [bracket_depth_max]Frame,
    hug_break: ?u32,
    hug_depth: u32,
    hug_end: ?u32,
    hugged: bool,
    indent: u32,
    indent_width: u32,
    @"inline": u32,
    inline_ending: bool = false,
    line_depth: u32,
    line_first: ?Kind,
    line_first_at: ?u32,
    line_soft: bool,
    line_width: u32,
    literals: Literals,
    lowered: u32,
    magic_trailing_comma: bool,
    marks: *Marks,
    opened: bool,
    parentheses: Parentheses,
    pending_break: bool,
    pending_word: ?PendingWord,
    powers: Powers,
    previous: ?Kind,
    python_version: PythonVersion,
    quote: QuotePreference,
    raw: []const Kind,
    skip: ?u32,
    source: []const u8,
    starting: bool,
    statements: *[bracket_depth_max + 1]Statement,
    stub: bool,
    stubbed: bool,
    stubbed_function: bool,
    suffixes: suffix.State,
    suppress_space: bool,
    tokens: []const Token,
    until: u32,
    until_indent: u32 = 0,
    walrus: bool,
    wrap: ?u32,
    wrap_depth: u32,
    wrap_headed: bool,
    wrap_outer: Frame,
    wrap_sole: bool,
    wrap_tuple: bool,
    wrapper: Frame,

    fn break_line(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.indent <= bracket_depth_max);

        const blanks = vertical.lines(emitter, position);
        const documenting = emitter.documented and emitter.documented_past;
        const carried = documenting and emitter.indent == 0 and emitter.raw[position] == .comment;

        assert(blanks <= 2);

        emitter.after = false;
        emitter.closed = false;
        emitter.documented = carried;
        emitter.documented_past = carried and vertical.comments_trail(emitter, position);
        emitter.stubbed = false;
        emitter.stubbed_function = false;
        emitter.opened = false;
        emitter.pending_break = false;
        emitter.suffixes.held = false;
        emitter.suffixes.queued = false;
        emitter.suppress_space = false;

        if (emitter.depth == 0) {
            emitter.line_depth = emitter.indent;
            emitter.marks.lambdas.clear();
            emitter.marks.wide_return = false;
            emitter.document.set_flattened(false);
        }

        try emitter.document.push(.hard_line);
        try emitter.document.push(.{ .blank_line = blanks });
    }

    fn close(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!void {
        assert(is_close(kind));
        assert(emitter.depth <= bracket_depth_max);
        assert(position < emitter.tokens.len);

        const held = emitter.frame();
        const matched = emitter.depth > 0 and held.kind == opened_by(kind);
        if (!matched) return emitter.text(position, false);

        defer emitter.unflattens(position);

        if (held.hugged) {
            try suffix.breaks(emitter, position);

            emitter.depth -= 1;

            return emitter.text(position, false);
        }

        const bounded = slice.ends_bound(emitter, position);

        try emitter.ends_element(0);

        if (bounded) try emitter.document.push(.boundary);

        const separated = held.commas or held.priority == priority_comprehension;
        const owed = suffix.owed(emitter, position);
        const spread = owed and separated;
        const expands = !spread and (owed or slice.bounds(emitter, position));

        if (spread) try emitter.document.push(.broken);

        emitter.depth -= 1;

        const trailing = emitter.document.literal_span(emitter.literals.comma);
        const started = emitter.starting;
        const commas = !started and !held.trailed and held.commas;
        const closes = !held.sole and !held.hollow and !held.commented;
        const owing = !started and !held.trailed and !held.commas and held.owes;
        const annotated = owing and suffix.annotates(emitter, position);

        if (commas) try emitter.document.push(.{ .if_broken = trailing });
        if (closes) try emitter.document.push(.group_close);
        if (owing) try emitter.document.push(.{ .if_broken = trailing });
        if (annotated) try emitter.document.push(.broken);

        if (expands) try emitter.document.push(.broken);

        try emitter.document.push(.dedent);

        const separating: Element = if (held.magic) .hard_line else .soft_line;

        if (!started) try emitter.document.push(separating);

        try emitter.text(position, false);
        try emitter.document.push(.group_close);
        try suffix.flushes(emitter, position);
    }

    pub fn frame(emitter: *const Emitter) Frame {
        assert(emitter.depth <= bracket_depth_max);

        const held = if (emitter.depth == 0) emitter.wrapper else emitter.frames[emitter.depth - 1];

        assert(held.level_count <= element_depth_max);
        assert(held.group_count <= element_depth_max);

        return held;
    }

    pub fn set_frame(emitter: *Emitter, held: *const Frame) void {
        assert(emitter.depth <= bracket_depth_max);
        assert(held.level_count <= element_depth_max);

        if (emitter.depth == 0) {
            emitter.wrapper = held.*;

            return;
        }

        emitter.frames[emitter.depth - 1] = held.*;
    }

    pub fn blanks_before(emitter: *const Emitter, at: OffsetAt) u32 {
        assert(at.position <= emitter.tokens.len);
        assert(at.offset <= emitter.source.len);

        var scan = at.position;

        while (scan > 0) {
            scan -= 1;

            const held = emitter.tokens[scan];
            if (held.length == 0) continue;

            const breaks = blank_lines_before(
                emitter.source,
                .{ .end = at.offset, .start = held.end() },
            );

            if (emitter.raw[scan] == .newline) return breaks;
            assert(breaks -| 1 < std.math.maxInt(u32));

            return breaks -| 1;
        }

        return blank_lines_before(emitter.source, .{ .end = at.offset, .start = 0 });
    }

    pub fn parted(emitter: *const Emitter) bool {
        const elements = emitter.document.elements_slice();

        assert(elements.len == emitter.document.count());
        assert(emitter.depth <= bracket_depth_max);

        for (0..elements.len) |distance| {
            switch (elements[elements.len - 1 - distance]) {
                .blank_line, .hard_line, .line, .soft_line => return true,
                .dedent, .group_close, .group_open, .indent => {},
                .if_broken => |span| if (span.offset != emitter.literals.comma) return false,
                else => return false,
            }
        }

        return true;
    }

    pub fn pragma_at(emitter: *const Emitter, position: u32) ?Pragma {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        if (emitter.raw[position] != .comment) return null;

        const offset = emitter.tokens[position].offset;
        const pragmas = emitter.marks.pragmas;

        if (std.sort.binarySearch(PragmaAt, pragmas, offset, pragma_at_order)) |index| {
            assert(emitter.marks.pragmas[index].span.offset == offset);

            return emitter.marks.pragmas[index].kind;
        }

        if (!emitter.marks.has_yapf) return null;
        return comments.yapf_pragma(emitter.source, emitter.tokens[position].span());
    }

    fn region_end(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const midline = !emitter.pending_break and emitter.previous != null;
        if (midline) return null;

        if (emitter.depth == 0) {
            if (emitter.pragma_at(position) == .format_off) {
                const column = emitter.line_indent(emitter.tokens[position].offset);

                if (comments.statement_pragma(emitter, .{
                    .column = column,
                    .position = position,
                })) {
                    return comments.format_off_end(emitter, position);
                }
            }
        }

        const end = emitter.format_skip_end(position);

        if (end) |held| assert(held >= position);

        return end;
    }

    pub fn format_off_end(emitter: *const Emitter, position: u32) u32 {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .comment);

        return comments.format_off_end(emitter, position);
    }

    pub fn line_indent(emitter: *const Emitter, offset: u32) u32 {
        assert(offset <= emitter.source.len);

        const start = emitter.line_start(offset);
        const rest = emitter.source[start..];
        const width = std.mem.findNone(u8, rest, " \t") orelse rest.len;

        assert(start + width <= emitter.source.len);

        return @intCast(width);
    }

    fn format_skip_end(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        if (emitter.depth > 0) return null;
        if (emitter.raw[position] == .comment) return null;
        if (is_layout(emitter.raw[position])) return null;

        const has_pragmas = emitter.marks.pragmas.len > 0 or emitter.marks.has_yapf;
        if (!has_pragmas) return null;

        if (emitter.marks.skip_span) |held| {
            if (held.start <= position) {
                if (position < held.end) {
                    if (!held.skipped) return null;

                    if (!emitter.skip_pragma_between(.{ .end = held.end, .start = position })) {
                        return null;
                    }

                    assert(held.end > position);

                    return held.end - 1;
                }
            }
        }

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position;

        while (scan < count) : (scan += 1) {
            if (is_layout(emitter.raw[scan])) break;
        }

        assert(scan > position);

        const found = emitter.skip_pragma_between(.{ .end = scan, .start = position });

        emitter.marks.skip_span = .{ .end = scan, .skipped = found, .start = position };

        if (!found) return null;
        return scan - 1;
    }

    fn skip_pragma_between(emitter: *const Emitter, bounds: struct { end: u32, start: u32 }) bool {
        assert(bounds.start < bounds.end);
        assert(bounds.end <= emitter.tokens.len);

        const last = bounds.end - 1;
        if (last <= bounds.start) return false;
        if (emitter.raw[last] != .comment) return false;

        const kind = emitter.pragma_at(last) orelse return false;
        if (kind == .format_skip) return true;
        return kind == .format_off and !emitter.heads_line(last);
    }

    pub fn heads_line(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);

        const offset = emitter.tokens[position].offset;
        const start = emitter.line_start(offset);
        const result = offset == start + emitter.line_indent(offset);

        if (result) assert(std.mem.findNone(u8, emitter.source[start..offset], " \t") == null);

        return result;
    }

    fn line_start(emitter: *const Emitter, offset: u32) u32 {
        assert(offset <= emitter.source.len);

        const before = emitter.source[0..offset];
        const broken_at = std.mem.findScalarLast(u8, before, '\n');

        const start: u32 = if (broken_at) |at|
            @intCast(at + 1)
        else
            @min(offset, mark_width(emitter.source));

        assert(start <= offset);
        if (broken_at != null) assert(emitter.source[start - 1] == '\n');

        return start;
    }

    fn verbatim(emitter: *Emitter, span: Run) error{Overflow}!void {
        assert(span.last >= span.first);
        assert(span.last < emitter.tokens.len);

        if (emitter.raw[span.first] == .comment) {
            if (emitter.skip == null) {
                if (emitter.hoist(span.first)) {
                    const hoisted = emitter.skip.?;

                    try emitter.indented(.{
                        .column = emitter.column_after(hoisted),
                        .position = hoisted,
                    });
                }
            }

            try emitter.lower(span.first);
        }

        const opening = emitter.region_opening(span);

        try emitter.region_blocks(.{ .first = span.first, .last = opening });

        if (emitter.pending_break) try emitter.break_line(span.first);

        const offset = emitter.tokens[span.first].offset;
        const whole = emitter.source[offset..emitter.tokens[span.last].end()];
        const trimmed = std.mem.trimEnd(u8, whole, "\n");
        const held = try emitter.region_text(span);

        emitter.at_previous = span.last;
        emitter.line_first = emitter.raw[span.first];
        emitter.pending_break = trimmed.len < whole.len or emitter.raw[span.last] == .comment;
        emitter.previous = emitter.raw[span.last];
        emitter.suppress_space = false;
        emitter.until = span.last + 1;
        emitter.until_indent = emitter.indent;
        emitter.line_depth = emitter.indent;

        try emitter.document.push(.{ .verbatim_arena = held });
        try emitter.region_blocks(.{ .first = opening, .last = span.last });
    }

    fn region_text(emitter: *Emitter, span: Run) error{Overflow}!Span {
        assert(span.first <= span.last);
        assert(span.last < emitter.tokens.len);

        const offset = emitter.arena.count();
        const opens = emitter.pragma_at(span.first) == .format_off;

        const last = emitter.prior_token(.{
            .end = span.last + 1,
            .start = span.first,
        }) orelse span.first;

        var from = emitter.tokens[span.first].offset;

        if (opens) {
            try emitter.comment_text(span.first);

            from = emitter.tokens[span.first].end();
        }

        if (last > span.first) {
            const closing = emitter.pragma_at(last);
            const resumes = opens and closing == .format_on;
            const skips = !opens and (closing == .format_skip or closing == .format_off);

            if (resumes) {
                const stop = emitter.tokens[last].offset;

                try comments.push_region(emitter, &.{
                    .bytes = .{ .end = stop, .start = from },
                    .resumes = true,
                    .tokens = span,
                });

                try emitter.comment_text(last);
            } else if (skips) {
                const prior = emitter.prior_token(.{
                    .end = last,
                    .start = span.first,
                }) orelse span.first;

                try emitter.arena.push(emitter.source[from..emitter.tokens[prior].end()]);
                try emitter.arena.push(gap);
                try emitter.comment_text(last);
            } else if (opens) {
                const stop = emitter.tokens[last].end();

                try comments.push_region(emitter, &.{
                    .bytes = .{ .end = stop, .start = from },
                    .resumes = false,
                    .tokens = span,
                });
            } else {
                try emitter.arena.push(emitter.source[from..emitter.tokens[last].end()]);
            }
        } else if (opens) {
            assert(emitter.arena.count() > offset);
        } else {
            try emitter.arena.push(emitter.tokens[span.first].text(emitter.source));
        }

        return .{ .offset = offset, .length = emitter.arena.count() - offset };
    }

    fn comment_text(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .comment);

        const noted = Comment.at(emitter, position);

        if (noted.headed) try emitter.arena.push(comment_head);

        try emitter.arena.push(noted.kept);
    }

    fn region_opening(emitter: *const Emitter, span: Run) u32 {
        assert(span.first <= span.last);
        assert(span.last < emitter.raw.len);

        var scan = span.first;

        while (scan < span.last) : (scan += 1) {
            if (!is_layout(emitter.raw[scan + 1])) return scan;
        }

        return span.first;
    }

    fn region_blocks(emitter: *Emitter, span: Run) error{Overflow}!void {
        assert(span.first <= span.last);
        assert(span.last < emitter.tokens.len);

        const held = emitter.line_first;
        const stop = span.last + 1;
        var scan = span.first + 1;

        while (scan < stop) : (scan += 1) {
            if (emitter.skip == scan) {
                emitter.skip = null;

                continue;
            }

            switch (emitter.raw[scan]) {
                .indent => {
                    emitter.line_first = emitter.line_opener(scan);

                    try emitter.indented(.{
                        .column = emitter.column_after(scan),
                        .position = scan,
                    });
                },
                .dedent => try emitter.region_blocks_dedent(),
                else => {},
            }
        }

        emitter.line_first = held;
    }

    fn region_blocks_dedent(emitter: *Emitter) error{Overflow}!void {
        assert(emitter.indent <= bracket_depth_max);

        if (emitter.lowered > 0) {
            emitter.lowered -= 1;

            return;
        }

        if (emitter.indent == 0) return error.Overflow;

        emitter.leave_block();
        emitter.opened = false;

        assert(emitter.indent < bracket_depth_max);

        try emitter.document.push(.dedent);
    }

    pub fn line_opener(emitter: *const Emitter, position: u32) Kind {
        assert(position < emitter.raw.len);

        const at = emitter.line_opener_at(position);

        assert(at <= position);

        return emitter.raw[at];
    }

    pub fn line_opener_at(emitter: *const Emitter, position: u32) u32 {
        assert(position <= emitter.raw.len);

        var scan = position;

        while (scan > 0) {
            scan -= 1;

            const kind = emitter.raw[scan];
            const content = !is_layout(kind) and kind != .comment;
            if (content) break;
        }

        const closed = scan < emitter.raw.len and is_close(emitter.raw[scan]);
        var depth: u32 = @intFromBool(closed);

        while (scan > 0) : (scan -= 1) {
            const kind = emitter.raw[scan - 1];

            if (is_close(kind)) {
                depth += 1;

                continue;
            }

            if (is_open(kind)) {
                depth -|= 1;

                continue;
            }

            if (depth > 0) continue;

            const edge = is_layout(kind) or kind == .comment;
            if (edge) break;
        }

        assert(scan <= position);

        return scan;
    }

    fn fstring(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.raw.len);
        assert(emitter.raw[position] == .f_string_start);

        const end = emitter.fstring_end(position) orelse position;
        const own_line = emitter.pending_break or emitter.previous == null;
        const led = own_line and emitter.pending_word == null;

        assert(end >= position);

        try emitter.heading(position, .f_string_start, own_line);

        emitter.starting = own_line;

        try emitter.fstring_parted(position, led);

        if (try emitter.opens_join(position)) return;

        const span: Run = .{ .first = position, .last = end };

        if (interpolated.multiline(emitter, span)) {
            if (!emitter.marks.wide_return) {
                if (interpolated.lined(emitter, span)) {
                    try emitter.document.push(.pragma);
                    try emitter.document.push(.void);
                }
            }

            return interpolated.opens(emitter, span);
        }

        const offset = emitter.tokens[position].offset;
        const held: Span = .{ .offset = offset, .length = emitter.tokens[end].end() - offset };

        emitter.at_previous = end;
        emitter.previous = .f_string_end;
        emitter.suppress_space = false;
        emitter.until = end + 1;

        if (!emitter.marks.wide_return) {
            const lined = std.mem.findAny(u8, held.text(emitter.source), "\n\r") != null;

            if (lined) {
                try emitter.document.push(.pragma);
                try emitter.document.push(.void);
            }
        }

        try emitter.fstring_written(.{ .first = position, .last = end }, held);

        const comment_at = suffix.held(emitter, end) orelse return;

        try concat.hold_unjoined(emitter, .{ .comment = comment_at, .position = end });
    }

    fn fstring_parted(emitter: *Emitter, position: u32, own_line: bool) error{Overflow}!void {
        assert(position < emitter.raw.len);
        assert(emitter.depth <= bracket_depth_max);

        const priority = emitter.parting(position, .f_string_start);
        const kept = emitter.parts(priority);
        const joining = concat.breaks_join(emitter, position);

        if (kept) |level| try emitter.ends_element(level);

        const separating = !own_line and
            (joining or kept != null or emitter.spaced(.f_string_start));

        if (separating) {
            const grouped = emitter.depth > 0 or emitter.wrap != null;
            const paired = grouped and concat.parts_joined(emitter, position, .f_string_start);
            const lined = kept != null or paired;
            const loose: Element = if (lined) .line else .space;
            const element: Element = if (joining) .hard_line else loose;

            try emitter.document.push(element);
        }

        if (kept != null) try emitter.starts_element(position, .f_string_start, priority);
    }

    fn fstring_written(emitter: *Emitter, span: Run, held: Span) error{Overflow}!void {
        assert(span.first <= span.last);
        assert(span.last < emitter.tokens.len);
        assert(held.offset == emitter.tokens[span.first].offset);

        switch (try interpolated.refitted(emitter, span)) {
            .failed => {},
            .fitted => |fitted| return emitter.document.push(.{ .verbatim_arena = fitted }),
            .kept => return emitter.document.push(.{ .verbatim = held }),
        }

        if (emitter.relit(held)) |swapped| {
            return emitter.document.push(.{ .verbatim_arena = swapped });
        }

        try emitter.document.push(.{ .verbatim = held });
    }

    fn hoist(emitter: *Emitter, position: u32) bool {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (kind == .indent) {
                emitter.skip = scan;

                return true;
            }

            const passed = kind == .comment or kind == .newline;
            if (!passed) return false;
        }

        return false;
    }

    fn column_after(emitter: *const Emitter, position: u32) u32 {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position + 1;

        while (scan < count) : (scan += 1) {
            if (is_layout(emitter.raw[scan])) continue;
            return emitter.line_indent(emitter.tokens[scan].offset);
        }

        return 0;
    }

    pub fn dedents_after(emitter: *const Emitter, position: u32) u32 {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var found: u32 = 0;
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            const passed = kind == .comment or kind == .newline;
            if (passed) continue;
            if (kind != .dedent) break;

            found += 1;
        }

        assert(found <= scan - position);

        return found;
    }

    fn lower(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.indent <= bracket_depth_max);

        if (!branch.lowers(emitter, position)) return;

        const level = branch.level_of(emitter, position);

        for (level..emitter.indent) |_| {
            emitter.leave_block();
            emitter.lowered += 1;

            try emitter.document.push(.dedent);
        }
    }

    fn leave_block(emitter: *Emitter) void {
        assert(emitter.indent > 0);
        assert(emitter.indent <= bracket_depth_max);

        emitter.indent -= 1;

        const block = emitter.blocks[emitter.indent];

        emitter.closed = block.definition;
        emitter.after = emitter.after or emitter.closed or emitter.stubbed;
        emitter.stubbed = block.stub;
        emitter.stubbed_function = block.stub and block.function;
    }

    fn indented(emitter: *Emitter, at: IndentAt) error{Overflow}!void {
        assert(at.position < emitter.raw.len);
        assert(emitter.indent <= bracket_depth_max);

        if (emitter.indent == bracket_depth_max) return error.Overflow;
        assert(at.column < std.math.maxInt(u32));

        const opener = emitter.line_opener_at(at.position);
        const definition = emitter.opens_definition(opener);
        const clause = branch.clause_of(emitter, opener);

        emitter.blocks[emitter.indent] = .{
            .clause = clause,
            .definition = definition,
            .function = definition and emitter.raw[opener] != .class_keyword,
            .stub = emitter.stubbed,
        };
        emitter.columns[emitter.indent] = at.column;
        emitter.indent += 1;
        emitter.opened = true;

        try emitter.document.push(.indent);
    }

    pub fn continues(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);

        const result = switch (emitter.raw[position]) {
            .elif_keyword, .else_keyword, .except_keyword, .finally_keyword => true,
            else => false,
        };

        if (result) assert(opens_suite(emitter.raw[position]));

        return result;
    }

    pub fn opens_definition(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);

        const kind = emitter.raw[position];
        if (kind == .async_keyword) return emitter.follows_definition(position);

        const result = switch (kind) {
            .at, .class_keyword, .def_keyword => true,
            else => false,
        };

        if (result) assert(kind.is_token());

        return result;
    }

    fn follows_definition(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position + 1;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            const content = !is_layout(kind) and kind != .comment;
            if (content) return kind == .def_keyword;
        }

        return false;
    }

    fn mark(emitter: *Emitter, position: u32, kind: Kind) void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == kind);

        if (kind == .lambda_keyword) {
            const expanded = emitter.depth > 0 and spanned.lambda_breaks(emitter, position);
            const flat = emitter.document.flattened or lambda.flattens(emitter, position);

            emitter.marks.lambdas.push(.{
                .depth = emitter.depth,
                .expanded = expanded,
                .flat = flat,
            });

            emitter.document.set_flattened(flat);

            return;
        }

        if (kind != .colon) return;

        emitter.marks.lambdas.pop_at(emitter.depth);
        emitter.document.set_flattened(emitter.marks.lambdas.flat());

        if (emitter.depth > 0) emitter.frames[emitter.depth - 1].annotated = true;
    }

    pub fn magic_of(emitter: *const Emitter, position: u32, call: bool) bool {
        assert(position < emitter.raw.len);
        assert(is_open(emitter.raw[position]));

        const count: u32 = @intCast(emitter.tokens.len);
        const opening = emitter.raw[position];
        var closing: ?Kind = null;
        var commas: u32 = 0;
        var depth: u32 = 0;
        var parameters: u32 = 0;
        var previous: ?Kind = null;
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (is_open(kind)) {
                depth += 1;
                previous = kind;

                continue;
            }

            if (is_close(kind)) {
                depth -= 1;

                if (depth == 0) {
                    closing = kind;

                    break;
                }

                previous = kind;

                continue;
            }

            if (depth == 1) {
                if (kind == .lambda_keyword) parameters += 1;
                if (kind == .colon) parameters -|= 1;
            }

            const counted = kind == .comma and depth == 1 and parameters == 0;

            if (counted) commas += 1;
            if (!is_layout(kind)) previous = kind;
        }

        const closed = closing orelse return false;
        const line_first = emitter.line_first;
        const imported = line_first == .from_keyword or line_first == .import_keyword;
        const enclosed = if (emitter.marks.items) |items| items.enclosed == position else false;
        const listing = imported or enclosed;
        const tupled = opening == .paren_open and !call and !listing and commas == 1;
        const indexed = opening == .bracket_open and call and commas == 1;

        if (tupled) return false;
        if (indexed) return false;
        return opened_by(closed) == opening and previous == .comma;
    }

    fn complicated(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);
        assert(is_open(emitter.raw[position]));

        const count: u32 = @intCast(emitter.tokens.len);
        var depth: u32 = 0;
        var previous: ?Kind = null;
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            if (is_layout(kind)) continue;

            if (is_open(kind)) {
                depth += 1;

                if (depth > 1) return true;

                previous = kind;

                continue;
            }

            if (is_close(kind)) {
                depth -= 1;

                if (depth == 0) return false;

                previous = kind;

                continue;
            }

            if (complicated_kind(kind)) return true;

            const operand = if (previous) |held| ends_operand(held) else false;
            const operated = is_binary(kind) and operand;
            if (operated) return true;

            previous = kind;
        }

        return false;
    }

    fn open(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!void {
        assert(is_open(kind));
        assert(emitter.depth <= bracket_depth_max);
        assert(position < emitter.tokens.len);

        if (emitter.depth == bracket_depth_max) return emitter.text(position, false);

        const closing = if (emitter.wrap == null) emitter.closed_at(position) else null;
        const splitting = if (closing) |close_at| assignment.splits(emitter, close_at) else false;
        const bounded = if (closing) |close_at| slice.trails_bound(emitter, close_at) else false;

        if (closing) |close_at| emitter.settles(.{ .close_at = close_at, .open_at = position });

        emitter.frames[emitter.depth] = emitter.open_frame(position, kind);
        emitter.depth += 1;

        const held = emitter.frames[emitter.depth - 1];
        if (held.hugged) return emitter.text(position, false);

        const bodied = emitter.marks.stub_open == position;
        const riding = emitter.rider(position);

        if (bodied) try emitter.bodies(position, riding);

        try emitter.document.push(.group_open);
        try emitter.widens(position);

        if (bounded) try emitter.document.push(.boundary_ahead);
        if (!bodied) try emitter.text(position, false);

        try suffix.opens(emitter, position);

        if (riding) |comment_at| {
            if (!bodied) try emitter.rides(comment_at);

            emitter.pending_break = emitter.vacant(position);
        }

        try emitter.document.push(.indent);

        if (emitter.pending_break) return emitter.document.push(.group_open);

        const cap = emitter.frame().priority;
        const forced = held.magic or riding != null or splitting;
        const separating: Element = if (forced) .hard_line else .soft_line;
        const sole = emitter.frames[emitter.depth - 1].sole;
        const inner = elided.undoubled(emitter, position, held.call);

        if (sole) {
            try emitter.document.push(separating);

            return emitter.starts_element(inner, kind, cap);
        }

        if (held.magic) {
            try emitter.document.push(.group_open);
            try emitter.document.push(separating);
        } else {
            try emitter.document.push(separating);
            try emitter.document.push(.group_open);
        }

        try emitter.starts_element(inner, kind, cap);
    }

    fn widens(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(emitter.depth > 0);
        assert(is_open(emitter.raw[position]));

        if (emitter.depth > 1) return;
        if (emitter.raw[position] != .paren_open) return;
        if (!onset.opens_parameters(emitter, position)) return;
        if (onset.returns_expands(emitter, position)) return;

        emitter.marks.wide_return = true;

        return emitter.document.push(.wide);
    }

    fn bodies(emitter: *Emitter, position: u32, riding: ?u32) error{Overflow}!void {
        assert(emitter.raw[position] == .paren_open);
        if (riding) |comment_at| assert(comment_at > position);

        try emitter.text(position, false);

        if (riding) |comment_at| try emitter.rides(comment_at);

        try emitter.document.push(.broken);
    }

    fn vacant(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(is_open(emitter.raw[position]));

        const first = power.significant_after(emitter, position) orelse return false;
        return is_close(emitter.raw[first]);
    }

    fn open_frame(emitter: *const Emitter, position: u32, kind: Kind) Frame {
        assert(is_open(kind));
        assert(emitter.depth < bracket_depth_max);
        assert(position < emitter.tokens.len);

        const fresh = emitter.starting and emitter.depth == 0 and emitter.elisions == 0;
        const operand = if (emitter.previous) |previous| ends_operand(previous) else false;

        const softened = emitter.soft_keyword() and
            onset.soft_header(emitter, emitter.at_previous.?);

        const subscripted = kind == .bracket_open and emitter.parameterised();
        const call = !fresh and operand and !softened and !subscripted;
        const inner = elided.undoubled(emitter, position, call);
        const yielding = !call and emitter.next_kind(inner) == .yield_keyword;
        const spread = kind == .bracket_open and emitter.binds(position);
        const spreads = concat.callee_spreads(emitter, position);
        const magic_source = !yielding and (emitter.magic_of(position, call) or spread or spreads);
        const asynchronous = emitter.line_first == .async_keyword;
        const defined = asynchronous and emitter.next_kind(emitter.line_first_at.?) == .def_keyword;
        const headed = emitter.line_first == .def_keyword or emitter.line_first == .from_keyword;
        const owing = defined or headed or emitter.line_first == .import_keyword;
        const bodied = emitter.marks.stub_open == position;
        const leading = kind == .paren_open and emitter.depth == 0 and !bodied;
        const lined = leading and owing;
        const returning = lined and onset.annotates_return(emitter, position);
        var held: Frame = .new();

        held.call = call;

        held.complex = kind == .bracket_open and call and
            slice.element_complex(emitter, position + 1);

        held.owes = lined and !returning;
        held.kind = kind;
        held.magic = emitter.magic_trailing_comma and magic_source and !emitter.flattened();
        held.hugged = emitter.hugs_literal(position, call) or emitter.hollow(position);
        held.magic_source = magic_source;

        const parameters = call and leading and !returning and
            (defined or emitter.line_first == .def_keyword);

        const found = if (parameters) priority_comma else emitter.priority_of(inner);
        const yielded = yielding and found == priority_comma;
        const priority = if (yielded) 0 else found;

        held.priority = priority;
        held.sole = !call and priority == priority_comma and emitter.listed(position);

        assert(held.level_count == 0);

        return held;
    }

    fn enjoin(emitter: *Emitter, position: u32) void {
        assert(position < emitter.raw.len);
        if (emitter.concat_span.length > 0) assert(emitter.concat_at != null);

        const kind = emitter.raw[position];
        const strung = kind == .f_string_start or kind == .string_bytes or kind == .string_plain;

        if (!strung) return;

        if (!emitter.pending_break) {
            const ending = emitter.previous == .f_string_end or emitter.previous == .string_bytes;
            const continued = ending or emitter.previous == .string_plain;
            if (continued) return;
        }

        if (emitter.concat_at != null) return;
        if (docstrings.documents(emitter, .{ .first = position, .last = position })) return;

        if (concat.chain_joins(emitter, position)) {
            if (emitter.joinable(position)) |end| {
                if (emitter.joined(.{ .first = position, .last = end })) |held| {
                    assert(end > position);

                    emitter.concat_at = end;
                    emitter.concat_span = held;

                    return;
                }
            }
        }

        if (concat.groups_unjoined(emitter, position)) |end| {
            assert(end > position);

            emitter.concat_at = end;
            emitter.concat_grouped = true;
        }
    }

    pub fn part_after(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position;

        for (position..count) |_| {
            const held = emitter.next_token(.{ .end = count, .start = scan }) orelse return null;

            assert(held > scan);

            if (emitter.raw[held] != .comment) return held;

            scan = held;
        }

        return null;
    }

    fn opens_join(emitter: *Emitter, position: u32) error{Overflow}!bool {
        assert(position < emitter.tokens.len);
        assert(emitter.depth <= bracket_depth_max);

        const pending = emitter.concat_grouped or emitter.concat_span.length > 0;
        if (!pending) return false;

        assert(is_string_start(emitter.raw[position]));

        if (emitter.concat_grouped) {
            assert(emitter.concat_at != null);
            assert(emitter.concat_span.length == 0);

            emitter.concat_grouped = false;

            try emitter.document.push(.group_open);

            return false;
        }

        const held = emitter.concat_span;
        const concat_at = emitter.concat_at.?;
        const bare = emitter.depth == 0 and emitter.wrap == null;
        const flat = bare or emitter.document.flattened;

        if (flat) {
            try concat.opens_bare(emitter, .{ .first = position, .last = concat_at }, held);

            return true;
        }

        const hugs = !concat.unhugs(emitter, concat_at) and
            emitter.joins_hug(.{ .end = concat_at, .position = emitter.at_previous });
        const tail = emitter.hug_tail(concat_at);
        const tailed = hugs and tail != concat_at;

        const breaks = tailed and
            !emitter.hug_fits(.{ .end = concat_at, .position = emitter.at_previous.? });

        assert(tail >= concat_at);

        if (breaks) {
            const count: u32 = @intCast(emitter.tokens.len);

            emitter.hug_break = emitter.next_token(.{ .end = count, .start = concat_at });
            emitter.hug_depth = emitter.depth;
            emitter.hug_end = tail;
        }

        emitter.concat_span = .empty;

        if (hugs) try emitter.document.push(.hugged);

        try emitter.document.push(.group_open);
        try emitter.document.push(.{ .joined = held });

        return false;
    }

    fn settles(emitter: *Emitter, bounds: struct { close_at: u32, open_at: u32 }) void {
        assert(bounds.open_at < bounds.close_at);
        assert(bounds.close_at < emitter.tokens.len);

        if (assignment.stays(emitter, bounds.open_at)) emitter.flattens(bounds.close_at);
    }

    fn flattens(emitter: *Emitter, end: u32) void {
        assert(end < emitter.tokens.len);
        assert(emitter.depth == 0);

        emitter.marks.flat_end = end;
        emitter.document.set_flattened(true);
    }

    fn unflattens(emitter: *Emitter, end: u32) void {
        assert(end <= emitter.tokens.len);
        assert(emitter.depth <= bracket_depth_max);

        if (emitter.marks.flat_end != end) return;

        emitter.marks.flat_end = null;
        emitter.document.set_flattened(emitter.marks.lambdas.flat());
    }

    fn flattened(emitter: *const Emitter) bool {
        assert(emitter.depth <= bracket_depth_max);
        assert(emitter.marks.lambdas.count <= bracket_depth_max);

        return emitter.formatted.flat or emitter.document.flattened;
    }

    fn joins_hug(emitter: *const Emitter, options: struct { end: ?u32, position: ?u32 }) bool {
        assert(emitter.depth <= bracket_depth_max);
        assert(emitter.indent <= bracket_depth_max);
        if (options.position) |held| assert(held < emitter.tokens.len);

        const binary = if (emitter.previous) |previous| is_binary(previous) else false;
        if (!binary) return false;
        if (options.end == null) return false;

        const at = options.position.?;
        const prior = if (is_string_start(emitter.raw[at])) statement.prior(emitter, at) else at;
        const operator = prior orelse return false;
        if (!statement.infix(emitter, operator)) return false;

        const column = (emitter.indent + emitter.depth) * emitter.indent_width;
        const start = emitter.element_start(at);
        const stop = emitter.part_end(at).?;
        const width = if (start) |held| emitter.measured(.{ .first = held, .last = stop }) else 0;

        return column + width <= emitter.line_width;
    }

    fn hug_breaks(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);
        assert(emitter.depth <= bracket_depth_max);

        const hug_break = emitter.hug_break orelse return false;

        assert(emitter.hug_end != null);

        if (position < hug_break) return false;
        if (position > emitter.hug_end.?) return false;
        return emitter.depth == emitter.hug_depth;
    }

    fn hug_fits(emitter: *const Emitter, bounds: struct { end: u32, position: u32 }) bool {
        assert(bounds.position <= bounds.end);
        assert(bounds.end < emitter.raw.len);

        const column = (emitter.indent + emitter.depth) * emitter.indent_width;
        const last = emitter.part_last(.{ .first = bounds.position, .last = bounds.end });

        return column + emitter.measured(.{
            .first = last,
            .last = emitter.hug_tail(bounds.end),
        }) <= emitter.line_width;
    }

    fn part_last(emitter: *const Emitter, span: Run) u32 {
        assert(span.first <= span.last);
        assert(span.last < emitter.tokens.len);

        const stop = span.last + 1;
        var held = span.first;
        var scan = span.first;

        while (scan < stop) {
            const kind = emitter.raw[scan];
            const skipped = is_layout(kind) or kind == .comment;

            if (skipped) {
                scan += 1;

                continue;
            }

            held = scan;
            scan = emitter.part_end(scan).? + 1;
        }

        assert(held <= span.last);

        return held;
    }

    fn hug_tail(emitter: *const Emitter, end: u32) u32 {
        assert(end < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var depth: u32 = 0;
        var held = end;
        var scan = end + 1;

        while (scan < count) : (scan += 1) {
            if (emitter.powers.ends_at(held)) break;

            const kind = emitter.raw[scan];
            const bounded = depth == 0 and chains.stops(kind);

            if (ends_line(kind)) break;
            if (bounded) break;

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -= 1;

            const content = !is_layout(kind) and kind != .comment;

            if (content) held = scan;
        }

        assert(held >= end);

        return held;
    }

    pub fn unjoin(emitter: *Emitter) error{Overflow}!void {
        if (emitter.concat_span.length > 0) assert(emitter.concat_at != null);
        if (emitter.concat_grouped) assert(emitter.concat_at != null);

        const end = emitter.concat_at orelse return;

        emitter.concat_at = null;

        if (emitter.concat_grouped) {
            emitter.concat_grouped = false;

            return;
        }

        if (emitter.concat_span.length > 0) {
            emitter.concat_span = .empty;

            return;
        }

        assert(emitter.concat_span.length == 0);

        try emitter.document.push(.group_close);

        if (concat.bounds_queued(emitter, end)) try emitter.document.push(.boundary);
        if (concat.stands_alone(emitter, end)) return;

        try emitter.opens_deferred(&.{ .interrupted = 0, .lead = null });
    }

    pub fn concat_end(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var end: ?u32 = null;
        var pieces: u32 = 0;
        var scan = position;

        while (scan < count) {
            const held = switch (emitter.raw[scan]) {
                .f_string_start => emitter.fstring_end(scan) orelse break,
                .string_bytes, .string_plain => scan,
                else => break,
            };

            end = held;
            pieces += 1;
            scan = held + 1;
        }

        if (pieces < 2) return null;

        assert(end.? > position);

        return end;
    }

    pub fn fstring_end(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.raw.len);
        assert(emitter.raw[position] == .f_string_start);

        const count: u32 = @intCast(emitter.tokens.len);
        var depth: u32 = 0;
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (kind == .f_string_start) depth += 1;

            if (kind == .f_string_end) {
                depth -= 1;

                if (depth == 0) return scan;
            }
        }

        return null;
    }

    fn joined(emitter: *Emitter, span: Run) ?Span {
        assert(span.first < span.last);
        assert(span.last < emitter.raw.len);

        const marks = emitter.marks_of(span) orelse return null;
        return field.written_join(emitter, span, marks);
    }

    pub fn marks_of(emitter: *const Emitter, span: Run) ?JoinMarks {
        assert(span.first <= span.last);
        assert(span.last < emitter.raw.len);

        var marks: JoinMarks = .{ .bytes = false, .format = false, .template = false };
        var plain = false;
        var scan = span.first;

        while (scan <= span.last) {
            const held = emitter.part(scan) orelse return null;
            const spelling = held.text(emitter.source);
            const prefix = spelling[0..prefix_of(spelling)];
            const bytes = std.mem.findAny(u8, prefix, "Bb") != null;

            marks.bytes = marks.bytes or bytes;
            marks.format = marks.format or std.mem.findAny(u8, prefix, "FTft") != null;
            marks.template = marks.template or std.mem.findAny(u8, prefix, "Tt") != null;
            plain = plain or !bytes;
            scan = emitter.part_end(scan).? + 1;
        }

        if (marks.bytes) {
            if (plain) return null;
        }

        return marks;
    }

    pub fn joins(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);
        assert(is_string_start(emitter.raw[position]));

        if (docstrings.documents(emitter, .{ .first = position, .last = position })) return false;
        if (!concat.chain_joins(emitter, position)) return false;
        return emitter.joinable(position) != null;
    }

    fn joinable(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const end = emitter.concat_end(position) orelse return null;

        assert(end > position);

        const span: Run = .{ .first = position, .last = end };

        if (concat.commented(emitter, span)) return null;
        if (concat.trailed(emitter, span)) return null;
        if (concat.splits_value(emitter, span)) return null;
        if (slice.reaches(emitter, .{ .depth = emitter.depth, .position = end })) return null;

        const marks = emitter.marks_of(span) orelse return null;
        if (emitter.join_quote(span, marks.format) == null) return null;
        return end;
    }

    pub fn part(emitter: *const Emitter, position: u32) ?Span {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const end = emitter.part_end(position).?;
        const offset = emitter.tokens[position].offset;
        const held: Span = .{ .offset = offset, .length = emitter.tokens[end].end() - offset };
        const spelling = held.text(emitter.source);
        const at = prefix_of(spelling);
        const rest = spelling[at..];
        const raw = std.mem.findAny(u8, spelling[0..at], "Rr") != null;
        const tripled_double = std.mem.startsWith(u8, rest, triple_double);
        const tripled_single = std.mem.startsWith(u8, rest, triple_single);

        if (raw) return null;
        if (tripled_double) return null;
        if (tripled_single) return null;
        if (rest.len < 2) return null;

        assert(end >= position);

        return held;
    }

    pub fn join_quote(emitter: *const Emitter, span: Run, format: bool) ?u8 {
        assert(span.first <= span.last);
        assert(span.last < emitter.raw.len);

        const spelling = emitter.tokens[span.first].text(emitter.source);

        const wanted: u8 = switch (interpolated.preference(emitter, spelling)) {
            .single => '\'',
            .double, .preserve => '"',
        };

        return field.join_quote_wanted(emitter, span, format, wanted);
    }

    pub fn part_end(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.raw.len);

        if (emitter.raw[position] == .f_string_start) return emitter.fstring_end(position);

        assert(position < emitter.tokens.len);

        return position;
    }

    fn listed(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);
        assert(is_open(emitter.raw[position]));

        const count: u32 = @intCast(emitter.tokens.len);
        var commas: u32 = 0;
        var depth: u32 = 0;
        var previous: ?Kind = null;
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (is_open(kind)) depth += 1;

            if (is_close(kind)) {
                depth -= 1;

                if (depth == 0) return commas > @intFromBool(previous == .comma);
            }

            const counted = kind == .comma and depth == 1;
            const content = !is_layout(kind) and kind != .comment;

            if (counted) commas += 1;
            if (content) previous = kind;
        }

        return false;
    }

    fn hollow(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);
        assert(is_open(emitter.raw[position]));

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position + 1;

        while (scan < count) : (scan += 1) {
            if (!is_layout(emitter.raw[scan])) break;
        }

        if (scan == count) return false;
        return is_close(emitter.raw[scan]);
    }

    pub fn hugs_literal(emitter: *const Emitter, position: u32, call: bool) bool {
        assert(position < emitter.raw.len);
        assert(is_open(emitter.raw[position]));

        return concat.hugs_literal(emitter, position, call);
    }

    pub fn priority_of(emitter: *const Emitter, position: u32) u8 {
        assert(position < emitter.raw.len);
        assert(is_open(emitter.raw[position]));

        const bracket = emitter.raw[position];
        const count: u32 = @intCast(emitter.tokens.len);
        var depth: u32 = 0;
        var found: u8 = 0;
        var held: Splits = .new();
        var previous: ?Kind = null;
        var repeats: u32 = 0;
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            const skipped = is_layout(kind) or kind == .comment;
            if (skipped) continue;

            if (is_close(kind)) {
                depth -= 1;

                if (depth == 0) break;
            }

            if (depth == 1) {
                const dictionary_colon = bracket == .brace_open and kind == .colon and !held.lambda;
                const stepped = slice.leveled(emitter, scan, held.step(kind, previous), bracket);
                const priority = if (dictionary_colon) @max(stepped, priority_comma) else stepped;

                if (priority > found) {
                    found = priority;
                    repeats = 0;
                }

                repeats += @intFromBool(priority > 0 and priority == found);
            }

            depth += @intFromBool(is_open(kind));
            previous = kind;
        }

        const dotted = found == priority_dot and repeats < 2;
        if (dotted) return 0;

        assert(found <= priority_comprehension);

        return found;
    }

    pub fn priority_between(emitter: *const Emitter, range: Range) u8 {
        assert(range.start <= range.end);
        assert(range.end <= emitter.tokens.len);

        var depth: u32 = 0;
        var found: u8 = 0;
        var held: Splits = .new();
        var previous: ?Kind = null;
        var repeats: u32 = 0;

        for (range.start..range.end) |scan| {
            const kind = emitter.raw[scan];
            const skipped = is_layout(kind) or kind == .comment;
            if (skipped) continue;

            if (is_close(kind)) depth -|= 1;

            if (depth == 0) {
                const stepped = held.step(kind, previous);
                const priority = concat.leveled(emitter, @intCast(scan), stepped);

                if (priority > found) {
                    found = priority;
                    repeats = 0;
                }

                repeats += @intFromBool(priority > 0 and priority == found);
            }

            depth += @intFromBool(is_open(kind));
            previous = kind;
        }

        const dotted = found == priority_dot and repeats < 2;
        if (dotted) return 0;

        assert(found <= priority_comprehension);

        return found;
    }

    fn priority_of_element(emitter: *const Emitter, position: u32, previous: ?Kind, cap: u8) u8 {
        assert(position <= emitter.raw.len);
        assert(cap > 0);
        if (previous) |held| assert(held.is_token());

        const count: u32 = @intCast(emitter.tokens.len);
        const bound = emitter.powers.bound(.{ .end = count, .start = position });
        const bracket = emitter.frame().kind;
        const defaults = emitter.parametric();
        var annotating = emitter.frame().annotated;
        var depth: u32 = 0;
        var found: u8 = 0;
        var held = emitter.frame().splits;
        var last = previous;
        var repeats: u32 = 0;
        var scan = position;

        while (scan < bound) : (scan += 1) {
            const kind = emitter.raw[scan];
            const skipped = is_layout(kind) or kind == .comment;

            if (ends_line(kind)) break;
            if (skipped) continue;

            if (is_close(kind)) {
                if (depth == 0) break;

                depth -= 1;
            }

            if (depth == 0) {
                const dictionary_colon = kind == .colon and bracket == .brace_open and
                    !held.lambda and emitter.valued(scan + 1) != null;

                if (dictionary_colon) {
                    if (emitter.entered(scan)) {
                        found = 0;
                        repeats = 0;
                    }

                    break;
                }

                if (kind == .colon) annotating = true;

                const defaulted = defaults and annotating and kind == .equal;
                if (defaulted) break;

                const priority = slice.leveled(emitter, scan, held.step(kind, last), bracket);
                if (priority >= cap) break;

                if (priority > found) {
                    found = priority;
                    repeats = 0;
                }

                repeats += @intFromBool(priority > 0 and priority == found);
            }

            depth += @intFromBool(is_open(kind));
            last = kind;
        }

        const dotted = found == priority_dot and repeats < 2;
        if (dotted) return 0;

        assert(found < cap);

        return found;
    }

    pub fn ends_element(emitter: *Emitter, kept: u32) error{Overflow}!void {
        assert(kept <= element_depth_max);
        assert(emitter.depth <= bracket_depth_max);

        const idle = emitter.depth == 0 and emitter.wrap == null;
        if (idle) return;

        while (emitter.frame().level_count > kept) {
            var held = emitter.frame();

            held.level_count -= 1;

            const closes = held.group_count > held.level_count and emitter.concat_at == null;

            held.group_count -= @intFromBool(closes);

            emitter.set_frame(&held);

            if (closes) try emitter.document.push(.group_close);
        }

        assert(emitter.frame().level_count <= kept);
    }

    pub fn comments_from(emitter: *const Emitter, from: u32) bool {
        assert(from <= emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = from;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (kind == .comment) {
                if (!emitter.heads_line(scan)) return false;
                if (!concat.binary_floats(emitter, scan)) return true;

                continue;
            }

            if (!is_layout(kind)) return false;
        }

        return false;
    }

    pub fn closes_deferred(
        emitter: *Emitter,
        hollowed: bool,
        interrupted: u8,
        reach: u32,
    ) error{Overflow}!void {
        assert(emitter.depth <= bracket_depth_max);
        assert(reach <= emitter.frame().group_count);
        if (hollowed) assert(reach == 0);

        const idle = emitter.depth == 0 and emitter.wrap == null;
        if (idle) return;

        while (emitter.frame().group_count > reach) {
            var inner = emitter.frame();
            const level = inner.levels[inner.group_count - 1];

            inner.group_count -= 1;

            emitter.set_frame(&inner);

            if (interrupted > 0) {
                if (level >= interrupted) try emitter.document.push(.broken);
            }

            try emitter.document.push(.group_close);
        }

        var held = emitter.frame();
        const indexed = held.call and emitter.previous == .bracket_open;
        const listing = held.priority == priority_comma or held.priority == priority_comprehension;
        const spread = listing and !indexed;
        const kept = !hollowed or emitter.depth == 0 or held.sole or held.hollow or spread;

        assert(held.group_count == reach);

        if (kept) return;

        held.hollow = true;

        emitter.set_frame(&held);

        try emitter.document.push(.group_close);
    }

    fn interrupting(emitter: *const Emitter, position: u32) u8 {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const linking = operates(emitter.raw[position]) or emitter.raw[position] == .dot;

        if (linking) {
            const prior = emitter.prior_token_before(position);
            const noted = if (prior) |at| emitter.raw[at] == .comment else false;
            const pending = if (emitter.pending_word) |word| word.position == position else false;
            const separated = noted or pending;

            if (separated) {
                const operand = emitter.part_before(position) orelse return 0;
                const linked = kind_parted(emitter.raw[position], emitter.raw[operand]);
                return slice.leveled(emitter, position, linked, emitter.frame().kind);
            }
        }

        const tail = emitter.part_before(position) orelse return 0;
        const operator = concat.operator_head(emitter, tail) orelse tail;
        const kind = emitter.raw[operator];

        if (kind_joined(kind)) {
            if (is_string_start(emitter.raw[position])) {
                const level = concat.string_parted(emitter, position, priority_string);
                return if (level == 0) priority_dot else level;
            }

            return 0;
        }

        if (concat.operator_head(emitter, tail) == null) return 0;

        const before = emitter.part_before(operator) orelse return 0;
        const linked = kind_parted(kind, emitter.raw[before]);
        const priority = concat.leveled(emitter, operator, linked);
        const span: concat.OperatorSpan = .{ .operator = tail, .position = position };
        const laid = priority > 0 and concat.slice_laid(emitter, span, priority);
        const top = if (laid) emitter.priority_of_element(position, kind, priority) else 0;
        return if (top > 0) top else priority;
    }

    fn opens_deferred(emitter: *Emitter, pending: *const Deferred) error{Overflow}!void {
        assert(emitter.depth <= bracket_depth_max);
        if (pending.lead) |element| assert(element == .text or element == .if_flat);

        const idle = emitter.depth == 0 and emitter.wrap == null;
        if (idle) return;

        var leading = pending.lead;
        var emptied = emitter.frame();
        const reopens = emitter.depth > 0 and emptied.hollow;

        if (reopens) {
            emptied.hollow = false;

            emitter.set_frame(&emptied);

            try emitter.document.push(.group_open);
        }

        while (emitter.frame().group_count > emitter.frame().level_count) {
            var held = emitter.frame();

            held.group_count -= 1;

            emitter.set_frame(&held);

            try emitter.document.push(.group_close);
        }

        while (emitter.frame().group_count < emitter.frame().level_count) {
            var held = emitter.frame();

            held.group_count += 1;

            emitter.set_frame(&held);

            try emitter.document.push(.group_open);

            if (leading) |element| try emitter.document.push(element);

            leading = null;

            if (pending.interrupted > 0) {
                const level = held.levels[held.group_count - 1];

                if (level >= pending.interrupted) try emitter.document.push(.broken);
            }
        }

        assert(emitter.frame().group_count == emitter.frame().level_count);
    }

    fn reopened(emitter: *Emitter, head: u32) error{Overflow}!void {
        assert(head < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const spacing = concat.boundary_spacing(emitter, head);

        if (spacing == .none) {
            return emitter.opens_deferred(&.{
                .interrupted = emitter.interruption(head),
                .lead = null,
            });
        }

        const span = emitter.document.literal_span(emitter.literals.spacer);
        const kept: Element = .{ .text = .{ .source = .literal, .span = span } };
        const lead: Element = if (spacing == .kept) kept else .{ .if_flat = span };

        try emitter.opens_deferred(&.{ .interrupted = 0, .lead = lead });
    }

    pub fn starts_element(
        emitter: *Emitter,
        position: u32,
        kind: Kind,
        cap: u8,
    ) error{Overflow}!void {
        assert(position < emitter.raw.len);
        assert(kind.is_token());
        assert(cap <= priority_comprehension);

        return emitter.starts_element_from(position + 1, kind, cap);
    }

    fn starts_element_from(
        emitter: *Emitter,
        from: u32,
        previous: ?Kind,
        cap: u8,
    ) error{Overflow}!void {
        assert(from <= emitter.raw.len);
        assert(emitter.depth <= bracket_depth_max);
        if (previous) |held| assert(held.is_token());
        assert(cap <= priority_comprehension);

        const idle = emitter.depth == 0 and emitter.wrap == null;
        if (idle) return;

        var held = cap;

        while (held > 0) {
            const priority = emitter.priority_of_element(from, previous, held);
            var current = emitter.frame();
            const at = current.level_count;

            if (priority == 0) break;
            if (at == element_depth_max) break;

            assert(priority < held);

            current.levels[at] = priority;
            current.level_count = at + 1;

            const settled = emitter.concat_at == null and current.group_count == at;
            const opens = settled and !emitter.comments_from(from);

            if (opens) current.group_count = at + 1;

            emitter.set_frame(&current);

            if (opens) try emitter.document.push(.group_open);

            held = priority;
        }
    }

    fn inlined(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .colon);

        const spacing = emitter.spaced(.colon);

        try emitter.text(position, spacing);

        const column = emitter.line_indent(emitter.tokens[position].offset);

        emitter.@"inline" += 1;
        emitter.inline_ending = false;
        emitter.pending_break = true;

        try emitter.indented(.{ .column = column + 1, .position = position });
    }

    pub fn comment(emitter: *Emitter, position: u32, own_line: bool) error{Overflow}!void {
        assert(position < emitter.raw.len);
        assert(emitter.raw[position] == .comment);

        const held = emitter.frame();

        if (suffix.bound_at(emitter, emitter.tokens[position].offset) != null) {
            const lone = held.kind == .bracket_open and held.call and !held.commas;

            if (!lone) try emitter.separates(position);

            const resumes = slice.resumes(emitter, position) or elided.resumes(emitter, position);

            emitter.pending_break = !resumes;

            return suffix.lands_last(emitter, position);
        }

        const standalone = !own_line and elided.comment_leads(emitter, position);
        const alone = own_line or standalone;

        const ending = !own_line and emitter.depth > 0 and
            emitter.separates_closing(position, held.kind);

        const indexed = held.kind == .bracket_open and held.call;
        const sliced = ending and indexed and emitter.previous != .comma;
        const closing = ending and (standalone or sliced);
        const tupled_slice = !own_line and sliced and held.commas;

        if (tupled_slice) {
            try emitter.ends_element(0);
            try emitter.separates(position);
        }

        if (closing) try emitter.closes_early(sliced);

        if (!own_line) {
            if (!sliced) try emitter.separates(position);
        }

        const lined = standalone and !emitter.parted();

        if (lined) {
            if (slice.spaces(emitter, position)) try emitter.trailing_space();

            try emitter.document.push(.hard_line);
        }

        if (alone) {
            emitter.suffixes.held = false;

            try emitter.text(position, false);
        } else {
            const widened = slice.spaces(emitter, position) and !suffix.pending(emitter, position);

            if (widened) try emitter.document.push(.space);

            try suffix.rides(emitter, position);
        }

        emitter.pending_break = true;
    }

    fn closes_early(emitter: *Emitter, sliced: bool) error{Overflow}!void {
        assert(emitter.depth > 0);
        assert(emitter.depth <= bracket_depth_max);

        try emitter.ends_element(0);

        const held = emitter.frame();

        const grouped = !held.sole and !held.hollow and !held.hugged and !held.commented and
            (sliced or !held.commas);

        if (!grouped) return;
        if (held.priority == priority_comprehension) return;

        emitter.frames[emitter.depth - 1].commented = true;

        try emitter.document.push(.group_close);
    }

    pub fn separates(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.raw.len);
        assert(emitter.depth <= bracket_depth_max);

        if (emitter.depth == 0) return;

        const held = emitter.frame();
        const prior = emitter.prior_token_before(position);
        const commented_prior = if (prior) |at| emitter.raw[at] == .comment else false;
        const bare = !held.commas and !held.owes;
        const opened = if (emitter.previous) |previous| is_open(previous) else false;
        const exempt = held.hugged or held.trailed or opened or emitter.previous == .comma;
        if (exempt) return;
        if (commented_prior) return;
        if (bare) return;
        if (!emitter.separates_closing(position, held.kind)) return;

        const trailing = emitter.document.literal_span(emitter.literals.comma);

        try emitter.document.push(.{ .if_broken = trailing });
    }

    pub fn separates_closing(emitter: *const Emitter, position: u32, opening: Kind) bool {
        assert(position < emitter.raw.len);
        assert(is_open(opening));

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position + 1;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            const skipped = kind == .comment or is_layout(kind);
            if (skipped) continue;
            if (interpolated.field_ends(emitter, scan)) return true;
            return is_close(kind) and opened_by(kind) == opening;
        }

        return true;
    }

    fn suite(emitter: *Emitter, position: u32) error{Overflow}!bool {
        assert(position < emitter.raw.len);
        assert(emitter.raw[position] == .colon);

        const soft_case = emitter.opens_case_clause(position);
        const suited = opens_suite(emitter.line_first) or soft_case;
        if (!suited) return false;

        const definition = !soft_case and emitter.opens_definition(emitter.line_first_at.?);
        const collapses = definition or emitter.stub;
        const body = if (collapses) stub_file.body_at(emitter, position) else null;
        const gathers = body != null and !body.?.commented_header;
        const inlined_body = if (collapses) stub_file.inline_body(emitter, position) else null;
        const collapsed = if (gathers) body else inlined_body;
        const ellipsis = body != null or inlined_body != null;
        const functional = emitter.line_first != .class_keyword and emitter.line_first != .at;

        emitter.stubbed = definition and ellipsis;
        emitter.stubbed_function = emitter.stubbed and functional;

        if (emitter.stub) stub_file.ellipsis(emitter, emitter.stubbed);

        if (collapsed) |held| {
            if (held.parenthesized) emitter.marks.stub_open = held.open_paren;
        }

        if (gathers) {
            try emitter.stubbing(position, body.?);

            return true;
        }

        const inlining = !ellipsis and emitter.inlines(position);

        if (inlining) {
            try emitter.inlined(position);

            return true;
        }

        return false;
    }

    fn opens_case_clause(emitter: *const Emitter, colon_at: u32) bool {
        assert(colon_at < emitter.raw.len);
        assert(emitter.raw[colon_at] == .colon);

        const opener_at = emitter.line_first_at orelse return false;
        if (emitter.raw[opener_at] != .identifier) return false;
        if (colon_at <= opener_at + 1) return false;

        const bytes = emitter.tokens[opener_at].text(emitter.source);
        if (!std.mem.eql(u8, bytes, "case")) return false;
        return onset.soft_header(emitter, opener_at);
    }

    fn stubbing(emitter: *Emitter, position: u32, body: stub_file.Body) error{Overflow}!void {
        assert(position < emitter.raw.len);
        assert(emitter.raw[position] == .colon);
        assert(body.ellipsis < emitter.raw.len);

        const spacing = emitter.spaced(.colon);

        try emitter.text(position, spacing);

        if (body.parenthesized) {
            emitter.lowered += 1;
            emitter.until = body.open_paren;

            return;
        }

        const end = stub_file.body_end(emitter, body).?;
        const riding = emitter.rider(body.end_token);

        assert(end.until > body.ellipsis);

        try emitter.document.push(.space);
        try emitter.text(body.ellipsis, false);

        if (riding) |comment_at| try emitter.rides(comment_at);
        if (end.dedented) emitter.lowered += 1;

        emitter.pending_break = true;
        emitter.until = end.until;
    }

    fn inlines(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position + 1;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            if (kind == .comment) return false;
            if (ends_line(kind)) return false;
            if (!is_layout(kind)) return true;
        }

        return false;
    }

    fn outlines(emitter: *Emitter) error{Overflow}!void {
        assert(emitter.@"inline" <= emitter.indent);
        assert(emitter.indent <= bracket_depth_max);

        emitter.inline_ending = false;

        while (emitter.@"inline" > 0) {
            emitter.@"inline" -= 1;

            emitter.leave_block();

            try emitter.document.push(.dedent);
        }
    }

    fn splits_held(emitter: *const Emitter) Splits {
        assert(emitter.depth <= bracket_depth_max);

        if (emitter.depth > 0) return emitter.frames[emitter.depth - 1].splits;
        if (emitter.wrap != null) return emitter.wrapper.splits;
        return .new();
    }

    fn parting(emitter: *Emitter, position: u32, kind: Kind) u8 {
        assert(kind.is_token());
        assert(emitter.raw[position] == kind);
        assert(emitter.depth <= bracket_depth_max);

        const previous = emitter.previous;

        if (emitter.depth == 0) {
            if (emitter.wrap != null) {
                const stepped = emitter.wrapper.splits.step(kind, previous);
                return concat.leveled(emitter, position, stepped);
            }

            var fresh: Splits = .new();
            return concat.leveled(emitter, position, fresh.step(kind, previous));
        }

        const returned = emitter.frames[emitter.depth - 1].splits.step(kind, previous);

        assert(returned < std.math.maxInt(u8));

        return slice.leveled(emitter, position, returned, emitter.frame().kind);
    }

    fn valued(emitter: *const Emitter, position: u32) ?u32 {
        assert(position <= emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var depth: u32 = 0;
        var previous: ?Kind = null;
        var prior: ?u32 = null;
        var splits: Splits = .new();
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            const skipped = is_layout(kind) or kind == .comment;
            if (skipped) continue;

            if (is_close(kind)) {
                if (depth == 0) return null;

                depth -= 1;
            }

            if (depth == 0) {
                if (kind == .comma) return null;

                const bracketed = is_open(kind) and emitter.holds(scan + 1);
                if (bracketed) return scan;
                if (splits.step(kind, previous) > 0) return prior;
            }

            depth += @intFromBool(is_open(kind));
            previous = kind;
            prior = scan;
        }

        return null;
    }

    fn holds(emitter: *const Emitter, position: u32) bool {
        assert(position <= emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            const content = !is_layout(kind) and kind != .comment;
            if (content) return !is_close(kind);
        }

        return false;
    }

    fn entry_at(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.raw.len);
        assert(emitter.raw.len == emitter.tokens.len);

        var depth: u32 = 0;
        var scan = position;

        while (scan > 0) {
            scan -= 1;

            const kind = emitter.raw[scan];

            if (is_open(kind)) {
                if (depth == 0) {
                    assert(scan + 1 <= emitter.tokens.len);

                    return scan + 1;
                }

                depth -= 1;

                continue;
            }

            if (is_close(kind)) {
                depth += 1;

                continue;
            }

            const separated = depth == 0 and kind == .comma;

            if (separated) {
                assert(scan + 1 <= emitter.tokens.len);

                return scan + 1;
            }
        }

        return null;
    }

    pub fn measured(emitter: *const Emitter, span: Run) u32 {
        assert(emitter.raw.len == emitter.tokens.len);
        if (span.first <= span.last) assert(span.last < emitter.raw.len);

        var measure: Measure = .{ .held = null, .scan = span.first, .width = 0 };

        emitter.measure_through(&measure, span.last);

        return measure.width;
    }

    pub fn measure_through(emitter: *const Emitter, measure: *Measure, to: u32) void {
        assert(emitter.raw.len == emitter.tokens.len);
        if (measure.scan <= to) assert(to < emitter.raw.len);

        while (measure.scan <= to) {
            const scan = measure.scan;
            const kind = emitter.raw[scan];
            const piece = emitter.tokens[scan];
            const skipped = emitter.elides_at(scan) or is_layout(kind) or piece.length == 0;

            if (skipped) {
                measure.scan += 1;

                continue;
            }

            const blank = if (measure.held) |prior| blank_between(emitter, prior, scan) else false;

            if (concat.string_run(emitter, .{ .first = scan, .last = to })) |stringed| {
                measure.width += stringed.width + @intFromBool(blank);
                measure.held = stringed.held;
                measure.scan = stringed.last + 1;

                continue;
            }

            const width = token_columns(emitter, piece);

            measure.width += width + @intFromBool(blank);
            measure.held = kind;
            measure.scan += 1;
        }
    }

    fn measured_line(emitter: *const Emitter, range: Range) u32 {
        assert(range.start < emitter.tokens.len);
        assert(range.end <= emitter.tokens.len);

        const last = @min(range.end, @as(u32, @intCast(emitter.tokens.len)) - 1);
        return emitter.measured(.{ .first = range.start, .last = last });
    }

    fn entered(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);
        assert(emitter.depth <= bracket_depth_max);

        const head = emitter.valued(position + 1) orelse return false;
        const entry = emitter.entry_at(position) orelse return false;
        const start = power.significant_after(emitter, entry - 1) orelse return false;
        const column = (emitter.indent + emitter.depth) * emitter.indent_width;

        assert(start <= position);

        if (forces_break(emitter, .{ .end = position, .start = start })) return false;

        return column + emitter.measured(.{ .first = start, .last = head }) <= emitter.line_width;
    }

    pub fn keyed(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.raw.len);
        assert(emitter.depth <= bracket_depth_max);

        if (emitter.depth == 0) return false;
        if (emitter.frame().kind != .brace_open) return false;

        const count: u32 = @intCast(emitter.tokens.len);
        var depth: u32 = 0;
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (is_close(kind)) {
                if (depth == 0) return false;

                depth -= 1;

                continue;
            }

            if (is_open(kind)) {
                depth += 1;

                continue;
            }

            if (depth > 0) continue;
            if (kind == .comma) return false;
            if (kind == .newline) return false;
            if (kind == .colon) return emitter.entered(scan);
        }

        return false;
    }

    pub fn rides(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.raw.len);
        assert(emitter.raw[position] == .comment);

        emitter.until = position + 1;

        if (emitter.suffixes.queued) return suffix.push_last(emitter, position);

        try suffix.gapped(emitter, position);
        try emitter.texted(position, false);
    }

    fn relit(emitter: *Emitter, span: Span) ?Span {
        assert(span.end() <= emitter.source.len);

        const bytes = span.text(emitter.source);
        const offset = emitter.arena.count();
        const preference = interpolated.preference(emitter, bytes);

        relettered(emitter.arena, bytes, preference) catch |err| switch (err) {
            error.Overflow => {
                emitter.arena.truncate(offset);

                return null;
            },
        };

        assert(emitter.arena.count() >= offset);

        return emitter.written(offset, bytes);
    }

    pub fn written(emitter: *Emitter, offset: u32, bytes: []const u8) ?Span {
        assert(offset <= emitter.arena.count());
        assert(bytes.len <= std.math.maxInt(u32));

        const held: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };

        if (std.mem.eql(u8, held.text(emitter.arena.const_slice()), bytes)) {
            emitter.arena.truncate(offset);

            return null;
        }

        if (held.length == 0) assert(bytes.len > 0);

        return held;
    }

    fn renumber(emitter: *Emitter, span: Span) ?Span {
        assert(span.end() <= emitter.source.len);

        const bytes = span.text(emitter.source);
        const offset = emitter.arena.count();

        numbered(emitter.arena, bytes) catch |err| switch (err) {
            error.Overflow => {
                emitter.arena.truncate(offset);

                return null;
            },
        };

        assert(emitter.arena.count() >= offset);

        return emitter.written(offset, bytes);
    }

    fn step(emitter: *Emitter, position: u32, kind: Kind, wrote: *bool) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == kind);

        if (kind == .dedent) {
            if (emitter.lowered > 0) {
                emitter.lowered -= 1;

                return;
            }

            emitter.leave_block();

            return emitter.document.push(.dedent);
        }

        if (kind == .indent) {
            return emitter.indented(.{
                .column = emitter.column_after(position),
                .position = position,
            });
        }

        if (kind == .newline) {
            if (emitter.wrap == position) try emitter.unwrap();

            emitter.pending_break = wrote.*;

            if (emitter.@"inline" > 0) {
                const next = position + 1;
                const kept_comment = next < emitter.raw.len and
                    branch.keeps(emitter, next);

                if (kept_comment) {
                    emitter.inline_ending = true;

                    return;
                }

                return emitter.outlines();
            }

            return;
        }

        wrote.* = true;

        if (emitter.wrap == position) try emitter.unwrap();

        return emitter.token(position, kind);
    }

    fn wide(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!bool {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == kind);

        if (emitter.region_end(position)) |region| {
            try emitter.verbatim(.{ .first = position, .last = region });

            return true;
        }

        if (emitter.formatted.active()) {
            if (try interpolated.piece(emitter, position, kind)) return true;
        }

        if (kind != .f_string_start) return false;

        try emitter.fstring(position);

        return true;
    }

    fn elides(emitter: *Emitter, position: u32, kind: Kind) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.elisions <= bracket_depth_max);
        assert(kind.is_token());

        const closes = kind == .paren_close and emitter.elisions > 0 and
            emitter.elided[emitter.elisions - 1] == position;

        if (closes) {
            emitter.elisions -= 1;

            return true;
        }

        if (kind != .paren_open) return false;
        if (emitter.elisions == bracket_depth_max) return false;
        if (emitter.binds(position)) return false;

        var close_at = elided.doubled(emitter, position) orelse
            elided.doubled_target(emitter, position);
        const marks = emitter.marks;
        const itemed = if (marks.items) |*items| item.verdict(emitter, items, position) else null;

        if (itemed) |held| {
            switch (held) {
                .deferred, .kept => return false,
                .elided => |elided_at| close_at = elided_at,
            }
        }

        if (close_at == null) {
            if (emitter.depth > 0) {
                const bodied = emitter.previous == .colon and
                    emitter.lambdas(emitter.at_previous.?);
                const awaited = emitter.previous == .await_keyword and emitter.powers.count > 0;
                const nested = bodied or awaited;
                if (!nested) return false;
            }

            switch (elided.elidable(emitter, position)) {
                .deferred => emitter.suffixes.deferred = true,
                .elided => |elided_at| close_at = elided_at,
                .kept => {},
            }
        }

        const held = close_at orelse return false;

        emitter.elided[emitter.elisions] = held;
        emitter.elisions += 1;

        assert(held > position);

        emitter.elided_line.record(.{ .close_at = held, .open_at = position });

        return true;
    }

    pub fn binds(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(is_open(emitter.raw[position]));

        return suffix.bound_at(emitter, emitter.tokens[position].offset) != null;
    }

    pub fn elides_at(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);

        return emitter.elided_line.holds(position);
    }

    pub fn drops(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);

        return emitter.elided_line.holds(position);
    }

    pub fn omits(emitter: *const Emitter, scoped: Scoped) bool {
        assert(scoped.start < scoped.end);
        assert(scoped.end <= emitter.tokens.len);
        if (scoped.dropped) |held| assert(held < emitter.tokens.len);

        if (assignment.omits_resumed(emitter, scoped.start)) return true;
        if (onset.hollows(emitter, scoped)) return false;
        if (onset.chain_omits(emitter, scoped)) |omitted| return omitted;

        const inner = switch (emitter.omits_fitted(scoped)) {
            .decided => |omitted| return omitted,
            .primary => |primary| primary,
        };

        if (assignment.omits(emitter, inner.start)) |omitted| return omitted;
        if (onset.iterable_omits(emitter, inner.start)) |omitted| return omitted;
        return emitter.omits_primary(inner, inner.end == scoped.end);
    }

    fn omits_fitted(emitter: *const Emitter, scoped: Scoped) OmitsDecision {
        assert(scoped.start < scoped.end);
        assert(scoped.end <= emitter.tokens.len);
        if (scoped.dropped) |held| assert(held < emitter.tokens.len);

        const listed_whole = emitter.listed_line(.{ .from = scoped.start + 1, .stop = scoped.end });
        const outer: Brackets = .{ .close_at = scoped.end, .open_at = scoped.start };
        const returned = listed_whole and emitter.raw[scoped.start] == .return_keyword;
        if (returned) return .{ .decided = emitter.omits_coupled(outer) };

        const bare_listed = listed_whole and !is_open(emitter.raw[scoped.start]);
        if (bare_listed) return .{ .decided = false };

        const close_at = if (listed_whole) scoped.end else emitter.named_end(outer);
        const brackets: Brackets = .{ .close_at = close_at, .open_at = scoped.start };
        const from = concat.callee_from(emitter, brackets);
        const split = statement.operator_split(emitter, .{ .end = close_at, .start = from });
        const inner_range: Range = .{ .end = close_at, .start = scoped.start + 1 };

        if (split.count > 1) {
            if (power.signs_whole(emitter, brackets)) return .{ .decided = true };
            if (split.found != priority_comparator) return .{ .decided = false };
            if (!spanned.spans(emitter, brackets)) return .{ .decided = false };
            return .{ .decided = spanned.spans_head(emitter, inner_range, split.found) };
        }

        if (spanned.omits(emitter, brackets, split.found)) return .{ .decided = true };

        const dotted = split.found == 0 or split.found == priority_dot;
        const hollowed = !dotted and item.hollow(emitter, inner_range);
        if (hollowed) return .{ .decided = false };
        if (emitter.omits_whole(brackets)) return .{ .decided = true };

        const spanning = !dotted and spanned.spans(emitter, brackets);
        if (spanning) return .{ .decided = spanned.spans_head(emitter, inner_range, split.found) };

        if (emitter.omits_parenthesized(scoped, close_at)) |omitted| {
            return .{ .decided = omitted };
        }

        const inner: Scoped = .{
            .dropped = scoped.dropped,
            .end = close_at,
            .start = scoped.start,
        };

        if (dotted) {
            if (emitter.primaried(brackets)) return .{ .primary = inner };
        }

        if (split.found == priority_comma) {
            if (emitter.parted_at(brackets, priority_comma)) |comma_at| {
                const head: Scoped = .{
                    .dropped = scoped.dropped,
                    .end = comma_at,
                    .start = scoped.start,
                };

                if (emitter.omits_tail(head)) return .{ .decided = true };
            }
        }

        if (split.found == priority_string_trailed) return .{ .decided = false };
        return .{ .decided = emitter.omits_tail(inner) };
    }

    fn omits_parenthesized(emitter: *const Emitter, scoped: Scoped, close_at: u32) ?bool {
        assert(scoped.start < close_at);
        assert(close_at <= scoped.end);

        const first = emitter.next_token(.{ .end = close_at, .start = scoped.start }) orelse {
            return null;
        };

        if (!onset.parenthesized_first(emitter, .{ .end = close_at, .start = first })) return null;

        const same = scoped.dropped == scoped.start and close_at == scoped.end;
        const trailing = onset.trailing_columns(emitter, close_at + @intFromBool(same));

        return emitter.omits_head(.{
            .close_at = close_at,
            .first = first,
            .trailing = trailing,
        });
    }

    fn omits_coupled(emitter: *const Emitter, bounds: Brackets) bool {
        assert(bounds.open_at < bounds.close_at);
        assert(bounds.close_at <= emitter.tokens.len);
        assert(emitter.raw[bounds.open_at] == .return_keyword);

        const brackets: Brackets = .{ .close_at = bounds.close_at, .open_at = bounds.open_at };
        const comma_at = emitter.parted_at(brackets, priority_comma).?;
        const after: Brackets = .{ .close_at = bounds.close_at, .open_at = comma_at };
        if (emitter.parted_at(after, priority_comma) != null) return false;
        if (spanned.spans(emitter, brackets)) return false;

        const flat = emitter.indent * emitter.indent_width;
        var start = bounds.open_at;

        for (bounds.open_at..bounds.close_at) |_| {
            const opening = emitter.primary_bracket(.{
                .close_at = bounds.close_at,
                .open_at = start,
            }) orelse {
                const last = emitter.prior_token(.{
                    .end = bounds.close_at,
                    .start = start,
                }) orelse return start > bounds.open_at;

                if (start == bounds.open_at) return false;

                return flat + emitter.measured(.{
                    .first = start,
                    .last = last,
                }) <= emitter.line_width;
            };

            const riding = onset.rider_columns(emitter, opening);
            const width = flat + emitter.measured(.{ .first = start, .last = opening }) + riding;
            if (width > emitter.line_width) return false;

            start = emitter.closed_at(opening) orelse return false;
        }

        return false;
    }

    pub fn omits_split(emitter: *const Emitter, brackets: Brackets) OmitsSplit {
        assert(brackets.open_at < brackets.close_at);
        assert(brackets.close_at <= emitter.tokens.len);

        const from = concat.callee_from(emitter, brackets);
        return emitter.splits_from(.{ .end = brackets.close_at, .start = from });
    }

    pub fn splits_from(emitter: *const Emitter, range: Range) OmitsSplit {
        assert(range.start <= range.end);
        assert(range.end <= emitter.tokens.len);

        var count: u32 = 0;
        var depth: u32 = 0;
        var found: u8 = 0;
        var previous: ?Kind = null;
        var splits: Splits = .new();
        var scan = range.start;

        while (scan < range.end) : (scan += 1) {
            const kind = emitter.raw[scan];
            if (is_layout(kind)) continue;

            if (depth == 0) {
                const priority = concat.string_parted(emitter, scan, splits.step(kind, previous));

                if (priority > found) {
                    found = priority;
                    count = 0;
                }

                const counted = priority > 0 and priority == found;

                if (counted) count += 1;
            }

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;

            previous = kind;
        }

        assert(count <= range.end - range.start);
        assert(found <= priority_comprehension);

        return .{ .count = count, .found = found };
    }

    fn omits_whole(emitter: *const Emitter, bounds: Brackets) bool {
        assert(bounds.open_at < bounds.close_at);
        assert(bounds.close_at <= emitter.tokens.len);

        const last = emitter.prior_token(.{
            .end = bounds.close_at,
            .start = bounds.open_at,
        }) orelse return false;

        const closed = is_close(emitter.raw[last]);
        const virtual = if (closed)
            null
        else
            emitter.powered_last(.{ .first = bounds.open_at, .last = last });

        if (!closed) {
            if (virtual == null) return false;
        }

        const opening = virtual orelse (emitter.opened_at(last) orelse return false);
        var scan = bounds.open_at;

        for (bounds.open_at..bounds.close_at) |_| {
            const held = emitter.next_token(.{
                .end = bounds.close_at,
                .start = scan,
            }) orelse return false;

            assert(held > scan);

            if (held == opening) return virtual == null or is_unary(emitter.raw[held]);
            if (!is_unary(emitter.raw[held])) return false;

            scan = held;
        }

        return false;
    }

    pub fn omits_head(emitter: *const Emitter, head: Head) bool {
        assert(head.first < head.close_at);
        assert(head.trailing < std.math.maxInt(u32));

        return onset.omits_head(emitter, head);
    }

    fn powered_last(emitter: *const Emitter, span: Run) ?u32 {
        assert(span.first < span.last);
        assert(span.last < emitter.tokens.len);

        var depth: u32 = 0;
        var previous: ?Kind = emitter.raw[span.first];
        var scan = span.first + 1;

        while (scan < span.last) : (scan += 1) {
            const kind = emitter.raw[scan];
            if (is_layout(kind)) continue;
            if (kind == .comment) continue;

            if (depth == 0) {
                if (is_unary(kind)) {
                    if (power.powered_after(emitter, scan, previous) == span.last) {
                        assert(scan <= emitter.tokens.len);

                        return scan;
                    }
                }
            }

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;

            previous = kind;
        }

        return null;
    }

    fn omits_primary(emitter: *const Emitter, scoped: Scoped, fitting: bool) bool {
        assert(scoped.start < scoped.end);
        assert(scoped.end <= emitter.tokens.len);
        if (scoped.dropped) |held| assert(held < emitter.tokens.len);

        const guarded = onset.guards_scoped(emitter, scoped);
        const parenthesized = emitter.messages(scoped.start) or guarded;

        if (!parenthesized) {
            if (!emitter.wrap_opens(scoped.start, scoped.dropped)) return true;
        }

        const brackets: Brackets = .{ .close_at = scoped.end, .open_at = scoped.start };

        const opening = emitter.primary_bracket(brackets) orelse {
            if (parenthesized) return false;
            if (emitter.raw[scoped.start] == .from_keyword) return true;
            if (emitter.raw[scoped.start] == .raise_keyword) return true;
            if (emitter.raw[scoped.start] == .yield_keyword) return true;
            if (onset.delegates(emitter, scoped.start)) return true;
            if (item.closes_wide(emitter, scoped)) return true;
            return !emitter.wrap_holds(.{ .close_at = scoped.end, .open_at = scoped.start });
        };

        const width: WidthScope = .{
            .dropped = scoped.dropped,
            .open_at = scoped.start,
            .opening = opening,
        };

        if (emitter.omits_width(&width)) return true;
        if (!fitting) return false;
        if (emitter.messages(scoped.start)) return false;
        if (guarded) return false;

        return !emitter.holds_from(.{
            .close_at = (emitter.rider(opening) orelse opening) + 1,
            .from = scoped.start + 1,
        });
    }

    pub fn messages(emitter: *const Emitter, open_at: u32) bool {
        assert(open_at < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        return onset.message_comma(emitter, open_at) != null;
    }

    pub fn format_end(emitter: *const Emitter, position: u32) u32 {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var depth: u32 = 0;
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (kind == .f_string_start) depth += 1;

            if (kind == .f_string_end) {
                depth -= 1;

                if (depth == 0) return scan;
            }
        }

        return position;
    }

    fn wrap_opens(emitter: *const Emitter, open_at: u32, dropped: ?u32) bool {
        assert(open_at < emitter.tokens.len);
        assert(emitter.indent <= bracket_depth_max);
        if (dropped) |held| assert(held < emitter.tokens.len);

        return emitter.head_columns(open_at, dropped) + 2 <= emitter.line_width;
    }

    fn wrap_holds(emitter: *const Emitter, bounds: struct { close_at: u32, open_at: u32 }) bool {
        assert(bounds.open_at < bounds.close_at);
        assert(bounds.close_at <= emitter.tokens.len);

        return emitter.holds_from(.{ .close_at = bounds.close_at, .from = bounds.open_at + 1 });
    }

    pub fn holds_from(emitter: *const Emitter, bounds: struct { close_at: u32, from: u32 }) bool {
        assert(bounds.from <= bounds.close_at);
        assert(bounds.close_at <= emitter.tokens.len);

        var held: ?Kind = null;
        var paren_deduct: u32 = 0;
        var scan = bounds.from;
        var width = (emitter.indent + 1) * emitter.indent_width +
            suffix.floated_columns(emitter, .{ .end = bounds.close_at, .start = bounds.from });

        while (scan < bounds.close_at) {
            const kind = emitter.raw[scan];
            const lexeme = emitter.tokens[scan];
            const skipped = emitter.elides_at(scan) or is_layout(kind) or lexeme.length == 0;

            if (skipped) {
                scan += 1;

                continue;
            }

            const lead_paren = held == null and kind == .paren_open;

            if (lead_paren) {
                if (onset.inlined_atom_parens(emitter, scan)) |atom| {
                    paren_deduct = atom.pairs * 2;
                }
            }

            const blank: u32 = if (held) |prior|
                @intFromBool(blank_between(emitter, prior, scan))
            else
                0;

            if (concat.string_run(emitter, .{
                .first = scan,
                .last = bounds.close_at - 1,
            })) |stringed| {
                width += stringed.width + blank;
                held = stringed.held;
                scan = stringed.last + 1;

                continue;
            }

            if (kind == .comment) {
                const noted = Comment.at(emitter, scan);

                width += if (held == null) noted.width() else noted.columns();
            } else {
                width += token_columns(emitter, lexeme) + blank;
            }

            held = kind;
            scan += 1;
        }

        return width -| paren_deduct <= emitter.line_width;
    }

    pub fn element_start(emitter: *const Emitter, ceiling: u32) ?u32 {
        assert(ceiling < emitter.tokens.len);
        assert(emitter.depth <= bracket_depth_max);

        const line_first = emitter.line_first_at orelse return null;
        if (emitter.depth > 0) return elided.element_first(emitter, ceiling);
        if (emitter.wrap == null) return line_first;

        const first = elided.element_first(emitter, ceiling);
        return if (emitter.raw[first] == .else_keyword) first else line_first;
    }

    pub fn element_indent(emitter: *const Emitter, start: u32) u32 {
        assert(start < emitter.tokens.len);
        assert(emitter.depth <= bracket_depth_max);

        const leading = emitter.line_first_at == start;
        const wrapping_depth = @max(emitter.depth, @intFromBool(emitter.wrap != null));
        const deeper = if (leading) 0 else wrapping_depth;
        const nested = (emitter.indent + deeper) * emitter.indent_width;

        assert(nested < std.math.maxInt(u32));

        return nested;
    }

    fn head_columns(emitter: *const Emitter, ceiling: u32, dropped: ?u32) u32 {
        assert(ceiling < emitter.tokens.len);
        assert(emitter.indent <= bracket_depth_max);
        if (dropped) |held| assert(held < emitter.tokens.len);

        const flat = emitter.indent * emitter.indent_width;

        assert(flat < std.math.maxInt(u32));

        const start = emitter.element_start(ceiling) orelse return flat;
        var held: ?Kind = null;
        var scan = start;
        var width = emitter.element_indent(start);

        while (scan <= ceiling) {
            const kind = emitter.raw[scan];
            const lexeme = emitter.tokens[scan];
            const absent = scan == dropped or emitter.drops(scan);
            const skipped = absent or is_layout(kind) or lexeme.length == 0;

            if (skipped) {
                scan += 1;

                continue;
            }

            const blank: u32 = if (held) |prior|
                @intFromBool(blank_between(emitter, prior, scan))
            else
                0;

            if (kind == .f_string_start) {
                const end = emitter.format_end(scan);

                width += emitter.tokens[end].end() - lexeme.offset + blank;
                held = .f_string_end;
                scan = end + 1;

                continue;
            }

            width += token_columns(emitter, lexeme) + blank;
            held = kind;
            scan += 1;
        }

        assert(width >= flat);

        return width;
    }

    fn named_end(emitter: *const Emitter, brackets: Brackets) u32 {
        assert(brackets.open_at < brackets.close_at);
        assert(brackets.close_at <= emitter.tokens.len);

        const last = emitter.prior_token(.{
            .end = brackets.close_at,
            .start = brackets.open_at,
        }) orelse {
            return brackets.close_at;
        };

        if (emitter.raw[last] != .identifier) return brackets.close_at;

        const word = emitter.prior_token(.{
            .end = last,
            .start = brackets.open_at,
        }) orelse return brackets.close_at;

        if (emitter.raw[word] == .as_keyword) return word;
        return brackets.close_at;
    }

    pub fn parted_at(emitter: *const Emitter, brackets: Brackets, priority: u8) ?u32 {
        assert(brackets.open_at < brackets.close_at);
        assert(priority > 0);

        var depth: u32 = 0;
        var previous: ?Kind = null;
        var splits: Splits = .new();
        var scan = brackets.open_at + 1;

        while (scan < brackets.close_at) : (scan += 1) {
            const kind = emitter.raw[scan];
            if (is_layout(kind)) continue;

            if (depth == 0) {
                if (concat.string_parted(emitter, scan, splits.step(kind, previous)) == priority) {
                    assert(scan <= emitter.tokens.len);

                    return scan;
                }
            }

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;

            previous = kind;
        }

        return null;
    }

    fn primaried(emitter: *const Emitter, bounds: Brackets) bool {
        assert(bounds.open_at < bounds.close_at);
        assert(bounds.close_at <= emitter.tokens.len);

        var depth: u32 = 0;
        var format: u32 = 0;
        var held = false;
        var scan = bounds.open_at + 1;

        while (scan < bounds.close_at) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (kind == .f_string_start) format += 1;

            if (format > 0) {
                format -= @intFromBool(kind == .f_string_end);

                continue;
            }

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;

            const operand = depth == 0 and !is_layout(kind);
            if (!operand) continue;

            const prefixed = !held and prefixes(kind);
            if (prefixed) continue;

            const trailed = kind == .comment and suffix.trailer(emitter, scan);
            if (trailed) continue;

            const primary = kind == .dot or ends_operand(kind);
            if (!primary) return false;

            held = true;
        }

        return true;
    }

    pub fn filled(emitter: *const Emitter, bounds: struct { ceiling: u32, position: u32 }) bool {
        assert(bounds.position < emitter.tokens.len);
        assert(bounds.ceiling <= emitter.tokens.len);

        const inner = emitter.next_token(.{
            .end = bounds.ceiling,
            .start = bounds.position,
        }) orelse return false;

        return !is_close(emitter.raw[inner]);
    }

    pub fn primary_bracket(emitter: *const Emitter, brackets: Brackets) ?u32 {
        assert(brackets.open_at < brackets.close_at);
        assert(brackets.close_at <= emitter.tokens.len);

        var format: u32 = 0;
        var scan = brackets.open_at + 1;

        while (scan < brackets.close_at) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (kind == .f_string_start) format += 1;

            if (format > 0) {
                format -= @intFromBool(kind == .f_string_end);

                continue;
            }

            if (is_open(kind)) {
                if (emitter.filled(.{ .ceiling = brackets.close_at, .position = scan })) {
                    assert(scan <= emitter.tokens.len);

                    return scan;
                }

                scan = emitter.next_token(.{
                    .end = brackets.close_at,
                    .start = scan,
                }) orelse return null;
            }
        }

        return null;
    }

    pub fn next_token(emitter: *const Emitter, range: Range) ?u32 {
        assert(range.start < emitter.tokens.len);
        assert(range.end <= emitter.tokens.len);

        var scan = range.start + 1;

        while (scan < range.end) : (scan += 1) {
            const significant = !is_layout(emitter.raw[scan]) and emitter.tokens[scan].length > 0;

            if (significant) {
                assert(scan <= emitter.tokens.len);

                return scan;
            }
        }

        return null;
    }

    pub fn omits_tail(emitter: *const Emitter, scoped: Scoped) bool {
        assert(scoped.start < scoped.end);
        assert(scoped.end <= emitter.tokens.len);
        if (scoped.dropped) |held| assert(held < emitter.tokens.len);

        const last = emitter.prior_token(.{
            .end = scoped.end,
            .start = scoped.start,
        }) orelse return false;

        const kind = emitter.raw[last];

        if (!is_close(kind)) {
            const unary = emitter.powered_last(.{ .first = scoped.start, .last = last }) orelse {
                return false;
            };

            const negated = emitter.raw[unary] == .not_keyword;
            const extra: u32 = if (negated) paren_open.len else paren_head.len;

            return emitter.omits_width(&.{
                .dropped = scoped.dropped,
                .extra = extra,
                .open_at = scoped.start,
                .opening = unary,
            });
        }

        const opening = emitter.opened_at(last) orelse return false;
        if (power.significant_after(emitter, opening) == last) return false;

        const called = if (emitter.prior_token(.{ .end = opening, .start = scoped.start })) |held|
            ends_operand(emitter.raw[held])
        else
            false;

        if (kind == .bracket_close) {
            if (called) return false;
        }

        if (kind == .paren_close) {
            if (!called) {
                if (power.subscript_parenthesized(emitter, .{
                    .close_at = last,
                    .open_at = opening,
                })) return false;
            }
        }

        if (!expansion.holds(emitter, opening)) return false;

        return emitter.omits_width(&.{
            .dropped = scoped.dropped,
            .open_at = scoped.start,
            .opening = opening,
        });
    }

    pub fn omits_width(emitter: *const Emitter, scope: *const WidthScope) bool {
        return onset.omits_width(emitter, scope);
    }

    pub fn spanned_from(emitter: *const Emitter, bytes: Range) ?u32 {
        assert(bytes.start <= bytes.end);
        assert(bytes.end <= emitter.source.len);

        const at = std.mem.findScalarLast(u8, emitter.source[bytes.start..bytes.end], '\n') orelse {
            return null;
        };

        const from = bytes.start + @as(u32, @intCast(at)) + 1;
        return columns(emitter, .{ .from = from, .to = bytes.end });
    }

    pub fn prior_token_before(emitter: *const Emitter, position: u32) ?u32 {
        assert(position <= emitter.tokens.len);

        var scan = position;

        while (scan > 0) {
            scan -= 1;

            const significant = !is_layout(emitter.raw[scan]) and emitter.tokens[scan].length > 0;
            if (significant) return scan;
        }

        return null;
    }

    pub fn prior_token(emitter: *const Emitter, range: Range) ?u32 {
        assert(range.end <= emitter.tokens.len);
        assert(range.start < std.math.maxInt(u32));

        var scan = range.end;

        while (scan > range.start + 1) {
            scan -= 1;

            const significant = !is_layout(emitter.raw[scan]) and emitter.tokens[scan].length > 0;
            if (significant) return scan;
        }

        return null;
    }

    pub fn opened_at(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.tokens.len);
        assert(is_close(emitter.raw[position]));

        var depth: u32 = 0;
        var scan = position + 1;

        while (scan > 0) {
            scan -= 1;

            const kind = emitter.raw[scan];

            if (is_close(kind)) depth += 1;

            if (is_open(kind)) {
                depth -= 1;

                if (depth == 0) {
                    assert(scan <= emitter.tokens.len);

                    return scan;
                }
            }
        }

        return null;
    }

    pub fn tails_line(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position + 1;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            if (ends_line(kind)) return true;

            const trailing = is_layout(kind) or is_close(kind);
            if (!trailing) return false;
        }

        return true;
    }

    pub fn next_kind(emitter: *const Emitter, position: u32) ?Kind {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var scan = position + 1;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            const indentation = kind == .dedent or kind == .indent;
            const significant = !indentation and emitter.tokens[scan].length > 0;
            if (significant) return kind;
        }

        return null;
    }

    fn run(emitter: *Emitter) error{Overflow}!void {
        assert(emitter.tokens.len == emitter.raw.len);
        assert(emitter.depth == 0);

        var wrote = false;

        for (0..emitter.tokens.len) |index| {
            const position: u32 = @intCast(index);

            try emitter.run_token(position, &wrote);
            try concat.bounds(emitter, position);
            try emitter.closes_powers(position);
        }

        try emitter.unjoin();

        const count: u32 = @intCast(emitter.tokens.len);

        if (emitter.wrap == count) try emitter.unwrap();

        try emitter.run_close(wrote);
    }

    fn run_token(emitter: *Emitter, position: u32, wrote: *bool) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.elisions <= bracket_depth_max);

        const kind = emitter.raw[position];

        if (position < emitter.until) return;

        if (emitter.skip == position) {
            emitter.skip = null;

            return;
        }

        if (emitter.elides(position, kind)) return emitter.run_elided(position);

        if (emitter.concat_at) |at| {
            if (position > at) try emitter.unjoin();
        }

        if (emitter.pending_word == null) emitter.enjoin(position);

        if (emitter.inline_ending) {
            if (!branch.keeps(emitter, position)) try emitter.outlines();
        }

        if (try emitter.wide(position, kind)) {
            wrote.* = true;

            return;
        }

        if (kind == .comment) {
            if (emitter.skip == null) {
                if (emitter.hoist(position)) {
                    const hoisted = emitter.skip.?;

                    try emitter.indented(.{
                        .column = emitter.column_after(hoisted),
                        .position = hoisted,
                    });
                }
            }

            if (!emitter.inline_ending) try emitter.lower(position);
        }

        return emitter.step(position, kind, wrote);
    }

    fn run_elided(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.elisions <= bracket_depth_max);

        if (emitter.wrap != position) return item.resumes(emitter, position);

        assert(emitter.raw[position] == .paren_close);
        if (emitter.concat_at) |at| assert(at < position);

        try emitter.unjoin();

        return emitter.unwrap();
    }

    fn run_close(emitter: *Emitter, wrote: bool) error{Overflow}!void {
        assert(emitter.depth <= bracket_depth_max);
        assert(emitter.indent <= bracket_depth_max);

        emitter.suffixes.broken = null;
        emitter.suffixes.deferred = false;

        for (0..bracket_depth_max) |_| {
            if (emitter.depth == 0) break;

            emitter.depth -= 1;

            try emitter.document.push(.group_close);
            try emitter.document.push(.dedent);
            try emitter.document.push(.group_close);
        }

        for (0..bracket_depth_max) |_| {
            if (emitter.indent == 0) break;

            emitter.indent -= 1;

            try emitter.document.push(.dedent);
        }

        assert(emitter.depth == 0);
        assert(emitter.indent == 0);

        if (trailing_empty_file(emitter)) |newlines| {
            for (0..newlines) |_| try emitter.document.push(.hard_line);

            return;
        }

        if (wrote) try emitter.document.push(.hard_line);
    }

    fn separates_slices(emitter: *Emitter, position: u32) void {
        assert(emitter.depth > 0);
        assert(emitter.raw[position] == .comma);

        const complex = slice.element_complex(emitter, position + 1);

        emitter.frames[emitter.depth - 1].complex = complex;
        emitter.marks.separated[emitter.depth - 1] = position;
        emitter.suffixes.held = false;
    }

    fn separator(emitter: *Emitter, position: u32, splits: bool) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .comma);

        if (slice.ends_bound(emitter, position)) try emitter.document.push(.boundary);

        const held = emitter.frame();
        const outer = emitter.depth == 0 and emitter.wrap != null and splits;
        const subscripted = emitter.depth > 0 and held.kind == .bracket_open and held.call;
        const separating = subscripted and !emitter.marks.lambdas.at(emitter.depth);
        if (held.magic) assert(held.magic_source);

        if (separating) emitter.separates_slices(position);

        if (outer) {
            const ends = emitter.wrap_ends(position);

            try emitter.text(position, false);
            try emitter.ends_element(0);

            if (ends) return;

            try emitter.document.push(.line);

            return emitter.starts_element(position, .comma, held.priority);
        }

        const flat = emitter.depth == 0 or !splits;

        if (flat) {
            try emitter.text(position, false);

            if (emitter.parameter_breaks(position)) emitter.pending_break = true;

            return emitter.wrapped(position, .comma);
        }

        const top = emitter.depth - 1;

        emitter.frames[top].annotated = false;
        emitter.frames[top].commas = true;

        if (emitter.trails(position)) {
            const dropped = held.magic_source and !emitter.commented(position);
            if (dropped) return;

            emitter.frames[top].trailed = true;

            return emitter.text(position, false);
        }

        const cap = held.priority;

        if (emitter.commented(position)) {
            try emitter.text(position, false);
            try suffix.ends(emitter, .{ .kept = 0, .position = position });

            return emitter.starts_element(position, .comma, cap);
        }

        const line_element: Element = if (held.magic) .hard_line else .line;

        try emitter.text(position, false);
        try suffix.ends(emitter, .{ .kept = 0, .position = position });
        try emitter.document.push(line_element);
        try emitter.starts_element(position, .comma, cap);
    }

    fn parameter_breaks(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .comma);

        if (!emitter.marks.lambdas.expanded_at(emitter.depth)) return false;
        if (emitter.rider(position) != null) return false;

        const next = power.significant_after(emitter, position) orelse return false;
        return emitter.raw[next] != .colon;
    }

    fn spaced(emitter: *const Emitter, current: Kind) bool {
        assert(current.is_token());
        assert(emitter.depth <= bracket_depth_max);

        const previous = emitter.previous orelse return false;

        if (emitter.suppress_space) return false;
        if (is_open(previous)) return false;

        if (current == .dot) {
            if (previous == .number_integer) return true;
            return !ends_operand(previous) and previous != .dot;
        }

        if (previous == .dot) return current == .import_keyword;

        if (previous == .ellipsis) {
            if (emitter.line_first == .from_keyword) return current == .import_keyword;
        }

        if (current == .colon) {
            const held = emitter.frame();
            const sliced = held.complex and held.kind == .bracket_open and held.call;

            if (emitter.marks.lambdas.at(emitter.depth)) return false;
            return sliced and previous != .colon and !is_open(previous);
        }

        if (current == .comma) return false;
        if (current == .semicolon) return false;
        if (is_close(current)) return false;

        if (current == .star) {
            if (previous == .except_keyword) return false;
        }

        const opening = current == .bracket_open or current == .paren_open;

        if (opening) {
            const headed = emitter.soft_keyword() and
                onset.soft_header(emitter, emitter.at_previous.?);

            return headed or !ends_operand(previous);
        }

        return emitter.spaced_framed(&.{ .current = current, .previous = previous });
    }

    fn spaced_framed(
        emitter: *const Emitter,
        pair: *const struct { current: Kind, previous: Kind },
    ) bool {
        assert(!is_open(pair.previous));
        assert(!is_close(pair.current));

        const held = emitter.frame();

        const sliced = pair.previous == .colon and held.kind == .bracket_open and held.call and
            !emitter.lambda_colon_previous();

        if (sliced) return held.complex and pair.current != .colon;

        const defaulted = pair.previous == .equal or pair.current == .equal;

        if (defaulted) {
            if (emitter.unspaced_default()) return false;
        }

        if (pair.current == .star_star) {
            if (ends_operand(pair.previous)) return !emitter.hugged;
        }

        return true;
    }

    pub fn closed_at(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.tokens.len);
        assert(is_open(emitter.raw[position]));

        const count: u32 = @intCast(emitter.tokens.len);
        var depth: u32 = 0;
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (is_open(kind)) depth += 1;

            if (is_close(kind)) {
                depth -= 1;

                if (depth == 0) return scan;
            }
        }

        return null;
    }

    pub fn text(emitter: *Emitter, position: u32, space: bool) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.parentheses.open != emitter.parentheses.close);

        const headed = emitter.starting and emitter.depth == 0 and emitter.elisions == 0;
        const previous = if (headed) null else emitter.previous;
        const opens = power.powered_after(emitter, position, previous) orelse
            suffix.awaited(emitter, position);
        const held = suffix.held(emitter, position);

        try emitter.texted(position, space);

        if (is_unary(emitter.raw[position])) try suffix.floats(emitter, position);

        if (held) |comment_at| {
            try concat.hold_unjoined(emitter, .{ .comment = comment_at, .position = position });
        }

        const end = opens orelse return;
        const riding = if (held == null) emitter.rider(position) else null;

        try emitter.opens_power(.{ .end = end, .position = position, .riding = riding });
    }

    pub fn opens_power(emitter: *Emitter, opening: PowerOpen) error{Overflow}!void {
        assert(opening.position < opening.end);
        assert(opening.end < emitter.tokens.len);
        if (opening.riding) |comment_at| assert(emitter.raw[comment_at] == .comment);

        const kind = emitter.raw[opening.position];
        const literal = if (signed(kind)) emitter.parentheses.head else emitter.parentheses.open;

        try emitter.opens_ridden(&.{
            .end = opening.end,
            .literal = literal,
            .position = opening.position,
            .riding = opening.riding,
        });

        emitter.previous = .paren_open;
    }

    fn opens_ridden(emitter: *Emitter, ridden: *const RiddenOpen) error{Overflow}!void {
        assert(ridden.position < ridden.end);
        assert(ridden.end < emitter.tokens.len);
        if (ridden.riding) |comment_at| assert(emitter.raw[comment_at] == .comment);
        if (ridden.riding) |comment_at| assert(comment_at < ridden.end);

        if (emitter.depth == bracket_depth_max) return error.Overflow;
        assert(ridden.literal <= literal_count_max);

        const from = if (ridden.riding) |comment_at| comment_at + 1 else ridden.position + 1;
        const head = emitter.document.literal_span(ridden.literal);
        const splitting = ridden.riding == null and assignment.splits(emitter, ridden.end);
        var held: Frame = .new();

        held.kind = .paren_open;

        try emitter.powers.push(ridden.end);

        emitter.marks.powered[emitter.powers.count - 1] = from;
        emitter.marks.string_parted = null;
        emitter.frames[emitter.depth] = held;
        emitter.depth += 1;
        emitter.suppress_space = true;

        const priority = emitter.priority_between(.{
            .end = ridden.end + 1,
            .start = ridden.position + 1,
        });

        held.priority = priority;

        const kind = emitter.raw[ridden.position];
        const yielded = kind == .yield_keyword or kind == .from_keyword;

        held.sole = yielded and priority == priority_comma and
            suffix.listed(emitter, .{ .first = from, .last = ridden.end });
        emitter.frames[emitter.depth - 1] = held;

        try emitter.document.push(.group_open);
        try emitter.document.push(.{ .text = .{ .source = .literal, .span = head } });

        if (ridden.riding) |comment_at| try emitter.rides(comment_at);

        const forced = ridden.forced or ridden.riding != null or splitting;
        const separating: Element = if (forced) .hard_line else .soft_line;

        try emitter.document.push(.indent);
        try emitter.document.push(separating);

        if (!held.sole) try emitter.document.push(.group_open);

        try emitter.starts_element_from(from, .paren_open, held.priority);
    }

    fn opens_conditional(emitter: *Emitter, conditional: ConditionalOpen) error{Overflow}!void {
        assert(conditional.position < conditional.last);
        assert(conditional.last < conditional.stop);
        assert(conditional.stop <= emitter.tokens.len);

        if (emitter.depth == bracket_depth_max) return error.Overflow;

        const from = conditional.position + 1;
        const head = emitter.document.literal_span(emitter.parentheses.open);
        const priority = emitter.priority_between(.{ .end = conditional.stop, .start = from });
        const expands = conditional.sliced and emitter.depth > 0;
        var held: Frame = .new();

        held.kind = .paren_open;
        held.priority = priority;

        try emitter.powers.push_conditional(conditional.last, expands);

        emitter.marks.powered[emitter.powers.count - 1] = from;

        emitter.frames[emitter.depth] = held;
        emitter.depth += 1;
        emitter.suppress_space = false;

        try emitter.document.push(.group_open);
        try emitter.document.push(.{ .if_broken = head });
        try emitter.document.push(.indent);
        try emitter.document.push(.soft_line);
        try emitter.document.push(.group_open);
        try emitter.starts_element_from(from, emitter.raw[conditional.position], held.priority);
    }

    fn opens_virtual(emitter: *Emitter, virtual: VirtualOpen) error{Overflow}!void {
        assert(virtual.position < virtual.end);
        assert(virtual.end < emitter.tokens.len);
        assert(virtual.literal <= literal_count_max);

        return emitter.opens_ridden(&.{
            .end = virtual.end,
            .forced = virtual.forced,
            .literal = virtual.literal,
            .position = virtual.position,
            .riding = null,
        });
    }

    fn closes_powers(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.powers.count <= bracket_depth_max);

        if (!emitter.powers.ends_at(position)) return;

        if (emitter.concat_at == position) try emitter.unjoin();

        for (0..bracket_depth_max) |_| {
            if (!emitter.powers.ends_at(position)) break;

            const conditional = emitter.powers.top_conditional();
            const sliced = emitter.powers.top_sliced();
            const closed = emitter.powers.closes(position);

            assert(closed);

            const enclosed = emitter.wrap != null and emitter.wrap_depth >= emitter.depth;

            if (enclosed) try emitter.unwrap();

            const tail = emitter.document.literal_span(emitter.parentheses.close);

            assert(emitter.depth > 0);
            assert(emitter.frame().kind == .paren_open);

            try emitter.ends_element(0);

            const held = emitter.frame();
            const expands = suffix.owed(emitter, position) or sliced;
            const trailing = emitter.document.literal_span(emitter.literals.comma);
            const commas = !conditional and held.commas and !held.trailed;

            emitter.depth -= 1;

            if (!conditional) emitter.previous = .paren_close;
            if (commas) try emitter.document.push(.{ .if_broken = trailing });
            if (!held.sole) try emitter.document.push(.group_close);
            if (expands) try emitter.document.push(.broken);

            const close_element: Element = if (conditional)
                .{ .if_broken = tail }
            else
                .{ .text = .{ .source = .literal, .span = tail } };

            try emitter.document.push(.dedent);
            try emitter.document.push(.soft_line);
            try emitter.document.push(close_element);
            try emitter.document.push(.group_close);
        }
    }

    pub fn texted(emitter: *Emitter, position: u32, space: bool) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const kind = emitter.raw[position];
        const span = emitter.tokens[position].span();

        emitter.at_previous = position;

        if (space) try emitter.document.push(.space);

        if (onset.names_walrus(emitter, position)) {
            emitter.walrus = true;

            try emitter.document.push(.group_open);
        }

        if (try emitter.opens_join(position)) return;

        emitter.suppress_space = emitter.suppresses(kind);

        if (kind != .comment) emitter.previous = kind;

        emitter.mark(position, kind);

        if (span.length == 0) return;
        return emitter.texted_span(position, kind, span);
    }

    fn texted_span(emitter: *Emitter, position: u32, kind: Kind, span: Span) error{Overflow}!void {
        assert(span.length > 0);
        assert(span.end() <= emitter.source.len);
        assert(position < emitter.tokens.len);
        assert(kind.is_token());

        if (kind == .comment) {
            if (suffix.pending(emitter, position)) return suffix.push(emitter, position);
            return emitter.texted_comment(span);
        }

        const alone: Run = .{ .first = position, .last = position };
        const documenting = kind == .string_plain and docstrings.documents(emitter, alone);

        if (documenting) {
            docstrings.documented(emitter, docstrings.extent(emitter, alone));

            return docstrings.emit(emitter, span);
        }

        if (kind == .string_plain) {
            if (docstrings.extent_parted(emitter, position)) |extent| {
                docstrings.documented(emitter, extent);
            }
        }

        const stringed = kind == .string_bytes or kind == .string_plain;

        if (stringed) {
            if (!emitter.marks.wide_return) {
                const lined = std.mem.findAny(u8, span.text(emitter.source), "\n\r") != null;

                if (lined) {
                    try emitter.document.push(.pragma);
                    try emitter.document.push(.void);
                }
            }

            if (emitter.relit(span)) |held| {
                return emitter.document.push(.{ .text = .{ .source = .arena, .span = held } });
            }
        }

        if (is_number(kind)) {
            if (emitter.renumber(span)) |held| {
                return emitter.document.push(.{ .text = .{ .source = .arena, .span = held } });
            }
        }

        if (std.mem.findScalar(u8, span.text(emitter.source), '\n') != null) {
            return emitter.document.push(.{ .verbatim = span });
        }

        return emitter.document.push(.{ .text = .{ .source = .document, .span = span } });
    }

    fn texted_comment(emitter: *Emitter, span: Span) error{Overflow}!void {
        assert(span.length > 0);
        assert(span.end() <= emitter.source.len);

        const noted = Comment.of(span.text(emitter.source));

        if (noted.headed) {
            const offset = emitter.arena.count();

            try pushed_parts(emitter.arena, &.{ comment_head, noted.kept });

            const held: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };

            return emitter.document.push(.{ .text = .{ .source = .arena, .span = held } });
        }

        const held: Span = .{ .offset = span.offset, .length = @intCast(noted.kept.len) };

        return emitter.document.push(.{ .text = .{ .source = .document, .span = held } });
    }

    pub fn wraps(emitter: *const Emitter, position: u32, lambdaed: bool) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.depth <= bracket_depth_max);

        return switch (emitter.wraps_prepared(position, lambdaed)) {
            .clause => |clause| emitter.wraps_clause(clause),
            .decided => |held| held,
        };
    }

    pub fn wraps_cause(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .from_keyword);

        return switch (emitter.wraps_prepared(position, false)) {
            .clause => |clause| emitter.wraps_clause_tail(clause),
            .decided => |held| held,
        };
    }

    fn wraps_prepared(emitter: *const Emitter, position: u32, lambdaed: bool) WrapDecision {
        assert(position < emitter.tokens.len);
        assert(emitter.depth <= bracket_depth_max);

        if (!lambdaed) {
            if (emitter.depth > 0) return .{ .decided = false };
            if (emitter.marks.lambdas.active()) return .{ .decided = false };
        }

        const end = emitter.wrap_end(position);

        if (emitter.depth == 0) {
            if (assignment.wraps_value(emitter, position)) |wrapped_value| {
                return .{ .decided = wrapped_value };
            }
        }

        if (lambdaed) {
            if (!emitter.wraps_lambda(end)) return .{ .decided = false };

            if (onset.comments_body(emitter, .{ .end = end, .start = position })) {
                return .{ .decided = true };
            }
        }

        if (slice.lambda_suffixed(
            emitter,
            .{ .bound = end, .open_at = position, .opener_at = position },
        )) return .{ .decided = true };

        const range: Range = .{ .end = end, .start = position };

        const contents = emitter.wraps_contents(range, lambdaed) orelse {
            return .{ .decided = false };
        };

        if (!contents.held) return .{ .decided = false };

        const holding = lambdaed or !contents.commented or
            expansion.bracketed(emitter, .{ .end = end, .start = position + 1 }) or
            emitter.wrap_holds(.{ .close_at = end, .open_at = position });

        if (!holding) return .{ .decided = false };

        const brackets: Brackets = .{ .close_at = end, .open_at = position };
        const operated = end < emitter.tokens.len and emitter.raw[end] == .comment and
            emitter.omits_split(brackets).found > priority_dot;

        const bound = emitter.wrap_bound(range);
        const ridden = operated or emitter.depth > 0 or emitter.wrap_rides(end);
        if (!ridden) return .{ .decided = false };

        if (lambdaed) {
            return .{ .decided = !emitter.omits_body(.{ .end = bound, .start = position }) };
        }

        const suffix_span: slice.SuffixSpan = .{
            .bound = bound,
            .open_at = position,
            .opener_at = position,
        };

        if (slice.suffix_parenthesizes(emitter, suffix_span)) return .{ .decided = true };
        if (slice.suffix_omits(emitter, suffix_span)) return .{ .decided = false };
        return .{ .clause = .{ .bound = bound, .end = end, .position = position } };
    }

    fn wraps_clause(emitter: *const Emitter, clause: WrapClause) bool {
        assert(clause.position < clause.bound);
        assert(clause.bound <= clause.end);
        assert(clause.end <= emitter.tokens.len);

        const bound_range: Range = .{ .end = clause.bound, .start = clause.position };

        if (emitter.raw[clause.position] == .arrow) return onset.returns_wrap(emitter, bound_range);

        if (emitter.raw[clause.position] == .return_keyword) {
            if (emitter.next_token(bound_range)) |first| {
                if (onset.inlined_atom_parens(emitter, first)) |atom| {
                    return elided.line_columns(emitter, atom.end_close) > emitter.line_width;
                }
            }
        }

        if (emitter.raw[clause.position] == .raise_keyword) {
            if (clause.end < emitter.tokens.len) {
                if (emitter.raw[clause.end] == .from_keyword) {
                    const raise_range: Range = .{ .end = clause.end, .start = clause.position };
                    if (!onset.raise_wraps(emitter, raise_range)) return false;
                }
            }
        }

        if (emitter.raw[clause.position] == .in_keyword) {
            const listed_in = emitter.listed_line(.{
                .from = clause.position + 1,
                .stop = clause.bound,
            });

            const flat_single = !listed_in and
                !emitter.multiline(.{ .ceiling = clause.bound, .open_at = clause.position });

            if (flat_single) return onset.iterable_wraps(emitter, clause.position);
        }

        if (emitter.message_parens(bound_range)) |first| {
            const close_at = emitter.closed_at(first).?;
            if (emitter.binds(first)) return false;
            return !emitter.omits(.{ .dropped = first, .end = close_at, .start = first });
        }

        if (emitter.raw[clause.position] == .with_keyword) {
            if (emitter.listed_line(.{ .from = clause.position + 1, .stop = clause.bound })) {
                return emitter.python_version.at_least(.py39);
            }

            const scoped: Scoped = .{ .end = clause.bound, .start = clause.position };
            if (onset.with_target(emitter, scoped)) |omitted| return !omitted;
        }

        return emitter.wraps_clause_tail(clause);
    }

    fn wraps_clause_tail(emitter: *const Emitter, clause: WrapClause) bool {
        assert(clause.position < clause.bound);
        assert(clause.bound <= clause.end);
        assert(clause.end <= emitter.tokens.len);

        const await_wrap: onset.AwaitWrap = .{
            .bound = clause.bound,
            .end = clause.end,
            .position = clause.position,
        };

        if (onset.await_wraps(emitter, await_wrap)) return true;
        return !emitter.omits(.{ .end = clause.bound, .start = clause.position });
    }

    pub fn multiline(emitter: *const Emitter, bounds: struct { ceiling: u32, open_at: u32 }) bool {
        assert(bounds.open_at < bounds.ceiling);
        assert(bounds.ceiling <= emitter.tokens.len);

        if (onset.multiline_head(emitter, .{
            .end = bounds.ceiling,
            .start = bounds.open_at + 1,
        })) return true;

        const split = emitter.omits_split(.{
            .close_at = bounds.ceiling,
            .open_at = bounds.open_at,
        });

        if (split.found > priority_dot) return true;
        return split.found == priority_dot and split.count > 1;
    }

    pub fn omits_body(emitter: *const Emitter, scoped: Scoped) bool {
        assert(scoped.start < scoped.end);
        assert(scoped.end <= emitter.tokens.len);
        if (scoped.dropped) |held| assert(held == scoped.start);
        assert(emitter.body_opener(scoped.start));

        const brackets: Brackets = .{ .close_at = scoped.end, .open_at = scoped.start };
        const split = emitter.omits_split(brackets);
        const dotted = split.found == 0 or split.found == priority_dot;
        if (!dotted) return false;

        const first = emitter.next_token(.{
            .end = scoped.end,
            .start = scoped.start,
        }) orelse return false;

        if (emitter.raw[first] == .await_keyword) return false;
        if (emitter.raw[first] == .lambda_keyword) return false;
        if (is_unary(emitter.raw[first])) return false;
        if (emitter.omits_whole(.{ .close_at = scoped.end, .open_at = scoped.start })) return true;
        if (split.count > 1) return false;

        const last = emitter.prior_token(.{
            .end = scoped.end,
            .start = scoped.start,
        }) orelse return false;

        if (!is_close(emitter.raw[last])) return false;

        if (!emitter.splittable(.{ .ceiling = scoped.end, .open_at = scoped.start })) {
            return lambda.rides(emitter, scoped);
        }

        if (onset.lambda_hugged_over(emitter, scoped)) return false;
        if (spanned.omits(emitter, brackets, split.found)) return true;
        return lambda.body_opens(emitter, scoped);
    }

    fn body_opener(emitter: *const Emitter, open_at: u32) bool {
        assert(open_at < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const kind = emitter.raw[open_at];
        if (kind == .colon) return true;
        if (kind != .paren_open) return false;

        const floor = emitter.line_first_at orelse return true;
        var scan = open_at;

        for (0..bracket_depth_max) |_| {
            if (emitter.raw[scan] != .paren_open) break;

            scan = emitter.prior_token(.{ .end = scan, .start = floor }) orelse return true;
        }

        const opener = emitter.raw[scan];
        return opener != .equal and !is_augmented(opener) and opener != .in_keyword;
    }

    fn splittable(emitter: *const Emitter, bounds: struct { ceiling: u32, open_at: u32 }) bool {
        assert(bounds.open_at < bounds.ceiling);
        assert(bounds.ceiling <= emitter.tokens.len);

        var depth: u32 = 0;
        var scan = bounds.open_at + 1;

        while (scan < bounds.ceiling) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (is_close(kind)) depth -|= 1;

            if (is_open(kind)) {
                if (depth == 0) {
                    const held = emitter.next_token(.{
                        .end = bounds.ceiling,
                        .start = scan,
                    }) orelse return false;

                    if (!is_close(emitter.raw[held])) return true;
                } else {
                    if (emitter.next_token(.{
                        .end = bounds.ceiling,
                        .start = scan,
                    }) == null) return false;
                }

                depth += 1;
            }
        }

        return false;
    }

    fn message_parens(emitter: *const Emitter, range: Range) ?u32 {
        assert(range.start < range.end);
        assert(range.end <= emitter.tokens.len);

        if (emitter.raw[range.start] != .comma) return null;
        if (!emitter.messages(range.start)) return null;

        const first = emitter.next_token(range) orelse return null;
        if (emitter.raw[first] != .paren_open) return null;

        const close_at = emitter.closed_at(first) orelse return null;
        const last = emitter.prior_token(range) orelse return null;
        if (last != close_at) return null;

        const inner = elided.undoubled(emitter, first, false);
        const inner_close = emitter.closed_at(inner) orelse return null;
        const body: ElideBody = .{ .brackets = .{ .close_at = inner_close, .open_at = inner } };
        if (!elided.elided_body(emitter, &body)) return null;
        return inner;
    }

    fn wraps_lambda(emitter: *const Emitter, end: u32) bool {
        assert(end <= emitter.tokens.len);
        assert(emitter.depth <= bracket_depth_max);

        if (emitter.depth > 0) return true;
        if (end == emitter.tokens.len) return true;
        if (emitter.raw[end] != .comma) return true;

        const at = emitter.line_first_at orelse return true;
        if (end <= at) return true;

        const width = emitter.indent * emitter.indent_width + emitter.measured(.{
            .first = at,
            .last = end - 1,
        });

        return width > emitter.line_width;
    }

    fn wraps_contents(
        emitter: *const Emitter,
        range: Range,
        lambdaed: bool,
    ) ?WrapsContents {
        assert(range.start < range.end);
        assert(range.end <= emitter.tokens.len);

        const allow_lambda = lambdaed or emitter.raw[range.start] == .arrow or
            emitter.listed_line(.{ .from = range.start + 1, .stop = range.end }) or
            emitter.tupled_line(.{ .from = range.start + 1, .stop = range.end });

        return emitter.contents_from(.{ .end = range.end, .start = range.start + 1 }, allow_lambda);
    }

    pub fn contents_from(
        emitter: *const Emitter,
        range: Range,
        allow_lambda: bool,
    ) ?WrapsContents {
        assert(range.start <= range.end);
        assert(range.end <= emitter.tokens.len);

        var contents: WrapsContents = .{ .held = false, .commented = false };
        var depth: u32 = 0;
        var format: u32 = 0;
        var pending: u32 = 0;
        var scan = range.start;

        while (scan < range.end) : (scan += 1) {
            const kind = emitter.raw[scan];
            if (is_layout(kind)) continue;

            const spanning = kind == .f_string_middle or kind == .string_bytes or
                kind == .string_plain;

            if (!spanning) {
                const bytes = emitter.tokens[scan].text(emitter.source);
                if (std.mem.findScalar(u8, bytes, '\n') != null) return null;
            }

            if (kind == .f_string_start) format += 1;
            if (kind == .f_string_end) format -= 1;

            const inside = format > 0 and kind != .f_string_start;
            if (inside) continue;

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;

            if (depth == 0) {
                const leading = !allow_lambda and kind == .lambda_keyword and !contents.held;
                const assigns = kind == .equal and pending == 0;
                const stops = assigns or kind == .semicolon or leading;
                if (stops) return null;

                if (kind == .lambda_keyword) pending += 1;
                if (kind == .colon) pending -|= 1;
            }

            contents.commented = contents.commented or kind == .comment;
            contents.held = contents.held or kind != .comment;
        }

        return contents;
    }

    fn wrap_bound(emitter: *const Emitter, range: Range) u32 {
        assert(range.start < range.end);
        assert(range.end <= emitter.tokens.len);

        return emitter.bound_from(.{ .end = range.end, .start = range.start + 1 });
    }

    pub fn bound_from(emitter: *const Emitter, range: Range) u32 {
        assert(range.start <= range.end);
        assert(range.end <= emitter.tokens.len);

        var scan = range.end;

        while (scan > range.start) : (scan -= 1) {
            const kind = emitter.raw[scan - 1];
            const trailing = is_layout(kind) or kind == .comment;
            if (!trailing) break;
        }

        assert(scan >= range.start);
        assert(scan <= range.end);

        return scan;
    }

    pub fn wrap_rides(emitter: *const Emitter, end: u32) bool {
        assert(end <= emitter.tokens.len);
        assert(emitter.indent <= bracket_depth_max);

        if (end == emitter.tokens.len) return true;
        if (emitter.raw[end] == .newline) return true;

        const riding = emitter.raw[end] == .comment;
        const comment_at: u32 = if (riding) end else (emitter.rider(end) orelse return true);
        const closing: u32 = if (riding) 1 else 2;
        const flat = emitter.indent * emitter.indent_width;
        const width = flat + closing + Comment.at(emitter, comment_at).columns();

        return width <= emitter.line_width;
    }

    pub fn lambdas(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        var depth: u32 = 0;
        var scan = position;

        while (scan > 0) {
            scan -= 1;

            const kind = emitter.raw[scan];

            if (is_close(kind)) {
                depth += 1;

                continue;
            }

            if (is_open(kind)) {
                if (depth == 0) return false;

                depth -= 1;

                continue;
            }

            if (depth > 0) continue;
            if (kind == .lambda_keyword) return true;

            const stops = is_layout(kind) or kind == .colon or kind == .semicolon;
            if (stops) return false;
        }

        return false;
    }

    pub fn wrap_end(emitter: *const Emitter, position: u32) u32 {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const kind = emitter.raw[position];

        if (kind == .await_keyword) {
            if (power.primary_end(emitter, position)) |last| {
                assert(last < emitter.tokens.len);

                return last + 1;
            }
        }

        const lambdaed = kind == .colon and emitter.lambdas(position);
        const keyword: Kind = if (onset.delegates(emitter, position)) .yield_keyword else kind;
        const head: Kind = if (lambdaed) .lambda_keyword else keyword;
        const returned = emitter.wrap_end_from(.{ .from = position + 1, .head = head });

        assert(returned < std.math.maxInt(u32));

        if (kind == .with_keyword) {
            if (!emitter.python_version.at_least(.py39)) {
                if (!emitter.listed_line(.{ .from = position + 1, .stop = returned })) {
                    if (item.target_as(emitter, .{ .end = returned, .start = position + 1 })) |at| {
                        return at;
                    }
                }
            }
        }

        return returned;
    }

    pub fn wrap_end_from(emitter: *const Emitter, start: WrapStart) u32 {
        assert(start.from <= emitter.tokens.len);
        if (start.head) |known| assert(known.is_token());

        const count: u32 = @intCast(emitter.tokens.len);
        var depth: u32 = 0;
        var ellipsis = false;
        var pending: u32 = 0;
        var scan = start.from;
        var words: u32 = 0;

        while (scan < count) {
            const kind = emitter.raw[scan];
            if (ends_line(kind)) return scan;

            if (depth == 0) {
                if (is_close(kind)) return scan;
            }

            const headed = depth == 0 and pending > 0;
            const topmost = depth == 0 and !headed;

            if (headed) {
                if (kind == .colon) pending -= 1;
                if (kind == .lambda_keyword) pending += 1;
            }

            if (topmost) {
                const forward = kind == .async_keyword and emitter.next_kind(scan) == .for_keyword;
                const clause = kind == .for_keyword or forward;
                const counted = words + @intFromBool(ellipsis);

                if (wrap_end_stops(start.head, kind, clause, counted)) {
                    if (!onset.comment_inside(emitter, scan, start.head)) return scan;
                }

                if (kind == .lambda_keyword) pending += 1;
            }

            if (emitter.wrap_end_skip(.{ .depth = depth, .scan = scan, .words = words })) |next| {
                words += 1;
                scan = next;

                continue;
            }

            const counted = !is_layout(kind) and kind != .comment;

            if (counted) {
                ellipsis = words == 0 and kind == .ellipsis;
                words += 1;
            }

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;

            scan += 1;
        }

        assert(scan == count);

        return count;
    }

    fn wrap_end_skip(
        emitter: *const Emitter,
        bounds: struct { depth: u32, scan: u32, words: u32 },
    ) ?u32 {
        assert(bounds.scan < emitter.tokens.len);
        assert(emitter.raw.len == emitter.tokens.len);

        const kind = emitter.raw[bounds.scan];
        const paren_first = bounds.words == 0 and bounds.depth == 0 and kind == .paren_open;

        if (paren_first) {
            if (onset.inlined_atom_parens(emitter, bounds.scan)) |atom| {
                const next = atom.end_close + 1;

                assert(next > bounds.scan);

                return next;
            }
        }

        if (kind == .f_string_start) {
            const next = emitter.format_end(bounds.scan) + 1;

            assert(next > bounds.scan);

            return next;
        }

        return null;
    }

    pub fn wrap_line(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.wrap == null);

        const end = emitter.wrap_end(position);
        const bound = emitter.wrap_bound(.{ .end = end, .start = position });
        const parens = emitter.message_parens(.{ .end = bound, .start = position });
        const from = if (parens) |first| first + 1 else position + 1;

        const sole = emitter.listed_line(.{ .from = from, .stop = end }) or
            emitter.line_first == .from_keyword;

        const tuple = emitter.tupled_line(.{ .from = from, .stop = end });

        return emitter.wrapping(&.{
            .end = end,
            .from = from,
            .previous = emitter.raw[position],
            .sole = sole,
            .tuple = tuple,
        });
    }

    pub fn wrapping(emitter: *Emitter, options: *const WrapOptions) error{Overflow}!void {
        assert(options.from <= options.end);
        assert(options.end <= emitter.tokens.len);
        if (options.previous) |held| assert(held.is_token());

        const bare = options.heads or options.previous == .at;
        const literal = if (bare) emitter.parentheses.head else emitter.parentheses.open;
        const open_span = emitter.document.literal_span(literal);
        const headed = options.heads and !options.tuple;

        if (options.flat) emitter.flattens(options.end);

        emitter.marks.wrapped = options.from;
        emitter.wrap = options.end;
        emitter.wrap_depth = emitter.depth;
        emitter.wrap_headed = headed;
        emitter.wrap_sole = options.sole;
        emitter.wrap_tuple = options.tuple;

        const priority = emitter.priority_between(.{ .end = options.end, .start = options.from });

        emitter.wrapper = .new();
        emitter.wrapper.priority = priority;

        if (emitter.depth > 0) emitter.isolates(priority);

        const literal_element: Element = .{ .text = .{ .source = .literal, .span = open_span } };

        const head_element: Element = if (options.tuple)
            literal_element
        else
            .{ .if_broken = open_span };

        const hard = options.splits or (options.tuple and options.sole);
        const edge: Element = if (hard) .hard_line else .soft_line;

        emitter.suppress_space = emitter.suppress_space or options.tuple;

        try emitter.document.push(.group_open);
        try emitter.document.push(head_element);
        try emitter.document.push(if (headed) .indent_broken else .indent);
        try emitter.document.push(edge);

        if (!options.sole) try emitter.document.push(.group_open);

        try emitter.starts_element_from(options.from, options.previous, priority);

        if (statement.planned(emitter, options.from)) {
            if (!concat.chain_joins(emitter, options.from)) try emitter.unjoin();
        }
    }

    fn isolates(emitter: *Emitter, priority: u8) void {
        assert(emitter.depth > 0);
        assert(emitter.wrap != null);

        const top = emitter.depth - 1;
        var held = emitter.frames[top];

        emitter.wrap_outer = held;
        held.commas = false;
        held.group_count = 0;
        held.level_count = 0;
        held.levels = @splat(0);
        held.priority = priority;
        held.splits = .new();
        held.trailed = false;
        emitter.frames[top] = held;

        assert(emitter.frame().level_count == 0);
    }

    fn rejoins(emitter: *Emitter) void {
        assert(emitter.wrap_depth > 0);
        assert(emitter.depth == emitter.wrap_depth);

        const top = emitter.wrap_depth - 1;
        const outer = emitter.wrap_outer;
        var held = emitter.frames[top];

        assert(held.level_count == 0);

        held.commas = outer.commas;
        held.group_count = outer.group_count;
        held.level_count = outer.level_count;
        held.levels = outer.levels;
        held.priority = outer.priority;
        held.splits = outer.splits;
        held.trailed = outer.trailed;
        emitter.frames[top] = held;
        emitter.wrap_outer = .new();
    }

    fn wrap_ends(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.wrap != null);

        const count: u32 = @intCast(emitter.tokens.len);
        const stop = @min(count, emitter.wrap.?);
        var scan = position + 1;

        while (scan < stop) : (scan += 1) {
            const kind = emitter.raw[scan];
            const trailing = is_layout(kind) or kind == .comment;
            if (!trailing) return false;
        }

        return true;
    }

    pub fn tupled_line(emitter: *const Emitter, bounds: struct { from: u32, stop: u32 }) bool {
        assert(bounds.from <= emitter.tokens.len);
        assert(bounds.stop <= emitter.tokens.len);

        const count = @min(@as(u32, @intCast(emitter.tokens.len)), bounds.stop);
        var depth: u32 = 0;
        var pending: u32 = 0;
        var previous: ?Kind = null;
        var scan = bounds.from;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            const bodied = depth == 0 and kind == .colon and pending > 0;
            const ends = ends_line(kind) or (depth == 0 and kind == .colon and !bodied);
            if (ends) break;

            if (bodied) pending -= 1;
            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;

            const skipped = is_layout(kind) or kind == .comment;
            if (skipped) continue;

            if (depth == 0) {
                if (kind == .lambda_keyword) pending += 1;
            }

            previous = kind;
        }

        return previous == .comma;
    }

    pub fn listed_line(emitter: *const Emitter, bounds: struct { from: u32, stop: u32 }) bool {
        assert(bounds.from <= emitter.tokens.len);
        assert(bounds.stop <= emitter.tokens.len);

        const count = @min(@as(u32, @intCast(emitter.tokens.len)), bounds.stop);
        var commas: u32 = 0;
        var depth: u32 = 0;
        var pending: u32 = 0;
        var previous: ?Kind = null;
        var scan = bounds.from;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            const bodied = depth == 0 and kind == .colon and pending > 0;
            const ends = ends_line(kind) or (depth == 0 and kind == .colon and !bodied);
            if (ends) break;

            if (bodied) pending -= 1;
            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;

            const skipped = is_layout(kind) or kind == .comment;
            if (skipped) continue;

            if (depth == 0) {
                if (kind == .lambda_keyword) pending += 1;
            }

            commas += @intFromBool(depth == 0 and kind == .comma and pending == 0);
            previous = kind;
        }

        assert(commas <= count -| bounds.from);

        return commas > @intFromBool(previous == .comma);
    }

    fn unwrap(emitter: *Emitter) error{Overflow}!void {
        assert(emitter.wrap != null);
        assert(emitter.depth <= bracket_depth_max);

        const end = emitter.wrap.?;
        defer emitter.unflattens(end);

        try emitter.ends_element(0);

        const from = emitter.marks.wrapped;
        const sliced = emitter.wrap_depth > 0 and
            slice.expands(emitter, .{ .end = end, .start = from });
        const owed_suffix = suffix.owed(emitter, end);
        const lifted = owed_suffix and !sliced and
            suffix.lifts(emitter, .{ .end = end, .start = from });

        if (emitter.wrap_depth > 0) emitter.rejoins();

        const close_span = emitter.document.literal_span(emitter.parentheses.close);
        const comma_span = emitter.document.literal_span(emitter.literals.comma);
        const headed = emitter.wrap_headed;
        const tuple = emitter.wrap_tuple;
        const sole = emitter.wrap_sole;
        const trailed = emitter.previous == .comma;

        emitter.wrap = null;
        emitter.wrap_headed = false;
        emitter.wrap_sole = false;
        emitter.wrap_tuple = false;
        emitter.wrapper = .new();

        const expands = (owed_suffix and !lifted) or sliced;
        const owed = sole and !trailed;

        if (owed) assert(!emitter.comments_before(end));
        if (tuple) emitter.previous = .paren_close;
        if (!sole) try emitter.document.push(.group_close);
        if (expands) try emitter.document.push(.broken);
        if (owed) try emitter.document.push(.{ .if_broken = comma_span });

        try emitter.document.push(if (headed) .dedent_broken else .dedent);
        try emitter.document.push(.soft_line);

        const literal_element: Element = .{ .text = .{ .source = .literal, .span = close_span } };
        const tail_element: Element = if (tuple) literal_element else .{ .if_broken = close_span };

        try emitter.document.push(tail_element);
        try emitter.document.push(.group_close);

        if (lifted) try emitter.document.push(.broken);
    }

    fn comments_before(emitter: *const Emitter, end: u32) bool {
        assert(end <= emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const last = emitter.prior_token_before(end) orelse return false;
        return emitter.raw[last] == .comment;
    }

    fn parameterised(emitter: *const Emitter) bool {
        assert(emitter.tokens.len == emitter.raw.len);
        assert(emitter.depth <= bracket_depth_max);

        const at = emitter.at_previous orelse return false;

        if (emitter.previous != .identifier) return false;

        if (at > 0) {
            const before = emitter.raw[at - 1];
            const defined = before == .class_keyword or before == .def_keyword;
            if (defined) return true;
        }

        if (at != emitter.line_first_at.? + 1) return false;
        if (emitter.line_first != .identifier) return false;

        const first = emitter.tokens[emitter.line_first_at.?];
        return std.mem.eql(u8, first.text(emitter.source), "type");
    }

    pub fn soft_keyword(emitter: *const Emitter) bool {
        assert(emitter.tokens.len == emitter.raw.len);
        assert(emitter.depth <= bracket_depth_max);

        if (emitter.previous != .identifier) return false;
        if (emitter.at_previous != emitter.line_first_at) return false;

        const bytes = emitter.tokens[emitter.at_previous.?].text(emitter.source);
        return std.mem.eql(u8, bytes, "case") or std.mem.eql(u8, bytes, "match");
    }

    pub fn heads_softly(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        if (!emitter.line_soft) return false;
        return emitter.line_first_at == position;
    }

    fn suppresses(emitter: *const Emitter, kind: Kind) bool {
        assert(kind.is_token());
        assert(emitter.depth <= bracket_depth_max);

        const prior_operand = if (emitter.previous) |prior| ends_operand(prior) else false;

        const operand = prior_operand and !onset.soft_headed(
            emitter,
        );

        if (kind == .star_star) return emitter.hugged or !operand;
        if (is_open(kind)) return true;

        if (kind == .dot) {
            if (emitter.previous == .ellipsis) {
                if (emitter.line_first == .from_keyword) return false;
            }

            return operand;
        }

        if (kind == .star) {
            if (emitter.previous == .except_keyword) return false;
        }

        if (kind == .at) {
            if (emitter.starting) return emitter.depth == 0;
        }

        if (kind == .colon) {
            const held = emitter.frame();
            const sliced = held.kind == .bracket_open and held.call;

            if (sliced) {
                if (emitter.marks.lambdas.at(emitter.depth)) return false;
                return !held.complex;
            }
        }

        if (kind == .equal) {
            if (emitter.unspaced_default()) return true;
        }

        const prefix = kind == .at or kind == .minus or kind == .plus or kind == .star or
            kind == .tilde;

        const leading = emitter.starting and emitter.depth == 0 and emitter.elisions == 0;
        return prefix and (leading or !operand);
    }

    fn lambda_colon_previous(emitter: *const Emitter) bool {
        assert(emitter.depth <= bracket_depth_max);
        assert(emitter.previous == .colon);

        const at = emitter.at_previous orelse return false;
        if (emitter.raw[at] != .colon) return false;
        return slice.lambda_colon(emitter, at);
    }

    fn parametric(emitter: *const Emitter) bool {
        assert(emitter.depth <= bracket_depth_max);
        assert(emitter.marks.lambdas.count <= bracket_depth_max);

        if (emitter.depth == 0) return false;
        if (emitter.marks.lambdas.active()) return false;

        const held = emitter.frame();
        return held.kind == .paren_open and held.call;
    }

    fn unspaced_default(emitter: *const Emitter) bool {
        assert(emitter.depth <= bracket_depth_max);
        assert(emitter.marks.lambdas.count <= bracket_depth_max);

        if (emitter.marks.lambdas.at(emitter.depth)) return true;

        const held = emitter.frame();
        return held.kind == .paren_open and held.call and !held.annotated;
    }

    fn token(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == kind);

        const hoisted = kind == .comment and emitter.hoisting();
        const broken_above = hoisted and emitter.starting and !emitter.pending_break;

        if (kind == .comment) {
            if (hoisted) emitter.pending_break = !broken_above;
            if (slice.dangles(emitter, position)) emitter.pending_break = true;
        }

        try suffix.precedes(emitter, position);

        const own_line = emitter.pending_break or emitter.previous == null or broken_above;

        if (try concat.floats_binary(emitter, position, kind, own_line)) return;

        try emitter.heading(position, kind, own_line);

        emitter.starting = own_line;

        if (kind == .comment) return emitter.comment(position, own_line);

        const suited = kind == .colon and emitter.depth == 0 and !emitter.marks.lambdas.active();

        if (suited) {
            if (try emitter.suite(position)) return;
        }

        if (kind == .semicolon) return emitter.terminates(position);
        if (emitter.depth == 0) onset.settles(emitter, position);
        if (kind == .star_star) emitter.hugged = power.hugs(emitter, position);

        const stepped = emitter.parting(position, kind);
        const priority: u8 = if (emitter.keyed(position)) 0 else stepped;

        if (emitter.defers(position, kind, priority)) {
            emitter.pending_word = .{ .position = position, .priority = priority };

            return;
        }

        if (kind == .comma) return emitter.separator(position, priority == priority_comma);

        if (is_open(kind)) {
            try emitter.opens_part(position, kind);

            return emitter.open(position, kind);
        }

        if (is_close(kind)) return emitter.close(position, kind);

        const sliced = kind == .colon and slice.indexed_at(emitter, emitter.depth);

        if (sliced) {
            try emitter.slice_colon(position, own_line);
        } else {
            try emitter.token_parted(position, kind, priority, own_line);
        }

        return suffix.carries(emitter, position);
    }

    fn terminates(emitter: *Emitter, position: u32) void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .semicolon);

        emitter.at_previous = position;
        emitter.pending_break = !opens_suite(emitter.line_first) and !emitter.commented(position);
    }

    fn token_parted(
        emitter: *Emitter,
        position: u32,
        kind: Kind,
        priority: u8,
        own_line: bool,
    ) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(!is_open(kind));
        assert(priority <= priority_comprehension);

        if (emitter.parts(priority)) |kept| {
            const hard = concat.breaks_join(emitter, position) or emitter.hug_breaks(position);
            const from = (emitter.rider(position) orelse position) + 1;
            const kept_on = kind == .as_keyword or concat.keeps_operator(emitter, position);
            const parting_element: Element = if (kept_on) .space else .line;
            const soft: Element = if (emitter.spaced(kind)) parting_element else .soft_line;
            const line_element: Element = if (hard) .hard_line else soft;

            try suffix.ends(emitter, .{ .kept = kept, .position = position });

            if (!own_line) try emitter.document.push(line_element);

            try emitter.starts_element_from(from, kind, priority);
            try emitter.text(position, false);

            if (power.hug_spaced(emitter, .{ .from = from, .operator = position })) {
                const spacer_span = emitter.document.literal_span(emitter.literals.spacer);

                try emitter.document.push(.{ .if_broken = spacer_span });
            }

            return emitter.wrapped(position, kind);
        }

        if (concat.join_break(emitter, position, kind, own_line)) |element| {
            try emitter.document.push(element);
            try emitter.text(position, false);

            return emitter.wrapped(position, kind);
        }

        const space = emitter.spaced(kind) or slice.parts_colons(emitter, position);
        const walrused = kind == .colon_equal and emitter.walrus;

        if (walrused) return emitter.token_walrus(position, kind);

        const resumed = emitter.continued and kind == .identifier;
        if (resumed) return emitter.continuing(position);

        const defaulted = kind == .equal and emitter.parametric() and emitter.frame().annotated;
        const dictionary_entry = emitter.is_dictionary_colon(position, kind);
        const resets = defaulted or dictionary_entry;

        if (resets) try emitter.ends_element(0);

        try emitter.text(position, space);

        if (resets) try emitter.starts_element(position, kind, emitter.frame().priority);
        if (onset.continues(emitter, position)) emitter.continued = true;

        return emitter.wrapped(position, kind);
    }

    fn token_walrus(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(kind == .colon_equal);

        emitter.walrus = false;

        try emitter.document.push(.line);
        try emitter.document.push(.group_close);
        try emitter.text(position, false);

        return emitter.wrapped(position, kind);
    }

    fn is_dictionary_colon(emitter: *const Emitter, position: u32, kind: Kind) bool {
        assert(position < emitter.tokens.len);
        assert(kind.is_token());

        if (kind != .colon) return false;
        if (emitter.depth == 0) return false;
        if (emitter.frame().kind != .brace_open) return false;
        if (emitter.lambdas(position)) return false;
        return emitter.valued(position + 1) != null;
    }

    fn opens_part(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(is_open(kind));

        const space = emitter.spaced(kind);
        const led = slice.opens(emitter, position);
        const lined = led orelse false;
        const gapped = if (led) |own| !own else false;

        if (lined) {
            if (space) try emitter.trailing_space();

            return emitter.document.push(.hard_line);
        }

        if (space) try emitter.document.push(.space);

        if (gapped) {
            const gap_span = emitter.document.literal_span(emitter.literals.gap);

            try emitter.document.push(.{ .text = .{ .source = .literal, .span = gap_span } });
        }
    }

    fn slice_colon(emitter: *Emitter, position: u32, own_line: bool) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .colon);

        const held = emitter.frame();
        const tupled = held.priority == priority_comma;
        const space = emitter.spaced(.colon) or slice.parts_colons(emitter, position);

        assert(!held.commented);

        emitter.marks.sliced = position;

        if (slice.reaches(emitter, .{ .depth = emitter.depth, .position = position })) {
            try emitter.document.push(.broken);
        }

        try suffix.ends(emitter, .{ .kept = 0, .position = position });

        if (!tupled) {
            if (!held.hollow) try emitter.document.push(.group_close);
        }

        const bounded = slice.ends_bound(emitter, position);

        if (bounded) try emitter.document.push(.boundary);

        const previous = emitter.previous.?;
        const preceded = previous != .comma and !is_open(previous);
        const resumed = own_line or bounded;
        const leading = space and resumed and preceded;

        if (leading) try emitter.leading_space();

        try emitter.text(position, space and !resumed);

        const reopens = !tupled or held.hollow;

        if (reopens) {
            try emitter.document.push(.group_open);

            emitter.frames[emitter.depth - 1].hollow = false;
        }

        try emitter.starts_element(position, .colon, held.priority);

        return emitter.wrapped(position, .colon);
    }

    fn leading_space(emitter: *Emitter) error{Overflow}!void {
        assert(emitter.depth > 0);
        assert(emitter.depth <= bracket_depth_max);

        const spacer_span = emitter.document.literal_span(emitter.literals.spacer);

        try emitter.document.push(.{ .text = .{ .source = .literal, .span = spacer_span } });
    }

    fn trailing_space(emitter: *Emitter) error{Overflow}!void {
        assert(emitter.depth > 0);
        assert(emitter.depth <= bracket_depth_max);

        const offset = emitter.arena.count();

        try emitter.arena.push(spacer);

        const span: Span = .{ .offset = offset, .length = emitter.arena.count() - offset };

        try emitter.document.push(.{ .verbatim_arena = span });
    }

    fn continuing(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(emitter.continued);
        assert(emitter.raw[position] == .identifier);

        const span = emitter.document.literal_span(emitter.literals.continuation);
        const first = emitter.previous != .comma;

        try emitter.document.push(.{ .text = .{ .source = .literal, .span = span } });

        if (first) try emitter.document.push(.indent);

        try emitter.document.push(.hard_line);
        try emitter.text(position, false);

        if (emitter.next_kind(position) == .comma) return;

        emitter.continued = false;

        try emitter.document.push(.dedent);
    }

    pub fn heading(
        emitter: *Emitter,
        position: u32,
        kind: Kind,
        own_line: bool,
    ) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == kind);

        if (kind == .comment) try suffix.interrupts(emitter, position, own_line);

        const trailed = kind == .comment and own_line and slice.spaces(emitter, position);

        if (trailed) try emitter.trailing_space();
        if (emitter.pending_break) try emitter.break_line(position);

        const stands = own_line and kind == .comment and emitter.pending_word != null and
            !emitter.hoisting();

        if (stands) {
            const word = emitter.pending_word.?.position;

            if (concat.boundary_spacing(emitter, word) == .kept) try emitter.leading_space();

            try emitter.deferred(true);
            try emitter.document.push(.hard_line);
        }

        const reopens = own_line and kind != .comment;
        const head = if (emitter.pending_word) |word| word.position else position;

        if (reopens) try emitter.reopened(head);
        if (kind != .comment) try emitter.deferred_before(position, own_line);

        const headed = own_line and emitter.depth == 0 and emitter.elisions == 0;

        if (headed) {
            emitter.elided_line = .empty;
            emitter.marks.items = item.items_of(emitter, position);
            emitter.line_first = kind;
            emitter.line_first_at = position;
            emitter.suffixes.queued = false;
            emitter.line_soft = onset.soft_header_from(emitter, position);

            if (emitter.stub) stub_file.record(emitter, position);

            const targeted = emitter.wrap == null and kind != .comment;

            if (targeted) try emitter.wrap_target(position);
        }
    }

    fn deferred_before(emitter: *Emitter, position: u32, own_line: bool) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] != .comment);
        if (emitter.pending_word == null) return;

        assert(emitter.concat_at == null);

        try emitter.deferred(own_line);

        assert(emitter.pending_word == null);

        try emitter.opens_deferred(&.{ .interrupted = 0, .lead = null });

        emitter.enjoin(position);
    }

    fn deferred(emitter: *Emitter, own_line: bool) error{Overflow}!void {
        assert(emitter.depth <= bracket_depth_max);
        if (emitter.pending_word) |word| assert(word.position < emitter.tokens.len);

        const held = emitter.pending_word orelse return;

        assert(held.priority > 0);

        emitter.pending_word = null;

        return emitter.token_parted(
            held.position,
            emitter.raw[held.position],
            held.priority,
            own_line,
        );
    }

    fn defers(emitter: *const Emitter, position: u32, kind: Kind, priority: u8) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == kind);

        if (emitter.pending_word != null) return false;
        if (emitter.depth == 0) return false;
        if (priority == 0) return false;
        if (priority == priority_comma) return false;
        if (kind == .dot) return false;
        if (ends_operand(kind)) return false;
        if (is_open(kind)) return false;

        if (emitter.rider(position)) |riding| {
            if (emitter.skip == riding) return false;
            if (suffix.operator_dangles(emitter, position)) return false;

            const blocks_concat = priority != priority_ternary and
                emitter.concats_before(position) and
                concat.leads_strings(emitter, position);

            if (blocks_concat) {
                if (emitter.comments_from(riding + 1)) return false;
            }

            return priority != priority_comprehension or !emitter.comments_from(riding + 1);
        }

        return priority == priority_ternary and emitter.comments_from(position + 1);
    }

    fn hoisting(emitter: *const Emitter) bool {
        const word = emitter.pending_word orelse return false;

        assert(word.position < emitter.tokens.len);

        return word.priority == priority_ternary;
    }

    pub fn interruption(emitter: *const Emitter, position: u32) u8 {
        assert(position < emitter.tokens.len);

        if (emitter.hoisting()) return priority_ternary;

        const kind = emitter.raw[position];
        const keyword = kind == .if_keyword or kind == .else_keyword;

        if (keyword) {
            const prior = emitter.prior_token_before(position);
            const noted = if (prior) |at| emitter.raw[at] == .comment else false;

            if (noted) {
                var held = emitter.splits_held();
                if (held.step(kind, emitter.previous) == priority_ternary) return priority_ternary;
            }
        }

        return @max(emitter.interrupting(position), onset.trailer_interruption(emitter, position));
    }

    pub fn part_start(emitter: *const Emitter, end: u32) u32 {
        assert(end < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        if (emitter.raw[end] != .f_string_end) return end;

        var depth: u32 = 0;
        var scan = end;

        while (scan > 0) {
            scan -= 1;

            const kind = emitter.raw[scan];

            if (kind == .f_string_end) depth += 1;

            if (kind == .f_string_start) {
                if (depth == 0) return scan;

                depth -= 1;
            }
        }

        return end;
    }

    pub fn part_before(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        var scan = position;

        for (0..position) |_| {
            const held = emitter.prior_token_before(scan) orelse return null;

            assert(held < scan);

            if (emitter.raw[held] != .comment) return held;

            scan = held;
        }

        return null;
    }

    pub fn concats_before(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const last = emitter.part_before(position) orelse return false;
        if (!kind_joined(emitter.raw[last])) return false;

        const prior = emitter.part_before(emitter.part_start(last)) orelse return false;
        return kind_joined(emitter.raw[prior]);
    }

    fn parts(emitter: *const Emitter, priority: u8) ?u32 {
        assert(priority <= priority_comprehension);
        assert(emitter.depth <= bracket_depth_max);

        if (priority == 0) return null;
        if (priority == priority_comma) return null;

        const held = emitter.frame();

        assert(held.level_count <= element_depth_max);

        if (priority == held.priority) return 0;

        for (held.levels[0..held.level_count], 0..) |level, index| {
            if (level == priority) {
                assert(index + 1 <= emitter.tokens.len);

                return @intCast(index + 1);
            }
        }

        return null;
    }

    fn wrapped(emitter: *Emitter, position: u32, kind: Kind) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == kind);

        if (onset.virtual_end(emitter, position, kind)) |end| {
            const literal = emitter.parentheses.open;
            return emitter.opens_virtual(.{ .end = end, .literal = literal, .position = position });
        }

        const lambdaed = kind == .colon and emitter.lambdas(position);

        if (lambdaed) return emitter.wrapped_lambda(position);
        if (emitter.wrap != null) return;
        if (kind == .identifier) return onset.wrap_pattern(emitter, position);
        if (onset.delegated(emitter, position)) return;

        if (lambda.valued_end(emitter, position)) |end| {
            return emitter.opens_virtual(.{
                .end = end,
                .forced = true,
                .literal = emitter.parentheses.open,
                .position = position,
            });
        }

        if (try interpolated.wrapped(emitter, position, kind)) return;

        const after_async = position > 0 and emitter.raw[position - 1] == .async_keyword;
        const opener = emitter.line_first_at == position or after_async;
        const annotated = kind == .colon and onset.annotation_only(emitter, position);
        const gated: Kind = if (onset.delegates(emitter, position)) .yield_keyword else kind;

        if (onset.annotated_wrap(emitter, position, kind)) |equal_at| {
            const options: WrapOptions = .{
                .end = equal_at,
                .from = position + 1,
                .previous = kind,
                .splits = assignment.splits(emitter, equal_at),
            };

            return emitter.wrapping(&options);
        }

        if (!annotated) {
            if (!emitter.wrapped_gates(position, gated, opener)) return;
        }

        if (onset.lambda_header(emitter, position, kind)) |end| {
            const literal = if (kind == .at) emitter.parentheses.head else emitter.parentheses.open;
            return emitter.opens_virtual(.{ .end = end, .literal = literal, .position = position });
        }

        if (onset.lambda_enclosed(emitter, position, kind)) return;

        return emitter.wrapped_tail(position, gated, opener);
    }

    fn wrapped_tail(
        emitter: *Emitter,
        position: u32,
        gated: Kind,
        opener: bool,
    ) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(gated.is_token());

        const kind = emitter.raw[position];
        const assigns = kind == .equal and emitter.depth == 0;
        const chained = if (assigns) emitter.target_end(position + 1) else null;
        if (chained) |chain| return emitter.wrapped_chain(.{ .end = chain, .start = position });

        const end = emitter.wrap_end(position);

        if (emitter.next_kind(position) == .yield_keyword) {
            if (!assignment.assigns(emitter, position)) return;
            if (emitter.tupled_line(.{ .from = position + 1, .stop = end })) return;
            if (emitter.listed_line(.{ .from = position + 1, .stop = end })) return;
        }

        const range: Range = .{ .end = end, .start = position };

        if (kind == .await_keyword) {
            if (!onset.await_fits(emitter, range)) return;
        }

        if (!emitter.wrapped_tupled(gated, range)) {
            if (kind == .for_keyword) {
                if (opener) return onset.wrap_target(emitter, range);
            }

            if (gated == .yield_keyword) {
                if (assignment.yields(emitter, position)) return;
            }

            if (!emitter.wraps(position, false)) return;
        }

        return emitter.wrap_line(position);
    }

    fn wrapped_lambda(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .colon);

        const end = emitter.wrap_end(position);
        const last = emitter.prior_token(.{ .end = end, .start = position }) orelse return;
        const sliced = slice.expands(emitter, .{ .end = end, .start = position + 1 });

        if (!sliced) {
            if (!emitter.wraps(position, true)) return;
        }

        return emitter.opens_conditional(.{
            .last = last,
            .position = position,
            .sliced = sliced,
            .stop = end,
        });
    }

    fn wrapped_chain(emitter: *Emitter, range: Range) error{Overflow}!void {
        assert(range.start < range.end);
        assert(emitter.raw[range.start] == .equal);

        const first = emitter.next_token(range) orelse return;
        const flat = assignment.stays(emitter, first);

        if (emitter.tupled_line(.{ .from = range.start + 1, .stop = range.end })) {
            const sole = emitter.listed_line(.{ .from = range.start + 1, .stop = range.end });

            return emitter.wrapping(&.{
                .end = range.end,
                .flat = flat,
                .from = range.start + 1,
                .previous = .equal,
                .sole = sole,
                .splits = assignment.splits(emitter, range.end),
                .tuple = true,
            });
        }

        if (flat) return;
        if (!assignment.wraps_target(emitter, .{ .end = range.end, .start = first })) return;

        const sole = emitter.listed_line(.{ .from = range.start + 1, .stop = range.end });

        try emitter.wrapping(&.{
            .end = range.end,
            .from = range.start + 1,
            .previous = .equal,
            .sole = sole,
        });

        if (assignment.splits(emitter, range.end)) try emitter.document.push(.broken);
    }

    fn wrapped_gates(emitter: *const Emitter, position: u32, kind: Kind, opener: bool) bool {
        assert(position < emitter.tokens.len);
        assert(kind.is_token());

        if (is_augmented(kind)) return true;

        switch (kind) {
            .return_keyword => return true,
            .arrow, .equal => return emitter.depth == 0,
            .at => return onset.decorator_gates(emitter),
            .await_keyword => return onset.await_gates(emitter),
            .comma => return emitter.depth == 0 and emitter.line_first == .assert_keyword,
            .except_keyword => return opener and emitter.next_kind(position) != .star,
            .from_keyword, .raise_keyword => return onset.raise_gates(emitter),
            .yield_keyword => return onset.yield_gates(emitter),
            .if_keyword => return opener or onset.guards(emitter, emitter.at_previous.?),
            .import_keyword => return emitter.line_first == .from_keyword,
            .in_keyword => return emitter.depth == 0 and emitter.iterates(),
            .star => return emitter.depth == 0 and position > 0 and
                emitter.raw[position - 1] == .except_keyword,
            .assert_keyword,
            .del_keyword,
            .elif_keyword,
            .for_keyword,
            .while_keyword,
            .with_keyword,
            => return opener,
            else => return false,
        }
    }

    fn iterates(emitter: *const Emitter) bool {
        assert(emitter.depth <= bracket_depth_max);
        assert(emitter.tokens.len == emitter.raw.len);

        const at = emitter.line_first_at orelse return false;
        if (emitter.raw[at] == .for_keyword) return true;
        if (emitter.raw[at] != .async_keyword) return false;

        const next = emitter.next_token(.{
            .end = @intCast(emitter.tokens.len),
            .start = at,
        }) orelse return false;

        return emitter.raw[next] == .for_keyword;
    }

    pub fn primary_between(emitter: *const Emitter, bounds: struct { from: u32, to: u32 }) bool {
        assert(bounds.from <= bounds.to);
        assert(bounds.to <= emitter.tokens.len);

        var depth: u32 = 0;
        var scan = bounds.from;

        while (scan < bounds.to) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;
            if (depth > 0) continue;

            if (kind == .f_string_start) {
                scan = emitter.format_end(scan);

                continue;
            }

            const trivia = is_layout(kind) or kind == .comment;
            const primary = ends_operand(kind) or kind == .dot or trivia;
            if (!primary) return false;
        }

        return true;
    }

    fn wrapped_tupled(emitter: *const Emitter, kind: Kind, range: Range) bool {
        assert(range.start < emitter.tokens.len);
        assert(range.end <= emitter.tokens.len);

        const yielding = kind == .yield_keyword;

        if (emitter.depth > 0) {
            if (!yielding) return false;
        }

        if (emitter.tupled_line(.{ .from = range.start + 1, .stop = range.end })) return true;
        if (yielding) return emitter.listed_line(.{ .from = range.start + 1, .stop = range.end });
        if (kind != .equal) return false;
        if (!emitter.listed_line(.{ .from = range.start + 1, .stop = range.end })) return false;
        return emitter.wraps_wide(range.end);
    }

    pub fn target_end(emitter: *const Emitter, position: u32) ?u32 {
        assert(position <= emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        const count: u32 = @intCast(emitter.tokens.len);
        var depth: u32 = 0;
        var scan = position;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            const ends = ends_line(kind) or
                (depth == 0 and (kind == .colon or kind == .lambda_keyword));

            if (ends) return null;

            const assigns = depth == 0 and kind == .equal;
            if (assigns) return scan;

            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -|= 1;
        }

        return null;
    }

    fn wrap_target(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.wrap == null);

        const end = emitter.target_end(position) orelse return emitter.wrap_bare(position);
        const sole = emitter.listed_line(.{ .from = position, .stop = end });
        const flat = assignment.stays(emitter, position);
        const tupled = emitter.tupled_line(.{ .from = position, .stop = end });
        const bare = flat and !tupled;
        if (bare) return;

        const splitting = assignment.splits(emitter, end);
        const forced = tupled or splitting;
        const paired = forced or sole;
        if (!paired) return;

        return emitter.wrapping(&.{
            .end = end,
            .flat = flat,
            .from = position,
            .heads = true,
            .sole = sole,
            .splits = splitting,
            .tuple = forced,
        });
    }

    fn wrap_bare(emitter: *Emitter, position: u32) error{Overflow}!void {
        assert(position < emitter.tokens.len);
        assert(emitter.wrap == null);

        const kind = emitter.raw[position];
        const operand = ends_operand(kind) or is_open(kind) or kind == .f_string_start;
        const prefixed = is_unary(kind) or kind == .await_keyword or kind == .star;
        const bare = operand or prefixed;
        if (!bare) return;
        if (onset.soft_header(emitter, position)) return;

        const end = emitter.wrap_end_from(.{ .from = position });
        const sole = emitter.listed_line(.{ .from = position, .stop = end });

        if (try docstrings.wrap_parted(emitter, .{ .position = position, .stop = end })) return;

        if (!emitter.tupled_line(.{ .from = position, .stop = end })) {
            if (!sole) return onset.wrap_arithmetic(emitter, .{ .end = end, .start = position });

            const forced = forces_break(emitter, .{ .end = end, .start = position });
            const breaks = emitter.wraps_wide(end) or forced;
            if (!breaks) return;
        }

        return emitter.wrapping(&.{
            .end = end,
            .from = position,
            .heads = true,
            .sole = sole,
            .tuple = true,
        });
    }

    pub fn wraps_wide(emitter: *const Emitter, end: u32) bool {
        assert(end <= emitter.tokens.len);
        assert(emitter.indent <= bracket_depth_max);

        const width = if (emitter.line_first_at) |at|
            emitter.measured_line(.{ .end = end, .start = at })
        else
            0;
        return emitter.indent * emitter.indent_width + width > emitter.line_width;
    }

    fn commented(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        return emitter.rider(position) != null;
    }

    pub fn rider(emitter: *const Emitter, position: u32) ?u32 {
        assert(position < emitter.tokens.len);
        assert(emitter.tokens.len == emitter.raw.len);

        if (emitter.formatted.floats()) return null;

        const count: u32 = @intCast(emitter.tokens.len);
        const from = emitter.tokens[position].end();
        var scan = position + 1;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];

            if (kind == .comment) {
                const to = emitter.tokens[scan].offset;
                if (std.mem.findScalar(u8, emitter.source[from..to], '\n') != null) return null;
                assert(scan <= emitter.tokens.len);

                return scan;
            }

            if (!is_layout(kind)) return null;
        }

        return null;
    }

    fn trails(emitter: *const Emitter, position: u32) bool {
        assert(position < emitter.tokens.len);
        assert(emitter.raw[position] == .comma);

        if (emitter.powers.ends_at(position)) return true;

        const leveled = emitter.wrap != null and emitter.wrap_depth == emitter.depth;

        if (leveled) {
            if (emitter.wrap_ends(position)) return true;
        }

        const count: u32 = @intCast(emitter.tokens.len);
        const riding = emitter.commented(position);
        var scan = position + 1;

        while (scan < count) : (scan += 1) {
            const kind = emitter.raw[scan];
            if (is_layout(kind)) continue;

            if (kind == .comment) {
                if (riding) continue;
            }

            return is_close(kind) or interpolated.field_ends(emitter, scan);
        }

        return false;
    }
};

pub const JoinMarks = struct {
    bytes: bool,
    format: bool,
    template: bool,
};

pub const Measure = struct {
    held: ?Kind,
    scan: u32,
    width: u32,
};

const LineElisions = struct {
    count: u32,
    positions: [elided_line_max]u32,

    const empty: LineElisions = .{ .count = 0, .positions = @splat(0) };

    fn holds(elisions: *const LineElisions, position: u32) bool {
        assert(elisions.count <= elided_line_max);
        assert(position < std.math.maxInt(u32));

        return std.mem.findScalar(u32, elisions.positions[0..elisions.count], position) != null;
    }

    fn record(elisions: *LineElisions, brackets: Brackets) void {
        assert(brackets.open_at < brackets.close_at);
        assert(elisions.count <= elided_line_max);

        if (elisions.count + 2 > elided_line_max) return;

        elisions.positions[elisions.count] = brackets.open_at;
        elisions.positions[elisions.count + 1] = brackets.close_at;
        elisions.count += 2;
    }
};

const PendingWord = struct {
    position: u32,
    priority: u8,
};

pub const Targets = enum {
    iterated,
    listed,
    none,
};

const OmitsSplit = struct {
    count: u32,
    found: u8,
};

const WrapsContents = struct {
    commented: bool,
    held: bool,
};

const Literals = struct {
    comma: u32,
    continuation: u32,
    gap: u32,
    spacer: u32,
};

const Parentheses = struct {
    open: u32,
    head: u32,
    close: u32,
};

const Parsed = struct {
    events: *EventsType(Kind),
    parser: *Parser,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn init(parsed: *Parsed, source: []const u8) !void {
        const gpa = std.testing.allocator;

        assert(source.len > 0);
        assert(source.len <= 1 << 8);

        parsed.tokens = try .init(gpa, 1 << 8);
        errdefer parsed.tokens.deinit(gpa);

        parsed.raw = try .init(gpa, 1 << 8);
        errdefer parsed.raw.deinit(gpa);

        parsed.events = try gpa.create(EventsType(Kind));
        errdefer gpa.destroy(parsed.events);

        try parsed.events.init(gpa, 1 << 10);
        errdefer parsed.events.deinit(gpa);

        parsed.tree = try .init(gpa, .{
            .diagnostic_count_max = 1 << 4,
            .node_count_max = 1 << 8,
        });

        errdefer parsed.tree.deinit(gpa);

        parsed.parser = try gpa.create(Parser);
        errdefer gpa.destroy(parsed.parser);

        try lex(.of(.python), source, &parsed.tokens);
        try raw_of(Kind, parsed.tokens.slice(), &parsed.raw);

        const tokens = parsed.tokens.slice();
        const raw = parsed.raw.const_slice();
        const built = parsed.parser.build(source, tokens, raw, parsed.events, &parsed.tree);

        assert(built == .complete);
        assert(parsed.tree.count() > 0);
    }

    fn deinit(parsed: *Parsed) void {
        const gpa = std.testing.allocator;

        assert(parsed.tree.count() > 0);
        assert(parsed.tokens.count() == parsed.raw.count());

        gpa.destroy(parsed.parser);
        parsed.tree.deinit(gpa);
        parsed.events.deinit(gpa);
        gpa.destroy(parsed.events);
        parsed.raw.deinit(gpa);
        parsed.tokens.deinit(gpa);
        parsed.* = undefined;
    }
};

pub const bracket_depth_max: u32 = 64;
const elided_line_max: u32 = bracket_depth_max * 2;
pub const element_depth_max: u32 = 8;
pub const format_nest_max: u32 = 8;
const comma = ",";
const continuation = " \\";
pub const gap = "  ";
pub const paren_close = ")";
pub const paren_head = "(";
pub const paren_open = " (";
pub const spacer = " ";
pub const priority_comprehension: u8 = 20;
pub const priority_comma: u8 = 18;
pub const priority_alias: u8 = 17;
pub const priority_ternary: u8 = 16;
pub const priority_logic: u8 = 14;
pub const priority_string: u8 = 12;
pub const priority_comparator: u8 = 10;
pub const priority_power: u8 = 2;
pub const priority_string_trailed: u8 = 3;
pub const priority_dot: u8 = 1;
const literal_count_max: u32 = 7;
const emitter_bytes_max: u32 = 1 << 12;

comptime {
    assert(element_depth_max <= bracket_depth_max);
    assert(format_nest_max <= bracket_depth_max);
    assert(priority_comprehension > priority_comma);
    assert(priority_comma > priority_alias);
    assert(priority_alias > priority_ternary);
    assert(priority_ternary > priority_logic);
    assert(priority_logic > priority_string);
    assert(priority_string > priority_comparator);
    assert(priority_comparator > 9);
    assert(priority_dot < priority_power);
    assert(priority_power < priority_string_trailed);
    assert(priority_string_trailed < 4);
    assert(@sizeOf(Emitter) <= emitter_bytes_max);
}

fn pragma_at_order(offset: u32, held: PragmaAt) std.math.Order {
    assert(held.span.length > 0);
    assert(held.span.end() > held.span.offset);

    return std.math.order(offset, held.span.offset);
}

fn pushed_parts(arena: *Buffer, parts: []const []const u8) error{Overflow}!void {
    assert(parts.len > 0);

    const offset = arena.count();

    for (parts) |bytes| try arena.push(bytes);

    assert(arena.count() >= offset);
}

fn emitting(input: *const Input, formatter: *Formatter) Emitter {
    assert(input.tokens.len == input.raw.len);
    assert(formatter.statements[0].kind == .none);

    return .{
        .after = false,
        .arena = &formatter.arena,
        .at_previous = null,
        .blocks = @splat(.{}),
        .closed = false,
        .columns = @splat(0),
        .concat_at = null,
        .concat_grouped = false,
        .concat_span = .empty,
        .continued = false,
        .depth = 0,
        .document = &formatter.document,
        .documented = false,
        .documented_past = false,
        .elided = @splat(0),
        .elided_line = .empty,
        .elisions = 0,
        .formatted = .idle,
        .frames = @splat(.new()),
        .hug_break = null,
        .hug_depth = 0,
        .hug_end = null,
        .hugged = false,
        .indent = 0,
        .indent_width = input.options.indent_width,
        .@"inline" = 0,
        .line_depth = 0,
        .line_first = null,
        .line_first_at = null,
        .line_soft = false,
        .line_width = input.options.line_width,
        .literals = formatter.literals(),
        .lowered = 0,
        .magic_trailing_comma = input.magic_trailing_comma,
        .marks = formatter.marked(input),
        .opened = false,
        .parentheses = formatter.parentheses(),
        .pending_break = false,
        .pending_word = null,
        .powers = .empty,
        .previous = null,
        .python_version = input.python_version,
        .quote = input.quote,
        .raw = input.raw,
        .skip = null,
        .source = input.source,
        .starting = false,
        .statements = &formatter.statements,
        .stub = input.stub,
        .stubbed = false,
        .stubbed_function = false,
        .suffixes = .empty,
        .suppress_space = false,
        .tokens = input.tokens,
        .until = 0,
        .walrus = false,
        .wrap = null,
        .wrap_depth = 0,
        .wrap_headed = false,
        .wrap_outer = .new(),
        .wrap_sole = false,
        .wrap_tuple = false,
        .wrapper = .new(),
    };
}

pub fn blank_lines(source: []const u8, range: Range) u32 {
    assert(range.start <= range.end);
    assert(range.end <= source.len);

    const breaks: u32 = @intCast(std.mem.count(u8, source[range.start..range.end], "\n"));

    assert(breaks <= range.end - range.start);

    return breaks;
}

fn format_refused(input: *const Input) bool {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    if (input.outcome != .complete) return true;
    if (input.tree.diagnostic_slice().len > 0) return true;
    if (target.invalid(input.tree)) return true;
    return broken(input.raw, input.tree);
}

test "a splits step ranks each separator the way the line splits at it" {
    var splits: Splits = .new();

    try std.testing.expectEqual(priority_comma, splits.step(.comma, .identifier));
    try std.testing.expectEqual(@as(u8, 0), splits.step(.lambda_keyword, .comma));
    try std.testing.expectEqual(@as(u8, 0), splits.step(.comma, .identifier));
    try std.testing.expectEqual(@as(u8, 0), splits.step(.colon, .identifier));
    try std.testing.expect(!splits.lambda);
    try std.testing.expect(splits.bodied);
    try std.testing.expectEqual(@as(u8, 0), splits.step(.if_keyword, .identifier));
    try std.testing.expectEqual(priority_comma, splits.step(.comma, .identifier));
    try std.testing.expect(!splits.bodied);
    try std.testing.expectEqual(priority_ternary, splits.step(.if_keyword, .identifier));
    try std.testing.expectEqual(priority_comparator, splits.step(.in_keyword, .identifier));

    splits = .new();

    try std.testing.expectEqual(priority_comprehension, splits.step(.for_keyword, .identifier));
    try std.testing.expectEqual(@as(u8, 0), splits.step(.comma, .identifier));
    try std.testing.expectEqual(@as(u8, 0), splits.step(.in_keyword, .identifier));
    try std.testing.expect(!splits.targeting);
    try std.testing.expectEqual(priority_comprehension, splits.step(.if_keyword, .identifier));

    splits = .new();

    try std.testing.expectEqual(priority_comprehension, splits.step(.async_keyword, .identifier));
    try std.testing.expectEqual(@as(u8, 0), splits.step(.for_keyword, .async_keyword));

    splits = .new();

    const previous: ?Kind = null;

    try std.testing.expectEqual(@as(u8, 0), splits.step(.async_keyword, previous));
    try std.testing.expect(!splits.comprehended);
}

test "a parted operator takes the priority its precedence gives it" {
    const cases = [_]struct { Kind, ?Kind, u8 }{
        .{ .plus, null, 0 },
        .{ .plus, .identifier, 5 },
        .{ .plus, .comma, 0 },
        .{ .star, .number_integer, 4 },
        .{ .bar, .paren_close, 9 },
        .{ .caret, .identifier, 8 },
        .{ .ampersand, .identifier, 7 },
        .{ .less_less, .identifier, 6 },
        .{ .and_keyword, .comma, priority_logic },
        .{ .dot, .paren_close, priority_dot },
        .{ .dot, .identifier, 0 },
        .{ .else_keyword, .identifier, priority_ternary },
        .{ .equal_equal, .comma, priority_comparator },
        .{ .in_keyword, .not_keyword, 0 },
        .{ .in_keyword, .identifier, priority_comparator },
        .{ .string_plain, .string_plain, priority_string },
        .{ .f_string_start, .f_string_end, priority_string },
        .{ .string_plain, .identifier, 0 },
        .{ .not_keyword, .identifier, priority_comparator },
        .{ .not_keyword, .is_keyword, 0 },
        .{ .star_star, .identifier, priority_power },
        .{ .colon, .identifier, 0 },
    };

    for (cases) |case| {
        try std.testing.expectEqual(case[2], kind_parted(case[0], case[1]));
    }
}

test "a blank sits between words and never inside brackets" {
    try std.testing.expect(blanked(.{ .current = .identifier, .previous = .identifier }));
    try std.testing.expect(!blanked(.{ .current = .identifier, .previous = .paren_open }));
    try std.testing.expect(!blanked(.{ .current = .paren_close, .previous = .identifier }));
    try std.testing.expect(!blanked(.{ .current = .identifier, .previous = .f_string_start }));
    try std.testing.expect(!blanked(.{ .current = .f_string_middle, .previous = .identifier }));
    try std.testing.expect(!blanked(.{ .current = .comma, .previous = .identifier }));
    try std.testing.expect(!blanked(.{ .current = .identifier, .previous = .dot }));
    try std.testing.expect(!blanked(.{ .current = .paren_open, .previous = .identifier }));
    try std.testing.expect(blanked(.{ .current = .paren_open, .previous = .comma }));
    try std.testing.expect(!blanked(.{ .current = .paren_open, .previous = .dot }));
}

test "a joined string reads its head and its tail" {
    try std.testing.expectEqual(@as(?u32, 2), joined_head(.f_string_start, "f'"));
    try std.testing.expectEqual(@as(?u32, 1), joined_head(.string_plain, "'abc'"));
    try std.testing.expectEqual(@as(?u32, 4), joined_head(.string_bytes, "b'''x'''"));
    try std.testing.expectEqual(@as(?u32, null), joined_head(.identifier, "x"));
    try std.testing.expectEqual(@as(?u32, null), joined_head(.string_plain, "abc"));
    try std.testing.expectEqual(@as(u32, 1), joined_tail(.f_string_end, "'"));
    try std.testing.expectEqual(@as(u32, 1), joined_tail(.string_plain, "'abc'"));
    try std.testing.expectEqual(@as(u32, 3), joined_tail(.string_bytes, "b'''x'''"));
    try std.testing.expectEqual(@as(u32, 0), joined_tail(.identifier, "x"));
}

test "a bracket run balances only when every close meets its open" {
    const deep: [bracket_depth_max + 1]Kind = @splat(.paren_open);
    const nested = [_]Kind{ .paren_open, .bracket_open, .bracket_close, .paren_close };

    try std.testing.expect(balanced(&nested));
    try std.testing.expect(!balanced(&.{ .paren_open, .bracket_close }));
    try std.testing.expect(!balanced(&.{.paren_close}));
    try std.testing.expect(!balanced(&.{.brace_open}));
    try std.testing.expect(!balanced(&deep));

    const opens: [bracket_depth_max]Kind = @splat(.paren_open);
    const closes: [bracket_depth_max]Kind = @splat(.paren_close);
    const full = opens ++ closes;

    try std.testing.expect(balanced(&full));
    try std.testing.expect(balanced(&.{}));
}

test "a broken source is a stray token, a lone bracket or an error node" {
    var parsed: Parsed = undefined;

    try parsed.init("x = (1)\n");
    defer parsed.deinit();

    try std.testing.expect(!broken(parsed.raw.const_slice(), &parsed.tree));
    try std.testing.expect(broken(&.{ .identifier, .error_token }, &parsed.tree));
    try std.testing.expect(broken(&.{.paren_open}, &parsed.tree));

    var tree: Tree = try .init(std.testing.allocator, .{
        .diagnostic_count_max = 4,
        .node_count_max = 4,
    });

    defer tree.deinit(std.testing.allocator);

    const parent_none: ?u32 = null;

    try tree.push(.error_node, parent_none, 0);
    tree.set_token_end(.{ .node = 0, .token_end = 0 });

    try std.testing.expect(broken(&.{.identifier}, &tree));
}

test "statements of a range are the module children it touches" {
    const source = "x = 1\ny = 2  # note\nz = 3\n";
    var parsed: Parsed = undefined;

    try parsed.init(source);
    defer parsed.deinit();

    const tree = &parsed.tree;
    const tokens = parsed.tokens.slice();
    const middle = statements_of(tree, tokens, .{ .offset = 7, .length = 1 }).?;
    const head = statements_of(tree, tokens, .{ .offset = 0, .length = 12 }).?;

    try std.testing.expectEqual(middle.first, middle.last);
    try std.testing.expect(head.first < head.last);
    try std.testing.expectEqual(head.last, middle.first);

    const middle_span = source_span(source, tree, tokens, middle);
    const head_span = source_span(source, tree, tokens, head);

    try std.testing.expectEqualStrings("y = 2  # note\n", middle_span.text(source));
    try std.testing.expectEqualStrings("x = 1\ny = 2  # note\n", head_span.text(source));
    try std.testing.expectEqual(null, statements_of(tree, tokens, .{ .offset = 6, .length = 0 }));
    try std.testing.expectEqual(null, statements_of(tree, tokens, .{ .offset = 99, .length = 1 }));

    var empty: Tree = try .init(std.testing.allocator, .{
        .diagnostic_count_max = 1,
        .node_count_max = 1,
    });

    defer empty.deinit(std.testing.allocator);

    try std.testing.expectEqual(null, statements_of(&empty, tokens, .{ .offset = 0, .length = 1 }));
}

test "the word helpers find the lines that hold the counted words" {
    const source = "x = 1\ny = 2\nz = 3\n";
    var lexed: Tokens = try .init(std.testing.allocator, 1 << 6);
    defer lexed.deinit(std.testing.allocator);

    try lex(.of(.python), source, &lexed);

    const tokens = lexed.slice();

    try std.testing.expectEqual(@as(u32, 2), words_before(tokens, 4));
    try std.testing.expectEqual(@as(u32, 6), words_before(tokens, 99));
    try std.testing.expectEqual(
        Run{ .first = 4, .last = 6 },
        word_positions(tokens, .{ .after = 4, .before = 2 }).?,
    );

    try std.testing.expectEqual(null, word_positions(tokens, .{ .after = 2, .before = 2 }));
    try std.testing.expectEqual(null, word_positions(tokens, .{ .after = 9, .before = 0 }));
    try std.testing.expectEqual(@as(u32, 4), line_start_of(tokens, 6));
    try std.testing.expectEqual(@as(u32, 7), line_end_of(tokens, 4));
    try std.testing.expectEqualStrings(
        "y = 2\n",
        word_span(tokens, .{ .after = 4, .before = 2 }).?.text(source),
    );

    try std.testing.expectEqual(null, word_span(tokens, .{ .after = 9, .before = 5 }));
}

test "a blank line count reads the line feeds between two offsets" {
    try std.testing.expectEqual(@as(u32, 3), blank_lines("a\n\nb\n", .{ .end = 5, .start = 0 }));
    try std.testing.expectEqual(@as(u32, 2), blank_lines("a\n\nb\n", .{ .end = 3, .start = 1 }));
    try std.testing.expectEqual(@as(u32, 0), blank_lines("a\n\nb\n", .{ .end = 0, .start = 0 }));
}

test "a range span covers the lines it names" {
    const bytes = "x = 1\ny = 2\nz = 3\n";
    const middle = range_span(bytes, .{ .first = 1, .last = 1 }).?;
    const whole = range_span(bytes, .{ .first = 0, .last = 2 }).?;
    const tail = range_span(bytes, .{ .first = 2, .last = 9 }).?;
    const unbroken = range_span("abc", .{ .first = 0, .last = 0 }).?;

    try std.testing.expectEqualStrings("y = 2\n", middle.text(bytes));
    try std.testing.expectEqualStrings(bytes, whole.text(bytes));
    try std.testing.expectEqualStrings("z = 3\n", tail.text(bytes));
    try std.testing.expectEqual(Span{ .offset = 0, .length = 3 }, unbroken);
    try std.testing.expectEqual(null, range_span(bytes, .{ .first = 5, .last = 6 }));
}

test "a formatter registers the six literals it emits" {
    const gpa = std.testing.allocator;
    var formatter: Formatter = try .init(gpa, .{ .arena_bytes_max = 64, .element_count_max = 16 });
    defer formatter.deinit(gpa);

    const document = &formatter.document;

    try std.testing.expectEqualStrings(",", document.literal_of(formatter.comma));
    try std.testing.expectEqualStrings("  ", document.literal_of(formatter.gap));
    try std.testing.expectEqualStrings(" (", document.literal_of(formatter.open));
    try std.testing.expectEqualStrings("(", document.literal_of(formatter.head));
    try std.testing.expectEqualStrings(" ", document.literal_of(formatter.spacer));
    try std.testing.expectEqualStrings(" \\", document.literal_of(formatter.continuation));
    try std.testing.expectEqualStrings(")", document.literal_of(formatter.close));
    try std.testing.expect(Input.defaults.magic_trailing_comma);
    try std.testing.expectEqual(QuotePreference.double, Input.defaults.quote);
    try std.testing.expectEqual(LineEnding.line_feed, Input.defaults.line_ending);
}

test "a reline writes every line break in the wanted ending" {
    const gpa = std.testing.allocator;
    var formatter: Formatter = try .init(gpa, .{ .arena_bytes_max = 64, .element_count_max = 16 });
    defer formatter.deinit(gpa);

    var out: Buffer = try .init(gpa, 64);
    defer out.deinit(gpa);

    try out.push("a\r\nb\rc\n");
    try formatter.reline(.line_feed, &out);
    try std.testing.expectEqualStrings("a\nb\nc\n", out.const_slice());

    out.clear();

    try out.push("a\nb\n");
    try formatter.reline(.carriage_return_line_feed, &out);
    try std.testing.expectEqualStrings("a\r\nb\r\n", out.const_slice());

    var narrow: Buffer = try .init(gpa, 4);
    defer narrow.deinit(gpa);

    try narrow.push("a\nb\n");
    const widened = formatter.reline(.carriage_return_line_feed, &narrow);

    try std.testing.expectError(error.Overflow, widened);

    var arena_narrow: Formatter = try .init(gpa, .{
        .arena_bytes_max = 2,
        .element_count_max = 16,
    });

    defer arena_narrow.deinit(gpa);

    narrow.clear();

    try narrow.push("a\rb\r");
    try std.testing.expectError(error.Overflow, arena_narrow.reline(.line_feed, &narrow));
}

test "the token families hold the kinds the formatter groups" {
    try std.testing.expect(prefixes(.yield_keyword));
    try std.testing.expect(!prefixes(.star));
    try std.testing.expect(is_binary(.star_star));
    try std.testing.expect(!is_binary(.tilde));
    try std.testing.expect(is_unary(.tilde));
    try std.testing.expect(!is_unary(.star));
    const kind_none: ?Kind = null;

    try std.testing.expect(opens_suite(.with_keyword));
    try std.testing.expect(!opens_suite(.return_keyword));
    try std.testing.expect(!opens_suite(kind_none));
    try std.testing.expect(signed(.star));
    try std.testing.expect(!signed(.not_keyword));
    try std.testing.expect(worded(.lambda_keyword));
    try std.testing.expect(!worded(.identifier));
    try std.testing.expect(is_layout(.dedent));
    try std.testing.expect(!is_layout(.comment));
    try std.testing.expect(is_number(.number_octal));
    try std.testing.expect(!is_number(.string_plain));
    try std.testing.expect(elides_after(.return_keyword));
    try std.testing.expect(!elides_after(.identifier));
    try std.testing.expect(kind_joined(.f_string_end));
    try std.testing.expect(!kind_joined(.f_string_start));
    try std.testing.expectEqual(Kind.brace_open, opened_by(.brace_close));
    try std.testing.expectEqual(Kind.bracket_open, opened_by(.bracket_close));
    try std.testing.expectEqual(Kind.paren_open, opened_by(.paren_close));
    try std.testing.expect(is_word(.number));
    try std.testing.expect(!is_word(.comment));
    try std.testing.expect(is_line_edge(.block_start));
    try std.testing.expect(!is_line_edge(.string));
}

test "pragmas out of offset order fail the order check" {
    const first: PragmaAt = .{ .kind = .format_off, .line = 0, .span = .{
        .offset = 0,
        .length = 4,
    } };

    const second: PragmaAt = .{ .kind = .format_on, .line = 2, .span = .{
        .offset = 9,
        .length = 4,
    } };

    try std.testing.expect(pragmas_sorted(&.{}));
    try std.testing.expect(pragmas_sorted(&.{ first, second }));
    try std.testing.expect(!pragmas_sorted(&.{ second, first }));
}

test "a fresh frame opens a parenthesis with no levels" {
    const frame: Frame = .new();
    const fields: Fields = .none;

    try std.testing.expectEqual(Kind.paren_open, frame.kind);
    try std.testing.expectEqual(@as(u32, 0), frame.level_count);
    try std.testing.expect(!frame.splits.lambda);
    try std.testing.expectEqual(@as(u32, 0), fields.formats);
    try std.testing.expectEqual(@as(?u32, null), fields.nests[0].field.tupled);
    try std.testing.expect(@sizeOf(Emitter) <= emitter_bytes_max);
}

const Index = @import("../text.zig").line_index.LineIndex;
const Pragmas = @import("pragma.zig").Pragmas;

const Formatted = struct {
    events: *EventsType(Kind),
    formatter: Formatter,
    index: Index,
    out: Buffer,
    parser: *Parser,
    pragmas: Pragmas,
    raw: ArrayType(Kind),
    tokens: Tokens,
    tree: Tree,

    fn init(formatted: *Formatted) !void {
        const gpa = std.testing.allocator;

        formatted.formatter = try .init(gpa, .{
            .arena_bytes_max = 1 << 16,
            .element_count_max = 1 << 14,
        });

        errdefer formatted.formatter.deinit(gpa);

        formatted.index = try .init(gpa, 1 << 12);
        errdefer formatted.index.deinit(gpa);

        formatted.out = try .init(gpa, 1 << 14);
        errdefer formatted.out.deinit(gpa);

        formatted.pragmas = try .init(gpa, 1 << 8);
        errdefer formatted.pragmas.deinit(gpa);

        formatted.raw = try .init(gpa, 1 << 12);
        errdefer formatted.raw.deinit(gpa);

        formatted.tokens = try .init(gpa, 1 << 12);
        errdefer formatted.tokens.deinit(gpa);

        formatted.tree = try .init(gpa, .{
            .diagnostic_count_max = 1 << 6,
            .node_count_max = 1 << 12,
        });

        errdefer formatted.tree.deinit(gpa);

        formatted.events = try gpa.create(EventsType(Kind));
        errdefer gpa.destroy(formatted.events);

        try formatted.events.init(gpa, 1 << 14);
        errdefer formatted.events.deinit(gpa);

        formatted.parser = try gpa.create(Parser);

        assert(formatted.out.empty());
        assert(formatted.tree.count() == 0);
    }

    fn deinit(formatted: *Formatted) void {
        const gpa = std.testing.allocator;

        assert(formatted.tokens.count() == formatted.raw.count());
        assert(formatted.out.count() <= formatted.out.capacity());

        gpa.destroy(formatted.parser);
        formatted.events.deinit(gpa);
        gpa.destroy(formatted.events);
        formatted.tree.deinit(gpa);
        formatted.tokens.deinit(gpa);
        formatted.raw.deinit(gpa);
        formatted.pragmas.deinit(gpa);
        formatted.out.deinit(gpa);
        formatted.index.deinit(gpa);
        formatted.formatter.deinit(gpa);
        formatted.* = undefined;
    }

    fn format(formatted: *Formatted, source: []const u8, scanned: bool) ![]const u8 {
        assert(source.len > 0);
        assert(formatted.out.empty());

        try lex(.of(.python), source, &formatted.tokens);
        try raw_of(Kind, formatted.tokens.slice(), &formatted.raw);

        if (scanned) {
            try formatted.index.build(source);
            try formatted.pragmas.scan(source, formatted.tokens.slice(), &formatted.index);
        }

        const tokens = formatted.tokens.slice();
        const raw = formatted.raw.const_slice();
        const events = formatted.events;
        const outcome = formatted.parser.build(source, tokens, raw, events, &formatted.tree);

        const input: Input = .{
            .line_ending = .line_feed,
            .magic_trailing_comma = true,
            .options = .default,
            .outcome = outcome,
            .pragmas = formatted.pragmas.const_slice(),
            .quote = .double,
            .raw = raw,
            .source = source,
            .stub = false,
            .tokens = tokens,
            .tree = &formatted.tree,
        };

        try formatted.formatter.format(&input, &formatted.out);

        return formatted.out.const_slice();
    }
};

const ExpectCase = struct {
    expected: []const u8,
    source: []const u8,
};

fn expect_formatted(case: *const ExpectCase) !void {
    assert(case.source.len > 0);
    assert(case.expected.len > 0);

    var formatted: Formatted = undefined;

    try formatted.init();
    defer formatted.deinit();

    try std.testing.expectEqualStrings(case.expected, try formatted.format(case.source, false));
}

fn expect_pragmatic(case: *const ExpectCase) !void {
    assert(case.source.len > 0);
    assert(case.expected.len > 0);

    var formatted: Formatted = undefined;

    try formatted.init();
    defer formatted.deinit();

    try std.testing.expectEqualStrings(case.expected, try formatted.format(case.source, true));
}

test "a region spanning a block is emitted verbatim" {
    const source = "def held(a):\n" ++
        "    # fmt: off\n" ++
        "    if a:\n" ++
        "          b = [1,2,\n" ++
        "     3]\n" ++
        "    # fmt: on\n" ++
        "    c = [1,2]\n";

    const expected = "def held(a):\n" ++
        "    # fmt: off\n" ++
        "    if a:\n" ++
        "          b = [1,2,\n" ++
        "     3]\n" ++
        "    # fmt: on\n" ++
        "    c = [1, 2]\n";

    try expect_pragmatic(&.{ .expected = expected, .source = source });
}

test "an unbalanced region closes at its dedent" {
    const source = "def held(a):\n" ++
        "    # fmt: off\n" ++
        "    if a:\n" ++
        "          b = [1,2,\n" ++
        "     3]\n" ++
        "\n" ++
        "\n" ++
        "c = [1,2]\n";

    const expected = "def held(a):\n" ++
        "    # fmt: off\n" ++
        "    if a:\n" ++
        "          b = [1,2,\n" ++
        "     3]\n" ++
        "\n" ++
        "\n" ++
        "c = [1, 2]\n";

    try expect_pragmatic(&.{ .expected = expected, .source = source });
}

test "a statement is spaced the way ruff spaces one" {
    try expect_formatted(&.{ .expected = "x = 1\ny = 2\n", .source = "x=1\ny  =  2\n" });
    try expect_formatted(&.{ .expected = "a = b + c * d\n", .source = "a=b+c*d\n" });
    try expect_formatted(&.{ .expected = "a = b**c\n", .source = "a=b**c\n" });
    try expect_formatted(&.{ .expected = "a = -b\n", .source = "a=-b\n" });
    try expect_formatted(&.{ .expected = "a = x.y.z\n", .source = "a=x.y.z\n" });
    try expect_formatted(&.{ .expected = "a = x[1:2]\n", .source = "a=x[1:2]\n" });
    try expect_formatted(&.{ .expected = "f(a, b=1, *c, **d)\n", .source = "f(a,b=1,*c,**d)\n" });
}

test "a definition carries the blank lines ruff gives it" {
    try expect_formatted(&.{
        .expected = "import os\n\n\ndef f():\n    pass\n",
        .source = "import os\ndef f():\n    pass\n",
    });

    try expect_formatted(&.{
        .expected = "class A:\n    def m(self):\n        pass\n",
        .source = "class A:\n\n    def m(self):\n        pass\n",
    });
}

test "a line over the width breaks inside its brackets" {
    const source = "result = call(argument_one, argument_two, argument_three, " ++
        "argument_four, argument_fivess)\n";

    const expected = "result = call(\n    argument_one, argument_two, argument_three, " ++
        "argument_four, argument_fivess\n)\n";

    try expect_formatted(&.{ .expected = expected, .source = source });
}

test "a bracket whose body is still too wide splits at its commas" {
    const source = "outcome = call(argument_one, argument_two, argument_three, " ++
        "argument_four, argument_five, argument_six, argument_seven)\n";

    const expected = "outcome = call(\n    argument_one,\n    argument_two,\n    " ++
        "argument_three,\n    argument_four,\n    argument_five,\n    argument_six,\n    " ++
        "argument_seven,\n)\n";

    try expect_formatted(&.{ .expected = expected, .source = source });
}

test "a magic trailing comma holds its brackets open" {
    try expect_formatted(&.{
        .expected = "x = [\n    1,\n    2,\n]\n",
        .source = "x = [\n    1,\n    2,\n]\n",
    });
    try expect_formatted(&.{ .expected = "x = [1, 2]\n", .source = "x = [1, 2]\n" });
    try expect_formatted(&.{ .expected = "y = (1,)\n", .source = "y = (1,)\n" });
}

test "a comment keeps its line and its indentation" {
    try expect_formatted(&.{
        .expected = "def f():\n    # leading\n    return 1  # trailing\n",
        .source = "def f():\n    # leading\n    return 1  # trailing\n",
    });

    try expect_formatted(&.{ .expected = "x = 1  # tight\n", .source = "x = 1 # tight\n" });
}

test "a python stub with a blank ended comment formats without a dangling line" {
    const source = "# The stub file\n" ++
        "# \n" ++
        "#Generated by SIP\t\n" ++
        "class C:\n" ++
        "    def f(self) -> None: ...  # a \n";

    const expected = "# The stub file\n" ++
        "#\n" ++
        "# Generated by SIP\n" ++
        "class C:\n" ++
        "    def f(self) -> None: ...  # a\n";

    try expect_formatted(&.{ .expected = expected, .source = source });
}

test "a single quoted string becomes a double quoted one" {
    try expect_formatted(&.{ .expected = "x = \"text\"\n", .source = "x = 'text'\n" });
    try expect_formatted(&.{ .expected = "x = 'a \"b\"'\n", .source = "x = 'a \"b\"'\n" });
    try expect_formatted(&.{ .expected = "x = f\"{y}\"\n", .source = "x = f'{y}'\n" });
}

test "a format field takes the spacing its own expression takes" {
    try expect_formatted(&.{
        .expected = "x = f\"{a!r:>{width}}\"\n",
        .source = "x = f'{ a!r :>{width}}'\n",
    });

    try expect_formatted(&.{ .expected = "x = f\"{'a'}\"\n", .source = "x = f'{ \"a\" }'\n" });
}

test "a comment at a runs edge stands outside its group" {
    try expect_formatted(&.{
        .expected = "g(\n    aaa and bbb  # c\n)\n",
        .source = "g(\n    aaa and bbb  # c\n)\n",
    });

    try expect_formatted(&.{
        .expected = "h(\n    # lead\n    aaa and bbb\n)\n",
        .source = "h(\n    # lead\n    aaa and bbb\n)\n",
    });

    try expect_formatted(&.{
        .expected = "f(\n    aaa,\n    bbb,  # c\n)\n",
        .source = "f(\n    aaa,\n    bbb  # c\n)\n",
    });
}

test "a yield tuple and a multiline value take their own pair" {
    try expect_formatted(&.{
        .expected = "def f():\n    yield (\n        \"a\",\n        self.b,\n" ++
            "        None,\n    )\n",
        .source = "def f():\n    yield \"a\", self.b, None,\n",
    });

    try expect_formatted(&.{
        .expected = "def g():\n    x = yield (1,)\n",
        .source = "def g():\n    x = yield 1,\n",
    });

    try expect_formatted(&.{
        .expected = "Event.action.__doc__ = \"\"\"Executing the event means executing\n" ++
            "action(*argument, **kwargs)\"\"\"\n",
        .source = "Event.action.__doc__ = (\"\"\"Executing the event means executing\n" ++
            "action(*argument, **kwargs)\"\"\")\n",
    });
}

test "an operator past a comment leads the line below" {
    const source = "encoded += (\n    b32tab2[c >> 30] +  # bits 1 - 10\n" ++
        "    b32tab2[c & 0x3FF]  # bits 31 - 40\n)\n";

    const wanted = "encoded += (\n    b32tab2[c >> 30]  # bits 1 - 10\n" ++
        "    + b32tab2[c & 0x3FF]  # bits 31 - 40\n)\n";

    try expect_formatted(&.{ .expected = wanted, .source = source });
}

test "a parted concatenation the join cannot merge keeps its lines" {
    try expect_formatted(&.{
        .expected = "a = re.compile(\n    r\"(?:x \"\n    r\".*\"\n    r\"\\[\\]\"\n)\n",
        .source = "a = re.compile(r\"(?:x \"\n    r\".*\"\n    r\"\\[\\]\")\n",
    });

    try expect_formatted(&.{ .expected = "c = \"xy\"\n", .source = "c = (\"x\"\n     \"y\")\n" });
    try expect_formatted(&.{ .expected = "d = r\"x\" r\"y\"\n", .source = "d = r\"x\" r\"y\"\n" });
}

test "a type parameter and a slice take their own colon spacing" {
    try expect_formatted(&.{
        .expected = "def override[F: _Func](method: F, /) -> F:\n    pass\n",
        .source = "def override[F: _Func](method: F, /) -> F:\n    pass\n",
    });

    try expect_formatted(&.{
        .expected = "class K[T: int]:\n    pass\n",
        .source = "class K[T:int]:\n    pass\n",
    });

    try expect_formatted(&.{
        .expected = "a = name[len(p) : :]\n",
        .source = "a = name[len(p)::]\n",
    });

    try expect_formatted(&.{
        .expected = "b = name[x() :: 2]\n",
        .source = "b = name[x() :: 2]\n",
    });

    try expect_formatted(&.{ .expected = "c = name[a:b:c]\n", .source = "c = name[a:b:c]\n" });
}

test "a module head comment run keeps its own gaps" {
    try expect_formatted(&.{
        .expected = "# a\n\n# b\ndef f():\n    pass\n",
        .source = "# a\n\n# b\ndef f():\n    pass\n",
    });

    try expect_formatted(&.{
        .expected = "x = 1\n\n# a\n\n\n# b\ndef f():\n    pass\n",
        .source = "x = 1\n\n# a\n\n# b\ndef f():\n    pass\n",
    });
}

test "an augmented assignment and a walrus header drop a bare pair" {
    try expect_formatted(&.{ .expected = "x += a + b\n", .source = "x += (a + b)\n" });
    try expect_formatted(&.{ .expected = "y //= c\n", .source = "y //= (c)\n" });

    try expect_formatted(&.{
        .expected = "if a := f():\n    pass\n",
        .source = "if (a := f()):\n    pass\n",
    });

    try expect_formatted(&.{ .expected = "z = (e := j())\n", .source = "z = (e := j())\n" });
}

test "a with item list drops a pair the line holds" {
    try expect_formatted(&.{
        .expected = "def f():\n    with open(\"a\") as p, open(\"b\") as q:\n        pass\n",
        .source = "def f():\n    with (open(\"a\") as p, open(\"b\") as q):\n        pass\n",
    });

    try expect_formatted(&.{
        .expected = "def g():\n    with (\n        open(\"a\") as p,\n    ):\n        pass\n",
        .source = "def g():\n    with (\n        open(\"a\") as p,\n    ):\n        pass\n",
    });
}

test "a with item list takes the pair and a line per item" {
    const source = "def g():\n    with open(src, \"r\", encoding=\"utf-8\") as inn," ++
        " open(dst, \"w\", encoding=\"utf-8\") as out:\n        pass\n";

    const wanted = "def g():\n    with (\n        open(src, \"r\", encoding=\"utf-8\") as inn,\n" ++
        "        open(dst, \"w\", encoding=\"utf-8\") as out,\n    ):\n        pass\n";

    try expect_formatted(&.{ .expected = wanted, .source = source });
}

test "a width counts the columns a value spells" {
    const held = "\u{df}\u{e0}\u{e1}\u{e2}\u{e3}\u{e4}\u{e5}\u{e6}\u{e7}\u{e8}\u{e9}\u{ea}\\\n" ++
        "                    u{eb}\u{ec}\u{ed}\u{ee}\u{ef}\u{f0}\u{f1}\u{f2}\u{f3}\u{f4}\u{f5}" ++
        "\u{f6}\u{f8}\\\n" ++
        "                    u{f9}\u{fa}\u{fb}\u{fc}\u{fd}\u{fe}\u{ff}";

    const source = "x += \"" ++ held ++ "\"\n";

    try expect_formatted(&.{ .expected = source, .source = source });
}

test "a trailing comment settles the pair a value takes" {
    const atom = "def f():\n    extended_args_offset = 0" ++
        "  # Number of EXTENDED_ARG instructions preceding the current\n";

    const wanted = "def f():\n    extended_args_offset = (\n        0" ++
        "  # Number of EXTENDED_ARG instructions preceding the current\n    )\n";

    try expect_formatted(&.{ .expected = wanted, .source = atom });

    const held = "def f():\n    header_value_end_offset = match.start(1) + length - 1" ++
        "  # Last byte of the header xxxx\n";

    const parted_held = "def f():\n    header_value_end_offset = (\n" ++
        "        match.start(1) + length - 1\n" ++
        "    )  # Last byte of the header xxxx\n";

    try expect_formatted(&.{ .expected = parted_held, .source = held });
}

test "a pragma comment is no part of the width" {
    const source = "def loads(s: str, /, *, parse_float: ParseFloat = float)" ++
        " -> dict[str, Any]:  # noqa: C901\n    pass\n";

    try expect_formatted(&.{ .expected = source, .source = source });

    const plain = "y = some_function_named(argument_one, argument_two, argument_three, arg_four)" ++
        "  # a remark here\n";

    const wanted = "y = some_function_named(\n" ++
        "    argument_one, argument_two, argument_three, arg_four\n" ++
        ")  # a remark here\n";

    try expect_formatted(&.{ .expected = wanted, .source = plain });
}

test "a blank line inside a bracket is dropped" {
    try expect_formatted(&.{
        .expected = "x = [\n    1,\n    # note\n    2,\n]\n",
        .source = "x = [\n    1,\n    # note\n\n    2,\n]\n",
    });
}

test "a stub holds its blank only ahead of a definition" {
    try expect_formatted(&.{
        .expected = "class C:\n    def a(self) -> int: ...\n\n    x = 1\n",
        .source = "class C:\n    def a(self) -> int: ...\n    x = 1\n",
    });

    try expect_formatted(&.{
        .expected = "class D:\n    def a(self) -> int: ...\n    def b(self) -> str: ...\n",
        .source = "class D:\n    def a(self) -> int: ...\n    def b(self) -> str: ...\n",
    });
}

test "a parted list writes its separator ahead of a comment" {
    const long = "\"" ++ @as([77]u8, @splat('a')) ++ "\"";

    try expect_formatted(&.{
        .expected = "f(\n    " ++ long ++ ",\n    \"b\",  # note\n)\n",
        .source = "f(\n    " ++ long ++ ",\n    \"b\"  # note\n)\n",
    });
}

test "a lambda body takes the pair its width needs" {
    const source = "f(\n    \"a\",\n    b,\n    lambda name: name.isupper() and " ++
        "(name.startswith(\"SIG\")" ++
        " and not name.startswith(\"SIG_\")) or name.startswith(\"CTRL_\"),\n)\n";

    const wanted = "f(\n    \"a\",\n    b,\n    lambda name: (\n        name.isupper()\n" ++
        "        and (name.startswith(\"SIG\") and not name.startswith(\"SIG_\"))\n" ++
        "        or name.startswith(\"CTRL_\")\n    ),\n)\n";

    try expect_formatted(&.{ .expected = wanted, .source = source });

    try expect_formatted(&.{
        .expected = "g = lambda o: o.pk\n",
        .source = "g = lambda o: o.pk\n",
    });
}

test "a parenthesized lambda formats without an open group" {
    try expect_formatted(&.{ .expected = "q = lambda: g()\n", .source = "q = (lambda: g())\n" });
    try expect_formatted(&.{
        .expected = "q = lambda: \"xy\"  # c\n",
        .source = "q = (lambda: \"x\" \"y\")  # c\n",
    });

    try expect_formatted(&.{
        .expected = "if x:\n    q = lambda x: f(x) % x  # noqa: E731\n",
        .source = "if x:\n    q = (\n        lambda x: f(x) % x\n    )  # noqa: E731\n",
    });
}

test "a class head and an except clause drop a bare pair" {
    try expect_formatted(&.{
        .expected = "class A:\n    pass\n",
        .source = "class A():\n    pass\n",
    });

    try expect_formatted(&.{
        .expected = "class B(object):\n    pass\n",
        .source = "class B(object):\n    pass\n",
    });

    try expect_formatted(&.{
        .expected = "try:\n    pass\nexcept E:\n    pass\n",
        .source = "try:\n    pass\nexcept (E):\n    pass\n",
    });

    try expect_formatted(&.{
        .expected = "try:\n    pass\nexcept (F, G):\n    pass\n",
        .source = "try:\n    pass\nexcept (F, G):\n    pass\n",
    });
}

test "a bare tuple target takes the parentheses" {
    try expect_formatted(&.{ .expected = "(a,) = xs\n", .source = "a, = xs\n" });
    try expect_formatted(&.{ .expected = "b, c = xs\n", .source = "b, c = xs\n" });
    try expect_formatted(&.{ .expected = "(d,) = (e,) = xs\n", .source = "d, = e, = xs\n" });
    try expect_formatted(&.{
        .expected = "for (f,) in xs:\n    pass\n",
        .source = "for f, in xs:\n    pass\n",
    });
    try expect_formatted(&.{
        .expected = "for g, h in xs:\n    pass\n",
        .source = "for (g, h) in xs:\n    pass\n",
    });
    try expect_formatted(&.{
        .expected = "for (i,) in xs:\n    pass\n",
        .source = "for (i,) in xs:\n    pass\n",
    });
}

test "a redundant semicolon is dropped" {
    try expect_formatted(&.{ .expected = "a = 1\n", .source = "a = 1;\n" });
    try expect_formatted(&.{ .expected = "b = 2\nc = 3\n", .source = "b = 2; c = 3;\n" });
    try expect_formatted(&.{ .expected = "if x:\n    d = 4\n", .source = "if x:\n    d = 4;\n" });
}

test "a trailing comment closes the groups it stands past" {
    const source = "def f():\n    def g():\n        return (\n" ++
        "            value in cls._unhashables_  # both are lists\n" ++
        "            or value in cls._hashables_\n        )\n";

    try expect_formatted(&.{ .expected = source, .source = source });
}

test "a tripled body swaps its quote past an escaped one" {
    try expect_formatted(&.{
        .expected = "x = \"\"\"it\\'s\"\"\"\n",
        .source = "x = '''it\\'s'''",
    });

    try expect_formatted(&.{
        .expected = "x = \"\"\"q \" end\"\"\"\n",
        .source = "x = '''q \" end'''\n",
    });

    try expect_formatted(&.{ .expected = "x = '''ends \"'''\n", .source = "x = '''ends \"'''\n" });
}

test "a raw string swaps its quote past an escaped one" {
    try expect_formatted(&.{ .expected = "x = r\"a\\\"b\"\n", .source = "x = r'a\\\"b'" });
    try expect_formatted(&.{ .expected = "x = r'a\"b'\n", .source = "x = r'a\"b'\n" });
    try expect_formatted(&.{ .expected = "x = r'a\\\"b\"c'\n", .source = "x = r'a\\\"b\"c'" });
}

test "a power operand is read inside its own line" {
    try expect_formatted(&.{
        .expected = "l = l * f**n\nshapesize(l / 100.0)\n",
        .source = "l = l * f**n\nshapesize(l / 100.0)\n",
    });

    try expect_formatted(&.{ .expected = "x = f(a) ** 2\n", .source = "x = f(a) ** 2\n" });
    try expect_formatted(&.{ .expected = "g(a)\nx = b**2\n", .source = "g(a)\nx = b**2\n" });
}

test "a negated power closes its parentheses behind its whole operand" {
    try expect_formatted(&.{
        .expected = "x = -(a ** f\"{b}\")\n",
        .source = "x = -a ** f\"{b}\"\n",
    });

    try expect_formatted(&.{
        .expected = "x = -(a ** \"st\")\n",
        .source = "x = -a ** \"s\" \"t\"\n",
    });

    try expect_formatted(&.{
        .expected = "x = -(a**2) if c else d\n",
        .source = "x = -a ** 2 if c else d\n",
    });

    try expect_formatted(&.{
        .expected = "x = [-(a**2) for y in z]\n",
        .source = "x = [-a ** 2 for y in z]\n",
    });
    try expect_formatted(&.{
        .expected = "x = -(a**2)\ny = -(b**3)\n",
        .source = "x = -a ** 2\ny = -b ** 3\n",
    });
}

test "a negation parenthesizes only the power it holds directly" {
    try expect_formatted(&.{
        .expected = "x = not a**2 == b\n",
        .source = "x = not a ** 2 == b\n",
    });

    try expect_formatted(&.{ .expected = "x = not (a**2)\n", .source = "x = not a ** 2\n" });
    try expect_formatted(&.{ .expected = "x = not -(a**2)\n", .source = "x = not -a ** 2\n" });
    try expect_formatted(&.{ .expected = "x = --(a**2)\n", .source = "x = - - a ** 2\n" });

    try expect_formatted(&.{
        .expected = "x = y is not a**2\n",
        .source = "x = y is not a ** 2\n",
    });

    try expect_formatted(&.{
        .expected = "x = -(a ** -(b**2))\n",
        .source = "x = -a ** -b ** 2\n",
    });
}

test "a power hugs only operands ruff calls simple" {
    try expect_formatted(&.{ .expected = "x = a**None\n", .source = "x = a ** None\n" });
    try expect_formatted(&.{ .expected = "x = a**~b\n", .source = "x = a ** ~b\n" });
    try expect_formatted(&.{ .expected = "x = await a ** 2\n", .source = "x = await a ** 2\n" });
    try expect_formatted(&.{ .expected = "x = a ** -(b**c)\n", .source = "x = a ** -b ** c\n" });
}

test "an assert message parenthesizes itself once the test has broken" {
    const head = "class C:\n    def f():\n" ++
        "        assert not (base_url or subdomain or url_scheme) or " ++
        "(base_url is not None) != bool(subdomain or url_scheme), ";

    const tested = "class C:\n    def f():\n" ++
        "        assert not (base_url or subdomain or url_scheme) or (\n" ++
        "            base_url is not None\n        ) != bool(subdomain or url_scheme), ";

    const message = "'Cannot pass \"subdomain\" or \"url_scheme\" with \"base_url\".'";
    const wrapped = "(\n            " ++ message ++ "\n        )\n";

    try expect_formatted(&.{ .expected = tested ++ wrapped, .source = head ++ message ++ "\n" });

    try expect_formatted(&.{
        .expected = tested ++ wrapped,
        .source = head ++ "(" ++ message ++ ")\n",
    });

    try expect_formatted(&.{ .expected = tested ++ "message\n", .source = head ++ "(message)\n" });

    try expect_formatted(&.{
        .expected = tested ++ "\"a b\"\n",
        .source = head ++ "(\"a \" \"b\")\n",
    });
}

test "an augmented assignment wraps its value and never the statement" {
    try expect_formatted(&.{
        .expected = "x <<= (\n" ++
            "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa,\n" ++
            "    bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb,\n" ++
            "    c,\n" ++
            ")\n",
        .source = "x <<= aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa, bbbbbbbbbbb" ++
            "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb, c\n",
    });

    try expect_formatted(&.{
        .expected = "x |= (\n" ++
            "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa\n" ++
            "    == bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n" ++
            ")\n",
        .source = "x |= aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa == bbbbbbb" ++
            "bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb\n",
    });
}

test "a for iterable takes optional parentheses when it holds an operator" {
    try expect_formatted(&.{
        .expected = "for x in (\n" ++
            "    aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
            "aaaa + bbbbbbbbbbbbbbbbbbbb\n" ++
            "):\n" ++
            "    pass\n",
        .source = "for x in aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa" ++
            "aaaaaaaaa + bbbbbbbbbbbbbbbbbbbb:\n" ++
            "    pass\n",
    });
}

test "a comment behind an operator breaks the rest of its segment" {
    try expect_formatted(&.{
        .expected = "v = (\n" ++
            "    \"a\"  # one\n" ++
            "    \"b\" +  # two\n" ++
            "    # three\n" ++
            "    f(k)\n" ++
            "    + \"c\"\n" ++
            ")\n",
        .source = "v = (\n" ++
            "    \"a\"  # one\n" ++
            "    \"b\" +  # two\n" ++
            "    # three\n" ++
            "    f(k) + \"c\"\n" ++
            ")\n",
    });
}

test "a replacement field spaces a power the way its statement would" {
    try expect_formatted(&.{
        .expected = "x = f\"{f(a, **k)}\"\n",
        .source = "x = f\"{f(a, **k)}\"\n",
    });

    try expect_formatted(&.{
        .expected = "x = f\"{ {**a, **b} }\"\n",
        .source = "x = f\"{ {**a, **b} }\"\n",
    });

    try expect_formatted(&.{
        .expected = "x = f\"{a ** f(b)}\"\n",
        .source = "x = f\"{a ** f(b)}\"\n",
    });

    try expect_formatted(&.{ .expected = "x = f\"{a**b}\"\n", .source = "x = f\"{a ** b}\"\n" });

    try expect_formatted(&.{
        .expected = "x = f\"{-(a**2)}\"\n",
        .source = "x = f\"{-a ** 2}\"\n",
    });

    try expect_formatted(&.{
        .expected = "x = f\"{not (a**2)}\"\n",
        .source = "x = f\"{not a ** 2}\"\n",
    });
}

test "a comment trailing a module docstring keeps its own gap" {
    try expect_formatted(&.{
        .expected = "\"\"\"Doc.\"\"\"\n# c\n\nx = 1\n",
        .source = "\"\"\"Doc.\"\"\"\n# c\n\nx = 1\n",
    });

    try expect_formatted(&.{
        .expected = "\"\"\"Doc.\"\"\"\n\n# c\nx = 1\n",
        .source = "\"\"\"Doc.\"\"\"\n# c\nx = 1\n",
    });

    try expect_formatted(&.{
        .expected = "\"\"\"Doc.\"\"\"\n# c\n\n# d\nx = 1\n",
        .source = "\"\"\"Doc.\"\"\"\n# c\n\n# d\nx = 1\n",
    });

    try expect_formatted(&.{
        .expected = "class C:\n    \"\"\"Doc.\"\"\"\n\n    # c\n\n    x = 1\n",
        .source = "class C:\n    \"\"\"Doc.\"\"\"\n    # c\n\n    x = 1\n",
    });
}

test "a quote preference reaches inside a replacement field" {
    try expect_formatted(&.{
        .expected = "x = f\"{c.__name__}({', '.join(v)})\"\n",
        .source = "x = f'{c.__name__}({\", \".join(v)})'\n",
    });

    try expect_formatted(&.{
        .expected = "x = f'a \"q\" {d[\"k\"]}'\n",
        .source = "x = f'a \"q\" {d[\'k\']}'\n",
    });
    try expect_formatted(&.{ .expected = "x = f\"{f'{y}'}\"\n", .source = "x = f'{f\"{y}\"}'\n" });

    try expect_formatted(&.{
        .expected = "x = f\"{y:{'w'}}\"\n",
        .source = "x = f'{y:{\"w\"}}'\n",
    });

    try expect_formatted(&.{
        .expected = "x = f\"{d['a']}{d['b']}\"\n",
        .source = "x = f'{d[\"a\"]}' f'{d[\"b\"]}'\n",
    });
}

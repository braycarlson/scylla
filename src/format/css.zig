const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Cursor = cursors.Cursor;
const FormatterError = @import("formatters.zig").FormatterError;
pub const Kind = @import("../syntax.zig").css.Kind;
const Options = @import("print.zig").Options;
const Span = @import("../stdx.zig").bounded.Span;
const Statement = cursors.Statement;
const Structure = @import("../syntax.zig").tree.Structure;
const Token = @import("../syntax.zig").Token;
const Tree = @import("../syntax.zig").tree.TreeType(Kind);
const brace = @import("brace.zig");
pub const cursors = @import("css/cursor.zig");
const is_name_byte = @import("../syntax.zig").css.expression.is_name_byte;
const padded = @import("text.zig").spaced;
const scan = @import("../text.zig").scan;
const walk = @import("walk.zig");

pub const Formatter = struct {
    inner: brace.Formatter,
    roles: ArrayType(u16),
    scratch: Buffer,
    source_ended: Buffer,
    staged: Buffer,
    tokens: ArrayType(Token),

    pub const Capacity = struct {
        element_count_max: u32,
        scratch_bytes_max: u32,
    };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Formatter {
        assert(capacity.element_count_max > 0);
        assert(capacity.scratch_bytes_max > 0);

        var inner = try brace.Formatter.init(gpa, .{
            .arena_bytes_max = capacity.scratch_bytes_max,
            .element_count_max = capacity.element_count_max,
        });

        errdefer inner.deinit(gpa);

        var roles = try ArrayType(u16).init(gpa, capacity.element_count_max);
        errdefer roles.deinit(gpa);

        var scratch = try Buffer.init(gpa, capacity.scratch_bytes_max);
        errdefer scratch.deinit(gpa);

        var source_ended = try Buffer.init(gpa, capacity.scratch_bytes_max);
        errdefer source_ended.deinit(gpa);

        var staged = try Buffer.init(gpa, capacity.scratch_bytes_max);
        errdefer staged.deinit(gpa);

        const tokens = try ArrayType(Token).init(gpa, capacity.element_count_max);

        return .{
            .inner = inner,
            .roles = roles,
            .scratch = scratch,
            .source_ended = source_ended,
            .staged = staged,
            .tokens = tokens,
        };
    }

    pub fn deinit(formatter: *Formatter, gpa: std.mem.Allocator) void {
        assert(formatter.scratch.capacity() == formatter.staged.capacity());
        assert(formatter.roles.count() <= formatter.roles.capacity());

        formatter.tokens.deinit(gpa);
        formatter.staged.deinit(gpa);
        formatter.source_ended.deinit(gpa);
        formatter.scratch.deinit(gpa);
        formatter.roles.deinit(gpa);
        formatter.inner.deinit(gpa);
        formatter.* = undefined;
    }

    pub fn end_source(formatter: *Formatter, source: []const u8) FormatterError![]const u8 {
        assert(escape_unfinished(source));
        assert(source.len < std.math.maxInt(u32));

        formatter.source_ended.clear();

        formatter.source_ended.push(source) catch return error.OutputExhausted;
        formatter.source_ended.push_byte('\n') catch return error.OutputExhausted;

        return formatter.source_ended.const_slice();
    }

    pub fn format(formatter: *Formatter, input: *const Input, out: *Buffer) FormatterError!void {
        assert(input.tokens.len == input.raw.len);
        assert(input.source.len <= std.math.maxInt(u32));

        if (broken(input)) return error.SourceInvalid;

        formatter.staging(input) catch return error.OutputExhausted;

        formatter.laying(input, out) catch {
            out.clear();

            return error.OutputExhausted;
        };

        assert(out.count() <= out.capacity());
    }

    pub fn range(
        formatter: *Formatter,
        input: *const Input,
        lines: walk.LineRange,
        out: *Buffer,
    ) FormatterError!Span {
        assert(lines.first <= lines.last);
        assert(input.tokens.len == input.raw.len);

        try formatter.format(input, out);

        return brace.span_of(out.const_slice(), lines) orelse error.SourceInvalid;
    }

    fn staging(formatter: *Formatter, input: *const Input) error{Overflow}!void {
        assert(input.tokens.len == input.raw.len);
        assert(input.source.len <= std.math.maxInt(u32));

        try brace.marked(Kind, input.tree, input.tokens, &formatter.roles);
        try formatter.retagging(input);

        const tokens = if (formatter.tokens.empty())
            input.tokens
        else
            formatter.tokens.const_slice();

        assert(tokens.len == input.tokens.len);

        try voided(input.source, tokens, formatter.roles.slice());

        const held: brace.Input = .{
            .added = &.{},
            .gives = &.{},
            .lists = &.{},
            .macros = &.{},
            .marks = &.{},
            .opaques = &.{},
            .options = input.options,
            .origin = &.{},
            .origins = &.{},
            .policy = policy,
            .roles = formatter.roles.const_slice(),
            .source = input.source,
            .tokens = tokens,
        };

        try formatter.inner.format(&held, &formatter.scratch);

        formatter.staged.clear();

        try normalized(formatter.scratch.const_slice(), &formatter.staged);

        assert(formatter.roles.count() == input.tokens.len);
    }

    fn retagging(formatter: *Formatter, input: *const Input) error{Overflow}!void {
        assert(input.tokens.len == input.raw.len);
        assert(input.tokens.len <= std.math.maxInt(u32));

        formatter.tokens.clear();

        try formatter.retagging_values(input);
        try formatter.retagging_escapes(input);
        try formatter.retagging_operators(input);

        var covered: u32 = 0;

        for (input.tree.slice()) |*node| {
            const prelude = compounding(input, node) orelse continue;
            if (prelude.to <= covered) continue;

            try formatter.retagging_comments(input, prelude);

            covered = prelude.to;
        }

        try formatter.retagging_front_matter(input);
    }

    fn retagging_comments(
        formatter: *Formatter,
        input: *const Input,
        prelude: Range,
    ) error{Overflow}!void {
        assert(prelude.from <= prelude.to);
        assert(prelude.to <= input.raw.len);

        var at = @max(prelude.from, 1);

        while (at < prelude.to) {
            const run = comment_run(input, at);

            if (run.tight) try formatter.retagging_run(input, .{ .from = at, .to = run.stop });

            at = @max(run.stop, at + 1);
        }
    }

    fn retagging_escapes(formatter: *Formatter, input: *const Input) error{Overflow}!void {
        assert(input.tokens.len == input.raw.len);
        assert(input.tokens.len <= std.math.maxInt(u32));

        for (input.tokens, 0..) |*token, index| {
            const position: u32 = @intCast(index);
            const breaks = escape_breaks(token.text(input.source));
            if (breaks == 0) continue;
            if (!escape_shed(input, position)) continue;

            try formatter.copying(input);

            formatter.tokens.slice()[position].length -= breaks;
        }
    }

    fn retagging_front_matter(formatter: *Formatter, input: *const Input) error{Overflow}!void {
        assert(input.tokens.len == input.raw.len);
        assert(input.tokens.len <= std.math.maxInt(u32));

        if (front_matter_of(input) == null) return;

        try formatter.copying(input);

        const first = &formatter.tokens.slice()[0];

        first.kind = .newline;
        first.length = 0;
    }

    fn retagging_operators(formatter: *Formatter, input: *const Input) error{Overflow}!void {
        assert(input.tokens.len == input.raw.len);
        assert(input.tokens.len <= std.math.maxInt(u32));

        for (input.raw, 0..) |kind, index| {
            const compares = kind == .greater or kind == .less;
            if (!compares) continue;

            const position: u32 = @intCast(index);
            const last = operator_parted(input, position) orelse continue;
            const end = input.tokens[last].end();

            try formatter.copying(input);

            const tokens = formatter.tokens.slice();

            tokens[position].length = end - tokens[position].offset;

            for (tokens[position + 1 .. last + 1]) |*token| {
                token.kind = .newline;
                token.length = 0;
            }
        }
    }

    fn retagging_run(
        formatter: *Formatter,
        input: *const Input,
        run: Range,
    ) error{Overflow}!void {
        assert(run.from < run.to);
        assert(run.to <= input.raw.len);

        for (run.from..run.to) |position| {
            assert(input.raw[position] == .comment);

            try formatter.retag(input, @intCast(position), .identifier);
        }
    }

    fn retagging_values(formatter: *Formatter, input: *const Input) error{Overflow}!void {
        assert(input.tokens.len == input.raw.len);
        assert(formatter.tokens.empty());

        var depth: u32 = 0;

        for (input.raw, 0..) |kind, index| {
            const position: u32 = @intCast(index);

            switch (kind) {
                .bracket_close, .paren_close => depth -|= 1,
                .bracket_open, .paren_open => depth += 1,
                .comment => {
                    if (comment_leads(input, .{ .depth = depth, .from = position })) |stop| {
                        try formatter.retagging_run(input, .{ .from = position, .to = stop });
                    }
                },
                else => {},
            }

            if (depth == 0) continue;

            switch (kind) {
                .brace_close => {
                    depth -= 1;

                    try formatter.retag(input, position, .{ .punctuation = .paren_close });
                },
                .brace_open => {
                    depth += 1;

                    try formatter.retag(input, position, .{ .punctuation = .paren_open });
                },
                .semicolon => try formatter.retag(input, position, .{ .punctuation = .comma }),
                else => {},
            }
        }
    }

    fn retag(
        formatter: *Formatter,
        input: *const Input,
        position: u32,
        kind: Token.Kind,
    ) error{Overflow}!void {
        assert(position < input.tokens.len);
        assert(kind != .comment);

        try formatter.copying(input);

        formatter.tokens.slice()[position].kind = kind;
    }

    fn copying(formatter: *Formatter, input: *const Input) error{Overflow}!void {
        assert(input.tokens.len > 0);
        assert(input.tokens.len == input.raw.len);

        if (!formatter.tokens.empty()) return;
        if (input.tokens.len > formatter.tokens.capacity()) return error.Overflow;

        formatter.tokens.push_slice(input.tokens);

        assert(formatter.tokens.count() == input.tokens.len);
    }

    fn laying(formatter: *Formatter, input: *const Input, out: *Buffer) error{Overflow}!void {
        assert(input.source.len <= std.math.maxInt(u32));
        assert(input.options.line_width > 0);

        out.clear();

        const front_matter = front_matter_of(input);
        if (front_matter) |held| try fronted(input.source, held, out);

        const is_whole = front_matter != null and formatter.staged.empty();
        if (is_whole) return;
        if (front_matter != null) try out.push_byte('\n');

        try laid(formatter.staged.const_slice(), input.options, out);

        if (front_matter != null) return;
        if (!std.mem.startsWith(u8, input.source, scan.byte_order_mark)) return;

        formatter.scratch.clear();

        try formatter.scratch.push(out.const_slice());

        out.clear();

        const bom_input: BomInput = .{
            .laid_text = formatter.scratch.const_slice(),
            .source = input.source,
        };

        try bommed(&bom_input, input.options, out);
    }
};

pub const Input = struct {
    options: Options,
    outcome: Structure,
    raw: []const Kind,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
};

const ArgumentBounds = struct {
    indent: u32,
    lead: u32,
    width: u32,
};

const Blocks = struct {
    declares: std.bit_set.Static(brace.nest_depth_max),
    depth: u32,
    head: ?u32,
    stray: ?u32,

    fn closes(blocks: *Blocks) void {
        assert(blocks.depth <= brace.nest_depth_max);
        assert(blocks.stray == null);

        blocks.depth -|= 1;
        blocks.head = null;
    }

    fn declaring(blocks: *const Blocks) bool {
        assert(blocks.depth <= brace.nest_depth_max);

        if (blocks.depth == 0) return false;
        return blocks.declares.isSet(blocks.depth - 1);
    }

    fn opens(blocks: *Blocks, declares: bool) error{Overflow}!void {
        assert(blocks.depth <= brace.nest_depth_max);
        assert(blocks.stray == null);

        if (blocks.depth == brace.nest_depth_max) return error.Overflow;

        blocks.declares.setValue(blocks.depth, declares);
        blocks.depth += 1;
        blocks.head = null;
    }
};

const BomInput = struct {
    laid_text: []const u8,
    source: []const u8,
};

const Call = struct {
    arguments: []const u8,
    indent: u32,
    kind: CallKind,
    offset: u32,
    rest: []const u8,
    rider: []const u8,
    spill: ?Spill,
    value: ?[]const u8,
};

const CallKind = enum {
    branches,
    commas,
    glued,
    operators,
};

const Comment = struct {
    end: u32,
    gap: Gap,
    start: u32,
};

const CommentRun = struct {
    stop: u32,
    tight: bool,
};

const CompoundPart = enum {
    joint,
    outside,
    word,
};

const Digits = struct {
    end: u32,
    fraction: u32,
    whole: u32,
};

const Entry = struct {
    custom: bool,
    listed: bool,
    wide: bool,
};

const Fill = struct {
    indent: u32,
    level: u32,
    owed: u32,
    width: u32,
};

const FitBounds = struct {
    owed: u32,
    width: u32,
};

const Frames = struct {
    depth: u32,
    level: u32,

    fn follows(frames: *Frames, code: []const u8, statement: *const Statement) void {
        assert(statement.last == code.len);
        assert(frames.level <= frames.depth);

        if (statement.form == .closer) {
            frames.depth -|= 1;

            if (frames.depth < frames.level) frames.level = 0;
        }

        if (!statement.opens(code)) return;

        frames.depth += 1;

        if (frames.level > 0) return;
        if (statement.form != .rule) return;

        const name = code[statement.first + 1 .. cursors.name_end(code, statement.first + 1)];

        if (std.ascii.eqlIgnoreCase(unprefixed(name), "keyframes")) frames.level = frames.depth;
    }

    fn holds(frames: *const Frames, statement: *const Statement) bool {
        assert(frames.level <= frames.depth);
        assert(statement.first < statement.last);

        if (frames.level == 0) return false;
        if (statement.form != .selector) return false;
        return frames.depth == frames.level;
    }
};

const Gap = enum {
    empty,
    soft,
    space,
};

const ImportClauses = struct {
    count: u32,
    has_media: bool,
    parts: [4][]const u8,
};

const Item = struct {
    body: []const u8,
    stop: u32,
    tail: []const u8,

    fn at(value: []const u8, from: u32) Item {
        assert(from < value.len);
        assert(value.len <= std.math.maxInt(u32));

        const comma = cursors.top_level(value, from, ',') orelse {
            return .{ .body = value[from..], .stop = extent(value), .tail = "" };
        };

        var stop = comma + 1;

        for (comma..value.len) |_| {
            const next = skipped(value, stop);
            if (!cursors.opens_a_comment(value, next)) break;

            stop = cursors.comment_stop(value, next);
        }

        assert(stop > from);

        return .{ .body = value[from..comma], .stop = stop, .tail = value[comma..stop] };
    }
};

const Layout = struct {
    indent: u32,
    trailed: u32,
    width: u32,
};

const Marked = struct {
    comment_count: u32,
    flat: ?u32,
    literal: ?u32,
    selector: []const u8,
    selector_start: u32,
    tail: u32,
};

const Matched = union(enum) {
    nested: Pseudo,
    written,
};

const Nested = struct {
    found: Parens,
    glued: bool,
    indent: u32,
    part: []const u8,
};

const NodePosition = struct {
    node: u32,
    position: u32,
};

const Parens = struct {
    close: u32,
    open: u32,
};

const Pseudo = struct {
    arguments: []const u8,
    counted: bool,
    level: u32,
    offset: u32,
    rest: []const u8,
    tail: u32,
};

const PseudoBounds = struct {
    indent: u32,
    tail: u32,
    width: u32,
};

const PseudoFrame = struct {
    level: u32,
    tail: u32,
};

const Range = struct {
    from: u32,
    to: u32,
};

const Reading = struct {
    bare: bool,
    brackets: u32,
    branches: std.bit_set.Static(frame_depth_max),
    comma: ?u32,
    conditions: std.bit_set.Static(frame_depth_max),
    depth: u32,
    gapped: bool,
    previous: u8,
    ruled: bool,
    selected: u32,
    urled: u32,
    valued: bool,

    fn branching(reading: *const Reading) bool {
        assert(reading.depth <= frame_depth_max);
        assert(reading.brackets <= reading.depth);

        if (reading.depth == 0) return false;
        return reading.branches.isSet(reading.depth - 1);
    }

    fn conditional(reading: *const Reading) bool {
        assert(reading.depth <= frame_depth_max);
        assert(reading.selected <= reading.depth);

        if (reading.depth == 0) return false;
        return reading.conditions.isSet(reading.depth - 1);
    }

    fn conditioned(reading: *Reading, holds: bool) void {
        assert(reading.branching());
        assert(reading.depth > 0);

        reading.conditions.setValue(reading.depth - 1, holds);
    }

    fn closed(reading: *Reading, byte: u8) void {
        assert(reading.depth <= frame_depth_max);
        assert(byte == ')' or byte == ']' or byte == '}');

        if (byte == ']') reading.brackets -|= 1;

        reading.depth -|= 1;
        reading.brackets = @min(reading.brackets, reading.depth);

        if (reading.depth < reading.selected) reading.selected = 0;
        if (reading.depth < reading.urled) reading.urled = 0;
    }

    fn opened(reading: *Reading, code: []const u8, at: u32) error{Overflow}!void {
        assert(at < code.len);
        assert(code[at] == '(' or code[at] == '[' or code[at] == '{');

        if (reading.depth == frame_depth_max) return error.Overflow;

        const word = if (code[at] == '(') code[word_start(code, at)..at] else "";
        const branches = std.ascii.eqlIgnoreCase(word, "if");
        const holds = branches or reading.conditional();

        reading.branches.setValue(reading.depth, branches);
        reading.conditions.setValue(reading.depth, holds);
        reading.depth += 1;

        if (code[at] == '[') reading.brackets += 1;
        if (reading.selected > 0) return;
        if (!std.ascii.eqlIgnoreCase(word, "selector")) return;

        const selects = holds or reading.ruled;
        if (selects) reading.selected = reading.depth;
    }

    fn tracked(reading: *Reading, code: []const u8, at: u32) error{Overflow}!void {
        assert(at < code.len);
        assert(reading.brackets <= reading.depth);

        switch (code[at]) {
            '(', '[' => return reading.opened(code, at),
            ')', ']' => return reading.closed(code[at]),
            '{', '}' => {},
            else => return,
        }

        if (reading.depth == 0) return;
        if (code[at] == '{') return reading.opened(code, at);

        reading.closed(code[at]);
    }
};

const Selecting = struct {
    joins: bool,
    level: u32,
    nested: bool,
    opened: u32,
    paired: bool,
    tail: []const u8,
    width: u32,
};

const Spill = struct {
    indent: u32,
    kind: SpillKind,
    level: u32,
    offset: u32,
    owed: u32,
    part: []const u8,
    split: bool,

    fn glued(part: []const u8, options: struct { indent: u32, owed: u32 }) Spill {
        assert(part.len <= std.math.maxInt(u32));
        assert(options.owed <= std.math.maxInt(u32) - part.len);
        assert(options.indent < std.math.maxInt(u32));

        return .{
            .indent = options.indent,
            .kind = .glued,
            .level = options.indent,
            .offset = 0,
            .owed = options.owed,
            .part = part,
            .split = false,
        };
    }

    fn listed(part: []const u8, indent: u32) Spill {
        assert(part.len > 0);
        assert(indent < std.math.maxInt(u32));

        return .{
            .indent = indent,
            .kind = .listed,
            .level = indent,
            .offset = 0,
            .owed = 0,
            .part = part,
            .split = false,
        };
    }

    fn spaced(part: []const u8, options: struct { indent: u32, owed: u32 }) Spill {
        assert(part.len <= std.math.maxInt(u32));
        assert(options.owed <= 2);
        assert(options.indent < std.math.maxInt(u32) - 4);

        const separated = part.len > 0 and piece_end(part, 0) < part.len;

        return .{
            .indent = options.indent + 4,
            .kind = .spaced,
            .level = if (separated) options.indent + 4 else options.indent,
            .offset = 0,
            .owed = if (separated) 0 else options.owed,
            .part = part,
            .split = false,
        };
    }
};

const SpillKind = enum {
    glued,
    listed,
    spaced,
};

const Stating = struct {
    clauses: bool,
    code: []const u8,
    framed: bool,
    scoped: bool,
    statement: *const Statement,
};

const Step = union(enum) {
    advanced,
    finished,
    nested: Nested,
};

const StepContext = struct {
    depth: u32,
    width: u32,
};

const Stop = struct {
    at: u32,
    comma: bool,
};

const Tally = struct {
    count: u32,
    size: u32,
};

const compound_words = [_][]const u8{
    "custom-selector",
    "import",
    "layer",
    "page",
    "scope",
};

const frame_depth_max: u32 = brace.nest_depth_max;

const frame_words = [_][]const u8{
    "from",
    "to",
};

const group_words = [_][]const u8{
    "container",
    "document",
    "font-feature-values",
    "keyframes",
    "layer",
    "media",
    "scope",
    "starting-style",
    "supports",
};

const layer_fill_max: u32 = 12;

const nth_values = [_][]const u8{
    "even",
    "odd",
};

const nth_words = [_][]const u8{
    "nth-child",
    "nth-col",
    "nth-last-child",
    "nth-last-col",
    "nth-last-of-type",
    "nth-of-type",
};

const pseudo_words = [_][]const u8{
    "-moz-any",
    "-webkit-any",
    "active-view-transition-type",
    "current",
    "dir",
    "has",
    "host",
    "host-context",
    "is",
    "lang",
    "matches",
    "not",
    "state",
    "where",
};

const unit_words = [_][]const u8{
    "cap",
    "ch",
    "cm",
    "cqb",
    "cqh",
    "cqi",
    "cqmax",
    "cqmin",
    "cqw",
    "deg",
    "dpcm",
    "dpi",
    "dppx",
    "dvb",
    "dvh",
    "dvi",
    "dvmax",
    "dvmin",
    "dvw",
    "em",
    "ex",
    "fr",
    "grad",
    "hz",
    "ic",
    "in",
    "khz",
    "lh",
    "lvb",
    "lvh",
    "lvi",
    "lvmax",
    "lvmin",
    "lvw",
    "mm",
    "ms",
    "pc",
    "pt",
    "px",
    "q",
    "rad",
    "rcap",
    "rch",
    "rem",
    "rex",
    "ric",
    "rlh",
    "s",
    "svb",
    "svh",
    "svi",
    "svmax",
    "svmin",
    "svw",
    "turn",
    "vb",
    "vh",
    "vi",
    "vmax",
    "vmin",
    "vw",
    "x",
};

const rule_words = [_][]const u8{
    "charset",
    "color-profile",
    "container",
    "counter-style",
    "document",
    "font-face",
    "font-feature-values",
    "font-palette-values",
    "import",
    "keyframes",
    "layer",
    "media",
    "namespace",
    "page",
    "position-try",
    "property",
    "scope",
    "starting-style",
    "styleset",
    "supports",
    "view-transition",
};

pub const policy: brace.Policy = .{
    .angle_calls = false,
    .angle_spreads = false,
    .angle_objects = false,
    .angle_types = false,
    .arrow_bodies = false,
    .arrow_commas = false,
    .arrow_parens = false,
    .assign_groups = false,
    .assign_lines = false,
    .assign_values = false,
    .chain_simples = false,
    .chain_groups = false,
    .binary_lines = false,
    .binary_parts = false,
    .binder_words = &.{},
    .body_owns = false,
    .body_settles = false,
    .body_parts = false,
    .body_words = &.{},
    .brace_continues = false,
    .brace_leads = true,
    .brace_levels = false,
    .brace_parts = true,
    .brace_spaces = false,
    .callee_marks = &.{},
    .callee_words = &.{},
    .clause_heads = &.{},
    .clause_lines = false,
    .clause_words = &.{},
    .colon_continues = false,
    .comma_adds = false,
    .comma_continues = false,
    .comma_drops = false,
    .comma_joins = false,
    .comment_opens = false,
    .comment_spaces = false,
    .comment_suffix = false,
    .compose_parts = false,
    .construct_words = &.{},
    .continue_words = &.{},
    .declare_lines = false,
    .declaration_words = &.{},
    .decorators = false,
    .empty_follows = &.{},
    .empty_semis = false,
    .empty_words = &.{},
    .escape_spaces = true,
    .fill_reserve = 1,
    .follow_words = &.{},
    .group_words = &.{},
    .head_stops = &.{},
    .header_lines = false,
    .header_parens = false,
    .header_words = &.{},
    .heritage_parts = false,
    .hole_spaces = false,
    .hug_lasts = false,
    .hug_soles = false,
    .inline_comments = false,
    .inline_layout = false,
    .key_numbers = false,
    .key_quotes = false,
    .key_words = &.{},
    .keyword_gaps = false,
    .lead_words = &.{"/**"},
    .list_groups = false,
    .list_leads = &.{},
    .list_spreads = false,
    .list_words = &.{},
    .member_words = &.{},
    .number_forms = false,
    .object_words = &.{},
    .operand_words = &.{},
    .operator_words = &.{},
    .parameter_words = &.{},
    .prefix_words = &.{ "#", "$", "--", "@" },
    .printed_gaps = false,
    .regex_flags = false,
    .sequence_lines = false,
    .sequence_stops = &.{},
    .return_parens = false,
    .rest_binds = false,
    .slice_colons = true,
    .source_gaps = true,
    .source_values = &.{
        "grid",
        "grid-template",
        "grid-template-areas",
        "grid-template-columns",
        "grid-template-rows",
    },
    .spaced_words = &.{"/"},
    .spread_blanks = false,
    .spread_owns = false,
    .spread_values = false,
    .string_quotes = false,
    .template_spans = false,
    .template_units = false,
    .ternary_colon = false,
    .ternary_levels = false,
    .ternary_parts = false,
    .test_joins = false,
    .tight_from_source = &.{ "*", "+", "-", ">", "~" },
    .type_leads = &.{},
    .type_words = &.{},
    .unary_words = &.{"-"},
    .union_parts = false,
    .units = true,
    .width_lists = false,
    .wrap_words = &.{},
    .value_cap = 12,
    .value_words = &.{},
    .verbatim_words = &.{"url"},
};

pub fn escape_unfinished(source: []const u8) bool {
    assert(source.len <= std.math.maxInt(u32));

    const kept = std.mem.trimEnd(u8, source, "\\");

    if (kept.len > 0) assert(kept[kept.len - 1] != '\\');

    return (source.len - kept.len) % 2 == 1;
}

fn broken(input: *const Input) bool {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    if (input.outcome != .complete) return true;
    if (input.tree.diagnostic_slice().len > 0) return true;

    for (input.raw) |kind| {
        if (kind == .error_token) return true;
    }

    for (input.tree.slice()) |node| {
        if (node.kind == .error_node) return true;
    }

    if (!brace.closed(input.source, input.tokens, .{ .nests = false, .raw = false })) return true;
    if (!brace.balanced(input.source, input.tokens)) return true;
    if (slashes_doubled(input)) return true;
    if (separated_value(input)) return true;
    return slash_led(input);
}

fn front_matter_of(input: *const Input) ?Span {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    if (input.tokens.len == 0) return null;
    if (input.raw[0] != .comment) return null;

    const first = input.tokens[0];
    const end = scan.front_matter_end(input.source, first.offset) orelse return null;

    assert(end == first.end());

    return first.span();
}

fn fronted(source: []const u8, front_matter: Span, out: *Buffer) error{Overflow}!void {
    assert(out.empty());
    assert(front_matter.end() <= source.len);

    try out.push(source[0..front_matter.end()]);

    _ = out.line_endings_unify(front_matter.offset);

    try out.push_byte('\n');
}

fn comment_leads(input: *const Input, bounds: struct { depth: u32, from: u32 }) ?u32 {
    assert(bounds.from < input.raw.len);
    assert(input.raw[bounds.from] == .comment);

    if (bounds.from == 0) return null;

    const leads = switch (input.raw[bounds.from - 1]) {
        .comma, .paren_open => true,
        .semicolon => bounds.depth > 0,
        else => false,
    };

    if (!leads) return null;

    for (input.raw[bounds.from..], bounds.from..) |kind, position| {
        const gap = input.source[input.tokens[position - 1].end()..input.tokens[position].offset];
        if (std.mem.findAny(u8, gap, "\n\x0c\r") != null) return null;

        switch (kind) {
            .comment => {},
            .brace_close, .bracket_close, .comma, .paren_close, .semicolon => return null,
            else => return @intCast(position),
        }
    }

    return null;
}

fn comment_run(input: *const Input, from: u32) CommentRun {
    assert(from > 0);
    assert(from < input.raw.len);

    const stop = comments_past(input, .{ .from = from, .to = @intCast(input.raw.len) });
    const loose: CommentRun = .{ .stop = stop, .tight = false };
    if (stop == from) return loose;
    if (stop == input.raw.len) return loose;

    const opened = switch (input.raw[from - 1]) {
        .bracket_open, .paren_open => true,
        else => false,
    };

    const held = compound_part(input.raw[from - 1]);
    const next = compound_part(input.raw[stop]);
    const inside = opened or (held != .outside and next != .outside);
    const jointed = held == .joint or next == .joint;
    const touching = comments_touch(input, .{ .from = from, .to = stop });

    return .{ .stop = stop, .tight = inside and jointed and touching };
}

fn comments_past(input: *const Input, range: Range) u32 {
    assert(range.from <= range.to);
    assert(range.to <= input.raw.len);

    for (input.raw[range.from..range.to], range.from..) |kind, position| {
        if (kind != .comment) return @intCast(position);
    }

    return range.to;
}

fn comments_touch(input: *const Input, run: Range) bool {
    assert(run.from > 0);
    assert(run.from < run.to);
    assert(run.to < input.raw.len);

    const first = switch (input.raw[run.from - 1]) {
        .bracket_open, .paren_open => run.from + 1,
        else => run.from,
    };

    const last = switch (input.raw[run.to]) {
        .bracket_close, .paren_close => run.to,
        else => run.to + 1,
    };

    for (first..last) |position| {
        if (input.tokens[position - 1].end() < input.tokens[position].offset) return false;
    }

    return true;
}

fn compound_part(kind: Kind) CompoundPart {
    assert(kind.is_token());

    return switch (kind) {
        .ampersand,
        .bar_equal,
        .bracket_close,
        .bracket_open,
        .caret_equal,
        .colon,
        .colon_colon,
        .dollar_equal,
        .dot,
        .equal,
        .hash,
        .paren_open,
        .pipe,
        .star,
        .star_equal,
        .tilde_equal,
        => .joint,
        .identifier, .paren_close, .text => .word,
        else => .outside,
    };
}

fn compounding(input: *const Input, node: *const Tree.Node) ?Range {
    assert(node.token_start <= node.token_end);
    assert(input.tokens.len == input.raw.len);

    switch (node.kind) {
        .at_rule, .import_statement => {},
        .selector_query, .selectors => return .{ .from = node.token_start, .to = node.token_end },
        else => return null,
    }

    const name = node.token_start + 1;
    if (name >= node.token_end) return null;

    const word = input.tokens[name].text(input.source);
    if (!word_in_folded(&compound_words, word)) return null;

    var stop = name;

    while (stop < node.token_end) : (stop += 1) {
        const ends = input.raw[stop] == .brace_open or input.raw[stop] == .semicolon;
        if (ends) break;
    }

    const named: Range = .{ .from = name + 1, .to = @max(stop, name + 1) };
    const prelude: Range = .{ .from = comments_past(input, named), .to = named.to };
    if (std.ascii.eqlIgnoreCase(word, "import")) return layer_named(input, prelude);
    return prelude;
}

fn layer_named(input: *const Input, prelude: Range) ?Range {
    assert(prelude.from > 0);
    assert(prelude.from <= prelude.to);
    assert(prelude.to <= input.raw.len);

    const raw = input.raw[0..prelude.to];
    var held = prelude.from;

    for (prelude.from..prelude.to) |_| {
        const found = std.mem.findScalarPos(Kind, raw, held, .paren_open) orelse return null;
        const open: u32 = @intCast(found);
        const word = input.tokens[open - 1].text(input.source);

        if (std.ascii.eqlIgnoreCase(word, "layer")) {
            const close = std.mem.findScalarPos(Kind, raw, open, .paren_close) orelse return null;
            return .{ .from = open, .to = @intCast(close) };
        }

        held = open + 1;
    }

    return null;
}

fn escape_breaks(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    const kept = std.mem.trimEnd(u8, text, "\n\x0c\r");

    assert(kept.len <= text.len);

    return @intCast(text.len - kept.len);
}

fn escape_shed(input: *const Input, position: u32) bool {
    assert(position < input.tokens.len);
    assert(input.tokens.len == input.raw.len);

    const next = position + 1;
    if (next == input.tokens.len) return true;

    const touching = input.tokens[position].end() == input.tokens[next].offset;

    return switch (input.raw[next]) {
        .brace_close, .bracket_close, .comma, .paren_close, .semicolon => true,
        .bar_equal,
        .caret_equal,
        .colon,
        .dollar_equal,
        .equal,
        .paren_open,
        .star_equal,
        .tilde_equal,
        => touching,
        .comment => comments_close(input, next),
        else => false,
    };
}

fn comments_close(input: *const Input, from: u32) bool {
    assert(from < input.raw.len);
    assert(input.raw[from] == .comment);

    for (input.raw[from..]) |kind| {
        if (kind != .comment) return kind == .brace_close;
    }

    return true;
}

fn operator_parted(input: *const Input, position: u32) ?u32 {
    assert(position < input.raw.len);
    assert(input.raw[position] == .greater or input.raw[position] == .less);

    var at = position + 1;

    while (at < input.raw.len) : (at += 1) {
        if (input.tokens[at - 1].end() != input.tokens[at].offset) return null;
        if (input.raw[at] != .comment) break;
    }

    if (at == input.raw.len) return null;
    if (at == position + 1) return null;
    if (input.raw[at] != .equal) return null;

    assert(at > position + 1);

    return at;
}

fn separated_value(input: *const Input) bool {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    for (input.tree.slice()) |*node| {
        if (node.kind != .declaration) continue;
        if (separates(input, .{ .from = node.token_start, .to = node.token_end })) return true;
    }

    return false;
}

fn separates(input: *const Input, range: Range) bool {
    assert(range.from <= range.to);
    assert(range.to <= input.raw.len);

    var depth: u32 = 0;

    for (input.raw[range.from..range.to], range.from..) |kind, position| {
        const outer = depth;

        depth = switch (kind) {
            .brace_close, .bracket_close, .paren_close => depth -| 1,
            .brace_open, .bracket_open, .paren_open => depth + 1,
            else => depth,
        };

        if (outer > 0) continue;

        switch (kind) {
            .brace_close, .brace_open => return true,
            .semicolon => {
                if (position + 1 < range.to) return true;
            },
            else => {},
        }
    }

    return false;
}

fn slash_led(input: *const Input) bool {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    for (input.tree.slice()) |node| {
        if (node.kind != .plain_value) continue;
        if (node.token_start >= node.token_end) continue;
        if (input.raw[node.token_start] != .slash) continue;
        if (!within_url(input, node.token_start)) return true;
    }

    return false;
}

fn slashes_doubled(input: *const Input) bool {
    assert(input.tokens.len == input.raw.len);
    assert(input.source.len <= std.math.maxInt(u32));

    for (input.raw[0..input.raw.len -| 1], 0..) |kind, position| {
        if (kind != .slash) continue;
        if (input.raw[position + 1] != .slash) continue;
        if (input.tokens[position].end() != input.tokens[position + 1].offset) continue;
        if (!within_url(input, @intCast(position))) return true;
    }

    return false;
}

fn within_url(input: *const Input, position: u32) bool {
    assert(position < input.tokens.len);
    assert(input.tokens.len == input.raw.len);

    var node = innermost_of(input.tree, position) orelse return false;

    for (0..input.tree.count()) |_| {
        const held = input.tree.at(node);

        if (held.kind == .call_expression) {
            if (held.token_start < held.token_end) {
                const name = input.tokens[held.token_start].text(input.source);
                if (std.ascii.eqlIgnoreCase(name, "url")) return true;
            }
        }

        if (held.parent >= input.tree.count()) return false;

        node = held.parent;
    }

    return false;
}

fn innermost_of(tree: *const Tree, position: u32) ?u32 {
    if (tree.count() == 0) return null;
    assert(position < std.math.maxInt(u32));

    var node: u32 = 0;

    for (0..tree.count()) |_| {
        node = enclosing_child(tree, .{ .node = node, .position = position }) orelse break;
    }

    assert(node < tree.count());

    return node;
}

fn enclosing_child(tree: *const Tree, query: NodePosition) ?u32 {
    assert(query.node < tree.count());

    var child = tree.child_first_of(query.node);

    for (0..tree.count()) |_| {
        const held = child orelse return null;
        const span = tree.at(held);

        if (span.token_start <= query.position) {
            if (query.position < span.token_end) return held;
        }

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn voided(source: []const u8, tokens: []const Token, roles: []u16) error{Overflow}!void {
    assert(roles.len == tokens.len);
    assert(source.len <= std.math.maxInt(u32));

    var blocks: Blocks = .{ .declares = .empty, .depth = 0, .head = null, .stray = null };

    for (tokens, 0..) |*token, index| {
        const position: u32 = @intCast(index);

        if (token.kind == .comment) continue;
        if (token.kind == .newline) continue;

        const ends = token.is_punctuation(.semicolon);
        const opens = token.kind == .block_start;
        const closes = token.kind == .block_end;
        const parts = ends or opens or closes;

        if (!parts) {
            if (blocks.head == null) blocks.head = position;

            continue;
        }

        const empty = ends and blocks.head == null;

        if (empty) {
            if (blocks.depth > 0) blocks.stray = blocks.stray orelse position;

            continue;
        }

        const declares = blocks.declaring();

        if (blocks.stray) |first| {
            const drops = declares or closes;
            const stop = blocks.head orelse position;

            if (drops) voided_run(tokens, roles, .{ .from = first, .to = stop });

            blocks.stray = null;
        }

        if (opens) {
            const head = blocks.head orelse position;

            try blocks.opens(declares or takes_declarations(source[tokens[head].offset..]));
        } else if (closes) {
            blocks.closes();
        } else {
            blocks.head = null;
        }
    }
}

fn voided_run(tokens: []const Token, roles: []u16, run: Range) void {
    assert(run.from < run.to);
    assert(run.to <= tokens.len);
    assert(roles.len == tokens.len);

    for (run.from..run.to) |position| {
        if (tokens[position].is_punctuation(.semicolon)) roles[position] |= brace.role_void;
    }
}

fn takes_declarations(code: []const u8) bool {
    assert(code.len > 0);
    assert(code.len <= std.math.maxInt(u32));

    if (code[0] != '@') return true;

    return !word_in_folded(&group_words, unprefixed(code[1..cursors.name_end(code, 1)]));
}

fn normalized(bytes: []const u8, out: *Buffer) error{Overflow}!void {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(out.empty());

    var frames: Frames = .{ .depth = 0, .level = 0 };
    var offset: u32 = 0;

    for (0..bytes.len + 1) |_| {
        const statement = Statement.at(bytes, offset) orelse break;
        const code = bytes[0..statement.last];

        try out.push(bytes[offset..statement.first]);
        try stated(code, &statement, frames.holds(&statement), out);

        frames.follows(code, &statement);

        offset = statement.last;
    }

    try out.push(bytes[offset..]);
}

fn stated(
    code: []const u8,
    statement: *const Statement,
    framed: bool,
    out: *Buffer,
) error{Overflow}!void {
    assert(statement.first < statement.last);
    assert(statement.last == code.len);
    if (framed) assert(statement.form == .selector);

    const name = code[statement.first..];
    const raw = named_as(&.{ .code = name, .name = "@custom-selector" });
    const scoped = named_as(&.{ .code = name, .name = "@scope" });

    const known = switch (statement.form) {
        .rule => ruled(
            name[1..cursors.name_end(name, 1)],
        ) and !named_as(&.{ .code = name, .name = "@charset" }),
        .closer, .declaration, .selector => false,
    };

    const stating: Stating = .{
        .clauses = raw or (known and !scoped),
        .code = code,
        .framed = framed,
        .scoped = scoped,
        .statement = statement,
    };

    var reading: Reading = .{
        .bare = false,
        .brackets = 0,
        .branches = .empty,
        .comma = null,
        .conditions = .empty,
        .depth = 0,
        .gapped = true,
        .previous = 0,
        .ruled = statement.form == .rule,
        .selected = 0,
        .urled = 0,
        .valued = statement.form == .rule and !raw,
    };

    var offset = statement.first;

    while (offset < code.len) {
        const stop = try stepped(&stating, offset, &reading, out);

        assert(stop > offset);

        offset = stop;
    }

    assert(offset == code.len);
}

fn named_as(options: *const struct { code: []const u8, name: []const u8 }) bool {
    assert(options.name.len > 0);
    assert(options.code.len <= std.math.maxInt(u32));

    if (options.code.len < options.name.len) return false;
    if (!std.ascii.eqlIgnoreCase(options.code[0..options.name.len], options.name)) return false;
    if (options.code.len == options.name.len) return true;
    return !is_name_byte(options.code[options.name.len]);
}

fn stepped(
    stating: *const Stating,
    offset: u32,
    reading: *Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < stating.code.len);
    assert(reading.urled <= reading.depth);

    const byte = stating.code[offset];

    if (scan.is_ascii_whitespace(byte)) {
        const stop = try stepped_gap(stating, offset, reading, out);

        reading.gapped = true;

        return stop;
    }

    if (cursors.opens_a_comment(stating.code, offset)) {
        const stop = try stepped_comment(stating, offset, reading, out);

        reading.gapped = false;

        return stop;
    }

    reading.bare = false;
    reading.comma = null;

    const stop = try stepped_code(stating, offset, reading, out);

    reading.gapped = false;
    reading.previous = byte;

    return stop;
}

fn stepped_code(
    stating: *const Stating,
    offset: u32,
    reading: *Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < stating.code.len);
    assert(reading.urled <= reading.depth);

    const code = stating.code;
    const byte = code[offset];

    if (stating.clauses) {
        if (clause_opens(stating, offset, reading, out)) try out.push(" ");
    }

    if (byte == '\\') {
        const stop = @max(cursors.name_end(code, offset), offset + 1);

        assert(stop <= code.len);

        try out.push(code[offset..stop]);

        return stop;
    }

    if (cursors.is_quote(byte)) return quoted(code, offset, out);

    if (cursors.url_end(code, offset)) |stop| {
        try out.push("url");
        try out.push(code[offset + 3 .. stop]);

        return stop;
    }

    if (cursors.opens_a_url(code, offset)) {
        try reading.opened(code, offset + 3);
        try out.push("url(");

        reading.urled = reading.depth;

        return offset + 4;
    }

    if (offset == stating.statement.first) {
        const stop = if (byte == '@') try named_rule(code, offset, out) else offset;
        if (stop > offset) return stop;
    }

    const outer = reading.depth;

    try reading.tracked(code, offset);

    if (stating.framed) {
        const stop = try worded(code, offset, &frame_words, out);
        if (stop > offset) return stop;
    }

    const scopes = stating.scoped and @min(outer, reading.depth) == 0;
    const selects = stating.statement.form == .selector or reading.selected > 0;

    if (scopes) return stepped_scope(code, offset, reading, out);
    if (selects) return stepped_selector(code, offset, reading, out);
    return stepped_value(stating, offset, reading, out);
}

fn clause_opens(
    stating: *const Stating,
    offset: u32,
    reading: *const Reading,
    out: *const Buffer,
) bool {
    assert(offset < stating.code.len);
    assert(stating.clauses);
    assert(!out.empty() or offset == stating.statement.first);

    if (reading.gapped) return false;
    if (reading.depth > 0) return false;
    if (offset == stating.statement.first) return false;

    const byte = stating.code[offset];
    const names = is_name_byte(byte) or byte == '\\';
    const quotes = cursors.is_quote(byte);

    if (cursors.name_end(stating.code, stating.statement.first + 1) == offset) {
        return quotes or byte == '(' or byte == ':';
    }

    const held = out.const_slice()[out.count() - 1];
    const closed = held == ')' or cursors.is_quote(held);
    if (names) return closed;
    return quotes and (closed or is_name_byte(held));
}

fn worded(
    code: []const u8,
    offset: u32,
    words: []const []const u8,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < code.len);
    assert(words.len > 0);

    if (offset > 0) {
        if (is_name_byte(code[offset - 1])) return offset;
    }

    for (words) |word| {
        if (!named_as(&.{ .code = code[offset..], .name = word })) continue;

        try out.push(word);

        const stop = offset + extent(word);

        assert(stop <= code.len);

        return stop;
    }

    return offset;
}

fn stepped_comment(
    stating: *const Stating,
    offset: u32,
    reading: *const Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < stating.code.len);
    assert(reading.brackets <= reading.depth);

    const code = stating.code;
    const stop = cursors.comment_stop(code, offset);

    try out.push(code[offset..stop]);

    const leads = switch (reading.previous) {
        '(' => stating.statement.form != .selector and reading.selected == 0,
        ',', ';' => true,
        else => false,
    };

    if (!leads) return stop;

    const tight = switch (scan.byte_at(code, stop) orelse ' ') {
        ')', ',', ';', ']' => true,
        else => |next| scan.is_ascii_whitespace(next),
    };

    if (!tight) try out.push(" ");

    return stop;
}

fn stepped_gap(
    stating: *const Stating,
    offset: u32,
    reading: *Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < stating.code.len);
    assert(scan.is_ascii_whitespace(stating.code[offset]));

    const code = stating.code;
    const end = cursors.blank_end(code, offset);

    assert(end < code.len);

    const line = std.mem.findScalarLast(u8, code[offset..end], '\n') orelse {
        const gap = closed_up(stating, end, reading, out) orelse " ";

        try out.push(gap);

        return end;
    };

    const kept = stating.statement.kept and reading.depth == 0;

    if (kept) {
        const from = if (reading.bare) offset else offset + line;
        const gap = if (code[end] == '!') " " else code[from..end];

        try out.push(gap);

        reading.bare = cursors.opens_a_comment(code, end);

        return end;
    }

    try comma_moved(stating, reading, out);

    const lists = stating.statement.form == .selector and reading.depth == 0;
    const listed = lists and reading.previous == ',';

    const gap = if (listed)
        code[offset + line .. end]
    else
        gap_marked(stating, end, reading) orelse closed_up(stating, end, reading, out) orelse " ";

    try out.push(gap);

    if (cursors.opens_a_comment(code, end)) reading.bare = true;

    return end;
}

fn comma_moved(
    stating: *const Stating,
    reading: *Reading,
    out: *Buffer,
) error{Overflow}!void {
    assert(stating.statement.first < stating.code.len);
    assert(reading.brackets <= reading.depth);

    const comma = reading.comma orelse return;

    assert(comma > 0);
    assert(comma < out.count());

    reading.comma = null;

    if (reading.bare) return;
    if (out.count() == comma + 1) return;
    if (out.const_slice()[comma - 1] == '(') return;

    if (reading.depth == 0) {
        if (stating.statement.form == .declaration) return;
    }

    const delimiter = out.const_slice()[comma];

    try out.splice(.{ .length = 1, .offset = comma }, "");
    try out.push_byte(delimiter);
}

fn gap_marked(stating: *const Stating, at: u32, reading: *const Reading) ?[]const u8 {
    assert(at < stating.code.len);
    assert(reading.brackets <= reading.depth);

    if (stating.statement.form != .declaration) return null;
    if (stating.code[at] == ')') return null;
    if (reading.brackets > 0) return null;
    if (reading.urled > 0) return null;

    const last = scan.byte_at(stating.code, comments_end(stating.code, at)) == ')';

    const opens = switch (reading.previous) {
        '(', ',' => true,
        ':' => stating.statement.listed and reading.depth == 0,
        ';' => reading.branching() and !last,
        else => false,
    };

    if (!opens) return null;
    if (reading.bare) return &.{cursors.break_forced};
    if (!cursors.opens_a_comment(stating.code, at)) return null;

    const stop = cursors.comment_stop(stating.code, at);
    const after = cursors.blank_end(stating.code, stop);

    if (std.mem.findScalar(u8, stating.code[stop..after], '\n') != null) {
        return &.{cursors.break_forced};
    }

    if (reading.depth > 0) return null;
    if (reading.previous != ',') return null;
    return &.{cursors.break_soft};
}

fn closed_up(
    stating: *const Stating,
    at: u32,
    reading: *const Reading,
    out: *const Buffer,
) ?[]const u8 {
    assert(at < stating.code.len);
    assert(reading.brackets <= reading.depth);

    const vacant = reading.previous == ':' and reading.branching() and !reading.conditional();

    const closes = switch (stating.code[at]) {
        ')', ';' => !vacant,
        ',', ']' => true,
        ':' => names_a_value(stating, at, reading) or names_a_feature(stating, reading, out),
        else => false,
    };

    if (closes) return "";
    if (reading.previous == '\\') return null;

    const opened = std.mem.endsWith(u8, out.const_slice(), "(") or
        std.mem.endsWith(u8, out.const_slice(), "[");

    return if (opened) "" else null;
}

fn names_a_value(stating: *const Stating, at: u32, reading: *const Reading) bool {
    assert(at < stating.code.len);
    assert(stating.code[at] == ':');

    if (stating.statement.colon == at) return true;
    return reading.conditional() and reading.selected == 0;
}

fn names_a_feature(stating: *const Stating, reading: *const Reading, out: *const Buffer) bool {
    assert(stating.statement.first < stating.code.len);
    assert(reading.selected <= reading.depth);

    if (stating.statement.form != .rule) return false;
    if (stating.scoped) return false;
    if (reading.depth == 0) return false;
    if (reading.selected > 0) return false;
    return std.mem.endsWith(u8, out.const_slice(), "*/");
}

fn stepped_scope(
    code: []const u8,
    offset: u32,
    reading: *Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < code.len);
    assert(reading.brackets <= reading.depth);

    switch (code[offset]) {
        '(' => {
            reading.selected = reading.depth;

            try out.push(lead_of(reading));
            try out.push("(");
        },
        ')' => {
            const next = scan.byte_at(code, offset + 1) orelse ' ';

            try out.push(if (is_name_byte(next)) ") " else ")");
        },
        else => |byte| try out.push_byte(std.ascii.toLower(byte)),
    }

    return offset + 1;
}

fn stepped_selector(
    code: []const u8,
    offset: u32,
    reading: *Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < code.len);
    assert(reading.brackets <= reading.depth);

    const byte = code[offset];

    if (byte == '(') {
        const word = code[word_start(code, offset)..offset];

        if (pseudo_named(code, offset)) |name| out.patch(out.count() - extent(word), name);

        if (counts(code, offset)) {
            try out.push("(");

            const from = try comments_kept(code, offset + 1, out);
            const stop = if (from < code.len) try worded(code, from, &nth_values, out) else from;
            if (stop > from) return stop;
            return counted_at(code, from, out);
        }

        const names = reading.selected == reading.depth;
        const selects = names and std.ascii.eqlIgnoreCase(word, "selector");

        if (selects) out.patch(out.count() - extent(word), "selector");
    }

    if (reading.brackets > 0) {
        const stop = if (byte == '=') try attributed(code, offset, out) else offset;
        if (stop > offset) return stop;
    } else {
        const width = combinator_width(code[offset..]);

        if (width > 0) {
            try out.push(lead_of(reading));

            return combined(code, .{ .from = offset, .to = offset + width }, out);
        }
    }

    if (byte == ',') reading.comma = out.count();

    try out.push_byte(byte);

    return offset + 1;
}

fn combinator_width(code: []const u8) u32 {
    assert(code.len > 0);
    assert(code.len <= std.math.maxInt(u32));

    if (std.mem.startsWith(u8, code, "||")) return 2;

    const next = scan.byte_at(code, 1) orelse ' ';
    const assigns = next == '=';
    const signs = code[0] == '+' and std.ascii.isDigit(next);
    const joined = assigns or signs;

    return switch (code[0]) {
        '+', '>', '~' => if (joined) 0 else 1,
        else => 0,
    };
}

fn is_combinator(part: []const u8) bool {
    assert(part.len <= std.math.maxInt(u32));

    if (part.len == 0) return false;
    return combinator_width(part) == part.len;
}

fn combined(code: []const u8, range: Range, out: *Buffer) error{Overflow}!u32 {
    assert(range.from < range.to);
    assert(range.to <= code.len);

    try out.push(code[range.from..range.to]);

    const after = cursors.blank_end(code, range.to);

    const closed = switch (scan.byte_at(code, after) orelse ')') {
        ')', ',' => true,
        else => false,
    };

    if (!closed) try out.push(" ");

    return after;
}

fn stepped_value(
    stating: *const Stating,
    offset: u32,
    reading: *Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < stating.code.len);
    assert(reading.urled <= reading.depth);

    const code = stating.code;
    const byte = code[offset];

    switch (byte) {
        ',' => reading.comma = out.count(),
        ':' => {
            if (names_a_value(stating, offset, reading)) {
                return coloned(stating, offset, reading, out);
            }
        },
        ';' => {
            if (reading.branching()) return branch_closed(code, offset, reading, out);
        },
        '<', '=', '>' => {
            if (reading.conditional()) return compared(code, offset, reading, out);
        },
        else => {},
    }

    const reads = reading.valued and reading.urled == 0;
    const stop = if (reads) try stepped_term(code, offset, reading, out) else offset;
    if (stop > offset) return stop;

    try out.push_byte(byte);

    return offset + 1;
}

fn compared(
    code: []const u8,
    offset: u32,
    reading: *const Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < code.len);
    assert(reading.conditional());

    var stop = offset + 1;

    for (stop..code.len) |_| {
        if (!cursors.opens_a_comment(code, stop)) break;

        stop = cursors.comment_stop(code, stop);
    }

    const equals = scan.byte_at(code, stop) == '=';

    try out.push(lead_of(reading));

    return combined(code, .{ .from = offset, .to = if (equals) stop + 1 else offset + 1 }, out);
}

fn stepped_term(
    code: []const u8,
    offset: u32,
    reading: *const Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < code.len);
    assert(reading.valued);

    const assigns = scan.byte_at(code, offset + 1) == '=';

    switch (code[offset]) {
        '!' => return if (reading.depth == 0) importanted(code, offset, out) else offset,
        '#' => return coloured(code, offset, out),
        '*' => return if (assigns) offset else starred(code, offset, reading, out),
        else => {},
    }

    if (!opens_a_number(code, offset)) return offset;
    return numbered(code, offset, out);
}

fn coloned(
    stating: *const Stating,
    offset: u32,
    reading: *Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < stating.code.len);
    assert(stating.code[offset] == ':');

    if (stating.statement.colon == offset) reading.valued = true;

    const branches = reading.branching();

    if (branches) reading.conditioned(false);

    try out.push(":");

    const tight = switch (scan.byte_at(stating.code, offset + 1) orelse ' ') {
        ')', ';' => !branches,
        ':' => true,
        else => |next| scan.is_ascii_whitespace(next),
    };

    if (!tight) try out.push(" ");

    return offset + 1;
}

fn branch_closed(
    code: []const u8,
    offset: u32,
    reading: *Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < code.len);
    assert(code[offset] == ';');

    const valued = !reading.conditional();
    const last = scan.byte_at(code, comments_end(code, offset + 1)) == ')';
    const drops = valued and last;
    if (drops) return offset + 1;

    reading.conditioned(true);

    reading.comma = out.count();

    try out.push(";");

    return offset + 1;
}

fn starred(
    code: []const u8,
    offset: u32,
    reading: *const Reading,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(offset < code.len);
    assert(code[offset] == '*');

    const dashed = offset > 1 and code[offset - 1] == '-';
    const suffixes = dashed and is_name_byte(code[offset - 2]);
    const next = cursors.blank_end(code, offset + 1);

    const last = switch (scan.byte_at(code, next) orelse ';') {
        ')', ',', ';', ']', '}' => true,
        else => false,
    };

    const tight = suffixes or reading.previous == '[';

    if (!tight) try out.push(lead_of(reading));

    try out.push(if (last) "*" else "* ");

    assert(next > offset);

    return next;
}

fn lead_of(reading: *const Reading) []const u8 {
    assert(reading.brackets <= reading.depth);
    assert(reading.depth <= frame_depth_max);

    if (reading.gapped) return "";
    return if (reading.previous == '(') "" else " ";
}

fn comments_end(bytes: []const u8, from: u32) u32 {
    assert(from <= bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    var held = cursors.blank_end(bytes, from);

    for (from..bytes.len) |_| {
        if (!cursors.opens_a_comment(bytes, held)) break;

        held = cursors.blank_end(bytes, cursors.comment_stop(bytes, held));
    }

    assert(held >= from);
    assert(held <= bytes.len);

    return held;
}

fn laid(bytes: []const u8, options: Options, out: *Buffer) error{Overflow}!void {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(options.line_width > 0);

    var offset: u32 = 0;

    for (0..bytes.len + 1) |_| {
        const statement = Statement.at(bytes, offset) orelse break;

        try out.push(bytes[offset..statement.first]);
        try written(bytes, &statement, options.line_width, out);

        offset = statement.last;
    }

    try out.push(bytes[offset..]);
}

fn written(
    bytes: []const u8,
    statement: *const Statement,
    width: u32,
    out: *Buffer,
) error{Overflow}!void {
    assert(statement.first < statement.last);
    assert(statement.last <= bytes.len);
    assert(width > 0);

    const delimiter = bytes[statement.body..statement.last];
    const next = scan.byte_at(bytes, comments_end(bytes, statement.last));
    const closes = delimiter.len == 0 and next == '}' and statement.form != .closer;
    const noted = if (statement.opens(bytes)) 0 else comments_width(bytes, statement.last);

    const layout: Layout = .{
        .indent = statement.indent,
        .trailed = columns(delimiter) + @intFromBool(closes) + noted,
        .width = width,
    };

    switch (statement.form) {
        .closer => try out.push(bytes[statement.first..statement.body]),
        .declaration => try declaration(bytes, statement, &layout, out),
        .rule => try rule(bytes[statement.first..statement.body], &layout, out),
        .selector => return selector_list(bytes, statement, width, out),
    }

    try out.push(if (closes) ";" else delimiter);
}

fn comments_width(bytes: []const u8, from: u32) u32 {
    assert(from <= bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    const start = skipped(bytes, from);
    if (!cursors.opens_a_comment(bytes, start)) return 0;
    return columns(bytes[from..line_end(bytes, start)]);
}

fn rule(code: []const u8, layout: *const Layout, out: *Buffer) error{Overflow}!void {
    assert(code.len > 0);
    assert(code[0] == '@');
    assert(layout.width > 0);

    const wide = column_of(out) + columns(code) + layout.trailed > layout.width;
    const wraps = wide or breaks_line(code);

    if (wraps) {
        const name = code[1..cursors.name_end(code, 1)];

        if (std.ascii.eqlIgnoreCase(name, "media")) return queries(code, layout, out);

        if (std.ascii.eqlIgnoreCase(name, "import")) {
            const wrote = try import_wrapped(code, extent(name) + 1, layout, out);
            if (wrote) return;
        }
    }

    try out.push(code);
}

fn import_wrapped(
    code: []const u8,
    from: u32,
    layout: *const Layout,
    out: *Buffer,
) error{Overflow}!bool {
    assert(from <= code.len);
    assert(layout.width > 0);

    const clauses = import_clauses(code, from) orelse return false;
    if (clauses.count <= 1) return false;

    try out.push(clauses.parts[0]);

    for (1..clauses.count) |index| {
        const part = clauses.parts[index];
        const counted = part[0..cursors.code_end(part)];
        const wide = column_of(out) + 1 + columns(counted) > layout.width;
        const breaks = wide or breaks_line(clauses.parts[index - 1]);

        if (breaks) {
            try line_broken(layout.indent + 4, out);
        } else {
            try out.push(" ");
        }

        const media = clauses.has_media and index + 1 == clauses.count;

        if (media) {
            try queries(part, layout, out);
        } else {
            try out.push(part);
        }
    }

    return true;
}

fn import_clauses(code: []const u8, from: u32) ?ImportClauses {
    assert(from <= code.len);
    assert(code.len <= std.math.maxInt(u32));

    const start = comments_end(code, from);
    if (start >= code.len) return null;

    var clauses: ImportClauses = .{ .count = 1, .has_media = false, .parts = undefined };
    var cursor = import_url_end(code, start) orelse return null;

    clauses.parts[0] = code[0..cursor];

    for ([_][]const u8{ "layer", "supports" }) |keyword| {
        const next = cursors.blank_end(code, cursor);
        const probe = comments_end(code, next);

        const end = import_clause_end(probe, &.{
            .code = code,
            .keyword = keyword,
        }) orelse continue;

        clauses.parts[clauses.count] = code[next..end];
        clauses.count += 1;

        cursor = end;
    }

    const next = cursors.blank_end(code, cursor);

    if (comments_end(code, next) < code.len) {
        clauses.parts[clauses.count] = code[next..];
        clauses.count += 1;
        clauses.has_media = true;
    } else {
        const last = &clauses.parts[clauses.count - 1];

        last.* = code[cursor - last.len ..];
    }

    assert(clauses.count >= 1);
    assert(clauses.count <= clauses.parts.len);

    return clauses;
}

fn import_url_end(code: []const u8, start: u32) ?u32 {
    assert(start < code.len);
    assert(code.len <= std.math.maxInt(u32));

    if (cursors.is_quote(code[start])) return cursors.string_end(code, start);
    if (!cursors.opens_a_url(code, start)) return null;
    if (cursors.url_end(code, start)) |end| return end;

    const close = closing(code, start + 3) orelse return null;

    assert(close > start + 3);

    return close + 1;
}

fn import_clause_end(
    probe: u32,
    options: *const struct { code: []const u8, keyword: []const u8 },
) ?u32 {
    assert(probe <= options.code.len);
    assert(options.keyword.len > 0);

    if (!named_as(&.{ .code = options.code[probe..], .name = options.keyword })) return null;

    const after = probe + extent(options.keyword);

    if (scan.byte_at(options.code, after) == '(') {
        const close = closing(options.code, after) orelse return null;

        assert(close > after);

        return close + 1;
    }

    return if (std.mem.eql(u8, options.keyword, "layer")) after else null;
}

fn queries(list: []const u8, layout: *const Layout, out: *Buffer) error{Overflow}!void {
    assert(list.len > 0);
    assert(layout.width > 0);
    assert(layout.indent < std.math.maxInt(u32));

    var offset: u32 = 0;
    var split = false;

    while (offset < list.len) {
        const comma = cursors.top_level(list, offset, ',');
        const stop = if (comma) |at| at + 1 else extent(list);
        const part = list[offset..stop];

        if (offset > 0) {
            const counted = part[0..cursors.code_end(part)];
            const wide = column_of(out) + 1 + columns(counted) > layout.width;
            const breaks = split or wide or breaks_line(part);

            if (breaks) {
                try line_broken(layout.indent + 4, out);
            } else {
                try out.push(" ");
            }
        }

        try out.push(part);

        offset = cursors.blank_end(list, stop);
        split = breaks_line(part);
    }

    assert(offset >= list.len);
}

fn selector_list(
    bytes: []const u8,
    statement: *const Statement,
    width: u32,
    out: *Buffer,
) error{Overflow}!void {
    assert(statement.form == .selector);
    assert(statement.last <= bytes.len);
    assert(width > 0);

    const code = bytes[0..statement.last];
    const indent = statement.indent;
    var above = statement.above;
    var beside = statement.beside;
    var offset = statement.first;

    while (offset < code.len) {
        const end = cursors.line_stop(code, offset);
        const start = skipped(code, offset);
        const lead = comments_end(code[0..end], start);
        const listed = offset > statement.first;
        const last = end == code.len;

        if (lead == end) {
            try line_broken(indent, out);
            try out.push(code[start..end]);

            above = true;
            offset = end + 1;

            continue;
        }

        const stop = if (last) @max(statement.body, lead) else end - 1;
        const head = code[lead..stop];
        const bare = head.len == 0;
        const opener = if (bare) "{" else " {";
        const led = (above or beside or lead > start) and heads(head);
        const paired = led and pairs(head);
        const nested = listed and above and !bare;
        const sinks = nested and !paired;
        const based = if (sinks) indent + 4 else indent;

        if (listed) try line_broken(based, out);

        try out.push(code[start..lead]);

        const selecting: Selecting = .{
            .joins = led and !paired,
            .level = if (paired) indent else indent + 4,
            .nested = nested,
            .opened = if (paired) indent else based + 4,
            .paired = paired,
            .tail = if (last) opener else ",",
            .width = width,
        };

        try selector(head, &selecting, out);

        above = false;
        beside = false;
        offset = end + 1;
    }
}

fn selector(head: []const u8, selecting: *const Selecting, out: *Buffer) error{Overflow}!void {
    assert(head.len <= std.math.maxInt(u32));
    assert(selecting.tail.len > 0);
    assert(selecting.width > 0);

    if (head.len == 0) return out.push(selecting.tail);

    const spent = column_of(out) + columns(head) + extent(selecting.tail);
    const fits = spent <= selecting.width and !breaks_line(head);
    const whole = if (selecting.nested) selecting.paired else fits;

    if (whole) {
        try out.push(head);
    } else {
        try selector_parts(head, selecting, out);
    }

    try out.push(selecting.tail);
}

fn selector_parts(
    head: []const u8,
    selecting: *const Selecting,
    out: *Buffer,
) error{Overflow}!void {
    assert(head.len > 0);
    assert(selecting.width > 0);

    var offset: u32 = 0;

    while (offset < head.len) {
        const started = offset > 0;
        const stop = compound_led(head, offset, selecting.joins and !started);
        const part = head[offset..stop];

        if (started) try line_broken(selecting.level, out);

        offset = cursors.blank_end(head, stop);

        const tail: u32 = if (offset < head.len) 0 else extent(selecting.tail);
        const width = selecting.width;
        const seat: PseudoBounds = .{ .indent = column_of(out), .tail = tail, .width = width };

        const found = pseudo_at(part, seat) orelse {
            try out.push(part);

            continue;
        };

        const bounds: PseudoBounds = .{ .indent = selecting.opened, .tail = tail, .width = width };

        try pseudoed(part, found, bounds, out);
    }
}

fn compound_led(head: []const u8, start: u32, joins: bool) u32 {
    assert(start < head.len);
    assert(head.len <= std.math.maxInt(u32));

    const stop = compound(head, start);
    if (!joins) return stop;

    const after = cursors.blank_end(head, stop);
    if (after >= head.len) return stop;
    return compound(head, after);
}

fn compound(head: []const u8, from: u32) u32 {
    assert(from <= head.len);
    assert(head.len <= std.math.maxInt(u32));

    const start = comments_end(head, from);
    const stop = compound_stop(head, start);
    if (!is_combinator(head[start..stop])) return stop;
    return compound_stop(head, comments_end(head, stop));
}

fn compound_stop(head: []const u8, from: u32) u32 {
    assert(from <= head.len);
    assert(head.len <= std.math.maxInt(u32));

    var cursor: Cursor = .init(head, from);

    for (from..head.len) |_| {
        const code = cursor.next() orelse break;
        if (code.depth > 0) continue;
        if (!scan.is_ascii_whitespace(code.byte)) continue;
        return if (comments_end(head, code.at) == head.len) extent(head) else code.at;
    }

    return extent(head);
}

fn pairs(head: []const u8) bool {
    assert(head.len <= std.math.maxInt(u32));

    const second = cursors.blank_end(head, compound(head, 0));
    if (second >= head.len) return false;

    assert(second > 0);

    return compound(head, second) >= head.len;
}

fn heads(head: []const u8) bool {
    assert(head.len <= std.math.maxInt(u32));

    if (head.len == 0) return false;
    return head[0] == '.' or is_name_byte(head[0]);
}

fn declaration(
    bytes: []const u8,
    statement: *const Statement,
    layout: *const Layout,
    out: *Buffer,
) error{Overflow}!void {
    assert(statement.form == .declaration);
    assert(statement.body <= bytes.len);
    assert(layout.width > 0);

    const code = bytes[0..statement.body];
    const colon = statement.colon orelse return out.push(code[statement.first..]);

    assert(colon < code.len);

    try out.push(code[statement.first .. colon + 1]);

    if (statement.kept) return kept_value(code[colon + 1 ..], layout, out);

    try out.push(" ");

    const value = code[cursors.blank_end(code, colon + 1)..];
    if (value.len == 0) return;

    const property = scan.trim_ascii(code[statement.first..colon]);
    const wide = column_of(out) + columns(value) + layout.trailed > layout.width;

    const entry: Entry = .{
        .custom = std.mem.startsWith(u8, property, "--"),
        .listed = statement.listed,
        .wide = wide or breaks_line(value),
    };

    const composes = std.ascii.eqlIgnoreCase(property, "composes") and !statement.listed;
    const whole = composes or word_in_folded(policy.source_values, property);

    const wrote = if (whole)
        false
    else
        try value_wrapped(value, entry, layout, out);

    if (!wrote) try plain(value, out);
}

fn value_wrapped(
    held: []const u8,
    entry: Entry,
    layout: *const Layout,
    out: *Buffer,
) error{Overflow}!bool {
    assert(held.len > 0);
    assert(layout.width > 0);

    const bang = cursors.top_level(held, 0, '!');
    const value = if (bang) |at| trim_end(held[0..at]) else held;
    const tail = if (bang) |at| held[at..] else held[held.len..];
    if (value.len == 0) return false;

    const owed: u32 = if (tail.len == 0) 0 else columns(tail) + 1;

    const wrote = if (entry.listed)
        try value_listed(value, entry, layout, out)
    else if (entry.wide)
        try value_filled(value, layout, layout.trailed + owed, out)
    else
        false;

    if (!wrote) return false;
    if (tail.len == 0) return true;

    try out.push(" ");
    try out.push(tail);

    return true;
}

fn value_listed(
    value: []const u8,
    entry: Entry,
    layout: *const Layout,
    out: *Buffer,
) error{Overflow}!bool {
    assert(value.len > 0);
    assert(entry.listed);
    assert(layout.width > 0);

    const whole = entry.custom or !layers(value);
    const flat = whole and !entry.wide;
    if (flat) return false;

    out.truncate(out.count() - 1);

    try layered(value, whole, layout, out);

    return true;
}

fn value_filled(
    value: []const u8,
    layout: *const Layout,
    owed: u32,
    out: *Buffer,
) error{Overflow}!bool {
    assert(value.len > 0);
    assert(layout.width > 0);
    assert(owed < std.math.maxInt(u32));

    const separated = piece_end(value, 0) < value.len;
    const fillable = separated or callable(value) != null;
    if (!fillable) return false;

    if (divides(value)) {
        out.truncate(out.count() - 1);

        try line_broken(layout.indent + 4, out);
    }

    const fill: Fill = .{
        .indent = layout.indent + 4,
        .level = if (separated) layout.indent + 4 else layout.indent,
        .owed = if (separated) 0 else owed,
        .width = layout.width,
    };

    _ = try filled(value, &fill, out);

    return true;
}

fn kept_value(value: []const u8, layout: *const Layout, out: *Buffer) error{Overflow}!void {
    assert(value.len > 0);
    assert(value[0] == '\n');
    assert(layout.width > 0);

    var offset: u32 = 0;

    while (offset < value.len) {
        assert(value[offset] == '\n');

        const stop = cursors.line_stop(value, offset + 1);
        const start = skipped(value[0..stop], offset + 1);

        try out.push(value[offset..start]);

        if (start < stop) {
            const line = value[start..stop];
            const owed = if (stop == value.len) layout.trailed else 0;
            const fits = column_of(out) + columns(line) + owed <= layout.width;
            const whole = fits and !breaks_line(line);

            if (whole) {
                try out.push(line);
            } else {
                const fill: Fill = .{
                    .indent = start - offset - 1,
                    .level = start - offset - 1,
                    .owed = 0,
                    .width = layout.width,
                };

                try kept_line(line, &fill, out);
            }
        }

        offset = stop;
    }
}

fn kept_line(line: []const u8, fill: *const Fill, out: *Buffer) error{Overflow}!void {
    assert(line.len > 0);
    assert(fill.width > 0);

    var offset: u32 = 0;

    while (offset < line.len) {
        const stop = piece_end(line, offset);

        if (offset > 0) try out.push(" ");

        _ = try placed(line[offset..stop], fill, out);

        offset = cursors.blank_end(line, stop);
    }
}

fn layers(value: []const u8) bool {
    assert(value.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    while (offset < value.len) {
        const item: Item = .at(value, offset);

        if (item.body.len > 0) {
            if (piece_end(item.body, 0) < item.body.len) return true;
        }

        offset = cursors.blank_end(value, item.stop);
    }

    assert(offset >= value.len);

    return false;
}

fn tallied(value: []const u8) Tally {
    assert(value.len <= std.math.maxInt(u32));

    var tally: Tally = .{ .count = 0, .size = 0 };
    var offset: u32 = 0;

    while (offset < value.len) {
        const item: Item = .at(value, offset);
        var held: u32 = 0;

        while (held < item.body.len) {
            const end = piece_end(item.body, held);

            tally_piece(item.body[held..end], &tally);

            held = cursors.blank_end(item.body, end);
        }

        offset = cursors.blank_end(value, item.stop);
    }

    assert(tally.count <= tally.size);

    return tally;
}

fn tally_piece(piece: []const u8, tally: *Tally) void {
    assert(piece.len <= std.math.maxInt(u32));
    assert(tally.count <= tally.size);

    const code = piece[0..cursors.code_end(piece)];
    var start = comments_end(code, 0);

    while (start < code.len) {
        const stop = cursors.top_level(code, start, '/') orelse extent(code);
        const length = stop - start;

        if (length > 1) {
            tally.count += 1;
            tally.size += length;
        }

        start = stop + 1;
    }
}

fn layered(
    value: []const u8,
    whole: bool,
    layout: *const Layout,
    out: *Buffer,
) error{Overflow}!void {
    assert(value.len > 0);
    assert(layout.width > 0);
    assert(layout.indent < std.math.maxInt(u32));

    const level = layout.indent + 4;
    const tally = tallied(value);
    const capped = whole and tally.count > layer_fill_max and tally.size >= layout.width;
    const fill: Fill = .{ .indent = level, .level = level, .owed = 0, .width = layout.width };
    var offset: u32 = 0;
    var split = true;

    while (offset < value.len) {
        const item: Item = .at(value, offset);
        const next = cursors.blank_end(value, item.stop);
        const text = value[offset..item.stop];
        const counted = if (next < value.len) text else text[0..cursors.code_end(text)];
        const flat = capped and !breaks_line(text);
        const forced = split or breaks_line(counted);

        const parts = !capped and
            (!whole or column_of(out) + 1 + columns(counted) > layout.width);

        const breaks = forced or parts;

        if (breaks) {
            try line_broken(level, out);
        } else {
            try out.push(" ");
        }

        offset = next;

        if (flat) {
            try kept_line(text, &fill, out);

            split = false;
        } else {
            split = try item_written(&item, &fill, out);
        }
    }
}

fn item_written(item: *const Item, fill: *const Fill, out: *Buffer) error{Overflow}!bool {
    assert(item.stop > 0);
    assert(fill.width > 0);

    const lead = try comments_led(item.body, fill.indent, out);
    const spilt = try filled(item.body[lead..], fill, out);

    try out.push(item.tail);

    return spilt or lead > 0 or breaks_line(item.body) or breaks_line(item.tail);
}

fn comments_led(text: []const u8, indent: u32, out: *Buffer) error{Overflow}!u32 {
    assert(text.len <= std.math.maxInt(u32));
    assert(indent < std.math.maxInt(u32));

    var from: u32 = 0;
    var held: u32 = 0;

    for (0..text.len) |_| {
        if (!cursors.opens_a_comment(text, held)) break;

        const stop = cursors.comment_stop(text, held);

        held = cursors.blank_end(text, stop);

        if (scan.byte_at(text, stop) != cursors.break_forced) continue;
        if (held == text.len) break;

        try plain(text[from..stop], out);
        try line_broken(indent, out);

        from = held;
    }

    assert(from <= text.len);

    return from;
}

fn filled(value: []const u8, fill: *const Fill, out: *Buffer) error{Overflow}!bool {
    assert(value.len <= std.math.maxInt(u32));
    assert(fill.width > 0);

    var offset: u32 = 0;
    var spilt = false;
    var split = false;

    while (offset < value.len) {
        const started = offset > 0;
        const stop = piece_end(value, offset);
        const piece = value[offset..stop];

        offset = cursors.blank_end(value, stop);

        const counted = if (offset < value.len) piece else piece[0..cursors.code_end(piece)];

        if (started) {
            const forced = split or breaks_line(counted);
            const breaks = forced or column_of(out) + 1 + columns(counted) > fill.width;

            if (breaks) {
                try line_broken(fill.indent, out);

                spilt = true;
            } else {
                try out.push(" ");
            }
        }

        const opened = try placed(piece, fill, out);

        split = opened or breaks_line(counted);
        spilt = spilt or split;
    }

    return spilt;
}

fn divides(value: []const u8) bool {
    assert(value.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    while (offset < value.len) {
        const stop = piece_end(value, offset);
        const slashed = value[offset] == '/' and !cursors.opens_a_comment(value, offset);
        const alone = stop == offset + 1 or scan.is_ascii_whitespace(value[offset + 1]);
        const divided = slashed and alone;
        if (divided) return true;

        offset = cursors.blank_end(value, stop);
    }

    assert(offset >= value.len);

    return false;
}

fn piece_end(value: []const u8, from: u32) u32 {
    assert(from < value.len);
    assert(value.len <= std.math.maxInt(u32));

    var cursor: Cursor = .init(value, comments_end(value, from));

    for (from..value.len) |_| {
        const code = cursor.next() orelse break;
        if (code.depth > 0) continue;
        if (!scan.is_ascii_whitespace(code.byte)) continue;

        const next = skipped(value, code.at);
        if (!cursors.opens_a_comment(value, next)) return code.at;

        cursor.offset = next;
        cursor.reach = next;
    }

    return extent(value);
}

fn placed(piece: []const u8, fill: *const Fill, out: *Buffer) error{Overflow}!bool {
    assert(piece.len > 0);
    assert(fill.width > 0);

    const bounds: FitBounds = .{ .owed = fill.owed, .width = fill.width };

    const found = call_wanted(piece, bounds, out) orelse {
        try plain(piece, out);

        return false;
    };

    const opened: Nested = .{ .found = found, .glued = false, .indent = fill.level, .part = piece };

    try called(&opened, fill.width, out);

    return true;
}

fn call_wanted(part: []const u8, bounds: FitBounds, out: *const Buffer) ?Parens {
    assert(part.len <= std.math.maxInt(u32));
    assert(bounds.width > 0);
    assert(bounds.owed <= std.math.maxInt(u32) - part.len);

    const found = callable(part) orelse return null;
    if (breaks_line(part[found.open..found.close])) return found;
    if (column_of(out) + bounds.owed + sized(part) <= bounds.width) return null;
    return found;
}

fn called(nested: *const Nested, width: u32, out: *Buffer) error{Overflow}!void {
    assert(nested.part.len > 0);
    assert(width > 0);

    var calls: [frame_depth_max]Call = undefined;
    var depth: u32 = 1;

    calls[0] = try call_opened(nested, out);

    for (0..8 * nested.part.len + 8) |_| {
        if (depth == 0) break;

        const step = try call_step(&calls[depth - 1], width, out);

        depth = try call_pushed(&calls, depth, &step, out);
    }

    assert(depth == 0);
}

fn call_opened(nested: *const Nested, out: *Buffer) error{Overflow}!Call {
    assert(nested.found.open < nested.found.close);
    assert(nested.found.close < nested.part.len);
    assert(nested.indent < std.math.maxInt(u32));

    const part = nested.part;
    const open = nested.found.open;
    const arguments = part[open + 1 .. nested.found.close];
    const branches = std.ascii.eqlIgnoreCase(part[word_start(part, open)..open], "if");

    const kind: CallKind = if (nested.glued)
        .glued
    else if (branches)
        .branches
    else if (cursors.top_level(arguments, 0, ',') == null)
        .operators
    else
        .commas;

    try plain(part[0 .. open + 1], out);

    return .{
        .arguments = arguments,
        .indent = nested.indent,
        .kind = kind,
        .offset = 0,
        .rest = part[nested.found.close..],
        .rider = "",
        .spill = null,
        .value = null,
    };
}

fn call_pushed(
    calls: *[frame_depth_max]Call,
    depth: u32,
    step: *const Step,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(depth <= frame_depth_max);
    if (step.* == .finished) assert(depth > 0);

    switch (step.*) {
        .advanced => return depth,
        .finished => {
            assert(depth > 0);

            return depth - 1;
        },
        .nested => |*nested| {
            if (depth == frame_depth_max) return error.Overflow;

            calls[depth] = try call_opened(nested, out);

            assert(depth + 1 < std.math.maxInt(u32));

            return depth + 1;
        },
    }
}

fn call_step(call: *Call, width: u32, out: *Buffer) error{Overflow}!Step {
    assert(call.offset <= call.arguments.len);
    assert(width > 0);

    if (call.spill) |*spill| {
        if (spill.offset < spill.part.len) return spill_step(spill, width, out);

        call.spill = null;

        if (call.value) |value| {
            call.spill = try branch_valued(
                value,
                .{ .indent = call.indent + 4, .width = width },
                out,
            );

            call.value = null;
        } else {
            try ridden(call, out);
        }

        return .advanced;
    }

    if (call.offset < call.arguments.len) {
        try call_argument(call, out);

        return .advanced;
    }

    try line_broken(call.indent, out);
    try plain(call.rest, out);

    return .finished;
}

fn ridden(call: *const Call, out: *Buffer) error{Overflow}!void {
    assert(call.rider.len <= 1);
    assert(call.offset <= call.arguments.len);

    if (call.rider.len == 0) return;
    if (call.kind == .operators) try out.push(" ");

    try out.push(call.rider);
}

fn call_argument(call: *Call, out: *Buffer) error{Overflow}!void {
    assert(call.offset < call.arguments.len);
    assert(call.spill == null);

    const arguments = call.arguments;
    const indent = call.indent + 4;

    const found = switch (call.kind) {
        .branches => cursors.top_level(arguments, call.offset, ';'),
        .commas => cursors.top_level(arguments, call.offset, ','),
        .glued => null,
        .operators => operator(arguments, call.offset),
    };

    const stop = found orelse extent(arguments);
    const body = argument(arguments[call.offset..stop]);

    try line_broken(indent, out);

    const text = body[try comments_led(body, indent, out)..];
    const colon = if (call.kind == .branches) cursors.top_level(text, 0, ':') else null;
    const rider = if (colon == null) "" else ";";

    call.offset = if (found) |at| cursors.blank_end(arguments, at + 1) else stop;
    call.rider = if (found) |at| arguments[at .. at + 1] else rider;

    if (colon) |at| {
        const value = text[cursors.blank_end(text, at + 1)..];

        call.spill = .glued(text[0 .. at + 1], .{ .indent = indent, .owed = reach(value) });
        call.value = value;
    } else if (call.kind == .glued) {
        call.spill = .glued(text, .{ .indent = indent, .owed = 0 });
    } else {
        const operated = call.kind == .operators;
        const owed = extent(call.rider) * (1 + @as(u32, @intFromBool(operated)));

        call.spill = .spaced(text, .{ .indent = indent, .owed = owed });
    }
}

fn argument(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    const start = cursors.blank_end(text, 0);
    const end = cursors.text_end(text);
    if (end <= start) return "";
    return text[start..end];
}

fn branch_valued(
    value: []const u8,
    options: struct { indent: u32, width: u32 },
    out: *Buffer,
) error{Overflow}!Spill {
    assert(value.len <= std.math.maxInt(u32));
    assert(options.indent < std.math.maxInt(u32) - 4);
    assert(options.width > 0);

    const listed = cursors.top_level(value, 0, ',') != null;
    const wide = column_of(out) + columns(value) + 2 > options.width;
    const sinks = listed and (wide or breaks_line(value));

    if (sinks) {
        try line_broken(options.indent + 4, out);

        return .listed(value, options.indent + 4);
    }

    try out.push(" ");

    if (listed) return .glued(value, .{ .indent = options.indent, .owed = 0 });
    return .spaced(value, .{ .indent = options.indent, .owed = 1 });
}

fn reach(value: []const u8) u32 {
    assert(value.len <= std.math.maxInt(u32));

    if (value.len == 0) return 2;
    if (cursors.top_level(value, 0, ',') != null) return 0;

    const stop = piece_end(value, 0);
    const piece = value[0..stop];
    const last: u32 = @intFromBool(stop == value.len);

    const width = if (callable(piece)) |found|
        columns(piece[0 .. found.open + 1]) + 1
    else
        columns(piece) + 1 + last;

    assert(width > 1);
    assert(width <= piece.len + 2);

    return width;
}

fn spill_step(spill: *Spill, width: u32, out: *Buffer) error{Overflow}!Step {
    assert(spill.offset < spill.part.len);
    assert(width > 0);

    if (spill.kind == .glued) return spill_glued(spill, width, out);

    const part = spill.part;
    const from = spill.offset;
    const stop = piece_end(part, from);
    const piece = part[from..stop];

    spill.offset = cursors.blank_end(part, stop);

    const counted = if (spill.offset < part.len) piece else piece[0..cursors.code_end(piece)];

    if (from > 0) {
        const forced = spill.split or breaks_line(counted);
        const breaks = forced or column_of(out) + 1 + sized(counted) > width;

        if (breaks) {
            try line_broken(spill.indent, out);
        } else {
            try out.push(" ");
        }
    }

    const text = piece[try comments_led(piece, spill.indent, out)..];
    const found = call_wanted(text, .{ .owed = spill.owed, .width = width }, out);
    const ends = spill.kind == .listed and std.mem.endsWith(u8, text, ",");
    const opened = found != null or breaks_line(counted);

    spill.split = opened and !ends;

    const parens = found orelse {
        try plain(text, out);

        return .advanced;
    };

    return .{ .nested = .{
        .found = parens,
        .glued = false,
        .indent = spill.level,
        .part = text,
    } };
}

fn spill_glued(spill: *Spill, width: u32, out: *Buffer) error{Overflow}!Step {
    assert(spill.offset < spill.part.len);
    assert(spill.kind == .glued);
    assert(width > 0);

    const part = spill.part;
    const from = spill.offset;

    spill.offset = extent(part);

    const found = group_at(part, from) orelse {
        try plain(part[from..], out);

        return .advanced;
    };

    const after = found.close + 1;
    const next = if (group_at(part, after)) |held| held.open + 1 else extent(part);
    const owed = if (next < part.len) 0 else spill.owed;
    const group = part[found.open..after];

    try plain(part[from..found.open], out);

    spill.offset = after;

    const wide = column_of(out) + columns(part[found.open..next]) + owed > width;
    const opens = wide or breaks_line(group);

    if (!opens) {
        try plain(group, out);

        return .advanced;
    }

    return .{ .nested = .{
        .found = .{ .close = extent(group) - 1, .open = 0 },
        .glued = true,
        .indent = spill.level,
        .part = group,
    } };
}

fn group_at(part: []const u8, from: u32) ?Parens {
    assert(from <= part.len);
    assert(part.len <= std.math.maxInt(u32));

    var held = from;

    for (from..part.len) |_| {
        const open = cursors.top_level(part, held, '(') orelse return null;
        const close = closing(part, open) orelse return null;
        const word = part[word_start(part, open)..open];
        if (!std.ascii.eqlIgnoreCase(word, "url")) return .{ .close = close, .open = open };

        held = close + 1;
    }

    return null;
}

fn operator(body: []const u8, from: u32) ?u32 {
    assert(from <= body.len);
    assert(body.len <= std.math.maxInt(u32));

    var held = cursors.blank_end(body, from);

    while (held < body.len) {
        const stop = piece_end(body, held);
        if (arithmetic(body[held..stop])) return held;

        held = cursors.blank_end(body, stop);
    }

    return null;
}

fn arithmetic(part: []const u8) bool {
    assert(part.len > 0);
    assert(part.len <= std.math.maxInt(u32));

    const alone = part.len == 1 or scan.is_ascii_whitespace(part[1]);
    if (!alone) return false;

    return switch (part[0]) {
        '*', '+', '-', '/' => true,
        else => false,
    };
}

fn sized(part: []const u8) u32 {
    assert(part.len <= std.math.maxInt(u32));

    const width = columns(part);
    const comma: u32 = @intFromBool(std.mem.endsWith(u8, part, ","));

    assert(width >= comma);
    assert(width <= part.len);

    return width - comma;
}

fn callable(part: []const u8) ?Parens {
    assert(part.len <= std.math.maxInt(u32));

    const open = cursors.top_level(part, 0, '(') orelse return null;
    const start = word_start(part, open);
    const unworded = start == open and open > comments_end(part, 0);
    if (unworded) return null;
    if (std.ascii.eqlIgnoreCase(part[start..open], "url")) return null;

    const close = closing(part, open) orelse return null;
    if (!closes_a_value(part[close + 1 ..])) return null;

    assert(open < close);

    return .{ .close = close, .open = open };
}

fn closing(part: []const u8, open: u32) ?u32 {
    assert(open < part.len);
    assert(part[open] == '(');

    var cursor: Cursor = .init(part, open);

    for (open..part.len) |_| {
        const code = cursor.next() orelse break;
        if (cursor.depth == 0) return code.at;
    }

    return null;
}

fn closes_a_value(tail: []const u8) bool {
    assert(tail.len <= std.math.maxInt(u32));

    const start = comments_end(tail, 0);
    if (start == tail.len) return true;
    if (tail[start] != ',') return false;
    return comments_end(tail, start + 1) == tail.len;
}

fn breaks_line(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    return std.mem.findScalar(u8, text, '\n') != null;
}

fn line_broken(indent: u32, out: *Buffer) error{Overflow}!void {
    assert(indent < std.math.maxInt(u32));

    const before = out.count();

    try out.push("\n");
    try padded(out, indent);

    assert(out.count() == before + 1 + indent);
}

fn plain(text: []const u8, out: *Buffer) error{Overflow}!void {
    assert(text.len <= std.math.maxInt(u32));

    if (std.mem.findAny(u8, text, "\n\r") == null) return out.push(text);

    var cursor: Cursor = .init(text, 0);
    var from: u32 = 0;
    var opened: ?u32 = null;

    for (0..text.len) |_| {
        const code = cursor.next() orelse break;

        switch (code.byte) {
            '(' => opened = code.at + 1,
            cursors.break_forced, cursors.break_soft => {
                try out.push(text[from..code.at]);
                try out.push(if (opened == code.prior) "" else " ");

                from = code.at + 1;
            },
            else => {},
        }
    }

    try out.push(text[from..]);
}

fn pseudo_open(head: []const u8, from: u32) ?u32 {
    assert(from <= head.len);
    assert(head.len <= std.math.maxInt(u32));

    var held = from;

    for (from..head.len) |_| {
        const open = cursors.top_level(head, held, '(') orelse return null;
        const start = word_start(head, open);
        const pseudo = start > 0 and head[start - 1] == ':';
        if (pseudo) return open;

        held = 1 + (closing(head, open) orelse return null);
    }

    return null;
}

fn pseudo_at(head: []const u8, bounds: PseudoBounds) ?Parens {
    assert(head.len <= std.math.maxInt(u32));
    assert(bounds.width > 0);
    assert(bounds.indent < std.math.maxInt(u32));
    assert(bounds.tail < std.math.maxInt(u32));

    var column = bounds.indent;
    var found: ?Parens = null;
    var measured: u32 = 0;
    var next = pseudo_open(head, 0);

    while (next) |open| {
        const close = closing(head, open) orelse return null;

        next = pseudo_open(head, close + 1);

        const stop = if (next) |after| after + 1 else extent(head);
        const owed = if (stop == head.len) bounds.tail else 0;

        column += columns(head[measured..stop]);
        found = .{ .close = close, .open = open };
        measured = stop;

        const opens = column + owed > bounds.width or breaks_line(head[open..close]);
        if (opens) return found;
    }

    return null;
}

fn pseudoed(
    part: []const u8,
    found: Parens,
    bounds: PseudoBounds,
    out: *Buffer,
) error{Overflow}!void {
    assert(found.open < found.close);
    assert(found.close < part.len);
    assert(bounds.indent < std.math.maxInt(u32));
    assert(bounds.tail < std.math.maxInt(u32));
    assert(bounds.width < std.math.maxInt(u32));

    var frames: [frame_depth_max]Pseudo = undefined;
    var depth: u32 = 1;

    frames[0] = try pseudo_opened(
        part,
        found,
        .{ .level = bounds.indent, .tail = bounds.tail },
        out,
    );

    for (0..8 * part.len + 8) |_| {
        if (depth == 0) break;

        depth = try pseudo_step(&frames, .{ .depth = depth, .width = bounds.width }, out);
    }

    assert(depth == 0);
}

fn pseudo_opened(
    held: []const u8,
    found: Parens,
    frame: PseudoFrame,
    out: *Buffer,
) error{Overflow}!Pseudo {
    assert(found.open < found.close);
    assert(found.close < held.len);
    assert(frame.level < std.math.maxInt(u32));
    assert(frame.tail < std.math.maxInt(u32));

    try out.push(held[0 .. found.open + 1]);

    return .{
        .arguments = held[found.open + 1 .. found.close],
        .counted = counts(held, found.open),
        .level = frame.level,
        .offset = 0,
        .rest = held[found.close..],
        .tail = frame.tail,
    };
}

fn pseudo_step(
    frames: *[frame_depth_max]Pseudo,
    context: StepContext,
    out: *Buffer,
) error{Overflow}!u32 {
    assert(context.depth > 0);
    assert(context.depth <= frame_depth_max);
    assert(context.width < std.math.maxInt(u32));

    const depth = context.depth;
    const frame = &frames[depth - 1];

    if (frame.offset < frame.arguments.len) {
        switch (try pseudo_argument(frame, context.width, out)) {
            .written => return depth,
            .nested => |inner| {
                if (depth == frame_depth_max) return error.Overflow;

                frames[depth] = inner;

                assert(depth + 1 < std.math.maxInt(u32));

                return depth + 1;
            },
        }
    }

    try out.push("\n");
    try padded(out, frame.level);

    const bounds: PseudoBounds = .{
        .indent = frame.level,
        .tail = frame.tail,
        .width = context.width,
    };

    const after = pseudo_at(frame.rest, bounds) orelse {
        try out.push(frame.rest);

        assert(depth - 1 < std.math.maxInt(u32));

        return depth - 1;
    };

    frame.* = try pseudo_opened(
        frame.rest,
        after,
        .{ .level = frame.level, .tail = frame.tail },
        out,
    );

    return depth;
}

fn pseudo_argument(frame: *Pseudo, width: u32, out: *Buffer) error{Overflow}!Matched {
    assert(frame.offset < frame.arguments.len);
    assert(width > 0);

    const arguments = frame.arguments;
    const comma = cursors.top_level(arguments, frame.offset, ',');
    const stop = if (comma) |at| at + 1 else extent(arguments);
    const leads = frame.counted and frame.offset == 0;
    const lead = if (leads) counted_lead(arguments[0 .. comma orelse stop]) else 0;
    const argument_text = arguments[frame.offset..stop];

    frame.offset = cursors.blank_end(arguments, stop);

    const bounds: ArgumentBounds = .{ .indent = frame.level + 4, .lead = lead, .width = width };

    return matched(argument_text, bounds, out);
}

fn counted_lead(text: []const u8) u32 {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    var held = comments_end(text, 0);

    while (held < text.len) {
        if (named_as(&.{ .code = text[held..], .name = "of" })) return comments_end(text, held + 2);

        held = comments_end(text, @max(cursors.name_end(text, held), held + 1));
    }

    return extent(text);
}

fn matched(held: []const u8, bounds: ArgumentBounds, out: *Buffer) error{Overflow}!Matched {
    assert(held.len > 0);
    assert(bounds.width > 0);
    assert(bounds.lead <= held.len);
    assert(bounds.indent < std.math.maxInt(u32));

    const indent = bounds.indent;
    const fits = indent + columns(held) <= bounds.width and !breaks_line(held);

    try line_broken(indent, out);

    if (fits) {
        try out.push(held);

        return .written;
    }

    const comma: u32 = @intFromBool(std.mem.endsWith(u8, held, ","));
    const head = held[0 .. held.len - comma];
    const first = if (bounds.lead < head.len) compound(head, bounds.lead) else extent(head);

    if (first == head.len) {
        const seat: PseudoBounds = .{ .indent = indent, .tail = comma, .width = bounds.width };

        const found = pseudo_at(head, seat) orelse {
            try out.push(held);

            return .written;
        };

        const frame: PseudoFrame = .{ .level = indent + 4, .tail = 0 };

        return .{ .nested = try pseudo_opened(held, found, frame, out) };
    }

    try out.push(head[0..first]);

    var offset = cursors.blank_end(head, first);

    while (offset < head.len) {
        const stop = compound(head, offset);

        try line_broken(indent + 4, out);
        try out.push(head[offset..stop]);

        offset = cursors.blank_end(head, stop);
    }

    try out.push(held[head.len..]);

    return .written;
}

fn quoted(line: []const u8, from: u32, out: *Buffer) error{Overflow}!u32 {
    assert(from < line.len);
    assert(cursors.is_quote(line[from]));

    const quote = line[from];
    var held = from + 1;

    while (held < line.len) {
        if (line[held] == '\\') {
            held += 2;

            continue;
        }

        if (line[held] == quote) break;

        held += 1;
    }

    if (held >= line.len) {
        try out.push(line[from..]);

        return extent(line);
    }

    const body = line[from + 1 .. held];
    const target = quote_target(body);

    if (target == quote) {
        try out.push(line[from .. held + 1]);

        assert(held + 1 <= line.len);

        return held + 1;
    }

    try out.push_byte(target);
    try requoted(body, target, out);
    try out.push_byte(target);

    assert(held + 1 <= line.len);

    return held + 1;
}

fn quote_target(body: []const u8) u8 {
    assert(body.len <= std.math.maxInt(u32));

    var double_count: u32 = 0;
    var single_count: u32 = 0;
    var held: u32 = 0;

    while (held < body.len) {
        const byte = body[held];

        if (byte == '\\') {
            if (held + 1 < body.len) {
                const next = body[held + 1];

                if (next == '"') double_count += 1;
                if (next == '\'') single_count += 1;

                held += 2;

                continue;
            }

            held += 1;

            continue;
        }

        if (byte == '"') double_count += 1;
        if (byte == '\'') single_count += 1;

        held += 1;
    }

    const target: u8 = if (single_count < double_count) '\'' else '"';

    assert(cursors.is_quote(target));

    return target;
}

fn requoted(body: []const u8, quote: u8, out: *Buffer) error{Overflow}!void {
    assert(body.len <= std.math.maxInt(u32));
    assert(cursors.is_quote(quote));

    const before = out.count();
    const former: u8 = if (quote == '"') '\'' else '"';
    var held: u32 = 0;

    while (held < body.len) {
        const byte = body[held];

        if (byte == '\\') {
            if (held + 1 < body.len) {
                if (body[held + 1] == former) {
                    try out.push_byte(former);
                } else {
                    try out.push(body[held .. held + 2]);
                }

                held += 2;

                continue;
            }

            try out.push_byte(byte);

            held += 1;

            continue;
        }

        if (byte == quote) try out.push_byte('\\');

        try out.push_byte(byte);

        held += 1;
    }

    assert(out.count() - before <= body.len);
}

fn importanted(line: []const u8, from: u32, out: *Buffer) error{Overflow}!u32 {
    assert(from < line.len);
    assert(line[from] == '!');

    const suffix = "important";
    const span: u32 = 1 + @as(u32, suffix.len);
    if (line.len - from < span) return from;

    const stop = from + span;
    if (!std.ascii.eqlIgnoreCase(line[from + 1 .. stop], suffix)) return from;
    if (worded_at(line, stop)) return from;

    try out.push("!important");

    assert(stop <= line.len);

    return stop;
}

fn coloured(line: []const u8, from: u32, out: *Buffer) error{Overflow}!u32 {
    assert(from < line.len);
    assert(line[from] == '#');

    var held = from + 1;

    while (held < line.len) : (held += 1) {
        if (!std.ascii.isHex(line[held])) break;
    }

    const hex_valid = switch (held - from - 1) {
        3, 4, 6, 8 => true,
        else => false,
    };

    if (!hex_valid) return from;
    if (worded_at(line, held)) return from;

    try out.push("#");
    try lowered(line[from + 1 .. held], out);

    assert(held <= line.len);

    return held;
}

fn digits(line: []const u8, from: u32) Digits {
    assert(from <= line.len);
    assert(line.len <= std.math.maxInt(u32));

    const whole = digit_end(line, from);

    const fraction = switch (scan.byte_at(line, whole) orelse 0) {
        '.' => if (digit_at(line, whole + 1))
            digit_end(line, whole + 1)
        else
            whole + @intFromBool(whole > from and closes_a_number(line, whole + 1)),
        else => whole,
    };

    const end = exponent_end(line, fraction);

    assert(whole <= fraction);
    assert(fraction <= end);

    return .{ .end = end, .fraction = fraction, .whole = whole };
}

fn closes_a_number(line: []const u8, from: u32) bool {
    assert(from <= line.len);
    assert(line.len <= std.math.maxInt(u32));

    if (exponent_end(line, from) > from) return true;

    var end = from;

    while (end < line.len) : (end += 1) {
        if (!std.ascii.isAlphabetic(line[end])) break;
    }

    if (end > from) {
        if (worded_at(line, end)) return false;
        return word_in_folded(&unit_words, line[from..end]);
    }

    return switch (scan.byte_at(line, end) orelse ';') {
        '\n', ' ', ')', '*', ',', '/', ';', ']', '}' => true,
        else => false,
    };
}

fn exponent_end(line: []const u8, fraction: u32) u32 {
    assert(fraction <= line.len);
    assert(line.len <= std.math.maxInt(u32));

    const marker = scan.byte_at(line, fraction) orelse return fraction;
    if (std.ascii.toLower(marker) != 'e') return fraction;

    var probe = fraction + 1;

    if (signed_at(line, probe)) probe += 1;
    if (!digit_at(line, probe)) return fraction;
    return digit_end(line, probe);
}

fn digit_end(line: []const u8, from: u32) u32 {
    assert(from <= line.len);

    var held = from;

    while (held < line.len) : (held += 1) {
        if (!std.ascii.isDigit(line[held])) break;
    }

    assert(held >= from);
    if (held < line.len) assert(!std.ascii.isDigit(line[held]));

    return held;
}

fn numbered(line: []const u8, from: u32, out: *Buffer) error{Overflow}!u32 {
    assert(from < line.len);
    assert(line.len <= std.math.maxInt(u32));

    const found = digits(line, from);

    if (found.whole == from) try out.push("0");

    try out.push(line[from..found.whole]);

    const dotted = scan.byte_at(line, found.end) == '.';
    const fraction = line[found.whole..found.fraction];

    try out.push(if (dotted) fraction else trailing(fraction));
    try exponented(line[found.fraction..found.end], out);

    return united(line, found.end, out);
}

fn exponented(exponent: []const u8, out: *Buffer) error{Overflow}!void {
    assert(exponent.len != 1);
    assert(exponent.len <= std.math.maxInt(u32));

    if (exponent.len == 0) return;

    const signed: u32 = @intFromBool(!std.ascii.isDigit(exponent[1]));
    const digits_kept = std.mem.trimStart(u8, exponent[1 + signed ..], "0");
    if (digits_kept.len == 0) return;

    try out.push(if (exponent[1] == '-') "e-" else "e");
    try out.push(digits_kept);
}

fn trailing(fraction: []const u8) []const u8 {
    assert(fraction.len <= std.math.maxInt(u32));

    var held: u32 = extent(fraction);

    while (held > 0) : (held -= 1) {
        if (fraction[held - 1] != '0') break;
    }

    if (held <= 1) return "";

    assert(fraction[0] == '.');

    return fraction[0..held];
}

fn united(line: []const u8, from: u32, out: *Buffer) error{Overflow}!u32 {
    assert(from <= line.len);
    assert(line.len <= std.math.maxInt(u32));

    var held = from;

    while (held < line.len) : (held += 1) {
        if (!std.ascii.isAlphabetic(line[held])) break;
    }

    const unit = line[from..held];
    const kept = walk.eql(unit, "Q") or worded_at(line, held);

    if (kept) {
        try out.push(unit);
    } else {
        try lowered(unit, out);
    }

    assert(held <= line.len);

    return held;
}

fn comments_kept(line: []const u8, from: u32, out: *Buffer) error{Overflow}!u32 {
    assert(from > 0);
    assert(from <= line.len);

    var held = cursors.blank_end(line, from);

    for (from..line.len) |_| {
        if (!cursors.opens_a_comment(line, held)) break;

        const stop = cursors.comment_stop(line, held);
        const next = cursors.blank_end(line, stop);

        try out.push(line[held..stop]);

        if (next > stop) try out.push(" ");

        held = next;
    }

    assert(held >= from);

    return held;
}

fn pseudo_named(line: []const u8, open: u32) ?[]const u8 {
    assert(open < line.len);
    assert(line[open] == '(');

    const start = word_start(line, open);
    if (start == 0) return null;
    if (line[start - 1] != ':') return null;

    if (start > 1) {
        if (line[start - 2] == ':') return null;
    }

    for (nth_words ++ pseudo_words) |word| {
        if (std.ascii.eqlIgnoreCase(line[start..open], word)) return word;
    }

    return null;
}

fn counts(line: []const u8, open: u32) bool {
    assert(open < line.len);
    assert(line[open] == '(');

    const start = word_start(line, open);
    if (start == 0) return false;
    if (line[start - 1] != ':') return false;

    for (nth_words) |word| {
        if (std.ascii.eqlIgnoreCase(line[start..open], word)) return true;
    }

    return false;
}

fn counted_at(line: []const u8, from: u32, out: *Buffer) error{Overflow}!u32 {
    assert(from <= line.len);
    assert(line.len <= std.math.maxInt(u32));

    var step = from;

    if (signed_at(line, step)) step += 1;

    step = digit_end(line, step);

    const letter = scan.byte_at(line, step) orelse return from;
    if (std.ascii.toLower(letter) != 'n') return from;

    try out.push(line[from..step]);
    try out.push("n");

    const sign = comments_end(line, step + 1);

    if (!signed_at(line, sign)) {
        assert(step + 1 < std.math.maxInt(u32));

        return step + 1;
    }

    const offset = comments_end(line, sign + 1);

    if (!digit_at(line, offset)) {
        assert(step + 1 < std.math.maxInt(u32));

        return step + 1;
    }

    const parts = [_][]const u8{
        scan.trim_ascii(line[step + 1 .. sign]),
        line[sign .. sign + 1],
        scan.trim_ascii(line[sign + 1 .. offset]),
    };

    for (parts) |part| {
        if (part.len == 0) continue;

        try out.push(" ");
        try out.push(part);
    }

    try out.push(" ");

    assert(offset <= line.len);

    return offset;
}

fn ruled(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    if (rule_word(name)) return true;
    return rule_word(unprefixed(name));
}

fn unprefixed(name: []const u8) []const u8 {
    assert(name.len <= std.math.maxInt(u32));

    if (name.len == 0) return name;
    if (name[0] != '-') return name;

    const rest = name[1..];
    const at = std.mem.findScalar(u8, rest, '-') orelse return name;

    assert(at < rest.len);

    return rest[at + 1 ..];
}

fn rule_word(name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    for (rule_words) |word| {
        if (std.ascii.eqlIgnoreCase(name, word)) return true;
    }

    return false;
}

fn named_rule(line: []const u8, from: u32, out: *Buffer) error{Overflow}!u32 {
    assert(from < line.len);
    assert(line[from] == '@');

    const stop = cursors.name_end(line, from + 1);

    if (!ruled(line[from + 1 .. stop])) return from;

    try lowered(line[from..stop], out);

    assert(stop <= line.len);

    return stop;
}

fn attributed(line: []const u8, offset: u32, out: *Buffer) error{Overflow}!u32 {
    assert(offset < line.len);
    assert(line[offset] == '=');

    const start = skipped(line, offset + 1);
    const opener = scan.byte_at(line, start) orelse 0;

    if (cursors.is_quote(opener)) {
        try out.push("=");

        return modified(line, try quoted(line, start, out), out);
    }

    var stop = start;

    while (stop < line.len) {
        const byte = line[stop];
        if (byte == ']') break;
        if (scan.is_ascii_whitespace(byte)) break;

        stop = if (byte == '\\') scan.escape_end(line, stop) else stop + 1;
    }

    if (stop == start) return offset;
    if (!identified(line[start..stop])) return offset;

    try out.push("=\"");
    try out.push(line[start..stop]);
    try out.push("\"");

    return modified(line, stop, out);
}

fn identified(value: []const u8) bool {
    assert(value.len > 0);
    assert(value.len <= std.math.maxInt(u32));

    const dashed = std.mem.startsWith(u8, value, "--");
    var offset: u32 = if (dashed) 2 else @intFromBool(value[0] == '-');

    if (!dashed) {
        if (!name_starts(value, offset)) return false;
    }

    while (offset < value.len) {
        const byte = value[offset];

        if (byte == '\\') {
            offset = scan.escape_end(value, offset);

            continue;
        }

        if (!is_name_byte(byte)) return false;

        offset += 1;
    }

    assert(offset == value.len);

    return true;
}

fn name_starts(value: []const u8, at: u32) bool {
    assert(value.len <= std.math.maxInt(u32));
    assert(at < std.math.maxInt(u32));

    const byte = scan.byte_at(value, at) orelse return false;
    if (byte == '\\') return scan.escape_end(value, at) > at + 1;
    return std.ascii.isAlphabetic(byte) or byte == '_' or byte >= 0x80;
}

fn modified(line: []const u8, from: u32, out: *Buffer) error{Overflow}!u32 {
    assert(from <= line.len);
    assert(line.len <= std.math.maxInt(u32));

    const at = skipped(line, from);
    const letter = scan.byte_at(line, at) orelse return from;

    const flag = switch (letter) {
        'I', 'S', 'i', 's' => true,
        else => false,
    };

    if (!flag) return from;
    if (scan.byte_at(line, skipped(line, at + 1)) != ']') return from;

    try out.push(" ");
    try out.push_byte(std.ascii.toLower(letter));

    assert(at + 1 <= line.len);

    return at + 1;
}

fn opens_a_number(line: []const u8, held: u32) bool {
    assert(held < line.len);
    assert(line.len <= std.math.maxInt(u32));

    const byte = line[held];
    const dotted = byte == '.' and digit_at(line, held + 1);
    const opens = std.ascii.isDigit(byte) or dotted;
    if (!opens) return false;
    if (held == 0) return true;

    const before = line[held - 1];
    if (before == '.') return false;
    if (!is_name_byte(before)) return true;
    if (before != '-') return false;
    if (held < 2) return true;
    return !is_name_byte(line[held - 2]);
}

fn bommed(input: *const BomInput, options: Options, out: *Buffer) error{Overflow}!void {
    assert(std.mem.startsWith(u8, input.source, scan.byte_order_mark));
    assert(out.empty());
    assert(input.laid_text.len <= std.math.maxInt(u32));
    assert(options.line_width > 0);

    const source = input.source;
    const laid_text = input.laid_text;

    try out.push(scan.byte_order_mark);

    const head = marked(input) orelse return out.push(laid_text);
    const indent = marked_indent(source, &head, options) orelse return out.push(laid_text);
    const literal_spaced = head.literal != null;

    if (literal_spaced) try padded(out, indent);

    var read: u32 = scan.byte_order_mark.len;
    var wrote: u32 = 0;

    for (0..head.comment_count) |index| {
        const comment = comment_from(source, read, head.literal) orelse return error.Overflow;
        const end = comment_end(laid_text, wrote) orelse return error.Overflow;
        const start = cursors.blank_end(laid_text, wrote);

        try commented(laid_text[start..end], indent, out);

        if (literal_spaced) {
            try gapped(comment.gap, indent, out);
        } else if (index + 1 < head.comment_count) {
            try out.push(" ");
        } else {}

        read = comment.end;
        wrote = end;
    }

    if (head.flat == null) {
        try out.push(head.selector);
    } else {
        const bounds: PseudoBounds = .{
            .indent = indent,
            .tail = head.tail,
            .width = options.line_width,
        };

        try parted(head.selector, bounds, out);
    }

    try out.push(laid_text[head.selector_start + head.selector.len ..]);
}

fn marked(input: *const BomInput) ?Marked {
    assert(std.mem.startsWith(u8, input.source, scan.byte_order_mark));
    assert(input.laid_text.len <= std.math.maxInt(u32));

    const source = input.source;
    const laid_text = input.laid_text;
    const rest: u32 = scan.byte_order_mark.len;
    var lead = cursors.blank_end(source, rest);
    var comment_count: u32 = 0;

    for (0..source.len) |_| {
        const end = comment_end(source, lead) orelse break;

        lead = cursors.blank_end(source, end);
        comment_count += 1;
    }

    if (lead == rest) return null;
    if (lead >= source.len) return null;
    if (source[lead] == '@') return null;

    const literal = literal_at(source, .{ .from = rest, .to = lead });
    var past: u32 = 0;

    for (0..comment_count) |_| {
        past = comment_end(laid_text, past) orelse return null;
    }

    const start = cursors.blank_end(laid_text, past);
    const stop = selector_stop(laid_text, start) orelse return null;
    const selector_text = trim_end(laid_text[start..stop.at]);

    return .{
        .comment_count = comment_count,
        .flat = flat_width(selector_text),
        .literal = literal,
        .selector = selector_text,
        .selector_start = start,
        .tail = if (stop.comma) 1 else 2,
    };
}

fn marked_indent(source: []const u8, head: *const Marked, options: Options) ?u32 {
    assert(std.mem.startsWith(u8, source, scan.byte_order_mark));
    assert(head.tail > 0);
    assert(options.line_width > 0);

    const literal_spaced = head.literal != null;
    var forced = head.flat == null;
    var wide = (head.flat orelse 0) + head.tail + @intFromBool(literal_spaced);
    var from: u32 = scan.byte_order_mark.len;

    for (0..head.comment_count) |_| {
        const comment = comment_from(source, from, head.literal) orelse return null;
        const text = source[comment.start..comment.end];
        const multiline = std.mem.findScalar(u8, text, '\n') != null;

        forced = forced or multiline or comment.gap == .empty;
        wide += columns(text) + 1;
        from = comment.end;
    }

    const breaks = forced or wide - @intFromBool(!literal_spaced) > options.line_width;
    return if (breaks) options.indent_width else 0;
}

fn comment_from(source: []const u8, from: u32, literal: ?u32) ?Comment {
    assert(from <= source.len);
    assert(source.len <= std.math.maxInt(u32));
    if (literal) |held| assert(held < std.math.maxInt(u32));

    const start = cursors.blank_end(source, from);
    const end = comment_end(source, from) orelse return null;
    const following = cursors.blank_end(source, end);
    const inside = if (literal) |at| at >= end and at < following else false;
    const after: u32 = if (inside) 0 else breaks_in(source[end..following]);

    const gap: Gap = switch (after) {
        0 => .space,
        1 => .soft,
        else => .empty,
    };

    assert(start < end);

    return .{ .end = end, .gap = gap, .start = start };
}

fn comment_end(bytes: []const u8, from: u32) ?u32 {
    assert(from <= bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    const start = cursors.blank_end(bytes, from);
    if (!std.mem.startsWith(u8, bytes[start..], "/*")) return null;

    const end = scan.find(&.{ .haystack = bytes[start + 2 ..], .needle = "*/" }) orelse return null;

    assert(std.mem.endsWith(u8, bytes[0 .. start + 4 + end], "*/"));

    return start + 4 + end;
}

fn literal_at(source: []const u8, range: Range) ?u32 {
    assert(range.to < source.len);
    assert(range.from <= range.to);

    var held = range.from;

    for (0..source.len) |_| {
        if (held >= range.to) return null;
        if (scan.is_ascii_whitespace(source[held])) return held;

        held = comment_end(source, held) orelse return null;
    }

    return null;
}

fn breaks_in(bytes: []const u8) u32 {
    assert(bytes.len <= std.math.maxInt(u32));

    var found: u32 = 0;

    for (bytes) |byte| {
        if (byte == '\n') found += 1;
    }

    assert(found <= bytes.len);

    return found;
}

fn selector_stop(bytes: []const u8, from: u32) ?Stop {
    assert(from <= bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    var cursor: Cursor = .init(bytes, from);

    for (from..bytes.len) |_| {
        const code = cursor.next() orelse break;
        if (code.depth > 0) continue;

        switch (code.byte) {
            ',' => return .{ .at = code.at, .comma = true },
            '{' => return .{ .at = code.at, .comma = false },
            else => {},
        }
    }

    return null;
}

fn documented(comment: []const u8) bool {
    assert(comment.len <= std.math.maxInt(u32));

    var lines = std.mem.splitScalar(u8, comment, '\n');
    if (!std.mem.startsWith(u8, lines.first(), "/**")) return false;
    if (std.mem.findScalar(u8, comment, '\n') == null) return false;

    for (0..comment.len) |_| {
        const line = lines.next() orelse break;
        if (!std.mem.startsWith(u8, trim_start(line), "*")) return false;
    }

    assert(comment.len > 3);

    return true;
}

fn commented(comment: []const u8, indent: u32, out: *Buffer) error{Overflow}!void {
    assert(comment.len <= std.math.maxInt(u32));
    assert(std.mem.startsWith(u8, comment, "/*"));
    assert(indent < std.math.maxInt(u32));

    if (indent == 0) return out.push(comment);
    if (!documented(comment)) return out.push(comment);

    var lines = std.mem.splitScalar(u8, comment, '\n');

    try out.push(trim_end(lines.first()));

    for (0..comment.len) |_| {
        const line = lines.next() orelse break;

        try out.push("\n");
        try padded(out, indent + 1);
        try out.push(scan.trim_ascii(line));
    }
}

fn gapped(gap: Gap, indent: u32, out: *Buffer) error{Overflow}!void {
    assert(indent < std.math.maxInt(u32));

    const before = out.count();

    switch (gap) {
        .space => try out.push(" "),
        .soft => {
            if (indent == 0) return out.push(" ");

            try out.push("\n");
            try padded(out, indent);
        },
        .empty => {
            try out.push("\n\n");
            try padded(out, indent);
        },
    }

    assert(out.count() > before);
}

fn part_end(selector_text: []const u8, from: u32) ?u32 {
    assert(from <= selector_text.len);
    assert(selector_text.len <= std.math.maxInt(u32));

    var cursor: Cursor = .init(selector_text, from);

    for (from..selector_text.len) |_| {
        const code = cursor.next() orelse break;
        const inner = code.depth > 0;
        const splits = !inner and scan.is_ascii_whitespace(code.byte);
        const breaks = inner and code.byte == '\n';

        if (breaks) return null;
        if (splits) return code.at;
    }

    return extent(selector_text);
}

fn flat_width(selector_text: []const u8) ?u32 {
    assert(selector_text.len <= std.math.maxInt(u32));

    var held: u32 = 0;
    var wide: u32 = 0;

    for (0..selector_text.len + 1) |_| {
        const stop = part_end(selector_text, held) orelse return null;

        wide += columns(selector_text[held..stop]);

        if (stop >= selector_text.len) break;

        wide += 1;
        held = cursors.blank_end(selector_text, stop);
    }

    assert(wide <= selector_text.len);

    return wide;
}

fn unit_end(selector_text: []const u8, from: u32) ?u32 {
    assert(from <= selector_text.len);
    assert(selector_text.len <= std.math.maxInt(u32));

    const stop = part_end(selector_text, from) orelse return null;
    if (stop >= selector_text.len) return stop;
    if (!is_combinator(selector_text[from..stop])) return stop;
    return part_end(selector_text, cursors.blank_end(selector_text, stop));
}

fn column_of(out: *const Buffer) u32 {
    const bytes = out.const_slice();
    const start: u32 = if (std.mem.findScalarLast(u8, bytes, '\n')) |at| @intCast(at + 1) else 0;
    const line = bytes[start..];
    const mark: u32 = @intFromBool(std.mem.startsWith(u8, line, scan.byte_order_mark));
    const width = columns(line);

    assert(start <= bytes.len);
    assert(width >= mark);

    return width - mark;
}

fn parted(selector_text: []const u8, bounds: PseudoBounds, out: *Buffer) error{Overflow}!void {
    assert(selector_text.len <= std.math.maxInt(u32));
    assert(bounds.width > 0);
    assert(bounds.indent < std.math.maxInt(u32));
    assert(bounds.tail < std.math.maxInt(u32));

    var held: u32 = 0;

    for (0..selector_text.len + 1) |_| {
        const stop = unit_end(selector_text, held) orelse return error.Overflow;
        const unit = selector_text[held..stop];
        const carried = if (stop < selector_text.len) 0 else bounds.tail;

        if (held > 0) try unit_lead(bounds.indent, out);

        const spot = if (bounds.indent > 0) pseudo_at(unit, .{
            .indent = column_of(out),
            .tail = carried,
            .width = bounds.width,
        }) else null;

        if (spot) |found| {
            const inner: PseudoBounds = .{
                .indent = bounds.indent,
                .tail = carried,
                .width = bounds.width,
            };

            try pseudoed(unit, found, inner, out);
        } else {
            try out.push(unit);
        }

        if (stop >= selector_text.len) break;

        held = cursors.blank_end(selector_text, stop);
    }
}

fn unit_lead(indent: u32, out: *Buffer) error{Overflow}!void {
    assert(!out.empty());
    assert(indent < std.math.maxInt(u32));

    const before = out.count();

    if (indent == 0) return out.push(" ");

    try out.push("\n");
    try padded(out, indent);

    assert(out.count() == before + 1 + indent);
}

fn columns(bytes: []const u8) u32 {
    assert(bytes.len <= std.math.maxInt(u32));

    var found: u32 = 0;

    for (bytes) |byte| {
        if (byte & 0xC0 != 0x80) found += 1;
    }

    assert(found <= bytes.len);

    return found;
}

fn lowered(bytes: []const u8, out: *Buffer) error{Overflow}!void {
    assert(bytes.len <= std.math.maxInt(u32));

    const before = out.count();

    for (bytes) |byte| {
        try out.push_byte(std.ascii.toLower(byte));
    }

    assert(out.count() == before + bytes.len);
}

fn line_end(bytes: []const u8, offset: u32) u32 {
    assert(offset <= bytes.len);

    const found = std.mem.findScalarPos(u8, bytes, offset, '\n') orelse bytes.len;
    const end: u32 = @intCast(found);

    assert(end >= offset);
    if (end < bytes.len) assert(bytes[end] == '\n');

    return end;
}

fn skipped(bytes: []const u8, offset: u32) u32 {
    assert(offset <= bytes.len);

    var held = offset;

    while (held < bytes.len) : (held += 1) {
        if (bytes[held] != ' ') break;
    }

    assert(held >= offset);
    if (held < bytes.len) assert(bytes[held] != ' ');

    return held;
}

fn word_in_folded(words: []const []const u8, needle: []const u8) bool {
    assert(words.len <= std.math.maxInt(u32));
    assert(needle.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (word.len != needle.len) continue;
        if (std.ascii.eqlIgnoreCase(needle, word)) return true;
    }

    return false;
}

fn worded_at(bytes: []const u8, at: u32) bool {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(at < std.math.maxInt(u32));

    const byte = scan.byte_at(bytes, at) orelse return false;

    assert(at < bytes.len);

    return is_name_byte(byte) or byte == '\\';
}

fn digit_at(bytes: []const u8, at: u32) bool {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(at < std.math.maxInt(u32));

    const byte = scan.byte_at(bytes, at) orelse return false;

    assert(at < bytes.len);

    return std.ascii.isDigit(byte);
}

fn signed_at(bytes: []const u8, at: u32) bool {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(at < std.math.maxInt(u32));

    const byte = scan.byte_at(bytes, at) orelse return false;

    assert(at < bytes.len);

    return byte == '+' or byte == '-';
}

fn extent(bytes: []const u8) u32 {
    assert(bytes.len <= std.math.maxInt(u32));

    return @intCast(bytes.len);
}

fn trim_end(bytes: []const u8) []const u8 {
    assert(bytes.len <= std.math.maxInt(u32));

    const trimmed = std.mem.trimEnd(u8, bytes, scan.ascii_whitespace);

    assert(trimmed.len <= bytes.len);
    if (trimmed.len > 0) assert(!scan.is_ascii_whitespace(trimmed[trimmed.len - 1]));

    return trimmed;
}

fn trim_start(bytes: []const u8) []const u8 {
    assert(bytes.len <= std.math.maxInt(u32));

    const trimmed = std.mem.trimStart(u8, bytes, scan.ascii_whitespace);

    assert(trimmed.len <= bytes.len);
    if (trimmed.len > 0) assert(!scan.is_ascii_whitespace(trimmed[0]));

    return trimmed;
}

fn word_start(bytes: []const u8, end: u32) u32 {
    assert(end <= bytes.len);

    var start = end;

    while (start > 0) : (start -= 1) {
        if (!is_name_byte(bytes[start - 1])) break;
    }

    assert(start <= end);

    return start;
}

const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../stdx.zig").bounded.ArrayType;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Span = @import("../stdx.zig").bounded.Span;
const Terminators = @import("mask.zig").Terminators;
const Token = @import("../syntax.zig").Token;
const core = @import("brace/emitter.zig");
const edge = @import("brace/edge.zig");
const emit = @import("brace/emit.zig");
const ir = @import("ir.zig");
const print = @import("print.zig");
const tern = @import("brace/tern.zig");
const text = @import("text.zig");
const walk = @import("walk.zig");
const Emitter = core.Emitter;
pub const Balance = text.Balance;
pub const Chained = @import("mask.zig").Chained;
pub const Gap = @import("mask.zig").Gap;
pub const Heads = @import("mask.zig").Heads;
pub const Holed = @import("mask.zig").Holed;
pub const Initializer = @import("mask.zig").Initializer;
pub const Indexed = @import("mask.zig").Indexed;
pub const Patterned = @import("mask.zig").Patterned;
pub const Policy = @import("policy.zig").Policy;
pub const RulesType = @import("mask.zig").RulesType;
pub const Widths = @import("mask.zig").Widths;
pub const balance = text.balance;
pub const balanced = text.balanced;
pub const closed = text.closed;
pub const is_close = walk.is_close;
pub const is_open = walk.is_open;
pub const marked = @import("mask.zig").marked;
pub const ranked = text.ranked;
pub const span_of = walk.span_of;
pub const substituting = walk.substituting;
pub const terminated = @import("mask.zig").terminated;
pub const versioned = text.versioned;

pub const Formatter = struct {
    angle: u32,
    arena: Buffer,
    bar: u32,
    brackets: walk.Brackets,
    breaks: walk.Breaks,
    closing: u32,
    comma: u32,
    document: ir.Document,
    emitter: *Emitter,
    gaps: ArrayType(Gap),
    hole: u32,
    join_stack: *core.JoinStack,
    memos: *core.Memos,
    opening: u32,
    return_colons: *tern.ReturnColons,
    semicolon: u32,
    shadow: print.Shadow,
    spaced: u32,
    spacing: u32,
    statements: *edge.StatementScratch,
    unsettled: bool,

    pub const Capacity = struct {
        arena_bytes_max: u32,
        element_count_max: u32,
    };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Formatter {
        assert(capacity.element_count_max > 0);
        assert(capacity.arena_bytes_max > 0);

        var formatter: Formatter = undefined;

        try formatter.init_buffers(gpa, capacity);
        errdefer formatter.deinit_buffers(gpa);

        try formatter.init_scratch(gpa);

        formatter.unsettled = false;

        formatter.init_literals();

        assert(formatter.angle == 0);
        assert(formatter.spacing == literal_count - 1);

        return formatter;
    }

    fn init_buffers(
        formatter: *Formatter,
        gpa: std.mem.Allocator,
        capacity: Capacity,
    ) std.mem.Allocator.Error!void {
        assert(capacity.element_count_max > 0);
        assert(capacity.arena_bytes_max > 0);

        formatter.document = try ir.Document.init(gpa, .{
            .element_count_max = capacity.element_count_max,
            .literal_count_max = literal_count,
        });

        errdefer formatter.document.deinit(gpa);

        formatter.arena = try Buffer.init(gpa, capacity.arena_bytes_max);
        errdefer formatter.arena.deinit(gpa);

        formatter.brackets = try walk.Brackets.init(gpa, capacity.element_count_max);
        errdefer formatter.brackets.deinit(gpa);

        const break_count_max = @max(
            capacity.element_count_max,
            (capacity.arena_bytes_max >> 6) + 2,
        );

        formatter.breaks = try walk.Breaks.init(gpa, break_count_max);
        errdefer formatter.breaks.deinit(gpa);

        formatter.gaps = try ArrayType(Gap).init(gpa, capacity.element_count_max);
        errdefer formatter.gaps.deinit(gpa);

        formatter.shadow = try print.Shadow.init(gpa, capacity.arena_bytes_max);
    }

    fn init_scratch(
        formatter: *Formatter,
        gpa: std.mem.Allocator,
    ) std.mem.Allocator.Error!void {
        assert(formatter.document.count() == 0);
        assert(formatter.arena.empty());

        formatter.statements = try created(edge.StatementScratch, gpa);
        errdefer gpa.destroy(formatter.statements);

        formatter.return_colons = try created(tern.ReturnColons, gpa);
        errdefer gpa.destroy(formatter.return_colons);

        formatter.memos = try created(core.Memos, gpa);
        errdefer gpa.destroy(formatter.memos);

        formatter.join_stack = try created(core.JoinStack, gpa);
        errdefer gpa.destroy(formatter.join_stack);

        formatter.emitter = try gpa.create(Emitter);
        formatter.emitter.depth_exceeded = false;
    }

    fn init_literals(formatter: *Formatter) void {
        assert(formatter.document.count() == 0);

        formatter.angle = formatter.document.literal(core.angle_close);
        formatter.bar = formatter.document.literal(core.bar_lead);
        formatter.comma = formatter.document.literal(core.comma);
        formatter.closing = formatter.document.literal(core.paren_close);
        formatter.hole = formatter.document.literal(core.space_hole);
        formatter.opening = formatter.document.literal(core.paren_open);
        formatter.semicolon = formatter.document.literal(core.semicolon);
        formatter.spaced = formatter.document.literal(core.spaced);
        formatter.spacing = formatter.document.literal(core.paren_spaced);

        assert(formatter.angle == 0);
        assert(formatter.spacing == literal_count - 1);
    }

    fn deinit_buffers(formatter: *Formatter, gpa: std.mem.Allocator) void {
        assert(formatter.arena.capacity() > 0);
        assert(formatter.shadow.out.capacity() == formatter.arena.capacity());

        formatter.shadow.deinit(gpa);
        formatter.gaps.deinit(gpa);
        formatter.breaks.deinit(gpa);
        formatter.brackets.deinit(gpa);
        formatter.arena.deinit(gpa);
        formatter.document.deinit(gpa);
    }

    pub fn deinit(formatter: *Formatter, gpa: std.mem.Allocator) void {
        assert(formatter.angle == 0);
        assert(formatter.spacing == literal_count - 1);
        assert(!formatter.statements.evaluating);
        assert(!formatter.join_stack.evaluating);

        gpa.destroy(formatter.emitter);
        gpa.destroy(formatter.join_stack);
        gpa.destroy(formatter.memos);
        gpa.destroy(formatter.return_colons);
        gpa.destroy(formatter.statements);
        formatter.deinit_buffers(gpa);
        formatter.* = undefined;
    }

    pub fn format(formatter: *Formatter, input: *const Input, out: *Buffer) error{Overflow}!void {
        assert(input.source.len <= std.math.maxInt(u32));
        assert(input.tokens.len <= std.math.maxInt(u32));

        return formatter.formatting(input, .{ .lines = null, .out = out });
    }

    pub fn format_settled(
        formatter: *Formatter,
        input: *const Input,
        stream: *Terminators,
        out: *Buffer,
    ) error{Overflow}!void {
        assert(input.source.ptr == stream.source_slice().ptr);
        assert(input.tokens.ptr == stream.tokens_slice().ptr);

        var settled = input.*;

        try gaps_predicted(input, &formatter.gaps);
        try formatter.gaps_applied(stream, &settled);
        try formatter.emitted(&settled);

        if (!formatter.gaps.empty()) {
            try formatter.gaps_applied(stream, &settled);
            try formatter.emitted(&settled);
        }

        return formatter.printed(&settled, .{ .lines = null, .out = out });
    }

    fn gaps_applied(
        formatter: *Formatter,
        stream: *Terminators,
        input: *Input,
    ) error{Overflow}!void {
        assert(input.source.ptr == stream.source_slice().ptr);
        assert(input.tokens.len == stream.tokens_slice().len);

        if (formatter.gaps.empty()) return;

        try stream.gaps_settled(formatter.gaps.const_slice());

        input.source = stream.source_slice();
        input.tokens = stream.tokens_slice();
    }

    pub fn formatting(
        formatter: *Formatter,
        input: *const Input,
        target: Output,
    ) error{Overflow}!void {
        assert(input.source.len <= std.math.maxInt(u32));
        assert(input.tokens.len <= std.math.maxInt(u32));
        if (target.lines) |mapped| assert(mapped.capacity() > 0);

        try formatter.emitted(input);

        return formatter.printed(input, target);
    }

    fn emitted(formatter: *Formatter, input: *const Input) error{Overflow}!void {
        assert(input.source.len <= std.math.maxInt(u32));
        assert(input.tokens.len <= std.math.maxInt(u32));

        formatter.arena.clear();
        formatter.document.clear();
        formatter.emitter.depth_exceeded = false;
        formatter.gaps.clear();
        formatter.shadow.clear();
        formatter.statements.begin();
        formatter.return_colons.begin();
        formatter.memos.begin();
        formatter.unsettled = false;

        try formatter.indexed(input);
        try formatter.emitting(input);
    }

    fn printed(
        formatter: *Formatter,
        input: *const Input,
        target: Output,
    ) error{Overflow}!void {
        assert(formatter.arena.count() <= formatter.arena.capacity());
        assert(input.source.len <= std.math.maxInt(u32));

        const bytes: print.Bytes = .{
            .arena = formatter.arena.const_slice(),
            .source = input.source,
        };

        try print.printing(
            &formatter.document,
            &bytes,
            input.options,
            .{ .lines = target.lines, .out = target.out },
        );
    }

    pub fn depth_exceeded(formatter: *const Formatter) bool {
        assert(formatter.angle == 0);
        assert(formatter.spacing == literal_count - 1);

        if (formatter.emitter.depth_exceeded) return true;
        if (formatter.document.indent_depth >= ir.indent_depth_max) return true;
        if (formatter.document.group_depth >= ir.group_depth_max) return true;
        return formatter.document.choice_depth >= ir.choice_depth_max;
    }

    fn indexed(formatter: *Formatter, input: *const Input) error{Overflow}!void {
        assert(input.source.len <= std.math.maxInt(u32));
        assert(input.tokens.len <= std.math.maxInt(u32));

        try formatter.breaks.build(input.source, true);

        try formatter.brackets.build(
            input.source,
            input.tokens,
            input.roles,
            input.policy.angle_types,
        );
    }

    fn spans(formatter: *const Formatter) Spans {
        assert(formatter.angle == 0);
        assert(formatter.spacing == literal_count - 1);

        return .{
            .angle = formatter.document.literal_span(formatter.angle),
            .bar = formatter.document.literal_span(formatter.bar),
            .closing = formatter.document.literal_span(formatter.closing),
            .comma = formatter.document.literal_span(formatter.comma),
            .hole = formatter.document.literal_span(formatter.hole),
            .opening = formatter.document.literal_span(formatter.opening),
            .semicolon = formatter.document.literal_span(formatter.semicolon),
            .spaced = formatter.document.literal_span(formatter.spaced),
            .spacing = formatter.document.literal_span(formatter.spacing),
        };
    }

    fn emitting(formatter: *Formatter, input: *const Input) error{Overflow}!void {
        assert(input.tokens.len <= std.math.maxInt(u32));
        assert(formatter.document.count() == 0);
        assert(formatter.arena.empty());

        const literals = formatter.spans();

        formatter.document.set_suffixed(input.policy.comment_suffix);

        formatter.emitter.* = .{
            .added = input.added,
            .angle = literals.angle,
            .arena = &formatter.arena,
            .bar = literals.bar,
            .brackets = &formatter.brackets,
            .breaks = &formatter.breaks,
            .closing = literals.closing,
            .colons = input.colons,
            .comma = literals.comma,
            .count = @intCast(input.tokens.len),
            .document = &formatter.document,
            .gaps = &formatter.gaps,
            .gives = input.gives,
            .hole = literals.hole,
            .join_stack = formatter.join_stack,
            .lists = input.lists,
            .macros = input.macros,
            .marks = input.marks,
            .memos = formatter.memos,
            .opaques = input.opaques,
            .opening = literals.opening,
            .options = input.options,
            .origin = input.origin,
            .origins = input.origins,
            .policy = input.policy,
            .return_colons = formatter.return_colons,
            .roles = input.roles,
            .semicolon = literals.semicolon,
            .shadow = &formatter.shadow,
            .source = input.source,
            .spaced = literals.spaced,
            .spacing = literals.spacing,
            .statements = formatter.statements,
            .structured = structured(input.roles),
            .suppressed = input.suppressed,
            .tokens = input.tokens,
            .unsettled = &formatter.unsettled,
        };

        try emit.run(formatter.emitter);
    }
};

pub const Input = struct {
    added: []const u8,
    colons: []const u32 = &.{},
    gives: []const u32,
    lists: []const u8,
    macros: []const u32,
    marks: []const u8,
    opaques: []const u32,
    options: print.Options,
    origin: []const u8,
    origins: []const u32,
    policy: Policy,
    roles: []const u16,
    source: []const u8,
    suppressed: []const u32 = &.{},
    tokens: []const Token,
};

pub const Output = struct {
    lines: ?*ArrayType(u32),
    out: *Buffer,
};

fn gaps_predicted(input: *const Input, gaps: *ArrayType(Gap)) error{Overflow}!void {
    assert(input.roles.len <= input.tokens.len);
    assert(input.suppressed.len % 2 == 0);

    gaps.clear();

    var braces: Braces = .{};
    var span: u32 = 0;
    var verbatim: u32 = 0;

    for (0..input.tokens.len) |index| {
        const position: u32 = @intCast(index);
        const brace = braces.stepped(input, position);

        while (span < input.suppressed.len) : (span += 2) {
            if (input.suppressed[span] >= position) break;
            if (input.suppressed[span + 1] >= input.tokens.len) continue;

            verbatim = @max(verbatim, input.suppressed[span + 1]);
        }

        if (position <= verbatim) continue;

        const opens = gap_predicted(input, position, brace) orelse continue;
        const held = input.tokens[position - 1].end();
        if (opens == (held < input.tokens[position].offset)) continue;

        try gaps.pushed(.{ .opens = opens, .position = position });
    }
}

const Braces = struct {
    depth: u32 = 0,
    held: [nest_depth_max]Brace = undefined,

    const Brace = enum { block, object, template };

    fn stepped(braces: *Braces, input: *const Input, position: u32) Brace {
        assert(position < input.tokens.len);

        const token = input.tokens[position];
        const templated = walk.substituting(input.source, token);
        const opens = token.kind == .block_start or templated;

        if (opens) {
            const blocked = input_roled(input, position, role_block);
            const opened: Brace = if (templated) .template else if (blocked) .block else .object;

            if (braces.depth < nest_depth_max) braces.held[braces.depth] = opened;

            braces.depth += 1;

            return opened;
        }

        if (token.kind != .block_end) return .block;
        if (braces.depth == 0) return .block;

        braces.depth -= 1;

        if (braces.depth >= nest_depth_max) return .block;
        return braces.held[braces.depth];
    }
};

fn gap_predicted(input: *const Input, position: u32, brace: Braces.Brace) ?bool {
    assert(position < input.tokens.len);

    if (position == 0) return null;

    const held = input.tokens[position - 1];
    const token = input.tokens[position];
    if (held.kind == .comment) return null;
    if (token.kind == .comment) return null;
    if (input_roled(input, position - 1, jsx_roles)) return null;
    if (input_roled(input, position, jsx_roles)) return null;

    const gap = input.source[held.end()..token.offset];
    if (std.mem.findNone(u8, gap, " \t") != null) return null;

    if (gap.len == 0) {
        if (walk.eql(held.text(input.source), ">")) return null;
    }

    if (held.kind == .block_start) {
        if (token.kind == .block_end) return false;
        if (input_roled(input, position - 1, role_block)) return null;
        return true;
    }

    if (token.kind == .block_end) return switch (brace) {
        .block => null,
        .object => true,
        .template => false,
    };

    if (held.is_punctuation(.semicolon)) return null;
    if (token.is_punctuation(.semicolon)) return false;
    if (held.is_punctuation(.bracket_open)) return false;
    if (held.is_punctuation(.paren_open)) return false;
    if (token.is_punctuation(.bracket_close)) return false;
    if (token.is_punctuation(.paren_close)) return false;
    if (walk.substituting(input.source, held)) return false;
    if (input_roled(input, position - 1, role_spaced)) return true;
    if (input_roled(input, position, role_spaced)) return true;
    if (walk.substituting(input.source, token)) return null;
    if (!quoted(input.source, held)) return null;
    if (!quoted(input.source, token)) return null;
    return gap_predicted_marked(input, position);
}

fn quoted(source: []const u8, token: Token) bool {
    assert(token.end() <= source.len);
    assert(token.offset <= source.len);

    if (token.kind != .string) return true;
    if (token.length < 2) return false;

    const first = source[token.offset];
    const last = source[token.end() - 1];
    if (first != last) return false;
    return first == '"' or first == '\'' or first == '`';
}

fn gap_predicted_marked(input: *const Input, position: u32) ?bool {
    assert(position > 0);
    assert(position < input.tokens.len);

    const held = input.tokens[position - 1].text(input.source);
    const spelled = input.tokens[position].text(input.source);

    if (walk.eql(held, ",")) {
        if (walk.eql(spelled, ",")) return null;
        return true;
    }

    if (walk.eql(spelled, ",")) return false;
    if (walk.eql(spelled, ":")) return false;
    if (walk.eql(held, ":")) return true;
    if (walk.eql(held, "|")) return true;
    if (walk.eql(spelled, "|")) return true;
    if (walk.eql(held, "...")) return false;

    const updated = walk.eql(held, "++") or walk.eql(held, "--");
    const typed = walk.eql(spelled, "as") or walk.eql(spelled, "satisfies");

    if (!updated) return null;
    if (typed) return null;
    if (spelled.len == 0) return null;
    return if (std.ascii.isAlphabetic(spelled[0])) false else null;
}

fn input_roled(input: *const Input, position: u32, roles: u16) bool {
    assert(position < input.tokens.len);
    assert(roles != 0);

    if (position >= input.roles.len) return false;
    return input.roles[position] & roles != 0;
}

const Spans = struct {
    angle: Span,
    bar: Span,
    closing: Span,
    comma: Span,
    hole: Span,
    opening: Span,
    semicolon: Span,
    spaced: Span,
    spacing: Span,
};

const jsx_spans: bool = false;
pub const jsx_spans_off: bool = !jsx_spans;
pub const mark_bound: u8 = 1 << 0;
pub const mark_case: u8 = 1 << 1;
pub const mark_expanded: u8 = 1 << 7;
pub const mark_flush: u8 = 1 << 5;
pub const mark_indexed: u8 = 1 << 2;
pub const mark_inline: u8 = 1 << 3;
pub const mark_label: u8 = 1 << 6;
pub const mark_packed: u8 = 1 << 4;
pub const mark_steps: u8 = 0x0f;
pub const nest_depth_max: u32 = 8_192;
pub const role_block: u16 = 1 << 0;
pub const role_jsx: u16 = 1 << 7;
pub const role_jsx_child: u16 = 1 << 14;
pub const role_jsx_hole: u16 = 1 << 10;
pub const role_jsx_tag: u16 = 1 << 9;
pub const role_jsx_text: u16 = 1 << 11;
pub const role_jsx_tight: u16 = 1 << 13;
pub const role_jsx_wide: u16 = 1 << 12;
pub const role_jsx_wrap: u16 = 1 << 15;
pub const jsx_roles: u16 = role_jsx_hole | role_jsx_tag | role_jsx_text;
pub const role_lambda: u16 = 1 << 2;
pub const role_part: u16 = 1 << 6;
pub const role_spaced: u16 = 1 << 4;
pub const role_start: u16 = 1 << 1;
pub const role_tight: u16 = 1 << 3;
pub const role_type: u16 = 1 << 8;
pub const role_void: u16 = 1 << 5;
const literal_count: u32 = 9;

fn created(comptime Scratch: type, gpa: std.mem.Allocator) error{OutOfMemory}!*Scratch {
    comptime assert(@hasDecl(Scratch, "init"));

    const scratch = try gpa.create(Scratch);

    scratch.init();

    return scratch;
}

fn structured(roles: []const u16) bool {
    assert(roles.len <= std.math.maxInt(u32));

    for (roles) |held| {
        if (held & core.structure_roles != 0) return true;
    }

    return false;
}

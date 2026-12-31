const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Emitter = @import("../python.zig").Emitter;
const JoinMarks = @import("../python.zig").JoinMarks;
const Kind = @import("../python.zig").Kind;
const Powers = @import("power.zig").Powers;
const QuotePreference = @import("../python.zig").QuotePreference;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const Span = @import("../../stdx.zig").bounded.Span;
const braces_of = @import("literal.zig").braces_of;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const ends_operand = @import("../python.zig").ends_operand;
const escaped = @import("literal.zig").escaped;
const escapes_of = @import("literal.zig").escapes_of;
const format_nest_max = @import("../python.zig").format_nest_max;
const interpolated = @import("interpolated.zig");
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_number = @import("../python.zig").is_number;
const is_open = @import("../python.zig").is_open;
const is_string_start = @import("../python.zig").is_string_start;
const numbered = @import("literal.zig").numbered;
const other_quote = @import("literal.zig").other_quote;
const paren_close = @import("../python.zig").paren_close;
const paren_head = @import("../python.zig").paren_head;
const paren_open = @import("../python.zig").paren_open;
const power = @import("power.zig");
const preferring = @import("literal.zig").preferring;
const prefix_of = @import("literal.zig").prefix_of;
const prefix_written = @import("literal.zig").prefix_written;
const quoted_body = @import("literal.zig").quoted_body;
const quoted_braced = @import("literal.zig").quoted_braced;
const relettered = @import("literal.zig").relettered;
const signed = @import("../python.zig").signed;
const slice = @import("slice.zig");
const triple_double = @import("literal.zig").triple_double;
const triple_single = @import("literal.zig").triple_single;
const unescaped = @import("literal.zig").unescaped;
const worded = @import("../python.zig").worded;

const DebugQuotes = struct {
    double: bool,
    double_tripled: bool,
    single: bool,
    single_tripled: bool,

    const none: DebugQuotes = .{
        .double = false,
        .double_tripled = false,
        .single = false,
        .single_tripled = false,
    };

    fn hold(quotes: *DebugQuotes, text: []const u8) void {
        assert(text.len <= std.math.maxInt(u32));

        const double_tripled = std.mem.find(u8, text, triple_double) != null;
        const single_tripled = std.mem.find(u8, text, triple_single) != null;

        quotes.double = quotes.double or std.mem.findScalar(u8, text, '"') != null;
        quotes.double_tripled = quotes.double_tripled or double_tripled;
        quotes.single = quotes.single or std.mem.findScalar(u8, text, '\'') != null;
        quotes.single_tripled = quotes.single_tripled or single_tripled;

        if (quotes.single_tripled) assert(quotes.single);
    }

    fn holds(quotes: DebugQuotes, quote: u8) bool {
        assert(quote == '"' or quote == '\'');

        return if (quote == '"') quotes.double else quotes.single;
    }

    fn holds_tripled(quotes: DebugQuotes, quote: u8) bool {
        assert(quote == '"' or quote == '\'');
        if (quotes.double_tripled) assert(quotes.double);

        return if (quote == '"') quotes.double_tripled else quotes.single_tripled;
    }
};

const QuoteTally = struct {
    alone: u32,
    wanted: u32,
};

const Field = struct {
    converted: bool,
    hugged: bool,
    lambda: bool,
    leftmost: bool,
    mapped: bool,
    operand: bool,
    prefixed: bool,
    specification: bool,
    stacked: bool,
    tupled: ?u32,

    const none: Field = .{
        .converted = false,
        .hugged = false,
        .lambda = false,
        .leftmost = false,
        .mapped = false,
        .operand = false,
        .prefixed = false,
        .specification = false,
        .stacked = false,
        .tupled = null,
    };
};

const Pair = struct {
    kind: Kind,
    previous: Kind,
};

const TokenStep = struct {
    kind: Kind,
    previous: ?Kind,
};

const Join = struct {
    bytes: bool,
    end: u32,
    format: bool,
    quote: u8,
    template: bool,

    const none: Join = .{
        .bytes = false,
        .end = 0,
        .format = false,
        .quote = 0,
        .template = false,
    };

    fn active(join: Join) bool {
        if (join.quote != 0) assert(join.end > 0);
        if (join.template) assert(join.format);

        return join.quote != 0;
    }
};

const Nest = struct {
    base: u32,
    field: Field,
    join: Join,
    joined: bool,
    preserves: bool,
    quote: u8,
    raw: bool,
    triple: bool,

    const none: Nest = .{
        .base = 0,
        .field = .none,
        .join = .none,
        .joined = false,
        .preserves = true,
        .quote = 0,
        .raw = false,
        .triple = false,
    };

    fn wants(nest: *const Nest, triple: bool, preference: u8) u8 {
        assert(preference == 0 or preference == '"' or preference == '\'');
        if (!nest.preserves) assert(nest.quote != 0);

        const kept = nest.triple and !triple;

        if (nest.preserves) return 0;
        if (kept) return preference;

        assert(nest.quote == '"' or nest.quote == '\'');

        return other_quote(nest.quote);
    }
};

pub const Refit = union(enum) {
    failed,
    fitted: Span,
    kept,
};

pub const Fields = struct {
    brackets: [bracket_depth_max]Kind,
    depth: u32,
    enclosed: bool,
    formats: u32,
    held: Field,
    nests: [format_nest_max]Nest,
    powers: Powers,
    previous: ?Kind,

    pub const none: Fields = .{
        .brackets = @splat(.brace_open),
        .depth = 0,
        .enclosed = false,
        .formats = 0,
        .held = .none,
        .nests = @splat(.none),
        .powers = .empty,
        .previous = null,
    };
};

fn format_quote_count(body: []const u8, quote: u8, raw: bool) u32 {
    assert(quote == '"' or quote == '\'');
    assert(body.len <= std.math.maxInt(u32));

    if (raw) return @intFromBool(unescaped(body, quote));
    return escapes_of(body, quote);
}

fn fielding(
    step: TokenStep,
    brackets: []Kind,
    depth: *u32,
    held: *Field,
) error{Overflow}!void {
    assert(brackets.len == bracket_depth_max);
    assert(step.kind.is_token());
    if (step.previous) |unwrapped| assert(unwrapped.is_token());

    const kind = step.kind;

    if (is_open(kind)) {
        if (depth.* == bracket_depth_max) return error.Overflow;

        const specification_nested = depth.* > 1 and brackets[depth.* - 1] == .colon and
            (step.previous == .colon or step.previous == null);

        const specced = kind == .brace_open and
            ((depth.* == 1 and held.specification) or specification_nested);

        brackets[depth.*] = if (specced) .colon else kind;
        depth.* += 1;
    }

    if (is_close(kind)) {
        const inner = depth.* -| 1;

        held.stacked = depth.* > 1 and brackets[inner] != .colon and
            brackets[inner - 1] == .colon;

        depth.* = inner;
    }

    const bodied = step.previous == .colon;
    const at = depth.*;

    held.lambda = kind == .lambda_keyword or (held.lambda and !bodied);
    held.mapped = at > 1 and brackets[at - 1] == .brace_open;
    held.converted = at > 0 and (held.converted or (kind == .bang and at == 1));
    held.prefixed = signed(kind) and !held.operand;
    held.specification = at > 0 and (held.specification or (kind == .colon and at == 1));
    held.operand = ends_operand(kind);

    assert(depth.* <= bracket_depth_max);
    if (held.mapped) assert(depth.* > 1);
}

fn fielded(pair: Pair, held: *const Field, hugs: bool) bool {
    assert(pair.previous.is_token());
    assert(pair.kind.is_token());
    if (held.leftmost) assert(held.tupled == null);

    const previous = pair.previous;
    const kind = pair.kind;
    const braces_open = previous == .brace_open and kind == .brace_open;
    const braces_close = previous == .brace_close and kind == .brace_close and held.stacked;

    if (braces_open) return true;
    if (braces_close) return true;
    if (is_open(previous)) return false;
    if (is_close(kind)) return false;
    if (held.prefixed) return false;
    if (kind == .comma) return false;
    if (kind == .dot) return false;
    if (kind == .semicolon) return false;
    if (previous == .dot) return false;
    if (kind == .colon) return false;
    if (previous == .colon) return held.lambda or held.mapped;
    if (kind == .star_star) return !held.operand or !hugs;
    if (previous == .star_star) return !held.hugged;
    if (fielded_tight(kind)) return false;
    if (fielded_tight(previous)) return false;
    if (worded(previous)) return true;
    if (worded(kind)) return true;
    if (is_open(kind)) return !held.operand;
    return true;
}

fn fielded_tight(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .bang, .equal => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn format_quote(emitter: *const Emitter, position: u32, preference: u8, checks: bool) u8 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .f_string_start);
    assert(preference == '"' or preference == '\'');

    const opening = emitter.tokens[position];
    const spelling = emitter.source[opening.offset..opening.end()];
    const at = prefix_of(spelling);
    const rest = spelling[at..];
    const end = emitter.fstring_end(position) orelse return 0;
    const raw = std.mem.findAny(u8, spelling[0..at], "Rr") != null;

    assert(rest.len > 0);

    const run: Run = .{ .first = position, .last = end };

    if (rest.len == triple_double.len) {
        return format_quote_tripled(emitter, run, preference, checks);
    }

    const other = other_quote(preference);
    const tally = format_quote_tally(emitter, run, raw, preference);

    const chosen = if (raw) quote: {
        if (tally.wanted == 0) break :quote preference;
        if (tally.alone == 0) break :quote other;

        break :quote rest[0];
    } else if (tally.alone < tally.wanted) other else preference;

    if (!checks) return chosen;
    if (debug_quotes(emitter, run).holds(chosen)) return 0;
    if (literal_quoted(emitter, run)) return 0;
    return chosen;
}

fn format_quote_tripled(
    emitter: *const Emitter,
    run: Run,
    preference: u8,
    checks: bool,
) u8 {
    assert(run.first < run.last);
    assert(emitter.raw[run.last] == .f_string_end);
    assert(preference == '"' or preference == '\'');

    const spelling = emitter.tokens[run.first].text(emitter.source);
    const at = prefix_of(spelling);
    const source = spelling[at];
    const raw = std.mem.findAny(u8, spelling[0..at], "Rr") != null;

    assert(source == '"' or source == '\'');

    if (tripled_holds(emitter, run, preference, raw)) return source;
    if (!checks) return preference;
    if (debug_quotes(emitter, run).holds_tripled(other_quote(source))) return source;
    if (literal_quoted(emitter, run)) return source;
    return preference;
}

fn tripled_holds(emitter: *const Emitter, run: Run, quote: u8, raw: bool) bool {
    assert(run.first < run.last);
    assert(quote == '"' or quote == '\'');

    var formats: u32 = 0;
    var scan = run.first;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];

        formats += @intFromBool(kind == .f_string_start);
        formats -= @intFromBool(kind == .f_string_end);

        if (formats != 1) continue;

        if (kind == .brace_open) {
            if (debug_close(emitter, scan)) |close| scan = close;

            continue;
        }

        if (kind != .f_string_middle) continue;

        const body = emitter.tokens[scan].text(emitter.source);
        if (tripled_body_holds(body, quote, raw)) return true;
    }

    assert(formats == 0);

    return false;
}

fn tripled_body_holds(body: []const u8, quote: u8, raw: bool) bool {
    assert(quote == '"' or quote == '\'');
    assert(body.len <= std.math.maxInt(u32));

    var held: usize = 0;

    for (0..body.len) |_| {
        if (held >= body.len) break;

        const byte = body[held];

        if (byte == '\\') {
            const next = if (held + 1 < body.len) body[held + 1] else 0;
            const skips = raw or next == '"' or next == '\\';

            held += if (skips) 2 else 1;

            continue;
        }

        held += 1;

        if (byte != quote) continue;
        if (held >= body.len) return true;
        if (body[held] != quote) continue;

        held += 1;

        if (held >= body.len) return true;
        if (body[held] == quote) return true;
    }

    assert(held >= body.len);

    return false;
}

fn literal_quoted(emitter: *const Emitter, run: Run) bool {
    assert(run.first < run.last);
    assert(emitter.raw[run.first] == .f_string_start);

    var brackets: [format_nest_max]u32 = @splat(0);
    var quotes: [format_nest_max]u8 = @splat(0);
    var formats: u32 = 1;
    var scan = run.first + 1;

    while (scan < run.last) : (scan += 1) {
        const kind = emitter.raw[scan];
        const spelling = emitter.tokens[scan].text(emitter.source);
        const inner = formats - 1;

        switch (kind) {
            .string_bytes, .string_plain => if (string_quoted(spelling)) return true,
            .f_string_start => {
                if (formats == format_nest_max) return false;

                const rest = spelling[prefix_of(spelling)..];

                brackets[formats] = 0;
                quotes[formats] = if (rest.len == triple_double.len) rest[0] else 0;
                formats += 1;
            },
            .f_string_end => {
                assert(formats > 1);

                formats -= 1;
            },
            .f_string_middle => {
                const literal = inner > 0 and brackets[inner] == 0 and quotes[inner] != 0;
                if (!literal) continue;
                if (std.mem.findScalar(u8, spelling, quotes[inner]) != null) return true;
            },
            else => {
                if (is_open(kind)) brackets[inner] += 1;
                if (is_close(kind)) brackets[inner] -|= 1;
            },
        }
    }

    assert(formats == 1);

    return false;
}

fn string_quoted(spelling: []const u8) bool {
    assert(spelling.len > 0);

    const rest = spelling[prefix_of(spelling)..];

    if (!string_tripled(spelling)) return false;
    if (rest.len < 2 * triple_double.len) return false;

    const body = rest[triple_double.len .. rest.len - triple_double.len];
    return std.mem.findScalar(u8, body, rest[0]) != null;
}

fn debug_quotes(emitter: *const Emitter, run: Run) DebugQuotes {
    assert(run.first < run.last);
    assert(emitter.raw[run.first] == .f_string_start);

    var quotes: DebugQuotes = .none;
    var depth: u32 = 0;
    var formats: u32 = 0;
    var scan = run.first;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];

        formats += @intFromBool(kind == .f_string_start);
        formats -= @intFromBool(kind == .f_string_end);

        if (formats != 1) continue;

        const outermost = depth == 0;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (kind != .brace_open) continue;

        const close = debug_close(emitter, scan) orelse continue;

        if (outermost) {
            quotes.hold(emitter.source[emitter.tokens[scan].offset..emitter.tokens[close].end()]);
        } else {
            const brackets: Brackets = .{ .close_at = close, .open_at = scan };

            debug_specification_held(emitter, brackets, &quotes);
        }

        scan = close;
        depth -|= 1;
    }

    return quotes;
}

fn debug_specification_held(
    emitter: *const Emitter,
    brackets: Brackets,
    quotes: *DebugQuotes,
) void {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .brace_open);

    var formats: u32 = 0;

    for (emitter.raw[brackets.open_at..brackets.close_at], brackets.open_at..) |kind, index| {
        formats += @intFromBool(kind == .f_string_start);
        formats -|= @intFromBool(kind == .f_string_end);

        if (formats > 0) continue;
        if (kind != .f_string_middle) continue;

        quotes.hold(emitter.tokens[index].text(emitter.source));
    }

    assert(formats == 0);
}

fn debug_close(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .brace_open);

    const count: u32 = @intCast(emitter.tokens.len);
    var debug = false;
    var depth: u32 = 0;
    var formats: u32 = 0;
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .f_string_start) formats += 1;

        if (kind == .f_string_end) {
            if (formats == 0) return null;

            formats -= 1;

            continue;
        }

        if (formats > 0) continue;

        if (depth == 0) {
            if (kind == .brace_close) return if (debug) scan else null;

            debug = debug or kind == .equal;

            const specified = kind == .bang or kind == .colon;

            if (specified) {
                if (!debug) return null;
            }
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    return null;
}

fn format_quote_tally(
    emitter: *const Emitter,
    run: Run,
    raw: bool,
    preference: u8,
) QuoteTally {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);
    assert(preference == '"' or preference == '\'');

    const other = other_quote(preference);
    var depth: u32 = 0;
    var scan = run.first;
    var tally: QuoteTally = .{ .alone = 0, .wanted = 0 };

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];

        depth += @intFromBool(kind == .f_string_start);

        const counted = kind == .f_string_middle and depth == 1;

        if (counted) {
            const middle = emitter.tokens[scan];
            const body = emitter.source[middle.offset..middle.end()];

            tally.alone += format_quote_count(body, other, raw);
            tally.wanted += format_quote_count(body, preference, raw);
        }

        depth -= @intFromBool(kind == .f_string_end);
    }

    assert(depth == 0);

    return tally;
}

fn opens_format(
    emitter: *Emitter,
    position: u32,
    preference: u8,
    checks: bool,
) error{Overflow}!u8 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .f_string_start);
    assert(preference == 0 or preference == '"' or preference == '\'');

    const opening = emitter.tokens[position];
    const spelling = emitter.source[opening.offset..opening.end()];
    const at = prefix_of(spelling);
    const prefix = prefix_written(spelling[0..at]);
    const triple = spelling.len - at == triple_double.len;
    const chosen = if (preference == 0) 0 else format_quote(emitter, position, preference, checks);
    const quote = if (chosen == 0) spelling[at] else chosen;

    assert(quote == '"' or quote == '\'');

    try emitter.arena.push(prefix.written[0..prefix.count]);
    try emitter.arena.push(quote_spelling(quote, triple));

    return quote;
}

fn opens_quote(
    emitter: *Emitter,
    position: u32,
    state: *const Fields,
    triple: bool,
) error{Overflow}!u8 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .f_string_start);
    assert(state.formats < format_nest_max);

    const configured = emitter.quote.byte();

    if (state.formats == 0) {
        const doubled = triple and configured != 0;
        const preference: u8 = if (doubled) '"' else configured;

        return opens_format(emitter, position, preference, true);
    }

    const parent = state.nests[state.formats - 1];
    const alternates = !parent.triple or triple;
    const wanted = parent.wants(triple, configured);

    return opens_format(emitter, position, wanted, !alternates);
}

pub fn quote_spelling(quote: u8, triple: bool) []const u8 {
    assert(quote == '"' or quote == '\'');

    const tripled_spelling = if (quote == '"') triple_double else triple_single;
    const single_spelling: []const u8 = if (quote == '"') "\"" else "'";

    assert(tripled_spelling[0] == quote);

    return if (triple) tripled_spelling else single_spelling;
}

pub fn respaced(emitter: *Emitter, run: Run, enclosed: bool) Refit {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);

    const bytes = emitter.source[emitter.tokens[run.first].offset..emitter.tokens[run.last].end()];
    const offset = emitter.arena.count();

    const refit = refielded(emitter, run, 0, enclosed) catch |err| switch (err) {
        error.Overflow => false,
    };

    if (!refit) {
        emitter.arena.truncate(offset);

        return .failed;
    }

    const fitted = emitter.written(offset, bytes) orelse return .kept;
    return .{ .fitted = fitted };
}

pub fn respecified(
    emitter: *Emitter,
    range: Range,
    quote: u8,
    raw: bool,
) error{Overflow}!bool {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .colon);
    assert(quote == 0 or quote == '"' or quote == '\'');

    var state: Fields = .none;

    state.brackets[0] = .brace_open;
    state.depth = 1;
    state.formats = 1;
    state.nests[0] = .none;
    state.nests[0].preserves = quote == 0;
    state.nests[0].quote = quote;
    state.nests[0].raw = raw;

    for (range.start..range.end) |index| {
        const scan: u32 = @intCast(index);
        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;
        if (kind == .comment) return false;

        const nested = kind == .f_string_end or kind == .f_string_middle or
            kind == .f_string_start;

        const fitted = if (nested)
            try renested(emitter, scan, 0, &state)
        else
            try refield(emitter, scan, &state);

        if (!fitted) return false;

        for (0..bracket_depth_max) |_| {
            if (!state.powers.closes(scan)) break;

            try emitter.arena.push(paren_close);

            state.previous = .paren_close;
        }
    }

    assert(state.formats <= format_nest_max);

    return state.formats == 1 and state.depth == 1;
}

pub fn refielded(
    emitter: *Emitter,
    run: Run,
    imposed: u8,
    enclosed: bool,
) error{Overflow}!bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.tokens.len);
    assert(imposed == 0 or imposed == '"' or imposed == '\'');

    var state: Fields = .none;
    var scan = run.first;

    state.enclosed = enclosed;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];
        const piece = emitter.tokens[scan];
        const spelling = emitter.source[piece.offset..piece.end()];
        const lined = std.mem.findScalar(u8, spelling, '\n');
        const multiline = kind != .f_string_middle and lined != null;
        if (multiline) return false;
        if (kind == .comment) return false;

        if (opens_field(&state, kind)) {
            if (debug_close(emitter, scan)) |close| {
                const brackets: Brackets = .{ .close_at = close, .open_at = scan };

                try verbatim_written(emitter, brackets, &state);

                scan = close;

                continue;
            }
        }

        const fitted = switch (kind) {
            .f_string_end, .f_string_middle, .f_string_start => try renested(
                emitter,
                scan,
                imposed,
                &state,
            ),
            else => try refield(emitter, scan, &state),
        };

        if (!fitted) return false;

        for (0..bracket_depth_max) |_| {
            if (!state.powers.closes(scan)) break;

            try emitter.arena.push(paren_close);

            state.previous = .paren_close;
        }
    }

    assert(state.formats <= format_nest_max);

    return state.formats == 0;
}

fn opens_field(state: *const Fields, kind: Kind) bool {
    assert(state.depth <= bracket_depth_max);
    assert(state.formats <= format_nest_max);

    if (kind != .brace_open) return false;
    if (state.formats == 0) return false;
    if (state.depth == 0) return true;
    if (state.depth == 1) return state.held.specification;

    const after = state.previous == null or state.previous == .colon;
    return after and state.brackets[state.depth - 1] == .colon;
}

fn verbatim_written(
    emitter: *Emitter,
    brackets: Brackets,
    state: *Fields,
) error{Overflow}!void {
    assert(brackets.open_at < brackets.close_at);
    assert(state.formats > 0);

    const open_offset = emitter.tokens[brackets.open_at].offset;
    const close_end = emitter.tokens[brackets.close_at].end();
    const verbatim = emitter.source[open_offset..close_end];

    const blank = if (state.previous) |word|
        fielded(.{ .kind = .brace_open, .previous = word }, &state.held, false)
    else
        false;

    if (blank) try emitter.arena.push(" ");

    try emitter.arena.push(verbatim);

    if (state.depth == 0) state.held = .none;

    state.held.operand = true;

    state.previous = .brace_close;
}

fn renested(
    emitter: *Emitter,
    position: u32,
    imposed: u8,
    state: *Fields,
) error{Overflow}!bool {
    assert(position < emitter.raw.len);
    assert(state.formats <= format_nest_max);
    assert(imposed == 0 or imposed == '"' or imposed == '\'');

    const kind = emitter.raw[position];

    if (kind == .f_string_start) return renested_start(emitter, position, imposed, state);
    if (state.formats == 0) return false;

    const inner = state.formats - 1;
    const nest = state.nests[inner];

    if (kind == .f_string_middle) {
        const piece = emitter.tokens[position];
        const spelling = emitter.source[piece.offset..piece.end()];

        try middle_written(emitter, spelling, &nest);

        if (state.depth == nest.base) state.held = .none;

        state.previous = null;

        return true;
    }

    const imposing = inner == 0 and imposed != 0;
    const delimited = !imposing and !nest.joined;

    if (delimited) try emitter.arena.push(quote_spelling(nest.quote, nest.triple));

    state.depth = nest.base;
    state.formats = inner;
    state.held = nest.field;
    state.held.operand = true;
    state.held.prefixed = false;
    state.previous = if (inner > 0) .f_string_end else null;

    if (nest.joined) try join_closed(emitter, position, &state.nests[inner - 1]);

    assert(state.formats < format_nest_max);

    return true;
}

fn middle_written(emitter: *Emitter, spelling: []const u8, nest: *const Nest) error{Overflow}!void {
    assert(spelling.len <= std.math.maxInt(u32));
    if (nest.triple) assert(nest.quote != 0);

    const verbatim = nest.raw or nest.quote == 0;

    if (verbatim) return emitter.arena.push(spelling);
    if (nest.triple) return escaped(emitter.arena, spelling, .{ .raw = false, .unicode = true });
    return quoted_body(emitter.arena, spelling, nest.quote, true);
}

fn renested_start(
    emitter: *Emitter,
    position: u32,
    imposed: u8,
    state: *Fields,
) error{Overflow}!bool {
    assert(emitter.raw[position] == .f_string_start);
    assert(imposed == 0 or imposed == '"' or imposed == '\'');
    assert(state.formats <= format_nest_max);

    if (state.formats == format_nest_max) return error.Overflow;

    const parent: ?*Nest = if (state.formats > 0) &state.nests[state.formats - 1] else null;
    const joining = if (parent) |nest| nest.join.active() else false;

    if (!joining) {
        const blank = if (state.previous) |word|
            fielded(.{ .kind = .f_string_start, .previous = word }, &state.held, false)
        else
            false;

        if (blank) try emitter.arena.push(" ");
        if (parent) |nest| _ = try join_started(emitter, position, nest);
    }

    try opens_nest(emitter, position, imposed, state);

    return true;
}

fn join_of(emitter: *const Emitter, position: u32, want: u8) ?Join {
    assert(position < emitter.raw.len);
    assert(want == 0 or want == '"' or want == '\'');

    const end = emitter.concat_end(position) orelse return null;
    const marks = emitter.marks_of(.{ .first = position, .last = end }) orelse return null;
    const spelling = emitter.tokens[position].text(emitter.source);
    const wanted = if (want == 0) spelling[prefix_of(spelling)] else want;
    const run: Run = .{ .first = position, .last = end };
    const quoted = join_quote_wanted(emitter, run, marks.format, wanted);
    const quote = quoted orelse return null;

    assert(end > position);
    assert(quote == '"' or quote == '\'');

    return .{
        .bytes = marks.bytes,
        .end = end,
        .format = marks.format,
        .quote = quote,
        .template = marks.template,
    };
}

pub fn join_quote_wanted(
    emitter: *const Emitter,
    run: Run,
    format: bool,
    wanted: u8,
) ?u8 {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);
    assert(wanted == '"' or wanted == '\'');

    const required = join_required(emitter, run) orelse return null;
    const other = other_quote(wanted);
    var alone: u32 = 0;
    var held: u32 = 0;
    var scan = run.first;

    while (scan <= run.last) {
        _ = emitter.part(scan) orelse return null;

        alone += part_escapes(emitter, scan, other);
        held += part_escapes(emitter, scan, wanted);
        scan = emitter.part_end(scan).? + 1;
    }

    const tallied = if (alone < held) other else wanted;
    const quote = if (required == 0) tallied else required;
    const swaps = !format or join_swaps(emitter, run, quote);
    if (!swaps) return null;
    return quote;
}

fn part_escapes(emitter: *const Emitter, position: u32, quote: u8) u32 {
    assert(position < emitter.raw.len);
    assert(quote != 0);

    const end = emitter.part_end(position).?;

    if (emitter.raw[position] != .f_string_start) {
        const spelling = emitter.tokens[position].text(emitter.source);
        const counted = escapes_of(spelling[prefix_of(spelling) + 1 .. spelling.len - 1], quote);

        assert(counted <= spelling.len);

        return counted;
    }

    var depth: u32 = 0;
    var found: u32 = 0;
    var scan = position;

    while (scan <= end) : (scan += 1) {
        const kind = emitter.raw[scan];

        depth += @intFromBool(kind == .f_string_start);

        const counted = kind == .f_string_middle and depth == 1;

        if (counted) {
            const middle = emitter.tokens[scan];

            found += escapes_of(emitter.source[middle.offset..middle.end()], quote);
        }

        depth -= @intFromBool(kind == .f_string_end);
    }

    assert(depth == 0);
    assert(found <= emitter.tokens[end].end() - emitter.tokens[position].offset);

    return found;
}

fn join_swaps(emitter: *const Emitter, run: Run, quote: u8) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);
    assert(quote == '"' or quote == '\'');

    var scan = run.first;

    while (scan <= run.last) {
        const piece = emitter.part(scan) orelse return false;
        const spelling = piece.text(emitter.source);
        const at = prefix_of(spelling);
        const plain = emitter.raw[scan] != .f_string_start;
        const swapped = spelling[at] != quote;
        const body = spelling[at + 1 .. spelling.len - 1];
        const clashes = std.mem.findScalar(u8, body, quote) != null;
        const refused = plain and swapped and clashes;
        if (refused) return false;

        scan = emitter.part_end(scan).? + 1;
    }

    return true;
}

pub fn written_join(emitter: *Emitter, run: Run, marks: JoinMarks) ?Span {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);
    if (marks.template) assert(marks.format);

    const quote = emitter.join_quote(run, marks.format) orelse return null;
    const offset = emitter.arena.count();

    written_join_prefix(emitter, marks) catch |err| switch (err) {
        error.Overflow => {
            emitter.arena.truncate(offset);

            return null;
        },
    };

    const complete = written_join_quoted(
        emitter,
        run,
        marks.format,
        quote,
    ) catch |err| switch (err) {
        error.Overflow => false,
    };

    if (!complete) {
        emitter.arena.truncate(offset);

        return null;
    }

    assert(emitter.arena.count() > offset);

    return .{ .offset = offset, .length = emitter.arena.count() - offset };
}

fn written_join_prefix(emitter: *Emitter, marks: JoinMarks) error{Overflow}!void {
    if (marks.template) assert(marks.format);

    const offset = emitter.arena.count();
    const letter = if (marks.template) "t" else "f";

    if (marks.bytes) try emitter.arena.push("b");
    if (marks.format) try emitter.arena.push(letter);

    assert(emitter.arena.count() >= offset);
    assert(emitter.arena.count() - offset <= 2);
}

fn written_join_quoted(
    emitter: *Emitter,
    run: Run,
    format: bool,
    quote: u8,
) error{Overflow}!bool {
    assert(run.first <= run.last);
    assert(quote != 0);

    try emitter.arena.push_byte(quote);

    var scan = run.first;

    while (scan <= run.last) {
        const stop = emitter.part_end(scan).?;

        if (emitter.raw[scan] == .f_string_start) {
            const enclosed = interpolated.field_enclosed(emitter);
            const part_run: Run = .{ .first = scan, .last = stop };
            const refit = try refielded(emitter, part_run, quote, enclosed);
            if (!refit) return false;

            scan = stop + 1;

            continue;
        }

        const held = emitter.part(scan) orelse unreachable;
        if (!joined_part(emitter, held.text(emitter.source), format, quote)) return false;

        scan = stop + 1;
    }

    try emitter.arena.push_byte(quote);

    return true;
}

pub fn join_required(emitter: *const Emitter, run: Run) ?u8 {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    var required: u8 = 0;
    var scan = run.first;

    while (scan <= run.last) {
        const last = emitter.part_end(scan) orelse return null;
        const spelling = emitter.tokens[scan].text(emitter.source);
        const own = spelling[prefix_of(spelling)];
        const formats = emitter.raw[scan] == .f_string_start;
        const part_run: Run = .{ .first = scan, .last = last };
        const preserved = formats and quote_preserved(emitter, part_run, own);
        const clashes = preserved and required != 0 and required != own;

        if (clashes) return null;
        if (preserved) required = own;

        scan = last + 1;
    }

    if (required != 0) assert(required == '"' or required == '\'');

    return required;
}

fn quote_preserved(emitter: *const Emitter, run: Run, own: u8) bool {
    assert(run.first < run.last);
    assert(own == '"' or own == '\'');

    if (debug_quotes(emitter, run).holds(other_quote(own))) return true;
    return literal_quoted(emitter, run);
}

fn join_started(emitter: *Emitter, position: u32, nest: *Nest) error{Overflow}!bool {
    assert(position < emitter.raw.len);
    assert(!nest.join.active());

    const want = nest.wants(false, emitter.quote.byte());
    const join = join_of(emitter, position, want) orelse return false;
    const letter: []const u8 = if (join.template) "t" else "f";

    if (join.bytes) try emitter.arena.push("b");
    if (join.format) try emitter.arena.push(letter);

    try emitter.arena.push_byte(join.quote);

    nest.join = join;

    assert(nest.join.active());

    return true;
}

fn joined_body(emitter: *Emitter, position: u32, join: Join) error{Overflow}!void {
    assert(join.active());
    assert(emitter.raw[position] == .string_bytes or emitter.raw[position] == .string_plain);

    const spelling = emitter.tokens[position].text(emitter.source);
    const at = prefix_of(spelling);
    const body = spelling[at + 1 .. spelling.len - 1];

    assert(body.len + at + 2 == spelling.len);

    if (join.format) return quoted_braced(emitter.arena, body, join.quote, !join.bytes);
    return quoted_body(emitter.arena, body, join.quote, !join.bytes);
}

pub fn joined_part(emitter: *Emitter, spelling: []const u8, format: bool, quote: u8) bool {
    assert(spelling.len >= 2);
    assert(quote == '"' or quote == '\'');

    const at = prefix_of(spelling);
    const prefix = spelling[0..at];
    const body = spelling[at + 1 .. spelling.len - 1];
    const template = std.mem.findAny(u8, prefix, "Tt") != null;
    const raw = std.mem.findAny(u8, prefix, "Rr") != null;
    const copied = template and !raw and std.mem.findAny(u8, body, "\\\"'") == null;
    const braced = format and !copied and std.mem.findAny(u8, body, "{}") != null;
    const unicode = std.mem.findAny(u8, prefix, "Bb") == null;
    const refused = braced and template;
    if (refused) return false;

    if (braced) {
        quoted_braced(emitter.arena, body, quote, unicode) catch |err| switch (err) {
            error.Overflow => return false,
        };
    } else {
        quoted_body(emitter.arena, body, quote, unicode) catch |err| switch (err) {
            error.Overflow => return false,
        };
    }

    return true;
}

pub fn part_braces(spelling: []const u8, format: bool) u32 {
    assert(spelling.len >= 2);

    const at = prefix_of(spelling);
    const template = std.mem.findAny(u8, spelling[0..at], "Tt") != null;
    const unicode = std.mem.findAny(u8, spelling[0..at], "Bb") == null;

    assert(at + 2 <= spelling.len);

    if (!format) return 0;
    if (template) return 0;
    return braces_of(spelling[at + 1 .. spelling.len - 1], unicode);
}

pub fn chain_braces(emitter: *const Emitter, run: Run) u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    var braces: u32 = 0;
    var extent: u32 = 0;
    var scan = run.first;

    for (run.first..run.last + 1) |_| {
        if (scan > run.last) break;

        if (!is_string_start(emitter.raw[scan])) {
            scan += 1;

            continue;
        }

        const last = emitter.part_end(scan) orelse break;
        const end = emitter.concat_end(scan) orelse last;
        const marks = emitter.marks_of(.{ .first = scan, .last = end });
        const format = if (marks) |held| held.format else false;

        braces += concat_braces(emitter, .{ .first = scan, .last = end }, format);
        extent += emitter.tokens[end].end() - emitter.tokens[scan].offset;
        scan = end + 1;
    }

    assert(braces <= extent);

    return braces;
}

fn concat_braces(emitter: *const Emitter, run: Run, format: bool) u32 {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    var braces: u32 = 0;
    var spelled: u32 = 0;
    var scan = run.first;

    for (run.first..run.last + 1) |_| {
        if (scan > run.last) break;

        const last = emitter.part_end(scan) orelse break;
        const spelling = emitter.tokens[scan].text(emitter.source);
        const plain = emitter.raw[scan] != .f_string_start;

        if (plain) braces += part_braces(spelling, format);

        spelled += @intCast(spelling.len);
        scan = last + 1;
    }

    assert(braces <= spelled);

    return braces;
}

fn join_closed(emitter: *Emitter, position: u32, nest: *Nest) error{Overflow}!void {
    assert(nest.join.active());
    assert(position <= nest.join.end);

    if (position < nest.join.end) return;

    try emitter.arena.push_byte(nest.join.quote);

    nest.join = .none;
}

fn opens_nest(
    emitter: *Emitter,
    position: u32,
    imposed: u8,
    state: *Fields,
) error{Overflow}!void {
    assert(state.formats < format_nest_max);
    assert(emitter.raw[position] == .f_string_start);
    assert(imposed == 0 or imposed == '"' or imposed == '\'');

    const opening = emitter.tokens[position];
    const spelling = emitter.source[opening.offset..opening.end()];
    const at = prefix_of(spelling);
    const formats = state.formats;
    const imposing = formats == 0 and imposed != 0;
    const joined = formats > 0 and state.nests[formats - 1].join.active();
    const raw = std.mem.findAny(u8, spelling[0..at], "Rr") != null;
    const triple = spelling.len - at == triple_double.len;

    const quote = if (imposing)
        imposed
    else if (joined)
        state.nests[formats - 1].join.quote
    else
        try opens_quote(emitter, position, state, triple);

    assert(quote == '"' or quote == '\'');

    state.nests[formats] = .{
        .base = state.depth,
        .field = state.held,
        .join = .none,
        .joined = joined,
        .preserves = formats > 0 or state.enclosed,
        .quote = quote,
        .raw = raw,
        .triple = triple,
    };

    state.depth = 0;
    state.formats = formats + 1;
    state.held = .none;
    state.previous = null;

    assert(state.formats <= format_nest_max);
}

fn refield(emitter: *Emitter, position: u32, state: *Fields) error{Overflow}!bool {
    assert(position < emitter.raw.len);
    assert(state.formats <= format_nest_max);

    if (state.formats == 0) return false;
    if (drops_trailing_comma(emitter, position, state)) return true;

    const joining = state.nests[state.formats - 1].join.active();
    if (joining) return refield_joined(emitter, position, state);

    const kind = emitter.raw[position];
    const hugs = kind == .star_star and power.hugs(emitter, position);
    const closes_field = kind == .brace_close and state.depth == 1;

    const blank = if (closes_field)
        state.held.leftmost and !state.held.specification and !state.held.converted
    else
        sliced_space(emitter, position, state.previous) orelse if (state.previous) |word|
            fielded(.{ .kind = kind, .previous = word }, &state.held, hugs)
        else
            false;

    const powered_end = power.powered_after(emitter, position, state.previous);

    if (blank) try emitter.arena.push(" ");
    if (state.held.tupled == position) try emitter.arena.push(")");

    const opens = opens_field(state, kind);
    const outermost = state.depth == 0;
    const step: TokenStep = .{ .kind = kind, .previous = state.previous };

    try refield_text(emitter, position, state);
    try fielding(step, &state.brackets, &state.depth, &state.held);

    state.held.hugged = hugs;

    if (opens) {
        state.held.tupled = field_tuple(emitter, position);

        if (outermost) {
            state.held.leftmost = state.held.tupled == null and
                emitter.next_kind(position) == .brace_open;
        }
    }

    state.previous = kind;

    if (opens) {
        if (state.held.tupled != null) {
            try emitter.arena.push("(");

            state.previous = .paren_open;
        }
    }

    if (powered_end) |end| {
        const negated = kind == .not_keyword;

        try state.powers.push(end);
        try emitter.arena.push(if (negated) paren_open else paren_head);

        state.previous = .paren_open;
    }

    return true;
}

fn refield_text(emitter: *Emitter, position: u32, state: *Fields) error{Overflow}!void {
    assert(position < emitter.raw.len);
    assert(state.formats > 0);

    const kind = emitter.raw[position];
    const spelling = emitter.tokens[position].text(emitter.source);
    const stringed = kind == .string_bytes or kind == .string_plain;

    if (stringed) {
        const nest = &state.nests[state.formats - 1];
        const joined = try join_started(emitter, position, nest);
        if (joined) return joined_body(emitter, position, nest.join);

        const wanted = nest.wants(string_tripled(spelling), emitter.quote.byte());
        const preference: QuotePreference = if (wanted == 0) .preserve else preferring(wanted);

        return relettered(emitter.arena, spelling, preference);
    }

    if (is_number(kind)) return numbered(emitter.arena, spelling);
    return emitter.arena.push(spelling);
}

fn string_tripled(spelling: []const u8) bool {
    assert(spelling.len > 0);

    const rest = spelling[prefix_of(spelling)..];
    const tripled = std.mem.startsWith(u8, rest, triple_double) or
        std.mem.startsWith(u8, rest, triple_single);

    if (tripled) assert(rest.len >= triple_double.len);

    return tripled;
}

fn refield_joined(emitter: *Emitter, position: u32, state: *Fields) error{Overflow}!bool {
    assert(position < emitter.raw.len);
    assert(state.formats > 0);
    assert(state.nests[state.formats - 1].join.active());

    const kind = emitter.raw[position];
    const nest = &state.nests[state.formats - 1];

    assert(kind == .string_bytes or kind == .string_plain);
    assert(position <= nest.join.end);

    try joined_body(emitter, position, nest.join);
    try join_closed(emitter, position, nest);
    try fielding(
        .{ .kind = kind, .previous = state.previous },
        &state.brackets,
        &state.depth,
        &state.held,
    );

    state.held.hugged = false;
    state.previous = kind;

    return true;
}

fn drops_trailing_comma(emitter: *const Emitter, position: u32, state: *const Fields) bool {
    assert(position < emitter.raw.len);
    assert(state.formats <= format_nest_max);

    if (emitter.raw[position] != .comma) return false;
    if (state.depth == 0) return false;

    const specced = std.mem.findScalar(Kind, state.brackets[1..state.depth], .colon) != null;
    const trailed = !specced and (state.held.specification or state.held.converted);
    if (trailed) return false;

    const next = emitter.next_kind(position) orelse return false;
    const topmost = state.depth == 1 or state.brackets[state.depth - 1] == .colon;

    if (topmost) {
        const ends_field = next == .brace_close or next == .bang or next == .colon;
        if (!ends_field) return false;
        return state.held.tupled == null;
    }

    if (next == .brace_close) return true;

    const bracket_end = next == .paren_close or next == .bracket_close;
    if (!bracket_end) return false;

    var depth: u32 = 0;
    var earlier_commas: u32 = 0;
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;

        if (is_close(kind)) {
            depth += 1;

            continue;
        }

        if (is_open(kind)) {
            if (depth > 0) {
                depth -= 1;

                continue;
            }

            if (earlier_commas > 0) return true;

            const preceded = operand_before(emitter, scan);

            if (kind == .paren_open) return preceded;
            if (kind == .bracket_open) return !preceded;
            return false;
        }

        if (depth == 0) {
            if (kind == .comma) earlier_commas += 1;
        }
    }

    return false;
}

fn operand_before(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(is_open(emitter.raw[position]));

    if (position == 0) return false;

    const prior = significant_previous(emitter, position) orelse return false;
    return ends_operand(emitter.raw[prior]);
}

fn sliced_space(emitter: *const Emitter, position: u32, previous: ?Kind) ?bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);
    if (previous) |held| assert(held.is_token());

    const word = previous orelse return null;
    const kind = emitter.raw[position];
    if (is_close(kind)) return null;

    if (kind == .colon) {
        const complex = slice.colon(emitter, position) orelse return null;

        if (word == .comma) return true;
        if (word == .colon) return complex and emitter.next_kind(position) == .bracket_close;
        return complex and !is_open(word);
    }

    if (word != .colon) return null;
    if (position == 0) return null;

    const colon = significant_previous(emitter, position) orelse return null;
    if (emitter.raw[colon] != .colon) return null;

    const complex = slice.colon(emitter, colon) orelse return null;
    return complex and kind != .colon;
}

fn significant_previous(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(position > 0);

    var scan = position;

    while (scan > 0) {
        scan -= 1;

        if (!is_layout(emitter.raw[scan])) return scan;
    }

    return null;
}

pub fn field_tuple(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw[position] == .brace_open);

    const count: u32 = @intCast(emitter.tokens.len);
    var comma_at: ?u32 = null;
    var depth: u32 = 0;
    var last: ?u32 = null;
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;

        const equals = depth == 0 and kind == .equal;
        const ended = depth == 0 and (is_close(kind) or kind == .bang or kind == .colon);

        if (equals) return null;
        if (ended) return if (comma_at == last) scan else null;

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -= 1;

        const separated = depth == 0 and kind == .comma;

        if (separated) {
            if (comma_at != null) return null;

            comma_at = scan;
        }

        last = scan;
    }

    return null;
}

test "a field tracks its brackets and the spacing inside them" {
    var state: Fields = .none;

    try fielding(
        .{ .kind = .brace_open, .previous = null },
        &state.brackets,
        &state.depth,
        &state.held,
    );
    try std.testing.expectEqual(@as(u32, 1), state.depth);
    try std.testing.expectEqual(Kind.brace_open, state.brackets[0]);
    try fielding(
        .{ .kind = .identifier, .previous = .brace_open },
        &state.brackets,
        &state.depth,
        &state.held,
    );
    try std.testing.expect(state.held.operand);
    try fielding(
        .{ .kind = .colon, .previous = .identifier },
        &state.brackets,
        &state.depth,
        &state.held,
    );
    try std.testing.expect(state.held.specification);
    try fielding(
        .{ .kind = .brace_open, .previous = .colon },
        &state.brackets,
        &state.depth,
        &state.held,
    );
    try std.testing.expectEqual(Kind.colon, state.brackets[1]);
    try std.testing.expect(!state.held.mapped);
    try fielding(
        .{ .kind = .brace_close, .previous = .brace_open },
        &state.brackets,
        &state.depth,
        &state.held,
    );
    try std.testing.expect(!state.held.stacked);
    try std.testing.expectEqual(@as(u32, 1), state.depth);
    try fielding(
        .{ .kind = .lambda_keyword, .previous = .comma },
        &state.brackets,
        &state.depth,
        &state.held,
    );
    try std.testing.expect(state.held.lambda);
    try fielding(
        .{ .kind = .minus, .previous = .colon },
        &state.brackets,
        &state.depth,
        &state.held,
    );
    try std.testing.expect(!state.held.lambda);
    try std.testing.expect(state.held.prefixed);

    state.depth = bracket_depth_max;

    const deep = fielding(
        .{ .kind = .paren_open, .previous = .comma },
        &state.brackets,
        &state.depth,
        &state.held,
    );

    try std.testing.expectError(error.Overflow, deep);
    try std.testing.expectEqual(bracket_depth_max, state.depth);
}

test "a field blank stands where the field spacing puts one" {
    const expect = std.testing.expect;
    const none: Field = .none;
    var in_lambda: Field = .none;
    var in_operand: Field = .none;

    in_lambda.lambda = true;
    in_operand.operand = true;

    try expect(fielded(.{ .kind = .brace_open, .previous = .brace_open }, &none, false));
    try expect(!fielded(.{ .kind = .comma, .previous = .identifier }, &none, false));
    try expect(fielded(.{ .kind = .plus, .previous = .identifier }, &none, false));
    try expect(fielded(.{ .kind = .identifier, .previous = .colon }, &in_lambda, false));
    try expect(!fielded(.{ .kind = .identifier, .previous = .colon }, &none, false));
    try expect(!fielded(.{ .kind = .equal, .previous = .identifier }, &none, false));
    try expect(!fielded(.{ .kind = .paren_open, .previous = .identifier }, &in_operand, false));
    try expect(fielded(.{ .kind = .paren_open, .previous = .identifier }, &none, false));
    try expect(fielded(.{ .kind = .in_keyword, .previous = .identifier }, &in_operand, false));
    try expect(!fielded(.{ .kind = .identifier, .previous = .paren_open }, &none, false));
    try expect(fielded(.{ .kind = .star_star, .previous = .comma }, &none, false));
    try expect(!fielded(.{ .kind = .star_star, .previous = .identifier }, &in_operand, true));
    try expect(fielded(.{ .kind = .star_star, .previous = .identifier }, &in_operand, false));
}

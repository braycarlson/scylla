const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const clause = @import("clause.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const jsx = @import("jsx.zig");
const join = @import("join.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");
const wrapping = @import("wrap.zig");
const Emitter = core.Emitter;

pub const ReturnColons = struct {
    entries: [return_colon_cache_count]ReturnColon,
    generation: u32,

    pub fn init(colons: *ReturnColons) void {
        colons.generation = 1;

        for (&colons.entries) |*entry| entry.generation = 0;

        assert(colons.generation > 0);
        assert(colons.entries[0].generation != colons.generation);
    }

    pub fn begin(colons: *ReturnColons) void {
        assert(colons.generation > 0);
        assert(colons.generation < std.math.maxInt(u32));

        colons.generation += 1;
    }
};

const AheadSkip = union(enum) { next: u32, none, stop };

const ReturnColon = struct {
    colon: u32,
    answer: bool,
    generation: u32,
};

const TypeBranches = struct {
    answers: u32,
    questions: u32,

    fn admits(branches: *TypeBranches, text: []const u8) bool {
        assert(text.len > 0);
        assert(branches.answers <= std.math.maxInt(u32) - 1);

        if (walk.eql(text, "extends")) {
            branches.questions += 1;
        } else if (walk.eql(text, "?")) {
            if (branches.questions == 0) return false;

            branches.questions -= 1;
            branches.answers += 1;
        } else if (walk.eql(text, ":")) {
            if (branches.answers == 0) return false;

            branches.answers -= 1;
        } else {}

        return true;
    }
};

const TernaryEndScan = struct {
    clean: bool,
    has_jumps: bool,
    held: ?u32,
    owed_max: u32,
    scan: u32,

    fn abort(bounds: struct { owed_max: u32, scan: u32 }) TernaryEndScan {
        assert(bounds.owed_max < std.math.maxInt(u32));
        assert(bounds.scan < std.math.maxInt(u32));

        return .{
            .clean = false,
            .has_jumps = true,
            .held = null,
            .owed_max = bounds.owed_max,
            .scan = bounds.scan,
        };
    }
};

const EndJump = enum { jumped, none, stop, unpaired };

const Unit = union(enum) {
    absent,
    jump: u32,
    unpaired,
};

const TernaryAheadScan = struct {
    clean: bool,
    found: ?u32,
    has_jumps: bool,
    stop: u32,

    fn abort(stop: u32) TernaryAheadScan {
        assert(stop < std.math.maxInt(u32));

        return .{ .clean = false, .found = null, .has_jumps = true, .stop = stop };
    }
};

const AheadJump = union(enum) { ended, next: u32, none, stop };

const binary_operators: []const []const u8 = &.{
    "!=",
    "!==",
    "%",
    "&",
    "&&",
    "*",
    "**",
    "+",
    "-",
    "/",
    "<",
    "<<",
    "<=",
    "==",
    "===",
    ">",
    ">=",
    ">>",
    ">>>",
    "^",
    "in",
    "instanceof",
    "|",
    "||",
    "??",
};

const branch_comment_max: u32 = 16;
const return_colon_cache_count: u32 = 1 << 12;
const return_colon_stops: []const []const u8 = &.{ ",", ";", "=" };
const return_scan_max: u32 = 256;
const ternary_chain_max: u32 = 1 << 8;
const ternary_nest_max: u32 = 16;
const ternary_stop_words: []const []const u8 = &.{
    "as",
    "case",
    "do",
    "else",
    "return",
    "satisfies",
    "throw",
};

const test_infixes: []const []const u8 = &.{ "as", "extends", "of", "satisfies" };

pub fn ternaried(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.ternary_colon) return false;

    if (emitter.tokens[step.position].is_punctuation(.colon)) {
        if (ternary(emitter, step.position)) return true;
    }

    if (!emitter.tokens[step.previous].is_punctuation(.colon)) return false;
    return ternary(emitter, step.previous);
}

pub fn ternary(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var depth = emitter.depth;

    while (depth > 0) : (depth -= 1) {
        const frame = &emitter.nest[depth - 1];

        if (frame.close > colon) {
            if (frame.open < colon) break;
        }
    }

    const stop = if (depth == 0) 0 else emitter.nest[depth - 1].open;
    return ternary_within(emitter, .{ .colon = colon, .stop = stop });
}

pub fn ternary_within(emitter: *const Emitter, bounds: struct { colon: u32, stop: u32 }) bool {
    assert(bounds.colon < emitter.count);
    assert(bounds.stop < emitter.count);

    if (core.memo_found(
        emitter,
        .ternary_within,
        .{ .argument = bounds.stop, .position = bounds.colon },
    )) |answer| return answer == 1;

    const found =
        ternary_question(emitter, .{ .colon = bounds.colon, .stop = bounds.stop }) != null;

    core.memo_store(
        emitter,
        .ternary_within,
        .{ .answer = @intFromBool(found), .argument = bounds.stop, .position = bounds.colon },
    );

    return found;
}

pub fn ternary_question(emitter: *const Emitter, bounds: struct { colon: u32, stop: u32 }) ?u32 {
    assert(bounds.colon < emitter.count);
    assert(bounds.stop < emitter.count);

    if (annotating(emitter, bounds.colon)) return null;

    var depth: u32 = 0;
    var owed: u32 = 0;
    var scan = bounds.colon;

    while (scan > bounds.stop) {
        assert(scan <= bounds.colon);

        scan -= 1;

        const kind = emitter.tokens[scan].kind;

        if (walk.is_close(kind)) {
            const parted = depth == 0 and edge.statement_bodied(emitter, scan);
            if (parted) return null;

            const jumped = if (depth == 0) ternary_jumped(emitter, scan) else null;

            if (jumped) |open| {
                scan = open;

                continue;
            }

            depth += 1;

            continue;
        }

        if (bind.bracket_opens(emitter, scan)) {
            const enclosed = depth == 0 and split.unsourced(emitter);
            if (enclosed) return null;

            depth -|= 1;

            continue;
        }

        if (depth > 0) continue;
        if (kind == .string) continue;

        if (ternary_question_ended(emitter, .{ .colon = bounds.colon, .scan = scan })) return null;

        const bytes = emitter.tokens[scan].text(emitter.source);
        const owing = walk.eql(bytes, ":") and !annotating(emitter, scan);

        if (owing) {
            owed += 1;

            continue;
        }

        const branching = walk.eql(bytes, "?") and !optional(emitter, scan);

        if (branching) {
            if (owed == 0) return scan;

            owed -= 1;
        }
    }

    return null;
}

fn ternary_question_ended(emitter: *const Emitter, at: struct { colon: u32, scan: u32 }) bool {
    assert(at.scan < at.colon);
    assert(at.colon < emitter.count);

    if (emitter.tokens[at.scan].is_punctuation(.semicolon)) return true;
    if (!emitter.tokens[at.scan].is_punctuation(.comma)) return false;

    return emitter.brackets.angles_at(at.scan) <= emitter.brackets.angles_at(at.colon);
}

fn annotating(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (return_colon(emitter, colon)) return true;

    const before = comment.back(emitter, colon) orelse return false;
    if (!emitter.tokens[before].is_punctuation(.paren_close)) return false;
    return body.functioned(emitter, before);
}

fn ternary_jumped(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(walk.is_close(emitter.tokens[close].kind));

    const open = emitter.brackets.open_of(close) orelse return null;

    assert(open < close);

    assert(open < close);

    if (walk.is_open(emitter.tokens[open].kind)) return open;
    if (bind.spans_open(emitter, open)) return open;
    return null;
}

pub fn ternary_blank(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.ternary_parts) return false;

    const text = emitter.tokens[position].text(emitter.source);
    if (walk.eql(text, "?")) return !optional(emitter, position);
    if (walk.eql(text, ":")) return ternary(emitter, position);
    return false;
}

pub fn optional(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const token = emitter.tokens[position];
    if (!walk.eql(token.text(emitter.source), "?")) return true;
    if (token.kind == .string) return true;

    const held = emit.ahead_of(emitter, position) orelse return false;

    assert(held > position);

    const kind = emitter.tokens[held].kind;

    assert(held > position);

    const membered = optional_membered(emitter, held);
    const generic = optional_generic(emitter, .{ .held = held, .position = position });
    const adjacent = optional_adjacent(emitter, .{ .held = held, .position = position });

    const signed = kind.eql(.{ .punctuation = .paren_open }) and adjacent and
        (typed_frame(emitter) or membered);

    if (walk.is_close(kind)) return true;
    if (signed) return true;
    if (generic) return true;
    if (kind.eql(.{ .punctuation = .colon })) return true;
    if (kind.eql(.{ .punctuation = .comma })) return true;
    if (walk.eql(emitter.tokens[held].text(emitter.source), "=")) return true;
    return kind.eql(.{ .punctuation = .semicolon });
}

fn optional_membered(emitter: *const Emitter, held: u32) bool {
    assert(held < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.policy.type_words.len == 0) return false;
    if (emitter.depth == 0) return false;
    if (line.frame(emitter).kind != .block_start) return false;

    const close = join.closing_of(emitter, held) orelse return false;

    assert(close > held);

    const after = emit.ahead_of(emitter, close) orelse return false;

    assert(after > close);
    const kind = emitter.tokens[after].kind;
    if (kind == .block_start) return true;
    if (kind.eql(.{ .punctuation = .colon })) return true;
    return kind.eql(.{ .punctuation = .semicolon });
}

fn optional_adjacent(
    emitter: *const Emitter,
    bounds: struct { held: u32, position: u32 },
) bool {
    assert(bounds.position < bounds.held);
    assert(bounds.held < emitter.count);

    if (split.unsourced(emitter)) {
        return !emit.roled(emitter, bounds.position, brace.role_spaced);
    }

    return emitter.tokens[bounds.position].end() == emitter.tokens[bounds.held].offset;
}

fn optional_generic(emitter: *const Emitter, bounds: struct { held: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.held < emitter.count);
    assert(bounds.held > bounds.position);

    if (emitter.policy.type_words.len == 0) return false;
    if (!walk.eql(emitter.tokens[bounds.held].text(emitter.source), "<")) return false;
    if (!optional_adjacent(
        emitter,
        .{ .held = bounds.held, .position = bounds.position },
    )) return false;
    if (emitter.depth == 0) return false;
    if (line.frame(emitter).kind != .block_start) return false;

    const angle = join.angle_close(emitter, bounds.held) orelse return false;
    const paren = emit.ahead_of(emitter, angle) orelse return false;

    assert(paren > angle);

    if (!emitter.tokens[paren].kind.eql(.{ .punctuation = .paren_open })) return false;

    const close = join.closing_of(emitter, paren) orelse return false;

    assert(close > paren);

    const after = emit.ahead_of(emitter, close) orelse return false;

    assert(after > close);
    const kind = emitter.tokens[after].kind;
    if (kind == .block_start) return true;
    if (kind.eql(.{ .punctuation = .colon })) return true;
    return kind.eql(.{ .punctuation = .semicolon });
}

pub fn comment_wrapped(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return null;

    const previous = emit.back_of(emitter, position) orelse return null;

    assert(previous < position);

    if (emitter.tokens[previous].kind != .comment) return null;

    const wrapped = emitter.wrapped[emitter.wraps_owed - 1];
    const seated = emitter.depth <= wrapped.depth;

    const level = if (emit.is_dot(emitter, position))
        emitter.wraps_indent[emitter.wraps_owed - 1] + 1
    else
        emitter.printed;

    if (wrapped.wrap != .parens) return null;
    if (!seated) return null;
    if (position <= wrapped.start) return null;
    if (position > wrapped.close) return null;
    assert(level < std.math.maxInt(u32));

    return level;
}

fn ternary_nested_led(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (!emitter.policy.chain_simples) return null;

    const held, _ = ternary_linked_at(emitter, position) orelse return null;

    assert(held < emitter.count);

    if (emitter.wrapped[held].wrap != .nested) return null;
    return ternary_wanted(emitter, position);
}

pub fn ternary_forced_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const previous = emitter.previous orelse return null;

    assert(previous < emitter.count);

    const forced =
        (!ternary_source_parted(emitter, .{ .position = position, .previous = previous }) and
            ternary_forced(emitter, position)) or ternary_comment_forced(emitter, position);

    if (!forced) return ternary_nested_led(emitter, position);
    return ternary_forced_seat(emitter, position);
}

fn ternary_forced_seat(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const head = ternary_test(emitter, position);
    const opens = span.line_opened(emitter, head) orelse head;
    const based = lead.leveled_at(emitter, opens) orelse emitter.printed;
    const question = ternary_forced_level_question(emitter, position);

    const bound = opens != head and
        (ternary_bound(emitter, .{ .head = head, .question = question }) or
            ternary_fluid_bound(
                emitter,
                .{ .based = based, .head = head, .opens = opens, .question = question },
            ));

    const lost = !bound and
        ternary_forced_level_lost(emitter, .{ .head = head, .position = position });
    assert(based +| @as(u32, @intFromBool(bound)) +| @as(u32, @intFromBool(lost)) <= emitter.count);

    return based +| @as(u32, @intFromBool(bound)) +| @as(u32, @intFromBool(lost));
}

fn ternary_forced_level_question(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    const held, _ = ternary_linked_at(emitter, position) orelse return position;

    assert(held < emitter.wraps_owed);

    return emitter.wrapped[held].floor;
}

fn ternary_forced_level_lost(
    emitter: *const Emitter,
    bounds: struct { head: u32, position: u32 },
) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.position < emitter.count);

    const held, const link = ternary_linked_at(emitter, bounds.position) orelse return false;

    assert(held < emitter.wraps_owed);

    const at_line = line.at(emitter, bounds.head) orelse return false;
    if (at_line.start -| 1 >= emitter.wrapped[held].floor) return false;

    const severed = link > 0 and emitter.wraps_severed[held];
    if (severed) return true;

    for (0..held) |at| {
        if (!emitter.wraps_severed[at]) continue;
        if (!body_since(emitter, emitter.wrapped[at].depth)) return true;
    }

    return false;
}

fn body_since(emitter: *const Emitter, depth: u32) bool {
    assert(depth <= emitter.depth);
    assert(emitter.depth <= brace.nest_depth_max);

    for (depth..emitter.depth) |held| {
        if (emitter.nest[held].bodied) return true;
    }

    return false;
}

fn ternary_fluid_bound(
    emitter: *const Emitter,
    bounds: struct { based: u32, head: u32, opens: u32, question: u32 },
) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.question < emitter.count);

    if (!ternary_fluid_assigned(emitter, bounds.head)) return false;
    assert(bounds.based < std.math.maxInt(u32));

    const typed = typed_ahead(emitter, .{ .from = bounds.head, .question = bounds.question });
    const parted = ternary_filled_parted(
        emitter,
        .{ .head = bounds.head, .question = bounds.question },
    );

    const last = parted orelse ternary_fluid_last(
        emitter,
        .{ .head = bounds.head, .question = bounds.question },
        typed,
    );
    if (last < bounds.opens) return false;

    const equals = emit.back_of(emitter, bounds.head) orelse return false;
    const start = own.alias_parted(
        emitter,
        .{ .equals = equals, .level = bounds.based, .opens = bounds.opens },
    ) orelse bounds.opens;
    const width = bounds.based * emitter.options.indent_width + span.printed_columns(
        emitter,
        .{ .from = start, .to = last },
    );

    return width > emitter.options.line_width;
}

fn ternary_fluid_assigned(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);

    const held = emit.back_of(emitter, head) orelse return false;

    assert(held < head);

    assert(held < head);

    const assigns = emitter.tokens[held].is_punctuation(.assign) or
        own.compound_assign(emitter, held);

    if (!assigns) return false;
    return !own.alias_refused(emitter, held);
}

fn ternary_fluid_last(
    emitter: *const Emitter,
    bounds: struct { head: u32, question: u32 },
    typed: bool,
) u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.question <= emitter.count);

    var last = bounds.head;
    var scan = bounds.head;

    while (scan < bounds.question) {
        assert(scan < emitter.count);

        const kind = emitter.tokens[scan].kind;

        if (kind != .comment) last = scan;

        const opened = (walk.is_open(kind) or kind == .block_start) and
            join.closing_of(emitter, scan) != emit.ahead_of(emitter, scan);

        const anded = typed and walk.eql(emitter.tokens[scan].text(emitter.source), "&");

        if (opened) break;
        if (anded) break;

        scan += 1;
    }

    return last;
}

fn ternary_bound(emitter: *const Emitter, bounds: struct { head: u32, question: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.question <= emitter.count);

    const before = emit.back_of(emitter, bounds.head) orelse return false;

    assert(before < bounds.head);

    const bound = emitter.tokens[before].is_punctuation(.assign) or
        own.compound_assign(emitter, before);

    if (!bound) return false;
    if (typed_ahead(
        emitter,
        .{ .from = bounds.head, .question = bounds.question },
    )) return own.alias_conditional(emitter, before) != null;
    return ternary_bound_operated(emitter, .{ .head = bounds.head, .question = bounds.question });
}

fn ternary_bound_operated(
    emitter: *const Emitter,
    bounds: struct { head: u32, question: u32 },
) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.question <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.head;

    while (scan < bounds.question) {
        assert(scan < emitter.count);

        const kind = emitter.tokens[scan].kind;
        const opening = bind.bracket_opens(emitter, scan);
        const closing = walk.is_close(kind) or kind == .block_end;
        const operated = depth == 0 and binary_operator(emitter.tokens[scan].text(emitter.source));

        if (opening) {
            depth += 1;
        } else if (closing) {
            depth -|= 1;
        } else if (operated) {
            if (emit.back_of(emitter, scan)) |before| {
                if (walk.ends_operand(emitter.tokens[before].kind)) return true;
            }
        } else {}

        scan += 1;
    }

    return false;
}

fn binary_operator(text: []const u8) bool {
    assert(text.len > 0);

    for (binary_operators) |candidate| {
        if (walk.eql(candidate, text)) return true;
    }

    return false;
}

pub fn ternary_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (!emitter.policy.ternary_levels) return null;

    const text = emitter.tokens[position].text(emitter.source);

    const branched = if (walk.eql(text, "?"))
        !optional(emitter, position)
    else
        walk.eql(text, ":") and ternary(emitter, position);

    if (!branched) return null;
    return ternary_branch_level(emitter, position);
}

pub fn branch_run_columns(emitter: *const Emitter, seat: ?u32) u32 {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    if (seat) |held| assert(held < emitter.count);

    const seated = seat != null and list.argued_seat(emitter, seat.?);
    if (!seated) return 0;

    const room = emitter.options.line_width -| emitter.printed * emitter.options.indent_width;
    var stepped: u32 = 0;

    for (0..emitter.wraps_owed) |held| {
        const wrapped = emitter.wrapped[held];
        if (wrapped.wrap != .ternary) continue;
        if (!emitter.wraps_assigned[held]) continue;
        if (wrapped.start <= emitter.line_first) continue;
        if (emitter.wraps_width[held] <= room) continue;
        if (!ternary_bound(
            emitter,
            .{ .head = wrapped.start, .question = wrapped.floor },
        )) continue;

        stepped += 1;
    }

    const returned = stepped * emitter.options.indent_width + lead.ternary_align_columns(emitter);

    assert(returned < std.math.maxInt(u32));

    return returned;
}

pub fn branch_chain_level(emitter: *const Emitter, seat: u32) u32 {
    assert(seat < emitter.count);

    const head = ternary_test(emitter, seat);

    const level = if (lead.spread(emitter, head)) |held|
        held[1] +| 1
    else
        ternary_level(emitter, seat) orelse emitter.printed;

    const returned = level +| lead.spread_levels(emitter) +| lead.chain_levels(emitter) +|
        wrapping.seated_runs(emitter, head);

    assert(returned < std.math.maxInt(u32));

    return returned;
}

pub fn branch_dropped(emitter: *const Emitter, seat: u32) u32 {
    assert(seat < emitter.count);
    assert(emitter.line_first <= emitter.count);

    if (!emitter.policy.chain_simples) return 0;

    var held = seat;

    for (0..core.wrap_depth_max) |_| {
        const head = branch_test(emitter, held);
        if (head <= emitter.line_first) return 0;

        const before = emit.back_of(emitter, head) orelse return 0;

        const valued = own.assign_operator(emitter, before) or
            emit.valued_colon(emitter, before);

        if (valued) {
            const question = ternary_tested_by(emitter, head) orelse return 0;
            return @intFromBool(ternary_binary(emitter, .{ .head = head, .question = question }));
        }

        const text = emitter.tokens[before].text(emitter.source);
        const questioned = walk.eql(text, "?") and !optional(emitter, before);
        const branched = questioned or (walk.eql(text, ":") and ternary(emitter, before));
        if (!branched) return 0;

        held = before;
    }

    return 0;
}

fn branch_test(emitter: *const Emitter, seat: u32) u32 {
    assert(seat < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const head = ternary_test(emitter, seat);
    if (emitter.depth == 0) return head;

    const keyed = emitter.nest[emitter.depth - 1].valued.keyed;
    if (keyed <= head) return head;
    if (keyed >= seat) return head;
    return line.coding(emitter, keyed) orelse head;
}

pub fn ternary_branch_level(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    const head = ternary_test_coded(emitter, ternary_test(emitter, position));
    const opens = span.line_opened(emitter, head) orelse head;
    const based = ternary_branch_level_based(emitter, .{ .head = head, .opens = opens });
    const bodied: u32 =
        @intFromBool(ternary_bodied_line(emitter, .{ .head = head, .opens = opens }));
    const returned = based +| 1 +| bodied;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn ternary_branch_level_based(
    emitter: *const Emitter,
    bounds: struct { head: u32, opens: u32 },
) u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.opens <= bounds.head);

    if (ternary_branch_level_annotated(
        emitter,
        .{ .head = bounds.head, .opens = bounds.opens },
    )) |level| return level;
    if (span.element_level(emitter, bounds.head)) |level| return level;

    const lined = line.level_at(emitter, bounds.opens);

    if (span.element_level(emitter, bounds.opens)) |level| {
        if (bind.declares_headed(emitter)) return lined orelse level;
        return level;
    }

    return lined orelse emitter.levels;
}

fn ternary_branch_level_annotated(
    emitter: *const Emitter,
    bounds: struct { head: u32, opens: u32 },
) ?u32 {
    assert(bounds.head < emitter.count);

    const assign = emit.back_of(emitter, bounds.head) orelse return null;

    assert(assign < bounds.head);

    if (assign <= bounds.opens) return null;
    return unite.annotation_level(emitter, assign);
}

fn ternary_bodied_line(emitter: *const Emitter, bounds: struct { head: u32, opens: u32 }) bool {
    assert(bounds.opens <= bounds.head);
    assert(bounds.head < emitter.count);

    if (emitter.line_first <= bounds.head) return false;
    if (ternary_branch_led(emitter, bounds.head)) return false;

    for (0..emitter.wraps_owed) |held| {
        const wrapped = emitter.wrapped[held];
        if (wrapped.wrap != .bodied) continue;
        if (bounds.head > wrapped.close) continue;
        if (wrapped.start < bounds.opens) continue;
        if (wrapped.start >= bounds.head) continue;
        if (emit.ahead_of(emitter, wrapped.start) != bounds.head) continue;
        return true;
    }

    return false;
}

fn ternary_branch_led(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);

    const question = ternary_ahead(emitter, head) orelse return false;
    var first = emitter.line_first;
    var index = emitter.lined;

    for (0..core.line_level_max) |_| {
        index = if (index == 0) core.line_level_max - 1 else index - 1;

        const start = emitter.lines[index].start;
        if (start == 0) break;
        if (start - 1 <= head) break;

        first = start - 1;
    }

    return first > question;
}

fn ternary_stale(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emitter.depth == 0) {
        if (!split.unsourced(emitter)) return false;

        const head = ternary_test(emitter, position);
        const opened = span.line_opened(emitter, head) orelse return false;
        const branched = ternary_stale_branched(emitter, head) orelse return false;

        return opened < branched;
    }

    const open = line.frame(emitter).open;
    const head = ternary_test(emitter, position);
    if (head <= open) return false;

    const opened = span.line_opened(emitter, head) orelse return true;
    const branched = ternary_stale_branched(emitter, head);

    if (opened < open) return true;
    return branched != null and opened < branched.?;
}

fn ternary_stale_branched(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);

    const colon = emit.back_of(emitter, head) orelse return null;

    assert(colon < head);

    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;
    if (!ternary(emitter, colon)) return null;
    return colon;
}

pub fn ternary_wanted(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    var at = position;

    for (0..ternary_nest_max) |_| {
        const branched = ternary_wanted_branched(emitter, at) orelse break;
        if (ternary_level(emitter, branched) == null) break;

        at = branched;
    }

    const level = ternary_level(emitter, at) orelse return null;
    const stale = ternary_stale(emitter, at);

    if (stale) {
        const returned = @min(level -| 1, emitter.indent);

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    assert(level -| 1 < std.math.maxInt(u32));

    return level -| 1;
}

fn ternary_wanted_branched(emitter: *const Emitter, at: u32) ?u32 {
    assert(at < emitter.count);

    const colon = emit.back_of(emitter, ternary_test(emitter, at)) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;
    if (!ternary(emitter, colon)) return null;
    if (!ternary_stale(emitter, at)) return null;
    return colon;
}

pub fn ternary_test(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    var head = position;

    var owed: u32 = @intFromBool(
        walk.eql(emitter.tokens[position].text(emitter.source), ":"),
    );

    for (0..emitter.count) |_| {
        const before = emit.back_of(emitter, head) orelse break;
        if (clause.header_closed(emitter, before)) break;

        const kind = emitter.tokens[before].kind;
        const text = emitter.tokens[before].text(emitter.source);
        const closing = walk.is_close(kind) or kind == .block_end;

        if (closing) {
            if (ternary_test_stated(emitter, .{ .before = before, .head = head })) break;

            head = emitter.brackets.open_of(before) orelse break;

            continue;
        }

        const angled = owed == 0 and list.closes_angle(text);

        if (angled) {
            if (angle_opening(emitter, before)) |open| {
                head = open;

                continue;
            }
        }

        const questioned = walk.eql(text, "?") and !optional(emitter, before);

        if (questioned) {
            if (owed == 0) break;

            owed -= 1;
            head = before;

            continue;
        }

        const colon_ternary = walk.eql(text, ":") and ternary(emitter, before);

        if (colon_ternary) {
            if (owed == 0) break;

            owed += 1;
            head = before;

            continue;
        }

        const passed = kind == .comment or (owed > 0 and walk.eql(text, "=>"));

        if (!passed) {
            if (ternary_test_stops(emitter, .{ .before = before, .head = head })) break;
        }

        head = before;
    }

    return head;
}

fn ternary_test_coded(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[head].kind != .comment) return head;
    if (emitter.brackets.angles_at(head) == 0) return head;
    return line.coding(emitter, head) orelse head;
}

fn ternary_test_stated(emitter: *const Emitter, bounds: struct { before: u32, head: u32 }) bool {
    assert(bounds.before < emitter.count);
    assert(bounds.head < emitter.count);

    if (!split.unsourced(emitter)) return false;
    if (emitter.tokens[bounds.before].kind != .block_end) return false;

    const worded = switch (emitter.tokens[bounds.head].kind) {
        .identifier, .keyword, .number, .string => true,
        else => false,
    };

    if (!worded) return false;
    if (tmpl.template_piece(emitter, bounds.head)) return false;
    if (line.word_is(emitter, bounds.head, test_infixes)) return false;
    return !line.word_is(emitter, bounds.head, binary_operators);
}

fn ternary_test_stops(emitter: *const Emitter, bounds: struct { before: u32, head: u32 }) bool {
    assert(bounds.before < emitter.count);
    assert(bounds.head < emitter.count);

    const kind = emitter.tokens[bounds.before].kind;

    if (walk.is_open(kind)) return true;
    if (kind == .block_start) return true;
    if (kind.eql(.{ .punctuation = .assign })) return true;
    if (kind.eql(.{ .punctuation = .comma })) return true;
    if (kind.eql(.{ .punctuation = .semicolon })) return true;

    const text = emitter.tokens[bounds.before].text(emitter.source);
    if (walk.eql(text, "return")) return true;
    if (walk.eql(text, "throw")) return true;
    if (walk.eql(text, "case")) return true;
    if (test_worded(emitter, bounds.before)) return true;
    if (walk.substituting(emitter.source, emitter.tokens[bounds.before])) return true;

    const armed = walk.eql(text, ":") and split.armed(emitter, bounds.before);
    const arrowed = walk.eql(text, "=>") and !emit.roled(emitter, bounds.head, brace.role_type);

    if (armed) return true;
    if (arrowed) return true;
    return own.compound_assign(emitter, bounds.before);
}

fn test_worded(emitter: *const Emitter, word: u32) bool {
    assert(word < emitter.count);

    if (!line.word_is(emitter, word, &.{ "do", "else" })) return false;

    const before = emit.back_of(emitter, word) orelse return true;

    assert(before < word);

    return !emit.is_dot(emitter, before);
}

pub fn typed_frame(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.policy.type_words.len == 0) return false;

    var depth = emitter.depth;

    while (depth > 0) {
        const frame = emitter.nest[depth - 1];
        if (emit.typing(emitter, span.union_head(emitter, frame.open))) return true;

        depth -= 1;
    }

    return false;
}

pub fn ternary_guarded(emitter: *Emitter, wrap: core.Wrap) error{Overflow}!void {
    assert(emitter.wraps_owed < core.wrap_depth_max);
    assert(emitter.wrapped[emitter.wraps_owed].wrap == wrap);

    const guard = emitter.guards[emitter.wraps_owed];

    emitter.guards[emitter.wraps_owed] = core.Guard.empty;

    if (!guard.active) return;

    assert(wrap == .guarded or wrap == .chained);

    if (emitter.document.group_depth != guard.depth) {
        emitter.document.withdraw(guard.index);

        return;
    }

    try emitter.document.push(.{ .if_flat = emitter.closing });
}

pub fn ternary_opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == core.wrap_depth_max) return;
    if (tmpl.holed(emitter)) return;
    if (tmpl.template_piece(emitter, position)) return;

    const found = ternary_headed(emitter, position) orelse return;
    const close = found[0];
    const question = found[1];
    const chained = brace.jsx_spans_off and
        jsx.chained(emitter, .{ .close = close, .question = question });

    if (chained) {
        return jsx.chain_opens(
            emitter,
            .{ .close = close, .position = position, .question = question },
        );
    }

    const head = ternary_lead(emitter, position);
    const guarded = ternary_bodied_at(emitter, head);
    const nested = !guarded and ternary_nested(emitter, head);
    const wrap: core.Wrap = if (guarded) .guarded else if (nested) .nested else .ternary;

    try ternary_opens_tracked(
        emitter,
        .{ .close = close, .position = position, .question = question },
        wrap,
    );

    if (nested) {
        try emitter.document.push(.{ .if_flat = emitter.opening });

        return;
    }

    const opened = guarded and !ternary_braced_at(emitter, head);

    if (opened) try emitter.document.push(.{ .if_flat = emitter.opening });
    if (!ternary_paren_tested(emitter, head)) try emitter.document.push(.group_open);
}

fn ternary_opens_tracked(
    emitter: *Emitter,
    bounds: struct { close: u32, position: u32, question: u32 },
    wrap: core.Wrap,
) error{Overflow}!void {
    assert(emitter.wraps_owed < core.wrap_depth_max);
    assert(bounds.position < emitter.count);
    assert(bounds.close < emitter.count);
    assert(bounds.question < emitter.count);
    assert(wrap == .guarded or wrap == .nested or wrap == .ternary);

    const before = emit.back_of(emitter, ternary_lead(emitter, bounds.position));

    const assigned = emitter.assigns > 0 and
        before == emitter.assigned[emitter.assigns - 1].equals;

    core.wrap_slot_reset(emitter, emitter.wraps_owed);

    const bodied = ternary_lead(emitter, bounds.position);

    emitter.guards[emitter.wraps_owed] = .{
        .active = wrap == .guarded and !ternary_braced_at(emitter, bodied),
        .index = emitter.document.count(),
        .depth = emitter.document.group_depth,
    };

    emitter.wraps_assigned[emitter.wraps_owed] = assigned;

    emitter.wrapped[emitter.wraps_owed] = .{
        .close = bounds.close,
        .wrap = wrap,
        .depth = ternary_headed_depth(emitter, bounds.position),
        .floor = bounds.question,
        .start = bounds.position,
    };

    emitter.wraps_width[emitter.wraps_owed] = if (wrap == .ternary)
        span.printed_columns(emitter, .{ .from = bounds.position, .to = bounds.close })
    else
        0;

    emitter.wraps_owed += 1;
}

pub fn ternary_source_parted(emitter: *const Emitter, step: core.Step) bool {
    assert(step.previous < emitter.count);
    assert(step.position < emitter.count);

    if (!body.parts_at(emitter, step)) return false;
    return !ternary_severed(emitter, step.position);
}

pub fn ternary_severs(emitter: *Emitter, dedents: bool) bool {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(emitter.depth <= brace.nest_depth_max);

    var severs = false;

    for (0..emitter.wraps_owed) |at| {
        const wrap = emitter.wrapped[at].wrap;
        const kinded = wrap == .guarded or wrap == .ternary;

        if (!emitter.wraps_assigned[at]) continue;

        if (kinded) {
            emitter.wraps_severed[at] = emitter.wraps_severed[at] or dedents;
            severs = true;
        }
    }

    if (severs) assert(emitter.wraps_owed > 0);

    return severs;
}

pub fn owing_test(emitter: *const Emitter) bool {
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const previous = line.coded(emitter) orelse return false;

    assert(previous < emitter.count);

    if (!span.wrapping_operator(emitter, previous)) return false;

    var at = emitter.wraps_owed;

    while (at > 0) {
        at -= 1;

        const wrapped = emitter.wrapped[at];
        const kinded = wrapped.wrap == .guarded or wrapped.wrap == .ternary;

        const owed = kinded and emitter.wraps_assigned[at] and emitter.wraps_severed[at] and
            wrapped.start <= previous and previous < wrapped.floor;

        if (owed) return true;
    }

    return false;
}

fn ternary_severed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const held, _ = ternary_linked_at(emitter, position) orelse return false;
    return emitter.wraps_severed[held];
}

pub fn ternary_paren_tested(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);

    const open = emit.back_of(emitter, head) orelse return false;

    assert(open < head);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;

    assert(close > open);

    if (!list.paren_grouped(emitter, .{ .close = close, .open = open })) return false;
    return list.paren_tested(emitter, .{ .close = close, .open = open });
}

pub fn ternary_bodied_at(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);

    const before = emit.back_of(emitter, head) orelse return false;

    assert(before < head);

    if (!walk.eql(emitter.tokens[before].text(emitter.source), "=>")) return false;
    return !type_arrowed(emitter, before);
}

pub fn ternary_braced_at(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var first = head;

    for (0..emitter.count) |_| {
        if (!emitter.tokens[first].is_punctuation(.paren_open)) break;

        first = emit.ahead_of(emitter, first) orelse return false;
    }

    if (first > head) {
        if (emitter.tokens[first].kind == .block_start) return true;
    }

    if (line.word_is(emitter, first, &.{ "class", "function" })) return true;
    if (!line.word_is(emitter, first, &.{"async"})) return false;

    const word = emit.ahead_of(emitter, first) orelse return false;
    return line.word_is(emitter, word, &.{"function"});
}

fn ternary_nested(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);

    const before = join.coded_before(emitter, head) orelse return false;
    if (!walk.eql(emitter.tokens[before].text(emitter.source), "?")) return false;
    if (optional(emitter, before)) return false;
    return ternary_parted(emitter, before);
}

fn ternary_headed_end(emitter: *const Emitter, extent: core.Cursor) ?u32 {
    assert(extent.position < extent.close);
    assert(extent.close < emitter.count);

    if (emit.back_of(emitter, extent.position)) |before| {
        if (return_conditional(emitter, before)) |end| return end;
    }

    return ternary_end(emitter, extent.close);
}

pub fn ternary_headed(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);

    if (!emitter.policy.ternary_parts) return null;

    const question = ternary_tested_by(emitter, position) orelse return null;
    const head = ternary_lead(emitter, position);
    if (typing_ahead(emitter, .{ .head = head, .question = question })) return null;
    if (ternary_chained(emitter, question)) return null;

    const colon = ternary_branch(emitter, question) orelse return null;
    const extent: core.Cursor = .{ .close = colon, .position = head };
    const close = ternary_headed_end(emitter, extent) orelse return null;
    if (ternary_cast(emitter, .{ .close = close, .head = head, .question = question })) return null;

    const depth = ternary_headed_depth(emitter, position);

    if (!ternary_seated_below(emitter, depth)) return null;
    return .{ close, question };
}

fn ternary_cast(
    emitter: *const Emitter,
    bounds: struct { close: u32, head: u32, question: u32 },
) bool {
    assert(bounds.head < bounds.question);
    assert(bounds.question < bounds.close);

    if (!split.unsourced(emitter)) return false;
    if (emitter.policy.type_words.len == 0) return false;
    if (!span.hardened(emitter, .{ .from = bounds.head, .to = bounds.question })) return false;
    if (span.hardened(emitter, .{ .from = bounds.question, .to = bounds.close })) return false;

    for (bounds.head..bounds.question) |index| {
        const scan: u32 = @intCast(index);
        if (!walk.eql(emitter.tokens[scan].text(emitter.source), ">")) continue;

        const open = wrapping.cast_open(emitter, scan) orelse continue;
        const paren = emit.ahead_of(emitter, scan) orelse return false;
        if (emitter.tokens[paren].kind == .block_start) return false;
        if (emitter.tokens[paren].is_punctuation(.bracket_open)) return false;

        const valued = line.word_is(emitter, paren, &.{ "async", "class", "function" });
        const shut = if (valued)
            bounds.question
        else
            join.closing_of(emitter, paren) orelse continue;

        if (open > bounds.head) {
            if (span.hardened(emitter, .{ .from = bounds.head, .to = open })) return false;
        }

        return !span.hardened(emitter, .{ .from = shut, .to = bounds.question });
    }

    return false;
}

fn ternary_headed_depth(emitter: *const Emitter, position: u32) u32 {
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return emitter.depth;
    if (line.frame(emitter).open != position) return emitter.depth;
    assert(emitter.depth - 1 < std.math.maxInt(u32));

    return emitter.depth - 1;
}

fn ternary_answered(emitter: *const Emitter, bounds: struct { colon: u32, stop: u32 }) bool {
    assert(bounds.colon < emitter.count);
    assert(bounds.stop < emitter.count);

    return ternary_within(emitter, .{ .colon = bounds.colon, .stop = bounds.stop });
}

fn comment_ends(
    emitter: *const Emitter,
    bounds: struct { owed: u32, scan: u32 },
    held: bool,
) bool {
    assert(bounds.scan < emitter.count);

    if (!held) return false;
    if (bounds.owed > 0) return false;
    return !ternary_comment_ends_tested(emitter, bounds.scan);
}

fn ternary_comment_ends_tested(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    const next = line.coding(emitter, scan) orelse return false;

    assert(next < emitter.count);

    if (split.unsourced(emitter)) {
        if (emit.is_dot(emitter, next)) return true;
        if (line.word_is(emitter, next, binary_operators)) return true;

        const prior = emitter.brackets.code_before(scan) orelse return false;
        if (line.word_is(emitter, prior, binary_operators)) return true;
    }

    if (!walk.eql(emitter.tokens[next].text(emitter.source), "?")) return false;
    return !optional(emitter, next);
}

fn ternary_frame_stop(emitter: *const Emitter, colon: u32) u32 {
    assert(colon < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var depth = emitter.depth;

    while (depth > 0) {
        if (emitter.nest[depth - 1].close >= colon) break;

        depth -= 1;
    }

    if (depth == 0) return 0;
    assert(emitter.nest[depth - 1].open < std.math.maxInt(u32));

    return emitter.nest[depth - 1].open;
}

fn ternary_end(emitter: *const Emitter, colon: u32) ?u32 {
    assert(colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angles = emitter.brackets.angles_at(colon);
    const stop = ternary_frame_stop(emitter, colon);
    const top = core.memo_top(emitter);
    const typed = ternary_end_typed(emitter, colon);

    if (ternary_end_cached(emitter, &.{
        .angles = angles,
        .colon = colon,
        .stop = stop,
        .top = top,
        .typed = typed,
    })) |hit| return hit.value;

    const scanned = ternary_end_scan(emitter, .{ .colon = colon, .stop = stop, .typed = typed });
    const inside_top = top == core.memo_none or colon > top;
    const storable = inside_top and scanned.clean and scanned.owed_max <= 1 and
        scanned.scan > colon + 1;

    if (storable) {
        emitter.memos.ternary_end = .{
            .angles = angles,
            .depth = emitter.depth,
            .end = scanned.scan,
            .has_jumps = scanned.has_jumps,
            .held = scanned.held,
            .start = colon,
            .stop = stop,
            .top = top,
            .typed = typed,
            .valid = true,
        };
    }

    return scanned.held;
}

fn ternary_end_cached(
    emitter: *const Emitter,
    bounds: *const struct { angles: u32, colon: u32, stop: u32, top: u32, typed: bool },
) ?core.MemoPoint {
    assert(bounds.colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const cache = &emitter.memos.ternary_end;
    if (!cache.valid) return null;
    if (cache.angles != bounds.angles) return null;
    if (cache.depth != emitter.depth) return null;
    if (cache.stop != bounds.stop) return null;
    if (cache.top != bounds.top) return null;
    if (cache.typed != bounds.typed) return null;
    if (bounds.colon <= cache.start) return null;
    if (bounds.colon >= cache.end) return null;

    if (cache.has_jumps) {
        if (!core.at_frontier(emitter, bounds.colon)) return null;
    }

    return .{ .value = cache.held };
}

fn ternary_end_scan(
    emitter: *const Emitter,
    bounds: struct { colon: u32, stop: u32, typed: bool },
) TernaryEndScan {
    assert(bounds.colon < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var state: TernaryEndScan = .{
        .clean = true,
        .has_jumps = false,
        .held = null,
        .owed_max = 0,
        .scan = bounds.colon + 1,
    };
    var owed: u32 = 0;

    while (state.scan < emitter.count) {
        switch (ternary_end_jump(
            emitter,
            .{ .colon = bounds.colon, .owed = owed, .typed = bounds.typed },
            &state,
        )) {
            .jumped => continue,
            .stop => break,
            .unpaired => return TernaryEndScan.abort(.{
                .owed_max = state.owed_max,
                .scan = state.scan,
            }),
            .none => {},
        }

        if (ternary_end_closed(emitter, .{ .colon = bounds.colon, .scan = state.scan })) break;

        if (emitter.tokens[state.scan].kind == .comment) {
            state.clean = false;

            const ends = comment_ends(
                emitter,
                .{ .owed = owed, .scan = state.scan },
                state.held != null,
            );
            if (ends) break;

            state.scan += 1;

            continue;
        }

        if (!ternary_end_advance(emitter, bounds.stop, &state, &owed)) break;

        state.scan += 1;
    }

    return state;
}

fn ternary_end_jump(
    emitter: *const Emitter,
    bounds: struct { colon: u32, owed: u32, typed: bool },
    state: *TernaryEndScan,
) EndJump {
    assert(bounds.colon < state.scan);
    assert(state.scan < emitter.count);

    switch (ternary_end_unit(emitter, .{ .colon = bounds.colon, .scan = state.scan })) {
        .absent => {},
        .jump => |end| {
            state.has_jumps = true;
            state.held = end;
            state.scan = end + 1;

            return .jumped;
        },
        .unpaired => return .unpaired,
    }

    if (bounds.typed) {
        if (ternary_end_typed_held(
            emitter,
            .{ .owed = bounds.owed, .scan = state.scan },
            state.held,
        )) return .stop;
    }

    const token = emitter.tokens[state.scan];
    const opening = walk.is_open(token.kind) or token.kind == .block_start;
    if (!opening) return .none;

    const end = join.closing_of(emitter, state.scan) orelse return .unpaired;

    state.has_jumps = true;
    state.held = end;
    state.scan = end + 1;

    return .jumped;
}

fn ternary_end_advance(
    emitter: *const Emitter,
    stop: u32,
    state: *TernaryEndScan,
    owed: *u32,
) bool {
    assert(state.scan < emitter.count);
    assert(stop < emitter.count);

    const token = emitter.tokens[state.scan];
    const text = token.text(emitter.source);
    const questioned = walk.eql(text, "?") and !optional(emitter, state.scan);

    const answering = token.is_punctuation(.colon) and
        ternary_answered(emitter, .{ .colon = state.scan, .stop = stop });

    if (questioned) {
        owed.* += 1;
        state.owed_max = @max(state.owed_max, owed.*);
        state.held = null;
    } else if (answering) {
        if (owed.* == 0) return false;

        owed.* -= 1;
        state.held = null;
    } else {
        state.held = state.scan;
    }

    return true;
}

fn ternary_end_unit(emitter: *const Emitter, bounds: struct { colon: u32, scan: u32 }) Unit {
    assert(bounds.colon < bounds.scan);
    assert(bounds.scan < emitter.count);

    if (tmpl.spanned_unit(emitter, bounds.scan)) |end| return .{ .jump = end };

    const kind = emitter.tokens[bounds.scan].kind;
    if (walk.is_close(kind)) return .absent;
    if (!angle_nested(emitter, .{ .base = bounds.colon, .position = bounds.scan })) return .absent;
    if (!walk.is_open(kind)) return .{ .jump = bounds.scan };

    const end = join.closing_of(emitter, bounds.scan) orelse return .unpaired;

    assert(end > bounds.scan);

    return .{ .jump = end };
}

fn ternary_end_typed_held(
    emitter: *const Emitter,
    bounds: struct { owed: u32, scan: u32 },
    held: ?u32,
) bool {
    assert(bounds.scan < emitter.count);

    if (held) |end| assert(end < bounds.scan);

    if (held == null) return false;
    if (bounds.owed > 0) return false;
    return ternary_end_typed_stop(emitter, bounds.scan);
}

fn ternary_end_closed(emitter: *const Emitter, bounds: struct { colon: u32, scan: u32 }) bool {
    assert(bounds.colon < bounds.scan);
    assert(bounds.scan < emitter.count);

    const kind = emitter.tokens[bounds.scan].kind;
    const text = emitter.tokens[bounds.scan].text(emitter.source);

    if (walk.is_close(kind)) return true;
    if (kind == .block_end) return true;
    if (walk.eql(text, ";")) return true;
    if (walk.eql(text, ",")) return true;
    if (emit.labels_case(emitter, bounds.scan)) return true;
    return ternary_list_closed(emitter, .{ .colon = bounds.colon, .position = bounds.scan });
}

fn ternary_end_typed(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);

    const head = emit.ahead_of(emitter, colon) orelse return false;

    assert(head > colon);

    return emit.roled(emitter, head, brace.role_type);
}

fn ternary_end_typed_stop(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    const token = emitter.tokens[scan];
    if (token.kind == .block_start) return !emit.roled(emitter, scan, brace.role_type);

    const text = token.text(emitter.source);
    if (!walk.eql(text, "=>")) return false;
    return !type_arrowed(emitter, scan);
}

fn ternary_list_closed(emitter: *const Emitter, bounds: struct { colon: u32, position: u32 }) bool {
    assert(bounds.colon < emitter.count);
    assert(bounds.position < emitter.count);

    const text = emitter.tokens[bounds.position].text(emitter.source);
    if (text.len == 0) return false;
    if (text[0] != '>') return false;
    if (emitter.brackets.angles_at(bounds.colon) == 0) return false;

    const next = emit.ahead_of(emitter, bounds.position) orelse return true;

    assert(next > bounds.position);

    return emitter.brackets.angles_at(next) < emitter.brackets.angles_at(bounds.colon);
}

pub fn ternary_orphan(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.policy.ternary_parts) return false;
    if (!list.spreads(emitter)) return false;

    const text = emitter.tokens[position].text(emitter.source);

    if (walk.eql(text, "?")) {
        if (optional(emitter, position)) return false;
    } else if (walk.eql(text, ":")) {
        if (!ternary(emitter, position)) return false;
    } else {
        return false;
    }

    return !ternary_seated(emitter);
}

fn ternary_seated(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);

    return ternary_seated_below(emitter, emitter.depth);
}

fn ternary_seated_below(emitter: *const Emitter, below: u32) bool {
    assert(below <= emitter.depth);
    assert(emitter.depth <= brace.nest_depth_max);

    var depth = below;

    while (depth > 0) {
        assert(depth <= below);

        const frame = emitter.nest[depth - 1];
        if (frame.kind == .block_start) return true;
        if (!ternary_seated_frame(emitter, frame)) return false;

        depth -= 1;
    }

    return true;
}

fn ternary_seated_frame(emitter: *const Emitter, frame: core.Frame) bool {
    assert(frame.open < emitter.count);

    if (frame.spread != null) return true;
    if (ternary_seated_grouped(emitter, frame)) return true;
    if (ternary_seated_indexed(emitter, frame)) return true;
    return computed_key(emitter, .{ .close = frame.close, .open = frame.open });
}

fn ternary_seated_indexed(emitter: *const Emitter, frame: core.Frame) bool {
    assert(frame.open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!frame.kind.eql(.{ .punctuation = .bracket_open })) return false;

    const head = emit.ahead_of(emitter, frame.open) orelse return false;
    return emit.roled(emitter, head, brace.role_type);
}

fn ternary_seated_grouped(emitter: *const Emitter, frame: core.Frame) bool {
    assert(frame.open < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!frame.kind.eql(.{ .punctuation = .paren_open })) return false;
    if (list.setter_parameters(emitter, frame.open)) return true;
    if (list.calling(emitter, frame.open)) return false;
    if (!split.headed(emitter, frame.open)) return true;
    return ternary_seated_looped(emitter, frame.open);
}

fn ternary_seated_looped(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const before = emit.word_before(emitter, open) orelse return false;
    return line.word_is(emitter, before, &.{"for"});
}

fn computed_key(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.bracket_open)) return false;

    const before = computed_key_before(emitter, pair.open) orelse return false;
    const kind = emitter.tokens[before].kind;
    const listed = kind == .block_start or kind.eql(.{ .punctuation = .comma });
    if (!listed) return false;

    const suffixed = list.key_suffixed(emitter, pair.close) orelse return false;
    return emitter.tokens[suffixed].is_punctuation(.colon);
}

fn computed_key_before(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    const held = emit.back_of(emitter, open) orelse return null;

    assert(held < open);

    if (!walk.eql(emitter.tokens[held].text(emitter.source), "readonly")) return held;
    return computed_key_signed(emitter, held) orelse emit.back_of(emitter, held) orelse held;
}

fn computed_key_signed(emitter: *const Emitter, held: u32) ?u32 {
    assert(held < emitter.count);

    const sign = emit.back_of(emitter, held) orelse return null;

    assert(sign < held);
    const text = emitter.tokens[sign].text(emitter.source);
    const signed = walk.eql(text, "-") or walk.eql(text, "+");
    if (!signed) return null;
    return emit.back_of(emitter, sign);
}

fn test_ended(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.tokens[close].kind == .block_end);

    if (!emitter.policy.chain_simples) return false;

    const after = emit.ahead_of(emitter, close) orelse return false;
    if (!walk.eql(emitter.tokens[after].text(emitter.source), "?")) return false;
    return !optional(emitter, after);
}

fn test_objected(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    if (join.closing_of(emitter, open)) |close| {
        if (test_ended(emitter, close)) return true;
    }

    if (body.bodied_brace(emitter, open)) return false;

    const before = emit.back_of(emitter, open) orelse return false;

    assert(before < open);

    return span.wrapping_operator(emitter, before);
}

pub fn ternary_tested_by(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = ternary_lead(emitter, position);
    if (ternary_test_continued(emitter, head)) return null;

    const question = ternary_ahead(emitter, position) orelse return null;
    if (ternary_head(emitter, question) != head) return null;
    return question;
}

fn ternary_lead(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.union_parts) return position;

    const bar = emitter.brackets.code_before(position) orelse return position;

    assert(bar < position);

    if (!walk.eql(emitter.tokens[bar].text(emitter.source), "|")) return position;
    if (!unite.union_bar_leads(emitter, bar)) return position;
    return bar;
}

fn ternary_test_continued(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, position) orelse return false;
    const token = emitter.tokens[before];
    if (token.is_punctuation(.bracket_close)) return true;
    if (token.is_punctuation(.paren_close)) return !clause.header_closed(emitter, before);
    if (emit.is_dot(emitter, before)) return true;
    if (token.kind == .identifier) return !line.word_is(emitter, before, ternary_stop_words);
    if (token.kind == .string) return line.word_is(emitter, position, &.{ "&", "|" });
    if (walk.eql(token.text(emitter.source), "<")) return false;
    return line.word_is(emitter, before, binary_operators);
}

pub fn ternary_head(emitter: *const Emitter, question: u32) ?u32 {
    assert(question < emitter.count);

    var head = question;
    var scan = question;

    for (0..emitter.count) |_| {
        assert(scan <= question);

        const before = emit.back_of(emitter, scan) orelse break;
        const token = emitter.tokens[before];
        const text = token.text(emitter.source);

        if (ternary_head_commented(
            emitter,
            .{ .before = before, .question = question, .scan = scan },
        )) {
            scan = before;

            continue;
        }

        switch (ternary_head_unit(emitter, .{ .before = before, .question = question })) {
            .absent => {},
            .jump => |open| {
                assert(open <= before);

                head = open;
                scan = open;

                continue;
            },
            .unpaired => return null,
        }

        const objected = ternary_head_objected(emitter, before);
        const stops =
            ternary_head_stops(emitter, .{ .before = before, .question = question }, objected);
        if (stops) break;

        const closed = walk.is_close(token.kind) or objected or token.kind == .block_end;

        if (closed) {
            head = emitter.brackets.open_of(before) orelse return null;
            scan = head;

            continue;
        }

        const cast = walk.eql(text, "as") or walk.eql(text, "satisfies");

        if (cast) {
            if (typed_ahead(emitter, .{ .from = before, .question = question })) break;
        }

        if (ternary_head_ended(emitter, .{ .before = before, .question = question })) {
            const arrow = ternary_head_arrow(emitter, before) orelse break;

            head = arrow;
            scan = arrow;

            continue;
        }

        head = before;
        scan = before;
    }

    return if (head == question) null else head;
}

fn ternary_head_unit(emitter: *const Emitter, bounds: struct { before: u32, question: u32 }) Unit {
    assert(bounds.before < bounds.question);
    assert(bounds.question < emitter.count);

    const token = emitter.tokens[bounds.before];
    const angled = !walk.is_open(token.kind) and
        angle_nested(emitter, .{ .base = bounds.question, .position = bounds.before });

    if (angled) {
        const closed = walk.is_close(token.kind);
        if (!closed) return .{ .jump = bounds.before };

        const open = emitter.brackets.open_of(bounds.before) orelse return .unpaired;
        return .{ .jump = open };
    }

    const templated = token.kind == .block_end and tmpl.template_closes(emitter, bounds.before);
    if (!templated) return .absent;

    const open = emitter.brackets.open_of(bounds.before) orelse return .unpaired;
    return .{ .jump = open };
}

fn ternary_head_arrow(emitter: *const Emitter, before: u32) ?u32 {
    assert(before < emitter.count);

    const text = emitter.tokens[before].text(emitter.source);
    const marked = walk.eql(text, "?") or walk.eql(text, ":");
    if (!marked) return null;

    const arrow = return_arrow(emitter, before) orelse return null;

    assert(arrow < emitter.count);

    return arrow;
}

fn ternary_head_commented(
    emitter: *const Emitter,
    bounds: struct { before: u32, question: u32, scan: u32 },
) bool {
    assert(bounds.before < emitter.count);
    assert(bounds.scan <= bounds.question);

    const token = emitter.tokens[bounds.before];
    if (token.kind != .comment) return false;

    const text = token.text(emitter.source);

    const block = std.mem.startsWith(u8, text, "/*") and
        std.mem.findScalar(u8, text, '\n') == null;

    const trailed = bounds.scan == bounds.question and std.mem.startsWith(u8, text, "//");

    if (block) return true;
    if (trailed) return true;

    if (emitter.policy.union_parts) {
        const ahead = emitter.tokens[bounds.scan].text(emitter.source);
        if (walk.eql(ahead, "|")) return true;
        if (walk.eql(ahead, "&")) return true;
    }

    const back = comment.back(emitter, bounds.before) orelse return false;
    return span.wrapping_operator(emitter, back);
}

fn ternary_head_objected(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);

    if (emitter.tokens[before].kind != .block_end) return false;

    const open = emitter.brackets.open_of(before) orelse return false;

    assert(open < before);

    return test_objected(emitter, open);
}

fn ternary_head_stops(
    emitter: *const Emitter,
    bounds: struct { before: u32, question: u32 },
    objected: bool,
) bool {
    assert(bounds.before < emitter.count);
    assert(bounds.before < bounds.question);

    const token = emitter.tokens[bounds.before];
    const kind = token.kind;
    if (walk.is_open(kind)) return true;
    if (kind == .block_start) return true;

    const bare_end = kind == .block_end and !objected and
        !ternary_head_typed(emitter, bounds.before);
    if (bare_end) return true;
    if (kind == .comment) return true;
    if (walk.substituting(emitter.source, token)) return true;
    if (ternary_head_listed(
        emitter,
        .{ .before = bounds.before, .question = bounds.question },
    )) return true;
    return clause.header_closed(emitter, bounds.before);
}

fn ternary_head_typed(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);

    if (emitter.tokens[before].kind != .block_end) return false;

    const open = emitter.brackets.open_of(before) orelse return false;
    if (test_ended(emitter, before)) return true;
    if (body.bodied_brace(emitter, open)) return false;
    return ternary_head_extended(emitter, .{ .before = before, .open = open });
}

fn ternary_head_extended(emitter: *const Emitter, bounds: struct { before: u32, open: u32 }) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.before < emitter.count);

    if (emit.back_of(emitter, bounds.open)) |held| {
        if (ternary_head_joins(emitter, .{ .from = bounds.open, .to = held })) return true;
    }

    const after = ternary_head_suffixed(emitter, bounds.before) orelse return false;

    assert(after > bounds.before);

    return ternary_head_joins(emitter, .{ .from = bounds.open, .to = after });
}

fn ternary_head_suffixed(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = close;

    for (0..emitter.count) |_| {
        const after = emit.ahead_of(emitter, scan) orelse return null;

        assert(after > scan);

        if (!emitter.tokens[after].is_punctuation(.bracket_open)) return after;

        scan = emitter.brackets.close_of(after) orelse return null;
    }

    return null;
}

fn ternary_head_joins(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);

    if (line.word_is(emitter, bounds.to, &.{"extends"})) return true;
    if (!emit.roled(emitter, bounds.from, brace.role_type)) return false;

    const text = emitter.tokens[bounds.to].text(emitter.source);
    return walk.eql(text, "|") or walk.eql(text, "&");
}

fn ternary_head_listed(
    emitter: *const Emitter,
    bounds: struct { before: u32, question: u32 },
) bool {
    assert(bounds.before < emitter.count);
    assert(bounds.question < emitter.count);

    if (!walk.eql(emitter.tokens[bounds.before].text(emitter.source), "<")) return false;
    return emitter.brackets.angles_at(bounds.before) < emitter.brackets.angles_at(bounds.question);
}

fn ternary_head_ended(emitter: *const Emitter, bounds: struct { before: u32, question: u32 }) bool {
    assert(bounds.before < emitter.count);
    assert(bounds.question < emitter.count);

    const token = emitter.tokens[bounds.before];
    const kind = token.kind;
    if (kind.eql(.{ .punctuation = .assign })) return true;
    if (kind.eql(.{ .punctuation = .comma })) return true;
    if (kind.eql(.{ .punctuation = .semicolon })) return true;
    if (kind == .string) return false;
    return ternary_head_worded(emitter, .{ .before = bounds.before, .question = bounds.question });
}

fn ternary_head_worded(
    emitter: *const Emitter,
    bounds: struct { before: u32, question: u32 },
) bool {
    assert(bounds.before < emitter.count);
    assert(bounds.question < emitter.count);

    const text = emitter.tokens[bounds.before].text(emitter.source);
    const assigned = std.mem.endsWith(u8, text, "=") and !ternary_head_compared(text);
    if (assigned) return true;
    if (walk.eql(text, "=>")) return ternary_head_arrowed(
        emitter,
        .{ .before = bounds.before, .question = bounds.question },
    );
    if (walk.eql(text, "return")) return true;
    if (walk.eql(text, "throw")) return true;
    if (walk.eql(text, "case")) return true;
    if (walk.eql(text, "?")) return true;
    if (walk.eql(text, ":")) return true;
    return test_worded(emitter, bounds.before);
}

fn ternary_head_compared(text: []const u8) bool {
    assert(text.len > 0);

    if (walk.eql(text, "==")) return true;
    if (walk.eql(text, "===")) return true;
    if (walk.eql(text, "!=")) return true;
    if (walk.eql(text, "!==")) return true;
    if (walk.eql(text, ">=")) return true;
    return walk.eql(text, "<=");
}

fn ternary_head_arrowed(
    emitter: *const Emitter,
    bounds: struct { before: u32, question: u32 },
) bool {
    assert(bounds.before < emitter.count);
    assert(bounds.question < emitter.count);

    if (return_conditional(emitter, bounds.before)) |end| return end > bounds.question;
    if (!type_arrowed(emitter, bounds.before)) return true;
    return extends_between(emitter, .{ .from = bounds.before, .to = bounds.question });
}

fn extends_between(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    const angles = emitter.brackets.angles_at(bounds.from);
    var scan = bounds.from + 1;

    while (scan < bounds.to) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or kind == .block_start;

        if (opens) {
            scan = join.closing_of(emitter, scan) orelse return false;
        } else if (emitter.brackets.angles_at(scan) == angles) {
            if (line.word_is(emitter, scan, &.{"extends"})) return true;
        } else {}
    }

    return false;
}

pub fn ternary_ahead(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const angles = emitter.brackets.angles_at(position);
    const top = core.memo_top(emitter);

    if (ternary_ahead_cached(
        emitter,
        .{ .angles = angles, .position = position, .top = top },
    )) |hit| return hit.value;

    const scanned = ternary_ahead_scan(emitter, position);
    const position_kind = emitter.tokens[position].kind;
    const inside_top = top == core.memo_none or position > top;

    const storable = inside_top and
        !walk.is_open(position_kind) and
        position_kind != .block_start and
        scanned.clean and
        scanned.stop > position;

    if (storable) {
        emitter.memos.ternary_ahead = .{
            .angles = angles,
            .depth = emitter.depth,
            .found = scanned.found,
            .has_jumps = scanned.has_jumps,
            .jsxed = emitter.jsxed,
            .start = position,
            .stop = scanned.stop,
            .top = top,
            .typed = emitter.typed,
            .valid = true,
        };
    }

    return scanned.found;
}

fn ternary_ahead_scan(emitter: *const Emitter, position: u32) TernaryAheadScan {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var held: TernaryAheadScan = .{
        .clean = true,
        .found = null,
        .has_jumps = false,
        .stop = position,
    };

    while (held.stop < emitter.count) {
        const scan = held.stop;

        switch (ternary_ahead_jump(emitter, .{ .position = position, .scan = scan })) {
            .next => |next| {
                held.has_jumps = true;
                held.stop = next;

                continue;
            },
            .none => {},
            .stop => return TernaryAheadScan.abort(scan),
            .ended => break,
        }

        const token = emitter.tokens[scan];

        const stopped = walk.is_close(token.kind) or
            token.kind == .block_end or
            ternary_ahead_stops(emitter, .{ .position = position, .scan = scan });

        if (stopped) break;

        if (return_conditional(emitter, scan)) |end| {
            held.clean = false;
            held.has_jumps = true;
            held.stop = end + 1;

            continue;
        }

        const questioned = walk.eql(token.text(emitter.source), "?") and !optional(emitter, scan);

        if (questioned) {
            held.found = scan;

            break;
        }

        held.stop += 1;
    }

    return held;
}

fn ternary_ahead_jump(
    emitter: *const Emitter,
    bounds: struct { position: u32, scan: u32 },
) AheadJump {
    assert(bounds.position <= bounds.scan);
    assert(bounds.scan < emitter.count);

    switch (ternary_ahead_skip(emitter, .{ .position = bounds.position, .scan = bounds.scan })) {
        .next => |next| return .{ .next = next },
        .none => {},
        .stop => return .stop,
    }

    const token = emitter.tokens[bounds.scan];
    const angled = !walk.is_close(token.kind) and
        angle_nested(emitter, .{ .base = bounds.position, .position = bounds.scan });

    if (angled) {
        const after = if (walk.is_open(token.kind))
            join.closing_of(emitter, bounds.scan) orelse return .stop
        else
            bounds.scan;

        return .{ .next = after + 1 };
    }

    const objected = token.kind == .block_start and test_objected(emitter, bounds.scan);

    const bodied = token.kind == .block_start and
        !ternary_ahead_extended(emitter, bounds.scan) and
        !objected;

    if (bodied) return .ended;

    const opened = walk.is_open(token.kind) or objected;
    if (!opened) return .none;

    const close = join.closing_of(emitter, bounds.scan) orelse return .stop;
    return .{ .next = close + 1 };
}

fn ternary_ahead_cached(
    emitter: *const Emitter,
    bounds: struct { angles: u32, position: u32, top: u32 },
) ?core.MemoPoint {
    assert(bounds.position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const cache = &emitter.memos.ternary_ahead;
    if (!cache.valid) return null;
    if (cache.angles != bounds.angles) return null;
    if (cache.depth != emitter.depth) return null;
    if (cache.jsxed != emitter.jsxed) return null;
    if (cache.top != bounds.top) return null;
    if (cache.typed != emitter.typed) return null;
    if (bounds.position < cache.start) return null;
    if (bounds.position >= cache.stop) return null;

    if (cache.has_jumps) {
        if (!core.at_frontier(emitter, bounds.position)) return null;
    }

    const token = emitter.tokens[bounds.position];
    if (walk.is_close(token.kind)) return null;
    if (token.kind == .block_end) return null;
    if (token.kind == .block_start) return null;
    if (token.kind == .comment) return null;
    if (token.is_punctuation(.comma)) return null;
    if (token.is_punctuation(.semicolon)) return null;
    if (emit.quiet_at(emitter, bounds.position)) return null;
    return .{ .value = cache.found };
}

fn ternary_ahead_extended(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    if (body.bodied_brace(emitter, scan)) return false;

    if (emit.back_of(emitter, scan)) |held| {
        if (ternary_head_joins(emitter, .{ .from = scan, .to = held })) return true;
    }

    const close = join.closing_of(emitter, scan) orelse return false;

    assert(close > scan);

    const after = ternary_head_suffixed(emitter, close) orelse return false;

    assert(after > close);

    return ternary_head_joins(emitter, .{ .from = scan, .to = after });
}

fn ternary_ahead_skip(
    emitter: *const Emitter,
    bounds: struct { position: u32, scan: u32 },
) AheadSkip {
    assert(bounds.scan < emitter.count);
    assert(bounds.position <= bounds.scan);

    if (emit.quiet_at(emitter, bounds.scan)) {
        const next = ternary_ahead_quiet(
            emitter,
            .{ .position = bounds.position, .scan = bounds.scan },
        ) orelse return .stop;
        return .{ .next = next };
    }

    const end = tmpl.spanned_unit(emitter, bounds.scan) orelse return .none;
    return .{ .next = end + 1 };
}

fn ternary_ahead_stops(emitter: *const Emitter, bounds: struct { position: u32, scan: u32 }) bool {
    assert(bounds.scan < emitter.count);
    assert(bounds.position < emitter.count);

    const token = emitter.tokens[bounds.scan];
    const text = token.text(emitter.source);
    if (walk.eql(text, ";")) return true;
    if (walk.eql(text, ",")) return true;
    if (token.kind != .comment) return false;
    if (ternary_ahead_inline(emitter, bounds.scan, text)) return false;
    return !ternary_ahead_operand(emitter, .{ .position = bounds.position, .scan = bounds.scan });
}

fn ternary_ahead_inline(emitter: *const Emitter, scan: u32, text: []const u8) bool {
    assert(scan < emitter.count);
    assert(text.len <= std.math.maxInt(u32));

    const block = std.mem.startsWith(u8, text, "/*") and
        std.mem.findScalar(u8, text, '\n') == null;

    if (block) {
        return true;
    }

    if (!std.mem.startsWith(u8, text, "//")) return false;

    const after = emit.ahead_of(emitter, scan) orelse return false;

    assert(after > scan);

    const ahead = emitter.tokens[after].text(emitter.source);
    const membered = walk.eql(ahead, "|") or walk.eql(ahead, "&");

    if (membered) return emitter.policy.union_parts;
    if (!walk.eql(ahead, "?")) return false;
    return !optional(emitter, after);
}

fn ternary_ahead_inlined(emitter: *const Emitter, bounds: struct { next: u32, scan: u32 }) bool {
    assert(bounds.scan < bounds.next);
    assert(bounds.next <= emitter.count);

    const range: walk.Bounds = .{ .from = bounds.scan, .to = bounds.next };
    const comments = emitter.brackets.stepped(range);
    const inlined = emitter.brackets.inline_comment_count(range);

    assert(inlined <= comments);

    if (inlined == comments) return true;
    if (inlined + 1 < comments) return false;

    const last = emitter.brackets.visible_before(bounds.next) orelse return false;

    assert(last >= bounds.scan);
    assert(emitter.tokens[last].kind == .comment);

    if (emitter.brackets.inline_comment_count(.{ .from = last, .to = last + 1 }) == 1) return false;
    return ternary_ahead_inline(emitter, last, emitter.tokens[last].text(emitter.source));
}

fn ternary_ahead_operand(
    emitter: *const Emitter,
    bounds: struct { position: u32, scan: u32 },
) bool {
    assert(bounds.scan < emitter.count);

    const held = comment.back(emitter, bounds.scan) orelse return false;
    if (held < bounds.position) return false;
    return span.wrapping_operator(emitter, held);
}

fn ternary_ahead_quiet(emitter: *const Emitter, bounds: struct { position: u32, scan: u32 }) ?u32 {
    assert(bounds.scan < emitter.count);
    assert(bounds.position <= bounds.scan);

    const next = emitter.brackets.quiet_after(bounds.scan) orelse emitter.count;

    assert(next > bounds.scan);

    if (angle_nested(emitter, .{ .base = bounds.position, .position = bounds.scan })) return next;
    if (ternary_ahead_inlined(emitter, .{ .next = next, .scan = bounds.scan })) return next;
    if (ternary_ahead_operand(
        emitter,
        .{ .position = bounds.position, .scan = bounds.scan },
    )) return next;
    return null;
}

pub fn ternary_leads(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const held, const link = ternary_linked_at(emitter, position) orelse return;

    if (walk.eql(emitter.tokens[position].text(emitter.source), "?")) {
        if (link > 0) {
            emitter.wraps_aligned[held] -= 1;

            try emitter.document.push(.dealign);
        }

        const nested = link == 0 and emitter.wrapped[held].wrap == .nested;

        if (nested) {
            try emitter.document.push(.dealign);
        }

        if (link == 0) try line.opens_broken(emitter);

        return;
    }

    emitter.wraps_aligned[held] -= 1;

    try emitter.document.push(.dealign);
}

pub fn ternary_aligns(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.test_aligned) |owed| {
        if (emitter.tokens[position].kind != .comment) {
            assert(owed < core.wrap_depth_max);

            emitter.test_aligned = null;
            emitter.wraps_aligned[owed] += 1;

            try emitter.document.push(.@"align");
        }
    }

    const held, _ = ternary_linked_at(emitter, position) orelse return;

    emitter.wraps_aligned[held] += 1;

    try emitter.document.push(.@"align");

    if (!ternary_tested(emitter, .{ .held = held, .position = position })) return;

    const next = emit.ahead_of(emitter, position);
    const commented = next != null and emitter.tokens[next.?].kind == .comment;

    if (commented) {
        emitter.test_aligned = held;

        return;
    }

    emitter.wraps_aligned[held] += 1;

    try emitter.document.push(.@"align");
}

fn ternary_tested(emitter: *const Emitter, bounds: struct { held: u32, position: u32 }) bool {
    assert(bounds.held < emitter.wraps_owed);
    assert(bounds.position < emitter.count);

    if (!walk.eql(emitter.tokens[bounds.position].text(emitter.source), ":")) return false;

    const close = emitter.wrapped[bounds.held].close;
    return ternary_next(emitter, .{ .close = close, .colon = bounds.position }) != null;
}

pub fn branch_softened(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.comment_suffix) return false;
    if (emitter.tokens[step.previous].kind != .comment) return false;
    if (emitter.tokens[step.position].kind == .comment) return false;
    if (!body.parts_at(emitter, step)) return false;
    if (list.blanked(emitter, step)) return false;

    var scan = step.previous;

    for (0..branch_comment_max) |_| {
        const token = emitter.tokens[scan];
        if (token.kind != .comment) return ternary_parted(emitter, scan);

        const text = token.text(emitter.source);
        if (std.mem.startsWith(u8, text, "//")) return false;
        if (std.mem.findScalar(u8, text, '\n') != null) return false;

        const held = emit.back_of(emitter, scan) orelse return false;
        if (body.parts_at(emitter, .{ .position = scan, .previous = held })) return false;

        assert(held < scan);

        scan = held;
    }

    return false;
}

pub fn comment_branched(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const previous = emit.back_of(emitter, position) orelse return null;

    assert(previous < position);

    assert(previous < position);

    if (emitter.tokens[previous].kind != .comment) return null;

    const above = split.coded_at(emitter, previous) orelse return null;
    if (!ternary_parted(emitter, above)) return null;

    const stacked = emitter.previous == previous and emitter.line_before > above;
    if (stacked) return line.level_at(emitter, previous);

    const stepped = comment_branched_stepped(emitter, .{ .above = above, .previous = previous });
    const level = line.level_at(emitter, above) orelse return null;
    if (stepped) return emitter.indent;

    assert(level +| emitter.owns < std.math.maxInt(u32));

    return level +| emitter.owns;
}

fn comment_branched_stepped(
    emitter: *const Emitter,
    bounds: struct { above: u32, previous: u32 },
) bool {
    assert(bounds.above < emitter.count);
    assert(bounds.previous < emitter.count);

    const before = emit.back_of(emitter, bounds.above);
    const opened = before != null and
        body.parts_at(emitter, .{ .position = bounds.above, .previous = before.? });
    if (opened) return false;
    return !body.parts_at(emitter, .{ .position = bounds.previous, .previous = bounds.above });
}

pub fn ternary_forced(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const held, const link = ternary_linked_at(emitter, position) orelse return false;

    if (link > 1) return false;

    const wrapped = emitter.wrapped[held];
    const branched = wrapped.wrap == .guarded or wrapped.wrap == .ternary;
    if (!branched) return false;
    if (emitter.wraps_severed[held]) return true;
    return ternary_braced(emitter, .{ .close = wrapped.close, .question = wrapped.floor });
}

pub fn ternary_comment_forced(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const held, _ = ternary_linked_at(emitter, position) orelse return false;
    const wrapped = emitter.wrapped[held];
    const branched = wrapped.wrap == .guarded or wrapped.wrap == .ternary;
    if (!branched) return false;
    return ternary_commented(emitter, .{ .close = wrapped.close, .start = wrapped.start });
}

fn ternary_commented(emitter: *const Emitter, bounds: struct { close: u32, start: u32 }) bool {
    assert(bounds.start <= bounds.close);
    assert(bounds.close <= emitter.count);

    var depth: u32 = 0;

    for (bounds.start..bounds.close) |scan| {
        const token = emitter.tokens[scan];
        const opening = bind.bracket_opens(emitter, @intCast(scan));
        const closing = walk.is_close(token.kind) or token.kind == .block_end;

        if (opening) {
            depth += 1;
        } else if (closing) {
            depth -|= 1;
        } else {}

        const commented = depth == 0 and token.kind == .comment and
            std.mem.startsWith(u8, token.text(emitter.source), "//");

        if (commented) {
            if (!ternary_comment_linked(emitter, @intCast(scan))) return true;
        }
    }

    return false;
}

fn ternary_comment_linked(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.tokens[scan].kind == .comment);

    if (!split.unsourced(emitter)) return false;

    const next = line.coding(emitter, scan) orelse return false;
    return emit.is_dot(emitter, next);
}

pub fn ternary_chain_level(emitter: *const Emitter, branch: u32) ?u32 {
    assert(branch < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    const forced = split.unsourced(emitter) and ternary_comment_forced(emitter, branch);
    if (!forced) return ternary_level(emitter, branch);

    const seat = ternary_forced_seat(emitter, branch);

    assert(seat < std.math.maxInt(u32));

    return seat + 1;
}

fn ternary_braced(emitter: *const Emitter, bounds: struct { close: u32, question: u32 }) bool {
    assert(bounds.question <= bounds.close);
    assert(bounds.close <= emitter.count);

    var braced = false;
    var scan = bounds.question;

    while (scan < bounds.close) {
        assert(scan < emitter.count);

        const token = emitter.tokens[scan];
        if (walk.eql(token.text(emitter.source), "=>")) return false;

        const braced_body = token.kind == .block_start and body.bodied_brace(emitter, scan);

        if (braced_body) {
            const after = emit.ahead_of(emitter, scan);
            const unclosed = after != null and emitter.tokens[after.?].kind != .block_end;

            if (unclosed) braced = true;
        }

        scan += 1;
    }

    return braced;
}

pub fn ternary_parted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    return ternary_linked_at(emitter, position) != null;
}

pub fn ternary_linked_at(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (!emitter.policy.ternary_parts) return null;
    if (emitter.wraps_owed == 0) return null;

    const text = emitter.tokens[position].text(emitter.source);
    const marked = walk.eql(text, "?") or walk.eql(text, ":");
    if (!marked) return null;

    var held = emitter.wraps_owed;

    while (held > 0) {
        held -= 1;

        const wrapped = emitter.wrapped[held];

        const branched = wrapped.wrap == .guarded or
            wrapped.wrap == .nested or
            wrapped.wrap == .ternary;

        if (!branched) {
            continue;
        }

        if (position > wrapped.close) continue;

        const index = ternary_link(
            emitter,
            .{ .close = wrapped.close, .position = position, .question = wrapped.floor },
        ) orelse continue;
        return .{ held, index };
    }

    return null;
}

fn ternary_link(
    emitter: *const Emitter,
    bounds: struct { close: u32, position: u32, question: u32 },
) ?u32 {
    assert(bounds.question <= bounds.close);
    assert(bounds.close <= emitter.count);

    const cache = &emitter.memos.ternary_link;
    var index: u32 = 0;
    var scan = bounds.question;

    const cache_hit = cache.valid and
        cache.question == bounds.question and
        cache.close == bounds.close;

    if (cache_hit) {
        const at_cached = bounds.position == cache.scan or bounds.position == cache.colon;
        if (at_cached) return cache.index;

        if (bounds.position > cache.scan) {
            index = cache.index;
            scan = cache.scan;
        }
    }

    while (index < ternary_chain_max) {
        if (scan == bounds.position) {
            cache.* = .{
                .close = bounds.close,
                .colon = scan,
                .index = index,
                .question = bounds.question,
                .scan = scan,
                .valid = true,
            };

            return index;
        }

        const colon = ternary_branch(emitter, scan) orelse return null;

        if (colon == bounds.position) {
            cache.* = .{
                .close = bounds.close,
                .colon = colon,
                .index = index,
                .question = bounds.question,
                .scan = scan,
                .valid = true,
            };

            return index;
        }

        scan = ternary_next(emitter, .{ .close = bounds.close, .colon = colon }) orelse return null;
        index += 1;
    }

    return null;
}

fn ternary_next(emitter: *const Emitter, bounds: struct { close: u32, colon: u32 }) ?u32 {
    assert(bounds.colon < emitter.count);
    assert(bounds.close <= emitter.count);

    var scan = bounds.colon + 1;

    while (scan <= bounds.close) {
        if (scan >= emitter.count) break;

        if (tmpl.spanned_unit(emitter, scan)) |end| {
            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const opening = walk.is_open(kind) or kind == .block_start;

        if (opening) {
            scan = (join.closing_of(emitter, scan) orelse return null) + 1;

            continue;
        }

        if (walk.is_close(kind)) return null;
        if (kind == .block_end) return null;

        const text = emitter.tokens[scan].text(emitter.source);
        const arrowed = emitter.policy.chain_simples and walk.eql(text, "=>");

        if (arrowed) {
            if (!type_arrowed(emitter, scan)) return null;
        }

        const branched = walk.eql(text, "?") and
            !optional(emitter, scan) and ternary_branch(emitter, scan) != null;

        if (branched) {
            assert(scan <= emitter.count);

            return scan;
        }

        scan += 1;
    }

    return null;
}

pub fn value_consequent(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const question = comment.back(emitter, position) orelse return null;
    const colon = ternary_branch(emitter, question) orelse return null;
    const end = emit.back_of(emitter, colon) orelse return null;

    assert(end < colon);

    const found = value_tested(emitter, .{ .end = end, .position = position }) orelse return null;

    assert(question < position);

    return branch_wrap(emitter, .{ .end = end, .question = question }, found);
}

pub fn ternary_branch(emitter: *const Emitter, question: u32) ?u32 {
    assert(question < emitter.count);

    var owed: u32 = 0;
    var scan = question + 1;

    while (scan < emitter.count) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];
        const opening = walk.is_open(token.kind) or token.kind == .block_start;

        if (opening) {
            scan = (join.closing_of(emitter, scan) orelse return null) + 1;

            continue;
        }

        if (walk.is_close(token.kind)) return null;
        if (token.kind == .block_end) return null;

        const text = token.text(emitter.source);
        if (walk.eql(text, ";")) return null;

        const questioned = walk.eql(text, "?") and !optional(emitter, scan);
        const answering = token.is_punctuation(.colon) and !annotating(emitter, scan);

        if (questioned) {
            owed += 1;
        } else if (answering) {
            if (owed == 0) {
                assert(scan <= emitter.count);

                return scan;
            }

            owed -= 1;
        } else {}

        scan += 1;
    }

    return null;
}

pub fn return_colon(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.return_colons.generation > 0);

    const colons = emitter.return_colons;
    const entry = &colons.entries[colon & (return_colon_cache_count - 1)];

    if (entry.generation == colons.generation) {
        if (entry.colon == colon) return entry.answer;
    }

    const answer = return_colon_scanned(emitter, colon);

    entry.* = .{ .colon = colon, .answer = answer, .generation = colons.generation };

    return answer;
}

fn return_colon_scanned(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);

    const before = comment.back(emitter, colon) orelse return false;
    if (!emitter.tokens[before].is_punctuation(.paren_close)) return false;

    const after = line.coding(emitter, colon) orelse return false;
    if (!emit.roled(emitter, after, brace.role_type)) return false;

    const angles = emitter.brackets.angles_at(colon);
    var branches: TypeBranches = .{ .answers = 0, .questions = 0 };
    var scan = after;

    for (after..emitter.count) |_| {
        const token = emitter.tokens[scan];
        if (walk.is_close(token.kind)) return false;
        if (token.kind == .block_end) return false;
        if (return_colon_body(emitter, scan)) return false;

        if (emitter.brackets.angles_at(scan) == angles) {
            const text = token.text(emitter.source);
            if (walk.eql(text, "=>")) return true;
            if (return_colon_stopped(text)) return false;
            if (!branches.admits(text)) return false;
        }

        const shut = emitter.brackets.close_of(scan) orelse scan;

        scan = line.coding(emitter, shut) orelse return false;
    }

    return false;
}

fn return_colon_body(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(position > 0);

    if (emitter.tokens[position].kind != .block_start) return false;

    const before = comment.back(emitter, position) orelse return false;
    const kind = emitter.tokens[before].kind;
    return walk.is_close(kind) or kind == .block_end or kind == .identifier;
}

fn return_colon_stopped(text: []const u8) bool {
    assert(text.len > 0);

    for (return_colon_stops) |stop| {
        if (walk.eql(stop, text)) return true;
    }

    return false;
}

fn angle_nested(emitter: *const Emitter, bounds: struct { base: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(bounds.base < emitter.count);

    const held = if (walk.is_close(emitter.tokens[bounds.position].kind))
        emitter.brackets.open_of(bounds.position) orelse bounds.position
    else
        bounds.position;

    return emitter.brackets.angles_at(held) > emitter.brackets.angles_at(bounds.base);
}

fn ternary_chained(emitter: *const Emitter, question: u32) bool {
    assert(question < emitter.count);

    const head = ternary_head(emitter, question) orelse return true;
    var before = emit.back_of(emitter, head);

    while (before) |held| {
        if (emitter.tokens[held].kind != .comment) break;

        before = emit.back_of(emitter, held);
    }

    const held = before orelse return false;
    const text = emitter.tokens[held].text(emitter.source);
    if (!walk.eql(text, ":")) return false;
    return ternary_before(emitter, held);
}

fn ternary_before(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    var depth = emitter.depth;

    while (depth > 0) {
        if (emitter.nest[depth - 1].open < colon) break;

        depth -= 1;
    }

    const stop = if (depth == 0) 0 else emitter.nest[depth - 1].open;
    return ternary_within(emitter, .{ .colon = colon, .stop = stop });
}

fn typed_ahead(emitter: *const Emitter, bounds: struct { from: u32, question: u32 }) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.question <= emitter.count);

    if (bounds.from >= bounds.question) return false;

    for (bounds.from..bounds.question) |held_usize| {
        if (line.word_is(emitter, @intCast(held_usize), &.{"extends"})) return true;
    }

    return false;
}

fn typing_ahead(emitter: *const Emitter, bounds: struct { head: u32, question: u32 }) bool {
    assert(bounds.head <= bounds.question);
    assert(bounds.question < emitter.count);

    if (!typing_ahead_extends(
        emitter,
        .{ .head = bounds.head, .question = bounds.question },
    )) return false;
    if (typing_ahead_seated(
        emitter,
        .{ .head = bounds.head, .question = bounds.question },
    )) return false;
    return !angle_argued(emitter, bounds.head);
}

fn typing_ahead_extends(emitter: *const Emitter, bounds: struct { head: u32, question: u32 }) bool {
    assert(bounds.head <= bounds.question);

    for (bounds.head..bounds.question) |held_usize| {
        const held: u32 = @intCast(held_usize);
        if (!line.word_is(emitter, held, &.{"extends"})) continue;

        const before = emit.back_of(emitter, held) orelse return true;
        if (!emit.is_dot(emitter, before)) return true;
    }

    return false;
}

fn typing_ahead_seated(emitter: *const Emitter, bounds: struct { head: u32, question: u32 }) bool {
    assert(bounds.question < emitter.count);

    if (!emit.roled(emitter, bounds.question, brace.role_spaced)) return false;
    if (emitter.brackets.angles_at(bounds.question) != 0) return false;
    assert(bounds.head < emitter.count);

    return type_seated(emitter, bounds.head);
}

fn angle_argued(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);

    if (!angle_spread_at(emitter, .{
        .depth = ternary_headed_depth(emitter, head),
        .position = head,
    })) return false;

    const before = join.coded_before(emitter, head) orelse return false;
    const text = emitter.tokens[before].text(emitter.source);
    const seated = walk.eql(text, "<") or walk.eql(text, ",") or walk.eql(text, "=");
    if (seated) return true;
    if (!emit.roled(emitter, before, brace.role_spaced)) return false;
    return walk.eql(text, "?") or walk.eql(text, ":");
}

fn angle_spread_at(emitter: *const Emitter, bounds: struct { depth: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    if (emitter.angled == 0) return false;

    const angle = emitter.angles[emitter.angled - 1];
    if (bounds.position > angle.close) return false;
    if (bounds.depth != angle.nest) return false;
    return emitter.brackets.angles_at(bounds.position) >= angle.depth;
}

pub fn ternary_wrapped(emitter: *const Emitter) bool {
    assert(emitter.wraps_owed <= core.wrap_depth_max);
    assert(emitter.count == emitter.tokens.len);

    for (emitter.wrapped[0..emitter.wraps_owed]) |held| {
        const branched = held.wrap == .ternary or held.wrap == .nested or held.wrap == .guarded;
        if (branched) return true;
    }

    return false;
}

fn type_seated(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);

    const before = join.coded_before(emitter, head) orelse return false;
    const text = emitter.tokens[before].text(emitter.source);
    const owned = walk.eql(text, "=") or walk.eql(text, "=>");
    if (owned) return true;

    const spaced = emit.roled(emitter, before, brace.role_spaced);
    const spaced_mark = spaced and (walk.eql(text, "?") or walk.eql(text, ":"));
    if (spaced_mark) return true;
    if (type_seated_element(emitter, before)) return true;
    if (type_seated_annotated(text, spaced)) return true;
    return type_seated_tested(emitter, before, text);
}

fn type_seated_element(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const token = emitter.tokens[before];
    if (token.is_punctuation(.bracket_open)) return true;
    if (!token.is_punctuation(.comma)) return false;
    if (emitter.depth == 0) return false;
    return line.frame(emitter).kind.eql(.{ .punctuation = .bracket_open });
}

fn type_seated_annotated(text: []const u8, spaced: bool) bool {
    assert(text.len <= std.math.maxInt(u32));

    const colon_tight = walk.eql(text, ":") and !spaced;
    if (colon_tight) return true;
    if (walk.eql(text, "as")) return true;
    return walk.eql(text, "satisfies");
}

fn type_seated_tested(emitter: *const Emitter, before: u32, text: []const u8) bool {
    assert(before < emitter.count);

    if (!walk.eql(text, "(")) return false;

    const close = join.closing_of(emitter, before) orelse return false;

    assert(close > before);

    if (list.paren_tested(emitter, .{ .close = close, .open = before })) return true;
    if (!emit.roled(emitter, before, brace.role_type)) return false;
    return list.paren_conditional(emitter, .{ .close = close, .open = before });
}

fn type_arrow_head(emitter: *const Emitter, arrow: u32) ?u32 {
    assert(arrow < emitter.count);

    const close = emit.back_of(emitter, arrow) orelse return null;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return null;

    const open = emitter.brackets.open_of(close) orelse return null;
    const before = emit.back_of(emitter, open) orelse return open;
    if (!walk.eql(emitter.tokens[before].text(emitter.source), ">")) return open;
    return angle_opening(emitter, before);
}

fn type_arrowed(emitter: *const Emitter, arrow: u32) bool {
    assert(arrow < emitter.count);

    const head = type_arrow_head(emitter, arrow) orelse return false;
    if (emit.roled(emitter, head, brace.role_type)) return true;

    const before = emit.back_of(emitter, head) orelse return false;
    if (!line.word_is(emitter, before, &.{"new"})) return false;
    if (emit.roled(emitter, before, brace.role_type)) return true;

    const modifier = emit.back_of(emitter, before) orelse return false;
    if (!line.word_is(emitter, modifier, &.{"abstract"})) return false;
    return emit.roled(emitter, modifier, brace.role_type);
}

fn return_conditional(emitter: *const Emitter, arrow: u32) ?u32 {
    assert(arrow < emitter.count);

    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return null;
    if (!type_arrowed(emitter, arrow)) return null;

    const head = type_arrow_head(emitter, arrow) orelse return null;
    const before = emit.back_of(emitter, head) orelse return null;
    if (!line.word_is(emitter, before, &.{"extends"})) return null;
    return return_conditional_scanned(emitter, .{ .arrow = arrow, .head = head });
}

fn return_conditional_scanned(
    emitter: *const Emitter,
    bounds: struct { arrow: u32, head: u32 },
) ?u32 {
    assert(bounds.arrow < emitter.count);
    assert(bounds.head < emitter.count);

    const angles = emitter.brackets.angles_at(bounds.arrow);
    var answered = false;
    var extended: u32 = 0;
    var questioned: u32 = 0;
    var last = bounds.arrow;
    var scan = emit.ahead_of(emitter, bounds.arrow) orelse return null;

    for (0..emitter.count) |_| {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);
        const opening = walk.is_open(token.kind) or token.kind == .block_start;

        const ended = walk.is_close(token.kind) or token.kind == .block_end or
            emitter.brackets.angles_at(scan) < angles or
            walk.eql(text, ";") or walk.eql(text, ",") or walk.eql(text, "=");

        if (opening) {
            scan = join.closing_of(emitter, scan) orelse break;
        } else if (ended) {
            break;
        } else if (emitter.brackets.angles_at(scan) == angles) {
            const question_open = walk.eql(text, "?") and !optional(emitter, scan);

            if (walk.eql(text, "extends")) {
                extended += 1;
            } else if (question_open) {
                if (extended == 0) break;

                extended -= 1;
                questioned += 1;
            } else if (walk.eql(text, ":")) {
                if (questioned == 0) break;

                questioned -= 1;
                answered = true;
            } else {}
        } else {}

        if (token.kind != .comment) last = scan;

        scan = emit.ahead_of(emitter, scan) orelse break;
    }

    if (!answered) return null;
    if (extended != 0) return null;
    if (questioned != 0) return null;
    return last;
}

fn return_arrow(emitter: *const Emitter, link: u32) ?u32 {
    assert(link < emitter.count);

    if (emitter.policy.type_words.len == 0) return null;

    var scan = link;

    for (0..return_scan_max) |_| {
        const before = emit.back_of(emitter, scan) orelse return null;

        assert(before < scan);

        const token = emitter.tokens[before];
        const closing = walk.is_close(token.kind) or token.kind == .block_end;

        if (closing) {
            scan = emitter.brackets.open_of(before) orelse return null;

            continue;
        }

        if (walk.is_open(token.kind)) return null;
        if (token.kind == .block_start) return null;

        const text = token.text(emitter.source);
        if (walk.eql(text, ";")) return null;
        if (walk.eql(text, "=")) return null;
        if (walk.eql(text, ",")) return null;

        if (return_conditional(emitter, before)) |end| {
            if (end > link) return before;
        }

        scan = before;
    }

    return null;
}

pub fn angle_opening(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const depth = emitter.brackets.angles_at(close);
    if (depth == 0) return null;

    var scan = close;

    for (0..emitter.count) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;

        assert(held < scan);

        if (walk.is_close(emitter.tokens[held].kind)) {
            scan = emitter.brackets.open_of(held) orelse return null;

            continue;
        }

        if (emitter.brackets.angles_at(held) < depth) {
            if (!walk.eql(emitter.tokens[held].text(emitter.source), "<")) return null;
            return held;
        }

        scan = held;
    }

    return null;
}

pub fn ternary_owns(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return ternary_headed(emitter, position) != null;
}

pub fn assign_ternaried(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);

    const head = own.value_head(emitter, position) orelse return null;
    const close, const question = ternary_headed(emitter, head) orelse return null;
    const end = emitter.brackets.code_after(close) orelse return null;
    const token = emitter.tokens[end];

    const ended = token.is_punctuation(.semicolon) or token.is_punctuation(.comma) or
        token.is_punctuation(.paren_close);

    assert(position < head);
    assert(close < end);

    if (!ended) return null;

    const typed = emit.roled(emitter, head, brace.role_type);
    const unbinary = typed or !ternary_binary(emitter, .{ .head = head, .question = question });

    if (unbinary) {
        if (!ternary_filled(emitter, .{ .head = head, .question = question })) return null;
    }

    return .{ end, end };
}

fn ternary_filled(emitter: *const Emitter, bounds: struct { head: u32, question: u32 }) bool {
    assert(bounds.head <= bounds.question);
    assert(bounds.question < emitter.count);

    const parted = ternary_filled_parted(
        emitter,
        .{ .head = bounds.head, .question = bounds.question },
    );

    const headline = parted orelse ternary_headline(
        emitter,
        .{ .head = bounds.head, .question = bounds.question },
    ) orelse return false;
    const membered = own.member_fluid_tail(emitter, .{ .head = bounds.head, .tail = headline });
    const tail = membered orelse headline;
    if (emitter.line_first >= tail) return false;
    if (tail < bounds.head) return false;

    const level = @max(emitter.printed, emitter.levels) + span.spread_count(emitter) +
        span.wrap_levels(emitter);

    const lined = ternary_filled_lined(emitter, .{ .head = bounds.head, .level = level });

    const from, const based = bind.operand_lined(emitter) orelse
        .{ lined, level * emitter.options.indent_width };

    return based + span.printed_columns(
        emitter,
        .{ .from = from, .to = tail },
    ) > emitter.options.line_width;
}

fn ternary_filled_parted(
    emitter: *const Emitter,
    bounds: struct { head: u32, question: u32 },
) ?u32 {
    assert(bounds.head <= bounds.question);
    assert(bounds.question < emitter.count);

    if (!emitter.policy.union_parts) return null;
    if (!emit.roled(emitter, bounds.head, brace.role_type)) return null;

    const equals = emit.back_of(emitter, bounds.head) orelse return null;
    return own.alias_test_parts(emitter, .{ .from = equals, .to = bounds.question });
}

fn ternary_filled_lined(emitter: *const Emitter, bounds: struct { head: u32, level: u32 }) u32 {
    assert(bounds.head < emitter.count);
    assert(emitter.line_first <= emitter.count);
    assert(bounds.level < std.math.maxInt(u32));

    const opens = jsx.hole_line(emitter);
    const equals = emit.back_of(emitter, bounds.head) orelse return opens;

    assert(equals < bounds.head);

    const aliased = own.alias_parted(
        emitter,
        .{ .equals = equals, .level = bounds.level, .opens = opens },
    );

    if (aliased) |held| return held;

    const wide = bounds.level * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = opens, .to = equals }) >
        emitter.options.line_width;

    return ternary_target_close(emitter, equals, wide) orelse opens;
}

fn ternary_target_close(emitter: *const Emitter, equals: u32, wide: bool) ?u32 {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return null;
    if (!emitter.tokens[equals].is_punctuation(.assign)) return null;

    const close = emit.back_of(emitter, equals) orelse return null;
    const kind = emitter.tokens[close].kind;
    const bracketed = kind == .block_end or kind.eql(.{ .punctuation = .bracket_close });

    if (bracketed) {
        const open = emitter.brackets.open_of(close) orelse return null;
        const before = emit.back_of(emitter, close) orelse return null;
        if (before == open) return null;
        return if (bind.binding(emitter, open)) close else null;
    }

    if (!wide) return null;

    const open = angle_opening(emitter, close) orelse return null;
    const head = emit.ahead_of(emitter, open) orelse return null;
    if (join.angle_hugged(emitter, .{ .close = close, .head = head })) return null;
    return close;
}

pub fn ternary_headline(emitter: *const Emitter, bounds: struct { head: u32, question: u32 }) ?u32 {
    assert(bounds.head <= bounds.question);
    assert(bounds.question < emitter.count);

    for (bounds.head..bounds.question) |index| {
        const scan: u32 = @intCast(index);

        if (walk.is_open(emitter.tokens[scan].kind)) {
            const empty = emit.ahead_of(emitter, scan) == join.closing_of(emitter, scan);

            if (!empty) {
                assert(scan <= emitter.count);

                return scan;
            }
        }
    }

    const tail = emit.back_of(emitter, bounds.question) orelse return null;
    const token = emitter.tokens[tail];

    assert(tail < bounds.question);

    if (token.kind == .comment) {
        const commented = std.mem.startsWith(u8, token.text(emitter.source), "//");
        if (commented) return emit.back_of(emitter, tail);
    }

    return tail;
}

pub fn branch_run_seat(emitter: *const Emitter, previous: u32) ?u32 {
    assert(previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.indent >= emitter.printed) return null;
    if (!binary_branched(emitter, previous)) return null;
    if (!span.binary_headless(emitter, previous)) return null;

    assert(emitter.indent < emitter.printed);

    return emitter.indent;
}

pub fn binary_branched(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head, const stop = span.binary_run(emitter, previous) orelse return false;
    const before = emit.back_of(emitter, head) orelse return false;

    assert(before < head);

    const question = binary_branched_question(
        emitter,
        .{ .before = before, .head = head, .stop = stop },
    ) orelse return false;
    return ternary_indents(emitter, question);
}

fn binary_branched_question(
    emitter: *const Emitter,
    bounds: struct { before: u32, head: u32, stop: u32 },
) ?u32 {
    assert(bounds.before < bounds.head);
    assert(bounds.stop < emitter.count);

    const token = emitter.tokens[bounds.before];
    const questioned = walk.eql(token.text(emitter.source), "?");

    if (questioned) {
        if (!optional(emitter, bounds.before)) {
            const colon = ternary_branch(emitter, bounds.before) orelse return null;
            if (emit.back_of(emitter, colon) != bounds.stop) return null;
            return bounds.before;
        }
    }

    if (!token.is_punctuation(.colon)) return null;

    const end = own.value_branch(emitter, bounds.head) orelse return null;
    if (emit.back_of(emitter, end) != bounds.stop) return null;
    return ternary_question(
        emitter,
        .{ .colon = bounds.before, .stop = bind.enclosing_open(emitter, bounds.before) orelse 0 },
    );
}

pub fn branch_wrap(
    emitter: *const Emitter,
    bounds: struct { end: u32, question: u32 },
    found: struct { u32, core.Wrap },
) struct { u32, core.Wrap } {
    assert(bounds.question < emitter.count);
    assert(bounds.end < emitter.count);
    assert(found[0] <= bounds.end);

    const stop = found[0];
    if (stop != bounds.end) return found;
    if (!ternary_indents(emitter, bounds.question)) return found;

    assert(stop == bounds.end);

    return .{ stop, .argued };
}

pub fn value_tested(
    emitter: *const Emitter,
    bounds: struct { end: u32, position: u32 },
) ?struct { u32, core.Wrap } {
    assert(bounds.position < emitter.count);
    assert(bounds.end < emitter.count);

    const tested = value_tested_stop(emitter, .{ .end = bounds.end, .position = bounds.position });
    const stop = tested orelse bounds.end;
    if (stop <= bounds.position) return null;
    if (!own.valued_binary(emitter, .{ .head = bounds.position, .stop = stop })) return null;

    assert(stop > bounds.position);

    return .{ stop, .paired };
}

fn value_tested_stop(emitter: *const Emitter, bounds: struct { end: u32, position: u32 }) ?u32 {
    assert(bounds.position < emitter.count);
    assert(bounds.end < emitter.count);

    const question = ternary_tested_by(emitter, bounds.position) orelse return null;
    if (question > bounds.end) return null;
    return emit.back_of(emitter, question);
}

pub fn ternary_indents(emitter: *const Emitter, question: u32) bool {
    assert(question < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const head = ternary_head(emitter, question) orelse return false;
    const seat = emit.back_of(emitter, head) orelse return false;
    const token = emitter.tokens[seat];
    const text = token.text(emitter.source);

    assert(seat < head);

    if (walk.eql(text, "return")) return !ternary_sequenced(emitter, question);
    if (walk.eql(text, "throw")) return !ternary_sequenced(emitter, question);

    const open = if (token.is_punctuation(.comma)) bind.enclosing_open(emitter, seat) else seat;
    const held = open orelse return false;
    if (!emitter.tokens[held].is_punctuation(.paren_open)) return false;
    return list.calling(emitter, held);
}

fn ternary_sequenced(emitter: *const Emitter, question: u32) bool {
    assert(question < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const colon = ternary_branch(emitter, question) orelse return false;
    const close = ternary_end(emitter, colon) orelse return false;
    const held = emit.ahead_of(emitter, close) orelse return false;

    assert(held > close);

    return emitter.tokens[held].is_punctuation(.comma);
}

pub fn ternary_binary(emitter: *const Emitter, bounds: struct { head: u32, question: u32 }) bool {
    assert(bounds.head <= bounds.question);
    assert(bounds.question < emitter.count);

    const whole =
        ternary_binary_whole(emitter, .{ .head = bounds.head, .question = bounds.question });
    var scan = if (whole) bounds.head + 1 else bounds.head;
    const until = if (whole) join.closing_of(emitter, bounds.head) orelse
        bounds.question else bounds.question;
    var found = false;

    while (scan < until) {
        assert(scan < emitter.count);

        const token = emitter.tokens[scan];

        if (tmpl.spanned_unit(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const opens = walk.is_open(token.kind) or token.kind == .block_start;

        if (opens) {
            const end = join.closing_of(emitter, scan) orelse return false;

            assert(end > scan);

            scan = end + 1;

            continue;
        }

        if (whole) {
            if (ternary_loose(emitter, scan)) return false;
        }

        const text = token.text(emitter.source);

        if (binary_operator(text)) {
            const angled = angle_text(text) and !emit.roled(emitter, scan, brace.role_spaced);

            found = found or !angled;
        }

        scan += 1;
    }

    return found;
}

pub fn ternary_loose(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.tokens.len == emitter.count);

    const token = emitter.tokens[scan];
    if (token.is_punctuation(.comma)) return true;

    const text = token.text(emitter.source);
    if (walk.eql(text, "?")) return !optional(emitter, scan);
    if (walk.eql(text, "=>")) return true;
    if (walk.eql(text, "yield")) return true;
    return own.assign_operator(emitter, scan);
}

fn ternary_binary_whole(emitter: *const Emitter, bounds: struct { head: u32, question: u32 }) bool {
    assert(bounds.head <= bounds.question);
    assert(bounds.question < emitter.count);

    if (!emitter.tokens[bounds.head].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, bounds.head) orelse return false;

    assert(close > bounds.head);

    return emit.ahead_of(emitter, close) == bounds.question;
}

fn angle_text(text: []const u8) bool {
    assert(text.len <= std.math.maxInt(u32));

    for (text) |byte| {
        switch (byte) {
            '<', '>' => {},
            else => return false,
        }
    }

    return true;
}

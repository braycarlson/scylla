const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../../syntax.zig").Token;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const hug = @import("hug.zig");
const join = @import("join.zig");
const jsx = @import("jsx.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const merge = @import("merge.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const test_names = @import("../test_names.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;

const Composed = struct {
    calls: u32 = 0,
    found: bool = false,
    last: u32 = 0,
    newed: bool,
    owed_calls: u32 = 0,
    owed_found: bool = false,
};

const Piece = struct {
    from: u32,
    to: u32,
    depth: u32,
};

const Queue = struct {
    pieces: [simple_work_max]Piece,
    queued: u32,
};

const ShortSplit = union(enum) {
    cast: u32,
    operator: u32,
    plain,
};

const ArrowSeat = struct {
    chained: bool,
    listed: bool,
    owned: bool,
    paren: bool,
    valued: bool,
};

const SimpleNested = struct { close: u32, depth: u32, open: u32 };
const SimpleSpan = struct { start: u32, stop: u32 };
const argument_count_max: u32 = 64;
const arrow_type_max: u32 = 24;

const arrow_type_words: [12][]const u8 = .{
    "any",
    "bigint",
    "boolean",
    "never",
    "null",
    "number",
    "object",
    "string",
    "symbol",
    "undefined",
    "unknown",
    "void",
};

const callee_heads: [3][]const u8 = .{ "import", "super", "this" };
const callee_links: [4][]const u8 = .{ "!", ".", "?.", "this" };
const called_words: [3][]const u8 = .{ ">", "?.", "import" };
const callee_scan_max: u32 = 32;
const cast_stops: [6][]const u8 = .{ "=>", "||", "&&", "??", "=", "," };
const cast_words: [2][]const u8 = .{ "as", "satisfies" };

const import_type_marks: [10][]const u8 = .{
    "&",
    "<",
    "as",
    "extends",
    "is",
    "keyof",
    "readonly",
    "satisfies",
    "typeof",
    "|",
};

const operand_narrow_max: u32 = 8;
const piece_prefixes: [6][]const u8 = .{ "!", "+", "++", "-", "--", "~" };
const piece_suffixes: [2][]const u8 = .{ "++", "--" };
const primary_keywords: [7][]const u8 = .{
    "false",
    "import",
    "null",
    "super",
    "this",
    "true",
    "undefined",
};
const logical_level_max: u32 = 3;
const member_marks: [2][]const u8 = .{ ".", "?." };
const regex_pattern_max: u32 = 5;
const comment_trail_max: u32 = 16;
const return_scan_max: u32 = 128;

const short_operators: [25][]const u8 = .{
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
    "??",
    "^",
    "in",
    "instanceof",
    "|",
    "||",
};

const simple_step_max: u32 = 256;

const simple_types: [15][]const u8 = .{
    "any",
    "bigint",
    "boolean",
    "false",
    "never",
    "null",
    "number",
    "object",
    "string",
    "symbol",
    "this",
    "true",
    "undefined",
    "unknown",
    "void",
};

const simple_work_max: u32 = 64;
const test_argument_max: u32 = 3;
const test_setups: [4][]const u8 = .{ "afterAll", "afterEach", "beforeAll", "beforeEach" };
const test_wrappers: [4][]const u8 = .{ "async", "fakeAsync", "inject", "waitForAsync" };
const type_head_max: u32 = 64;
const unary_marks: [4][]const u8 = .{ "!", "+", "-", "~" };
const hook_argument_max: u32 = 3;
const annotation_steps_max: u32 = 64;
const wrapped_words: [2][]const u8 = .{ "return", "throw" };
pub const binary_level_max: u32 = 13;

const binary_levels: [25]struct { []const u8, u32 } = .{
    .{ "??", 1 },
    .{ "||", 2 },
    .{ "&&", 3 },
    .{ "|", 4 },
    .{ "^", 5 },
    .{ "&", 6 },
    .{ "==", 7 },
    .{ "===", 7 },
    .{ "!=", 7 },
    .{ "!==", 7 },
    .{ "<", 8 },
    .{ ">", 8 },
    .{ "<=", 8 },
    .{ ">=", 8 },
    .{ "in", 8 },
    .{ "instanceof", 8 },
    .{ "<<", 9 },
    .{ ">>", 9 },
    .{ ">>>", 9 },
    .{ "+", 10 },
    .{ "-", 10 },
    .{ "*", 11 },
    .{ "/", 11 },
    .{ "%", 11 },
    .{ "**", 12 },
};

const binary_operator_max: u32 = 64;

pub fn argument_end(emitter: *const Emitter, bounds: struct { close: u32, from: u32 }) u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.close < emitter.count);

    if (core.memo_found(
        emitter,
        .argument_end,
        .{ .argument = bounds.close, .position = bounds.from },
    )) |answer| return answer;

    const held = argument_end_scanned(emitter, .{ .close = bounds.close, .from = bounds.from });

    core.memo_store(
        emitter,
        .argument_end,
        .{ .answer = held, .argument = bounds.close, .position = bounds.from },
    );

    return held;
}

fn argument_end_scanned(emitter: *const Emitter, bounds: struct { close: u32, from: u32 }) u32 {
    assert(bounds.from <= emitter.count);
    assert(bounds.close <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan < bounds.close) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const separated = kind.eql(.{ .punctuation = .comma }) or
                kind.eql(.{ .punctuation = .semicolon });

            if (separated) {
                if (emitter.brackets.angles_at(scan) == 0) return scan;
            }
        } else {}

        scan += 1;
    }

    return bounds.close;
}

fn arguments_simple(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open <= pair.close);
    assert(pair.close < emitter.count);

    const from = argument_head(emitter, .{ .close = pair.close, .scan = pair.open }) orelse
        return true;
    const to = emit.back_of(emitter, pair.close) orelse return true;
    if (to < from) return true;

    if (!emitter.policy.chain_simples) {
        for (from..to + 1) |scan| {
            const position: u32 = @intCast(scan);
            if (emitter.tokens[position].kind != .comment) continue;
            if (comment_hardened(emitter, position)) return false;
        }
    }

    var queue: Queue = .{ .pieces = undefined, .queued = 0 };

    _ = simple_items(
        emitter,
        &queue,
        .{ .close = pair.close, .depth = 0, .open = pair.open },
    ) orelse return false;

    assert(queue.queued <= simple_work_max);

    if (queue.queued == 0) return true;
    return simple_walked(emitter, &queue);
}

pub fn functioned(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    var head = bounds.from;

    if (walk.eql(emitter.tokens[head].text(emitter.source), "async")) {
        const after = emit.ahead_of(emitter, head) orelse return false;
        if (after >= bounds.to) return false;

        head = after;
    }

    if (walk.eql(emitter.tokens[head].text(emitter.source), "<")) {
        head = functioned_generic(emitter, .{ .head = head, .to = bounds.to });
    }

    const token = emitter.tokens[head];
    if (walk.eql(token.text(emitter.source), "function")) return true;
    if (token.is_punctuation(.paren_open)) return arrow_parted(
        emitter,
        .{ .open = head, .to = bounds.to },
    );
    if (token.kind != .identifier) return false;

    const after = emit.ahead_of(emitter, head) orelse return false;
    if (after >= bounds.to) return false;
    return walk.eql(emitter.tokens[after].text(emitter.source), "=>");
}

fn functioned_generic(emitter: *const Emitter, bounds: struct { head: u32, to: u32 }) u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.to <= emitter.count);

    if (join.angle_close(emitter, bounds.head)) |close| {
        if (emit.ahead_of(emitter, close)) |after| {
            if (after < bounds.to) return after;
        }
    }

    var scan = bounds.head + 1;

    while (scan < bounds.to) : (scan += 1) {
        if (emitter.brackets.angles_at(scan) == 0) break;
    }

    if (scan >= bounds.to) return bounds.head;
    if (scan <= bounds.head + 1) return bounds.head;
    assert(scan <= emitter.count);

    return scan;
}

fn arrow_parted(emitter: *const Emitter, bounds: struct { open: u32, to: u32 }) bool {
    assert(bounds.open < emitter.count);
    assert(emitter.tokens[bounds.open].is_punctuation(.paren_open));

    const close = join.closing_of(emitter, bounds.open) orelse return false;
    if (close >= bounds.to) return false;
    if (!own.arrow_signed(emitter, close)) return false;

    var depth: u32 = 0;
    var scan = close + 1;

    while (scan < bounds.to) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (walk.eql(token.text(emitter.source), "=>")) return true;
        } else {}

        scan += 1;
    }

    return false;
}

pub fn spread_arrowed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const after = emit.ahead_of(emitter, position) orelse return false;
    const text = emitter.tokens[after].text(emitter.source);
    if (walk.eql(text, "=>")) return !arrow_asserted(emitter, after);
    if (!emitter.tokens[after].is_punctuation(.colon)) return false;
    if (tern.ternary(emitter, after)) return false;

    const angles = emitter.brackets.angles_at(after);
    var scan = after;

    for (0..type_head_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return false;
        const kind = emitter.tokens[held].kind;

        assert(held > scan);

        if (walk.is_close(kind)) return false;

        if (emitter.brackets.angles_at(held) <= angles) {
            if (hug.starts_a_body(emitter, held)) return false;
        }

        if (walk.eql(emitter.tokens[held].text(emitter.source), "=>")) return true;

        scan = if (walk.is_open(kind))
            emitter.brackets.close_of(held) orelse return false
        else
            held;
    }

    return false;
}

fn arrow_asserted(emitter: *const Emitter, arrow: u32) bool {
    assert(arrow < emitter.count);
    assert(emitter.roles.len == emitter.count);

    const held = emit.ahead_of(emitter, arrow) orelse return false;
    if (!walk.eql(emitter.tokens[held].text(emitter.source), "<")) return false;
    if (emitter.roles[held] & (brace.role_jsx | brace.role_jsx_tag) != 0) return false;
    return !cast_bodied(emitter, held);
}

fn hooked_arguments(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var heads: [hook_argument_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    var count: u32 = 0;
    var start = argument_head(emitter, .{ .close = pair.close, .scan = pair.open });

    while (start) |from| {
        const to = argument_end(emitter, .{ .close = pair.close, .from = from });

        if (count == hook_argument_max) return false;

        heads[count] = .{ from, to };
        count += 1;
        start = argument_head(emitter, .{ .close = pair.close, .scan = to });
    }

    const counted = count >= 2 and count <= 3;
    if (!counted) return false;

    const callback, const callback_end = heads[count - 2];
    const deps, const deps_end = heads[count - 1];

    return hooked_callback(emitter, .{ .from = callback, .to = callback_end }) and
        hooked_deps(emitter, .{ .from = deps, .to = deps_end });
}

fn hooked_callback(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to <= emitter.count);

    var head = bounds.from;

    if (walk.eql(emitter.tokens[head].text(emitter.source), "async")) {
        const after = emit.ahead_of(emitter, head) orelse return false;
        if (after >= bounds.to) return false;

        head = after;
    }

    if (!emitter.tokens[head].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, head) orelse return false;
    if (close >= bounds.to) return false;
    if (emit.ahead_of(emitter, head) != close) return false;

    const arrow = emit.ahead_of(emitter, close) orelse return false;
    if (arrow >= bounds.to) return false;
    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return false;

    const held = emit.ahead_of(emitter, arrow) orelse return false;
    return emitter.tokens[held].kind == .block_start;
}

fn hooked_deps(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to <= emitter.count);

    if (!emitter.tokens[bounds.from].is_punctuation(.bracket_open)) return false;

    const close = join.closing_of(emitter, bounds.from) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return true;

    return after >= bounds.to;
}

fn composes(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var count: u32 = 0;
    var start = argument_head(emitter, .{ .close = pair.close, .scan = pair.open });

    while (start) |from| {
        const to = argument_end(emitter, .{ .close = pair.close, .from = from });

        count += 1;

        if (count > argument_count_max) return false;
        if (functioned(emitter, .{ .from = from, .to = to })) return true;

        start = argument_head(emitter, .{ .close = pair.close, .scan = to });
    }

    return false;
}

fn arrow_bodied(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    const head = emit.ahead_of(emitter, position) orelse return null;
    const coded = arrow_body_coded(emitter, head);
    if (emitter.tokens[coded].kind == .block_start) return null;

    const end = arrow_bodied_end(emitter, .{ .head = head, .position = position }) orelse
        return null;
    if (bodied_arrow(emitter, .{ .end = end, .head = coded })) return null;

    const last = arrow_last(emitter, end) orelse return null;
    if (arrow_sequence(emitter, .{ .head = head, .last = last })) return null;
    if (last < head) return null;
    return .{ last, .bodied };
}

fn arrow_last(emitter: *const Emitter, end: u32) ?u32 {
    assert(end <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var last = emit.word_before(emitter, end) orelse return null;

    for (0..emitter.count) |_| {
        if (emitter.tokens[last].kind != .comment) return last;

        const before = emit.word_before(emitter, last) orelse return last;
        if (!body.parts_at(emitter, .{ .position = last, .previous = before })) return last;

        last = before;
    }

    return last;
}

pub fn arrow_body_coded(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[head].kind != .comment) return head;

    const coded = line.coding(emitter, head) orelse return head;
    if (emit.roled(emitter, coded, brace.role_jsx_wrap)) return coded;

    const text = emitter.tokens[head].text(emitter.source);
    if (!std.mem.startsWith(u8, text, "/*")) return head;
    if (std.mem.findScalar(u8, text, '\n') != null) return head;
    return coded;
}

pub fn arrow_wrapped(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.arrow_bodies) return null;
    if (!walk.eql(emitter.tokens[position].text(emitter.source), "=>")) return null;

    const typed = if (emit.ahead_of(emitter, position)) |held|
        list.returned_typed(emitter, held)
    else
        false;

    if (typed) return null;

    const sequenced = if (emit.ahead_of(emitter, position)) |held|
        list.arrow_sequenced(emitter, held)
    else
        false;

    if (sequenced) return null;
    if (jsx.arrow_bodied(emitter, position)) |last| return .{ last, .bodied };
    if (jsx.unframed(emitter)) return null;

    const chain_tail = own.chain_tailed(emitter, position, .bodied);
    const headed = emitter.arrowed or emitter.arrow_head == position or chain_tail;
    if (headed) return arrow_bodied(emitter, position);

    const chained = arrow_chained_head(emitter, position);

    if (chained) {
        const rooted = emitter.depth == 0 or emitter.arrowed;
        if (rooted) return arrow_bodied(emitter, position);
        if (arrow_bodied(emitter, position)) |held| return held;
    }

    if (arrow_branched(emitter, position)) |held| return held;
    if (arrow_stated(emitter, position)) return arrow_bodied(emitter, position);
    if (arrow_exported(emitter, position)) return arrow_bodied(emitter, position);
    if (emitter.depth == 0) return null;
    if (return_arrowed(emitter, position)) return arrow_bodied(emitter, position);
    return arrow_wrapped_seated(emitter, position, chained);
}

fn arrow_wrapped_seated(
    emitter: *const Emitter,
    position: u32,
    chained: bool,
) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.depth > 0);

    const frame = emitter.nest[emitter.depth - 1];

    const seat: ArrowSeat = .{
        .chained = chained,
        .listed = frame.kind.eql(.{ .punctuation = .bracket_open }) and list.spreads(emitter),
        .owned = frame.kind.eql(.{ .punctuation = .paren_open }) and list.spreads(emitter),
        .paren = frame.kind.eql(.{ .punctuation = .paren_open }),
        .valued = frame.kind == .block_start and !tern.typed_frame(emitter),
    };

    const unhugged = arrow_unhugged(emitter, frame, position);
    const spread_valued = if (seat.valued) list.spreads(emitter) else false;
    const admitted = seat.owned or seat.listed or spread_valued or unhugged;
    if (!admitted) return null;

    const head = emit.ahead_of(emitter, position) orelse return null;
    if (head >= frame.close) return null;

    const item = argument_start(emitter, .{ .open = frame.open, .position = position });
    const valued_seat =
        valued_start(emitter, .{ .position = position, .start = item }, seat.valued);
    const branched = branched_start(emitter, .{ .position = position, .start = valued_seat });
    const seated_at = branched orelse valued_seat;
    const start = defaulted_start(emitter, .{ .position = position, .start = seated_at });

    const end = if (branched == null)
        argument_end(emitter, .{ .close = frame.close, .from = head })
    else
        branched_end(emitter, .{ .close = frame.close, .position = position });

    const body_head = line.coding(emitter, position) orelse head;
    const body_from = if (body_head < frame.close) body_head else head;
    const seated = seat.owned or seat.listed;
    const coded = if (seated) comments_passed(emitter, .{ .end = end, .start = start }) else start;
    const bodied = bodied_arrow(emitter, .{ .end = end, .head = body_from });
    const led = bodied and arrow_body_led(emitter, position);
    if (bodied != led) return null;
    if (!functioned(emitter, .{ .from = coded, .to = end })) return null;

    if (start != seated_at) {
        if (!item_overflows(emitter, .{ .end = end, .item = item })) return null;
    }

    return arrow_wrapped_tail(
        emitter,
        seat,
        frame,
        .{ .end = end, .head = head, .led = led, .position = position },
        coded != start,
    );
}

fn arrow_body_led(emitter: *const Emitter, arrow: u32) bool {
    assert(arrow < emitter.count);
    assert(walk.eql(emitter.tokens[arrow].text(emitter.source), "=>"));

    if (!emitter.policy.comment_suffix) return false;

    const coded = line.coding(emitter, arrow) orelse return false;
    const last = emit.back_of(emitter, coded) orelse return false;
    if (last == arrow) return false;
    if (walk.eql(emitter.tokens[coded].text(emitter.source), "<")) return false;
    return body.parts_at(emitter, .{ .position = coded, .previous = last });
}

fn comments_passed(emitter: *const Emitter, range: core.Range) u32 {
    assert(range.start < emitter.count);
    assert(range.end <= emitter.count);

    var held = range.start;

    while (held < range.end) {
        if (emitter.tokens[held].kind != .comment) break;

        const ahead = emit.ahead_of(emitter, held) orelse break;

        assert(ahead > held);

        held = ahead;
    }

    return held;
}

fn arrow_wrapped_tail(
    emitter: *const Emitter,
    seat: ArrowSeat,
    frame: core.Frame,
    bounds: struct { end: u32, head: u32, led: bool, position: u32 },
    commented: bool,
) ?struct { u32, core.Wrap } {
    assert(bounds.head <= bounds.end);
    assert(bounds.end <= frame.close);
    assert(bounds.position < emitter.count);

    const ternary = ternary_bodied(emitter, .{ .from = bounds.head, .to = bounds.end });
    const called = called_arguments(emitter, .{ .from = bounds.head, .to = bounds.end }) != null;
    const grouped = bounds.led or called or ternary;

    if (ternary) {
        const comma = emitter.tokens[bounds.end].is_punctuation(.comma);

        const seated = bounds.end == frame.close or
            emit.ahead_of(emitter, bounds.end) == frame.close or
            (seat.valued and comma) or ((seat.owned or seat.listed) and comma);

        const grouped_paren = seat.paren and !seat.owned and
            arrow_unhugged(emitter, frame, bounds.position);

        const ternary_seated = (seat.owned or seat.listed or seat.valued or grouped_paren) and
            seated;

        if (!ternary_seated) return null;
    }

    const tail = bounds.end == frame.close or emit.ahead_of(emitter, bounds.end) == frame.close;
    const last = arrow_last(emitter, bounds.end) orelse return null;
    if (last < bounds.head) return null;

    const word = emit.word_before(emitter, bounds.end) orelse return null;
    const trailed = emitter.tokens[word].kind == .comment;
    const seated = seat.owned and tail and grouped and !seat.chained;
    const hugged = seated and !commented and !trailed;
    return .{ last, if (hugged) .hugged else .bodied };
}

fn tested_each(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const close = emit.back_of(emitter, open) orelse return false;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return false;

    const inner = emitter.brackets.open_of(close) orelse return false;
    const name = emit.word_before(emitter, inner) orelse return false;
    const text = emitter.tokens[name].text(emitter.source);
    const named = walk.eql(text, "each") or walk.eql(text, "for");
    if (!named) return false;

    const dot = emit.word_before(emitter, name) orelse return false;
    if (!emitter.tokens[dot].is_punctuation(.dot)) return false;
    return tested_callee(emitter, dot);
}

fn tested_head(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    const end = tmpl.template_body(emitter, bounds.from) orelse bounds.from;

    if (end == bounds.from) {
        if (emitter.tokens[bounds.from].kind != .string) return false;
    }

    var after = emit.ahead_of(emitter, end);

    for (0..test_argument_max) |_| {
        const held = after orelse break;
        if (held >= bounds.to) break;
        if (emitter.tokens[held].kind != .comment) break;

        after = emit.ahead_of(emitter, held);
    }

    const held = after orelse return true;
    return held >= bounds.to;
}

fn tested_simple(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    var head = bounds.from;

    if (walk.eql(emitter.tokens[head].text(emitter.source), "async")) {
        head = argument_head(emitter, .{ .close = bounds.to, .scan = head }) orelse return false;
    }

    if (walk.eql(emitter.tokens[head].text(emitter.source), "function")) {
        const after = argument_head(emitter, .{ .close = bounds.to, .scan = head }) orelse
            return false;

        head = after;

        if (emitter.tokens[after].kind == .identifier) {
            head = argument_head(emitter, .{ .close = bounds.to, .scan = after }) orelse after;
        }
    }

    if (!emitter.tokens[head].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, head) orelse return false;
    if (close >= bounds.to) return false;

    var scan = head + 1;

    while (scan < close) : (scan += 1) {
        if (emitter.tokens[scan].is_punctuation(.comma)) return false;
    }

    return tested_bodied(emitter, .{ .close = close, .to = bounds.to });
}

fn tested_bodied(emitter: *const Emitter, bounds: struct { close: u32, to: u32 }) bool {
    assert(bounds.close < bounds.to);
    assert(bounds.to < emitter.count);

    const after = argument_head(emitter, .{ .close = bounds.to, .scan = bounds.close }) orelse
        return false;
    if (emitter.tokens[after].kind == .block_start) return true;
    if (!walk.eql(emitter.tokens[after].text(emitter.source), "=>")) return false;

    const held = emit.ahead_of(emitter, after) orelse return false;
    return emitter.tokens[held].kind == .block_start;
}

fn tested_callee(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return tested_callee_count(emitter, open) > 0;
}

fn tested_callee_count(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var names: [test_names.name_max][]const u8 = @splat("");
    var count: u32 = 0;
    var scan = emit.word_before(emitter, open);

    for (0..emitter.count) |_| {
        const held = scan orelse break;
        const token = emitter.tokens[held];

        assert(held < open);

        if (token.kind == .identifier) {
            if (count == test_names.name_max) return 0;

            names[count] = token.text(emitter.source);
            count += 1;
            scan = emit.word_before(emitter, held);

            if (scan) |before| {
                if (!emitter.tokens[before].is_punctuation(.dot)) scan = null;
            }

            continue;
        }

        if (!token.is_punctuation(.dot)) break;

        scan = emit.word_before(emitter, held);
    }

    if (count == 0) return 0;
    if (!test_names.listed(names[0..count])) return 0;

    assert(count <= test_names.name_max);

    return count;
}

pub fn tested_dot(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.test_joins) return false;
    if (!emit.is_dot(emitter, position)) return false;

    const name = emit.ahead_of(emitter, position) orelse return false;
    if (emitter.tokens[name].kind != .identifier) return false;

    const open = emit.ahead_of(emitter, name) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    if (tested_callee_count(emitter, open) < 3) return false;
    return tested_arguments(emitter, .{ .close = close, .open = open });
}

pub fn spanned_body(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (tmpl.template_body(emitter, position)) |end| return end;
    return span.jsx_body(emitter, position);
}

fn tested_arguments(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.policy.test_joins) return false;
    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;

    const each = tested_each(emitter, pair.open);

    if (!each) {
        if (!list.calling(emitter, pair.open)) return false;
        if (tested_wrapped(emitter, pair)) return true;
        if (!tested_callee(emitter, pair.open)) return false;
    }

    var heads: [test_argument_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    var count: u32 = 0;
    var start = argument_head(emitter, .{ .close = pair.close, .scan = pair.open });

    while (start) |from| {
        const to = argument_end(emitter, .{ .close = pair.close, .from = from });

        if (count == test_argument_max) return false;

        heads[count] = .{ from, to };
        count += 1;
        start = argument_head(emitter, .{ .close = pair.close, .scan = to });
    }

    assert(count <= test_argument_max);

    if (count < 2) return false;

    if (!each) {
        const title, const title_end = heads[0];
        if (!tested_head(emitter, .{ .from = title, .to = title_end })) return false;
    }

    const second, const second_end = heads[1];
    const wrapped = tested_wrapper(emitter, .{ .from = second, .to = second_end });

    if (!wrapped) {
        if (!functioned(emitter, .{ .from = second, .to = second_end })) return false;
    }

    if (count == 2) return true;

    const third, const third_end = heads[2];
    if (emitter.tokens[third].kind != .number) return false;
    if (argument_head(emitter, .{ .close = third_end, .scan = third }) != null) return false;
    if (wrapped) return true;
    return tested_simple(emitter, .{ .from = second, .to = second_end });
}

fn tested_wrapped(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const from = argument_head(emitter, .{ .close = pair.close, .scan = pair.open }) orelse
        return false;
    const to = argument_end(emitter, .{ .close = pair.close, .from = from });
    if (argument_head(emitter, .{ .close = pair.close, .scan = to }) != null) return false;

    const callee = emit.word_before(emitter, pair.open) orelse return false;

    if (emit.back_of(emitter, callee)) |held| {
        if (emit.is_dot(emitter, held)) return false;
    }

    if (line.word_is(emitter, callee, &test_setups)) return tested_wrapper(
        emitter,
        .{ .from = from, .to = to },
    );
    if (!line.word_is(emitter, callee, &test_wrappers)) return false;
    if (!functioned(emitter, .{ .from = from, .to = to })) return false;
    if (emitter.depth == 0) return false;
    return emitter.nest[emitter.depth - 1].joined;
}

fn tested_wrapper(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to < emitter.count);

    if (!line.word_is(emitter, bounds.from, &test_wrappers)) return false;

    const open = emit.ahead_of(emitter, bounds.from) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    return emit.word_before(emitter, bounds.to) == close;
}

pub fn tested_joined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.policy.test_joins) return false;
    if (emitter.depth == 0) return false;
    if (position == 0) return false;
    return emitter.nest[emitter.depth - 1].joined;
}

pub fn joined_arguments(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (tested_arguments(emitter, pair)) return true;
    if (!emitter.policy.test_joins) return false;
    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (!list.calling(emitter, pair.open)) return false;
    if (list.required_arguments(emitter, pair.open)) return true;
    return hooked_arguments(emitter, pair);
}

pub fn hugged_first(
    emitter: *const Emitter,
    bounds: struct { close: u32, open: u32, position: u32 },
) bool {
    assert(bounds.open < bounds.close);
    assert(bounds.close < emitter.count);

    var heads: [2]struct { u32, u32 } = .{ .{ 0, 0 }, .{ 0, 0 } };
    var argued: u32 = 0;
    var start = argument_head(emitter, .{ .close = bounds.close, .scan = bounds.open });

    while (start) |from| {
        const to = argument_end(emitter, .{ .close = bounds.close, .from = from });

        if (argued == 2) return false;

        heads[argued] = .{ from, to };
        argued += 1;
        start = argument_head(emitter, .{ .close = bounds.close, .scan = to });
    }

    if (argued != 2) return false;

    const lead_from, const lead_to = heads[0];

    if (lead_from >= bounds.position) return false;
    if (bounds.position >= lead_to) return false;
    if (!functioned(emitter, .{ .from = lead_from, .to = lead_to })) return false;
    if (!bodied_tail(emitter, .{ .from = lead_from, .to = lead_to })) return false;
    if (!blocked_first(emitter, .{ .from = lead_from, .to = lead_to })) return false;
    if (!body_ended(emitter, lead_to)) return false;

    const tail_at, const tail_to = heads[1];
    if (tail_at >= tail_to) return false;

    const tail_from = blocks_passed(emitter, .{ .from = tail_at, .to = tail_to }) orelse
        return false;

    if (!short_argument(emitter, .{ .from = tail_from, .to = tail_to })) return false;
    return !groupable_argument(emitter, .{ .from = tail_from, .to = tail_to });
}

fn blocks_passed(emitter: *const Emitter, bounds: core.Bounds) ?u32 {
    assert(bounds.from < bounds.to);
    assert(bounds.to <= emitter.count);

    var scan = bounds.from;

    while (scan < bounds.to) {
        const token = emitter.tokens[scan];
        if (token.kind != .comment) return scan;

        const text = token.text(emitter.source);
        if (std.mem.startsWith(u8, text, "//")) return null;
        if (std.mem.findScalar(u8, text, '\n') != null) return null;

        const after = emit.ahead_of(emitter, scan) orelse return null;
        if (body.parts_at(emitter, .{ .position = after, .previous = scan })) return null;

        scan = after;
    }

    return null;
}

fn argument_head(emitter: *const Emitter, bounds: struct { close: u32, scan: u32 }) ?u32 {
    assert(bounds.scan < emitter.count);
    assert(bounds.close < emitter.count);

    const held = emit.ahead_of(emitter, bounds.scan) orelse return null;

    assert(held > bounds.scan);

    if (held >= bounds.close) return null;
    return held;
}

fn groupable_argument(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    const kind = emitter.tokens[bounds.from].kind;
    const grouping = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
    if (!grouping) return false;

    const close = join.closing_of(emitter, bounds.from) orelse return false;
    const after = emit.ahead_of(emitter, close);
    const whole = after == bounds.to;

    if (!whole) {
        const cast =
            if (after) |held| cast_before(emitter, .{ .held = held, .to = bounds.to }) else false;
        if (!cast) return false;
    }

    return emit.ahead_of(emitter, bounds.from) != close;
}

fn cast_before(emitter: *const Emitter, bounds: struct { held: u32, to: u32 }) bool {
    assert(bounds.held < emitter.count);
    assert(bounds.to <= emitter.count);

    if (bounds.held >= bounds.to) return false;
    return word_listed(&cast_words, emitter.tokens[bounds.held].text(emitter.source));
}

fn short_argument(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    const stop = argument_last(emitter, bounds) orelse return false;
    const short = short_split(emitter, .{ .from = bounds.from, .stop = stop }) orelse return false;

    return switch (short) {
        .cast => |held| short_cast(emitter, .{ .from = bounds.from, .stop = stop, .word = held }),
        .operator => |held| short_operated(
            emitter,
            .{ .from = bounds.from, .operator = held, .stop = stop },
        ),
        .plain => short_plain(emitter, .{ .from = bounds.from, .stop = stop }),
    };
}

fn short_split(emitter: *const Emitter, bounds: struct { from: u32, stop: u32 }) ?ShortSplit {
    assert(bounds.from <= bounds.stop);
    assert(bounds.stop < emitter.count);

    var depth: u32 = 0;
    var short: ShortSplit = .plain;
    var scan = bounds.from;

    while (scan <= bounds.stop) : (scan += 1) {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);

        if (walk.eql(text, "<")) {
            if (join.angle_close(emitter, scan)) |close| {
                assert(close > scan);

                scan = close;

                continue;
            }
        }

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const casts = scan > bounds.from and word_listed(&cast_words, text);
            const operates = !casts and
                short_operator(emitter, .{ .from = bounds.from, .scan = scan });
            const found = short != .plain;

            if (walk.eql(text, "?")) return null;

            if (casts) {
                if (found) return null;

                short = .{ .cast = scan };
            } else if (operates) {
                if (found) return null;

                short = .{ .operator = scan };
            } else {}
        } else {}
    }

    return short;
}

fn short_operator(emitter: *const Emitter, bounds: struct { from: u32, scan: u32 }) bool {
    assert(bounds.from <= bounds.scan);
    assert(bounds.scan < emitter.count);

    if (!word_listed(
        &short_operators,
        emitter.tokens[bounds.scan].text(emitter.source),
    )) return false;

    const held = emit.back_of(emitter, bounds.scan) orelse return false;
    if (held < bounds.from) return false;
    return walk.ends_operand(emitter.tokens[held].kind);
}

fn short_operated(
    emitter: *const Emitter,
    bounds: struct { from: u32, operator: u32, stop: u32 },
) bool {
    assert(bounds.from < bounds.operator);
    assert(bounds.operator <= bounds.stop);

    const before = emit.back_of(emitter, bounds.operator) orelse return false;
    if (!simple_range(emitter, .{ .from = bounds.from, .to = before })) return false;

    const after = emit.ahead_of(emitter, bounds.operator) orelse return false;
    return simple_range(emitter, .{ .from = after, .to = bounds.stop });
}

fn short_cast(emitter: *const Emitter, bounds: struct { from: u32, stop: u32, word: u32 }) bool {
    assert(bounds.from < bounds.word);
    assert(bounds.word <= bounds.stop);

    const before = emit.back_of(emitter, bounds.word) orelse return false;
    if (!simple_range(emitter, .{ .from = bounds.from, .to = before })) return false;

    const after = emit.ahead_of(emitter, bounds.word) orelse return false;
    return simple_type(emitter, .{ .from = after, .to = bounds.stop });
}

fn short_plain(emitter: *const Emitter, bounds: struct { from: u32, stop: u32 }) bool {
    assert(bounds.from <= bounds.stop);
    assert(bounds.stop < emitter.count);

    const token = emitter.tokens[bounds.from];
    const slashed = std.mem.startsWith(u8, token.text(emitter.source), "/");
    const regex = bounds.from == bounds.stop and token.kind == .string and slashed;
    if (regex) return true;

    if (called_open(emitter, .{ .from = bounds.from, .stop = bounds.stop })) |open| {
        const held = emit.ahead_of(emitter, open) orelse return true;
        if (held >= bounds.stop) return true;
        if (argument_end(
            emitter,
            .{ .close = bounds.stop, .from = held },
        ) != bounds.stop) return false;
    }

    return simple_range(emitter, .{ .from = bounds.from, .to = bounds.stop });
}

fn argument_last(emitter: *const Emitter, bounds: core.Bounds) ?u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    var held = bounds.to;

    for (0..comment_trail_max) |_| {
        held = emit.back_of(emitter, held) orelse return null;

        if (held < bounds.from) return null;
        if (emitter.tokens[held].kind != .comment) return held;
    }

    return null;
}

fn called_open(emitter: *const Emitter, bounds: struct { from: u32, stop: u32 }) ?u32 {
    assert(bounds.from <= bounds.stop);
    assert(bounds.stop < emitter.count);

    if (!emitter.tokens[bounds.stop].is_punctuation(.paren_close)) return null;

    const open = emitter.brackets.open_of(bounds.stop) orelse return null;
    if (open <= bounds.from) return null;

    const before = emit.back_of(emitter, open) orelse return null;
    if (before < bounds.from) return null;
    if (walk.eql(emitter.tokens[bounds.from].text(emitter.source), "new")) return null;

    const importing = before == bounds.from and
        walk.eql(emitter.tokens[before].text(emitter.source), "import");

    if (importing) return null;
    if (walk.ends_operand(emitter.tokens[before].kind)) return open;
    if (word_listed(&called_words, emitter.tokens[before].text(emitter.source))) return open;
    return null;
}

fn simple_range(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);

    if (bounds.from > bounds.to) return false;

    var scan = bounds.from;

    while (scan <= bounds.to) : (scan += 1) {
        if (emitter.tokens[scan].kind == .comment) return false;
    }

    var queue: Queue = .{ .pieces = undefined, .queued = 0 };
    if (!simple_queued(&queue, .{ .from = bounds.from, .to = bounds.to, .depth = 0 })) return false;
    return simple_walked(emitter, &queue);
}

fn simple_queued(queue: *Queue, piece: Piece) bool {
    assert(queue.queued <= simple_work_max);
    assert(piece.depth < 3);

    if (queue.queued == simple_work_max) return false;
    if (piece.from > piece.to) return false;

    queue.pieces[queue.queued] = piece;
    queue.queued += 1;

    return true;
}

fn simple_walked(emitter: *const Emitter, queue: *Queue) bool {
    assert(queue.queued > 0);
    assert(queue.queued <= simple_work_max);

    for (0..simple_step_max) |_| {
        if (queue.queued == 0) return true;

        queue.queued -= 1;

        const piece = queue.pieces[queue.queued];
        if (piece.depth >= 2) return false;
        if (!simple_piece(emitter, queue, piece)) return false;
    }

    return false;
}

fn simple_piece(emitter: *const Emitter, queue: *Queue, piece: Piece) bool {
    assert(piece.from <= piece.to);
    assert(piece.to < emitter.count);

    var start = piece.from;
    var stop = piece.to;

    while (start < stop) : (start += 1) {
        if (simple_noted(emitter, start)) continue;
        if (!word_listed(&piece_prefixes, emitter.tokens[start].text(emitter.source))) break;
    }

    while (stop > start) : (stop -= 1) {
        if (simple_noted(emitter, stop)) continue;
        if (!word_listed(&piece_suffixes, emitter.tokens[stop].text(emitter.source))) break;
    }

    if (simple_noted(emitter, start)) return split.unsourced(emitter);

    if (walk.eql(emitter.tokens[start].text(emitter.source), "new")) start += 1;

    const position = simple_primary(
        emitter,
        queue,
        .{ .depth = piece.depth, .start = start, .stop = stop },
    ) orelse return false;
    return simple_postfix(
        emitter,
        queue,
        .{ .depth = piece.depth, .from = position, .stop = stop },
    );
}

fn simple_noted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!split.unsourced(emitter)) return false;
    return emitter.tokens[position].kind == .comment;
}

fn simple_primary(
    emitter: *const Emitter,
    queue: *Queue,
    bounds: struct { depth: u32, start: u32, stop: u32 },
) ?u32 {
    assert(bounds.start < emitter.count);
    assert(bounds.depth < 2);
    assert(bounds.stop <= emitter.count);

    const token = emitter.tokens[bounds.start];
    const span_at: SimpleSpan = .{ .start = bounds.start, .stop = bounds.stop };

    switch (token.kind) {
        .identifier, .number => {
            assert(bounds.start + 1 <= emitter.count);

            return bounds.start + 1;
        },
        .string => {
            if (bounds.depth > 0) {
                if (simple_holed(emitter, bounds.start)) return null;
            }

            return simple_string(emitter, .{ .start = bounds.start, .stop = bounds.stop });
        },
        .keyword => return simple_worded(emitter, bounds.start),
        .block_start => {
            const close = simple_close(emitter, span_at) orelse return null;
            const nested: SimpleNested =
                .{ .close = close, .depth = bounds.depth + 1, .open = bounds.start };
            if (!simple_members(emitter, queue, nested)) return null;
            assert(close + 1 <= emitter.count);

            return close + 1;
        },
        .punctuation => |punctuation| switch (punctuation) {
            .bracket_open => {
                const close = simple_close(emitter, span_at) orelse return null;
                const nested: SimpleNested =
                    .{ .close = close, .depth = bounds.depth + 1, .open = bounds.start };
                _ = simple_items(emitter, queue, nested) orelse return null;
                assert(close + 1 <= emitter.count);

                return close + 1;
            },
            .paren_open => {
                const close = simple_close(emitter, span_at) orelse return null;
                if (close == bounds.start + 1) return null;

                const inner: Piece =
                    .{ .from = bounds.start + 1, .to = close - 1, .depth = bounds.depth };
                if (!simple_queued(queue, inner)) return null;
                assert(close + 1 <= emitter.count);

                return close + 1;
            },
            else => return null,
        },
        .block_end, .comment, .newline => return null,
    }
}

fn simple_worded(emitter: *const Emitter, start: u32) ?u32 {
    assert(start < emitter.count);
    assert(emitter.tokens[start].kind == .keyword);

    const text = emitter.tokens[start].text(emitter.source);
    if (!word_listed(&primary_keywords, text)) return null;
    if (!walk.eql(text, "import")) return start + 1;

    const after = emit.ahead_of(emitter, start) orelse return null;

    assert(after > start);

    return if (emitter.tokens[after].is_punctuation(.paren_open)) start + 1 else null;
}

fn simple_holed(emitter: *const Emitter, start: u32) bool {
    assert(start < emitter.count);
    assert(emitter.tokens[start].kind == .string);

    if (!emitter.policy.chain_simples) return false;
    if (!walk.eql(emitter.tokens[start].text(emitter.source), "`")) return false;

    const end = tmpl.template_body(emitter, start) orelse return false;

    for (emitter.tokens[start..end]) |token| {
        if (token.kind != .string) return true;
    }

    return false;
}

fn simple_tagged(emitter: *const Emitter, bounds: SimpleSpan) ?u32 {
    assert(bounds.start < emitter.count);
    assert(bounds.stop < emitter.count);

    if (!walk.eql(emitter.tokens[bounds.start].text(emitter.source), "`")) return null;

    const end = tmpl.template_body(emitter, bounds.start) orelse return null;
    if (end > bounds.stop) return null;

    const from = emitter.tokens[bounds.start].offset;
    const text = emitter.source[from..emitter.tokens[end].end()];
    if (std.mem.findScalar(u8, text, '\n') != null) return null;
    return end;
}

fn simple_close(emitter: *const Emitter, bounds: SimpleSpan) ?u32 {
    assert(bounds.start < emitter.count);
    assert(bounds.stop < emitter.count);

    const close = join.closing_of(emitter, bounds.start) orelse return null;
    if (close > bounds.stop) return null;
    return close;
}

fn simple_string(emitter: *const Emitter, bounds: struct { start: u32, stop: u32 }) ?u32 {
    assert(bounds.start < emitter.count);
    assert(emitter.tokens[bounds.start].kind == .string);
    assert(bounds.stop <= emitter.count);

    if (walk.eql(emitter.tokens[bounds.start].text(emitter.source), "`")) {
        return simple_template(emitter, .{ .start = bounds.start, .stop = bounds.stop });
    }

    if (regex_wide(emitter, bounds.start)) return null;
    assert(bounds.start + 1 <= emitter.count);

    return bounds.start + 1;
}

fn simple_template(emitter: *const Emitter, bounds: struct { start: u32, stop: u32 }) ?u32 {
    assert(bounds.start < emitter.count);
    assert(emitter.tokens[bounds.start].kind == .string);

    const end = tmpl.template_body(emitter, bounds.start) orelse return null;
    if (end > bounds.stop) return null;

    var scan = bounds.start + 1;

    while (scan < end) : (scan += 1) {
        const held = emitter.tokens[scan];
        const worded = held.kind == .string or held.kind == .block_end or held.kind == .identifier;

        const plain = worded or emit.is_dot(emitter, scan) or
            walk.eql(held.text(emitter.source), "this");

        if (!plain) return null;
    }

    assert(end + 1 <= emitter.count);

    return end + 1;
}

pub fn unary_at(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!word_listed(&unary_marks, emitter.tokens[position].text(emitter.source))) return false;

    const held = emit.back_of(emitter, position) orelse return true;

    assert(held < position);

    if (!walk.ends_operand(emitter.tokens[held].kind)) return true;
    return edge.statement_ended(emitter, held);
}

fn regex_wide(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.source.len <= std.math.maxInt(u32));

    const token = emitter.tokens[position];
    if (token.kind != .string) return false;

    const text = token.text(emitter.source);
    if (!std.mem.startsWith(u8, text, "/")) return false;

    const end = std.mem.findScalarLast(u8, text, '/') orelse return false;
    const end_offset = token.offset + @as(u32, @intCast(end));
    const bounds: walk.Bounds = .{ .from = token.offset + 1, .to = end_offset };

    return walk.columns(emitter.source, bounds) > regex_pattern_max;
}

fn simple_postfix(
    emitter: *const Emitter,
    queue: *Queue,
    bounds: struct { depth: u32, from: u32, stop: u32 },
) bool {
    assert(bounds.stop < emitter.count);
    assert(bounds.depth < 2);
    assert(bounds.from < emitter.count);

    var position = bounds.from;

    for (0..simple_step_max) |_| {
        if (position > bounds.stop) break;

        const text = emitter.tokens[position].text(emitter.source);

        if (emit.is_dot(emitter, position)) {
            const bracketed = position < bounds.stop and
                (emitter.tokens[position + 1].is_punctuation(.bracket_open) or
                    emitter.tokens[position + 1].is_punctuation(.paren_open));

            position += if (bracketed) 1 else 2;

            continue;
        }

        if (walk.eql(text, "!")) {
            position += 1;

            continue;
        }

        if (walk.eql(text, "<")) {
            const close = join.angle_close(emitter, position) orelse return false;

            assert(close > position);

            position = close + 1;

            continue;
        }

        if (simple_tagged(emitter, .{ .start = position, .stop = bounds.stop })) |end| {
            if (bounds.depth > 0) {
                if (simple_holed(emitter, position)) return false;
            }

            position = end + 1;

            continue;
        }

        const close = simple_close(emitter, .{ .start = position, .stop = bounds.stop }) orelse
            return false;
        if (!simple_suffix(
            emitter,
            queue,
            .{ .close = close, .depth = bounds.depth, .position = position },
        )) return false;

        position = close + 1;
    }

    return position == bounds.stop + 1;
}

fn simple_suffix(
    emitter: *const Emitter,
    queue: *Queue,
    bounds: struct { close: u32, depth: u32, position: u32 },
) bool {
    assert(bounds.position < bounds.close);
    assert(bounds.close < emitter.count);
    assert(bounds.depth < std.math.maxInt(u32));

    const kind = emitter.tokens[bounds.position].kind;

    if (kind.eql(.{ .punctuation = .bracket_open })) {
        if (bounds.close == bounds.position + 1) return false;
        return simple_queued(
            queue,
            .{ .from = bounds.position + 1, .to = bounds.close - 1, .depth = bounds.depth },
        );
    }

    if (!kind.eql(.{ .punctuation = .paren_open })) return false;

    const items = simple_items(
        emitter,
        queue,
        .{ .close = bounds.close, .depth = bounds.depth + 1, .open = bounds.position },
    ) orelse return false;
    return items + bounds.depth <= 2;
}

fn simple_items(emitter: *const Emitter, queue: *Queue, bounds: SimpleNested) ?u32 {
    assert(bounds.open < bounds.close);
    assert(bounds.close < emitter.count);
    assert(bounds.depth < std.math.maxInt(u32));

    var items: u32 = 0;
    var nesting: u32 = 0;
    var start = bounds.open + 1;
    var scan = bounds.open + 1;

    while (scan <= bounds.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const inside = scan < bounds.close;
        const opens = inside and walk.is_open(kind);
        const closes = inside and walk.is_close(kind);
        const separates = !inside or (nesting == 0 and kind.eql(.{ .punctuation = .comma }));

        if (opens) {
            nesting += 1;
        } else if (closes) {
            nesting -|= 1;
        } else if (separates) {
            if (scan > start) {
                const spread = walk.eql(emitter.tokens[start].text(emitter.source), "...");
                if (spread) return null;

                if (!simple_queued(
                    queue,
                    .{ .from = start, .to = scan - 1, .depth = bounds.depth },
                )) {
                    return null;
                }

                items += 1;
            }

            start = scan + 1;
        } else {}
    }

    assert(items <= bounds.close - bounds.open);

    return items;
}

fn simple_members(emitter: *const Emitter, queue: *Queue, bounds: SimpleNested) bool {
    assert(bounds.open < bounds.close);
    assert(bounds.close < emitter.count);
    assert(bounds.depth < std.math.maxInt(u32));

    var nesting: u32 = 0;
    var start = bounds.open + 1;
    var scan = bounds.open + 1;

    while (scan <= bounds.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const inside = scan < bounds.close;
        const opens = inside and walk.is_open(kind);
        const closes = inside and walk.is_close(kind);
        const separates = !inside or (nesting == 0 and kind.eql(.{ .punctuation = .comma }));

        if (opens) {
            nesting += 1;
        } else if (closes) {
            nesting -|= 1;
        } else if (separates) {
            if (scan > start) {
                if (!simple_member(
                    emitter,
                    queue,
                    .{ .depth = bounds.depth, .scan = scan, .start = start },
                )) return false;
            }

            start = scan + 1;
        } else {}
    }

    return true;
}

fn simple_member(
    emitter: *const Emitter,
    queue: *Queue,
    bounds: struct { depth: u32, scan: u32, start: u32 },
) bool {
    assert(bounds.start < bounds.scan);
    assert(bounds.scan < emitter.count);
    assert(bounds.depth < std.math.maxInt(u32));

    var start = bounds.start;

    while (start < bounds.scan) : (start += 1) {
        if (!simple_noted(emitter, start)) break;
    }

    if (start == bounds.scan) return true;

    const key = emitter.tokens[start].kind;
    const keyed = key == .identifier or key == .keyword or key == .number or key == .string;
    if (!keyed) return false;

    var colon = start + 1;

    while (colon < bounds.scan) : (colon += 1) {
        if (!simple_noted(emitter, colon)) break;
    }

    if (colon == bounds.scan) return true;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;
    if (colon + 1 > bounds.scan - 1) return false;
    return simple_queued(
        queue,
        .{ .from = colon + 1, .to = bounds.scan - 1, .depth = bounds.depth },
    );
}

fn simple_type(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);

    var stop = bounds.to;
    var arrays: u32 = 0;

    while (arrays < 2) : (arrays += 1) {
        if (stop <= bounds.from) break;
        if (!emitter.tokens[stop].is_punctuation(.bracket_close)) break;

        const before = emit.back_of(emitter, stop);
        if (!held_same(.{ .left = emitter.brackets.open_of(stop), .right = before })) break;

        const outer = if (before) |held| emit.back_of(emitter, held) else null;

        stop = outer orelse bounds.from;
    }

    var start = bounds.from;

    if (arrays > 0) {
        if (walk.eql(emitter.tokens[stop].text(emitter.source), ">")) {
            if (simple_type_angle(emitter, .{ .from = bounds.from, .stop = stop })) |open| {
                start = open + 1;
                stop = emit.back_of(emitter, stop) orelse start;
            }
        }
    }

    if (start == stop) {
        const head = emitter.tokens[start];
        if (word_listed(&simple_types, head.text(emitter.source))) return true;
        if (head.kind == .number) return true;
        if (head.kind == .string) return true;
    }

    var scan = start;

    while (scan <= stop) : (scan += 1) {
        if (!simple_typed(emitter, .{ .scan = scan, .start = start })) return false;
    }

    return true;
}

fn simple_type_angle(emitter: *const Emitter, bounds: struct { from: u32, stop: u32 }) ?u32 {
    assert(bounds.from <= bounds.stop);
    assert(bounds.stop < emitter.count);

    var scan = bounds.from;

    while (scan < bounds.stop) : (scan += 1) {
        if (walk.eql(emitter.tokens[scan].text(emitter.source), "<")) break;
    }

    if (scan >= bounds.stop) return null;
    if (join.angle_close(emitter, scan) != bounds.stop) return null;
    if (argument_end(
        emitter,
        .{ .close = bounds.stop, .from = scan + 1 },
    ) != bounds.stop) return null;

    assert(walk.eql(emitter.tokens[scan].text(emitter.source), "<"));

    return scan;
}

fn simple_typed(emitter: *const Emitter, bounds: struct { scan: u32, start: u32 }) bool {
    assert(bounds.start <= bounds.scan);
    assert(bounds.scan < emitter.count);

    const kind = emitter.tokens[bounds.scan].kind;
    if (kind == .identifier) return true;
    if (kind == .newline) return true;
    if (emit.is_dot(emitter, bounds.scan)) return true;
    if (bounds.scan <= bounds.start) return false;
    return emit.is_dot(emitter, bounds.scan - 1);
}

fn held_same(pair: struct { left: ?u32, right: ?u32 }) bool {
    if (pair.left) |held| assert(held < std.math.maxInt(u32));
    if (pair.right) |held| assert(held < std.math.maxInt(u32));

    if (pair.left) |held| return pair.right == held;
    return pair.right == null;
}

fn body_ended(emitter: *const Emitter, end: u32) bool {
    assert(end <= emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, end) orelse return false;
    return emitter.tokens[held].kind == .block_end;
}

fn blocked_first(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);

        if (depth == 0) {
            if (walk.eql(text, "function")) return true;
        }

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (walk.eql(text, "=>")) return arrow_braced(
                emitter,
                .{ .arrow = scan, .to = bounds.to },
            );
        } else {}
    }

    return false;
}

fn arrow_braced(emitter: *const Emitter, bounds: struct { arrow: u32, to: u32 }) bool {
    assert(bounds.arrow < bounds.to);
    assert(bounds.to <= emitter.count);

    if (emit.back_of(emitter, bounds.arrow)) |before| {
        if (emitter.tokens[before].kind == .comment) return false;
    }

    const next = emit.ahead_of(emitter, bounds.arrow) orelse return false;
    if (next >= bounds.to) return false;

    const held = blocks_passed(emitter, .{ .from = next, .to = bounds.to }) orelse return false;
    return emitter.tokens[held].kind == .block_start;
}

fn bodied_tail(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        if (emitter.tokens[scan].kind == .block_start) return true;
    }

    return false;
}

pub fn arrow_body_joined(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!walk.eql(emitter.tokens[step.prior].text(emitter.source), "=>")) return false;

    const close = arrow_body_close(emitter, step.position) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return true;
    const kind = emitter.tokens[after].kind;
    if (branch_opens(emitter, after)) return true;
    if (walk.is_close(kind)) return true;
    if (kind.eql(.{ .punctuation = .comma })) return true;
    return kind.eql(.{ .punctuation = .semicolon });
}

fn arrow_body_close(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.policy.chain_simples);

    const kind = emitter.tokens[position].kind;
    if (kind.eql(.{ .punctuation = .bracket_open })) return join.closing_of(emitter, position);
    if (!kind.eql(.{ .punctuation = .paren_open })) return null;
    if (list.arrow_sequenced(emitter, position)) return join.closing_of(emitter, position);

    const inner = emit.ahead_of(emitter, position) orelse return null;
    if (emitter.tokens[inner].kind != .block_start) return null;

    const close = join.closing_of(emitter, position) orelse return null;
    const end = join.closing_of(emitter, inner) orelse return null;
    const after = emit.ahead_of(emitter, end) orelse return null;
    if (after != close) return null;
    return close;
}

pub fn curried_joined(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[step.position].is_punctuation(.paren_open)) return false;
    if (!emitter.tokens[step.prior].is_punctuation(.paren_close)) return false;

    const open = emitter.brackets.open_of(step.prior) orelse return false;
    return !split.headed(emitter, open);
}

pub fn type_reached(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position <= emitter.count);
    assert(emitter.type_ended <= core.type_end_max);

    while (emitter.type_ended > 0) {
        if (emitter.type_ends[emitter.type_ended - 1] >= position) break;

        emitter.type_ended -= 1;

        try emitter.document.push(.reached);
    }
}

pub fn class_newed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[close].kind != .block_end) return false;

    var scan = emitter.brackets.open_of(close) orelse return false;

    for (0..callee_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];

        assert(held < scan);

        if (walk.eql(token.text(emitter.source), "class")) {
            const word = emit.back_of(emitter, held) orelse return false;
            return walk.eql(emitter.tokens[word].text(emitter.source), "new");
        }

        if (walk.is_close(token.kind)) {
            scan = emitter.brackets.open_of(held) orelse return false;
        } else {
            scan = held;
        }
    }

    return false;
}

pub fn import_typed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.roles.len == emitter.count);

    if (emit.roled(emitter, position, brace.role_type)) return true;
    if (emitter.typed) return true;
    if (tern.typed_frame(emitter)) return true;

    const held = emit.back_of(emitter, position) orelse return false;
    const word = emitter.tokens[held].text(emitter.source);
    if (walk.eql(word, ":")) return emit.roled(emitter, held, brace.role_type);
    return word_listed(&import_type_marks, word);
}

pub fn flat_paren(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (list.setter_parameters(emitter, open)) return true;

    const word = emit.word_before(emitter, open) orelse return false;

    if (walk.eql(emitter.tokens[word].text(emitter.source), "import")) {
        return import_typed(emitter, word);
    }

    return required_alias(emitter, open) or list.required_string(emitter, open);
}

pub fn arguments_alike(
    emitter: *const Emitter,
    bounds: struct { before: u32, close: u32, tail: u32 },
) bool {
    assert(bounds.before < bounds.tail);
    assert(bounds.tail < bounds.close);

    const before_cast = argument_cast(emitter, .{ .from = bounds.before, .to = bounds.tail });
    const tail_cast = argument_cast(emitter, .{ .from = bounds.tail, .to = bounds.close });
    const uncast = before_cast == null and tail_cast == null;

    if (uncast) {
        return emitter.tokens[bounds.before].kind.eql(emitter.tokens[bounds.tail].kind);
    }

    const held_before = before_cast orelse return false;
    const held_tail = tail_cast orelse return false;

    return walk.eql(held_before, held_tail);
}

pub fn argument_cast(emitter: *const Emitter, bounds: core.Bounds) ?[]const u8 {
    assert(bounds.from < bounds.to);
    assert(bounds.to <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        const token = emitter.tokens[scan];
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            const text = token.text(emitter.source);
            if (word_listed(&cast_words, text)) return text;
            if (argument_cast_stops(emitter, scan)) return null;
        } else {}
    }

    return null;
}

fn argument_cast_stops(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    const text = emitter.tokens[scan].text(emitter.source);
    if (word_listed(&cast_stops, text)) return true;
    if (walk.eql(text, "?")) return !tern.optional(emitter, scan);
    return false;
}

fn word_listed(words: []const []const u8, word: []const u8) bool {
    assert(words.len > 0);
    assert(word.len <= std.math.maxInt(u32));

    for (words) |listed| {
        if (walk.eql(listed, word)) return true;
    }

    return false;
}

pub fn argument_start(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) u32 {
    assert(bounds.open < bounds.position);
    assert(bounds.position <= emitter.count);

    var cacheable = true;
    var depth: u32 = 0;
    var scan = bounds.open + 1;
    var start = bounds.open + 1;

    if (core.member_scan_find(&emitter.memos.argument_starts, .{
        .open = bounds.open,
        .position = bounds.position,
    })) |hit| {
        depth = hit.depth;
        scan = hit.position;
        start = hit.start;
    }

    while (scan < bounds.position) {
        if (spanned_body(emitter, scan)) |end| {
            if (end < bounds.position) {
                assert(end >= scan);

                scan = end + 1;

                continue;
            }

            cacheable = false;
        }

        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .comma })) {
                if (emitter.brackets.angles_at(scan) == 0) start = scan + 1;
            }
        } else {}

        scan += 1;
    }

    if (cacheable) {
        core.member_scan_store(&emitter.memos.argument_starts, &.{
            .depth = depth,
            .open = bounds.open,
            .position = bounds.position,
            .start = start,
            .valid = true,
        });
    }

    assert(start <= bounds.position);

    const ahead = emit.ahead_of(emitter, start -| 1) orelse start;
    return list.comment_skipped(emitter, ahead);
}

pub fn assign_angle_head(
    emitter: *const Emitter,
    bounds: struct { from: u32, level: u32, open: u32 },
) ?u32 {
    assert(bounds.open < emitter.count);
    assert(emitter.tokens[bounds.open].is_punctuation(.paren_open));
    assert(bounds.level < std.math.maxInt(u32));

    var scan = emit.back_of(emitter, bounds.open) orelse return null;

    for (0..callee_scan_max) |_| {
        if (emitter.tokens[scan].is_punctuation(.assign)) break;

        const named = emitter.tokens[scan].kind == .identifier or emit.is_dot(emitter, scan);
        if (!named) return null;

        scan = emit.back_of(emitter, scan) orelse return null;
    }

    if (!emitter.tokens[scan].is_punctuation(.assign)) return null;

    const shut = emit.back_of(emitter, scan) orelse return null;
    if (!walk.eql(emitter.tokens[shut].text(emitter.source), ">")) return null;

    const angle = list.signature_angle_open(emitter, shut) orelse return null;
    if (angle < bounds.from) return null;

    const width = bounds.level * emitter.options.indent_width + span.printed_columns(
        emitter,
        .{ .from = bounds.from, .to = bounds.open },
    );
    if (width <= emitter.options.line_width) return null;
    return shut;
}

pub fn object_parted(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, open) orelse return false;
    return body.parts_at(emitter, .{ .position = held, .previous = open });
}

fn callee_dotted(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = emit.back_of(emitter, open) orelse return null;

    if (wide.angle_count(emitter, scan, '>') != null) {
        const head = callee_dotted_angles(emitter, scan) orelse return null;

        scan = emit.back_of(emitter, head) orelse return null;
    }

    for (0..callee_scan_max) |_| {
        const token = emitter.tokens[scan];

        const worded = token.kind == .identifier or
            walk.eql(token.text(emitter.source), "this");

        if (!worded) return null;

        const before = emit.back_of(emitter, scan) orelse return scan;
        const text = emitter.tokens[before].text(emitter.source);
        if (walk.eql(text, "?.")) return null;
        if (walk.eql(text, "new")) return null;
        if (!walk.eql(text, ".")) return scan;

        scan = emit.back_of(emitter, before) orelse return null;
    }

    return null;
}

fn callee_dotted_angles(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var angles = wide.angle_count(emitter, close, '>') orelse return null;
    var scan = close;

    for (0..callee_scan_max) |_| {
        scan = emit.back_of(emitter, scan) orelse return null;

        if (wide.angle_count(emitter, scan, '>')) |found| {
            angles += found;
        } else if (wide.angle_count(emitter, scan, '<')) |found| {
            angles -|= found;

            if (angles == 0) break;
        } else {}
    }

    if (angles > 0) return null;
    return scan;
}

pub fn bodied_arrow(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.end <= emitter.count);

    if (template_bodied(emitter, .{ .end = bounds.end, .head = bounds.head })) return true;

    const token = emitter.tokens[bounds.head];
    const braced = token.kind == .block_start or token.is_punctuation(.bracket_open);

    if (braced) {
        const close = join.closing_of(emitter, bounds.head) orelse return true;
        const held = line.coding(emitter, close) orelse return true;

        return held >= bounds.end;
    }

    if (jsx.member_headed(emitter, bounds.head)) return false;
    if (walk.eql(token.text(emitter.source), "<")) return !cast_bodied(emitter, bounds.head);
    if (token.is_punctuation(.paren_open)) return bodied_arrow_paren(
        emitter,
        .{ .end = bounds.end, .head = bounds.head },
    );
    if (arrow_functioned(emitter, bounds.head)) return false;
    if (async_headed(emitter, bounds.head)) return true;
    return functioned(emitter, .{ .from = bounds.head, .to = emitter.count });
}

fn bodied_arrow_paren(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(emitter.tokens[bounds.head].is_punctuation(.paren_open));

    const close = join.closing_of(emitter, bounds.head) orelse return true;
    if (arrowed_ahead(emitter, close)) return true;
    if (spread_arrowed(emitter, close)) return true;

    if (emit.ahead_of(emitter, close)) |held| {
        if (held < bounds.end) return false;
    }

    const held = emit.ahead_of(emitter, bounds.head) orelse return false;
    const kind = emitter.tokens[held].kind;
    const braced = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
    if (!braced) return false;

    const found = join.closing_of(emitter, held) orelse return false;
    return emit.ahead_of(emitter, found) == close;
}

pub fn cast_bodied(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.roles.len == emitter.count);

    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return false;
    if (emitter.roles[open] & (brace.role_jsx | brace.role_jsx_tag) != 0) return false;

    const close = join.angle_close(emitter, open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;
    if (emit.roled(emitter, after, brace.role_type)) return false;
    if (!emitter.tokens[after].is_punctuation(.paren_open)) return true;

    const shut = join.closing_of(emitter, after) orelse return true;
    return !arrowed_ahead(emitter, shut);
}

fn async_headed(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!walk.eql(emitter.tokens[head].text(emitter.source), "async")) return false;

    const held = emit.ahead_of(emitter, head) orelse return false;
    const token = emitter.tokens[held];
    if (token.kind == .identifier) return arrowed_ahead(emitter, held);

    if (token.is_punctuation(.paren_open)) {
        const close = join.closing_of(emitter, held) orelse return false;
        if (arrowed_ahead(emitter, close)) return true;
        return own.arrow_typed_ahead(emitter, close) != null;
    }

    const text = token.text(emitter.source);
    if (walk.eql(text, "function")) return true;
    return walk.eql(text, "<");
}

fn template_bodied(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.end <= emitter.count);

    var tick = bounds.head;

    while (tick < bounds.end) : (tick += 1) {
        const worded = emitter.tokens[tick].kind == .identifier or emit.is_dot(emitter, tick);
        if (!worded) break;
    }

    const tight = tick == bounds.head or
        emitter.tokens[tick].offset == emitter.tokens[tick - 1].end();
    if (!tight) return false;
    if (!std.mem.startsWith(u8, emitter.tokens[tick].text(emitter.source), "`")) return false;

    const arrow = emit.back_of(emitter, bounds.head) orelse return false;
    if (body.parts_at(emitter, .{ .position = bounds.head, .previous = arrow })) return false;

    const close = tmpl.template_whole(emitter, tick) orelse return false;

    assert(close >= tick);

    if (emit.ahead_of(emitter, close)) |held| {
        if (held < bounds.end) return false;
    }

    return tmpl.template_lined(emitter, .{ .end = close, .open = tick });
}

fn arrow_functioned(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[head].text(emitter.source);
    if (walk.eql(text, "function")) return true;
    if (!walk.eql(text, "async")) return false;

    const held = emit.ahead_of(emitter, head) orelse return false;
    return walk.eql(emitter.tokens[held].text(emitter.source), "function");
}

fn arrowed_ahead(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, close) orelse return false;
    return walk.eql(emitter.tokens[held].text(emitter.source), "=>");
}

pub fn called_arguments(emitter: *const Emitter, bounds: core.Bounds) ?struct { u32, u32 } {
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    var head = bounds.from;

    if (emitter.tokens[head].kind == .comment) {
        head = emitter.brackets.code_after(bounds.from) orelse return null;

        assert(head > bounds.from);

        if (head >= bounds.to) return null;
    }

    if (walk.eql(emitter.tokens[head].text(emitter.source), "new")) {
        head = emit.ahead_of(emitter, head) orelse return null;
    }

    const last = emit.word_before(emitter, bounds.to) orelse return null;
    if (!emitter.tokens[last].is_punctuation(.paren_close)) return null;

    const open = emitter.brackets.open_of(last) orelse return null;

    if (head != bounds.from) {
        if (constructor_list(emitter, open)) return null;
    }

    const called = list.calling(emitter, open) or called_bang(emitter, open);

    if (open <= head) return null;
    if (!called) return null;
    if (!called_head(emitter, .{ .from = head, .open = open })) return null;
    if (called_import(emitter, .{ .head = head, .open = open })) return null;
    return .{ open, last };
}

fn called_import(emitter: *const Emitter, bounds: struct { head: u32, open: u32 }) bool {
    assert(bounds.head < bounds.open);
    assert(bounds.open < emitter.count);

    if (!walk.eql(emitter.tokens[bounds.head].text(emitter.source), "import")) return false;
    return emit.ahead_of(emitter, bounds.head) == bounds.open;
}

fn called_bang(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.word_before(emitter, open) orelse return false;
    if (!walk.eql(emitter.tokens[held].text(emitter.source), "!")) return false;

    const name = emit.word_before(emitter, held) orelse return false;
    return wide.named(emitter, name);
}

fn constructor_list(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = open;

    for (0..callee_scan_max) |_| {
        const held = emit.word_before(emitter, scan) orelse return false;
        const token = emitter.tokens[held];
        const text = token.text(emitter.source);
        if (walk.eql(text, "new")) return true;

        if (token.is_punctuation(.paren_close)) {
            const inner = emitter.brackets.open_of(held) orelse return false;
            const word = emit.word_before(emitter, inner) orelse return false;

            return walk.eql(emitter.tokens[word].text(emitter.source), "new");
        }

        if (angle_closing(text)) {
            scan = list.opening(emitter, .{ .depth = @intCast(text.len), .position = held }) orelse
                return false;

            continue;
        }

        const linked = token.kind == .identifier or word_listed(&member_marks, text);
        if (!linked) return false;

        scan = held;
    }

    return false;
}

fn called_head(emitter: *const Emitter, bounds: struct { from: u32, open: u32 }) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.open < emitter.count);

    const head = emitter.tokens[bounds.from];
    const opened = walk.is_open(head.kind) or head.kind == .string;

    if (!opened) {
        if (head.kind != .identifier) {
            if (!word_listed(&callee_heads, head.text(emitter.source))) return false;
        }
    }

    return called_head_scan(
        emitter,
        .{ .from = called_head_start(emitter, bounds.from, opened), .open = bounds.open },
    );
}

fn called_head_start(emitter: *const Emitter, from: u32, opened: bool) u32 {
    assert(from < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (tmpl.template_body(emitter, from)) |end| {
        assert(end + 1 < std.math.maxInt(u32));

        return end + 1;
    }

    if (emitter.tokens[from].kind == .string) {
        assert(from + 1 <= emitter.count);

        return from + 1;
    }

    if (!opened) {
        assert(from + 1 <= emitter.count);

        return from + 1;
    }

    const close = join.closing_of(emitter, from) orelse from;
    assert(close + 1 <= emitter.count);

    return close + 1;
}

fn called_head_scan(emitter: *const Emitter, bounds: struct { from: u32, open: u32 }) bool {
    assert(bounds.open < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(bounds.from < emitter.count);

    var angles: u32 = 0;
    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan < bounds.open) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const text = token.text(emitter.source);

            if (walk.eql(text, "<")) {
                angles += 1;
            } else if (angle_closing(text)) {
                if (angles < text.len) return false;

                angles -= @intCast(text.len);
            } else if (angles == 0) {
                const noted = token.kind == .comment and split.unsourced(emitter);
                const linked = noted or called_linked(token, text);
                if (!linked) return false;
            } else {}
        } else {}

        scan += 1;
    }

    return angles == 0;
}

fn called_linked(token: Token, text: []const u8) bool {
    assert(text.len == token.length);
    if (token.kind == .identifier) assert(text.len > 0);

    if (token.kind == .identifier) return true;
    if (token.kind == .newline) return true;
    if (token.length == 0) return true;
    return word_listed(&callee_links, text);
}

fn angle_closing(text: []const u8) bool {
    if (text.len == 0) return false;

    for (text) |byte| {
        if (byte != '>') return false;
    }

    assert(text[0] == '>');

    return true;
}

pub fn ternary_bodied(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan < bounds.to) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];
        const opens = walk.is_open(token.kind) or bind.spans_open(emitter, scan);

        if (opens) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (walk.eql(token.text(emitter.source), "?")) {
                if (!tern.optional(emitter, scan)) return true;
            }
        } else {}

        scan += 1;
    }

    return false;
}

pub fn tested_parameters(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (!tested_joined(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;
    if (emitter.tokens[after].kind == .block_start) return true;

    const text = emitter.tokens[after].text(emitter.source);
    if (walk.eql(text, "=>")) return true;
    return walk.eql(text, ":");
}

pub fn composed_arguments(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.compose_parts) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;

    if (!list.calling(emitter, open)) return false;
    if (hooked_arguments(emitter, .{ .close = close, .open = open })) return false;

    var composed = false;
    var count: u32 = 0;
    var functions: u32 = 0;
    var start = argument_head(emitter, .{ .close = close, .scan = open });

    while (start) |from| {
        const to = argument_end(emitter, .{ .close = close, .from = from });

        count += 1;

        if (count > argument_count_max) return false;

        if (functioned(emitter, .{ .from = from, .to = to })) {
            functions += 1;
        } else if (called_arguments(emitter, .{ .from = from, .to = to })) |pair| {
            composed = composed or composes(emitter, .{ .close = pair[1], .open = pair[0] });
        } else {}

        start = argument_head(emitter, .{ .close = close, .scan = to });
    }

    return count > 1 and (functions > 1 or composed);
}

pub fn curried_arguments(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (!list.calling(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const next = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[next].is_punctuation(.paren_open)) return false;

    const end = join.closing_of(emitter, next) orelse return false;

    if (wide.element_count(emitter, .{ .close = close, .open = open }) < 2) return false;
    if (hug.argument(emitter, .{ .close = close, .open = open }) != null) return false;
    return chain_hardened(emitter, .{ .from = next, .to = end });
}

fn curried_wide(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (!list.calling(emitter, open)) return false;
    if (callee_dotted(emitter, open) == null) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const next = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[next].is_punctuation(.paren_open)) return false;

    const end = join.closing_of(emitter, next) orelse return false;
    if (emit.ahead_of(emitter, next) == end) return false;

    if (wide.element_count(
        emitter,
        .{ .close = close, .open = open },
    ) <= wide.element_count(emitter, .{ .close = end, .open = next })) {
        return false;
    }

    if (grouped_last(emitter, .{ .close = close, .open = open })) return false;
    if (hugged_first(
        emitter,
        .{ .close = close, .open = open, .position = open + 1 },
    )) return false;

    const held = emit.ahead_of(emitter, end) orelse return true;
    if (emit.is_dot(emitter, held)) return false;
    if (emitter.tokens[held].opens_a_group()) return false;
    return !walk.eql(emitter.tokens[held].text(emitter.source), "!");
}

fn grouped_last(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const range = grouped_last_range(emitter, pair) orelse return false;
    const from = range[0];
    const to = range[1];
    const kind = emitter.tokens[from].kind;
    const braced = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
    if (braced) {
        return !held_same(.{
            .left = join.closing_of(emitter, from),
            .right = emit.ahead_of(emitter, from),
        });
    }
    if (!functioned(emitter, .{ .from = from, .to = to })) return false;
    if (arrow_functioned(emitter, from)) return true;

    const arrow = grouped_last_arrow(emitter, .{ .from = from, .to = to });
    const head = emit.ahead_of(emitter, arrow) orelse return false;
    if (head >= to) return false;
    if (bodied_arrow(emitter, .{ .end = to, .head = head })) return true;
    if (called_arguments(emitter, .{ .from = head, .to = to }) != null) return true;
    return ternary_bodied(emitter, .{ .from = head, .to = to });
}

fn grouped_last_range(emitter: *const Emitter, pair: core.Pair) ?struct { u32, u32 } {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var last: ?struct { u32, u32 } = null;
    var start = emit.ahead_of(emitter, pair.open);

    for (0..argument_count_max) |_| {
        const from = start orelse break;
        if (from >= pair.close) break;

        const to = argument_end(emitter, .{ .close = pair.close, .from = from });

        last = .{ from, to };
        start = emit.ahead_of(emitter, to);
    }

    return last;
}

fn grouped_last_arrow(emitter: *const Emitter, bounds: core.Bounds) u32 {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (walk.eql(token.text(emitter.source), "=>")) break;
        } else {}
    }

    assert(scan <= bounds.to);

    return scan;
}

pub fn chain_hardened(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.count);

    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        if (kind == .comment) {
            if (comment_hardened(emitter, scan)) return true;
        }

        if (emit.roled(emitter, scan, brace.role_jsx_wide)) return true;

        if (kind == .block_start) {
            if (brace_hardened(emitter, scan)) return true;
        }

        if (matrix_hardened(emitter, scan)) return true;
    }

    return false;
}

fn matrix_hardened(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    return span.spread_matrix(emitter, .{ .close = close, .open = open });
}

fn comment_hardened(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind == .comment);

    if (!split.unsourced(emitter)) return true;

    const text = emitter.tokens[position].text(emitter.source);
    if (!std.mem.startsWith(u8, text, "/*")) return true;
    if (std.mem.findScalar(u8, text, '\n') != null) return true;

    const after = emit.ahead_of(emitter, position) orelse return true;
    if (body.parts_at(emitter, .{ .position = after, .previous = position })) return true;
    if (!walk.is_close(emitter.tokens[after].kind)) return false;

    const before = emit.back_of(emitter, position) orelse return false;
    if (walk.is_open(emitter.tokens[before].kind)) return false;
    return body.parts_at(emitter, .{ .position = position, .previous = before });
}

pub fn brace_hardened(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    const held = emit.ahead_of(emitter, open) orelse return false;
    if (emitter.tokens[held].kind == .block_end) return false;
    if (body.bodied_brace(emitter, open)) return true;
    return object_parted(emitter, open);
}

pub fn arrow_typed_wide(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (!list.calling(emitter, pair.open)) return false;
    if (!arrow_typed(emitter, pair)) return false;

    const start, const level = arrow_typed_seat(emitter, pair.open);
    const width = span.printed_columns(emitter, .{ .from = start, .to = pair.close });
    const indent = level * emitter.options.indent_width;
    const overflows = indent + width > emitter.options.line_width;

    if (overflows) {
        if (arrow_body_head(emitter, pair.open)) |head| {
            const nested = (level + 1) * emitter.options.indent_width;
            const columns = span.printed_columns(emitter, .{ .from = head, .to = pair.close });

            return nested + columns > emitter.options.line_width;
        }
    }

    return overflows;
}

pub fn arrow_generics_wide(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const angle = emit.back_of(emitter, open) orelse return false;
    if (!walk.eql(emitter.tokens[angle].text(emitter.source), ">")) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    if (emit.ahead_of(emitter, open) == close) return false;
    if (!spread_arrowed(emitter, close)) return false;

    const before = list.opening(emitter, .{ .depth = 1, .position = angle }) orelse return false;
    const generics = emit.ahead_of(emitter, before) orelse return false;

    if (emitter.tokens[before].kind == .identifier) return false;
    if (emit.roled(emitter, generics, brace.role_type)) return false;

    const start, const level = arrow_typed_seat(emitter, open);
    const width = span.printed_columns(emitter, .{ .from = start, .to = open });

    return level * emitter.options.indent_width + width > emitter.options.line_width;
}

fn arrow_typed_seat(emitter: *const Emitter, open: u32) struct { u32, u32 } {
    assert(open < emitter.count);
    assert(emitter.depth > 0);

    if (emitter.depth >= 2) {
        if (lead.spread_item_seat_in(
            emitter,
            .{ .index = emitter.depth - 2, .position = open },
        )) |seat| return seat;
    }

    var level = emitter.printed;
    var spread_open: ?u32 = null;

    for (emitter.nest[0 .. emitter.depth - 1]) |frame| {
        if (frame.spread == null) continue;
        if (frame.open < emitter.line_first) continue;

        spread_open = frame.open;

        if (frame.hugged > 0) {
            if (lead.hug_whole(emitter, .{ .close = frame.close, .head = frame.hugged })) continue;
        }

        level += 1;
    }

    const held = spread_open orelse return .{ emitter.line_first, emitter.printed };

    assert(held < open);

    return .{ argument_start(emitter, .{ .open = held, .position = open }), level };
}

fn arrow_body_head(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    var held = emitter.wraps_owed;

    while (held > 0) {
        held -= 1;

        const wrapped = emitter.wrapped[held];
        const bodied = wrapped.wrap == .bodied or wrapped.wrap == .hugged;
        if (!bodied) continue;
        if (wrapped.start < emitter.line_first) continue;
        if (wrapped.start >= position) continue;
        if (!walk.eql(emitter.tokens[wrapped.start].text(emitter.source), "=>")) continue;
        return emit.ahead_of(emitter, wrapped.start);
    }

    return null;
}

fn arrow_typed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var scan = arrow_typed_last(emitter, pair);

    while (scan < pair.close) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;

            const arrow = if (depth == 0) arrow_referenced(emitter, scan) else null;

            if (arrow) |found| {
                const held = emit.ahead_of(emitter, found) orelse return false;
                return emitter.tokens[held].kind != .block_start;
            }
        } else {}

        scan += 1;
    }

    return false;
}

fn arrow_typed_last(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var last = pair.open + 1;
    var scan = pair.open + 1;

    while (scan < pair.close) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const comma = kind.eql(.{ .punctuation = .comma });

            if (comma) {
                if (emit.ahead_of(emitter, scan) != pair.close) last = scan + 1;
            }
        } else {}

        scan += 1;
    }

    assert(last <= emitter.count);

    return last;
}

pub fn arrow_referenced(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[close].is_punctuation(.paren_close)) return null;

    const colon = emit.ahead_of(emitter, close) orelse return null;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return null;
    if (tern.ternary(emitter, colon)) return null;

    var name = emit.ahead_of(emitter, colon) orelse return null;
    if (emitter.tokens[name].kind != .identifier) return null;
    if (word_listed(&arrow_type_words, emitter.tokens[name].text(emitter.source))) return null;

    for (0..arrow_type_max) |_| {
        const held = emit.ahead_of(emitter, name) orelse return null;
        const text = emitter.tokens[held].text(emitter.source);

        assert(held > name);

        if (walk.eql(text, "=>")) return held;

        if (walk.eql(text, "<")) {
            const shut = join.angle_close(emitter, held) orelse return null;
            const arrow = emit.ahead_of(emitter, shut) orelse return null;
            if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return null;
            return arrow;
        }

        if (!walk.eql(text, ".")) return null;

        name = emit.ahead_of(emitter, held) orelse return null;
    }

    return null;
}

pub fn imported(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const held = emit.back_of(emitter, open) orelse return false;

    assert(held < open);

    if (!walk.eql(emitter.tokens[held].text(emitter.source), "import")) return false;

    if (emit.back_of(emitter, held)) |before| {
        if (emit.is_dot(emitter, before)) return false;
    }

    if (imported_method(emitter, open)) return false;
    return !import_typed(emitter, held);
}

pub fn required_alias(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const callee = emit.back_of(emitter, open) orelse return false;
    if (!walk.eql(emitter.tokens[callee].text(emitter.source), "require")) return false;

    const equals = emit.back_of(emitter, callee) orelse return false;
    if (!walk.eql(emitter.tokens[equals].text(emitter.source), "=")) return false;

    const name = emit.back_of(emitter, equals) orelse return false;
    var head = emit.back_of(emitter, name) orelse return false;

    if (walk.eql(emitter.tokens[head].text(emitter.source), "type")) {
        head = emit.back_of(emitter, head) orelse return false;
    }

    return walk.eql(emitter.tokens[head].text(emitter.source), "import");
}

fn imported_method(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    const close = emitter.brackets.close_of(open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;
    const token = emitter.tokens[after];

    assert(after > close);

    if (token.kind == .block_start) return true;
    if (!token.is_punctuation(.colon)) return false;
    return !tern.ternary(emitter, after);
}

pub fn reach_marks(emitter: *Emitter, open: u32) error{Overflow}!void {
    assert(open < emitter.count);
    assert(emitter.type_ended <= core.type_end_max);

    const reached = curried_wide(emitter, open) or union_typed_parameters(emitter, open);

    if (reached) {
        try emitter.document.push(.reach);

        return;
    }

    if (list.type_parameters_reach(emitter, open)) |reach| {
        try type_reaches(emitter, reach[0], reach[1]);

        return;
    }

    if (arrow_parameters_reach(emitter, open)) try emitter.document.push(.reach_arrow);
}

fn type_reaches(emitter: *Emitter, end: u32, newed: bool) error{Overflow}!void {
    assert(end < emitter.count);
    assert(emitter.type_ended <= core.type_end_max);

    if (emitter.type_ended == core.type_end_max) return;

    emitter.type_ends[emitter.type_ended] = end;
    emitter.type_ended += 1;

    if (newed) {
        try emitter.document.push(.reach_new);

        return;
    }

    try emitter.document.push(.reach_type);
}

fn arrow_parameters_reach(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    if (emit.ahead_of(emitter, open) == close) return false;
    if (parameters_braced(emitter, .{ .close = close, .open = open })) return false;

    const after = emit.ahead_of(emitter, close) orelse return false;

    if (walk.eql(emitter.tokens[after].text(emitter.source), "=>")) {
        if (emit.roled(emitter, after, brace.role_type)) return false;
        return arrow_parted(emitter, .{ .open = open, .to = after + 1 });
    }

    if (!emitter.tokens[after].is_punctuation(.colon)) return false;
    if (emit.labels_case(emitter, after)) return false;
    if (tern.ternary(emitter, after)) return false;
    return arrow_parameters_returned(emitter, after);
}

fn arrow_parameters_returned(emitter: *const Emitter, colon: u32) bool {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    const angles = emitter.brackets.angles_at(colon);
    var scan = colon;

    for (0..return_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];

        if (walk.is_close(token.kind)) return false;

        if (emitter.brackets.angles_at(held) <= angles) {
            if (walk.eql(token.text(emitter.source), "=>")) return true;
            if (token.is_punctuation(.assign)) return false;
            if (token.is_punctuation(.comma)) return false;
            if (token.is_punctuation(.semicolon)) return false;
            if (hug.starts_a_body(emitter, held)) return false;
        }

        scan = if (walk.is_open(token.kind))
            emitter.brackets.close_of(held) orelse return false
        else
            held;
    }

    return false;
}

fn parameters_braced(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (wide.element_count(emitter, pair) != 1) return false;

    const last = emit.back_of(emitter, pair.close) orelse return false;
    const kind = emitter.tokens[last].kind;
    if (kind == .block_end) return true;
    return kind.eql(.{ .punctuation = .bracket_close });
}

fn union_typed_parameters(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const arrow = emit.ahead_of(emitter, close) orelse return false;
    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return false;
    if (parameters_braced(emitter, .{ .close = close, .open = open })) return false;

    var head = emit.ahead_of(emitter, arrow) orelse return false;

    if (walk.eql(emitter.tokens[head].text(emitter.source), "|")) {
        head = emit.ahead_of(emitter, head) orelse return false;
    }

    if (!list.returned_typed(emitter, head)) return false;
    if (unite.union_grouping(emitter, head) == null) return false;
    if (!split.unsourced(emitter)) return true;
    return !list.type_return_grouped(emitter, .{ .close = close, .open = open });
}

pub fn chain_hugged_head(emitter: *const Emitter, curly: u32) ?u32 {
    assert(curly < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (own.cast_hug_head(emitter, curly)) |parameters| return parameters;

    const close = emit.back_of(emitter, curly) orelse return null;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return null;

    const parameters = emitter.brackets.open_of(close) orelse return null;
    const inner = emit.ahead_of(emitter, parameters) orelse return null;
    if (inner == close) return null;

    const word = emit.back_of(emitter, parameters) orelse return null;
    var head = word;

    if (!walk.eql(emitter.tokens[word].text(emitter.source), "function")) {
        const held = emit.back_of(emitter, word) orelse return null;
        if (!walk.eql(emitter.tokens[held].text(emitter.source), "function")) return null;

        head = held;
    }

    const open = emit.back_of(emitter, head) orelse return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const end = join.closing_of(emitter, open) orelse return null;
    if (!hugged_first(emitter, .{ .close = end, .open = open, .position = curly })) return null;
    return parameters;
}

pub fn logical_operator(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!span.wrapping_operator(emitter, position)) return false;
    return operator_level(emitter, position) <= logical_level_max;
}

pub fn binary_floor_count(
    emitter: *const Emitter,
    bounds: struct { close: u32, floor: u32, head: u32 },
) u32 {
    assert(bounds.head <= emitter.count);
    assert(bounds.close <= emitter.count);
    assert(bounds.floor < std.math.maxInt(u32));

    var count: u32 = 0;
    var depth: u32 = 0;
    var scan = bounds.head;

    while (scan < bounds.close) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (binary_floored(emitter, .{ .floor = bounds.floor, .position = scan })) count += 1;
        } else {}

        scan += 1;
    }

    assert(count <= bounds.close);

    return count;
}

pub fn binary_inline_pair(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= emitter.count);
    assert(extent.stop < emitter.count);

    const floor = binary_floor(emitter, .{ .close = extent.stop, .head = extent.head });
    if (floor > logical_level_max) return false;
    if (!span.binary_inlined(emitter, extent.stop)) return false;
    return binary_floor_count(
        emitter,
        .{ .close = extent.stop, .floor = floor, .head = extent.head },
    ) <= 1;
}

pub fn valued_semicolon(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = head;

    while (scan < emitter.count) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            if (depth == 0) return null;

            depth -= 1;
        } else if (depth == 0) {
            const comma = kind.eql(.{ .punctuation = .comma }) and
                (bind.declares_item(emitter, scan) or bind.declares_headed_item(emitter, scan));

            const stops = kind.eql(.{ .punctuation = .semicolon }) or comma;
            if (stops) return scan;
        } else {}

        scan += 1;
    }

    return null;
}

fn arrow_bodied_end(emitter: *const Emitter, bounds: struct { head: u32, position: u32 }) ?u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.position < emitter.count);

    if (emitter.arrow_chain.tail == bounds.position) {
        const end = emitter.arrow_chain.end;

        if (end < emitter.count) {
            if (emitter.tokens[end].is_punctuation(.colon)) return end;
        }
    }

    if (valued_semicolon(emitter, bounds.head)) |end| return end;

    assert(emitter.depth > 0);

    const close = emitter.nest[emitter.depth - 1].close;

    if (own.grouping_close(emitter, close)) {
        if (close > bounds.head) {
            assert(close <= emitter.count);

            return close;
        }
    }

    if (emitter.arrow_chain.tail == bounds.position) {
        if (emitter.arrow_chain.end != std.math.maxInt(u32)) return emitter.arrow_chain.end;
    }

    return null;
}

fn arrow_exported(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(walk.eql(emitter.tokens[position].text(emitter.source), "=>"));

    if (emitter.depth > 0) return false;

    const export_word = emitter.line_first;
    if (!walk.eql(emitter.tokens[export_word].text(emitter.source), "export")) return false;

    const default_word = line.coding(emitter, export_word) orelse return false;
    if (!walk.eql(emitter.tokens[default_word].text(emitter.source), "default")) return false;

    var scan = line.coding(emitter, default_word) orelse return false;

    if (walk.eql(emitter.tokens[scan].text(emitter.source), "async")) {
        scan = line.coding(emitter, scan) orelse return false;
    }

    if (walk.eql(emitter.tokens[scan].text(emitter.source), "<")) {
        const close = join.angle_close(emitter, scan) orelse return false;

        scan = line.coding(emitter, close) orelse return false;
    }

    if (!emitter.tokens[scan].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, scan) orelse return false;
    const colon = line.coding(emitter, close) orelse return false;
    if (!emitter.tokens[colon].is_punctuation(.colon)) return false;
    return arrow_annotated(emitter, .{ .arrow = position, .colon = colon });
}

fn arrow_annotated(
    emitter: *const Emitter,
    bounds: struct { arrow: u32, colon: u32 },
) bool {
    assert(bounds.arrow < emitter.count);
    assert(emitter.tokens[bounds.colon].is_punctuation(.colon));

    var scan = bounds.colon;

    for (0..annotation_steps_max) |_| {
        const held = join.closing_of(emitter, scan) orelse scan;

        scan = line.coding(emitter, held) orelse return false;

        if (scan >= bounds.arrow) return scan == bounds.arrow;
        if (!walk.eql(emitter.tokens[scan].text(emitter.source), "=>")) continue;

        const head = line.coding(emitter, scan) orelse return false;
        if (!list.returned_typed(emitter, head)) return false;
    }

    return false;
}

fn arrow_stated(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, position) orelse return false;
    const kind = emitter.tokens[before].kind;
    var head: u32 = undefined;

    if (kind.eql(.{ .punctuation = .paren_close })) {
        head = emitter.brackets.open_of(before) orelse return false;
    } else if (kind == .identifier) {
        head = before;
    } else {
        return false;
    }

    if (emit.back_of(emitter, head)) |held| {
        if (walk.eql(emitter.tokens[held].text(emitter.source), ">")) {
            head = tern.angle_opening(emitter, held) orelse return false;
        }
    }

    if (emit.back_of(emitter, head)) |held| {
        if (walk.eql(emitter.tokens[held].text(emitter.source), "async")) head = held;
    }

    const bodied = emitter.depth == 0 or emitter.nest[emitter.depth - 1].bodied;
    if (!bodied) return false;

    const seat = emit.back_of(emitter, head) orelse return true;
    const seat_kind = emitter.tokens[seat].kind;
    if (seat_kind == .block_start) return true;
    if (seat_kind == .block_end) return true;
    if (seat_kind.eql(.{ .punctuation = .semicolon })) return true;
    if (walk.eql(emitter.tokens[seat].text(emitter.source), "default")) return true;
    if (!seat_kind.eql(.{ .punctuation = .assign })) return false;

    const close = emit.back_of(emitter, seat) orelse return false;
    return own.annotated_arrow_angle(emitter, close);
}

fn return_arrowed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!line.word_is(emitter, emitter.line_first, &wrapped_words)) return false;
    if (list.spreads(emitter)) return false;
    if (branched_start(
        emitter,
        .{ .position = position, .start = emitter.line_first },
    ) != null) return false;

    if (emitter.depth > 0) {
        if (emitter.nest[emitter.depth - 1].open > emitter.line_first) return false;
    }

    return true;
}

fn arrow_unhugged(emitter: *const Emitter, frame: core.Frame, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(frame.close == 0 or frame.close > frame.open);

    const paren = frame.kind.eql(.{ .punctuation = .paren_open });

    if (paren) {
        if (tested_joined(emitter, position)) return true;
    }

    const listed = frame.kind.eql(.{ .punctuation = .bracket_open }) and list.spreads(emitter);
    if (listed) return true;
    if (!paren) return false;
    if (frame.spread != null) return false;
    if (list.calling(emitter, frame.open)) return false;
    if (split.headed(emitter, frame.open)) return false;
    return !list.signature_paren(emitter, frame.open);
}

fn arrow_branched(emitter: *const Emitter, position: u32) ?struct { u32, core.Wrap } {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, position) orelse return null;

    const untyped = if (emitter.tokens[before].is_punctuation(.paren_close))
        emitter.brackets.open_of(before) orelse return null
    else
        before;

    const open = arrow_branched_typed(emitter, position) orelse untyped;
    const seat = arrow_branched_seat(emitter, open) orelse return null;
    if (!branch_opens(emitter, seat)) return null;

    const head = emit.ahead_of(emitter, position) orelse return null;
    const end = arrow_branched_end(emitter, head) orelse return null;
    const coded = arrow_body_coded(emitter, head);
    if (bodied_arrow(emitter, .{ .end = end, .head = coded })) return null;

    const last = arrow_last(emitter, end) orelse return null;
    if (last < head) return null;
    return .{ last, .bodied };
}

pub fn arrow_branched_typed(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(walk.eql(emitter.tokens[position].text(emitter.source), "=>"));

    const angles = emitter.brackets.angles_at(position);
    var scan = emit.back_of(emitter, position) orelse return null;

    for (0..core.define_scan_max) |_| {
        const token = emitter.tokens[scan];

        if (walk.is_close(token.kind)) {
            scan = emitter.brackets.open_of(scan) orelse return null;
        } else if (walk.is_open(token.kind)) {
            return null;
        } else if (emitter.brackets.angles_at(scan) == angles) {
            if (branch_opens(emitter, scan)) return null;
            if (token.is_punctuation(.colon)) return arrow_branched_paren(emitter, scan);
            if (token.is_punctuation(.comma)) return null;
            if (token.is_punctuation(.semicolon)) return null;
            if (token.is_punctuation(.assign)) return null;
        } else {}

        scan = emit.back_of(emitter, scan) orelse return null;
    }

    return null;
}

fn arrow_branched_paren(emitter: *const Emitter, colon: u32) ?u32 {
    assert(colon < emitter.count);
    assert(emitter.tokens[colon].is_punctuation(.colon));

    const close = join.coded_before(emitter, colon) orelse return null;
    if (!emitter.tokens[close].is_punctuation(.paren_close)) return null;
    return emitter.brackets.open_of(close);
}

pub fn arrow_branched_seat(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = join.coded_before(emitter, open) orelse return null;
    const angle = list.signature_angle_open(emitter, before);
    const held = if (angle) |head| join.coded_before(emitter, head) orelse return null else before;

    if (walk.eql(emitter.tokens[held].text(emitter.source), "async")) {
        return join.coded_before(emitter, held) orelse held;
    }

    return held;
}

fn arrow_branched_end(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = head;

    while (scan < emitter.count) {
        if (spanned_body(emitter, scan)) |stop| {
            assert(stop >= scan);

            scan = stop + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            if (depth == 0) return scan;

            depth -= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) return scan;
            if (token.is_punctuation(.semicolon)) return scan;

            const text = token.text(emitter.source);

            if (walk.eql(text, "?")) {
                if (!tern.optional(emitter, scan)) return scan;
            }

            if (walk.eql(text, ":")) {
                if (emit.labels_case(emitter, scan)) return scan;
                if (tern.ternary(emitter, scan)) return scan;
            }
        } else {}

        scan += 1;
    }

    return null;
}

pub fn arrow_chained_head(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = join.coded_before(emitter, position) orelse return false;

    const untyped = if (emitter.tokens[held].is_punctuation(.paren_close))
        emitter.brackets.open_of(held) orelse return false
    else
        held;

    if (arrow_chained_seat(emitter, untyped)) return true;

    const typed = arrow_branched_typed(emitter, position) orelse return false;
    return arrow_chained_seat(emitter, typed);
}

fn arrow_chained_seat(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const seat = arrow_branched_seat(emitter, open) orelse return false;
    return walk.eql(emitter.tokens[seat].text(emitter.source), "=>");
}

fn branched_start(emitter: *const Emitter, bounds: struct { position: u32, start: u32 }) ?u32 {
    assert(bounds.start <= bounds.position);
    assert(bounds.position <= emitter.count);

    var depth: u32 = 0;
    var held: ?u32 = null;
    var scan = bounds.start;

    while (scan < bounds.position) {
        if (spanned_body(emitter, scan)) |stop| {
            assert(stop >= scan);

            scan = stop + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (branch_opens(emitter, scan)) held = emit.ahead_of(emitter, scan);
        } else {}

        scan += 1;
    }

    const found = held orelse return null;
    if (found >= bounds.position) return null;
    return found;
}

fn branched_end(emitter: *const Emitter, cursor: core.Cursor) u32 {
    assert(cursor.position <= cursor.close);
    assert(cursor.close <= emitter.count);

    var depth: u32 = 0;
    var scan = cursor.position;

    while (scan < cursor.close) {
        if (spanned_body(emitter, scan)) |stop| {
            assert(stop >= scan);

            scan = stop + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const colon = walk.eql(token.text(emitter.source), ":") and
                tern.ternary(emitter, scan) and scan > cursor.position;

            const separates = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
            const ended = colon or separates;
            if (ended) return scan;
        } else {}

        scan += 1;
    }

    return cursor.close;
}

fn branch_opens(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const text = emitter.tokens[position].text(emitter.source);
    if (walk.eql(text, "?")) return !tern.optional(emitter, position);
    if (walk.eql(text, ":")) return tern.ternary(emitter, position);
    return false;
}

fn arrow_sequence(emitter: *const Emitter, bounds: struct { head: u32, last: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.last < emitter.count);

    if (!emitter.tokens[bounds.head].is_punctuation(.paren_open)) return false;
    if (join.closing_of(emitter, bounds.head) != bounds.last) return false;

    var depth: u32 = 0;
    var scan = bounds.head + 1;

    while (scan < bounds.last) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or bind.spans_open(emitter, scan);

        if (opens) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .comma })) return true;
        } else {}
    }

    return false;
}

fn item_overflows(emitter: *const Emitter, bounds: struct { end: u32, item: u32 }) bool {
    assert(bounds.item < emitter.count);
    assert(bounds.end <= emitter.count);

    const level = emitter.printed + 1;
    const width = span.printed_columns(emitter, .{ .from = bounds.item, .to = bounds.end }) + 1;

    return level * emitter.options.indent_width + width > emitter.options.line_width;
}

fn defaulted_start(emitter: *const Emitter, bounds: struct { position: u32, start: u32 }) u32 {
    assert(bounds.start <= bounds.position);
    assert(bounds.position <= emitter.count);

    var depth: u32 = 0;
    var scan = bounds.start;

    while (scan < bounds.position) : (scan += 1) {
        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const assigns = walk.eql(token.text(emitter.source), "=") and
                emitter.brackets.angles_at(scan) == 0;

            if (assigns) return emit.ahead_of(emitter, scan) orelse bounds.start;
        } else {}
    }

    return bounds.start;
}

fn valued_start(
    emitter: *const Emitter,
    bounds: struct { position: u32, start: u32 },
    valued: bool,
) u32 {
    assert(bounds.start <= bounds.position);
    assert(bounds.position <= emitter.count);

    if (!valued) return bounds.start;

    var depth: u32 = 0;
    var scan = bounds.start;

    while (scan < bounds.position) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .colon })) {
                return emit.ahead_of(emitter, scan) orelse bounds.start;
            }
        } else {}
    }

    return bounds.start;
}

pub fn binary_floor(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) u32 {
    assert(bounds.head <= emitter.count);
    assert(bounds.close <= emitter.count);

    var depth: u32 = 0;
    var floor = binary_level_max;
    var scan = bounds.head;

    while (scan < bounds.close) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (wrapping_listed(emitter, scan)) {
                floor = 0;
            } else if (span.wrapping_operator(emitter, scan)) {
                floor = @min(floor, operator_level(emitter, scan));
            } else {}
        } else {}

        scan += 1;
    }

    assert(floor <= binary_level_max);

    return floor;
}

fn binary_first(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) ?u32 {
    assert(bounds.head <= emitter.count);
    assert(bounds.close <= emitter.count);

    const floor = binary_floor(emitter, .{ .close = bounds.close, .head = bounds.head });
    var depth: u32 = 0;
    var scan = bounds.head;

    while (scan < bounds.close) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (binary_floored(emitter, .{ .floor = floor, .position = scan })) return scan;
        } else {}

        scan += 1;
    }

    return null;
}

pub fn binary_heavy(
    emitter: *const Emitter,
    bounds: *const struct { close: u32, from: u32, head: u32, levels: u32 },
) bool {
    assert(bounds.from <= bounds.head);
    assert(bounds.head <= emitter.count);
    assert(bounds.close <= emitter.count);
    assert(bounds.levels < std.math.maxInt(u32));

    const first = binary_first(emitter, .{ .close = bounds.close, .head = bounds.head }) orelse
        return false;
    if (binary_parted_head(emitter, .{ .first = first, .head = bounds.head })) return false;

    var bracketed = false;
    var scan = bounds.head;

    while (scan < first) : (scan += 1) {
        if (tmpl.template_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end;

            continue;
        }

        if (walk.is_open(emitter.tokens[scan].kind)) {
            bracketed = true;

            break;
        }
    }

    if (!bracketed) return false;

    const indented = bounds.levels * emitter.options.indent_width;
    const width = indented + span.printed_columns(emitter, .{ .from = bounds.from, .to = first });

    return width > emitter.options.line_width;
}

fn binary_parted_head(emitter: *const Emitter, bounds: struct { first: u32, head: u32 }) bool {
    assert(bounds.head <= bounds.first);
    assert(bounds.first < emitter.count);

    if (!emitter.tokens[bounds.head].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, bounds.head) orelse return false;
    if (close >= bounds.first) return false;
    return list.paren_operated(emitter, .{ .close = close, .open = bounds.head });
}

pub fn binary_level(text: []const u8) u32 {
    assert(binary_levels.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (binary_levels) |entry| {
        const word, const level = entry;

        assert(level < binary_level_max);

        if (walk.eql(word, text)) return level;
    }

    return binary_level_max;
}

pub fn operator_level(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.policy.chain_simples) {
        if (span.shifting(emitter, position)) return binary_level(">>");
    }

    return binary_level(emitter.tokens[position].text(emitter.source));
}

pub fn binary_fluid(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head <= emitter.count);
    assert(extent.stop < emitter.count);

    const floor = binary_floor(emitter, .{ .close = extent.stop, .head = extent.head });
    if (floor > logical_level_max) return false;
    if (!span.binary_inlined(emitter, extent.stop)) return false;
    return binary_floor_count(
        emitter,
        .{ .close = extent.stop, .floor = floor, .head = extent.head },
    ) > 1;
}

pub fn binary_operand(emitter: *const Emitter, previous: u32) ?struct { u32, u32 } {
    assert(previous < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return null;

    const held = emitter.wrapped[wrap.run_top(emitter)];

    switch (held.wrap) {
        .argued, .paired, .parens, .valued, .bodied => {},
        else => return null,
    }

    const floor = operand_floor(
        emitter,
        .{ .previous = previous, .start = held.start, .wrapped = held.floor },
    );
    const head, const stop = span.binary_run(emitter, previous) orelse return null;
    var depth: u32 = 0;
    var from = head;
    var scan = head;
    var to = @min(stop, held.close);

    while (scan <= to) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (binary_floored(emitter, .{ .floor = floor, .position = scan })) {
                if (scan >= previous) {
                    to = scan -| 1;

                    break;
                }

                from = scan + 1;
            }
        } else {}
    }

    return operand_narrowed(emitter, .{ .head = from, .previous = previous, .stop = to });
}

fn operand_narrowed(
    emitter: *const Emitter,
    bounds: struct { head: u32, previous: u32, stop: u32 },
) ?struct { u32, u32 } {
    assert(bounds.previous < emitter.count);
    assert(bounds.stop < emitter.count);
    assert(bounds.head < emitter.count);

    const owned = operator_level(emitter, bounds.previous);
    var from = bounds.head;
    var to = bounds.stop;

    for (0..operand_narrow_max) |_| {
        if (from >= to) return null;

        var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
        const count = span.operand_ranked(emitter, .{ .head = from, .stop = to }, &ranks) orelse
            break;
        var loosest = owned;

        for (ranks[0..count], 0..) |entry, index| {
            loosest = if (index == 0) entry[1] else @min(loosest, entry[1]);
        }

        if (loosest >= owned) break;

        for (ranks[0..count]) |entry| {
            const at, const rank = entry;

            if (rank != loosest) continue;

            if (at < bounds.previous) {
                from = at + 1;
            } else if (at > bounds.previous) {
                to = at -| 1;

                break;
            } else {}
        }
    }

    if (from >= to) return null;
    return .{ from, to };
}

fn wrap_framed(emitter: *const Emitter, seated: u32) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(seated <= brace.nest_depth_max);

    var at = seated;

    while (at < emitter.depth) : (at += 1) {
        const frame = emitter.nest[at];
        if (!frame.kind.eql(.{ .punctuation = .paren_open })) return true;
        if (list.calling(emitter, frame.open)) return true;
    }

    return false;
}

pub fn operand_inset(emitter: *const Emitter, previous: u32) u32 {
    assert(previous < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return 0;

    const held = emitter.wrapped[wrap.run_top(emitter)];

    switch (held.wrap) {
        .argued, .paired, .parens, .valued, .bodied => {},
        else => return 0,
    }

    const start = held.start;
    const unset = std.math.maxInt(u32);
    if (operand_floor(
        emitter,
        .{ .previous = previous, .start = start, .wrapped = unset },
    ) == unset) return 0;

    const from, _ = binary_operand(emitter, previous) orelse return 0;
    const open, _ = operand_paren(emitter, from) orelse return 0;

    return @intFromBool(emit.back_of(emitter, from) != open);
}

fn operand_paren(emitter: *const Emitter, head: u32) ?struct { u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    if (emitter.wraps_owed == 0) return null;

    const wrapped = emitter.wrapped[wrap.run_top(emitter)];

    switch (wrapped.wrap) {
        .argued, .paired, .parens, .valued, .bodied => {},
        else => return null,
    }

    const start = wrapped.start;
    const open = bind.enclosing_open(emitter, head) orelse return null;
    if (open <= start) return null;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return null;

    const close = join.closing_of(emitter, open) orelse return null;
    var flanked = false;

    if (emit.back_of(emitter, open)) |held| flanked = span.wrapping_operator(emitter, held);

    if (!flanked) {
        if (emit.ahead_of(emitter, close)) |held| flanked = span.wrapping_operator(emitter, held);
    }

    if (!flanked) return null;
    return .{ open, close };
}

pub fn header_item(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, head) orelse return false;
    if (!emitter.tokens[before].is_punctuation(.comma)) return false;

    const open = bind.enclosing_open(emitter, head) orelse return false;
    return comment.header_clauses(emitter, open);
}

fn operand_floor(
    emitter: *const Emitter,
    bounds: struct { previous: u32, start: u32, wrapped: u32 },
) u32 {
    assert(bounds.previous < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    if (bounds.wrapped != std.math.maxInt(u32)) assert(bounds.wrapped <= binary_level_max);

    const open = bind.enclosing_open(emitter, bounds.previous) orelse return bounds.wrapped;
    if (open <= bounds.start) return bounds.wrapped;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return bounds.wrapped;

    const close = join.closing_of(emitter, open) orelse return bounds.wrapped;
    const owned = operator_level(emitter, bounds.previous);
    var floor: ?u32 = null;
    var scan = open + 1;

    while (scan < close) : (scan += 1) {
        if (!span.wrapping_operator(emitter, scan)) continue;
        if (bind.enclosing_open(emitter, scan) != open) continue;

        const rank = operator_level(emitter, scan);

        floor = if (floor) |held| @min(held, rank) else rank;
    }

    const held = floor orelse return bounds.wrapped;
    if (held >= owned) return bounds.wrapped;
    return held;
}

pub fn operand_trail(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (!binary_operated(emitter, extent)) return 0;

    const floor = emitter.wrapped[wrap.run_top(emitter)].floor;
    const after = emit.ahead_of(emitter, extent.stop);

    if (operand_paren(emitter, extent.head)) |paren| {
        _, const close = paren;

        if (after == close) {
            const past = emit.ahead_of(emitter, close) orelse return 1;
            if (!span.wrapping_operator(emitter, past)) return 1;
            assert(1 + emitter.tokens[past].length + 1 < std.math.maxInt(u32));

            return 1 + emitter.tokens[past].length + 1;
        }

        const held = after orelse return 0;
        if (!span.wrapping_operator(emitter, held)) return 0;
        assert(emitter.tokens[held].length + 1 < std.math.maxInt(u32));

        return emitter.tokens[held].length + 1;
    }

    const held = after orelse return 0;

    const trailing = binary_floored(emitter, .{ .floor = floor, .position = held }) or
        span.wrapping_operator(emitter, held);

    if (!trailing) return 0;
    assert(emitter.tokens[held].length + 1 < std.math.maxInt(u32));

    return emitter.tokens[held].length + 1;
}

pub fn operand_seat(emitter: *const Emitter, extent: core.Extent) ?struct { u32, u32 } {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (!binary_operated(emitter, extent)) return null;

    const top = wrap.run_top(emitter);
    var found: ?u32 = null;
    var scan = extent.head;

    while (scan < extent.stop) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const coded = kind != .comment and kind != .newline;

        if (coded) {
            found = scan;

            break;
        }
    }

    const coded = found orelse return null;

    if (emitter.wrapped[top].wrap == .paired) return null;

    const start = emitter.wrapped[top].start;
    const indent = emitter.wraps_indent[top];
    var base = indent;

    if (line.at(emitter, start)) |held| {
        if (held.start - 1 == start) {
            if (link.line_led(emitter, start)) |led| base = @max(led, indent);
        }
    }

    const level = base + 1 + @intFromBool(header_item(emitter, coded));

    if (operand_paren(emitter, coded)) |paren| {
        const open, _ = paren;
        if (emit.back_of(emitter, coded) == open) return .{ open, level };
        return .{ coded, level + 1 };
    }

    return .{ coded, level };
}

pub fn binary_operated(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (emitter.wraps_owed == 0) return false;

    const held = emitter.wrapped[wrap.run_top(emitter)];

    const kinded = switch (held.wrap) {
        .argued, .bodied, .paired, .parens, .valued => true,
        else => false,
    };

    if (!kinded) return false;
    if (held.floor == binary_level_max) return false;
    if (extent.head <= held.start) return false;
    if (extent.stop > held.close) return false;
    if (wrap_framed(emitter, held.depth)) return false;

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan <= extent.stop) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (binary_floored(emitter, .{ .floor = held.floor, .position = scan })) return false;
        } else {}
    }

    return true;
}

pub fn arrow_returns(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[held].is_punctuation(.colon)) return false;
    return !tern.ternary(emitter, held);
}

pub fn chain_composed(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (!emitter.policy.compose_parts) return false;

    if (core.memo_found(
        emitter,
        .chain_composed,
        .{ .argument = extent.stop, .position = extent.head },
    )) |answer| return answer == 1;

    const composed = chain_composed_scan(emitter, extent);

    core.memo_store(emitter, .chain_composed, .{
        .answer = @intFromBool(composed),
        .argument = extent.stop,
        .position = extent.head,
    });

    return composed;
}

fn chain_composed_scan(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    var composed: Composed = .{ .newed = chain_constructed(emitter, extent.head) };
    var scan = extent.head;

    while (scan <= extent.stop) {
        if (spanned_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        if (walk.is_open(emitter.tokens[scan].kind)) {
            const close = join.closing_of(emitter, scan) orelse extent.stop;

            assert(close >= scan);

            chain_composed_open(emitter, &composed, .{ .close = close, .open = scan });
            scan = close + 1;

            continue;
        }

        scan += 1;
    }

    var breaks = false;

    if (composed.last > 0) {
        const first = tmpl.template_opened(emitter, extent.head) orelse extent.head;
        const last = chain_call_start(emitter, composed.last);
        const bounds: core.Bounds = .{ .from = @min(first, last), .to = last };

        breaks = chain_hardened(emitter, bounds);

        if (!breaks) breaks = composed_range(emitter, bounds);
        if (!breaks) breaks = chain_lined(emitter, bounds);
    }

    if (composed.calls > 2) {
        if (composed.found) return true;
        if (chain_lined(emitter, .{ .from = extent.head, .to = extent.stop })) return true;
    }

    if (breaks) return true;
    return chain_functioned(emitter, extent);
}

fn chain_lined(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.count);

    if (!emitter.policy.chain_simples) return false;

    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        const end = tmpl.template_body(emitter, scan) orelse continue;
        if (tmpl.template_lined(emitter, .{ .end = end, .open = scan })) return true;

        assert(end >= scan);

        scan = end;
    }

    return false;
}

pub fn chain_call_start(emitter: *const Emitter, paren: u32) u32 {
    assert(paren < emitter.count);
    assert(emitter.tokens[paren].is_punctuation(.paren_open));

    if (!emitter.policy.chain_simples) return paren;

    const close = emit.back_of(emitter, paren) orelse return paren;
    if (!walk.eql(emitter.tokens[close].text(emitter.source), ">")) return paren;
    return merge.angle_open(emitter, close) orelse paren;
}

fn chain_composed_open(emitter: *const Emitter, composed: *Composed, pair: core.Pair) void {
    assert(pair.open <= pair.close);
    assert(pair.close < emitter.count);

    const paren = emitter.tokens[pair.open].is_punctuation(.paren_open);
    const linked = paren and list.chain_calling(emitter, pair.open);
    var taken = false;

    if (linked) {
        taken = !composed.newed;
        composed.newed = false;
    }

    if (taken) {
        composed.calls += 1 + composed.owed_calls;
        composed.owed_calls = 0;

        if (!composed.found) {
            const owed = composed.owed_found;

            composed.owed_found = false;

            if (owed) {
                composed.found = true;
            } else if (emitter.policy.chain_simples) {
                composed.found = !arguments_simple(emitter, pair);
            } else {
                composed.found = composes(emitter, pair);
            }
        }

        composed.last = pair.open;

        return;
    }

    if (!emitter.policy.chain_simples) return;
    if (!paren) return;
    if (linked) return;
    if (!list.calling(emitter, pair.open)) return;

    composed.owed_calls += 1;

    if (!composed.owed_found) composed.owed_found = !arguments_simple(emitter, pair);
}

fn chain_functioned(emitter: *const Emitter, extent: core.Extent) bool {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    const last = chain_functioned_last(emitter, extent) orelse return false;
    if (chain_hardened(emitter, .{ .from = last.open, .to = last.close })) return true;
    return composed_range(emitter, .{ .from = last.open, .to = last.close });
}

pub fn chain_functioned_last(emitter: *const Emitter, extent: core.Extent) ?core.Pair {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    var found = false;
    var last: ?struct { u32, u32 } = null;
    var newed = chain_constructed(emitter, extent.head);
    var scan = extent.head;

    while (scan <= extent.stop) {
        const kind = emitter.tokens[scan].kind;

        if (walk.is_open(kind)) {
            const close = join.closing_of(emitter, scan) orelse extent.stop;
            var linked = false;

            if (kind.eql(.{ .punctuation = .paren_open })) {
                if (list.chain_calling(emitter, scan)) {
                    linked = !newed;
                    newed = false;
                }
            }

            if (linked) {
                if (!found) found = chain_argued(emitter, last);

                last = .{ scan, close };
            }

            scan = close + 1;

            continue;
        }

        scan += 1;
    }

    const open, const close = last orelse return null;
    if (!found) return null;
    return .{ .close = close, .open = open };
}

fn chain_argued(emitter: *const Emitter, last: ?struct { u32, u32 }) bool {
    assert(emitter.count == emitter.tokens.len);
    if (last) |pair| assert(pair[0] <= pair[1]);

    const open, const close = last orelse return false;

    assert(open <= close);

    return argued_body(emitter, .{ .close = close, .open = open });
}

fn composed_range(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        if (composed_arguments(emitter, scan)) return true;
    }

    return false;
}

fn chain_constructed(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, head) orelse return false;
    return walk.eql(emitter.tokens[held].text(emitter.source), "new");
}

fn argued_body(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open <= pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const text = emitter.tokens[scan].text(emitter.source);
            const bodied = walk.eql(text, "=>") or walk.eql(text, "function");
            if (bodied) return true;
        } else {}
    }

    return false;
}

pub fn binary_floored(emitter: *const Emitter, bounds: struct { floor: u32, position: u32 }) bool {
    assert(bounds.position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (wrapping_listed(emitter, bounds.position)) return bounds.floor == 0;
    if (!span.wrapping_operator(emitter, bounds.position)) return false;
    return operator_level(emitter, bounds.position) == bounds.floor;
}

pub fn operand_looser(emitter: *const Emitter, bounds: struct { operator: u32, stop: u32 }) ?u32 {
    assert(bounds.operator < emitter.count);
    assert(bounds.stop <= emitter.count);

    const owned = operator_level(emitter, bounds.operator);
    var scan = emit.ahead_of(emitter, bounds.operator) orelse return null;

    for (0..span.printed_line_max *| emitter.options.line_width) |_| {
        if (scan >= bounds.stop) break;

        if (walk.is_open(emitter.tokens[scan].kind)) {
            const close = join.closing_of(emitter, scan) orelse return null;

            scan = emit.ahead_of(emitter, close) orelse return null;

            continue;
        }

        if (span.wrapping_operator(emitter, scan)) {
            if (operator_level(emitter, scan) < owned) return scan;
        }

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

fn wrapping_listed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.return_parens) return false;
    if (!emitter.tokens[position].is_punctuation(.comma)) return false;
    return emitter.brackets.angles_at(position) == 0;
}

pub fn binary_subrun_step(
    emitter: *const Emitter,
    bounds: struct { head: u32, previous: u32, stop: u32 },
) u32 {
    assert(bounds.previous < emitter.count);
    assert(bounds.stop < emitter.count);
    assert(bounds.head < emitter.count);

    var ranks: [binary_operator_max]struct { u32, u32 } = @splat(.{ 0, 0 });
    const count = span.binary_ranked(
        emitter,
        .{ .head = bounds.head, .stop = bounds.stop },
        &ranks,
    ) orelse return 0;
    var owned: ?u32 = null;

    for (ranks[0..count]) |entry| {
        if (entry[0] == bounds.previous) {
            owned = entry[1];

            break;
        }
    }

    const rank = owned orelse return 0;
    var least = rank;
    var headed = true;

    for (ranks[0..count], 0..) |entry, index| {
        least = if (index == 0) entry[1] else @min(least, entry[1]);

        if (entry[0] < bounds.previous) {
            if (entry[1] < rank) headed = false;
        }
    }

    const stepped = rank > least and headed;
    return @intFromBool(stepped);
}

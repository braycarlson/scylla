const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../../syntax.zig").Token;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const edge = @import("edge.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const line = @import("line.zig");
const list = @import("list.zig");
const macros = @import("macros.zig");
const measure = @import("measure.zig");
const own = @import("own.zig");
const patterns = @import("patterns.zig");
const sole = @import("sole.zig");
const split = @import("split.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;
pub const joins_a_value = patterns.joins_a_value;

const ListCommas = struct {
    close: u32,
    depth: u32,
    lambda: bool,
    prior: ?u32,
    scan: u32,

    fn step(walker: *ListCommas, emitter: *const Emitter) ?u32 {
        assert(walker.close < emitter.count);
        assert(walker.scan <= walker.close);

        while (walker.scan < walker.close) {
            const scan = walker.scan;
            const token = emitter.tokens[scan];
            const kind = token.kind;
            const opens = operand_opens(emitter, walker.prior);

            walker.scan += 1;

            if (token.length > 0) walker.prior = scan;

            const barring = walker.depth == 0 and text_is(emitter, scan, "|");
            const toggles = barring and (walker.lambda or opens);

            if (toggles) {
                walker.lambda = !walker.lambda;
            } else if (walk.is_open(kind)) {
                walker.depth += 1;
            } else if (walk.is_close(kind)) {
                walker.depth -|= 1;
            } else {}

            const separates = walker.depth == 0 and !walker.lambda and token.is_punctuation(.comma);
            if (!separates) continue;
            if (join.angle_head(emitter, scan) == null) return scan;
        }

        return null;
    }
};

const Listed = struct {
    close: u32,
    held: u32,
    open: u32,
    overflowed: bool,
    rooted: bool,
    stop: u32,
};

pub const Listing = struct {
    close: u32,
    open: u32,
    shut: u32,
    target: u32,
    defined: bool,
    phase: ListingPhase,
};

const ListingPhase = enum {
    braced,
    hugged,
    open,
    start,
};

pub const Probe = struct {
    admitted: bool,
    kind: ProbeKind,
    open: u32,
    over: bool,
    point: u32,
    scan: u32,
    stage: u8,
};

const ProbeKind = enum(u8) {
    block,
    braced_line,
    branched,
    chained_line,
    chained_over,
    literal,
    root_lined,
};

const Rooting = union(enum) {
    back: u32,
    verdict: bool,
};

const Stream = struct {
    blocked: u64,
    blocks: u32,
    depth: u32,
    lambda: bool,
    prior: ?u32,

    const empty: Stream = .{
        .blocked = 0,
        .blocks = 0,
        .depth = 0,
        .lambda = false,
        .prior = null,
    };

    fn braced(stream: *const Stream) bool {
        assert(stream.depth <= std.math.maxInt(u32));

        if (stream.depth == 0) return false;
        if (stream.depth > macro_level_max) return false;

        const bit = @as(u64, 1) << @intCast(stream.depth - 1);
        return stream.blocked & bit != 0;
    }

    fn nest(stream: *Stream, emitter: *const Emitter, position: u32) void {
        assert(position < emitter.count);

        const kind = emitter.tokens[position].kind;
        const opens = walk.is_open(kind) or kind == .block_start;
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            stream.depth += 1;
            stream.blocks += @intFromBool(kind == .block_start);

            assert(stream.depth > 0);

            if (stream.depth <= macro_level_max) {
                const bit = @as(u64, 1) << @intCast(stream.depth - 1);

                if (kind == .block_start) {
                    stream.blocked |= bit;
                } else {
                    stream.blocked &= ~bit;
                }
            }
        } else if (closes) {
            stream.depth -|= 1;
            stream.blocks -|= @intFromBool(kind == .block_end);
        } else {}
    }
};

const operand_marks: []const []const u8 = &.{
    "!",
    "!=",
    "!==",
    "%",
    "*",
    "**",
    "+",
    "-",
    "<<",
    "<=",
    "==",
    "===",
    ">=",
    "~",
};

const type_joints: []const []const u8 = &.{ "&", ":", "<", "=>", "as", "satisfies", "|" };
const binding_patterns: []const []const u8 = &.{ "const", "let", "var" };
const block_words: []const []const u8 = &.{ "async", "const", "gen", "move", "try", "unsafe" };
const branch_last_words: []const []const u8 = &.{ "for", "if", "loop", "match", "while" };

const branch_openers: []const []const u8 = &.{
    "async",
    "const",
    "do",
    "gen",
    "move",
    "try",
    "unsafe",
};

const fn_braced_reserve: u32 = 3;
const fn_reserve: u32 = 1;
const hug_heads: []const []const u8 = &.{ "async", "const", "gen", "move", "try", "unsafe" };
const import_tail_max: u32 = 4;
const lambda_heads: []const []const u8 = &.{ "|", "move" };
const lambda_leads: []const []const u8 = &.{ "|", "||", "move" };
const macro_arms: []const []const u8 = &.{"match"};
const macro_level_max: u32 = 63;
const nested_types: []const []const u8 = &.{ "<", "::", ",", "&", "(", "[" };
const operand_unaries: []const []const u8 = &.{ "!", "&", "&&", "*", "mut" };
const probe_kind_count: u32 = @typeInfo(ProbeKind).@"enum".field_names.len;
const receive_marks: []const []const u8 = &.{ "!", "$", ".", "::", "?", "?." };
const receive_words: []const []const u8 = &.{ "Self", "await", "crate", "self", "super", "this" };
const comment_stops: []const []const u8 = &.{ "=", ":", "return" };
const sole_prefixes: []const []const u8 = &.{ "!", "&", "&&", "*", "-", "mut" };
const stream_stops: []const []const u8 = &.{ ":", "=>", "@" };
const return_room: u32 = 1;
const return_words: []const []const u8 = &.{ "break", "return" };
const tuple_words: []const []const u8 = &.{ "enum", "struct", "union" };
const unary_walk_max: u32 = 4;

pub fn forced(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (implementation_parted(emitter, step)) return true;

    if (blocks(emitter, step)) return true;
    return false;
}

pub fn import(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const lead = emit.word_before(emitter, open);
    const grouped = if (lead) |held| text_is(emitter, held, ",") else false;

    if (!grouped) {
        const commented = emitter.policy.chain_simples and import_commented(emitter, open);
        if (!commented) return false;
    }

    return wide_list(emitter, .{ .open = open, .room = emitter.options.line_width });
}

fn import_commented(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.policy.chain_simples);

    const close = join.closing_of(emitter, open) orelse return false;
    var scan = open;

    while (scan < close) : (scan += 1) {
        if (emitter.tokens[scan].kind == .comment) return true;
    }

    return false;
}

fn wide_list(emitter: *const Emitter, bounds: struct { open: u32, room: u32 }) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.room > 0);

    if (emitter.tokens[bounds.open].kind != .block_start) return false;

    const lead = emit.word_before(emitter, bounds.open);
    const led = if (lead) |held| line.word_is(emitter, held, emitter.policy.list_leads) else false;
    const head = statement_word(emitter, bounds.open) orelse return false;

    if (!led) return false;
    if (!line.word_is(emitter, head, emitter.policy.list_words)) return false;

    const close = join.closing_of(emitter, bounds.open) orelse return false;
    if (emit.ahead_of(emitter, bounds.open) == close) return false;

    const under = emitter.printed * emitter.options.indent_width;
    return under + used_columns(
        emitter,
        .{ .close = close, .head = head, .open = bounds.open },
    ) > bounds.room;
}

fn used_columns(emitter: *const Emitter, bounds: struct { close: u32, head: u32, open: u32 }) u32 {
    assert(bounds.head < bounds.close);
    assert(bounds.open < bounds.close);

    const end = statement_close(emitter, bounds.close);
    var bytes: u64 = 0;
    var prior: ?u32 = null;
    var scan = bounds.head;
    var spelled: u32 = 0;

    while (scan <= end) : (scan += 1) {
        if (scan >= emitter.count) break;

        const token = emitter.tokens[scan];

        if (used_dropped(emitter, .{ .close = bounds.close, .scan = scan })) continue;

        const gapped = if (prior) |before| emitter.tokens[before].end() < token.offset else false;

        spelled += @intFromBool(gapped) + walk.token_columns(emitter.source, token);
        bytes += token.length;
        prior = scan;
    }

    assert(spelled <= (end - bounds.head + 1) + 2 * bytes);

    return spelled;
}

fn used_dropped(emitter: *const Emitter, bounds: struct { close: u32, scan: u32 }) bool {
    assert(bounds.scan < emitter.count);
    assert(bounds.close < emitter.count);

    const token = emitter.tokens[bounds.scan];
    if (token.length == 0) return true;
    if (token.kind == .newline) return true;
    if (!token.is_punctuation(.comma)) return false;
    return emit.ahead_of(emitter, bounds.scan) == bounds.close;
}

fn blocks(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    for (emitter.nest[0..emitter.depth]) |frame| {
        if (frame.kind != .block_start) continue;

        if (!block(emitter, frame.open)) continue;
        if (step.prior == frame.open) return true;
        if (emit.closing(emitter, frame.open) == step.position) return true;
    }

    return false;
}

pub fn block(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return probed(emitter, probe_of(.block, .{ .open = open, .point = 0 }));
}

pub fn probe_key(probe: *const Probe) ?core.Pair {
    const keyed = @as(u64, probe.point) * probe_kind_count + @backingInt(probe.kind);
    const argument = std.math.cast(u32, keyed) orelse return null;

    return .{ .close = argument, .open = probe.open };
}

fn probed(emitter: *const Emitter, root: Probe) bool {
    assert(root.stage == 0);
    assert(root.open < emitter.count);
    assert(root.point < emitter.count);
    assert(root.scan == 0);
    assert(!root.admitted);
    assert(!root.over);

    const key = probe_key(&root) orelse return probed_scanned(emitter, root);
    if (core.memo_pair_flag(emitter, .probed, key)) |answer| return answer;

    const held = probed_scanned(emitter, root);

    core.memo_store_pair_flag(emitter, .probed, key, held);

    return held;
}

fn probed_scanned(emitter: *const Emitter, root: Probe) bool {
    assert(root.stage == 0);
    assert(root.open < emitter.count);

    const frame: join.Frame = .{ .probe = root };
    return join.verdict_of(join.evaluated(emitter, &frame));
}

pub fn probe_of(kind: ProbeKind, bounds: struct { open: u32, point: u32 }) Probe {
    if (kind == .chained_line) assert(bounds.open < bounds.point);
    if (kind == .chained_over) assert(bounds.open <= bounds.point);

    return .{
        .admitted = false,
        .kind = kind,
        .open = bounds.open,
        .over = false,
        .point = bounds.point,
        .scan = 0,
        .stage = 0,
    };
}

pub fn probe_step(emitter: *const Emitter, probe: *Probe, answer: ?bool) join.Step {
    assert(probe.open < emitter.count);
    assert((answer != null) == (probe.stage > 0));

    return switch (probe.kind) {
        .block => block_step(emitter, probe, answer),
        .braced_line => braced_line_step(emitter, probe, answer),
        .branched => branched_step(emitter, probe, answer),
        .chained_line => chained_line_step(emitter, probe, answer),
        .chained_over => chained_over_step(emitter, probe, answer),
        .literal => literal_step(emitter, probe, answer),
        .root_lined => root_lined_step(emitter, probe, answer),
    };
}

fn block_step(emitter: *const Emitter, probe: *Probe, answer: ?bool) join.Step {
    assert(probe.kind == .block);
    assert(probe.point == 0);
    if (probe.stage == 0) assert(answer == null);

    if (answer) |lined| {
        if (lined) return .{ .done = true };
        return .{ .done = block_rest(emitter, .{ .close = probe.scan, .open = probe.open }) };
    }

    return .{ .done = false };
}

fn block_rest(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        if (spans_wide(emitter, scan)) return true;
    }

    return false;
}

fn braced_line_step(emitter: *const Emitter, probe: *Probe, answer: ?bool) join.Step {
    assert(probe.kind == .braced_line);
    assert(probe.stage <= 3);
    if (probe.stage == 0) assert(answer == null);

    const found = answer orelse return braced_line_start(emitter, probe);

    assert(probe.scan < probe.open);

    if (probe.stage == 3) return .{ .done = !found };
    if (found) return .{ .done = false };

    probe.stage += 1;

    const kind: ProbeKind = if (probe.stage == 2) .branched else .block;
    return .{ .call = .{ .probe = probe_of(kind, .{ .open = probe.scan, .point = 0 }) } };
}

fn braced_line_start(emitter: *const Emitter, probe: *Probe) join.Step {
    assert(probe.kind == .braced_line);
    assert(probe.stage == 0);

    const head = braced_head(emitter, probe.open) orelse return .{ .done = false };

    probe.scan = head;
    probe.stage = 1;

    return .{ .call = .{ .probe = probe_of(.literal, .{ .open = head, .point = 0 }) } };
}

fn literal_step(emitter: *const Emitter, probe: *Probe, answer: ?bool) join.Step {
    assert(probe.kind == .literal);
    assert(probe.point == 0);
    if (probe.stage == 0) assert(answer == null);

    if (answer) |braced| {
        if (braced) return .{ .done = false };
        return .{ .done = literal_tail(emitter, probe.open) };
    }

    if (!valued_brace(emitter, probe.open)) return .{ .done = false };

    probe.stage = 1;

    return .{ .call = .{ .probe = probe_of(.braced_line, .{ .open = probe.open, .point = 0 }) } };
}

fn branched_step(emitter: *const Emitter, probe: *Probe, answer: ?bool) join.Step {
    assert(probe.kind == .branched);
    assert(probe.point == 0);
    if (probe.stage == 0) assert(answer == null);

    if (answer) |braced| {
        if (braced) return .{ .done = false };
        if (commented_value(emitter, probe.scan)) return .{ .done = false };
        return .{ .done = branched_over(emitter, probe.scan) };
    }

    return .{ .done = false };
}

fn chained_line_step(emitter: *const Emitter, probe: *Probe, answer: ?bool) join.Step {
    assert(probe.kind == .chained_line);
    assert(probe.open < probe.point);
    if (probe.stage == 0) assert(answer == null);

    if (answer) |chained| {
        if (chained) return .{ .done = true };

        probe.scan += 1;
    } else {
        return .{ .done = false };
    }

    return chained_line_scan(emitter, probe);
}

fn chained_line_scan(emitter: *const Emitter, probe: *Probe) join.Step {
    assert(probe.kind == .chained_line);
    assert(probe.scan > probe.open);

    while (probe.scan < probe.point) : (probe.scan += 1) {
        if (!dotted(emitter, probe.scan)) continue;

        const head = chain_head(emitter, probe.scan);
        if (head <= probe.open) continue;

        probe.stage = 1;

        return .{ .call = .{ .probe = probe_of(
            .chained_over,
            .{ .open = head, .point = probe.scan },
        ) } };
    }

    return .{ .done = false };
}

fn chained_over_step(emitter: *const Emitter, probe: *Probe, answer: ?bool) join.Step {
    assert(probe.kind == .chained_over);
    assert(probe.open <= probe.point);
    if (probe.stage == 0) assert(answer == null);

    if (answer) |lined| {
        if (probe.stage == 2) return chained_over_rooted(emitter, probe, lined);
        return .{ .done = probe.admitted and (lined or probe.over) };
    }

    const head = probe.open;
    const position = probe.point;

    if (commented_value(emitter, head)) return .{ .done = false };

    const end, const links, const parent = chain_end(emitter, head);

    if (links == 0) return .{ .done = false };
    if (position <= parent) return .{ .done = false };

    if (parent == head) {
        switch (rooting(emitter, .{ .head = head, .position = position })) {
            .back => |back| {
                probe.stage = 2;

                return .{ .call = join.flattened_frame(back) };
            },
            .verdict => |held| {
                if (held) return .{ .done = false };
            },
        }
    }

    return chained_over_rest(emitter, probe, .{ .end = end, .links = links });
}

fn chained_over_rooted(emitter: *const Emitter, probe: *Probe, flattened: bool) join.Step {
    assert(probe.kind == .chained_over);
    assert(probe.stage == 2);

    const head = probe.open;

    if (!flattened) {
        if (rooted_block(emitter, head)) return .{ .done = false };
    }

    const end, const links, _ = chain_end(emitter, head);
    return chained_over_rest(emitter, probe, .{ .end = end, .links = links });
}

fn chained_over_rest(
    emitter: *const Emitter,
    probe: *Probe,
    bounds: struct { end: u32, links: u32 },
) join.Step {
    assert(probe.kind == .chained_over);
    assert(bounds.links > 0);
    assert(bounds.end <= emitter.count);

    const head = probe.open;
    const position = probe.point;

    if (bounds.links >= 2) return .{ .done = chained_over_flat(
        emitter,
        .{ .end = bounds.end, .head = head },
    ) };

    const seat =
        chained_over_seat(emitter, .{ .end = bounds.end, .head = head, .position = position });

    probe.admitted = seat[0];
    probe.over = seat[1];
    probe.stage = 1;

    return .{ .call = .{ .probe = probe_of(.root_lined, .{ .open = head, .point = position }) } };
}

fn chained_over_seat(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32, position: u32 },
) struct {
    bool,
    bool,
} {
    assert(bounds.head < bounds.position);
    assert(bounds.end < emitter.count);

    const line_width = emitter.options.line_width;
    const column = chained_seat(emitter, bounds.head);
    const root = flat_columns(emitter, .{ .from = bounds.head, .to = bounds.position });
    const margin = chain_margin(emitter, bounds.end);
    const flat = flat_columns(
        emitter,
        .{ .from = bounds.head, .to = bounds.end + 1 },
    ) + margin;
    const spread = spread_of(emitter, bounds.head);
    const indent = emitter.options.indent_width;

    const seated_link = flat_line(emitter, .{ .from = bounds.position, .to = bounds.end + 1 }) and
        !linked_braced(emitter, .{ .from = bounds.position, .to = bounds.end }) and
        column + indent + flat_columns(
            emitter,
            .{ .from = bounds.position, .to = bounds.end + 1 },
        ) <= line_width;

    const from = emitter.tokens[bounds.head].offset;
    const to = emitter.tokens[bounds.end].end();

    const written = body.parted_by(emitter, .{ .from = from, .to = to }) == 0 or
        linked_over(emitter, .{ .end = bounds.end, .head = bounds.head }) or
        seated_link;

    const steady = spread + root <= line_width and spread + flat > line_width;
    const seated = heads_line(emitter, bounds.head) or
        lined_of(emitter, bounds.head) <= line_width or steady;
    const rooted_head = bounds.position > bounds.head + 1 or
        emitter.tokens[bounds.head].kind == .string;
    const admitted = seated and rooted_head and written and
        column + root + margin <= line_width;

    return .{ admitted, column + flat > line_width };
}

fn chained_over_flat(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) bool {
    assert(bounds.head <= bounds.end);
    assert(bounds.end < emitter.count);

    const column = chained_seat(emitter, bounds.head);
    const flat = flat_columns(emitter, .{ .from = bounds.head, .to = bounds.end + 1 });
    const overflowing = column + flat > emitter.options.line_width;
    const point = hug_point(emitter, .{ .end = bounds.end, .head = bounds.head }, overflowing);
    const first = linked_first(emitter, .{ .end = bounds.end, .head = bounds.head });
    const reached = column + flat_columns(emitter, .{ .from = bounds.head, .to = first });
    const count = chain_tries(emitter, .{ .end = bounds.end, .head = bounds.head });
    const tries = flat_columns(emitter, .{ .from = bounds.head, .to = point }) + count;
    const tried = tries > 0;
    const lined = linked_over(emitter, .{ .end = bounds.end, .head = bounds.head }) and tried;

    if (reached > emitter.options.line_width) return false;

    if (lined) return true;
    if (linked_over(emitter, .{ .end = bounds.end, .head = bounds.head })) return false;
    return tried;
}

fn root_lined_step(emitter: *const Emitter, probe: *Probe, answer: ?bool) join.Step {
    assert(probe.kind == .root_lined);
    assert(probe.open <= probe.point);
    if (probe.stage == 0) assert(answer == null);

    if (answer) |found| {
        if (found) return .{ .done = true };

        if (probe.stage == 1) {
            probe.stage = 2;

            return .{ .call = .{ .probe = probe_of(.block, .{ .open = probe.scan, .point = 0 }) } };
        }

        probe.scan += 1;
    } else {
        probe.scan = probe.open;
    }

    return root_lined_scan(emitter, probe);
}

fn root_lined_scan(emitter: *const Emitter, probe: *Probe) join.Step {
    assert(probe.kind == .root_lined);
    assert(probe.scan >= probe.open);

    while (probe.scan < probe.point) : (probe.scan += 1) {
        if (emitter.tokens[probe.scan].kind != .block_start) continue;
        if (root_lined_parted(emitter, probe.scan)) return .{ .done = true };

        probe.stage = 1;

        return .{ .call = .{ .probe = probe_of(.literal, .{ .open = probe.scan, .point = 0 }) } };
    }

    return .{ .done = false };
}

fn root_lined_parted(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.tokens[open].kind == .block_start);

    const close = join.closing_of(emitter, open) orelse return false;
    const from = emitter.tokens[open].end();
    const to = emitter.tokens[close].offset;

    return body.parted_by(emitter, .{ .from = from, .to = to }) > 0;
}

fn initialised(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (emit.bodied(emitter, open)) return false;

    const held = emit.back_of(emitter, open) orelse return false;
    if (emit.is_dot(emitter, held)) return true;
    return valued_brace(emitter, open);
}

fn commas(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    return emitter.tokens[position].is_punctuation(.comma);
}

pub fn attribute_head(emitter: *const Emitter) ?u32 {
    assert(emitter.depth <= brace.nest_depth_max);

    for (emitter.nest[0..emitter.depth]) |frame| {
        if (!frame.kind.eql(.{ .punctuation = .bracket_open })) continue;

        assert(frame.open < emitter.count);

        if (hashed(emitter, frame.open)) return frame.open;
    }

    return null;
}

fn hashed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const held = emit.back_of(emitter, open) orelse return false;

    assert(held < open);

    if (text_is(emitter, held, "#")) return true;
    if (text_is(emitter, held, "#!")) return true;
    if (!text_is(emitter, held, "!")) return false;

    const hash = emit.back_of(emitter, held) orelse return false;
    return text_is(emitter, hash, "#");
}

pub fn literal(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return probed(emitter, probe_of(.literal, .{ .open = open, .point = 0 }));
}

fn literal_tail(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (commented_value(emitter, open)) return false;
    if (attribute_head(emitter) != null) return false;

    const close = emit.closing(emitter, open) orelse return false;
    const lead = emit.ahead_of(emitter, open) orelse return false;
    if (lead == close) return false;

    const tail = emit.back_of(emitter, close) orelse lead;
    const from = emitter.tokens[lead].offset;
    const to = emitter.tokens[tail].end();
    if (body.parted_by(emitter, .{ .from = from, .to = to }) > 0) return false;

    if (emitter.policy.printed_gaps) {
        return flat_columns(emitter, .{ .from = lead, .to = tail + 1 }) > 0;
    }

    return walk.columns(emitter.source, .{ .from = from, .to = to }) > 0;
}

fn braced_line(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return probed(emitter, probe_of(.braced_line, .{ .open = position, .point = 0 }));
}

fn braced_head(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (core.memo_option(emitter, .braced_head, position)) |hit| return hit.value;

    const held = braced_head_scanned(emitter, position);

    core.memo_store_option(emitter, .braced_head, position, held);

    return held;
}

fn braced_head_scanned(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    var depth: u32 = 0;
    var scan = position;

    for (0..core.type_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const from = emitter.tokens[held].end();
        const to = emitter.tokens[scan].offset;

        assert(held < scan);

        if (body.parted_by(emitter, .{ .from = from, .to = to }) > 0) return null;

        const kind = emitter.tokens[held].kind;
        const closes = walk.is_close(kind) or kind == .block_end;
        const opens = bind.bracket_opens(emitter, held);
        const headed = kind == .block_start and depth == 0;
        if (headed) return held;

        if (closes) {
            depth += 1;
        } else if (opens) {
            if (depth > 0) depth -= 1;
        } else {}

        scan = held;
    }

    return null;
}

pub fn branched(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return probed(emitter, probe_of(.branched, .{ .open = open, .point = 0 }));
}

fn branched_over(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const end = branch_end(emitter, head) orelse return false;
    const from = emitter.tokens[head].offset;
    const to = emitter.tokens[end].end();

    assert(end > head);

    if (body.parted_by(emitter, .{ .from = from, .to = to }) > 0) return false;
    return walk.columns(emitter.source, .{ .from = from, .to = to }) > 0;
}

fn branch_end(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = head;

    for (0..core.type_scan_max) |_| {
        const open = branch_brace(emitter, scan) orelse return null;
        const close = emit.closing(emitter, open) orelse return null;
        const ahead = emit.ahead_of(emitter, close) orelse return close;

        assert(open > scan);

        if (!text_is(emitter, ahead, "else")) return close;

        scan = ahead;
    }

    return null;
}

fn branch_brace(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var scan = position;

    for (0..core.type_scan_max) |_| {
        const held = bracket_after(emitter, scan) orelse return null;
        const back = emit.back_of(emitter, held);
        const opened = if (back) |found| line.word_is(emitter, found, branch_openers) else false;

        assert(held > scan);

        if (!opened) return held;

        scan = emit.closing(emitter, held) orelse return null;
    }

    return null;
}

fn bracket_after(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = position;

    for (0..core.type_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;
        const opens = bind.bracket_opens(emitter, held);
        const closes = walk.is_close(kind) or kind == .block_end;

        assert(held > scan);

        if (depth == 0) {
            if (kind == .block_start) return held;
        }

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) return null;

            depth -= 1;
        } else {}

        scan = held;
    }

    return null;
}

fn commented_value(emitter: *const Emitter, value: u32) bool {
    assert(value < emitter.count);

    var commented = false;
    var scan = value;

    for (0..core.type_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];
        const kind = token.kind;
        const stopped = line.word_is(emitter, held, comment_stops);
        const bracketed = walk.is_open(kind) or walk.is_close(kind);
        const blocked = kind == .block_end or kind == .block_start;
        const separated = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
        const bounded = bracketed or blocked or separated;

        assert(held < scan);

        if (kind == .comment) {
            commented = true;
        } else if (stopped) {
            return commented;
        } else if (bounded) {
            return false;
        } else {}

        scan = held;
    }

    return false;
}

pub fn listed(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (core.lined_found(emitter, open)) |answer| {
        return if (answer == core.memo_none) null else answer;
    }

    const frame = listing_frame(emitter, open);
    const point = join.point_of(join.evaluated(emitter, &frame));

    core.lined_store(emitter, .{ .answer = point orelse core.memo_none, .position = open });

    return point;
}

pub fn listing_frame(emitter: *const Emitter, open: u32) join.Frame {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return .{ .listing = .{
        .close = open,
        .open = open,
        .shut = open,
        .target = open,
        .defined = false,
        .phase = .start,
    } };
}

pub fn listing_step(emitter: *const Emitter, listing: *Listing, answer: ?bool) join.Step {
    assert(listing.open < emitter.count);
    assert(listing.target < emitter.count);
    if (answer == null) assert(listing.phase != .braced);

    const braced = answer orelse return listing_start(emitter, listing);

    if (listing.phase == .hugged) {
        const target = listing.target;
        const tail_hugged = !braced and hugged_tail(emitter, target);
        if (tail_hugged) return listing_found(emitter, listing, .{ .opened = target });
        return listing_found(
            emitter,
            listing,
            .{ .opened = listed_measured(emitter, .{ .close = listing.shut, .open = target }) },
        );
    }

    assert(listing.phase == .braced);

    return listing_braced(emitter, listing, braced);
}

fn listing_start(emitter: *const Emitter, listing: *Listing) join.Step {
    assert(listing.phase != .braced);
    assert(listing.phase != .hugged);

    if (listing.phase == .start) {
        const open = listing.open;
        const close = join.closing_of(emitter, open) orelse return .{ .found = null };

        assert(open < close);

        if (!listed_admitted(emitter, .{ .close = close, .open = open })) return .{ .found = null };

        listing.close = close;
        listing.shut = close;
        listing.defined = defined(emitter, open);

        if (listing.defined) {
            const target, const shut = returned_target(emitter, close) orelse
                return listing_found(emitter, listing, .{ .opened = null });

            listing.target = target;
            listing.shut = shut;
        }
    }

    listing.phase = .braced;

    return .{ .call = .{ .probe = probe_of(
        .braced_line,
        .{ .open = listing.target, .point = 0 },
    ) } };
}

fn listing_braced(emitter: *const Emitter, listing: *Listing, braced: bool) join.Step {
    assert(listing.phase == .braced);
    assert(listing.target < listing.shut);

    const target = listing.target;
    const shut = listing.shut;

    if (braced) return listing_found(emitter, listing, .{ .opened = null });

    if (commented_value(emitter, target)) {
        return listing_found(emitter, listing, .{ .opened = null });
    }
    if (tupled_sole(emitter, .{ .close = shut, .open = target })) {
        return listing_found(emitter, listing, .{ .opened = null });
    }

    if (returned_over(emitter, .{ .close = shut, .open = target })) |opened| {
        return listing_found(emitter, listing, .{ .opened = opened });
    }

    if (branched_last(emitter, .{ .close = shut, .open = target })) {
        return listing_found(emitter, listing, .{ .opened = target });
    }

    if (listed_lined(emitter, .{ .close = shut, .open = target })) {
        return listing_found(emitter, listing, .{ .opened = target });
    }

    return listing_found(
        emitter,
        listing,
        .{ .opened = listed_measured(emitter, .{ .close = shut, .open = target }) },
    );
}

fn listing_found(
    emitter: *const Emitter,
    listing: *const Listing,
    outcome: struct { opened: ?u32 },
) join.Step {
    assert(listing.open < listing.close);
    assert(listing.close < emitter.count);
    if (outcome.opened) |held| assert(held < emitter.count);

    if (!listing.defined) return .{ .found = outcome.opened };
    if (outcome.opened != null) return .{ .found = listing.open };

    return .{ .found = null };
}

fn listed_admitted(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (core.memo_pair_flag(emitter, .listed_admitted, pair)) |answer| return answer;

    const held = listed_admitted_scanned(emitter, pair);

    core.memo_store_pair_flag(emitter, .listed_admitted, pair, held);

    return held;
}

fn listed_admitted_scanned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (sole.listed(emitter, pair.close)) return true;
    return false;
}

pub fn returned_parted(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open, const shut = returned_target(emitter, close) orelse return false;

    const root: join.Frame = .{ .listing = .{
        .close = shut,
        .open = open,
        .shut = shut,
        .target = open,
        .defined = false,
        .phase = .open,
    } };

    return join.point_of(join.evaluated(emitter, &root)) != null;
}

fn returned_target(emitter: *const Emitter, close: u32) ?struct { u32, u32 } {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const arrow = emit.ahead_of(emitter, close) orelse return null;
    if (!text_is(emitter, arrow, "->")) return null;

    const open = emit.ahead_of(emitter, arrow) orelse return null;
    if (!walk.is_open(emitter.tokens[open].kind)) return null;

    const shut = join.closing_of(emitter, open) orelse return null;

    assert(open < shut);

    if (!listed_admitted(emitter, .{ .close = shut, .open = open })) return null;

    assert(!defined(emitter, open));

    return .{ open, shut };
}

fn listed_measured(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const held = sole_call(emitter, pair.open);
    const stop = join.closing_of(emitter, held) orelse return null;
    const from = emitter.tokens[held].end();
    const to = emitter.tokens[stop].offset;
    const rooted_close = listed_rooted(emitter, pair.close);
    const tailed = tailed_close(emitter, .{ .ends = stop, .measured = held });
    const mixed = held == pair.open and comma_mixed(emitter, pair);

    if (mixed) {
        if (comma_commented(emitter, pair)) return held;
    } else {
        if (body.parted_by(emitter, .{ .from = from, .to = to }) > 0) return null;
    }

    const measured_flat = mixed or emitter.policy.printed_gaps;

    const spelled = if (measured_flat)
        flat_columns(emitter, .{ .from = held + 1, .to = stop })
    else
        walk.columns(emitter.source, .{ .from = from, .to = to });

    const width = spelled - @intFromBool(tailed);

    const extent: Listed = .{
        .close = pair.close,
        .held = held,
        .open = pair.open,
        .overflowed = false,
        .rooted = rooted_close,
        .stop = stop,
    };

    return listed_over(emitter, &extent, width);
}

pub fn listed_rooted(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);

    const ahead = emit.ahead_of(emitter, close) orelse return false;

    assert(ahead > close);

    return dotted(emitter, ahead);
}

fn listed_over(emitter: *const Emitter, extent: *const Listed, width: u32) ?u32 {
    assert(extent.open < extent.close);
    assert(extent.stop < emitter.count);

    const bound = bound_patterned(emitter, extent.open) and
        bound_fits(emitter, .{ .close = extent.close, .open = extent.open });

    const patterned = bound or arm_patterned(emitter, extent.close);
    const budget = if (patterned) emitter.options.line_width else 0;

    if (width <= budget) {
        if (!listed_broken(emitter, .{ .close = extent.close, .open = extent.open })) return null;
    }

    if (lambda_soled(emitter, .{ .close = extent.close, .open = extent.open })) return null;

    if (extent.overflowed) return extent.held;
    if (elemental_list(emitter, .{ .close = extent.stop, .open = extent.held })) return extent.held;

    if (lambda_listed(emitter, .{ .close = extent.close, .open = extent.open })) return extent.held;
    if (lambda_headed(emitter, .{ .close = extent.close, .open = extent.open })) return extent.held;

    if (stringed_wide(
        emitter,
        .{ .close = extent.close, .open = extent.open },
        extent.rooted,
    )) return extent.held;

    return null;
}

pub fn defined(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (core.memo_flag(emitter, .defined, open)) |answer| return answer;

    const held = defined_scanned(emitter, open);

    core.memo_store_flag(emitter, .defined, open, held);

    return held;
}

fn defined_scanned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const held = emit.back_of(emitter, open);
    const arrowed = if (held) |found| text_is(emitter, found, "->") else false;
    const returned = arrowed or return_nested(emitter, open);
    if (returned) return false;
    return line.worded_head(emitter, open, &.{});
}

fn return_nested(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    var scan = open;

    for (0..core.type_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const kind = emitter.tokens[held].kind;

        assert(held < scan);

        if (text_is(emitter, held, "->")) return scan != open;

        if (walk.is_close(kind)) {
            scan = emitter.brackets.open_of(held) orelse return false;

            continue;
        }

        const typed = kind == .identifier or line.word_is(emitter, held, nested_types);
        if (!typed) return false;

        scan = held;
    }

    return false;
}

fn tupled_sole(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (core.memo_pair_flag(emitter, .tupled_sole, pair)) |answer| return answer;

    const held = tupled_sole_scanned(emitter, pair);

    core.memo_store_pair_flag(emitter, .tupled_sole, pair, held);

    return held;
}

fn tupled_sole_scanned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (listed_count(emitter, pair) != 1) return false;
    return tupled_define(emitter, pair.open);
}

fn tupled_define(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const held = emit.back_of(emitter, open) orelse return false;
    if (emitter.tokens[held].kind != .identifier) return false;
    if (line.worded_head(emitter, open, tuple_words)) return true;

    var level = emitter.depth;

    while (level > 0) {
        level -= 1;

        const frame = emitter.nest[level];

        if (frame.kind == .block_start) {
            if (frame.open >= open) return false;
            return line.worded_head(emitter, frame.open, tuple_words);
        }
    }

    return false;
}

fn listed_count(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (core.memo_pair_count(emitter, .listed_count, pair)) |answer| return answer;

    const held = listed_count_scanned(emitter, pair);

    core.memo_store_pair_count(emitter, .listed_count, pair, held);

    return held;
}

fn listed_count_scanned(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var held: u32 = 1;
    var lambda = false;
    var prior: ?u32 = null;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const kind = token.kind;
        const opens = operand_opens(emitter, prior);
        const barring = depth == 0 and text_is(emitter, scan, "|");
        const toggles = barring and (lambda or opens);
        const separates = depth == 0 and !lambda and token.is_punctuation(.comma);

        if (toggles) {
            lambda = !lambda;
        } else if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else {}

        if (separates) {
            if (listed_count_counts(emitter, .{ .close = pair.close, .comma = scan })) held += 1;
        }

        if (token.length > 0) prior = scan;
    }

    assert(held <= pair.close - pair.open);

    return held;
}

fn listed_count_counts(emitter: *const Emitter, bounds: struct { close: u32, comma: u32 }) bool {
    assert(bounds.comma < bounds.close);
    assert(commas(emitter, bounds.comma));

    if (emit.ahead_of(emitter, bounds.comma) == bounds.close) return false;
    return join.angle_head(emitter, bounds.comma) == null;
}

pub fn statement_word(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    if (core.memo_option(emitter, .statement_word, position)) |hit| return hit.value;

    const held = statement_word_scanned(emitter, position);

    core.memo_store_option(emitter, .statement_word, position, held);

    return held;
}

fn statement_word_scanned(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    var head = edge.statement_head(emitter, position) orelse return null;

    for (0..core.type_scan_max) |_| {
        assert(head < emitter.count);

        const commented = emitter.tokens[head].kind == .comment;
        const skipped = if (commented) head else attribute_closed(emitter, head) orelse return head;

        head = emit.ahead_of(emitter, skipped) orelse return null;
    }

    return null;
}

fn attribute_closed(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);

    if (!text_is(emitter, head, "#")) return null;

    var open = emit.ahead_of(emitter, head) orelse return null;

    if (emitter.tokens[open].is_punctuation(.bang)) {
        open = emit.ahead_of(emitter, open) orelse return null;
    }

    if (!emitter.tokens[open].is_punctuation(.bracket_open)) return null;
    return join.closing_of(emitter, open);
}

pub fn returned_over(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const head = statement_word(emitter, pair.open) orelse return null;
    if (head >= pair.open) return null;
    if (!line.word_is(emitter, head, return_words)) return null;
    if (element_count(emitter, pair) != 1) return null;

    if (operand_of(emitter, pair.open)) |lead| {
        if (line.word_is(emitter, lead, lambda_leads)) return null;
    }

    const end = statement_close(emitter, pair.close);
    const flat = measure.printed_indent(emitter, head) +
        flat_columns(emitter, .{ .from = head, .to = end + 1 });

    assert(end >= pair.close);

    if (sole_called(emitter, pair.open)) {
        if (flat + return_room <= emitter.options.line_width) return null;
        return sole_call(emitter, pair.open);
    }

    if (operand_of(emitter, pair.open)) |lead| {
        if (measure.sole_method_called(emitter, lead)) {
            return if (flat > emitter.options.line_width) pair.open else null;
        }
    }

    return if (flat + return_room > emitter.options.line_width) pair.open else null;
}

fn sole_called(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    var scan = operand_of(emitter, open) orelse return false;

    for (0..core.type_scan_max) |_| {
        const token = emitter.tokens[scan];

        assert(scan > open);

        if (token.is_punctuation(.paren_open)) return true;

        const worded = token.kind == .identifier or token.kind == .keyword;

        if (!worded) {
            const glued = text_is(emitter, scan, "::") or text_is(emitter, scan, "!");
            if (!glued) return false;
        }

        scan = emit.ahead_of(emitter, scan) orelse return false;
    }

    return false;
}

pub fn statement_close(emitter: *const Emitter, close: u32) u32 {
    assert(close < emitter.count);

    const ahead = emit.ahead_of(emitter, close) orelse return close;

    assert(ahead > close);

    if (emitter.tokens[ahead].is_punctuation(.semicolon)) return ahead;

    var scan = ahead;

    for (0..import_tail_max) |_| {
        const token = emitter.tokens[scan];
        if (token.is_punctuation(.semicolon)) return scan;

        const worded = token.kind == .identifier or token.kind == .keyword;
        const named_tail = worded or token.kind == .string;
        if (!named_tail) return close;

        scan = emit.ahead_of(emitter, scan) orelse return close;
    }

    return close;
}

fn branched_last(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (core.memo_pair_flag(emitter, .branched_last, pair)) |answer| return answer;

    const held = branched_last_scanned(emitter, pair);

    core.memo_store_pair_flag(emitter, .branched_last, pair, held);

    return held;
}

fn branched_last_scanned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (element_count(emitter, pair) < 2) return false;

    const tail = listed_last(emitter, pair) orelse return false;
    if (!line.word_is(emitter, tail, branch_last_words)) return false;

    const stop = emit.back_of(emitter, pair.close) orelse return false;
    if (stop <= tail) return false;
    if (!text_is(emitter, tail, "if")) return true;
    if (!elsed(emitter, .{ .from = tail, .stop = stop })) return true;
    return flat_columns(emitter, .{ .from = tail, .to = stop + 1 }) > 0;
}

fn elsed(emitter: *const Emitter, bounds: struct { from: u32, stop: u32 }) bool {
    assert(bounds.from <= bounds.stop);
    assert(bounds.stop < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.from;

    while (scan <= bounds.stop) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (text_is(emitter, scan, "else")) return true;
        } else {}
    }

    return false;
}

fn listed_lined(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const tail = listed_last(emitter, pair) orelse return false;
    var scan = pair.open + 1;

    assert(tail < pair.close);

    while (scan < tail) : (scan += 1) {
        const bytes = emitter.tokens[scan].text(emitter.source);
        if (std.mem.findScalar(u8, bytes, '\n') != null) return true;
    }

    return false;
}

pub fn listed_last(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var barred = false;
    var depth: u32 = 0;
    var head = emit.ahead_of(emitter, pair.open) orelse return null;
    if (head >= pair.close) return null;

    var scan = head;

    for (0..core.type_scan_max) |_| {
        if (scan >= pair.close) return head;

        const kind = emitter.tokens[scan].kind;
        const barring = depth == 0 and text_is(emitter, scan, "|");
        const separates = depth == 0 and !barred and kind.eql(.{ .punctuation = .comma });

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (barring) {
            barred = !barred;
        } else {}

        if (separates) {
            const next = emit.ahead_of(emitter, scan) orelse return null;
            if (next >= pair.close) return head;

            head = next;
        }

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return null;
}

fn hugged_call(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const close = join.closing_of(emitter, open) orelse return false;
    const point = hugged_point(emitter, .{ .close = close, .open = open }) orelse return false;

    assert(point > open + 1);

    return flat_columns(emitter, .{ .from = open + 1, .to = point }) <= join.lambda_room(
        emitter,
        .{ .brace_position = point - 1, .open = open },
    );
}

fn hugged_tail(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (commented_value(emitter, open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const point = hugged_point(emitter, .{ .close = close, .open = open }) orelse return false;

    assert(point > open + 1);

    const flat = flat_columns(emitter, .{ .from = open + 1, .to = point });
    if (flat <= join.lambda_room(
        emitter,
        .{ .brace_position = point - 1, .open = open },
    )) return false;
    return true;
}

fn hugged_point(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const tail = emit.back_of(emitter, pair.close) orelse return null;
    if (tail <= pair.open) return null;

    const bracketed = emitter.policy.chain_simples and
        emitter.tokens[tail].is_punctuation(.bracket_close);

    const hugging = emitter.tokens[tail].kind == .block_end or bracketed;
    if (!hugging) return null;

    const curly = emitter.brackets.open_of(tail) orelse return null;
    if (curly <= pair.open) return null;

    const head = hugged_head(emitter, .{ .curly = curly, .open = pair.open }) orelse return null;
    const behind = emit.back_of(emitter, head) orelse return null;
    const separated = behind == pair.open or emitter.tokens[behind].is_punctuation(.comma);
    if (!separated) return null;
    assert(curly + 1 < std.math.maxInt(u32));

    return curly + 1;
}

fn hugged_head(emitter: *const Emitter, bounds: struct { curly: u32, open: u32 }) ?u32 {
    assert(bounds.open < bounds.curly);
    assert(bounds.curly < emitter.count);

    var head = bounds.curly;
    const before = emit.back_of(emitter, bounds.curly) orelse return bounds.curly;
    if (before <= bounds.open) return bounds.curly;
    if (line.word_is(emitter, before, hug_heads)) return before;

    if (text_is(emitter, before, "||")) {
        head = before;
    } else if (text_is(emitter, before, "|")) {
        head = hugged_head_bar(emitter, .{ .bar = before, .open = bounds.open }) orelse return null;
    } else {
        return bounds.curly;
    }

    assert(head < bounds.curly);

    const found = emit.back_of(emitter, head) orelse return head;
    if (found <= bounds.open) return head;
    if (text_is(emitter, found, "move")) return found;
    return head;
}

fn hugged_head_bar(emitter: *const Emitter, bounds: struct { bar: u32, open: u32 }) ?u32 {
    assert(bounds.open < bounds.bar);
    assert(bounds.bar < emitter.count);

    var scan = emit.back_of(emitter, bounds.bar) orelse return null;

    for (0..core.type_scan_max) |_| {
        if (scan <= bounds.open) return null;
        if (text_is(emitter, scan, "|")) return scan;

        scan = emit.back_of(emitter, scan) orelse return null;
    }

    return null;
}

fn lambda_listed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (emitter.tokens[pair.open].kind == .block_start) return false;
    if (element_count(emitter, pair) < 2) return false;
    if (hugged_call(emitter, pair.open)) return false;

    const head = listed_last(emitter, pair) orelse return false;
    if (!line.word_is(emitter, head, lambda_heads)) return false;

    var scan = head;

    while (scan < pair.close) : (scan += 1) {
        if (spans_wide(emitter, scan)) return false;
        if (dotted(emitter, scan)) return false;
    }

    return true;
}

fn lambda_headed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (emitter.tokens[pair.open].kind == .block_start) return false;

    const lead = emit.ahead_of(emitter, pair.open) orelse return false;
    if (lead >= pair.close) return false;
    return line.word_is(emitter, lead, lambda_heads);
}

fn lambda_soled(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (listed_count(emitter, pair) > 1) return false;
    if (!lambda_headed(emitter, pair)) return false;

    return !elemental_list(emitter, pair);
}

fn listed_broken(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (element_count(emitter, pair) < 2) return false;
    if (hugged_point(emitter, pair) != null) return false;

    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        if (spans_wide(emitter, scan)) return true;
    }

    return false;
}

fn spans_wide(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const kind = emitter.tokens[open].kind;
    const opens = walk.is_open(kind) or kind == .block_start;
    if (!opens) return false;

    const close = join.closing_of(emitter, open) orelse return false;

    assert(open < close);

    if (kind == .block_start) return spans_wide_brace(emitter, .{ .close = close, .open = open });

    const admitted = sole.listed(emitter, close);
    if (!admitted) return false;

    const held = sole_call(emitter, open);
    const stop = join.closing_of(emitter, held) orelse return false;
    const from = emitter.tokens[held].end();
    const to = emitter.tokens[stop].offset;

    const columns = if (emitter.policy.printed_gaps)
        flat_columns(emitter, .{ .from = held + 1, .to = stop })
    else
        walk.columns(emitter.source, .{ .from = from, .to = to });

    if (columns <= 0) return false;
    return elemental_list(emitter, .{ .close = stop, .open = held });
}

fn spans_wide_brace(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(emitter.tokens[pair.open].kind == .block_start);

    if (!valued_brace(emitter, pair.open)) return false;

    const lead = emit.ahead_of(emitter, pair.open) orelse return false;
    const tail = emit.back_of(emitter, pair.close) orelse return false;
    const inside = lead <= tail;
    const from = if (inside) emitter.tokens[lead].offset else emitter.tokens[pair.open].end();
    const to = if (inside) emitter.tokens[tail].end() else emitter.tokens[pair.close].offset;
    if (emitter.policy.printed_gaps) {
        const columns = if (inside)
            flat_columns(emitter, .{ .from = lead, .to = tail + 1 })
        else
            0;

        return columns > 0;
    }

    const span: walk.Bounds = .{ .from = from, .to = to };

    return walk.columns(emitter.source, span) > 0;
}

fn stringed_wide(emitter: *const Emitter, pair: core.Pair, rooted_close: bool) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (rooted_close) return false;
    if (linked_bracket(emitter, pair.open)) return false;

    const lead = emit.ahead_of(emitter, pair.open) orelse return false;
    if (lead >= pair.close) return false;
    if (emitter.tokens[lead].kind != .string) return false;

    if (!measure.string_sole_argument(emitter, .{ .close = pair.close, .lead = lead })) {
        return false;
    }

    const head = statement_word(emitter, pair.open) orelse return false;
    const end = statement_close(emitter, pair.close);
    const under = emitter.printed * emitter.options.indent_width;
    const lined = emitter.line_first > head and emitter.line_first < pair.open;

    if (lined) {
        const after = emit.ahead_of(emitter, pair.close) orelse pair.close;
        const tail = if (emitter.tokens[after].is_punctuation(.comma)) after else pair.close;
        const spelled = flat_columns(emitter, .{ .from = emitter.line_first, .to = tail + 1 });

        return under + spelled > emitter.options.line_width;
    }

    if (assigned_value(emitter, .{ .head = head, .stop = pair.open })) |value| {
        const indent = measure.printed_indent(emitter, head) + emitter.options.indent_width;
        const flat = indent + flat_columns(emitter, .{ .from = value, .to = end + 1 });
        if (flat <= emitter.options.line_width) return false;
    }

    return under + flat_columns(
        emitter,
        .{ .from = head, .to = end + 1 },
    ) > emitter.options.line_width;
}

pub fn assigned_value(emitter: *const Emitter, extent: core.Extent) ?u32 {
    assert(extent.head < emitter.count);
    assert(extent.stop < emitter.count);

    var depth: u32 = 0;
    var scan = extent.head;

    while (scan < extent.stop) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (text_is(emitter, scan, "=")) return emit.ahead_of(emitter, scan);
        } else {}
    }

    return null;
}

fn comma_mixed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const lead = emit.ahead_of(emitter, pair.open) orelse return false;
    if (lead >= pair.close) return false;
    if (body.parts_at(emitter, .{ .position = lead, .previous = pair.open })) return false;

    var walker = list_commas(emitter, pair);

    for (pair.open + 1..pair.close) |_| {
        const comma = walker.step(emitter) orelse break;
        const ahead = emit.ahead_of(emitter, comma) orelse continue;
        if (body.parts_at(emitter, .{ .position = ahead, .previous = comma })) return true;
    }

    return false;
}

fn comma_commented(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var walker = list_commas(emitter, pair);

    for (pair.open + 1..pair.close) |_| {
        const comma = walker.step(emitter) orelse break;
        const ahead = emit.ahead_of(emitter, comma) orelse continue;
        const token = emitter.tokens[ahead];
        if (token.kind != .comment) continue;
        if (std.mem.startsWith(u8, token.text(emitter.source), "//")) return true;
    }

    return false;
}

fn list_commas(emitter: *const Emitter, pair: core.Pair) ListCommas {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    return .{
        .close = pair.close,
        .depth = 0,
        .lambda = false,
        .prior = null,
        .scan = pair.open + 1,
    };
}

fn tailed_close(emitter: *const Emitter, bounds: struct { ends: u32, measured: u32 }) bool {
    assert(bounds.ends < emitter.count);
    assert(bounds.measured < emitter.count);

    const tail = emit.back_of(emitter, bounds.ends) orelse return false;
    if (tail <= bounds.measured) return false;
    return emitter.tokens[tail].is_punctuation(.comma);
}

pub fn bound_patterned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token_open = emitter.tokens[open];
    const grouped = token_open.is_punctuation(.paren_open) or
        token_open.is_punctuation(.bracket_open);

    if (!grouped) return false;
    if (bound_typed(emitter, open)) return true;

    var outer = open;
    var scan = open;

    for (0..core.type_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const token = emitter.tokens[held];

        assert(held < scan);

        if (token.kind == .block_start) return false;
        if (token.kind == .block_end) return false;

        if (walk.is_close(token.kind)) {
            scan = emitter.brackets.open_of(held) orelse return false;

            continue;
        }

        if (walk.is_open(token.kind)) {
            if (bound_typed(emitter, held)) return true;

            outer = held;
        } else {
            if (text_is(emitter, held, "let")) return true;

            if (text_is(emitter, held, "for")) {
                const close = join.closing_of(emitter, outer) orelse return false;
                const after = emit.ahead_of(emitter, close) orelse return false;

                return text_is(emitter, after, "in");
            }

            if (text_is(emitter, held, "|")) {
                return operand_opens(emitter, emit.back_of(emitter, held));
            }

            if (bound_stops(emitter, held)) return false;
        }

        scan = held;
    }

    return false;
}

fn bound_fits(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const flat = flat_columns(
        emitter,
        .{ .from = pair.open, .to = pair.close + 1 },
    ) + bound_tail(emitter, pair.close);
    return spread_of(emitter, pair.open) + flat <= emitter.options.line_width;
}

fn bound_tail(emitter: *const Emitter, close: u32) u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var tail: u32 = 0;
    var scan = close;

    for (0..core.type_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return tail;
        const token = emitter.tokens[held];

        if (walk.is_close(token.kind)) {
            tail += 1;
            scan = held;

            continue;
        }

        if (text_is(emitter, held, "=")) {
            assert(tail + 2 <= emitter.count);

            return tail + 2;
        }

        if (text_is(emitter, held, "in")) {
            assert(tail + 3 <= emitter.count);

            return tail + 3;
        }

        if (token.is_punctuation(.colon)) {
            assert(tail + 1 <= emitter.count);

            return tail + 1;
        }

        if (!text_is(emitter, held, "|")) return tail;

        const after = emit.ahead_of(emitter, held) orelse {
            assert(tail + 1 <= emitter.count);

            return tail + 1;
        };
        const braced = emitter.tokens[after].kind == .block_start;

        assert(tail + 1 + @as(u32, if (braced) 2 else 1) <= emitter.count);

        return tail + 1 + @as(u32, if (braced) 2 else 1);
    }

    return tail;
}

fn bound_typed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = join.closing_of(emitter, open) orelse return false;
    const after = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[after].is_punctuation(.colon)) return false;

    const before = emit.back_of(emitter, open) orelse return false;
    const token = emitter.tokens[before];
    if (token.is_punctuation(.paren_open)) return true;
    if (token.is_punctuation(.comma)) return true;
    return text_is(emitter, before, "|");
}

fn bound_stops(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const token = emitter.tokens[position];
    if (token.is_punctuation(.semicolon)) return true;
    if (token.is_punctuation(.colon)) return true;
    if (token.is_punctuation(.assign)) return true;
    if (text_is(emitter, position, "=")) return true;
    if (text_is(emitter, position, "=>")) return true;
    if (text_is(emitter, position, "in")) return true;
    return text_is(emitter, position, "return");
}

pub fn arm_patterned(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);

    if (emitter.brackets.open_of(close)) |open| {
        if (guard_behind(emitter, open)) return false;
    }

    var depth: u32 = 0;
    var scan = close;

    for (0..core.type_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return false;
        const kind = emitter.tokens[held].kind;
        const opens = bind.bracket_opens(emitter, held);
        const closes = walk.is_close(kind) or kind == .block_end;

        assert(held > scan);

        if (opens) {
            depth += 1;
        } else if (closes) {
            if (depth == 0) {
                if (kind == .block_end) return false;
            } else {
                depth -= 1;
            }
        } else if (depth == 0) {
            if (text_is(emitter, held, "=>")) return true;
            if (separating(emitter, held)) return false;
        } else {}

        scan = held;
    }

    return false;
}

fn guard_behind(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    var depth: u32 = 0;
    var scan = open;

    for (0..core.type_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return false;
        const kind = emitter.tokens[held].kind;
        const closes = walk.is_close(kind) or kind == .block_end;
        const opens = bind.bracket_opens(emitter, held);

        assert(held < scan);

        if (closes) {
            depth += 1;
        } else if (opens) {
            if (depth == 0) {
                if (kind == .block_start) return false;
            } else {
                depth -= 1;
            }
        } else if (depth == 0) {
            if (text_is(emitter, held, "if")) return true;
            if (text_is(emitter, held, "=>")) return false;
            if (separating(emitter, held)) return false;
        } else {}

        scan = held;
    }

    return false;
}

fn separating(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const token = emitter.tokens[position];
    if (token.is_punctuation(.comma)) return true;
    return token.is_punctuation(.semicolon);
}

pub fn element_count(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (core.memo_pair_count(emitter, .element_count, pair)) |answer| return answer;

    const held = element_count_scanned(emitter, pair);

    core.memo_store_pair_count(emitter, .element_count, pair, held);

    return held;
}

fn element_count_scanned(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < emitter.count);
    assert(pair.close <= emitter.count);

    var elements: u32 = 1;
    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) {
        if (tmpl.template_body(emitter, scan)) |end| {
            assert(end >= scan);

            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const opens = walk.is_open(kind) or kind == .block_start;
        const closes = walk.is_close(kind) or kind == .block_end;
        const separates = depth == 0 and emitter.tokens[scan].is_punctuation(.comma);

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (separates) {
            const typed = emitter.policy.chain_simples and emitter.brackets.angles_at(scan) > 0;
            const counted = !typed;

            if (counted) {
                if (emit.ahead_of(emitter, scan) != pair.close) elements += 1;
            }
        } else {}

        scan += 1;
    }

    assert(elements >= 1);

    return elements;
}

pub fn elemental_list(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const patterned = elemental_patterned(emitter, pair);
    var depth: u32 = 0;
    var elements: u32 = 1;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];

        if (token.kind == .comment) {
            return false;
        }

        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;

            continue;
        }

        if (closes) {
            depth -|= 1;

            continue;
        }

        if (depth > 0) continue;

        if (text_is(emitter, scan, "|")) {
            if (patterned) return false;
            if (lambda_bars(emitter, .{ .open = pair.open, .position = scan })) return false;
        }

        if (!token.is_punctuation(.comma)) continue;
        if (elemental_angled(emitter, .{ .comma = scan, .open = pair.open })) continue;

        if (emit.ahead_of(emitter, scan) != pair.close) elements += 1;
    }

    return elements > 1;
}

fn elemental_angled(emitter: *const Emitter, bounds: struct { comma: u32, open: u32 }) bool {
    assert(bounds.open < bounds.comma);
    assert(bounds.comma < emitter.count);

    if (emitter.brackets.angles_at(
        bounds.comma,
    ) <= emitter.brackets.angles_at(bounds.open)) return false;
    return join.angle_head(emitter, bounds.comma) != null;
}

fn elemental_patterned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (emit.ahead_of(emitter, pair.close)) |held| {
        if (text_is(emitter, held, "=>")) return true;
    }

    const bang = emit.word_before(emitter, pair.open) orelse return false;
    const name = emit.word_before(emitter, bang) orelse return false;
    if (!text_is(emitter, name, "matches")) return false;
    return ranged_list(emitter, pair);
}

fn ranged_list(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (emit.ranges(emitter, scan)) return true;
        } else {}
    }

    return false;
}

pub fn lambda_sole(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var lambda = false;
    var prior: ?u32 = null;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (text_is(emitter, scan, "|")) {
                const operand = lambda or operand_opens(emitter, prior);
                if (operand) lambda = !lambda;
            }

            const separates = token.is_punctuation(.comma) and !lambda;

            if (separates) {
                if (emit.ahead_of(emitter, scan) != pair.close) return false;
            }
        } else {}

        if (token.length > 0) prior = scan;
    }

    return true;
}

fn lambda_bars(emitter: *const Emitter, bounds: struct { open: u32, position: u32 }) bool {
    assert(bounds.open < bounds.position);
    assert(bounds.position < emitter.count);

    var lambda = false;
    var prior: ?u32 = null;

    for (bounds.open + 1..bounds.open + 1 + core.define_scan_max) |index| {
        const scan: u32 = @intCast(index);
        if (scan > bounds.position) return false;
        if (scan >= emitter.count) return false;

        const token = emitter.tokens[scan];
        const opens = operand_opens(emitter, prior);
        const toggles = text_is(emitter, scan, "|") and (lambda or opens);

        if (toggles) {
            if (scan == bounds.position) return true;

            lambda = !lambda;
        }

        if (token.length > 0) prior = scan;
    }

    return false;
}

pub fn inner_blank(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < emitter.count);

    if (emitter.depth > 0) return false;
    if (inner_documented(emitter, step.position)) return false;
    if (inner_documented(emitter, step.prior)) return false;

    if (inner_ends(emitter, step.prior)) {
        if (inner_ahead(emitter, step.position)) return true;
    }

    if (!inner_opens(emitter, step.position)) return false;
    return inner_behind(emitter, step.prior);
}

fn inner_documented(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emitter.tokens[position].kind != .comment) return false;

    const text = emitter.tokens[position].text(emitter.source);
    return std.mem.startsWith(u8, text, "//!") or std.mem.startsWith(u8, text, "/*!");
}

fn inner_ends(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.tokens[position].is_punctuation(.bracket_close)) return false;

    const open = emitter.brackets.open_of(position) orelse return false;

    assert(open < position);

    return inner_hashed(emitter, open);
}

fn inner_opens(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (text_is(emitter, position, "#!")) return true;
    if (!text_is(emitter, position, "#")) return false;

    const held = emit.ahead_of(emitter, position) orelse return false;

    assert(held > position);

    return text_is(emitter, held, "!");
}

fn inner_ahead(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    var scan = position;

    for (0..core.type_scan_max) |_| {
        assert(scan >= position);

        if (inner_opens(emitter, scan)) return true;
        if (emitter.tokens[scan].kind != .comment) return false;

        scan = emit.ahead_of(emitter, scan) orelse return false;
    }

    return false;
}

fn inner_behind(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    var scan = position;

    for (0..core.type_scan_max) |_| {
        assert(scan <= position);

        if (inner_ends(emitter, scan)) return true;
        if (emitter.tokens[scan].kind != .comment) return false;

        scan = emit.back_of(emitter, scan) orelse return false;
    }

    return false;
}

fn inner_hashed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const held = emit.back_of(emitter, open) orelse return false;

    assert(held < open);

    if (text_is(emitter, held, "#!")) return true;
    if (!text_is(emitter, held, "!")) return false;

    const hash = emit.back_of(emitter, held) orelse return false;
    return text_is(emitter, hash, "#");
}

pub fn indent_of(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    const start = opened_at(emitter, position);
    var stop = start;

    while (stop < emitter.source.len) : (stop += 1) {
        const byte = emitter.source[stop];
        const blank = byte == ' ' or byte == '\t';
        if (!blank) break;
    }

    assert(stop >= start);

    return tabbed(emitter, .{ .from = start, .to = stop });
}

fn opened_at(emitter: *const Emitter, position: u32) usize {
    assert(position < emitter.count);

    var start: usize = emitter.tokens[position].offset;

    assert(start <= emitter.source.len);

    while (start > 0) : (start -= 1) {
        if (emitter.source[start - 1] == '\n') break;
    }

    assert(start <= emitter.tokens[position].offset);

    return start;
}

fn tabbed(emitter: *const Emitter, bounds: struct { from: usize, to: usize }) u32 {
    assert(bounds.from <= bounds.to);
    assert(bounds.to <= emitter.source.len);

    var tabs: u32 = 0;

    for (emitter.source[bounds.from..bounds.to]) |byte| {
        tabs += @intFromBool(byte == '\t');
    }

    const span: walk.Bounds = .{ .from = @intCast(bounds.from), .to = @intCast(bounds.to) };
    const spelled = walk.columns(emitter.source, span);
    const returned = spelled + tabs * (emitter.options.indent_width -| 1);

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn lined_of(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    var stop: usize = emitter.tokens[position].offset;

    assert(stop <= emitter.source.len);

    while (stop < emitter.source.len) : (stop += 1) {
        if (emitter.source[stop] == '\n') break;
    }

    return tabbed(emitter, .{ .from = opened_at(emitter, position), .to = stop });
}

fn spread_of(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.tokens[position].offset <= emitter.source.len);

    const from = opened_at(emitter, position);
    return tabbed(emitter, .{ .from = from, .to = emitter.tokens[position].offset });
}

fn leading(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);

    const offset = opened_at(emitter, position);
    var held = offset;

    while (held < emitter.source.len) : (held += 1) {
        const byte = emitter.source[held];
        const blank = byte == ' ' or byte == '\t';
        if (!blank) break;
    }

    assert(held >= offset);

    return @intCast(held - offset);
}

fn heads_line(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const head = opened_at(emitter, position);
    const from = @min(emitter.tokens[position].offset, emitter.source.len);

    assert(head <= from);

    for (emitter.source[head..from]) |byte| {
        const blank = byte == ' ' or byte == '\t';
        if (!blank) return false;
    }

    return true;
}

fn head_column(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const lead = statement_word(emitter, head) orelse return null;
    if (lead >= head) return null;

    if (!text_is(emitter, lead, "return")) {
        if (assigned_value(emitter, .{ .head = lead, .stop = head }) != head) return null;
    }

    const returned =
        chained_indent(emitter, head) + flat_columns(emitter, .{ .from = lead, .to = head }) + 1;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

fn chained_at(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (assign_seated(emitter, head)) {
        const returned = chained_indent(emitter, head) + emitter.options.indent_width;

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    if (lined_of(emitter, head) > emitter.options.line_width) {
        const column = head_column(emitter, head) orelse
            chained_indent(emitter, head) + emitter.options.indent_width;

        assert(column < std.math.maxInt(u32));

        return column;
    }

    return spread_of(emitter, head);
}

fn chained_seat(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    return chained_at(emitter, head);
}

pub fn flat_columns(emitter: *const Emitter, bounds: core.Bounds) u32 {
    assert(emitter.count <= emitter.tokens.len);
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    var prior: ?u32 = null;
    var scan = bounds.from;
    var spelled: u32 = 0;

    while (scan < bounds.to) : (scan += 1) {
        if (scan >= emitter.count) break;

        const token = emitter.tokens[scan];
        if (token.length == 0) continue;
        if (token.kind == .newline) continue;

        const welded = commas(emitter, scan) and
            closes_after(emitter, .{ .scan = scan, .to = bounds.to });

        if (welded) continue;

        const gapped = if (prior) |before| flat_columns_gapped(
            emitter,
            .{ .before = before, .scan = scan },
        ) else false;

        spelled += @intFromBool(gapped) + walk.token_columns(emitter.source, token);
        prior = scan;
    }

    if (bounds.from >= bounds.to) assert(spelled == 0);

    return spelled;
}

fn flat_columns_gapped(emitter: *const Emitter, bounds: struct { before: u32, scan: u32 }) bool {
    assert(bounds.before < bounds.scan);
    assert(bounds.scan < emitter.count);

    const tight = tight_pair(emitter, .{ .before = bounds.before, .scan = bounds.scan });
    const welded = tight and
        !comment.header_semi_gap(emitter, .{ .position = bounds.scan, .previous = bounds.before });
    const apart = emitter.tokens[bounds.before].end() < emitter.tokens[bounds.scan].offset;
    const spaced = apart or printed_gap(emitter, .{ .before = bounds.before, .scan = bounds.scan });
    if (!spaced) return false;
    if (emit.is_dot(emitter, bounds.scan)) return false;
    if (emit.is_dot(emitter, bounds.before)) return false;
    return !welded;
}

fn printed_gap(emitter: *const Emitter, bounds: struct { before: u32, scan: u32 }) bool {
    assert(bounds.before < bounds.scan);
    assert(bounds.scan < emitter.count);

    if (comment.header_semi_gap(
        emitter,
        .{ .position = bounds.scan, .previous = bounds.before },
    )) return true;
    if (!emitter.policy.printed_gaps) return false;

    const spaced_before = emit.roled(emitter, bounds.before, brace.role_spaced);
    const trailing = emit.roled(emitter, bounds.scan, brace.role_spaced);
    const roled = spaced_before or trailing;

    if (roled) {
        if (!spaced_before) return true;
        if (!trailing) return true;
        return emitter.tokens[bounds.before].end() < emitter.tokens[bounds.scan].offset;
    }

    return printed_gap_keyword(emitter, .{ .before = bounds.before, .scan = bounds.scan });
}

fn printed_gap_keyword(emitter: *const Emitter, bounds: struct { before: u32, scan: u32 }) bool {
    assert(bounds.before < bounds.scan);
    assert(bounds.scan < emitter.count);

    const token = emitter.tokens[bounds.scan];
    const kind = token.kind;
    const pointed = token.is_punctuation(.colon) or token.is_punctuation(.comma);
    const punctuated = pointed or token.is_punctuation(.semicolon);

    if (walk.is_close(kind)) return false;
    if (kind == .block_end) return false;
    if (punctuated) return false;
    if (separating(emitter, bounds.before)) return true;
    if (emitter.tokens[bounds.before].kind != .keyword) return false;
    if (emit.operand_at(emitter, bounds.before)) return false;
    if (emitter.policy.keyword_gaps) return true;

    const bracketed = token.is_punctuation(.bracket_open) or token.is_punctuation(.paren_open);
    return !bracketed;
}

fn closes_after(emitter: *const Emitter, bounds: struct { scan: u32, to: u32 }) bool {
    assert(bounds.scan < emitter.count);
    assert(bounds.scan < bounds.to);

    var ahead = bounds.scan + 1;

    while (ahead < bounds.to) : (ahead += 1) {
        if (ahead >= emitter.count) break;

        const token = emitter.tokens[ahead];
        if (token.length == 0) continue;
        if (token.kind == .newline) continue;
        return walk.is_close(token.kind) or token.kind == .block_end;
    }

    return true;
}

fn tight_pair(emitter: *const Emitter, bounds: struct { before: u32, scan: u32 }) bool {
    assert(bounds.before < bounds.scan);
    assert(bounds.scan < emitter.count);

    const held = emitter.tokens[bounds.before];
    const token = emitter.tokens[bounds.scan];
    const closes = token.is_punctuation(.paren_close) or token.is_punctuation(.bracket_close);
    const opener = held.is_punctuation(.paren_open) or held.is_punctuation(.bracket_open);
    const opening = token.is_punctuation(.paren_open) or token.is_punctuation(.bracket_open);
    const worded = held.kind == .identifier or walk.is_close(held.kind);
    const callee = worded or text_is(emitter, bounds.before, "!");
    const called = opening and callee;

    return opener or closes or called;
}

fn callee_word(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    const bytes = emitter.tokens[position].text(emitter.source);
    if (walk.eql(bytes, "::")) return true;
    if (walk.eql(bytes, "!")) return true;
    if (bytes.len == 0) return false;

    for (bytes) |byte| {
        const word = std.ascii.isAlphanumeric(byte) or byte == '_';
        if (!word) return false;
    }

    return true;
}

pub fn angle_count(emitter: *const Emitter, position: u32, angle: u8) ?u32 {
    assert(position < emitter.count);
    assert(angle == '<' or angle == '>');

    const bytes = emitter.tokens[position].text(emitter.source);
    if (bytes.len == 0) return null;

    for (bytes) |byte| {
        if (byte != angle) return null;
    }

    assert(bytes.len <= std.math.maxInt(u32));

    return @intCast(bytes.len);
}

fn angled_head(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);

    var angles = angle_count(emitter, close, '>') orelse return null;
    var scan = close;

    for (0..core.type_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;

        assert(held < scan);

        if (angle_count(emitter, held, '>')) |found| {
            angles += found;
        } else if (angle_count(emitter, held, '<')) |found| {
            angles -|= found;

            if (angles == 0) return angled_head_front(emitter, held);
        } else {}

        scan = held;
    }

    return null;
}

fn angled_head_front(emitter: *const Emitter, held: u32) ?u32 {
    assert(held < emitter.count);
    assert(angle_count(emitter, held, '<') != null);

    const front = emit.back_of(emitter, held) orelse return held;
    if (text_is(emitter, front, "::")) return front;
    if (walk.ends_operand(emitter.tokens[front].kind)) return null;
    return held;
}

fn angled_over(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    var angles = angle_count(emitter, open, '<') orelse return null;
    var scan = open;

    for (0..core.type_scan_max) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return null;

        assert(scan > open);

        if (angle_count(emitter, scan, '<')) |found| {
            angles += found;
        } else if (angle_count(emitter, scan, '>')) |found| {
            angles -|= found;

            if (angles == 0) return emit.ahead_of(emitter, scan);
        } else {}
    }

    return null;
}

fn macro_word(emitter: *const Emitter, bounds: struct { bang: u32, name: u32 }) bool {
    assert(bounds.name < bounds.bang);
    assert(bounds.bang < emitter.count);

    const kind = emitter.tokens[bounds.name].kind;
    if (kind == .identifier) return true;
    if (kind != .keyword) return false;
    return emitter.tokens[bounds.name].end() == emitter.tokens[bounds.bang].offset;
}

pub fn named(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (emitter.tokens[position].kind != .identifier) return false;

    if (emit.word_before(emitter, position)) |held| {
        assert(held < position);

        if (emit.is_dot(emitter, held)) return true;
    }

    if (!line.group_word(emitter, position)) return true;
    return list.member_worded(emitter, position);
}

pub fn objected(emitter: *const Emitter, before: u32, held: Token) bool {
    assert(before < emitter.count);
    assert(held.end() <= emitter.source.len);

    if (held.is_punctuation(.colon)) {
        if (split.armed(emitter, before)) return false;
        if (emit.mark_of(emitter, before) & brace.mark_label != 0) return false;
    }

    const assigning = held.is_punctuation(.assign) or held.is_punctuation(.bracket_open);
    const pairing = held.is_punctuation(.colon) or held.is_punctuation(.comma);
    const opening = assigning or pairing or held.is_punctuation(.paren_open);
    const bytes = held.text(emitter.source);
    const asked = emitter.policy.ternary_colon and walk.eql(bytes, "?");

    if (held.is_keyword(.@"return")) return true;
    if (opening) return true;

    if (held.is_punctuation(.semicolon)) return body.clause_ended(emitter, before);
    if (own.compound_assign(emitter, before)) return true;
    if (asked) return true;

    const holed = held.kind == .block_start and emit.roled(emitter, before, brace.role_jsx_hole);
    if (holed) return true;
    if (objected_worded(emitter, before)) return true;
    if (walk.eql(bytes, "yield")) return true;
    if (walk.eql(bytes, "await")) return true;

    const spread = emitter.policy.chain_simples and walk.eql(bytes, "...");
    if (spread) return true;
    if (line.group_word(emitter, before)) return true;
    if (objected_operand(emitter, before, bytes)) return true;

    if (walk.eql(bytes, ">")) {
        if (wrap.cast_open(emitter, before) != null) return true;
    }

    return objected_typed(emitter, before, held);
}

fn objected_operand(emitter: *const Emitter, before: u32, bytes: []const u8) bool {
    assert(before < emitter.count);
    assert(bytes.len > 0);

    if (!emitter.policy.chain_simples) return false;
    if (word_among(bytes, operand_marks)) return true;
    if (!walk.eql(bytes, "void")) return false;

    const prior = emit.back_of(emitter, before) orelse return true;
    if (emit.is_dot(emitter, prior)) return false;
    return !word_among(emitter.tokens[prior].text(emitter.source), type_joints);
}

fn objected_worded(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!line.word_is(emitter, before, emitter.policy.object_words)) return false;

    const prior = emit.back_of(emitter, before) orelse return true;
    return !emit.is_dot(emitter, prior);
}

fn objected_typed(emitter: *const Emitter, before: u32, held: Token) bool {
    assert(before < emitter.count);
    assert(held.end() <= emitter.source.len);

    const bytes = held.text(emitter.source);
    const extended = emitter.policy.type_words.len > 0 and walk.eql(bytes, "extends");
    const patterned = emitter.policy.body_owns and word_among(bytes, binding_patterns);

    if (walk.eql(bytes, "<")) return true;
    if (extended) return true;
    if (walk.eql(bytes, "&")) return true;
    if (walk.eql(bytes, "|")) return true;
    if (patterned) return true;

    if (emitter.policy.binary_parts) {
        if (call.logical_operator(emitter, before)) return true;
    }

    if (loop_valued(emitter, before, held)) return true;
    if (held.kind != .identifier) return false;

    const word = emit.word_before(emitter, before) orelse return false;
    return line.word_is(emitter, word, emitter.policy.value_words);
}

fn loop_valued(emitter: *const Emitter, before: u32, held: Token) bool {
    assert(before < emitter.count);
    assert(held.end() <= emitter.source.len);

    if (!emitter.policy.chain_simples) return false;

    const bytes = held.text(emitter.source);
    const looped = walk.eql(bytes, "in") or walk.eql(bytes, "of");
    if (!looped) return false;

    const open = emit.opened(emitter, before) orelse return false;
    return list.headed_loop(emitter, open);
}

pub fn sole_call(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);

    var held = open;

    for (0..brace.nest_depth_max) |_| {
        const inner = sole_inner(emitter, held) orelse
            return sole_bracketed(emitter, .{ .budget = 0, .held = held, .open = open });

        assert(inner > held);

        held = inner;
    }

    return held;
}

fn sole_bracketed(
    emitter: *const Emitter,
    bounds: struct { budget: u32, held: u32, open: u32 },
) u32 {
    assert(bounds.open < emitter.count);
    assert(bounds.held < emitter.count);

    if (bounds.held == bounds.open) return bounds.held;

    const found = measure.sole_bracket(emitter, bounds.held) orelse return bounds.held;
    const lead = emit.ahead_of(emitter, bounds.held) orelse return bounds.held;
    const close = join.closing_of(emitter, bounds.held) orelse return bounds.held;

    assert(found > bounds.held);

    if (flat_columns(emitter, .{ .from = lead, .to = close }) > bounds.budget) return found;
    return bounds.held;
}

fn operand_of(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    var scan = emit.ahead_of(emitter, open) orelse return null;

    for (0..unary_walk_max) |_| {
        assert(scan > open);

        if (!line.word_is(emitter, scan, operand_unaries)) return scan;

        scan = emit.ahead_of(emitter, scan) orelse return null;
    }

    return scan;
}

pub fn sole_inner(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    const close = join.closing_of(emitter, open) orelse return null;
    var scan = operand_of(emitter, open) orelse return null;

    for (0..1) |_| {
        const angled = angle_count(emitter, scan, '<') != null;
        const naming = angled or callee_word(emitter, scan);
        if (!naming) return null;

        if (angled) {
            scan = angled_over(emitter, scan) orelse return null;
        } else {
            scan = emit.ahead_of(emitter, scan) orelse return null;
        }

        assert(scan > open);

        const opened = emitter.tokens[scan].is_punctuation(.paren_open);

        if (opened) {
            const inner_close = join.closing_of(emitter, scan);
            const matched = std.meta.eql(inner_close, sole_tail(emitter, close));
            if (!matched) return null;
            if (opaque_invoked(emitter, .{ .close = inner_close.?, .open = scan })) return null;
            return scan;
        }
    }

    return null;
}

fn sole_tail(emitter: *const Emitter, close: u32) ?u32 {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const tail = emit.back_of(emitter, close) orelse return null;
    return tail;
}

pub fn valued_brace(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (core.memo_flag(emitter, .valued_brace, open)) |answer| return answer;

    const held = valued_brace_scanned(emitter, open);

    core.memo_store_flag(emitter, .valued_brace, open, held);

    return held;
}

fn valued_brace_scanned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (emit.bodied(emitter, open)) return false;

    const held = emit.back_of(emitter, open) orelse return false;
    const kind = emitter.tokens[held].kind;
    const naming = kind == .identifier or text_is(emitter, held, "Self");

    assert(held < open);

    if (!naming) return false;

    switch (patterns.brace_of(emitter, open)) {
        .body => return false,
        .other => {},
        .pattern => return true,
    }

    return !leads_a_block(emitter, open);
}

fn leads_a_block(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (core.memo_flag(emitter, .leads_a_block, open)) |answer| return answer;

    const held = patterns.leads_a_block_scanned(emitter, open);

    core.memo_store_flag(emitter, .leads_a_block, open, held);

    return held;
}

pub fn linked_bracket(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const held = emit.back_of(emitter, open) orelse return false;
    const dot = emit.back_of(emitter, held) orelse return false;

    assert(dot < held);

    return emit.is_dot(emitter, dot);
}

fn dotted(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emit.is_dot(emitter, position)) return false;
    return !emit.ranges(emitter, position);
}

fn operand_opens(emitter: *const Emitter, prior: ?u32) bool {
    assert(emitter.count <= emitter.tokens.len);
    if (prior) |held| assert(held < emitter.count);

    const held = prior orelse return true;

    assert(held < emitter.count);

    return !walk.ends_operand(emitter.tokens[held].kind);
}

fn text_is(emitter: *const Emitter, position: u32, word: []const u8) bool {
    assert(position < emitter.count);
    assert(word.len > 0);

    return walk.eql(emitter.tokens[position].text(emitter.source), word);
}

fn word_among(bytes: []const u8, words: []const []const u8) bool {
    assert(words.len > 0);
    assert(bytes.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(bytes, word)) return true;
    }

    return false;
}

pub fn chain_end(emitter: *const Emitter, head: u32) struct { u32, u32, u32 } {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var angles: u32 = 0;
    var depth: u32 = 0;
    var end = head;
    var links: u32 = 0;
    var opened: Token.Kind = .newline;
    var parent = head;
    var scan = head;

    while (scan < emitter.count) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;
        const leading_scan = depth == 0 and scan > head;

        if (leading_scan) {
            if (chain_end_body(emitter, .{ .head = head, .scan = scan })) break;
        }

        if (opens) {
            if (depth == 0) opened = kind;

            depth += 1;
        } else if (closes) {
            if (depth == 0) break;

            depth -= 1;

            const indexed = opened.eql(.{ .punctuation = .bracket_open }) and angles == 0;
            const reset = depth == 0 and indexed;

            if (reset) {
                links = 0;
                parent = scan;
            }
        } else if (depth == 0) {
            if (!chained_by(emitter, scan, &angles)) break;
        } else {}

        const linked = depth == 0 and angles == 0 and scan > head and dotted(emitter, scan);

        if (linked) links += 1;

        end = scan;
    }

    assert(end >= head);
    assert(parent >= head);

    return .{ end, links, parent };
}

fn chain_end_body(emitter: *const Emitter, bounds: struct { head: u32, scan: u32 }) bool {
    assert(bounds.head < bounds.scan);
    assert(bounds.scan < emitter.count);

    if (emitter.tokens[bounds.scan].kind != .block_start) return false;
    if (initialised(emitter, bounds.scan)) return false;

    const held = emit.back_of(emitter, bounds.scan) orelse return true;
    if (held < bounds.head) return true;
    return !block_worded(emitter, .{ .held = held, .scan = bounds.scan });
}

fn chained_by(emitter: *const Emitter, position: u32, angles: *u32) bool {
    assert(position < emitter.count);
    assert(angles.* <= emitter.source.len);

    if (emit.ahead_of(emitter, position)) |held| {
        if (block_worded(emitter, .{ .held = position, .scan = held })) return true;
    }

    if (angles.* > 0) {
        if (angle_count(emitter, position, '>')) |found| {
            angles.* -|= found;

            return true;
        }

        if (angle_count(emitter, position, '<')) |found| {
            angles.* += found;

            return true;
        }
    }

    if (text_is(emitter, position, "<")) {
        if (chained_by_qualified(emitter, .{ .angles = angles.*, .position = position })) {
            angles.* += 1;

            return true;
        }
    }

    if (angles.* > 0) return true;
    return receives(emitter, position);
}

fn chained_by_qualified(
    emitter: *const Emitter,
    bounds: struct { angles: u32, position: u32 },
) bool {
    assert(bounds.position < emitter.count);
    assert(text_is(emitter, bounds.position, "<"));
    assert(bounds.angles < std.math.maxInt(u32));

    const held = emit.back_of(emitter, bounds.position) orelse return bounds.angles == 0;

    if (bounds.angles == 0) {
        if (!walk.ends_operand(emitter.tokens[held].kind)) return true;
    }

    return text_is(emitter, held, "::");
}

pub fn chain_head(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (chain_head_known(emitter, position)) |head| return head;

    const head = chain_head_scan(emitter, position);

    core.memo_store(
        emitter,
        .chain_head,
        .{ .answer = head, .argument = 0, .position = position },
    );

    return head;
}

fn chain_head_known(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    return core.memo_found(
        emitter,
        .chain_head,
        .{ .argument = 0, .position = position },
    );
}

fn chain_head_scan(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var depth: u32 = 0;
    var scan = position;

    for (0..core.head_scan_max) |_| {
        if (depth == 0) {
            if (emit.is_dot(emitter, scan)) {
                if (chain_head_known(emitter, scan)) |head| return head;
            }
        }

        const held = chain_head_before(emitter, scan) orelse return scan;
        const kind = emitter.tokens[held].kind;
        const closes = walk.is_close(kind) or kind == .block_end;
        const opens = bind.bracket_opens(emitter, held);

        assert(held < scan);

        if (chain_head_hole(emitter, held)) |open| {
            scan = open;

            continue;
        }

        if (closes) {
            if (depth == 0) {
                if (edge.header_closed(emitter, .{ .after = scan, .close = held })) return scan;

                if (emitter.brackets.open_of(held)) |open| {
                    assert(open < held);

                    scan = open;

                    continue;
                }
            }

            depth += 1;
        } else if (opens) {
            if (depth == 0) return scan;

            depth -= 1;
        } else if (depth == 0) {
            if (!received(emitter, .{ .held = held, .scan = scan })) {
                if (!block_worded(emitter, .{ .held = held, .scan = scan })) {
                    scan = angled_head(emitter, held) orelse return scan;

                    continue;
                }
            }
        } else {}

        scan = held;
    }

    return scan;
}

fn chain_head_before(emitter: *const Emitter, scan: u32) ?u32 {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.back_of(emitter, scan) orelse return null;
    if (emitter.tokens[held].kind != .comment) return held;
    if (!split.unsourced(emitter)) return held;
    if (!emit.is_dot(emitter, scan)) return held;
    return emitter.brackets.code_before(scan);
}

fn chain_head_hole(emitter: *const Emitter, held: u32) ?u32 {
    assert(held < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[held].kind != .block_end) return null;

    const open = emitter.brackets.open_of(held) orelse return null;

    assert(open < held);

    if (!bind.spans_open(emitter, open)) return null;
    return open;
}

fn received(emitter: *const Emitter, bounds: struct { held: u32, scan: u32 }) bool {
    assert(bounds.held < bounds.scan);
    assert(bounds.scan < emitter.count);

    if (walk.substituting(emitter.source, emitter.tokens[bounds.held])) return false;
    if (text_is(emitter, bounds.held, "!")) return walk.is_open(emitter.tokens[bounds.scan].kind);
    return receives(emitter, bounds.held);
}

fn receives(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const kind = emitter.tokens[position].kind;
    if (kind == .keyword) return line.word_is(emitter, position, receive_words);
    if (kind == .identifier) return true;
    if (kind == .number) return true;
    if (kind == .string) return true;

    return line.word_is(emitter, position, receive_marks);
}

fn block_worded(emitter: *const Emitter, bounds: struct { held: u32, scan: u32 }) bool {
    assert(bounds.held < emitter.count);
    assert(bounds.scan < emitter.count);

    if (!line.word_is(emitter, bounds.held, block_words)) return false;
    if (emitter.tokens[bounds.scan].kind == .block_start) return true;
    return line.word_is(emitter, bounds.scan, block_words);
}

pub fn chain_tried(emitter: *const Emitter, extent: core.Extent) u32 {
    assert(extent.head <= extent.stop);
    assert(extent.stop < emitter.count);

    const last, const links, _ = chain_end(emitter, extent.head);

    if (links == 0) return 0;
    if (last != extent.stop) return 0;
    const returned = 2 * chain_tries(emitter, .{ .end = last, .head = extent.head });

    assert(returned < std.math.maxInt(u32));

    return returned;
}

pub fn chain_tries(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) u32 {
    assert(bounds.head < emitter.count);
    assert(bounds.end < emitter.count);

    var tries: u32 = 0;
    var scan = bounds.end;

    while (scan > bounds.head) {
        const bytes = emitter.tokens[scan].text(emitter.source);
        if (!questioned(bytes)) break;

        tries += @intCast(bytes.len);

        const found = emit.back_of(emitter, scan) orelse break;

        assert(found < scan);

        scan = found;
    }

    assert(tries == 0 or questioned(emitter.tokens[bounds.end].text(emitter.source)));

    return tries;
}

fn questioned(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    if (bytes.len == 0) return false;

    for (bytes) |byte| {
        if (byte != '?') return false;
    }

    return true;
}

pub fn chain_margin(emitter: *const Emitter, end: u32) u32 {
    assert(end < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const held = emit.ahead_of(emitter, end) orelse return 0;
    return @intFromBool(separating(emitter, held));
}

fn chained_indent(emitter: *const Emitter, head: u32) u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const source_indent = measure.printed_indent(emitter, head);

    if (statement_word(emitter, head)) |held| {
        if (held < head) return measure.printed_indent(emitter, held);
    }

    const curly = emit.back_of(emitter, head) orelse return source_indent;
    if (emitter.tokens[curly].kind != .block_start) return source_indent;

    const lead = statement_word(emitter, curly) orelse return source_indent;
    if (lead >= curly) return source_indent;
    return measure.printed_indent(emitter, lead);
}

fn assign_seated(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (heads_line(emitter, head)) return false;

    const lead = statement_word(emitter, head) orelse return false;
    if (lead >= head) return false;
    if (assigned_value(emitter, .{ .head = lead, .stop = head }) != head) return false;

    const end, _, _ = chain_end(emitter, head);
    const stop = statement_close(emitter, end);
    const under = measure.printed_indent(emitter, lead);
    if (under + flat_columns(
        emitter,
        .{ .from = lead, .to = stop + 1 },
    ) <= emitter.options.line_width) return false;

    const seated = under + emitter.options.indent_width + flat_columns(
        emitter,
        .{ .from = head, .to = stop + 1 },
    );
    return seated <= emitter.options.line_width;
}

fn rooting(emitter: *const Emitter, bounds: struct { head: u32, position: u32 }) Rooting {
    assert(bounds.head < bounds.position);
    assert(bounds.position < emitter.count);

    if (emit.ahead_of(emitter, bounds.head) != bounds.position) return .{ .verdict = false };

    const back = emit.back_of(emitter, bounds.head) orelse return .{ .verdict = false };
    if (emitter.tokens[back].kind == .block_start) return .{ .back = back };

    const width = emitter.tokens[bounds.head].length;

    const offset = root_offset(emitter, bounds.head) orelse
        line.column_of(emitter, bounds.head) - leading(emitter, bounds.head);

    return .{ .verdict = width <= emitter.options.indent_width -| offset };
}

fn rooted_block(emitter: *const Emitter, head: u32) bool {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[head];

    return walk.token_columns(emitter.source, token) <= emitter.options.indent_width;
}

fn root_offset(emitter: *const Emitter, head: u32) ?u32 {
    assert(head < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const lead = statement_word(emitter, head) orelse return null;
    if (lead >= head) return null;

    if (assigned_value(emitter, .{ .head = lead, .stop = head }) != head) {
        if (!condition_valued(emitter, .{ .head = head, .lead = lead })) return null;
        const returned = flat_columns(emitter, .{ .from = lead, .to = head }) + 1;

        assert(returned < std.math.maxInt(u32));

        return returned;
    }

    if (assign_seated(emitter, head)) return 0;
    const returned = flat_columns(emitter, .{ .from = lead, .to = head }) + 1;

    assert(returned < std.math.maxInt(u32));

    return returned;
}

pub fn branch_stop(emitter: *const Emitter, parted: ?u32, last: u32) ?u32 {
    assert(last < emitter.count);
    if (parted) |held| assert(held < emitter.count);

    const held = parted orelse return null;

    assert(held < emitter.count);

    return branch_extended(emitter, .{ .last = last, .open = held }) orelse held;
}

fn branch_extended(emitter: *const Emitter, bounds: struct { last: u32, open: u32 }) ?u32 {
    assert(bounds.open < emitter.count);
    assert(bounds.last < emitter.count);

    if (join.arm_extends(
        emitter,
        .{ .last = bounds.last, .open = bounds.open },
    )) return bounds.open;
    if (emitter.tokens[bounds.open].kind != .block_start) return null;

    var close = emit.closing(emitter, bounds.open) orelse return null;

    for (0..join.define_scan_max) |_| {
        const word = emit.ahead_of(emitter, close) orelse return null;
        if (!walk.eql(emitter.tokens[word].text(emitter.source), "else")) return null;

        const else_block = branch_block(emitter, .{ .last = bounds.last, .word = word }) orelse
            return null;
        if (join.arm_extends(
            emitter,
            .{ .last = bounds.last, .open = else_block },
        )) return else_block;

        close = emit.closing(emitter, else_block) orelse return null;
    }

    return null;
}

fn branch_block(emitter: *const Emitter, bounds: struct { last: u32, word: u32 }) ?u32 {
    assert(bounds.word < bounds.last);
    assert(bounds.last < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.word;

    for (0..join.define_scan_max) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return null;

        if (scan >= bounds.last) return null;

        const kind = emitter.tokens[scan].kind;

        if (depth == 0) {
            if (kind == .block_start) return scan;
        }

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else {}
    }

    return null;
}

fn condition_valued(emitter: *const Emitter, bounds: struct { head: u32, lead: u32 }) bool {
    assert(bounds.lead < bounds.head);
    assert(bounds.head < emitter.count);

    const assign = emit.back_of(emitter, bounds.head) orelse return false;
    if (assign <= bounds.lead) return false;
    if (!text_is(emitter, assign, "=")) return false;

    var depth: u32 = 0;
    var scan = bounds.lead + 1;

    while (scan < assign) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (text_is(emitter, scan, "let")) return true;
        } else {}
    }

    return false;
}

fn linked_over(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.end < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.head + 1;

    while (scan <= bounds.end) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (linked_over_parted(emitter, scan)) return true;
        } else {}
    }

    return false;
}

fn linked_over_parted(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emit.is_dot(emitter, scan)) return false;

    const held = emit.back_of(emitter, scan) orelse return false;
    return body.parts_at(emitter, .{ .position = scan, .previous = held });
}

fn linked_first(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) u32 {
    assert(bounds.head <= bounds.end);
    assert(bounds.end < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.head;

    while (scan <= bounds.end) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            const linked = scan > bounds.head and dotted(emitter, scan);
            if (linked) return scan;
        } else {}
    }

    assert(bounds.end + 1 <= emitter.count);

    return bounds.end + 1;
}

fn flat_line(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(bounds.to <= emitter.count);

    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        if (scan >= emitter.count) break;

        const bytes = emitter.tokens[scan].text(emitter.source);
        if (std.mem.findScalar(u8, bytes, '\n') != null) return false;
    }

    return true;
}

fn linked_braced(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(emitter.count == emitter.tokens.len);
    assert(bounds.to <= emitter.count);

    var scan = bounds.from;

    while (scan <= bounds.to) : (scan += 1) {
        if (scan >= emitter.count) break;
        if (emitter.tokens[scan].kind == .block_start) return true;
    }

    return false;
}

fn hug_point(
    emitter: *const Emitter,
    bounds: struct { end: u32, head: u32 },
    overflowing: bool,
) u32 {
    assert(bounds.head <= bounds.end);
    assert(bounds.end < emitter.count);

    const past = bounds.end + 1;
    const link = hug_link(emitter, .{ .end = bounds.end, .head = bounds.head });

    assert(past <= emitter.count);

    const open = opened_after(emitter, .{ .end = bounds.end, .link = link }) orelse return past;
    const close = join.closing_of(emitter, open) orelse return past;

    if (capped_list(emitter, .{ .close = close, .open = open })) {
        const inner = flat_columns(emitter, .{ .from = open + 1, .to = close });
        const breaks = overflowing or inner > 0;

        if (breaks) {
            const tailed = lambda_tailed(emitter, .{ .close = close, .open = open });

            if (!tailed) {
                assert(open + 1 <= emitter.count);

                return open + 1;
            }
        }
    }

    const curly = braced_after(emitter, .{ .close = close, .open = open }) orelse return past;
    const reached = chained_at(emitter, bounds.head) + flat_columns(
        emitter,
        .{ .from = bounds.head, .to = curly + 1 },
    );

    if (reached > emitter.options.line_width) {
        assert(open + 1 <= emitter.count);

        return open + 1;
    }

    if (overflowing) {
        assert(curly + 1 < std.math.maxInt(u32));

        return curly + 1;
    }

    if (blocked_over(emitter, curly)) {
        assert(curly + 1 < std.math.maxInt(u32));

        return curly + 1;
    }

    assert(bounds.end + 1 <= emitter.count);

    return bounds.end + 1;
}

fn hug_link(emitter: *const Emitter, bounds: struct { end: u32, head: u32 }) u32 {
    assert(bounds.head <= bounds.end);
    assert(bounds.end < emitter.count);

    var depth: u32 = 0;
    var link = bounds.head;
    var scan = bounds.head;

    while (scan <= bounds.end) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (dotted(emitter, scan)) link = scan;
        } else {}
    }

    assert(link >= bounds.head);

    return link;
}

fn opened_after(emitter: *const Emitter, bounds: struct { end: u32, link: u32 }) ?u32 {
    assert(bounds.link <= bounds.end);
    assert(bounds.end < emitter.count);

    var scan = bounds.link;

    while (scan <= bounds.end) : (scan += 1) {
        if (walk.is_open(emitter.tokens[scan].kind)) return scan;
    }

    return null;
}

fn braced_after(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        if (emitter.tokens[scan].kind == .block_start) {
            assert(scan <= emitter.count);

            return scan;
        }
    }

    return null;
}

fn lambda_tailed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const curly = braced_after(emitter, pair) orelse return false;
    const end = join.closing_of(emitter, curly) orelse return false;
    const tail = emit.back_of(emitter, pair.close) orelse return false;
    if (tail <= pair.open) return false;

    const comma_tail = commas(emitter, tail) and emit.back_of(emitter, tail) == end;
    const tailed = tail == end or comma_tail;
    if (!tailed) return false;

    const bar = emit.back_of(emitter, curly) orelse return false;
    return line.word_is(emitter, bar, lambda_heads);
}

fn capped_list(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var barred = false;
    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const kind = emitter.tokens[scan].kind;
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(kind) or kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (text_is(emitter, scan, "|")) {
                barred = !barred;
            } else if (barred) {} else {
                if (commas(emitter, scan)) return true;
            }
        } else {}
    }

    return !line.word_is(emitter, pair.open + 1, lambda_leads);
}

fn blocked_over(emitter: *const Emitter, curly: u32) bool {
    assert(curly < emitter.count);
    assert(emitter.tokens[curly].kind == .block_start);

    const close = join.closing_of(emitter, curly) orelse return true;

    if (emit.ahead_of(emitter, curly)) |held| {
        if (line.word_is(emitter, held, branch_last_words)) return true;
    }

    var depth: u32 = 0;
    var scan = curly + 1;

    while (scan < close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const opens = bind.bracket_opens(emitter, scan);
        const closes = walk.is_close(token.kind) or token.kind == .block_end;

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (token.kind == .comment) return true;
            if (token.is_punctuation(.semicolon)) return true;
        } else {}
    }

    return false;
}

pub fn invoked(emitter: *const Emitter) bool {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.count == emitter.tokens.len);

    var inside = false;

    for (emitter.nest[0..emitter.depth]) |*frame| {
        if (invoked_body(emitter, frame)) {
            inside = false;

            continue;
        }

        const name = macro_name(emitter, frame.open) orelse continue;
        const arrayed = frame.kind.eql(.{ .punctuation = .bracket_open });
        const vectored = text_is(emitter, name, "vec") and !macro_pathed(emitter, name);

        inside = inside or !arrayed or !vectored;
    }

    return inside;
}

fn invoked_body(emitter: *const Emitter, frame: *const core.Frame) bool {
    assert(frame.open < emitter.count);
    assert(emitter.depth > 0);

    if (frame.kind != .block_start) return false;
    if (valued_brace(emitter, frame.open)) return false;
    return line.head_word(emitter, frame.open, macro_arms) == null;
}

fn macro_pathed(emitter: *const Emitter, name: u32) bool {
    assert(name < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const before = emit.back_of(emitter, name) orelse return false;
    return text_is(emitter, before, "::");
}

fn macro_name(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const bang = emit.back_of(emitter, open) orelse return null;
    if (!text_is(emitter, bang, "!")) return null;

    const name = emit.back_of(emitter, bang) orelse return null;
    if (!macro_word(emitter, .{ .bang = bang, .name = name })) return null;
    return name;
}

pub fn streamed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (core.memo_pair_flag(emitter, .streamed, pair)) |answer| return answer;

    const held = streamed_scanned(emitter, pair);

    core.memo_store_pair_flag(emitter, .streamed, pair, held);

    return held;
}

fn streamed_scanned(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < emitter.count);
    assert(pair.close < emitter.count);

    if (opaqued(emitter, pair.open)) return true;
    if (interpolated(emitter, pair)) return true;

    var stream: Stream = Stream.empty;
    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const opens = operand_opens(emitter, stream.prior);
        const barred = text_is(emitter, scan, "|") and (stream.lambda or opens);

        if (barred) {
            stream.lambda = !stream.lambda;
            stream.prior = scan;

            continue;
        }

        if (!stream.lambda) {
            const stops = streamed_stops(
                emitter,
                &stream,
                scan,
                .{ .opens = opens, .repeated_attribute = false },
            );

            if (stops) return true;
        }

        stream.nest(emitter, scan);

        if (!stream.lambda) {
            if (streamed_joins(emitter, &stream, scan)) return true;
        }

        if (token.length > 0) stream.prior = scan;
    }

    return false;
}

pub fn flat_glued(emitter: *const Emitter, bounds: struct { next: u32, scan: u32 }) bool {
    assert(bounds.scan < bounds.next);
    assert(bounds.next < emitter.count);

    if (split.welded(emitter, .{ .position = bounds.next, .previous = bounds.scan })) return true;

    const depth = emitter.brackets.angles_at(bounds.next);
    const opened = depth > emitter.brackets.angles_at(bounds.scan) and
        join.angle_generic(emitter, bounds.scan);
    if (opened) return true;
    if (depth == 0) return false;
    if (!list.closes_angle(emitter.tokens[bounds.next].text(emitter.source))) return false;
    return join.angle_head(emitter, bounds.next) != null;
}

pub fn header_dropped(emitter: *const Emitter, next: u32) bool {
    assert(next < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (join.flat_angle_dropped(emitter, next)) return true;
    if (!join.flat_dropped(emitter, next)) return false;

    return true;
}

pub fn implementation_angled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (!text_is(emitter, open, "<")) return false;

    const word = emit.back_of(emitter, open) orelse return false;
    return emitter.tokens[word].kind == .keyword and text_is(emitter, word, "impl");
}

fn implementation_parted(emitter: *const Emitter, step: core.Prior) bool {
    assert(step.position < emitter.count);
    assert(step.prior < step.position);

    if (!text_is(emitter, step.prior, ">")) return false;

    const head = emitter.line_first;
    if (head >= step.prior) return false;
    if (emitter.tokens[head].kind != .keyword) return false;

    const qualified = text_is(emitter, head, "unsafe") or text_is(emitter, head, "default");
    const implementation_word = if (qualified)
        emit.ahead_of(emitter, head) orelse return false
    else
        head;

    if (!text_is(emitter, implementation_word, "impl")) return false;

    const open = emit.ahead_of(emitter, implementation_word) orelse return false;
    if (!implementation_angled(emitter, open)) return false;
    if (join.angle_close(emitter, open) != step.prior) return false;

    const end = implementation_header_end(emitter, step.position) orelse return false;
    const after = emit.ahead_of(emitter, end) orelse return false;
    const is_brace = emitter.tokens[after].kind == .block_start;
    const follows = text_is(emitter, after, "for") or text_is(emitter, after, "where") or is_brace;

    if (!follows) return false;

    const tail: u32 = if (is_brace) 2 else 0;
    const under = emitter.printed * emitter.options.indent_width;
    const width = under + flat_columns(emitter, .{ .from = head, .to = end + 1 }) + tail;

    return width > emitter.options.line_width;
}

fn implementation_header_end(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    var scan = position;

    for (0..core.type_scan_max) |_| {
        const next = emit.ahead_of(emitter, scan) orelse return null;
        const token = emitter.tokens[next];
        if (token.kind == .block_start) return scan;
        if (token.is_punctuation(.semicolon)) return null;
        if (text_is(emitter, next, "where")) return scan;
        if (text_is(emitter, next, "for")) return scan;

        scan = next;
    }

    return null;
}

pub fn implementation_width(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) u32 {
    assert(bounds.head < bounds.close);
    assert(bounds.close < emitter.count);

    var bytes: u64 = 0;
    var prior: ?u32 = null;
    var width: u32 = 0;
    var scan = bounds.head;

    while (scan <= bounds.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        if (token.length == 0) continue;
        if (token.kind == .newline) continue;

        const next = emit.ahead_of(emitter, scan) orelse bounds.close;
        const dropped = token.is_punctuation(.comma) and next == bounds.close;
        if (dropped) continue;

        if (prior) |before| {
            const apart = emitter.tokens[before].end() < token.offset;
            const lined = body.parts_at(emitter, .{ .position = scan, .previous = before });
            const opened = text_is(emitter, before, "<") and lined;
            const closed = scan == bounds.close and lined;

            width += @intFromBool(apart and !opened and !closed);
        }

        width += walk.token_columns(emitter.source, token);
        bytes += token.length;
        prior = scan;
    }

    assert(width <= (bounds.close - bounds.head + 1) + 2 * bytes);

    return width;
}

pub fn angle_reserved(emitter: *const Emitter, bounds: struct { open: u32, stop: u32 }) u32 {
    assert(bounds.open < bounds.stop);
    assert(bounds.stop < emitter.count);

    if (!emitter.tokens[bounds.stop].is_punctuation(.paren_open)) return 0;

    const name = emit.back_of(emitter, bounds.open) orelse return 0;
    const keyword = emit.back_of(emitter, name) orelse return 0;
    if (emitter.tokens[keyword].kind != .keyword) return 0;
    if (!text_is(emitter, keyword, "fn")) return 0;

    const shut = join.closing_of(emitter, bounds.stop) orelse return 0;
    return if (fn_braced(emitter, shut)) fn_braced_reserve else fn_reserve;
}

fn fn_braced(emitter: *const Emitter, shut: u32) bool {
    assert(shut < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var scan = shut;

    for (0..join.define_scan_max) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return false;

        const kind = emitter.tokens[scan].kind;
        if (kind == .block_start) return true;
        if (kind.eql(.{ .punctuation = .semicolon })) return false;
        if (text_is(emitter, scan, "where")) return false;

        if (walk.is_open(kind)) {
            scan = join.closing_of(emitter, scan) orelse return false;
        }
    }

    return false;
}

pub fn sole_free(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var scan = emit.ahead_of(emitter, pair.open) orelse return false;

    for (0..unary_walk_max) |_| {
        if (scan >= pair.close) return false;
        if (!line.word_is(emitter, scan, sole_prefixes)) break;

        scan = emit.ahead_of(emitter, scan) orelse return false;
    }

    const head = scan;

    while (scan < pair.close) {
        const kind = emitter.tokens[scan].kind;
        const pathed = kind == .identifier or kind == .keyword or text_is(emitter, scan, "::");
        if (!pathed) break;

        scan = emit.ahead_of(emitter, scan) orelse return false;
    }

    if (scan == head) return true;
    if (scan >= pair.close) return true;
    if (text_is(emitter, scan, "<")) return false;
    if (!text_is(emitter, scan, "!")) {
        if (!emitter.tokens[scan].is_punctuation(.paren_open)) return true;
        return false;
    }

    const bracket = emit.ahead_of(emitter, scan) orelse return false;
    if (bracket >= pair.close) return true;
    if (!walk.is_open(emitter.tokens[bracket].kind)) return true;

    const shut = join.closing_of(emitter, bracket) orelse return false;
    return streamed(emitter, .{ .close = shut, .open = bracket });
}

fn opaque_invoked(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const bang = emit.word_before(emitter, pair.open) orelse return false;
    if (!emitter.tokens[bang].is_punctuation(.bang)) return false;
    return streamed(emitter, pair);
}

pub fn opaqued(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    return std.sort.binarySearch(u32, emitter.opaques, open, opaque_order) != null;
}

fn opaque_order(wanted: u32, held: u32) std.math.Order {
    assert(wanted < std.math.maxInt(u32));
    assert(held < std.math.maxInt(u32));

    return std.math.order(wanted, held);
}

fn interpolated(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        if (walk.is_open(emitter.tokens[scan].kind)) {
            const bang = emit.word_before(emitter, scan) orelse pair.open;
            const invoked_inside = bang > pair.open and emitter.tokens[bang].is_punctuation(.bang);

            if (invoked_inside) {
                scan = join.closing_of(emitter, scan) orelse return false;

                continue;
            }
        }

        if (!text_is(emitter, scan, "#")) continue;

        const next = emit.ahead_of(emitter, scan) orelse return true;
        if (!emitter.tokens[next].is_punctuation(.bracket_open)) return true;
    }

    return false;
}

fn streamed_stops(
    emitter: *const Emitter,
    stream: *const Stream,
    scan: u32,
    flags: struct { opens: bool, repeated_attribute: bool },
) bool {
    assert(scan < emitter.count);
    assert(!stream.lambda);

    if (stream.depth > 0) return false;

    const token = emitter.tokens[scan];
    if (token.is_punctuation(.semicolon)) return !flags.repeated_attribute;
    if (token.is_punctuation(.arrow)) return true;
    if (line.word_is(emitter, scan, stream_stops)) return true;
    if (macros.prefix_misplaced(emitter.source, emitter.tokens, stream.prior, scan)) return true;
    if (!flags.opens) return false;
    return text_is(emitter, scan, "in");
}

fn streamed_joins(emitter: *const Emitter, stream: *const Stream, scan: u32) bool {
    assert(scan < emitter.count);
    assert(!stream.lambda);

    if (stream.blocks == 0) {
        if (juxtaposed(emitter, scan)) return true;
    }

    if (!stream.braced()) return false;
    return macro_assigned(emitter, scan);
}

fn juxtaposed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (!token.ends_a_value()) return false;
    if (text_is(emitter, position, "'")) return false;
    if (token.kind == .keyword) return false;
    if (macros.attribute_close(emitter, position)) return false;

    if (emit.back_of(emitter, position)) |held| {
        if (text_is(emitter, held, "'")) return false;
    }

    const ahead = emit.ahead_of(emitter, position) orelse return false;
    const kind = emitter.tokens[ahead].kind;

    if (text_is(emitter, ahead, "if")) return true;

    const valued = kind == .identifier or kind == .number or kind == .string;
    if (!valued) return false;
    return !text_is(emitter, ahead, "'");
}

fn macro_assigned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.tokens[position].is_punctuation(.assign)) return false;

    const name = emit.back_of(emitter, position) orelse return false;
    if (emitter.tokens[name].kind != .identifier) return false;

    const held = emit.back_of(emitter, name) orelse return false;
    const kind = emitter.tokens[held].kind;
    if (kind == .block_start) return true;
    if (kind == .comment) return true;
    return kind.eql(.{ .punctuation = .comma });
}

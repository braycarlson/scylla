const std = @import("std");
const assert = std.debug.assert;
const Token = @import("../../syntax.zig").Token;
const access = @import("access.zig");
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const comment = @import("comment.zig");
const core = @import("emitter.zig");
const curry = @import("curry.zig");
const emit = @import("emit.zig");
const heritage = @import("heritage.zig");
const hug = @import("hug.zig");
const imports = @import("imports.zig");
const ir = @import("../ir.zig");
const lead = @import("lead.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const measure = @import("measure.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const split = @import("split.zig");
const tern = @import("tern.zig");
const tmpl = @import("tmpl.zig");
const unite = @import("unite.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const wrap = @import("wrap.zig");
const Emitter = core.Emitter;

const AngleMembers = struct {
    start: u32,
    stop: u32,
    count: u32,
    voids: u32,
};

const Capped = enum {
    passed,
    refused,
    skipped,
};

pub const Frame = union(enum) {
    end: End,
    flattened: Flattened,
    flattens: Flattens,
    lambdas: Lambdas,
    listing: wide.Listing,
    parted: Parted,
    probe: wide.Probe,
    run: Run,
    shaped: Shaped,
};

pub const Step = union(enum) {
    call: Frame,
    done: bool,
    found: ?u32,
};

const Answer = union(enum) {
    point: ?u32,
    verdict: bool,
};

const End = struct {
    close: u32,
    scan: u32,
    held: u32,
    head: u32,
    steps: u32,
    phase: EndPhase,
};

const EndPhase = enum {
    braced,
    chained,
    scan,
};

const Family = enum {
    crossing,
    flat,
    probe,
};

const Flattened = struct {
    position: u32,
    open: u32,
    phase: FlattenedPhase,
};

const FlattenedPhase = enum {
    arm,
    lambda,
    start,
};

const Flattens = struct {
    open: u32,
    head: u32,
    arrow: u32,
    first: u32,
    last: u32,
    stop: u32,
    inside: bool,
    phase: FlattensPhase,
};

const FlattensPhase = enum {
    parted,
    run,
    start,
};

const Lambdas = struct {
    open: u32,
    close: u32,
    first: u32,
    last: u32,
    held: u32,
    scan: u32,
    climbs: u32,
    level: u32,
    width: u32,
    phase: LambdasPhase,
};

const LambdasPhase = enum {
    climb,
    end,
    parted,
    run,
    start,
};

const Parted = struct {
    from: u32,
    end: u32,
    scan: u32,
    steps: u32,
    phase: PartedPhase,
};

const PartedPhase = enum {
    branched,
    listed,
    literal,
    scan,
};

const Run = struct {
    from: u32,
    to: u32,
    scan: u32,
    close: u32,
    steps: u32,
    skips: bool,
    soles: bool,
    waiting: bool,
};

const Shaped = struct {
    open: u32,
    first: u32,
    last: u32,
    phase: ShapedPhase,
};

const ShapedPhase = enum {
    parted,
    run,
    start,
};

const cast_class_leads_max: u32 = 2;
pub const define_scan_max: u32 = 512;
const lambda_room_width: u32 = 1;

const arm_assigns: []const []const u8 = &.{
    "%=",
    "&=",
    "*=",
    "+=",
    "-=",
    "/=",
    "<<=",
    "=",
    ">>=",
    "^=",
    "|=",
};

const arm_blocks: []const []const u8 = &.{ "for", "if", "while" };
const arm_margin: u32 = 2;
const assign_margin_width: u32 = 2;
const flat_frame_max: u32 = 256;
pub const frame_max: u32 = 512;
const whitespace_ascii: []const u8 = " \t\n\x0c\r";
const join_margin: u32 = 1;

const lambda_bar_heads: []const []const u8 = &.{
    ",",
    "=",
    ";",
    "=>",
    "move",
    "async",
    "static",
};

const lambda_braces: u32 = 4;
const angle_prefix_max: u32 = 4;

const angle_prefixes: []const []const u8 = &.{
    "!",
    "-",
    "+",
    "await",
    "delete",
    "typeof",
    "void",
    "yield",
};

const angle_primitives: []const []const u8 = &.{
    "any",
    "bigint",
    "boolean",
    "never",
    "number",
    "object",
    "string",
    "symbol",
    "undefined",
    "unknown",
};

const angle_queries: []const []const u8 = &.{ "keyof", "readonly", "typeof", "unique", "infer" };
const angle_separators: []const []const u8 = &.{ ",", "|", "&" };
const angle_tail_max: u32 = 4;
const angle_voids: []const []const u8 = &.{ "null", "void" };
const qualified_name_max: u32 = 16;
const probe_depth_max: u32 = 256;
const step_max: u32 = 1 << 20;

comptime {
    assert(flat_frame_max > 8);
    assert(probe_depth_max > 8);
    assert(frame_max >= flat_frame_max + probe_depth_max);
    assert(step_max > frame_max);
    assert(assign_margin_width > 0);
}

comptime {
    assert(flat_frame_max > 8);
    assert(assign_margin_width > 0);
}

pub fn assign_led(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    return emitter.tokens[position].is_punctuation(.assign);
}

fn capped_spans(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);

    const frame = capped_frame(emitter, bounds, .{ .skips = false, .soles = true });
    return verdict_of(evaluated(emitter, &frame));
}

pub fn evaluated(emitter: *const Emitter, root: *const Frame) Answer {
    assert(emitter.count <= emitter.tokens.len);
    assert(emitter.depth <= brace.nest_depth_max);

    assert(switch (root.*) {
        .end => |held| held.close,
        .flattened => |held| held.position,
        .flattens => |held| held.open,
        .lambdas => |held| held.open,
        .listing => |held| held.open,
        .parted => |held| held.from,
        .probe => |held| held.open,
        .run => |held| held.from,
        .shaped => |held| held.open,
    } < emitter.count);

    var held = root.*;

    switch (evaluated_step(emitter, &held, .{ .answer = null })) {
        .call => |child| return evaluated_stacked(emitter, .{ .first = &child, .root = &held }),
        .done => |verdict| return .{ .verdict = verdict },
        .found => |point| return .{ .point = point },
    }
}

fn evaluated_stacked(
    emitter: *const Emitter,
    frames: struct { first: *const Frame, root: *const Frame },
) Answer {
    assert(emitter.count <= emitter.tokens.len);
    assert(step_max > 1);
    assert(!emitter.join_stack.evaluating);

    emitter.join_stack.evaluating = true;
    defer emitter.join_stack.evaluating = false;

    const stack = &emitter.join_stack.frames;
    const cycled = &emitter.join_stack.cycled;
    var height: u32 = 1;

    stack[0] = frames.root.*;
    cycled[0] = false;

    var answer = evaluated_pushed(emitter, stack, cycled, &height, frames.first);

    for (1..step_max) |_| {
        assert(height > 0);
        assert(height <= frame_max);

        switch (evaluated_step(emitter, &stack[height - 1], .{ .answer = answer })) {
            .call => |child| answer = evaluated_pushed(emitter, stack, cycled, &height, &child),
            .done => |verdict| {
                height -= 1;

                if (!cycled[height]) {
                    evaluated_probe_store(emitter, &stack[height], verdict);
                } else if (height > 0) {
                    cycled[height - 1] = true;
                } else {}

                answer = .{ .verdict = verdict };

                if (height == 0) return .{ .verdict = verdict };
            },
            .found => |point| {
                height -= 1;

                if (cycled[height]) {
                    if (height > 0) cycled[height - 1] = true;
                }

                answer = .{ .point = point };

                if (height == 0) return .{ .point = point };
            },
        }
    }

    return evaluated_refusal(frames.root);
}

fn evaluated_probe_store(emitter: *const Emitter, frame: *const Frame, verdict: bool) void {
    assert(emitter.count == emitter.tokens.len);

    if (frame.* != .probe) return;

    const key = wide.probe_key(&frame.probe) orelse return;

    core.memo_store_pair_flag(emitter, .probed, key, verdict);
}

fn evaluated_pushed(
    emitter: *const Emitter,
    stack: *[frame_max]Frame,
    cycled: *[frame_max]bool,
    height: *u32,
    child: *const Frame,
) ?Answer {
    assert(height.* > 0);
    assert(height.* <= frame_max);

    if (child.* == .probe) {
        if (wide.probe_key(&child.probe)) |key| {
            if (core.memo_pair_flag(emitter, .probed, key)) |answer| {
                return .{ .verdict = answer };
            }
        }
    }

    if (evaluated_refused(stack[0..height.*], child)) {
        cycled[height.* - 1] = true;

        return evaluated_refusal(child);
    }

    stack[height.*] = child.*;
    cycled[height.*] = false;
    height.* += 1;

    return null;
}

fn evaluated_step(
    emitter: *const Emitter,
    frame: *Frame,
    carried: struct { answer: ?Answer },
) Step {
    assert(emitter.count <= emitter.tokens.len);
    assert(emitter.count > 0);
    if (carried.answer) |held| assert(held == .verdict or (held.point orelse 0) <= emitter.count);

    const answer = carried.answer;

    const step: Step = switch (frame.*) {
        .end => |*held| end_step(emitter, held, answer),
        .flattened => |*held| flattened_step(emitter, held, verdict_of(answer)),
        .flattens => |*held| flattens_step(emitter, held, answer),
        .lambdas => |*held| lambdas_step(emitter, held, answer),
        .listing => |*held| wide.listing_step(emitter, held, answered(answer)),
        .parted => |*held| parted_step(emitter, held, answer),
        .probe => |*held| wide.probe_step(emitter, held, answered(answer)),
        .run => |*held| capped_run(emitter, held, verdict_of(answer)),
        .shaped => |*held| shaped_step(emitter, held, answer),
    };

    if (step == .call) {
        if (frame.* == .run) assert(step.call == .flattened);
        if (frame.* == .flattened) assert(step.call != .run);
        if (frame.* == .listing) assert(step.call == .probe);
    }

    return step;
}

fn evaluated_refused(stack: []const Frame, child: *const Frame) bool {
    assert(stack.len > 0);
    assert(stack.len <= frame_max);

    if (stack.len == frame_max) return true;
    if (frame_cycled(stack, child)) return true;

    const family = family_of(child);
    const height = segment_height(stack, family);

    return switch (family) {
        .crossing => false,
        .flat => height == flat_frame_max,
        .probe => height == probe_depth_max,
    };
}

fn evaluated_refusal(frame: *const Frame) Answer {
    const family = family_of(frame);
    const answer: Answer = if (family == .crossing) .{ .point = null } else .{ .verdict = false };

    if (family == .crossing) assert(answer == .point);
    if (family != .crossing) assert(answer == .verdict);

    return answer;
}

fn family_of(frame: *const Frame) Family {
    const family: Family = switch (frame.*) {
        .end, .listing, .parted => .crossing,
        .flattened, .flattens, .lambdas, .run, .shaped => .flat,
        .probe => .probe,
    };

    if (family == .probe) assert(frame.* == .probe);

    return family;
}

fn segment_height(stack: []const Frame, family: Family) u32 {
    assert(stack.len > 0);
    assert(stack.len <= frame_max);

    var height: u32 = 0;

    for (0..stack.len) |index| {
        if (family_of(&stack[stack.len - 1 - index]) != family) break;

        height += 1;
    }

    assert(height <= stack.len);

    return height;
}

fn frame_cycled(stack: []const Frame, child: *const Frame) bool {
    assert(stack.len <= frame_max);

    for (stack) |*held| {
        if (frame_same(.{ .child = child, .held = held })) return true;
    }

    return false;
}

fn frame_same(options: struct { child: *const Frame, held: *const Frame }) bool {
    if (std.meta.activeTag(options.held.*) != std.meta.activeTag(options.child.*)) return false;

    return switch (options.child.*) {
        .end => |item| options.held.end.close == item.close,
        .flattened => |item| options.held.flattened.position == item.position or
            options.held.flattened.open == item.position,
        .flattens => |item| options.held.flattens.open == item.open,
        .lambdas => |item| options.held.lambdas.open == item.open,
        .listing => |item| options.held.listing.open == item.open,
        .parted => |item| options.held.parted.from == item.from and
            options.held.parted.end == item.end,
        .probe => |item| options.held.probe.kind == item.kind and
            options.held.probe.open == item.open and options.held.probe.point == item.point,
        .run => |item| options.held.run.from == item.from and options.held.run.to == item.to and
            options.held.run.skips == item.skips and options.held.run.soles == item.soles,
        .shaped => |item| options.held.shaped.open == item.open,
    };
}

pub fn verdict_of(answer: ?Answer) bool {
    if (answer == null) return false;

    const held = answer.?;

    assert(held == .verdict);

    return held.verdict;
}

pub fn point_of(answer: ?Answer) ?u32 {
    assert(answer != null);

    const held = answer orelse return null;

    assert(held == .point);

    return held.point;
}

fn answered(answer: ?Answer) ?bool {
    if (answer == null) return null;

    const held = answer.?;

    assert(held == .verdict);

    return held.verdict;
}

fn capped_frame(
    emitter: *const Emitter,
    bounds: core.Bounds,
    flags: struct { skips: bool, soles: bool },
) Frame {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);

    return .{ .run = .{
        .from = bounds.from,
        .to = bounds.to,
        .scan = bounds.from,
        .close = bounds.from,
        .steps = 0,
        .skips = flags.skips,
        .soles = flags.soles,
        .waiting = false,
    } };
}

fn capped_run(emitter: *const Emitter, run: *Run, returned: bool) Step {
    assert(run.from < emitter.count);
    assert(run.steps <= define_scan_max);

    if (run.waiting) {
        run.waiting = false;

        if (capped_resumed(emitter, run, returned)) |step| return step;

        run.steps += 1;
    }

    while (run.steps < define_scan_max) : (run.steps += 1) {
        if (capped_scan(emitter, run)) |step| return step;
    }

    return .{ .done = false };
}

fn capped_resumed(emitter: *const Emitter, run: *Run, returned: bool) ?Step {
    assert(run.scan < run.close);
    assert(emitter.tokens[run.scan].kind == .block_start);

    if (!returned) {
        switch (capped_bracket(emitter, .{ .close = run.close, .scan = run.scan }, run.soles)) {
            .passed => {},
            .refused => return .{ .done = false },
            .skipped => {
                run.scan = run.close;

                return null;
            },
        }
    }

    run.scan = emit.ahead_of(emitter, run.scan) orelse return .{ .done = true };

    return null;
}

fn capped_scan(emitter: *const Emitter, run: *Run) ?Step {
    assert(!run.waiting);
    assert(run.scan < emitter.count);

    const scan = run.scan;
    if (scan >= run.to) return .{ .done = true };

    const kind = emitter.tokens[scan].kind;

    if (walk.is_open(kind)) {
        const close = closing_of(emitter, scan) orelse return .{ .done = false };

        if (kind == .block_start) {
            const skipped = run.skips and lambda_bar(emitter, scan);

            if (skipped) {
                run.scan = close;

                return null;
            }

            run.close = close;
            run.waiting = true;

            return .{ .call = flattened_frame(scan) };
        }

        switch (capped_bracket(emitter, .{ .close = close, .scan = scan }, run.soles)) {
            .passed => {},
            .refused => return .{ .done = false },
            .skipped => {
                run.scan = close;

                return null;
            },
        }
    }

    run.scan = emit.ahead_of(emitter, scan) orelse return .{ .done = true };

    return null;
}

fn capped_bracket(
    emitter: *const Emitter,
    bounds: struct { close: u32, scan: u32 },
    soles: bool,
) Capped {
    assert(bounds.scan < bounds.close);
    assert(bounds.close < emitter.count);

    const kind = emitter.tokens[bounds.scan].kind;
    const block = kind == .block_start;

    const cap = if (block)
        measure.capped_block_cap(emitter, .{ .close = bounds.close, .open = bounds.scan }) orelse
            return .refused
    else
        0;
    const first = emit.ahead_of(emitter, bounds.scan) orelse return .skipped;
    const last = emit.back_of(emitter, bounds.close) orelse return .skipped;

    if (first >= bounds.close) return .skipped;
    if (last < first) return .skipped;

    const text = emitter.tokens[first].text(emitter.source);
    const barred = walk.eql(text, "|") or walk.eql(text, "move");

    const soled = !block and barred and
        !wide.elemental_list(emitter, .{ .close = bounds.close, .open = bounds.scan }) and
        wide.lambda_sole(emitter, .{ .close = bounds.close, .open = bounds.scan });

    const inside = flat_width(emitter, .{ .from = first, .to = last }) orelse return .refused;
    const listed = !block and
        parted_items(emitter, .{ .close = bounds.close, .open = bounds.scan }) > 1;

    if (soled) return .passed;

    const patterned = !block and (wide.bound_patterned(emitter, bounds.scan) or
        wide.arm_patterned(emitter, bounds.close));

    if (patterned) return .passed;
    if (inside + 0 <= cap) return .passed;
    if (block) return .refused;
    if (listed) return .refused;
    if (!soles) return .refused;
    return if (wide.sole_free(
        emitter,
        .{ .close = bounds.close, .open = bounds.scan },
    )) .passed else .refused;
}

fn inner_range(emitter: *const Emitter, pair: core.Pair) ?struct { u32, u32 } {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const first = emit.ahead_of(emitter, pair.open) orelse return null;
    const last = emit.back_of(emitter, pair.close) orelse return null;

    if (first >= pair.close) return null;
    if (last <= pair.open) return null;
    return .{ first, last };
}

pub fn flattened_frame(position: u32) Frame {
    assert(position < std.math.maxInt(u32));

    const frame: Frame = .{
        .flattened = .{ .position = position, .open = position, .phase = .start },
    };

    assert(frame.flattened.phase == .start);

    return frame;
}

fn flattened_step(emitter: *const Emitter, frame: *Flattened, returned: bool) Step {
    assert(frame.position < emitter.count);
    assert(frame.open < emitter.count);

    switch (frame.phase) {
        .start => {
            return .{ .done = false };
        },
        .arm => {
            if (returned) return .{ .done = true };

            frame.phase = .lambda;

            return .{ .call = .{ .lambdas = lambdas_frame(frame.open) } };
        },
        .lambda => return .{ .done = returned },
    }
}

fn flattens_step(emitter: *const Emitter, frame: *Flattens, answer: ?Answer) Step {
    assert(frame.open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);
    if (frame.phase == .start) assert(answer == null);

    switch (frame.phase) {
        .start => {
            if (!flattens_arm(emitter, frame)) return .{ .done = false };

            frame.phase = .parted;

            return .{ .call = parted_frame(emitter, .{ .end = frame.last, .from = frame.first }) };
        },
        .parted => {
            if (!flattens_stop(emitter, frame, point_of(answer))) return .{ .done = false };

            frame.phase = .run;

            return .{ .call = capped_frame(
                emitter,
                .{ .from = frame.first, .to = frame.last },
                .{ .skips = false, .soles = true },
            ) };
        },
        .run => return flattens_run(emitter, frame, verdict_of(answer)),
    }
}

fn flattens_run(emitter: *const Emitter, frame: *const Flattens, returned: bool) Step {
    assert(frame.phase == .run);
    assert(frame.head < frame.arrow);

    if (frame.inside) {
        if (!returned) return .{ .done = false };
    }

    const head = frame.head;
    const seated = returned and arm_seated(
        emitter,
        .{ .arrow = frame.arrow, .first = frame.first, .head = head, .last = frame.last },
    );
    if (seated) return .{ .done = false };
    return .{ .done = arm_fits(
        emitter,
        .{ .arrow = frame.arrow, .first = frame.first, .head = frame.head, .stop = frame.stop },
    ) };
}

fn flattens_arm(emitter: *const Emitter, frame: *Flattens) bool {
    assert(frame.open < emitter.count);
    assert(frame.phase == .start);

    const open = frame.open;
    const arrow = emit.back_of(emitter, open) orelse return false;
    if (!walk.eql(emitter.tokens[arrow].text(emitter.source), "=>")) return false;

    const close = emit.closing(emitter, open) orelse return false;
    const first, const last = inner_range(emitter, .{ .close = close, .open = open }) orelse
        return false;
    const head = arm_head(emitter, arrow) orelse return false;
    const token = emitter.tokens[first];
    const multiline = std.mem.findScalar(u8, token.text(emitter.source), '\n') != null;
    const spilled = first == last and token.kind == .string and multiline;

    if (head >= arrow) return false;
    if (spilled) return false;
    if (line.word_is(emitter, first, arm_blocks)) return false;
    if (measure.arm_guarded(emitter, .{ .arrow = arrow, .head = head })) return false;
    if (arm_called(emitter, last)) return false;
    if (!simple_body(emitter, .{ .first = first, .last = last })) return false;
    if (!arm_plain(emitter, .{ .first = first, .last = last })) return false;

    frame.head = head;
    frame.arrow = arrow;
    frame.first = first;
    frame.last = last;

    return true;
}

fn flattens_stop(emitter: *const Emitter, frame: *Flattens, parted: ?u32) bool {
    assert(frame.first <= frame.last);
    assert(frame.head < frame.arrow);
    if (parted) |held| assert(held < emitter.count);

    const first = frame.first;
    const last = frame.last;
    const opened = arm_open(emitter, .{ .first = first, .last = last });
    const branched = wide.branch_stop(emitter, parted, last);
    const both = branched != null and opened != null;
    const stop = if (both) @min(branched.?, opened.?) else branched orelse opened;
    const awaited = stop != null;

    if (awaited) {
        if (!arm_extendable(emitter, .{ .first = first, .last = last })) return false;
    }

    frame.stop = stop orelse null orelse last;
    frame.inside = !awaited;

    if (stop) |bracket| return arm_extends(emitter, .{ .last = last, .open = bracket });
    return true;
}

fn arm_extendable(emitter: *const Emitter, bounds: struct { first: u32, last: u32 }) bool {
    assert(bounds.first <= bounds.last);
    assert(bounds.last < emitter.count);

    var end = bounds.last;

    for (0..define_scan_max) |_| {
        if (end <= bounds.first) break;
        if (!walk.eql(emitter.tokens[end].text(emitter.source), "?")) break;

        end = emit.back_of(emitter, end) orelse return true;
    }

    const kind = emitter.tokens[end].kind;
    const named = kind == .identifier or kind == .keyword or kind == .number;
    if (!named) return true;
    if (end <= bounds.first) return true;

    const held = emit.back_of(emitter, end) orelse return true;
    return !emit.is_dot(emitter, held);
}

fn arm_plain(emitter: *const Emitter, bounds: struct { first: u32, last: u32 }) bool {
    assert(bounds.first <= bounds.last);
    assert(bounds.last < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.first;

    for (0..define_scan_max) |_| {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (worded(arm_assigns, emitter.tokens[scan].text(emitter.source))) return false;
        } else {}

        if (scan >= bounds.last) return true;

        scan = emit.ahead_of(emitter, scan) orelse return true;
    }

    return true;
}

fn simple_body(emitter: *const Emitter, bounds: struct { first: u32, last: u32 }) bool {
    assert(bounds.first <= bounds.last);
    assert(bounds.last < emitter.count);

    if (walk.eql(emitter.tokens[bounds.first].text(emitter.source), "#")) return false;

    var depth: u32 = 0;
    var scan = bounds.first;

    for (0..define_scan_max) |_| {
        const kind = emitter.tokens[scan].kind;
        if (kind == .comment) return false;

        if (depth == 0) {
            if (kind.eql(.{ .punctuation = .semicolon })) return false;
        }

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else {}

        if (scan >= bounds.last) return true;

        scan = emit.ahead_of(emitter, scan) orelse return true;
    }

    return false;
}

fn flat_end(emitter: *const Emitter, close: u32) u32 {
    assert(close < emitter.count);

    const frame = end_frame(close);
    const end = point_of(evaluated(emitter, &frame)) orelse close;

    assert(end >= close);

    return end;
}

fn end_frame(close: u32) Frame {
    assert(close < std.math.maxInt(u32));

    const frame: Frame = .{ .end = .{
        .close = close,
        .scan = close,
        .held = close,
        .head = close,
        .steps = 0,
        .phase = .scan,
    } };

    assert(frame.end.phase == .scan);

    return frame;
}

fn end_step(emitter: *const Emitter, frame: *End, answer: ?Answer) Step {
    assert(frame.scan >= frame.close);
    assert(frame.steps <= define_scan_max);
    if (answer) |held| assert(held == .verdict);

    switch (frame.phase) {
        .scan => {},
        .braced => {
            if (!verdict_of(answer)) {
                const probe =
                    wide.probe_of(.chained_over, .{ .open = frame.head, .point = frame.held });

                frame.phase = .chained;

                return .{ .call = .{ .probe = probe } };
            }

            frame.scan = frame.held;
            frame.steps += 1;
        },
        .chained => {
            if (verdict_of(answer)) return .{ .found = frame.scan };

            frame.scan = frame.held;
            frame.steps += 1;
        },
    }

    frame.phase = .scan;

    return end_scan(emitter, frame);
}

fn end_scan(emitter: *const Emitter, frame: *End) Step {
    assert(frame.phase == .scan);
    assert(frame.scan < emitter.count);

    while (frame.steps < define_scan_max) : (frame.steps += 1) {
        const scan = frame.scan;
        const held = emit.ahead_of(emitter, scan) orelse return .{ .found = scan };

        assert(held > scan);

        if (body.parts_at(
            emitter,
            .{ .position = held, .previous = scan },
        )) return .{ .found = scan };
        if (own.line_comment(emitter, held)) return .{ .found = scan };

        frame.scan = held;
    }

    return .{ .found = frame.scan };
}

pub fn literal_joined(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (open < emitter.line_first) return false;
    if (!wide.valued_brace(emitter, open)) return false;

    const close = closing_of(emitter, open) orelse return false;
    const end = flat_end(emitter, close);
    const width = flat_width(emitter, .{ .from = emitter.line_first, .to = end }) orelse
        return false;
    const room = emitter.printed * emitter.options.indent_width + width;

    assert(close > open);

    if (room > emitter.options.line_width) return false;
    return capped_spans(emitter, .{ .from = emitter.line_first, .to = close });
}

pub fn paren_joined(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.chain_simples) return false;

    const open = paren_joined_open(emitter, step) orelse return false;
    if (list.calling(emitter, open)) return false;
    if (split.headed(emitter, open)) return false;
    if (comment.jump_paren(emitter, open)) return false;

    const close = closing_of(emitter, open) orelse return false;
    if (list.paren_operated(emitter, .{ .close = close, .open = open })) return true;
    if (paren_ternaried(emitter, .{ .close = close, .open = open })) return true;
    if (paren_literal(emitter, .{ .close = close, .open = open })) return true;
    if (paren_function(emitter, open)) return true;
    return list.cast_branch_paren(emitter, .{ .close = close, .open = open });
}

pub fn paren_function(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!split.unsourced(emitter)) return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, open)) return false;
    if (split.headed(emitter, open)) return false;
    if (comment.jump_paren(emitter, open)) return false;
    if (own.lambda_paren(emitter, open)) return false;
    if (curry.curried_callee(emitter, open) != null) return false;
    if (curry.cast_function(emitter, open)) return false;

    var head = emit.ahead_of(emitter, open) orelse return false;

    if (line.word_is(emitter, head, &.{"async"})) {
        head = emit.ahead_of(emitter, head) orelse return false;
    }

    if (line.word_is(emitter, head, &.{ "class", "function", "new" })) return true;
    if (emitter.tokens[head].is_punctuation(.paren_open)) return own.lambda_paren(emitter, head);

    const arrow = emit.ahead_of(emitter, head) orelse return false;
    return line.word_is(emitter, arrow, &.{"=>"});
}

fn paren_joined_open(emitter: *const Emitter, step: core.Step) ?u32 {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (emitter.tokens[step.previous].is_punctuation(.paren_open)) return step.previous;

    if (emitter.tokens[step.position].is_punctuation(.paren_close)) {
        return emitter.brackets.open_of(step.position);
    }

    return null;
}

fn flat_width(emitter: *const Emitter, bounds: core.Bounds) ?u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.to <= emitter.count);

    if (core.memo_found(
        emitter,
        .flat_width,
        .{ .argument = bounds.to, .position = bounds.from },
    )) |answer| {
        return if (answer == core.memo_none) null else answer;
    }

    const held = flat_width_scanned(emitter, bounds);

    core.memo_store(
        emitter,
        .flat_width,
        .{ .answer = held orelse core.memo_none, .argument = bounds.to, .position = bounds.from },
    );

    return held;
}

fn flat_width_scanned(emitter: *const Emitter, bounds: core.Bounds) ?u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);

    const first = emitter.tokens[bounds.from];
    var width = walk.token_columns(emitter.source, first);
    var scan = bounds.from;

    for (0..define_scan_max) |_| {
        if (scan >= bounds.to) return width;

        const next = emit.ahead_of(emitter, scan) orelse return null;
        const token = emitter.tokens[next];
        const text = token.text(emitter.source);

        assert(next > scan);

        if (token.kind == .comment) return null;
        if (std.mem.findScalar(u8, text, '\n') != null) return null;
        if (walk.eql(text, "#")) return null;

        const dropped = flat_dropped(emitter, next) or flat_angle_dropped(emitter, next);

        if (!dropped) {
            const held = emitter.tokens[scan];
            const gapped = token.offset > held.end() and !wide.flat_glued(
                emitter,
                .{ .next = next, .scan = scan },
            );
            const gap: u32 = @intFromBool(gapped);

            width += gap + walk.token_columns(emitter.source, token);
        }

        scan = next;
    }

    return null;
}

pub fn flat_angle_dropped(emitter: *const Emitter, next: u32) bool {
    assert(next < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.tokens[next].is_punctuation(.comma)) return false;

    const found = emit.ahead_of(emitter, next) orelse return false;
    if (!list.closes_angle(emitter.tokens[found].text(emitter.source))) return false;
    if (angle_head(emitter, found) == null) return false;
    if (!emitter.policy.angle_calls) return true;
    return angle_comma_dropped(emitter, next);
}

pub fn flat_dropped(emitter: *const Emitter, next: u32) bool {
    assert(next < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.tokens[next].is_punctuation(.comma)) return false;

    const found = emit.ahead_of(emitter, next) orelse return false;
    if (!walk.is_close(emitter.tokens[found].kind)) return false;

    return true;
}

pub fn angle_opened(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    if (!emitter.policy.angle_spreads) return;
    if (emitter.angled == core.angle_depth_max) return;
    if (!walk.eql(emitter.tokens[position].text(emitter.source), "<")) return;

    const cast = angle_opened_cast(emitter, position);

    if (!cast) {
        if (!angle_generic(emitter, position)) {
            if (!arrow_type_list(emitter, position)) return;
        }
    }

    if (tmpl.holed(emitter)) return;

    const close = angle_close(emitter, position) orelse return;
    const head = emit.ahead_of(emitter, position) orelse return;
    if (head >= close) return;

    if (cast) {
        if (split.unsourced(emitter)) {
            try wrap.wraps(emitter, position);

            emitter.cast_wrapped = position;
        }

        return cast_angle_opened(
            emitter,
            .{ .close = close, .head = head, .position = position },
        );
    }

    try angle_opened_listed(emitter, .{ .close = close, .head = head, .position = position });
}

fn angle_opened_cast(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.angled < core.angle_depth_max);

    if (angle_generic(emitter, position)) return false;
    if (tmpl.holed(emitter)) return false;
    if (tmpl.template_piece(emitter, position)) return false;
    return wrap.cast_grouped(emitter, position);
}

fn angle_opened_listed(
    emitter: *Emitter,
    bounds: struct { close: u32, head: u32, position: u32 },
) error{Overflow}!void {
    assert(bounds.position < bounds.head);
    assert(bounds.head < bounds.close);
    assert(emitter.angled < core.angle_depth_max);

    const returned = angle_opened_returned(emitter, bounds.position);
    const parameters = !emit.roled(emitter, bounds.position, brace.role_type);

    if (returned) return;
    if (angle_crossed(emitter, .{ .close = bounds.close, .open = bounds.position })) return;

    if (!parameters) {
        if (!own.annotated_arrow_angle(emitter, bounds.close)) {
            if (angle_hugged(emitter, .{ .close = bounds.close, .head = bounds.head })) return;
        }
    }

    const trailed = angle_opened_trailed(emitter, bounds.close);
    const commas = !trailed and
        unite.angle_commas(emitter, .{ .close = bounds.close, .open = bounds.position });
    const headed = angle_opened_headed(emitter, bounds.position);

    emitter.angles[emitter.angled] = .{
        .close = bounds.close,
        .depth = emitter.brackets.angles_at(bounds.head),
        .nest = emitter.depth,
        .open = bounds.position,
        .commas = commas,
        .trailed = trailed,
        .headed = headed,
    };

    emitter.angled += 1;

    if (hug.cast_type_hugged(emitter, bounds.position)) try emitter.document.push(.hugs);

    if (angle_opened_hugged(emitter, bounds.position)) {
        emitter.assign_hug = false;

        try emitter.document.push(.hugs);
    } else if (emitter.assign_hug) {
        const settled = angle_opened_assigned(emitter, bounds.position) and
            angle_poorly(emitter, bounds.position);

        if (settled) emitter.assign_hug = false;
    } else {}

    const element =
        angle_edge(emitter, parameters, .{ .close = bounds.close, .open = bounds.position });

    if (headed) try emitter.document.push(.indent);

    try emitter.document.push(.group_open);
    try line.opens_broken(emitter);
    try emitter.document.push(element);
}

fn angle_opened_returned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.angled < core.angle_depth_max);

    if (!unite.angle_returned(emitter, position)) return false;
    if (unite.union_return_breaks(emitter, position)) return false;
    if (unite.angle_return_expanded(emitter, position)) return false;
    return !angle_return_hugged(emitter, position);
}

fn angle_opened_trailed(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.angled < core.angle_depth_max);

    const held = emit.back_of(emitter, close) orelse return false;

    assert(held < close);

    if (!emitter.tokens[held].is_punctuation(.comma)) return false;
    return !angle_comma_dropped(emitter, held);
}

fn angle_opened_headed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    if (angle_headed(emitter, position)) return true;
    if (unite.intersect_angled(emitter, position)) return true;
    return interface_extended(emitter, position);
}

fn angle_opened_hugged(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    if (!emitter.assign_hug) return false;
    if (!angle_opened_assigned(emitter, position)) return false;
    if (angle_poorly(emitter, position)) return false;

    if (emitter.typed) {
        if (angle_aliased(emitter, position)) return false;
    }

    return !angle_branched(emitter, position);
}

fn angle_opened_assigned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    for (emitter.assigned[0..emitter.assigns]) |assigned| {
        if (position < assigned.close) return true;
    }

    return false;
}

fn angle_edge(emitter: *const Emitter, parameters: bool, pair: core.Pair) ir.Element {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (unite.angle_comments(emitter, pair)) return .hard_line;
    if (!parameters) return .soft_line;
    if (cast_entry_wide(emitter, pair.close)) return .hard_line;
    if (list.hugged_parameters_wide(emitter, pair.close)) return .hard_line;
    return .soft_line;
}

fn cast_entry_wide(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.depth <= brace.nest_depth_max);

    if (emitter.depth == 0) return false;

    const frame = line.frame(emitter);
    if (frame.kind != .block_start) return false;
    if (!cast_classed(emitter, frame.open)) return false;

    const parameters = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[parameters].is_punctuation(.paren_open)) return false;

    const body_open = signature_brace(emitter, parameters) orelse return false;

    const width = emitter.printed * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = emitter.line_first, .to = body_open });

    return width > emitter.options.line_width;
}

fn cast_classed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const word = cast_classed_word(emitter, open) orelse return false;
    var scan = emit.back_of(emitter, word);
    var leads: u32 = 0;

    while (leads < cast_class_leads_max) : (leads += 1) {
        const held = scan orelse break;
        const text = emitter.tokens[held].text(emitter.source);
        const leading = walk.eql(text, "(") or walk.eql(text, "new");
        if (!leading) break;

        scan = emit.back_of(emitter, held);
    }

    const held = scan orelse return false;
    if (!walk.eql(emitter.tokens[held].text(emitter.source), ">")) return false;
    return wrap.cast_open(emitter, held) != null;
}

fn cast_classed_word(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);

    const word = body.declared_word(emitter, open) orelse return null;
    if (!walk.eql(emitter.tokens[word].text(emitter.source), "class")) return null;
    return word;
}

fn cast_angle_opened(
    emitter: *Emitter,
    bounds: struct { close: u32, head: u32, position: u32 },
) error{Overflow}!void {
    assert(bounds.position < emitter.count);
    assert(bounds.close < emitter.count);
    assert(bounds.head < emitter.count);
    assert(emitter.angled < core.angle_depth_max);

    emitter.angles[emitter.angled] = .{
        .close = bounds.close,
        .depth = emitter.brackets.angles_at(bounds.head),
        .nest = emitter.depth,
        .open = bounds.position,
        .commas = false,
        .trailed = angle_opened_trailed(emitter, bounds.close),
        .headed = false,
    };

    emitter.angled += 1;

    try emit.assigns_closed(emitter, bounds.position);
    try emitter.document.push(.group_open);
    try line.opens_broken(emitter);
    try emitter.document.push(.soft_line);
}

fn angle_branched(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    if (emitter.assigns == 0) return false;

    const equals = emitter.assigned[emitter.assigns - 1].equals;
    var depth: u32 = 0;
    var scan = equals + 1;

    while (scan < position) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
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
            if (angle_branched_mark(emitter, token, scan)) return true;
        } else {}

        scan += 1;
    }

    return false;
}

fn angle_branched_mark(emitter: *const Emitter, token: Token, scan: u32) bool {
    assert(scan < emitter.count);
    assert(token.end() <= emitter.source.len);

    if (!walk.eql(token.text(emitter.source), "?")) return false;
    return !tern.optional(emitter, scan);
}

fn angle_headed(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const name = emit.back_of(emitter, open) orelse return false;
    if (emitter.tokens[name].kind != .identifier) return false;

    const keyword = emit.back_of(emitter, name) orelse return false;

    assert(keyword < name);

    if (!walk.eql(emitter.tokens[keyword].text(emitter.source), "class")) return false;
    return heritage.both(emitter, keyword);
}

fn interface_extended(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var name = emit.back_of(emitter, open) orelse return false;
    if (emitter.tokens[name].kind != .identifier) return false;

    for (0..qualified_name_max) |_| {
        name = interface_qualified(emitter, name) orelse break;
    }

    const extends = emit.back_of(emitter, name) orelse return false;
    if (!walk.eql(emitter.tokens[extends].text(emitter.source), "extends")) return false;
    if (!interface_extended_named(emitter, extends)) return false;
    return emitter.line_first < extends;
}

fn interface_qualified(emitter: *const Emitter, name: u32) ?u32 {
    assert(name < emitter.count);
    assert(emitter.tokens[name].kind == .identifier);

    const dot = emit.back_of(emitter, name) orelse return null;
    if (!emit.is_dot(emitter, dot)) return null;

    const held = emit.back_of(emitter, dot) orelse return null;
    if (emitter.tokens[held].kind != .identifier) return null;
    return held;
}

fn interface_extended_named(emitter: *const Emitter, extends: u32) bool {
    assert(extends < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const close = emit.back_of(emitter, extends) orelse return false;
    if (!walk.eql(emitter.tokens[close].text(emitter.source), ">")) return false;

    const angle = tern.angle_opening(emitter, close) orelse return false;
    const id = emit.back_of(emitter, angle) orelse return false;
    const held = emit.back_of(emitter, id) orelse return false;

    return walk.eql(emitter.tokens[held].text(emitter.source), "interface");
}

fn angle_aliased(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    var held = emitter.assigns;

    while (held > 0) {
        held -= 1;

        const assigned = emitter.assigned[held];
        if (open < assigned.close) return own.alias_conditional(emitter, assigned.equals) != null;
    }

    return false;
}

fn angle_poorly(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    const close = angle_close(emitter, open) orelse return false;
    const paren = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return false;

    const end = closing_of(emitter, paren) orelse return false;

    if (emit.ahead_of(emitter, paren) != end) {
        if (!list.slight_worded(emitter, .{ .close = end, .position = paren })) return false;
    }

    const equals = angle_poorly_equals(emitter, open) orelse return false;
    const assigned = emit.ahead_of(emitter, equals) orelse return false;
    const first = emit.ahead_of(emitter, open) orelse return false;

    if (walk.eql(emitter.tokens[assigned].text(emitter.source), "new")) {
        if (angle_hugged(emitter, .{ .close = close, .head = first })) return true;
        return angle_worded(emitter, .{ .close = close, .first = first });
    }

    const head = angle_poorly_prefixed(emitter, assigned) orelse return false;
    const stop = emit.back_of(emitter, open) orelse return false;

    if (angle_complex(emitter, .{ .close = close, .first = first })) return false;
    return access.member_slight(emitter, .{ .head = head, .stop = stop });
}

fn angle_poorly_equals(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    var held = emitter.assigns;

    while (held > 0) {
        held -= 1;

        const assigned = emitter.assigned[held];
        if (open < assigned.close) return assigned.equals;
    }

    return null;
}

fn angle_poorly_prefixed(emitter: *const Emitter, assigned: u32) ?u32 {
    assert(assigned < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var head = assigned;

    for (0..angle_prefix_max) |_| {
        if (!worded(angle_prefixes, emitter.tokens[head].text(emitter.source))) break;

        head = emit.ahead_of(emitter, head) orelse return null;
    }

    return head;
}

fn angle_worded(emitter: *const Emitter, bounds: struct { close: u32, first: u32 }) bool {
    assert(bounds.first <= bounds.close);
    assert(bounds.close < emitter.count);

    var words: u32 = 0;
    var scan = bounds.first;

    while (scan < bounds.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        if (token.kind == .comment) continue;

        if (token.kind != .newline) {
            if (token.length > 0) words += 1;
        }
    }

    return words == 1;
}

pub fn angle_complex(emitter: *const Emitter, bounds: struct { close: u32, first: u32 }) bool {
    assert(bounds.first <= bounds.close);
    assert(bounds.close < emitter.count);

    if (emitter.tokens[bounds.first].kind == .block_start) {
        const shut = closing_of(emitter, bounds.first) orelse return true;
        if (emit.ahead_of(emitter, shut) == bounds.close) return true;
    }

    var depth: u32 = 0;
    var scan = bounds.first;

    while (scan < bounds.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const text = token.text(emitter.source);
        const opens = bind.bracket_opens(emitter, scan) or walk.eql(text, "<");

        if (opens) {
            depth += 1;

            continue;
        }

        if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (list.closes_angle(text)) {
            depth -|= @as(u32, @intCast(text.len));
        } else if (depth == 0) {
            if (worded(angle_separators, text)) return true;
        } else {}
    }

    return false;
}

pub fn angle_closed(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    if (emitter.angled == 0) return;
    if (emitter.angles[emitter.angled - 1].close != position) return;

    const text = emitter.tokens[position].text(emitter.source);
    const deepest = emitter.brackets.angles_at(position);
    const commented = angle_closed_commented(emitter, position);

    for (0..text.len) |index| {
        try angle_closed_step(
            emitter,
            .{ .deepest = deepest, .position = position, .step = @intCast(index) },
            commented,
        );
    }

    emitter.angle_owed = 1;
    emitter.previous = position;
    emitter.resume_at = position + 1;
    emitter.suppress_space = false;
}

fn angle_closed_commented(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.angled > 0);

    const held = emit.back_of(emitter, position) orelse return false;
    const token = emitter.tokens[held];
    if (token.kind != .comment) return false;
    if (std.mem.startsWith(u8, token.text(emitter.source), "//")) return true;
    return angle_commented(emitter, .{ .position = position, .previous = held });
}

fn angle_closed_step(
    emitter: *Emitter,
    bounds: struct { deepest: u32, position: u32, step: u32 },
    commented: bool,
) error{Overflow}!void {
    assert(bounds.position < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);
    assert(bounds.deepest < std.math.maxInt(u32));
    assert(bounds.step <= step_max);

    const angle = angle_closed_armed(
        emitter,
        .{ .deepest = bounds.deepest, .position = bounds.position, .step = bounds.step },
    );

    if (angle) |armed| {
        if (armed.commas) try emitter.document.push(.{ .if_broken = emitter.comma });

        try line.closes_broken(emitter);

        if (!commented) try emitter.document.push(.soft_line);
    }

    try emitter.document.push(.{ .text = .{ .source = .literal, .span = emitter.angle } });

    const armed = angle orelse return;

    try emitter.document.push(.group_close);

    if (armed.headed) try emitter.document.push(.dedent);
}

fn angle_closed_armed(
    emitter: *Emitter,
    bounds: struct { deepest: u32, position: u32, step: u32 },
) ?core.Angle {
    assert(bounds.position < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);
    assert(bounds.deepest == emitter.brackets.angles_at(bounds.position));
    assert(bounds.step < emitter.tokens[bounds.position].length);

    if (emitter.angled == 0) return null;

    const angle = emitter.angles[emitter.angled - 1];
    if (angle.close != bounds.position) return null;
    if (angle.depth != bounds.deepest - bounds.step) return null;

    emitter.angled -= 1;

    return angle;
}

pub fn angle_ended(emitter: *Emitter) bool {
    assert(emitter.angle_owed <= 1);

    const owed = emitter.angle_owed;

    emitter.angle_owed = 0;

    assert(emitter.angle_owed == 0);

    return owed > 0;
}

pub fn angle_spread(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    if (emitter.angled == 0) return false;

    const angle = emitter.angles[emitter.angled - 1];
    if (position > angle.close) return false;
    if (emitter.depth != angle.nest) return false;
    return emitter.brackets.angles_at(position) >= angle.depth;
}

pub fn angle_object_edge(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < step.position);

    if (!split.unsourced(emitter)) return false;

    const opened = emitter.tokens[step.position].kind == .block_start;
    const closed = list.closes_angle(emitter.tokens[step.position].text(emitter.source));

    const angle = if (opened)
        emit.back_of(emitter, step.position) orelse return false
    else if (closed)
        tern.angle_opening(emitter, step.position) orelse return false
    else
        return false;

    const head = emit.ahead_of(emitter, angle) orelse return false;
    if (emitter.tokens[head].kind != .block_start) return false;
    if (!walk.eql(emitter.tokens[angle].text(emitter.source), "<")) return false;
    if (!angle_generic(emitter, angle)) return false;

    const close = angle_close(emitter, angle) orelse return false;
    return angle_hugged(emitter, .{ .close = close, .head = head });
}

pub fn angle_commented(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (emitter.tokens[step.previous].kind != .comment) return false;
    if (!angle_spread(emitter, step.position)) return false;
    return body.parts_at(emitter, step);
}

pub fn angle_comment_level(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const previous = emitter.previous orelse return null;

    assert(previous < position);

    if (!angle_commented(emitter, .{ .position = position, .previous = previous })) return null;

    assert(emitter.angled > 0);

    const head = angle_head(emitter, position) orelse emitter.angles[emitter.angled - 1].open;
    const paren = unite.angle_return_paren(emitter, head) orelse head;
    return lead.leveled_at(emitter, emitter.brackets.open_of(paren) orelse head);
}

pub fn angle_lined(emitter: *const Emitter, previous: u32) bool {
    assert(previous < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    if (emitter.angled == 0) return false;

    const angle = emitter.angles[emitter.angled - 1];

    if (previous >= angle.close) return false;
    if (emitter.brackets.angles_at(previous) != angle.depth) return false;

    const held = emit.ahead_of(emitter, previous) orelse return false;

    if (emitter.tokens[previous].is_punctuation(.comma)) {
        return !angle.trailed or held != angle.close;
    }

    const casted = own.line_comment(emitter, held) and
        wrap.cast_open(emitter, angle.close) != null;

    if (casted) return false;
    return comment.standing_last(emitter, .{ .from = previous, .to = angle.close });
}

pub fn angle_head(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const depth = emitter.brackets.angles_at(position);
    if (depth == 0) return null;

    var scan = position;

    for (0..define_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;

        assert(held < scan);

        if (walk.is_close(kind)) {
            scan = emitter.brackets.open_of(held) orelse return null;

            continue;
        }

        if (emitter.brackets.angles_at(held) < depth) {
            if (angle_generic(emitter, held)) return held;
            return null;
        }

        scan = held;
    }

    return null;
}

pub fn angle_generic(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return false;

    const before = emit.back_of(emitter, open) orelse return false;
    const token = emitter.tokens[before];

    assert(before < open);

    if (angle_named(emitter, token)) {
        if (walk.eql(token.text(emitter.source), "function")) return true;
        if (token.end() == emitter.tokens[open].offset) return true;
    }

    if (walk.eql(token.text(emitter.source), "?.")) return true;

    if (walk.eql(token.text(emitter.source), "?.")) return true;

    if (walk.eql(token.text(emitter.source), "*")) {
        const word = emit.back_of(emitter, before) orelse return false;
        if (walk.eql(emitter.tokens[word].text(emitter.source), "function")) return true;
    }

    return unite.angle_signed(emitter, open);
}

fn angle_named(emitter: *const Emitter, token: Token) bool {
    assert(token.end() <= emitter.source.len);
    assert(emitter.count <= emitter.tokens.len);

    const text = token.text(emitter.source);

    if (token.kind == .identifier) return true;
    if (token.kind == .keyword) return true;
    if (token.is_punctuation(.bracket_close)) return true;
    if (token.is_punctuation(.paren_close)) return true;
    if (walk.eql(text, "::")) return true;
    return list.closes_angle(text);
}

pub fn arrow_type_list(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!walk.eql(emitter.tokens[open].text(emitter.source), "<")) return false;

    const close = angle_close(emitter, open) orelse return false;
    const paren = emit.ahead_of(emitter, close) orelse return false;
    if (!emitter.tokens[paren].is_punctuation(.paren_open)) return false;

    const shut = closing_of(emitter, paren) orelse return false;
    return own.arrow_typed_ahead(emitter, shut) != null;
}

pub fn angle_close(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (core.memo_option(emitter, .angle_close, open)) |found| return found.value;

    const close = angle_close_scanned(emitter, open);

    core.memo_store_option(emitter, .angle_close, open, close);

    return close;
}

fn angle_close_scanned(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const depth = emitter.brackets.angles_at(open);
    var held = open;
    var scan = open;

    for (0..emitter.count) |_| {
        const found = emit.ahead_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[found].kind;

        assert(found > scan);

        if (emitter.brackets.angles_at(found) <= depth) {
            if (list.closes_angle(emitter.tokens[held].text(emitter.source))) return held;
            return null;
        }

        if (tmpl.template_body(emitter, found)) |end| {
            held = end;
            scan = end;

            continue;
        }

        if (walk.is_open(kind)) {
            held = emitter.brackets.close_of(found) orelse return null;
            scan = held;

            continue;
        }

        held = found;
        scan = found;
    }

    return null;
}

fn angle_stop(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const outer = angle_head(emitter, pair.open);
    const parted = if (outer) |held| held < emitter.line_first else false;
    const base = emitter.brackets.angles_at(pair.open);
    var scan = pair.close;

    for (0..define_scan_max) |_| {
        const held = emit.ahead_of(emitter, scan) orelse return scan;
        const token = emitter.tokens[held];

        if (parted) {
            if (emitter.brackets.angles_at(held) < base) return scan;
            if (token.is_punctuation(.comma)) return held;
        }

        if (token.kind == .comment) return scan;
        if (body.parted_by(
            emitter,
            .{ .from = emitter.tokens[scan].end(), .to = token.offset },
        ) > 0) return scan;
        if (walk.eql(token.text(emitter.source), "=")) return held;

        if (imports.import_span(emitter, held)) |end| {
            scan = end;

            continue;
        }

        if (walk.is_open(token.kind)) {
            if (!angle_empty(emitter, held)) return held;
        }

        scan = held;
    }

    return scan;
}

fn angle_empty(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(walk.is_open(emitter.tokens[open].kind));

    const close = emitter.brackets.close_of(open) orelse return false;
    return emit.ahead_of(emitter, open) == close;
}

pub fn angle_joined(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.line_first < emitter.count);

    if (emitter.brackets.angles_at(position) == 0) return false;

    const open = angle_head(emitter, position) orelse return false;
    if (open < emitter.line_first) return false;

    if (emitter.angled < core.angle_depth_max) {
        if (angle_opened_returned(emitter, open)) return true;
    }

    const close = angle_close(emitter, open) orelse return false;
    const implemented = wide.implementation_angled(emitter, open);
    const stop = if (implemented) close else angle_stop(emitter, .{ .close = close, .open = open });
    const needed = angle_needed(emitter, .{ .close = close, .open = open, .stop = stop }) orelse
        return false;
    if (needed > emitter.options.line_width) return false;
    const start = measure.angle_line_start(emitter, open);
    return capped_spans(emitter, .{ .from = start, .to = close });
}

pub fn angle_needed(
    emitter: *const Emitter,
    bounds: struct { close: u32, open: u32, stop: u32 },
) ?u32 {
    assert(bounds.open < bounds.close);
    assert(bounds.close <= bounds.stop);

    const start = measure.angle_line_start(emitter, bounds.open);
    const implementation = wide.implementation_angled(emitter, bounds.open);
    const flat = flat_width(emitter, .{ .from = start, .to = bounds.stop }) orelse
        return null;
    const width = if (implementation)
        wide.implementation_width(emitter, .{ .close = bounds.close, .head = start })
    else
        flat;
    const reserved = wide.angle_reserved(emitter, .{ .open = bounds.open, .stop = bounds.stop });
    const trailing = flat_dropped(emitter, bounds.stop) or flat_angle_dropped(emitter, bounds.stop);
    const kept: u32 = @intFromBool(bounds.stop > bounds.close and trailing);
    const under = emitter.printed * emitter.options.indent_width;
    const total = under + width + reserved + kept;

    assert(total >= width);

    return total;
}

pub fn angle_tight(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    const text = emitter.tokens[step.position].text(emitter.source);
    const depth = emitter.brackets.angles_at(step.position);
    const less = walk.eql(emitter.tokens[step.previous].text(emitter.source), "<");
    const opened = less and depth > emitter.brackets.angles_at(step.previous);
    const closed = depth > 0 and list.closes_angle(text);
    const angled = opened or closed;
    if (!angled) return false;

    if (angle_joined(emitter, step.position)) return true;
    return angle_owned(emitter, step.position);
}

fn angle_crossed(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(emitter.wraps_owed <= core.wrap_depth_max);

    for (emitter.assigned[0..emitter.assigns]) |assigned| {
        const stop = assigned.close;

        if (stop > pair.open) {
            if (stop < pair.close) return true;
        }
    }

    for (emitter.wrapped[0..emitter.wraps_owed]) |wrapped| {
        const stop = wrapped.close;

        if (stop > pair.open) {
            if (stop < pair.close) return true;
        }
    }

    return false;
}

fn angle_owned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.angled <= core.angle_depth_max);

    if (emitter.angled == 0) return false;
    return position <= emitter.angles[emitter.angled - 1].close;
}

pub fn angle_dropped(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);

    if (!emitter.tokens[position].is_punctuation(.comma)) return false;

    const next = emit.ahead_of(emitter, position) orelse return false;

    assert(next > position);

    if (!list.closes_angle(emitter.tokens[next].text(emitter.source))) return false;
    return angle_joined(emitter, next);
}

pub fn angle_comma_dropped(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!emitter.policy.angle_calls) return false;
    if (!emitter.tokens[position].is_punctuation(.comma)) return false;

    const close = emit.ahead_of(emitter, position) orelse return false;
    if (!walk.eql(emitter.tokens[close].text(emitter.source), ">")) return false;

    const before = list.opening(emitter, .{ .depth = 1, .position = close }) orelse return false;
    const open = emit.ahead_of(emitter, before) orelse return false;

    if (!emitter.policy.arrow_commas) return true;
    if (!angle_comma_arrowed(emitter, .{ .before = before, .close = close })) return true;
    return angle_comma_counted(emitter, .{ .close = close, .open = open }) > 1;
}

fn angle_comma_arrowed(emitter: *const Emitter, bounds: struct { before: u32, close: u32 }) bool {
    assert(bounds.before < bounds.close);
    assert(bounds.close < emitter.count);

    if (wrap.cast_ended(emitter, bounds.before)) return false;

    const held = line.coding(emitter, bounds.close) orelse return false;
    return emitter.tokens[held].is_punctuation(.paren_open);
}

fn angle_comma_counted(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var commas: u32 = 0;

    for (pair.open + 1..pair.close) |index| {
        const token = emitter.tokens[index];
        const text = token.text(emitter.source);
        const opens = bind.bracket_opens(emitter, @intCast(index)) or walk.eql(text, "<");
        const closes = walk.is_close(token.kind) or walk.eql(text, ">");

        if (opens) {
            depth += 1;
        } else if (closes) {
            depth -|= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) commas += 1;
        } else {}
    }

    assert(commas < pair.close - pair.open);

    return commas;
}

fn lambda_chains(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const named = lambda_named(emitter, pair.open);
    const head = wide.chain_head(emitter, named);
    const last, const links, _ = wide.chain_end(emitter, head);

    if (links < 2) return true;
    if (head >= pair.open) return true;
    if (last <= pair.close) return true;

    const ahead = body.parted_by(
        emitter,
        .{ .from = emitter.tokens[head].end(), .to = emitter.tokens[pair.open].offset },
    );
    const behind = body.parted_by(
        emitter,
        .{ .from = emitter.tokens[pair.close].end(), .to = emitter.tokens[last].end() },
    );
    if (ahead + behind > 0) return true;

    const width = flat_width(emitter, .{ .from = head, .to = last }) orelse return false;
    return width -| lambda_braces <= 0;
}

fn lambda_named(emitter: *const Emitter, open: u32) u32 {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const frame = lambda_frame(emitter, open) orelse return open;
    return emit.back_of(emitter, frame) orelse open;
}

fn lambda_tries(emitter: *const Emitter, bounds: struct { close: u32, end: u32 }) u32 {
    assert(bounds.close < emitter.count);
    assert(bounds.end < emitter.count);

    var tries: u32 = 0;
    var scan = bounds.close;

    for (0..define_scan_max) |_| {
        assert(tries <= scan - bounds.close);

        const held = emit.ahead_of(emitter, scan) orelse return tries;
        if (held > bounds.end) return tries;

        tries += @intFromBool(walk.eql(emitter.tokens[held].text(emitter.source), "?"));
        scan = held;
    }

    assert(tries <= scan - bounds.close);

    return tries;
}

fn lambda_frame(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var depth: u32 = 0;
    var scan = open;

    for (0..define_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;

        if (walk.is_close(kind)) {
            depth += 1;
        } else if (bind.bracket_opens(emitter, held)) {
            if (depth == 0) {
                if (kind == .block_start) return null;
                return held;
            }

            depth -= 1;
        } else {}

        scan = held;
    }

    return null;
}

fn lambda_hugged(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var inner = true;
    var scan = open;

    for (0..brace.nest_depth_max) |_| {
        const frame = lambda_frame(emitter, scan) orelse return true;
        const close = closing_of(emitter, frame) orelse return true;
        const hugged = inner and lone_item(emitter, .{ .close = close, .open = frame });

        assert(frame < scan);

        if (!hugged) {
            if (!lambda_fits(emitter, .{ .close = close, .open = frame })) return false;
        }

        inner = false;
        scan = frame;
    }

    return false;
}

fn lambda_fits(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const first, const last = inner_range(emitter, pair) orelse return true;
    const width = flat_width(emitter, .{ .from = first, .to = last }) orelse return false;

    return width -| lambda_braces <= 0;
}

pub fn coded_before(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const held = emit.code_back_within(
        emitter,
        .{ .position = position, .steps_max = define_scan_max },
    ) orelse return null;

    assert(held < position);
    assert(emitter.tokens[held].kind != .comment);

    return held;
}

fn lone_item(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var scan = pair.open;

    for (0..define_scan_max) |_| {
        if (scan >= pair.close) return true;

        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 1) {
            const comma = kind.eql(.{ .punctuation = .comma });
            const listed = comma and emitter.brackets.angles_at(scan) == 0;
            if (listed) return false;
        } else {}

        scan = emit.ahead_of(emitter, scan) orelse return true;
    }

    return false;
}

pub fn lambda_bar(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const held = emit.back_of(emitter, open) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);
    if (walk.eql(text, "|")) return true;
    if (!walk.eql(text, "||")) return false;

    const found = emit.back_of(emitter, held) orelse return true;
    if (walk.is_open(emitter.tokens[found].kind)) return true;
    return worded(lambda_bar_heads, emitter.tokens[found].text(emitter.source));
}

fn shaped_frame(open: u32) Shaped {
    assert(open < std.math.maxInt(u32));

    const frame: Shaped = .{ .open = open, .first = 0, .last = 0, .phase = .start };

    assert(frame.phase == .start);

    return frame;
}

fn shaped_step(emitter: *const Emitter, frame: *Shaped, answer: ?Answer) Step {
    assert(frame.open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);
    if (frame.phase == .start) assert(answer == null);

    switch (frame.phase) {
        .start => {
            return .{ .done = false };
        },
        .run => {
            assert(frame.first <= frame.last);

            if (!verdict_of(answer)) return .{ .done = false };

            frame.phase = .parted;

            return .{ .call = parted_frame(emitter, .{ .end = frame.last, .from = frame.first }) };
        },
        .parted => return .{ .done = point_of(answer) == null },
    }
}

fn outer_brace(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var depth: u32 = 0;
    var scan = position;

    for (0..define_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;

        if (walk.is_close(kind)) {
            depth += 1;
        } else if (bind.bracket_opens(emitter, held)) {
            if (depth == 0) {
                if (kind == .block_start) return held;
                return null;
            }

            depth -= 1;
        } else {}

        scan = held;
    }

    return null;
}

fn flat_span(emitter: *const Emitter, bounds: core.Bounds) ?u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.to < emitter.count);

    const width = header_width(emitter, .{ .end = bounds.to, .from = bounds.from }) orelse
        return null;
    var given: u32 = 0;
    var scan = bounds.from;

    for (0..define_scan_max) |_| {
        if (scan >= bounds.to) {
            assert(width -| given < std.math.maxInt(u32));

            return width -| given;
        }

        if (emitter.tokens[scan].kind == .block_start) {
            if (lambda_bar(emitter, scan)) given += lambda_braces;
        }

        scan = emit.ahead_of(emitter, scan) orelse {
            assert(given < std.math.maxInt(u32));

            return width -| given;
        };
    }

    return null;
}

fn lambdas_frame(open: u32) Lambdas {
    assert(open < std.math.maxInt(u32));

    return .{
        .open = open,
        .close = 0,
        .first = 0,
        .last = 0,
        .held = open,
        .scan = open,
        .climbs = 0,
        .level = 0,
        .width = 0,
        .phase = .start,
    };
}

fn lambdas_step(emitter: *const Emitter, frame: *Lambdas, answer: ?Answer) Step {
    assert(frame.open < emitter.count);
    assert(frame.climbs <= brace.nest_depth_max);
    if (frame.phase == .start) assert(answer == null);

    switch (frame.phase) {
        .start => {
            return .{ .done = false };
        },
        .climb => {
            if (!verdict_of(answer)) return lambdas_tail(emitter, frame);

            frame.held = frame.scan;
            frame.climbs += 1;
        },
        .end => return lambdas_ended(emitter, frame, point_of(answer)),
        .run => {
            if (!verdict_of(answer)) return .{ .done = false };

            frame.phase = .parted;

            return .{ .call = parted_frame(emitter, .{ .end = frame.last, .from = frame.first }) };
        },
        .parted => {
            if (point_of(answer) != null) return .{ .done = false };

            const reach = frame.level * emitter.options.indent_width + frame.width;
            return .{ .done = reach <= emitter.options.line_width };
        },
    }

    return lambdas_climb(emitter, frame);
}

fn lambdas_climb(emitter: *const Emitter, frame: *Lambdas) Step {
    assert(frame.phase == .climb);
    assert(frame.climbs <= brace.nest_depth_max);

    if (frame.climbs == brace.nest_depth_max) return lambdas_tail(emitter, frame);

    const open = outer_brace(emitter, frame.scan) orelse return lambdas_tail(emitter, frame);

    frame.scan = open;

    return .{ .call = .{ .shaped = shaped_frame(open) } };
}

fn lambdas_tail(emitter: *const Emitter, frame: *Lambdas) Step {
    assert(frame.first <= frame.last);
    assert(frame.close > frame.open);
    assert(frame.close < emitter.count);

    frame.phase = .end;

    return .{ .call = end_frame(frame.close) };
}

fn lambdas_ended(emitter: *const Emitter, frame: *Lambdas, ended: ?u32) Step {
    assert(frame.phase == .end);
    assert(frame.close > frame.open);
    if (ended) |held| assert(held < emitter.count);

    const end = ended orelse return .{ .done = false };

    const head, const level = line_lead(emitter, frame.held) orelse
        .{ emitter.line_first, emitter.printed };

    const width = flat_span(emitter, .{ .from = head, .to = end }) orelse return .{ .done = false };
    const tries = lambda_tries(emitter, .{ .close = frame.close, .end = end });

    if (!lambda_hugged(emitter, frame.open)) return .{ .done = false };
    if (!lambda_chains(
        emitter,
        .{ .close = frame.close, .open = frame.open },
    )) return .{ .done = false };

    frame.level = level;
    frame.width = width + tries;
    frame.phase = .run;

    return .{ .call = capped_frame(
        emitter,
        .{ .from = frame.first, .to = frame.last },
        .{ .skips = true, .soles = false },
    ) };
}

pub fn arm_empty_level(emitter: *const Emitter, leading: u32) ?u32 {
    assert(leading < emitter.count);

    if (emitter.tokens[leading].kind != .block_end) return null;

    const open = emitter.brackets.open_of(leading) orelse return null;

    assert(open < leading);

    if (emit.ahead_of(emitter, open) != leading) return null;
    if (!armed_frame(emitter, open)) return null;

    const arrow = emit.back_of(emitter, open) orelse return null;
    const head = arm_head(emitter, arrow) orelse return null;

    return lead.leveled_at(emitter, head);
}

fn armed_frame(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    if (emitter.tokens[open].kind != .block_start) return false;
    return arm_brace(emitter, open);
}

fn arm_brace(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const held = emit.back_of(emitter, open) orelse return false;

    assert(held < open);

    return walk.eql(emitter.tokens[held].text(emitter.source), "=>");
}

fn arm_called(emitter: *const Emitter, last: u32) bool {
    assert(last < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!walk.is_close(emitter.tokens[last].kind)) return false;

    const open = emit.opened(emitter, last) orelse return false;
    const held = emit.back_of(emitter, open) orelse return false;

    return walk.eql(emitter.tokens[held].text(emitter.source), "!");
}

fn arm_seated(
    emitter: *const Emitter,
    bounds: struct { arrow: u32, first: u32, head: u32, last: u32 },
) bool {
    assert(bounds.head < bounds.arrow);
    assert(bounds.first <= bounds.last);

    const start = arm_start(emitter, .{ .arrow = bounds.arrow, .head = bounds.head });
    const pattern = header_width(emitter, .{ .end = bounds.arrow, .from = start }) orelse
        return false;
    const bodied = header_width(emitter, .{ .end = bounds.last, .from = bounds.first }) orelse
        return false;
    const seat = line.level_at(emitter, start) orelse emitter.printed;
    const under = seat * emitter.options.indent_width;
    const width = emitter.options.line_width;
    if (under + pattern + bodied + arm_margin <= width) return false;
    return under + emitter.options.indent_width + bodied + join_margin <= width;
}

fn arm_fits(
    emitter: *const Emitter,
    bounds: struct { arrow: u32, first: u32, head: u32, stop: u32 },
) bool {
    assert(bounds.head < bounds.arrow);
    assert(bounds.first <= bounds.stop);

    const start = arm_start(emitter, .{ .arrow = bounds.arrow, .head = bounds.head });
    const pattern = header_width(emitter, .{ .end = bounds.arrow, .from = start }) orelse
        return false;
    const bodied = header_width(emitter, .{ .end = bounds.stop, .from = bounds.first }) orelse
        return false;
    const level = line.level_at(emitter, start) orelse emitter.printed;
    const width = pattern + bodied + arm_margin + wide.chain_tried(
        emitter,
        .{ .head = bounds.first, .stop = bounds.stop },
    );

    return level * emitter.options.indent_width + width <= emitter.options.line_width;
}

fn arm_start(emitter: *const Emitter, bounds: struct { arrow: u32, head: u32 }) u32 {
    assert(bounds.head < bounds.arrow);
    assert(bounds.arrow < emitter.count);

    const found, _ = line_lead(emitter, bounds.arrow) orelse return bounds.head;
    if (found > bounds.head) return found;
    return bounds.head;
}

fn arm_open(emitter: *const Emitter, bounds: struct { first: u32, last: u32 }) ?u32 {
    assert(bounds.first <= bounds.last);
    assert(bounds.last < emitter.count);

    var scan = bounds.first;

    for (0..define_scan_max) |_| {
        if (scan >= bounds.last) return null;

        const next = emit.ahead_of(emitter, scan) orelse return null;
        const opens = walk.is_open(emitter.tokens[scan].kind);

        const extended = opens and
            body.parts_at(emitter, .{ .position = next, .previous = scan }) and
            arm_extends(emitter, .{ .last = bounds.last, .open = scan });

        if (extended) return scan;

        scan = next;
    }

    return null;
}

pub fn arm_extends(emitter: *const Emitter, bounds: struct { last: u32, open: u32 }) bool {
    assert(bounds.open < emitter.count);
    assert(bounds.last < emitter.count);

    var depth: u32 = 0;
    var scan = bounds.open;

    for (0..define_scan_max) |_| {
        const kind = emitter.tokens[scan].kind;

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;

            if (depth == 0) return arm_tail(emitter, .{ .close = scan, .last = bounds.last });
        } else {}

        if (scan >= bounds.last) return false;

        scan = emit.ahead_of(emitter, scan) orelse return false;
    }

    return false;
}

fn arm_tail(emitter: *const Emitter, bounds: struct { close: u32, last: u32 }) bool {
    assert(bounds.close < emitter.count);
    assert(bounds.last < emitter.count);

    var scan = bounds.close;

    for (0..define_scan_max) |_| {
        if (scan >= bounds.last) return scan == bounds.last;

        scan = emit.ahead_of(emitter, scan) orelse return false;

        const kind = emitter.tokens[scan].kind;
        const asked = walk.eql(emitter.tokens[scan].text(emitter.source), "?");
        const tail = walk.is_close(kind) or asked;
        if (!tail) return false;
    }

    return false;
}

fn arm_head(emitter: *const Emitter, arrow: u32) ?u32 {
    assert(arrow < emitter.count);

    const angles = emitter.brackets.angles_at(arrow);
    var depth: u32 = 0;
    var scan = arrow;

    for (0..define_scan_max) |_| {
        const held = emit.back_of(emitter, scan) orelse return null;
        const kind = emitter.tokens[held].kind;

        assert(held < scan);

        if (walk.is_close(kind)) {
            const block = depth == 0 and kind == .block_end;

            if (block) {
                const open = emit.opened(emitter, held) orelse return null;
                if (arm_brace(emitter, open)) return emit.code_onward(emitter, scan);

                scan = open;

                continue;
            }

            depth += 1;
        } else if (bind.bracket_opens(emitter, held)) {
            if (depth == 0) return emit.code_onward(emitter, scan);

            depth -= 1;
        } else if (depth == 0) {
            if (emitter.brackets.angles_at(held) == angles) {
                if (arm_separated(kind)) return emit.code_onward(emitter, scan);
            }
        } else {}

        scan = held;
    }

    return null;
}

fn arm_separated(kind: Token.Kind) bool {
    if (kind == .comment) return false;

    const result = kind.eql(.{ .punctuation = .comma }) or kind.eql(.{ .punctuation = .semicolon });

    if (result) assert(kind != .comment);
    if (kind == .identifier) assert(!result);

    return result;
}

pub fn joined_dot(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emit.is_dot(emitter, step.position)) return false;
    if (emit.ranges(emitter, step.position)) return false;

    if (span.chain_flatted(emitter, step.position)) return true;
    return false;
}

pub fn called_gap(emitter: *const Emitter, step: core.Step) bool {
    assert(step.position < emitter.count);
    assert(step.previous < emitter.count);

    if (!emitter.policy.chain_simples) return false;
    if (!emitter.tokens[step.position].is_punctuation(.paren_open)) return false;

    const held = emitter.tokens[step.previous];

    const closed = held.kind == .block_end or held.is_punctuation(.bracket_close) or
        held.is_punctuation(.paren_close);

    if (!closed) return false;

    const open = emitter.brackets.open_of(step.previous) orelse return false;
    if (emit.bodied(emitter, open)) return false;

    const word = emit.word_before(emitter, open) orelse return true;
    return !line.header_word(emitter, word);
}

pub fn closing_of(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.count);

    const token = emitter.tokens[position];
    if (walk.is_open(token.kind)) return emitter.brackets.close_of(position);
    if (walk.substituting(emitter.source, token)) return emitter.brackets.close_of(position);

    assert(token.kind != .block_start);

    return null;
}

pub fn line_lead(emitter: *const Emitter, position: u32) ?struct { u32, u32 } {
    assert(position < emitter.count);

    const found = line.at(emitter, position) orelse return null;

    assert(found.start > 0);

    return .{ found.start - 1, found.level };
}

fn worded(words: []const []const u8, text: []const u8) bool {
    assert(words.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (walk.eql(word, text)) return true;
    }

    return false;
}

pub fn lambda_room(emitter: *const Emitter, bounds: struct { brace_position: u32, open: u32 }) u32 {
    assert(bounds.open < emitter.count);
    assert(bounds.brace_position < emitter.count);

    const bar = emit.back_of(emitter, bounds.brace_position) orelse return 0;
    if (bar <= bounds.open) return 0;

    const text = emitter.tokens[bar].text(emitter.source);

    if (walk.eql(text, "||")) {
        assert(0 -| (lambda_room_width + 1) < std.math.maxInt(u32));

        return 0 -| (lambda_room_width + 1);
    }

    if (!walk.eql(text, "|")) return 0;
    return lambda_room_scan(emitter, .{ .bar = bar, .open = bounds.open, .width = 0 });
}

fn lambda_room_scan(
    emitter: *const Emitter,
    bounds: struct { bar: u32, open: u32, width: u32 },
) u32 {
    assert(bounds.open < bounds.bar);
    assert(bounds.bar < emitter.count);
    assert(bounds.width < std.math.maxInt(u32));

    var depth: u32 = 0;
    var measured = false;
    var scan = emit.back_of(emitter, bounds.bar);

    for (0..define_scan_max) |_| {
        const held = scan orelse return bounds.width;
        if (held <= bounds.open) return bounds.width;

        const token = emitter.tokens[held];

        if (walk.is_close(token.kind)) {
            depth += 1;
        } else if (bind.bracket_opens(emitter, held)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (walk.eql(token.text(emitter.source), "|")) {
                const room = bounds.width -| @as(u32, @intFromBool(measured)) * lambda_room_width;

                assert(room <= bounds.width);

                return room;
            }

            const separator = token.is_punctuation(.comma) or token.is_punctuation(.colon);

            if (separator) measured = true;
        } else {}

        scan = emit.back_of(emitter, held);
    }

    return bounds.width;
}

pub fn spread(emitter: *Emitter, cursor: core.Cursor) error{Overflow}!void {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    if (emit.macro_bracket(emitter, cursor.position)) {
        const started = emitter.tokens[cursor.position].kind == .block_start;
        const blocked = started or blocked_give(emitter, cursor);
        if (!blocked) return emit.restreamed(emitter, cursor);
    }

    return emit.spanned(emitter, cursor);
}

fn blocked_give(emitter: *const Emitter, cursor: core.Cursor) bool {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    const given =
        std.sort.binarySearch(u32, emitter.macros, cursor.position, blocked_give_order) orelse
        std.sort.binarySearch(u32, emitter.opaques, cursor.position, blocked_give_order);

    if (given == null) return false;

    const from = emitter.tokens[cursor.position].offset;
    const text = emitter.source[from..emitter.tokens[cursor.close].end()];
    const at = std.mem.findScalarLast(u8, text, '\n') orelse return false;
    const tail = std.mem.trim(u8, text[at + 1 ..], whitespace_ascii);
    const held = if (std.mem.endsWith(u8, tail, ";")) tail[0 .. tail.len - 1] else tail;
    if (held.len == 0) return false;

    for (held) |byte| {
        const closer = byte == '}' or byte == ')' or byte == ']';
        if (!closer) return false;
    }

    return true;
}

fn blocked_give_order(wanted: u32, held: u32) std.math.Order {
    assert(wanted < std.math.maxInt(u32));
    assert(held < std.math.maxInt(u32));

    return std.math.order(wanted, held);
}

fn parted_frame(emitter: *const Emitter, bounds: struct { end: u32, from: u32 }) Frame {
    assert(bounds.from < emitter.count);
    assert(bounds.end <= emitter.count);

    return .{
        .parted = .{
            .from = bounds.from,
            .end = bounds.end,
            .scan = bounds.from,
            .steps = 0,
            .phase = .scan,
        },
    };
}

fn parted_step(emitter: *const Emitter, frame: *Parted, answer: ?Answer) Step {
    assert(frame.scan >= frame.from);
    assert(frame.steps <= define_scan_max);
    if (frame.phase == .scan) assert(answer == null);

    const scan = frame.scan;

    switch (frame.phase) {
        .scan => {},
        .literal => {
            if (verdict_of(answer)) return .{ .found = scan };

            frame.phase = .branched;

            return .{ .call = .{ .probe = wide.probe_of(
                .branched,
                .{ .open = scan, .point = 0 },
            ) } };
        },
        .branched => {
            if (verdict_of(answer)) return .{ .found = scan };

            assert(walk.is_open(emitter.tokens[scan].kind));

            frame.phase = .listed;

            return .{ .call = wide.listing_frame(emitter, scan) };
        },
        .listed => {
            if (point_of(answer) != null) return .{ .found = scan };

            frame.scan = emit.ahead_of(emitter, scan) orelse return .{ .found = null };
            frame.steps += 1;
        },
    }

    frame.phase = .scan;

    return parted_scan(emitter, frame);
}

fn parted_scan(emitter: *const Emitter, frame: *Parted) Step {
    assert(frame.phase == .scan);
    assert(frame.scan < emitter.count);

    while (frame.steps < define_scan_max) : (frame.steps += 1) {
        const scan = frame.scan;
        if (scan >= frame.end) return .{ .found = null };

        const kind = emitter.tokens[scan].kind;

        if (kind == .block_start) {
            frame.phase = .literal;

            return .{ .call = .{ .probe = wide.probe_of(
                .literal,
                .{ .open = scan, .point = 0 },
            ) } };
        }

        if (walk.is_open(kind)) {
            frame.phase = .listed;

            return .{ .call = wide.listing_frame(emitter, scan) };
        }

        frame.scan = emit.ahead_of(emitter, scan) orelse return .{ .found = null };
    }

    return .{ .found = null };
}

pub fn header_width(emitter: *const Emitter, bounds: struct { end: u32, from: u32 }) ?u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.end <= emitter.count);

    if (core.memo_found(
        emitter,
        .header_width,
        .{ .argument = bounds.end, .position = bounds.from },
    )) |answer| {
        return if (answer == core.memo_none) null else answer;
    }

    const held = header_width_scanned(emitter, .{ .end = bounds.end, .from = bounds.from });

    core.memo_store(
        emitter,
        .header_width,
        .{ .answer = held orelse core.memo_none, .argument = bounds.end, .position = bounds.from },
    );

    return held;
}

fn header_width_scanned(emitter: *const Emitter, bounds: struct { end: u32, from: u32 }) ?u32 {
    assert(bounds.from < emitter.count);
    assert(bounds.end < emitter.count);

    const first = emitter.tokens[bounds.from];
    var width = walk.token_columns(emitter.source, first);
    var scan = bounds.from;

    for (0..define_scan_max) |_| {
        if (scan >= bounds.end) return width;

        const next = emit.ahead_of(emitter, scan) orelse return null;
        const token = emitter.tokens[next];

        assert(next > scan);

        if (token.kind == .comment) return null;
        if (std.mem.findScalar(u8, token.text(emitter.source), '\n') != null) return null;

        if (!wide.header_dropped(emitter, next)) {
            const after = emitter.tokens[scan].end();
            const glued = wide.flat_glued(emitter, .{ .next = next, .scan = scan });
            const gap: u32 = @intFromBool(token.offset > after and !glued);

            width += gap + walk.token_columns(emitter.source, token);
        }

        scan = next;
    }

    return null;
}

fn parted_items(emitter: *const Emitter, pair: core.Pair) u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var items: u32 = 1;
    var last = pair.open;
    var scan = pair.open;

    for (0..define_scan_max) |_| {
        const next = emit.ahead_of(emitter, scan) orelse return 0;

        if (next >= pair.close) {
            const ended = emitter.tokens[last].is_punctuation(.comma);
            const returned = items - @intFromBool(ended);

            assert(returned < std.math.maxInt(u32));

            return returned;
        }

        const kind = emitter.tokens[next].kind;

        if (bind.bracket_opens(emitter, next)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (kind.eql(.{ .punctuation = .comma })) items += 1;
        } else {}

        last = next;
        scan = next;
    }

    return 0;
}

pub fn angle_hugged(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) bool {
    assert(bounds.head <= bounds.close);
    assert(bounds.close < emitter.count);

    if (angle_hugged_comma(emitter, .{ .close = bounds.close, .head = bounds.head })) return false;

    if (emitter.tokens[bounds.head].kind == .block_start) {
        if (emitter.brackets.close_of(bounds.head) == emit.back_of(
            emitter,
            bounds.close,
        )) return true;
    }

    const members = angle_hugged_members(emitter, .{ .close = bounds.close, .head = bounds.head });

    if (members.count == 1) {
        return angle_member_hugged(
            emitter,
            .{ .start = members.start, .stop = members.stop, .voids = members.voids },
        );
    }

    if (members.count != 0) return false;
    return emit.ahead_of(emitter, bounds.head) == bounds.close;
}

fn angle_hugged_comma(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) bool {
    assert(bounds.head <= bounds.close);
    assert(bounds.close < emitter.count);

    var nesting: u32 = 0;
    var walked = bounds.head;

    while (walked < bounds.close) {
        if (angle_hugged_skip(emitter, .{ .close = bounds.close, .scan = walked }, false)) |end| {
            walked = end + 1;

            continue;
        }

        const kind = emitter.tokens[walked].kind;

        if (walk.is_open(kind)) {
            nesting += 1;
        } else if (walk.is_close(kind)) {
            nesting -|= 1;
        } else if (nesting == 0) {
            if (kind.eql(.{ .punctuation = .comma })) return true;
        } else {}

        walked += 1;
    }

    return false;
}

fn angle_hugged_skip(
    emitter: *const Emitter,
    bounds: struct { close: u32, scan: u32 },
    bounded: bool,
) ?u32 {
    assert(bounds.scan <= bounds.close);
    assert(bounds.close < emitter.count);

    if (tmpl.template_body(emitter, bounds.scan)) |end| {
        assert(end > bounds.scan);

        if (!bounded) return end;
        if (end < bounds.close) return end;
    }

    return member_angle_end(emitter, .{ .close = bounds.close, .position = bounds.scan });
}

fn angle_hugged_members(
    emitter: *const Emitter,
    bounds: struct { close: u32, head: u32 },
) AngleMembers {
    assert(bounds.head <= bounds.close);
    assert(bounds.close < emitter.count);

    var members: AngleMembers = .{ .start = 0, .stop = 0, .count = 0, .voids = 0 };
    var depth: u32 = 0;
    var from = bounds.head;
    var scan = bounds.head;

    while (scan <= bounds.close) {
        if (angle_hugged_skip(emitter, .{ .close = bounds.close, .scan = scan }, true)) |end| {
            scan = end + 1;

            continue;
        }

        const kind = emitter.tokens[scan].kind;
        const bar =
            angle_hugged_bar(emitter, .{ .close = bounds.close, .depth = depth, .scan = scan });

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(kind)) {
            depth -|= 1;
        } else {}

        const ends = bar or scan == bounds.close;

        if (ends) {
            angle_hugged_member(emitter, &members, .{ .from = from, .scan = scan });
            from = scan + 1;
        }

        scan += 1;
    }

    return members;
}

fn angle_hugged_bar(
    emitter: *const Emitter,
    bounds: struct { close: u32, depth: u32, scan: u32 },
) bool {
    assert(bounds.scan <= bounds.close);
    assert(bounds.close < emitter.count);

    if (bounds.depth != 0) return false;
    if (bounds.scan >= bounds.close) return false;
    return walk.eql(emitter.tokens[bounds.scan].text(emitter.source), "|");
}

fn angle_hugged_member(
    emitter: *const Emitter,
    members: *AngleMembers,
    bounds: struct { from: u32, scan: u32 },
) void {
    assert(bounds.scan < emitter.count);
    assert(bounds.from <= bounds.scan);

    if (bounds.from >= bounds.scan) return;

    if (angle_voided(emitter, .{ .from = bounds.from, .to = bounds.scan })) {
        members.voids += 1;
    } else {
        members.start = bounds.from;
        members.stop = bounds.scan;
        members.count += 1;
    }
}

fn angle_member_hugged(
    emitter: *const Emitter,
    bounds: struct { start: u32, stop: u32, voids: u32 },
) bool {
    assert(bounds.start < bounds.stop);
    assert(bounds.stop < emitter.count);

    if (emitter.tokens[bounds.start].kind == .block_start) {
        return emitter.brackets.close_of(bounds.start) == emit.back_of(emitter, bounds.stop);
    }

    if (bounds.voids > 0) {
        if (generic_reference(
            emitter,
            .{ .start = bounds.start, .stop = bounds.stop },
        )) return true;

        if (emit.ahead_of(emitter, bounds.start) == bounds.stop) {
            if (!angle_member_named(emitter, bounds.start)) return false;
        }
    }

    if (tmpl.template_body(emitter, bounds.start)) |end| {
        if (emit.ahead_of(emitter, end) == bounds.stop) return true;
    }

    var scan = bounds.start;

    while (scan < bounds.stop) : (scan += 1) {
        if (worded(angle_queries, emitter.tokens[scan].text(emitter.source))) return false;
    }

    scan = bounds.start;

    while (scan < bounds.stop) : (scan += 1) {
        if (!angle_member_plain(emitter, scan)) return false;
    }

    return true;
}

fn angle_member_named(emitter: *const Emitter, start: u32) bool {
    assert(start < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const token = emitter.tokens[start];
    if (token.kind != .identifier) return false;
    return !worded(angle_primitives, token.text(emitter.source));
}

fn angle_member_plain(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const kind = emitter.tokens[scan].kind;
    if (kind == .identifier) return true;
    if (kind == .keyword) return true;
    if (kind == .number) return true;
    if (kind == .string) return true;
    return emit.is_dot(emitter, scan);
}

fn member_angle_end(emitter: *const Emitter, cursor: core.Cursor) ?u32 {
    assert(cursor.position <= cursor.close);
    assert(cursor.close < emitter.count);

    if (!walk.eql(emitter.tokens[cursor.position].text(emitter.source), "<")) return null;

    const end = angle_close(emitter, cursor.position) orelse return null;

    assert(end > cursor.position);

    if (end >= cursor.close) return null;
    return end;
}

pub fn generic_reference(emitter: *const Emitter, bounds: struct { start: u32, stop: u32 }) bool {
    assert(bounds.start < bounds.stop);
    assert(bounds.stop < emitter.count);

    var scan = bounds.start;

    while (scan < bounds.stop) {
        const token = emitter.tokens[scan];

        if (walk.eql(token.text(emitter.source), "<")) {
            if (scan <= bounds.start) return false;

            const close = angle_close(emitter, scan) orelse return false;
            return emit.ahead_of(emitter, close) == bounds.stop;
        }

        if (token.kind != .identifier) {
            if (!emit.is_dot(emitter, scan)) return false;
        }

        scan = emit.ahead_of(emitter, scan) orelse return false;
    }

    return false;
}

fn angle_voided(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from < bounds.to);
    assert(bounds.to <= emitter.count);

    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        const token = emitter.tokens[scan];
        if (token.length == 0) continue;
        if (token.kind == .newline) continue;
        if (bounds.to != scan + 1) return false;
        return worded(angle_voids, token.text(emitter.source));
    }

    return true;
}

pub fn angle_return_wide(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const paren = unite.angle_return_paren(emitter, open) orelse return false;
    const close = angle_close(emitter, open) orelse return false;
    var end = close;

    for (0..angle_tail_max) |_| {
        const held = emit.ahead_of(emitter, end) orelse break;
        const kind = emitter.tokens[held].kind;

        end = list.signature_body_reach(emitter, held);

        if (end > held) break;
        if (kind == .block_start) break;
        if (kind.eql(.{ .punctuation = .semicolon })) break;
    }

    const from = angle_return_start(emitter, paren);
    const width = span.printed_columns(emitter, .{ .from = from, .to = end });
    const levels = emitter.printed + angle_return_levels(emitter);
    return levels * emitter.options.indent_width + width > emitter.options.line_width;
}

fn angle_return_start(emitter: *const Emitter, paren: u32) u32 {
    assert(paren < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.chain_simples) return paren;

    const open = emitter.brackets.open_of(paren) orelse return paren;
    if (!list.parameter_hugs(emitter, .{ .close = paren, .open = open })) return paren;

    const head = emit.ahead_of(emitter, open) orelse return paren;
    const last = emit.back_of(emitter, paren) orelse return paren;
    if (emitter.tokens[last].kind == .block_end) return last;
    return closing_of(emitter, head) orelse paren;
}

fn angle_return_levels(emitter: *const Emitter) u32 {
    assert(emitter.depth <= brace.nest_depth_max);
    assert(emitter.line_first < emitter.count);

    if (!split.unsourced(emitter)) return 0;

    var broken = false;
    var levels: u32 = 0;

    for (emitter.nest[0..emitter.depth]) |*frame| {
        if (!frame.kind.eql(.{ .punctuation = .paren_open })) continue;

        if (frame.open < emitter.line_first) {
            broken = split.headed(emitter, frame.open);

            if (broken) {
                const led = link.line_led(emitter, emitter.line_first) orelse emitter.printed;
                levels = led -| emitter.printed;
            }

            continue;
        }

        if (broken) {
            levels += 1;
        } else if (split.headed(emitter, frame.open)) {
            const width = span.printed_columns(
                emitter,
                .{ .from = emitter.line_first, .to = frame.close },
            );

            const inset = emitter.printed * emitter.options.indent_width;
            if (inset + width <= emitter.options.line_width) return 0;

            broken = true;
            levels = 1;
        } else {}
    }

    assert(levels < std.math.maxInt(u32));

    return levels;
}

fn angle_return_hugged(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const close = unite.angle_return_paren(emitter, open) orelse return false;
    const paren = emitter.brackets.open_of(close) orelse return false;
    const shut = emit.back_of(emitter, close) orelse return false;

    if (!angle_return_thised(emitter, paren)) return false;
    if (emitter.tokens[shut].kind != .block_end) return false;
    return wide.element_count(emitter, .{ .close = close, .open = paren }) == 1;
}

fn angle_return_thised(emitter: *const Emitter, paren: u32) bool {
    assert(paren < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    const name = emit.ahead_of(emitter, paren) orelse return false;
    if (!walk.eql(emitter.tokens[name].text(emitter.source), "this")) return false;

    const colon = emit.ahead_of(emitter, name) orelse return false;
    return emitter.tokens[colon].is_punctuation(.colon);
}

pub fn signature_brace(emitter: *const Emitter, parameters: u32) ?u32 {
    assert(parameters < emitter.count);

    var scan = closing_of(emitter, parameters) orelse return null;

    for (0..core.define_scan_max) |_| {
        scan = emit.ahead_of(emitter, scan) orelse return null;

        const token = emitter.tokens[scan];

        if (token.kind == .block_start) {
            if (!signature_brace_typed(emitter, scan)) return scan;

            scan = closing_of(emitter, scan) orelse return null;

            continue;
        }

        if (walk.is_open(token.kind)) {
            scan = closing_of(emitter, scan) orelse return null;

            continue;
        }

        if (token.is_punctuation(.semicolon)) return null;
    }

    return null;
}

fn signature_brace_typed(emitter: *const Emitter, scan: u32) bool {
    assert(scan < emitter.count);

    const held = emit.back_of(emitter, scan) orelse return false;
    const text = emitter.tokens[held].text(emitter.source);
    if (walk.eql(text, ":")) return true;
    if (walk.eql(text, "|")) return true;
    if (walk.eql(text, "&")) return true;
    if (walk.eql(text, ",")) return true;
    if (walk.eql(text, "<")) return true;
    return walk.eql(text, "=>");
}

pub fn hug_filled(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);

    const close = closing_of(emitter, open) orelse return false;
    return emit.ahead_of(emitter, open) != close;
}

pub fn paren_literal(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    if (!emitter.tokens[pair.open].is_punctuation(.paren_open)) return false;
    if (list.calling(emitter, pair.open)) return false;
    if (split.headed(emitter, pair.open)) return false;

    const head = emit.ahead_of(emitter, pair.open) orelse return false;
    return paren_literal_head(emitter, .{ .close = pair.close, .head = head });
}

fn paren_literal_head(emitter: *const Emitter, bounds: struct { close: u32, head: u32 }) bool {
    assert(bounds.head < emitter.count);
    assert(bounds.close < emitter.count);

    const kind = emitter.tokens[bounds.head].kind;
    const opens = kind == .block_start or kind.eql(.{ .punctuation = .bracket_open });
    if (!opens) return false;

    const end = closing_of(emitter, bounds.head) orelse return false;
    return emit.ahead_of(emitter, end) == bounds.close;
}

fn paren_ternaried(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var depth: u32 = 0;
    var scan = pair.open + 1;

    while (scan < pair.close) {
        if (tmpl.spanned_unit(emitter, scan)) |end| {
            scan = end + 1;

            continue;
        }

        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            if (paren_ternaried_operand(emitter, token, scan)) |found| return found;
        } else {}

        scan += 1;
    }

    return false;
}

fn paren_ternaried_operand(emitter: *const Emitter, token: Token, scan: u32) ?bool {
    assert(scan < emitter.count);
    assert(token.length <= std.math.maxInt(u32) - token.offset);

    const text = token.text(emitter.source);
    const separates = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
    const departs = separates or walk.eql(text, "=>");
    if (departs) return false;
    if (!walk.eql(text, "?")) return null;
    if (tern.optional(emitter, scan)) return null;
    return true;
}

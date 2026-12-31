const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const body = @import("body.zig");
const brace = @import("../brace.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const list = @import("list.zig");
const own = @import("own.zig");
const split = @import("split.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const wide = @import("wide.zig");
const Emitter = core.Emitter;

const Run = struct {
    count: u32,
    lead: u32,
    trail: u32,
};

pub fn closes(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.targeted <= core.targets_depth_max);

    const held = current(emitter) orelse return;
    if (held.close != position) return;

    for (0..held.owed) |_| {
        try line.closes_broken(emitter);
    }

    emitter.targeted -= 1;

    const serial = held.serial orelse return;
    if (emitter.document.group_serial() == serial) return emitter.document.push(.group_close);
    if (!emitter.document.group_open(serial)) return;

    try emitter.document.defer_close(serial);
}

pub fn level(emitter: *const Emitter, leading: u32) ?u32 {
    assert(leading < emitter.count);
    assert(emitter.targeted <= core.targets_depth_max);

    const held = current(emitter) orelse return null;
    const prior = emitter.brackets.code_before(leading) orelse return null;
    if (!owns(emitter, prior)) return null;

    assert(held.lead <= prior);

    return held.level;
}

pub fn lined(emitter: *const Emitter) bool {
    assert(emitter.count == emitter.tokens.len);
    assert(emitter.targeted <= core.targets_depth_max);

    const previous = emitter.previous orelse return false;
    return owns(emitter, previous);
}

pub fn opens(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.targeted <= core.targets_depth_max);

    if (emitter.targeted == core.targets_depth_max) return;
    if (!emitter.tokens[position].is_punctuation(.paren_open)) return;

    const close, const found = parenthesized(emitter, position) orelse return;
    const held = grouped(emitter, position);

    if (!held) try emitter.document.push(.group_open);

    emitter.targets[emitter.targeted] = .{
        .close = close,
        .fluid = !held and found.count == 2,
        .lead = found.lead,
        .level = emitter.indent,
        .open = position,
        .owed = 0,
        .parted = false,
        .serial = if (held) null else emitter.document.group_serial(),
        .trail = found.trail,
    };

    emitter.targeted += 1;
}

pub fn outdents(emitter: *Emitter, equals: u32) error{Overflow}!void {
    assert(equals < emitter.count);
    assert(emitter.line_first <= emitter.count);

    if (!emitter.policy.chain_simples) return;
    if (emitter.line_first >= equals) return;
    if (!emit.is_dot(emitter, emitter.line_first)) return;
    if (!assigned(emitter, equals)) return;

    const head = link.chain_start(emitter, emitter.line_first) orelse return;
    const stop = link.chain_stop(emitter, head) orelse return;
    if (emit.ahead_of(emitter, stop) != equals) return;

    const found = line.at(emitter, head) orelse return;
    if (found.level >= emitter.printed) return;

    try line.level(emitter, found.level);

    emitter.printed = found.level;
}

pub fn owns(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.targeted <= core.targets_depth_max);

    const held = current(emitter) orelse return false;
    if (equals < held.lead) return false;
    if (equals > held.trail) return false;
    return assigned(emitter, equals);
}

pub fn releases(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.targeted <= core.targets_depth_max);

    const held = current(emitter) orelse return;
    if (!held.parted) return;
    if (position <= held.lead) return;

    emitter.targets[emitter.targeted - 1].parted = false;

    try emitter.document.push(.group_close);
}

pub fn steps(emitter: *Emitter, position: u32) error{Overflow}!void {
    assert(position < emitter.count);
    assert(emitter.targeted <= core.targets_depth_max);

    const held = current(emitter) orelse return;
    const leads = position == held.lead and held.serial != null;
    const steps_in = leads or position == held.trail;
    if (!steps_in) return;

    const softened = leads and held.fluid;
    const parted = softened and !commented(emitter, position);

    if (parted) try emitter.document.push(.group_open);

    try line.opens_broken(emitter);

    emitter.targets[emitter.targeted - 1].owed += 1;
    emitter.targets[emitter.targeted - 1].parted = parted;
}

pub fn valued(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const open = emit.ahead_of(emitter, equals) orelse return false;
    if (!emitter.tokens[open].is_punctuation(.paren_open)) return false;

    const close = emitter.brackets.close_of(open) orelse return false;
    if (!whole(emitter, close)) return false;
    return parenthesized(emitter, open) != null;
}

fn assigned(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.tokens[position].is_punctuation(.assign)) return true;
    return own.compound_assign(emitter, position);
}

fn commented(emitter: *const Emitter, equals: u32) bool {
    assert(equals < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const coded = line.coding(emitter, equals) orelse return false;

    for (equals + 1..coded) |index| {
        const position: u32 = @intCast(index);
        if (emitter.tokens[position].kind != .comment) continue;

        const after = emit.ahead_of(emitter, position) orelse return false;
        const step: core.Step = .{ .position = after, .previous = position };
        if (body.parts_at(emitter, step)) return true;
    }

    return false;
}

fn current(emitter: *const Emitter) ?core.Targets {
    assert(emitter.targeted <= core.targets_depth_max);
    assert(emitter.count == emitter.tokens.len);

    if (emitter.targeted == 0) return null;
    if (emitter.depth == 0) return null;

    const held = emitter.targets[emitter.targeted - 1];
    if (line.frame(emitter).open != held.open) return null;
    return held;
}

fn edged(emitter: *const Emitter, pair: core.Pair) bool {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const first = emit.ahead_of(emitter, pair.open) orelse return false;
    const last = emit.back_of(emitter, pair.close) orelse return false;
    const after = emit.ahead_of(emitter, pair.close) orelse return false;
    if (emitter.tokens[first].kind == .comment) return true;
    if (emitter.tokens[last].kind == .comment) return true;
    return emitter.tokens[after].kind == .comment;
}

fn grouped(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.assigns <= core.assign_depth_max);

    if (emitter.assigns == 0) return false;

    const held = emit.back_of(emitter, open) orelse return false;
    return emitter.assigned[emitter.assigns - 1].equals == held;
}

fn listed(emitter: *const Emitter, bounds: struct { close: u32, from: u32 }) bool {
    assert(bounds.from <= bounds.close);
    assert(bounds.close < emitter.count);

    var depth: u32 = 0;

    for (bounds.from..bounds.close) |index| {
        const token = emitter.tokens[index];
        const opened = bind.bracket_opens(emitter, @intCast(index));
        const closed = walk.is_close(token.kind) or token.kind == .block_end;

        if (opened) {
            depth += 1;
        } else if (closed) {
            depth -|= 1;
        } else if (depth == 0) {
            if (token.is_punctuation(.comma)) return true;
        } else {}
    }

    return false;
}

fn looped(emitter: *const Emitter, pair: core.Pair) ?u32 {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    const word = emit.word_before(emitter, pair.open) orelse return null;
    if (!line.word_is(emitter, word, &.{"for"})) return null;

    var scan = pair.open + 1;

    while (scan < pair.close) : (scan += 1) {
        const token = emitter.tokens[scan];
        const opened = walk.is_open(token.kind) or token.kind == .block_start;

        if (token.is_punctuation(.semicolon)) return scan;
        if (opened) scan = emitter.brackets.close_of(scan) orelse return null;
    }

    return null;
}

fn parenthesized(emitter: *const Emitter, open: u32) ?struct { u32, Run } {
    assert(open < emitter.count);
    assert(emitter.tokens[open].is_punctuation(.paren_open));

    if (!emitter.policy.chain_simples) return null;
    if (emitter.typed) return null;
    if (tmpl.holed(emitter)) return null;

    const shut = emitter.brackets.close_of(open) orelse return null;
    const headed = split.headed(emitter, open);
    const bound = if (headed) looped(emitter, .{ .close = shut, .open = open }) else shut;
    const close = bound orelse return null;

    if (headed) {
        if (edged(emitter, .{ .close = close, .open = open })) return null;
    }

    const found = run_of(emitter, .{ .close = close, .open = open }) orelse return null;
    if (list.calling(emitter, open)) return null;
    if (wide.defined(emitter, open)) return null;
    if (listed(emitter, .{ .close = close, .from = found.trail })) return null;

    const value = line.coding(emitter, found.trail) orelse return null;
    if (emit.roled(emitter, value, brace.role_jsx_wrap)) return null;

    const after = emit.ahead_of(emitter, shut) orelse return .{ close, found };
    if (walk.eql(emitter.tokens[after].text(emitter.source), "=>")) return null;
    return .{ close, found };
}

fn run_of(emitter: *const Emitter, pair: core.Pair) ?Run {
    assert(pair.open < pair.close);
    assert(pair.close < emitter.count);

    var found: Run = .{ .count = 0, .lead = 0, .trail = 0 };
    var scan = emit.ahead_of(emitter, pair.open) orelse return null;

    for (0..emitter.count) |_| {
        if (scan >= pair.close) break;

        const kind = emitter.tokens[scan].kind;
        const opened = walk.is_open(kind) or kind == .block_start;

        if (opened) {
            scan = emitter.brackets.close_of(scan) orelse return null;
        } else if (assigned(emitter, scan)) {
            if (found.count == 0) found.lead = scan;

            found.count += 1;
            found.trail = scan;
        } else {
            if (!targeting(emitter, scan)) break;
        }

        scan = emit.ahead_of(emitter, scan) orelse break;
    }

    if (found.count < 2) return null;

    assert(found.lead < found.trail);

    return found;
}

fn targeting(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];
    if (token.kind == .identifier) return true;
    if (token.kind == .comment) return true;
    if (emit.is_dot(emitter, position)) return true;
    return line.word_is(emitter, position, &.{ "!", "super", "this" });
}

fn whole(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const after = emit.ahead_of(emitter, close) orelse return true;
    const token = emitter.tokens[after];
    if (token.is_punctuation(.semicolon)) return true;
    if (token.is_punctuation(.comma)) return true;
    if (token.kind == .block_end) return true;
    return walk.is_close(token.kind);
}

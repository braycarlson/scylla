const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const call = @import("call.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const forced = @import("forced.zig");
const join = @import("join.zig");
const span = @import("span.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;

pub fn broken(emitter: *const Emitter, bounds: struct { equals: u32, pair: core.Pair }) bool {
    assert(bounds.pair.open < bounds.pair.close);
    assert(bounds.pair.close < bounds.equals);
    assert(bounds.equals < emitter.count);

    if (!bind.pattern_complex(emitter, bounds.pair, true)) return false;

    const head = emit.ahead_of(emitter, bounds.equals) orelse return false;
    if (walk.eql(emitter.tokens[head].text(emitter.source), "<")) return false;

    const stop = broken_stop(emitter, .{ .head = head, .open = bounds.pair.open }) orelse
        return false;

    return forced.within(emitter, .{ .from = head, .to = stop });
}

fn broken_stop(emitter: *const Emitter, bounds: struct { head: u32, open: u32 }) ?u32 {
    assert(bounds.open < bounds.head);
    assert(bounds.head < emitter.count);

    const before = emit.back_of(emitter, bounds.open) orelse return null;
    const token = emitter.tokens[before];

    if (token.is_punctuation(.paren_open)) {
        const outer = emit.back_of(emitter, before);
        const headed = outer != null and walk.eql(
            emitter.tokens[outer.?].text(emitter.source),
            "for",
        );

        if (headed) return null;
        return join.closing_of(emitter, before);
    }

    const stop = call.valued_semicolon(emitter, bounds.head) orelse return null;
    return declarator_stop(emitter, .{ .from = bounds.head, .to = stop });
}

fn declarator_stop(emitter: *const Emitter, bounds: core.Bounds) u32 {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    var depth: u32 = 0;

    for (bounds.from..bounds.to) |index| {
        const scan: u32 = @intCast(index);
        const token = emitter.tokens[scan];

        if (bind.bracket_opens(emitter, scan)) {
            depth += 1;
        } else if (walk.is_close(token.kind)) {
            depth -|= 1;
        } else if (depth == 0) {
            const parts = token.is_punctuation(.comma) and emitter.brackets.angles_at(scan) == 0;
            if (parts) return scan;
        } else {}
    }

    return bounds.to;
}

pub fn pattern_parted(
    emitter: *const Emitter,
    bounds: struct { equals: u32, level: u32, start: u32 },
) ?u32 {
    assert(bounds.equals < emitter.count);
    assert(bounds.start < emitter.count);

    if (!emitter.policy.chain_simples) return null;
    if (!emitter.tokens[bounds.equals].is_punctuation(.assign)) return null;

    const close = emit.back_of(emitter, bounds.equals) orelse return null;
    if (emitter.tokens[close].kind != .block_end) return null;

    const open = emitter.brackets.open_of(close) orelse return null;
    if (open < bounds.start) return null;

    const width = span.printed_columns(emitter, .{ .from = bounds.start, .to = bounds.equals });
    const columns = bounds.level * emitter.options.indent_width + width;
    if (columns <= emitter.options.line_width) return null;
    return close;
}

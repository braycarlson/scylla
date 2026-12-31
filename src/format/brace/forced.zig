const std = @import("std");
const assert = std.debug.assert;
const bodies = @import("body.zig");
const brace = @import("../brace.zig");
const call = @import("call.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const line = @import("line.zig");
const link = @import("link.zig");
const span = @import("span.zig");
const tmpl = @import("tmpl.zig");
const Emitter = core.Emitter;

pub fn body(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    if (emitter.tokens[bounds.from].kind == .comment) {
        const head = line.coding(emitter, bounds.from) orelse return false;
        if (emitter.tokens[head].kind == .block_start) return false;
    }

    return within(emitter, bounds);
}

pub fn within(emitter: *const Emitter, bounds: core.Bounds) bool {
    assert(bounds.from <= bounds.to);
    assert(bounds.to < emitter.count);

    var chained: ?u32 = null;
    var scan = bounds.from;

    while (scan < bounds.to) : (scan += 1) {
        if (tokened(emitter, scan)) return true;
        if (!emit.is_dot(emitter, scan)) continue;

        const head = link.chain_start(emitter, scan) orelse continue;
        if (chained == head) continue;

        chained = head;

        const stop = link.chain_stop(emitter, head) orelse continue;
        if (stop > bounds.to) continue;
        if (call.chain_composed(emitter, .{ .head = head, .stop = stop })) return true;
    }

    return false;
}

fn tokened(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[position];

    if (tmpl.template_body(emitter, position)) |end| {
        return tmpl.template_lined(emitter, .{ .end = end, .open = position });
    }

    if (token.kind == .comment) {
        const text = token.text(emitter.source);
        if (std.mem.startsWith(u8, text, "//")) return true;
        return std.mem.findScalar(u8, text, '\n') != null;
    }

    if (bodies.parts(emitter, position)) return true;
    if (emit.roled(emitter, position, brace.role_jsx_wide)) return true;
    if (token.kind == .block_start) return call.brace_hardened(emitter, position);
    if (!token.is_punctuation(.bracket_open)) return false;

    const close = join.closing_of(emitter, position) orelse return false;
    return span.spread_matrix(emitter, .{ .close = close, .open = position });
}

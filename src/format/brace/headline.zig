const std = @import("std");
const assert = std.debug.assert;
const body = @import("body.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const join = @import("join.zig");
const lead = @import("lead.zig");
const link = @import("link.zig");
const own = @import("own.zig");
const span = @import("span.zig");
const tmpl = @import("tmpl.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;
const link_max: u32 = 64;
const lead_words: [2][]const u8 = .{ "await", "new" };

pub const Fit = enum {
    joined,
    parted,
};

const Step = union(enum) {
    called: u32,
    scan: u32,
};

pub fn fit(emitter: *const Emitter, separator: u32) ?Fit {
    assert(separator < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    if (!emitter.policy.template_spans) return null;

    const open = opened(emitter, separator) orelse return null;
    const end = tmpl.template_whole(emitter, open) orelse return null;

    assert(end >= open);

    if (!tmpl.template_lined(emitter, .{ .end = end, .open = open })) return null;

    const start, const level = lead.spread(emitter, separator) orelse
        lead.spread_item(emitter, separator) orelse
        join.line_lead(emitter, separator) orelse
        return null;

    const indented = level * emitter.options.indent_width +
        span.printed_columns(emitter, .{ .from = start, .to = open - 1 }) +
        @intFromBool(emit.back_of(emitter, open) == separator);
    const width = indented + own.template_first_columns(emitter, .{ .end = end, .open = open });

    if (width <= emitter.options.line_width) return .joined;

    const previous = emit.back_of(emitter, open) orelse return .parted;
    const lowered = previous != separator and
        body.parts_at(emitter, .{ .position = open, .previous = previous });

    if (lowered) return null;

    const head = emit.ahead_of(emitter, separator) orelse return null;
    return if (link.member_call_chain(emitter, head)) null else .parted;
}

fn opened(emitter: *const Emitter, separator: u32) ?u32 {
    assert(separator < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    var called: ?u32 = null;
    var scan = emit.ahead_of(emitter, separator) orelse return null;

    for (0..link_max) |_| {
        if (tmpl.template_whole(emitter, scan)) |end| {
            const open = called orelse return scan;
            return if (sole(emitter, .{ .close = end, .open = open })) scan else null;
        }

        switch (stepped(emitter, scan) orelse return null) {
            .called => |next| {
                if (called != null) return null;

                called = scan;
                scan = next;
            },
            .scan => |next| scan = next,
        }
    }

    return null;
}

fn sole(emitter: *const Emitter, template: core.Pair) bool {
    assert(template.open < template.close);
    assert(template.close < emitter.count);

    const close = emitter.brackets.close_of(template.open) orelse return false;
    const after = emit.ahead_of(emitter, template.close) orelse return false;
    if (after == close) return true;
    if (!emitter.tokens[after].is_punctuation(.comma)) return false;
    return emit.ahead_of(emitter, after) == close;
}

fn stepped(emitter: *const Emitter, scan: u32) ?Step {
    assert(scan < emitter.count);
    assert(emitter.count == emitter.tokens.len);

    const token = emitter.tokens[scan];
    const after = emit.ahead_of(emitter, scan) orelse return null;

    assert(after > scan);

    if (token.is_punctuation(.paren_open)) {
        const before = emit.back_of(emitter, scan) orelse return null;
        const word = emitter.tokens[before];
        const callee = word.kind == .identifier or walk.eql(word.text(emitter.source), ">");
        if (!callee) return null;
        return .{ .called = after };
    }

    if (join.angle_generic(emitter, scan)) {
        const close = join.angle_close(emitter, scan) orelse return null;
        const next = emit.ahead_of(emitter, close) orelse return null;
        return .{ .scan = next };
    }

    const text = token.text(emitter.source);

    const passed = token.kind == .identifier or emit.is_dot(emitter, scan) or
        walk.eql(text, "this");

    if (passed) return .{ .scan = after };

    for (lead_words) |word| {
        if (walk.eql(text, word)) return .{ .scan = after };
    }

    return null;
}

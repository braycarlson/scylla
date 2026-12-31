const std = @import("std");
const assert = std.debug.assert;
const bind = @import("bind.zig");
const core = @import("emitter.zig");
const emit = @import("emit.zig");
const line = @import("line.zig");
const walk = @import("../walk.zig");
const Emitter = core.Emitter;
pub const Brace = enum { body, other, pattern };

const BlockJump = union(enum) {
    done: bool,
    step: u32,
};

pub fn brace_of(emitter: *const Emitter, open: u32) Brace {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    return .other;
}

fn block_hop(emitter: *const Emitter, held: u32, depth: *u32) BlockJump {
    assert(held < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (depth.* > 0) {
        depth.* += 1;

        return .{ .step = held };
    }

    const matched = emitter.brackets.open_of(held) orelse {
        depth.* += 1;

        return .{ .step = held };
    };

    assert(matched < held);

    if (emitter.tokens[held].kind == .block_end) {
        if (core.memo_flag(emitter, .leads_a_block, matched) == false) return .{ .done = false };
    }

    return .{ .step = matched };
}

pub fn leads_a_block_scanned(emitter: *const Emitter, open: u32) bool {
    assert(open < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    var depth: u32 = 0;
    var scan = open;

    for (0..emitter.count) |_| {
        const hopped = depth == 0 and scan != open;

        if (hopped) {
            if (block_known(emitter, scan)) |answer| return answer;
        }

        const held = emit.back_of(emitter, scan) orelse return false;
        const kind = emitter.tokens[held].kind;
        const closes = walk.is_close(kind) or kind == .block_end;
        const opens = bind.bracket_opens(emitter, held);
        const ended = depth == 0 and kind == .block_end;

        assert(held < scan);

        if (ended) {
            if (!joins_a_value(emitter, held)) return false;
        }

        if (closes) {
            switch (block_hop(emitter, held, &depth)) {
                .done => |answer| return answer,
                .step => |next| scan = next,
            }

            continue;
        } else if (opens) {
            if (depth == 0) return false;

            depth -= 1;
        } else if (depth == 0) {
            if (leads_a_block_stopped(emitter, held)) return false;
        } else {}

        scan = held;
    }

    return false;
}

fn block_known(emitter: *const Emitter, position: u32) ?bool {
    assert(position < emitter.count);
    assert(emitter.count <= emitter.tokens.len);

    if (!walk.is_open(emitter.tokens[position].kind)) return null;
    return core.memo_flag(emitter, .leads_a_block, position);
}

fn leads_a_block_stopped(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.count);
    assert(emitter.tokens[position].kind != .block_end);

    if (emitter.tokens[position].is_punctuation(.semicolon)) return true;
    if (line.word_is(emitter, position, emitter.policy.head_stops)) return true;
    return text_is(emitter, position, "=>");
}

pub fn joins_a_value(emitter: *const Emitter, close: u32) bool {
    assert(close < emitter.count);

    const held = emit.ahead_of(emitter, close) orelse return false;

    assert(held > close);

    if (text_is(emitter, held, "#")) return false;
    if (text_is(emitter, held, "@")) return false;
    if (emitter.tokens[held].kind == .punctuation) return true;
    if (text_is(emitter, held, "else")) return true;
    return text_is(emitter, held, "as");
}

fn text_is(emitter: *const Emitter, position: u32, word: []const u8) bool {
    assert(position < emitter.count);
    assert(word.len > 0);

    return walk.eql(emitter.tokens[position].text(emitter.source), word);
}

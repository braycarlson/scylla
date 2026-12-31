const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;

pub const FaultKind = enum(u8) {
    unclosed,
    unmatched,
};

pub const Fault = struct {
    expected: ?Kind,
    kind: FaultKind,
    position: u32,
};

pub const Faults = struct {
    count: u32 = 0,
    items: [fault_count_max]Fault = undefined,

    pub fn push(faults: *Faults, fault: Fault) void {
        assert(faults.count <= fault_count_max);

        if (faults.count == fault_count_max) return;

        faults.items[faults.count] = fault;
        faults.count += 1;
    }

    pub fn slice(faults: *const Faults) []const Fault {
        assert(faults.count <= fault_count_max);

        return faults.items[0..faults.count];
    }
};

const Open = struct {
    closer: Kind,
    position: u32,
};

pub const depth_max: u32 = 1 << 10;
pub const fault_count_max: u32 = 64;

pub fn closer_of(kind: Kind) ?Kind {
    assert(kind.is_token());

    return switch (kind) {
        .brace_open => .brace_close,
        .bracket_open => .bracket_close,
        .paren_open => .paren_close,
        else => null,
    };
}

pub fn is_closer(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .brace_close, .bracket_close, .paren_close => true,
        else => false,
    };
}

pub fn is_opener(kind: Kind) bool {
    assert(kind.is_token());

    return closer_of(kind) != null;
}

pub fn balanced_end(raw: []const Kind, from: u32) u32 {
    assert(from <= raw.len);

    if (from >= raw.len) return from;

    const first = closer_of(raw[from]) orelse return from;
    var stack: [depth_max]Kind = undefined;
    var depth: u32 = 1;

    stack[0] = first;

    var position = from + 1;

    for (0..raw.len - from) |_| {
        if (position >= raw.len) break;

        const kind = raw[position];

        if (closer_of(kind)) |closer| {
            if (depth == depth_max) break;

            stack[depth] = closer;
            depth += 1;
            position += 1;

            continue;
        }

        if (is_closer(kind)) {
            if (kind == stack[depth - 1]) {
                depth -= 1;

                if (depth == 0) {
                    assert(position + 1 <= raw.len);

                    return position + 1;
                }

                position += 1;

                continue;
            }

            if (match_index(stack[0 .. depth - 1], kind)) |matched| {
                if (matched == 0) {
                    assert(position + 1 <= raw.len);

                    return position + 1;
                }

                depth = matched;
                position += 1;

                continue;
            }

            assert(position > from);

            return position;
        }

        position += 1;
    }

    assert(position > from);
    assert(position <= raw.len);

    return position;
}

pub fn scan(raw: []const Kind, unclosed_literal: bool, faults: *Faults) void {
    assert(raw.len <= std.math.maxInt(u32));
    assert(faults.count == 0);

    var stack: [depth_max]Open = undefined;
    var depth: u32 = 0;

    for (raw, 0..) |kind, index| {
        const position: u32 = @intCast(index);

        if (closer_of(kind)) |closer| {
            if (depth == depth_max) return;

            stack[depth] = .{ .closer = closer, .position = position };
            depth += 1;

            continue;
        }

        if (!is_closer(kind)) continue;

        if (depth == 0) {
            faults.push(.{ .expected = null, .kind = .unmatched, .position = position });

            continue;
        }

        if (stack[depth - 1].closer == kind) {
            depth -= 1;

            continue;
        }

        if (open_match_index(stack[0 .. depth - 1], kind)) |matched| {
            for (matched + 1..depth) |open_index| {
                faults.push(.{
                    .expected = stack[open_index].closer,
                    .kind = .unclosed,
                    .position = stack[open_index].position,
                });
            }

            faults.push(.{
                .expected = stack[depth - 1].closer,
                .kind = .unmatched,
                .position = position,
            });
            depth = matched;
        } else {
            faults.push(.{
                .expected = stack[depth - 1].closer,
                .kind = .unmatched,
                .position = position,
            });
        }
    }

    if (unclosed_literal) return;

    for (0..depth) |open_index| {
        faults.push(.{
            .expected = stack[open_index].closer,
            .kind = .unclosed,
            .position = stack[open_index].position,
        });
    }
}

fn match_index(stack: []const Kind, closer: Kind) ?u32 {
    assert(stack.len <= depth_max);
    assert(is_closer(closer));

    var index = stack.len;

    while (index > 0) {
        index -= 1;

        if (stack[index] == closer) return @intCast(index);
    }

    return null;
}

fn open_match_index(stack: []const Open, closer: Kind) ?u32 {
    assert(stack.len <= depth_max);
    assert(is_closer(closer));

    var index = stack.len;

    while (index > 0) {
        index -= 1;

        if (stack[index].closer == closer) return @intCast(index);
    }

    return null;
}

test "balanced_end stops before an enclosing closer and closes on an outer match" {
    const macro_tokens = [_]Kind{ .paren_open, .identifier, .semicolon, .brace_close };

    try std.testing.expectEqual(3, balanced_end(&macro_tokens, 0));

    const attribute_tokens = [_]Kind{
        .bracket_open,
        .identifier,
        .paren_open,
        .identifier,
        .bracket_close,
        .struct_keyword,
    };

    try std.testing.expectEqual(5, balanced_end(&attribute_tokens, 0));
}

test "scan reports unclosed opener at opener and mismatched closer at closer" {
    const unclosed = [_]Kind{ .fn_keyword, .identifier, .paren_open, .paren_close, .brace_open };
    var faults: Faults = .{};

    scan(&unclosed, false, &faults);

    try std.testing.expectEqual(1, faults.count);
    try std.testing.expectEqual(FaultKind.unclosed, faults.slice()[0].kind);
    try std.testing.expectEqual(4, faults.slice()[0].position);
    try std.testing.expectEqual(@as(?Kind, .brace_close), faults.slice()[0].expected);

    const mismatched = [_]Kind{
        .brace_open,
        .identifier,
        .paren_open,
        .number,
        .semicolon,
        .brace_close,
    };

    var mismatch_faults: Faults = .{};

    scan(&mismatched, false, &mismatch_faults);

    try std.testing.expectEqual(2, mismatch_faults.count);
    try std.testing.expectEqual(FaultKind.unclosed, mismatch_faults.slice()[0].kind);
    try std.testing.expectEqual(2, mismatch_faults.slice()[0].position);
    try std.testing.expectEqual(FaultKind.unmatched, mismatch_faults.slice()[1].kind);
    try std.testing.expectEqual(5, mismatch_faults.slice()[1].position);
}

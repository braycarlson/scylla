const std = @import("std");
const assert = std.debug.assert;
const Range = Stream.Range;
const Stream = @import("stream.zig");

const Direction = enum {
    down,
    equal,
    up,
};

const Operator = struct {
    direction: Direction,
    next: u32,
};

const Side = struct {
    named: bool,
    next: u32,
};

const Read = union(enum) {
    fault: u32,
    side: Side,
};

pub fn feature_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end < stream.count());

    const first = stream.next(range.start);
    if (first >= range.end) return range.end;

    if (stream.raw[first] == .identifier) {
        const after = stream.next(first + 1);
        const kind = stream.raw[after];

        if (after == range.end) return null;

        if (stream.is_custom(first)) {
            const declares = kind == .colon or kind == .colon_colon;

            if (declares) {
                return stream.unmatched(.{ .end = range.end, .start = after + 1 });
            }
        }

        if (kind == .colon) return value_only(stream, .{ .end = range.end, .start = after + 1 });
    }

    return range_error(stream, .{ .end = range.end, .start = first });
}

fn value_only(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end < stream.count());

    const side = switch (side_of(stream, range)) {
        .fault => |position| return position,
        .side => |held| held,
    };

    const after = stream.next(side.next);
    return if (after < range.end) after else null;
}

fn range_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end < stream.count());

    var directions: [2]Direction = undefined;
    var named: [3]bool = undefined;
    var position = range.start;

    for (0..3) |index| {
        const side = switch (side_of(stream, .{ .end = range.end, .start = position })) {
            .fault => |fault| return fault,
            .side => |held| held,
        };

        named[index] = side.named;

        const after = stream.next(side.next);

        if (after >= range.end) {
            const matches = switch (index) {
                0 => false,
                1 => named[0] or named[1],
                2 => named[1],
                else => unreachable,
            };

            return if (matches) null else range.start;
        }

        if (index == 2) return after;

        const operator = operator_of(stream, after) orelse return after;

        directions[index] = operator.direction;

        if (index == 1) {
            const chained = directions[0] != .equal and directions[0] == directions[1];

            if (!chained) return after;
        }

        position = operator.next;
    }

    unreachable;
}

fn operator_of(stream: *const Stream, position: u32) ?Operator {
    assert(position < stream.count());

    const direction: Direction = switch (stream.raw[position]) {
        .equal => .equal,
        .greater => .down,
        .less => .up,
        else => return null,
    };

    if (direction == .equal) return .{ .direction = direction, .next = position + 1 };

    const next = stream.next(position + 1);
    const joined = stream.kind_at(next) == .equal and !stream.spaced(next);

    return .{ .direction = direction, .next = if (joined) next + 1 else position + 1 };
}

fn side_of(stream: *const Stream, range: Range) Read {
    assert(range.start <= range.end);
    assert(range.end < stream.count());

    const first = stream.next(range.start);
    if (first >= range.end) return .{ .fault = range.end };

    switch (stream.raw[first]) {
        .float, .number => {},
        .identifier => {
            if (!stream.calls(first)) return .{ .side = .{ .named = true, .next = first + 1 } };

            const close = stream.closer(first + 1) orelse return .{ .fault = range.end };

            if (stream.unmatched(.{ .end = close, .start = first + 2 })) |fault| {
                return .{ .fault = fault };
            }

            return .{ .side = .{ .named = false, .next = close + 1 } };
        },
        else => return .{ .fault = first },
    }

    const unit = first + 1;

    if (stream.adjacent(unit)) {
        switch (stream.raw[unit]) {
            .identifier => return .{ .side = .{ .named = false, .next = unit + 1 } },
            .unit => {
                if (std.mem.eql(u8, stream.text_at(unit), "%")) return .{ .fault = unit };
                return .{ .side = .{ .named = false, .next = unit + 1 } };
            },
            else => {},
        }
    }

    const slash = stream.next(first + 1);
    if (slash >= range.end) return .{ .side = .{ .named = false, .next = slash } };
    if (stream.raw[slash] != .slash) return .{ .side = .{ .named = false, .next = first + 1 } };

    const below = stream.next(slash + 1);
    const ratio = stream.raw[below] == .float or stream.raw[below] == .number;

    if (!ratio) return .{ .fault = below };
    return .{ .side = .{ .named = false, .next = below + 1 } };
}

const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const Range = Stream.Range;
const Stream = @import("stream.zig");
const expression = @import("expression.zig");
const nth_error = @import("nth.zig").nth_error;

const Level = struct {
    end: u32,
    relative: bool,
    state: enum { combined, compound, start } = .start,
    typed: bool = true,
};

pub const Options = struct {
    range: Range,
    relative: bool,
};

const Step = union(enum) {
    fault: u32,
    next: u32,
};

const level_count_max: u32 = expression.nest_depth_max;

const Checker = struct {
    level_count: u32,
    levels: [level_count_max]Level,
    stream: *const Stream,

    fn run(checker: *Checker, start: u32) ?u32 {
        assert(checker.level_count == 1);
        assert(start <= checker.levels[0].end);

        const stream = checker.stream;
        var position = start;

        for (start..2 * stream.count() + 2) |_| {
            const level = &checker.levels[checker.level_count - 1];

            position = stream.next(position);

            if (position < level.end) {
                switch (checker.step(level, position)) {
                    .fault => |held| return held,
                    .next => |held| {
                        assert(held > position);

                        position = held;
                    },
                }

                continue;
            }

            if (level.state != .compound) return level.end;

            checker.level_count -= 1;

            if (checker.level_count == 0) return null;

            position = level.end + 1;
        }

        unreachable;
    }

    fn step(checker: *Checker, level: *Level, position: u32) Step {
        assert(position < level.end);
        assert(checker.level_count > 0);

        const stream = checker.stream;
        const kind = stream.raw[position];

        switch (kind) {
            .comma => {
                if (level.state != .compound) return .{ .fault = position };

                level.state = .start;

                return .{ .next = position + 1 };
            },
            .greater, .plus, .tilde => {
                const leading = level.state == .start and level.relative;
                const joins = leading or level.state == .compound;

                if (!joins) return .{ .fault = position };

                level.state = .combined;

                return .{ .next = position + 1 };
            },
            else => {},
        }

        const fresh = level.state != .compound or stream.spaced(position);

        if (fresh) level.typed = true;

        level.state = .compound;

        const typed = level.typed;

        level.typed = typed and kind == .ampersand;

        switch (kind) {
            .ampersand => return .{ .next = position + 1 },
            .bracket_open => return checker.attribute(.{ .end = level.end, .open = position }),
            .colon, .colon_colon => return checker.pseudo(.{ .end = level.end, .mark = position }),
            .dot => return checker.marked_name(.{ .end = level.end, .mark = position }),
            .hash => {
                const joined = stream.kind_at(position + 1) == .identifier and
                    stream.adjacent(position + 1);

                return if (joined) .{ .next = position + 2 } else .{ .fault = position + 1 };
            },
            .identifier, .pipe, .star => {
                if (!typed) return .{ .fault = position };
                return checker.typed_name(.{ .end = level.end, .first = position });
            },
            else => return .{ .fault = position },
        }
    }

    fn marked_name(checker: *const Checker, bounds: struct { end: u32, mark: u32 }) Step {
        assert(bounds.mark < bounds.end);
        assert(bounds.end <= checker.stream.count());

        const stream = checker.stream;
        const name = stream.next(bounds.mark + 1);
        const held = name < bounds.end and !stream.spaced(name) and stream.raw[name] == .identifier;

        if (!held) return .{ .fault = @min(name, bounds.end) };

        return .{ .next = name + 1 };
    }

    fn typed_name(checker: *const Checker, bounds: struct { end: u32, first: u32 }) Step {
        assert(bounds.first < bounds.end);
        assert(bounds.end <= checker.stream.count());

        const stream = checker.stream;
        const name = stream.next(bounds.first + 1);

        if (stream.raw[bounds.first] == .pipe) {
            return checker.local_name(.{ .end = bounds.end, .pipe = bounds.first });
        }

        if (name >= bounds.end) return .{ .next = bounds.first + 1 };
        if (stream.raw[name] != .pipe) return .{ .next = bounds.first + 1 };
        if (stream.spaced(name)) return .{ .next = bounds.first + 1 };
        return checker.local_name(.{ .end = bounds.end, .pipe = name });
    }

    fn local_name(checker: *const Checker, bounds: struct { end: u32, pipe: u32 }) Step {
        assert(checker.stream.raw[bounds.pipe] == .pipe);
        assert(bounds.pipe < bounds.end);

        const stream = checker.stream;
        const name = stream.next(bounds.pipe + 1);
        if (name >= bounds.end) return .{ .fault = bounds.end };
        if (stream.spaced(name)) return .{ .fault = name };

        return switch (stream.raw[name]) {
            .identifier, .star => .{ .next = name + 1 },
            else => .{ .fault = name },
        };
    }

    fn attribute(checker: *const Checker, bounds: struct { end: u32, open: u32 }) Step {
        assert(checker.stream.raw[bounds.open] == .bracket_open);
        assert(bounds.open < bounds.end);

        const stream = checker.stream;
        const close = stream.closer(bounds.open) orelse return .{ .fault = bounds.end };

        assert(close < bounds.end);

        const name = stream.next(bounds.open + 1);
        const held = switch (stream.raw[name]) {
            .identifier, .pipe, .star => checker.typed_name(.{ .end = close, .first = name }),
            else => return .{ .fault = name },
        };

        const after = switch (held) {
            .fault => return held,
            .next => |position| blk: {
                if (stream.raw[position - 1] == .star) return .{ .fault = position };

                break :blk stream.next(position);
            },
        };

        if (after == close) return .{ .next = close + 1 };
        if (!is_matcher(stream.raw[after])) return .{ .fault = after };

        const value = stream.next(after + 1);
        const valued = stream.raw[value] == .identifier or stream.raw[value] == .text;

        if (!valued) return .{ .fault = value };

        const flag = stream.next(value + 1);
        if (flag == close) return .{ .next = close + 1 };
        if (!stream.names_any(flag, &attribute_flags)) return .{ .fault = flag };

        const last = stream.next(flag + 1);
        if (last != close) return .{ .fault = last };
        return .{ .next = close + 1 };
    }

    fn pseudo(checker: *Checker, bounds: struct { end: u32, mark: u32 }) Step {
        assert(bounds.mark < bounds.end);
        assert(bounds.end <= checker.stream.count());

        const stream = checker.stream;

        const name = switch (checker.marked_name(.{ .end = bounds.end, .mark = bounds.mark })) {
            .fault => |position| return .{ .fault = position },
            .next => |position| position - 1,
        };

        if (!stream.calls(name)) return .{ .next = name + 1 };

        const open = name + 1;
        const close = stream.closer(open) orelse return .{ .fault = bounds.end };

        assert(close < bounds.end);

        const inner: Range = .{ .end = close, .start = open + 1 };
        const resumed: Step = .{ .next = close + 1 };

        if (stream.names_any(name, &forgiving_names)) return resumed;
        if (stream.names_any(name, &relative_names)) return checker.descend(inner, true);
        if (stream.names_any(name, &strict_names)) return checker.descend(inner, false);

        if (stream.names_any(name, &nth_type_names)) {
            const fault = nth_error(stream, inner) orelse return resumed;

            return .{ .fault = fault };
        }

        if (stream.names_any(name, &nth_names)) return checker.nth_of(inner);

        const fault = if (stream.names_any(name, &language_names))
            checker.language_error(inner)
        else
            checker.value_error(inner);

        return if (fault) |position| .{ .fault = position } else resumed;
    }

    fn nth_of(checker: *Checker, inner: Range) Step {
        assert(inner.start <= inner.end);
        assert(inner.end < checker.stream.count());

        const stream = checker.stream;

        for (inner.start..inner.end) |index| {
            const position: u32 = @intCast(index);

            if (!stream.names(position, "of")) continue;

            const head: Range = .{ .end = position, .start = inner.start };

            if (nth_error(stream, head)) |fault| return .{ .fault = fault };
            return checker.descend(.{ .end = inner.end, .start = position + 1 }, false);
        }

        if (nth_error(stream, inner)) |fault| return .{ .fault = fault };
        return .{ .next = inner.end + 1 };
    }

    fn descend(checker: *Checker, inner: Range, relative: bool) Step {
        assert(inner.start <= inner.end);
        assert(checker.level_count > 0);

        const first = checker.stream.next(inner.start);
        if (first == inner.end) return .{ .fault = inner.end };
        if (checker.level_count == level_count_max) return .{ .next = inner.end + 1 };

        checker.levels[checker.level_count] = .{ .end = inner.end, .relative = relative };
        checker.level_count += 1;

        return .{ .next = first };
    }

    fn language_error(checker: *const Checker, inner: Range) ?u32 {
        assert(inner.start <= inner.end);
        assert(inner.end < checker.stream.count());

        const stream = checker.stream;
        var position = stream.next(inner.start);

        for (inner.start..inner.end + 1) |_| {
            const named = stream.raw[position] == .identifier or stream.raw[position] == .text;
            const word = position < inner.end and named and !stream.calls(position);

            if (!word) return position;

            position = stream.next(position + 1);

            if (position == inner.end) return null;
            if (stream.raw[position] != .comma) return position;

            position = stream.next(position + 1);
        }

        unreachable;
    }

    fn value_error(checker: *const Checker, inner: Range) ?u32 {
        assert(inner.start <= inner.end);
        assert(inner.end < checker.stream.count());

        if (checker.stream.next(inner.start) == inner.end) return inner.end;
        return checker.stream.unmatched(inner);
    }
};

const attribute_flags = [_][]const u8{ "i", "s" };
const forgiving_names = [_][]const u8{ "is", "where" };
const language_names = [_][]const u8{"lang"};
const nth_names = [_][]const u8{ "nth-child", "nth-last-child" };
const nth_type_names = [_][]const u8{ "nth-last-of-type", "nth-of-type" };
const relative_names = [_][]const u8{"has"};

const strict_names = [_][]const u8{
    "cue",
    "cue-region",
    "host",
    "host-context",
    "not",
    "slotted",
};

pub fn selector_error(stream: *const Stream, options: Options) ?u32 {
    assert(options.range.start <= options.range.end);
    assert(options.range.end <= stream.count());

    var checker: Checker = .{ .level_count = 1, .levels = undefined, .stream = stream };

    checker.levels[0] = .{ .end = options.range.end, .relative = options.relative };

    return checker.run(options.range.start);
}

fn is_matcher(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .bar_equal, .caret_equal, .dollar_equal, .equal, .star_equal, .tilde_equal => true,
        else => false,
    };
}

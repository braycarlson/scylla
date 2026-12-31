const std = @import("std");
const assert = std.debug.assert;
const Range = Stream.Range;
const Stream = @import("stream.zig");
const expression = @import("expression.zig");
const feature_error = @import("feature.zig").feature_error;

pub const Form = enum {
    container,
    import,
    media,
};

const Join = enum {
    and_only,
    closed,
    free,
    or_only,
};

const Level = struct {
    end: u32,
    join: Join = .free,
    joined: bool = false,
    state: enum { open, operand, start } = .start,
    typed: bool = false,
};

const Step = union(enum) {
    fault: u32,
    next: u32,
};

const level_count_max: u32 = expression.nest_depth_max;

const Checker = struct {
    form: Form,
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

            if (level.state != .operand) return level.end;

            checker.level_count -= 1;

            if (checker.level_count == 0) return null;

            position = level.end + 1;
        }

        unreachable;
    }

    fn step(checker: *Checker, level: *Level, position: u32) Step {
        assert(position < level.end);
        assert(checker.level_count > 0);

        return switch (level.state) {
            .open => checker.operand(level, position),
            .operand => checker.join(level, position),
            .start => checker.first(level, position),
        };
    }

    fn first(checker: *Checker, level: *Level, position: u32) Step {
        assert(level.state == .start);
        assert(position < level.end);

        const stream = checker.stream;
        const word = stream.raw[position] == .identifier and !stream.calls(position);

        if (!word) return checker.operand(level, position);

        const nested = checker.level_count > 1;
        const container = checker.form == .container;
        const next = stream.next(position + 1);

        if (stream.names(position, "not")) {
            const typed = !nested and !container and next < level.end and
                stream.raw[next] == .identifier and !stream.calls(next);

            if (typed) return checker.named(level, next);

            level.join = .closed;
            level.state = .open;

            return .{ .next = position + 1 };
        }

        if (nested) return .{ .fault = position };

        if (container) return checker.container_name(level, position);

        if (stream.names(position, "only")) {
            if (next >= level.end) return .{ .fault = level.end };
            if (stream.raw[next] != .identifier) return .{ .fault = next };
            if (stream.calls(next)) return .{ .fault = next };
            return checker.named(level, next);
        }

        return checker.named(level, position);
    }

    fn named(checker: *const Checker, level: *Level, position: u32) Step {
        assert(level.state == .start);
        assert(position < level.end);

        if (checker.stream.names_any(position, &words_reserved)) return .{ .fault = position };

        level.join = .and_only;
        level.state = .operand;
        level.typed = true;

        return .{ .next = position + 1 };
    }

    fn container_name(checker: *const Checker, level: *Level, position: u32) Step {
        assert(checker.form == .container);
        assert(level.state == .start);
        assert(position < level.end);

        const stream = checker.stream;
        if (stream.names_any(position, &words_reserved)) return .{ .fault = position };

        const next = stream.next(position + 1);

        if (next >= level.end) {
            level.state = .operand;

            return .{ .next = position + 1 };
        }

        if (stream.names(next, "not")) {
            if (!stream.calls(next)) {
                level.join = .closed;
                level.state = .open;

                return .{ .next = next + 1 };
            }
        }

        level.state = if (stream.raw[next] == .comma) .operand else .open;

        return .{ .next = position + 1 };
    }

    fn operand(checker: *Checker, level: *Level, position: u32) Step {
        assert(level.state != .operand);
        assert(position < level.end);

        const stream = checker.stream;

        switch (stream.raw[position]) {
            .identifier => {
                if (!stream.calls(position)) return .{ .fault = position };
                if (checker.reserved(position)) return .{ .fault = position };

                const close = stream.closer(position + 1) orelse return .{ .fault = level.end };
                const inner: Range = .{ .end = close, .start = position + 2 };

                if (stream.unmatched(inner)) |fault| return .{ .fault = fault };

                level.state = .operand;

                return .{ .next = close + 1 };
            },
            .paren_open => {
                const close = stream.closer(position) orelse return .{ .fault = level.end };
                const inner: Range = .{ .end = close, .start = position + 1 };

                level.state = .operand;

                if (!checker.nests(inner)) {
                    if (feature_error(stream, inner)) |fault| return .{ .fault = fault };
                    return .{ .next = close + 1 };
                }

                if (checker.level_count == level_count_max) return .{ .next = close + 1 };

                checker.levels[checker.level_count] = .{ .end = close };
                checker.level_count += 1;

                return .{ .next = position + 1 };
            },
            else => return .{ .fault = position },
        }
    }

    fn reserved(checker: *const Checker, position: u32) bool {
        assert(checker.stream.calls(position));

        const stream = checker.stream;

        if (checker.form == .container) {
            return stream.names(position, "url") and stream.kind_at(position + 2) == .url;
        }

        return stream.names_any(position, &calls_reserved);
    }

    fn nests(checker: *const Checker, inner: Range) bool {
        assert(inner.start <= inner.end);
        assert(inner.end < checker.stream.count());

        const stream = checker.stream;
        const opening = stream.next(inner.start);
        if (opening >= inner.end) return false;
        if (stream.raw[opening] == .paren_open) return true;
        if (stream.raw[opening] != .identifier) return false;

        if (!stream.calls(opening)) {
            if (!stream.names(opening, "not")) return false;

            return switch (stream.raw[stream.next(opening + 1)]) {
                .colon, .equal, .greater, .less, .paren_close => false,
                else => true,
            };
        }

        const close = stream.closer(opening + 1) orelse return false;
        const after = stream.next(close + 1);
        if (after >= inner.end) return true;
        return stream.raw[after] == .identifier;
    }

    fn join(checker: *const Checker, level: *Level, position: u32) Step {
        assert(level.state == .operand);
        assert(position < level.end);

        const stream = checker.stream;

        if (stream.raw[position] == .comma) {
            if (checker.level_count > 1) return .{ .fault = position };

            level.* = .{ .end = level.end };

            return .{ .next = position + 1 };
        }

        if (stream.calls(position)) return .{ .fault = position };

        const wanted: Join = if (stream.names(position, "and"))
            .and_only
        else if (stream.names(position, "or"))
            .or_only
        else
            return .{ .fault = position };

        const allowed = level.join == .free or level.join == wanted;

        if (!allowed) return .{ .fault = position };

        const sole = level.typed and !level.joined;

        level.join = wanted;
        level.joined = true;
        level.state = .open;

        const next = stream.next(position + 1);
        const negates = sole and next < level.end and stream.names(next, "not");

        if (!negates) return .{ .next = position + 1 };
        if (stream.calls(next)) return .{ .next = position + 1 };

        level.join = .closed;

        return .{ .next = next + 1 };
    }
};

const calls_reserved = [_][]const u8{ "layer", "supports", "url" };
const words_reserved = [_][]const u8{ "and", "layer", "not", "only", "or" };

pub fn query_error(stream: *const Stream, range: Range, form: Form) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    if (form != .container) {
        if (stream.next(range.start) >= range.end) return null;
    }

    var checker: Checker = .{
        .form = form,
        .level_count = 1,
        .levels = undefined,
        .stream = stream,
    };

    checker.levels[0] = .{ .end = range.end };

    return checker.run(range.start);
}

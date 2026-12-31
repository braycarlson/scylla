const std = @import("std");
const assert = std.debug.assert;
const Range = Stream.Range;
const Stream = @import("stream.zig");
const query_error = @import("query.zig").query_error;

const Step = union(enum) {
    fault: u32,
    next: u32,
};

pub fn charset_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    const name = stream.next(range.start);
    if (name >= range.end) return range.end;
    if (stream.raw[name] != .text) return name;
    return rest_error(stream, .{ .end = range.end, .start = name + 1 });
}

pub fn keyframes_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    const name = stream.next(range.start);
    if (name >= range.end) return range.end;

    const named = stream.raw[name] == .identifier or stream.raw[name] == .text;

    if (!named) return name;
    return rest_error(stream, .{ .end = range.end, .start = name + 1 });
}

pub fn namespace_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    const first = stream.next(range.start);
    const prefixed = first < range.end and stream.raw[first] == .identifier and
        !stream.calls(first);

    const start = if (prefixed) first + 1 else first;

    return switch (location_step(stream, .{ .end = range.end, .start = start })) {
        .fault => |position| position,
        .next => |position| rest_error(stream, .{ .end = range.end, .start = position }),
    };
}

pub fn import_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    var position = switch (location_step(stream, range)) {
        .fault => |held| return held,
        .next => |held| stream.next(held),
    };

    if (position >= range.end) return null;

    if (stream.names(position, "layer")) {
        if (stream.calls(position)) {
            const close = stream.closer(position + 1) orelse return range.end;
            const inner: Range = .{ .end = close, .start = position + 2 };

            switch (layer_name_step(stream, inner)) {
                .fault => |held| return held,
                .next => |held| if (rest_error(stream, .{
                    .end = close,
                    .start = held,
                })) |fault| return fault,
            }

            position = stream.next(close + 1);
        } else {
            position = stream.next(position + 1);
        }
    }

    if (position < range.end) {
        const supports = stream.names(position, "supports") and stream.calls(position);

        if (supports) {
            const close = stream.closer(position + 1) orelse return range.end;
            const inner: Range = .{ .end = close, .start = position + 2 };

            if (import_supports_error(stream, inner)) |fault| return fault;

            position = stream.next(close + 1);
        }
    }

    return query_error(stream, .{ .end = range.end, .start = @min(position, range.end) }, .import);
}

fn import_supports_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end < stream.count());

    const first = stream.next(range.start);
    const named = first < range.end and stream.raw[first] == .identifier and
        !stream.calls(first);

    if (named) {
        const colon = stream.next(first + 1);
        const declares = stream.raw[colon] == .colon or
            (stream.raw[colon] == .colon_colon and stream.is_custom(first));

        if (declares) return value_error(stream, .{ .end = range.end, .start = colon + 1 });
    }

    return supports_error(stream, range);
}

pub fn value_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    if (stream.unmatched(range)) |fault| return fault;

    var position = stream.next(range.start);

    for (range.start..range.end) |_| {
        if (position >= range.end) return null;

        if (Stream.closer_of(stream.raw[position]) != null) {
            position = stream.next((stream.closer(position) orelse return null) + 1);

            continue;
        }

        if (stream.raw[position] == .semicolon) return position;

        if (stream.raw[position] == .bang) {
            const word = stream.next(position + 1);
            if (word >= range.end) return range.end;
            if (!stream.names(word, "important")) return word;
            return rest_error(stream, .{ .end = range.end, .start = word + 1 });
        }

        position = stream.next(position + 1);
    }

    return null;
}

pub fn supports_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    const words = [_][]const u8{ "and", "or" };
    var joined: ?u32 = null;
    var position = stream.next(range.start);

    if (position < range.end) {
        const negated = stream.names(position, "not") and !stream.calls(position);

        if (negated) {
            return switch (condition_step(stream, .{ .end = range.end, .start = position + 1 })) {
                .fault => |fault| fault,
                .next => |next| rest_error(stream, .{ .end = range.end, .start = next }),
            };
        }
    }

    for (range.start..range.end + 1) |_| {
        position = switch (condition_step(stream, .{ .end = range.end, .start = position })) {
            .fault => |fault| return fault,
            .next => |next| stream.next(next),
        };

        if (position >= range.end) return null;
        if (stream.calls(position)) return position;
        if (!stream.names_any(position, &words)) return position;

        if (joined) |held| {
            const conjoined = stream.names(position, "and");
            if (conjoined != stream.names(held, "and")) return position;
        }

        joined = position;
        position = stream.next(position + 1);
    }

    unreachable;
}

fn condition_step(stream: *const Stream, range: Range) Step {
    assert(range.start <= range.end + 1);
    assert(range.end <= stream.count());

    const first = stream.next(range.start);
    if (first >= range.end) return .{ .fault = range.end };

    const function = stream.calls(first);
    const bare = function and stream.kind_at(first + 2) == .url;
    const opens = function or stream.raw[first] == .paren_open;

    if (bare) return .{ .fault = first };
    if (!opens) return .{ .fault = first };

    const open = if (function) first + 1 else first;
    const close = stream.closer(open) orelse return .{ .fault = range.end };

    if (stream.unmatched(.{ .end = close, .start = open + 1 })) |fault| {
        return .{ .fault = fault };
    }

    return .{ .next = close + 1 };
}

pub fn layer_error(stream: *const Stream, range: Range, blocked: bool) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    var position = stream.next(range.start);

    if (position >= range.end) return if (blocked) null else range.end;

    for (range.start..range.end) |_| {
        const after = switch (layer_name_step(stream, .{ .end = range.end, .start = position })) {
            .fault => |fault| return fault,
            .next => |next| stream.next(next),
        };

        if (after >= range.end) return null;
        if (blocked) return after;
        if (stream.raw[after] != .comma) return after;

        position = stream.next(after + 1);
    }

    return position;
}

fn layer_name_step(stream: *const Stream, range: Range) Step {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    var position = stream.next(range.start);

    for (range.start..range.end + 1) |_| {
        if (position >= range.end) return .{ .fault = range.end };
        if (stream.raw[position] != .identifier) return .{ .fault = position };

        const dot = stream.next(position + 1);
        const dotted = dot < range.end and stream.raw[dot] == .dot and !stream.spaced(dot);

        if (!dotted) return .{ .next = position + 1 };

        position = stream.next(dot + 1);

        if (stream.spaced(position)) return .{ .fault = @min(position, range.end) };
    }

    return .{ .fault = range.end };
}

fn location_step(stream: *const Stream, range: Range) Step {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    const first = stream.next(range.start);
    if (first >= range.end) return .{ .fault = range.end };
    if (stream.raw[first] == .text) return .{ .next = first + 1 };

    const located = stream.names(first, "url") and stream.calls(first);

    if (!located) return .{ .fault = first };

    const close = stream.closer(first + 1) orelse return .{ .fault = range.end };

    return .{ .next = close + 1 };
}

fn rest_error(stream: *const Stream, range: Range) ?u32 {
    assert(range.start <= range.end);
    assert(range.end <= stream.count());

    const next = stream.next(range.start);
    return if (next < range.end) next else null;
}

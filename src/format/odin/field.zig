const std = @import("std");
const assert = std.debug.assert;
const Elements = @import("nodes.zig").Elements;
const Nodes = @import("nodes.zig").Nodes;
const Range = @import("nodes.zig").Range;

pub const Field = struct {
    colon: ?u32,
    end: u32,
    equal: ?u32,
    node: u32,
    start: u32,

    pub fn is_flagged(field: *const Field, nodes: *const Nodes, name: []const u8) bool {
        assert(field.start <= field.end);
        assert(name.len > 0);

        for (field.start..field.colon orelse field.names_start(nodes)) |index| {
            const token: u32 = @intCast(index);

            if (nodes.kinds[token] == .hash) {
                const word = nodes.token_text(nodes.token_beyond(token + 1));
                if (std.mem.eql(u8, word, name[1..])) return true;
            }

            if (std.mem.eql(u8, nodes.token_text(token), name)) return true;
        }

        return false;
    }

    pub fn is_named(field: *const Field, nodes: *const Nodes) bool {
        assert(field.start <= field.end);

        const colon = field.colon orelse return false;
        var start = field.names_start(nodes);

        for (start..colon) |_| {
            const name = name_next(nodes, .{ .end = colon, .start = start }) orelse return false;
            if (!std.mem.eql(u8, nodes.token_text(name.token), "_")) return true;

            start = name.end;
        }

        return false;
    }

    pub fn names_start(field: *const Field, nodes: *const Nodes) u32 {
        assert(field.start <= field.end);

        var token = nodes.token_beyond(field.start);

        for (field.start..field.end) |_| {
            switch (nodes.kinds[token]) {
                .directive, .using_keyword => token = nodes.token_beyond(token + 1),
                .hash => {
                    const word = nodes.token_beyond(token + 1);

                    token = nodes.token_beyond(word + 1);
                },
                else => break,
            }
        }

        return @min(token, field.end);
    }

    pub fn names_width(field: *const Field, nodes: *const Nodes) u32 {
        assert(field.start <= field.end);

        const colon = field.colon orelse return 0;
        var count: u32 = 0;
        var start = field.names_start(nodes);
        var width: u32 = 0;

        for (start..colon) |_| {
            const name = name_next(nodes, .{ .end = colon, .start = start }) orelse break;

            count += 1;
            start = name.end;

            if (!name.is_generic) width += runes_of(nodes.token_text(name.token));
        }

        const joined = width + 2 * (count -| 1);

        assert(joined >= width);

        return joined;
    }
};

pub const Name = struct { end: u32, is_generic: bool, token: u32 };

pub fn field_next(nodes: *const Nodes, node: u32, range: Range) ?Field {
    assert(node < nodes.tree.count());
    assert(range.start <= range.end);

    const start = nodes.token_beyond(range.start);

    if (start >= range.end) return null;

    var elements = nodes.elements(node, .{ .end = range.end, .start = start });

    if (names_skipped(nodes, &elements)) |held| {
        switch (nodes.kind_of(held)) {
            .default_parameter,
            .default_type,
            .field,
            .named_type,
            .parameter,
            .struct_member,
            => return field_of(nodes, held, .{
                .end = nodes.end_of(held),
                .start = start,
            }),
            .type => {
                if (nodes.start_of(held) == start) {
                    return field_of(nodes, held, .{ .end = nodes.end_of(held), .start = start });
                }
            },
            else => {},
        }
    }

    const colon = nodes.token_within(node, .colon, .{ .end = range.end, .start = start });
    const comma_start = colon orelse start;
    const end = nodes.token_within(
        node,
        .comma,
        .{ .end = range.end, .start = comma_start },
    ) orelse range.end;

    return field_of(nodes, node, .{ .end = end, .start = start });
}

pub fn field_beyond(nodes: *const Nodes, field: *const Field, end: u32) u32 {
    assert(end <= nodes.tokens.len);
    assert(field.start <= field.end);

    if (field.end >= end) return end;

    const token = nodes.token_beyond(field.end);

    if (token >= end) return end;
    if (!nodes.is_token(token, .comma)) return token;
    return @min(nodes.token_beyond(token + 1), end);
}

pub fn name_next(nodes: *const Nodes, range: Range) ?Name {
    assert(range.start <= range.end);

    var token = nodes.token_beyond(range.start);

    for (range.start..range.end) |_| {
        if (token >= range.end) return null;

        switch (nodes.kinds[token]) {
            .directive, .using_keyword => token = nodes.token_beyond(token + 1),
            .hash => {
                const word = nodes.token_beyond(token + 1);

                token = nodes.token_beyond(word + 1);
            },
            else => break,
        }
    } else return null;

    const is_generic = nodes.is_token(token, .dollar);

    if (is_generic) token = nodes.token_beyond(token + 1);

    var end = nodes.token_beyond(token + 1);

    if (nodes.is_token(end, .comma)) end = nodes.token_beyond(end + 1);

    return .{ .end = @min(end, range.end), .is_generic = is_generic, .token = token };
}

pub fn names_skipped(nodes: *const Nodes, elements: *Elements) ?u32 {
    for (0..nodes.tree.count()) |_| {
        const element = elements.next() orelse return null;

        if (nodes.kind_of(element.first) != .identifier_node) return element.first;
    }

    return null;
}

fn field_of(nodes: *const Nodes, node: u32, range: Range) Field {
    assert(node < nodes.tree.count());
    assert(range.start <= range.end);

    const joint = nodes.token_within(node, .colon_equal, range);
    const colon = joint orelse nodes.token_within(node, .colon, range);

    return .{
        .colon = colon,
        .end = range.end,
        .equal = joint orelse nodes.token_within(node, .equal, range),
        .node = node,
        .start = range.start,
    };
}

fn runes_of(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    const count = std.unicode.utf8CountCodepoints(text) catch text.len;

    assert(count <= text.len);

    return @intCast(count);
}

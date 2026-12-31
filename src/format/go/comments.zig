const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Lines = @import("../lines.zig").Lines;
const Nodes = @import("nodes.zig").Nodes;
const doc = @import("doc.zig");
const is_semicolon = @import("nodes.zig").is_semicolon;

pub const Comments = struct {
    groups: ArrayType(Group),
    items: ArrayType(Comment),
    order: ArrayType(u32),
    texts: Buffer,

    pub const Capacity = struct {
        comment_count_max: u32,
        text_bytes_max: u32,
    };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Comments {
        assert(capacity.comment_count_max > 0);
        assert(capacity.text_bytes_max > 0);

        var groups: ArrayType(Group) = try .init(gpa, capacity.comment_count_max);
        errdefer groups.deinit(gpa);

        var items: ArrayType(Comment) = try .init(gpa, capacity.comment_count_max);
        errdefer items.deinit(gpa);

        var order: ArrayType(u32) = try .init(gpa, capacity.comment_count_max);
        errdefer order.deinit(gpa);

        const texts: Buffer = try .init(gpa, capacity.text_bytes_max);

        assert(groups.capacity() == items.capacity());
        assert(groups.capacity() == order.capacity());

        return .{ .groups = groups, .items = items, .order = order, .texts = texts };
    }

    pub fn deinit(comments: *Comments, gpa: std.mem.Allocator) void {
        assert(comments.groups.capacity() == comments.items.capacity());

        comments.texts.deinit(gpa);
        comments.order.deinit(gpa);
        comments.items.deinit(gpa);
        comments.groups.deinit(gpa);
        comments.* = undefined;
    }

    pub fn fill(comments: *Comments, nodes: *const Nodes, lines: *Lines) error{Overflow}!void {
        assert(nodes.tokens.len == nodes.kinds.len);
        assert(lines.count() > 0);

        comments.groups.clear();
        comments.items.clear();
        comments.order.clear();
        comments.texts.clear();

        const count: u32 = @intCast(nodes.tokens.len);
        var line_previous: u32 = 0;
        var token: u32 = 0;

        for (0..nodes.tokens.len) |_| {
            if (token >= count) break;

            if (nodes.kinds[token] != .comment) {
                line_previous = line_of_token(nodes, lines, token);
                token += 1;

                continue;
            }

            token = try comments.fill_gap(nodes, lines, .{
                .line_previous = line_previous,
                .token = token,
            });
        }

        for (0..comments.groups.count()) |index| comments.order.push(@intCast(index));

        assert(comments.order.count() == comments.groups.count());
    }

    fn fill_gap(
        comments: *Comments,
        nodes: *const Nodes,
        lines: *Lines,
        gap: Gap,
    ) error{Overflow}!u32 {
        assert(gap.token < nodes.tokens.len);
        assert(lines.count() > 0);
        assert(nodes.kinds[gap.token] == .comment);

        const first = comments.items.count();
        var token_next = gap.token;

        for (gap.token..nodes.tokens.len) |_| {
            if (nodes.kinds[token_next] != .comment) break;

            try comments.push(nodes, token_next);

            token_next += 1;

            if (token_next == nodes.tokens.len) break;
        }

        const last = comments.items.count();
        const line_next = line_of_token(nodes, lines, token_next);
        var index = first;

        if (lines.line_of(comments.items.get(first).slash) == gap.line_previous) {
            const run = comments.run_of(lines, .{ .end = last, .first = first, .reach = 0 });
            const is_end = token_next == nodes.tokens.len;
            const is_stop = is_end or is_semicolon(nodes.kinds[token_next]);
            const is_followed = run.end < last;

            const line_after = if (is_followed)
                lines.line_of(comments.items.get(run.end).slash)
            else
                line_next;

            index = run.end;

            try comments.groups.pushed(.{
                .count = run.end - first,
                .first = first,
                .is_lead = false,
                .is_line = is_stop or line_after != run.line_end,
                .token_next = token_next,
            });
        }

        try comments.fill_rest(lines, .{
            .end = last,
            .first = index,
            .line_next = line_next,
            .token_next = token_next,
        });

        assert(token_next > gap.token);

        return token_next;
    }

    fn fill_rest(comments: *Comments, lines: *Lines, rest: Rest) error{Overflow}!void {
        assert(rest.first <= rest.end);
        assert(lines.count() > 0);
        assert(rest.end == comments.items.count());

        var index = rest.first;
        var line_end: u32 = 0;

        for (rest.first..rest.end) |_| {
            if (index >= rest.end) break;

            const run = comments.run_of(lines, .{ .end = rest.end, .first = index, .reach = 1 });

            try comments.groups.pushed(.{
                .count = run.end - index,
                .first = index,
                .is_lead = false,
                .is_line = false,
                .token_next = rest.token_next,
            });

            index = run.end;
            line_end = run.line_end;
        }

        if (line_end == 0) return;
        if (line_end + 1 != rest.line_next) return;

        const groups = comments.groups.slice();

        groups[groups.len - 1].is_lead = true;
    }

    pub fn group(comments: *const Comments, index: u32) []const Comment {
        assert(index < comments.groups.count());

        const held = comments.groups.get(index);

        assert(held.count > 0);

        return comments.items.const_slice()[held.first..][0..held.count];
    }

    pub fn group_end(comments: *const Comments, index: u32) u32 {
        assert(index < comments.groups.count());

        const items = comments.group(index);
        const last = &items[items.len - 1];

        return last.end();
    }

    pub fn lead_at(comments: *const Comments, token: u32) ?u32 {
        assert(token < std.math.maxInt(u32));

        const groups = comments.groups.const_slice();
        const after = std.sort.partitionPoint(Group, groups, token, precedes_or_arrives);
        if (after == 0) return null;

        const held = groups[after - 1];
        if (held.token_next != token) return null;
        if (!held.is_lead) return null;

        const index: u32 = @intCast(after - 1);

        assert(index < comments.groups.count());

        return index;
    }

    pub fn line_at(comments: *const Comments, token: u32) ?u32 {
        assert(token < std.math.maxInt(u32));

        const groups = comments.groups.const_slice();
        const index: u32 = @intCast(std.sort.partitionPoint(Group, groups, token, precedes));
        if (index == groups.len) return null;
        if (groups[index].token_next != token) return null;
        if (!groups[index].is_line) return null;

        assert(index < groups.len);

        return index;
    }

    fn push(comments: *Comments, nodes: *const Nodes, token: u32) error{Overflow}!void {
        assert(nodes.kinds[token] == .comment);

        const raw = nodes.text_at(token);
        const is_block = raw[1] == '*';
        const is_plain = std.mem.findScalar(u8, raw, '\r') == null;
        var text = raw;

        if (!is_plain) {
            const start = comments.texts.count();

            try doc.strip_cr(raw, is_block, &comments.texts);

            text = comments.texts.const_slice()[start..];
        }

        try comments.items.pushed(.{
            .is_block = is_block,
            .is_broken = !is_block or std.mem.findScalar(u8, text, '\n') != null,
            .slash = nodes.tokens[token].offset,
            .text = text,
            .token = token,
        });
    }

    fn run_of(comments: *const Comments, lines: *Lines, start: Start) Run {
        assert(start.first < start.end);
        assert(start.end <= comments.items.count());
        assert(lines.count() > 0);

        const items = comments.items.const_slice();
        var end = start.first;
        var line_end = lines.line_of(items[end].slash);

        for (start.first..start.end) |_| {
            if (end == start.end) break;

            const item = &items[end];
            const line = lines.line_of(item.slash);
            if (line > line_end + start.reach) break;

            line_end = line;

            if (item.is_block) line_end += @intCast(std.mem.countScalar(u8, item.text, '\n'));

            end += 1;
        }

        assert(end > start.first);

        return .{ .end = end, .line_end = line_end };
    }

    pub fn trailing(comments: *const Comments, nodes: *const Nodes, node: u32) ?u32 {
        assert(node < nodes.tree.count());

        const token = nodes.after(node);
        if (token == nodes.tokens.len) return comments.line_at(token);

        return switch (nodes.kinds[token]) {
            .newline => comments.line_at(token),
            .semicolon => comments.line_at(nodes.token_next(token)),
            else => null,
        };
    }
};

pub const Comment = struct {
    is_block: bool,
    is_broken: bool,
    slash: u32,
    text: []const u8,
    token: u32,

    pub fn end(comment: *const Comment) u32 {
        assert(comment.text.len > 1);

        return comment.slash + @as(u32, @intCast(comment.text.len));
    }
};

pub const Group = struct {
    count: u32,
    first: u32,
    is_lead: bool,
    is_line: bool,
    token_next: u32,
};

const Gap = struct {
    line_previous: u32,
    token: u32,
};

const Rest = struct {
    end: u32,
    first: u32,
    line_next: u32,
    token_next: u32,
};

const Run = struct {
    end: u32,
    line_end: u32,
};

const Start = struct {
    end: u32,
    first: u32,
    reach: u32,
};

fn line_of_token(nodes: *const Nodes, lines: *Lines, token: u32) u32 {
    assert(token <= nodes.tokens.len);
    assert(lines.count() > 0);

    if (token == nodes.tokens.len) return lines.line_of(@intCast(nodes.source.len));

    const offset = nodes.tokens[token].offset;
    const is_empty = nodes.kinds[token] == .newline and nodes.tokens[token].length == 0;

    if (!is_empty) return lines.line_of(offset);
    if (token == 0) return lines.line_of(offset);
    if (nodes.kinds[token - 1] != .comment) return lines.line_of(offset);
    if (nodes.tokens[token - 1].end() != offset) return lines.line_of(offset);
    return lines.line_of(nodes.tokens[token - 1].offset);
}

fn precedes(token: u32, group: Group) bool {
    assert(token < std.math.maxInt(u32));
    assert(group.count > 0);

    return group.token_next < token;
}

fn precedes_or_arrives(token: u32, group: Group) bool {
    assert(token < std.math.maxInt(u32));
    assert(group.count > 0);

    return group.token_next <= token;
}

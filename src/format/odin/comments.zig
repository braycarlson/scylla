const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Kind = @import("../../syntax.zig").odin.Kind;
const Lines = @import("../lines.zig").Lines;
const Position = @import("../lines.zig").Position;
const Token = @import("../../syntax.zig").Token;

pub const Comments = struct {
    groups: ArrayType(Group),
    items: ArrayType(Comment),
    kinds: []const Kind,
    regions: ArrayType(Region),
    tokens: []const Token,

    pub fn init(gpa: std.mem.Allocator, capacity: u32) std.mem.Allocator.Error!Comments {
        assert(capacity > 0);

        var groups: ArrayType(Group) = try .init(gpa, capacity);
        errdefer groups.deinit(gpa);

        var items: ArrayType(Comment) = try .init(gpa, capacity);
        errdefer items.deinit(gpa);

        const regions: ArrayType(Region) = try .init(gpa, capacity);

        assert(groups.capacity() == items.capacity());

        return .{
            .groups = groups,
            .items = items,
            .kinds = &.{},
            .regions = regions,
            .tokens = &.{},
        };
    }

    pub fn deinit(comments: *Comments, gpa: std.mem.Allocator) void {
        assert(comments.groups.capacity() == comments.items.capacity());

        comments.regions.deinit(gpa);
        comments.items.deinit(gpa);
        comments.groups.deinit(gpa);
        comments.* = undefined;
    }

    pub fn fill(comments: *Comments, input: *const Input, lines: *Lines) error{Overflow}!void {
        assert(input.tokens.len == input.kinds.len);
        assert(lines.count() > 0);

        comments.groups.clear();
        comments.items.clear();
        comments.regions.clear();
        comments.kinds = input.kinds;
        comments.tokens = input.tokens;

        var line_previous: u32 = 0;
        var token: u32 = 0;

        for (0..input.tokens.len) |_| {
            if (token >= input.tokens.len) break;

            if (is_comment(input.kinds[token])) {
                token = try comments.fill_run(input, lines, .{
                    .line_previous = line_previous,
                    .token = token,
                });
            } else {
                line_previous = lines.line_of(input.tokens[token].offset);
                token += 1;
            }
        }

        try comments.fill_regions(input.source);
    }

    fn fill_run(
        comments: *Comments,
        input: *const Input,
        lines: *Lines,
        run: Run,
    ) error{Overflow}!u32 {
        assert(run.token < input.tokens.len);
        assert(is_comment(input.kinds[run.token]));

        var line_end = lines.line_of(input.tokens[run.token].offset);
        var reach: u32 = if (line_end == run.line_previous) 0 else 1;
        var start = comments.items.count();
        var token = run.token;

        for (run.token..input.tokens.len) |_| {
            if (token == input.tokens.len) break;
            if (!is_comment(input.kinds[token])) break;

            const comment = comment_of(input, lines, token);

            if (comment.position.line > line_end + reach) {
                try comments.group_close(start);

                reach = 1;
                start = comments.items.count();
            }

            try comments.items.pushed(comment);

            token += 1;
            line_end = comment.line_end;

            if (token < input.tokens.len) {
                const line_next = lines.line_of(input.tokens[token].offset);

                if (line_next > comment.position.line) line_end += 1;
            }
        }

        try comments.group_close(start);

        assert(token > run.token);

        return token;
    }

    fn group_close(comments: *Comments, start: u32) error{Overflow}!void {
        assert(start < comments.items.count());

        try comments.groups.pushed(.{ .end = comments.items.count(), .start = start });
    }

    fn fill_regions(comments: *Comments, source: []const u8) error{Overflow}!void {
        assert(comments.regions.empty());
        assert(source.len <= std.math.maxInt(u32));

        var opened: ?Position = null;
        var is_empty = true;

        for (comments.groups.const_slice()) |group| {
            for (comments.items.const_slice()[group.start..group.end]) |comment| {
                switch (action_of(comment.text)) {
                    .disable => {
                        is_empty = true;
                        opened = comment.position;
                    },
                    .enable => {
                        const position = opened orelse continue;
                        const indentation = comment.position.column - 1;
                        const start = position.offset -| indentation;

                        try comments.regions.pushed(.{
                            .is_empty = is_empty,
                            .line_end = comment.position.line,
                            .line_start = position.line,
                            .text = source[start..comment.end()],
                        });

                        opened = null;
                    },
                    .none => {},
                }
            }

            is_empty = false;
        }
    }

    pub fn group_items(comments: *const Comments, index: u32) []const Comment {
        assert(index < comments.groups.count());

        const group = comments.groups.get(index);

        assert(group.start < group.end);

        return comments.items.const_slice()[group.start..group.end];
    }

    pub fn is_any_within(comments: *const Comments, range: Range) bool {
        assert(range.group_first <= comments.groups.count());

        if (range.group_first == comments.groups.count()) return false;

        const first = comments.groups.get(range.group_first).start;
        const items = comments.items.const_slice()[first..];
        const index = std.sort.partitionPoint(Comment, items, range.start, is_before);
        if (index == items.len) return false;
        return items[index].position.offset <= range.end;
    }

    pub fn joint_before(comments: *const Comments, offset: u32) u32 {
        assert(comments.kinds.len == comments.tokens.len);

        const tokens = comments.tokens;
        const count = std.sort.partitionPoint(Token, tokens, offset, is_token_before);
        var index = count;

        for (0..count) |_| {
            index -= 1;

            const kind = comments.kinds[index];

            if (is_comment(kind)) continue;
            if (kind == .newline) continue;
            return if (kind.ends_statement()) tokens[index].offset else 0;
        }

        return 0;
    }

    pub fn region_at(comments: *const Comments, line: u32) ?Region {
        assert(line > 0);

        const regions = comments.regions.const_slice();
        const index = std.sort.partitionPoint(Region, regions, line, is_above);
        if (index == regions.len) return null;
        if (regions[index].line_start > line) return null;

        assert(regions[index].line_end >= line);

        return regions[index];
    }
};

pub const Comment = struct {
    is_block: bool,
    line_end: u32,
    position: Position,
    text: []const u8,

    fn end(comment: *const Comment) u32 {
        assert(comment.text.len > 0);

        return comment.position.offset + @as(u32, @intCast(comment.text.len));
    }
};

pub const Input = struct {
    kinds: []const Kind,
    source: []const u8,
    tokens: []const Token,
};

pub const Range = struct { end: u32, group_first: u32, start: u32 };

pub const Region = struct {
    is_empty: bool,
    line_end: u32,
    line_start: u32,
    text: []const u8,
};

const Action = enum { disable, enable, none };
const Group = struct { end: u32, start: u32 };
const Run = struct { line_previous: u32, token: u32 };

fn action_of(text: []const u8) Action {
    assert(text.len > 0);

    const body = std.mem.cutPrefix(u8, text, "//") orelse return .none;
    const trimmed = std.mem.trimStart(u8, body, space_bytes);
    const named = std.mem.cutPrefix(u8, trimmed, "odinfmt:") orelse return .none;
    const action = std.mem.trim(u8, named, space_bytes);
    if (std.mem.eql(u8, action, "disable")) return .disable;
    if (std.mem.eql(u8, action, "enable")) return .enable;
    return .none;
}

fn comment_of(input: *const Input, lines: *Lines, token: u32) Comment {
    assert(token < input.tokens.len);
    assert(is_comment(input.kinds[token]));

    const text = input.tokens[token].text(input.source);
    const position = lines.position_of(input.tokens[token].offset);
    const is_block = input.kinds[token] == .comment_block;
    const breaks = std.mem.countScalar(u8, text, '\n');

    return .{
        .is_block = is_block,
        .line_end = position.line + @as(u32, @intCast(breaks)),
        .position = position,
        .text = text,
    };
}

fn is_above(line: u32, region: Region) bool {
    assert(region.line_start <= region.line_end);

    return region.line_end < line;
}

fn is_before(offset: u32, comment: Comment) bool {
    assert(comment.text.len > 0);

    return comment.position.offset < offset;
}

fn is_token_before(offset: u32, token: Token) bool {
    return token.offset < offset;
}

pub fn is_comment(kind: Kind) bool {
    return switch (kind) {
        .comment, .comment_block => true,
        else => false,
    };
}

const space_bytes = " \t\r\n\x0b\x0c";

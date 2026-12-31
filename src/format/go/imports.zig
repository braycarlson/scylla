const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Comments = @import("comments.zig").Comments;
const Lines = @import("../lines.zig").Lines;
const Nodes = @import("nodes.zig").Nodes;
const PythonVersion = @import("../../syntax.zig").python.stdlib.PythonVersion;
const doc = @import("doc.zig");
const is_printable = @import("../../syntax.zig").python.unicode_printable.is_printable;
const unicode = @import("../../text.zig").unicode;

pub const Imports = struct {
    assigned: ArrayType(Assigned),
    blocks: ArrayType(Block),
    items: ArrayType(Import),
    spans: ArrayType(Offsets),
    texts: Buffer,

    pub const Capacity = struct {
        import_count_max: u32,
        text_bytes_max: u32,
    };

    pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Imports {
        assert(capacity.import_count_max > 0);
        assert(capacity.text_bytes_max > 0);

        var assigned: ArrayType(Assigned) = try .init(gpa, capacity.import_count_max);
        errdefer assigned.deinit(gpa);

        var blocks: ArrayType(Block) = try .init(gpa, capacity.import_count_max);
        errdefer blocks.deinit(gpa);

        var items: ArrayType(Import) = try .init(gpa, capacity.import_count_max);
        errdefer items.deinit(gpa);

        var spans: ArrayType(Offsets) = try .init(gpa, capacity.import_count_max);
        errdefer spans.deinit(gpa);

        const texts: Buffer = try .init(gpa, capacity.text_bytes_max);

        assert(items.capacity() == spans.capacity());

        return .{
            .assigned = assigned,
            .blocks = blocks,
            .items = items,
            .spans = spans,
            .texts = texts,
        };
    }

    pub fn deinit(imports: *Imports, gpa: std.mem.Allocator) void {
        assert(imports.items.capacity() == imports.spans.capacity());

        imports.texts.deinit(gpa);
        imports.spans.deinit(gpa);
        imports.items.deinit(gpa);
        imports.blocks.deinit(gpa);
        imports.assigned.deinit(gpa);
        imports.* = undefined;
    }

    pub fn block_of(imports: *const Imports, node: u32) ?Block {
        assert(node > 0);

        const blocks = imports.blocks.const_slice();
        const at = std.sort.partitionPoint(Block, blocks, node, precedes);
        if (at == blocks.len) return null;
        if (blocks[at].node != node) return null;
        return blocks[at];
    }

    pub fn sort(imports: *Imports, context: *const Context) error{Overflow}!void {
        assert(context.nodes.tree.count() > 0);
        assert(context.comments.order.count() == context.comments.groups.count());

        imports.blocks.clear();
        imports.items.clear();
        imports.texts.clear();

        const nodes = context.nodes;
        var child = nodes.tree.child_first_of(0);

        for (0..nodes.tree.count()) |_| {
            const node = child orelse break;

            child = nodes.sibling(node);

            if (nodes.kind_of(node) == .ident) continue;
            if (nodes.kind_of(node) != .gen_decl) break;

            const keyword = nodes.token_first(node);
            if (nodes.kinds[keyword] != .import_keyword) break;
            if (nodes.kinds[nodes.token_next(keyword)] != .paren_open) continue;

            try imports.sort_block(context, node);
        }
    }

    fn sort_block(
        imports: *Imports,
        context: *const Context,
        node: u32,
    ) error{Overflow}!void {
        assert(context.nodes.kind_of(node) == .gen_decl);

        const nodes = context.nodes;
        const first = imports.items.count();
        var child = nodes.tree.child_first_of(node);

        for (0..nodes.tree.count()) |_| {
            const held = child orelse break;

            try imports.items.pushed(try imports.import_of(context, held));

            child = nodes.sibling(held);
        }

        const close = nodes.tokens[nodes.token_last(node)].offset;
        const count = imports.items.count() - first;
        var kept = first;
        var start = first;

        for (first..first + count) |index| {
            const at: u32 = @intCast(index);
            if (at == start) continue;

            const items = imports.items.const_slice();
            const line = context.lines.line_of(items[at].start);
            const line_previous = context.lines.line_of(items[at - 1].end);
            if (line <= line_previous + 1) continue;

            kept = try imports.sort_run(context, .{
                .close = close,
                .end = at,
                .kept = kept,
                .start = start,
            });

            start = at;
        }

        kept = try imports.sort_run(context, .{
            .close = close,
            .end = first + count,
            .kept = kept,
            .start = start,
        });

        imports.items.truncate(kept);
        try imports.blocks.pushed(.{ .count = kept - first, .first = first, .node = node });

        if (kept == first) return;

        const last = context.lines.line_of(imports.items.get(kept - 1).start);
        const line_close = context.lines.line_of(close);

        if (line_close < last + 2) return;

        for (last + 1..line_close) |_| {
            context.lines.merge(context.lines.line_of(close) - 1);
        }
    }

    fn import_of(
        imports: *Imports,
        context: *const Context,
        node: u32,
    ) error{Overflow}!Import {
        assert(context.nodes.kind_of(node) == .import_spec);

        const nodes = context.nodes;
        const start = nodes.token_first(node);
        const is_named = nodes.kinds[start] != .string_literal;
        const path = if (is_named) nodes.token_next(start) else start;
        const text = try doc.literal_of(nodes.text_at(path), &imports.texts);

        const key = unquoted(text, &imports.texts) catch |err| switch (err) {
            error.Overflow => |held| return held,
            error.PathInvalid => "",
        };

        const group = context.comments.trailing(nodes, node);

        const comment = if (group) |held|
            try imports.text_of(context.comments, held)
        else
            "";

        return .{
            .assigned_count = 0,
            .assigned_first = 0,
            .comment = comment,
            .end = nodes.tokens[path].end(),
            .group = group,
            .is_moved = false,
            .key = key,
            .name = if (is_named) start else null,
            .node = node,
            .path = path,
            .start = nodes.tokens[start].offset,
            .title = if (is_named) nodes.text_at(start) else "",
        };
    }

    fn sort_run(
        imports: *Imports,
        context: *const Context,
        run: SortRun,
    ) error{Overflow}!u32 {
        assert(run.kept <= run.start);
        assert(run.start <= run.end);
        assert(run.end <= imports.items.count());

        const items = imports.items.slice();

        if (run.end == run.start) return run.kept;

        if (run.end - run.start == 1) {
            items[run.kept] = items[run.start];

            const kept = run.kept + 1;

            assert(kept <= run.end);

            return kept;
        }

        imports.spans.clear();

        for (items[run.start..run.end]) |*item| {
            imports.spans.push(.{ .end = item.end, .start = item.start });
        }

        const groups = imports.groups_of(context);

        try imports.assign(context, run, groups);
        std.sort.block(Import, items[run.start..run.end], {}, Import.less_than);

        var kept = run.kept;

        for (run.start..run.end) |index| {
            const is_last = index + 1 == run.end;
            const item = &items[index];

            if (!is_last) {
                if (Import.is_repeated(items[index..][0..2])) {
                    const line = context.lines.line_of(item.start);

                    if (line != context.lines.line_of(run.close)) context.lines.merge(line);
                    continue;
                }
            }

            items[kept] = item.*;
            kept += 1;
        }

        imports.move(context, .{ .count = kept - run.kept, .first = run.kept });
        std.sort.block(
            u32,
            context.comments.order.slice()[groups.first..groups.end],
            @as(*const Comments, context.comments),
            group_less_than,
        );

        assert(kept > run.kept);

        return kept;
    }

    fn assign(
        imports: *Imports,
        context: *const Context,
        run: SortRun,
        groups: GroupRange,
    ) error{Overflow}!void {
        assert(run.end - run.start == imports.spans.count());
        assert(groups.first <= groups.end);
        assert(groups.end <= context.comments.order.count());

        const items = imports.items.slice()[run.start..run.end];
        const spans = imports.spans.const_slice();
        var index: u32 = 0;

        imports.assigned.clear();

        for (context.comments.order.const_slice()[groups.first..groups.end]) |group| {
            const slash = context.comments.group(group)[0].slash;

            for (index..spans.len) |_| {
                if (index + 1 == spans.len) break;
                if (spans[index + 1].start > slash) break;

                index += 1;
            }

            const is_before = index == 0 and spans[0].start > slash;
            var is_left = is_before;

            if (!is_before) {
                const line = context.lines.line_of(spans[index].start);
                const is_followed = index + 1 < spans.len;
                const is_below = line + 1 == context.lines.line_of(slash);
                const is_passed = is_followed and is_below;

                if (is_passed) {
                    index += 1;
                    is_left = true;
                }
            }

            const item = &items[index];

            if (item.assigned_count == 0) item.assigned_first = imports.assigned.count();

            item.assigned_count += 1;
            try imports.assigned.pushed(.{ .group = group, .is_left = is_left });
        }
    }

    fn groups_of(imports: *const Imports, context: *const Context) GroupRange {
        assert(imports.spans.count() > 1);
        assert(context.lines.count() > 0);

        const lines = context.lines;
        const spans = imports.spans.const_slice();
        const begin = lines.start_of(lines.line_of(spans[0].start));
        const last = spans[spans.len - 1].end;
        const line_last = lines.line_of(last);
        const end = if (line_last == lines.count()) last else lines.start_of(line_last + 1);
        const order = context.comments.order.const_slice();
        const first: u32 = @intCast(std.sort.partitionPoint(
            u32,
            order,
            @as(Query, .{ .comments = context.comments, .offset = begin }),
            group_precedes,
        ));

        var stop = first;

        for (order[first..]) |group| {
            if (context.comments.group_end(group) >= end) break;

            stop += 1;
        }

        return .{ .end = stop, .first = first };
    }

    fn move(imports: *Imports, context: *const Context, range: MoveRange) void {
        assert(range.first + range.count <= imports.items.count());
        assert(range.count <= imports.spans.count());

        const comments = context.comments;
        const items = imports.items.slice()[range.first..][0..range.count];

        for (items, imports.spans.const_slice()[0..range.count]) |*item, span| {
            item.end = span.end;
            item.is_moved = true;
            item.start = span.start;

            const assigned = imports.assigned.const_slice()[item.assigned_first..];

            for (assigned[0..item.assigned_count]) |held| {
                const slash = if (held.is_left) span.start - 1 else span.end;
                const group = comments.groups.get(held.group);

                for (comments.items.slice()[group.first..][0..group.count]) |*comment| {
                    comment.slash = slash;
                }
            }
        }
    }

    fn text_of(
        imports: *Imports,
        comments: *const Comments,
        group: u32,
    ) error{Overflow}![]const u8 {
        assert(group < comments.groups.count());

        const start = imports.texts.count();
        var is_blank = true;
        var is_filled = false;

        for (comments.group(group)) |*comment| {
            var body = comment.text[2..];

            if (comment.is_block) {
                body = body[0 .. body.len - 2];
            } else if (std.mem.startsWith(u8, body, " ")) {
                body = body[1..];
            } else if (doc.is_directive(body)) {
                continue;
            } else {}

            var rows = std.mem.splitScalar(u8, body, '\n');

            for (0..body.len + 1) |_| {
                const row = rows.next() orelse break;
                const line = std.mem.trimEnd(u8, row, " \t\n\r");
                const is_empty = line.len == 0;
                const is_dropped = is_empty and is_blank;

                is_blank = is_empty;

                if (is_dropped) continue;
                if (is_filled) try imports.texts.push("\n");

                is_filled = true;
                try imports.texts.push(line);
            }
        }

        const is_open = is_filled and !is_blank;

        if (is_open) try imports.texts.push("\n");
        return imports.texts.const_slice()[start..];
    }
};

pub const Context = struct {
    comments: *Comments,
    lines: *Lines,
    nodes: *const Nodes,
};

pub const Block = struct {
    count: u32,
    first: u32,
    node: u32,
};

pub const Import = struct {
    assigned_count: u32,
    assigned_first: u32,
    comment: []const u8,
    end: u32,
    group: ?u32,
    is_moved: bool,
    key: []const u8,
    name: ?u32,
    node: u32,
    path: u32,
    start: u32,
    title: []const u8,

    pub fn plain(spot: struct { name: ?u32, node: u32, path: u32 }) Import {
        assert(spot.node > 0);
        assert(spot.path > 0);

        return .{
            .assigned_count = 0,
            .assigned_first = 0,
            .comment = "",
            .end = 0,
            .group = null,
            .is_moved = false,
            .key = "",
            .name = spot.name,
            .node = spot.node,
            .path = spot.path,
            .start = 0,
            .title = "",
        };
    }

    fn less_than(context: void, before: Import, after: Import) bool {
        assert(before.node > 0);
        assert(after.node > 0);

        _ = context;

        const pairs = [_][2][]const u8{
            .{ before.key, after.key },
            .{ before.title, after.title },
            .{ before.comment, after.comment },
        };

        for (pairs) |pair| {
            switch (std.mem.order(u8, pair[0], pair[1])) {
                .eq => {},
                .gt => return false,
                .lt => return true,
            }
        }

        return false;
    }

    fn is_repeated(pair: *const [2]Import) bool {
        assert(pair[0].node > 0);
        assert(pair[1].node > 0);

        if (!std.mem.eql(u8, pair[0].key, pair[1].key)) return false;
        if (!std.mem.eql(u8, pair[0].title, pair[1].title)) return false;
        return pair[0].group == null;
    }
};

const Assigned = struct {
    group: u32,
    is_left: bool,
};

const GroupRange = struct {
    end: u32,
    first: u32,
};

const MoveRange = struct {
    count: u32,
    first: u32,
};

const Offsets = struct {
    end: u32,
    start: u32,
};

pub const PathError = error{ Overflow, PathInvalid };

const Query = struct {
    comments: *const Comments,
    offset: u32,
};

const SortRun = struct {
    close: u32,
    end: u32,
    kept: u32,
    start: u32,
};

const illegal_characters = "!\"#$%&'()*,:;<=>?[\\]^{|}`";
const scalar_max: u21 = 0x10ffff;
const scalar_replacement: u21 = 0xfffd;
const unicode_version: PythonVersion = .py312;

fn group_less_than(comments: *const Comments, before: u32, after: u32) bool {
    assert(before < comments.groups.count());
    assert(after < comments.groups.count());

    return comments.group(before)[0].slash < comments.group(after)[0].slash;
}

fn group_precedes(query: Query, group: u32) bool {
    assert(group < query.comments.groups.count());

    return query.comments.group(group)[0].slash < query.offset;
}

fn precedes(node: u32, block: Block) bool {
    assert(node > 0);
    assert(block.node > 0);

    return block.node < node;
}

pub fn sanitized(text: []const u8, out: *Buffer) PathError![]const u8 {
    assert(text.len < std.math.maxInt(u32));

    const start = out.count();

    try out.push("\"");

    const key = try unquoted(text, out);
    if (key.len == 0) return error.PathInvalid;

    var offset: u32 = 0;

    for (0..key.len) |_| {
        if (offset == key.len) break;

        const scalar = unicode.decode(key, offset) orelse return error.PathInvalid;
        if (!is_path_scalar(scalar.value)) return error.PathInvalid;

        offset += scalar.width;
    }

    const is_copied = out.count() > start + 1;

    if (!is_copied) try out.push(key);

    try out.push("\"");

    return out.const_slice()[start..];
}

fn is_path_scalar(scalar: u21) bool {
    assert(scalar <= scalar_max);

    if (scalar == scalar_replacement) return false;
    if (scalar >= 0x80) return is_printable(scalar, unicode_version);

    const byte: u8 = @intCast(scalar);
    if (!std.ascii.isGraphical(byte)) return false;
    return std.mem.findScalar(u8, illegal_characters, byte) == null;
}

fn unquoted(text: []const u8, out: *Buffer) PathError![]const u8 {
    assert(text.len >= 2);
    assert(text[0] == text[text.len - 1]);

    const inner = text[1 .. text.len - 1];
    if (text[0] != '"') return inner;
    if (std.mem.findScalar(u8, inner, '\\') == null) return inner;

    const start = out.count();
    var rest = inner;

    for (0..inner.len) |_| {
        if (rest.len == 0) break;

        if (rest[0] != '\\') {
            try out.push_byte(rest[0]);
            rest = rest[1..];

            continue;
        }

        rest = try unescaped(rest, out);
    }

    return out.const_slice()[start..];
}

fn unescaped(text: []const u8, out: *Buffer) PathError![]const u8 {
    assert(text.len > 0);
    assert(text[0] == '\\');

    if (text.len < 2) return error.PathInvalid;

    const byte: u8 = switch (text[1]) {
        '"' => '"',
        '\\' => '\\',
        'a' => 0x07,
        'b' => 0x08,
        'f' => 0x0c,
        'n' => '\n',
        'r' => '\r',
        't' => '\t',
        'v' => 0x0b,
        '0'...'7' => return unescaped_number(text[1..], .{ .base = 8, .digits = 3 }, out),
        'U' => return unescaped_number(text[2..], .{ .base = 16, .digits = 8 }, out),
        'u' => return unescaped_number(text[2..], .{ .base = 16, .digits = 4 }, out),
        'x' => return unescaped_number(text[2..], .{ .base = 16, .digits = 2 }, out),
        else => return error.PathInvalid,
    };

    try out.push_byte(byte);

    return text[2..];
}

fn unescaped_number(
    text: []const u8,
    form: struct { base: u8, digits: u8 },
    out: *Buffer,
) PathError![]const u8 {
    assert(form.base == 8 or form.base == 16);
    assert(form.digits > 1);

    if (text.len < form.digits) return error.PathInvalid;

    const value = std.fmt.parseInt(u32, text[0..form.digits], form.base) catch |err| switch (err) {
        error.InvalidCharacter, error.Overflow => return error.PathInvalid,
    };

    const rest = text[form.digits..];

    if (form.digits < 4) {
        if (value > std.math.maxInt(u8)) return error.PathInvalid;

        try out.push_byte(@intCast(value));

        return rest;
    }

    if (value > scalar_max) return error.PathInvalid;

    var bytes: [4]u8 = undefined;

    const width = std.unicode.utf8Encode(@intCast(value), &bytes) catch |err| switch (err) {
        error.CodepointTooLarge, error.Utf8CannotEncodeSurrogateHalf => return error.PathInvalid,
    };

    try out.push(bytes[0..width]);

    return rest;
}

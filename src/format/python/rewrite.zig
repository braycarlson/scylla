const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const Buffer = @import("../../stdx.zig").bounded.Buffer;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const PragmaAt = @import("../pragma.zig").PragmaAt;
const Tokens = @import("../../syntax.zig").Tokens;
const gap = @import("../python.zig").gap;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const lex_into = @import("../../syntax.zig").raw.lex_into;
const spacer = @import("../python.zig").spacer;

pub const Edit = struct {
    at: u32,
    comment: u32,
    order: u32,
    own_line: bool,
    rank: Rank,

    fn before(_: void, left: Edit, right: Edit) bool {
        if (left.own_line) assert(left.rank != .close);
        if (left.own_line) assert(left.rank != .open);
        if (right.own_line) assert(right.rank != .close);
        if (right.own_line) assert(right.rank != .open);

        if (left.at != right.at) return left.at < right.at;
        if (left.rank != right.rank) return @backingInt(left.rank) < @backingInt(right.rank);
        return left.order < right.order;
    }
};

pub const Rank = enum(u8) {
    float,
    trail,
    close,
    split,
    lead,
    open,
    head,
    nest,
    bind,
    drop,
    join,
};

const State = enum {
    commented,
    fresh,
    joined,
    opened,
};

pub const Rewrite = struct {
    bound: ArrayType(u32),
    cursor: u32,
    edits: ArrayType(Edit),
    kinds: ArrayType(Kind),
    levels: ArrayType(u32),
    openers: ArrayType(u32),
    pragma: u32,
    pragmas: ArrayType(PragmaAt),
    state: State,
    text: Buffer,
    tokens: Tokens,

    pub const Capacity = struct {
        arena_bytes_max: u32,
        element_count_max: u32,
    };

    pub fn init(
        gpa: std.mem.Allocator,
        capacity: Capacity,
    ) std.mem.Allocator.Error!Rewrite {
        assert(capacity.element_count_max > 0);
        assert(capacity.arena_bytes_max > 0);

        const count = capacity.element_count_max;
        const edit_count_max = std.math.divCeil(u32, count, 2) catch unreachable;
        var bound: ArrayType(u32) = try .init(gpa, edit_count_max);
        errdefer bound.deinit(gpa);

        var edits: ArrayType(Edit) = try .init(gpa, edit_count_max);
        errdefer edits.deinit(gpa);

        var kinds: ArrayType(Kind) = try .init(gpa, count);
        errdefer kinds.deinit(gpa);

        var levels: ArrayType(u32) = try .init(gpa, count);
        errdefer levels.deinit(gpa);

        var openers: ArrayType(u32) = try .init(gpa, count);
        errdefer openers.deinit(gpa);

        var pragmas: ArrayType(PragmaAt) = try .init(gpa, edit_count_max);
        errdefer pragmas.deinit(gpa);

        var text: Buffer = try .init(gpa, capacity.arena_bytes_max);
        errdefer text.deinit(gpa);

        const tokens: Tokens = try .init(gpa, count);

        return .{
            .bound = bound,
            .cursor = 0,
            .edits = edits,
            .kinds = kinds,
            .levels = levels,
            .openers = openers,
            .pragma = 0,
            .pragmas = pragmas,
            .state = .fresh,
            .text = text,
            .tokens = tokens,
        };
    }

    pub fn deinit(rewrite: *Rewrite, gpa: std.mem.Allocator) void {
        assert(rewrite.edits.count() <= rewrite.edits.capacity());
        assert(rewrite.text.count() <= rewrite.text.capacity());

        rewrite.tokens.deinit(gpa);
        rewrite.text.deinit(gpa);
        rewrite.pragmas.deinit(gpa);
        rewrite.openers.deinit(gpa);
        rewrite.levels.deinit(gpa);
        rewrite.kinds.deinit(gpa);
        rewrite.edits.deinit(gpa);
        rewrite.bound.deinit(gpa);
        rewrite.* = undefined;
    }

    pub fn clear(rewrite: *Rewrite) void {
        rewrite.bound.clear();
        rewrite.cursor = 0;
        rewrite.edits.clear();
        rewrite.kinds.clear();
        rewrite.levels.clear();
        rewrite.openers.clear();
        rewrite.pragma = 0;
        rewrite.pragmas.clear();
        rewrite.state = .fresh;
        rewrite.text.clear();
        rewrite.tokens.clear();

        assert(rewrite.edits.empty());
        assert(rewrite.text.empty());
    }

    pub fn push(rewrite: *Rewrite, edit: Edit) error{Overflow}!void {
        assert(rewrite.text.empty());
        if (edit.own_line) assert(edit.rank != .close);
        if (edit.own_line) assert(edit.rank != .open);

        if (rewrite.edits.full()) return error.Overflow;

        rewrite.edits.push(edit);
    }

    pub fn apply(rewrite: *Rewrite, emitter: *const Emitter) error{Overflow}!void {
        assert(!rewrite.edits.empty());
        assert(rewrite.text.empty());

        std.mem.sort(Edit, rewrite.edits.slice(), {}, Edit.before);

        const edits = rewrite.edits.const_slice();
        var first: u32 = 0;

        for (edits, 1..) |edit, next| {
            if (next < edits.len) {
                if (edits[next].at == edit.at) continue;
            }

            const dropped = try rewrite.slot(emitter, edits[first..next]);
            const followed = next < edits.len and edits[next].at == edit.at + 1;
            const separated = dropped and !followed;

            first = @intCast(next);

            if (separated) try rewrite.separate(emitter, edit.at + 1);
        }

        assert(first == edits.len);

        try rewrite.copy(emitter, @intCast(emitter.source.len));

        lex_into(
            Kind,
            .of(.python),
            rewrite.text.const_slice(),
            &rewrite.tokens,
            &rewrite.kinds,
        ) catch |err| switch (err) {
            error.Truncated => return error.Overflow,
        };
    }

    fn slot(rewrite: *Rewrite, emitter: *const Emitter, edits: []const Edit) error{Overflow}!bool {
        assert(edits.len > 0);

        const at = edits[0].at;

        assert(at < emitter.tokens.len);

        try rewrite.approach(emitter, at);

        var bound = false;

        for (edits) |edit| {
            assert(edit.at == at);

            switch (edit.rank) {
                .bind => bound = true,
                .close => try rewrite.closes(),
                .float, .head, .lead, .trail => try rewrite.comment(emitter, edit),
                .nest, .open => try rewrite.opens(),
                .drop => {
                    rewrite.cursor = emitter.tokens[at].end();

                    return true;
                },
                .join => {},
                .split => try rewrite.splits(emitter, edit),
            }
        }

        try rewrite.separate(emitter, at);

        if (bound) rewrite.binds();

        return false;
    }

    fn approach(rewrite: *Rewrite, emitter: *const Emitter, at: u32) error{Overflow}!void {
        assert(at < emitter.tokens.len);

        if (at == 0) {
            try rewrite.copy(emitter, emitter.tokens[0].offset);

            rewrite.state = .fresh;

            return;
        }

        const previous = emitter.raw[at - 1];
        const heading = is_layout(previous);
        const end = if (heading) emitter.tokens[at].offset else emitter.tokens[at - 1].end();
        if (end <= rewrite.cursor) return;

        try rewrite.copy(emitter, end);

        rewrite.state = .joined;

        if (heading) rewrite.state = .fresh;
        if (is_open(previous)) rewrite.state = .opened;
        if (previous == .comment) rewrite.state = .commented;
    }

    fn separate(rewrite: *Rewrite, emitter: *const Emitter, at: u32) error{Overflow}!void {
        assert(at < emitter.tokens.len);
        assert(emitter.tokens[at].offset >= rewrite.cursor);

        const kind = emitter.raw[at];
        const own_line = kind == .comment and emitter.heads_line(at);
        const breaks = own_line or (rewrite.state == .commented and kind != .comment);

        rewrite.cursor = emitter.tokens[at].offset;

        if (is_layout(kind)) return;

        if (breaks) {
            if (rewrite.state != .fresh) try rewrite.text.push_byte('\n');
        } else {
            switch (rewrite.state) {
                .commented => try rewrite.text.push(gap),
                .fresh, .opened => {},
                .joined => try rewrite.text.push(spacer),
            }
        }

        rewrite.state = .joined;
    }

    fn closes(rewrite: *Rewrite) error{Overflow}!void {
        assert(rewrite.state != .fresh);

        if (rewrite.state == .commented) try rewrite.text.push_byte('\n');

        try rewrite.text.push_byte(')');

        rewrite.state = .joined;

        assert(!rewrite.text.empty());
    }

    fn opens(rewrite: *Rewrite) error{Overflow}!void {
        assert(rewrite.cursor <= std.math.maxInt(u32));

        switch (rewrite.state) {
            .commented => try rewrite.text.push_byte('\n'),
            .fresh, .opened => {},
            .joined => try rewrite.text.push(spacer),
        }

        rewrite.binds();

        try rewrite.text.push_byte('(');

        rewrite.state = .opened;

        assert(!rewrite.text.empty());
    }

    fn splits(rewrite: *Rewrite, emitter: *const Emitter, edit: Edit) error{Overflow}!void {
        assert(edit.rank == .split);
        assert(edit.comment < emitter.tokens.len);

        const source = emitter.source;
        const end = emitter.tokens[edit.comment].offset;

        assert(end < source.len);

        var start = end;

        for (0..end) |_| {
            const spaced = source[start - 1] == ' ' or source[start - 1] == '\t';
            if (!spaced) break;

            start -= 1;
        }

        try rewrite.text.push_byte('\n');
        try rewrite.text.push(source[start..end]);

        if (edit.order > 0) try rewrite.text.push(indentation);

        rewrite.state = .fresh;
    }

    fn binds(rewrite: *Rewrite) void {
        const bound = rewrite.bound.const_slice();

        if (bound.len > 0) assert(bound[bound.len - 1] < rewrite.text.count());
        assert(bound.len < rewrite.bound.capacity());

        rewrite.bound.push(rewrite.text.count());
    }

    fn comment(rewrite: *Rewrite, emitter: *const Emitter, edit: Edit) error{Overflow}!void {
        assert(emitter.raw[edit.comment] == .comment);
        assert(edit.comment < emitter.tokens.len);

        if (edit.own_line) {
            if (rewrite.state != .fresh) try rewrite.text.push_byte('\n');
        } else {
            assert(rewrite.state != .fresh);

            try rewrite.text.push(gap);
        }

        const token = emitter.tokens[edit.comment];

        if (edit.rank == .float) rewrite.binds();

        if (emitter.pragma_at(edit.comment)) |kind| {
            try rewrite.marks(.{
                .kind = kind,
                .line = 0,
                .span = .{ .offset = rewrite.text.count(), .length = token.length },
            });
        }

        try rewrite.text.push(token.text(emitter.source));

        if (edit.rank == .float) rewrite.binds();

        rewrite.state = .commented;
    }

    fn copy(rewrite: *Rewrite, emitter: *const Emitter, end: u32) error{Overflow}!void {
        assert(end >= rewrite.cursor);
        assert(end <= emitter.source.len);

        const start = rewrite.text.count();

        for (emitter.marks.pragmas[rewrite.pragma..]) |held| {
            if (held.span.offset >= end) break;

            rewrite.pragma += 1;

            if (held.span.offset < rewrite.cursor) continue;

            const offset = start + (held.span.offset - rewrite.cursor);

            try rewrite.marks(.{
                .kind = held.kind,
                .line = held.line,
                .span = .{ .offset = offset, .length = held.span.length },
            });
        }

        try rewrite.text.push(emitter.source[rewrite.cursor..end]);

        rewrite.cursor = end;

        assert(rewrite.text.count() >= start);
    }

    fn marks(rewrite: *Rewrite, held: PragmaAt) error{Overflow}!void {
        const marked = rewrite.pragmas.const_slice();

        if (marked.len > 0) assert(marked[marked.len - 1].span.offset < held.span.offset);
        assert(held.span.length > 0);

        if (rewrite.pragmas.full()) return error.Overflow;

        rewrite.pragmas.push(held);
    }
};

const indentation = "    ";

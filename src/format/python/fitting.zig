const std = @import("std");
const assert = std.debug.assert;
const Comment = @import("comment.zig").Comment;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Run = @import("../python.zig").Run;
const between = @import("blank.zig").between;
const columns = @import("width.zig").columns;
const concat = @import("concat.zig");
const elided = @import("elided.zig");
const ends_operand = @import("../python.zig").ends_operand;
const is_close = @import("../python.zig").is_close;
const is_open = @import("../python.zig").is_open;
const is_string_start = @import("../python.zig").is_string_start;

pub const Extent = struct {
    column: u32,
    end: u32,
    pair: ?Pair,
    skip: ?u32 = null,
    start: u32,
};

pub const Fit = struct {
    broken: ?u32,
    fits: bool,
    opens: bool,
};

const Piece = struct {
    last: u32,
    lined: ?u32,
    width: u32,
};

pub const Pair = struct {
    close_at: u32,
    inner_end: u32,
    inner_start: u32,
    open_at: u32,

    fn holds(pair: Pair, position: u32) bool {
        assert(pair.open_at < pair.inner_start);
        assert(pair.inner_end <= pair.close_at);

        const opening = position >= pair.open_at and position < pair.inner_start;
        if (opening) return true;
        return position >= pair.inner_end and position <= pair.close_at;
    }
};

const Walk = struct {
    broken: ?u32,
    depth: u32,
    limit: u32,
    noted: u32,
    opened: u32,
    opens: bool,
    width: u32,

    fn fit(walk: *const Walk, first: u32) Fit {
        assert(first >= walk.opened);
        assert(walk.limit > 0);
        if (walk.opens) assert(walk.broken != null);

        return .{ .broken = walk.broken, .fits = first <= walk.limit, .opens = walk.opens };
    }

    fn open(walk: *Walk, emitter: *const Emitter, position: u32, prior: ?Kind) bool {
        assert(position + 1 < emitter.raw.len);
        assert(is_open(emitter.raw[position]));

        const call = if (prior) |held| ends_operand(held) else false;
        const forced = emitter.magic_trailing_comma and emitter.magic_of(position, call);

        if (walk.depth == 0) {
            const hollow = is_close(emitter.raw[position + 1]);

            walk.opened = walk.width + walk.noted;

            if (!hollow) {
                if (walk.opened <= emitter.line_width) {
                    walk.broken = position;
                    walk.opens = true;
                }

                walk.broken = walk.broken orelse position;
            }
        }

        walk.depth += 1;

        return forced;
    }
};

pub fn fitted(emitter: *const Emitter, extent: *const Extent) Fit {
    const raw = emitter.raw;

    assert(extent.start < extent.end);
    assert(extent.end <= raw.len);

    var walk: Walk = .{
        .broken = null,
        .depth = 0,
        .limit = emitter.line_width,
        .noted = 0,
        .opened = 0,
        .opens = false,
        .width = extent.column,
    };

    var held: ?Kind = null;
    var scan = extent.start;

    for (extent.start..extent.end) |_| {
        if (scan >= extent.end) break;

        const position = scan;
        const kind = raw[position];

        scan += 1;

        if (kind == .comment) {
            if (extent.skip == position) continue;
            if (walk.depth > 0) return walk.fit(walk.opened);

            walk.noted += Comment.at(emitter, position).columns();

            continue;
        }

        const dropped = if (extent.pair) |pair| pair.holds(position) else false;
        if (dropped) continue;

        const blank = if (held) |prior| between(emitter, prior, position) else false;
        const found = piece_at(emitter, .{ .first = position, .last = extent.end - 1 });

        walk.width += @intFromBool(blank);

        if (found.lined) |lined| {
            const first = if (walk.depth > 0) walk.opened else walk.width + lined + walk.noted;
            return walk.fit(first);
        }

        walk.width += found.width;

        if (is_close(kind)) walk.depth -= 1;

        if (is_open(kind)) {
            if (walk.open(emitter, position, held)) return walk.fit(walk.opened);
        }

        held = raw[found.last];
        scan = found.last + 1;
    }

    return walk.fit(walk.width + walk.noted);
}

fn piece_at(emitter: *const Emitter, run: Run) Piece {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    const kind = emitter.raw[run.first];

    if (is_string_start(kind)) {
        if (concat.joined_end(emitter, run)) |end| {
            const width = elided.joined_columns(emitter, .{ .first = run.first, .last = end });
            return .{ .last = end, .lined = null, .width = width };
        }
    }

    const last = if (kind == .f_string_start) emitter.format_end(run.first) else run.first;
    const offset = emitter.tokens[run.first].offset;
    const end = emitter.tokens[last].end();
    const width = columns(emitter, .{ .from = offset, .to = end });
    const at = std.mem.findScalar(u8, emitter.source[offset..end], '\n') orelse {
        return .{ .last = last, .lined = null, .width = width };
    };

    const line_end = offset + @as(u32, @intCast(at));
    const lined = columns(emitter, .{ .from = offset, .to = line_end });

    return .{ .last = last, .lined = lined, .width = width };
}

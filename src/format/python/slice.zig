const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const chains = @import("chains.zig");
const concat = @import("concat.zig");
const ends_line = @import("../python.zig").ends_line;
const ends_operand = @import("../python.zig").ends_operand;
const is_augmented = @import("../python.zig").is_augmented;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const is_unary = @import("../python.zig").is_unary;
const kind_parted = @import("../python.zig").kind_parted;
const onset = @import("onset.zig");
const priority_comma = @import("../python.zig").priority_comma;
const priority_comprehension = @import("../python.zig").priority_comprehension;
const operates = @import("kinds.zig").operates;
const priority_dot = @import("../python.zig").priority_dot;
const suffix = @import("suffix.zig");

pub const At = struct {
    depth: u32,
    position: u32,
};

pub const ColonState = struct {
    at: u32,
    lambdas: u32,
    open: u32,
    start: u32,
};

pub const SuffixSpan = struct {
    bound: u32,
    open_at: u32,
    opener_at: u32,
};

const Bound = struct {
    first: u32,
    end: u32,
};

const Boundary = struct {
    last: u32,
    next: u32,
};

const Commented = struct {
    comment: u32,
    floor: u32,
};

const Section = struct {
    body: ?u32,
    colons: u32,
    listed: bool,
};

const Floating = enum(u8) { bracket, line, none };
const Pending = enum(u8) { ahead, clear, held };
const Sought = enum(u8) { bounded, commented };

const Step = struct {
    depth: u32,
    last: u32,
    next: u32,
};

const Trail = struct {
    comment: u32,
    depth: u32,
    last: u32,
};

const Advance = union(enum) {
    deeper,
    exited,
    hit: ColonState,
};

pub fn bounds(emitter: *const Emitter, close_at: u32) bool {
    assert(close_at < emitter.raw.len);
    assert(is_close(emitter.raw[close_at]));

    if (emitter.depth < 2) return false;
    return reaches(emitter, .{ .depth = emitter.depth - 1, .position = close_at });
}

pub fn bounds_ahead(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    const stop = chains.stop_ahead(emitter, comment);
    if (stop == emitter.raw.len) return false;
    if (ends_chain(emitter, stop)) return true;

    var scan = comment + 1;

    while (scan < stop) : (scan += 1) {
        if (emitter.raw[scan] != .bracket_open) continue;

        const closed = closing(emitter, scan) orelse return false;
        const inner: Brackets = .{ .close_at = closed, .open_at = scan };
        if (bracket_bounded(emitter, inner, scan)) return true;
    }

    return false;
}

fn ends_chain(emitter: *const Emitter, stop: u32) bool {
    assert(stop > 0);
    assert(stop < emitter.raw.len);

    var colons: u32 = 0;
    var counted = true;
    var depth: u32 = 0;
    var scan = stop;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (is_close(kind)) {
            depth += 1;

            continue;
        }

        if (is_open(kind)) {
            if (depth == 0) break;

            depth -= 1;

            continue;
        }

        if (depth > 0) continue;
        if (kind == .comma) counted = false;
        if (kind == .lambda_keyword) return false;
        if (counted) colons += @intFromBool(kind == .colon);
    }

    if (emitter.raw[scan] != .bracket_open) return false;

    const before = emitter.part_before(scan) orelse return false;
    if (!ends_operand(emitter.raw[before])) return false;
    return if (emitter.raw[stop] == .colon) colons < 2 else colons == 1;
}

pub fn closes(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    if (!indexed_at(emitter, emitter.depth)) return false;

    const last = emitter.part_before(comment) orelse return false;
    return trails(emitter, .{ .comment = comment, .depth = emitter.depth, .last = last });
}

pub fn code_after(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.raw.len);
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (skipped) continue;

        assert(scan > position);

        return scan;
    }

    return null;
}

pub fn dangles(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    if (!leads(emitter, comment)) return false;

    const colon_at = emitter.part_before(comment).?;
    const target: At = .{ .depth = emitter.depth, .position = colon_at };
    const section = section_of(emitter, target) orelse return false;
    if (section.colons != 1) return false;

    const next = code_after(emitter, comment) orelse return false;
    return is_close(emitter.raw[next]);
}

pub fn ends_bound(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.depth <= bracket_depth_max);

    if (!emitter.suffixes.queued) return false;
    if (!indexed_at(emitter, emitter.depth)) return false;

    const last = emitter.part_before(position) orelse return false;
    const kind = emitter.raw[last];
    const vacant = kind == .colon or kind == .comma or is_open(kind);
    if (vacant) return false;

    const target: At = .{ .depth = emitter.depth, .position = last };
    const section = section_of(emitter, target) orelse return false;
    if (emitter.raw[position] == .colon) return section.colons < 2;
    return section.colons == 1;
}

pub fn expands(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end <= emitter.raw.len);

    if (range.start == 0) return false;
    if (range.end == emitter.raw.len) return false;
    if (emitter.raw[range.start - 1] != .colon) return false;
    if (!indexed_at(emitter, emitter.depth)) return false;

    const last = emitter.part_before(range.end) orelse return false;
    if (last < range.start) return false;
    if (std.mem.findScalar(Kind, emitter.raw[range.start..last], .comment) != null) return false;
    if (!parenthesized(emitter, .{ .first = range.start, .last = last })) return false;
    return boundary(emitter, .{ .last = last, .next = range.end });
}

pub fn lambda_bounds(emitter: *const Emitter, body: Run) bool {
    assert(body.first < body.last);
    assert(emitter.raw[body.first] == .colon);

    if (emitter.depth == 0) return false;

    const frame = emitter.frames[emitter.depth - 1];
    const indexing = frame.kind == .bracket_open and frame.call;
    if (!indexing) return false;

    const next = code_after(emitter, body.last) orelse return false;
    if (emitter.raw[next] == .colon) return true;

    var depth: u32 = 0;
    var scan = body.first;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (is_close(kind)) depth += 1;
        if (is_open(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind == .lambda_keyword) break;
    }

    const prior = suffix.significant_before(emitter, scan) orelse return false;
    return emitter.raw[prior] == .colon;
}

pub fn holds(emitter: *const Emitter, close_at: u32) bool {
    assert(close_at < emitter.raw.len);
    assert(emitter.raw[close_at] == .paren_close);

    if (!indexed_at(emitter, emitter.depth)) return false;

    const next = token_after(emitter, close_at) orelse return false;
    return boundary(emitter, .{ .last = close_at, .next = next });
}

pub fn indexed_at(emitter: *const Emitter, depth: u32) bool {
    assert(depth <= bracket_depth_max);
    assert(emitter.depth <= bracket_depth_max);

    if (depth == 0) return false;
    if (depth > emitter.depth) return false;
    if (emitter.marks.lambdas.at(depth)) return false;

    const held = emitter.frames[depth - 1];
    if (held.hugged) return false;
    return held.kind == .bracket_open and held.call;
}

pub fn leads(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    if (emitter.previous != .colon) return false;
    if (!indexed_at(emitter, emitter.depth)) return false;

    const colon_at = emitter.part_before(comment) orelse return false;
    if (emitter.marks.sliced != colon_at) return false;
    if (sliced_at(emitter, emitter.depth)) return true;

    const next = code_after(emitter, comment) orelse return false;
    return !is_close(emitter.raw[next]);
}

pub fn opens(emitter: *const Emitter, open_at: u32) ?bool {
    assert(open_at < emitter.raw.len);
    assert(is_open(emitter.raw[open_at]));

    if (emitter.raw[open_at] != .paren_open) return null;
    if (emitter.previous != .colon) return null;
    if (open_at == 0) return null;
    if (emitter.raw[open_at - 1] != .colon) return null;
    if (emitter.marks.sliced != open_at - 1) return null;
    if (!indexed_at(emitter, emitter.depth)) return null;

    const comment = token_after(emitter, open_at) orelse return null;
    if (emitter.raw[comment] != .comment) return null;

    const close_at = closing(emitter, open_at) orelse return null;
    const after = code_after(emitter, close_at) orelse return null;
    const kind = emitter.raw[after];
    const ends = kind == .colon or kind == .comma or kind == .bracket_close;
    if (!ends) return null;
    return emitter.heads_line(comment);
}

pub fn reaches(emitter: *const Emitter, target: At) bool {
    assert(target.position < emitter.raw.len);
    assert(target.depth <= bracket_depth_max);

    return reaching(emitter, target, .clear);
}

fn reaching(emitter: *const Emitter, target: At, pending: Pending) bool {
    assert(target.position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!indexed_at(emitter, target.depth)) return false;

    const count: u32 = @intCast(emitter.raw.len);
    var held = pending != .clear;
    var last = target.position;
    var scan = target.position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or emitter.tokens[scan].length == 0;

        if (skipped) continue;

        if (kind == .comment) {
            if (suffix.trailer(emitter, scan)) {
                held = true;

                continue;
            }

            const trail: Trail = .{ .comment = scan, .depth = target.depth, .last = last };
            if (!trails(emitter, trail)) return false;
            return !wrapped(emitter, .{ .depth = target.depth, .position = last });
        }

        const ending = is_close(kind) or kind == .comma or kind == .colon;
        const settled = held and ending;

        if (settled) {
            const step: Step = .{ .depth = target.depth, .last = last, .next = scan };

            return settles(emitter, step, pending == .ahead);
        }

        if (is_close(kind)) return false;
        if (kind == .comma) return false;

        if (kind == .lambda_keyword) {
            const emptied_at = emptied(emitter, scan) orelse return false;

            last = emptied_at;
            scan = emptied_at;

            continue;
        }

        if (is_open(kind)) {
            const inner = token_after(emitter, scan) orelse return false;
            if (!is_close(emitter.raw[inner])) return false;

            last = inner;
            scan = inner;

            continue;
        }

        const step: Step = .{ .depth = target.depth, .last = last, .next = scan };
        const stepped_at = stepped(emitter, step) orelse return false;

        last = stepped_at;
        scan = stepped_at;
    }

    return false;
}

pub fn parts_colons(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.raw[position] != .colon) return false;
    if (emitter.previous != .colon) return false;

    const held = emitter.frame();
    const sliced = held.call and held.complex and held.kind == .bracket_open;
    if (!sliced) return false;

    const next = code_after(emitter, position) orelse return false;
    const following = emitter.raw[next];

    return is_close(following) or following == .comma;
}

pub fn sliced_at(emitter: *const Emitter, depth: u32) bool {
    assert(depth <= bracket_depth_max);
    assert(emitter.depth <= bracket_depth_max);

    if (!indexed_at(emitter, depth)) return false;

    const held = emitter.frames[depth - 1];
    return held.priority != priority_comma and held.priority != priority_comprehension;
}

pub fn spaces(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    if (!leads(emitter, comment)) return false;
    if (!emitter.frames[emitter.depth - 1].complex) return false;

    const next = code_after(emitter, comment) orelse return false;
    const kind = emitter.raw[next];
    return kind != .colon and !is_close(kind);
}

pub fn resumes(emitter: *const Emitter, comment: u32) bool {
    assert(comment < emitter.raw.len);
    assert(emitter.raw[comment] == .comment);

    if (!indexed_at(emitter, emitter.depth)) return false;

    const last = emitter.part_before(comment) orelse return false;
    if (emitter.raw[last] == .comma) return false;

    const next = code_after(emitter, comment) orelse return false;
    return emitter.raw[next] == .colon;
}

pub fn suffixed(emitter: *const Emitter, target: At) bool {
    assert(target.position < emitter.raw.len);
    assert(target.depth <= bracket_depth_max);

    return reaching(emitter, target, .held);
}

pub fn receives(emitter: *const Emitter, target: At) bool {
    assert(target.position < emitter.raw.len);
    assert(target.depth <= bracket_depth_max);

    return reaching(emitter, target, .ahead);
}

fn boundary(emitter: *const Emitter, pair: Boundary) bool {
    assert(pair.last < pair.next);
    assert(pair.next < emitter.raw.len);

    if (emitter.raw[pair.next] == .comment) {
        return trails(emitter, .{
            .comment = pair.next,
            .depth = emitter.depth,
            .last = pair.last,
        });
    }

    if (emitter.raw[pair.next] != .colon) return false;
    return reaches(emitter, .{ .depth = emitter.depth, .position = pair.next });
}

fn called(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    if (!is_close(emitter.raw[run.last])) return false;

    var depth: u32 = 0;
    var filled = false;
    var previous: ?Kind = null;
    var scan = run.first;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;

        if (skipped) continue;

        if (depth > 0) {
            if (is_open(kind)) depth += 1;
            if (is_close(kind)) depth -= 1;
            if (depth == 0) previous = kind;

            continue;
        }

        const trailing = previous == null or previous == .dot;

        if (is_open(kind)) {
            const inner = token_after(emitter, scan) orelse return false;

            if (!trailing) {
                if (!ends_operand(previous.?)) return false;
            }

            filled = filled or !is_close(emitter.raw[inner]);
            depth = 1;

            continue;
        }

        if (kind == .dot) {
            if (trailing) return false;

            previous = kind;

            continue;
        }

        if (!trailing) return false;

        if (kind == .f_string_start) {
            scan = string_end(emitter, scan) orelse return false;
            previous = .f_string_end;

            continue;
        }

        if (!ends_operand(kind)) return false;

        previous = kind;
    }

    return filled;
}

fn chained_after(emitter: *const Emitter, dot_at: u32) bool {
    assert(dot_at < emitter.raw.len);
    assert(emitter.raw[dot_at] == .dot);

    const count: u32 = @intCast(emitter.raw.len);
    var depth: u32 = 0;
    var last: Kind = .dot;
    var scan = dot_at + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = kind == .comment or emitter.tokens[scan].length == 0;

        if (skipped) continue;
        if (is_layout(kind)) return false;

        if (is_close(kind)) {
            if (depth == 0) return false;

            depth -= 1;
        }

        if (depth == 0) {
            const priority = kind_parted(kind, last);

            if (kind == .comma) return false;
            if (kind == .colon) return false;
            if (priority > priority_dot) return false;
            if (priority == priority_dot) return true;
        }

        depth += @intFromBool(is_open(kind));
        last = kind;
    }

    return false;
}

fn chained_before(emitter: *const Emitter, dot_at: u32) bool {
    assert(dot_at < emitter.raw.len);
    assert(emitter.raw[dot_at] == .dot);

    var inside: u32 = 0;
    var later = dot_at;
    var later_level: u32 = 0;
    var scan = dot_at;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const skipped = kind == .comment or emitter.tokens[scan].length == 0;

        if (skipped) continue;
        if (is_layout(kind)) return false;

        const settled = later_level == 0 and later != dot_at;

        if (settled) {
            const priority = kind_parted(emitter.raw[later], kind);

            if (priority > priority_dot) return false;
            if (priority == priority_dot) return true;
        }

        if (is_open(kind)) {
            if (inside == 0) return false;

            inside -= 1;
        }

        const level = inside;
        const bounded = level == 0 and (kind == .comma or kind == .colon);

        if (bounded) return false;
        if (is_close(kind)) inside += 1;

        later = scan;
        later_level = level;
    }

    return false;
}

fn emptied(emitter: *const Emitter, lambda_at: u32) ?u32 {
    assert(lambda_at < emitter.raw.len);
    assert(emitter.raw[lambda_at] == .lambda_keyword);

    const count: u32 = @intCast(emitter.raw.len);
    var depth: u32 = 0;
    var pending: u32 = 1;
    var scan = lambda_at + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;

        if (is_close(kind)) {
            if (depth == 0) return null;

            depth -= 1;
        }

        if (depth > 0) continue;
        if (kind == .lambda_keyword) pending += 1;
        if (kind == .colon) pending -= 1;
        if (pending == 0) break;
    }

    if (scan == count) return null;

    const open_at = token_after(emitter, scan) orelse return null;
    if (!is_open(emitter.raw[open_at])) return null;

    const close_at = token_after(emitter, open_at) orelse return null;
    if (!is_close(emitter.raw[close_at])) return null;

    const after = code_after(emitter, close_at) orelse return null;
    const kind = emitter.raw[after];
    const ends = kind == .colon or kind == .comma or is_close(kind);
    return if (ends) close_at else null;
}

pub fn fluent(emitter: *const Emitter, dot_at: u32) bool {
    assert(dot_at < emitter.raw.len);
    assert(emitter.raw[dot_at] == .dot);

    return chained_before(emitter, dot_at) or chained_after(emitter, dot_at);
}

pub fn leveled(emitter: *const Emitter, position: u32, priority: u8, bracket: Kind) u8 {
    assert(position < emitter.raw.len);
    assert(priority <= priority_comprehension);
    assert(bracket.is_token());

    const level = concat.leveled(emitter, position, priority);
    if (level != priority_dot) return level;
    if (bracket != .bracket_open) return level;
    if (emitter.raw[position] != .dot) return level;
    return if (fluent(emitter, position)) level else 0;
}

fn settles(emitter: *const Emitter, step: Step, pending: bool) bool {
    assert(step.last < step.next);
    assert(step.depth > 0);

    if (!flushes(emitter, step, pending)) return false;
    return !wrapped(emitter, .{ .depth = step.depth, .position = step.last });
}

fn flushes(emitter: *const Emitter, step: Step, pending: bool) bool {
    assert(step.last < step.next);
    assert(step.depth > 0);

    if (emitter.raw[step.last] == .colon) return false;
    if (emitter.raw[step.last] == .comma) return false;
    if (is_open(emitter.raw[step.last])) return false;

    const target: At = .{ .depth = step.depth, .position = step.last };
    const section = section_of(emitter, target) orelse return false;
    if (section.colons > 1) return false;

    const kind = emitter.raw[step.next];

    if (kind == .colon) return true;
    if (pending) return section.colons == 1;
    if (section.listed) return false;
    return section.colons == 1 and is_close(kind);
}

fn parameterized(emitter: *const Emitter, comma_at: u32) bool {
    assert(comma_at < emitter.raw.len);
    assert(emitter.raw[comma_at] == .comma);

    var depth: u32 = 0;
    var scan = comma_at;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (is_close(kind)) {
            depth += 1;

            continue;
        }

        if (is_open(kind)) {
            if (depth == 0) return false;

            depth -= 1;

            continue;
        }

        if (depth > 0) continue;
        if (kind == .lambda_keyword) return true;
        if (kind == .colon) return false;
    }

    return false;
}

fn parenthesized(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    if (is_open(emitter.raw[run.first])) {
        if (closing(emitter, run.first) == run.last) return false;
    }

    return !called(emitter, run);
}

fn section_of(emitter: *const Emitter, target: At) ?Section {
    assert(target.position < emitter.raw.len);
    assert(!is_open(emitter.raw[target.position]));
    assert(target.depth > 0);
    assert(target.depth <= bracket_depth_max);

    const separated = emitter.marks.separated[target.depth - 1];
    var body: ?u32 = null;
    var colons: u32 = 0;
    var inside: u32 = @intFromBool(is_close(emitter.raw[target.position]));
    var nearest = target.position;
    var scan = target.position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (is_close(kind)) {
            inside += 1;

            continue;
        }

        if (is_open(kind)) {
            if (inside == 0) {
                if (kind != .bracket_open) return null;
                return .{ .body = body, .colons = colons, .listed = false };
            }

            inside -= 1;

            continue;
        }

        if (inside > 0) continue;

        if (kind == .colon) {
            colons += 1;
            nearest = scan;
        }

        if (kind == .lambda_keyword) {
            const innermost = colons == 1 and body == null;
            if (colons == 0) return null;
            if (innermost) body = nearest;

            colons -= 1;
        }

        if (kind == .comma) {
            const listed = scan == separated or !parameterized(emitter, scan);
            if (listed) return .{ .body = body, .colons = colons, .listed = true };
        }
    }

    return null;
}

fn stepped(emitter: *const Emitter, step: Step) ?u32 {
    assert(step.last < step.next);
    assert(step.next < emitter.raw.len);
    assert(step.depth > 0);

    const kind = emitter.raw[step.next];

    if (kind == .colon) {
        if (wrapped(emitter, .{ .depth = step.depth, .position = step.last })) return null;
    }

    const priority = kind_parted(kind, emitter.raw[step.last]);
    if (priority > priority_dot) return null;

    if (priority == priority_dot) {
        if (fluent(emitter, step.next)) return null;
    }

    if (kind == .f_string_start) return string_end_flat(emitter, step.next);
    return step.next;
}

fn string_end(emitter: *const Emitter, start: u32) ?u32 {
    assert(start < emitter.raw.len);
    assert(emitter.raw[start] == .f_string_start);

    const count: u32 = @intCast(emitter.raw.len);
    var depth: u32 = 0;
    var scan = start;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .f_string_start) depth += 1;

        if (kind == .f_string_end) {
            depth -= 1;

            if (depth == 0) return scan;
        }
    }

    return null;
}

fn string_end_flat(emitter: *const Emitter, start: u32) ?u32 {
    assert(start < emitter.raw.len);
    assert(emitter.raw[start] == .f_string_start);

    const end_at = string_end(emitter, start) orelse return null;
    const offset = emitter.tokens[start].offset;
    const text = emitter.source[offset..emitter.tokens[end_at].end()];
    if (std.mem.findScalar(u8, text, '\n') != null) return null;
    return end_at;
}

fn token_after(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.raw.len);
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or emitter.tokens[scan].length == 0;
        if (skipped) continue;

        assert(scan > position);

        return scan;
    }

    return null;
}

fn trails(emitter: *const Emitter, trail: Trail) bool {
    assert(trail.last < trail.comment);
    assert(emitter.raw[trail.comment] == .comment);
    assert(trail.depth > 0);

    const next = code_after(emitter, trail.comment) orelse return false;

    return flushes(emitter, .{ .depth = trail.depth, .last = trail.last, .next = next }, false);
}

fn wrapped(emitter: *const Emitter, target: At) bool {
    assert(target.position < emitter.raw.len);
    assert(target.depth > 0);

    const section = section_of(emitter, target) orelse return false;
    const colon_at = section.body orelse return false;
    if (colon_at >= target.position) return false;
    return parenthesized(emitter, .{ .first = colon_at + 1, .last = target.position });
}

pub fn element_complex(emitter: *const Emitter, from: u32) bool {
    assert(from <= emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.raw.len);
    var depth: u32 = 0;
    var lambdas: u32 = 0;
    var sliced = false;
    var complex = false;
    var start = from;
    var scan = from;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;

        if (is_close(kind)) {
            if (depth == 0) break;

            depth -= 1;
        }

        if (depth > 0) continue;

        if (kind == .comma) {
            if (lambdas == 0) break;

            continue;
        }

        if (kind == .lambda_keyword) lambdas += 1;
        if (kind != .colon) continue;

        if (lambdas > 0) {
            lambdas -= 1;

            continue;
        }

        sliced = true;
        complex = complex or !simple(emitter, .{ .first = start, .end = scan });
        start = scan + 1;
    }

    if (!sliced) return false;
    return complex or !simple(emitter, .{ .first = start, .end = scan });
}

pub fn colon(emitter: *const Emitter, colon_at: u32) ?bool {
    assert(colon_at < emitter.raw.len);
    assert(emitter.raw[colon_at] == .colon);

    const state = scan_colon(emitter, colon_at);
    if (emitter.raw[state.open] != .bracket_open) return null;
    if (state.open == 0) return null;

    const before = significant_before(emitter, .{ .end = state.open, .start = 0 });
    if (!ends_operand(emitter.raw[before])) return null;
    if (state.lambdas > 0) return null;

    assert(state.start <= colon_at);

    return element_complex(emitter, state.start);
}

pub fn lambda_colon(emitter: *const Emitter, colon_at: u32) bool {
    assert(colon_at < emitter.raw.len);
    assert(emitter.raw[colon_at] == .colon);

    return scan_colon(emitter, colon_at).lambdas > 0;
}

fn scan_colon(emitter: *const Emitter, colon_at: u32) ColonState {
    assert(colon_at < emitter.raw.len);
    assert(emitter.raw[colon_at] == .colon);

    var keep_cached = false;

    if (emitter.marks.slice_colon) |held| {
        if (held.at == colon_at) return held;

        if (held.at < colon_at) {
            if (is_open(emitter.raw[held.open])) {
                switch (scan_advance(emitter, held, colon_at)) {
                    .hit => |found| {
                        emitter.marks.slice_colon = found;

                        return found;
                    },
                    .deeper => keep_cached = true,
                    .exited => {},
                }
            }
        }
    }

    const open = enclosing(emitter, colon_at);
    var depth: u32 = 0;
    var lambdas: u32 = 0;
    var start = open + 1;
    var scan = open + 1;

    while (scan < colon_at) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;

        if (kind == .lambda_keyword) lambdas += 1;
        if (kind == .colon) lambdas -|= 1;

        if (kind == .comma) {
            if (lambdas == 0) start = scan + 1;
        }
    }

    const state: ColonState = .{
        .at = colon_at,
        .lambdas = lambdas,
        .open = open,
        .start = start,
    };

    if (!keep_cached) {
        if (is_open(emitter.raw[open])) emitter.marks.slice_colon = state;
    }

    return state;
}

fn scan_advance(emitter: *const Emitter, held: ColonState, colon_at: u32) Advance {
    assert(held.at < colon_at);
    assert(colon_at < emitter.raw.len);

    var depth: u32 = 0;
    var lambdas = held.lambdas;
    var start = held.start;
    var scan = held.at;

    while (scan < colon_at) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) {
            depth += 1;

            continue;
        }

        if (is_close(kind)) {
            if (depth == 0) return .exited;

            depth -= 1;

            continue;
        }

        if (depth > 0) continue;
        if (kind == .lambda_keyword) lambdas += 1;
        if (kind == .colon) lambdas -|= 1;

        if (kind == .comma) {
            if (lambdas == 0) start = scan + 1;
        }
    }

    if (depth > 0) return .deeper;

    return .{ .hit = .{ .at = colon_at, .lambdas = lambdas, .open = held.open, .start = start } };
}

fn enclosing(emitter: *const Emitter, colon_at: u32) u32 {
    assert(colon_at < emitter.raw.len);
    assert(emitter.raw[colon_at] == .colon);

    var depth: u32 = 0;
    var scan = colon_at;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];

        if (is_close(kind)) depth += 1;

        if (is_open(kind)) {
            if (depth == 0) return scan;

            depth -= 1;
        }
    }

    return 0;
}

fn simple(emitter: *const Emitter, bound: Bound) bool {
    assert(bound.first <= bound.end);
    assert(bound.end <= emitter.raw.len);

    var first = significant_from(emitter, .{ .end = bound.end, .start = bound.first }) orelse {
        return true;
    };
    var last = significant_before(emitter, .{ .end = bound.end, .start = first });

    for (0..emitter.raw.len) |_| {
        const kind = emitter.raw[first];
        const unary = kind == .minus or kind == .plus or kind == .tilde;

        if (unary) {
            first = significant_from(emitter, .{ .end = last + 1, .start = first + 1 }) orelse {
                return false;
            };

            continue;
        }

        if (kind != .paren_open) break;
        if (emitter.raw[last] != .paren_close) return false;
        if (closing(emitter, first) != last) return false;

        first = significant_from(emitter, .{ .end = last, .start = first + 1 }) orelse return false;
        last = significant_before(emitter, .{ .end = last, .start = first });
    }

    return atom(emitter, .{ .first = first, .last = last });
}

fn atom(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    if (run.first == run.last) {
        return switch (emitter.raw[run.first]) {
            .ellipsis,
            .false_keyword,
            .identifier,
            .none_keyword,
            .number_binary,
            .number_complex,
            .number_float,
            .number_hexadecimal,
            .number_integer,
            .number_octal,
            .string_bytes,
            .string_plain,
            .true_keyword,
            => true,
            else => false,
        };
    }

    var scan = run.first;

    while (scan <= run.last) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment;

        if (!skipped) {
            const stringed = kind == .string_plain or kind == .string_bytes;
            if (!stringed) return false;
        }
    }

    return true;
}

fn closing(emitter: *const Emitter, open: u32) ?u32 {
    assert(open < emitter.raw.len);
    assert(is_open(emitter.raw[open]));

    const count: u32 = @intCast(emitter.raw.len);
    var depth: u32 = 0;
    var scan = open;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;

        if (is_close(kind)) {
            depth -= 1;

            if (depth == 0) return scan;
        }
    }

    return null;
}

fn significant_from(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start <= range.end + 1);
    assert(range.end <= emitter.raw.len);

    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (!skipped) return scan;
    }

    return null;
}

fn significant_before(emitter: *const Emitter, range: Range) u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    var scan = range.end;

    while (scan > range.start) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (!skipped) return scan;
    }

    return range.start;
}

pub fn trailed_chain(emitter: *const Emitter, close_at: u32) bool {
    assert(close_at < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    return trailed(emitter, close_at, .commented);
}

pub fn trails_bound(emitter: *const Emitter, close_at: u32) bool {
    assert(close_at < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!emitter.suffixes.queued) return false;
    return trailed(emitter, close_at, .bounded);
}

fn trailed(emitter: *const Emitter, close_at: u32, sought: Sought) bool {
    assert(close_at < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.depth > 0) return false;
    if (emitter.wrap != null) return false;

    const close_kind = emitter.raw[close_at];
    const bracket = close_kind == .paren_close or close_kind == .bracket_close;
    if (!bracket) return false;

    const open_at = emitter.opened_at(close_at) orelse return false;
    if (significant_from(emitter, .{ .end = close_at, .start = open_at + 1 }) == null) {
        return false;
    }

    const before = emitter.part_before(open_at) orelse return false;
    if (!ends_operand(emitter.raw[before])) return false;

    const after = chain_trails_slice(emitter, close_at, sought) orelse return false;
    const floor = emitter.line_first_at orelse return false;
    const start = primary_start(emitter, open_at) orelse return false;
    if (is_open(emitter.raw[start])) return false;

    const head = primary_head(emitter, .{ .end = start, .start = floor });
    const clause: Range = .{ .end = after, .start = head };
    return clause_matches(emitter, clause, head != start, sought);
}

fn chain_trails_slice(emitter: *const Emitter, close_at: u32, sought: Sought) ?u32 {
    assert(close_at < emitter.raw.len);
    assert(is_close(emitter.raw[close_at]));

    const count: u32 = @intCast(emitter.raw.len);
    var found = false;
    var scan = close_at + 1;

    while (scan < count) {
        const kind = emitter.raw[scan];

        if (kind == .dot) {
            if (scan + 1 >= count) return null;
            if (emitter.raw[scan + 1] != .identifier) return null;

            scan += 2;

            continue;
        }

        const trailer = kind == .paren_open or kind == .bracket_open;

        if (trailer) {
            const closed = closing(emitter, scan) orelse return null;
            const brackets: Brackets = .{ .close_at = closed, .open_at = scan };

            found = found or switch (sought) {
                .bounded => bounded_slice(emitter, brackets),
                .commented => comment_held(emitter, brackets),
            };

            scan = closed + 1;

            continue;
        }

        break;
    }

    if (!found) return null;

    assert(scan > close_at);

    return scan;
}

fn clause_matches(
    emitter: *const Emitter,
    range: Range,
    prefixed: bool,
    sought: Sought,
) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);
    assert(!prefixed or is_unary(emitter.raw[range.start]) or
        emitter.raw[range.start] == .await_keyword);

    const floor = emitter.line_first_at orelse return false;
    if (range.start <= floor) return false;

    const opener = significant_before(emitter, .{ .end = range.start, .start = floor });
    if (opener == range.start) return false;

    const count: u32 = @intCast(emitter.raw.len);
    const after_kind: ?Kind = if (range.end < count) emitter.raw[range.end] else null;
    const ended = after_kind == null or ends_line(after_kind.?) or after_kind.? == .comment;
    const colons = after_kind == .colon;
    const opener_kind = emitter.raw[opener];

    if (is_augmented(opener_kind)) return ended;

    return switch (opener_kind) {
        .equal => ended and (prefixed or !earlier_equal(emitter, .{
            .end = opener,
            .start = floor,
        })),
        .del_keyword, .return_keyword => ended,
        .arrow => colons and sought == .bounded,
        .colon => (ended or after_kind == .equal) and
            onset.annotation_colon(emitter, opener),
        .assert_keyword => ended or after_kind == .comma,
        .elif_keyword, .if_keyword, .while_keyword => colons,
        .except_keyword => colons or after_kind == .as_keyword,
        .star => emitter.raw[floor] == .except_keyword and opener == floor + 1 and
            (colons or after_kind == .as_keyword),
        .in_keyword => colons and for_header(emitter),
        .identifier => colons and opener == floor and
            std.mem.eql(u8, emitter.tokens[opener].text(emitter.source), "match"),
        .with_keyword => switch (sought) {
            .bounded => colons or after_kind == .as_keyword or after_kind == .comma,
            .commented => colons,
        },
        else => false,
    };
}

pub fn comments_held(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        if (!is_open(emitter.raw[scan])) continue;

        const closed = closing(emitter, scan) orelse return false;
        if (closed >= range.end) return false;
        if (comment_held(emitter, .{ .close_at = closed, .open_at = scan })) return true;

        scan = closed;
    }

    return false;
}

fn comment_held(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.raw.len);

    const indexing = emitter.raw[brackets.open_at] == .bracket_open;
    const within: Range = .{ .end = brackets.close_at, .start = brackets.open_at };

    if (nested_slice(emitter, brackets)) return true;
    if (floats_bound(emitter, within)) return true;
    if (suffix_bounded(emitter, .{ .end = within.end + 1, .start = within.start })) return true;
    return indexing and commented_slice(emitter, brackets);
}

fn commented_slice(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.raw.len);

    var colons: u32 = 0;
    var commented = false;
    var depth: u32 = 0;
    var has_lower = false;
    var has_upper = false;
    var lambdas: u32 = 0;
    var scan = brackets.open_at + 1;

    while (scan < brackets.close_at) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;
        if (emitter.tokens[scan].length == 0) continue;

        if (kind == .comment) {
            const rides = colons == 0 and !has_lower and depth == 0 and !emitter.heads_line(scan);
            const in_lower = colons == 0 and has_lower;
            const in_upper = colons == 1 and has_upper;
            const matched = rides or in_lower or in_upper;
            if (matched) commented = true;

            continue;
        }

        if (depth == 0) {
            if (kind == .comma) return false;

            if (kind == .lambda_keyword) {
                lambdas += 1;

                if (colons == 0) has_lower = true;
                if (colons == 1) has_upper = true;

                continue;
            }

            if (kind == .colon) {
                if (lambdas > 0) {
                    lambdas -= 1;

                    continue;
                }

                colons += 1;

                continue;
            }
        }

        if (colons == 0) has_lower = true;
        if (colons == 1) has_upper = true;
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    return colons > 0 and commented;
}

fn bounded_slice(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.raw.len);

    return bounds_within(emitter, .{ .end = brackets.close_at, .start = brackets.open_at });
}

pub fn bound_close(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        if (!is_open(emitter.raw[scan])) continue;

        const closed = closing(emitter, scan) orelse return null;
        if (closed >= range.end) return null;
        if (bounds_within(emitter, .{ .end = closed + 1, .start = scan })) return closed;

        scan = closed;
    }

    return null;
}

pub fn bounds_within(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    if (concat.bounded_within(emitter, range)) return true;

    for (range.start..range.end) |scan| {
        const open_at: u32 = @intCast(scan);
        if (emitter.raw[open_at] != .bracket_open) continue;

        const closed = closing(emitter, open_at) orelse return false;
        const inner: Brackets = .{ .close_at = closed, .open_at = open_at };
        if (bracket_bounded(emitter, inner, open_at)) return true;
    }

    return false;
}

pub fn floats_bound(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    const anchor = suffix.floated_within(emitter, range) orelse return false;
    return bounds_within(emitter, .{ .end = range.end, .start = anchor });
}

fn nested_slice(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.raw.len);

    var scan = brackets.open_at + 1;

    while (scan < brackets.close_at) : (scan += 1) {
        if (emitter.raw[scan] != .bracket_open) continue;

        const closed = closing(emitter, scan) orelse return false;

        assert(closed < brackets.close_at);

        if (commented_slice(emitter, .{ .close_at = closed, .open_at = scan })) return true;
    }

    return false;
}

fn earlier_equal(emitter: *const Emitter, range: Range) bool {
    assert(range.start <= range.end);
    assert(range.end < emitter.raw.len);

    var depth: u32 = 0;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        if (depth == 0) {
            if (kind == .equal) return true;
        }
    }

    return false;
}

fn for_header(emitter: *const Emitter) bool {
    assert(emitter.depth == 0);
    assert(emitter.raw.len == emitter.tokens.len);

    const first = emitter.line_first orelse return false;
    if (first == .for_keyword) return true;
    if (first != .async_keyword) return false;

    const at = emitter.line_first_at orelse return false;
    return emitter.next_kind(at) == .for_keyword;
}

fn primary_head(emitter: *const Emitter, range: Range) u32 {
    assert(range.start <= range.end);
    assert(range.end < emitter.raw.len);

    var head = range.end;

    for (range.start..range.end) |_| {
        if (head <= range.start) break;

        const before = significant_before(emitter, .{ .end = head, .start = range.start });
        const kind = emitter.raw[before];
        const prefix = is_unary(kind) or kind == .await_keyword;
        if (!prefix) break;

        head = before;
    }

    assert(head >= range.start);
    assert(head <= range.end);

    return head;
}

fn primary_start(emitter: *const Emitter, open_at: u32) ?u32 {
    assert(open_at < emitter.raw.len);
    assert(is_open(emitter.raw[open_at]));

    const floor = emitter.line_first_at orelse return null;
    if (open_at <= floor) return null;

    var scan = open_at;

    for (floor..open_at) |_| {
        if (scan <= floor) break;

        const before = significant_before(emitter, .{ .end = scan, .start = floor });
        const kind = emitter.raw[before];
        if (!ends_operand(kind)) break;

        if (is_close(kind)) {
            scan = emitter.opened_at(before) orelse return null;

            continue;
        }

        if (kind == .f_string_end) {
            scan = emitter.part_start(before);

            continue;
        }

        scan = before;

        if (before <= floor) break;

        const dot = significant_before(emitter, .{ .end = before, .start = floor });
        if (emitter.raw[dot] != .dot) break;

        scan = dot;
    }

    assert(scan >= floor);
    assert(scan <= open_at);

    return scan;
}

pub fn interrupts(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    const range: Range = .{ .end = run.last + 1, .start = run.first };
    if (floats_in(emitter, range) != .line) return false;
    return suffix_bounded(emitter, range);
}

pub fn lambda_suffixed(emitter: *const Emitter, span: SuffixSpan) bool {
    assert(span.opener_at <= span.open_at);
    assert(span.open_at < span.bound);
    assert(span.bound <= emitter.raw.len);

    const opener = emitter.raw[span.opener_at];
    if (opener == .await_keyword) return false;
    if (opener == .colon) return false;

    const first = emitter.next_token(.{
        .end = span.bound,
        .start = span.open_at,
    }) orelse return false;

    if (emitter.raw[first] != .lambda_keyword) return false;

    const bound = emitter.bound_from(.{ .end = span.bound, .start = span.open_at + 1 });
    if (bound <= first + 1) return false;

    const range: Range = .{ .end = bound, .start = first };
    if (lambda_tupled(emitter, range)) return false;
    return suffix_bounded(emitter, range);
}

pub fn suffix_omits(emitter: *const Emitter, span: SuffixSpan) bool {
    assert(span.opener_at <= span.open_at);
    assert(span.open_at < span.bound);
    assert(span.bound <= emitter.raw.len);

    if (emitter.raw[span.opener_at] == .await_keyword) return false;

    const first = emitter.next_token(.{
        .end = span.bound,
        .start = span.open_at,
    }) orelse return false;

    const range: Range = .{ .end = span.bound, .start = first };
    if (floats_in(emitter, range) != .line) return false;
    return suffix_bounded(emitter, range);
}

pub fn suffix_parenthesizes(emitter: *const Emitter, span: SuffixSpan) bool {
    assert(span.opener_at <= span.open_at);
    assert(span.open_at < span.bound);
    assert(span.bound <= emitter.raw.len);

    const first = emitter.next_token(.{
        .end = span.bound,
        .start = span.open_at,
    }) orelse return false;

    const range: Range = .{ .end = span.bound, .start = first };
    if (!suffix_bounded(emitter, range)) return false;

    const opener = emitter.raw[span.opener_at];
    if (opener == .await_keyword) return false;

    const brackets: Brackets = .{ .close_at = span.bound, .open_at = span.open_at };
    const floating = floats_in(emitter, range);
    if (floating == .bracket) return emitter.omits_split(brackets).found > priority_dot;
    if (emitter.multiline(.{ .ceiling = span.bound, .open_at = span.open_at })) return true;
    if (opener == .with_keyword) return floating == .none and with_targeted(emitter, range);

    const optional = switch (opener) {
        .arrow => onset.returns_bare(emitter, span.opener_at),
        .comma => emitter.messages(span.opener_at),
        .if_keyword => onset.guards(emitter, span.opener_at),
        else => false,
    };

    return optional and !never_headed(emitter, range);
}

fn bracket_bounded(emitter: *const Emitter, brackets: Brackets, after: u32) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at < emitter.raw.len);
    assert(after < emitter.raw.len);

    var colons: u32 = 0;
    var depth: u32 = 0;
    var lambdas: u32 = 0;
    var lower = false;
    var tupled = false;
    var upper = false;
    var upper_last = brackets.open_at;
    var scan = brackets.open_at + 1;

    while (scan <= brackets.close_at) : (scan += 1) {
        const kind = emitter.raw[scan];
        const ignored = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        const skipped = ignored and scan < brackets.close_at;
        if (skipped) continue;

        if (depth == 0) {
            const ended = scan == brackets.close_at or (kind == .comma and lambdas == 0);

            if (ended) {
                tupled = tupled or kind == .comma;

                const at = if (tupled) upper_last + 1 else scan;
                const crossed = colons == 1 and upper and at > after;
                if (crossed) return true;

                colons = 0;
                lambdas = 0;
                lower = false;
                upper = false;

                continue;
            }

            const sliced = kind == .colon and lambdas == 0;

            if (sliced) {
                colons += 1;

                const bounded = (colons == 1 and lower) or (colons == 2 and upper);
                const reached = bounded and scan > after;
                if (reached) return true;

                continue;
            }

            if (kind == .colon) lambdas -= 1;
            if (kind == .lambda_keyword) lambdas += 1;
        }

        if (kind == .f_string_start) scan = emitter.format_end(scan);
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (colons == 0) lower = true;

        if (colons == 1) {
            upper = true;
            upper_last = scan;
        }
    }

    return false;
}

fn suffix_first(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    if (floated(emitter, range)) |anchor| return anchor;

    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        if (emitter.raw[scan] != .comment) continue;
        if (suffixes(emitter, .{ .comment = scan, .floor = range.start })) return scan;
    }

    return null;
}

fn floated(emitter: *const Emitter, range: Range) ?u32 {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    if (emitter.depth > 0) return null;
    if (emitter.marks.bound.len == 0) return null;

    const floor = emitter.line_first_at orelse return null;
    if (floor > range.start) return null;

    const line: Range = .{ .end = range.end, .start = floor };
    const anchor = suffix.floated_within(emitter, line) orelse return null;
    return @max(anchor, range.start);
}

fn floats_in(emitter: *const Emitter, range: Range) Floating {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    const anchor = floated(emitter, range) orelse return .none;
    const line: Range = .{ .end = anchor, .start = emitter.line_first_at.? };
    return if (suffix.levelled(emitter, line)) .line else .bracket;
}

fn lambda_tupled(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(emitter.raw[range.start] == .lambda_keyword);

    var depth: u32 = 0;
    var headed = true;
    var scan = range.start + 1;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind == .colon) headed = false;
        if (headed) continue;
        if (kind == .comma) return true;
    }

    return false;
}

fn never_headed(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    var head = range.start;

    for (range.start..range.end) |_| {
        const kind = emitter.raw[head];
        const prefixed = is_unary(kind) or kind == .await_keyword;
        if (!prefixed) break;

        head = emitter.next_token(.{ .end = range.end, .start = head }) orelse return false;
    }

    return is_open(emitter.raw[head]);
}

pub fn suffix_bounded(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    const after = suffix_first(emitter, range) orelse return false;
    if (concat.bounded_after(emitter, .{ .end = range.end, .start = after })) return true;

    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        if (emitter.raw[scan] != .bracket_open) continue;

        const closed = closing(emitter, scan) orelse return false;
        if (closed >= range.end) return false;

        if (closed <= after) {
            scan = closed;

            continue;
        }

        if (bracket_bounded(emitter, .{ .close_at = closed, .open_at = scan }, after)) return true;
    }

    return false;
}

fn suffixes(emitter: *const Emitter, commented: Commented) bool {
    assert(commented.floor <= commented.comment);
    assert(emitter.raw[commented.comment] == .comment);

    const before = if (commented.floor == 0)
        emitter.prior_token_before(commented.comment)
    else
        emitter.prior_token(.{ .end = commented.comment, .start = commented.floor - 1 });

    const prior = before orelse return false;

    if (!emitter.heads_line(commented.comment)) {
        if (emitter.raw[prior] != .colon) return true;
        return colon(emitter, prior) == null;
    }

    if (is_open(emitter.raw[prior])) return false;

    const next = code_after(emitter, commented.comment) orelse return false;
    const kind = emitter.raw[next];
    const linking = operates(kind) or kind == .not_keyword;

    if (linking) return ends_operand(emitter.raw[prior]);
    return is_close(kind) or kind == .comma or kind == .colon;
}

fn with_targeted(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    var depth: u32 = 0;
    var scan = range.start;

    while (scan < range.end) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind == .comma) return true;
        if (kind == .as_keyword) break;
    }

    if (scan >= range.end) return false;

    const last = emitter.prior_token(.{ .end = scan, .start = range.start }) orelse return true;
    if (emitter.raw[range.start] != .paren_open) return true;
    return emitter.closed_at(range.start) != last;
}

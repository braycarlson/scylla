const std = @import("std");
const assert = std.debug.assert;
const Comment = @import("comment.zig").Comment;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const Run = @import("../python.zig").Run;
const Splits = @import("../python.zig").Splits;
const arithmetic = @import("onset.zig").arithmetic;
const boolean_operator = @import("concat.zig").boolean_operator;
const chain_columns = @import("concat.zig").chain_columns;
const chains = @import("chains.zig");
const ends_line = @import("kinds.zig").ends_line;
const ends_operand = @import("kinds.zig").ends_operand;
const is_augmented = @import("kinds.zig").is_augmented;
const is_close = @import("kinds.zig").is_close;
const is_layout = @import("kinds.zig").is_layout;
const is_open = @import("kinds.zig").is_open;
const is_string_start = @import("kinds.zig").is_string_start;
const is_unary = @import("kinds.zig").is_unary;
const operates = @import("kinds.zig").operates;
const power = @import("power.zig");
const priority_string = @import("../python.zig").priority_string;
const run_end_from = @import("concat.zig").run_end_from;
const string_parted = @import("concat.zig").string_parted;

const Chain = struct {
    enclosed: bool,
    powered: bool,
    start: u32,
    stop: u32,
};

pub const Split = struct {
    count: u32,
    found: u8,
};

const Neighbors = struct {
    after: ?u32,
    before: ?u32,
};

const Reserve = struct {
    bound: u32,
    end: u32,
    first: u32,
};

pub const Scan = struct {
    limit: u32,
    position: u32,
};

fn bare(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.depth == 0);

    const span = statement_span(emitter, position);
    const start = span.start;
    const end = span.end;
    const kind = emitter.raw[start];
    const opening = ends_operand(kind) or is_open(kind) or is_unary(kind) or
        kind == .await_keyword or kind == .f_string_start;

    assert(start <= position);
    assert(position < end);

    if (!opening) return false;
    const range: Range = .{ .end = end, .start = start };
    if (headed(emitter, range)) return false;
    return !arithmetic(emitter, range);
}

fn binary(kind: Kind) bool {
    assert(kind.is_token());

    const result = operates(kind) and kind != .and_keyword and kind != .or_keyword;

    if (result) assert(!ends_operand(kind));
    if (result) assert(!is_open(kind));

    return result;
}

fn breaks_before(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .and_keyword, .async_keyword, .else_keyword, .for_keyword, .if_keyword, .or_keyword => true,
        else => false,
    };

    if (result) assert(!ends_operand(kind));
    if (result) assert(!is_open(kind));

    return result;
}

pub fn chain_joined(emitter: *const Emitter, position: u32, run: Run) bool {
    assert(run.first <= position);
    assert(position <= run.last);

    const depth = emitter.depth;
    const chain = chain_of(emitter, position, run) orelse return true;

    if (chain.powered) return powered_fits(emitter, chain);

    if (depth == 0) {
        if (!chain.enclosed) return !bare(emitter, position);
    }

    if (chains.forced(emitter, .{ .first = chain.start, .last = chain.stop })) return false;

    const start = lead(emitter, chain.start, chain.enclosed);
    const nested = depth + @intFromBool(chain.enclosed);
    const fitted = measured_fits(emitter, .{ .first = start, .last = chain.stop }, nested);

    if (fitted) return true;
    return chain.enclosed and fits(emitter, start);
}

fn chain_of(emitter: *const Emitter, position: u32, run: Run) ?Chain {
    assert(run.first <= position);
    assert(position <= run.last);
    assert(run.last < emitter.raw.len);

    const left = boolean_before(emitter, position, run);
    const right = boolean_after(emitter, position, run);
    const floor = left orelse run.first;
    const floor_scan: Scan = .{ .limit = floor, .position = position };
    const negation = negated_before(emitter, floor_scan);
    const powered = if (negation == null) power_negated(emitter, floor_scan) else null;
    const flattened = (left != null or right != null) and negation == null and powered == null;
    if (flattened) return null;

    const front = if (powered) |held| following(emitter, held) orelse held else floor;
    const bound = if (right) |held| @min(prior(emitter, held).?, run.last) else run.last;
    const tail = if (powered) |held| power.unary_end(emitter, held) else null;
    const stop = @min(bound, tail orelse bound);
    const enclosed = wrapped(emitter, .{ .first = position, .last = stop });
    const start = if (enclosed) @max(front, emitter.marks.wrapped) else front;

    assert(start <= position);
    assert(stop >= position);
    assert(stop <= run.last);

    return .{ .enclosed = enclosed, .powered = powered != null, .start = start, .stop = stop };
}

fn boolean_before(emitter: *const Emitter, position: u32, run: Run) ?u32 {
    assert(run.first <= position);
    assert(position <= run.last);

    var guard = chains.guard_back(emitter, position) orelse return null;

    for (0..position) |_| {
        if (emitter.raw[guard] != .not_keyword) break;

        guard = prior(emitter, guard) orelse return null;
    }

    if (!boolean_operator(emitter.raw[guard])) return null;
    if (guard < run.first) assert(emitter.part_after(guard).? <= run.first);
    return guard;
}

fn boolean_after(emitter: *const Emitter, position: u32, run: Run) ?u32 {
    assert(run.first <= position);
    assert(position <= run.last);

    const stop = chains.stop_ahead(emitter, position);
    if (stop == emitter.raw.len) return null;

    return if (boolean_operator(emitter.raw[stop])) stop else null;
}

fn negated_before(emitter: *const Emitter, bounds: Scan) ?u32 {
    assert(bounds.position < emitter.raw.len);
    assert(bounds.limit <= bounds.position);

    const guard = chains.guard_back(emitter, bounds.position) orelse return null;
    if (guard < bounds.limit) return null;
    return if (emitter.raw[guard] == .not_keyword) guard else null;
}

fn powered_fits(emitter: *const Emitter, chain: Chain) bool {
    assert(chain.powered);
    assert(chain.start <= chain.stop);

    const enclosing = opened_ahead(emitter, chain.start);
    const outer = emitter.indent + emitter.depth + @intFromBool(emitter.wrap != null) + enclosing;
    const opened = emitter.powers.ends_at(chain.stop);
    const levels = outer + @intFromBool(!opened);
    const run: Run = .{ .first = chain.start, .last = chain.stop };
    const width = chain_columns(emitter, run);

    assert(levels > 0);

    if (levels * emitter.indent_width + width <= emitter.line_width) return true;
    if (!powered_alone(emitter, chain, levels - 1)) return false;
    return (levels - 1) * emitter.indent_width + width + 3 <= emitter.line_width;
}

fn powered_alone(emitter: *const Emitter, chain: Chain, level: u32) bool {
    assert(chain.powered);
    assert(level >= emitter.indent);

    const sign = prior(emitter, chain.start) orelse return false;
    const before = prior(emitter, sign);

    if (before) |held| {
        const kind = emitter.raw[held];
        const enclosed = is_open(kind) or kind == .comma;
        const valued = emitter.wrap != null and !operates(kind);
        const heads = enclosed or valued;
        if (!heads) return false;
    }

    if (level > emitter.indent) return true;

    const after = following(emitter, chain.stop) orelse return true;
    return is_close(emitter.raw[after]) or emitter.raw[after] == .comma;
}

fn opened_ahead(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const from = if (emitter.at_previous) |previous| previous + 1 else 0;
    var depth: u32 = 0;

    for (from..@max(from, position)) |scan| {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
    }

    assert(depth <= position);

    return depth;
}

pub fn power_negated(emitter: *const Emitter, bounds: Scan) ?u32 {
    assert(bounds.position < emitter.raw.len);
    assert(bounds.limit <= bounds.position);

    const after = following(emitter, run_end_from(emitter, bounds.position));
    var depth: u32 = 0;
    var powered = after != null and emitter.raw[after.?] == .star_star;
    var scan = bounds.position;

    for (0..bounds.position - bounds.limit) |_| {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (is_close(kind)) depth += 1;

        if (depth > 0) {
            if (is_open(kind)) depth -= 1;

            continue;
        }

        if (is_open(kind)) return null;

        if (kind == .star_star) {
            powered = true;

            continue;
        }

        const signed = kind == .minus or kind == .plus or kind == .tilde;

        if (signed) {
            const left = prior(emitter, scan);
            const unary = left == null or !ends_operand(emitter.raw[left.?]);
            if (!unary) return null;
            if (!powered) continue;

            assert(scan < bounds.position);
            assert(scan >= bounds.limit);

            return scan;
        }

        if (operates(kind)) return null;
        if (kind == .comma) return null;
        if (kind == .colon) return null;
        if (is_layout(kind)) return null;
    }

    return null;
}

fn fits(emitter: *const Emitter, start: u32) bool {
    assert(start < emitter.raw.len);
    assert(emitter.wrap != null);

    const first = emitter.line_first_at orelse return false;
    if (first > start) return false;

    const prefix = if (start > first) emitter.measured(.{
        .first = first,
        .last = start - 1,
    }) + 1 else 0;

    if (prefix >= emitter.indent_width) return false;

    const end = line_end(emitter, emitter.wrap.?);
    const bound = emitter.bound_from(.{ .end = end, .start = first });
    if (bound <= start) return false;

    const reserve = trailing_reserve(emitter, .{
        .bound = bound,
        .end = end,
        .first = first,
    }) orelse return false;

    const last = bound - 1;
    const column = emitter.indent * emitter.indent_width;
    const width = emitter.measured(.{ .first = first, .last = last });

    return column + width + reserve <= emitter.line_width;
}

fn following(emitter: *const Emitter, end: u32) ?u32 {
    assert(end < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.raw.len);

    for (end + 1..count) |index| {
        const position: u32 = @intCast(index);
        const kind = emitter.raw[position];
        if (is_layout(kind)) return null;

        const skipped = kind == .comment or emitter.tokens[position].length == 0;
        if (skipped) continue;

        assert(position > end);

        return position;
    }

    return null;
}

fn headed(emitter: *const Emitter, range: Range) bool {
    assert(range.start < range.end);
    assert(range.end <= emitter.raw.len);

    var depth: u32 = 0;

    for (range.start..range.end) |index| {
        const kind = emitter.raw[index];
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;

        const assigned = kind == .equal or kind == .colon_equal or is_augmented(kind);
        const listed = kind == .comma or kind == .colon or kind == .lambda_keyword;

        if (assigned) return true;
        if (listed) return true;
    }

    assert(depth <= range.end - range.start);

    return false;
}

pub fn infix(emitter: *const Emitter, operator: u32) bool {
    assert(operator < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const kind = emitter.raw[operator];
    const left = prior(emitter, operator) orelse return false;
    const negated = kind == .in_keyword and emitter.raw[left] == .not_keyword;
    const inverted = kind == .not_keyword and emitter.raw[left] == .is_keyword;
    const paired = negated or inverted;
    if (!paired) return binary(kind) and ends_operand(emitter.raw[left]);

    const leftmost = prior(emitter, left) orelse return false;
    return ends_operand(emitter.raw[leftmost]);
}

fn lead(emitter: *const Emitter, start: u32, enclosed: bool) u32 {
    assert(start < emitter.raw.len);
    if (enclosed) assert(emitter.marks.wrapped <= start);

    const floor = if (enclosed) emitter.marks.wrapped else 0;
    var body = start;
    var depth: u32 = 0;
    var first = start;
    var scan = start;

    for (0..start) |_| {
        if (scan <= floor) break;

        scan -= 1;

        const kind = emitter.raw[scan];
        if (is_layout(kind)) break;
        if (is_close(kind)) depth += 1;

        if (is_open(kind)) {
            if (depth == 0) break;

            depth -= 1;
        }

        const skipped = kind == .comment or emitter.tokens[scan].length == 0;

        if (depth > 0) {
            if (!skipped) first = scan;

            continue;
        }

        switch (kind) {
            .comma, .semicolon => break,
            .colon => body = first,
            .lambda_keyword => {
                first = body;

                break;
            },
            else => {},
        }

        if (!skipped) first = scan;
        if (breaks_before(kind)) break;
    }

    assert(first <= start);
    assert(first >= floor);

    return first;
}

fn leads(emitter: *const Emitter, operator: u32) bool {
    assert(operator < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const kind = emitter.raw[operator];
    if (binary(kind)) return true;
    if (kind != .not_keyword) return false;

    const right = following(emitter, operator) orelse return false;
    return emitter.raw[right] == .in_keyword;
}

fn line_end(emitter: *const Emitter, from: u32) u32 {
    assert(from <= emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.raw.len);
    var end = from;

    for (from..count) |_| {
        if (end >= count) break;
        if (ends_line(emitter.raw[end])) break;

        end += 1;
    }

    assert(end >= from);
    assert(end <= count);

    return end;
}

fn measured_fits(emitter: *const Emitter, run: Run, depth: u32) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);
    assert(depth >= emitter.depth);
    assert(depth <= emitter.depth + 1);

    const column = (emitter.indent + depth) * emitter.indent_width;

    return column + chain_columns(emitter, run) <= emitter.line_width;
}

pub fn negates(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.raw[position] != .not_keyword) return false;

    const left = prior(emitter, position);
    const right = following(emitter, position);
    const inverted = left != null and emitter.raw[left.?] == .is_keyword;
    const negated = right != null and emitter.raw[right.?] == .in_keyword;

    return !inverted and !negated;
}

pub fn operand(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const end = run_end_from(emitter, position);
    if (end == emitter.part_end(position).?) return false;
    if (trailed(emitter, position)) return false;

    const before = prior(emitter, position);
    const after = following(emitter, end);

    assert(end > position);

    if (before) |held| {
        const powered = after != null and emitter.raw[after.?] == .star_star;
        const binds = !powered or emitter.raw[held] == .await_keyword;

        if (binds) {
            if (prefixed(emitter, held)) return false;
        }
    }

    return operated(emitter, .{ .after = after, .before = before });
}

fn operated(emitter: *const Emitter, neighbors: Neighbors) bool {
    if (neighbors.before) |held| assert(held < emitter.raw.len);
    if (neighbors.after) |held| assert(held < emitter.raw.len);

    const behind = if (neighbors.before) |held| infix(emitter, held) else false;
    const ahead = if (neighbors.after) |held| leads(emitter, held) else false;

    return behind or ahead;
}

pub fn operator_split(emitter: *const Emitter, range: Range) Split {
    assert(range.start <= range.end);
    assert(range.end <= emitter.tokens.len);

    const whole = emitter.splits_from(range);
    const split: Split = .{ .count = whole.count, .found = whole.found };
    if (whole.found != priority_string) return split;

    var count: u32 = 0;
    var depth: u32 = 0;
    var found: u8 = 0;
    var previous: ?Kind = null;
    var splits: Splits = .new();

    for (range.start..range.end) |index| {
        const kind = emitter.raw[index];
        if (is_layout(kind)) continue;

        if (depth == 0) {
            const stepped = string_parted(emitter, @intCast(index), splits.step(kind, previous));
            const priority = if (stepped == priority_string) 0 else stepped;

            if (priority > found) {
                found = priority;
                count = 0;
            }

            count += @intFromBool(priority > 0 and priority == found);
        }

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;

        previous = kind;
    }

    assert(found < priority_string);
    assert(count <= range.end - range.start);

    if (found == 0) return split;
    return .{ .count = count, .found = found };
}

pub fn planned(emitter: *const Emitter, from: u32) bool {
    assert(from <= emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.concat_span.length == 0) return false;
    if (from >= emitter.raw.len) return false;

    assert(emitter.concat_at != null);

    return is_string_start(emitter.raw[from]) and emitter.concat_at.? > from;
}

fn prefixed(emitter: *const Emitter, before: u32) bool {
    assert(before < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    switch (emitter.raw[before]) {
        .await_keyword, .tilde => return true,
        .minus, .plus => {},
        else => return false,
    }

    const left = prior(emitter, before) orelse return true;
    return !ends_operand(emitter.raw[left]);
}

pub fn prior(emitter: *const Emitter, position: u32) ?u32 {
    assert(position <= emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var scan = position;

    for (0..position) |_| {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (is_layout(kind)) return null;

        const skipped = kind == .comment or emitter.tokens[scan].length == 0;

        if (!skipped) {
            assert(scan < position);

            return scan;
        }
    }

    return null;
}

fn statement_end(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.raw.len);
    var depth: u32 = 0;
    var end = count;

    for (position..count) |index| {
        const kind = emitter.raw[index];
        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;

        const bounded = is_layout(kind) or kind == .semicolon;

        if (bounded) {
            end = @intCast(index);

            break;
        }
    }

    assert(end > position);
    assert(end <= count);

    return end;
}

fn statement_span(emitter: *const Emitter, position: u32) Range {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.marks.spanned) |held| {
        if (held.start <= position) {
            if (position < held.end) return held;
        }
    }

    const span: Range = .{
        .end = statement_end(emitter, position),
        .start = statement_start(emitter, position),
    };

    emitter.marks.spanned = span;

    assert(span.start <= position);
    assert(position < span.end);

    return span;
}

fn statement_start(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var depth: u32 = 0;
    var start = position;
    var scan = position;

    for (0..position) |_| {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (is_close(kind)) depth += 1;
        if (is_open(kind)) depth -|= 1;

        const skipped = kind == .comment or emitter.tokens[scan].length == 0;

        if (depth == 0) {
            const bounded = is_layout(kind) or kind == .semicolon;
            if (bounded) break;
        }

        if (!skipped) start = scan;
    }

    assert(start <= position);
    assert(!is_layout(emitter.raw[start]));

    return start;
}

fn trailed(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(is_string_start(emitter.raw[position]));

    const after = following(emitter, run_end_from(emitter, position)) orelse return false;
    return trails(emitter.raw[after]);
}

fn trailing_reserve(emitter: *const Emitter, span: Reserve) ?u32 {
    assert(span.first < span.bound);
    assert(span.bound <= span.end);
    assert(span.end <= emitter.raw.len);

    var reserve: u32 = 0;

    for (span.first..span.end) |index| {
        const position: u32 = @intCast(index);
        if (emitter.raw[position] != .comment) continue;
        if (position < span.bound) return null;

        reserve = Comment.at(emitter, position).columns();
    }

    assert(reserve == 0 or span.bound < span.end);

    return reserve;
}

fn trails(kind: Kind) bool {
    assert(kind.is_token());

    const result = kind == .dot or kind == .paren_open or kind == .bracket_open;

    if (result) assert(!ends_operand(kind));
    if (result) assert(!is_close(kind));

    return result;
}

fn wrapped(emitter: *const Emitter, run: Run) bool {
    assert(run.first <= run.last);
    assert(run.last < emitter.raw.len);

    const end = emitter.wrap orelse return false;
    const topmost = emitter.depth == 0 and emitter.wrap_depth == 0;
    if (!topmost) return false;

    assert(emitter.marks.wrapped <= end);

    return emitter.marks.wrapped <= run.first and run.last < end;
}

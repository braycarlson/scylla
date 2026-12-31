const std = @import("std");
const assert = std.debug.assert;
const Brackets = @import("../python.zig").Brackets;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const ends_operand = @import("../python.zig").ends_operand;
const is_layout = @import("../python.zig").is_layout;
const is_number = @import("../python.zig").is_number;
const is_open = @import("../python.zig").is_open;
const is_unary = @import("../python.zig").is_unary;
const suffix = @import("suffix.zig");

pub const Powers = struct {
    count: u32,
    ends: [bracket_depth_max]u32,

    const Flags = struct {
        conditional: bool,
        sliced: bool,
    };

    pub const empty: Powers = .{
        .count = 0,
        .ends = @splat(0),
    };

    pub fn push(powers: *Powers, end: u32) error{Overflow}!void {
        assert(end <= end_mask);

        return powers.push_flags(end, .{ .conditional = false, .sliced = false });
    }

    pub fn push_conditional(powers: *Powers, end: u32, sliced: bool) error{Overflow}!void {
        assert(end <= end_mask);

        return powers.push_flags(end, .{ .conditional = true, .sliced = sliced });
    }

    fn push_flags(powers: *Powers, end: u32, flags: Flags) error{Overflow}!void {
        assert(end <= end_mask);
        assert(powers.count <= bracket_depth_max);
        if (powers.count > 0) assert(end <= (powers.ends[powers.count - 1] & end_mask));

        if (powers.count == bracket_depth_max) return error.Overflow;

        var end_packed = end;
        if (flags.conditional) end_packed |= conditional_flag;
        if (flags.sliced) end_packed |= sliced_flag;

        powers.ends[powers.count] = end_packed;
        powers.count += 1;
    }

    pub fn bound(powers: *const Powers, range: Range) u32 {
        assert(range.start <= range.end);
        assert(powers.count <= bracket_depth_max);

        if (powers.count == 0) return range.end;

        const end = powers.ends[powers.count - 1] & end_mask;
        if (end < range.start) return range.end;

        const stop = @min(end + 1, range.end);

        assert(stop > range.start);
        assert(stop <= range.end);

        return stop;
    }

    pub fn top_conditional(powers: *const Powers) bool {
        assert(powers.count > 0);
        assert(powers.count <= bracket_depth_max);

        return (powers.ends[powers.count - 1] & conditional_flag) != 0;
    }

    pub fn top_sliced(powers: *const Powers) bool {
        assert(powers.count > 0);
        assert(powers.count <= bracket_depth_max);

        return (powers.ends[powers.count - 1] & sliced_flag) != 0;
    }

    pub fn closes(powers: *Powers, position: u32) bool {
        assert(powers.count <= bracket_depth_max);

        if (!powers.ends_at(position)) return false;

        powers.count -= 1;

        return true;
    }

    pub fn ends_at(powers: *const Powers, position: u32) bool {
        assert(powers.count <= bracket_depth_max);

        if (powers.count == 0) return false;
        return (powers.ends[powers.count - 1] & end_mask) == position;
    }
};

const Operand = struct {
    last: u32,
    wrapped: bool,
};

pub const Hug = struct {
    from: u32,
    operator: u32,
};

const conditional_flag: u32 = 1 << 31;
const sliced_flag: u32 = 1 << 30;
const end_mask: u32 = sliced_flag - 1;

pub fn start_before(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.powers.count <= bracket_depth_max);

    var held = emitter.powers.count;

    for (0..emitter.powers.count) |_| {
        held -= 1;

        const start = emitter.marks.powered[held];
        if (start <= position) return start;
    }

    return null;
}

fn extends_negated(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .ampersand,
        .at,
        .bar,
        .caret,
        .equal_equal,
        .greater,
        .greater_equal,
        .greater_greater,
        .in_keyword,
        .is_keyword,
        .less,
        .less_equal,
        .less_less,
        .minus,
        .not_equal,
        .not_keyword,
        .percent,
        .plus,
        .slash,
        .slash_slash,
        .star,
        => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn hug_spaced(emitter: *const Emitter, hug: Hug) bool {
    assert(hug.operator < hug.from);
    assert(hug.from <= emitter.tokens.len);

    if (emitter.raw[hug.operator] != .star_star) return false;
    if (!emitter.hugged) return false;
    if (emitter.next_kind(hug.from - 1) == .comment) return false;
    return !suffix.operator_dangles(emitter, hug.operator);
}

pub fn hugs(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .star_star);

    if (!simple_base(emitter, position)) return false;
    return simple_exponent(emitter, position);
}

fn simple_base(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .star_star);

    const head = base_head(emitter, position) orelse return false;

    if (significant_before(emitter, head)) |before| {
        if (emitter.raw[before] == .await_keyword) return false;
    }

    const operand = simple_operand(emitter, head) orelse return false;
    if (operand.wrapped) return false;

    const after = significant_after(emitter, operand.last) orelse return false;
    return after == position;
}

fn simple_exponent(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .star_star);

    const first = significant_after(emitter, position) orelse return false;
    const operand = simple_operand(emitter, first) orelse return false;

    return !operand.wrapped;
}

fn base_head(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .star_star);

    var scan = significant_before(emitter, position) orelse return null;
    var dotted = false;

    for (0..emitter.tokens.len) |_| {
        const kind = emitter.raw[scan];

        if (kind == .paren_close) {
            if (!dotted) return null;

            const open = emitter.opened_at(scan) orelse return null;
            const before = significant_before(emitter, open) orelse return open;
            if (ends_operand(emitter.raw[before])) return null;
            return open;
        }

        if (!atomic(kind)) return null;
        if (kind != .identifier) return scan;

        const dot = significant_before(emitter, scan) orelse return scan;
        if (emitter.raw[dot] != .dot) return scan;

        scan = significant_before(emitter, dot) orelse return null;
        dotted = true;
    }

    unreachable;
}

fn simple_operand(emitter: *const Emitter, first: u32) ?Operand {
    assert(first < emitter.tokens.len);
    assert(emitter.tokens.len < std.math.maxInt(u32));

    const opened = emitter.raw[first] == .paren_open;
    var depth: u32 = 0;
    var scan = first;
    var signed = false;

    for (0..emitter.tokens.len) |_| {
        const kind = emitter.raw[scan];
        if (atomic(kind)) break;

        if (kind == .paren_open) {
            depth += 1;
        } else {
            const sign = kind == .minus or kind == .plus or kind == .tilde;
            if (!sign) return null;

            signed = signed or depth == 0;
        }

        scan = significant_after(emitter, scan) orelse return null;
    }

    assert(atomic(emitter.raw[scan]));

    var operand: Operand = .{ .last = scan, .wrapped = false };

    for (0..emitter.tokens.len) |_| {
        const next = significant_after(emitter, operand.last) orelse break;
        const kind = emitter.raw[next];

        if (kind == .dot) {
            const name = significant_after(emitter, next) orelse return null;
            if (emitter.raw[name] != .identifier) return null;

            operand.last = name;
            operand.wrapped = false;

            continue;
        }

        const closed = kind == .paren_close and depth > 0;

        if (closed) {
            depth -= 1;
            operand.last = next;
            operand.wrapped = opened and depth == 0;

            continue;
        }

        if (depth > 0) return null;

        const trailed = kind == .paren_open or kind == .bracket_open;
        if (trailed) return null;

        const chained = signed and kind == .star_star;
        if (chained) return null;

        break;
    }

    if (depth > 0) return null;

    assert(operand.last >= first);

    return operand;
}

fn atomic(kind: Kind) bool {
    assert(kind.is_token());

    const constant = kind == .false_keyword or kind == .none_keyword or kind == .true_keyword;
    return kind == .identifier or is_number(kind) or constant;
}

pub fn signs_whole(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(brackets.close_at <= emitter.raw.len);

    const sign = emitter.part_after(brackets.open_at) orelse return false;
    if (sign >= brackets.close_at) return false;
    if (!is_unary(emitter.raw[sign])) return false;

    const last = powered(emitter, sign) orelse return false;
    assert(last > sign);

    const after = significant_after(emitter, last) orelse return true;

    return after >= brackets.close_at;
}

pub fn powered(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const kind = emitter.raw[position];
    if (!is_unary(kind)) return null;

    const operand = significant_after(emitter, position) orelse return null;
    if (is_unary(emitter.raw[operand])) return null;

    const end = power_end(emitter, operand) orelse return null;
    if (kind != .not_keyword) return end;

    const after = significant_after(emitter, end) orelse return end;
    if (extends_negated(emitter.raw[after])) return null;
    return end;
}

pub fn powered_after(emitter: *const Emitter, position: u32, previous: ?Kind) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);
    if (previous) |held| assert(held.is_token());

    if (previous) |held| {
        if (ends_operand(held)) return null;

        if (held == .is_keyword) {
            if (emitter.raw[position] == .not_keyword) return null;
        }
    }

    return powered(emitter, position);
}

pub fn unary_end(emitter: *const Emitter, operator: u32) ?u32 {
    assert(operator < emitter.tokens.len);
    assert(is_unary(emitter.raw[operator]));

    const negated = emitter.raw[operator] == .not_keyword;
    var start = significant_after(emitter, operator) orelse return null;

    for (0..emitter.tokens.len) |_| {
        start = unsigned_start(emitter, start) orelse return null;

        const end = power_end(emitter, start) orelse primary_end(emitter, start) orelse return null;
        if (!negated) return end;

        const after = significant_after(emitter, end) orelse return end;
        if (!extends_negated(emitter.raw[after])) return end;

        start = comparand_start(emitter, after) orelse return null;
    }

    return null;
}

fn unsigned_start(emitter: *const Emitter, start: u32) ?u32 {
    assert(start < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    var scan = start;

    for (0..emitter.tokens.len) |_| {
        if (!is_unary(emitter.raw[scan])) return scan;

        scan = significant_after(emitter, scan) orelse return null;
    }

    return null;
}

fn comparand_start(emitter: *const Emitter, operator: u32) ?u32 {
    assert(operator < emitter.tokens.len);
    assert(extends_negated(emitter.raw[operator]));

    const kind = emitter.raw[operator];
    const start = significant_after(emitter, operator) orelse return null;
    const next = emitter.raw[start];
    const worded = (kind == .not_keyword and next == .in_keyword) or
        (kind == .is_keyword and next == .not_keyword);

    if (!worded) return start;
    return significant_after(emitter, start);
}

pub fn subscript_parenthesized(emitter: *const Emitter, brackets: Brackets) bool {
    assert(brackets.open_at < brackets.close_at);
    assert(emitter.raw[brackets.open_at] == .paren_open);

    var opening = brackets.open_at;
    var closing = brackets.close_at;

    for (0..emitter.tokens.len) |_| {
        const first = significant_after(emitter, opening) orelse return false;
        if (first >= closing) return false;
        if (emitter.raw[first] == .await_keyword) return false;

        const end = primary_end(emitter, first) orelse return false;
        if (significant_after(emitter, end) != closing) return false;

        const atom = atom_end(emitter, first) orelse return false;
        if (atom != end) return emitter.raw[end] == .bracket_close;
        if (emitter.raw[first] != .paren_open) return false;

        opening = first;
        closing = end;
    }

    return false;
}

fn power_end(emitter: *const Emitter, start: u32) ?u32 {
    assert(start < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    var end = primary_end(emitter, start) orelse return null;
    var exponents: u32 = 0;

    for (0..emitter.tokens.len) |_| {
        const operator = significant_after(emitter, end) orelse break;
        if (emitter.raw[operator] != .star_star) break;

        const factor = factor_start(emitter, operator) orelse return null;

        end = primary_end(emitter, factor) orelse return null;
        exponents += 1;
    }

    if (exponents == 0) return null;

    assert(end > start);

    return end;
}

fn factor_start(emitter: *const Emitter, operator: u32) ?u32 {
    assert(operator < emitter.tokens.len);
    assert(emitter.raw[operator] == .star_star);

    var scan = significant_after(emitter, operator) orelse return null;

    for (0..emitter.tokens.len) |_| {
        const kind = emitter.raw[scan];
        const sign = kind == .minus or kind == .plus or kind == .tilde;
        if (!sign) return scan;

        scan = significant_after(emitter, scan) orelse return null;
    }

    unreachable;
}

pub fn primary_end(emitter: *const Emitter, start: u32) ?u32 {
    assert(start < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const awaited = emitter.raw[start] == .await_keyword;
    const atom = if (awaited) significant_after(emitter, start) orelse return null else start;
    const end = atom_end(emitter, atom) orelse return null;

    return trailed_end(emitter, end);
}

pub fn trailed_end(emitter: *const Emitter, last: u32) ?u32 {
    assert(last < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    var end = last;

    for (0..emitter.tokens.len) |_| {
        const next = significant_after(emitter, end) orelse return end;
        const kind = emitter.raw[next];

        if (kind == .dot) {
            const name = significant_after(emitter, next) orelse return null;
            if (emitter.raw[name] != .identifier) return null;

            end = name;

            continue;
        }

        const trailed = kind == .bracket_open or kind == .paren_open;
        if (!trailed) return end;

        end = emitter.closed_at(next) orelse return null;
    }

    unreachable;
}

fn atom_end(emitter: *const Emitter, start: u32) ?u32 {
    assert(start < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const kind = emitter.raw[start];
    if (is_open(kind)) return emitter.closed_at(start);

    const constant = kind == .ellipsis or kind == .false_keyword or kind == .identifier or
        kind == .none_keyword or kind == .true_keyword or is_number(kind);

    if (constant) return start;

    var end = string_end(emitter, start) orelse return null;

    for (0..emitter.tokens.len) |_| {
        const next = significant_after(emitter, end) orelse return end;

        end = string_end(emitter, next) orelse return end;
    }

    unreachable;
}

fn string_end(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    return switch (emitter.raw[position]) {
        .f_string_start => emitter.fstring_end(position),
        .string_bytes, .string_format, .string_plain => position,
        else => null,
    };
}

fn significant_before(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (kind == .newline) return null;

        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (!skipped) return scan;
    }

    return null;
}

pub fn significant_after(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.tokens.len == emitter.raw.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        if (kind == .newline) return null;

        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;

        if (!skipped) {
            assert(scan <= emitter.tokens.len);

            return scan;
        }
    }

    return null;
}

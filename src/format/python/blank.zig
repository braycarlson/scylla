const std = @import("std");
const assert = std.debug.assert;
const Emitter = @import("../python.zig").Emitter;
const Kind = @import("../python.zig").Kind;
const Range = @import("../python.zig").Range;
const blanked = @import("../python.zig").blanked;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const docstrings = @import("docstring.zig");
const ends_line = @import("../python.zig").ends_line;
const ends_operand = @import("../python.zig").ends_operand;
const is_close = @import("../python.zig").is_close;
const is_layout = @import("../python.zig").is_layout;
const is_open = @import("../python.zig").is_open;
const power = @import("power.zig");
const slice = @import("slice.zig");
const stub_file = @import("stub.zig");

pub const Equal = struct {
    at: u32,
    unspaced: bool,
};

pub const Colon = struct {
    at: u32,
    subscript_at: ?u32,
};

pub fn lines(emitter: *const Emitter, position: u32) u32 {
    assert(position < emitter.tokens.len);
    assert(emitter.depth <= bracket_depth_max);

    const kind = emitter.raw[position];
    const inset = emitter.indent > 0 or emitter.stub;
    const allowed: u32 = if (inset) 1 else 2;
    const offset = emitter.tokens[position].offset;
    const spaced = emitter.blanks_before(.{ .offset = offset, .position = position });
    const before = @min(spaced, allowed);
    const beside = emitter.line_depth == emitter.indent;
    const next = if (kind == .comment) power.significant_after(emitter, position) else position;
    const closing = next == null;
    const adjacent = beside and !closing;
    const abutting = adjacent or emitter.continues(position);
    const terminated = abutting and ends_semicolon(emitter, position);
    const held: u32 = if (terminated) 0 else before;
    const opening = emitter.opens_definition(position);
    const following = follows_a_comment(emitter, position);
    const inside = if (emitter.previous) |previous| is_open(previous) else false;
    const hugged = is_close(kind) or inside;
    const unled = opening and !following;
    const nested = !emitter.stub and emitter.opened and nests(emitter) and unled;
    const functional = emitter.indent > 0 and emitter.blocks[emitter.indent - 1].function;
    const docstring_start = if (next) |at| docstrings.starts_docstring(emitter, at) else false;
    const heads = emitter.opened and functional and !docstring_start;
    const enclosing = emitter.depth > 0 or emitter.elisions > 0;
    const flush = enclosing or hugged;
    const enclosed = emitter.opened and !nested and !heads;

    assert(held <= allowed);

    if (flush) return 0;
    if (decorated_blanks(emitter, .{ .held = held, .position = position })) |blanks| return blanks;
    if (resumes(emitter, position)) return held;
    if (enclosed) return 0;
    if (heads) return held;

    const headed = heads_a_definition(emitter, position);
    const overloaded = emitter.stub or overloads(emitter, position);
    const stubbed = emitter.stubbed and held == 0 and (opening or headed) and overloaded;
    const definition = !stubbed and ((opening and !following) or headed);
    const trailing = kind == .comment and position > 0 and comments_trail(emitter, position - 1);
    const closed = if (trailing) emitter.closed else emitter.after;
    const continued = emitter.continues(position) or leads_clause(emitter, position);
    const stubbed_open = emitter.stubbed and !stubbed and !continued;
    const separated = !stubbed and ((closed and !continued) or definition or stubbed_open);
    const spaced_line = separated and emitter.at_previous != null;

    if (emitter.stub) {
        if (stub_file.blanks(emitter, .{ .held = held, .position = position })) |blanks| {
            return blanks;
        }
    } else if (spaced_line) {
        return allowed;
    } else {}

    const documented = emitter.documented and beside and !separated;
    const trailed_before = comments_trail(emitter, position -| 1);
    const imported = follows_an_import(emitter, position) and !trailed_before;

    if (documented) return if (emitter.documented_past) held else 1;
    if (imported) return @max(held, 1);
    return held;
}

fn ends_semicolon(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (is_layout(kind)) continue;
        return kind == .semicolon;
    }

    return false;
}

fn follows_an_import(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.line_depth <= bracket_depth_max);

    const kind = emitter.raw[position];
    const line_first = emitter.line_first;
    const importing = line_first == .from_keyword or line_first == .import_keyword;
    if (!importing) return false;
    if (emitter.line_first_at == null) return false;
    if (kind == .from_keyword) return false;
    if (kind == .import_keyword) return false;
    return emitter.line_depth == emitter.indent;
}

fn nests(emitter: *const Emitter) bool {
    assert(emitter.indent <= bracket_depth_max);

    if (emitter.indent == 0) return false;

    const result = !emitter.blocks[emitter.indent - 1].definition;

    if (result) assert(emitter.indent > 0);

    return result;
}

pub fn comments_trail(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var column_first: u32 = 0;
    var dedents: u32 = 0;
    var found = false;
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_layout(kind)) {
            dedents += @intFromBool(found and kind == .dedent);
            if (dedents > emitter.lowered) return true;

            continue;
        }

        if (kind != .comment) break;
        if (!emitter.heads_line(scan)) break;

        const column = emitter.line_indent(emitter.tokens[scan].offset);

        if (found) {
            if (blanked_above(emitter, scan)) return true;

            const outdented = column < column_first and emitter.dedents_after(scan) > 0;
            if (outdented) return true;
        } else {
            column_first = column;
        }

        found = true;
    }

    if (!found) return false;
    if (scan == count) return true;
    return blanked_above(emitter, scan);
}

fn blanked_above(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);

    const offset = emitter.tokens[position].offset;
    const blanks = emitter.blanks_before(.{ .offset = offset, .position = position });

    assert(blanks <= offset);

    return blanks > 0;
}

pub fn between(emitter: *const Emitter, prior: Kind, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(prior.is_token());

    const kind = emitter.raw[position];

    if (kind == .dot) {
        if (prior == .number_integer) return true;
        return !ends_operand(prior) and prior != .dot;
    }

    if (prior == .dot) return kind == .import_keyword;

    if (prior == .ellipsis) {
        if (emitter.line_first == .from_keyword) return kind == .import_keyword;
    }

    const blanks = blanked(.{ .previous = prior, .current = kind });

    if (!blanks) {
        if (!emitter.line_soft) return false;
        return follows_head(emitter, position);
    }

    if (kind == .colon) return sliced(emitter, position) orelse false;

    const prior_at = significant_before(emitter, position) orelse return true;
    if (emitter.raw[prior_at] != prior) return true;
    if (prefixes(emitter, prior_at)) return false;
    if (prior == .colon) return sliced(emitter, prior_at) orelse true;
    if (kind == .equal) return !unspaced_equal(emitter, position);
    if (prior == .equal) return !unspaced_equal(emitter, prior_at);
    if (kind == .star_star) return !power.hugs(emitter, position);
    if (prior == .star_star) return !power.hugs(emitter, prior_at);
    return true;
}

fn follows_head(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.line_soft);

    var head = significant_before(emitter, position) orelse return false;

    for (0..bracket_depth_max) |_| {
        if (!emitter.drops(head)) break;

        head = significant_before(emitter, head) orelse return false;
    }

    return emitter.heads_softly(head);
}

fn prefixes(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const unary = switch (emitter.raw[position]) {
        .minus, .plus, .star, .star_star, .tilde => true,
        else => false,
    };

    if (!unary) return false;

    const before = significant_before(emitter, position) orelse return true;
    if (emitter.heads_softly(before)) return true;
    return !ends_operand(emitter.raw[before]);
}

fn unspaced_equal(emitter: *const Emitter, equal_at: u32) bool {
    assert(equal_at < emitter.raw.len);
    assert(emitter.raw[equal_at] == .equal);

    const cached = emitter.marks.equal;

    if (cached) |held| {
        if (held.at == equal_at) return held.unspaced;
    }

    const unspaced = unspaced_scan(emitter, equal_at, cached);

    emitter.marks.equal = .{ .at = equal_at, .unspaced = unspaced };

    return unspaced;
}

fn unspaced_scan(emitter: *const Emitter, equal_at: u32, cached: ?Equal) bool {
    assert(equal_at < emitter.raw.len);
    assert(emitter.raw[equal_at] == .equal);
    if (cached) |held| assert(held.at != equal_at);

    var depth: u32 = 0;
    var annotated = false;
    var bounded = false;
    var scan = equal_at;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const fresh = depth == 0 and !annotated and !bounded;

        if (fresh) {
            if (cached) |held| {
                if (held.at == scan) return held.unspaced;
            }
        }

        if (is_close(kind)) {
            depth += 1;

            continue;
        }

        if (is_open(kind)) {
            if (depth > 0) {
                depth -= 1;

                continue;
            }

            if (kind != .paren_open) return false;

            const before = significant_before(emitter, scan) orelse return false;
            if (!ends_operand(emitter.raw[before])) return false;
            return !annotated;
        }

        if (depth > 0) continue;
        if (ends_line(kind)) return false;
        if (kind == .lambda_keyword) return true;

        if (kind == .comma) bounded = true;

        if (kind == .colon) {
            if (!bounded) annotated = true;
        }
    }

    return false;
}

fn sliced(emitter: *const Emitter, colon: u32) ?bool {
    assert(colon < emitter.raw.len);
    assert(emitter.raw[colon] == .colon);

    const subscript_at = subscript_of(emitter, colon) orelse return null;

    assert(subscript_at < colon);
    assert(emitter.raw[subscript_at] == .bracket_open);

    return slice.colon(emitter, colon);
}

fn subscript_of(emitter: *const Emitter, colon: u32) ?u32 {
    assert(colon < emitter.raw.len);
    assert(emitter.raw[colon] == .colon);

    const cached = emitter.marks.colon;

    if (cached) |held| {
        if (held.at == colon) return held.subscript_at;
    }

    const subscript_at = subscript_scan(emitter, colon, cached);

    emitter.marks.colon = .{ .at = colon, .subscript_at = subscript_at };

    return subscript_at;
}

fn subscript_scan(emitter: *const Emitter, colon: u32, cached: ?Colon) ?u32 {
    assert(colon < emitter.raw.len);
    assert(emitter.raw[colon] == .colon);
    if (cached) |held| assert(held.at != colon);

    var depth: u32 = 0;
    var scan = colon;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        if (is_layout(kind)) return null;

        if (depth == 0) {
            if (cached) |held| {
                if (held.at == scan) return held.subscript_at;
            }
        }

        if (is_close(kind)) depth += 1;

        if (is_open(kind)) {
            if (depth > 0) {
                depth -= 1;

                continue;
            }

            if (kind != .bracket_open) return null;
            if (parameterises(emitter, scan)) return null;
            return scan;
        }
    }

    return null;
}

fn parameterises(emitter: *const Emitter, opening: u32) bool {
    assert(opening < emitter.raw.len);
    assert(emitter.raw[opening] == .bracket_open);

    const name_at = significant_before(emitter, opening) orelse return false;
    if (emitter.raw[name_at] != .identifier) return false;

    const keyword_at = significant_before(emitter, name_at) orelse return false;

    switch (emitter.raw[keyword_at]) {
        .class_keyword, .def_keyword => return true,
        .identifier => {
            const bytes = emitter.tokens[keyword_at].text(emitter.source);
            return std.mem.eql(u8, bytes, "type");
        },
        else => return false,
    }
}

pub fn significant_before(emitter: *const Emitter, position: u32) ?u32 {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (!skipped) return scan;
    }

    return null;
}

pub fn decorated_blanks(emitter: *const Emitter, bounds: struct { held: u32, position: u32 }) ?u32 {
    assert(bounds.position < emitter.raw.len);
    assert(bounds.held <= 2);

    if (emitter.line_first == .at) {
        if (emitter.raw[bounds.position] != .comment) return 0;
        if (next_non_comment(emitter, bounds.position) == .at) return 0;
        return @min(bounds.held, 1);
    }

    if (emitter.line_first == .comment) {
        if (emitter.line_opener(bounds.position) == .at) return bounds.held;
    }

    return null;
}

fn next_non_comment(emitter: *const Emitter, position: u32) ?Kind {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const count: u32 = @intCast(emitter.tokens.len);
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (!skipped) return kind;
    }

    return null;
}

pub fn leads_clause(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.raw[position] != .comment) return false;
    if (!emitter.heads_line(position)) return false;

    const count: u32 = @intCast(emitter.tokens.len);
    var dedents: u32 = 0;
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .dedent) {
            dedents += 1;

            continue;
        }

        if (kind == .indent) return false;

        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (skipped) continue;
        if (emitter.@"inline" > 0) return false;
        if (dedents != emitter.lowered) return false;
        return emitter.continues(scan);
    }

    return false;
}

pub fn heads_a_definition(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.raw[position] != .comment) return false;
    if (follows_a_comment(emitter, position)) return false;
    if (comments_alone(emitter, position)) return false;
    if (!emitter.heads_line(position)) return false;

    const count: u32 = @intCast(emitter.tokens.len);
    var dedents: u32 = 0;
    var end_previous = emitter.tokens[position].end();
    var scan = position + 1;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (kind == .dedent) {
            dedents += 1;

            continue;
        }

        if (kind == .indent) return false;

        const held = emitter.tokens[scan];
        const skipped = is_layout(kind) or held.length == 0;
        if (skipped) continue;
        const gap_range: Range = .{ .end = held.offset, .start = end_previous };
        if (lines_before_continuation(emitter.source, gap_range) > 1) return false;

        if (kind != .comment) {
            if (emitter.@"inline" > 0) return false;
            if (dedents != emitter.lowered) return false;
            return emitter.opens_definition(scan);
        }

        end_previous = held.end();
    }

    return false;
}

fn comments_alone(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    var found = false;
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or emitter.tokens[scan].length == 0;
        if (skipped) continue;
        if (kind != .comment) return false;

        found = true;
    }

    return found;
}

pub fn lines_before_continuation(source: []const u8, range: Range) u32 {
    assert(range.start <= range.end);
    assert(range.end <= source.len);

    const gap = source[range.start..range.end];
    const stop = std.mem.findScalar(u8, gap, '\\') orelse gap.len;
    const breaks: u32 = @intCast(std.mem.count(u8, gap[0..stop], "\n"));

    assert(breaks <= stop);

    return breaks;
}

pub fn trailing_empty_file(emitter: *const Emitter) ?u32 {
    assert(emitter.tokens.len == emitter.raw.len);
    assert(emitter.source.len <= std.math.maxInt(u32));

    var comment_last: ?u32 = null;

    for (emitter.raw, 0..) |kind, index| {
        if (is_layout(kind)) continue;
        if (emitter.tokens[index].length == 0) continue;

        if (kind == .comment) {
            comment_last = @intCast(index);

            continue;
        }

        return null;
    }

    if (comment_last) |position| {
        const breaks = lines_before_continuation(emitter.source, .{
            .end = @intCast(emitter.source.len),
            .start = emitter.tokens[position].end(),
        });

        const limit: u32 = if (emitter.stub) 1 else 2;
        const count = 1 + @min(breaks -| 1, limit);

        assert(count >= 1);
        assert(count <= 3);

        return count;
    }

    const start = std.mem.findNone(u8, emitter.source, " \t") orelse return 0;
    const first = emitter.source[start];
    if (first == '\n') return 1;
    if (first == '\r') return 1;
    return 0;
}

pub fn overloads(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.raw.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (!emitter.stubbed_function) return false;

    const count: u32 = @intCast(emitter.tokens.len);
    var depth: u32 = 0;
    var scan = position;

    while (scan < count) : (scan += 1) {
        const kind = emitter.raw[scan];

        if (is_open(kind)) depth += 1;
        if (is_close(kind)) depth -|= 1;
        if (depth > 0) continue;
        if (kind == .def_keyword) return true;
        if (kind == .class_keyword) return false;
        if (kind == .colon) return false;
    }

    return false;
}

pub fn follows_a_comment(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);

    const start = emitter.tokens[position].offset;
    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const held = emitter.tokens[scan];
        const skipped = is_layout(kind) or held.length == 0;
        if (skipped) continue;
        if (kind != .comment) return false;
        if (lines_before_continuation(emitter.source, .{ .end = start, .start = held.end() }) > 1) {
            return false;
        }

        if (!emitter.heads_line(scan)) return false;
        if (emitter.line_depth == emitter.indent) return true;
        return emitter.line_opener(scan) == .at or suite_before(emitter, scan);
    }

    return false;
}

fn suite_before(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw[position] == .comment);

    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or kind == .comment or emitter.tokens[scan].length == 0;
        if (skipped) continue;
        return kind == .colon;
    }

    return false;
}

pub fn resumes(emitter: *const Emitter, position: u32) bool {
    assert(position < emitter.tokens.len);
    assert(emitter.raw.len == emitter.tokens.len);

    if (emitter.indent != emitter.until_indent) return false;

    var scan = position;

    while (scan > 0) {
        scan -= 1;

        const kind = emitter.raw[scan];
        const skipped = is_layout(kind) or emitter.tokens[scan].length == 0;
        if (skipped) continue;
        if (kind != .comment) return false;
        if (emitter.until != scan + 1) return false;
        return emitter.pragma_at(scan) == .format_on;
    }

    return false;
}

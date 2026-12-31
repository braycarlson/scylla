const std = @import("std");
const assert = std.debug.assert;
const Buffer = @import("../stdx.zig").bounded.Buffer;
const Kind = @import("../syntax.zig").javascript.Kind;
const Terminators = @import("mask.zig").Terminators;
const Token = @import("../syntax.zig").Token;
const Tree = @import("../syntax.zig").tree.TreeType(Kind);
const cast = @import("cast.zig");
const suppress = @import("suppress.zig");
const test_names = @import("test_names.zig");
const walk = @import("walk.zig");

pub const Input = struct {
    line_width: u32,
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
};

pub const Placed = struct {
    digest: u64,
    moved: bool,
    text: []const u8,
};

const Bounds = struct {
    after: u32,
    before: u32,
};

const Comment = struct {
    lined: bool,
    lines_after: u32,
    lines_before: u32,
    position: Position,
    token: u32,
};

const Cursor = struct {
    at: u32,
    child: u32,
    next: u32,
};

const Hole = struct {
    close: u32,
    comma: u32,
    stretch: Stretch,
};

const Head = struct {
    count: u32,
    object: u32,
};

const Gap = struct {
    after: u32,
    before: u32,
    bodied: bool,
    enclosing: u32,
    following: u32,
    preceding: u32,
};

const Pass = struct {
    anchors: []u32,
    breaks: []u32,
    flags: []u16,
    line_width: u32,
    nodes: []const Tree.Node,
    source: []const u8,
    tokens: []const Token,
};

const Listed = enum {
    any,
    inside,
    outside,
};

const Position = enum {
    end_of_line,
    own_line,
    same_line,
};

const Seat = struct {
    after: bool,
    anchor: u32,
    breaks: bool,
    inside: bool,
    lines_after: u32,
    lines_before: u32,
    softens: bool,
};

const Slot = struct {
    anchor: u32,
    breaks: bool,
    stretch: Stretch,
};

const Stretch = struct {
    first: u32,
    last: u32,
};

const Writer = struct {
    firsts: []const u32,
    nexts: []const u32,
    out: *Buffer,
    pass: *const Pass,
    pushed: u32,
};

const none: u32 = std.math.maxInt(u32);
const flag_after: u16 = 1 << 0;
const flag_beyond: u16 = 1 << 15;
const flag_break: u16 = 1 << 1;
const flag_breaks: u16 = 1 << 2;
const flag_inside: u16 = 1 << 3;
const flag_line_after: u16 = 1 << 4;
const flag_line_before: u16 = 1 << 5;
const flag_lines_after: u16 = 1 << 6;
const flag_lines_before: u16 = 1 << 7;
const flag_paren_close: u16 = 1 << 8;
const flag_paren_open: u16 = 1 << 9;
const flag_softens: u16 = 1 << 10;
const flag_tight: u16 = 1 << 11;
const flag_verbatim: u16 = 1 << 12;
const flag_wrap_close: u16 = 1 << 13;
const flag_wrap_open: u16 = 1 << 14;
const argument_length_max: u32 = 22;
const empty_run_max: u32 = 1 << 6;
const head_length_max: u32 = 4;
const indent_width: u32 = 4;
const key_length_max: u32 = 7;
const loop_clause_max: u32 = 3;
const nest_depth_max: u32 = 1 << 12;
const cast_words = [_][]const u8{ "as", "satisfies" };
const restricted_after = [_][]const u8{ "!", "++", "--", "=>", "as", "is", "satisfies" };

const restricted_before = [_][]const u8{
    "abstract",
    "async",
    "break",
    "continue",
    "return",
    "throw",
    "yield",
};

pub fn placed(input: *const Input, stream: *Terminators, out: *Buffer) error{Overflow}!bool {
    assert(input.source.len < none);
    assert(input.tokens.len < none);

    const spaced = tags_spaced(input);
    const placeable = spaced or commented(input.tokens);
    if (!placeable) return false;

    try reset(stream, @intCast(input.tokens.len));

    const pass: Pass = .{
        .anchors = stream.fresh.slice(),
        .breaks = stream.suppressed.slice(),
        .flags = stream.marks.slice(),
        .line_width = input.line_width,
        .nodes = input.tree.slice(),
        .source = input.source,
        .tokens = input.tokens,
    };

    parens_marked(&pass);
    breaks_counted(&pass);
    verbatim_marked(&pass, input.tree);

    const moved = seated(&pass);
    const rewrites = moved or spaced;
    if (!rewrites) return false;

    claimed(&pass);
    pairs_tightened(&pass);
    linked(&pass, &.{ .firsts = stream.nests.slice(), .nexts = stream.origins.slice() });

    runs_joined(&pass, &.{
        .firsts = stream.nests.const_slice(),
        .nexts = stream.origins.const_slice(),
    });

    out.clear();

    var writer: Writer = .{
        .firsts = stream.nests.const_slice(),
        .nexts = stream.origins.const_slice(),
        .out = out,
        .pass = &pass,
        .pushed = 0,
    };

    try rewritten(&writer);

    assert(out.count() > 0);
    assert(writer.pushed == anchored(&pass));

    return true;
}

pub fn digest(input: *const Input) u64 {
    assert(input.source.len < none);
    assert(input.tokens.len < none);

    var hash: std.hash.Wyhash = .init(0);

    for (input.tokens) |token| {
        if (token.length == 0) continue;
        if (token.kind == .comment) continue;
        if (token.is_punctuation(.paren_open)) continue;
        if (token.is_punctuation(.paren_close)) continue;

        const text = token.text(input.source);

        if (tag_spaced(token, input.source)) {
            hash.update(&.{ text[0], text[text.len - 1] });
        } else {
            hash.update(text);
        }

        hash.update(&.{0});
    }

    for (input.tree.slice()) |*node| {
        const wraps = switch (node.kind) {
            .formal_parameters, .required_parameter => true,
            else => parenthesized(node.kind),
        };

        if (!wraps) hash.update(std.mem.asBytes(&node.kind));
    }

    return hash.final();
}

fn tags_spaced(input: *const Input) bool {
    assert(input.source.len < none);
    assert(input.tokens.len < none);

    for (input.tokens) |token| {
        if (tag_spaced(token, input.source)) return true;
    }

    return false;
}

fn tag_spaced(token: Token, source: []const u8) bool {
    assert(token.offset <= token.end());
    assert(token.end() <= source.len);

    if (token.kind != .punctuation) return false;
    if (token.length < 3) return false;

    const text = token.text(source);
    const last = text[text.len - 1];
    if (text[0] == '<') return last == '/';
    return text[0] == '/' and last == '>';
}

fn commented(tokens: []const Token) bool {
    assert(tokens.len < none);

    for (tokens) |token| {
        if (token.kind == .comment) {
            assert(token.length > 0);

            return true;
        }
    }

    return false;
}

fn anchored(pass: *const Pass) u32 {
    assert(pass.anchors.len == pass.tokens.len);

    var count: u32 = 0;

    for (pass.anchors) |anchor| {
        if (anchor != none) count += 1;
    }

    assert(count <= pass.tokens.len);

    return count;
}

fn reset(stream: *Terminators, token_count: u32) error{Overflow}!void {
    assert(token_count < none);

    stream.fresh.clear();
    stream.marks.clear();
    stream.nests.clear();
    stream.origins.clear();
    stream.suppressed.clear();

    for (0..token_count) |_| {
        try stream.fresh.pushed(none);
        try stream.marks.pushed(0);
        try stream.nests.pushed(none);
        try stream.origins.pushed(none);
        try stream.suppressed.pushed(0);
    }

    assert(stream.fresh.count() == token_count);
    assert(stream.marks.count() == token_count);
}

fn parens_marked(pass: *const Pass) void {
    assert(pass.flags.len == pass.tokens.len);
    assert(pass.anchors.len == pass.tokens.len);

    for (pass.nodes, 0..) |*node, index| {
        if (opens_broken(pass, node)) pass.flags[node.token_start] |= flag_break;
        if (soled(pass, @intCast(index))) pass.flags[node.token_start] |= flag_paren_open;
        if (!paren_removed(pass, @intCast(index))) continue;

        const close = node.token_end - 1;

        assert(node.token_start < close);

        pass.flags[node.token_start] |= flag_paren_open;
        pass.flags[close] |= flag_paren_close;
    }
}

fn verbatim_marked(pass: *const Pass, tree: *const Tree) void {
    assert(pass.flags.len == pass.tokens.len);
    assert(pass.nodes.len == tree.slice().len);

    var last: u32 = 0;

    for (0..pass.tokens.len) |index| {
        const position: u32 = @intCast(index);
        if (position < last) continue;

        const range = suppress.ranged(Kind, tree, &.{
            .position = position,
            .source = pass.source,
            .tokens = pass.tokens,
        }) orelse continue;

        assert(range.last >= range.first);

        for (range.first..range.last + 1) |held| {
            pass.flags[held] |= flag_verbatim;
        }

        last = @max(last, range.last + 1);
    }
}

fn opens_broken(pass: *const Pass, node: *const Tree.Node) bool {
    assert(node.token_start <= node.token_end);
    assert(node.token_end <= pass.tokens.len);

    const filled = node.token_end - node.token_start > 2;

    return switch (node.kind) {
        .array, .array_pattern => filled and array_broken(pass, node),
        .class_body, .enum_body, .interface_body, .statement_block => filled,
        .object, .object_type => filled and object_broken(pass, node),
        .switch_body => true,
        else => false,
    };
}

fn array_broken(pass: *const Pass, node: *const Tree.Node) bool {
    assert(node.token_start + 2 < node.token_end);
    assert(node.token_end <= pass.tokens.len);

    var child = node.child_first;
    var scan = node.token_start + 1;

    for (0..pass.nodes.len) |_| {
        const last = child == none;
        const stop = if (last) node.token_end - 1 else pass.nodes[child].token_start;

        for (scan..stop) |index| {
            if (comment_stands(pass, @intCast(index))) return true;
        }

        if (last) return false;

        scan = pass.nodes[child].token_end;
        child = pass.nodes[child].sibling_next;
    }

    return false;
}

fn object_broken(pass: *const Pass, node: *const Tree.Node) bool {
    assert(node.token_start + 2 < node.token_end);
    assert(pass.tokens[node.token_start].length > 0);

    for (node.token_start..node.token_end - 1) |index| {
        if (lines_after(pass, @intCast(index)) > 0) return true;
        if (pass.tokens[index + 1].kind != .comment) return false;
    }

    return false;
}

fn paren_removed(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);

    const node = &pass.nodes[index];
    if (!parenthesized(node.kind)) return false;
    if (node.parent == none) return false;
    if (node.child_first == none) return false;
    if (head_paren(pass, index)) return false;

    assert(pass.tokens[node.token_start].is_punctuation(.paren_open));

    if (cast.leads(pass.source, pass.tokens, node.token_start)) return false;

    const above = pass.nodes[node.parent].kind;
    return above != .template_substitution and above != .decorator;
}

fn soled(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);
    assert(pass.nodes.len < none);

    const node = &pass.nodes[index];

    const united = switch (node.kind) {
        .intersection_type, .union_type => true,
        else => false,
    };

    if (!united) return false;
    if (node.parent == none) return false;
    if (node.child_first == none) return false;

    const child = &pass.nodes[node.child_first];
    if (child.sibling_next != none) return false;
    if (child.token_start == node.token_start) return false;

    const above = &pass.nodes[node.parent];
    const leads = above.kind == node.kind and above.child_first == index;
    return !leads;
}

fn parenthesized(kind: Kind) bool {
    return kind == .parenthesized_expression or kind == .parenthesized_type;
}

fn head_paren(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);

    const node = &pass.nodes[index];
    if (node.kind != .parenthesized_expression) return false;
    if (node.parent == none) return false;

    const above = &pass.nodes[node.parent];
    const leads = above.child_first == index;

    assert(node.parent < index);

    return switch (above.kind) {
        .do_statement => node.sibling_next == none,
        .if_statement, .switch_statement, .while_statement, .with_statement => leads,
        else => false,
    };
}

fn breaks_counted(pass: *const Pass) void {
    assert(pass.breaks.len == pass.tokens.len);
    assert(pass.flags.len == pass.tokens.len);

    var count: u32 = 0;

    for (pass.tokens, pass.flags, pass.breaks) |token, flags, *held| {
        const forced = flags & flag_break != 0 or token_broken(pass, token);

        count += @intFromBool(forced);
        held.* = count;
    }

    assert(count <= pass.tokens.len);
}

fn token_broken(pass: *const Pass, token: Token) bool {
    assert(token.end() <= pass.source.len);
    assert(token.offset <= token.end());

    const text = token.text(pass.source);
    const lined = std.mem.findScalar(u8, text, '\n') != null;

    return switch (token.kind) {
        .comment => lined or std.mem.startsWith(u8, text, "//"),
        .string => lined and !tagged_text(pass, token),
        else => false,
    };
}

fn comment_stands(pass: *const Pass, index: u32) bool {
    assert(index > 0);
    assert(index < pass.tokens.len);

    if (pass.tokens[index].kind != .comment) return false;
    if (lines_after(pass, index - 1) == 0) return false;
    return lines_after(pass, index) > 0;
}

fn tagged_text(pass: *const Pass, token: Token) bool {
    assert(token.length > 0);
    assert(token.end() <= pass.source.len);

    if (token.end() == pass.source.len) return false;

    const next = pass.source[token.end()];
    return next == '<' or next == '{';
}

fn broken(pass: *const Pass, stretch: Stretch) bool {
    assert(stretch.first <= stretch.last);
    assert(stretch.last < pass.breaks.len);

    const before = if (stretch.first == 0) 0 else pass.breaks[stretch.first - 1];

    assert(before <= pass.breaks[stretch.last]);

    return pass.breaks[stretch.last] > before;
}

fn stretch_of(pass: *const Pass, index: u32) Stretch {
    assert(index < pass.nodes.len);

    const node = &pass.nodes[index];

    assert(node.token_start < node.token_end);

    return .{ .first = node.token_start, .last = node.token_end - 1 };
}

fn lines_after(pass: *const Pass, token: u32) u32 {
    assert(token < pass.tokens.len);

    if (token + 1 == pass.tokens.len) return 0;

    const from = pass.tokens[token].end();
    const to = pass.tokens[token + 1].offset;

    assert(from <= to);

    return @intCast(std.mem.countScalar(u8, pass.source[from..to], '\n'));
}

fn lines_ahead(pass: *const Pass, bounds: struct { comment: u32, stop: u32 }) u32 {
    assert(bounds.comment < bounds.stop);
    assert(bounds.stop < pass.tokens.len);

    const near = lines_after(pass, bounds.comment);
    var lines = near;

    for (bounds.comment + 1..bounds.stop) |index| {
        if (pass.tokens[index].kind == .comment) return lines;

        lines += lines_after(pass, @intCast(index));
    }

    return near;
}

fn lines_pending(pass: *const Pass, comment: *const Comment, stop: u32) u32 {
    assert(comment.token < stop);
    assert(stop < pass.tokens.len);

    var lines = comment.lines_after;

    for (comment.token + 1..stop) |index| {
        lines = lines_after(pass, @intCast(index - 1));

        if (pass.tokens[index].kind == .comment) break;
    }

    return lines;
}

fn seated(pass: *const Pass) bool {
    assert(pass.nodes.len < none);
    assert(pass.flags.len == pass.tokens.len);

    var before: u32 = none;
    var cursor: Cursor = .{ .at = 0, .child = none, .next = 0 };
    var found = false;
    var held = false;

    for (pass.tokens, 0..) |token, index| {
        if (token.length == 0) continue;

        if (token.kind == .comment) {
            held = true;

            continue;
        }

        if (pass.flags[index] & flag_paren_open != 0) continue;

        const position: u32 = @intCast(index);
        const kept = before != none and pass.flags[before] & pass.flags[index] & flag_verbatim != 0;
        const parted = held and before != none and !kept;

        if (parted) {
            const bounds: Bounds = .{ .after = position, .before = before };

            advanced(pass, &cursor, bounds);
            found = gap_seated(pass, &cursor, bounds) or found;
        }

        before = position;
        held = false;
    }

    const trails = held and before != none;
    if (trails) return final_seated(pass, before) or found;
    return found;
}

fn final_seated(pass: *const Pass, before: u32) bool {
    assert(pass.nodes.len > 0);
    assert(before < pass.tokens.len);

    const last: u32 = @intCast(pass.nodes.len - 1);
    if (last == 0) return false;
    if (!emptied(pass, last)) return false;
    if (pass.nodes[last].parent != 0) return false;

    const anchor = emptied_anchor(pass, .{ .before = before, .empty = last }) orelse return false;
    var found = false;

    for (before + 1..pass.tokens.len) |index| {
        const position: u32 = @intCast(index);
        if (pass.tokens[index].kind != .comment) continue;
        if (lines_after(pass, position - 1) > 0) break;

        const comment: Comment = .{
            .lined = token_lined(pass, position),
            .lines_after = 0,
            .lines_before = 0,
            .position = .end_of_line,
            .token = position,
        };

        recorded(pass, &comment, &seat_after(anchor, &comment));
        found = true;
    }

    return found;
}

fn advanced(pass: *const Pass, cursor: *Cursor, bounds: Bounds) void {
    assert(bounds.before < bounds.after);
    assert(cursor.at < pass.nodes.len);

    const nodes = pass.nodes;
    const from = cursor.next;

    for (from..nodes.len) |index| {
        if (nodes[index].token_start > bounds.before) break;

        cursor.next = @intCast(index + 1);
    }

    if (cursor.next > from) {
        cursor.at = cursor.next - 1;
        cursor.child = none;
    }

    for (0..nodes.len) |_| {
        const node = &nodes[cursor.at];
        if (node.token_end > bounds.after) break;
        if (node.parent == none) break;

        cursor.child = cursor.at;
        cursor.at = node.parent;
    }

    assert(cursor.at < cursor.next);
}

fn gap_seated(pass: *const Pass, cursor: *const Cursor, bounds: Bounds) bool {
    assert(bounds.before < bounds.after);
    assert(cursor.at < pass.nodes.len);

    const gap = gap_of(pass, cursor, bounds);
    const lines = gap_lines(pass, bounds);
    var lines_seen: u32 = 0;
    var stayed = false;

    for (bounds.before + 1..bounds.after) |index| {
        const token = pass.tokens[index];
        const position: u32 = @intCast(index);
        const lines_before = lines_after(pass, position - 1);

        lines_seen += lines_before;

        if (token.kind != .comment) continue;

        const comment: Comment = .{
            .lined = std.mem.startsWith(u8, token.text(pass.source), "//"),
            .lines_after = lines_ahead(pass, .{ .comment = position, .stop = bounds.after }),
            .lines_before = lines_before,
            .position = position_of(.{ .lines = lines, .lines_seen = lines_seen }),
            .token = position,
        };

        const wanted = if (casting(pass, bounds, position))
            null
        else
            seat_wanted(pass, &gap, &comment);

        const seat = if (wanted) |found| guarded(pass, &comment, &found) else null;
        var held = seat orelse stays(pass, &comment);
        const below = stayed and !held.after;

        if (below) held.lines_before = lines_before;

        recorded(pass, &comment, &held);

        stayed = seat == null;
    }

    ordered(pass, bounds);
    run_settled(pass, bounds);
    run_softened(pass, bounds);
    run_dangled(pass, bounds);

    var moves = false;

    for (bounds.before + 1..bounds.after) |index| {
        if (pass.tokens[index].kind != .comment) continue;
        if (!in_place(pass, @intCast(index))) moves = true;
    }

    if (moves) {
        tightened(pass, cursor, bounds);
    } else {
        released(pass, bounds);
    }

    return shut_tightened(pass, bounds) or moves;
}

fn shut_tightened(pass: *const Pass, bounds: Bounds) bool {
    assert(bounds.before < bounds.after);
    assert(bounds.after < pass.tokens.len);

    const first = bounds.before + 1;
    if (pass.tokens[first].kind != .comment) return false;

    const flags = pass.flags[first];
    const trails = flags & flag_after != 0 and flags & flag_line_before == 0;
    if (!trails) return false;

    var parted = false;
    var scan = bounds.before;

    for (0..bounds.before) |_| {
        if (pass.flags[scan] & flag_paren_close == 0) break;

        pass.flags[scan] |= flag_tight;
        scan -= 1;
        parted = parted or lines_after(pass, scan) > 0;
    }

    return parted;
}

fn pairs_tightened(pass: *const Pass) void {
    assert(pass.flags.len == pass.tokens.len);
    assert(pass.nodes.len < none);

    for (pass.nodes) |*node| {
        if (!parenthesized(node.kind)) continue;
        if (pass.flags[node.token_end - 1] & flag_tight == 0) continue;

        pass.flags[node.token_start] |= flag_tight;
    }
}

fn ordered(pass: *const Pass, bounds: Bounds) void {
    assert(bounds.before < bounds.after);
    assert(bounds.after < pass.tokens.len);

    const side = flag_after | flag_inside;
    var first: u32 = none;
    var index = bounds.after;

    for (bounds.before + 1..bounds.after) |_| {
        index -= 1;

        if (pass.tokens[index].kind != .comment) continue;
        if (pass.flags[index] & flag_beyond != 0) continue;

        const passes = first != none and placed_at(pass, first) < placed_at(pass, index);

        if (passes) {
            pass.anchors[index] = pass.anchors[first];
            pass.flags[index] = (pass.flags[index] & ~side) | (pass.flags[first] & side);
        } else {
            first = index;
        }
    }

    assert(index == bounds.before + 1);
}

fn placed_at(pass: *const Pass, comment: u32) u64 {
    assert(comment < pass.tokens.len);
    assert(pass.anchors[comment] < pass.tokens.len);

    const flags = pass.flags[comment];
    const leads = flags & flag_after == 0;
    const inside = flags & flag_inside != 0;
    const rank: u64 = if (leads) 0 else if (inside) 1 else 2;
    const place = @as(u64, pass.anchors[comment]) * 3 + rank;

    assert(@divFloor(place, 3) == pass.anchors[comment]);

    return place;
}

fn run_settled(pass: *const Pass, bounds: Bounds) void {
    assert(bounds.before < bounds.after);
    assert(bounds.after < pass.tokens.len);

    var first: u32 = none;

    for (bounds.before + 1..bounds.after) |index| {
        if (pass.tokens[index].kind != .comment) continue;

        const flags = pass.flags[index];
        if (flags & (flag_after | flag_breaks) != flag_breaks) continue;

        const joined = first != none and pass.anchors[first] == pass.anchors[index];

        if (!joined) first = @intCast(index);

        assert(first <= index);

        if (flags & flag_line_after != 0) pass.flags[first] |= flag_line_before;
    }
}

fn run_softened(pass: *const Pass, bounds: Bounds) void {
    assert(bounds.before < bounds.after);
    assert(bounds.after < pass.tokens.len);

    var first: u32 = none;
    var held: u32 = none;

    for (bounds.before + 1..bounds.after) |index| {
        if (pass.tokens[index].kind != .comment) continue;

        const flags = pass.flags[index];
        const joined = first != none and pass.anchors[first] == pass.anchors[index];
        const parted = !joined or pass.flags[first] & flag_line_before != 0;
        const breaks = held != none and parted;

        if (breaks) pass.flags[held] |= flag_line_after;
        if (!joined) first = @intCast(index);

        held = if (flags & flag_softens == 0) none else @intCast(index);
    }

    if (held != none) pass.flags[held] |= flag_line_after;
}

fn run_dangled(pass: *const Pass, bounds: Bounds) void {
    assert(bounds.before < bounds.after);
    assert(bounds.after < pass.tokens.len);

    if (!bracketed_pair(pass, bounds)) return;

    var first: u32 = none;
    var last: u32 = none;

    for (bounds.before + 1..bounds.after) |position| {
        const index: u32 = @intCast(position);
        if (pass.tokens[index].kind != .comment) continue;

        const parts = last != none and !nestled(pass, index);

        if (parts) pass.flags[index] |= flag_line_before;
        if (first == none) first = index;

        last = index;
    }

    const single = first == last;
    if (single) return;

    pass.flags[first] |= flag_line_before;
    pass.flags[last] |= flag_line_after;
}

fn bracketed_pair(pass: *const Pass, bounds: Bounds) bool {
    assert(bounds.before < bounds.after);
    assert(bounds.after < pass.tokens.len);

    const open = pass.tokens[bounds.before];
    const close = pass.tokens[bounds.after];

    if (open.kind == .block_start) return close.kind == .block_end;
    if (open.is_punctuation(.paren_open)) return close.is_punctuation(.paren_close);
    if (open.is_punctuation(.bracket_open)) return close.is_punctuation(.bracket_close);
    return false;
}

fn position_of(options: struct { lines: u32, lines_seen: u32 }) Position {
    if (options.lines_seen > 0) return .own_line;
    if (options.lines > 0) return .end_of_line;
    return .same_line;
}

fn released(pass: *const Pass, bounds: Bounds) void {
    assert(bounds.before < bounds.after);
    assert(bounds.after < pass.tokens.len);

    for (bounds.before + 1..bounds.after) |index| {
        pass.anchors[index] = none;
    }
}

fn tightened(pass: *const Pass, cursor: *const Cursor, bounds: Bounds) void {
    assert(bounds.before < bounds.after);
    assert(cursor.next <= pass.nodes.len);

    for (cursor.next..pass.nodes.len) |index| {
        const node = &pass.nodes[index];
        if (node.token_start >= bounds.after) break;
        if (pass.flags[node.token_start] & flag_paren_open == 0) continue;
        if (!parenthesized(node.kind)) continue;

        pass.flags[node.token_start] |= flag_tight;
        pass.flags[node.token_end - 1] |= flag_tight;
    }
}

fn guarded(pass: *const Pass, comment: *const Comment, seat: *const Seat) ?Seat {
    assert(seat.anchor < pass.tokens.len);
    assert(comment.token < pass.tokens.len);

    const wrapped = !seat.after and pass.flags[seat.anchor] & flag_wrap_open != 0;
    const first = !seat.after and seat.anchor == 0;
    const settled = first or seat.inside or wrapped;
    if (settled) return seat.*;

    const before = if (seat.after) seat.anchor else coded_before(pass, seat.anchor);
    const follows = seat.after and seat.anchor + 1 < pass.tokens.len;
    const after = if (follows) coded_after(pass, seat.anchor) else seat.anchor;

    const operand = walk.ends_operand(pass.tokens[before].kind) or
        pass.tokens[before].kind == .block_end or pass.tokens[before].kind == .keyword;

    const restricted = worded(pass, before, &restricted_before) or
        (operand and worded(pass, after, &restricted_after));

    if (!restricted) return seat.*;

    const text = pass.tokens[comment.token].text(pass.source);
    if (std.mem.findScalar(u8, text, '\n') != null) return null;

    const joined = !seat.breaks and seat.lines_after + seat.lines_before == 0;
    if (joined) return seat.*;
    if (comment.lined) return null;

    var held = seat.*;

    held.breaks = false;
    held.lines_after = 0;
    held.lines_before = 0;

    return held;
}

fn worded(pass: *const Pass, token: u32, words: []const []const u8) bool {
    assert(token < pass.tokens.len);
    assert(words.len > 0);

    const held = pass.tokens[token];
    if (held.kind == .string) return false;

    for (words) |word| {
        if (std.mem.eql(u8, held.text(pass.source), word)) return true;
    }

    return false;
}

fn stays(pass: *const Pass, comment: *const Comment) Seat {
    assert(comment.token > 0);
    assert(comment.token < pass.tokens.len);

    return .{
        .after = true,
        .anchor = coded_before(pass, comment.token),
        .breaks = false,
        .inside = true,
        .lines_after = comment.lines_after,
        .lines_before = comment.lines_before,
        .softens = false,
    };
}

fn paren_parted(pass: *const Pass, open: u32) bool {
    assert(open < pass.tokens.len);
    assert(pass.tokens[open].length > 0);

    for (open..pass.tokens.len) |index| {
        if (pass.flags[index] & flag_paren_open == 0) return false;
        if (lines_after(pass, @intCast(index)) > 0) return true;
    }

    return false;
}

fn in_place(pass: *const Pass, token: u32) bool {
    assert(token < pass.tokens.len);
    assert(pass.anchors[token] != token);

    const flags = pass.flags[token];

    const near = if (flags & flag_after == 0)
        coded_after(pass, token)
    else
        coded_before(pass, token);

    if (near != pass.anchors[token]) return false;

    const closes = flags & flag_after != 0 and flags & flag_inside != 0;
    const opens = flags & flag_after == 0;
    const closed = closes and pass.flags[near] & flag_wrap_close != 0;
    const opened = opens and pass.flags[near] & flag_wrap_open != 0;
    if (closed) return false;
    if (opened) return false;

    const joined = flags & (flag_after | flag_line_after) == 0;
    const parted = joined and paren_parted(pass, near);
    if (parted) return false;
    if (!joins(pass, token)) {
        if ((flags & flag_line_before != 0) != (lines_after(pass, token - 1) > 0)) return false;
    }

    const lined = std.mem.startsWith(u8, pass.tokens[token].text(pass.source), "//");
    if (lined) return true;
    return (flags & flag_line_after != 0) == (lines_after(pass, token) > 0);
}

fn joins(pass: *const Pass, token: u32) bool {
    assert(token > 0);
    assert(token < pass.tokens.len);

    const above = pass.tokens[token - 1];
    if (above.kind != .comment) return false;
    if ((pass.flags[token] | pass.flags[token - 1]) & flag_after != 0) return false;
    return pass.anchors[token - 1] == pass.anchors[token];
}

fn coded_next(pass: *const Pass, token: u32) ?u32 {
    assert(token < pass.tokens.len);

    if (token + 1 == pass.tokens.len) return null;

    const next = coded_after(pass, token);

    assert(next > token);

    return next;
}

fn coded_before(pass: *const Pass, token: u32) u32 {
    assert(token > 0);
    assert(token < pass.tokens.len);

    var scan = token;

    for (0..token) |_| {
        scan -= 1;

        if (coding(pass.tokens[scan])) break;
    }

    assert(scan < token);

    return scan;
}

fn coded_after(pass: *const Pass, token: u32) u32 {
    assert(token + 1 < pass.tokens.len);
    assert(pass.tokens[token].length > 0);

    for (token + 1..pass.tokens.len) |scan| {
        if (coding(pass.tokens[scan])) return @intCast(scan);
    }

    return token + 1;
}

fn coding(token: Token) bool {
    if (token.length == 0) return false;
    return token.kind != .comment;
}

fn gap_lines(pass: *const Pass, bounds: Bounds) u32 {
    assert(bounds.before < bounds.after);
    assert(bounds.after < pass.tokens.len);

    var held: u32 = 0;
    var lines: u32 = 0;
    var paren_seen = false;

    for (bounds.before..bounds.after) |index| {
        const found = lines_after(pass, @intCast(index));
        const inner = index > bounds.before;
        const paren = inner and pass.flags[index] & flag_paren_open != 0;
        const comment_starts = inner and pass.tokens[index].kind == .comment;

        if (comment_starts) {
            lines += held;
            held = 0;
            paren_seen = false;
        }

        if (paren) paren_seen = true;

        if (paren_seen) {
            held += found;
        } else {
            lines += found;
        }
    }

    assert(held + lines <= pass.tokens[bounds.after].offset - pass.tokens[bounds.before].offset);

    return lines;
}

fn casting(pass: *const Pass, bounds: Bounds, position: u32) bool {
    assert(bounds.before < position);
    assert(position < bounds.after);

    if (!pass.tokens[bounds.after].is_punctuation(.paren_open)) return false;
    return cast.commented(pass.tokens[position].text(pass.source));
}

fn gap_of(pass: *const Pass, cursor: *const Cursor, bounds: Bounds) Gap {
    assert(bounds.before < bounds.after);
    assert(cursor.at < cursor.next);

    const nodes = pass.nodes;
    const follows = cursor.next < nodes.len and nodes[cursor.next].parent == cursor.at;
    var enclosing = cursor.at;
    var following = if (follows) cursor.next else none;
    var preceding = cursor.child;

    const bodied = switch (nodes[enclosing].kind) {
        .class_body, .enum_body, .interface_body, .switch_body => true,
        else => false,
    };

    for (0..nest_depth_max) |_| {
        if (!transparent(pass, enclosing)) break;
        if (preceding == none) preceding = sibling_before(pass, enclosing);
        if (following == none) following = nodes[enclosing].sibling_next;

        enclosing = nodes[enclosing].parent;
    }

    return .{
        .after = bounds.after,
        .before = bounds.before,
        .bodied = bodied,
        .enclosing = enclosing,
        .following = following_of(pass, following),
        .preceding = preceding_of(pass, preceding),
    };
}

fn transparent(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);

    const node = &pass.nodes[index];
    if (node.parent == none) return false;

    return switch (node.kind) {
        .class_body, .enum_body, .interface_body, .switch_body => true,
        .formal_parameters => setting(pass, index),
        .parenthesized_expression => head_paren(pass, index),
        else => false,
    };
}

fn setting(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);
    assert(pass.nodes[index].kind == .formal_parameters);

    const name = sibling_before(pass, index);
    if (name == none) return false;

    const head = pass.nodes[name].token_start;
    if (head == 0) return false;
    return worded(pass, head - 1, &.{"set"});
}

fn following_of(pass: *const Pass, index: u32) u32 {
    assert(index == none or index < pass.nodes.len);

    var held = index;

    for (0..nest_depth_max) |_| {
        if (held == none) return none;

        const node = &pass.nodes[held];
        const skipped = node.kind == .optional_chain or transparent(pass, held);
        if (!skipped) return held;

        held = if (node.child_first == none) node.sibling_next else node.child_first;
    }

    return none;
}

fn preceding_of(pass: *const Pass, index: u32) u32 {
    assert(index == none or index < pass.nodes.len);

    var held = index;

    for (0..nest_depth_max) |_| {
        if (held == none) return none;

        const node = &pass.nodes[held];
        const lists = node.kind == .formal_parameters and setting(pass, held);

        if (node.kind == .optional_chain) {
            held = sibling_before(pass, held);
        } else if (lists) {
            held = child_last(pass, held);
        } else if (head_paren(pass, held)) {
            held = node.child_first;
        } else {
            return held;
        }
    }

    return none;
}

fn sibling_before(pass: *const Pass, index: u32) u32 {
    assert(index < pass.nodes.len);

    const parent = pass.nodes[index].parent;
    if (parent == none) return none;

    assert(parent < index);

    var at = index - 1;

    for (0..index) |_| {
        if (at == parent) return none;

        assert(at > parent);

        if (pass.nodes[at].parent == parent) return at;

        at = pass.nodes[at].parent;
    }

    return none;
}

fn core(pass: *const Pass, index: u32) u32 {
    assert(index < pass.nodes.len);

    var held = index;

    for (0..nest_depth_max) |_| {
        const node = &pass.nodes[held];
        if (pass.flags[node.token_start] & flag_paren_open == 0) break;

        const wraps = parenthesized(node.kind) or soled(pass, held);
        if (!wraps) break;

        held = node.child_first;
    }

    assert(held < pass.nodes.len);

    return held;
}

fn core_kind(pass: *const Pass, index: u32) Kind {
    assert(index < pass.nodes.len);

    const kind = pass.nodes[core(pass, index)].kind;

    assert(kind != .program);

    return kind;
}

fn child_last(pass: *const Pass, index: u32) u32 {
    assert(index < pass.nodes.len);

    var held = pass.nodes[index].child_first;

    for (0..pass.nodes.len) |_| {
        if (held == none) return none;

        const next = pass.nodes[held].sibling_next;
        if (next == none) return held;

        held = next;
    }

    return none;
}

fn recorded(pass: *const Pass, comment: *const Comment, seat: *const Seat) void {
    assert(comment.token < pass.tokens.len);
    assert(seat.anchor < pass.tokens.len);
    assert(seat.anchor != comment.token);

    var flags: u16 = 0;

    if (seat.after) flags |= flag_after;
    if (seat.breaks) flags |= flag_breaks;
    if (seat.inside) flags |= flag_inside;
    if (seat.lines_after > 0) flags |= flag_line_after;
    if (seat.lines_after > 1) flags |= flag_lines_after;
    if (seat.lines_before > 0) flags |= flag_line_before;
    if (seat.lines_before > 1) flags |= flag_lines_before;
    if (seat.softens) flags |= flag_softens;

    const beyond = comment.lined and seat.after and !seat.inside and
        seat.anchor > comment.token;

    if (beyond) flags |= flag_beyond;

    pass.anchors[comment.token] = seat.anchor;
    pass.flags[comment.token] = flags;
}

fn claimed(pass: *const Pass) void {
    assert(pass.anchors.len == pass.tokens.len);
    assert(pass.flags.len == pass.tokens.len);

    for (pass.tokens, 0..) |token, index| {
        if (token.kind != .comment) continue;
        if (pass.anchors[index] == none) continue;

        const anchor = pass.anchors[index];
        const side = pass.flags[index] & flag_after;
        var scan = anchor;

        for (0..pass.tokens.len) |_| {
            const first = side == 0 and scan == 0;
            if (first) break;

            scan = if (side == 0) scan - 1 else scan + 1;

            if (scan == pass.tokens.len) break;
            if (pass.tokens[scan].kind != .comment) break;
            if (pass.anchors[scan] != none) break;

            const flags = pass.flags[scan];
            const parted = side != 0 and flags & flag_line_before != 0;
            const sided = flags & flag_after == side and !parted;
            if (!sided) break;

            pass.anchors[scan] = anchor;
        }
    }
}

fn linked(pass: *const Pass, options: *const struct { firsts: []u32, nexts: []u32 }) void {
    assert(options.firsts.len == pass.tokens.len);
    assert(options.nexts.len == pass.tokens.len);

    var index: u32 = @intCast(pass.tokens.len);

    for (0..pass.tokens.len) |_| {
        index -= 1;

        const anchor = pass.anchors[index];
        if (anchor == none) continue;

        options.nexts[index] = options.firsts[anchor];
        options.firsts[anchor] = index;
    }

    assert(index == 0);
}

fn runs_joined(
    pass: *const Pass,
    options: *const struct { firsts: []const u32, nexts: []const u32 },
) void {
    assert(options.firsts.len == pass.tokens.len);
    assert(options.nexts.len == pass.tokens.len);

    for (options.firsts) |first| {
        var above: u32 = none;
        var head: u32 = none;
        var held = first;

        for (0..pass.tokens.len) |_| {
            if (held == none) break;

            if (pass.flags[held] & flag_after == 0) {
                if (head == none) head = held else line_raised(pass, .{
                    .above = above,
                    .comment = held,
                    .head = head,
                });

                above = held;
            }

            held = options.nexts[held];
        }

        assert(held == none);
    }
}

fn line_raised(
    pass: *const Pass,
    run: struct { above: u32, comment: u32, head: u32 },
) void {
    assert(run.head <= run.above);
    assert(run.above < run.comment);

    if (pass.flags[run.comment] & flag_line_before == 0) return;
    if (pass.flags[run.above] & flag_line_after != 0) return;

    pass.flags[run.comment] &= ~flag_line_before;
    pass.flags[run.head] |= flag_line_before;
}

fn punctuated(pass: *const Pass, token: u32, text: []const u8) bool {
    assert(token < pass.tokens.len);
    assert(text.len > 0);

    return worded(pass, token, &.{text});
}

fn seat_wanted(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    const held = seat_of(pass, gap, comment) orelse seat_shut(pass, gap, comment);
    const stands = gap_lines(pass, .{ .after = comment.token, .before = gap.before }) > 0;
    const parts = stands or closed_parted(pass, gap, comment);
    if (!parts) return held orelse seat_abutted(pass, gap, comment);

    var next = gap.after;

    if (held) |seat| {
        if (!seat.after) return held;

        const beyond = coded_next(pass, seat.anchor) orelse return held;
        if (seat.anchor >= gap.after) next = beyond;
    }

    return seat_returned(pass, gap, comment, next) orelse held;
}

fn seat_abutted(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (comment.lines_after == 0) return null;
    if (pass.flags[gap.after] & flag_paren_close == 0) return null;

    const word = coded_next(pass, gap.after) orelse return null;
    if (!punctuated(pass, word, "extends")) return null;

    var held = stays(pass, comment);

    held.lines_after = 0;

    return held;
}

fn seat_returned(
    pass: *const Pass,
    gap: *const Gap,
    comment: *const Comment,
    next: u32,
) ?Seat {
    assert(comment.token < gap.after);
    assert(next >= gap.after);

    if (pass.flags[gap.after] & flag_paren_close == 0) return null;

    var arrow = next;

    for (0..nest_depth_max) |_| {
        if (pass.flags[arrow] & flag_paren_close == 0) break;

        arrow = coded_next(pass, arrow) orelse return null;
    }

    if (pass.tokens[arrow].kind == .block_start) {
        const stands = gap_lines(pass, .{ .after = comment.token, .before = gap.before }) > 0;
        const bodied = stands or comment.lined;

        return if (bodied) seat_after(arrow, comment) else null;
    }

    if (punctuated(pass, arrow, "extends")) return seat_extended(pass, gap, comment, arrow);

    if (punctuated(pass, arrow, "=")) {
        if (comment.position == .own_line) return seat_after(arrow, comment);
    }

    if (!punctuated(pass, arrow, "=>")) return null;

    var held = gap.enclosing;

    for (0..nest_depth_max) |_| {
        if (pass.nodes[held].kind == .arrow_function) break;
        if (pass.nodes[held].parent == none) return null;

        held = pass.nodes[held].parent;
    }

    const body = child_last(pass, held);
    if (body == none) return null;
    if (pass.nodes[body].token_start <= arrow) return null;

    const node = &pass.nodes[body];
    const filled = node.kind == .statement_block and node.child_first != none;
    return seat_after(if (filled) node.token_start else node.token_end - 1, comment);
}

fn seat_extended(
    pass: *const Pass,
    gap: *const Gap,
    comment: *const Comment,
    word: u32,
) Seat {
    assert(comment.token < word);
    assert(punctuated(pass, word, "extends"));

    var held = gap.enclosing;

    for (0..nest_depth_max) |_| {
        const node = &pass.nodes[held];

        if (node.kind == .conditional_type) {
            const wanted = pass.nodes[node.child_first].sibling_next;

            const near = wanted != none and
                coded_before(pass, pass.nodes[wanted].token_start) == word;

            if (near) return seat_constrained(pass, comment, held);
        }

        if (node.parent == none) break;

        held = node.parent;
    }

    return seat_after(word, comment);
}

fn seat_constrained(pass: *const Pass, comment: *const Comment, index: u32) Seat {
    assert(pass.nodes[index].kind == .conditional_type);
    assert(pass.nodes[index].child_first != none);

    const wanted = pass.nodes[pass.nodes[index].child_first].sibling_next;

    assert(wanted != none);

    const last = pass.nodes[wanted].token_end - 1;
    const branch = pass.nodes[wanted].sibling_next;
    const settled = seat_after(last, comment);

    if (branch == none) return settled;
    if (comment.position != .own_line) return settled;

    const gap: Gap = .{
        .after = coded_after(pass, last),
        .before = last,
        .bodied = false,
        .enclosing = index,
        .following = branch,
        .preceding = wanted,
    };

    return seat_leading(pass, &gap, comment);
}

fn argument_led(pass: *const Pass, gap: *const Gap) bool {
    assert(gap.before < gap.after);
    assert(gap.after < pass.tokens.len);

    if (gap.following == none) return false;
    return pass.nodes[gap.following].kind == .arguments;
}

fn seat_of(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(gap.enclosing < pass.nodes.len);
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (element_owned(pass, gap)) return stays(pass, comment);
    if (seat_callee(pass, gap, comment)) |seat| return seat;

    if (pass.flags[gap.after] & flag_paren_close != 0) return seat_closed(pass, gap, comment);

    if (argument_led(pass, gap)) return seat_argued(pass, gap, comment);
    if (signature_led(pass, gap)) return seat_signed(pass, gap, comment);
    if (seat_exported(pass, gap, comment)) |seat| return seat;
    if (elemented(pass.nodes[gap.enclosing].kind)) return seat_listed(pass, gap, comment);
    if (seat_named(pass, gap, comment)) |seat| return seat;

    return switch (pass.nodes[gap.enclosing].kind) {
        .arrow_function => seat_arrow(pass, gap, comment),
        .as_expression, .satisfies_expression => seat_cast(pass, gap, comment),
        .assignment_expression,
        .augmented_assignment_expression,
        .type_alias_declaration,
        => seat_assigned(pass, gap, comment),
        .assignment_pattern,
        .optional_parameter,
        .required_parameter,
        => seat_defaulted(pass, gap, comment),
        .class_heritage,
        .extends_clause,
        .extends_type_clause,
        .implements_clause,
        => seat_heritage(pass, gap, comment),
        .computed_property_name => seat_computed(pass, gap, comment),
        .field_definition,
        .public_field_definition,
        .variable_declarator,
        => seat_declared(pass, gap, comment),
        .function_declaration,
        .function_expression,
        .generator_function,
        .generator_function_declaration,
        .internal_module,
        .module,
        => seat_functioned(pass, gap, comment),
        .import_require_clause => seat_flat(pass, gap, comment),
        .intersection_type => seat_crossed(pass, gap, comment),
        .union_type => seat_united(pass, gap, comment),
        .member_expression, .subscript_expression => seat_member(pass, gap, comment),
        .meta_property => seat_meta(pass, gap, comment),
        .pair => seat_pair(pass, gap, comment),
        .conditional_type, .ternary_expression => seat_ternary(pass, gap, comment),
        .unary_expression => seat_unary(pass, gap, comment),
        .export_specifier, .import_specifier => seat_specified(pass, gap, comment),
        .export_statement => seat_starred(pass, gap, comment),
        .import_clause => seat_imported(pass, gap, comment),
        .import_statement => seat_sourced(pass, gap, comment),
        .namespace_export, .namespace_import => seat_namespaced(pass, gap, comment),
        .index_signature, .object_type => seat_mapped(pass, gap, comment),
        .await_expression,
        .binary_expression,
        .index_type_query,
        .lookup_type,
        .new_expression,
        .spread_element,
        .switch_statement,
        .update_expression,
        => seat_default(pass, gap, comment),
        else => seat_stated(pass, gap, comment),
    };
}

fn callee_over(
    pass: *const Pass,
    gap: *const Gap,
    at: struct { arguments: u32, body: u32 },
) bool {
    assert(at.arguments < pass.nodes.len);
    assert(at.body < pass.nodes.len);

    const held = core(pass, gap.enclosing);
    const last = child_last(pass, held);
    if (last == none) return false;

    const start = pass.tokens[pass.nodes[gap.enclosing].token_start].offset;
    const operand = pass.tokens[pass.nodes[last].token_start].offset;
    const opened = pass.tokens[pass.nodes[at.arguments].token_start].offset;
    const headed = pass.tokens[pass.nodes[at.body].token_start].end();
    const ended = pass.tokens[gap.before].end();

    assert(start < operand);
    assert(operand <= ended);
    assert(opened < headed);

    const headed_columns = walk.columns(pass.source, .{ .from = opened, .to = headed });
    const whole = walk.columns(pass.source, .{ .from = start, .to = ended }) + 1;
    if (whole < pass.line_width) return whole + headed_columns > pass.line_width;
    if (pass.nodes[held].kind != .sequence_expression) return false;

    const columns = walk.columns(pass.source, .{ .from = operand, .to = ended }) + 1;
    return columns + headed_columns > pass.line_width;
}

fn seat_callee(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (!comment.lined) return null;
    if (!parenthesized(pass.nodes[gap.enclosing].kind)) return null;
    if (pass.nodes[gap.enclosing].token_end - 1 != gap.after) return null;

    const called = pass.nodes[gap.enclosing].parent;
    if (called == none) return null;
    if (pass.nodes[called].kind != .call_expression) return null;
    if (pass.nodes[called].child_first != gap.enclosing) return null;
    if (links(core_kind(pass, gap.enclosing))) return null;

    const arguments = child_last(pass, called);
    if (pass.nodes[arguments].kind != .arguments) return null;

    const last = child_last(pass, arguments);
    if (last == none) return null;

    const functioned = switch (pass.nodes[last].kind) {
        .arrow_function, .function_expression => true,
        else => false,
    };

    if (!functioned) return null;

    const body = child_last(pass, last);
    if (pass.nodes[body].kind != .statement_block) return null;
    if (pass.nodes[body].child_first == none) return null;
    if (callee_over(pass, gap, .{ .arguments = arguments, .body = body })) return null;

    var argument = pass.nodes[arguments].child_first;

    for (0..nest_depth_max) |_| {
        if (argument == last) return seat_block(pass, body, comment);

        const plain = switch (pass.nodes[argument].kind) {
            .identifier_node, .number, .string_node => true,
            else => false,
        };

        if (!plain) return null;

        argument = pass.nodes[argument].sibling_next;
    }

    return null;
}

fn seat_named(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (!comment.lined) return null;
    if (comment.position != .end_of_line) return null;
    if (gap.following == none) return null;
    if (gap.preceding == none) return null;

    const following = &pass.nodes[gap.following];
    if (following.token_start != gap.after) return null;

    const typed = following.kind == .type_parameters or following.kind == .type_arguments;
    const listed_node = typed or following.kind == .formal_parameters;
    if (!listed_node) return null;

    const last = following.token_end - 1;

    return switch (pass.nodes[gap.enclosing].kind) {
        .call_expression, .new_expression => seat_past(pass, gap.enclosing, comment),
        .function_declaration,
        .function_expression,
        .generator_function,
        .generator_function_declaration,
        .method_definition,
        => seat_bodied(pass, gap.enclosing, comment),
        .abstract_method_signature,
        .function_signature,
        .method_signature,
        => seat_past(pass, gap.enclosing, comment),
        .abstract_class_declaration,
        .class,
        .class_declaration,
        .interface_declaration,
        => if (following.sibling_next == child_last(pass, gap.enclosing))
            seat_bodied(pass, gap.enclosing, comment)
        else
            seat_after(last, comment),
        .extends_clause => seat_extends(pass, gap.enclosing, comment),
        .type_alias_declaration => seat_after(coded_after(pass, last), comment),
        else => null,
    };
}

fn seat_extends(pass: *const Pass, clause: u32, comment: *const Comment) ?Seat {
    assert(pass.nodes[clause].kind == .extends_clause);
    assert(comment.lined);

    const heritage = pass.nodes[clause].parent;
    if (heritage == none) return null;

    const follows = pass.nodes[clause].sibling_next != none or
        pass.nodes[heritage].kind != .class_heritage;

    if (follows) return seat_after(pass.nodes[clause].token_end - 1, comment);

    const outer = pass.nodes[heritage].parent;
    if (outer == none) return null;
    return seat_bodied(pass, outer, comment);
}

fn seat_bodied(pass: *const Pass, outer: u32, comment: *const Comment) ?Seat {
    assert(outer < pass.nodes.len);
    assert(comment.lined);

    const body = child_last(pass, outer);
    if (body == none) return null;

    const hollow = pass.nodes[body].token_end - pass.nodes[body].token_start == 2;
    if (hollow) return seat_past(pass, outer, comment);
    return seat_block(pass, body, comment);
}

fn elemented(kind: Kind) bool {
    return switch (kind) {
        .arguments,
        .array,
        .array_pattern,
        .formal_parameters,
        .object,
        .object_pattern,
        .tuple_type,
        .type_arguments,
        .type_parameters,
        => true,
        else => false,
    };
}

fn seat_crossed(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .intersection_type);
    assert(comment.token < gap.after);

    for ([_]u32{ gap.preceding, gap.following }) |member| {
        if (member == none) continue;
        if (pass.nodes[member].kind == .object_type) return null;
    }

    var seat = seat_default(pass, gap, comment) orelse return null;
    const stands = comment.position == .own_line and !seat.after and seat.lines_after > 0;

    if (stands) seat.lines_before = 1;

    return seat;
}

fn seat_united(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .union_type);
    assert(comment.token < gap.after);

    const kept = comment.position == .same_line or
        gap.preceding == none or
        !punctuated(pass, gap.before, "|");

    if (kept) {
        const abuts = comment.position == .own_line and !comment.lined and
            comment.lines_after == 0 and gap.preceding != none and
            punctuated(pass, gap.after, "|");

        if (!abuts) return seat_stated(pass, gap, comment);

        var held = stays(pass, comment);

        held.lines_after = 1;

        return held;
    }

    var seat = seat_after(pass.nodes[gap.preceding].token_end - 1, comment);

    if (comment.position == .own_line) seat.lines_after = @max(seat.lines_after, 1);

    return seat;
}

fn seat_pair(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .pair);
    assert(comment.token < gap.after);

    const object = pass.nodes[gap.enclosing].parent;
    if (object == none) return seat_default(pass, gap, comment);
    if (pass.nodes[object].parent == none) return seat_default(pass, gap, comment);

    const attributed = pass.nodes[pass.nodes[object].parent].kind == .import_attribute;
    if (!attributed) return seat_default(pass, gap, comment);
    if (gap.following == none) return seat_default(pass, gap, comment);
    if (comment.position != .same_line) return seat_above(pass, gap, comment);
    if (comment.lined) return seat_above(pass, gap, comment);
    return seat_near(pass.nodes[gap.following].token_start, comment);
}

fn seat_stated(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    return switch (pass.nodes[gap.enclosing].kind) {
        .program, .statement_block => seat_emptied(pass, gap, comment),
        .abstract_class_declaration,
        .class,
        .class_declaration,
        .enum_declaration,
        .interface_declaration,
        .method_definition,
        => seat_headed(pass, gap, comment),
        .catch_clause, .finally_clause, .try_statement => seat_guarded(pass, gap, comment),
        .do_statement => seat_do(pass, gap, comment),
        .for_in_statement, .for_statement => seat_loop(pass, gap, comment),
        .if_statement, .while_statement => seat_branch(pass, gap, comment),
        .labeled_statement => seat_labeled(pass, gap, comment),
        .return_statement, .throw_statement, .yield_expression => seat_jump(pass, gap, comment),
        .switch_case => seat_case(pass, gap, comment),
        .switch_default => seat_case_default(pass, gap, comment),
        .type_annotation => seat_annotated(pass, gap, comment),
        .type_assertion => seat_asserted(pass, gap, comment),
        else => null,
    };
}

fn seat_emptied(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(gap.before < comment.token);
    assert(comment.token < gap.after);

    if (comment.position == .own_line) return null;
    if (gap.preceding == none) return null;
    if (!emptied(pass, gap.preceding)) return null;

    const anchor = emptied_anchor(pass, .{
        .before = gap.before,
        .empty = gap.preceding,
    }) orelse return null;

    pass.flags[gap.after] |= flag_line_before;

    return seat_after(anchor, comment);
}

fn emptied_anchor(pass: *const Pass, options: struct { before: u32, empty: u32 }) ?u32 {
    assert(options.empty < pass.nodes.len);
    assert(options.before < pass.tokens.len);

    var stated = options.empty;

    for (0..empty_run_max) |_| {
        if (stated == none) return null;
        if (!emptied(pass, stated)) break;

        stated = sibling_before(pass, stated);
    }

    if (stated == none) return null;

    const cased = pass.nodes[pass.nodes[stated].parent].kind == .switch_case;
    const valued = cased and sibling_before(pass, stated) == none;
    if (valued) return null;

    const last = pass.nodes[stated].token_end - 1;

    assert(last <= options.before);

    if (options.before - last > empty_run_max) return null;

    for (last + 1..options.before) |index| {
        if (pass.tokens[index].kind != .comment) continue;
        if (lines_after(pass, @intCast(index - 1)) > 0) return null;
    }

    return last;
}

fn seat_case(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .switch_case);
    assert(comment.token < gap.after);

    if (seat_emptied(pass, gap, comment)) |seat| return seat;
    if (comment.position != .end_of_line) return null;

    if (comment.lined) {
        if (!case_blocked(pass, gap, comment)) return null;

        var seat = seat_near(gap.after, comment);

        seat.after = true;

        return seat;
    }

    if (gap.following == none) return null;
    if (gap.preceding == none) return null;
    if (!punctuated(pass, gap.before, ":")) return null;
    return seat_after(pass.nodes[gap.preceding].token_end - 1, comment);
}

fn case_blocked(pass: *const Pass, gap: *const Gap, comment: *const Comment) bool {
    assert(gap.before < comment.token);
    assert(comment.token < gap.after);

    if (gap.following == none) return false;
    if (comment.token + 1 != gap.after) return false;
    if (pass.nodes[gap.following].kind != .statement_block) return false;
    return pass.nodes[gap.following].token_end == pass.nodes[gap.enclosing].token_end;
}

fn seat_case_default(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .switch_default);
    assert(comment.token < gap.after);

    if (seat_emptied(pass, gap, comment)) |seat| return seat;
    if (!comment.lined) return null;
    if (!case_blocked(pass, gap, comment)) return null;
    return seat_block(pass, gap.following, comment);
}

fn commented_after(pass: *const Pass, bounds: struct { comment: u32, stop: u32 }) bool {
    assert(bounds.comment < bounds.stop);
    assert(bounds.stop < pass.tokens.len);

    for (bounds.comment + 1..bounds.stop) |index| {
        if (pass.tokens[index].kind == .comment) return true;
    }

    return false;
}

fn seat_shut(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (comment.lined) return null;
    if (comment.position != .end_of_line) return null;
    if (gap.preceding == none) return null;
    if (commented_after(pass, .{ .comment = comment.token, .stop = gap.after })) return null;

    const closer = pass.tokens[gap.after];

    const shut = switch (pass.nodes[gap.enclosing].kind) {
        .export_clause,
        .named_imports,
        .object,
        .object_pattern,
        .object_type,
        => closer.kind == .block_end,
        .sequence_expression => false,
        .type_arguments, .type_parameters => punctuated(pass, gap.after, ">"),
        else => closer.is_punctuation(.paren_close) or closer.is_punctuation(.bracket_close),
    };

    if (!shut) return null;
    return seat_after(gap.before, comment);
}

fn slot_breaks(kind: Kind) bool {
    return switch (kind) {
        .arrow_function,
        .assignment_expression,
        .augmented_assignment_expression,
        .binary_expression,
        .do_statement,
        .field_definition,
        .for_statement,
        .intersection_type,
        .pair,
        .public_field_definition,
        .switch_statement,
        .type_alias_declaration,
        .variable_declarator,
        => true,
        else => false,
    };
}

fn seat_default(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.bodied) return null;

    const follows = gap.following != none;
    const precedes = gap.preceding != none;

    if (precedes) {
        if (comment_inlined(pass, gap, comment)) {
            var held = comment.*;

            held.position = .end_of_line;

            return seat_trailing(pass, gap, &held);
        }
    }

    const trails = switch (comment.position) {
        .end_of_line => precedes,
        .own_line => precedes and !follows,
        .same_line => precedes and (!follows or trailing_near(pass, gap)),
    };

    if (trails) return seat_trailing(pass, gap, comment);
    if (!follows) return null;

    return seat_leading(pass, gap, comment);
}

fn paren_led(pass: *const Pass, gap: *const Gap, comment: *const Comment) bool {
    assert(gap.before < comment.token);
    assert(comment.token < gap.after);

    if (comment.lined) return false;
    if (gap.preceding == none) return false;
    if (comment.position != .end_of_line) return false;
    return pass.flags[gap.before + 1] & flag_paren_open != 0;
}

fn comment_inlined(pass: *const Pass, gap: *const Gap, comment: *const Comment) bool {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.following == none) return false;
    if (comment.lined) return false;
    if (comment.lines_after == 0) return false;
    if (pass.nodes[gap.enclosing].kind != .binary_expression) return false;
    if (jsx(core_kind(pass, gap.following))) return false;
    return binary_inlined(pass, gap.enclosing);
}

fn trailing_near(pass: *const Pass, gap: *const Gap) bool {
    assert(gap.preceding != none);
    assert(gap.preceding < pass.nodes.len);

    return pass.nodes[gap.preceding].token_end - 1 == gap.before;
}

fn seat_trailing(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(gap.preceding != none);
    assert(gap.preceding < pass.nodes.len);

    if (comment.lined) {
        const kind = pass.nodes[gap.enclosing].kind;

        const headed = kind == .switch_statement and
            pass.tokens[gap.before].is_punctuation(.paren_close);

        if (headed) return seat_after(pass.nodes[gap.preceding].token_end - 1, comment);
        if (kind == .pair) return seat_keyed(pass, gap, comment);

        const operated = kind == .binary_expression or kind == .intersection_type;
        const slotted = operated or value_slotted(kind);
        if (!slotted) return null;
        if (gap.following == none) return null;
        if (gap.after >= pass.nodes[gap.following].token_start) return null;

        return seat_after(gap.after, comment);
    }

    return seat_after(pass.nodes[gap.preceding].token_end - 1, comment);
}

fn seat_keyed(pass: *const Pass, gap: *const Gap, comment: *const Comment) Seat {
    assert(pass.nodes[gap.enclosing].kind == .pair);
    assert(gap.preceding != none);

    const name = &pass.nodes[gap.preceding];
    const last = name.token_end - 1;
    const columns = pass.tokens[last].end() - pass.tokens[name.token_start].offset;
    const short = columns < key_length_max;
    const carries = short or gap.following == none or value_carries(pass, gap.following);
    if (carries) return seat_after(last, comment);

    const colon = if (punctuated(pass, gap.before, ":")) gap.before else gap.after;
    return seat_after(colon, comment);
}

fn seat_after(anchor: u32, comment: *const Comment) Seat {
    assert(anchor < none);
    assert(comment.token < none);

    return .{
        .after = true,
        .anchor = anchor,
        .breaks = false,
        .inside = false,
        .lines_after = @intFromBool(comment.lined),
        .lines_before = if (comment.position == .own_line) comment.lines_before else 0,
        .softens = false,
    };
}

fn seat_leading(pass: *const Pass, gap: *const Gap, comment: *const Comment) Seat {
    assert(gap.following != none);
    assert(gap.following < pass.nodes.len);

    const kind = pass.nodes[gap.enclosing].kind;
    const framed = !slot_breaks(kind) or kind == .binary_expression;
    const tagged = jsx(core_kind(pass, gap.following));
    var held = comment.*;

    if (kind == .type_annotation) held.lines_before = 0;

    var seat = seat_before(pass, &held, .{
        .anchor = pass.nodes[gap.following].token_start,
        .breaks = tagged or slot_breaks(kind),
        .stretch = stretch_of(pass, if (framed) frame_of(pass, gap.enclosing) else gap.following),
    });

    const grouped = value_grouped(pass, gap.enclosing);

    const lined = union_parted(pass, gap, comment) or
        (comment.lines_after > 0 and annotation_membered(pass, gap.enclosing));

    if (lined) seat.lines_after = @max(seat.lines_after, 1);

    const softens = grouped or tagged;

    seat.softens = softens and seat.lines_after == 0 and comment.lines_after > 0;

    const prefixed = prefixes(kind) and !tagged;

    if (prefixed) seat.lines_after = prefix_lines(pass, gap.enclosing, comment);
    return seat;
}

fn prefixes(kind: Kind) bool {
    return kind == .await_expression or kind == .new_expression;
}

fn prefix_lines(pass: *const Pass, prefix: u32, comment: *const Comment) u32 {
    assert(prefixes(pass.nodes[prefix].kind));
    assert(comment.token < pass.tokens.len);

    if (comment.lined) return @max(comment.lines_after, 1);
    if (comment.lines_after != 1) return comment.lines_after;

    const text = pass.tokens[comment.token].text(pass.source);
    if (std.mem.findScalar(u8, text, '\n') != null) return 1;

    var held = pass.nodes[prefix].parent;

    for (0..nest_depth_max) |_| {
        if (held == none) return 0;

        const node = &pass.nodes[held];
        const passes = prefixes(node.kind) or parenthesized(node.kind);

        switch (node.kind) {
            .expression_statement, .return_statement, .throw_statement => return 1,
            else => if (!passes) return 0,
        }

        held = node.parent;
    }

    return 0;
}

fn prefix_operand(pass: *const Pass, index: u32) ?u32 {
    assert(index < pass.nodes.len);
    assert(pass.nodes.len < none);

    var held = index;

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[held].parent;
        if (parent == none) return null;
        if (prefixes(pass.nodes[parent].kind)) return held;

        const leads = pass.nodes[parent].token_start == pass.nodes[held].token_start;
        const admitted = leads or parenthesized(pass.nodes[parent].kind);
        if (!admitted) return null;

        held = parent;
    }

    return null;
}

fn annotation_membered(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);
    assert(pass.nodes.len < none);

    if (pass.nodes[index].kind != .type_annotation) return false;

    const parent = pass.nodes[index].parent;
    if (parent == none) return false;

    return switch (pass.nodes[parent].kind) {
        .property_signature, .public_field_definition => true,
        else => false,
    };
}

fn union_parted(pass: *const Pass, gap: *const Gap, comment: *const Comment) bool {
    assert(gap.following != none);
    assert(comment.token + 1 < pass.tokens.len);

    if (pass.tokens[comment.token + 1].kind == .comment) return false;
    if (pass.nodes[gap.enclosing].kind != .type_alias_declaration) return false;

    var held = core(pass, gap.following);

    for (0..nest_depth_max) |_| {
        const node = &pass.nodes[held];
        if (node.kind != .union_type) return false;
        if (node.child_first == none) return false;

        const next = pass.nodes[node.child_first].sibling_next;
        if (next == none) return false;

        for (pass.nodes[node.child_first].token_end..pass.nodes[next].token_start) |index| {
            if (token_lined(pass, @intCast(index))) return true;
        }

        held = node.child_first;
    }

    return false;
}

fn frame_of(pass: *const Pass, index: u32) u32 {
    assert(index < pass.nodes.len);
    assert(pass.nodes[index].token_start < pass.nodes[index].token_end);

    if (pass.nodes[index].kind != .type_annotation) return index;

    const owner = pass.nodes[index].parent;
    if (owner == none) return index;

    const outer = pass.nodes[owner].parent;
    const mapped = mapped_clause(pass, owner) != none;

    const fielded = switch (pass.nodes[owner].kind) {
        .field_definition, .public_field_definition => true,
        else => false,
    };

    const framed = (mapped or fielded) and outer != none;
    return if (framed) outer else index;
}

fn value_grouped(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);
    assert(pass.nodes.len < none);

    const node = &pass.nodes[index];

    switch (node.kind) {
        .field_definition,
        .public_field_definition,
        .type_alias_declaration,
        .variable_declarator,
        => return true,
        .assignment_expression, .augmented_assignment_expression => {},
        else => return false,
    }

    if (node.parent == none) return false;

    return switch (pass.nodes[node.parent].kind) {
        .assignment_expression,
        .augmented_assignment_expression,
        .expression_statement,
        .variable_declarator,
        => true,
        else => false,
    };
}

fn value_slotted(kind: Kind) bool {
    return switch (kind) {
        .assignment_expression,
        .augmented_assignment_expression,
        .field_definition,
        .pair,
        .public_field_definition,
        .type_alias_declaration,
        .variable_declarator,
        => true,
        else => false,
    };
}

fn comment_parted(pass: *const Pass, comment: *const Comment, stretch: Stretch) bool {
    assert(comment.token < pass.tokens.len);
    assert(stretch.first <= stretch.last);

    if (comment.lines_after == 0) return false;
    if (comment.lines_after > 1) return true;
    if (comment.lines_before > 0) return true;

    const text = pass.tokens[comment.token].text(pass.source);
    if (std.mem.findScalar(u8, text, '\n') != null) return true;
    return broken(pass, stretch);
}

fn seat_before(pass: *const Pass, comment: *const Comment, slot: Slot) Seat {
    assert(slot.anchor < pass.tokens.len);
    assert(slot.anchor != comment.token);

    const lines = comment.lines_after;
    const forced = comment.lined or comment_parted(pass, comment, slot.stretch);

    return .{
        .after = false,
        .anchor = slot.anchor,
        .breaks = slot.breaks,
        .inside = false,
        .lines_after = if (forced) @max(lines, 1) else 0,
        .lines_before = 0,
        .softens = false,
    };
}

fn seat_closed(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.flags[gap.after] & flag_paren_close != 0);
    assert(parenthesized(pass.nodes[gap.enclosing].kind));

    var paren = gap.enclosing;

    if (seat_closed_loop(pass, gap, comment)) |seat| return seat;

    for (0..nest_depth_max) |_| {
        if (closed_kept(pass, paren, comment)) {
            if (paren == gap.enclosing) return null;
            return seat_after(coded_before(pass, pass.nodes[paren].token_end - 1), comment);
        }

        paren = closed_outer(pass, paren) orelse break;
    }

    const last = if (comment.lined)
        closed_last(pass, comment, paren)
    else
        closed_run(pass, gap, comment, paren);

    if (seat_tailed(pass, last, comment)) |seat| return seat;
    if (seat_tested_branch(pass, last, comment)) |seat| return seat;
    return seat_after(pass.nodes[last].token_end - 1, comment);
}

fn seat_tested_branch(pass: *const Pass, index: u32, comment: *const Comment) ?Seat {
    assert(index < pass.nodes.len);
    assert(comment.token < pass.tokens.len);

    if (comment.position != .own_line) return null;

    const parent = pass.nodes[index].parent;
    if (parent == none) return null;
    if (pass.nodes[parent].kind != .ternary_expression) return null;
    if (pass.nodes[parent].child_first != index) return null;

    const consequent = pass.nodes[index].sibling_next;
    if (consequent == none) return null;

    var seat = seat_before(pass, comment, .{
        .anchor = pass.nodes[consequent].token_start,
        .breaks = comment.lined,
        .stretch = stretch_of(pass, parent),
    });

    if (!comment.lined) seat.lines_after = 0;

    return seat;
}

fn element_owned(pass: *const Pass, gap: *const Gap) bool {
    assert(gap.before < gap.after);
    assert(gap.enclosing < pass.nodes.len);

    if (!parenthesized(pass.nodes[gap.enclosing].kind)) return false;

    const child = pass.nodes[gap.enclosing].child_first;
    if (child == none) return false;
    if (!jsx(pass.nodes[child].kind)) return false;

    var above = pass.nodes[gap.enclosing].parent;

    for (0..nest_depth_max) |_| {
        if (above == none) return false;
        if (!parenthesized(pass.nodes[above].kind)) break;

        above = pass.nodes[above].parent;
    }

    return switch (pass.nodes[above].kind) {
        .arguments, .array, .expression_statement, .jsx_expression => false,
        else => true,
    };
}

fn seat_closed_loop(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(parenthesized(pass.nodes[gap.enclosing].kind));
    assert(comment.token < gap.after);

    const loop = pass.nodes[gap.enclosing].parent;
    if (loop == none) return null;

    if (pass.nodes[loop].kind == .for_statement) {
        const settles = comment.position == .own_line and !comment.lined;
        if (!settles) return null;

        var seat = seat_after(pass.nodes[gap.enclosing].token_end - 1, comment);

        seat.lines_after = 1;
        seat.lines_before = 1;

        return seat;
    }

    if (pass.nodes[loop].kind == .computed_property_name) {
        if (!comment.lined) return null;

        var computed = gap.*;

        computed.after = coded_next(pass, gap.after) orelse return null;
        computed.enclosing = loop;
        computed.following = none;

        return seat_computed(pass, &computed, comment);
    }

    if (pass.nodes[loop].kind != .for_in_statement) return null;

    const inlined = comment.position != .own_line and !comment.lined;
    if (inlined) return null;

    const body = pass.nodes[gap.enclosing].sibling_next;
    if (body == none) return null;

    var held = gap.*;

    held.enclosing = loop;
    held.following = body;
    held.preceding = gap.enclosing;

    return seat_loop(pass, &held, comment);
}

fn closed_run(
    pass: *const Pass,
    gap: *const Gap,
    comment: *const Comment,
    paren: u32,
) u32 {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);
    assert(parenthesized(pass.nodes[paren].kind));

    const stands = gap_lines(pass, .{ .after = comment.token, .before = gap.before }) > 0;

    if (stands) {
        if (chained(pass, comment, paren)) |outer| {
            if (!branched(pass, outer)) return outer;
        }
    }

    return if (closed_parted(pass, gap, comment)) postfixed(pass, paren) else paren;
}

fn branched(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);
    assert(pass.nodes[index].parent != none);

    const above = &pass.nodes[pass.nodes[index].parent];
    if (above.kind != .ternary_expression) return false;
    return above.child_first != index;
}

fn closed_parted(pass: *const Pass, gap: *const Gap, comment: *const Comment) bool {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    for (gap.before + 1..comment.token + 1) |index| {
        const token = pass.tokens[index];
        if (token.kind != .comment) continue;

        const text = token.text(pass.source);
        const lined = std.mem.startsWith(u8, text, "//");
        if (lined) return true;
        if (std.mem.findScalar(u8, text, '\n') != null) return true;
    }

    return false;
}

fn closed_kept(pass: *const Pass, paren: u32, comment: *const Comment) bool {
    assert(parenthesized(pass.nodes[paren].kind));
    assert(pass.nodes[paren].parent != none);

    const kind = core_kind(pass, paren);
    if (kind == .union_type) return true;

    return switch (pass.nodes[pass.nodes[paren].parent].kind) {
        .arguments, .array => false,
        .arrow_function => kind == .sequence_expression,
        .return_statement, .throw_statement => forced_wrap(kind, comment),
        .unary_expression => true,
        else => jsx(kind),
    };
}

fn closed_outer(pass: *const Pass, paren: u32) ?u32 {
    assert(parenthesized(pass.nodes[paren].kind));
    assert(pass.nodes.len < none);

    var held = paren;

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[held].parent;
        if (parent == none) return null;

        const above = &pass.nodes[parent];

        if (parenthesized(above.kind)) {
            const removed = pass.flags[above.token_start] & flag_paren_open != 0;
            return if (removed) parent else null;
        }

        if (above.token_end != pass.nodes[held].token_end) return null;

        held = parent;
    }

    return null;
}

fn seat_tailed(pass: *const Pass, index: u32, comment: *const Comment) ?Seat {
    assert(index < pass.nodes.len);
    assert(comment.token < pass.tokens.len);

    const operand = jumped(pass, index) orelse return null;
    if (!forced_wrap(core_kind(pass, operand), comment)) return null;

    const node = &pass.nodes[operand];
    const last = node.token_end - 1;
    const covered = parenthesized(node.kind) and pass.flags[last] & flag_paren_close != 0;

    if (!covered) {
        pass.flags[node.token_start] |= flag_wrap_open;
        pass.flags[last] |= flag_wrap_close;
    }

    return .{
        .after = true,
        .anchor = if (covered) coded_before(pass, last) else last,
        .breaks = false,
        .inside = true,
        .lines_after = 1,
        .lines_before = if (comment.position == .own_line) comment.lines_before else 0,
        .softens = false,
    };
}

fn jumped(pass: *const Pass, index: u32) ?u32 {
    assert(index < pass.nodes.len);
    assert(pass.nodes.len < none);

    var held = index;

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[held].parent;
        if (parent == none) return null;

        const above = &pass.nodes[parent];

        switch (above.kind) {
            .return_statement, .throw_statement => return held,
            else => {},
        }

        if (above.token_end != pass.nodes[held].token_end) return null;

        held = parent;
    }

    return null;
}

fn closed_last(pass: *const Pass, comment: *const Comment, paren: u32) u32 {
    assert(paren < pass.nodes.len);
    assert(pass.nodes[paren].parent != none);

    const above = pass.nodes[paren].parent;
    const bodied = pass.nodes[above].kind == .arrow_function and
        core_kind(pass, paren) == .object;

    if (!bodied) return chained(pass, comment, paren) orelse postfixed(pass, paren);
    if (pass.nodes[above].sibling_next != none) return above;

    const outer = pass.nodes[above].parent;
    if (outer == none) return above;
    return if (pass.nodes[outer].kind == .arguments) outer else above;
}

fn postfixed(pass: *const Pass, index: u32) u32 {
    assert(index < pass.nodes.len);
    assert(pass.nodes[index].parent != none);

    var held = index;

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[held].parent;
        const above = &pass.nodes[parent];

        if (!posts(above.kind)) return held;
        if (above.child_first != held) return held;

        held = parent;
    }

    return held;
}

fn posts(kind: Kind) bool {
    return switch (kind) {
        .array_type,
        .as_expression,
        .lookup_type,
        .non_null_expression,
        .satisfies_expression,
        => true,
        else => false,
    };
}

fn chained(pass: *const Pass, comment: *const Comment, index: u32) ?u32 {
    assert(index < pass.nodes.len);
    assert(comment.token < pass.tokens.len);

    const outer = chained_last(pass, index);
    const parent = pass.nodes[outer].parent;

    assert(parent != none);

    const calls = pass.nodes[outer].kind == .call_expression;
    const called = calls and pass.nodes[outer].child_first == postfixed(pass, index);

    const kept = switch (pass.nodes[parent].kind) {
        .computed_property_name => comment.lined,
        .for_in_statement => true,
        .for_statement => comment.position == .own_line,
        .jsx_expression, .template_substitution => comment.lined and called,
        .parenthesized_expression => !head_paren(pass, parent),
        .sequence_expression => pass.nodes[parent].child_first != outer,
        else => false,
    };

    return if (kept) null else outer;
}

fn chained_last(pass: *const Pass, index: u32) u32 {
    assert(index < pass.nodes.len);
    assert(pass.nodes[index].parent != none);

    const direct = postfixed(pass, index);
    const plain = direct == index;
    const kind = core_kind(pass, index);
    var held = direct;
    var member = plain and kind == .member_expression;
    var method = !plain or (kind != .identifier_node and kind != .this);

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[held].parent;
        const above = &pass.nodes[parent];
        if (above.child_first != held) return held;

        const called = member and above.kind == .call_expression;

        switch (above.kind) {
            .call_expression => if (!argued(pass, parent)) return direct,
            .member_expression, .subscript_expression => {},
            else => if (!posts(above.kind)) return held,
        }

        if (called) {
            if (method) return direct;

            method = true;
        }

        held = parent;
        member = switch (above.kind) {
            .member_expression, .subscript_expression => true,
            else => false,
        };
    }

    return held;
}

fn argued(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);
    assert(pass.nodes[index].kind == .call_expression);

    const last = child_last(pass, index);
    if (last == none) return false;
    if (pass.nodes[last].kind != .arguments) return false;

    const open = pass.nodes[last].token_start;
    const end = pass.nodes[pass.nodes[index].child_first].token_end;

    if (commented(pass.tokens[end..open])) {
        if (gap_lines(pass, .{ .after = open, .before = end - 1 }) > 0) return false;
    }

    var argument = pass.nodes[last].child_first;

    for (0..pass.nodes.len) |_| {
        if (argument == none) return true;

        switch (pass.nodes[argument].kind) {
            .arrow_function, .class, .function_expression, .generator_function => return false,
            else => argument = pass.nodes[argument].sibling_next,
        }
    }

    return true;
}

fn forced_wrap(kind: Kind, comment: *const Comment) bool {
    const forced = comment.lined or comment.position == .own_line;
    const spreads = kind == .binary_expression or kind == .sequence_expression;
    return forced and spreads;
}

fn jsx(kind: Kind) bool {
    return kind == .jsx_element or kind == .jsx_self_closing_element;
}

fn seat_argued(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(gap.following != none);
    assert(pass.nodes[gap.following].kind == .arguments);

    const arguments = &pass.nodes[gap.following];
    if (arguments.child_first == none) return seat_dangling(arguments.token_start, comment);

    return seat_before(pass, comment, .{
        .anchor = pass.nodes[arguments.child_first].token_start,
        .breaks = true,
        .stretch = stretch_of(pass, gap.following),
    });
}

fn seat_dangling(open: u32, comment: *const Comment) Seat {
    assert(open < none);
    assert(comment.token != open);

    return .{
        .after = true,
        .anchor = open,
        .breaks = false,
        .inside = false,
        .lines_after = @intFromBool(comment.lined),
        .lines_before = @intFromBool(comment.lined),
        .softens = false,
    };
}

fn seat_flat(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.following != none) {
        if (!pass.tokens[gap.before].is_punctuation(.paren_open)) return null;

        var seat = seat_before(pass, comment, .{
            .anchor = pass.nodes[gap.following].token_start,
            .breaks = false,
            .stretch = stretch_of(pass, gap.enclosing),
        });

        const ungrouped = pass.nodes[gap.enclosing].kind == .import_require_clause;
        const lines = if (ungrouped) comment.lines_after else 0;

        seat.lines_after = @max(lines, @intFromBool(comment.lined));

        return seat;
    }

    const trails = comment.lined or comment.position == .own_line;
    if (!trails) return null;
    return seat_after(pass.nodes[gap.enclosing].token_end - 1, comment);
}

fn flat_argued(pass: *const Pass, arguments: u32) bool {
    assert(pass.nodes[arguments].kind == .arguments);
    assert(pass.nodes[arguments].parent != none);

    const above = pass.nodes[arguments].parent;
    const first = pass.nodes[arguments].child_first;
    if (first == none) return false;
    if (pass.nodes[above].kind == .import_type) return true;
    if (pass.nodes[above].kind != .call_expression) return false;
    if (pass.nodes[first].sibling_next != none) return false;
    if (pass.nodes[first].kind != .string_node) return false;
    return chain_required(pass, above);
}

fn seat_headed(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    const body = child_last(pass, gap.enclosing);
    if (body == none) return null;

    const unnamed = worded(pass, gap.before, &.{"class"});
    const sinks = unnamed or hollowed(pass, .{ .body = body, .index = gap.enclosing });
    const quiet = comment.position == .same_line and !sinks;
    if (quiet) return null;

    const heads = gap.following == body or pass.nodes[body].token_start == gap.after;
    if (!heads) return null;
    return seat_block(pass, body, comment);
}

fn hollowed(pass: *const Pass, options: struct { body: u32, index: u32 }) bool {
    assert(options.index < pass.nodes.len);
    assert(options.body < pass.nodes.len);

    const membered = switch (pass.nodes[options.index].kind) {
        .abstract_class_declaration,
        .class,
        .class_declaration,
        .interface_declaration,
        => true,
        else => false,
    };

    if (!membered) return false;
    if (pass.nodes[options.body].child_first != none) return false;

    const open = coded_first(pass, &pass.nodes[options.body]) orelse return false;
    const close = pass.nodes[options.body].token_end - 1;
    if (open >= close) return false;
    if (open + 1 < close) return true;
    return lines_after(pass, open) > 0;
}

fn seat_functioned(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (comment.lined) return null;
    if (comment.position != .own_line) return null;
    if (pass.tokens[gap.after].kind != .block_start) return null;

    return .{
        .after = true,
        .anchor = gap.before,
        .breaks = false,
        .inside = false,
        .lines_after = @min(comment.lines_after, 1),
        .lines_before = 0,
        .softens = false,
    };
}

fn seat_heritage(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.following == none) return null;

    const parted = pass.nodes[gap.enclosing].kind == .class_heritage and
        gap.preceding != none and comment.position == .own_line;

    if (parted) return null;

    const opened = pass.nodes[gap.enclosing].token_start == gap.before;
    const trails = opened and comment.position != .same_line;

    if (trails) {
        const head = coded_before(pass, gap.before);

        assert(head < gap.before);

        if (head + 1 < gap.before) return seat_stacked(gap.before, comment);

        const anonymous = worded(pass, head, &.{"class"});
        if (!anonymous) return seat_after(head, comment);
    }

    if (jsx(core_kind(pass, gap.following))) return null;

    var seat = seat_default(pass, gap, comment) orelse return null;
    const lined = gap.preceding != none and comment.position == .own_line;

    if (lined) seat.lines_before = @min(seat.lines_after, 1);

    return seat;
}

fn seat_stacked(anchor: u32, comment: *const Comment) Seat {
    assert(anchor < none);
    assert(comment.token > anchor);

    return .{
        .after = false,
        .anchor = anchor,
        .breaks = true,
        .inside = false,
        .lines_after = 1,
        .lines_before = 0,
        .softens = false,
    };
}

fn seat_listed(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    const enclosing = &pass.nodes[gap.enclosing];
    const opened = gap.before == enclosing.token_start;

    if (enclosing.kind == .arguments) {
        if (flat_argued(pass, gap.enclosing)) return seat_flat(pass, gap, comment);
        if (seat_tested(pass, gap, comment)) |seat| return seat;
    }

    const hollow = opened and gap.after == enclosing.token_end - 1;

    if (hollow) {
        const called = enclosing.kind == .arguments or enclosing.kind == .formal_parameters;
        if (called) return seat_dangling(gap.before, comment);
        return null;
    }

    const arrayed = enclosing.kind == .array or enclosing.kind == .array_pattern;

    if (arrayed) {
        if (seat_holed(pass, gap, comment)) |seat| return seat;
    }

    if (paren_led(pass, gap, comment)) return seat_trailing(pass, gap, comment);

    const behind = comment.position == .same_line and
        pass.tokens[gap.before].is_punctuation(.comma);

    const leads = opened or behind or comment.position == .own_line;
    if (!leads) return null;
    if (gap.following == none) return null;

    const stretch = stretch_of(pass, gap.enclosing);
    const objected = enclosing.kind == .object or enclosing.kind == .object_type;
    const expanded = objected and broken(pass, stretch);

    var seat = seat_before(pass, comment, .{
        .anchor = pass.nodes[gap.following].token_start,
        .breaks = true,
        .stretch = stretch,
    });

    const parted = expanded or seat.lines_after > 0 or comment.lines_before > 1;

    if (expanded) seat.lines_before = 1;
    if (comment.position == .own_line) seat.lines_before = if (parted) comment.lines_before else 0;

    return seat;
}

fn seat_holed(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    const start = pass.nodes[gap.enclosing].token_start;
    const separated = pass.tokens[gap.before].is_punctuation(.comma);
    const above = if (separated) coded_before(pass, gap.before) else start;
    const holed_above = separated and hole_edge(pass, .{ .start = start, .token = above });
    const closes = pass.tokens[gap.after].is_punctuation(.comma);
    const holed_below = closes and hole_edge(pass, .{ .start = start, .token = gap.before });
    const holed = holed_above or holed_below;
    if (!holed) return null;

    const hole = if (holed_below) gap.after else gap.before;
    const next = if (holed_below) holes_passed(pass, hole) orelse return null else gap.after;
    const stretch = stretch_of(pass, gap.enclosing);

    if (pass.tokens[next].is_punctuation(.bracket_close)) {
        return seat_hole_last(pass, comment, .{ .close = next, .comma = hole, .stretch = stretch });
    }

    const above_comment = comment.token - 1;
    const follows = above_comment > gap.before and pass.anchors[above_comment] == next;
    const parted = follows or broken(pass, stretch) or comment_parted(pass, comment, stretch);
    const leads = comment.lined or parted;

    return seat_before(pass, comment, .{
        .anchor = if (leads) next else hole,
        .breaks = true,
        .stretch = stretch,
    });
}

fn seat_hole_last(pass: *const Pass, comment: *const Comment, hole: Hole) Seat {
    assert(hole.comma < hole.close);
    assert(comment.token < hole.close);
    assert(comment.token != hole.comma);

    const own = comment.position == .own_line;
    const leads = comment.token < hole.comma;
    const behind = own and !leads;
    if (behind) return seat_hole_tail(pass, comment, &.{ .anchor = hole.close, .hole = hole });

    const final = coded_before(pass, hole.close);
    const alone_line = own or comment.lined or broken(pass, hole.stretch);
    const crosses = leads and alone_line and hole.comma < final;

    if (crosses) return seat_before(pass, comment, .{
        .anchor = final,
        .breaks = true,
        .stretch = hole.stretch,
    });

    const next = if (leads) coded_after(pass, hole.comma) else hole.close;
    const lines = gap_lines(pass, .{ .after = next, .before = hole.comma });
    const alone = pass.tokens[hole.comma + 1].kind != .comment;
    const passes = own and alone and lines == 0;

    if (passes) return seat_hole_tail(pass, comment, &.{ .anchor = next, .hole = hole });

    const follows = !leads and pass.tokens[hole.comma - 1].kind == .comment;

    var seat = seat_before(pass, comment, .{
        .anchor = hole.comma,
        .breaks = !follows,
        .stretch = hole.stretch,
    });

    const last = leads and next == hole.close;
    const followed = last and !alone and lines_after(pass, hole.comma) == 0;
    const tailed = tail_commented(pass, .{ .after = next, .before = hole.comma });
    const stands = broken(pass, hole.stretch) or lines > 0 and (own or tailed);
    const heads = pass.tokens[comment.token - 1].kind != .comment;
    const closes = pass.tokens[comment.token + 1].kind != .comment;
    const led = stands and followed and heads;
    const trailed = stands and !followed and closes;
    if (led) seat.lines_before = 1;
    if (trailed) seat.lines_after = @max(seat.lines_after, 1);
    return seat;
}

fn seat_hole_tail(
    pass: *const Pass,
    comment: *const Comment,
    target: *const struct { anchor: u32, hole: Hole },
) Seat {
    assert(target.anchor > target.hole.comma);
    assert(target.anchor <= target.hole.close);

    var seat = seat_before(pass, comment, .{
        .anchor = target.anchor,
        .breaks = true,
        .stretch = target.hole.stretch,
    });

    if (target.anchor < target.hole.close) return seat;

    const final = pass.tokens[comment.token + 1].kind != .comment;
    if (final) seat.lines_after = @max(seat.lines_after, 1);

    seat.lines_before = comment.lines_before;

    return seat;
}

fn tail_commented(pass: *const Pass, bounds: Bounds) bool {
    assert(bounds.before < bounds.after);
    assert(bounds.after < pass.tokens.len);

    var lines: u32 = 0;

    for (bounds.before + 1..bounds.after) |index| {
        lines += lines_after(pass, @intCast(index - 1));

        const stands = pass.tokens[index].kind == .comment and lines > 0;
        if (stands) return true;
    }

    return false;
}

fn holes_passed(pass: *const Pass, token: u32) ?u32 {
    assert(token > 0);
    assert(token < pass.tokens.len);

    var next = token;

    for (0..empty_run_max) |_| {
        const wraps = pass.flags[next] & flag_paren_open != 0;
        const skips = wraps or pass.tokens[next].is_punctuation(.comma);
        if (!skips) return next;

        next = coded_after(pass, next);
    }

    return null;
}

fn hole_edge(pass: *const Pass, bounds: struct { start: u32, token: u32 }) bool {
    assert(bounds.start <= bounds.token);
    assert(bounds.token < pass.tokens.len);

    return bounds.token == bounds.start or pass.tokens[bounds.token].is_punctuation(.comma);
}

fn seat_arrow(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .arrow_function);
    assert(comment.token < pass.tokens.len);

    if (punctuated(pass, gap.after, "=>")) return null;
    if (!punctuated(pass, gap.before, "=>")) return null;
    if (gap.following == none) return null;
    if (gap.preceding == none) return null;

    const listed_node = pass.nodes[gap.preceding].kind == .formal_parameters;
    const named = pass.nodes[gap.preceding].kind == .identifier_node;
    const trails = comment.position == .end_of_line and (listed_node or named);

    if (trails) {
        const last = if (listed_node) child_last(pass, gap.preceding) else gap.preceding;

        if (last != none) {
            const token = pass.nodes[last].token_end - 1;
            var seat = seat_after(token, comment);

            if (!listed_node) {
                pass.flags[pass.nodes[last].token_start] |= flag_wrap_open;
                pass.flags[token] |= flag_wrap_close;
                seat.inside = true;
            }

            return seat;
        }
    }

    if (core_kind(pass, gap.following) != .sequence_expression) return seat_leading(
        pass,
        gap,
        comment,
    );

    return seat_before(pass, comment, .{
        .anchor = pass.nodes[core(pass, gap.following)].token_start,
        .breaks = true,
        .stretch = .{ .first = comment.token, .last = comment.token },
    });
}

fn seat_assigned(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.following == none) return null;
    if (gap.preceding == none) return null;
    if (pass.nodes[gap.following].sibling_next != none) return null;
    if (comment.position != .end_of_line) return seat_default(pass, gap, comment);

    const carries = comment.lined and !value_complex(core_kind(pass, gap.following));
    if (carries) return seat_carried(pass, gap, comment);
    return seat_leading(pass, gap, comment);
}

fn seat_cast(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (!worded(pass, gap.before, &cast_words)) return seat_default(pass, gap, comment);
    if (!comment.lined) return null;
    if (comment.position != .end_of_line) return null;

    const outermost = cast_outermost(pass, gap.enclosing);
    const parent = pass.nodes[outermost].parent;

    if (parent != none) {
        if (pass.nodes[parent].kind == .for_in_statement) return null;
    }

    return seat_after(pass.nodes[outermost].token_end - 1, comment);
}

fn cast_outermost(pass: *const Pass, index: u32) u32 {
    assert(index < pass.nodes.len);
    assert(pass.nodes.len < none);

    var held = index;

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[held].parent;
        if (parent == none) break;

        const above = &pass.nodes[parent];

        const holds = switch (above.kind) {
            .as_expression, .satisfies_expression => above.child_first == held,
            .parenthesized_expression => pass.flags[above.token_start] & flag_paren_open != 0,
            else => false,
        };

        if (!holds) break;

        held = parent;
    }

    assert(held <= index);

    return held;
}

fn seat_defaulted(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.preceding == none) return null;

    const enclosing = &pass.nodes[gap.enclosing];
    const valued = punctuated(pass, gap.before, "=");
    const ended = punctuated(pass, gap.after, "=") or punctuated(pass, gap.after, ":");
    const slotted = if (valued) comment.position != .same_line else ended;
    if (!slotted) return null;
    if (pass.nodes[enclosing.parent].kind != .formal_parameters) return null;

    if (comment.position != .own_line) {
        const patterned = switch (pass.nodes[gap.preceding].kind) {
            .array_pattern, .object_pattern => true,
            else => false,
        };

        const kept = patterned and comment.lined;
        if (kept) return null;
        return seat_after(pass.nodes[gap.preceding].token_end - 1, comment);
    }

    if (valued) return seat_before(pass, comment, .{
        .anchor = enclosing.token_start,
        .breaks = true,
        .stretch = .{ .first = comment.token, .last = comment.token },
    });

    const last = enclosing.token_end - 1;
    const comma = coded_after(pass, last);
    const listed_comma = pass.tokens[comma].is_punctuation(.comma);

    return .{
        .after = true,
        .anchor = if (listed_comma) comma else last,
        .breaks = false,
        .inside = false,
        .lines_after = 1,
        .lines_before = 1,
        .softens = false,
    };
}

fn seat_carried(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(gap.preceding != none);
    assert(gap.following != none);
    assert(comment.lined);

    if (value_carries(pass, gap.following)) {
        return seat_after(pass.nodes[gap.preceding].token_end - 1, comment);
    }

    const operator = if (punctuated(pass, gap.after, "=")) gap.after else gap.before;
    if (!punctuated(pass, operator, "=")) return seat_trailing(pass, gap, comment);
    return seat_after(operator, comment);
}

fn value_carries(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);

    const held = core(pass, index);
    const node = &pass.nodes[held];

    return switch (node.kind) {
        .binary_expression => !binary_inlined(pass, held),
        .call_expression => chain_required(pass, held) or chain_poorly(pass, held),
        .class => node.child_first == none or pass.nodes[node.child_first].kind != .decorator,
        .false, .string, .string_node, .true => true,
        .member_expression, .non_null_expression, .subscript_expression => chain_poorly(pass, held),
        .number_node => !std.mem.endsWith(u8, pass.tokens[node.token_start].text(pass.source), "n"),
        .ternary_expression => tested(pass, node.child_first),
        .await_expression, .unary_expression, .yield_expression => operand_carries(pass, held),
        else => false,
    };
}

fn tested(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);
    assert(pass.nodes[index].token_start < pass.nodes[index].token_end);

    const held = core(pass, index);
    return pass.nodes[held].kind == .binary_expression and !binary_inlined(pass, held);
}

fn binary_inlined(pass: *const Pass, index: u32) bool {
    assert(pass.nodes[index].kind == .binary_expression);
    assert(index < pass.nodes.len);

    const right = child_last(pass, index);
    if (right == none) return false;

    const node = &pass.nodes[core(pass, right)];
    const operator = coded_before(pass, pass.nodes[right].token_start);

    const logical = punctuated(pass, operator, "&&") or punctuated(pass, operator, "||") or
        punctuated(pass, operator, "??");

    if (!logical) return false;

    return switch (node.kind) {
        .array, .object => node.child_first != none,
        .jsx_element, .jsx_self_closing_element => true,
        else => false,
    };
}

fn operand_carries(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);

    var held = index;

    for (0..nest_depth_max) |_| {
        const node = &pass.nodes[held];
        const wraps = node.kind == .await_expression or node.kind == .unary_expression or
            node.kind == .yield_expression;

        if (!wraps) break;
        if (node.child_first == none) return false;

        held = core(pass, child_last(pass, held));
    }

    return switch (pass.nodes[held].kind) {
        .false, .null, .number_node, .regex_node, .string, .string_node, .true => true,
        else => chain_poorly(pass, held),
    };
}

fn chain_required(pass: *const Pass, index: u32) bool {
    assert(pass.nodes[index].kind == .call_expression);
    assert(pass.nodes[index].child_first != none);

    const callee = &pass.nodes[pass.nodes[index].child_first];
    if (callee.kind != .identifier_node) return false;
    return std.mem.eql(u8, pass.tokens[callee.token_start].text(pass.source), "require");
}

fn chain_poorly(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);

    var calls: u32 = 0;
    var held = index;
    var linked_seen = false;

    for (0..nest_depth_max) |_| {
        const node = &pass.nodes[held];

        switch (node.kind) {
            .call_expression => {
                if (!call_short(pass, held)) return false;

                calls += 1;
                linked_seen = true;
            },
            .member_expression, .subscript_expression => linked_seen = true,
            .non_null_expression => {},
            .identifier_node, .this => {
                const short = node.kind == .this or
                    pass.tokens[node.token_start].length <= head_length_max;

                return linked_seen and (calls < 2 or (calls == 2 and short));
            },
            else => return false,
        }

        if (node.child_first == none) return false;

        held = core(pass, node.child_first);
    }

    return false;
}

fn call_short(pass: *const Pass, index: u32) bool {
    assert(pass.nodes[index].kind == .call_expression);
    assert(pass.nodes[index].child_first != none);

    const arguments = child_last(pass, index);
    if (pass.nodes[arguments].kind != .arguments) return false;

    const callee = pass.nodes[index].child_first;
    const typed = pass.nodes[callee].sibling_next != arguments;
    if (typed) return false;

    const first = pass.nodes[arguments].child_first;
    if (first == none) return true;
    if (pass.nodes[first].sibling_next != none) return false;

    const node = &pass.nodes[first];
    const token = pass.tokens[node.token_start];

    return switch (node.kind) {
        .false, .null, .number_node, .this, .true => true,
        .identifier_node, .regex_node, .string, .string_node => token.length <= argument_length_max,
        else => false,
    };
}

fn value_complex(kind: Kind) bool {
    return switch (kind) {
        .array, .object, .object_type, .template_string, .union_type => true,
        else => false,
    };
}

fn seat_declared(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.bodied) return null;
    if (gap.following == none) return null;

    const complex = value_complex(core_kind(pass, gap.following));
    const field = pass.nodes[gap.enclosing].kind != .variable_declarator;
    const line = comment.position == .end_of_line and comment.lined;

    if (punctuated(pass, gap.before, "=")) {
        const carries = line and (field or !complex);
        if (carries) return seat_carried(pass, gap, comment);
        return seat_leading(pass, gap, comment);
    }

    if (gap.preceding == none) return null;
    if (pass.nodes[gap.preceding].kind == .decorator) return null;
    if (pass.nodes[gap.preceding].token_end - 1 != gap.before) return null;

    if (!punctuated(pass, gap.after, "=")) {
        if (pass.nodes[gap.following].token_start != gap.after) return null;
        return seat_default(pass, gap, comment);
    }

    if (comment.position != .end_of_line) return seat_default(pass, gap, comment);

    const leads = complex and !field;
    if (leads) return seat_leading(pass, gap, comment);
    if (line) return seat_carried(pass, gap, comment);
    return seat_default(pass, gap, comment);
}

fn seat_ternary(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    const operated = punctuated(pass, gap.before, "?") or punctuated(pass, gap.before, ":");
    const leads = operated and gap.following != none;

    if (leads) {
        const ends = comment.position == .end_of_line and !comment.lined;
        if (!ends) return seat_leading(pass, gap, comment);
        return if (paren_led(pass, gap, comment)) seat_trailing(pass, gap, comment) else null;
    }

    const seat = seat_default(pass, gap, comment) orelse return null;
    const marks = punctuated(pass, gap.after, "?") or punctuated(pass, gap.after, ":");
    const above = marks and !seat.after and seat.lines_after > 0;

    if (above) pass.flags[gap.after] |= flag_line_before;

    return seat;
}

fn seat_branch(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.following == none) return null;
    if (gap.preceding == none) return seat_head(pass, gap, comment);
    if (pass.tokens[gap.after].is_punctuation(.paren_close)) return null;

    return switch (pass.nodes[gap.following].kind) {
        .else_clause => null,
        .empty_statement => seat_trailing(pass, gap, comment),
        .if_statement => seat_nested(pass, gap, comment),
        .statement_block => seat_block(pass, gap.following, comment),
        else => seat_before(pass, comment, .{
            .anchor = pass.nodes[gap.following].token_start,
            .breaks = true,
            .stretch = stretch_of(pass, gap.following),
        }),
    };
}

fn seat_head(pass: *const Pass, gap: *const Gap, comment: *const Comment) Seat {
    assert(gap.following != none);
    assert(comment.token < pass.tokens.len);

    const following = pass.nodes[gap.following].token_start;

    return seat_before(pass, comment, .{
        .anchor = following,
        .breaks = true,
        .stretch = stretch_of(pass, gap.following),
    });
}

fn seat_nested(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(gap.following != none);
    assert(pass.nodes[gap.following].kind == .if_statement);

    const condition = pass.nodes[gap.following].child_first;
    if (condition == none) return null;

    const held = pass.nodes[condition].sibling_next;
    if (held == none) return null;
    if (pass.nodes[held].kind == .statement_block) return seat_block(pass, held, comment);

    return seat_before(pass, comment, .{
        .anchor = pass.nodes[held].token_start,
        .breaks = true,
        .stretch = stretch_of(pass, held),
    });
}

fn seat_block(pass: *const Pass, block: u32, comment: *const Comment) ?Seat {
    assert(block < pass.nodes.len);
    assert(comment.token < pass.tokens.len);

    const node = &pass.nodes[block];
    const open = coded_first(pass, node) orelse return null;
    if (pass.tokens[open].kind != .block_start) return null;

    const next = coded_after(pass, open);
    const empty = pass.tokens[next].kind == .block_end;
    const parts = comment.lined or empty;
    const lines = if (parts) @max(comment.lines_after, 1) else comment.lines_after;
    const leads = empty or pass.tokens[open + 1].kind == .comment;

    return .{
        .after = leads,
        .anchor = if (leads) open else next,
        .breaks = false,
        .inside = false,
        .lines_after = lines,
        .lines_before = @intFromBool(!empty or lines > 0),
        .softens = false,
    };
}

fn coded_first(pass: *const Pass, node: *const Tree.Node) ?u32 {
    assert(node.token_start <= node.token_end);
    assert(node.token_end <= pass.tokens.len);

    for (node.token_start..node.token_end) |index| {
        if (coding(pass.tokens[index])) return @intCast(index);
    }

    return null;
}

fn seat_guarded(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.following == none) return null;
    if (pass.tokens[gap.after].is_punctuation(.paren_close)) return null;
    if (pass.tokens[gap.before].is_punctuation(.paren_open)) return seat_caught(pass, gap, comment);
    if (comment.position == .same_line) return null;

    return switch (pass.nodes[gap.following].kind) {
        .catch_clause,
        .finally_clause,
        => seat_block(pass, child_last(pass, gap.following), comment),
        .statement_block => seat_block(pass, gap.following, comment),
        else => null,
    };
}

fn seat_caught(pass: *const Pass, gap: *const Gap, comment: *const Comment) Seat {
    assert(gap.following != none);
    assert(pass.tokens[gap.before].is_punctuation(.paren_open));

    return .{
        .after = false,
        .anchor = pass.nodes[gap.following].token_start,
        .breaks = true,
        .inside = false,
        .lines_after = @max(comment.lines_after, @intFromBool(comment.lined)),
        .lines_before = 0,
        .softens = false,
    };
}

fn signature_led(pass: *const Pass, gap: *const Gap) bool {
    assert(gap.before < gap.after);
    assert(gap.after < pass.tokens.len);

    if (gap.following == none) return false;
    if (gap.preceding == none) return false;
    if (pass.nodes[gap.preceding].kind != .type_parameters) return false;
    return pass.nodes[gap.following].kind == .formal_parameters;
}

fn seat_signed(pass: *const Pass, gap: *const Gap, comment: *const Comment) Seat {
    assert(signature_led(pass, gap));
    assert(comment.token > gap.before);

    var seat = seat_after(gap.before, comment);

    seat.lines_before = 0;

    if (!comment.lined) return seat;

    const enclosing = &pass.nodes[gap.enclosing];

    switch (enclosing.kind) {
        .arrow_function => return seat,
        .call_signature, .construct_signature, .constructor_type, .function_type => {
            if (pass.nodes[gap.following].child_first != none) {
                seat.anchor = parameter_opened(pass, gap.following);
                seat.lines_before = 1;

                return seat;
            }
        },
        else => {},
    }

    const body = child_last(pass, gap.enclosing);
    const blocked = body != none and pass.nodes[body].kind == .statement_block and
        pass.nodes[body].child_first != none;

    if (blocked) {
        if (seat_block(pass, body, comment)) |held| return held;
    }

    seat.anchor = separated_last(pass, enclosing.token_end - 1);

    return seat;
}

fn separated_last(pass: *const Pass, last: u32) u32 {
    assert(last < pass.tokens.len);
    assert(coding(pass.tokens[last]));

    const next = coded_next(pass, last) orelse return last;
    const token = pass.tokens[next];
    const separates = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
    return if (separates) next else last;
}

fn parameter_opened(pass: *const Pass, parameters: u32) u32 {
    assert(parameters < pass.nodes.len);
    assert(pass.nodes[parameters].kind == .formal_parameters);

    const open = pass.nodes[parameters].token_start;
    const sole = pass.nodes[parameters].child_first;
    if (sole == none) return open;
    if (pass.nodes[sole].sibling_next != none) return open;

    var held = sole;

    for (0..nest_depth_max) |_| {
        const node = &pass.nodes[held];

        switch (node.kind) {
            .object_pattern, .object_type => {
                return if (node.child_first == none) open else node.token_start;
            },
            .required_parameter => held = node.child_first,
            .identifier_node => held = node.sibling_next,
            .type_annotation => held = node.child_first,
            else => return open,
        }

        if (held == none) return open;
    }

    return open;
}

fn seat_specified(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (comment.position == .same_line) return null;

    const start = pass.nodes[gap.enclosing].token_start;

    var seat = seat_before(pass, comment, .{
        .anchor = start,
        .breaks = true,
        .stretch = .{ .first = start, .last = start },
    });

    seat.lines_before = 1;

    return seat;
}

fn seat_starred(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .export_statement);
    assert(comment.token < gap.after);

    if (gap.following == none) return null;
    if (gap.preceding != none) return seat_sourced(pass, gap, comment);
    if (!punctuated(pass, gap.before, "*")) return null;
    if (!punctuated(pass, gap.after, "from")) return null;
    return seat_near(pass.nodes[gap.following].token_start, comment);
}

fn seat_sourced(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.following == none) return null;
    if (gap.preceding == none) return null;
    if (pass.nodes[gap.following].kind != .string_node) return null;

    const led = punctuated(pass, gap.after, "from");
    const behind = punctuated(pass, gap.before, "from");
    const seated_here = led or behind;
    if (!seated_here) return null;

    const specifier = specifier_last(pass, gap.preceding);

    if (behind) {
        if (specifier_none(pass, gap.preceding)) return seat_flush(
            pass,
            gap.before,
            comment,
        );
    }

    if (comment.lined) {
        const statement = pass.nodes[gap.enclosing].token_end - 1;
        const tail = separated_last(pass, statement);
        const last = if (specifier) |held| separated_last(pass, held) else tail;
        var seat = seat_after(last, comment);

        seat.lines_before = 0;

        return seat;
    }

    if (!led) return null;

    const near = comment.lines_after == 0 and
        (specifier != null or comment.position == .own_line);

    if (near) return seat_near(pass.nodes[gap.following].token_start, comment);

    var seat = seat_after(specifier orelse gap.before, comment);

    seat.lines_before = 0;

    return seat;
}

fn seat_exported(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (pass.nodes[gap.enclosing].kind != .export_clause) return null;
    if (gap.preceding != none) return null;
    if (gap.following != none) return null;
    if (pass.tokens[comment.token - 1].kind == .comment) return null;
    if (pass.tokens[comment.token + 1].kind == .comment) return null;

    const from = coded_next(pass, gap.after) orelse return null;
    if (!punctuated(pass, from, "from")) return null;

    const name = coded_next(pass, from) orelse return null;
    if (!coding(pass.tokens[name])) return null;

    var seat = seat_after(from, comment);

    seat.lines_before = 0;

    return seat;
}

fn seat_flush(pass: *const Pass, anchor: u32, comment: *const Comment) Seat {
    assert(anchor < comment.token);
    assert(comment.lines_after <= std.math.maxInt(u32));

    var seat = seat_after(anchor, comment);
    const led = pass.tokens[comment.token - 1].kind == .comment;

    if (!led) seat.lines_before = 0;

    seat.lines_after = @min(comment.lines_after, 1);

    return seat;
}

fn specifier_none(pass: *const Pass, clause: u32) bool {
    assert(clause < pass.nodes.len);
    assert(pass.nodes[clause].token_end > pass.nodes[clause].token_start);

    var group = clause;

    if (pass.nodes[clause].kind == .import_clause) {
        group = pass.nodes[clause].child_first;
        if (group == none) return true;
    }

    const grouped = pass.nodes[group].kind == .named_imports or
        pass.nodes[group].kind == .export_clause;

    if (!grouped) return false;
    return child_last(pass, group) == none;
}

fn specifier_last(pass: *const Pass, clause: u32) ?u32 {
    assert(clause < pass.nodes.len);
    assert(pass.nodes[clause].token_end > pass.nodes[clause].token_start);

    var group = clause;

    if (pass.nodes[clause].kind == .import_clause) {
        group = pass.nodes[clause].child_first;
        if (group == none) return null;
    }

    const grouped = pass.nodes[group].kind == .named_imports or
        pass.nodes[group].kind == .export_clause;

    if (!grouped) return null;

    const last = child_last(pass, group);
    if (last == none) return null;

    const returned = pass.nodes[last].token_end - 1;

    assert(returned < pass.tokens.len);

    return returned;
}

fn seat_namespaced(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(gap.enclosing < pass.nodes.len);
    assert(comment.token < gap.after);

    if (gap.following == none) return null;

    if (pass.nodes[gap.enclosing].kind == .namespace_export) {
        if (!comment.lined) return null;
        if (!punctuated(pass, gap.before, "as")) return null;

        var held = comment.*;

        held.token = pass.nodes[gap.enclosing].token_start - 1;

        return seat_near(pass.nodes[gap.enclosing].token_start, &held);
    }

    if (!punctuated(pass, gap.after, "as")) return null;
    if (comment.position == .own_line) return null;
    return seat_near(pass.nodes[gap.following].token_start, comment);
}

fn seat_imported(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .import_clause);
    assert(comment.token < gap.after);

    if (gap.following == none) return null;
    if (gap.preceding == none) return null;

    if (comment.lined) {
        const statement = pass.nodes[gap.enclosing].parent;
        if (statement == none) return null;

        const last = pass.nodes[statement].token_end - 1;
        var seat = seat_after(separated_last(pass, last), comment);

        seat.lines_before = 0;

        return seat;
    }

    const separated = punctuated(pass, gap.before, ",");
    const kept = comment.position == .same_line and !separated;
    if (kept) return null;

    if (separated) {
        if (comment.position == .end_of_line) {
            var seat = seat_after(coded_before(pass, gap.before), comment);

            seat.lines_before = 0;

            return seat;
        }
    }

    return seat_near(pass.nodes[gap.following].token_start, comment);
}

fn seat_asserted(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .type_assertion);
    assert(comment.token < gap.after);

    if (gap.preceding == none) return null;
    if (comment.lines_after == 0) return null;
    if (!punctuated(pass, gap.before, ">")) return null;

    var seat = seat_after(coded_before(pass, gap.before), comment);

    seat.lines_before = 0;

    return seat;
}

fn seat_annotated(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .type_annotation);
    assert(comment.token < gap.after);

    const trails = comment.lined and comment.position == .end_of_line and
        gap.following != none and annotation_tupled(pass, gap.enclosing);

    if (!trails) return seat_default(pass, gap, comment);
    return seat_after(pass.nodes[gap.following].token_end - 1, comment);
}

fn annotation_tupled(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);
    assert(pass.nodes[index].kind == .type_annotation);

    const member = pass.nodes[index].parent;
    if (member == none) return false;

    const list = pass.nodes[member].parent;
    if (list == none) return false;
    return pass.nodes[list].kind == .tuple_type;
}

fn seat_indexed(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .index_signature);
    assert(comment.token < gap.after);

    if (!comment.lined) return null;
    if (gap.preceding == none) return null;

    const signature = &pass.nodes[gap.enclosing];
    const key = signature.child_first;
    const value = pass.nodes[key].sibling_next;
    if (value == none) return null;

    const last = pass.nodes[value].token_end - 1;
    if (gap.before > last) return null;
    if (punctuated(pass, gap.before, ":")) return null;

    const outer = signature.parent;
    const classed = outer != none and pass.nodes[outer].kind == .class_body;
    const anchor = if (classed) separated_last(pass, signature.token_end - 1) else last;
    var seat = seat_after(anchor, comment);

    seat.lines_before = 0;

    return seat;
}

fn seat_computed(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .computed_property_name);
    assert(comment.token < gap.after);

    if (gap.following != none) return seat_before(pass, comment, .{
        .anchor = pass.nodes[gap.following].token_start,
        .breaks = false,
        .stretch = stretch_of(pass, gap.following),
    });

    if (!comment.lined) return seat_default(pass, gap, comment);

    const pair = &pass.nodes[pass.nodes[gap.enclosing].parent];

    if (pair.kind != .pair) return null;
    if (comment.position == .own_line) return seat_after(pair.token_end - 1, comment);
    return seat_after(gap.after, comment);
}

fn seat_mapped(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    const enclosing = &pass.nodes[gap.enclosing];
    const outer = enclosing.kind == .object_type;
    const signature = if (outer) gap.following else gap.enclosing;
    const mapped = mapped_clause(pass, signature);

    if (mapped == none) {
        if (outer) return seat_listed(pass, gap, comment);
        return seat_indexed(pass, gap, comment);
    }

    const opened = pass.nodes[signature].token_start;
    const modified = !pass.tokens[opened].is_punctuation(.bracket_open);
    const fits = if (outer) gap.before == enclosing.token_start else gap.following == mapped;
    if (!fits) return null;

    const named = comment.position == .same_line;
    const bracketed = pass.tokens[gap.before].is_punctuation(.bracket_open);
    const strays = named and modified and !bracketed;
    if (strays) return null;

    const anchor = if (named) pass.nodes[mapped].token_start else opened;
    const lines = @max(comment.lines_after, @intFromBool(comment.lined));

    return .{
        .after = false,
        .anchor = anchor,
        .breaks = !named,
        .inside = false,
        .lines_after = if (named) 0 else lines,
        .lines_before = @intFromBool(!named),
        .softens = false,
    };
}

fn mapped_clause(pass: *const Pass, signature: u32) u32 {
    assert(signature == none or signature < pass.nodes.len);

    if (signature == none) return none;
    if (pass.nodes[signature].kind != .index_signature) return none;

    const child = pass.nodes[signature].child_first;
    if (child == none) return none;
    if (pass.nodes[child].kind != .mapped_type_clause) return none;
    return child;
}

fn seat_labeled(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .labeled_statement);
    assert(comment.token < gap.after);

    if (comment.position != .same_line) return seat_above(pass, gap, comment);
    if (gap.preceding == none) return null;
    return seat_after(pass.nodes[gap.preceding].token_end - 1, comment);
}

fn seat_above(pass: *const Pass, gap: *const Gap, comment: *const Comment) Seat {
    assert(gap.enclosing < pass.nodes.len);
    assert(comment.token < pass.tokens.len);

    const lines = if (comment.lined) @max(comment.lines_after, 1) else comment.lines_after;

    if (unary_operand(pass, gap.enclosing)) |operand| {
        return seat_wrapped(pass, .{ .forced = lines > 0, .operand = operand }, comment);
    }

    const prefixed = prefix_operand(pass, gap.enclosing);
    const held = prefixed orelse gap.enclosing;
    const prefix = pass.nodes[held].parent;

    return .{
        .after = false,
        .anchor = pass.nodes[held].token_start,
        .breaks = false,
        .inside = false,
        .lines_after = if (prefixed == null) lines else prefix_lines(pass, prefix, comment),
        .lines_before = @intFromBool(prefixed == null and lines > 0),
        .softens = false,
    };
}

fn seat_do(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .do_statement);
    assert(comment.token < gap.after);

    const blocked = pass.tokens[gap.after].kind == .block_start;
    const leads = gap.preceding == none and blocked and !comment.lined;
    if (leads) return seat_near(gap.after, comment);

    const hollow = gap.preceding == none and punctuated(pass, gap.after, ";");

    if (hollow) {
        var seat = seat_after(gap.before, comment);

        seat.lines_before = 0;

        return seat;
    }

    const follows = gap.preceding != none and gap.following != none and
        pass.nodes[gap.preceding].token_end == gap.before + 1;

    const ends = comment.lined and comment.position == .end_of_line and
        pass.tokens[gap.before].kind == .block_end;

    if (!follows) return seat_default(pass, gap, comment);

    if (ends) return .{
        .after = true,
        .anchor = pass.nodes[gap.enclosing].token_end - 1,
        .breaks = false,
        .inside = false,
        .lines_after = 1,
        .lines_before = 0,
        .softens = false,
    };

    var seat = seat_default(pass, gap, comment) orelse return null;
    const closing = comment.token + 1 == gap.after and comment.position == .own_line;

    if (closing) {
        seat.breaks = comment.lined;
        seat.lines_after = @intFromBool(comment.lined);
    }

    return seat;
}

fn seat_loop(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    const each = pass.nodes[gap.enclosing].kind == .for_in_statement;
    const raised = each and comment.position == .own_line;
    if (raised) return seat_above(pass, gap, comment);
    if (gap.following == none) return seat_default(pass, gap, comment);
    if (!each) return seat_clause(pass, gap, comment);
    if (gap.preceding == none) return seat_initial(pass, gap, comment);

    const body = child_last(pass, gap.enclosing);
    const hollow = gap.following == body and emptied(pass, body);
    const trails = hollow and !comment.lined;
    if (trails) return seat_after(pass.nodes[gap.preceding].token_end - 1, comment);

    const line = comment.position == .end_of_line and comment.lined;
    if (!line) return seat_default(pass, gap, comment);

    const open = coded_first(pass, &pass.nodes[body]) orelse return null;

    return switch (pass.nodes[body].kind) {
        .empty_statement, .statement_block => seat_after(open, comment),
        else => if (pass.tokens[gap.after].is_punctuation(.paren_close))
            seat_after(gap.after, comment)
        else
            null,
    };
}

fn seat_clause(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .for_statement);
    assert(gap.following != none);

    const body = child_last(pass, gap.enclosing);
    const following = clause_after(pass, gap.following);
    const preceding = clause_before(pass, gap);
    const blocked = following == body and pass.nodes[body].kind == .statement_block;
    const hollow = following == body and emptied(pass, body);

    if (preceding == none) {
        if (hollow) return seat_hollow(pass, gap, comment);
    } else {
        const last = pass.nodes[preceding].token_end - 1;
        const anchor = if (comment.lined) last else clause_last(pass, preceding);
        const settles = blocked and comment.position == .own_line;
        const between = punctuated(pass, gap.before, ";") and punctuated(pass, gap.after, ";");
        const trails = hollow or comment.position == .end_of_line;
        const kept = settles and between;
        if (kept) return null;
        if (settles) return seat_settled(last, comment);
        if (trails) return seat_after(anchor, comment);
    }

    const start = pass.nodes[following].token_start;
    const stop = if (start > comment.token) start else gap.after;
    var held = gap.*;
    var pending = comment.*;

    held.following = following;
    held.preceding = if (punctuated(pass, gap.before, ";")) none else preceding;
    pending.lines_after = lines_pending(pass, comment, stop);

    var seat = seat_default(pass, &held, &pending) orelse return null;
    const tokens_held = pass.nodes[body].token_end - pass.nodes[body].token_start;
    const ends_line = blocked and !comment.lined and pending.lines_after == 1;
    const joins_block = ends_line and tokens_held == 2;

    if (blocked) seat.breaks = false;
    if (joins_block) seat.lines_after = @intFromBool(stacked(pass, comment));

    return seat;
}

fn stacked(pass: *const Pass, comment: *const Comment) bool {
    assert(comment.token > 0);
    assert(comment.token + 1 < pass.tokens.len);

    const below = pass.tokens[comment.token + 1].kind == .comment;
    const above = pass.tokens[comment.token - 1].kind == .comment;

    if (below) return true;
    return above and comment.lines_before > 0;
}

fn seat_hollow(pass: *const Pass, gap: *const Gap, comment: *const Comment) Seat {
    assert(pass.nodes[gap.enclosing].kind == .for_statement);
    assert(pass.nodes[gap.enclosing].parent != none);

    var raised = comment.*;

    const lined = switch (pass.nodes[pass.nodes[gap.enclosing].parent].kind) {
        .program, .statement_block, .switch_case, .switch_default => true,
        else => false,
    };

    if (lined) raised.lines_after = @max(raised.lines_after, 1);

    return seat_above(pass, gap, &raised);
}

fn clause_after(pass: *const Pass, first: u32) u32 {
    assert(first != none);
    assert(first < pass.nodes.len);

    var held = first;

    for (0..loop_clause_max) |_| {
        const after = pass.nodes[held].sibling_next;
        if (after == none) break;
        if (!emptied(pass, held)) break;

        held = after;
    }

    return held;
}

fn clause_before(pass: *const Pass, gap: *const Gap) u32 {
    assert(pass.nodes[gap.enclosing].kind == .for_statement);
    assert(gap.following != none);

    var child = pass.nodes[gap.enclosing].child_first;
    var held: u32 = none;

    for (0..loop_clause_max) |_| {
        if (child == none) break;
        if (child == gap.following) break;
        if (!emptied(pass, child)) held = child;

        child = pass.nodes[child].sibling_next;
    }

    return held;
}

fn clause_last(pass: *const Pass, index: u32) u32 {
    assert(index < pass.nodes.len);
    assert(!emptied(pass, index));

    const last = pass.nodes[index].token_end - 1;
    const semicolon = punctuated(pass, last, ";");
    const coded = if (semicolon) coded_before(pass, last) else last;

    assert(coded <= last);

    return coded;
}

fn seat_initial(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .for_in_statement);
    assert(gap.following != none);

    if (comment.lined) return null;

    const first = coded_after(pass, pass.nodes[gap.enclosing].token_start);
    const awaited = punctuated(pass, first, "await");
    const open = if (awaited) coded_after(pass, first) else first;
    const opens = gap.before <= open;
    const anchor = if (opens) coded_after(pass, open) else pass.nodes[gap.following].token_start;

    return seat_near(anchor, comment);
}

fn seat_near(anchor: u32, comment: *const Comment) Seat {
    assert(anchor < none);
    assert(anchor > comment.token);

    return .{
        .after = false,
        .anchor = anchor,
        .breaks = false,
        .inside = false,
        .lines_after = @intFromBool(comment.lined),
        .lines_before = 0,
        .softens = false,
    };
}

fn seat_settled(anchor: u32, comment: *const Comment) Seat {
    assert(anchor < comment.token);
    assert(comment.position == .own_line);

    return .{
        .after = true,
        .anchor = anchor,
        .breaks = false,
        .inside = false,
        .lines_after = @intFromBool(comment.lined),
        .lines_before = 0,
        .softens = false,
    };
}

fn emptied(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);

    const kind = pass.nodes[index].kind;

    assert(kind != .program);

    return kind == .empty_statement;
}

fn seat_member(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.following == none) return seat_default(pass, gap, comment);

    const named = switch (core_kind(pass, gap.following)) {
        .identifier_node, .private_property_identifier, .property_identifier => true,
        else => false,
    };

    const raised = comment.position == .own_line and named;

    if (raised) {
        if (chain_called(pass, gap.enclosing)) return seat_headed_link(pass, gap, comment);

        return seat_above(pass, gap, comment);
    }

    if (comment.lined) {
        const indexing = punctuated(pass, gap.after, "[") and comment.position != .own_line;
        const beyond = named or indexing;
        return if (beyond) seat_beyond(pass, gap, comment) else null;
    }

    return seat_default(pass, gap, comment);
}

fn seat_meta(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(gap.enclosing < pass.nodes.len);
    assert(pass.nodes[gap.enclosing].kind == .meta_property);

    const last = pass.nodes[gap.enclosing].token_end - 1;
    if (!comment.lined) return seat_after(last, comment);

    const next = coded_next(pass, last) orelse return seat_after(last, comment);
    const token = pass.tokens[next];
    const ends = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);

    if (!ends) {
        if (!walk.is_close(token.kind)) return null;
    }

    var seat = seat_after(if (ends) next else last, comment);

    seat.lines_before = 1;

    return seat;
}

fn seat_beyond(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.lined);
    assert(gap.enclosing < pass.nodes.len);

    if (chain_called(pass, gap.enclosing)) return seat_linked(pass, gap, comment);

    var top = unwrapped(pass, gap.enclosing);

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[top].parent;
        if (parent == none) break;
        if (pass.nodes[parent].child_first != top) break;
        if (!links(pass.nodes[parent].kind)) break;

        top = unwrapped(pass, parent);
    }

    if (seat_valued(pass, top, comment)) |seat| return seat;

    const outer = operated_top(pass, top);
    const next = coded_next(pass, pass.nodes[outer].token_end - 1) orelse
        return seat_past(pass, outer, comment);
    const token = pass.tokens[next];
    const ends = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);
    if (ends) return seat_past(pass, outer, comment);

    const parent = pass.nodes[outer].parent;
    if (parent == none) return seat_past(pass, top, comment);

    const listed_in = pass.nodes[parent].kind == .arguments or pass.nodes[parent].kind == .array;
    return seat_past(pass, if (listed_in) outer else top, comment);
}

fn seat_valued(pass: *const Pass, top: u32, comment: *const Comment) ?Seat {
    assert(top < pass.nodes.len);
    assert(comment.lined);

    const parent = pass.nodes[top].parent;
    if (parent == none) return null;

    if (pass.nodes[parent].kind == .assignment_expression) {
        if (pass.nodes[parent].child_first != top) return null;

        const mark = coded_next(pass, pass.nodes[top].token_end - 1) orelse return null;
        return seat_after(mark, comment);
    }

    if (pass.nodes[parent].kind != .for_in_statement) return null;

    const body = child_last(pass, parent);
    if (body == top) return null;
    if (seat_block(pass, body, comment)) |seat| return seat;

    const next = coded_next(pass, pass.nodes[top].token_end - 1) orelse return null;
    if (!pass.tokens[next].is_punctuation(.paren_close)) return null;
    return seat_after(next, comment);
}

fn unwrapped(pass: *const Pass, index: u32) u32 {
    assert(index < pass.nodes.len);
    assert(pass.flags.len == pass.tokens.len);

    var held = index;

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[held].parent;
        if (parent == none) return held;
        if (!parenthesized(pass.nodes[parent].kind)) return held;
        if (pass.flags[pass.nodes[parent].token_start] & flag_paren_open == 0) return held;

        held = parent;
    }

    return held;
}

fn operated_top(pass: *const Pass, top: u32) u32 {
    assert(top < pass.nodes.len);
    assert(links(core_kind(pass, top)));

    var held = top;

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[held].parent;
        if (parent == none) return held;

        const operates = switch (pass.nodes[parent].kind) {
            .as_expression,
            .binary_expression,
            .new_expression,
            .non_null_expression,
            .satisfies_expression,
            .unary_expression,
            .update_expression,
            => true,
            else => false,
        };

        if (!operates) return held;

        held = unwrapped(pass, parent);
    }

    return held;
}

fn links(kind: Kind) bool {
    return kind == .member_expression or kind == .subscript_expression;
}

fn seat_past(pass: *const Pass, top: u32, comment: *const Comment) ?Seat {
    assert(top < pass.nodes.len);
    assert(comment.lined);

    const last = pass.nodes[top].token_end - 1;
    var next = coded_next(pass, last) orelse return seat_after(last, comment);

    for (0..nest_depth_max) |_| {
        if (pass.flags[next] & flag_paren_close == 0) break;

        next = coded_next(pass, next) orelse return null;
    }

    const token = pass.tokens[next];
    const ends = token.is_punctuation(.comma) or token.is_punctuation(.semicolon);

    if (!ends) {
        if (pass.nodes[top].parent == none) return null;
    }

    var seat = seat_after(if (ends) next else last, comment);

    seat.lines_before = 0;

    return seat;
}

fn seat_headed_link(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.position == .own_line);
    assert(links(pass.nodes[gap.enclosing].kind));

    const object = pass.nodes[gap.enclosing].child_first;
    const count = head_links(pass, object) orelse return null;
    const last = head_last(pass, .{ .count = count, .object = object });
    if (last == object) return null;
    if (comment.lined) return seat_past(pass, last, comment);
    if (comment.lines_after > 0) return null;

    var seat = stays(pass, comment);

    seat.lines_before = 0;

    return seat;
}

fn head_last(pass: *const Pass, head: Head) u32 {
    const object = head.object;
    const count = head.count;

    assert(object < pass.nodes.len);
    assert(count > 0);

    var last = object;

    for (0..nest_depth_max) |_| {
        const link = pass.nodes[unwrapped(pass, last)].parent;
        if (!links(pass.nodes[link].kind)) break;

        const wrapped = unwrapped(pass, link);
        const beyond = pass.nodes[wrapped].parent;
        const followed = pass.nodes[beyond].child_first == wrapped;
        const linked_on = followed and links(pass.nodes[beyond].kind);
        const indexed = count == 1 and last == object and number_indexed(pass, link);
        const held = linked_on or indexed;
        if (!held) break;

        last = link;
    }

    return last;
}

fn seat_linked(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(links(pass.nodes[gap.enclosing].kind));
    assert(comment.lined);

    const object = pass.nodes[gap.enclosing].child_first;
    const count = head_links(pass, object) orelse return null;
    const last = head_last(pass, .{ .count = count, .object = object });
    if (last != object) return seat_past(pass, last, comment);
    if (!head_merges(pass, .{ .count = count, .object = object })) return null;
    if (pass.tokens[comment.token + 1].kind == .comment) return null;
    return seat_past(pass, tail_first(pass, gap.enclosing), comment);
}

fn number_indexed(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);

    const node = &pass.nodes[index];
    if (node.kind != .subscript_expression) return false;

    const last = child_last(pass, index);
    if (last == none) return false;
    return pass.nodes[last].kind == .number;
}

fn head_links(pass: *const Pass, object: u32) ?u32 {
    assert(object < pass.nodes.len);

    var at = object;
    var called = false;
    var count: u32 = 1;

    for (0..nest_depth_max) |_| {
        const node = &pass.nodes[at];

        const calls = node.kind == .call_expression or
            node.kind == .non_null_expression or
            number_indexed(pass, at);

        if (calls) {
            called = true;
        } else if (links(node.kind)) {
            if (called) return null;
        } else {
            return count;
        }

        count += 1;
        at = node.child_first;
    }

    return null;
}

fn head_merges(pass: *const Pass, head: Head) bool {
    const object = head.object;
    const count = head.count;

    assert(object < pass.nodes.len);
    assert(count > 0);

    const node = &pass.nodes[object];
    if (node.kind == .this) return true;

    const text = pass.tokens[node.token_end - 1].text(pass.source);

    if (count > 1) {
        if (node.kind != .member_expression) return false;
        return factory_named(text);
    }

    if (node.kind != .identifier_node) return false;
    if (factory_named(text)) return true;
    if (text.len > indent_width) return false;

    var top = object;

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[top].parent;
        if (parent == none) return false;
        if (pass.nodes[parent].kind == .expression_statement) return true;
        if (pass.nodes[parent].child_first != top) return false;

        const linked_on = links(pass.nodes[parent].kind) or
            pass.nodes[parent].kind == .call_expression or
            pass.nodes[parent].kind == .non_null_expression;

        if (!linked_on) return false;

        top = parent;
    }

    return false;
}

fn factory_named(text: []const u8) bool {
    assert(text.len > 0);

    if (std.ascii.isUpper(text[0])) return true;

    for (text) |byte| {
        if (byte == '$') continue;
        if (byte != '_') return false;
    }

    return true;
}

fn tail_first(pass: *const Pass, member: u32) u32 {
    assert(member < pass.nodes.len);
    assert(links(pass.nodes[member].kind));

    var called = false;
    var last = member;

    for (0..nest_depth_max) |_| {
        const outer = unwrapped(pass, last);
        const parent = pass.nodes[outer].parent;
        if (parent == none) break;
        if (pass.nodes[parent].child_first != outer) break;

        const calls = pass.nodes[parent].kind == .call_expression;

        const held = calls or
            pass.nodes[parent].kind == .non_null_expression or
            number_indexed(pass, parent) or
            (!called and links(pass.nodes[parent].kind));

        if (!held) break;

        called = called or calls;
        last = parent;
    }

    return last;
}

fn seat_tested(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(gap.enclosing < pass.nodes.len);
    assert(pass.nodes[gap.enclosing].kind == .arguments);

    if (!comment.lined) return null;
    if (gap.following != none) return null;
    if (!test_argued(pass, gap.enclosing)) return null;

    const called = pass.nodes[gap.enclosing].parent;
    if (called == none) return null;
    if (!test_called(pass, called)) return null;

    var top = called;

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[top].parent;
        if (parent == none) break;
        if (pass.nodes[parent].child_first != top) break;

        switch (pass.nodes[parent].kind) {
            .call_expression, .member_expression => top = parent,
            else => break,
        }
    }

    const last = pass.nodes[top].token_end - 1;
    const next = coded_next(pass, last) orelse return seat_after(last, comment);
    const token = pass.tokens[next];
    if (token.is_punctuation(.semicolon)) return seat_after(next, comment);
    if (token.is_punctuation(.comma)) return seat_after(next, comment);
    return seat_after(last, comment);
}

fn test_argued(pass: *const Pass, arguments: u32) bool {
    assert(arguments < pass.nodes.len);
    assert(pass.nodes[arguments].kind == .arguments);

    const title = pass.nodes[arguments].child_first;
    if (title == none) return false;

    switch (pass.nodes[title].kind) {
        .string_node, .template_string => {},
        else => return false,
    }

    const body = pass.nodes[title].sibling_next;
    if (body == none) return false;

    const functioned = pass.nodes[body].kind == .arrow_function or
        pass.nodes[body].kind == .function_expression;

    if (!functioned) return false;

    const limit = pass.nodes[body].sibling_next;
    if (limit == none) return true;
    if (pass.nodes[limit].kind != .number_node) return false;
    return pass.nodes[limit].sibling_next == none;
}

fn test_called(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);
    assert(pass.nodes[index].kind == .call_expression);

    var names: [test_names.name_max][]const u8 = @splat("");
    var count: u32 = 0;
    var held = pass.nodes[index].child_first;

    for (0..test_names.name_max) |_| {
        if (held == none) return false;

        const node = &pass.nodes[held];

        names[count] = pass.tokens[node.token_end - 1].text(pass.source);
        count += 1;

        if (node.kind == .identifier_node) return test_names.listed(names[0..count]);
        if (node.kind != .member_expression) return false;

        held = node.child_first;
    }

    assert(count == test_names.name_max);

    return false;
}

fn chain_called(pass: *const Pass, index: u32) bool {
    assert(index < pass.nodes.len);

    var at = index;

    for (0..nest_depth_max) |_| {
        at = unwrapped(pass, at);

        const parent = pass.nodes[at].parent;
        if (parent == none) return false;
        if (pass.nodes[parent].child_first != at) return false;

        switch (pass.nodes[parent].kind) {
            .call_expression => return true,
            .member_expression, .non_null_expression, .subscript_expression => at = parent,
            else => return false,
        }
    }

    return false;
}

fn seat_jump(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(comment.token > gap.before);
    assert(comment.token < gap.after);

    if (gap.following == none) {
        if (gap.preceding == none) return null;
        return seat_tailed(pass, gap.preceding, comment);
    }

    if (jsx(core_kind(pass, gap.following))) return null;
    if (punctuated(pass, gap.before, "*")) return seat_default(pass, gap, comment);

    const following = &pass.nodes[gap.following];
    const text = pass.tokens[comment.token].text(pass.source);
    const tall = std.mem.findScalar(u8, text, '\n') != null;
    const forced = comment.lined or comment.lines_after > 0 or tall;
    if (following.token_start > comment.token) return null;
    if (!forced) return seat_default(pass, gap, comment);

    return seat_wrapped(pass, .{ .forced = true, .operand = gap.following }, comment);
}

fn seat_unary(pass: *const Pass, gap: *const Gap, comment: *const Comment) ?Seat {
    assert(pass.nodes[gap.enclosing].kind == .unary_expression);
    assert(comment.token < gap.after);

    if (gap.following == none) return null;

    const stretch = stretch_of(pass, gap.following);
    const forced = comment.lined or comment_parted(pass, comment, stretch);

    return seat_wrapped(pass, .{ .forced = forced, .operand = gap.following }, comment);
}

fn unary_operand(pass: *const Pass, index: u32) ?u32 {
    assert(index < pass.nodes.len);
    assert(pass.nodes.len < none);

    var operand = index;

    for (0..nest_depth_max) |_| {
        const parent = pass.nodes[operand].parent;
        if (parent == none) return null;
        if (pass.nodes[parent].kind == .unary_expression) return operand;
        if (!parenthesized(pass.nodes[parent].kind)) return null;

        operand = parent;
    }

    return null;
}

fn seat_wrapped(
    pass: *const Pass,
    wrapped: struct { forced: bool, operand: u32 },
    comment: *const Comment,
) Seat {
    assert(wrapped.operand < pass.nodes.len);
    assert(comment.token < pass.tokens.len);

    const forced = wrapped.forced;
    const operand = &pass.nodes[wrapped.operand];
    const open = operand.token_start;
    const covered = parenthesized(operand.kind) and pass.flags[open] & flag_paren_open != 0;
    const lines = @max(comment.lines_after, @intFromBool(comment.lined));

    if (!covered) {
        pass.flags[open] |= flag_wrap_open;
        pass.flags[operand.token_end - 1] |= flag_wrap_close;
    }

    return .{
        .after = covered,
        .anchor = open,
        .breaks = forced and !covered,
        .inside = true,
        .lines_after = if (forced) lines else 0,
        .lines_before = @intFromBool(forced and covered),
        .softens = false,
    };
}

fn rewritten(writer: *Writer) error{Overflow}!void {
    assert(writer.pushed == 0);
    assert(writer.firsts.len == writer.pass.tokens.len);

    const pass = writer.pass;
    var cut = false;
    var ends = false;
    var previous: u32 = none;
    var trailed = false;
    var written: u32 = 0;

    for (pass.tokens, 0..) |token, index| {
        if (token.length == 0) continue;

        const position: u32 = @intCast(index);

        if (pass.anchors[index] != none) {
            cut = true;
            written = token.end();

            continue;
        }

        const gap = pass.source[written..token.offset];
        const joins_line = cut and pass.flags[index] & flag_line_before == 0;
        const squeezed = tightens(pass, .{ .after = position, .before = previous });
        const lines = !joins_line and !squeezed and std.mem.findScalar(u8, gap, '\n') != null;
        const tight = squeezed and !trailed;
        const parted = ends and !lines;
        const suffixed = parted and suffix_joined(pass, .{ .after = position, .before = previous });

        if (parted) {
            try writer.out.push(if (suffixed) " " else "\n");
        } else if (tight) {
            assert(writer.out.count() > 0);
        } else {
            const spaced = joins_line or gap.len == 0 or squeezed;
            const collapsed = spaced and (cut or (trailed and gap.len > 0));
            const shut = walk.is_close(token.kind) or token.kind == .block_end;

            try writer.out.push(if (!collapsed) gap else if (shut) "" else " ");
        }

        const started = (ends and !suffixed) or (lines and !tight);

        if (pass.flags[index] & flag_wrap_open != 0) try writer.out.push("(");

        const leads = listed(writer, position, .{ .held = 0, .side = 0 });

        if (leads) try listed_before(writer, position, started);

        const tagged = tag_spaced(token, pass.source);

        if (tagged) {
            ends = try tag_written(writer, token.text(pass.source));
        } else {
            try writer.out.push(token.text(pass.source));
        }

        ends = try closed_after(writer, position) or (tagged and ends);
        trailed = listed(writer, position, .{ .held = 0, .side = flag_after });
        cut = false;
        previous = position;
        written = token.end();
    }

    try writer.out.push(pass.source[written..]);

    assert(writer.out.count() > 0);
}

fn tag_written(writer: *Writer, text: []const u8) error{Overflow}!bool {
    assert(text.len > 2);
    assert(writer.pass.source.len >= text.len);

    const closing = text[0] == '<';
    var ends = false;
    var scan: usize = 1;

    if (closing) try writer.out.push("</");

    for (0..text.len) |_| {
        const rest = text[scan .. text.len - 1];
        const at = std.mem.findScalar(u8, rest, '/') orelse break;
        const size = comment_size(rest[at..]);
        const separator = if (ends) "\n" else " ";

        if (closing) try writer.out.push(separator);

        try writer.out.push(rest[at..][0..size]);

        ends = std.mem.startsWith(u8, rest[at..], "//");
        scan += at + size;

        if (!closing) try writer.out.push(if (ends) "\n" else " ");
    }

    if (!closing) try writer.out.push("/>");
    return closing and ends;
}

fn comment_size(text: []const u8) usize {
    assert(text.len >= 2);
    assert(text[0] == '/');

    if (text[1] == '/') return std.mem.findScalar(u8, text, '\n') orelse text.len;

    const shut = std.mem.find(u8, text, "*/") orelse return text.len;
    const size = shut + 2;

    assert(size <= text.len);

    return size;
}

fn token_lined(pass: *const Pass, token: u32) bool {
    assert(token < pass.tokens.len);
    assert(pass.flags.len == pass.tokens.len);

    if (pass.tokens[token].kind != .comment) return false;
    return std.mem.startsWith(u8, pass.tokens[token].text(pass.source), "//");
}

fn suffix_joined(pass: *const Pass, bounds: Bounds) bool {
    assert(bounds.before < bounds.after);
    assert(bounds.after < pass.tokens.len);

    if (!token_lined(pass, bounds.after)) return false;
    if (opening(pass.tokens[bounds.before])) return false;
    return !tag_spaced(pass.tokens[bounds.before], pass.source);
}

fn tightens(pass: *const Pass, bounds: Bounds) bool {
    assert(bounds.after < pass.tokens.len);

    if (bounds.before == none) return false;
    if (pass.tokens[bounds.before].kind == .comment) return false;

    assert(bounds.before < bounds.after);

    const opens = pass.flags[bounds.before];
    const closes = pass.flags[bounds.after];
    const opens_tight = opens & flag_paren_open != 0 and opens & flag_tight != 0;
    const closes_tight = closes & flag_paren_close != 0 and closes & flag_tight != 0;
    return opens_tight or closes_tight;
}

fn closed_after(writer: *Writer, position: u32) error{Overflow}!bool {
    assert(position < writer.pass.tokens.len);
    assert(writer.firsts.len == writer.pass.tokens.len);

    const wraps = writer.pass.flags[position] & flag_wrap_close != 0;
    if (!wraps) return try listed_after(writer, position, .any);

    const ends = try listed_after(writer, position, .inside);

    try writer.out.push(if (ends) "\n)" else ")");

    return try listed_after(writer, position, .outside);
}

fn listed(writer: *const Writer, anchor: u32, wanted: struct { held: u16, side: u16 }) bool {
    assert(anchor < writer.firsts.len);
    assert(wanted.side == 0 or wanted.side == flag_after);

    const mask = flag_after | wanted.held;
    const sought = wanted.side | wanted.held;
    var held = writer.firsts[anchor];

    for (0..writer.nexts.len) |_| {
        if (held == none) return false;
        if (writer.pass.flags[held] & mask == sought) return true;

        held = writer.nexts[held];
    }

    return false;
}

fn listed_after(writer: *Writer, anchor: u32, side: Listed) error{Overflow}!bool {
    assert(anchor < writer.firsts.len);
    assert(writer.nexts.len == writer.firsts.len);

    const pass = writer.pass;
    const opens = opening(pass.tokens[anchor]);
    var ends = false;

    for ([_]bool{ false, true }) |suffixes| {
        var held = writer.firsts[anchor];

        for (0..writer.nexts.len) |_| {
            if (held == none) break;

            const flags = pass.flags[held];
            const starts = flags & flag_line_before != 0;
            const suffixed = !opens and (starts or token_lined(pass, held));
            const listing = listed_side(flags, side) and suffixed == suffixes;

            if (listing) {
                const blank = flags & flag_lines_before != 0;
                const parted = starts or (opens and ends);
                const gap = if (nestled(pass, held)) "" else " ";

                try writer.out.push(if (blank) "\n\n" else if (parted) "\n" else gap);
                try writer.out.push(pass.tokens[held].text(pass.source));

                ends = flags & flag_line_after != 0;
                writer.pushed += 1;
            }

            held = writer.nexts[held];
        }
    }

    return ends;
}

fn nestled(pass: *const Pass, comment: u32) bool {
    assert(comment > 0);
    assert(comment < pass.tokens.len);

    const above = pass.tokens[comment - 1];
    if (above.kind != .comment) return false;
    return walk.comments_nestled(pass.source, .{ .above = above, .below = pass.tokens[comment] });
}

fn opening(token: Token) bool {
    if (token.kind == .block_start) return true;
    if (token.is_punctuation(.bracket_open)) return true;
    return token.is_punctuation(.paren_open);
}

fn listed_side(flags: u16, side: Listed) bool {
    if (flags & flag_after == 0) return false;

    return switch (side) {
        .any => true,
        .inside => flags & flag_inside != 0,
        .outside => flags & flag_inside == 0,
    };
}

fn listed_before(writer: *Writer, anchor: u32, started: bool) error{Overflow}!void {
    assert(anchor < writer.firsts.len);
    assert(writer.nexts.len == writer.firsts.len);

    const pass = writer.pass;
    var ends = started;
    var held = writer.firsts[anchor];

    for (0..writer.nexts.len) |_| {
        if (held == none) break;

        const flags = pass.flags[held];

        if (flags & flag_after == 0) {
            const blank = flags & flag_lines_after != 0;
            const parts = !ends and flags & flag_line_before != 0;
            const raised = flags & flag_lines_before != 0;
            const next = writer.nexts[held];
            const joined = next != none and nestled(pass, next);
            const gap = if (joined) "" else " ";

            if (parts) try writer.out.push(if (raised) "\n\n" else "\n");

            ends = flags & flag_line_after != 0;
            writer.pushed += 1;

            try writer.out.push(pass.tokens[held].text(pass.source));
            try writer.out.push(if (blank) "\n\n" else if (ends) "\n" else gap);
        }

        held = writer.nexts[held];
    }
}

const std = @import("std");
const assert = std.debug.assert;
const Index = @import("../../text.zig").line_index.LineIndex;
const Kind = @import("../../syntax.zig").python.Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../../syntax.zig").Token;
const TreeType = @import("../../syntax.zig").tree.TreeType;
const Tree = TreeType(Kind);

pub const AliasTarget = struct {
    position: u32,
    statement: u32,
};

pub const ArgumentTarget = struct {
    call: u32,
    position: u32,
};

pub const Deletion = union(enum) {
    remove: Span,
    replace: Span,
};

pub const Padding = struct {
    after: bool,
    before: bool,
};

pub const Replacement = struct {
    source: []const u8,
    span: Span,
    text: []const u8,
};

pub const WidthBudget = struct {
    line_width: u32,
    tab_width: u32,
    width: u32,
};

const BytePair = struct {
    one: ?u8,
    two: ?u8,
};

const ChildFilter = struct {
    kind: ?Kind,
    node: u32,
    skip: u32,
};

const GapSlot = struct {
    count: u32,
    position: u32,
};

const NeighbourQuery = struct {
    kind: ?Kind,
    node: u32,
    position: u32,
    skip: u32,
};

const Neighbours = struct {
    current: Span,
    following: Span,
    previous: Span,
};

pub fn statement_deletion(
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    statement: u32,
    index: *const Index,
) Deletion {
    assert(statement < tree.count());
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const span = tree.at(statement).span(Token, tokens);

    assert(span.end() <= source.len);

    if (is_only_statement(tree, statement)) return .{ .replace = span };

    if (semicolon_after(source, span.end())) |after| {
        const end = blanks_forward(source, after + 1);

        assert(end > span.end());

        return .{ .remove = .{ .offset = span.offset, .length = end - span.offset } };
    }

    if (has_leading_content(source, index, span.offset)) return .{ .remove = span };
    return .{ .remove = whole_lines_of(source, index, span) };
}

pub fn alias_removal(
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    target: AliasTarget,
    index: *const Index,
) Deletion {
    assert(target.statement < tree.count());
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const filter: ChildFilter = .{ .kind = .alias, .node = target.statement, .skip = 0 };
    const alias_count = child_count(tree, filter);

    assert(target.position < alias_count);

    if (alias_count == 1) return statement_deletion(source, tokens, tree, target.statement, index);

    const query: NeighbourQuery = .{
        .kind = .alias,
        .node = target.statement,
        .position = target.position,
        .skip = 0,
    };

    const neighbours = neighbour_spans(tree, tokens, query);
    const parenthesized = is_parenthesized_import(tokens, tree, target.statement);

    const gap = removal_span(
        source,
        index,
        &neighbours,
        .{ .count = alias_count, .position = target.position },
        parenthesized,
    );

    assert(gap.end() <= source.len);

    return .{ .remove = gap };
}

pub fn argument_removal(
    source: []const u8,
    tokens: []const Token,
    tree: *const Tree,
    target: ArgumentTarget,
    index: *const Index,
) Span {
    assert(target.call < tree.count());
    assert(source.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    const filter: ChildFilter = .{ .kind = null, .node = target.call, .skip = 1 };
    const argument_count = child_count(tree, filter);

    assert(target.position < argument_count);

    const query: NeighbourQuery = .{
        .kind = null,
        .node = target.call,
        .position = target.position,
        .skip = 1,
    };

    const neighbours = neighbour_spans(tree, tokens, query);

    const gap = removal_span(
        source,
        index,
        &neighbours,
        .{ .count = argument_count, .position = target.position },
        true,
    );

    assert(gap.offset <= neighbours.current.offset);
    assert(gap.end() >= neighbours.current.end());

    return gap;
}

pub fn fits(
    source: []const u8,
    index: *const Index,
    span: Span,
    budget: WidthBudget,
) bool {
    assert(budget.tab_width > 0);
    assert(span.end() <= source.len);
    assert(budget.width < std.math.maxInt(u32));

    const line_head = index.line_of(span.offset);
    const line_tail = index.line_of(span.end() - @intFromBool(span.length > 0));
    const start = index.line_start(line_head);
    const end = index.line_end(line_tail, source);

    assert(start <= span.offset);
    assert(span.end() <= end);

    const head = columns_of(source[start..span.offset], budget.tab_width);
    const tail = columns_of(without_ending(source[span.end()..end]), budget.tab_width);

    return head + budget.width + tail <= budget.line_width;
}

pub fn padding(replacement: *const Replacement) Padding {
    assert(replacement.span.end() <= replacement.source.len);
    assert(replacement.source.len <= std.math.maxInt(u32));
    assert(replacement.text.len <= std.math.maxInt(u32));

    const span = replacement.span;
    const source = replacement.source;
    const byte_before: ?u8 = if (span.offset > 0) source[span.offset - 1] else null;
    const byte_after: ?u8 = if (span.end() < source.len) source[span.end()] else null;
    var replacement_head: ?u8 = null;
    var replacement_tail: ?u8 = null;

    if (replacement.text.len > 0) {
        replacement_head = replacement.text[0];
        replacement_tail = replacement.text[replacement.text.len - 1];
    }

    const result: Padding = .{
        .after = both_words(.{ .one = byte_after, .two = replacement_tail }),
        .before = both_words(.{ .one = byte_before, .two = replacement_head }),
    };

    if (replacement.text.len == 0) {
        assert(!result.after);
        assert(!result.before);
    }

    return result;
}

fn both_words(pair: BytePair) bool {
    if (pair.one == null) return false;
    if (pair.two == null) return false;

    const left = pair.one.?;
    const right = pair.two.?;

    return is_word(left) and is_word(right);
}

fn is_only_statement(tree: *const Tree, statement: u32) bool {
    assert(statement < tree.count());

    const parent = tree.parent_of(statement) orelse return false;

    assert(parent < statement);

    if (tree.kind_at(parent) != .block) return false;
    return child_count(tree, .{ .kind = null, .node = parent, .skip = 0 }) == 1;
}

fn has_leading_content(source: []const u8, index: *const Index, offset: u32) bool {
    assert(offset <= source.len);

    const start = index.line_start(index.line_of(offset));

    assert(start <= offset);

    return !is_blank(source[start..offset]);
}

fn whole_lines_of(source: []const u8, index: *const Index, span: Span) Span {
    assert(span.end() <= source.len);

    const line_head = index.line_of(span.offset);
    const start = index.line_start(line_head);
    const line_tail = index.line_of(span.end() - @intFromBool(span.length > 0));
    const end = index.line_end(line_tail, source);

    assert(start <= span.offset);
    assert(span.end() <= end);

    return .{ .offset = start, .length = end - start };
}

fn semicolon_after(source: []const u8, offset: u32) ?u32 {
    assert(offset <= source.len);

    const end = blanks_forward(source, offset);

    assert(end >= offset);

    if (end < source.len) {
        if (source[end] == ';') return end;
    }

    return null;
}

fn blanks_forward(source: []const u8, offset: u32) u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(offset < std.math.maxInt(u32));

    var end: u32 = @min(offset, @as(u32, @intCast(source.len)));

    while (end < source.len) : (end += 1) {
        assert(end >= offset);

        if (source[end] != '\t') {
            if (source[end] != ' ') break;
        }
    }

    assert(end <= source.len);

    return end;
}

fn is_blank(bytes: []const u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));

    for (bytes) |byte| {
        if (byte != '\t') {
            if (byte != ' ') return false;
        }
    }

    return true;
}

fn is_word(byte: u8) bool {
    if (byte < '0') return false;

    const result = std.ascii.isAlphanumeric(byte) or byte == '_' or byte >= 0x80;

    if (byte == ' ') assert(!result);

    return result;
}

fn without_ending(bytes: []const u8) []const u8 {
    assert(bytes.len <= std.math.maxInt(u32));

    var end = bytes.len;

    while (end > 0) : (end -= 1) {
        assert(end <= bytes.len);

        if (bytes[end - 1] != '\n') {
            if (bytes[end - 1] != '\r') break;
        }
    }

    assert(end <= bytes.len);

    return bytes[0..end];
}

fn columns_of(bytes: []const u8, tab_width: u32) u32 {
    assert(tab_width > 0);
    assert(bytes.len <= std.math.maxInt(u32));

    var found: u32 = 0;

    for (bytes) |byte| {
        found += if (byte == '\t') tab_width else 1;
    }

    assert(found >= bytes.len);

    return found;
}

fn neighbour_spans(tree: *const Tree, tokens: []const Token, query: NeighbourQuery) Neighbours {
    assert(query.node < tree.count());
    assert(tokens.len <= std.math.maxInt(u32));
    assert(query.position < std.math.maxInt(u32));
    if (query.kind) |held| assert(held.is_node());

    var result: Neighbours = .{ .current = .empty, .following = .empty, .previous = .empty };
    var at: u32 = 0;
    var seen: u32 = 0;
    var child = tree.child_first_of(query.node);

    for (0..tree.count()) |_| {
        const index = child orelse break;
        const held = tree.at(index);

        if (kind_matches(held.kind, query.kind)) {
            if (seen >= query.skip) {
                if (at + 1 == query.position) result.previous = held.span(Token, tokens);
                if (at == query.position) result.current = held.span(Token, tokens);
                if (at == query.position + 1) result.following = held.span(Token, tokens);

                at += 1;
            }

            seen += 1;
        }

        child = tree.sibling_next_of(index);
    }

    assert(child == null);
    assert(at > query.position);

    return result;
}

fn kind_matches(held: Kind, wanted: ?Kind) bool {
    if (wanted == null) return true;
    assert(held.is_node());

    const kind = wanted.?;
    return held == kind;
}

fn child_count(tree: *const Tree, filter: ChildFilter) u32 {
    assert(filter.node < tree.count());
    if (filter.kind) |held| assert(held.is_node());

    var found: u32 = 0;
    var child = tree.child_first_of(filter.node);

    for (0..tree.count()) |_| {
        const index = child orelse break;

        if (kind_matches(tree.kind_at(index), filter.kind)) found += 1;

        child = tree.sibling_next_of(index);
    }

    assert(child == null);
    assert(found <= tree.count());

    return found -| filter.skip;
}

fn is_parenthesized_import(tokens: []const Token, tree: *const Tree, statement: u32) bool {
    assert(statement < tree.count());
    assert(tokens.len <= std.math.maxInt(u32));

    if (tree.kind_at(statement) != .import_from) return false;

    const held = tree.at(statement);

    assert(held.token_start <= held.token_end);
    assert(held.token_end <= tokens.len);

    for (tokens[held.token_start..held.token_end]) |token| {
        if (token.is_punctuation(.paren_open)) return true;
    }

    return false;
}

fn removal_span(
    source: []const u8,
    index: *const Index,
    neighbours: *const Neighbours,
    slot: GapSlot,
    parenthesized: bool,
) Span {
    assert(slot.position < slot.count);
    assert(neighbours.current.end() <= source.len);

    if (slot.position + 1 < slot.count) {
        assert(neighbours.following.offset >= neighbours.current.offset);

        const line_next = index.line_of(neighbours.following.offset);
        const line_end_current = index.line_of(
            neighbours.current.end() - @intFromBool(neighbours.current.length > 0),
        );

        if (line_next > line_end_current) {
            if (item_line_span(source, index, neighbours.current, true)) |span| return span;
        }

        return .{
            .offset = neighbours.current.offset,
            .length = neighbours.following.offset - neighbours.current.offset,
        };
    }

    if (slot.position > 0) {
        assert(neighbours.current.end() >= neighbours.previous.end());

        if (parenthesized) {
            const line_end_previous = index.line_of(
                neighbours.previous.end() - @intFromBool(neighbours.previous.length > 0),
            );

            const line_start_current = index.line_of(neighbours.current.offset);

            if (line_start_current > line_end_previous) {
                if (item_line_span(source, index, neighbours.current, false)) |span| return span;
            }
        }

        return .{
            .offset = neighbours.previous.end(),
            .length = neighbours.current.end() - neighbours.previous.end(),
        };
    }

    return neighbours.current;
}

fn item_line_span(
    source: []const u8,
    index: *const Index,
    current: Span,
    require_comma: bool,
) ?Span {
    assert(current.end() <= source.len);

    const line_head = index.line_of(current.offset);
    const line_tail = index.line_of(current.end() - @intFromBool(current.length > 0));
    const head_start = index.line_start(line_head);
    const tail_end = index.line_end(line_tail, source);

    assert(head_start <= current.offset);
    assert(current.end() <= tail_end);

    if (!is_blank(source[head_start..current.offset])) return null;

    const after_blanks = blanks_forward(source, current.end());
    const has_comma = after_blanks < tail_end and source[after_blanks] == ',';

    if (require_comma) {
        if (!has_comma) return null;
    }

    const after_comma = if (has_comma) after_blanks + 1 else current.end();
    const after_separator = blanks_forward(source, after_comma);
    const owns_tail = after_separator >= tail_end or
        source[after_separator] == '\n' or
        source[after_separator] == '\r' or
        source[after_separator] == '#';

    if (owns_tail) return .{ .offset = head_start, .length = tail_end - head_start };
    if (require_comma) return null;
    return .{ .offset = head_start, .length = after_comma - head_start };
}

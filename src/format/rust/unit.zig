const std = @import("std");
const assert = std.debug.assert;
const Config = @import("shape.zig").Config;
pub const Kind = @import("../../syntax.zig").rust.Kind;
pub const Node = @import("../../syntax.zig").tree.TreeType(Kind).Node;
const Token = @import("../../syntax.zig").Token;

pub const Range = struct {
    end: u32,
    start: u32,

    pub fn empty(range: Range) bool {
        assert(range.start <= range.end);

        return range.start == range.end;
    }
};

pub const Attribute = struct {
    doc: bool,
    first: u32,
    last: u32,
    node: u32,
};

pub const Attributes = struct {
    end: u32,
    inner: bool,
    position: u32,
    unit: *const Unit,

    pub fn next(attributes: *Attributes) ?Attribute {
        const unit = attributes.unit;

        assert(attributes.position <= unit.raw.len);
        assert(attributes.end <= unit.raw.len);

        for (attributes.position..attributes.end) |at| {
            const position: u32 = @intCast(at);

            if (unit.is_comment(position)) continue;

            switch (unit.raw[position]) {
                .doc_comment => {
                    if (unit.doc_is_inner(position) != attributes.inner) return null;

                    attributes.position = position + 1;

                    return .{ .doc = true, .first = position, .last = position, .node = 0 };
                },
                .pound => {
                    const node = unit.attribute_at(position) orelse return null;
                    const last = unit.last(node);
                    if (unit.attribute_is_inner(node) != attributes.inner) return null;

                    attributes.position = last + 1;

                    return .{ .doc = false, .first = position, .last = last, .node = node };
                },
                else => return null,
            }
        }

        return null;
    }
};

pub const Children = struct {
    node: ?u32,
    unit: *const Unit,

    pub fn next(children: *Children) ?u32 {
        const node = children.node orelse return null;

        assert(node < children.unit.nodes.len);

        children.node = children.unit.sibling(node);

        return node;
    }
};

pub const Origin = struct {
    node: u32,
    unit: u32,
};

pub const Parts = struct {
    children: Children,

    pub fn next(parts: *Parts) ?u32 {
        const unit = parts.children.unit;

        return for (0..unit.nodes.len) |_| {
            const child = parts.children.next() orelse break null;
            if (unit.kind(child) != .attribute) break child;
        } else null;
    }
};

pub const Unit = struct {
    attributes: []const u32,
    comments: []const u32,
    config: Config,
    definition: bool,
    entry: u32,
    failed: bool,
    nodes: []const Node,
    origin: ?Origin,
    raw: []const Kind,
    refusal: ?u32,
    skips: bool,
    source: []const u8,
    tokens: []const Token,

    pub fn attribute_at(unit: *const Unit, position: u32) ?u32 {
        assert(position < unit.raw.len);

        const index = unit.attribute_index(position) orelse return null;
        const node = unit.attributes[index];

        return if (unit.nodes[node].token_start == position) node else null;
    }

    fn attribute_ending(unit: *const Unit, position: u32) ?u32 {
        assert(position < unit.raw.len);

        const index = unit.attribute_index(position) orelse return null;
        const node = unit.attributes[index];

        return if (unit.last(node) == position) node else null;
    }

    fn attribute_index(unit: *const Unit, position: u32) ?usize {
        assert(position < unit.raw.len);

        var low: u32 = 0;
        var high: u32 = @intCast(unit.attributes.len);

        for (0..64) |_| {
            if (low >= high) break;

            const middle = low + (high - low) / 2;

            if (unit.nodes[unit.attributes[middle]].token_start <= position) {
                low = middle + 1;
            } else {
                high = middle;
            }
        }

        assert(low == high);

        return if (low == 0) null else low - 1;
    }

    pub fn attribute_is_inner(unit: *const Unit, node: u32) bool {
        assert(unit.kind(node) == .attribute);

        return unit.kind_at(unit.next(unit.nodes[node].token_start)) == .bang;
    }

    pub fn attributes_inner(unit: *const Unit, position: u32) Attributes {
        assert(position <= unit.raw.len);

        return .{
            .end = @intCast(unit.raw.len),
            .inner = true,
            .position = position,
            .unit = unit,
        };
    }

    pub fn attributes_of(unit: *const Unit, node: u32) Attributes {
        assert(node < unit.nodes.len);

        const end = unit.code_first(node);
        const start = if (unit.leads_with_operand(node)) end else unit.outer_first(node);

        assert(start <= end);

        return .{ .end = end, .inner = false, .position = start, .unit = unit };
    }

    pub fn child_first(unit: *const Unit, node: u32) ?u32 {
        assert(node < unit.nodes.len);

        const child = unit.nodes[node].child_first;

        return if (child == link_none) null else child;
    }

    pub fn child_of(unit: *const Unit, node: u32, wanted: Kind) ?u32 {
        assert(node < unit.nodes.len);
        assert(wanted.is_node());

        var held = unit.children(node);

        return for (0..unit.nodes.len) |_| {
            const child = held.next() orelse break null;
            if (unit.kind(child) == wanted) break child;
        } else null;
    }

    pub fn children(unit: *const Unit, node: u32) Children {
        assert(node < unit.nodes.len);

        return .{ .node = unit.child_first(node), .unit = unit };
    }

    pub fn code_first(unit: *const Unit, node: u32) u32 {
        assert(node < unit.nodes.len);

        const held = unit.nodes[node];
        var position = held.token_start;
        var child = unit.child_first(node);

        if (held.kind == .attribute) return position;
        if (held.kind == .file) return position;

        for (0..unit.nodes.len) |_| {
            const at = child orelse break;
            if (unit.kind(at) != .attribute) break;
            if (unit.nodes[at].token_start != unit.code_from(position)) break;

            position = unit.nodes[at].token_end;
            child = unit.sibling(at);
        }

        if (position == held.token_start) return position;

        return unit.code_from(position);
    }

    fn code_from(unit: *const Unit, position: u32) u32 {
        assert(position <= unit.raw.len);

        for (position..unit.raw.len) |at| {
            const trivial = unit.raw[at] == .comment or unit.raw[at] == .doc_comment;
            if (!trivial) return @intCast(at);
        }

        return position;
    }

    pub fn comment_in(unit: *const Unit, held: Range) bool {
        assert(held.end <= unit.source.len);

        if (held.start >= held.end) return false;

        const index = unit.comment_index(held.start);
        if (index == unit.comments.len) return false;

        return unit.tokens[unit.comments[index]].offset < held.end;
    }

    fn comment_index(unit: *const Unit, offset: u32) u32 {
        assert(offset <= unit.source.len);

        var low: u32 = 0;
        var high: u32 = @intCast(unit.comments.len);

        for (0..64) |_| {
            if (low >= high) break;

            const middle = low + (high - low) / 2;

            if (unit.tokens[unit.comments[middle]].offset < offset) {
                low = middle + 1;
            } else {
                high = middle;
            }
        }

        assert(low == high);

        return low;
    }

    pub fn doc_is_inner(unit: *const Unit, position: u32) bool {
        assert(unit.raw[position] == .doc_comment);

        const held = unit.token_text(position);
        if (std.mem.startsWith(u8, held, "//!")) return true;
        return std.mem.startsWith(u8, held, "/*!");
    }

    pub fn end_of(unit: *const Unit, position: u32) u32 {
        assert(position < unit.tokens.len);

        const token = unit.tokens[position];
        const held = token.offset + token.length;

        assert(held <= unit.source.len);

        return held;
    }

    pub fn first(unit: *const Unit, node: u32) u32 {
        assert(node < unit.nodes.len);

        const held = unit.nodes[node].token_start;

        assert(held <= unit.tokens.len);

        return held;
    }

    pub fn following(
        unit: *const Unit,
        options: struct { node: u32, root: u32 },
        inner: bool,
    ) ?u32 {
        assert(options.node < unit.nodes.len);
        assert(options.root <= options.node);

        if (inner) {
            if (unit.child_first(options.node)) |child| return child;
        }

        var at = options.node;

        return for (0..unit.nodes.len) |_| {
            if (at == options.root) break null;
            if (unit.sibling(at)) |beside| break beside;

            at = unit.parent(at).?;
        } else null;
    }

    pub fn front(unit: *const Unit) Range {
        const count = @min(unit.raw.len, front_position_max);

        assert(unit.tokens.len == unit.raw.len);

        return for (unit.tokens[0..count], unit.raw[0..count]) |token, held| {
            const spelled = std.mem.trimEnd(u8, token.text(unit.source), " \t");
            const fenced = held == .comment and std.mem.startsWith(u8, spelled, "---");
            const length: u32 = @intCast(spelled.len);
            if (fenced) break .{ .end = token.offset + length, .start = token.offset };
        } else .{ .end = 0, .start = 0 };
    }

    pub fn has_attributes(unit: *const Unit, node: u32) bool {
        assert(node < unit.nodes.len);

        if (unit.leads_with_operand(node)) return false;

        return unit.outer_first(node) != unit.code_first(node);
    }

    pub fn is_comment(unit: *const Unit, position: u32) bool {
        assert(position < unit.raw.len);

        const held = unit.raw[position];
        if (held == .comment) return true;

        return held == .doc_comment and !unit.is_doc(position);
    }

    pub fn is_doc(unit: *const Unit, position: u32) bool {
        assert(position < unit.raw.len);

        if (unit.raw[position] != .doc_comment) return false;

        const held = unit.token_text(position);
        if (std.mem.startsWith(u8, held, "////")) return false;

        return !std.mem.startsWith(u8, held, "/***");
    }

    fn is_leftmost(unit: *const Unit, node: u32) bool {
        assert(node < unit.nodes.len);

        const held = unit.parent(node) orelse return false;
        if (unit.kind(held) == .file) return false;
        if (unit.leads_with_operand(held)) return false;

        return unit.code_first(held) == unit.code_first(node);
    }

    fn is_parameter(unit: *const Unit, node: u32) bool {
        assert(node < unit.nodes.len);

        const held = unit.parent(node) orelse return false;

        return unit.kind(held) == .expr_closure and unit.part_after(node) != null;
    }

    pub fn kind(unit: *const Unit, node: u32) Kind {
        assert(node < unit.nodes.len);

        const held = unit.nodes[node].kind;

        assert(held.is_node());

        return held;
    }

    pub fn kind_at(unit: *const Unit, position: u32) Kind {
        assert(position <= unit.raw.len);

        return if (position < unit.raw.len) unit.raw[position] else .error_token;
    }

    pub fn last(unit: *const Unit, node: u32) u32 {
        assert(node < unit.nodes.len);

        const held = unit.nodes[node];

        assert(held.token_end > held.token_start);

        return held.token_end - 1;
    }

    fn leads_with_operand(unit: *const Unit, node: u32) bool {
        assert(node < unit.nodes.len);

        return switch (unit.nodes[node].kind) {
            .expr_assign, .expr_binary, .expr_cast => true,
            .expr_range => switch (unit.raw[unit.code_first(node)]) {
                .dot_dot, .dot_dot_dot, .dot_dot_equal => false,
                else => !unit.is_parameter(node),
            },
            else => false,
        };
    }

    pub fn next(unit: *const Unit, position: u32) u32 {
        assert(position < unit.raw.len);

        for (position + 1..unit.raw.len) |at| {
            if (!unit.is_comment(@intCast(at))) return @intCast(at);
        }

        return @intCast(unit.raw.len);
    }

    pub fn offset_end(unit: *const Unit, node: u32) u32 {
        assert(node < unit.nodes.len);

        const held = unit.nodes[node];
        if (held.token_end == held.token_start) return unit.offset_of(held.token_start);

        return unit.end_of(held.token_end - 1);
    }

    pub fn offset_of(unit: *const Unit, position: u32) u32 {
        assert(position <= unit.tokens.len);

        const ended = position == unit.tokens.len;
        const held: u32 = if (ended) @intCast(unit.source.len) else unit.tokens[position].offset;

        assert(held <= unit.source.len);

        return held;
    }

    pub fn offset_start(unit: *const Unit, node: u32) u32 {
        assert(node < unit.nodes.len);

        if (unit.leads_with_operand(node)) return unit.outer_start(node);

        return unit.offset_of(unit.code_first(node));
    }

    pub fn outer_first(unit: *const Unit, node: u32) u32 {
        assert(node < unit.nodes.len);

        var position = unit.code_first(node);

        if (unit.is_leftmost(node)) return position;

        for (0..unit.raw.len) |_| {
            const before = unit.previous(position) orelse break;

            switch (unit.raw[before]) {
                .bracket_close => {
                    const attribute = unit.attribute_ending(before) orelse break;
                    if (unit.attribute_is_inner(attribute)) break;

                    position = unit.nodes[attribute].token_start;
                },
                .doc_comment => {
                    if (unit.doc_is_inner(before)) break;

                    position = before;
                },
                else => break,
            }
        }

        return position;
    }

    pub fn outer_start(unit: *const Unit, node: u32) u32 {
        assert(node < unit.nodes.len);

        return unit.offset_of(unit.outer_first(node));
    }

    pub fn parent(unit: *const Unit, node: u32) ?u32 {
        assert(node < unit.nodes.len);

        const held = unit.nodes[node].parent;

        return if (held == link_none) null else held;
    }

    pub fn part(unit: *const Unit, node: u32) ?u32 {
        assert(node < unit.nodes.len);

        var held = unit.parts(node);

        return held.next();
    }

    pub fn part_after(unit: *const Unit, node: u32) ?u32 {
        assert(node < unit.nodes.len);

        var held: Parts = .{ .children = .{ .node = unit.sibling(node), .unit = unit } };

        return held.next();
    }

    pub fn part_last(unit: *const Unit, node: u32) ?u32 {
        assert(node < unit.nodes.len);

        var held = unit.parts(node);
        var found: ?u32 = null;

        for (0..unit.nodes.len) |_| found = held.next() orelse break;

        return found;
    }

    pub fn parts(unit: *const Unit, node: u32) Parts {
        assert(node < unit.nodes.len);

        return .{ .children = unit.children(node) };
    }

    pub fn position_at(unit: *const Unit, offset: u32) u32 {
        assert(offset <= unit.source.len);

        var low: u32 = 0;
        var high: u32 = @intCast(unit.tokens.len);

        for (0..64) |_| {
            if (low >= high) break;

            const middle = low + (high - low) / 2;

            if (unit.tokens[middle].offset < offset) {
                low = middle + 1;
            } else {
                high = middle;
            }
        }

        assert(low == high);

        return @intCast(low);
    }

    pub fn previous(unit: *const Unit, position: u32) ?u32 {
        assert(position <= unit.raw.len);

        var at = position;

        const held: ?u32 = for (0..position) |_| {
            at -= 1;
            if (!unit.is_comment(at)) break at;
        } else null;

        if (held) |before| assert(before < position);

        return held;
    }

    pub fn range(unit: *const Unit, node: u32) Range {
        assert(node < unit.nodes.len);

        return .{ .end = unit.offset_end(node), .start = unit.offset_start(node) };
    }

    pub fn sibling(unit: *const Unit, node: u32) ?u32 {
        assert(node < unit.nodes.len);

        const held = unit.nodes[node].sibling_next;

        return if (held == link_none) null else held;
    }

    pub fn slice(unit: *const Unit, held: Range) []const u8 {
        assert(held.start <= held.end);
        assert(held.end <= unit.source.len);

        return unit.source[held.start..held.end];
    }

    pub fn text(unit: *const Unit, node: u32) []const u8 {
        assert(node < unit.nodes.len);

        return unit.slice(unit.range(node));
    }

    pub fn token_in(unit: *const Unit, node: u32, wanted: Kind) ?u32 {
        assert(node < unit.nodes.len);
        assert(wanted.is_token());

        const held = unit.nodes[node];
        var child = unit.child_first(node);
        var position = held.token_start;

        for (held.token_start..held.token_end + 1) |_| {
            for (0..unit.nodes.len) |_| {
                const at = child orelse break;
                if (unit.nodes[at].token_start > position) break;

                position = @max(position, unit.nodes[at].token_end);
                child = unit.sibling(at);
            }

            if (position >= held.token_end) return null;
            if (unit.raw[position] == wanted) return position;

            position += 1;
        }

        return null;
    }

    pub fn token_text(unit: *const Unit, position: u32) []const u8 {
        assert(position < unit.tokens.len);

        const token = unit.tokens[position];

        return unit.source[token.offset..][0..token.length];
    }
};

const front_position_max: u32 = 2;
const link_none: u32 = std.math.maxInt(u32);

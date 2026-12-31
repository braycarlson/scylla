const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../../stdx.zig").bounded.ArrayType;
const Fixture = @import("fixture.zig");
const Kind = @import("../../../syntax.zig").python.Kind;
const TreeType = @import("../../../syntax.zig").tree.TreeType;
const View = @import("../../../syntax.zig").python.View;
const identifier = @import("../../../syntax.zig").python.identifier;
const literal = @import("../../../syntax.zig").python.literal;
const walk_from = @import("../../../syntax.zig").tree.walk_from;
const Buffer = ArrayType(u8);
const Tree = TreeType(Kind);

pub const Pair = struct {
    left: View,
    right: View,
};

const TokenPair = struct {
    left: View,
    one: u32,
    right: View,
    two: u32,
};

pub fn equal(source: []const u8, pair: *const Pair, scratch: *Buffer) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(pair.left.span().end() <= source.len);
    assert(pair.right.span().end() <= source.len);

    var ours = walk_from(Tree, pair.left.tree, pair.left.index());
    var theirs = walk_from(Tree, pair.right.tree, pair.right.index());
    const node_count = @max(pair.left.tree.count(), pair.right.tree.count());
    const step_count_max = node_count *| 2 +| 2;

    assert(node_count > 0);

    for (0..step_count_max + 1) |_| {
        const one = ours.next() orelse return theirs.next() == null;
        const two = theirs.next() orelse return false;

        switch (one) {
            .enter => |entered| {
                const other = switch (two) {
                    .enter => |node| node,
                    .leave => return false,
                };

                const child_pair: Pair = .{
                    .left = pair.left.at(entered),
                    .right = pair.right.at(other),
                };

                if (!equal_nodes(source, &child_pair, scratch)) return false;
            },
            .leave => switch (two) {
                .enter => return false,
                .leave => {},
            },
        }
    }

    return false;
}

fn equal_nodes(source: []const u8, pair: *const Pair, scratch: *Buffer) bool {
    assert(pair.left.index() < pair.left.tree.count());
    assert(pair.right.index() < pair.right.tree.count());

    if (pair.left.kind() != pair.right.kind()) return false;
    assert(source.len <= std.math.maxInt(u32));

    if (pair.left.kind() == .constant) return equal_constants(source, pair, scratch);
    return equal_positions(source, pair);
}

fn equal_positions(source: []const u8, pair: *const Pair) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(pair.left.span().end() <= source.len);
    assert(pair.right.span().end() <= source.len);

    var ours = pair.left.positions();
    var theirs = pair.right.positions();
    const step_count_max = @max(token_count_of(pair.left), token_count_of(pair.right));

    assert(step_count_max <= pair.left.tokens.len);

    for (0..step_count_max + 1) |_| {
        const one = ours.next() orelse return theirs.next() == null;
        const two = theirs.next() orelse return false;

        const token_pair: TokenPair = .{
            .left = pair.left,
            .one = one,
            .right = pair.right,
            .two = two,
        };

        if (!equal_tokens(source, &token_pair)) return false;
    }

    return false;
}

fn equal_constants(source: []const u8, pair: *const Pair, scratch: *Buffer) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(pair.left.span().end() <= source.len);
    assert(pair.right.span().end() <= source.len);

    const ours = pair.left.as_constant() orelse return false;
    const theirs = pair.right.as_constant() orelse return false;
    const class = ours.literal_class();

    assert(pair.left.kind() == .constant);
    assert(pair.right.kind() == .constant);

    if (class != theirs.literal_class()) return false;
    if (class == .number) return equal_numbers(source, pair);

    switch (class) {
        .bytes, .text => {
            if (equal_strings(source, pair, scratch)) |found| return found;
        },
        else => {},
    }

    return equal_positions(source, pair);
}

fn equal_numbers(source: []const u8, pair: *const Pair) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(pair.left.span().end() <= source.len);
    assert(pair.right.span().end() <= source.len);

    var ours_positions = pair.left.positions();
    var theirs_positions = pair.right.positions();
    const one = ours_positions.next() orelse return false;
    const two = theirs_positions.next() orelse return false;
    const ours = pair.left.token_at(one).text(source);
    const theirs = pair.right.token_at(two).text(source);

    assert(ours.len > 0);
    assert(theirs.len > 0);

    switch (literal.number_of(ours)) {
        .integer => |held| switch (literal.number_of(theirs)) {
            .integer => |other| return held == other,
            else => {},
        },
        else => {},
    }

    if (pair.left.token_kind(one) != pair.right.token_kind(two)) return false;
    return std.mem.eql(u8, ours, theirs);
}

fn equal_strings(source: []const u8, pair: *const Pair, scratch: *Buffer) ?bool {
    scratch.clear();

    if (!pieces_decode(source, pair.left, scratch)) return null;

    const middle = scratch.count();

    if (!pieces_decode(source, pair.right, scratch)) return null;

    const held = scratch.const_slice();

    assert(middle <= held.len);

    return std.mem.eql(u8, held[0..middle], held[middle..]);
}

fn pieces_decode(source: []const u8, view: View, scratch: *Buffer) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(view.kind() == .constant);

    const token_count = token_count_of(view);
    var positions = view.positions();

    for (0..token_count + 1) |seen| {
        const position = positions.next() orelse return true;

        if (seen == token_count) return false;

        const kind = view.token_kind(position);
        if (kind == .string_format) return false;

        switch (kind) {
            .string_bytes, .string_plain => {},
            else => continue,
        }

        const outcome = literal.decode(view.token_at(position).text(source), scratch);
        if (outcome != .complete) return false;
    }

    unreachable;
}

fn equal_tokens(source: []const u8, pair: *const TokenPair) bool {
    assert(source.len <= std.math.maxInt(u32));
    assert(pair.one < pair.left.tokens.len);

    const kind = pair.left.token_kind(pair.one);

    assert(pair.two < pair.right.tokens.len);

    if (kind != pair.right.token_kind(pair.two)) return false;
    if (!carries_text(kind)) return true;

    const ours = pair.left.token_at(pair.one).text(source);
    const theirs = pair.right.token_at(pair.two).text(source);

    if (kind == .identifier) return identifier.equal(ours, theirs);
    return std.mem.eql(u8, ours, theirs);
}

fn token_count_of(view: View) u32 {
    assert(view.index() < view.node_count());

    const node = view.tree.at(view.index());

    assert(node.token_start <= node.token_end);

    return node.token_end - node.token_start;
}

fn carries_text(kind: Kind) bool {
    if (!kind.is_token()) return false;

    return switch (kind) {
        .identifier,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        .string_bytes,
        .string_format,
        .string_plain,
        => true,
        else => false,
    };
}

fn compared(source: []const u8) !bool {
    assert(source.len <= std.math.maxInt(u32));

    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit();

    var scratch: Buffer = try .init(gpa, 1 << 10);
    defer scratch.deinit(gpa);

    try fixture.build(source);

    const node = fixture.first(.compare).?;
    var children = fixture.view(node).children();
    const left = children.next().?;
    const right = children.next().?;
    const pair: Pair = .{ .left = left, .right = right };
    return equal(fixture.source, &pair, &scratch);
}

test "one expression written twice reads as equal" {
    try std.testing.expect(try compared("held = value.first == value.first\n"));
    try std.testing.expect(try compared("held = read(1, 2) == read(1, 2)\n"));
    try std.testing.expect(try compared("held = \"text\" == \"text\"\n"));
}

test "one name in two spellings reads as equal" {
    try std.testing.expect(try compared("held = value.first == value.\u{fb01}rst\n"));
    try std.testing.expect(try compared("held = \u{ff56}alue == value\n"));
    try std.testing.expect(!try compared("held = \"\u{ff56}alue\" == \"value\"\n"));
}

test "a different name reads as unequal" {
    try std.testing.expect(!try compared("held = value.first == value.second\n"));
    try std.testing.expect(!try compared("held = read(1, 2) == read(1, 3)\n"));
    try std.testing.expect(!try compared("held = \"text\" == \"other\"\n"));
}

test "a different shape reads as unequal" {
    try std.testing.expect(!try compared("held = value == value.first\n"));
    try std.testing.expect(!try compared("held = read(1) == read(1, 2)\n"));
}

test "a constant compares by value rather than by bytes" {
    try std.testing.expect(try compared("held = 'a' == \"a\"\n"));
    try std.testing.expect(try compared("held = 0x10 == 16\n"));
    try std.testing.expect(try compared("held = 1_000 == 1000\n"));
    try std.testing.expect(try compared("held = \"\\x41\" == \"A\"\n"));
    try std.testing.expect(try compared("held = \"a\" \"b\" == \"ab\"\n"));
    try std.testing.expect(!try compared("held = b\"a\" == \"a\"\n"));
    try std.testing.expect(!try compared("held = 0x10 == 17\n"));
    try std.testing.expect(!try compared("held = 1 == 1.0\n"));
}

test "a long implicit concatenation reads as equal to itself" {
    const run = "\"a\" \"a\" \"a\" \"a\" \"a\" \"a\" \"a\" \"a\"";

    try std.testing.expect(try compared("held = " ++ run ++ " == " ++ run ++ "\n"));
}

test "a span that differs changes nothing" {
    const gpa = std.testing.allocator;
    var fixture: Fixture = undefined;

    try fixture.init(gpa);
    defer fixture.deinit();

    var scratch: Buffer = try .init(gpa, 1 << 10);
    defer scratch.deinit(gpa);

    try fixture.build("held = value\nother = value\n");

    const first = fixture.view(fixture.nth(.name_node, 1).?);
    const second = fixture.view(fixture.nth(.name_node, 3).?);
    const pair: Pair = .{ .left = first, .right = second };

    try std.testing.expectEqualStrings("value", first.text(fixture.source));
    try std.testing.expectEqualStrings("value", second.text(fixture.source));
    try std.testing.expect(first.index() != second.index());
    try std.testing.expect(equal(fixture.source, &pair, &scratch));
}

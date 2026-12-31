const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../kind.zig").Kind;
const Progress = @import("answers.zig").Progress;
const Scratch = @import("../scratch.zig");
const TreeType = @import("../../tree.zig").TreeType;
const entities = @import("entities.zig");
const member_index = @import("member_index.zig");
const names = @import("names.zig");
const nodes = @import("../check_ecmascript.zig").nodes;
const scan = @import("scan.zig");
const symbols = @import("symbols.zig");
const Table = symbols.Table;
const Tree = TreeType(Kind);
const flag = symbols.flag;

const Keys = packed struct(u32) {
    any: bool = false,
    branded: bool = false,
    empty: bool = false,
    number: bool = false,
    number_literal: bool = false,
    object: bool = false,
    other: bool = false,
    pattern: bool = false,
    string: bool = false,
    string_literal: bool = false,
    symbol: bool = false,
    tagged_number: bool = false,
    tagged_string: bool = false,
    tagged_symbol: bool = false,
    unknown: bool = false,
    unresolved: bool = false,
    padding: u16 = 0,

    const never: Keys = .{};

    const keyed: Keys = .{
        .branded = true,
        .number = true,
        .pattern = true,
        .string = true,
        .symbol = true,
    };

    const refused: Keys = .{
        .any = true,
        .empty = true,
        .object = true,
        .other = true,
        .unknown = true,
    };

    fn joined(keys: *const Keys, other: Keys) Keys {
        assert(keys.padding == 0);
        assert(other.padding == 0);

        return @bitCast(@as(u32, @bitCast(keys.*)) | @as(u32, @bitCast(other)));
    }

    fn eql(keys: Keys, other: Keys) bool {
        return @as(u32, @bitCast(keys)) == @as(u32, @bitCast(other));
    }

    fn intersected(keys: *const Keys, other: Keys) Keys {
        assert(keys.padding == 0);
        assert(other.padding == 0);

        if (keys.eql(never)) return never;
        if (other.eql(never)) return never;

        var result: Keys = never;
        const first: u32 = @bitCast(keys.*);
        const second: u32 = @bitCast(other);

        for (0..@bitSizeOf(Keys)) |left| {
            const left_bit = @as(u32, 1) << @intCast(left);
            if (first & left_bit == 0) continue;

            for (0..@bitSizeOf(Keys)) |right| {
                const right_bit = @as(u32, 1) << @intCast(right);
                if (second & right_bit == 0) continue;

                result = result.joined(
                    met(&.{ .first = @bitCast(left_bit), .second = @bitCast(right_bit) }),
                );
            }
        }

        return result;
    }

    fn met(pair: *const struct { first: Keys, second: Keys }) Keys {
        assert(@popCount(@as(u32, @bitCast(pair.first))) == 1);
        assert(@popCount(@as(u32, @bitCast(pair.second))) == 1);

        if (pair.first.empty) return pair.second.tagged();
        if (pair.second.empty) return pair.first.tagged();

        const result = met_plainly(&.{
            .first = pair.first.untagged(),
            .second = pair.second.untagged(),
        });

        const plain = pair.first.eql(pair.first.untagged()) and
            pair.second.eql(pair.second.untagged());

        return if (plain) result else result.tagged();
    }

    fn tagged(keys: Keys) Keys {
        assert(keys.padding == 0);
        assert(@popCount(@as(u32, @bitCast(keys))) <= 1);

        if (keys.eql(.{ .number = true })) return .{ .tagged_number = true };
        if (keys.eql(.{ .string = true })) return .{ .tagged_string = true };
        if (keys.eql(.{ .symbol = true })) return .{ .tagged_symbol = true };
        if (keys.pattern) return .{ .unresolved = true };

        return keys;
    }

    fn untagged(keys: Keys) Keys {
        assert(keys.padding == 0);
        assert(@popCount(@as(u32, @bitCast(keys))) == 1);

        if (keys.tagged_number) return .{ .number = true };
        if (keys.tagged_string) return .{ .string = true };
        if (keys.tagged_symbol) return .{ .symbol = true };

        return keys;
    }

    fn met_plainly(pair: *const struct { first: Keys, second: Keys }) Keys {
        assert(@popCount(@as(u32, @bitCast(pair.first))) == 1);
        assert(@popCount(@as(u32, @bitCast(pair.second))) == 1);

        const both = pair.first.joined(pair.second);

        if (both.unresolved) return .{ .unresolved = true };
        if (both.any) return .{ .any = true };
        if (pair.first.unknown) return pair.second;
        if (pair.second.unknown) return pair.first;

        const literal = pair.first.number_literal or pair.first.string_literal or
            pair.first.pattern;

        if (pair.first.eql(pair.second)) return if (literal) .{
            .unresolved = true,
        } else pair.first;

        if (pair.first.object) return with_object(pair.second);
        if (pair.second.object) return with_object(pair.first);
        if (both.branded) return .{ .unresolved = true };

        if (both.eql(.{ .number = true, .number_literal = true })) {
            return .{ .number_literal = true };
        }

        if (both.eql(.{ .string = true, .string_literal = true })) {
            return .{ .string_literal = true };
        }

        if (both.eql(.{ .pattern = true, .string = true })) return .{ .pattern = true };

        if (both.eql(.{ .pattern = true, .string_literal = true })) {
            return .{ .unresolved = true };
        }

        return never;
    }

    fn with_object(keys: Keys) Keys {
        assert(!keys.object);
        assert(!keys.unresolved);

        return if (keys.overlaps(.keyed)) .{ .branded = true } else .{ .other = true };
    }

    fn is_index_key(keys: Keys) bool {
        assert(keys.padding == 0);

        if (keys.overlaps(.refused)) return false;
        if (keys.unresolved) return true;

        if (keys.number_literal) {
            if (!keys.number) return false;
        }

        if (keys.string_literal) {
            if (!keys.string) return keys.pattern;
        }

        return !keys.eql(never);
    }

    fn overlaps(keys: *const Keys, others: Keys) bool {
        assert(keys.padding == 0);
        assert(!others.eql(never));

        return @as(u32, @bitCast(keys.*)) & @as(u32, @bitCast(others)) != 0;
    }
};

pub const Answer = struct {
    keys: Keys = .never,
    progress: Progress = .open,
    texts: Texts = .{},

    const opened: Answer = .{};
};

pub const ShapeAnswer = struct {
    previous: u32,
    progress: Progress = .open,
    shape: u32 = symbols.none,
};

const Texts = struct {
    literal: u32 = symbols.none,
    pattern: u32 = symbols.none,
};

const Frame = struct {
    answer: u32 = symbols.none,
    child: u32 = symbols.none,
    intersects: bool align(4) = false,
    keys: Keys = .never,
    parent: u32,
    texts: Texts = .{},
};

const Shaped = union(enum) {
    circular,
    none,
    shape: u32,
};

const Resolved = union(enum) {
    keys: Keys,
    node: u32,
    target: u32,
};

const Evaluator = struct {
    refused: bool = false,
    table: *const Table,
    texts: Texts = .{},
    top: u32 = symbols.none,

    fn run(evaluator: *Evaluator, root: u32) ?Keys {
        const scratch = evaluator.table.context.scratch;
        const mark = scratch.used;
        defer scratch.release(mark);

        const count = evaluator.table.tree.count();

        assert(root < count);
        assert(evaluator.top == symbols.none);

        var next = root;

        for (0..count * 2 + 2) |_| {
            const entered = evaluator.enter(next);

            if (evaluator.refused) return null;

            switch (entered) {
                .keys => |keys| next = switch (evaluator.leave(keys)) {
                    .keys => |held| return held,
                    .node, .target => |node| node,
                },
                .node, .target => |node| next = node,
            }
        }

        unreachable;
    }

    fn enter(evaluator: *Evaluator, node: u32) Resolved {
        const tree = evaluator.table.tree;

        assert(node < tree.count());
        assert(!evaluator.refused);

        switch (tree.kind_at(node)) {
            .intersection_type, .union_type => {
                const intersects = tree.kind_at(node) == .intersection_type;
                const first = tree.child_first_of(node) orelse
                    return .{ .keys = .{ .unresolved = true } };

                evaluator.open(&.{
                    .child = tree.sibling_next_of(first) orelse symbols.none,
                    .intersects = intersects,
                    .keys = if (intersects) .{ .unknown = true } else .never,
                    .parent = evaluator.top,
                });

                return .{ .node = first };
            },
            .lookup_type, .type_identifier => {},
            .parenthesized_type => {
                return if (tree.child_first_of(node)) |inner|
                    .{ .node = inner }
                else
                    .{ .keys = .{ .unresolved = true } };
            },
            else => return .{ .keys = evaluator.leaf(node) },
        }

        const resolved = evaluator.resolve(node);

        return switch (resolved) {
            .keys, .node => resolved,
            .target => |target| evaluator.answer_of(target),
        };
    }

    fn open(evaluator: *Evaluator, frame: *const Frame) void {
        const scratch = evaluator.table.context.scratch;

        assert(frame.parent == evaluator.top);
        assert(!evaluator.refused);

        evaluator.top = scratch.create(Frame, frame.*) orelse {
            evaluator.refused = true;

            return;
        };
    }

    fn answer_of(evaluator: *Evaluator, target: u32) Resolved {
        const scratch = evaluator.table.context.scratch;

        assert(target < evaluator.table.tree.count());
        assert(!evaluator.refused);

        const keys = &evaluator.table.answers_of().keys;

        if (keys.first(scratch, target)) |answer| {
            if (answer.progress == .open) return .{ .keys = .{ .any = true } };

            evaluator.read(answer.texts);

            return .{ .keys = answer.keys };
        }

        const answer = keys.insert_kept(scratch, target, .opened) orelse {
            evaluator.refused = true;

            return .{ .node = target };
        };

        evaluator.open(&.{
            .answer = scratch.offset_of(answer),
            .parent = evaluator.top,
            .texts = evaluator.texts,
        });

        evaluator.texts = .{};

        return .{ .node = target };
    }

    fn read(evaluator: *Evaluator, texts: Texts) void {
        assert(!evaluator.refused);
        assert(texts.literal == symbols.none or texts.literal < evaluator.table.tree.count());

        if (texts.literal != symbols.none) evaluator.texts.literal = texts.literal;
        if (texts.pattern != symbols.none) evaluator.texts.pattern = texts.pattern;
    }

    fn leave(evaluator: *Evaluator, value: Keys) Resolved {
        const scratch = evaluator.table.context.scratch;
        const tree = evaluator.table.tree;

        assert(!evaluator.refused);
        assert(value.padding == 0);

        var keys = value;

        for (0..tree.count() * 2 + 2) |_| {
            if (evaluator.top == symbols.none) return .{ .keys = keys };

            const frame = scratch.at(Frame, evaluator.top);

            frame.keys = if (frame.intersects)
                frame.keys.intersected(keys)
            else
                frame.keys.joined(keys);

            if (frame.child != symbols.none) {
                const child = frame.child;

                frame.child = tree.sibling_next_of(child) orelse symbols.none;

                return .{ .node = child };
            }

            keys = frame.keys;

            if (frame.answer != symbols.none) evaluator.settle(frame);

            const closed = evaluator.top;

            evaluator.top = frame.parent;
            scratch.release(closed);
        }

        unreachable;
    }

    fn settle(evaluator: *Evaluator, frame: *const Frame) void {
        const answer = evaluator.table.context.scratch.at(Answer, frame.answer);

        assert(answer.progress == .open);
        assert(frame.child == symbols.none);

        answer.* = .{ .keys = frame.keys, .progress = .closed, .texts = evaluator.texts };

        evaluator.texts = frame.texts;
        evaluator.read(answer.texts);
    }

    fn resolve(evaluator: *const Evaluator, node: u32) Resolved {
        const table = evaluator.table;
        const tree = table.tree;
        const unresolved: Resolved = .{ .keys = .{ .unresolved = true } };

        assert(node < tree.count());
        assert(!evaluator.refused);

        if (table.exhausted) return unresolved;
        if (tree.kind_at(node) == .lookup_type) return lookup(table, node);

        assert(tree.kind_at(node) == .type_identifier);

        if (std.mem.eql(u8, table.context.node_text(tree, node), "bigint")) {
            return .{ .keys = .{ .other = true } };
        }

        const symbol = entities.find(table, .{
            .meaning = flag.types,
            .root = node,
        }) orelse return unresolved;

        const flags = table.symbol_at(symbol).flags & flag.types;

        if (flags & ~@as(u32, flag.class | flag.interface) == 0) {
            return .{ .keys = .{ .object = true } };
        }

        if (flags & (flag.enumeration | flag.type_parameter) != 0) {
            return .{ .keys = .{ .other = true } };
        }

        return .{ .target = alias_body(table, symbol) orelse return unresolved };
    }

    fn leaf(evaluator: *Evaluator, node: u32) Keys {
        const table = evaluator.table;
        const tree = table.tree;

        assert(node < tree.count());
        assert(!evaluator.refused);

        return switch (tree.kind_at(node)) {
            .array_type,
            .constructor_type,
            .function_type,
            .readonly_type,
            .tuple_type,
            => .{ .object = true },
            .asserts, .this_type, .type_predicate => .{ .other = true },
            .object_type => if (tree.child_first_of(node) == null)
                .{ .empty = true }
            else
                .{ .object = true },
            .literal_type => blk: {
                evaluator.texts.literal = node;

                break :blk literal_keys(table, node);
            },
            .predefined_type => predefined_keys(table.context.node_text(tree, node)),
            .template_literal_type => blk: {
                const pattern = scan.has_child_kind(tree, node, .template_type);

                if (!pattern) {
                    evaluator.texts.literal = node;

                    break :blk .{ .string_literal = true };
                }

                evaluator.texts.pattern = node;

                break :blk .{ .pattern = true };
            },
            else => .{ .unresolved = true },
        };
    }
};

fn literal_keys(table: *const Table, node: u32) Keys {
    const context = table.context;
    const tree = table.tree;

    assert(tree.kind_at(node) == .literal_type);
    assert(context.dialect.typed());

    const inner = tree.child_first_of(node) orelse return .{ .other = true };

    const number = switch (tree.kind_at(inner)) {
        .number_node => inner,
        .string_node => return .{ .string_literal = true },
        .unary_expression => tree.child_first_of(inner) orelse return .{ .other = true },
        else => return .{ .other = true },
    };

    if (tree.kind_at(number) != .number_node) return .{ .other = true };

    const wide = scan.is_bigint_literal(context.node_text(tree, number));

    return if (wide) .{ .other = true } else .{ .number_literal = true };
}

fn predefined_keys(text: []const u8) Keys {
    const words = .{
        .{ "any", Keys{ .any = true } },
        .{ "never", Keys.never },
        .{ "number", Keys{ .number = true } },
        .{ "string", Keys{ .string = true } },
        .{ "symbol", Keys{ .symbol = true } },
        .{ "unknown", Keys{ .unknown = true } },
    };

    assert(text.len <= std.math.maxInt(u32));
    comptime assert(words.len == 6);

    inline for (words) |word| {
        if (std.mem.eql(u8, text, word[0])) return word[1];
    }

    return .{ .other = true };
}

fn alias_body(table: *const Table, symbol: u32) ?u32 {
    const tree = table.tree;

    assert(symbol < table.context.scratch.used);

    const held = table.symbol_at(symbol);

    assert(held.flags != 0);
    assert(!table.exhausted);

    const declaration = table.declaration_of(.{
        .flags = flag.type_alias,
        .symbol = symbol,
    }) orelse return null;

    if (declaration.node != table.declaration_at(held.first).node) return null;
    if (scan.has_child_kind(tree, declaration.node, .type_parameters)) return null;

    return scan.child_last(tree, declaration.node);
}

fn lookup(table: *const Table, node: u32) Resolved {
    const tree = table.tree;
    const unresolved: Resolved = .{ .keys = .{ .unresolved = true } };

    assert(tree.kind_at(node) == .lookup_type);
    assert(node < tree.count());

    const object = tree.child_first_of(node) orelse return unresolved;
    const index = nodes.child_last_of(tree, node) orelse return unresolved;

    const shape = switch (shape_of(table, object)) {
        .circular => return .{ .keys = .{ .any = true } },
        .none => return unresolved,
        .shape => |held| held,
    };

    const target = switch (tree.kind_at(shape)) {
        .array_type => if (indexes_elements(table, index)) tree.child_first_of(shape) else null,
        .interface_body, .object_type => property_type(table, .{ .index = index, .shape = shape }),
        .tuple_type => tuple_element(table, .{ .index = index, .tuple = shape }),
        else => null,
    };

    return .{ .target = target orelse return unresolved };
}

fn shape_of(table: *const Table, object: u32) Shaped {
    const scratch = table.context.scratch;
    const tree = table.tree;

    assert(object < tree.count());
    assert(!table.exhausted);

    const shapes = &table.answers_of().shapes;
    var held = object;
    var last: u32 = symbols.none;

    const result: Shaped = for (0..tree.count() + 1) |_| {
        held = scan.unwrap_type_parens(tree, held);

        if (tree.kind_at(held) != .type_identifier) break .{ .shape = held };

        const symbol = entities.find(table, .{
            .meaning = flag.types,
            .root = held,
        }) orelse break .none;

        const hash = @divExact(symbol, Scratch.alignment);

        if (shapes.first(scratch, hash)) |answer| {
            if (answer.progress == .open) break .circular;

            break if (answer.shape == symbols.none) .none else .{ .shape = answer.shape };
        }

        const answer = shapes.insert_kept(scratch, hash, .{ .previous = last }) orelse
            break .none;

        last = scratch.offset_of(answer);

        if (table.symbol_at(symbol).flags & flag.types == flag.interface) {
            break if (interface_shape(table, symbol)) |shape| .{ .shape = shape } else .none;
        }

        held = alias_body(table, symbol) orelse break .none;
    } else unreachable;

    shapes_settle(table, last, result);

    return result;
}

fn shapes_settle(table: *const Table, last: u32, result: Shaped) void {
    const scratch = table.context.scratch;

    assert(last == symbols.none or last < scratch.bytes.len);
    assert(result != .shape or result.shape < table.tree.count());

    var offset = last;

    for (0..table.tree.count() + 1) |_| {
        if (offset == symbols.none) return;

        const answer = scratch.at(ShapeAnswer, offset);

        assert(answer.progress == .open);

        offset = answer.previous;

        switch (result) {
            .circular => {},
            .none => answer.progress = .closed,
            .shape => |shape| answer.* = .{
                .previous = offset,
                .progress = .closed,
                .shape = shape,
            },
        }
    }

    unreachable;
}

fn interface_shape(table: *const Table, symbol: u32) ?u32 {
    assert(symbol != symbols.none);

    const tree = table.tree;
    const first = table.declaration_at(table.symbol_at(symbol).first);

    assert(first.flags == flag.interface);
    assert(first.node < tree.count());

    if (first.next != symbols.none) return null;
    if (scan.has_child_kind(tree, first.node, .type_parameters)) return null;

    return scan.child_of_kind(tree, first.node, .interface_body);
}

fn indexes_elements(table: *const Table, index: u32) bool {
    const tree = table.tree;

    assert(index < tree.count());
    assert(tree.count() > 0);

    const held = scan.unwrap_type_parens(tree, index);

    return switch (tree.kind_at(held)) {
        .literal_type => tuple_position(table, held) != null,
        .predefined_type => std.mem.eql(u8, table.context.node_text(tree, held), "number"),
        else => false,
    };
}

fn tuple_position(table: *const Table, index: u32) ?u32 {
    const tree = table.tree;

    assert(index < tree.count());
    assert(tree.kind_at(index) == .literal_type);

    const number = tree.child_first_of(index) orelse return null;
    if (tree.kind_at(number) != .number_node) return null;

    return std.fmt.parseInt(u32, table.context.node_text(tree, number), 10) catch |err| {
        switch (err) {
            error.InvalidCharacter, error.Overflow => return null,
        }
    };
}

fn tuple_element(table: *const Table, options: struct { index: u32, tuple: u32 }) ?u32 {
    const tree = table.tree;

    assert(tree.kind_at(options.tuple) == .tuple_type);
    assert(options.index < tree.count());

    const held = scan.unwrap_type_parens(tree, options.index);
    if (tree.kind_at(held) != .literal_type) return null;

    const position = tuple_position(table, held) orelse return null;
    var child = tree.child_first_of(options.tuple);

    for (0..tree.count()) |place| {
        const element = child orelse return null;

        switch (tree.kind_at(element)) {
            .optional_parameter, .optional_type, .required_parameter, .rest_type => return null,
            else => if (place == position) return element,
        }

        child = tree.sibling_next_of(element);
    }

    unreachable;
}

fn property_type(table: *const Table, options: struct { index: u32, shape: u32 }) ?u32 {
    const context = table.context;
    const tree = table.tree;

    assert(options.shape < tree.count());
    assert(options.index < tree.count());

    if (tree.kind_at(options.index) != .literal_type) return null;

    const literal = tree.child_first_of(options.index) orelse return null;
    if (tree.kind_at(literal) != .string_node) return null;

    const wanted = names.symbol_name(context, tree, literal) orelse return null;
    const member = member_index.find(table, options.shape, &wanted) orelse return null;
    const annotation = scan.child_of_kind(tree, member.node, .type_annotation) orelse return null;
    const from = tree.at(member.key).token_end;
    const limit = tree.at(annotation).token_start;

    if (scan.token_in_range(context, .{ .end = limit, .start = from }, .question) != null) {
        return null;
    }

    return tree.child_first_of(annotation);
}

pub fn is_index_key(table: *const Table, node: u32) bool {
    assert(node < table.tree.count());
    assert(table.context.dialect.typed());

    if (table.context.scratch.refused) return true;

    var evaluator: Evaluator = .{ .table = table };
    const keys = evaluator.run(node) orelse return true;
    if (!keys.is_index_key()) return false;
    if (!keys.eql(.{ .pattern = true, .string_literal = true })) return true;
    if (evaluator.texts.literal == symbols.none) return true;
    if (evaluator.texts.pattern == symbols.none) return true;

    return may_match(table, evaluator.texts);
}

fn may_match(table: *const Table, texts: Texts) bool {
    const context = table.context;
    const tree = table.tree;

    assert(texts.literal < tree.count());
    assert(texts.pattern < tree.count());

    const literal = context.node_text(tree, texts.literal);
    const pattern = context.node_text(tree, texts.pattern);
    if (std.mem.findScalar(u8, literal, '\\') != null) return true;
    if (std.mem.findScalar(u8, pattern, '\\') != null) return true;

    const head = std.mem.find(u8, pattern, "${") orelse return true;
    if (head < 1) return true;
    if (literal.len < 2) return true;

    return std.mem.startsWith(u8, literal[1..], pattern[1..head]);
}

test "an intersection keeps the keys that both sides hold" {
    const string: Keys = .{ .string = true };
    const number: Keys = .{ .number = true };
    const literal: Keys = .{ .string_literal = true };
    const object: Keys = .{ .object = true };

    try std.testing.expect(string.intersected(number).eql(.never));
    try std.testing.expect(string.intersected(string).eql(string));
    try std.testing.expect(string.intersected(literal).eql(literal));
    try std.testing.expect(string.intersected(object).is_index_key());
    try std.testing.expect(!literal.intersected(object).is_index_key());
    try std.testing.expect(!string.intersected(number).is_index_key());
    try std.testing.expect(string.joined(literal).is_index_key());
    try std.testing.expect(!number.joined(literal).is_index_key());

    for (0..12) |left| {
        for (0..12) |right| {
            const first: Keys = @bitCast(@as(u32, 1) << @intCast(left));
            const second: Keys = @bitCast(@as(u32, 1) << @intCast(right));

            try std.testing.expect(first.intersected(second).eql(second.intersected(first)));
            try std.testing.expect(first.intersected(.never).eql(.never));
        }
    }
}

const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("kind.zig").Kind;
const Span = @import("../../stdx.zig").bounded.Span;
const Token = @import("../token.zig");
const Tree = @import("../tree.zig").TreeType(Kind);
const View = @import("ast.zig").View;
const identifier = @import("identifier.zig");

pub const ConversionRange = struct {
    bang: u32,
    end_position: u32,
};

pub const ExpressionForbidden = struct {
    delimiter: []const u8,
    end: u32,
    source: []const u8,
    start: u32,
};

pub const FoldedKind = enum {
    bool,
    bytes,
    complex,
    ellipsis,
    float,
    int,
    none,
    string,
    tuple,

    pub fn is_literal_identity(kind: FoldedKind) bool {
        assert(@backingInt(kind) <= @backingInt(FoldedKind.tuple));

        return switch (kind) {
            .bytes, .complex, .float, .int, .string, .tuple => true,
            .bool, .ellipsis, .none => false,
        };
    }

    pub fn is_numeric(kind: FoldedKind) bool {
        assert(@backingInt(kind) <= @backingInt(FoldedKind.tuple));

        return switch (kind) {
            .bool, .complex, .float, .int => true,
            .bytes, .ellipsis, .none, .string, .tuple => false,
        };
    }

    pub fn is_sequence(kind: FoldedKind) bool {
        assert(@backingInt(kind) <= @backingInt(FoldedKind.tuple));

        return switch (kind) {
            .bytes, .string, .tuple => true,
            .bool, .complex, .ellipsis, .float, .int, .none => false,
        };
    }
};

pub const FrameKind = enum {
    class,
    comprehension,
    function,
    module,
};

pub const HexSlice = struct {
    start: u32,
    width: u32,
};

pub const ManglePair = struct {
    class_name: ?[]const u8,
    left: []const u8,
    mangle_left: bool,
    mangle_right: bool,
    right: []const u8,
};

pub const NameSet = struct {
    class_name: ?[]const u8,
    mangle: bool,
    mask: u32,
    power_of_two: bool,
    slots: []Span,
    source: []const u8,
    used: u32,

    pub fn init(
        slots: []Span,
        source: []const u8,
        class_name: ?[]const u8,
        mangle: bool,
    ) NameSet {
        assert(slots.len > 0);
        assert(slots.len <= std.math.maxInt(u32));
        if (class_name) |held| assert(held.len > 0);

        @memset(slots, Span.empty);

        const length: u32 = @intCast(slots.len);
        const power = std.math.isPowerOfTwo(length);

        return .{
            .class_name = class_name,
            .mangle = mangle,
            .mask = if (power) length - 1 else length,
            .power_of_two = power,
            .slots = slots,
            .source = source,
            .used = 0,
        };
    }

    pub fn insert(set: *NameSet, name: Span) bool {
        assert(name.length > 0);
        assert(name.end() <= set.source.len);
        assert(set.used < set.slots.len);

        const text = name.text(set.source);
        const digest = name_hash(text, set.class_name, set.mangle);
        const length: u32 = @intCast(set.slots.len);
        var slot: u32 = if (set.power_of_two) digest & set.mask else digest % length;

        for (0..set.slots.len) |_| {
            const held = set.slots[slot];

            if (held.length == 0) {
                set.slots[slot] = name;
                set.used += 1;

                return false;
            }

            const pair: ManglePair = .{
                .class_name = set.class_name,
                .left = held.text(set.source),
                .mangle_left = set.mangle,
                .mangle_right = set.mangle,
                .right = text,
            };

            if (mangled_equal(&pair)) return true;

            slot += 1;
            if (slot == length) slot = 0;
        }

        unreachable;
    }
};

pub const OctalEscape = struct {
    digits: u32,
    value: u32,
};

pub const SliceSeen = struct {
    class_name: ?[]const u8,
    items: []const Span,
    mangle: bool,
    name: Span,
    source: []const u8,
};

pub const TableSizing = struct {
    capacity: u32,
    item_count: u32,
};

pub const ParameterPass = enum(u8) {
    regular,
    vararg,
    kwarg,
};

pub fn binds_first_child(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .async_for, .comprehension, .@"for" => true,
        else => false,
    };

    if (result) assert(kind.is_node());
    if (result) assert(!opens_frame(kind));

    return result;
}

pub fn column_offset_unbumped(source: []const u8, span: Span) Span {
    assert(source.len <= std.math.maxInt(u32));
    assert(span.end() <= source.len);

    if (span.offset == 0) return span;

    const previous = source[span.offset - 1];
    if (previous == '\n') return span;
    if (previous == '\r') return span;

    return .{ .offset = span.offset - 1, .length = span.length };
}

pub fn f_string_conversion_spaced(held: View, range: ConversionRange) bool {
    assert(range.bang < range.end_position);
    assert(range.end_position <= held.token_end());

    if (range.bang + 2 >= range.end_position) return false;
    if (held.token_kind(range.bang + 1) != .identifier) return false;

    const conversion_end = held.token_at(range.bang + 1).span().end();
    const offset_next = held.token_at(range.bang + 2).span().offset;

    return conversion_end != offset_next;
}

pub fn f_string_expression_forbidden(query: *const ExpressionForbidden) bool {
    assert(query.delimiter.len == 1 or query.delimiter.len == 3);
    assert(query.start <= query.source.len);
    assert(query.end <= query.source.len);

    if (query.start > query.end) return false;

    const expression_bytes = query.source[query.start..query.end];
    if (std.mem.findScalar(u8, expression_bytes, '\\') != null) return true;
    return std.mem.find(u8, expression_bytes, query.delimiter) != null;
}

pub fn f_string_newline_unescaped_at(bytes: []const u8) ?u32 {
    assert(bytes.len <= std.math.maxInt(u32));

    var slashes: u32 = 0;
    var index: u32 = 0;

    while (index < bytes.len) {
        const byte = bytes[index];

        switch (byte) {
            '\\' => {
                slashes += 1;
                index += 1;

                continue;
            },
            '\n' => {
                if (slashes % 2 == 0) return index;
            },
            '\r' => {
                if (slashes % 2 == 0) return index;

                if (index + 1 < bytes.len) {
                    if (bytes[index + 1] == '\n') index += 1;
                }
            },
            else => {},
        }

        slashes = 0;
        index += 1;
    }

    assert(index == bytes.len);

    return null;
}

pub fn frame_kind_of(kind: Kind) FrameKind {
    assert(opens_frame(kind));

    const frame: FrameKind = if (opens_comprehension(kind))
        .comprehension
    else if (kind == .class_def)
        .class
    else
        .function;

    assert(frame != .module);

    return frame;
}

pub fn future_feature_known(name: []const u8) bool {
    assert(name.len > 0);

    const features = [_][]const u8{
        "absolute_import",
        "annotations",
        "barry_as_FLUFL",
        "division",
        "generator_stop",
        "generators",
        "nested_scopes",
        "print_function",
        "unicode_literals",
        "with_statement",
    };

    for (features) |feature| {
        if (identifier.equal(feature, name)) return true;
    }

    return false;
}

pub fn hex_fixed(content: []const u8, slice: HexSlice) ?u32 {
    assert(slice.width == 2 or slice.width == 4 or slice.width == 8);
    assert(slice.start <= content.len);

    if (content.len - slice.start < slice.width) return null;

    var value: u32 = 0;

    for (content[slice.start .. slice.start + slice.width]) |byte| {
        const digit = std.fmt.charToDigit(byte, 16) catch |err| switch (err) {
            error.InvalidCharacter => return null,
        };

        value = (value << 4) | digit;
    }

    if (slice.width == 2) assert(value <= 0xff);
    if (slice.width == 4) assert(value <= 0xffff);

    return value;
}

pub fn holds_targets(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .list, .parenthesized, .starred, .tuple => true,
        else => false,
    };

    if (result) assert(kind.is_node());
    if (result) assert(!opens_frame(kind));

    return result;
}

pub fn is_number_follower_keyword(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .and_keyword,
        .else_keyword,
        .for_keyword,
        .if_keyword,
        .in_keyword,
        .is_keyword,
        .not_keyword,
        .or_keyword,
        => true,
        else => false,
    };
}

pub fn is_pattern(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .match_as,
        .match_class,
        .match_mapping,
        .match_or,
        .match_sequence,
        .match_singleton,
        .match_star,
        .match_value,
        => true,
        else => false,
    };

    if (result) assert(!opens_frame(kind));

    return result;
}

pub fn mangled_equal(pair: *const ManglePair) bool {
    assert(pair.left.len <= std.math.maxInt(u32));
    assert(pair.right.len <= std.math.maxInt(u32));
    if (pair.class_name) |held| assert(held.len > 0);

    const class = pair.class_name orelse return identifier.equal(pair.left, pair.right);
    const left_private = pair.mangle_left and identifier.is_private(pair.left);
    const right_private = pair.mangle_right and identifier.is_private(pair.right);

    if (left_private == right_private) return identifier.equal(pair.left, pair.right);

    return identifier.spelled_equal(.{
        .left = &.{ .class = if (left_private) class else "", .text = pair.left },
        .right = &.{ .class = if (right_private) class else "", .text = pair.right },
    });
}

pub fn name_hash(text: []const u8, class_name: ?[]const u8, mangle: bool) u32 {
    assert(text.len > 0);
    if (class_name) |held| assert(held.len > 0);

    const class = class_name orelse return identifier.hash(text);
    if (!mangle) return identifier.hash(text);
    if (!identifier.is_private(text)) return identifier.hash(text);
    return identifier.spelled_hash(&.{ .class = class, .text = text });
}

pub fn name_table_length(sizing: TableSizing) ?u32 {
    assert(sizing.item_count > 0);
    assert(sizing.capacity > 0);

    if (sizing.item_count >= sizing.capacity) return null;

    const half = @divFloor(std.math.maxInt(u32), 2);
    if (sizing.item_count > half) return sizing.capacity;

    const power = std.math.ceilPowerOfTwo(u32, sizing.item_count * 2) catch |err| switch (err) {
        error.Overflow => return sizing.capacity,
    };

    return @min(power, sizing.capacity);
}

pub fn octal_escape_at(content: []const u8, start: u32) OctalEscape {
    assert(start < content.len);
    assert(content[start] >= '0');
    assert(content[start] <= '7');

    var digits: u32 = 1;
    var value: u32 = content[start] - '0';

    for (1..3) |step| {
        if (start + step >= content.len) break;

        const byte = content[start + step];
        if (byte < '0') break;
        if (byte > '7') break;

        value = value * 8 + (byte - '0');
        digits += 1;
    }

    assert(digits >= 1);
    assert(digits <= 3);

    return .{ .digits = digits, .value = value };
}

pub fn opens_comprehension(kind: Kind) bool {
    assert(kind.is_node());

    const result = switch (kind) {
        .dict_comp, .generator_exp, .list_comp, .set_comp => true,
        else => false,
    };

    if (result) assert(kind.is_node());
    if (result) assert(kind != .comprehension);

    return result;
}

pub fn opens_frame(kind: Kind) bool {
    assert(kind.is_node());

    const own = switch (kind) {
        .async_function_def, .class_def, .function_def, .lambda => true,
        else => false,
    };

    const result = own or opens_comprehension(kind);

    if (own) assert(!opens_comprehension(kind));
    if (result) assert(kind.is_node());

    return result;
}

pub fn span_slice_seen(query: *const SliceSeen) bool {
    assert(query.items.len <= std.math.maxInt(u32));
    assert(query.name.end() <= query.source.len);
    if (query.class_name) |held| assert(held.len > 0);

    const text = query.name.text(query.source);

    for (query.items) |held| {
        const pair: ManglePair = .{
            .class_name = query.class_name,
            .left = held.text(query.source),
            .mangle_left = query.mangle,
            .mangle_right = query.mangle,
            .right = text,
        };

        if (mangled_equal(&pair)) return true;
    }

    return false;
}

pub fn surrogate_escape_present(content: []const u8) bool {
    assert(content.len <= std.math.maxInt(u32));

    var index: u32 = 0;

    while (index < content.len) {
        if (content[index] != '\\') {
            index += 1;

            continue;
        }

        if (index + 1 >= content.len) break;

        switch (content[index + 1]) {
            'u' => {
                if (hex_fixed(content, .{ .start = index + 2, .width = 4 })) |value| {
                    const surrogate = value >= 0xd800 and value <= 0xdfff;
                    if (surrogate) return true;

                    index += 6;

                    continue;
                }

                index += 2;
            },
            'U' => {
                if (hex_fixed(content, .{ .start = index + 2, .width = 8 })) |value| {
                    const surrogate = value >= 0xd800 and value <= 0xdfff;
                    if (surrogate) return true;

                    index += 10;

                    continue;
                }

                index += 2;
            },
            '\r' => {
                const crlf = index + 2 < content.len and content[index + 2] == '\n';
                index += if (crlf) 3 else 2;
            },
            else => index += 2,
        }
    }

    assert(index <= content.len);

    return false;
}

pub fn unicode_escape_advance(content: []const u8, index: u32) u32 {
    assert(index + 1 < content.len);
    assert(content[index] == '\\');

    switch (content[index + 1]) {
        'u' => {
            const matched = hex_fixed(content, .{ .start = index + 2, .width = 4 }) != null;
            return if (matched) 6 else 2;
        },
        'U' => {
            const matched = hex_fixed(content, .{ .start = index + 2, .width = 8 }) != null;
            return if (matched) 10 else 2;
        },
        'N' => {
            if (index + 2 < content.len) {
                if (content[index + 2] == '{') {
                    if (std.mem.findScalarPos(u8, content, index + 3, '}')) |close| {
                        const advance: u32 = @intCast(close - index + 1);

                        assert(advance >= 4);

                        return advance;
                    }
                }
            }

            return 2;
        },
        else => unreachable,
    }
}

pub fn walrus_comprehension(walrus: View) ?u32 {
    assert(walrus.kind() == .named_expr);

    const tree = walrus.tree;
    var below = walrus.index();
    var child = tree.rise_of(walrus.index()).top;

    assert(child <= below);

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(child) orelse return null;
        const kind = tree.kind_at(parent);

        if (kind == .lambda) {
            if (tree.sibling_next_of(child) == null) return null;
        }

        if (opens_comprehension(kind)) {
            const first = walrus.at(parent).child_first_of(.comprehension) orelse return parent;

            if (child == first.index()) {
                const iterable = first.child_at(1) orelse return parent;
                if (below == iterable.index()) return null;
            }

            return parent;
        }

        below = child;
        child = tree.rise_of(parent).top;
    }

    return null;
}

pub fn debug_class_span_38(held: View, name: Span) Span {
    assert(held.kind() == .class_def);
    assert(name.length <= std.math.maxInt(u32) - name.offset);

    if (held.as_class()) |class| {
        var bases = class.bases();
        var keywords = class.keywords();

        if (bases.next() != null) return name;
        if (keywords.next() != null) return name;
    }

    if (held.token_first(.paren_open) != null) {
        if (held.token_first(.paren_close)) |close| return held.token_at(close).span();
    }

    if (held.token_first(.colon)) |colon| {
        const next = colon + 1;
        if (next < held.token_end()) return held.token_at(next).span();
    }

    return name;
}

pub fn except_tuple_has_colon(
    options: *const struct { handler: View, tuple: View },
    raw: []const Kind,
) bool {
    assert(options.handler.kind() == .except_handler);
    assert(options.tuple.kind() == .tuple);
    assert(options.handler.token_end() <= raw.len);

    const limit = options.handler.token_end();

    var position = skip_comments_range(raw, .{
        .limit = limit,
        .start = options.tuple.token_end(),
    });

    if (position < limit) {
        if (raw[position] == .as_keyword) {
            position = skip_comments_range(raw, .{ .limit = limit, .start = position + 1 });
            if (position >= limit) return false;
            if (raw[position] != .identifier) return false;

            position = skip_comments_range(raw, .{ .limit = limit, .start = position + 1 });
        }
    }

    return position < limit and raw[position] == .colon;
}

pub fn type_alias_default_uses_full_312(held: View, position: u32, raw: []const Kind) bool {
    assert(position >= held.token_start());
    assert(position < held.token_end());
    assert(held.token_end() <= raw.len);

    const limit = held.token_end();
    const next = skip_comments_range(raw, .{ .limit = limit, .start = position + 1 });
    if (next >= limit) return false;

    const kind_first = raw[next];

    if (held.kind() == .type_var_tuple) return kind_first != .star;
    if (held.kind() != .type_var) return false;
    if (held.token_first(.colon) != null) return false;
    if (!starts_bitwise_or(kind_first)) return false;

    const child = held.child_first() orelse return false;
    return child.kind() != .named_expr;
}

pub fn starred_subscript_310_span(
    tree: *const Tree,
    tokens: []const Token,
    raw: []const Kind,
    options: struct { node: u32, subscript: u32 },
) ?Span {
    assert(tree.kind_at(options.subscript) == .subscript);
    assert(options.node < tree.count());

    if (subscript_has_slice(tree, tokens, raw, options.subscript)) return null;

    if (is_sole_starred_index(tree, .{ .node = options.node, .subscript = options.subscript })) {
        if (sole_starred_inner_hint(tree, tokens, raw, options.node)) |inner| return inner;
    }

    if (subscript_has_nested_starred_subscript(tree, tokens, raw, options.subscript)) return null;

    return subscript_bracket_expression_span_310(tree, tokens, raw, options.subscript);
}

fn subscript_bracket_expression_span_310(
    tree: *const Tree,
    tokens: []const Token,
    raw: []const Kind,
    subscript: u32,
) ?Span {
    assert(tree.kind_at(subscript) == .subscript);
    assert(tokens.len == raw.len);

    var current = subscript;

    for (0..tree.count()) |_| {
        const parent = tree.parent_of(current) orelse return null;

        switch (tree.kind_at(parent)) {
            .attribute, .await, .bin_op, .bool_op, .compare, .if_exp, .unary_op => {
                current = parent;
            },
            .call, .subscript => {
                if (child_ordinal(tree, .{ .node = parent, .ordinal = 0 }) == current) {
                    current = parent;
                } else {
                    return node_span(tree, tokens, current);
                }
            },
            .starred => return starred_parent_310_span(tree, tokens, raw, .{
                .current = current,
                .starred = parent,
            }),
            .arg, .arguments, .formatted_value, .keyword, .list, .parenthesized, .set => {
                return node_span(tree, tokens, current);
            },
            .dict => {
                if (preceded_by_double_star(tree, raw, .{ .child = current, .parent = parent })) {
                    return null;
                }

                return node_span(tree, tokens, current);
            },
            .tuple => {
                const parent_view = View.init(tree, tokens, raw, parent);
                if (parent_view.token_first(.paren_open) != null) {
                    return node_span(tree, tokens, current);
                }

                const grand = tree.parent_of(parent) orelse return null;

                if (tree.kind_at(grand) == .subscript) {
                    if (child_ordinal(tree, .{ .node = grand, .ordinal = 1 }) == parent) {
                        return node_span(tree, tokens, current);
                    }
                }

                return null;
            },
            else => return null,
        }
    }

    return null;
}

fn starred_parent_310_span(
    tree: *const Tree,
    tokens: []const Token,
    raw: []const Kind,
    options: struct { current: u32, starred: u32 },
) ?Span {
    assert(tree.kind_at(options.starred) == .starred);
    assert(options.current < tree.count());
    assert(tokens.len == raw.len);

    const grand = tree.parent_of(options.starred) orelse return null;

    return switch (tree.kind_at(grand)) {
        .call => node_span(tree, tokens, options.current),
        .list, .parenthesized, .set => if (child_ordinal(tree, .{
            .node = grand,
            .ordinal = 0,
        }) == options.starred)
            node_span(tree, tokens, options.current)
        else
            null,
        .tuple => blk: {
            const grand_view = View.init(tree, tokens, raw, grand);

            if (grand_view.token_first(.paren_open) != null) {
                break :blk if (child_ordinal(tree, .{
                    .node = grand,
                    .ordinal = 0,
                }) == options.starred)
                    node_span(tree, tokens, options.current)
                else
                    null;
            }

            const great = tree.parent_of(grand) orelse break :blk null;
            const sole_sub = tree.kind_at(great) == .subscript and
                child_ordinal(tree, .{ .node = great, .ordinal = 1 }) == grand and
                tree.child_first_of(grand) == options.starred and
                tree.sibling_next_of(options.starred) == null;

            break :blk if (sole_sub) node_span(tree, tokens, options.current) else null;
        },
        .subscript => if (child_ordinal(tree, .{ .node = grand, .ordinal = 1 }) == options.starred)
            node_span(tree, tokens, options.current)
        else
            null,
        else => null,
    };
}

fn sole_starred_inner_hint(
    tree: *const Tree,
    tokens: []const Token,
    raw: []const Kind,
    starred: u32,
) ?Span {
    assert(tree.kind_at(starred) == .starred);
    assert(tokens.len == raw.len);

    var current = starred;

    for (0..tree.count()) |_| {
        const operand = tree.child_first_of(current) orelse return null;
        const inner = starred_subscript_base_in(tree, tokens, raw, operand) orelse return null;

        if (sole_starred_child(tree, inner)) |star_next| {
            if (sole_starred_inner_hint_next(tree, tokens, raw, star_next)) {
                current = star_next;

                continue;
            }
        }

        return node_span(tree, tokens, operand);
    }

    return null;
}

fn is_sole_starred_index(tree: *const Tree, options: struct { node: u32, subscript: u32 }) bool {
    assert(tree.kind_at(options.subscript) == .subscript);
    assert(tree.kind_at(options.node) == .starred);

    return sole_starred_child(tree, options.subscript) == options.node;
}

fn sole_starred_child(tree: *const Tree, subscript: u32) ?u32 {
    assert(tree.kind_at(subscript) == .subscript);
    assert(subscript < tree.count());

    const index_node = child_ordinal(tree, .{ .node = subscript, .ordinal = 1 }) orelse return null;
    if (tree.kind_at(index_node) == .starred) return index_node;
    if (tree.kind_at(index_node) != .tuple) return null;

    const first = tree.child_first_of(index_node) orelse return null;
    if (tree.sibling_next_of(first) != null) return null;
    if (tree.kind_at(first) != .starred) return null;
    return first;
}

fn sole_starred_inner_hint_next(
    tree: *const Tree,
    tokens: []const Token,
    raw: []const Kind,
    starred: u32,
) bool {
    assert(tree.kind_at(starred) == .starred);
    assert(tokens.len == raw.len);

    const operand = tree.child_first_of(starred) orelse return false;
    return starred_subscript_base_in(tree, tokens, raw, operand) != null;
}

fn starred_subscript_base_in(
    tree: *const Tree,
    tokens: []const Token,
    raw: []const Kind,
    root: u32,
) ?u32 {
    assert(root < tree.count());
    assert(tokens.len == raw.len);

    var current = root;

    for (0..tree.count()) |_| {
        switch (tree.kind_at(current)) {
            .subscript => {
                if (is_starred_subscript_node(tree, tokens, raw, current)) {
                    if (!subscript_has_slice(tree, tokens, raw, current)) return current;
                }

                current = child_ordinal(tree, .{
                    .node = current,
                    .ordinal = 0,
                }) orelse return null;
            },
            .attribute, .call => {
                current = child_ordinal(tree, .{
                    .node = current,
                    .ordinal = 0,
                }) orelse return null;
            },
            else => return null,
        }
    }

    return null;
}

fn subscript_has_nested_starred_subscript(
    tree: *const Tree,
    tokens: []const Token,
    raw: []const Kind,
    subscript: u32,
) bool {
    assert(tree.kind_at(subscript) == .subscript);
    assert(tokens.len == raw.len);

    const index_node = child_ordinal(tree, .{
        .node = subscript,
        .ordinal = 1,
    }) orelse return false;

    const end_token = tree.at(index_node).token_end;
    var candidate = index_node + 1;

    while (candidate < tree.count()) : (candidate += 1) {
        if (tree.at(candidate).token_start >= end_token) break;
        if (tree.kind_at(candidate) != .subscript) continue;
        if (is_starred_subscript_node(tree, tokens, raw, candidate)) return true;
    }

    return false;
}

fn is_starred_subscript_node(
    tree: *const Tree,
    tokens: []const Token,
    raw: []const Kind,
    subscript: u32,
) bool {
    assert(tree.kind_at(subscript) == .subscript);
    assert(tokens.len == raw.len);

    const index_node = child_ordinal(tree, .{
        .node = subscript,
        .ordinal = 1,
    }) orelse return false;

    const index_kind = tree.kind_at(index_node);
    if (index_kind == .starred) return true;
    if (index_kind != .tuple) return false;
    if (View.init(tree, tokens, raw, index_node).token_first(.paren_open) != null) return false;

    var child = tree.child_first_of(index_node);

    for (0..tree.count()) |_| {
        const held = child orelse return false;
        if (tree.kind_at(held) == .starred) return true;

        child = tree.sibling_next_of(held);
    }

    return false;
}

fn subscript_has_slice(
    tree: *const Tree,
    tokens: []const Token,
    raw: []const Kind,
    subscript: u32,
) bool {
    assert(tree.kind_at(subscript) == .subscript);
    assert(tokens.len == raw.len);

    const index_node = child_ordinal(tree, .{
        .node = subscript,
        .ordinal = 1,
    }) orelse return false;

    const index_kind = tree.kind_at(index_node);
    if (index_kind == .slice) return true;
    if (index_kind != .tuple) return false;
    if (View.init(tree, tokens, raw, index_node).token_first(.paren_open) != null) return false;

    var child = tree.child_first_of(index_node);

    for (0..tree.count()) |_| {
        const held = child orelse return false;
        if (tree.kind_at(held) == .slice) return true;

        child = tree.sibling_next_of(held);
    }

    return false;
}

fn preceded_by_double_star(
    tree: *const Tree,
    raw: []const Kind,
    options: struct { child: u32, parent: u32 },
) bool {
    assert(options.parent < options.child);
    assert(options.child < tree.count());
    assert(tree.at(options.child).token_start <= raw.len);

    const start = tree.at(options.parent).token_start;
    var position = tree.at(options.child).token_start;

    while (position > start) {
        position -= 1;

        if (raw[position] == .comment) continue;
        return raw[position] == .star_star;
    }

    return false;
}

fn child_ordinal(tree: *const Tree, options: struct { node: u32, ordinal: u32 }) ?u32 {
    assert(options.node < tree.count());
    assert(options.ordinal < tree.count());

    var child = tree.child_first_of(options.node);
    var index: u32 = 0;

    while (child) |held| : (index += 1) {
        if (index == options.ordinal) return held;

        child = tree.sibling_next_of(held);
    }

    return null;
}

fn node_span(tree: *const Tree, tokens: []const Token, node: u32) Span {
    assert(node < tree.count());
    assert(tokens.len <= std.math.maxInt(u32));

    return tree.at(node).span(Token, tokens);
}

fn skip_comments_range(raw: []const Kind, bounds: struct { limit: u32, start: u32 }) u32 {
    assert(bounds.start <= bounds.limit);
    assert(bounds.limit <= raw.len);

    var position = bounds.start;

    while (position < bounds.limit) : (position += 1) {
        if (raw[position] != .comment) break;
    }

    assert(position <= bounds.limit);

    return position;
}

pub fn parameter_pass_of(raw: []const Kind, argument_start: u32) ParameterPass {
    assert(argument_start <= raw.len);
    assert(raw.len <= std.math.maxInt(u32));

    var position = argument_start;

    while (position > 0) {
        position -= 1;

        if (raw[position] == .comment) continue;

        return switch (raw[position]) {
            .star => .vararg,
            .star_star => .kwarg,
            else => .regular,
        };
    }

    return .regular;
}

fn starts_bitwise_or(kind: Kind) bool {
    assert(kind.is_token());

    return switch (kind) {
        .await_keyword,
        .brace_open,
        .bracket_open,
        .ellipsis,
        .false_keyword,
        .f_string_start,
        .identifier,
        .minus,
        .none_keyword,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        .paren_open,
        .plus,
        .string_bytes,
        .string_plain,
        .tilde,
        .true_keyword,
        => true,
        else => false,
    };
}

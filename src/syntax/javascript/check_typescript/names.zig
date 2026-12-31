const std = @import("std");
const assert = std.debug.assert;
const Context = @import("../check_context.zig").Context;
const Kind = @import("../kind.zig").Kind;
const TreeType = @import("../../tree.zig").TreeType;
const TrieType = @import("../trie.zig").TrieType;
const scan = @import("scan.zig");
const tokens = @import("../check_ecmascript.zig").tokens;
const Tree = TreeType(Kind);

pub const MemberName = struct {
    atom: tokens.NameAtom,
    is_computed: bool = false,
    is_private: bool = false,
    number: ?f64 = null,

    pub fn eql(name: *const MemberName, other: *const MemberName) bool {
        assert(name.atom.text.len <= std.math.maxInt(u32));
        assert(other.atom.text.len <= std.math.maxInt(u32));

        if (name.is_computed != other.is_computed) return false;
        if (name.is_private != other.is_private) return false;

        var buffer: NumberBuffer = undefined;

        if (name.number) |value| {
            if (other.number) |held| return value == held;
            return tokens.name_eql_ascii(&other.atom, number_text(&buffer, value));
        }

        if (other.number) |held| {
            return tokens.name_eql_ascii(&name.atom, number_text(&buffer, held));
        }

        return tokens.name_eql(&.{ .first = name.atom, .second = other.atom });
    }

    pub fn hash(name: *const MemberName) u32 {
        assert(name.atom.text.len <= std.math.maxInt(u32));

        var buffer: NumberBuffer = undefined;
        const atom: tokens.NameAtom = if (name.number) |value|
            .{ .is_string = false, .text = number_text(&buffer, value) }
        else
            name.atom;

        const wide = tokens.name_hash(&atom);
        const high: u32 = @intCast(wide >> 32);
        const low: u32 = @truncate(wide);

        return high ^ low;
    }
};

pub const NumberBuffer = [number_text_max]u8;

pub fn MemberTableType(comptime Value: type) type {
    return struct {
        entries: Entries,

        const Entries = TrieType(Entry);
        const Table = @This();

        pub const Entry = struct {
            key: u32,
            value: Value,
        };

        pub const Matches = struct {
            context: *const Context,
            hashed: Entries.Matches,
            name: MemberName,
            tree: *const Tree,

            pub fn next(matches: *Matches) ?*Entry {
                const scratch = matches.context.scratch;

                assert(matches.name.atom.text.len <= std.math.maxInt(u32));

                for (0..scratch.used + 1) |_| {
                    const entry = matches.hashed.advance(scratch) orelse return null;
                    const held = symbol_name(matches.context, matches.tree, entry.key).?;
                    if (held.eql(&matches.name)) return entry;
                }

                unreachable;
            }
        };

        pub const empty: Table = .{ .entries = .empty };

        pub fn find(
            table: *const Table,
            context: *const Context,
            tree: *const Tree,
            name: *const MemberName,
        ) Matches {
            assert(context.tokens.len == context.raw.len);
            assert(name.atom.text.len <= std.math.maxInt(u32));

            return .{
                .context = context,
                .hashed = table.entries.find(context.scratch, name.hash()),
                .name = name.*,
                .tree = tree,
            };
        }

        pub fn insert(
            table: *Table,
            context: *const Context,
            tree: *const Tree,
            key: u32,
            value: Value,
        ) bool {
            assert(key < tree.count());
            assert(context.tokens.len == context.raw.len);

            const name = symbol_name(context, tree, key).?;
            const entry: Entry = .{ .key = key, .value = value };

            return table.entries.insert(context.scratch, name.hash(), entry) != null;
        }
    };
}

pub const TextTable = struct {
    entries: TrieType(u32),

    pub const Kept = enum {
        exhausted,
        fresh,
        repeated,
    };

    pub const empty: TextTable = .{ .entries = .empty };

    pub fn keep(table: *TextTable, context: *const Context, tree: *const Tree, node: u32) Kept {
        assert(node < tree.count());
        assert(context.tokens.len == context.raw.len);

        const scratch = context.scratch;
        const text = context.node_text(tree, node);
        const hash = std.hash.Fnv1a_32.hash(text);
        var matches = table.entries.find(scratch, hash);

        for (0..scratch.used + 1) |_| {
            const held = matches.advance(scratch) orelse break;
            if (std.mem.eql(u8, context.node_text(tree, held.*), text)) return .repeated;
        }

        const inserted = table.entries.insert(scratch, hash, node);

        return if (inserted == null) .exhausted else .fresh;
    }
};

const NumberWriter = struct {
    buffer: *NumberBuffer,
    count: usize = 0,

    fn put(writer: *NumberWriter, text: []const u8) void {
        assert(writer.count + text.len <= writer.buffer.len);
        assert(text.len > 0);

        @memcpy(writer.buffer[writer.count..][0..text.len], text);
        writer.count += text.len;
    }

    fn put_zeros(writer: *NumberWriter, count: usize) void {
        assert(count < number_digits_max);
        assert(writer.count + count <= writer.buffer.len);

        for (0..count) |_| writer.put("0");
    }

    fn put_digits(writer: *NumberWriter, digits: []const u8, point: i32) void {
        assert(digits.len > 0);
        assert(digits.len <= 17);
        assert(@abs(point) < 400);

        const length: i32 = @intCast(digits.len);

        if (point > 21) return writer.put_exponent(digits, point - 1);
        if (point < -5) return writer.put_exponent(digits, point - 1);

        if (point >= length) {
            writer.put(digits);
            writer.put_zeros(@intCast(point - length));

            return;
        }

        if (point > 0) {
            const split: usize = @intCast(point);

            writer.put(digits[0..split]);
            writer.put(".");
            writer.put(digits[split..]);

            return;
        }

        writer.put("0.");
        writer.put_zeros(@intCast(-point));
        writer.put(digits);
    }

    fn put_exponent(writer: *NumberWriter, digits: []const u8, exponent: i32) void {
        assert(digits.len > 0);
        assert(exponent != 0);

        writer.put(digits[0..1]);

        if (digits.len > 1) {
            writer.put(".");
            writer.put(digits[1..]);
        }

        writer.put(if (exponent > 0) "e+" else "e-");

        const rest = writer.buffer[writer.count..];
        const printed = std.mem.print(rest, "{d}", .{@abs(exponent)}) catch unreachable;

        writer.count += printed.len;
    }
};

const number_digits_max: u32 = 32;
const number_text_max: usize = 40;

pub fn member_name(context: *const Context, tree: *const Tree, key: u32) ?MemberName {
    assert(key < tree.count());
    assert(context.tokens.len == context.raw.len);

    const text = context.node_text(tree, key);

    return switch (tree.kind_at(key)) {
        .identifier_node,
        .property_identifier,
        .shorthand_property_identifier,
        .shorthand_property_identifier_pattern,
        .type_identifier,
        .undefined,
        => .{ .atom = .{ .is_string = false, .text = text } },
        .private_property_identifier => .{
            .atom = .{ .is_string = false, .text = text },
            .is_private = true,
        },
        .computed_property_name => computed_name(context, tree, key),
        else => literal_name(context, tree, key),
    };
}

pub fn symbol_name(context: *const Context, tree: *const Tree, key: u32) ?MemberName {
    assert(key < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (member_name(context, tree, key)) |name| return name;
    if (tree.kind_at(key) != .computed_property_name) return null;

    const inner = tree.child_first_of(key) orelse return null;

    return .{
        .atom = .{ .is_string = false, .text = context.node_text(tree, inner) },
        .is_computed = true,
    };
}

pub fn symbols_equal(context: *const Context, tree: *const Tree, keys: [2]u32) bool {
    assert(keys[0] < tree.count());
    assert(keys[1] < tree.count());

    const first = symbol_name(context, tree, keys[0]) orelse return false;
    const second = symbol_name(context, tree, keys[1]) orelse return false;

    return first.eql(&second);
}

fn computed_name(context: *const Context, tree: *const Tree, key: u32) ?MemberName {
    assert(key < tree.count());
    assert(tree.kind_at(key) == .computed_property_name);

    const inner = tree.child_first_of(key) orelse return null;

    return signed_name(context, tree, inner);
}

pub fn signed_name(context: *const Context, tree: *const Tree, inner: u32) ?MemberName {
    assert(inner < tree.count());
    assert(context.tokens.len == context.raw.len);

    if (tree.kind_at(inner) != .unary_expression) return literal_name(context, tree, inner);
    if (context.raw[tree.at(inner).token_start] != .minus) return null;

    const operand = tree.child_first_of(inner) orelse return null;
    const name = literal_name(context, tree, operand) orelse return null;
    const value = name.number orelse return null;
    if (value == 0) return .{ .atom = .{ .is_string = false, .text = "-0" } };

    return .{ .atom = name.atom, .number = -value };
}

pub fn literal_name(context: *const Context, tree: *const Tree, node: u32) ?MemberName {
    assert(node < tree.count());
    assert(context.tokens.len == context.raw.len);

    const text = context.node_text(tree, node);

    switch (tree.kind_at(node)) {
        .string_node => return .{ .atom = .{ .is_string = true, .text = text } },
        .template_string => {
            if (scan.has_child_kind(tree, node, .template_substitution)) return null;
            return .{ .atom = .{ .is_string = true, .text = text } };
        },
        .number_node => {
            if (scan.is_bigint_literal(text)) return null;
            return .{
                .atom = .{ .is_string = false, .text = text },
                .number = number_value(text),
            };
        },
        else => return null,
    }
}

pub fn is_numeric_name(atom: tokens.NameAtom) bool {
    assert(atom.text.len <= std.math.maxInt(u32));
    assert(number_digits_max < number_text_max);

    var decoder: tokens.UTF16Decoder = .init(&atom);
    var buffer: [number_digits_max]u8 = undefined;
    var count: usize = 0;

    for (0..buffer.len + 1) |_| {
        const unit = decoder.next() orelse break;
        if (unit >= 0x80) return false;
        if (count >= buffer.len) return false;

        buffer[count] = @intCast(unit);
        count += 1;
    }

    const text = buffer[0..count];

    for (text) |byte| {
        switch (byte) {
            '+', '-', '.', '0'...'9', 'e' => {},
            else => return false,
        }
    }

    const value = std.fmt.parseFloat(f64, text) catch |err| switch (err) {
        error.InvalidCharacter => return false,
    };

    if (!std.math.isFinite(value)) return false;

    var printed: NumberBuffer = undefined;

    return std.mem.eql(u8, number_text(&printed, value), text);
}

pub fn number_value(text: []const u8) ?f64 {
    assert(text.len <= std.math.maxInt(u32));

    if (text.len == 0) return null;
    if (scan.is_bigint_literal(text)) return null;

    var buffer: [128]u8 = undefined;
    var count: usize = 0;

    for (text) |byte| {
        if (byte == '_') continue;
        if (count >= buffer.len) return null;

        buffer[count] = byte;
        count += 1;
    }

    const clean = buffer[0..count];
    if (count == 0) return null;
    if (number_radix(clean)) |radix| return number_of_radix(clean[2..], radix);

    return std.fmt.parseFloat(f64, clean) catch |err| switch (err) {
        error.InvalidCharacter => null,
    };
}

fn number_radix(text: []const u8) ?u8 {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    if (text.len < 2) return null;
    if (text[0] != '0') return null;

    return switch (text[1]) {
        'x', 'X' => 16,
        'o', 'O' => 8,
        'b', 'B' => 2,
        else => null,
    };
}

fn number_of_radix(digits: []const u8, radix: u8) ?f64 {
    assert(digits.len <= std.math.maxInt(u32));
    assert(radix == 2 or radix == 8 or radix == 16);

    const value = std.fmt.parseInt(u512, digits, radix) catch |err| switch (err) {
        error.InvalidCharacter, error.Overflow => return null,
    };

    const result: f64 = @floatFromInt(value);

    assert(result >= 0);

    return result;
}

pub fn number_text(buffer: *NumberBuffer, value: f64) []const u8 {
    assert(buffer.len == number_text_max);
    assert(number_digits_max > 17);

    if (std.math.isNan(value)) return "NaN";
    if (value == std.math.inf(f64)) return "Infinity";
    if (value == -std.math.inf(f64)) return "-Infinity";
    if (value == 0) return "0";

    var raw: [number_digits_max]u8 = undefined;
    const scientific = std.mem.print(&raw, "{e}", .{@abs(value)}) catch unreachable;
    const mark = std.mem.findScalar(u8, scientific, 'e').?;
    const exponent = std.fmt.parseInt(i32, scientific[mark + 1 ..], 10) catch unreachable;
    var digits: [number_digits_max]u8 = undefined;
    var count: usize = 0;

    for (scientific[0..mark]) |byte| {
        if (byte == '.') continue;

        digits[count] = byte;
        count += 1;
    }

    var writer: NumberWriter = .{ .buffer = buffer };

    if (value < 0) writer.put("-");

    writer.put_digits(digits[0..count], exponent + 1);

    return buffer[0..writer.count];
}

test "number text follows Number::toString" {
    const Case = struct { text: []const u8, value: f64 };
    const cases = [_]Case{
        .{ .text = "0", .value = -0.0 },
        .{ .text = "1", .value = 1 },
        .{ .text = "-1.5", .value = -1.5 },
        .{ .text = "100", .value = 1e2 },
        .{ .text = "123456789012345680000", .value = 1.2345678901234568e20 },
        .{ .text = "1e+21", .value = 1e21 },
        .{ .text = "1.5e+300", .value = 1.5e300 },
        .{ .text = "0.000001", .value = 1e-6 },
        .{ .text = "1e-7", .value = 1e-7 },
        .{ .text = "1.7976931348623157e+308", .value = std.math.floatMax(f64) },
        .{ .text = "5e-324", .value = std.math.floatTrueMin(f64) },
        .{ .text = "-Infinity", .value = -std.math.inf(f64) },
    };

    for (cases) |case| {
        var buffer: NumberBuffer = undefined;

        try std.testing.expectEqualStrings(case.text, number_text(&buffer, case.value));
    }
}

test "number text reads back as the same number" {
    var prng: std.Random.DefaultPrng = .init(0x7e57);
    const random = prng.random();

    for (0..4096) |_| {
        const value: f64 = @bitCast(random.int(u64));
        if (!std.math.isFinite(value)) continue;

        var buffer: NumberBuffer = undefined;
        const text = number_text(&buffer, value);

        try std.testing.expectEqual(value, try std.fmt.parseFloat(f64, text));
        try std.testing.expect(is_numeric_name(.{ .is_string = false, .text = text }));
    }
}

test "numeric names are the ones Number::toString prints" {
    for ([_][]const u8{ "\"\\u0031\"", "\"1\\x30\"", "'1e+21'", "\"-1\"", "'0.5'" }) |text| {
        try std.testing.expect(is_numeric_name(.{ .is_string = true, .text = text }));
    }

    for ([_][]const u8{ "\"-0\"", "\"01\"", "'1e21'", "\"NaN\"", "'Infinity'", "''" }) |text| {
        try std.testing.expect(!is_numeric_name(.{ .is_string = true, .text = text }));
    }
}

const std = @import("std");
const assert = std.debug.assert;
const NameBytes = @import("semantic.zig").NameBytes;

const KeyBytes = union(enum) {
    name: NameBytes,
    number: Number,

    const Number = struct {
        buffer: [number_bytes_max]u8,
        cursor: u32,
        length: u32,
    };

    fn init(spelled: []const u8) KeyBytes {
        assert(spelled.len <= std.math.maxInt(u32));

        if (spells_a_number(spelled)) {
            var number: Number = .{ .buffer = undefined, .cursor = 0, .length = 0 };

            if (number_write(spelled, &number.buffer)) |length| {
                assert(length > 0);

                number.length = length;

                return .{ .number = number };
            }
        }

        const template = spelled.len > 1 and spelled[0] == '`' and spelled[spelled.len - 1] == '`';
        return .{ .name = .init(if (template) spelled[1 .. spelled.len - 1] else spelled) };
    }

    fn next(key: *KeyBytes) ?u8 {
        switch (key.*) {
            .name => |*bytes| return bytes.next(),
            .number => |*number| {
                assert(number.cursor <= number.length);
                assert(number.length <= number_bytes_max);

                if (number.cursor == number.length) return null;

                const byte = number.buffer[number.cursor];

                number.cursor += 1;

                return byte;
            },
        }
    }
};

pub const Pair = struct {
    left: []const u8,
    right: []const u8,
};

const Decimal = struct {
    digits: []const u8,
    exponent: i32,
};

const cleaned_bytes_max: u32 = 128;
const fixed_digits_max: i32 = 21;
const fixed_zeros_max: i32 = 5;
const number_bytes_max: u32 = 32;

pub fn keys_order(pair: *const Pair) std.math.Order {
    assert(pair.left.len <= std.math.maxInt(u32));
    assert(pair.right.len <= std.math.maxInt(u32));

    const spelled = needs_a_value(pair.left) or needs_a_value(pair.right);
    if (!spelled) return std.mem.order(u8, pair.left, pair.right);

    var left: KeyBytes = .init(pair.left);
    var right: KeyBytes = .init(pair.right);

    for (0..@max(pair.left.len, pair.right.len) + number_bytes_max + 1) |_| {
        const left_byte = left.next();
        const right_byte = right.next();

        if (left_byte == null) return if (right_byte == null) .eq else .lt;
        if (right_byte == null) return .gt;
        if (left_byte.? != right_byte.?) return std.math.order(left_byte.?, right_byte.?);
    }

    return .eq;
}

pub fn key_hash(spelled: []const u8) u32 {
    assert(spelled.len <= std.math.maxInt(u32));

    if (!needs_a_value(spelled)) return std.hash.Fnv1a_32.hash(spelled);

    var bytes: KeyBytes = .init(spelled);
    var hash: std.hash.Fnv1a_32 = .init();

    for (0..spelled.len + number_bytes_max + 1) |_| {
        const byte = bytes.next() orelse break;

        hash.update(&.{byte});
    }

    return hash.final();
}

pub fn keys_equal(pair: *const Pair) bool {
    assert(pair.left.len <= std.math.maxInt(u32));
    assert(pair.right.len <= std.math.maxInt(u32));

    return keys_order(pair) == .eq;
}

pub fn quotes_carry_meaning(content: []const u8) bool {
    assert(content.len > 0);
    assert(content.len <= std.math.maxInt(u32));

    return switch (content[0]) {
        '"', '#', '\'', '.', '0'...'9' => true,
        else => false,
    };
}

fn needs_a_value(spelled: []const u8) bool {
    assert(spelled.len <= std.math.maxInt(u32));

    if (spelled.len == 0) return false;

    switch (spelled[0]) {
        '"', '\'', '.', '0'...'9', '`' => return true,
        else => {},
    }

    return std.mem.findScalar(u8, spelled, '\\') != null;
}

fn spells_a_number(spelled: []const u8) bool {
    assert(spelled.len <= std.math.maxInt(u32));

    if (spelled.len == 0) return false;
    if (std.ascii.isDigit(spelled[0])) return true;
    if (spelled.len < 2) return false;
    return spelled[0] == '.' and std.ascii.isDigit(spelled[1]);
}

fn number_write(spelled: []const u8, out: *[number_bytes_max]u8) ?u32 {
    assert(spells_a_number(spelled));
    assert(spelled.len > 0);

    var buffer: [cleaned_bytes_max]u8 = undefined;
    var length: u32 = 0;

    for (spelled) |byte| {
        if (byte == '_') continue;
        if (length == buffer.len) return null;

        buffer[length] = byte;
        length += 1;
    }

    if (length == 0) return null;
    if (buffer[length - 1] == 'n') length -= 1;

    const value = number_value(buffer[0..length]) orelse return null;
    return number_render(value, out);
}

fn number_value(cleaned: []const u8) ?f64 {
    assert(cleaned.len <= cleaned_bytes_max);

    if (cleaned.len == 0) return null;

    if (cleaned.len > 1) {
        if (cleaned[0] == '0') {
            switch (cleaned[1]) {
                'B', 'b' => return radix_value(cleaned[2..], 2),
                'O', 'o' => return radix_value(cleaned[2..], 8),
                'X', 'x' => return radix_value(cleaned[2..], 16),
                '0'...'9' => if (radix_value(cleaned[1..], 8)) |value| return value,
                else => {},
            }
        }
    }

    const value = std.fmt.parseFloat(f64, cleaned) catch |err| switch (err) {
        error.InvalidCharacter => return null,
    };

    assert(value >= 0);

    return value;
}

fn radix_value(digits: []const u8, radix: u8) ?f64 {
    assert(radix >= 2);
    assert(radix <= 16);

    if (digits.len == 0) return null;

    const exact = std.fmt.parseInt(u128, digits, radix) catch |err| switch (err) {
        error.InvalidCharacter, error.Overflow => return null,
    };

    const value: f64 = @floatFromInt(exact);

    assert(value >= 0);

    return value;
}

fn number_render(value: f64, out: *[number_bytes_max]u8) ?u32 {
    assert(value >= 0);
    assert(out.len == number_bytes_max);

    var writer: std.Io.Writer = .fixed(out);

    if (value == 0) {
        out[0] = '0';

        return 1;
    }

    if (std.math.isInf(value)) {
        const spelled = "Infinity";

        @memcpy(out[0..spelled.len], spelled);

        return spelled.len;
    }

    var digits: [number_bytes_max]u8 = undefined;
    const decimal = decimal_of(value, &digits) orelse return null;

    decimal_print(&writer, &decimal) catch |err| switch (err) {
        error.WriteFailed => return null,
    };

    const length: u32 = @intCast(writer.end);

    assert(length > 0);

    return length;
}

fn decimal_of(value: f64, out: *[number_bytes_max]u8) ?Decimal {
    assert(value > 0);
    assert(!std.math.isInf(value));

    var buffer: [number_bytes_max]u8 = undefined;

    const spelled = std.mem.print(&buffer, "{e}", .{value}) catch |err| switch (err) {
        error.NoSpaceLeft => return null,
    };

    const split = std.mem.findScalar(u8, spelled, 'e') orelse return null;

    const exponent = std.fmt.parseInt(i32, spelled[split + 1 ..], 10) catch |err| switch (err) {
        error.InvalidCharacter, error.Overflow => return null,
    };

    var count: u32 = 0;

    for (spelled[0..split]) |byte| {
        if (byte == '.') continue;

        out[count] = byte;
        count += 1;
    }

    while (count > 1) : (count -= 1) {
        if (out[count - 1] != '0') break;
    }

    return .{ .digits = out[0..count], .exponent = exponent };
}

fn decimal_print(writer: *std.Io.Writer, decimal: *const Decimal) std.Io.Writer.Error!void {
    assert(decimal.digits.len > 0);
    assert(decimal.digits[0] != '0');

    const digits = decimal.digits;
    const count: i32 = @intCast(digits.len);
    const point = decimal.exponent + 1;
    const is_scientific = point > fixed_digits_max or point < -fixed_zeros_max;

    if (is_scientific) {
        try writer.writeByte(digits[0]);

        if (count > 1) try writer.print(".{s}", .{digits[1..]});

        const sign: u8 = if (point > 0) '+' else '-';

        return writer.print("e{c}{d}", .{ sign, @abs(point - 1) });
    }

    if (point <= 0) {
        try writer.writeAll("0.");
        try writer.splatByteAll('0', @intCast(-point));

        return writer.writeAll(digits);
    }

    if (count <= point) {
        try writer.writeAll(digits);

        return writer.splatByteAll('0', @intCast(point - count));
    }

    const whole: u32 = @intCast(point);

    return writer.print("{s}.{s}", .{ digits[0..whole], digits[whole..] });
}

test "property keys compare by the value their spelling names" {
    const equal = [_]Pair{
        .{ .left = "walk", .right = "walk" },
        .{ .left = "w\\u0061lk", .right = "walk" },
        .{ .left = "w\\x61lk", .right = "w\\u{61}lk" },
        .{ .left = "0x1", .right = "1" },
        .{ .left = "1.0", .right = "\"1\"" },
        .{ .left = ".5", .right = "0.5" },
        .{ .left = "1e3", .right = "1_000" },
        .{ .left = "0b11", .right = "3n" },
        .{ .left = "017", .right = "15" },
        .{ .left = "089", .right = "89" },
        .{ .left = "1e21", .right = "'1e+21'" },
        .{ .left = "1e20", .right = "'100000000000000000000'" },
        .{ .left = "0.000001", .right = "'0.000001'" },
        .{ .left = "1.5e-7", .right = "'1.5e-7'" },
        .{ .left = "123.456", .right = "'123.456'" },
        .{ .left = "0xffffffffffffffff", .right = "'18446744073709552000'" },
        .{ .left = "1e999", .right = "Infinity" },
        .{ .left = "0.0", .right = "0" },
        .{ .left = "`1`", .right = "0x1" },
    };

    for (equal) |pair| {
        errdefer std.debug.print("{s} {s}\n", .{ pair.left, pair.right });

        try std.testing.expect(keys_equal(&pair));
        try std.testing.expectEqual(key_hash(pair.left), key_hash(pair.right));
    }

    const different = [_]Pair{
        .{ .left = "walk", .right = "walks" },
        .{ .left = "1", .right = "\"1.0\"" },
        .{ .left = "1", .right = "`1.0`" },
        .{ .left = "\"'x'\"", .right = "x" },
        .{ .left = "\"#x\"", .right = "#y" },
        .{ .left = "2", .right = "0x1" },
        .{ .left = "w\\u0062lk", .right = "walk" },
    };

    for (different) |pair| {
        const forward = keys_order(&pair);
        const backward = keys_order(&.{ .left = pair.right, .right = pair.left });

        try std.testing.expect(forward != .eq);
        try std.testing.expectEqual(forward.invert(), backward);
        try std.testing.expect(key_hash(pair.left) != key_hash(pair.right));
    }
}

const std = @import("std");
const assert = std.debug.assert;
const big = std.math.big;
const Positions = @import("ast.zig").Positions;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const View = @import("ast.zig").View;
const literal = @import("literal.zig");

pub const KeyByte = union(enum) {
    byte: u8,
    end,
    malformed,
};

pub const KeyClass = enum {
    bytes,
    none,
    number,
    other,
    text,
};

pub const KeyInteger = struct {
    digits: []const u8,
    negative: bool,
    radix: u8,
};

pub const KeyIntegerPair = struct {
    first: *const KeyInteger,
    second: *const KeyInteger,
};

pub const KeyNumber = struct {
    imaginary: f64,
    real: KeyReal,
};

pub const KeyReal = union(enum) {
    float: f64,
    integer: KeyInteger,
};

pub const KeyRealPair = struct {
    first: *const KeyReal,
    second: *const KeyReal,
};

pub const KeyText = struct {
    content: []const u8,
    count: u32,
    decoded: [key_segment_max]u8,
    held: View,
    index: u32,
    offset: u32,
    positions: Positions,
    shape: literal.Shape,
    source: []const u8,
    version: PythonVersion,

    pub fn init(held: View, source: []const u8, version: PythonVersion) KeyText {
        assert(held.kind() == .constant);
        assert(source.len <= std.math.maxInt(u32));

        return .{
            .content = "",
            .count = 0,
            .decoded = undefined,
            .held = held,
            .index = 0,
            .offset = 0,
            .positions = held.positions(),
            .shape = undefined,
            .source = source,
            .version = version,
        };
    }

    pub fn next(text: *KeyText) KeyByte {
        assert(text.index <= text.count);

        for (0..text.source.len + 1) |_| {
            if (text.index < text.count) {
                const byte = text.decoded[text.index];

                text.index += 1;

                return .{ .byte = byte };
            }

            const refilled = text.refill() catch |err| switch (err) {
                error.Malformed => return .malformed,
            };

            if (!refilled) return .end;
        }

        unreachable;
    }

    fn advance(text: *KeyText) error{Malformed}!bool {
        assert(text.offset == text.content.len);

        for (0..text.source.len + 1) |_| {
            const position = text.positions.next() orelse return false;

            switch (text.held.token_kind(position)) {
                .string_bytes, .string_format, .string_plain => {},
                else => continue,
            }

            const token = text.held.token_at(position).text(text.source);
            const shape = literal.shape_of(token, 0) orelse return error.Malformed;

            text.content = shape.content.text(token);
            text.offset = 0;
            text.shape = shape;

            if (text.content.len > 0) return true;
        }

        unreachable;
    }

    fn refill(text: *KeyText) error{Malformed}!bool {
        assert(text.index == text.count);

        if (text.offset == text.content.len) {
            if (!try text.advance()) return false;
        }

        const end = segment_end(text.content, text.offset, text.shape.prefix.raw);
        const segment = text.content[text.offset..end];
        var storage: [key_segment_max + segment_frame_max]u8 = undefined;
        var decoded = literal.Buffer.init_storage(&text.decoded);
        const token = segment_token(&storage, text.shape, segment);
        if (literal.decode_for(token, &decoded, text.version) != .complete) return error.Malformed;

        text.count = decoded.count();
        text.index = 0;
        text.offset = end;

        return true;
    }
};

pub const Keys = struct {
    source: []const u8,
    version: PythonVersion,

    pub fn complex_overflows(keys: *const Keys, held: View) bool {
        assert(held.kind() == .bin_op);

        const operand = keys.complex_real(held) orelse return false;

        return switch (operand) {
            .float => false,
            .integer => |*integer| !integer_exceeds(integer) and integer_float(integer) == null,
        };
    }

    pub fn equal(keys: *const Keys, first: View, second: View) bool {
        assert(first.index() != second.index());

        const class = class_of(first);
        if (class != class_of(second)) return false;

        switch (class) {
            .none => return true,
            .other => return false,
            .bytes, .text => return keys.strings_equal(&.{ .first = first, .second = second }),
            .number => {},
        }

        const left = keys.number_of(first) orelse return false;
        const right = keys.number_of(second) orelse return false;

        return left.imaginary == right.imaginary and real_equal(.{
            .first = &left.real,
            .second = &right.real,
        });
    }

    pub fn hash_of(keys: *const Keys, key: View) ?u32 {
        assert(key.token_end() <= key.tokens.len);

        const class = class_of(key);

        const digest = switch (class) {
            .other => return null,
            .none => 0,
            .bytes, .text => decoded: {
                var text: KeyText = .init(key, keys.source, keys.version);

                break :decoded text_hash(&text);
            },
            .number => number: {
                const held = keys.number_of(key) orelse return null;

                break :number number_hash(&held);
            },
        };

        return std.hash.int(digest ^ @backingInt(class));
    }

    fn complex_real(keys: *const Keys, held: View) ?KeyReal {
        assert(held.kind() == .bin_op);

        const left = held.child_first() orelse return null;

        const operand = switch (left.kind()) {
            .constant => keys.number_constant(left),
            .unary_op => keys.number_signed(left),
            else => null,
        };

        const number = operand orelse return null;

        return number.real;
    }

    fn number_complex(keys: *const Keys, held: View) ?KeyNumber {
        assert(held.kind() == .bin_op);

        const right = held.child_at(1) orelse return null;
        const imaginary = keys.number_constant(right) orelse return null;
        const operand = keys.complex_real(held) orelse return null;

        const real: f64 = switch (operand) {
            .float => |value| value,
            .integer => |*integer| integer_float(integer) orelse return null,
        };

        const negative = held.token_first(.minus) != null;
        const part = if (negative) -imaginary.imaginary else imaginary.imaginary;

        return .{ .imaginary = part, .real = .{ .float = real } };
    }

    pub fn number_constant(keys: *const Keys, held: View) ?KeyNumber {
        if (held.kind() != .constant) return null;

        const position = held.token_start();
        if (position >= held.token_end()) return null;

        const text = held.token_at(position).text(keys.source);

        const real: KeyReal = switch (held.token_kind(position)) {
            .false_keyword => .{ .integer = .{ .digits = "0", .negative = false, .radix = 10 } },
            .true_keyword => .{ .integer = .{ .digits = "1", .negative = false, .radix = 10 } },
            .number_binary,
            .number_hexadecimal,
            .number_integer,
            .number_octal,
            => .{ .integer = integer_of(text) orelse return null },
            .number_float => .{ .float = float_of(text) orelse return null },
            .number_complex => {
                assert(text.len > 1);

                const part = float_of(text[0 .. text.len - 1]) orelse return null;

                return .{ .imaginary = part, .real = .{ .float = 0 } };
            },
            else => return null,
        };

        return .{ .imaginary = 0, .real = real };
    }

    fn number_of(keys: *const Keys, held: View) ?KeyNumber {
        assert(held.token_end() <= held.tokens.len);

        return switch (held.kind()) {
            .bin_op => keys.number_complex(held),
            .constant => keys.number_constant(held),
            .unary_op => keys.number_signed(held),
            else => null,
        };
    }

    fn number_signed(keys: *const Keys, held: View) ?KeyNumber {
        assert(held.kind() == .unary_op);

        const operand = held.child_first() orelse return null;
        const number = keys.number_constant(operand) orelse return null;

        if (held.token_first(.plus) != null) return number;
        if (held.token_first(.minus) == null) return null;

        var real = number.real;

        switch (real) {
            .float => |*value| value.* = -value.*,
            .integer => |*value| value.negative = !value.negative,
        }

        return .{ .imaginary = -number.imaginary, .real = real };
    }

    fn strings_equal(keys: *const Keys, pair: *const struct { first: View, second: View }) bool {
        assert(pair.first.kind() == .constant);
        assert(pair.second.kind() == .constant);

        const spelled = std.mem.eql(
            u8,
            pair.first.text(keys.source),
            pair.second.text(keys.source),
        );

        var text_first: KeyText = .init(pair.first, keys.source, keys.version);
        var text_second: KeyText = .init(pair.second, keys.source, keys.version);

        for (0..keys.source.len + 1) |_| {
            const byte_first = text_first.next();
            const byte_second = text_second.next();

            if (byte_first == .malformed) return spelled;
            if (byte_second == .malformed) return spelled;
            if (byte_first == .end) return byte_second == .end;
            if (byte_second == .end) return false;
            if (byte_first.byte != byte_second.byte) return false;
        }

        unreachable;
    }
};

const KeyGroups = struct {
    digits: []const u8,
    end: usize,
    radix: u8,
    width: u8,

    fn init(integer: *const KeyInteger) KeyGroups {
        assert(integer.digits.len > 0);

        const width: u8 = switch (integer.radix) {
            2 => 12,
            8 => 4,
            10 => 1,
            16 => 3,
            else => unreachable,
        };

        return .{
            .digits = integer.digits,
            .end = integer.digits.len,
            .radix = integer.radix,
            .width = width,
        };
    }

    fn next(groups: *KeyGroups) ?u16 {
        assert(groups.end <= groups.digits.len);

        var value: u16 = 0;
        var scale: u16 = 1;
        var taken: u8 = 0;

        for (0..groups.end) |_| {
            if (taken == groups.width) break;

            groups.end -= 1;

            const byte = groups.digits[groups.end];
            if (byte == '_') continue;

            const digit = std.fmt.charToDigit(byte, groups.radix) catch unreachable;

            value += digit * scale;
            scale *= groups.radix;
            taken += 1;
        }

        if (taken == 0) return null;

        assert(value < 1 << 12);

        return value;
    }
};

const integer_digits_max: u32 = 4300;
const integer_limbs_max: u32 = @intCast(big.int.calcSetStringLimbCount(10, integer_digits_max) + 1);
const key_segment_max: u32 = 1 << 7;
const segment_frame_max: u32 = 8;

comptime {
    assert(std.math.isPowerOfTwo(key_segment_max));
    assert(integer_limbs_max <= 1 << 9);
}

fn class_of(held: View) KeyClass {
    assert(held.token_end() <= held.tokens.len);

    switch (held.kind()) {
        .bin_op, .unary_op => return .number,
        .constant => {},
        else => return .other,
    }

    const position = held.token_start();
    if (position >= held.token_end()) return .other;

    return switch (held.token_kind(position)) {
        .none_keyword => .none,
        .false_keyword,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        .true_keyword,
        => .number,
        .string_bytes => .bytes,
        .string_format, .string_plain => .text,
        else => .other,
    };
}

pub fn float_of(text: []const u8) ?f64 {
    assert(text.len > 0);

    const value = std.fmt.parseFloat(f64, text) catch |err| switch (err) {
        error.InvalidCharacter => return null,
    };

    assert(!std.math.isNan(value));

    return value;
}

pub fn integer_equal(pair: KeyIntegerPair) bool {
    assert(pair.first.digits.len > 0);
    assert(pair.second.digits.len > 0);

    const first = pair.first;
    const second = pair.second;
    const zero_first = integer_zero(first);
    const zero_second = integer_zero(second);

    if (zero_first) return zero_second;
    if (zero_second) return false;
    if (first.negative != second.negative) return false;

    const binary_first = std.math.isPowerOfTwo(first.radix);
    const binary_second = std.math.isPowerOfTwo(second.radix);

    if (binary_first == binary_second) return integer_groups_equal(pair);

    var storage_first: [integer_limbs_max]big.Limb = undefined;
    var storage_second: [integer_limbs_max]big.Limb = undefined;
    const value_first = integer_limbs(first, &storage_first) orelse return false;
    const value_second = integer_limbs(second, &storage_second) orelse return false;

    return value_first.eql(value_second);
}

pub fn integer_exceeds(integer: *const KeyInteger) bool {
    assert(integer.digits.len > 0);

    if (integer.radix != 10) return false;
    if (integer.digits[0] == '0') return false;
    if (integer.digits.len <= integer_digits_max) return false;

    const separators = std.mem.countScalar(u8, integer.digits, '_');

    assert(separators < integer.digits.len);

    return integer.digits.len - separators > integer_digits_max;
}

pub fn integer_float(integer: *const KeyInteger) ?f64 {
    assert(integer.digits.len > 0);

    var storage: [integer_limbs_max]big.Limb = undefined;
    const value = integer_limbs(integer, &storage) orelse return null;
    const rounded = value.toFloat(f64, .nearest_even)[0];
    if (std.math.isInf(rounded)) return null;

    assert(!std.math.isNan(rounded));

    return rounded;
}

pub fn integer_of(text: []const u8) ?KeyInteger {
    assert(text.len > 0);

    const radix = radix_of(text);
    const digits = if (radix == 10) text else text[2..];
    var count: u32 = 0;

    for (digits) |byte| {
        if (byte == '_') continue;

        _ = std.fmt.charToDigit(byte, radix) catch |err| switch (err) {
            error.InvalidCharacter => return null,
        };

        count += 1;
    }

    if (count == 0) return null;

    return .{ .digits = digits, .negative = false, .radix = radix };
}

pub fn integer_zero(integer: *const KeyInteger) bool {
    assert(integer.digits.len > 0);

    for (integer.digits) |byte| {
        if (byte == '_') continue;
        if (byte != '0') return false;
    }

    return true;
}

pub fn real_equal(pair: KeyRealPair) bool {
    assert(pair.first.* == .float or pair.first.integer.digits.len > 0);
    assert(pair.second.* == .float or pair.second.integer.digits.len > 0);

    return switch (pair.first.*) {
        .float => |value| switch (pair.second.*) {
            .float => |other| value == other,
            .integer => |*other| integer_float_equal(other, value),
        },
        .integer => |*value| switch (pair.second.*) {
            .float => |other| integer_float_equal(value, other),
            .integer => |*other| integer_equal(.{ .first = value, .second = other }),
        },
    };
}

pub fn number_hash(number: *const KeyNumber) u32 {
    assert(!std.math.isNan(number.imaginary));

    const real: ?f64 = switch (number.real) {
        .float => |value| value,
        .integer => |*integer| integer_float(integer),
    };

    const parts = [_]f64{ number.imaginary + 0.0, (real orelse std.math.inf(f64)) + 0.0 };
    var digest: u64 = 0;

    for (parts) |part| {
        assert(!std.math.isNan(part));

        digest = std.hash.int(digest ^ @as(u64, @bitCast(part)));
    }

    return @truncate(digest ^ digest >> 32);
}

pub fn text_hash(text: *KeyText) u32 {
    assert(text.index == 0);

    var hasher: std.hash.Fnv1a_32 = .init();

    for (0..text.source.len + 1) |_| {
        switch (text.next()) {
            .byte => |byte| hasher.update(&.{byte}),
            .end, .malformed => return hasher.final(),
        }
    }

    unreachable;
}

fn integer_float_equal(integer: *const KeyInteger, value: f64) bool {
    assert(integer.digits.len > 0);

    if (!std.math.isFinite(value)) return false;

    var storage: [integer_limbs_max]big.Limb = undefined;
    const limbs = integer_limbs(integer, &storage) orelse return false;
    const rounded, const exactness = limbs.toFloat(f64, .nearest_even);

    return exactness == .exact and rounded == value;
}

fn integer_groups_equal(pair: KeyIntegerPair) bool {
    assert(std.math.isPowerOfTwo(pair.first.radix) == std.math.isPowerOfTwo(pair.second.radix));

    var groups_first: KeyGroups = .init(pair.first);
    var groups_second: KeyGroups = .init(pair.second);

    for (0..pair.first.digits.len + pair.second.digits.len + 1) |_| {
        const group_first = groups_first.next();
        const group_second = groups_second.next();
        const done = group_first == null and group_second == null;

        if (done) return true;
        if ((group_first orelse 0) != (group_second orelse 0)) return false;
    }

    unreachable;
}

fn integer_limbs(integer: *const KeyInteger, storage: *[integer_limbs_max]big.Limb) ?big.int.Const {
    assert(integer.digits.len > 0);

    var significant: u32 = 0;

    for (integer.digits) |byte| {
        if (byte == '_') continue;

        const leading = significant == 0 and byte == '0';
        if (leading) continue;

        significant += 1;
    }

    const needed = big.int.calcSetStringLimbCount(integer.radix, significant);
    if (needed > integer_limbs_max) return null;

    var value: big.int.Mutable = .init(storage, 0);

    value.setString(integer.radix, integer.digits) catch unreachable;
    value.positive = !integer.negative;

    return value.toConst();
}

fn radix_of(text: []const u8) u8 {
    assert(text.len > 0);

    if (text.len < 2) return 10;
    if (text[0] != '0') return 10;

    return switch (std.ascii.toLower(text[1])) {
        'b' => 2,
        'o' => 8,
        'x' => 16,
        else => 10,
    };
}

fn segment_end(content: []const u8, offset: u32, raw: bool) u32 {
    assert(offset < content.len);
    assert(content.len <= std.math.maxInt(u32));

    const limit: u32 = @intCast(@min(content.len, offset + key_segment_max));
    var end = limit;

    if (!raw) {
        const escaped = content[offset] == '\\';
        const from: u32 = if (escaped) offset + 2 else offset + 1;

        if (from < limit) {
            const found = std.mem.findScalarPos(u8, content[0..limit], from, '\\');

            end = @intCast(found orelse limit);
        }
    }

    if (end < content.len) {
        if (content[end] == '\n') {
            if (content[end - 1] == '\r') end -= 1;
        }
    }

    assert(end > offset);
    assert(end <= limit);

    return end;
}

fn segment_token(
    storage: *[key_segment_max + segment_frame_max]u8,
    shape: literal.Shape,
    segment: []const u8,
) []const u8 {
    assert(shape.quote.byte == '"' or shape.quote.byte == '\'');
    assert(segment.len > 0);
    assert(segment.len <= key_segment_max);

    const width: usize = if (shape.quote.triple) 3 else 1;
    var count: usize = 0;

    if (shape.prefix.raw) {
        storage[count] = 'r';
        count += 1;
    }

    if (shape.prefix.bytes) {
        storage[count] = 'b';
        count += 1;
    }

    @memset(storage[count..][0..width], shape.quote.byte);
    count += width;
    @memcpy(storage[count..][0..segment.len], segment);
    count += segment.len;
    @memset(storage[count..][0..width], shape.quote.byte);
    count += width;

    assert(count <= storage.len);

    return storage[0..count];
}

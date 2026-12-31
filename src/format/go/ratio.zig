const std = @import("std");
const assert = std.debug.assert;

pub const Sizes = struct {
    count: u32,
    previous: u32,
    sum: f64,

    pub const empty: Sizes = .{ .count = 0, .previous = 0, .sum = 0.0 };

    pub fn add(sizes: *Sizes, size: u32) void {
        assert(size < std.math.maxInt(u32));

        sizes.previous = size;

        if (size == 0) return;

        sizes.count += 1;
        sizes.sum += go_log(@floatFromInt(size));

        assert(sizes.sum >= 0.0);
    }

    pub fn is_apart(sizes: *const Sizes, size: u32) bool {
        assert(sizes.sum >= 0.0);

        if (size == 0) return true;
        if (sizes.previous == 0) return true;
        if (sizes.count == 0) return false;

        const is_small = sizes.previous <= size_small and size <= size_small;
        if (is_small) return false;

        const mean = go_exp(sizes.sum / @as(f64, @floatFromInt(sizes.count)));
        const ratio = @as(f64, @floatFromInt(size)) / mean;

        assert(mean > 0.0);

        return ratio_max * ratio <= 1.0 or ratio_max <= ratio;
    }

    pub fn reset(sizes: *Sizes) void {
        sizes.count = 0;
        sizes.sum = 0.0;

        assert(sizes.previous < std.math.maxInt(u32));
    }
};

const ratio_max: f64 = 2.5;
const size_small: u32 = 40;

fn go_exp(x: f64) f64 {
    const ln2_upper: f64 = 0.693_147_180_559_662_956_511_601_805_686_950_683_593_75;
    const ln2_lower: f64 = 0.282_352_905_630_315_771_225_884_481_750_134_360_255_254_120_68e-12;
    const overflow: f64 = 7.097_827_128_933_84e2;

    const taylor = [7]f64{
        1.984_126_984_126_984_127_0e-4,
        1.388_888_888_888_888_888_9e-3,
        8.333_333_333_333_333_333_3e-3,
        4.166_666_666_666_666_666_7e-2,
        1.666_666_666_666_666_666_7e-1,
        0.5,
        1.0,
    };

    if (std.math.isNan(x)) return x;
    if (x == std.math.inf(f64)) return x;
    if (x == -std.math.inf(f64)) return 0.0;
    if (x > overflow) return std.math.inf(f64);

    const exponent = exponent_of(x * std.math.log2e);
    const scale: f64 = @floatFromInt(exponent);
    var reduced = @mulAdd(f64, -scale, ln2_upper, x);

    assert(exponent <= 1024);

    reduced = @mulAdd(f64, -scale, ln2_lower, reduced);
    reduced *= 0.0625;

    var series: f64 = 2.480_158_730_158_730_158_7e-5;

    for (taylor) |coefficient| {
        series = @mulAdd(f64, series, reduced, coefficient);
    }

    reduced *= series;

    for (0..3) |_| {
        const doubled = reduced + 2.0;

        reduced *= doubled;
    }

    const doubled_final = reduced + 2.0;

    reduced = @mulAdd(f64, reduced, doubled_final, 1.0);

    const biased = exponent + 0x3ff;
    if (biased <= 0) return 0.0;
    if (biased >= 0x7ff) return std.math.inf(f64);

    const bits: u64 = @as(u64, @intCast(biased)) << 52;
    const result = reduced * @as(f64, @bitCast(bits));

    assert(result >= 0.0);

    return result;
}

fn exponent_of(value: f64) i32 {
    assert(!std.math.isNan(value));

    const rounded = round_ties_even(value);

    assert(@trunc(rounded) == rounded);

    if (rounded <= -2147483648.0) return std.math.minInt(i32);
    if (rounded >= 2147483647.0) return std.math.maxInt(i32);
    return @trunc(rounded);
}

fn round_ties_even(value: f64) f64 {
    assert(!std.math.isNan(value));

    const truncated = @trunc(value);
    const fraction = value - truncated;
    const tie = @abs(fraction) == 0.5;
    const even = @mod(truncated, 2.0) == 0.0;
    const kept = tie and even;
    const result = if (kept) truncated else @round(value);

    if (std.math.isFinite(value)) assert(@abs(result - value) <= 0.5);

    return result;
}

fn go_log(x: f64) f64 {
    const half_sqrt2: f64 = std.math.sqrt1_2;
    const ln2_high: f64 = 6.931_471_803_691_238_164_90e-1;
    const ln2_low: f64 = 1.908_214_929_270_587_700_02e-10;
    const series_1: f64 = 6.666_666_666_666_735_130e-1;
    const series_2: f64 = 3.999_999_999_940_941_908e-1;
    const series_3: f64 = 2.857_142_874_366_239_149e-1;
    const series_4: f64 = 2.222_219_843_214_978_396e-1;
    const series_5: f64 = 1.818_357_216_161_805_012e-1;
    const series_6: f64 = 1.531_383_769_920_937_332e-1;
    const series_7: f64 = 1.479_819_860_511_658_591e-1;

    if (x == 0.0) return -std.math.inf(f64);
    if (x < 0.0) return std.math.nan(f64);
    if (std.math.isNan(x)) return std.math.nan(f64);
    if (x == std.math.inf(f64)) return x;

    const bits: u64 = @bitCast(x);
    var fraction: f64 = @bitCast((bits & 0x000f_ffff_ffff_ffff) | 0x3fe0_0000_0000_0000);
    const field: i32 = @intCast((bits >> 52) & 0x7ff);
    var power: f64 = @floatFromInt(field - 0x3fe);
    const halved: f64 = if (fraction <= half_sqrt2) 1.0 else 0.0;

    assert(fraction >= 0.5);
    assert(fraction < 1.0);

    power -= halved;
    fraction *= halved + 1.0;

    const shifted = fraction - 1.0;
    const ratio = shifted / (2.0 + shifted);
    const ratio_square = ratio * ratio;
    const ratio_fourth = ratio_square * ratio_square;

    const odd_terms = (((series_7 * ratio_fourth + series_5) * ratio_fourth + series_3) *
        ratio_fourth) + series_1;

    const even_terms = ((series_6 * ratio_fourth + series_4) * ratio_fourth) + series_2;
    const odd_sum = ratio_square * odd_terms;
    const even_sum = ratio_fourth * even_terms;
    const sum = odd_sum + even_sum;
    const half_square = 0.5 * shifted * shifted;
    const tail = ratio * (half_square + sum) + ln2_low * power;
    const logarithm = power * ln2_high - ((half_square - tail) - shifted);

    assert(!std.math.isNan(logarithm));

    return logarithm;
}

test "go_exp gives the exponential of Go bit for bit" {
    for (expected_exponentials) |case| {
        const input: f64 = @bitCast(case.input);
        const output: u64 = @bitCast(go_exp(input));

        try std.testing.expectEqual(case.output, output);
    }

    try std.testing.expect(std.math.isNan(go_exp(std.math.nan(f64))));
}

test "go_log gives the logarithm of Go bit for bit" {
    for (expected_logarithms) |case| {
        const input: f64 = @bitCast(case.input);
        const output: u64 = @bitCast(go_log(input));

        try std.testing.expectEqual(case.output, output);
    }

    try std.testing.expect(std.math.isNan(go_log(std.math.nan(f64))));
}

test "the float constants are the constants of Go" {
    const log2e: f64 = std.math.log2e;
    const sqrt1_2: f64 = std.math.sqrt1_2;

    try std.testing.expectEqual(@as(u64, 0x3ff71547652b82fe), @as(u64, @bitCast(log2e)));
    try std.testing.expectEqual(@as(u64, 0x3fe6a09e667f3bcd), @as(u64, @bitCast(sqrt1_2)));
}

test "a tie rounds to the even neighbour" {
    try std.testing.expectEqual(@as(f64, 2.0), round_ties_even(2.5));
    try std.testing.expectEqual(@as(f64, 4.0), round_ties_even(3.5));
    try std.testing.expectEqual(@as(f64, -2.0), round_ties_even(-2.5));
    try std.testing.expectEqual(@as(f64, -4.0), round_ties_even(-3.5));
    try std.testing.expectEqual(@as(f64, 0.0), round_ties_even(0.5));
    try std.testing.expectEqual(@as(f64, 3.0), round_ties_even(2.6));
    try std.testing.expectEqual(@as(f64, -3.0), round_ties_even(-2.6));
    try std.testing.expectEqual(@as(i32, std.math.minInt(i32)), exponent_of(-1.0e300));
}

const Bits = struct {
    input: u64,
    output: u64,
};

const expected_exponentials = [_]Bits{
    .{ .input = 0x0000000000000000, .output = 0x3ff0000000000000 },
    .{ .input = 0x3ff0000000000000, .output = 0x4005bf0a8b145769 },
    .{ .input = 0xbff0000000000000, .output = 0x3fd78b56362cef38 },
    .{ .input = 0x3fe0000000000000, .output = 0x3ffa61298e1e069c },
    .{ .input = 0x4004000000000000, .output = 0x40285d6fd931e0bb },
    .{ .input = 0x400c000000000000, .output = 0x40408ec721396bdb },
    .{ .input = 0x40083a66f6af1e66, .output = 0x4034aaa35b973293 },
    .{ .input = 0x400d82d33b32720d, .output = 0x4044000000000000 },
    .{ .input = 0x40111b4e5cf4573f, .output = 0x4052000000000000 },
    .{ .input = 0x401ba18a998fffa0, .output = 0x408f3ffffffffffe },
    .{ .input = 0x4024000000000000, .output = 0x40d5829dcf950560 },
    .{ .input = 0x4059000000000000, .output = 0x48f3494a9b171bf5 },
    .{ .input = 0x4085e00000000000, .output = 0x7f0d945df4f8ec8e },
    .{ .input = 0x4086280000000000, .output = 0x7fdd422d2be5dc9b },
    .{ .input = 0x40862e3d70a3d70a, .output = 0x7ff0000000000000 },
    .{ .input = 0x4086300000000000, .output = 0x7ff0000000000000 },
    .{ .input = 0xc085e00000000000, .output = 0x00d14f2b0fb9307f },
    .{ .input = 0xc087480000000000, .output = 0x0000000000000000 },
    .{ .input = 0xc087500000000000, .output = 0x0000000000000000 },
    .{ .input = 0xfe37e43c8800759c, .output = 0x0000000000000000 },
    .{ .input = 0x01a56e1fc2f8f359, .output = 0x3ff0000000000000 },
    .{ .input = 0x3fd62e42fefa39ef, .output = 0x3ff6a09e667f3bcc },
    .{ .input = 0x3ff0a2b23f3bab73, .output = 0x4006a09e667f3bcc },
    .{ .input = 0x400193ea7aad030b, .output = 0x4022000000000001 },
    .{ .input = 0x40026bb1bbb55516, .output = 0x4024000000000001 },
    .{ .input = 0x40062e42fefa39ef, .output = 0x402fffffffffffff },
    .{ .input = 0x400bb9d3beb8c86b, .output = 0x4040000000000000 },
    .{ .input = 0x3ffbb9d3beb8c86b, .output = 0x4016a09e667f3bcc },
    .{ .input = 0x3fe62e42fefa39ef, .output = 0x4000000000000000 },
    .{ .input = 0x3ff62e42fefa39ef, .output = 0x4010000000000000 },
    .{ .input = 0x3ff8000000000000, .output = 0x4011ed3fe64fc542 },
    .{ .input = 0x4000a2b23f3bab73, .output = 0x401ffffffffffffe },
    .{ .input = 0x3c942d169d7dfa04, .output = 0x3ff0000000000000 },
    .{ .input = 0xbc942d169d7dfa04, .output = 0x3fefffffffffffff },
    .{ .input = 0x7ff0000000000000, .output = 0x7ff0000000000000 },
    .{ .input = 0xfff0000000000000, .output = 0x0000000000000000 },
};

const expected_logarithms = [_]Bits{
    .{ .input = 0x3ff0000000000000, .output = 0x0000000000000000 },
    .{ .input = 0x4000000000000000, .output = 0x3fe62e42fefa39ef },
    .{ .input = 0x4008000000000000, .output = 0x3ff193ea7aad030a },
    .{ .input = 0x4010000000000000, .output = 0x3ff62e42fefa39ef },
    .{ .input = 0x4014000000000000, .output = 0x3ff9c041f7ed8d33 },
    .{ .input = 0x401c000000000000, .output = 0x3fff2272ae325a57 },
    .{ .input = 0x4024000000000000, .output = 0x40026bb1bbb55516 },
    .{ .input = 0x402a000000000000, .output = 0x400485042b318c51 },
    .{ .input = 0x4035000000000000, .output = 0x40085b2e946faeb1 },
    .{ .input = 0x4044000000000000, .output = 0x400d82d33b32720d },
    .{ .input = 0x4044800000000000, .output = 0x400db565458eac4e },
    .{ .input = 0x4050000000000000, .output = 0x4010a2b23f3bab73 },
    .{ .input = 0x4059000000000000, .output = 0x40126bb1bbb55516 },
    .{ .input = 0x408f400000000000, .output = 0x401ba18a998fffa0 },
    .{ .input = 0x40c81c8000000000, .output = 0x4022d78e26ae18e8 },
    .{ .input = 0x41efffffffe00000, .output = 0x40362e42fef939ef },
    .{ .input = 0x3fe0000000000000, .output = 0xbfe62e42fefa39ef },
    .{ .input = 0x3fe8000000000000, .output = 0xbfd269621134db92 },
    .{ .input = 0x3fe6a09e667f3bcd, .output = 0xbfd62e42fefa39ee },
    .{ .input = 0x3ff6a09e667f3bcd, .output = 0x3fd62e42fefa39f0 },
    .{ .input = 0x000012688b70e62b, .output = 0xc08628ae3f3c2ff6 },
    .{ .input = 0x0000000000000001, .output = 0xc08628b76e3a7b61 },
    .{ .input = 0x7fe1ccf385ebc8a0, .output = 0x40862991d5d62a5e },
    .{ .input = 0x7fefffffffffffff, .output = 0x40862e42fefa39ef },
    .{ .input = 0x3fb999999999999a, .output = 0xc0026bb1bbb55515 },
    .{ .input = 0x3ff8000000000000, .output = 0x3fd9f323ecbf984c },
    .{ .input = 0x0000000000000000, .output = 0xfff0000000000000 },
    .{ .input = 0x8000000000000000, .output = 0xfff0000000000000 },
    .{ .input = 0xbff0000000000000, .output = 0x7ff8000000000000 },
    .{ .input = 0x7ff0000000000000, .output = 0x7ff0000000000000 },
    .{ .input = 0xfff0000000000000, .output = 0x7ff8000000000000 },
};

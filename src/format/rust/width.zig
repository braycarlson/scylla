const std = @import("std");
const assert = std.debug.assert;
const unicode = @import("../../text.zig").unicode;

const Follower = enum {
    alef,
    emoji,
    joined_emoji,
    joined_selector,
    line_break,
    modifier,
    none,
    selector_emoji,
    selector_text,
};

const Range = struct {
    first: u21,
    last: u21,

    fn ends_before(scalar: u21, range: Range) bool {
        return range.last < scalar;
    }
};

const Step = struct {
    columns: u32,
    follower: Follower,
};

const latin_max: u21 = 0xa0;
const malformed: unicode.Scalar = .{ .value = std.unicode.replacement_character, .width = 1 };
const scalar_max: u21 = 0x10ffff;
const zero_width_joiner: u21 = 0x200d;

const modifier_base_ranges = [_]Range{
    .{ .first = 0x261d, .last = 0x261d },
    .{ .first = 0x26f9, .last = 0x26f9 },
    .{ .first = 0x270a, .last = 0x270d },
    .{ .first = 0x1f385, .last = 0x1f385 },
    .{ .first = 0x1f3c2, .last = 0x1f3c4 },
    .{ .first = 0x1f3c7, .last = 0x1f3c7 },
    .{ .first = 0x1f3ca, .last = 0x1f3cc },
    .{ .first = 0x1f442, .last = 0x1f443 },
    .{ .first = 0x1f446, .last = 0x1f450 },
    .{ .first = 0x1f466, .last = 0x1f478 },
    .{ .first = 0x1f47c, .last = 0x1f47c },
    .{ .first = 0x1f481, .last = 0x1f483 },
    .{ .first = 0x1f485, .last = 0x1f487 },
    .{ .first = 0x1f48f, .last = 0x1f48f },
    .{ .first = 0x1f491, .last = 0x1f491 },
    .{ .first = 0x1f4aa, .last = 0x1f4aa },
    .{ .first = 0x1f574, .last = 0x1f575 },
    .{ .first = 0x1f57a, .last = 0x1f57a },
    .{ .first = 0x1f590, .last = 0x1f590 },
    .{ .first = 0x1f595, .last = 0x1f596 },
    .{ .first = 0x1f645, .last = 0x1f647 },
    .{ .first = 0x1f64b, .last = 0x1f64f },
    .{ .first = 0x1f6a3, .last = 0x1f6a3 },
    .{ .first = 0x1f6b4, .last = 0x1f6b6 },
    .{ .first = 0x1f6c0, .last = 0x1f6c0 },
    .{ .first = 0x1f6cc, .last = 0x1f6cc },
    .{ .first = 0x1f90c, .last = 0x1f90c },
    .{ .first = 0x1f90f, .last = 0x1f90f },
    .{ .first = 0x1f918, .last = 0x1f91f },
    .{ .first = 0x1f926, .last = 0x1f926 },
    .{ .first = 0x1f930, .last = 0x1f939 },
    .{ .first = 0x1f93c, .last = 0x1f93e },
    .{ .first = 0x1f977, .last = 0x1f977 },
    .{ .first = 0x1f9b5, .last = 0x1f9b6 },
    .{ .first = 0x1f9b8, .last = 0x1f9b9 },
    .{ .first = 0x1f9bb, .last = 0x1f9bb },
    .{ .first = 0x1f9cd, .last = 0x1f9cf },
    .{ .first = 0x1f9d1, .last = 0x1f9dd },
    .{ .first = 0x1fac3, .last = 0x1fac5 },
    .{ .first = 0x1faf0, .last = 0x1faf8 },
};

const narrow_ranges = [_]Range{
    .{ .first = 0x2630, .last = 0x2637 },
    .{ .first = 0x268a, .last = 0x268f },
    .{ .first = 0x31e4, .last = 0x31e5 },
    .{ .first = 0x4dc0, .last = 0x4dff },
    .{ .first = 0x16ff2, .last = 0x16ff6 },
    .{ .first = 0x187f8, .last = 0x187ff },
    .{ .first = 0x18cff, .last = 0x18cff },
    .{ .first = 0x18d09, .last = 0x18d1e },
    .{ .first = 0x18d80, .last = 0x18df2 },
    .{ .first = 0x1d300, .last = 0x1d356 },
    .{ .first = 0x1d360, .last = 0x1d376 },
    .{ .first = 0x1f6d8, .last = 0x1f6d8 },
    .{ .first = 0x1fa89, .last = 0x1fa8a },
    .{ .first = 0x1fa8e, .last = 0x1fa8f },
    .{ .first = 0x1fabe, .last = 0x1fabe },
    .{ .first = 0x1fac6, .last = 0x1fac6 },
    .{ .first = 0x1fac8, .last = 0x1fac8 },
    .{ .first = 0x1facd, .last = 0x1facd },
    .{ .first = 0x1fadc, .last = 0x1fadc },
    .{ .first = 0x1fadf, .last = 0x1fadf },
    .{ .first = 0x1fae9, .last = 0x1faea },
    .{ .first = 0x1faef, .last = 0x1faef },
};

const presentation_ranges = [_]Range{
    .{ .first = 0x0023, .last = 0x0023 },
    .{ .first = 0x002a, .last = 0x002a },
    .{ .first = 0x0030, .last = 0x0039 },
    .{ .first = 0x00a9, .last = 0x00a9 },
    .{ .first = 0x00ae, .last = 0x00ae },
    .{ .first = 0x203c, .last = 0x203c },
    .{ .first = 0x2049, .last = 0x2049 },
    .{ .first = 0x2122, .last = 0x2122 },
    .{ .first = 0x2139, .last = 0x2139 },
    .{ .first = 0x2194, .last = 0x2199 },
    .{ .first = 0x21a9, .last = 0x21aa },
    .{ .first = 0x231a, .last = 0x231b },
    .{ .first = 0x2328, .last = 0x2328 },
    .{ .first = 0x23cf, .last = 0x23cf },
    .{ .first = 0x23e9, .last = 0x23f3 },
    .{ .first = 0x23f8, .last = 0x23fa },
    .{ .first = 0x24c2, .last = 0x24c2 },
    .{ .first = 0x25aa, .last = 0x25ab },
    .{ .first = 0x25b6, .last = 0x25b6 },
    .{ .first = 0x25c0, .last = 0x25c0 },
    .{ .first = 0x25fb, .last = 0x25fe },
    .{ .first = 0x2600, .last = 0x2604 },
    .{ .first = 0x260e, .last = 0x260e },
    .{ .first = 0x2611, .last = 0x2611 },
    .{ .first = 0x2614, .last = 0x2615 },
    .{ .first = 0x2618, .last = 0x2618 },
    .{ .first = 0x261d, .last = 0x261d },
    .{ .first = 0x2620, .last = 0x2620 },
    .{ .first = 0x2622, .last = 0x2623 },
    .{ .first = 0x2626, .last = 0x2626 },
    .{ .first = 0x262a, .last = 0x262a },
    .{ .first = 0x262e, .last = 0x262f },
    .{ .first = 0x2638, .last = 0x263a },
    .{ .first = 0x2640, .last = 0x2640 },
    .{ .first = 0x2642, .last = 0x2642 },
    .{ .first = 0x2648, .last = 0x2653 },
    .{ .first = 0x265f, .last = 0x2660 },
    .{ .first = 0x2663, .last = 0x2663 },
    .{ .first = 0x2665, .last = 0x2666 },
    .{ .first = 0x2668, .last = 0x2668 },
    .{ .first = 0x267b, .last = 0x267b },
    .{ .first = 0x267e, .last = 0x267f },
    .{ .first = 0x2692, .last = 0x2697 },
    .{ .first = 0x2699, .last = 0x2699 },
    .{ .first = 0x269b, .last = 0x269c },
    .{ .first = 0x26a0, .last = 0x26a1 },
    .{ .first = 0x26a7, .last = 0x26a7 },
    .{ .first = 0x26aa, .last = 0x26ab },
    .{ .first = 0x26b0, .last = 0x26b1 },
    .{ .first = 0x26bd, .last = 0x26be },
    .{ .first = 0x26c4, .last = 0x26c5 },
    .{ .first = 0x26c8, .last = 0x26c8 },
    .{ .first = 0x26ce, .last = 0x26cf },
    .{ .first = 0x26d1, .last = 0x26d1 },
    .{ .first = 0x26d3, .last = 0x26d4 },
    .{ .first = 0x26e9, .last = 0x26ea },
    .{ .first = 0x26f0, .last = 0x26f5 },
    .{ .first = 0x26f7, .last = 0x26fa },
    .{ .first = 0x26fd, .last = 0x26fd },
    .{ .first = 0x2702, .last = 0x2702 },
    .{ .first = 0x2705, .last = 0x2705 },
    .{ .first = 0x2708, .last = 0x270d },
    .{ .first = 0x270f, .last = 0x270f },
    .{ .first = 0x2712, .last = 0x2712 },
    .{ .first = 0x2714, .last = 0x2714 },
    .{ .first = 0x2716, .last = 0x2716 },
    .{ .first = 0x271d, .last = 0x271d },
    .{ .first = 0x2721, .last = 0x2721 },
    .{ .first = 0x2728, .last = 0x2728 },
    .{ .first = 0x2733, .last = 0x2734 },
    .{ .first = 0x2744, .last = 0x2744 },
    .{ .first = 0x2747, .last = 0x2747 },
    .{ .first = 0x274c, .last = 0x274c },
    .{ .first = 0x274e, .last = 0x274e },
    .{ .first = 0x2753, .last = 0x2755 },
    .{ .first = 0x2757, .last = 0x2757 },
    .{ .first = 0x2763, .last = 0x2764 },
    .{ .first = 0x2795, .last = 0x2797 },
    .{ .first = 0x27a1, .last = 0x27a1 },
    .{ .first = 0x27b0, .last = 0x27b0 },
    .{ .first = 0x27bf, .last = 0x27bf },
    .{ .first = 0x2934, .last = 0x2935 },
    .{ .first = 0x2b05, .last = 0x2b07 },
    .{ .first = 0x2b1b, .last = 0x2b1c },
    .{ .first = 0x2b50, .last = 0x2b50 },
    .{ .first = 0x2b55, .last = 0x2b55 },
    .{ .first = 0x3030, .last = 0x3030 },
    .{ .first = 0x303d, .last = 0x303d },
    .{ .first = 0x3297, .last = 0x3297 },
    .{ .first = 0x3299, .last = 0x3299 },
    .{ .first = 0x1f004, .last = 0x1f004 },
    .{ .first = 0x1f170, .last = 0x1f171 },
    .{ .first = 0x1f17e, .last = 0x1f17f },
    .{ .first = 0x1f202, .last = 0x1f202 },
    .{ .first = 0x1f21a, .last = 0x1f21a },
    .{ .first = 0x1f22f, .last = 0x1f22f },
    .{ .first = 0x1f237, .last = 0x1f237 },
    .{ .first = 0x1f30d, .last = 0x1f30f },
    .{ .first = 0x1f315, .last = 0x1f315 },
    .{ .first = 0x1f31c, .last = 0x1f31c },
    .{ .first = 0x1f321, .last = 0x1f321 },
    .{ .first = 0x1f324, .last = 0x1f32c },
    .{ .first = 0x1f336, .last = 0x1f336 },
    .{ .first = 0x1f378, .last = 0x1f378 },
    .{ .first = 0x1f37d, .last = 0x1f37d },
    .{ .first = 0x1f393, .last = 0x1f393 },
    .{ .first = 0x1f396, .last = 0x1f397 },
    .{ .first = 0x1f399, .last = 0x1f39b },
    .{ .first = 0x1f39e, .last = 0x1f39f },
    .{ .first = 0x1f3a7, .last = 0x1f3a7 },
    .{ .first = 0x1f3ac, .last = 0x1f3ae },
    .{ .first = 0x1f3c2, .last = 0x1f3c2 },
    .{ .first = 0x1f3c4, .last = 0x1f3c4 },
    .{ .first = 0x1f3c6, .last = 0x1f3c6 },
    .{ .first = 0x1f3ca, .last = 0x1f3ce },
    .{ .first = 0x1f3d4, .last = 0x1f3e0 },
    .{ .first = 0x1f3ed, .last = 0x1f3ed },
    .{ .first = 0x1f3f3, .last = 0x1f3f3 },
    .{ .first = 0x1f3f5, .last = 0x1f3f5 },
    .{ .first = 0x1f3f7, .last = 0x1f3f7 },
    .{ .first = 0x1f408, .last = 0x1f408 },
    .{ .first = 0x1f415, .last = 0x1f415 },
    .{ .first = 0x1f41f, .last = 0x1f41f },
    .{ .first = 0x1f426, .last = 0x1f426 },
    .{ .first = 0x1f43f, .last = 0x1f43f },
    .{ .first = 0x1f441, .last = 0x1f442 },
    .{ .first = 0x1f446, .last = 0x1f449 },
    .{ .first = 0x1f44d, .last = 0x1f44e },
    .{ .first = 0x1f453, .last = 0x1f453 },
    .{ .first = 0x1f46a, .last = 0x1f46a },
    .{ .first = 0x1f47d, .last = 0x1f47d },
    .{ .first = 0x1f4a3, .last = 0x1f4a3 },
    .{ .first = 0x1f4b0, .last = 0x1f4b0 },
    .{ .first = 0x1f4b3, .last = 0x1f4b3 },
    .{ .first = 0x1f4bb, .last = 0x1f4bb },
    .{ .first = 0x1f4bf, .last = 0x1f4bf },
    .{ .first = 0x1f4cb, .last = 0x1f4cb },
    .{ .first = 0x1f4da, .last = 0x1f4da },
    .{ .first = 0x1f4df, .last = 0x1f4df },
    .{ .first = 0x1f4e4, .last = 0x1f4e6 },
    .{ .first = 0x1f4ea, .last = 0x1f4ed },
    .{ .first = 0x1f4f7, .last = 0x1f4f7 },
    .{ .first = 0x1f4f9, .last = 0x1f4fb },
    .{ .first = 0x1f4fd, .last = 0x1f4fd },
    .{ .first = 0x1f508, .last = 0x1f508 },
    .{ .first = 0x1f50d, .last = 0x1f50d },
    .{ .first = 0x1f512, .last = 0x1f513 },
    .{ .first = 0x1f549, .last = 0x1f54a },
    .{ .first = 0x1f550, .last = 0x1f567 },
    .{ .first = 0x1f56f, .last = 0x1f570 },
    .{ .first = 0x1f573, .last = 0x1f579 },
    .{ .first = 0x1f587, .last = 0x1f587 },
    .{ .first = 0x1f58a, .last = 0x1f58d },
    .{ .first = 0x1f590, .last = 0x1f590 },
    .{ .first = 0x1f5a5, .last = 0x1f5a5 },
    .{ .first = 0x1f5a8, .last = 0x1f5a8 },
    .{ .first = 0x1f5b1, .last = 0x1f5b2 },
    .{ .first = 0x1f5bc, .last = 0x1f5bc },
    .{ .first = 0x1f5c2, .last = 0x1f5c4 },
    .{ .first = 0x1f5d1, .last = 0x1f5d3 },
    .{ .first = 0x1f5dc, .last = 0x1f5de },
    .{ .first = 0x1f5e1, .last = 0x1f5e1 },
    .{ .first = 0x1f5e3, .last = 0x1f5e3 },
    .{ .first = 0x1f5e8, .last = 0x1f5e8 },
    .{ .first = 0x1f5ef, .last = 0x1f5ef },
    .{ .first = 0x1f5f3, .last = 0x1f5f3 },
    .{ .first = 0x1f5fa, .last = 0x1f5fa },
    .{ .first = 0x1f610, .last = 0x1f610 },
    .{ .first = 0x1f687, .last = 0x1f687 },
    .{ .first = 0x1f68d, .last = 0x1f68d },
    .{ .first = 0x1f691, .last = 0x1f691 },
    .{ .first = 0x1f694, .last = 0x1f694 },
    .{ .first = 0x1f698, .last = 0x1f698 },
    .{ .first = 0x1f6ad, .last = 0x1f6ad },
    .{ .first = 0x1f6b2, .last = 0x1f6b2 },
    .{ .first = 0x1f6b9, .last = 0x1f6ba },
    .{ .first = 0x1f6bc, .last = 0x1f6bc },
    .{ .first = 0x1f6cb, .last = 0x1f6cb },
    .{ .first = 0x1f6cd, .last = 0x1f6cf },
    .{ .first = 0x1f6e0, .last = 0x1f6e5 },
    .{ .first = 0x1f6e9, .last = 0x1f6e9 },
    .{ .first = 0x1f6f0, .last = 0x1f6f0 },
    .{ .first = 0x1f6f3, .last = 0x1f6f3 },
};

const wide_text_ranges = [_]Range{
    .{ .first = 0x2329, .last = 0x232a },
    .{ .first = 0x1f200, .last = 0x1f200 },
    .{ .first = 0x1f202, .last = 0x1f202 },
    .{ .first = 0x1f210, .last = 0x1f219 },
    .{ .first = 0x1f21b, .last = 0x1f22e },
    .{ .first = 0x1f230, .last = 0x1f231 },
    .{ .first = 0x1f237, .last = 0x1f237 },
    .{ .first = 0x1f23b, .last = 0x1f23b },
    .{ .first = 0x1f240, .last = 0x1f248 },
    .{ .first = 0x1f260, .last = 0x1f265 },
    .{ .first = 0x1f3fb, .last = 0x1f3ff },
};

pub fn columns_of(text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));

    var columns: u32 = 0;
    var end: u32 = @intCast(text.len);
    var follower: Follower = .none;

    for (0..text.len) |_| {
        if (end == 0) break;

        const scalar = unicode.decode_before(text, end) orelse malformed;
        const step = step_of(scalar.value, follower);

        columns += step.columns;
        end -= scalar.width;
        follower = step.follower;
    }

    assert(end == 0);
    assert(columns <= text.len);

    return columns;
}

fn columns_single(scalar: u21) u32 {
    assert(scalar <= scalar_max);

    if (contains(&narrow_ranges, scalar)) return 1;
    return unicode.columns_of(scalar);
}

fn contains(ranges: []const Range, scalar: u21) bool {
    assert(ranges.len > 0);
    assert(scalar <= scalar_max);

    const index = std.sort.partitionPoint(Range, ranges, scalar, Range.ends_before);

    assert(index <= ranges.len);

    return index < ranges.len and ranges[index].first <= scalar;
}

fn follower_alef(scalar: u21) ?Follower {
    assert(scalar <= scalar_max);

    if (is_arabic_mark(scalar)) return .alef;
    return if (is_lam(scalar)) .none else null;
}

fn follower_joined(scalar: u21) ?Follower {
    assert(scalar <= scalar_max);

    return switch (scalar) {
        0xfe0f => .joined_selector,
        0x1f3fb...0x1f3ff => .modifier,
        else => if (is_emoji(scalar)) .emoji else null,
    };
}

fn follower_modifier(scalar: u21) ?Follower {
    assert(scalar <= scalar_max);

    if (scalar == zero_width_joiner) return .joined_emoji;
    return if (contains(&modifier_base_ranges, scalar)) .emoji else null;
}

fn follower_next(scalar: u21, follower: Follower) ?Follower {
    assert(scalar <= scalar_max);

    return switch (follower) {
        .alef => follower_alef(scalar),
        .emoji => if (scalar == zero_width_joiner) .joined_emoji else null,
        .joined_emoji => follower_joined(scalar),
        .joined_selector => if (is_presentable(scalar)) .emoji else null,
        .line_break => if (scalar == '\r') .line_break else null,
        .modifier => follower_modifier(scalar),
        .none => null,
        .selector_emoji => if (is_presentable(scalar)) .emoji else null,
        .selector_text => if (is_text_presentable(scalar)) .none else null,
    };
}

fn follower_single(scalar: u21) Follower {
    assert(scalar <= scalar_max);

    return switch (scalar) {
        0x0622...0x0623, 0x0625, 0x0627, 0x0671...0x0673, 0x0675 => .alef,
        0x0773...0x0774, 0x0870...0x0882 => .alef,
        0xfe0e => .selector_text,
        0xfe0f => .selector_emoji,
        0x1f3fb...0x1f3ff => .modifier,
        else => if (is_emoji(scalar)) .emoji else .none,
    };
}

fn is_arabic_mark(scalar: u21) bool {
    assert(scalar <= scalar_max);

    return switch (scalar) {
        0x0610...0x061a, 0x061c, 0x064b...0x065f, 0x0670 => true,
        0x06d6...0x06dc, 0x06df...0x06e4, 0x06e7...0x06e8, 0x06ea...0x06ed => true,
        else => false,
    };
}

fn is_emoji(scalar: u21) bool {
    assert(scalar <= scalar_max);

    const is_placed = switch (scalar) {
        0x231a...0x2b55, 0x1f004...0x1faff => true,
        else => false,
    };

    if (!is_placed) return false;
    if (contains(&wide_text_ranges, scalar)) return false;
    return columns_single(scalar) == 2;
}

fn is_lam(scalar: u21) bool {
    assert(scalar <= scalar_max);

    return switch (scalar) {
        0x0644, 0x06b5...0x06b8, 0x076a, 0x08a6, 0x08c7 => true,
        else => false,
    };
}

fn is_presentable(scalar: u21) bool {
    assert(scalar <= scalar_max);

    return contains(&presentation_ranges, scalar);
}

fn is_text_presentable(scalar: u21) bool {
    assert(scalar <= scalar_max);

    return switch (scalar) {
        0x1f21a, 0x1f22f => false,
        else => is_emoji(scalar) and is_presentable(scalar),
    };
}

fn step_of(scalar: u21, follower: Follower) Step {
    assert(scalar <= scalar_max);

    if (follower_next(scalar, follower)) |next| {
        const columns: u32 = switch (follower) {
            .alef, .emoji, .joined_emoji, .joined_selector, .line_break, .modifier, .none => 0,
            .selector_emoji => 2,
            .selector_text => 1,
        };

        return .{ .columns = columns, .follower = next };
    }

    if (scalar > latin_max) {
        return .{ .columns = columns_single(scalar), .follower = follower_single(scalar) };
    }

    if (scalar == '\n') return .{ .columns = 0, .follower = .line_break };

    return .{ .columns = 1, .follower = .none };
}

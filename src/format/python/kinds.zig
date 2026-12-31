const std = @import("std");
const assert = std.debug.assert;
const Kind = @import("../../syntax.zig").python.Kind;
const body_edges = @import("literal.zig").body_edges;
const bracket_depth_max = @import("../python.zig").bracket_depth_max;
const element_depth_max = @import("../python.zig").element_depth_max;
const priority_comma = @import("../python.zig").priority_comma;
const priority_comparator = @import("../python.zig").priority_comparator;
const priority_comprehension = @import("../python.zig").priority_comprehension;
const priority_dot = @import("../python.zig").priority_dot;
const priority_logic = @import("../python.zig").priority_logic;
const priority_power = @import("../python.zig").priority_power;
const priority_string = @import("../python.zig").priority_string;
const priority_ternary = @import("../python.zig").priority_ternary;

pub const Pair = struct {
    current: Kind,
    previous: Kind,
};

pub const Frame = struct {
    annotated: bool,
    call: bool,
    commas: bool,
    commented: bool,
    complex: bool,
    group_count: u32,
    hollow: bool,
    hugged: bool,
    kind: Kind,
    level_count: u32,
    levels: [element_depth_max]u8,
    magic: bool,
    magic_source: bool,
    owes: bool,
    priority: u8,
    sole: bool,
    splits: Splits,
    trailed: bool,

    pub fn new() Frame {
        const frame: Frame = .{
            .annotated = false,
            .call = false,
            .commas = false,
            .commented = false,
            .complex = false,
            .group_count = 0,
            .hollow = false,
            .hugged = false,
            .kind = .paren_open,
            .level_count = 0,
            .levels = @splat(0),
            .magic = false,
            .magic_source = false,
            .owes = false,
            .priority = 0,
            .sole = false,
            .splits = .new(),
            .trailed = false,
        };

        assert(is_open(frame.kind));
        assert(frame.level_count <= element_depth_max);

        return frame;
    }
};

pub const Splits = struct {
    bodied: bool,
    comprehended: bool,
    displayed: bool,
    lambda: bool,
    targeting: bool,

    pub fn new() Splits {
        const splits: Splits = .{
            .bodied = false,
            .comprehended = false,
            .displayed = false,
            .lambda = false,
            .targeting = false,
        };

        assert(!splits.comprehended);
        assert(!splits.targeting);

        return splits;
    }

    pub fn step(splits: *Splits, kind: Kind, previous: ?Kind) u8 {
        assert(kind.is_token());
        if (previous) |held| assert(held.is_token());

        defer if (kind == .colon) assert(!splits.lambda);

        if (splits.bodied) {
            const loops = kind == .async_keyword or kind == .for_keyword;
            const parts = kind == .colon or kind == .comma;
            const ends = loops or parts or kind == .lambda_keyword;
            if (!ends) return 0;

            splits.bodied = false;
        }

        switch (kind) {
            .lambda_keyword => {
                splits.lambda = true;

                return 0;
            },
            .colon => {
                splits.bodied = splits.lambda;
                splits.lambda = false;

                return 0;
            },
            .async_keyword => {
                const operand = if (previous) |held| ends_operand(held) else false;

                if (operand) {
                    splits.comprehended = true;
                    splits.targeting = true;

                    return priority_comprehension;
                }
            },
            .for_keyword => {
                splits.comprehended = true;
                splits.targeting = true;

                if (previous == .async_keyword) return 0;
                return priority_comprehension;
            },
            .in_keyword => {
                if (splits.targeting) {
                    splits.targeting = false;

                    return 0;
                }
            },
            .comma => {
                if (splits.lambda) return 0;
                if (splits.targeting) return 0;
                return priority_comma;
            },
            .if_keyword => {
                if (splits.comprehended) return priority_comprehension;
                return priority_ternary;
            },
            .bracket_open => splits.displayed = if (previous) |held| !ends_operand(held) else true,
            .dot => {
                const subscripted = previous == .bracket_close and splits.displayed;
                if (subscripted) return 0;
            },
            else => {},
        }

        return kind_parted(kind, previous);
    }
};

pub const LambdaHeader = struct {
    depth: u32,
    expanded: bool,
    flat: bool,
};

pub const LambdaHeaders = struct {
    count: u32,
    frames: [bracket_depth_max]LambdaHeader,

    pub const empty: LambdaHeaders = .{
        .count = 0,
        .frames = @splat(.{ .depth = 0, .expanded = false, .flat = false }),
    };

    pub fn active(headers: *const LambdaHeaders) bool {
        assert(headers.count <= bracket_depth_max);
        if (headers.count > 0) assert(headers.frames[headers.count - 1].depth <= bracket_depth_max);

        return headers.count > 0;
    }

    pub fn at(headers: *const LambdaHeaders, depth: u32) bool {
        assert(headers.count <= bracket_depth_max);
        assert(depth <= bracket_depth_max);

        return headers.count > 0 and headers.frames[headers.count - 1].depth == depth;
    }

    pub fn clear(headers: *LambdaHeaders) void {
        assert(headers.count <= bracket_depth_max);

        headers.count = 0;

        assert(!headers.active());
    }

    pub fn expanded_at(headers: *const LambdaHeaders, depth: u32) bool {
        assert(headers.count <= bracket_depth_max);
        assert(depth <= bracket_depth_max);

        return headers.at(depth) and headers.frames[headers.count - 1].expanded;
    }

    pub fn flat(headers: *const LambdaHeaders) bool {
        assert(headers.count <= bracket_depth_max);
        assert(headers.frames.len == bracket_depth_max);

        return headers.count > 0 and headers.frames[headers.count - 1].flat;
    }

    pub fn pop_at(headers: *LambdaHeaders, depth: u32) void {
        assert(headers.count <= bracket_depth_max);
        assert(depth <= bracket_depth_max);

        if (!headers.at(depth)) return;

        headers.count -= 1;
    }

    pub fn push(headers: *LambdaHeaders, header: LambdaHeader) void {
        assert(headers.count <= bracket_depth_max);
        assert(header.depth <= bracket_depth_max);

        if (headers.count == bracket_depth_max) return;

        headers.frames[headers.count] = header;
        headers.count += 1;
    }
};

pub fn blanked(pair: Pair) bool {
    assert(pair.previous.is_token());
    assert(pair.current.is_token());

    if (is_open(pair.previous)) return false;
    if (is_close(pair.current)) return false;
    if (pair.previous == .f_string_start) return false;
    if (pair.previous == .f_string_middle) return false;
    if (pair.current == .f_string_end) return false;
    if (pair.current == .f_string_middle) return false;
    if (pair.current == .comma) return false;
    if (pair.current == .dot) return false;
    if (pair.current == .semicolon) return false;
    if (pair.previous == .dot) return false;
    if (pair.current == .bracket_open) return !ends_operand(pair.previous);
    if (pair.current == .paren_open) return !ends_operand(pair.previous);
    return true;
}

pub fn elides_after(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .ampersand_equal,
        .arrow,
        .assert_keyword,
        .at_equal,
        .await_keyword,
        .bar_equal,
        .caret_equal,
        .del_keyword,
        .elif_keyword,
        .equal,
        .greater_greater_equal,
        .if_keyword,
        .less_less_equal,
        .minus_equal,
        .percent_equal,
        .plus_equal,
        .return_keyword,
        .slash_equal,
        .slash_slash_equal,
        .star_equal,
        .star_star_equal,
        .while_keyword,
        .with_keyword,
        => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn ends_line(kind: Kind) bool {
    assert(kind.is_token());

    const result = kind == .newline or kind == .semicolon;

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn ends_operand(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .brace_close,
        .bracket_close,
        .ellipsis,
        .f_string_end,
        .false_keyword,
        .identifier,
        .none_keyword,
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        .paren_close,
        .string_bytes,
        .string_format,
        .string_plain,
        .true_keyword,
        => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!kind.is_trivia());

    return result;
}

pub fn is_augmented(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .ampersand_equal,
        .at_equal,
        .bar_equal,
        .caret_equal,
        .greater_greater_equal,
        .less_less_equal,
        .minus_equal,
        .percent_equal,
        .plus_equal,
        .slash_equal,
        .slash_slash_equal,
        .star_equal,
        .star_star_equal,
        => true,
        else => false,
    };

    if (result) assert(elides_after(kind));
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn is_binary(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .ampersand,
        .and_keyword,
        .bar,
        .caret,
        .greater_greater,
        .in_keyword,
        .is_keyword,
        .less_less,
        .minus,
        .or_keyword,
        .percent,
        .plus,
        .slash,
        .slash_slash,
        .star,
        .star_star,
        => true,
        else => false,
    };

    if (result) assert(!ends_operand(kind));
    if (result) assert(!is_open(kind));

    return result;
}

pub fn is_close(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .brace_close, .bracket_close, .paren_close => true,
        else => false,
    };

    if (result) assert(ends_operand(kind));
    if (result) assert(!is_open(kind));

    return result;
}

pub fn is_layout(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .dedent, .indent, .newline => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn is_number(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .number_binary,
        .number_complex,
        .number_float,
        .number_hexadecimal,
        .number_integer,
        .number_octal,
        => true,
        else => false,
    };

    if (result) assert(ends_operand(kind));
    if (result) assert(std.mem.startsWith(u8, @tagName(kind), "number_"));

    return result;
}

pub fn is_open(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .brace_open, .bracket_open, .paren_open => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn is_unary(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .minus, .not_keyword, .plus, .tilde => true,
        else => false,
    };

    if (result) assert(prefixes(kind));
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn joined_head(kind: Kind, text: []const u8) ?u32 {
    assert(text.len <= std.math.maxInt(u32));
    assert(kind.is_token());

    const head: u32 = switch (kind) {
        .f_string_start => @intCast(text.len),
        .string_bytes, .string_plain => (body_edges(text) orelse return null).head,
        else => return null,
    };

    assert(head <= text.len);

    return head;
}

pub fn joined_tail(kind: Kind, text: []const u8) u32 {
    assert(text.len <= std.math.maxInt(u32));
    assert(kind.is_token());

    const tail: u32 = switch (kind) {
        .f_string_end => @intCast(text.len),
        .string_bytes, .string_plain => if (body_edges(text)) |edges|
            @as(u32, @intCast(text.len)) - edges.tail
        else
            0,
        else => 0,
    };

    assert(tail <= text.len);

    return tail;
}

pub fn kind_joined(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .f_string_end, .string_bytes, .string_plain => true,
        else => false,
    };

    if (result) assert(ends_operand(kind));
    if (result) assert(kind.is_token());

    return result;
}

pub fn opened_by(close: Kind) Kind {
    assert(close.is_token());

    const open: Kind = switch (close) {
        .brace_close => .brace_open,
        .bracket_close => .bracket_open,
        else => .paren_open,
    };

    assert(is_open(open));
    if (close == .paren_close) assert(open == .paren_open);

    return open;
}

pub fn opens_suite(kind: ?Kind) bool {
    if (kind) |held| assert(held.is_token());

    const held = kind orelse return false;

    const result = switch (held) {
        .async_keyword,
        .class_keyword,
        .def_keyword,
        .elif_keyword,
        .else_keyword,
        .except_keyword,
        .finally_keyword,
        .for_keyword,
        .if_keyword,
        .try_keyword,
        .while_keyword,
        .with_keyword,
        => true,
        else => false,
    };

    if (result) assert(std.mem.endsWith(u8, @tagName(held), "_keyword"));
    if (result) assert(!ends_operand(held));

    return result;
}

pub fn operates(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .ampersand,
        .and_keyword,
        .at,
        .bar,
        .caret,
        .equal_equal,
        .greater,
        .greater_equal,
        .greater_greater,
        .in_keyword,
        .is_keyword,
        .less,
        .less_equal,
        .less_less,
        .minus,
        .not_equal,
        .or_keyword,
        .percent,
        .plus,
        .slash,
        .slash_slash,
        .star,
        .star_star,
        => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn prefixes(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .await_keyword, .minus, .not_keyword, .plus, .tilde, .yield_keyword => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn signed(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .minus, .plus, .star, .star_star, .tilde => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn stops_chain(kind: Kind) bool {
    if (is_augmented(kind)) return true;

    const result = switch (kind) {
        .arrow,
        .as_keyword,
        .assert_keyword,
        .async_keyword,
        .await_keyword,
        .colon,
        .colon_equal,
        .comma,
        .del_keyword,
        .elif_keyword,
        .else_keyword,
        .equal,
        .except_keyword,
        .for_keyword,
        .from_keyword,
        .if_keyword,
        .import_keyword,
        .lambda_keyword,
        .newline,
        .raise_keyword,
        .return_keyword,
        .semicolon,
        .while_keyword,
        .with_keyword,
        .yield_keyword,
        => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn worded(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .and_keyword,
        .as_keyword,
        .await_keyword,
        .else_keyword,
        .for_keyword,
        .if_keyword,
        .in_keyword,
        .is_keyword,
        .lambda_keyword,
        .not_keyword,
        .or_keyword,
        => true,
        else => false,
    };

    if (result) assert(std.mem.endsWith(u8, @tagName(kind), "_keyword"));
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn complicated_kind(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .and_keyword,
        .colon_equal,
        .dot,
        .else_keyword,
        .equal_equal,
        .greater,
        .greater_equal,
        .if_keyword,
        .lambda_keyword,
        .less,
        .less_equal,
        .not_equal,
        .not_keyword,
        .or_keyword,
        => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!ends_operand(kind));

    return result;
}

pub fn is_string_start(kind: Kind) bool {
    assert(kind.is_token());

    const result = switch (kind) {
        .f_string_start, .string_bytes, .string_plain => true,
        else => false,
    };

    if (result) assert(kind.is_token());
    if (result) assert(!is_open(kind));

    return result;
}

pub fn wrap_end_stops(head: ?Kind, kind: Kind, clause: bool, words: u32) bool {
    if (head) |known| assert(known.is_token());
    assert(kind != .newline);

    if (kind == .colon) return true;
    if (kind == .comment) return words > 1 or !inlines_comment(head);
    if (is_augmented(kind)) return true;

    const held = head orelse return false;

    return switch (held) {
        .assert_keyword => kind == .comma,
        .colon, .lambda_keyword => kind == .as_keyword or kind == .comma or clause or
            is_close(kind),
        .except_keyword, .star => kind == .as_keyword,
        .for_keyword => kind == .in_keyword,
        .raise_keyword => kind == .from_keyword,
        else => false,
    };
}

fn inlines_comment(head: ?Kind) bool {
    if (head) |held| assert(held.is_token());

    const held = head orelse return true;

    assert(held.is_token());

    if (is_augmented(held)) return true;

    return switch (held) {
        .colon, .equal, .return_keyword, .yield_keyword => true,
        else => false,
    };
}

pub fn kind_parted(kind: Kind, previous: ?Kind) u8 {
    assert(kind.is_token());
    if (previous) |held| assert(held.is_token());

    const held = previous orelse return 0;
    const binary: u8 = @intFromBool(ends_operand(held));

    const priority: u8 = switch (kind) {
        .ampersand => binary * 7,
        .and_keyword, .or_keyword => priority_logic,
        .at, .percent, .slash, .slash_slash, .star => binary * 4,
        .bar => binary * 9,
        .caret => binary * 8,
        .dot => @as(u8, @intFromBool(is_close(held) and held != .brace_close)) * priority_dot,
        .else_keyword => priority_ternary,
        .equal_equal,
        .greater,
        .greater_equal,
        .is_keyword,
        .less,
        .less_equal,
        .not_equal,
        => priority_comparator,
        .in_keyword => @as(u8, @intFromBool(held != .not_keyword)) * priority_comparator,
        .f_string_start, .string_bytes, .string_plain => @as(u8, @intFromBool(kind_joined(held))) *
            priority_string,
        .greater_greater, .less_less => binary * 6,
        .minus, .plus => binary * 5,
        .not_keyword => @as(u8, @intFromBool(held != .is_keyword)) * binary * priority_comparator,
        .star_star => binary * priority_power,
        else => 0,
    };

    assert(priority <= priority_ternary);
    if (priority > 0) assert(kind.is_token());

    return priority;
}

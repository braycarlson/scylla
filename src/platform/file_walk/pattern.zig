const std = @import("std");
const assert = std.debug.assert;
const bounded = @import("../../stdx.zig").bounded;
const path_platform = @import("../path.zig").platform;

pub const Capacity = struct {
    class_count_max: u32,
    token_count_max: u32,
};

pub const CapacityError = error{
    BytesExhausted,
    ClassesExhausted,
};

pub const SyntaxError = error{
    InvalidPattern,
};

pub const Error = CapacityError || SyntaxError;

pub const Pair = struct {
    pattern: []const u8,
    subject: []const u8,
};

pub const Row = struct {
    end: u32,
    start: u32,
};

pub const Scratch = struct {
    live: bounded.ArrayType(u64),
    next: bounded.ArrayType(u64),

    pub fn init(gpa: std.mem.Allocator, token_count_max: u32) std.mem.Allocator.Error!Scratch {
        assert(token_count_max > 0);

        const words = words_for(token_count_max);
        var live: bounded.ArrayType(u64) = try .init(gpa, words);
        errdefer live.deinit(gpa);

        var next: bounded.ArrayType(u64) = try .init(gpa, words);
        errdefer next.deinit(gpa);

        for (0..words) |_| {
            live.push(0);
            next.push(0);
        }

        assert(live.full());
        assert(next.full());

        return .{ .live = live, .next = next };
    }

    pub fn deinit(scratch: *Scratch, gpa: std.mem.Allocator) void {
        assert(scratch.live.full());
        assert(scratch.next.full());

        scratch.live.deinit(gpa);
        scratch.next.deinit(gpa);
        scratch.* = undefined;
    }

    pub fn capacity(scratch: *const Scratch) u32 {
        assert(scratch.live.full());
        assert(scratch.live.count() == scratch.next.count());

        return scratch.live.count() * bits_per_word;
    }
};

const ByteRange = struct {
    high: u8,
    low: u8,
};

const Literal = struct {
    byte: u8,
    held: u8,
};

const Token = union(enum) {
    any,
    class: Class,
    literal: u8,
    segment_star,
    star,
    tail_star,

    const Class = struct {
        negated: bool,
        offset: u32,
    };

    fn skippable(token: Token) bool {
        if (token == .class) assert(token.class.offset % class_bytes == 0);

        return switch (token) {
            .star, .tail_star => true,
            .any, .class, .literal, .segment_star => false,
        };
    }
};

pub const Table = TableType(path_platform.platform_native);

pub fn TableType(comptime platform: path_platform.Platform) type {
    return struct {
        classes: bounded.ArrayType(u8),
        tokens: bounded.ArrayType(Token),

        const Patterns = @This();
        const separators = path_platform.PathType(platform);

        pub fn init(gpa: std.mem.Allocator, capacity: Capacity) std.mem.Allocator.Error!Patterns {
            assert(capacity.class_count_max > 0);
            assert(capacity.token_count_max > 0);

            const class_bytes_max = capacity.class_count_max *| class_bytes;
            var classes: bounded.ArrayType(u8) = try .init(gpa, class_bytes_max);
            errdefer classes.deinit(gpa);

            const tokens: bounded.ArrayType(Token) = try .init(gpa, capacity.token_count_max);

            return .{ .classes = classes, .tokens = tokens };
        }

        pub fn deinit(table: *Patterns, gpa: std.mem.Allocator) void {
            assert(table.classes.count() % class_bytes == 0);
            assert(table.tokens.count() <= table.tokens.capacity());

            table.tokens.deinit(gpa);
            table.classes.deinit(gpa);
            table.* = undefined;
        }

        pub fn clear(table: *Patterns) void {
            table.classes.clear();
            table.tokens.clear();
            assert(table.classes.empty());
            assert(table.tokens.empty());
        }

        pub fn compile(table: *Patterns, pattern: []const u8) Error!Row {
            assert(pattern.len > 0);
            assert(pattern.len <= std.math.maxInt(u32));

            const start_tokens = table.tokens.count();
            const start_classes = table.classes.count();

            compile_into(pattern, &table.tokens, &table.classes) catch |err| {
                table.tokens.truncate(start_tokens);
                table.classes.truncate(start_classes);

                return err;
            };

            const end_tokens = table.tokens.count();

            assert(end_tokens >= start_tokens);
            assert(end_tokens - start_tokens <= pattern.len);

            return .{ .end = end_tokens, .start = start_tokens };
        }

        pub fn matches(
            table: *const Patterns,
            scratch: *Scratch,
            row: Row,
            subject: []const u8,
        ) bool {
            assert(row.start <= row.end);
            assert(row.end <= table.tokens.count());
            assert(subject.len <= std.math.maxInt(u32));

            const tokens = table.tokens.const_slice()[row.start..row.end];
            const count: u32 = @intCast(tokens.len);

            if (count == 0) return subject.len == 0;

            assert(count + 1 <= scratch.capacity());

            const word_count = words_for(count);

            @memset(scratch.live.slice()[0..word_count], 0);
            bit_enter(scratch.live.slice(), tokens, 0);
            bits_close(scratch.live.slice(), tokens);

            const classes = table.classes.const_slice();

            for (subject) |byte| {
                @memset(scratch.next.slice()[0..word_count], 0);

                for (0..count) |index| {
                    if (!bit_test(scratch.live.slice(), @intCast(index))) continue;

                    step(tokens, classes, scratch.next.slice(), @intCast(index), byte);
                }

                bits_close(scratch.next.slice(), tokens);
                std.mem.swap(bounded.ArrayType(u64), &scratch.live, &scratch.next);

                if (bits_empty(scratch.live.slice()[0..word_count])) return false;
            }

            return bit_test(scratch.live.slice(), count);
        }

        fn step(
            tokens: []const Token,
            classes: []const u8,
            next: []u64,
            index: u32,
            byte: u8,
        ) void {
            assert(index < tokens.len);
            assert(classes.len % class_bytes == 0);
            assert(next.len <= std.math.maxInt(u32));

            const token = tokens[index];
            const forward = index + 1;

            switch (token) {
                .any => {
                    if (!separators.is_separator(byte)) bit_enter(next, tokens, forward);
                },
                .class => |held| {
                    if (class_matches(held, classes, byte)) bit_enter(next, tokens, forward);
                },
                .literal => |held| {
                    if (literal_matches(.{ .byte = byte, .held = held })) {
                        bit_enter(next, tokens, forward);
                    }
                },
                .segment_star => {
                    bit_set(next, index);

                    if (separators.is_separator(byte)) bit_enter(next, tokens, forward);
                },
                .star => {
                    if (!separators.is_separator(byte)) bit_set(next, index);
                },
                .tail_star => bit_set(next, index),
            }
        }

        fn class_matches(held: Token.Class, classes: []const u8, byte: u8) bool {
            assert(held.offset % class_bytes == 0);
            assert(held.offset + class_bytes <= classes.len);

            if (separators.is_separator(byte)) return false;

            const bitmap = classes[held.offset..][0..class_bytes];
            return is_member(bitmap, byte) != held.negated;
        }

        fn literal_matches(pair: Literal) bool {
            if (pair.byte == pair.held) return true;
            if (pair.held != separator) return false;
            return separators.is_separator(pair.byte);
        }
    };
}

const RangeStart = struct {
    low: u8,
    start: u32,
};

const POSIXResult = union(enum) {
    absent,
    invalid,
    parsed: u32,
};

const MemberStep = union(enum) {
    continued: u32,
    done: u32,
    literal: struct { byte: u8, next: u32 },
};

const POSIXClass = enum {
    alnum,
    alpha,
    blank,
    cntrl,
    digit,
    graph,
    lower,
    print,
    punct,
    space,
    upper,
    xdigit,
};

pub const class_bytes: u32 = 32;
pub const separator: u8 = '/';
const bits_per_byte: u32 = 8;
const bits_per_word: u32 = 64;
const nibble_low: u8 = 0x07;
const nibble_shift: u3 = 3;
const once_class_count_max: u32 = 64;
const once_token_count_max: u32 = 1 << 11;
const word_mask: u32 = 63;
const word_shift: u5 = 6;

const posix_classes = std.StaticStringMap(POSIXClass).initComptime(.{
    .{ "alnum", .alnum },
    .{ "alpha", .alpha },
    .{ "blank", .blank },
    .{ "cntrl", .cntrl },
    .{ "digit", .digit },
    .{ "graph", .graph },
    .{ "lower", .lower },
    .{ "print", .print },
    .{ "punct", .punct },
    .{ "space", .space },
    .{ "upper", .upper },
    .{ "xdigit", .xdigit },
});

comptime {
    assert(class_bytes * bits_per_byte == 256);
    assert((@as(u32, 1) << word_shift) == bits_per_word);
    assert(word_mask == bits_per_word - 1);
}

pub fn matches_once(pair: *const Pair) bool {
    assert(pair.pattern.len <= std.math.maxInt(u32));
    assert(pair.subject.len <= std.math.maxInt(u32));

    if (pair.pattern.len == 0) return pair.subject.len == 0;

    var classes: [once_class_count_max * class_bytes]u8 = undefined;
    var live: [words_for(once_token_count_max)]u64 = undefined;
    var next: [words_for(once_token_count_max)]u64 = undefined;
    var tokens: [once_token_count_max]Token = undefined;

    var table: Table = .{
        .classes = .init_storage(&classes),
        .tokens = .init_storage(&tokens),
    };

    const row = table.compile(pair.pattern) catch |err| switch (err) {
        error.BytesExhausted, error.ClassesExhausted, error.InvalidPattern => return false,
    };

    var scratch: Scratch = .{ .live = .init_storage(&live), .next = .init_storage(&next) };

    scratch.live.fill(0);
    scratch.next.fill(0);

    return table.matches(&scratch, row, pair.subject);
}

fn compile_into(
    pattern: []const u8,
    tokens: *bounded.ArrayType(Token),
    classes: *bounded.ArrayType(u8),
) Error!void {
    assert(pattern.len > 0);
    assert(pattern.len <= std.math.maxInt(u32));

    var offset: u32 = 0;
    var at_segment_start = true;

    for (0..pattern.len + 1) |_| {
        if (offset >= pattern.len) break;

        const byte = pattern[offset];

        switch (byte) {
            '\\' => {
                if (offset + 1 >= pattern.len) return error.InvalidPattern;

                const escaped = pattern[offset + 1];

                try token_push(tokens, .{ .literal = escaped });

                at_segment_start = escaped == separator;
                offset += 2;
            },
            '*' => {
                offset = try compile_star(pattern, offset, &at_segment_start, tokens);
            },
            '?' => {
                try token_push(tokens, .any);

                at_segment_start = false;
                offset += 1;
            },
            '[' => {
                offset = try compile_class(pattern, offset, tokens, classes);
                at_segment_start = false;
            },
            else => {
                try token_push(tokens, .{ .literal = byte });

                at_segment_start = byte == separator;
                offset += 1;
            },
        }
    }

    assert(offset == pattern.len);
}

fn compile_star(
    pattern: []const u8,
    start: u32,
    at_segment_start: *bool,
    tokens: *bounded.ArrayType(Token),
) Error!u32 {
    assert(start < pattern.len);
    assert(pattern[start] == '*');

    var end = start + 1;

    for (0..pattern.len - start) |_| {
        if (end >= pattern.len) break;
        if (pattern[end] != '*') break;

        end += 1;
    }

    const star_count = end - start;
    const boundary_right = end == pattern.len or pattern[end] == separator;
    const doubled = star_count >= 2 and at_segment_start.* and boundary_right;

    assert(end > start);
    assert(end <= pattern.len);

    if (doubled) {
        if (end < pattern.len) {
            try token_push(tokens, .segment_star);

            at_segment_start.* = true;

            const next = end + 1;

            assert(next <= pattern.len);

            return next;
        }

        try token_push(tokens, .tail_star);

        at_segment_start.* = false;

        return end;
    }

    try token_push(tokens, .star);

    at_segment_start.* = false;

    return end;
}

fn compile_class(
    pattern: []const u8,
    start: u32,
    tokens: *bounded.ArrayType(Token),
    classes: *bounded.ArrayType(u8),
) Error!u32 {
    assert(start < pattern.len);
    assert(pattern[start] == '[');

    var cursor = start + 1;
    var negated = false;

    if (cursor < pattern.len) {
        const byte = pattern[cursor];
        const negation = byte == '!' or byte == '^';

        if (negation) {
            negated = true;
            cursor += 1;
        }
    }

    var bitmap: [class_bytes]u8 = @splat(0);
    const end = try class_members(pattern, cursor, &bitmap);

    if (classes.unused_capacity() < class_bytes) return error.ClassesExhausted;

    const offset = classes.count();

    classes.push_slice(&bitmap);

    try token_push(tokens, .{ .class = .{ .negated = negated, .offset = offset } });

    assert(end > start);

    return end;
}

fn class_members(pattern: []const u8, start: u32, bitmap: *[class_bytes]u8) SyntaxError!u32 {
    assert(start <= pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    var cursor = start;
    var first = true;
    var previous: ?u8 = null;

    for (0..pattern.len - start + 1) |_| {
        if (cursor >= pattern.len) return error.InvalidPattern;

        const stepped = try class_step(pattern, cursor, first, previous, bitmap);

        first = false;

        switch (stepped) {
            .done => |end| {
                assert(end <= pattern.len);

                return end;
            },
            .continued => |next| {
                cursor = next;
                previous = null;
            },
            .literal => |held| {
                set_bit(bitmap, held.byte);
                previous = held.byte;
                cursor = held.next;
            },
        }
    }

    return error.InvalidPattern;
}

fn class_step(
    pattern: []const u8,
    cursor: u32,
    first: bool,
    previous: ?u8,
    bitmap: *[class_bytes]u8,
) SyntaxError!MemberStep {
    assert(cursor < pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));
    if (first) assert(previous == null);

    const byte = pattern[cursor];

    if (!first) {
        if (byte == ']') return .{ .done = cursor + 1 };
    }

    if (class_range_ready(pattern, cursor, previous)) {
        const next = try class_range(pattern, .{ .low = previous.?, .start = cursor + 1 }, bitmap);
        return .{ .continued = next };
    }

    if (class_posix_ready(pattern, cursor)) {
        switch (class_posix(pattern, cursor + 2, bitmap)) {
            .absent => {},
            .invalid => return error.InvalidPattern,
            .parsed => |next| return .{ .continued = next },
        }
    }

    if (byte == '\\') {
        if (cursor + 1 >= pattern.len) return error.InvalidPattern;
        return .{ .literal = .{ .byte = pattern[cursor + 1], .next = cursor + 2 } };
    }

    return .{ .literal = .{ .byte = byte, .next = cursor + 1 } };
}

fn class_range_ready(pattern: []const u8, cursor: u32, previous: ?u8) bool {
    assert(cursor < pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    if (previous == null) return false;
    if (pattern[cursor] != '-') return false;
    if (cursor + 1 >= pattern.len) return false;
    return pattern[cursor + 1] != ']';
}

fn class_posix_ready(pattern: []const u8, cursor: u32) bool {
    assert(cursor < pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    if (pattern[cursor] != '[') return false;
    if (cursor + 1 >= pattern.len) return false;
    return pattern[cursor + 1] == ':';
}

fn class_range(
    pattern: []const u8,
    range: RangeStart,
    bitmap: *[class_bytes]u8,
) SyntaxError!u32 {
    assert(range.start < pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    var cursor = range.start;
    var high = pattern[cursor];

    if (high == '\\') {
        cursor += 1;

        if (cursor >= pattern.len) return error.InvalidPattern;

        high = pattern[cursor];
    }

    if (range.low <= high) set_range(bitmap, .{ .high = high, .low = range.low });

    const next = cursor + 1;

    assert(next <= pattern.len);

    return next;
}

fn class_posix(
    pattern: []const u8,
    name_start: u32,
    bitmap: *[class_bytes]u8,
) POSIXResult {
    assert(name_start <= pattern.len);
    assert(pattern.len <= std.math.maxInt(u32));

    const bracket = std.mem.findScalarPos(u8, pattern, name_start, ']') orelse return .absent;
    if (bracket <= name_start) return .absent;
    if (pattern[bracket - 1] != ':') return .absent;

    const name = pattern[name_start .. bracket - 1];
    if (!set_posix_class(bitmap, name)) return .invalid;

    const next: u32 = @intCast(bracket + 1);

    assert(next <= pattern.len);

    return .{ .parsed = next };
}

fn set_posix_class(bitmap: *[class_bytes]u8, name: []const u8) bool {
    assert(name.len <= std.math.maxInt(u32));

    const kind = posix_classes.get(name) orelse return false;

    for (0..128) |value| {
        const byte: u8 = @intCast(value);

        if (posix_matches(kind, byte)) set_bit(bitmap, byte);
    }

    return true;
}

fn posix_matches(kind: POSIXClass, byte: u8) bool {
    assert(byte < 128);

    return switch (kind) {
        .alnum => std.ascii.isAlphanumeric(byte),
        .alpha => std.ascii.isAlphabetic(byte),
        .blank => byte == ' ' or byte == '\t',
        .cntrl => byte <= 0x1f or byte == 0x7f,
        .digit => std.ascii.isDigit(byte),
        .graph => byte >= 0x21 and byte <= 0x7e,
        .lower => std.ascii.isLower(byte),
        .print => byte >= 0x20 and byte <= 0x7e,
        .punct => byte >= 0x21 and byte <= 0x7e and !std.ascii.isAlphanumeric(byte),
        .space => byte == ' ' or byte == '\t' or byte == '\n' or byte == '\r',
        .upper => std.ascii.isUpper(byte),
        .xdigit => std.ascii.isHex(byte),
    };
}

fn token_push(tokens: *bounded.ArrayType(Token), token: Token) CapacityError!void {
    if (tokens.full()) return error.BytesExhausted;
    if (token == .class) assert(token.class.offset % class_bytes == 0);

    tokens.push(token);

    assert(tokens.count() > 0);
}

fn is_member(bitmap: []const u8, byte: u8) bool {
    assert(bitmap.len == class_bytes);

    const slot = byte >> nibble_shift;
    const bit: u3 = @intCast(byte & nibble_low);

    assert(slot < bitmap.len);

    return (bitmap[slot] >> bit) & 1 == 1;
}

fn set_bit(bitmap: *[class_bytes]u8, byte: u8) void {
    const slot = byte >> nibble_shift;
    const bit: u3 = @intCast(byte & nibble_low);

    assert(slot < class_bytes);

    bitmap[slot] |= @as(u8, 1) << bit;
}

fn set_range(bitmap: *[class_bytes]u8, bounds: ByteRange) void {
    assert(bounds.low <= bounds.high);

    for (@as(usize, bounds.low)..@as(usize, bounds.high) + 1) |byte| {
        set_bit(bitmap, @intCast(byte));
    }

    assert(is_member(bitmap, bounds.high));
}

fn bit_set(words: []u64, index: u32) void {
    assert(index < std.math.maxInt(u32));

    const slot = index >> word_shift;

    assert(slot < words.len);

    words[slot] |= @as(u64, 1) << @intCast(index & word_mask);
}

fn bit_test(words: []const u64, index: u32) bool {
    assert(index < std.math.maxInt(u32));

    const slot = index >> word_shift;

    assert(slot < words.len);

    return (words[slot] >> @intCast(index & word_mask)) & 1 == 1;
}

fn bit_enter(words: []u64, tokens: []const Token, index: u32) void {
    assert(index <= tokens.len);
    assert(words.len <= std.math.maxInt(u32));

    var position = index;

    bit_set(words, position);

    for (0..tokens.len + 1) |_| {
        if (position >= tokens.len) break;
        if (tokens[position] != .segment_star) break;

        position += 1;
        bit_set(words, position);
    }

    assert(position <= tokens.len);
}

fn bits_close(words: []u64, tokens: []const Token) void {
    assert(words.len <= std.math.maxInt(u32));
    assert(tokens.len <= std.math.maxInt(u32));

    for (0..tokens.len) |index| {
        if (!bit_test(words, @intCast(index))) continue;
        if (!tokens[index].skippable()) continue;

        bit_enter(words, tokens, @intCast(index + 1));
    }
}

fn bits_empty(words: []const u64) bool {
    assert(words.len <= std.math.maxInt(u32));

    for (words) |word| {
        if (word != 0) return false;
    }

    return true;
}

fn words_for(token_count_max: u32) u32 {
    assert(token_count_max > 0);

    const bits = token_count_max + 2;
    const words = @max(1, @divCeil(bits, bits_per_word));

    assert(@as(u64, words) * bits_per_word >= bits);

    return words;
}

const std = @import("std");
const assert = std.debug.assert;
const Context = @import("context.zig").Context;
const Failure = @import("engine.zig").Failure;
const Lines = @import("text.zig").Lines;
const Shape = @import("shape.zig").Shape;
const trim = @import("text.zig").trim;

const Number = struct {
    base: u8,
    digits: []const u8,
    float: bool,
    suffix: []const u8,

    fn of(text: []const u8) Number {
        assert(text.len > 0);
        assert(std.ascii.isDigit(text[0]));

        const base: u8 = if (std.mem.startsWith(u8, text, "0x"))
            16
        else if (std.mem.startsWith(u8, text, "0o"))
            8
        else if (std.mem.startsWith(u8, text, "0b"))
            2
        else
            10;

        const first: u32 = if (base == 10) 0 else 2;
        const whole = digits_end(text, first, base);
        var end = whole;

        if (base == 10) {
            const dotted = end < text.len and text[end] == '.';
            if (dotted) end = digits_end(text, end + 1, 10);

            const scaled = end < text.len and (text[end] | 0x20) == 'e';
            if (scaled) end = exponent_end(text, end);
        }

        return .{
            .base = base,
            .digits = text[first..whole],
            .float = end > whole,
            .suffix = text[end..],
        };
    }

    fn fits(number: *const Number) bool {
        var value: u256 = 0;

        assert(number.base > 0);

        return for (number.digits) |byte| {
            if (byte == '_') continue;

            const digit = switch (byte) {
                '0'...'9' => byte - '0',
                else => (byte | 0x20) - 'a' + 10,
            };

            value = value * number.base + digit;
            if (value > std.math.maxInt(u128)) break false;
        } else true;
    }
};

const suffixes_float = [_][]const u8{ "f128", "f16", "f32", "f64" };

const suffixes_integer = [_][]const u8{
    "i128",
    "i16",
    "i32",
    "i64",
    "i8",
    "isize",
    "u128",
    "u16",
    "u32",
    "u64",
    "u8",
    "usize",
};

fn digits_end(text: []const u8, first: u32, base: u8) u32 {
    assert(base >= 2);
    assert(first <= text.len);

    const end = for (text[first..], first..) |byte, at| {
        const digit = switch (byte) {
            '0'...'9', '_' => true,
            'A'...'F', 'a'...'f' => base == 16,
            else => false,
        };

        if (!digit) break at;
    } else text.len;

    assert(end >= first);

    return @intCast(end);
}

fn exponent_end(text: []const u8, first: u32) u32 {
    assert(first < text.len);

    const after = first + 1;
    if (after == text.len) return after;

    const signed = text[after] == '+' or text[after] == '-';

    return digits_end(text, after + @intFromBool(signed), 10);
}

fn is_continued(text: []const u8) bool {
    assert(text.len > 0);

    var lines: Lines = .init(text);
    var previous = lines.next() orelse return true;

    return for (0..text.len) |_| {
        const line = lines.next() orelse break true;
        if (!std.mem.endsWith(u8, previous, "\\")) break false;

        previous = line;
    } else true;
}

pub fn is_continued_string(text: []const u8) bool {
    if (!std.mem.startsWith(u8, text, "\"")) return false;

    return is_continued(text);
}

pub fn is_interpreted(text: []const u8) bool {
    assert(text.len > 0);

    if (!std.ascii.isDigit(text[0])) return switch (text[text.len - 1]) {
        '"', '#', '\'' => true,
        else => std.mem.eql(u8, text, "false") or std.mem.eql(u8, text, "true"),
    };

    const number: Number = .of(text);
    const float = number.float or std.mem.startsWith(u8, number.suffix, "f");
    const readable = float or number.fits();
    if (!readable) return false;
    if (number.suffix.len == 0) return true;
    if (!float) return is_one_of(number.suffix, &suffixes_integer);

    return number.base == 10 and is_one_of(number.suffix, &suffixes_float);
}

pub fn is_leaf(context: *const Context, node: u32) bool {
    assert(node < context.unit.nodes.len);

    const held = context.unit.nodes[node];
    const leaf = held.kind == .expr_lit or held.kind == .expr_path;
    if (!leaf) return false;
    if (held.token_end - held.token_start != 1) return false;

    return !context.unit.has_attributes(node);
}

fn is_one_of(text: []const u8, names: []const []const u8) bool {
    assert(names.len > 0);
    assert(text.len > 0);

    return for (names) |name| {
        if (std.mem.eql(u8, text, name)) break true;
    } else false;
}

fn is_raw_string(text: []const u8) bool {
    assert(text.len > 0);

    if (std.mem.startsWith(u8, text, "r\"")) return true;
    return std.mem.startsWith(u8, text, "r#");
}

pub fn rewrite(context: *const Context, node: u32, shape: Shape) Failure![]const u8 {
    assert(node < context.unit.nodes.len);
    assert(shape.valid());

    const text = context.text(node);

    if (context.kind(node) == .expr_path) {
        assert(context.unit.nodes[node].token_end - context.unit.nodes[node].token_start == 1);

        return context.fit(text, shape);
    }

    const first = context.unit.code_first(node);

    if (context.unit.raw[first] == .minus) {
        const token = context.unit.token_text(context.unit.last(node));
        const width = try shape.offset_left(1);

        return context.joined(&.{ "-", try text_rewrite(context, token, width) });
    }

    return text_rewrite(context, text, shape);
}

fn text_rewrite(context: *const Context, text: []const u8, shape: Shape) Failure![]const u8 {
    assert(text.len > 0);
    assert(shape.valid());

    if (is_continued_string(text)) return text;
    if (context.is_fit(text, shape)) return text;

    return if (is_raw_string(text)) trim(text) else error.Unfit;
}

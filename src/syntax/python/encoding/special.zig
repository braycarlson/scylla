const std = @import("std");
const assert = std.debug.assert;
const escape = @import("../escape.zig");
const unicode = @import("../../../text.zig").unicode;
const writer = @import("writer.zig");
const Buffer = @import("../../../stdx.zig").bounded.Buffer;
const PythonVersion = @import("../stdlib.zig").PythonVersion;
const Sink = writer.Sink;

pub const Special = enum(u8) {
    idna,
    raw_unicode_escape,
    unicode_escape,
    utf_7,

    pub fn decode(
        special: Special,
        buffer: *Buffer,
        version: PythonVersion,
    ) writer.DecodeError!void {
        assert(buffer.count() <= buffer.capacity());

        const context: Context = .{ .special = special, .version = version };

        try writer.decode_in_place(buffer, context, decode_into);

        assert(buffer.count() <= buffer.capacity());
    }

    pub fn encode(special: Special, buffer: *Buffer) writer.EncodeError!void {
        assert(buffer.count() <= buffer.capacity());

        try writer.encode_in_place(buffer, special, encode_into);

        assert(buffer.count() <= buffer.capacity());
    }

    pub fn undefined_at(special: Special, source: []const u8, version: PythonVersion) ?u32 {
        assert(source.len <= std.math.maxInt(u32));

        var sink: Sink = .{ .buffer = &.{}, .measuring = true };
        const context: Context = .{ .special = special, .version = version };
        const failed = decode_into(context, source, &sink);

        if (failed) |offset| assert(offset < source.len);

        return failed;
    }
};

const Context = struct {
    special: Special,
    version: PythonVersion,
};

const ShiftState = struct {
    bits: u32 = 0,
    count: u6 = 0,
    digits: u32 = 0,
    high: u16 = 0,
};

const hex_digits = "0123456789abcdef";
const idna_label_max: u32 = 63;
const idna_raw_label_max: u32 = 1024;
const puny_base: u32 = 36;
const puny_bias_max: u32 = 256;
const puny_damp: u32 = 700;
const puny_delta_max: u32 = 0x110000 * idna_label_max;
const puny_initial_bias: u32 = 72;
const puny_n_initial: u32 = 128;
const puny_skew: u32 = 38;
const puny_tmax: u32 = 26;
const puny_tmin: u32 = 1;
const utf7_base64 = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";

fn decode_into(context: Context, source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));
    assert(sink.write == 0);

    const failure = switch (context.special) {
        .idna => decode_idna(source, sink),
        .raw_unicode_escape => decode_raw_unicode_escape(source, sink),
        .unicode_escape => decode_unicode_escape(source, context.version, sink),
        .utf_7 => decode_utf_7(source, sink),
    };

    if (failure) |offset| assert(offset <= source.len);

    return failure;
}

fn encode_into(special: Special, text: []const u8, sink: *Sink) bool {
    assert(text.len <= std.math.maxInt(u32));
    assert(sink.write == 0);

    const ok = switch (special) {
        .idna => encode_idna(text, sink),
        .raw_unicode_escape => encode_raw_unicode_escape(text, sink),
        .unicode_escape => encode_unicode_escape(text, sink),
        .utf_7 => encode_utf_7(text, sink),
    };

    if (ok) assert(sink.measuring or sink.write <= sink.buffer.len);

    return ok;
}

fn decode_utf_7(source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    var index: u32 = 0;

    while (index < source.len) {
        const byte = source[index];

        if (byte >= 0x80) return index;

        if (byte != '+') {
            index += 1;
            sink.advance(1);
            sink.emit_byte(byte);

            continue;
        }

        const start = index;

        index += 1;

        if (index >= source.len) {
            sink.advance(1);

            return null;
        }

        if (source[index] == '-') {
            index += 1;
            sink.advance(2);
            sink.emit_byte('+');

            continue;
        }

        if (!decode_utf_7_shift(source, &index, sink)) return start;
    }

    assert(index == source.len);

    return null;
}

fn decode_utf_7_shift(source: []const u8, index: *u32, sink: *Sink) bool {
    assert(index.* <= source.len);
    assert(index.* > 0);

    var state: ShiftState = .{};

    while (index.* < source.len) {
        const byte = source[index.*];

        if (base64_value(byte)) |value| {
            index.* += 1;
            sink.advance(1);
            state.digits += 1;
            state.bits = (state.bits << 6) | value;
            state.count += 6;

            if (state.count >= 16) {
                state.count -= 16;

                const shift: u5 = @intCast(state.count);
                const unit: u16 = @truncate(state.bits >> shift);
                if (!utf7_emit_unit(&state, unit, sink)) return false;
            }

            continue;
        }

        if (byte >= 0x80) return false;
        if (state.digits == 0) return false;

        if (byte == '-') {
            index.* += 1;
            sink.advance(2);
        } else {
            sink.advance(1);
        }

        return utf7_shift_closed(&state);
    }

    sink.advance(1);

    return utf7_shift_closed(&state);
}

fn utf7_emit_unit(state: *ShiftState, unit: u16, sink: *Sink) bool {
    assert(state.digits > 0);
    assert(state.count < 16);

    if ((state.high != 0) != ((unit & 0xfc00) == 0xdc00)) return false;

    if (state.high != 0) {
        assert((state.high & 0xfc00) == 0xd800);

        const high_part: u21 = @as(u21, state.high - 0xd800) << 10;
        const low_part: u21 = unit - 0xdc00;
        const scalar: u21 = 0x10000 + high_part + low_part;

        state.high = 0;

        return sink.emit(scalar);
    }

    if ((unit & 0xfc00) == 0xd800) {
        state.high = unit;

        return true;
    }

    return sink.emit(unit);
}

fn utf7_shift_closed(state: *const ShiftState) bool {
    assert(state.count < 16);

    if (state.high != 0) return false;
    if (state.count >= 6) return false;

    const shift: u5 = @intCast(state.count);

    assert(shift < 6);

    const mask = (@as(u32, 1) << shift) - 1;
    return (state.bits & mask) == 0;
}

fn base64_value(byte: u8) ?u6 {
    if (byte < '+') return null;
    if (byte > 'z') return null;

    const value: u6 = switch (byte) {
        'A'...'Z' => @intCast(byte - 'A'),
        'a'...'z' => @intCast(byte - 'a' + 26),
        '0'...'9' => @intCast(byte - '0' + 52),
        '+' => 62,
        '/' => 63,
        else => return null,
    };

    assert(utf7_base64[value] == byte);

    return value;
}

fn encode_utf_7(text: []const u8, sink: *Sink) bool {
    assert(text.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    while (offset < text.len) {
        const scalar = unicode.decode(text, offset) orelse return false;

        offset += scalar.width;
        sink.advance(scalar.width);

        if (scalar.value == '+') {
            sink.emit_byte('+');
            sink.emit_byte('-');

            continue;
        }

        if (scalar.value < 0x80) {
            sink.emit_byte(@intCast(scalar.value));

            continue;
        }

        utf7_encode_scalar(scalar.value, sink);
    }

    assert(offset == text.len);

    return true;
}

fn utf7_encode_scalar(scalar: u21, sink: *Sink) void {
    assert(scalar >= 0x80);
    assert(scalar <= 0x10ffff);

    sink.emit_byte('+');

    var units: [2]u16 = undefined;
    var unit_count: usize = 1;

    if (scalar <= 0xffff) {
        units[0] = @intCast(scalar);
    } else {
        const shifted = scalar - 0x10000;

        units[0] = @intCast(0xd800 + (shifted >> 10));
        units[1] = @intCast(0xdc00 + (shifted & 0x3ff));
        unit_count = 2;
    }

    var bits: u32 = 0;
    var count: u6 = 0;

    for (units[0..unit_count]) |unit| {
        bits = (bits << 16) | unit;
        count += 16;

        while (count >= 6) {
            count -= 6;

            const shift: u5 = @intCast(count);

            sink.emit_byte(utf7_base64[(bits >> shift) & 0x3f]);
        }
    }

    if (count > 0) {
        const padded: u5 = @intCast(6 - count);

        sink.emit_byte(utf7_base64[(bits << padded) & 0x3f]);
    }

    sink.emit_byte('-');
}

fn decode_unicode_escape(source: []const u8, version: PythonVersion, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    var index: u32 = 0;

    while (index < source.len) {
        const byte = source[index];

        if (byte != '\\') {
            if (!sink.emit_step(byte, 1)) return index;

            index += 1;

            continue;
        }

        const start = index;

        if (!decode_escape_step(source, &index, version, sink)) return start;
    }

    assert(index == source.len);

    return null;
}

fn decode_escape_step(
    source: []const u8,
    index: *u32,
    version: PythonVersion,
    sink: *Sink,
) bool {
    assert(index.* < source.len);
    assert(source[index.*] == '\\');

    const start = index.*;

    index.* += 1;

    if (index.* >= source.len) return false;

    const kind = source[index.*];

    index.* += 1;

    switch (kind) {
        '\n' => {
            sink.advance(2);

            return true;
        },
        '\\', '\'', '"' => return sink.emit_step(kind, 2),
        'a' => return sink.emit_step(0x07, 2),
        'b' => return sink.emit_step(0x08, 2),
        'f' => return sink.emit_step(0x0c, 2),
        'n' => return sink.emit_step('\n', 2),
        'r' => return sink.emit_step('\r', 2),
        't' => return sink.emit_step('\t', 2),
        'v' => return sink.emit_step(0x0b, 2),
        '0'...'7' => return decode_octal(source, start, index, kind, sink),
        'x' => return decode_hex_escape(source, index, .{ .digits = 2, .start = start }, sink),
        'u' => return decode_hex_escape(source, index, .{ .digits = 4, .start = start }, sink),
        'U' => return decode_hex_escape(source, index, .{ .digits = 8, .start = start }, sink),
        'N' => return decode_named_escape(source, start, index, version, sink),
        else => {
            sink.advance(2);

            return sink.emit('\\') and sink.emit(kind);
        },
    }
}

fn decode_octal(source: []const u8, start: u32, index: *u32, first: u8, sink: *Sink) bool {
    assert(first >= '0');
    assert(first <= '7');
    assert(index.* > start);
    assert(index.* <= source.len);

    var value: u21 = first - '0';

    for (0..2) |_| {
        if (index.* >= source.len) break;

        const digit = source[index.*];
        if (digit < '0') break;
        if (digit > '7') break;

        value = (value << 3) | (digit - '0');
        index.* += 1;
    }

    return sink.emit_step(value, index.* - start);
}

fn decode_hex_escape(
    source: []const u8,
    index: *u32,
    bounds: struct { digits: u32, start: u32 },
    sink: *Sink,
) bool {
    assert(bounds.digits == 2 or bounds.digits == 4 or bounds.digits == 8);
    assert(index.* > bounds.start);

    if (index.* + bounds.digits > source.len) return false;

    var value: u32 = 0;

    for (0..bounds.digits) |_| {
        const nibble = std.fmt.charToDigit(source[index.*], 16) catch |err| switch (err) {
            error.InvalidCharacter => return false,
        };

        value = (value << 4) | nibble;
        index.* += 1;
    }

    if (value > 0x10ffff) return false;
    return sink.emit_step(@intCast(value), index.* - bounds.start);
}

fn decode_named_escape(
    source: []const u8,
    start: u32,
    index: *u32,
    version: PythonVersion,
    sink: *Sink,
) bool {
    assert(index.* > start);
    assert(index.* <= source.len);

    if (index.* >= source.len) return false;
    if (source[index.*] != '{') return false;

    index.* += 1;

    const name_start = index.*;
    const close = std.mem.findScalarPos(u8, source, name_start, '}') orelse return false;
    const name = source[name_start..close];

    index.* = @intCast(close + 1);

    const point = escape.code_point_of_for(name, version) orelse return false;

    return sink.emit_step(point, index.* - start);
}

fn decode_raw_unicode_escape(source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    var index: u32 = 0;

    while (index < source.len) {
        if (source[index] != '\\') {
            if (!sink.emit_step(source[index], 1)) return index;

            index += 1;

            continue;
        }

        const start = index;

        while (index < source.len) : (index += 1) {
            if (source[index] != '\\') break;
        }

        const slashes = index - start;
        const has_unicode = index < source.len and (source[index] == 'u' or source[index] == 'U');
        const unescaped_unicode = (slashes & 1) == 1 and has_unicode;

        if (unescaped_unicode) {
            const kind = source[index];
            const digits: u32 = if (kind == 'u') 4 else 8;

            for (0..slashes - 1) |_| {
                sink.advance(1);
                sink.emit_byte('\\');
            }

            const esc_start = index - 1;

            index += 1;

            if (!decode_hex_escape(
                source,
                &index,
                .{ .digits = digits, .start = esc_start },
                sink,
            )) {
                assert(esc_start < source.len);

                return esc_start;
            }

            continue;
        }

        for (0..slashes) |_| {
            sink.advance(1);
            sink.emit_byte('\\');
        }
    }

    assert(index == source.len);

    return null;
}

fn encode_unicode_escape(text: []const u8, sink: *Sink) bool {
    assert(text.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    while (offset < text.len) {
        const scalar = unicode.decode(text, offset) orelse return false;

        offset += scalar.width;
        sink.advance(scalar.width);

        switch (scalar.value) {
            '\\' => emit_ascii(sink, "\\\\"),
            '\t' => emit_ascii(sink, "\\t"),
            '\n' => emit_ascii(sink, "\\n"),
            '\r' => emit_ascii(sink, "\\r"),
            0x20...0x5b, 0x5d...0x7e => sink.emit_byte(@intCast(scalar.value)),
            else => emit_hex_escape(sink, scalar.value),
        }
    }

    assert(offset == text.len);

    return true;
}

fn encode_raw_unicode_escape(text: []const u8, sink: *Sink) bool {
    assert(text.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    while (offset < text.len) {
        const scalar = unicode.decode(text, offset) orelse return false;

        offset += scalar.width;
        sink.advance(scalar.width);

        if (scalar.value <= 0xff) {
            sink.emit_byte(@intCast(scalar.value));

            continue;
        }

        emit_hex_escape(sink, scalar.value);
    }

    assert(offset == text.len);

    return true;
}

fn emit_ascii(sink: *Sink, bytes: []const u8) void {
    assert(bytes.len > 0);
    assert(bytes[0] < 0x80);

    for (bytes) |byte| sink.emit_byte(byte);
}

fn emit_hex_escape(sink: *Sink, scalar: u21) void {
    assert(scalar <= 0x10ffff);

    const prefix: u8 = if (scalar <= 0xff) 'x' else if (scalar <= 0xffff) 'u' else 'U';
    const digits: u5 = if (scalar <= 0xff) 2 else if (scalar <= 0xffff) 4 else 8;

    assert(digits <= 8);

    sink.emit_byte('\\');
    sink.emit_byte(prefix);

    var shift: u5 = digits * 4;

    for (0..digits) |_| {
        shift -= 4;
        sink.emit_byte(hex_digits[@intCast((scalar >> shift) & 0xf)]);
    }

    assert(shift == 0);
}

fn decode_idna(source: []const u8, sink: *Sink) ?u32 {
    assert(source.len <= std.math.maxInt(u32));

    for (source, 0..) |byte, position| {
        if (byte >= 0x80) return @intCast(position);
    }

    if (!contains_ace_prefix(source)) {
        for (source) |byte| {
            sink.advance(1);
            sink.emit_byte(byte);
        }

        return null;
    }

    var start: u32 = 0;

    while (start < source.len) {
        const dot = std.mem.findScalarPos(u8, source, start, '.') orelse source.len;
        const label = source[start..dot];

        if (!decode_idna_label(label, sink)) return start;

        start = @intCast(dot);

        if (start < source.len) {
            sink.advance(1);
            sink.emit_byte('.');
            start += 1;
        }
    }

    assert(start == source.len);

    return null;
}

fn decode_idna_label(label: []const u8, sink: *Sink) bool {
    assert(label.len <= std.math.maxInt(u32));
    assert(std.mem.findScalar(u8, label, '.') == null);

    if (label.len > idna_raw_label_max) return false;

    const has_ace = label.len >= 4 and std.ascii.eqlIgnoreCase(label[0..4], "xn--");

    if (!has_ace) {
        for (label) |byte| {
            sink.advance(1);
            sink.emit_byte(byte);
        }

        return true;
    }

    if (label.len > idna_label_max) return false;

    var decoded: [idna_label_max]u21 = undefined;
    const count = punycode_decode(label[4..], &decoded) orelse return false;
    var reencoded: [idna_label_max]u8 = undefined;
    const re_length = punycode_encode(decoded[0..count], &reencoded) orelse return false;

    if (!std.ascii.eqlIgnoreCase(label[4..], reencoded[0..re_length])) return false;

    sink.advance(@intCast(label.len));

    for (decoded[0..count]) |scalar| {
        if (!sink.emit(scalar)) return false;
    }

    return true;
}

fn contains_ace_prefix(source: []const u8) bool {
    assert(source.len <= std.math.maxInt(u32));

    if (source.len < 4) return false;

    for (0..source.len - 3) |index| {
        if (std.ascii.eqlIgnoreCase(source[index..][0..4], "xn--")) return true;
    }

    return false;
}

fn punycode_decode(input: []const u8, out: *[idna_label_max]u21) ?usize {
    assert(input.len <= idna_label_max);
    assert(out.len == idna_label_max);

    var length: usize = 0;
    var position: usize = 0;

    if (std.mem.findScalarLast(u8, input, '-')) |delim| {
        if (delim > out.len) return null;

        for (input[0..delim]) |byte| {
            if (byte >= 0x80) return null;

            out[length] = byte;
            length += 1;
        }

        position = delim + 1;
    }

    var code_point: u32 = puny_n_initial;
    var i: u32 = 0;
    var bias: u32 = puny_initial_bias;

    while (position < input.len) {
        if (length >= out.len) return null;

        const i_old = i;

        const i_next = punycode_step(input, &position, .{
            .bias = bias,
            .start_i = i,
        }) orelse return null;

        const length_next: u32 = @intCast(length + 1);

        i = i_next;

        if (@divFloor(i, length_next) > 0x10ffff - code_point) return null;

        bias = punycode_adapt(.{ .delta_in = i - i_old, .points = length_next }, i_old == 0);
        code_point += @divFloor(i, length_next);
        i %= length_next;

        if (writer.is_surrogate(@intCast(code_point))) return null;

        std.mem.copyBackwards(u21, out[i + 1 .. length + 1], out[i..length]);
        out[i] = @intCast(code_point);
        length += 1;
        i += 1;
    }

    assert(length <= out.len);

    return length;
}

fn punycode_step(
    input: []const u8,
    position: *usize,
    options: struct { bias: u32, start_i: u32 },
) ?u32 {
    assert(position.* <= input.len);
    assert(input.len <= idna_label_max);
    assert(options.start_i <= idna_label_max);
    assert(options.bias < puny_bias_max);

    var insertion = options.start_i;
    var weight: u32 = 1;
    var digit_base: u32 = puny_base;

    for (0..32) |_| {
        if (position.* >= input.len) return null;

        const digit = punycode_digit(input[position.*]) orelse return null;

        position.* += 1;

        if (digit > @divFloor(std.math.maxInt(u32) - insertion, weight)) return null;

        insertion += digit * weight;

        const threshold: u32 = if (digit_base <= options.bias)
            puny_tmin
        else if (digit_base >= options.bias + puny_tmax)
            puny_tmax
        else
            digit_base - options.bias;

        if (digit < threshold) {
            assert(insertion >= options.start_i);

            return insertion;
        }

        if (weight > @divFloor(std.math.maxInt(u32), puny_base - threshold)) return null;

        weight *= puny_base - threshold;
        digit_base += puny_base;
    }

    return null;
}

fn punycode_encode(scalars: []const u21, out: *[idna_label_max]u8) ?usize {
    assert(scalars.len <= idna_label_max);

    var length: usize = 0;

    for (scalars) |scalar| {
        if (scalar >= 0x80) continue;
        if (length >= out.len) return null;

        out[length] = std.ascii.toLower(@intCast(scalar));
        length += 1;
    }

    const basic: u32 = @intCast(length);
    var handled: u32 = basic;

    if (basic > 0) {
        if (length >= out.len) return null;

        out[length] = '-';
        length += 1;
    }

    var code_point: u32 = puny_n_initial;
    var delta: u32 = 0;
    var bias: u32 = puny_initial_bias;

    while (handled < scalars.len) {
        var scalar_min: u32 = std.math.maxInt(u32);

        for (scalars) |scalar| {
            if (scalar >= code_point) {
                if (scalar < scalar_min) scalar_min = scalar;
            }
        }

        if (scalar_min - code_point > @divFloor(std.math.maxInt(u32) - delta, handled + 1)) {
            return null;
        }

        delta += (scalar_min - code_point) * (handled + 1);
        code_point = scalar_min;

        for (scalars) |scalar| {
            if (scalar < code_point) {
                delta += 1;

                continue;
            }

            if (scalar != code_point) continue;

            if (!punycode_emit_delta(.{ .bias = bias, .delta = delta }, out, &length)) return null;

            bias = punycode_adapt(.{ .delta_in = delta, .points = handled + 1 }, handled == basic);
            delta = 0;
            handled += 1;
        }

        delta += 1;
        code_point += 1;
    }

    assert(length <= out.len);

    return length;
}

fn punycode_emit_delta(
    options: struct { bias: u32, delta: u32 },
    out: *[idna_label_max]u8,
    length: *usize,
) bool {
    assert(length.* <= out.len);
    assert(options.delta <= puny_delta_max);
    assert(options.bias < puny_bias_max);

    var quotient = options.delta;
    var digit_base: u32 = puny_base;

    for (0..32) |_| {
        const threshold: u32 = if (digit_base <= options.bias)
            puny_tmin
        else if (digit_base >= options.bias + puny_tmax)
            puny_tmax
        else
            digit_base - options.bias;

        if (length.* >= out.len) return false;

        if (quotient < threshold) {
            out[length.*] = punycode_char(quotient);
            length.* += 1;

            assert(length.* <= out.len);

            return true;
        }

        const span = puny_base - threshold;

        out[length.*] = punycode_char(threshold + (quotient - threshold) % span);
        length.* += 1;
        quotient = @divFloor(quotient - threshold, span);
        digit_base += puny_base;
    }

    return false;
}

fn punycode_adapt(options: struct { delta_in: u32, points: u32 }, first: bool) u32 {
    assert(options.delta_in <= puny_delta_max);
    assert(options.points > 0);

    var delta = if (first) @divFloor(options.delta_in, puny_damp) else options.delta_in / 2;

    delta += @divFloor(delta, options.points);

    var digit_base: u32 = 0;
    const limit = ((puny_base - puny_tmin) * puny_tmax) / 2;

    while (delta > limit) {
        delta = @divFloor(delta, puny_base - puny_tmin);
        digit_base += puny_base;
    }

    assert(delta <= limit);

    const adapted = digit_base + @divFloor((puny_base - puny_tmin + 1) * delta, delta + puny_skew);

    assert(adapted < puny_bias_max);

    return adapted;
}

fn punycode_digit(byte: u8) ?u32 {
    const digit: u32 = switch (byte) {
        'a'...'z' => byte - 'a',
        'A'...'Z' => byte - 'A',
        '0'...'9' => byte - '0' + 26,
        else => return null,
    };

    assert(digit < puny_base);

    return digit;
}

fn punycode_char(digit: u32) u8 {
    assert(digit < puny_base);

    const byte: u8 = if (digit < 26) @intCast('a' + digit) else @intCast('0' + (digit - 26));

    assert(punycode_digit(byte) == digit);

    return byte;
}

fn encode_idna(text: []const u8, sink: *Sink) bool {
    assert(text.len <= std.math.maxInt(u32));

    var offset: u32 = 0;

    while (offset < text.len) {
        const scalar = unicode.decode(text, offset) orelse return false;

        offset += scalar.width;
        sink.advance(scalar.width);

        if (scalar.value >= 0x80) return false;

        sink.emit_byte(@intCast(scalar.value));
    }

    assert(offset == text.len);

    return true;
}

test "special codecs decode and reject inputs as CPython 3.14 does" {
    var storage: [256]u8 = undefined;
    var buffer: Buffer = .init_storage(&storage);

    try buffer.push("x = '+AC0-' '+-' '+2D3eAA-'");
    try Special.utf_7.decode(&buffer, .py314);
    try std.testing.expectEqualStrings("x = '-' '+' '\u{1f600}'", buffer.const_slice());

    buffer.clear();
    try buffer.push("x = a + b");
    try std.testing.expectError(error.ByteUndefined, Special.utf_7.decode(&buffer, .py314));

    buffer.clear();
    try buffer.push("x = '+invalid'");
    try std.testing.expectError(error.ByteUndefined, Special.utf_7.decode(&buffer, .py314));

    buffer.clear();
    try buffer.push("x = '\\u0061\\x62\\N{LATIN SMALL LETTER C}\xe9'");
    try Special.unicode_escape.decode(&buffer, .py314);
    try std.testing.expectEqualStrings("x = 'abc\u{e9}'", buffer.const_slice());

    buffer.clear();
    try buffer.push("x = '\\u0061\\x62\\\\u0063\\\\\\u0064'");
    try Special.raw_unicode_escape.decode(&buffer, .py314);
    try std.testing.expectEqualStrings("x = 'a\\x62\\\\u0063\\\\d'", buffer.const_slice());

    buffer.clear();
    try buffer.push("x = 'a.xn--bcher-kva.'");
    try Special.idna.decode(&buffer, .py314);
    try std.testing.expectEqualStrings("x = 'a.b\u{fc}cher.'", buffer.const_slice());

    buffer.clear();
    try buffer.push("x = '\x80'");
    try std.testing.expectError(error.ByteUndefined, Special.idna.decode(&buffer, .py314));
}

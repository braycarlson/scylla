const std = @import("std");
const assert = std.debug.assert;
const ArrayType = @import("../../stdx.zig").bounded.ArrayType;
const PythonVersion = @import("stdlib.zig").PythonVersion;
const Span = @import("../../stdx.zig").bounded.Span;
const escape = @import("escape.zig");
const scan = @import("../../text.zig").scan;
pub const Buffer = ArrayType(u8);
const FormatFields = ArrayType(FormatField);
pub const Origins = ArrayType(u32);
const PercentFields = ArrayType(PercentField);

const FieldName = union(enum) {
    auto,
    keyword: Span,
    positional: u32,
};

const FormatField = struct {
    conversion: u8,
    name: FieldName,
    span: Span,
    specification: Span,
};

pub const Number = union(enum) {
    complex,
    float,
    integer: u64,
    overflow,
};

pub const Outcome = union(enum) {
    complete,
    malformed: u32,
    overflow,
};

const PercentField = struct {
    conversion: u8,
    key: Span,
    precision_star: bool,
    span: Span,
    width_star: bool,
};

const Prefix = struct {
    bytes: bool = false,
    format: bool = false,
    raw: bool = false,
    template: bool = false,
    unicode: bool = false,
};

const Quote = struct {
    byte: u8,
    triple: bool,
};

pub const Shape = struct {
    content: Span,
    prefix: Prefix,
    quote: Quote,
};

const Escape = error{ Malformed, Truncated };
const Failure = error{ Malformed, Overflow, Truncated };

const FieldRead = struct {
    field: FormatField,
    next: u32,
};

pub const TranslatedPair = struct {
    content: []const u8,
    value: []const u8,
};

const CodePoint = struct {
    next: u32,
    value: u32,
};

const FieldLocation = struct {
    base: u32,
    start: u32,
};

const HexSpan = struct {
    offset: u32,
    width: u32,
};

const OriginPush = struct {
    base: u32,
    offset: u32,
    pushed: []const u8,
    read: []const u8,
};

const SpecRange = struct {
    base: u32,
    end: u32,
    start: u32,
};

pub const origin_escaped: u32 = std.math.maxInt(u32);
const field_count_max_default: u32 = 1 << 8;
const conversions = "diouxXeEfFgGcrsa%";
const octal_value_max: u32 = 0o777;
const octal_width_max: u32 = 3;
const prefix_length_max: u32 = 2;

pub fn shape_of(token: []const u8, offset: u32) ?Shape {
    assert(token.len <= std.math.maxInt(u32));
    assert(offset <= std.math.maxInt(u32) - token.len);

    const prefix_end = prefix_end_of(token) orelse return null;
    const quote = quote_of(token[prefix_end..]) orelse return null;
    const width: u32 = if (quote.triple) 3 else 1;
    const opening = prefix_end + width;

    assert(opening <= token.len);

    const closing: u32 = @intCast(token.len - width);
    if (closing < opening) return null;
    if (!std.mem.eql(u8, token[closing..], token[prefix_end..opening])) return null;

    return .{
        .content = .{ .offset = offset + opening, .length = closing - opening },
        .prefix = prefix_of(token),
        .quote = quote,
    };
}

pub fn prefix_of(token: []const u8) Prefix {
    assert(token.len <= std.math.maxInt(u32));

    var found: Prefix = .{};
    const end = prefix_end_of(token) orelse return found;

    assert(end <= prefix_length_max);

    for (token[0..end]) |byte| {
        const lower = std.ascii.toLower(byte);

        found.bytes = found.bytes or lower == 'b';
        found.format = found.format or lower == 'f';
        found.raw = found.raw or lower == 'r';
        found.template = found.template or lower == 't';
        found.unicode = found.unicode or lower == 'u';
    }

    if (found.template) assert(!found.bytes);
    if (found.unicode) assert(end == 1);

    return found;
}

pub fn decode(token: []const u8, out: *Buffer) Outcome {
    assert(token.len <= std.math.maxInt(u32));

    return decode_for(token, out, .py314);
}

pub fn decode_for(token: []const u8, out: *Buffer, version: PythonVersion) Outcome {
    assert(token.len <= std.math.maxInt(u32));

    const no_origins: ?*Origins = null;
    return decode_into(token, out, no_origins, version);
}

pub fn decode_traced(token: []const u8, out: *Buffer, origins: *Origins) Outcome {
    assert(out.count() == origins.count());
    assert(token.len <= std.math.maxInt(u32));

    return decode_traced_for(token, out, origins, .py314);
}

pub fn decode_traced_for(
    token: []const u8,
    out: *Buffer,
    origins: *Origins,
    version: PythonVersion,
) Outcome {
    assert(out.count() == origins.count());
    assert(token.len <= std.math.maxInt(u32));

    const outcome = decode_into(token, out, origins, version);

    if (outcome == .complete) assert(out.count() == origins.count());

    return outcome;
}

pub fn translated_equal(pair: *const TranslatedPair) bool {
    assert(pair.content.len <= std.math.maxInt(u32));
    assert(pair.value.len <= std.math.maxInt(u32));

    const content = pair.content;
    var offset: u32 = 0;

    for (pair.value) |byte| {
        if (offset == content.len) return false;

        const width = scan.line_break_width(content, offset);
        const read = if (width > 0) '\n' else content[offset];
        if (read != byte) return false;

        offset += @max(1, width);
    }

    assert(offset <= content.len);

    return offset == content.len;
}

pub fn number_of(text: []const u8) Number {
    assert(text.len > 0);
    assert(text.len <= std.math.maxInt(u32));

    if (std.ascii.toLower(text[text.len - 1]) == 'j') return .complex;

    const radix = radix_of(text);
    if (radix != 10) return integer_of(text[2..], radix);
    if (std.mem.findAny(u8, text, ".Ee") != null) return .float;
    return integer_of(text, 10);
}

fn percent_fields(template: []const u8, offset: u32, out: *PercentFields) Outcome {
    assert(template.len <= std.math.maxInt(u32));
    assert(offset <= std.math.maxInt(u32) - template.len);

    var index: u32 = 0;

    while (index < template.len) {
        if (template[index] != '%') {
            index += 1;

            continue;
        }

        if (byte_is(template, index + 1, '%')) {
            index += 2;

            continue;
        }

        index = percent_field(
            template,
            .{ .base = offset, .start = index },
            out,
        ) catch |err| switch (err) {
            error.Malformed => return .{ .malformed = offset + index },
            error.Truncated => return .overflow,
        };
    }

    assert(index == template.len);

    return .complete;
}

fn format_fields(template: []const u8, offset: u32, out: *FormatFields) Outcome {
    assert(template.len <= std.math.maxInt(u32));
    assert(offset <= std.math.maxInt(u32) - template.len);

    var index: u32 = 0;

    while (index < template.len) {
        const byte = template[index];

        if (byte == '}') {
            if (!byte_is(template, index + 1, '}')) return .{ .malformed = offset + index };

            index += 2;

            continue;
        }

        if (byte != '{') {
            index += 1;

            continue;
        }

        if (byte_is(template, index + 1, '{')) {
            index += 2;

            continue;
        }

        index = format_field(
            template,
            .{ .base = offset, .start = index },
            out,
        ) catch |err| switch (err) {
            error.Malformed => return .{ .malformed = offset + index },
            error.Overflow, error.Truncated => return .overflow,
        };
    }

    assert(index == template.len);

    return .complete;
}

fn byte_is(bytes: []const u8, index: u32, expected: u8) bool {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(index <= bytes.len);

    if (index == bytes.len) return false;
    return bytes[index] == expected;
}

fn buffer_push(out: *Buffer, bytes: []const u8) error{Truncated}!void {
    assert(bytes.len <= std.math.maxInt(u32));

    if (bytes.len > out.unused_capacity()) return error.Truncated;

    const before = out.count();

    out.push_slice(bytes);

    assert(out.count() == before + bytes.len);
}

fn prefix_end_of(token: []const u8) ?u32 {
    assert(token.len <= std.math.maxInt(u32));

    const window = token[0..@min(token.len, prefix_length_max + 1)];
    const end: u32 = @intCast(std.mem.findAny(u8, window, "\"'") orelse return null);
    const letters = token[0..end];

    assert(end <= prefix_length_max);
    assert(token[end] == '"' or token[end] == '\'');

    for (letters) |byte| {
        if (!is_prefix_letter(byte)) return null;
    }

    if (letters.len == 2) {
        const head = std.ascii.toLower(letters[0]);
        const tail = std.ascii.toLower(letters[1]);
        const head_raw = head == 'r' and std.mem.findScalar(u8, "bft", tail) != null;
        const tail_raw = tail == 'r' and std.mem.findScalar(u8, "bft", head) != null;
        const pairs = head_raw or tail_raw;
        if (!pairs) return null;
    }

    return end;
}

fn is_prefix_letter(byte: u8) bool {
    if (!std.ascii.isAlphabetic(byte)) return false;

    const result = std.mem.findScalar(u8, "BFRTUbfrtu", byte) != null;

    if (result) assert(std.ascii.isAlphabetic(byte));
    if (result) assert(byte != '"');

    return result;
}

fn quote_of(bytes: []const u8) ?Quote {
    if (bytes.len == 0) return null;

    const byte = bytes[0];
    const quoted = byte == '"' or byte == '\'';
    if (!quoted) return null;

    const triple = bytes.len >= 3 and bytes[1] == byte and bytes[2] == byte;

    if (triple) {
        if (bytes.len < 6) return null;
    }

    assert(byte == '"' or byte == '\'');
    if (triple) assert(bytes.len >= 6);

    return .{ .byte = byte, .triple = triple };
}

fn decode_into(
    token: []const u8,
    out: *Buffer,
    origins: ?*Origins,
    version: PythonVersion,
) Outcome {
    assert(token.len <= std.math.maxInt(u32));
    if (origins) |held| assert(held.count() == out.count());

    const shape = shape_of(token, 0) orelse return .{ .malformed = 0 };
    const content = shape.content.text(token);
    const base = shape.content.offset;

    assert(base >= 1);
    assert(content.len < token.len);

    var offset: u32 = 0;

    while (offset < content.len) {
        const written = out.count();

        const next = step_of(content, offset, shape.prefix, out, version) catch |err| switch (err) {
            error.Malformed => return .{ .malformed = base + offset },
            error.Truncated => return .overflow,
        };

        assert(next > offset);
        assert(out.count() >= written);

        if (origins) |held| {
            const traced = origins_push(held, &.{
                .base = base,
                .offset = offset,
                .pushed = out.const_slice()[written..],
                .read = content[offset..next],
            });

            traced catch |err| switch (err) {
                error.Truncated => return .overflow,
            };
        }

        offset = next;
    }

    assert(offset == content.len);

    return .complete;
}

fn origins_push(origins: *Origins, push: *const OriginPush) error{Truncated}!void {
    assert(push.pushed.len <= std.math.maxInt(u32));
    assert(push.read.len > 0);
    assert(push.offset < std.math.maxInt(u32));
    assert(push.base < std.math.maxInt(u32));

    const translated = push.read[0] == '\r';
    const kept = translated or std.mem.eql(u8, push.pushed, push.read);

    if (translated) assert(push.pushed.len == 1);

    if (push.pushed.len > origins.unused_capacity()) return error.Truncated;

    for (0..push.pushed.len) |index| {
        const origin = push.base + push.offset + @as(u32, @intCast(index));

        origins.push(if (kept) origin else origin_escaped);
    }
}

fn step_of(
    content: []const u8,
    offset: u32,
    prefix: Prefix,
    out: *Buffer,
    version: PythonVersion,
) Escape!u32 {
    assert(offset < content.len);
    assert(content.len <= std.math.maxInt(u32));

    const special = if (prefix.raw) "\r" else "\r\\";
    const found = std.mem.findAnyPos(u8, content, offset, special) orelse content.len;
    const end: u32 = @intCast(found);

    assert(end >= offset);
    assert(end <= content.len);

    if (end > offset) {
        try buffer_push(out, content[offset..end]);

        return end;
    }

    if (content[offset] == '\\') return escape_of(content, offset, prefix.bytes, out, version);

    try buffer_push(out, "\n");

    const next = offset + scan.line_break_width(content, offset);

    assert(next > offset);
    assert(next <= content.len);

    return next;
}

fn escape_of(
    content: []const u8,
    offset: u32,
    bytes: bool,
    out: *Buffer,
    version: PythonVersion,
) Escape!u32 {
    assert(offset < content.len);
    assert(content[offset] == '\\');

    if (offset + 1 == content.len) {
        try buffer_push(out, "\\");

        assert(offset + 1 == content.len);

        return offset + 1;
    }

    const byte = content[offset + 1];

    if (byte == '\n') {
        assert(offset + 2 <= content.len);

        return offset + 2;
    }

    if (byte == '\r') {
        assert(offset + 2 + @intFromBool(byte_is(content, offset + 2, '\n')) <= content.len);

        return offset + 2 + @intFromBool(byte_is(content, offset + 2, '\n'));
    }

    if (simple_escape_of(byte)) |mapped| {
        try buffer_push(out, &.{mapped});

        assert(offset + 2 <= content.len);

        return offset + 2;
    }

    if (is_octal_digit(byte)) return octal_escape(content, offset, bytes, out);
    if (byte == 'x') return hex_escape(content, .{ .offset = offset, .width = 2 }, bytes, out);

    if (!bytes) {
        if (byte == 'N') return named_escape(content, offset, out, version);
        if (byte == 'u') return hex_escape(content, .{ .offset = offset, .width = 4 }, bytes, out);
        if (byte == 'U') return hex_escape(content, .{ .offset = offset, .width = 8 }, bytes, out);
    }

    try buffer_push(out, content[offset..][0..2]);

    assert(offset + 2 <= content.len);

    return offset + 2;
}

fn simple_escape_of(byte: u8) ?u8 {
    if (!std.ascii.isPrint(byte)) return null;

    const result: ?u8 = switch (byte) {
        '"' => '"',
        '\'' => '\'',
        '\\' => '\\',
        'a' => 0x07,
        'b' => 0x08,
        'f' => 0x0C,
        'n' => '\n',
        'r' => '\r',
        't' => '\t',
        'v' => 0x0B,
        else => null,
    };

    if (result) |mapped| assert(mapped <= byte);
    if (result != null) assert(!is_octal_digit(byte));

    return result;
}

fn is_octal_digit(byte: u8) bool {
    if (byte < '0') return false;

    const result = byte >= '0' and byte <= '7';

    if (result) assert(std.ascii.isDigit(byte));
    if (result) assert(byte - '0' < 8);

    return result;
}

fn octal_escape(content: []const u8, offset: u32, bytes: bool, out: *Buffer) Escape!u32 {
    assert(offset + 1 < content.len);
    assert(is_octal_digit(content[offset + 1]));

    var value: u32 = 0;
    var read: u32 = 0;

    while (read < octal_width_max) : (read += 1) {
        const at = offset + 1 + read;
        if (at == content.len) break;
        if (!is_octal_digit(content[at])) break;

        value = value * 8 + (content[at] - '0');
    }

    assert(read >= 1);
    assert(value <= octal_value_max);

    const held = if (bytes) value & std.math.maxInt(u8) else value;

    assert(held <= value);

    return code_point_push(.{ .next = offset + 1 + read, .value = held }, bytes, out);
}

fn hex_escape(
    content: []const u8,
    hex: HexSpan,
    bytes: bool,
    out: *Buffer,
) Escape!u32 {
    assert(hex.offset + 1 < content.len);
    assert(hex.width == 2 or hex.width == 4 or hex.width == 8);

    if (content.len - hex.offset < 2 + hex.width) return error.Malformed;

    const end = hex.offset + 2 + hex.width;
    var value: u32 = 0;

    for (content[hex.offset + 2 .. end]) |byte| {
        const digit = std.fmt.charToDigit(byte, 16) catch return error.Malformed;

        value = value * 16 + digit;
    }

    return code_point_push(.{ .next = end, .value = value }, bytes, out);
}

fn named_escape(
    content: []const u8,
    offset: u32,
    out: *Buffer,
    version: PythonVersion,
) Escape!u32 {
    assert(offset + 1 < content.len);
    assert(content[offset + 1] == 'N');

    const open = offset + 2;
    if (!byte_is(content, open, '{')) return error.Malformed;

    const found = std.mem.findScalarPos(u8, content, open, '}') orelse return error.Malformed;
    const close: u32 = @intCast(found);
    const name = content[open + 1 .. close];
    const point = escape.code_point_of_for(name, version) orelse return error.Malformed;

    assert(close > open);

    return code_point_push(.{ .next = close + 1, .value = point }, false, out);
}

fn code_point_push(point: CodePoint, bytes: bool, out: *Buffer) Escape!u32 {
    assert(point.next >= 2);
    if (bytes) assert(point.value <= std.math.maxInt(u8));

    var encoded: [4]u8 = undefined;
    const length = code_point_encode(point.value, bytes, &encoded) orelse return error.Malformed;

    assert(length >= 1);
    assert(length <= encoded.len);

    try buffer_push(out, encoded[0..length]);

    return point.next;
}

fn code_point_encode(value: u32, bytes: bool, encoded: *[4]u8) ?u32 {
    if (bytes) assert(value <= std.math.maxInt(u8));

    const single = bytes or value < 0x80;

    if (single) {
        encoded[0] = @intCast(value);

        return 1;
    }

    if (value > 0x10FFFF) return null;

    const length = std.unicode.wtf8Encode(@intCast(value), encoded) catch unreachable;

    assert(length >= 2);
    assert(length <= 4);

    return length;
}

fn radix_of(text: []const u8) u8 {
    assert(text.len > 0);

    if (text.len < 2) return 10;
    if (text[0] != '0') return 10;

    const result: u8 = switch (text[1]) {
        'B', 'b' => 2,
        'O', 'o' => 8,
        'X', 'x' => 16,
        else => 10,
    };

    assert(result >= 2);
    assert(result <= 16);

    return result;
}

fn integer_of(text: []const u8, radix: u8) Number {
    assert(radix >= 2);
    assert(radix <= 16);
    assert(text.len <= std.math.maxInt(u32));

    var value: u64 = 0;
    var digits: u32 = 0;

    for (text) |byte| {
        if (byte == '_') continue;

        const digit = std.fmt.charToDigit(byte, radix) catch |err| switch (err) {
            error.InvalidCharacter => return .overflow,
        };

        const scaled = std.math.mul(u64, value, radix) catch |err| switch (err) {
            error.Overflow => return .overflow,
        };

        value = std.math.add(u64, scaled, digit) catch |err| switch (err) {
            error.Overflow => return .overflow,
        };

        digits += 1;
    }

    if (digits == 0) return .overflow;

    assert(digits <= text.len);

    return .{ .integer = value };
}

fn percent_field(template: []const u8, location: FieldLocation, out: *PercentFields) Escape!u32 {
    assert(location.start < template.len);
    assert(template[location.start] == '%');
    assert(location.base < std.math.maxInt(u32));

    const start = location.start;
    const offset = location.base;
    var index = start + 1;
    const key = percent_key(template, &index, offset) orelse return error.Malformed;

    while (index < template.len) : (index += 1) {
        if (std.mem.findScalar(u8, "# +-0", template[index]) == null) break;
    }

    const width_star = percent_width(template, &index);
    var precision_star = false;

    if (byte_is(template, index, '.')) {
        index += 1;
        precision_star = percent_width(template, &index);
    }

    while (index < template.len) : (index += 1) {
        if (std.mem.findScalar(u8, "Lhl", template[index]) == null) break;
    }

    if (index == template.len) return error.Malformed;

    const conversion = template[index];
    if (std.mem.findScalar(u8, conversions, conversion) == null) return error.Malformed;
    if (out.full()) return error.Truncated;

    out.push(.{
        .conversion = conversion,
        .key = key,
        .precision_star = precision_star,
        .span = .{ .offset = offset + start, .length = index + 1 - start },
        .width_star = width_star,
    });

    assert(index > start);

    return index + 1;
}

fn percent_key(template: []const u8, index: *u32, offset: u32) ?Span {
    assert(index.* >= 1);
    assert(index.* <= template.len);
    assert(offset < std.math.maxInt(u32));

    if (!byte_is(template, index.*, '(')) return Span.empty;

    const start = index.* + 1;
    var end = start;
    var depth: u32 = 1;

    while (end < template.len) : (end += 1) {
        if (template[end] == '(') depth += 1;
        if (template[end] == ')') depth -= 1;
        if (depth == 0) break;
    }

    if (depth > 0) return null;

    assert(template[end] == ')');

    index.* = end + 1;

    return .{ .offset = offset + start, .length = end - start };
}

fn percent_width(template: []const u8, index: *u32) bool {
    assert(template.len <= std.math.maxInt(u32));

    if (byte_is(template, index.*, '*')) {
        index.* += 1;

        return true;
    }

    while (index.* < template.len) : (index.* += 1) {
        if (!std.ascii.isDigit(template[index.*])) break;
    }

    assert(index.* <= template.len);

    return false;
}

fn format_field(template: []const u8, location: FieldLocation, out: *FormatFields) Failure!u32 {
    assert(template.len <= std.math.maxInt(u32));
    assert(location.start < std.math.maxInt(u32));
    assert(location.base < std.math.maxInt(u32));

    const start = location.start;
    const offset = location.base;
    const read = try field_of(template, location, true);
    const specification = read.field.specification;

    if (out.full()) return error.Truncated;

    out.push(read.field);

    if (specification.length == 0) return read.next;

    const base = specification.offset - offset;
    const end = base + specification.length;

    assert(start < base);
    assert(end < read.next);

    try specification_fields(template, .{ .base = offset, .end = end, .start = base }, out);

    return read.next;
}

fn format_field_nested(
    template: []const u8,
    location: FieldLocation,
    out: *FormatFields,
) Failure!u32 {
    assert(template.len <= std.math.maxInt(u32));
    assert(location.start < std.math.maxInt(u32));
    assert(location.base < std.math.maxInt(u32));

    const read = try field_of(template, location, false);

    assert(location.start < read.next);
    assert(read.next <= template.len);

    if (out.full()) return error.Truncated;

    out.push(read.field);

    return read.next;
}

fn field_of(template: []const u8, location: FieldLocation, nested: bool) Failure!FieldRead {
    assert(location.start < template.len);
    assert(template[location.start] == '{');
    assert(location.base < std.math.maxInt(u32));

    const start = location.start;
    const offset = location.base;
    var index = field_name_end(template, start + 1) orelse return error.Malformed;

    const name = field_name_of(
        template[start + 1 .. index],
        .{ .base = offset, .start = start + 1 },
    ) orelse return error.Overflow;

    var conversion: u8 = 0;

    if (byte_is(template, index, '!')) {
        if (index + 1 == template.len) return error.Malformed;

        const held = template[index + 1];
        if (std.mem.findScalar(u8, "ars", held) == null) return error.Malformed;

        conversion = held;
        index += 2;
    }

    var specification: Span = .empty;

    if (byte_is(template, index, ':')) {
        const opened = index + 1;

        index = specification_end(template, opened, nested) orelse return error.Malformed;
        specification = .{ .offset = offset + opened, .length = index - opened };
    }

    if (!byte_is(template, index, '}')) return error.Malformed;

    assert(start < index);

    return .{
        .field = .{
            .conversion = conversion,
            .name = name,
            .span = .{ .offset = offset + start, .length = index + 1 - start },
            .specification = specification,
        },
        .next = index + 1,
    };
}

fn specification_fields(
    template: []const u8,
    range: SpecRange,
    out: *FormatFields,
) Failure!void {
    assert(range.start <= range.end);
    assert(range.end <= template.len);
    assert(range.base < std.math.maxInt(u32));

    var index = range.start;

    while (index < range.end) {
        const byte = template[index];
        const brace = byte == '{' or byte == '}';
        const escaped = brace and byte_is(template, index + 1, byte);

        if (escaped) {
            index += 2;

            continue;
        }

        if (byte != '{') {
            index += 1;

            continue;
        }

        const next = try format_field_nested(
            template,
            .{ .base = range.base, .start = index },
            out,
        );

        assert(next > index);

        index = next;
    }
}

fn field_name_end(template: []const u8, start: u32) ?u32 {
    assert(start >= 1);
    assert(start <= template.len);

    var index = start;
    var depth: u32 = 0;

    while (index < template.len) : (index += 1) {
        const byte = template[index];
        if (byte == '{') return null;

        if (byte == '[') depth += 1;
        if (byte == ']') depth -|= 1;

        const stop = depth == 0 and (byte == '!' or byte == ':' or byte == '}');
        if (stop) return index;
    }

    assert(index == template.len);

    return index;
}

fn field_name_of(bytes: []const u8, location: FieldLocation) ?FieldName {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(std.mem.findScalar(u8, bytes, '{') == null);
    assert(location.base < std.math.maxInt(u32));
    assert(location.start < std.math.maxInt(u32));

    const head: u32 = @intCast(std.mem.findAny(u8, bytes, ".[") orelse bytes.len);
    if (head == 0) return .auto;

    const digits = for (bytes[0..head]) |byte| {
        if (!std.ascii.isDigit(byte)) break false;
    } else true;

    if (!digits) {
        return .{ .keyword = .{ .offset = location.base + location.start, .length = head } };
    }

    var value: u32 = 0;

    for (bytes[0..head]) |byte| {
        const scaled = std.math.mul(u32, value, 10) catch |err| switch (err) {
            error.Overflow => return null,
        };

        value = std.math.add(u32, scaled, byte - '0') catch |err| switch (err) {
            error.Overflow => return null,
        };
    }

    return .{ .positional = value };
}

fn specification_end(template: []const u8, start: u32, nested: bool) ?u32 {
    assert(start >= 1);
    assert(start <= template.len);

    var index = start;
    var depth: u32 = 0;

    while (index < template.len) {
        const byte = template[index];
        const brace = byte == '{' or byte == '}';
        const escaped = brace and depth == 0 and byte_is(template, index + 1, byte);

        if (escaped) {
            index += 2;

            continue;
        }

        if (byte == '{') {
            depth += 1;

            if (depth > 1) return null;
            if (!nested) return null;
        }

        if (byte == '}') {
            if (depth == 0) return index;

            depth -= 1;
        }

        index += 1;
    }

    return null;
}

fn decoded(token: []const u8, out: *Buffer) ?[]const u8 {
    assert(token.len >= 2);
    assert(out.capacity() >= 1);

    out.clear();

    if (decode(token, out) != .complete) return null;
    return out.const_slice();
}

fn formats(template: []const u8, out: *FormatFields) ?[]const FormatField {
    assert(template.len > 0);
    assert(out.capacity() >= 1);

    out.clear();

    if (format_fields(template, 0, out) != .complete) return null;
    return out.const_slice();
}

fn percents(template: []const u8, out: *PercentFields) ?[]const PercentField {
    assert(template.len > 0);
    assert(out.capacity() >= 1);

    out.clear();

    if (percent_fields(template, 0, out) != .complete) return null;
    return out.const_slice();
}

test "a plain string reads its quote and its content" {
    const held = shape_of("'text'", 10).?;

    try std.testing.expectEqual('\'', held.quote.byte);
    try std.testing.expect(!held.quote.triple);
    try std.testing.expectEqual(11, held.content.offset);
    try std.testing.expectEqual(4, held.content.length);
    try std.testing.expectEqual(Prefix{}, held.prefix);
}

test "a triple quoted string reads three quotes a side" {
    const held = shape_of("\"\"\"text\"\"\"", 0).?;

    try std.testing.expect(held.quote.triple);
    try std.testing.expectEqual(3, held.content.offset);
    try std.testing.expectEqual(4, held.content.length);
}

test "an empty string reads as a shape with no content" {
    try std.testing.expectEqual(0, shape_of("''", 0).?.content.length);
    try std.testing.expectEqual(0, shape_of("''''''", 0).?.content.length);
}

test "every prefix letter reads into its own flag" {
    try std.testing.expect(shape_of("rb'text'", 0).?.prefix.bytes);
    try std.testing.expect(shape_of("rb'text'", 0).?.prefix.raw);
    try std.testing.expect(shape_of("F'text'", 0).?.prefix.format);
    try std.testing.expect(shape_of("t'text'", 0).?.prefix.template);
    try std.testing.expect(shape_of("U'text'", 0).?.prefix.unicode);
}

test "a prefix of three letters is no prefix python spells" {
    try std.testing.expect(shape_of("rbu'text'", 0) == null);
    try std.testing.expect(shape_of("q'text'", 0) == null);
    try std.testing.expect(shape_of("text", 0) == null);
}

test "a quote that never closes reads as no shape" {
    try std.testing.expect(shape_of("'text", 0) == null);
    try std.testing.expect(shape_of("'text\"", 0) == null);
    try std.testing.expect(shape_of("'''", 0) == null);
    try std.testing.expect(shape_of("''''", 0) == null);
    try std.testing.expect(shape_of("'''x''", 0) == null);
}

test "a raw bytes triple reads its prefix and its content" {
    const held = shape_of("rb'''x'''", 4).?;

    try std.testing.expect(held.prefix.raw);
    try std.testing.expect(held.prefix.bytes);
    try std.testing.expect(held.quote.triple);
    try std.testing.expectEqual(9, held.content.offset);
    try std.testing.expectEqual(1, held.content.length);
}

test "a pair python never spells is no prefix" {
    try std.testing.expect(shape_of("bu'text'", 0) == null);
    try std.testing.expect(shape_of("tb'text'", 0) == null);
    try std.testing.expect(shape_of("ur'text'", 0) == null);
    try std.testing.expect(shape_of("rr'text'", 0) == null);
    try std.testing.expect(shape_of("Rt'text'", 0) != null);
    try std.testing.expect(shape_of("fR'text'", 0) != null);
}

test "every escape decodes the way cpython encodes it" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const cases = [_]struct { []const u8, []const u8 }{
        .{ "\"a\\x41\\u00e9\\101\\n\"", "aA\xc3\xa9A\n" },
        .{ "b\"\\x41\\u00e9\"", "A\\u00e9" },
        .{ "\"\\377\"", "\xc3\xbf" },
        .{ "b\"\\377\"", "\xff" },
        .{ "\"\\xe9\"", "\xc3\xa9" },
        .{ "b\"\\xe9\"", "\xe9" },
    };

    for (cases) |case| {
        const found = decoded(case[0], &out).?;

        try std.testing.expectEqualStrings(case[1], found);
    }
}

test "each single byte escape maps to its own byte" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const found = decoded("\"\\a\\b\\f\\n\\r\\t\\v\\\\\\'\\\"\"", &out).?;

    try std.testing.expectEqualStrings("\x07\x08\x0c\n\r\t\x0b\\'\"", found);
}

test "an unknown escape keeps its backslash the way cpython keeps it" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const cases = [_]struct { []const u8, []const u8 }{
        .{ "\"\\q\"", "\\q" },
        .{ "b\"\\q\"", "\\q" },
        .{ "b\"\\N{X}\"", "\\N{X}" },
    };

    for (cases) |case| {
        const found = decoded(case[0], &out).?;

        try std.testing.expectEqualStrings(case[1], found);
    }
}

test "a named escape decodes to the character it names" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const cases = [_]struct { []const u8, []const u8 }{
        .{ "\"\\N{LATIN SMALL LETTER A}\"", "a" },
        .{ "\"x\\N{latin Small letter a}b\"", "xab" },
        .{ "\"\\N{BEL}\"", "\x07" },
        .{ "\"\\N{NEW LINE}\"", "\n" },
        .{ "\"\\N{WEIERSTRASS ELLIPTIC FUNCTION}\"", "\u{2118}" },
        .{ "\"\\N{SCRIPT CAPITAL P}\"", "\u{2118}" },
        .{ "\"\\N{HANGUL SYLLABLE GA}\"", "\u{ac00}" },
        .{ "\"\\N{HANGUL SYLLABLE HIH}\"", "\u{d7a3}" },
        .{ "\"\\N{CJK UNIFIED IDEOGRAPH-2EE5D}\"", "\u{2ee5d}" },
        .{ "\"\\N{TANGUT IDEOGRAPH-17000}\"", "\u{17000}" },
        .{ "\"\\N{EGYPTIAN HIEROGLYPH-13460}\"", "\u{13460}" },
        .{ "\"\\N{VARIATION SELECTOR-256}\"", "\u{e01ef}" },
    };

    for (cases) |case| {
        const found = decoded(case[0], &out).?;

        try std.testing.expectEqualStrings(case[1], found);
    }
}

test "a named escape CPython cannot decode is malformed" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const tokens = [_][]const u8{
        "\"\\N{DASH}\"",
        "\"\\N{LATIN CAPITAL LETTER A WITH MACRON AND GRAVE}\"",
        "\"\\N{LATIN SMALL LETTER A }\"",
        "\"\\N{}\"",
        "\"\\N{EM DASH\"",
        "\"\\N\"",
        "\"\\N EM DASH\"",
    };

    for (tokens) |token| {
        const found = decoded(token, &out);

        try std.testing.expect(found == null);
    }
}

test "a malformed hexadecimal escape refuses rather than guesses" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const tokens = [_][]const u8{
        "\"\\x4\"",
        "\"\\xzz\"",
        "\"\\u00e\"",
    };

    for (tokens) |token| {
        const found = decoded(token, &out);

        try std.testing.expect(found == null);
    }
}

test "a raw string copies its content byte for byte" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const found = decoded("r\"a\\x41\\n\"", &out).?;

    try std.testing.expectEqualStrings("a\\x41\\n", found);
}

test "a backslash before a newline drops both" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const line_feed = decoded("\"a\\\nb\"", &out).?;

    try std.testing.expectEqualStrings("ab", line_feed);

    const crlf = decoded("\"a\\\r\nb\"", &out).?;

    try std.testing.expectEqualStrings("ab", crlf);
}

test "a line break in a string decodes to a line feed" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const cases = [_]struct { []const u8, []const u8 }{
        .{ "\"\"\"a\r\nb\"\"\"", "a\nb" },
        .{ "\"\"\"a\rb\"\"\"", "a\nb" },
        .{ "\"\"\"a\r\rb\"\"\"", "a\n\nb" },
        .{ "\"\"\"a\r\r\nb\"\"\"", "a\n\nb" },
        .{ "\"\"\"a\n\rb\"\"\"", "a\n\nb" },
        .{ "\"\"\"a\r\"\"\"", "a\n" },
        .{ "r\"\"\"a\r\nb\"\"\"", "a\nb" },
        .{ "r\"\"\"a\rb\"\"\"", "a\nb" },
        .{ "r\"\"\"a\\\r\nb\"\"\"", "a\\\nb" },
        .{ "r\"\"\"a\\\rb\"\"\"", "a\\\nb" },
        .{ "b\"\"\"a\r\nb\"\"\"", "a\nb" },
        .{ "rb\"\"\"a\rb\"\"\"", "a\nb" },
        .{ "\"\"\"a\\\r\nb\"\"\"", "ab" },
        .{ "\"\"\"a\\\rb\"\"\"", "ab" },
        .{ "\"\"\"a\\\r\r\nb\"\"\"", "a\nb" },
        .{ "\"\"\"a\\r\\nb\"\"\"", "a\r\nb" },
    };

    for (cases) |case| {
        const found = decoded(case[0], &out).?;

        try std.testing.expectEqualStrings(case[1], found);
    }
}

test "a value equals its content once every line break is translated" {
    try std.testing.expect(translated_equal(&.{ .content = "a\r\nb\rc\n", .value = "a\nb\nc\n" }));
    try std.testing.expect(translated_equal(&.{ .content = "", .value = "" }));
    try std.testing.expect(!translated_equal(&.{ .content = "a\r\n", .value = "a\r\n" }));
    try std.testing.expect(!translated_equal(&.{ .content = "a\r\n", .value = "a" }));
    try std.testing.expect(!translated_equal(&.{ .content = "a", .value = "a\n" }));
    try std.testing.expect(!translated_equal(&.{ .content = "a\\n", .value = "a\n" }));
}

test "an escape past the last code point is malformed at any value" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const scalar_max = decoded("\"\\U0010FFFF\"", &out).?;

    try std.testing.expectEqualStrings("\xf4\x8f\xbf\xbf", scalar_max);

    const high = decoded("\"\\U7FFFFFFF\"", &out);

    try std.testing.expect(high == null);

    const maximum = decoded("\"\\UFFFFFFFF\"", &out);

    try std.testing.expect(maximum == null);
}

test "a buffer that fills reports the decode incomplete" {
    var out: Buffer = try .init(std.testing.allocator, 2);
    defer out.deinit(std.testing.allocator);

    const overflow_plain = decode("\"abcd\"", &out);

    try std.testing.expectEqual(@as(Outcome, .overflow), overflow_plain);

    var narrow: Buffer = try .init(std.testing.allocator, 1);
    defer narrow.deinit(std.testing.allocator);

    const overflow_unicode = decode("\"\\u00e9\"", &narrow);

    try std.testing.expectEqual(@as(Outcome, .overflow), overflow_unicode);

    const malformed = decode("\"\\N{X}\"", &narrow);

    try std.testing.expectEqual(Outcome{ .malformed = 1 }, malformed);
}

test "a traced decode maps each kept byte to its source and each escape to none" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    var origins: Origins = try .init(std.testing.allocator, 1 << 8);
    defer origins.deinit(std.testing.allocator);

    const none = origin_escaped;
    const escaped = decode_traced("'a\\'b\\q'", &out, &origins);

    try std.testing.expectEqual(Outcome.complete, escaped);
    try std.testing.expectEqualStrings("a'b\\q", out.const_slice());
    try std.testing.expectEqualSlices(u32, &.{ 1, none, 4, 5, 6 }, origins.const_slice());

    out.clear();
    origins.clear();

    const raw = decode_traced("r'a\\b'", &out, &origins);

    try std.testing.expectEqual(Outcome.complete, raw);
    try std.testing.expectEqualStrings("a\\b", out.const_slice());
    try std.testing.expectEqualSlices(u32, &.{ 2, 3, 4 }, origins.const_slice());

    out.clear();
    origins.clear();

    const continued = decode_traced("'a\\\nb\\x41'", &out, &origins);

    try std.testing.expectEqual(Outcome.complete, continued);
    try std.testing.expectEqualStrings("abA", out.const_slice());
    try std.testing.expectEqualSlices(u32, &.{ 1, 4, none }, origins.const_slice());
}

test "a traced decode maps a translated line break to the byte it starts at" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    var origins: Origins = try .init(std.testing.allocator, 1 << 8);
    defer origins.deinit(std.testing.allocator);

    const plain = "'''a\r\nb\rc'''";
    const plain_outcome = decode_traced(plain, &out, &origins);

    try std.testing.expectEqual(Outcome.complete, plain_outcome);
    try std.testing.expectEqualStrings("a\nb\nc", out.const_slice());
    try std.testing.expectEqualSlices(u32, &.{ 3, 4, 6, 7, 8 }, origins.const_slice());

    out.clear();
    origins.clear();

    const raw_outcome = decode_traced("r" ++ plain, &out, &origins);

    try std.testing.expectEqual(Outcome.complete, raw_outcome);
    try std.testing.expectEqualStrings("a\nb\nc", out.const_slice());
    try std.testing.expectEqualSlices(u32, &.{ 4, 5, 7, 8, 9 }, origins.const_slice());
}

test "a lone surrogate writes the bytes wtf8 gives it" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const surrogate = decoded("\"\\ud800\"", &out).?;

    try std.testing.expectEqualStrings("\xed\xa0\x80", surrogate);

    const letter = decoded("\"\\U00000041\"", &out).?;

    try std.testing.expectEqualStrings("A", letter);

    const past_range = decoded("\"\\U00110000\"", &out);

    try std.testing.expect(past_range == null);
}

test "a digit past seven is no octal escape at all" {
    var out: Buffer = try .init(std.testing.allocator, 1 << 8);
    defer out.deinit(std.testing.allocator);

    const non_octal = decoded("\"\\8\\9\"", &out).?;

    try std.testing.expectEqualStrings("\\8\\9", non_octal);

    const short_octal = decoded("\"\\18\"", &out).?;

    try std.testing.expectEqualStrings("\x018", short_octal);
}

test "an octal escape in a bytes literal keeps its low eight bits" {
    const gpa = std.testing.allocator;

    const samples = [_]struct { expected: []const u8, literal: []const u8 }{
        .{ .expected = "\xff", .literal = "b'\\377'" },
        .{ .expected = "\x00", .literal = "b'\\400'" },
        .{ .expected = "?", .literal = "b'\\477'" },
        .{ .expected = "\xff", .literal = "b'\\777'" },
        .{ .expected = "S4", .literal = "b'\\1234'" },
        .{ .expected = "\\777", .literal = "rb'\\777'" },
        .{ .expected = "\xc4\x80", .literal = "'\\400'" },
        .{ .expected = "\xc7\xbf", .literal = "'\\777'" },
    };

    var out: Buffer = try .init(gpa, 1 << 8);
    defer out.deinit(gpa);

    for (samples) |sample| {
        const found = decoded(sample.literal, &out) orelse return error.TestExpectedLiteral;

        try std.testing.expectEqualStrings(sample.expected, found);
    }
}

test "a number reads its radix the way cpython reads it" {
    try std.testing.expectEqual(Number{ .integer = 255 }, number_of("0x_ff"));
    try std.testing.expectEqual(Number{ .integer = 1000 }, number_of("1_000"));
    try std.testing.expectEqual(Number{ .integer = 15 }, number_of("0o17"));
    try std.testing.expectEqual(Number{ .integer = 10 }, number_of("0b1010"));
    try std.testing.expectEqual(Number{ .integer = 0 }, number_of("0"));
}

test "a radix with no digit after it spells no value" {
    try std.testing.expectEqual(@as(Number, .overflow), number_of("0x"));
    try std.testing.expectEqual(@as(Number, .overflow), number_of("0b_"));
}

test "a float and a complex read as themselves" {
    try std.testing.expectEqual(@as(Number, .float), number_of("1.5"));
    try std.testing.expectEqual(@as(Number, .float), number_of("1e10"));
    try std.testing.expectEqual(@as(Number, .float), number_of("1E10"));
    try std.testing.expectEqual(@as(Number, .complex), number_of("1j"));
    try std.testing.expectEqual(@as(Number, .complex), number_of("1.5J"));
}

test "a hexadecimal e is a digit rather than an exponent" {
    try std.testing.expectEqual(Number{ .integer = 485 }, number_of("0x1e5"));
}

test "a number past the word reads as an overflow" {
    try std.testing.expectEqual(
        Number{ .integer = std.math.maxInt(u64) },
        number_of("18446744073709551615"),
    );

    try std.testing.expectEqual(@as(Number, .overflow), number_of("18446744073709551616"));
}

test "a percent template reads one field per conversion" {
    var out: PercentFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const held = percents("%(name)s %*d %.2f %%", &out).?;

    try std.testing.expectEqual(3, held.len);
    try std.testing.expectEqual('s', held[0].conversion);
    try std.testing.expectEqual(2, held[0].key.offset);
    try std.testing.expectEqual(4, held[0].key.length);
    try std.testing.expectEqual(0, held[0].span.offset);
    try std.testing.expectEqual(8, held[0].span.length);
    try std.testing.expect(held[1].width_star);
    try std.testing.expectEqual('d', held[1].conversion);
    try std.testing.expect(!held[2].width_star);
    try std.testing.expect(!held[2].precision_star);
    try std.testing.expectEqual('f', held[2].conversion);
}

test "a starred precision reads as a star" {
    var out: PercentFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const held = percents("%.*f", &out).?;

    try std.testing.expect(held[0].precision_star);
    try std.testing.expect(!held[0].width_star);
}

test "a percent template python refuses names where" {
    var out: PercentFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const conversion = percent_fields("ab %z", 10, &out);

    try std.testing.expectEqual(Outcome{ .malformed = 13 }, conversion);

    const unclosed = percent_fields("%(name", 0, &out);

    try std.testing.expectEqual(Outcome{ .malformed = 0 }, unclosed);
}

test "a key balances its own parentheses the way cpython counts them" {
    var out: PercentFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const held = percents("%(a(b))s", &out).?;

    try std.testing.expectEqual(1, held.len);
    try std.testing.expectEqual(2, held[0].key.offset);
    try std.testing.expectEqual(4, held[0].key.length);

    const unbalanced = percents("%(a(b)s", &out);

    try std.testing.expect(unbalanced == null);
}

test "every flag and length modifier steps to the conversion" {
    var out: PercentFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const held = percents("%-05.2ld", &out).?;

    try std.testing.expectEqual(1, held.len);
    try std.testing.expectEqual('d', held[0].conversion);
    try std.testing.expectEqual(8, held[0].span.length);
    try std.testing.expect(!held[0].width_star);
    try std.testing.expect(!held[0].precision_star);
}

test "a full table is an overflow rather than a malformed template" {
    var percent: PercentFields = try .init(std.testing.allocator, 1);
    defer percent.deinit(std.testing.allocator);

    const percent_outcome = percent_fields("%s%s", 0, &percent);

    try std.testing.expectEqual(@as(Outcome, .overflow), percent_outcome);

    var format: FormatFields = try .init(std.testing.allocator, 1);
    defer format.deinit(std.testing.allocator);

    const format_outcome = format_fields("{}{}", 0, &format);

    try std.testing.expectEqual(@as(Outcome, .overflow), format_outcome);
    try std.testing.expectEqual(1, format.count());
}

test "a format template reads its names the way cpython reads them" {
    var out: FormatFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const held = formats("{} {0} {name!r:>{w}} {{x}}", &out).?;

    try std.testing.expectEqual(4, held.len);
    try std.testing.expectEqual(@as(FieldName, .auto), held[0].name);
    try std.testing.expectEqual(FieldName{ .positional = 0 }, held[1].name);
    try std.testing.expectEqual('r', held[2].conversion);
    try std.testing.expectEqual(15, held[2].specification.offset);
    try std.testing.expectEqual(4, held[2].specification.length);

    const name = held[2].name.keyword;

    try std.testing.expectEqual(8, name.offset);
    try std.testing.expectEqual(4, name.length);

    const width = held[3].name.keyword;

    try std.testing.expectEqual(17, width.offset);
    try std.testing.expectEqual(1, width.length);
}

test "a colon inside an index closes no specification" {
    var out: FormatFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const held = formats("{a[b:c]}", &out).?;

    try std.testing.expectEqual(1, held.len);
    try std.testing.expectEqual(Span.empty, held[0].specification);

    const name = held[0].name.keyword;

    try std.testing.expectEqual(1, name.length);
}

test "a name opening with an index or an attribute is automatic" {
    var out: FormatFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const indexed = formats("{[0]}", &out).?[0].name;

    try std.testing.expectEqual(@as(FieldName, .auto), indexed);

    const attributed = formats("{.attr}", &out).?[0].name;

    try std.testing.expectEqual(@as(FieldName, .auto), attributed);
}

test "a dotted keyword names the head alone" {
    var out: FormatFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const held = formats("{0[1]!s:>{1}}", &out).?;

    try std.testing.expectEqual(FieldName{ .positional = 0 }, held[0].name);
    try std.testing.expectEqual('s', held[0].conversion);
}

test "a format template python refuses names where" {
    var out: FormatFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const unclosed = format_fields("{", 0, &out);

    try std.testing.expectEqual(Outcome{ .malformed = 0 }, unclosed);

    const stray = format_fields("a}", 0, &out);

    try std.testing.expectEqual(Outcome{ .malformed = 1 }, stray);

    const invalid = [_][]const u8{ "{a!z}", "{a{b}", "{:{:{}}}" };

    for (invalid) |sample| {
        const held = formats(sample, &out);

        try std.testing.expect(held == null);
    }
}

test "a doubled brace inside a specification is a literal one" {
    var out: FormatFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const held = formats("{a:{{b}}}", &out).?;

    try std.testing.expectEqual(1, held.len);
    try std.testing.expectEqual(5, held[0].specification.length);
}

test "a field nested in a specification consumes an argument of its own" {
    var out: FormatFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const held = formats("{:{}}", &out).?;

    try std.testing.expectEqual(2, held.len);
    try std.testing.expectEqual(5, held[0].span.length);
    try std.testing.expectEqual(2, held[1].span.offset);
    try std.testing.expectEqual(2, held[1].span.length);
    try std.testing.expectEqual(@as(FieldName, .auto), held[1].name);

    const plan = formats("{0}{}{key.attr[0]!s:>{1}}", &out).?;

    try std.testing.expectEqual(4, plan.len);
    try std.testing.expectEqual(FieldName{ .positional = 0 }, plan[0].name);
    try std.testing.expectEqual(@as(FieldName, .auto), plan[1].name);
    try std.testing.expectEqual('s', plan[2].conversion);
    try std.testing.expectEqual(4, plan[2].specification.length);
    try std.testing.expectEqual(FieldName{ .positional = 1 }, plan[3].name);
}

test "a positional index past a word is an overflow rather than a guess" {
    var out: FormatFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const valid = format_fields("{4294967295}", 0, &out);

    try std.testing.expectEqual(@as(Outcome, .complete), valid);

    const overflowed = format_fields("{4294967296}", 0, &out);

    try std.testing.expectEqual(@as(Outcome, .overflow), overflowed);
}

test "a doubled brace carries no field" {
    var out: FormatFields = try .init(std.testing.allocator, field_count_max_default);
    defer out.deinit(std.testing.allocator);

    const held = formats("{{}}", &out).?;

    try std.testing.expectEqual(0, held.len);
}

test "a named escape decodes according to the targeted Python version" {
    var storage: [32]u8 = undefined;
    var out = Buffer.init_storage(&storage);

    try std.testing.expectEqual(
        Outcome.complete,
        decode_for("'\\N{CJK UNIFIED IDEOGRAPH-04E00}'", &out, .py312),
    );
    try std.testing.expectEqualStrings("\u{4e00}", out.const_slice());

    out.clear();

    try std.testing.expectEqual(
        Outcome{ .malformed = 1 },
        decode_for("'\\N{CJK UNIFIED IDEOGRAPH-04E00}'", &out, .py313),
    );

    out.clear();

    try std.testing.expectEqual(
        Outcome{ .malformed = 1 },
        decode_for("'\\N{TANGUT IDEOGRAPH-17000}'", &out, .py312),
    );

    out.clear();

    try std.testing.expectEqual(
        Outcome.complete,
        decode_for("'\\N{TANGUT IDEOGRAPH-17000}'", &out, .py313),
    );
    try std.testing.expectEqualStrings("\u{17000}", out.const_slice());

    out.clear();

    try std.testing.expectEqual(
        Outcome{ .malformed = 1 },
        decode_for("'\\N{BAMUM LETTER PHASE-B PUNGGAAM}'", &out, .py314),
    );

    out.clear();

    try std.testing.expectEqual(
        Outcome.complete,
        decode_for("'\\N{BAMUM LETTER PHASE-B PUNGGAAM}'", &out, .py315),
    );
    try std.testing.expectEqualStrings("\u{16881}", out.const_slice());
}

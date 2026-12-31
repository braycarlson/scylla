const builtin = @import("builtin");
const std = @import("std");
const assert = std.debug.assert;
const bounded = @import("../../stdx.zig").bounded;
const scan = @import("../../text.zig").scan;
const Applicability = @import("../fixes.zig").Applicability;
const Buffer = bounded.Buffer;
const FileID = @import("../../stdx.zig").file_id.FileID;
const LineIndex = @import("../../text.zig").line_index.LineIndex;
const Position = Report.Position;
const Report = @import("report.zig");
const Row = Report.Row;
const Span = bounded.Span;
const StaticAllocator = @import("../../stdx.zig").StaticAllocator;
const Terminal = @import("../../cli.zig").Terminal;
const Text = Report.Text;
const Tool = Report.Tool;

pub const Fingerprint = struct {
    code: []const u8,
    path: []const u8,
    text: []const u8,
};

pub const FingerprintSet = struct {
    entries: []u64,
    entry_count: u32,
    entry_count_max: u32,
    overflow_salt: u64,
    present: []u64,

    pub const default_capacity: u32 = 1 << 16;
    const salt_extra_max: u32 = 64;

    pub fn init(
        gpa: std.mem.Allocator,
        entry_count_max: u32,
    ) std.mem.Allocator.Error!FingerprintSet {
        assert(entry_count_max <= @divFloor(std.math.maxInt(u32), 2));

        if (entry_count_max == 0) {
            return .{
                .entries = &.{},
                .entry_count = 0,
                .entry_count_max = 0,
                .overflow_salt = 0,
                .present = &.{},
            };
        }

        const slot_count = std.math.ceilPowerOfTwoAssert(u32, entry_count_max * 2);
        const word_count = @divCeil(slot_count, 64);
        const entries = try gpa.alloc(u64, slot_count);
        errdefer gpa.free(entries);

        const present = try gpa.alloc(u64, word_count);

        @memset(present, 0);

        assert(entries.len >= entry_count_max * 2);
        assert(std.math.isPowerOfTwo(entries.len));

        return .{
            .entries = entries,
            .entry_count = 0,
            .entry_count_max = entry_count_max,
            .overflow_salt = 0,
            .present = present,
        };
    }

    pub fn deinit(set: *FingerprintSet, gpa: std.mem.Allocator) void {
        assert(set.entry_count <= set.entry_count_max);

        if (set.entry_count_max > 0) {
            assert(std.math.isPowerOfTwo(set.entries.len));

            gpa.free(set.present);
            gpa.free(set.entries);
        } else {
            assert(set.entries.len == 0);
            assert(set.present.len == 0);
        }

        set.* = undefined;
    }

    pub fn capacity(set: *const FingerprintSet) u32 {
        assert(set.entry_count <= set.entry_count_max);

        if (set.entry_count_max > 0) assert(set.entry_count_max * 2 <= set.entries.len);

        return set.entry_count_max;
    }

    pub fn clear(set: *FingerprintSet) void {
        assert(set.entry_count <= set.entry_count_max);

        @memset(set.present, 0);
        set.entry_count = 0;
        set.overflow_salt = 0;

        assert(set.entry_count == 0);
    }

    pub fn unique(set: *FingerprintSet, base: u64) u64 {
        assert(set.entry_count <= set.entry_count_max);
        assert(set.entry_count_max > 0);
        assert(base != std.hash.Fnv1a_64.init().value);

        if (set.entry_count == set.entry_count_max) return set.unique_overflow(base);

        const attempts_max = set.entry_count_max + salt_extra_max;

        for (0..attempts_max) |step| {
            const salt: u64 = @intCast(step);
            const candidate = if (salt == 0)
                base
            else
                fingerprint_salted(.{ .base = base, .salt = salt }, salt_tag_normal);

            if (!set.contains(candidate)) {
                set.insert_unchecked(candidate);

                assert(set.contains(candidate));

                return candidate;
            }
        }

        unreachable;
    }

    fn unique_overflow(set: *FingerprintSet, base: u64) u64 {
        assert(set.entry_count == set.entry_count_max);
        assert(set.entry_count_max > 0);
        assert(base != std.hash.Fnv1a_64.init().value);

        const attempts_max = set.entry_count_max + salt_extra_max;

        for (0..attempts_max) |_| {
            set.overflow_salt +|= 1;

            const candidate = fingerprint_salted(
                .{ .base = base, .salt = set.overflow_salt },
                salt_tag_overflow,
            );

            if (!set.contains(candidate)) return candidate;
        }

        unreachable;
    }

    fn contains(set: *const FingerprintSet, key: u64) bool {
        assert(set.entry_count <= set.entry_count_max);
        assert(std.math.isPowerOfTwo(set.entries.len));

        const mask: u64 = set.entries.len - 1;
        var index: usize = @intCast(key & mask);

        for (0..set.entries.len) |_| {
            if (!set.is_present(index)) return false;
            if (set.entries[index] == key) return true;

            index = (index + 1) & (set.entries.len - 1);
        }

        unreachable;
    }

    fn insert_unchecked(set: *FingerprintSet, key: u64) void {
        assert(set.entry_count < set.entry_count_max);
        assert(std.math.isPowerOfTwo(set.entries.len));
        assert(key != std.hash.Fnv1a_64.init().value);

        const mask: u64 = set.entries.len - 1;
        var index: usize = @intCast(key & mask);

        for (0..set.entries.len) |_| {
            if (!set.is_present(index)) {
                set.entries[index] = key;
                set.mark_present(index);
                set.entry_count += 1;

                assert(set.entry_count <= set.entry_count_max);

                return;
            }

            assert(set.entries[index] != key);

            index = (index + 1) & (set.entries.len - 1);
        }

        unreachable;
    }

    fn is_present(set: *const FingerprintSet, index: usize) bool {
        assert(index < set.entries.len);
        assert(index / 64 < set.present.len);

        const bit: u6 = @intCast(index % 64);
        return (set.present[index / 64] >> bit) & 1 == 1;
    }

    fn mark_present(set: *FingerprintSet, index: usize) void {
        assert(index < set.entries.len);
        assert(!set.is_present(index));

        const bit: u6 = @intCast(index % 64);

        set.present[index / 64] |= @as(u64, 1) << bit;

        assert(set.is_present(index));
    }
};

pub const Range = struct {
    end: Position,
    start: Position,
};

pub const RuleIdentity = struct {
    code: []const u8,
    rule: []const u8,
};

const UTF8Step = struct {
    length: u3,
    valid: bool,
};

pub const columns_max: u32 = 1 << 22;
const file_scheme = "file://";
pub const fix_context_line_count: u32 = 1;
const hex_digits = "0123456789ABCDEF";
const nibble_mask: u8 = 0x0f;
const nibble_shift: u3 = 4;
const salt_tag_normal: u8 = 0xfe;
const salt_tag_overflow: u8 = 0xfd;
pub const schema_sarif = "https://json.schemastore.org/sarif-2.1.0.json";
pub const snippet_line_count_max: u32 = 10;
pub const tab_width_columns: u32 = 4;
const utf8_continuation_max: u32 = 3;
const utf8_replacement = "\xef\xbf\xbd";
const utf8_sequence_bytes_max: u32 = 4;
const verbatim_drive_prefix = "\\\\?\\";
const verbatim_unc_prefix = "\\\\?\\UNC\\";

comptime {
    assert(hex_digits.len == @as(u16, nibble_mask) + 1);
    assert(salt_tag_normal != salt_tag_overflow);
    assert(std.unicode.utf8ValidateSlice(utf8_replacement));
    assert(utf8_replacement.len <= utf8_sequence_bytes_max);
}

pub fn fingerprint_of(input: *const Fingerprint) u64 {
    assert(input.code.len > 0);
    assert(input.path.len <= std.math.maxInt(u32));
    assert(input.text.len <= std.math.maxInt(u32));

    var hasher = std.hash.Fnv1a_64.init();
    const pieces = [_][]const u8{ input.path, input.code, input.text };

    for (pieces) |piece| {
        hasher.update(piece);
        hasher.update(&.{0xff});
    }

    const hash = hasher.final();

    assert(hash != std.hash.Fnv1a_64.init().value);

    return hash;
}

pub fn fixable_mark(row: *const Row, unsafe_fixes: bool) []const u8 {
    assert(row.code.len > 0);

    const mark: []const u8 = if (is_fixable(row, unsafe_fixes)) " [*]" else "";

    if (mark.len > 0) assert(row.fix != null);

    return mark;
}

pub fn is_fixable(row: *const Row, unsafe_fixes: bool) bool {
    assert(row.code.len > 0);

    const fix = row.fix orelse return false;
    const minimum: Applicability = if (unsafe_fixes) .unsafe else .safe;
    const result = fix.applicability.reaches(minimum);

    if (result) assert(fix.applicability != .display_only);

    return result;
}

pub fn line_first_trimmed(text: Text, span: Span) []const u8 {
    assert(text.lines.count() > 0);
    assert(span.length <= std.math.maxInt(u32) - span.offset);

    const length: u32 = @intCast(@min(text.source.len, std.math.maxInt(u32)));
    const line = text.lines.line_of(@min(span.offset, length));

    assert(line < text.lines.count());

    return trimmed_whitespace(line_text(text, line));
}

pub fn line_text(text: Text, line: u32) []const u8 {
    assert(line < text.lines.count());

    const span = text.lines.line_span(line, text.source);

    assert(span.end() <= text.source.len);

    return scan.utf8_or(&.{ .bytes = span.text(text.source), .fallback = "" });
}

pub fn painted_code(
    out: *Terminal,
    report: *Report,
    tool: *const Tool,
    identity: *const RuleIdentity,
) void {
    assert(identity.code.len > 0);
    assert(identity.rule.len <= std.math.maxInt(u32));

    if (!out.is_colored()) {
        out.push(identity.code);

        return;
    }

    const url = url_of(&report.url, tool, identity) orelse {
        out.painted(identity.code, &.{ Terminal.bold, Terminal.red });

        return;
    };

    assert(url.len >= identity.code.len);

    report.painted.clear();

    report.painted.print(
        "{s}{s}{s}{s}",
        .{ Terminal.bold, Terminal.red, identity.code, Terminal.reset },
    ) catch |err| {
        switch (err) {
            error.Overflow => {
                out.push(identity.code);

                return;
            },
        }
    };

    out.hyperlink(&.{ .text = report.painted.const_slice(), .url = url });
}

pub fn painted_severity_name(out: *Terminal, row: *const Row) void {
    assert(row.code.len > 0);

    const ink = switch (row.severity) {
        .@"error" => Terminal.red,
        .hint, .information => Terminal.blue,
        .warning => Terminal.yellow,
    };

    assert(ink.len > 0);

    out.painted(row.severity.name(), &.{ Terminal.bold, ink });
}

pub fn gitlab_path_into(
    target: *Buffer,
    options: *const struct { path: []const u8, working_directory: []const u8 },
) Buffer.CapacityError![]const u8 {
    assert(options.path.len > 0);
    assert(options.working_directory.len <= std.math.maxInt(u32));

    return gitlab_path_for(
        target,
        &.{ .path = options.path, .working_directory = options.working_directory },
        builtin.target.os.tag == .windows,
    );
}

fn gitlab_path_for(
    target: *Buffer,
    options: *const struct { path: []const u8, working_directory: []const u8 },
    comptime windows: bool,
) Buffer.CapacityError![]const u8 {
    assert(target.capacity() > 0);
    assert(options.path.len > 0);
    assert(options.working_directory.len <= std.math.maxInt(u32));

    target.clear();

    var relative = options.path;

    if (options.working_directory.len > 0) {
        relative = strip_working_directory(
            &.{ .path = options.path, .working_directory = options.working_directory },
            windows,
        );
    }

    relative = strip_leading_dot_slash(relative, windows);

    if (relative.len == 0) {
        try target.push(".");

        return target.const_slice();
    }

    for (relative) |byte| {
        const held: u8 = if (is_path_separator(byte, windows)) '/' else byte;

        try target.push_byte(held);
    }

    assert(target.count() == relative.len);
    assert(!std.mem.startsWith(u8, target.const_slice(), "./"));

    return target.const_slice();
}

pub fn position_bytes_of(text: Text, offset: u32) Position {
    assert(offset < std.math.maxInt(u32));
    assert(text.lines.line_start(text.lines.count() - 1) <= text.source.len);

    return position_encoded(text, offset, .utf8);
}

pub fn position_of(text: Text, offset: u32) Position {
    assert(offset < std.math.maxInt(u32));
    assert(text.lines.line_start(text.lines.count() - 1) <= text.source.len);

    return position_encoded(text, offset, .utf32);
}

fn position_encoded(text: Text, offset: u32, encoding: LineIndex.Encoding) Position {
    assert(offset < std.math.maxInt(u32));
    assert(text.lines.line_start(text.lines.count() - 1) <= text.source.len);

    const held = text.lines.point_clamped(text.source, offset, encoding);

    assert(held.line < text.lines.count());
    assert(held.character <= text.source.len);

    return .{ .column = held.character +| 1, .line = held.line +| 1 };
}

pub fn sarif_uri_into(target: *Buffer, path: []const u8) Buffer.CapacityError![]const u8 {
    assert(path.len > 0);
    assert(path.len <= std.math.maxInt(u32));

    return sarif_uri_for(target, path, builtin.target.os.tag == .windows);
}

fn sarif_uri_for(
    target: *Buffer,
    path: []const u8,
    comptime windows: bool,
) Buffer.CapacityError![]const u8 {
    assert(target.capacity() > 0);
    assert(path.len > 0);

    target.clear();

    if (windows) {
        if (try write_windows_uri(target, path)) return sarif_uri_finish(target);
    }

    if (is_path_separator(path[0], windows)) {
        try target.push(file_scheme);
        try percent_encode_path(target, path, windows);

        return sarif_uri_finish(target);
    }

    if (segment_first_has_colon(path, windows)) try target.push("./");

    try percent_encode_path(target, path, windows);

    return sarif_uri_finish(target);
}

pub fn push_spaces(out: *Terminal, count: u32) void {
    assert(count <= columns_max);

    for (0..columns_max) |index| {
        if (index >= count) break;

        out.push(" ");
    }
}

pub fn shown_path(target: *Buffer, text: Text) []const u8 {
    assert(text.lines.line_start(text.lines.count() - 1) <= text.source.len);
    assert(text.path.len > 0);
    assert(target.capacity() >= utf8_sequence_bytes_max);

    if (std.unicode.utf8ValidateSlice(text.path)) return text.path;

    const result = utf8_lossy_into(target, text.path) catch |err| switch (err) {
        error.Overflow => target.const_slice(),
    };

    assert(result.len > 0);
    assert(std.unicode.utf8ValidateSlice(result));

    return result;
}

pub fn utf8_lossy_into(target: *Buffer, bytes: []const u8) Buffer.CapacityError![]const u8 {
    assert(bytes.len <= std.math.maxInt(u32));
    assert(target.capacity() >= utf8_sequence_bytes_max);

    target.clear();

    var offset: usize = 0;

    for (0..bytes.len) |_| {
        if (offset >= bytes.len) break;

        const step = utf8_step(bytes, offset);
        const piece = if (step.valid) bytes[offset .. offset + step.length] else utf8_replacement;

        try target.push(piece);
        offset += step.length;
    }

    assert(offset == bytes.len);

    const result = target.const_slice();

    assert(std.unicode.utf8ValidateSlice(result));

    return result;
}

pub fn url_of(url: *Buffer, tool: *const Tool, identity: *const RuleIdentity) ?[]const u8 {
    assert(identity.code.len > 0);
    assert(url.capacity() > 0);

    if (identity.rule.len == 0) return null;

    url_into(url, tool, identity.code) catch |err| switch (err) {
        error.Overflow => return null,
    };

    assert(url.count() >= identity.code.len);

    return url.const_slice();
}

fn url_into(url: *Buffer, tool: *const Tool, code: []const u8) Buffer.CapacityError!void {
    assert(code.len > 0);

    url.clear();
    try url.push(tool.rule_uri_prefix);
    try url.push(code);
    try url.push(tool.rule_uri_suffix);

    assert(url.count() >= code.len);
}

fn trimmed_whitespace(text: []const u8) []const u8 {
    assert(text.len <= std.math.maxInt(u32));

    var start: usize = 0;
    var stop: usize = text.len;

    for (0..text.len) |_| {
        const width = whitespace_width_at(text, start);
        if (width == 0) break;

        start += width;
    }

    for (0..text.len) |_| {
        if (stop <= start) break;

        const width = whitespace_width_before(text[start..stop]);
        if (width == 0) break;

        stop -= width;
    }

    assert(start <= stop);
    assert(stop <= text.len);

    return text[start..stop];
}

fn whitespace_width_at(text: []const u8, offset: usize) usize {
    assert(offset <= text.len);

    if (offset >= text.len) return 0;

    const width = std.unicode.utf8ByteSequenceLength(text[offset]) catch |err| switch (err) {
        error.Utf8InvalidStartByte => return 0,
    };

    if (offset + width > text.len) return 0;

    const sequence = text[offset..][0..width];

    const point = switch (width) {
        1 => sequence[0],
        2 => std.unicode.utf8Decode2(sequence[0..2].*),
        3 => std.unicode.utf8Decode3(sequence[0..3].*),
        4 => std.unicode.utf8Decode4(sequence[0..4].*),
        else => unreachable,
    } catch |err| switch (err) {
        error.Utf8CodepointTooLarge,
        error.Utf8EncodesSurrogateHalf,
        error.Utf8ExpectedContinuation,
        error.Utf8OverlongEncoding,
        => return 0,
    };

    if (!is_whitespace(point)) return 0;
    return width;
}

fn whitespace_width_before(text: []const u8) usize {
    assert(text.len > 0);

    var start = text.len - 1;

    for (0..utf8_continuation_max) |_| {
        if (start == 0) break;
        if (text[start] & 0xc0 != 0x80) break;

        start -= 1;
    }

    const width = whitespace_width_at(text, start);
    if (start + width != text.len) return 0;
    return width;
}

fn is_whitespace(point: u21) bool {
    return switch (point) {
        0x09...0x0d, 0x20, 0x85, 0xa0, 0x1680, 0x2000...0x200a => true,
        0x2028, 0x2029, 0x202f, 0x205f, 0x3000 => true,
        else => false,
    };
}

fn fingerprint_salted(options: struct { base: u64, salt: u64 }, tag: u8) u64 {
    assert(options.salt > 0);
    assert(tag == salt_tag_normal or tag == salt_tag_overflow);

    var hasher = std.hash.Fnv1a_64.init();
    var bytes: [17]u8 = undefined;

    bytes[0] = tag;
    std.mem.writeInt(u64, bytes[1..9], options.base, .little);
    std.mem.writeInt(u64, bytes[9..17], options.salt, .little);
    hasher.update(&bytes);

    const hash = hasher.final();

    assert(hash != std.hash.Fnv1a_64.init().value);

    return hash;
}

fn sarif_uri_finish(target: *const Buffer) []const u8 {
    const result = target.const_slice();

    assert(result.len > 0);
    assert(std.mem.findScalar(u8, result, '\\') == null);

    return result;
}

fn write_windows_uri(target: *Buffer, path: []const u8) Buffer.CapacityError!bool {
    assert(path.len > 0);
    assert(target.empty());

    if (path.len > verbatim_unc_prefix.len) {
        if (std.mem.startsWith(u8, path, verbatim_unc_prefix)) {
            try target.push(file_scheme);
            try percent_encode_path(target, path[verbatim_unc_prefix.len..], true);

            return true;
        }
    }

    if (std.mem.startsWith(u8, path, verbatim_drive_prefix)) {
        const rest = path[verbatim_drive_prefix.len..];

        if (is_windows_drive(rest)) {
            try write_windows_drive_uri(target, rest);

            return true;
        }
    }

    if (is_windows_unc(path)) {
        try target.push(file_scheme);
        try percent_encode_path(target, path[2..], true);

        return true;
    }

    if (is_windows_drive(path)) {
        try write_windows_drive_uri(target, path);

        return true;
    }

    return false;
}

fn write_windows_drive_uri(target: *Buffer, path: []const u8) Buffer.CapacityError!void {
    assert(is_windows_drive(path));
    assert(target.empty());

    try target.push(file_scheme);
    try target.push_byte('/');
    try target.push_byte(path[0]);
    try target.push_byte(':');
    try percent_encode_path(target, path[2..], true);
}

fn percent_encode_path(
    target: *Buffer,
    path: []const u8,
    comptime windows: bool,
) Buffer.CapacityError!void {
    assert(target.capacity() > 0);
    assert(path.len <= std.math.maxInt(u32));

    const written_before = target.count();

    for (path) |byte| {
        if (is_path_separator(byte, windows)) {
            try target.push_byte('/');

            continue;
        }

        if (is_uri_unreserved(byte)) {
            try target.push_byte(byte);

            continue;
        }

        const high = hex_digits[byte >> nibble_shift];
        const low = hex_digits[byte & nibble_mask];

        try target.push(&.{ '%', high, low });
    }

    assert(target.count() >= written_before + path.len);
}

fn is_uri_unreserved(byte: u8) bool {
    if (std.ascii.isAlphanumeric(byte)) return true;

    return switch (byte) {
        '-', '.', '_', '~' => true,
        else => false,
    };
}

fn is_windows_drive(path: []const u8) bool {
    assert(path.len <= std.math.maxInt(u32));

    if (path.len < 3) return false;
    if (!std.ascii.isAlphabetic(path[0])) return false;
    if (path[1] != ':') return false;
    return is_path_separator(path[2], true);
}

fn is_windows_unc(path: []const u8) bool {
    assert(path.len <= std.math.maxInt(u32));

    if (path.len < 3) return false;
    if (path[0] != '\\') return false;
    if (path[1] != '\\') return false;
    if (path[2] == '\\') return false;
    return path[2] != '?';
}

fn segment_first_has_colon(path: []const u8, comptime windows: bool) bool {
    assert(path.len > 0);
    assert(path.len <= std.math.maxInt(u32));

    for (path) |byte| {
        if (is_path_separator(byte, windows)) return false;
        if (byte == ':') return true;
    }

    return false;
}

fn strip_working_directory(
    options: *const struct { path: []const u8, working_directory: []const u8 },
    comptime windows: bool,
) []const u8 {
    assert(options.path.len > 0);
    assert(options.working_directory.len > 0);

    const base = trimmed_directory(options.working_directory, windows);
    if (options.path.len <= base.len) return options.path;

    if (!paths_prefix_equal(&.{ .left = options.path[0..base.len], .right = base }, windows)) {
        return options.path;
    }

    if (base.len == 1) {
        if (is_path_separator(base[0], windows)) {
            return skip_path_separators(options.path[1..], windows);
        }
    }

    if (!is_path_separator(options.path[base.len], windows)) return options.path;

    return skip_path_separators(options.path[base.len + 1 ..], windows);
}

fn trimmed_directory(directory: []const u8, comptime windows: bool) []const u8 {
    assert(directory.len > 0);
    assert(directory.len <= std.math.maxInt(u32));

    var end = directory.len;

    for (0..directory.len) |_| {
        if (end <= 1) break;
        if (!is_path_separator(directory[end - 1], windows)) break;

        end -= 1;
    }

    assert(end >= 1);
    assert(end <= directory.len);

    return directory[0..end];
}

fn paths_prefix_equal(
    pair: *const struct { left: []const u8, right: []const u8 },
    comptime windows: bool,
) bool {
    assert(pair.left.len == pair.right.len);
    assert(pair.left.len <= std.math.maxInt(u32));

    for (pair.left, pair.right) |left_byte, right_byte| {
        if (is_path_separator(left_byte, windows)) {
            if (is_path_separator(right_byte, windows)) continue;
            return false;
        }

        if (left_byte != right_byte) return false;
    }

    return true;
}

fn strip_leading_dot_slash(path: []const u8, comptime windows: bool) []const u8 {
    assert(path.len <= std.math.maxInt(u32));

    var rest = path;

    for (0..path.len) |_| {
        if (rest.len < 2) break;
        if (rest[0] != '.') break;
        if (!is_path_separator(rest[1], windows)) break;

        rest = skip_path_separators(rest[2..], windows);
    }

    assert(rest.len <= path.len);

    return rest;
}

fn skip_path_separators(path: []const u8, comptime windows: bool) []const u8 {
    assert(path.len <= std.math.maxInt(u32));

    var start: usize = 0;

    for (path) |byte| {
        if (!is_path_separator(byte, windows)) break;

        start += 1;
    }

    assert(start <= path.len);

    return path[start..];
}

fn is_path_separator(byte: u8, comptime windows: bool) bool {
    if (byte == '/') return true;
    return windows and byte == '\\';
}

fn utf8_step(bytes: []const u8, offset: usize) UTF8Step {
    assert(offset < bytes.len);
    assert(bytes.len <= std.math.maxInt(u32));

    const slice = bytes[offset..];

    const step: UTF8Step = switch (slice[0]) {
        0x00...0x7f => .{ .length = 1, .valid = true },
        0xc2...0xdf => utf8_step_two(slice),
        0xe0...0xef => utf8_step_three(slice),
        0xf0...0xf4 => utf8_step_four(slice),
        else => .{ .length = 1, .valid = false },
    };

    assert(step.length >= 1);
    assert(step.length <= slice.len);

    return step;
}

fn utf8_step_two(slice: []const u8) UTF8Step {
    assert(slice.len >= 1);
    assert(slice[0] >= 0xc2);
    assert(slice[0] <= 0xdf);

    if (slice.len >= 2) {
        if (is_utf8_continuation(slice[1])) return .{ .length = 2, .valid = true };
    }

    return .{ .length = 1, .valid = false };
}

fn utf8_step_three(slice: []const u8) UTF8Step {
    assert(slice.len >= 1);
    assert(slice[0] >= 0xe0);
    assert(slice[0] <= 0xef);

    if (slice.len < 2) return .{ .length = 1, .valid = false };

    const second_low: u8 = if (slice[0] == 0xe0) 0xa0 else 0x80;
    const second_high: u8 = if (slice[0] == 0xed) 0x9f else 0xbf;

    if (slice[1] < second_low) return .{ .length = 1, .valid = false };
    if (slice[1] > second_high) return .{ .length = 1, .valid = false };

    if (slice.len >= 3) {
        if (is_utf8_continuation(slice[2])) return .{ .length = 3, .valid = true };
    }

    return .{ .length = 2, .valid = false };
}

fn utf8_step_four(slice: []const u8) UTF8Step {
    assert(slice.len >= 1);
    assert(slice[0] >= 0xf0);
    assert(slice[0] <= 0xf4);

    if (slice.len < 2) return .{ .length = 1, .valid = false };

    const second_low: u8 = if (slice[0] == 0xf0) 0x90 else 0x80;
    const second_high: u8 = if (slice[0] == 0xf4) 0x8f else 0xbf;

    if (slice[1] < second_low) return .{ .length = 1, .valid = false };
    if (slice[1] > second_high) return .{ .length = 1, .valid = false };
    if (slice.len < 3) return .{ .length = 2, .valid = false };
    if (!is_utf8_continuation(slice[2])) return .{ .length = 2, .valid = false };

    if (slice.len >= 4) {
        if (is_utf8_continuation(slice[3])) return .{ .length = 4, .valid = true };
    }

    return .{ .length = 3, .valid = false };
}

fn is_utf8_continuation(byte: u8) bool {
    return byte & 0xc0 == 0x80;
}

test "a line is trimmed of the whitespace rust trims" {
    try std.testing.expectEqualStrings("a b", trimmed_whitespace("\x0b\u{00a0} a b\u{3000}\t"));
    try std.testing.expectEqualStrings("", trimmed_whitespace(" \u{2028} "));
    try std.testing.expectEqualStrings("\u{00e9}", trimmed_whitespace("\u{00e9}"));
}

test "locations are one based character columns" {
    const gpa = std.testing.allocator;
    const source = "<div>\n\t{{ block.super }}\n</div>\n";
    var lines: LineIndex = try .init(gpa, 16);
    defer lines.deinit(gpa);

    try lines.build(source);

    const text: Text = .{ .lines = &lines, .path = "templates/page.html", .source = source };

    try std.testing.expectEqual(Position{ .column = 1, .line = 1 }, position_of(text, 0));
    try std.testing.expectEqual(Position{ .column = 2, .line = 2 }, position_of(text, 7));
    try std.testing.expectEqual(Position{ .column = 1, .line = 4 }, position_of(text, 999));
}

test "a fingerprint matches the reference renderer" {
    const fingerprint = fingerprint_of(&.{
        .code = "DG009",
        .path = "./templates/django/child.html",
        .text = "{{ block.super }}",
    });

    try std.testing.expectEqual(@as(u64, 0xbd26_916e_ae1d_a9a4), fingerprint);
}

test "byte columns count utf8 bytes where character columns count code points" {
    const gpa = std.testing.allocator;

    const source = "def g():\n    \u{00e9}\u{00e9}\u{00e9} = lambda v: v\n" ++
        "    return \u{00e9}\u{00e9}\u{00e9}\n";

    var lines: LineIndex = try .init(gpa, 16);
    defer lines.deinit(gpa);

    try lines.build(source);

    const text: Text = .{ .lines = &lines, .path = "uni.py", .source = source };
    const lambda_start: u32 = @intCast(std.mem.find(u8, source, "lambda").?);
    const lambda_end: u32 = lambda_start + @as(u32, "lambda".len);

    try std.testing.expectEqual(
        Position{ .column = 14, .line = 2 },
        position_bytes_of(text, lambda_start),
    );
    try std.testing.expectEqual(
        Position{ .column = 20, .line = 2 },
        position_bytes_of(text, lambda_end),
    );
    try std.testing.expectEqual(
        Position{ .column = 11, .line = 2 },
        position_of(text, lambda_start),
    );
    try std.testing.expectEqual(
        Position{ .column = 17, .line = 2 },
        position_of(text, lambda_end),
    );

    const astral = "a\u{10400}b";
    var astral_lines: LineIndex = try .init(gpa, 8);
    defer astral_lines.deinit(gpa);

    try astral_lines.build(astral);

    const astral_text: Text = .{ .lines = &astral_lines, .path = "a.py", .source = astral };
    const b_offset: u32 = "a\u{10400}".len;

    try std.testing.expectEqual(
        Position{ .column = 6, .line = 1 },
        position_bytes_of(astral_text, b_offset),
    );
    try std.testing.expectEqual(
        Position{ .column = 3, .line = 1 },
        position_of(astral_text, b_offset),
    );
}

test "sarif uris encode segments resolve per rfc 3986 and round trip" {
    const Case = struct {
        expected_resolved_path: []const u8,
        expected_uri: []const u8,
        path: []const u8,
        windows: bool = false,
    };

    const cases = [_]Case{
        .{
            .expected_resolved_path = "/repo/k l.py",
            .expected_uri = "./k%20l.py",
            .path = "./k l.py",
        },
        .{
            .expected_resolved_path = "/repo/m#n.py",
            .expected_uri = "./m%23n.py",
            .path = "./m#n.py",
        },
        .{
            .expected_resolved_path = "/repo/i%j.py",
            .expected_uri = "./i%25j.py",
            .path = "./i%j.py",
        },
        .{
            .expected_resolved_path = "/repo/o\"p<q&r.py",
            .expected_uri = "./o%22p%3Cq%26r.py",
            .path = "./o\"p<q&r.py",
        },
        .{
            .expected_resolved_path = "/repo/\u{00e9}.py",
            .expected_uri = "./%C3%A9.py",
            .path = "./\u{00e9}.py",
        },
        .{
            .expected_resolved_path = "/repo/c:d.py",
            .expected_uri = "./c%3Ad.py",
            .path = "c:d.py",
        },
        .{
            .expected_resolved_path = "/C:/x/a.py",
            .expected_uri = "file:///C:/x/a.py",
            .path = "C:\\x\\a.py",
            .windows = true,
        },
        .{
            .expected_resolved_path = "/C:/k l/m#n.py",
            .expected_uri = "file:///C:/k%20l/m%23n.py",
            .path = "C:\\k l\\m#n.py",
            .windows = true,
        },
        .{
            .expected_resolved_path = "/C:/x/a.py",
            .expected_uri = "file:///C:/x/a.py",
            .path = "\\\\?\\C:\\x\\a.py",
            .windows = true,
        },
        .{
            .expected_resolved_path = "/abs/k l.py",
            .expected_uri = "file:///abs/k%20l.py",
            .path = "/abs/k l.py",
        },
        .{
            .expected_resolved_path = "/repo/a/b/c.py",
            .expected_uri = "a/b/c.py",
            .path = "a\\b\\c.py",
            .windows = true,
        },
        .{
            .expected_resolved_path = "/repo/a\\b\\c.py",
            .expected_uri = "a%5Cb%5Cc.py",
            .path = "a\\b\\c.py",
        },
        .{
            .expected_resolved_path = "/repo/\\a.py",
            .expected_uri = "%5Ca.py",
            .path = "\\a.py",
        },
        .{
            .expected_resolved_path = "/repo/c:/x.py",
            .expected_uri = "./c%3A/x.py",
            .path = "c:/x.py",
        },
        .{
            .expected_resolved_path = "/repo/c:\\z.py",
            .expected_uri = "./c%3A%5Cz.py",
            .path = "c:\\z.py",
        },
        .{
            .expected_resolved_path = "/abs/x\\y.py",
            .expected_uri = "file:///abs/x%5Cy.py",
            .path = "/abs/x\\y.py",
        },
    };

    const gpa = std.testing.allocator;
    var target = try Buffer.init(gpa, 256);
    defer target.deinit(gpa);

    const base = try std.Uri.parse("file:///repo/");

    for (cases) |case| {
        const uri = if (case.windows)
            try sarif_uri_for(&target, case.path, true)
        else
            try sarif_uri_for(&target, case.path, false);

        try std.testing.expectEqualStrings(case.expected_uri, uri);

        var resolve_storage: [512]u8 = undefined;
        @memcpy(resolve_storage[0..uri.len], uri);

        var slice: []u8 = &resolve_storage;
        const resolved = try base.resolveInPlace(uri.len, &slice);
        var raw_storage: [256]u8 = undefined;
        const decoded = try resolved.path.toRaw(&raw_storage);

        try std.testing.expectEqualStrings("file", resolved.scheme);
        try std.testing.expectEqual(null, resolved.query);
        try std.testing.expectEqual(null, resolved.fragment);
        try std.testing.expectEqualStrings(case.expected_resolved_path, decoded);
    }

    var tiny = try Buffer.init(gpa, 4);
    defer tiny.deinit(gpa);

    try std.testing.expectError(error.Overflow, sarif_uri_into(&tiny, "./k l.py"));
}

test "gitlab paths drop leading dot slash and relativize under working directory" {
    const Case = struct {
        expected: []const u8,
        path: []const u8,
        windows: bool = false,
        working_directory: []const u8,
    };

    const cases = [_]Case{
        .{ .expected = "a.py", .path = "./a.py", .working_directory = "" },
        .{ .expected = "a.py", .path = "././a.py", .working_directory = "" },
        .{
            .expected = "src/a.py",
            .path = ".\\src\\a.py",
            .windows = true,
            .working_directory = "",
        },
        .{ .expected = ".\\src\\b.py", .path = ".\\src\\b.py", .working_directory = "" },
        .{ .expected = "\\a.py", .path = "./\\a.py", .working_directory = "" },
        .{ .expected = "c:/x.py", .path = "./c:/x.py", .working_directory = "" },
        .{ .expected = "c:\\z.py", .path = "c:\\z.py", .working_directory = "" },
        .{ .expected = "d\\e/f.py", .path = "./d\\e/f.py", .working_directory = "" },
        .{ .expected = ".github/ci.yml", .path = "./.github/ci.yml", .working_directory = "" },
        .{ .expected = "../out/a.py", .path = "../out/a.py", .working_directory = "" },
        .{ .expected = ".", .path = "./", .working_directory = "" },
        .{ .expected = "a.py", .path = "/abs/repo/a.py", .working_directory = "/abs/repo" },
        .{
            .expected = "src/a.py",
            .path = "/abs/repo/src/a.py",
            .working_directory = "/abs/repo/",
        },
        .{ .expected = "a.py", .path = "/abs/repo/./a.py", .working_directory = "/abs/repo" },
        .{
            .expected = "/abs/repo-other/a.py",
            .path = "/abs/repo-other/a.py",
            .working_directory = "/abs/repo",
        },
        .{
            .expected = "src/a.py",
            .path = "C:\\repo\\src\\a.py",
            .windows = true,
            .working_directory = "C:\\repo",
        },
        .{
            .expected = "x\\y.py",
            .path = "/abs/repo/x\\y.py",
            .working_directory = "/abs/repo",
        },
        .{
            .expected = "/abs/repo\\a.py",
            .path = "/abs/repo\\a.py",
            .working_directory = "/abs/repo",
        },
        .{ .expected = "a.py", .path = "/a.py", .working_directory = "/" },
    };

    var target = try Buffer.init(std.testing.allocator, 256);
    defer target.deinit(std.testing.allocator);

    for (cases) |case| {
        const result = if (case.windows)
            try gitlab_path_for(
                &target,
                &.{ .path = case.path, .working_directory = case.working_directory },
                true,
            )
        else
            try gitlab_path_for(
                &target,
                &.{ .path = case.path, .working_directory = case.working_directory },
                false,
            );

        try std.testing.expectEqualStrings(case.expected, result);
        try std.testing.expect(!std.mem.startsWith(u8, result, "./"));

        if (case.windows) try std.testing.expect(std.mem.findScalar(u8, result, '\\') == null);
    }
}

test "fingerprint set deduplicates deterministically across repeats and overflow" {
    var static_allocator: StaticAllocator = .init(std.testing.allocator);
    defer static_allocator.deinit();

    const gpa = static_allocator.allocator();
    var set = try FingerprintSet.init(gpa, 4);
    defer set.deinit(gpa);

    var scope = static_allocator.freeze_scope();
    defer scope.leave();

    const base = fingerprint_of(&.{ .code = "TS009", .path = "dup.py", .text = "except:" });
    var emitted: [12]u64 = undefined;

    for (&emitted) |*slot| slot.* = set.unique(base);

    try std.testing.expectEqual(base, emitted[0]);

    for (emitted, 0..) |left, left_index| {
        for (emitted[left_index + 1 ..]) |right| {
            try std.testing.expect(left != right);
        }
    }

    set.clear();

    for (emitted) |expected| {
        try std.testing.expectEqual(expected, set.unique(base));
    }
}

test "fixable mark follows applicability and unsafe fixes" {
    const base: Row = .{
        .code = "TS001",
        .file = FileID.of(0),
        .fix = null,
        .message = "m",
        .rule = "r",
        .severity = .warning,
        .span = .{ .length = 1, .offset = 0 },
    };

    var safe = base;
    var unsafe = base;
    var display = base;

    safe.fix = .{ .applicability = .safe, .title = "t" };
    unsafe.fix = .{ .applicability = .unsafe, .title = "t" };
    display.fix = .{ .applicability = .display_only, .title = "t" };

    try std.testing.expectEqualStrings("", fixable_mark(&base, false));
    try std.testing.expectEqualStrings("", fixable_mark(&base, true));
    try std.testing.expectEqualStrings(" [*]", fixable_mark(&safe, false));
    try std.testing.expectEqualStrings(" [*]", fixable_mark(&safe, true));
    try std.testing.expectEqualStrings("", fixable_mark(&unsafe, false));
    try std.testing.expectEqualStrings(" [*]", fixable_mark(&unsafe, true));
    try std.testing.expectEqualStrings("", fixable_mark(&display, false));
    try std.testing.expectEqualStrings("", fixable_mark(&display, true));
}

test "lossy utf8 replaces maximal invalid subparts with replacement character" {
    const Case = struct {
        expected: []const u8,
        input: []const u8,
    };

    const cases = [_]Case{
        .{ .expected = "plain.py", .input = "plain.py" },
        .{ .expected = "caf\xc3\xa9.py", .input = "caf\xc3\xa9.py" },
        .{ .expected = "bad\xef\xbf\xbd.py", .input = "bad\xff.py" },
        .{ .expected = "bad\xef\xbf\xbd\xef\xbf\xbd.py", .input = "bad\xff\xfe.py" },
        .{ .expected = "\xef\xbf\xbda", .input = "\xc3a" },
        .{ .expected = "\xef\xbf\xbd", .input = "\xc3" },
        .{ .expected = "\xef\xbf\xbd", .input = "\xe2\x82" },
        .{ .expected = "\xef\xbf\xbd\xef\xbf\xbd\xef\xbf\xbd", .input = "\xe0\x80\x80" },
        .{ .expected = "\xef\xbf\xbd\xef\xbf\xbd\xef\xbf\xbd", .input = "\xed\xa0\x80" },
        .{ .expected = "\xef\xbf\xbd", .input = "\xf0\x9f\x98" },
        .{
            .expected = "\xef\xbf\xbd\xef\xbf\xbd\xef\xbf\xbd\xef\xbf\xbd",
            .input = "\xf4\x90\x80\x80",
        },
        .{ .expected = "a\xf0\x9f\x98\x80\xef\xbf\xbdb", .input = "a\xf0\x9f\x98\x80\x80b" },
    };

    const gpa = std.testing.allocator;
    var target = try Buffer.init(gpa, 128);
    defer target.deinit(gpa);

    for (cases) |case| {
        const result = try utf8_lossy_into(&target, case.input);

        try std.testing.expectEqualStrings(case.expected, result);
        try std.testing.expect(std.unicode.utf8ValidateSlice(result));
    }

    var tiny = try Buffer.init(gpa, 4);
    defer tiny.deinit(gpa);

    try std.testing.expectError(error.Overflow, utf8_lossy_into(&tiny, "ab\xff.py"));
    try std.testing.expectEqualStrings("ab", tiny.const_slice());
}

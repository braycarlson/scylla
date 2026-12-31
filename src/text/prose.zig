const std = @import("std");
const assert = std.debug.assert;

pub const CapacityError = error{
    LineTooLong,
    LinesExhausted,
};

pub const InputError = error{
    WidthInvalid,
};

pub const Error = CapacityError || InputError;

pub const Dedent = struct {
    first: u32,
    index: u32,
    indent: u32,
    last: u32,
    lines: std.mem.SplitIterator(u8, .scalar),
    remaining: u32,

    pub fn init(documentation: []const u8) CapacityError!Dedent {
        assert(documentation.len <= std.math.maxInt(u32));

        var lines = std.mem.splitScalar(u8, documentation, '\n');
        var indent: u32 = std.math.maxInt(u32);
        var first: u32 = std.math.maxInt(u32);
        var last: u32 = 0;

        for (0..line_count_max) |index| {
            const line = lines.next() orelse break;
            const body = std.mem.trimStart(u8, line, whitespace);

            if (std.mem.trim(u8, line, whitespace).len == 0) continue;

            indent = @min(indent, @as(u32, @intCast(line.len - body.len)));
            first = @min(first, @as(u32, @intCast(index)));
            last = @intCast(index);
        } else {
            if (lines.next() != null) return error.LinesExhausted;
        }

        if (first == std.math.maxInt(u32)) indent = 0;

        assert(indent != std.math.maxInt(u32));
        assert(first == std.math.maxInt(u32) or first <= last);

        const remaining = if (first == std.math.maxInt(u32)) 0 else last - first + 1;

        return .{
            .first = first,
            .index = 0,
            .indent = indent,
            .last = last,
            .lines = std.mem.splitScalar(u8, documentation, '\n'),
            .remaining = remaining,
        };
    }

    pub fn next(dedent: *Dedent) ?[]const u8 {
        assert(dedent.remaining <= line_count_max);

        if (dedent.remaining == 0) return null;

        const found = dedent.found_next() orelse return null;

        dedent.remaining -= 1;

        return found;
    }

    fn found_next(dedent: *Dedent) ?[]const u8 {
        for (0..line_count_max) |_| {
            if (dedent.first == std.math.maxInt(u32)) return null;
            if (dedent.index > dedent.last) return null;

            const line = dedent.lines.next() orelse return null;
            const index = dedent.index;

            dedent.index += 1;

            if (index < dedent.first) continue;

            const rest = if (dedent.indent > line.len) "" else line[dedent.indent..];

            assert(rest.len <= line.len);

            return std.mem.trimEnd(u8, rest, whitespace);
        }

        unreachable;
    }
};

pub const Wrap = struct {
    buffer: *[line_bytes_max]u8,
    dedent: Dedent,
    fenced: bool,
    fold: ?Fold,
    remaining: u32,
    width_columns: u32,

    const Fold = struct {
        first: bool,
        hang: u32,
        lead: u32,
        pending: ?[]const u8,
        words: std.mem.TokenIterator(u8, .any),
    };

    pub fn init(
        documentation: []const u8,
        width_columns: u32,
        buffer: *[line_bytes_max]u8,
    ) Error!Wrap {
        assert(documentation.len < @divFloor(std.math.maxInt(u32), 2));

        if (width_columns < width_columns_min) return error.WidthInvalid;
        if (width_columns > line_bytes_max) return error.WidthInvalid;

        const dedent = try Dedent.init(documentation);

        try validate_lines(&dedent);

        assert(width_columns >= width_columns_min);
        assert(width_columns <= line_bytes_max);

        return .{
            .buffer = buffer,
            .dedent = dedent,
            .fenced = false,
            .fold = null,
            .remaining = @intCast(documentation.len * 2 + 1),
            .width_columns = width_columns,
        };
    }

    pub fn next(wrap: *Wrap) ?[]const u8 {
        assert(wrap.width_columns >= width_columns_min);
        assert(wrap.width_columns <= line_bytes_max);

        if (wrap.remaining == 0) return null;

        const found = wrap.found_next() orelse return null;

        wrap.remaining -= 1;

        return found;
    }

    fn found_next(wrap: *Wrap) ?[]const u8 {
        for (0..line_count_max) |_| {
            if (wrap.fold != null) {
                if (wrap.folded_next()) |line| return line;

                wrap.fold = null;

                continue;
            }

            const line = wrap.dedent.next() orelse return null;

            if (is_fence(line)) {
                wrap.fenced = !wrap.fenced;

                return line;
            }

            if (wrap.fenced) return line;
            if (line.len == 0) return line;
            if (line[0] == '#') return line;

            wrap.fold_start(line);
        }

        unreachable;
    }

    fn fold_start(wrap: *Wrap, line: []const u8) void {
        assert(line.len > 0);

        const body = std.mem.trimStart(u8, line, whitespace);
        const lead: u32 = @intCast(line.len - body.len);
        const bulleted = is_bullet(body);

        wrap.fold = .{
            .first = true,
            .hang = if (bulleted) lead + 2 else lead,
            .lead = lead,
            .pending = null,
            .words = std.mem.tokenizeAny(u8, body, whitespace),
        };

        assert(wrap.fold.?.hang >= lead);
        assert(wrap.fold.?.hang < line_bytes_max);
    }

    fn folded_next(wrap: *Wrap) ?[]const u8 {
        const fold = &wrap.fold.?;
        const indent = if (fold.first) fold.lead else fold.hang;

        assert(indent < line_bytes_max);

        @memset(wrap.buffer[0..indent], ' ');

        var length: u32 = indent;
        var empty = true;

        for (0..line_bytes_max) |_| {
            const word = fold.pending orelse fold.words.next() orelse break;

            fold.pending = null;

            if (!empty) {
                if (length + word.len >= wrap.width_columns) {
                    fold.pending = word;
                    fold.first = false;

                    return wrap.buffer[0..length];
                }

                wrap.buffer[length] = ' ';
                length += 1;
            }

            assert(length + word.len <= line_bytes_max);

            @memcpy(wrap.buffer[length..][0..word.len], word);
            length += @intCast(word.len);
            empty = false;
        }

        fold.first = false;

        if (empty) return null;

        return wrap.buffer[0..length];
    }
};

pub const line_bytes_max: u32 = 1 << 12;
pub const line_count_max: u32 = 1 << 12;
pub const whitespace = " \t\r\n\x0b\x0c";
pub const width_columns_min: u32 = 40;

fn is_bullet(body: []const u8) bool {
    assert(body.len <= std.math.maxInt(u32));

    if (std.mem.startsWith(u8, body, "- ")) return true;
    return std.mem.startsWith(u8, body, "* ");
}

fn is_fence(line: []const u8) bool {
    assert(line.len <= std.math.maxInt(u32));

    return std.mem.startsWith(u8, std.mem.trimStart(u8, line, whitespace), "```");
}

fn validate_lines(initial: *const Dedent) CapacityError!void {
    assert(initial.remaining <= line_count_max);

    var dedent = initial.*;
    var fenced = false;

    for (0..line_count_max) |_| {
        const line = dedent.next() orelse break;

        if (is_fence(line)) {
            fenced = !fenced;

            continue;
        }

        if (fenced) continue;
        if (line.len == 0) continue;
        if (line[0] == '#') continue;

        try validate_folded_line(line);
    }

    assert(dedent.remaining == 0);
}

fn validate_folded_line(line: []const u8) CapacityError!void {
    assert(line.len > 0);
    assert(line.len <= std.math.maxInt(u32));

    const body = std.mem.trimStart(u8, line, whitespace);
    const lead: u32 = @intCast(line.len - body.len);
    const hang: u32 = if (is_bullet(body)) lead + 2 else lead;

    if (hang >= line_bytes_max) return error.LineTooLong;

    var words = std.mem.tokenizeAny(u8, body, whitespace);
    var first = true;

    for (0..body.len + 1) |_| {
        const word = words.next() orelse break;
        const indent = if (first) lead else hang;

        if (word.len > line_bytes_max - indent) return error.LineTooLong;

        first = false;
    }

    assert(lead <= hang);
    assert(hang < line_bytes_max);
}

fn wrapped_test(documentation: []const u8, width_columns: u32) ![]const u8 {
    assert(documentation.len <= std.math.maxInt(u32));
    assert(width_columns >= width_columns_min);

    var buffer: [line_bytes_max]u8 = undefined;
    var out: std.Io.Writer.Allocating = .init(std.testing.allocator);
    errdefer out.deinit();

    var wrap: Wrap = try .init(documentation, width_columns, &buffer);

    for (0..line_count_max * 2) |_| {
        const line = wrap.next() orelse break;

        try out.writer.writeAll(line);
        try out.writer.writeByte('\n');
    }

    return out.toOwnedSlice();
}

test "documentation dedents to its shallowest line and drops the blank edges" {
    var dedent: Dedent = try .init("\n    first\n      second  \n\n    third\n\n");
    const first = dedent.next().?;
    const second = dedent.next().?;
    const third = dedent.next().?;
    const fourth = dedent.next().?;
    const fifth = dedent.next();

    try std.testing.expectEqualStrings("first", first);
    try std.testing.expectEqualStrings("  second", second);
    try std.testing.expectEqualStrings("", third);
    try std.testing.expectEqualStrings("third", fourth);
    try std.testing.expectEqual(null, fifth);

    var blank: Dedent = try .init("  \n\n");
    const none = blank.next();

    try std.testing.expectEqual(null, none);
}

test "documentation dedents, keeps fences verbatim, and folds prose" {
    const documentation =
        \\
        \\        ## What it does
        \\        Checks for one thing that is long enough to need folding onto a second line.
        \\
        \\        ```html
        \\        <div x-data="{ open: false, close() {}, toggle() {}, extra: true }"></div>
        \\        ```
        \\
        \\        - a bullet whose words run past the width and so hang under the first word
        \\
    ;

    const text = try wrapped_test(documentation, 40);
    defer std.testing.allocator.free(text);

    try std.testing.expectEqualStrings(
        \\## What it does
        \\Checks for one thing that is long enough
        \\to need folding onto a second line.
        \\
        \\```html
        \\<div x-data="{ open: false, close() {}, toggle() {}, extra: true }"></div>
        \\```
        \\
        \\- a bullet whose words run past the
        \\  width and so hang under the first word
        \\
    ,
        text,
    );
}

test "overlong words, indents, widths, and line counts return errors rather than panicking" {
    const gpa = std.testing.allocator;
    var buffer: [line_bytes_max]u8 = undefined;
    const word_long = try gpa.alloc(u8, 2 + 5_000);
    defer gpa.free(word_long);

    word_long[0] = 'a';
    word_long[1] = ' ';
    @memset(word_long[2..], 'x');

    try std.testing.expectError(error.LineTooLong, Wrap.init(word_long, 80, &buffer));

    const indent_long = try gpa.alloc(u8, 5_000 + 4);
    defer gpa.free(indent_long);

    @memset(indent_long[0..5_000], ' ');
    @memcpy(indent_long[5_000..], "a\nx\n");

    try std.testing.expectError(error.LineTooLong, Wrap.init(indent_long, 80, &buffer));

    var wide_words: std.ArrayList(u8) = .empty;
    defer wide_words.deinit(gpa);

    for (0..3_000) |index| {
        if (index > 0) try wide_words.append(gpa, ' ');

        try wide_words.appendSlice(gpa, "ab");
    }

    try std.testing.expectError(error.WidthInvalid, Wrap.init(wide_words.items, 100_000, &buffer));
    try std.testing.expectError(error.WidthInvalid, Wrap.init("hello", 10, &buffer));

    var wide_ok = try Wrap.init(wide_words.items, line_bytes_max, &buffer);
    var wrapped_lines: u32 = 0;

    for (0..line_count_max) |_| {
        const line = wide_ok.next() orelse break;

        try std.testing.expect(line.len <= line_bytes_max);

        wrapped_lines += 1;
    }

    try std.testing.expectEqual(3, wrapped_lines);

    var many_lines: std.ArrayList(u8) = .empty;
    defer many_lines.deinit(gpa);

    for (0..5_000) |index| {
        if (index > 0) try many_lines.append(gpa, '\n');

        try many_lines.appendSlice(gpa, "line");
    }

    try std.testing.expectError(error.LinesExhausted, Dedent.init(many_lines.items));
    try std.testing.expectError(error.LinesExhausted, Wrap.init(many_lines.items, 80, &buffer));

    var exact_lines: std.ArrayList(u8) = .empty;
    defer exact_lines.deinit(gpa);

    for (0..line_count_max) |index| {
        if (index > 0) try exact_lines.append(gpa, '\n');

        try exact_lines.appendSlice(gpa, "line");
    }

    var dedent_exact = try Dedent.init(exact_lines.items);
    var count: u32 = 0;

    for (0..line_count_max + 1) |_| {
        _ = dedent_exact.next() orelse break;
        count += 1;
    }

    try std.testing.expectEqual(line_count_max, count);

    const long_word: [100]u8 = @splat('w');
    const over_width = "a " ++ long_word;
    const wrapped = try wrapped_test(over_width, 80);
    defer gpa.free(wrapped);

    try std.testing.expectEqualStrings("a\n" ++ long_word ++ "\n", wrapped);

    var empty_wrap = try Wrap.init("", 80, &buffer);
    const empty_next = empty_wrap.next();

    try std.testing.expectEqual(null, empty_next);
}
